# Linux 移植依赖可用性调研（2026-12-05）

> **范围**：只做依赖可用性调研。未修改源码、未运行构建、未提交 git；本文件是本轮唯一产出。
> **目标平台**：Linux x86_64（以 **Fedora 45** 为主发行版，**Ubuntu 22.04** 作为对照）。
> **项目基线**：`tidain/YunX-Desktop` v1.3.4（本地 HEAD `00a030f`，`version.txt=1.3.4`）。调研期间工作区已有其他 agent 的未提交改动，因此源码事实一律以 `git show HEAD:<file>`（v1.3.4 基线）为准，不用工作区副本。
> **验证时间**：2026-12-05 UTC。下面每个版本号都来自当天的实际网络请求（Maven Central 目录、Fedora/rpmfusion 仓库元数据、Ubuntu 归档索引、GitHub raw/API），失败项显式标注“未能验证”，没有凭记忆猜版本。
> **工具限制**：本会话 `web_search` 不可用（`DEEPSEEK_API_KEY` 未配置，工具直接报错），开放式检索改用 GitHub REST API（当天已恢复）+ 官方页面/仓库原始文件抓取。

---

## 0. 结论速览

| # | 依赖 | 结论 | 可直接使用的坐标 / 包名 | 风险 |
|---|------|------|--------------------------|------|
| 1 | JCEF 原生库 Linux | ✅ 存在，且与 Windows 锁定版本**完全同版本** | `me.friwi:jcef-natives-linux-amd64:jcef-1770317+cef-132.3.1+g144febe+chromium-132.0.6834.83` | 高：132 MB jar、解包 325 MB、系统库多、sandbox/Windows 打包逻辑 |
| 2 | JavaFX 17.0.13 Linux | ✅ 四个模块都有 `-linux` classifier | `org.openjfx:javafx-{base,graphics,media,swing}:17.0.13:linux` | 高：媒体链依赖系统 FFmpeg soname，Fedora 45 需 rpmfusion `compat-ffmpeg4` |
| 3 | sqlite-jdbc 3.47.1.0 | ✅ 单 jar 跨平台，内含 Linux 原生库 | `org.xerial:sqlite-jdbc:3.47.1.0` | 低（当前项目用的是裁剪过的 Windows-only jar，必须换坐标） |
| 4 | 社区 Linux 移植参考 | ✅ 存在三个可用参考（1 个真 Compose Linux 移植 + 1 个 Web/Docker 版 + 1 个 macOS 移植） | 见第 4 节 URL 清单 | 低（可直接抄移植清单） |
| 5 | Gopeed Linux 内核 | ✅ v2.0.0 有 `linux-amd64` 官方无界面包，二进制可执行、CLI 参数与项目用法一致 | `gopeed-web-v2.0.0-linux-amd64.zip` + 包内 `gopeed` | 中：项目代码写死 `windows`/`gopeed.exe`，解包后需 `chmod +x` |
| 6 | Fedora 45 ffmpeg/ffprobe/ffplay | ✅ `ffmpeg-free` 一个包内含三个二进制；rpmfusion 只在需要完整编解码器/兼容 FFmpeg4 时才需要 | `ffmpeg-free` 9.0.2-2.fc45（+ rpmfusion `compat-ffmpeg4` 给 JavaFX） | 中：Fedora 45 系统 FFmpeg 是 9.x（lavc 63），JavaFX avplugin 只认 56–59 |
| 7 | Fedora 45 桌面/打包依赖 | ✅ 全部有官方包（niri/noctalia/xwayland-satellite 也有） | `gtk3`、`libsecret`、`xdg-desktop-portal(-gtk)`、`niri`、`noctalia`、`xwayland-satellite`、`rpm-build`、`xorg-x11-server-Xvfb` 等 | 低 |
| 8 | Kotlin/Compose Desktop 1.7.3 + JDK 17 | ✅ Linux x64 构件齐全；⚠️ Fedora 45 **官方仓库没有 JDK 17/21**，只有 `java-25-openjdk` | `org.jetbrains.compose.desktop:desktop-jvm-linux-x64:1.7.3`（传递 `skiko-awt-runtime-linux-x64:0.8.18`） | 中：构建机需自备 JDK 17（Ubuntu 22.04 有 `openjdk-17-jdk`） |

---

## 1. JCEF（jcefmaven 132.3.1 + Windows 锁定的原生库）

### 1.1 现状（v1.3.4 基线，`git show HEAD:desktop/build.gradle.kts`）

- L63：`implementation("me.friwi:jcefmaven:132.3.1")`（带 jogl/gluegen exclude）
- L74：`implementation("me.friwi:jcef-natives-windows-amd64:jcef-1770317+cef-132.3.1+g144febe+chromium-132.0.6834.83")`
- 发布包不随带原生 jar，而是由 `JcefNativesPacker` 重打成 `app/jcef-natives.tar.gz`（裁剪语言包），运行时由 `JcefNativesInstaller` 解到 `<cache>/jcef-bundle`，再 `setSkipInstallation(true)` 让 jcefmaven 跳过安装。

### 1.2 验证结果（全部为 2026-12-05 实际请求）

**a) Linux 原生库存在，且版本串一模一样**

- 目录：<https://repo1.maven.org/maven2/me/friwi/jcef-natives-linux-amd64/>
- 抓取结果：存在版本目录 `jcef-1770317+cef-132.3.1+g144febe+chromium-132.0.6834.83/`；jar 大小 **132,083,546 B**（HTTP 200，Last-Modified 2025-02-21）。
- 同一 group 下同时存在 `jcef-natives-linux-arm64`、`jcef-natives-linux-arm`、`jcef-natives-linux-i386`（<https://repo1.maven.org/maven2/me/friwi/> 目录列表）。
- 因此 **不需要升版本**，只换 artifactId 即可：

```kotlin
// Linux x86_64 可直接使用的坐标（与 Windows 版同版本串，CEF API 完全对齐）
implementation("me.friwi:jcef-natives-linux-amd64:jcef-1770317+cef-132.3.1+g144febe+chromium-132.0.6834.83")
```

**b) jcefmaven 本身支持 Linux**

- `me.friwi:jcefmaven:132.3.1` jar 存在（30,941 B）：<https://repo1.maven.org/maven2/me/friwi/jcefmaven/132.3.1/>
- 源码（本机解包的 jcefmaven 源码）`EnumPlatform.java` L23–25：`LINUX_AMD64(OS_LINUX, ARCH_AMD64, EnumOS.LINUX)`、`LINUX_ARM64`、`LINUX_ARM`；平台标识注释为 “lower case string in the format of os-arch (e.g. linux-amd64)”（L114）；不匹配时抛 `UnsupportedPlatformException`。
- README（<https://github.com/jcefmaven/jcefmaven>，raw README 抓取 200）支持表：Linux amd64/arm64/arm；并说明“Natives will be downloaded and extracted on first run”“每个平台包约 100MB，建议一次构建只带一个平台包”。

**c) Linux 原生包内容与系统依赖（下载 jar、解包 + `readelf`）**

包内是单个 `.tar.gz`，关键成员：

| 成员 | 大小 | 权限 |
|---|---|---|
| `libcef.so` | 223,542,400 B | 0755 |
| `jcef_helper` | 1,065,808 B | 0755 |
| `chrome-sandbox` | 725,944 B | **0755（非 setuid）** |
| `libjcef.so` | 1,824,000 B | 0755 |

