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
##     await_nullify       等待【无懈可击】询问链  -> respond_nullify()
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

## 玩家人数 -> 各身份数量（4~12 人局；超出时使用兜底公式）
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
var seat_order: Array[String] = []

## 牌堆与弃牌堆（均为卡牌 Dictionary 列表）
var deck: Array[Dictionary] = []
var discard_pile: Array[Dictionary] = []

## 当前回合玩家
var current_player_id: String = ""
## 回合编号，从 1 开始
var turn_number: int = 0

var phase: int = GamePhase.LOBBY
var turn_phase: int = TurnPhase.START

## 当前挂起的异步响应，见文件头注释；空字典表示没有
var pending_action: Dictionary = {}

## 对局日志
var game_log: Array[String] = []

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

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


# ---------------------------------------------------------------------------
# 玩家状态（内部类）
# ---------------------------------------------------------------------------

class PlayerState extends RefCounted:
	## 单个玩家的完整状态。卡牌一律使用 Dictionary 表示。

	var player_id: String = ""
	var name: String = ""
	var hero_name: String = ""
	var hp: int = 0
	var max_hp: int = 4
	## 手牌。equipment 各槽位存卡牌字典，空槽为 {}。
	var hand_cards: Array[Dictionary] = []
	var equipment: Dictionary = {
		"weapon": {}, "armor": {}, "horse_plus": {}, "horse_minus": {},
	}
	## 判定区：延时锦囊（音乐 / 直升机）按使用顺序排队，回合开始时依次判定。
	var judge_area: Array[Dictionary] = []
	## 本回合被【音乐】判定命中，跳过出牌阶段
	var indulged: bool = false
	## Role 数值（-1 表示无身份）
	var role: int = -1
	var is_alive: bool = true
	## 已阵亡
	var is_dying: bool = false
	## 濒死中
	var attack_used: int = 0
	## 孙权【制衡】每回合限一次的标记
	var zhiheng_used: bool = false
	## 刘备【仁德】每回合限一次的标记
	var rende_used: bool = false
	## 周瑜【反间】每回合限一次的标记
	var fanjian_used: bool = false

	func hand_limit() -> int:
		## 手牌上限 = 当前体力（至少保留 1 张，濒死/阵亡后不再弃牌）
		return maxi(1, hp)

	func attack_range() -> int:
		## 攻击范围：武器 attack_range，无武器时为 1
		var weapon: Dictionary = equipment.get("weapon", {})
		if weapon.is_empty():
			return 1
		return int(weapon.get("attack_range", 1))

	func has_weapon(weapon_name: String) -> bool:
		var weapon: Dictionary = equipment.get("weapon", {})
		return not weapon.is_empty() and str(weapon.get("name", "")) == weapon_name

	func has_armor(armor_name: String) -> bool:
		var armor: Dictionary = equipment.get("armor", {})
		return not armor.is_empty() and str(armor.get("name", "")) == armor_name

	func has_horse_plus() -> bool:
		return not equipment.get("horse_plus", {}).is_empty()

	func has_horse_minus() -> bool:
		return not equipment.get("horse_minus", {}).is_empty()

	func equipment_cards() -> Array[Dictionary]:
		var cards: Array[Dictionary] = []
		for slot in ["weapon", "armor", "horse_plus", "horse_minus"]:
			var card: Dictionary = equipment.get(slot, {})
			if not card.is_empty():
				cards.append(card)
		return cards

	func distance_to(target_id: String, all_seat_order: Array, all_players: Dictionary) -> int:
		## 座位距离（取顺时针/逆时针较小者），再按马匹修正：
		## 目标的 +1 马使其更难够到，自己的 -1 马拉近距离。
		## 只统计存活玩家（死人不再隔开距离）。
		if target_id == player_id:
			return 0
		var order: Array[String] = []
		for pid in all_seat_order:
			var p: PlayerState = all_players.get(str(pid))
			if p != null and p.is_alive:
				order.append(str(pid))
		if not order.has(player_id) or not order.has(target_id):
			return 99
		var n := order.size()
		var my_idx := order.find(player_id)
		var their_idx := order.find(target_id)
		var clockwise := (their_idx - my_idx + n) % n
		var counter := (my_idx - their_idx + n) % n
		var base := mini(clockwise, counter)
		var target: PlayerState = all_players.get(target_id)
		if target != null and target.has_horse_plus():
			base += 1
		if has_horse_minus():
			base -= 1
		return maxi(1, base)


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
	elif t == CardData.CardType.STRATAGEM:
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

func add_player(pid: String, pname: String) -> bool:
	## 大厅阶段加入一名玩家（按加入顺序排座）。
	if phase != GamePhase.LOBBY:
		return false
	if players.has(pid) or seat_order.size() >= MAX_PLAYERS:
		return false
	var p := PlayerState.new()
	p.player_id = pid
	p.name = pname
	players[pid] = p
	seat_order.append(pid)
	_log("%s 加入了游戏" % pname)
	return true


func start_game(hero_choices: Dictionary = {}, brawl: bool = false,
		forced_roles: Dictionary = {}, team: bool = false, team_open: bool = false) -> bool:
	## 开始对局：分配武将与身份、洗牌、每人摸 4 张、开启首个回合。
	## hero_choices: player_id -> 武将名；未选择的武将随机且不重复。
	## team=true 时为 2V2（须 4 人，座位奇偶分队）；brawl=true 为大乱斗。
	## team_open 只在 2V2 里有用：true = 明牌（四家身份全亮、主公 +1 体力），
	## false = 谜底（对面身份不公开、主公没有加成）。
	if phase != GamePhase.LOBBY:
		return false
	var n := seat_order.size()
	if n < 1 or n > MAX_PLAYERS:
		return false
	## 2V2 只有 4 人局；人数不符则退回身份局/大乱斗，避免出现 3 人一队。
	team = team and n == TEAM_PLAYERS
	brawl_mode = brawl or n <= BRAWL_MAX_PLAYERS
	team_mode = team
	## 形参和成员重名，GDScript 里不加 self 改的就是形参：那份 team_open 只活在
	## 这次调用里，状态与身份打码读到的成员永远是 false，明牌档会被当成谜底档。
	self.team_open = team and team_open
	## 大乱斗和 2V2 谜底都不给「坐门口那位先手」留位置：开局先把座位洗一遍。
	## 隔位同队是按洗后的顺序现算的，敌我照样相邻交错，不会因为洗牌变成队友贴脸。
	if brawl_mode or (team_mode and not team_open):
		_shuffle(seat_order)

	# --- 重置引擎与玩家状态 ---
	deck = CardData.create_deck()
	_shuffle(deck)
	discard_pile = []
	game_log = []
	pending_action = {}
	role_distribution = {}
	teams = {}
	team_lords = {}
	winner_team = ""
	winner_id = ""
	lord_player_id = ""
	turn_number = 1
	phase = GamePhase.PLAYING

	var pool: Array[String] = HeroData.hero_names()
	_shuffle(pool)
	## 点名要的武将先一律从随机池里摘出去，再逐座位发牌（和 game.py 的先摘后发一致）。
	## 边发边摘会出问题：排在前头的座位随机补牌时，有概率正好补走后面那位点名的那张，
	## 剩下那个人只能也拿一张随机的——玩家选了大乔却拿到赵云，界面一句说明都没有。
	var picks: Array[String] = []
	for want in hero_choices.values():
		var want_name := String(want)
		if pool.has(want_name):
			pool.erase(want_name)
			picks.append(want_name)
	var taken: Array[String] = []

	for pid in seat_order:
		var p: PlayerState = players[pid]
		p.hand_cards = []
		p.equipment = {"weapon": {}, "armor": {}, "horse_plus": {}, "horse_minus": {}}
		p.judge_area = []
		p.indulged = false
		p.is_alive = true
		p.is_dying = false
		p.attack_used = 0
		p.zhiheng_used = false
		p.rende_used = false
		p.fanjian_used = false
		p.role = Role.NONE
		# 武将：优先玩家自选；没点、名字不存在、或和别人撞了同一个将的，
		# 从池头随机补一张，保证一桌不会出现两个同名武将。
		var hero_name := str(hero_choices.get(pid, ""))
		if not picks.has(hero_name) or taken.has(hero_name):
			hero_name = pool.pop_front() if not pool.is_empty() else ""
		taken.append(hero_name)
		p.hero_name = hero_name
		var hero: Dictionary = HeroData.get_hero(hero_name)
		p.hp = int(hero.get("max_hp", 4))
		p.max_hp = int(hero.get("max_hp", 4))

	# --- 身份分配 ---
	if brawl_mode:
		_log("=== 游戏开始！大乱斗模式 共 %d 名玩家 ===" % n)
		_log("没有身份，各打各的，最后活着的那个赢；先手随机")
	elif team_mode:
		_assign_teams(team_open)
		_log("=== 游戏开始！2V2 %s 共 %d 名玩家 ==="
				% ["明牌赛" if team_open else "谜底赛", n])
		## 藏着就要说一声：不告诉玩家对面为什么是问号，他只当界面坏了。
		if team_open:
			_log("四家身份全部翻开，主公体力上限 +1；出牌顺序：主 → 主 → 忠 → 忠")
		else:
			_log("对队友翻开身份牌；对面两位的身份不公开，谁是主公自己读")
			_log("谜底赛主公没有体力加成，从血珠上看不出来；出牌顺序随机")
	else:
		var roles := _build_role_list(n)
		## forced_roles 只用于离线预览（Web 导出）：指定身份先从随机表里摘掉，
		## 剩下的身份才发给未指定的座位，避免出现两个主公。正式对局不传，行为不变。
		for pid in forced_roles.keys():
			var want := int(forced_roles[pid])
			for j in range(roles.size() - 1, -1, -1):
				if int(roles[j]) == want:
					roles.remove_at(j)
					break
		_shuffle(roles)
		var free := 0
		for i in seat_order.size():
			var pid := seat_order[i]
			var p: PlayerState = players[pid]
			var role := int(forced_roles.get(pid, roles[free] if free < roles.size() else Role.NONE))
			if not forced_roles.has(pid):
				free += 1
			p.role = role
			role_distribution[p.player_id] = role
			if role == Role.LORD:
				lord_player_id = p.player_id
				# 主公体力上限 +1
				p.max_hp += 1
				p.hp += 1
		_log("=== 游戏开始！身份局 共 %d 名玩家 ===" % n)
		_log("主公体力上限 +1，由主公先动手")

	for pid in seat_order:
		var p: PlayerState = players[pid]
		_log("%s (%s) 体力 %d/%d" % [p.name, p.hero_name, p.hp, p.max_hp])
		draw_cards(pid, 4)

	# --- 首个回合：身份局主公先手，2V2 明牌是排好序的那位主公，其余从洗过的座位头上开始 ---
	current_player_id = str(lord_player_id) if (not team_mode and lord_player_id != "") \
			else seat_order[0]
	_start_turn()
	return true


func _assign_teams(open_ids: bool) -> void:
	## 2V2 分队：座位奇偶分两队，保证相邻座位一定是对手，攻击范围就按座位距离算。
	## 每队随机一人担任主公，另一人是忠臣。
	## 只有明牌档给主公 +1 体力：谜底档一亮加成，血珠数就把主公写在脸上了，
	## 「谁是主公自己读」这条规矩当场作废。
	var members: Array = [[], []]
	for i in seat_order.size():
		var team := i % 2
		teams[seat_order[i]] = team
		members[team].append(seat_order[i])
	for team in members.size():
		var seats: Array = members[team]
		var lord_idx := _rng.randi_range(0, seats.size() - 1)
		for i in seats.size():
			var p: PlayerState = players[str(seats[i])]
			p.role = Role.LORD if i == lord_idx else Role.LOYALIST
			role_distribution[p.player_id] = p.role
			if p.role == Role.LORD:
				team_lords[team] = p.player_id
				lord_player_id = p.player_id
				if open_ids:
					p.max_hp += 1
					p.hp += 1
	if open_ids:
		_seat_lords_first()


## 明牌档的出牌顺序写死：一方主公 → 另一方主公 → 一方忠臣 → 另一方忠臣。
## 两家主公先动，第一手就是主公对话；忠臣垫在后面，护驾的牌才留得住。
## 按队号交替排，隔位同队这条规矩才守得住——顺序一动，座位距离跟着动。
func _seat_lords_first() -> void:
	if team_lords.size() != 2:
		return
	var order: Array[String] = []
	for team in [0, 1]:
		var lord := str(team_lords.get(team, ""))
		if lord == "" or not seat_order.has(lord):
			return
		order.append(lord)
	for team in [0, 1]:
		for pid in seat_order:
			if int(teams.get(pid, -1)) == team and not order.has(pid):
				order.append(pid)
	if order.size() == seat_order.size():
		seat_order = order


func foes_of(pid: String) -> Array[String]:
	## 可被指定为目标的座位：存活的其他玩家。2V2 下排除己方队友。
	## 群体锦囊与【无懈可击】询问链仍走 _alive_ids_without()，误伤队友是规则允许的。
	var ids: Array[String] = []
	var my_team := int(teams.get(pid, -1))
	for other in _alive_ids_without(pid):
		if team_mode and int(teams.get(other, -1)) == my_team:
			continue
		ids.append(other)
	return ids


## 同一条战壕里的座位（含自己）。2V2 认队号；身份局按身份分两家——主公和忠臣
## 本来就互相要打，反贼互相是同伴；内奸谁都不算，大乱斗压根没有阵营。
## 后两种回空表，调用方按「凑不出一伙人就不算绝境」处理。
func side_of(pid: String) -> Array[String]:
	var out: Array[String] = []
	if brawl_mode or not players.has(pid):
		return out
	if team_mode:
		var mine := int(teams.get(pid, -1))
		if mine < 0:
			return out
		for other in seat_order:
			if int(teams.get(other, -2)) == mine:
				out.append(other)
		return out
	var camp := _role_camp((players[pid] as PlayerState).role)
	if camp == "":
		return out
	for other in seat_order:
		if _role_camp((players[other] as PlayerState).role) == camp:
			out.append(other)
	return out


static func _role_camp(role: int) -> String:
	if role == Role.LORD or role == Role.LOYALIST:
		return "lord"
	return "rebel" if role == Role.REBEL else ""


## 自己这一伙是不是被打到只剩他一个。开局就一个人的（内奸、大乱斗）永远 false：
## 那是规则给的位置，不是战友们一个接一个倒下。死人也不算——他已经不在桌上了。
func is_last_of_side(pid: String) -> bool:
	if phase != GamePhase.PLAYING:
		return false
	var mates := side_of(pid)
	if mates.size() < 2 or not mates.has(pid):
		return false
	var me: PlayerState = players[pid]
	if not me.is_alive:
		return false
	for other in mates:
		if other != pid and (players[other] as PlayerState).is_alive:
			return false
	return true


