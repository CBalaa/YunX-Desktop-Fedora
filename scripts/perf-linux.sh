#!/usr/bin/env bash
# 性能基线（Phase 9）：Xvfb 下测量「进程启动 → 主窗口可见」耗时与稳定后内存占用。
# 结果写入 build/logs/perf-linux.log，供最终报告引用（容器内软件渲染，非真实 GPU 数值）。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

YUNX_PODMAN_ARGS="--shm-size=1g" \
yunx_in_container bash -lc '
set -uo pipefail
export DISPLAY=:99
export YUNXPC_RENDER_API=SOFTWARE
mkdir -p /workdir/build/logs
LOG=/workdir/build/logs/perf-linux.log
: > "$LOG"

Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/workdir/build/logs/perf-xvfb.log 2>&1 &
XVFB_PID=$!
sleep 2

START_MS=$(date +%s%3N)
dbus-run-session -- setsid ./gradlew --console=plain :desktop:run >/workdir/build/logs/perf-run.log 2>&1 &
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
    sleep 0.2
done
[ -z "$JAVA_PID" ] && { echo "perf: app not started" | tee -a "$LOG"; exit 1; }
JAVA_START_MS=$(date +%s%3N)

WIN_ID=""
for _ in $(seq 1 600); do
    WIN_ID=$(xdotool search --onlyvisible --pid "$JAVA_PID" 2>/dev/null | head -1 || true)
    [ -n "$WIN_ID" ] && break
    sleep 0.1
done
WIN_MS=$(date +%s%3N)
echo "java_pid=$JAVA_PID" | tee -a "$LOG"
echo "gradle+launcher overhead ms=$((JAVA_START_MS - START_MS))" | tee -a "$LOG"
if [ -n "$WIN_ID" ]; then
    echo "java → window visible ms=$((WIN_MS - JAVA_START_MS))" | tee -a "$LOG"
else
    echo "window not found" | tee -a "$LOG"
fi

sleep 8
if [ -n "$JAVA_PID" ] && kill -0 "$JAVA_PID" 2>/dev/null; then
    echo "RSS(MB) 主进程: $(ps -o rss= -p "$JAVA_PID" | awk "{printf \"%.1f\", \$1/1024}")" | tee -a "$LOG"
    echo "线程数: $(ps -o thcount= -p "$JAVA_PID" | tr -d " ")" | tee -a "$LOG"
fi

kill -TERM "$JAVA_PID" 2>/dev/null || true
sleep 3
kill -KILL "$JAVA_PID" 2>/dev/null || true
pkill -f "org.gradle.wrapper.GradleWrapperMain :desktop:run" 2>/dev/null || true
kill "$XVFB_PID" 2>/dev/null || true
wait "$GRADLE_PID" 2>/dev/null || true
exit 0
'
echo "[yunx] 性能基线：$YUNX_LOGDIR/perf-linux.log"
