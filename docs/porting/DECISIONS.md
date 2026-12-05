# 关键决策记录 DECISIONS

> 只记录影响架构/兼容性/发布的可逆性较低的决定。每条含背景、决定、理由、风险、状态。

## ADR-001 技术栈保持 Kotlin/JVM + Compose Multiplatform
- 背景：上游为 Compose Desktop 应用，约 93.5k 行 Kotlin。
- 决定：不重写、不迁移到 Rust/GTK/Qt/Electron；通过平台抽象层解决 Windows 专属依赖。
- 理由：plan §2.1 明确要求；最大化复用业务逻辑；降低回归风险。
- 风险：Compose Desktop/Skiko 在 Wayland 下依赖 XWayland；原生 Wayland 支持受上游框架限制。
- 状态：已采纳。

## ADR-002 统一平台识别
- 决定：新增 `com.yunx.app.platform.Platform`（`OperatingSystem` / `Architecture` / `NativePlatform` 枚举），在编译期常量与运行期检测两侧提供 `windows-x86_64` / `linux-x86_64` / `unsupported-platform` 判定；禁止新增散落的 `os.name` 判断。
- 理由：plan §1.1 明确要求；避免重复判断与遗漏。
- 状态：已采纳（Phase 1 实施）。

## ADR-003 平台适配层边界
- 决定：在 `com.yunx.app.platform` 下定义能力接口（通知、托盘/原生菜单、文件选择器、外部打开、单实例、凭证保护、保持唤醒、窗口特效、主题、代理、更新器等），按平台提供实现；业务层只依赖接口。Windows 现有实现保留（就地包装 Win32/JNA 代码，不删除），Linux 新增实现；未移植能力由实现返回 `Unsupported` 并在 UI 明确禁用/提示，禁止伪造成功。
- 风险：改造面广（约 30 个 Windows 相关文件），需分阶段、保持 Windows 构建可用。
- 状态：已采纳（Phase 1–5 分步实施）。

## ADR-004 SQLite JDBC 依赖
- 背景：上游使用裁剪后的 `libs/sqlite-jdbc-3.47.1.0-win.jar`（仅含 Windows 原生库，13.6MB→裁剪）。
- 决定：Linux 构建使用官方跨平台 `org.xerial:sqlite-jdbc:3.47.1.0`；Windows 构建保留现有裁剪 jar（Gradle 按平台条件选择，版本号完全一致）。后续可选：为 Linux 裁剪 linux 原生库以减小发布体积。
- 理由：官方 jar 单包跨平台、可靠；不改 Windows 行为与体积。
- 状态：已采纳（Phase 1 实施）。

## ADR-005 JavaFX classifier 条件化
- 决定：`org.openjfx:*:17.0.13` 的 classifier 按平台选择：Windows=`win`，Linux=`linux`；版本不变。
- 风险：Linux 下 JavaFX 依赖 GTK3/X11 系统库，缺库时媒体功能降级并提示（不崩溃）。
- 状态：已采纳（Phase 1/4 实施）。

## ADR-006 JCEF Linux 原生库
- 决定：JCEF 版本保持 `jcefmaven 132.3.1` / CEF `132.0.6834.83`，Linux 使用官方 `me.friwi:jcef-natives-linux-amd64` 同版本原生包；`JcefNativesInstaller`/`JcefNativesPacker` 增加 Linux 分支（产物名、解包路径、权限）。
- 回退：若同名 Linux 原生包不存在，选择最小兼容升级路径并记录（见 research/DEPENDENCIES.md 结论）。
- 状态：待依赖验证结论确认后实施。

## ADR-007 托盘策略
- 决定：优先使用 Java AWT `SystemTray`（XWayland 下 Niri 由 Noctalia 提供 SNI host 时可见）；检测不到托盘宿主时，关闭"最小化到托盘"，退出即退出，并在设置页显示原因。不在首版自研 SNI/DBusMenu JNI 层。
- 状态：已采纳（Phase 5 实施）。

