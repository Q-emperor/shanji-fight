# 山鸡杀

校园梗的三国杀like：单机（本地引擎 + 机器人）和联机（这台服务器）都在同一个文件夹里。
玩家要跑的客户端是 `shanji_godot_build\`，房主要跑的服务器是 `dist\山鸡杀服务器.exe`。

## 目录里有什么

| 路径 | 作用 |
|---|---|
| `shanji_godot_build\` | **客户端成品**：`山鸡杀.exe` + 同目录的 `山鸡杀.pck`。单机与联机都在这一份里，拷走这两个文件就能玩 |
| `山鸡杀.lnk` | 客户端快捷方式，指向 `shanji_godot_build\山鸡杀.exe`，图标用 `icon.ico`。在本目录双击它就能开局，不用进子目录。里面存的是**绝对路径**：重打 pck 不用管它，但整个文件夹换了盘符/换了机器就要重新建一个 |
| `shanji_godot\` | Godot 工程：界面、单机规则引擎、机器人 AI、联机协议全在这（`scripts/core`、`scripts/ui`、`scripts/net`） |
| `godot_test\自检.exe` | 跑 Godot 自检用的引擎二进制，和上面那个 exe 是同一个文件的硬链接，不额外占空间 |
| `server.py` | 联机服务器：只做传输——建房/加入/观战/AI 托管/断线重连/暂停投票，默认端口 `8765`。它自己不算一条规则 |
| `host_bridge.py` | 引擎宿主桥：服务器用它起一个无头 Godot 进程（`shanji_godot\scripts\host\engine_host.gd`），一桌牌的真身活在那个进程里 |
| `host_stub.py` | 自检用的假宿主：按宿主的包形状摆桌子，让不开进程的协议用例也能跑。名字不带 `test_`，不会被套件捞走 |
| `test_*.py` | 10 套无头自检，跑服务器协议、转发与掉线重连，不开窗口 |
| `dist\` / `dist_new\` | 服务器 exe。正在用的是 `dist\`，新打的包落 `dist_new\`，换包由你自己动手 |
| `tools\` | 工程工具：`verify.py`（全量闸门）、`build.py`（一键打包并同步 `dist\`/`dist_new\`）、`bump.py`（版本号同步）、`balance_report.py`（全机器人自对弈平衡报表）、`migrations\`（一次性迁移脚本存档） |
| `VERSION` | 当前版本号（0.3.6）。打包、闸门、服务器 exe 属性都读它，规则见 `版本号规范.md` |
| `山鸡杀服务器.spec` | 服务器的 PyInstaller 配置（只打 `server.py` 和 `host_bridge.py`，不含任何音频素材） |
| `_legacy_tk\` | 退役的 Tkinter 客户端归档（`client.py`、`cardart.py`、`sfx.py`、旧的 7 套 Tk 自检、`山鸡杀.spec`、作废的 `山鸡杀.exe`）。不再打包、不再维护；`game.py` 拆掉后这份旧客户端也起不来了 |
| `更新日志.md` | 每轮改动的流水：改了什么 / 玩家影响 / 要不要换包 |
| `素材出处.md` | 随包素材的来路与授权口径，分发时和包一起给 |

规则只有一份：`shanji_godot\scripts\core\`。`game_engine.gd` 留状态、公开入口和转发壳，具体规则按大块分在 `rules\` 九个文件里：
`lobby.gd`（建房/开局/身份）、`deck.gd`（牌堆/弃牌）、`turn_flow.gd`（回合/判定/摸牌/弃牌）、`play_entry.gd`（出牌入口/基本牌/装备）、
`attack.gd`（肘/闪/武器）、`trick.gd`（锦囊/无懈/群伤/决斗）、`damage.gd`（伤害/濒死/胜负）、`skills.gd`（主动技）、`state_io.gd`（快照/可见性）。
玩家状态在 `player_state.gd`。单机时它跑在客户端里，联机时它跑在服务器起的无头宿主里，两边算的是同一个引擎——不会再出现「客户端有新牌、服务器算不出来」。
改规则就改 `rules\` 里对应那块，别往 `game_engine.gd` 里塞实体逻辑；转发壳和函数签名必须一起改。

## 跑起来

- **单机**：双击本目录的 `山鸡杀.lnk`（或 `shanji_godot_build\山鸡杀.exe`）。本地引擎自己就能跑，不需要服务器。
- **联机**：房主先起服务器——`python server.py`，或者直接双击 `dist\山鸡杀服务器.exe`。
  服务器一开机就会拉起宿主，所以**服务器包旁边必须放着客户端那对 `山鸡杀.exe` + `山鸡杀.pck`**（宿主复用的就是它）。找不到宿主服务器会直接报错，不会默默开一张算不出规则的桌。
  玩家开 `shanji_godot_build\山鸡杀.exe` → 主菜单 → 联机 → 输入 `localhost:8765`（本机）或房主 IP。

## 改动该怎么走

- **客户端功能、UI、机器人** → 只改 `shanji_godot\`，重打 pck 就完事，服务器不用动。
- **规则**（牌、武将技、判定、求桃链、胜负） → 也只改 `shanji_godot\`：`scripts\core\game_engine.gd` 加上宿主那一层 `scripts\host\engine_host.gd`，然后
  1. `godot_test\自检.exe --headless --path shanji_godot --script res://tests/test_engine.gd`（引擎侧 13 套）
  2. 重打 pck + 换服务器包（服务器带的宿主和客户端是同一份 pck）
