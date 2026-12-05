#!/usr/bin/env bash
# 单实例验证（Phase 2.5）：Xvfb 下启动第一个实例，再启动第二个实例，验证：
# - 第二个实例拿到锁失败 → 通过本地 socket 唤醒第一个实例 → 自身快速退出；
# - 第一个实例收到唤醒请求（日志证据）；
# - XDG 目录（数据/配置/运行时）确实被使用。
#
# 退出码：0 = 全部符合预期；1 = 不符合。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

YUNX_PODMAN_ARGS="--shm-size=1g" \
yunx_in_container bash -lc '
set -uo pipefail
export DISPLAY=:99
export YUNXPC_RENDER_API=SOFTWARE
mkdir -p /workdir/build/logs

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

echo "[yunx] 启动 Xvfb"
Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/workdir/build/logs/si-xvfb.log 2>&1 &
XVFB_PID=$!
sleep 2

echo "[yunx] 启动第一个实例"
dbus-run-session -- setsid ./gradlew --console=plain :desktop:run >/workdir/build/logs/si-first.log 2>&1 &
FIRST_GRADLE=$!
FIRST_PID=""
for _ in $(seq 1 150); do
    FIRST_PID=$(find_app_pid || true)
    [ -n "$FIRST_PID" ] && break
    sleep 1
done
[ -z "$FIRST_PID" ] && { echo "[yunx] 第一个实例未启动"; tail -50 /workdir/build/logs/si-first.log; exit 1; }
echo "[yunx] 第一个实例 pid=$FIRST_PID"

# 等窗口出现，确保第一个实例的 socket 监听已就绪
WIN_ID=""
for _ in $(seq 1 90); do
    WIN_ID=$(xdotool search --onlyvisible --pid "$FIRST_PID" 2>/dev/null | head -1 || true)
    [ -n "$WIN_ID" ] && break
    sleep 1
done
echo "[yunx] 第一个实例窗口 id=${WIN_ID:-无}"
if [ -z "$WIN_ID" ]; then echo "[yunx] 第一个实例没有窗口"; exit 1; fi

echo "[yunx] XDG 目录检查"
DATA_DIR="$HOME/.local/share/yunx-desktop"
CONFIG_DIR="$HOME/.config/yunx-desktop"
ls -d "$DATA_DIR" "$CONFIG_DIR/prefs" 2>/dev/null || true
ls -l "${XDG_RUNTIME_DIR:-$HOME/.local/share/yunx-run}/yunx-desktop.sock" 2>/dev/null || echo "[yunx] 未在 XDG_RUNTIME_DIR 找到 socket（可能回退到数据目录）"
find "$HOME" -maxdepth 5 -name "yunx-desktop.sock" -o -maxdepth 5 -name "yunx-desktop.lock" 2>/dev/null | head -5 || true

echo "[yunx] 启动第二个实例（应在唤醒第一个实例后自行退出）"
SECOND_OK=0
if timeout 180 dbus-run-session -- setsid ./gradlew --console=plain :desktop:run >/workdir/build/logs/si-second.log 2>&1; then
    SECOND_OK=1
else
    SECOND_OK=0
fi
if [ "$SECOND_OK" = "1" ]; then echo "[yunx] 第二个实例已自行退出（gradlew 退出码 0）"; else echo "[yunx] 第二个实例异常退出（gradlew 非 0）"; fi

if grep -q "已发送窗口唤醒请求" /workdir/build/logs/si-second.log 2>/dev/null; then
    echo "[yunx] 第二个实例：已发送唤醒请求 ✔"
else
    echo "[yunx] 第二个实例：没有发送唤醒请求 ✘"
    tail -40 /workdir/build/logs/si-second.log
fi
if grep -q "收到第二个实例的窗口唤醒请求" /workdir/build/logs/si-first.log 2>/dev/null; then
    echo "[yunx] 第一个实例：收到唤醒请求 ✔"
else
    echo "[yunx] 第一个实例：没有收到唤醒请求 ✘"
fi
echo "[yunx] 第一个实例仍存活: $(kill -0 "$FIRST_PID" 2>/dev/null && echo yes || echo no)"

import -window root /workdir/build/logs/si-after-wake.png 2>/dev/null || true

echo "[yunx] 清理"
kill -TERM "$FIRST_PID" 2>/dev/null || true
for _ in $(seq 1 15); do kill -0 "$FIRST_PID" 2>/dev/null || break; sleep 1; done
kill -KILL "$FIRST_PID" 2>/dev/null || true
pkill -f "org.gradle.wrapper.GradleWrapperMain :desktop:run" 2>/dev/null || true
wait "$FIRST_GRADLE" 2>/dev/null || true
kill "$XVFB_PID" 2>/dev/null || true

if [ "$SECOND_OK" = "1" ] && grep -q "已发送窗口唤醒请求" /workdir/build/logs/si-second.log 2>/dev/null && grep -q "收到第二个实例的窗口唤醒请求" /workdir/build/logs/si-first.log 2>/dev/null; then
    echo "[yunx] 单实例验证通过"
    exit 0
fi
echo "[yunx] 单实例验证失败"
exit 1
'
