#!/usr/bin/env python3
"""Saves the pictures printed in a "Guide pictures" job's log: get_pictures.py <log file> <folder>."""
import base64, os, re, sys

os.makedirs(sys.argv[2], exist_ok=True)
name, data = None, []
for line in open(sys.argv[1], encoding="utf-8"):
    line = re.sub(r"^\ufeff?\S+Z ", "", line.rstrip())
    if re.fullmatch(r"BEGIN [\w-]+\.jpg", line):
        name, data = line[6:], []
    elif name and line == f"END {name}":
        with open(os.path.join(sys.argv[2], name), "wb") as f:
            f.write(base64.b64decode("".join(data)))
        name = None
    elif name:
        data.append(line.strip())
