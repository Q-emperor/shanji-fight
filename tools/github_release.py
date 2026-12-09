import json
import os
import sys
import urllib.parse

import requests

## 发布助手：把「朋友版 zip」传成 GitHub Release。
## 用法（Windows 沙箱里 requests 的证书链可能不全，用系统 curl 也可以，见 README）：
##   set GH_TOKEN=github_pat_xxx
##   python tools/github_release.py 0.5.1 ..\历史版本\0.5.1\山鸡杀0.5.1朋友版.zip
##
## 只做两件事：建/复用 v<版本> Release，上传/跳过同名 asset。

REPO = os.environ.get("GH_REPO", "Q-emperor/shanji-fight")


def main() -> int:
    token = os.environ.get("GH_TOKEN", "")
    if not token:
        print("缺 GH_TOKEN")
        return 2
    version = sys.argv[1] if len(sys.argv) > 1 else ""
    asset_path = sys.argv[2] if len(sys.argv) > 2 else ""
    if not version or not asset_path:
        print("用法：python tools/github_release.py <版本> <zip 路径>")
        return 2

    tag = "v" + version
    headers = {
        "Authorization": "Bearer " + token,
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    }
    api = "https://api.github.com/repos/" + REPO
    payload = {
        "tag_name": tag,
        "target_commitish": "main",
        "name": tag,
        "body": "山鸡杀 %s 朋友版（单机）：解压后双击 山鸡杀.exe，"
                "`山鸡杀.exe` 与 `山鸡杀.pck` 必须同目录。" % version,
        "draft": False,
        "prerelease": False,
    }
    r = requests.post(api + "/releases", headers=headers, json=payload, timeout=60)
    if r.status_code == 422:
        r = requests.get(api + "/releases/tags/" + tag, headers=headers, timeout=60)
    r.raise_for_status()
    rel = r.json()
    print("release:", rel["html_url"])

    asset_name = "shanji-fight-%s-friends.zip" % version
    if any(a["name"] == asset_name for a in rel.get("assets", [])):
        print("asset 已存在，跳过：", asset_name)
        return 0
    with open(asset_path, "rb") as f:
        up = requests.post(
            "https://uploads.github.com/repos/%s/releases/%d/assets?name=%s"
            % (REPO, rel["id"], urllib.parse.quote(asset_name)),
            headers={**headers, "Content-Type": "application/zip"},
            data=f,
            timeout=3600,
        )
    up.raise_for_status()
    a = up.json()
    print("asset:", a["size"], a["browser_download_url"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
