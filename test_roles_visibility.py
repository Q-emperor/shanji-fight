"""
山鸡杀 - 联机身份可见性测试（headless，不开 socket）

规矩：桌上多一个真人，就等于多一个人知道旁边那位是忠臣，所以身份局两个真人以上
才把别人的身份藏起来；纯人机房照旧明牌，那是给新人认路的。
人机（bot_ 开头）那几把椅子的身份照旧亮着：它读的是引擎本体，看得见全桌的牌，
按住只是让玩家多一条永远推不出来的死信息。掉线后交给 AI 代打的椅子不算人机——
那还是真人的椅子，等他回来不该发现身份已经写在桌上。
2V2 按队分：队友之间没什么好瞒的，对面的身份无论桌上几个真人都按住——
「对面谁是主公」本来就是这一局里最值钱的一条信息，人机坐对面也一样。
藏的时候两份状态包一起藏：逐人的 your_state 留住自己那一格，
共享的 game_state 连自己那一格也一起盖住——反正每人都会收到自己的那一份。

身份是宿主算的，这一份测的是服务器转发时按没按住：桌子摆成什么样由 host_stub 说了算。

运行：python -X utf8 test_roles_visibility.py
"""

import asyncio
import copy
import json

from host_stub import BOTS, FakeHost, FakeWs, table
from server import GameServer, Room

FAILS: list[str] = []


def check(cond: bool, label: str):
    print("PASS:" if cond else "FAIL:", label)
    if not cond:
        FAILS.append(label)


def mk_room(humans: int = 2, brawl: bool = False, team: bool = False):
    """四个人上桌：前 humans 个是真人（挂在 room.clients 上），其余是人机椅子。"""
    srv = GameServer(port=0)
    srv.engine_host = FakeHost()
    room = Room("r1", "身份房", "me")
    srv.rooms[room.room_id] = room
    seats = []
    for i in range(4):
        pid = "me" if i == 0 else ("me%d" % i if i < humans else BOTS[i - humans])
        seats.append(pid)
        srv.player_room[pid] = room.room_id
        if not pid.startswith("bot_"):
            room.clients[pid] = FakeWs()
            room.client_names[pid] = pid
            srv.player_ws[pid] = room.clients[pid]
    teams = {pid: i % 2 for i, pid in enumerate(seats)} if team else {}
    pkg = srv.engine_host.add_table(room.room_id, table(
        seats, brawl=brawl, team_mode=team, teams=teams))
    room.hstate = copy.deepcopy(pkg)
    return srv, room


def pkg_of(srv, room) -> dict:
    """桌上未经打码的那一份：宿主的原话，断言拿它当标准答案。"""
    return srv.engine_host.tables[room.room_id]


def your_state(viewer: str, room) -> dict:
    """从 FakeWs 里捞最后一条发给这个座位的 your_state。"""
    for raw in reversed(room.clients[viewer].sent):
        msg = json.loads(raw)
        if msg.get("type") == "your_state":
            return msg["data"]
    return {}


def shared_state(viewer: str, room) -> dict:
    """捞最后一条共享的 game_state：那是全桌同读、谁都能翻的一份。"""
    for raw in reversed(room.clients[viewer].sent):
        msg = json.loads(raw)
        if msg.get("type") == "game_state":
            return msg["data"]
    return {}


def lord_id_of(pkg: dict) -> str:
    """宿主那份原话里的主公座位（身份局只有这一个）。"""
    for p in pkg.get("players", []):
        if p.get("role") == "主公":
            return p.get("player_id", "")
    return ""


def roles_of(state: dict) -> dict:
    return {p["player_id"]: p.get("role") for p in state.get("players", [])}


def logged(srv) -> list[str]:
    """服务器往宿主公屏里写过的每一行。"""
    return [kw["text"] for kw in srv.engine_host.sent("log")]


def no_delayed_reset(srv, room):
    """终局广播会排一个「稍后回大厅」的任务，这份自检不关心它，先挂起来。"""
    srv._reset_scheduled.add(room.room_id)


