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

结论：PASS（快速 6 项 + 可选全量项全部通过）
