#!/usr/bin/env bash
# 真实 Wayland 会话集成验证（Phase 6 / DoD「实际 Fedora + Niri 环境启动退出」）。
#
# 方式：容器内 Xvfb 提供 X11；niri 以嵌套方式（winit X11 后端）运行成真实 Wayland 合成器，
#       xwayland-satellite 把 X11 应用接入该会话，Noctalia 作为 Wayland shell/通知守护运行。
# 验证：应用在 Niri 会话内启动、niri 识别窗口/app-id、通知守护可接收、yunxctl 控制、正常退出、截图。
#
# 前置：scripts/build-niri-test-image.sh；scripts/package-linux.sh（app-image）。
# 应用以 uid 1001 运行（镜像默认 USER root，必须显式 --user 1001）。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
export YUNX_DEV_IMAGE="${YUNX_NIRI_IMAGE:-yunx-niri-test:latest}"

APP_IMAGE_DIR=$(ls -d "$YUNX_ROOT"/build/dist/yunx-desktop-*/app 2>/dev/null | head -1 || true)
if [ -z "$APP_IMAGE_DIR" ] || [ ! -x "$APP_IMAGE_DIR/bin/yunx-desktop" ]; then
    echo "[yunx] 未找到 app-image，请先运行 scripts/package-linux.sh" >&2
    exit 1
fi
echo "[yunx] 使用 app-image: $APP_IMAGE_DIR"

podman run --rm --userns=keep-id --user 1001 \
    -v "$YUNX_ROOT:/workdir:Z" \
    -e HOME=/home/yunx -e LANG=C.UTF-8 -e LC_ALL=C.UTF-8 \
    -e YUNXPC_RENDER_API=SOFTWARE -e LIBGL_ALWAYS_SOFTWARE=1 \
    ${YUNX_STRACE:+-e YUNX_STRACE --cap-add=SYS_PTRACE --security-opt seccomp=unconfined} \
    --shm-size=2g -w /home/yunx "$YUNX_DEV_IMAGE" bash -lc '
set -uo pipefail
LOG=/workdir/build/logs/wayland-niri-test.log
: > "$LOG"
APP_IMAGE=$(ls -d /workdir/build/dist/yunx-desktop-*/app | head -1)
export XDG_RUNTIME_DIR=/tmp/xdg-runtime
export XDG_CACHE_HOME=/tmp/xdg-cache
export XDG_CONFIG_HOME=/home/yunx/.config
export DISPLAY=:99
export LIBGL_ALWAYS_SOFTWARE=1
export PATH="/workdir/scripts:$PATH"
mkdir -p "$XDG_RUNTIME_DIR" "$XDG_CACHE_HOME"
chmod 700 "$XDG_RUNTIME_DIR"

NOCTALIA_PID=""
XWLSAT_PID=""
NIRI_PID=""
XVFB_PID=""
DBUS_PID=""

cleanup() {
    kill ${NOCTALIA_PID:+$NOCTALIA_PID} ${XWLSAT_PID:+$XWLSAT_PID} ${NIRI_PID:+$NIRI_PID} ${XVFB_PID:+$XVFB_PID} ${DBUS_PID:+$DBUS_PID} 2>/dev/null || true
    sleep 1
    cp /tmp/noctalia-strace.log /workdir/build/logs/noctalia-strace.log 2>/dev/null || true
    sleep 1
    kill -9 "$NOCTALIA_PID" "$XWLSAT_PID" "$NIRI_PID" "$XVFB_PID" 2>/dev/null || true
    [ -n "${DBUS_PID:-}" ] && kill "$DBUS_PID" 2>/dev/null || true
}
trap cleanup EXIT

echo "=== [0] 会话总线（dbus-launch）" | tee -a "$LOG"
eval "$(dbus-launch --sh-syntax)"
DBUS_PID="$DBUS_SESSION_BUS_PID"
echo "DBUS_SESSION_BUS_ADDRESS=$DBUS_SESSION_BUS_ADDRESS" | tee -a "$LOG"

