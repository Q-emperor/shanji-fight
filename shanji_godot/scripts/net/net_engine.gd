class_name NetEngine extends GameEngine

## 联机镜像引擎：把 Python 服务器下发的状态字典还原成 GameEngine 的形状，
## 让桌面 UI 不必区分单人/联机，就能复用同一套读取与合法性判定。
##
## 两条规则决定了这里的写法：
## 1) 服务器是唯一权威。动作方法只负责发包、不改本地状态，
##    真实结果由下一次 your_state 推回来（与 Python 客户端的行为一致）。
## 2) Python 版与 GDScript 版的枚举不同（中文 value vs 整数），字段名也有差异
##    （hero 是字典、手牌位置、discard_count…），所以统一在这里做适配。

## 花色 / 牌类 / 牌种：Python 用中文 value，本工程用整数枚举
const SUIT_BY_NAME := {"黑桃": CardData.Suit.SPADES, "红桃": CardData.Suit.HEARTS,
		"梅花": CardData.Suit.CLUBS, "方块": CardData.Suit.DIAMONDS}
const TYPE_BY_NAME := {"基本": CardData.CardType.BASIC, "锦囊": CardData.CardType.STRATAGEM,
		"装备": CardData.CardType.EQUIPMENT}
const BASIC_BY_NAME := {"肘": CardData.BasicKind.ATTACK, "闪": CardData.BasicKind.DODGE,
		"大台北": CardData.BasicKind.PEACH}
const STRAT_BY_NAME := {"垫脚": CardData.StratagemKind.DUEL, "跑操": CardData.StratagemKind.BARBARIAN,
		"月考": CardData.StratagemKind.ARCHERY, "底盘": CardData.StratagemKind.DRAW2,
		"小测": CardData.StratagemKind.DISCARD, "融侨楼废墟": CardData.StratagemKind.STEAL,
		"桃园结义": CardData.StratagemKind.PEACH_GARDEN, "放假": CardData.StratagemKind.PEACH_GARDEN, "借刀杀人": CardData.StratagemKind.BORROW_SWORD,
		"烦死了": CardData.StratagemKind.NULLIFICATION,
		"家委会": CardData.StratagemKind.HARVEST, "音游": CardData.StratagemKind.INDULGENCE,
		"直升机": CardData.StratagemKind.LIGHTNING,
		"无": CardData.StratagemKind.VOID, "延时锦囊": CardData.StratagemKind.DELAY,
		"骰子": CardData.StratagemKind.DICE,
		"物竞": CardData.StratagemKind.PHYSICS, "数竞": CardData.StratagemKind.MATH,
		"化竞": CardData.StratagemKind.CHEMISTRY}
const EQUIP_BY_NAME := {"武器": CardData.EquipKind.WEAPON, "防具": CardData.EquipKind.ARMOR,
		"+1马": CardData.EquipKind.HORSE_PLUS, "-1马": CardData.EquipKind.HORSE_MINUS}

const ROLE_BY_NAME := {"主公": Role.LORD, "忠臣": Role.LOYALIST,
		"反贼": Role.REBEL, "内奸": Role.RENEGADE}
const PHASE_BY_NAME := {"waiting": GamePhase.LOBBY, "preparing": GamePhase.LOBBY,
		"playing": GamePhase.PLAYING, "finished": GamePhase.FINISHED}
## Python 版的阶段名与本工程一一对应；摸牌阶段本工程并入判定→出牌之间，UI 只看 PLAY / DISCARD。
const TURN_PHASE_BY_NAME := {"准备阶段": TurnPhase.START, "判定阶段": TurnPhase.JUDGE,
		"摸牌阶段": TurnPhase.JUDGE, "出牌阶段": TurnPhase.PLAY,
		"弃牌阶段": TurnPhase.DISCARD, "结束阶段": TurnPhase.END}

## 发包回调，由大厅/桌面注入：func(data: Dictionary) -> void
var sender: Callable = Callable()
var my_id: String = ""

## 适配后的状态快照，get_game_state() 直接返回它
var snapshot: Dictionary = {}
## 服务器下发的原始字典（大厅要读 is_ready 这类本地引擎没有的字段）
var raw_state: Dictionary = {}


func setup(p_sender: Callable, p_my_id: String) -> void:
	sender = p_sender
	my_id = p_my_id


func _send(data: Dictionary) -> void:
	if sender.is_valid():
		sender.call(data)


