"""
山鸡杀 - 游戏服务器（纯转发）

支持多房间、房间名加入、人机对战。规则不在这里算：一桌牌只有一个实现，
就是 Godot 那边的 GameEngine，跑在一个无头宿主进程里（见 host_bridge.py）。
本文件只管连接、房间、座位、观战、暂停投票这些「房间层」的事，
以及把客户端的动作原样转给宿主、把宿主下发的状态包加工一下再广播出去。
"""

import asyncio
import copy
import json
import os
import random
import sys
import time
import uuid
import websockets
from host_bridge import EngineHost, default_port as free_host_port

## 2V2 每队几人（凑不够就开不了桌）。宿主那边是同一套规则，这里只用来校验。
TEAM_PLAYERS = 4

## 身份局至少要几张座位：主公、忠臣、反贼、内奸各一个，少一个就发不出这套身份。
## 单人档那个「人机从 3 个起」的下限算的是同一个数（连本人一起 4），两边不许各写一份。
MIN_IDENTITY_SEATS = 4

## 选将牌池：开机时从宿主问来（heroes op），所以这份名单永远就是引擎那份。
## 填进来之前它为空，建房/加入都会等到宿主报到处才有桌子可开，见 run()。
HEROES: list[str] = []

# 房间模式：key 与 Godot 客户端 main_menu.MODES / online_lobby.MODE_CHOICES 完全一致，
# 联机/单机同一套说法。min_seats 是这个模式开桌至少要几个座位（身份局 4 座起、
# 大乱斗 2 座起）；seats 是钉死的座位数，None 表示不钉、上限走通用区间（2~8）。
# 2V2 两档都固定 4 个座位，多一个少一个都开不了。
# team=True 交给引擎分队；open=True 那一档身份全部翻开、主公 +1 体力。
ROOM_MODES = {
    "identity": {"text": "身份局", "seats": None, "min_seats": MIN_IDENTITY_SEATS,
                 "team": False, "open": False},
    "team_open": {"text": "2V2 明牌", "seats": TEAM_PLAYERS, "min_seats": TEAM_PLAYERS,
                  "team": True, "open": True},
    "team_hidden": {"text": "2V2 谜底", "seats": TEAM_PLAYERS, "min_seats": TEAM_PLAYERS,
                    "team": True, "open": False},
    "brawl": {"text": "大乱斗", "seats": None, "min_seats": 2,
              "team": False, "open": False},
}
DEFAULT_MODE = "identity"
## 出牌时限：房主可以在房间里改，改完立刻对当前这一轮生效。
## 下限 5 秒是不给人按错成 0（那等于轮到就托管），上限 600 秒免得挂了房间不走。
PROMPT_SECONDS_MIN = 5
PROMPT_SECONDS_MAX = 600
DEFAULT_PROMPT_SECONDS = 60
## 一张桌子最多坐几个座位（引擎与客户端的马蹄形布局都按这个上限画）
MAX_SEATS = 8
## 旧客户端（以及命令行里的老写法）只认 "team"，它带着主公 +1 体力，按明牌档接。
MODE_ALIASES = {"team": "team_open", "2v2": "team_open", "open": "team_open",
                "hidden": "team_hidden"}
## 一切客户端写法都先过这张表：自己的 key 指向自己，别名指向真正的档。
MODE_KEYS = {**{k: k for k in ROOM_MODES}, **MODE_ALIASES}


def default_host_log() -> str:
    """宿主的输出落在哪儿：跟服务器同一个目录，出事时先看它最后一行说了什么。

    这根管道必须一直有人读（见 host_bridge 顶部那段话），读到的都存这儿。
    """
    root = (os.path.dirname(sys.executable) if getattr(sys, "frozen", False)
            else os.path.dirname(os.path.abspath(__file__)))
    return os.path.join(root, "宿主日志.log")


def normalize_mode(raw) -> str:
    """把客户端传来的模式写法归一成 ROOM_MODES 的 key，认不出的退回身份局。"""
    return MODE_KEYS.get(str(raw or DEFAULT_MODE).strip().lower(), DEFAULT_MODE)


def bool_of(raw, default: bool = True) -> bool:
    """建房报文里的布尔值：客户端发 true/false，也容忍 "0"/"false" 这类字符串。"""
    if isinstance(raw, bool):
        return raw
    if raw is None:
        return default
    text = str(raw).strip().lower()
    if text in ("", "0", "false", "no", "off"):
        return False
    return True


def start_flags(mode: str, total: int) -> dict:
    """房间模式 + 人数 → 引擎开关，开始游戏的流程和测试都读这一份。

    座位不够时直接给出要回给房主的错误，不悄悄换个模式糊过去。
    """
    mode = normalize_mode(mode)
    spec = ROOM_MODES[mode]
    team_mode = bool(spec["team"])
    if team_mode and total != spec["seats"]:
        return {"ok": False,
                "error": f"{spec['text']} 需要 {spec['seats']} 个座位，"
                         f"当前 {total} 个，请补人或换模式"}
    ## 身份局不足 4 座以前是按大乱斗兜底开起来的，房主选的模式和实际打的模式
    ## 于是两回事，界面上那句「自动转大乱斗」也是给这一条打的补丁。现在不转了：
    ## 人是房主自己往里补的（加人机也算），坐够了才轮到他按开始。
    lowest = spec["min_seats"]
    if total < lowest:
        return {"ok": False,
                "error": f"{spec['text']} 至少要 {lowest} 个座位，"
                         f"当前 {total} 个，请补人或换模式"}
    brawl_mode = mode == "brawl"
    return {
        "ok": True,
        "brawl_mode": brawl_mode,
        "team_mode": team_mode,
        "team_open": bool(spec["open"]),
        "mode_text": spec["text"] if team_mode else ("大乱斗" if brawl_mode else "身份模式"),
    }


# 选将：每个座位发几张武将牌面，从中挑一张（与 Godot 侧 HeroData.OFFER_COUNT 一致）
HERO_OFFER_COUNT = 3

## 询问在等谁：字段顺序与宿主 engine_host 的 _responder、客户端桌面的
## _prompt_responder 一模一样。三处不一致就会出现「客户端倒计时给了 A，
## 到点宿主替 B 按了牌」这种说不清的锅。
PENDING_SINGLE = {
    "await_play": "player", "await_dodge": "target", "await_duel": "current",
    "await_borrow_sword": "player", "await_pick_card": "player",
    "await_weapon_choice": "player", "await_harvest": "picker",
    "await_axe_discard": "player",
    "await_fanjian": "target",
}
PENDING_QUEUE = {"await_aoe": "queue", "await_nullify": "ask_queue",
                 "await_peach": "ask_queue"}
## 没有悬挂询问时，这两个阶段是「该这个人出牌/弃牌」，同样要催。
PENDING_PHASES = ("出牌阶段", "弃牌阶段")


def pending_responder(state: dict) -> str:
    """这份状态包里，现在轮到谁动手（问不出人就返回空串）。"""
    if state.get("phase") != "playing":
        return ""
    pa = state.get("pending_action") or {}
    ptype = str(pa.get("type", ""))
    if ptype in PENDING_SINGLE:
        return str(pa.get(PENDING_SINGLE[ptype], ""))
    if ptype in PENDING_QUEUE:
        queue = pa.get(PENDING_QUEUE[ptype]) or []
        if queue:
            return str(queue[0])
        ## 求桃时队列空了就是没人能救，这时候该阵亡那位自己开口（引擎里他还能打桃）
        return str(pa.get("dying", "")) if ptype == "await_peach" else ""
    if not pa:
        if str(state.get("turn_phase")) in PENDING_PHASES:
            return str(state.get("current_player_id", ""))
        return ""
    ## 认不出的询问：交给动手的那位，别把倒计时挂在一个没待办的人身上
    return str(pa.get("player", ""))
# 每人可以几次「换一批三张牌面重新挑」（与 Godot 侧 HeroDraft.REROLLS_MAX 一致）
HERO_REROLLS_MAX = 2

# 会推动牌局的消息：暂停期间一律挡回，只有继续（pause_resume）能解冻。
GAME_ACTION_TYPES = {
    "play_card", "use_zhangba", "use_skill", "end_turn", "discard",
    "respond_dodge", "respond_borrow_sword", "respond_weapon_choice",
    "respond_nullify", "respond_aoe", "respond_duel", "respond_peach",
    "respond_fanjian", "respond_pick_card", "respond_axe_discard",
    "harvest_pick", "respond_harvest",
}

## 客户端消息 -> 宿主里的引擎方法，外加「参数从消息的哪几个字段取」。
## 这十来种动作在服务器上其实是同一件事：转给引擎、回一句结果、广播一次桌面。
## 以前一条条写开，收尾的托管与代打调用就在某一条里被漏掉，长出「只有结束回合
## 会叫机器人」这类怪病——收成一张表，谁都漏不掉。
ACT_ROUTES = {
    "play_card": ("play_card", (("card_id", None), ("targets", ()), ("use_as", ""))),
    "use_zhangba": ("use_zhangba", (("card_ids", ()), ("targets", ()))),
    "respond_dodge": ("respond_dodge", (("card_id", None),)),
    "respond_borrow_sword": ("respond_borrow_sword", (("card_id", None),)),
    "respond_weapon_choice": ("respond_weapon_choice", (("accept", False),)),
    "respond_nullify": ("respond_nullify", (("play", False), ("card_id", None))),
    "respond_aoe": ("respond_aoe", (("card_id", None),)),
    "respond_duel": ("respond_duel", (("card_id", None),)),
    "respond_peach": ("respond_peach", (("play", False), ("card_id", None))),
    "respond_fanjian": ("respond_fanjian", (("suit", ""),)),
    "respond_pick_card": ("respond_pick_card", (("card_id", None),)),
    "respond_axe_discard": ("respond_axe_discard", (("card_ids", ()),)),
    "harvest_pick": ("respond_harvest", (("card_id", None),)),
    "respond_harvest": ("respond_harvest", (("card_id", None),)),
    "use_skill": ("use_skill", (("skill_name", ""), ("params", {}))),
    "end_turn": ("end_turn", ()),
    "discard": ("discard_to_limit", (("card_ids", ()),)),
}
## 这两个字段客户端可能整条不传，也可能传来 null：一律按「不」算。
ACT_BOOL_FIELDS = {"accept", "play"}

