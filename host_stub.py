"""
山鸡杀 - 服务器自检共用的假宿主

规则算在引擎宿主那一侧，不开 socket 的自检只想测服务器这半边（怎么读包、怎么打码、
怎么广播、该不该催），所以拿这里顶上真宿主：桌上摆成什么样子由测试说了算，
`state` 按宿主 _wire_state 的形状原样还回去，别的 op 一律记下来供断言。

形状哪天跟着 engine_host.gd 改了，这里改一份，
test_room_pause.py / test_roles_visibility.py 一起受检。

运行方式没有：这是模块，不是自检。
"""

import copy

# 座位名 -> 挂在 room.clients 上才算在线，所以机器人只坐在桌上、不进来
BOTS = ["bot_0", "bot_1", "bot_2"]

ROLES = ["主公", "忠臣", "反贼", "内奸"]


class FakeWs:
    """够用的假连接：服务器只会 await ws.send(json)。"""

    def __init__(self):
        self.sent: list[str] = []

    async def send(self, data: str):
        self.sent.append(data)


def table(seats: list[str], *, phase: str = "playing", turn_phase: str = "出牌阶段",
          current: str = "", pending: dict | None = None,
          roles: dict | None = None, teams: dict | None = None,
          lords: dict | None = None, team_mode: bool = False, team_open: bool = False,
          brawl: bool = False, attack_used: dict | None = None,
          alive: dict | None = None, dying: dict | None = None,
          hp: dict | None = None, hand: dict | None = None,
          heroes: dict | None = None) -> dict:
    """拼一份宿主下发的共享包。只有测试用得到的字段写全，其余照宿主的默认值给。"""
    seats = list(seats)
    roles = dict(roles or {})
    teams = dict(teams or {})
    lords = dict(lords or {})
    if team_mode:
        ## 每队第一位坐着的算主公，其余是忠臣：2V2 只有这两种身份。
        if not lords:
            first: dict = {}
            for pid in seats:
                first.setdefault(str(teams.get(pid, 0)), pid)
            lords = {int(t): p for t, p in first.items()}
        if not roles:
            is_lord = {str(v) for v in lords.values()}
            roles = {pid: ("主公" if pid in is_lord else "忠臣") for pid in seats}
    elif not roles and seats:
        ## 身份局：第一把椅子是主公，往后忠臣/反贼/内奸轮着发。
        roles[seats[0]] = "主公"
        for i, pid in enumerate(seats[1:]):
            roles[pid] = ROLES[(i % 3) + 1]
    players = []
    for pid in seats:
        cards = (hand or {}).get(pid, [])
        players.append({
            ## 手牌写进每一个座位：宿主的共享包本来就带着全桌的手牌，
            ## 是服务器在 sync_done 里把「不是本人的」那几叠擦掉的。
            "player_id": pid, "name": pid,
            "hero_name": (heroes or {}).get(pid, "张飞"),
            "hp": (hp or {}).get(pid, 4), "max_hp": 4,
            "is_alive": (alive or {}).get(pid, True),
            "is_dying": (dying or {}).get(pid, False),
            "role": roles.get(pid, ""), "team": teams.get(pid, -1),
            "attack_used": (attack_used or {}).get(pid, 0),
            "hand_cards": cards, "hand_count": len(cards), "hand_limit": 4,
            "equipment": {}, "judge_area": [],
        })
    ## 身份局宿主的共享包总带着主公那一格（_role_visible 对非 2V2 恒真）：
    ## 服务器「主公不分人机永远亮着」那条规矩认的就是这个字段。
    lord_id = "" if (team_mode or brawl) else next(
        (pid for pid in seats if roles.get(pid) == "主公"), "")
    return {
        "phase": phase,
        "turn_phase": turn_phase if phase == "playing" else None,
        "turn_number": 3 if phase == "playing" else 0,
        "current_player_id": current or (seats[0] if seats else ""),
        "pending_action": pending or {},
        "seat_order": seats,
        "players": players,
        "team_mode": team_mode,
        "team_open": team_open,
        "team_lords": lords or {},
        "lord_player_id": lord_id,
        "brawl_mode": brawl,
        "game_log": [], "deck_count": 40, "discard_count": 0,
        "stats": {}, "spectators": 0, "ai_controlled": [],
    }


class FakeHost:
    """顶上宿主进程：收 op、记 op，state 按 tables 里的样子还包。"""

    def __init__(self):
        self.tables: dict[str, dict] = {}
        self.calls: list[tuple[str, dict]] = []

    @property
    def alive(self) -> bool:
        return True

    @property
    def starting(self) -> bool:
        return False

    def add_table(self, name: str, pkg: dict) -> dict:
        self.tables[name] = pkg
        return pkg

    def op_names(self) -> list[str]:
        return [name for name, _kw in self.calls]

    def sent(self, op: str) -> list[dict]:
        return [kw for name, kw in self.calls if name == op]

    async def call(self, op: str, **kw) -> dict:
        self.calls.append((op, kw))
        if op == "state":
            shared = self.tables.get(kw.get("room", ""), {})
            return {
                "ok": True,
                "shared": copy.deepcopy(shared),
                "states": {v: _for_viewer(shared, v)
                           for v in (kw.get("viewers") or [])},
            }
        if op == "start":
            ## 开局由宿主发牌定身份：把包换成「在打了」，测试就能顺着往下断言。
            name = kw.get("room", "")
            if name in self.tables:
                self.tables[name].update({"phase": "playing", "turn_phase": "出牌阶段"})
            return {"ok": True, "started": True}
        if op == "reset":
            ## 宿主的 reset 是换一台新引擎：退回「等人开局」，座位还在但没人该被催。
            name = kw.get("room", "")
            seats = list((self.tables.get(name) or {}).get("seat_order") or [])
            back = table(seats, phase="waiting")
            for p in back["players"]:
                p["role"] = ""
                p["hero_name"] = ""
                p["hand_cards"] = []
                p["hand_count"] = 0
            back["team_lords"] = {}
            self.tables[name] = back
        return {"ok": True, "added": True, "success": True}

    # 真宿主有这几个，服务器收尾时会叫一声
    async def stop(self) -> None:
        pass

    async def restart(self) -> None:
        pass


def _for_viewer(shared: dict, viewer: str) -> dict:
    """逐人包：只有本人那把椅子写出手牌，别家只报张数——和宿主的 _wire_state 一致。"""
    out = copy.deepcopy(shared)
    for p in out.get("players", []):
        if p.get("player_id") != viewer:
            p.pop("hand_cards", None)
    return out
