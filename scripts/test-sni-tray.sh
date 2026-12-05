#!/usr/bin/env bash
# SNI helper 协议测试：dbus + mock StatusNotifierWatcher + sni_tray.py。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
LOG="$YUNX_LOGDIR/sni-tray-test.log"
: > "$LOG"
podman run --rm --userns=keep-id --user 1001 -v "$YUNX_ROOT:/workdir:Z" yunx-portal:test bash -lc '
set -uo pipefail
LOG=/workdir/build/logs/sni-tray-test.log
eval "$(dbus-launch --sh-syntax)"
export DBUS_SESSION_BUS_ADDRESS
python3 /workdir/scripts/test-support/mock_sni_watcher.py /tmp/sni-registered.json >/tmp/watcher.log 2>&1 &
sleep 1
python3 /workdir/scripts/test-support/sni_tray.py >/tmp/sni.out 2>/tmp/sni.err &
SNI_PID=$!
for _ in $(seq 1 40); do
    grep -q "ready" /tmp/sni.out 2>/dev/null && break
    sleep 0.25
done
echo "helper ready: $(head -1 /tmp/sni.out)" | tee -a "$LOG"
SERVICE=$(python3 -c "import json;print(json.loads(open(\"/tmp/sni.out\").readline())[\"service\"])" 2>/dev/null || true)
echo "service=$SERVICE" | tee -a "$LOG"
cat /tmp/sni-registered.json 2>/dev/null | tee -a "$LOG"
if [ -n "$SERVICE" ]; then
  gdbus call --session --dest "$SERVICE" --object-path /StatusNotifierItem --method org.kde.StatusNotifierItem.Activate 0 0 | tee -a "$LOG"
  sleep 1
fi
echo "helper events:"; cat /tmp/sni.out | tee -a "$LOG"
grep -q "\"event\": \"show\"" /tmp/sni.out || { echo "SNI Activate 未产生 show 事件"; cat /tmp/sni.err; exit 1; }
kill "$SNI_PID" 2>/dev/null || true
echo "SNI helper 协议验证通过" | tee -a "$LOG"
'
echo "SNI helper 协议测试完成"
