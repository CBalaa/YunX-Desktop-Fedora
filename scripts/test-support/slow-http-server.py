#!/usr/bin/env python3
"""测试用限速 HTTP 文件服务器：支持 HEAD / 单段 Range / 全局速率限制，用于验证下载核心。

用法：slow-http-server.py <file> <port> <bytes-per-second>
仅监听 127.0.0.1，供本地测试使用；不用于生产。
"""
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

FILE = sys.argv[1]
PORT = int(sys.argv[2])
RATE = int(sys.argv[3])
SIZE = os.path.getsize(FILE)
CHUNK = 256 * 1024

lock = threading.Lock()
next_slot = [time.monotonic()]


def throttle(nbytes):
    with lock:
        now = time.monotonic()
        start = max(now, next_slot[0])
        duration = nbytes / float(RATE)
        next_slot[0] = start + duration
    delay = start - time.monotonic()
    if delay > 0:
        time.sleep(delay)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        sys.stderr.write("%s - %s\n" % (self.address_string(), fmt % args))

    def _parse_range(self):
        header = self.headers.get("Range")
        if not header:
            return None
        try:
            unit, _, spec = header.partition("=")
            if unit.strip().lower() != "bytes":
                return None
            start_s, _, end_s = spec.partition("-")
            start = int(start_s) if start_s.strip() else 0
            end = int(end_s) if end_s.strip() else SIZE - 1
            if start < 0 or end >= SIZE or start > end:
                return None
            return start, end
        except ValueError:
            return None

    def _send_headers(self, start, end):
        length = end - start + 1
        if start == 0 and end == SIZE - 1:
            self.send_response(200)
        else:
            self.send_response(206)
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, SIZE))
        self.send_header("Content-Length", str(length))
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()

    def do_HEAD(self):
        self._send_headers(0, SIZE - 1)

    def do_GET(self):
        if self.path.split("?")[0] != "/slow.bin":
            self.send_error(404)
            return
        rng = self._parse_range()
        start, end = rng if rng else (0, SIZE - 1)
        self._send_headers(start, end)
        with open(FILE, "rb") as f:
            f.seek(start)
            pos = start
            while pos <= end:
                want = min(CHUNK, end - pos + 1)
                data = f.read(want)
                if not data:
                    break
                self.wfile.write(data)
                throttle(len(data))
                pos += len(data)


if __name__ == "__main__":
    httpd = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    httpd.daemon_threads = True
    print("slow http server: %s port=%d rate=%d size=%d" % (FILE, PORT, RATE, SIZE), flush=True)
    httpd.serve_forever()
