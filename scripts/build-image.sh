#!/usr/bin/env bash
# 构建 YunX-Linux 的 Fedora 45 开发/构建镜像（含 JDK17、图形运行时库、rpm 打包工具）。
#
# 说明：宿主是 Ubuntu + rootless podman 3.4.4，镜像内是 Fedora 45；旧 seccomp 配置会
# 拦截 fchmodat2 导致 tar 解包失败，所以构建阶段放宽 seccomp（见 DECISIONS.md ADR-014）。

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

mkdir -p "$YUNX_LOGDIR"
LOG="$YUNX_LOGDIR/build-image.log"
echo "[yunx] 构建镜像 $YUNX_IMAGE（日志: $LOG）"
yunx_build_image "$@" 2>&1 | tee "$LOG"
echo "[yunx] 镜像构建完成: $YUNX_IMAGE"
podman image inspect --format "{{.Id}} {{.Size}}" "$YUNX_IMAGE"