`readelf -d` 实测依赖（节选，全部为 `NEEDED`）：

- `libcef.so`：`libnss3.so`、`libnssutil3.so`、`libsmime3.so`、`libnspr4.so`、`libdbus-1.so.3`、`libatk-1.0.so.0`、`libatk-bridge-2.0.so.0`、`libcups.so.2`、`libgbm.so.1`、`libgio-2.0.so.0`、`libX11.so.6`、`libXcomposite.so.1`、`libXdamage.so.1`、`libXext.so.6`、`libXfixes.so.3`、`libXrandr.so.2`、`libxcb.so.1`、`libxkbcommon.so.0`、`libpango-1.0.so.0`、`libcairo.so.2`、`libudev.so.1`、`libasound.so.2`、`libatspi.so.0`、`libexpat.so.1`、`libgcc_s.so.1`、`libglib-2.0.so.0`、`libgobject-2.0.so.0`
- `libjcef.so`：`libcef.so` + X11 + `libjawt.so`（JVM 侧 AWT 桥）
- `libcef.so` 所需 GLIBC 符号最高 **GLIBC_2.25**（Fedora 45 `glibc 2.44-1`、Ubuntu 22.04 glibc 2.35 均满足）

**d) sandbox（Linux 专有坑）**

- `chrome-sandbox` 在 tar 包里是普通 0755，不是 setuid root；Java 侧 commons-compress 解包默认也不保留 Unix 权限（本项目 `JcefNativesInstaller` 没有 `setPosixFilePermissions`/`chmod` 调用）。
- Chromium 官方文档《Linux SUID Sandbox Development》（<https://chromium.googlesource.com/chromium/src/+/refs/heads/main/docs/linux/suid_sandbox_development.md?format=TEXT>，HTTP 200）原文：“IMPORTANT NOTE: The Linux SUID sandbox is almost but not completely removed… We need a SUID helper binary to turn on the sandbox on Linux.”
- CEF 官方文档 <https://chromiumembedded.github.io/cef/sandbox_setup.html>（HTTP 200）Linux 小节：“Linux — Different approaches are used based on system capabilities. See this document for details.”（指向 Chromium sandbox 文档）。
- 实际 Linux 移植项目 `Cherry1Jay/yunx-desktop-linux` 的 `JcefHolder.kt` **没有**加 `--no-sandbox`，其 PORT-LINUX.md 记录 JCEF 在 EndeavourOS 上可用（日志 `JCEF initialized`）——说明在允许非特权 user namespace 的发行版上走 namespace sandbox 即可；被限制 userns 的环境（如 Ubuntu 23.10+/24.04 的 AppArmor 限制）可能需要 `--no-sandbox`（有安全代价）或手动 setuid 安装，**这一点未在本机实测**（见附录 B）。

### 1.3 结论

- **等价 Linux x86_64 原生构件确定存在**，版本与 Windows 锁定版一致，Gradle 坐标见上。
- 迁移工作量不在“有没有构件”，而在：① 打包链路（`JcefNativesPacker`/`JcefNativesInstaller` 的路径与平台判断，目前按 Windows 安装布局找 `app/jcef-natives.tar.gz`）；② 首次运行解包 325 MB（移植项目实测）；③ sandbox 与系统库预检。
- 现有 `targetFormats(TargetFormat.Exe)`、`vcvars64.bat`（L185）、`exclude("jcef-natives-*.jar")`（L250）等 Windows 专属逻辑需要按平台分支。

---

## 2. JavaFX 17.0.13（`org.openjfx`）

### 2.1 现状

- `git show HEAD:desktop/build.gradle.kts` L40–43 四个依赖**全部写死 `:win` classifier**：
  - `org.openjfx:javafx-base:17.0.13:win`
  - `org.openjfx:javafx-graphics:17.0.13:win`
  - `org.openjfx:javafx-media:17.0.13:win`
  - `org.openjfx:javafx-swing:17.0.13:win`
- 用途：`VideoPreviewOverlay.kt` 用 `javafx.embed.swing.JFXPanel` + `MediaPlayer`/`MediaView` 做内嵌视频预览（优先 ffplay，JavaFX 兜底）。

### 2.2 验证结果

**a) `-linux` classifier 四个模块全部存在（Maven Central 目录，HTTP 200）**

- <https://repo1.maven.org/maven2/org/openjfx/javafx-base/17.0.13/> → `javafx-base-17.0.13-linux.jar`
- <https://repo1.maven.org/maven2/org/openjfx/javafx-graphics/17.0.13/> → `javafx-graphics-17.0.13-linux.jar`（4,791,161 B，已下载）
- <https://repo1.maven.org/maven2/org/openjfx/javafx-media/17.0.13/> → `javafx-media-17.0.13-linux.jar`（1,472,048 B，已下载）
- <https://repo1.maven.org/maven2/org/openjfx/javafx-swing/17.0.13/> → `javafx-swing-17.0.13-linux.jar`

**b) 原生库确实在 `-linux` jar 里（`unzip -l` 实测）**

- `javafx-graphics-17.0.13-linux.jar`：`libglassgtk3.so`、`libglassgtk2.so`、`libglass.so`、`libprism_es2.so`、`libprism_sw.so`、`libprism_common.so`、`libjavafx_font_pango.so`、`libjavafx_font_freetype.so`、`libjavafx_iio.so`、`libdecora_sse.so`，以及 `META-INF/substrate/config/jniconfig-x86_64-linux.json`
- `javafx-media-17.0.13-linux.jar`：`libjfxmedia.so`、`libgstreamer-lite.so`、`libfxplugins.so`、`libavplugin-ffmpeg-56.so`/`-57`/`-58`/`-59`、`libavplugin-54.so`/`-56`/`-57`
- OpenJFX 源码 `NativeLibLoader.java`（<https://raw.githubusercontent.com/openjdk/jfx/master/modules/javafx.graphics/src/main/java/com/sun/glass/utils/NativeLibLoader.java>，HTTP 200）L117–149：原生库“comes bundled as a resource it is extracted… then `System.load`”——即**运行期从 jar 解包并加载与当前平台匹配的 .so**；因此 classifier 必须是 `linux`，带 `:win` 在 Linux 上会在加载原生库时失败。

**c) 系统依赖（ELF `NEEDED` 实测）**

- `libglassgtk3.so`：`gtk-3.so.0`、`gdk-3.so.0`、`pangocairo-1.0.so.0`、`pango-1.0.so.0`、`atk-1.0.so.0`、`cairo.so.2`、`gdk_pixbuf-2.0.so.0`、`gio-2.0.so.0`、`libXtst.so.6`
- `libprism_es2.so`：`libX11.so.6`、`libXxf86vm.so.1`、`libGL.so.1`
- `libjavafx_font_pango.so`：`libpangoft2-1.0.so.0`、`libpango-1.0.so.0`、`libglib-2.0.so.0`、`libgobject-2.0.so.0`、`libfontconfig.so.1`、`libfreetype.so.6`
- 媒体链（JavaFX 17 自带 `libgstreamer-lite.so`，但解码插件走系统 FFmpeg）：
  - `libavplugin-ffmpeg-58.so` → `libavcodec.so.58`、`libavformat.so.58`
  - `libavplugin-ffmpeg-59.so` → `libavcodec.so.59`、`libavformat.so.59`
  - `libavplugin-ffmpeg-57.so` → `.57`；`libavplugin-ffmpeg-56.so` → `libavcodec-ffmpeg.so.56`（特殊的发行版命名）
