#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""旧入口（保留兼容）：真正的逻辑已统一到 tools/release.py。

旧用法仍然可用：
    python tools/github_release.py 0.9.0 ..\\历史版本\\0.9.0\\山鸡杀0.9.0朋友版.zip

等价于：
    python tools/release.py publish 0.9.0 --zip <zip> --upload --skip-verify --allow-version-mismatch

注意：旧入口为了兼容旧脚本，跳过全量闸门和 VERSION 一致性检查；日常发版请用
`python tools/release.py publish <版本> --upload`。
"""
import sys

from release import main as release_main


def main() -> int:
    args = sys.argv[1:]
    if len(args) != 2 or args[0] in ("-h", "--help"):
        print("用法：python tools/github_release.py <版本> <朋友版 zip 路径>")
        return 2
    version, zip_path = args
    return release_main([
        "publish", version,
        "--zip", zip_path,
        "--upload",
        "--skip-verify",
        "--allow-version-mismatch",
    ])


if __name__ == "__main__":
    raise SystemExit(main())
