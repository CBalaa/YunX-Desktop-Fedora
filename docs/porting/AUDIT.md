# 源码审计：YunX-Desktop 的 Linux（x86_64）移植

| 项目 | 内容 |
| --- | --- |
| 审计对象 | YunX-Desktop Windows 发行版源码（Kotlin/JVM + Compose Desktop；网盘分享链接解析 + 高速下载器，自 Android 版 YunX 移植而来） |
| 审计基线 | 上游 `main` 提交 `00a030f778a65840e9be65baecb15497a94b04ec`（v1.3.4）。该提交树已解包到 `/tmp/yxb`，本文件所有行号均可由 `git show 00a030f:<path>` 复现 |
| 仓库 HEAD（审计完成时） | `f6d9b3d`（phase1: Linux 构建/启动基线）。HEAD 中另有 68 行初步审计草稿（文件级 win32api 统计），已被本文件替换；HEAD 已落地的修复见 3.5 与 12.3 |
| 目标平台 | Linux x86_64（Fedora 45 / Wayland / Niri / Noctalia 为目标，宿主 Ubuntu 22.04，验证计划在 podman Fedora 容器） |
| 审计人 | `source-audit`（只读子代理） |
| 日期 | 2026-12-05 |
| 审计性质 | **静态源码审计**：未修改任何源码、未运行构建、未运行程序、未在容器内验证（未验证项见 12.5） |
| 写作用域 | 仅本文件。`GOAL.md` / `DECISIONS.md` / `PROGRESS.md` / `COMPATIBILITY.md` / `research/*.md` 由其他负责人维护，本文件只读引用 |

---

## 0. 结论速览

- **启动链没有「一启动就必然崩」的硬编码 Windows API 调用**。基线 `Main.kt` 的关键 Windows 分支（渲染 API、暗色、单实例聚焦、托盘安装、窗口特效、系统代理、文件选择器）要么有 `os.name` 门控，要么有 `runCatching`/`SystemTray.isSupported()` 兜底，因此 Linux 上可以走到主窗口。这是本审计最重要的正面结论，避免在 Phase 1 上做无谓的「防崩」改造。
- **但有 2 个 P0 级「启动后首次使用即不可用」缺陷**：① 内置 `sqlite-jdbc` 只含 Windows 原生库，Linux 上首次数据库访问即失败，应用数据层整体不可用；② 凭证密钥链默认档 NORMAL 依赖 Windows 注册表 `MachineGuid` + DPAPI，Linux 上首次访问凭证即抛 `MachineFingerprintUnavailable`，甚至连 `credential.key` 都创建不出来。
- **构建与交付链在 Linux 上完全不可用（P0 交付阻塞）**：`targetFormats(TargetFormat.Exe)`、Windows 专属 `windows { perUserInstall }`、`compileDarkMode` 的 MSVC/MinGW 编译、`.ps1` 打包/安装/启动脚本、`launcher/Launcher.cs`、Inno Setup `.iss`、`windows-latest` CI、仓库根缺失 `gradlew`。基线不产出任何 Linux 可分发产物。
- **核心功能缺失（P1）**：登录链（JCEF 原生库仅 Windows + 浏览器 Cookie 导入依赖 DPAPI/`LOCALAPPDATA`，两者在 Linux 同时失效）、在线视频预览（`ffplay.exe` 硬编码 + `locate()` 非 Windows 直接返回 null）、HLS TS→MP4 合轨（`locateFfmpeg()` 在 Linux 即使系统装了 `ffmpeg` 也取不到）、P2P 引擎（`gopeed.exe`）、托盘右键菜单与 Windows Toast、系统代理读取、自动更新资产选择、`explorer.exe` 系桌面动作（在文件夹中显示/打开目录/重启应用）。
- **体验与约定问题（P2）**：`~/.yunx-desktop` 不符合 XDG、`java.util.prefs` 落 `~/.java/.userPrefs` 且 Windows 设置不随数据目录迁移、日志/DLL/图标等资源位置、窗口特效与自绘标题栏在 Linux 无效、单实例二次启动不聚焦、文件选择器已降级到 Swing/AWT（可用但非原生，且无 XDG Portal）等。
- **审计完成时的仓库状态**：Phase 1 已提交为 `f6d9b3d`（平台化构建、`Platform`/`MachineIdentity`、Fedora 45 容器脚本、`gradlew`；提交说明声称容器内编译通过、86 个单测通过、Xvfb 下主窗口显示），基线 P0 中的构建/凭证部分已在 HEAD 处理。但**本文件的优先级判定仍按基线 `00a030f`**，HEAD 新实现的细节与真实效果未逐行审计，以 `TEST_REPORT.md` 与 Phase 1 复核为准。

---

## 1. 审计方法与行号口径

### 1.1 为什么以提交 `00a030f` 为准

审计开始时，工作树已经处于**并发的 Phase 1 移植改造中**（`git status` 快照）：

- 已修改：`desktop/build.gradle.kts`、`desktop/src/main/kotlin/com/yunx/app/Main.kt`、`.gitignore`、`gradle/wrapper/gradle-wrapper.jar`、`gradle/wrapper/gradle-wrapper.properties`；
- 已新增（未跟踪）：`desktop/src/main/kotlin/com/yunx/app/platform/`（ADR-002 的统一平台抽象）、`gradlew`、`gradlew.bat`、`scripts/`、`containers/`、`docs/porting/`。

审计期间（约 17:57 UTC）负责人将上述 Phase 1 改动提交为 `f6d9b3d`（phase1: Linux 构建/启动基线），原先的「工作树快照」现已进入 HEAD。本文件行号口径不变（仍以 `00a030f` 为基线），HEAD 版本的行号差异与已落地内容见 3.5。

因此**审计证据只能锚定在已提交基线**，否则同一路径的行号会随 Phase 1 编辑漂移、无法交叉复核。本文件采用如下口径：

1. 正文与附录中所有 `文件:行`（除显式标注「审计时快照」者）都指提交 `00a030f` 中的版本；
2. 复现方式：`git show 00a030f:desktop/src/main/kotlin/com/yunx/app/Main.kt | sed -n "30,90p"`；
3. 工作树/HEAD 状态只用于「已修/进行中」标注（第 3.5 节），不作为缺陷证据；
4. 平台抽象决策（ADR-002/ADR-003/ADR-004/ADR-005）引自并发维护的 `docs/porting/DECISIONS.md`，本文件不修改其内容。

### 1.2 扫描方法

- 语料：`desktop/src/main/kotlin` 下 **283 个 `main` `.kt`** + `desktop/src/test` 下 **21 个测试 `.kt`**；另有根目录脚本、`installer/`、`launcher/`、`picker/`、`desktop/native/`、`.github/workflows/`、`browser-extension/`。
- 手段：先按「Windows 依赖类别」做正则扫描（见附录 C），再对每个命中文件**人工通读上下文**，确认三件事：是否真有平台依赖、是否有 `isWindows`/`os.name` 门控、异常是否被 `runCatching` 兜底。
- 分级：`P0` = 阻断产出/启动后核心链路不可用；`P1` = 核心功能缺失或降级；`P2` = 体验、约定、文案、可选能力。每个问题在附录 A 登记「阻塞面：编译/启动/核心功能/体验」。

### 1.3 分类命中统计（基线，按文件去重）

| 类别 | 命中文件数 | 关键文件（相对 `desktop/src/main/kotlin/`） |
| --- | --- | --- |
| JNA（`net.java.dev.jna`） | 18 | `util/WindowsTitleBar.kt`、`util/DesktopActions.kt`、`util/WindowsFilePicker.kt`、`util/WindowsFolderPicker.kt`、`util/DarkMode.kt`、`util/WindowFx.kt`、`util/Win32PopupMenu.kt`、`data/preview/FfplayWindowFx.kt`、`data/security/DbKeyStore.kt`、`util/WindowsToastNotifier.kt`、`util/RenderApiChooser.kt`、`util/SingleInstance.kt`、`data/network/SystemProxy.kt`、`ui/components/VideoPreviewOverlay.kt`、`data/preview/FfplayManager.kt`、`data/preview/FfplayPlayer.kt`、`util/BrowserCookieImporter.kt`、`util/WindowsKeepAwake.kt` |
| DPAPI（`Crypt32Util`） | 2 | `data/security/DbKeyStore.kt`、`util/BrowserCookieImporter.kt` |
| 注册表（`Advapi32Util`/`WinReg`） | 7 | `util/DarkMode.kt`、`util/WindowsTitleBar.kt`、`util/RenderApiChooser.kt`、`util/DesktopActions.kt`、`util/WindowsToastNotifier.kt`、`data/network/SystemProxy.kt`、`data/security/DbKeyStore.kt` |
| DWM（`dwmapi`） | 1 | `util/WindowsTitleBar.kt` |
| 窗口特效（`user32`/`SetLayeredWindowAttributes`/`SetParent`） | 2 | `util/WindowFx.kt`、`data/preview/FfplayWindowFx.kt` |
| 托盘 / 原生菜单 | 3 | `Main.kt`、`util/TrayManager.kt`、`util/Win32PopupMenu.kt` |
| Windows Toast / PowerShell | 1 | `util/WindowsToastNotifier.kt` |
| 单实例（Win32 窗口查找） | 3 | `util/SingleInstance.kt`、`util/Win32PopupMenu.kt`、`data/preview/FfplayWindowFx.kt` |
| 文件/目录选择器（Win32 原生） | 3 | `util/WindowsFilePicker.kt`、`util/WindowsFolderPicker.kt`、`util/DesktopActions.kt` |
| 外部进程（`ProcessBuilder`） | 10 | `data/download/DownloadManager.kt`、`data/download/FfmpegMuxer.kt`、`data/gopeed/GopeedEngine.kt`、`data/preview/FfplayManager.kt`、`ui/components/FfplayPlayer.kt`、`util/DesktopActions.kt`、`util/PositionPicker.kt`、`util/WindowsToastNotifier.kt`、`util/DiagnosticLog.kt`、`Main.kt` |
| GPU/渲染 API（注册表探测） | 4 | `util/RenderApiChooser.kt`、`util/DiagnosticLog.kt`、`Main.kt`（调用）、主题模块 |
| SQLite 原生库 | 3 | `data/database/AppDatabase.kt`、`data/storage/StorageMigrator.kt`、`util/BrowserCookieImporter.kt` |
| `java.library.path` | 2 | `ui/jcef/JcefNativesInstaller.kt`、`util/DarkMode.kt` |
| FFmpeg / ffplay | 4 | `data/preview/FfplayManager.kt`、`data/preview/FfplayWindowFx.kt`、`ui/components/FfplayPlayer.kt`、`ui/EngineInstallPrompt.kt` |
| Gopeed 引擎 | 3 | `data/gopeed/GopeedEngine.kt`、`data/gopeed/GopeedKernelProvisioner.kt`、下载引擎设置页 |
| JCEF / CEF 原生库 | 4 | `ui/jcef/JcefHolder.kt`、`ui/jcef/JcefNativesInstaller.kt`、`tools/JcefNativesPacker.kt`、`data/storage/StorageMigrator.kt` |
| JavaFX（JavaFX MediaView 播放器） | 1 | `ui/components/VideoPreviewOverlay.kt`（`JFXPanel`/`MediaPlayer`/`MediaView`） |
| `os.name` 判断 | 22 | 见 1.4；多数为 `isWindows` 门控 |
| `Preferences.userRoot` | 4 | `AppContext.kt`、`data/prefs/SettingsRepository.kt`、公告已读存储、`data/network/GitHubTokenStore.kt` |
| 路径分隔符 / Windows 路径字面量 | 4 | `util/BrowserCookieImporter.kt`（`Network\Cookies`）、`ui/jcef/JcefNativesInstaller.kt`、`data/storage/StorageMigrator.kt`、`data/download/DownloadPathPolicy.kt` |
| AWT `Desktop` / 剪贴板 | 2 | `util/DesktopActions.kt` |
| 本地回环 HTTP（`com.sun.net.httpserver`） | 3 | `data/bridge/BrowserBridgeServer.kt`、`Main.kt`、预览本地代理 |
| Windows 环境变量（`LOCALAPPDATA`/`APPDATA`） | 4 | `data/preview/FfplayManager.kt`、`util/PositionPicker.kt`、`util/BrowserCookieImporter.kt`、`util/DiagnosticLog.kt` |
| 自动更新（GitHub Release 资产） | 6 | `data/update/UpdateChecker.kt`、`data/network/GitHubApi.kt`、`data/network/GitHubModels.kt`、`ui/screens/UpdateDialog.kt`、`data/preview/FfplayManager.kt`、`data/gopeed/GopeedKernelProvisioner.kt` |
| 开机自启动（严格检索 `CurrentVersion\Run`/`schtasks`/`Autostart`） | **0** | 未发现开机自启动实现；此前疑似命中的 `StartupPosition` 属于窗口位置，已排除 |

### 1.4 22 个 `os.name` 判断的分布与性质

基线中 `System.getProperty("os.name")` 出现在 22 个文件。**其中大部分是「保护性门控」而非缺陷**：`WindowsTitleBar.kt:54`（`val isWindows` 单一来源，被 40+ 处复用）、`WindowFx.kt:29-34`、`DarkMode.kt:64-69/72-75`、`WindowsToastNotifier.kt`、`SingleInstance.kt:62`、`RenderApiChooser.kt`（仅被 `Main.kt` Windows 分支调用）、`SystemProxy.kt:45-46/53-56`、`DesktopActions.kt:177/234`、`FfplayWindowFx.kt:98-107`、`FfplayManager.kt:153/161/175`、`Main.kt:39/73/137`。

**真正「按平台改行为而不只是开关能力」的只有两处**，需要移植时特别处理：
1. `data/security/DbKeyStore.kt:209-218` 把 `os.name` 与 `os.arch` 直接拼进机器指纹（影响密钥可解性，P0，见第 6 章）；
2. `data/download/DownloadGrouping.kt:51-52` 按平台切换文件名大小写比较语义（影响分组策略，P2）。

---

## 2. 依赖与工具链版本（基线真实值）

| 组件 | 版本 / 坐标 | 基线位置 |
| --- | --- | --- |
| 构建工具 | Gradle wrapper 8.13 | `gradle/wrapper/gradle-wrapper.properties` |
| Kotlin | 2.1.0（`jvmToolchain(17)`，见 `desktop/build.gradle.kts:86-88`） | 根 `build.gradle.kts` 插件块 |
| Compose Multiplatform | 1.7.3（插件 `org.jetbrains.compose` 1.7.3 + `kotlin.plugin.compose` 2.1.0） | 根 `build.gradle.kts` 插件块 |
| Compose Desktop 依赖 | `compose.desktop.currentOs` + `compose.material3` | `desktop/build.gradle.kts:10-11` |
| 图标裁剪包 | `libs/material-icons-extended-trimmed-1.7.3.jar`（219 KB，裁自 36 MB 完整包） | `desktop/build.gradle.kts:12-17` |
| lifecycle | `lifecycle-viewmodel-compose` / `lifecycle-runtime-compose` 2.8.4 | `desktop/build.gradle.kts:20-21` |
| HTTP | OkHttp 4.12.0；MockWebServer 4.12.0（测试） | `:24`、`:83` |
| 协程 | kotlinx-coroutines-core / -swing 1.9.0；coroutines-test 1.9.0 | `:25-26`、`:82` |
| SQLite | `net.java.dev.jna` 无；`libs/sqlite-jdbc-3.47.1.0-win.jar`（**裁剪为仅 Windows 原生库**） | `desktop/build.gradle.kts:28-31`；jar 内容实测仅 `org/sqlite/native/Windows/{x86,x86_64,armv7,aarch64}/sqlitejdbc.dll` |
| JSON | `org.json:json:20240303` | `:33` |
| 主题种子色 | `libs/material-color-utilities-1.0.0.jar`（本地解包） | `:35` |
| JavaFX | 17.0.13，classifier `win`：`javafx-base` / `-graphics` / `-media` / `-swing` | `:37-43` |
| Markdown 渲染 | `multiplatform-markdown-renderer-m3:0.33.0`（锁 0.33.x，0.34+ 与 Compose 1.7.3 不兼容） | `:45-48` |
| MP4 重封装 | `org.mp4parser:muxer:1.9.56`（纯 Java） | `:50-56` |
| JNA | `jna` / `jna-platform` 5.14.0 | `:58-60` |
| JCEF | `me.friwi:jcefmaven:132.3.1`（排除 jogl/gluegen） | `:62-69` |
| CEF 原生库 | `me.friwi:jcef-natives-windows-amd64:jcef-1770317+cef-132.3.1+g144febe+chromium-132.0.6834.83` | `:70-74` |
| tar/gzip | `org.apache.commons:commons-compress:1.27.1` | `:76-78` |
| 测试框架 | `kotlin(test)`、JUnit 4.13.2 | `:80-81` |
| 仓库镜像 | 阿里云 `gradle-plugin` / `google` / `central` 优先，再 `gradlePluginPortal` / `mavenCentral` / `google` | `settings.gradle.kts:1-23` |
| Gradle 参数 | `-Xmx4g -Dfile.encoding=UTF-8`、并行、构建缓存、`kotlin.compiler.execution.strategy=in-process` | `gradle.properties:1-10` |

