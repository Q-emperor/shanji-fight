"""
山鸡杀 - Tk 客户端观战界面自检（把窗口 withdraw 掉，不上屏也不抢鼠标）

三条规矩：对局中途进来的连接只能看不能动；手牌、动作按钮这些「有椅子才有的东西」
一律收掉，观战条报人数；只有正由 AI 代打的椅子才给接管入口，接管成功那一刻
桌面要翻回正常态（自己的手牌回来、观战条收走）。

这些都在客户端界面上，服务器测不到，所以把报文直接喂给 _dispatch_message 看树。

运行：python -X utf8 test_client_spectate.py
"""

import sys
import tkinter as tk

import client as C

FAILS: list[str] = []


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


class DeadMessageBox:
    """弹窗会把测试停在人面前：全部记下来，绝不真弹。"""

    def __init__(self):
        self.calls: list[tuple[str, str]] = []

    def _rec(self, *args):
        self.calls.append((str(args[0]), str(args[1])))

    showinfo = showwarning = showerror = _rec


def seat(pid: str, name: str, hero: str = "刘备", hp: int = 4, cards: int = 3,
         alive: bool = True, role: str = "主公") -> dict:
    return {
        "player_id": pid, "name": name,
        "hero": {"name": hero, "kingdom": "蜀"},
        "hp": hp, "max_hp": 4, "hand_count": cards,
        "equipment": {}, "judge_area": [],
        "is_alive": alive, "is_dying": False, "role": role, "team": -1,
    }


def state_packet(players: list[dict], *, ai: list[str] = (), spectators: int = 0,
                 phase: str = "playing", **extra) -> dict:
    st = {
        "phase": phase,
        "turn_phase": "出牌阶段",
        "turn_number": 3,
        "current_player_id": players[0]["player_id"],
        "players": players,
        "deck_count": 20, "discard_count": 5,
        "game_log": ["第3回合开始"],
        "brawl_mode": False, "team_mode": False, "team_open": False,
        "team_lords": {}, "pending_action": None, "stats": {},
        "ai_controlled": list(ai), "spectators": spectators,
        "roles_secret": False,
    }
    st.update(extra)
    ## 服务器盖标的方式一样：托管与否写在每一行上，桌面才知道该给谁挂「托」。
    for p in st["players"]:
        p["ai_controlled"] = p["player_id"] in ai
    return st


def texts(widget) -> list[str]:
    out: list[str] = []

    def walk(w):
        for child in w.winfo_children():
            if isinstance(child, tk.Label):
                out.append(str(child.cget("text")))
            walk(child)

    walk(widget)
    return out


def row_text(c, pid: str) -> str:
    frame = c._player_frames.get(pid)
    return " ".join(texts(frame)) if frame is not None else ""


