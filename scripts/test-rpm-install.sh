#!/usr/bin/env bash
# RPM 安装/启动/卸载验证（plan §7 DoD：「RPM 和 tar.gz 已构建并验证」）。
#
# 思路（不触碰宿主系统、应用始终以普通用户运行）：
#   1) 一次性容器以 --user 0（userns 内 root）dnf install 本地 RPM，校验安装内容；commit 成临时镜像；
#   2) 以 --userns=keep-id --user 1001 运行该镜像：Xvfb 下启动已安装的 /usr/bin/yunx-desktop，
#      用已安装的 /usr/bin/yunxctl 验证 status/show/quit；
#   3) 再以 --user 0 运行同一镜像执行 dnf remove，确认安装文件全部清理。
#
# 临时镜像 yunx-rpm-installed:test 会保留以加速重跑（想强制重装：podman rmi -f yunx-rpm-installed:test）。
# 日志：build/logs/rpm-install-test.log；退出码：0 = 全流程通过；1 = 任一步失败。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

RPM_FILE=$(ls "$YUNX_ROOT"/build/dist/*.x86_64.rpm 2>/dev/null | head -1 || true)
if [ -z "$RPM_FILE" ]; then
    echo "[yunx] 未找到 RPM，请先运行 scripts/package-linux.sh" >&2
    exit 1
fi
echo "[yunx] 使用 RPM: $RPM_FILE"
mkdir -p "$YUNX_LOGDIR"
LOG="$YUNX_LOGDIR/rpm-install-test.log"
: > "$LOG"

CTR="yunx-rpm-install-check"
IMG_INSTALLED="yunx-rpm-installed:test"

if podman image exists "$IMG_INSTALLED"; then
    echo "=== [1/4] 复用已安装镜像（跳过 dnf install）" | tee -a "$LOG"
else
    echo "=== [1/4] 容器内（userns root）dnf install 本地 RPM" | tee -a "$LOG"
    podman rm -f "$CTR" >/dev/null 2>&1 || true
    if ! podman run --name "$CTR" --user 0 -v "$YUNX_ROOT:/workdir:Z" -w /workdir \
        "$YUNX_IMAGE" bash -lc '
            set -uo pipefail
            RPM=$(ls /workdir/build/dist/*.x86_64.rpm | head -1)
            echo "RPM: $RPM"
            dnf install -y "$RPM" 2>&1 | tail -20
            echo "--- 安装内容校验"
            for f in /usr/bin/yunx-desktop /usr/bin/yunxctl /usr/lib64/yunx-desktop/bin/yunx-desktop /usr/lib64/yunx-desktop/bin/yunx-desktop.real \
                     /usr/share/applications/yunx-desktop.desktop \
                     /usr/share/icons/hicolor/256x256/apps/yunx-desktop.png \
                     /usr/share/metainfo/yunx-desktop.metainfo.xml; do
                if [ -e "$f" ]; then echo "OK $f"; else echo "MISSING $f"; exit 3; fi
            done
            desktop-file-validate /usr/share/applications/yunx-desktop.desktop && echo "desktop-file-validate OK"
            rpm -qi yunx-desktop | sed -n "1,8p"
            ls -l /usr/bin/yunx-desktop /usr/bin/yunxctl
        ' >>"$LOG" 2>&1; then
        echo "[yunx] dnf install 或安装内容校验失败" | tee -a "$LOG"
        tail -40 "$LOG"
        podman rm -f "$CTR" >/dev/null 2>&1 || true
        exit 1
    fi
    echo "=== [2/4] 提交为临时镜像（保留已安装的 /usr 布局）" | tee -a "$LOG"
    if ! podman commit "$CTR" "$IMG_INSTALLED" >>"$LOG" 2>&1; then
        echo "[yunx] podman commit 失败"; tail -20 "$LOG"; podman rm -f "$CTR" >/dev/null 2>&1 || true; exit 1
    fi
    podman rm -f "$CTR" >/dev/null 2>&1 || true
fi

echo "=== [3/4] 普通用户（uid 1001）启动已安装应用并验证 yunxctl" | tee -a "$LOG"
if ! podman run --rm --userns=keep-id --user 1001 -v "$YUNX_ROOT:/workdir:Z" \
    -e HOME=/home/yunx -e XDG_RUNTIME_DIR=/tmp/xdg-runtime -w /home/yunx --shm-size=1g \
    "$IMG_INSTALLED" bash -lc '
        set -uo pipefail
        export DISPLAY=:99
        export YUNXPC_RENDER_API=SOFTWARE
        export XDG_RUNTIME_DIR=/tmp/xdg-runtime
        mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
        Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
        XVFB_PID=$!
        sleep 2
        echo "uid=$(id -u) 启动 /usr/bin/yunx-desktop"
        /usr/bin/yunx-desktop >/tmp/app.log 2>&1 &
        APP_PID=$!
        # jpackage app-image 的 bin/yunx-desktop 是原生启动器（JVM 在同一进程内，不是独立 java 进程），
        # 因此按 comm/exe 找进程，而不是 pgrep -f 主类名。
        find_app_pid() {
            local pid exe
            for pid in $(pgrep -f "yunx-desktop" 2>/dev/null); do
                [ "$pid" = "$$" ] && continue
                exe=$(readlink "/proc/$pid/exe" 2>/dev/null)
                case "$exe" in */bin/yunx-desktop|*/bin/yunx-desktop.real) echo "$pid"; return 0 ;; esac
            done
            return 1
        }
        JAVA_PID=""
        for _ in $(seq 1 120); do
            JAVA_PID=$(find_app_pid || true)
            [ -n "$JAVA_PID" ] && break
            sleep 1
        done
        if [ -z "$JAVA_PID" ]; then echo "应用未启动"; tail -40 /tmp/app.log; exit 1; fi
        echo "应用 pid=$JAVA_PID"
        APP_ENV=$(tr "\0" "\n" < "/proc/$JAVA_PID/environ" 2>/dev/null | grep _JAVA_AWT_WM_NONREPARENTING || true)
        echo "应用环境：$APP_ENV"
        [ "$APP_ENV" = "_JAVA_AWT_WM_NONREPARENTING=1" ] || { echo "启动器未注入 _JAVA_AWT_WM_NONREPARENTING"; exit 3; }
        WIN_ID=""
        for _ in $(seq 1 90); do
            WIN_ID=$(xdotool search --onlyvisible --pid "$JAVA_PID" 2>/dev/null | head -1 || true)
            [ -n "$WIN_ID" ] && break
            sleep 1
        done
        if [ -z "$WIN_ID" ]; then echo "无可见窗口"; tail -60 /tmp/app.log; exit 1; fi
        echo "窗口 id=$WIN_ID"
        for _ in $(seq 1 30); do
            /usr/bin/yunxctl status >/tmp/ctl.log 2>&1 && break
            sleep 1
        done
        echo "yunxctl status: $(cat /tmp/ctl.log)"
        /usr/bin/yunxctl show
        /usr/bin/yunxctl quit
        for _ in $(seq 1 30); do kill -0 "$JAVA_PID" 2>/dev/null || break; sleep 1; done
        if kill -0 "$JAVA_PID" 2>/dev/null; then echo "quit 后仍在运行"; kill -KILL "$JAVA_PID" 2>/dev/null || true; exit 1; fi
        echo "应用已按 quit 正常退出"
        kill "$XVFB_PID" 2>/dev/null || true
    ' >>"$LOG" 2>&1; then
    echo "[yunx] 已安装应用启动/控制接口验证失败" | tee -a "$LOG"
    tail -40 "$LOG"
    exit 1
fi

echo "=== [4/4] 卸载（dnf remove）并校验清理" | tee -a "$LOG"
if ! podman run --rm --user 0 "$IMG_INSTALLED" bash -lc '
        set -uo pipefail
        dnf remove -y yunx-desktop 2>&1 | tail -10
        LEFT=0
        for f in /usr/bin/yunx-desktop /usr/bin/yunxctl /usr/lib64/yunx-desktop \
                 /usr/share/applications/yunx-desktop.desktop \
                 /usr/share/icons/hicolor/256x256/apps/yunx-desktop.png \
                 /usr/share/metainfo/yunx-desktop.metainfo.xml; do
            if [ -e "$f" ]; then echo "LEFT $f"; LEFT=1; fi
        done
        [ "$LEFT" = "0" ] && echo "卸载后无残留" || exit 1
    ' >>"$LOG" 2>&1; then
    echo "[yunx] 卸载或清理校验失败" | tee -a "$LOG"
    tail -30 "$LOG"
    exit 1
fi

echo "[yunx] RPM 安装/启动/卸载验证通过（临时镜像保留：$IMG_INSTALLED）" | tee -a "$LOG"
echo "[yunx] 日志：$LOG"