## 整张桌子是不是已经打进绝境。两条口径任一命中就算：
##   1) 有一条开局不止一个人的阵营线，如今只剩一个活人（2V2 任意一队、身份局的主忠与反贼）；
##   2) 场上只剩两个活人——那就是最后一挑一，大乱斗与内奸这种「天生一个人」的座位
##      靠这一条上位，不然他们从第一回合起就「只剩自己」，曲子会响一整局。
## 这是牌桌的状态，不是某一位的私事，所以逐人包和观战席那一份读到的是同一个布尔值，
## 绝境那首也就全场一起换。
func last_stand_now() -> bool:
	if phase != GamePhase.PLAYING:
		return false
	if _alive_ids().size() == 2:
		return true
	for pid in seat_order:
		if is_last_of_side(pid):
			return true
	return false


func _build_role_list(n: int) -> Array[int]:
	## 按人数生成身份列表（主公恰 1 个）。
	var counts := {Role.LORD: 1, Role.LOYALIST: 1, Role.REBEL: 1, Role.RENEGADE: 1}
	match n:
		4:
			counts = {Role.LORD: 1, Role.LOYALIST: 1, Role.REBEL: 1, Role.RENEGADE: 1}
		5:
			counts = {Role.LORD: 1, Role.LOYALIST: 1, Role.REBEL: 2, Role.RENEGADE: 1}
		6:
			counts = {Role.LORD: 1, Role.LOYALIST: 1, Role.REBEL: 3, Role.RENEGADE: 1}
		7:
			counts = {Role.LORD: 1, Role.LOYALIST: 2, Role.REBEL: 3, Role.RENEGADE: 1}
		8:
			counts = {Role.LORD: 1, Role.LOYALIST: 2, Role.REBEL: 3, Role.RENEGADE: 2}
		9:
			counts = {Role.LORD: 1, Role.LOYALIST: 2, Role.REBEL: 4, Role.RENEGADE: 2}
		10:
			counts = {Role.LORD: 1, Role.LOYALIST: 3, Role.REBEL: 4, Role.RENEGADE: 2}
		_:
			# 11/12 人兜底：忠内各占约四分之一，反贼占其余
			var loyalist := maxi(1, (n - 3) / 3)
			var rebel := maxi(2, (n - 2) / 2)
			var renegade := maxi(1, n - 1 - loyalist - rebel)
			counts = {Role.LORD: 1, Role.LOYALIST: loyalist, Role.REBEL: rebel, Role.RENEGADE: renegade}
	var roles: Array[int] = []
	for r in counts.keys():
		for _i in counts[r]:
			roles.append(r)
	return roles


# ---------------------------------------------------------------------------
# 牌堆操作
# ---------------------------------------------------------------------------

## Fisher-Yates 洗牌。Godot 的 Array 没有 shuffle()，RandomNumberGenerator
## 也没有 shuffle_array()，因此自己实现，统一走 _rng 以便复现。
func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _reshuffle() -> void:
	## 牌堆耗尽时将弃牌堆洗回牌堆。
	if discard_pile.is_empty():
		return
	for card in discard_pile:
		deck.append(card)
	discard_pile = []
	_shuffle(deck)
	_log("牌堆已重新洗牌")


func _take_deck_card() -> Dictionary:
	## 取牌堆顶一张；牌堆空则自动洗牌，无牌可洗返回空字典。
	if deck.is_empty():
		_reshuffle()
	if deck.is_empty():
		return {}
	return deck.pop_front()


func draw_cards(pid: String, count: int) -> Array[Dictionary]:
	## 摸牌：牌堆不足时先回收弃牌堆；返回实际摸到的牌。
	var player: PlayerState = players.get(pid)
	var drawn: Array[Dictionary] = []
	if player == null or not player.is_alive:
		return drawn
	for _i in count:
		var card := _take_deck_card()
		if card.is_empty():
			break
		player.hand_cards.append(card)
		drawn.append(card)
	if not drawn.is_empty():
		_log("%s 摸 %d 张牌" % [player.name, drawn.size()])
	return drawn


func _to_discard(card: Dictionary) -> void:
	discard_pile.append(card)


func _after_armor_lost(player: PlayerState, card: Dictionary) -> void:
	## 【白银狮子】：防具离开装备区时回复 1 点体力。
	if str(card.get("name", "")) != "白银狮子":
		return
	if player == null or not player.is_alive or player.hp >= player.max_hp:
		return
	player.hp += 1
	_log("%s 的【白银狮子】离开装备区，回复 1 点体力" % player.name)


func _discard_hand_card(player: PlayerState, card: Dictionary) -> void:
	## 从手牌移出一张并放入弃牌堆；陆逊【连营】在失去最后手牌后补一张。
	if not player.hand_cards.has(card):
		## 这张牌已经被结算链拿走了（奸雄捡走、刚烈弃掉），不能再进第二次堆。
		return
	player.hand_cards.erase(card)
	_to_discard(card)
	_check_lianying(player)


func _consume_hand_card(player: PlayerState, card: Dictionary) -> void:
	## 从手牌移出一张但不进弃牌堆：延时锦囊的去向要等无懈链结算。
	player.hand_cards.erase(card)
	_check_lianying(player)


func _discardable_count(target: PlayerState) -> int:
	## 【寒冰剑】要问得值：手牌加装备凑不出两张的人，拆不动也就不问了。
	return target.hand_cards.size() + target.equipment_cards().size()


func _discard_target_cards(target: PlayerState, n: int) -> void:
	## 随机拆走 n 张牌，手牌和装备一起进候选池——被拆的是哪张玩家说了不算。
	var pool: Array[Dictionary] = []
	for card in target.hand_cards:
		pool.append(card)
	for card in target.equipment_cards():
		pool.append(card)
	pool.shuffle()
	var removed := 0
	for card in pool:
		if removed >= n:
			break
		if _detach_card(target, card):
			_to_discard(card)
			removed += 1
			_log("　　弃置了 %s 的【%s】" % [target.name, str(card.get("name", ""))])


func _check_lianying(player: PlayerState) -> void:
	## 【连营】陆逊：当你失去最后的手牌后，你可以摸一张牌。
	if player.hero_name == "陆逊" and player.is_alive and not player.is_dying \
			and phase == GamePhase.PLAYING and player.hand_cards.is_empty():
		draw_cards(player.player_id, 1)
		_log("%s 发动【连营】，摸 1 张牌" % player.name)


# ---------------------------------------------------------------------------
# 回合流程
# ---------------------------------------------------------------------------

func _start_turn() -> void:
	## START 阶段：重置每回合标记，随后判定、摸牌进入 PLAY。
	var player := current_player()
	if player == null:
		return
	player.attack_used = 0
	player.zhiheng_used = false
	player.rende_used = false
	player.fanjian_used = false
	player.indulged = false
	turn_phase = TurnPhase.START
	_log("=== 第 %d 回合：%s(%s) ===" % [turn_number, player.name, player.hero_name])

	_judge_phase()


func _judge_phase() -> void:
	## JUDGE 阶段：依次结算判定区里的延时锦囊，判完进入摸牌阶段。
	var player := current_player()
	if player == null or not player.is_alive:
		return
	turn_phase = TurnPhase.JUDGE
	if player.judge_area.is_empty():
		_draw_phase()
		return
	_judge_next(player)


func _judge_next(player: PlayerState) -> void:
	## 判定区最前面那张牌的判定。判定牌翻开后进弃牌堆，
	## 延时锦囊本身按牌义销毁（直升机命中）或下家转交（未命中）。
	if phase != GamePhase.PLAYING:
		return
	if player == null or not player.is_alive or player.judge_area.is_empty():
		_draw_phase()
		return
	var card: Dictionary = player.judge_area[0]
	player.judge_area.pop_front()
	var judged := _take_deck_card()
	if judged.is_empty():
		_to_discard(card)
		_log("%s 的【%s】无牌可判，置入弃牌堆" % [player.name, str(card.get("name", ""))])
		_judge_next(player)
		return
	_to_discard(judged)
	var tag := card_tag(card)
	_log("%s 的【%s】判定：%s" % [player.name, str(card.get("name", "")), card_label(judged)])

	if tag == "indulgence":
		_to_discard(card)
		if int(judged.get("suit", -1)) == CardData.Suit.CLUBS:
			_log("判定为梅花，【音乐】失效")
		else:
			player.indulged = true
			_log("%s 判定不为梅花，本回合跳过出牌阶段" % player.name)
		_judge_next(player)
		return

	if tag == "lightning":
		var suit := int(judged.get("suit", -1))
		var number := int(judged.get("number", 0))
		if suit == CardData.Suit.SPADES and number >= 2 and number <= 9:
			_to_discard(card)
			_log("判定为黑桃 %d，【直升机】对 %s 造成 3 点雷电伤害" % [number, player.name])
			# 先挂上 await_judge，濒死求大台北结算完才能继续判后面的牌
			pending_action = {"type": "await_judge", "player": player.player_id}
			_deal_damage(null, player, 3, {})
			if phase != GamePhase.PLAYING or _pending_type() == "await_peach":
				return
			pending_action = {}
			if not player.is_alive:
				return
			_judge_next(player)
			return
		# 未命中：整张牌原封不动交给下家的判定区
		var next_id := _next_alive_after(player.player_id)
		if next_id == "":
			_to_discard(card)
			_log("已无人可接手，【直升机】置入弃牌堆")
		else:
			var next_player: PlayerState = players[next_id]
			next_player.judge_area.append(card)
			_log("判定未触发，【直升机】交给 %s" % next_player.name)
		_judge_next(player)
		return

	# 不是延时锦囊（不该出现在判定区）：直接弃置
	_to_discard(card)
	_judge_next(player)


func _next_alive_after(pid: String) -> String:
	## 座位顺序上下一位存活玩家（含回绕），没人存活时返回空串。
	var n := seat_order.size()
	if n == 0:
		return ""
	var idx := seat_order.find(pid)
	if idx < 0:
		idx = 0
	for step in range(1, n + 1):
		var candidate := str(seat_order[(idx + step) % n])
		var p: PlayerState = players.get(candidate)
		if p != null and p.is_alive:
			return candidate
	return ""


func _draw_phase() -> void:
	## 摸 2 张（周瑜【英姿】摸 3），随后进入出牌阶段。
	var player := current_player()
	if player == null:
		return
	var count := 2
	if player.hero_name == "周瑜":
		count = 3
		_log("%s 发动【英姿】，摸 3 张牌" % player.name)
	draw_cards(player.player_id, count)
	_enter_play()


func _enter_play() -> void:
	## 进入出牌阶段；被【音乐】判中的玩家直接跳过出牌，走结束回合流程。
	turn_phase = TurnPhase.PLAY
	var player := current_player()
	if player != null and player.indulged:
		player.indulged = false
		_log("%s 受【音乐】影响，跳过出牌阶段" % player.name)
		end_turn(player.player_id)
		return
	_back_to_play()


func _back_to_play() -> void:
	## 结算链结束后回到当前玩家的出牌窗口。
	if phase != GamePhase.PLAYING or current_player_id == "":
		pending_action = {}
		return
	var player := current_player()
	if player == null or not player.is_alive or player.is_dying:
		# 回合主人已阵亡/濒死：交由死亡/求大台北流程处理轮转
		pending_action = {}
		return
	pending_action = {"type": "await_play", "player": current_player_id}


func _chain_finished() -> void:
	## 一次伤害/锦囊结算链结束后的统一出口：
	## 若已插入濒死求大台北或游戏结束，则不恢复出牌窗口。
	if phase != GamePhase.PLAYING:
		pending_action = {}
		return
	if _pending_type() == "await_peach":
		return
	if _any_dying():
		# 防御：结算链被打断导致求大台北窗口丢失，这里补发求大台北
		pending_action = {}
		for p in players.values():
			if p.is_dying:
				_handle_dying(p, null)
				return
		return
	pending_action = {}
	var cp := current_player()
	if cp == null or not cp.is_alive:
		# 回合主人已阵亡：轮转下一位
		_advance_turn()
		return
	_back_to_play()


func _any_dying() -> bool:
	for p in players.values():
		if p.is_dying:
			return true
	return false


func end_turn(pid: String) -> Dictionary:
	## 结束出牌：进入弃牌阶段（克己可跳过），随后轮转下一位存活玩家。
	if phase != GamePhase.PLAYING:
		return _fail("游戏未在进行中")
	if _blocking_pending():
		return _fail("请先处理当前待响应的操作")
	if _any_dying():
		return _fail("还有角色处于濒死状态，请先结算求大台北")
	if pid != current_player_id:
		return _fail("还没到你的回合")
	var player := current_player()
	if player == null or not player.is_alive:
		return _fail("玩家不存在或已阵亡")
	if turn_phase != TurnPhase.PLAY:
		return _fail("当前阶段不能结束回合")

	pending_action = {}
	# 【克己】吕蒙：本回合未使用【肘】则跳过弃牌阶段
	if player.hero_name == "吕蒙" and player.attack_used == 0 \
			and player.hand_cards.size() > player.hand_limit():
		_log("%s 发动【克己】，跳过弃牌阶段" % player.name)
		_finish_turn()
		return _ok("克己：已跳过弃牌阶段")

	if player.hand_cards.size() > player.hand_limit():
		turn_phase = TurnPhase.DISCARD
		var over := player.hand_cards.size() - player.hand_limit()
		_log("%s 进入弃牌阶段，需弃置 %d 张" % [player.name, over])
		return _ok("请弃置 %d 张牌" % over)

	_finish_turn()
	return _ok("回合结束")


func discard_to_limit(pid: String, card_ids: Array) -> Dictionary:
	## 弃牌阶段：弃置指定手牌，直到不超过手牌上限。
	if phase != GamePhase.PLAYING:
		return _fail("游戏未在进行中")
	var player: PlayerState = players.get(pid)
	if player == null:
		return _fail("玩家不存在")
	if pid != current_player_id or turn_phase != TurnPhase.DISCARD:
		return _fail("当前不需要弃牌")
	if card_ids.is_empty():
		return _fail("请选择要弃置的手牌")
	## 一次点几张都收，但只按需要的那几张算：多选的留在手里，不算弃过头。
	var need := maxi(0, player.hand_cards.size() - player.hand_limit())
	if need == 0:
		## 已经在上限之内：这一句不该被当成「你没牌可弃」的错误。
		return _ok("手牌未超出上限，无需弃置")
	var moved := 0
	for cid in card_ids:
		if moved >= need:
			break
		var card := _find_hand_card(player, int(cid))
		if not card.is_empty():
			_discard_hand_card(player, card)
			moved += 1
	if moved == 0:
		return _fail("手牌中没有这些牌")
	if player.hand_cards.size() > player.hand_limit():
		# 允许 UI 逐张弃牌：已弃置的牌生效，返回剩余需弃置数量
		var left := player.hand_cards.size() - player.hand_limit()
		_log("%s 弃置 %d 张，还需弃置 %d 张" % [player.name, moved, left])
		return _ok("还需弃置 %d 张" % left)
	_log("%s 弃牌完毕，保留 %d 张" % [player.name, player.hand_cards.size()])
	_finish_turn()
	return _ok("弃牌完成")


