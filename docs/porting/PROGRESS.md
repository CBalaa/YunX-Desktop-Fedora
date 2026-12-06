# 移植进度 PROGRESS

> 每个阶段完成后更新本文件。状态标记：`[ ]` 未开始 / `[~]` 进行中 / `[x]` 完成 / `[!]` 阻塞 / `[-]` 未验证（环境限制）。

最后更新：2026-12-05，Phase 1 进行中。

## 当前状态

- 分支：`port/linux-x86_64`（基线 `00a030f`，上游 v1.3.4，AGPL-3.0）。
- 已完成：宿主环境调查；Fedora 45 开发镜像 `yunx-dev-f45:latest`（1.99 GB；Temurin JDK 17.0.21、ffmpeg-free 9.0.2、rpmbuild 6.1.0、Xvfb/xdotool/dbus）；容器脚本 `scripts/lib/common.sh`、`build-image.sh`、`build-linux.sh`、`test-linux.sh`、`run-linux-xvfb.sh`；`desktop/build.gradle.kts` 平台化；`Platform.kt` 统一平台识别；`Main.kt` 平台日志 + Linux 托盘守卫。
- **Phase 1 已完成**：容器内编译通过（1m23s）、单元测试 86 个全通过、Xvfb 下主窗口实际显示（截图 `build/logs/run-linux-shot.png`）且退出码 0。
- 进行中：Phase 1 文档与 git checkpoint；随后进入 Phase 2（平台适配层/XDG/SQLite/凭证/单实例）。
- 下一步（Phase 2.1）：定义 `com.yunx.app.platform` 能力接口（通知、托盘、选择器、外部打开、单实例、凭证、唤醒、主题、代理），先做接口 + 调用点替换，再逐个实现 Linux 版本。
- 阻塞：无。真实 Niri/Noctalia 会话不可用 → 图形项按 plan 标记"未在真实会话验证"。

## 环境

- 宿主：Ubuntu 22.04.5（非 Fedora，无图形会话，rootless podman 3.4.4）
- 目标/构建环境：`yunx-dev-f45:latest` = Fedora 45 + JDK17 + 图形/Xvfb/rpm 工具（ADR-013）
- 图形验证：容器内 Xvfb（`scripts/run-linux-xvfb.sh`）；真实 Niri + Noctalia 会话本机不可用 → 标记未验证

## Phase 0 环境调查与源码审计
- [x] 宿主环境检查（os-release、kernel、glibc、JDK、Gradle、D-Bus、GPU、XDG 目录、SELinux、Niri/Noctalia 缺失项）
- [x] Git 仓库检查（分支 main、工作区干净（仅用户 .gitignore 一行）、remote、上游 commit 00a030f、版本 1.3.4、AGPL-3.0）
- [x] 建立移植分支 `port/linux-x86_64`
- [x] Fedora 45 容器基线镜像（含 JDK17/rpmbuild/ffmpeg/GTK/X11）就绪
- [~] 源码 Windows 依赖审计 → `docs/porting/AUDIT.md`（子代理 source-audit 执行中）
- [~] 依赖坐标可用性验证 → `docs/porting/research/DEPENDENCIES.md`（子代理 dep-research 执行中）
- [~] Niri/Noctalia/XDG 集成调研 → `docs/porting/research/DESKTOP_INTEGRATION.md`（子代理 desktop-research 执行中）
- [ ] Git 检查点提交

## Phase 1 Linux 构建系统与最小可运行客户端
- [x] 生成缺失的 `gradlew`（`java -cp gradle/wrapper/gradle-wrapper.jar org.gradle.wrapper.GradleWrapperMain wrapper --gradle-version 8.13`）
- [x] Linux 构建脚本修复（SQLite/JavaFX/JCEF/任务守卫/打包格式/路径分隔符）
- [x] 新增统一平台识别 `Platform.kt`（windows-x86_64 / linux-x86_64 / unsupported）
- [x] 容器化构建脚本：`scripts/build-image.sh`、`scripts/build-linux.sh`、`scripts/test-linux.sh`、`scripts/run-linux-xvfb.sh`
- [x] 启动入口 Linux 守卫（平台日志、托盘延后到 Phase 5.5、不做 Win32/DLL 初始化）
- [x] `:desktop:compileKotlin` 在 Linux 通过（宿主 Ubuntu + 容器内均通过）
- [x] `:desktop:test` 在 Linux 通过（86 测试 / 22 类 / 0 失败；修复了 DbKeyStore 机器指纹缺失）
- [x] 无头/虚拟显示下实际启动窗口验证（Xvfb，窗口 + 截图 + 退出码 0）
- [~] Phase 1 文档 + Git 检查点（文档已补，检查点提交中）

