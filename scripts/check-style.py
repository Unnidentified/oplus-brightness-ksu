#!/usr/bin/env python3
"""Reject em dashes, en dashes and emoji in repo text files.

Same rule as the other repos. Binary files and build output are skipped.
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP_DIRS = {".git", "dist", "__pycache__"}
SKIP_EXT = {".png", ".jpg", ".jpeg", ".zip", ".bin"}
BAD = {"\u2014": "em dash", "\u2013": "en dash"}


def is_emoji(ch):
    o = ord(ch)
    return (
        0x1F300 <= o <= 0x1FAFF
        or 0x2600 <= o <= 0x27BF
        or o in (0xFE0F, 0x2764)
    )


failures = []
for dirpath, dirnames, filenames in os.walk(ROOT):
    dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
    for name in filenames:
        if os.path.splitext(name)[1].lower() in SKIP_EXT:
            continue
        path = os.path.join(dirpath, name)
        try:
            text = open(path, encoding="utf-8").read()
        except (UnicodeDecodeError, OSError):
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            for ch in line:
                if ch in BAD or is_emoji(ch):
                    rel = os.path.relpath(path, ROOT)
                    failures.append(f"{rel}:{lineno}: {BAD.get(ch, 'emoji')}")
                    break

if failures:
    print("\n".join(failures))
    sys.exit(1)
print("style check passed")
