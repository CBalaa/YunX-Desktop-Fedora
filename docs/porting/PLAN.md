# YunX-Linux 移植执行计划（工作版）

> 上游：https://github.com/tidain/YunX-Desktop ，基线版本 1.3.4，许可证 AGPL-3.0。
> 需求来源：`plan/plan.md`（1871 行，权威规格）。本文件是执行跟踪版，只写本仓库的落地方式、
> 每阶段判据与验证证据要求；与 plan 冲突时以 plan 为准。

## 执行模型

每个阶段严格按同一循环推进，上一阶段的证据不齐不得进入下一阶段：

1. 调研（现状/上游行为/目标平台约束）→ 写入 `docs/porting/research/`；
2. 制定改动清单（文件、接口、回归面）→ 在 `PROGRESS.md` 记 TODO；
3. 实现；
4. 构建（Fedora 45 容器内，见 ADR-013）；
5. 测试（单元测试 + 目标平台运行验证）；
6. 修复；
7. 回归（Windows 构建仍可用、既有 Linux 能力不回退、全量单测）；
8. 更新文档（`PROGRESS.md`、`DECISIONS.md`、`KNOWN_ISSUES.md`、`TEST_REPORT.md`）；
9. git checkpoint（原子提交，信息含阶段号与验证结论）。

上下文丢失后的恢复入口：`PROGRESS.md` 的"当前状态"段 + `git log` 最近 checkpoint + 本计划。

## 环境基线

- 宿主：Ubuntu 22.04（无图形会话，`XDG_SESSION_TYPE=tty`），rootless podman 3.4.4；
- 官方构建/测试环境：`yunx-dev-f45:latest`（Fedora 45 x86_64 + Temurin JDK 17.0.21 + Xvfb/dbus/rpm 工具 + ffmpeg-free 9.0.2）；
- 目标运行环境：Fedora 45 x86_64，Wayland（Niri）+ Noctalia + XWayland/xwayland-satellite；
- 宿主机只做快速迭代编译（JDK 17），不产出"官方结论"；
- 图形验证：容器内 Xvfb（`scripts/run-linux-xvfb.sh`），真实 Niri 会话在最终报告中标记"未在真实会话验证"。

## 阶段判据

### Phase 0 环境与基线（已完成）
- 0.1 环境调查：宿主、podman、Fedora 45 仓库、依赖可用性 → `research/ENVIRONMENT.md`、`GOAL.md`。
- 0.2 git：从上游基线新建 `port/linux-x86_64` 分支；保留 `gradlew` 等缺失文件。判据：`git log`/`git status` 干净可追溯。
- 0.3 源码审计：Windows API/路径/二进制依赖清单 → `research/AUDIT.md`（由 `AUDIT.md` 汇总）。

### Phase 1 Linux 构建与启动
- 1.1 Gradle 平台化：`desktop/build.gradle.kts` 按 OS 选择依赖/任务/打包格式。判据：容器内 `:desktop:compileKotlin :desktop:compileTestKotlin` 成功；`:desktop:test` 通过；Windows 专属任务在 Linux 上不执行。
- 1.2 构建脚本：`scripts/build-image.sh`、`scripts/build-linux.sh`、`scripts/test-linux.sh`、`scripts/run-linux-xvfb.sh`、`scripts/lib/common.sh`。判据：脚本 `bash -n` 通过、实际运行成功、日志落盘。
- 1.3 启动入口：`Main.kt` 打平台/数据目录日志；Linux 不调用 Windows 托盘/特效初始化。判据：代码 review + 启动日志出现平台行。
- 1.4 启动验证：Xvfb 下 `:desktop:run` 主窗口出现（`xdotool search` 命中）、截图存在、可退出。判据：`build/logs/run-linux-run.log`、`run-linux-shot.png`、退出码记录；若图形会话不可用，标记"未执行"并继续（plan §Phase 1 允许）。

### Phase 2 平台适配层与基础能力
- 2.1 平台层：`com.yunx.app.platform` 能力接口 + Windows/Linux 实现；未支持能力返回 `Unsupported` 并禁用 UI，禁止伪造成功。
- 2.2 XDG 目录：数据/缓存/配置/运行时目录改走 `XDG_*`，迁移 `.yunx-desktop` 旧目录。
- 2.3 SQLite：Linux 用官方 `org.xerial:sqlite-jdbc:3.47.1.0`，验证读写与 WAL。
- 2.4 凭证保护：Secret Service 优先，回退 0600 文件 + AES-GCM；DPAPI 密文迁移策略。
- 2.5 单实例：`$XDG_RUNTIME_DIR` 文件锁 + 本地 socket 唤醒已有窗口。

