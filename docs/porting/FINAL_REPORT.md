# YunX-Linux 移植最终报告

> 依据 `plan/plan.md` §8 的报告格式。所有结论附证据文件路径；未验证项明确标注，不虚构。

## 1. 概要

| 项 | 内容 |
| --- | --- |
| 上游项目 | https://github.com/tidain/YunX-Desktop （GNU AGPL-3.0） |
| 上游基线 | `00a030f778a65840e9be65baecb15497a94b04ec`（v1.3.4） |
| 移植分支 | `port/linux-x86_64`（本地，未推送；不涉及发布/远端操作） |
| 技术栈 | Kotlin 2.1 + Compose Multiplatform/Desktop 1.7.3 + JDK 17（未改写为 Rust/GTK/Qt/Electron） |
| 目标平台 | Linux x86_64，Fedora 45，Wayland（Niri + Noctalia），XWayland/xwayland-satellite |
| 目标产物 | 可编译可运行客户端、平台适配层、Linux 打包（tar.gz + RPM）、控制 CLI、文档与测试证据 |

## 2. 环境：目标 vs 实际

| 项 | 目标 | 实际执行环境 |
| --- | --- | --- |
| 发行版 | Fedora 45 x86_64 | 宿主 Ubuntu 22.04.5（无图形会话）；官方构建/测试在 podman `yunx-dev-f45:latest`（Fedora 45）内 |
| 桌面 | Niri + Noctalia（Wayland） | 容器内 Xvfb（X11，无合成器/WM）：仅能验证"应用可启动、窗口与渲染" |
| 图形 | Wayland/OpenGL | Xvfb + `YUNXPC_RENDER_API=SOFTWARE`（软件渲染） |
| 构建工具 | JDK 17 + Gradle 8.13 + rpmbuild | Fedora 45 容器内 Temurin 17.0.21 + Gradle 8.13 + rpm-build 6.1.0 + ffmpeg-free 9.0.2 |
| JCEF | 内嵌 Chromium 132 | 容器内实测初始化、加载网页、Cookie 读写均正常（原生包从 Maven jar 解包装载） |

## 3. 阶段结果

| 阶段 | 结果 | 关键证据 |
| --- | --- | --- |
| Phase 0 环境/基线/审计 | 完成 | `GOAL.md`、`research/`、`AUDIT.md`（748 行、75 项逐条审计） |
| Phase 1 Linux 构建/启动 | 完成 | 容器内编译通过（1m23s）；89 单测通过；Xvfb 主窗口显示 + 截图；`TEST_REPORT` T-005~T-009 |
| Phase 2 平台层/XDG/SQLite/凭证/单实例 | 完成（2.1 能力接口随 Phase 5 逐项落地） | XDG 目录落位（T-010）；双实例唤醒通过（T-011）；Secret Service 档位与降级（ADR-018）；89 单测（T-012） |
| Phase 3 解析/下载/媒体/Gopeed | 完成（HTTP 直链下载/暂停/恢复/断点续传已真实测试；网盘账号链路需用户侧验证） | 系统 ffmpeg/ffplay/ffprobe 探测（T-013）；Gopeed linux 资产（T-014）、官方 v2.0.0 内核启动（T-028）、应用内 HTTP 链路（T-030）与 BT `.torrent`+web seed 链路（T-031）；真实 96MB 下载校验 SHA256 + 暂停/恢复（T-025）；99 单测（T-015+） |
| Phase 4 JCEF/媒体 | 完成（登录 UI 全链路需真实会话） | JCEF 冒烟：pan.quark.cn 200、Cookie 读写（T-016/T-022）；JavaFX 媒体探测与回退 |
| Phase 5 桌面集成 | 完成（按宿主能力降级；Portal 文件选择器已真实验证） | 通知/休眠/外部打开/托盘策略（ADR-020/021）；XDG Portal FileChooser 真实端到端（T-036/T-037）+ 持久 D-Bus helper + 回退；SNI 托盘（T-040）；系统深浅色同步（T-042）；Niri IPC 窗口唤醒（T-038）；120 单测 |
| Phase 6 Niri | 部分完成（嵌套 Niri 会话已验证启动/app-id/通知/退出；完整 niri-session/HiDPI/输入法待验证） | WM_CLASS=`com-yunx-app-MainKt`（T-019）；嵌套 niri+Noctalia 会话（T-024）；Niri/XWayland 平铺窗口黑边修复（`_JAVA_AWT_WM_NONREPARENTING=1` 启动器注入，T-048，ADR-025）；`packaging/niri/` |
| Phase 7 控制接口 | 完成 | `yunxctl` 全部命令 + 真实下载入队/暂停/恢复/完成（T-025）；状态/窗口命令（T-018）；Noctalia 插件 lint/源注册/启用/服务/事件/面板/状态栏部件/T-039 事件唤醒全部验证（T-027/T-035/T-039）；KI-011 已修复 |
| Phase 8 打包 | 完成（安装/卸载已在一次性容器内验证） | tar.gz 230MB + RPM 220MB（T-017）；`.desktop` 与 `appstreamcli validate` 均通过（T-029）；容器内 dnf 安装 → uid1001 启动 → yunxctl → 卸载无残留（T-023）；CI workflow |
| Phase 9 测试/性能/安全/报告 | 完成 | 120 单测、性能基线（T-021）、日志脱敏与凭证安全加固、本报告 |