**移植必须替换的平台化依赖**（详见第 3 章与附录 A）：`sqlite-jdbc-win.jar` → Maven 官方 `org.xerial:sqlite-jdbc:3.47.1.0`（ADR-004）；JavaFX `:win` → `:linux`（ADR-005）；`jcef-natives-windows-amd64` → `jcef-natives-linux-amd64`（同一 CEF 版本）。其余依赖为纯 JVM 跨平台。

---

## 3. 构建系统审计

### 3.1 构建链总览

基线是**单平台（Windows）构建**：`desktop/build.gradle.kts` 共 282 行，所有平台相关分支都写死 Windows；仓库根另有 5 个 PowerShell 脚本 + `run.bat` + C# 启动器/选位器 + Inno Setup 脚本 + `windows-latest` CI。Linux 侧不只是「改依赖」，还需要平台分支、打包脚本与 CI 三条并行改造。

### 3.2 平台相关依赖（P0/P1 见附录 A）

| 依赖/任务 | 基线行为 | Linux 后果 | 修复方向 |
| --- | --- | --- | --- |
| `libs/sqlite-jdbc-3.47.1.0-win.jar`（`:28-31`） | 裁剪为仅 `org/sqlite/native/Windows/*`（实测 4 个 `.dll`） | 首次 `AppDatabase` 打开连接时驱动找不到 Linux 原生库，抛 `UnsatisfiedLinkError`/`SQLException` ⇒ 应用数据层不可用（**P0**） | 改用 Maven 官方 `org.xerial:sqlite-jdbc:3.47.1.0`（ADR-004 已决） |
| JavaFX `:win` 分类器（`:40-43`） | 4 个模块只取 Windows 原生 jar | 预览页 `JFXPanel`/`MediaPlayer` 初始化缺 `libglass`/`libprism` 等 ⇒ `UnsatisfiedLinkError`（**P1**，预览功能不可用） | 按平台选 classifier（ADR-005：Windows `win` / Linux `linux`） |
| `jcef-natives-windows-amd64`（`:70-74`） | 只随带 Windows CEF 原生库 | 内嵌浏览器 `CefAppBuilder.build()` 找不到 linux-amd64 原生包 ⇒ 浏览器登录不可用（**P1**） | 依赖改为变量 `jcef-natives-<os>-<arch>`（工作树已实现），Linux 用 `jcef-natives-linux-amd64`，版本与 CEF 132.3.1 对齐 |
| `jcefmaven` 排除 jogl/gluegen（`:63-69`） | 仅支持窗口态浏览器（OSR 不可用） | Linux 同样可用（窗口态），无需改；仅提示不要误启用 OSR | 保持 |
| `compileDarkMode`（`:205-228`） | `cl.exe`（MSVC `vcvars64.bat`）或 `g++` 编译 `desktop/native/darkmode.cpp`（内部调用 `DwmSetWindowAttribute`） | Linux 上 `findMsvcVcvars()` 返回 null → 回退 `g++ -shared ... -lkernel32 -luser32`，源码为 Windows API，**链接必失败** ⇒ 只要运行 `gradle :desktop:run` 就失败（**P1 构建阻塞**，打包不受影响，因仅 `JavaExec` 依赖它） | 任务改为 Windows-only（`enabled = isWindowsBuild`，工作树已实现），Linux 用 GTK/`Adw` 主题或不做暗色注入 |
| 遮罩选位器资源（`:130-137`） | `processResources` 无条件 `from(build/YunX-PositionPicker.exe)`，文件不存在时 Gradle 静默跳过（源码注释 `:133`）；该 exe 由 `run.ps1`/`portable-package.ps1` 用 `csc` 编译 | jar 里没有 `yunx/YunX-PositionPicker.exe` ⇒ 运行期 `PositionPicker.kt:100-102` 解包失败返回 null，功能日志「未找到…」后静默降级（**P2**） | Linux 不打包该 exe，改用合成器原生窗口定位（`niri msg`/`xdg-positioner`）或直接移除「自定义选位」入口 |
| `java.library.path`（`:230-235`） | 用 Windows 分隔符 `;` 拼 `${nativeOutDir};${jvmBin}` | Linux 上整串会被当作一个路径（`:` 才是分隔符）；影响 `JcefNativesInstaller` 扫描 `java.library.path` 找 `app/jcef-natives.tar.gz`（**P2**，仅 `run` 任务） | 用 `File.pathSeparator` 拼接；Linux 的 CEF 原生库放入 app-image 的 `lib/app` 并在启动参数中给出 |
| `printRuntimeClasspath`（`:238-243`） | `joinToString(";")` | 依赖该输出的 `.ps1` 打包脚本在 Linux 无意义（**P2**，随脚本链整体替换） | Linux 打包脚本改为解析 Gradle 输出或直接用 `installDist`/`jpackage` app-image |
| `exportRuntimeLibs` / `exportJcefNatives`（`:246-258`） | 导出到 `build/exportLibs` / `build/jcefNatives`，供 Windows 便携包 | Linux 需要等效导出/重打（CEF 原生库 tar.gz + jar 集合） | 新增 Linux 打包脚本复用这两个 Sync 任务（无需改任务本身） |
| `TargetFormat.Exe`（`:264`） | `targetFormats(TargetFormat.Exe)` | Linux 上 `packageDistributionForCurrentOS` 用 `--type exe` ⇒ jpackage 失败，**基线不产出 Linux 产物（P0 交付阻塞）** | Linux 用 app-image（tar.gz）+ RPM/Deb（`scripts/package-linux.sh`，工作树已加 Deb 分支） |
| `windows { perUserInstall = true }`（`:271-273`） | Windows 专属 DSL | Linux 上该配置无用（非报错，但语义错位） | 放进 `if (isWindowsBuild)` 条件块（工作树已实现） |
| `modules(...)`（`:265-269`） | `java.sql`/`java.naming`/`jdk.httpserver`/`jdk.unsupported.desktop` | Linux 同样需要（`jdk.httpserver` 是预览本地代理/浏览器桥，`jdk.unsupported.desktop` 是 JFXPanel 互操作）；**不要删**（**正面**） | 保持 |

### 3.3 构建/打包链的外围脚本（基线全部 Windows 专用）

| 文件 | 作用 | Linux 结论 | 级别 |
| --- | --- | --- | --- |
| `run.ps1` / `run.bat` | 准备 JDK、`csc` 编译选位器、`gradle run` | 无法运行；Linux 需要 `scripts/run-linux.sh`（JDK17 由 dnf/包管理器提供，无需自下载 JDK） | P0（交付/开发入口） |
| `portable-package.ps1` | 便携包：`createDistributable` → 裁剪 sqlite 原生库/skiko → 导出 jar → 重打 CEF tar.gz → zip | 产物结构与 Windows 不同（`bin/yunx-desktop` 而非 `YunX-Desktop.exe`），且 jar 裁剪逻辑（L144-173）只针对 Windows 原生库；Linux 需独立脚本（app-image + tar.gz + Desktop Entry） | P0（交付） |
| `installer-package.ps1` + `installer/YunX-Desktop.iss` | Inno Setup 安装包（`PrivilegesRequired=lowest`、`%LOCALAPPDATA%\Programs`、AppUserModelID `YunX.Desktop`） | Inno Setup 仅 Windows；Linux 需 RPM/DEB（spec/rules）或 AppImage + `.desktop` + AppStream 元数据 | P0（交付） |
| `jdk-setup.ps1` | 下载/校验 Windows JDK 压缩包 | Linux 用系统 `java-17-openjdk-devel`，脚本作废 | P2 |
| `launcher/Launcher.cs` | Windows 启动器（单实例转发、崩溃重启、splash） | Linux jpackage 启动器已提供同等入口（`bin/yunx-desktop`）；单实例已由 `SingleInstance` 文件锁实现，无需 C# 启动器 | P1（可移除） |
| `picker/PositionPicker.cs` | WinForms 全屏遮罩选位器（窗口位置） | Linux 无 WinForms；见 8.11：功能建议用合成器原生命令替代或下线 | P2 |
| `desktop/native/darkmode.cpp` | 注入 Windows DWM 暗色标题栏的 DLL | Linux 无 DWM；改用 GTK/`Adw` 或 `libhandy` 主题（Phase 5） | P2（能力缺失，不阻塞） |
| `.github/workflows/pr-portable.yml` | 在 `windows-latest` 上做便携包冒烟 | 需新增 Linux job（Fedora 容器构建 + app-image 冒烟） | P1（CI 覆盖） |
| 仓库根 `gradlew` / `gradlew.bat` | 基线**不存在**（仅有 `gradle/wrapper/`） | 需要补 `gradlew`（工作树已补），否则 Linux 首次构建要求本机装 Gradle 8.13 | P2（工作树已修） |
| `browser-extension/`（`manifest.json`/`background.js`/`content.js`/`popup.*`） | 浏览器扩展（把页面 Cookie/直链推给桌面端） | 纯 JavaScript + `chrome.*` API，**与操作系统无关**，Linux 直接复用（**正面**） | — |

### 3.4 构建系统结论

- Linux 构建必须完成 4 项平台化改造才能产出可运行产物：① SQLite 依赖换 Maven 坐标；② JavaFX classifier 按平台；③ CEF 原生库按平台；④ jpackage 目标格式与打包脚本。
- `compileDarkMode` 与 `java.library.path` 只影响 `gradle run`（开发入口），不阻塞 `createDistributable`；但开发者第一条命令就会踩到，必须一起处理。
- 「可交付」还额外需要 RPM/DEB（或 AppImage）+ Desktop Entry + AppStream + Linux CI，属 Phase 8；本审计把它们计入 P0 交付阻塞但不计入「能否跑起来」。
- `settings.gradle.kts` 的阿里云镜像与 `gradle.properties` 的 `-Dfile.encoding=UTF-8` 在 Linux 同样适用；唯一需要注意的是 `kotlin.compiler.execution.strategy=in-process` 与 `-Xmx4g` 在容器内存受限时可能 OOM（P2，容器基线验证时观察）。

### 3.5 审计完成时的 Phase 1 状态（提交 `f6d9b3d`，非缺陷证据）

审计期间负责人把 Phase 1 改动提交为 `f6d9b3d`（phase1: Linux 构建/启动基线）。以下为提交内容（`git show --stat f6d9b3d`），**未经本审计逐行核实，不作为缺陷/修复证据，行号与基线不同**：

- `desktop/build.gradle.kts`：339 行（基线 282 行）——SQLite/JavaFX/JCEF 依赖按平台选择、Windows 专属任务守卫、Linux 打包目标；
- `desktop/src/main/kotlin/com/yunx/app/Main.kt`：561 行（基线 549 行）——接入 `Platform.isWindows`，托盘/渲染分支门控；
- 新增 `platform/Platform.kt`（80 行）、`platform/MachineIdentity.kt`（69 行）与 `MachineIdentityTest.kt`；`data/security/DbKeyStore.kt` 改动 34 行（提交说明：Linux 读 `/etc/machine-id`，DPAPI 档在 Linux 显式禁用）；
- 新增 `containers/Containerfile.yunx-dev-f45`、`scripts/{build-image,build-linux,test-linux,run-linux-xvfb}.sh`、`scripts/lib/common.sh`、`gradlew`/`gradlew.bat`；
- 提交说明声称「容器内编译通过（1m23s）、86 个单测全通过、Xvfb 下主窗口实际显示且退出码 0」——**该结果未由本审计复核**。

对照本审计的 P0 项：P0①（SQLite）与 P0③（构建平台化）在 HEAD 已有对应改动；P0②（凭证）已有 `MachineIdentity` + `DbKeyStore` 改动，但旧密钥跨平台迁移、STRICT 档 UX、Linux 默认档策略仍需按 6.3 复核；P0④（交付链）已有构建/测试/Xvfb 脚本，RPM/DEB、Desktop Entry、AppStream 与更新链尚未见到（属 Phase 8）。实际关闭状态以 `TEST_REPORT.md` 与后续修复提交为准。

---

## 4. 启动链审计（`Main.kt` -> `AppContext.init` -> 各初始化调用）

基线 `desktop/src/main/kotlin/com/yunx/app/Main.kt` 共 549 行。按执行顺序逐段核对如下（行号均为 `00a030f`）：

