#!/usr/bin/env bash
# 测试容器内启动 dbus + mock Portal Settings，供 LinuxColorScheme 测试使用。
set -euo pipefail
eval "$(dbus-launch --sh-syntax)"
export DBUS_SESSION_BUS_ADDRESS
python3 /workdir/scripts/test-support/mock-portal-settings.py >/tmp/mock-settings.log 2>&1 &
for _ in $(seq 1 30); do
    gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.freedesktop.portal.Desktop 2>/dev/null | grep -q "(true," && break
    sleep 0.2
done
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.NameHasOwner org.freedesktop.portal.Desktop | grep -q "(true," \
    || { echo "[prelude] mock portal settings 启动失败"; cat /tmp/mock-settings.log; exit 1; }
echo "[prelude] mock portal settings 就绪"
