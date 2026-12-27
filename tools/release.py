#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""山鸡杀发布中枢：一条命令做校验、构建、上传、命名和清理清单。

发布规则（2026-12-27 定稿，详见 文档/发布规则.md）：
- V1 = 单模式即未加肉鸽的原模式集合（0.3.1–0.9.0，最后稳定版 0.9.0）；V2 = 单模式 + 肉鸽模式（0.10.0 起）。
- Release 标题：山鸡杀 V1 v0.9.0 朋友版 / 山鸡杀 V2 v0.27.1 朋友版
- tag：v0.9.0（保持原样，不改历史 tag）；asset：shanji-fight-0.9.0-friends.zip（保持原样）
- GitHub 只上传朋友版 zip；V2 同样上传。
- 保留策略：本地每条线最近 5 个 + 该线最后稳定版；GitHub 每条线最近 3 个 + 该线最后稳定版。

用法：
    python tools/release.py publish 0.27.1 --upload
    python tools/release.py publish 0.9.0 --zip ..\\历史版本\\0.9.0\\山鸡杀0.9.0朋友版.zip --skip-verify --upload
    python tools/release.py rename            # 只预览旧 Release 标题
    python tools/release.py rename --apply    # 改标题（不动 tag/asset）
    python tools/release.py retention         # 出本地 + GitHub 清理清单（不动文件）

环境变量：
    GH_TOKEN / GITHUB_TOKEN   GitHub token（需要 repo 权限）
    GH_REPO                   默认 Q-emperor/shanji-fight
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ARCHIVE = ROOT.parent / "历史版本"
REPO = os.environ.get("GH_REPO", "Q-emperor/shanji-fight")
API = "https://api.github.com"
VERSION_RE = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
V2_FIRST = (0, 10, 0)


def parse_version(text: str) -> tuple:
    m = VERSION_RE.fullmatch(text.strip().lstrip("vV"))
    if not m:
        raise SystemExit(f"版本号不是 MAJOR.MINOR.PATCH：{text!r}")
    return tuple(int(x) for x in m.groups())


def version_line(version: str) -> str:
    return "V1" if parse_version(version) < V2_FIRST else "V2"


def release_title(version: str) -> str:
    return f"山鸡杀 {version_line(version)} v{version} 朋友版"


def asset_name(version: str) -> str:
    return f"shanji-fight-{version}-friends.zip"


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def changelog_section(version: str) -> str:
    path = ROOT / "更新日志.md"
    if not path.exists():
        return ""
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    pat = re.compile(rf"^## .*?·\s*{re.escape(version)}(?=\s|$)")
    start = None
    for i, line in enumerate(lines):
        if pat.match(line):
            start = i
            break
    if start is None:
        return ""
    end = len(lines)
    for j in range(start + 1, len(lines)):
        if lines[j].startswith("## "):
            end = j
            break
    return "\n".join(lines[start:end]).strip()


def default_body(version: str) -> str:
    line = version_line(version)
    mode = "单机 + 肉鸽模式" if line == "V2" else "单机"
    head = "\n".join([
        f"山鸡杀 v{version} 朋友版（{line} · {mode}）",
        "",
        "- 解压后双击 `山鸡杀.exe`；`山鸡杀.exe` 与 `山鸡杀.pck` 必须放在同一目录。",
        "- 仅朋友版 zip，不含联机服务器；联机请用服务器部署包。",
        "- 未签名 exe 首次运行若被 SmartScreen 拦下，选「更多信息 → 仍要运行」。",
    ])
    extra = changelog_section(version)
    return head + ("\n\n" + extra if extra else "")


def token() -> str:
    tok = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if not tok:
        raise SystemExit("缺少 GH_TOKEN（或 GITHUB_TOKEN）环境变量，无法访问 GitHub。")
    return tok.strip()