## 4. 兼容矩阵与已知限制

- 功能兼容矩阵：`docs/porting/COMPATIBILITY.md`（26 项，状态=已验证/已实现待验证/降级/待移植）。
- 已知问题与规避：`docs/porting/KNOWN_ISSUES.md`。
- 架构决策：`docs/porting/DECISIONS.md`（ADR-001~ADR-024）。

## 5. 交付物

| 类别 | 路径 | 说明 |
| --- | --- | --- |
| 应用代码 | `desktop/src/main/kotlin/` | 平台识别/XdgDirs/MachineIdentity/SecretService/单实例 socket/控制接口/JavaFX 媒体探测/通知/休眠 |
| 构建脚本 | `scripts/build-image.sh`、`build-linux.sh`、`test-linux.sh` | Fedora 45 容器镜像与编译/测试 |
| 运行验证脚本 | `scripts/run-linux-xvfb.sh`、`test-single-instance.sh`、`test-jcef-smoke.sh`、`test-control.sh`、`probe-window-identity.sh`、`perf-linux.sh` | 全部可复跑，产物在 `build/logs/` |
| 打包 | `scripts/package-linux.sh`、`packaging/linux/`、`packaging/niri/`、`packaging/noctalia-plugin/` | tar.gz / RPM / Desktop Entry / AppStream / Niri 规则 / 插件草案 |
| 控制 CLI | `scripts/yunxctl`（RPM 安装到 `/usr/bin/yunxctl`） | status/show/quit/watch |
| CI | `.github/workflows/linux-ci.yml` | Ubuntu + JDK17 编译 + 单测 |
| 文档 | `docs/porting/`（GOAL/PLAN/PROGRESS/AUDIT/DECISIONS/COMPATIBILITY/TEST_REPORT/KNOWN_ISSUES/research/本报告） | 可恢复上下文 |

## 6. 工件（最终冻结后重跑记录）

| 工件 | 大小 | SHA256 |
| --- | --- | --- |
| `build/dist/yunx-desktop-1.3.4.tar.gz` | 240,530,067 B（约 230 MB） | `34373aca2de0efa4d4bb1817cb9ca6d2481d2afcb45d7dbb832f5c02763a9e2c` |
| `build/dist/yunx-desktop-1.3.4-1.fc45.x86_64.rpm` | 229,994,156 B（约 220 MB） | `660a2b994319c31ae1e6b95b92b8e27809c7e90f8fd229e346c3f61357761c61` |

说明：工件由 `scripts/package-linux.sh` 在 Fedora 45 容器内构建；`build/dist/` 为本地构建产物（不入库）。

发布门禁：`scripts/verify-release.sh` 校验工件 SHA256、RPM 内容、desktop/AppStream、单测与日志卫生，本次 **PASS**（报告：`docs/porting/RELEASE_GATE.md`，原始日志 `build/logs/release-gate.log`）。

集成门禁：`scripts/verify-integrations.sh` 快速 6 项 + 全量项（`YUNX_GATE_FULL=1`：控制接口、真实下载/暂停/续传、Gopeed HTTP、Gopeed BT torrent、嵌套 Niri+Noctalia 会话、Portal 真实端到端、RPM 安装）本次 **PASS（13/13）**（报告：`docs/porting/INTEGRATION_GATE.md`）。

## 7. 安装 / 启动 / 卸载

```bash
sudo dnf install ./yunx-desktop-1.3.4-1.fc45.x86_64.rpm   # RPM（推荐）
yunx-desktop            # 启动（也可从桌面菜单启动）
yunxctl status          # 本地控制接口
sudo dnf remove yunx-desktop

tar xzf yunx-desktop-1.3.4.tar.gz                       # 便携
./yunx-desktop-1.3.4/app/bin/yunx-desktop
```

数据目录（XDG）：`~/.local/share/yunx-desktop`；偏好：`~/.config/yunx-desktop/prefs`；
单实例锁/控制 socket：`$XDG_RUNTIME_DIR/`（无该变量时回退 `~/.local/share/yunx-run/`）。

## 8. 风险与未验证项

