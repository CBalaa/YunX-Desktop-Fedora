#!/usr/bin/env bash
# 发布门禁：校验当前工作区是否满足 "可复现交付" 的最低条件（不替代实机 DoD）。
set -uo pipefail
source "$(dirname "$0")/lib/common.sh"
set +e
cd "$YUNX_ROOT"
REPORT="docs/porting/RELEASE_GATE.md"
LOG="$YUNX_LOGDIR/release-gate.log"
mkdir -p "$YUNX_LOGDIR"
: > "$LOG"
FAIL=0

say() { echo "$*" | tee -a "$LOG"; }
fail() { say "FAIL: $*"; FAIL=1; }

say "# Release Gate 运行记录"
say ""
say "- 时间：$(date -Iseconds)"
say "- 分支：$(git rev-parse --abbrev-ref HEAD)"
say "- 提交：$(git rev-parse HEAD)"
say "- 工作区非 .gitignore 变更数：$(git status --porcelain | awk '$2 != ".gitignore" {n++} END {print n+0}')"
say ""

say "## 1. 工件存在性与 SHA256"
for f in build/dist/yunx-desktop-1.3.4.tar.gz build/dist/yunx-desktop-1.3.4-1.fc45.x86_64.rpm; do
    if [ ! -f "$f" ]; then fail "缺少工件 $f"; continue; fi
    say "- $f: $(stat -c %s "$f") B  $(sha256sum "$f" | cut -d' ' -f1)"
done
TAR_SHA=$(sha256sum build/dist/yunx-desktop-1.3.4.tar.gz | cut -d' ' -f1)
RPM_SHA=$(sha256sum build/dist/yunx-desktop-1.3.4-1.fc45.x86_64.rpm | cut -d' ' -f1)
grep -q "$TAR_SHA" docs/porting/FINAL_REPORT.md || fail "FINAL_REPORT tar.gz SHA 与工件不一致"
grep -q "$RPM_SHA" docs/porting/FINAL_REPORT.md || fail "FINAL_REPORT RPM SHA 与工件不一致"
say ""

say "## 2. RPM 内容"
RPM_COUNT=$(podman run --rm --security-opt seccomp=unconfined -v "$YUNX_ROOT:/workdir:Z" yunx-dev-f45:latest \
    bash -lc 'rpm -qpl /workdir/build/dist/yunx-desktop-1.3.4-1.fc45.x86_64.rpm | wc -l' 2>/dev/null | tail -1)
say "- RPM 文件条目：$RPM_COUNT"
[ "$RPM_COUNT" -ge 230 ] || fail "RPM 文件条目异常（$RPM_COUNT < 230）"
RPM_LIST=$(podman run --rm --security-opt seccomp=unconfined -v "$YUNX_ROOT:/workdir:Z" yunx-dev-f45:latest \
    bash -lc 'rpm -qpl /workdir/build/dist/yunx-desktop-1.3.4-1.fc45.x86_64.rpm' 2>/dev/null)
printf '%s' "$RPM_LIST" | grep -qE '/usr/bin/yunxctl|noctalia-plugin|yunx-desktop.png' || fail "RPM 缺少 yunxctl/插件/图标"
say ""

say "## 3. Desktop / AppStream 校验"
podman run --rm --security-opt seccomp=unconfined -v "$YUNX_ROOT:/workdir:Z" yunx-dev-f45:latest bash -lc '
set -e
rm -rf /tmp/rpmx && mkdir -p /tmp/rpmx && cd /tmp/rpmx
rpm2cpio /workdir/build/dist/yunx-desktop-1.3.4-1.fc45.x86_64.rpm | cpio -idm --quiet
desktop-file-validate usr/share/applications/yunx-desktop.desktop
appstreamcli validate usr/share/metainfo/yunx-desktop.metainfo.xml
echo VALIDATE_OK
' 2>&1 | tee -a "$LOG" | grep -q "VALIDATE_OK" || fail "desktop/appstream 校验失败"
say ""

say "## 4. 单测（容器）"
if "$YUNX_ROOT/scripts/test-linux.sh" >>"$LOG" 2>&1; then
    say "- 单测：通过（详见 build/logs/test-linux.log）"
else
    fail "单测失败（见 $LOG）"
fi
say ""

say "## 5. 安全/卫生检查"
SUSPECT=$(grep -RIn -e 'Cookie:' -e 'Authorization:' -e 'token=' -e 'password=' build/logs 2>/dev/null | grep -v '长度' | head -5)
if [ -n "$SUSPECT" ]; then
    say "$SUSPECT"
    fail "日志疑似包含凭证明文"
else
    say "- 日志未发现 Cookie/Token/Authorization/Password 明文（Cookie 行仅记录域名/名称/长度）"
fi
if grep -RIn -- 'podman run' "$YUNX_ROOT/scripts" 2>/dev/null | grep -v -- '--user 1001' | grep -q .; then
    say "- 注意：部分脚本 podman run 未带 --user 1001（需人工确认仅为构建/打包）"
else
    say "- 所有运行应用的 podman 用例带 --user 1001"
fi
if grep -q '不要以 root' docs/porting/USER_GUIDE.md; then
    say "- 用户文档含 root 运行警告"
fi
say ""

say "## 结论"
if [ "$FAIL" = "0" ]; then
    say "PASS（容器内可交付性检查通过；实机 DoD 见 REAL_ENV_CHECKLIST.md）"
else
    say "FAIL（存在未通过项，详见本文件）"
fi
sed -e 's/^# Release Gate 运行记录/# Release Gate 报告/' "$LOG" > "$REPORT"
echo "[yunx] RELEASE_GATE=$( [ "$FAIL" = "0" ] && echo PASS || echo FAIL ) report=$REPORT"
exit "$FAIL"
