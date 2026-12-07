"""
山鸡杀 - 房间人数闸门自检（纯逻辑，不起宿主）

运行：python -X utf8 test_mode_seats.py

规则本体在宿主那一侧，但「这几个人开不开得了桌」归服务器判，判错了玩家
只会凭空吃一条报错。这一套钉住 start_flags 那道闸门：
  1) 身份局不足 4 座开不了桌 —— 主公、忠臣、反贼、内奸各要一个座位，
     以前这里按「3 人以下转大乱斗」兜底，房主选的和打起来的于是两回事，现在不转了；
  2) 2V2 两档钉死 4 座，多一个少一个都驳回；
  3) 大乱斗按房主选的打，2 座起；
  4) 房间回执带着 mode_min_seats，大厅据此灰掉开始按钮、写清还差几个人。
单人档那个「人机从 3 个起」（main_menu.MODES 的 min_bots）算的是同一个下限，
只是那边连本人一起数，所以写的是 3。
"""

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
    """身份局的人不够就驳回，话里不许提「换个模式」——补人是房主自己的决定。"""
    for n in (1, 2, 3):
        r = start_flags("identity", n)
        check(not r["ok"], "身份局 %d 座开不了桌" % n)
        check("至少要 4 个座位" in r.get("error", ""),
              "身份局 %d 座说的是人数：%s" % (n, r.get("error")))
        check("大乱斗" not in r.get("error", ""),
              "驳回的话里不偷偷换个模式糊玩家：%s" % r.get("error"))
    four = start_flags("identity", 4)
    check(four["ok"] and four["brawl_mode"] is False and four["team_mode"] is False,
          "4 座正好开身份局，不带大乱斗开关")
    check(four["mode_text"] == "身份模式", "开局广播写的还是身份局：%s" % four["mode_text"])
    check(start_flags("identity", MAX_SEATS)["ok"], "坐满 %d 个照样是身份局" % MAX_SEATS)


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