func _finish_turn() -> void:
	## END 阶段：触发回合结束效果（当前无）并轮转。
	turn_phase = TurnPhase.END
	_advance_turn()


func _advance_turn() -> void:
	## 移动到下一位存活玩家的回合。
	if phase != GamePhase.PLAYING:
		return
	var alive := _alive_ids()
	if alive.is_empty():
		_check_win()
		return
	var idx := seat_order.find(current_player_id)
	if idx < 0:
		idx = 0
	# 沿座位号顺序找下一位存活者（含回绕）
	var n := seat_order.size()
	for step in range(1, n + 1):
		var pid := seat_order[(idx + step) % n]
		var p: PlayerState = players[pid]
		if p.is_alive:
			current_player_id = pid
			break
	turn_number += 1
	_check_win()
	if phase == GamePhase.PLAYING:
		_start_turn()


# ---------------------------------------------------------------------------
# 出牌入口
# ---------------------------------------------------------------------------

func play_card(pid: String, card_id: int, targets: Array[String] = []) -> Dictionary:
	## 在当前出牌阶段使用一张手牌。targets 为目标玩家 id 列表。
	if phase != GamePhase.PLAYING:
		return _fail("游戏未在进行中")
	if _blocking_pending():
		return _fail("请先处理当前待响应的操作")
	var player: PlayerState = players.get(pid)
	if player == null or not player.is_alive:
		return _fail("玩家不存在或已阵亡")
	if pid != current_player_id:
		return _fail("还没到你的回合")
	if turn_phase != TurnPhase.PLAY:
		return _fail("当前不能出牌")

	var card := _find_hand_card(player, card_id)
	if card.is_empty():
		return _fail("你没有这张牌")

	var tag := card_tag(card)
	var result: Dictionary
	# 装备牌被成功"使用"时进入装备区而非弃牌堆；但若是被技能当其他牌使用
	# （如甘宁【奇袭】把装备当小测），它仍然要正常消耗，否则会重复使用。
	var placed_in_equipment := false
	# 延时锦囊使用后先去判定区，无懈链结束才知道该弃还是该留，这里不能进弃牌堆。
	var into_judge_area := tag == "indulgence" or tag == "lightning"
	var convert := attack_convert_skill(player, card, tag)
	var trick_convert := trick_convert_tag(player, card, tag)
	## 代答的那一路会在 play_card 内部一路走到伤害结算，先记下这张牌，
	## 结算链开跑前由 _settle_cause_card() 把它按正常路线落进弃牌堆。
	_casting_card = card
	if convert != "":
		# 武将技能转化：关羽【武圣】红色牌当肘 / 赵云【龙胆】闪当肘（需指定目标）
		result = _play_attack(player, card, targets, convert)
	elif trick_convert != "" and not targets.is_empty():
		# 甘宁【奇袭】：黑色牌当【小测】使用（需指定目标）
		result = _play_stratagem(player, card, trick_convert, targets, "奇袭")
	elif tag == "attack" or tag == "dodge" or tag == "peach":
		result = _play_basic(player, card, tag, targets)
	elif tag == "weapon" or tag == "armor" or tag == "horse_plus" or tag == "horse_minus":
		result = _play_equipment(player, card)
		placed_in_equipment = bool(result.get("success", false))
	else:
		result = _play_stratagem(player, card, tag, targets)
	_casting_card = {}

	if result.get("success", false) and not placed_in_equipment:
		if into_judge_area:
			# 延时锦囊从手牌摘出但暂存于无懈链，等结算决定去留
			_consume_hand_card(player, card)
		else:
			# 基本/锦囊牌（含被技能转化的装备牌）结算后置入弃牌堆
			_discard_hand_card(player, card)
	return result


# ---------------------------------------------------------------------------
# 基本牌
# ---------------------------------------------------------------------------

func _play_basic(player: PlayerState, card: Dictionary, tag: String, targets: Array[String]) -> Dictionary:
	if tag == "attack":
		return _play_attack(player, card, targets)
	if tag == "dodge":
		return _fail("【闪】只能在成为【肘】的目标后打出")
	# 大台北：仅在自己受伤时可用（濒死救人在 await_peach 流程中）
	if player.hp >= player.max_hp:
		return _fail("体力已满，不能使用【大台北】")
	player.hp += 1
	_log("%s 使用【大台北】，回复 1 点体力（%d/%d）" % [player.name, player.hp, player.max_hp])
	return _ok("回复 1 点体力")


func _can_use_as_attack(player: PlayerState, card: Dictionary) -> bool:
	## 【武圣】关羽：红色牌当肘；【龙胆】赵云：闪当肘。
	var tag := card_tag(card)
	if tag == "attack":
		return true
	if tag == "dodge" and player.hero_name == "赵云":
		return true
	if player.hero_name == "关羽" and card_color(card) == "red":
		return true
	return false


func trick_convert_tag(player: PlayerState, card: Dictionary, tag: String) -> String:
	## 判断这张牌能否依靠武将技能当锦囊使用，返回锦囊 tag（空串表示不能）。
	## 甘宁【奇袭】：一张黑色牌当【小测】使用。
	## 只转化本身没有“指定目标的用法”的牌（闪/大台北/装备），否则会与牌本身的用法冲突
	## （例如甘宁的黑色【肘】仍按【肘】结算，黑色【融侨楼废墟】仍按锦囊结算）。
	if tag != "dodge" and tag != "peach" and tag != "weapon" \
			and tag != "armor" and tag != "horse_plus" and tag != "horse_minus":
		return ""
	if player.hero_name == "甘宁" and card_color(card) == "black":
		return "discard"
	return ""


func _can_use_as_dodge(player: PlayerState, card: Dictionary) -> bool:
	## 常规【闪】；赵云可用【肘】当闪。
	var tag := card_tag(card)
	if tag == "dodge":
		return true
	if tag == "attack" and player.hero_name == "赵云":
		return true
	return false


func _find_attack_card(player: PlayerState) -> Dictionary:
	## 手里能当【肘】打出的第一张牌：先找真【肘】，再看武将的转化牌。
	## 顺序和服务器那版一致，【青龙偃月刀】追的那一刀就按它烧牌。
	for card in player.hand_cards:
		if card_tag(card) == "attack":
			return card
	for card in player.hand_cards:
		if _can_use_as_attack(player, card):
			return card
	return {}


func _has_attack_answer(player: PlayerState) -> bool:
	## 手里有没有能当【肘】打出的牌（垫脚、跑操、借刀都按这一条问人）。
	return not _find_attack_card(player).is_empty()


func _has_dodge_answer(player: PlayerState) -> bool:
	## 手里有没有能当【闪】打出的牌。【龙胆】把肘当闪，所以也算。
	for card in player.hand_cards:
		if _can_use_as_dodge(player, card):
			return true
	return false


func _has_aoe_answer(player: PlayerState, trick_tag: String) -> bool:
	## 这一位能不能应答群体锦囊。本引擎的【八卦阵】只在【肘】命中前判一次，
	## 群体锦囊够不着，所以这里不算它。
	if trick_tag == "barbarian":
		return _has_attack_answer(player)
	return _has_dodge_answer(player)


func _settle_cause_card() -> void:
	## 代答前先把刚打出的这张牌落进弃牌堆。
	## 正常打问的路线里 play_card 一返回就把它弃了，响应者看到的是「牌已进堆」的盘面；
	## 代答却在 play_card 内部一路打到伤害结算，不先弃牌奸雄就捡不到牌、
	## 反馈和刚烈还能把这整张牌再从出牌者手里拿走一次。
	if _casting_card.is_empty():
		return
	var cid := int(_casting_card.get("card_id", -1))
	for pid in seat_order:
		var p: PlayerState = players.get(pid)
		if p == null:
			continue
		for i in p.hand_cards.size():
			if int(p.hand_cards[i].get("card_id", -1)) == cid:
				_discard_hand_card(p, p.hand_cards[i])
				return


func _open_dodge(pa: Dictionary, wait_msg: String) -> Dictionary:
	## 挂出 await_dodge；手里没有【闪】可打的人，这一问只有「不出」一个答案，
	## 当场替他答完——走的还是那个 respond_dodge，防具、伤害、阵亡一样都不绕。
	pending_action = pa
	var target: PlayerState = players.get(str(pa.get("target", "")))
	if target == null or not target.is_alive or _has_dodge_answer(target):
		return _ok(wait_msg)
	_settle_cause_card()
	return respond_dodge(target.player_id, -1)


func _open_duel(pa: Dictionary, wait_msg: String) -> Dictionary:
	## 挂出 await_duel；轮值的那位一张肘都拿不出来就直接判他失败。
	pending_action = pa
	var cur: PlayerState = players.get(str(pa.get("current", "")))
	if cur == null or not cur.is_alive or _has_attack_answer(cur):
		_log(wait_msg)
		return _ok(wait_msg)
	_settle_cause_card()
	return respond_duel(cur.player_id, -1)


func _open_borrow(pa: Dictionary, wait_msg: String) -> Dictionary:
	## 挂出 await_borrow_sword；持有者没有肘可打，这一问就只剩「交出武器」。
	pending_action = pa
	var holder: PlayerState = players.get(str(pa.get("player", "")))
	if holder == null or not holder.is_alive or _has_attack_answer(holder):
		_log(wait_msg)
		return _ok(wait_msg)
	_settle_cause_card()
	return respond_borrow_sword(holder.player_id, -1)


func _attack_limit_reached(player: PlayerState) -> bool:
	## 每回合限一次【肘】；张飞【咆哮】与诸葛连弩不限次数。
	if player.hero_name == "张飞" or player.has_weapon("诸葛连弩"):
		return false
	return player.attack_used >= 1


func _armor_blocks_attack(target: PlayerState, card: Dictionary,
		ignore_armor: bool = false, is_fire: bool = false) -> String:
	## 藤甲只挡普通肘，火肘不但穿甲还多烧 1 点（见 _deal_damage）；仁王盾免疫黑色肘。
	## ignore_armor 是【青釭剑】：它连藤甲带仁王盾一起无视。
	if ignore_armor:
		return ""
	if target.has_armor("藤甲") and not is_fire:
		return "【藤甲】使普通【肘】无效"
	if target.has_armor("仁王盾") and card_color(card) == "black":
		return "【仁王盾】使黑色【肘】无效"
	return ""


func _bagua_repels(target: PlayerState) -> bool:
	## 【八卦阵】判定：翻出红色视同打出一张【闪】，判定牌进弃牌堆。
	if not target.has_armor("八卦阵"):
		return false
	var judge := _take_deck_card()
	if judge.is_empty():
		return false
	_to_discard(judge)
	if card_color(judge) == "red":
		_log("%s 的【八卦阵】判定为红色（【%s】），视同打出【闪】" % [
			target.name, str(judge.get("name", ""))])
		return true
	_log("%s 的【八卦阵】判定为黑色（【%s】），仍需打出【闪】" % [
		target.name, str(judge.get("name", ""))])
	return false


func attack_convert_skill(player: PlayerState, card: Dictionary, tag: String) -> String:
	## 判断这张牌能否依靠武将技能当【肘】使用，返回技能名（空串表示不能）。
	## 关羽【武圣】：任意红色牌当肘；赵云【龙胆】：闪当肘。
	## 注意：牌本身就是【肘】时返回空串，走正常结算。
	if tag == "attack":
		return ""
	if not _can_use_as_attack(player, card):
		return ""
	if player.hero_name == "关羽":
		return "武圣"
	if player.hero_name == "赵云":
		return "龙胆"
	return ""


func _attack_max_targets(player: PlayerState) -> int:
	## 【方天画戟】：手里只剩这一张【肘】时能一次点三名对手，
	## 多一个目标就是多挨一刀，所以画戟的那张肘要留到最后再打。
	if player.has_weapon(HALBERD) and player.hand_cards.size() == 1:
		return 3
	return 1


func _play_attack(player: PlayerState, card: Dictionary, targets: Array[String], convert_skill: String = "") -> Dictionary:
	## 使用【肘】：校验距离/武器范围/防具，然后挂起 await_dodge。
	## 【八卦阵】的判定挪到了响应那一步（见 respond_dodge）：
	## 刀被挡下之后还能不能追加一手，是它被闪掉的那一刻才定的事。
	if not _can_use_as_attack(player, card):
		return _fail("这张牌不能当【肘】使用")
	if _attack_limit_reached(player):
		return _fail("本回合已使用过【肘】")
	if targets.is_empty():
		return _fail("请选择目标")
	var is_fire := player.has_weapon(FIRE_FAN)
	var ignore_armor := player.has_weapon("青釭剑")
	var chosen: Array[String] = []
	for tid in targets:
		if chosen.size() >= _attack_max_targets(player):
			break
		var target: PlayerState = players.get(tid)
		if target == null or not target.is_alive:
			return _fail("目标不存在或已阵亡")
		if tid == player.player_id:
			return _fail("不能对自己使用【肘】")
		## 界面已经不让点队友，这里兜的是机器人算错和改包两种情况。
		if not foes_of(player.player_id).has(tid):
			return _fail("%s 是队友，不能成为目标" % target.name)
		var dist := player.distance_to(tid, seat_order, players)
		if dist > player.attack_range():
			return _fail("%s 距离太远（距离 %d，攻击范围 %d）" % [target.name, dist, player.attack_range()])
		var block := _armor_blocks_attack(target, card, ignore_armor, is_fire)
		if block != "":
			return _fail("%s 的%s" % [target.name, block])
		if ignore_armor and not (target.equipment.get("armor", {}) as Dictionary).is_empty():
			_log("%s 的【青釭剑】无视 %s 的防具" % [player.name, target.name])
		chosen.append(tid)

	player.attack_used += 1
	var names := ""
	for tid in chosen:
		names += ("、" if names != "" else "") + (players.get(tid) as PlayerState).name
	if chosen.size() > 1:
		_log("%s 发动【%s】，对 %s 使用了【肘】" % [player.name, HALBERD, names])
	elif convert_skill != "":
		_log("%s 发动【%s】，以【%s】当【肘】对 %s 使用" % [
			player.name, convert_skill, str(card.get("name", "")), names])
	else:
		_log("%s 对 %s 使用【肘】" % [player.name, names])
	if is_fire:
		## 这一行只说「视为火【肘】」，不重复「使用了【肘】」：
		## 出牌那一声上一行已经响过，同一刀不该响两遍。
		_log("【%s】生效，此【肘】视为火【肘】" % FIRE_FAN)
	var first: PlayerState = players.get(chosen[0])
	return _open_dodge({
		"type": "await_dodge",
		"target": chosen[0],
		"attacker": player.player_id,
		"card": card,
		## 画戟点名的后面几位排队等结算：闪掉/打完这一位才轮到下一位。
		"remaining_targets": chosen.slice(1, chosen.size()),
		"is_fire": is_fire,
		"ignore_armor": ignore_armor,
	}, "等待 %s 响应【闪】" % first.name)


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
	## 【丈八蛇矛】能不能发动：轮到自己出牌、这一回合还没肘过、手里够两张。
	## 界面拿它决定按钮露不露（用不上的按钮不该摆在桌上），人机拿它决定这一手打不打。
	if player == null or not player.is_alive:
		return false
	if phase != GamePhase.PLAYING or _blocking_pending():
		return false
	if player.player_id != current_player_id or turn_phase != TurnPhase.PLAY:
		return false
	return player.has_weapon(ZHANGBA) and not _attack_limit_reached(player) \
			and player.hand_cards.size() >= 2


