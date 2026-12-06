#!/usr/bin/env bash
# 公开 magnet 的 DHT/tracker 连通性探测（仅记录环境能力，不修改应用）。
set -uo pipefail
cd /home/chh/gitprojects/YunX-Desktop || exit 1
MAGNET="magnet:?xt=urn:btih:08ada5a7a6183aae1e09d831df6748d566095a10&dn=Sintel&tr=http%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce&tr=http%3A%2F%2Ftracker.openbittorrent.com%3A80%2Fannounce"
podman run --rm --userns=keep-id --user 1001 \
  -v /home/chh/gitprojects/YunX-Desktop:/workdir:Z \
  -e MAGNET="$MAGNET" \
  yunx-dev-f45:latest bash -lc '
set -uo pipefail
rm -rf /tmp/gopeed-pkg /tmp/gdata && mkdir -p /tmp/gopeed-pkg /tmp/gdata
unzip -q /workdir/build/cache/gopeed-web-v2.0.0-linux-amd64.zip -d /tmp/gopeed-pkg
BIN=/tmp/gopeed-pkg/gopeed-web-v2.0.0-linux-amd64/gopeed
chmod +x "$BIN"
"$BIN" -A 127.0.0.1 -P 18999 -d /tmp/gdata >/tmp/magnet-gopeed.log 2>&1 &
PID=$!
sleep 3
python3 /workdir/scripts/test-support/gopeed-magnet-probe.py 18999 "$MAGNET"
RC=$?
kill "$PID" 2>/dev/null || true
echo "probe_rc=$RC"
tail -20 /tmp/magnet-gopeed.log
exit "$RC"
'
