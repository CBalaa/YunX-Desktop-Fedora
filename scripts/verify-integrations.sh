#!/usr/bin/env bash
# 集成门禁：可复跑的全部 gated 集成测试（容器内，无需实机 GPU/账号）。
set -uo pipefail
source "$(dirname "$0")/lib/common.sh"
set +e
cd "$YUNX_ROOT"
REPORT="docs/porting/INTEGRATION_GATE.md"
LOGDIR="$YUNX_LOGDIR/integration-gate"
mkdir -p "$LOGDIR"
: > "$REPORT"
FAIL=0
SUMMARY="$LOGDIR/summary.log"
: > "$SUMMARY"

say() { echo "$*" | tee -a "$SUMMARY" >> "$REPORT"; }

say "# 集成门禁报告"
say ""
say "- 时间：$(date -Iseconds)"
say "- 提交：$(git rev-parse HEAD)"
say ""
say "| 步骤 | 结果 | 日志 |"
say "| --- | --- | --- |"

run_step() {
    local name="$1" cmd="$2" log="$LOGDIR/$3"
    echo "=== $name ===" | tee -a "$SUMMARY"
    if bash -lc "$cmd" >"$log" 2>&1; then
        say "| $name | PASS | $log |"
    else
        say "| $name | FAIL | $log |"
        FAIL=1
    fi
    tail -5 "$log" >> "$SUMMARY"
}

run_step "Portal 文件选择器 mock 协议" "$YUNX_ROOT/scripts/test-portal-picker.sh" "portal-picker.log"
run_step "Portal Settings (Read+SettingChanged)" "$YUNX_ROOT/scripts/test-portal-settings.sh" "portal-settings.log"
run_step "通知发送（mock 守护）" "$YUNX_ROOT/scripts/test-notifications.sh" "notifications.log"
run_step "阻止休眠成功/失败" "$YUNX_ROOT/scripts/test-keep-awake.sh" "keep-awake.log"
run_step "SNI helper 协议" "$YUNX_ROOT/scripts/test-sni-tray.sh" "sni-helper.log"
run_step "SNI Java 集成（Activate/菜单/IconPixmap）" "$YUNX_ROOT/scripts/test-sni-app.sh" "sni-app.log"

if [ "${YUNX_GATE_FULL:-0}" = "1" ]; then
    run_step "控制接口 status/show/quit" "$YUNX_ROOT/scripts/test-control.sh" "control.log"
    run_step "真实下载 + 暂停/恢复/续传" "$YUNX_ROOT/scripts/test-control-download.sh" "control-download.log"
    run_step "Gopeed HTTP 应用链路" "$YUNX_ROOT/scripts/test-gopeed-app.sh" "gopeed-app.log"
    run_step "Gopeed BT torrent 链路" "$YUNX_ROOT/scripts/test-gopeed-torrent.sh" "gopeed-torrent.log"
    run_step "嵌套 Niri+Noctalia 会话" "$YUNX_ROOT/scripts/test-wayland-niri.sh" "wayland-niri.log"
    run_step "Portal 真实端到端（gtk 对话框）" "$YUNX_ROOT/scripts/test-portal-real.sh" "portal-real.log"
    run_step "RPM 安装/启动/卸载" "$YUNX_ROOT/scripts/test-rpm-install.sh" "rpm-install.log"
fi

say ""
if [ "$FAIL" = "0" ]; then
    say "结论：PASS（快速 6 项 + 可选全量项全部通过）"
else
    say "结论：FAIL（存在失败项，详见日志）"
fi
echo "[yunx] INTEGRATION_GATE=$( [ "$FAIL" = "0" ] && echo PASS || echo FAIL ) report=$REPORT"
exit "$FAIL"