func use_zhangba(pid: String, card_ids: Array, targets: Array[String] = []) -> Dictionary:
	## 发动【丈八蛇矛】：两张手牌当一张【肘】。
	## 校验顺序与服务器那版（game.py 的 use_zhangba）逐条对齐，
	## 这样单机练手时看到的拒绝理由，和联机时被服务器驳回的那句是同一句话。
	if phase != GamePhase.PLAYING:
		return _fail("游戏未在进行中")
	if _blocking_pending():
		return _fail("请先处理当前待响应的操作")
	var player: PlayerState = players.get(pid)
	if player == null or not player.is_alive:
		return _fail("玩家不存在或已阵亡")
	if pid != current_player_id or turn_phase != TurnPhase.PLAY:
		return _fail("只能在你的出牌阶段使用")
	if not player.has_weapon(ZHANGBA):
		return _fail("你没有装备【丈八蛇矛】")
	if _attack_limit_reached(player):
		return _fail("本回合已经出过【肘】了")

	## 同一个 card_id 点两次不算两张牌，先去重再数个数。
	var ids: Array = []
	for raw in card_ids:
		if not ids.has(int(raw)):
			ids.append(int(raw))
	if ids.size() != 2:
		return _fail("请选择两张手牌")
	var cards: Array[Dictionary] = []
	for cid in ids:
		var card := _find_hand_card(player, int(cid))
		if card.is_empty():
			return _fail("所选的牌不在你的手牌中")
		cards.append(card)

	if targets.is_empty():
		return _fail("请选择目标")
	var target: PlayerState = players.get(targets[0])
	if target == null or not target.is_alive or target.player_id == player.player_id:
		return _fail("无效的目标")
	## 界面已经不让点队友，这里兜的是机器人算错和改包两种情况；
	## 蛇矛攻击范围 3，2V2 里对角那位队友本来就够得着。
	if not foes_of(player.player_id).has(target.player_id):
		return _fail("%s 是队友，不能成为目标" % target.name)
	var dist := player.distance_to(target.player_id, seat_order, players)
	if dist > player.attack_range():
		return _fail("目标距离太远（距离 %d，攻击范围 %d）" % [dist, player.attack_range()])
	## 两张牌都是黑色才凑成一张黑色【肘】，仁王盾挡得住；一红一黑没有颜色，谁都挡不住。
	var both_black := card_color(cards[0]) == "black" and card_color(cards[1]) == "black"
	if target.has_armor("藤甲"):
		## 蛇矛和朱雀羽扇抢同一个武器栏，永远凑不出火肘，所以这里没有「普通」之外的分支。
		return _fail("%s 的【藤甲】使普通【肘】无效" % target.name)
	if target.has_armor("仁王盾") and both_black:
		return _fail("%s 的【仁王盾】使黑色【肘】无效" % target.name)

	## 两张牌先按正常路线落进弃牌堆，之后的响应链（奸雄捡牌、反馈拿牌）才看得见它们。
	for card in cards:
		_discard_hand_card(player, card)
	player.attack_used += 1

	_log("%s 发动【%s】，将两张牌当【肘】对 %s 使用" % [player.name, ZHANGBA, target.name])
	return _open_dodge({
		"type": "await_dodge",
		"target": target.player_id,
		"attacker": player.player_id,
		"card": cards[0],
		## 防具在这里已经按「两张同黑才算黑色肘」判过一遍了，挂进响应链时别再拿
		## cards[0] 的颜色重判一次——一红一黑那两张会因先哪张而忽而被仁王盾挡住。
		## 只跳过防具这一格，【八卦阵】的判定该翻还是要翻。
		"armor_checked": true,
	}, "等待 %s 响应【闪】" % target.name)


# ---------------------------------------------------------------------------
# 锦囊牌
# ---------------------------------------------------------------------------

func _play_stratagem(player: PlayerState, card: Dictionary, tag: String, targets: Array[String],
		convert_skill: String = "") -> Dictionary:
	if tag == "nullification":
		return _fail("【无懈可击】需在锦囊结算前作为响应打出")

	if tag == "duel":
		# 垫脚：拼【肘】，先不出者受 1 点伤害
		if targets.is_empty():
			return _fail("请选择目标")
		var target: PlayerState = players.get(targets[0])
		if target == null or not target.is_alive or target.player_id == player.player_id:
			return _fail("无效的目标")
		_log("%s 对 %s 使用【垫脚】" % [player.name, target.name])
		_open_nullify(player, card, {"stage": "duel", "initiator": player.player_id, "target": target.player_id})
		return _ok("等待【无懈可击】响应")

	if tag == "barbarian" or tag == "archery":
		# 群体锦囊：其余存活者逐人响应（跑操出肘 / 月考出闪）
		_log("%s 使用【%s】" % [player.name, str(card.get("name", ""))])
		_open_nullify(player, card, {"stage": "aoe", "source": player.player_id})
		return _ok("等待【无懈可击】响应")

	if tag == "draw2":
		# 底盘：立即摸 2（无响应窗口，简化处理）
		draw_cards(player.player_id, 2)
		_log("%s 使用【底盘】，摸 2 张牌" % player.name)
		return _ok("摸 2 张牌")

	if tag == "discard" or tag == "steal":
		# 小测 / 融侨楼废墟（牵要求距离 1 以内）
		if targets.is_empty():
			return _fail("请选择目标")
		var target: PlayerState = players.get(targets[0])
		if target == null or not target.is_alive or target.player_id == player.player_id:
			return _fail("无效的目标")
		if target.hand_cards.is_empty() and target.equipment_cards().is_empty():
			return _fail("%s 没有可以被拆/牵的牌" % target.name)
		if tag == "steal":
			if target.hero_name == "陆逊":
				return _fail("%s 的【谦逊】使其不能成为【融侨楼废墟】的目标" % target.name)
			var dist := player.distance_to(target.player_id, seat_order, players)
			if dist > 1:
				return _fail("目标距离太远（距离 %d）" % dist)
		if convert_skill != "":
			_log("%s 发动【%s】，以【%s】当【%s】对 %s 使用" % [
				player.name, convert_skill, str(card.get("name", "")),
				"小测" if tag == "discard" else "融侨楼废墟", target.name])
		else:
			_log("%s 对 %s 使用【%s】" % [player.name, target.name, str(card.get("name", ""))])
		_open_nullify(player, card, {
			"stage": "pick", "mode": tag,
			"user": player.player_id, "target": target.player_id,
		})
		return _ok("等待【无懈可击】响应")

	if tag == "harvest":
		# 家委会（五谷丰登）：亮出等同存活人数的牌，从使用者起按座位各选一张
		_log("%s 使用【家委会】" % player.name)
		_open_nullify(player, card, {"stage": "harvest", "user": player.player_id})
		return _ok("等待【无懈可击】响应")

	if tag == "indulgence":
		# 音乐（乐不思蜀）：无距离限制，进目标判定区，判定不为梅花则跳过其出牌阶段
		if targets.is_empty():
			return _fail("请选择目标")
		var target: PlayerState = players.get(targets[0])
		if target == null or not target.is_alive or target.player_id == player.player_id:
			return _fail("无效的目标")
		if _judge_area_has(target, "indulgence"):
			return _fail("%s 的判定区已有【音乐】" % target.name)
		_log("%s 对 %s 使用【音乐】" % [player.name, target.name])
		_open_nullify(player, card, {"stage": "judge", "target": target.player_id})
		return _ok("等待【无懈可击】响应")

	if tag == "lightning":
		# 直升机（闪电）：放进自己的判定区，判定为黑桃 2~9 受 3 点雷电伤害
		if _judge_area_has(player, "lightning"):
			return _fail("你的判定区已有【直升机】")
		_log("%s 使用【直升机】，放入自己的判定区" % player.name)
		_open_nullify(player, card, {"stage": "judge", "target": player.player_id})
		return _ok("等待【无懈可击】响应")

	if tag == "peach_garden":
		# 桃园结义：所有存活者各回 1 点体力（无响应窗口，简化处理）
		for pid in seat_order:
			var p: PlayerState = players[pid]
			if p.is_alive and p.hp < p.max_hp:
				p.hp += 1
		_log("%s 使用【桃园结义】，所有角色回复 1 点体力" % player.name)
		return _ok("所有角色回复 1 点体力")

	if tag == "borrow_sword":
		# 借刀杀人：targets[0]=武器持有者，targets[1]=被攻击者
		if targets.size() < 2:
			return _fail("请选择武器持有者与攻击目标")
		var holder: PlayerState = players.get(targets[0])
		var victim: PlayerState = players.get(targets[1])
		if holder == null or not holder.is_alive or holder.player_id == player.player_id:
			return _fail("武器持有者无效")
		if holder.equipment.get("weapon", {}).is_empty():
			return _fail("目标没有装备武器")
		if victim == null or not victim.is_alive or victim.player_id == holder.player_id:
			return _fail("被攻击者无效")
		# 2V2：借刀的两个目标都是「指定目标」，队友一律排除（引擎兜 UI/机器人之选）
		var legal := foes_of(player.player_id)
		if not legal.has(targets[0]) or not legal.has(targets[1]):
			return _fail("队友不能成为【借刀杀人】的目标")
		var dist := holder.distance_to(victim.player_id, seat_order, players)
		if dist > holder.attack_range():
			return _fail("武器持有者攻击范围不足（距离 %d，范围 %d）" % [dist, holder.attack_range()])
		_log("%s 对 %s 使用【借刀杀人】，要求 %s 攻击 %s" % [
			player.name, str(card.get("name", "")), holder.name, victim.name])
		_open_nullify(player, card, {
			"stage": "borrow", "borrower": player.player_id,
			"weapon_holder": holder.player_id, "victim": victim.player_id,
		})
		return _ok("等待【无懈可击】响应")

	return _fail("无法使用该牌")


# ---------------------------------------------------------------------------
# 装备牌
# ---------------------------------------------------------------------------

func _play_equipment(player: PlayerState, card: Dictionary) -> Dictionary:
	## 将装备放入对应栏位，替换旧装备（旧装备进弃牌堆）。
	var tag := card_tag(card)
	if player.hand_cards.find(card) == -1:
		return _fail("手牌中没有该装备")
	player.hand_cards.erase(card)
	var old: Dictionary = player.equipment.get(tag, {})
	if not old.is_empty():
		_to_discard(old)
		_after_armor_lost(player, old)
	player.equipment[tag] = card
	match tag:
		"weapon":
			_log("%s 装备【%s】（攻击范围 %d）" % [player.name, str(card.get("name", "")), int(card.get("attack_range", 1))])
		"armor":
			_log("%s 装备【%s】" % [player.name, str(card.get("name", ""))])
		"horse_plus":
			_log("%s 装备【%s】（他人计算与其距离 +1）" % [player.name, str(card.get("name", ""))])
		"horse_minus":
			_log("%s 装备【%s】（其计算与他人距离 -1）" % [player.name, str(card.get("name", ""))])
	return _ok("装备了【%s】" % str(card.get("name", "")))


func _unequip(player: PlayerState, slot: String) -> Dictionary:
	## 卸下栏位装备并置入弃牌堆，返回被卸下的牌。
	var old: Dictionary = player.equipment.get(slot, {})
	if old.is_empty():
		return {}
	player.equipment[slot] = {}
	_to_discard(old)
	_after_armor_lost(player, old)
	return old


# ---------------------------------------------------------------------------
# 无懈可击询问链
# ---------------------------------------------------------------------------

func _open_nullify(user: PlayerState, card: Dictionary, stage: Dictionary) -> void:
	## 启动锦囊结算前的【无懈可击】询问：轮询手里有无懈的存活者，
	## 任意时刻可出无懈翻转生效状态（奇数次生效/偶数次抵消）。
	var pa := stage.duplicate(true)
	pa["type"] = "await_nullify"
	pa["user"] = user.player_id
	pa["trick_name"] = str(card.get("name", ""))
	pa["trick_tag"] = card_tag(card)
	pa["effective"] = true
	pa["card"] = card
	pa["ask_queue"] = _nullify_ask_order(user.player_id)
	pending_action = pa
	if pa["ask_queue"].is_empty():
		_close_nullify()


func _alive_ids_without(exclude_pid: String) -> Array[String]:
	var ids: Array[String] = []
	for pid in seat_order:
		if pid != exclude_pid and players[pid].is_alive:
			ids.append(pid)
	return ids


func _holds_nullification(pid: String) -> bool:
	var p: PlayerState = players.get(pid)
	if p == null:
		return false
	for card in p.hand_cards:
		if card_tag(card) == "nullification":
			return true
	return false


## 无懈询问链只问「活着且手里真有无懈」的人：把打不出牌的人也排进队列，
## 等于让整桌等他一个人点一下「不出」，一条锦囊能拖到一分钟。
func _nullify_ask_order(exclude_pid: String) -> Array[String]:
	var ids: Array[String] = []
	for pid in _alive_ids_without(exclude_pid):
		if _holds_nullification(pid):
			ids.append(pid)
	return ids


func _close_nullify() -> void:
	## 询问链结束：被抵消则回得出牌；否则按 stage 启动真正的结算。
	var pa := pending_action
	pending_action = {}
	if not bool(pa.get("effective", true)):
		_log("【%s】被【无懈可击】抵消" % str(pa.get("trick_name", "")))
		# 延时锦囊从手牌直接进判定区，被抵消时要自己收进弃牌堆
		if str(pa.get("stage", "")) == "judge":
			_to_discard(pa.get("card", {}))
		_back_to_play()
		return
	match str(pa.get("stage", "")):
		"duel":
			var initiator := str(pa.get("initiator", ""))
			var target := str(pa.get("target", ""))
			var a: PlayerState = players.get(initiator)
			var b: PlayerState = players.get(target)
			if a == null or b == null or not a.is_alive or not b.is_alive:
				_back_to_play()
				return
			# 被垫脚者先出肘
			_open_duel({"type": "await_duel", "initiator": initiator,
					"current": target, "other": initiator},
					"轮到 %s 响应【垫脚】" % b.name)
		"aoe":
			var new_pa := {
				"type": "await_aoe",
				"source": str(pa.get("source", "")),
				"trick_name": str(pa.get("trick_name", "")),
				"trick_tag": str(pa.get("trick_tag", "")),
				"queue": _alive_ids_without(str(pa.get("source", ""))),
			}
			pending_action = new_pa
			_aoe_advance(new_pa)
		"pick":
			_open_pick_card(str(pa.get("user", "")), str(pa.get("target", "")), str(pa.get("mode", "discard")))
		"borrow":
			var holder: PlayerState = players.get(str(pa.get("weapon_holder", "")))
			if holder == null or not holder.is_alive or holder.equipment.get("weapon", {}).is_empty():
				_back_to_play()
				return
			_open_borrow({
				"type": "await_borrow_sword",
				"player": holder.player_id,
				"victim": str(pa.get("victim", "")),
				"borrower": str(pa.get("borrower", "")),
				"weapon": holder.equipment["weapon"],
			}, "轮到 %s 响应【借刀杀人】" % holder.name)
		"judge":
			var target: PlayerState = players.get(str(pa.get("target", "")))
			var trick: Dictionary = pa.get("card", {})
			if target == null or not target.is_alive or trick.is_empty():
				_to_discard(trick)
				_back_to_play()
				return
			target.judge_area.append(trick)
			_log("%s 的判定区多了【%s】" % [target.name, str(trick.get("name", ""))])
			_back_to_play()
		"harvest":
			_open_harvest(str(pa.get("user", "")))
		_:
			_back_to_play()


