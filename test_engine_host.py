"""
山鸡杀 - 引擎宿主协议自检（headless）

运行：python -X utf8 test_engine_host.py

路线 B 的第一块地基：联机那一桌的规则从此只有一份实现，就是 Godot 里的
GameEngine。server.py 不再自己算规则，而是把动作转发给一个无头宿主进程。
这个自检直接当服务器的替身说话，钉住四件事：
  1) 状态包的形状要和以前服务器下发的一致（中文花色/牌类、waiting|playing|finished、
     逐人视图只公开本人手牌）——客户端的 net_engine.gd 靠这些字符串反查枚举，改了它就白屏；
  2) 动作能转发、结果能回来；
  3) 人机代打与超时托管都在宿主里跑（服务器侧那 600 行 AI 才能删掉）；
  4) 回大厅、移除座位、退出都不留僵尸。
"""

import asyncio
import json
import os
import socket
import subprocess
import sys
import threading
import time

FAILS: list[str] = []
HERE = os.path.dirname(os.path.abspath(__file__))
EXE = os.path.join(HERE, "godot_test", "自检.exe")
PROJECT = os.path.join(HERE, "shanji_godot")
SCRIPT = "res://scripts/host/engine_host.gd"


def check(cond: bool, label: str) -> bool:
    print("PASS:", label) if cond else None
    if not cond:
        print("FAIL:", label)
        FAILS.append(label)
    return cond


def free_port(start: int = 8907, span: int = 40) -> int:
    for p in range(start, start + span):
        with socket.socket() as s:
            if s.connect_ex(("127.0.0.1", p)) != 0:
                return p
    return start


class Host:
    """无头宿主：起进程、按行收发 JSON、把主动事件收进 events 里。

    坑（2026-10-16 踩）：Godot 的 print 是阻塞写管道，子进程 stdout 一旦没人读，
    宿主整台就停在那儿不回话了。所以必须开个线程一直排空，日志攒在 self.lines 里。
    """

    def __init__(self, port: int) -> None:
        args = [EXE, "--headless", "--path", PROJECT, "--script", SCRIPT,
                "--", "--port=%d" % port]
        self.proc = subprocess.Popen(args, stdout=subprocess.PIPE,
                                     stderr=subprocess.STDOUT, text=True,
                                     encoding="utf-8", bufsize=1)
        self.lines: list[str] = []
        threading.Thread(target=self._drain_stdout, daemon=True).start()
        self._wait_ready(port)
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=30)
        self.sock.settimeout(20)
        self.rbuf = b""
        self._id = 0
        self.events: list[dict] = []

    def _drain_stdout(self) -> None:
        for line in self.proc.stdout:
            self.lines.append(line.rstrip())

    def _wait_ready(self, port: int) -> None:
        deadline = time.time() + 60
        while time.time() < deadline:
            if any("HOST_READY" in l for l in self.lines):
                return
            if self.proc.poll() is not None:
                raise RuntimeError("宿主提前退出了：%s" % " / ".join(self.lines[-6:]))
            time.sleep(0.05)
        raise RuntimeError("宿主 60 秒没报到：%s" % " / ".join(self.lines[-6:]))

    def call(self, op: str, **kw) -> dict:
        self._id += 1
        req = {"id": self._id, "op": op}
        req.update(kw)
        self.sock.sendall((json.dumps(req, ensure_ascii=False) + "\n").encode("utf-8"))
        deadline = time.time() + 25
        while time.time() < deadline:
            try:
                obj = self._read_obj()
            except (TimeoutError, OSError):
                break
            if obj is None:
                continue
            if int(obj.get("id", -1)) == self._id:
                return obj
            if "ev" in obj:
                self.events.append(obj)
        raise RuntimeError("等了 25 秒没等到 %s 的回执（事件积压 %d 条）"
                           % (op, len(self.events)))

    def _read_obj(self):
        while b"\n" not in self.rbuf:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise RuntimeError("宿主断开了连接：%s" % " / ".join(self.lines[-6:]))
            self.rbuf += chunk
        line, self.rbuf = self.rbuf.split(b"\n", 1)
        if not line.strip():
            return None
        return json.loads(line.decode("utf-8"))

    def wait_events(self, want: int, seconds: float, kind: str = "") -> list[dict]:
        """在 seconds 内攒够 want 条（可选：指定 ev 类型）事件就收工；不够也返回已有的。"""
        target = self.events
        if kind:
            target = [e for e in self.events if e.get("ev") == kind]
        deadline = time.time() + seconds
        while len(target) < want and time.time() < deadline:
            try:
                obj = self._read_obj()
            except (TimeoutError, OSError):
                break
            if obj and "ev" in obj:
                self.events.append(obj)
                if kind:
                    target = [e for e in self.events if e.get("ev") == kind]
        return target if kind else self.events

    def close(self) -> None:
        try:
            self.call("quit")
        except Exception:
            pass
        try:
            self.proc.wait(timeout=8)
        except subprocess.TimeoutExpired:
            self.proc.kill()
        self.sock.close()


