#!/usr/bin/env bash
# Gopeed Linux 内核真实启动验证（Phase 3.4）。
# 下载官方 linux-amd64 web 内核 → 解包 → 以 GopeedEngine 相同参数启动
# （-A 127.0.0.1 -P <port> -d <storage>）→ 请求 /api/v1/info → 停止。
# 日志：build/logs/gopeed-linux-test.log；不修改宿主。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

YUNX_PODMAN_ARGS="--shm-size=512m" \
yunx_in_container bash -lc '
set -uo pipefail
mkdir -p /workdir/build/logs
LOG=/workdir/build/logs/gopeed-linux-test.log
: > "$LOG"
VERSION="v2.0.0"
ASSET="gopeed-web-${VERSION}-linux-amd64.zip"
URL="https://github.com/GopeedLab/gopeed/releases/download/${VERSION}/${ASSET}"
MIRROR="https://cdn.gh-proxy.org/${URL}"

echo "=== [1] 下载官方 Linux 内核：$ASSET" | tee -a "$LOG"
if ! curl -fsSL --retry 2 --retry-delay 3 -o /tmp/gopeed.zip "$URL" >>"$LOG" 2>&1; then
    echo "直连失败，改用镜像" | tee -a "$LOG"
    curl -fsSL --retry 2 --retry-delay 3 -o /tmp/gopeed.zip "$MIRROR" >>"$LOG" 2>&1 || { echo "下载失败"; exit 1; }
fi
ls -l /tmp/gopeed.zip | tee -a "$LOG"

echo "=== [2] 解包并检查二进制" | tee -a "$LOG"
rm -rf /tmp/gopeed-pkg && mkdir -p /tmp/gopeed-pkg
unzip -q /tmp/gopeed.zip -d /tmp/gopeed-pkg
BIN=$(find /tmp/gopeed-pkg -type f -name gopeed | head -1)
[ -n "$BIN" ] || { echo "压缩包中没有 gopeed"; find /tmp/gopeed-pkg | head -20; exit 1; }
chmod +x "$BIN"
file "$BIN" | tee -a "$LOG"
echo "bin=$BIN size=$(stat -c %s "$BIN")" | tee -a "$LOG"

echo "=== [3] 以应用相同参数启动内核" | tee -a "$LOG"
PORT=18999
mkdir -p /tmp/gopeed-data
"$BIN" -A 127.0.0.1 -P "$PORT" -d /tmp/gopeed-data >/tmp/gopeed-run.log 2>&1 &
GOPEED_PID=$!
INFO=""
for _ in $(seq 1 40); do
    INFO=$(python3 -c "import urllib.request; print(urllib.request.urlopen(\"http://127.0.0.1:$PORT/api/v1/info\", timeout=2).read().decode(\"utf-8\",\"replace\"))" 2>/dev/null || true)
    [ -n "$INFO" ] && break
    sleep 1
done
echo "/api/v1/info: ${INFO:-（无响应）}" | tee -a "$LOG"
kill "$GOPEED_PID" 2>/dev/null || true
sleep 1
kill -KILL "$GOPEED_PID" 2>/dev/null || true

if [ -n "$INFO" ]; then
    echo "Gopeed Linux 内核启动验证通过" | tee -a "$LOG"
    exit 0
fi
echo "Gopeed Linux 内核启动失败；子进程日志：" | tee -a "$LOG"
tail -40 /tmp/gopeed-run.log | tee -a "$LOG"
exit 1
'
echo "[yunx] 日志：$YUNX_LOGDIR/gopeed-linux-test.log"
