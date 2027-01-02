## 山鸡杀 —— 核心游戏引擎（由 Python 版 game.py 移植）
##
## 纯逻辑 RefCounted 类：不依赖场景树，可被 UI、服务器、机器人 AI 共用。
## 数据依赖（同目录）：
##   - CardData：create_deck() 生成 115 张牌堆；卡牌均为 Dictionary，字段：
##     card_id / suit / number / card_type / kind / name / attack_range。
##     注意 kind 的取值依赖 card_type（三个枚举数字可能重叠），
##     判断牌义请统一走本类的 card_tag()。
##   - HeroData：HEROES / get_hero() / hero_names()。
##
## 异步响应机制：
##   引擎在同一时刻最多存在一个 pending_action（Dictionary），其 "type" 为：
##     await_play          轮到你出牌（非阻塞标记）
##     await_dodge         等待目标打出【闪】      -> respond_dodge()
##     await_nullify       等待【烦死了】询问链  -> respond_nullify()
##     await_aoe           等待逐人响应群体锦囊    -> respond_aoe()
##     await_duel          垫脚轮流出【肘】        -> respond_duel()
##     await_pick_card     拆/牵选择一张牌         -> respond_pick_card()
##     await_borrow_sword  借刀杀人响应            -> respond_borrow_sword()
##     await_peach         濒死求大台北                -> respond_peach()
##     await_weapon_choice 武器追加效果问一手      -> respond_weapon_choice()
##     await_axe_discard   【贯石斧】弃哪两张自己挑 -> respond_axe_discard()
##     await_fanjian       周瑜反间，对方猜花色    -> respond_fanjian()
##   除 await_play 外均阻塞出牌与结束回合（见 _blocking_pending()）。
##
## 已实现的被动/锁定效果：防具（仁王盾/藤甲/八卦阵/白银狮子）、武器
## （诸葛连弩无限肘、青釭剑无视防具）、武将技（武圣/龙胆/咆哮/
## 奸雄/刚烈/反馈/制衡/苦肉/仁德/反间/英姿/克己/连营/谦逊/奇袭）。
## 已实现的回合阶段：准备 -> 判定（音乐/直升机延时锦囊）-> 摸牌 ->
## 出牌 -> 弃牌 -> 结束。
## 武器主动技：丈八蛇矛（两张手牌当肘，见 use_zhangba）、青龙偃月刀/贯石斧/
## 寒冰剑/麒麟弓（被闪掉或命中时问一手，见 respond_weapon_choice）、
## 方天画戟（最后一张手牌可一次点三个人）。
## 武器被动技：朱雀羽扇把【肘】当火【肘】（烧藤甲多 1 点）、青釭剑无视防具。
## 未实现（服务器那版也没有这套规则）：张辽【突袭】、大乔【国色】。
## 能点着发动的那几个记在 CAST_SKILLS 里，技能排的按钮按它生成。
class_name GameEngine
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

## 规则块（每个大块一个文件）：本类只留状态、公开入口和转发壳。
const LobbyRules := preload("res://scripts/core/rules/lobby.gd")
const DeckRules := preload("res://scripts/core/rules/deck.gd")
const TurnRules := preload("res://scripts/core/rules/turn_flow.gd")
const PlayRules := preload("res://scripts/core/rules/play_entry.gd")
const AttackRules := preload("res://scripts/core/rules/attack.gd")
const TrickRules := preload("res://scripts/core/rules/trick.gd")
const DamageRules := preload("res://scripts/core/rules/damage.gd")
const SkillRules := preload("res://scripts/core/rules/skills.gd")
const StateIORules := preload("res://scripts/core/rules/state_io.gd")

var _lobby: LobbyRules
var _deck: DeckRules
var _turn: TurnRules
var _play: PlayRules
var _attack: AttackRules
var _trick: TrickRules
var _damage: DamageRules
var _skills: SkillRules
var _state_io: StateIORules

# ---------------------------------------------------------------------------
# 枚举
# ---------------------------------------------------------------------------

## 游戏大局阶段：大厅 / 对局中 / 已结束
enum GamePhase { LOBBY, PLAYING, FINISHED }

## 回合内阶段：开始(摸牌) -> 判定(占位) -> 出牌 -> 弃牌 -> 结束
enum TurnPhase { START, JUDGE, PLAY, DISCARD, END }

## 身份。NONE 用于大乱斗与大厅阶段；数值与 ROLE_NAMES 键保持一致。
enum Role { NONE = -1, LORD = 0, LOYALIST, REBEL, RENEGADE }

# ---------------------------------------------------------------------------
# 常量
# ---------------------------------------------------------------------------

## Role 数值 -> 中文名
const ROLE_NAMES := {-1: "", 0: "主公", 1: "忠臣", 2: "反贼", 3: "内奸"}

## 2V2 队号 -> 队名
const TEAM_NAMES := ["红队", "蓝队"]

## 装备栏位（与 PlayerState.equipment 的键一致）
const EQUIP_SLOTS: Array[String] = ["weapon", "armor", "horse_plus", "horse_minus"]

## 正式身份局为 5 或 8 人。保留其他人数的独立大乱斗与测试入口。
const MAX_PLAYERS := 12

## 身份局最低人数，低于此人数自动转大乱斗
const BRAWL_MAX_PLAYERS := 3

## 2V2 固定人数
const TEAM_PLAYERS := 4

# ---------------------------------------------------------------------------
# 状态变量
# ---------------------------------------------------------------------------

## player_id -> PlayerState
var players: Dictionary = {}
## 座位顺序（player_id 列表），也是回合轮转顺序
var seat_order: Array = []

