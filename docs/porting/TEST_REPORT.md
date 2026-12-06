# YunX-Linux 测试报告 TEST_REPORT

> 记录每次构建/测试/运行验证的命令、环境、结果与结论。失败也保留（含修复结论），
> 便于追溯回归。测试编号 T-xxx 按时间递增。

## 环境

| 项 | 值 |
| --- | --- |
| 宿主 | Ubuntu 22.04.5 LTS，kernel 5.15.0-204-generic，无图形会话（`XDG_SESSION_TYPE=tty`） |
| 容器 | `yunx-dev-f45:latest`（Fedora 45 x86_64，Temurin JDK 17.0.21.1，ffmpeg-free 9.0.2，rpmbuild 6.1.0，Xvfb 21.1.24） |
| 容器 ID | `1c20843e0b0f45f242fc0b813ee1e4febb1bb35cef586004e562c2a638fdb4db`（1.99 GB） |
| 构建入口 | `scripts/build-image.sh` → `scripts/build-linux.sh` → `scripts/test-linux.sh` → `scripts/run-linux-xvfb.sh` |
| 日志目录 | `build/logs/`（宿主机仓库内） |
| 上游基线 | `00a030f`（v1.3.4，AGPL-3.0） |

## 结果汇总

| 编号 | 内容 | 环境 | 结果 | 日志 |
| --- | --- | --- | --- | --- |
| T-001 | 基线（未改动）`:desktop:compileKotlin :desktop:compileTestKotlin` | 宿主 Ubuntu | 通过（1m45s，仅有上游既有弃用告警） | `/tmp/baseline-compile.log` |
| T-002 | 依赖切换（SQLite/JavaFX/JCEF/任务守卫）后编译 | 宿主 Ubuntu | 通过（1m42s） | 已随构建日志滚动丢弃 |
| T-003 | 根因定位：容器内 `tar -xzf` / `chmod -R` 权限错误 | Fedora 45 容器 | 复现 + 定位为 podman 3.4.4 旧 seccomp 拒绝 `fchmodat2`；`--security-opt seccomp=unconfined` 后通过 | 见 ADR-014 |
| T-004 | 开发镜像构建（前两次失败） | podman build | 失败：dnf5 包已安装/包名不存在；tar 解包 EPERM。修复后见 T-005 | `/tmp/build-image.log`（覆盖写） |
| T-005 | 开发镜像构建成功 + 工具链自检 | podman build | 通过：`yunx-dev-f45:latest` 1.99 GB；`java 17.0.21.1`、`ffmpeg/ffprobe/ffplay 9.0.2`、`rpmbuild 6.1.0`、Xvfb/xdotool 可用；容器内 uid=1001 映射正常 | `build/logs/build-image.log` |
| T-006 | `Platform.kt` 注释修复后宿主编译 | 宿主 Ubuntu | 通过：`BUILD SUCCESSFUL in 9m 18s`，0 error，3 条上游既有告警 | `/tmp/host-compile3.log` |
| T-007 | 容器内 `:desktop:compileKotlin :desktop:compileTestKotlin` | Fedora 45 容器 | 通过（1m23s，6 个任务执行） | `build/logs/build-linux.log` |
| T-008 | 容器内 `:desktop:test`（首次） | Fedora 45 容器 | **失败**：85 测试中 9 失败，全部为 `DbKeyStore$MachineFingerprintUnavailable`（Linux 没有 `MachineGuid`） | `/tmp/container-test1.log`、`build/test-results/test/*.xml` |
| T-008b | 新增 `platform/MachineIdentity`（Windows=MachineGuid / Linux=/etc/machine-id→用户级兜底）后重跑 | Fedora 45 容器 | 通过：`BUILD SUCCESSFUL in 1m 46s`，22 个测试类 86 个测试 0 失败 0 跳过 | `build/logs/test-linux.log` |
| T-010 | XDG 目录落位验证（`scripts/test-single-instance.sh`） | Fedora 45 容器 + Xvfb | 通过：数据=`~/.local/share/yunx-desktop`、偏好=`~/.config/yunx-desktop/prefs`、单实例锁/socket 在 `XDG_RUNTIME_DIR`（容器未设置该变量 → 回退 `~/.local/share/yunx-run/`，符合设计） | `build/logs/si-first.log` |
| T-011 | 单实例唤醒（两次尝试） | Fedora 45 容器 + Xvfb | 第 1 次失败：监听线程启动即退出（`ServerSocketChannel.open()` 默认是 INET 协议族，绑定 Unix 地址抛 `UnsupportedAddressTypeException`，message 为 null）；改为 `ServerSocketChannel.open(StandardProtocolFamily.UNIX)` 后第 2 次**通过**：socket 文件 `srwxr-xr-x` 存在、第二个实例发送唤醒请求并退出（gradlew 0）、第一个实例收到请求且仍存活 | `/tmp/single-instance1.log`、`build/logs/si-first.log`、`si-second.log`、`si-after-wake.png` |
| T-012 | Phase 2 单测回归 | Fedora 45 容器 | 通过：89 个测试（23 类）0 失败 | `build/logs/test-linux.log` |
| T-013 | Linux ffmpeg/ffplay/ffprobe 探测 | Fedora 45 容器 | 通过：PATH 探测命中系统 ffmpeg-free（`/usr/bin/ffmpeg` 等）、Linux 下 download() 明确拒绝下载 Windows 构建、ffplay 命令行不含 `-left/-top` 离屏参数 | `build/logs/test-linux.log` |
| T-014 | Gopeed Linux 资产名/内核名 | Fedora 45 容器 | 通过：资产名 `gopeed-web-v2.0.0-linux-amd64.zip`、内核文件 `bin/gopeed`（无 .exe） | `build/logs/test-linux.log` |
| T-015 | Phase 3 单测回归 | Fedora 45 容器 | 通过：96 个测试（26 类）0 失败 0 跳过 | `build/logs/test-linux.log` |
| T-016 | JCEF 内嵌浏览器冒烟（`scripts/test-jcef-smoke.sh`，`--jcef-smoke` / `YUNX_JCEF_SMOKE`） | Fedora 45 容器 + Xvfb | **通过**：JCEF 初始化（Linux 原生包从 Maven jar 装载）→ 创建浏览器 → 加载 `https://pan.quark.cn/` 返回 status=200 → Cookie 读取 12 条（ctoken / b-user-id / grey-id / isQuark=true）→ 写入回环 cookie 成功 → 退出码 0 | `build/logs/jcef-smoke.log`（`SMOKE:` 行） |
| T-017 | Linux 打包（`scripts/package-linux.sh`，代码冻结后重跑） | Fedora 45 容器 | **通过**：jpackage app-image（303MB）→ `yunx-desktop-1.3.4.tar.gz`（代码冻结后含控制接口/Noctalia 插件/引擎测试钩子/P2P/Cookie 导入 Linux（真实 Chromium + keyring）/XDG Portal（持久 helper，真实端到端）/SNI 托盘（IconPixmap）/系统深浅色（启动+热更新）/Linux 关机命令/外部命令退出码审计/Niri 平铺窗口修复（`_JAVA_AWT_WM_NONREPARENTING=1` 启动器）/AppStream/Niri IPC 唤醒：240,530,067 B，sha256 `34373aca…`）→ RPM `yunx-desktop-1.3.4-1.fc45.x86_64.rpm`（229,994,156 B，240 条文件（新增启动器 wrapper + `.real.cfg`；Noctalia 插件源 12 条），sha256 `660a2b99…`）；`desktop-file-validate` 与 `appstreamcli validate` 均 OK；`desktop-file-validate` 通过；Requires 覆盖 gtk3/nss/alsa/X11 等。**安装/卸载未执行**（需 root） | `build/logs/package4 对应日志`（`/tmp/package4.log`）、`build/dist/` |
| T-018 | 本地控制接口（`scripts/test-control.sh`） | Fedora 45 容器 + Xvfb | **通过**：`yunxctl status` → `{"running":true,"pid":1525,"version":"1.3.4","platform":"linux-x86_64"}`；`yunxctl show` → ok；`yunxctl quit` → ok 且应用按命令正常退出 | `build/logs/control-run.log`、`/tmp/control-test2.log` |
| T-019 | 窗口身份探测（`scripts/probe-window-identity.sh`） | Fedora 45 容器 + Xvfb | **通过**：窗口标题 `云析 YunX-Desktop`、WM_CLASS class=`com-yunx-app-MainKt`（与 `.desktop` 的 StartupWMClass 一致，作为 Niri app-id） | `build/logs/window-identity.log` |
| T-020 | Phase 5–8 代码回归（托盘/通知/休眠/JavaFX/自更新/控制接口） | Fedora 45 容器 | 通过：96 个测试（26 类）0 失败 | `build/logs/test-linux.log`、`/tmp/container-test11.log` |
| T-021 | 性能基线（`scripts/perf-linux.sh`） | Fedora 45 容器 + Xvfb（软件渲染） | 通过：JVM 启动→主窗口可见 **2592ms**（Gradle 启动器额外开销 9185ms）；窗口稳定 8s 后主进程 RSS **495.4MB**、线程 168（JCEF 已加载）；真实 GPU/Wayland 数值待复测 | `build/logs/perf-linux.log` |
| T-022 | JCEF 冒烟（日志脱敏后复跑） | Fedora 45 容器 + Xvfb | 通过：页面 200、Cookie 名称可见（值已脱敏为不输出）、写入回环成功；日志中不再含 Cookie 值 | `build/logs/jcef-smoke.log` |
| T-036 | **XDG Portal 文件选择器客户端协议**（`scripts/test-portal-picker.sh` + `PortalFileChooserMockTest`） | Fedora 45 容器 + dbus + mock `org.freedesktop.portal.FileChooser` | **通过**：`gdbus` 调 `OpenFile`（真实接口方法名）拿到 request handle → 监听 `Request.Response` → 解析 `uris`；filters 使用真实 v3 规范 `a(sa(us))`（`(uint32 0, "*.txt")`，真实 portal 联调确认）；`DesktopActions` 三个入口 Portal-first + Swing/AWT 回退；107 单测（34 类）在 mock 环境全通过 | `build/logs/portal-picker-test.log` |
| T-048 | **Niri 平铺窗口黑边/Compose 布局不同步修复**（`_JAVA_AWT_WM_NONREPARENTING=1` 启动器注入） | Fedora 45 容器 + 嵌套 niri + XWayland | **通过（容器复现+修复）**：修复前平铺窗口内容按 1100x760 绘制被裁切、黑边、底部按钮不可见；启动器注入后应用进程 `app env: _JAVA_AWT_WM_NONREPARENTING=1`，平铺窗口内引导页重新布局、底部「下一步」可见（前后截图 `docs/porting/evidence/window-resize-before.png` / `window-resize-after.png`）；`xdotool windowsize` resize 冒烟通过；RPM 安装版同样断言环境变量生效 | `build/logs/wayland-niri-test.log`、`window-resize-*.png`、`test-rpm-install.sh` |
| T-047 | **下载期间阻止休眠成功/失败路径**（`LinuxKeepAwakeTest`、`scripts/test-keep-awake.sh`） | Fedora 45 容器 + 假 systemd-inhibit（PATH 替换） | **通过**：成功模式启动抑制进程并存活、release 后结束；失败模式（假 inhibit 立即退出）不保留进程且不误报；不触碰真实 logind | `build/logs/keep-awake-test.log` |
| T-046 | **无宿主/无会话总线降级**（`LinuxIntegrationDegradationTest`） | Fedora 45 容器（无 SNI watcher、无 DBUS_SESSION_BUS_ADDRESS） | **通过**：`SniTray.isSupported()=false`、`start` 返回 false、serviceName 为 null；`LinuxNotifications.isAvailable()=false` 且 `notify` 静默降级不抛异常；不伪造能力 | `build/logs/test-linux.log` |
| T-045 | **Linux 通知发送（notify-send）**（`LinuxNotificationsTest`、`scripts/test-notifications.sh`） | Fedora 45 容器 + dbus + mock `org.freedesktop.Notifications` | **通过**：应用 `LinuxNotifications.notify` 调 notify-send，mock 守护收到标题/正文（`/tmp/notifications.log`）；BUILD SUCCESSFUL；真实 Noctalia 通知显示仍由嵌套会话 T-024 覆盖 | `build/logs/notifications-test.log`、`LinuxNotificationsTest` |
| T-044 | **Linux 外部命令退出码处理审计修复**（`DesktopActionsLinuxTest.runCommandSuccess`） | Fedora 45 容器单测 | **通过（单测）**：`xdg-open` 非零/超时不再误报成功并回退 `Desktop.open`；Niri `focus-window` 非零退出不再记录成功；`systemd-inhibit` 启动即退出时不再误报“已阻止休眠”；`/bin/true`/`/bin/false`/缺失命令用例通过 | `DesktopActionsLinuxTest`、`build/logs/test-linux.log` |
| T-043 | **Linux 关机命令（下载完成后关机）**（`DesktopActionsLinuxTest`） | Fedora 45 容器单测 | **通过（命令构造）**：立即 `systemctl poweroff --no-block`；延迟 `shutdown -h +ceil(m)`；执行路径检查 exit code/超时并返回 false；真实关机/polkit 需实机 | `DesktopActionsLinuxTest`、`DesktopActions.kt` |
| T-042 | **Linux 系统深浅色（Portal Settings color-scheme）**（`LinuxColorSchemeTest`） | Fedora 45 容器单测 | **通过（单测 + mock 集成）**：Parse `uint32 0/1/2`、异常输出；`scripts/test-portal-settings.sh` 在真实 dbus 上启动 mock Portal Settings，`LinuxColorScheme.systemPrefersDark()` 经 gdbus Read 得 true，`startWatching` 经 gdbus monitor 收到 `SettingChanged` 并回调（集成测试通过）；真实 portal 读取/热切换待实机 | `desktop/build/reports/tests/test`、`LinuxColorScheme.kt` |
| T-041 | **公开 magnet 的 DHT/tracker 网络探测**（scripts/test-gopeed-magnet-public.sh） | Fedora 45 容器 + 缓存 Gopeed 引擎 + 外网 | **未通过（容器网络环境限制，如实记录）**：公开 magnet（Sintel，UDP/HTTP tracker 两种）创建 BT 任务成功，60s 内 metadata/downloaded 均为 0，任务被标记 done；日志仅见 WebSocket tracker 失败，DHT/UDP 被容器网络阻断。需实机网络复测 | 探针输出日志 |
| T-040 | **SNI 托盘（StatusNotifierItem + DBusMenu）**（`scripts/test-sni-tray.sh`、`scripts/test-sni-app.sh`、`SniTrayTest`） | Fedora 45 容器 + dbus + mock watcher / 嵌套 Niri+Noctalia | **通过**：helper 注册 mock watcher 并响应 Activate → Java SniTray 回调 onShow（真实执行）；IconPixmap（gdk-pixbuf 从应用图标生成 ARGB32；测试容器需 `seccomp=unconfined` 解除 glycin 图标沙箱）；SniTrayTest 增加 IconPixmap 属性非空、DBusMenu `Event(clicked)` 显示/退出回调断言（mock watcher，通过）；嵌套 Noctalia 会话 watcher 返回 `[org.kde.StatusNotifierItem-1069-1/StatusNotifierItem]`，应用日志 `SNI 已注册`；测试直接调用 SNI `Activate` → focused 切回应用（真实 watcher+应用链路）；已将应用图标装入用户 hicolor 主题后复测，bar 截图仍未能明确分辨托盘图标（视觉待实机） | `build/logs/sni-tray-test.log`、`sni-app-test.log`、`wayland-niri-test.log`、`noctalia-bar-shot.png` |
| T-039 | **Noctalia 插件事件 → 应用唤醒**（`scripts/test-wayland-niri.sh` [6b] + widget `onIpc("show")`） | Fedora 45 容器 + 嵌套 niri + Noctalia 5.6.0 | **通过**：alacritty 抢焦点后 `noctalia msg plugin yunx/desktop:status all show` → `ok: dispatched 1`，focused 切回 `com-yunx-app-MainKt`（widget onIpc 执行 `yunxctl show`） | `build/logs/wayland-niri-test.log`、`wayland-app.log` |
| T-038 | **Niri IPC 窗口唤醒**（`scripts/test-wayland-niri.sh` [6b] + `LinuxWindowActivation`） | Fedora 45 容器 + 嵌套 niri 26.04 + XWayland | **通过**：alacritty 抢占焦点后 `niri msg --json focused-window` 显示 Alacritty；`yunxctl show` → 应用日志 `niri focus-window id=2 ok`，focused 切回 `com-yunx-app-MainKt`（title 云析 YunX-Desktop） | `build/logs/wayland-niri-test.log`、`wayland-app.log` |
| T-037 | **真实 xdg-desktop-portal + gtk 文件对话框端到端**（`scripts/test-portal-real.sh` + `portal_helper.py`） | Fedora 45 容器 + Xvfb + xdg-desktop-portal(-gtk) + xdotool | **通过**：容器以 `seccomp=unconfined` + `DBUS_SYSTEM_BUS_ADDRESS` 运行 portal；`python3` 持久 D-Bus helper 调 `OpenFile` → GTK「Open File」对话框创建 → xdotool 选择 `/tmp/portal-real.txt` → `Request.Response` 收到 uri → 测试断言路径一致（BUILD SUCCESSFUL）；旧 gdbus 一次性连接无法接收定向 Response，已由 helper 解决 | `build/logs/portal-real-test.log`、`portal-real-gradle.log`、`portal-gtk.log` |
| T-035 | **Noctalia 状态栏部件渲染**（`scripts/test-wayland-niri.sh` 注入 bar 配置） | Fedora 45 容器 + niri 26.04 + Noctalia 5.6.0 | **通过**：`config-set bar.default.end` 加入 `yunx/desktop:status` + `config-reload` 返回 ok；截图显示顶栏出现插件部件（`YunX ●` + 下载 glyph），面板同时可打开（`YunX 下载状态 / 42 download`） | `build/logs/wayland-niri-test.log`、`build/logs/noctalia-bar-shot.png`、`noctalia-panel-shot.png` |
| T-034 | **Secret Service（Chrome Safe Storage）Cookie 解密分支**（`scripts/test-cookie-keyring.sh` + `RealBrowserKeyringCookieImportTest`） | Fedora 45 容器 + gnome-keyring + 真实 Chromium 158 库 | **通过**：keyring 内写入 Chrome Safe Storage 口令后，注入 keyring 加密的 `.115.com UID` Cookie；应用侧 `secret-tool lookup application chrome` 取口令 → PBKDF2/AES 解密成功；103 单测（31 类）全通过（测试真实执行） | `build/logs/cookie-keyring-test.log`、`build/logs/test-linux.log` |
| T-033 | **真实 Chromium Cookies 库端到端**（`scripts/test-cookie-real.sh` + `RealBrowserCookieImportTest`） | Fedora 45 容器 + 官方 Chromium 158.0.8127 | **通过**：Chromium 生成真实 `Default/Cookies`（真实 schema、v10 加密）；注入 `.quark.cn` SID 后，`BrowserCookieImporter.discoverBrowsers()` 在 XDG 配置路径发现 Chromium，`importFrom()` 解密得到 `SID=abc123`；102 单测（30 类）全通过（测试真实执行，非 UP-TO-DATE） | `build/logs/cookie-real-test.log`、`build/logs/test-linux.log` |
| T-032 | **浏览器 Cookie 导入 Linux 迁移**（`BrowserCookieImporterLinuxTest`） | Fedora 45 容器（离线 SQLite 合成浏览器配置） | **通过**：Chromium v10（AES-128-CBC + PBKDF2 peanuts/saltysalt + SHA256(host) 前缀）解密并匹配域名；Firefox `cookies.sqlite` 明文读取；Linux 路径布局（`<profile>/Network/Cookies` 与 `<profile>/Cookies`）；101 单测（29 类）全通过 | `build/logs/test-linux.log`、`/tmp/container-test17.log` |
| T-031 | **Gopeed BT 引擎链路（本地 .torrent + web seed）**（`scripts/test-gopeed-torrent.sh`） | Fedora 45 容器 + Xvfb + 预置官方内核 | **通过**：生成 96MB/256KiB 分片 torrent（infohash `abc92dff…`，`url-list` 指向本地限速 HTTP seed）；`yunxctl add /tmp/slow.torrent` → BT 引擎任务；下载到 13.02% 时 `pause` → `已暂停` 且 done 冻结；`resume` 后完成，100,663,296 B、SHA256 与源一致、任务状态 `已完成`；引擎日志 `Server start success`，quit 后引擎子进程退出 | `build/logs/gopeed-torrent-test.log`、`gopeed-torrent-app.log` |
| T-030 | **Gopeed 应用内下载链路**（`scripts/test-gopeed-app.sh`，测试钩子 `YUNX_DOWNLOAD_ENGINE=gopeed`） | Fedora 45 容器 + Xvfb，预置官方 v2.0.0 Linux 内核 | **通过**：`yunxctl add` 经引擎入队（gopeed 子进程 pid 观测到）；下载到 12% 时 `pause` → `已暂停` 且 4s 内 done 冻结（12,582,912 B 不变）；`resume` 后完成；产物 100,663,296 B、SHA256 与源一致；任务状态 `已完成`；引擎日志 `Server start success on http://127.0.0.1:41469`；`quit` 后应用与引擎子进程均正常退出 | `build/logs/gopeed-app-test.log`、`gopeed-app.log`、`<dataDir>/gopeed/gopeed.log` |
| T-028 | **Gopeed Linux 内核真实启动**（`scripts/test-gopeed-linux.sh`） | Fedora 45 容器（网络下载官方资产） | **通过**：下载 `gopeed-web-v2.0.0-linux-amd64.zip`（55,987,818 B）→ 解包得静态 ELF（`gopeed` 116,998,304 B）→ 以应用相同参数 `-A 127.0.0.1 -P 18999 -d` 启动 → `/api/v1/info` 返回 `{"os":"linux","arch":"amd64","version":"2.0.0"}` | `build/logs/gopeed-linux-test.log` |
| T-029 | **AppStream metainfo 校验**（`appstreamcli validate`） | Fedora 45 容器 | **通过**：修复截图失效警告、developer 标签、content_rating 后 `✔ Validation was successful`（仅 2 条 info：中文摘要首字母大小写）；已纳入 `scripts/package-linux.sh` | `packaging/linux/yunx-desktop.metainfo.xml`、`build/logs/package-*.log` |
| T-027 | **Noctalia 插件 lint/启用/服务/事件/面板渲染**（嵌套 Niri+Noctalia 会话） | Fedora 45 容器 + niri 26.04 + Noctalia 5.6.0 | **通过**：lint → 0 errors/0 warnings；source add/update/list 可见 `yunx/desktop`；`plugins enable` → `resolved + exported in 1ms`、`loaded plugin (3 entries)`、`started service yunx/desktop:bridge`；`msg plugin ... state` → `ok: dispatched 1`；`panel-toggle yunx/desktop:downloads` → `ok`，截图显示面板「YunX 下载状态 / 42 download / 打开 YunX / 关闭」；bridge 每秒轮询 `yunxctl status --format tsv` 并成功发布状态（日志 `bridge got stdout`） | `build/logs/wayland-niri-test.log`、`noctalia.log`、`build/logs/noctalia-panel-shot.png` |
| T-026 | 控制接口协议单测（`ControlServerTest`） | Fedora 45 容器（真实 Unix socket 往返） | 通过：status/tasks 原样返回；未知命令、缺 task id、拒绝 `file://`、接受 `https://` 并转交控制器；97 个测试（27 类）全通过 | `build/logs/test-linux.log`、`/tmp/container-test14.log` |
| T-025 | **真实下载链路 + 控制接口**（`scripts/test-control-download.sh`，本地限速 HTTP 服务器） | Fedora 45 容器 + Xvfb，Gradle `:desktop:run` | **通过**：`yunxctl add` 入队（id=1）；下载到 10.56% 时 `pause` → 状态「已暂停」且 4s 内 done 不增长（11141120B 不变，断点暂停生效）；`resume` 后完成；产物 100,663,296B、SHA256 与源文件一致（425382d5…）；任务状态「已完成」；`quit` 正常退出。`open-download-dir` 在容器内返回明确错误（无 xdg-open，符合预期） | `build/logs/control-download-test.log` |
| T-024 | **嵌套 Niri + Noctalia 真实 Wayland 会话**（`scripts/test-wayland-niri.sh`，镜像 `yunx-niri-test`） | Fedora 45 容器：Xvfb 内嵌套 niri 26.04（winit X11 后端）+ Noctalia v5.6.0（Wayland shell）+ niri 自带 Xwayland `:0` | **通过**：niri Wayland/IPC socket 就绪（`niri version: 26.04`）；Noctalia 注册 `org.freedesktop.Notifications`（owner=true）且实际弹出通知；应用经 XWayland 启动，窗口出现（id=4194311），`niri msg --json windows` 识别 `app_id=com-yunx-app-MainKt`、`is_focused=true`、tile 616×734；`yunxctl status`→running、`show`/`quit` 生效且应用退出；截图 `wayland-niri-shot.png` 可见 Noctalia bar、YunX 窗口与「YunX 测试通知」弹窗 | `build/logs/wayland-niri-test.log`、`niri.log`、`noctalia.log`、`wayland-niri-shot.png` |
| T-023 | **RPM 安装/启动/卸载**（`scripts/test-rpm-install.sh`，终版 RPM 重跑） | 一次性 Fedora 45 容器：userns-root 安装 → commit → uid 1001 运行 → userns-root 卸载 | **通过**：`dnf install` 本地 RPM 成功且 6 个安装文件齐全、`desktop-file-validate` 通过；以 uid=1001 运行 `/usr/bin/yunx-desktop`，窗口 id=2097159；已安装的 `/usr/bin/yunxctl status` → `{"running":true,"pid":36,"version":"1.3.4","platform":"linux-x86_64"}`，`show`/`quit` 后应用正常退出；`dnf remove` 后无残留 | `build/logs/rpm-install-test.log` |（`scripts/test-jcef-smoke.sh`，`--jcef-smoke` / `YUNX_JCEF_SMOKE`） | Fedora 45 容器 + Xvfb | **通过**：JCEF 初始化（Linux 原生包从 Maven jar 装载）→ 创建浏览器 → 加载 `https://pan.quark.cn/` 返回 status=200 → Cookie 读取 12 条（ctoken / b-user-id / grey-id / isQuark=true）→ 写入回环 cookie 成功 → 退出码 0 | `build/logs/jcef-smoke.log`（`SMOKE:` 行） |
| T-009 | Xvfb 下 `:desktop:run` 主窗口验证 | Fedora 45 容器 + Xvfb | **通过**：窗口 id=2097159、1600×1000 截图非空白（欢迎页 + 公告弹窗，中文正常）、平台行 `linux-x86_64 (os=Linux, arch=amd64, jvm=17.0.21.1)`、渲染后端 SOFTWARE、进程退出码 0 | `build/logs/run-linux-run.log`、`build/logs/run-linux-shot.png` |