| # | 位置 | 代码/动作 | 平台依赖 | Linux 上的实际结果 | 结论 |
| --- | --- | --- | --- | --- | --- |
| 1 | `Main.kt:39` | `val osName = System.getProperty("os.name","").lowercase()` | 无 | 得到 `linux`，符合预期 | 正面（但应改用 ADR-002 的 `Platform` 统一入口，禁止新增散落判断） |
| 2 | `Main.kt:42` | `AppContext.init()`（**裸调用**，无 try/catch） | 无：`init` 只做 `mkdirs` / 清理迁移残留（`AppContext.kt:75-78`、`:113`） | 正常创建 `~/.yunx-desktop` 及子目录 | **不阻塞**；但若后续把数据库/凭证初始化塞进 `init`，Linux 会直接启动崩溃，必须保持 `init` 纯文件系统语义 |
| 3 | `Main.kt:47-57` | 安装默认未捕获异常处理器 → `DiagnosticLog.error` + `flush` | 日志目录为 `<dataDir>/diagnostic_logs`（`DiagnosticLog.kt:27`、`:403`） | 正常 | 正面；这是「启动后单点失败不静默」的兜底，但**不等于功能可用**（见 4.2） |
| 4 | `Main.kt:64-67` | `SingleInstance.acquire()` → 若已有实例则 `focusExistingWindow()` 后退出 | 文件锁 `File(AppContext.dataDir,"yunx-instance.lock")`（`SingleInstance.kt:37-38`）+ `tryLock`；`focusExistingWindow` 在 `:62` 早返回，`:64-71` 才用 `User32` | 单实例**可用**（flock 锁跨进程有效）；二次启动**不会**聚焦已有窗口（功能缺失，P2） | 不阻塞启动 |
| 5 | `Main.kt:72-79` | 渲染 API：`if (osName.contains("win")) { ... RenderApiChooser.chooseWindows() }` | 注册表探测仅在该分支内 | Linux 直接使用 Skiko 默认渲染路径，**不加载 advapi32** | 正面（此前疑似「Linux 会加载注册表」的担心不成立） |
| 6 | `Main.kt:81`/`:83`/`:86`/`:88` | `MotionPolicy.install()`、`DiagnosticLog.install()`、`harvestJvmCrashLogs()`、`DownloadDebugLog.install()` | 无（日志/崩溃收集为 JVM 层） | 正常；`harvestJvmCrashLogs` 中引用 `LOCALAPPDATA` 的旧日志汇总在 Linux 回退 `java.io.tmpdir`（`DiagnosticLog.kt:312`、`:375-376`），只影响「旧 Windows 崩溃日志」清单，非主日志路径 | 正面（P2 文案/无用汇总可清理） |
| 7 | `Main.kt:93-120` | 代理/HTTP2/下载调优，整段包在 `runCatching` | `SystemProxy.inspect()` 在非 Windows 立即返回 `Inspect.Unavailable`（`SystemProxy.kt:52-56`） | 按直连处理，日志「非 Windows 平台，不支持系统代理，按直连处理」 | 不崩溃；**系统代理功能缺失（P1）** |
| 8 | `Main.kt:122` | `DarkMode.enable()` | `DarkMode.kt:64-69` 先 `if (!isWindows()) return`；`:32-54` 才 `System.loadLibrary("darkmode")` + 注册表读主题 | 直接返回，不加载 DLL、不读注册表 | 正面（无效果，P2） |
| 9 | `Main.kt:124` | `XunleiDeviceFingerprint.init()` | 仅 `java.util.prefs`（`XunleiDeviceFingerprint.kt:40-57`） | 正常生成/读取设备标识（存于 `yunx/xunlei_fp` 节点） | 正面 |
| 10 | `Main.kt:127-131` | `--jcef-smoke` 冒烟参数 | 无 | Linux 可执行，但 JCEF 初始化会失败（见 #12） | P2 |
| 11 | `Main.kt:137-140` | `isMac` → `JcefHolder.initBlocking()`（仅 macOS 阻塞式） | JCEF | Linux 走 `#12` 的后台初始化路径，不会被这里阻塞 | 正面（设计如此） |
| 12 | `Main.kt:144-157` | 关闭钩子：`DiagnosticLog.sessionEnd`、`BrowserBridgeServer.stop`、`AppDatabase.checkpointOnExit`、`HeadlessWebView.closeQuietly`、`JcefHolder.disposeQuietly` | 无（`ProcessHandle` 清理见 `JcefHolder.kt:128-133`，跨平台） | 正常 | 正面 |
| 13 | `Main.kt:161-162` | `BrowserBridgeServer.start()`（`com.sun.net.httpserver`，127.0.0.1） | 仅需 `jdk.httpserver` 模块（jpackage `:269` 已声明） | 正常；`runCatching` 兜底 | 正面 |
| 14 | `Main.kt:164` / `:176` | `application { ... }` 与 `YUNXPC_SPLASH` 启动模式 | 无 | 正常（splash 仅 Windows 便携启动器设置） | 正面 |
| 15 | `Main.kt:241`、`:382-395` | `loadWindowIcon()` 读取 classpath 图标 | 无 | 正常 | 正面 |
| 16 | `Main.kt:255-262`、`:397-425` | 恢复窗口位置（`GraphicsEnvironment` 多屏与 `isPointOnAnyScreen`） | 纯 AWT | 正常（Wayland 下窗口绝对定位受限，见 8.11） | 正面（P2 行为差异） |
| 17 | `Main.kt:264-270` | `JcefHolder.initInBackground()` + `HeadlessWebView.prewarm("https://www.douyin.com/")` | JCEF + CEF 原生库 | 初始化在 `runCatching`/`catch Throwable` 内（`JcefHolder.kt:92`、`:108-133`），**不崩溃**；但缺 linux CEF 原生库 → 状态为错误，浏览器页显示不可用 | 不阻塞启动；**浏览器登录 P1** |
| 18 | `Main.kt:272-276` | `WindowFx.scheduleFadeIn(...)`（仅 splashMode） | Win32 `user32`（`WindowFx.kt:29-34`，`isWindows` 门控；`:89-90` 无 API 时直接回调） | 不执行（无 splash）或直接走回调 | 正面 |
| 19 | `Main.kt:278-304` | 托盘块（**未门控**）：`TrayManager.loadTrayIcon()?.let { install(onLeftClick=..., onRightClick=Win32PopupMenu.show(显示主窗口/退出)) }` | AWT `SystemTray` + 右键 JNA 菜单 | `TrayManager.kt:37` `if (!SystemTray.isSupported()) return` ⇒ 在无托盘协议的环境直接返回；`:56-59` `add` 再包 `runCatching` ⇒ **不崩溃**。若某 X11 桌面 `isSupported()==true`，右键会进 `Win32PopupMenu`（JNA `user32`），异常由默认处理器记录 | 不阻塞启动；**最小化到托盘/托盘菜单在 Linux 缺失（P1）**，且**基线无「关闭到托盘」实现**（`Main.kt:309-326` 的 `onMinimizeToTray` 在无托盘时也无意义） |
| 20 | `Main.kt:309-326` | `onExitApplication` / `onMinimizeToTray` 回调装配 | 无 | 正常装配，无托盘时不被触发 | 正面 |

### 4.1 启动链的兜底结构（必须保留的设计）

基线启动链之所以在 Linux 上「能起来」，靠的是三层保护，移植时应保留并在新代码中沿用：
1. **能力探测后跳过**：`SystemTray.isSupported()`、`isWindows` 早返回（`DarkMode.kt:64-69`、`WindowFx.kt:29-34`、`SingleInstance.kt:62`、`SystemProxy.kt:53-56`）。
2. **异常吞掉但记录**：JCEF 初始化（`JcefHolder.kt:92`/`:129-133`）、托盘 `add`、`java.library.path` 探测、`RenderApiChooser` 注册表读取（`runCatching` 后返回空列表）。
3. **默认未捕获异常处理器**（`Main.kt:47-57`）：任何 EDT/协程外异常落日志，不会静默消失。

### 4.2 启动链真正的 Linux 故障点（在「启动成功之后」）

| 首次触发点 | 故障 | 位置 | 级别 |
| --- | --- | --- | --- |
| 首屏加载下载列表 / 打开任意数据页 → `AppDatabase` 打开连接 | SQLite 驱动找不到 Linux 原生库 | `libs/sqlite-jdbc-3.47.1.0-win.jar`（`desktop/build.gradle.kts:28-31`，实测仅 Windows `.dll`）；调用点 `data/database/AppDatabase.kt` | **P0** |
| 登录/自动登录/读取已存凭证 → `CredentialCipher.key` | `MachineFingerprintUnavailable`（注册表无 `MachineGuid`）+ 默认档 NORMAL 需 `wrapMachineKey` | `data/security/DbKeyStore.kt:209-225`、`:228-238`；`data/security/CredentialCipher.kt:31-34`、`:48-60` | **P0** |
| 首次打开视频预览 → `JFXPanel`/`MediaPlayer` | JavaFX 缺 Linux 原生库（依赖只声明 `:win`） | `ui/components/VideoPreviewOverlay.kt:64`/`:70-71`/`:242`/`:445`；`desktop/build.gradle.kts:40-43` | **P1** |
| 首次打开内嵌浏览器登录 → `CefAppBuilder` | 缺 linux CEF 原生库 | `ui/jcef/JcefHolder.kt:108-133`；依赖 `desktop/build.gradle.kts:74` | **P1** |

### 4.3 启动链结论

- **没有任何一个「启动即崩」的硬编码 Windows 调用**（这是对早期担忧的纠正）。`AppContext.init`、单实例、日志、桥、窗口位置、关闭钩子全部平台无关或有门控。
- 因此 Phase 1 无需为「启动防崩」做额外兼容层；重点应放在 4.2 的四个「首次使用失败点」以及构建链。
- 但要注意：**不要在 Phase 2 引入新的「启动期强依赖」**（例如把 libsecret 探测、`/etc/machine-id` 读取、ffmpeg 探测放到 `AppContext.init` 或 `Main` 顶部同步执行），否则会把「不阻塞」变成「启动阻塞」。平台能力探测应保持惰性 + 可失败。

---

## 5. 数据目录审计

### 5.1 基线目录模型（`AppContext.kt`）

| 目录/位置 | 基线默认值 | 位置（基线行号） | Linux 可用性 |
| --- | --- | --- | --- |
| `dataDir` | `$HOME/.yunx-desktop`；环境变量 `YUNX_DESKTOP_DATA_DIR` 覆盖 | `AppContext.kt:13-16`（文档）、`:23-24` | 可用；**不符合 XDG**（P2） |
| `legacyDataDir` | `$HOME/.yunx-pc`（Android 时代旧目录），仅当 env 未覆盖时迁移 | `:27-28`、`:88-102` | 可用；Linux 首次启动无该目录，迁移直接跳过 |
| `dbDir` | `resolveConfiguredDir(KEY_DB_DIR, dataDir)`，放 `yunx.db` + `credential.key`（文档要求两者同目录） | `:52-53`、`:13-16` | 可用 |
| `cacheDir` | `<dataDir>/cache`（下载分片、合轨临时、JCEF 浏览器数据） | `:55-56`、`:13-16` | 可用；**缓存与数据未分离**（P2） |
| `downloadTmpDir` / `mergeDir` | `<dataDir>/download_tmp`（命名来自 `resolveConfiguredDir` 预设） | `:58-62` | 可用 |
| `filesDir` | `<dataDir>/files` | `:65` | 可用（日志、崩溃转储、导出文件在 `DiagnosticLog.kt:283-286`、`:318` 使用） |
| 创建 | `init()` 对 `dataDir/dbDir/cacheDir/downloadTmpDir/mergeDir/filesDir` 统一 `mkdirs` | `:75-78` | 可用 |
| app 根目录 | `System.getProperty("jpackage.app-path")` 的父目录；否则 `user.dir` | `:49-50`、`:201-210` | **OS 无关且正确**：jpackage app-image 在 Linux 也注入 `jpackage.app-path`（`<app>/bin/yunx-desktop`）⇒ 取到 `<app>` 根 |
| 用户偏好 | `Preferences.userRoot().node("yunx/misc")` / `("yunx/settings")` / `("yunx/xunlei_fp")` | `:32-33`、`:42`、`:45` | 可用，但落 `~/.java/.userPrefs`，且**与 Windows 注册表不互通** |
| 诊断日志 | `<dataDir>/diagnostic_logs` | `DiagnosticLog.kt:27`、`:403` | 可用（此前误判为写 `/tmp`，已在 5.2 更正） |

### 5.2 需要纠正的两个常见误判

1. **诊断日志不是写在 `%LOCALAPPDATA%`/`/tmp`**。主日志目录固定为 `<dataDir>/diagnostic_logs`（`DiagnosticLog.kt:27` 注释与 `:403` 实现）。`DiagnosticLog.kt:312` 的 `localAppData()` 只用于「导出日志时顺带收集旧 Windows 版崩溃转储」，Linux 回退 `java.io.tmpdir`（`:375-376`）只会让该收集项为空，**不影响日志落盘**。
2. **`resolveAppRoot()` 不是 Windows 依赖**。它优先读 `jpackage.app-path`、回退 `user.dir`（`AppContext.kt:201-210`），Linux app-image 下同样成立；仅注释文案写死 `YunX-Desktop.exe`（P2 文档修正）。

### 5.3 `java.util.prefs` 的三个后果（P1/P2）

- **存储位置**：Linux 后端为文件式，落 `~/.java/.userPrefs/**`（Java 实现细节，非 XDG）。用户备份/迁移工具通常不会包含它。
- **不可迁移**：Windows 上的设置（`SettingsRepository`）、引导完成标记、迅雷设备指纹（`XunleiDeviceFingerprint`）、GitHub Token（`GitHubTokenStore`）都在 Windows 注册表；换到 Linux 后全部为空 ⇒ 用户需要重新配置（首次引导可接受，但从 Windows 迁过来的用户会感觉「设置丢了」）。
- **安全**：`GitHubTokenStore` 把 token 明文写进 `Preferences`（Linux 下就是明文 XML 文件，权限默认 600/644 取决于 umask）；`credential.key`/DB 内敏感字段虽加密，但 token 这条是明文。建议 Phase 2/9 把 token 迁入平台凭证库（Windows DPAPI / Linux libsecret），或至少在文档中明示风险（P2）。

### 5.4 XDG 建议（供 ADR/Phase 2 参考）

| 用途 | 建议位置 | 迁移/兼容策略 |
| --- | --- | --- |
| 主数据（`yunx.db`、`credential.key`、`files/`） | `$XDG_DATA_HOME/yunx-desktop`（默认 `~/.local/share/yunx-desktop`） | 首次启动检测 `~/.yunx-desktop`：存在且新位置不存在 → 复制或 rename 后写标记；保留 `YUNX_DESKTOP_DATA_DIR` 覆盖（容器/测试需要） |
| 缓存（下载分片、合轨临时、CEF 缓存/用户数据） | `$XDG_CACHE_HOME/yunx-desktop`（默认 `~/.cache/yunx-desktop`） | 与 `dbDir` 分离（`credential.key` 必须与 db 同目录，缓存可清） |
| 日志/崩溃转储 | `$XDG_STATE_HOME/yunx-desktop` 或 `<dataDir>/diagnostic_logs` | 首版可维持现状（`<dataDir>/diagnostic_logs`），仅在文档说明；后续再迁 |
| 设置/偏好 | `$XDG_CONFIG_HOME/yunx-desktop/settings.json`（长期） | 短期可继续 `java.util.prefs`，但需保证「数据目录迁移不丢设置」至少提供导出/导入；长期建议自有 JSON 存储（与 ADR-003 的 paths 接口分离） |

**关键约束（务必写进 ADR）**：`credential.key` 与 `yunx.db` 必须同目录（`AppContext.kt:13-16` 文档、`DbKeyStore.keyFile(dbDir, legacyDataDir)` 的查找顺序 `DbKeyStore.kt:71-76`）；因此「把 cache 分离到 `~/.cache`」不能把 db 拆出去，只能拆缓存。

---

## 6. 凭证与安全审计

### 6.1 档位模型（基线实现）

| 档位 | 标识 | 密钥封装方式 | 基线支持 | 位置 |
| --- | --- | --- | --- | --- |
| LOOSE | `loose` | 裸密钥写 `credential.key`（同目录明文） | 支持 | `DbKeyStore.kt:31-47`、`:136-141` |
| NORMAL（默认） | `normal` | 机器指纹派生密钥（PBKDF2）+ `mk:v1:` 封装 | 支持，**默认档** | `:44-45`、`:193-197`、`:209-218` |
| STRICT | `strict` | Windows DPAPI 包裹 + `dpapi:v1:` | 仅 Windows | `:228-238` |
| STRICTEST | `strictest` | DPAPI + SQLCipher（未实现，`isSupported=false`） | 不支持（历史遗留枚举） | `:24-26`、`:38` |

### 6.2 Linux 上的失败链（P0，逐步可复现）

1. 默认档 NORMAL 的「机器绑定」要求 `machineFingerprint`（`DbKeyStore.kt:209-218`）= `"yunx-desktop|" + os.name + "|" + os.arch + "|" + MachineGuid`；
2. `machineGuid()`（`:221-225`）读 `HKLM` 下 `SOFTWARE\Microsoft\Cryptography` 的 `MachineGuid`，Linux 上 `Advapi32Util` 根本不可用（JNA 只随带 Windows 库；`runCatching` 返回 null）；
3. 因此抛 `MachineFingerprintUnavailable`（`:206`、`:214-216`），`machineKey` 无法派生；
4. `loadOrCreate`（`:88-101`）在**首次安装、无 `credential.key`** 时也要走 `writeWrapAtomically` → `wrapMachineKey` → 同一异常 ⇒ **连密钥文件都创建不出来**；
5. 已有 `credential.key`（例如把 Windows 数据目录拷到 Linux）情况更糟：`unwrap` 走 `mk:v1:` 分支（`:114-131`）→ 同样失败；且指纹里含 `os.name`，**即使 Linux 能拿到等价机器 ID，Windows 生成的 `mk:v1` 在 Linux 也永远解不开**（设计上的跨平台不兼容，不是 bug）；
6. `CredentialCipher`（`data/security/CredentialCipher.kt:31-34`、`:48-60`）的 `loadKeyWithRetry` 把 `MachineFingerprintUnavailable` 归入「瞬时错误」（`:65`），重试一次后仍失败 → 抛出给调用方 ⇒ 登录态/凭证读写不可用；
7. **额外风险**：`loadKeyWithRetry` 在**非瞬时**失败时会把 `credential.key` 改名为 `.unreadable` 并生成新密钥（`:56-58`）。若 Linux 实现错误地把「平台不匹配」当成永久损坏，会把用户仍可用的 Windows 密钥文件废掉 ⇒ 移植时必须**显式禁止**这条路径在「平台/指纹不匹配」时触发。

### 6.3 各档位在 Linux 的处置建议

