#!/usr/bin/env python3
"""向真实 Chromium Cookies 库注入一条 v10 加密 Cookie（测试辅助，仅本地）。

用法：inject-chrome-cookie.py <Cookies-db> [host] [name] [value] [password]
默认：.quark.cn / SID / abc123；password 默认 peanuts（无 keyring 的 Chrome 口令），
传 keyring 口令可用于验证 Secret Service 分支。
"""
import hashlib
import os
import sqlite3
import subprocess
import sys
import tempfile

DB = sys.argv[1]
HOST = sys.argv[2] if len(sys.argv) > 2 else ".quark.cn"
NAME = sys.argv[3] if len(sys.argv) > 3 else "SID"
VALUE = sys.argv[4] if len(sys.argv) > 4 else "abc123"
PASSWORD = sys.argv[5] if len(sys.argv) > 5 else "peanuts"

key = hashlib.pbkdf2_hmac("sha1", PASSWORD.encode(), b"saltysalt", 1, 16)
iv = b" " * 16
plain = hashlib.sha256(HOST.encode()).digest() + VALUE.encode()
with tempfile.NamedTemporaryFile(delete=False) as handle:
    handle.write(plain)
    plain_path = handle.name
try:
    result = subprocess.run(
        ["openssl", "enc", "-aes-128-cbc", "-K", key.hex(), "-iv", iv.hex(), "-in", plain_path],
        capture_output=True,
    )
finally:
    os.unlink(plain_path)
if result.returncode != 0:
    print("openssl 加密失败:", result.stderr.decode("utf-8", "replace"), file=sys.stderr)
    sys.exit(1)
encrypted = b"v10" + result.stdout

conn = sqlite3.connect(DB)
conn.execute("DELETE FROM cookies WHERE host_key=? AND name=?", (HOST, NAME))
now = 13300000000000000
conn.execute(
    """INSERT INTO cookies (creation_utc, host_key, top_frame_site_key, name, value, encrypted_value, path, expires_utc,
    is_secure, is_httponly, last_access_utc, has_expires, is_persistent, priority, samesite, source_scheme, source_port,
    last_update_utc, source_type, has_cross_site_ancestor) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)""",
    (now, HOST, "", NAME, "", encrypted, "/", now + 86400000000, 1, 1, now, 1, 1, 1, -1, 2, 443, now, 0, 0),
)
conn.commit()
print("已注入 Cookie:", HOST, NAME, "v10 长度", len(encrypted))
