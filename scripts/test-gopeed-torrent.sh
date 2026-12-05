#!/usr/bin/env bash
# Gopeed 应用内任务链路真实验证（Phase 3.4）：预置官方 Linux 内核 → 强制引擎（测试钩子）
# → 经 yunxctl add 入队 HTTP 下载 → 轮询进度 → pause/resume → 完成并校验 SHA256 → quit。
#
# 日志：build/logs/gopeed-torrent-test.log；引擎日志：<dataDir>/gopeed/gopeed.log。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

CACHE="$YUNX_ROOT/build/cache"
mkdir -p "$CACHE"
ZIP="$CACHE/gopeed-web-v2.0.0-linux-amd64.zip"
URL="https://github.com/GopeedLab/gopeed/releases/download/v2.0.0/gopeed-web-v2.0.0-linux-amd64.zip"
MIRROR="https://cdn.gh-proxy.org/$URL"
if [ ! -s "$ZIP" ]; then
    echo "[yunx] 下载 Gopeed 内核到缓存：$ZIP"
    curl -fsSL --retry 2 --retry-delay 3 -o "$ZIP" "$URL" || curl -fsSL --retry 2 --retry-delay 3 -o "$ZIP" "$MIRROR"
fi
ls -l "$ZIP"

YUNX_PODMAN_ARGS="--shm-size=1g" \
yunx_in_container bash -lc '
set -uo pipefail
export DISPLAY=:99
export YUNXPC_RENDER_API=SOFTWARE
export XDG_RUNTIME_DIR=/tmp/xdg-runtime
export HOME=/home/yunx
export PATH="/workdir/scripts:$PATH"
export YUNX_DOWNLOAD_ENGINE=gopeed
mkdir -p "$XDG_RUNTIME_DIR" /tmp/yunx-dl-torrent
chmod 700 "$XDG_RUNTIME_DIR"
mkdir -p /workdir/build/logs
LOG=/workdir/build/logs/gopeed-torrent-test.log
: > "$LOG"
CTL="python3 /workdir/scripts/yunxctl"
HELPER=/workdir/scripts/test-support

echo "=== [0] 预置 Gopeed 内核到应用数据目录" | tee -a "$LOG"
DATA="$HOME/.local/share/yunx-desktop/gopeed"
mkdir -p "$DATA/bin"
unzip -q -o /workdir/build/cache/gopeed-web-v2.0.0-linux-amd64.zip -d /tmp/gopeed-pkg
cp -f /tmp/gopeed-pkg/gopeed-web-v2.0.0-linux-amd64/gopeed "$DATA/bin/gopeed"
chmod +x "$DATA/bin/gopeed"
echo "内核：$(stat -c %s "$DATA/bin/gopeed") bytes, executable=$(test -x "$DATA/bin/gopeed" && echo yes)" | tee -a "$LOG"

echo "=== [1] 生成 96MB 测试文件并启动限速 HTTP 服务器" | tee -a "$LOG"
head -c 100663296 /dev/zero > /tmp/slow.bin
SRC_SIZE=$(stat -c %s /tmp/slow.bin)
SRC_SHA=$(sha256sum /tmp/slow.bin | cut -d" " -f1)
python3 "$HELPER/slow-http-server.py" /tmp/slow.bin 18080 4000000 >/tmp/slow-server.log 2>&1 &
SERVER_PID=$!
sleep 1
kill -0 "$SERVER_PID" 2>/dev/null || { echo "限速服务器未启动"; exit 1; }
echo "源文件 ${SRC_SIZE}B sha256=$SRC_SHA" | tee -a "$LOG"

echo "=== [1b] 生成带 web seed 的 .torrent" | tee -a "$LOG"
python3 "$HELPER/make-torrent.py" /tmp/slow.bin /tmp/slow.torrent "http://127.0.0.1:18080/slow.bin" | tee -a "$LOG"
ls -l /tmp/slow.torrent | tee -a "$LOG"