| 档位 | Linux 处置 | 理由 |
| --- | --- | --- |
| NORMAL | 保留语义，但机器指纹改为 Linux 稳定标识：`/etc/machine-id`（systemd 标准，只读）+ `boot_id` 不参与；对容器克隆要注意 `/etc/machine-id` 可能重复（可接受，或叠加 DMI `product_uuid`） | 默认档无需用户选择，必须能开箱可用；且不能引入需要交互的 keyring 才能读密钥（否则无桌面会话/无 DBus 时不可用） |
| STRICT | 不映射到 libsecret（libsecret 需要 D-Bus 会话，无头/无 keyring 环境会失败）；改为「DPAPI 不可用 → 该档在 Linux 显示为不支持」并回退 NORMAL（UI 明示） | `wrapDpapi/unwrapDpapi` 均有 `require(isWindows())`（`:228-238`），强映射会把「可选高安全档」变成「启动/登录阻塞」 |
| STRICTEST | 继续不支持（UI 已说明「SQLCipher 暂未支持」，`StorageDirectoryScreen.kt:957`） | 与平台无关 |
| 密文格式 | 新增平台前缀（如 `lin:v1:`）或在 `mk:v1` 的 payload 中带平台字段，**绝不复用 `mk:v1` 表示 Linux 产物** | 避免同一文件在双平台间来回拷贝时被误判；也便于未来迁移工具识别 |

**若不想改密钥格式**（最小改动方案）：Linux 默认档降为 LOOSE（裸密钥，权限 600 + 文档明示风险），并在 `StorageDirectoryScreen` 提供「严格档仅 Windows 可用」的说明。这能最快解除 P0，但安全性下降，建议作为 Phase 2 的过渡方案并写进 ADR-003/安全说明。

### 6.4 其他凭证/隐私相关发现

| 项目 | 位置 | Linux 结果 | 级别 |
| --- | --- | --- | --- |
| 浏览器 Cookie 导入（Chromium 系） | `util/BrowserCookieImporter.kt:11-14`（文档：`v10`=DPAPI、`v20`=App-Bound 不可解）、`:48-49`（`LOCALAPPDATA`/`APPDATA` 为空即返回空列表）、`:54-56`（`Google\Chrome\User Data` 等）、`:73`/`:103`（`Network\Cookies` 反斜杠字面量）、`:144-161`（`Crypt32Util.cryptUnprotectData`） | **fail-soft**：直接返回空列表，不崩溃；功能不可用。Linux 上浏览器 Cookie 加密体系不同（Chromium 用 `v10`+keyring 派生密钥；Firefox 无加密），**不能照搬 DPAPI 实现** | P1（功能）；P2（替代方案） |
| Firefox Cookie 导入 | `BrowserCookieImporter.kt:168+`（`importFirefox`，读 `cookies.sqlite`） | 若路径改为 XDG（`~/.mozilla/firefox/<profile>/cookies.sqlite`）则**可复用**，是 Linux 上最现实的登录替代路径 | P1（建议优先做） |
| 迅雷设备指纹 | `XunleiDeviceFingerprint.kt:40-57`（prefs 存 `id/peer/sign`） | 平台无关，可用；迁移会丢（重新生成即可） | P2 |
| GitHub Token | `data/network/GitHubTokenStore.kt`（`Preferences` 明文） | 可用但明文；见 5.3 | P2 |
| 数据目录权限 | `AppContext.kt:75-78` 只 `mkdirs`，未设 0700 | Linux 多用户主机上 `~/.yunx-desktop` 默认受 umask 影响（常见 755，`credential.key` 644）⇒ 同机其他用户可读密钥文件（若 LOOSE 档则直接暴露密钥） | P2（建议 `Files.setPosixFilePermissions` 600/700） |
| 日志脱敏 | `util/LogRedactor.kt`、`util/Sensitive.kt` 存在 | 跨平台可用；导出日志（`LogExporter.kt` 记录 OS/JDK 版本 `:27-28`）不含平台密钥 | 正面 |

### 6.5 本章结论

- 凭证链是 Linux 移植的**第二个 P0**：默认配置下凭证存储完全不可用，且现有错误恢复逻辑存在「误删可用密钥」的风险。
- 推荐顺序：先让 `CredentialCipher`/`DbKeyStore` 在 Linux 能稳定派生密钥（`/etc/machine-id` 方案或过渡 LOOSE），再谈 STRICT/libsecret；不要为 STRICT 引入 D-Bus 强依赖。
- 浏览器登录的替代路径应优先做 **Firefox Cookie 导入**（无平台加密），Chromium 系在 Linux 需要 keyring，复杂度高、优先级低。

---

## 7. 核心功能审计

### 7.1 分享链接解析

**结论：解析/网络层没有平台依赖，Linux 可原样复用（正面）。** 依据：类别扫描中 `data/network/` 与解析相关的文件均未命中 JNA、注册表、`ProcessBuilder`、`os.name`、`java.library.path`（唯一相关项是 `data/network/SystemProxy.kt` 的系统代理读取，已单独审计）；HTTP 使用 OkHttp 4.12.0（纯 Java），JSON 使用 `org.json`（纯 Java），重定向/签名/Referer 逻辑不涉及操作系统 API。

需要单独注意的非平台风险（不在本审计范围，但会影响 Linux 首测）：证书信任库（`jlink` 打包后若裁剪 `java.base` 的 `cacerts` 会无法 HTTPS）、代理变量（`HTTP_PROXY`/`HTTPS_PROXY` 在 Linux 更常见，而基线只读 Windows 系统代理，见 8.8）、容器网络（podman 默认 NAT 下 GitHub/网盘可达性）。

### 7.2 下载核心

| 能力 | 基线实现 | Linux 结果 | 级别 |
| --- | --- | --- | --- |
| HTTP 分片/多线程下载 | 纯 Java + OkHttp；分片/合轨目录在数据目录内 | 可用 | 正面 |
| 路径/文件名策略 | `data/download/DownloadPathPolicy.kt:31`/`:33` 使用 `File.separatorChar`/`File.separator`；`StorageMigrator.kt` 同样使用 `File.separator` | 可用（Linux 为 `/`） | 正面 |
| 下载分组去重 | `data/download/DownloadGrouping.kt:51-52` 按 `os.name` 切换文件名大小写比较（Windows 不敏感 / 其他平台敏感） | 行为随平台改变（Linux 大小写敏感，同名不同大小写会分成两组）；需确认这是期望语义还是历史兼容 | P2 |
| HLS（TS）合并为 MP4 | `data/download/DownloadManager.kt:2606`/`:2625`/`:3303` 处需要 ffmpeg；无 ffmpeg 时保留 TS | `FfplayManager.locateFfmpeg()` 在 `data/preview/FfplayManager.kt:171-179` **非 Windows 直接返回 null** ⇒ 即使系统装了 `ffmpeg` 也用不上，HLS 交付降级为 TS | **P1** |
| DASH 合轨 | `data/download/FfmpegMuxer.kt:17` 取 `locateFfmpeg()`；`:34-35`、`:55-58` 取不到即 `return false`；`DownloadManager.kt:2764-2774` 先 ffmpeg 后纯 Java 兜底 | 纯 Java 兜底可用（`org.mp4parser`），但 CPU 更高、部分流可能失败 | P1（性能/成功率） |
| ffmpeg/ffplay 供给 | `FfplayManager.kt:53` `EXE_NAME="ffplay.exe"`；`:73`/`:77` 仅指向 gyan.dev / codexffmpeg 的 **Windows** zip；`:125-128` 固定 `bin/ffplay.exe`/`ffmpeg.exe` | Linux 无法安装/定位；引擎安装页会下载 Windows 二进制 | P1 |
| P2P / BT / 磁力（Gopeed） | `data/gopeed/GopeedEngine.kt:27`（文档写明 `gopeed-web-<ver>-windows-amd64.zip` 内 `gopeed.exe`）、`:66`、`:121`、`:148`/`:161-176`（zip 内按名找 `gopeed.exe`）；`data/gopeed/GopeedKernelProvisioner.kt:24`（文档）、`:101` 资产名硬编码 `windows-<arch>` | 无法拉取引擎 ⇒ P2P/BT 功能不可用（HTTP 下载不受影响） | P1 |
| 下载时阻止休眠 | `DownloadManager.kt:1036`/`:1044` 调 `WindowsKeepAwake.acquire()/release()`；实现为 JNA `Kernel32.SetThreadExecutionState`（`util/WindowsKeepAwake.kt:10`/`:15`/`:29-41`），**无 `isWindows` 门控但 `runCatching` 吞异常** | 不崩溃、静默无效 ⇒ 长下载期间系统可能休眠 | P1（需 `systemd-inhibit`/D-Bus 替代） |
| 系统代理 | `data/network/SystemProxy.kt:52-56` 非 Windows 返回 `Unavailable`；调用方按直连处理（`Main.kt:93-120`） | 不读 `HTTP_PROXY`/`ALL_PROXY`，企业/校园网环境可能无法联网 | P1（Linux 应读环境变量 + `gio`/`gsettings`） |

### 7.3 浏览器登录（两条路径都要审计）

**路径 A：内嵌 Chromium（JCEF）**

- 依赖：`me.friwi:jcefmaven:132.3.1` + `jcef-natives-windows-amd64`（`desktop/build.gradle.kts:62-74`）；Linux 缺 `jcef-natives-linux-amd64` ⇒ `CefAppBuilder` 找不到原生包，初始化失败。
- 失败被兜住：`ui/jcef/JcefHolder.kt:92`（`catch (t: Throwable)`）、`:108-133`（`initInBackground` 内 `runCatching`）⇒ 不崩溃，但浏览器页不可用。
- 原生库装载机制本身跨平台：`ui/jcef/JcefNativesInstaller.kt:49-58`（从 `app/jcef-natives.tar.gz` 解包）、`:92-97`（扫描 `java.library.path` 找归档）不依赖 Windows；但归档由 Windows 专用打包脚本生成（`JcefNativesPacker` + `portable-package.ps1`），Linux 需等效脚本用 linux 原生 jar 重打。
- `killStaleJcefHelpers()`（`JcefHolder.kt:128-133`）用 `ProcessHandle` 跨平台实现，可用。

**路径 B：导入浏览器 Cookie**

- 见 6.4：Linux 直接返回空列表（`util/BrowserCookieImporter.kt:48-49`）；DPAPI 解密（`:144-161`）与 Windows 路径（`:54-56`/`:73`/`:103`）都不可用。

**结论**：Linux 上「登录」链路的两条自动化路径同时失效 ⇒ 属于**核心功能阻塞（P1，但与凭证 P0 叠加后用户体验等同 P0）**。最小可行顺序：① 修凭证（P0）；② JCEF linux 原生库 + Linux 打包脚本（P1）；③ Firefox Cookie 导入（低风险补充）。

### 7.4 视频预览

| 组件 | 位置 | Linux 结果 | 级别 |
| --- | --- | --- | --- |
| 引擎选择 | `ui/components/VideoPreviewOverlay.kt:807-813`：设置「自动」→ `FfplayManager.locate() != null` 才用 ffplay，否则 JavaFX；设置「内置 JavaFX」强制 JavaFX；设置「FFplay」强制 ffplay（不给回退） | Linux 上 `locate()` 恒 null（`FfplayManager.kt:157-161`）⇒「自动」退到 JavaFX；用户手动选「FFplay」会看到下载引导（Windows 二进制） | P1 |
| JavaFX 播放器 | `VideoPreviewOverlay.kt:64`（`JFXPanel`）、`:70-71`（`MediaPlayer`/`MediaView`）、`:242`、`:445`、`:629-645`（`JavaFxRuntime.ensureInitialized` 无 try/catch，直接 `JFXPanel()`） | 依赖 `:win` 分类器 ⇒ 缺 Linux 原生库时首个预览页抛 `UnsatisfiedLinkError`，异常传播到组合线程/EDT | **P1** |
| ffplay 在线预览 | `data/preview/FfplayManager.kt:157-163` 非 Windows 返回 null；`data/preview/FfplayWindowFx.kt:98-107` JNA `user32` 门控、`:213` `SetParent`；`FfplayPlayer.kt` 下载引导 | 在线/HLS 预览不可用；`FfplayWindowFx` 只影响「嵌入播放器窗口」，不崩 | P1 |
| 本地预览兜底 | `Mp4PreviewSession`/`HlsPreviewSession`（`data/preview/`）走本地回环 HTTP（`jdk.httpserver` 已在 `:269` 声明） | 若 JavaFX 原生库补齐，本地 MP4 预览可用；HLS 预览需 ffplay ⇒ 仍不可用 | P1（依赖 JavaFX 修复） |
| 播放器 UI | `VideoPreviewOverlay.kt` 主体（Compose）、`FxVideoController`（`:415-566`）、全屏 `PreviewFullscreen`（`:654+`，AWT `setFullScreenWindow`） | Compose 部分跨平台；全屏在 Wayland/Niri 下受合成器策略影响（需实机验证） | P2（待验证） |

### 7.5 自动更新与引擎管理

| 项目 | 位置 | Linux 结果 | 级别 |
| --- | --- | --- | --- |
| 更新检查 | `data/update/UpdateChecker.kt`；GitHub API 资产模型 `data/network/GitHubApi.kt`/`GitHubModels.kt`；版本常量由构建生成（`desktop/build.gradle.kts:104-128`） | 检查本身可用；但资产匹配与安装动作面向 Windows | P1 |
| 更新对话框 | `ui/screens/UpdateDialog.kt:41`（注释：安装版 `.exe` + 便携版 `.zip` 两个入口）、`:62-63`（`endsWith(".exe")` / `.zip`）、`:191`（按钮「下载安装版 (.exe)」） | Linux 用户会被引导下载 Windows 安装包 ⇒ 必须按平台选择资产（tar.gz/RPM/DEB）或直接跳转发布页 | **P1** |
| Gopeed 引擎安装 | 见 7.2；`GopeedKernelProvisioner.kt:101` 资产 `windows-<arch>` | Linux 无法供给；应改为按平台拼资产名（官方提供 linux-amd64 包）或禁用该引擎并提示 | P1 |
| ffmpeg 引擎提示 | `ui/EngineInstallPrompt.kt:31-36`/`:70-71`（文案与 `ffmpeg.exe`，DASH 合轨「只提示不阻塞」） | Linux 文案/下载链接错误；功能上不阻塞主流程 | P2 |
| 开机自启动 | 严格检索 `CurrentVersion\Run`/`schtasks`/`Autostart`：**0 命中** | 基线没有自启动实现（Windows 也没有），无需移植；若产品需要，Linux 用 `systemd --user`/XDG autostart | — |

### 7.6 安装器/分发（与 3.3 合并结论）

Inno Setup `.iss`（`installer/YunX-Desktop.iss`：`AppExe="YunX-Desktop.exe"`、`PrivilegesRequired=lowest`、`DefaultDirName={autopf}`、`AppUserModelID: "YunX.Desktop"`）为 Windows 专属；Linux 需要 RPM spec（`BuildRequires: java-17-openjdk-devel`、app-image 打进 `/usr/lib/yunx-desktop`、`/usr/bin/yunx-desktop` 符号链接、`.desktop` + 图标 + AppStream `metainfo.xml`）或 AppImage。该内容是 Phase 8 的 P0 交付项，不是「能否跑」的阻塞。

---

## 8. 桌面集成审计