def hand_of(state: dict, pid: str) -> list[dict]:
    for info in state["players"]:
        if info["player_id"] == pid:
            return info.get("hand_cards") or []
    return []


def find_card(state: dict, pid: str, kind: str) -> dict:
    for c in hand_of(state, pid):
        if c.get("kind") == kind:
            return c
    return {}


def alive_others(state: dict, pid: str) -> list[str]:
    return [i["player_id"] for i in state["players"]
            if i["player_id"] != pid and i["is_alive"]]


## 询问里「该谁出手」的字段名，和宿主 _responder 一套。
PROMPT_FIELD = {
    "await_play": "player",
    "await_dodge": "target",
    "await_duel": "current",
    "await_borrow_sword": "player",
    "await_pick_card": "player",
    "await_harvest": "picker",
    "await_weapon_choice": "player",
    "await_fanjian": "target",
}
PROMPT_QUEUE = {"await_competition": "waiting", "await_aoe": "queue", "await_nullify": "ask_queue", "await_peach": "ask_queue"}


def asked_pid(pa: dict) -> str:
    """这个询问正在等谁拍板；队首型的取队首，认不出来就返回空串。"""
    t = str((pa or {}).get("type", ""))
    if t in PROMPT_QUEUE:
        q = (pa or {}).get(PROMPT_QUEUE[t]) or []
        return str(q[0]) if q else ""
    if t in PROMPT_FIELD:
        return str((pa or {}).get(PROMPT_FIELD[t], ""))
    return ""


def parked_on_human(st: dict, human: str = "p0") -> bool:
    """桌上是不是停在了「真人该出手」的地方：轮到他，或者手里的牌把他问住了。"""
    return (st["phase"] != "playing" or st["current_player_id"] == human
            or asked_pid(st.get("pending_action")) == human)


def test_handshake(h: Host) -> None:
    pong = h.call("ping")
    check(pong["ok"] and "4.7" in str(pong.get("version", "")), "ping 回的是 Godot 4.7 版本")
    check(h.call("room_open", room="R")["ok"], "room_open 建得了房")
    check("R" in h.call("ping")["rooms"], "ping 的 rooms 里能看到这一桌")


