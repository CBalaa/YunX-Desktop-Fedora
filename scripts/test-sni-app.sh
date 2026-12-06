#!/usr/bin/env bash
# SNI 托盘 Java 集成测试：dbus + mock watcher + SniTray.start/Activate。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
IMAGE="yunx-portal:test"
LOG="$YUNX_LOGDIR/sni-app-test.log"
: > "$LOG"
YUNX_DEV_IMAGE="$IMAGE" \
YUNX_TEST_ARGS="--rerun-tasks" \
YUNX_TEST_INIT="/workdir/scripts/test-support/sni-prelude.sh" \
YUNX_PODMAN_ARGS="--user 1001 --security-opt seccomp=unconfined -e YUNX_SNI_TRAY_TEST=1 -e YUNX_SNI_TRAY=1 -e YUNX_SNI_TRAY_HELPER=/workdir/scripts/test-support/sni_tray.py -e YUNX_SNI_REGISTERED_FILE=/tmp/sni-registered.json -e YUNX_TEST_INIT=/workdir/scripts/test-support/sni-prelude.sh" \
    "$YUNX_ROOT/scripts/test-linux.sh" 2>&1 | tee -a "$LOG"
echo "SNI 托盘 Java 集成测试完成" | tee -a "$LOG"
