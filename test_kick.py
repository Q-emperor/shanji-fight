"""
山鸡杀 - 房间内「踢出」测试（真服务器 + 真 websocket，headless）

踢不出人的四种样子，这里各钉一枚钉子：
  1) 不是房主却点了按钮 → 要有一句「只有房主能踢人」，不能闷着；
  2) 房主点到自己 / 报文里没带 target_id → 原来直接 continue，屏幕上什么都不发生，
     玩家只会以为按钮坏了；现在各回一句；
  3) 认人的尺子是「连着的连接」而不是「桌上的椅子」：掉线后被 AI 代打的椅子早就不在
     clients 里了，房主要撤的恰恰是他，所以椅子还摆在宿主那张桌上就该踢得动；
  4) 踢人之后房主交接要写在 player_left 的 host 字段里，客户端跟着它挪
     「加人机 / 踢出 / 开始游戏」那排按钮，否则新房主看不到，看着又像功能坏了。

椅子归宿主管，所以这里看的「桌上有没有这把椅子」读的是 Room 里那份宿主下发的
seat_order；广播先到、状态包后到，凡是要等宿主动完手的地方都用 until_true 盯。

运行：python -X utf8 test_kick.py
"""

import asyncio
import json
import os
import random
import uuid

import websockets

from host_bridge import default_port
from server import GameServer

FAILS: list[str] = []
SEED = 20261015
HERE = os.path.dirname(os.path.abspath(__file__))


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


async def send(ws, payload: dict):
    await ws.send(json.dumps(payload))


async def collect(ws, out: list, key: str = ""):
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


