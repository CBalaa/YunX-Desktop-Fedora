#!/usr/bin/env bash
# 在 Fedora 45 容器内运行 JVM 单元测试。
#
# 现有测试是纯 JVM 测试（无 UI/原生依赖），运行在容器内即可，不需要 Xvfb。
# 可选环境变量：
# - YUNX_TEST_INIT：容器内 Gradle 前执行的脚本路径（如 keyring 准备脚本）
# - YUNX_TEST_ARGS：追加给 Gradle 的参数（如 --rerun-tasks）
# 日志：<repo>/build/logs/test-linux.log；退出码：0 = 全部通过。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

LOG="/workdir/build/logs/test-linux.log"
INIT=""
if [ -n "${YUNX_TEST_INIT:-}" ]; then
    INIT=". ${YUNX_TEST_INIT}"
fi
EXTRA="${YUNX_TEST_ARGS:-}"
yunx_in_container bash -lc "
set -o pipefail
$INIT
./gradlew --console=plain :desktop:test $EXTRA 2>&1 | tee '$LOG'
"
echo "[yunx] 测试日志：$YUNX_LOGDIR/test-linux.log"
