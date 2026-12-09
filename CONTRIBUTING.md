# 一起写山鸡杀

先谢过愿意搭把手的人。这个仓库的规矩不多，核心就一条：**改完必须能过 `python tools/verify.py`**，
自对弈金标准（12 局逐局哈希）会抓住「以为自己没改规则、其实改了」的情况。

## 一、第一次准备

1. 装 **Godot 4.7.2**（标准版即可，不需要 .NET）和 **Python 3.10+**。
2. 克隆仓库：

   ```bash
   git clone https://github.com/Q-emperor/shanji-fight.git
   cd shanji-fight
   ```

3. 跑一遍基线，确认全绿再动手：

   ```bash
   python tools/verify.py
   ```

   第一次跑之前如果 Godot 还没导入工程：

   ```bash
   godot --headless --path shanji_godot --import
   ```

## 二、怎么改

- **开分支**，不要直接往 `main` 上推：

  ```bash
  git switch -c feat/你的名字-改什么
  git add -A
  git commit -m "一句话说清改了什么"
  git push -u origin feat/你的名字-改什么
  ```

- 然后在 GitHub 上开 **Pull Request**，等维护者合并。改完先自己跑一次 `python tools/verify.py`。
- 提交信息用中文、说人话，例如：`修：濒死求桃顺序`、`加：神·张启杰（第一批技能）`。

## 三、代码放哪儿

| 改动 | 位置 |
|---|---|
| 规则（伤害、锦囊、回合） | `shanji_godot/scripts/core/rules/`，改完同步 `game_engine.gd` 里的转发壳 |
| 武将数据 | `shanji_godot/scripts/core/hero_data.gd`（加完自检会自动覆盖图鉴） |
| 机器人 AI | `shanji_godot/scripts/core/bot_ai.gd`，难度分支用 `is_easy()/is_hard()` 包住，别动普通档 |
| 界面 | `shanji_godot/scripts/ui/`（本项目界面基本都是代码画的，`.tscn` 很少） |
| 联机协议 | `server.py` + `host_bridge.py` + `shanji_godot/scripts/net/`，三处一起改 |
| 新素材 | `shanji_godot/assets/…`，并在 `素材出处.md` 记来源 |

注意：

- **不要提交** `dist/`、`shanjia_godot_build/`、`*.exe`、`*.pck`、`*.zip`（`.gitignore` 已经挡住）。
- 改规则前后都跑一次自对弈；如果这次改动**本来就要改变行为**，把新的 `tests/golden/selfplay_<版本>.txt` 一起提交，并在 PR 里写清为什么。
- UI 改动会连带跑到 `test_ui_*`，改布局时顺手跑一下对应的套件。

## 四、跑测试

```bash
python tools/verify.py                 # 全部
python tools/verify.py --godot-only    # 只跑 Godot 自检
python tools/verify.py --py-only       # 只跑联机协议
python tools/verify.py -k ui           # 只跑名字含 ui 的
```

## 五、发版

只有维护者发版：`python tools/build.py`（出 pck / 服务器 / 发布 zip / 朋友版），
然后 `python tools/github_release.py <版本> <朋友版 zip>` 传 Release。
版本号规则见 `版本号规范.md`。

## 六、有争议怎么办

开 Issue 说清楚：想做什么、为什么、会影响哪些武将/模式。规则口径（同名武将不同写法、技能结算顺序）以 `文档/角色整理稿.md` 为准。