async def patch(srv, room, **changes):
    """照原座位重摆这张桌（改生死、改阶段、改出肘次数），再走一遍真实的取包路子。"""
    pkg = pkg_of(srv, room)
    for key, val in changes.items():
        if key in ("alive", "attack_used"):
            field = "is_alive" if key == "alive" else "attack_used"
            for p in pkg["players"]:
                if p["player_id"] in val:
                    p[field] = val[p["player_id"]]
        else:
            pkg[key] = val
    await room.sync_from_host(srv)


def seat_of(pkg: dict, pid: str) -> dict:
    for p in pkg["players"]:
        if p["player_id"] == pid:
            return p
    return {}


# ---------------------------------------------------------------- 用例

async def test_single_human_room_stays_open():
    """只有房主一个真人：没有可泄密的对象，别人的身份照旧明牌。"""
    srv, room = mk_room(1)
    check(not room._roles_secret(), "一个人 + 三个机器人的身份局不保密")
    await room.announce_roles_secret(srv)
    await room.broadcast_game_state(srv)
    roles = roles_of(your_state("me", room))
    check("me" in roles and roles["me"] in ("主公", "忠臣", "反贼", "内奸"),
          "自己的身份看得见：%s" % roles)
    check(all(v for v in roles.values()), "全桌都没有被打上 ??：%s" % roles)
    check(not logged(srv), "不保密就不写提醒日志")


async def test_two_humans_hide_others():
    srv, room = mk_room(2)
    check(room._roles_secret(), "两个真人的身份局对彼此保密")

    real = roles_of(pkg_of(srv, room))
    await room.announce_roles_secret(srv)
    await room.broadcast_game_state(srv)
    mine = roles_of(your_state("me", room))
    theirs = roles_of(your_state("me1", room))

    check(mine["me"] == real["me"], "自己那份不受影响：%s" % mine["me"])
    check(mine["me1"] == "??", "另一个真人的身份藏起来了")
    check(mine["bot_0"] == real["bot_0"] and mine["bot_0"] != "??",
          "人机椅子的身份当场亮着：%s" % mine["bot_0"])
    ## me 这一格是主公：主公永远亮着，所以对面看过来只有「别的真人」被按住。
    check(theirs["me1"] == real["me1"], "对面看自己那格照样亮")
    check(theirs["me"] == "主公", "对面看主公那一格还是亮的")
    check(theirs["bot_0"] == real["bot_0"], "换一个人看，人机照样是明牌")
    check(your_state("me", room).get("roles_secret") is True, "状态包带着保密标记")

    ## 例外只给主公：另开一房坐三个真人，不是主公的那两位照样得被按住，
    ## 才说明这条例外没顺着主公一路扩到全桌。
    srv3, room3 = mk_room(3)
    lord3 = lord_id_of(pkg_of(srv3, room3))
    await room3.announce_roles_secret(srv3)
    await room3.broadcast_game_state(srv3)
    view3 = roles_of(your_state("me", room3))
    others = [pid for pid in ("me1", "me2") if pid != lord3]
    check(bool(others) and all(view3.get(pid) == "??" for pid in others),
          "例外只给主公，别的真人照旧按住：%s" % view3)

    ## 代打的椅子是「真人 + AI 操作」，不是人机：它掉线前那一格身份仍然要按住。
    room.ai_controlled.add("me1")
    await room.broadcast_game_state(srv)
    check(roles_of(your_state("me", room))["me1"] == "??",
          "交给 AI 代打的真人椅子照旧不亮身份")
    room.ai_controlled.discard("me1")


async def test_lord_never_hidden():
    """主公那一格不分人机、不分保密都亮着：他是全桌该集火的火、该护驾的人。"""
    srv, room = mk_room(2)
    pkg = pkg_of(srv, room)
    by_id = {p["player_id"]: p for p in pkg["players"]}
    ## 把主公挪到另一把真人椅子上：让「按住别人」和「亮主公」撞在同一个人身上，
    ## 撞出来的结果才说得清是谁让了谁。
    by_id["me"]["role"] = "反贼"
    by_id["me1"]["role"] = "主公"
    pkg["lord_player_id"] = "me1"
    await room.sync_from_host(srv)
    await room.announce_roles_secret(srv)
    await room.broadcast_game_state(srv)
    mine = roles_of(your_state("me", room))
    theirs = roles_of(your_state("me1", room))
    check(mine["me1"] == "主公", "主公坐的是真人的椅子也照样亮着：%s" % mine)
    check(theirs["me"] == "??", "不是主公的真人照旧按住：%s" % theirs)
    check(roles_of(shared_state("me", room)).get("me1") == "主公",
          "共享包里主公那一格没被抹")


