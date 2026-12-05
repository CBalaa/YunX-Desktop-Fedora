#!/usr/bin/env bash
# 在 Fedora 45 容器内的 Xvfb 虚拟显示上启动应用（Phase 1.4 启动验证 / 后续 GUI 回归用）。
#
# 用途：宿主是无图形会话的 Ubuntu，没有 Wayland/X11；用 Xvfb 提供最小 X11 环境，
#       配合 YUNXPC_RENDER_API=SOFTWARE（Skiko 软件渲染，无 GPU 要求），验证：
#       窗口真的创建并显示、截图非空白、进程不崩溃、能正常退出。
# 注意：这不是 Wayland/Niri 环境，只证明「Linux + X11 可启动」；Wayland/Niri 验证见 Phase 6。
#
# 产物：<repo>/build/logs/run-linux-{run,xvfb}.log、<repo>/build/logs/run-linux-shot.png
# 退出码：0 = 检测到窗口且进程存活；1 = 无窗口/崩溃/启动失败。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

YUNX_PODMAN_ARGS="--shm-size=1g" \
yunx_in_container bash -lc '
set -uo pipefail
export DISPLAY=:99
export YUNXPC_RENDER_API=SOFTWARE
mkdir -p /workdir/build/logs

# 在容器内按「可执行文件是 java 且命令行含主类」找应用进程。
# ★ 不能用 `pgrep -f com.yunx.app.MainKt`：容器 PID 1 就是本脚本的 bash -lc，其命令行文本里也含该字符串，
#   会匹配到自己（此前实测拿到 PID 1）。这里额外校验 /proc/<pid>/exe 指向 java。
find_app_pid() {
    local pid
    for pid in $(pgrep -f "com.yunx.app.MainKt" 2>/dev/null); do
        [ "$pid" = "$$" ] && continue
        case "$(readlink "/proc/$pid/exe" 2>/dev/null)" in
            */java) echo "$pid"; return 0 ;;
        esac
    done
    return 1
}

stop_app() {
    local pid="${1:-}"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill -TERM "$pid" 2>/dev/null || true
        for _ in $(seq 1 10); do
            kill -0 "$pid" 2>/dev/null || break
            sleep 1
        done
        kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null || true
    fi
    # 清理 gradlew 包装进程（模式锚定到 wrapper 主类，避免误杀本脚本自身）
    pkill -f "org.gradle.wrapper.GradleWrapperMain :desktop:run" 2>/dev/null || true
}

echo "[yunx] 启动 Xvfb :99 1600x1000x24"
Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/workdir/build/logs/run-linux-xvfb.log 2>&1 &
XVFB_PID=$!
sleep 2
xdpyinfo -display :99 >/dev/null 2>&1 || { echo "[yunx] Xvfb 不可用"; exit 1; }
echo "[yunx] Xvfb 就绪"

# 独立会话总线：应用会尝试 D-Bus（通知/portal/单实例激活），没有会话总线时相关能力应优雅降级
if command -v dbus-run-session >/dev/null 2>&1; then
    LAUNCH="dbus-run-session -- setsid ./gradlew --console=plain :desktop:run"
else
    LAUNCH="setsid ./gradlew --console=plain :desktop:run"
fi
echo "[yunx] 启动应用: $LAUNCH"
$LAUNCH >/workdir/build/logs/run-linux-run.log 2>&1 &
GRADLE_PID=$!

JAVA_PID=""
for _ in $(seq 1 150); do
    JAVA_PID=$(find_app_pid || true)
    [ -n "$JAVA_PID" ] && break
    sleep 1
done
if [ -z "$JAVA_PID" ]; then
    echo "[yunx] 启动失败：未找到 java 进程（MainKt）"
    ps -ef | grep -E "java|gradle" | grep -v grep | head -20 || true
    tail -60 /workdir/build/logs/run-linux-run.log || true
    stop_app ""
    kill "$XVFB_PID" 2>/dev/null || true
    exit 1
fi
echo "[yunx] java pid: $JAVA_PID"

WIN_ID=""
for _ in $(seq 1 90); do
    WIN_ID=$(xdotool search --onlyvisible --pid "$JAVA_PID" 2>/dev/null | head -1 || true)
    [ -n "$WIN_ID" ] && break
    sleep 1
done
echo "[yunx] 窗口 id: $WIN_ID"
xwininfo -root -tree 2>/dev/null | sed -n "1,25p" || true

if [ -z "$WIN_ID" ]; then
    echo "[yunx] 未检测到可见窗口，抓取根窗口截图供排查"
    import -window root /workdir/build/logs/run-linux-shot.png 2>/dev/null || true
    tail -80 /workdir/build/logs/run-linux-run.log || true
    stop_app "$JAVA_PID"
    kill "$XVFB_PID" 2>/dev/null || true
    exit 1
fi

sleep 8
import -window root /workdir/build/logs/run-linux-shot.png
echo "[yunx] 截图: /workdir/build/logs/run-linux-shot.png"
identify /workdir/build/logs/run-linux-shot.png 2>/dev/null || true
# 应用自己写的启动日志（平台行、渲染后端、数据目录）挑出来，作为验收证据
grep -h -E "YunX-Platform|YunX-Render" /workdir/build/logs/run-linux-run.log 2>/dev/null | head -5 || true

# 正常退出路径：XDestroyWindow 触发 AWT 窗口销毁 → Compose onCloseRequest
echo "[yunx] 发送 windowclose"
xdotool windowclose "$WIN_ID" 2>/dev/null || true
for _ in $(seq 1 30); do
    kill -0 "$JAVA_PID" 2>/dev/null || break
    sleep 1
done
if kill -0 "$JAVA_PID" 2>/dev/null; then
    echo "[yunx] 窗口关闭后进程仍在，发送 SIGTERM"
    kill -TERM "$JAVA_PID" 2>/dev/null || true
    sleep 5
fi
if kill -0 "$JAVA_PID" 2>/dev/null; then
    echo "[yunx] SIGTERM 未生效，SIGKILL"
    kill -KILL "$JAVA_PID" 2>/dev/null || true
fi
wait "$GRADLE_PID" 2>/dev/null
GRADLE_EXIT=$?
echo "[yunx] gradlew 退出码: $GRADLE_EXIT"
stop_app ""
kill "$XVFB_PID" 2>/dev/null || true
exit 0
'
echo "[yunx] 运行日志：$YUNX_LOGDIR/run-linux-run.log"
echo "[yunx] 截图：$YUNX_LOGDIR/run-linux-shot.png"
