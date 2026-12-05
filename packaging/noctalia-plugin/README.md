# Noctalia 插件（YunX Desktop）

用途：在 Noctalia v5 状态栏/面板中显示 YunX 运行状态，并可从面板把主窗口置前。

## 目录结构（Noctalia path 源约定）

```text
noctalia-plugin/            ← 插件源根目录（`plugins source add ... path` 指向这里）
└── desktop/                ← 单插件目录：名字必须是 id 中 / 之后的部分（不能写成 yunx/desktop/）
    ├── plugin.toml
    ├── bridge.luau
    ├── widget.luau
    ├── panel.luau
    ├── thumbnail.webp
    └── translations/en.json
```

RPM 会把整棵源目录安装到 `/usr/share/yunx/noctalia-plugin/`（不会自动启用）。

## 启用命令

```bash
noctalia plugins lint /usr/share/yunx/noctalia-plugin/desktop        # 离线校验清单
noctalia msg plugins source add yunx path /usr/share/yunx/noctalia-plugin
noctalia msg plugins update yunx
noctalia msg plugins list | grep yunx/desktop
noctalia msg plugins enable yunx/desktop
noctalia msg plugin yunx/desktop:bridge all state "42	download"    # 推一条状态
noctalia msg panel-toggle yunx/desktop:downloads                   # 打开面板
noctalia msg plugins disable yunx/desktop                          # 卸载插件
noctalia msg plugins source remove yunx
```

## 已验证 / 未验证（截至本次移植）

- [x] `noctalia plugins lint`：**0 errors, 0 warnings**（容器内 Noctalia 5.6.0 离线 lint，2026-12-05）；
- [x] `source add` / `update` 可用；补齐 `icon`/`thumbnail.webp` 后 `plugins list` 显示 `yunx/desktop [yunx] 1.0.0 disabled`；
- [x] `plugins enable` 成功（修复 path 源目录命名后）：日志显示 enabling plugin / loaded plugin (3 entries) / started service yunx/desktop:bridge；
- [x] `noctalia msg plugin yunx/desktop:bridge all state ...` 返回 `ok: dispatched 1`（事件已派发到服务）；
- [x] 面板渲染已验证（`panel-toggle yunx/desktop:downloads` → `ok`，截图 `build/logs/noctalia-panel-shot.png` 显示标题/状态/按钮）；
- [x] bridge 服务每秒轮询 `yunxctl status --format tsv` 并发布到 `noctalia.state`（日志 `bridge got stdout`）；
- [x] 状态栏部件已在嵌套会话验证（`config-set bar.default.end` 加入 `yunx/desktop:status`，截图显示 `YunX ●` 部件，T-035）；
- [x] 部件事件路径已验证：`msg plugin yunx/desktop:status all show` → `dispatched 1` → widget onIpc 执行 `yunxctl show` 并切回应用焦点（T-039）；真实鼠标点击仍待真人确认；
- [ ] Noctalia 版本演进后需重跑 lint 与启用流程（`plugin_api` 门控会随版本变化）。

## 关键约定（踩坑记录）

- path 源中插件目录名必须是插件 id 的后半段：`id = "yunx/desktop"` → 目录 `desktop/`；写成 `yunx/desktop/` 时 Noctalia 会去找 `<源根>/desktop/plugin.toml` 并报 `parse error: File could not be opened for reading`（KI-011，已修复）；

## 说明

- 插件只通过 `yunxctl` 读取状态/打开窗口，不直接访问账号、Cookie、Token；
- 面板/部件的 UI 字段名以 Noctalia declarative-ui 文档为准（本仓库不保证与未来版本兼容）；
- 若宿主未安装本插件，应用照常工作（插件是可选增强）。
