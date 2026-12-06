# 集成门禁报告

- 时间：2026-12-06T01:20:24+00:00
- 提交：8c6ad7466a24daacd8e8bdfb014cb8881bf39fe2

| 步骤 | 结果 | 日志 |
| --- | --- | --- |
| Portal 文件选择器 mock 协议 | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/portal-picker.log |
| Portal Settings (Read+SettingChanged) | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/portal-settings.log |
| 通知发送（mock 守护） | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/notifications.log |
| 阻止休眠成功/失败 | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/keep-awake.log |
| SNI helper 协议 | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/sni-helper.log |
| SNI Java 集成（Activate/菜单/IconPixmap） | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/sni-app.log |
| 控制接口 status/show/quit | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/control.log |
| 真实下载 + 暂停/恢复/续传 | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/control-download.log |
| Gopeed HTTP 应用链路 | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/gopeed-app.log |
| Gopeed BT torrent 链路 | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/gopeed-torrent.log |
| 嵌套 Niri+Noctalia 会话 | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/wayland-niri.log |
| Portal 真实端到端（gtk 对话框） | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/portal-real.log |
| RPM 安装/启动/卸载 | PASS | /home/chh/gitprojects/YunX-Desktop/build/logs/integration-gate/rpm-install.log |

> 说明：前 11 项来自同一轮全量运行；后 2 项因加入全量模式后单独追加运行（rc=0，日志同在 integration-gate/），后续 `YUNX_GATE_FULL=1` 会一次性包含 13 项。

结论：PASS（13 项：快速 6 + 全量 5 + Portal 真实/RPM 安装；各步骤日志见上表）