## ADR-008 凭证保护
- 决定：Linux 优先 Secret Service（org.freedesktop.secrets，D-Bus）保存主密钥；不可用时回退到 `$XDG_DATA_HOME/yunx` 下 0600 权限文件 + AES-GCM（密钥由本机随机盐 + 用户级数据派生），绝不使用明文。DPAPI 密文与 Linux 密文分属不同格式，需一次性迁移/重新登录逻辑。
- 状态：已采纳（Phase 2 实施，细节见源码审计）。

## ADR-009 单实例
- 决定：Linux 用 `$XDG_RUNTIME_DIR/yunx-desktop.lock` 文件锁（`FileChannel.tryLock`）+ `$XDG_RUNTIME_DIR/yunx-desktop.sock` 本地 socket 唤醒已有实例；不使用 named mutex/注册表。
- 状态：已采纳（Phase 2 实施）。

## ADR-010 构建/验证环境
- 决定：快速迭代在宿主 Ubuntu（JDK17 已有、网络可用）完成；**官方构建、打包、Fedora 依赖验证在 podman Fedora 45 容器内完成**（用户授权）；图形验证用容器内 Xvfb（必要时 xwayland-satellite/winit 辅助），真实 Niri 会话标记未验证。
- 风险：Ubuntu 与 Fedora 的库版本差异可能掩盖问题 → 每个阶段至少在 Fedora 容器内跑一次编译+测试。
- 状态：已采纳。

## ADR-011 打包方式
- 决定：优先 `jpackage` 生成 Linux app-image（含捆绑 JRE），tar.gz 直接打包该 app-image；RPM 用 `rpmbuild` + 手写 spec 将 app-image 安装到 `/usr/lib64/yunx-desktop`，提供 `/usr/bin/yunx-desktop` 启动脚本、`.desktop`、图标、AppStream metainfo，遵循 Fedora 打包惯例。
- 理由：控制 Desktop Entry/安装路径/卸载行为；避免 jpackage RPM 的参数限制。
- 状态：已采纳（Phase 8 实施）。

## ADR-012 FFmpeg 使用系统包
- 决定：Linux 不内嵌 ffmpeg 二进制，检测系统 `ffmpeg/ffprobe/ffplay`（Fedora: ffmpeg-free 或 rpmfusion ffmpeg）；缺失时禁用相关预览/合并功能并明确提示，保证核心下载不受影响。
- 状态：已采纳（Phase 3 实施）。
## ADR-013 官方构建环境 = Fedora 45 容器
- 背景：宿主为 Ubuntu 22.04（rootless podman 3.4.4），目标发行版为 Fedora 45；宿主没有任何 Fedora 仓库、图形会话或 niri/noctalia。
- 决定：用 `containers/Containerfile.yunx-dev-f45` 构建 `yunx-dev-f45:latest` 镜像（Fedora 45 + Temurin JDK 17 + 图形/Xvfb/dbus/rpm 打包工具 + ffmpeg-free），所有"官方"编译、单元测试、图形启动验证、jpackage/rpmbuild 均在该容器内执行；宿主只用于快速迭代编译（JDK 17）。
- 挂载约定：`-v <repo>:/workdir:Z`、`GRADLE_USER_HOME=/workdir/.gradle-home`（复用宿主已下载依赖，避免每次重下 JCEF 132MB 原生包）、`HOME=/home/yunx`、`--userns=keep-id`（容器 uid 1001 映射回宿主普通用户，仓库产物仍归用户所有）。
- 理由：与目标发行版 ABI 一致；避免污染宿主；用户明确授权使用 podman 获取 Fedora 环境。
- 风险：容器内无真实 Wayland 合成器，图形验证只能在 Xvfb 下进行；真实 Niri 会话中的行为标记"未验证"。
- 状态：已采纳（Phase 1.2 实施，脚本 `scripts/lib/common.sh` / `scripts/build-image.sh` / `scripts/build-linux.sh` / `scripts/test-linux.sh` / `scripts/run-linux-xvfb.sh`）。

