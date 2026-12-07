"""线上探针：两个真人连同一台服务器开身份局，看互相的身份是不是 "??".
两头都看：逐人的 your_state 该留自己那一格、把另一个真人盖住；
共享的 game_state 连自己那格也要盖住。人机椅子（bot_ 开头）的身份照旧亮着——
它读的是引擎本体，本来就看得见全桌，按住只会多一条推不出来的死信息
（这条规矩由 test_roles_visibility.py 钉着，这里只是对着真服务器再走一遍）。
身份局的主公是唯一的例外：他是全桌该集的火、该护的人，不分人机、不分保密都亮着。

跑法：先起一台测试服 python -X utf8 server.py 8790，再 python -X utf8 roles_probe.py 8790
它要真连接，所以不进自动套件；改完 server.py 的可见性规则时手动跑一次最省事。
打好的 山鸡杀服务器.exe 也一样能验：dist_new/山鸡杀服务器.exe 8790。

座位规则：身份局要 4 座（四张身份各要一个座位，凑不满服务器就驳回，不再悄悄转大乱斗），
所以这里照旧是 2 真人 + 2 机器人。
"""

import asyncio
import json
import sys
import time

import websockets

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8790
FAILS = []


def check(cond, label):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


async def read_until(ws, wanted, limit=60):
    """读到某类报文为止；途中若被 error 打回来，直接把理由抛出去好看。"""
    for _ in range(limit):
        msg = json.loads(await asyncio.wait_for(ws.recv(), 8))
        if msg.get("type") == "error":
            raise RuntimeError(msg.get("message"))
        if msg.get("type") == wanted:
            return msg
    raise RuntimeError(f"读了 {limit} 条还没等到 {wanted}")


async def pick_hero(ws, options):
    """三张牌面里挑一张服务器认的（撞名就换下一张）。"""
    for hero in options:
        await ws.send(json.dumps({"type": "select_hero", "hero_name": hero}))
        for _ in range(6):
            msg = json.loads(await asyncio.wait_for(ws.recv(), 6))
            if msg.get("type") == "hero_selected":
                return hero
            if msg.get("type") == "error":
                break
    return ""


async def last_states(ws, seconds=2.5):
    """在 seconds 秒里持续收包，捞最后一条 your_state 和最后一条共享的 game_state。"""
    deadline = time.time() + seconds
    mine = shared = None
    while time.time() < deadline:
        try:
            msg = json.loads(await asyncio.wait_for(ws.recv(), 1.0))
        except (asyncio.TimeoutError, json.JSONDecodeError):
            continue
        if msg.get("type") == "your_state":
            mine = msg
        elif msg.get("type") == "game_state":
            shared = msg
    return mine, shared


async def main():
    room_name = "探针%d" % (int(time.time()) % 100000)
    uri = f"ws://127.0.0.1:{PORT}"

    a = await websockets.connect(uri)
    await a.send(json.dumps({"type": "create_room", "name": room_name, "player_name": "甲"}))
    created = await read_until(a, "room_created")
    my_a = created["player_id"]
    hero_a = await pick_hero(a, created["hero_choices"])

    b = await websockets.connect(uri)
    await b.send(json.dumps({"type": "join_room", "room_name": room_name,
                             "player_name": "乙"}))
    joined = await read_until(b, "room_joined")
    my_b = joined["player_id"]
    hero_b = await pick_hero(b, joined["hero_choices"])
    check(bool(hero_a) and bool(hero_b) and hero_a != hero_b,
          f"两个真人都选调了武将：{hero_a} / {hero_b}")

    for _ in range(2):
        await a.send(json.dumps({"type": "add_bot"}))
        await asyncio.sleep(0.35)
    for ws in (a, b):
        await ws.send(json.dumps({"type": "set_ready"}))
    await asyncio.sleep(0.4)
    await a.send(json.dumps({"type": "start_game"}))

    sa, ga = await last_states(a)
    sb, gb = await last_states(b)
    for ws, who, mine, state, shared in ((a, "甲", my_a, sa, ga), (b, "乙", my_b, sb, gb)):
        if state is None:
            check(False, f"{who} 没收到 your_state")
            continue
        data = state["data"]
        roles = {p["player_id"]: p.get("role") for p in data.get("players", [])}
        print(f"  [{who}] mode={data.get('mode', '')} "
              f"brawl={data.get('brawl_mode')} secret={data.get('roles_secret')}")
        print(f"  [{who}] roles={roles}")
        check(data.get("brawl_mode") is False, f"{who}：这一局确实是身份局")
        check(bool(data.get("roles_secret")), f"{who}：两个真人 → 判定为保密")
        check(roles.get(mine) not in (None, "", "??" ), f"{who}：自己的身份还在")
        ## 真人椅子才要盖：自己是「另一个真人」，看客才推不出身份。
        humans = [pid for pid in roles if not pid.startswith("bot_")]
        bots = [pid for pid in roles if pid.startswith("bot_")]
        check(len(humans) >= 2 and len(bots) >= 1,
              f"{who}：这一桌确实有 {len(humans)} 个真人 + {len(bots)} 个人机")
        ## 主公那一格不在要盖的名单里：盖住他等于让全桌凭感觉猜该打谁。
        lord = str(data.get("lord_player_id", ""))
        check(lord != "" and roles.get(lord) == "主公",
              f"{who}：宿主点名了主公，而且他亮着（{lord} → {roles.get(lord)}）")
        check(all(roles.get(pid) == "??" for pid in humans
                  if pid != mine and pid != lord),
              f"{who}：另一个真人的身份换成了 ??（主公除外）")
        check(any(roles.get(pid) != "??" for pid in bots),
              f"{who}：人机椅子的身份照旧亮着（{len(bots)} 个）")
        ## 共享包是全桌同读的一份，抓包就能翻出来，所以它连自己那格也要盖住。
        if shared is None:
            check(False, f"{who}：没收到共享的 game_state")
        else:
            sroles = {p["player_id"]: p.get("role")
                      for p in shared["data"].get("players", [])}
            s_lord = str(shared["data"].get("lord_player_id", ""))
            check(all(r == "??" for pid, r in sroles.items()
                      if not pid.startswith("bot_") and pid != s_lord),
                  f"{who}：共享包里真人椅子一张真身份都不留（主公除外，{sroles}）")
            check(s_lord != "" and sroles.get(s_lord) == "主公",
                  f"{who}：共享包里主公也照旧亮着")
            check(all(r not in (None, "", "??") for pid, r in sroles.items()
                      if pid.startswith("bot_")),
                  f"{who}：共享包里人机椅子仍是真身份")
            check(bool(shared["data"].get("roles_secret")), f"{who}：共享包带着保密标记")
        check("身份牌只对自己可见" in " ".join(data.get("game_log", [])),
              f"{who}：公屏日志里留着提醒")
        await ws.close()


asyncio.run(main())
print("\n==== probe: %d failures ====" % len(FAILS))
for f in FAILS:
    print(" -", f)
