"""
山鸡杀 - 私人房间 / 密码 / 房间列表锁标 测试（真服务器 + 真 websocket）

规矩：
- 建房时 public=false 必须带密码，不带直接驳回；
- 公开房不用密码，私人房在列表里 locked=true（客户端据此画锁）；
- 密码不对进不了房，观战也得报对密码；
- 公开房不受影响，谁都能进。

运行：python -X utf8 test_room_password.py
"""

import asyncio
import json
import os
import uuid

import websockets

from host_bridge import default_port
from server import GameServer

FAILS: list[str] = []
HERE = os.path.dirname(os.path.abspath(__file__))


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


async def send(ws, payload: dict):
    await ws.send(json.dumps(payload))


async def collect(ws, out: list, key: str = ""):
    try:
        async for raw in ws:
            out.append(json.loads(raw))
    finally:
        print("[test] %s 连接结束 state=%s" % (key, getattr(ws, "state", "?")))


async def until_seen(out: list, pred, what: str, n0: int = 0, tries: int = 3000):
    for _ in range(tries):
        for msg in out[n0:]:
            if pred(msg):
                return msg
        await asyncio.sleep(0.02)
    raise AssertionError(f"等 {what} 没等到")


async def until_true(pred, what: str, tries: int = 3000):
    for _ in range(tries):
        if pred():
            return
        await asyncio.sleep(0.02)
    raise AssertionError(f"等 {what} 超时")


async def latest_rooms(ws, out: list) -> list:
    n0 = len(out)
    await send(ws, {"type": "get_rooms"})
    msg = await until_seen(out, lambda m: m["type"] == "room_list",
                           "房间列表", n0=n0, tries=500)
    return msg.get("rooms", [])


async def main():
    port = int(uuid.uuid4().hex[:4], 16) % 20000 + 30000
    log = os.path.join(HERE, "_room_pwd_host.log")
    srv = GameServer(port=port, host_port=default_port(9000), host_log=log)
    await srv.start_host()
    ws_server = await websockets.serve(srv.handle_client, "127.0.0.1", port)
    uri = f"ws://127.0.0.1:{port}"
    private_name = f"私人房{uuid.uuid4().hex[:4]}"
    open_name = f"公开房{uuid.uuid4().hex[:4]}"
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
        looker = await open_sock("looker")

        # ---- A 建房校验：私人房不带密码 -> 驳回
        n0 = len(seen["host"])
        await send(host, {"type": "create_room", "name": private_name,
                          "player_name": "房主", "public": False, "password": ""})
        err = await until_seen(seen["host"],
                               lambda m: m["type"] == "error" and
                               m.get("code") == "bad_password", "私人房缺密码驳回", n0)
        check("密码" in str(err.get("message", "")), "私人房不带密码被驳回")

        # ---- B 私人房带密码：建房成功、回包写明 public/locked
        n0 = len(seen["host"])
        await send(host, {"type": "create_room", "name": private_name,
                          "player_name": "房主", "public": False, "password": "abc123"})
        created = await until_seen(seen["host"],
                                   lambda m: m["type"] == "room_created",
                                   "私人房建房成功", n0)
        host_pid = created["player_id"]
        check(created.get("public") is False and created.get("locked") is True,
              "房主收到 public=false / locked=true：%s" % created)

        # ---- C 房间列表：私人房带锁标，公开房没有
        await send(looker, {"type": "create_room", "name": open_name,
                            "player_name": "路人", "public": True})
        await until_seen(seen["looker"], lambda m: m["type"] == "room_created",
                         "公开房建房成功")
        rooms = await latest_rooms(looker, seen["looker"])
        by_name = {r["room_name"]: r for r in rooms}
        check(by_name.get(private_name, {}).get("locked") is True,
              "私人房在列表里 locked=true")
        check(by_name.get(open_name, {}).get("locked") is False,
              "公开房在列表里 locked=false")

        # ---- D 密码不对进不了房
        n0 = len(seen["guest"])
        await send(guest, {"type": "join_room", "room_name": private_name,
                           "player_name": "访客", "password": "wrong"})
        err = await until_seen(seen["guest"],
                               lambda m: m["type"] == "error" and
                               m.get("code") == "bad_password", "密码错误驳回", n0)
        check("密码" in str(err.get("message", "")), "密码不对被驳回")

        # ---- E 密码对了进得去，回包也写 locked
        n0 = len(seen["guest"])
        await send(guest, {"type": "join_room", "room_name": private_name,
                           "player_name": "访客", "password": "abc123"})
        joined = await until_seen(seen["guest"],
                                  lambda m: m["type"] == "room_joined",
                                  "密码正确进房", n0)
        check(joined.get("locked") is True, "进房回包带 locked=true")
        guest_pid = joined["player_id"]

        # ---- F 开局后观战：私人房观战同样要密码
        room = srv.rooms[created["room_id"]]
        await send(host, {"type": "select_hero", "hero_name": created["hero_choices"][0]})
        await send(host, {"type": "set_ready"})
        await send(guest, {"type": "select_hero", "hero_name": joined["hero_choices"][0]})
        await send(guest, {"type": "set_ready"})
        await until_true(lambda: host_pid in room.player_heroes and
                         host_pid in room.ready_players and
                         guest_pid in room.player_heroes and
                         guest_pid in room.ready_players,
                         "房主和访客都选将并准备")
        for _ in range(3):
            await send(host, {"type": "add_bot"})
        await until_true(lambda: len(room.clients) >= 5, "五座坐满")
        await until_true(lambda: len([p for p in room.clients if p.startswith("bot_")]) == 3,
                         "机器人补到 5 座")
        await send(host, {"type": "start_game"})
        await until_true(lambda: room.phase == "playing", "对局开始", tries=6000)

        watcher = await open_sock("watcher")
        n0 = len(seen["watcher"])
        await send(watcher, {"type": "join_room", "room_name": private_name,
                             "player_name": "路人甲", "password": "nope"})
        await until_seen(seen["watcher"],
                         lambda m: m["type"] == "error" and
                         m.get("code") == "bad_password", "观战密码错误驳回", n0)

        n0 = len(seen["watcher"])
        await send(watcher, {"type": "join_room", "room_name": private_name,
                             "player_name": "路人甲", "password": "abc123"})
        watched = await until_seen(seen["watcher"],
                                   lambda m: m["type"] == "room_joined",
                                   "观战报对密码进屋", n0)
        check(watched.get("spectating") is True, "进来的确实是观战席")
        check(host_pid != "" and guest_pid != "", "房主/访客 id 都拿到了")
    finally:
        for ws in socks:
            try:
                await ws.close()
            except BaseException:  # noqa: BLE001
                pass
        ## 给正在跑的 handler 一点收尾时间，再关门、停宿主。
        await asyncio.sleep(2.0)
        ws_server.close()
        await ws_server.wait_closed()
        await srv.engine_host.stop()
        if os.path.exists(log):
            os.remove(log)

    print()
    print("==== %d failures ====" % len(FAILS))
    for label in FAILS:
        print("  -", label)
    if FAILS:
        print("ROOM_PASSWORD_FAILED")
        raise SystemExit(1)
    print("ROOM_PASSWORD_OK")


if __name__ == "__main__":
    asyncio.run(main())