## Python 侧的 None 会变成 GDScript 的 null，直接 String() 会报错，统一走这里。
static func _s(v: Variant, fallback: String = "") -> String:
	return String(v) if typeof(v) == TYPE_STRING else fallback


static func _dict(v: Variant) -> Dictionary:
	return v if typeof(v) == TYPE_DICTIONARY else {}


static func _array(v: Variant) -> Array:
	return v if typeof(v) == TYPE_ARRAY else []


# ---------------------------------------------------------------------------
# 状态还原
# ---------------------------------------------------------------------------

func apply_state(state: Dictionary) -> void:
	raw_state = state.duplicate(true)
	players.clear()
	seat_order.clear()

	## 先还原标量：座位快照里的 is_current 依赖 current_player_id。
	current_player_id = _s(state.get("current_player_id"))
	turn_number = int(state.get("turn_number", 0))
	phase = int(PHASE_BY_NAME.get(_s(state.get("phase"), "waiting"), GamePhase.LOBBY))
	turn_phase = int(TURN_PHASE_BY_NAME.get(_s(state.get("turn_phase")), TurnPhase.START))
	brawl_mode = bool(state.get("brawl_mode", false))
	team_mode = bool(state.get("team_mode", false))
	## 2V2 分明牌/谜底：桌面要靠它决定顶栏怎么写、身份是不是本来就该全亮。
	team_open = bool(state.get("team_open", false))
	teams = {}
	team_lords = {}
	if team_mode:
		for entry in _array(state.get("players")):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var team := int(entry.get("team", -1))
			if team >= 0:
				teams[_s(entry.get("player_id"))] = team
		var lords := _dict(state.get("team_lords"))
		for t in lords.keys():
			## Python 的字典键序列化成字符串，这里统一回整数队号，
			## 不然 bot_ai 的 `team_lords.keys()` 会拿到 "0" 而不是 0。
			team_lords[int(t)] = String(lords[t])
	var previous := pending_action
	pending_action = _pending_of(state.get("pending_action"))
	var elapsed := float(pending_action.get("elapsed", 0.0))
	if is_judging() and previous.get("type") == "judge_roll" and previous.get("seq") == pending_action.get("seq"):
		elapsed = maxf(elapsed, judge_elapsed)
	judge_elapsed = elapsed
	resolving_cards = _resolving_of(state.get("resolving_cards"))
	recent_plays.clear()
	for play in _array(state.get("recent_plays")):
		if not play is Dictionary:
			continue
		var cards := _cards_of(_array(play.get("cards")))
		if not cards.is_empty():
			recent_plays.append({"seq": int(play.get("seq", 0)), "player_id": _s(play.get("player_id")),
					"cards": cards, "targets": _array(play.get("targets")),
					"destination": _s(play.get("destination", "discard")),
					"response": bool(play.get("response", false))})
			if play.has("converted"):
				recent_plays.back()["converted"] = _card_of(play.converted)
	game_log.clear()
	for line in _array(state.get("game_log")):
		game_log.append(String(line))

	var infos: Array[Dictionary] = []
	for entry in _array(state.get("players")):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var info: Dictionary = entry
		var p := PlayerState.new()
		p.player_id = _s(info.get("player_id"))
		p.name = _s(info.get("name"))
		p.hero_name = HeroData.canonical_name(_hero_name_of(info))
		p.marks = info.get("marks",{})
		p.sealed = bool(info.get("sealed",false))
		p.shield = int(info.get("shield",0))
		p.face_down = bool(info.get("face_down",false))
		p.recorded_names.assign(info.get("recorded_names",[]))
		p.favor = info.get("favor",{})
		p.play_index = int(info.get("play_index",0))
		p.awakened = bool(info.get("awakened",false))
		p.mission_complete = bool(info.get("mission_complete",false))
		if p.hero_name == "神·薛祺畅":
			shen_mode = bool(info.get("shen_mode",false))
		p.inspection_id = int(info.get("inspection_id",0))
		p.inspection = str(info.get("inspection",""))
		p.granted_skills.assign(info.get("granted_skills",[]))
		p.wang_active = bool(info.get("wang_active",false))
		p.used_er = bool(info.get("used_er",false))
		p.bonus_limit = int(info.get("bonus_limit",0))
		p.qin_marks = int(info.get("qin_marks",0))
		p.weak_marks = int(info.get("weak_marks",0))
		p.disabled_slots.assign(info.get("disabled_slots",[]))
		p.no_skills = bool(info.get("no_skills",false))
		for cid in info.get("lin_origin_ids",[]):
			p.lin_origin_ids.append(int(cid))
		p.hp = int(info.get("hp", 0))
		p.max_hp = int(info.get("max_hp", 0))
		p.is_alive = bool(info.get("is_alive", true))
		p.is_dying = bool(info.get("is_dying", false))
		p.role = int(ROLE_BY_NAME.get(_s(info.get("role")), Role.NONE))
		p.attack_used = int(info.get("attack_used", 0))
		p.equipment = _equipment_of(info.get("equipment"))
		p.judge_area = _cards_of(_array(info.get("judge_area")))
		## 服务器只公开本人手牌；其余座位用等量占位，保证拆/牵的判定仍然正确。
		## 占位牌不会写进快照，界面拿不到假牌。
		var hand: Variant = info.get("hand_cards")
		if typeof(hand) == TYPE_ARRAY:
			p.hand_cards = _cards_of(hand)
		else:
			p.hand_cards = _ghost_hand(int(info.get("hand_count", 0)))
		players[p.player_id] = p
		seat_order.append(p.player_id)
		infos.append(_snapshot_player(info, p, hand))

	var winner := _winner_from_log()
	snapshot = {
		"phase": phase,
		"phase_name": GamePhase.keys()[phase],
		"turn_phase": turn_phase,
		"turn_phase_name": TurnPhase.keys()[turn_phase],
		"turn_number": turn_number,
		"current_player_id": current_player_id,
		"seat_order": seat_order.duplicate(),
		"players": infos,
		"deck_count": int(state.get("deck_count", 0)),
		"discard_count": int(state.get("discard_count", 0)),
		"discard_pile": [],
		"brawl_mode": brawl_mode,
		"team_mode": team_mode,
		"team_open": team_open,
		"team_lords": team_lords.duplicate(true),
		"lord_player_id": _lord_id(),
		"winner_team": winner[0],
		"winner_id": winner[1],
		"game_log": game_log.duplicate(),
		"pending_action": pending_action.duplicate(true),
		"resolving_cards": resolving_cards.duplicate(true),
		"stats": _dict(state.get("stats")),
		## 观战席人数与「哪些座位正由 AI 代打」：服务器在 _tag_ai_seats 里盖进
		## 每一份状态包（共享包和逐人包都有），桌面靠它们画观战标识和接管入口。
		"spectators": int(state.get("spectators", 0)),
		"ai_controlled": _array(state.get("ai_controlled")),
		## 「打进绝境」只能由宿主判：谜底档和保密身份局里别人的 role 是 "??"，
		## 镜像这一侧既凑不出战友名单、也数不清谁还活着，所以包里那个布尔值要原样收下。
		"last_stand": bool(state.get("last_stand", false)),
	}


