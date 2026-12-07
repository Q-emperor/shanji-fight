"""
山鸡杀 - 联机求桃的路由自检（真 websocket + 假宿主）

求桃这件事如今分两半：谁濒死、按什么顺序问哪几家、打出桃救不救得回来，
全在引擎宿主的规则里（Godot 侧 test_engine.gd / test_net_engine.gd 盯着）。
这里只证明服务器这半边走得通：
 - 宿主的 await_peach 包原样送到被问的那一位手上，本人看得见自己的桃，
   共享包却一张手牌都不带（别人的牌不能跟着广播全房）；
 - 倒计时挂在被问的第一位身上，问完一圈没人救就改挂濒死者，
   被问的是人机椅子时一个都不催；
 - 客户端回一句 respond_peach，会变成发给宿主的一次 act，参数按原顺序落位。
桌子摆成什么样子由 host_stub 说了算，不用真起引擎进程。

一次广播连着推好几条包，同类型的旧包还可能压在连接里，所以认包一律只看
「某个动作之后到达的那几条」（until_after），别拿最后收到的一条当最新。

运行：python -X utf8 test_online_peach.py
"""

import asyncio
import json
import random
import uuid

import websockets

import server as server_mod
from host_stub import FakeHost, table
from server import GameServer

FAILS: list[str] = []

# 宿主的牌库里第 9001 号就是这张桃，这里只当「手里有一张能救人的牌」用
PEACH = {"card_id": 9001, "name": "大台北", "kind": "大台北", "suit": "红桃", "number": 3}


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


async def send(ws, payload: dict) -> None:
    await ws.send(json.dumps(payload))


async def collect(ws, sink: list) -> None:
    """一条线把这条连接收到的包全存进 sink，用例只管往里翻。"""
    try:
        async for raw in ws:
            sink.append(json.loads(raw))
    except BaseException:  # noqa: BLE001  # 连接收尾时这里自然结束
        pass


async def until_after(seen: list, n0: int, pred, what: str, tries: int = 1000):
    """只认 n0 之后到达的包：同类型的旧包可能已经躺在列表里了。"""
    for _ in range(tries):
        for msg in seen[n0:]:
            if pred(msg):
                return msg
        await asyncio.sleep(0.02)
    got = [m.get("type") for m in seen[n0:][:10]]
    raise AssertionError(f"没等到 {what}（其后 {len(seen) - n0} 条：{got}）")


async def until_true(pred, what: str, tries: int = 1000):
    for _ in range(tries):
        if pred():
            return
        await asyncio.sleep(0.02)
    raise AssertionError(f"等 {what} 超时")


def data_of(msg: dict) -> dict:
    return msg.get("data") or {}


def seat_of(state: dict, pid: str) -> dict:
    for p in state.get("players", []):
        if p.get("player_id") == pid:
            return p
    return {}


def pending_of(msg: dict) -> dict:
    """这条下发里挂在桌上的询问（逐人包和共享包都带）。"""
    return data_of(msg).get("pending_action") or {}


def ask_in(state: dict) -> dict:
    return state.get("pending_action") or {}


def arrange(srv, room, queue: list, *, phase: str = "playing",
            victim: str = "", **kw) -> dict:
    """按现在的座位名单重摆这张桌：谁濒死、按顺序问哪几家由用例给。

    只有开局之后才需要摆求桃的场面；还在等人进房时桌上不该有任何待办。
    """
    seats = list(room.clients.keys())
    victim = victim or seats[0]
    scene = ({} if phase != "playing" else
             {"pending": {"type": "await_peach", "dying": victim,
                          "ask_queue": list(queue)},
              "hp": {victim: 0}, "dying": {victim: True}})
    pkg = table(seats, phase=phase, **scene, **kw)
    srv.engine_host.tables[room.room_id] = pkg
    return pkg


