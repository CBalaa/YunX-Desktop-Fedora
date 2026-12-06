# 实机验收清单（Fedora + Niri + Noctalia）

本文件用于在**真实 Fedora 桌面**（非容器）上完成 plan §7 Definition of Done 的剩余验收项。
容器内已验证的项见 TEST_REPORT.md；带「需实机」的项必须在本机执行后勾选，不得以容器结果替代。

## 0. 前置

- Fedora 45 x86_64，Niri + Noctalia 会话（niri-session 启动，systemd 用户实例正常）
- 安装 RPM：`sudo dnf install ./yunx-desktop-1.3.4-1.fc45.x86_64.rpm`
- 启动：`yunx-desktop`（或桌面入口「云析 YunX-Desktop」）
- 辅助：`yunxctl` 在 PATH（RPM 安装到 /usr/bin/yunxctl）
- 依赖检查：`python3 -c "import dbus, gi"`（Portal/SNI helper 需要；缺失时应用自动回退）

## 1. 启动与窗口

| 项 | 命令/操作 | 期望 |
| --- | --- | --- |
| 冷启动 | `yunx-desktop` | 主窗口出现、无崩溃；平铺在 Niri 中时内容随窗口尺寸铺满、无右侧/底部黑边（T-048） |
| 窗口 resize | 平铺→放大/缩小、浮动→拖拽改变尺寸 | 内容每次重排、无黑边/裁切/残影；引导页底部按钮可见 |
| app-id | `niri msg --json windows` | 窗口 app_id = com-yunx-app-MainKt |
| 单实例 | 再次执行 `yunx-desktop` | 第二实例退出，第一实例窗口被聚焦（`niri msg --json focused-window`） |
| 控制接口 | `yunxctl status` | JSON 含 running:true、版本 1.3.4 |
| 退出 | `yunxctl quit` | 进程正常退出、无残留子进程（`pgrep -af yunx`、`pgrep -x gopeed`） |

## 2. 通知 / 托盘（Noctalia）

| 项 | 命令/操作 | 期望 |
| --- | --- | --- |
| 系统通知 | 应用内任意触发通知（下载完成等） | Noctalia 通知弹出；非 Noctalia 环境退回 notify-send |
| SNI 托盘注册 | 启动应用后超时检查 watcher 属性（见 TEST_REPORT T-040 命令） | 列表含 org.kde.StatusNotifierItem-<pid>-1/StatusNotifierItem |
| 托盘图标 | 查看 Noctalia 状态栏 tray 区域 | 可见 YunX 图标（容器截图未能确认，需肉眼） |
| 托盘菜单 | 右键/点击托盘图标 | 出现「显示主窗口 / 退出」；点击「显示」窗口到前台，点击「退出」应用正常退出 |
| 无托盘降级 | 停用 Noctalia tray 组件后启动应用 | 不展示「关闭到托盘」相关选项，关闭时弹退出确认（不得把唯一窗口隐藏） |

## 3. 文件选择器（XDG Portal）

| 项 | 命令/操作 | 期望 |
| --- | --- | --- |
| Portal 可用性 | 启动应用后 `gdbus introspect --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop` | 含 FileChooser 接口 |
| 应用内选目录 | 设置 → 下载目录 → 选择文件夹 | 弹出系统原生 Portal 对话框；选择后路径生效 |
| 应用内选文件 | 导入备份 → 选择文件 | 同上；取消时无异常 |
| 另存为 | 导出备份 | 原生保存对话框；扩展名/文件名正确 |
| 回退 | 临时停止 xdg-desktop-portal 后重复上述操作 | 回退 Swing/AWT 对话框；功能不中断（`YUNX_PORTAL_PICKER=0` 可强制回退） |

## 4. 下载核心（真实网盘账号）

> 这是 plan §7 的必验项，需要你自己的网盘账号 Cookie。

| 项 | 操作 | 期望 |
| --- | --- | --- |
| 登录/账号 | 设置 → 账号，登录各网盘（夸克/UC/百度/115/139/迅雷等） | 登录态保存；重启后仍有效（Secret Service / 文件权限降级路径） |
| 解析 | 粘贴真实分享链接，选择保存目录 | 正确列出文件与大小；需要提取码的能输入 |
| 下载 | 开始下载 1 个 ≥100MB 文件 | 进度增长；`yunxctl tasks` 可见 |
| 暂停/继续 | `yunxctl pause <id>` / `resume <id>` | 暂停后进度冻结；继续后完成 |
| 断点续传 | 暂停 → 退出应用 → 重启 → 继续 | 不从头开始；最终文件完整 |
| 校验 | 对比源站文件大小/SHA256 | 一致 |
| 失败提示 | 断网/无效链接 | 明确错误信息，不静默失败 |

## 5. Gopeed 引擎（P2P）

| 项 | 操作 | 期望 |
| --- | --- | --- |
| 导入内核 | 设置 → 下载 → 下载引擎，导入官方 Linux 内核 zip | 显示已安装；引擎可启动 |
| HTTP 任务 | 切换引擎后下载一个 HTTP 文件 | 完成、哈希一致（容器内 T-030 已验证同类链路） |
| .torrent | 拖入/选择种子文件（含 web seed 或本地做种） | 完成、哈希一致（容器内 T-031 已验证 web seed 链路） |
| 磁力/DHT | 添加公开磁力链接 | 有 peer/进度并完成；容器网络探测无进度（T-041 环境限制），必须在实机复测 |
| 引擎退出 | 应用退出 | gopeed 子进程退出，无残留 |

## 6. 桌面细节

| 项 | 操作 | 期望 |
| --- | --- | --- |
| 输入法 | 在搜索框/表单输入中文（fcitx5/ibus） | 候选框正常、无错位 |
| HiDPI | 设置缩放 1.5/2，重启应用 | 文字/图标清晰，无模糊或裁切 |
| 真实 GPU | 使用默认渲染（勿设 `YUNXPC_RENDER_API=SOFTWARE`） | 界面流畅、JCEF 页面正常 |
| 深色主题 | 切换系统深浅色 | 应用跟随/可手动切换，无闪烁 |
| 外部打开 | 下载目录「打开」 | 文件管理器打开对应目录 |
| 保持唤醒 | 下载时锁屏/挂起 | 下载期间系统不自动休眠（systemd-inhibit）；退出后释放 |
| 会话退出 | niri-session 注销/重启 | 应用正常退出、数据库 WAL 落盘、无残留锁 |

## 7. 记录方式

- 每项完成后在 TEST_REPORT.md 追加一行（编号 T-1xx，环境=实机 Fedora+Niri，结果+证据路径）。
- 失败项保留原始错误信息（不修改日志脱敏规则：Cookie/Token 值不得写入日志）。
- 全部勾选后，按 plan §8 更新 FINAL_REPORT.md 并判定 DoD。