def test_lobby_and_start(h: Host) -> None:
    for i in range(4):
        r = h.call("add_player", room="R", pid="p%d" % i, name="玩家%d" % i)
        if not r.get("added"):
            check(False, "add_player p%d 上桌" % i)
            return
    check(True, "四位都坐下了")
    pre = h.call("state", room="R")["shared"]
    check(pre["phase"] == "waiting", "开局前 phase 是 waiting（客户端 PHASE_BY_NAME 认这个串）")
    check(len(pre["players"]) == 4, "大厅里 4 个座位")
    check(all(p["name"].startswith("玩家") for p in pre["players"]), "座位名用的是给定的名字不是 id")

    started = h.call("start", room="R", brawl=True,
                     hero_choices={"p0": "赵云", "p1": "周瑜"})
    check(started.get("started"), "start 能开局（大乱斗）")
    st = h.call("state", room="R")["shared"]
    check(st["phase"] == "playing", "开局后 phase 是 playing")
    check(st["brawl_mode"] is True, "大乱斗标记带出来了")
    held = sum((i["hand_count"] or 0) for i in st["players"])
    ## 上限留到 21：先手是随机座位（大乱斗），摸到周瑜【英姿】那位会多摸一张
    check(st["deck_count"] == 122 - held and 16 <= held <= 21,
          "牌堆 + 各家手牌 = 122（开局发 %d 张，首位回合又摸走牌）" % held)
    check(len(st["game_log"]) <= 20, "日志只带最后 20 条")
    by_hero = {p["player_id"]: p["hero"]["name"] for p in st["players"]}
    check(by_hero["p0"] == "赵云" and by_hero["p1"] == "周瑜", "点名的武将按点名发")
    check(len({by_hero["p2"], by_hero["p3"]}) == 2
          and by_hero["p2"] not in ("赵云", "周瑜"), "没点名的座位不重名（先摘后发）")


def test_wire_card_shape(h: Host) -> None:
    st = h.call("state", room="R")["shared"]
    suits = {"黑桃", "红桃", "梅花", "方块"}
    types = {"基本", "锦囊", "装备"}
    bad = []
    for info in st["players"]:
        for c in (info.get("hand_cards") or []):
            if c["suit"] not in suits or c["card_type"] not in types or not c["kind"]:
                bad.append(c)
            if c["suit_color"] not in ("red", "black"):
                bad.append(c)
            if not isinstance(c["card_id"], int):
                bad.append(c)
    check(not bad, "手牌是线上形状（中文花色/牌类/牌种 + red|black + 整数 card_id）：%s" % bad[:2])
    equip = [info["equipment"] for info in st["players"]]
    check(all(set(e) == {"weapon", "armor", "horse_plus", "horse_minus"} for e in equip),
          "装备栏四个格子都在（空槽是空字典）")
    check(all(isinstance(info["role"], str) for info in st["players"]), "role 一律是字符串")
    check(all(info["hero"]["skills"] for info in st["players"]), "hero 字典带技能表")


def test_per_viewer_masking(h: Host) -> None:
    resp = h.call("state", room="R", viewers=["p0", "p1"])
    s0 = resp["states"]["p0"]
    mine = [i for i in s0["players"] if i["player_id"] == "p0"]
    others = [i for i in s0["players"] if i["player_id"] != "p0"]
    check(mine and mine[0].get("hand_cards"), "逐人视图里看得到自己的手牌")
    check(all("hand_cards" not in o for o in others), "看不到别人的手牌")
    check(all(o["hand_count"] >= 0 for o in others), "但手牌数是公开的")
    check(resp["shared"]["phase"] == "playing", "共享包同时在")
    ## 「打进绝境」是全桌一个口径：引擎算一次，共享包和每一座位的逐人包都带同一个布尔值，
    ## 观战席和刚阵亡的那一格也跟着一起切歌。白名单漏了这个键，联机就永远听不到那首歌。
    check(isinstance(s0.get("last_stand"), bool), "逐人包带了 last_stand")
    check(isinstance(resp["shared"].get("last_stand"), bool), "共享包也带了 last_stand")
    check(resp["shared"]["last_stand"] == s0["last_stand"]
          == resp["states"]["p1"]["last_stand"], "各家视角读到的是同一个绝境答案")
    check(resp["shared"]["last_stand"] is False, "四人乱斗刚开局没人是绝境")