## ADR-014 构建镜像需放宽 seccomp（podman 3.4.4 旧配置与 Fedora 45 用户空间不匹配）
- 现象：`podman build` 在 `tar -xzf` 解包 JDK 时对目录恢复权限失败，报 `tar: Cannot change mode to rwxr-xr-x: Operation not permitted`；容器内 `chmod -R` 也同样在子目录上失败，而单文件 `chmod` 正常。
- 定位：宿主 podman 3.4.4 的默认 seccomp profile（2021 年生成，`/usr/share/containers/seccomp.json`）为 `SCMP_ACT_ERRNO` 默认拒绝，未列入其后新增的 `fchmodat2`（syscall 452）。Fedora 45 的 coreutils/tar 在递归改权限时优先走 `fchmodat2`，宿主内核 5.15 本应返回 `ENOSYS` 并回退，但 seccomp 在到达内核前直接返回 `EPERM`，调用方按致命错误处理。用 `--security-opt seccomp=unconfined` 后 `tar` 与 `chmod -R` 均正常。
- 决定：镜像构建（root 阶段、一次性）与容器内需要解包/递归改权限的打包脚本带 `--security-opt seccomp=unconfined`；常规编译、单元测试、GUI 启动保持默认 seccomp，不放宽运行期安全边界。
- 风险：放宽仅限构建阶段；若后续打包脚本在默认 seccomp 下失败，按同一原因处理并在脚本中显式注释，不做全局默认放宽。
- 状态：已采纳（Phase 1.2 实施，`scripts/build-image.sh`）。
## ADR-015 Linux 机器标识与 DPAPI 档位
- 背景：`DbKeyStore` 的「普通」档用 `MachineGuid` 派生包裹密钥；Linux 无此注册表项，导致单测与下载任务初始化在 Linux 上直接失败（MachineFingerprintUnavailable）。
- 决定：新增 `com.yunx.app.platform.MachineIdentity`，统一提供"开机稳定、不随账号改名而变"的机器标识：Windows 仍读 `HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid`；Linux 依次读 `/etc/machine-id`、`/var/lib/dbus/machine-id`，都不可读时在 `$XDG_DATA_HOME/yunx-desktop/machine-id` 生成 0600 随机标识（极端兜底，日志记录）。读不到时仍抛 `MachineFingerprintUnavailable`，调用方按"暂时不可用、下次重试"处理，绝不更换主密钥。
- 同时把 `DbEncryptionLevel.STRICT`（DPAPI）标记为仅 Windows 可用，Linux 设置页自动禁用该档，切换入口给出明确原因（不伪造成功）；Linux 的 Secret Service 方案在 Phase 2.4 落地，届时会新增对应档位/实现。
- 风险：Windows 与 Linux 的"普通"档指纹不同，跨系统拷贝数据目录后旧密文解不开——按 ADR-008 预期行为，提示用户重新登录；已在 KNOWN_ISSUES 记录。
- 状态：已采纳并实施（Phase 1，单测 `MachineIdentityTest` 覆盖稳定性）。
## ADR-016 Linux 目录布局改用 XDG Base Directory
- 背景：上游 Windows 版把数据放在 `<用户目录>/.yunx-desktop`，偏好放 java.util.prefs（Linux 上默认 `~/.java/.userPrefs`）；plan §2.2 要求 Linux 遵循 XDG 规范。
- 决定：Linux 下数据=`$XDG_DATA_HOME/yunx-desktop`（回退 `~/.local/share/yunx-desktop`）、缓存=`$XDG_CACHE_HOME/yunx-desktop`（回退 `~/.cache/yunx-desktop`）、偏好=`$XDG_CONFIG_HOME/yunx-desktop/prefs`（通过 `java.util.prefs.userRoot` 在启动最早处设置）、单实例锁/socket=`$XDG_RUNTIME_DIR`。环境变量为空串按未设置处理。Windows 路径与注册表偏好保持不变。
- 迁移：全新目录不存在时，按顺序尝试整体改名 `~/.yunx-pc`、Linux 上一版 `~/.yunx-desktop`；改名失败保留新目录并记录旧路径（不复制大文件、不删除旧数据）。
- 风险：`YUNX_DESKTOP_DATA_DIR` 环境变量仍可覆盖数据目录（测试/沙箱用途）优先于 XDG。
- 状态：已采纳并实施（Phase 2.2，`platform/XdgDirs.kt` + `AppContext`）。