## 牌堆与弃牌堆（均为卡牌 Dictionary 列表）
## 注：容器字段都不写元素类型——规则块在 rules/ 里跨脚本赋值，
## 带类型的 Array 属性会拒绝无类型数组（含 [] 字面量），实测报 Invalid assignment。
var deck: Array = []
var discard_pile: Array = []

## 当前回合玩家
var current_player_id: String = ""
## 回合编号，从 1 开始
var turn_number: int = 0

var phase: int = GamePhase.LOBBY
var turn_phase: int = TurnPhase.START

## 当前挂起的异步响应，见文件头注释；空字典表示没有
var pending_action: Dictionary = {}

## 对局日志
var game_log: Array = []

## player_id -> Role（身份只在死亡或终局时公开）
var role_distribution: Dictionary = {}

## 大乱斗模式：无身份，最后存活者获胜
var brawl_mode: bool = false

## 2V2 两队模式：座位奇偶分队，每队一名主公，任一方主公阵亡即终局
var team_mode: bool = false
## 2V2 分两档：明牌四家身份全桌可见、主公 +1 体力；谜底谁的身份都不亮、主公无加成。
var team_open: bool = false
## player_id -> 队号（0 / 1）
var teams: Dictionary = {}
## 队号 -> 该队主公 player_id
var team_lords: Dictionary = {}

## 主公座位（身份局）
var lord_player_id: String = ""

## 终局信息：获胜阵营名与获胜者 id（大乱斗）
var winner_team: String = ""
var winner_id: String = ""

## play_card 正在使用的那张牌：代答链要在它进弃牌堆之后才开跑，见 _settle_cause_card()
var _casting_card: Dictionary = {}

## 结算链进行中留在桌面上的牌（纯展示用，不参与规则判定）。
## 每条：{player_id, player_name, card, to_discard}；牌在规则上已离开手牌/进入弃牌堆，
## 但界面要等等待响应链收完再把它飞进弃牌堆，所以这里单独记一份。
var resolving_cards: Array = []
## 记录公开出牌、弃置和即时判定。短历史让联机合并快照时也能还原瞬间结算的牌。
var recent_plays: Array = []

## 交互牌桌和联机宿主用同一判定时钟。无画面的规则推演仍可同步跑完。
const JUDGE_MOVE_SEC := 0.2
const JUDGE_HOLD_SEC := 0.5
const JUDGE_TOTAL_SEC := JUDGE_MOVE_SEC + JUDGE_HOLD_SEC
var animate_judges := false
var judge_elapsed := 0.0
var _judge_serial := 0
var _judge_draw: Dictionary = {}

## 【肘击】用的是技能名额，不占本回合那次出肘
var _bypass_attack_limit := false
## 【兵王】扣在别人武器上的牌：目标 pid -> {"owner": 王熠 pid, "cards": [...]}。
## 出牌阶段结束时由 _finish_turn 原样退回。
var _bingwang: Dictionary = {}

var _rng := RandomNumberGenerator.new()


var _competition = preload("res://scripts/core/rules/competition.gd").new(self)
var _events = preload("res://scripts/core/rules/role_events.gd").new(self)


func _init() -> void:
	_rng.randomize()
	_lobby = LobbyRules.new(self)
	_deck = DeckRules.new(self)
	_turn = TurnRules.new(self)
	_play = PlayRules.new(self)
	_attack = AttackRules.new(self)
	_trick = TrickRules.new(self)
	_damage = DamageRules.new(self)
	_skills = SkillRules.new(self)
	_state_io = StateIORules.new(self)


# ---------------------------------------------------------------------------
# 玩家状态（内部类）
# ---------------------------------------------------------------------------


# ---------------------------------------------------------------------------
# 卡牌标签：card_type + kind -> 语义字符串
# ---------------------------------------------------------------------------

## 将一张卡牌字典归一化为语义 tag，引擎其余逻辑只比较 tag，
## 避免 card_type / kind 数字重叠带来的误判。
static func card_tag(card: Dictionary) -> String:
	var t := int(card.get("card_type", -1))
	var k := int(card.get("kind", -1))
	if t == CardData.CardType.BASIC:
		if k == CardData.BasicKind.ATTACK:
			return "attack"
		if k == CardData.BasicKind.DODGE:
			return "dodge"
		if k == CardData.BasicKind.PEACH:
			return "peach"
		if k == CardData.BasicKind.YOXI:
			return "yoxi"
	elif t == CardData.CardType.STRATAGEM:
		if k in [CardData.StratagemKind.PHYSICS, CardData.StratagemKind.MATH, CardData.StratagemKind.CHEMISTRY]:
			return "competition"
		if k == CardData.StratagemKind.DUEL:
			return "duel"
		if k == CardData.StratagemKind.BARBARIAN:
			return "barbarian"
		if k == CardData.StratagemKind.ARCHERY:
			return "archery"
		if k == CardData.StratagemKind.DRAW2:
			return "draw2"
		if k == CardData.StratagemKind.DISCARD:
			return "discard"
		if k == CardData.StratagemKind.STEAL:
			return "steal"
		if k == CardData.StratagemKind.PEACH_GARDEN:
			return "peach_garden"
		if k == CardData.StratagemKind.BORROW_SWORD:
			return "borrow_sword"
		if k == CardData.StratagemKind.NULLIFICATION:
			return "nullification"
		if k == CardData.StratagemKind.HARVEST:
			return "harvest"
		if k == CardData.StratagemKind.INDULGENCE:
			return "indulgence"
		if k == CardData.StratagemKind.LIGHTNING:
			return "lightning"
		if k == CardData.StratagemKind.VOID:
			return "void"
		if k == CardData.StratagemKind.DELAY:
			return "delay"
		if k == CardData.StratagemKind.DICE:
			return "dice"
	elif t == CardData.CardType.EQUIPMENT:
		if k == CardData.EquipKind.WEAPON:
			return "weapon"
		if k == CardData.EquipKind.ARMOR:
			return "armor"
		if k == CardData.EquipKind.HORSE_PLUS:
			return "horse_plus"
		if k == CardData.EquipKind.HORSE_MINUS:
			return "horse_minus"
	return "unknown"


