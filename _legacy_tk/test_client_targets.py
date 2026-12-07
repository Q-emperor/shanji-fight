"""
山鸡杀 - Tk 客户端「点选目标 / 点选牌」那些列表的自检（窗口 withdraw，不上屏也不抢鼠标）

观星那回是同一类病：列表按 EXTENDED 配，普通单击会把其余选中顶掉，玩家不按住 Ctrl 就点不动第二个，
于是界面写着「可多选」而实际只能选一个。这轮把剩下的选框一起钉死：
  1) 多选目标（方天画戟的【肘】最多 3 个）用 MULTIPLE，普通单击就能一张张攒上；
  2) 灰掉的行（藤甲免疫 / 空城 / 无牌可拆）当场别想混过去，确认时说明是谁、为什么；
  3) 超过上限不再静默截断，退回让玩家自己取消一个；
  4) 双击某一行＝只打这一个（MULTIPLE 下 Tk 会把那行翻两下，不补这一下双击就变成选空）；
  5) exportselection 一律关掉，焦点移到按钮上不许把高亮清空；
  6) 单选框（蛇矛、借刀两段、盲选牌、手点目标、房间名单）配 BROWSE，别让人 Ctrl/Shift 框出一串却只取第一个。

运行：python -X utf8 test_client_targets.py
"""

import os

import tkinter as tk

import client as C

FAILS: list[str] = []
MY_ID = "a1"
CARD_ZHOU = {"card_id": 31, "name": "肘", "kind": "肘", "suit": "方块", "number": 7,
             "suit_color": "red"}
CARD_JIEDAO = {"card_id": 32, "name": "借刀杀人", "kind": "借刀杀人", "suit": "黑桃",
               "number": 4, "suit_color": "black"}
FANGTIAN = {"name": "方天画戟", "kind": "方天画戟", "attack_range": 3}


class DeadBox:
    def _rec(self, *args):
        pass

    showinfo = showwarning = showerror = _rec

    @staticmethod
    def askyesno(*args):
        return True


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


def equip(weapon=None, armor=None):
    return {"weapon": weapon, "armor": armor, "horse_plus": None, "horse_minus": None}


def other(pid, name, **kw):
    p = {"player_id": pid, "name": name, "hp": 3, "max_hp": 3, "role": "忠臣",
         "hero": {"name": "张飞"}, "hand_count": 2, "alive": True,
         "equipment": equip()}
    p.update(kw)
    return p


def state_for(others, hand_cards, my_equip=None):
    me = {"player_id": MY_ID, "name": "甲", "hp": 4, "max_hp": 4, "role": "主公",
          "hero": {"name": "刘备"}, "hand_count": 2, "alive": True,
          "equipment": my_equip or equip()}
    return {
        "phase": "playing", "turn": 3, "turn_phase": "出牌阶段",
        "current_player_id": MY_ID, "mode": "identity",
        "deck_count": 30, "discard_count": 2, "hand_limit": 4,
        "roles_secret": True, "game_log": [],
        "players": [me] + others,
        "hand_cards": hand_cards,
    }


def table_others():
    """六个位子：0/3/4/5 能打，1 藤甲免疫，2 空城。"""
    return [
        other("b2", "乙"),
        other("b3", "丙", equipment=equip(armor={"name": "藤甲", "kind": "藤甲"})),
        other("b4", "丁", hero={"name": "诸葛亮"}, hand_count=0),
        other("b5", "戊"),
        other("b6", "己"),
        other("b7", "庚"),
    ]


def find_listboxes(w):
    out = []
    for child in w.winfo_children():
        if isinstance(child, tk.Listbox):
            out.append(child)
        out.extend(find_listboxes(child))
    return out


def find_button(w, text):
    for child in w.winfo_children():
        if isinstance(child, tk.Button) and str(child.cget("text")) == text:
            return child
        got = find_button(child, text)
        if got is not None:
            return got
    return None


def is_off(v) -> bool:
    return str(v).lower() in ("false", "0", "no")


def config_ok(lbs, want="multiple"):
    bad = []
    for lb in lbs:
        mode = str(lb.cget("selectmode")).lower()
        if mode != want or not is_off(lb.cget("exportselection")):
            bad.append("%s/export=%s" % (mode, lb.cget("exportselection")))
    return bad


