# Release Gate 报告

- 时间：2026-12-06T00:20:25+00:00
- 分支：port/linux-x86_64
- 提交：8a43d59ba383a9a0358f2831f15d979274d63099
- 工作区非 .gitignore 变更数：2

## 1. 工件存在性与 SHA256
- build/dist/yunx-desktop-1.3.4.tar.gz: 240519746 B  5e38284e13cf4415b7cfd223f65a53cf7846143ebf21705e7c8f67063d702646
- build/dist/yunx-desktop-1.3.4-1.fc45.x86_64.rpm: 229986781 B  8da0897ed59d645b3ae16534d291d6971e705ca724553cb167f2c035eeeee08d

## 2. RPM 内容
- RPM 文件条目：238

## 3. Desktop / AppStream 校验
usr/share/applications/yunx-desktop.desktop: hint: value "Network;FileTransfer;Utility;" for key "Categories" in group "Desktop Entry" contains more than one main category; application might appear more than once in the application menu
I: com.yunx.YunXDesktop:5: summary-first-word-not-capitalized
I: com.yunx.YunXDesktop:6: description-first-word-not-capitalized

✔ Validation was successful: infos: 2, pedantic: 1
VALIDATE_OK

## 4. 单测（容器）
Starting a Gradle Daemon, 3 busy and 1 incompatible and 7 stopped Daemons could not be reused, use --status for details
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

BUILD SUCCESSFUL in 8s
9 actionable tasks: 9 up-to-date
[yunx] 测试日志：/home/chh/gitprojects/YunX-Desktop/build/logs/test-linux.log
- 单测：通过（详见 build/logs/test-linux.log）

## 5. 安全/卫生检查
- 日志未发现 Cookie/Token/Authorization/Password 明文（Cookie 行仅记录域名/名称/长度）
- 注意：部分脚本 podman run 未带 --user 1001（需人工确认仅为构建/打包）

## 结论
PASS（容器内可交付性检查通过；实机 DoD 见 REAL_ENV_CHECKLIST.md）