echo "=== [1] Xvfb（嵌套合成器的 X11 后端）" | tee -a "$LOG"
Xvfb :99 -screen 0 1920x1080x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
XVFB_PID=$!
sleep 2
xdpyinfo -display :99 >/dev/null 2>&1 || { echo "Xvfb 不可用"; exit 1; }

echo "=== [2] 启动嵌套 niri" | tee -a "$LOG"
mkdir -p "$XDG_CONFIG_HOME/niri"
[ -f "$XDG_CONFIG_HOME/niri/config.kdl" ] || printf "// 自动生成的测试配置\n" > "$XDG_CONFIG_HOME/niri/config.kdl"
niri > /workdir/build/logs/niri.log 2>&1 &
NIRI_PID=$!
WAYLAND_SOCK=""
for _ in $(seq 1 60); do
    WAYLAND_SOCK=$(find "$XDG_RUNTIME_DIR" -maxdepth 3 -type s -name "wayland*" 2>/dev/null | head -1 || true)
    [ -n "$WAYLAND_SOCK" ] && break
    sleep 1
done
echo "wayland socket=$WAYLAND_SOCK" | tee -a "$LOG"
if [ -z "$WAYLAND_SOCK" ]; then
    echo "[niri] 未创建 Wayland socket（嵌套运行失败）" | tee -a "$LOG"
    tail -40 /workdir/build/logs/niri.log | tee -a "$LOG"
    exit 2
fi
export WAYLAND_DISPLAY="$(basename "$WAYLAND_SOCK")"
# niri 的 IPC socket 是独立的（日志：IPC listening on /tmp/.../niri.wayland-1.<pid>.sock）
NIRI_IPC=$(find "$XDG_RUNTIME_DIR" -maxdepth 2 -type s -name "niri.*.sock" 2>/dev/null | head -1 || true)
export NIRI_SOCKET="$NIRI_IPC"
echo "NIRI_SOCKET=$NIRI_SOCKET" | tee -a "$LOG"
sleep 2
echo "niri version: $(niri msg version 2>&1 | head -1)" | tee -a "$LOG"
if ! niri msg version >/dev/null 2>&1; then
    echo "[niri] IPC 不可用" | tee -a "$LOG"
    tail -40 /workdir/build/logs/niri.log | tee -a "$LOG"
    exit 3
fi

echo "=== [3] 启动 Noctalia（Wayland shell + 通知守护）" | tee -a "$LOG"
# 先把插件放进用户本地数据目录（local source root），绕过 path 源导出，直接验证运行时脚本
PLUGIN_SRC=/workdir/packaging/noctalia-plugin/desktop
LOCAL_PLUGIN_ROOT="$HOME/.local/share/noctalia/plugins"
mkdir -p "$LOCAL_PLUGIN_ROOT/yunx"
cp -a "$PLUGIN_SRC" "$LOCAL_PLUGIN_ROOT/yunx/desktop"
echo "本地插件已放置：$(find "$LOCAL_PLUGIN_ROOT" -maxdepth 4 -type f | wc -l) 个文件" | tee -a "$LOG"
# 应用图标放进用户图标主题，供 Noctalia tray 按 IconName 解析
mkdir -p "$HOME/.local/share/icons/hicolor/256x256/apps" "$HOME/.local/share/icons/hicolor/48x48/apps"
ICON_PNG=$(find "$APP_IMAGE" -maxdepth 3 -name "yunx-desktop.png" -o -maxdepth 3 -name "yunx-desktop-256.png" 2>/dev/null | head -1 || true)
[ -n "$ICON_PNG" ] && cp "$ICON_PNG" "$HOME/.local/share/icons/hicolor/256x256/apps/yunx-desktop.png"
[ -n "$ICON_PNG" ] && cp "$ICON_PNG" "$HOME/.local/share/icons/hicolor/48x48/apps/yunx-desktop.png"
gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
echo "用户图标：$(find "$HOME/.local/share/icons" -name 'yunx-desktop.png' | tr "\n" " ")" | tee -a "$LOG"
if [ -n "${YUNX_STRACE:-}" ]; then
    echo "（strace 模式：跟踪 Noctalia openat/access）" | tee -a "$LOG"
    strace -f -e trace=openat,open,access -o /tmp/noctalia-strace.log noctalia > /workdir/build/logs/noctalia.log 2>&1 &
