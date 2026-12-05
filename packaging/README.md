# YunX-Linux 打包说明（Phase 8）

产物由 `scripts/package-linux.sh` 在 Fedora 45 容器（`yunx-dev-f45:latest`）内构建：

| 产物 | 说明 |
| --- | --- |
| `build/dist/yunx-desktop-<ver>.tar.gz` | jpackage app-image（含捆绑 JRE）直接打包，解压即用 |
| `build/dist/yunx-desktop-<ver>-<rel>.fc45.x86_64.rpm` | 手写 rpmbuild spec；安装到 `/usr/lib64/yunx-desktop`，入口 `/usr/bin/yunx-desktop` |

## 安装 / 卸载（Fedora 45）

```bash
# RPM（推荐）
sudo dnf install ./yunx-desktop-<ver>-1.fc45.x86_64.rpm
yunx-desktop              # 启动应用
yunxctl status            # 本地控制 CLI
sudo dnf remove yunx-desktop

# tar.gz（便携）
tar xzf yunx-desktop-<ver>.tar.gz
./yunx-desktop-<ver>/app/bin/yunx-desktop
```

## RPM 内容与策略

- 应用本体：`/usr/lib64/yunx-desktop/`（app-image，含 `bin/yunx-desktop`、`lib/runtime`、`app/`）
- 启动链接：`/usr/bin/yunx-desktop`
- 控制 CLI：`/usr/bin/yunxctl`（python3，仅访问本地 Unix socket）
- Desktop Entry：`/usr/share/applications/yunx-desktop.desktop`（`StartupWMClass` 与 Niri app-id 对齐）
- 图标：hicolor 256/48 PNG
- AppStream：`/usr/share/metainfo/yunx-desktop.metainfo.xml`
- 许可证：`/usr/share/licenses/yunx-desktop/LICENSE`（AGPL-3.0）

## 已知事项

- **未在本环境做安装/卸载实测**：安装需要 root 且会改动系统，按任务约束不执行；RPM 只做静态校验（`rpm -qlp` / `rpm -qp --requires` / `desktop-file-validate`）。
- 包体较大（约 230MB）：app-image 内含 JCEF 原生库（约 132MB）。后续可参考 Windows 版 `JcefNativesPacker` 裁剪语言包并改由首启解包，减小发布体积。
- 应用内自动更新在 Linux 禁用，统一走 `dnf upgrade`（ADR-022）。
- 可选集成：RPM 会安装 Noctalia 插件源到 `/usr/share/yunx/noctalia-plugin/`（不会自动启用）；启用步骤与已验证项见 `packaging/noctalia-plugin/README.md`。