- 结论：**JavaFX(media) 在 Linux 上要求宿主机存在 FFmpeg 4.x 运行时库**（56/57/58/59 之一，JavaFX 会按可用的加载）。这不是“可选依赖”。

**d) 发行版落点**

- **Fedora 45**：系统 FFmpeg 是 9.0.2（`libavcodec.so.63`），**不满足** JavaFX avplugin；但 rpmfusion free 45 的 `compat-ffmpeg4 4.4.8-3.fc45` 文件列表实测提供：
  `/usr/lib64/libavcodec.so.58`、`libavcodec.so.58.134.100`、`libavformat.so.58`、`libavformat.so.58.76.100`、`libavutil.so.56`、`libavfilter.so.7`、`libswscale.so.5`、`libswresample.so.3`
  → 装 `compat-ffmpeg4`（rpmfusion）即可让 `libavplugin-ffmpeg-58.so` 加载（rpmfusion 元数据：<https://download1.rpmfusion.org/free/fedora/releases/45/Everything/x86_64/os/repodata/repomd.xml>）。**不需要**替换系统 FFmpeg 9。
- **Ubuntu 22.04**：`ffmpeg 4.4.1-3ubuntu5`（`libavcodec58 4.4.1-3ubuntu5`，jammy 归档索引实测）原生提供 `.58`，无需额外装兼容包。

**e) 官方 Linux 运行时依赖清单：未能验证**

- <https://openjfx.io/openjfx-docs/>（HTTP 200）抓取后全文没有 Linux/GTK/GStreamer 运行时依赖段落；`javafx.media` 的 17 javadoc 包页也没有平台依赖说明。
- 因此本节系统库结论来自“jar 内 ELF 的 `NEEDED` + 移植项目 PKGBUILD 的 depends”（`gtk3 libxtst libxrender fontconfig freetype2 nss alsa-lib libxkbcommon libdrm mesa`，<https://raw.githubusercontent.com/Cherry1Jay/yunx-desktop-linux/main/packaging/PKGBUILD>）双重证据，而非官方文档。

### 2.3 结论

- `-linux` classifier 均可直接使用；必须把 `:win` 换成 `:linux`（或按 `os.name` 分支）。
- Fedora 45 上视频预览（JavaFX 媒体）的**硬前置**是 rpmfusion `compat-ffmpeg4`；Ubuntu 22.04 自带满足。
- JavaFX 媒体还有 GTK3/X11/Xtst/Xxf86vm/GL/pango/cairo/fontconfig/freetype 等运行库依赖。

---

## 3. sqlite-jdbc 3.47.1.0

### 3.1 现状

- 基线依赖的是**项目自带裁剪 jar**：`implementation(files("libs/sqlite-jdbc-3.47.1.0-win.jar"))`（2,489,284 B，只保留 `org/sqlite/native/Windows/*`）。
- 后果（已由社区移植实证）：Linux 上打开数据库直接 `UnsatisfiedLinkError: NativeDB._open_utf8`（jar 里没有 `native/Linux/x86_64/libsqlitejdbc.so`）。

### 3.2 验证结果

- Maven Central：<https://repo1.maven.org/maven2/org/xerial/sqlite-jdbc/3.47.1.0/> → `sqlite-jdbc-3.47.1.0.jar`（HTTP 200，14,259,880 B，已下载）。
- jar 内容：`org/sqlite/native/` 下同时包含 `Linux/x86_64/libsqlitejdbc.so`（1,068,672 B）、`Linux-Musl`、`Windows`（x86/x86_64/arm/arm64）、`Mac`、`FreeBSD`——**单个 jar 跨平台**，运行期按 OS 选择。
- Linux `.so` 的 `readelf`：`NEEDED` 仅 `libm.so.6`、`libpthread.so.0`、`libc.so.6`；GLIBC 符号最高 2.3 → Fedora 45（2.44）、Ubuntu 22.04（2.35）均可加载。
- 社区 Linux 移植的修法（可直接照抄）：<https://github.com/Cherry1Jay/yunx-desktop-linux/blob/main/desktop/build.gradle.kts> L45–52 —— `if (hostIsLinux) implementation("org.xerial:sqlite-jdbc:3.47.1.0") else implementation(files("libs/sqlite-jdbc-3.47.1.0-win.jar"))`。

### 3.3 结论

- `org.xerial:sqlite-jdbc:3.47.1.0` 官方 jar 存在且跨平台，Linux 原生库齐全，**直接用 Maven 坐标替换裁剪 jar**即可；无需改 `java.sql.Driver` 加载方式，但 jlink 仍需显式 `modules(...)` 声明（基线 L264 附近注释已有说明）。

---

## 4. 社区 Linux 移植 / 可借鉴项目

### 4.1 `mu-zi-lee/YunX-Docker`（Docker/Web 版，**非桌面 Linux 移植**）

- 地址：<https://github.com/mu-zi-lee/YunX-Docker>（license：GNU AGPL v3，GitHub API 实测 2026-12-05）。
- 定位：同项目体系的 **网页版**——新增 `server/` 模块，浏览器访问 `:8080`；不是桌面 GUI 移植。
- 已验证的 Linux 相关代码/脚本（raw 抓取 200）：
  - `server/build.gradle.kts`：`org.xerial:sqlite-jdbc:3.47.1.0`、okhttp 4.12.0、coroutines 1.9.0、jna 5.14.0、`org.json:json:20240303`，mainClass `com.yunx.server.MainKt`
  - `Dockerfile`：构建 `gradle:8.14.3-jdk21`；运行 `eclipse-temurin:21-jre-jammy`（**Ubuntu 22.04**），非 root uid 1000，`YUNX_DESKTOP_DATA_DIR=/data`、`HEALTHCHECK /health`
  - CI：matrix `ubuntu-24.04` amd64 + `ubuntu-24.04-arm` arm64，`node server/scripts/container-smoke.mjs` 冒烟
  - `docs/PORTING.md`：明确写出 Gopeed 官方包选择已改为 Windows/macOS/Linux × amd64/arm64/386 显式映射；安装用临时文件后原子替换；Unix 内核设置执行权限
  - `docs/MACOS.md` + `docs/MACOS-VALIDATION.md`：`macos/` 模块的 Compose Desktop **macOS arm64 真实移植**记录（JDK 21、Gradle 8.14.3、`createDistributable`/`packageDmg`、剔除 JCEF/Gopeed/JNA）
  - Docker Hub `muzileee/yunx-server`：`latest`/`0.2.0` 标签，linux/amd64 123,139,460 B、linux/arm64 120,181,013 B（最后推送 2026-10-07）；说明本项目的 Java 依赖栈在 Linux JVM 上确实能跑
- 局限：网页版没有 Gopeed 内核/JCEF/托盘/扫码登录/剪贴板/文件夹下载等桌面能力（见其 `docs/WEB-FEATURES.md`、`docs/UPSTREAM-DIFF.md`），**不能替代桌面移植**，但可借鉴构建/打包与 Gopeed 平台映射。