else
    noctalia > /workdir/build/logs/noctalia.log 2>&1 &
fi
NOCTALIA_PID=$!
sleep 6
echo "noctalia alive: $(kill -0 "$NOCTALIA_PID" 2>/dev/null && echo yes || echo no)" | tee -a "$LOG"
OWNER=$(gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus --method org.freedesktop.DBus.NameHasOwner org.freedesktop.Notifications 2>&1 || true)
echo "notifications owner: $OWNER" | tee -a "$LOG"

echo "=== [3b] Noctalia 插件：本地目录 + lint / 启用 / 推送" | tee -a "$LOG"
noctalia plugins lint /workdir/packaging/noctalia-plugin/desktop 2>&1 | tee -a "$LOG"
echo "--- 等待 Noctalia IPC 就绪（最多 60s）" | tee -a "$LOG"
for _ in $(seq 1 60); do
    if noctalia msg plugins list >/tmp/noc-list.log 2>&1; then break; fi
    sleep 1
done
cat /tmp/noc-list.log | tee -a "$LOG" || true
if grep -q "not running" /tmp/noc-list.log; then
    echo "IPC 未就绪；运行时目录 socket：" | tee -a "$LOG"
    find "$XDG_RUNTIME_DIR" -maxdepth 3 -type s 2>/dev/null | tee -a "$LOG"
    pgrep -af noctalia | tee -a "$LOG" || true
fi
echo "--- 本地插件是否出现在列表：" | tee -a "$LOG"
noctalia msg plugins list 2>/dev/null | grep "yunx/desktop" | tee -a "$LOG" || true
echo "--- enable（本地目录插件）：" | tee -a "$LOG"
noctalia msg plugins enable yunx/desktop 2>&1 | tee -a "$LOG"
sleep 3
echo "--- enable 后列表：" | tee -a "$LOG"
noctalia msg plugins list 2>/dev/null | grep "yunx/desktop" | tee -a "$LOG" || true
echo "--- fallback：path 源注册（如本地未生效）：" | tee -a "$LOG"
noctalia msg plugins source add yunx path /workdir/packaging/noctalia-plugin 2>&1 | tee -a "$LOG" || true
echo "--- 等待插件索引（path 源后台导出）" | tee -a "$LOG"
for _ in $(seq 1 30); do
    noctalia msg plugins update yunx >/tmp/noc-update.log 2>&1 || true
    if noctalia msg plugins list 2>/dev/null | grep -q "yunx/desktop"; then break; fi
    sleep 1
done
noctalia msg plugins list 2>/dev/null | grep "yunx/desktop" | tee -a "$LOG" || true
echo "--- enable:" | tee -a "$LOG"
noctalia msg plugins enable yunx/desktop 2>&1 | tee -a "$LOG"
sleep 2
echo "--- list:" | tee -a "$LOG"
noctalia msg plugins list 2>&1 | tee -a "$LOG"
echo "--- push state:" | tee -a "$LOG"
noctalia msg plugin yunx/desktop:bridge all state "42	download" 2>&1 | tee -a "$LOG"
sleep 2
echo "--- panel-toggle（插件面板）:" | tee -a "$LOG"
noctalia msg panel-toggle yunx/desktop:downloads 2>&1 | tee -a "$LOG" || true
sleep 2
import -display :99 -window root /workdir/build/logs/noctalia-panel-shot.png 2>/dev/null || true
echo "panel 截图：$(stat -c %s /workdir/build/logs/noctalia-panel-shot.png 2>/dev/null || echo 0) bytes" | tee -a "$LOG"