| 能力 | 基线位置 | Linux 结果 | 级别 |
| --- | --- | --- | --- |
| 托盘图标 | `util/TrayManager.kt:37`（`SystemTray.isSupported()` 早返回）、`:40-55`（AWT `TrayIcon` + 空 `PopupMenu`，注释说明 Windows 必须设才会收右键）、`:56-59`（`runCatching` add）、`:84-88`（classpath `icon.png`） | 多数 Linux 桌面 AWT `SystemTray` 不可用 → 无托盘；即使可用也不显示菜单（右键走 Win32 菜单）。启动不崩 | P1 |
| 托盘右键菜单 | `Main.kt:278-304` + `util/Win32PopupMenu.kt`（JNA `user32` + 原生菜单） | 不可用；Linux 用 `libayatana-appindicator`/SNI（Phase 5）或 GTK 菜单 | P1 |
| 通知 | `util/WindowsToastNotifier.kt`（PowerShell + AUMID `YunX.Desktop`，注册表注册 Toast）；`TrayManager.kt:77-81` 的 `displayMessage` | 两者在 Linux 无效；需 D-Bus `org.freedesktop.Notifications`（Phase 5） | P1 |
| 剪贴板 | `util/DesktopActions.kt` 内剪贴板辅助（AWT `Toolkit.systemClipboard`），无平台判断 | AWT 走 XWayland 时通常可用；原生 Wayland 下需实机验证（Niri 通常启用 XWayland） | P2（待验证） |
| 文件/目录选择器 | `util/DesktopActions.kt`：`pickDirectory()` 非 macOS/Windows 走 `JFileChooser(DIRECTORIES_ONLY)`（`DesktopActions.kt:203`、实现 `:206-221`；注释 `:171` 明说 Linux 用 Swing）；`pickFile()` 非 Windows/macOS 走 AWT `FileDialog`（`:237`/`:245` 附近，注释 `:228`）；`pickSaveFile()` 同构；Windows 原生实现 `util/WindowsFilePicker.kt`/`WindowsFolderPicker.kt` 带 `Result.Unavailable` 回退 | **已可用（正面）**：Linux 自动降级到 Swing/AWT，不会崩；缺点是非原生外观、Wayland 无 XDG Portal（文件对话框可能小/位置不佳） | P2（体验）；Phase 5 建议接 `xdg-desktop-portal` FileChooser |
| 打开文件/URL | `DesktopActions.kt:42-50`（`Desktop.getDesktop().open`）、`:159-163`（`Desktop.browse`）——均 `runCatching` | Linux 通过 `xdg-open` 可用（**正面**） | 正面 |
| 在文件夹中显示 | `DesktopActions.kt:52-79`：Windows 分支 `ShellExecute`/`explorer.exe /select`（`:65`），**回退分支 `:75-78` 仍无条件执行 `ProcessBuilder("explorer.exe","/select,", path)`** | Linux 恒 false（按钮无效/日志报错）。替代：`xdg-open <dir>`（无「选中」语义）或 FileManager1 D-Bus `ShowItems` | **P1** |
| 打开下载目录 | `DesktopActions.kt:81-89`，`:86` 无条件 `ProcessBuilder("explorer.exe", dir)` | Linux 恒 false | **P1** |
| 重启应用 | `DesktopActions.kt:114-131`：`launcherExe()` 取 Windows 启动器，再 `cmd.exe /c ping ... start` 延迟重启 | Linux false/不可用。替代：`ProcessBuilder(bin/yunx-desktop)`（jpackage 启动器路径可用）或 shell 延迟重启 | **P1** |
| 关机 | `DesktopActions.kt:133-147`：`:143` 非 Windows 早返回 false，之后才 `shutdown /s` | 功能缺失（P2）；Linux 可用 `systemctl poweroff`/`loginctl`（需权限策略，建议默认不提供） | P2 |
| 窗口特效/淡入淡出 | `util/WindowFx.kt`：`:29-34` lazy `user32` 且 `isWindows` 门控；`:89-90` 无 API 直接执行回调 | 无淡入效果，不崩 | P2 |
| 自绘标题栏/暗色 | `util/WindowsTitleBar.kt`：`:54` `isWindows`、`:72`/`:100`/`:151` 早返回、`:116-121` DWM 属性；`util/DarkMode.kt:64-69`/`:72-75` 门控 | Linux 用系统装饰（Niri 客户端装饰），无暗色注入；主题跟随系统需另做（Phase 5） | P2 |
| 单实例 | `util/SingleInstance.kt:37-38`（文件锁）、`:62` 早返回、`:64-71` Win32 聚焦 | 单实例可用；二次启动不聚焦已有窗口（P2，Linux 可用 `gtk_window_present`/D-Bus/`niri msg`） | P2 |
| 系统代理 | `data/network/SystemProxy.kt:52-56` | 返回 `Unavailable`，按直连；不读 `HTTP_PROXY`/`gsettings`（P1） | P1 |
| 渲染 API/GPU | `util/RenderApiChooser.kt:35`（`chooseWindows()`）、`:55-73`（注册表 `HARDWARE\DEVMAP\VIDEO`，全部 `runCatching`）；仅 `Main.kt:72-79` Windows 分支调用 | Linux 不进入该路径（**正面**）；Wayland 下 Skiko 默认 OpenGL/软件回退需实机验证 | P2（待验证） |
| 阻止休眠 | `util/WindowsKeepAwake.kt:29-41`（无平台判断、`runCatching`）；`DownloadManager.kt:1036`/`:1044` 调用 | 静默无效；Linux 用 `systemd-inhibit`/D-Bus `org.freedesktop.ScreenSaver.Inhibit` | P1 |
| 窗口位置（自定义选位） | `util/PositionPicker.kt:35-47`（资源缺失 → 日志 + null）、`:100-102`（解包 `.exe` 到临时目录）、`:119-120`（开发态搜索 `build/`）；资源由 Windows 脚本 csc 生成 | Linux 无资源 ⇒ 功能静默不可用；Wayland/Niri 下绝对定位受合成器限制 | P2 |
| 窗口位置恢复/多屏 | `Main.kt:255-262`、`:397-425`（`GraphicsEnvironment`、`isPointOnAnyScreen`） | 可用；Wayland 下绝对定位可能被合成器忽略（需实机验证） | P2（待验证） |

---

## 9. 原生代码与脚本审计

| 文件 | 内容 | Linux 需求 | 级别 |
| --- | --- | --- | --- |
| `desktop/native/darkmode.cpp` | 调用 `DwmSetWindowAttribute` 的 DLL（构建任务 `desktop/build.gradle.kts:205-228`） | 不参与 Linux 构建；Linux 暗色见 8 章 | P2 |
| `launcher/Launcher.cs` | Windows 启动器：单实例转发、崩溃重启、splash（`Main.kt:176` 的 `YUNXPC_SPLASH` 由它设置） | Linux 由 jpackage 启动器替代；崩溃重启可后续用 systemd/脚本 | P1（可下线，不阻塞运行） |
| `picker/PositionPicker.cs` | WinForms 全屏遮罩选位器 | 无替代实现；功能建议改用 `niri msg` 或下线 | P2 |
| `installer/YunX-Desktop.iss` + `installer/ChineseSimplified.isl` | Inno Setup 6 安装包（`AppExe`、`AppId`、`PrivilegesRequired=lowest`、`AppUserModelID`） | RPM/DEB/AppImage（Phase 8） | P0（交付） |
| `installer-package.ps1` / `portable-package.ps1` / `run.ps1` / `run.bat` / `jdk-setup.ps1` | Windows 构建/打包/安装链；`portable-package.ps1:144-173` 的 jar 裁剪（sqlite 原生库、skiko）只针对 Windows | Linux 脚本链（`scripts/`）重建；裁剪逻辑不能照抄（Linux 需要 linux 原生库） | P0（交付） |
| `.github/workflows/pr-portable.yml` | `windows-latest` 上的便携包冒烟 | 新增 Linux job（Fedora 容器或 `ubuntu-24.04` + podman） | P1（CI） |
| `browser-extension/` | Chrome 扩展（`manifest.json`/`background.js`/`content.js`/`popup.*`/`_locales`） | 浏览器扩展与 OS 无关，Linux 直接复用（**正面**）；它依赖的本地端点由 `data/bridge/BrowserBridgeServer.kt` 提供，跨平台 | 正面 |

---

## 10. 已经具备的 Linux 降级点（避免重复劳动）

以下能力在 Linux 上**已经能工作或已经安全降级**，移植时不需要重新设计，只需回归验证：

| 能力 | 证据 | 状态 |
| --- | --- | --- |
| 目录选择器 | `DesktopActions.kt:203`（`return swingDirectoryChooser()`）、`:206-221` | 可用（Swing `JFileChooser`） |
| 文件选择/保存 | `DesktopActions.kt:237`/`:245` 附近的 AWT `FileDialog` 回退（注释 `:228`） | 可用（AWT `FileDialog`） |
| 打开文件 / 打开 URL | `DesktopActions.kt:42-50`、`:159-163` | 可用（`xdg-open`） |
| 窗口置前 | `DesktopActions.kt:91-112` 纯 AWT（`toFront`/`requestFocus`/`ICONIFIED` 还原） | 可用 |
| 单实例锁 | `SingleInstance.kt:37-54`（`RandomAccessFile.tryLock`，失败 fail-open） | 可用 |
| 托盘不崩溃 | `TrayManager.kt:37`、`:56-59` | 静默降级 |
| 暗色/窗口特效不崩溃 | `DarkMode.kt:64-69`、`WindowFx.kt:29-34`/`:89-90`、`WindowsTitleBar.kt:72/100/151` | 静默降级 |
| 系统代理不崩溃 | `SystemProxy.kt:52-56` | 显式 `Unavailable` |
| JCEF 初始化失败不崩溃 | `JcefHolder.kt:92`、`:108-133` | 记录后降级 |
| 选位器缺失不崩溃 | `PositionPicker.kt:45-47` | 记录后返回 null |
| Cookie 导入不崩溃 | `BrowserCookieImporter.kt:48-49` | 返回空列表 |
| 阻止休眠失败不崩溃 | `WindowsKeepAwake.kt:29-41`（`runCatching`） | 静默无效 |
| 渲染 API 不触碰注册表 | `Main.kt:72-79` | 已门控 |
| 数据目录/日志位置 | `AppContext.kt:75-78`、`DiagnosticLog.kt:27`/`:403` | 可用（`~/.yunx-desktop/diagnostic_logs`） |
| app 根目录解析 | `AppContext.kt:201-210`（`jpackage.app-path`） | 可用 |
| 路径分隔符 | `DownloadPathPolicy.kt:31`/`:33`、`StorageMigrator.kt` | 可用 |
| 浏览器扩展 | `browser-extension/`（纯 JS） | 可复用 |
| 纯 JVM 业务（解析/HTTP/JSON/MP4 mux） | 依赖清单第 2 章；扫描无 Windows API | 可复用 |

---

## 11. 平台抽象接口边界建议（对齐 ADR-002 / ADR-003）

原则（与 ADR-003 一致）：**能力接口 + 显式 `Unsupported` 结果**，禁止在业务层散落 `isWindows`；Windows 实现保留并包裹，Linux 实现新增；`Unsupported` 必须可观测（记录一次日志/UI 提示），**绝不能假装成功**。

| 接口 | 职责 | 基线调用点（证据） | Windows 实现 | Linux 实现 | Unsupported 语义 |
| --- | --- | --- | --- | --- | --- |
| `PlatformPaths` | data/db/cache/log/tmp 目录、XDG 解析、旧目录迁移 | `AppContext.kt:23-70`、`:88-113`、`:201-210` | `%USERPROFILE%\.yunx-desktop` | `$XDG_*` + `~/.local/share` + `~/.cache`，保留 `YUNX_DESKTOP_DATA_DIR` | 不适用（必须始终可用） |
| `MachineIdentity` | 稳定机器标识（用于密钥派生） | `DbKeyStore.kt:209-225` | `MachineGuid`（注册表） | `/etc/machine-id`（+ 可选 DMI `product_uuid`） | 读取失败 ⇒ 抛类型化错误，**禁止**生成新密钥 |
| `CredentialProtection` | 密钥封装/解包（档位语义） | `DbKeyStore.kt:136-141`、`:209-238`；`CredentialCipher.kt:31-60` | 裸密钥 / PBKDF2 / DPAPI | 裸密钥（LOOSE 过渡）或 PBKDF2(`/etc/machine-id`)；STRICT 不可用 | STRICT 在 Linux 返回 `Unsupported`（UI 明示），不回退破坏性路径 |
| `FilePicker` | 打开/保存/目录选择 | `DesktopActions.kt:165-300`；`WindowsFilePicker.kt`/`WindowsFolderPicker.kt` | Win32 原生对话框 | AWT `FileDialog`/Swing `JFileChooser`（现状），Phase 5 接 `xdg-desktop-portal` | 用户取消 vs 不可用要区分 |
| `OpenExternal` | 打开文件/URL/在文件夹中显示/打开目录 | `DesktopActions.kt:42-89` | `Desktop`/`ShellExecute`/`explorer.exe` | `Desktop.open`/`browse` + `xdg-open`（目录）；`ShowItems` via D-Bus（可选） | 返回 `Unavailable`，UI 提示 |
| `AppLifecycle` | 重启应用、关机 | `DesktopActions.kt:114-147` | `cmd.exe`/`shutdown /s` | `bin/yunx-desktop` 重启；关机默认 `Unsupported` | `Unsupported` |
| `NotificationService` | 系统通知 | `WindowsToastNotifier.kt`；`TrayManager.kt:77-81` | PowerShell Toast + AUMID | D-Bus `org.freedesktop.Notifications`（Phase 5） | `Unsupported` + 应用内提示 |
| `TrayService` | 托盘图标/菜单/点击事件 | `Main.kt:278-304`；`TrayManager.kt`；`Win32PopupMenu.kt` | AWT `SystemTray` + Win32 菜单 | SNI/AppIndicator（Phase 5）或 `Unsupported` | `Unsupported`（隐藏托盘相关 UI） |
| `SingleInstance` | 实例锁 + 聚焦已有实例 | `SingleInstance.kt:37-71` | 文件锁 + `FindWindow/SetForegroundWindow` | 文件锁 + D-Bus/`gtk_window_present`/`niri msg` | 聚焦 `Unsupported` 但锁必须可用 |
| `KeepAwake` | 下载期间阻止休眠 | `WindowsKeepAwake.kt:29-41`；`DownloadManager.kt:1036/1044` | `SetThreadExecutionState` | `systemd-inhibit` 子进程或 D-Bus Inhibit | `Unsupported`（静默日志一次） |
| `WindowEffects` | 暗色标题栏/淡入/标题栏高度 | `WindowFx.kt`、`WindowsTitleBar.kt`、`DarkMode.kt`；主题分支 | DWM/user32/darkmode.dll | GTK/Adw 主题（Phase 5）或 `Unsupported` | `Unsupported` |
| `SystemProxy` | 读取系统代理 | `SystemProxy.kt:52-72`；`Main.kt:93-120` | 注册表 Internet Settings | 环境变量 `HTTP(S)_PROXY`/`NO_PROXY`（Phase 2 可先做）+ `gsettings`（可选） | `Unavailable`（现状） |
| `RendererHints` | 渲染 API/GPU 建议 | `RenderApiChooser.kt`；`Main.kt:72-79` | 注册表 GPU 名 | 不适用（恒 `Unsupported`/默认） | `Unsupported` |
| `ReleaseAssets` | 更新资产选择/校验/安装 | `UpdateDialog.kt:41/62-63/191`；`UpdateChecker.kt`；`GitHubApi.kt`/`GitHubModels.kt` | `.exe`/`.zip` | tar.gz/RPM/DEB + 校验和 + 跳转发布页 | `Unsupported`（提示手动更新） |
| `PreviewEngine` | ffplay/ffmpeg 定位、供给、版本 | `FfplayManager.kt:73-77`/`:157-179`；`FfmpegMuxer.kt:17`/`:34-35`；`EngineInstallPrompt.kt:31-71` | 私有 `bin/*.exe` + Windows zip | PATH 探测（`ffmpeg`/`ffplay`）+ Fedora `ffmpeg-free`/自带静态构建 | `Unavailable`（UI 关闭 ffplay 选项） |
| `WebViewHost` | JCEF 原生库供给/初始化/登录页 | `JcefHolder.kt:108-133`；`JcefNativesInstaller.kt:49-58/92-97`；`JcefNativesPacker` | Windows CEF 原生库 | `jcef-natives-linux-amd64` + Linux tar.gz 打包 | `Unsupported` ⇒ 关闭浏览器登录入口、提示用 Cookie |
| `BrowserCookieImport` | 导入浏览器 Cookie | `BrowserCookieImporter.kt:48-49/144-161` | Chromium DPAPI + Firefox | Firefox（无加密）优先；Chromium 需 keyring（可选） | 空结果 + 说明 |
| `DownloadEngineProvisioner` | Gopeed 引擎供给 | `GopeedEngine.kt:27/66/121/148-176`；`GopeedKernelProvisioner.kt:101` | Windows zip | linux-amd64 zip（改资产名） | `Unsupported`（隐藏 P2P 入口） |
| `WindowPositionPicker` | 自定义窗口位置 | `PositionPicker.kt:35-47/100-120` | WinForms `.exe` | Niri 命令 / 或 `Unsupported` | `Unsupported`（隐藏选项） |

