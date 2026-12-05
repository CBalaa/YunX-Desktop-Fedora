#!/usr/bin/env bash
# YunX-Linux 环境自检（plan §1.2）：在目标机（Fedora 45 + Niri）或开发容器内直接运行。
#
# 用途：安装前/排障时一眼看出缺少哪些系统组件；缺失项按"必需/建议"分级，不自动修改系统。
# 用法：scripts/check-linux-env.sh   （普通用户运行即可，不需要 root）
set -uo pipefail

MISSING_REQUIRED=0
MISSING_OPTIONAL=0

ok() { printf "  [ OK ] %s\n" "$1"; }
miss() { printf "  [缺失] %s（%s）\n" "$1" "$2"; if [ "$2" = "必需" ]; then MISSING_REQUIRED=$((MISSING_REQUIRED + 1)); else MISSING_OPTIONAL=$((MISSING_OPTIONAL + 1)); fi; }

need() {
    local name="$1" level="$2" why="$3"
    if command -v "$name" >/dev/null 2>&1; then ok "$name: $(command -v "$name")"; else miss "$name — $why" "$level"; fi
}

need_file() {
    local path="$1" level="$2" why="$3"
    if [ -e "$path" ]; then ok "$path"; else miss "$path — $why" "$level"; fi
}

echo "YunX-Linux 环境自检"
echo "===================="

echo "[系统]"
if [ -r /etc/os-release ]; then . /etc/os-release; echo "  ${PRETTY_NAME:-未知发行版}（内核 $(uname -r)，$(uname -m)）"; else echo "  无法读取 /etc/os-release"; fi
echo "  XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-（未设置）}  DESKTOP_SESSION=${XDG_CURRENT_DESKTOP:-（未设置）}"
echo "  DISPLAY=${DISPLAY:-（未设置）}  WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-（未设置）}"
for v in XDG_RUNTIME_DIR XDG_DATA_HOME XDG_CACHE_HOME XDG_CONFIG_HOME; do
    if [ -n "${!v:-}" ]; then ok "$v=${!v}"; else echo "  [提示] $v 未设置（应用会按 XDG 规范回退默认目录）"; fi
done

echo "[必需组件]"
need java "必需" "应用自带 JRE，一般无需系统 java；此处仅用于排障"
need_file /usr/lib64/libgtk-3.so.0 "必需" "GTK3 运行库（Skiko/JavaFX 依赖）"
need_file /usr/lib64/libnss3.so "必需" "NSS（JCEF/Chromium 依赖）"
need_file /usr/lib64/libasound.so.2 "必需" "ALSA（音频/JavaFX 依赖）"
need_file /usr/lib64/libX11.so.6 "必需" "X11（经 XWayland 运行 Compose 依赖）"
need_file /usr/lib64/libGL.so.1 "必需" "libGL（Skiko 渲染依赖）"
need_file /usr/lib64/libsecret-1.so.0 "建议" "Secret Service 客户端库（凭证密钥环）"

echo "[桌面集成]"
need dbus-daemon "建议" "会话总线（通知/portal/密钥环都依赖它）"
need notify-send "建议" "系统通知（缺失时应用降级为不弹通知）"
need gdbus "建议" "Secret Service 可用性探测"
need secret-tool "建议" "libsecret 命令行（密钥环读写）"
need xdg-open "建议" "打开链接/目录"
need xdg-desktop-portal "建议" "文件选择/主题等 Portal 服务"
need niri "可选" "Niri 合成器（目标桌面）"
need noctalia "可选" "Noctalia 外壳（通知/托盘宿主）"

echo "[媒体]"
need ffmpeg "建议" "合并/HLS 转封装（缺失时退回纯 Java 合轨）"
need ffprobe "建议" "时长探测"
need ffplay "建议" "在线预览（默认自动模式优先使用）"

echo "[可选增强]"
need wl-copy "可选" "Wayland 剪贴板工具（AWT 剪贴板不可用时的后备）"
need systemd-inhibit "建议" "下载期间阻止休眠"
if command -v fc-list >/dev/null 2>&1; then
    if fc-list :lang=zh >/dev/null 2>&1 && [ -n "$(fc-list :lang=zh 2>/dev/null | head -1)" ]; then ok "中文字体：已安装"; else miss "中文字体 — 界面中文可能显示为方块" "建议"; fi
fi

echo
echo "结论：必需项缺失 ${MISSING_REQUIRED} 个，建议项缺失 ${MISSING_OPTIONAL} 个。"
if [ "$MISSING_REQUIRED" -gt 0 ]; then
    echo "请先安装必需组件（Fedora：sudo dnf install gtk3 nss alsa-lib mesa-libGL libX11 libsecret）。"
    exit 1
fi
if [ "$MISSING_OPTIONAL" -gt 0 ]; then
    echo "可选组件缺失不会阻止启动，但对应增强能力会降级（见 docs/porting/COMPATIBILITY.md）。"
fi
echo "环境检查通过。"
exit 0
