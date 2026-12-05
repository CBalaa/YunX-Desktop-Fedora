#!/usr/bin/env bash
# 在 Fedora 45 容器内编译 Linux 版（主源码 + 测试源码）。
#
# 产物：<repo>/desktop/build/classes/kotlin/{main,test}
# 日志：<repo>/build/logs/build-linux.log
# 退出码：0 = 编译成功（Kotlin 警告不视为失败，与上游 Windows 构建一致）。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

TASKS="${*:-:desktop:compileKotlin :desktop:compileTestKotlin}"
LOG="/workdir/build/logs/build-linux.log"

yunx_in_container bash -lc "
set -o pipefail
echo '[yunx] 平台信息:' && uname -a && java -version 2>&1 | head -3
./gradlew --console=plain $TASKS 2>&1 | tee '$LOG'
"
echo "[yunx] 编译日志：$YUNX_LOGDIR/build-linux.log"