func _prune_nullify_queue(pa: Dictionary) -> void:
	## 恢复无懈询问链时剔除已死亡/濒死的询问对象；队列空则直接结算。
	var queue: Array = pa.get("ask_queue", [])
	while not queue.is_empty():
		var p: PlayerState = players.get(str(queue[0]))
		if p != null and p.is_alive and not p.is_dying:
			break
		queue.pop_front()
	if queue.is_empty():
		_close_nullify()


func _open_pick_card(user_id: String, target_id: String, mode: String) -> void:
	## 拆/牵的选牌窗口：手牌只给数量占位，装备明牌。
	var user: PlayerState = players.get(user_id)
	var target: PlayerState = players.get(target_id)
	if user == null or target == null or not user.is_alive or not target.is_alive:
		_back_to_play()
		return
	var options: Array[Dictionary] = []
	for _card in target.hand_cards:
		options.append({"card_id": int(_card.get("card_id", -1)), "name": "手牌", "hidden": true})
	for card in target.equipment_cards():
		options.append({"card_id": int(card.get("card_id", -1)), "name": str(card.get("name", "")), "hidden": false})
	if options.is_empty():
		_back_to_play()
		return
	pending_action = {
		"type": "await_pick_card", "player": user_id, "target": target_id,
		"mode": mode, "options": options,
	}
	_log("轮到 %s 选择要%s的牌" % [user.name, "弃置" if mode == "discard" else "获得"])


func _judge_area_has(player: PlayerState, tag: String) -> bool:
	## 判定区里同名延时锦囊只能有一张。
	for card in player.judge_area:
		if card_tag(card) == tag:
			return true
	return false


func _open_harvest(user_id: String) -> void:
	## 家委会（五谷丰登）：亮出等同存活人数的牌，从使用者起按座位各选一张。
	var user: PlayerState = players.get(user_id)
	if user == null or not user.is_alive or phase != GamePhase.PLAYING:
		_back_to_play()
		return
	var pool: Array[Dictionary] = []
	for _i in _alive_ids().size():
		var card := _take_deck_card()
		if card.is_empty():
			break
		pool.append(card)
	if pool.is_empty():
		_log("牌堆已空，【家委会】无牌可发")
		_back_to_play()
		return
	var queue: Array[String] = []
	var n := seat_order.size()
	var idx := maxi(0, seat_order.find(user_id))
	for step in n:
		var pid := str(seat_order[(idx + step) % n])
		if (players[pid] as PlayerState).is_alive:
			queue.append(pid)
	pending_action = {"type": "await_harvest", "user": user_id, "pool": pool, "queue": queue}
	_log("【家委会】亮出 %d 张牌，从 %s 开始每人选一张" % [pool.size(), user.name])
	_open_harvest_pick()


func _grant_harvest(pid: String, card: Dictionary) -> void:
	var player: PlayerState = players.get(pid)
	if player == null or card.is_empty():
		return
	player.hand_cards.append(card)
	_log("%s 获得【%s】" % [player.name, str(card.get("name", ""))])


func _open_harvest_pick() -> void:
	## 把选牌窗口指向队列里下一个能选的人；没人可选就收尾。
	var pa := pending_action
	if _pending_type() != "await_harvest":
		return
	var queue: Array = pa.get("queue", [])
	while not queue.is_empty():
		var p: PlayerState = players.get(str(queue[0]))
		if p != null and p.is_alive and not p.is_dying:
			break
		queue.pop_front()
	var pool: Array = pa.get("pool", [])
	if queue.is_empty() or pool.is_empty():
		_finish_harvest()
		return
	if pool.size() == 1:
		## 只剩一张牌、又只剩一位还没拿：没什么可选的，直接把这张给他并收尾，
		## 别再让桌面弹一次只有一张牌、只能点「确定」的问句。
		var last := str(queue[0])
		queue.pop_front()
		_grant_harvest(last, pool.pop_back())
		_finish_harvest()
		return
	pa["picker"] = str(queue[0])
	_log("轮到 %s 选牌" % (players[str(queue[0])] as PlayerState).name)


func respond_harvest(pid: String, card_id: int) -> Dictionary:
	## await_harvest 响应：从亮出的牌里取一张进手牌。
	if _pending_type() != "await_harvest":
		return _fail("当前不需要选牌")
	var pa := pending_action
	if pid != str(pa.get("picker", "")):
		return _fail("还没轮到你选牌")
	var player: PlayerState = players.get(pid)
	if player == null or not player.is_alive:
		_finish_harvest()
		return _fail("玩家不存在")
	var pool: Array = pa.get("pool", [])
	var chosen: Dictionary = {}
	for card in pool:
		if int(card.get("card_id", -1)) == card_id:
			chosen = card
			break
	if chosen.is_empty():
		return _fail("亮出的牌里没有这一张")
	pool.erase(chosen)
	_grant_harvest(pid, chosen)
	(pa.get("queue", []) as Array).pop_front()
	_open_harvest_pick()
	return _ok("已选择【%s】" % str(chosen.get("name", "")))


func _finish_harvest() -> void:
	## 家委会收尾：没人领走的牌进弃牌堆。
	var pa := pending_action
	pending_action = {}
	if pa.is_empty():
		return
	for card in (pa.get("pool", []) as Array):
		_to_discard(card)
	_back_to_play()


# ---------------------------------------------------------------------------
# 异步响应：闪 / 无懈 / 群体锦囊 / 垫脚
# ---------------------------------------------------------------------------

func respond_dodge(pid: String, card_id: int = -1) -> Dictionary:
	## await_dodge 响应：打出【闪】（含赵云龙胆）抵消肘，或跳过受到伤害。
	if _pending_type() != "await_dodge":
		return _fail("当前不需要响应【闪】")
	var pa := pending_action
	if pid != str(pa.get("target", "")):
		return _fail("不是你的响应")
	var player: PlayerState = players.get(pid)
	var attacker: PlayerState = players.get(str(pa.get("attacker", "")))
	if player == null or attacker == null or not player.is_alive:
		pending_action = {}
		_back_to_play()
		return _fail("响应异常")

	if card_id >= 0:
		var card := _find_hand_card(player, card_id)
		if card.is_empty():
			return _fail("你没有这张牌")
		if not _can_use_as_dodge(player, card):
			return _fail("这张牌不能作为【闪】打出")
		_discard_hand_card(player, card)
		_log("%s 打出【闪】，抵消了【肘】" % player.name)
		return _attack_dodged(attacker, player, pa)

	## 没出【闪】：先翻【八卦阵】的判定，再看防具，和服务器那版同一个先后。
	## ignore_armor 是【青釭剑】，判定连同防具一起免；
	## armor_checked 是蛇矛那条「两张牌的颜色已经判过」的记号，只免防具这一格。
	var ignore_armor := bool(pa.get("ignore_armor", false))
	if not ignore_armor and _bagua_repels(player):
		return _attack_dodged(attacker, player, pa)
	_log("%s 未打出【闪】" % player.name)
	return _resolve_attack_hit(attacker, player, pa)


## ---------------------------------------------------------------------------
## 【肘】结算链：被闪掉 / 命中 / 多名目标逐位推进 / 武器追加效果
## ---------------------------------------------------------------------------

func _on_dodge_weapon_option(attacker: PlayerState) -> String:
	## 这一刀被闪掉之后能追加的那一手：付得起才问，
	## 青龙偃月刀要手里还有一张【肘】，贯石斧要两张牌做代价。
	if attacker.has_weapon(CHASE_SWORD) and not _find_attack_card(attacker).is_empty():
		return CHASE_SWORD
	if attacker.has_weapon(ROCK_AXE) and attacker.hand_cards.size() >= 2:
		return ROCK_AXE
	return ""


func _attack_dodged(attacker: PlayerState, target: PlayerState, pa: Dictionary) -> Dictionary:
	## 被闪掉/被【八卦阵】挡下：问出肘的人追不追这一手，不问就收链。
	var weapon := _on_dodge_weapon_option(attacker)
	if weapon != "":
		pending_action = _weapon_choice_pa(attacker, weapon, "on_dodge", target.player_id, pa)
		return _ok("%s 可以发动【%s】" % [attacker.name, weapon])
	return _advance_attack(pa, "%s 闪避了【肘】" % target.name)


func _qilin_ready(attacker: PlayerState, target: PlayerState) -> bool:
	## 麒麟弓只拆马：目标还活着、装备区里确实有一匹马才值得问。
	## 刚被这一刀打进濒死的先不管——救回来也来不及再拆，求大台北优先。
	return attacker.has_weapon(QILIN_BOW) and target.is_alive and not target.is_dying \
			and (target.has_horse_plus() or target.has_horse_minus())


func _resolve_attack_hit(attacker: PlayerState, target: PlayerState, pa: Dictionary) -> Dictionary:
	## 命中路径：防具 -> 【寒冰剑】问一手 -> 造成伤害 -> 【麒麟弓】问一手 -> 下一位目标。
	var card: Dictionary = pa.get("card", {})
	var is_fire := bool(pa.get("is_fire", false))
	var ignore_armor := bool(pa.get("ignore_armor", false))
	if not bool(pa.get("armor_checked", false)):
		var block := _armor_blocks_attack(target, card, ignore_armor, is_fire)
		if block != "":
			_log("%s 的%s" % [target.name, block])
			return _advance_attack(pa, "%s 的%s" % [target.name, block])
	if attacker.has_weapon(ICE_SWORD) and _discardable_count(target) >= 2:
		pending_action = _weapon_choice_pa(attacker, ICE_SWORD, "pre_damage", target.player_id, pa)
		return _ok("%s 可以发动【%s】" % [attacker.name, ICE_SWORD])
	## 打成濒死会把整条链挂起来，快照得带着「获救后接着结算」这条尾巴。
	_deal_damage(attacker, target, 1, card, is_fire, ignore_armor,
			_attack_chain_resume(pa, "%s 未闪避，受到伤害" % target.name))
	if _pending_type() == "await_peach":
		return _ok("%s 进入濒死" % target.name)
	if _qilin_ready(attacker, target):
		pending_action = _weapon_choice_pa(attacker, QILIN_BOW, "post_damage", target.player_id, pa)
		return _ok("%s 可以发动【%s】" % [attacker.name, QILIN_BOW])
	return _advance_attack(pa, "%s 未闪避，受到伤害" % target.name)


func _advance_attack(pa: Dictionary, msg: String) -> Dictionary:
	## 一位目标结算完：后面还点着名就接着问闪（【方天画戟】三连），没有就收链。
	var remaining: Array = pa.get("remaining_targets", [])
	while not remaining.is_empty():
		var tid := str(remaining[0])
		remaining.pop_front()
		var t: PlayerState = players.get(tid)
		if t == null or not t.is_alive:
			continue
		return _open_dodge({
			"type": "await_dodge",
			"target": tid,
			"attacker": str(pa.get("attacker", "")),
			"card": pa.get("card", {}),
			"remaining_targets": remaining.duplicate(),
			"is_fire": bool(pa.get("is_fire", false)),
			"ignore_armor": bool(pa.get("ignore_armor", false)),
			"armor_checked": bool(pa.get("armor_checked", false)),
		}, "等待 %s 响应【闪】" % t.name)
	_chain_finished()
	return _ok(msg)


func _weapon_choice_pa(attacker: PlayerState, weapon: String, stage: String,
		target_id: String, pa: Dictionary) -> Dictionary:
	## 组装 await_weapon_choice：把这一刀的现场原样带过去。
	## 追加的那一手无论发动与否，剩下的结算还得按原来的花色、火、防具记号走。
	return {
		"type": "await_weapon_choice",
		"player": attacker.player_id,
		"weapon": weapon,
		"stage": stage,
		"target": target_id,
		"card": pa.get("card", {}),
		"remaining_targets": (pa.get("remaining_targets", []) as Array).duplicate(),
		"is_fire": bool(pa.get("is_fire", false)),
		"ignore_armor": bool(pa.get("ignore_armor", false)),
		"armor_checked": bool(pa.get("armor_checked", false)),
	}


func _attack_chain_resume(pa: Dictionary, msg: String, weapon: bool = false) -> Dictionary:
	## 濒死求桃打断这一刀时留下的尾巴：获救/阵亡后按它接着往下走。
	## weapon 为真时从武器追加的现场继续（贯石斧那一路）。
	return {"type": "attack_chain", "weapon": weapon, "pa": pa.duplicate(true), "msg": msg}


func _weapon_continue(pa: Dictionary, msg: String) -> Dictionary:
	## 武器追加效果办完，回到这一刀原本的流程：还有下一个目标就继续。
	return _advance_attack({
		"attacker": str(pa.get("player", "")),
		"card": pa.get("card", {}),
		"remaining_targets": (pa.get("remaining_targets", []) as Array).duplicate(),
		"is_fire": bool(pa.get("is_fire", false)),
		"ignore_armor": bool(pa.get("ignore_armor", false)),
		"armor_checked": bool(pa.get("armor_checked", false)),
	}, msg)


func respond_weapon_choice(pid: String, accept: bool) -> Dictionary:
	## await_weapon_choice 响应：出肘的人决定这一手追加付不付。
	## 四把武器的代价和收益各不相同，分支与服务器那版（game.py）逐条对齐。
	if _pending_type() != "await_weapon_choice":
		return _fail("当前不需要发动武器")
	var pa := pending_action
	if pid != str(pa.get("player", "")):
		return _fail("不是你的响应")
	var attacker: PlayerState = players.get(pid)
	if attacker == null:
		return _fail("玩家不存在")
	var weapon := str(pa.get("weapon", ""))
	var target: PlayerState = players.get(str(pa.get("target", "")))
	## 问话还挂在桌上，武器却已经被拆走、目标也已经不在：当作放弃，别让它空转。
	if not attacker.has_weapon(weapon):
		_log("%s 的【%s】已不在装备区" % [attacker.name, weapon])
		accept = false
	if accept and (target == null or not target.is_alive):
		_log("【%s】的目标已失效" % weapon)
		accept = false
	if accept and weapon == CHASE_SWORD and _find_attack_card(attacker).is_empty():
		accept = false
	if accept and weapon == ROCK_AXE and attacker.hand_cards.size() < 2:
		accept = false
	if accept:
		return _apply_weapon_choice(attacker, target, weapon, pa)

	_log("%s 未发动【%s】" % [attacker.name, weapon])
	pending_action = {}
	match str(pa.get("stage", "")):
		"pre_damage":
			return _decline_pre_damage(attacker, target, pa)
		"on_dodge":
			return _advance_attack(pa, "%s 闪避了【肘】" % target.name)
	return _weapon_continue(pa, "已放弃")


