"""
山鸡杀 - Tk 客户端【观星】安排牌序自检（窗口 withdraw，不上屏也不抢鼠标）

服务器测不到这一段，它只管收 top_ids/bottom_ids，玩家点得动点不动全在这扇窗里：
  1) 普通单击（不按 Ctrl）就要能把牌一张张攒进牌堆顶——旧代码用 EXTENDED，
     第二张一点下去前一张就没了，看着就是「观星选不了置顶牌」；
  2) 先点的排最上面，置顶顺序跟着点击顺序走，不是按牌在列表里的位置；
  3) 再点一下取消，那张退回牌堆底；
  4) 点「确认安排」发出去的就是这个顺序，没挑的全在 bottom_ids 里；
  5) 失焦不许清空高亮（exportselection 一开，确认那一下挑好的牌就看着消失了）；
  6) 牌面被服务器抹空时别闷着不响。

运行：python -X utf8 test_client_guanxing.py
"""

import tkinter as tk

import client as C

FAILS: list[str] = []
MY_ID = "a1"
## 抓下来的真实包形状：观星扣在手中的那几张就是牌堆顶的暗牌，只有发动者看得见。
CARDS = [
    {"card_id": 16, "name": "小测", "kind": "小测", "suit": "红桃", "number": 3,
     "suit_color": "red"},
    {"card_id": 17, "name": "肘", "kind": "肘", "suit": "方块", "number": 7,
     "suit_color": "red"},
    {"card_id": 18, "name": "闪", "kind": "闪", "suit": "黑桃", "number": 9,
     "suit_color": "black"},
    {"card_id": 19, "name": "方天画戟", "kind": "方天画戟", "suit": "梅花",
     "number": 5, "suit_color": "black"},
]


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


def state_with(cards):
    return {
        "phase": "playing", "turn": 3, "turn_phase": "准备阶段",
        "current_player_id": MY_ID, "mode": "identity",
        "deck_count": 40, "discard_count": 3, "hand_limit": 4,
        "roles_secret": True, "brawl_mode": False, "game_log": [],
        "players": [{
            "player_id": MY_ID, "name": "甲", "hp": 3, "max_hp": 4,
            "role": "忠臣", "alive": True, "hand_count": 2,
            "hero": {"name": "诸葛亮"},
            "equipment": {"weapon": None, "armor": None,
                          "horse_plus": None, "horse_minus": None},
        }],
        "hand_cards": CARDS[:2],
        "pending_action": {"type": "await_guanxing", "player": MY_ID,
                           "card_count": len(cards), "cards": cards},
    }


def find_listbox(w):
    for child in w.winfo_children():
        if isinstance(child, tk.Listbox):
            return child
        got = find_listbox(child)
        if got is not None:
            return got
    return None


def find_label(w):
    ## 置顶预览那一行是整窗唯一带「牌堆顶：」的 Label。
    for child in w.winfo_children():
        if isinstance(child, tk.Label) and "牌堆顶：" in str(child.cget("text")):
            return child
        got = find_label(child)
        if got is not None:
            return got
    return None


def find_button(w, text):
    for child in w.winfo_children():
        if isinstance(child, tk.Button) and str(child.cget("text")) == text:
            return child
        got = find_button(child, text)
        if got is not None:
            return got
    return None


def click(lb, index):
    """一次普通单击：MULTIPLE 模式下 Tk 就是把这一行翻转，然后报一次选中。
    真事件在无头窗口里送不达（主窗 withdraw 着，Tk 把发给隐藏窗口的事件全丢掉），
    所以补的那一下直接走 _guanxing_repaint——重画和收拢顺序的还是同一段代码。"""
    if lb.selection_includes(index):
        lb.selection_clear(index)
    else:
        lb.selection_set(index)
    c._guanxing_repaint()


def top_names(label) -> str:
    return str(label.cget("text")) if label is not None else ""


def open_dialog(cards):
    """返回 (dialog, listbox, 置顶预览 Label)。"""
    c.my_state = state_with(cards)
    before = len(dialogs)
    c._open_guanxing_dialog()
    if len(dialogs) == before:
        return None, None, None
    d = dialogs[-1]
    return d, find_listbox(d), find_label(d)


