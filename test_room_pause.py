"""
山鸡杀 - 房间暂停投票测试（headless，不开 socket）

暂停的规矩：只有还在线的真人要点头，全票才挂起牌局；机器人跟着人类停手，
掉线的人投不出票，不能把他算进分母把暂停永远卡住。

规则算在引擎宿主那一侧，这一份测的是服务器这半边：谁有票、票数怎么广播出去、
暂停时倒计时怎么擦掉、恢复时怎么重新催，以及「停这张桌」有没有真的通知宿主。
宿主那头收到 paused 之后确实不推进、不代打，由 test_engine_host.py 盯着。

运行：python -X utf8 test_room_pause.py
"""

import asyncio
import copy
import json

import server as server_mod
from host_stub import BOTS, FakeHost, FakeWs, table
from server import GameServer, Room

## 武将名单平时由宿主报回来（start_host 里填进 server.HEROES），
## 这份自检不起宿主进程，回大厅重分发牌面那段照样要名字，就先塞几个。
if not server_mod.HEROES:
    server_mod.HEROES[:] = ["张飞", "关羽", "刘备", "吕布", "貂蝉", "周瑜"]

FAILS: list[str] = []


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


def mk_room(humans: int = 1):
    """人类座位要挂在 room.clients 上才算「在线」，机器人只坐在宿主那张桌上。"""
    srv = GameServer(port=0)
    srv.engine_host = FakeHost()
    room = Room("r1", "暂停房", "me")
    srv.rooms[room.room_id] = room
    pids = ["me"] + ["me%d" % i for i in range(1, humans)]
    for pid in pids:
        room.clients[pid] = FakeWs()
        room.client_names[pid] = pid
        srv.player_room[pid] = room.room_id
        srv.player_ws[pid] = room.clients[pid]
    seats = pids + BOTS[:max(0, 4 - humans)]
    srv.engine_host.add_table(room.room_id, table(seats))
    room.hstate = copy.deepcopy(srv.engine_host.tables[room.room_id])
    return srv, room


async def set_turn(srv, room, pid: str, phase: str = "出牌阶段",
                   pending: dict | None = None):
    """把「轮到谁、桌上挂着什么询问」摆好，再走一遍真实的取包路子。"""
    t = srv.engine_host.tables[room.room_id]
    t["current_player_id"] = pid
    t["turn_phase"] = phase
    t["pending_action"] = pending or {}
    await room.sync_from_host(srv)


def sent_types(room, pid: str) -> list[str]:
    return [json.loads(s)["type"] for s in room.clients[pid].sent]


def last_your_state(room, pid: str) -> dict:
    mine = [json.loads(s) for s in room.clients[pid].sent]
    return [m for m in mine if m["type"] == "your_state"][-1]["data"]


async def drain():
    """让已经排上的收尾任务跑完，别留一堆 pending task 的警告。"""
    for _ in range(3):
        await asyncio.sleep(0)


# ---------------------------------------------------------------- 用例

async def test_only_online_humans_vote():
    srv, room = mk_room(2)
    voters = srv._pause_voters(room)
    check(sorted(voters) == ["me", "me1"], "在线真人才有票：%s" % voters)
    check(all(not p.startswith("bot_") for p in voters), "机器人不投票，跟着人类停手")

    room.disconnected["me1"] = 0.0
    check(srv._pause_voters(room) == ["me"], "掉线的玩家不算分母，否则暂停永远通不过")
    room.disconnected.pop("me1")


async def test_only_seated_humans_may_act():
    """观战席收得到每一条暂停广播，但那不是他的桌子：不能发起、不能投票、不能否决。"""
    srv, room = mk_room(2)
    room.spectators["watch"] = FakeWs()
    check(srv._may_pause(room, "me"), "坐着的真人可以表态")
    check(not srv._may_pause(room, "watch"), "观战席没有投票权")
    check(not srv._may_pause(room, "bot_0"), "机器人不投票")
    room.disconnected["me1"] = 0.0
    check(not srv._may_pause(room, "me1"), "掉线的人这一轮不用等他")