static func card_color(card: Dictionary) -> String:
	## 红色 / 黑色（红桃、方块为红）
	return CardData.suit_color(int(card.get("suit", 0)))


const SUIT_CN := {0: "黑桃", 1: "红桃", 2: "梅花", 3: "方块"}


static func card_label(card: Dictionary) -> String:
	## 判定日志用的"黑桃 7"式读法。
	return "%s %d" % [SUIT_CN.get(int(card.get("suit", 0)), "?"), int(card.get("number", 0))]


# ---------------------------------------------------------------------------
# 通用小工具
# ---------------------------------------------------------------------------

func _heal_player(target, amount: int, healer = null) -> int:
	## 回复体力的统一入口（顺带记个人档案里的治疗量）。
	## 返回实际回复的点数：满血或已阵亡时不会超过上限。
	if target == null or amount <= 0:
		return 0
	if target.pen_active and not target.no_skills:
		amount = maxi(0,amount - 1)
	var before: int = target.hp
	target.hp = mini(target.hp + amount, target.max_hp)
	var healed: int = target.hp - before
	if healed > 0 and healer != null:
		healer.healing_done += healed
	return healed


func _log(msg: String) -> void:
	game_log.append(msg)


func _pending_type() -> String:
	return str(pending_action.get("type", ""))


func get_player(pid: String) -> PlayerState:
	return players.get(pid)


func current_player() -> PlayerState:
	return players.get(current_player_id)


func _alive_ids() -> Array[String]:
	var alive: Array[String] = []
	for pid in seat_order:
		if players[pid].is_alive:
			alive.append(pid)
	return alive


func _find_hand_card(player: PlayerState, card_id: int) -> Dictionary:
	for card in player.hand_cards:
		if int(card.get("card_id", -1)) == card_id:
			return card
	return {}


# 空字符串仅代表没有学科的肘，锦囊伤害不得进入此表。
const IMMUNE_ATTACKS := {
	"张梓昊":["文"], "陈冠融":["理"], "余嘉星":["理"], "严晨昀":[""],
	"王熠":["体"], "林韩戈":["文"], "林智轩":["理"], "刘晓珲":[""],
	"叶飞扬":["理"], "余力钧":[""], "张启杰":["体"], "谢塨捷":["理","文"],
	"神·薛祺畅":["理","文"], "星·张子烨":["理","体"], "郭伟宸":["理"], "林昊":["理"],
	"陈日炫":["理","文"], "黄宇程":["文"],
}


func ignores_attack(target: PlayerState, card: Dictionary) -> bool:
	return not target.no_skills and CardData.variant_of(card) in IMMUNE_ATTACKS.get(target.hero_name, [])


func free_attack(player: PlayerState, card: Dictionary, target: PlayerState) -> bool:
	var subject := CardData.variant_of(card)
	if not player.no_skills:
		if subject == "理" and player.hero_name == "叶宸哲":
			return true
		if subject == "文" and player.hero_name in ["张梓昊","林韩戈"]:
			return true
	if target == null:
		return false
	if subject == "文" and not target.no_skills and target.hero_name in ["林智轩","张启杰"]:
		return true
	return player.hero_name == "余嘉星" and not player.no_skills and player.distance_to(target.player_id,seat_order,players) == 1


func attack_allowed(player: PlayerState, card: Dictionary, target: PlayerState) -> bool:
	return not _attack_limit_reached(player) or free_attack(player,card,target)


func no_dodge(source: PlayerState, target: PlayerState, card: Dictionary) -> bool:
	var subject := CardData.variant_of(card)
	if not target.no_skills:
		if target.hero_name == "林韩戈" and subject == "理" or target.hero_name in ["郭伟宸","林昊"] and subject == "文":
			return true
	if source == null or source.no_skills:
		return false
	if source.hero_name == "余嘉星":
		return source.distance_to(target.player_id,seat_order,players) <= 2 and source.hand_cards.size() - int(source.hand_cards.has(card)) >= target.hand_cards.size()
	return false


func equipment_color(player: PlayerState) -> String:
	var color := ""
	for eq in player.equipment_cards():
		if color != "" and color != card_color(eq):
			return ""
		color = card_color(eq)
	return color


func gain_mark(player: PlayerState, key: String, count: int) -> void:
	if player == null or player.no_skills or count <= 0:
		return
	player.marks[key] = int(player.marks.get(key,0)) + count
	if key == "米" and player.hero_name == "叶宸哲":
		var milestones := {3:"绿尸",6:"OUT",9:"皮梭",12:"皮梭王"}
		for mark in milestones:
			if player.marks[key] >= mark and not player.granted_skills.has(milestones[mark]):
				player.granted_skills.append(milestones[mark])
	_log("%s 获得 %d 个「%s」（共 %d 个）" % [player.name, count, key, player.marks[key]])


var gain_chain := {}

func on_hand_gain(player: PlayerState, count: int) -> void:
	if count <= 0 or player == null or dealing:
		return
	for seat in seat_order:
		var owner: PlayerState = players[seat]
		if owner.is_alive and owner.hero_name == "陈冠融" and player.favor.get(seat,0)==9 and not owner.no_skills and not gain_chain.has(seat):
			gain_chain[seat] = true
			draw_cards(seat,1)
			gain_chain.erase(seat)
	if player.no_skills:
		return
	match player.hero_name:
		"叶宸哲":
			gain_mark(player,"米",1)
		"林智轩":
			gain_mark(player,"智",1)


