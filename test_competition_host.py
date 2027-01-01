"""本机宿主协议测试。两方可独立选择，公开数据包不能泄露先手的选择。"""
from test_engine_host import Host, free_port, hand_of, alive_others
import time


def check_contest(h, timeout):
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
    if timeout:
        call("prompt",seconds=0.3)
        time.sleep(1.4)
    else:
        before = state()["shared"]
        assert pick(target, "闪")
        assert not pick(target, "肘")
        packet = state()
        for view in [packet["shared"], *packet["states"].values()]:
            assert view["pending_action"] == dict(pa,waiting=[actor])
            assert view["game_log"] == before["game_log"]
        assert pick(actor, "肘")
    after = state()["shared"]
    assert after["pending_action"]["type"] == "await_play", after["pending_action"]
    assert any("同时揭示" in line for line in after["game_log"])
    print("PASS",item["name"],"timeout" if timeout else "independent choices and privacy")


if __name__ == "__main__":
    host = Host(free_port(8981))
    try:
        check_contest(host, False)
        check_contest(host, True)
        assert not any("SCRIPT ERROR" in line for line in host.lines)
    finally:
        host.close()
