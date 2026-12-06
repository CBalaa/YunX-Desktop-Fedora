#!/usr/bin/env python3
"""探测 Gopeed 引擎对公开 magnet 的 DHT/tracker 连通性（仅测试）。"""
import json
import sys
import time
import urllib.request

PORT = int(sys.argv[1])
MAGNET = sys.argv[2]
BASE = "http://127.0.0.1:" + str(PORT)

req = urllib.request.Request(
    BASE + "/api/v1/tasks",
    data=json.dumps({"req": {"url": MAGNET}, "opts": {"path": "/tmp/magnet-out"}}).encode(),
    headers={"Content-Type": "application/json"},
    method="POST",
)
with urllib.request.urlopen(req, timeout=10) as resp:
    print("create:", resp.read().decode())
time.sleep(2)
last = None
for i in range(30):
    try:
        with urllib.request.urlopen(BASE + "/api/v1/tasks", timeout=5) as resp:
            data = json.load(resp).get("data", [])
    except Exception as exc:
        print("query failed:", exc)
        time.sleep(2)
        continue
    if data:
        task = data[0]
        last = task
        downloaded = task.get("downloaded", task.get("downloadedBytes", 0))
        total = task.get("total", task.get("totalBytes", 0))
        status = task.get("status", "")
        print("tick", i, "status", status, "downloaded", downloaded, "total", total)
        if downloaded and downloaded > 0:
            print("MAGNET_PROGRESS_OK")
            sys.exit(0)
    time.sleep(2)
print("MAGNET_NO_PROGRESS", json.dumps(last)[:400] if last else "no task")
sys.exit(1)
