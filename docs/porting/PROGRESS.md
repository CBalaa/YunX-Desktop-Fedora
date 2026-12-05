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
- [~] 平台适配层（platform 包：已落地 Platform/XdgDirs/MachineIdentity；能力接口随 Phase 5 逐项补齐）
- [x] XDG Base Directory 数据/缓存/配置目录（ADR-016）
- [x] SQLite 官方跨平台驱动验证（Phase 1 单测已覆盖）
- [x] Linux 凭证保护：STRICT 档 Linux 用 Secret Service（`ss:v1`，`secret-tool`/`gdbus` 探测；密钥环不可用则禁用该档），普通档本机派生密钥（ADR-018）
- [x] 单实例机制（Linux 文件锁 + 本地 socket 唤醒，ADR-017）
- [ ] 通知、托盘、主题、文件选择器、剪贴板、保持唤醒等系统服务

## Phase 3 网盘解析与下载核心移植
- [x] 解析器逻辑复用验证（既有 VideoLinkParser/ShareLinkParser/StarSeaApi 等单测在 Linux 通过；真实网络/账号链路待用户侧验证）
- [x] 下载核心（分块/重试/HLS/落盘/校验）单测在 Linux 通过（含 DownloadManager 直接下载集成测试）
- [x] FFmpeg/FFprobe/FFplay 系统包检测与降级（Linux 命中 ffmpeg-free；缺失时合轨退回纯 Java；download() 明确提示用发行版包）
- [x] Gopeed 引擎 Linux 产物与启动参数（linux-amd64 资产名、无后缀可执行文件、解包后补执行位；运行期联调待 Phase 3 补充验证）

## Phase 4 JCEF 浏览器、账号登录与媒体渲染
- [ ] JCEF linux-amd64 原生库装载（JcefNativesInstaller Linux 分支）
- [ ] 登录流程（Cookie/WebView/二维码）验证
- [ ] JCEF 沙箱与安全参数
- [ ] JavaFX 媒体（linux classifier）与 JFXPanel/SwingPanel 互操作

## Phase 5 标准 Linux 桌面集成
- [ ] xdg-open 打开链接/目录
- [ ] XDG Desktop Portal 文件/目录选择器
- [ ] 剪贴板（含 Wayland 数据源/选区）
- [ ] Freedesktop 通知（D-Bus org.freedesktop.Notifications）
- [ ] 托盘（AWT SystemTray + SNI 探测，Niri 下如实禁用/提示）
- [ ] 主题（深色/浅色跟随 GNOME/portal 设置）
- [ ] 生命周期（关闭到托盘/后台下载/退出清理）

## Phase 6 Niri 专项适配
- [ ] app-id/WM_CLASS 设置
- [ ] 窗口规则文档与安装脚本
- [ ] 输入/显示验证（无头+文档化用户侧步骤）
- [ ] 原生 Wayland 可行性调查（Skiko/Compose 1.7.3）

## Phase 7 本地 IPC、yunxctl 与 Noctalia 集成
- [ ] 本地控制接口（Unix socket / JSON-RPC）
- [ ] yunxctl CLI
- [ ] Noctalia 插件（Quickshell QML）

## Phase 8 Linux 安装包与发布工程
- [ ] jpackage app-image / tar.gz
- [ ] Desktop Entry + 图标 + AppStream metainfo
- [ ] RPM（rpmbuild spec）
- [ ] 自动更新（Linux 策略）
- [ ] CI（GitHub Actions Linux job）

## Phase 9 测试、性能、安全与最终报告
- [ ] 测试矩阵执行记录（TEST_REPORT.md）
- [ ] 性能与安全检查
- [ ] 最终回归 + 最终报告
