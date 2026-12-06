# Release Gate 报告

- 时间：2026-12-06T03:36:06+00:00
- 分支：port/linux-x86_64
- 提交：7865111e1cf6a3ad7b5367f01f0a5afcbba4252d
- 工作区非 .gitignore 变更数：13

## 1. 工件存在性与 SHA256
- build/dist/yunx-desktop-1.3.4.tar.gz: 240530067 B  34373aca2de0efa4d4bb1817cb9ca6d2481d2afcb45d7dbb832f5c02763a9e2c
- build/dist/yunx-desktop-1.3.4-1.fc45.x86_64.rpm: 229994156 B  660a2b994319c31ae1e6b95b92b8e27809c7e90f8fd229e346c3f61357761c61

## 2. RPM 内容
- RPM 文件条目：240

## 3. Desktop / AppStream 校验
usr/share/applications/yunx-desktop.desktop: hint: value "Network;FileTransfer;Utility;" for key "Categories" in group "Desktop Entry" contains more than one main category; application might appear more than once in the application menu
I: com.yunx.YunXDesktop:5: summary-first-word-not-capitalized
I: com.yunx.YunXDesktop:6: description-first-word-not-capitalized

✔ Validation was successful: infos: 2, pedantic: 1
VALIDATE_OK

## 4. 单测（容器）
Starting a Gradle Daemon, 2 busy and 1 incompatible and 5 stopped Daemons could not be reused, use --status for details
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
> Task :desktop:compileTestKotlin FROM-CACHE
> Task :desktop:compileTestJava NO-SOURCE
> Task :desktop:assembleTestResources UP-TO-DATE
> Task :desktop:processTestResources UP-TO-DATE
> Task :desktop:testClasses UP-TO-DATE
> Task :desktop:test FROM-CACHE

BUILD SUCCESSFUL in 9s
9 actionable tasks: 2 from cache, 7 up-to-date
[yunx] 测试日志：/home/chh/gitprojects/YunX-Desktop/build/logs/test-linux.log
- 单测：通过（详见 build/logs/test-linux.log）

## 5. 安全/卫生检查
- 日志未发现 Cookie/Token/Authorization/Password 明文（Cookie 行仅记录域名/名称/长度）
- 注意：部分脚本 podman run 未带 --user 1001（需人工确认仅为构建/打包）

## 结论
PASS（容器内可交付性检查通过；实机 DoD 见 REAL_ENV_CHECKLIST.md）