**落地建议**：
1. 接口粒度按上表 19 个能力划分（ADR-003 已列的主要能力都在其中：通知、托盘/原生菜单、文件选择器、打开外部、单实例、凭证保护、保持唤醒、窗口特效、主题、代理、更新器；额外补 `MachineIdentity`、`PlatformPaths`、`PreviewEngine`、`WebViewHost`、`BrowserCookieImport`、`DownloadEngineProvisioner`、`ReleaseAssets`、`WindowPositionPicker`）。
2. 每个接口返回 sealed `Result`（`Success`/`Unavailable(reason)`/`Unsupported(reason)`），**不要**用 `Boolean`（基线里大量 `Boolean` 返回值已导致「失败原因不可见」，如 `DesktopActions.revealFile/openDirectory`）。
3. 接口实现必须惰性：构造函数/类加载不得触碰注册表/原生库/D-Bus，避免把 4.2 的「首次使用失败」提前成「启动失败」。
4. 业务层只通过 `Platform.xxx` 访问，**禁止**新增 `System.getProperty("os.name")`；`DownloadGrouping.kt:51-52` 这类「按平台改语义」的地方要显式写进接口注释，而不是散落判断。

---

## 12. 结论

### 12.1 启动阻塞

**没有「启动即崩」项。** 基线启动链（`Main.kt:30-334`）在 Linux 上可推进到主窗口；所有 Windows 专用调用都有门控或兜底（第 4 章逐行证据）。因此 Phase 1 不需要「防崩补丁」，而是修 4.2 的四个「首次使用失败点」。

### 12.2 核心功能阻塞

| 功能 | Linux 状态 | 根因 | 级别 |
| --- | --- | --- | --- |
| 应用数据库/下载记录/设置持久化 | **不可用** | `sqlite-jdbc` 仅 Windows 原生库 | P0 |
| 凭证/登录态存储 | **不可用**（默认档） | `MachineGuid` + DPAPI + 默认 NORMAL | P0 |
| 构建/打包/交付 | **不可用** | `TargetFormat.Exe`、`compileDarkMode`、`.ps1`/`.iss`/`.cs`、`windows-latest` CI、缺 `gradlew` | P0（交付） |
| 视频预览 | 本地 JavaFX 需补 linux 原生库；在线/HLS 预览不可用 | JavaFX `:win`；`FfplayManager` 非 Windows 硬返回 null | P1 |
| HLS TS→MP4 / DASH 合轨 | 降级（保留 TS / 纯 Java 合轨） | `locateFfmpeg()` 非 Windows 硬返回 null | P1 |
| 浏览器登录 | 不可用（JCEF + Cookie 导入同时失效） | CEF 原生库仅 Windows；DPAPI/Windows 路径 | P1 |
| P2P/BT/磁力 | 不可用 | Gopeed 仅 windows-amd64 | P1 |
| 托盘/通知 | 不可用 | AWT `SystemTray` 多数不可用；Toast 走 PowerShell | P1 |
| 桌面动作（在文件夹中显示/打开目录/重启） | 不可用 | `explorer.exe`/`cmd.exe` 硬编码 | P1 |
| 系统代理 | 忽略（直连） | 只读 Windows 注册表 | P1 |
| 下载时阻止休眠 | 静默无效 | `SetThreadExecutionState` | P1 |
| 自动更新 | 会引导下载 Windows 包 | 资产仅 `.exe`/`.zip` | P1 |
| 设置/引导状态迁移 | 丢失 | `java.util.prefs` 平台绑定 | P1（体验）/P2 |
| 窗口特效/自绘标题栏/暗色注入/选位器 | 无效果或不可用 | DWM/user32/WinForms | P2 |
| XDG 约定/数据目录布局 | 不符合 | `~/.yunx-desktop`、`~/.java/.userPrefs` | P2 |

### 12.3 P0 / P1 / P2 汇总

| 级别 | 条目 | 数量 |
| --- | --- | --- |
| **P0** | ① SQLite Linux 原生库；② 凭证密钥链（MachineGuid/DPAPI/NORMAL 默认档）；③ 构建平台化（jpackage 目标、compileDarkMode、JavaFX/CEF 分类器若按「构建能否完成」计）；④ 交付链（Linux 打包脚本/安装包/CI/`gradlew`） | 4 组 |
| **P1** | 视频预览（JavaFX 原生库 + ffplay 在线预览）；HLS/DASH ffmpeg 定位；浏览器登录（CEF 原生库、Cookie 导入）；P2P 引擎（Gopeed）；托盘/原生菜单；系统通知；桌面动作（explorer/cmd 系）；系统代理；阻止休眠；自动更新资产；JCEF linux 打包；Preferences 迁移 | 12 组 |
| **P2** | 窗口特效/标题栏/暗色注入；单实例聚焦；选位器；XDG 数据目录与 `~/.java/.userPrefs`；文件选择器原生感（Portal）；Windows 文案（DPAPI/`.exe`/`LOCALAPPDATA`）；日志/环境变量回退；`DownloadGrouping` 大小写语义；容器内 Gradle 内存参数 | 9 组 |

> **状态说明（审计完成时）**：上表按基线 `00a030f` 判定。提交 `f6d9b3d` 已对 P0①/P0③ 及 P0② 的 Linux 指纹部分给出改动（见 3.5），但本审计未复核；P0④ 仍需 RPM/DEB/元数据/更新链验收。
>
（附录 A 给出逐条文件:行 级登记，共 60+ 条，含每条验证方式。）

### 12.4 修复路线（映射 PROGRESS 的 Phase 2-8）与验证方法

| 阶段 | 内容 | 对应问题 | 验证方法 |
| --- | --- | --- | --- |
| Phase 1（进行中） | `Platform` 枚举接入 `Main.kt`、构建平台分支 | P0③、启动链 | `./gradlew :desktop:compileKotlin` 通过；Linux 下 `Platform.isWindows == false` |
| Phase 2 | `PlatformPaths`（XDG）、`MachineIdentity`、`CredentialProtection`、`KeepAwake`、`SystemProxy`（环境变量） | P0①、P0②、P1 代理/休眠、P1/P2 数据目录与设置迁移 | 新数据目录首次启动可建库；`credential.key` 能生成并能解开；重启后凭证仍可读；系统设代理环境变量后下载走代理 |
| Phase 3 | 下载核心：ffmpeg/ffplay 定位（PATH）、HLS 合轨、Gopeed linux 资产 | P1 ffmpeg 系、P1 P2P | 安装系统 `ffmpeg` 后 HLS 任务产出 MP4；PATH 有/无 ffplay 时预览引擎选择符合预期 |
| Phase 4 | JCEF linux 原生库 + 登录 + JavaFX linux 原生库 | P1 预览、P1 登录 | jpackage app-image 内能打开登录页并完成扫码/账密登录；本地 MP4 预览可播放、可 seek/倍速 |
| Phase 5 | 桌面集成：`xdg-open`/Portal 文件选择器/剪贴板/D-Bus 通知/托盘 SNI/主题/生命周期 | P1 托盘/通知/桌面动作、P2 文件选择器/特效 | Fedora + Niri 实机：通知中心出现通知；托盘图标在支持 SNI 的 bar 显示；`在文件夹中显示` 成功打开文件管理器 |
| Phase 6 | app-id/WM_CLASS/窗口标题与合成器规则 | P2 窗口相关 | Niri 窗口规则能按 app-id 匹配；任务栏/概览显示正确 |
| Phase 7 | `yunxctl` CLI / Noctalia 集成 | （新增能力） | CLI 能查询/暂停/恢复下载 |
| Phase 8 | jpackage app-image + tar.gz + Desktop Entry + AppStream + RPM + 更新 + CI | P0④、P1 更新 | `scripts/package-linux.sh` 产出可安装 RPM；在 Fedora 干净容器 `dnf install` 后启动成功；CI 绿 |
| Phase 9 | 测试/安全/最终报告 | 回归 | `./gradlew :desktop:test`；凭证/加密回归；日志脱敏复用 `LogRedactor` |

### 12.5 未验证项与风险说明（重要）

本审计按任务要求**只做静态源码审计**，以下内容未经构建/运行验证，落地时必须单独验证：

1. **构建可行性**：未执行 `gradlew`；构建脚本的 Linux 分支（工作树快照）尚未被审计验证，只依据其内容判断方向正确；`jpackage`/`jlink` 在容器内的行为（缺 `jdk.unsupported.desktop` 模块、`cacerts`、RPM 工具链）未验证。
2. **运行时原生库行为**：SQLite/JavaFX/CEF 的失败形式（`UnsatisfiedLinkError` vs 包装异常）来自依赖声明与代码路径推断，未实际触发；`JavaFxRuntime` 缺 try/catch 的后果需实机确认（可能表现为预览页异常弹窗而非整进程崩溃）。
3. **DB 打开点**：基线 `AppContext.init()` 不打开数据库；首次 DB 访问的具体调用点（首屏 ViewModel 或 `MainScreen`）未逐行定位，因此「首屏是否被 UI 兜底」未确认；但「数据层不可用」是确定的。
4. **Wayland/Niri 行为**：窗口绝对定位、全屏、AWT 剪贴板、`SystemTray`、托盘协议在 Wayland 下的实际表现未验证（容器内无 Wayland，需 Fedora + Niri 实机）。
5. **libsecret/`/etc/machine-id` 可用性**：容器内 `/etc/machine-id` 存在但容器克隆可能重复；libsecret 需要 D-Bus 会话，未验证。
6. **凭证跨平台迁移策略**是产品决策，本文件只给出技术约束（`mk:v1` 含 `os.name` 不可跨平台解包）与建议，最终须由 `DECISIONS.md` 采纳。

### 12.6 与其他文档的接口

- `docs/porting/DECISIONS.md`：本文件建议的 ADR 补充分为「凭证 Linux 策略（ADR-003 扩展）」「ffmpeg/ffplay 定位与供给（ADR-003 processLocator）」「Release 资产平台化（ADR-003 updater 扩展）」「XDG 数据目录策略」。
- `docs/porting/DEPENDENCIES`（由依赖负责人维护）：本文件第 2 章的版本表可直接交叉核对；linux CEF 原生库版本必须与 `jcefmaven 132.3.1` 的 CEF `132.0.6834.83` 对齐。
- `docs/porting/COMPATIBILITY.md`：支持矩阵以 `windows-x86_64`/`linux-x86_64` 为口径；本审计未发现需要引入第三平台的理由。
- `docs/porting/PROGRESS.md`：12.4 的阶段拆分可直接作为验收项清单。

### 12.7 Top-10 关键平台依赖（供任务汇报与优先级排序）

| 排名 | 位置（基线 `00a030f`，仓库相对路径） | 内容 | Linux 影响 | 级别 |
| --- | --- | --- | --- | --- |
| 1 | `desktop/build.gradle.kts:28-31` | `libs/sqlite-jdbc-3.47.1.0-win.jar`（仅 Windows 原生库） | 数据层不可用 | **P0** |
| 2 | `desktop/src/main/kotlin/com/yunx/app/data/security/DbKeyStore.kt:209-238` | `machineFingerprint`（`os.name`+`os.arch`+注册表 `MachineGuid`）、`wrapDpapi`/`unwrapDpapi` | 凭证不可用，且 Windows 密钥跨平台不可解 | **P0** |
| 3 | `desktop/build.gradle.kts:264`（另 `:205-228`、`:231-235`） | `TargetFormat.Exe`、`compileDarkMode`（MSVC/MinGW）、`java.library.path` 用 `;` | 无 Linux 产物、`gradle run` 失败 | **P0（交付）** |
| 4 | `desktop/build.gradle.kts:40-43` + `desktop/src/main/kotlin/com/yunx/app/ui/components/VideoPreviewOverlay.kt:629-645` | JavaFX `:win` 分类器 + `JavaFxRuntime.ensureInitialized` 无保护 | 预览页原生库缺失 | P1 |
| 5 | `desktop/src/main/kotlin/com/yunx/app/data/preview/FfplayManager.kt:157-179`（另 `:53`、`:73-77`） | `locate()`/`locateFfmpeg()` 非 Windows 直接 null、`ffplay.exe` 与 Windows zip 供给 | 在线预览、HLS/DASH 合轨降级 | P1 |
| 6 | `desktop/build.gradle.kts:62-74` + `desktop/src/main/kotlin/com/yunx/app/ui/jcef/JcefHolder.kt:108-133` | jcefmaven + `jcef-natives-windows-amd64`；初始化 runCatching | 内嵌浏览器登录不可用（不崩） | P1 |
| 7 | `desktop/src/main/kotlin/com/yunx/app/util/DesktopActions.kt:52-131` | `explorer.exe /select`、`explorer.exe <dir>`、`cmd.exe`+`ping` 重启 | 桌面动作不可用 | P1 |
| 8 | `desktop/src/main/kotlin/com/yunx/app/util/BrowserCookieImporter.kt:48-49`（另 `:144-161`） | `LOCALAPPDATA`/`APPDATA` + DPAPI + `Network\Cookies` | Cookie 导入恒空 | P1 |
| 9 | `desktop/src/main/kotlin/com/yunx/app/data/gopeed/GopeedEngine.kt:27/66/148-176` + `data/gopeed/GopeedKernelProvisioner.kt:101` | `gopeed.exe`、`gopeed-web-<ver>-windows-amd64.zip` | P2P/BT 不可用 | P1 |
| 10 | `desktop/src/main/kotlin/com/yunx/app/util/TrayManager.kt:37-59` + `Main.kt:278-304` + `util/WindowsToastNotifier.kt` | AWT `SystemTray`、Win32 菜单、PowerShell Toast | 托盘/通知不可用 | P1 |

> 注：排名不包含「仓库根脚本链」（`installer-package.ps1`、`portable-package.ps1`、`installer/YunX-Desktop.iss`、`launcher/Launcher.cs`、`.github/workflows/pr-portable.yml`），它整体构成 P0 交付阻塞，见 3.3 与 12.2，不重复计入 top-10。

---

## 附录 A：逐条登记表

**路径缩写**：`main/` = `desktop/src/main/kotlin/com/yunx/app/`；`build` = `desktop/build.gradle.kts`；`root/` = 仓库根目录。行号均指基线提交 `00a030f`。优先级：**P0** 阻断（产出/核心链路不可用）、**P1** 核心功能缺失、**P2** 体验/约定/可选。

### A.1 构建与依赖（B）