### 4.2 `Cherry1Jay/yunx-desktop-linux`（**真·Compose Desktop Linux 移植，最有价值参考**）

- 地址：<https://github.com/Cherry1Jay/yunx-desktop-linux>；AGPL-3.0；GitHub API：创建 2026-10-18、最后推送 2026-11-14、10 stars；仓库 455 个文件，`PORT-BASE` 记录其叠加的上游基线 `00a030f`（即上游 v1.3.3 时期）。
- 定位：`tidain/YunX-Desktop` v1.3.3 的 Linux 移植，**只加 Linux 平台代码，业务逻辑不动**；文档明确“约 10 个 util 文件 + 1 处下载内核平台判断”是与 Windows 绑定的全部。
- 已验证的关键文件（raw 抓取 200）：
  - `PORT-LINUX.md`：12 个文件的完整改动清单（构建层/平台集成层/Gopeed/未移植项/坑）
  - `docs/BUILD-LINUX.md`：JDK 17 + Gradle Wrapper 8.13，`./gradlew :desktop:createDistributable`，磁盘 ≥3 GB，产物体积 app-image 331 MB/包 258 MB
  - `desktop/build.gradle.kts`：`jcefNativesPlatform()` 按 `os.name/os.arch` 选 `linux-amd64`/`linux-arm64`（L15–20）、`targetFormats` 按宿主选 Exe/Deb/Dmg（L303–309）、`File.pathSeparator`（L273）、sqlite 平台分支（L45–52）
  - `packaging/PKGBUILD`：Arch 包依赖 `gtk3 libxtst libxrender fontconfig freetype2 nss alsa-lib libxkbcommon libdrm mesa`（这正是 Linux 桌面运行库清单）
  - `desktop/src/main/kotlin/com/yunx/app/data/gopeed/GopeedPlatform.kt`：Gopeed 平台坐标（源自 YunX-Docker），`executableName` Windows=`gopeed.exe`/类 Unix=`gopeed`，`archiveName = gopeed-web-<ver>-<system>-<arch>.zip`
  - Releases `v1.3.3-linux.1`（GitHub releases 资产页实测）：
    `yunx-desktop-1.3.3-1-x86_64.pkg.tar.zst`（228 MB）+ `yunx-desktop-1.3.3-linux-x86_64.tar.gz`（便携包）
- 已实证的 Linux 行为：JCEF 可用（首次解包约 325 MB 到 `~/.yunx-desktop/cache/jcef-bundle`）；sqlite 必须换 Maven 包；Gopeed 必须用 `linux-amd64` 包 + 包内 `gopeed` + `setExecutable(true)`（zip 不带执行位）；托盘用 AWT `PopupMenu`；通知用 `notify-send`（`-p/--print-id` + `-r/--replace-id` 原地刷新）；防休眠 `systemd-inhibit`；定位文件 `org.freedesktop.FileManager1`；暗色 `gsettings`；代理环境变量/gsettings；数据库密钥 `/etc/machine-id`；jpackage 用 `TargetFormat.Deb`。
- 未移植（可作为本项目的取舍参考）：浏览器 Cookie 一键导入（DPAPI）、数据库“较为严格”加密档（DPAPI）、仅 x86_64、Wayland 走 XWayland、GNOME 托盘需 AppIndicator 扩展。

### 4.3 其它社区项目

- `QYss777/YunX-macOS`（<https://github.com/QYss777/YunX-macOS>，AGPL-3.0，21 stars，最后推送 2026-10-20）：Compose Desktop 的 **macOS** 移植，同样只加平台层，是“非 Windows 平台仍用 Compose”的第二个实证。
- `CrassusX/YunX-CrossPlatform`（<https://github.com/CrassusX/YunX-CrossPlatform>，最后推送 2026-11-19）：macOS 用 Swift/SwiftUI **重写**，Linux 版是 Python CLI + 网页面板（<https://github.com/CrassusX/YunX-CrossPlatform/blob/main/linux/README.md>），**不是 Kotlin/Compose Linux 移植**；其价值是下载引擎设计（分片/续传/限流）参考，不是平台移植参考。
- 其它 fork（`SeanWang114514/YunX-Desktop`、`1060404996/YunX-iOS`、`WUCEYWE/YunX-Desktop`、`nlxxtw/YunX-Desktop` 等）均非 Linux 桌面移植。
- GitHub REST 搜索（2026-12-05）：`q=YunX-Desktop` total_count=18、`q=yunx linux` total_count=6；在上述结果中**没有第二个 Compose Desktop Linux 移植**，`Cherry1Jay/yunx-desktop-linux` 是目前唯一可参考的 Linux 桌面移植实现。

### 4.4 可借鉴点清单（带 URL）

1. Gopeed 平台坐标与 Unix 执行位：<https://github.com/Cherry1Jay/yunx-desktop-linux/blob/main/desktop/src/main/kotlin/com/yunx/app/data/gopeed/GopeedPlatform.kt>、<https://github.com/mu-zi-lee/YunX-Docker/blob/main/docs/PORTING.md>
2. 构建层平台分支（jcef 原生库、原生命令、jpackage target）：<https://github.com/Cherry1Jay/yunx-desktop-linux/blob/main/desktop/build.gradle.kts>
3. Linux 平台能力替换清单（托盘/通知/防休眠/文件管理器/暗色/代理/数据库密钥）：<https://github.com/Cherry1Jay/yunx-desktop-linux/blob/main/PORT-LINUX.md>
4. Linux 构建/打包流程（JDK17 + createDistributable + pacman）：<https://github.com/Cherry1Jay/yunx-desktop-linux/blob/main/docs/BUILD-LINUX.md>、<https://github.com/Cherry1Jay/yunx-desktop-linux/blob/main/packaging/PKGBUILD>
5. Ubuntu 22.04 JVM 运行时基线（证明 Java 依赖栈可跑）：<https://github.com/mu-zi-lee/YunX-Docker/blob/main/Dockerfile>
6. Compose Desktop 非 Windows 移植先例（macOS）：<https://github.com/mu-zi-lee/YunX-Docker/blob/main/docs/MACOS.md>、<https://github.com/QYss777/YunX-macOS>

---

## 5. Gopeed 下载内核（项目代码 + 官方 Release）

### 5.1 项目现状（v1.3.4 基线）

- `GopeedKernelProvisioner.kt`：`RELEASES_LATEST_URL = https://api.github.com/repos/GopeedLab/gopeed/releases/latest`；`ASSET_PREFIX = "gopeed-web-"`；资产名匹配**写死 `windows`**（`gopeed-web-<ver>-windows-<arch>.zip`）；`archSuffix()` 把 `x86_64`→`amd64`；32 个 Range 连接；sha256 来自 GitHub API 的 `digest`。
- `GopeedEngine.kt`：`DIR_NAME="gopeed"`、`EXE_NAME="gopeed.exe"`、`BIN_DIR_NAME="bin"`、`READY_TIMEOUT_MS=20_000`、`STOP_TIMEOUT_MS=3_000`；启动参数 `-A`（Bind Address）、`-P`（Bind Port）、`-d`（Storage dir）；随机空闲端口；Windows 用 `CREATE_NO_WINDOW`；`installFromArchive` 解包后期望文件名 `gopeed.exe`。

### 5.2 验证结果

