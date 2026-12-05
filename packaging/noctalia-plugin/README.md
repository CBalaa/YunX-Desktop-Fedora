# Noctalia 插件（草案，未验证）

用途：在 Noctalia v5 状态栏/面板中显示 YunX 运行状态，并可从面板把主窗口置前。

## 事实前提（来自 `docs/porting/research/DESKTOP_INTEGRATION.md`）

- Noctalia v5 **不是** Quickshell（插件语言为 Luau，IPC 为 `noctalia msg`）；
- 宿主只从用户目录 `$XDG_DATA_HOME/noctalia/plugins` 和 git/path 源加载插件，**没有**系统级插件目录；
- 因此 RPM 只把本目录安装到 `/usr/share/yunx/noctalia-plugin/`，**不会**自动生效——需要用户首次启用时执行一次：

```bash
noctalia msg plugins source add yunx path /usr/share/yunx/noctalia-plugin
noctalia msg plugins enable yunx/desktop
```

## 验证步骤（必须在真实 Noctalia 上执行；本仓库 CI/容器内无法验证）

```bash
# 1) 语法/清单校验（Noctalia 自带）
noctalia plugins lint /usr/share/yunx/noctalia-plugin
# 2) 注册插件源并启用
noctalia msg plugins source add yunx path /usr/share/yunx/noctalia-plugin
noctalia msg plugins enable yunx/desktop
# 3) 推一条状态（验证 onIpc/state 链路）
noctalia msg plugin yunx/desktop:bridge all state "$(yunxctl watch --format tsv | head -1)"
# 4) 打开面板
noctalia msg panel-toggle yunx/desktop:downloads
# 5) 卸载
noctalia msg plugins disable yunx/desktop
noctalia msg plugins source remove yunx
```

## 已知不确定点（写作时明确标注，避免把草案当成品）

1. 脚本导出形式（全局函数 vs 返回 table）与 `onEnable`/`update` 的启动时机以官方 example 插件为准；
2. `ui.label`/`ui.button`/`ui.column` 字段名以 declarative-ui 文档为准；
3. `plugin_api=3` 为最低可用级别；若宿主版本更旧会被干净拒绝加载（不会崩溃）。

插件功能失败**不影响应用主功能**：`yunxctl` 与本地 socket 控制接口独立可用（见 `scripts/test-control.sh` 证据）。
