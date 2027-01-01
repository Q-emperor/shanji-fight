## 规则块：LobbyRules（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。
##
## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。
## 改函数签名时记得同步 game_engine.gd 里的转发壳。
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）


func _init(engine) -> void:
	e = engine


func add_player(pid: String, pname: String) -> bool:
	## 大厅阶段加入一名玩家（按加入顺序排座）。
	if e.phase != e.GamePhase.LOBBY:
		return false
	if e.players.has(pid) or e.seat_order.size() >= e.MAX_PLAYERS:
		return false
	var p = PlayerState.new()
	p.player_id = pid
	p.name = pname
	e.players[pid] = p
	e.seat_order.append(pid)
	e._log("%s 加入了游戏" % pname)
	return true


func start_game(hero_choices: Dictionary = {}, brawl: bool = false,
		forced_roles: Dictionary = {}, team: bool = false, team_open: bool = false) -> bool:
	## 开始对局：分配武将与身份、洗牌、每人摸 4 张、开启首个回合。
	## 角色可同名。随机分配优先使用尚未选取的角色。
	## team=true 时为 2V2（须 4 人，座位奇偶分队）；brawl=true 为大乱斗。
	## team_open 只在 2V2 里有用：true = 明牌（四家身份全亮、主公 +1 体力），
	## false = 谜底（对面身份不公开、主公没有加成）。
	if e.phase != e.GamePhase.LOBBY:
		return false
	var n = e.seat_order.size()
	if n < 1 or n > e.MAX_PLAYERS:
		return false
	## 四人默认 2V2。固定身份仅用于测试和预览。
	team = n == e.TEAM_PLAYERS and (team or (not brawl and forced_roles.is_empty() and not e.test_layout))
	if not team and not brawl and n>3 and n not in [5,8] and not e.test_layout and forced_roles.is_empty():
		return false
	e.brawl_mode = brawl or n <= e.BRAWL_MAX_PLAYERS
	e.team_mode = team
	## 形参和成员重名，GDScript 里不加 self 改的就是形参：那份 team_open 只活在
	## 这次调用里，状态与身份打码读到的成员永远是 false，明牌档会被当成谜底档。
	e.team_open = team and team_open
	## 大乱斗和 2V2 谜底都不给「坐门口那位先手」留位置：开局先把座位洗一遍。
	## 隔位同队是按洗后的顺序现算的，敌我照样相邻交错，不会因为洗牌变成队友贴脸。
	if e.brawl_mode or (e.team_mode and not team_open):
		e._shuffle(e.seat_order)

	# --- 重置引擎与玩家状态 ---
	e.deck = CardData.create_deck()
	e._shuffle(e.deck)
	e.discard_pile = []
	e.game_log = []
	e.pending_action = {}
	e.resolving_cards = []
	e.recent_plays.clear()
	e._judge_serial = 0
	e._judge_draw = {}
	e._jiuzu_parent = {}
	e.shen_by_seat.clear()
	e._bingwang.clear()
	e.judge_elapsed = 0.0
	e.role_distribution = {}
	e.teams = {}
	e.team_lords = {}
	e.winner_team = ""
	e.winner_id = ""
	e.lord_player_id = ""
	e.turn_number = 1
	e.phase = e.GamePhase.PLAYING

	var pool: Array[String] = HeroData.selectable_names()
	e._shuffle(pool)
	## 点名要的武将先一律从随机池里摘出去，再逐座位发牌（和 game.py 的先摘后发一致）。
	## 边发边摘会出问题：排在前头的座位随机补牌时，有概率正好补走后面那位点名的那张，
	## 剩下那个人只能也拿一张随机的——玩家选了大乔却拿到赵云，界面一句说明都没有。
	var picks: Array[String] = []
	for want in hero_choices.values():
		var want_name = HeroData.canonical_name(String(want))
		if HeroData.is_implemented(want_name) and pool.has(want_name):
			pool.erase(want_name)
			picks.append(want_name)
	var taken: Array[String] = []

	for pid in e.seat_order:
		var p: PlayerState = e.players[pid]
		p.hand_cards = []
		p.equipment = {"weapon": {}, "armor": {}, "horse_plus": {}, "horse_minus": {}}
		p.judge_area = []
		p.no_draw = false
		p.sealed = false
		p.no_skills = false
		p.extra_play = 0
		p.play_index = 0
		p.shield = 0
		p.face_down = false
		p.gifted = false
		p.demanded = false
		p.costs.clear()
		p.out_sources.clear()
		p.favor.clear()
		p.removed_cards.clear()
		p.is_alive = true
		p.is_dying = false
		p.marks.clear()
		p.mission_complete = false
		p.aiwan_target = ""
		p.inspection_id = 0
		p.inspection = ""
		p.recorded_names.clear()
		p.granted_skills.clear()
		p.distant_damage = 0
		p.awakened = false
		p.jun.clear()
		p.wang_active = false
		p.pen_active = false
		p.gather_after = false
		p.bonus_limit = 0
		p.used_er = false
		p.weak_marks = 0
		p.qin_marks = 0
		p.jiuzu_ready = false
		p.jiuzu_used = false
		p.lin_origin_ids.clear()
		p.disabled_slots.clear()
		p.attack_used = 0
		p.zhiheng_used = false
		p.zhouji_used = false
		p.rende_used = false
		p.fanjian_used = false
		p.role = e.Role.NONE
		# 点名允许重复，随机席位优先补不同的武将。
		var hero_name = HeroData.canonical_name(str(hero_choices.get(pid, "")))
		if not picks.has(hero_name):
			hero_name = pool.pop_front() if not pool.is_empty() else ""
		taken.append(hero_name)
		p.hero_name = hero_name
		var hero: Dictionary = HeroData.get_hero(hero_name)
		p.hp = int(hero.get("hp", hero.get("max_hp",4)))
		p.max_hp = int(hero.get("max_hp", 4))

	# --- 身份分配 ---
	if e.brawl_mode:
		e._log("=== 游戏开始！大乱斗模式 共 %d 名玩家 ===" % n)
		e._log("没有身份，各打各的，最后活着的那个赢；先手随机")
	elif e.team_mode:
		e._assign_teams(team_open)
		e._log("=== 游戏开始！2V2 %s 共 %d 名玩家 ==="
				% ["明牌赛" if team_open else "谜底赛", n])
		## 藏着就要说一声：不告诉玩家对面为什么是问号，他只当界面坏了。
		if team_open:
			e._log("四家身份全部翻开，主公体力上限 +1；出牌顺序：主 → 主 → 忠 → 忠")
		else:
			e._log("对队友翻开身份牌；对面两位的身份不公开，谁是主公自己读")
			e._log("谜底赛主公没有体力加成，从血珠上看不出来；出牌顺序随机")
	else:
		var roles = e._build_role_list(n)
		## forced_roles 只用于离线预览（Web 导出）：指定身份先从随机表里摘掉，
		## 剩下的身份才发给未指定的座位，避免出现两个主公。正式对局不传，行为不变。
		for pid in forced_roles.keys():
			var want = int(forced_roles[pid])
			for j in range(roles.size() - 1, -1, -1):
				if int(roles[j]) == want:
					roles.remove_at(j)
					break
		e._shuffle(roles)
		var free = 0
		for i in e.seat_order.size():
			var pid = e.seat_order[i]
			var p: PlayerState = e.players[pid]
			var role = int(forced_roles.get(pid, roles[free] if free < roles.size() else e.Role.NONE))
			if not forced_roles.has(pid):
				free += 1
			p.role = role
			e.role_distribution[p.player_id] = role
			if role == e.Role.LORD:
				e.lord_player_id = p.player_id
				# 主公体力上限 +1
				p.max_hp += 1
				p.hp += 1
		e._log("=== 游戏开始！身份局 共 %d 名玩家 ===" % n)
		e._log("主公体力上限 +1，由主公先动手")

	e.dealing = true
	for pid in e.seat_order:
		var p: PlayerState = e.players[pid]
		e._log("%s (%s) 体力 %d/%d" % [p.name, p.hero_name, p.hp, p.max_hp])
		e.draw_cards(pid, 4)
	for pid in e.seat_order:
		var p: PlayerState = e.players[pid]
		if p.hero_name == "严晨昀":
			e.gain_mark(p,"史",1)
		if p.hero_name == "林俊熙":
			for i in 5:
				var token: Dictionary = e._take_deck_card()
				if not token.is_empty():
					p.jun.append(token)
			p.marks["俊"] = p.jun.size()
		if p.hero_name == "郭伟宸":
			p.recorded_names.assign(["物竞","化竞"])

	# --- 首个回合：身份局主公先手，2V2 明牌是排好序的那位主公，其余从洗过的座位头上开始 ---
	e.current_player_id = str(e.lord_player_id) if (not e.team_mode and e.lord_player_id != "") \
			else e.seat_order[0]
	for pid in e.seat_order:
		if e.players[pid].hero_name == "神·张子烨":
			e.players[pid].granted_skills.assign(HeroData.friend_matches(taken))
	e.dealing = false
	e.round_seats.assign(e.seat_order)
	e.round_number = 1
	opening_from(0)
	return true