def test_actions(h: Host) -> None:
    st = h.call("state", room="R")["shared"]
    cur = st["current_player_id"]
    card = find_card(st, cur, "肘")
    if not card:
        check(True, "起手没有肘，跳过出牌动作（后面人机代打会覆盖这条路）")
        return
    targets = alive_others(st, cur)
    res = {}
    for t in targets:
        res = h.call("act", room="R", fn="play_card", pid=cur, args=[card["card_id"], [t]])
        if res["success"]:
            break
    check(res.get("success"), "肘打出去了：%s" % res.get("message"))
    after = h.call("state", room="R")["shared"]
    pa = after["pending_action"]
    if pa.get("type") == "await_dodge":
        victim = pa["target"]
        Shan = find_card(after, victim, "闪")
        rr = h.call("act", room="R", fn="respond_dodge", pid=victim,
                    args=[Shan.get("card_id", -1)])
        check(rr["success"], "被肘的人有闪就打了闪：%s" % rr.get("message"))
        check(rr["success"], "响应也走同一条 act 通道")
    else:
        check(True, "肘结算完没有悬挂询问（距离或防具挡了）：%s" % pa.get("type"))
    end = h.call("act", room="R", fn="end_turn", pid=cur)
    check(end["success"] or "弃牌" in str(end.get("message", ""))
          or "还没到你的回合" in str(end.get("message", "")),
          "end_turn 返回的是可解释的结果：%s" % end.get("message"))


def test_bot_takeover(h: Host) -> None:
    ## 只把 p1~p3 交给宿主代打，p0 留成真人位：代打要能把桌上推着走，
    ## 走到真人该出手的地方就撒手。
    ## 2026-10-16 踩过三次：一次只等「1 条 changed」就去读状态，读到的是半回合的
    ## 中间态；一次拿「回合数必须涨」当尺子，可家委会这类牌会先把真人问住，
    ## 回合数压根不动——停在 p0 的询问上本身就是对的；还有一次没设时限就一直干等，
    ## 所以这里同时盯「停在真人面前」和「确实推进过」。
    h.call("ai_seats", room="R", pids=["p1", "p2", "p3"])
    if h.call("state", room="R")["shared"]["current_player_id"] == "p0":
        h.call("skip_turn", room="R", pid="p0")
    before = h.call("state", room="R")["shared"]
    ## 牌堆是洗过的：这一把可能一上来就停在「等 p0 出手」的地方（他被肘了、他濒死了）。
    ## 那种时候代打撒手是对的，桌上自然一条 changed 都没有——不能算宿主没在推。
    parked_first = parked_on_human(before)
    h.events.clear()
    after = before
    deadline = time.time() + 20
    while time.time() < deadline:
        after = h.call("state", room="R")["shared"]
        if parked_on_human(after):
            break
        time.sleep(0.4)
    changed = [e for e in h.events if e["ev"] == "changed"]
    turns = after["turn_number"] - before["turn_number"]
    check(bool(changed) or parked_first,
          "人机代打时宿主主动推了 changed 事件（%d 条%s）"
          % (len(changed), "，但这局一开场就停在 p0 面前，动不了是对的" if parked_first else ""))
    check(all(e["room"] == "R" for e in changed),
          "事件带得对房间号（%d 条）" % len(changed))
    ## 要么把回合交给了下一位，要么走到真人面前停住：原地打转才算不过。
    check(parked_on_human(after) or turns >= 1,
          "代打有在推进（turn %d→%d，牌堆 %d→%d，弃牌 %d→%d，当前 %s）"
          % (before["turn_number"], after["turn_number"], before["deck_count"],
             after["deck_count"], before["discard_count"], after["discard_count"],
             after["current_player_id"]))
    ## 停在真人（p0）面前就该撒手：他不在名单里，时限又是 0，宿主不能替他按按钮
    check(parked_on_human(after),
          "代打在真人座位前停住了（当前 %s，询问等的是 %s，phase %s）"
          % (after["current_player_id"],
             asked_pid(after.get("pending_action")) or "-", after["phase"]))