## Phase 2 平台抽象、数据存储与基础系统服务
- [x] 平台适配层（platform 包：Platform/XdgDirs/MachineIdentity；通知/托盘/选择器/外部打开/唤醒/凭证等能力已落地）
- [x] XDG Base Directory 数据/缓存/配置目录（ADR-016）
- [x] SQLite 官方跨平台驱动验证（Phase 1 单测已覆盖）
- [x] Linux 凭证保护：STRICT 档 Linux 用 Secret Service（`ss:v1`，`secret-tool`/`gdbus` 探测；密钥环不可用则禁用该档），普通档本机派生密钥（ADR-018）
- [x] 单实例机制（Linux 文件锁 + 本地 socket 唤醒，ADR-017）；Niri 下 `niri msg action focus-window` 聚焦主窗口（T-038）
- [x] 通知/托盘（SNI）/文件选择器（Portal+回退）/剪贴板/保持唤醒等系统服务（主题启动时系统同步已实现，热更新未实现）

## Phase 3 网盘解析与下载核心移植
- [x] 解析器逻辑复用验证（既有 VideoLinkParser/ShareLinkParser/StarSeaApi 等单测在 Linux 通过；真实网络/账号链路待用户侧验证）
- [x] 下载核心（分块/重试/HLS/落盘/校验）单测在 Linux 通过（含 DownloadManager 直接下载集成测试）
- [x] FFmpeg/FFprobe/FFplay 系统包检测与降级（Linux 命中 ffmpeg-free；缺失时合轨退回纯 Java；download() 明确提示用发行版包）
- [x] Gopeed 引擎 Linux 产物与启动参数：官方 linux-amd64 资产真实下载并启动（T-028）；应用内引擎链路（T-030）；**BT `.torrent` + web seed 链路**（T-031）真实验证；公开磁力 DHT/tracker 容器网络无进度（T-041 环境限制，实机待验）；无后缀可执行文件/补执行位单测（T-015+）

## Phase 4 JCEF 浏览器、账号登录与媒体渲染
- [x] JCEF linux-amd64 原生库装载（maven 原生包由 jcefmaven 从 classpath 安装；发布包仍需 Phase 8 打 tar.gz）
- [x] 浏览器与 Cookie 链路验证（冒烟测试：加载 pan.quark.cn 200、Cookie 读取/写入回环、13 条 Cookie）
- [x] 浏览器 Cookie 导入 Linux 迁移：Chromium v10、Firefox 明文、XDG/snap 路径发现；离线单测 T-032 + **真实 Chromium 158 Cookies 库端到端 T-033** + **Secret Service keyring 口令分支 T-034**（v20 仍不支持）
- [~] JCEF 沙箱与安全参数（Linux 沙箱参数待 Phase 4.3 复核；冒烟运行未关闭沙箱）
- [~] JavaFX 媒体：linux classifier 已接入；FFmpeg 4.x 兼容库缺失时自动回退 ffplay 并提示（Phase 4.4 探测已完成）


