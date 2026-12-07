"""
山鸡杀 - 房间内「出牌时限」测试（真服务器 + 真 websocket，headless）

房主改时限要钉住的几件事：
  1) 只有房主改得动，而且改坏了要说得清：非房主、没带值、非整数、超出 5~600
     都得回一句，房间里的数还是原来那个；
  2) 时限是一间房一份，不是服务器全局：A 房改成 20 秒，B 房照旧按启动参数；
  3) 改完要让全房知道（prompt_timeout_changed）、桌面日志记一笔是谁改的、
     房间列表和后进房的人拿到的也是新数；
  4) 正在倒的那一轮立刻按新数重排——到点动手的是宿主，服务器改完时限要把新数
     重新推给它（push_actions），并把「该催谁、催几秒」重新广播一遍。
  5) 顺手钉一下开桌的人数闸门：这间房只有两把椅子，身份局要被驳回（四张身份
     各要一个座位），房主自己换成大乱斗才开得了局。

运行：python -X utf8 test_prompt_timeout.py
"""

import asyncio
import json
import os
import random
import uuid

import websockets

from host_bridge import default_port
from server import GameServer, PROMPT_SECONDS_MIN, PROMPT_SECONDS_MAX

FAILS: list[str] = []
SEED = 20261015
HERE = os.path.dirname(os.path.abspath(__file__))


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


async def send(ws, payload: dict):
    await ws.send(json.dumps(payload))


async def collect(ws, out: list):
    ## 一条连接配一个收集器：全房广播很密，主流程再 recv 就和它抢消息了。
    async for raw in ws:
        out.append(json.loads(raw))


async def until_seen(out: list, pred, what: str, tries: int = 3000):
    for _ in range(tries):
        for msg in out:
            if pred(msg):
                return msg
        await asyncio.sleep(0.02)
    raise AssertionError(f"等 {what} 没等到")


async def until_after(out: list, n0: int, pred, what: str, tries: int = 3000):
    for _ in range(tries):
        for msg in out[n0:]:
            if pred(msg):
                return msg
        await asyncio.sleep(0.02)
    raise AssertionError(f"等 {what} 超时")


async def until_true(pred, what: str, tries: int = 3000):
    for _ in range(tries):
        if pred():
            return
        await asyncio.sleep(0.02)
    raise AssertionError(f"等 {what} 超时")


def mark(seen: dict) -> dict:
    return {k: len(v) for k, v in seen.items()}


## 托管提示只发给此刻被催的那一位，所以两条流水里挑一条算。
async def wait_prompt(seen: dict, since: dict, seconds, what: str, tries: int = 3000):
    for _ in range(tries):
        for key, out in seen.items():
            for msg in out[since.get(key, 0):]:
                if msg["type"] == "prompt_timeout" and msg.get("seconds") == seconds:
                    return key, msg
        await asyncio.sleep(0.02)
    raise AssertionError(f"等 {what} 超时")