## 失败记录与修复结论

### F-001 dnf5 事务整体失败（镜像构建第 1 次）
- 症状：`Package "tar-2:1.35-10.fc45.x86_64" is already installed`（gzip/xz/findutils/shadow-utils/libuuid 同类），`No match for argument: libexpat`、`xorg-x11-utils`、`xorg-x11-apps`。
- 结论：Fedora 45 基础镜像已自带这些包；包名为 `expat`；`xorg-x11-utils/xorg-x11-apps` 在 F45 已取消，`xdpyinfo/xwd` 等改由 `xorg-x11-server-Xvfb` 等提供。dnf5 对事务中任一错误会整体回滚。
- 修复：重写包列表，移除已预装包与不存在的包。

### F-002 tar 解包目录权限 EPERM（镜像构建第 2 次）
- 症状：`tar: Cannot change mode to rwxr-xr-x: Operation not permitted`（JDK 解包所有目录），`tar` 退出码 2；容器内 `chmod -R` 同样失败，单文件 `chmod` 与 `tar` 保留普通文件权限正常。
- 定位：宿主 rootless podman 3.4.4 默认 seccomp profile 为 `SCMP_ACT_ERRNO` 默认拒绝，未包含 `fchmodat2`（syscall 452），Fedora 45 的 coreutils/tar 递归改权限走该 syscall，被拦成 EPERM（内核本应 ENOSYS 回退）。`--security-opt seccomp=unconfined` 后全部正常。
- 修复：构建镜像/打包脚本使用 `--security-opt seccomp=unconfined`（ADR-014）；运行期不放宽。