def gh(method: str, path: str, payload=None, upload: Path = None,
       expect=(200, 201, 204), timeout: int = 3600):
    """调用 GitHub API（走 curl.exe，避开本机 Python 证书库问题）。"""
    url = path if path.startswith("http") else API + path
    body_file = None
    out_file = None
    try:
        cmd = ["curl.exe", "-sS", "--ssl-no-revoke", "-X", method,
               "-H", f"Authorization: Bearer {token()}",
               "-H", "Accept: application/vnd.github+json",
               "-H", "X-GitHub-Api-Version: 2022-11-28",
               "-H", "User-Agent: shanji-release"]
        if payload is not None:
            fd, name = tempfile.mkstemp(suffix=".json", prefix="shanji_gh_")
            os.close(fd)
            body_file = Path(name)
            body_file.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
            cmd += ["-H", "Content-Type: application/json", "--data-binary", f"@{body_file}"]
        elif upload is not None:
            cmd += ["-H", "Content-Type: application/octet-stream",
                    "--data-binary", f"@{upload}"]
        fd, name = tempfile.mkstemp(suffix=".out", prefix="shanji_gh_")
        os.close(fd)
        out_file = Path(name)
        cmd += ["-o", str(out_file), "-w", "%{http_code}", url]
        proc = subprocess.run(cmd, capture_output=True, text=True,
                              encoding="utf-8", errors="replace", timeout=timeout)
        if proc.returncode != 0:
            raise RuntimeError(f"curl 失败（exit {proc.returncode}）：{proc.stderr.strip()[:500]}")
        try:
            status = int((proc.stdout or "").strip() or "0")
        except ValueError:
            status = 0
        text = out_file.read_text(encoding="utf-8", errors="replace")
    finally:
        for f in (body_file, out_file):
            if f is not None:
                try:
                    f.unlink()
                except OSError:
                    pass
    data = None
    if text:
        try:
            data = json.loads(text)
        except json.JSONDecodeError:
            data = text
    if status not in expect:
        detail = text[:800] if isinstance(text, str) else json.dumps(text, ensure_ascii=False)[:800]
        raise RuntimeError(f"GitHub API {method} {url} -> HTTP {status}：{detail}")
    return status, data


def list_releases() -> list:
    out = []
    page = 1
    while True:
        _, data = gh("GET", f"/repos/{REPO}/releases?per_page=100&page={page}", expect=(200,))
        if not isinstance(data, list) or not data:
            break
        out += data
        if len(data) < 100:
            break
        page += 1
    return out


def get_release(tag: str):
    status, data = gh("GET", f"/repos/{REPO}/releases/tags/{tag}", expect=(200, 404))
    return data if status == 200 else None


def ensure_release(version: str, target: str, body: str = None, dry_run: bool = False):
    tag = "v" + version
    want_title = release_title(version)
    rel = get_release(tag)
    if rel is None:
        print(f"+ 新建 Release：{tag} | title={want_title} | target={target}")
        if dry_run:
            return None
        last_exc = None
        for attempt in range(1, 5):
            try:
                _, rel = gh("POST", f"/repos/{REPO}/releases", payload={
                    "tag_name": tag,
                    "target_commitish": target,
                    "name": want_title,
                    "body": body if body is not None else default_body(version),
                    "draft": False,
                    "prerelease": False,
                }, expect=(201,))
                return rel
            except Exception as exc:  # 网络/网关瞬时错误：稍后重试，先查远端是否其实已建成
                last_exc = exc
                print(f"  新建 Release 第 {attempt} 次失败：{exc}", flush=True)
                time.sleep(3 * attempt)
                try:
                    rel = get_release(tag)
                except Exception:
                    rel = None
                if rel is not None:
                    print(f"= 远端已存在 {tag}，继续", flush=True)
                    break
        else:
            raise RuntimeError(f"新建 Release {tag} 失败（重试 4 次）：{last_exc}")
        if rel is None:
            raise RuntimeError(f"新建 Release {tag} 失败（重试 4 次）：{last_exc}")
    if rel.get("name") != want_title:
        print(f"~ 改标题：{rel.get('name')!r} -> {want_title!r}")
        if not dry_run:
            _, rel = gh("PATCH", f"/repos/{REPO}/releases/{rel['id']}",
                        payload={"name": want_title}, expect=(200,))
    else:
        print(f"= Release 已存在：{tag} | {want_title}")
    if body is not None and rel.get("body") != body:
        if dry_run:
            print("~ 预览更新 Release 说明")
        else:
            _, rel = gh("PATCH", f"/repos/{REPO}/releases/{rel['id']}",
                        payload={"body": body}, expect=(200,))
    return rel


def check_zip(zip_path: Path, version: str) -> None:
    if not zip_path.exists():
        raise SystemExit(f"找不到朋友版 zip：{zip_path}")
    if zip_path.stat().st_size < 1_000_000:
        raise SystemExit(f"zip 过小，疑似坏包：{zip_path}")
    with zipfile.ZipFile(zip_path) as z:
        names = set(z.namelist())
    need = {"山鸡杀.exe", "山鸡杀.pck"}
    missing = need - names
    if missing:
        raise SystemExit(f"zip 缺少 {sorted(missing)}：{zip_path}")