async def test_dead_and_finished_reveal():
    srv, room = mk_room(2)
    real = roles_of(pkg_of(srv, room))
    await room.broadcast_game_state(srv)
    ## 拿真人椅子试：人机本来就亮着，用它证明不了「阵亡才翻面」这条规矩。
    await patch(srv, room, alive={"me1": False})
    await room.broadcast_game_state(srv)
    mine = roles_of(your_state("me", room))
    check(mine["me1"] == real["me1"], "阵亡本来就要翻面公示：%s" % mine["me1"])

    no_delayed_reset(srv, room)
    await patch(srv, room, phase="finished", turn_phase=None)
    await room.broadcast_game_state(srv)
    after = roles_of(your_state("me", room))
    check(all(v and v != "??" for v in after.values()), "打完了不必再藏：%s" % after)
    check(your_state("me", room).get("roles_secret") is False, "终局时保密标记关掉")


async def test_shared_broadcast_is_masked_too():
    """共享的 game_state 是全桌同读的一份，抓一次包就能翻出所有人的身份，
    所以它盖得要比 your_state 更狠：连「自己」那一格也一起盖住，
    自己的真身份只从逐人发的 your_state 里拿。"""
    srv, room = mk_room(2)
    real = roles_of(pkg_of(srv, room))
    await room.broadcast_game_state(srv)
    shared = roles_of(shared_state("me", room))
    humans = [pid for pid in shared if not pid.startswith("bot_")]
    bots = [pid for pid in shared if pid.startswith("bot_")]
    lord = shared.get("lord_player_id", "") if isinstance(shared.get("lord_player_id"), str) else ""
    masked = [pid for pid in humans if pid != lord_id_of(pkg_of(srv, room))]
    check(all(shared[pid] == "??" for pid in masked),
          "共享包里除了主公，真人一张身份都没有：%s" % shared)
    check(shared.get(lord_id_of(pkg_of(srv, room))) == "主公",
          "主公那一格在共享包里也亮着：%s" % shared)
    check(all(shared[pid] == real[pid] for pid in bots),
          "共享包里人机照旧亮着，反正它自己也看得见：%s" % shared)
    check(shared_state("me", room).get("roles_secret") is True, "共享包也带着保密标记")
    mine = roles_of(your_state("me", room))
    check(mine["me"] == real["me"], "我自己的身份照旧从 your_state 拿")
    players = your_state("me", room)["players"]
    check(all(p.get("is_ready") is not None for p in players),
          "打码没顺手把准备状态一起抹掉")
    ## Godot 端读这份包决定「第二张【肘】还亮不亮」「【蛇矛】按钮露不露」：
    ## 少了本回合出肘次数，联机就只能点下去才知道不行。
    await patch(srv, room, attack_used={"me": 1, "bot_0": 2})
    await room.broadcast_game_state(srv)
    players = your_state("me", room)["players"]
    want = {p["player_id"]: p["attack_used"] for p in pkg_of(srv, room)["players"]}
    packed = {p["player_id"]: p.get("attack_used") for p in players}
    check(packed == want and want["me"] == 1,
          "本回合出肘次数原样送到客户端：%s" % packed)

    await patch(srv, room, alive={"me1": False})
    await room.broadcast_game_state(srv)
    after = roles_of(shared_state("me", room))
    check(after["me1"] == real["me1"], "阵亡的在共享包里也翻开：%s" % after["me1"])
    await patch(srv, room, alive={"me1": True})

    ## 结算面板读的就是这一份共享包，终局要是还盖着，战绩列全变问号。
    no_delayed_reset(srv, room)
    await patch(srv, room, phase="finished", turn_phase=None)
    await room.broadcast_game_state(srv)
    over = roles_of(shared_state("me", room))
    check(all(v and v != "??" for v in over.values()),
          "终局把共享包翻开留给战绩表：%s" % over)

    srv2, room2 = mk_room(1)
    await room2.broadcast_game_state(srv2)
    open_roles = roles_of(shared_state("me", room2))
    check(all(v and v != "??" for v in open_roles.values()),
          "纯人机房共享包照样明牌：%s" % open_roles)


