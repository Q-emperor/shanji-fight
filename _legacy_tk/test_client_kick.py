"""
山鸡杀 - Tk 客户端「踢出选中玩家」自检（窗口 withdraw，不上屏也不抢鼠标）

按钮点下去要发生什么，全在界面上，服务器测不到：
  1) 列表每一行得对得上房间里的座位号——只按第几行现算，画完到点击之间状态包换了一版就踢错人；
  2) 选中自己 / 没选中 / 行号过期，都要有一句看得见的回话，不能闷着返回；
  3) 人机那一行走的是 remove_bot，别把 bot_ 的 id 当真人踢；
  4) 房主交接之后「踢出选中玩家」这颗按钮要跟着挪到新房主屏幕上。

运行：python -X utf8 test_client_kick.py
"""

import asyncio
import json
import threading
import time
import tkinter as tk

import client as C

FAILS: list[str] = []


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


class AnswerBox:
    """弹窗在测试里只会卡住批跑：全部记账，askyesno 一律答「确定」。"""

    def __init__(self):
        self.calls: list[tuple[str, str]] = []

    def _rec(self, *args):
        self.calls.append((str(args[0]), str(args[1])))

    showinfo = showwarning = showerror = _rec

    @staticmethod
    def askyesno(*args):
        return True


class FakeWs:
    def __init__(self):
        self.sent: list[dict] = []

    async def send(self, data: str):
        self.sent.append(json.loads(data))


def wait_send(ws: FakeWs, tries: int = 200):
    for _ in range(tries):
        if ws.sent:
            return
        time.sleep(0.01)


def kick_button(c):
    ## 建房主面板时这颗按钮在 left 面板里、换房主重建时又落在 btn_frame 里，
    ## 所以别猜它爹是谁，整棵树扫一遍。
    found = []

    def walk(w):
        for child in w.winfo_children():
            if isinstance(child, tk.Button) and "踢出选中玩家" in str(child.cget("text")):
                found.append(child)
            walk(child)

    walk(c.root)
    return found[0] if found else None


def room_state(pids, phase: str = "waiting") -> dict:
    return {
        "phase": phase, "turn_phase": "", "turn_number": 0, "current_player_id": "",
        "players": [{"player_id": pid, "name": name, "is_ready": True,
                     "hero": {"name": "刘备"}, "hp": 4, "max_hp": 4, "hand_count": 0,
                     "equipment": {}, "judge_area": [], "is_alive": True,
                     "is_dying": False, "role": "主公", "team": -1}
                    for pid, name in pids],
        "deck_count": 0, "discard_count": 0, "game_log": [],
        "brawl_mode": False, "team_mode": False, "team_open": False,
        "team_lords": {}, "pending_action": None, "stats": {},
        "ai_controlled": [], "spectators": 0, "roles_secret": False,
    }


def join(c, pid: str, is_host: bool, host_id: str):
    c._dispatch_message({
        "type": "room_joined", "player_id": pid, "room_id": "r1", "room_name": "踢人房",
        "host_id": host_id, "is_host": is_host, "announcement": "", "token": "t",
        "mode": "identity", "mode_text": "身份模式", "mode_seats": 4,
        "hero_choices": ["刘备", "关羽", "张飞"], "rerolls_left": 2,
    })
    c.root.update_idletasks()