async def main():
    random.seed(SEED)
    port = int(uuid.uuid4().hex[:4], 16) % 20000 + 30000
    log = os.path.join(HERE, "_prompt_timeout_host.log")
    ## 启动参数给 60：后面房间改成 20 / 45，两个数都和它不一样，才分得清是谁在起作用。
    srv = GameServer(port=port, human_timeout=60,
                     host_port=default_port(8975), host_log=log)
    await srv.start_host()
    ws_server = await websockets.serve(srv.handle_client, "127.0.0.1", port)
    uri = f"ws://127.0.0.1:{port}"
    room_a = f"时限房{uuid.uuid4().hex[:4]}"
    room_b = f"另一房{uuid.uuid4().hex[:4]}"
    seen: dict[str, list] = {}
    tasks: list = []
    socks: list = []

    async def open_sock(key: str):
        ws = await websockets.connect(uri)
        seen[key] = []
        socks.append(ws)
        tasks.append(asyncio.ensure_future(collect(ws, seen[key])))
        return ws

    try:
        host = await open_sock("host")
        guest = await open_sock("guest")
        solo = await open_sock("solo")

        await send(host, {"type": "create_room", "name": room_a, "player_name": "房主"})
        created = await until_seen(seen["host"], lambda m: m["type"] == "room_created",
                                   "建房回包")
        hid = created["player_id"]
        room = srv.rooms[created["room_id"]]
        check(created.get("prompt_seconds") == 60,
              "建房时先按服务器启动参数落一个默认值：%s" % created.get("prompt_seconds"))
        check(room.prompt_seconds == 60, "房间自己记着这一份时限")

        await send(guest, {"type": "join_room", "room_name": room_a, "player_name": "乙"})
        joined = await until_seen(seen["guest"], lambda m: m["type"] == "room_joined",
                                  "乙进房")
        gid = joined["player_id"]
        check(joined.get("prompt_seconds") == 60, "后进房的人看得见当前时限")

        # ---- 1) 只有房主改得动，改坏了要回一句
        n0 = len(seen["guest"])
        await send(guest, {"type": "set_prompt_timeout", "seconds": 5})
        refused = await until_after(seen["guest"], n0, lambda m: m["type"] == "error",
                                    "非房主改时限被挡")
        check("房主" in str(refused.get("message", "")),
              "非房主改时限会说清楚：%s" % refused.get("message"))
        check(room.prompt_seconds == 60, "被挡下之后房间里的数没动")

        bad_values = [(None, "整数"), ("abc", "整数"), ("", "整数"),
                      (PROMPT_SECONDS_MIN - 1, "%d~%d" % (PROMPT_SECONDS_MIN, PROMPT_SECONDS_MAX)),
                      (PROMPT_SECONDS_MAX + 1, "%d~%d" % (PROMPT_SECONDS_MIN, PROMPT_SECONDS_MAX))]
        for bad, want_sub in bad_values:
            n0 = len(seen["host"])
            await send(host, {"type": "set_prompt_timeout", "seconds": bad})
            err = await until_after(seen["host"], n0, lambda m: m["type"] == "error",
                                    "坏值 %r 的回话" % (bad,))
            check(want_sub in str(err.get("message", "")),
                  "坏值 %r 说的是「%s」：%s" % (bad, want_sub, err.get("message")))
            check(room.prompt_seconds == 60, "坏值 %r 没改进房间里的数" % (bad,))

        ## 边界上的两个数本身要收：下限 5、上限 600。
        for secs in (PROMPT_SECONDS_MIN, PROMPT_SECONDS_MAX):
            n0 = len(seen["host"])
            await send(host, {"type": "set_prompt_timeout", "seconds": secs})
            ok = await until_after(seen["host"], n0,
                                   lambda m: m["type"] == "prompt_timeout_changed",
                                   "边界值 %d 秒的回执" % secs)
            check(ok.get("seconds") == secs and room.prompt_seconds == secs,
                  "边界值 %d 秒收下了：%s" % (secs, room.prompt_seconds))

        # ---- 2) 房主改成功：全房广播 + 日志 + 列表与新进房的人都看见新数
        n0a, n0b = len(seen["host"]), len(seen["guest"])
        await send(host, {"type": "set_prompt_timeout", "seconds": 20})
        changed = await until_after(seen["host"], n0a,
                                    lambda m: m["type"] == "prompt_timeout_changed",
                                    "房主收到改时限广播")
        check(changed.get("seconds") == 20 and changed.get("player_id") == hid,
              "广播写着新秒数和是谁改的：%s" % changed.get("seconds"))
        g_changed = await until_after(seen["guest"], n0b,
                                      lambda m: m["type"] == "prompt_timeout_changed",
                                      "旁人同样收到改时限广播")
        check(g_changed.get("seconds") == 20, "旁人收到的也是 20 秒")
        check(room.prompt_seconds == 20, "房间里的数落成了 20")
        await until_true(lambda: any("把出牌时限改成了 20 秒" in str(line)
                                     for line in room.hstate.get("game_log") or []),
                         "桌面日志记了改时限这一笔")
        check(any("把出牌时限改成了 20 秒" in str(line)
                  for line in room.hstate.get("game_log") or []),
              "桌面日志记了一笔，旁人知道是谁动的")

        ## 时限归房间，不归服务器：另一间房不该被这一下带走。
        await send(solo, {"type": "create_room", "name": room_b, "player_name": "独坐"})
        other_created = await until_seen(seen["solo"], lambda m: m["type"] == "room_created",
                                         "第二间建房")
        other = srv.rooms[other_created["room_id"]]
        check(other.prompt_seconds == 60,
              "时限是一间房一份，A 房改动不串到 B 房：%s" % other.prompt_seconds)

        n0 = len(seen["solo"])
        await send(solo, {"type": "get_rooms"})
        listing = await until_after(seen["solo"], n0, lambda m: m["type"] == "room_list",
                                    "房间列表")
        rows = {r["room_name"]: r for r in listing.get("rooms", [])}
        check(rows[room_a].get("prompt_seconds") == 20,
              "房间列表里带着这一间的时限：%s" % rows[room_a].get("prompt_seconds"))

        # ---- 3) 正在倒的那一轮按新数重排（短路那道尺子必须清掉）
        for ws, offers in ((host, created.get("hero_choices")),
                           (guest, joined.get("hero_choices"))):
            if offers:
                await send(ws, {"type": "select_hero", "hero_name": offers[0]})
            await send(ws, {"type": "set_ready"})
        await until_true(lambda: hid in room.ready_players and gid in room.ready_players,
                         "两把椅子都准备好")

        ## 两把椅子的身份局开不了桌：主公、忠臣、反贼、内奸各要一个座位，
        ## 服务器也不再按「3 人以下转大乱斗」替房主改主意。先吃一次驳回，
        ## 再让房主自己换成大乱斗——这一间测的是时限，不是身份。
        since = mark(seen)
        await send(host, {"type": "start_game"})
        refused = await until_after(seen["host"], since["host"],
                                    lambda m: m["type"] == "error", "两座的身份局被驳回")
        check("至少要 4 个座位" in str(refused.get("message", "")),
              "驳回说的是人数：%s" % refused.get("message"))
        check(room.phase == "waiting", "被驳回的那一下没把房间带进牌局")

        await send(host, {"type": "set_mode", "mode": "brawl"})
        await until_true(lambda: room.mode == "brawl", "房主把这一间换成大乱斗")
        since = mark(seen)
        await send(host, {"type": "start_game"})
        await until_true(lambda: room.phase == "playing", "开局")

        key, prompt = await wait_prompt(seen, since, 20, "第一次托管提示（20 秒）")
        waiting = prompt.get("player_id")
        check(waiting in (hid, gid), "被催的是坐着的人：%s" % waiting)
        check(room.pending_timeout.get("player_id") == waiting
              and room.pending_timeout.get("seconds") == 20,
              "服务器挂的那一轮也是 20 秒：%s" % room.pending_timeout)

        ## 时限是宿主那边在倒的：改完必须把新数重新推过去，同一轮才会按 45 秒重算，
        ## 而不是界面上写着 45、宿主到 20 秒就替人按按钮。
        since = mark(seen)
        await send(host, {"type": "set_prompt_timeout", "seconds": 45})
        _k2, prompt2 = await wait_prompt(seen, since, 45, "重排后的托管提示（45 秒）")
        check(prompt2.get("player_id") == waiting,
              "同一位被催的人收到新时长：%s" % prompt2.get("player_id"))
        check(room.pending_timeout.get("seconds") == 45,
              "服务器挂的那一轮跟着换成 45：%s" % room.pending_timeout)
        check(room.phase == "playing", "改时限没把牌局带跑")

        ## 改完之后才进来的人（这里是观战席）也该拿到新数：桌面倒计时照它画。
        late = await open_sock("late")
        n0 = len(seen["late"])
        await send(late, {"type": "join_room", "room_name": room_a, "player_name": "来晚了"})
        late_join = await until_after(seen["late"], n0,
                                      lambda m: m["type"] == "room_joined", "晚到的人进房")
        check(late_join.get("prompt_seconds") == 45,
              "改完后才进来的人看到的是 45 秒：%s" % late_join.get("prompt_seconds"))
        check(bool(late_join.get("spectating")), "局中进来坐的是观战席（这条报文也带着时限）")

        await host.close()
        await guest.close()
        await solo.close()
        await late.close()
    finally:
        for ws in socks:
            try:
                await ws.close()
            except BaseException:  # noqa: BLE001
                pass
        ## 让服务器把「人走了」这一轮收尾（摘座、通知宿主）跑完，别拿 cancel 拦腰砍
        await asyncio.sleep(3.0)
        ws_server.close()
        await ws_server.wait_closed()
        await srv.engine_host.stop()
        if os.path.exists(log):
            os.remove(log)

    print("\n==== %d failures ====" % len(FAILS))
    for f in FAILS:
        print("  -", f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
