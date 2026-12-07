"""
山鸡杀 - 出【肘】配音自检（headless）

运行：python -X utf8 test_attack_voice.py

规矩只有一条：**只要真有一张【肘】被打出去，就得听见那一声 man**，
普调、垫脚、跑操、借刀、丈八蛇矛、青龙偃月刀、武圣/龙胆替代，一路都不能漏；
反过来，「拒绝出【肘】」「【仁王盾】使黑色【肘】无效」这类只是*提到*【肘】的行
不许跟着响。识别靠的是引擎日志，所以两个引擎的措辞都要按同一套规则认下来。

顺带管两件事：
- sfx.py 能不能播这种「不是合成出来的」真实录音；
- Tk 客户端在日志窗口装满 20 条之后还认不认得出新的一行
  （过去拿条数当下标，满了以后动画和配音一起哑掉）。
"""

from game import (BasicCardKind, Card, CardType, EquipKind, GameEngine,
                  HEROES, StratagemKind, Suit, TurnPhase)
import client as C
import sfx

FAILS: list[str] = []


def check(cond: bool, label: str) -> bool:
    if cond:
        print("PASS:", label)
    else:
        print("FAIL:", label)
        FAILS.append(label)
    return cond


# ---------------------------------------------------------------- 日志措辞

## 有人打出【肘】的每一条日志模板（Python 引擎 / Godot 引擎各写各的措辞，
## 联机时 Tk 和 Godot 桌面读的都是 Python 服务器那份日志）。
ATTACK_LINES = [
    ## 出牌阶段正常一张肘
    "关羽 对 吕布 使用了【肘】",                      # game.py
    "关羽 对 吕布 使用【肘】",                        # game_engine.gd
    "关羽 发动【方天画戟】，对 吕布、赵云 使用了【肘】",
    ## 青龙偃月刀追一刀
    "关羽 发动【青龙偃月刀】，再次对 吕布 使用【肘】",
    ## 借刀杀人：持有者替人挨这一刀
    "吕布 对 刘备 打出了【肘】",                      # game.py
    "吕布 响应【借刀杀人】，对 刘备 打出【肘】",       # game_engine.gd
    ## 垫脚（决斗）轮流压
    "赵云 在【垫脚】中打出了【肘】",
    "赵云 在【垫脚】中打出【肘】",
    ## 跑操（群体锦囊）应答
    "关羽 打出了【肘】",
    "关羽 打出【肘】响应【跑操】",
    ## 丈八蛇矛与武将技能：把别的牌当肘用
    "张飞 发动【丈八蛇矛】，将两张牌当【肘】对 吕布 使用",
    "关羽 发动【武圣】，以【闪】当【肘】对 吕布 使用",
    "关羽 以【赤兔马】当【肘】打出",
    "关羽 以【赤兔马】当【肘】响应【跑操】",
]

## 只是提到【肘】、并没有真打出一张的行。
QUIET_LINES = [
    "吕布 拒绝出【肘】",
    "吕布 拒绝出【肘】，刘备 获得了【青釭剑】",
    "吕布 未出【肘】，武器【青釭剑】被 刘备 获得",
    "吕布 的【仁王盾】使黑色【肘】无效",
    "吕布 的【藤甲】使普通【肘】无效",
    "关羽 的【肘】被 吕布 的【八卦阵】抵消",
    "【朱雀羽扇】生效，此【肘】视为火【肘】",
    "吕布 闪避了【肘】",
    "等待 吕布 响应【肘】",
    "关羽 本回合已使用过【肘】",
    "大乔【空城】生效，不能成为【肘】的目标",
    "　　效果：攻击范围 2。你使用【肘】无视目标的防具。",
    "　　效果：当你的【肘】被【闪】抵消后，你可以立即对该角色再使用一张【肘】。",
]


def test_wording():
    bad = [line for line in ATTACK_LINES if not C.is_attack_play_line(line)]
    check(not bad, "每一条出肘日志都认出来了（漏了：%s）" % "、".join(bad))
    wrong = [line for line in QUIET_LINES if C.is_attack_play_line(line)]
    check(not wrong, "光提到【肘】的行不配音（误响：%s）" % "、".join(wrong))


# ---------------------------------------------------------------- 真实录音