echo "=== [2] Xvfb 下启动应用（YUNX_DOWNLOAD_ENGINE=gopeed）" | tee -a "$LOG"
Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
XVFB_PID=$!
sleep 2
dbus-run-session -- setsid ./gradlew --console=plain :desktop:run >/workdir/build/logs/gopeed-torrent-app.log 2>&1 &
GRADLE_PID=$!
find_app_pid() {
    local pid exe
    for pid in $(pgrep -f "com.yunx.app.MainKt" 2>/dev/null); do
        [ "$pid" = "$$" ] && continue
        exe=$(readlink "/proc/$pid/exe" 2>/dev/null)
        case "$exe" in */java) echo "$pid"; return 0 ;; esac
    done
    return 1
}
JAVA_PID=""
for _ in $(seq 1 200); do
    JAVA_PID=$(find_app_pid || true)
    [ -n "$JAVA_PID" ] && break
    sleep 1
done
if [ -z "$JAVA_PID" ]; then echo "应用未启动"; tail -60 /workdir/build/logs/gopeed-torrent-app.log; exit 1; fi
echo "应用 pid=$JAVA_PID" | tee -a "$LOG"
for _ in $(seq 1 120); do
    WIN_ID=$(xdotool search --onlyvisible --pid "$JAVA_PID" 2>/dev/null | head -1 || true)
    [ -n "$WIN_ID" ] && break
    sleep 1
done
echo "窗口 id=$WIN_ID" | tee -a "$LOG"
[ -n "$WIN_ID" ] || { echo "无可见窗口"; exit 1; }

for _ in $(seq 1 60); do $CTL status >/tmp/ctl-status.log 2>&1 && break; sleep 1; done
STATUS=$(cat /tmp/ctl-status.log)
echo "status: $STATUS" | tee -a "$LOG"
echo "$STATUS" | grep -q "running.*true" || { echo "控制接口未就绪"; exit 1; }

echo "=== [3] yunxctl add 入队（应走 Gopeed 引擎）" | tee -a "$LOG"
RESP=$($CTL add "/tmp/slow.torrent" --save-dir /tmp/yunx-dl-torrent)
echo "add -> $RESP" | tee -a "$LOG"
TASK_ID=$(echo "$RESP" | python3 "$HELPER/json-field.py" id 2>/dev/null || true)
[ -n "$TASK_ID" ] || { echo "add 未返回任务 id"; exit 1; }
echo "任务 id=$TASK_ID" | tee -a "$LOG"

echo "=== [4] 等待引擎下载进度 >=5% 后暂停" | tee -a "$LOG"
PCT="0"
for _ in $(seq 1 180); do
    TASKS=$($CTL tasks 2>/dev/null || echo "[]")
    PCT=$(echo "$TASKS" | python3 "$HELPER/task-query.py" "$TASK_ID" percent 2>/dev/null || echo "0")
    if awk -v p="$PCT" "BEGIN{exit !(p>=5)}"; then break; fi
    sleep 1
done
echo "暂停前进度: $PCT%" | tee -a "$LOG"
awk -v p="$PCT" "BEGIN{exit !(p>=5)}" || { echo "引擎下载未推进"; $CTL tasks | tee -a "$LOG"; tail -30 "$HOME/.local/share/yunx-desktop/gopeed/gopeed.log" 2>/dev/null | tee -a "$LOG"; exit 1; }
pgrep -x gopeed >/tmp/gopeed-pid.txt && echo "gopeed 进程 pid=$(cat /tmp/gopeed-pid.txt)" | tee -a "$LOG" || echo "警告：未见 gopeed 进程" | tee -a "$LOG"