func respond_axe_discard(pid: String, card_ids: Array) -> Dictionary:
	## await_axe_discard 响应：【贯石斧】弃哪两张自己挑，挑完这一刀照样命中。
	## card_ids 传空 = 随便弃两张，超时托管和人机走这条。
	if _pending_type() != "await_axe_discard":
		return _fail("当前不需要选择弃置的牌")
	var pa := pending_action
	if pid != str(pa.get("player", "")):
		return _fail("不是你的响应")
	var chain: Dictionary = pa.get("chain", {})
	var need := int(pa.get("need", 2))
	var attacker: PlayerState = players.get(pid)
	var target: PlayerState = players.get(str(chain.get("target", "")))
	if attacker == null:
		return _fail("玩家不存在")
	var picked := _axe_chosen(attacker, card_ids, need)
	if picked.is_empty():
		return _fail("请从手牌里选 %d 张" % need)
	pending_action = {}
	## 问话还挂在桌上，代价却付不出了（武器被拆走、目标已经不在）：追加作废，
	## 这一刀按「闪掉了」原来的样子收尾，别让链路断在这里。
	if target == null or not target.is_alive \
			or not attacker.has_weapon(str(chain.get("weapon", ""))):
		_log("【%s】已发动不了" % str(chain.get("weapon", "")))
		var gone := "这一刀作废" if target == null else "%s 闪避了【肘】" % target.name
		return _advance_attack(chain, gone)
	for card in picked:
		_discard_hand_card(attacker, card)
	_log("%s 发动【%s】，弃置两张牌，【肘】依然命中 %s" % [
			attacker.name, str(chain.get("weapon", "")), target.name])
	_deal_damage(attacker, target, 1, chain.get("card", {}),
			bool(chain.get("is_fire", false)), bool(chain.get("ignore_armor", false)),
			_attack_chain_resume(chain, "【贯石斧】命中", true))
	if _pending_type() == "await_peach":
		return _ok("%s 进入濒死" % target.name)
	return _weapon_continue(chain, "【贯石斧】命中")


func _axe_chosen(player: PlayerState, card_ids: Array, need: int) -> Array[Dictionary]:
	## 按 card_id 从手牌里凑够 need 张；凑不够交回空表，让调用方把问句留着。
	## 结尾不能写成 `return picked if ... else []`：三元把类型退回普通 Array，
	## 赋给 Array[Dictionary] 的返回值时当场报错，整个响应断在半路（问句永远挂着）。
	var picked: Array[Dictionary] = []
	if card_ids.is_empty():
		for card in player.hand_cards.slice(0, need):
			picked.append(card)
	else:
		for cid in card_ids:
			if picked.size() >= need:
				break
			var card := _find_hand_card(player, int(cid))
			if not card.is_empty() and not picked.has(card):
				picked.append(card)
	if picked.size() != need:
		picked.clear()
	return picked


func _apply_weapon_choice(attacker: PlayerState, target: PlayerState,
		weapon: String, pa: Dictionary) -> Dictionary:
	var is_fire := bool(pa.get("is_fire", false))
	var ignore_armor := bool(pa.get("ignore_armor", false))
	if weapon == CHASE_SWORD:
		## 追的是新的一刀：手里下一张能当肘的牌照常进弃牌堆，目标重新被问一次闪。
		var again := _find_attack_card(attacker)
		_discard_hand_card(attacker, again)
		attacker.attack_used += 1
		_log("%s 发动【%s】，再次对 %s 使用【肘】" % [attacker.name, weapon, target.name])
		return _open_dodge({
			"type": "await_dodge",
			"target": target.player_id,
			"attacker": attacker.player_id,
			"card": again,
			"remaining_targets": [],
			"is_fire": is_fire,
			"ignore_armor": ignore_armor,
		}, "等待 %s 响应【闪】" % target.name)
	if weapon == ROCK_AXE:
		## 弃哪两张由发动的人自己挑：先挂一道选牌问句，选完才落这一刀。
		## target/weapon 也写进 payload：桌面那句问话要报名字，不能只显示「选择弃置的牌」。
		pending_action = {
			"type": "await_axe_discard", "player": attacker.player_id,
			"target": target.player_id, "weapon": weapon,
			"need": 2, "chain": pa.duplicate(true),
		}
		return _ok("请选择要弃置的两张牌")
	if weapon == ICE_SWORD:
		## 这一刀换成拆两张牌：伤害没了，奸雄/反馈/刚烈这些「受伤后」的技能也一并落空。
		_log("%s 发动【%s】，防止伤害并弃置 %s 两张牌" % [attacker.name, weapon, target.name])
		_discard_target_cards(target, 2)
		return _weapon_continue(pa, "【寒冰剑】生效")
	var horse := _take_horse(target)
	_log("%s 发动【%s】，弃置了 %s 的【%s】" % [
			attacker.name, weapon, target.name, str(horse.get("name", ""))])
	return _weapon_continue(pa, "【麒麟弓】生效")


func _decline_pre_damage(attacker: PlayerState, target: PlayerState, pa: Dictionary) -> Dictionary:
	## 放弃【寒冰剑】：这一刀原样落下，落完之后仍然可以问【麒麟弓】。
	var msg := "%s 受到伤害" % target.name
	_deal_damage(attacker, target, 1, pa.get("card", {}), bool(pa.get("is_fire", false)),
			bool(pa.get("ignore_armor", false)), _attack_chain_resume(pa, msg))
	if _pending_type() == "await_peach":
		return _ok("%s 进入濒死" % target.name)
	if _qilin_ready(attacker, target):
		pending_action = _weapon_choice_pa(attacker, QILIN_BOW, "post_damage", target.player_id, pa)
		return _ok("%s 可以发动【%s】" % [attacker.name, QILIN_BOW])
	return _advance_attack(pa, msg)


func _take_horse(target: PlayerState) -> Dictionary:
	## 【麒麟弓】的战利品：+1 马先拆（它才是把人推远的那匹）。
	return _unequip(target, "horse_plus" if target.has_horse_plus() else "horse_minus")


func respond_fanjian(pid: String, suit: String) -> Dictionary:
	## await_fanjian 响应：被【反间】的人猜一个花色，牌归他；猜错挨 1 点。
	if _pending_type() != "await_fanjian":
		return _fail("当前不需要响应")
	var pa := pending_action
	if pid != str(pa.get("target", "")):
		return _fail("不是你的响应")
	var source: PlayerState = players.get(str(pa.get("source", "")))
	var target: PlayerState = players.get(pid)
	if source == null or target == null or not target.is_alive:
		pending_action = {}
		_back_to_play()
		return _fail("响应异常")
	var card: Dictionary = pa.get("card", {})
	## 问话还挂在桌上的这段时间里，那张牌可能已被顺走或拆掉：
	## 牌都不在了就没得猜，这一手原样收回（服务器那版同样判空）。
	pending_action = {}
	if card.is_empty() or _find_hand_card(source, int(card.get("card_id", -1))).is_empty():
		_back_to_play()
		return _ok("那张牌已不在 %s 手里" % source.name)
	source.hand_cards.erase(card)
	target.hand_cards.append(card)
	_log("%s 猜测花色为【%s】，拿到的牌是【%s %s %s】" % [
			target.name, suit, CardData.suit_name(int(card.get("suit", 0))),
			CardData.rank_label(int(card.get("number", 1))), str(card.get("name", ""))])
	if suit != CardData.suit_name(int(card.get("suit", 0))):
		_log("花色猜错，%s 受到 1 点伤害" % target.name)
		_deal_damage(source, target, 1, {})
	else:
		_log("花色猜对，%s 不受伤害" % target.name)
	## 猜错把人打进濒死时，求桃那一问已经挂在桌上，别拿 await_play 把它盖掉。
	if _blocking_pending():
		return _ok("%s 进入濒死" % target.name)
	_back_to_play()
	return _ok("%s 拿到了那张牌" % target.name)


func respond_nullify(pid: String, play: bool, card_id: int = -1) -> Dictionary:
	## await_nullify 链响应：轮到队列首位玩家决定是否打出【无懈可击】。
	if _pending_type() != "await_nullify":
		return _fail("当前不需要响应【无懈可击】")
	var pa := pending_action
	var queue: Array = pa.get("ask_queue", [])
	if queue.is_empty() or pid != str(queue[0]):
		return _fail("还没轮到你响应")

	if play:
		var player: PlayerState = players.get(pid)
		if player == null or not player.is_alive:
			return _fail("玩家不存在")
		var card := _find_hand_card(player, card_id)
		if card.is_empty() or card_tag(card) != "nullification":
			return _fail("你没有【无懈可击】")
		_discard_hand_card(player, card)
		pa["effective"] = not bool(pa.get("effective", true))
		_log("%s 打出【无懈可击】" % player.name)
		# 出牌者之外，手里还有无懈的人重新轮询一遍
		pa["ask_queue"] = _nullify_ask_order(pid)
		if pa["ask_queue"].is_empty():
			_close_nullify()
		return _ok("无懈状态已翻转")

	queue.pop_front()
	if queue.is_empty():
		_close_nullify()
	return _ok("放弃无懈")


func _aoe_advance(pa: Dictionary) -> void:
	## 群体锦囊逐人推进：跳过已死者与藤甲免疫者，直至无人可响应。
	if phase != GamePhase.PLAYING:
		pending_action = {}
		return
	var queue: Array = pa.get("queue", [])
	while not queue.is_empty():
		var pid := str(queue[0])
		var p: PlayerState = players.get(pid)
		if p == null or not p.is_alive or p.is_dying:
			queue.pop_front()
			continue
		if p.has_armor("藤甲") and str(pa.get("trick_tag", "")) in ["barbarian", "archery"]:
			queue.pop_front()
			_log("%s 的【藤甲】生效，免疫【%s】" % [p.name, str(pa.get("trick_name", ""))])
			continue
		if not _has_aoe_answer(p, str(pa.get("trick_tag", ""))):
			## 手里一张能顶的都没有，这一问只剩「挨一下」一个答案，当场替他答完。
			## respond_aoe 结尾自己会把队列推到下一位，这里不能再往下走。
			_settle_cause_card()
			respond_aoe(pid, -1)
			return
		_log("轮到 %s 响应【%s】" % [p.name, str(pa.get("trick_name", ""))])
		return
	_chain_finished()


func respond_aoe(pid: String, card_id: int = -1) -> Dictionary:
	## await_aoe 响应：跑操需出【肘】（关羽红色/赵云闪可替代），
	## 月考需出【闪】（赵云肘可替代），否则受 1 点伤害。
	if _pending_type() != "await_aoe":
		return _fail("当前不需要响应")
	var pa := pending_action
	var queue: Array = pa.get("queue", [])
	if queue.is_empty() or pid != str(queue[0]):
		return _fail("还没轮到你响应")
	var player: PlayerState = players.get(pid)
	var source: PlayerState = players.get(str(pa.get("source", "")))
	var trick_tag := str(pa.get("trick_tag", "barbarian"))

	queue.pop_front()
	if card_id >= 0:
		var card := _find_hand_card(player, card_id)
		var acceptable := false
		if not card.is_empty():
			if trick_tag == "barbarian":
				acceptable = _can_use_as_attack(player, card)
			elif trick_tag == "archery":
				acceptable = _can_use_as_dodge(player, card)
		if not acceptable:
			queue.push_front(pid)
			return _fail("这张牌不能响应该锦囊")
		_discard_hand_card(player, card)
		## 这一问要的是「肘」或「闪」，日志写牌的本名反而看不出他应答的是哪一类：
		## 关羽拿红色牌顶、赵云拿肘顶闪，都按「以 X 当 Y 打出」念。
		var as_name := "肘" if trick_tag == "barbarian" else "闪"
		var real_name := str(card.get("name", ""))
		if real_name == as_name:
			_log("%s 打出【%s】响应【%s】" % [player.name, as_name, str(pa.get("trick_name", ""))])
		else:
			_log("%s 以【%s】当【%s】响应【%s】" % [
				player.name, real_name, as_name, str(pa.get("trick_name", ""))])
	else:
		_log("%s 未响应【%s】" % [player.name, str(pa.get("trick_name", ""))])
		if source != null and source.is_alive and player.is_alive:
			_deal_damage(source, player, 1, {})
	# 伤害可能插入 await_peach；若如此，求大台北流程结束后再继续队列
	if _pending_type() == "await_peach":
		return _ok("进入濒死求大台北")
	if _pending_type() == "await_aoe":
		_aoe_advance(pa)
	else:
		_chain_finished()
	return _ok("响应完成")


func respond_duel(pid: String, card_id: int = -1) -> Dictionary:
	## await_duel 响应：轮值方打出【肘】则互换先手，否则受对方 1 点伤害。
	if _pending_type() != "await_duel":
		return _fail("当前不需要响应【垫脚】")
	var pa := pending_action
	if pid != str(pa.get("current", "")):
		return _fail("还没轮到你响应")
	var player: PlayerState = players.get(pid)
	var other: PlayerState = players.get(str(pa.get("other", "")))
	if player == null or not player.is_alive:
		pending_action = {}
		_back_to_play()
		return _fail("响应异常")

	if card_id >= 0:
		var card := _find_hand_card(player, card_id)
		if card.is_empty() or not _can_use_as_attack(player, card):
			return _fail("这张牌不能作为【肘】打出")
		_discard_hand_card(player, card)
		_log("%s 在【垫脚】中打出【肘】" % player.name)
		if other == null or not other.is_alive:
			pending_action = {}
			_chain_finished()
			return _ok("垫脚结束")
		pa["current"] = str(pa.get("other", ""))
		pa["other"] = pid
		return _open_duel(pa, "轮到 %s 响应【垫脚】" % other.name)

	# 不出肘：垫脚失败，受到伤害
	_log("%s 在【垫脚】中失败" % player.name)
	if other != null and other.is_alive:
		_deal_damage(other, player, 1, pa.get("card", {}))
	# 伤害若引发濒死，_handle_dying 已把 await_peach 挂上（垫脚链存于 resume），不能覆盖
	if _pending_type() == "await_peach":
		return _ok("进入濒死求大台北")
	pending_action = {}
	_chain_finished()
	return _ok("垫脚结束")