def test_external_sound():
    check("man" in sfx.EXTERNAL_SOUNDS, "man 记在真实录音名单里，不参与合成")
    path = sfx._write_wav("man")
    check(path and sfx.os.path.exists(path), "man.wav 直接就用现成的文件：%s" % path)
    check(sfx._write_wav("没听过的音效") is None, "既没配方又没文件的音色返回空")
    player = sfx.SoundPlayer()
    player._winsound = None            # 非 Windows / 无音频设备时不许炸
    player.play("man")
    player.warm()
    check(True, "没有 winsound 时播 man 与 warm 都只是静默")


class SoundLog:
    def __init__(self):
        self.played: list[str] = []

    def play(self, name: str):
        self.played.append(name)

    def warm(self):
        pass


# ---------------------------------------------------------------- Tk 窗口滑动

def test_client_window():
    c = C.GameClient()
    c.root.withdraw()                       # 不上屏、不抢鼠标
    snd = SoundLog()
    c.sound = snd

    old = ["铺垫%02d" % i for i in range(25)]
    win = old[-20:]                         # 服务器只回传最近 20 条
    c.game_state = {"game_log": list(win), "players": []}
    c._check_log_animations()
    check(snd.played == [], "刚上牌桌那份历史日志只当地基，不补演")

    win2 = win[1:] + ["甲 对 乙 使用了【肘】"]
    c.game_state = {"game_log": win2, "players": []}
    c._check_log_animations()
    check(snd.played == ["man"], "日志窗口装满 20 条以后，新的一行照样认得出来")

    win3 = win2[1:] + ["乙 拒绝出【肘】"]
    c.game_state = {"game_log": win3, "players": []}
    c._check_log_animations()
    check(snd.played == ["man"], "窗口里滑进来的否定行不配音")

    ## 一帧里挤了好几行（机器人连续行动）也只需要响一声。
    win4 = win3[1:] + ["丙 对 丁 使用了【肘】", "丁 对 戊 使用了【肘】"]
    c.game_state = {"game_log": win4, "players": []}
    c._check_log_animations()
    check(snd.played == ["man", "man"], "同一帧里两次出肘只喊一声：%s" % snd.played)


# ---------------------------------------------------------------- 引擎真跑一遍

def mk(cid: int, kind, name: str, ctype=CardType.BASIC,
       suit=Suit.SPADES, number: int = 9) -> Card:
    return Card(cid, suit, number, ctype, kind, name)


def table3() -> GameEngine:
    """三个张飞：没有回合开始技能，也不会受伤触发奸雄/反馈/刚烈，结算才可控。"""
    eng = GameEngine()
    for i in range(3):
        eng.add_player(f"p{i}", f"甲{i}")
    eng.start_game(True, {f"p{i}": "张飞" for i in range(3)})
    for pid, p in eng.players.items():      # 一桌不许重名，把座位钉回去
        p.hero = HEROES["张飞"]
        p.max_hp = p.hp = p.hero.hp
        p.hand_cards.clear()
    eng.current_player_idx = eng.seat_order.index("p0")
    eng.turn_phase = TurnPhase.PLAY
    eng.pending_action = {"type": "await_play", "player": "p0"}
    return eng


def heard(eng: GameEngine, cut: int) -> list[str]:
    """第 cut 行之后新写出来的、真算「打出一张肘」的日志。

    日志窗口会滑，拿最后几行当「新增」会把旧那条肘重新算进来，所以按行号切。
    """
    return [line for line in eng.game_log[cut:] if C.is_attack_play_line(line)]


