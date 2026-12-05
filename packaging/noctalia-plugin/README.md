# Noctalia 插件（YunX Desktop）

用途：在 Noctalia v5 状态栏/面板中显示 YunX 运行状态，并可从面板把主窗口置前。

## 目录结构（Noctalia path 源约定）

```text
noctalia-plugin/            ← 插件源根目录（`plugins source add ... path` 指向这里）
└── yunx/desktop/           ← 单个插件目录（含 plugin.toml/脚本；lint 传这一层）
    ├── plugin.toml
    ├── bridge.luau
    ├── widget.luau
    └── panel.luau
```

RPM 会把整棵源目录安装到 `/usr/share/yunx/noctalia-plugin/`（不会自动启用）。

## 启用命令

```bash
noctalia plugins lint /usr/share/yunx/noctalia-plugin/yunx/desktop   # 离线校验清单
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
- [x] `source add` / `update` / `list` 在嵌套 Niri+Noctalia 会话中可用（IPC socket 可用）；
- [!] `plugins enable` 实测报 `parse error: File could not be opened for reading`（Noctalia 5.6.0）；插件已按官方 source 结构（catalog.toml + 插件子目录 + translations）整理，仍需对照官方 example 补齐运行时要求后复测（见 docs/porting/KNOWN_ISSUES.md KI-011）；
- [ ] **插件运行时脚本未验证**：官方 example 插件/api 细节未在本仓库实测，`bridge.luau` 中
      `noctalia.runAsync`/`commandExists`/`setUpdateInterval` 等函数名以官方文档为准，若宿主报错需按
      实际版本调整；插件失败不影响主功能（`yunxctl` 与控制 socket 独立可用，见 `scripts/test-control-download.sh`）。
- [ ] Noctalia 版本演进后需重跑 lint 与启用流程（`plugin_api` 门控会随版本变化）。

## 说明

- 插件只通过 `yunxctl` 读取状态/打开窗口，不直接访问账号、Cookie、Token；
- 面板/部件的 UI 字段名以 Noctalia declarative-ui 文档为准（本仓库不保证与未来版本兼容）；
- 若宿主未安装本插件，应用照常工作（插件是可选增强）。