### F-003 单元测试在 Linux 失败：机器指纹缺失
- 症状：`DbKeyStore$MachineFingerprintUnavailable: 暂时读不到 MachineGuid`，导致 `DbKeyStoreTest` 2 个用例与 `DownloadManagerDirectIntegrationTest` 7 个用例失败。
- 结论：`DbKeyStore` 的 NORMAL 档用 `MachineGuid` 派生包裹密钥，Linux 无此注册表项；这不是"可以跳过的 Windows 专属测试"，因为下载任务初始化会用到密钥库。
- 修复：新增 `com.yunx.app.platform.MachineIdentity`（Windows=MachineGuid；Linux=`/etc/machine-id`→`/var/lib/dbus/machine-id`→用户级 0600 随机文件兜底），`DbKeyStore` 改用它；`DbEncryptionLevel.isSupported` 在 Linux 上关闭 DPAPI 档（STRICT），UI 自动禁用；新增 `MachineIdentityTest`。T-008b 验证通过。

### F-004 Kotlin KDoc 嵌套注释导致编译失败
- 症状：`Unresolved reference 'Platform'`（Main.kt）与 `Syntax error: Unclosed comment`（Platform.kt）。
- 结论：KDoc 中写了 `` `util/*Windows*.kt` ``，Kotlin 块注释可嵌套，`/*` 开启未闭合注释吞掉后续代码。
- 修复：改写为普通文字描述；T-006 验证通过。

