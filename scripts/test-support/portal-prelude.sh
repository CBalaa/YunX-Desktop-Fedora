#!/usr/bin/env bash
# 测试容器内启动 dbus 会话 + mock XDG Portal，供 PortalFileChooser 协议测试使用。
set -euo pipefail
eval "$(dbus-launch --sh-syntax)"
export DBUS_SESSION_BUS_ADDRESS
python3 /workdir/scripts/test-support/mock-portal.py "file:///tmp/portal-ok.txt" >/tmp/mock-portal.log 2>&1 &
for _ in $(seq 1 20); do
    if gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.freedesktop.portal.Desktop 2>/dev/null | grep -q "(true,"; then
        break
    fi
    sleep 0.2
done
gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.NameHasOwner org.freedesktop.portal.Desktop | grep -q "(true," \
    || { echo "[prelude] mock portal 启动失败"; cat /tmp/mock-portal.log; exit 1; }
echo "[prelude] mock portal 就绪"
