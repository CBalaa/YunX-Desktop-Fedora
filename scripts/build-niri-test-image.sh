#!/usr/bin/env bash
# 构建 Wayland/Niri 集成测试镜像（基于 yunx-dev-f45，追加 niri/noctalia/xwayland-satellite/portal/grim）。
# 结果镜像：yunx-niri-test:latest；全部在容器内完成，不修改宿主。
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

IMG_NAME="${YUNX_NIRI_IMAGE:-yunx-niri-test:latest}"
CTR="yunx-niri-setup"
podman rm -f "$CTR" >/dev/null 2>&1 || true

echo "[yunx] 在 yunx-dev-f45 基础上安装 niri/noctalia 等（日志：build/logs/niri-image.log）"
mkdir -p "$YUNX_LOGDIR"
if ! podman run --name "$CTR" --user 0 -v "$YUNX_ROOT:/workdir:Z" \
    "$YUNX_IMAGE" bash -lc '
        set -uo pipefail
        dnf install -y niri noctalia xwayland-satellite xdg-desktop-portal xdg-desktop-portal-gtk gnome-keyring grim 2>&1 | tail -30
        echo "--- 已安装："
        rpm -q niri noctalia xwayland-satellite xdg-desktop-portal xdg-desktop-portal-gtk grim || exit 3
        for c in niri noctalia xwayland-satellite grim; do printf "%s: " "$c"; command -v "$c" || echo missing; done
    ' >"$YUNX_LOGDIR/niri-image.log" 2>&1; then
    echo "[yunx] Niri 测试镜像构建失败"; tail -40 "$YUNX_LOGDIR/niri-image.log"; podman rm -f "$CTR" >/dev/null 2>&1 || true; exit 1
fi
podman commit "$CTR" "$IMG_NAME" >/dev/null
podman rm -f "$CTR" >/dev/null 2>&1 || true
echo "[yunx] 镜像已就绪：$IMG_NAME"
tail -12 "$YUNX_LOGDIR/niri-image.log"