def cmd_publish(args) -> int:
    version = args.version.strip().lstrip("vV")
    parse_version(version)
    if not args.allow_version_mismatch:
        local = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
        if local != version:
            raise SystemExit(f"VERSION={local} 与要发布的 {version} 不一致；发布旧版请用 --allow-version-mismatch。")
        subprocess.run([sys.executable, "tools/bump.py", "--check"], cwd=str(ROOT), check=True)

    zip_path = Path(args.zip).expanduser() if args.zip else (
        ARCHIVE / version / f"山鸡杀{version}朋友版.zip")
    built = False
    if args.build or (not args.no_build and not zip_path.exists()):
        print("== 构建（tools/build.py，内部自带全量闸门） ==", flush=True)
        subprocess.run([sys.executable, "tools/build.py"], cwd=str(ROOT), check=True)
        built = True
    elif not args.skip_verify:
        print("== 发布前全量闸门 ==", flush=True)
        subprocess.run([sys.executable, "tools/verify.py"], cwd=str(ROOT), check=True)
        built = False

    check_zip(zip_path, version)
    size = zip_path.stat().st_size
    print(f"版本：{version}（{version_line(version)}）")
    print(f"标题：{release_title(version)}")
    print(f"tag：v{version}")
    print(f"asset：{asset_name(version)}")
    print(f"zip：{zip_path}（{size:,} 字节，sha256 {sha256(zip_path)[:16]}）")
    if not args.upload:
        print("[dry-run] 未上传；加 --upload 才会写 GitHub。")
        return 0

    body = default_body(version)
    rel = ensure_release(version, args.target, body=body)
    name = asset_name(version)
    existing = next((a for a in rel.get("assets", []) if a.get("name") == name), None)
    if existing is not None:
        if existing.get("size") == size:
            print(f"= asset 已存在且大小一致，跳过上传：{name}（{size:,} 字节）")
            return 0
        if not args.replace_asset:
            raise SystemExit(
                f"asset {name} 已存在但大小不同（远端 {existing.get('size')} / 本地 {size}）；"
                "确认要覆盖请加 --replace-asset。")
        print(f"- 删除旧 asset {existing.get('id')}（--replace-asset）")
        gh("DELETE", f"/repos/{REPO}/releases/assets/{existing['id']}", expect=(204,))
    print(f"+ 上传 asset：{name}（{size:,} 字节）...", flush=True)
    upload_url = f"https://uploads.github.com/repos/{REPO}/releases/{rel['id']}/assets?name={name}"
    _, asset = gh("POST", upload_url, upload=zip_path, expect=(201,), timeout=3600)
    print(f"完成：asset id={asset.get('id')} size={asset.get('size')} name={asset.get('name')}")
    return 0


def iter_versioned(releases):
    for rel in releases:
        tag = (rel.get("tag_name") or "").strip()
        if not tag.startswith("v") or not VERSION_RE.fullmatch(tag[1:]):
            continue
        yield rel, tag[1:]


def cmd_rename(args) -> int:
    releases = list_releases()
    changed = 0
    total = 0
    for rel, ver in sorted(iter_versioned(releases), key=lambda x: parse_version(x[1])):
        total += 1
        want = release_title(ver)
        cur = rel.get("name") or ""
        if cur == want:
            continue
        changed += 1
        print(f"{rel['tag_name']}: {cur!r} -> {want!r}")
        if args.apply:
            gh("PATCH", f"/repos/{REPO}/releases/{rel['id']}",
               payload={"name": want}, expect=(200,))
    if args.apply:
        print(f"完成：检查 {total} 个 Release，改名 {changed} 个（tag / asset 未动）。")
    else:
        print(f"[dry-run] 检查 {total} 个 Release，待改名 {changed} 个；加 --apply 执行。")
    return 0


def keep_map(items, n: int) -> dict:
    """items: [(version_str)] -> {line: (keep_set, anchor)}"""
    by_line = {}
    for v in items:
        by_line.setdefault(version_line(v), []).append(v)
    out = {}
    for line, vs in by_line.items():
        ordered = sorted(set(vs), key=parse_version, reverse=True)
        anchor = ordered[0]
        keep = set(ordered[:n]) | {anchor}
        out[line] = (keep, anchor)
    return out