func opening_from(index: int) -> void:
	for i in range(index,e.seat_order.size()):
		var id: String = e.seat_order[i]
		if e.players[id].hero_name == "神·林慕远":
			e.pending_action = {"type":"await_skill","skill":"卷死各位","player":id,"next":i+1}
			return
	e._start_turn()


func _assign_teams(open_ids: bool) -> void:
	## 2V2 分队：座位奇偶分两队，保证相邻座位一定是对手，攻击范围就按座位距离算。
	## 每队随机一人担任主公，另一人是忠臣。
	## 只有明牌档给主公 +1 体力：谜底档一亮加成，血珠数就把主公写在脸上了，
	## 「谁是主公自己读」这条规矩当场作废。
	var members: Array = [[], []]
	for i in e.seat_order.size():
		var team = i % 2
		e.teams[e.seat_order[i]] = team
		members[team].append(e.seat_order[i])
	for team in members.size():
		var seats: Array = members[team]
		var lord_idx = e._rng.randi_range(0, seats.size() - 1)
		for i in seats.size():
			var p: PlayerState = e.players[str(seats[i])]
			p.role = e.Role.LORD if i == lord_idx else e.Role.LOYALIST
			e.role_distribution[p.player_id] = p.role
			if p.role == e.Role.LORD:
				e.team_lords[team] = p.player_id
				e.lord_player_id = p.player_id
				if open_ids:
					p.max_hp += 1
					p.hp += 1
	if open_ids:
		e._seat_lords_first()


