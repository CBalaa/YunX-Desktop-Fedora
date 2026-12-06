# YunX-Linux 兼容矩阵

状态取值：`已验证`（Linux 目标环境实测通过）/ `已移植待验证` / `待移植` / `降级`（能力受限但显式提示）/ `不适用`。
验证环境：Fedora 45 x86_64 容器（Xvfb / 嵌套 niri 26.04 + Noctalia 5.6.0）；完整 `niri-session` 实机项标注"待实机"。

> 当前阶段：Phase 9 完成（108 单测 + 真实下载/Portal/插件/SNI/RPM 验证）；剩余实机项见 `REAL_ENV_CHECKLIST.md`。

| # | 功能 | Windows 现状（上游） | Linux 目标方案 | 状态 | 验证方式 |
| --- | --- | --- | --- | --- | --- |
| 1 | 构建产物 | jpackage exe + portable zip + installer.iss | jpackage app-image + tar.gz + RPM（手写 spec） | 已验证（T-017 构建；T-023 一次性容器内安装/启动/卸载） | `scripts/package-linux.sh` + `scripts/test-rpm-install.sh` |
| 2 | 数据目录 | `%LOCALAPPDATA%\YunX-Desktop`、注册表 | XDG Base Directory（`~/.local/share`、`~/.cache`、`~/.config`、`XDG_RUNTIME_DIR`） | 已验证（Phase 2.2，Xvfb 运行下目录/偏好/socket 落位正确） | 启动后目录/日志检查 |
| 3 | SQLite | 裁剪 `libs/sqlite-jdbc-...-win.jar` | 官方 `org.xerial:sqlite-jdbc:3.47.1.0` | 已验证（Phase 1：86 单测含 DB/DAO 用例通过） | 容器内单测 + 启动后 DB 读写 |
| 4 | 凭证保护 | DPAPI（`DbKeyStore`/`CredentialCipher`） | Windows=DPAPI / Linux=Secret Service（`ss:v1`，`secret-tool`），无密钥环时禁用该档；普通档=本机派生密钥 | 已实现，待有密钥环的真实桌面验证（容器内无密钥环，验证降级路径） | 单测 + 无 Secret Service 场景降级验证 + 真实 GNOME/KWallet 环境复测 |
| 5 | 单实例/唤醒已有窗口 | named mutex + `FindWindow` + 注册表 | `XDG_RUNTIME_DIR` 文件锁 + 本地 socket `activate` | 已验证（Phase 2.5，双实例测试通过） | 双实例启动测试 |
| 6 | 托盘 | Win32 Shell_NotifyIcon + 自绘菜单 | Linux：**SNI StatusNotifierItem + DBusMenu**（python3-dbus helper，注册到 Noctalia bar tray watcher）；AWT XEmbed 仅 `YUNX_TRAY=1` 时探测 | SNI helper 协议 + Java 集成测试通过（T-040）；mock 测试覆盖 Activate/DBusMenu 显示与退出/IconPixmap；嵌套 Noctalia watcher 注册 + Activate 唤起应用验证成功；用户图标主题安装后截图仍未明确分辨托盘图标（视觉待实机） | 真实桌面鼠标点击托盘 |
| 7 | 通知 | Windows Toast（`WindowsToastNotifier`） | `notify-send`（Freedesktop Notifications）；开始/结束各一条，缺失降级 | 已实现（无守护进程环境验证降级路径） | 真实 Noctalia/GNOME 会话复测 |
| 8 | 文件/文件夹选择器 | Win32 对话框 + `picker/PositionPicker.cs` | XDG Desktop Portal 优先，AWT FileDialog 回退 | 待移植 | 保存/打开目录流程手测 |
| 9 | 外部打开/定位文件 | `ShellExecute`/explorer | `xdg-open` / `Desktop.open` | 部分（`Desktop.open` 已有） | 打开文件/链接 |
| 10 | 剪贴板 | AWT + Win32 | AWT 系统剪贴板（X11/XWayland） | 已验证（AWT 链路；Wayland 原生 data-source 待真实会话） | 复制/粘贴文本、URL |
| 11 | 保持唤醒 | `SetThreadExecutionState` | `systemd-inhibit --what=sleep --mode=block` 子进程 | 已实现（容器无 logind，验证为降级日志；真实会话复测） | 下载中休眠抑制检查 |
| 12 | 系统代理 | WinHTTP/IE 设置 + 注册表 | 环境变量/`gsettings`/Portal（只读） | 待移植 | 设置代理后下载验证 |
| 13 | 浏览器 Cookie 导入 | DPAPI 解密 Chrome/Edge | Linux 暂未迁移导入器（JCEF 自身登录态可用）；入口按能力禁用并提示 | 待移植（Phase 4.2 未覆盖；列为后续） | 导入登录态验证 |
| 14 | JCEF 内嵌浏览器 | 下载/解包 Windows natives | `jcef-natives-linux-amd64` 同版本 | 部分已验证（Phase 1：Linux 原生包装载、Chromium 子进程启动；登录页/Cookie 待 Phase 4） | Xvfb 下加载登录页 + Cookie 持久化 |
| 15 | JavaFX 媒体 | win classifier native | linux classifier + 系统 GStreamer（gtk3/nss 等） | 已移植待验证 | 音乐/视频预览 |
| 16 | FFmpeg | 内嵌/自带二进制 | 系统 `ffmpeg/ffprobe/ffplay`（ffmpeg-free） | 已验证（检测/合轨路径；在线预览独立 ffplay 窗口） | 合并/转码/预览；缺失降级 |
| 17 | Gopeed 引擎 | 内置 Windows 二进制/路径 | Linux 二进制与配置路径适配（`gopeed-web-*-linux-amd64`、`bin/gopeed`） | 内核启动已验证（T-028）；应用内引擎 HTTP 链路（T-030）与 BT `.torrent`+web seed 链路（T-031）已验证；公开磁力 DHT/tracker 在容器网络无进度（T-041，环境限制），需实机复测 | 下载任务跑通 |
| 18 | 深色模式 | 注册表 `AppsUseLightTheme` | XDG Portal Settings `color-scheme`（启动读取 + `SettingChanged` 热更新） | 已移植待实机（解析/回退单测；真实系统读取与热更新待验证） | 系统深色时启动为深色；切换系统主题自动跟随 |
| 19 | 窗口特效（淡入淡出/圆角） | DWM/Win32 API | 无对应能力（Compose 侧降级，不做伪造） | 降级 | 视觉检查 + 代码路径确认 |
| 20 | 标题栏（Mica/自绘） | `WindowsTitleBar` | 无 Mica；保持 Compose 默认标题栏/自绘降级 | 降级 | 截图检查 |
| 21 | 窗口身份/规则 | 窗口类名/标题 | 实测 WM_CLASS=`com-yunx-app-MainKt`；`.desktop` StartupWMClass 对齐 + Niri 规则样例 | 已验证（嵌套 Niri 会话中 `niri msg --json windows` 识别 app_id 并平铺；完整 niri-session 复测待执行） | `xprop`/`niri msg windows` |
| 22 | 输入法 | Windows IMM | XWayland IM（ibus/fcitx） | 待验证 | 真实 Niri/Noctalia 会话输入测试 |
| 23 | HiDPI/缩放 | 每显示器 DPI | XWayland 缩放 + Skiko 参数 | 待验证 | 不同缩放比截图 |
| 24 | 自动更新 | 下载 exe/自更新 | 首版禁用（RPM 由 dnf 更新），显式提示 | 降级/待定 | 设置页行为检查 |
| 25 | 控制接口/CLI | 无 | `$XDG_RUNTIME_DIR` Unix socket + `yunxctl`（status/tasks/add/pause/resume/pause-all/resume-all/show/open-download-dir/quit/watch；JSON） | 已验证（T-018/T-025：真实下载暂停/恢复/完成 + 任务列表实测通过） | CLI 命令验证 |
| 30 | Niri 平铺窗口布局/黑边 | Win32 窗口尺寸事件自动适配 | Linux 启动器注入 `_JAVA_AWT_WM_NONREPARENTING=1`（AWT 不重定向），XWayland/Niri 下 Compose 随窗口尺寸重排 | 已验证（嵌套 Niri 前后截图 T-048） | 平铺/浮动/放大/缩小窗口内容不裁切 |
| 29 | 窗口唤醒/单实例 | Win32 SetForegroundWindow + X11 toFront | Linux：AWT toFront/requestFocus + **Niri IPC `niri msg action focus-window`**（按 app_id 匹配） | 嵌套 Niri 会话实测（T-038）；其他合成器仍走 AWT | 实机 niri-session |
| 28 | 文件选择器 | Windows COM 原生对话框 | Linux：XDG Portal FileChooser（gdbus 客户端）+ Swing/AWT 回退 | Portal 协议 mock（T-036）与真实 xdg-desktop-portal + gtk 对话框端到端（T-037，持久 D-Bus helper）均通过；Linux 默认 Portal-first，helper 依赖不可用时回退 Swing/AWT（`YUNX_PORTAL_PICKER=0/1` 可强制） | 实机文件选择验证 |
| 27 | 浏览器 Cookie 导入 | Windows DPAPI + Windows 浏览器路径 | Linux：Chromium v10 AES（peanuts）+ Firefox 明文 + XDG/snap 路径 | 离线单测（T-032）、真实 Chromium 158 数据库端到端（T-033）与 Secret Service（Chrome Safe Storage）分支（T-034）通过；Chrome v20 应用绑定加密仍不支持 | 实机导入验证 |
| 26 | Noctalia 插件 | 无 | v5 Luau 插件源（`catalog.toml` + `desktop/`；RPM 装 `/usr/share/yunx/noctalia-plugin/`） | 已验证：lint、源注册/列表、`plugins enable`（3 entries + service）、事件推送、面板渲染、bridge 轮询（T-027）、**状态栏部件渲染**（T-035）与**部件事件触发应用唤醒**（T-039）；真实鼠标点击待真人确认 | 真实桌面 widget/panel 交互 |

## 降级原则

- 能力不可用时必须在 UI 明确提示原因，功能入口禁用；禁止空实现或"看似成功"。
- 核心链路（启动、登录、浏览、下载、文件保存）不得依赖任何单一桌面组件（托盘/通知/Portal）；
  这些组件缺失时只能影响对应附加功能。

## 待补充

- 真实 Niri 会话（Wayland）下的 #21/#22/#23 验证结果；
- Fedora 45 与 Ubuntu 宿主差异导致的额外兼容问题（在 TEST_REPORT 记录）。