# 房间里归座位说话的消息：准备、选将、开桌、加减机器人、改模式。
# 观战的人收得到每一条广播，却没有椅子，这些消息一律不该替他生效——
# 尤其 select_hero：他在 player_heroes 里占一个名字，就能把真玩家的
# 同名武将顶成「已经被选了」。
ROOM_SEAT_TYPES = {
    "set_ready", "select_hero", "reroll_hero", "start_game",
    "add_bot", "remove_bot", "kick_player", "set_announcement", "set_mode",
    "set_prompt_timeout",
}


class Room:
    def __init__(self, room_id: str, room_name: str, host_id: str):
        self.room_id = room_id
        self.room_name = room_name
        self.host_id = host_id
        ## 房间可见性：公开房谁都能进；私人房在列表里带锁，进房要报密码。
        ## 密码只用来把门，不参与任何加密——明文存在内存里，别当安全机制用。
        self.public: bool = True
        self.password: str = ""
        self.clients: dict[str, websockets.WebSocketServerProtocol] = {}
        self.client_names: dict[str, str] = {}
        ## 规则本体在宿主进程里，这里只揣着它下发的状态包：
        ## hstate 是「看得清全桌」的共享包（发给房间列表、观战席做判断用），
        ## pstates 是每个座位各看各的那份（本人手牌只在这里出现）。
        self.hstate: dict = {"phase": "waiting", "players": [], "seat_order": []}
        self.pstates: dict[str, dict] = {}
        self.chat_log: list[dict] = []
        self.created_at = time.time()
        self.ready_players: set[str] = set()
        self.announcement: str = ""
        self.player_heroes: dict[str, str] = {}
        # 选将牌面：player_id -> 发给这个座位的 3 张武将名，只私下发给本人
        self.hero_offers: dict[str, list[str]] = {}
        # 重抽次数：player_id -> 还能换几批牌面。没记过的座位按满额算，
        # 所以建房 / 加入 / 回大厅这几个发牌点都不用各自记得初始化。
        self.hero_rerolls: dict[str, int] = {}
        # 发牌用的将池，一轮发完再重洗，所以前几个座位彼此不撞牌
        self.hero_bag: list[str] = random.sample(list(HEROES), len(HEROES))
        self.disconnected: dict[str, float] = {}
        # 观战席：进房时牌局已经在打的人。看得到桌面、不占座位、不出牌。
        self.spectators: dict[str, websockets.WebSocketServerProtocol] = {}
        self.spectator_names: dict[str, str] = {}
        # 中途退出后交给 AI 代打的座位：还是那个真人的位子，只是暂时由机器人走子，
        # 观战的人（或本人重连）可以接管回来，接管后立刻恢复成真人操作。
        self.ai_controlled: set[str] = set()
        self.tokens: dict[str, str] = {}
        # 房间模式：identity / team_open / team_hidden / brawl，房主在建房或大厅里随时可改
        self.mode: str = DEFAULT_MODE
        # 当前托管倒计时的对象与时长，发给客户端只显示不代劳
        self.pending_timeout: dict = {}
        # 这一间房的出牌时限（秒）：房主随时可改，改完当前那一轮立刻按新数重排。
        # 建房时先按服务器启动参数落一个默认值，所以命令行 --timeout 依旧管用。
        self.prompt_seconds: int = DEFAULT_PROMPT_SECONDS
        # 暂停：全员同意才挂起，任何一人点继续就恢复
        self.paused: bool = False
        self.pause_proposer: str = ""
        self.pause_votes: dict[str, bool] = {}

    def set_mode(self, mode: str) -> bool:
        ## 认得的名字（含旧写法）才落地，写错的原样驳回：
        ## 悄悄换成身份局的话，房主看到的还是自己点下去那一项。
        norm = MODE_KEYS.get(str(mode or "").strip().lower())
        if norm is None:
            return False
        self.mode = norm
        return True

    def mode_text(self) -> str:
        return ROOM_MODES.get(self.mode, ROOM_MODES[DEFAULT_MODE])["text"]

    def deal_hero_offer(self, player_id: str) -> list[str]:
        """给一个座位发三张武将牌面。

        同一座位内绝不重样；将池发到第二轮时可能和别人的牌面撞上，
        真撞上了 select_hero 会挡，开局时引擎再随机补位。
        """
        if len(self.hero_bag) < HERO_OFFER_COUNT:
            self.hero_bag = random.sample(list(HEROES), len(HEROES))
        offer = [self.hero_bag.pop() for _ in range(HERO_OFFER_COUNT)]
        self.hero_offers[player_id] = offer
        return offer

    def rerolls_left(self, player_id: str) -> int:
        return self.hero_rerolls.get(player_id, HERO_REROLLS_MAX)

    def reroll_hero_offer(self, player_id: str):
        """换一批三张牌面，顺带作废这个座位刚选好的武将。

        返回 (新牌面, 剩下的次数)；次数已经用完时返回 ([], 0)，调用方据此驳回。
        """
        left = self.rerolls_left(player_id)
        if left <= 0:
            return [], 0
        self.hero_rerolls[player_id] = left - 1
        ## 牌面一换，刚选好的那位就不在新牌面里了：当场作废并撤掉准备，
        ## 否则座位表上挂着个已经挑不到的武将，房主还以为这个人齐了。
        self.player_heroes.pop(player_id, None)
        self.ready_players.discard(player_id)
        return self.deal_hero_offer(player_id), left - 1

    def bot_hero(self, bot_id: str) -> str:
        """机器人从自己那三张里挑一张，和真人走同一套发牌规则。"""
        offer = self.hero_offers.get(bot_id) or self.deal_hero_offer(bot_id)
        hero = random.choice(offer)
        self.player_heroes[bot_id] = hero
        return hero

    @property
    def player_count(self):
        return len(self.clients)

    # -----------------------------------------------------------------------
    # 读宿主下发的状态包。规则算在那边，这里只查表，不再碰任何引擎对象。
    # -----------------------------------------------------------------------

    @property
    def phase(self) -> str:
        """waiting / playing / finished —— 和客户端 PHASE_BY_NAME 认的是同一串。"""
        return str(self.hstate.get("phase", "waiting"))

    @property
    def seats(self) -> list[str]:
        return list(self.hstate.get("seat_order") or [])

    @property
    def teams(self) -> dict:
        """座位 -> 队号。2V2 才有，客户端按 per-seat 的 team 字段画队伍色。"""
        return {str(p.get("player_id")): int(p.get("team", -1))
                for p in self.hstate.get("players", [])
                if int(p.get("team", -1)) >= 0}

    @property
    def team_lords(self) -> dict:
        """队号 -> 主公座位。宿主把整数键序列化成了字符串，读的人统一按字符串比。"""
        return {str(k): str(v) for k, v in (self.hstate.get("team_lords") or {}).items()}

    def state_for(self, viewer: str = "") -> dict:
        """给某个座位的那份状态包。viewer 传空 = 共享包（没有「本人」可看的手牌）。"""
        return self.pstates.get(viewer) or self.hstate

    def sync_done(self, shared: dict, states: dict) -> None:
        """宿主一次把共享包和逐人包都发回来了，就地存好供各处查。"""
        ## 宿主的共享包是「没有本人」那份全视图导出，每家手牌都写在里面；
        ## 这张桌子发给全房，留着就等于谁抓一次包都看得到别人的手牌。
        ## 各家手牌数（hand_count）照旧公开，客户端会按它画出一叠牌背。
        for p in shared.get("players", []):
            p.pop("hand_cards", None)
        self.hstate = shared
        self.pstates = states

    def seat_count(self) -> int:
        """桌上占了多少个座位。开桌之后按宿主报的席位算：掉线保留的那位还占着位子。"""
        if self.phase == "waiting":
            return len(self.clients)
        return len(self.seats)

    def seat_cap(self) -> int:
        return ROOM_MODES[self.mode]["seats"] or MAX_SEATS

    def joinable(self) -> bool:
        """现在进去能不能坐上桌子（而不是只能看）。"""
        return self.phase == "waiting" and self.seat_count() < self.seat_cap()

    def status_text(self) -> str:
        """大厅列表上那一句「这房间现在能不能进」。"""
        if self.phase == "playing":
            return "对局中 · 可观战"
        if self.phase == "finished":
            return "刚打完 · 马上回大厅"
        return "可加入" if self.joinable() else "座位满了"

    def info(self):
        players = []
        for pid, name in self.client_names.items():
            players.append({
                "player_id": pid,
                "name": name,
                "is_host": pid == self.host_id,
                "is_ready": pid in self.ready_players or pid.startswith("bot_"),
            })
        return {
            "room_id": self.room_id,
            "room_name": self.room_name,
            "host_id": self.host_id,
            "player_count": self.player_count,
            "players": players,
            "in_game": self.phase == "playing",
            "paused": self.paused,
            "announcement": self.announcement,
            "public": self.public,
            ## 只告诉列表「有没有锁」，密码本身绝不下发。
            "locked": bool(self.password),
            "mode": self.mode,
            "mode_text": self.mode_text(),
            # 出牌时限（秒）：房主改过的值要能被后进房间的人看见
            "prompt_seconds": self.prompt_seconds,
            # 该模式要求的固定座位数；None 表示不钉死，只按下限把关
            "mode_seats": ROOM_MODES[self.mode]["seats"],
            # 开桌至少要有几个座位（客户端按它灰掉开始按钮、写清还差几个人）
            "mode_min_seats": ROOM_MODES[self.mode]["min_seats"],
            # 大厅靠这几个字段说清「现在进得去吗」：坐满 / 对局中只能看 / 还差人
            "seats": self.seat_count(),
            "seat_cap": self.seat_cap(),
            "joinable": self.joinable(),
            "watchable": self.phase == "playing",
            "spectators": len(self.spectators),
            "status": self.status_text(),
            # 哪些座位正由 AI 代打：观战的人点它就能接管
            "takeover": sorted(self.ai_controlled),
        }

    async def broadcast(self, message: dict, server):
        data = json.dumps(message, ensure_ascii=False)
        disconnected = []
        ## 观战的人也算房里人：公屏、座位变动、暂停提示都要发给他，
        ## 只有逐人的 your_state 走 send_to，他那把椅子还没有主人。
        for pid, ws in list(self.clients.items()) + list(self.spectators.items()):
            if ws is None:
                continue
            try:
                await ws.send(data)
            except websockets.exceptions.ConnectionClosed:
                disconnected.append(pid)
        for pid in disconnected:
            await server._drop_connection(self, pid)

    async def send_to(self, player_id: str, message: dict, server):
        ws = self.clients.get(player_id) or self.spectators.get(player_id)
        if ws is not None:
            try:
                await ws.send(json.dumps(message, ensure_ascii=False))
            except websockets.exceptions.ConnectionClosed:
                await server._drop_connection(self, player_id)

    async def send_chat_log(self, player_id: str, server):
        """进房/重连补发最近几条聊天：晚来的人不该接不上话。"""
        if self.chat_log:
            await self.send_to(player_id, {"type": "chat_log",
                                           "data": self.chat_log[-30:]}, server)

    def _roles_secret(self) -> bool:
        """这一局别人的身份要不要对你藏起来。

        身份局按「会不会泄给对手」定，而不是按有没有机器人：桌上多一个真人，
        就等于多一个人知道你旁边那位是忠臣。纯人机房（只有一个真人）照旧明牌，
        那是给新人认路的——没有可泄密的对象，亮着反而看得懂。
        混合局里人机那几把椅子也照旧亮着（见 _role_hidden_for）：要藏的只有真人之间。
        2V2 走的是另一条规矩，而且按档位分：明牌档四家本来全亮，什么都不用藏；
        谜底档队籍开局就讲清楚，但对面谁是主公属于模式自己的隐藏信息，
        摊开就等于第一个回合把对面点死，所以不分人机房一律按住。
        大乱斗本来就没有身份，不在此列。
        """
        eng = self.hstate
        if eng.get("brawl_mode"):
            return False
        if eng.get("team_mode"):
            return not eng.get("team_open")
        humans = [pid for pid in self.seats if not pid.startswith("bot_")]
        return len(humans) >= 2

    async def announce_roles_secret(self, server) -> bool:
        """开局把保密这件事写进公屏日志：提示只闪一下，走神的人整局都在猜。"""
        secret = self._roles_secret()
        if secret:
            if self.hstate.get("team_mode"):
                await self.log_line(
                        "对队友翻开身份牌；对面两位的身份不公开，谁是主公自己读", server)
            else:
                line = "身份牌只对自己可见：主公那一格永远亮着，" \
                       "其余真人的身份要等他阵亡才会翻开"
                bots = [pid for pid in self.seats if pid.startswith("bot_")]
                if bots:
                    ## 一句话讲清两类椅子的差别，否则玩家会以为桌上全是问号，
                    ## 结果人机那几位的身份一直写在牌位上。
                    line += "；桌上 %d 把人机的身份当场亮着" % len(bots)
                await self.log_line(line, server)
        return secret

    async def log_line(self, text: str, server) -> None:
        """往宿主的引擎日志里写一行：公屏上那句「主持人宣布散场」就是这么来的。"""
        await server.engine_host.call("log", room=self.room_id, text=text)

    def _role_hidden_for(self, viewer: str, seat: dict) -> bool:
        """这一位在给 viewer 看的那份状态里要不要按住身份。"""
        if not seat.get("is_alive", True):
            return False          # 阵亡本来就要翻面公示
        if self.hstate.get("team_open"):
            return False          # 明牌档四家全亮，没什么好按的
        pid = seat.get("player_id", "")
        if pid == viewer:
            return False
        if self.hstate.get("team_mode"):
            ## 自己那一队照旧看得见：谁是主、谁该护驾，队友之间没什么好瞒的。
            mine = self.teams.get(viewer, -1)
            return not (mine >= 0 and int(seat.get("team", -1)) == mine)
        ## 身份局的主公不分人机、不分保密，永远亮着：他是反贼要集的火、忠臣要护的人，
        ## 藏起来等于让全桌凭感觉猜该打谁。2V2 不在此列（对面主公是模式自带的隐藏信息）。
        if not self.hstate.get("brawl_mode") \
                and pid == self.hstate.get("lord_player_id", ""):
            return False
        ## 人机椅子的身份亮出来不算泄密：它读的是引擎本体，本来就看得见全桌的牌，
        ## 按住只会让玩家多一条永远推不出来的死信息。掉线后交给 AI 代打的椅子不在此列——
        ## 那还是真人的椅子，等他回来不该发现自己的身份早写在桌上了。
        return not pid.startswith("bot_")

    def _mask_roles(self, state: dict, viewer: str = "") -> bool:
        """把不该露面的身份就地抹成 "??"，顺带记下这一局要不要保密。

        共享包是全桌同读的一份，没有「自己」可以留（viewer 传空），整张桌子一起盖住；
        各自的真身份只走下面逐人发的 your_state。留着不盖，抓一次包就等于
        把所有人的身份发给所有人看。
        阵亡本来就要翻面公示，打完仗更不必藏。
        """
        secret = self._roles_secret() and self.phase != "finished"
        if secret:
            for p in state.get("players", []):
                if self._role_hidden_for(viewer, p):
                    p["role"] = "??"
            ## 队主公表是绕过 role 的第二扇门：抹了身份却留着它，照样能反查出对面主公。
            if self.hstate.get("team_mode"):
                mine = self.teams.get(viewer, -1)
                lords = self.team_lords
                state["team_lords"] = ({k: v for k, v in lords.items() if str(k) == str(mine)}
                                       if mine >= 0 else {})
        state["roles_secret"] = secret
        return secret

    def _tag_ai_seats(self, state: dict):
        """把「哪个座位正由 AI 代打」写进状态包，桌面上要画得出来。

        共享包发给全房（包括观战的），逐人包只发给坐着的人，所以两边都盖一次。
        """
        state["ai_controlled"] = sorted(self.ai_controlled)
        state["spectators"] = len(self.spectators)
        for p in state.get("players", []):
            p["ai_controlled"] = p.get("player_id", "") in self.ai_controlled

    async def sync_from_host(self, server) -> None:
        """向宿主一次要齐「共享包 + 每个座位各看各的」，存进本房。

        客户端那套 net_engine 反查表认的就是宿主发的这串中文枚举，别在这里改名。
        """
        resp = await server.engine_host.call(
                "state", room=self.room_id, viewers=list(self.clients.keys()))
        if resp.get("ok"):
            self.sync_done(resp.get("shared", self.hstate), resp.get("states", {}))
        self._update_prompt_hint()

    def _update_prompt_hint(self) -> None:
        """这一轮该给谁亮倒计时、亮几秒。真正到点动手的是宿主，这里只负责说。"""
        if self.paused:
            ## 暂停期间不催任何人：恢复时靠下一次状态广播重新排。
            self.pending_timeout = {}
            return
        pid = pending_responder(self.hstate)
        if not pid or self._host_drives(pid):
            ## 人机椅子和已托管的座位本来就用不着催玩家
            self.pending_timeout = {}
            return
        offline = pid not in self.clients or pid in self.disconnected
        self.pending_timeout = {
            "player_id": pid,
            "seconds": GameServer.OFFLINE_TIMEOUT if offline else self.prompt_seconds,
        }

    async def push_actions(self, server) -> None:
        """把「这桌该谁动、给多少时间」告诉宿主：人机名单 + 时限。

        宿主里跑的代打用的就是这份名单，所以掉线托管、观战接管、加减人机
        这几个改动座位归属的入口最后都要回到这里过一次。
        """
        seats = [pid for pid in self.seats if self._host_drives(pid)]
        await server.engine_host.call("ai_seats", room=self.room_id, pids=seats)
        by_pid = {}
        for pid in self.seats:
            ## 掉线的真人不会再回来，催得比在线的紧得多，别让整桌等他一分钟
            if pid in self.disconnected:
                by_pid[pid] = GameServer.OFFLINE_TIMEOUT
        await server.engine_host.call("prompt", room=self.room_id,
                                      seconds=self.prompt_seconds, by_pid=by_pid)

    def _host_drives(self, pid: str) -> bool:
        """这一位现在该不该由宿主代打：内置机器人算，挂到 AI 名下的真人座位也算。"""
        return pid.startswith("bot_") or pid in self.ai_controlled

    async def broadcast_game_state(self, server, refresh: bool = True):
        """把宿主的状态包加工一下发给全房：补 is_ready、盖身份、标 AI 代打。"""
        if refresh:
            await self.sync_from_host(server)
        state = copy.deepcopy(self.hstate)
        for p in state.get("players", []):
            pid = p.get("player_id", "")
            p["is_ready"] = pid in self.ready_players or pid.startswith("bot_")
        self._mask_roles(state)
        self._tag_ai_seats(state)
        await self.broadcast({"type": "game_state", "data": state}, server)
        for pid in list(self.clients.keys()):
            owner_state = copy.deepcopy(self.state_for(pid))
            for p in owner_state.get("players", []):
                ppid = p.get("player_id", "")
                p["is_ready"] = ppid in self.ready_players or ppid.startswith("bot_")
            self._mask_roles(owner_state, pid)
            self._tag_ai_seats(owner_state)
            ## 暂停状态跟着状态包一起走：重连的客户端一进来就知道桌子停没停。
            owner_state["paused"] = self.paused
            owner_state["pause_proposer"] = self.pause_proposer
            ## 欠谁一票也写进状态包：投票进行中断线又回来的人要是看不见
            ## 自己那两个按钮，这轮暂停就永远差他那一票。
            if self.pause_proposer != "" and not self.paused:
                vote = dict(server._pause_state(self))
                vote.pop("type", None)
                owner_state["pause_vote"] = vote
            await self.send_to(pid, {"type": "your_state", "data": owner_state}, server)
        if self.phase == "finished":
            if self.room_id not in server._reset_scheduled:
                server._reset_scheduled.add(self.room_id)
                asyncio.ensure_future(server._delayed_reset(self))
        hint = self.pending_timeout
        if hint.get("player_id"):
            await self.send_to(hint["player_id"], {
                "type": "prompt_timeout",
                "player_id": hint["player_id"],
                "seconds": hint["seconds"],
            }, server)