func change_favor(owner: PlayerState, other: PlayerState, delta: int) -> void:
	if owner == null or owner.hero_name != "陈冠融" or owner == other or owner.no_skills:
		return
	var previous := int(other.favor.get(owner.player_id,0))
	if previous < 9:
		other.favor[owner.player_id] = clampi(previous + delta,0,9)
		other.marks["好感度"] = other.favor[owner.player_id]
		_log("%s 对 %s 的好感度为 %d" % [other.name,owner.name,other.marks["好感度"]])


func _blocking_pending() -> bool:
	## await_play 只是"轮到你出牌"的标记，不阻塞；其余 pending 均阻塞。
	if pending_action.is_empty():
		return false
	return _pending_type() != "await_play"


func _ok(message: String = "") -> Dictionary:
	return {"success": true, "message": message}


func _fail(message: String) -> Dictionary:
	return {"success": false, "message": message}


# ---------------------------------------------------------------------------
# 大厅与开局
# ---------------------------------------------------------------------------

## 规则实现见 rules/lobby.gd
func add_player(pid: String, pname: String) -> bool:
	return _lobby.add_player(pid, pname)


func start_game(hero_choices: Dictionary = {}, brawl: bool = false,
		forced_roles: Dictionary = {}, team: bool = false, team_open: bool = false) -> bool:
	return _lobby.start_game(hero_choices, brawl, forced_roles, team, team_open)


func _assign_teams(open_ids: bool) -> void:
	_lobby._assign_teams(open_ids)


func _seat_lords_first() -> void:
	_lobby._seat_lords_first()


func foes_of(pid: String) -> Array[String]:
	return _lobby.foes_of(pid)


func side_of(pid: String) -> Array[String]:
	return _lobby.side_of(pid)


static func _role_camp(role: int) -> String:
	if role == Role.LORD or role == Role.LOYALIST:
		return "lord"
	return "rebel" if role == Role.REBEL else ""


func is_last_of_side(pid: String) -> bool:
	return _lobby.is_last_of_side(pid)


func music_cue(viewer: String) -> String:
	return _lobby.music_cue(viewer)


func did_win(pid: String) -> bool:
	return _lobby.did_win(pid)


func last_stand_now() -> bool:
	return _lobby.last_stand_now()


func _build_role_list(n: int) -> Array[int]:
	return _lobby._build_role_list(n)


# ---------------------------------------------------------------------------
# 牌堆操作
# ---------------------------------------------------------------------------

## 规则实现见 rules/deck.gd
func _shuffle(arr: Array) -> void:
	_deck._shuffle(arr)


func _reshuffle() -> void:
	_deck._reshuffle()


func _take_deck_card() -> Dictionary:
	return _deck._take_deck_card()


func draw_cards(pid: String, count: int) -> Array[Dictionary]:
	return _deck.draw_cards(pid, count)


func _to_discard(card: Dictionary) -> void:
	_deck._to_discard(card)
	_mark_resolving_discarded(card)


func play_response(player: PlayerState, card: Dictionary) -> void:
	# 只在校验通过后调用，弃置代价和虚拟响应不在此列。
	_discard_hand_card(player, card)
	_record_play(player.player_id, [card], [], "discard", true)


func record_discard(player: PlayerState, cards: Array) -> void:
	if not cards.is_empty():
		_record_play(player.player_id, cards, [], "discarded", false)


func record_active_play(pid: String, cards: Array, targets: Array, destination := "discard") -> void:
	_record_play(pid, cards, targets, destination, false)


func _record_play(pid: String, cards: Array, targets: Array, destination: String, response: bool) -> void:
	var serial := 1 if recent_plays.is_empty() else int(recent_plays.back()["seq"]) + 1
	recent_plays.append({"seq": serial, "player_id": pid, "cards": cards.duplicate(true),
			"targets": targets.duplicate(), "destination": destination, "response": response})
	if recent_plays.size() > 6:
		recent_plays.pop_front()


## 记录一张「已打出但结算链还没收完」的牌，供界面留在桌面中央展示。
func _hold_resolving_card(player: PlayerState, card: Dictionary) -> void:
	if player == null or card.is_empty():
		return
	var cid := int(card.get("card_id", -1))
	for rec in resolving_cards:
		if int((rec.get("card", {}) as Dictionary).get("card_id", -2)) == cid:
			return
	resolving_cards.append({
		"player_id": String(player.player_id),
		"player_name": String(player.name),
		"card": card,
		"to_discard": false,
	})


## 撤掉一张误挂上去的牌（出牌失败或装备直接进装备区时）。
func _unhold_resolving_card(card: Dictionary) -> void:
	var cid := int(card.get("card_id", -1))
	for i in range(resolving_cards.size() - 1, -1, -1):
		if int((resolving_cards[i].get("card", {}) as Dictionary).get("card_id", -2)) == cid:
			resolving_cards.remove_at(i)
			return


## 这张牌已经进弃牌堆（规则上），界面等结算链结束后再飞过去。
func _mark_resolving_discarded(card: Dictionary) -> void:
	var cid := int(card.get("card_id", -1))
	for rec in resolving_cards:
		if int((rec.get("card", {}) as Dictionary).get("card_id", -2)) == cid:
			rec["to_discard"] = true
			return


