#!/usr/bin/env python3
"""测试用 HTTP 服务：响应中带 Set-Cookie，强制浏览器落盘 Cookies 数据库。"""
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1])


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Set-Cookie", "seed=1; Path=/; Max-Age=86400")
        self.end_headers()
        self.wfile.write(b"<html><body>cookie seeded</body></html>")

    def log_message(self, fmt, *args):
        pass


httpd = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
httpd.serve_forever()