def test_engine_paths():
    ## 1) 出牌阶段一张肘：目标拒绝，日志里只该认出出牌那一条。
    eng = table3()
    eng.players["p0"].hand_cards.append(mk(10, BasicCardKind.ATTACK, "肘"))
    eng.players["p1"].hand_cards.append(mk(11, BasicCardKind.DODGE, "闪"))
    cut = len(eng.game_log)
    eng.play_card("p0", 10, ["p1"])
    lines = heard(eng, cut)
    check(len(lines) == 1 and "使用了【肘】" in lines[0],
          "正常出肘在日志里认得出：%s" % lines)
    cut = len(eng.game_log)
    eng.respond_dodge("p1", None)
    check(not heard(eng, cut), "目标不出闪的后续行不配音：%s" % eng.game_log[cut:])

    ## 2) 垫脚轮流压：每一次真的压上一张肘都算一次。
    eng = table3()
    eng.players["p0"].hand_cards.append(mk(20, StratagemKind.DUEL, "垫脚", CardType.STRATAGEM))
    eng.players["p1"].hand_cards.append(mk(21, BasicCardKind.ATTACK, "肘"))
    cut = len(eng.game_log)
    eng.play_card("p0", 20, ["p1"])
    eng.respond_duel((eng.pending_action or {}).get("current", "p1"), 21)
    lines = heard(eng, cut)
    check(any("垫脚" in line for line in lines), "垫脚里压上去的肘认得出：%s" % lines)

    ## 3) 跑操应答：普通肘与「当肘用」的红色牌都要响，且日志说清当成了什么。
    eng = table3()
    eng.players["p0"].hand_cards.append(mk(30, StratagemKind.BARBARIAN, "跑操", CardType.STRATAGEM))
    eng.players["p1"].hand_cards.append(mk(31, BasicCardKind.ATTACK, "肘"))
    p2 = eng.players["p2"]
    p2.hero = HEROES["关羽"]
    ## 顶跑操用的是张红色大台北：既是关羽的【武圣】替代牌，又不会引来无懈可击那道问链。
    p2.hand_cards.append(mk(32, BasicCardKind.PEACH, "大台北",
                            suit=Suit.HEARTS, number=3))
    cut = len(eng.game_log)
    eng.play_card("p0", 30, [])
    ## 应答顺序跟着队列走：座位可能被洗过，硬按 p1、p2 点会点空。
    asked = []
    while (eng.pending_action or {}).get("type") == "await_aoe":
        head = eng.pending_action["queue"][0]
        asked.append(head)
        hand = eng.players[head].hand_cards
        eng.respond_aoe(head, hand[0].card_id if hand else None)
    lines = eng.game_log[cut:]
    check(any(C.is_attack_play_line(line) and line.endswith("打出了【肘】")
              for line in lines), "用普通肘应答跑操：%s" % lines)
    check(any(C.is_attack_play_line(line) and "当【肘】" in line for line in lines),
          "关羽拿红牌顶跑操，日志写成当【肘】：%s" % lines)
    check(len(asked) == 2, "手里有牌的两位都被问到过：%s" % asked)

    ## 4) 借刀：出了肘响一声，拒绝出肘一声都不许响。
    eng = table3()
    eng.players["p0"].hand_cards.append(
        mk(40, StratagemKind.BORROW_SWORD, "借刀杀人", CardType.STRATAGEM))
    w = mk(41, EquipKind.WEAPON, "测试剑", CardType.EQUIPMENT)
    w.attack_range = 3
    eng.players["p1"].equipment.weapon = w
    eng.players["p1"].hand_cards.append(mk(42, BasicCardKind.ATTACK, "肘"))
    cut = len(eng.game_log)
    eng.play_card("p0", 40, ["p1", "p2"])
    eng.respond_borrow_sword("p1", 42)
    lines = heard(eng, cut)
    check(len(lines) == 1, "借刀借出来的这一刀认得出：%s" % lines)

    ## 手里一张肘都没有：这一问在开出来那一刻就被引擎替他答完了，一声都不该响。
    eng = table3()
    eng.players["p0"].hand_cards.append(
        mk(50, StratagemKind.BORROW_SWORD, "借刀杀人", CardType.STRATAGEM))
    w2 = mk(51, EquipKind.WEAPON, "测试剑", CardType.EQUIPMENT)
    w2.attack_range = 3
    eng.players["p1"].equipment.weapon = w2
    cut = len(eng.game_log)
    eng.play_card("p0", 50, ["p1", "p2"])
    check(not heard(eng, cut), "拒绝出【肘】那一路一声都不响：%s" % eng.game_log[cut:])
    check((eng.pending_action or {}).get("type") != "await_borrow_sword",
          "没牌可出时借刀这一问不会挂着等人")


def main():
    test_wording()
    test_external_sound()
    test_client_window()
    test_engine_paths()
    print("-" * 46)
    if FAILS:
        print("有 %d 条没过：" % len(FAILS))
        for f in FAILS:
            print("  -", f)
        raise SystemExit(1)
    print("出肘配音全部认对。")


if __name__ == "__main__":
    main()