## 结算链收尾：桌面中央的待结算牌一次性放回弃牌堆（界面按前后差演飞牌）。
func _clear_resolving_cards() -> void:
	resolving_cards.clear()


## 待结算的牌被技能从弃牌堆拿走（如【奸雄】）：不飞去弃牌堆，改为淡出。
func _mark_resolving_kept(card: Dictionary) -> void:
	var cid := int(card.get("card_id", -1))
	for rec in resolving_cards:
		if typeof(rec) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = rec.get("card", {})
		if int(c.get("card_id", -2)) == cid:
			rec["to_discard"] = false


func _after_armor_lost(player: PlayerState, card: Dictionary) -> void:
	_deck._after_armor_lost(player, card)


func _discard_hand_card(player: PlayerState, card: Dictionary) -> void:
	_deck._discard_hand_card(player, card)


func _consume_hand_card(player: PlayerState, card: Dictionary) -> void:
	_deck._consume_hand_card(player, card)


func _discardable_count(target: PlayerState) -> int:
	return _deck._discardable_count(target)


func _discard_target_cards(target: PlayerState, n: int) -> void:
	_deck._discard_target_cards(target, n)


func _check_lianying(player: PlayerState) -> void:
	_deck._check_lianying(player)


# ---------------------------------------------------------------------------
# 回合流程
# ---------------------------------------------------------------------------

## 规则实现见 rules/turn_flow.gd
func _start_turn() -> void:
	_turn._start_turn()


func is_judging() -> bool:
	return _pending_type() == "judge_roll"


func advance_judge(delta: float) -> bool:
	if not is_judging() or _judge_draw.is_empty() or phase != GamePhase.PLAYING:
		return false
	judge_elapsed += maxf(delta, 0.0)
	if judge_elapsed < JUDGE_TOTAL_SEC:
		return false
	var judged := _judge_draw
	_judge_draw = {}
	pending_action = {}
	judge_elapsed = 0.0
	_turn.reveal_judge(current_player(), judged)
	return true


func _judge_phase() -> void:
	_turn._judge_phase()


func _judge_next(player: PlayerState) -> void:
	_turn._judge_next(player)


func _next_alive_after(pid: String) -> String:
	return _turn._next_alive_after(pid)


func _draw_phase() -> void:
	_turn._draw_phase()


func _enter_play() -> void:
	_turn._enter_play()


func _back_to_play() -> void:
	_turn._back_to_play()


func _chain_finished() -> void:
	_turn._chain_finished()


func _any_dying() -> bool:
	return _turn._any_dying()


func end_turn(pid: String) -> Dictionary:
	return _turn.end_turn(pid)


func discard_to_limit(pid: String, card_ids: Array) -> Dictionary:
	return _turn.discard_to_limit(pid, card_ids)


func _skip_rest_of_turn(player: PlayerState) -> void:
	_turn._skip_rest_of_turn(player)


func _finish_turn() -> void:
	_turn._finish_turn()


func _advance_turn() -> void:
	_turn._advance_turn()


## 【卷死各位】开局钩子：规则实现在 rules/lobby.gd
func _lin_opening() -> void:
	_lobby._lin_opening()


## 【真的在卖弱】/ 【兵王】/ 【古一中…】的回合钩子：规则实现在 rules/turn_flow.gd
func _return_bingwang() -> void:
	_turn._return_bingwang()


func _resolve_weak(player: PlayerState) -> void:
	_turn._resolve_weak(player)


func _lin_snapshot(player: PlayerState) -> void:
	_turn._lin_snapshot(player)


func _lin_clear(player: PlayerState) -> void:
	_turn._lin_clear(player)


# ---------------------------------------------------------------------------
# 出牌入口
# ---------------------------------------------------------------------------

## 规则实现见 rules/play_entry.gd
func play_card(pid: String, card_id: int, targets: Array[String] = [],
		use_as: String = "") -> Dictionary:
	return _play.play_card(pid, card_id, targets, use_as)


# ---------------------------------------------------------------------------
# 基本牌
# ---------------------------------------------------------------------------

func _play_basic(player: PlayerState, card: Dictionary, tag: String, targets: Array[String]) -> Dictionary:
	return _play._play_basic(player, card, tag, targets)


func _can_use_as_attack(player: PlayerState, card: Dictionary) -> bool:
	return _play._can_use_as_attack(player, card)


func trick_convert_tag(player: PlayerState, card: Dictionary, tag: String) -> String:
	return _play.trick_convert_tag(player, card, tag)


func _can_use_as_dodge(player: PlayerState, card: Dictionary) -> bool:
	return _play._can_use_as_dodge(player, card)


func _find_attack_card(player: PlayerState) -> Dictionary:
	return _play._find_attack_card(player)


func _has_attack_answer(player: PlayerState) -> bool:
	return _play._has_attack_answer(player)


func _has_dodge_answer(player: PlayerState) -> bool:
	return _play._has_dodge_answer(player)


func _has_aoe_answer(player: PlayerState, trick_tag: String) -> bool:
	return _play._has_aoe_answer(player, trick_tag)


func _settle_cause_card() -> void:
	_play._settle_cause_card()


func _open_dodge(pa: Dictionary, wait_msg: String) -> Dictionary:
	return _play._open_dodge(pa, wait_msg)


func _open_duel(pa: Dictionary, wait_msg: String) -> Dictionary:
	return _play._open_duel(pa, wait_msg)


func _open_borrow(pa: Dictionary, wait_msg: String) -> Dictionary:
	return _play._open_borrow(pa, wait_msg)


func _attack_limit_reached(player: PlayerState) -> bool:
	return _play._attack_limit_reached(player)


