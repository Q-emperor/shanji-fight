#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""维护工具：按 git 源码提交重建并补传缺失的 V1 / V2 历史朋友版。

清单：
- V1（23 个）：0.3.6–0.3.10、0.4.0–0.4.9、0.5.0、0.5.2–0.5.8。
- V2（23 个）：0.10.0、0.11.0、0.12.0、0.12.1、0.13.0–0.22.0、
  0.23.0–0.23.3、0.24.0、0.24.1、0.25.0、0.26.0、0.27.0
  （即 0.10.0–0.27.0 之间的全部 23 个版本；0.27.1 已在 GitHub）。

做法：从 git 取对应提交到独立 worktree（V1 用 `_v1_build`，V2 用 `_v2_build`），
用当前同一版 Godot 自检引擎导出 pck（exe 用当前客户端模板），组装
`shanji-fight-<版本>-friends.zip`，再走 tools/release.py 的 GitHub API 逻辑建
Release 并上传朋友版。默认只构建不删除；上传成功后清掉 worktree 与 staging 包
（可用 --keep-worktrees / --keep-zips 保留）。本地归档 `历史版本/` 不增加文件，
补传包只留在 GitHub 历史存档里。

注意：0.4.5 没有独立提交快照；`1f066b2` 是「0.4.5/0.4.6」合并提交，其树里
VERSION=0.4.6。本工具会按该树重建并把版本标注临时改回 0.4.5，Release 说明
里明确注明；无法保证与当时的 0.4.5 包逐字节一致。

用法：
    python tools/backfill_history.py --line v2 --versions 0.10.0 --upload    # 试点一个
    python tools/backfill_history.py --line v2 --upload                      # 剩余 V2 全部
    python tools/backfill_history.py --line v1 --upload                      # 剩余 V1 全部
    python tools/backfill_history.py --versions 0.10.0 --skip-upload         # 只构建
旧入口 `tools/backfill_v1.py` 保留为兼容封装（等价于 --line v1）。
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
PROJECT_ROOT = ROOT.parent.parent
BUILD_ROOTS = {
    "V1": PROJECT_ROOT / "_v1_build",
    "V2": PROJECT_ROOT / "_v2_build",
}
OUT_ROOTS = {line: root / "out" for line, root in BUILD_ROOTS.items()}
LOG_DIR = ROOT / ".verify_logs"
GODOT = ROOT / "godot_test" / "自检.exe"
CLIENT_EXE = ROOT / "dist" / "山鸡杀.exe"

# 版本 -> 源码提交（0.4.5 为合并提交，特殊标注）
V1_VERSIONS = {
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

# V2 0.10.0–0.27.0：每个版本的 VERSION 提交（提交树里 VERSION 与版本号一致）
V2_VERSIONS = {
    "0.10.0": "f2f7136",
    "0.11.0": "1790476",
    "0.12.0": "b144642",
    "0.12.1": "69912af",
    "0.13.0": "3eefd9d",
    "0.14.0": "f1f1c0c",
    "0.15.0": "6afbafe",
    "0.16.0": "a4001a9",
    "0.17.0": "fb06ca5",
    "0.18.0": "12439ab",
    "0.19.0": "3c0fc47",
    "0.20.0": "8e4717f",
    "0.21.0": "35f0116",
    "0.22.0": "a273606",
    "0.23.0": "49a5308",
    "0.23.1": "34c4d27",
    "0.23.2": "867ed2a",
    "0.23.3": "4333fa4",
    "0.24.0": "7d17e95",
    "0.24.1": "a921db3",
    "0.25.0": "baec14a",
    "0.26.0": "b179b8d",
    "0.27.0": "0b9750c",
}

ALL_VERSIONS = {**V1_VERSIONS, **V2_VERSIONS}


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


def mode_texts(version: str) -> tuple:
    """返回 (标题用模式, 包内说明内容行, Release 用模式)。"""
    if release.version_line(version) == "V1":
        return ("单机", "单机（身份局 / 2V2 / 大乱斗 + 机器人），不含联机服务器。", "V1 · 单机")
    return ("单机 + 肉鸽模式",
            "单机 + 肉鸽模式（身份局 / 2V2 / 大乱斗 + 肉鸽 + 机器人），不含联机服务器。",
            "V2 · 单机 + 肉鸽模式")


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


def ensure_worktree(version: str, sha: str, log: Path, build_root: Path) -> Path:
    wt = build_root / version
    commit = git("rev-parse", sha + "^{commit}").stdout.strip()
    if not commit:
        raise RuntimeError(f"{version} 找不到提交 {sha}")
    if version != "0.4.5":
        actual = git("show", f"{commit}:VERSION").stdout.strip()
        if actual != version:
            raise RuntimeError(f"{version} 对应提交 {sha} 的 VERSION={actual!r}，与清单不一致")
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
               timeout=1800, log=log)
    if code != 0:
        raise SystemExit(f"{version} Godot --import 失败（exit {code}），见 {log}")
    code = run([GODOT, "--headless", "--path", proj, "--export-pack", "Windows Desktop", pck],
               cwd=wt, env=env, timeout=1800, log=log)
    if code != 0 or not pck.exists() or pck.stat().st_size < 1_000_000:
        raise SystemExit(f"{version} 导出 pck 失败（exit {code}），见 {log}")
    print(f"pck：{pck}（{pck.stat().st_size:,} 字节）")
    return pck