## 明牌档的出牌顺序写死：一方主公 → 另一方主公 → 一方忠臣 → 另一方忠臣。
## 两家主公先动，第一手就是主公对话；忠臣垫在后面，护驾的牌才留得住。
## 按队号交替排，隔位同队这条规矩才守得住——顺序一动，座位距离跟着动。
func _seat_lords_first() -> void:
	if e.team_lords.size() != 2:
		return
	var order: Array[String] = []
	for team in [0, 1]:
		var lord = str(e.team_lords.get(team, ""))
		if lord == "" or not e.seat_order.has(lord):
			return
		order.append(lord)
	for team in [0, 1]:
		for pid in e.seat_order:
			if int(e.teams.get(pid, -1)) == team and not order.has(pid):
				order.append(pid)
	if order.size() == e.seat_order.size():
		e.seat_order = order


func foes_of(pid: String) -> Array[String]:
	## 可被指定为目标的座位：存活的其他玩家。2V2 下排除己方队友。
	## 群体锦囊与【烦死了】询问链仍走 _alive_ids_without()，误伤队友是规则允许的。
	var ids: Array[String] = []
	var my_team = int(e.teams.get(pid, -1))
	for other in e._alive_ids_without(pid):
		if e.team_mode and int(e.teams.get(other, -1)) == my_team:
			continue
		ids.append(other)
	return ids