- 官方最新 Release：**v2.0.0**；资产页（<https://github.com/GopeedLab/gopeed/releases/tag/v2.0.0>，expanded_assets 实测）含：
  - `gopeed-web-v2.0.0-linux-amd64.zip`（55,987,818 B；sha256 `53fab803…3371d`，与本次实际下载文件 sha256 **一致**——即官方资产，未被 CDN 篡改）
  - `gopeed-web-v2.0.0-linux-arm64.zip`、`-linux-386.zip`、`-windows-amd64.zip`、`-macos-amd64.zip` 等
- 包内结构：`gopeed-web-v2.0.0-linux-amd64/gopeed`，大小 116,998,304 B，tar 成员模式 0755；`file` 判为静态链接（`not a dynamic executable`）。
- CLI 实测（运行该 Linux 二进制 `--help`）：
  - `-A string` Bind Address（默认 `0.0.0.0`）、`-P int` Bind Port（默认 `9999`）、`-d string` Storage directory、`-T string` API token、`-u`/`-p` web 认证用户名/密码、`-c` 配置文件路径；另有长参数 `-address/-port/-storage-dir/-api-token/-config/-temp-dir/-mcp-enable` 等。
  - 与项目当前 `-A/-P/-d` 用法完全兼容。
- 项目侧需要改的点（依赖层面，不改业务）：
  1. `windows` 平台 token → `linux`（或引入 `GopeedPlatform` 映射）；
  2. 包内可执行名 `gopeed.exe` → `gopeed`；
  3. zip 解包后必须 `setExecutable(true)`/`chmod 0755`（Java 解压不保留执行位，否则 `ProcessBuilder` 报 `EACCES`）；
  4. 安装路径/文件名规则不变（`gopeed-web-<ver>-<os>-<arch>.zip`），sha256 校验逻辑可保留；
  5. `GopeedEngine` 的 Windows 专属进程创建标志（`CREATE_NO_WINDOW`）需按平台分支——Linux 无该常量（禁止窗口相关代码）。
- 补充：社区 Linux 移植用的是 v1.9.3 的同名规则；本项目走 `releases/latest` 会拿到 v2.0.0，**资产命名规则未变**，因此坐标层面没有版本风险，仍需实测新内核 CLI/API 兼容性（本次未跑内核与项目联调）。

### 5.3 结论

- Linux 官方无界面包存在、可执行、参数匹配；可直接下载使用。
- 唯一“代码级必改”是平台 token/可执行名/执行位三处，属于 `GopeedPlatform` 一小类即可解决（社区已有现成实现）。

---

## 6. Fedora 45 的 ffmpeg / ffprobe / ffplay（含 Ubuntu 22.04 对照）

### 6.1 验证结果（Fedora 45 release 仓库元数据 + 官方 spec）

- 仓库：<https://dl.fedoraproject.org/pub/fedora/linux/releases/45/Everything/x86_64/os/repodata/repomd.xml> → `primary.xml.zst`（下载后用 `zstd -d` 解析，197,220,468 B）。
- `ffmpeg-free 9.0.2-2.fc45`：
  - 官方 spec（<https://src.fedoraproject.org/rpms/ffmpeg>，`ffmpeg.spec`）`%files` 小节实测包含 `%{_bindir}/ffmpeg`、`%{_bindir}/ffplay`、`%{_bindir}/ffprobe`、`%{_mandir}/man1/ff*.1*`、`%{_datadir}/ffmpeg/ffprobe.xsd`
  - **结论：`ffmpeg-free` 已包含 ffplay，不需要单独装 ffplay 包，也不需要 rpmfusion 就能用 `ffplay`**
  - requires（元数据）：`libavcodec.so.63`、`libavformat.so.63`、`libavutil.so.61`、`libSDL2-2.0.so.0`（ffplay 用 SDL2）、`libplacebo.so.360` 等；License `GPL-3.0-or-later`
  - 库子包：`libavcodec-free/libavformat-free/libavutil-free/libavfilter-free/libswscale-free/libswresample-free 9.0.2-2.fc45`
- rpmfusion free 45（<https://download1.rpmfusion.org/free/fedora/releases/45/Everything/x86_64/os/repodata/repomd.xml>，HTTP 200）：
  - `ffmpeg 9.0.2-3.fc45`、`libavcodec-freeworld 9.0.2-3.fc45`、`gstreamer1-plugins-ugly 1.28.7-1`、`gstreamer1-plugins-bad-freeworld 1.28.7-1`、`compat-ffmpeg4 4.4.8-3.fc45`、`vlc-plugins-freeworld`
  - **何时需要 rpmfusion**：Fedora 的 `ffmpeg.spec` 默认 `%bcond freeworld_lavc 0`（实测 spec 第 13 行），即 free 构建不含 freeworld 编解码器；需要完整 H.264/H.265 等编码或 JavaFX 所需的 FFmpeg 4.x soname 时才装 rpmfusion。**只为 ffplay/ffprobe 的话不需要 rpmfusion。**
- Ubuntu 22.04（jammy 归档索引 `http://archive.ubuntu.com/ubuntu/dists/jammy/universe/binary-amd64/Packages.gz`，实测）：
  - `ffmpeg 4.4.1-3ubuntu5`、`libavcodec58 4.4.1-3ubuntu5`、`libavformat58 4.4.1-3ubuntu5`、`libavutil56 4.4.1-3ubuntu5`
  - 实际下载 `ffmpeg_4.4.1-3ubuntu5_amd64.deb`（1,695,726 B）并 `dpkg-deb -c`：内含 `/usr/bin/ffmpeg`、`/usr/bin/ffplay`、`/usr/bin/ffprobe` → **Ubuntu 的 ffplay 在 ffmpeg 包里，也没有“ffmpeg-free”命名**
- 对本项目的影响：
  - 项目 `FfplayManager` 是 Windows-only（解包 `ffplay.exe`/`.dll`、`SetParent` 嵌入窗口、找不到 `ffplay.exe` 抛 `IOException`）。Linux 上要么改为“系统 `ffplay` + 独立窗口/不嵌入”，要么在 Linux 默认走 JavaFX 预览。
  - JavaFX 媒体在 **Fedora 45** 必须装 rpmfusion `compat-ffmpeg4`（第 2 节）；Ubuntu 22.04 用系统 `ffmpeg 4.4` 即可。

### 6.2 结论

| 发行版 | ffmpeg 包名 | ffplay 是否含 | 版本 | 为 JavaFX 媒体额外需要的包 |
|---|---|---|---|---|
| Fedora 45 | `ffmpeg-free` | ✅（spec `%files` 实证） | 9.0.2-2.fc45 | rpmfusion `compat-ffmpeg4`（提供 `libavcodec.so.58`/`libavformat.so.58`） |
| Ubuntu 22.04 | `ffmpeg` | ✅（deb 内容实证） | 4.4.1-3ubuntu5 | 无（系统自带 `.58`） |

---

## 7. Fedora 45 桌面/打包依赖包名

来源：Fedora 45 release 仓库 `primary.xml.zst`（NVR 实测）+ `packages.fedoraproject.org` 页面（URL 均 HTTP 200）+ Fedora 45 updates 页面版本差异核对。**注意**：release 仓库是初始快照，`packages.fedoraproject.org` 显示的是含 updates 的当前版本，两者版本号可能不同（下面都列出）。