## ADR-017 Linux 单实例唤醒使用本地 socket
- 背景：上游 Windows 用 named mutex + `FindWindow`/`SetForegroundWindow` 唤醒已有窗口；Linux 无对应 API，且 plan §2.5 明确要求文件锁 + 本地 socket。
- 决定：锁文件放 `$XDG_RUNTIME_DIR/yunx-desktop.lock`（`FileChannel.tryLock`，进程退出由 OS 释放；runtime 目录不可用时回退数据目录）；第一个实例在 `$XDG_RUNTIME_DIR/yunx-desktop.sock`（`UnixDomainSocketAddress`）监听，第二个实例连上发送 `activate`，第一个实例经 `WindowActivation` → Swing EDT → Compose 状态还原并置前主窗口。残留 socket 在持锁成功后清理，退出时删除。
## ADR-018 Linux「较为严格」档改用 Secret Service
- 背景：上游 STRICT 档用 Windows DPAPI 包裹主密钥；Linux 无 DPAPI。plan/ADR-008 要求优先 Secret Service，不可用时回退本机派生密钥并明确提示。
- 决定：STRICT 档语义改为"密钥交给系统保护"：Windows 仍是 `dpapi:v1`（DPAPI 密文）；Linux 用 `ss:v1:<条目 id>`，把主密钥 base64 存进 `org.freedesktop.secrets`（attribute `service=yunx-desktop, key=db-master-key, id=<uuid>`），密钥文件只留条目引用，不出现明文密钥。实现通过 `secret-tool` CLI + `gdbus` 探测覆盖率（Fedora 默认安装，无新增 JVM 依赖）；探测不到提供者时 `isSupported=false`，设置页禁用该档并给出原因（不伪造"已保护"）。
- 迁移：Windows 的 `dpapi:v1` 文件在 Linux 上解包时给出明确错误（需重新登录），不静默换钥；从 STRICT 切出时清理旧密钥环条目。
- 风险：密钥环被清空/切换登录会话后需重新登录（已在设置页警示）；容器/Xvfb 环境无密钥环，该档不可选属于预期。
- 状态：已采纳并实施（Phase 2.4）。
- 失败处理：锁不可用时放行（宁可不保护也不能起不来，与上游一致）；socket 连接最多重试 10 秒（首个实例可能仍在启动）。Windows 行为完全保留。
- 状态：已采纳并实施（Phase 2.5）。
## ADR-019 Linux 外部二进制来源：系统包 / 官方 Linux 资产
- 背景：上游把 ffmpeg/ffplay 与 Gopeed 内核作为 Windows 二进制内嵌或按 Windows 资产名下载；Linux 移植不能继续下载 Windows 构建。
- 决定：ffmpeg/ffprobe/ffplay 一律使用系统包（Fedora `ffmpeg-free`，可选 rpmfusion `ffmpeg`），按「应用私有目录 → PATH → 常见目录」探测；缺失时相关能力显式降级（合轨回退纯 Java、在线预览提示安装）。下载引擎的「FFmpeg 下载」入口在 Linux 上禁用并提示用发行版包管理器。Gopeed 内核改用官方 `gopeed-web-<ver>-linux-amd64.zip`，解包后补可执行位。
- 理由：避免随包分发 50–90MB Windows 二进制、避免许可与供应链问题；与 distro 打包惯例一致（plan §3.3/§3.4）。
- 风险：用户未装 ffmpeg 时预览/合轨能力下降（有显式提示与纯 Java 兜底，不静默失败）。
- 状态：已采纳并实施（Phase 3.3/3.4，单测 T-013/T-014 验证）。
