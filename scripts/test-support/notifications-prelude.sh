#!/usr/bin/env bash
# 测试容器内启动 dbus + mock 通知守护。
set -euo pipefail
eval "$(dbus-launch --sh-syntax)"
export DBUS_SESSION_BUS_ADDRESS
rm -f /tmp/notifications.log
python3 /workdir/scripts/test-support/mock-notifications.py /tmp/notifications.log >/tmp/mock-notifications.out 2>&1 &
for _ in $(seq 1 30); do
    gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.freedesktop.Notifications 2>/dev/null | grep -q "(true," && break
    sleep 0.2
done
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.NameHasOwner org.freedesktop.Notifications | grep -q "(true," \
    || { echo "[prelude] mock notifications 启动失败"; cat /tmp/mock-notifications.out; exit 1; }
echo "[prelude] mock notifications 就绪"
