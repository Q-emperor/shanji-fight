#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""一次性维护工具：重建并补传 GitHub 缺失的 V1 历史朋友版。

清单 = 旧本地 `历史版本` 目录里存在、但 GitHub 上缺失的 23 个 V1 版本：
0.3.6–0.3.10、0.4.0–0.4.9、0.5.0、0.5.2–0.5.8。

做法：从 git 取对应提交到 `_v1_build/<版本>` 独立 worktree，用当前同一版
Godot 自检引擎导出 pck（exe 用当前客户端模板，历史 v0.5.1 包已核对同一
sha256），组装 `shanji-fight-<版本>-friends.zip`，再走 tools/release.py 的
GitHub API 逻辑建 Release 并上传朋友版。默认只构建不删除；上传成功后清掉
worktree 与 staging 包（可用 --keep-worktrees / --keep-zips 保留）。

注意：0.4.5 没有独立提交快照；`1f066b2` 是「0.4.5/0.4.6」合并提交，其树里
VERSION=0.4.6。本工具会按该树重建并把版本标注临时改回 0.4.5，Release 说明
里明确注明；无法保证与当时的 0.4.5 包逐字节一致。

用法：
    python tools/backfill_v1.py --versions 0.3.6 --upload      # 先试点一个
    python tools/backfill_v1.py --upload                       # 剩余全部
    python tools/backfill_v1.py --versions 0.3.7 --skip-upload # 只构建
