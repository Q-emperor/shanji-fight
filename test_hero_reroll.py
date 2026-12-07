"""
山鸡杀 - 选将重抽协议测试（真服务器 + 真 websocket）

每人两次「换一批三张牌面重新挑」。这里的规矩是：客户端只报「我要重抽」，
次数由服务器记账，新牌面连剩下的次数一起私发回本人——所以请求在半路丢了，
玩家再点一次就是，不会白烧一次机会。

运行：python -X utf8 test_hero_reroll.py
"""

import asyncio
import json
import os
import random
import uuid

import websockets

import server as server_mod
from host_bridge import default_port
from server import GameServer, HERO_REROLLS_MAX

FAILS: list[str] = []
TIMEOUT = 20
HERE = os.path.dirname(os.path.abspath(__file__))


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


async def recv(ws, what: str):
    try:
        raw = await asyncio.wait_for(ws.recv(), timeout=TIMEOUT)
    except asyncio.TimeoutError:
        raise AssertionError(f"等 {what} 超时")
    return json.loads(raw)


async def until(ws, pred, what: str, tries: int = 400):
    """读到第一条满足条件的下行（其余消息照单全收）。"""
    for _ in range(tries):
        msg = await recv(ws, what)
        if pred(msg):
            return msg
    raise AssertionError(f"读了 {tries} 条仍没等到 {what}")


async def collect(ws, out: list):
    """访客那条连接全程交给这个收集器：房主重抽时访客会收到广播，
    主流程再 recv 就和它抢消息了，所以这里只管往列表里堆。"""
    try:
        async for raw in ws:
            out.append(json.loads(raw))
    except BaseException:  # noqa: BLE001  连接关闭即收工
        pass


async def until_seen(out: list, pred, what: str, tries: int = 1000):
    for _ in range(tries):
        for msg in out:
            if pred(msg):
                return msg
        await asyncio.sleep(0.02)
    raise AssertionError(f"访客这边等 {what} 没等到")


def legal_offer(names) -> bool:
    return (len(names) == 3 and len(set(names)) == 3
            and all(n in server_mod.HEROES for n in names))