| 用途 | Fedora 45 包名（release 仓库 NVR） | 页面/更新版本 | Ubuntu 22.04 对照（jammy 索引） |
|---|---|---|---|
| GTK3（JCEF/JavaFX 用） | `gtk3 3.24.52-6.fc45` | 同 | `libgtk-3-0 3.24.33-1ubuntu1` |
| Mesa 软件渲染（llvmpipe） | `mesa-dri-drivers 26.2.3-1.fc45` | 更新到 26.2.8-1.fc45 | `libgl1-mesa-dri 22.0.1-1ubuntu2` |
| Mesa GL/Vulkan/GBM | `mesa-libGL`/`mesa-vulkan-drivers`/`mesa-libgbm 26.2.3-1.fc45` | 同 | `libgl1`/`libgbm1 22.0.1-1ubuntu2` |
| libsecret（Cookie 导入/密钥） | `libsecret 0.21.8.2-2.fc45` | 同 | `libsecret-1-0 0.20.5-2` |
| 桌面门户 | `xdg-desktop-portal 1.22.1-2.fc45`、`xdg-desktop-portal-gtk 1.15.3-6.fc45` | 同 | `xdg-desktop-portal 1.14.3-0ubuntu2`、`-gtk 1.14.0-1build1` |
| Wayland 下跑 X11 应用 | `xwayland-satellite 0.8.2-1.fc45` | 更新 0.8.3 | ❌ jammy 无（需第三方仓库） |
| niri 合成器 | `niri 26.04-2.fc45` | 更新 -3 | ❌ jammy 无 |
| noctalia 桌面壳 | `noctalia 5.2.1-1.fc45` | 更新 5.6.0 | ❌ jammy 无 |
| rpm 打包 | `rpm-build 6.1.0-1.fc45`（提供 `rpmbuild`）、`rpmdevtools 9.6-15.fc45` | 同 | `rpm 4.17.0+dfsg1-4build1`（deb 内容实证含 `/usr/bin/rpmbuild`；无独立 rpm-build 包） |
| 无头 X 测试 | `xorg-x11-server-Xvfb 21.1.24-2.fc45` | 更新 21.1.26 | `xvfb 2:21.1.3-2ubuntu2` |
| 其它 JCEF/JavaFX 运行库 | `nss 3.131.0-1`、`nspr 4.39.0-9`、`alsa-lib 1.2.16.1-2`、`cups-libs 2.4.19-4`、`dbus-libs 1.16.2-6`、`systemd-libs 262-3`、`libdrm 2.4.134-2`、`glib2 2.90.0-1`、`libX11 1.8.13-3`、`libXcomposite 0.4.6-8`、`libXdamage 1.1.6-8`、`libXfixes 6.0.1-8`、`libXrandr 1.5.4-8`、`libXext 1.3.6-6`、`libXtst 1.2.5-5`、`libXxf86vm 1.1.6-5`、`libxkbcommon 1.13.1-4`、`pango 1.58.2-1`、`cairo 1.18.6-1`、`atk/at-spi2-atk 2.62.0.1-1`、`gdk-pixbuf2 2.44.8-3`、`expat 2.8.3-1`、`glibc 2.44-1` | — | 对应 `libnss3 2:3.68.2-0ubuntu1`、`libnspr4`、`libasound2 1.2.6.1-1ubuntu1`、`libcups2 2.4.1op1-1ubuntu4`、`libdbus-1-3 1.12.20-2ubuntu4`、`libdrm2 2.4.110-1ubuntu1`、`libXtst6 2:1.2.3-1build4`、`libxkbcommon0 1.4.0-1`、`libpango-1.0-0 1.50.6+ds-2`、`libcairo2 1.16.0-5ubuntu2`、`libatk-bridge2.0-0 2.38.0-3`、`libexpat1 2.4.7-1`、`libfreetype6 2.11.1+dfsg-1build1`、`fontconfig 2.13.1-4.2ubuntu5` 等 |

说明：

- **llvmpipe**：Fedora 把 Mesa DRI 驱动拆在 `mesa-dri-drivers`（包描述 “Mesa-based DRI drivers”），软件渲染后端随该包提供；具体 `swrast_dri.so` 的文件级清单**未能验证**（Fedora src 站被 Anubis 反爬拦截，见附录 B）。
- `noctalia` 是第三方桌面壳，Fedora 45 有官方包（`noctalia 5.2.1-1.fc45`），Ubuntu 22.04 没有。
- `xwayland-satellite`/`niri` 在 Fedora 45 有官方包，Ubuntu 22.04 没有；如果目标桌面是 niri + noctalia，那 Fedora 45 是更省事的宿主。

---

## 8. Kotlin / Compose Desktop 1.7.3 + JDK 17 的 Linux x86_64 要求

### 8.1 验证结果

- **Compose Desktop 1.7.3 Linux x64 构件存在**：
  - `org.jetbrains.compose.desktop:desktop-jvm-linux-x64:1.7.3`：<https://repo1.maven.org/maven2/org/jetbrains/compose/desktop/desktop-jvm-linux-x64/1.7.3/>（目录 HTTP 200；POM 实测存在）
  - 该 POM 依赖 `skiko-awt-runtime-linux-x64:0.8.18`（实测 POM XML：`<artifactId>skiko-awt-runtime-linux-x64</artifactId><version>0.8.18</version>`）
  - skiko jar 已下载：12,591,393 B，内含 `libskiko-linux-x64.so`（30,338,920 B）
- **Skiko 官方支持平台**（<https://github.com/JetBrains/skiko> README 抓取 200）：`Kotlin/JVM on Linux(x86_64 and arm64)` 明确在列；原生包命名 `skiko-awt-runtime-$target`。
- **skiko 原生库 ELF 依赖**（`readelf -d libskiko-linux-x64.so` 实测）：
  `libGL.so.1`、`libX11.so.6`、`libfontconfig.so.1`、`libm.so.6`、`libc.so.6`、`ld-linux-x86-64.so.2`；所需 GLIBC 符号最高 **2.17**（Fedora 45 glibc 2.44、Ubuntu 22.04 glibc 2.35 均满足）。→ 运行侧需要 Mesa `libGL`/软件渲染 + X11 + fontconfig。
- **Compose 官方平台声明**：<https://github.com/JetBrains/compose-multiplatform> README（抓取 200）：“Desktop (Windows, MacOS, and Linux)”；`Desktop` 小节 “platforms – macOS, Windows, and Linux”。
- **JDK 17 要求**：Compose CHANGELOG（<https://raw.githubusercontent.com/JetBrains/compose-multiplatform/master/CHANGELOG.md>，抓取 200）1.7.3 条目（`# 1.7.3 (December 2024)`）；其中明确 “`lifecycle-runtime` … requires Java 17 or above now”（1.6.10 起）。另 JDK 17 的 `jpackage` 官方手册（<https://docs.oracle.com/en/java/javase/17/docs/specs/man/jpackage.html>，HTTP 200）实测有 `deb`/`rpm` 与 “Linux platform options (available only when running on Linux)：Name for Linux package”。
- **JDK 17 在目标发行版上的可用性（构建机关键）**：
  - Ubuntu 22.04：`openjdk-17-jdk 17.0.2+8-1`、`openjdk-17-jdk-headless`、`openjdk-17-jre`（jammy 索引实测）
  - **Fedora 45：release 仓库只有 `java-25-openjdk`（NVR 实测）**；`java-17-openjdk`/`java-21-openjdk` 的 packages 页面只列出旧发行版（Fedora 41 / Fedora 43），即 **Fedora 45 官方仓库不再提供 JDK 17/21**
  - 因此若构建机是 Fedora 45，需要外部 JDK 17（Adoptium Temurin 17 等）或换发行版；社区移植是在 Arch（`jdk17-openjdk`）上构建的。
