# Niri 窗口规则（Phase 6.2）

把 `yunx-desktop.kdl` 里的 `window-rule` 合并进 `~/.config/niri/config.kdl` 后重新加载配置
（`niri msg action reload-config`），再重开应用窗口使规则生效。

## 事实与证据

- app-id 来源：JVM/AWT 由主类 `com.yunx.app.MainKt` 推导 WM_CLASS，实测值为 `com-yunx-app-MainKt`
  （证据：`scripts/probe-window-identity.sh` → `build/logs/window-identity.log`：
  `xdotool getwindowclassname` 输出 `com-yunx-app-MainKt`）。
- Niri 对 X11/XWayland 应用取 WM_CLASS 的 class 段作为 app-id；JVM 目前只能经 XWayland 运行
  （Compose/Skiko 1.7.3 的 Linux AWT 后端仍是 X11/GLX，见 `docs/porting/research/DESKTOP_INTEGRATION.md` §7）。
- RPM 安装的 `.desktop` 已设置 `StartupWMClass=com-yunx-app-MainKt`，与 niri 的 app-id 一致。

## 验证命令（真实 Niri 会话；本环境未执行）

```bash
niri msg --json windows | grep -i yunx
niri msg pick-window                # 点击应用窗口，输出其 app-id/title
```

若实测 app-id 与上面不一致（例如将来 JVM 改动 WM_CLASS 推导规则），把规则里的正则同步改掉即可；
应用侧无法在运行期修改 WM_CLASS（受 AWT 实现限制，详见研究文档 §7.5）。