echo "--- 将插件 widget 加入 bar.end 并截图" | tee -a "$LOG"
noctalia msg config-set bar.default.end "[\"media\",\"tray\",\"notifications\",\"yunx/desktop:status\"]" 2>&1 | tee -a "$LOG" || true
noctalia msg config-reload 2>&1 | tee -a "$LOG" || true
sleep 3
import -display :99 -window root /workdir/build/logs/noctalia-bar-shot.png 2>/dev/null || true
echo "bar 截图：$(stat -c %s /workdir/build/logs/noctalia-bar-shot.png 2>/dev/null || echo 0) bytes" | tee -a "$LOG"

echo "--- noctalia 日志中的插件相关行:" | tee -a "$LOG"
grep -i -E "plugin|yunx" /workdir/build/logs/noctalia.log 2>/dev/null | tail -25 | tee -a "$LOG"
    echo "--- 等待导出完成（parse 错误在 enable 后约 40s 出现）" | tee -a "$LOG"
sleep 20
echo "--- noctalia 数据/状态目录中的插件文件:" | tee -a "$LOG"
find "$HOME/.local/share/noctalia" "$HOME/.local/state/noctalia" -maxdepth 6 -name "plugin.toml" 2>/dev/null | tee -a "$LOG"
find "$HOME/.local/share/noctalia/plugins" -maxdepth 5 2>/dev/null | head -40 | tee -a "$LOG" || true
echo "--- 导出后的 plugin.toml 头部:" | tee -a "$LOG"
for f in $(find "$HOME/.local/share/noctalia" -maxdepth 6 -name "plugin.toml" 2>/dev/null | head -2); do
    echo "==== $f" | tee -a "$LOG"
    head -25 "$f" 2>&1 | tee -a "$LOG" || true
done
echo "--- noctalia.log 最后 25 行:" | tee -a "$LOG"
tail -25 /workdir/build/logs/noctalia.log 2>/dev/null | sed -e "s/\x1b\[[0-9;]*m//g" | tee -a "$LOG"
cp /tmp/noctalia-strace.log /workdir/build/logs/noctalia-strace.log 2>/dev/null || true
echo "strace 行数：$(wc -l </tmp/noctalia-strace.log 2>/dev/null || echo 0)" | tee -a "$LOG"


echo "=== [4] X11 接入（niri 26.04 自带 Xwayland，监听 :0）" | tee -a "$LOG"
for _ in $(seq 1 30); do [ -S /tmp/.X11-unix/X0 ] && break; sleep 1; done
if [ ! -S /tmp/.X11-unix/X0 ]; then
    echo "niri 未提供 X11 socket，手动启动 xwayland-satellite" | tee -a "$LOG"
    xwayland-satellite :0 > /workdir/build/logs/xwlsat.log 2>&1 &
    XWLSAT_PID=$!
    for _ in $(seq 1 30); do [ -S /tmp/.X11-unix/X0 ] && break; sleep 1; done
fi
echo "X11 sockets: $(ls /tmp/.X11-unix/ 2>/dev/null | tr "\n" " ")" | tee -a "$LOG"

echo "=== [5] 在 Niri 会话中启动应用（经 XWayland，DISPLAY=:0）" | tee -a "$LOG"
export DISPLAY=:0
"$APP_IMAGE/bin/yunx-desktop" > /workdir/build/logs/wayland-app.log 2>&1 &
app_launcher=$!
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
echo "app pid=$JAVA_PID" | tee -a "$LOG"
APP_ENV=$(tr "\0" "\n" < "/proc/$JAVA_PID/environ" 2>/dev/null | grep _JAVA_AWT_WM_NONREPARENTING || true)
echo "app env: $APP_ENV" | tee -a "$LOG"
if [ -z "$JAVA_PID" ]; then tail -40 /workdir/build/logs/wayland-app.log | tee -a "$LOG"; exit 4; fi

