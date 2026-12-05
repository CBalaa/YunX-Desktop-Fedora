#!/usr/bin/env bash
# 本地控制接口验证（Phase 7.1/7.2）：Xvfb 下启动应用，用 scripts/yunxctl 调用
# status / show / quit，验证 socket 协议与退出流程。
#
# 退出码：0 = 三条命令都符合预期且应用能正常退出；1 = 失败。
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

echo "[yunx] 启动 Xvfb 与应用"
Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/workdir/build/logs/control-xvfb.log 2>&1 &
XVFB_PID=$!
sleep 2
dbus-run-session -- setsid ./gradlew --console=plain :desktop:run >/workdir/build/logs/control-run.log 2>&1 &
GRADLE_PID=$!

JAVA_PID=""
for _ in $(seq 1 150); do
    JAVA_PID=$(find_app_pid || true)
    [ -n "$JAVA_PID" ] && break
    sleep 1
done
[ -z "$JAVA_PID" ] && { echo "[yunx] 应用未启动"; tail -50 /workdir/build/logs/control-run.log; exit 1; }
echo "[yunx] 应用 pid=$JAVA_PID"

# 等控制 socket 出现（应用启动后会立即监听）
CTL="/workdir/scripts/yunxctl"
for _ in $(seq 1 60); do
    if python3 "$CTL" status >/dev/null 2>&1; then break; fi
    sleep 1
  done

echo "[yunx] yunxctl status:"
STATUS=$(python3 "$CTL" status 2>&1) || { echo "[yunx] status 失败: $STATUS"; exit 1; }
echo "$STATUS" | tee /workdir/build/logs/control-status.log

echo "[yunx] yunxctl show:"
SHOW=$(python3 "$CTL" show 2>&1) || { echo "[yunx] show 失败: $SHOW"; exit 1; }
echo "show -> $SHOW"

echo "[yunx] yunxctl quit:"
QUIT=$(python3 "$CTL" quit 2>&1) || { echo "[yunx] quit 失败: $QUIT"; exit 1; }
echo "quit -> $QUIT"

echo "[yunx] 等待应用退出"
for _ in $(seq 1 30); do
    kill -0 "$JAVA_PID" 2>/dev/null || break
    sleep 1
done
if kill -0 "$JAVA_PID" 2>/dev/null; then
    echo "[yunx] quit 后应用仍在运行（强制结束）"
    kill -KILL "$JAVA_PID" 2>/dev/null || true
    QUIT_OK=0
else
    echo "[yunx] 应用已按 quit 命令退出"
    QUIT_OK=1
fi

kill "$XVFB_PID" 2>/dev/null || true
wait "$GRADLE_PID" 2>/dev/null || true
pkill -f "org.gradle.wrapper.GradleWrapperMain :desktop:run" 2>/dev/null || true

if echo "$STATUS" | grep -q "\"running\":true" && [ "$QUIT_OK" = "1" ]; then
    echo "[yunx] 控制接口验证通过"
    exit 0
fi
echo "[yunx] 控制接口验证失败"
grep -a "YunX-Control" /workdir/build/logs/control-run.log | tail -5 || true
exit 1
'