## 同一条战壕里的座位（含自己）。2V2 认队号；身份局按身份分两家——主公和忠臣
## 本来就互相要打，反贼互相是同伴；内奸谁都不算，大乱斗压根没有阵营。
## 后两种回空表，调用方按「凑不出一伙人就不算绝境」处理。
func side_of(pid: String) -> Array[String]:
	var out: Array[String] = []
	if e.brawl_mode or not e.players.has(pid):
		return out
	if e.team_mode:
		var mine = int(e.teams.get(pid, -1))
		if mine < 0:
			return out
		for other in e.seat_order:
			if int(e.teams.get(other, -2)) == mine:
				out.append(other)
		return out
	var camp = e._role_camp((e.players[pid] as PlayerState).role)
	if camp == "":
		return out
	for other in e.seat_order:
		if e._role_camp((e.players[other] as PlayerState).role) == camp:
			out.append(other)
	return out


## 自己这一伙是不是被打到只剩他一个。开局就一个人的（内奸、大乱斗）永远 false：
## 那是规则给的位置，不是战友们一个接一个倒下。死人也不算——他已经不在桌上了。
func is_last_of_side(pid: String) -> bool:
	if e.phase != e.GamePhase.PLAYING:
		return false
	var mates = e.side_of(pid)
	if mates.size() < 2 or not mates.has(pid):
		return false
	var me: PlayerState = e.players[pid]
	if not me.is_alive:
		return false
	for other in mates:
		if other != pid and (e.players[other] as PlayerState).is_alive:
			return false
	return true


## 整张桌子是不是已经打进绝境。两条口径任一命中就算：
##   1) 有一条开局不止一个人的阵营线，如今只剩一个活人（2V2 任意一队、身份局的主忠与反贼）；
##   2) 场上只剩两个活人——那就是最后一挑一，大乱斗与内奸这种「天生一个人」的座位
##      靠这一条上位，不然他们从第一回合起就「只剩自己」，曲子会响一整局。
## 这是牌桌的状态，不是某一位的私事，所以逐人包和观战席那一份读到的是同一个布尔值，
## 绝境那首也就全场一起换。
## 这一局的背景音乐该切到哪一首（空串 = 常规战斗曲）。
##   雨爱：场上只剩两个人（一挑一），不管谁是谁那边；
##   underground：自己这条阵营线只剩自己一个、场上却还有别人（翻盘局）。
func music_cue(viewer: String) -> String:
	if e.phase != e.GamePhase.PLAYING:
		return ""
	var alive: Array = e._alive_ids()
	if alive.size() == 2:
		return "rain"
	if viewer != "" and e.is_last_of_side(viewer) and alive.size() > 2:
		return "underground"
	return ""


## 终局时这位玩家算不算赢。身份局按阵营线条，2V2 按队名，大乱斗只认最后那个人。
func did_win(pid: String) -> bool:
	if not e.players.has(pid):
		return false
	if e.winner_team == "" or e.winner_team == "平局":
		return false
	if e.team_mode:
		var t := int(e.teams.get(pid, -1))
		return t >= 0 and t < e.TEAM_NAMES.size() and str(e.TEAM_NAMES[t]) == e.winner_team
	if e.brawl_mode:
		return str(e.winner_id) == pid
	var me: PlayerState = e.players[pid]
	match e.winner_team:
		"主忠":
			return me.role == e.Role.LORD or me.role == e.Role.LOYALIST
		"反贼":
			return me.role == e.Role.REBEL
		"内奸":
			return me.role == e.Role.RENEGADE and str(e.winner_id) == pid
	return false


