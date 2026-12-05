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
| Fedora 45 已发布 | 是。bodhi 中 F44、F45 均为 `current`，F46 在 `pending`（rawhide） | [bodhi releases](https://bodhi.fedoraproject.org/releases) |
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
| QML 配置目录 + `qs -c <name>` | 整套 shell 就是一个 QML 工程（`shell.qml` + 自定义模块），用 `-c` 指定配置名 | [quickshell.org/docs](https://quickshell.org/docs/) |
| `IpcHandler` | QML 单例，声明 `target` 与若干函数；外部通过 `quickshell ipc call <target> <function> <args...>` 调用 | [IpcHandler 类型页](https://quickshell.org/docs/v0.3.2/types/Quickshell.Io/IpcHandler/)；CLI 定义见 `src/launch/parsecommand.cpp:203`（`"ipc"` 子命令描述为 "Communicate with other Quickshell instances."） |
| `Socket` / `SocketServer` / `Process` | QML 侧的 socket 客户端/服务端与子进程类型，可自建 IPC | [Socket](https://quickshell.org/docs/v0.3.2/types/Quickshell.Io/Socket/)、[SocketServer](https://quickshell.org/docs/v0.3.2/types/Quickshell.Io/SocketServer/)、[Process](https://quickshell.org/docs/v0.3.2/types/Quickshell.Io/Process/) |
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
| 热重载 | 修改 `bridge.luau` 保存 | 外壳自动重载；旧 `watch` 进程被 kill，新进程启动（`ps aux | grep yunxctl`） |
| 生命周期 | 禁用/卸载插件 | `onExit` 收到 `signal=15, reason=disable/uninstall`；无残留进程 |

### 5.11 版本与演进策略

- **插件 API 演进快**（v5.5.0 一次引入 4 个级别、v5.6.0 引入 3 个），且 `plugin_api` 是硬门控 → 把清单版本钉在最小可用级别，并在 CI 里对d 每次 Noctalia 大版本跑 `plugins lint`。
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

