"""本机宿主协议测试。两方可独立选择，公开数据包不能泄露先手的选择。"""
from test_engine_host import Host, free_port, hand_of, alive_others
import time


def check_contest(h, case):
    seats = list("abcd")
    room = "test"
    call = lambda op, **kw: h.call(op, room=room, **kw)
    state = lambda: call("state", viewers=seats)
    for attempt in range(80):
        call("room_close")
        call("room_open")
        for pid in seats:
            call("add_player", pid=pid, name=pid)
        assert call("start", brawl=True, hero_choices=dict.fromkeys(seats, "刘备"))["started"]
        packet = state()
        actor = packet["shared"]["current_player_id"]
        cards = hand_of(packet["states"][actor], actor)
        item = next((c for c in cards if c["kind"] in ("物竞", "数竞", "化竞")), None)
        if item:
            break
    assert item and item["subject"] == item["kind"][0]
    target = alive_others(packet["shared"], actor)[0]
    assert call("act",fn="play_card",pid=actor,args=[item["card_id"],[target]])["success"]
    pa = state()["shared"]["pending_action"]
    while pa["type"] == "await_nullify":
        assert call("act",fn="respond_nullify",pid=pa["ask_queue"][0],args=[False,-1])["success"]
        pa = state()["shared"]["pending_action"]
    assert pa["type"] == "await_competition", pa
    pick = lambda pid, opt: call("act",fn="use_skill",pid=pid,args=["竞赛选择",{"choice":opt}])["success"]
    def left(packet, pid):
        return packet["states"][pid]["contest_left_ms"]

    def wait_until(predicate, seconds=3):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            packet = state()
            if predicate(packet):
                return packet
            time.sleep(0.01)
        raise AssertionError((case, packet["shared"]["pending_action"]))

    before = state()["shared"]
    counts = [p["hand_count"] for p in before["players"]]
    h.events.clear()
    expected = []
    if case == "privacy":
        assert left(state(), actor) == -1
        before = state()["shared"]
        assert pick(target, "闪")
        assert not pick(target, "肘")
        packet = state()
        for view in [packet["shared"], *packet["states"].values()]:
            assert view["pending_action"] == dict(pa,waiting=[actor])
            assert view["game_log"] == before["game_log"]
        assert pick(actor, "肘")
    else:
        call("prompt", seconds=1)
        packet = state()
        assert 0 < left(packet, actor) == left(packet, target) <= 1000
        assert "contest_left_ms" not in packet["shared"]
        if case == "pause":
            wait_until(lambda p: left(p, actor) < 800)
            call("paused", on=True)
            frozen = left(state(), actor)
            assert 0 < frozen < 800
            assert not pick(actor, "肘")
            time.sleep(1.05)
            call("paused", on=True)
            assert left(state(), actor) == frozen
            call("paused", on=False)
            assert 0 < left(state(), actor) <= frozen
            expected = [actor, target]
        elif case == "last_100ms":
            wait_until(lambda p: left(p, actor) <= 100)
            assert pick(actor, "闪")
            assert pick(target, "肘")
        elif case == "one":
            packet = wait_until(lambda p: left(p, actor) < 650)
            assert pick(actor, "肘")
            call("prompt", seconds=1)
            assert 0 < left(state(), target) <= left(packet, target)
            expected = [target]
        else:
            assert case == "both"
            packet = wait_until(lambda p: left(p, actor) <= 150)
            assert packet["shared"]["pending_action"] == pa
            expected = [actor, target]
    # 在首次揭示时取样，避免下一轮出牌托管改变断言对象。
    after = wait_until(lambda p: p["shared"]["pending_action"]["type"] != "await_competition")["shared"]
    call("prompt", seconds=0)
    assert [e["pid"] for e in h.events if e["ev"] == "timeout"] == expected, h.events
    if len(expected) == 2:
        assert [e["ev"] for e in h.events] == ["timeout", "timeout", "changed"], h.events
    assert not pick(target, "闪")
    assert after["pending_action"]["type"] == "await_play", after["pending_action"]
    assert sum("同时揭示" in line for line in after["game_log"]) == 1
    assert [p["hand_count"] for p in after["players"]] == counts
    print("PASS", item["name"], case)


if __name__ == "__main__":
    host = Host(free_port(8981))
    try:
        for case in ("privacy", "both", "one", "pause", "last_100ms"):
            check_contest(host, case)
        assert not any("SCRIPT ERROR" in line for line in host.lines)
    finally:
        host.close()
