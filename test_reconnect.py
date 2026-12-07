"""
山鸡杀 - 联机断线重连测试（真服务器 + 真 websocket，headless）

灾难演练里最要命的一条：开局后掉线，人还能不能回到原椅子。
服务器侧行为已定：掉线的人座位留给 AI 代打，凭证（token）有效时 reconnect 能把
座位收回来。这个测试钉住这份契约：

  1) 掉线 → 广播 player_disconnected，座位挂在 AI 名下，人没被踢；
  2) 拿断线前那份 token 重连 → reconnected，AI 名单清空，房主看到 player_reconnected；
  3) 重连那一刻服务器会补发 game_state + 本人 your_state（客户端靠它把桌面画回来）；
  4) 假 token / 过期 token → 回一句「重连失败」，房间和座位都不受影响。

运行：python -X utf8 test_reconnect.py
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
SEED = 20261207
HERE = os.path.dirname(os.path.abspath(__file__))


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


async def send(ws, payload: dict):
    await ws.send(json.dumps(payload))


async def collect(ws, out: list):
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
    log = os.path.join(HERE, "_reconnect_host.log")
    srv = GameServer(port=port, human_timeout=15,
                     host_port=default_port(8979), host_log=log)
    await srv.start_host()
    ws_server = await websockets.serve(srv.handle_client, "127.0.0.1", port)
    uri = f"ws://127.0.0.1:{port}"
    room_name = f"重连房{uuid.uuid4().hex[:4]}"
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

        await send(host, {"type": "create_room", "name": room_name, "player_name": "房主"})
        created = await until_seen(seen["host"], lambda m: m["type"] == "room_created",
                                   "room_created")
        hid = created["player_id"]
        room = srv.rooms[created["room_id"]]
        await send(host, {"type": "select_hero", "hero_name": created["hero_choices"][0]})
        await send(host, {"type": "set_ready"})
        await until_true(lambda: hid in room.ready_players, "房主准备")

        await send(guest, {"type": "join_room", "room_name": room_name,
                           "player_name": "访客"})
        joined = await until_seen(seen["guest"], lambda m: m["type"] == "room_joined",
                                  "room_joined")
        gid = joined["player_id"]
        gtoken = joined["token"]
        await send(guest, {"type": "select_hero", "hero_name": joined["hero_choices"][0]})
        await send(guest, {"type": "set_ready"})
        await until_true(lambda: gid in room.ready_players, "访客准备")

        for _ in range(2):
            await send(host, {"type": "add_bot"})
        await until_true(lambda: len([p for p in room.clients if p.startswith("bot_")]) >= 2,
                         "两个机器人进桌")
        await send(host, {"type": "start_game"})
        await until_true(lambda: room.phase == "playing", "开局")

        # ---- 1) 开局后掉线：座位留、挂 AI、房主收到广播
        n0 = len(seen["host"])
        await guest.close()
        await until_true(lambda: gid in room.ai_controlled, "掉线座位挂到 AI")
        gone = await until_after(seen["host"], n0,
                                 lambda m: m["type"] == "player_disconnected"
                                 and m.get("player_id") == gid, "player_disconnected")
        check(gid in room.seats, "掉线的人座位还留在桌上")
        check(gid in room.disconnected, "服务器记着这人掉线了，等它回来")
        check(gone.get("ai_controlled") == [gid], "广播点名 AI 代打的座位")

        # ---- 2) 拿原 token 重连：回原椅子，AI 名单清空
        n0 = len(seen["host"])
        guest2 = await open_sock("guest2")
        await send(guest2, {"type": "reconnect", "room_name": room_name,
                            "player_id": gid, "token": gtoken})
        back = await until_seen(seen["guest2"], lambda m: m["type"] == "reconnected",
                                "reconnected")
        check(back.get("player_id") == gid and back.get("token") == gtoken,
              "重连回到同一个座位、同一份 token")
        await until_true(lambda: gid not in room.ai_controlled, "AI 名单里收回座位")
        check(gid not in room.disconnected, "掉线登记也清了")
        back_msg = await until_after(seen["host"], n0,
                                     lambda m: m["type"] == "player_reconnected"
                                     and m.get("player_id") == gid, "player_reconnected")
        check(back_msg.get("ai_controlled") == [], "房主看到 AI 名单已经空了")

        # ---- 3) 重连补发桌面：共享包 + 本人逐人包
        state = await until_seen(seen["guest2"], lambda m: m["type"] == "game_state",
                                 "重连后的 game_state")
        check(state.get("data", {}).get("phase") == "playing", "重连后桌上的对局还在打")
        mine = await until_seen(seen["guest2"],
                                lambda m: m["type"] == "your_state"
                                and any(p.get("player_id") == gid
                                        for p in m.get("data", {}).get("players", [])),
                                "重连后的 your_state")
        check(bool(mine), "重连后本人手牌那份也补发了")

        # ---- 4) 假 token：回「重连失败」，房间不受影响
        bogus = await open_sock("bogus")
        await send(bogus, {"type": "reconnect", "room_name": room_name,
                           "player_id": gid, "token": "forged-token"})
        refused = await until_seen(seen["bogus"], lambda m: m["type"] == "error",
                                   "假 token 被拒")
        check("重连失败" in str(refused.get("message", "")),
              "假 token 说清楚「重连失败」：%s" % refused.get("message"))
        check(gid in room.clients and gid not in room.ai_controlled,
              "假 token 没把真座位挤掉")
        check(room.phase == "playing", "房间还在正常打")

        print("==== reconnect: %d failures ====" % len(FAILS))
    finally:
        for t in tasks:
            t.cancel()
        for ws in socks:
            try:
                await ws.close()
            except Exception:
                pass
        ws_server.close()
        await ws_server.wait_closed()
        ## 宿主子进程要显式收掉：不然 asyncio 的 proactor 会在解释器退出时
        ## 对着已关闭的 loop 清理管道，刷一屏 "Event loop is closed" 噪音。
        await srv.engine_host.stop()


if __name__ == "__main__":
    asyncio.run(main())
    raise SystemExit(1 if FAILS else 0)
