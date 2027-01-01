"""
山鸡杀 - 联机观战 / AI 托管 / 接管座位测试（真服务器 + 真 websocket）

三条规矩：对局开始后照样进得了房，但进来是看不是坐；有人中途退出，座位留着、
牌由 AI 接着打；观战的人能把这个位子接回来。大厅列表负责说清每一间房现在
是「可加入」「座位满了」还是「对局中 · 可观战」。

规则算在引擎宿主那一侧，这里读的全是宿主下发的状态包：phase / seat_order /
turn_phase / game_log 都从 room.hstate 拿，手牌只看房主自己那份逐人包。
广播先到、状态包后到，凡是要等宿主动完手的地方都用 until_true 盯。

运行：python -X utf8 test_online_spectate.py
"""

import asyncio
import json
import os
import random
import time
import uuid

import websockets

import server as server_mod
from host_bridge import default_port
from server import GameServer, HERO_REROLLS_MAX, Room

FAILS: list[str] = []
SEED = 20261014
HEROES = server_mod.HEROES
HERE = os.path.dirname(os.path.abspath(__file__))



def _pass_message(ptype: str) -> dict:
    """按引擎的待响应类型回一个「不出」：只用在接管后测结束回合的辅助路径。"""
    mapping = {
        "await_dodge": {"type": "respond_dodge", "card_id": -1},
        "await_competition": {"type":"use_skill", "skill_name":"竞赛选择", "params":{"choice":"闪"}},
        "await_duel": {"type": "respond_duel", "card_id": -1},
        "await_aoe": {"type": "respond_aoe", "card_id": -1},
        "await_nullify": {"type": "respond_nullify", "play": False, "card_id": -1},
        "await_peach": {"type": "respond_peach", "play": False, "card_id": -1},
        "await_borrow_sword": {"type": "respond_borrow_sword", "card_id": -1},
        "await_pick_card": {"type": "respond_pick_card", "card_id": -1},
        "await_axe_discard": {"type": "respond_axe_discard", "card_ids": []},
        "await_weapon_choice": {"type": "respond_weapon_choice", "accept": False},
        "await_fanjian": {"type": "respond_fanjian", "suit": ""},
        "await_harvest": {"type": "respond_harvest", "card_id": -1},
    }
    return mapping.get(ptype, {"type": "end_turn"})

def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


async def send(ws, payload: dict):
    await ws.send(json.dumps(payload))


async def collect(ws, out: list, key: str = ""):
    """一条连接配一个收集器：全房广播很密，主流程再 recv 就和它抢消息了。"""
    why = "对面关了迭代器"
    try:
        async for raw in ws:
            out.append(json.loads(raw))
    except BaseException as e:  # noqa: BLE001  连接关闭即收工
        why = repr(e)
        raise
    finally:
        ## 连接是被谁关的、为什么关，先留这一行：测试卡住时从它往下看。
        print("[test] %s 的连接结束：%s / state=%s code=%s reason=%s"
              % (key or "?", why, getattr(ws, "state", "?"),
                 getattr(ws, "close_code", "?"), getattr(ws, "close_reason", "?")))


async def until_seen(out: list, pred, what: str, tries: int = 3000):
    for _ in range(tries):
        for msg in out:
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


async def until_after(out: list, n0: int, pred, what: str, tries: int = 3000):
    """只认 n0 之后到达的消息：前面可能已经躺着同类型的旧包（比如上一次驳回）。"""
    for _ in range(tries):
        for msg in out[n0:]:
            if pred(msg):
                return msg
        await asyncio.sleep(0.02)
    raise AssertionError(f"等 {what} 没等到")


async def ask_rooms(ws, out: list, room_name: str) -> dict:
    """发一次 get_rooms，取回指定房间那一行（只看这次请求之后的回包）。"""
    n0 = len(out)
    await send(ws, {"type": "get_rooms"})
    for _ in range(3000):
        for msg in out[n0:]:
            if msg.get("type") == "room_list":
                for r in msg.get("rooms", []):
                    if r.get("room_name") == room_name:
                        return r
        await asyncio.sleep(0.02)
    raise AssertionError(f"房间列表里没有 {room_name}")