## T-009 详细结论（Phase 1.4 启动验证）

- 命令：`scripts/run-linux-xvfb.sh`（容器内 Xvfb :99 1600×1000×24 + `YUNXPC_RENDER_API=SOFTWARE` + `dbus-run-session` + `./gradlew :desktop:run`）。
- 通过证据：
  - `xdotool search --onlyvisible --pid <java>` 命中窗口 id `2097159`；
  - 截图 `build/logs/run-linux-shot.png`（PNG 1600×1000，196 KB）内容为应用欢迎页（标题「云析」、公告弹窗、开源仓库卡片、QQ 群、下一步按钮），中文与图标渲染正常；
  - 应用日志 `I/YunX-Platform: 启动平台：linux-x86_64 (os=Linux, arch=amd64, jvm=17.0.21.1)，数据目录=/home/yunx/.yunx-desktop`；
  - `I/YunX-Render: 渲染后端：SOFTWARE`；
  - JCEF/Chromium 子进程实际拉起（日志有 CEF 子进程输出，说明 Linux 原生包解包与装载成功，Phase 4.1 的依赖部分提前得到证据）；
  - 进程最终退出码 0（`gradlew` exit 0）。
- 已知限制：Xvfb 无窗口管理器，`xdotool windowclose` 不能触发 Compose `onCloseRequest`；脚本随后发 SIGTERM，由 JVM shutdown hook 执行 WAL checkpoint + JCEF 释放后退出（退出码 0）。真实桌面下的"点 X 关闭"路径留给 Phase 5/6 及用户侧验证。
- 环境噪声（不影响结论，均已在容器内优雅降级）：Chromium 连不上系统 D-Bus（容器无 system bus）、Portal 无 PipeWire/RealtimeKit（回退 gtk.portal）、GPU 进程初始化失败后回退软件 GL。

## 图形验证说明

- 宿主无图形会话，容器内仅有 Xvfb（无合成器/无 WM），因此：
  - 主窗口出现、标题、尺寸可验证（`xdotool search`、`xwininfo`、截图）；
  - 窗口装饰、焦点、托盘宿主、输入法、HiDPI、Portal 文件选择器等需真实 Niri/Noctalia 会话，标记"未在真实会话验证"。
- Xvfb 下关闭窗口：无 WM 时 `xdotool windowclose` 不保证触发 Compose `WINDOW_CLOSING`，脚本按 关闭→SIGTERM→SIGKILL 顺序降级，并记录最终退出码。
