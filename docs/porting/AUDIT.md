# Windows 依赖审计 AUDIT

> 目的：枚举上游（v1.3.4）中所有 Windows 专属实现点，评估 Linux 移植方案与优先级。
> 方法：`grep` 统计 `win32api`/JNA/注册表/Windows 路径/Windows 二进制调用；结合人工阅读确认调用时机。
> 统计口径：`win32api` 命中数为 `import com.sun.jna.platform.win32` / `com.sun.jna.platform.win32.*` 等引用次数。

## 一、Windows 专属代码清单（按影响面）

| # | 文件 | win32api 命中 | 用途 | Linux 方案 | 阶段 |
| --- | --- | --- | --- | --- | --- |
| 1 | `util/WindowsTitleBar.kt` | 17 | Win32 窗口标题栏/边框/圆角 | 无对应能力，降级为 Compose 默认窗口 | 5.6 / 降级 |
| 2 | `data/preview/FfplayWindowFx.kt` | 14 | ffplay 预览窗口嵌入/定位/焦点 | X11/XWayland 下用窗口 id 管理；失败降级独立窗口 | 3.3 |
| 3 | `data/security/DbKeyStore.kt` | 12（已降至 2：仅 DPAPI） | DPAPI 包裹数据库密钥 + MachineGuid 指纹 | **已完成**：`MachineIdentity`（/etc/machine-id）+ Linux 下禁用 DPAPI 档；Secret Service 见 Phase 2.4 | 1 / 2.4 |
| 4 | `util/WindowFx.kt` | 10 | 窗口淡入淡出/透明度（user32） | 已在 Linux 短路（无 native 时直接回调） | 1（已完成） |
| 5 | `util/DesktopActions.kt` | 6 | 打开文件/定位文件/剪贴板/下载目录 | Linux `Desktop.open`、`xdg-open`、XDG user-dirs（部分已有） | 5.1–5.3 |
| 6 | `util/WindowsFolderPicker.kt` | 6 | IFileDialog 目录选择 | XDG Desktop Portal / AWT FileDialog | 5.2 |
| 7 | `util/WindowsFilePicker.kt` | 6 | IFileDialog 文件选择 | 同上 | 5.2 |
| 8 | `util/Win32PopupMenu.kt` | 4 | 托盘右键原生菜单（暗色） | AWT PopupMenu / SNI 菜单；无托盘则不用 | 5.5 |
| 9 | `util/DarkMode.kt` | 4 | 注册表读系统深浅色 | Portal `org.freedesktop.portal.Settings` / GTK 设置 | 5.6 |
| 10 | `util/BrowserCookieImporter.kt` | 4 | 读 Chrome/Edge Cookie（DPAPI 解密） | Linux Chrome Cookie（Secret Service 加密）解析；失败提示 | 4.2 / 5.3 |
| 11 | `util/WindowsKeepAwake.kt` | 3 | `SetThreadExecutionState` 下载防休眠 | `systemd-inhibit`（无则提示） | 5.7 |
| 12 | `ui/screens/StorageDirectoryScreen.kt` | 3 | 存储目录设置页里的 Windows 路径/盘符假设 | 已改为 `isSupported` 平台判定；路径选择走 Portal | 2.2 / 5.2 |
| 13 | `util/WindowsToastNotifier.kt` | 2 | Windows Toast 通知 | D-Bus `org.freedesktop.Notifications` | 5.4 |
| 14 | `util/SingleInstance.kt` | 2 | named mutex + FindWindow 唤醒 | 文件锁 + 本地 socket（文件锁部分已有） | 2.5 |
| 15 | `util/RenderApiChooser.kt` | 2 | 按显卡选 OPENGL/SOFTWARE | Linux 默认不覆盖；`YUNXPC_RENDER_API` 显式覆盖 | 1（已完成） |
| 16 | `data/network/SystemProxy.kt` | 2 | 注册表读 IE/WinHTTP 代理 | 环境变量/GNOME 设置/Portal，只读 | 5.x |
| 17 | `data/security/CredentialCipher.kt` | 2 | DPAPI 加解密凭证列 | Linux 走 AES-GCM 主密钥（已由 DbKeyStore 提供），DPAPI 路径 Windows-only | 2.4 |
| 18 | `data/preview/FfplayManager.kt` | 2 | 查找/启动 ffplay（Windows 路径） | 系统 PATH 查找 `ffplay`（ffmpeg-free） | 3.3 |
| 19 | `test/DbKeyStoreTest.kt` | — | DPAPI/MachineGuid 行为测试 | **已改为跨平台**（MachineIdentity 测试通过） | 1（已完成） |