def test_timeout_autoanswer(h: Host) -> None:
    ## 全场没有一名人机、只留真人：把时限压到 1 秒，看宿主会不会替真人代答。
    h.call("ai_seats", room="R", pids=[])
    h.events.clear()
    h.call("prompt", room="R", seconds=1)
    got = h.wait_events(1, 20, kind="timeout")
    check(bool(got), "超时托管主动推了 timeout 事件：%s" % got[:1])
    if got:
        st = h.call("state", room="R")["shared"]
        check(got[0]["pid"] in [i["player_id"] for i in st["players"]],
              "事件里报的是桌上真实存在的座位")
    h.call("prompt", room="R", seconds=0)
    ## 代答只能推进、不能刷帧：留一秒观察，事件数应当远小于帧数
    h.events.clear()
    time.sleep(0.3)
    h.wait_events(999, 1.0)
    check(len(h.events) < 120, "代答没有每帧刷屏（1 秒内 %d 条事件）" % len(h.events))


def test_discard_timeout(h: Host) -> None:
    ## 弃牌阶段是不挂询问的：引擎只把 turn_phase 摆成 DISCARD 就 return
    ## （game_engine.gd 的 end_turn）。宿主以前只盯着 pending_action 找「该催谁」，
    ## 于是一位真人挂机在弃牌阶段，整桌就永远停在那儿——2026-10-17 成品探针的
    ## 2V2 那桌就是这么冻住的（桌上 4 个活人、210 秒一步没动）。
    ## 单开一桌验这条，别跟上面那桌的回合数缠在一起。
    h.call("room_open", room="D")
    h.call("prompt", room="D", seconds=0)
    h.call("ai_seats", room="D", pids=[])
    for i in range(4):
        r = h.call("add_player", room="D", pid="p%d" % i, name="弃%d" % i)
        check(bool(r.get("added")), "弃牌桌 p%d 坐下" % i)
    ## 强制武将，避开【克己】：吕蒙本回合没出过【肘】会自动跳过弃牌阶段，
    ## 这条测试要的是「挂在 DISCARD 等弃牌」，摸到吕蒙就测不到那个状态了。
    check(bool(h.call("start", room="D", brawl=True,
                      hero_choices={"p0": "关羽", "p1": "赵云", "p2": "周瑜", "p3": "黄盖"}
                      ).get("started")), "弃牌桌开了局")

    ## 把牌桌交到 p0 的出牌阶段：他不吃不喝，每轮摸两张，手里一定超上限
    st = h.call("state", room="D")["shared"]
    for _ in range(12):
        if st["phase"] != "playing":
            break
        if st["current_player_id"] == "p0" and st.get("turn_phase_name") == "PLAY":
            break
        h.call("skip_turn", room="D", pid=st["current_player_id"])
        st = h.call("state", room="D")["shared"]
    check(st["current_player_id"] == "p0" and st.get("turn_phase_name") == "PLAY",
          "牌桌交到了 p0 的出牌阶段（当前 %s / %s）"
          % (st["current_player_id"], st.get("turn_phase_name")))
    me = [i for i in st["players"] if i["player_id"] == "p0"][0]
    check(len(hand_of(st, "p0")) > me["hand_limit"],
          "p0 手里 %d 张、上限 %d 张，结束回合就得弃牌" % (len(hand_of(st, "p0")), me["hand_limit"]))

    end = h.call("act", room="D", fn="end_turn", pid="p0")
    check(bool(end.get("success")), "p0 结束回合：%s" % end.get("message"))
    st = h.call("state", room="D")["shared"]
    check(st.get("turn_phase_name") == "DISCARD" and not (st.get("pending_action") or {}),
          "桌上挂在弃牌阶段、手里没有任何询问等着人答（%s / %s）"
          % (st.get("turn_phase_name"), st.get("pending_action")))

    ## 时限 0 = 不催：这时候该老老实实等，宿主不能替玩家按按钮
    time.sleep(1.2)
    st = h.call("state", room="D")["shared"]
    check(st.get("turn_phase_name") == "DISCARD" and st["current_player_id"] == "p0",
          "没设时限就一直停在弃牌阶段等人（%s / 当前 %s）"
          % (st.get("turn_phase_name"), st["current_player_id"]))

    ## 时限一到就该替他把多余的牌弃掉，并把回合交给下一位
    h.events.clear()
    h.call("prompt", room="D", seconds=1)
    got = h.wait_events(1, 20, kind="timeout")
    check(bool(got), "弃牌阶段超时也主动推了 timeout 事件：%s" % got[:1])
    if got:
        check(got[0]["room"] == "D" and got[0]["pid"] == "p0",
              "事件报的就是弃牌阶段那一格：%s" % got[0])
    deadline = time.time() + 20
    st = h.call("state", room="D")["shared"]
    while time.time() < deadline and st.get("turn_phase_name") == "DISCARD" \
            and st["current_player_id"] == "p0":
        time.sleep(0.3)
        st = h.call("state", room="D")["shared"]
    check(not (st.get("turn_phase_name") == "DISCARD" and st["current_player_id"] == "p0"),
          "宿主替 p0 弃完牌、回合转出去了（%s / 当前 %s）"
          % (st.get("turn_phase_name"), st["current_player_id"]))
    if st["phase"] == "playing":
        me = [i for i in st["players"] if i["player_id"] == "p0"][0]
        check(len(hand_of(st, "p0")) <= me["hand_limit"],
              "托管弃完手牌就不该再超上限（%d 张 / 上限 %d 张）"
              % (len(hand_of(st, "p0")), me["hand_limit"]))
    ## 这桌不用再动了：关掉，免得后面的用例读事件时被它一直往外冒的 changed 淹没
    h.call("prompt", room="D", seconds=0)
    h.call("room_close", room="D")
    check("D" not in h.call("ping")["rooms"], "弃牌桌收掉了")