async def test_unanimous_vote_pauses():
    srv, room = mk_room(2)
    room.pause_proposer = "me"
    room.pause_votes = {"me": True}
    check(not srv._all_agreed(room), "一个人同意还不算全房通过")

    state = srv._pause_state(room)
    check(state["waiting"] == ["me1"], "还欠谁一票要发给客户端提示")
    check(state["voted"] == 1 and state["total"] == 2, "票数写进 pause_state：%s" % state)
    check(state["proposer_name"] == "me", "发起人的名字带给提示用")

    room.pause_votes["me1"] = True
    check(srv._all_agreed(room), "最后一票到位就暂停")

    room.pause_votes["me1"] = False
    check(not srv._all_agreed(room), "有人反对就不算通过")
    srv._clear_pause_vote(room)
    check(room.pause_proposer == "" and room.pause_votes == {}, "否决后清空这一轮投票")


async def test_single_human_room_pauses_alone():
    """人机房：只有房主一个真人，他自己点暂停就该立刻停。"""
    srv, room = mk_room(1)
    room.pause_proposer = "me"
    room.pause_votes = {"me": True}
    check(srv._all_agreed(room), "全桌只有一个真人，他一同意就暂停")


async def test_pause_tells_host_and_clears_countdown():
    """暂停落地做两件事：告诉宿主停这张桌，并把这边的倒计时擦掉。"""
    srv, room = mk_room(1)
    await set_turn(srv, room, "me")
    check(room.pending_timeout.get("player_id") == "me",
          "该答话时挂着倒计时：%s" % room.pending_timeout)
    check(room.pending_timeout.get("seconds") == room.prompt_seconds,
          "在线真人按房间设的秒数催（%s）" % room.prompt_seconds)

    await srv._set_paused(room, True)
    check(room.paused, "房间自己记着已暂停")
    check(srv.engine_host.sent("paused") == [{"room": "r1", "on": True}],
          "停桌这件事发给了宿主：%s" % srv.engine_host.sent("paused"))
    check(room.pending_timeout == {}, "暂停期间没有倒计时可显示")

    ## 恢复：宿主那边重新推进，这边的倒计时按同一份待办重新亮起来
    srv.engine_host.calls.clear()
    await srv._set_paused(room, False)
    check(room.pending_timeout.get("player_id") == "me", "恢复后接着催该答话的人")
    check(srv.engine_host.sent("paused") == [{"room": "r1", "on": False}],
          "恢复也通知了宿主")


async def test_ai_seats_are_not_nagged():
    """人机椅子和已托管的座位用不着催：宿主自己会动，倒计时挂上去只会骗人。"""
    srv, room = mk_room(1)
    await set_turn(srv, room, "bot_0")
    check(room.pending_timeout == {}, "轮到人机时不催任何人：%s" % room.pending_timeout)

    room.ai_controlled.add("me")
    await set_turn(srv, room, "me")
    check(room.pending_timeout == {}, "座位已交给 AI 代打就不再催他")
    room.ai_controlled.clear()

    await set_turn(srv, room, "me", phase="判定阶段")
    check(room.pending_timeout == {}, "没有悬挂询问又不是出牌/弃牌，不用催")


async def test_pause_state_reaches_every_client():
    """投票进度是广播出去的：谁还没表态，客户端得自己知道。"""
    srv, room = mk_room(2)
    room.pause_proposer = "me"
    room.pause_votes = {"me": True}
    await srv._publish_pause(room)
    for pid in ["me", "me1"]:
        last = json.loads(room.clients[pid].sent[-1])
        check(last["type"] == "pause_state", "%s 收到 pause_state" % pid)
        check(last["waiting"] == ["me1"], "%s 看到的欠票名单：%s" % (pid, last["waiting"]))
        check(last["voted"] == 1 and last["total"] == 2, "%s 看到的票数 1/2" % pid)
        check(last["paused"] is False, "还没全票，不能提前显示已暂停")