## 二、非 JNA 的 Windows 依赖

| 类别 | 位置 | Linux 处理 |
| --- | --- | --- |
| 数据目录 `%LOCALAPPDATA%`/`AppData` | `AppContext`、`DiagnosticLog`、多处路径拼接 | Phase 2.2 改为 XDG（`XDG_DATA_HOME`/`XDG_CACHE_HOME`/`XDG_RUNTIME_DIR`） |
| 注册表（代理/深色/单实例/凭据） | `SystemProxy`、`DarkMode`、`SingleInstance`、`DbKeyStore` | 见上表 + Phase 2 |
| 内置 Windows 二进制 | `ffmpeg/ffprobe/ffplay`、Gopeed、`picker/PositionPicker.exe`、`launcher/Launcher.cs`、`darkmode.dll`、`jdk-setup.ps1` | Linux 全部去掉/替换：系统 ffmpeg、Gopeed Linux 版、Portal 选位、shell 启动器、无 darkmode.dll |
| `explorer.exe`/`taskkill`/`cmd` 调用 | `DesktopActions` 等 | `xdg-open`/`kill`/`sh -c` |
| Windows 安装器/更新器 | `installer/*.iss`、`installer-package.ps1`、自动更新 | Phase 8：RPM + `.desktop`；Linux 首版禁应用内更新 |
| JCEF 原生包 | `JcefNativesInstaller`/`Packer` 仅 Windows 分支 | Phase 4.1 增加 linux-amd64 分支（依赖已换 `jcef-natives-linux-amd64`） |
| JavaFX 原生库 | build.gradle.kts classifier=win | Phase 1 已按平台切 `linux` classifier；运行期依赖系统 GStreamer |
| SQLite 原生库 | 裁剪 `sqlite-jdbc-...-win.jar` | Phase 1 已改官方跨平台 jar |
| 字符编码/路径分隔符 | `File.pathSeparator`、`\` 硬编码、`normalize` 反斜杠 | Phase 1 已修 JCEF 路径归一化；其余在 Phase 2.2 统一 |
| 平台判断散落 | `os.name` 判断 30+ 处 | Phase 1 收敛为 `Platform`（新代码禁止新增散落判断） |

## 三、启动关键路径结论

- 启动阶段真正会碰 Windows API 的只有：单实例（已有 Linux 短路）、渲染后端选择（已平台化）、窗口特效（已 Linux 短路）、托盘（已延后到 Phase 5.5）、DPAPI 密钥库（**已修**，MachineIdentity）。
- 其余 Windows 能力都在用户操作路径（打开文件、通知、选择器、托盘、Cookie 导入等），不影响"Linux 能启动并显示主窗口"。
- 因此 Phase 1 的目标可达；Phase 2 起按能力接口逐项替换。

## 四、风险与优先级

| 优先级 | 项 | 风险 | 计划 |
| --- | --- | --- | --- |
| P0 | 凭证/密钥（DPAPI→Linux） | 迁移后旧密文不可解 → 必须显式提示重新登录；不能丢数据 | 2.4 |
| P0 | 单实例/唤醒已有窗口 | 双实例会撞 CEF 数据目录，可能杀掉首实例渲染进程（上游注释已警告） | 2.5 |
| P1 | JCEF Linux 原生库 | 首次解包/路径/权限问题；沙箱 | 4.1–4.3 |
| P1 | 文件选择器/Portal | 无 Portal 时要有 AWT 回退，不能卡死 | 5.2 |
| P1 | ffmpeg/ffplay 探测 | 缺失时相关功能禁用并提示，不影响下载 | 3.3 |
| P2 | 托盘/通知/深色模式 | 桌面环境差异大，允许降级 | 5.4–5.6 |
| P2 | 窗口特效/标题栏 | 纯视觉降级 | 5.6 |
| P2 | Cookie 导入 | 依赖浏览器密钥环实现，失败需提示 | 4.2 |

## 五、待补充

- `research/AUDIT.md`（子代理 source-audit 的逐文件清单）完成后合并本表；
- 逐文件行号定位（当前按文件级统计，实施阶段按需阅读具体调用点）。
