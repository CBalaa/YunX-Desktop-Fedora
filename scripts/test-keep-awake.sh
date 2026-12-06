#!/usr/bin/env bash
# keep-awake 成功/失败测试：假 systemd-inhibit + JUnit。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
IMAGE="yunx-portal:test"
LOG="$YUNX_LOGDIR/keep-awake-test.log"
: > "$LOG"
YUNX_DEV_IMAGE="$IMAGE" \
YUNX_TEST_ARGS="--rerun-tasks" \
YUNX_TEST_INIT="/workdir/scripts/test-support/keepawake-prelude.sh" \
YUNX_PODMAN_ARGS="--user 1001 -e YUNX_KEEP_AWAKE_TEST=1 -e YUNX_TEST_INIT=/workdir/scripts/test-support/keepawake-prelude.sh" \
    "$YUNX_ROOT/scripts/test-linux.sh" 2>&1 | tee -a "$LOG"
echo "keep-awake 测试完成" | tee -a "$LOG"
