# YunX-Linux 用户指南

> 目标平台：Fedora 45 x86_64 + Wayland（Niri + Noctalia）；应用经 XWayland 运行。
> 本指南按 plan §7「用户可以根据文档独立安装和使用」编写；实数项（真实 Niri 会话）在文末给出验证清单。

## 1. 安装

```bash
# 方式 A：RPM（推荐，含桌面入口/图标/AppStream/yunxctl）
sudo dnf install ./yunx-desktop-<版本>-1.fc45.x86_64.rpm

# 方式 B：便携 tar.gz（解压即用，含捆绑 JRE）
tar xzf yunx-desktop-<版本>.tar.gz
./yunx-desktop-<版本>/app/bin/yunx-desktop
```

依赖检查（安装前可先运行，只读不修改系统）：

```bash
scripts/check-linux-env.sh
```

## 2. 启动

```bash
yunx-desktop           # 或从桌面菜单启动；也支持从文件管理器打开分享链接
yunxctl status         # 查看是否在运行（JSON）
```

- 首次启动会在 `~/.local/share/yunx-desktop` 初始化数据库；偏好写入 `~/.config/yunx-desktop/prefs`。
- 首次使用内嵌浏览器登录时，JCEF 原生库会自动解包（约 300MB 在缓存目录），耗时数十秒属正常。
- 单实例：再次启动只会把已有窗口唤醒并置前，不会开第二个进程。

## 3. Linux 下的能力与降级（重要）

| 能力 | Linux 行为 |
| --- | --- |
| 托盘/最小化到托盘 | **默认不提供**（Niri+Noctalia 仅支持 SNI，AWT 托盘是 XEmbed）；关闭窗口遵循退出/确认流程 |
| 系统通知 | 通过 `notify-send` 发送"下载开始/完成"；通知守护缺失时不弹 |
| 阻止休眠 | 用 `systemd-inhibit`（下载期间）；无 logind 时只记日志，不影响下载 |
| 在线预览 | 默认优先系统 `ffplay`（独立窗口）；未装 ffmpeg 时回退内置 JavaFX 或提示安装 |
| 内置 JavaFX 预览 | Fedora 45 默认缺 FFmpeg 4.x 兼容库，会自动回退 ffplay；需要时可选装 rpmfusion `compat-ffmpeg4` |
| 文件/目录选择 | 使用 Swing/AWT 选择器（功能完整，非 GTK 原生；Portal 原生选择器为后续增强） |
| 深色/浅色主题 | 跟随应用内设置；系统级深浅色自动同步未实现 |
| 应用内更新 | **禁用**；请用 `sudo dnf upgrade yunx-desktop` 更新（ADR-022） |
| 浏览器 Cookie 导入 | 暂未迁移；请直接用内嵌浏览器登录 |

## 4. 控制命令行 yunxctl

```bash
yunxctl status                      # JSON 摘要（任务计数/总速度等）
yunxctl tasks                       # JSON 任务列表（id/name/status/percent/size/done/speed）
yunxctl add <url> --save-dir <dir>  # 入队下载（http/https、magnet:、ed2k: 或已存在的 .torrent 路径），返回 {"id":..,"name":..}
yunxctl pause <id> / resume <id>    # 暂停 / 继续指定任务
yunxctl pause-all / resume-all      # 全部暂停 / 继续
yunxctl show                        # 把主窗口还原到前台
yunxctl open-download-dir           # 打开下载目录
yunxctl quit                        # 正常退出
yunxctl watch --format tsv          # 每秒一行：pid<TAB>version<TAB>platform
```

- 只通过 `$XDG_RUNTIME_DIR/yunx-desktop-control.sock` 通信，不监听 TCP，不输出账号/Cookie。
- 退出码：0 成功；2 应用未运行或控制接口不可用；3 协议/命令错误。

## 5. Niri 窗口规则（可选）

把 `packaging/niri/yunx-desktop.kdl` 的 window-rule 合并进 `~/.config/niri/config.kdl`，
然后 `niri msg action reload-config` 并重开窗口。实测 app-id 为 `com-yunx-app-MainKt`
（RPM 安装的 `.desktop` 已带 `StartupWMClass` 对齐）。

## 6. Noctalia 插件（可选，草案）

见 `packaging/noctalia-plugin/README.md`：RPM 只把插件安装到 `/usr/share/yunx/noctalia-plugin/`，
需要用户手动注册插件源并启用；**该插件未在真实 Noctalia 验证**，失败不影响主功能。

## 7. 排障

| 现象 | 处理 |
| --- | --- |
| 启动即退出/无窗口 | 查看 `~/.local/share/yunx-desktop/files/` 下日志；确认 `scripts/check-linux-env.sh` 必需项齐全 |
| 登录页一直显示"粘贴模式" | JCEF 初始化失败：检查缓存目录权限、磁盘空间，重启应用会重试；详见日志 `jcef.log` |
| 在线预览黑屏 | 确认 `ffplay` 存在（`dnf install ffmpeg-free`）；或改用内置 JavaFX（需 FFmpeg4 兼容库） |
| 没有系统通知 | 确认通知守护在运行（Noctalia 自带；`notify-send test` 可验证） |
| 无法用密钥环档位 | Linux「较为严格」档需要 Secret Service（GNOME Keyring/KWallet）；不可用时该档自动禁用 |
| 下载后无法自动关机 | Linux 走 `systemctl poweroff`，需要 logind/polkit 允许本地会话关机 |

诊断日志：设置 → 通用 → 诊断模式（默认关），开启后写 `~/.local/share/yunx-desktop/diagnostic_logs/`。

## 8. 卸载 / 数据清理

```bash
sudo dnf remove yunx-desktop
rm -rf ~/.local/share/yunx-desktop ~/.cache/yunx-desktop ~/.config/yunx-desktop   # 可选：删除本地数据与偏好
```

## 9. 真实 Niri 会话验证清单（本仓库环境无法执行，交付后逐项确认）

1. [x] 启动/退出正常（已在嵌套 Niri+Noctalia 会话验证，T-024；完整会话仍需确认窗口尺寸/焦点细节）；
2. [x] `niri msg --json windows` 中 app-id 为 `com-yunx-app-MainKt`（T-024）；窗口规则随配置加载，完整会话复测；
3. [x] 系统通知能弹出（T-024 截图中有「YunX 测试通知」弹窗）；
4. [ ] 下载开始时 `systemd-inhibit --list` 能看到抑制项，结束后消失；
5. [ ] 内嵌浏览器能打开登录页并完成一次真实登录（Cookie 持久化跨重启）；
6. [~] 下载核心（HTTP 直链）已在容器内真实验证（96MB、SHA256 一致、暂停/恢复/断点续传，T-025）；**真实网盘账号解析链路**仍需你用账号复测；
7. [ ] 文件/目录选择器与"打开下载目录"可用；
8. [ ] 可选：安装 `compat-ffmpeg4` 后 JavaFX 预览可用；Noctalia 插件按 README 注册并可显示状态。