func _armor_blocks_attack(target: PlayerState, card: Dictionary,
		ignore_armor: bool = false, is_fire: bool = false) -> String:
	return _play._armor_blocks_attack(target, card, ignore_armor, is_fire)


func _bagua_repels(target: PlayerState) -> bool:
	return _play._bagua_repels(target)


func attack_convert_skill(player: PlayerState, card: Dictionary, tag: String) -> String:
	return _play.attack_convert_skill(player, card, tag)


func _peach_convert_tag(player: PlayerState, card: Dictionary, tag: String) -> String:
	return _play._peach_convert_tag(player, card, tag)


func _attack_max_targets(player: PlayerState) -> int:
	return _play._attack_max_targets(player)


## 规则实现见 rules/attack.gd
func _play_attack(player: PlayerState, card: Dictionary, targets: Array[String],
		convert_skill: String = "", bonus: int = 0) -> Dictionary:
	return _attack._play_attack(player, card, targets, convert_skill, bonus)


func _effective_attack_range(player: PlayerState, target_pid: String) -> int:
	## 【爆发力】王熠：自己回合距离 -1（等价攻击范围 +1）；
	## 回合结束后别人算他的距离 +1（等价别人打他时范围 -1，最低 1）。
	## 【意志力】：体力 1 时【肘】无距离限制。
	if player == null:
		return 0
	var reach := player.attack_range()
	if not player.no_skills and player.hero_name == "王熠" and player.hp == 1:
		return 99
	return maxi(1, reach)


# ---------------------------------------------------------------------------
# 武器主动技
# ---------------------------------------------------------------------------

const ZHANGBA := "丈八蛇矛"

## 会在【肘】打出去之后「问一手」的武器：名字要写进 await_weapon_choice 的 payload，
## 桌面按钮的文案和人机的取舍都按它认。
const CHASE_SWORD := "青龙偃月刀"
const ROCK_AXE := "贯石斧"
const ICE_SWORD := "寒冰剑"
const QILIN_BOW := "麒麟弓"
## 被动效果：把这一刀变成火刀 / 一次点多个人。
const FIRE_FAN := "朱雀羽扇"
const HALBERD := "方天画戟"


func zhangba_ready(player: PlayerState) -> bool:
	return _attack.zhangba_ready(player)


func use_zhangba(pid: String, card_ids: Array, targets: Array[String] = []) -> Dictionary:
	return _attack.use_zhangba(pid, card_ids, targets)


# ---------------------------------------------------------------------------
# 锦囊牌
# ---------------------------------------------------------------------------

## 规则实现见 rules/trick.gd
func _play_stratagem(player: PlayerState, card: Dictionary, tag: String, targets: Array[String],
		convert_skill: String = "") -> Dictionary:
	return _trick._play_stratagem(player, card, tag, targets, convert_skill)


# ---------------------------------------------------------------------------
# 装备牌
# ---------------------------------------------------------------------------

func _play_equipment(player: PlayerState, card: Dictionary) -> Dictionary:
	return _play._play_equipment(player, card)


func _unequip(player: PlayerState, slot: String) -> Dictionary:
	return _play._unequip(player, slot)


# ---------------------------------------------------------------------------
# 烦死了询问链
# ---------------------------------------------------------------------------

func _open_nullify(user: PlayerState, card: Dictionary, stage: Dictionary) -> void:
	_trick._open_nullify(user, card, stage)


func _alive_ids_without(exclude_pid: String) -> Array[String]:
	return _trick._alive_ids_without(exclude_pid)


func _holds_nullification(pid: String) -> bool:
	return _trick._holds_nullification(pid)


func _nullify_ask_order(exclude_pid: String) -> Array[String]:
	return _trick._nullify_ask_order(exclude_pid)


func _open_judge_nullify(player: PlayerState, card: Dictionary, judged: Dictionary,
		tag: String) -> void:
	_trick.open_judge_nullify(player, card, judged, tag)


func _apply_judge_effect(player: PlayerState, card: Dictionary, judged: Dictionary,
		tag: String) -> void:
	_turn._apply_judge_effect(player, card, judged, tag)


func _close_nullify() -> void:
	_trick._close_nullify()


func _prune_nullify_queue(pa: Dictionary) -> void:
	_trick._prune_nullify_queue(pa)


func _open_pick_card(user_id: String, target_id: String, mode: String) -> void:
	_trick._open_pick_card(user_id, target_id, mode)


func _judge_area_has(player: PlayerState, tag: String) -> bool:
	return _trick._judge_area_has(player, tag)


func _open_harvest(user_id: String) -> void:
	_trick._open_harvest(user_id)


func _grant_harvest(pid: String, card: Dictionary) -> void:
	_trick._grant_harvest(pid, card)


func _open_harvest_pick() -> void:
	_trick._open_harvest_pick()


func respond_harvest(pid: String, card_id: int) -> Dictionary:
	return _trick.respond_harvest(pid, card_id)


func _finish_harvest() -> void:
	_trick._finish_harvest()


# ---------------------------------------------------------------------------
# 异步响应：闪 / 无懈 / 群体锦囊 / 垫脚
# ---------------------------------------------------------------------------

func respond_dodge(pid: String, card_id: int = -1) -> Dictionary:
	return _attack.respond_dodge(pid, card_id)


## ---------------------------------------------------------------------------
## 【肘】结算链：被闪掉 / 命中 / 多名目标逐位推进 / 武器追加效果
## ---------------------------------------------------------------------------

func _on_dodge_weapon_option(attacker: PlayerState) -> String:
	return _attack._on_dodge_weapon_option(attacker)


func _attack_dodged(attacker: PlayerState, target: PlayerState, pa: Dictionary) -> Dictionary:
	return _attack._attack_dodged(attacker, target, pa)


