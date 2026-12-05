#!/usr/bin/env python3
"""从 yunxctl tasks 的 JSON 数组里按 id 取字段：task-query.py <id> <field>（stdin 输入 JSON）。
字段：status/percent/done/size/speed/name/error。找不到任务输出空行、退出码 1。
"""
import json
import sys

task_id = int(sys.argv[1])
field = sys.argv[2]
try:
    tasks = json.load(sys.stdin)
except Exception:
    sys.exit(2)
for task in tasks:
    if int(task.get("id", -1)) == task_id:
        value = task.get(field, "")
        print(value)
        sys.exit(0)
sys.exit(1)