- **构建工具链**：项目基线 Gradle Wrapper **8.13**（`gradle/wrapper/gradle-wrapper.properties` `distributionUrl=…gradle-8.13-bin.zip`）；社区移植用同一 Wrapper + `:desktop:createDistributable` 成功。
- **jpackage / jlink 注意**（来自社区移植记录，PORT-LINUX.md）：
  - `targetFormats(TargetFormat.Exe)` 在 Linux 上跑会报 “target format Exe is not supported on linux”，需按平台选 `Deb`/`Rpm`/`Dmg`；
  - `modules()` 必须保留上游新增的 `jdk.httpserver`、`jdk.unsupported.desktop`，**漏掉会导致视频预览整体失败**（移植作者实测）。
- **Wayland/X11**：Compose Desktop 1.7.3 走 AWT/X11；在 GNOME Wayland 下通过 XWayland 运行（社区移植 README 明确记录，并给出 HiDPI 退化参数 `GDK_SCALE` / `-Dsun.java2d.uiScale=1`）。

### 8.2 结论

- Compose 1.7.3 的 Linux x64 依赖链（`desktop-jvm-linux-x64` → `skiko-awt-runtime-linux-x64:0.8.18`）完整存在；运行库要求为 glibc ≥ 2.17 + X11 + `libGL`（Mesa llvmpipe 足够）+ fontconfig。
- **JDK 17 本身没问题，但 Fedora 45 仓库不再提供 JDK 17/21**，构建机必须自备（Ubuntu 22.04 可直接 `openjdk-17-jdk`）。
- jpackage 在 Linux 只支持 Deb/Rpm（+ AppImage 需外部插件），当前 `TargetFormat.Exe` 必须改；`modules()` 需保留 `jdk.httpserver`、`jdk.unsupported.desktop`。

---

## 9. 风险最高的 3 个依赖

### 风险 1（最高）：JavaFX 媒体 / FFmpeg soname（视频预览）

- Linux `-linux` 构件存在，但**媒体链硬依赖系统 FFmpeg 4.x `libavcodec/libavformat`（56–59）**；Fedora 45 系统 FFmpeg 是 9.x（`.63`），必须额外装 rpmfusion `compat-ffmpeg4`，否则 `MediaPlayer` 初始化失败（预览回退 ffplay，而 ffplay 侧又是 Windows-only 实现）。
- 影响面：`VideoPreviewOverlay` 的 JavaFX 兜底 + `SettingsRepository.PREVIEW_JAVA_FX` 默认路径；JFXPanel 在 XWayland 下的稳定性和 HiDPI 也需要实测（社区移植没有覆盖 JavaFX 媒体，因为其 v1.3.3 时代预览主要走 ffplay）。
- 缓解：① `:win`→`:linux` classifier；② Fedora 45 打包声明 `compat-ffmpeg4` 依赖（或首次运行检测 `libavcodec.so.58` 并提示装 rpmfusion）；③ 或 Linux 默认改用系统 `ffplay`（需要重写 `FfplayManager` 的 Linux 分支）。

### 风险 2：JCEF 原生库与系统库/sandbox/打包链路

- 构件存在且版本精确匹配（最幸运的一点），但：132 MB jar、首次解包 325 MB；`libcef.so` 依赖约 30 个系统库（nss/nspr/atk/atspi/gbm/cups/dbus/X11 全家/xcb/xkbcommon/pango/cairo/udev/asound/expat/gio）；`chrome-sandbox` 非 setuid，在限制非特权 userns 的发行版上需要 `--no-sandbox` 或手动 setuid；Windows 专属的 `JcefNativesPacker`/`JcefNativesInstaller` 路径与 tar 解包逻辑需要按平台调整；`JcefHolder` 中 Windows 进程清理逻辑未在本报告覆盖。
- 缓解：用 `jcefNativesPlatform()` 换 artifactId；tar 包内容与 Windows 版结构一致（同为 `jcef-natives.tar.gz`），打包链路只需保证 Linux 的原生 jar 被重打；sandbox 做启动检测与降级；用社区移植的 JCEF 实测结论作为回归基线。

### 风险 3：Windows 硬编码的“可执行/打包”侧

- 具体清单：裁剪版 Windows-only sqlite jar（会直接崩溃，必须换坐标）；Gopeed `windows` token + `gopeed.exe` + 缺执行位；ffplay 的 `.exe/.dll` 解包与 `SetParent` 嵌入；jpackage `TargetFormat.Exe`；`vcvars64.bat`/`compileDarkMode`（MSVC/darkmode.dll）；JNA Win32 平台集成（托盘/通知/防休眠/文件定位/暗色/代理/机器码绑定）。社区移植的结论是：业务无关，约 10 个 util 文件 + 1 处下载内核平台判断，按平台分派即可。
- 缓解：以 `PORT-LINUX.md` 的 12 文件清单为改造 checklist（构建层 1 个 + 平台集成 10+ 个 + GopeedPlatform 新增 1 个），并保留 Windows 分支不变。

---

## 10. 建议的依赖/构建改造方案（调研结论，未实施）

> 按优先级；均为“依赖与构建层”，不涉及业务逻辑重构。

1. **`desktop/build.gradle.kts`**
   - JCEF：`jcefNativesPlatform()`（`os.name`/`os.arch` → `linux-amd64`/`linux-arm64`/`linux-arm`），artifactId 用 `me.friwi:jcef-natives-<平台>`；版本串保持 `jcef-1770317+cef-132.3.1+g144febe+chromium-132.0.6834.83`（必须一致）。
   - JavaFX：`org.openjfx:javafx-{base,graphics,media,swing}:17.0.13:linux`，或按宿主平台选 classifier（与 `compose.desktop.currentOs` 一致）；Linux 特有依赖见第 2 节。
   - SQLite：Linux 分支用 `org.xerial:sqlite-jdbc:3.47.1.0`，Windows 分支保留裁剪 jar。
   - 打包：`targetFormats` 按宿主选 `Deb`/`Rpm`（Linux）；`linux { packageName = "yunx-desktop"; … }`；保留 `modules("jdk.httpserver","jdk.unsupported.desktop", …)`；`compileDarkMode` 在非 Windows 注册为空任务；`java.library.path` 拼接改用 `File.pathSeparator`；排除 JCEF 原生 jar 并重打 tar.gz 的逻辑保持不变（确保取到 Linux 原生 jar）；Linux 视觉上用 `Deb` 或 `Rpm`（Fedora 45 打包用 `rpm-build`）。