class GameServer:
    ## human_timeout：新房间的默认出牌时限（在线真人有一轮待办时给多少秒，到点替他操作）。
    ## 每个房间还各有一份 room.prompt_seconds，房主能在房间里改，改完只影响这一间。
    DEFAULT_HUMAN_TIMEOUT = DEFAULT_PROMPT_SECONDS
    ## 掉线的真人不会再回来，催得比在线的紧得多，别让整桌等他一分钟。
    OFFLINE_TIMEOUT = 8

    def __init__(self, host="0.0.0.0", port=8765, human_timeout=None,
                 host_port=0, engine_exe="", host_log=None):
        self.host = host
        self.port = port
        self.human_timeout = max(5, int(human_timeout or self.DEFAULT_HUMAN_TIMEOUT))
        self.rooms: dict[str, Room] = {}
        self.player_room: dict[str, str] = {}
        self.player_ws: dict[str, websockets.WebSocketServerProtocol] = {}
        self._reset_scheduled: set[str] = set()
        self.running = True
        ## 规则本体：一个无头 Godot 进程，全服务器只有它算牌。
        ## 事件回调是同步调用的（宿主的读循环里直接 asyncio.ensure_future 起来）。
        self.engine_host = EngineHost(
                port=host_port, exe=engine_exe,
                log_path=default_host_log() if host_log is None else host_log,
                on_event=self._host_event, on_dead=self._host_died)

    # ========== 宿主接缝 ==========

    def _host_fire(self, coro, what: str = "") -> None:
        """不用等回话的宿主调用（撤桌子这类）：炸了只留一行日志。

        直接把 call() 挂在 ensure_future 上，失败时异常没人取，
        Python 会在事件循环里念一句「Future exception was never retrieved」。
        """
        async def _run():
            try:
                await coro
            except Exception as exc:
                print(f"[宿主{what}] {exc}")
        asyncio.ensure_future(_run())

    async def _host_event(self, ev: dict) -> None:
        """宿主推来的事件：牌桌变了（changed）或者有人被托管了（timeout）。

        Python 侧不再有倒计时任务和机器人步进循环 —— 到点动手的都是宿主，
        这里只负责把祂改完的状态包重新广播一次。
        """
        room = self.rooms.get(str(ev.get("room", "")))
        if room is None:
            return
        if ev.get("ev") in ("changed", "timeout"):
            await room.broadcast_game_state(self)

    def _host_died(self, reason: str = "") -> None:
        """宿主没了：先把话说到公屏上，重开交给 run() 那边的看门协程。"""
        print(f"[宿主断开] {reason}")

    async def act(self, room: Room, fn: str, pid: str, args=None) -> dict:
        """替一个座位向宿主按一次按钮，返回引擎的 {"success","message"}。

        客户端只认这两个字段，所以宿主回包缺什么都得在这里补齐，
        不能让 None 一路流到桌面上的「成功/失败」判断里。
        """
        try:
            resp = await self.engine_host.call(
                    "act", room=room.room_id, fn=fn, pid=pid, args=list(args or []))
        except Exception as exc:
            return {"success": False, "message": "引擎宿主没回话（%s）" % exc}
        if not resp.get("ok"):
            return {"success": False, "message": str(resp.get("error", "宿主拒绝了这次操作"))}
        return {"success": bool(resp.get("success")), "message": str(resp.get("message", ""))}

    async def skip_turn(self, room: Room, pid: str) -> bool:
        """踢掉一个座位当前这一轮：观战接管、房主踢人都会用到。"""
        try:
            resp = await self.engine_host.call("skip_turn", room=room.room_id, pid=pid)
        except Exception:
            return False
        return bool(resp.get("success"))

    async def open_room_on_host(self, room: Room) -> None:
        """在宿主那边开一张对应的桌子。"""
        await self.engine_host.call("room_open", room=room.room_id)

    async def host_add_player(self, room: Room, player_id: str, name: str) -> bool:
        resp = await self.engine_host.call("add_player", room=room.room_id,
                                          pid=player_id, name=name)
        return bool(resp.get("added"))

    async def host_remove_player(self, room: Room, player_id: str) -> None:
        ## 通知性质的两件事之一：宿主没回话也不能挡住服务器把人从桌上摘干净，
        ## 本地名册才是真相；宿主重开时桌子会照服务器记着的名单重新铺。
        try:
            await self.engine_host.call("remove_player", room=room.room_id, pid=player_id)
        except Exception as exc:
            print("[撤座没送达] %s：%s" % (player_id, exc))

    async def host_log(self, room: Room, text: str) -> None:
        try:
            await self.engine_host.call("log", room=room.room_id, text=text)
        except Exception as exc:
            print("[公屏没送达] %s" % exc)

    async def host_paused(self, room: Room, on: bool) -> None:
        """暂停/恢复：宿主那边停掉代打与计时，房间这一层的投票照旧归服务器管。"""
        await self.engine_host.call("paused", room=room.room_id, on=bool(on))

    async def start_host(self) -> None:
        """把宿主叫起来并问出武将名单：名单没到手就别开门。

        选将牌面是从这份表里发的，空表会让第一个进房的人收到三张「空武将」。
        """
        global HERO_OFFER_COUNT
        await self.engine_host.start()
        resp = await self.engine_host.call("heroes")
        names = [str(n) for n in (resp.get("names") or [])]
        if not names:
            raise RuntimeError("宿主报回来的武将名单是空的：%s" % resp)
        HEROES[:] = names
        HERO_OFFER_COUNT = max(1, int(resp.get("offer_count") or HERO_OFFER_COUNT))
        print("[引擎宿主] 已连上（端口 %d）：武将 %d 名，每人发 %d 张牌面"
              % (self.engine_host.port, len(HEROES), HERO_OFFER_COUNT))

    async def _rebuild_rooms(self) -> None:
        """宿主重开之后，按服务器记着的名单把每张桌子铺回去。"""
        for room in list(self.rooms.values()):
            await self.engine_host.call("room_open", room=room.room_id)
            for pid, name in list(room.client_names.items()):
                await self.engine_host.call("add_player", room=room.room_id,
                                           pid=pid, name=name)
            ## 旧牌局跟着旧进程一起没了：状态包清空，等宿主重新报回来。
            room.hstate = {"phase": "waiting", "players": [], "seat_order": []}
            room.pstates.clear()
            room.ai_controlled.clear()
            room.disconnected.clear()
            room.paused = False
            self._clear_pause_vote(room)
            room.ready_players = {pid for pid in room.clients if pid.startswith("bot_")}
            await self.host_log(room, "引擎宿主重启，这一桌回到了大厅")
            await room.push_actions(self)
            await room.broadcast({"type": "return_to_lobby"}, self)
            await room.broadcast_game_state(self)
        print("[宿主重开] %d 张桌子已铺回" % len(self.rooms))

    async def _watch_host(self) -> None:
        """宿主没了就重开一个。

        对局本身保不住——引擎状态活在那个进程里，进程死了牌局就散了。
        能留住的是座位：名单服务器记着，重开后照原样坐回桌上，
        客户端下一包状态看到的是人还在、桌子回了大厅，而不是整间房凭空消失。
        """
        while self.running:
            await asyncio.sleep(2)
            if self.engine_host.alive or self.engine_host.starting:
                continue
            try:
                await self.engine_host.restart()
            except Exception as exc:
                print("[宿主重开失败] %s" % exc)
                continue
            await self._rebuild_rooms()

    def _room_has_real_players(self, room: Room) -> bool:
        """这房间还值不值得留着。

        坐着的人算，光剩 AI 互打的桌子不算——但有人在观战就说明这局还有人看，
        桌子得留着让他（以及随时可能进来接管的人）待得下去。
        """
        return (any(not pid.startswith("bot_") for pid in room.clients)
                or bool(room.spectators))

    # ========== 暂停投票 ==========

    def _pause_voters(self, room: Room) -> list[str]:
        """该投票的座位：还在线的真人。

        机器人跟着人类走，用不着投票；掉线的真人投不出票，把他算进分母
        等于让暂停永远通过不了——暂停本来就是给坐在屏幕前的人用的。
        """
        return [pid for pid in room.clients
                if not pid.startswith("bot_") and pid not in room.disconnected]

    def _all_agreed(self, room: Room) -> bool:
        voters = self._pause_voters(room)
        return bool(voters) and all(room.pause_votes.get(pid) for pid in voters)

    def _may_pause(self, room: Room, player_id: str) -> bool:
        """暂停这套按钮只归座位上的真人。

        观战席也在 room 里，收得到每一条 pause 广播，但他没上桌：
        让他发起暂停、否决投票或者点继续，等于观众替全桌改了局面。
        """
        return player_id in self._pause_voters(room)

    def _pause_state(self, room: Room) -> dict:
        voters = self._pause_voters(room)
        waiting = [pid for pid in voters if not room.pause_votes.get(pid)]
        return {
            "type": "pause_state",
            "paused": room.paused,
            "proposer": room.pause_proposer,
            "proposer_name": room.client_names.get(room.pause_proposer, ""),
            "waiting": waiting,
            "names": {pid: room.client_names.get(pid, "玩家") for pid in voters},
            "voted": len(voters) - len(waiting),
            "total": len(voters),
        }

    async def _publish_pause(self, room: Room):
        await room.broadcast(self._pause_state(room), self)

    async def _set_paused(self, room: Room, on: bool) -> None:
        """暂停真正落地：宿主那边停代打、停计时，这边的倒计时提示一起擦掉。

        房间自己记一份 paused（发状态包时要盖在 your_state 上），
        宿主记的是「别再推进这张桌」——两边都得改，只改一边就会出现
        「客户端显示暂停、人机还在出牌」。
        """
        room.paused = bool(on)
        room._update_prompt_hint()
        await self.host_paused(room, on)

    def _clear_pause_vote(self, room: Room):
        room.pause_proposer = ""
        room.pause_votes = {}

    def _remove_room(self, room: Room, reason: str):
        for pid in list(room.clients.keys()):
            ws = room.clients.get(pid)
            if ws:
                asyncio.ensure_future(self._send_to_ws(ws, {
                    "type": "room_closed",
                    "reason": reason,
                }))
            room.ready_players.discard(pid)
            if pid in self.player_room:
                del self.player_room[pid]
            if pid in self.player_ws:
                del self.player_ws[pid]
        ## 中途退出、挂在 AI 名下的座位早就不在 clients 里了，登记表要单独擦：
        ## 房间都没了，不能让这些名字还指向它。
        for pid in list(room.disconnected.keys()):
            self.player_room.pop(pid, None)
            self.player_ws.pop(pid, None)
        room.disconnected.clear()
        room.ai_controlled.clear()
        for pid, ws in list(room.spectators.items()):
            if ws:
                asyncio.ensure_future(self._send_to_ws(ws, {
                    "type": "room_closed",
                    "reason": reason,
                }))
            self.player_room.pop(pid, None)
            self.player_ws.pop(pid, None)
        room.spectators.clear()
        room.spectator_names.clear()
        if room.room_id in self.rooms:
            del self.rooms[room.room_id]
        self._reset_scheduled.discard(room.room_id)
        ## 宿主那张桌子跟着一起撤：房间没了还留着一份引擎状态，
        ## 迟早内存里堆满没人看的牌局。
        self._host_fire(self.engine_host.call("room_close", room=room.room_id), "撤桌")
        print(f"[{reason}] {room.room_name}")

    def _find_player_by_ws(self, ws) -> str | None:
        for pid, w in self.player_ws.items():
            if w is ws:
                return pid
        return None

    def _find_room_by_name(self, name: str) -> Room | None:
        for room in self.rooms.values():
            if room.room_name == name:
                return room
        return None

    def _room_list(self):
        return [room.info() for room in self.rooms.values()]

    async def _drop_connection(self, room: Room, player_id: str):
        """发包时发现连接已经死了：观战的从观战席摘掉，坐着的走正常离房流程。"""
        if player_id in room.spectators:
            await self._remove_spectator(room, player_id)
            return
        await self._disconnect_from_room(room, player_id)

    async def _join_as_spectator(self, room: Room, websocket, player_name: str):
        """牌局打到一半进来的人：给一张观战席，不占座位。

        中途插进座位等于把别人的武将、手牌、身份分一半出去，所以观战的
        收不到逐人包（那张椅子上还没有主人），只跟着公屏看全桌明牌。
        等谁中途退出把位子挂给 AI，他就能 take_over 上桌接着打。
        """
        spectator_id = "spec_" + str(uuid.uuid4().hex[:8])
        room.spectators[spectator_id] = websocket
        room.spectator_names[spectator_id] = player_name
        self.player_room[spectator_id] = room.room_id
        self.player_ws[spectator_id] = websocket
        await self._send_to_ws(websocket, {
            "type": "room_joined",
            "room_id": room.room_id,
            "room_name": room.room_name,
            "player_id": spectator_id,
            "host_id": room.host_id,
            "is_host": False,
            "announcement": room.announcement,
            "mode": room.mode,
            "mode_text": room.mode_text(),
            "mode_seats": ROOM_MODES[room.mode]["seats"],
            "mode_min_seats": ROOM_MODES[room.mode]["min_seats"],
            "prompt_seconds": room.prompt_seconds,
            # 观战的不选将：没有牌面、没有重抽，也没有用于断线重连的凭证。
            "spectating": True,
            "hero_choices": [],
            "rerolls_left": 0,
            "token": "",
            # 正由 AI 代打的位子就是观战面板上的接管入口。
            "takeover": sorted(room.ai_controlled),
        })
        await room.broadcast({
            "type": "spectator_joined",
            "player_id": spectator_id,
            "name": player_name,
            "count": len(room.spectators),
        }, self)
        ## 现成的桌面包只在他进来这一刻发一次：后面的改动由公屏广播接手。
        await room.sync_from_host(self)
        state = copy.deepcopy(room.hstate)
        room._mask_roles(state)
        room._tag_ai_seats(state)
        state["paused"] = room.paused
        await self._send_to_ws(websocket, {"type": "game_state", "data": state})
        await room.send_chat_log(spectator_id, self)
        print(f"[观战] {player_name} 进入 {room.room_name}（{len(room.spectators)} 人观看）")
        ## 观战席编号要交回给连接循环：这个人在这条连接上后续说的每句话，
        ## 都得知道他是坐在这张桌子的观战席上。
        return spectator_id

    async def _remove_spectator(self, room: Room, player_id: str):
        name = room.spectator_names.pop(player_id, "")
        room.spectators.pop(player_id, None)
        self.player_room.pop(player_id, None)
        self.player_ws.pop(player_id, None)
        await room.broadcast({
            "type": "spectator_left",
            "player_id": player_id,
            "name": name,
            "count": len(room.spectators),
        }, self)

    async def _disconnect_from_room(self, room: Room, player_id: str):
        if player_id not in room.clients and player_id not in room.seats:
            return
        name = room.client_names.get(player_id, "未知")
        room.clients.pop(player_id, None)
        room.client_names.pop(player_id, None)
        room.ready_players.discard(player_id)
        room.player_heroes.pop(player_id, None)
        room.hero_offers.pop(player_id, None)
        room.hero_rerolls.pop(player_id, None)
        room.ai_controlled.discard(player_id)
        await self.host_remove_player(room, player_id)
        room.disconnected.pop(player_id, None)
        ## 走人都走到这份上了，重连凭证也该一起作废：留着它，被踢的人手里
        ## 还攥着一张能对上房间名号的旧票，下次进房就该说不清了。
        room.tokens.pop(player_id, None)

        if player_id in self.player_room:
            del self.player_room[player_id]
        if player_id in self.player_ws:
            del self.player_ws[player_id]

        if not self._room_has_real_players(room):
            self._remove_room(room, "房间关闭")
            return

        if room.host_id == player_id or room.host_id not in room.clients:
            next_host = next((pid for pid in room.clients if not pid.startswith("bot_")), None)
            if next_host is None:
                self._remove_room(room, "房间关闭")
                return
            room.host_id = next_host

        await room.broadcast({
            "type": "player_left",
            "player_id": player_id,
            "name": name,
            "host": room.host_id,
            "count": room.player_count,
        }, self)
        await room.broadcast_game_state(self)
        print(f"[断开] {name} 离开房间 {room.room_name} (剩余: {room.player_count})")

    async def handle_client(self, websocket):
        player_id = None
        try:
            async for raw_message in websocket:
                try:
                    message = json.loads(raw_message)
                except json.JSONDecodeError:
                    continue

                msg_type = message.get("type", "")

                _room = self._get_player_room(player_id) if player_id else None
                ## 观战席是「看得见、动不了」的位置：牌桌上的出牌响应、房间里的
                ## 准备选将开桌，都得先有把椅子才谈得上。take_over 不在其列——
                ## 那正是他拿椅子的门。
                if (_room is not None and player_id in _room.spectators
                        and msg_type in GAME_ACTION_TYPES | ROOM_SEAT_TYPES):
                    await self._send_to_ws(websocket, {
                        "type": "error",
                        "message": "观战席不能动手，先接管一个座位再说",
                    })
                    continue

                if msg_type in GAME_ACTION_TYPES:
                    ## 暂停时牌局冻住：谁的出牌/响应都不进引擎，只有【继续】能解冻。
                    if _room is not None and _room.paused:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "对局已暂停，点【继续】再接着打",
                        })
                        continue

                if msg_type == "get_rooms":
                    await self._send_to_ws(websocket, {
                        "type": "room_list",
                        "rooms": self._room_list(),
                    })

                elif msg_type == "create_room":
                    if self._find_player_by_ws(websocket):
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "你已经在房间中，请先离开当前房间",
                        })
                        continue
                    name = message.get("name", "").strip()[:20]
                    if not name:
                        name = f"房间{uuid.uuid4().hex[:4]}"
                    if self._find_room_by_name(name):
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": f"房间名 '{name}' 已存在",
                        })
                        continue

                    player_name = message.get("player_name", "玩家").strip()[:12]
                    if not player_name:
                        player_name = "玩家"
                    ## 建房时写错模式不报错，归一到身份局；别名（team）落到对应的档。
                    mode = normalize_mode(message.get("mode", DEFAULT_MODE))
                    ## 公开房不带锁；私人房必须设密码。只留 16 字：它把的是门，
                    ## 不是加密层，真拿来存口令的人得失望了。
                    public = bool_of(message.get("public", True))
                    password = str(message.get("password", "")).strip()[:16]
                    if public:
                        password = ""
                    elif not password:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "私人房间需要设置密码（最多 16 字）",
                            "code": "bad_password",
                        })
                        continue
                    player_id = str(uuid.uuid4())[:8]
                    room_id = uuid.uuid4().hex[:8]

                    room = Room(room_id, name, player_id)
                    room.mode = mode
                    room.public = public
                    room.password = password
                    ## 命令行 --timeout 给的是「新房子的默认时限」，
                    ## 房主之后随时能在房间里改，改完不再回头看启动参数。
                    room.prompt_seconds = self.human_timeout
                    room.clients[player_id] = websocket
                    room.client_names[player_id] = player_name
                    ## 宿主那边同步开一张桌子、让房主坐下：名号活在这里，牌局活在那里。
                    await self.open_room_on_host(room)
                    await self.host_add_player(room, player_id, player_name)
                    offer = room.deal_hero_offer(player_id)
                    self.rooms[room_id] = room
                    self.player_room[player_id] = room_id
                    self.player_ws[player_id] = websocket
                    token = uuid.uuid4().hex[:16]
                    room.tokens[player_id] = token

                    await self._send_to_ws(websocket, {
                        "type": "room_created",
                        "room_id": room_id,
                        "room_name": name,
                        "player_id": player_id,
                        "host_id": player_id,
                        "is_host": True,
                        "announcement": "",
                        "public": public,
                        "locked": bool(password),
                        "mode": mode,
                        "mode_text": room.mode_text(),
                        "mode_seats": ROOM_MODES[mode]["seats"],
                        "mode_min_seats": ROOM_MODES[mode]["min_seats"],
                        "prompt_seconds": room.prompt_seconds,
                        "hero_choices": offer,
                        "rerolls_left": room.rerolls_left(player_id),
                        "token": token,
                    })
                    await room.broadcast_game_state(self)
                    print(f"[创建房间] {name} by {player_name}")

                elif msg_type == "reconnect":
                    room_name = message.get("room_name", "").strip()
                    pid = message.get("player_id", "")
                    token = message.get("token", "")
                    room = self._find_room_by_name(room_name)
                    if (not room or not pid or room.tokens.get(pid) != token
                            or pid not in room.disconnected):
                        await self._send_to_ws(websocket, {
                            "type": "error", "message": "重连失败：凭证无效或已过期",
                        })
                        continue
                    ## 掉线那阵子是 AI 在替他出牌，人回来就把操作权还回去。
                    room.disconnected.pop(pid, None)
                    room.ai_controlled.discard(pid)
                    room.clients[pid] = websocket
                    self.player_room[pid] = room.room_id
                    self.player_ws[pid] = websocket
                    player_id = pid
                    await self._send_to_ws(websocket, {
                        "type": "reconnected",
                        "player_id": pid,
                        "room_id": room.room_id,
                        "room_name": room.room_name,
                        "host_id": room.host_id,
                        "is_host": pid == room.host_id,
                        "hero_choices": room.hero_offers.get(pid, []),
                        "rerolls_left": room.rerolls_left(pid),
                        # 断线前选过的武将服务器还记着，回房要原样恢复
                        "hero_name": room.player_heroes.get(pid, ""),
                        "mode": room.mode,
                        "mode_text": room.mode_text(),
                        "mode_seats": ROOM_MODES[room.mode]["seats"],
                        "mode_min_seats": ROOM_MODES[room.mode]["min_seats"],
                        "prompt_seconds": room.prompt_seconds,
                        "token": token,
                        "public": room.public,
                        "locked": bool(room.password),
                    })
                    await room.broadcast({
                        "type": "player_reconnected",
                        "player_id": pid,
                        "name": room.client_names.get(pid, "未知"),
                        "text": "%s 回来了，座位还给他" % room.client_names.get(pid, "玩家"),
                        "ai_controlled": sorted(room.ai_controlled),
                    }, self)
                    ## 人回来了就把这把椅子从 AI 名下收回来，宿主得立刻收到新名单
                    await room.push_actions(self)
                    await room.broadcast_game_state(self)
                    await room.send_chat_log(pid, self)
                    print(f"[重连] {room.client_names.get(pid)} 回到 {room.room_name}")

                elif msg_type == "join_room":
                    if self._find_player_by_ws(websocket):
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "你已经在房间中，请先离开当前房间",
                        })
                        continue
                    room_name = message.get("room_name", "").strip()
                    player_name = message.get("player_name", "玩家").strip()[:12]
                    if not player_name:
                        player_name = "玩家"

                    room = self._find_room_by_name(room_name)
                    if not room:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": f"找不到房间 '{room_name}'",
                        })
                        continue

                    ## 先过门再谈坐哪：牌桌上的事（满了、开打了）没必要让没密码的人知道。
                    ## 观战也走这一道——私人房的意思就是「不报密码什么都看不见」。
                    if room.password and str(message.get("password", "")) != room.password:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "code": "bad_password",
                            "message": "房间密码不正确",
                        })
                        continue

                    if room.phase == "playing":
                        ## 开桌之后照样进得来，但进来是看不是坐：中途插座位等于把别人
                        ## 的武将、手牌、身份都分一半出去。想上桌，等这局打完回大厅，
                        ## 或者接管一个正在由 AI 代打的位子（见 take_over）。
                        player_id = await self._join_as_spectator(room, websocket, player_name)
                        continue

                    if room.phase == "finished":
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "游戏已结束，请稍后再加入",
                        })
                        continue

                    if not room.joinable():
                        ## 2V2 只有四把椅子，身份局最多八把。坐不下要说清楚原因，
                        ## 大厅列表上那句「座位满了」就是照着这里画的。
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "座位已经坐满了（%d/%d），等这一局打完或另开一房"
                            % (room.seat_count(), room.seat_cap()),
                        })
                        continue

                    player_id = str(uuid.uuid4())[:8]
                    ## 椅子最终以宿主那张桌子为准：这里说坐不下，多半是状态包慢了一拍
                    ## （刚好有人开了桌），不能让人以为已经坐上去了。
                    if not await self.host_add_player(room, player_id, player_name):
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "座位刚被占走或牌局已开始，回大厅刷新一下再试",
                        })
                        continue
                    room.clients[player_id] = websocket
                    room.client_names[player_id] = player_name
                    offer = room.deal_hero_offer(player_id)
                    self.player_room[player_id] = room.room_id
                    self.player_ws[player_id] = websocket
                    token = uuid.uuid4().hex[:16]
                    room.tokens[player_id] = token

                    await self._send_to_ws(websocket, {
                        "type": "room_joined",
                        "room_id": room.room_id,
                        "room_name": room.room_name,
                        "player_id": player_id,
                        "host_id": room.host_id,
                        "is_host": player_id == room.host_id,
                        "announcement": room.announcement,
                        "public": room.public,
                        "locked": bool(room.password),
                        "mode": room.mode,
                        "mode_text": room.mode_text(),
                        "mode_seats": ROOM_MODES[room.mode]["seats"],
                        "mode_min_seats": ROOM_MODES[room.mode]["min_seats"],
                        "prompt_seconds": room.prompt_seconds,
                        "hero_choices": offer,
                        "rerolls_left": room.rerolls_left(player_id),
                        "token": token,
                    })
                    await room.broadcast({
                        "type": "player_joined",
                        "player_id": player_id,
                        "name": player_name,
                        "count": room.player_count,
                        "host": room.host_id,
                    }, self)
                    await room.broadcast_game_state(self)
                    await room.send_chat_log(player_id, self)
                    print(f"[加入房间] {player_name} -> {room.room_name} (共{room.player_count}人)")

                elif msg_type == "take_over":
                    room = self._get_player_room(player_id)
                    if not room:
                        await self._send_to_ws(websocket, {
                            "type": "error", "message": "先加入房间再谈接管",
                        })
                        continue
                    seat = str(message.get("seat", ""))
                    if player_id in room.clients:
                        await self._send_to_ws(websocket, {
                            "type": "error", "message": "你已经坐在桌上了，接不了别人的管",
                        })
                        continue
                    if player_id not in room.spectators:
                        await self._send_to_ws(websocket, {
                            "type": "error", "message": "你没在观战，接管不了座位",
                        })
                        continue
                    ## 只认正由 AI 代打的那几个位子：别人的座位不是空椅子。
                    if seat not in room.ai_controlled:
                        await self._send_to_ws(websocket, {
                            "type": "error", "message": "那个座位现在没人退出，接不了管",
                        })
                        continue
                    if room.phase != "playing":
                        await self._send_to_ws(websocket, {
                            "type": "error", "message": "这一局打完了，回大厅再上桌",
                        })
                        continue
                    watcher = room.spectator_names.get(player_id, "玩家")
                    old_name = room.client_names.get(seat, "玩家")
                    ## 观战席摘掉、换上那张椅子：座位号、身份、手牌、已选的武将原样接手，
                    ## 接管的人不是新玩家，而是这个座位的新主人。
                    room.spectators.pop(player_id, None)
                    room.spectator_names.pop(player_id, None)
                    self.player_room.pop(player_id, None)
                    self.player_ws.pop(player_id, None)
                    room.ai_controlled.discard(seat)
                    room.disconnected.pop(seat, None)
                    room.clients[seat] = websocket
                    room.client_names[seat] = watcher
                    player_id = seat
                    token = uuid.uuid4().hex[:16]
                    room.tokens[seat] = token
                    self.player_room[seat] = room.room_id
                    self.player_ws[seat] = websocket
                    ## 牌位上的名字归新主人，公屏记一句谁接了谁
                    await self.engine_host.call("rename", room=room.room_id,
                                               pid=seat, name=watcher)
                    await self.host_log(room, "%s 接管了 %s 的座位" % (watcher, old_name))
                    await self._send_to_ws(websocket, {
                        "type": "took_over",
                        "player_id": seat,
                        "room_id": room.room_id,
                        "room_name": room.room_name,
                        "host_id": room.host_id,
                        "is_host": seat == room.host_id,
                        "mode": room.mode,
                        "mode_text": room.mode_text(),
                        "mode_seats": ROOM_MODES[room.mode]["seats"],
                        "mode_min_seats": ROOM_MODES[room.mode]["min_seats"],
                        "prompt_seconds": room.prompt_seconds,
                        "hero_name": room.player_heroes.get(seat, ""),
                        "token": token,
                        "takeover": sorted(room.ai_controlled),
                    })
                    await room.broadcast({
                        "type": "player_took_over",
                        "player_id": seat,
                        "name": watcher,
                        "old_name": old_name,
                        "text": "%s 接管了 %s 的座位，继续打" % (watcher, old_name),
                        "takeover": sorted(room.ai_controlled),
                    }, self)
                    ## 这把椅子从 AI 手里回到真人手里：代打名单要先改，
                    ## 不然宿主还会接着替他出牌。
                    await room.push_actions(self)
                    await room.broadcast_game_state(self)
                    await room.send_chat_log(seat, self)
                    print(f"[接管座位] {watcher} 接手 {old_name}（{room.room_name}）")

                elif msg_type == "chat":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    ## 观战席的人不在 client_names 里：照原样查会得到一串
                    ## 「未知：666」，既认不出是谁，也看不出来他根本没上桌。
                    if player_id in room.spectator_names:
                        name = "观众·" + room.spectator_names[player_id]
                    else:
                        name = room.client_names.get(player_id, "未知")
                    text = message.get("text", "").strip()[:200]
                    if text:
                        chat_msg = {
                            "type": "chat",
                            "player_id": player_id,
                            "name": name,
                            "text": text,
                        }
                        room.chat_log.append(chat_msg)
                        if len(room.chat_log) > 100:
                            room.chat_log = room.chat_log[-100:]
                        await room.broadcast(chat_msg, self)

                elif msg_type == "pause_request":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if room.phase != "playing":
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "没在牌局里，不用暂停",
                        })
                        continue
                    if not self._may_pause(room, player_id):
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "暂停是给座位上的人用的，观战席按不了",
                        })
                        continue
                    if not room.paused:
                        name = room.client_names.get(player_id, "有人")
                        room.pause_proposer = player_id
                        room.pause_votes = {player_id: True}
                        if self._all_agreed(room):
                            await self._set_paused(room, True)
                            await room.broadcast({
                                "type": "pause_notice",
                                "text": "%s 发起暂停，全房同意，牌局暂停" % name,
                            }, self)
                        else:
                            await room.broadcast({
                                "type": "pause_notice",
                                "text": "%s 请求暂停，等其他玩家表态" % name,
                            }, self)
                    await self._publish_pause(room)

                elif msg_type == "pause_vote":
                    room = self._get_player_room(player_id)
                    if not room or room.paused or not room.pause_proposer:
                        continue
                    ## 先认人再看票：否决那一支要是不过滤，随便一个局外人递个
                    ## accept=false 就能把全桌正在进行的投票抹掉。
                    if not self._may_pause(room, player_id):
                        continue
                    name = room.client_names.get(player_id, "有人")
                    if not bool(message.get("accept", True)):
                        self._clear_pause_vote(room)
                        await room.broadcast({
                            "type": "pause_notice",
                            "text": "%s 不同意暂停，继续牌局" % name,
                        }, self)
                        await self._publish_pause(room)
                        continue
                    room.pause_votes[player_id] = True
                    if self._all_agreed(room):
                        await self._set_paused(room, True)
                        await room.broadcast({
                            "type": "pause_notice",
                            "text": "全房同意，牌局暂停",
                        }, self)
                        await room.broadcast_game_state(self)
                    await self._publish_pause(room)

                elif msg_type == "pause_resume":
                    room = self._get_player_room(player_id)
                    if not room or not room.paused:
                        continue
                    if not self._may_pause(room, player_id):
                        continue
                    name = room.client_names.get(player_id, "有人")
                    self._clear_pause_vote(room)
                    await self._set_paused(room, False)
                    await room.broadcast({
                        "type": "pause_notice",
                        "text": "%s 点了继续，牌局恢复" % name,
                    }, self)
                    ## 恢复要靠状态广播把托管与机器人重新排上表
                    await room.push_actions(self)
                    await room.broadcast_game_state(self)
                    await self._publish_pause(room)

                elif msg_type == "add_bot":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id != room.host_id:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "只有房主能添加机器人",
                        })
                        continue
                    if room.phase == "playing":
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "游戏进行中，无法添加机器人",
                        })
                        continue
                    if room.phase == "finished":
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "游戏已结束，请稍后再添加",
                        })
                        continue
                    bot_name = message.get("bot_name", "").strip()[:12]
                    if not bot_name:
                        existing_names = set(room.client_names.values())
                        bot_idx = 1
                        while f"机器人{bot_idx}" in existing_names:
                            bot_idx += 1
                        bot_name = f"机器人{bot_idx}"
                    else:
                        existing_names = set(room.client_names.values())
                        if bot_name in existing_names:
                            await self._send_to_ws(websocket, {
                                "type": "error",
                                "message": f"名称 '{bot_name}' 已被使用",
                            })
                            continue

                    bot_id = "bot_" + uuid.uuid4().hex[:6]
                    ## 能不能坐问的是宿主：它按引擎的座位上限（MAX_SEATS）答话。
                    if not await self.host_add_player(room, bot_id, bot_name):
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "这张桌子坐满了（%d/%d），加不了机器人"
                                       % (room.seat_count(), MAX_SEATS),
                        })
                        continue
                    room.clients[bot_id] = None
                    room.client_names[bot_id] = bot_name
                    room.ready_players.add(bot_id)
                    bot_hero = room.bot_hero(bot_id)

                    await room.broadcast({
                        "type": "player_joined",
                        "player_id": bot_id,
                        "name": bot_name,
                        "count": room.player_count,
                        "host": room.host_id,
                        "is_bot": True,
                        "hero_name": bot_hero,
                    }, self)
                    await room.broadcast_game_state(self)
                    print(f"[添加机器人] {bot_name} -> {room.room_name}")

                elif msg_type == "remove_bot":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id != room.host_id:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "只有房主能移除机器人",
                        })
                        continue
                    bot_id = message.get("bot_id")
                    if bot_id and bot_id in room.clients and bot_id.startswith("bot_"):
                        bot_name = room.client_names.get(bot_id, "机器人")
                        del room.clients[bot_id]
                        if bot_id in room.client_names:
                            del room.client_names[bot_id]
                        room.ready_players.discard(bot_id)
                        room.hero_offers.pop(bot_id, None)
                        room.player_heroes.pop(bot_id, None)
                        await self.host_remove_player(room, bot_id)
                        await room.broadcast({
                            "type": "player_left",
                            "player_id": bot_id,
                            "name": bot_name,
                            "host": room.host_id,
                            "count": room.player_count,
                        }, self)
                        await room.broadcast_game_state(self)

                elif msg_type == "set_ready":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id.startswith("bot_"):
                        continue
                    if player_id in room.ready_players:
                        room.ready_players.discard(player_id)
                        is_ready = False
                    else:
                        room.ready_players.add(player_id)
                        is_ready = True
                    await room.broadcast({
                        "type": "player_ready_changed",
                        "player_id": player_id,
                        "is_ready": is_ready,
                    }, self)

                elif msg_type == "kick_player":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id != room.host_id:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "只有房主能踢人",
                        })
                        continue
                    target_id = str(message.get("target_id", "") or "")
                    if not target_id:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "没说要踢谁",
                        })
                        continue
                    if target_id == player_id:
                        ## 原来这里是闷着不响的：房主点错自己，屏幕上什么都没有，
                        ## 只会以为「踢出这颗按钮坏了」。
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "不能把自己踢出房间，要走就用「离开房间」",
                        })
                        continue
                    ## 认的是「坐在桌上的椅子」，不是「此刻连着网的连接」：
                    ## 掉线后被 AI 代打的椅子早就不在 clients 里了，房主要撤的恰恰是他。
                    if (target_id not in room.clients and target_id not in room.client_names
                            and target_id not in room.seats):
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "%s 不在这个房间里，可能已经走了" % target_id,
                        })
                        continue
                    if (room.phase == "playing"
                            and str(room.hstate.get("current_player_id", "")) == target_id):
                        ## 正轮到他动手：先把这一轮踢掉，再把人从桌上撤下，
                        ## 反过来做的话宿主会拿一个已经不存在的座位继续推进。
                        await self.skip_turn(room, target_id)
                    if target_id.startswith("bot_"):
                        bot_name = room.client_names.get(target_id, "机器人")
                        room.clients.pop(target_id, None)
                        room.client_names.pop(target_id, None)
                        room.ready_players.discard(target_id)
                        room.hero_offers.pop(target_id, None)
                        room.player_heroes.pop(target_id, None)
                        await self.host_remove_player(room, target_id)
                        self.player_ws.pop(target_id, None)
                        await room.broadcast({
                            "type": "player_left",
                            "player_id": target_id,
                            "name": bot_name,
                            "host": room.host_id,
                            "count": room.player_count,
                        }, self)
                        await room.push_actions(self)
                        await room.broadcast_game_state(self)
                    else:
                        target_name = room.client_names.get(target_id, "未知")
                        target_ws = room.clients.get(target_id)
                        if target_ws:
                            await self._send_to_ws(target_ws, {
                                "type": "kicked",
                                "message": "你被房主踢出了房间",
                            })
                            try:
                                await target_ws.close()
                            except Exception:
                                pass
                        await self._disconnect_from_room(room, target_id)
                        if room.room_id in self.rooms:
                            await room.push_actions(self)
                        print(f"[踢出] {target_name} 被踢出 {room.room_name}")

                elif msg_type == "set_announcement":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id != room.host_id:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "只有房主能设置公告",
                        })
                        continue
                    text = message.get("text", "").strip()[:200]
                    room.announcement = text
                    await room.broadcast({
                        "type": "announcement_updated",
                        "text": text,
                    }, self)

                elif msg_type == "set_mode":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id != room.host_id:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "只有房主能切换模式",
                        })
                        continue
                    if room.phase != "waiting":
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "回到房间大厅后才能切换模式",
                        })
                        continue
                    mode = str(message.get("mode", ""))
                    if not room.set_mode(mode):
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": f"没有这种模式：{mode}",
                        })
                        continue
                    await room.broadcast({
                        "type": "room_mode_changed",
                        "mode": room.mode,
                        "mode_text": room.mode_text(),
                        "mode_seats": ROOM_MODES[room.mode]["seats"],
                        "mode_min_seats": ROOM_MODES[room.mode]["min_seats"],
                    }, self)
                    print(f"[切换模式] {room.room_name} → {room.mode_text()}")

                elif msg_type == "set_prompt_timeout":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id != room.host_id:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "只有房主能改出牌时限",
                        })
                        continue
                    try:
                        seconds = int(message.get("seconds"))
                    except (TypeError, ValueError):
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "出牌时限要填整数秒",
                        })
                        continue
                    if not PROMPT_SECONDS_MIN <= seconds <= PROMPT_SECONDS_MAX:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "出牌时限只能在 %d~%d 秒之间"
                                       % (PROMPT_SECONDS_MIN, PROMPT_SECONDS_MAX),
                        })
                        continue
                    room.prompt_seconds = seconds
                    ## 正在倒的那一轮也按新数重排：把时限重新下发一次，
                    ## 宿主拿到新尺子会把这一轮的计时起点挪掉。
                    await room.push_actions(self)
                    who = room.client_names.get(player_id, "房主")
                    await self.host_log(room, "%s 把出牌时限改成了 %d 秒" % (who, seconds))
                    await room.broadcast({
                        "type": "prompt_timeout_changed",
                        "seconds": seconds,
                        "player_id": player_id,
                    }, self)
                    ## 跟着播一次状态：里面那条 prompt_timeout 才是给此刻被催的人的。
                    await room.broadcast_game_state(self)
                    print(f"[出牌时限] {room.room_name} → {seconds}s")

                elif msg_type == "select_hero":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id.startswith("bot_"):
                        continue
                    hero_name = message.get("hero_name", "").strip()
                    offer = room.hero_offers.get(player_id, [])
                    if hero_name not in offer:
                        ## 选将改成三张牌面选一张：没发到自己手里的名字一律不认，
                        ## 老客户端乱传也在这里被挡下（牌面只来自 HEROES，不用再查表）。
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "只能从发到的三张牌面里选：" + "、".join(offer),
                        })
                        continue
                    taken = [
                        h for pid, h in room.player_heroes.items()
                        if pid != player_id and pid in room.clients
                    ]
                    if hero_name in taken:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": f"武将 {hero_name} 已被其他玩家选择",
                        })
                        continue
                    room.player_heroes[player_id] = hero_name
                    await self._send_to_ws(websocket, {
                        "type": "hero_selected",
                        "hero_name": hero_name,
                        "player_id": player_id,
                    })
                    await room.broadcast({
                        "type": "player_hero_changed",
                        "player_id": player_id,
                        "hero_name": hero_name,
                    }, self)

                elif msg_type == "reroll_hero":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id.startswith("bot_"):
                        continue
                    ## 次数由服务器记账：客户端只报「我要换一批」，新牌面发出去了才算扣掉。
                    offer, left = room.reroll_hero_offer(player_id)
                    if not offer:
                        await self._send_to_ws(websocket, {
                            "type": "error", "message": "重抽次数已经用完了",
                        })
                        continue
                    await self._send_to_ws(websocket, {
                        "type": "hero_choices", "choices": offer, "rerolls_left": left,
                    })
                    await room.broadcast({
                        "type": "player_hero_changed",
                        "player_id": player_id,
                        "hero_name": "",
                    }, self)
                    await room.broadcast({
                        "type": "player_ready_changed",
                        "player_id": player_id,
                        "is_ready": False,
                    }, self)
                    print(f"[重抽武将] {room.client_names.get(player_id)} 剩 {left} 次")

                elif msg_type == "start_game":
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    if player_id != room.host_id:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "只有房主能开始游戏",
                        })
                        continue
                    total = room.player_count
                    if total < 2:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "至少需要2名玩家才能开始",
                        })
                        continue
                    if total > 8:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "最多支持8名玩家，请先移除多余玩家",
                        })
                        continue
                    not_ready = [
                        room.client_names.get(pid, "未知")
                        for pid in room.clients
                        if not pid.startswith("bot_") and pid not in room.ready_players
                    ]
                    if not_ready:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": f"还有玩家未准备: {', '.join(not_ready)}",
                        })
                        continue

                    flags = start_flags(room.mode, total)
                    if not flags["ok"]:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": flags["error"],
                        })
                        continue
                    ## 新的一局从「没在暂停」开始，上一局残留的投票不该跟着进牌桌
                    room.paused = False
                    self._clear_pause_vote(room)
                    try:
                        resp = await self.engine_host.call(
                                "start", room=room.room_id,
                                brawl=flags["brawl_mode"],
                                hero_choices=room.player_heroes,
                                team=flags["team_mode"],
                                team_open=flags["team_open"])
                    except Exception as exc:
                        await self._send_to_ws(websocket, {
                            "type": "error",
                            "message": "牌桌没开起来（引擎宿主没回话：%s）" % exc,
                        })
                        continue
                    if resp.get("started"):
                        room.ready_players.clear()
                        for pid in room.clients:
                            if pid.startswith("bot_"):
                                room.ready_players.add(pid)
                        mode_text = flags["mode_text"]
                        secret = await room.announce_roles_secret(self)
                        ## 代打名单与时限现在才真正交出去：开局之前桌上没有机器人，
                        ## 现在有了，宿主得知道哪几把椅子该它替着按。
                        await room.push_actions(self)
                        await room.broadcast({
                            "type": "game_started",
                            "brawl_mode": flags["brawl_mode"],
                            "team_mode": flags["team_mode"],
                            "team_open": flags["team_open"],
                            "mode": room.mode,
                            "mode_text": mode_text,
                            "roles_secret": secret,
                        }, self)
                        await room.broadcast_game_state(self)
                        print(f"[游戏开始] {room.room_name} ({mode_text}, {total}人)")
                    else:
                        await self._send_to_ws(websocket, {"type": "error", "message": "无法开始游戏"})

                elif msg_type in ACT_ROUTES:
                    room = self._get_player_room(player_id)
                    if not room:
                        continue
                    fn, fields = ACT_ROUTES[msg_type]
                    ## 出牌消息里 card_id 为空是「取消选牌」，不是「打 0 号牌」：
                    ## 老服务器在这里直接忽略，往下走就会替玩家打出一张没选过的牌。
                    if msg_type == "play_card" and message.get("card_id") is None:
                        continue
                    args = []
                    for name, default in fields:
                        val = message.get(name, default)
                        args.append(bool(val) if name in ACT_BOOL_FIELDS else val)
                    result = await self.act(room, fn, player_id, args)
                    await self._send_to_ws(websocket, {"type": "action_result", "data": result})
                    ## 广播这一次是给「按按钮的人」的即时反馈；宿主随后推来的 changed
                    ## 事件再广播一次，是给人机代打和超时托管用的。两次都对得上。
                    await room.broadcast_game_state(self)

        except websockets.exceptions.ConnectionClosed:
            pass
        except Exception as e:
            print(f"[错误] {e}")
        finally:
            if player_id:
                room = self._get_player_room(player_id)
                if room:
                    await self._handle_player_gone(room, player_id)

    async def _handle_player_gone(self, room: Room, player_id: str):
        if player_id in room.spectators:
            await self._remove_spectator(room, player_id)
            return
        if (room.phase == "playing" and player_id in room.seats
                and not player_id.startswith("bot_")):
            name = room.client_names.get(player_id, "未知")
            room.clients.pop(player_id, None)
            self.player_ws.pop(player_id, None)
            room.disconnected[player_id] = time.time()
            ## 位子照留，操作权交给 AI：他断线不该让全桌停在空椅子上等你回来，
            ## 也不该当场把人踢出去——踢掉一个在座的人等于替全桌改了局面。
            ## 座位一直留到这局打完，中途他重连（或别人 take_over）都能拿回去。
            room.ai_controlled.add(player_id)
            await room.broadcast({
                "type": "player_disconnected",
                "player_id": player_id,
                "name": name,
                "text": "%s 中途退出，座位交给 AI 代打" % name,
                "ai_controlled": sorted(room.ai_controlled),
            }, self)
            print(f"[断线托管] {name} 的座位改由 AI 代打")
            ## 代打名单先交给宿主，再广播状态：客户端上那个「AI 代打」的标记
            ## 要和宿主真正在替谁按按钮一致，不然标记亮了、桌上却没人动。
            await room.push_actions(self)
            await room.broadcast_game_state(self)
            return
        await self._disconnect_from_room(room, player_id)

    def _get_player_room(self, player_id: str) -> Room | None:
        if player_id and player_id in self.player_room:
            room_id = self.player_room[player_id]
            return self.rooms.get(room_id)
        return None

    async def _send_to_ws(self, ws, message: dict):
        try:
            await ws.send(json.dumps(message, ensure_ascii=False))
        except websockets.exceptions.ConnectionClosed:
            pass

    async def _delayed_reset(self, room: Room):
        await asyncio.sleep(4)
        room_id = room.room_id
        self._reset_scheduled.discard(room_id)
        if room_id not in self.rooms:
            return
        if room.phase != "finished":
            return
        if not self._room_has_real_players(room):
            self._remove_room(room, "游戏结束，无真人玩家")
            return
        await self._reset_to_lobby(room)

    async def _reset_to_lobby(self, room: Room):
        room.paused = False
        self._clear_pause_vote(room)
        room.pending_timeout = {}
        ## AI 代打只保这一局：人都走了，没道理替他把下一局的位子也占着。
        ## 先把这些椅子从宿主桌上撤下，再整桌重开——宿主的 reset 会按它自己
        ## 记的名单重新坐人，晚一步就把退出的人又请回来了。
        for pid in sorted(room.ai_controlled):
            name = room.client_names.get(pid, "玩家")
            room.disconnected.pop(pid, None)
            room.client_names.pop(pid, None)
            room.tokens.pop(pid, None)
            await self.host_remove_player(room, pid)
            if room.host_id == pid:
                room.host_id = next((p for p in room.clients
                                     if not p.startswith("bot_")), "")
            await room.broadcast({
                "type": "player_left",
                "player_id": pid,
                "name": name,
                "text": "%s 中途退出，这一局结束就出房间" % name,
                "host": room.host_id,
                "count": room.player_count,
            }, self)
        room.ai_controlled.clear()
        room.player_heroes.clear()
        room.ready_players.clear()
        room.pstates.clear()
        ## 引擎没有「重开一局」这条动作，宿主的做法是直接把这一桌的引擎换成新的，
        ## 再按它记着的名单坐回原位。牌堆、弃牌堆、日志、身份全跟着新引擎一起归零。
        await self.engine_host.call("reset", room=room.room_id)
        await room.broadcast({"type": "return_to_lobby"}, self)
        ## 回大厅重新发一轮牌面：机器人当场从自己那三张里挑一张，
        ## 真人各收一份 hero_choices（私发，别人看不到你手上是哪三张）。
        ## 新的一局，重抽次数也跟着归满。
        room.hero_offers.clear()
        room.hero_rerolls.clear()
        room.hero_bag = random.sample(list(HEROES), len(HEROES))
        for pid in list(room.clients):
            offer = room.deal_hero_offer(pid)
            if not pid.startswith("bot_"):
                await room.send_to(pid, {
                    "type": "hero_choices", "choices": offer,
                    "rerolls_left": room.rerolls_left(pid),
                }, self)
                continue
            room.ready_players.add(pid)
            await room.broadcast({
                "type": "player_hero_changed",
                "player_id": pid,
                "hero_name": room.bot_hero(pid),
            }, self)
        await room.push_actions(self)
        await room.broadcast_game_state(self)
        print(f"[游戏重置] {room.room_name}")

    async def _cleanup_rooms(self):
        while self.running:
            await asyncio.sleep(60)
            for room_id in list(self.rooms.keys()):
                room = self.rooms.get(room_id)
                if not room:
                    continue
                if not self._room_has_real_players(room):
                    self._remove_room(room, "定时清理")

    async def run(self):
        print("=" * 50)
        print("  山鸡杀 服务器")
        print(f"  地址: ws://{self.host}:{self.port}")
        print("  支持多房间模式")
        print("  等待玩家连接...")
        print("=" * 50)

        ## 先起宿主再起门：客户端连进来第一件事就是建房发牌面，
        ## 那份牌面要从宿主问来，晚一步就是三张空武将。
        await self.start_host()
        asyncio.ensure_future(self._cleanup_rooms())
        asyncio.ensure_future(self._watch_host())
        try:
            async with websockets.serve(self.handle_client, self.host, self.port):
                while self.running:
                    await asyncio.sleep(1)
        finally:
            await self.engine_host.stop()