func _qilin_ready(attacker: PlayerState, target: PlayerState) -> bool:
	return _attack._qilin_ready(attacker, target)


func _resolve_attack_hit(attacker: PlayerState, target: PlayerState, pa: Dictionary) -> Dictionary:
	return _attack._resolve_attack_hit(attacker, target, pa)


func _advance_attack(pa: Dictionary, msg: String) -> Dictionary:
	return _attack._advance_attack(pa, msg)


func _weapon_choice_pa(attacker: PlayerState, weapon: String, stage: String,
		target_id: String, pa: Dictionary) -> Dictionary:
	return _attack._weapon_choice_pa(attacker, weapon, stage, target_id, pa)


func _attack_chain_resume(pa: Dictionary, msg: String, weapon: bool = false) -> Dictionary:
	return _attack._attack_chain_resume(pa, msg, weapon)


func _weapon_continue(pa: Dictionary, msg: String) -> Dictionary:
	return _attack._weapon_continue(pa, msg)


func respond_weapon_choice(pid: String, accept: bool) -> Dictionary:
	return _attack.respond_weapon_choice(pid, accept)


func respond_axe_discard(pid: String, card_ids: Array) -> Dictionary:
	return _attack.respond_axe_discard(pid, card_ids)


func _axe_chosen(player: PlayerState, card_ids: Array, need: int) -> Array[Dictionary]:
	return _attack._axe_chosen(player, card_ids, need)


func _apply_weapon_choice(attacker: PlayerState, target: PlayerState,
		weapon: String, pa: Dictionary) -> Dictionary:
	return _attack._apply_weapon_choice(attacker, target, weapon, pa)


func _decline_pre_damage(attacker: PlayerState, target: PlayerState, pa: Dictionary) -> Dictionary:
	return _attack._decline_pre_damage(attacker, target, pa)


func _take_horse(target: PlayerState) -> Dictionary:
	return _attack._take_horse(target)


func respond_fanjian(pid: String, suit: String) -> Dictionary:
	return _trick.respond_fanjian(pid, suit)


func respond_nullify(pid: String, play: bool, card_id: int = -1) -> Dictionary:
	return _trick.respond_nullify(pid, play, card_id)


func _aoe_advance(pa: Dictionary) -> void:
	_trick._aoe_advance(pa)


func respond_aoe(pid: String, card_id: int = -1) -> Dictionary:
	return _trick.respond_aoe(pid, card_id)


func respond_duel(pid: String, card_id: int = -1) -> Dictionary:
	return _trick.respond_duel(pid, card_id)


func respond_pick_card(pid: String, card_id: int = -1) -> Dictionary:
	return _trick.respond_pick_card(pid, card_id)


## 规则实现见 rules/damage.gd
func _detach_card(player: PlayerState, card: Dictionary) -> bool:
	return _damage._detach_card(player, card)


func respond_borrow_sword(pid: String, card_id: int = -1) -> Dictionary:
	return _trick.respond_borrow_sword(pid, card_id)


func respond_peach(pid: String, play: bool, card_id: int = -1) -> Dictionary:
	return _damage.respond_peach(pid, play, card_id)


func _rescue_dying(dying: PlayerState, peach_pa: Dictionary) -> void:
	_damage._rescue_dying(dying, peach_pa)


# ---------------------------------------------------------------------------
# 伤害 / 濒死 / 死亡 / 胜负
# ---------------------------------------------------------------------------

func _deal_damage(source: PlayerState, target: PlayerState, amount: int, cause_card: Dictionary = {},
		is_fire: bool = false, ignore_armor: bool = false, resume: Dictionary = {}) -> void:
	_damage._deal_damage(source, target, amount, cause_card, is_fire, ignore_armor, resume)


func _trigger_damage_skills(source: PlayerState, target: PlayerState, cause_card: Dictionary,
		resume: Dictionary = {}) -> void:
	_damage._trigger_damage_skills(source, target, cause_card, resume)


func _holds_peach(pid: String) -> bool:
	return _damage._holds_peach(pid)


## 神模式开关：全能的神（四色转换）只在玩家手动开启后生效。
## 引擎自己不弹按钮——开着才算，是为了让「关模式」真的能退回普通出牌。
var _jiuzu_parent: Dictionary = {}
var test_layout := false  # 固定座次的历史测试场景专用
var dealing := false
var round_number := 1
var round_seats: Array[String] = []
var shen_mode := false
var shen_by_seat := {}


func shen_enabled(player: PlayerState) -> bool:
	return not player.no_skills and shen_by_seat.get(player.player_id,shen_mode)


func set_shen_mode(on: bool) -> void:
	shen_mode = on


## 【全能的神】黑桃牌当【烦死了】：无懈询问链与 respond_nullify 都走这一道门。
func _number_life(player: PlayerState, tag: String) -> void:
	## 陈子谦【数字人生】：打出「无 / 延时锦囊 / 骰子」后掷 1–3，
	## 1 摸一张、2 攒一个数字标记、3 重新判定一次（第二下是 3 就收手，避免死循环）。
	if player == null or player.hero_name != "陈子谦":
		return
	if tag != "void" and tag != "delay" and tag != "dice":
		return
	for attempt in 2:
		var roll := _rng.randi_range(1, 3)
		if roll == 1:
			draw_cards(player.player_id, 1)
			_log("%s 发动【数字人生】掷出 1：摸 1 张牌" % player.name)
			return
		if roll == 2:
			player.number_marks += 1
			_log("%s 发动【数字人生】掷出 2：获得 1 个「数字」标记（共 %d 个）"
					% [player.name, player.number_marks])
			return
		_log("%s 发动【数字人生】掷出 3：重新判定" % player.name)
	_log("%s 发动【数字人生】连续两次 3，本轮不再结算" % player.name)


