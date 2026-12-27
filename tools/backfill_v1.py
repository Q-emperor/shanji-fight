#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""旧入口（保留兼容）：等价于 `backfill_history.py --line v1`。

日常补传历史版本请直接用 `tools/backfill_history.py`。
"""
import sys

from backfill_history import main


if __name__ == "__main__":
    sys.exit(main(["--line", "v1", *sys.argv[1:]]))
