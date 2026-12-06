#!/usr/bin/env bash
# LinuxColorScheme 真实 gdbus 路径测试：dbus + mock Portal Settings。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
IMAGE="yunx-portal:test"
LOG="$YUNX_LOGDIR/portal-settings-test.log"
: > "$LOG"
YUNX_DEV_IMAGE="$IMAGE" \
YUNX_TEST_ARGS="--rerun-tasks" \
YUNX_TEST_INIT="/workdir/scripts/test-support/settings-prelude.sh" \
YUNX_PODMAN_ARGS="--user 1001 -e YUNX_PORTAL_SETTINGS_TEST=1 -e YUNX_TEST_INIT=/workdir/scripts/test-support/settings-prelude.sh" \
    "$YUNX_ROOT/scripts/test-linux.sh" 2>&1 | tee -a "$LOG"
echo "Portal Settings 测试完成" | tee -a "$LOG"