func respond_pick_card(pid: String, card_id: int = -1) -> Dictionary:
	## await_pick_card 响应：拆/牵选定的一张牌。card_id=-1 时随机选择。
	if _pending_type() != "await_pick_card":
		return _fail("当前不需要选择牌")
	var pa := pending_action
	if pid != str(pa.get("player", "")):
		return _fail("不是你的选择")
	var user: PlayerState = players.get(pid)
	var target: PlayerState = players.get(str(pa.get("target", "")))
	if user == null or target == null or not user.is_alive or not target.is_alive:
		pending_action = {}
		_back_to_play()
		return _fail("选择已失效")

	var pool: Array[Dictionary] = []
	pool.append_array(target.hand_cards.duplicate())
	pool.append_array(target.equipment_cards())
	if pool.is_empty():
		pending_action = {}
		_back_to_play()
		return _ok("目标已无牌")

	var chosen: Dictionary = {}
	if card_id < 0:
		chosen = pool[_rng.randi_range(0, pool.size() - 1)]
	else:
		for card in pool:
			if int(card.get("card_id", -1)) == card_id:
				chosen = card
				break
	if chosen.is_empty():
		return _fail("无效的牌")

	var mode := str(pa.get("mode", "discard"))
	# 先从目标身上摘下（手牌用 erase，装备清栏位），不直接进弃牌堆
	if not _detach_card(target, chosen):
		return _fail("该牌已不在目标区域")
	pending_action = {}
	if mode == "steal":
		user.hand_cards.append(chosen)
		_log("%s 【融侨楼废墟】获得 %s 的【%s】" % [user.name, target.name, str(chosen.get("name", "牌"))])
	else:
		_to_discard(chosen)
		_log("%s 【小测】弃置 %s 的【%s】" % [user.name, target.name, str(chosen.get("name", "牌"))])
	_chain_finished()
	return _ok("选择完成")


func _detach_card(player: PlayerState, card: Dictionary) -> bool:
	## 将一张牌从玩家手牌或装备区移出（不放入弃牌堆，去向由调用方决定）。
	var idx := player.hand_cards.find(card)
	if idx != -1:
		player.hand_cards.remove_at(idx)
		_check_lianying(player)
		return true
	for slot in EQUIP_SLOTS:
		var eq: Dictionary = player.equipment.get(slot, {})
		if not eq.is_empty() and int(eq.get("card_id", -1)) == int(card.get("card_id", -1)):
			player.equipment[slot] = {}
			_after_armor_lost(player, eq)
			return true
	return false


func respond_borrow_sword(pid: String, card_id: int = -1) -> Dictionary:
	## await_borrow_sword 响应：持有者对受害者打出一张【肘】（可替代牌），
	## 打出后照常进【闪】窗口；不出则把武器交给借刀者。
	if _pending_type() != "await_borrow_sword":
		return _fail("当前不需要响应【借刀杀人】")
	var pa := pending_action
	if pid != str(pa.get("player", "")):
		return _fail("不是你的响应")
	var holder: PlayerState = players.get(pid)
	var victim: PlayerState = players.get(str(pa.get("victim", "")))
	var borrower: PlayerState = players.get(str(pa.get("borrower", "")))
	if holder == null or not holder.is_alive or victim == null or not victim.is_alive:
		pending_action = {}
		_back_to_play()
		return _fail("响应异常")

	if card_id >= 0:
		var card := _find_hand_card(holder, card_id)
		if card.is_empty() or not _can_use_as_attack(holder, card):
			return _fail("这张牌不能作为【肘】打出")
		_discard_hand_card(holder, card)
		_log("%s 响应【借刀杀人】，对 %s 打出【肘】" % [holder.name, victim.name])
		# 借来的这一刀不算持有者本回合的【肘】，但防具、八卦判定、武器追加一项都不能少
		return _open_dodge({
			"type": "await_dodge",
			"target": victim.player_id,
			"attacker": holder.player_id,
			"card": card,
			"remaining_targets": [],
			"is_fire": holder.has_weapon(FIRE_FAN),
			"ignore_armor": holder.has_weapon("青釭剑"),
		}, "等待 %s 响应【闪】" % victim.name)

	# 不出肘：武器易主（直接从装备区交给借刀者，不经过弃牌堆）
	var weapon: Dictionary = holder.equipment.get("weapon", {})
	if not weapon.is_empty() and weapon != pa.get("weapon", {}):
		# 武器在询问期间被更换：放弃转移新武器
		pending_action = {}
		_back_to_play()
		return _ok("武器已变更，放弃获得")
	if not weapon.is_empty():
		holder.equipment["weapon"] = {}
		if borrower != null and borrower.is_alive:
			borrower.hand_cards.append(weapon)
			_log("%s 未出【肘】，武器【%s】被 %s 获得" % [
				holder.name, str(weapon.get("name", "")), borrower.name])
		else:
			# 借刀的人已经阵亡：武器不能塞进死人手里，只能进弃牌堆
			var who := borrower.name if borrower != null else "借刀者"
			_to_discard(weapon)
			_log("%s 未出【肘】，%s 已阵亡，武器【%s】进了弃牌堆" % [
				holder.name, who, str(weapon.get("name", ""))])
	pending_action = {}
	_chain_finished()
	return _ok("交出武器")


func respond_peach(pid: String, play: bool, card_id: int = -1) -> Dictionary:
	## await_peach 响应：轮询求大台北队列。打出【大台北】使濒死者体力 +1，
	## 体力回到 1 以上则获救；队列耗尽仍 <=0 则阵亡。
	if _pending_type() != "await_peach":
		return _fail("当前没有濒死求大台北")
	var pa := pending_action
	var queue: Array = pa.get("ask_queue", [])
	if queue.is_empty() or pid != str(queue[0]):
		return _fail("还没轮到你出大台北")
	var dying: PlayerState = players.get(str(pa.get("dying", "")))
	if dying == null:
		pending_action = {}
		return _fail("求大台北对象异常")

	if play:
		var saver: PlayerState = players.get(pid)
		if saver == null or not saver.is_alive:
			return _fail("玩家不存在")
		var card := _find_hand_card(saver, card_id)
		if card.is_empty() or card_tag(card) != "peach":
			return _fail("你没有【大台北】")
		_discard_hand_card(saver, card)
		dying.hp += 1
		_log("%s 对 %s 使用【大台北】（濒死者体力 %d）" % [saver.name, dying.name, dying.hp])
		if dying.hp >= 1:
			_rescue_dying(dying, pa)
			return _ok("%s 被救回" % dying.name)
		# 仍未脱离危险：只有「就是濒死者、手里还剩大台北」才留在队首继续救自己，
		# 否则就把这位问完了挪出队列——队里全是没牌可打的人会问出个死循环。
		if pid != str(pa.get("dying", "")) or not _holds_peach(pid):
			queue.pop_front()
		if queue.is_empty():
			_finish_death(dying, pa)
			return _ok("%s 阵亡" % dying.name)
		return _ok("继续求大台北")

	queue.pop_front()
	if queue.is_empty():
		_finish_death(dying, pa)
		return _ok("%s 阵亡" % dying.name)
	return _ok("放弃出大台北")


func _rescue_dying(dying: PlayerState, peach_pa: Dictionary) -> void:
	## 濒死者获救：清除濒死标记，尝试恢复被 await_peach 打断的结算链。
	dying.is_dying = false
	_log("%s 脱离濒死状态" % dying.name)
	pending_action = {}
	var resume: Dictionary = peach_pa.get("resume", {})
	match str(resume.get("type", "")):
		"await_aoe":
			pending_action = resume
			_aoe_advance(resume)
		"await_duel":
			var a: PlayerState = players.get(str(resume.get("current", "")))
			var b: PlayerState = players.get(str(resume.get("other", "")))
			if a != null and b != null and a.is_alive and b.is_alive:
				pending_action = resume
			else:
				_back_to_play()
		"await_nullify":
			pending_action = resume
			_prune_nullify_queue(resume)
		"await_judge":
			# 直升机把人劈进濒死又被救回：接着判判定区里剩下的牌
			_judge_next(current_player())
		"attack_chain":
			# 这一刀还没结算完就被求桃打断：救回来接着砍剩下的目标
			var chain: Dictionary = resume.get("pa", {})
			if bool(resume.get("weapon", false)):
				_weapon_continue(chain, str(resume.get("msg", "")))
			else:
				_advance_attack(chain, str(resume.get("msg", "")))
		_:
			_back_to_play()


# ---------------------------------------------------------------------------
# 伤害 / 濒死 / 死亡 / 胜负
# ---------------------------------------------------------------------------

func _deal_damage(source: PlayerState, target: PlayerState, amount: int, cause_card: Dictionary = {},
		is_fire: bool = false, ignore_armor: bool = false, resume: Dictionary = {}) -> void:
	## 造成伤害入口：扣血 -> 濒死流程或受击技能（奸雄/刚烈）。
	## 藤甲是火攻的靶子：烧它多 1 点，但【青釭剑】那一路连这个便宜也不给。
	if target == null or not target.is_alive or amount <= 0:
		return
	if is_fire and not ignore_armor and target.has_armor("藤甲"):
		amount += 1
		_log("%s 的【藤甲】遇火，伤害 +1" % target.name)
	# 【白银狮子】锁定技：每次受到的伤害最多 1 点
	if target.has_armor("白银狮子") and amount > 1:
		amount = 1
		_log("%s 的【白银狮子】使本次伤害减为 1 点" % target.name)
	target.hp -= amount
	_log("%s 受到 %d 点伤害（%d/%d）" % [target.name, amount, target.hp, target.max_hp])
	if phase != GamePhase.PLAYING:
		_check_win()
		return
	if target.hp <= 0:
		_handle_dying(target, source, resume)
	else:
		_trigger_damage_skills(source, target, cause_card, resume)


func _trigger_damage_skills(source: PlayerState, target: PlayerState, cause_card: Dictionary,
		resume: Dictionary = {}) -> void:
	## 受击反馈类技能。一次伤害只触发一个技能（与原 Python 逻辑一致）。
	if target.hero_name == "曹操" and not cause_card.is_empty():
		# 【奸雄】：获得造成伤害的牌
		var cid := int(cause_card.get("card_id", -1))
		for i in discard_pile.size():
			if int(discard_pile[i].get("card_id", -1)) == cid:
				var card: Dictionary = discard_pile[i]
				discard_pile.remove_at(i)
				target.hand_cards.append(card)
				_log("%s 发动【奸雄】，获得【%s】" % [target.name, str(card.get("name", ""))])
				break
	elif target.hero_name == "司马懿" and source != null and source.is_alive:
		# 【反馈】：获得伤害来源的一张牌（自动随机取手牌，无手牌则取装备）
		_log("%s 发动【反馈】" % target.name)
		var stolen: Dictionary = {}
		if not source.hand_cards.is_empty():
			stolen = source.hand_cards[_rng.randi_range(0, source.hand_cards.size() - 1)]
		else:
			var src_equip := source.equipment_cards()
			if not src_equip.is_empty():
				stolen = src_equip[_rng.randi_range(0, src_equip.size() - 1)]
		if not stolen.is_empty() and _detach_card(source, stolen):
			target.hand_cards.append(stolen)
			_log("%s 获得 %s 的【%s】" % [target.name, source.name, str(stolen.get("name", ""))])
	elif target.hero_name == "夏侯惇" and source != null and source.is_alive:
		# 【刚烈】：判定不为红桃则来源弃两张手牌，不足则受 1 点伤害
		_log("%s 发动【刚烈】" % target.name)
		var judge := _take_deck_card()
		if judge.is_empty():
			return
		_to_discard(judge)
		_log("判定牌：%s（%s）" % [str(judge.get("name", "")), card_color(judge)])
		if int(judge.get("suit", -1)) == CardData.Suit.HEARTS:
			_log("判定为红桃，【刚烈】未生效")
			return
		if source.hand_cards.size() >= 2:
			var take := source.hand_cards.slice(0, 2)
			for card in take:
				_discard_hand_card(source, card)
			_log("%s 弃置两张手牌" % source.name)
		else:
			source.hp -= 1
			_log("%s 手牌不足，受到 1 点伤害" % source.name)
			if source.hp <= 0:
				_handle_dying(source, target, resume)


func _holds_peach(pid: String) -> bool:
	## 手里有没有一张能救人的【大台北】。
	var p: PlayerState = players.get(pid)
	if p == null:
		return false
	for card in p.hand_cards:
		if card_tag(card) == "peach":
			return true
	return false


## 求大台北的询问链：濒死者在前，其余按座位序，且只问手里真有大台北的人。
## 把打不出牌的人也排进队列，等于让整桌等他一个人点一下「不出」——
## 和无懈/闪/垫脚同一原理（见 _nullify_ask_order、_has_dodge_answer）。
func _peach_ask_order(dying_pid: String) -> Array[String]:
	var ids: Array[String] = []
	if _holds_peach(dying_pid):
		ids.append(dying_pid)
	for pid in seat_order:
		if pid != dying_pid and players[pid].is_alive and _holds_peach(pid):
			ids.append(pid)
	return ids


func _handle_dying(player: PlayerState, source: PlayerState, resume: Dictionary = {}) -> void:
	## 濒死流程：挂起 await_peach，按 濒死者 -> 其余存活者 顺序求大台北。
	## 当前结算链（如 AoE 队列）快照到 resume，获救/死亡后恢复。
	## 伤害那一路会自己交代尾巴（见 _attack_chain_resume），没交代才快照现场。
	if not player.is_alive or player.hp > 0:
		return
	player.is_dying = true
	_log("💀 %s 进入濒死状态！" % player.name)
	var queue := _peach_ask_order(player.player_id)
	var snap: Dictionary = resume
	if snap.is_empty() and not pending_action.is_empty() and _pending_type() != "await_peach":
		snap = pending_action.duplicate(true)
	var source_id := source.player_id if source != null else ""
	if queue.is_empty():
		## 全桌一张大台北都没有：谁都没得打，当场判死，别再挂一道问不出结果的问句。
		_finish_death(player, {"source": source_id, "resume": snap})
		return
	pending_action = {
		"type": "await_peach",
		"dying": player.player_id,
		"source": source_id,  # 补发求大台北时来源未知
		"ask_queue": queue,
		"resume": snap,
	}


