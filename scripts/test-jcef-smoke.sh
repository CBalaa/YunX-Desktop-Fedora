#!/usr/bin/env bash
# JCEF 内嵌浏览器冒烟验证（Phase 4.1/4.2）：Xvfb 下以 --jcef-smoke 模式启动，
# 加载指定页面、读取 Cookie、做一次 Cookie 写入/读取回环，然后退出。
#
# 退出码：0 = 日志出现 "SMOKE: done"；1 = 超时/崩溃/无冒烟输出。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

YUNX_PODMAN_ARGS="--shm-size=1g" \
yunx_in_container bash -lc '
set -uo pipefail
export DISPLAY=:99
export YUNXPC_RENDER_API=SOFTWARE
export YUNX_JCEF_SMOKE="https://pan.quark.cn"
mkdir -p /workdir/build/logs

echo "[yunx] 启动 Xvfb"
Xvfb :99 -screen 0 1600x1000x24 -nolisten tcp >/workdir/build/logs/jcef-smoke-xvfb.log 2>&1 &
XVFB_PID=$!
sleep 2

echo "[yunx] JCEF 冒烟：加载 $YUNX_JCEF_SMOKE"
LOG=/workdir/build/logs/jcef-smoke.log
timeout 600 dbus-run-session -- setsid ./gradlew --console=plain :desktop:run >"$LOG" 2>&1
EXIT=$?
echo "[yunx] :desktop:run 退出码: $EXIT"

echo "[yunx] SMOKE 输出："
grep -a "SMOKE" "$LOG" | tail -12 || true

kill "$XVFB_PID" 2>/dev/null || true
pkill -f "org.gradle.wrapper.GradleWrapperMain :desktop:run" 2>/dev/null || true

if grep -qa "SMOKE: done" "$LOG"; then
    echo "[yunx] JCEF 冒烟通过"
    exit 0
fi
echo "[yunx] JCEF 冒烟失败（日志：$LOG）"
tail -60 "$LOG" || true
exit 1
'