async def main():
    random.seed(SEED)
    port = int(uuid.uuid4().hex[:4], 16) % 20000 + 30000
    log = os.path.join(HERE, "_kick_host.log")
    srv = GameServer(port=port, human_timeout=15,
                     host_port=default_port(8973), host_log=log)
    await srv.start_host()
    ws_server = await websockets.serve(srv.handle_client, "127.0.0.1", port)
    uri = f"ws://127.0.0.1:{port}"
    room_name = f"踢人房{uuid.uuid4().hex[:4]}"
    mid_name = f"局中房{uuid.uuid4().hex[:4]}"
    seen: dict[str, list] = {}
    tasks: list = []
    socks: list = []

    async def open_sock(key: str):
        ws = await websockets.connect(uri)
        seen[key] = []
        socks.append(ws)
        tasks.append(asyncio.ensure_future(collect(ws, seen[key], key)))
        return ws

    try:
        host = await open_sock("host")
        guest = await open_sock("guest")
        third = await open_sock("third")

        # ---- 一个大厅：房主 + 两个真人 + 一个人机
        await send(host, {"type": "create_room", "name": room_name, "player_name": "房主"})
        created = await until_seen(seen["host"], lambda m: m["type"] == "room_created",
                                   "建房回包")
        hid = created["player_id"]
        room = srv.rooms[created["room_id"]]

        async def join(ws, key: str, label: str) -> str:
            await send(ws, {"type": "join_room", "room_name": room_name, "player_name": label})
            msg = await until_seen(seen[key], lambda m: m["type"] == "room_joined",
                                   "%s 进房" % label)
            pid = msg["player_id"]
            await send(ws, {"type": "select_hero", "hero_name": msg["hero_choices"][0]})
            await send(ws, {"type": "set_ready"})
            await until_true(lambda pid=pid: pid in room.player_heroes
                             and pid in room.ready_players, "%s 选将并准备" % label)
            return pid

        gid = await join(guest, "guest", "乙")
        tid = await join(third, "third", "丙")
        await send(host, {"type": "add_bot"})
        await until_true(lambda: len([p for p in room.clients if p.startswith("bot_")]) == 1,
                         "人机进桌")
        bot_id = next(p for p in room.clients if p.startswith("bot_"))

        # ---- 1) 不是房主：踢人要当场驳回并说明原因
        n0 = len(seen["guest"])
        await send(guest, {"type": "kick_player", "target_id": tid})
        refused = await until_after(seen["guest"], n0, lambda m: m["type"] == "error",
                                    "非房主踢人被挡")
        check("房主" in str(refused.get("message", "")),
              "非房主点踢出会说清楚：%s" % refused.get("message"))
        check(tid in room.clients, "被挡下的那一位还好好坐在桌上")

        # ---- 2) 房主点自己 / 报文没带人：不能再闷着不响
        n0 = len(seen["host"])
        await send(host, {"type": "kick_player", "target_id": hid})
        self_kick = await until_after(seen["host"], n0, lambda m: m["type"] == "error",
                                      "自踢回话")
        check("离开房间" in str(self_kick.get("message", "")),
              "踢自己会被指路到「离开房间」：%s" % self_kick.get("message"))
        check(hid in room.clients, "踢自己没生效，房主还在座上")

        n0 = len(seen["host"])
        await send(host, {"type": "kick_player"})
        empty = await until_after(seen["host"], n0, lambda m: m["type"] == "error",
                                  "空 target 回话")
        check(bool(empty), "没说要踢谁也要回一句：%s" % empty.get("message"))

        n0 = len(seen["host"])
        await send(host, {"type": "kick_player", "target_id": "ghost_9"})
        ghost = await until_after(seen["host"], n0,
                                  lambda m: m["type"] == "error" and "ghost_9" in str(m),
                                  "查无此人回话")
        check("不在" in str(ghost.get("message", "")),
              "踢不存在的人说「不在这个房间」：%s" % ghost.get("message"))

        # ---- 3) 踢人机：椅子、名字、登记表一起撤，广播带着现任房主
        n0 = len(seen["host"])
        await send(host, {"type": "kick_player", "target_id": bot_id})
        left_bot = await until_after(seen["host"], n0,
                                     lambda m: m["type"] == "player_left"
                                     and m.get("player_id") == bot_id, "踢人机的广播")
        check(bot_id not in room.clients and bot_id not in room.client_names,
              "人机的连接与名字都清掉了")
        await until_true(lambda: bot_id not in room.seats, "宿主撤掉这把椅子")
        check(bot_id not in room.seats, "宿主的座位表里不再摆这把椅子")
        check(bot_id not in srv.player_ws and bot_id not in srv.player_room,
              "服务器登记表里不再挂着这把椅子")
        check(left_bot.get("host") == hid, "广播里房主还是原来那位：%s" % left_bot.get("host"))
        check(left_bot.get("count") == room.player_count,
              "广播的人数与房间对得上：%s" % left_bot.get("count"))

        # ---- 4) 踢真人：被踢的收到 kicked，桌上看到 player_left
        n0 = len(seen["third"])
        await send(host, {"type": "kick_player", "target_id": tid})
        boot = await until_after(seen["third"], n0, lambda m: m["type"] == "kicked",
                                 "被踢的一方收到 kicked")
        check("房主" in str(boot.get("message", "")),
              "被踢的知道是谁踢的：%s" % boot.get("message"))
        gone = await until_after(seen["host"], n0,
                                 lambda m: m["type"] == "player_left"
                                 and m.get("player_id") == tid, "桌上看到 player_left")
        await until_true(lambda: tid not in room.seats, "被踢的人从宿主桌上消失")
        check(tid not in room.clients and tid not in room.seats,
              "被踢的人既没了连接也没了座位")
        check(tid not in srv.player_room and tid not in srv.player_ws,
              "被踢的人从登记表上摘干净")
        check(gone.get("host") == hid and gone.get("count") == room.player_count,
              "踢真人后的广播照样带着房主与人数")
        check(room.room_id in srv.rooms, "还剩下人的房间没被误关")

        # ---- 5) 房主自己走（客户端的「离开房间」就是断连接）：椅子交给下一个真人
        n0 = len(seen["guest"])
        await host.close()
        handed = await until_after(seen["guest"], n0,
                                   lambda m: m["type"] == "player_left"
                                   and m.get("player_id") == hid, "房主离开的广播")
        check(handed.get("host") == gid,
              "广播里写着新房主，客户端才知道该挪那排按钮：%s" % handed.get("host"))
        check(room.host_id == gid, "服务器这边房主真的换了人")

        # ---- 6) 局中掉线交 AI 代打的椅子：不在 clients 里，照样踢得动
        m_host = await open_sock("m_host")
        m_guest = await open_sock("m_guest")
        await send(m_host, {"type": "create_room", "name": mid_name, "player_name": "甲房主"})
        m_created = await until_seen(seen["m_host"], lambda m: m["type"] == "room_created",
                                     "第二个房间建房")
        mid = srv.rooms[m_created["room_id"]]
        mph = m_created["player_id"]
        await send(m_host, {"type": "select_hero", "hero_name": m_created["hero_choices"][0]})
        await send(m_host, {"type": "set_ready"})
        await until_true(lambda: mph in mid.ready_players, "甲房主准备")

        await send(m_guest, {"type": "join_room", "room_name": mid_name,
                             "player_name": "乙访客"})
        m_joined = await until_seen(seen["m_guest"], lambda m: m["type"] == "room_joined",
                                    "乙访客进房")
        mpg = m_joined["player_id"]
        await send(m_guest, {"type": "select_hero", "hero_name": m_joined["hero_choices"][0]})
        await send(m_guest, {"type": "set_ready"})
        await until_true(lambda: mpg in mid.ready_players, "乙访客准备")
        for _ in range(2):
            await send(m_host, {"type": "add_bot"})
        await until_true(lambda: len(mid.clients) >= 4, "凑满四把椅子")

        await send(m_host, {"type": "start_game"})
        await until_true(lambda: mid.phase == "playing", "第二间开局")

        await m_guest.close()
        await until_true(lambda: mpg in mid.ai_controlled, "退出即交 AI 代打")
        check(mpg not in mid.clients, "代打的椅子确实不在「连着网的人」里")

        n0 = len(seen["m_host"])
        await send(m_host, {"type": "kick_player", "target_id": mpg})
        mid_left = await until_after(seen["m_host"], n0,
                                     lambda m: m["type"] == "player_left"
                                     and m.get("player_id") == mpg, "踢掉代打椅子的广播")
        await until_true(lambda: mpg not in mid.seats, "空椅子从宿主桌上撤走")
        check(mpg not in mid.seats, "房主撤得掉那把空椅子")
        check(mpg not in mid.ai_controlled and mpg not in mid.tokens,
              "托管名单与重连凭证一起清掉")
        check(mid_left.get("host") == mph, "撤椅子之后房主没被误交接")
        check(mph in mid.seats, "动手的房主自己还在桌上")

        await m_host.close()
    finally:
        for ws in socks:
            try:
                await ws.close()
            except BaseException:  # noqa: BLE001
                pass
        ## 连接一断，服务器那边的收尾（摘座、通知宿主、广播）还在跑。
        ## 这里直接 cancel 会把 handler 拦腰砍断，屏幕上多出一堆没用的 traceback，
        ## 所以先等它把这一轮做完，再关门——剩下的尾巴交给 asyncio.run 收。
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