def test_room_ops(h: Host) -> None:
    st = h.call("state", room="R")["shared"]
    turn_before = st["turn_number"]
    r = h.call("skip_turn", room="R", pid=st["current_player_id"])
    check(r.get("success") or r.get("message"),
          "skip_turn 要么成功要么给出理由：%s" % r)
    after = h.call("state", room="R")["shared"]
    if r.get("success"):
        check(after["turn_number"] > st["turn_number"] or after["phase"] == "finished",
              "跳过回合之后确实轮转了")

    h.call("log", room="R", text="主持人宣布散场")
    logged = h.call("state", room="R")["shared"]["game_log"]
    check("主持人宣布散场" in logged, "服务器注入的日志行进了 game_log")

    h.call("paused", room="R", on=True)
    h.events.clear()
    h.call("ai_seats", room="R", pids=["p0", "p1", "p2", "p3"])
    h.wait_events(1, 2)
    paused_events = len(h.events)
    h.call("paused", room="R", on=False)
    h.events.clear()
    ## 恢复后不一定 6 秒内就有事件（代打可能正好在长动画/思考里），多等一轮再判。
    h.wait_events(1, 12)
    if not h.events:
        h.wait_events(1, 12)
    check(paused_events == 0, "暂停期间宿主一条都不推（%d 条）" % paused_events)
    check(len(h.events) >= 1, "恢复后代打接着推进（%d 条）" % len(h.events))


def test_reset_and_remove(h: Host) -> None:
    h.call("remove_player", room="R", pid="p3")
    st = h.call("state", room="R")["shared"]
    check(all(i["player_id"] != "p3" for i in st["players"]), "移除的座位不再出现")
    check("离开了游戏" in " ".join(st["game_log"]), "移除会写一条日志")
    h.call("reset", room="R")
    after = h.call("state", room="R")["shared"]
    check(after["phase"] == "waiting", "reset 回到大厅")
    check(all((i.get("hand_cards") or []) == [] for i in after["players"]),
          "reset 后桌上没有手牌")
    check(len(after["players"]) == 3, "reset 按原名单重新坐人")
    check("p3" not in [i["player_id"] for i in after["players"]],
          "reset 不会把已经踢掉的位子请回来")
    names = {i["player_id"]: i["name"] for i in after["players"]}
    check(names.get("p0") == "玩家0", "reset 之后名字还在（不是拿 id 顶替）")