async def test_your_state_carries_pause():
    """重连只拿到 your_state，暂停状态必须挂在上面。"""
    srv, room = mk_room(1)
    await set_turn(srv, room, "me")
    await srv._set_paused(room, True)
    room.pause_proposer = "me"
    await room.broadcast_game_state(srv)
    mine = sent_types(room, "me")
    ys = last_your_state(room, "me")
    check(ys["paused"] is True, "your_state 里带着 paused")
    check(ys["pause_proposer"] == "me", "your_state 里带着发起人")
    check("prompt_timeout" not in mine, "暂停时不发倒计时提示")


async def test_pending_vote_reaches_reconnect():
    """投票进行中断线又回来：欠的那一票得跟着 your_state 一起回来，
    不然这个人看不见按钮，这轮暂停永远差他一票。"""
    srv, room = mk_room(2)
    room.pause_proposer = "me"
    room.pause_votes = {"me": True}
    await room.broadcast_game_state(srv)
    for pid in ["me", "me1"]:
        vote = last_your_state(room, pid).get("pause_vote") or {}
        check(vote.get("waiting") == ["me1"], "%s 的 your_state 带着欠票名单" % pid)
        check(vote.get("voted") == 1 and vote.get("total") == 2, "%s 看到 1/2 票" % pid)
        check("type" not in vote, "并进来的投票包不该再带自己的 type")

    room.paused = True
    await room.broadcast_game_state(srv)
    check("pause_vote" not in last_your_state(room, "me1"), "已经全票暂停了就没有票要投")


async def test_resume_rearms_prompt_hint():
    """点继续之后，状态广播要把倒计时重新发给客户端，否则屏幕上永远停着「已暂停」。"""
    srv, room = mk_room(1)
    await set_turn(srv, room, "me")
    await srv._set_paused(room, True)
    await room.broadcast_game_state(srv)
    check(len([t for t in sent_types(room, "me") if t == "prompt_timeout"]) == 0,
          "暂停中的广播不带倒计时")

    await srv._set_paused(room, False)
    await room.broadcast_game_state(srv)
    check(room.pending_timeout.get("player_id") == "me", "恢复后重新算出催谁")
    hints = [json.loads(s) for s in room.clients["me"].sent if '"prompt_timeout"' in s]
    check(len(hints) == 1, "恢复后把倒计时重新发给客户端：%s" % hints)
    check(hints[0]["seconds"] == room.prompt_seconds, "发的秒数就是房间设的那个数")


async def test_lobby_and_reset_clear_pause():
    srv, room = mk_room(1)
    check(room.info()["paused"] is False, "房间信息带着暂停状态，大厅里看得见")
    room.paused = True
    room.pause_proposer = "me"
    room.pause_votes = {"me": True}
    check(room.info()["paused"] is True, "暂停中的房间在列表里标出来")
    await srv._reset_to_lobby(room)
    check(not room.paused and room.pause_proposer == "", "回大厅时代暂停状态清干净")
    check(room.pending_timeout == {}, "回大厅时倒计时也清了")
    ## 「确实不在牌局里」这一条归宿主管：服务器能做的是把重开这道命令送到。
    check("reset" in srv.engine_host.op_names(), "重开这张桌发给了宿主")
    await drain()


async def main():
    for fn in [test_only_online_humans_vote, test_only_seated_humans_may_act,
               test_unanimous_vote_pauses,
               test_single_human_room_pauses_alone,
               test_pause_tells_host_and_clears_countdown,
               test_ai_seats_are_not_nagged,
               test_pause_state_reaches_every_client,
               test_your_state_carries_pause,
               test_pending_vote_reaches_reconnect,
               test_resume_rearms_prompt_hint,
               test_lobby_and_reset_clear_pause]:
        print("\n---", fn.__name__)
        try:
            await fn()
        except Exception as exc:
            print("FAIL:", fn.__name__, "raised", repr(exc))
            FAILS.append(f"{fn.__name__} raised {exc!r}")
        await drain()

    print("\n==== %d failures ====" % len(FAILS))
    for f in FAILS:
        print("  -", f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
