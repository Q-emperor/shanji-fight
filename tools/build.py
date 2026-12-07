#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""一键发布：校验版本 → 跑全量闸门 → 导出 pck → 打服务器 exe → 同步 dist → 冒烟。

为什么要一个脚本：单机客户端和联机服务器跑的是**同一份 pck**（服务器 exe 通过
host_bridge 拉起同目录的 山鸡杀.exe + 山鸡杀.pck），之前靠手记「pck 几点导的、
server.py 改没改」，10-19 那次就漏同步过。现在只跑这一条命令，产物一定同源。

用法：
    python tools/build.py                  # 全流程（含闸门、含服务器 exe）
    python tools/build.py --skip-gate      # 只重打包（改完素材/脚本快速出包）
    python tools/build.py --skip-server    # 规则没变、只换 pck 时
    python tools/build.py --copy           # 不建硬链接，直接复制（跨盘/异机用）

产物：
    shanji_godot_build/山鸡杀.pck           Godot 导出目录（编辑器那套的老位置）
    dist/山鸡杀.exe + 山鸡杀.pck + 山鸡杀服务器.exe
    dist_new/ 同步一份（老流程留下的镜像目录，保持硬链接以省空间）
"""
import argparse
import hashlib
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "godot_test" / "自检.exe"
PROJ = ROOT / "shanji_godot"
BUILD_DIR = ROOT / "shanji_godot_build"
DIST = ROOT / "dist"
DIST_NEW = ROOT / "dist_new"
TMP = ROOT / ".build_tmp"
SPEC = ROOT / "山鸡杀服务器.spec"
PCK = BUILD_DIR / "山鸡杀.pck"
CLIENT_EXE = BUILD_DIR / "山鸡杀.exe"
SERVER_NAME = "山鸡杀服务器.exe"


def run(cmd, timeout=1800, env=None):
    print("+ " + " ".join(str(c) for c in cmd), flush=True)
    p = subprocess.run([str(c) for c in cmd], cwd=str(ROOT), env=env,
                       timeout=timeout, text=True, encoding="utf-8", errors="replace")
    if p.returncode != 0:
        raise SystemExit("命令失败（exit %d）：%s" % (p.returncode, cmd[0]))
    return p


def godot_env():
    """Godot 子进程写不了工作区外：APPDATA/TEMP 都挪进来，导出才干净。"""
    env = os.environ.copy()
    appdata = ROOT / ".godot_appdata"
    appdata.mkdir(exist_ok=True)
    temp = TMP / "temp"
    temp.mkdir(parents=True, exist_ok=True)
    env["APPDATA"] = str(appdata)
    env["TEMP"] = str(temp)
    env["TMP"] = str(temp)
    return env


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()[:16]


def check_version() -> str:
    run([sys.executable, "tools/bump.py", "--check"], timeout=120)
    return (ROOT / "VERSION").read_text(encoding="utf-8").strip()


def gate():
    run([sys.executable, "tools/verify.py"], timeout=7200)


def export_pck() -> Path:
    BUILD_DIR.mkdir(exist_ok=True)
    TMP.mkdir(exist_ok=True)
    # README 的硬要求：先 --import 再导出，否则 pck 会缺资源导入产物。
    run([GODOT, "--headless", "--path", str(PROJ), "--import"],
        timeout=1800, env=godot_env())
    tmp_pck = TMP / "山鸡杀.pck"
    if tmp_pck.exists():
        tmp_pck.unlink()
    run([GODOT, "--headless", "--path", str(PROJ),
         "--export-pack", "Windows Desktop", str(tmp_pck)],
        timeout=1800, env=godot_env())
    if not tmp_pck.exists() or tmp_pck.stat().st_size < 1_000_000:
        raise SystemExit("pck 导出失败：文件不存在或过小")
    # 先写临时文件再替换，避免把 dist_new 里那个硬链接的旧 inode 原地截断
    os.replace(str(tmp_pck), str(PCK))
    print("pck: %s (%d 字节, %s)" % (PCK, PCK.stat().st_size, sha256(PCK)))
    return PCK


def build_server():
    run([sys.executable, "-m", "PyInstaller", "--noconfirm",
         "--distpath", str(DIST), "--workpath", str(ROOT / "build"),
         str(SPEC)], timeout=3600)
    exe = DIST / SERVER_NAME
    if not exe.exists():
        raise SystemExit("服务器 exe 没打出来：%s" % exe)
    print("server: %s (%d 字节)" % (exe, exe.stat().st_size))


def place(src: Path, dst: Path, copy_mode: bool):
    dst.parent.mkdir(parents=True, exist_ok=True)
    if dst.exists() or dst.is_symlink():
        dst.unlink()
    if copy_mode:
        shutil.copy2(str(src), str(dst))
        return
    try:
        os.link(str(src), str(dst))
    except OSError:
        shutil.copy2(str(src), str(dst))


def stage(copy_mode: bool):
    if not CLIENT_EXE.exists():
        raise SystemExit("找不到客户端 exe：%s（这个文件由 Godot 编辑器导出，脚本不重建）" % CLIENT_EXE)
    for box in (DIST, DIST_NEW):
        box.mkdir(exist_ok=True)
        place(CLIENT_EXE, box / "山鸡杀.exe", copy_mode)
        place(PCK, box / "山鸡杀.pck", copy_mode)
    print("已同步：dist/ 与 dist_new/ 的三件套同源")


def smoke():
    env = godot_env()
    code = subprocess.run(
        [str(DIST / "山鸡杀.exe"), "--headless", "--main-pack", str(DIST / "山鸡杀.pck"), "--quit"],
        cwd=str(ROOT), env=env, timeout=180, text=True,
        encoding="utf-8", errors="replace", capture_output=True,
    )
    log = (code.stdout or "") + (code.stderr or "")
    if code.returncode != 0 or "project.binary" in log and "Can't open" in log:
        print(log[-2000:])
        raise SystemExit("冒烟失败：dist 的 exe+pck 起不来")
    if "Failed to read the root certificate store" in log:
        print("（无害）沙箱里读不到系统证书库，游戏不联网不受影响")
    print("冒烟通过：dist/山鸡杀.exe + 山鸡杀.pck 能加载")


def main() -> int:
    ap = argparse.ArgumentParser(description="山鸡杀一键打包/同步")
    ap.add_argument("--skip-gate", action="store_true", help="跳过全量自检（只建议临时出包时用）")
    ap.add_argument("--skip-server", action="store_true", help="不重打服务器 exe（只换了 pck 时）")
    ap.add_argument("--copy", action="store_true", help="不建硬链接，直接复制文件")
    ap.add_argument("--no-smoke", action="store_true", help="跳过 dist 冒烟")
    args = ap.parse_args()

    version = check_version()
    print("版本：%s" % version)
    if not args.skip_gate:
        print("== 全量闸门 ==")
        gate()
    print("== 导出 pck ==")
    export_pck()
    if not args.skip_server:
        print("== 打服务器 exe ==")
        build_server()
    print("== 同步 dist ==")
    stage(args.copy)
    if not args.no_smoke:
        print("== 冒烟 ==")
        smoke()
    print("完成：%s，dist/ 三件套已同步" % version)
    return 0


if __name__ == "__main__":
    sys.exit(main())
