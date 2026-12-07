#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""平衡报表：跑全机器人自对弈，按武将 / 身份统计胜率。

用法：
    python tools/balance_report.py            # 60 局，写 balance_report.md
    python tools/balance_report.py --keep     # 保留 .balance_raw.txt 原始行

数据源是 shanji_godot/tests/balance_collect.gd（固定种子、不进发布闸门）。
它逐行输出 BAL|seed|mode|pid|hero|role|result，本脚本只做汇总：
    - 武将胜率：样本数、胜场、胜率（按时局从高到低；样本 < 5 的标注「样本少」）
    - 身份胜率：只统计身份局，看主公/忠臣/反贼/内奸哪边强
    - 总体：多少局分出胜负、多少局未分胜负（卡死或提前中断）
"""
import argparse
import os
import re
import subprocess
import sys
from collections import defaultdict
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT_DIR = ROOT / "shanji_godot"
GODOT_EXE = ROOT / "godot_test" / "自检.exe"
REPORT = ROOT / "balance_report.md"
RAW = ROOT / ".balance_raw.txt"

BAL_RE = re.compile(r"^BAL\|(\d+)\|(\w+)\|([^|]*)\|([^|]*)\|([^|]*)\|(-?\d+)$")


def env_for_godot() -> dict:
    env = os.environ.copy()
    appdata = ROOT / ".godot_appdata"
    appdata.mkdir(exist_ok=True)
    env["APPDATA"] = str(appdata)
    return env


def collect(keep: bool) -> list:
    proc = subprocess.run(
        [str(GODOT_EXE), "--headless", "--path", str(GODOT_DIR),
         "--script", "res://tests/balance_collect.gd"],
        cwd=ROOT, env=env_for_godot(), timeout=600,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace",
    )
    rows = []
    for line in proc.stdout.splitlines():
        m = BAL_RE.match(line.strip())
        if m:
            seed, mode, pid, hero, role, result = m.groups()
            rows.append({
                "seed": int(seed), "mode": mode, "pid": pid,
                "hero": hero, "role": role, "result": int(result),
            })
    if keep:
        RAW.write_text(proc.stdout, encoding="utf-8")
    return rows


def pct(wins: int, n: int) -> str:
    return "—" if n == 0 else f"{wins * 100.0 / n:.0f}%"


def build_report(rows: list) -> str:
    games = {r["seed"] for r in rows}
    decided = {r["seed"] for r in rows if r["result"] in (0, 1)}
    undecided = len(games) - len(decided)

    hero_stats = defaultdict(lambda: [0, 0])   # hero -> [samples, wins]
    role_stats = defaultdict(lambda: [0, 0])   # role -> [samples, wins]（仅身份局）
    mode_stats = defaultdict(lambda: [0, 0])   # mode -> [samples, wins]
    for r in rows:
        if r["result"] == -1:
            continue
        for table, key in ((hero_stats, r["hero"]), (mode_stats, r["mode"])):
            table[key][0] += 1
            table[key][1] += r["result"]
        if r["mode"] == "identity" and r["role"]:
            role_stats[r["role"]][0] += 1
            role_stats[r["role"]][1] += r["result"]

    lines = [
        f"# 平衡报表（{datetime.now().strftime('%Y-%m-%d %H:%M')}）",
        "",
        f"- 对局数：{len(games)}（分出胜负 {len(decided)}，未分胜负 {undecided}）",
        "- 数据源：`shanji_godot/tests/balance_collect.gd`（固定种子全机器人自对弈）",
        "- 注意：机器人不是高手，胜率只反映「机器人应对水平下的强弱」，绝对值别当真，",
        "  看相对排序和极端值即可；样本 < 5 的武将先别下结论。",
        "",
        "## 武将胜率",
        "",
        "| 武将 | 样本 | 胜 | 胜率 |",
        "|---|---:|---:|---:|",
    ]
    for hero, (n, w) in sorted(hero_stats.items(), key=lambda kv: -(kv[1][1] / max(1, kv[1][0]))):
        flag = "（样本少）" if n < 5 else ""
        lines.append(f"| {hero} | {n} | {w} | {pct(w, n)}{flag} |")

    lines += ["", "## 身份胜率（仅身份局）", "", "| 身份 | 样本 | 胜 | 胜率 |", "|---|---:|---:|---:|"]
    order = {"主公": 0, "忠臣": 1, "反贼": 2, "内奸": 3}
    for role, (n, w) in sorted(role_stats.items(), key=lambda kv: order.get(kv[0], 9)):
        lines.append(f"| {role} | {n} | {w} | {pct(w, n)} |")

    lines += ["", "## 模式样本", "", "| 模式 | 样本 | 胜率 |", "|---|---:|---:|"]
    for mode, (n, w) in sorted(mode_stats.items()):
        lines.append(f"| {mode} | {n} | {pct(w, n)} |")

    lines += ["", "## 怎么用", "",
              "- 武将胜率持续高于 55% 或低于 40%（且样本 ≥ 10），优先怀疑数值或技能时机。",
              "- 身份局主公胜率明显偏高/偏低，说明人数与身份配比需要调。",
              "- 调完规则后重跑本脚本，对比前后表格；要固定对比可把本文件提交进 git。", ""]
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description="平衡报表")
    ap.add_argument("--keep", action="store_true", help="保留原始输出 .balance_raw.txt")
    args = ap.parse_args()

    if not GODOT_EXE.is_file():
        print(f"找不到 Godot 可执行文件：{GODOT_EXE}", file=sys.stderr)
        return 1
    rows = collect(args.keep)
    if not rows:
        print("没有采集到 BAL 行，先确认 balance_collect.gd 能单独跑通。", file=sys.stderr)
        return 1
    report = build_report(rows)
    REPORT.write_text(report, encoding="utf-8")
    print(report)
    print(f"\n报表已写入 {REPORT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
