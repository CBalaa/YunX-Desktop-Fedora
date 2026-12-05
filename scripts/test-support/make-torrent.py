#!/usr/bin/env python3
"""生成带 web seed 的 .torrent（测试用，无 tracker 也能靠 HTTP seed 下载）。

用法：make-torrent.py <file> <out.torrent> <webseed-url>
仅用于本地测试；piece length 256 KiB，SHA1 分片。
"""
import hashlib
import os
import sys

FILE, OUT, WEBSEED = sys.argv[1], sys.argv[2], sys.argv[3]
PIECE = 256 * 1024
SIZE = os.path.getsize(FILE)


def encode(value):
    if isinstance(value, int):
        return b"i%de" % value
    if isinstance(value, bytes):
        return str(len(value)).encode() + b":" + value
    if isinstance(value, str):
        return encode(value.encode())
    if isinstance(value, list):
        return b"l" + b"".join(encode(item) for item in value) + b"e"
    if isinstance(value, dict):
        keys = sorted(value.keys())
        return b"d" + b"".join(encode(key) + encode(value[key]) for key in keys) + b"e"
    raise TypeError(type(value))


pieces = []
with open(FILE, "rb") as handle:
    while True:
        chunk = handle.read(PIECE)
        if not chunk:
            break
        pieces.append(hashlib.sha1(chunk).digest())

info = {
    b"length": SIZE,
    b"name": os.path.basename(FILE),
    b"piece length": PIECE,
    b"pieces": b"".join(pieces),
}
torrent = {
    b"announce": WEBSEED.replace("/slow.bin", "/announce"),
    b"info": info,
    b"url-list": [WEBSEED],
}
try:
    with open(OUT, "wb") as handle:
        handle.write(encode(torrent))
except OSError as exc:
    print("write failed:", exc, file=sys.stderr)
    sys.exit(1)
print("torrent:", OUT, "size:", os.path.getsize(OUT), "infohash:", hashlib.sha1(encode(info)).hexdigest())
