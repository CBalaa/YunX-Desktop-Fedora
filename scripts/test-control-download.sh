#!/usr/bin/env bash
# 真实下载链路 + 控制接口验证（Phase 7 / DoD「核心下载、暂停、恢复、断点续传」）。
#
# 方式：容器内 Xvfb 启动应用（Gradle :desktop:run，编译最新代码）→ 本地限速 HTTP 服务器提供 96MB 文件 →
#       yunxctl add 入队 → 轮询 tasks 观察进度 → pause 暂停并验证进度不再增长 → resume 继续 →
#       完成后校验文件大小与 SHA256 → yunxctl quit 正常退出。
#
# 退出码：0 = 全部断言通过；1 = 失败。日志：build/logs/control-download-test.log。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

YUNX_PODMAN_ARGS="--shm-size=1g" \
yunx_in_container bash -lc '
set -uo pipefail
export DISPLAY=:99
export YUNXPC_RENDER_API=SOFTWARE
export XDG_RUNTIME_DIR=/tmp/xdg-runtime
export HOME=/home/yunx
mkdir -p "$XDG_RUNTIME_DIR" /tmp/yunx-dl
chmod 700 "$XDG_RUNTIME_DIR"
mkdir -p /workdir/build/logs
LOG=/workdir/build/logs/control-download-test.log
: > "$LOG"
CTL="python3 /workdir/scripts/yunxctl"
HELPER=/workdir/scripts/test-support

echo "=== [0] 生成 96MB 测试文件并启动限速 HTTP 服务器" | tee -a "$LOG"
head -c 100663296 /dev/zero > /tmp/slow.bin
SRC_SIZE=$(stat -c %s /tmp/slow.bin)
SRC_SHA=$(sha256sum /tmp/slow.bin | cut -d" " -f1)
python3 "$HELPER/slow-http-server.py" /tmp/slow.bin 18080 4000000 >/tmp/slow-server.log 2>&1 &
SERVER_PID=$!
sleep 1
kill -0 "$SERVER_PID" 2>/dev/null || { echo "限速服务器未启动"; tail -10 /tmp/slow-server.log; exit 1; }
echo "源文件 ${SRC_SIZE}B sha256=$SRC_SHA" | tee -a "$LOG"

echo "=== [1] Xvfb 下启动应用" | tee -a "$LOG"
Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/tmp/xvfb.log 2>&1 &
XVFB_PID=$!
sleep 2
dbus-run-session -- setsid ./gradlew --console=plain :desktop:run >/workdir/build/logs/control-download-app.log 2>&1 &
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
for _ in $(seq 1 180); do
    JAVA_PID=$(find_app_pid || true)
    [ -n "$JAVA_PID" ] && break
    sleep 1
done
if [ -z "$JAVA_PID" ]; then echo "应用未启动"; tail -60 /workdir/build/logs/control-download-app.log; exit 1; fi
echo "应用 pid=$JAVA_PID" | tee -a "$LOG"

WIN_ID=""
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

echo "=== [2] yunxctl add 入队下载" | tee -a "$LOG"
RESP=$($CTL add "http://127.0.0.1:18080/slow.bin" --save-dir /tmp/yunx-dl)
echo "add -> $RESP" | tee -a "$LOG"
TASK_ID=$(echo "$RESP" | python3 "$HELPER/json-field.py" id 2>/dev/null || true)
if [ -z "$TASK_ID" ]; then echo "add 未返回任务 id"; exit 1; fi
echo "任务 id=$TASK_ID" | tee -a "$LOG"

echo "=== [3] 等待进度达到 5% 后暂停" | tee -a "$LOG"
PCT="0"
for _ in $(seq 1 180); do
    TASKS=$($CTL tasks 2>/dev/null || echo "[]")
    PCT=$(echo "$TASKS" | python3 "$HELPER/task-query.py" "$TASK_ID" percent 2>/dev/null || echo "0")
    if awk -v p="$PCT" "BEGIN{exit !(p>=5)}"; then break; fi
    sleep 1
done
echo "暂停前进度: $PCT%" | tee -a "$LOG"
awk -v p="$PCT" "BEGIN{exit !(p>=5)}" || { echo "进度未达到 5%（下载未正常运行）"; $CTL tasks | tee -a "$LOG"; exit 1; }

echo "=== [4] pause 并验证进度停止增长" | tee -a "$LOG"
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
[ "$DIFF" -lt 1048576 ] || { echo "暂停期间仍在下载（断点控制失效）"; exit 1; }

echo "=== [5] resume 并等待完成" | tee -a "$LOG"
$CTL resume "$TASK_ID" | tee -a "$LOG"
DL_FILE=/tmp/yunx-dl/slow.bin
for _ in $(seq 1 240); do
    if [ -f "$DL_FILE" ] && [ "$(stat -c %s "$DL_FILE")" = "$SRC_SIZE" ]; then break; fi
    sleep 1
done
if [ ! -f "$DL_FILE" ]; then echo "目标文件不存在"; $CTL tasks | tee -a "$LOG"; exit 1; fi
DL_SIZE=$(stat -c %s "$DL_FILE")
DL_SHA=$(sha256sum "$DL_FILE" | cut -d" " -f1)
echo "产物 ${DL_SIZE}B sha256=$DL_SHA" | tee -a "$LOG"
[ "$DL_SIZE" = "$SRC_SIZE" ] || { echo "文件大小不一致"; exit 1; }
[ "$DL_SHA" = "$SRC_SHA" ] || { echo "文件 SHA256 不一致（内容损坏）"; exit 1; }
TASKS=$($CTL tasks)
FINAL_STATUS=$(echo "$TASKS" | python3 "$HELPER/task-query.py" "$TASK_ID" status 2>/dev/null || echo "")
echo "最终任务状态=$FINAL_STATUS" | tee -a "$LOG"
[ "$FINAL_STATUS" = "已完成" ] || { echo "任务未标记完成"; exit 1; }

echo "=== [6] open-download-dir（容器内预期可能失败，仅记录）" | tee -a "$LOG"
$CTL open-download-dir 2>&1 | tee -a "$LOG" || true

echo "=== [7] quit 正常退出" | tee -a "$LOG"
$CTL quit | tee -a "$LOG"
for _ in $(seq 1 40); do kill -0 "$JAVA_PID" 2>/dev/null || break; sleep 1; done
if kill -0 "$JAVA_PID" 2>/dev/null; then echo "quit 后仍在运行"; kill -KILL "$JAVA_PID" 2>/dev/null || true; exit 1; fi
echo "应用已正常退出" | tee -a "$LOG"

kill "$SERVER_PID" "$XVFB_PID" 2>/dev/null || true
pkill -f "org.gradle.wrapper.GradleWrapperMain :desktop:run" 2>/dev/null || true
echo "控制接口 + 真实下载链路验证通过" | tee -a "$LOG"
exit 0
'
echo "[yunx] 日志：$YUNX_LOGDIR/control-download-test.log"