def smoke(pck: Path, version: str, log: Path, build_root: Path) -> None:
    env = build_env(build_root / version)
    code = run([CLIENT_EXE, "--headless", "--main-pack", pck, "--quit"], cwd=ROOT,
               env=env, timeout=180, log=log)
    if code != 0:
        raise SystemExit(f"{version} 重建包冒烟失败（exit {code}），见 {log}")
    print(f"冒烟通过：{version} 的 pck 可被客户端加载")


def make_friend_zip(version: str, pck: Path, zip_path: Path, sha: str) -> None:
    zip_path.parent.mkdir(parents=True, exist_ok=True)
    line = release.version_line(version)
    mode_label, content, _ = mode_texts(version)
    note = "\n".join([
        f"# 山鸡杀 {version} · 朋友版（{line} · {mode_label}）",
        "",
        "- 运行：双击 山鸡杀.exe，不需要安装；两个文件必须留在同一个文件夹。",
        f"- 内容：{content}",
        f"- 这是 {version} 历史版本的重建朋友版，按源码提交 {sha} 导出；exe 使用当前客户端模板，pck 由该提交源码导出。",
        f"- pck 校验（sha256 前 16 位）：{sha16(pck)}",
        "",
    ])
    if version == "0.4.5":
        note = note.replace(
            f"- 这是 {version} 历史版本的重建朋友版，按源码提交 {sha} 导出；exe 使用当前客户端模板，pck 由该提交源码导出。",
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
    line = release.version_line(version)
    _, _, mode = mode_texts(version)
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
            f"山鸡杀 v{version} 朋友版（{mode}）",
            "",
            f"- 历史朋友版补传：按源码提交 `{sha_full[:7]}` 重建导出（exe 使用当前客户端模板，pck 由该提交源码导出）。",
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


def cleanup_worktree(version: str, build_root: Path) -> None:
    wt = build_root / version
    if wt.exists():
        git("worktree", "remove", "--force", str(wt))
        if wt.exists():
            shutil.rmtree(wt, ignore_errors=True)


def main(config_args=None) -> int:
    ap = argparse.ArgumentParser(description="重建/补传缺失的 V1 / V2 历史朋友版")
    ap.add_argument("--line", choices=("v1", "v2"), default=None,
                    help="只处理某条发布线；不传时由 --versions 自动识别")
    ap.add_argument("--versions", default="", help="逗号分隔版本号；默认取该线全部清单")
    ap.add_argument("--upload", action="store_true", help="真正上传 GitHub（默认只构建）")
    ap.add_argument("--skip-upload", action="store_true", help="已给 --upload 时仍跳过上传（调试）")
    ap.add_argument("--rebuild", action="store_true", help="忽略已有 pck/zip 重新构建")
    ap.add_argument("--keep-worktrees", action="store_true")
    ap.add_argument("--keep-zips", action="store_true")
    args = ap.parse_args(config_args)

    if not CLIENT_EXE.exists():
        raise SystemExit(f"找不到客户端 exe：{CLIENT_EXE}")
    line_filter = args.line.upper() if args.line else None
    version_map = {"V1": V1_VERSIONS, "V2": V2_VERSIONS}.get(line_filter, ALL_VERSIONS)
    if args.versions:
        versions = [v.strip().lstrip("vV") for v in args.versions.split(",") if v.strip()]
    else:
        if not line_filter:
            raise SystemExit("请指定 --line v1 或 --line v2（或用 --versions 指定版本）。")
        versions = list(version_map)
    bad = [v for v in versions if v not in version_map]
    if bad:
        raise SystemExit(f"不在 {line_filter or '补传'} 清单里：{bad}")
    LOG_DIR.mkdir(exist_ok=True)
    for line in sorted({release.version_line(v) for v in versions}):
        BUILD_ROOTS[line].mkdir(exist_ok=True)

    failures = []
    for i, version in enumerate(versions, 1):
        try:
            line = release.version_line(version)
            build_root = BUILD_ROOTS[line]
            out_root = OUT_ROOTS[line]
            sha = version_map[version]
            sha_full = git("rev-parse", sha + "^{commit}").stdout.strip()
            if not sha_full:
                raise RuntimeError(f"{version} 找不到提交 {sha}")
            log = LOG_DIR / f"_backfill_{version}.log"
            print(f"\n===== [{i}/{len(versions)}] {line} {version} @ {sha} =====", flush=True)
            out_dir = out_root / version
            zip_path = out_dir / release.asset_name(version)
            if args.rebuild and zip_path.exists():
                zip_path.unlink()
            if not zip_path.exists():
                wt = ensure_worktree(version, sha, log, build_root)
                pck = build_pck(wt, version, log)
                smoke(pck, version, log, build_root)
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
                    cleanup_worktree(version, build_root)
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