def latest_state(out: list) -> dict:
    for msg in reversed(out):
        if msg.get("type") == "game_state":
            return msg.get("data") or {}
    return {}


def log_of(room) -> list[str]:
    """宿主那份共享包里的桌面日志（只留最后 20 行，够用：这里只看有没有新行）。"""
    return [str(line) for line in (room.hstate.get("game_log") or [])]


def seat_of(state: dict, pid: str) -> dict:
    for p in state.get("players") or []:
        if p.get("player_id") == pid:
            return p
    return {}


async def drive_until(room, host_ws, pred, what: str, tries: int = 3000):
    """替房主把回合一路推下去（轮到他就把牌打完、弃够、结束），直到 pred 成立。

    房主这条连接是测试里唯一不动手的人，桌上的机器人和 AI 代打的座位都要靠
    别人轮完才轮到，所以这里当个「按【结束回合】的脚手架」。
    轮次和阶段读共享包，弃哪几张读房主自己那份逐人包——别人的手牌看不见。
    """
    for tick in range(tries):
        if pred():
            return
        eng = room.hstate
        if eng.get("phase") != "playing":
            raise AssertionError(f"牌局已经结束，等 {what} 失败")
        if eng.get("current_player_id") == room.host_id and tick % 8 == 0:
            mine = seat_of(room.state_for(room.host_id), room.host_id)
            if eng.get("turn_phase") == "弃牌阶段" and mine:
                over = [c["card_id"] for c in (mine.get("hand_cards") or [])]
                over = over[int(mine.get("hand_limit", 0)):]
                if over:
                    await send(host_ws, {"type": "discard", "card_ids": over})
                else:
                    await send(host_ws, {"type": "end_turn"})
            elif eng.get("turn_phase") == "出牌阶段":
                await send(host_ws, {"type": "end_turn"})
        await asyncio.sleep(0.05)
    raise AssertionError(f"等 {what} 超时")


