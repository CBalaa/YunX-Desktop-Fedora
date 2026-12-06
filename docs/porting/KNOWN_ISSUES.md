# 已知问题 KNOWN_ISSUES

状态：`未解决` / `已规避` / `待验证` / `按设计限制`。每条含影响范围、规避方式、计划阶段。

## KI-001 旧版 podman 的 seccomp 配置导致容器内递归改权限/解包失败
- 现象：`podman build` 解包 JDK 时 `tar: Cannot change mode ...: Operation not permitted`；容器内 `chmod -R` 同样失败。
- 影响：仅影响**构建/打包环境**（宿主 podman 3.4.4 默认 profile 缺 `fchmodat2`），不影响最终用户运行应用。
- 规避：镜像构建与打包脚本加 `--security-opt seccomp=unconfined`（`scripts/build-image.sh`）。常规编译/测试/GUI 仍用默认 seccomp。
- 计划：已规避（ADR-014）。最终报告"风险"一节注明；上游 Fedora 用户的 podman 版本较新，不受影响。

## KI-002 真实 Niri + Noctalia 会话（完整 niri-session）不可用
- 现象：宿主为无图形会话的 Ubuntu；容器内可运行**嵌套** niri（winit X11 后端，见 T-024）与 Noctalia，但没有 systemd 用户会话，Portal 不可用、无真实 GPU。
- 影响：完整 `niri-session` 下的输入法、HiDPI/缩放、真实 GPU 渲染、systemd 会话行为仍未验证；Portal 选择器/插件/SNI 托盘/窗口唤醒已在嵌套 niri+Noctalia 会话验证（T-037/T-039/T-040）。
- 规避：嵌套会话已覆盖 niri 窗口管理/app-id/通知/控制/退出链路（T-024）；其余项在 TEST_REPORT/COMPATIBILITY 明确标记，并提供 USER_GUIDE §9 用户侧验证清单。
- 计划：在真实 Fedora + Niri 桌面执行 USER_GUIDE §9 清单后关闭。

## KI-011（已修复）Noctalia 插件运行时启用 parse error
- 现象：Noctalia 5.6.0 中 `noctalia msg plugins source add yunx path ...` 成功，补齐 `icon`/`thumbnail.webp` 后 `plugins list` 能看到 `yunx/desktop [yunx] 1.0.0 disabled`，但 `plugins enable yunx/desktop` 在后台导出完成后返回 `parse error: File could not be opened for reading`（导出目录中 plugin.toml / bridge.luau / widget.luau / panel.luau / translations/en.json / thumbnail.webp 均存在）；离线 `noctalia plugins lint` 为 0 errors/0 warnings。
- 影响：插件无法在容器内完成启用/推送验证（plan §7.3 为可选增强；不影响应用主功能）。
- 规避/计划：插件已按官方 source 结构整理（`catalog.toml` + `yunx/desktop/` + translations），RPM 安装源目录；需在真实 Noctalia 会话对照官方 example 插件补齐运行时要求（可能为额外资源/清单字段），再复测启用与 `msg plugin ... state` 推送。
- 根因（strace 定位）：Noctalia 的 path 源按插件 id 的后半段拼接目录 —— `id = "yunx/desktop"` 时读取 `<源根>/desktop/plugin.toml`，而插件目录放成了 `<源根>/yunx/desktop/`，导致 "File could not be opened for reading"。将目录改为 `desktop/` 后修复。
- 修复验证（T-027）：`plugins enable` 日志 `resolved + exported in 1ms` / `loaded plugin (3 entries)` / `started service yunx/desktop:bridge`；`msg plugin ... state` 返回 `ok: dispatched 1`。
- 状态：已修复；部件/面板渲染、事件推送与 onIpc 唤醒已在嵌套会话验证（T-027/T-035/T-039），真实鼠标点击待实机。

## KI-012（已修复）Niri 平铺窗口黑边 / Compose 布局尺寸不同步
- 现象：Fedora + Niri + XWayland 下，应用平铺窗口右侧/底部出现黑边，Compose 内容被裁切（引导页底部按钮不可见）；最大化/放大后内容仍停留在左上角。
- 根因：AWT 在 XWayland 下被合成器重定向（reparent），Niri 平铺改尺寸后 Compose/Skiko 场景仍按初始尺寸绘制。
- 修复：Linux 启动器统一注入 `_JAVA_AWT_WM_NONREPARENTING=1`（app-image wrapper/tar.gz/RPM/desktop entry 共用，Gradle run 同步）；容器嵌套 Niri 复现并验证（T-048）。
- 状态：已修复；真实 Niri 桌面已按用户反馈集成，视觉/连续缩放回归建议再确认。