1. **嵌套 Niri + Noctalia 会话已验证，完整 niri-session 未验证**：已在 Fedora 45 容器内以嵌套 niri 26.04（winit X11 后端）+ Noctalia 5.6.0 验证应用启动/退出、`niri msg` 识别 app-id、Noctalia 通知实际弹出、yunxctl 控制（T-024）。仍待完整 `niri-session`（systemd 用户会话、Portal 文件选择器、输入法、HiDPI、真实 GPU）复测（步骤见 USER_GUIDE §9）。
2. **安装/卸载已在一次性 Fedora 45 容器内实测**（T-023：userns-root 安装 → uid 1001 运行 → 卸载无残留）；宿主系统未安装（任务约束禁止改动宿主），宿主机上的 dnf 安装/卸载仍需用户侧确认。
3. **包体偏大**（tar.gz 230MB / RPM 220MB）：JCEF 原生库约 132MB 未裁剪；后续可参考 Windows 版 `JcefNativesPacker` 方案。
4. **JavaFX 媒体**在 Fedora 45 默认缺 FFmpeg 4.x 兼容库，已自动回退 ffplay；需要 JavaFX 预览时可选装 rpmfusion `compat-ffmpeg4`。
5. **JCEF 沙箱**：构建/运行未主动关闭沙箱；容器测试环境缺少 setuid sandbox 辅助时可能受限（不影响本报告已验证的冒烟链路）。
6. **Noctalia 插件已在嵌套会话验证**：lint/源注册/启用/服务/事件推送/面板与状态栏部件/onIpc 唤醒均通过（T-027/T-035/T-039）；真实鼠标点击仍待实机。
7. **原生 Wayland**：Compose/Skiko 1.7.3 无 Wayland AWT 后端，只能经 XWayland（见 research §7）；后续需等 Compose/Skiko 演进。
8. **应用内自更新在 Linux 禁用**（ADR-022），更新走 dnf；浏览器 Cookie 导入已迁移到 Linux 并通过真实 Chromium 158 数据库端到端验证（T-032/T-033）；Chrome Safe Storage keyring 口令分支已用 gnome-keyring 真实验证（T-034）；Chrome v20 应用绑定加密仍无法解密。
9. **真实网盘账号解析链路未验证**：下载核心已用 HTTP 直链真实验证（含暂停/恢复/断点续传/哈希校验，T-025），但各网盘解析需要真实账号 Cookie，需用户环境复测。
10. **Gopeed BT 经验证、磁力 tracker/DHT 未验证**：应用内引擎 HTTP 链路（T-030）与本地 `.torrent`+web seed 链路（T-031，含暂停/恢复/哈希）均已真实验证；公开 magnet DHT/tracker 探测在容器网络 60s 无 metadata/进度（T-041 环境限制），需真实种子/网络复测；实机步骤见 `docs/porting/REAL_ENV_CHECKLIST.md`。

## 9. Git 变更摘要

| 提交 | 内容 |
| --- | --- |
| `f6d9b3d` | phase1：Linux 构建/启动基线（平台化构建、Platform/MachineIdentity、容器脚本、Phase 0-1 文档） |
| `41bf34d` | phase2+3：XDG/Secret Service/单实例 + 系统 ffmpeg/Gopeed Linux 适配（96 单测、双实例验证） |
| `79217c1` | phase5-8：桌面集成、Niri 规则、控制接口/yunxctl、Linux 打包（tar.gz+RPM）、CI 与文档 |
| （最终提交） | phase9：日志脱敏/凭证暂时不可用分类、性能基线、最终测试记录与本报告 |

基线 `00a030f`；工作区唯一用户改动 `.gitignore`（`plan/`）始终保持未提交、未覆盖。

## 10. 结论

- Linux x86_64（Fedora 45 目标）移植达到 plan 的 M0–M3 与 M4 的可交付形态：可构建、可启动、核心下载/JCEF 链路在容器内实测可用、可打出 tar.gz 与 RPM、提供 `yunxctl` 控制接口，且 Windows 构建路径未被破坏（依赖/任务按平台条件选择）。
- 容器内已验证：Portal 原生文件选择器真实端到端（T-037）、Noctalia 插件面板/状态栏/事件（T-027/T-035/T-039）、Niri IPC 窗口唤醒（T-038）、SNI 托盘注册（T-040）。
- 剩余工作集中在"完整 niri-session 桌面会话验证"（输入法、HiDPI、真实 GPU）、**真实网盘账号解析链路**、SNI 图标视觉/鼠标点击、公开磁力 DHT/tracker（T-041 容器网络限制）与 Phase 4.2 的浏览器 Cookie 导入迁移。
- 发布门禁 `scripts/verify-release.sh` 已 PASS（工件/包内容/单测/卫生）；集成门禁 `scripts/verify-integrations.sh` 全量 13/13 PASS；实机验收按 `docs/porting/REAL_ENV_CHECKLIST.md` 逐项执行并回填 TEST_REPORT；
- **Goal 未标记完成（环境受限）**：容器内无法完成 plan §7 的真实 niri-session 与真实网盘账号必验项；已完成容器内可验证的最大范围，待用户在实机按清单验证后判定。所有容器内结论均有 `docs/porting/TEST_REPORT.md` 的 T-xxx 证据与 `build/logs/` 原始日志，失败记录（F-001~F-004）保留修复结论，可复跑。