echo "=== [5] pause 并验证进度冻结" | tee -a "$LOG"
$CTL pause "$TASK_ID" | tee -a "$LOG"
sleep 2
TASKS=$($CTL tasks)
STATUS_TEXT=$(echo "$TASKS" | python3 "$HELPER/task-query.py" "$TASK_ID" status 2>/dev/null || echo "")
DONE1=$(echo "$TASKS" | python3 "$HELPER/task-query.py" "$TASK_ID" done 2>/dev/null || echo 0)
echo "暂停后状态=$STATUS_TEXT done=$DONE1" | tee -a "$LOG"
[ "$STATUS_TEXT" = "已暂停" ] || { echo "任务未进入已暂停状态"; exit 1; }
sleep 4
TASKS=$($CTL tasks)
DONE2=$(echo "$TASKS" | python3 "$HELPER/task-query.py" "$TASK_ID" done 2>/dev/null || echo 0)
DIFF=$((DONE2 - DONE1))
echo "暂停 4s 后 done $DONE1 -> $DONE2 (diff=$DIFF)" | tee -a "$LOG"
[ "$DIFF" -lt 1048576 ] || { echo "暂停期间仍在下载"; exit 1; }

echo "=== [6] resume 并等待完成" | tee -a "$LOG"
$CTL resume "$TASK_ID" | tee -a "$LOG"
DL_FILE=/tmp/yunx-dl-torrent/slow.bin
for _ in $(seq 1 240); do
    if [ -f "$DL_FILE" ] && [ "$(stat -c %s "$DL_FILE")" = "$SRC_SIZE" ]; then break; fi
    sleep 1
done
[ -f "$DL_FILE" ] || { echo "目标文件不存在"; $CTL tasks | tee -a "$LOG"; tail -30 "$HOME/.local/share/yunx-desktop/gopeed/gopeed.log" 2>/dev/null | tee -a "$LOG"; exit 1; }
DL_SIZE=$(stat -c %s "$DL_FILE")
DL_SHA=$(sha256sum "$DL_FILE" | cut -d" " -f1)
echo "产物 ${DL_SIZE}B sha256=$DL_SHA" | tee -a "$LOG"
[ "$DL_SIZE" = "$SRC_SIZE" ] || { echo "文件大小不一致"; exit 1; }
[ "$DL_SHA" = "$SRC_SHA" ] || { echo "SHA256 不一致"; exit 1; }
FINAL_STATUS=""
for _ in $(seq 1 30); do
    TASKS=$($CTL tasks)
    FINAL_STATUS=$(echo "$TASKS" | python3 "$HELPER/task-query.py" "$TASK_ID" status 2>/dev/null || echo "")
    [ "$FINAL_STATUS" = "已完成" ] && break
    sleep 1
done
echo "最终任务状态=$FINAL_STATUS" | tee -a "$LOG"
[ "$FINAL_STATUS" = "已完成" ] || { echo "任务未标记完成（30s 内）"; exit 1; }

echo "=== [7] 引擎日志证据" | tee -a "$LOG"
ENGINE_LOG="$HOME/.local/share/yunx-desktop/gopeed/gopeed.log"
ls -l "$ENGINE_LOG" 2>/dev/null | tee -a "$LOG" || true
tail -12 "$ENGINE_LOG" 2>/dev/null | tee -a "$LOG" || true
grep -q "GopeedEngine" /workdir/build/logs/gopeed-torrent-app.log 2>/dev/null || echo "（应用日志未含 GopeedEngine 标记）" | tee -a "$LOG"

echo "=== [8] quit 正常退出" | tee -a "$LOG"
$CTL quit | tee -a "$LOG"
for _ in $(seq 1 40); do kill -0 "$JAVA_PID" 2>/dev/null || break; sleep 1; done
kill -0 "$JAVA_PID" 2>/dev/null && { echo "quit 后仍在运行"; kill -KILL "$JAVA_PID"; exit 1; }
echo "应用已正常退出" | tee -a "$LOG"
pgrep -x gopeed >/dev/null && { echo "引擎子进程未退出"; pkill -x gopeed || true; } || echo "引擎子进程已退出" | tee -a "$LOG"

kill "$SERVER_PID" "$XVFB_PID" 2>/dev/null || true
pkill -f "org.gradle.wrapper.GradleWrapperMain :desktop:run" 2>/dev/null || true
echo "Gopeed BT 引擎（.torrent/webseed）链路验证通过" | tee -a "$LOG"
exit 0
'
echo "[yunx] 日志：$YUNX_LOGDIR/gopeed-torrent-test.log"