WIN_ID=""
for _ in $(seq 1 90); do
    WIN_ID=$(DISPLAY=:0 xdotool search --onlyvisible --pid "$JAVA_PID" 2>/dev/null | head -1 || true)
    [ -n "$WIN_ID" ] && break
    sleep 1
done
echo "app X11 window=$WIN_ID" | tee -a "$LOG"
import -display :99 -window root /workdir/build/logs/window-resize-after.png 2>/dev/null || true
if [ -n "$WIN_ID" ]; then
    echo "--- 窗口 resize 冒烟（平铺窗口外再改尺寸）" | tee -a "$LOG"
    DISPLAY=:0 xdotool windowsize "$WIN_ID" 900 700 2>&1 | tee -a "$LOG" || true
    sleep 1
    import -display :99 -window root /workdir/build/logs/window-resize-shot.png 2>/dev/null || true
fi
echo "--- niri windows:" | tee -a "$LOG"
niri msg --json windows 2>&1 | head -c 500 | tee -a "$LOG"; echo | tee -a "$LOG"

echo "=== [6] 通知 + 控制接口" | tee -a "$LOG"
notify-send "YunX 测试通知" "来自 Wayland 会话的测试" 2>&1 | tee -a "$LOG" || true
python3 /workdir/scripts/yunxctl status 2>&1 | tee -a "$LOG" || true
python3 /workdir/scripts/yunxctl show 2>&1 | tee -a "$LOG" || true

import -display :99 -window root /workdir/build/logs/wayland-niri-shot.png 2>/dev/null || true
grim "$WAYLAND_DISPLAY" /workdir/build/logs/wayland-niri-shot.grim.png 2>/dev/null || true

echo "=== [6a] SNI 托盘注册检查" | tee -a "$LOG"
SNI_ITEMS=$(gdbus call --session --dest org.kde.StatusNotifierWatcher --object-path /StatusNotifierWatcher --method org.freedesktop.DBus.Properties.Get org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>&1 || true)
echo "SNI watcher items: $SNI_ITEMS" | tee -a "$LOG"
SNI_SERVICE=$(printf '%s' "$SNI_ITEMS" | grep -o 'org\.kde\.StatusNotifierItem-[0-9-]*' | head -1 || true)
echo "SNI service=$SNI_SERVICE" | tee -a "$LOG"

echo "=== [6b] Niri IPC 窗口聚焦验证（alacritty 抢焦点 → yunxctl show 抢回）" | tee -a "$LOG"
WAYLAND_DISPLAY="$WAYLAND_DISPLAY" alacritty >/tmp/alacritty.log 2>&1 &
sleep 3
TERM_ID=$(niri msg --json windows | python3 -c "import json,sys; arr=json.load(sys.stdin); print(next((w[\"id\"] for w in arr if w.get(\"app_id\")==\"Alacritty\"), \"\"))")
echo "alacritty window id=$TERM_ID" | tee -a "$LOG"
if [ -n "$TERM_ID" ]; then
    niri msg action focus-window --id "$TERM_ID" | tee -a "$LOG"
    sleep 1
    echo "聚焦终端后 focused=$(niri msg --json focused-window | head -c 400)" | tee -a "$LOG"
    python3 /workdir/scripts/yunxctl show 2>&1 | tee -a "$LOG" || true
    sleep 2
    echo "yunxctl show 后 focused=$(niri msg --json focused-window | head -c 400)" | tee -a "$LOG"
    echo "--- SNI Activate 事件触发 show（模拟点击托盘）" | tee -a "$LOG"
    if [ -n "$SNI_SERVICE" ]; then
        niri msg action focus-window --id "$TERM_ID" | tee -a "$LOG"
        gdbus call --session --dest "$SNI_SERVICE" --object-path /StatusNotifierItem --method org.kde.StatusNotifierItem.Activate 0 0 2>&1 | tee -a "$LOG" || true
        sleep 2
        echo "SNI Activate 后 focused=$(niri msg --json focused-window | head -c 400)" | tee -a "$LOG"
    else
        echo "SNI service 未解析，跳过 Activate" | tee -a "$LOG"
    fi
    echo "--- 插件 onIpc 事件触发 show（模拟点击）" | tee -a "$LOG"
    niri msg action focus-window --id "$TERM_ID" | tee -a "$LOG"
    sleep 1
    noctalia msg plugin yunx/desktop:status all show 2>&1 | tee -a "$LOG" || true
    sleep 2
    echo "插件 show 事件后 focused=$(niri msg --json focused-window | head -c 400)" | tee -a "$LOG"
