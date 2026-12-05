#!/usr/bin/env python3
"""从 stdin 读取 JSON 对象并输出指定字段：json-field.py <field>。失败退出码 2。"""
import json
import sys

try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(2)
value = data.get(sys.argv[1], "")
print(value)