func _finish_death(dying: PlayerState, peach_pa: Dictionary) -> void:
	## 求大台北失败：正式死亡，揭示身份，处理赏罚与胜负，再恢复结算链。
	dying.is_alive = false
	dying.is_dying = false
	dying.hp = 0
	pending_action = {}
	_log("%s 阵亡！身份：%s" % [dying.name, ROLE_NAMES.get(dying.role, "")])

	var source_id := str(peach_pa.get("source", ""))
	var killer: PlayerState = players.get(source_id) if source_id != "" else null

	if not brawl_mode and not team_mode:
		if dying.role == Role.REBEL and killer != null and killer.is_alive:
			# 击杀反贼：奖摸三张
			draw_cards(killer.player_id, 3)
			_log("%s 击杀反贼，摸三张牌" % killer.name)
		elif dying.role == Role.LOYALIST and killer != null and killer.role == Role.LORD:
			# 主公杀忠臣：弃光全部手牌与装备
			for card in killer.hand_cards.duplicate():
				_to_discard(card)
			killer.hand_cards = []
			for slot in EQUIP_SLOTS:
				var old: Dictionary = killer.equipment.get(slot, {})
				if not old.is_empty():
					_to_discard(old)
					killer.equipment[slot] = {}
					_after_armor_lost(killer, old)
			_log("主公杀了忠臣！%s 弃置所有手牌和装备" % killer.name)

	# 死者牌入库
	for card in dying.hand_cards:
		_to_discard(card)
	dying.hand_cards = []
	for card in dying.judge_area:
		_to_discard(card)
	dying.judge_area = []
	dying.indulged = false
	for slot in EQUIP_SLOTS:
		var old: Dictionary = dying.equipment.get(slot, {})
		if not old.is_empty():
			_to_discard(old)
			dying.equipment[slot] = {}

	_check_win()
	if phase != GamePhase.PLAYING:
		return

	# 恢复被打断的结算链 / 轮转
	var resume: Dictionary = peach_pa.get("resume", {})
	if dying.player_id == current_player_id:
		# 回合主人阵亡：直接轮转下一位
		_advance_turn()
		return
	match str(resume.get("type", "")):
		"await_aoe":
			pending_action = resume
			_aoe_advance(resume)
		"await_duel":
			var a: PlayerState = players.get(str(resume.get("current", "")))
			var b: PlayerState = players.get(str(resume.get("other", "")))
			if a != null and b != null and a.is_alive and b.is_alive:
				# 垫脚双方均存活：继续垫脚（pending 保持 resume 不动）
				if pending_action.is_empty():
					pending_action = resume
				_log("垫脚继续，轮到 %s" % a.name)
			else:
				_back_to_play()
		"await_nullify":
			pending_action = resume
			_prune_nullify_queue(resume)
		"attack_chain":
			# 这一刀砍死了人，剩下的目标还得照砍
			var chain: Dictionary = resume.get("pa", {})
			if bool(resume.get("weapon", false)):
				_weapon_continue(chain, str(resume.get("msg", "")))
			else:
				_advance_attack(chain, str(resume.get("msg", "")))
		_:
			_back_to_play()


func _check_win() -> void:
	## 死亡后胜负判定：
	## 大乱斗：只剩 1 人（或 0 人）即结束；
	## 2V2：任意一方主公阵亡 -> 另一方胜；
	## 身份局：主公阵亡 -> 反贼胜（内奸独活则内奸胜）；
	##          反贼+内奸全部阵亡 -> 主忠胜。
	if phase != GamePhase.PLAYING:
		return
	var alive := _alive_ids()

	if brawl_mode:
		if alive.size() <= 1:
			phase = GamePhase.FINISHED
			pending_action = {}
			if alive.size() == 1:
				winner_id = alive[0]
				winner_team = "%s 获胜" % players[alive[0]].name
			else:
				winner_team = "平局"
			_log("=== %s ===" % winner_team)
		return

	var lord: PlayerState = players.get(lord_player_id) if lord_player_id != "" else null
	if team_mode:
		## 2V2：任意一方主公阵亡即终局，另一方获胜。
		for team in team_lords.keys():
			var lord_pid := str(team_lords[team])
			var team_lord: PlayerState = players.get(lord_pid)
			if team_lord != null and team_lord.is_alive:
				continue
			phase = GamePhase.FINISHED
			pending_action = {}
			var other := 1 - int(team)
			winner_id = str(team_lords.get(other, ""))
			winner_team = TEAM_NAMES[other]
			_log("=== %s 获胜！%s 主公 %s 阵亡 ===" % [TEAM_NAMES[other],
					TEAM_NAMES[int(team)], players[lord_pid].name])
			return
		return

	if lord == null or not lord.is_alive:
		phase = GamePhase.FINISHED
		pending_action = {}
		# 内奸最后存活则内奸胜
		if alive.size() == 1 and players[alive[0]].role == Role.RENEGADE:
			winner_id = alive[0]
			winner_team = "内奸"
			_log("=== %s（内奸）获胜！ ===" % players[alive[0]].name)
		else:
			winner_team = "反贼"
			_log("=== 反贼获胜！ ===")
		return

	var rebels_alive := false
	var renegade_alive := false
	for pid in alive:
		match players[pid].role:
			Role.REBEL:
				rebels_alive = true
			Role.RENEGADE:
				renegade_alive = true
	if not rebels_alive and not renegade_alive:
		phase = GamePhase.FINISHED
		pending_action = {}
		winner_team = "主忠"
		_log("=== 主公与忠臣获胜！ ===")


# ---------------------------------------------------------------------------
# 主动技
# ---------------------------------------------------------------------------

## 点一下就真能发动的主动技——和下面 use_skill 的 match 分支一一对应。
## 桌面按这张表决定技能排摆不摆按钮：表外的技要么根本没做（张辽【突袭】、
## 大乔【国色】），要么是自动触发的（奸雄/刚烈/反馈/连营）或走打牌那条路
## （甘宁【奇袭】）。给它们摆一颗点下去只换来一句驳回的哑按钮，比不摆更糟。
const CAST_SKILLS: Array[String] = ["制衡", "苦肉", "仁德", "反间"]


func use_skill(pid: String, skill_name: String, params: Dictionary = {}) -> Dictionary:
	## 主动技统一入口。当前实现：仁德（params: target + cards）、制衡（cards）、
	## 苦肉、反间（target，那张手牌由引擎随机抽）；
	## 奸雄/刚烈/反馈等在受伤时自动结算，不走这个入口。
	if phase != GamePhase.PLAYING or _blocking_pending():
		return _fail("当前无法使用技能")
	var player: PlayerState = players.get(pid)
	if player == null or not player.is_alive:
		return _fail("玩家不存在")
	if pid != current_player_id or turn_phase != TurnPhase.PLAY:
		return _fail("只能在你的出牌阶段使用技能")

	match skill_name:
		"制衡":
			return _use_zhiheng(player, params)
		"苦肉":
			return _use_kurou(player)
		"仁德":
			return _use_rende(player, params)
		"反间":
			return _use_fanjian(player, params)
		_:
			return _fail("【%s】不是可主动发动的技能" % skill_name)


func _use_zhiheng(player: PlayerState, params: Dictionary) -> Dictionary:
	## 【制衡】孙权：出牌阶段限一次，弃任意张手牌并摸等量的牌。
	if player.hero_name != "孙权":
		return _fail("只有孙权可以制衡")
	if player.zhiheng_used:
		return _fail("本回合已经使用过【制衡】")
	var card_ids: Array = params.get("cards", [])
	if card_ids.is_empty():
		return _fail("请选择要弃置的牌")
	var discarded := 0
	for cid in card_ids:
		var card := _find_hand_card(player, int(cid))
		if not card.is_empty():
			_discard_hand_card(player, card)
			discarded += 1
	if discarded == 0:
		return _fail("没有有效的手牌")
	draw_cards(player.player_id, discarded)
	player.zhiheng_used = true
	_log("%s 发动【制衡】，弃 %d 摸 %d" % [player.name, discarded, discarded])
	return _ok("制衡：弃 %d 摸 %d" % [discarded, discarded])


func _use_rende(player: PlayerState, params: Dictionary) -> Dictionary:
	## 【仁德】刘备：出牌阶段限一次，将至多两张手牌交给一名其他角色；
	## 给出两张时回复 1 点体力。
	if player.hero_name != "刘备":
		return _fail("只有刘备可以仁德")
	if player.rende_used:
		return _fail("本回合已经使用过【仁德】")
	var target_id := str(params.get("target", ""))
	var target: PlayerState = players.get(target_id)
	if target == null or not target.is_alive or target_id == player.player_id:
		return _fail("无效的目标")
	var card_ids: Array = params.get("cards", [])
	if card_ids.is_empty():
		return _fail("请选择要交给对方的手牌")
	if card_ids.size() > 2:
		return _fail("仁德每次最多交给对方 2 张手牌")
	var moved := 0
	for cid in card_ids:
		var card := _find_hand_card(player, int(cid))
		if not card.is_empty():
			player.hand_cards.erase(card)
			target.hand_cards.append(card)
			moved += 1
	if moved == 0:
		return _fail("没有有效的手牌")
	player.rende_used = true
	_log("%s 发动【仁德】，交给 %s %d 张手牌" % [player.name, target.name, moved])
	if moved >= 2 and player.hp < player.max_hp:
		player.hp += 1
		_log("%s 仁德满两张，回复 1 点体力（%d/%d）" % [player.name, player.hp, player.max_hp])
		_check_lianying(player)
	return _ok("仁德：交给 %s %d 张牌" % [target.name, moved])


func _use_fanjian(player: PlayerState, params: Dictionary) -> Dictionary:
	## 【反间】周瑜：交出一张手牌让另一名角色猜花色，猜错受 1 点伤害。
	## 那张牌由系统随机抽，连周瑜自己都不知道是哪张：赌的是猜的人。
	if player.hero_name != "周瑜":
		return _fail("只有周瑜可以反间")
	if player.fanjian_used:
		return _fail("本回合已经使用过【反间】")
	var target_id := str(params.get("target", ""))
	var target: PlayerState = players.get(target_id)
	if target == null or not target.is_alive or target_id == player.player_id:
		return _fail("无效的目标")
	if player.hand_cards.is_empty():
		return _fail("手里没有牌可以交出去")
	player.fanjian_used = true
	var card: Dictionary = player.hand_cards[randi() % player.hand_cards.size()]
	_log("%s 对 %s 发动【反间】" % [player.name, target.name])
	pending_action = {
		"type": "await_fanjian",
		"source": player.player_id,
		"target": target.player_id,
		"card": card,
	}
	return _ok("等待 %s 猜测花色" % target.name)


func _use_kurou(player: PlayerState) -> Dictionary:
	## 【苦肉】黄盖：失去 1 点体力摸 2 张；若因此濒死则进入求大台北。
	if player.hero_name != "黄盖":
		return _fail("只有黄盖可以苦肉")
	player.hp -= 1
	_log("%s 发动【苦肉】" % player.name)
	if player.hp <= 0:
		_handle_dying(player, player)
		return _ok("苦肉后进入濒死")
	draw_cards(player.player_id, 2)
	return _ok("苦肉：摸 2 张牌")


# ---------------------------------------------------------------------------
# 序列化
# ---------------------------------------------------------------------------

func get_game_state(for_player_id: String = "") -> Dictionary:
	## 全量状态导出（供 UI/网络层）。for_player_id 非空时只公开其本人手牌；
	## 为空时全部公开（调试/机器人用）。
	var out_players: Array[Dictionary] = []
	for pid in seat_order:
		var p: PlayerState = players[pid]
		var show_hand := for_player_id == "" or pid == for_player_id
		var info := {
			"player_id": pid,
			"name": p.name,
			"hero_name": p.hero_name,
			"hero": HeroData.get_hero(p.hero_name),
			"hp": p.hp,
			"max_hp": p.max_hp,
			"hand_count": p.hand_cards.size(),
			"hand_limit": p.hand_limit(),
			"equipment": p.equipment.duplicate(true),
			"judge_area": p.judge_area.duplicate(true),
			"attack_range": p.attack_range(),
			"is_alive": p.is_alive,
			"is_dying": p.is_dying,
			"is_current": pid == current_player_id,
			"attack_used": p.attack_used,
			"team": int(teams.get(pid, -1)),
		}
		## 身份牌：大乱斗没有身份（写空串）；2V2 只对自己那一队翻开，对面藏着。
		info["role"] = "" if brawl_mode else (
				ROLE_NAMES.get(p.role, "") if _role_visible(for_player_id, pid) else "??")
		if show_hand:
			info["hand_cards"] = p.hand_cards.duplicate(true)
		out_players.append(info)

	var result := {
		"phase": phase,
		"phase_name": GamePhase.keys()[phase],
		"turn_phase": turn_phase,
		"turn_phase_name": TurnPhase.keys()[turn_phase],
		"turn_number": turn_number,
		"current_player_id": current_player_id,
		"seat_order": seat_order.duplicate(),
		"players": out_players,
		"deck_count": deck.size(),
		"discard_pile": discard_pile.duplicate(true),
		"brawl_mode": brawl_mode,
		"team_mode": team_mode,
		"team_open": team_open,
		"team_lords": _visible_team_lords(for_player_id),
		"lord_player_id": lord_player_id if _role_visible(for_player_id, lord_player_id) else "",
		"winner_team": winner_team,
		"winner_id": winner_id,
		"game_log": game_log.slice(maxi(0, game_log.size() - 30)),
		"pending_action": _serialize_pending(),
		## 「打进绝境」是牌桌的状态、与观众是谁无关：每一份状态包都带同一个布尔值，
		## 所以活着的那位、已经阵亡那一格、观战席听到的是同一首歌。
		"last_stand": last_stand_now(),
	}
	return result


func _role_visible(viewer: String, pid: String) -> bool:
	## 这一位的身份能不能亮给 viewer 看。
	## 明牌档四家全亮：主公那 +1 体力本来就写在血珠上，藏是藏不住的，索性摊开来打。
	## 谜底档按队号走：队内翻开，队外按住。2V2 每队一主一忠，认得出自己就知道队友，
	## 真正要藏的只有「对面这两位里哪一位是主公」——明牌摆出来第一个回合就被点死。
	## viewer 传空是给机器人/调试用的全量视图；阵亡要翻面公示，打完仗也不必再藏。
	if not team_mode or phase == GamePhase.FINISHED:
		return true
	if team_open:
		return true
	if viewer == "" or pid == viewer:
		return true
	var p: PlayerState = players.get(pid)
	if p == null or not p.is_alive:
		return true
	var mine := int(teams.get(viewer, -1))
	var theirs := int(teams.get(pid, -1))
	## 认不出队号（观战位、脏状态）就当他是一伙的，别把整张桌子糊成问号。
	if mine < 0 or theirs < 0:
		return true
	return theirs == mine


func _visible_team_lords(viewer: String) -> Dictionary:
	## 队主公表是给牌位画皇冠、AI 集火用的。谜底档逐人视图里只留他自己那一队那条：
	## 漏出去就等于绕过 role 又开一扇门，谁都能反查对面主公是谁。明牌档本来就全亮。
	if viewer == "" or not team_mode or team_open or phase == GamePhase.FINISHED:
		return team_lords.duplicate(true)
	var mine := int(teams.get(viewer, -1))
	if mine < 0:
		return team_lords.duplicate(true)
	var out := {}
	for team in team_lords.keys():
		if int(team) == mine:
			out[team] = team_lords[team]
	return out


func _serialize_pending() -> Dictionary:
	## 导出 pending_action 的深拷贝（卡牌本来就是字典）。
	if pending_action.is_empty():
		return {}
	return pending_action.duplicate(true)