else
    echo "警告：alacritty 未创建窗口，跳过聚焦验证" | tee -a "$LOG"
    tail -20 /tmp/alacritty.log | tee -a "$LOG" || true
fi

echo "=== [7] 退出应用" | tee -a "$LOG"
python3 /workdir/scripts/yunxctl quit 2>&1 | tee -a "$LOG" || true
for _ in $(seq 1 30); do kill -0 "$JAVA_PID" 2>/dev/null || break; sleep 1; done
if kill -0 "$JAVA_PID" 2>/dev/null; then kill -KILL "$JAVA_PID" 2>/dev/null || true; fi
echo "app alive after quit: $(kill -0 "$JAVA_PID" 2>/dev/null && echo yes || echo no)" | tee -a "$LOG"

echo "=== [8] 汇总与断言" | tee -a "$LOG"
niri msg --json outputs 2>&1 | head -c 300 | tee -a "$LOG"; echo | tee -a "$LOG"
OK=1
fail() { echo "断言失败：$1" | tee -a "$LOG"; OK=0; }
grep -q "app_id.*com-yunx-app-MainKt" /workdir/build/logs/wayland-niri-test.log || fail "niri 未识别 app-id=com-yunx-app-MainKt"
grep -q "app env: _JAVA_AWT_WM_NONREPARENTING=1" /workdir/build/logs/wayland-niri-test.log || fail "启动器未注入 _JAVA_AWT_WM_NONREPARENTING"
grep -q "0 errors, 0 warnings" /workdir/build/logs/wayland-niri-test.log || fail "Noctalia 插件 lint 未通过"
grep -q "yunxctl show 后 focused=.*com-yunx-app-MainKt" /workdir/build/logs/wayland-niri-test.log || fail "niri IPC 聚焦未切回应用窗口"
grep -q "插件 show 事件后 focused=.*com-yunx-app-MainKt" /workdir/build/logs/wayland-niri-test.log || fail "插件 onIpc show 事件未聚焦应用"
grep -q "SNI watcher items:.*StatusNotifierItem" /workdir/build/logs/wayland-niri-test.log || fail "SNI 托盘未注册到 Noctalia watcher"
grep -q "SNI Activate 后 focused=.*com-yunx-app-MainKt" /workdir/build/logs/wayland-niri-test.log || fail "SNI Activate 未聚焦应用"
grep -q "notifications owner: (true,)" /workdir/build/logs/wayland-niri-test.log || fail "Noctalia 通知守护未注册 org.freedesktop.Notifications"
grep -q "running.*true" /workdir/build/logs/wayland-niri-test.log || fail "yunxctl status 未返回 running:true"
grep -q "app alive after quit: no" /workdir/build/logs/wayland-niri-test.log || fail "应用未按 yunxctl quit 退出"
[ -n "$WIN_ID" ] || fail "应用窗口未出现在 XWayland 上"
[ -s /workdir/build/logs/wayland-niri-shot.png ] || fail "未生成嵌套会话截图"
[ "$OK" = "1" ] && echo "Wayland/Niri 集成验证通过（嵌套 Niri + Noctalia 会话）" | tee -a "$LOG" || { echo "Wayland/Niri 集成验证部分失败（详见日志）" | tee -a "$LOG"; exit 1; }
'
RC=$?
echo "[yunx] wayland test rc=$RC"
exit "$RC"

echo "[yunx] 产物：build/logs/{wayland-niri-test.log,niri.log,noctalia.log,wayland-niri-shot.png}"