## Phase 5 标准 Linux 桌面集成
- [x] 外部打开/目录（Linux 分支：`xdg-open` 打开目录、`Desktop.open` 打开文件；"在文件中显示"降级为打开所在目录）
- [x] 文件/目录选择器：Linux 默认 Portal-first（持久 D-Bus helper + v3 filters，T-036/T-037），依赖缺失回退 Swing `JFileChooser`/AWT `FileDialog`（`YUNX_PORTAL_PICKER=0/1` 可强制）
- [x] 剪贴板：AWT 系统剪贴板（X11/XWayland 可用），复制链接/粘贴链路沿用上游实现
- [x] Freedesktop 通知（`notify-send`，开始/结束各一次；缺失或无会话总线时降级，ADR-021）
- [x] 托盘：Linux 实现 SNI（StatusNotifierItem + DBusMenu，python3-dbus helper）；Noctalia watcher 注册 + Activate 唤起应用已验证（T-040）；helper 不可用时无托盘降级（ADR-020）
- [x] 主题：应用内深浅色/主题跟随设置正常；Linux 启动时经 Portal Settings `color-scheme` 同步系统深浅色，并监听 `SettingChanged` 热更新（解析单测；真实系统待实机）
- [x] 生命周期：阻止休眠（`systemd-inhibit`；启动即退出会告警不误报）、正常退出清理（WAL/JCEF）；Linux「下载完成后关机」用 `systemctl poweroff --no-block` / `shutdown -h +m`（命令与退出码处理单测，实机 polkit 待验）；关闭窗口不隐藏（ADR-020）

## Phase 6 Niri 专项适配
- [x] app-id/WM_CLASS 实测（`com-yunx-app-MainKt`；`.desktop` 的 `StartupWMClass` 已对齐）
- [x] Niri/XWayland 平铺窗口黑边/Compose 布局不同步修复：启动器注入 `_JAVA_AWT_WM_NONREPARENTING=1`（ADR-025，T-048）
- [x] 窗口规则文档（`packaging/niri/`）与用户侧验证步骤
- [x] 嵌套 Niri + Noctalia 真实 Wayland 会话验证：应用经 XWayland 在 niri 中启动、窗口/app-id 识别、Noctalia 通知弹出、yunxctl 控制、正常退出（T-024；Portal/插件/SNI/yunxctl 已在嵌套会话验证；非 systemd niri-session，HiDPI/输入法/真实 GPU 仍未验证）
- [~] 输入/显示：HiDPI、输入法、真实 GPU 渲染需完整 niri-session 验证（未执行）
- [x] 原生 Wayland 可行性调查（Compose/Skiko 1.7.3 无 Wayland AWT 后端，只能经 XWayland；见 research §7）

## Phase 7 本地 IPC、yunxctl 与 Noctalia 集成
- [x] 本地控制接口（`$XDG_RUNTIME_DIR/yunx-desktop-control.sock`，行协议：status/tasks/add/pause/resume/pause-all/resume-all/show/open-download-dir/quit；JSON 输出，无账号/Cookie/Token）
- [x] `yunxctl` CLI（python3：上述全部命令 + watch；T-018/T-025 实测通过）
- [x] Noctalia 插件（`packaging/noctalia-plugin/`：`catalog.toml` + `desktop/`，含 translations/thumbnail）；lint/源注册/启用/服务启动/事件推送/面板/状态栏部件渲染已验证（T-027/T-035）

## Phase 8 Linux 安装包与发布工程
- [x] jpackage app-image + tar.gz（230MB，含 JCEF 原生库）
- [x] Desktop Entry + 图标（hicolor 256/48）+ AppStream metainfo（`desktop-file-validate` 与 `appstreamcli validate` 均通过，T-029）
- [x] RPM（手写 rpmbuild spec，`build/dist/*.rpm` 220MB，227 条文件清单）
- [x] 自动更新：Linux 禁用应用内自更新，改走 `dnf upgrade`（ADR-022）
- [x] CI：`.github/workflows/linux-ci.yml`（Ubuntu + JDK17 编译/单测）
- [x] 安装/卸载实测：在一次性 Fedora 45 容器内完成（userns-root 安装、uid 1001 运行、卸载无残留），未触碰宿主系统（T-023）

## Phase 9 测试、性能、安全与最终报告
- [x] 测试矩阵执行记录（TEST_REPORT.md：T-001~T-022，含失败与修复记录）
- [x] 性能基线（启动到窗口可见 2.6s、RSS 495MB/软件渲染，T-021）
- [x] 安全检查：日志脱敏（Cookie 值不落日志、LogRedactorTest 通过）；凭证暂时不可用与永久损坏区分（SecretServiceUnavailable 归为 transient，不换密钥）；RPM 安装路径权限归 root
- [~] 最终回归 + 最终报告（打包产物在最终代码冻结后重跑；报告见 docs/porting/FINAL_REPORT.md）