func get_game_state(_for_player_id: String = "") -> Dictionary:
	## 服务器下发的 your_state 已按座位做过信息屏蔽，这里直接复用适配结果。
	return snapshot


## 阵营与存活名单镜像都判不了（别人的 role 可能是 "??"），只回宿主算好的那一个布尔，
## 免得哪天有人拿本地那套 side_of() 在客户端里算出个假绝境。
func last_stand_now() -> bool:
	return bool(snapshot.get("last_stand", false))


func _snapshot_player(info: Dictionary, p: PlayerState, hand: Variant) -> Dictionary:
	var out := info.duplicate(true)
	out["player_id"] = p.player_id
	out["name"] = p.name
	out["hero_name"] = p.hero_name
	out["hp"] = p.hp
	out["max_hp"] = p.max_hp
	out["hand_count"] = p.hand_cards.size()
	out["hand_limit"] = int(info.get("hand_limit",p.hand_limit()))
	out["equipment"] = p.equipment.duplicate(true)
	out["judge_area"] = p.judge_area.duplicate(true)
	out["attack_range"] = p.attack_range()
	out["attack_used"] = p.attack_used
	out["is_alive"] = p.is_alive
	out["is_dying"] = p.is_dying
	out["is_current"] = p.player_id == current_player_id
	out["role"] = _s(info.get("role"))
	if typeof(hand) == TYPE_ARRAY:
		out["hand_cards"] = p.hand_cards.duplicate(true)
	else:
		out.erase("hand_cards")
	return out


func _hero_name_of(info: Dictionary) -> String:
	var hero := _dict(info.get("hero"))
	if not hero.is_empty():
		return _s(hero.get("name"))
	return _s(info.get("hero_name"))