async def main():
    random.seed(SEED)  # 选将牌面的发牌跟着这颗种子；牌堆由宿主摇，管不到它
    port = int(uuid.uuid4().hex[:4], 16) % 20000 + 30000
    ## 托管给 15 秒：房主这条连接由 drive_until 代打，偶尔撞上要答话的时刻
    ## 也得有人替他收场，不然整桌停在空位上等一分钟。
    log = os.path.join(HERE, "_spectate_host.log")
    srv = GameServer(port=port, human_timeout=15,
                     host_port=default_port(8977), host_log=log)
    await srv.start_host()
    ws_server = await websockets.serve(srv.handle_client, "127.0.0.1", port)
    uri = f"ws://127.0.0.1:{port}"
    room_name = f"观战房{uuid.uuid4().hex[:4]}"
    full_name = f"满座房{uuid.uuid4().hex[:4]}"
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

        # ---- A 房开局：房主 + 访客 + 两个机器人
        await send(host, {"type": "create_room", "name": room_name, "player_name": "房主"})
        created = await until_seen(seen["host"], lambda m: m["type"] == "room_created",
                                   "room_created")
        pid = created["player_id"]
        room = srv.rooms[created["room_id"]]
        await send(host, {"type": "select_hero", "hero_name": created["hero_choices"][0]})
        await send(host, {"type": "set_ready"})
        await until_true(lambda: pid in room.player_heroes and pid in room.ready_players,
                         "房主选将并准备")

        await send(guest, {"type": "join_room", "room_name": room_name,
                           "player_name": "访客"})
        joined = await until_seen(seen["guest"], lambda m: m["type"] == "room_joined",
                                  "room_joined")
        gid = joined["player_id"]
        guest_hero = joined["hero_choices"][0]
        await send(guest, {"type": "select_hero", "hero_name": guest_hero})
        await send(guest, {"type": "set_ready"})
        await until_true(lambda: gid in room.player_heroes and gid in room.ready_players,
                         "访客选将并准备")

        for _ in range(2):
            await send(host, {"type": "add_bot"})
        await until_true(lambda: len([p for p in room.clients if p.startswith("bot_")]) == 2,
                         "两个机器人进桌")

        info = await ask_rooms(host, seen["host"], room_name)
        check(info["status"] == "可加入" and info["joinable"] is True,
              "等人中的房间写着「可加入」：%s" % info["status"])
        check(info["seats"] == 4 and info["seat_cap"] == 8,
              "身份局座位数读成 4/8：%s/%s" % (info["seats"], info["seat_cap"]))
        check(info["watchable"] is False and info["in_game"] is False,
              "没开局就谈不上可观战")

        await send(host, {"type": "start_game"})
        await until_true(lambda: room.phase == "playing", "开局")

        info = await ask_rooms(host, seen["host"], room_name)
        check(info["status"] == "对局中 · 可观战" and info["watchable"] is True,
              "开桌之后写着「对局中 · 可观战」：%s" % info["status"])
        check(info["joinable"] is False, "对局中不能再塞人上桌")

        # ---- B 房：2V2 只有四把椅子，坐满了就该挡在门外
        other = await open_sock("other")
        await send(other, {"type": "create_room", "name": full_name, "player_name": "店长"})
        await until_seen(seen["other"], lambda m: m["type"] == "room_created", "B 房建房")
        broom = next(r for r in srv.rooms.values() if r.room_name == full_name)
        await send(other, {"type": "set_mode", "mode": "team_open"})
        await until_true(lambda: broom.mode == "team_open", "B 房切到 2V2 明牌")
        for _ in range(3):
            await send(other, {"type": "add_bot"})
        await until_true(lambda: len(broom.clients) >= 4, "B 房坐满四个座位")

        binfo = await ask_rooms(other, seen["other"], full_name)
        check(binfo["seat_cap"] == 4, "2V2 的椅子就四把：%s" % binfo["seat_cap"])
        check(binfo["joinable"] is False and binfo["status"] == "座位满了",
              "坐满的房间写着「座位满了」：%s" % binfo["status"])

        stranger = await open_sock("stranger")
        await send(stranger, {"type": "join_room", "room_name": full_name,
                              "player_name": "挤桌的"})
        refused = await until_seen(seen["stranger"], lambda m: m["type"] == "error",
                                   "满座驳回")
        check("坐满" in str(refused.get("message", "")),
              "满座驳回说得出原因：%s" % refused.get("message"))
        check(not any(ws is stranger for ws in broom.clients.values()),
              "被挡在外面的没进房间")

        # ---- 访客中途退出：座位留着，改由 AI 代打
        log_before = log_of(room)
        await guest.close()
        await until_true(lambda: gid in room.ai_controlled, "退出即挂到 AI 名下")
        gone = await until_seen(seen["host"], lambda m: m["type"] == "player_disconnected"
                                and m.get("player_id") == gid, "player_disconnected")
        check("AI" in str(gone.get("text", "")),
              "退出提示写明交给 AI 代打：%s" % gone.get("text"))
        check(gid in room.seats and bool(seat_of(room.hstate, gid)),
              "人走了座位还在桌上，没被踢出去")
        check(gid not in room.clients, "掉线的座位不再持有连接")
        check(gone.get("ai_controlled") == [gid], "广播点名哪些座位由 AI 代打")

        ## 状态包在 player_disconnected 之后才发（broadcast_game_state 排在最后），
        ## 直接取「最后一条 game_state」会读到托管前那一帧，所以盯着带标记的那条等。
        state = (await until_seen(seen["host"],
                                  lambda m: m["type"] == "game_state"
                                  and m.get("data", {}).get("ai_controlled") == [gid],
                                  "标着 AI 托管的桌面包")).get("data") or {}
        tagged = {p.get("player_id"): p.get("ai_controlled") for p in state.get("players", [])}
        check(state.get("ai_controlled") == [gid] and tagged.get(gid) is True,
              "桌面包里这个座位标着 AI 托管：%s" % state.get("ai_controlled"))
        listed = await ask_rooms(host, seen["host"], room_name)
        check(listed.get("takeover") == [gid] and listed.get("spectators") == 0,
              "房间列表也带着可接管的座位：%s" % listed.get("takeover"))

        # ---- AI 接着打：轮到那把椅子时它自己出牌、自己结束回合
        ## 两条线索任选其一：宿主那份日志里冒出一行「访客 … 的回合结束」，
        ## 或者亲眼看着 current_player_id 走到这把椅子上、又被它走过去。
        touched = set()

        def ai_finished() -> bool:
            cur = str(room.hstate.get("current_player_id", ""))
            if cur == gid:
                touched.add(gid)
            elif cur and gid in touched:
                return True
            return any("访客" in line and "的回合结束" in line and line not in log_before
                       for line in log_of(room))

        await drive_until(room, host, ai_finished, "AI 把访客那一轮打完")
        ## 托管到点替人操作是宿主的事，那边没有「看门狗」这条报文可看；
        ## 能看的是这一轮打完，那把椅子还是原主、还挂在 AI 名下。
        stayed = seat_of(room.hstate, gid)
        check(gid in room.ai_controlled and stayed.get("hero_name") == guest_hero,
              "那一轮打完座位没变：%s 仍在 AI 名下（武将是 %s）"
              % (gid, stayed.get("hero_name")))

        # ---- 对局中进来的人：给一张观战席
        spec = await open_sock("spec")
        await send(spec, {"type": "join_room", "room_name": room_name,
                          "player_name": "围观的"})
        watched = await until_seen(seen["spec"], lambda m: m["type"] == "room_joined",
                                   "观战的 room_joined")
        sid = watched["player_id"]
        check(watched.get("spectating") is True, "回包写明这是观战，不是上桌")
        check(str(sid).startswith("spec_"), "观战席的编号和座位分开：%s" % sid)
        check(not watched.get("hero_choices") and watched.get("rerolls_left") == 0
              and watched.get("token") == "", "观战的不发牌面、也不给重连凭证")
        check(watched.get("takeover") == [gid], "观战面板拿到可接管的座位")
        check(sid in room.spectators and sid not in room.clients, "观战的只记在观战席上")
        check((await ask_rooms(host, seen["host"], room_name))["spectators"] == 1,
              "房间列表上的观战人数跟着走")
        await until_seen(seen["spec"], lambda m: m["type"] == "game_state",
                         "观战的补一份桌面快照")
        check(latest_state(seen["spec"]).get("ai_controlled") == [gid],
              "快照里也带着 AI 托管标记")
        check(not any(m.get("type") == "your_state" for m in seen["spec"]),
              "观战的没有逐人包：他那把椅子上还没有主人")

        await send(spec, {"type": "play_card", "card_id": "随便一张", "targets": [pid]})
        no_play = await until_seen(seen["spec"], lambda m: m["type"] == "error",
                                   "观战出牌被挡")
        check("观战" in str(no_play.get("message", "")),
              "挡的时候说清楚为什么：%s" % no_play.get("message"))

        # ---- 观战的手只能放着：房间页那排按钮、暂停，都不该替他生效
        for banned, payload in (
                ("准备", {"type": "set_ready"}),
                ("选将", {"type": "select_hero", "hero_name": list(HEROES)[0]}),
                ("开桌", {"type": "start_game"}),
                ("发起暂停", {"type": "pause_request"}),
        ):
            n0 = len(seen["spec"])
            await send(spec, payload)
            block = await until_after(seen["spec"], n0, lambda m: m["type"] == "error",
                                      "%s 被挡" % banned)
            check("观战" in str(block.get("message", "")),
                  "挡%s时说清是观战席：%s" % (banned, block.get("message")))
        check(sid not in room.ready_players and sid not in room.player_heroes
              and room.phase == "playing" and not room.paused,
              "被挡下的那几样没在房间里留下痕迹")

        ## 暂停那三道（发起/表态/继续）都靠这把尺子量：观战席、机器人、
        ## 已经掉线的座位、压根不在房里的人，一个都不该按得动。
        gate = Room("r-gate", "空房", "x")
        gate.clients["x"] = object()
        gate.clients["bot_1"] = object()
        check(srv._may_pause(gate, "x") and not srv._may_pause(gate, "bot_1")
              and not srv._may_pause(gate, "spec_1") and not srv._may_pause(gate, "ghost"),
              "暂停只归在线的真人座位")
        gate.disconnected["x"] = time.time()
        check(not srv._may_pause(gate, "x"), "掉线的真人也算不在座")

        # ---- 公屏上认得出谁是看客：观战的能说话，但名字得写明「观众」
        n0 = len(seen["host"])
        await send(spec, {"type": "chat", "text": "这局打得漂亮"})
        line = await until_after(seen["host"], n0,
                                 lambda m: m.get("type") == "chat"
                                 and m.get("player_id") == sid, "观众的发言")
        check(line.get("name") == "观众·围观的",
              "观众说话带着身份前缀，别和桌上的人混成一团：%s" % line.get("name"))

        # ---- 观战的人自己离开：观战席摘掉，公屏跟着报数
        spec2 = await open_sock("spec2")
        await send(spec2, {"type": "join_room", "room_name": room_name,
                           "player_name": "第二观众"})
        sid2 = (await until_seen(seen["spec2"], lambda m: m["type"] == "room_joined",
                                 "第二个观战的"))["player_id"]
        await until_seen(seen["host"], lambda m: m["type"] == "spectator_joined"
                         and m.get("count") == 2, "两人观战的广播")
        await spec2.close()
        await until_true(lambda: sid2 not in room.spectators, "第二个观战的被摘掉")
        await until_seen(seen["host"], lambda m: m["type"] == "spectator_left"
                         and m.get("player_id") == sid2, "spectator_left")
        check(sid2 not in srv.player_room and sid2 not in srv.player_ws,
              "离开的观战不再挂在登记表上")

        # ---- 接管：先挡掉不该接的，再让观战的坐上那把 AI 椅子
        n0 = len(seen["spec"])
        await send(spec, {"type": "take_over", "seat": pid})
        wrong = await until_after(seen["spec"], n0, lambda m: m["type"] == "error",
                                  "接管活人被挡")
        check("接不了管" in str(wrong.get("message", "")),
              "别人的座位接不了：%s" % wrong.get("message"))

        await send(spec, {"type": "take_over", "seat": gid})
        took = await until_seen(seen["spec"], lambda m: m["type"] == "took_over", "took_over")
        check(took.get("player_id") == gid and took.get("token"),
              "接管后拿到的就是那个座位：%s" % took.get("player_id"))
        check(took.get("hero_name") == guest_hero,
              "武将跟着座位一起接手：%s" % took.get("hero_name"))
        ## 客户端拿不到服务器那侧的 socket 对象，只能验「登记一致」：
        ## 座位连的那条连接，反查回来必须就是这个座位号。
        seat_ws = room.clients.get(gid)
        check(seat_ws is not None and seat_ws is srv.player_ws.get(gid)
              and srv._find_player_by_ws(seat_ws) == gid
              and sid not in room.spectators and sid not in srv.player_ws,
              "观战席摘掉，那条连接整个改挂到座位上")
        check(gid not in room.ai_controlled, "接管之后 AI 就撒手了")
        check(room.client_names.get(gid) == "围观的",
              "座位上的名字改成接管的人：%s" % room.client_names.get(gid))
        takeover_msg = await until_seen(seen["host"], lambda m: m["type"] == "player_took_over"
                                        and m.get("player_id") == gid, "接管广播")
        check("接管" in str(takeover_msg.get("text", "")),
              "公屏看得见是谁接的管：%s" % takeover_msg.get("text"))
        own = await until_seen(seen["spec"], lambda m: m["type"] == "your_state",
                               "接管后收到逐人包")
        ## 逐人包只把「自己那把椅子」的手牌写出来（别的座位只有 hand_count），
        ## 所以这里认的是键在不在，不是有没有牌。
        mine = seat_of(own.get("data") or {}, gid)
        check("hand_cards" in mine, "逐人包带着这个座位的手牌：%s"
              % str(sorted(mine.keys())[:6]))
        check(seat_of(own.get("data") or {}, gid).get("name") == "围观的",
              "宿主那边也叫这个名字：%s" % mine.get("name"))

        # ---- 新主人能真的出手：轮到他就自己结束回合
        # 只等 current_player_id 不够——引擎可能正好卡在「等别人应牌」这类
        # 不允许结束回合的状态，所以发到成功为止，别拿一次回包赌。
        await drive_until(room, host,
                          lambda: room.hstate.get("current_player_id") == gid,
                          "轮到接管者的回合")
        ok = False
        detail = "没有回包"
        for _ in range(120):
            ## 接管之后可能刚好撞上「等他应牌」：先按待响应类型回一个最保守的，
            ## 下一轮再结束回合。只发 end_turn 的话引擎会一直回「请先处理当前待响应的操作」。
            pa = room.hstate.get("pending_action", {}) or {}
            ptype = str(pa.get("type", ""))
            n0 = len(seen["spec"])
            await send(spec, _pass_message(ptype) if ptype and ptype != "await_play"
                       else {"type": "end_turn"})
            got: list = []
            for _ in range(500):
                got = [m for m in seen["spec"][n0:]
                       if m.get("type") in ("action_result", "error")]
                if got:
                    break
                await asyncio.sleep(0.02)
            data = (got[0].get("data") or {}) if got else {}
            detail = data.get("message") or (got[0].get("message") if got else "") or "没有回包"
            if data.get("success"):
                ok = True
                break
            await asyncio.sleep(0.2)
        check(ok, "服务器认这个座位现在是真人操作的：%s" % detail)

        # ---- 他也走了：座位再次交给 AI；回大厅时这把椅子才请出去
        await spec.close()
        await until_true(lambda: gid in room.ai_controlled, "二次退出再次托管")
        await srv._reset_to_lobby(room)
        check(gid not in room.seats and gid not in room.client_names,
              "回大厅后，中途退出的人不再占座")
        check(gid not in room.ai_controlled and gid not in room.tokens,
              "托管名单和重连凭证一起清干净")
        check(room.player_count == 3, "桌上只剩房主和两个机器人：%s" % room.player_count)
        left = await until_seen(seen["host"], lambda m: m["type"] == "player_left"
                                and m.get("player_id") == gid, "请出座位的广播")
        check("中途退出" in str(left.get("text", "")),
              "请出去也说明原因：%s" % left.get("text"))
        check(room.phase == "waiting", "回大厅之后重新等人开局")
        again = await ask_rooms(host, seen["host"], room_name)
        check(again["status"] == "可加入" and again["seats"] == 3 and again["takeover"] == [],
              "新一局的房间信息回到「可加入」：%s %s/%s"
              % (again["status"], again["seats"], again["seat_cap"]))
        fresh = await until_seen(seen["host"], lambda m: m["type"] == "hero_choices"
                                 and len(m.get("choices") or []) == 3, "新一局的牌面")
        check(all(n in HEROES for n in fresh["choices"])
              and fresh.get("rerolls_left") == HERO_REROLLS_MAX,
              "新一局照常发三张牌面：%s" % fresh["choices"])

        await host.close()
    finally:
        for ws in socks:
            try:
                await ws.close()
            except BaseException:  # noqa: BLE001
                pass
        ## 收尾不能一刀砍：正在跑的 handler 手上还压着宿主的回话，
        ## 取消它只会多一行「connection handler failed」的假案。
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