def main():
    box = DeadMessageBox()
    C.messagebox = box                     # 模块级 from-import，换掉名字就挡住了弹窗
    c = C.GameClient()
    c.root.withdraw()                      # 窗口不上屏，控件树照样建、照样读
    c.sound.enabled = False
    sent: list[dict] = []
    c._send_action = lambda data: sent.append(data)

    seats = [seat("a1", "甲"), seat("a2", "乙", "关羽", role="忠臣"),
             seat("a3", "丙", "孙权", role="反贼")]

    # ---- 对局中途进来：给的是观战席，直接上牌桌，不进准备间
    c._dispatch_message({
        "type": "room_joined", "player_id": "spec_1", "room_name": "观战房",
        "host_id": "a1", "is_host": False, "announcement": "", "token": "",
        "spectating": True, "hero_choices": [], "rerolls_left": 0, "takeover": ["a2"],
    })
    c.root.update_idletasks()
    check(c.spectating is True, "回包里的观战标记落到了客户端状态上")
    check(c._ui('players_inner') is not None, "观战的人上的是牌桌页")
    check(c._ui('lobby_chat') is None, "准备间没被建出来（观战席没有椅子）")

    c._dispatch_message({"type": "game_state",
                         "data": state_packet(seats, ai=["a2"], spectators=2)})
    c.root.update_idletasks()
    check(len(c._player_frames) == 3, "三个座位都画了出来：%d" % len(c._player_frames))
    check("乙" in row_text(c, "a2") and "关羽" in row_text(c, "a2"),
          "座位行带着武将和体力：%s" % row_text(c, "a2"))
    check("3牌" in row_text(c, "a1"), "别人手上的牌按张数明牌：%s" % row_text(c, "a1"))
    check("托管" in row_text(c, "a2"), "AI 代打的那一位挂着托管：%s" % row_text(c, "a2"))
    check("托管" not in row_text(c, "a1") and "离线" not in row_text(c, "a1"),
          "还在自己打的人不被误标")
    check(c._ui('_spec_label').cget("text") == "观战中 · 2 人观看",
          "观战条报得出人数：%s" % c._ui('_spec_label').cget("text"))

    ## 判定区是明牌：挂着【音乐】【直升机】的人，座位上要扫得到，
    ## 不能等日志蹦出来才反应过来自己下回合要被拖住。
    seats[1]["judge_area"] = [{"card_id": "j1", "name": "音乐", "suit": "黑", "number": 7},
                              {"card_id": "j2", "name": "直升机", "suit": "红", "number": 2}]
    seats[1]["equipment"] = {"weapon": {"card_id": "w1", "name": "测试剑", "attack_range": 3}}
    c._dispatch_message({"type": "game_state",
                         "data": state_packet(seats, ai=["a2"], spectators=2)})
    c.root.update_idletasks()
    row2 = row_text(c, "a2")
    check("判定:音乐" in row2 and "判定:直升机" in row2, "判定区两张都写在座位上：%s" % row2)
    check("武器:测试剑" in row2, "装备那一行没被判定行挤掉：%s" % row2)
    check("判定:" not in row_text(c, "a1"), "判定区空着的人不占一行")

    seats[1]["judge_area"] = []
    seats[1]["equipment"] = {}
    c._dispatch_message({"type": "game_state",
                         "data": state_packet(seats, ai=["a2"], spectators=2)})
    c.root.update_idletasks()
    check("判定:" not in row_text(c, "a2"), "判定完（或被拆掉）后那一行跟着收：%s" % row_text(c, "a2"))

    ## 手牌、动作这一排在观战席上不该出现（pack_forget 之后 winfo_manager 是空串）。
    check(c.hand_frame.winfo_manager() == "" and c.cards_frame.winfo_manager() == ""
          and c.action_frame.winfo_manager() == "",
          "手牌栏和动作栏都收掉了")
    check(all(b.winfo_manager() == "" for b in c._action_btns.values()),
          "一个动作按钮都没露出来")

    # ---- 点座位只是看
    c._on_player_click("a1", "甲")
    check(c.selected_target is None, "观战席点座位不进选目标流程")

    # ---- 接管入口只给 AI 代打的那把椅子
    btns = c._ui('_spec_takeover_box').winfo_children()
    check(len(btns) == 1 and "乙" in str(btns[0].cget("text")),
          "接管按钮点名是谁的位子：%s" % (btns[0].cget("text") if btns else "没有按钮"))
    btns[0].invoke()
    check(sent == [{"type": "take_over", "seat": "a2"}],
          "点接管就是替这个座位要椅子：%s" % sent)

    ## 又有一位退出：托管名单变了，按钮跟着补一颗（不能停留在老那一排）。
    c._dispatch_message({"type": "game_state",
                         "data": state_packet(seats, ai=["a2", "a3"], spectators=1)})
    c.root.update_idletasks()
    btns = c._ui('_spec_takeover_box').winfo_children()
    check(len(btns) == 2, "第二位托管时接管入口跟着补一个：%d 颗" % len(btns))
    ## 同一份托管名单再来一包，不该把按钮拆了重建（悬停动画会跟着抖）。
    before = c._ui('_spec_takeover_box').winfo_children()
    c._dispatch_message({"type": "game_state",
                         "data": state_packet(seats, ai=["a2", "a3"], spectators=1)})
    c.root.update_idletasks()
    check(c._ui('_spec_takeover_box').winfo_children() == before,
          "托管名单没变就不重画接管那一排")

    # ---- 接管成功：这条连接从看客变成座位上的人
    sent.clear()
    c._dispatch_message({
        "type": "took_over", "player_id": "a2", "token": "tk", "hero_name": "关羽",
        "room_id": "r1", "room_name": "观战房", "host_id": "a1", "is_host": False,
        "mode": "identity", "mode_text": "身份模式", "takeover": ["a3"],
    })
    c._dispatch_message({"type": "your_state", "data": dict(
        state_packet(seats, ai=["a3"], spectators=1),
        hand_cards=[{"card_id": "c1", "name": "肘", "kind": "肘", "suit": "黑",
                     "suit_color": "黑", "card_type": "basic"}],
        hand_limit=4)})
    c.root.update_idletasks()
    check(c.spectating is False and c.player_id == "a2",
          "编号换成了那个座位：%s" % c.player_id)
    check(c.room_token == "tk", "重连凭证跟着座位一起接手")
    check(c._ui('_spec_label') is None, "观战条收掉了")
    check(c.hand_frame.winfo_manager() == "pack" and len(c._ui('cards_inner').winfo_children()) == 1,
          "自己的手牌回来了：%d 张" % len(c._ui('cards_inner').winfo_children()))
    check("托管" not in row_text(c, "a2") and "托管" in row_text(c, "a3"),
          "接手的这一位不再标托管")
    c._on_player_click("a1", "甲")
    check(c.selected_target == "a1", "坐回椅子就能选目标了")

    ## 求桃按钮跟着走：不该是常驻的（过去它俩漏在重排名单外，谁都看得见）。
    c._dispatch_message({"type": "your_state", "data": dict(
        state_packet(seats, ai=["a3"]),
        hand_cards=[{"card_id": "c1", "name": "大台北", "kind": "大台北", "suit": "红",
                     "suit_color": "红", "card_type": "basic"}],
        hand_limit=4,
        pending_action={"type": "await_peach", "ask_queue": ["a2"], "dying": "a1"})})
    c.root.update_idletasks()
    check(c._action_btns["peach_play"].winfo_manager() == "pack"
          and c._action_btns["peach_pass"].winfo_manager() == "pack",
          "问到头上时求桃两个按钮露出来")
    c._dispatch_message({"type": "your_state", "data": dict(
        state_packet(seats, ai=["a3"]),
        hand_cards=[{"card_id": "c1", "name": "大台北", "kind": "大台北", "suit": "红",
                     "suit_color": "红", "card_type": "basic"}],
        hand_limit=4)})
    c.root.update_idletasks()
    ## 「取消目标」跟着刚才点中的目标走，那是上一行点座位留下的，不算回合动作。
    still = sorted(k for k, b in c._action_btns.items()
                   if b.winfo_manager() and k != "clear_target")
    check(still == [], "没轮到也没被问时一个动作按钮都不露：%s" % still)

    # ---- 公屏聊天：上了牌桌就该往桌面聊天栏写（老代码往销毁掉的大厅栏写，整条消息丢掉）
    c._dispatch_message({"type": "chat", "player_id": "spec_9",
                         "name": "观众·围观的", "text": "这刀漂亮"})
    c.root.update_idletasks()
    panel = c._ui('chat_log')
    check(panel is not None and "观众·围观的" in panel.get("1.0", tk.END),
          "桌面聊天栏收下了观战席的话：%r" % (panel.get("1.0", tk.END) if panel else None))

    # ---- 这一局打完：坐着的人回大厅，纯看客下场
    c._dispatch_message({"type": "return_to_lobby"})
    c.root.update_idletasks()
    check(c._ui('lobby_chat') is not None and c.spectating is False,
          "接管上来的人跟着回大厅，等下一局上桌")

    c._dispatch_message({
        "type": "room_joined", "player_id": "spec_2", "room_name": "观战房",
        "host_id": "a1", "is_host": False, "announcement": "", "token": "",
        "spectating": True, "hero_choices": [], "rerolls_left": 0, "takeover": [],
    })
    c._dispatch_message({"type": "game_state",
                         "data": state_packet(seats, spectators=1)})
    c.root.update_idletasks()
    check(c._ui('_spec_takeover_box').winfo_children() == [],
          "没人托管时接管那一排是空的")
    c._dispatch_message({"type": "return_to_lobby"})
    c.root.update_idletasks()
    check(c.spectating is False and c.ws is None and c._ui('lobby_chat') is None,
          "本局结束时纯观战的下场：不再挂在房间里")
    check(any("观战结束" in " ".join(call) for call in box.calls),
          "下场时说清了为什么：%s" % box.calls)

    c.root.destroy()

    print("\n==== tk spectate ui: %d failures ====" % len(FAILS))
    for f in FAILS:
        print("  -", f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