def click(lb, index):
    """一次普通单击。MULTIPLE 下 Tk 就是把这一行翻转；BROWSE 下 Tk 会把选中收拢成这一行。
    无头窗口里真事件送不达（主窗 withdraw 着），所以直接改选中集，语义照这两种模式来。"""
    if str(lb.cget("selectmode")).lower() == "browse":
        lb.selection_clear(0, tk.END)
        lb.selection_set(index)
    elif lb.selection_includes(index):
        lb.selection_clear(index)
    else:
        lb.selection_set(index)


def main():
    global c, dialogs, msgs, sent
    C.messagebox = DeadBox()
    c = C.GameClient()
    c.root.withdraw()
    c.sound.enabled = False
    c.online_mode = True
    c.player_id = MY_ID
    sent = []
    msgs = []
    c._send_action = lambda data: sent.append(data)
    c._show_inline_msg = lambda text, color=None: msgs.append(text)

    dialogs = []
    origin = c._make_dialog

    def spy(title, geometry="360x300"):
        d = origin(title, geometry)
        dialogs.append(d)
        return d

    c._make_dialog = spy

    def open_targets(max_targets, others=None, hand=None, my_equip=None):
        c.my_state = state_for(others if others is not None else table_others(),
                               hand if hand is not None else [CARD_ZHOU], my_equip)
        before = len(dialogs)
        c._select_target_for_card(CARD_ZHOU["card_id"], max_targets)
        if len(dialogs) == before:
            return None, None
        d = dialogs[-1]
        return d, find_listboxes(d)[0]

    def cancel(d):
        """关掉这扇窗：有「取消」按钮就走按钮，顺便验一次这条路径。"""
        btn = find_button(d, "取消")
        if btn is not None:
            btn.invoke()
        elif d.winfo_exists():
            d.destroy()
        c.root.update_idletasks()

    # ---- 多选目标：方天画戟的【肘】，普通单击就该攒得起来
    d, lb = open_targets(3, my_equip=equip(weapon=FANGTIAN))
    check(d is not None and lb is not None, "出一张【肘】能开「选择目标」这扇窗")
    if lb is None:
        report()
        return
    check(lb.size() == 6, "六个活人都列出来：%d 行" % lb.size())
    bad = config_ok([lb], "multiple")
    check(not bad, "多选列表按 MULTIPLE 配（不用按住 Ctrl）：%s" % bad)

    click(lb, 4)
    click(lb, 0)
    check(list(lb.curselection()) == [0, 4],
          "连着单击两下，两张都还选着：%s" % list(lb.curselection()))

    # ---- 灰掉的行：混进选集就别想出去，还要说清楚是谁
    lb.selection_clear(0, tk.END)
    click(lb, 0)
    click(lb, 1)
    click(lb, 2)
    sent.clear()
    msgs.clear()
    find_button(d, "确认出牌").invoke()
    check(sent == [], "有打不到的目标就不出这张牌：%s" % sent)
    check(bool(d.winfo_exists()), "被拦下来时这扇窗还开着")
    check(any("无法选择" in m and "丙" in m and "丁" in m for m in msgs),
          "把两位打不到的名字都写出来：%s" % msgs)
    check(any("藤甲免疫" in m for m in msgs), "顺手说明第一个为什么打不到：%s" % msgs)

    cancel(d)
    check(not d.winfo_exists(), "取消就把窗关掉")

    # ---- 超过上限：不再静默截断前 N 个（座位序不等于玩家挑的那个序）
    d2, lb2 = open_targets(3, my_equip=equip(weapon=FANGTIAN))
    for i in (0, 3, 4, 5):
        click(lb2, i)
    sent.clear()
    msgs.clear()
    find_button(d2, "确认出牌").invoke()
    check(sent == [], "点了 4 个（上限 3）就别替玩家偷偷丢一个：%s" % sent)
    check(any("最多选 3 个" in m for m in msgs), "让他知道超了：%s" % msgs)
    click(lb2, 5)
    sent.clear()
    msgs.clear()
    find_button(d2, "确认出牌").invoke()
    check(sent == [{"type": "play_card", "card_id": 31, "targets": ["b2", "b5", "b6"]}],
          "取消一个之后照常出牌，三个目标都发出去：%s" % sent)
    check(not d2.winfo_exists(), "确认发出去这扇窗就该关掉")

    # ---- 单选目标：BROWSE，一次一个，点灰的一样要拦（带着方天画戟只为把距离这层挡掉）
    d3, lb3 = open_targets(1, my_equip=equip(weapon=FANGTIAN))
    bad = config_ok([lb3], "browse")
    check(not bad, "单选列表是 BROWSE，不给人框出一串：%s" % bad)
    sent.clear()
    msgs.clear()
    click(lb3, 1)
    find_button(d3, "确认出牌").invoke()
    check(sent == [], "防具吃不下这张牌就别出：%s" % sent)
    check(any("无法选择 丙" in m for m in msgs), "单选也讲明白是谁：%s" % msgs)
    sent.clear()
    click(lb3, 3)
    find_button(d3, "确认出牌").invoke()
    check(sent == [{"type": "play_card", "card_id": 31, "targets": ["b5"]}],
          "换一行就出给那一位：%s" % sent)

    # ---- 双击那一行＝只打这一个：Tk 已经把那行翻回未选中，得自己钉住
    d4, lb4 = open_targets(1, my_equip=equip(weapon=FANGTIAN))
    check(str(lb4.bind("<Double-Button-1>")) != "", "双击这一行是有绑定的")
    seen = []
    lb4.selection_set(0)
    lb4.selection_set(3)
    lb4.nearest = lambda y: 4          ## nearest 是 Tk 的活，无头里把行号直接喂进去
    c._pick_row_and_confirm(lb4, 6, 0, lambda: seen.append(list(lb4.curselection())))
    check(seen == [[4]], "双击时按鼠标那一行钉成唯一目标：%s" % seen)
    if d4.winfo_exists():
        cancel(d4)

    # ---- 其余点选框一律不许是 EXTENDED
    c.my_state = state_for(table_others(), [CARD_ZHOU, {"card_id": 33, "name": "闪",
                                                       "kind": "闪", "suit": "红桃",
                                                       "number": 2, "suit_color": "red"}])
    c._select_zhangba_target([31, 33])
    dz = dialogs[-1]
    bad = config_ok(find_listboxes(dz), "browse")
    check(not bad, "【丈八蛇矛】选目标是 BROWSE：%s" % bad)
    cancel(dz)

    c._select_target_dialog()
    dt = dialogs[-1]
    bad = config_ok(find_listboxes(dt), "browse")
    check(not bad, "手点目标那扇窗是 BROWSE：%s" % bad)
    cancel(dt)

    c.my_state = state_for([other("b2", "乙", equipment=equip(weapon=FANGTIAN)),
                            other("b5", "戊")], [CARD_JIEDAO])
    c._select_borrow_targets(CARD_JIEDAO["card_id"])
    db = dialogs[-1]
    lbs = find_listboxes(db)
    check(len(lbs) == 2, "借刀杀人有「持有者 + 被攻击者」两排：%d 排" % len(lbs))
    bad = config_ok(lbs, "browse")
    check(not bad, "借刀杀人的两排都是 BROWSE：%s" % bad)
    cancel(db)

    c.my_state = state_for(table_others(), [CARD_ZHOU])
    c.my_state["pending_action"] = {
        "type": "await_pick_card", "player": MY_ID, "mode": "steal", "target": "b2",
        "options": [{"card_id": 91, "hidden": True},
                    {"card_id": 92, "name": "藤甲", "hidden": False}]}
    c._open_pick_card_dialog()
    dp = dialogs[-1]
    bad = config_ok(find_listboxes(dp), "browse")
    check(not bad, "盲选牌那扇窗是 BROWSE：%s" % bad)
    cancel(dp)

    src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "client.py"),
               encoding="utf-8").read()
    check("tk.EXTENDED" not in src, "client.py 里再也没有 tk.EXTENDED 的选框")

    c.root.destroy()
    report()


def report():
    print("\n==== client targets: %d failures ====" % len(FAILS))
    for f in FAILS:
        print(" -", f)


main()