| ID | 位置 | 原始实现/函数 | Windows 依赖 | Linux 替代建议 | 阻塞面 | 优先级 | 验证方式 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| B01 | `build:28-31` | `implementation(files("libs/sqlite-jdbc-3.47.1.0-win.jar"))` | 裁剪包仅含 `org/sqlite/native/Windows/*` 的 `.dll` | 用 Maven 官方 `org.xerial:sqlite-jdbc:3.47.1.0`（ADR-004） | 核心功能（数据层） | **P0** | 新数据目录启动后建库/写入下载记录；`unzip -l` 校验不再依赖 `libs/*-win.jar` |
| B02 | `build:40-43` | JavaFX 4 模块 `17.0.13:win` | 仅 Windows 原生库 | 按平台 classifier：Windows `win` / Linux `linux`（ADR-005） | 核心功能（预览）+ 运行期异常 | P1 | 打开本地 MP4 预览页无 `UnsatisfiedLinkError`，可播放/seek |
| B03 | `build:70-74` | `jcef-natives-windows-amd64` | 仅 Windows CEF 原生库 | 变量化 artifact，Linux 用 `jcef-natives-linux-amd64`（同 CEF 132.0.6834.83） | 核心功能（登录） | P1 | app-image 启动后打开登录页，CEF 初始化成功日志 |
| B04 | `build:205-228` + `:231-235` | `compileDarkMode`（MSVC `vcvars64.bat` 优先，回退 `g++ -lkernel32 -luser32`）；所有 `JavaExec` `dependsOn(compileDarkMode)` | Windows SDK / kernel32 | 任务加 `enabled = isWindowsBuild`（工作树已做）；Linux 不做 DLL，暗色走 GTK/Adw | 构建（`gradle run`） | P1 | `./gradlew :desktop:run` 在 Linux 下不再尝试编译 `darkmode.cpp` |
| B05 | `build:230-235` | `java.library.path` 拼接 `${nativeOutDir};$jvmBin` | `;` 是 Windows 分隔符 | `File.pathSeparator`；Linux CEF 原生库随 app-image 放置 | 构建（run）/CEF | P2 | 打印 JVM 参数，路径可被 `JcefNativesInstaller` 正确扫描 |
| B06 | `build:263-274` | `targetFormats(TargetFormat.Exe)`；`windows { perUserInstall = true }` | Windows 打包格式 | `TargetFormat.Deb` 或 app-image + `scripts/package-linux.sh`（工作树已加 Deb 分支与 Linux 打包脚本目录） | 交付 | **P0** | `./gradlew :desktop:packageDistributionForCurrentOS` 在 Linux 成功产出（或明确走 app-image 脚本） |
| B07 | `build:130-137` | `processResources from(build/YunX-PositionPicker.exe)`（缺失静默跳过，源码注释 `:133`）；exe 由 `run.ps1`/`portable-package.ps1` 用 csc 生成 | csc + WinForms | Linux 不打包该资源；改用合成器命令或隐藏功能（见 I15） | 体验（选位器） | P2 | jar 内不再引用 `yunx/YunX-PositionPicker.exe`；点「自定义窗口位置」有明确提示 |
| B08 | `build:238-243`、`:246-258` | `printRuntimeClasspath` 用 `;` 拼接；`exportRuntimeLibs`/`exportJcefNatives` 输出 Windows 便携包结构 | 供 `.ps1` 使用 | Linux 打包脚本复用 Sync 任务，classpath 用 `:` | 交付 | P2 | `scripts/package-linux.sh` 能拿到完整运行时 jar 集合 |
| B09 | 仓库根（基线缺失 `gradlew`/`gradlew.bat`，仅有 `gradle/wrapper/`） | 依赖本机 Gradle 8.13 | 无（但 Windows 用户常预装） | 补 `gradlew`（工作树已补） | 构建入口 | P2 | `./gradlew tasks` 在干净 Fedora 容器成功 |
| B10 | `root/installer-package.ps1`、`root/portable-package.ps1`、`root/run.ps1`、`root/run.bat`、`root/installer/YunX-Desktop.iss`、`root/launcher/Launcher.cs` | Windows 构建/打包/安装/启动链；`portable-package.ps1:144-173` 只裁剪 Windows 原生库 | PowerShell/csc/Inno Setup | 新建 Linux 脚本链：app-image + tar.gz + Desktop Entry/AppStream + RPM；复用 jpackage | 交付 | **P0** | Fedora 干净容器内从源码到 `dnf install` 制品全链路通过 |
| B11 | `root/.github/workflows/pr-portable.yml` | `windows-latest` 便携包冒烟 | Windows runner | 增加 Linux job（Fedora 容器构建 + app-image 冒烟 + 测试） | CI 覆盖 | P1 | PR 上出现 Linux job 并绿 |
| B12 | `root/gradle.properties:1-10` | `-Xmx4g`、`kotlin.compiler.execution.strategy=in-process`、`kotlin.daemon.jvmargs=-Xmx3g` | 无（与平台无关） | 容器内内存受限时按需下调；保留 `-Dfile.encoding=UTF-8` | 构建稳定性 | P2 | 容器基线构建不 OOM（待验证） |

### A.2 启动链（S）

| ID | 位置 | 原始实现/函数 | Windows 依赖 | Linux 替代建议 | 阻塞面 | 优先级 | 验证方式 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| S01 | `main/Main.kt:39`、`main/Main.kt:73`、`main/Main.kt:137` | `osName` 局部变量 + `isMac`/Windows 分支 | 无（判断本身） | 收敛到 `com.yunx.app.platform.Platform`（ADR-002），禁止新增散落 `os.name` | 规范 | P2 | 全局 grep 仅 `platform/` 内出现 `os.name` |
| S02 | `main/Main.kt:42` | `AppContext.init()` 裸调用 | 无 | 保持 `init` 只做文件系统；平台能力探测一律惰性化 | 启动（设计约束） | P2（若破坏则 P0） | 断点/日志确认 `init` 不打开 DB、不探测 keyring/ffmpeg |
| S03 | `main/Main.kt:278-304` | 托盘块未门控，右键回调 `Win32PopupMenu.show` | AWT `SystemTray` + JNA `user32` | 托盘整体转移到 `TrayService` 接口；Linux 走 SNI（Phase 5）或 `Unsupported` | 启动（不崩）/功能 | P1 | Linux 启动无异常日志；托盘接口返回 `Unsupported` 时 UI 隐藏相关项 |
| S04 | `main/Main.kt:93-120` | 启动期系统代理读取（`SystemProxy.inspect()`） | 注册表 | Linux 读 `HTTP(S)_PROXY`/`NO_PROXY`，`SystemProxy` 接口返回 `Success/Unavailable` | 网络 | P1 | 设 `HTTPS_PROXY` 后应用日志显示代理生效；无环境变量时直连 |
| S05 | `main/util/SingleInstance.kt:62-71` | `focusExistingWindow()` 用 `User32.FindWindow/ShowWindow/SetForegroundWindow` | user32 | 文件锁保留；聚焦改 D-Bus/`gtk_window_present`/合成器命令，或返回 `Unsupported` | 体验 | P2 | 二次启动后已开窗口被聚焦（X11/Wayland 分别验证） |
| S06 | `main/Main.kt:264-270` | `JcefHolder.initInBackground()` + `HeadlessWebView.prewarm(douyin)` | CEF 原生库 | 惰性且失败可恢复；Linux 若 `WebViewHost` 为 `Unsupported` 则跳过 prewarm | 启动延迟/登录 | P1 | 无 CEF 时启动耗时无明显增加，日志仅一条不可用说明 |
| S07 | `main/Main.kt:144-157` | 关闭钩子（`AppDatabase.checkpointOnExit` 等） | 无 | 保持；注意 SQLite WAL checkpoint 在 Linux 同样有效 | 正面 | — | 正常退出后 `yunx.db-wal` 被合并 |
| S08 | `main/Main.kt:47-57` | 默认未捕获异常处理器 → `DiagnosticLog` | 无 | 保持；但「首次使用失败」不能只靠它，需要 UI 可感知错误（见 4.2） | 可观测性 | P2 | 人为制造 DB 失败，日志与 UI 均有说明 |

### A.3 数据目录与持久化（D）

| ID | 位置 | 原始实现/函数 | Windows 依赖 | Linux 替代建议 | 阻塞面 | 优先级 | 验证方式 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| D01 | `main/AppContext.kt:23-24` | 默认 `File(user.home, ".yunx-desktop")`，`YUNX_DESKTOP_DATA_DIR` 覆盖 | 无（约定问题） | `$XDG_DATA_HOME/yunx-desktop`，旧目录一次性迁移，保留 env 覆盖 | 体验/约定 | P2 | 新装后数据落 `~/.local/share/yunx-desktop`；旧 `~/.yunx-desktop` 自动迁移 |
| D02 | `main/AppContext.kt:55-56` | `cacheDir = <dataDir>/cache` | 无 | 缓存拆到 `$XDG_CACHE_HOME/yunx-desktop`（**db 与 credential.key 必须留在一起**） | 体验/磁盘布局 | P2 | 清理 `~/.cache/yunx-desktop` 不影响数据库与凭证 |
| D03 | `main/AppContext.kt:32-33`、`:42`、`:45` | `Preferences.userRoot()` 三个节点 | 注册表（Windows）→ Linux 落 `~/.java/.userPrefs` | 短期保留；长期自有 JSON（`$XDG_CONFIG_HOME`）；提供设置导出/导入 | 体验（迁移） | P1 | Windows 数据迁移场景：设置/引导状态可导入 |
| D04 | `main/data/network/GitHubTokenStore.kt` | GitHub Token 存 `Preferences`（明文） | 同 D03 | 迁入 `CredentialProtection`（Windows DPAPI / Linux libsecret 或 LOOSE 加密文件） | 安全 | P2 | 明文文件中不再出现 token |
| D05 | `main/AppContext.kt:75-78` | `mkdirs()` 未设权限 | 无 | POSIX 下 `dataDir` 700、`credential.key` 600 | 安全 | P2 | `stat -c %a` 校验 |
| D06 | `main/util/DiagnosticLog.kt:312`、`:375-376` | 导出日志时汇总 `LOCALAPPDATA` 旧崩溃转储；无则回退 `java.io.tmpdir` | `LOCALAPPDATA` | Linux 改为汇总 `<dataDir>/diagnostic_logs/<crash>` 即可；主日志本就在 `:403` | 体验（导出清单） | P2 | 导出日志含本机诊断日志，不再出现 `/tmp` 空项 |
| D07 | `main/AppContext.kt:202-203`（注释） | 注释写死 `YunX-Desktop.exe` 路径描述 | 注释 | 改为 app-image 通用描述 | 文档 | P2 | 注释与 Linux app-image 布局一致 |

### A.4 凭证与安全（C）

| ID | 位置 | 原始实现/函数 | Windows 依赖 | Linux 替代建议 | 阻塞面 | 优先级 | 验证方式 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| C01 | `main/data/security/DbKeyStore.kt:209-218` | `machineFingerprint` = `yunx-desktop` + `os.name` + `os.arch` + `MachineGuid` | 注册表 `MachineGuid` + 平台名 | `MachineIdentity` 接口：Linux 用 `/etc/machine-id`（+可选 DMI）；指纹算法版本化 | 核心功能（凭证） | **P0** | 新数据目录首次写入/读取凭证成功；删 key 后重建成功 |
| C02 | `main/data/security/DbKeyStore.kt:221-225`、`:228-238` | `machineGuid()` 读 `HKLM` `SOFTWARE\Microsoft\Cryptography`；`wrapDpapi`/`unwrapDpapi` `require(isWindows())` + `Crypt32Util` | JNA advapi32/crypt32 | Linux 不用 DPAPI：STRICT 标记 `Unsupported` 并 UI 提示；NORMAL 用 C01 的稳定 ID | 核心功能（凭证） | **P0** | 切到 STRICT 时 UI 明确「Linux 不支持」，不清空现有凭证 |
| C03 | `main/data/security/CredentialCipher.kt:48-60`、`:65` | `loadKeyWithRetry`：瞬时错误重试；非瞬时把 key 改名 `.unreadable` 并换新钥 | 无 | 平台/指纹不匹配必须是**可恢复错误**，禁止触发换钥；错误信息提示「请从 Windows 重新登录/导出」 | 数据安全（误删密钥） | P1 | 模拟 `MachineIdentity` 不可用，key 文件不被改名 |
| C04 | `main/data/security/DbKeyStore.kt:24-26`、`:38` | STRICTEST = DPAPI + SQLCipher，`isSupported=false` | DPAPI/SQLCipher | 保持不支持（与平台无关） | — | P2 | UI 灰显 |
| C05 | `main/data/security/DbKeyStore.kt:38-45` | 默认档 NORMAL（`fromId` 缺省 NORMAL） | DPAPI 语境 | Linux 首版可过渡 LOOSE（60x 权限 + 文档风险），或直接 C01 方案；二者都写 ADR | 核心功能（凭证） | **P0** | 首装默认档可正常登录并记住凭证 |
| C06 | `main/data/security/DbKeyStore.kt:209-218`（跨平台语义） | 密文前缀 `mk:v1:`/`dpapi:v1:`，指纹含 `os.name` | 语义绑定 Windows | 不可跨 OS 迁移：文档明示「Windows 数据目录拷到 Linux 需重新登录」；未来用 `lin:v1:` 或 payload 平台字段 | 体验/数据迁移 | P1 | 跨平台拷贝实验：给出明确错误而非静默换钥 |
| C07 | `main/util/BrowserCookieImporter.kt:48-49`、`:144-161`、`:54-56`、`:73`/`:103` | `LOCALAPPDATA`/`APPDATA` + DPAPI 解密 Chromium `v10` Cookie；`Network\Cookies` 反斜杠路径 | DPAPI + Windows 路径 | Linux：① Firefox `cookies.sqlite`（明文，先做）② Chromium 需 keyring（暂缓）；路径用 `Path.of` | 核心功能（登录替代） | P1 | 导入 Firefox 后自动登录成功 |
| C08 | `main/data/prefs/SettingsRepository.kt`、公告已读、`XunleiDeviceFingerprint.kt:40-57` | 设置/状态/设备指纹在 prefs | 同 D03 | 随 D03 迁移策略 | 体验 | P2 | 迁移后设置与指纹可用 |
| C09 | `main/util/WindowsToastNotifier.kt`（安全面） | Toast 通过 PowerShell 执行（AUMID 注册） | PowerShell | Linux D-Bus 通知，禁止在 Linux 复用 PowerShell 逻辑 | 安全/功能 | P1 | Linux 无 `ProcessBuilder("powershell")` 调用 |

### A.5 下载、解析与引擎（W）

| ID | 位置 | 原始实现/函数 | Windows 依赖 | Linux 替代建议 | 阻塞面 | 优先级 | 验证方式 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| W01 | `main/data/preview/FfplayManager.kt:171-179` | `locateFfmpeg()`：`if (!isWindows()) return null` | `ffmpeg.exe` | 去硬门控：先查私有目录，再 `PATH` 探测 `ffmpeg`；`ProcessLocator` 接口 | 下载核心（HLS/DASH） | P1 | PATH 放/移 ffmpeg，HLS 任务分别产出 MP4/TS |
| W02 | `main/data/preview/FfplayManager.kt:157-163` | `locate()`：非 Windows 返回 null（嵌入预览仅 Windows） | `ffplay.exe` + `SetParent` | Linux 可用 `ffplay` 独立窗口或改用 JavaFX（若原生库可用）；`PreviewEngine` 接口返回 `Unavailable` | 核心功能（在线预览） | P1 | 设置里 ffplay 项灰显或提示不可用 |
| W03 | `main/data/preview/FfplayManager.kt:53`、`:73`、`:77`、`:125-128` | `EXE_NAME="ffplay.exe"`；下载源 gyan.dev/codexffmpeg 的 Windows zip；固定 `bin/ffplay.exe`/`ffmpeg.exe` | Windows 二进制 zip | Linux：PATH/发行版包（Fedora `ffmpeg-free`）或官方 linux 静态构建；`EngineInstallPrompt` 文案按平台 | 引擎供给 | P1 | Linux 上点「安装引擎」不会下载 `.exe` |
| W04 | `main/data/download/FfmpegMuxer.kt:17`、`:34-35`、`:55-58` | `mux()` 取不到 ffmpeg 返回 false（HLS TS→MP4 依赖） | ffmpeg | 同 W01 | 下载核心 | P1 | HLS 任务最终文件为 MP4（或 UI 明示保留 TS） |
| W05 | `main/data/download/DownloadManager.kt:2606`、`:2625`、`:3303`、`:2764-2774` | HLS TS→MP4 需 ffmpeg；DASH ffmpeg 优先 + 纯 Java 兜底 | ffmpeg | 同 W01；保留纯 Java 兜底 | 下载核心 | P1 | DASH/HLS 各一例端到端下载 |
| W06 | `main/data/gopeed/GopeedEngine.kt:27`、`:66`、`:121`、`:148`/`:161-176`；`main/data/gopeed/GopeedKernelProvisioner.kt:24`、`:101` | `gopeed.exe` + `gopeed-web-<ver>-windows-amd64.zip`；zip 内按名找 `gopeed.exe` | Windows 二进制 + 资产名 | Linux-amd64 官方包（`gopeed-web-<ver>-linux-amd64.zip`）+ 资产名按平台拼；或禁用 P2P 并提示 | 核心功能（P2P） | P1 | P2P 任务可启动/或入口明确不可用 |
| W07 | `main/util/WindowsKeepAwake.kt:10`、`:15`、`:29-41`；`main/data/download/DownloadManager.kt:1036`/`:1044` | JNA `Kernel32.SetThreadExecutionState`，`runCatching` 吞异常，无 `isWindows` 门控 | kernel32 | `KeepAwake` 接口：Linux 用 `systemd-inhibit --what=idle` 子进程或 D-Bus Inhibit；`Unsupported` 时 UI 说明 | 下载体验 | P1 | 下载中 `systemd-inhibit --list` 出现进程 |
| W08 | `main/data/network/SystemProxy.kt:52-72` | 读注册表 `Internet Settings`（`ProxyEnable`/`ProxyServer`/`AutoConfigURL`/`ProxyOverride`） | 注册表 | Linux 读 `HTTP_PROXY`/`HTTPS_PROXY`/`ALL_PROXY`/`NO_PROXY`；可选 `gsettings` | 网络 | P1 | 设环境变量后请求走代理；`NO_PROXY` 生效 |
| W09 | `main/data/download/DownloadGrouping.kt:51-52` | 按平台切换文件名大小写比较 | 无（语义差异） | 明确 Linux 语义（大小写敏感），在 UI/文档说明或统一策略；不要散落判断 | 体验 | P2 | 同任务里 `A.mp4`/`a.mp4` 分组行为符合文档 |
| W10 | `main/ui/EngineInstallPrompt.kt:31-36`、`:70-71` | 文案 `ffmpeg.exe` + DASH 合轨提示 | Windows 文案 | 按平台文案；Linux 指向包管理器 | 体验 | P2 | Linux 文案无 `.exe` |