def cmd_retention(args) -> int:
    # 本地
    local_versions = []
    if ARCHIVE.exists():
        for p in ARCHIVE.iterdir():
            if p.is_dir() and VERSION_RE.fullmatch(p.name):
                local_versions.append(p.name)
    local_keep = keep_map(local_versions, args.local_keep)
    print(f"== 本地保留（每条线最近 {args.local_keep} 个 + 该线最后稳定版） ==")
    local_remove = []
    for line in sorted(local_keep):
        keep, anchor = local_keep[line]
        ordered = sorted([v for v in local_versions if version_line(v) == line],
                         key=parse_version, reverse=True)
        print(f"{line}：保留 {', '.join(sorted(keep, key=parse_version, reverse=True))}"
              f"（线末稳定版 {anchor}）")
        for v in ordered:
            if v not in keep:
                local_remove.append(v)
                print(f"  - 待清理：{ARCHIVE / v}")
    if not local_versions:
        print("（历史版本目录为空）")

    # GitHub
    print(f"\n== GitHub 保留（每条线最近 {args.github_keep} 个 + 该线最后稳定版） ==")
    releases = list_releases()
    gh_versions = [v for _, v in iter_versioned(releases)]
    gh_keep = keep_map(gh_versions, args.github_keep)
    gh_remove = []
    for line in sorted(gh_keep):
        keep, anchor = gh_keep[line]
        ordered = sorted([v for v in gh_versions if version_line(v) == line],
                         key=parse_version, reverse=True)
        print(f"{line}：保留 {', '.join(sorted(keep, key=parse_version, reverse=True))}"
              f"（线末稳定版 {anchor}）")
        for v in ordered:
            if v not in keep:
                gh_remove.append(v)
                print(f"  - 待清理：v{v}（{release_title(v)}）")
    print(f"\n汇总：本地待清理 {len(local_remove)} 个目录；GitHub 待清理 {len(gh_remove)} 个 Release。")
    if not args.apply_local and not args.apply_github:
        print("[dry-run] 默认不删除任何东西；确认清单后再显式执行。")
        return 0
    if args.apply_local:
        if not args.yes:
            raise SystemExit("删除本地历史版本需要同时加 --yes --apply-local。")
        for v in local_remove:
            target = (ARCHIVE / v).resolve()
            if target.parent != ARCHIVE.resolve():
                raise SystemExit(f"拒绝删除越界路径：{target}")
            import shutil
            shutil.rmtree(target)
            print(f"已删除本地：{target}")
    if args.apply_github:
        if not args.yes:
            raise SystemExit("删除 GitHub Release 需要同时加 --yes --apply-github。")
        by_tag = {rel["tag_name"]: rel for rel, _ in iter_versioned(releases)}
        for v in gh_remove:
            rel = by_tag["v" + v]
            gh("DELETE", f"/repos/{REPO}/releases/{rel['id']}", expect=(204,))
            print(f"已删除 GitHub Release：v{v}（tag 可能仍保留，按需另清）")
    return 0


def main(config_args=None) -> int:
    ap = argparse.ArgumentParser(description="山鸡杀发布中枢")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p = sub.add_parser("publish", help="校验/构建并上传（默认 dry-run）")
    p.add_argument("version")
    p.add_argument("--zip", default="", help="朋友版 zip 路径（默认 历史版本/<版本>/山鸡杀<版本>朋友版.zip）")
    p.add_argument("--upload", action="store_true", help="真正写 GitHub；不加则只检查")
    p.add_argument("--build", action="store_true", help="强制先跑 tools/build.py")
    p.add_argument("--no-build", action="store_true", help="zip 不存在时也不自动构建")
    p.add_argument("--skip-verify", action="store_true", help="跳过全量闸门（仅维护/补传时用）")
    p.add_argument("--replace-asset", action="store_true", help="远端 asset 大小不同时删除重传")
    p.add_argument("--target", default="main", help="新建 Release 的 target_commitish（默认 main）")
    p.add_argument("--allow-version-mismatch", action="store_true", help="允许发布与当前 VERSION 不同的旧版")
    p.set_defaults(func=cmd_publish)

    r = sub.add_parser("rename", help="统一所有 Release 标题（不动 tag / asset）")
    r.add_argument("--apply", action="store_true")
    r.set_defaults(func=cmd_rename)

    t = sub.add_parser("retention", help="生成保留/清理清单（默认 dry-run）")
    t.add_argument("--local-keep", type=int, default=5)
    t.add_argument("--github-keep", type=int, default=3)
    t.add_argument("--apply-local", action="store_true")
    t.add_argument("--apply-github", action="store_true")
    t.add_argument("--yes", action="store_true", help="确认执行删除")
    t.set_defaults(func=cmd_retention)

    args = ap.parse_args(config_args)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
