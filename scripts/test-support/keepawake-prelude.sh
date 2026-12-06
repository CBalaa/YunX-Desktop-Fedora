#!/usr/bin/env bash
# keep-awake 测试：用假 systemd-inhibit 替换 PATH（不触碰真实 logind）。
set -euo pipefail
mkdir -p /tmp/fake-bin
cat >/tmp/fake-bin/systemd-inhibit <<'EOF'
#!/bin/sh
echo "started $(date +%s)" >> /tmp/inhibit-marker
mode=$(cat /tmp/inhibit-mode 2>/dev/null || echo success)
if [ "$mode" = "fail" ]; then
    echo "failed $(date +%s)" >> /tmp/inhibit-marker
    exit 1
fi
exec sleep 1000
EOF
chmod +x /tmp/fake-bin/systemd-inhibit
export PATH="/tmp/fake-bin:$PATH"
rm -f /tmp/inhibit-marker
: > /tmp/inhibit-mode
echo "[prelude] fake systemd-inhibit 就绪 PATH=$PATH"