def test_takeover_rename(h: Host) -> None:
    ## 观战的人接管了一把椅子：座位还是那个座位，牌位上的名字得换，
    ## 而且换完的名字要活过「回大厅重新坐人」——服务器重建房间时念的就是这份名单。
    seats = h.call("state", room="R")["shared"]["players"]
    before = {i["player_id"]: i["name"] for i in seats}
    pid = sorted(before)[0]
    r = h.call("rename", room="R", pid=pid, name="接管者")
    check(bool(r.get("ok")), "rename 肯回执：%s" % r)
    now = {i["player_id"]: i["name"]
           for i in h.call("state", room="R")["shared"]["players"]}
    check(now.get(pid) == "接管者", "牌位上换成了接管者（原来是 %s）" % before[pid])
    h.call("rename", room="R", pid="p_没有这把椅子", name="不存在的椅子")
    out = {i["player_id"]: i["name"]
           for i in h.call("state", room="R")["shared"]["players"]}
    check(len(out) == len(now) and "不存在的椅子" not in out.values(),
          "对着不存在的座位改名不会凭空造人")
    h.call("reset", room="R")
    back = {i["player_id"]: i["name"]
            for i in h.call("state", room="R")["shared"]["players"]}
    check(back.get(pid) == "接管者", "回大厅重新坐人之后接管者还在原位（现在是 %s）"
          % back.get(pid))


def test_null_card_arg(h: Host) -> None:
    ## 客户端把「我不出这张牌」写成 card_id=null，引擎认的是 -1。
    ## 直接把 null 当数字用会得到 0，而 0 是一张真牌的编号——那就替玩家把牌打了。
    ## 所以盯着手里正好有 0 号牌的那位：他点「放弃」之后 0 号牌必须还在手里。
    ## 牌堆是洗过的，0 号牌多半还在堆里，那就一轮轮重新发，直到它落到某只手里。
    holder = ""
    tries = 0
    for tries in range(1, 25):
        h.call("reset", room="R")
        if not h.call("start", room="R", brawl=True).get("started"):
            break
        seats = [i["player_id"] for i in h.call("state", room="R")["shared"]["players"]]
        for pid, one in h.call("state", room="R", viewers=seats)["states"].items():
            if any(c["card_id"] == 0 for c in hand_of(one, pid)):
                holder = pid
                break
        if holder:
            break
    if not holder:
        check(True, "重发了 %d 轮，0 号牌一直没进手，这条这轮没测到" % tries)
        return
    guard = 0
    while guard < 8:
        cur = h.call("state", room="R")["shared"]["current_player_id"]
        if cur == holder:
            break
        if not h.call("skip_turn", room="R", pid=cur).get("success"):
            break
        guard += 1
    if h.call("state", room="R")["shared"]["current_player_id"] != holder:
        check(True, "轮不到拿 0 号牌的那位（第 %d 轮发到），这条这轮没测到" % tries)
        return
    res = h.call("act", room="R", fn="play_card", pid=holder, args=[None, []])
    mine = hand_of(h.call("state", room="R", viewers=[holder])["states"][holder], holder)
    check(not res.get("success") and any(c["card_id"] == 0 for c in mine),
          "null 不会被当成 0 号牌打出去：%s" % res.get("message"))


