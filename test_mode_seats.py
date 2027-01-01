"""身份局限 5 或 8 人，分队固定 4 人，大乱斗独立。"""

import sys

from server import (MAX_SEATS, MIN_IDENTITY_SEATS, ROOM_MODES, Room,
                    normalize_mode, start_flags)

FAILS: list[str] = []
## 2V2 钉死的那个座位数，几处断言都读它，免得把 4 写在四个地方。
TEAM_SEATS = ROOM_MODES["team_open"]["seats"]


def check(cond: bool, label: str) -> bool:
    if cond:
        print("PASS:", label)
    else:
        print("FAIL:", label)
        FAILS.append(label)
    return cond


def test_identity_floor():
    for n in range(1,13):
        flags = start_flags("identity", n)
        check(flags["ok"] == (n in (5,8)), f"身份局座位限制 {n}")
        if flags["ok"]:
            check(not flags["team_mode"] and not flags["brawl_mode"], "不切换模式")
        else:
            check("5 或 8" in flags["error"], "提示合法人数")


def test_brawl_keeps_its_word():
    two = start_flags("brawl", 2)
    check(two["ok"] and two["brawl_mode"] is True and two["mode_text"] == "大乱斗",
          "大乱斗 2 座起，报出来还是大乱斗")
    check(start_flags("brawl", 8)["brawl_mode"] is True, "8 座大乱斗不会被当成身份局")
    ## 人数不再改写模式：3 座的身份局被驳回，而不是变成一桌大乱斗。
    check(start_flags("identity", 3).get("brawl_mode") is None,
          "驳回的回包里没有引擎开关")


def test_team_needs_exactly_four():
    for mode in ("team_open", "team_hidden"):
        for n in (2, 3, 5):
            r = start_flags(mode, n)
            check(not r["ok"] and "需要 4 个座位" in r.get("error", ""),
                  "%s %d 座被驳回：%s" % (mode, n, r.get("error")))
        four = start_flags(mode, 4)
        check(four["ok"] and four["team_mode"] is True, "%s 4 座开得了" % mode)
    check(start_flags("team_open", 4)["team_open"] is True, "明牌档把身份全开这个开关带上")
    check(start_flags("team_hidden", 4)["team_open"] is False, "谜底档不开身份")


def test_legacy_spellings_share_the_gate():
    ## 旧客户端与命令行的写法（team / 2v2 / open / hidden）先归档，再按同一档的人数规则走。
    check(normalize_mode("2v2") == "team_open", "老写法 2v2 归到明牌档")
    three = start_flags("2v2", 3)
    check(not three["ok"] and "2V2 明牌" in three.get("error", ""),
          "老写法也跟着钉死的座位数： %s" % three.get("error"))
    check(start_flags("team", 4)["team_open"] is True, "老 team 就是明牌档")
    ## 认不出的写法归成身份局，于是同样要 4 座起。
    check(normalize_mode("不存在的模式") == "identity", "认不出的写法退到身份局")
    check(not start_flags("不存在的模式", 3)["ok"], "退到身份局就按身份局的人数规矩办")


def test_payload_carries_the_floor():
    """下限得跟着房间回执发出去，客户端才敢把开始按钮按住。"""
    room = Room("r-gate", "闸门房", "host1")
    room.clients["host1"] = None
    room.client_names["host1"] = "房主"

    room.mode = "identity"
    snap = room.info()
    check(snap["mode_seats"] is None and snap["mode_min_seats"] == MIN_IDENTITY_SEATS,
          "身份局不钉座位、下限 %d：%s / %s" % (MIN_IDENTITY_SEATS,
                                                snap["mode_seats"], snap["mode_min_seats"]))
    ## 下限只管开桌，不管进人：等人的房间照样可加入，房主自己加人机补位。
    check(room.joinable() and room.seat_cap() == MAX_SEATS,
          "只有一个人的身份房照样能进人")

    room.set_mode("team_hidden")
    snap = room.info()
    check(snap["mode_seats"] == TEAM_SEATS and snap["mode_min_seats"] == TEAM_SEATS,
          "2V2 的下限和钉死的座位数是同一个数：%s / %s" % (snap["mode_seats"],
                                                            snap["mode_min_seats"]))

    room.set_mode("brawl")
    snap = room.info()
    check(snap["mode_seats"] is None and snap["mode_min_seats"] == 2,
          "大乱斗只 2 座起：%s / %s" % (snap["mode_seats"], snap["mode_min_seats"]))


def test_modes_table_is_self_consistent():
    """四档都得报得出下限，且下限不超过通用上限——不然房间永远开不了桌。"""
    for mode, spec in ROOM_MODES.items():
        lo = spec["min_seats"]
        check(isinstance(lo, int) and lo >= 2, "%s 报了下限 %s" % (mode, lo))
        check(lo <= MAX_SEATS, "%s 的下限没超过通用上限 %d" % (mode, MAX_SEATS))
        if spec["seats"]:
            check(spec["seats"] == lo, "%s 钉死的座位数和下限一致：%s / %s"
                  % (mode, spec["seats"], lo))


def main() -> int:
    for fn in (test_identity_floor, test_brawl_keeps_its_word, test_team_needs_exactly_four,
               test_legacy_spellings_share_the_gate, test_payload_carries_the_floor,
               test_modes_table_is_self_consistent):
        print("\n---", fn.__name__)
        fn()
    print("\n==== %d failures ====" % len(FAILS))
    for f in FAILS:
        print("  -", f)
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
