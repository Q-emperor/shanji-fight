#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""版本号维护：VERSION 是唯一真相，其余三处由本脚本同步写。

用法：
    python tools/bump.py --check          # 校验四处是否一致（CI/发布前跑）
    python tools/bump.py patch            # 0.3.1 -> 0.3.2   修 bug / 平衡 / 换素材
    python tools/bump.py minor            # 0.3.2 -> 0.4.0   新武将 / 新卡 / 新模式
    python tools/bump.py major            # 0.4.0 -> 1.0.0   协议或存档不兼容

被同步的位置：
    VERSION                          纯文本，唯一真相
    shanji_godot/project.godot       config/version
    shanji_godot/export_presets.cfg  application/file_version + product_version
    version_info.txt                 PyInstaller 服务器 exe 的 Windows 版本信息
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VERSION_FILE = ROOT / "VERSION"
PROJECT = ROOT / "shanji_godot" / "project.godot"
PRESET = ROOT / "shanji_godot" / "export_presets.cfg"
VI = ROOT / "version_info.txt"


def read_version() -> str:
    return VERSION_FILE.read_text(encoding="utf-8").strip()


def write_version(v: str) -> None:
    VERSION_FILE.write_text(v + "\n", encoding="utf-8")

    text = PROJECT.read_text(encoding="utf-8")
    line = f'config/version="{v}"'
    if re.search(r'^config/version="[^"]*"$', text, re.M):
        text = re.sub(r'^config/version="[^"]*"$', line, text, flags=re.M)
    else:
        text = text.replace('config/icon="res://assets/icon.svg"',
                            'config/icon="res://assets/icon.svg"\n' + line, 1)
    PROJECT.write_text(text, encoding="utf-8")

    text = PRESET.read_text(encoding="utf-8")
    for key in ("application/file_version", "application/product_version"):
        text = re.sub(rf'^{re.escape(key)}="[^"]*"$', f'{key}="{v}"', text, flags=re.M)
    PRESET.write_text(text, encoding="utf-8")

    VI.write_text(version_info(v), encoding="utf-8")


def version_info(v: str) -> str:
    nums = [int(x) for x in (v.split(".") + ["0", "0", "0"])[:3]]
    fv = tuple(nums + [0])
    return f"""# 由 tools/bump.py 自动生成，不要手改
VSVersionInfo(
  ffi=FixedFileInfo(
    filevers={fv!r},
    prodvers={fv!r},
    mask=0x3f,
    flags=0x0,
    OS=0x40004,
    fileType=0x1,
    subtype=0x0,
    date=(0, 0)
  ),
  kids=[
    StringFileInfo([
      StringTable(
        '080404b0',
        [StringStruct('CompanyName', '山鸡杀'),
         StringStruct('FileDescription', '山鸡杀 · 联机服务器'),
         StringStruct('FileVersion', '{v}'),
         StringStruct('InternalName', 'shanji_server'),
         StringStruct('OriginalFilename', '山鸡杀服务器.exe'),
         StringStruct('ProductName', '山鸡杀'),
         StringStruct('ProductVersion', '{v}')])
    ]),
    VarFileInfo([VarStruct('Translation', [2052, 1200])])
  ]
)
"""


def bump(kind: str) -> str:
    cur = read_version()
    m = re.fullmatch(r"(\d+)\.(\d+)\.(\d+)", cur)
    if not m:
        sys.exit(f"VERSION 不是 MAJOR.MINOR.PATCH 形式：{cur!r}")
    a, b, c = map(int, m.groups())
    if kind == "patch":
        c += 1
    elif kind == "minor":
        b, c = b + 1, 0
    elif kind == "major":
        a, b, c = a + 1, 0, 0
    return f"{a}.{b}.{c}"


def check() -> int:
    v = read_version()
    problems = []
    if not re.fullmatch(r"\d+\.\d+\.\d+", v):
        problems.append(f"VERSION 格式不对：{v!r}")
    proj = re.search(r'^config/version="([^"]*)"$', PROJECT.read_text(encoding="utf-8"), re.M)
    if not proj or proj.group(1) != v:
        problems.append(f"project.godot 的 config/version = {proj.group(1) if proj else '缺失'}")
    for key in ("application/file_version", "application/product_version"):
        hit = re.search(rf'^{re.escape(key)}="([^"]*)"$', PRESET.read_text(encoding="utf-8"), re.M)
        if not hit or hit.group(1) != v:
            problems.append(f"export_presets.cfg 的 {key} = {hit.group(1) if hit else '缺失'}")
    if VI.exists():
        if f"'{v}'" not in VI.read_text(encoding="utf-8"):
            problems.append("version_info.txt 与 VERSION 不一致")
    else:
        problems.append("version_info.txt 缺失（跑一次 bump 生成）")

    if problems:
        print(f"VERSION = {v}")
        for p in problems:
            print("  - " + p)
        return 1
    print(f"版本一致：{v}")
    return 0


def main() -> int:
    args = sys.argv[1:]
    if args == ["--check"]:
        return check()
    if len(args) != 1 or args[0] not in ("patch", "minor", "major"):
        print(__doc__)
        return 2
    old = read_version()
    new = bump(args[0])
    write_version(new)
    print(f"{old} -> {new}（VERSION / project.godot / export_presets.cfg / version_info.txt 已同步）")
    print("下一步：更新日志.md 顶部加一节，再跑 python tools/verify.py")
    return 0


if __name__ == "__main__":
    sys.exit(main())
