#!/usr/bin/env bash
# 真实 Chromium Cookies 库 + Secret Service 口令分支（T-034）。
# 启动 gnome-keyring 写入固定 Chrome Safe Storage 口令 → 用该口令注入 v10 Cookie →
# 在 niri 测试镜像内启动 keyring 并运行 RealBrowserKeyringCookieImportTest。
# 日志：build/logs/cookie-keyring-test.log。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

PROFILE="$YUNX_ROOT/build/real-browser"
IMAGE="${YUNX_KEYRING_IMAGE:-yunx-niri-test:latest}"
COOKIES="$PROFILE/chromium/Default/Cookies"
PASS="yunx-keyring-pass"
mkdir -p "$YUNX_ROOT/build/logs"
LOG="$YUNX_ROOT/build/logs/cookie-keyring-test.log"
: > "$LOG"

if [ ! -f "$COOKIES" ]; then
    echo "[yunx] 缺少真实浏览器 profile，请先运行 scripts/test-cookie-real.sh" | tee -a "$LOG"
    exit 1
fi

echo "=== [1] 注入 keyring 口令加密的 Cookie（.115.com UID）" | tee -a "$LOG"
python3 "$YUNX_ROOT/scripts/test-support/inject-chrome-cookie.py" "$COOKIES" .115.com UID keyring-cookie "$PASS" | tee -a "$LOG"

echo "=== [2] 镜像检查（需要 gnome-keyring/secret-tool）" | tee -a "$LOG"
podman run --rm "$IMAGE" bash -lc 'command -v gnome-keyring-daemon secret-tool dbus-launch' | tee -a "$LOG"

echo "=== [3] 在 keyring 会话中运行测试（镜像 $IMAGE）" | tee -a "$LOG"
YUNX_DEV_IMAGE="$IMAGE" \
YUNX_TEST_ARGS="--rerun-tasks" \
YUNX_TEST_INIT="/workdir/scripts/test-support/keyring-prelude.sh" \
YUNX_PODMAN_ARGS="--user 1001 -v $PROFILE:/tmp/real-browser:Z -e YUNX_REAL_BROWSER_DIR=/tmp/real-browser -e XDG_CONFIG_HOME=/tmp/real-browser -e YUNX_REAL_KEYRING_COOKIE_TEST=1 -e YUNX_TEST_INIT=/workdir/scripts/test-support/keyring-prelude.sh" \
    "$YUNX_ROOT/scripts/test-linux.sh" 2>&1 | tee -a "$LOG"
echo "keyring 加密 Cookie 导入验证完成" | tee -a "$LOG"