def parse_args(argv):
    """启动参数：第一个还是端口、第二个还是时限（老命令行写法照旧能用），
    再往后认 --宿主端口= / --engine= / --宿主日志= 这三条。
    """
    port, timeout = 8765, None
    if len(argv) > 1:
        try:
            port = int(argv[1])
        except ValueError:
            pass
    env_timeout = os.environ.get("SHANJI_TIMEOUT", "")
    if len(argv) > 2:
        env_timeout = argv[2]
    try:
        timeout = int(env_timeout) if env_timeout else None
    except ValueError:
        timeout = None
    kw = {"host_port": int(os.environ.get("SHANJI_HOST_PORT", "0") or 0),
          "engine_exe": os.environ.get("SHANJI_ENGINE", ""),
          "host_log": None}
    for arg in argv[3:]:
        text = str(arg).lstrip("-")
        if "=" not in text:
            continue
        key, _, val = text.partition("=")
        if key in ("宿主端口", "host-port", "host_port"):
            try:
                kw["host_port"] = int(val)
            except ValueError:
                pass
        elif key in ("engine", "引擎"):
            kw["engine_exe"] = val
        elif key in ("宿主日志", "host-log", "host_log"):
            kw["host_log"] = val
    return port, timeout, kw


if __name__ == "__main__":
    port, timeout, kw = parse_args(sys.argv)
    server = GameServer(port=port, human_timeout=timeout, **kw)
    try:
        asyncio.run(server.run())
    except KeyboardInterrupt:
        print("\n服务器已关闭")
