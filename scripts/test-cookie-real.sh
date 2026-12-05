#!/usr/bin/env bash
# 真实 Chromium Cookies 库端到端验证（T-032 实机版）：
# 用官方 Chromium 生成真实 Cookies DB/加密数据 → 注入 v10 Cookie → 跑 RealBrowserCookieImportTest。
#
# 前置镜像：yunx-chromium:test（Fedora 45 + chromium + openssl；缺失时脚本自动构建）。
# 日志：build/logs/cookie-real-test.log；profile：build/real-browser/chromium/Default/Cookies。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

PROFILE="$YUNX_ROOT/build/real-browser"
IMAGE="${YUNX_CHROMIUM_IMAGE:-yunx-chromium:test}"
COOKIES="$PROFILE/chromium/Default/Cookies"
mkdir -p "$YUNX_ROOT/build/logs"
LOG="$YUNX_ROOT/build/logs/cookie-real-test.log"
: > "$LOG"

echo "=== [1] 准备 Chromium 测试镜像" | tee -a "$LOG"
if ! podman image exists "$IMAGE"; then
    echo "构建 $IMAGE（dnf install chromium openssl）…" | tee -a "$LOG"
    cid=$(podman run -d --security-opt seccomp=unconfined yunx-dev-f45:latest sleep infinity)
    podman exec "$cid" dnf install -y --setopt=install_weak_deps=False chromium openssl >>"$LOG" 2>&1
    podman commit "$cid" "$IMAGE" >/dev/null
    podman rm -f "$cid" >/dev/null
fi

echo "=== [2] 生成/检查真实浏览器 Cookie 库" | tee -a "$LOG"
if [ ! -f "$COOKIES" ]; then
    rm -rf "$PROFILE"
    mkdir -p "$PROFILE"
    podman run --rm --userns=keep-id --user 1001 \
        -v "$YUNX_ROOT:/workdir:Z" -v "$PROFILE:/tmp/profile:Z" "$IMAGE" \
        bash -lc 'python3 /workdir/scripts/test-support/set-cookie-server.py 18123 >/tmp/cs.log 2>&1 & sleep 1; chromium-browser --headless=new --no-sandbox --disable-gpu --user-data-dir=/tmp/profile --dump-dom http://127.0.0.1:18123/ >/tmp/dom.txt 2>/tmp/chrome.log; kill %1 2>/dev/null || true' >>"$LOG" 2>&1
    mkdir -p "$PROFILE/chromium"
    mv "$PROFILE/Default" "$PROFILE/chromium/Default"
    mv "$PROFILE/Local State" "$PROFILE/chromium/" 2>/dev/null || true
fi
ls -l "$COOKIES" | tee -a "$LOG"

echo "=== [3] 注入 v10 Cookie（真实 Chrome 加密规则）" | tee -a "$LOG"
python3 "$YUNX_ROOT/scripts/test-support/inject-chrome-cookie.py" "$COOKIES" | tee -a "$LOG"

echo "=== [4] 运行真实浏览器导入测试" | tee -a "$LOG"
export YUNX_PODMAN_ARGS="-v $PROFILE:/tmp/real-browser:Z -e YUNX_REAL_BROWSER_DIR=/tmp/real-browser -e XDG_CONFIG_HOME=/tmp/real-browser -e YUNX_REAL_COOKIE_TEST=1"
# 强制重跑：环境变量变化 Gradle 不视为输入变化，--rerun-tasks 保证真实执行
YUNX_TEST_LOG=/workdir/build/logs/test-linux.log \
    yunx_in_container bash -lc './gradlew --console=plain :desktop:test --rerun-tasks 2>&1 | tee /workdir/build/logs/test-linux.log' 2>&1 | tee -a "$LOG"
echo "真实 Chromium Cookie 导入验证完成" | tee -a "$LOG"