### Phase 3 网络盘/下载/媒体
- 3.1 网盘解析（百度/迅雷等）在 Linux 下不改协议逻辑，仅去 Windows 依赖；
- 3.2 下载核心：路径、临时目录、磁盘空间、断点续传回归；
- 3.3 FFmpeg/媒体：系统 `ffmpeg/ffprobe/ffplay` 检测与缺失降级；
- 3.4 Gopeed：Linux 二进制/配置路径适配。

### Phase 4 JCEF 与内嵌浏览器
- 4.1 Linux 原生库下载/解包/权限（`JcefNativesInstaller` Linux 分支）；
- 4.2 浏览器验证：Xvfb/Wayland 下加载、登录、Cookie 持久化；
- 4.3 安全：Chromium 沙箱不永久关闭，必要时按发行版方案处理；
- 4.4 JavaFX/媒体：`javafx-media` linux classifier + GStreamer 依赖验证。

### Phase 5 桌面集成
- 5.1 文件管理器/外部链接（`xdg-open`）；5.2 文件/目录选择器（XDG Portal 优先，AWT 回退）；
- 5.3 剪贴板（AWT，必要时 `wl-clipboard`）；5.4 通知（Freedesktop D-Bus）；
- 5.5 托盘（AWT SystemTray，ADR-007）；5.6 主题/深色模式（Portal/GTK 设置）；
- 5.7 生命周期（关窗/后台/保持唤醒 `systemd-inhibit`）。

### Phase 6 窗口管理（Niri）
- 6.1 窗口标识（app_id/class/WM_CLASS）；6.2 窗口规则建议（浮动/尺寸/贴边）；
- 6.3 输入/显示（缩放、HiDPI、键盘布局、输入法）；6.4 原生 Wayland 可行性评估（受 Compose/Skiko 限制）。

### Phase 7 控制接口
- 7.1 控制接口（本地 socket/DBus 服务）；7.2 `yunxctl` CLI（状态/显示窗口/退出/打开链接）；
- 7.3 Noctalia 插件（可选，失败不影响主功能）。

### Phase 8 打包发布
- 8.1 工件：jpackage app-image + tar.gz；8.2 `.desktop`/图标/AppStream；
- 8.3 RPM（手写 spec）；8.4 自动更新策略（首版可禁用并说明）；8.5 CI（Linux 构建流水线）。

### Phase 9 验证与验收
- 测试矩阵（构建/启动/下载/浏览器/桌面集成/打包/卸载）、性能（启动时间/内存/下载吞吐）、
- 安全审计（凭证/日志脱敏/沙箱/Cookie）、最终回归、`docs/porting/TEST_REPORT.md` 与最终报告（plan §8 格式）。

## 里程碑

| 里程碑 | 内容 | 判据 |
| --- | --- | --- |
| M0 | 环境与基线（Phase 0） | 环境文档 + 审计 + 分支 |
| M1 | Linux 可编译可启动（Phase 1–2） | 容器内构建/单测通过，Xvfb 主窗口出现 |
| M2 | 核心业务可用（Phase 3–4） | 下载/网盘/JCEF 在 Linux 下跑通 |
| M3 | 桌面集成（Phase 5–7） | 通知/托盘/选择器/单实例/控制接口可用 |
| M4 | 可分发包（Phase 8–9） | tar.gz + RPM + 安装/卸载验证 + 测试报告 |

## 文档职责

| 文件 | 内容 | 维护者 |
| --- | --- | --- |
| `GOAL.md` | 目标、范围、验收基线 | 负责人 |
| `PLAN.md` | 本文件：阶段判据与执行方式 | 负责人 |
| `PROGRESS.md` | 当前状态、已完成项、下一步、阻塞 | 负责人（每阶段更新） |
| `AUDIT.md` | Windows 依赖与风险清单（汇总 research/） | 负责人 |
| `DECISIONS.md` | ADR（架构/兼容/发布决定） | 负责人 |
| `COMPATIBILITY.md` | 功能兼容矩阵与降级说明 | 负责人 |
| `TEST_REPORT.md` | 每轮构建/测试/运行证据与结论 | 负责人 |
| `KNOWN_ISSUES.md` | 已知问题、影响、规避、计划 | 负责人 |
| `research/*` | 阶段调研原始结论 | 调研者 |

## 禁止项（违反即回退）

- 关闭/削弱 SELinux、永久关闭 Chromium 沙箱、以 root 运行应用；
- 在日志/明文配置中写入密钥、Cookie、Token；
- 空实现/硬编码成功（能力未移植必须显式 `Unsupported`）；
- 吞异常不记录；
- 未经批准修改系统配置（sudo/系统文件）；
- 覆盖用户未提交改动、强推、删除历史、发布到远端仓库。