async def main():
    ## 牌桌活在宿主进程里，所以这轮测试也得真把它拉起来：房间、上桌、回大厅
    ## 走的都是服务器 → 宿主那条线，缺一环都会在断言里现形。
    port = random.randint(20000, 60000)
    log = os.path.join(HERE, "_hero_reroll_host.log")
    srv = GameServer(port=port, host_port=default_port(8971), host_log=log)
    await srv.start_host()
    ws_server = await websockets.serve(srv.handle_client, "127.0.0.1", port)
    uri = f"ws://127.0.0.1:{port}"
    room_name = f"重抽房{uuid.uuid4().hex[:4]}"
    guest_seen: list = []
    guest_task = None

    try:
        async with websockets.connect(uri) as host, websockets.connect(uri) as guest:
            guest_task = asyncio.ensure_future(collect(guest, guest_seen))

            # ---- 建房：三张牌面 + 满额次数一起到手
            await host.send(json.dumps({"type": "create_room", "name": room_name,
                                        "player_name": "房主"}))
            created = await until(host, lambda m: m["type"] == "room_created", "room_created")
            pid = created["player_id"]
            room = srv.rooms[created["room_id"]]
            first = created.get("hero_choices") or []
            check(legal_offer(first), "建房就发到三张不重样的牌面：%s" % first)
            check(created.get("rerolls_left") == HERO_REROLLS_MAX,
                  "room_created 带着剩余次数：%s" % created.get("rerolls_left"))

            # ---- 访客进房：各数各的次数
            await guest.send(json.dumps({"type": "join_room", "room_name": room_name,
                                         "player_name": "访客"}))
            joined = await until_seen(guest_seen, lambda m: m["type"] == "room_joined",
                                      "room_joined")
            gid = joined["player_id"]
            guest_first = joined.get("hero_choices") or []
            check(legal_offer(guest_first), "访客也发到三张：%s" % guest_first)
            check(joined.get("rerolls_left") == HERO_REROLLS_MAX, "访客的次数从头算")

            # ---- 重抽一次：换牌、扣次数，且只有本人收到
            await host.send(json.dumps({"type": "reroll_hero"}))
            again = await until(host, lambda m: m["type"] == "hero_choices", "重抽回包")
            second = again.get("choices") or []
            check(legal_offer(second), "重抽换回新的三张：%s" % second)
            check(again.get("rerolls_left") == HERO_REROLLS_MAX - 1,
                  "重抽后剩 %s 次" % again.get("rerolls_left"))
            check(room.hero_offers[pid] == second, "服务器记下的就是发回去的这批")

            # ---- 选好武将 → 再重抽：旧选择作废，准备也撤掉
            await host.send(json.dumps({"type": "select_hero", "hero_name": second[0]}))
            await until(host, lambda m: m["type"] == "hero_selected", "hero_selected")
            check(room.player_heroes.get(pid) == second[0], "选好的武将服务器记上了")
            await host.send(json.dumps({"type": "set_ready"}))
            await until(host, lambda m: m["type"] == "player_ready_changed"
                        and m.get("is_ready"), "准备广播")
            await host.send(json.dumps({"type": "reroll_hero"}))
            done = await until(host, lambda m: m["type"] == "hero_choices", "第二次重抽回包")
            check(done.get("rerolls_left") == 0, "两次用完：%s" % done.get("rerolls_left"))
            check(pid not in room.player_heroes, "重抽把刚选好的武将作废")
            check(pid not in room.ready_players, "重抽顺带取消准备，房主不会误以为这人齐了")

            # ---- 第三次：驳回，牌面原样留着
            keep = list(room.hero_offers[pid])
            await host.send(json.dumps({"type": "reroll_hero"}))
            err = await until(host, lambda m: m["type"] == "error", "次数用完的驳回")
            check("重抽" in str(err.get("message", "")), "驳回说得出原因：%s" % err.get("message"))
            check(room.hero_offers[pid] == keep, "驳回之后牌面一张没动")
            check(room.rerolls_left(pid) == 0, "次数不会被刷成负数")

            # ---- 牌面是私发的：访客收不到房主那三张
            host_names = done.get("choices") or []
            leaks = [m for m in guest_seen
                     if m.get("type") == "hero_choices" and m.get("choices") == host_names]
            check(not leaks, "访客那边没有一条 hero_choices 是房主的牌面")
            check("hero_choices" not in json.dumps(room.info(), ensure_ascii=False)
                  and "hero_offers" not in json.dumps(room.info(), ensure_ascii=False),
                  "房间信息里不带任何人的牌面")

            # ---- 访客自己重抽：房主的 0 次不受牵连
            await guest.send(json.dumps({"type": "reroll_hero"}))
            gmsg = await until_seen(guest_seen, lambda m: m["type"] == "hero_choices"
                                    and m.get("choices") != guest_first, "访客的重抽回包")
            check(gmsg.get("rerolls_left") == HERO_REROLLS_MAX - 1,
                  "访客重抽一次后剩 %s" % gmsg.get("rerolls_left"))
            check(room.rerolls_left(pid) == 0, "房主仍是 0 次，没被别人的重抽连坐")
            check(room.rerolls_left(gid) == HERO_REROLLS_MAX - 1, "访客座位记着自己的数")

            # ---- 回大厅：重抽次数跟着新一局归满
            room.hero_rerolls[pid] = 0
            await srv._reset_to_lobby(room)
            check(room.rerolls_left(pid) == HERO_REROLLS_MAX, "回大厅后次数重新给满")

            ## 回大厅本身就发一轮新牌面（带着满额次数），先把它收掉再验重抽。
            await until(host, lambda m: m["type"] == "hero_choices"
                        and m.get("rerolls_left") == HERO_REROLLS_MAX, "回大厅重发的牌面")
            await host.send(json.dumps({"type": "reroll_hero"}))
            back = await until(host, lambda m: m["type"] == "hero_choices"
                               and m.get("rerolls_left") == HERO_REROLLS_MAX - 1,
                               "新一局的重抽回包")
            check(legal_offer(back.get("choices") or []),
                  "新一局又能重抽，扣一次后剩 %s：%s" % (back.get("rerolls_left"), back.get("choices")))

            await host.close()
    finally:
        if guest_task is not None:
            guest_task.cancel()
            try:
                await guest_task
            except BaseException:  # noqa: BLE001
                pass
        ## 连接一断，服务器那边的收尾（摘座 + 通知宿主）还在跑，先等它做完；
        ## 直接 cancel 会把 handler 拦腰砍断，屏幕上多出一堆没用的 traceback。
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
