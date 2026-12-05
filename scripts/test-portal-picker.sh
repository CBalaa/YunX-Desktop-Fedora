#!/usr/bin/env bash
# XDG Portal 文件选择器客户端协议测试：dbus + mock portal → PortalFileChooserMockTest。
# 前置镜像 yunx-portal:test（Fedora 45 + python3-dbus/gobject），缺失时自动构建。
# 日志：build/logs/portal-picker-test.log。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

IMAGE="yunx-portal:test"
if [ -n "${YUNX_PORTAL_IMAGE:-}" ]; then IMAGE="$YUNX_PORTAL_IMAGE"; fi
LOG="$YUNX_ROOT/build/logs/portal-picker-test.log"
mkdir -p "$YUNX_ROOT/build/logs"
: > "$LOG"

echo "=== [1] 准备 Portal 测试镜像" | tee -a "$LOG"
if ! podman image exists "$IMAGE"; then
    cid=$(podman run -d --security-opt seccomp=unconfined yunx-dev-f45:latest sleep infinity)
    podman exec "$cid" dnf install -y --setopt=install_weak_deps=False python3-dbus python3-gobject >>"$LOG" 2>&1
    podman commit "$cid" "$IMAGE" >/dev/null
    podman rm -f "$cid" >/dev/null
fi

echo "=== [2] 运行 PortalFileChooser 协议测试" | tee -a "$LOG"
YUNX_DEV_IMAGE="$IMAGE" \
YUNX_TEST_ARGS="--rerun-tasks" \
YUNX_TEST_INIT="/workdir/scripts/test-support/portal-prelude.sh" \
YUNX_PODMAN_ARGS="--user 1001 -e YUNX_MOCK_PORTAL=1 -e YUNX_TEST_INIT=/workdir/scripts/test-support/portal-prelude.sh" \
    "$YUNX_ROOT/scripts/test-linux.sh" 2>&1 | tee -a "$LOG"
echo "Portal 文件选择器协议测试完成" | tee -a "$LOG"
