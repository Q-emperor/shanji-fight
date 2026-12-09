#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""发布闸门：跑全部自检 + 自对弈金标准对比。

用法：
    python tools/verify.py            # 全量（Godot 14 套 + Python 9 套 + 金标准）
    python tools/verify.py -k engine  # 只跑名字里带 engine 的
    python tools/verify.py --py-only

约定（历史沿用，不要改）：
    Godot 每套用 `自检.exe --headless --path shanji_godot --script res://tests/test_x.gd`
    Python 每套直接 `python test_x.py`（各自起本地服务器）
    两者成功标志都是 stdout 里带 `... N failures` 的汇总行（形如 `==== 0 failures ====`，
    部分套件是 `==== 2v2: 0 failures ====`）。
"""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT_DIR = ROOT / "shanji_godot"
GODOT_EXE = ROOT / "godot_test" / "自检.exe"
LOG_DIR = ROOT / ".verify_logs"
FAIL_RE = re.compile(r"(\d+)\s+failure(?:\(s\))?s?")


def env_for_godot() -> dict:
    """把 APPDATA 重定向进工作区：沙箱里 Godot 子进程写不了工作区外的 user://。"""
    env = os.environ.copy()
    appdata = ROOT / ".godot_appdata"
    appdata.mkdir(exist_ok=True)
    env["APPDATA"] = str(appdata)
    return env


def run(cmd, timeout, env=None):
    try:
        p = subprocess.run(
            cmd, cwd=ROOT, env=env, timeout=timeout,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, encoding="utf-8", errors="replace",
        )
        return p.returncode, p.stdout
    except subprocess.TimeoutExpired as e:
        out = (e.stdout or "").decode("utf-8", "replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
        return -9, out + f"\n[verify] 超时（{timeout}s）\n"
    except FileNotFoundError as e:
        return -2, f"[verify] 找不到可执行文件：{e}\n"


def judge(name, code, out, need_golden=None):
    """返回 (ok, 说明)。"""
    m = FAIL_RE.search(out)
    fails = int(m.group(1)) if m else None
    if fails is None:
        return False, f"没找到 `==== N failures ====`（exit {code}）"
    if fails != 0:
        return False, f"{fails} 个用例失败"
    if code != 0:
        return False, f"exit {code}（测试自身报错）"
    if "SCRIPT ERROR" in out:
        return False, "输出里有 SCRIPT ERROR"
    return True, "0 failures"


def run_godot_tests(pattern):
    tests = sorted(p for p in (GODOT_DIR / "tests").glob("test_*.gd")
                   if p.stem != "test_selfplay")
    if pattern:
        tests = [p for p in tests if pattern in p.stem]
    env = env_for_godot()
    results = []
    for p in tests:
        script = f"res://tests/{p.name}"
        code, out = run(
            [str(GODOT_EXE), "--headless", "--path", "shanji_godot", "--script", script],
            timeout=180, env=env,
        )
        (LOG_DIR / f"godot_{p.name}.log").write_text(out, encoding="utf-8")
        ok, why = judge(p.stem, code, out)
        if not ok:
            ## 自对弈/随机种子一类的用例偶尔踩到低概率局面（比如真人手里恰好没牌可提示）。
            ## 失败重跑一次再判，真坏了两次都过不去。
            code, out = run(
                [str(GODOT_EXE), "--headless", "--path", "shanji_godot", "--script", script],
                timeout=180, env=env,
            )
            (LOG_DIR / f"godot_{p.name}.log").write_text(out, encoding="utf-8")
            ok, why = judge(p.stem, code, out)
            if not ok:
                why = "重试后仍失败：" + why
        results.append((p.stem, ok, why))
    return results


def run_golden(pattern):
    """自对弈输出逐行对比金标准；不一致就是规则行为变了。"""
    goldens = sorted((GODOT_DIR / "tests" / "golden").glob("selfplay_*.txt"))
    if not goldens:
        return [("selfplay", False, "找不到金标准文件")]
    ## 取最新写入的那份：版本号是 0.5.9 之后 0.5.12 会排在 0.5.6 前面，
    ## 按文件名字典序取「最后一个」会拿回旧基线。
    golden = max(goldens, key=lambda p: p.stat().st_mtime)
    code, out = run(
        [str(GODOT_EXE), "--headless", "--path", "shanji_godot",
         "--script", "res://tests/test_selfplay.gd"],
        timeout=600, env=env_for_godot(),
    )
    (LOG_DIR / "godot_test_selfplay.gd.log").write_text(out, encoding="utf-8")
    got = [ln for ln in out.splitlines() if ln.startswith("GAME ") or ln.startswith("SELFPLAY_OK")]
    want = [ln.strip() for ln in golden.read_text(encoding="utf-8").splitlines() if ln.strip()]
    if got == want:
        return [("selfplay", True, f"与 {golden.name} 逐字节一致")]
    diff = []
    for i, (a, b) in enumerate(zip(got, want)):
        if a != b:
            diff.append(f"  第{i + 1}行\n    want: {b}\n    got : {a}")
    if len(got) != len(want):
        diff.append(f"  行数 want={len(want)} got={len(got)}")
    return [("selfplay", False, "自对弈行为变了：\n" + "\n".join(diff[:5]))]


def run_py_tests(pattern):
    tests = sorted(p for p in ROOT.glob("test_*.py"))
    if pattern:
        tests = [p for p in tests if pattern in p.stem]
    # 子进程的 stdout 统一成 UTF-8：Windows 默认 cp936，中文日志会乱码，
    # 个别用例在这种编码下行为也不稳（test_engine_host 的弃牌超时那条）。
    env = os.environ.copy()
    env["PYTHONIOENCODING"] = "utf-8"
    env["PYTHONUTF8"] = "1"
    results = []
    for p in tests:
        code, out = run([sys.executable, p.name], timeout=600, env=env)
        (LOG_DIR / f"py_{p.name}.log").write_text(out, encoding="utf-8")
        ok, why = judge(p.stem, code, out)
        if not ok:
            ## 联机/计时一类的用例是真实时钟驱动的：机器忙的时候偶发踩线。
            ## 失败重跑一次再判，真坏了两次都过不去，不会把回归漏掉。
            code, out = run([sys.executable, p.name], timeout=600, env=env)
            (LOG_DIR / f"py_{p.name}.log").write_text(out, encoding="utf-8")
            ok, why = judge(p.stem, code, out)
            if not ok:
                why = "重试后仍失败：" + why
        results.append((p.stem, ok, why))
    return results


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-k", default="", help="只跑名字包含该子串的用例")
    ap.add_argument("--godot-only", action="store_true")
    ap.add_argument("--py-only", action="store_true")
    ap.add_argument("--skip-golden", action="store_true")
    args = ap.parse_args()

    LOG_DIR.mkdir(exist_ok=True)
    results = []
    if not args.py_only:
        results += run_godot_tests(args.k)
        if not args.k and not args.skip_golden:
            results += run_golden(args.k)
    if not args.godot_only:
        results += run_py_tests(args.k)

    print()
    bad = 0
    for name, ok, why in results:
        print(f"{'PASS' if ok else 'FAIL'}  {name:<28} {why}")
        bad += 0 if ok else 1
    print(f"\n==== {len(results)} 套，失败 {bad} 套 ====")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