async def test_other_modes_not_affected():
    srv, room = mk_room(2, brawl=True)
    check(not room._roles_secret(), "大乱斗压根没有身份，无所谓保密")
    await room.broadcast_game_state(srv)
    real = roles_of(pkg_of(srv, room))
    check(roles_of(your_state("me", room)) == real, "大乱斗不碰身份：%s" % real)


async def test_team_mode_hides_enemy_only():
    """2V2 按队分：队友翻开，对面按住——谁是主公得自己读出来。"""
    srv, room = mk_room(1, team=True)
    pkg = pkg_of(srv, room)
    seats = list(pkg["seat_order"])
    mine = seat_of(pkg, "me")["team"]
    mate = [pid for pid in seats if pid != "me" and seat_of(pkg, pid)["team"] == mine]
    foes = [pid for pid in seats if seat_of(pkg, pid)["team"] != mine]
    check(mate and foes, "2V2 摆得出队友和对面：队友 %s 对面 %s" % (mate, foes))

    check(room._roles_secret(), "2V2 只有一个真人也按住对面身份")
    await room.announce_roles_secret(srv)
    await room.broadcast_game_state(srv)

    roles = roles_of(your_state("me", room))
    check(roles["me"] in ("主公", "忠臣"), "自己的身份看得见：%s" % roles.get("me"))
    check(all(roles.get(pid) in ("主公", "忠臣") for pid in mate),
          "队友身份照旧翻开，才知道该护谁：%s" % roles)
    check(all(roles.get(pid) == "??" for pid in foes), "对面两位一律 ??：%s" % roles)

    ## 队主公表是绕过 role 的第二扇门：留着它，抓包就能反查出对面主公。
    own = your_state("me", room).get("team_lords") or {}
    check(list(own.keys()) == [str(mine)],
          "逐人包里只剩自己那队的主公记录：%s" % own)
    shared = shared_state("me", room)
    check(not (shared.get("team_lords") or {}), "共享包里主公表整张抹掉")
    check(all(v == "??" for v in roles_of(shared).values()),
          "共享包连队友也一起盖住：%s" % roles_of(shared))

    check("对面" in logged(srv)[-1],
          "开局提醒按 2V2 的说法写：%s" % logged(srv)[-1])

    ## 打下仗来就不必再藏：对面主公阵亡那一刻要当众翻开。
    no_delayed_reset(srv, room)
    await patch(srv, room, phase="finished", turn_phase=None)
    await room.broadcast_game_state(srv)
    over = roles_of(your_state("me", room))
    check(all(v and v != "??" for v in over.values()),
          "终局整桌翻开留给战绩表：%s" % over)


async def test_reminder_written_once():
    srv, room = mk_room(2)
    check(await room.announce_roles_secret(srv), "两个人机混合局判定为保密")
    check(len(logged(srv)) == 1 and "身份牌" in logged(srv)[0],
          "公屏日志里留下一条提醒：%s" % logged(srv))
    ## 提醒只在开局那一次 announce 里写，广播状态时不会跟着反复刷屏。
    await room.broadcast_game_state(srv)
    check(len(logged(srv)) == 1, "广播状态不会再补一条提醒：%s" % logged(srv))

    srv2, room2 = mk_room(1)
    check(not await room2.announce_roles_secret(srv2), "纯人机房不判定为保密")
    check(not logged(srv2), "没保密就没有公屏提醒：%s" % logged(srv2))


async def main():
    tests = [test_single_human_room_stays_open, test_two_humans_hide_others,
             test_shared_broadcast_is_masked_too, test_lord_never_hidden,
             test_dead_and_finished_reveal, test_other_modes_not_affected,
             test_team_mode_hides_enemy_only,
             test_reminder_written_once]
    for fn in tests:
        print("\n--- %s" % fn.__name__)
        try:
            await fn()
        except Exception as exc:  # noqa: BLE001
            check(False, "%s 抛异常: %r" % (fn.__name__, exc))
        for _ in range(3):
            await asyncio.sleep(0)
    print("\n==== %d failures ====" % len(FAILS))
    for f in FAILS:
        print(" -", f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
