#!/usr/bin/env bash
# 通知发送集成测试：dbus + mock org.freedesktop.Notifications。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
IMAGE="yunx-portal:test"
LOG="$YUNX_LOGDIR/notifications-test.log"
: > "$LOG"
YUNX_DEV_IMAGE="$IMAGE" \
YUNX_TEST_ARGS="--rerun-tasks" \
YUNX_TEST_INIT="/workdir/scripts/test-support/notifications-prelude.sh" \
YUNX_PODMAN_ARGS="--user 1001 -e YUNX_NOTIFICATIONS_TEST=1 -e YUNX_NOTIFICATIONS_FILE=/tmp/notifications.log -e YUNX_TEST_INIT=/workdir/scripts/test-support/notifications-prelude.sh" \
    "$YUNX_ROOT/scripts/test-linux.sh" 2>&1 | tee -a "$LOG"
echo "通知集成测试完成" | tee -a "$LOG"