async def main():
    ## 武将名单平时由宿主报回来（start_host 里填进 server.HEROES），这里自己塞几个。
    if not server_mod.HEROES:
        server_mod.HEROES[:] = ["张飞", "关羽", "刘备", "吕布", "貂蝉", "周瑜"]
    port = random.randint(20000, 60000)
    srv = GameServer(port=port, human_timeout=15)
    srv.engine_host = FakeHost()
    ws_server = await websockets.serve(srv.handle_client, "127.0.0.1", port)
    uri = f"ws://127.0.0.1:{port}"
    seen: list = []

    try:
        async with websockets.connect(uri) as ws:
            reader = asyncio.ensure_future(collect(ws, seen))

            # ---- 开局：房主 + 3 个人机（四人身份局）
            n0 = len(seen)
            await send(ws, {"type": "create_room", "name": f"求桃房{uuid.uuid4().hex[:4]}",
                            "player_name": "测试员"})
            created = await until_after(
                    seen, n0, lambda m: m["type"] == "room_created", "room_created")
            pid = created["player_id"]
            room = srv.rooms[created["room_id"]]
            arrange(srv, room, [], phase="waiting", victim=pid)

            for _ in range(3):
                await send(ws, {"type": "add_bot"})
            await until_true(lambda: len(room.clients) == 4, "三个人机进桌")
            seats = list(room.clients.keys())
            check(len(seats) == 4, "四方席位就绪：%s" % seats)
            mate = next(x for x in seats if x != pid)

            ## 人机也是从各自三张牌面里挑过一位的，撞名的那位会被服务器挡下：
            ## 这里挑自己三张里还没被人占走的一位（两张人机的手牌盖不住三张牌面，必定挑得出）。
            taken = set(room.player_heroes.values())
            mine_hero = next(h for h in created["hero_choices"] if h not in taken)
            n0 = len(seen)
            await send(ws, {"type": "select_hero", "hero_name": mine_hero})
            await send(ws, {"type": "set_ready"})
            picked = await until_after(seen, n0, lambda m: m["type"] == "hero_selected",
                                       "选将回执")
            check(picked.get("hero_name") == mine_hero
                  and room.player_heroes.get(pid) == mine_hero,
                  "房主挑的那位记在名册上：%s" % room.player_heroes)
            await until_true(lambda: pid in room.ready_players, "房主报了准备")

            n0 = len(seen)
            await send(ws, {"type": "start_game"})
            await until_after(seen, n0, lambda m: m["type"] == "game_started", "开局")
            check(room.phase == "playing", "开局之后这张桌在打：%s" % room.phase)

            # ---- 摆成「真人濒死、第一轮就问他」的场面
            arrange(srv, room, [pid, mate],
                    hand={pid: [PEACH], mate: [dict(PEACH, card_id=9002)]})
            n0 = len(seen)
            await room.broadcast_game_state(srv)

            st = data_of(await until_after(
                    seen, n0, lambda m: m["type"] == "your_state"
                    and pending_of(m).get("type") == "await_peach",
                    "带求桃询问的逐人包"))
            ask = ask_in(st)
            check(ask.get("dying") == pid, "payload 指名真人是濒死者：%s" % ask)
            check(ask.get("ask_queue") == [pid, mate], "濒死者排在队首：%s" % ask)
            check(seat_of(st, pid).get("is_dying") is True, "your_state 里带着濒死标记")
            check(seat_of(st, pid).get("is_alive") is True, "还没判死，人仍坐在桌上")
            check(seat_of(st, pid).get("hp") == 0, "血掉到 0：%s" % seat_of(st, pid).get("hp"))
            mine = [c for c in seat_of(st, pid).get("hand_cards", [])
                    if c.get("kind") == "大台北"]
            check(len(mine) == 1 and mine[0]["card_id"] == PEACH["card_id"],
                  "客户端看得到自己手里的大台北：%s" % mine)
            ## 逐人包只写本人那一叠：别人手里有牌也只报张数，牌面不给看。
            check("hand_cards" not in seat_of(st, mate)
                  and seat_of(st, mate).get("hand_count") == 1,
                  "别人那张桃在这份包里只剩张数：%s" % sorted(seat_of(st, mate).keys()))

            ## 同一次广播里的共享包：手牌一张都不带，张数照旧公开。
            shared = data_of(await until_after(
                    seen, n0, lambda m: m["type"] == "game_state", "共享包"))
            check(not any(p.get("hand_cards") for p in shared.get("players", [])),
                  "共享包里一张手牌都没有（别人的牌不能跟着广播全房）：%s"
                  % sorted(shared["players"][0].keys()))
            counts = [p.get("hand_count") for p in shared.get("players", [])]
            check(counts == [1, 1, 0, 0],
                  "各家几张牌照旧公开，桌面才画得出牌背：%s（座位 %s）" % (counts, seats))

            # ---- 倒计时该挂在被问的第一位身上
            check(room.pending_timeout.get("player_id") == pid,
                  "求桃时催的是队首那一位：%s" % room.pending_timeout)
            check(room.pending_timeout.get("seconds") == 15,
                  "在线真人按房间设的秒数催：%s" % room.pending_timeout)

            # ---- 出牌救援：这条消息要变成发给宿主的一次 act
            srv.engine_host.calls.clear()
            n0 = len(seen)
            await send(ws, {"type": "respond_peach", "play": True,
                            "card_id": PEACH["card_id"]})
            await until_after(seen, n0, lambda m: m["type"] == "action_result", "救援回执")
            acts = srv.engine_host.sent("act")
            check(len(acts) == 1, "一次 respond_peach 就是一次 act：%s" % acts)
            sent = acts[0]
            check(sent.get("fn") == "respond_peach" and sent.get("pid") == pid,
                  "点名让这位座位回应：%s" % sent)
            check(sent.get("args") == [True, PEACH["card_id"]],
                  "参数按原顺序落位：%s" % sent.get("args"))

            # ---- 拒绝救援：play 缺省算 false，card_id 不给也不能编成 0 号牌
            srv.engine_host.calls.clear()
            n0 = len(seen)
            await send(ws, {"type": "respond_peach", "play": False})
            await until_after(seen, n0, lambda m: m["type"] == "action_result", "拒绝回执")
            sent = srv.engine_host.sent("act")[-1]
            check(sent.get("args") == [False, None],
                  "没带牌就是没牌，别替玩家打出一张没选过的：%s" % sent.get("args"))

            # ---- 问的不是他：服务器不挡在中间，挡不挡由宿主裁决
            arrange(srv, room, [mate], hand={pid: [PEACH]})
            n0 = len(seen)
            await room.broadcast_game_state(srv)
            await until_after(seen, n0, lambda m: m["type"] == "your_state"
                              and pending_of(m).get("ask_queue") == [mate],
                              "问到下一位的包")
            ## 队首是人机椅子：宿主自己会替它按，倒计时挂在真人身上只会骗人。
            check(room.pending_timeout == {},
                  "被问的是人机时不催任何人：%s" % room.pending_timeout)

            srv.engine_host.calls.clear()
            n0 = len(seen)
            await send(ws, {"type": "respond_peach", "play": True,
                            "card_id": PEACH["card_id"]})
            await until_after(seen, n0, lambda m: m["type"] == "action_result", "越权回执")
            sent = srv.engine_host.sent("act")[-1]
            check(sent.get("pid") == pid and sent.get("fn") == "respond_peach",
                  "原样转给宿主裁决（问的不是他也一样）：%s" % sent)

            # ---- 问完一圈没人救：引擎里濒死者自己还能打桃，倒计时挂回他身上
            arrange(srv, room, [], hand={pid: [PEACH]})
            await room.sync_from_host(srv)
            check(room.pending_timeout.get("player_id") == pid,
                  "队空了最后一轮算濒死者自己：%s" % room.pending_timeout)

            ## 广播这一份包不能抛：payload 里带着空队列，序列化要过得去。
            err = None
            n0 = len(seen)
            try:
                await room.broadcast_game_state(srv)
            except Exception as exc:  # noqa: BLE001
                err = exc
            check(err is None, "广播求桃状态不会抛异常：%r" % (err,))
            st = data_of(await until_after(seen, n0, lambda m: m["type"] == "your_state",
                                            "兜底之后的逐人包"))
            check(ask_in(st).get("ask_queue") == [],
                  "包还是那份问完一圈的求桃询问：%s" % st.get("pending_action"))

            reader.cancel()
            await ws.close()
    finally:
        ws_server.close()
        await ws_server.wait_closed()
        await asyncio.sleep(0.2)

    print("\n==== %d failures ====" % len(FAILS))
    for f in FAILS:
        print("  -", f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
