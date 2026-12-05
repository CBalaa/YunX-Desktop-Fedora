#!/usr/bin/env bash
# 测试容器内启动会话总线 + gnome-keyring，并写入 Chrome Safe Storage 口令。
# 由 scripts/test-cookie-keyring.sh 通过 YUNX_TEST_INIT 注入到 test-linux.sh。
set -euo pipefail
echo "[prelude] 启动 dbus 会话 + gnome-keyring"
eval "$(dbus-launch --sh-syntax)"
export DBUS_SESSION_BUS_ADDRESS
printf "yunx-keyring-pass" | gnome-keyring-daemon --unlock --components=secrets >/tmp/keyring-env 2>/dev/null
eval "$(cat /tmp/keyring-env)"
printf "yunx-keyring-pass" | secret-tool store --label="Chrome Safe Storage" application chrome
GOT=$(secret-tool lookup application chrome)
[ "$GOT" = "yunx-keyring-pass" ] || { echo "[prelude] keyring 读写失败"; exit 1; }
echo "[prelude] keyring 就绪（Chrome Safe Storage 已写入）"