def main():
    global c, dialogs
    C.messagebox = DeadBox()
    c = C.GameClient()
    c.root.withdraw()
    c.sound.enabled = False
    c.online_mode = True
    c.player_id = MY_ID
    sent: list[dict] = []
    c._send_action = lambda data: sent.append(data)

    ## _make_dialog 造的 Toplevel 不是 root 的孩子，扫树扫不到，只能就地记一份。
    dialogs = []
    origin = c._make_dialog

    def spy(title, geometry="360x300"):
        d = origin(title, geometry)
        dialogs.append(d)
        return d

    c._make_dialog = spy

    ## 顺序这一步先单独钉住：Tk 的选中集恒是升序的，点击顺序只能自己记。
    check(C.guanxing_top_order([], [2]) == [2], "第一张点下的就是牌堆顶")
    check(C.guanxing_top_order([2], [0, 2]) == [2, 0], "第二张排到末尾，不按列表位置重排")
    check(C.guanxing_top_order([2, 0], [0]) == [0], "取消置顶的那张退回牌堆底")
    check(C.guanxing_top_order([2], [0, 1, 2]) == [2, 0, 1], "一次框选新增的补在末尾，先点的仍在上头")

    d, lb, preview = open_dialog(CARDS)
    check(d is not None and lb is not None, "发动者点「安排观星」能开出这扇窗")
    if lb is None:
        report()
        return
    check(lb.size() == 4, "窗里摆着牌堆顶那 %d 张：%d" % (len(CARDS), lb.size()))

    ## 这一条就是「无法选择置顶牌」的病根：EXTENDED 下普通单击会顶掉前一张。
    check(str(lb.cget("selectmode")).lower() == "multiple",
          "列表按普通单击多选来配（不是要点 Ctrl 的 %s）" % lb.cget("selectmode"))
    check(str(lb.cget("exportselection")).lower() in ("false", "0", "no"),
          "失焦不清空高亮，点确认那一下挑好的牌不会看着消失")

    # ---- 单击第三张，再单击第一张：两张都留着，顺序按点击走
    click(lb, 2)
    click(lb, 0)
    check(list(lb.curselection()) == [0, 2], "两张都还在选中状态：%s" % list(lb.curselection()))
    txt = top_names(preview)
    check("闪" in txt and txt.index("闪") < txt.index("小测"),
          "置顶顺序跟着点击顺序走：%s" % txt)
    check("牌堆顶：" in txt and "肘" not in txt, "没点过的不进置顶：%s" % txt)

    # ---- 再点第三张：取消，退回牌堆底
    click(lb, 2)
    txt = top_names(preview)
    check("闪" not in txt and "小测" in txt, "再点一下取消置顶：%s" % txt)

    # ---- 确认：只发这一个包，top/bottom 就是屏幕上那两排
    sent.clear()
    ok = find_button(d, "确认安排")
    check(ok is not None, "有一颗「确认安排」")
    if ok is not None:
        ok.invoke()
        c.root.update_idletasks()
        check(sent == [{"type": "respond_guanxing", "top_ids": [16],
                        "bottom_ids": [17, 18, 19]}],
              "确认发出去的就是这个顺序：%s" % sent)
        check(not d.winfo_exists(), "确认后这扇窗自己关掉")

    # ---- 一张都不挑：全沉底，引擎照样收得到空 top
    d2, _, _ = open_dialog(CARDS)
    sent.clear()
    find_button(d2, "确认安排").invoke()
    check(sent[-1:] == [{"type": "respond_guanxing", "top_ids": [],
                         "bottom_ids": [16, 17, 18, 19]}],
          "一张不挑就是把 X 张全压牌堆底：%s" % sent[-1:])

    # ---- 全部置顶
    d3, lb3, _ = open_dialog(CARDS)
    find_button(d3, "全部置顶").invoke()
    c.root.update_idletasks()
    check(list(lb3.curselection()) == [0, 1, 2, 3], "全部置顶把四张都选上：%s"
          % list(lb3.curselection()))
    sent.clear()
    find_button(d3, "确认安排").invoke()
    check(sent[-1:][0]["top_ids"] == [16, 17, 18, 19] and sent[-1:][0]["bottom_ids"] == [],
          "全部置顶发出去的就是这个顺序：%s" % sent[-1:])

    # ---- 牌面被抹空（旁人只收到张数）：不该开一扇空窗，也不该发任何包
    sent.clear()
    d4, _, _ = open_dialog([])
    check(d4 is None, "看不见牌面时不开空窗")
    check(sent == [], "没牌就别发安排包：%s" % sent)

    c.root.destroy()
    report()


def report():
    print("\n==== client guanxing: %d failures ====" % len(FAILS))
    for f in FAILS:
        print(" -", f)


main()