### A.6 浏览器登录与视频预览（F）

| ID | 位置 | 原始实现/函数 | Windows 依赖 | Linux 替代建议 | 阻塞面 | 优先级 | 验证方式 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| F01 | `build:70-74` + `main/ui/jcef/JcefHolder.kt:108-133` | CEF 原生库仅 Windows；初始化 runCatching 降级 | Windows CEF | `WebViewHost` 接口 + linux CEF 包；失败显示「浏览器不可用，用 Cookie 导入」 | 核心功能（登录） | P1 | app-image 内打开登录页且完成一次登录 |
| F02 | `main/ui/jcef/JcefNativesInstaller.kt:49-58`、`:92-97`、`:117-125`；`main/tools/JcefNativesPacker.kt`；`root/portable-package.ps1` | tar.gz 解包 + `java.library.path` 扫描（代码跨平台）；归档重打/语言包裁剪由 Windows 脚本调用 | Windows 打包脚本 | Linux 打包脚本用 linux 原生 jar 重打 tar.gz，安装到 app-image `lib/app` | 登录交付 | P1 | Linux app-image 内 CEF 初始化成功（无网络下载） |
| F03 | `build:40-43` + `main/ui/components/VideoPreviewOverlay.kt:64`/`:70-71`/`:242`/`:445` | JavaFX `JFXPanel`/`MediaPlayer`/`MediaView` | JavaFX `:win` | Linux 原生库（ADR-005）；或 Phase 3 起用 ffplay/自研渲染替代 | 核心功能（预览） | P1 | 本地 MP4 预览可播放、可拖动进度 |
| F04 | `main/ui/components/VideoPreviewOverlay.kt:629-645` | `JavaFxRuntime.ensureInitialized()` 直接 `JFXPanel()`，无 try/catch | JavaFX | 包 `runCatching`，失败转为「预览不可用」状态并提示，避免异常冒泡 | 稳定性 | P1 | 删除 JavaFX native 后打开预览不崩、提示明确 |
| F05 | `main/ui/components/VideoPreviewOverlay.kt:807-813` | 「自动」引擎选择依赖 `FfplayManager.locate()`；手动「FFplay」强制 | ffplay | `PreviewEngine` 接口：Linux 无 ffplay 时该选项灰显/不可选 | 体验 | P2 | 设置页选项状态正确 |
| F06 | `main/ui/components/FfplayPlayer.kt` | ffplay 下载引导（Windows 二进制语义） | ffplay.exe | 按平台引导；Linux 指向包管理器 | 体验 | P2 | 文案与链接按平台 |
| F07 | `main/data/network/video/HeadlessWebView.kt` + `Main.kt:264-270` | 预热 `https://www.douyin.com/` | CEF | CEF 不可用时跳过（已有 runCatching，确认无长阻塞） | 启动延迟 | P2 | 无 CEF 时启动 p95 无明显变化 |

### A.7 桌面集成（I）

| ID | 位置 | 原始实现/函数 | Windows 依赖 | Linux 替代建议 | 阻塞面 | 优先级 | 验证方式 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| I01 | `main/util/TrayManager.kt:37-59`、`:84-88`；`main/Main.kt:278-304` | AWT `SystemTray` + 空 `PopupMenu` | AWT 托盘协议（Windows 可靠） | `TrayService`：Linux SNI/AppIndicator（Phase 5）或 `Unsupported` | 功能 | P1 | Niri 支持的 bar 上出现图标与菜单 |
| I02 | `main/util/Win32PopupMenu.kt` | JNA `user32` + Win32 原生菜单（显示主窗口/退出） | user32 | Linux 用 GTK/AppIndicator 菜单 | 功能 | P1 | 右键菜单可用（SNI 方案） |
| I03 | `main/util/WindowsToastNotifier.kt` | PowerShell + 注册表注册 AUMID `YunX.Desktop` | PowerShell/注册表 | D-Bus `org.freedesktop.Notifications` | 功能 | P1 | 下载完成/出错出现系统通知 |
| I04 | `main/util/DesktopActions.kt:52-79` | `revealFile`：Windows `ShellExecute`/`explorer.exe /select`；**回退 `:75-78` 无条件 `ProcessBuilder("explorer.exe","/select,",path)`** | explorer.exe | `OpenExternal.revealFile`：Linux `xdg-open <dir>`（无选中）或 FileManager1 `ShowItems` | 功能 | P1 | 点「在文件夹中显示」打开文件管理器 |
| I05 | `main/util/DesktopActions.kt:81-89` | `openDirectory`：`:86` 无条件 `ProcessBuilder("explorer.exe", dir)` | explorer.exe | `xdg-open <dir>` | 功能 | P1 | 「打开下载目录」可用 |
| I06 | `main/util/DesktopActions.kt:114-131` | `restartApp`：`launcherExe()` + `cmd.exe /c ping ... start` | cmd.exe | Linux 用 app-image `bin/yunx-desktop` 延迟重启（`sh -c sleep; exec`） | 功能 | P1 | 设置页「重启应用」生效 |
| I07 | `main/util/DesktopActions.kt:133-147` | `shutdownComputer`：`:143` 非 Windows 早返回，之后 `shutdown /s` | shutdown.exe | Linux `systemctl poweroff`（默认不开放，需产品决定） | 功能 | P2 | 按钮隐藏或明确不可用 |
| I08 | `main/util/DarkMode.kt:32-54`、`:64-69`、`:77-81` | `System.loadLibrary("darkmode")` + 注册表主题 + JNA `Function` 调用 DLL | darkmode.dll/注册表 | GTK/Adw 主题跟随（Phase 5）或保持无操作 | 体验 | P2 | 系统切暗色后窗口跟随（若实现） |
| I09 | `main/util/WindowFx.kt:29-34`、`:50-90` | JNA `user32` `Get/SetWindowLongW`、`SetLayeredWindowAttributes` 做淡入淡出 | user32 | 无等效能力则保持回调直通（已有兜底） | 体验 | P2 | 启动无异常、无闪烁回归 |
| I10 | `main/util/WindowsTitleBar.kt:47-50`、`:54`、`:72`/`:100`/`:116-121`/`:151` | `dwmapi` + `DwmSetWindowAttribute` 暗色标题栏/高度 | dwmapi | Linux 用系统装饰（Niri），主题另做 | 体验 | P2 | 窗口装饰正常 |
| I11 | `main/util/PositionPicker.kt:35-47`、`:100-102`、`:119-120` | 解包 `YunX-PositionPicker.exe` 到临时目录执行（WinForms 遮罩选位） | csc/WinForms | Linux 用 `niri msg` 或下线「自定义位置」 | 体验 | P2 | 选项不可见/有明确说明 |
| I12 | `main/util/RenderApiChooser.kt:35`、`:55-73` | 注册表 GPU 名 + Windows 渲染 API 选择 | 注册表 | 不进入该路径（已门控）；Linux 由 Skiko 自选 | 体验 | P2 | Linux 渲染正常（X11/Wayland 各一次） |
| I13 | `main/util/DesktopActions.kt:165-300` | 文件/目录选择器（Windows 原生 + Swing/AWT 回退，`JFileChooser` 见 `:203`/`:206-221`；AWT `FileDialog` 见 `:237`/`:245` 附近） | Win32 对话框（仅 Windows 分支） | 已可用；Phase 5 接 `xdg-desktop-portal` FileChooser 获得原生体验 | 体验 | P2 | Wayland 下文件对话框可正常选择 |
| I14 | `main/util/DesktopActions.kt`（剪贴板辅助） | AWT `Toolkit.systemClipboard` | 无 | XWayland 下通常可用；若不行改 `wl-clipboard`/Portal | 体验 | P2（待验证） | Niri 下复制链接可粘贴到终端/浏览器 |

### A.8 原生代码、脚本与 CI（N）

| ID | 位置 | 原始实现/函数 | Windows 依赖 | Linux 替代建议 | 阻塞面 | 优先级 | 验证方式 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| N01 | `desktop/native/darkmode.cpp` + `build:205-228` | `DwmSetWindowAttribute` 注入 DLL | Windows SDK/DWM | Linux 不做；从构建链移除（`enabled=isWindowsBuild`） | 构建 | P2 | Linux 构建不触碰该源码 |
| N02 | `root/launcher/Launcher.cs` | 单实例转发/崩溃重启/splash | .NET + Win32 | Linux 由 jpackage 启动器替代；崩溃重启后续另做 | 交付/体验 | P1 | Linux app-image 启动即入口，无需 C# |
| N03 | `root/picker/PositionPicker.cs` | WinForms 全屏遮罩选位 | .NET + WinForms | 无替代或 `niri msg`；随 I11 下线 | 体验 | P2 | 功能入口隐藏 |
| N04 | `root/installer/YunX-Desktop.iss`（及 `ChineseSimplified.isl`） | Inno Setup 安装包 | Inno Setup | RPM spec / AppImage + `.desktop` + AppStream | 交付 | **P0** | Fedora `dnf install` 后可从应用网格启动 |
| N05 | `root/installer-package.ps1`、`root/portable-package.ps1`、`root/run.ps1`、`root/run.bat`、`root/jdk-setup.ps1` | Windows 构建/打包/安装/开发入口 | PowerShell/csc/JDK zip | Linux `scripts/*.sh` 重建（容器内 Fedora 包管理装 JDK17） | 交付 | **P0** | 容器内脚本全链路可重复执行 |
| N06 | `root/.github/workflows/pr-portable.yml` | `windows-latest` 冒烟 | Windows runner | 增加 Linux job（见 B11） | CI | P1 | CI 绿 |
| N07 | 全仓 JNA 面（18 个文件，A.7 各条） | 原生调用分散在 util/preview/security 各处 | JNA optional | 统一收敛到 `com.yunx.app.platform` 能力接口，业务层零 JNA 引用 | 架构/可维护 | P1（架构） | `grep -rl "com.sun.jna" main/` 只命中 `platform/`（或明确保留的 Windows 实现目录） |
| N08 | `root/browser-extension/` | Chrome 扩展（JS） | 无 | 直接复用（**正面**），仅需保证本地桥（`BrowserBridgeServer`）在 Linux 端口/回环可用 | 正面 | — | 扩展在 Linux Chrome 上导入链接成功 |

---

## 附录 B：可复现扫描命令

以下命令基于基线提交，均可在仓库根执行（`git show` 前缀可换成已解包的 `/tmp/yxb` 路径）：

| 目的 | 命令 |
| --- | --- |
| 提取基线树 | `git archive 00a030f -o /tmp/yxb.tar && mkdir -p /tmp/yxb && tar -xf /tmp/yxb.tar -C /tmp/yxb` |
| JNA 面 | `grep -rl "com.sun.jna" desktop/src/main/kotlin` |
| DPAPI | `grep -rn "Crypt32Util" desktop/src/main/kotlin` |
| 注册表 | `grep -rlE -e 'Advapi32Util' -e 'WinReg' desktop/src/main/kotlin` |
| `os.name` | `grep -rlE -e 'os\.name' -e 'os\.arch' desktop/src/main/kotlin` |
| 外部进程 | `grep -rl "ProcessBuilder" desktop/src/main/kotlin` |
| Windows 环境变量 | `grep -rnE -e 'LOCALAPPDATA' -e 'APPDATA' -e 'ProgramData' desktop/src/main/kotlin` |
| 自启动（严格） | `grep -rnE -e 'CurrentVersion\\Run' -e 'schtasks' -e 'Autostart' -e 'StartMenu' desktop/src/main/kotlin`（结果 0） |
| 打包/CI 链 | `ls installer launcher picker desktop/native .github/workflows && grep -rn "TargetFormat" desktop/build.gradle.kts` |
| 依赖版本 | `grep -nE -e 'implementation' -e 'libs/' -e 'jvmToolchain' -e 'targetFormats' -e 'modules' desktop/build.gradle.kts` |

---

## 附录 C：基线非 Kotlin 文件清单（审计覆盖范围）

| 文件 | 行数/内容要点 |
| --- | --- |
| `root/run.ps1`、`root/run.bat` | Windows 开发入口（csc 编译选位器 + gradle run） |
| `root/portable-package.ps1` | 便携包；`:144-173` jar 裁剪（sqlite 原生库/skiko），只适配 Windows |
| `root/installer-package.ps1` | Inno Setup 打包 |
| `root/jdk-setup.ps1` | Windows JDK 下载/校验 |
| `root/installer/YunX-Desktop.iss`（61 行） | `AppExe="YunX-Desktop.exe"`、`AppId={{7C1E5F9A-...}`、`PrivilegesRequired=lowest`、`DefaultDirName={autopf}`、`OutputBaseFilename=YunX-Desktop-setup-{#AppVersion}`、`ChineseSimplified.isl`、`AppUserModelID: "YunX.Desktop"` |
| `root/launcher/Launcher.cs` | Windows 启动器（单实例/重启/splash） |
| `root/picker/PositionPicker.cs` | WinForms 选位器 |
| `root/desktop/native/darkmode.cpp` | DWM 暗色 DLL 源码 |
| `root/.github/workflows/pr-portable.yml` | `windows-latest` 便携包冒烟 |
| `root/browser-extension/`（`manifest.json`、`background.js`、`content.js`、`popup.{html,js,css}`、`icons/`、`_locales/zh_CN/messages.json`、`README.md`） | Chrome 扩展，OS 无关，可复用 |

---

## 附录 D：审计边界与变更记录

| 项 | 说明 |
| --- | --- |
| 覆盖范围 | `desktop/src/main/kotlin` 全部 283 个 `.kt`（按类别扫描 + 关键 30+ 文件逐行精读）、`desktop/src/test` 21 个（仅确认测试依赖）、`desktop/build.gradle.kts`（282 行全文）、根构建文件、`installer/`、`launcher/`、`picker/`、`desktop/native/`、`.github/workflows/`、`browser-extension/`（结构确认） |
| 未覆盖 | 未构建、未运行、未在 podman/Fedora/Wayland 验证（见 12.5）；未审计 `docs/` 既有文档与 `browser-extension` 的 JS 细节；未审计 Android 上游仓库中未进入桌面的代码 |
| 行号口径 | 基线 `00a030f`；工作树并发修改导致的行号差异见 1.1 与 3.5 |
| 变更记录 | 2026-12-05 初版；同日补充 Phase 1 提交 `f6d9b3d` 状态（3.5/12.3）与附录 E，替换 HEAD 中 68 行初步草稿（source-audit） |

## 附录 E：与 HEAD 中 68 行初步 AUDIT 草稿的关系

- `f6d9b3d` 中曾有一份 68 行的初步审计（文件级 `win32api` 命中统计 + Phase 映射 + 「待补充：research/AUDIT.md 完成后合并本表」）。
- 本文件即该「逐文件清单」的最终交付：把文件级统计细化为**逐条 `文件:行` 证据 + Windows 依赖 + Linux 替代 + 阻塞面 + 优先级 + 验证方式**（附录 A，70+ 条），并补齐启动链、数据目录、凭证、核心功能、桌面集成、原生代码/脚本、平台抽象与结论章节。
- 初版草稿中的 Phase 号（如 5.6、3.3、2.4）对应 `PROGRESS.md`/`PLAN.md` 的阶段计划；本文件 §12.4 按其阶段目标重新表述，若编号不一致，以 `PROGRESS.md`/`PLAN.md` 为准。
- 初版草稿中的「已完成」标注来自 Phase 1 提交说明，本审计未逐项复核，见 3.5 与 12.3。

---
> 本文件为只读审计产物；任何修复动作应记录到 `docs/porting/PROGRESS.md` 与 `docs/porting/DECISIONS.md`，不要在本文件内追加实现细节。