## KI-003 托盘依赖 SNI host（Niri + Noctalia）
- 现象：纯 Niri 无托盘；Noctalia bar tray 是 SNI（StatusNotifierItem）宿主，AWT XEmbed 图标不会显示。
- 影响：无 SNI host 时无托盘图标；"最小化/隐藏到托盘"在 Linux 不提供（ADR-020）。
- 规避：已实现 SNI helper（StatusNotifierItem + DBusMenu），注册 Noctalia watcher 并验证 Activate（T-040）；helper 依赖缺失或 watcher 不存在时无托盘降级；AWT 仅 `YUNX_TRAY=1` 时探测。
- 计划：Phase 5.5 完成（SNI 视觉/鼠标点击待实机）。

## KI-004 DPAPI 密文与 Linux 凭证格式不兼容
- 现象：上游用 Windows DPAPI 保护数据库密钥与 Cookie；Linux 无 DPAPI。
- 影响：Windows 用户数据目录直接拷贝到 Linux 后，已保存的登录态/密钥无法解密；不能静默当作"未登录"或伪造成功。
- 规避：Linux 优先 Secret Service（libsecret），不可用回退 0600 文件 + AES-GCM；检测到 DPAPI 密文时提示"需要重新登录"，不做静默迁移。
- 计划：Phase 2.4。

## KI-005 JavaFX 媒体依赖 FFmpeg 4.x 兼容库（Fedora 45 系统 ffmpeg 是 9.x）
- 现象：`javafx-media:17.0.13:linux` 内的 `libavplugin-ffmpeg-56..59.so` 动态依赖 `libavcodec.so.58` 等 FFmpeg 4.x soname；Fedora 45 系统 ffmpeg-free 9.0.2 提供的是更高版本 soname。
- 影响：JavaFX MediaView 预览在纯 Fedora 45 上可能不可用（ffplay/系统 ffmpeg 路径不受影响）。
- 规避：启动时探测 JavaFX 媒体原生库能否加载，失败则禁用 MediaView 预览并提示（可用 ffplay/外部播放）；RPM 依赖里不强制 rpmfusion，文档说明可选安装 `compat-ffmpeg4`（rpmfusion）以启用 JavaFX 预览。
- 计划：Phase 4.4（探测 + 降级 + 文档）。

## KI-006 JCEF 原生库与 Chromium 沙箱
- 现象：JCEF 需下载/解包 Linux 原生包（约 132 MB），Chromium 在部分内核/容器下沙箱受限。
- 影响：首次启动需下载；容器内可能需 `--no-sandbox` 才能运行（仅测试环境）。
- 规避：`JcefNativesInstaller` Linux 分支负责解包与权限；容器测试环境允许禁用沙箱，**正式构建/用户环境不默认禁用**（plan 约束）。
- 计划：Phase 4.1–4.3。

## KI-007 软件渲染回退
- 现象：无 GPU / 容器 Xvfb 下 Skiko 硬件渲染不可用。
- 影响：界面可显示但动画性能下降。
- 规避：`YUNXPC_RENDER_API=SOFTWARE` + `skiko.renderApi` 已在 Linux 生效；有 GPU 时默认硬件渲染。
- 计划：Phase 1 验证 + Phase 9 性能测试。

## KI-008 自动更新首版禁用
- 现象：上游 Windows 自更新机制不适用于 RPM 安装。
- 影响：Linux 首版需通过 dnf 更新。
- 规避：检测到发行版包管理安装时禁用应用内更新，并在设置页说明。
- 计划：Phase 8.4。

## KI-009 宿主 Gradle 编译速度慢（环境问题，非产品问题）
- 现象：`kotlin.compiler.execution.strategy=in-process` + `Xmx4g` 在宿主编译约 9 分钟。
- 影响：仅影响开发迭代速度。
- 规避：官方构建在容器内进行（可用并行/更多内存）；必要时调整 `gradle.properties`。
- 计划：Phase 9 性能/构建时间记录。

## KI-010 未提交的用户改动必须保留
- 现象：`.gitignore` 有用户本地的 `plan/`、`.gradle-home/` 两行未提交改动（上游仓库无此改动）。
- 影响：不能覆盖或回滚。
- 规避：所有提交只 add 移植相关文件；`.gitignore` 用户改动保持工作区状态，不纳入移植提交。
- 计划：全程。