func _can_use_as_nullification(player: PlayerState, card: Dictionary) -> bool:
	if card_tag(card) == "nullification":
		return true
	if player == null or player.no_skills or player.hero_name != "神·薛祺畅" or not shen_enabled(player):
		return false
	return int(card.get("suit", -1)) == CardData.Suit.SPADES


func _is_peach_card(player: PlayerState, card: Dictionary) -> bool:
	## 手里这张牌能不能当【大台北】用：真大台北，或神·薛祺畅的红桃。
	## 求桃队列和 respond_peach 都走这一处，别让两边的判定互相对不上。
	if player != null and player.hero_name == "黄宇程" and player.player_id != current_player_id and not player.no_skills and card_color(card) == "red":
		return true
	if card_tag(card) == "peach":
		return true
	return player != null and not player.no_skills and player.hero_name == "神·薛祺畅" and shen_enabled(player) \
			and int(card.get("suit", -1)) == CardData.Suit.HEARTS


func _peach_ask_order(dying_pid: String) -> Array[String]:
	return _damage._peach_ask_order(dying_pid)


func _handle_dying(player: PlayerState, source: PlayerState, resume: Dictionary = {}) -> void:
	_damage._handle_dying(player, source, resume)


func _finish_death(dying: PlayerState, peach_pa: Dictionary) -> void:
	_damage._finish_death(dying, peach_pa)


func _check_win() -> void:
	_damage._check_win()
	if phase != GamePhase.PLAYING:
		_clear_resolving_cards()


# ---------------------------------------------------------------------------
# 主动技
# ---------------------------------------------------------------------------

## 点一下就真能发动的主动技——和下面 use_skill 的 match 分支一一对应。
## 桌面按这张表决定技能排摆不摆按钮：表外的技要么根本没做（张辽【突袭】、
## 大乔【国色】），要么是自动触发的（奸雄/刚烈/反馈/连营）或走打牌那条路
## （甘宁【奇袭】）。给它们摆一颗点下去只换来一句驳回的哑按钮，比不摆更糟。
const CAST_SKILLS: Array[String] = ["制衡","苦肉","仁德","反间","肘击","诛九族","天籁之音","可靠","er","gal高手","会玩"]


## 规则实现见 rules/skills.gd
func use_skill(pid: String, skill_name: String, params: Dictionary = {}) -> Dictionary:
	return _skills.use_skill(pid, skill_name, params)


func _use_zhiheng(player: PlayerState, params: Dictionary) -> Dictionary:
	return _skills._use_zhiheng(player, params)


func _use_rende(player: PlayerState, params: Dictionary) -> Dictionary:
	return _skills._use_rende(player, params)


func _use_fanjian(player: PlayerState, params: Dictionary) -> Dictionary:
	return _skills._use_fanjian(player, params)


func _use_kurou(player: PlayerState) -> Dictionary:
	return _skills._use_kurou(player)


func _use_zhouji(player: PlayerState, params: Dictionary) -> Dictionary:
	return _skills._use_zhouji(player, params)


func _use_jiuzu(player: PlayerState) -> Dictionary:
	return _skills._use_jiuzu(player)


func _play_yoxi(player: PlayerState) -> Dictionary:
	return _play._play_yoxi(player)


## 【Big胆】：在陈子谦攻击范围内的人，不能用【肘】【垫脚】【音游】点他。
func _big_dan_blocks(source: PlayerState, target: PlayerState, tag: String) -> bool:
	if source == null or target == null or source.player_id == target.player_id:
		return false
	if target.no_skills or target.hero_name != "陈子谦":
		return false
	if tag != "attack" and tag != "duel" and tag != "indulgence":
		return false
	var dist := target.distance_to(source.player_id, seat_order, players)
	return dist <= target.attack_range()


## 【冰冰冰】结算：无效 / 吃伤害再视为使用【月考】。
func respond_qin(pid: String, choice: String) -> Dictionary:
	return _damage.respond_qin(pid, choice)


## 【般一】神·薛祺畅：回合外手牌少于 3 张时立即补到 3。
## 加锁防重入：draw_cards 会写日志、日志又会触发快照，不锁会递归。
var _ban_yi_busy := false


func _maybe_ban_yi() -> void:
	if _ban_yi_busy or dealing or phase != GamePhase.PLAYING:
		return
	if current_player_id == "":
		return
	_ban_yi_busy = true
	for pid in seat_order:
		var p: PlayerState = players.get(pid)
		if p == null or not p.is_alive or p.no_skills or p.hero_name != "神·薛祺畅":
			continue
		if str(pid) == current_player_id:
			continue
		var need := 3 - p.hand_cards.size()
		if need > 0:
			draw_cards(str(pid), need)
	_ban_yi_busy = false


# ---------------------------------------------------------------------------
# 序列化
# ---------------------------------------------------------------------------

## 规则实现见 rules/state_io.gd
func get_game_state(for_player_id: String = "") -> Dictionary:
	## 般一是「回合外手牌少于 3 立即补」：状态快照前补一次，
	## 任何一次操作后的刷新都会立刻看到补牌，而不是等到回合结束。
	_maybe_ban_yi()
	return _state_io.get_game_state(for_player_id)


func _role_visible(viewer: String, pid: String) -> bool:
	return _state_io._role_visible(viewer, pid)


func _visible_team_lords(viewer: String) -> Dictionary:
	return _state_io._visible_team_lords(viewer)


func _serialize_pending() -> Dictionary:
	return _state_io._serialize_pending()
