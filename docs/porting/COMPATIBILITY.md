# YunX-Linux 兼容矩阵

状态取值：`已验证`（Linux 目标环境实测通过）/ `已移植待验证` / `待移植` / `降级`（能力受限但显式提示）/ `不适用`。
验证环境：Fedora 45 x86_64（容器 `yunx-dev-f45`），Xvfb 图形会话；真实 Niri 会话默认"未验证"，验证后在此标注。

> 当前阶段：Phase 1 完成（构建/单测/启动验证通过）；Phase 2 起逐项替换桌面能力，状态随阶段更新。

| # | 功能 | Windows 现状（上游） | Linux 目标方案 | 状态 | 验证方式 |
| --- | --- | --- | --- | --- | --- |
| 1 | 构建产物 | jpackage exe + portable zip + installer.iss | jpackage app-image + tar.gz + RPM（手写 spec） | 待移植 | `scripts/package-linux.sh` 产物 + 安装/卸载 |
| 2 | 数据目录 | `%LOCALAPPDATA%\YunX-Desktop`、注册表 | XDG Base Directory（`~/.local/share`、`~/.cache`、`~/.config`、`XDG_RUNTIME_DIR`） | 已验证（Phase 2.2，Xvfb 运行下目录/偏好/socket 落位正确） | 启动后目录/日志检查 |
| 3 | SQLite | 裁剪 `libs/sqlite-jdbc-...-win.jar` | 官方 `org.xerial:sqlite-jdbc:3.47.1.0` | 已验证（Phase 1：86 单测含 DB/DAO 用例通过） | 容器内单测 + 启动后 DB 读写 |
| 4 | 凭证保护 | DPAPI（`DbKeyStore`/`CredentialCipher`） | Windows=DPAPI / Linux=Secret Service（`ss:v1`，`secret-tool`），无密钥环时禁用该档；普通档=本机派生密钥 | 已实现，待有密钥环的真实桌面验证（容器内无密钥环，验证降级路径） | 单测 + 无 Secret Service 场景降级验证 + 真实 GNOME/KWallet 环境复测 |
| 5 | 单实例/唤醒已有窗口 | named mutex + `FindWindow` + 注册表 | `XDG_RUNTIME_DIR` 文件锁 + 本地 socket `activate` | 已验证（Phase 2.5，双实例测试通过） | 双实例启动测试 |
| 6 | 托盘 | Win32 Shell_NotifyIcon + 自绘菜单 | AWT SystemTray（依赖 SNI host，如 Noctalia） | 待移植 | 有 SNI host 环境验证；无则禁用并提示 |
| 7 | 通知 | Windows Toast（`WindowsToastNotifier`） | Freedesktop D-Bus `org.freedesktop.Notifications` | 待移植 | `gdbus`/通知守护进程下验证 |
| 8 | 文件/文件夹选择器 | Win32 对话框 + `picker/PositionPicker.cs` | XDG Desktop Portal 优先，AWT FileDialog 回退 | 待移植 | 保存/打开目录流程手测 |
| 9 | 外部打开/定位文件 | `ShellExecute`/explorer | `xdg-open` / `Desktop.open` | 部分（`Desktop.open` 已有） | 打开文件/链接 |
| 10 | 剪贴板 | AWT + Win32 | AWT（X11/XWayland）；必要时 `wl-clipboard` | 部分 | 复制/粘贴文本、URL |
| 11 | 保持唤醒 | `SetThreadExecutionState` | `systemd-inhibit`（无则降级并提示） | 待移植 | 下载中休眠抑制检查 |
| 12 | 系统代理 | WinHTTP/IE 设置 + 注册表 | 环境变量/`gsettings`/Portal（只读） | 待移植 | 设置代理后下载验证 |
| 13 | 浏览器 Cookie 导入 | DPAPI 解密 Chrome/Edge | Linux Chrome 加密（Secret Service）读取，失败显式提示 | 待移植 | 导入登录态验证 |
| 14 | JCEF 内嵌浏览器 | 下载/解包 Windows natives | `jcef-natives-linux-amd64` 同版本 | 部分已验证（Phase 1：Linux 原生包装载、Chromium 子进程启动；登录页/Cookie 待 Phase 4） | Xvfb 下加载登录页 + Cookie 持久化 |
| 15 | JavaFX 媒体 | win classifier native | linux classifier + 系统 GStreamer（gtk3/nss 等） | 已移植待验证 | 音乐/视频预览 |
| 16 | FFmpeg | 内嵌/自带二进制 | 系统 `ffmpeg/ffprobe/ffplay`（ffmpeg-free） | 已验证（检测/合轨路径；在线预览独立 ffplay 窗口） | 合并/转码/预览；缺失降级 |
| 17 | Gopeed 引擎 | 内置 Windows 二进制/路径 | Linux 二进制与配置路径适配（`gopeed-web-*-linux-amd64`、`bin/gopeed`） | 已移植待运行验证 | 下载任务跑通 |
| 18 | 深色模式 | 注册表 `AppsUseLightTheme` | Portal `color-scheme`/GTK 设置 | 待移植 | 切换系统主题后应用跟随 |
| 19 | 窗口特效（淡入淡出/圆角） | DWM/Win32 API | 无对应能力（Compose 侧降级，不做伪造） | 降级 | 视觉检查 + 代码路径确认 |
| 20 | 标题栏（Mica/自绘） | `WindowsTitleBar` | 无 Mica；保持 Compose 默认标题栏/自绘降级 | 降级 | 截图检查 |
| 21 | 窗口身份/规则 | 窗口类名/标题 | `app_id`/`WM_CLASS` 稳定值 + Niri 规则建议文档 | 待移植 | `xprop`/`niri msg windows` |
| 22 | 输入法 | Windows IMM | XWayland IM（ibus/fcitx） | 待验证 | 真实 Niri/Noctalia 会话输入测试 |
| 23 | HiDPI/缩放 | 每显示器 DPI | XWayland 缩放 + Skiko 参数 | 待验证 | 不同缩放比截图 |
| 24 | 自动更新 | 下载 exe/自更新 | 首版禁用（RPM 由 dnf 更新），显式提示 | 降级/待定 | 设置页行为检查 |
| 25 | 控制接口/CLI | 无 | 本地 socket + `yunxctl` | 待移植 | CLI 命令验证 |
| 26 | Noctalia 插件 | 无 | 可选插件（失败不影响主功能） | 待移植（可选） | 插件加载验证 |

## 降级原则

- 能力不可用时必须在 UI 明确提示原因，功能入口禁用；禁止空实现或"看似成功"。
- 核心链路（启动、登录、浏览、下载、文件保存）不得依赖任何单一桌面组件（托盘/通知/Portal）；
  这些组件缺失时只能影响对应附加功能。

## 待补充

- 真实 Niri 会话（Wayland）下的 #21/#22/#23 验证结果；
- Fedora 45 与 Ubuntu 宿主差异导致的额外兼容问题（在 TEST_REPORT 记录）。