- **传输/房间/观战/托管/倒计时** → 改 `server.py`，然后 `python -X utf8 test_*.py`（8 套全绿），再重打服务器包：
  `python -m PyInstaller --noconfirm --distpath dist_new 山鸡杀服务器.spec`（一次命令只跑一个 spec）
- 协议字段（宿主包形状、`pending_action` 的字段顺序）三处要一起改：`engine_host.gd`、`server.py`、Godot 桌面的 `_prompt_responder`，`host_stub.py` 那份假包跟着更新。

## 自检

```bash
# 一条命令跑全部：Godot 13 套 + Python 9 套 + 自对弈 12 局金标准
python toolserify.py

# 只跑一部分
python toolserify.py --godot-only -k ui
python toolserify.py --py-only -k engine_host
```

成功判据是每套输出里的 `N failures` 为 0（输出里不能有 `SCRIPT ERROR`），日志落在 `.verify_logs\`。
自对弈金标准在 `shanji_godot	ests\golden\selfplay_0.3.1.txt`：12 局（seed 1001-1012，四种模式）的逐步哈希必须逐字节一致——
规则改动如果动了行为，这里会直接指出第几局第几行变了。

`test_*.py` 里有几套会真起无头宿主进程（`test_engine_host`、`test_kick`、`test_prompt_timeout`、`test_hero_reroll`、`test_online_spectate`），跑起来慢是正常的；剩下几套只用 `host_stub.py` 的假宿主。
`test_mode_seats.py` 连宿主都不起，只验服务器那道「几个人开得了哪一桌」的闸门。
`_legacy_tk\` 里那 7 套 Tk 自检已经跟着客户端一起退役，`test_*.py` 这个通配符不再匹配它们。
`roles_probe.py`、`manual_bots_client.py` 要真连接，也不进自动套件。

## 重打客户端

```bash
# 推荐：一条命令（先 --import 再导 pck，顺带同步 dist\ 和 dist_new\）
python toolsuild.py --skip-gate --skip-server

# 等价的手工步骤
godot_test\自检.exe --headless --path shanji_godot --import
godot_test\自检.exe --headless --path shanji_godot --export-pack "Windows Desktop" "../shanji_godot_build/山鸡杀.pck"
```

服务器包用 `python toolsuild.py` 一起打（PyInstaller 读 `山鸡杀服务器.spec`，版本信息来自 `version_info.txt`）；
`dist\` 里必须同时有 `山鸡杀服务器.exe` 和客户端那对 `山鸡杀.exe` + `山鸡杀.pck`，`build.py` 会把三件套摆好，
并把同一套打成 `历史版本\山鸡杀_<版本>_win64.zip`（`--no-zip` 可跳过）。

`--import` 不能省：没有它导出的 pck 会缺资源。打完验一次：
`shanji_godot_build\山鸡杀.exe -- --demo --shot`（别加 `--headless`），
截图落在 `%APPDATA%\Godot\app_userdata\山鸡杀\table_shot.png`。

## 模式与武将

大乱斗 / 身份局 / 2V2（明牌、谜底）单机联机同一套。将池只有一本：服务器开机时向宿主问一次
`heroes`，拿到的就是 `hero_data.gd` 那 15 名，所以立绘皮肤那几位联机也能选了——
不存在「服务器不认这个武将，开局随机补一个」这种事。

每个模式对座位的要求也一样，两边同一个数：身份局 4 座起（主公、忠臣、反贼、内奸各一个），
2V2 两档钉死 4 座，大乱斗 2 座起。凑不满就开不了桌，服务器不会再悄悄换成一局大乱斗——
单人档靠人机数量下拉的下限把关（身份局从 4 个人机起，加上本人正好 5），
联机靠大厅那行小字写明还差几个人、并把「开始」按住（下限随房间回执发下来，字段 `mode_min_seats`）。
