#!/usr/bin/env bash
# Phase 6 窗口身份探测：Xvfb 下启动应用，读取 WM_CLASS / 窗口名 / _NET_WM 相关属性，
# 为 Niri 窗口规则（app-id 匹配）提供真实数据。
#
# 说明：Niri 对 X11 应用取 WM_CLASS 的 class 段作为 app-id；本脚本用 xdotool 读取，
# 并输出 xwininfo 树，证据写入 build/logs/window-identity.log。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

YUNX_PODMAN_ARGS="--shm-size=1g" \
yunx_in_container bash -lc '
set -uo pipefail
export DISPLAY=:99
export YUNXPC_RENDER_API=SOFTWARE
mkdir -p /workdir/build/logs
LOG=/workdir/build/logs/window-identity.log
: > "$LOG"

Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/workdir/build/logs/wi-xvfb.log 2>&1 &
XVFB_PID=$!
sleep 2
dbus-run-session -- setsid ./gradlew --console=plain :desktop:run >/workdir/build/logs/wi-run.log 2>&1 &
GRADLE_PID=$!

JAVA_PID=""
for _ in $(seq 1 150); do
    for pid in $(pgrep -f "com.yunx.app.MainKt" 2>/dev/null); do
        [ "$pid" = "$$" ] && continue
        case "$(readlink "/proc/$pid/exe" 2>/dev/null)" in
            */java) JAVA_PID=$pid; break ;;
        esac
    done
    [ -n "$JAVA_PID" ] && break
    sleep 1
done
[ -z "$JAVA_PID" ] && { echo "app not started" | tee -a "$LOG"; exit 1; }

WIN_ID=""
for _ in $(seq 1 90); do
    WIN_ID=$(xdotool search --onlyvisible --pid "$JAVA_PID" 2>/dev/null | head -1 || true)
    [ -n "$WIN_ID" ] && break
    sleep 1
done
echo "pid=$JAVA_PID window=$WIN_ID" | tee -a "$LOG"

if [ -n "$WIN_ID" ]; then
    echo "--- xdotool getwindowname:" | tee -a "$LOG"
    xdotool getwindowname "$WIN_ID" 2>&1 | tee -a "$LOG" || true
    echo "--- xdotool getwindowclassname:" | tee -a "$LOG"
    xdotool getwindowclassname "$WIN_ID" 2>&1 | tee -a "$LOG" || true
    echo "--- xdotool getwindowgeometry:" | tee -a "$LOG"
    xdotool getwindowgeometry "$WIN_ID" 2>&1 | tee -a "$LOG" || true
fi

kill -TERM "$JAVA_PID" 2>/dev/null || true
sleep 3
kill -KILL "$JAVA_PID" 2>/dev/null || true
pkill -f "org.gradle.wrapper.GradleWrapperMain :desktop:run" 2>/dev/null || true
kill "$XVFB_PID" 2>/dev/null || true
exit 0
'
echo "[yunx] 窗口身份日志：$YUNX_LOGDIR/window-identity.log"
