#!/usr/bin/env bash
# 测试容器内启动 dbus + mock SNI watcher，供 SniTray Java 测试使用。
set -euo pipefail
eval "$(dbus-launch --sh-syntax)"
export DBUS_SESSION_BUS_ADDRESS
rm -f /tmp/sni-registered.json
python3 /workdir/scripts/test-support/mock_sni_watcher.py /tmp/sni-registered.json >/tmp/mock-sni.log 2>&1 &
for _ in $(seq 1 20); do
    gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.kde.StatusNotifierWatcher 2>/dev/null | grep -q "(true," && break
    sleep 0.2
done
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.NameHasOwner org.kde.StatusNotifierWatcher | grep -q "(true," \
    || { echo "[prelude] mock SNI watcher 启动失败"; cat /tmp/mock-sni.log; exit 1; }
echo "[prelude] mock SNI watcher 就绪"