2. **Gopeed**：新增 `GopeedPlatform`（system/architecture/executableName/archiveName，源自 YunX-Docker 已验证实现），`GopeedEngine` 用平台可执行名与 Unix 执行位；保持 `-A/-P/-d`、sha256、原子替换逻辑。
3. **ffplay**：Linux 分支优先“系统 `/usr/bin/ffplay`（`ffmpeg-free` 已含，见第 6 节）”+ 独立窗口（不 `SetParent`）或 Linux 默认 JavaFX；`FfplayManager` 按平台分支，避免再解 `.exe/.dll`。
4. **JCEF 运行前置**：首启检测 `libnss3`/`libgbm`/`libxkbcommon` 等（或文档化 rpm/deb 依赖）；`chrome-sandbox` 权限与 `--no-sandbox` 降级策略；JCEF 原生包首次解包进度（325 MB）提示。
5. **打包/依赖声明**
   - Fedora 45 运行依赖（rpm Requires）：`gtk3 nss nspr atk at-spi2-atk libgbm cups-libs dbus-libs alsa-lib libxkbcommon libX11 libXcomposite libXdamage libXfixes libXrandr libXext libXtst libXxf86vm pango cairo gdk-pixbuf2 expat libdrm libudev glib2 fontconfig freetype mesa-libGL`；视频预览再加 rpmfusion `compat-ffmpeg4`（或自带 FFmpeg 4.4 私有库，但体积/许可要评估）。
   - Ubuntu 22.04：对应 `libgtk-3-0 libnss3 libatk-bridge2.0-0 libgbm1 libcups2 libasound2 libxkbcommon0 libxcomposite1 libxdamage1 libxfixes3 libxrandr2 libxtst6 libxxf86vm1 libpango-1.0-0 libcairo2 libgdk-pixbuf-2.0-0 libexpat1 libdrm2 libudev1`（无需 compat-ffmpeg4，系统 ffmpeg 4.4 已满足）。
   - 构建机：JDK 17（Ubuntu `openjdk-17-jdk`；Fedora 45 需外部 Temurin 17 或换发行版），Gradle Wrapper 8.13，`rpm-build`（或 Ubuntu `rpm` 包）用于 Rpm，`fakeroot` 仅 Arch 打包需要。
6. **回归基线**：把社区移植 `PORT-LINUX.md` 的 12 文件清单 + 本报告第 7 节包名作为验收 checklist；优先在 Fedora 45（niri/noctalia + XWayland）与 Ubuntu 22.04 各跑一次启动/登录/JCEF/下载/预览冒烟。

---

## 附录 A：本次验证使用的方法（可复现）

- **Maven Central**：`curl -sS https://repo1.maven.org/maven2/.../` 目录列表；`curl -o jar` 下载后用 `unzip -l` 看原生资源、`unzip -o` 取出 `.so` 后 `readelf -d` / `objdump -T` 看 `NEEDED` 与 `GLIBC_` 符号版本。
- **Fedora 45 / rpmfusion**：下载 `repodata/repomd.xml` → 取 `primary.xml.zst`（Fedora，`/usr/bin/zstd -d`）或 `*.xml.gz`（rpmfusion，`zcat`）→ 按 XML 命名空间解析 NVR/requires/files；Fedora spec 从 `src.fedoraproject.org` 取；包页面用 `packages.fedoraproject.org/.../fedora-45.html`。
- **Ubuntu 22.04**：`http://archive.ubuntu.com/ubuntu/dists/jammy/{main,universe}/binary-amd64/Packages.gz` 解析版本；必要时 `dpkg-deb -c` 看二进制文件。
- **GitHub**：`raw.githubusercontent.com` 取源码/文档；`api.github.com` 做仓库搜索（当天恢复）；Release 资产用 `github.com/<repo>/releases/expanded_assets/<tag>` HTML 解析（绕开 API 限流）；对 Gopeed 资产下载后 `sha256sum` 与 assets 页公布值核对。
- **真实执行**：Gopeed Linux 二进制 `--help`；`file` 判断静态链接；`readelf -d` 对 `libcef.so`/`libjcef.so`/`jcef_helper`/`libskiko-linux-x64.so`/JavaFX natives 逐个检查依赖。
- 说明：本会话审批被禁用、任务也要求不构建，因此**没有安装任何系统包、没有编译、没有运行应用**；可用性结论停在“构件/包存在 + 动态依赖可判定”的层面。

## 附录 B：未能验证项与原因

1. **`web_search` 不可用**：`tools.web_search` 直接报错 `DeepSeek Search API uses the DeepSeek API key … no key configured for "DEEPSEEK_API_KEY"`；开放式社区检索改用 GitHub REST API（`total_count` 已记录）+ 仓库 HTML，结论中保留“未发现第二个 Linux Compose 移植”的限定。
2. **packages.ubuntu.com 直连不稳定**：多次 `curl` 返回连接失败/超时（`code=000`）；改用 archive.ubuntu.com 的 jammy `Packages.gz` 索引（来源更权威），未使用该页面。
3. **JetBrains/Kotlin 官方 Compose Desktop 支持文档 404**：`https://www.jetbrains.com/help/kotlin-multiplatform-dev/compose-desktop.html`、`https://kotlinlang.org/docs/multiplatform/compose-desktop.html` 均 404；改用 compose-multiplatform GitHub README/CHANGELOG + Maven Central 坐标。
4. **OpenJFX 官方 Linux 运行时依赖清单未找到**：`https://openjfx.io/openjfx-docs/` 与 `javafx.media` 17 javadoc 包页都没有 Linux/GTK/GStreamer/FFmpeg 依赖段落（页面抓取 200 但内容无该信息）；本报告的系统库结论来自 jar 内 ELF `NEEDED` + 社区移植 PKGBUILD。
5. **Fedora `mesa.spec` 文件级清单被反爬**：`src.fedoraproject.org` 返回 Anubis 人机校验页（“Making sure you're not a bot”），所以 `mesa-dri-drivers` 内的 `swrast_dri.so` 等未逐条抓取；llvmpipe 包名结论基于 Fedora 包描述（“Mesa-based DRI drivers”）与 Mesa 打包惯例，标记为“文件级未验证”。
6. **CEF 官方 old wiki 页 404**：`bitbucket.org/chromiumembedded/cef/wiki/UsingCEFOnLinux` 与 wiki Home 均 404（wiki 迁移）；改抓 `https://chromiumembedded.github.io/cef/sandbox_setup.html`（200）与 Chromium `docs/linux/suid_sandbox_development.md`（200）。
7. **jcefmaven Release 的“已测试平台”矩阵未逐项抓取**：README 指向 releases 页的表格；本报告只确认 README 声明 Linux amd64/arm64/arm、`EnumPlatform` 源码、以及社区 Linux 移植的实际使用记录，未把“官方对该版本逐一测过 linux-amd64”写成事实。
8. **`chrome-sandbox` 在目标机上的实际行为未实测**：本会话不运行应用；结论基于 Chromium 官方文档 + 社区移植“未加 `--no-sandbox` 也能用”的观察，实际需在 Fedora 45（允许 userns）与 Ubuntu 24.04（AppArmor 限制 userns）分别验证。
9. **Gopeed v2.0.0 与项目联调未验证**：只验证了资产存在、sha256、二进制可执行、CLI 参数；项目 `GopeedEngine` 对 v2.0.0 的 REST/API 行为未联调（需在允许运行构建/应用的阶段做）。
10. **运行期行为（通知/托盘/门户/暗色/代理）**：本报告只验证了包存在与版本；GNOME/Wayland 下的实际表现（社区移植已有部分实测）需后续运行验证。

---

*本文件只记录依赖可用性调研结论；未修改源码、未运行构建、未提交 git。*