def main():
    C.messagebox = AnswerBox()
    loop = asyncio.new_event_loop()
    threading.Thread(target=loop.run_forever, daemon=True).start()

    c = C.GameClient()
    c.root.withdraw()
    c.sound.enabled = False
    c.loop = loop
    ws = FakeWs()
    c.ws = ws

    # ---- 房主自己的房间
    join(c, "a1", True, "a1")
    lst = c._ui('lobby_player_list')
    btn = kick_button(c)
    check(lst is not None, "准备间画出了玩家列表")
    check(btn is not None, "房主屏幕上有一颗「踢出选中玩家」")

    # ---- 两真人 + 一人机：行号与座位号一一对上
    c._dispatch_message({"type": "game_state", "data": room_state(
        [("a1", "甲"), ("a2", "乙"), ("bot_0", "机器人1")])})
    c.root.update_idletasks()
    check(c._lobby_rows == ["a1", "a2", "bot_0"], "每一行对上了座位号：%s" % c._lobby_rows)
    rows = list(lst.get(0, tk.END))
    check(len(rows) == len(c._lobby_rows),
          "行数与座位号条数一样长：%d / %d" % (len(rows), len(c._lobby_rows)))
    check("机器人" in rows[2], "人机那一行标得出来：%s" % rows[2])

    # ---- 选一位真人：发的是 kick_player，target_id 就是那一行的座位
    ws.sent.clear()
    lst.selection_clear(0, tk.END)
    lst.selection_set(1)
    btn.invoke()
    wait_send(ws)
    check(ws.sent == [{"type": "kick_player", "target_id": "a2"}],
          "点踢出发的就是这个人的报文：%s" % ws.sent)

    # ---- 选人机：走 remove_bot
    ws.sent.clear()
    lst.selection_clear(0, tk.END)
    lst.selection_set(2)
    btn.invoke()
    wait_send(ws)
    check(ws.sent == [{"type": "remove_bot", "bot_id": "bot_0"}],
          "人机那一行请的是机器人：%s" % ws.sent)

    # ---- 选自己：挡下来并指路「离开房间」
    ws.sent.clear()
    C.messagebox.calls.clear()
    lst.selection_clear(0, tk.END)
    lst.selection_set(0)
    btn.invoke()
    wait_send(ws)
    check(ws.sent == [], "踢自己没发出任何报文：%s" % ws.sent)
    check(any("离开房间" in text for _t, text in C.messagebox.calls),
          "踢自己有一句指路：%s" % str(C.messagebox.calls[-1:]))

    # ---- 一个都没选中：也要有一句
    C.messagebox.calls.clear()
    lst.selection_clear(0, tk.END)
    btn.invoke()
    check(any("选中" in text for _t, text in C.messagebox.calls),
          "没选人时提示先选中：%s" % str(C.messagebox.calls[-1:]))

    # ---- 行号过期（列表还没重画，座位已经少了）：话要说在大厅公屏上
    ws.sent.clear()
    lst.insert(tk.END, "过期的一行")
    c._lobby_rows = ["a1", "a2"]
    lst.selection_clear(0, tk.END)
    lst.selection_set(2)
    btn.invoke()
    wait_send(ws)
    check(ws.sent == [], "对不上座位时不发报文：%s" % ws.sent)
    ## 大厅页没有桌面上的日志框，这句话只能落在公屏里；两处都没有就等于没说。
    check(c._ui('game_log') is None, "这一页确实没有桌面日志框（才要写公屏）")
    screen = c._ui('lobby_chat')
    text = screen.get("1.0", tk.END) if screen else ""
    check("没对上" in text, "过期行号的话写在大厅公屏：%r" % text[-40:])

    # ---- 房主交接：按钮挪到新房主屏幕上
    c2 = C.GameClient()
    c2.root.withdraw()
    c2.sound.enabled = False
    c2.loop = loop
    ws2 = FakeWs()
    c2.ws = ws2
    join(c2, "a2", False, "a1")
    check(kick_button(c2) is None, "非房主的屏幕上没有那颗按钮")
    c2._dispatch_message({"type": "player_left", "player_id": "a1", "name": "甲",
                          "host": "a2", "count": 1})
    c2.root.update_idletasks()
    check(c2.is_host is True, "交接广播把乙变成房主：%s" % c2.is_host)
    check(kick_button(c2) is not None, "新房主屏幕上长出了那颗按钮")

    loop.call_soon_threadsafe(loop.stop)
    print("\n==== %d failures ====" % len(FAILS))
    for f in FAILS:
        print("  -", f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    raise SystemExit(main())
