# Release Gate 报告

- 时间：2026-12-06T00:34:53+00:00
- 分支：port/linux-x86_64
- 提交：3f2869fda36b03e4c2973e221619a72a5a1f65bc
- 工作区非 .gitignore 变更数：10

## 1. 工件存在性与 SHA256
- build/dist/yunx-desktop-1.3.4.tar.gz: 240526739 B  39befe81ab02ea7e630274c7a0b46129e3a7784dd8afb9e5dd6dcb27618436e3
- build/dist/yunx-desktop-1.3.4-1.fc45.x86_64.rpm: 229993739 B  f39a232db817e8ba08650e3efae3aa84bbacfce76f7bf57a45d071d469d6b688

## 2. RPM 内容
- RPM 文件条目：238

## 3. Desktop / AppStream 校验
usr/share/applications/yunx-desktop.desktop: hint: value "Network;FileTransfer;Utility;" for key "Categories" in group "Desktop Entry" contains more than one main category; application might appear more than once in the application menu
I: com.yunx.YunXDesktop:5: summary-first-word-not-capitalized
I: com.yunx.YunXDesktop:6: description-first-word-not-capitalized

✔ Validation was successful: infos: 2, pedantic: 1
VALIDATE_OK

## 4. 单测（容器）
Starting a Gradle Daemon, 3 busy and 1 incompatible and 5 stopped Daemons could not be reused, use --status for details
> Task :desktop:checkKotlinGradlePluginConfigurationErrors SKIPPED
> Task :desktop:convertXmlValueResourcesForMain NO-SOURCE
> Task :desktop:copyNonXmlValueResourcesForMain NO-SOURCE
> Task :desktop:prepareComposeResourcesTaskForMain NO-SOURCE
> Task :desktop:generateResourceAccessorsForMain SKIPPED
> Task :desktop:generateActualResourceCollectorsForMain SKIPPED
> Task :desktop:generateAppVersion UP-TO-DATE
> Task :desktop:generateComposeResClass SKIPPED
> Task :desktop:compileKotlin UP-TO-DATE
> Task :desktop:compileJava NO-SOURCE
> Task :desktop:assembleMainResources UP-TO-DATE
> Task :desktop:processResources UP-TO-DATE
> Task :desktop:classes UP-TO-DATE
> Task :desktop:jar UP-TO-DATE
> Task :desktop:convertXmlValueResourcesForTest NO-SOURCE
> Task :desktop:copyNonXmlValueResourcesForTest NO-SOURCE
> Task :desktop:prepareComposeResourcesTaskForTest NO-SOURCE
> Task :desktop:generateResourceAccessorsForTest SKIPPED
> Task :desktop:compileTestKotlin UP-TO-DATE
> Task :desktop:compileTestJava NO-SOURCE
> Task :desktop:assembleTestResources UP-TO-DATE
> Task :desktop:processTestResources UP-TO-DATE
> Task :desktop:testClasses UP-TO-DATE
> Task :desktop:test UP-TO-DATE

BUILD SUCCESSFUL in 9s
9 actionable tasks: 9 up-to-date
[yunx] 测试日志：/home/chh/gitprojects/YunX-Desktop/build/logs/test-linux.log
- 单测：通过（详见 build/logs/test-linux.log）

## 5. 安全/卫生检查
- 日志未发现 Cookie/Token/Authorization/Password 明文（Cookie 行仅记录域名/名称/长度）
- 注意：部分脚本 podman run 未带 --user 1001（需人工确认仅为构建/打包）

## 结论
PASS（容器内可交付性检查通过；实机 DoD 见 REAL_ENV_CHECKLIST.md）