func last_stand_now() -> bool:
	if e.phase != e.GamePhase.PLAYING:
		return false
	if e._alive_ids().size() == 2:
		return true
	for pid in e.seat_order:
		if e.is_last_of_side(pid):
			return true
	return false


func _build_role_list(n: int) -> Array[int]:
	## 按人数生成身份列表（主公恰 1 个）。
	var counts = {e.Role.LORD: 1, e.Role.LOYALIST: 1, e.Role.REBEL: 1, e.Role.RENEGADE: 1}
	match n:
		4:
			counts = {e.Role.LORD: 1, e.Role.LOYALIST: 1, e.Role.REBEL: 1, e.Role.RENEGADE: 1}
		5:
			counts = {e.Role.LORD: 1, e.Role.LOYALIST: 1, e.Role.REBEL: 2, e.Role.RENEGADE: 1}
		6:
			counts = {e.Role.LORD: 1, e.Role.LOYALIST: 1, e.Role.REBEL: 3, e.Role.RENEGADE: 1}
		7:
			counts = {e.Role.LORD: 1, e.Role.LOYALIST: 2, e.Role.REBEL: 3, e.Role.RENEGADE: 1}
		8:
			counts = {e.Role.LORD: 1, e.Role.LOYALIST: 2, e.Role.REBEL: 4, e.Role.RENEGADE: 1}
		9:
			counts = {e.Role.LORD: 1, e.Role.LOYALIST: 2, e.Role.REBEL: 4, e.Role.RENEGADE: 2}
		10:
			counts = {e.Role.LORD: 1, e.Role.LOYALIST: 3, e.Role.REBEL: 4, e.Role.RENEGADE: 2}
		_:
			# 11/12 人兜底：忠内各占约四分之一，反贼占其余
			var loyalist = maxi(1, (n - 3) / 3)
			var rebel = maxi(2, (n - 2) / 2)
			var renegade = maxi(1, n - 1 - loyalist - rebel)
			counts = {e.Role.LORD: 1, e.Role.LOYALIST: loyalist, e.Role.REBEL: rebel, e.Role.RENEGADE: renegade}
	var roles: Array[int] = []
	for r in counts.keys():
		for _i in counts[r]:
			roles.append(r)
	return roles

## 【卷死各位】开局：扣自己 1 点体力上限，随机废除其他每人 1 个装备栏。
func _lin_opening(actor: String = "") -> void:
	for pid in e.seat_order:
		if actor != "" and pid != actor:
			continue
		var lin: PlayerState = e.players[pid]
		if lin.hero_name != "神·林慕远" or lin.no_skills or lin.max_hp <= 1:
			continue
		lin.max_hp = maxi(1, lin.max_hp - 1)
		lin.hp = mini(lin.hp, lin.max_hp)
		e._log("%s 发动【卷死各位】：体力上限 -1" % lin.name)
		for other_pid in e.seat_order:
			if other_pid == pid:
				continue
			var p2: PlayerState = e.players[other_pid]
			var open_slots: Array[String] = []
			for slot in ["weapon", "armor", "horse_plus", "horse_minus"]:
				if not p2.disabled_slots.has(slot):
					open_slots.append(slot)
			if open_slots.is_empty():
				continue
			var pick: String = open_slots[e._rng.randi_range(0, open_slots.size() - 1)]
			e._unequip(p2,pick)
			p2.disabled_slots.append(pick)
			e._log("%s 废除了 %s 的%s栏" % [lin.name, p2.name, _slot_cn(pick)])


func _slot_cn(slot: String) -> String:
	match slot:
		"weapon": return "武器"
		"armor": return "防具"
		"horse_plus": return "+1马"
		"horse_minus": return "-1马"
	return slot