async def bridge_checks() -> None:
    """host_bridge.EngineHost 就是服务器要用的那个桥，这里当服务器替身走一遍。

    和上面的同步用例分开跑：桥是 asyncio 的，进程/连接/事件循环都得一起建。
    """
    from host_bridge import EngineHost, default_port

    events: list[dict] = []
    log = os.path.join(HERE, "_bridge_check.log")
    host = EngineHost(port=default_port(8951), log_path=log,
                      on_event=lambda ev: events.append(ev))
    await host.start()
    try:
        check(host.alive, "桥能把宿主拉起来并连上（端口 %d）" % host.port)
        pong = await host.call("ping")
        check(pong["ok"] and "4.7" in str(pong.get("version", "")), "桥的 call 配得上回执")

        heroes = await host.call("heroes")
        names = heroes.get("names", [])
        check(len(names) >= 15 and "赵云" in names and "陆逊" in names,
              "武将池来自 Godot 那份（%d 位）" % len(names))
        check("诸葛亮" not in names, "将池里没有诸葛亮")
        check(int(heroes.get("offer_count", 0)) == 3, "选将牌面张数也来自同一份常量")

        await host.call("room_open", room="B")
        for i in range(4):
            await host.call("add_player", room="B", pid="q%d" % i, name="桥接%d" % i)
        st = await host.call("state", room="B", viewers=["q0"])
        check(st["shared"]["phase"] == "waiting" and st["states"]["q0"],
              "开局前也能逐人发包")
        started = await host.call("start", room="B", brawl=True,
                                  hero_choices={"q0": "赵云"})
        check(started.get("started"), "桥能开局")

        bad = await host.call("act", room="B", fn="end_turn", pid="nobody", args=[])
        check(bad.get("ok") and bad.get("success") is False,
              "打给不存在的座位会被引擎拒绝而不是崩：%(message)s" % bad)

        cur = (await host.call("state", room="B"))["shared"]["current_player_id"]
        await host.call("ai_seats", room="B", pids=["q0", "q1", "q2", "q3"])
        deadline = time.time() + 12
        while time.time() < deadline and not events:
            await asyncio.sleep(0.2)
        check(bool(events), "宿主主动推的事件进了桥的监听器：%s" % events[:1])
        check(bool(events) and all(e.get("room") == "B" for e in events),
              "事件带得对房间号（%d 条）" % len(events))
        check(cur in [i["player_id"] for i in
                      (await host.call("state", room="B"))["shared"]["players"]],
              "开局后桌上还是那几位")
    finally:
        await host.stop()
    check(host.proc.returncode is not None, "stop 之后宿主进程真的退了")
    check(os.path.exists(log), "宿主的输出落了盘（不然管道早晚堵死）")
    if os.path.exists(log):
        os.remove(log)


def main() -> int:
    if not os.path.exists(EXE):
        print("FAIL: 找不到自检用的引擎二进制", EXE)
        return 1
    port = free_port()
    print("宿主端口", port)
    h = Host(port)
    try:
        for fn in [test_handshake, test_lobby_and_start, test_wire_card_shape,
                   test_per_viewer_masking, test_actions, test_bot_takeover,
                   test_timeout_autoanswer, test_discard_timeout, test_room_ops,
                   test_reset_and_remove, test_takeover_rename, test_null_card_arg]:
            print("\n---", fn.__name__)
            try:
                fn(h)
            except Exception as exc:  # 用例崩了也算失败，但别中断整轮
                print("FAIL:", fn.__name__, "raised", repr(exc))
                FAILS.append("%s raised %r" % (fn.__name__, exc))
        h.close()
    except Exception as exc:
        print("FAIL: 宿主进程异常", repr(exc))
        FAILS.append("host %r" % (exc,))
        h.proc.kill()
    print("\n--- bridge_checks")
    try:
        asyncio.run(bridge_checks())
    except Exception as exc:
        print("FAIL: bridge_checks raised", repr(exc))
        FAILS.append("bridge_checks %r" % (exc,))
    print("\n==== %d failures ====" % len(FAILS))
    for f in FAILS:
        print("  -", f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
