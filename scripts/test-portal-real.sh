#!/usr/bin/env bash
# 真实 XDG Portal 文件选择器端到端测试：Xvfb + xdg-desktop-portal(-gtk) + xdotool 交互。
# 日志：build/logs/portal-real-test.log / portal-real-gradle.log / portal.log。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

IMAGE="yunx-portal-real:test"
if [ -n "${YUNX_PORTAL_REAL_IMAGE:-}" ]; then IMAGE="$YUNX_PORTAL_REAL_IMAGE"; fi
LOG="$YUNX_LOGDIR/portal-real-test.log"
mkdir -p "$YUNX_LOGDIR"
: > "$LOG"

podman run --rm --userns=keep-id --user 1001 --security-opt seccomp=unconfined \
    -v "$YUNX_ROOT:/workdir:Z" \
    -e HOME=/home/yunx -e LANG=C.UTF-8 -e LC_ALL=C.UTF-8 \
    --shm-size=1g "$IMAGE" bash -lc '
set -uo pipefail
LOG=/workdir/build/logs/portal-real-test.log
: > "$LOG"
echo "=== [1] Xvfb + 会话总线 + Portal 服务" | tee -a "$LOG"
Xvfb :99 -screen 0 1280x800x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
XVFB_PID=$!
for _ in $(seq 1 20); do
    DISPLAY=:99 xdpyinfo >/dev/null 2>&1 && break
    sleep 0.5
done
DISPLAY=:99 xdpyinfo >/dev/null 2>&1 && echo "Xvfb 就绪" | tee -a "$LOG" || { echo "Xvfb 启动失败"; cat /tmp/xvfb.log; exit 1; }
export DISPLAY=:99
export GDK_BACKEND=x11 NO_AT_BRIDGE=1
export XDG_RUNTIME_DIR=/tmp/xdg-runtime
mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
eval "$(dbus-launch --sh-syntax)"
export DBUS_SESSION_BUS_ADDRESS
export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"
export XDG_CURRENT_DESKTOP=GNOME XDG_SESSION_TYPE=x11
/usr/libexec/xdg-desktop-portal-gtk >/workdir/build/logs/portal-gtk.log 2>&1 &
sleep 1
/usr/libexec/xdg-desktop-portal -r >/workdir/build/logs/portal-frontend.log 2>&1 &
PORTAL_PID=$!
for _ in $(seq 1 30); do
    gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.freedesktop.portal.Desktop 2>/dev/null | grep -q "(true," && break
    sleep 1
done
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.NameHasOwner org.freedesktop.portal.Desktop | tee -a "$LOG"
echo "portal frontend/backend 日志：" | tee -a "$LOG"; tail -8 /workdir/build/logs/portal-frontend.log | tee -a "$LOG"; tail -8 /workdir/build/logs/portal-gtk.log | tee -a "$LOG"

echo "=== [2] 启动真实 Portal 测试并自动操作 GTK 对话框" | tee -a "$LOG"
printf "portal test file\n" > /tmp/portal-real.txt
export YUNX_REAL_PORTAL=1
export YUNX_PORTAL_HELPER=/workdir/scripts/test-support/portal_helper.py
./gradlew --console=plain :desktop:test --tests com.yunx.app.util.PortalFileChooserRealTest --rerun-tasks > /workdir/build/logs/portal-real-gradle.log 2>&1 &
GRADLE_PID=$!
WIN=""
for _ in $(seq 1 300); do
    if ! kill -0 "$GRADLE_PID" 2>/dev/null; then break; fi
    WIN=$(xdotool search --onlyvisible --class xdg-desktop-portal-gtk 2>/dev/null | head -1 || true)
    if [ -z "$WIN" ]; then
        WIN=$(xdotool search --onlyvisible --name "Open File" 2>/dev/null | head -1 || true)
    fi
    [ -n "$WIN" ] && break
    sleep 1
done
echo "dialog window=$WIN" | tee -a "$LOG"
if [ -z "$WIN" ]; then echo "当前可见窗口：" | tee -a "$LOG"; xdotool search --onlyvisible --name . 2>/dev/null | while read -r w; do echo "  win=$w name=$(xdotool getwindowname "$w" 2>/dev/null)" | tee -a "$LOG"; done; fi
if [ -n "$WIN" ]; then
    xdotool windowactivate --sync "$WIN" 2>/dev/null || true
    sleep 1
    xdotool key --clearmodifiers ctrl+l
    sleep 1
    xdotool type --delay 30 "/tmp/portal-real.txt"
    sleep 1
    xdotool key Return
    sleep 1
    xdotool key Return 2>/dev/null || true
fi
wait "$GRADLE_PID"
GRADLE_RC=$?
echo "gradle_rc=$GRADLE_RC" | tee -a "$LOG"
tail -15 /workdir/build/logs/portal-real-gradle.log | tee -a "$LOG"
kill "$PORTAL_PID" "$XVFB_PID" 2>/dev/null || true
exit "$GRADLE_RC"
'

if grep -q "BUILD SUCCESSFUL" "$YUNX_LOGDIR/portal-real-gradle.log" 2>/dev/null; then
    echo "真实 Portal 文件选择器验证通过"
else
    echo "真实 Portal 文件选择器验证失败（详见日志）"
    exit 1
fi