"""
import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import release  # noqa: E402

ROOT = release.ROOT
BUILD_ROOT = ROOT.parent.parent / "_v1_build"
OUT_ROOT = BUILD_ROOT / "out"
LOG_DIR = ROOT / ".verify_logs"
GODOT = ROOT / "godot_test" / "自检.exe"
CLIENT_EXE = ROOT / "dist" / "山鸡杀.exe"

# 版本 -> 源码提交（0.4.5 为合并提交，特殊标注）
MISSING_V1 = {
    "0.3.6": "f9817ba",
    "0.3.7": "3e3cf54",
    "0.3.8": "ef96540",
    "0.3.9": "0b84773",
    "0.3.10": "33bc1dd",
    "0.4.0": "f971d2d",
    "0.4.1": "63ae764",
    "0.4.2": "8cd5164",
    "0.4.3": "9a564ce",
    "0.4.4": "e593a01",
    "0.4.5": "1f066b2",
    "0.4.6": "1f066b2",
    "0.4.7": "eb1e6d1",
    "0.4.8": "70b387a",
    "0.4.9": "7da337f",
    "0.5.0": "8e19758",
    "0.5.2": "e2662a6",
    "0.5.3": "8f94cf4",
    "0.5.4": "27fbfd9",
    "0.5.5": "3ce068f",
    "0.5.6": "9cb4240",
    "0.5.7": "ed57baf",
    "0.5.8": "c4fc674",
}


def find_git() -> str:
    for cand in (
        r"C:\ProgramData\Lenovo\AIAgent\MCPEnv\PortableGit-2.55.0.2-64-bit\cmd\git.exe",
        "git",
    ):
        if cand == "git" or Path(cand).exists():
            return cand
    raise SystemExit("找不到 git.exe")


GIT = find_git()


def run(cmd, cwd, env=None, timeout=900, log=None) -> int:
    print("+ " + " ".join(str(c) for c in cmd), flush=True)
    p = subprocess.run([str(c) for c in cmd], cwd=str(cwd), env=env, timeout=timeout,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       text=True, encoding="utf-8", errors="replace")
    if log is not None:
        with log.open("a", encoding="utf-8") as f:
            f.write("\n$ " + " ".join(str(c) for c in cmd) + "\n")
            f.write(p.stdout or "")
            f.write(f"\n[exit {p.returncode}]\n")
    return p.returncode


def git(*args, cwd=ROOT) -> subprocess.CompletedProcess:
    return subprocess.run([GIT, *args], cwd=str(cwd), capture_output=True, text=True,
                          encoding="utf-8", errors="replace")


def sha16(path: Path) -> str:
    return release.sha256(path)[:16]


def build_env(wt: Path) -> dict:
    env = os.environ.copy()
    appdata = wt / ".godot_appdata"
    appdata.mkdir(exist_ok=True)
    tmp = wt / ".tmp"
    (tmp / "temp").mkdir(parents=True, exist_ok=True)
    env["APPDATA"] = str(appdata)
    env["TEMP"] = str(tmp / "temp")
    env["TMP"] = str(tmp / "temp")
    env["PYTHONIOENCODING"] = "utf-8"
    env["PYTHONUTF8"] = "1"
    return env


def ensure_worktree(version: str, sha: str, log: Path) -> Path:
    wt = BUILD_ROOT / version
    commit = git("rev-parse", sha + "^{commit}").stdout.strip()
    if wt.exists():
        head = git("rev-parse", "HEAD", cwd=wt).stdout.strip()
        if head == commit:
            return wt
        print(f"worktree 已存在但 HEAD 不对，重建：{wt}")
        git("worktree", "remove", "--force", str(wt))
        if wt.exists():
            shutil.rmtree(wt)
    git("worktree", "prune")
    r = git("worktree", "add", "--detach", str(wt), commit)
    if r.returncode != 0:
        raise SystemExit(f"git worktree add 失败：{r.stderr.strip()}")
    if version == "0.4.5":
        # 合并提交 1f066b2 的树是 0.4.6；仅把四个版本标注文件改成 0.4.5。
        for rel in ("VERSION", "shanji_godot/project.godot",
                    "shanji_godot/export_presets.cfg", "version_info.txt"):
            p = wt / rel
            if p.exists():
                txt = p.read_text(encoding="utf-8")
                p.write_text(txt.replace("0.4.6", "0.4.5"), encoding="utf-8")
    return wt


def build_pck(wt: Path, version: str, log: Path) -> Path:
    pck = wt / "out.pck"
    if pck.exists() and pck.stat().st_size > 1_000_000:
        print(f"复用已有 pck：{pck}（{pck.stat().st_size:,} 字节）")
        return pck
    env = build_env(wt)
    proj = wt / "shanji_godot"
    code = run([GODOT, "--headless", "--path", proj, "--import"], cwd=wt, env=env,
               timeout=1200, log=log)
    if code != 0:
        raise SystemExit(f"{version} Godot --import 失败（exit {code}），见 {log}")
    code = run([GODOT, "--headless", "--path", proj, "--export-pack", "Windows Desktop", pck],
               cwd=wt, env=env, timeout=1200, log=log)
    if code != 0 or not pck.exists() or pck.stat().st_size < 1_000_000:
        raise SystemExit(f"{version} 导出 pck 失败（exit {code}），见 {log}")
    print(f"pck：{pck}（{pck.stat().st_size:,} 字节）")
    return pck


def smoke(pck: Path, version: str, log: Path) -> None:
    env = build_env(BUILD_ROOT / version)
    code = run([CLIENT_EXE, "--headless", "--main-pack", pck, "--quit"], cwd=ROOT,
               env=env, timeout=180, log=log)
    if code != 0:
        raise SystemExit(f"{version} 重建包冒烟失败（exit {code}），见 {log}")
    print(f"冒烟通过：{version} 的 pck 可被客户端加载")


def make_friend_zip(version: str, pck: Path, zip_path: Path, sha: str) -> None:
    zip_path.parent.mkdir(parents=True, exist_ok=True)
    note = "\n".join([
        f"# 山鸡杀 {version} · 朋友版（单机）",
        "",
        "- 运行：双击 山鸡杀.exe，不需要安装；两个文件必须留在同一个文件夹。",
        "- 内容：单机（身份局 / 2V2 / 大乱斗 + 机器人），不含联机服务器。",
        f"- 这是 {version} 历史版本的重建朋友版，按源码提交 {sha} 导出。",
        f"- pck 校验（sha256 前 16 位）：{sha16(pck)}",
        "",
    ])
    if version == "0.4.5":
        note = note.replace(
            f"- 这是 {version} 历史版本的重建朋友版，按源码提交 {sha} 导出。",
            "- 这是 0.4.5 历史版本的重建朋友版：0.4.5 没有独立提交快照，本包按合并提交 "
            "1f066b2（0.4.5/0.4.6）的代码树标注 0.4.5 后重建，不能保证与原包逐字节一致。",
        )
    tmp = zip_path.with_suffix(".zip.tmp")
    if tmp.exists():
        tmp.unlink()
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        z.write(CLIENT_EXE, arcname="山鸡杀.exe")
        z.write(pck, arcname="山鸡杀.pck")
        z.writestr("朋友版说明.txt", note.encode("utf-8"))
    os.replace(tmp, zip_path)
    print(f"zip：{zip_path}（{zip_path.stat().st_size:,} 字节，sha256 {sha16(zip_path)}）")


def upload(version: str, sha_full: str, zip_path: Path) -> None:
    if version == "0.4.5":
        body = "\n".join([
            "山鸡杀 v0.4.5 朋友版（V1 · 单机）",
            "",
            "- 历史朋友版补传：0.4.5 没有独立提交快照，本包按合并提交 `1f066b2`（0.4.5/0.4.6）的代码树标注为 0.4.5 后重建，**不能保证与原包逐字节一致**。",
            "- 解压后双击 `山鸡杀.exe`；`山鸡杀.exe` 与 `山鸡杀.pck` 必须同目录。",
            "- 仅朋友版 zip，不含联机服务器。",
        ])
    else:
        body = "\n".join([
            f"山鸡杀 v{version} 朋友版（V1 · 单机）",
            "",
            f"- 历史朋友版补传：按源码提交 `{sha_full[:7]}` 重建导出。",
            "- 解压后双击 `山鸡杀.exe`；`山鸡杀.exe` 与 `山鸡杀.pck` 必须同目录。",
            "- 仅朋友版 zip，不含联机服务器。",
        ])
    rel = release.ensure_release(version, target=sha_full, body=body)
    name = release.asset_name(version)
    size = zip_path.stat().st_size
    existing = next((a for a in rel.get("assets", []) if a.get("name") == name), None)
    if existing is not None:
        if existing.get("size") == size:
            print(f"= asset 已存在且大小一致，跳过：{name}")
            return
        raise SystemExit(f"远端 asset {name} 已存在且大小不同（{existing.get('size')} != {size}），需手动确认")
    url = f"https://uploads.github.com/repos/{release.REPO}/releases/{rel['id']}/assets?name={name}"
    last_exc = None
    for attempt in range(1, 4):
        try:
            _, asset = release.gh("POST", url, upload=zip_path, expect=(201,), timeout=3600)
            if asset.get("size") != size:
                raise RuntimeError(f"上传后大小不一致：{asset.get('size')} != {size}")
            print(f"上传成功：asset id={asset.get('id')} size={asset.get('size')} {name}")
            return
        except Exception as exc:  # noqa: BLE001
            last_exc = exc
            print(f"上传第 {attempt} 次失败：{exc}", flush=True)
            import time
            time.sleep(3 * attempt)
    raise SystemExit(f"{version} 上传三次均失败：{last_exc}")


def cleanup_worktree(version: str) -> None:
    wt = BUILD_ROOT / version
    if wt.exists():
        git("worktree", "remove", "--force", str(wt))
        if wt.exists():
            shutil.rmtree(wt, ignore_errors=True)


def main() -> int:
    ap = argparse.ArgumentParser(description="重建/补传缺失的 V1 历史朋友版")
    ap.add_argument("--versions", default="", help="逗号分隔；默认全部 23 个")
    ap.add_argument("--upload", action="store_true", help="真正上传 GitHub（默认只构建）")
    ap.add_argument("--skip-upload", action="store_true", help="已给 --upload 时仍跳过上传（调试）")
    ap.add_argument("--rebuild", action="store_true", help="忽略已有 pck/zip 重新构建")
    ap.add_argument("--keep-worktrees", action="store_true")
    ap.add_argument("--keep-zips", action="store_true")
    args = ap.parse_args()

    if not CLIENT_EXE.exists():
        raise SystemExit(f"找不到客户端 exe：{CLIENT_EXE}")
    versions = ([v.strip().lstrip("vV") for v in args.versions.split(",") if v.strip()]
                if args.versions else list(MISSING_V1))
    bad = [v for v in versions if v not in MISSING_V1]
    if bad:
        raise SystemExit(f"不在补传清单里：{bad}")
    LOG_DIR.mkdir(exist_ok=True)
    BUILD_ROOT.mkdir(exist_ok=True)

    failures = []
    for i, version in enumerate(versions, 1):
        try:
            sha = MISSING_V1[version]
            sha_full = git("rev-parse", sha + "^{commit}").stdout.strip()
            if not sha_full:
                raise RuntimeError(f"{version} 找不到提交 {sha}")
            log = LOG_DIR / f"_v1_build_{version}.log"
            print(f"\n===== [{i}/{len(versions)}] V1 {version} @ {sha} =====", flush=True)
            out_dir = OUT_ROOT / version
            zip_path = out_dir / release.asset_name(version)
            if args.rebuild and zip_path.exists():
                zip_path.unlink()
            if not zip_path.exists():
                wt = ensure_worktree(version, sha, log)
                pck = build_pck(wt, version, log)
                smoke(pck, version, log)
                make_friend_zip(version, pck, zip_path, sha)
            else:
                with zipfile.ZipFile(zip_path) as z:
                    if not {"山鸡杀.exe", "山鸡杀.pck"} <= set(z.namelist()):
                        raise RuntimeError(f"已有 staging zip 不完整：{zip_path}")
                print(f"复用已有 staging zip：{zip_path}", flush=True)
            release.check_zip(zip_path, version)
            if args.upload and not args.skip_upload:
                upload(version, sha_full, zip_path)
                if not args.keep_worktrees:
                    cleanup_worktree(version)
                if not args.keep_zips:
                    zip_path.unlink(missing_ok=True)
                    try:
                        out_dir.rmdir()
                    except OSError:
                        pass
                print(f"DONE {version}（已上传）", flush=True)
            else:
                print(f"BUILT {version}（未上传，zip 保留在 {zip_path}）", flush=True)
        except (Exception, SystemExit) as exc:  # 单个版本失败不拖垮整批，保留 worktree/zip 便于续跑
            failures.append((version, str(exc)))
            print(f"FAIL {version}：{exc}", flush=True)
    git("worktree", "prune")
    if failures:
        print(f"\n未完成 {len(failures)} 个：", flush=True)
        for version, exc in failures:
            print(f"- {version}：{exc}", flush=True)
        return 1
    print("\n全部处理完成。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
