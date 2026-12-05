#!/usr/bin/env bash
# YunX-Linux 脚本公共库：统一 Fedora 45 容器入口与日志约定。
#
# 设计目标（见 docs/porting/DECISIONS.md ADR-013）：
# - 宿主机是 Ubuntu + rootless podman，没有 Fedora 仓库与图形会话；
#   官方编译/测试/打包一律在 fedora:45 镜像内进行，保证与目标发行版 ABI 一致。
# - 容器内以 uid 1001（--userns=keep-id 映射回宿主用户）运行，绝不 root 跑 GUI。
# - Gradle 缓存复用宿主已下载的依赖（挂载 <repo>/.gradle-home），避免每次重新下载。
#
# 已知环境问题（ADR-014）：宿主 podman 3.4.4 的默认 seccomp 配置（2021 年生成）以
# SCMP_ACT_ERRNO 拒绝新 syscall，Fedora 45 的新版 coreutils/tar 在递归改权限或解包时
# 会走到 fchmodat2，被拦截后得到 EPERM（表现为 "Cannot change mode ... Operation not permitted"）。
# 因此**构建镜像**以及**在容器内执行打包/解包类脚本**时必须带 --security-opt seccomp=unconfined；
# 常规编译/单元测试/GUI 启动不需要放宽，保持默认 seccomp 配置。
#
# 用法：在其它脚本里 `source scripts/lib/common.sh`，然后调用 yunx_in_container。

set -euo pipefail

YUNX_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
YUNX_IMAGE="${YUNX_DEV_IMAGE:-yunx-dev-f45:latest}"
YUNX_LOGDIR="$YUNX_ROOT/build/logs"

# 检查镜像存在；不存在时给出构建命令（不自动构建，避免脚本隐式长耗时操作）
yunx_require_image() {
    if ! podman image exists "$YUNX_IMAGE"; then
        echo "[yunx] 缺少开发镜像 $YUNX_IMAGE" >&2
        echo "[yunx] 请先构建: scripts/build-image.sh" >&2
        exit 1
    fi
}

# 构建 Fedora 45 开发镜像（构建阶段以 root 执行，故放宽 seccomp；原因见文件头 ADR-014）。
yunx_build_image() {
    # shellcheck disable=SC2206  # 允许通过环境变量覆盖为多个参数
    local build_args=(${YUNX_BUILD_SECCOMP_OPT:---security-opt seccomp=unconfined})
    podman build \
        "${build_args[@]}" \
        -t "$YUNX_IMAGE" \
        -f "$YUNX_ROOT/containers/Containerfile.yunx-dev-f45" \
        "$YUNX_ROOT/containers" \
        "$@"
}

# 在容器里执行一条命令。工作目录固定 /workdir（= 宿主仓库根）。
#
# 额外参数通过 YUNX_PODMAN_ARGS 传入（例如 GUI 测试时 "-e DISPLAY -v /tmp/.X11-unix"）。
yunx_in_container() {
    yunx_require_image
    mkdir -p "$YUNX_LOGDIR"
    # shellcheck disable=SC2086  # YUNX_PODMAN_ARGS 需要按空格拆分
    podman run --rm --userns=keep-id \
        -v "$YUNX_ROOT:/workdir:Z" \
        -e GRADLE_USER_HOME=/workdir/.gradle-home \
        -e HOME=/home/yunx \
        -e LANG=C.UTF-8 \
        -e LC_ALL=C.UTF-8 \
        ${YUNX_PODMAN_ARGS:-} \
        -w /workdir \
        "$YUNX_IMAGE" \
        "$@"
}
