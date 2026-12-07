"""
山鸡杀 - Tk 客户端「出牌时限」自检（窗口 withdraw，不上屏也不抢鼠标）

界面上的这几条服务器测不到：
  1) 房间页那一行谁都有——非房主也要读得到自己会被几秒催，但没有那颗下拉；
  2) 房主点档位只是把请求发出去，本机不抢先落地：被服务器驳回（超范围、不是房主）时
     界面不该停在一个根本没生效的数上；
  3) prompt_timeout_changed 回来才换数，公屏要有一句是谁改的（不然旁人只看见数字自己跳）；
  4) 服务器给的数不在常用档里（启动参数把默认定成 20 秒）也要在那颗下拉里选得回去；
  5) 房主交接之后那颗下拉要跟着挪到新房主的屏幕上。

运行：python -X utf8 test_client_prompt.py
"""

import tkinter as tk

import client as C
from client import PROMPT_CHOICES

FAILS: list[str] = []


class DeadBox:
    """弹窗在测试里只会卡住批跑：全部记账。"""

    def __init__(self):
        self.calls: list[tuple[str, str]] = []

    def _rec(self, *args):
        self.calls.append((str(args[0]), str(args[1])))

    showinfo = showwarning = showerror = _rec

    @staticmethod
    def askyesno(*args):
        return True


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


def prompt_menu(c):
    ## 档位下拉是个 Menubutton（OptionMenu 的内部实现别猜），整棵树扫一遍。
    found = []

    def walk(w):
        for child in w.winfo_children():
            if isinstance(child, tk.Menubutton) and "秒" in str(child.cget("text")):
                found.append(child)
            walk(child)

    walk(c.root)
    return found[0] if found else None


def menu_labels(mb) -> list:
    menu = mb["menu"]
    ## Menu.index("end") 给的是最后一项的下标，不是条数——少加一就会漏掉最高那一档。
    return [menu.entrycget(i, "label") for i in range(menu.index("end") + 1)]


def note_text(c) -> str:
    lbl = c._ui('prompt_note_label')
    return str(lbl.cget("text")) if lbl is not None else ""


def room_created(c, pid: str, is_host: bool, seconds: int):
    c._dispatch_message({
        "type": "room_created" if is_host else "room_joined",
        "player_id": pid, "room_id": "r1", "room_name": "时限房",
        "host_id": "a1", "is_host": is_host, "announcement": "", "token": "t",
        "mode": "identity", "mode_text": "身份模式", "mode_seats": None,
        "prompt_seconds": seconds,
        "hero_choices": ["刘备", "关羽", "张飞"], "rerolls_left": 2,
    })
    c.root.update_idletasks()


def main():
    C.messagebox = DeadBox()
    c = C.GameClient()
    c.root.withdraw()
    c.sound.enabled = False
    sent: list[dict] = []
    c._send_action = lambda data: sent.append(data)

    ## 还没听过服务器说话：不能自己编一个数摆在房间页上。
    check("等待服务器" in c._prompt_note(), "没下发时不编数字：%s" % c._prompt_note())

    # ---- 房主的房间：服务器用启动参数起了 20 秒（不在常用档里）
    room_created(c, "a1", True, 20)
    check(c.prompt_seconds == 20, "进房回包里的时限落了地：%s" % c.prompt_seconds)
    check("20 秒" in note_text(c), "房间页写着当前时限：%s" % note_text(c))
    mb = prompt_menu(c)
    check(mb is not None, "房主屏幕上有一颗档位下拉")
    labels = menu_labels(mb)
    check("20 秒" in labels, "非常用档也补进了下拉：%s" % labels)
    check(len(labels) == len(PROMPT_CHOICES) + 1,
          "常用档 + 这一个特殊值：%s" % labels)
    check(c.prompt_var.get() == "20 秒", "下拉显示的就是服务器给的数：%s" % c.prompt_var.get())

    # ---- 点 45 秒：只把请求发出去，本机那份数要等服务器点头
    mb["menu"].invoke(mb["menu"].index("45 秒"))
    c.root.update_idletasks()
    check(sent == [{"type": "set_prompt_timeout", "seconds": 45}],
          "点档位发的就是这个报文：%s" % sent)
    check(c.prompt_seconds == 20, "广播没回来前本机还是 20：%s" % c.prompt_seconds)
    check(c.prompt_var.get() == "20 秒",
          "框里退回确认过的那个数，不停在没生效的档位：%s" % c.prompt_var.get())

    # ---- 服务器点头：换数、重画那一行、公屏说一句是谁改的
    box = c._ui('lobby_chat')
    box.delete("1.0", tk.END)
    c._dispatch_message({"type": "prompt_timeout_changed", "seconds": 45, "player_id": "a1"})
    c.root.update_idletasks()
    check(c.prompt_seconds == 45, "广播落地后换成 45：%s" % c.prompt_seconds)
    check("45 秒" in note_text(c), "那一行跟着改口：%s" % note_text(c))
    check(c.prompt_var.get() == "45 秒", "下拉跟着选到 45：%s" % c.prompt_var.get())
    chat = c._ui('lobby_chat').get("1.0", tk.END)
    check("45 秒" in chat, "公屏也说一句：%s" % chat.strip().splitlines()[-1:])

    # ---- 已经就是 45 了再点一次：不该发第二份包
    before = len(sent)
    prompt_menu(c)["menu"].invoke(prompt_menu(c)["menu"].index("45 秒"))
    check(len(sent) == before, "同值再点不再发包：%s" % sent[before:])

    # ---- 换成乙的屏幕：那一行还在，下拉没了
    room_created(c, "b1", False, 45)
    check(prompt_menu(c) is None, "非房主屏幕上没有档位下拉")
    check("45 秒" in note_text(c), "非房主照样读得到时长：%s" % note_text(c))

    # ---- 房主走了，服务器把椅子交给乙：按钮跟着挪过来，数还是那间的数
    c._dispatch_message({"type": "player_left", "player_id": "a1", "name": "甲",
                         "host": "b1", "count": 1})
    c.root.update_idletasks()
    check(c.is_host is True, "交接后这台屏幕认自己成房主")
    mb = prompt_menu(c)
    check(mb is not None, "新房主看得见档位下拉")
    check(mb is not None and c.prompt_var.get() == "45 秒",
          "下拉仍然停在服务器给的 45：%s" % (c.prompt_var.get() if mb else "没有下拉"))

    # ---- 改到常用档以外被服务器驳回：界面不跟着骗人（error 只报一句，数不动）
    before = len(sent)
    c._dispatch_message({"type": "error", "message": "出牌时限只能在 5~600 秒之间"})
    c.root.update_idletasks()
    check(c.prompt_seconds == 45 and "45 秒" in note_text(c),
          "被驳回的时限不会偷偷改进界面：%s" % note_text(c))
    check(len(sent) == before, "报错不会顺手发第二份包")

    c.root.destroy()
    print("\n==== %d failures ====" % len(FAILS))
    for f in FAILS:
        print("  -", f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    raise SystemExit(main())