func _equipment_of(raw: Variant) -> Dictionary:
	var out := {"weapon": {}, "armor": {}, "horse_plus": {}, "horse_minus": {}}
	var src := _dict(raw)
	for slot in EQUIP_SLOTS:
		out[slot] = _card_of(_dict(src.get(slot)))
	return out


func _cards_of(raw: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for card in raw:
		var d := _card_of(_dict(card))
		if not d.is_empty():
			out.append(d)
	return out


## 占位手牌：只用于「有没有牌」这类判定，不能出现在界面上。
func _ghost_hand(count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for _i in maxi(0, count):
		out.append({"card_id": -1, "suit": 0, "number": 0, "card_type": -1,
				"kind": -1, "name": "暗牌", "attack_range": 0})
	return out


func _card_of(d: Dictionary) -> Dictionary:
	if d.is_empty():
		return {}
	var type_int := int(TYPE_BY_NAME.get(_s(d.get("card_type")), -1))
	if type_int < 0:
		## 已经是本工程格式（整数枚举）时原样收下，便于以后服务器换成 GDScript 版
		type_int = int(d.get("card_type", -1))
	return {
		"card_id": int(d.get("card_id", -1)),
		"suit": int(SUIT_BY_NAME.get(_s(d.get("suit")), int(d.get("suit", 0)))),
		"number": int(d.get("number", 0)),
		"card_type": type_int,
		"kind": _kind_of(d, type_int),
		"name": "放假" if _s(d.get("name")) == "桃园结义" else _s(d.get("name")),
		"subject": _s(d.get("subject")),
		"variant": _s(d.get("variant")),
		"attack_range": int(d.get("attack_range", 0)),
	}


func _kind_of(d: Dictionary, type_int: int) -> int:
	var table: Dictionary = {}
	match type_int:
		CardData.CardType.BASIC:
			table = BASIC_BY_NAME
		CardData.CardType.STRATAGEM:
			table = STRAT_BY_NAME
		CardData.CardType.EQUIPMENT:
			table = EQUIP_BY_NAME
	var raw: Variant = d.get("kind")
	if typeof(raw) == TYPE_STRING:
		var mapped := int(table.get(String(raw), -1))
		if mapped >= 0:
			return mapped
		## 装备的 kind 有时与牌名不同，兜底再按牌名查一次
		return int(table.get(_s(d.get("name")), -1))
	return int(raw)


func _resolving_of(raw: Variant) -> Array:
	var out: Array = []
	for item in _array(raw):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = item
		var card := _card_of(_dict(d.get("card")))
		if card.is_empty():
			continue
		out.append({
			"player_id": _s(d.get("player_id")),
			"player_name": _s(d.get("player_name")),
			"card": card,
			"to_discard": bool(d.get("to_discard", true)),
		})
	return out


func _pending_of(raw: Variant) -> Dictionary:
	var pa := _dict(raw).duplicate(true)
	for key in ["card", "weapon"]:
		if typeof(pa.get(key)) == TYPE_DICTIONARY:
			pa[key] = _card_of(pa[key])
	for option in _array(pa.get("options")):
		if option is Dictionary and option.get("face") is Dictionary:
			option.face = _card_of(option.face)
	for key in ["cards", "pool"]:
		if typeof(pa.get(key)) == TYPE_ARRAY:
			pa[key] = _cards_of(pa[key])
	return pa


func _lord_id() -> String:
	for pid in players.keys():
		var p: PlayerState = players[pid]
		if p.role == Role.LORD:
			return String(pid)
	return ""


## Python 版状态里没有 winner 字段，胜负只写在日志里，这里按同一套措辞反解。
func _winner_from_log() -> Array[String]:
	var team := ""
	var winner := ""
	for line in game_log:
		var text := String(line)
		if not text.contains("获胜") and not text.contains("平局"):
			continue
		text = text.replace("=", "").strip_edges()
		## 2V2 的终局日志形如「红队 获胜！蓝队 主公 X 阵亡」，里面同时出现
		## 「主公」两个字，必须先按队名认，不然会被下面的身份局分支抢走。
		var side := ""
		for n in TEAM_NAMES:
			if text.contains("%s 获胜" % String(n)):
				side = String(n)
		if side != "":
			team = side
		elif text.contains("反贼"):
			team = "反贼"
		elif text.contains("主公"):
			team = "主公与忠臣"
		elif text.contains("平局"):
			team = "平局"
		else:
			team = "内奸"
			for pid in players.keys():
				var p: PlayerState = players[pid]
				if p.name != "" and text.contains(p.name):
					winner = p.player_id
		if brawl_mode:
			## 大乱斗按人结算，阵营留空
			team = ""
	var out: Array[String] = [team, winner]
	return out


# ---------------------------------------------------------------------------
# 动作发送（服务器权威，本地只发包）
# ---------------------------------------------------------------------------

func play_card(_pid: String, card_id: int, targets: Array[String] = [],
		use_as: String = "") -> Dictionary:
	## 可选转化（如全能的神「当大台北」）要随包发给服务器，否则权威端按原牌结算。
	var msg := {"type": "play_card", "card_id": card_id, "targets": targets}
	if use_as != "":
		msg["use_as"] = use_as
	_send(msg)
	return _sent()


func end_turn(_pid: String) -> Dictionary:
	_send({"type": "end_turn"})
	return _sent()


func discard_to_limit(_pid: String, card_ids: Array) -> Dictionary:
	_send({"type": "discard", "card_ids": card_ids})
	return _sent()


func use_skill(_pid: String, skill_name: String, params: Dictionary = {}) -> Dictionary:
	_send({"type": "use_skill", "skill_name": skill_name, "params": params})
	return _sent()


## 【丈八蛇矛】：两张手牌当【肘】。牌由服务器那张同名方法结算，
## 本地只负责把两张牌号和目标送出去。
func use_zhangba(_pid: String, card_ids: Array, targets: Array[String] = []) -> Dictionary:
	_send({"type": "use_zhangba", "card_ids": card_ids, "targets": targets})
	return _sent()


func respond_dodge(_pid: String, card_id: int = -1) -> Dictionary:
	_send({"type": "respond_dodge", "card_id": _card_arg(card_id)})
	return _sent()


func set_shen_mode(on: bool) -> void:
	super.set_shen_mode(on)
	_send({"type":"use_skill","skill_name":"神模式","params":{"on":on}})


func respond_qin(pid: String, choice: String) -> Dictionary:
	return use_skill(pid, "秦响应", {"choice":choice})


func respond_nullify(_pid: String, play: bool, card_id: int = -1) -> Dictionary:
	_send({"type": "respond_nullify", "play": play, "card_id": _card_arg(card_id)})
	return _sent()


func respond_aoe(_pid: String, card_id: int = -1) -> Dictionary:
	_send({"type": "respond_aoe", "card_id": _card_arg(card_id)})
	return _sent()


func respond_duel(_pid: String, card_id: int = -1) -> Dictionary:
	_send({"type": "respond_duel", "card_id": _card_arg(card_id)})
	return _sent()


func respond_pick_card(_pid: String, card_id: int = -1) -> Dictionary:
	_send({"type": "respond_pick_card", "card_id": _card_arg(card_id)})
	return _sent()


## 【贯石斧】要弃的两张由玩家挑：把牌号送出去，结算在宿主那一侧。
func respond_axe_discard(_pid: String, card_ids: Array) -> Dictionary:
	_send({"type": "respond_axe_discard", "card_ids": card_ids})
	return _sent()


func respond_harvest(_pid: String, card_id: int = -1) -> Dictionary:
	_send({"type": "harvest_pick", "card_id": _card_arg(card_id)})
	return _sent()


func respond_borrow_sword(_pid: String, card_id: int = -1) -> Dictionary:
	_send({"type": "respond_borrow_sword", "card_id": _card_arg(card_id)})
	return _sent()


func respond_peach(_pid: String, play: bool, card_id: int = -1) -> Dictionary:
	_send({"type": "respond_peach", "play": play, "card_id": _card_arg(card_id)})
	return _sent()


## 这两手在 GameEngine 里已经有本地实现了，这里仍然只是覆写成发包：
## 联机的结算归服务器，客户端把玩家的表态送过去就行，桌面两边调的是同一个方法名。
func respond_weapon_choice(_pid: String, accept: bool) -> Dictionary:
	_send({"type": "respond_weapon_choice", "accept": accept})
	return _sent()


func respond_fanjian(_pid: String, suit: String) -> Dictionary:
	_send({"type": "respond_fanjian", "suit": suit})
	return _sent()


## 服务器用 null 表示「不打出这张牌」，本地用 -1 表示同一件事。
func _card_arg(card_id: int) -> Variant:
	return card_id if card_id >= 0 else null


func _sent() -> Dictionary:
	return {"success": true, "message": "", "pending": true}
