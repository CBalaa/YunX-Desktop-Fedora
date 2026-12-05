# 桌面集成技术调研（Fedora 45 / Wayland / Niri / Noctalia）

> 服务对象：YunX-Desktop 的 Linux 移植（Kotlin/JVM 17 + Compose Multiplatform 1.7.3 / Skiko 1.7.3）。
> 范围：外部技术调研，**不含任何源码改动、构建或提交**。本文是唯一产出文件。
> 调研方式：只读官方文档站、上游源码、Fedora 发行元数据（dist-git / bodhi / repology）；调研机为 Ubuntu 22.04.5（**非 Fedora**），凡未在 Fedora 45 实机复现的结论均标 **待验证**，并给出验证方法。
> 快照时间：2026-12（上游提交：noctalia `3db7b86`@v5.6.0、noctalia-docs `8a125c5`、niri `cdd93aa`、quickshell `9b0f339`、skiko `1728d87`、xwayland-satellite `6f6b617`、OpenJDK `9d2c436a`）。

---

## 0. 一页速览

### 0.1 目标平台事实（已核实）

| 事实 | 结论 | 证据 |
| --- | --- | --- |
| Fedora 45 已发布 | 是。bodhi 中 F44、F45 均为 `current`，F46 在 `pending`（rawhide） | [bodhi releases](https://bodhi.fedoraproject.org/releases/) |
| Noctalia 在 Fedora 仓库中 | **5.6.0**，F44/F45 均有；F43 无此包 | [dist-git `noctalia` f45 spec](https://src.fedoraproject.org/rpms/noctalia/raw/f45/f/noctalia.spec) |
| Niri 在 Fedora 仓库中 | **26.04**，硬依赖 `xwayland-satellite >= 0.7` | [dist-git `niri` f45 spec](https://src.fedoraproject.org/rpms/niri/raw/f45/f/niri.spec) |
| xwayland-satellite 版本 | **0.8.3**，依赖 `xorg-x11-server-Xwayland` | [dist-git `xwayland-satellite` f45 spec](https://src.fedoraproject.org/rpms/xwayland-satellite/raw/f45/f/xwayland-satellite.spec) |
| Fedora 45 的 rpm 版本 | **6.1.0**（`%global rpmver 6.1.0`），满足 jpackage 的 `rpmbuild >= 4.10` 要求 | [dist-git `rpm` f45 spec](https://src.fedoraproject.org/rpms/rpm/raw/f45/f/rpm.spec) |
| Portal 后端 | `xdg-desktop-portal` / `-gtk` / `-gnome` 的 f45 spec 均存在；`oo7-portal` 在 dist-git 中 **不存在** | 见 §8.3、§8.4 |

### 0.2 三个必须纠正的前提

1. **Noctalia v5 不是 Quickshell 桌面外壳**。v5 是原生 C++ / OpenGL ES 外壳，用 Luau 写插件，用 `noctalia msg` 做 IPC；Quickshell（QML）只属于 v4 旧线，官方 FAQ 明确写了 v4→v5 不自动升级、不迁移配置。
   → 见 §3.1。
2. **"Quickshell 插件规范（QML）"在 Quickshell 上游并不存在**：没有公开的插件 ABI 或清单格式。Quickshell 的扩展面是 QML 模块 + `IpcHandler` + `Socket`/`Process`/`DBus` 类型。故调研项 2 的可落地答案只能是"给 Noctalia v5 写 Luau 插件"（或整体回退 v4）。
   → 见 §4。
3. **Compose/Skiko 目前没有原生 Wayland 后端**，只能跑在 XWayland 上；最新 Compose 1.13.0 / Skiko 0.156.1 依然如此。本项目的 Linux 形态首先是"XWayland 客户端"，app-id 由 WM_CLASS 派生。
   → 见 §7。

### 0.3 五个关键结论（移植决策用）

1. Fedora 45 上"开箱即用"的栈是 `niri` + `xwayland-satellite` + `noctalia` + `xdg-desktop-portal-(gtk|gnome)` + `gnome-keyring`；通知 / 托盘 / portal 都不需要自己实现。
2. **通知**：Noctalia 自带 `org.freedesktop.Notifications` 服务端（可关闭），因此**不要再跑 mako/dunst**；JVM 侧用 `notify-send` 或 dbus-java 发通知即可。
3. **托盘**：niri **没有**托盘实现（源码 grep 无 StatusNotifier 相关，见 §11.1）；Noctalia 的 tray 栏组件就是 SNI host（会抢占 `org.kde.StatusNotifierWatcher`）。JVM 用 dbus-java 实现 SNI + DBusMenu 即可出现在 Noctalia 托盘中。
4. **与 Noctalia 深度集成**：写一个 Luau 插件（`plugin.toml` + `[[service]]` + `[[panel]]` + `[[widget]]`），用 `noctalia msg plugin ...` 推事件、用 `noctalia.runStream(...)` 拉数据流；Luau 侧**没有 socket API**，因此架构上依赖 `yunxctl` 这类 CLI（§5）。
5. **打包**：`jpackage --type rpm` 可用但不符合 Fedora 惯例（desktop 文件靠 `%post` 内 `xdg-utils` 注册、无 AppStream metainfo、无 `StartupWMClass`）。推荐 **jpackage 出 app-image + 手写 rpmbuild spec**（§9.3）。

### 0.4 调研项 → 章节

| 调研项 | 章节 |
| --- | --- |
| 1. Noctalia：版本 / 插件机制 / CLI / 安装打包 | §3 |
| 2. Quickshell 插件规范 + 最小可行"第三方应用接入 Noctalia"方案 | §4 + §5 |
| 3. Niri：IPC / 窗口规则 / app-id / 窗口列举切换 | §6 |
| 4. XWayland / xwayland-satellite / JVM 该用哪个后端 | §7 |
| 5. 标准桌面集成（通知 / SNI / portal / secret / XDG） | §8 |
| 6. Fedora RPM 打包（jpackage vs rpmbuild、desktop、AppStream、SELinux） | §9 |
| 7. systemd user units / XDG autostart | §10 |
| 8. 纯 Wayland + Niri 的系统托盘 | §11 |

---

## 1. 证据分级与调研边界

| 等级 | 含义 | 本文用法 |
| --- | --- | --- |
| A | 上游源码（clone 后逐行确认） | 机制性结论（如 WM_CLASS → app-id、jpackage spec 模板） |
| B | 官方文档站 / 规范 / Fedora 打包规范 | 行为契约、配置项、命令语义 |
| C | 发行元数据（dist-git / bodhi / repology） | 版本、依赖、`%files` |
| D | **待验证** | 只在 Fedora 45 实机或特定 JVM 组合下才能确认的行为 |

约定：`> 待验证：…（验证方法：…）` 表示 D 级；其余结论至少有一个 A/B/C 证据链接。本文所有外链在撰写时均实测可达（200）；个别历史页面 404 已在正文注明。

本次调研**没有**在 Fedora 45 / niri / Noctalia 实机上执行任何命令，故 §12.2 的"待验证清单"是移植启动后第一周要完成的工作。

---

## 2. 版本基线

| 组件 | 本仓库（Windows 现状） | 目标（Fedora 45） | 备注 |
| --- | --- | --- | --- |
| JDK | 17（`jvmToolchain(17)`） | 17 或 21（`java-17-openjdk` 在 Fedora 仓库） | jpackage 输出与 JDK 捆绑，选 17 更接近现状 |
| Compose MP | 1.7.3 | 1.7.3 不变（升级另议） | 1.13.0 仍无 Wayland 后端（§7.4） |
| Skiko | 1.7.3 | 同上 | Linux AWT 渲染器为 X11/GLX（§7.4） |
| 外壳 | Windows 原生 | Noctalia 5.6.0 | 替代任务栏/通知/托盘 |
| 合成器 | — | niri 26.04 | 平铺，无托盘 |
| X11 兼容 | — | xwayland-satellite 0.8.3 | 由 niri 自动拉起 |

> 项目现状见 `version.txt`、`desktop/build.gradle.kts`（Compose `1.7.3`、`jvmToolchain(17)`）；Windows 专属依赖（javafx:win、sqlite-jdbc-win、JCEF windows natives 等）与本文无关，由其他调研/方案文档处理。

---

## 3. Noctalia（调研项 1）

### 3.1 形态与版本：为什么必须纠正前提

当前版本 **v5.6.0**（Fedora f45 spec 与 [docs 版本目录](https://docs.noctalia.dev/noctalia/v5.6.0/) 一致）。它是**原生 C++ 外壳**：C++23、Meson 构建、依赖 sdbus-c++ / Wayland 客户端库 / OpenGL ES，插件用 **Luau（Lua 5.4 方言）**，进程间通信用自研 Unix socket CLI（`noctalia msg`）。上游仓库：[noctalia-dev/noctalia](https://github.com/noctalia-dev/noctalia)，打包说明 `PACKAGING.md`（"C++23, GCC 13+/Clang 16+"、Meson+Ninja、二进制名 `noctalia`）。

官方 FAQ（[getting-started/faq](https://docs.noctalia.dev/noctalia/v5.6.0/getting-started/faq/)）原文两段，直接否定了"Quickshell 桌面外壳"这一前提：

> "No. Noctalia v5 is a fresh install, not an automatic upgrade from the Quickshell-based v4 line. It ships as a separate package, your package manager will not replace v4 with v5, and v4 settings are not migrated into v5."
>
> "Noctalia v5 is a native C++ and OpenGL ES shell launched with `noctalia`. The v4 line is Quickshell-based and uses `qs` / `noctalia-qs`, so v4 commands and configuration examples should not [be used with v5]."

结论：**v4（Quickshell/QML）与 v5（C++/Luau）是两条互不兼容的产品线**；Fedora 45 仓库里的 `noctalia` 是 v5，所以本项目的集成目标只能是 v5。

源码目录结构（用于理解下文机制，仓库根目录）：

| 目录 | 作用 |
| --- | --- |
| `src/cli/` | CLI 定义：`schema_msg.h`（`noctalia msg` 全部命令，1090 行）、`schema_plugins.h`（`noctalia plugins lint` 的清单校验） |
| `src/ipc/` | IPC 服务端/客户端、socket 协议（`ipc_service.cpp`、`ipc_client.cpp`） |
| `src/scripting/` | Luau 宿主与插件运行期 API 绑定 |
| `src/compositors/` | 合成器适配（niri / Hyprland / Umbriel 等），对应插件 API 的 `compositor-subscribe` |
| `src/notification/`、`src/tray/`、`src/dbus/secret/` | 通知服务端、SNI 托盘宿主、Secret Service 客户端 |
| `third_party/luau/` | 内置 Luau 运行时（vendored，无需系统 Lua 依赖） |

### 3.2 Fedora 45 安装与包内容

官方安装文档（[getting-started/installation](https://docs.noctalia.dev/noctalia/v5.6.0/getting-started/installation/)）明确写：

> "Noctalia is available from the default repos for Fedora 44 and up."

因此 Fedora 45 的标准安装就是：

```bash
sudo dnf install noctalia
```

备选渠道（非官方，仅在需要最新提交时使用）：`sudo dnf copr enable lionheartp/Hyprland` 后安装 `noctalia-git`。手动编译安装的文档明确提示 **"has no easy upgrade path"**（升级需自行替换文件），因此不推荐作为发行方式。

f45 spec 的关键信息（[dist-git](https://src.fedoraproject.org/rpms/noctalia/raw/f45/f/noctalia.spec)）：

| 项 | 内容 |
| --- | --- |
| 版本 / 构建 | `Version: 5.6.0`；Meson |
| 构建依赖 | `meson`、`gcc/g++`、`sdbus-c++`、Wayland 相关（`wayland-devel` 等）、`libsecret-1`、`libsodium`、`polkit-agent`/`polkit-gobject`、`libpipewire`+wireplumber、`libcurl`、`libqalculate`、`md4c`、`json-static`、`tomlplusplus`、`libical`、`pam-devel`、`jemalloc` |
| 安装文件 | `%{_bindir}/noctalia`、`%{_libexecdir}/noctalia`、`dev.noctalia.Noctalia.desktop`、`dev.noctalia.Noctalia.Annotator.desktop`、`%{_datadir}/icons/hicolor/scalable/apps/noctalia.svg`、`%{_datadir}/noctalia`、shell 补全 |
| AppStream | **未安装 metainfo**（无 `%{_metainfodir}` 条目） |
| 额外可选 | HEVC 壁纸需 `libheif`（Fedora 主仓库为免费版；完整解码用 RPM Fusion 的 `libheif-freeworld`，None 则部分壁纸降级） |

要点：`dnf install noctalia` 会一次带齐 Wayland / DBus / PipeWire / polkit 依赖，**不需要 GNOME 或 KDE 桌面**；本项目不需要自己拉起这些服务，但要在打包时 `Requires: noctalia`（若把插件作为本体功能依赖）。

### 3.3 CLI 与本地服务接口

Noctalia 是单实例常驻进程：一个用户一个实例，暴露一个 Unix domain socket，任何进程都能用命令行或直接写 socket 驱动它（compositor 无关）。

**socket 位置**（源码 `src/ipc/ipc_service.cpp` 的 `resolveSocketPath()`）：`$XDG_RUNTIME_DIR/noctalia-$WAYLAND_DISPLAY.sock`；`WAYLAND_DISPLAY` 未设置时退化为 `noctalia-wayland-0.sock`。`XDG_RUNTIME_DIR` 未设置则 IPC 直接禁用（日志 `IPC disabled: XDG_RUNTIME_DIR is not set`）。

**协议**（`IpcClient::send` / `IpcService::executeParsed`）：

- 每条连接发送**一行**命令（命令名 + 空格分隔的参数 + 换行）；
- 服务端处理完后写回复并关闭写端，客户端读到 EOF 结束；
- 错误统一为以 `error:` 开头的一行，例如未知命令返回 `error: unknown command (try: noctalia msg --help)`；
- 插件事件派发成功返回 `ok: dispatched N`（N 为命中的目标数）。

**命令行**：`noctalia msg <command> [args...]`，`noctalia msg --help` 打印全部命令，`noctalia msg <command> --help` 打印单条命令用法（源码 `src/ipc/cli.cpp` + `src/cli/help.h`）。命令表定义在 `src/cli/schema_msg.h`（1090 行），按官方 IPC 文档分五组：[ipc/index](https://docs.noctalia.dev/noctalia/v5.6.0/ipc/)、[shell](https://docs.noctalia.dev/noctalia/v5.6.0/ipc/shell/)、[surfaces](https://docs.noctalia.dev/noctalia/v5.6.0/ipc/surfaces/)、[media-and-ui](https://docs.noctalia.dev/noctalia/v5.6.0/ipc/media-and-ui/)、[plugins](https://docs.noctalia.dev/noctalia/v5.6.0/ipc/plugins/)、[system-controls](https://docs.noctalia.dev/noctalia/v5.6.0/ipc/system-controls/)。

本项目会用到的高价值命令（均为官方文档收录）：

| 命令 | 用途 |
| --- | --- |
| `noctalia msg notification-show <summary> [body]` | 以 Noctalia 风格弹通知；也接受 JSON：`notification-show '{"app_name":"YunX","summary":"下载完成","body":"...","urgency":"low","timeout_ms":4000}'`（[media-and-ui](https://docs.noctalia.dev/noctalia/v5.6.0/ipc/media-and-ui/)） |
| `noctalia msg notification-dnd-set on\|off` / `notification-dnd-toggle` / `notification-dnd-status` | 免打扰控制（与系统 DND 一致） |
| `noctalia msg panel-toggle <author/plugin:entry> [context]` / `panel-open <id> [context]` | 打开/切换面板（插件面板用前者） |
| `noctalia msg plugins list\|enable\|disable\|update` | 插件管理 |
| `noctalia msg config-set ...` | 运行期改配置 |
| `noctalia msg color-scheme-get\|set` | 取/设配色（可用于让应用图标/图表跟随主题） |
| `noctalia msg screenshot-region` | 区域截图（替代自研截图） |
| `noctalia msg bar-show\|hide\|toggle`、`settings-toggle` | 控制外壳 UI |
| `noctalia msg session lock\|logout\|reboot\|suspend` | 会话操作 |
| `noctalia msg plugin <addr> <target> <event> [payload]` | 向插件推事件（详见 §3.4 与 §5） |

除 `msg` 外，另一个已验证的子命令是 `noctalia plugins lint`（离线校验插件清单，不需要运行中的外壳）。

### 3.4 插件机制（调研项 1 核心）

Noctalia v5 的"插件"是 Luau 脚本 + 静态清单，宿主在进程内加载。要点（官方文档：[plugins/development](https://docs.noctalia.dev/noctalia/v5.6.0/plugins/development/)、[manifest](https://docs.noctalia.dev/noctalia/v5.6.0/plugins/development/manifest/)、[entries](https://docs.noctalia.dev/noctalia/v5.6.0/plugins/development/entries/)、[workflow](https://docs.noctalia.dev/noctalia/v5.6.0/plugins/development/workflow/)）：

**目录结构**（本地开发路径）：

```text
~/.local/share/noctalia/plugins/yunx-desktop/     # 或 $XDG_DATA_HOME/noctalia/plugins/<dir>/
├── plugin.toml          # 清单：id、name、version、plugin_api、entry 表
├── service.luau         # 无 UI 的后台循环
├── panel.luau           # 面板 UI（ui.* 声明式树）
├── widget.luau          # 状态栏小组件
└── translations/en.json # label_key 的翻译（可选但推荐）
```

插件目录名与 `id` 不必相同（目录只是本地存放位置）；对外地址一律用清单里的 `id`。

**清单 `plugin.toml`**（必填：`id`、`name`、`version`、`plugin_api`）：字段语义

| 字段 | 说明 |
| --- | --- |
| `id` | `"<author>/<plugin>"`，全局唯一 |
| `version` | 严格 `MAJOR.MINOR.PATCH`，不允许 prerelease/build 后缀、不允许前导零 |
| `plugin_api` | 正整数，**最低**所需 API 级别；级别累进，宿主用它决定能否启用/是否展示"有新版本" |
| `author`、`license`（缺省 MIT）、`icon`、`description`、`tags`、`deprecated`、`dependencies`（仅元数据，不自动装） | 可选 |

**条目（entry）**——一个插件可以声明多个 UI/服务入口，每个条目都有自己的 `id` 与 `entry = "*.luau"`：

| 表 | 类型 | 说明 |
| --- | --- | --- |
| `[[widget]]` | 状态栏组件 | 用户把它加到 bar，类型写作 `type = "yunx/desktop:status"` |
| `[[panel]]` | 弹出面板 | 由 id 打开；尺寸由宿主按清单 `width`/`height` 决定 |
| `[[desktop_widget]]` | 桌面磁贴 | 声明式 `ui.*` 树 |
| `[[shortcut]]` | 快捷键动作 | 绑定键位后触发 |
| `[[launcher_provider]]` | 启动器结果提供者 | 以某前缀回答查询 |
| `[[layer]]` | layer-shell 表面 | 需要 `plugin_api >= 36`；默认隐藏，用 `noctalia.layer.show(id)` 显示 |
| `[[service]]` | 无界面后台服务 | 常驻循环，为其它条目喂数据（**本项目的主入口**） |

地址语法：`<author>/<plugin>:<entry-id>`。**加载顺序/热重载**：把插件放到数据目录后需在 UI 里"启用一次"；之后编辑 `*.luau` 会热重载，无需重启外壳。同名插件按 **本地数据目录 > 后添加的源 > 官方/社区** 的优先级解析。

**分发**：插件通过"源仓库（source repo）"分发，仓库根放 `catalog.toml`（`[[plugin]]` 表：id/name/version/author/license/icon/description/deprecated/plugin_api/tags/dependencies）。用户侧：

```bash
noctalia msg plugins source add yunx git https://github.com/<org>/<repo>   # 或 path /some/dir
noctalia msg plugins source list
noctalia msg plugins list
```

**设置项 schema**：清单里可声明 `[[setting]]`（插件级，Service/Panel/Widget 都能读）、`[[<entry>.setting]]`；`label_key` 需在 `translations/en.json` 有对应键。`[[layer.setting]]` 不支持。

**插件 API 级别**（`noctalia-docs/src/data/plugin-api/v5.6.0.json`，54 条、级别 3…56）：级别用能力名标注，低级别是基础（3 `api-declaration`、4 `http-stream`、5 `drag-and-drop`），v5.6.0 新增 51 `media-player`、52 `declarative-compositing`、53 `nightlight`、54 `compositor-subscribe`、55 `ring`、56 `notification-actions`。**选级别原则**：只用自己真正需要的最高能力（见 §5.3 的选择理由）。

**离线校验**：`noctalia plugins lint <dir>`（对应 `src/cli/schema_plugins.h`），可在 CI 里跑，无需运行中的外壳——这是打包前必须过的一关。

### 3.5 插件运行期 API（与本项目相关的子集）

官方 [runtime-api](https://docs.noctalia.dev/noctalia/v5.6.0/plugins/development/runtime-api/) 文档（关键行号以 docs 仓库 `main` 为准）：

| API | 语义与约束 |
| --- | --- |
| `noctalia.runStream(cmd, onLine)` | 启动子进程，按行回调 stdout；**插件重载/条目移除/外壳退出时子进程被 kill**（适合长驻数据流） |
| `noctalia.runAsync(cmdOrArgv[, cb])` | 一次性命令；字符串形式走 `/bin/sh -c`；传 argv（需 `direct-argv` 级别）则不经 shell；无回调形式返回 bool，回调形式给 `{exitCode, stdout, stderr, timedOut, ...}` |
| `noctalia.readFile` / `readFileAsync` | 读文本（`readFileAsync` 限 4 MiB、最多 4 个未完成请求） |
| `noctalia.writeFile` / `mkdirAll` / `renameFile` / `removeFile` / `fileExists` / `fileInfo` / `listDir` | 文件操作；`writeFile` 权限 0600 |
| `noctalia.pluginDir()` / `pluginDataDir()` | 插件自身目录 / 私有数据目录（0700，遵循 `NOCTALIA_STATE_HOME`） |
| `noctalia.setUpdateInterval(ms)` + `function update()` | 周期回调（<16 ms 会被钳制）；widget/desktop widget 用这个模式刷新 |
| `noctalia.state` | **进程生命周期**的表，服务重启也保留 → 必须按配置键分区缓存 |
| `noctalia.getConfig(key)` / `getSetting(path)` | 读插件设置（panel 用前者） |
| `noctalia.togglePanel(addr)` / `openSettings()` / `setWallpaper(path)` | 外壳动作 |
| `noctalia.compositor.name` / `.subscribe(cb)` / `.unsubscribe()` | API 54：直接读合成器事件流（niri 支持），无需自己 `spawn` 进程；断线后 1s→30s 退避重连并补发 `("reset", nil)` |
| `noctalia.log(...)` / `getenv` / `commandExists` / `processMatches` / `expandPath` | 杂项 |

**两条硬约束**（决定了 §5 的架构）：

1. **没有 socket API**：Luau 侧没有 `listen`/`connect`/`unix socket`，也没有 HTTP 服务端；`httpStream` 只是**客户端**（API 4 `http-stream`）。外部进程要"推"数据给插件，只能走 `noctalia msg plugin ...`（即 shell 单行协议）。
2. **无沙箱**：文档原话 "Plugins are trusted code, so these helpers are not sandboxed"；`runAsync`/`runStream` 可执行任意命令。所以插件是我们自己的可信代码，可以放心调用 `yunxctl`。

### 3.6 边界：Noctalia **不**提供什么（避免重复造/误配）

| 能力 | Noctalia 侧现状 | 证据 |
| --- | --- | --- |
| XDG Desktop Portal 实现 | **没有**。源码 `grep -rE 'org\.freedesktop\.portal\|xdg-desktop-portal'` 在 `src/` 命中 0 | 源码（noctalia v5.6.0） |
| Secret Service 服务端 | **只做客户端**。`src/dbus/secret/` 只有 `secret_collection_probe.{cpp,h}`；官方要求外部提供者（GNOME Keyring / KWallet / KeePassXC） | [configuration/secret-service](https://docs.noctalia.dev/noctalia/v5.6.0/configuration/secret-service/) |
| 通知服务端 | **有**，`[notification].enable_daemon = true`（默认）时占用 `org.freedesktop.Notifications`；false 时只保留内部 toast | [services/notifications](https://docs.noctalia.dev/noctalia/v5.6.0/services/notifications/) |
| 系统托盘 | **有**（作为 SNI host），在 bar 的 `tray` 组件里，会抢占 `org.kde.StatusNotifierWatcher` | [bar/widgets/tray](https://docs.noctalia.dev/noctalia/v5.6.0/bar/widgets/tray/) |
| 窗口管理 / XWayland | **不做**，属于 niri 与 xwayland-satellite | — |
| 第三方应用的 desktop 文件 / AppStream | **不生成**，由应用自己的 RPM 提供 | — |

这三条边界直接影响集成方案：**通知可以直接用；托盘必须自己发 SNI；portal / Secret 必须依赖 Fedora 的独立守护进程**。

---


## 4. Quickshell 插件规范核查（调研项 2 的前半）

### 4.1 结论：Quickshell 没有公开的插件规范

对 [Quickshell 上游仓库](https://github.com/quickshell-mirror/quickshell)（HEAD `9b0f339`）与 [quickshell.org](https://quickshell.org/) 文档站逐项核查，结论是**不存在**用户所说的那种"QML 插件规范（插件目录 + `manifest.json` + `Qmldir` 声明 panels/services/daemons）"：

| 核查点 | 结果 | 证据 |
| --- | --- | --- |
| 文档站是否有插件页 | **没有**。站点 sitemap 的 `types/` 下只有 `Quickshell.Io/IpcHandler`、`Process`、`Socket`、`SocketServer`、`Quickshell/Singleton` 等普通类型页 | `https://quickshell.org/sitemap.xml`（v0.1.0–v0.3.1 全版本扫描） |
| 是否有插件 API 页 | 探测 `v0.2.1/guide/plugins/`、`v0.3.2/types/Quickshell/Plugin/` 均 **404** | 实测 HTTP 404 |
| 源码里是否有插件 ABI | 只有 `src/core/plugin.hpp` 的内部 `QsEnginePlugin`（引擎内部接口），**不是**第三方插件 ABI | 源码 |
| `src/io/plugin.cpp` | **0 字节**占位文件（CMake 有引用，无实现） | 源码 |
| Qmldir | 是 **Qt QML 模块**的清单格式（`module`、`singleton`、`plugin` 等指令），与"插件清单"不是一回事 | Qt 概念，Quickshell 用它做自定义 QML 模块加载 |

因此**调研项 2 的前提在 Quickshell 侧不成立**：Quickshell 没有"声明 panels/services/daemons 的插件清单"，也没有 `manifest.json`（`manifest` 这个词在 Noctalia v5 里叫 `plugin.toml`）。

### 4.2 Quickshell 的真实扩展面（若将来需要参考）

Quickshell 的扩展方式是"**换一份 QML 配置**"而不是"装插件"：

| 手段 | 说明 | 文档 / 源码 |
| --- | --- | --- |
| QML 配置目录 + `qs -c <name>` | 整套 shell 就是一个 QML 工程（`shell.qml` + 自定义模块），用 `-c` 指定配置名 | [quickshell.org/docs](https://quickshell.org/docs/v0.3.2/) |
| `IpcHandler` | QML 单例，声明 `target` 与若干函数；外部通过 `quickshell ipc call <target> <function> <args...>` 调用 | [IpcHandler 类型页](https://quickshell.org/docs/v0.3.2/v0.3.2/types/Quickshell.Io/IpcHandler/)；CLI 定义见 `src/launch/parsecommand.cpp:203`（`"ipc"` 子命令描述为 "Communicate with other Quickshell instances."） |
| `Socket` / `SocketServer` / `Process` | QML 侧的 socket 客户端/服务端与子进程类型，可自建 IPC | [Socket](https://quickshell.org/docs/v0.3.2/v0.3.2/types/Quickshell.Io/Socket/)、[SocketServer](https://quickshell.org/docs/v0.3.2/v0.3.2/types/Quickshell.Io/SocketServer/)、[Process](https://quickshell.org/docs/v0.3.2/v0.3.2/types/Quickshell.Io/Process/) |
| DBus | Quickshell 内建 DBus 类型，用于 MPRIS/通知等 | `src/dbus/`、文档站 types 页 |

也就是说：**Quickshell 时代的"集成"= 自己写 QML 配置并调用 `quickshell ipc`**；没有第三方插件市场/清单/加载约定。

### 4.3 与 Noctalia 的关系（为什么这一节只用于"排除"）

- Noctalia **v4** 是 Quickshell 配置（用 `qs` / `noctalia-qs` 启动，见 §3.1 FAQ 引文），其"插件"本质上仍是 QML 文件。
- Noctalia **v5** 完全抛弃 Quickshell（原生 C++ + Luau，§3.1）。Fedora 45 仓库只有 v5（§3.2）。
- 所以**不要为 Quickshell 设计任何集成代码**；如果确实要与 QML 外壳交互，唯一可用的通用手段是 `quickshell ipc call`（对端必须是 Quickshell 实例）。本项目的目标平台不会出现 Quickshell 实例。

> 待验证：若某个用户的 Fedora 45 上仍同时装有 Noctalia v4（COPR/手动安装）与 Quickshell，则 v4 与 v5 的托盘/通知所有者会互相抢占（两者都实现 `org.kde.StatusNotifierWatcher` / `org.freedesktop.Notifications`）。验证方法：`busctl --user list | grep -E "StatusNotifierWatcher|Notifications"`，同时启动 v4 与 v5 后观察 owner 变化。结论：**不支持 v4 共存**，文档层面提示用户卸载 v4。

---


## 5. 最小可行方案：让 YunX 与 Noctalia 互通（调研项 2 的产出）

### 5.1 设计约束（全部来自 §3 的代码/文档事实）

1. Shell 对外只有**单行 Unix socket 协议**（`noctalia msg`），位置 `$XDG_RUNTIME_DIR/noctalia-$WAYLAND_DISPLAY.sock`。
2. Luau 插件**没有 socket / server API**，只有 `runAsync`、`runStream`（拉起子进程、按行读 stdout）和文件读写。
3. 插件 API 用 `plugin_api` 门控（当前支持 3…56，§3.4），声明过高会让旧外壳拒绝加载。
4. 插件是**可信代码、无沙箱**，可以直接执行我们自己的 CLI。
5. 宿主只从**用户数据目录**加载本地插件：`localSourceRoot() = FileUtils::dataDir()/plugins`（`src/scripting/plugin_source_paths.cpp:42`），而 `dataDir()` 解析规则是 `$NOCTALIA_DATA_HOME` → `$XDG_DATA_HOME` → `~/.local/share`，末尾追加 `/noctalia`（`lib/util/file_utils.h:385-407`）。**没有发现扫描 `$XDG_DATA_DIRS` 系统目录的代码** → 系统级 `/usr/share/noctalia/plugins` 不会被自动加载（见 §5.7）。

> 待验证：是否还有其它加载入口（如编译期内置插件目录）。验证方法：`strings $(command -v noctalia) | grep -i "share/noctalia"`，以及把同一插件分别放到 `/usr/share/noctalia/plugins` 与 `~/.local/share/noctalia/plugins`，比较 `noctalia msg plugins list` 的输出。

因此最小可行方案是"**CLI 作为唯一集成面 + Luau 插件作为外壳侧展示层**"，不引入新的 IPC 协议。

### 5.2 总体架构

```text
┌──────────────────────────┐
│ YunX（JVM / Compose）     │
│  ① 标准桌面通道           │  org.freedesktop.Notifications / SNI 托盘 / portal / Secret
│  ② yunxctl（随包安装）    │  受控 CLI：status/watch/act
└───────────┬──────────────┘
            │ ③ 拉：Noctalia 插件用 runStream("yunxctl watch") 读 NDJSON/TSV
            │ ④ 推：YunX 用 "noctalia msg plugin ..." 单行推送（面板/widget 即时刷新）
┌───────────▼──────────────┐
│ Noctalia 5.6             │
│  插件 yunx/desktop        │
│   [[service]]  bridge     │← 长驻：runStream + onIpc
│   [[widget]]   status     │← 状态栏显示进度/角标
│   [[panel]]    downloads  │← 点开看队列，按钮回调 yunxctl
└──────────────────────────┘
```

三条通道的分工：

| 通道 | 用途 | 依赖 | 失联时 |
| --- | --- | --- | --- |
| 标准桌面通道（通知/托盘/portal） | 用户可见的提醒、托盘入口、文件选择 | Fedora 独立守护进程（Noctalia 仅提供通知与 SNI 宿主） | 与 Noctalia 是否存在无关 |
| 拉（plugin → `yunxctl`） | 下载进度、队列状态流 | `yunxctl` 可执行 + 插件启用 | `runStream` 被 kill；下次外壳启动/插件重载自动重建 |
| 推（YunX → `noctalia msg`） | 即时刷新面板、触发 toast | `noctalia` 可执行 + socket 存在 | 命令返回非零/无 socket → 降级为轮询 |

### 5.3 `yunxctl` 契约（提案：目前尚不存在，需随移植新增）

> 这一节是**设计提案**，不是既有事实。建议把 CLI 放在应用安装目录并软链到 `/usr/bin/yunxctl`，输出格式必须是"行分隔、字段用 TAB、无换行"的简单格式——因为 Luau 侧没有 JSON 库保证（见下方待验证）。

| 命令 | 输出/行为 |
| --- | --- |
| `yunxctl status --format tsv` | 单行摘要：`state\tqueued\tactive\tpercent\tspeed` |
| `yunxctl watch --format tsv` | 长驻；每行一个事件 `event\tid\ttitle\tpercent\tstate`；收到 SIGTERM/SIGINT 退出；stdout 行缓冲 |
| `yunxctl panel-open` | 让主窗口置前（如 `xdg-activation` 不可用则退化为 `niri msg action focus-window`，§6） |
| `yunxctl notify-test` | 自检：发一条系统通知（§8.1） |

> 待验证：Luau 宿主是否暴露 JSON 编解码（若暴露，可改成 NDJSON，字段更稳）。验证方法：读 `noctalia-docs/src/content/docs/noctalia/v5.6.0/plugins/development/runtime-api.mdx` 的 `noctalia.*` 全表，或写一个 3 行插件调用 `json`/`noctalia.json` 看是否报错。当前文档未见 JSON 助手，故本文按 TSV 设计。

### 5.4 插件清单（`plugin.toml`，完整示例）

```toml
id          = "yunx/desktop"
name        = "YunX Desktop"
version     = "1.0.0"          # 严格 MAJOR.MINOR.PATCH
plugin_api  = 3                # 只用 runStream/runAsync/readFile/state 等基础能力
author      = "YunX"
license     = "MIT"
description = "YunX 下载与传输状态集成"
tags        = ["yunx", "download"]
icon        = "yunx.svg"

# 常驻桥：拉 yunxctl 数据流、接收外部推送
[[service]]
id    = "bridge"
name  = "YunX bridge"
entry = "bridge.luau"

# 状态栏小组件（用户手动加到 bar）
[[widget]]
id    = "status"
name  = "YunX"
entry = "widget.luau"

# 面板：下载队列
[[panel]]
id     = "downloads"
name   = "下载队列"
entry  = "panel.luau"
width  = 420
height = "content"
max_height = 640

# 插件级设置（Service/Panel/Widget 都能读，UI 在 Settings → Plugins）
[[setting]]
key       = "refresh_ms"
type      = "int"
default   = 1000
label_key = "settings.refresh.label"
```

**`plugin_api` 选择理由**：本方案只用到基础能力（`runStream`/`runAsync`/`readFile`/`state`），故取最低可用级别 3，最大化兼容旧外壳；如果后续改用 argv 形式的 `runAsync`（`direct-argv`，级别 4）或解析合成器事件（`compositor-subscribe`，级别 54），**必须同步抬高 `plugin_api`**，否则旧外壳会在运行期报错而不是干净地拒绝加载。

### 5.5 脚本骨架

> 下面的函数名与签名取自官方文档（[entries](https://docs.noctalia.dev/noctalia/v5.6.0/plugins/development/entries/)、[runtime-api](https://docs.noctalia.dev/noctalia/v5.6.0/plugins/development/runtime-api/)）；**脚本导出形式（全局函数 vs 返回 table）与启动时机请以官方 `noctalia/example` 参考插件为准**——这是本方案唯一的实现级不确定点。

`bridge.luau`（服务条目）：

```lua
-- 长驻桥接：pull（yunxctl watch）+ push（onIpc）
local function publish(line)
  noctalia.state["yunx.latest"] = line   -- 进程内共享；service 重启后仍在
end

function onEnable()
  -- 只在用户显式启用时触发；正常启动不会调用，故这里只做一次性探测
  if not noctalia.commandExists("yunxctl") then
    noctalia.log("yunxctl not found")
  end
end

function update()
  -- 兜底轮询；refresh_ms 是 5.4 里的插件级设置
  local ms = noctalia.getConfig("refresh_ms") or 1000
  noctalia.setUpdateInterval(ms)
  noctalia.runAsync("yunxctl status --format tsv", function(r)
    if r.exitCode == 0 then publish(r.stdout) end
  end)
end

function onIpc(event, payload)
  if event == "state" then
    publish(payload)
    return "ok"
  end
  return "error: unknown event"
end

function onExit(signal, reason)
  -- signal: 2=SIGINT 15=SIGTERM 0=其它；reason 需 service-lifecycle 级别
  noctalia.log("bridge exit signal=" .. tostring(signal) .. " reason=" .. tostring(reason))
  -- 需要"活过 VM"的清理用无回调 runAsync（脱离 VM 继续执行）
  noctalia.runAsync("yunxctl bridge-stop")
end
```

`panel.luau`（面板条目）：

```lua
function onOpen(context)
  local line = noctalia.state["yunx.latest"] or ""
  panel.render(ui.column({
    ui.label("YunX 下载队列"),
    ui.progress({ value = 0.42 }),          -- 字段名以 declarative-ui 文档为准
    ui.button({ label = "打开 YunX", onPress = function()
      noctalia.runAsync("yunxctl panel-open")
      panel.close()
    end }),
  }))
end
```

`widget.luau`（状态栏条目）：读 `noctalia.state["yunx.latest"]`，用 `setUpdateInterval`/`update()` 刷新文本或角标；若宿主 `enable_scroll = true`（默认），可绑定 `scroll_up` 手势动作（[bar/actions](https://docs.noctalia.dev/noctalia/v5.6.0/bar/actions/)）。

### 5.6 两条通道的命令行细节

**推（YunX → 外壳）**——官方 [ipc/plugins](https://docs.noctalia.dev/noctalia/v5.6.0/ipc/plugins/) 定义：

```bash
# 语法：plugin <author/plugin:entry> <target[:bar-name]> <event> [payload]
noctalia msg plugin yunx/desktop:bridge all state "42\tdownloading\tfile.zip"
noctalia msg plugin yunx/desktop:status focused:top state "42%"
# 打开面板（surfaces 页）
noctalia msg panel-toggle yunx/desktop:downloads
```

- `target` 取 `focused` | 显示器名（如 `DP-1`）| `all`；服务与无 bar 条目**只匹配 `all`**。带 bar 名的形式是 `focused:default`、`DP-1:top`。
- `payload` 是命令行剩余部分（原样交给 `onIpc(event, payload)`）→ **不能含换行**，因此`payload 用 TAB 分隔字段；含 TAB 的文本要转义**。
- 回复：`ok: dispatched N`；无命中或错误为 `error: ...`。推送进程有启动开销（每次 fork `noctalia`），高频更新应在 `yunxctl` 侧做 100–250 ms 合并。

**拉（插件 → YunX）**：`runStream` 是长驻流，插件重载/条目移除/外壳退出时子进程被 kill（文档明确），因此 `yunxctl watch` 必须能安全重复启动、无残留，并且要假设"随时可能被 SIGTERM"。

### 5.7 分发与安装（RPM 场景的关键结论）

由 5.1 约束 5：宿主**只扫用户数据目录**，所以发行版不能简单地把插件装到 `/usr/share/noctalia/plugins`。

**推荐（方案 A）**：RPM 把插件装到 `/usr/share/yunx/noctalia-plugin/`，然后由**用户级**步骤注册为 "path 源"（源配置持久化在该用户名下 state 目录，见 `pluginSourcesDir() = stateDir()/plugins/sources`）：

```bash
noctalia msg plugins source add yunx path /usr/share/yunx/noctalia-plugin
noctalia msg plugins source list
noctalia msg plugins list
```

注册时机三选一（建议 2）：
1. 应用首启时由 YunX 调 `noctalia msg plugins source add ...`（幂等：先 `source list` 判断）；
2. 提供 `yunx-setup` 用户级 oneshot systemd unit（或 XDG autostart，§10），首启后自动注册；
3. RPM `%post` 里注册 —— **不可行**：`%post` 以 root 运行，不能写用户 state 目录，且无法保证 `noctalia` 在安装时可用。

**不推荐（方案 B）**：把插件复制进 `~/.local/share/noctalia/plugins/`。升级/卸载会留下孤儿文件，且 RPM 的 `%files` 无法管理用户目录。

> 待验证：`plugins source add <name> path <loc>` 的持久化位置与是否要求绝对路径；以及宿主是否会在源码更新后重新扫描 path 源。验证方法：注册后 `grep -r yunx ~/.local/state/noctalia/plugins/sources`（路径见 `pluginSourcesDir()`），重启 Noctalia 后 `noctalia msg plugins list` 是否仍列出插件。

### 5.8 如果一定要 unix socket（备选，不推荐）

Luau 无 socket API，只能借外部工具把 socket 变成"命令行流"：

```lua
-- 需要 socat；连接断开后 runStream 结束，要靠 setUpdateInterval 重启
noctalia.runStream("socat - UNIX-CONNECT:" .. noctalia.getenv("XDG_RUNTIME_DIR") .. "/yunx.sock", onLine)
```

缺陷：单向（回写需另起 `printf | socat` 进程）、无重连语义、socat 输出行缓冲行为需实测、多客户端并发困难。**结论：仅作为调试手段，正式集成坚持 CLI。**

### 5.9 零插件降级路径（Noctalia 未安装或被禁用）

| 能力 | 无插件时的手段 |
| --- | --- |
| 通知 | 直接调 `org.freedesktop.Notifications`（`notify-send` 或 dbus-java，§8.1）；owner 由当前通知守护进程决定（Noctalia 或其它） |
| 托盘 | 发 SNI（`org.kde.StatusNotifierItem`，§8.2）；宿主只有在外壳提供 tray 组件时才显示 |
| 写状态 | 用应用自己的窗口/托盘 tooltip 展示 |
| 下载队列面板 | 应用内自带（不依赖外壳） |

### 5.10 验收清单（移植后逐条执行）

| 步骤 | 命令 | 期望 |
| --- | --- | --- |
| 清单合法 | `noctalia plugins lint /usr/share/yunx/noctalia-plugin` | 退出码 0，无 error |
| 注册源 | `noctalia msg plugins source add yunx path /usr/share/yunx/noctalia-plugin` | 无 error 输出 |
| 启用 | `noctalia msg plugins list` → UI 或 `noctalia msg plugins enable yunx/desktop` | 列表出现 `yunx/desktop` 且 enabled |
| 推 | `noctalia msg plugin yunx/desktop:bridge all state "42\tdownloading\tfile.zip"` | `ok: dispatched 1`；面板/widget 数值变化 |
| 面板 | `noctalia msg panel-toggle yunx/desktop:downloads` | 面板弹出，显示队列 |
| 拉 | 启动 `yunxctl watch --format tsv` 的下载任务 | 状态栏与面板随进度更新；`pkill -f "yunxctl watch"` 后不崩溃 |
| 热重载 | 修改 `bridge.luau` 保存 | 外壳自动重载；旧 `watch` 进程被 kill，新进程启动（`pgrep -af yunxctl`） |
| 生命周期 | 禁用/卸载插件 | `onExit` 收到 `signal=15, reason=disable/uninstall`；无残留进程 |

### 5.11 版本与演进策略

- **插件 API 演进快**（v5.5.0 一次引入 4 个级别、v5.6.0 引入 3 个），且 `plugin_api` 是硬门控 → 把清单版本钉在最小可用级别，并在 CI 里针对每次 Noctalia 大版本跑 `plugins lint`。
- `noctalia.state` 是**进程生命周期**的（service 重启保留）→ 所有缓存键必须带配置维度，设置改变后不可复用旧值；若服务会被宿主整体重启（改设置后），用 `onConfigChanged()` 原地更新，避免重启。
- `runStream` 的进程会在插件重载时被 kill → `yunxctl watch` 必须无状态、可重入。
- Noctalia 升级可能改命令名（`msg` 命令表随版本变）→ 把用到的命令集中在 `yunxctl` 一个文件里，便于 grep 替换。

---


## 6. Niri（调研项 3）

### 6.1 版本、Fedora 包与运行前提

- Fedora 45 仓库版本 **26.04**（[f45 spec](https://src.fedoraproject.org/rpms/niri/raw/f45/f/niri.spec)），上游仓库 [YaLTeR/niri](https://github.com/YaLTeR/niri)（HEAD `cdd93aa`），文档以 [wiki](https://github.com/YaLTeR/niri/wiki) 为准。
- spec 要点：安装 `%{_bindir}/niri`、`niri-session`、`%{_datadir}/wayland-sessions/niri.desktop`、`%{_datadir}/xdg-desktop-portal/niri-portals.conf`、**`%{_userunitdir}/niri.service`**、`niri-shutdown.target`、补全；`Requires: xwayland-satellite >= 0.7`、`Requires: libwayland-server`；`Recommends: xdg-desktop-portal-gnome`、`xdg-desktop-portal-gtk`、`(oo7-portal or gnome-keyring)`；带一个 patch 让 niri 的 portal 配置把 oo7 作为 secret 后端。
- **必须以会话方式启动**才能用 portal / 全局快捷键：[Important-Software](https://github.com/YaLTeR/niri/wiki/Important-Software) 明确要求通过 `niri-session` 或显示管理器启动，"portals require running niri as a session"。手动 `niri` 嵌套在别的合成器里时 portal 不工作。
- 运行环境自检：`niri msg version`、`echo $NIRI_SOCKET`、`systemctl --user status niri`。

### 6.2 IPC：命令、JSON 与原始 socket

官方 [IPC wiki](https://github.com/YaLTeR/niri/wiki/IPC) 的核心约定：

- 有 IPC socket（环境变量 `$NIRI_SOCKET` 指向它）。
- `--json` 把响应打成 JSON：`niri msg --json outputs`。
- 事件流自 **0.1.9** 起提供：`niri msg event-stream`（或 `niri msg --json event-stream`），连接建立时先给完整状态，之后是增量事件；事件枚举文档见 [niri_ipc::Event](https://niri-wm.github.io/niri/niri_ipc/enum.Event.html)。
- **程序化**：连 `$NIRI_SOCKET`，写**一行 JSON 请求 + 换行**（或写完 shutdown 写端），读回**一行 JSON 响应**，响应包在 `{"Ok": ...}` / `{"Err": ...}` 里。wiki 给的验证方法是 `socat STDIO "$NIRI_SOCKET"`。
- 想看真实请求体：`niri msg --print-request action focus-workspace 2` → `{"Action":{"FocusWorkspace":{"reference":{"Index":2}}}}`。
- 升级后若 `niri msg` 报 JSON 解析错误，重启 niri（旧实例与新 CLI 协议不一致）。

CLI 形状（源码 `niri/src/cli.rs`）：`niri msg [--json] <subcommand>`，子命令有 `outputs`、`workspaces`、`windows`、`layers`、`keyboard-layouts`、`focused-output`、`focused-window`、`pick-window`、`pick-color`、`action`、`output`、`event-stream`、`version`、`overview-state`、`casts`、`raw-request`；顶层还有 `validate`、`completions` 等。`--session` 顶层开关用于把环境导入 systemd/DBus（嵌套运行时**不要**加）。

### 6.3 常用子命令与 Action

| 需求 | 命令 | 备注 |
| --- | --- | --- |
| 列出窗口（含 app_id / 工作区 / 焦点） | `niri msg --json windows` | 输出为 `Window` 数组，字段见 §6.6 |
| 当前焦点窗口 | `niri msg --json focused-window` | 无焦点时为 `null` |
| 点选窗口拿 app-id | `niri msg pick-window` | 交互式，最适合调试规则 |
| 列出输出/工作区 | `niri msg --json outputs` / `--json workspaces` | 显示器名用于 Noctalia 的 target（如 `DP-1`） |
| 切焦点 | `niri msg action focus-window --id <id>` | 也可 `focus-window-previous` |
| 关闭窗口 | `niri msg action close-window --id <id>` | — |
| 启动应用 | `niri msg action spawn -- yunx` | `spawn-sh` 可走 shell |
| 切工作区 | `niri msg action focus-workspace 2` | wiki 示例 |
| 订阅事件 | `niri msg --json event-stream` | 首次给全量状态，随后增量 |
| 任意请求 | `niri msg raw-request '<json>'` | 调试/未暴露的命令 |

Action 全集在 `niri/niri-ipc/src/lib.rs` 的 `enum Action` 里，CLI 用 **kebab-case** 变体名（如 `focus-column-left`、`move-window-to-workspace`、`consume-window-into-column`、`set-column-width`、`toggle-windowed-fullscreen`、`move-column-to-monitor-left` 等，覆盖窗口/列/工作区/显示器/尺寸/全屏/截图）。**具体参数名不要猜**：用 `niri msg <sub> --help` 或 `niri msg --print-request <action> ...` 反查。

### 6.4 窗口规则语法（本项目最需要的一节）

官方 [Window Rules](https://github.com/YaLTeR/niri/wiki/Configuration:-Window-Rules) 的匹配语义（原文）：

> "Each window rule can have several `match` and `exclude` directives. In order for the rule to apply, a window needs to match *any* of the `match` directives, and *none* of the `exclude` directives."

> "`title` and `app-id` ... are regular expressions that should match anywhere in the window title and app ID respectively."

要点翻译成可执行规则：

1. **一条 rule 内的多个 `match` = AND（同一窗口须同时满足）**；多条 `match` 指令之间 = OR（满足任一条即命中）；`exclude` 命中即否决。
2. **正则"任意位置匹配"**，不是整串匹配 → 必须自己锚定：`app-id=r#"^com\.yunx\.desktop$"#`。KDL 里建议用 raw string `r#"..."#` 避免转义地狱。
3. app-id 来源见 §6.6；`title`/`app-id` 的 regex 语法是 Rust `regex` crate（[文档](https://docs.rs/regex)）。
4. 部分属性只在**窗口打开时**生效（`open-floating`、`open-on-workspace`、`open-on-output`、`open-focused`、`default-column-width`、`default-window-height`），调整后要重开窗口才看得到效果；其余属性可运行期应用。

典型 KDL 片段：

```kdl
// YunX 主窗口：固定尺寸、浮动、开在指定工作区
window-rule {
    match app-id=r#"^com-yunx-app-MainKt$"#
    open-floating true
    open-on-workspace "yunx"
    default-column-width { fixed 1280; }
    default-window-height { fixed 820; }
}

// 所有 Java 窗口（XWayland）先观察，不自动浮动
window-rule {
    match title=r#"^YunX"#
    open-focused false
}
```

> 上面 `com-yunx-app-MainKt` 是**占位符**：真实 app-id 是 JVM 主类名的点号替换为连字符，见 §7.5；必须用 `niri msg pick-window` 实测后填。

另有两条与本项目直接相关的规则（Noctalia 官方 niri 配置页 [compositor-settings/niri](https://docs.noctalia.dev/noctalia/v5.6.0/compositor-settings/niri/) 给出，可直接抄）：

```kdl
// Noctalia 窗口圆角 + 裁剪
window-rule {
    geometry-corner-radius 20
    clip-to-geometry true
}

// Noctalia 自己的浮动窗口（设置面板等）
window-rule {
    match app-id="dev.noctalia.Noctalia"
    open-floating true
    default-column-width { fixed 1080; }
    default-window-height { fixed 920; }
}

// 让 Noctalia 的 backdrop 层进入 backdrop
layer-rule {
    match namespace="^noctalia-backdrop"
    place-within-backdrop true
}
```

### 6.5 其它与本项目相关的 niri 配置

| 配置 | 作用 | 出处 |
| --- | --- | --- |
| `spawn-at-startup "noctalia"` | 会话启动即拉起外壳 | Noctalia niri 配置页 |
| `spawn-at-startup "yunx"` / `spawn-sh-at-startup` | 拉起应用（也可用 XDG autostart，§10） | [Configuration: Miscellaneous](https://github.com/YaLTeR/niri/wiki/Configuration:-Miscellaneous) |
| `prefer-no-csd` | 让客户端画自己的标题栏/装饰（Compose 自绘窗口适用） | 同上 |
| `debug { honor-xdg-activation-with-invalid-serial }` | 修某些 xdg-activation 不生效的应用（Noctalia 配置页要求） | Noctalia niri 配置页 |
| `screenshot-path` | 截图保存位置（配合 Noctalia 截图命令） | 同上 |
| `environment { ... }` | 会话级环境变量；**不要**全局设 `GDK_BACKEND` | [Important-Software](https://github.com/YaLTeR/niri/wiki/Important-Software) |

键盘绑定里可直接调用 IPC：`binds { Mod+Space { spawn-sh "noctalia msg panel-toggle yunx/desktop:downloads"; } }`（Noctalia 配置页示例同样是 `spawn-sh "noctalia msg ..."`）。

### 6.6 app-id 从哪里来（决定规则能否命中）

`niri msg --json windows` 返回的 `Window` 结构（`niri-ipc/src/lib.rs`）：

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | u64 | 窗口存活期唯一；**文档明确"不要假设递增或从 1 开始"** |
| `title` | Option<String> | 标题 |
| `app_id` | Option<String> | 应用 ID（Wayland 客户端自报；X11 客户端由 xwayland-satellite 从 WM_CLASS 转换） |
| `pid` | Option<i32> | 创建 Wayland 连接的进程（portal 窗口可能为 `None`） |
| `workspace_id` | Option<u64> | 所在工作区 |
| `is_focused` / `is_floating` / `is_urgent` | bool | 状态 |
| `layout` | WindowLayout | 位置/尺寸相关 |
| `focus_timestamp` | Option<Timestamp> | 最近聚焦时间（供 alt-tab 类切换器） |

获取 app-id 的手段（按可靠性排序）：

1. `niri msg pick-window`（交互点选，输出含 app_id）；
2. `niri msg --json windows` + `jq` 过滤；
3. X11 应用：`xprop WM_CLASS` / `xdotool getwindowclassname`（拿到的是 WM_CLASS 的 instance/class 两段，app-id 取 **class** 段，见 §7.3）；
4. 运行期重命名：`xdotool set_window --class <name>`，xwayland-satellite 会把变更同步到 app-id（代码级已确认，§7.3），可作为修正 app-id 的补救手段。

### 6.7 列出/切换/激活窗口的最小实现

```bash
# 1) 找自己：按 pid 过滤（pid 来自 yunxctl 自报或 ps）
niri msg --json windows | jq '.[] | select(.pid == 12345)'

# 2) 激活（从托盘/通知点击时）
niri msg action focus-window --id "$(niri msg --json windows | jq -r '.[] | select(.app_id=="com-yunx-app-MainKt") | .id' | head -1)"

# 3) 关闭（退出前）
niri msg action close-window --id 42

# 4) 节目：把窗口挪到工作区
niri msg action move-window-to-workspace --window-id 42 --workspace 2   # 参数名以 --print-request 反查为准
```

在 4) 这类不确定参数名的地方，先 `niri msg --print-request action move-window-to-workspace --window-id 42 --workspace 2` 看它是否解析成功（失败会报错并提示 usage）。

> 待验证：`niri msg action focus-window --id` 之外的参数拼写（`--window-id` 还是位置参数）、以及 `focus-window` 对已在其它工作区的窗口是否会切工作区。验证方法：在 Fedora 45 上逐条执行 `niri msg action <name> --help`；或读 `niri/niri-ipc/src/lib.rs` 里 `Action` 变体的字段名（与 CLI 的 kebab-case 一一对应）。

---


## 7. XWayland / xwayland-satellite / JVM 渲染路径（调研项 4）

### 7.1 niri 自带 XWayland 集成，Fedora 依赖链已闭合

[Xwayland wiki](https://github.com/YaLTeR/niri/wiki/Xwayland) 的要点：

- 自 niri **25.08** 起，只要 `xwayland-satellite >= 0.7` 在 `$PATH` 里，niri 会**自动集成**：懒启动 satellite、创建 X11 socket、为 `spawn-at-startup`/`spawn` 拉起的子进程导出 `DISPLAY`。
- Fedora 的 `niri` 包 `Requires: xwayland-satellite >= 0.7`，而 `xwayland-satellite` 又 `Requires: xorg-x11-server-Xwayland`（f45 分别为 0.8.3 / 仓库内 Xwayland）→ **`dnf install niri` 即得到完整 X11 兼容层，无需手工配置**。
- 验证手段：`journalctl --user-unit=niri -b | grep 'listening on X11 socket'`；会话内 `echo $DISPLAY`；手动跑外部 X11 应用用 `env DISPLAY=:0 <app>`。
- 剪贴板：X11 与 Wayland 剪贴板不共享，wiki 给的桥接示例是 `env DISPLAY=:0 xsel -ob | wl-copy`。

对本项目的含义：**Compose/Skiko 的 X11 后端只要跑在 niri 会话里就能显示**（niri 自动带 XWayland）；不需要用户手工启动 `Xwayland`。

### 7.2 satellite 如何把 X11 窗口变成 Wayland 窗口（机制已代码确认）

xwayland-satellite（HEAD `6f6b617`）的关键链路：

1. 读取 X11 窗口的 `ATOM_WM_CLASS`（最多 256 字节），取其中的 **class 字段**（不是 instance）作为 Wayland `app_id`：`src/xstate/mod.rs` 中 `ATOM_WM_CLASS` 处理与 `get_wm_class(window)`。
2. **支持运行期重命名**：收到 WM_CLASS 的 `PropertyNotify` 后重新读取 class，调用 `server_state.set_win_class(window, class)`；`set_win_class` 更新内部 `win.attrs.class`，并对 `SurfaceRole::Toplevel` 执行 `data.toplevel.set_app_id(class)`（`src/server/mod.rs`）。
   → 即：`xdotool set_window --class <new>` 之后，niri 看到的 app-id 会跟着变（**代码级确认**，实机行为待验证，见 §7.6）。

引用位置（GitHub，行号可能随 HEAD 漂移，以函数名搜索为准）：
- [`src/xstate/mod.rs`（WM_CLASS 读取）](https://github.com/Supreeeme/xwayland-satellite/blob/main/src/xstate/mod.rs)
- [`src/server/mod.rs`（`set_win_class`）](https://github.com/Supreeeme/xwayland-satellite/blob/main/src/server/mod.rs)

### 7.3 JVM 现状：JDK 主线没有 Wayland 后端

- **OpenJDK 主线**（HEAD `9d2c436a`，sparse clone 检查）：`src/java.desktop/unix/classes/sun/awt/` 只有 X11 系列与 `XToolkit`；`src/java.desktop/share/classes/sun/awt/` 下**没有** `wl` 包。即标准 OpenJDK 在 Linux 上**只有 X11 AWT**，Wayland 下必须经 XWayland。
- **JetBrains Runtime（JBR）例外**：JBR 带 Wayland AWT toolkit，启动参数 `-Dawt.toolkit.name=WLToolkit`。niri wiki [Application-Issues](https://github.com/YaLTeR/niri/wiki/Application-Issues) 明确以此让 JetBrains IDE 走 Wayland（并注明需要 JetBrains Runtime、默认 JDK 不行）。
- Fedora 仓库的 `java-17-openjdk`/`java-21-openjdk` 都是主线 OpenJDK → **默认就是 X11**。

### 7.4 Skiko / Compose：Linux 渲染路径写死 X11 + GLX

Skiko（HEAD `1728d87`，即 Compose 1.7.3 所用 1.7.3 线的后继版本，最新发布 0.156.1）的 Linux AWT 后端源码：

| 文件 | 证据 |
| --- | --- |
| `skiko/skiko-platform/src/awtMain/cpp/linux/display.cc` | 引入 `<GL/glx.h>`（GLX，X11 专用） |
| `.../linux/renderer.cc` | 引入 `<X11/Xlib.h>`，使用 `GLXContext` |
| 全仓库 grep `wayland` | 最新 master 仅 `FramePacing.cc` 出现该词 → **没有原生 Wayland 的 SkiaLayer 实现** |

Maven Central 上 Compose Multiplatform 最新为 **1.13.0**（本项目用 1.7.3）；两者在 Linux 桌面上的渲染路径相同（X11/GLX），因此**升级 Compose 不会带来 Wayland 支持**。

| 组合 | 渲染路径 | 能否在纯 Wayland 下工作 |
| --- | --- | --- |
| 主线 JDK + Compose/Skiko（默认） | X11 + GLX → XWayland | 可以（经 xwayland-satellite） |
| JBR + `-Dawt.toolkit.name=WLToolkit` + Compose/Skiko | AWT 走 Wayland，但 Skiko 的 Layer 仍是 X11/GLX 实现 | **大概率不行**（待验证） |
| 主线 JDK + 未来 Compose（若 Skiko 加 Wayland 后端） | 原生 Wayland | 目前不存在，无时间表 |

### 7.5 app-id 从哪来：JVM 的 WM_CLASS 推导规则（已代码确认）

OpenJDK 的 X11 AWT 会把 **JVM 主类名**转成 WM_CLASS：

- `sun.awt.X11.XToolkit` 类里维护 `awtAppClassName`，来源是主类的类名，经 `getCorrectXIDString(...)` 转换，规则是 `name.replace('.', '-')`；取不到时回退为字符串 `"AWT"`。
- `sun.awt.X11.XWindow#getWMClass()` 返回 `{instance, class}` 两段（class = 上述转换后的名字）。
- `sun.awt.X11.XBaseWindow#setWMClass(String[])` 负责写 `WM_CLASS`，但它是**包内可见**方法，**没有公开的 AWT 属性/系统属性**可用于设置 `WM_CLASS`。

因此 **YunX 的 app-id 由"启动时的主类名"决定**，形如：

| 主类 | 推导的 class（app-id） |
| --- | --- |
| `com.yunx.app.MainKt` | `com-yunx-app-MainKt` |
| `com.yunx.Main` | `com-yunx-Main` |
| 取不到主类 | `AWT` |

> 待验证：jpackage 生成的 launcher 实际传给 JVM 的主类（Gradle `mainClass` 设置）与最终 WM_CLASS 字符串。验证方法：运行应用后 `xprop WM_CLASS`（应输出 `"instance", "class"` 两段，取第二段）；以及 `niri msg --json windows | jq '.[] | {id,app_id}'`。可同时用 `xdotool getwindowclassname <win>` 交叉验证。

**三条干预路径**（按推荐度排序）：

| 路径 | 做法 | 优点 | 风险/成本 |
| --- | --- | --- | --- |
| A. 规则匹配推导值 | 在 niri 里用 `match app-id=r#"^com-yunx-app-MainKt$"#` 写规则 | 零代码改动、最稳 | app-id 与主类绑定；改主类名会失效（但可接受） |
| B. 运行期重设 WM_CLASS | 启动脚本里 `xdotool set_window --class com.yunx.desktop <win>`（窗口 map 后执行） | app-id 可控、可读性好 | 需 `xdotool`；时序敏感；satellite 的 `PropertyNotify` 实时重打标已代码确认但实机未验证（§7.6） |
| C. JBR + WLToolkit | 换 JetBrains Runtime，加 `-Dawt.toolkit.name=WLToolkit` | 可能彻底摆脱 XWayland | Skiko 无 Wayland 实现，Compose 大概率黑屏/崩溃；JBR 非 Fedora 官方包（需打包/自带） |

其余已知坑：

- 某些 Java 应用在 xwayland-satellite 下显示空白窗口（wiki 例子 Ghidra），修法是环境变量 `_JAVA_AWT_WM_NONREPARENTING=1`（[Application-Issues](https://github.com/YaLTeR/niri/wiki/Application-Issues)）。
- **不要**全局设置 `GDK_BACKEND`（Important-Software 明确警告，会连带影响其它 GTK 应用）；只在本应用启动脚本里按需设置。

### 7.6 建议决策与验证实验

**短期（移植第一版）**：走路径 A + XWayland：

1. 默认启动走 XWayland（对用户透明，niri 自动拉起 satellite）；
2. 用 `niri msg pick-window` 实测 app-id，写成 niri 规则（§6.4）；
3. 若出现空白窗口再加 `_JAVA_AWT_WM_NONREPARENTING=1`；
4. 桌面文件里补 `StartupWMClass=<实测 app-id>`（Fedora/GNOME 分组用；niri 不吃这个键，§8.6）。

**中期（可选 spike）**：路径 C 做一次 2 天的可行性实验，判断 JBR+WLToolkit 能否渲染 Compose；若失败，记录结论等 Compose/Skiko 上游。

**验证实验清单（Fedora 45 上执行）**：

```bash
# 1) 应用启动后：拿到 WM_CLASS 两段
xprop WM_CLASS            # 点选窗口，输出 WM_CLASS(STRING) = "instance", "class"
# 2) niri 眼中的 app-id
niri msg --json windows | jq -r '.[] | select(.app_id != null) | "\(.id)\t\(.app_id)\t\(.title)"'
# 3) 运行期重命名并观察（路径 B 的可行性）
xdotool search --name "YunX" | head -1        # 拿 window id
xdotool set_window --class com.yunx.desktop <id>
sleep 0.5; niri msg --json windows | jq -r '.[] | select(.app_id=="com.yunx.desktop") | .id'
# 4) JBR 实验（路径 C）
JAVA_HOME=/path/to/jbr /path/to/jbr/bin/java -Dawt.toolkit.name=WLToolkit -jar yunx.jar
```

> 待验证（D 级，本文最重要的实机未知项）：① 真实 app-id 字符串；② `xdotool set_window --class` 在 0.8.3 上是否即时反映到 niri app-id（代码支持，但需实测时序）；③ JBR+WLToolkit 下 Compose 是否可渲染；④ `xdotool`/`jq` 在 Fedora 45 仓库可用性（`dnf repoquery -q xdotool jq`）。验证方法即上面 4 条命令 + `sudo dnf install xdotool jq`。

---


## 8. 标准 Linux 桌面集成（调研项 5）

这一节的共同结论：**这五项都应该走标准协议，而不是绑死 Noctalia**。Noctalia 只提供"通知服务端"和"SNI 宿主"两个角色；portal 与 Secret 完全依赖 Fedora 的独立守护进程。

### 8.1 通知（org.freedesktop.Notifications）

规范：[notification-spec](https://specifications.freedesktop.org/notification-spec/latest/)。D-Bus 服务名 `org.freedesktop.Notifications`，对象路径 `/org/freedesktop/Notifications`，核心方法 `Notify(app_name, replaces_id, app_icon, summary, body, actions, hints, expire_timeout)` 返回通知 id；另有 `GetCapabilities`、`GetServerInformation`、`CloseNotification`，以及 `NotificationClosed`/`ActionInvoked` 信号。`hints` 里的 `urgency`（0/1/2）与 `category` 是最常被外壳利用的两个。

**Noctalia 侧**（[services/notifications](https://docs.noctalia.dev/noctalia/v5.6.0/services/notifications/)）：

- `[notification].enable_daemon = true`（默认）时由 Noctalia 占用 `org.freedesktop.Notifications`；文档原文："when false, don't claim org.freedesktop.Notifications; internal toasts still work"。
- 可配置项（同一页）：`position = "top_right"`、`layer`、`width`（默认 360）、`scale`、`show_app_name`、`show_actions`、`show_progress_bar`、`bypass_dnd`、`play_sound`、`colorize_icons`、`follow_focused_output`、`offset_x/y`、`monitors`、`newest_on_edge`，以及按 app/urgency 的过滤与免打扰。
- 历史记录加密存储在状态目录（`notification_history.enc`，0600/0700 权限）。
- 外壳侧另有 CLI：`noctalia msg notification-show <summary> [body]`（支持 JSON 形式，§3.3）与 `notification-dnd-*`。**这是"Noctalia 内建 toast"通道，不携带应用身份**；正式的应用通知应走标准 D-Bus，让外壳展示 app_name/icon/actions。

**冲突规则（重要）**：`org.freedesktop.Notifications` 同时只能有一个 owner（D-Bus 名字是 unique）。因此：

| 环境 | 做法 |
| --- | --- |
| Noctalia（默认 `enable_daemon=true`） | **不要**再装/启动 mako、dunst、swaync（会互抢，先启动者赢） |
| 用户把 `enable_daemon=false` | 必须另有一个守护进程（niri wiki 建议 mako 可用），否则通知被丢弃 |

**JVM 侧两条实现路线**：

| 路线 | 依赖 | 适用 |
| --- | --- | --- |
| 调 `notify-send`（libnotify 包提供，f45 spec `%{_bindir}/notify-send`） | `libnotify` | 最省事，丢失 actions/replaces_id 控制 |
| dbus-java 直接调 `Notify` | `com.github.hypfvieh:dbus-java-core`（Maven Central 最新 5.2.2）+ `dbus-java-transport-jnr-unixsocket` | 需要 replaces_id（进度更新）、actions 回调、精确 urgency |

> 待验证：Noctalia 通知是否把 `hints` 里的进度字段渲染成进度条（配置虽有 `show_progress_bar`，但规范未定义通用进度 hint）。验证方法：用 dbus-java 发一条带 `progress-value` hint 的通知，观察 Noctalia 是否画进度条；或 grep Noctalia 源码 `src/notification/` 里的 hint 解析。

### 8.2 系统托盘：StatusNotifierItem + DBusMenu

规范：[StatusNotifierItem](https://www.freedesktop.org/wiki/Specifications/StatusNotifierItem/)（KDE 主导的 SNI 协议）、[菜单规范](https://specifications.freedesktop.org/menu-spec/latest/)。SNI 的生态事实标准：应用向 `org.kde.StatusNotifierWatcher` 注册一个 bus name，watcher 把图标放进托盘；右键菜单用 `com.canonical.dbusmenu` 接口（`GetLayout`/`GetGroupProperties`/`Event`/`AboutToShow`）。

**本栈的现实**：

- niri **没有**托盘实现：在 `niri/src` 与 `niri-ipc/src` 里 grep `statusnotifier`/**tray** 命中 0。→ 纯 niri 会话里没有托盘。
- Noctalia 的 bar `tray` 组件**就是 SNI host**（[bar/widgets/tray](https://docs.noctalia.dev/noctalia/v5.6.0/bar/widgets/tray/)）：文档说明它 "Shows StatusNotifierItem system tray icons"，并会占用 `org.kde.StatusNotifierWatcher`（watcher 退出时接管、重新发现已有 item）。可调项：`drawer`（默认 false）、`peek`、`glyph_position`、`hide_passive`（默认 true）、`colorize_icons`。
- 因此 **YunX 要出现在托盘里：必须自己发 SNI，宿主由 Noctalia 提供**；如果用户没启用 tray 组件，就没有托盘可见（降级见下）。

**JVM 实现步骤**（dbus-java 5.x）：

1. 申请 bus name `org.kde.StatusNotifierItem-<pid>-<n>`；
2. 在 `/StatusNotifierItem` 上实现属性：`Category`、`Id`、`Title`、`Status`（Active/Passive）、`IconName`（走主题图标名）或 `IconPixmap`（ARGB32 数组）、`ToolTip`、`Menu`（DBusMenu 对象路径）；
3. 在 `/MenuBar` 上实现 `com.canonical.dbusmenu`（至少 `GetLayout`、`Event`、`AboutToShow`）；
4. 调 `org.kde.StatusNotifierWatcher.RegisterStatusNotifierItem(<bus name 或 object path>)` 完成注册；
5. 图标：优先 `IconName`（装到 hicolor 主题，§8.6），避免每次传位图；`hide_passive` 默认 true 意味着 Passive 状态的图标会被收起 —— **托盘常驻应设 `Status=Active`**。

**降级**（无 SNI host / 用户关闭 tray）：把"最小化到托盘"改为"应用自留 + 通知提示"，并在设置里允许用户关闭托盘集成。

> 待验证：`com.canonical.dbusmenu` 的独立规范页 URL（freedesktop wiki 上以 "DBusMenu" 为名，本文未成功定位到权威链接）；Noctalia tray 对 DBusMenu 的完整支持程度（左键 Activate、中键 SecondaryActivate、滚轮）。验证方法：实现上述 5 步后用 `busctl --user tree org.kde.StatusNotifierWatcher` 与 Noctalia 托盘交互，逐项点按。

### 8.3 XDG Desktop Portal

文档：[flatpak.github.io/xdg-desktop-portal](https://flatpak.github.io/xdg-desktop-portal/docs/)。它是应用访问"文件选择、打开 URI、截屏、全局快捷键、Secret"等的统一入口，后端由桌面提供。

**niri 的要求与配置**（[Important-Software](https://github.com/YaLTeR/niri/wiki/Important-Software)）：

- **必须把 niri 作为会话启动**（`niri-session` 或 DM），否则 portal 不工作。
- 需要 `xdg-desktop-portal` + 至少一个 impl 后端；niri 官方推荐 `xdg-desktop-portal-gtk`（默认 fallback）与 `xdg-desktop-portal-gnome`（screencast 等）。
- Fedora 的 `niri` 包已安装 `%{_datadir}/xdg-desktop-portal/niri-portals.conf`，内容（上游 `resources/niri-portals.conf`）：

```ini
[preferred]
default=gnome;gtk;
org.freedesktop.impl.portal.Access=gtk;
org.freedesktop.impl.portal.Notification=gtk;
org.freedesktop.impl.portal.Secret=oo7-portal;gnome-keyring;
```

- 已知坑（wiki 原文警告）：装了 `xdg-desktop-portal-gnome` 后，**FileChooser 从 47.0 起默认用 nautilus**；若要 GTK 风格文件选择，需要在 `niri-portals.conf` 里加 `org.freedesktop.impl.portal.FileChooser=gtk;`。
- 另需 polkit 认证代理（Fedora 上 polkit 代理 unit 要加 `After=graphical-session.target` 的 drop-in，wiki 有说明）。

**Noctalia 不做 portal**：源码 grep `org.freedesktop.portal` / `xdg-desktop-portal` 在 `src/` 命中 0（§3.6）。→ 不能指望外壳提供文件选择器。

**JVM 侧**：

- 使用 portal 需要 D-Bus 调 `org.freedesktop.portal.Desktop`（`/org/freedesktop/portal/desktop`），FileChooser 的 `OpenFile` 是**异步 + 请求对象 + Response 信号**模型，dbus-java 可做但代码量不小。
- 更轻的替代：AWT `FileDialog`（X11 后端下由 JDK 自带实现）——**是否走 portal 未知**；或让用户用应用内自绘选择器。
- 打开外部链接：`org.freedesktop.portal.OpenURI` 或直接 `xdg-open`（两者在 niri 会话里都可用；`xdg-open` 属于 `xdg-utils`）。

验证 portal 是否就绪：

```bash
busctl --user list | grep -i portal
gdbus introspect --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop
```

> 待验证：JDK 17 的 `FileDialog` 在 XWayland 下是否经 portal、以及 `xdg-desktop-portal-gtk` 的文件选择器在 niri 里是否正常工作。验证方法：运行应用点"打开文件"，同时 `journalctl --user -u xdg-desktop-portal -f` 观察是否有 `FileChooser` 请求；或 `gdbus` 手动调一次。

### 8.4 Secret Service（org.freedesktop.secrets）

规范：[secret-service](https://specifications.freedesktop.org/secret-service/latest/)。应用通过 `org.freedesktop.secrets` 存取加密凭据（login keyring、collection、item）。

**Noctalia 只做客户端**：源码 `src/dbus/secret/` 只有 `secret_collection_probe.{cpp,h}`（探测集合用），没有实现服务端；官方 [configuration/secret-service](https://docs.noctalia.dev/noctalia/v5.6.0/configuration/secret-service/) 明确要求外部提供者（GNOME Keyring / KWallet / KeePassXC）。

**Fedora 45 上谁是提供者**：

| 候选 | 状态 | 证据 |
| --- | --- | --- |
| `gnome-keyring` | **在仓库里**，f45 spec 存在；提供 `org.freedesktop.secrets` | [f45 spec](https://src.fedoraproject.org/rpms/gnome-keyring/raw/f45/f/gnome-keyring.spec) |
| `oo7-portal` | **不在 Fedora dist-git**（`rpms/oo7-portal` 与 packages.fedoraproject.org 页面均 404） | 实测 404；niri spec 的 `Recommends: (oo7-portal or gnome-keyring)` 因此在 Fedora 上解析到 gnome-keyring |

→ niri 的 `niri-portals.conf` 虽然写了 `Secret=oo7-portal;gnome-keyring;`，Fedora 上实际生效的是 **gnome-keyring**。

**已知坑**（Noctalia 文档列出）：GNOME Keyring 的 Login keyring 在非 GNOME 会话里可能**未解锁**（PAM 集成缺失），首次写入会弹解锁框或无响应；KeePassXC 需要开启 "Secret Service integration"；不同提供者的 collection 语义不同。

**JVM 侧三条路线**：

| 路线 | 做法 | 评价 |
| --- | --- | --- |
| 调 `secret-tool` CLI | `secret-tool store/lookup`（libsecret 包提供，f45 spec `%{_bindir}/secret-tool`） | **最省事、最稳**；但明文经 fork/文件描述符，需注意不要进日志 |
| dbus-java 实现 Secret Service 客户端 | 自行实现 DH 会话、`CreateCollection`/`SearchItems`/`GetSecret` | 代码量大，协议细节多，不推荐首版 |
| libsecret JNI/JNA | 绑定 `libsecret-1.so` | 需要额外 native 打包；Fedora 有 `libsecret` 运行库 |

> 待验证：`oo7-portal` 是否为 COPR 专供（若是，则 Fedora 用户装了 COPR 后 niri 的 portal 配置会优先选它）；`secret-tool` 在 gnome-keyring 未解锁时的错误表现。验证方法：`dnf repoquery -q --available oo7-portal`（应无结果）、`secret-tool store --label test foo bar` 观察是否弹解锁。

另外：XDG portal 还有一个 `org.freedesktop.portal.Secret` 接口，用于给应用取"应用级加密密钥"（配合自身数据库加密）。若要用，需要 `xdg-desktop-portal` 与支持该接口的后端（gnome-keyring 提供）。这属于进阶，首版可以不用。

### 8.5 XDG Base Directory

规范：[basedir-spec](https://specifications.freedesktop.org/basedir-spec/latest/)。要点：

| 变量 | 用途 | 缺省 |
| --- | --- | --- |
| `$XDG_DATA_HOME` | 用户数据（数据库、资源） | `~/.local/share` |
| `$XDG_CONFIG_HOME` | 配置 | `~/.config` |
| `$XDG_STATE_HOME` | 可重建的状态（窗口位置、最近记录） | `~/.local/state` |
| `$XDG_CACHE_HOME` | 缓存（可随时删） | `~/.cache` |
| `$XDG_RUNTIME_DIR` | socket、临时文件（重启即失） | 由 systemd-logind 提供 |
| `$XDG_DATA_DIRS` | 系统级数据目录（只读扫描） | `/usr/local/share:/usr/share` |

**JVM 没有自动支持**：JDK/Compose 不会替你读这些变量，必须应用自己实现路径解析（这与 Windows 上 `%APPDATA%` 的现有逻辑要一并改造）。建议映射：

```text
配置   $XDG_CONFIG_HOME/yunx/        (config.json, 用户偏好)
数据   $XDG_DATA_HOME/yunx/          (SQLite、下载元数据)
状态   $XDG_STATE_HOME/yunx/         (窗口几何、最近会话)
缓存   $XDG_CACHE_HOME/yunx/         (缩略图、临时解压)
socket $XDG_RUNTIME_DIR/yunx/        (若 yunxctl 需要本地 socket)
```

注意事项：

- **不要**写 `$XDG_DATA_HOME/noctalia/`（那是外壳自己的数据目录，插件之外不该碰）；插件自己的数据用 `noctalia.pluginDataDir()`（§3.5）。
- `$XDG_RUNTIME_DIR` 里的 socket 必须 0600/0700 权限；Noctalia 的 IPC socket 同样依赖它。
- 迁移：首启时若检测到旧路径（Windows 风格或 `~/.yunx`），做一次幂等导入。

### 8.6 Desktop Entry / AppStream / 图标

这三项决定"应用在开始菜单、任务栏、软件中心里长什么样"，是 RPM 打包的必备件（§9 会给出文件模板）。

**Desktop Entry**（[recognized keys](https://specifications.freedesktop.org/desktop-entry-spec/latest/recognized-keys.html)）：必需 `Type=Application`、`Name`、`Exec`、`Icon`；建议 `Comment`、`Categories`、`Terminal=false`、`StartupNotify=true`。**`StartupWMClass`**：告诉 shell "这个窗口属于这个 launcher"，用于任务栏分组/图标匹配。niri 不使用它，但 GNOME/KDE 等会；**jpackage 生成的 desktop 文件里没有这个键**（§9.2），必须手工补上，值就是 §7.5 实测的 WM_CLASS class 段。

**图标**（[icon-theme-spec](https://specifications.freedesktop.org/icon-theme-spec/latest/)）：装到 `/usr/share/icons/hicolor/<size>x<size>/apps/yunx.png` 与 `.../scalable/apps/yunx.svg`，文件名即 `Icon=` 的值（不带扩展名）；安装后用 `gtk-update-icon-cache -f -t /usr/share/icons/hicolor`（打包脚本里做）。

**AppStream metainfo**：Fedora 打包规范（[AppData 指南](https://docs.fedoraproject.org/en-US/packaging-guidelines/AppData/)）要求：

> "If a package contains a GUI application, then it SHOULD install a `.metainfo.xml` file into `%{_metainfodir}`."

`%{_metainfodir}` 即 `/usr/share/metainfo`。元数据格式见 [AppStream 文档](https://www.freedesktop.org/software/appstream/docs/chap-Metadata.html)；必填 `<id>`（建议反向域名，如 `com.yunx.desktop`）、`<name>`、`<summary>`、`<description>`、`<launchable type="desktop-id">yunx.desktop</launchable>`、`<url>`、`<releases>`。校验工具 `appstreamcli validate`（Fedora `appstream` 包提供，spec 含 `%{_bindir}/appstreamcli`）。

示例 desktop 文件（与 §9.3 的 spec 配套）：

```ini
[Desktop Entry]
Type=Application
Name=YunX
Comment=YunX 桌面客户端
Exec=/usr/bin/yunx
Icon=yunx
Terminal=false
Categories=Network;FileTransfer;
StartupNotify=true
StartupWMClass=com-yunx-app-MainKt
```

> 待验证：`desktop-file-validate` 的包名与是否默认安装（`dnf provides desktop-file-validate`）；`gtk-update-icon-cache` 在 Fedora 45 上是否仍需要手动调用（GTK3/4 的缓存策略有变化）。验证方法：`dnf provides '*/desktop-file-validate'`、`dnf repoquery -q --whatprovides appstreamcli`，以及查看 GTK 包的 scriptlets。

### 8.7 小结：哪些必须、哪些可选

| 能力 | 优先级 | 实现 |
| --- | --- | --- |
| 通知 | **必须** | D-Bus `org.freedesktop.Notifications`（本栈 owner：Noctalia） |
| Desktop Entry + 图标 | **必须** | RPM 的 `%files`（§9.3） |
| AppStream metainfo | 强烈建议（Fedora 规范 SHOULD） | RPM 的 `%files` + `appstreamcli validate` |
| 托盘 SNI | 建议（有托盘才需要） | dbus-java + Noctalia tray 组件（§8.2） |
| FileChooser portal | 建议 | 系统 portal（`-gtk`/`-gnome`），或应用内选择器 |
| Secret Service | 可选 | `secret-tool`，或自带加密文件 |
| XDG Base Directory | **必须** | 应用内路径解析改造 |
| Noctalia 插件 | 可选（增值） | §5 |

---


## 9. Fedora RPM 打包（调研项 6）

### 9.1 两条路线的取舍

| | 方案 A：`jpackage --type rpm` | 方案 B：jpackage app-image + 手写 spec（推荐） |
| --- | --- | --- |
| 产出 | 直接得到 .rpm | 先 app-image，再 `rpmbuild` |
| 桌面文件/图标 | 安装时由 `%post` 调 `xdg-utils` 注册，**不在 `%files` 里** | 由 `%files` 明确管理，可审计/可卸载 |
| AppStream metainfo | **不生成** | 手写并 `appstreamcli validate` |
| systemd unit | 只处理 `lib/systemd/system/*.service`（**系统级**） | 可精确安装 user unit / XDG autostart |
| `StartupWMClass` | 模板里没有（§9.2） | 手写 desktop 文件里补上 |
| Fedora 规范符合度 | 低（脚本注册文件、无 metainfo） | 高（`%files` 完整、可过 review） |
| 适合场景 | 内测/自带分发/COPR 快速验证 | 正式发行版包（Fedora 仓库/COPR） |

结论：**首版内测可用 A 快速打通流程；对外发布用 B**。两条路线都要求构建机有 `rpm` + `rpmbuild`。

### 9.2 jpackage 的 RPM 行为（源码级事实）

来自 OpenJDK `jdk.jpackage`（HEAD `9d2c436a`，Linux 打包实现 `src/jdk.jpackage/share/classes/jdk/jpackage/internal/` + `src/jdk.jpackage/linux/`）：

**前置条件**：Linux 上打 RPM 需要主机存在 `rpm` 与 `rpmbuild`；`LinuxPackageArch`/`LinuxPackage` 里 `TOOL_RPMBUILD_MIN_VERSION = 4.10`（"rpmbuild is mandatory"）。Fedora 45 的 rpm 为 6.1.0（§0.1）→ **满足**。

**生成的 spec 关键点**（`resources/template.spec`）：

- `%define __jar_repack %{nil}`（不再压缩 jar）；
- 应用镜像整体装到 `%{_prefix}` 下，`%files` 从"已安装树"里生成；
- **只安装 `lib/systemd/system/*.service`**（系统 unit 目录），不做 user unit；
- `%post` 里做 desktop entry / 图标的注册（即依赖 `xdg-desktop-menu`、`xdg-icon-resource`，来自 `xdg-utils`）。

**Prefix 与安装目录的推导**（`LinuxRpmPackager.java`）：

- 默认 `--install-dir` 是 `/opt/<app>`，生成 `Prefix: /opt`；
- `--install-dir /usr/lib/yunx` 属于 `/usr` 树 → `Prefix: /usr/lib`，实际安装目录 `/usr/lib/yunx`；
- `APPLICATION_PREFIX`、`APPLICATION_DIRECTORY`、`APPLICATION_RELEASE`、`APPLICATION_SUMMARY`、`APPLICATION_LICENSE_TYPE`、`APPLICATION_LICENSE_FILE`、`APPLICATION_GROUP`、`APPLICATION_URL` 由 `createReplacementData()` 注入，对应 `--app-version`、`--vendor`、`--linux-rpm-license-type`、`--about-url` 等参数。

**桌面集成的触发条件**（`DesktopIntegration.java`）：

- 只有配置了**文件关联**（`--linux-menu-group`/`MimeType`）或显式加 `--linux-shortcut` 时，才会创建并安装 desktop 文件；
- desktop 文件名 `<package>-<launcher>.desktop`；图标文件名 `<launcher>.png`；
- 生成后会用 `desktop-file-validate`（`DesktopEntryFileValidator`，需要构建机有该命令）做校验；
- 安装/卸载走 `xdg-desktop-menu install|uninstall` 与 `xdg-icon-resource install|uninstall`，并在源码里声明运行期需要 **`xdg-utils`**（`DesktopIntegration.java:233`）；
- 模板 `resources/template.desktop` 的键：`Name/Comment/Exec/STARTUP_DIRECTORY/Icon/Terminal=false/Type=Application/Categories/DESKTOP_MIMES` —— **没有 `StartupWMClass`**。

**结论**：jpackage 的 RPM 产物在 `/usr` 下只有应用本身，desktop 文件是"安装后由脚本临时生成"的，rpm 无法追踪（升级/卸载靠 `%postun` 里的 xdg-utils 反注册）。这正是 Fedora 打包规范不喜欢的方式，也是方案 B 的动因。

### 9.3 方案 B（推荐）：app-image + 手写 spec

**第一步：用 jpackage 产出 app-image**（可在任意带 JDK 17 的机器上做，不需要 Fedora）：

```bash
jpackage --type app-image \
  --name YunX \
  --app-version 1.3.4 \
  --vendor "YunX" \
  --input desktop/build/compose/binaries/main/app/YunX-1.3.4 \
  --main-jar yunx.jar \
  --main-class com.yunx.app.MainKt \
  --java-options "-Dfile.encoding=UTF-8" \
  --java-options "-Dawt.useSystemAAFontSettings=on" \
  --icon packaging/yunx.png \
  --dest build/jpackage
```

产出目录 `build/jpackage/YunX/` 自带 JRE（不再需要系统 Java）与 `bin/YunX` 启动脚本。

> 待验证：Compose Desktop 的 `packageAppImage`/`packageRpm` Gradle 任务在 Linux 构建机上的实际产出路径（Compose `desktop/build.gradle.kts` 的 `appVersion` 来自 `version.txt`，jpackage 参数由插件生成）；以及 `jpackage` 是否在 `java-17-openjdk-devel` 中（`rpm -ql java-17-openjdk-devel | grep jpackage`）。

**第二步：RPM spec 模板**（`packaging/yunx.spec`，可直接作为 COPR 项目起点）：

```spec
Name:           yunx
Version:        1.3.4
Release:        1%{?dist}
Summary:        YunX 桌面客户端

License:        MIT
URL:            https://example.org/yunx
Source0:        %{name}-%{version}-app-image.tar.gz
Source1:        yunx.desktop
Source2:        com.yunx.desktop.metainfo.xml
Source3:        yunx.png
Source4:        yunx.svg
Source5:        yunx.service

BuildArch:      x86_64
Requires:       hicolor-icon-theme

%description
YunX 的 Fedora 桌面集成包（JetBrains/Compose 客户端）。

%prep
%setup -q -n YunX

%install
mkdir -p %{buildroot}%{_libdir}/yunx
cp -a . %{buildroot}%{_libdir}/yunx/
ln -s %{_libdir}/yunx/bin/YunX %{buildroot}%{_bindir}/yunx

# desktop / metainfo / icons / user unit
install -Dm644 %{SOURCE1} %{buildroot}%{_datadir}/applications/yunx.desktop
install -Dm644 %{SOURCE2} %{buildroot}%{_metainfodir}/com.yunx.desktop.metainfo.xml
install -Dm644 %{SOURCE3} %{buildroot}%{_datadir}/icons/hicolor/256x256/apps/yunx.png
install -Dm644 %{SOURCE4} %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/yunx.svg
install -Dm644 %{SOURCE5} %{buildroot}%{_userunitdir}/yunx.service

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/yunx.desktop
appstreamcli validate --no-net %{buildroot}%{_metainfodir}/com.yunx.desktop.metainfo.xml

%files
%{_libdir}/yunx/
%{_bindir}/yunx
%{_datadir}/applications/yunx.desktop
%{_metainfodir}/com.yunx.desktop.metainfo.xml
%{_datadir}/icons/hicolor/256x256/apps/yunx.png
%{_datadir}/icons/hicolor/scalable/apps/yunx.svg
%{_userunitdir}/yunx.service
%license LICENSE

%post
gtk-update-icon-cache -f -t %{_datadir}/icons/hicolor &>/dev/null || :
update-desktop-database %{_datadir}/applications &>/dev/null || :

%postun
gtk-update-icon-cache -f -t %{_datadir}/icons/hicolor &>/dev/null || :

%changelog
* Mon Dec 01 2026 YunX <dev@example.org> - 1.3.4-1
- Initial Fedora package
```

要点解释：

- 应用镜像放 `%{_libdir}/yunx`（即 `/usr/lib64/yunx`，多架构友好），`%{_bindir}/yunx` 软链到启动脚本；
- desktop / metainfo / icons 全部走 `%files`，可审计；
- `%check` 里跑 `desktop-file-validate` 与 `appstreamcli validate`（Fedora 打包规范要求的自检）；
- `%post` 的缓存刷新命令加 `|| :` 防止在无图形环境/容器构建时失败；
- 如只要"装完即用"，**不要**在 `%post` 里跑 `systemctl --user enable`（root 的 `%post` 无法操作用户 unit）；user unit 的启用交给应用首启或文档说明（§10）。

**Fedora 仓库 vs 自建渠道（重要合规差异）**：Fedora Java 打包规范要求"从源码构建所有 jar，依赖打包成 RPM"（[Java 打包指南](https://docs.fedoraproject.org/en-US/packaging-guidelines/Java/)），而 jpackage app-image 里的 Compose/Skiko jar 来自 Maven 预编译产物。**若目标是进入 Fedora 官方仓库，必须改用 `javapackages-tools`（`%mvn_build`）+ 把所有 Maven 依赖打成 RPM**，工作量巨大；**若目标是 COPR / 自建仓库 / 直接下发 .rpm，则上面的 app-image 方案可行**（但 COPR 仍受 Fedora 政策约束，需在项目页声明使用 bundling 例外或改为源码构建）。Flatpak（Flathub）是另一条更现实的路线（允许自带运行时与预编译 jar），但不在本文范围。

### 9.4 随包文件模板

`yunx.desktop`（放 `packaging/`）：见 §8.6 示例，注意 `StartupWMClass` 用实测值。

`yunx.service`（user unit；只有需要开机自启时才装）：见 §10.2 模板。

`com.yunx.desktop.metainfo.xml` 最小示例：

```xml
<?xml version="1.0" encoding="UTF-8"?>
<component type="desktop-application">
  <id>com.yunx.desktop</id>
  <name>YunX</name>
  <summary>YunX 桌面客户端</summary>
  <metadata_license>MIT</metadata_license>
  <project_license>MIT</project_license>
  <description>
    <paragraph>YunX 的下载、传输与同步客户端。</paragraph>
  </description>
  <launchable type="desktop-id">yunx.desktop</launchable>
  <url type="homepage">https://example.org/yunx</url>
  <releases>
    <release version="1.3.4" date="2026-12-01"/>
  </releases>
  <content_rating type="oars-1.1"/>
</component>
```

### 9.5 SELinux 与 Fedora 45 行为（待验证为主）

- Fedora 默认 SELinux（`targeted` 策略）下，`/usr/lib*/yunx`、`/usr/share/applications` 等路径由 rpm 事务自动打标；**自定义路径**（如 `/opt/yunx`）可能落到 `usr_t` 或默认标签，导致应用读自己的资源文件被拒。
- 应用运行期写入 `~/.local/share/yunx` 属于用户 home 标签，通常无需额外策略。
- 若确实出现 AVC 拒绝：`ausearch -m avc -ts recent`、`ls -Z /usr/lib64/yunx`、`restorecon -Rv /usr/lib64/yunx`；修复策略需要 `semanage fcontext` 或自定义策略包（超出本项目范围，先确认是否真的发生）。

> 待验证：Fedora 45 上 jpackage/app-image 产物的实际 SELinux 标签与是否触发 AVC。验证方法：安装后 `ls -Z`、运行应用、`ausearch -m avc -ts recent`；参考 [Fedora SELinux wiki](https://fedoraproject.org/wiki/SELinux)。（`docs.fedoraproject.org` 的 SELinux 页面已 404，不要引用旧链接。）

### 9.6 构建环境依赖清单

Fedora 45 构建机（或 `mock` 容器 / `toolbox`）需要：

```bash
sudo dnf install -y rpm-build rpmdevtools \
  java-17-openjdk-devel \
  desktop-file-utils appstream \
  xdg-utils hicolor-icon-theme
```

- `java-17-openjdk-devel`：提供 `javac` 与 **`jpackage`**（待验证具体包，见 §9.3）；
- `rpm-build`：提供 `rpmbuild`（jpackage 的内部依赖，也是方案 B 的直接工具）；
- `desktop-file-utils`：`desktop-file-validate`；`appstream`：`appstreamcli`；
- `xdg-utils`、`hicolor-icon-theme`：运行期/图标主题依赖。

构建/校验命令：

```bash
rpmdev-setuptree
spectool -g -R packaging/yunx.spec        # 拉 Source0
rpmbuild -ba packaging/yunx.spec          # 产物在 ~/rpmbuild/RPMS/x86_64/
rpmlint ~/rpmbuild/RPMS/x86_64/yunx-*.rpm
```

> 待验证：在 Fedora 45 上 `rpmbuild -ba` 能否直接使用 `%{_libdir}`（x86_64 为 `/usr/lib64`）与 app-image 混装；以及 `mock` chroot 里 `--no-net` 的 `appstreamcli validate` 是否要求联网。验证方法：在 `mock -r fedora-45-x86_64` 里跑一次 `rpmbuild`。

### 9.7 版本、升级与签名

- `Version` 直接取 `version.txt`（当前 1.3.4/Beta=0），`Release` 用 `1%{?dist}`；每次发版更新 `%changelog`；
- 升级语义：`rpm -U` 会保留 `~/.config`/`~/.local` 用户数据（因为不在 `%files` 里）；应用需自行处理配置 schema 迁移；
- 自建仓库最小做法：`createrepo_c` + 一个 `.repo` 文件；对外签名用 `rpm --addsign`（密钥管理另行处理，本文不涉及）；
- COPR：`copr-cli build <project> <srpm>`，或直接把 spec + Source 推到 COPR 的 SCM 构建。

---


## 10. systemd user unit 与 XDG autostart（调研项 7）

### 10.1 niri 会话里的自启机制

- niri 自己提供 `spawn-at-startup` / `spawn-sh-at-startup`（后者自 **25.08** 起）等配置指令，用于会话启动时拉起程序（[Configuration: Miscellaneous](https://github.com/YaLTeR/niri/wiki/Configuration:-Miscellaneous)）。
- 当 niri 作为 **systemd 会话**运行时，niri wiki 明确 "supports xdg-desktop-autostart out of the box"——即 `~/.config/autostart/*.desktop` 会被 `systemd-xdg-autostart-generator`（[手册](https://www.freedesktop.org/software/systemd/man/latest/systemd-xdg-autostart-generator.html)）转成用户 unit 自动启动（遵循 [autostart-spec](https://specifications.freedesktop.org/autostart-spec/latest/)）。
- Fedora 的 `niri` 包已安装 **用户级** `niri.service`（`%{_userunitdir}/niri.service`，§6.1）与 `niri-shutdown.target`，所以"niri 是 systemd 会话"在 Fedora 上是默认成立的。
- Noctalia 官方 niri 配置用的是 `spawn-at-startup "noctalia"`（[compositor-settings/niri](https://docs.noctalia.dev/noctalia/v5.6.0/compositor-settings/niri/)）。

### 10.2 三种方式对比与选择

| 方式 | 写法 | 优点 | 缺点 |
| --- | --- | --- | --- |
| niri spawn-at-startup | KDL 配置一行 | 最简单，随会话启动 | 无重启策略、无 journal 日志、不受 systemd 管理 |
| XDG autostart | `~/.config/autostart/yunx.desktop` | 跨桌面通用，用户可关 | 只能启动一次，无守护/重启语义 |
| **systemd user unit（推荐）** | `~/.config/systemd/user/yunx.service` + enable | 有 Restart、journal 日志、依赖顺序、可按需启停 | 需要用户执行一次 enable（或应用首启代劳） |

**建议**：YunX 本体用 user unit；Noctalia 用 niri 的 spawn-at-startup（照官方配置）；不要在两条路径上重复启动同一程序。

### 10.3 user unit 模板与依赖顺序

`packaging/yunx.service`（安装到 `%{_userunitdir}`，即 `/usr/lib/systemd/user/`）：

```ini
[Unit]
Description=YunX desktop client
Documentation=https://example.org/yunx
After=graphical-session.target
PartOf=graphical-session.target

[Service]
Type=simple
ExecStart=/usr/bin/yunx --silent
Restart=on-failure
RestartSec=3
Environment=YUNX_SYSTEMD=1

[Install]
WantedBy=graphical-session.target
```

要点：

- `graphical-session.target` 是 systemd 定义的图形会话目标（[systemd.special](https://www.freedesktop.org/software/systemd/man/latest/systemd.special.html)），由会话管理器启动；**niri 是否真的拉起该 target 需要实机确认**（见待验证）。
- `PartOf=` 让 unit 随 target 停止；`After=` 保证不早于图形会话。
- **环境变量**：Wayland 会话需要 `WAYLAND_DISPLAY` / `DISPLAY`；niri 的 `--session` 开关会把环境 "import environment globally to systemd and D-Bus"（`niri/src/cli.rs` 的 `--session` 说明），从 `niri-session` 进入的会话里用户 systemd 通常已拿到这些变量。自检：`systemctl --user show-environment | grep -E "WAYLAND_DISPLAY|DISPLAY"`。
- 用户侧启用：`systemctl --user daemon-reload && systemctl --user enable --now yunx`；状态与日志：`systemctl --user status yunx`、`journalctl --user -u yunx -f`。

> 待验证：① niri 会话是否启动 `graphical-session.target`（`systemctl --user list-units --type=target`）；② 用户 systemd 是否导入 `WAYLAND_DISPLAY`/`DISPLAY`（若没有，unit 需补 Environment 或改用 XDG autostart）；③ polkit 认证代理是否需要 drop-in（niri wiki 提到 Fedora 上要给 polkit 代理加 `After=graphical-session.target`，只在需要认证弹窗时相关）。验证方法即上述命令，外加临时在 unit 里加 `ExecStartPre=/usr/bin/env` 打印环境。

### 10.4 XDG autostart 文件（备选）

`packaging/yunx-autostart.desktop`（安装到 `%{_sysconfdir}/xdg/autostart/` 表示所有用户默认，或让用户自己放 `~/.config/autostart/`）：

```ini
[Desktop Entry]
Type=Application
Name=YunX
Exec=/usr/bin/yunx --silent
Terminal=false
X-GNOME-Autostart-enabled=true
```

注意：XDG autostart 只负责启动一个进程，没有重启/日志能力；对桌面客户端足够，对需要常驻守护的服务不够。

### 10.5 打包侧注意

- **不要**把 `yunx.service` 装进 `/usr/lib/systemd/system/`（系统 unit 目录）：jpackage 的 RPM 模板只会往这里拷（§9.2），那是给 root 级服务用的；桌面应用必须是 **user unit**（`%{_userunitdir}`）。
- `%post` 不能替用户 enable（root 与用户的 systemd 是两个实例）；要么让应用首启时执行 `systemctl --user enable --now yunx`（需用户同意），要么在文档里给一行命令。
- 若同时提供 XDG autostart 与 user unit，用户可能被启动两次，因此二选一，并在设置里给开关。

---


## 11. 纯 Wayland + Niri 下的系统托盘（调研项 8）

### 11.1 事实：niri 没有托盘

- niri 源码里没有托盘实现：在 `niri/src` 与 `niri-ipc/src` 中 grep `statusnotifier` 与 `tray`，命中数为 **0**。
- niri wiki 也没有内置托盘文档；托盘必须由 SNI host 提供。
- 因此纯 niri 桌面的托盘来源只有两种：① Noctalia 的 bar tray 组件；② 用户自己跑的其它 SNI host（例如 waybar 的 tray 模块）。

### 11.2 Noctalia 的 tray 组件就是 SNI host

[bar/widgets/tray](https://docs.noctalia.dev/noctalia/v5.6.0/bar/widgets/tray/) 原文：它 "Shows StatusNotifierItem system tray icons"，并会**占用 `org.kde.StatusNotifierWatcher` 这个名字**（若已有 watcher 退出则接管，并重新发现已注册 item）。可配置项：

| 选项 | 默认 | 说明 |
| --- | --- | --- |
| drawer | false | 把图标收进抽屉（点击展开） |
| hide_passive | **true** | 隐藏 Passive 状态的图标（常驻应用要设 Active，§8.2） |
| peek | — | 悬停预览 |
| glyph_position | — | 图标相对文字的位置 |
| colorize_icons | — | 按主题给图标着色 |

**冲突**：`org.kde.StatusNotifierWatcher` 只允许一个 owner。若用户同时用 waybar tray，先启动者赢，另一个收不到图标，因此文档里要写"只保留一个 SNI host"。

### 11.3 YunX 作为 SNI 客户端的实现要点

与 §8.2 相同，这里补充工程细节：

1. **bus name**：`org.kde.StatusNotifierItem-<pid>-<instance>`（多实例用不同 instance 后缀）。
2. **属性**（`org.kde.StatusNotifierItem` 接口）：
   - `Category`：`ApplicationStatus` 或 `SystemServices`；
   - `Id`：短标识（如 `yunx`）；
   - `Title`：tooltip 标题；
   - `Status`：`Active`（常驻）/ `Passive`（会被 `hide_passive` 隐藏）；
   - `IconName`：主题图标名（推荐，配合 §8.6 安装图标）；或 `IconPixmap`（ARGB32 `(iiay)` 数组，需自行缩放）；
   - `ToolTip`：`(sa(iiay)ss)` 三元组（icon、title、subtitle）；
   - `Menu`：DBusMenu 对象路径（如 `/MenuBar`）。
3. **方法**：`Activate(x, y)`（左键）、`SecondaryActivate(x, y)`（中键）、`ContextMenu(x, y)`（右键，通常弹 DBusMenu）、`Scroll(delta, orientation)`（滚轮）。
4. **DBusMenu**（`com.canonical.dbusmenu`）：`GetLayout(parentId, recursionDepth, propertyNames)` 返回菜单树；`Event(id, eventId, data, timestamp)` 处理 `clicked`；`AboutToShow(id)` 返回是否需要刷新；菜单项含 `label`、`enabled`、`visible`、`children-display`、`toggle-type`/`toggle-state`。
5. **注册**：调 `org.kde.StatusNotifierWatcher.RegisterStatusNotifierItem(s)`，参数可为 bus name 或对象路径；之后 watcher 发 `StatusNotifierItemRegistered` 信号。

JVM 实现库：`com.github.hypfvieh:dbus-java-core`（Maven Central 最新 5.2.2）+ 一个 unixsocket transport（`dbus-java-transport-jnr-unixsocket` 或 `-junixsocket`），无需 JNI。

### 11.4 如果托盘不存在（降级）

| 场景 | 行为 |
| --- | --- |
| Noctalia 未装 / 未启用 tray 组件 | 应用照常发 SNI，但无人监听，于是不显示；应改为"关闭主窗口时最小化到后台 + 发一条通知提示" |
| 用户使用 waybar tray | 同样能显示（SNI 是标准协议），但注意 watcher 唯一性 |
| 完全没有 SNI host | 提供"退出应用"的菜单项放在应用内，而不是托盘菜单 |

### 11.5 待验证清单

> 待验证：① Noctalia tray 是否完整支持 DBusMenu（右键菜单、子菜单、复选项）与滚轮事件；② `hide_passive` 对 `Status=Active` 的实际影响；③ `IconName` 的主题查找是否遵守 hicolor 规范、`colorize_icons` 是否覆盖自定义图标颜色；④ watcher 抢占后已注册 item 的重新注册行为。验证方法：写一个最小 SNI 客户端（dbus-java 示例）在 Fedora 45 + niri + Noctalia 上运行，逐项点按，同时 `busctl --user tree org.kde.StatusNotifierWatcher` 与 `busctl --user introspect org.kde.StatusNotifierItem-<pid>-1 /StatusNotifierItem` 观察。

---


## 12. 风险与待验证清单

### 12.1 三个最高风险（移植决策必须知道）

#### 风险 1：JVM 无原生 Wayland 后端，app-id 由主类名决定

| 维度 | 内容 |
| --- | --- |
| 事实 | 主线 OpenJDK 只有 X11 AWT（§7.3）；Skiko/Compose 的 Linux 渲染器写死 X11+GLX（§7.4），最新 1.13.0/0.156.1 仍未支持 Wayland；因此应用**只能经 XWayland** 显示，app-id 由 JVM 主类名转换而来（`.`→`-`，§7.5） |
| 影响 | ① 所有窗口规则、`StartupWMClass`、任务栏分组都依赖一个"看起来像类名"的 app-id；② 改主类名/启动方式会静默破坏规则；③ 性能与输入法/缩放经 XWayland 转发，存在额外延迟与 HiDPI 细节差异 |
| 缓解 | 规则用实测 app-id + 锚定正则（§6.4）；desktop 文件补 `StartupWMClass`；可选运行期 `xdotool set_window --class` 重打标（satellite 已代码级支持，§7.2）；中期评估 JBR `-Dawt.toolkit.name=WLToolkit`（§7.6） |
| 验证 | §7.6 的 4 条命令（`xprop WM_CLASS`、`niri msg --json windows`、`xdotool set_window`、JBR 实验） |
| 剩余不确定性 | app-id 精确字符串；重打标的时序可靠性；JBR+Compose 是否可渲染（大概率不行） |

#### 风险 2：Noctalia v5 插件 API 演进快、无 socket API、分发位置受限

| 维度 | 内容 |
| --- | --- |
| 事实 | `plugin_api` 是硬门控（当前 3…56，v5.5/v5.6 各新增多个级别）；Luau 无 socket/server；插件只从 `$XDG_DATA_HOME/noctalia/plugins` 与 git/path 源加载，**没有系统级目录**（§5.1/§5.7） |
| 影响 | 外壳升级可能让插件失效（命令改名、UI 字段变更、API 级别不够）；RPM 不能直接"装进去就用"，必须做首次注册；实时性依赖 fork `noctalia` 或 `yunxctl` 子进程 |
| 缓解 | 清单取最低 `plugin_api`；所有 `noctalia msg` 调用集中在 `yunxctl` 一处；CI 跑 `noctalia plugins lint`；用 path 源 + 幂等注册；**任何插件功能都必须有应用内降级**（通知/托盘/窗口内状态） |
| 验证 | §5.10 验收清单 |
| 剩余不确定性 | 脚本导出形式与启动时机；系统级加载入口是否存在；`source add path` 持久化行为；lint 的严格度 |

#### 风险 3：Fedora 打包合规与运行时行为未实机验证

| 维度 | 内容 |
| --- | --- |
| 事实 | jpackage 的 RPM 把 desktop/图标交给 `%post` 的 xdg-utils 注册（不在 `%files`）、无 AppStream、systemd 只拷系统 unit（§9.2）；Fedora Java 规范要求从源码构建所有 jar（§9.3 末），与 app-image 自带预编译 jar 冲突；SELinux/portal 行为未在 Fedora 45 实机验证 |
| 影响 | 走官方仓库路线会卡在打包规范（工作量按"月"计）；走 COPR/自建渠道可行但用户安装体验差一档；`/opt` 安装可能遇到 SELinux 标签问题；portal/Secret 依赖用户机器上的守护进程状态 |
| 缓解 | 用方案 B（手写 spec + `%files` 完整 + metainfo + `%check` 校验）；先 COPR 内测再评估官方仓库；SELinux 用 `ls -Z`/`ausearch` 检查，必要时 `restorecon` |
| 验证 | §12.2 中打包相关项 |
| 剩余不确定性 | `jpackage` 所属包；`mock` 构建可行性；SELinux 标签；Fedora 45 的 icon cache 策略 |

### 12.2 其余待验证项（移植第一周作业）

| # | 待验证 | 影响 | 验证方法 |
| --- | --- | --- | --- |
| 1 | YunX 实际 app-id 字符串 | 规则/桌面文件都依赖 | `xprop WM_CLASS` + `niri msg --json windows`（§7.6） |
| 2 | `xdotool set_window --class` 是否即时反映到 niri app-id | 决定能否用路径 B 修正 app-id | 执行后 0.5s 再 `niri msg --json windows`（§7.6） |
| 3 | JBR + WLToolkit 能否渲染 Compose | 决定中期是否可摆脱 XWayland | 用 JBR 启动应用并观察窗口（§7.6） |
| 4 | 是否必须 `_JAVA_AWT_WM_NONREPARENTING=1` | 影响首启脚本模板 | 对比设置前后窗口是否空白 |
| 5 | 插件脚本导出形式（全局函数 vs table）与启动时机 | 决定 bridge 脚本写法 | 读官方 `noctalia/example` 插件源码 |
| 6 | `ui.*` 控件字段名（progress/button 等） | 面板脚本能否编译 | 对照 declarative-ui 文档 + `plugins lint` |
| 7 | 是否存在系统级插件目录（`/usr/share/noctalia/plugins`） | 决定 RPM 安装策略 | `strings $(command -v noctalia)` + 实测两处放置（§5.1） |
| 8 | `plugins source add ... path` 的持久化与重扫 | 决定注册时机 | 注册后重启外壳再 `plugins list`（§5.7） |
| 9 | `plugins lint` 在无运行外壳时是否可用 | CI 能否校验 | 在 CI 容器里直接执行 |
| 10 | Luau 是否有 JSON 助手 | 决定推/拉的数据格式（TSV vs NDJSON） | 写 3 行插件试 `json`/`noctalia.json` |
| 11 | Noctalia 通知是否渲染进度 hint | 决定进度展示方式 | 发带 progress hint 的通知观察 |
| 12 | Noctalia tray 的 DBusMenu 完整度 | 决定托盘菜单设计 | 最小 SNI 客户端 + 逐项点按（§11.5） |
| 13 | niri 里 portal FileChooser 行为 / JDK FileDialog 是否走 portal | 决定文件选择器方案 | 点"打开文件" + `journalctl -u xdg-desktop-portal` |
| 14 | `oo7-portal` 是否仅 COPR | 影响 Secret 后端选择 | `dnf repoquery -q --available oo7-portal` |
| 15 | `secret-tool` 在 gnome-keyring 未解锁时的表现 | 影响凭据存储 UX | `secret-tool store`/`lookup` 实测 |
| 16 | `jpackage` 属于哪个 Fedora 包 | 构建机依赖清单 | `rpm -ql java-17-openjdk-devel` 后过滤 jpackage |
| 17 | `desktop-file-validate` / `appstreamcli` 的提供包 | `BuildRequires` 准确化 | `dnf provides '*/desktop-file-validate'` |
| 18 | Fedora 45 是否需要手工 `gtk-update-icon-cache` | `%post` 脚本内容 | 查 GTK 包 scriptlets 或安装后看图标 |
| 19 | niri 会话是否启动 `graphical-session.target` 且导入 Wayland 环境 | 决定 user unit 是否可行 | `systemctl --user list-units --type=target`、`show-environment`（§10.3） |
| 20 | niri `action` 各子命令的参数名 | 托盘/通知点击后的窗口操作 | `niri msg action <name> --help` / `--print-request`（§6.7） |
| 21 | `socat` 是否在 Fedora 仓库且行为符合预期 | 仅 socket 备选方案 | `dnf repoquery -q socat`；本地试连 |
| 22 | Fedora 45 上 jpackage RPM 的实际内容与 SELinux 标签 | 打包验收 | `rpm -qlp`、`ls -Z`、`ausearch -m avc`（§9.5） |

### 12.3 建议的推进顺序

| 阶段 | 内容 | 依赖 |
| --- | --- | --- |
| P0（1 周） | 在 Fedora 45 + niri 会话里跑起 XWayland 版应用；实测 app-id；写 niri 规则；补 desktop 文件 + 图标；接通知 | 清掉 §12.2 的 1、4、19、20 |
| P1（1–2 周） | 手写 spec（方案 B）+ COPR 内测；user unit；SNI 托盘 | 清掉 16、17、22 |
| P2（2–3 周） | `yunxctl` + Noctalia 插件（service/panel/widget）；注册 path 源；面板/状态栏联调 | 清掉 5、6、7、8 |
| P3（按需） | portal 文件选择器、Secret Service、JBR spike | 清掉 13、14、15、3 |

### 12.4 结论

| 问题 | 结论 |
| --- | --- |
| 能否在 Fedora 45 + Wayland + niri + Noctalia 上运行？ | **能**：XWayland（niri 自带）+ Noctalia 通知/托盘 + 标准 desktop 集成 |
| 能否不依赖 XWayland？ | **目前不能**：JDK/Skiko 都没有 Wayland 后端；JBR 是唯一候选，且与 Compose 的兼容性未验证 |
| 能否做"原生 Noctalia 集成"？ | **能，但有限**：Luau 插件 + `noctalia msg`，无 socket API、受 API 级别门控；应作为增值功能，不能作为核心依赖 |
| 能否做 Quickshell 插件？ | **不能**：Quickshell 没有公开插件规范；且 Noctalia v5 不用 Quickshell |
| 打包能否直接上架 Fedora 官方仓库？ | **短期内不能**：Java 打包规范要求源码构建全部 jar；建议 COPR/自建渠道 + 手写 spec |

---

## 13. 参考链接

### 13.1 Fedora 发行元数据

- 发布状态：https://bodhi.fedoraproject.org/releases/
- 包 spec（f45 分支）：https://src.fedoraproject.org/rpms/noctalia/raw/f45/f/noctalia.spec 、https://src.fedoraproject.org/rpms/niri/raw/f45/f/niri.spec 、https://src.fedoraproject.org/rpms/xwayland-satellite/raw/f45/f/xwayland-satellite.spec 、https://src.fedoraproject.org/rpms/rpm/raw/f45/f/rpm.spec 、https://src.fedoraproject.org/rpms/gnome-keyring/raw/f45/f/gnome-keyring.spec
- 打包规范：https://docs.fedoraproject.org/en-US/packaging-guidelines/ 、https://docs.fedoraproject.org/en-US/packaging-guidelines/AppData/ 、https://docs.fedoraproject.org/en-US/packaging-guidelines/Java/
- SELinux：https://fedoraproject.org/wiki/SELinux

### 13.2 Noctalia（v5.6.0）

- 仓库：https://github.com/noctalia-dev/noctalia
- 文档站（本版本根）：https://docs.noctalia.dev/noctalia/v5.6.0/
- 安装：https://docs.noctalia.dev/noctalia/v5.6.0/getting-started/installation/ ；FAQ：https://docs.noctalia.dev/noctalia/v5.6.0/getting-started/faq/
- 插件开发：https://docs.noctalia.dev/noctalia/v5.6.0/plugins/development/ （manifest / entries / declarative-ui / runtime-api / plugin-api / workflow 同目录）
- IPC：https://docs.noctalia.dev/noctalia/v5.6.0/ipc/ 、https://docs.noctalia.dev/noctalia/v5.6.0/ipc/plugins/ 、https://docs.noctalia.dev/noctalia/v5.6.0/ipc/media-and-ui/ 、https://docs.noctalia.dev/noctalia/v5.6.0/ipc/surfaces/ 、https://docs.noctalia.dev/noctalia/v5.6.0/ipc/shell/ 、https://docs.noctalia.dev/noctalia/v5.6.0/ipc/system-controls/
- 通知：https://docs.noctalia.dev/noctalia/v5.6.0/services/notifications/
- 托盘：https://docs.noctalia.dev/noctalia/v5.6.0/bar/widgets/tray/
- Secret：https://docs.noctalia.dev/noctalia/v5.6.0/configuration/secret-service/
- Niri 配置：https://docs.noctalia.dev/noctalia/v5.6.0/compositor-settings/niri/

### 13.3 Quickshell

- 仓库：https://github.com/quickshell-mirror/quickshell
- 文档：https://quickshell.org/docs/v0.3.2/
- 类型页：https://quickshell.org/docs/v0.3.2/v0.3.2/types/Quickshell.Io/IpcHandler/ 、https://quickshell.org/docs/v0.3.2/v0.3.2/types/Quickshell.Io/Socket/ 、https://quickshell.org/docs/v0.3.2/v0.3.2/types/Quickshell.Io/SocketServer/ 、https://quickshell.org/docs/v0.3.2/v0.3.2/types/Quickshell.Io/Process/

### 13.4 niri

- 仓库：https://github.com/YaLTeR/niri
- IPC：https://github.com/YaLTeR/niri/wiki/IPC
- 窗口规则：https://github.com/YaLTeR/niri/wiki/Configuration:-Window-Rules
- Xwayland：https://github.com/YaLTeR/niri/wiki/Xwayland
- 重要软件/portal：https://github.com/YaLTeR/niri/wiki/Important-Software
- 应用问题：https://github.com/YaLTeR/niri/wiki/Application-Issues
- 杂项配置：https://github.com/YaLTeR/niri/wiki/Configuration:-Miscellaneous
- 事件枚举：https://niri-wm.github.io/niri/niri_ipc/enum.Event.html

### 13.5 XWayland / JVM 渲染

- xwayland-satellite：https://github.com/Supreeeme/xwayland-satellite
- Skiko：https://github.com/JetBrains/skiko
- OpenJDK：https://github.com/openjdk/jdk （jpackage 源码在 src/jdk.jpackage）
- JetBrains Runtime：https://github.com/JetBrains/JetBrainsRuntime

### 13.6 标准规范

- 通知：https://specifications.freedesktop.org/notification-spec/latest/
- SNI：https://www.freedesktop.org/wiki/Specifications/StatusNotifierItem/
- 菜单：https://specifications.freedesktop.org/menu-spec/latest/
- Desktop Entry：https://specifications.freedesktop.org/desktop-entry-spec/latest/recognized-keys.html
- 图标主题：https://specifications.freedesktop.org/icon-theme-spec/latest/
- XDG Base Directory：https://specifications.freedesktop.org/basedir-spec/latest/
- autostart：https://specifications.freedesktop.org/autostart-spec/latest/
- Secret Service：https://specifications.freedesktop.org/secret-service/latest/
- Portal：https://flatpak.github.io/xdg-desktop-portal/docs/
- systemd：https://www.freedesktop.org/software/systemd/man/latest/systemd.special.html 、https://www.freedesktop.org/software/systemd/man/latest/systemd-xdg-autostart-generator.html
- AppStream：https://www.freedesktop.org/software/appstream/docs/chap-Metadata.html

### 13.7 JVM 库

- dbus-java：https://repo1.maven.org/maven2/com/github/hypfvieh/dbus-java-core/

---

## 附录 A：调研项完成度

| 调研项 | 答案位置 | 置信度 |
| --- | --- | --- |
| 1. Noctalia 版本/插件机制/CLI/安装 | §3 | 高（源码 + 官方文档 + dist-git） |
| 2. Quickshell 插件规范 | §4 | 高（结论为"不存在"，已多路交叉验证） |
| 2'. 最小可行 Noctalia 接入方案 | §5 | 中高（API 层面确定，实现细节待验证） |
| 3. Niri IPC / 窗口规则 / app-id | §6 | 高（wiki + 源码），参数名待验证 |
| 4. XWayland / JVM 后端 | §7 | 高（源码级），JBR 兼容性待验证 |
| 5. 标准桌面集成 | §8 | 高（规范 + 发行元数据），运行时细节待验证 |
| 6. Fedora RPM 打包 | §9 | 高（jpackage 源码 + 规范），Fedora 45 实机行为待验证 |
| 7. systemd user unit / XDG autostart | §10 | 中高（wiki + 规范），target/环境导入待验证 |
| 8. 纯 Wayland + Niri 托盘 | §11 | 高（niri 无 tray 已源码确认；Noctalia 为 SNI host 有文档），DBusMenu 完整度待验证 |

## 附录 B：术语

| 术语 | 含义 |
| --- | --- |
| SNI | StatusNotifierItem，KDE 风格的托盘图标协议（D-Bus） |
| DBusMenu | SNI 图标的右键菜单协议（com.canonical.dbusmenu） |
| app-id | Wayland 窗口的应用标识（xdg_toplevel.set_app_id）；X11 窗口由 WM_CLASS 转换 |
| WM_CLASS | X11 窗口的 (instance, class) 属性，satellite 取 class 作 app-id |
| XWayland | 在 Wayland 合成器里运行 X11 应用的兼容层 |
| xwayland-satellite | niri 生态的 XWayland 管理器（自动拉起、rootless） |
| portal | XDG Desktop Portal，应用访问文件/截屏/密钥等能力的统一入口 |
| plugin_api | Noctalia 插件的 API 级别（最小所需版本） |
| jpackage | JDK 自带打包工具（app-image / rpm / deb 等） |

> 本文所有"待验证"项汇总在 §12.2，共 22 项；建议以"移植第一周作业"的方式逐项关闭，并在关闭后回填本节。

