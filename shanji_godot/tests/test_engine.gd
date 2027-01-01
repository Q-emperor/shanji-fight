extends SceneTree
## 山鸡杀 GDScript 引擎冒烟测试（无第三方测试框架，直接用 headless CLI 跑）
## 运行：godot --headless --path . --script res://tests/test_engine.gd
## 全部通过时退出码为 0，有失败则为 1。

const ENGINE := preload("res://scripts/core/game_engine.gd")

var _fails: Array[String] = []


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS: ", label)
	else:
		print("FAIL: ", label)
		_fails.append(label)


func _init() -> void:
	test_identity_game()
	test_brawl()
	test_seating_rules()
	test_side_last_stand()
	test_lone_seat_last_duel()
	test_brawl_last_duel()
	test_hero_pinning()
	test_attack_dodge_and_hit()
	test_armor_and_distance()
	test_duel_and_nullify()
	test_barbarian_and_rattan()
	test_peach_and_dying()
	test_death_and_rebel_win()
	test_steal_discard_equip()
	test_borrow_sword()
	test_borrow_sword_holder_without_attack()
	test_borrow_sword_armor()
	test_borrow_sword_corner_cases()
	test_hero_skills()
	test_more_hero_skills()
	test_fanjian()
	test_fanjian_other_hero()
	test_hero_draft()
	test_archery_draw2_peach_garden()
	test_armor_weapon_effects()
	test_zhangba()
	test_zhangba_range()
	test_zhangba_teammate()
	test_weapon_on_dodge()
	test_weapon_on_hit()
	test_fire_attack()
	test_halberd_multi_targets()
	test_turn_cycle_and_state()
	test_discard_multi_select()
	print("\n==== %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


# ------------------------------------------------------------------ 工具

func mk_card(id: int, ctype: int, kind: int, cname: String, suit: int = 1, number: int = 7, rng: int = 0) -> Dictionary:
	# 默认红桃，避开仁王盾/黑肘路径
	return {"card_id": id, "suit": suit, "number": number, "card_type": ctype, "kind": kind, "name": cname, "attack_range": rng}


## 测试里的「安静武将」：技能全是主动发动，受伤、弃牌、摸牌时都不会插进
## 一个 pending，也不带谦逊 / 克己 / 英姿这类会改变断言的被动。
const QUIET_HEROES := ["孙权", "甘宁", "黄盖", "大乔", "刘备"]


func engine_with(n: int, heroes: Array = [], brawl: bool = false) -> GameEngine:
	var eng: GameEngine = ENGINE.new()
	for i in n:
		eng.add_player("p%d" % i, "玩家%d" % i)
	var choices := {}
	if heroes.size() == n:
		var used: Array[String] = []
		for i in n:
			var want := str(heroes[i])
			## 一桌武将互不相同（引擎不再发重复牌面），所以测试里当占位用的
			## 第二个 "刘备" 会落到随机补位上，断言就跟着发牌飘。这里显式换成
			## 安静武将，让每个用例的武将组合是确定的。
			if used.has(want):
				want = _quiet_hero(used)
			used.append(want)
			choices["p%d" % i] = want
	eng.test_layout = true
	var ok := eng.start_game(choices, brawl)
	check(ok, "start_game n=%d heroes=%s" % [n, str(heroes)])
	_normalize_seating(eng, n)
	return eng


## 大乱斗与 2V2 谜底开局会把座位洗成随机（#106），可这一批用例断的是牌面规则：
## 硬编码的 p0/p1/p3 一洗散，「距离太远」「还没到你的回合」就冒充成规则失败。
## 这里把座位钉回加入顺序，用例才有一组确定的坐标系；
## 洗牌这条规矩本身由 test_seating_rules() 专门盯着，不是被测试藏起来。
func _normalize_seating(eng: GameEngine, n: int) -> void:
	if not (eng.brawl_mode or (eng.team_mode and not eng.team_open)):
		return
	var want: Array[String] = []
	for i in n:
		want.append("p%d" % i)
	eng.seat_order = want
	if eng.current_player_id == want[0]:
		return
	## 洗出来的先手不是 p0：把回合正式交到 p0 手上（那位随机先手多摸的两张
	## 留在自己手里，本轮用例没有断别人的绝对手牌数）。
	eng.pending_action = {}
	eng.current_player_id = want[0]
	eng._start_turn()


## 座位被洗过之后，「p1」不再等于「我左手边那位」。需要距离的用例按相对座位取目标。
func seat_at(eng: GameEngine, from_pid: String, offset: int) -> String:
	var n := eng.seat_order.size()
	var i := posmod(eng.seat_order.find(from_pid) + offset, n)
	return str(eng.seat_order[i])


func _quiet_hero(used: Array[String]) -> String:
	for h in QUIET_HEROES:
		if not used.has(str(h)):
			return str(h)
	## 五张安静牌全被点掉了才会走到这里（用例最多 5 人，实际到不了），
	## 交回引擎随机补位，别让测试替引擎操心。
	return ""


func head_pid(eng: GameEngine) -> String:
	var pa: Dictionary = eng.pending_action
	match str(pa.get("type", "")):
		"await_peach", "await_nullify":
			var q: Array = pa.get("ask_queue", [])
			return str(q[0]) if not q.is_empty() else ""
		"await_aoe":
			var q2: Array = pa.get("queue", [])
			return str(q2[0]) if not q2.is_empty() else ""
		"await_duel":
			return str(pa.get("current", ""))
		_:
			return str(pa.get("player", pa.get("target", "")))


func clear_nullify(eng: GameEngine) -> void:
	var i := 0
	while eng._pending_type() == "await_nullify" and i < 60:
		i += 1
		var pid := head_pid(eng)
		if pid == "":
			break
		eng.respond_nullify(pid, false)


func clear_peach(eng: GameEngine) -> void:
	var i := 0
	while eng._pending_type() == "await_peach" and i < 80:
		i += 1
		var pid := head_pid(eng)
		if pid == "":
			break
		eng.respond_peach(pid, false)


func give_card(eng: GameEngine, pid: String, card: Dictionary) -> void:
	(eng.players[pid] as GameEngine.PlayerState).hand_cards.append(card)


func clear_hand(eng: GameEngine, pid: String) -> void:
	(eng.players[pid] as GameEngine.PlayerState).hand_cards = []


func set_turn(eng: GameEngine, pid: String) -> void:
	eng.current_player_id = pid
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": pid}
	(eng.players[pid] as GameEngine.PlayerState).attack_used = 0


# ------------------------------------------------------------------ 各测试

func test_identity_game() -> void:
	var eng: GameEngine = engine_with(5, ["刘备", "刘备", "刘备", "刘备", "刘备"])
	check(eng.phase == ENGINE.GamePhase.PLAYING, "身份局 PLAYING")
	check(not eng.brawl_mode, "身份局非大乱斗")
	var lords := 0
	for pid in eng.role_distribution:
		if int(eng.role_distribution[pid]) == ENGINE.Role.LORD:
			lords += 1
	check(lords == 1, "身份局恰 1 主公")
	check(eng.lord_player_id != "", "主公 id 已记录")
	var lord: GameEngine.PlayerState = eng.players[eng.lord_player_id]
	var base_hp: int = int(HeroData.get_hero(str(lord.hero_name))["max_hp"])
	check(lord.max_hp == base_hp + 1 and lord.hp == base_hp + 1, "主公体力上限 +1")
	for pid in eng.seat_order:
		# 当前回合玩家已在回合开始摸 2 张，故为 4+2
		var expect := 6 if str(pid) == eng.current_player_id else 4
		check(eng.players[pid].hand_cards.size() == expect, "%s 开局手牌 %d 张" % [str(pid), expect])
	var p0: GameEngine.PlayerState = eng.players["p0"]
	p0.hp = 2
	check(p0.hand_limit() == 2, "hand_limit=max(1,hp)")
	p0.hp = 0
	check(p0.hand_limit() == 1, "hand_limit 至少为 1")


func test_brawl() -> void:
	var eng: GameEngine = engine_with(3, [], true)
	check(eng.brawl_mode, "3 人指定大乱斗")
	check(eng.role_distribution.is_empty(), "大乱斗无身份")
	var eng2: GameEngine = engine_with(2)
	check(eng2.brawl_mode, "2 人自动大乱斗")


## 绝境曲的口径（全桌读同一个布尔）：某条开局至少两人的阵营线只剩一个活人，
## 或者场上只剩两个活人。开局就一家一人的（内奸、四人局的独反贼、大乱斗的每一位）
## 不会因为「天生一个人」而响——那是规则给的位置，不是战友们一个接一个倒下。
func test_side_last_stand() -> void:
	var eng: GameEngine = engine_with(5, QUIET_HEROES)
	var by_role := {}
	for pid in eng.seat_order:
		var role: int = int((eng.players[str(pid)] as GameEngine.PlayerState).role)
		if not by_role.has(role):
			by_role[role] = []
		(by_role[role] as Array).append(str(pid))
	var lord := str(by_role[ENGINE.Role.LORD][0])
	var loyal := str(by_role[ENGINE.Role.LOYALIST][0])
	var rebels: Array = by_role[ENGINE.Role.REBEL]
	var renegade := str(by_role[ENGINE.Role.RENEGADE][0])

	check(eng.side_of(lord).size() == 2 and eng.side_of(lord).has(loyal),
			"身份局：主忠一家（%s）" % str(eng.side_of(lord)))
	check(eng.side_of(str(rebels[0])).has(str(rebels[1])), "身份局：反贼互相是同伴")
	check(not eng.side_of(str(rebels[0])).has(lord), "身份局：反贼名单里没有主公")
	check(eng.side_of(renegade).is_empty(), "身份局：内奸谁都不算一家")
	for pid in eng.seat_order:
		check(not eng.is_last_of_side(str(pid)), "开局 %s 不是绝境" % str(pid))
	check(not eng.last_stand_now(), "开局五个人：曲子不响")
	check(not bool(eng.get_game_state(lord).get("last_stand", true)), "开局的状态包不带绝境标记")

	_kill(eng, lord, loyal)
	check(eng.phase == ENGINE.GamePhase.PLAYING, "忠臣阵亡后对局继续")
	check(eng.is_last_of_side(lord), "忠臣倒下后主公成了孤家寡人")
	check(not eng.is_last_of_side(loyal), "阵亡的人不算绝境（他已不在桌上）")
	check(not eng.is_last_of_side(renegade), "内奸一个人不算这条线上的绝境")
	check(eng.last_stand_now(), "主忠这条线只剩一个活人 → 全场绝境")
	## 全场性：这不是某一位的私事，谁那份状态包读到的都是同一个布尔。
	for viewer in [lord, str(rebels[0]), renegade, loyal, ""]:
		var who: String = str(viewer) if str(viewer) != "" else "观战席"
		check(bool(eng.get_game_state(viewer).get("last_stand", false)),
				"发给 %s 的那份也写着绝境（全场一起换这首歌）" % who)

	_kill(eng, lord, str(rebels[0]))
	check(eng.is_last_of_side(str(rebels[1])), "反贼同伙倒下后剩那位算绝境")
	check(eng.is_last_of_side(lord), "反贼那边又倒一个，主忠这条线的绝境还挂着")
	check(eng.last_stand_now(), "还剩三个人，绝境不退")


## 四人身份局只发一个反贼：他天生一条线一个人，开局不该响，打到 1V1 才算。
func test_lone_seat_last_duel() -> void:
	var eng: GameEngine = engine_with(4, QUIET_HEROES)
	var by_role := {}
	for pid in eng.seat_order:
		var role: int = int((eng.players[str(pid)] as GameEngine.PlayerState).role)
		by_role[role] = str(pid)
	var lord := str(by_role[ENGINE.Role.LORD])
	var loyal := str(by_role[ENGINE.Role.LOYALIST])
	var rebel := str(by_role[ENGINE.Role.REBEL])
	var renegade := str(by_role[ENGINE.Role.RENEGADE])

	check(eng.side_of(rebel).size() == 1, "四人局的反贼就他一个：%s" % str(eng.side_of(rebel)))
	check(not eng.is_last_of_side(rebel) and not eng.is_last_of_side(renegade),
			"独反贼与内奸都不靠阵营这条上位")
	check(not eng.last_stand_now(), "四人局开局四个人：独反贼不算绝境")

	_kill(eng, lord, rebel)
	check(eng.phase == ENGINE.GamePhase.PLAYING, "反贼没了但主忠内还在")
	check(not eng.last_stand_now(), "反贼倒了还剩三个人，不响")

	_kill(eng, lord, loyal)
	check(eng._alive_ids().size() == 2, "主公与内奸进了最后一挑一")
	check(eng.last_stand_now(), "只剩两个活人：全场绝境")
	for viewer in [lord, renegade, rebel, ""]:
		var who: String = str(viewer) if str(viewer) != "" else "观战席"
		check(bool(eng.get_game_state(viewer).get("last_stand", false)),
				"1V1 时 %s 那份也带着绝境（内奸和阵亡那一格都听到）" % who)


## 大乱斗压根没有阵营，全靠「只剩两个活人」这一条上位。
func test_brawl_last_duel() -> void:
	var brawl: GameEngine = engine_with(4, [], true)
	var ids: Array[String] = []
	for pid in brawl.seat_order:
		ids.append(str(pid))
		check(brawl.side_of(str(pid)).is_empty(), "大乱斗没有阵营：%s" % str(pid))
		check(not brawl.is_last_of_side(str(pid)), "大乱斗没人算阵营独苗：%s" % str(pid))
	check(not brawl.last_stand_now(), "四人乱斗开局不响")

	_kill(brawl, ids[0], ids[1])
	check(not brawl.last_stand_now(), "乱斗剩三人还不算绝境")
	_kill(brawl, ids[0], ids[2])
	check(brawl._alive_ids().size() == 2, "乱斗打到只剩两个活人")
	check(brawl.last_stand_now(), "乱斗的 1V1：绝境曲起")
	for viewer in [ids[0], ids[3], ""]:
		var who: String = str(viewer) if str(viewer) != "" else "观战席"
		check(bool(brawl.get_game_state(viewer).get("last_stand", false)),
				"乱斗 1V1 时 %s 那份也是 true（活着的两位加观战一起听）" % who)


## 把目标直接打到 0 血并拒绝所有桃：阵营用例只关心「这个人还在不在桌上」。
func _kill(eng: GameEngine, source: String, target: String) -> void:
	var tp: GameEngine.PlayerState = eng.players[target]
	eng._deal_damage(eng.players[source] as GameEngine.PlayerState, tp, tp.hp, {})
	clear_peach(eng)


## #106 的先手规矩：身份局主公先动，明牌 2V2 两家主公先动，谜底与大乱斗不偏袒谁。
## 这里刻意不用 engine_with()——那个夹具为了牌面规则用例把座位钉死了。
func test_seating_rules() -> void:
	var id_eng := raw_engine(5)
	check(id_eng.start_game(), "身份局开局")
	check(not id_eng.brawl_mode and not id_eng.team_mode, "5 人局是身份局")
	check(id_eng.current_player_id == id_eng.lord_player_id,
			"身份局由主公先动手（先手 %s / 主公 %s）"
			% [id_eng.current_player_id, id_eng.lord_player_id])

	var order_ok := true
	var parity_ok := true
	for run in 12:
		var open_eng := raw_engine(4)
		if not open_eng.start_game({}, false, {}, true, true):
			_fails.append("明牌 2V2 第 %d 局开局失败" % run)
			break
		var roles: Array[int] = []
		for i in open_eng.seat_order.size():
			var pid := str(open_eng.seat_order[i])
			roles.append(int((open_eng.players[pid] as GameEngine.PlayerState).role))
			if int(open_eng.teams[pid]) != i % 2:
				parity_ok = false
		var want: Array[int] = [ENGINE.Role.LORD, ENGINE.Role.LORD,
				ENGINE.Role.LOYALIST, ENGINE.Role.LOYALIST]
		if roles != want:
			order_ok = false
			_fails.append("明牌出牌顺序不是主→主→忠→忠：%s" % str(roles))
			break
	check(order_ok, "明牌 2V2 固定两主先动、忠臣垫后（12 局）")
	check(parity_ok, "明牌重排座位后仍然隔位同队")

	## 谜底与大乱斗的先手来自洗牌：连着开 20 局只出现一种排法，就是没洗。
	for cfg in [[true, false, "2V2 谜底"], [false, true, "大乱斗"]]:
		var team_it: bool = bool(cfg[0])
		var brawl_it: bool = bool(cfg[1])
		var seen := {}
		for run in 20:
			var eng := raw_engine(4)
			if not eng.start_game({}, brawl_it, {}, team_it, false):
				_fails.append("%s 第 %d 局开局失败" % [str(cfg[2]), run])
				break
			seen[str(eng.seat_order)] = true
		check(seen.size() > 1, "%s 的座位洗过（20 局 %d 种排法）" % [str(cfg[2]), seen.size()])


## 点名的武将必须真的落到自己头上。座位洗过之后，排在前头的座位是随机补牌的，
## 有概率正好把后面那位点名要的那张补走——玩家选了大乔却拿到赵云，界面还不吭声。
## 3 人桌会被自动判成大乱斗（BRAWL_MAX_PLAYERS），正是最容易踩到的那一档。
func test_hero_pinning() -> void:
	var bad := 0
	var detail := ""
	for run in 80:
		for seats in [3, 5, 8]:
			var eng := raw_engine(seats)
			eng.start_game({"p0": "大乔"}, seats >= 8)
			var names: Array[String] = []
			for pid in eng.seat_order:
				var h := String(eng.get_player(pid).hero_name)
				if h == "" or names.has(h):
					bad += 1
					if detail == "":
						detail = "第 %d 局 %d 人桌重名或空将：%s" % [run, seats, str(names)]
				names.append(h)
			if String(eng.get_player("p0").hero_name) != "大乔":
				bad += 1
				if detail == "":
					detail = "第 %d 局 %d 人桌的点名被抢走：%s" % [
							run, seats, String(eng.get_player("p0").hero_name)]
	check(bad == 0, "240 局里点名的武将没被抢走、一桌也不重名（%s）" % detail)

	## 两个人点同一个将：保留两个选择。
	var dup := raw_engine(4)
	dup.start_game({"p0": "大乔", "p1": "大乔"})
	var dup_names: Array[String] = []
	for pid in dup.seat_order:
		dup_names.append(String(dup.get_player(pid).hero_name))
	check(dup_names.count("大乔") == 2, "两位玩家都可以点名大乔：%s" % str(dup_names))
	## 名字不在将池里（手改存档、旧版本将名）也不许开空将。
	var ghost := raw_engine(3)
	ghost.start_game({"p0": "不存在的人"})
	check(String(ghost.get_player("p0").hero_name) != "", "点名错名字时退回随机而不是空将")



## 未经夹具整理的裸引擎：座位就是加入顺序 p0..p{n-1}，开局怎么洗由引擎说了算。
func raw_engine(n: int) -> GameEngine:
	var eng: GameEngine = ENGINE.new()
	for i in n:
		eng.add_player("p%d" % i, "玩家%d" % i)
	return eng


func test_attack_dodge_and_hit() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var cur := eng.current_player_id
	var tgt := "p1"
	var before: int = eng.players[tgt].hp
	give_card(eng, cur, mk_card(900, 0, 0, "肘"))
	## 手里有闪，这一问才挂得住；没闪的那一路由后面的用例专门盯。
	give_card(eng, tgt, mk_card(909, 0, 1, "闪", 1, 2))
	var r: Dictionary = eng.play_card(cur, 900, [tgt])
	check(bool(r["success"]), "使用肘：%s" % str(r["message"]))
	check(eng._pending_type() == "await_dodge", "await_dodge 挂起")
	var r2: Dictionary = eng.respond_dodge(tgt, -1)
	check(bool(r2["success"]), "respond_dodge 跳过")
	check(eng.players[tgt].hp == before - 1, "肘命中掉血")
	check(eng._pending_type() == "await_play", "回到 await_play")
	# 每回合限一次【肘】（非张飞无连弩）
	give_card(eng, cur, mk_card(901, 0, 0, "肘"))
	check(not bool(eng.play_card(cur, 901, [tgt])["success"]), "每回合限一肘")
	## 手里一张闪都没有：不弹这一问，直接把这一下结算完。
	set_turn(eng, cur)
	clear_hand(eng, tgt)
	var no_dodge_hp: int = eng.players[tgt].hp
	give_card(eng, cur, mk_card(903, 0, 0, "肘"))
	check(bool(eng.play_card(cur, 903, [tgt])["success"]), "对没闪的人照样能出肘")
	check(eng._pending_type() != "await_dodge", "没闪可打不挂【闪】窗口")
	check(eng.players[tgt].hp == no_dodge_hp - 1, "没被问也照样挨这一下")
	# 闪避路径（选相邻目标，避免距离限制）
	var tgt2 := "p3"
	var before2: int = eng.players[tgt2].hp
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(902, 0, 0, "肘"))
	give_card(eng, tgt2, mk_card(910, 0, 1, "闪", 1, 2))
	check(bool(eng.play_card(cur, 902, [tgt2])["success"]), "再次使用肘")
	var r4: Dictionary = eng.respond_dodge(tgt2, 910)
	check(bool(r4["success"]) and eng.players[tgt2].hp == before2, "闪抵消肘")
	var found := false
	for c in eng.discard_pile:
		if int(c.get("card_id", -1)) == 910:
			found = true
	check(found, "闪进入弃牌堆")


func test_armor_and_distance() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var cur := eng.current_player_id  # p0
	var tgt := "p1"
	# 仁王盾挡黑肘
	(eng.players[tgt]).equipment["armor"] = mk_card(920, 2, 1, "仁王盾", 2, 3)
	give_card(eng, cur, mk_card(930, 0, 0, "肘", 0, 9))
	check(not bool(eng.play_card(cur, 930, [tgt])["success"]), "仁王盾挡黑肘")
	# 藤甲挡普通肘
	(eng.players[tgt]).equipment["armor"] = mk_card(921, 2, 1, "藤甲", 0, 4)
	give_card(eng, cur, mk_card(931, 0, 0, "肘", 1, 7))
	check(not bool(eng.play_card(cur, 931, [tgt])["success"]), "藤甲挡普通肘")
	(eng.players[tgt]).equipment["armor"] = {}
	# 马匹距离
	var a: GameEngine.PlayerState = eng.players["p0"]
	var b: GameEngine.PlayerState = eng.players["p2"]
	var d0: int = a.distance_to("p2", eng.seat_order, eng.players)
	b.equipment["horse_plus"] = mk_card(940, 2, 2, "绝影", 2, 5)
	check(a.distance_to("p2", eng.seat_order, eng.players) == d0 + 1, "+1 马增加距离")
	b.equipment["horse_plus"] = {}
	a.equipment["horse_minus"] = mk_card(941, 2, 3, "赤兔", 1, 5)
	check(a.distance_to("p2", eng.seat_order, eng.players) == d0 - 1, "-1 马减少距离")
	a.equipment["horse_minus"] = {}
	# 距离超出攻击范围不能使用肘（4 人局座位 +2 距离为 2）
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(950, 0, 0, "肘"))
	check(not bool(eng.play_card(cur, 950, ["p2"])["success"]), "超出攻击范围不能用肘")
	# 武器扩大范围后可以
	set_turn(eng, cur)
	(eng.players[cur]).equipment["weapon"] = mk_card(951, 2, 0, "青龙偃月刀", 0, 5, 3)
	give_card(eng, cur, mk_card(952, 0, 0, "肘"))
	check(bool(eng.play_card(cur, 952, ["p2"])["success"]), "武器范围内可用肘")
	if eng._pending_type() == "await_dodge":
		eng.respond_dodge("p2", -1)
		clear_peach(eng)


func test_duel_and_nullify() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var cur := eng.current_player_id
	var tgt := "p1"
	var tgt_hp: int = eng.players[tgt].hp
	var cur_hp: int = eng.players[cur].hp
	## 询问链只问手里真有无懈的人：先把各家清空、只给 tgt 塞一张，
	## 被问到的就固定是 tgt（开局手牌随机，不然这条链可能压根不开）。
	for pid in eng.seat_order:
		clear_hand(eng, pid)
	give_card(eng, tgt, mk_card(961, 1, 8, "烦死了", 0, 10))
	give_card(eng, cur, mk_card(960, 1, 0, "垫脚", 0, 7))
	check(bool(eng.play_card(cur, 960, [tgt])["success"]), "使用垫脚")
	check(eng._pending_type() == "await_nullify", "垫脚触发无懈询问")
	var savior := head_pid(eng)
	check(savior == tgt, "无懈询问只问到手里有无懈的人")
	check(bool(eng.respond_nullify(savior, true, 961)["success"]), "打出烦死了")
	clear_nullify(eng)
	check(eng.players[tgt].hp == tgt_hp and eng.players[cur].hp == cur_hp, "垫脚被抵消无人受伤")
	check(eng._pending_type() == "await_play", "抵消后回到出牌")
	# 正常垫脚：被垫脚者先出肘 -> 互换 -> 发起者不出 -> 发起者受伤
	set_turn(eng, cur)
	var th: int = eng.players[tgt].hp
	give_card(eng, tgt, mk_card(965, 0, 0, "肘"))	## 出得了肘才被问，否则当场判负
	give_card(eng, cur, mk_card(964, 0, 0, "肘"))	## 互换回来后发起者也拿得出一张，才轮得到他主动「不出」
	give_card(eng, cur, mk_card(962, 1, 0, "垫脚", 0, 7))
	check(bool(eng.play_card(cur, 962, [tgt])["success"]), "再次垫脚")
	clear_nullify(eng)
	check(eng._pending_type() == "await_duel", "进入 await_duel")
	check(str(eng.pending_action["current"]) == tgt, "被垫脚者先响应")
	give_card(eng, tgt, mk_card(963, 0, 0, "肘"))
	check(bool(eng.respond_duel(tgt, 963)["success"]), "垫脚出肘")
	check(str(eng.pending_action["current"]) == cur, "垫脚先手互换")
	var ch0: int = eng.players[cur].hp
	check(bool(eng.respond_duel(cur, -1)["success"]), "垫脚不出肘")
	check(eng.players[cur].hp == ch0 - 1, "垫脚失败方受伤")
	clear_peach(eng)
	check(eng._pending_type() == "await_play" or eng.phase == ENGINE.GamePhase.FINISHED, "垫脚结束回出牌")
	check(eng.players[tgt].hp == th, "垫脚中出肘者不掉血")

	## 互换成「一方手里一张肘都没有」时，这一问不该挂着等那一次注定的点击。
	set_turn(eng, cur)
	for pid in eng.seat_order:
		clear_hand(eng, pid)
	var lose_hp: int = eng.players[tgt].hp
	give_card(eng, cur, mk_card(966, 1, 0, "垫脚", 0, 7))
	check(bool(eng.play_card(cur, 966, [tgt])["success"]), "对空手的他垫脚")
	clear_nullify(eng)
	check(eng._pending_type() != "await_duel", "出不了肘的一方不被挂着问")
	check(eng.players[tgt].hp == lose_hp - 1, "出不了肘直接判负掉血")


func test_barbarian_and_rattan() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var cur := eng.current_player_id
	var hp_map := {}
	for pid in eng.seat_order:
		hp_map[pid] = eng.players[pid].hp
	(eng.players["p2"]).equipment["armor"] = mk_card(970, 2, 1, "藤甲", 0, 4)
	## 起手牌是随发的：清干净再只给 p1 留一张肘，
	## 「出不了肘的人不再被问」才不会把整条响应链当场跑完，断言才有观察点。
	for pid in eng.seat_order:
		if pid != cur:
			clear_hand(eng, pid)
	give_card(eng, "p1", mk_card(973, 0, 0, "肘"))
	give_card(eng, cur, mk_card(971, 1, 1, "跑操", 0, 10))
	check(bool(eng.play_card(cur, 971, [])["success"]), "使用跑操")
	clear_nullify(eng)
	check(eng._pending_type() == "await_aoe", "进入 await_aoe")
	var guard := 0
	var p2_was_asked := false
	while eng._pending_type() == "await_aoe" and guard < 20:
		guard += 1
		var pid := head_pid(eng)
		if pid == "":
			break
		if pid == "p2":
			p2_was_asked = true
		check(bool(eng.respond_aoe(pid, -1)["success"]), "aoe 响应 %s" % pid)
		clear_nullify(eng)
		clear_peach(eng)
	check(not p2_was_asked, "藤甲未被询问（免疫）")
	check(eng.players["p2"].hp == int(hp_map["p2"]), "藤甲免疫跑操")
	for pid in eng.seat_order:
		if pid != cur and pid != "p2" and eng.players[pid].is_alive:
			check(eng.players[pid].hp == int(hp_map[pid]) - 1, "%s 受跑操伤害" % pid)
	check(eng.players[cur].hp == int(hp_map[cur]), "使用者不受自己的跑操影响")


func test_peach_and_dying() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var v: GameEngine.PlayerState = eng.players["p3"]
	v.hp = 1
	clear_hand(eng, "p3")
	## 濒死者手里有【大台北】才轮得到他自救：先给他备一张，问句才从他自己开始。
	give_card(eng, "p3", mk_card(981, 0, 2, "大台北", 1, 3))
	set_turn(eng, "p2")
	give_card(eng, "p2", mk_card(980, 0, 0, "肘"))
	check(bool(eng.play_card("p2", 980, ["p3"])["success"]), "肘 p3")
	## p3 手里被清空过，一张闪都掏不出来：这一问不该挂着等他点，
	## 引擎当场替他答完，直接把这一下结算到濒死。
	check(eng._pending_type() != "await_dodge", "p3 没闪可打：不挂【闪】窗口")
	check(eng._pending_type() == "await_peach", "进入濒死求大台北")
	check(v.is_dying, "is_dying 标记")
	check(str(head_pid(eng)) == "p3", "濒死者先在队首自救")
	# p3 自己出大台北自救
	check(bool(eng.respond_peach("p3", true, 981)["success"]), "自救出大台北")
	check(v.is_alive and not v.is_dying, "p3 获救")
	check(v.hp == 1, "大台北回 1 血")
	check(eng._pending_type() == "await_play", "求大台北后回出牌")

	# 他人出大台北救人：先把全桌手牌清干净，再只给濒死者和一位帮手各塞一张，
	# 这样询问链里有谁、什么顺序才是写死的，不靠牌堆运气。
	for pid in eng.seat_order:
		clear_hand(eng, str(pid))
	var v2: GameEngine.PlayerState = eng.players["p1"]
	v2.hp = 1
	set_turn(eng, "p2")
	give_card(eng, "p1", mk_card(984, 0, 2, "大台北", 1, 3))
	give_card(eng, "p0", mk_card(983, 0, 2, "大台北", 1, 3))
	give_card(eng, "p2", mk_card(982, 0, 0, "肘"))
	check(bool(eng.play_card("p2", 982, ["p1"])["success"]), "肘 p1")
	check(eng._pending_type() == "await_peach", "p1 濒死")
	var askq: Array = eng.pending_action.get("ask_queue", [])
	check(askq.size() == 2, "只问手里真有大台北的两位")
	check(str(askq[0]) == "p1" and str(askq[1]) == "p0", "询问顺序：先自救再按座位")
	check(bool(eng.respond_peach("p1", false)["success"]), "p1 放弃自救")
	check(str(head_pid(eng)) == "p0", "放弃自救后问到 p0")
	check(bool(eng.respond_peach("p0", true, 983)["success"]), "他人出大台北")
	check(v2.is_alive, "p1 被救活")

	## 全桌一张大台北都没有：没什么可问的，当场阵亡，
	## 不挂一道谁都答不了的问句让全桌干等。
	for pid2 in eng.seat_order:
		clear_hand(eng, str(pid2))
	var v3: GameEngine.PlayerState = eng.players["p3"]
	v3.hp = 1
	set_turn(eng, "p0")
	give_card(eng, "p0", mk_card(986, 0, 0, "肘"))
	check(bool(eng.play_card("p0", 986, ["p3"])["success"]), "肘 p3（全桌无大台北）")
	check(eng._pending_type() != "await_peach", "无人救得起：不挂求大台北问句")
	check(not v3.is_alive, "p3 当场阵亡")


func test_death_and_rebel_win() -> void:
	var eng: GameEngine = engine_with(5, ["刘备", "刘备", "刘备", "刘备", "刘备"])
	var rebel := ""
	var lord := eng.lord_player_id
	for pid in eng.role_distribution:
		if int(eng.role_distribution[pid]) == ENGINE.Role.REBEL:
			rebel = str(pid)
			break
	check(rebel != "", "存在反贼")
	var cur := eng.current_player_id
	if cur == rebel:
		for pid in eng.seat_order:
			if pid != rebel and pid != lord:
				set_turn(eng, str(pid))
				cur = str(pid)
				break
	# 保证距离：给攻击者范围 5 的武器
	(eng.players[cur]).equipment["weapon"] = mk_card(988, 2, 0, "麒麟弓", 1, 5, 5)
	(eng.players[rebel]).equipment["weapon"] = {}
	clear_hand(eng, rebel)
	(eng.players[rebel]).hp = 1
	var killer_before: int = eng.players[cur].hand_cards.size()
	give_card(eng, cur, mk_card(990, 0, 0, "肘"))
	var pr: Dictionary = eng.play_card(cur, 990, [rebel])
	check(bool(pr["success"]), "肘反贼：%s" % str(pr["message"]))
	if bool(pr["success"]):
		eng.respond_dodge(rebel, -1)
		clear_peach(eng)
		check(not eng.players[rebel].is_alive, "反贼阵亡（无人救）")
		if cur != rebel:
			check(eng.players[cur].hand_cards.size() >= killer_before + 2, "肘反贼摸三张")
	# 肘主公 -> 仍有存活反贼 -> 反贼胜
	var cur2 := eng.current_player_id
	var killer2: GameEngine.PlayerState = eng.players[cur2]
	if str(cur2) == str(lord) or not killer2.is_alive:
		for pid in eng.seat_order:
			var cand: GameEngine.PlayerState = eng.players[pid]
			if str(pid) != lord and cand.is_alive:
				cur2 = str(pid)
				killer2 = cand
				break
	set_turn(eng, cur2)
	killer2.equipment["weapon"] = mk_card(994, 2, 0, "麒麟弓", 1, 5, 5)
	clear_hand(eng, lord)
	(eng.players[lord]).hp = 1
	give_card(eng, cur2, mk_card(995, 0, 0, "肘"))
	var pr2: Dictionary = eng.play_card(cur2, 995, [lord])
	check(bool(pr2["success"]), "肘主公：%s" % str(pr2["message"]))
	if bool(pr2["success"]):
		eng.respond_dodge(lord, -1)
		clear_peach(eng)
	check(not eng.players[lord].is_alive, "主公阵亡")
	check(eng.phase == ENGINE.GamePhase.FINISHED, "游戏结束")
	check(eng.winner_team == "反贼", "反贼获胜（%s）" % eng.winner_team)
	var state: Dictionary = eng.get_game_state("")
	check(str(state["winner_team"]) == "反贼", "状态包含胜者信息")
	# 身份在结束后全部公开
	var revealed := true
	for info in state["players"]:
		if str(info["role"]) in ["主公", "忠臣", "反贼", "内奸"]:
			continue
		revealed = false
	check(revealed, "终局身份全部公开")


func test_steal_discard_equip() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var cur := eng.current_player_id
	var tgt := "p1"
	give_card(eng, tgt, mk_card(1000, 0, 2, "大台北", 1, 3))
	var tgt_n: int = eng.players[tgt].hand_cards.size()
	# 小测
	give_card(eng, cur, mk_card(1001, 1, 4, "小测", 0, 3))
	check(bool(eng.play_card(cur, 1001, [tgt])["success"]), "使用拆")
	clear_nullify(eng)
	check(eng._pending_type() == "await_pick_card", "进入选牌")
	check(bool(eng.respond_pick_card(cur, -1)["success"]), "随机拆牌")
	check(eng.players[tgt].hand_cards.size() == tgt_n - 1, "拆后目标少一张")
	# 融侨楼废墟
	set_turn(eng, cur)
	var tgt2 := "p3" if str(cur) == "p0" else "p1"
	give_card(eng, cur, mk_card(1002, 1, 5, "融侨楼废墟", 0, 5))
	var rr: Dictionary = eng.play_card(cur, 1002, [tgt2])
	check(bool(rr["success"]), "使用牵：%s" % str(rr["message"]))
	if bool(rr["success"]):
		clear_nullify(eng)
		var un: int = eng.players[cur].hand_cards.size()
		var tn: int = eng.players[tgt2].hand_cards.size()
		check(bool(eng.respond_pick_card(cur, -1)["success"]), "选牌获得")
		check(eng.players[cur].hand_cards.size() == un + 1, "牵羊使使用者多一张")
		check(eng.players[tgt2].hand_cards.size() == tn - 1, "牵羊使目标少一张")
	# 装备
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(1003, 2, 0, "诸葛连弩", 2, 2, 1))
	var er: Dictionary = eng.play_card(cur, 1003, [])
	check(bool(er["success"]), "装备武器")
	check(str((eng.players[cur]).equipment["weapon"].get("name", "")) == "诸葛连弩", "武器进入装备栏")
	# 烦死了不能主动使用 / 闪不能主动使用 / 满血大台北失败
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(1004, 1, 8, "烦死了", 0, 10))
	check(not bool(eng.play_card(cur, 1004, [cur])["success"]), "无懈不能主动使用")
	give_card(eng, cur, mk_card(1006, 0, 1, "闪", 1, 2))
	check(not bool(eng.play_card(cur, 1006, [cur])["success"]), "闪不能主动使用")
	var full: GameEngine.PlayerState = eng.players[cur]
	full.hp = full.max_hp
	give_card(eng, cur, mk_card(1005, 0, 2, "大台北", 1, 3))
	check(not bool(eng.play_card(cur, 1005, [])["success"]), "满血不能吃大台北")
	# 受伤后可以吃大台北
	set_turn(eng, cur)
	full.hp = full.max_hp - 1
	give_card(eng, cur, mk_card(1007, 0, 2, "大台北", 1, 3))
	check(bool(eng.play_card(cur, 1007, [])["success"]), "受伤可以吃大台北")
	check(full.hp == full.max_hp, "大台北回复体力")


func test_borrow_sword() -> void:
	## 借刀杀人的主链：问持有者 → 出肘要给受害者留【闪】窗口 / 不出则武器易主。
	## 手里出不了肘的持有者不会被问，所以每个「要问他」的分支都先塞一张肘。
	var eng := _borrow_stage(1010)
	give_card(eng, "p1", mk_card(1019, 0, 0, "肘", 0, 9))
	var rr: Dictionary = eng.play_card("p0", 1011, ["p1", "p2"])
	check(bool(rr["success"]), "使用借刀杀人：%s" % str(rr["message"]))
	clear_nullify(eng)
	check(eng._pending_type() == "await_borrow_sword", "进入 await_borrow_sword")
	var pa: Dictionary = eng.pending_action
	check(str(pa.get("player", "")) == "p1" and str(pa.get("victim", "")) == "p2"
			and str(pa.get("borrower", "")) == "p0", "payload 带齐三方（player/victim/borrower）")
	var un: int = eng.players["p0"].hand_cards.size()
	var vhp: int = eng.players["p2"].hp
	var br: Dictionary = eng.respond_borrow_sword("p1", -1)
	check(bool(br["success"]), "借刀交武器")
	check((eng.players["p1"]).equipment["weapon"].is_empty(), "武器离开持有者")
	check(eng.players["p0"].hand_cards.size() == un + 1, "武器进入借刀者手牌")
	check(not _discard_ids(eng).has(1010), "交出的武器不同时掉进弃牌堆")
	check(eng.players["p2"].hp == vhp, "不出肘则无人受伤")
	check(eng._pending_type() == "await_play"
			and str(eng.pending_action.get("player", "")) == "p0", "交完武器回到借刀者出牌窗口")
	clear_peach(eng)

	## 出肘路径：这张【肘】和正常出的一模一样，受害者有【闪】就得给他闪掉的机会
	set_turn(eng, "p0")
	(eng.players["p1"]).equipment["weapon"] = mk_card(1012, 2, 0, "测试剑", 0, 6, 3)
	give_card(eng, "p1", mk_card(1014, 0, 0, "肘", 0, 9))
	give_card(eng, "p0", mk_card(1013, 1, 7, "借刀杀人", 3, 8))
	var rr2: Dictionary = eng.play_card("p0", 1013, ["p1", "p2"])
	check(bool(rr2["success"]), "再次借刀")
	clear_nullify(eng)
	check(eng._pending_type() == "await_borrow_sword", "第二次也问到持有者")
	give_card(eng, "p2", mk_card(1015, 0, 1, "闪", 1, 3))
	var vhp2: int = eng.players["p2"].hp
	var used2: int = (eng.players["p1"] as GameEngine.PlayerState).attack_used
	var br2: Dictionary = eng.respond_borrow_sword("p1", 1014)
	check(bool(br2["success"]), "借刀出肘：%s" % str(br2["message"]))
	check(eng._pending_type() == "await_dodge", "借出来的【肘】留给受害者【闪】窗口")
	var pa2: Dictionary = eng.pending_action
	check(str(pa2.get("target", "")) == "p2" and str(pa2.get("attacker", "")) == "p1",
			"闪避窗口问受害者，伤害算持有者的")
	check((eng.players["p1"] as GameEngine.PlayerState).attack_used == used2,
			"借来的【肘】不占持有者本回合的出肘次数")
	var dr: Dictionary = eng.respond_dodge("p2", 1015)
	check(bool(dr["success"]), "受害者打出【闪】：%s" % str(dr["message"]))
	check(eng.players["p2"].hp == vhp2, "闪掉：受害者不掉血")
	check(not (eng.players["p1"]).equipment["weapon"].is_empty(), "出了肘：武器留在持有者身上")
	check(_discard_ids(eng).has(1014), "那张【肘】进了弃牌堆")
	check(eng._pending_type() == "await_play"
			and str(eng.pending_action.get("player", "")) == "p0", "结算交还给借刀者")

	## 手里没闪：【闪】窗口同样不挂，这一下当场结算完
	set_turn(eng, "p0")
	(eng.players["p1"]).equipment["weapon"] = mk_card(1016, 2, 0, "测试剑", 0, 6, 3)
	give_card(eng, "p0", mk_card(1017, 1, 7, "借刀杀人", 3, 8))
	give_card(eng, "p1", mk_card(1018, 0, 0, "肘", 0, 9))
	eng.play_card("p0", 1017, ["p1", "p2"])
	clear_nullify(eng)
	var vhp3: int = eng.players["p2"].hp
	var pr: Dictionary = eng.respond_borrow_sword("p1", 1018)
	check(bool(pr["success"]), "受害者没闪时不再挂窗口：%s" % str(pr["message"]))
	check(eng._pending_type() != "await_dodge", "受害者没闪可打：不开【闪】这一问")
	check(eng.players["p2"].hp == vhp3 - 1, "借刀出肘命中受害者")
	check(not (eng.players["p1"]).equipment["weapon"].is_empty(), "刀借出去了就不还：武器不被夺")
	clear_peach(eng)


func test_borrow_sword_holder_without_attack() -> void:
	## 持有者一张肘都掏不出来：这一问只有「交出武器」一个答案，cast 当场替他答完。
	var eng := _borrow_stage(1400)
	check(bool(eng.play_card("p0", 1401, ["p1", "p2"])["success"]), "空手持有者照样能被借刀")
	clear_nullify(eng)
	check(eng._pending_type() != "await_borrow_sword", "出不了肘的持有者不被挂着问")
	check((eng.players["p1"]).equipment["weapon"].is_empty(), "没得选：武器当场离开装备区")
	check(_hand_ids(eng, "p0").has(1400), "没得选：武器当场进借刀者手牌")
	check(not _discard_ids(eng).has(1400), "没得选：易主的武器不落进弃牌堆")


func test_borrow_sword_armor() -> void:
	## 借出来的【肘】要照常过防具特效：仁王盾挡黑肘、八卦阵判定挡刀，
	## 但牌是真的打出去了，武器就此安全（不许拿一张废牌替人抢刀）。
	## 这两路受害者手里都没闪，【闪】窗口不再挂出来——跳过的是点击，不是防具结算。
	var eng := _borrow_stage(1200)
	(eng.players["p2"] as GameEngine.PlayerState).equipment["armor"] = mk_card(1202, 2, 1, "仁王盾", 1, 2)
	give_card(eng, "p1", mk_card(1203, 0, 0, "肘", 0, 9))
	eng.play_card("p0", 1201, ["p1", "p2"])
	clear_nullify(eng)
	var vhp: int = eng.players["p2"].hp
	var dr: Dictionary = eng.respond_borrow_sword("p1", 1203)
	check(bool(dr["success"]), "黑肘撞【仁王盾】照常走完结算：%s" % str(dr["message"]))
	check(eng._pending_type() != "await_dodge", "没闪可打：不挂【闪】窗口")
	check(eng.players["p2"].hp == vhp, "【仁王盾】挡下借来的这一刀")
	check(_discard_ids(eng).has(1203), "被挡下的【肘】照样进弃牌堆")
	check(not (eng.players["p1"]).equipment["weapon"].is_empty(), "肘已经用过：武器不被夺")

	## 八卦阵：判定牌看牌堆顶，钉一张红的上去就必然抵消
	var eng2 := _borrow_stage(1210)
	(eng2.players["p2"] as GameEngine.PlayerState).equipment["armor"] = mk_card(1212, 2, 1, "八卦阵", 0, 2)
	eng2.deck.insert(0, mk_card(1213, 0, 1, "闪", 1, 3))
	give_card(eng2, "p1", mk_card(1214, 0, 0, "肘", 0, 9))
	eng2.play_card("p0", 1211, ["p1", "p2"])
	clear_nullify(eng2)
	var vhp2: int = eng2.players["p2"].hp
	var logs0: int = eng2.game_log.size()
	var br: Dictionary = eng2.respond_borrow_sword("p1", 1214)
	check(bool(br["success"]), "持【八卦阵】者也照样能吃这一刀")
	check(eng2._pending_type() != "await_dodge", "八卦阵判定红色：不用再出闪")
	check(eng2.players["p2"].hp == vhp2, "判定红色：借来的【肘】被【八卦阵】挡下")
	check(not (eng2.players["p1"]).equipment["weapon"].is_empty(), "挡下了也不交武器")
	## 判定这一道手续不能被「没人被问」省掉：八卦阵在装备区，不在手牌里。
	var judged := false
	for ln in eng2.game_log.slice(logs0, eng2.game_log.size()):
		if str(ln).contains("八卦阵") and str(ln).contains("判定"):
			judged = true
	check(judged, "没被问到的这位照样翻了八卦阵的判定")


func test_borrow_sword_corner_cases() -> void:
	## 借刀者阵亡：武器不能塞进死人手里，也不能凭空消失。
	## 持有者先拿一张肘把这一问问开，才有「挂着问、中途借刀者没了」这段时间差。
	var eng := _borrow_stage(1300)
	give_card(eng, "p1", mk_card(1302, 0, 0, "肘", 0, 9))
	eng.play_card("p0", 1301, ["p1", "p2"])
	clear_nullify(eng)
	(eng.players["p0"] as GameEngine.PlayerState).is_alive = false
	var br: Dictionary = eng.respond_borrow_sword("p1", -1)
	check(bool(br["success"]), "借刀者阵亡后拒绝出肘仍能结束这一问")
	check((eng.players["p1"]).equipment["weapon"].is_empty(), "武器照样离开装备区")
	check(_discard_ids(eng).has(1300), "没人能拿的武器进弃牌堆，不是凭空消失")
	check(not _hand_ids(eng, "p0").has(1300), "武器不塞进死人手里")

	## 【龙胆】：赵云手里只有闪也算答得出，这一问照旧要开
	var eng2 := _borrow_stage(1310, ["刘备", "赵云", "刘备", "刘备"])
	give_card(eng2, "p1", mk_card(1312, 0, 1, "闪", 1, 3))
	give_card(eng2, "p2", mk_card(1313, 0, 1, "闪", 1, 4))	## 有闪才挂得住后面的【闪】窗口
	eng2.play_card("p0", 1311, ["p1", "p2"])
	clear_nullify(eng2)
	var br2: Dictionary = eng2.respond_borrow_sword("p1", 1312)
	check(bool(br2["success"]), "赵云拿【闪】当【肘】响应借刀：%s" % str(br2["message"]))
	check(eng2._pending_type() == "await_dodge", "龙胆这一肘也走完闪避窗口")

	## 手里只有一张黑闪：武圣龙胆都沾不上，他一张肘都出不了——这一问压根不该开。
	var eng3 := _borrow_stage(1320)
	give_card(eng3, "p1", mk_card(1322, 0, 1, "闪", 0, 4))
	eng3.play_card("p0", 1321, ["p1", "p2"])
	clear_nullify(eng3)
	check(eng3._pending_type() != "await_borrow_sword", "只有黑闪的持有者不被挂着问")
	check((eng3.players["p1"]).equipment["weapon"].is_empty(), "出不了肘：武器当场易主")

	## 但递上来的牌合不合法仍然要驳：给他一张真肘把这一问问开，再塞一张黑闪。
	var eng4 := _borrow_stage(1330)
	give_card(eng4, "p1", mk_card(1332, 0, 0, "肘", 0, 9))
	give_card(eng4, "p1", mk_card(1333, 0, 1, "闪", 0, 4))
	eng4.play_card("p0", 1331, ["p1", "p2"])
	clear_nullify(eng4)
	var br4: Dictionary = eng4.respond_borrow_sword("p1", 1333)
	check(not bool(br4["success"]), "黑色【闪】：既非武圣也非龙胆，照旧驳回")
	check(eng4._pending_type() == "await_borrow_sword", "驳回不动手：还在问持有者")
	check(_hand_ids(eng4, "p1").has(1333), "被驳回的牌还在手里")


## 借刀专用舞台：p0 借刀、p1 持械（攻击范围 3）、p2 受害，四家手牌清空。
## 武将默认走「安静四人」：engine_with 会把重名的补成 QUIET_HEROES，不会有谁半路插 pending。
func _borrow_stage(base: int, heroes: Array = ["刘备", "刘备", "刘备", "刘备"]) -> GameEngine:
	var eng: GameEngine = engine_with(4, heroes, true)
	for pid in ["p0", "p1", "p2", "p3"]:
		clear_hand(eng, pid)
		(eng.players[pid] as GameEngine.PlayerState).equipment["weapon"] = {}
		(eng.players[pid] as GameEngine.PlayerState).equipment["armor"] = {}
	set_turn(eng, "p0")
	(eng.players["p1"] as GameEngine.PlayerState).equipment["weapon"] = \
			mk_card(base, 2, 0, "测试剑", 0, 6, 3)
	give_card(eng, "p0", mk_card(base + 1, 1, 7, "借刀杀人", 3, 8))
	return eng


func _discard_ids(eng: GameEngine) -> Array[int]:
	var out: Array[int] = []
	for c in eng.discard_pile:
		out.append(int(c.get("card_id", -1)))
	return out


func _hand_ids(eng: GameEngine, pid: String) -> Array[int]:
	var out: Array[int] = []
	for c in (eng.players[pid] as GameEngine.PlayerState).hand_cards:
		out.append(int(c.get("card_id", -1)))
	return out



func test_hero_skills() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "赵云", "关羽", "张飞"], true)
	check(eng.current_player_id == "p0", "首回合 p0")
	if eng.current_player_id == "p0":
		check(eng._pending_type() == "await_play", "回合开始没有强制询问，直接进到出牌")
	# 龙胆：赵云用肘当闪（直接构造 await_dodge）
	set_turn(eng, "p3")
	var k := mk_card(1112, 0, 0, "肘")
	eng.pending_action = {"type": "await_dodge", "target": "p1", "attacker": "p3", "card": k}
	var zy_before: int = eng.players["p1"].hp
	give_card(eng, "p1", mk_card(1113, 0, 0, "肘"))
	check(bool(eng.respond_dodge("p1", 1113)["success"]), "龙胆：肘当闪")
	check(eng.players["p1"].hp == zy_before, "龙胆闪避不掉血")
	# 武圣：关羽用红色大台北当肘
	set_turn(eng, "p2")
	give_card(eng, "p2", mk_card(1120, 0, 2, "大台北", 1, 3))
	var vhp: int = eng.players["p3"].hp
	var pr: Dictionary = eng.play_card("p2", 1120, ["p3"])
	check(bool(pr["success"]), "武圣：红桃当肘")
	if bool(pr["success"]):
		eng.respond_dodge("p3", -1)
		clear_peach(eng)
		check(eng.players["p3"].hp == vhp - 1, "武圣肘命中")
	# 咆哮：张飞一回合两肘
	set_turn(eng, "p3")
	var vic := "p2"
	var vic_hp0: int = eng.players[vic].hp
	give_card(eng, "p3", mk_card(1130, 0, 0, "肘"))
	check(bool(eng.play_card("p3", 1130, [vic])["success"]), "张飞第一肘")
	eng.respond_dodge(vic, -1)
	clear_peach(eng)
	set_turn(eng, "p3")
	give_card(eng, "p3", mk_card(1131, 0, 0, "肘"))
	check(bool(eng.play_card("p3", 1131, [vic])["success"]), "咆哮：不受每回合一肘限制")
	if eng._pending_type() == "await_dodge":
		eng.respond_dodge(vic, -1)
		clear_peach(eng)
	# 奸雄：曹操受到伤害后获得造成伤害的牌
	var eng2: GameEngine = engine_with(3, ["曹操", "刘备", "刘备"], true)
	set_turn(eng2, "p1")
	var caocao_died_card := mk_card(1140, 0, 0, "肘")
	## 把曹操的手牌清空：他掏不出【闪】，这一问由引擎当场代答，
	## 而这张肘那会儿还在出牌者手里——奸雄照样得把它捡走，且只能有一份。
	clear_hand(eng2, "p0")
	eng2.players["p1"].attack_used = 0
	give_card(eng2, "p1", caocao_died_card)
	eng2.play_card("p1", 1140, ["p0"])
	check(eng2._pending_type() != "await_dodge", "奸雄场景：没闪可打不挂窗口")
	clear_peach(eng2)
	var cc: GameEngine.PlayerState = eng2.players["p0"]
	if cc.is_alive:
		var has_kill := false
		for c in cc.hand_cards:
			if int(c.get("card_id", -1)) == 1140:
				has_kill = true
		check(has_kill, "奸雄：曹操获得肘")
		check(not _hand_ids(eng2, "p1").has(1140), "奸雄捡走的肘不在出牌者手里")
		check(not _discard_ids(eng2).has(1140), "奸雄捡走的肘不在弃牌堆")
	# 刚烈：夏侯惇受伤后触发判定（结果随机，验证两种之一发生）
	var eng3: GameEngine = engine_with(3, ["夏侯惇", "刘备", "刘备"], true)
	set_turn(eng3, "p1")
	var xiahou: GameEngine.PlayerState = eng3.players["p0"]
	var src: GameEngine.PlayerState = eng3.players["p1"]
	var src_hp0: int = src.hp
	for i in 6:
		give_card(eng3, "p1", mk_card(1150 + i, 0, 1, "闪", 1, 2 + i))
	var jd := mk_card(1160, 0, 0, "肘")
	give_card(eng3, "p1", jd)
	var xiahou_hp0: int = xiahou.hp
	# 判定牌为红桃 -> 刚烈无效，来源只失去被使用的那张肘
	eng3.deck.insert(0, mk_card(1170, 0, 1, "闪", 1, 5))
	var src_hand0: int = src.hand_cards.size()
	## 夏侯惇手里留一张【闪】，这一问才真的挂得出来（没闪的人不会被问）。
	clear_hand(eng3, "p0")
	give_card(eng3, "p0", mk_card(1169, 0, 1, "闪", 1, 7))
	eng3.play_card("p1", 1160, ["p0"])
	check(eng3._pending_type() == "await_dodge", "刚烈场景：手里有闪，照常进入 await_dodge")
	eng3.respond_dodge("p0", -1)
	clear_peach(eng3)
	check(xiahou.hp == xiahou_hp0 - 1, "刚烈前置：夏侯惇被肘命中")
	check(src.hand_cards.size() == src_hand0 - 1 and src.hp == src_hp0, "刚烈判定红桃：不生效")
	# 判定牌为黑桃 -> 来源弃两张手牌
	if xiahou.is_alive and src.is_alive:
		set_turn(eng3, "p1")
		give_card(eng3, "p1", mk_card(1161, 0, 0, "肘", 0, 9))
		var xiahou_hp1: int = xiahou.hp
		var src_hand1: int = src.hand_cards.size()
		eng3.deck.insert(0, mk_card(1171, 0, 0, "肘", 0, 4))
		eng3.play_card("p1", 1161, ["p0"])
		eng3.respond_dodge("p0", -1)
		clear_peach(eng3)
		if xiahou.is_alive:
			check(xiahou.hp == xiahou_hp1 - 1, "刚烈第二次：夏侯惇再次被肘命中")
			check(src.hand_cards.size() == src_hand1 - 3, "刚烈判定非红桃：来源弃两张（%d -> %d）" % [src_hand1, src.hand_cards.size()])
	# 苦肉：黄盖掉 1 血摸 2；再次苦肉至濒死触发求大台北
	var eng4: GameEngine = engine_with(3, ["黄盖", "刘备", "刘备"], true)
	var hg: GameEngine.PlayerState = eng4.players["p0"]
	hg.hp = 3
	var hn := hg.hand_cards.size()
	check(bool(eng4.use_skill("p0", "苦肉", {})["success"]), "苦肉")
	check(hg.hp == 2 and hg.hand_cards.size() == hn + 2, "苦肉扣血摸二")
	hg.hp = 1
	## 求大台北只问手里真有大台北的人：先给另一位备一张，这一问才挂得出来。
	give_card(eng4, "p1", mk_card(1203, 0, 2, "大台北", 1, 3))
	check(bool(eng4.use_skill("p0", "苦肉", {})["success"]), "苦肉濒死")
	check(eng4._pending_type() == "await_peach", "苦肉触发求大台北")
	clear_peach(eng4)
	# 制衡：孙权弃 N 摸 N，限一次
	var eng5: GameEngine = engine_with(3, ["孙权", "刘备", "刘备"], true)
	var sq: GameEngine.PlayerState = eng5.players["p0"]
	var ids: Array = []
	for c in sq.hand_cards.slice(0, 2):
		ids.append(int(c["card_id"]))
	var sq_before := sq.hand_cards.size()
	var zr: Dictionary = eng5.use_skill("p0", "制衡", {"cards": ids})
	check(bool(zr["success"]), "制衡成功")
	check(sq.hand_cards.size() == sq_before, "制衡弃 N 摸 N 后手牌数不变（%d）" % sq_before)
	var ids2: Array = []
	for c in sq.hand_cards.slice(0, 1):
		ids2.append(int(c["card_id"]))
	check(not bool(eng5.use_skill("p0", "制衡", {"cards": ids2})["success"]), "制衡每回合限一次")
	# 英姿：周瑜开局 4 + 3 手牌
	var eng6: GameEngine = engine_with(3, ["周瑜", "刘备", "刘备"], true)
	check(eng6.players["p0"].hand_cards.size() == 7, "英姿：回合开始手牌 4+3")
	# 克己：吕蒙未出肘跳过弃牌
	var eng7: GameEngine = engine_with(3, ["吕蒙", "刘备", "刘备"], true)
	var lm: GameEngine.PlayerState = eng7.players["p0"]
	for i in 4:
		give_card(eng7, "p0", mk_card(1200 + i, 0, 1, "闪", 1, 2 + i))
	check(lm.hand_cards.size() > lm.hand_limit(), "吕蒙手牌超上限")
	var lr: Dictionary = eng7.end_turn("p0")
	check(bool(lr["success"]) and str(lr["message"]).find("克己") != -1, "克己跳过弃牌：%s" % str(lr["message"]))
	check(eng7.current_player_id != "p0", "克己后已轮转")
	# 连营：陆逊最后一张手牌被拆后补一张
	var eng8: GameEngine = engine_with(3, ["陆逊", "刘备", "刘备"], true)
	var lx: GameEngine.PlayerState = eng8.players["p0"]
	lx.hand_cards = [mk_card(1210, 0, 1, "闪", 1, 2)]
	set_turn(eng8, "p1")
	give_card(eng8, "p1", mk_card(1211, 1, 4, "小测", 0, 3))
	check(bool(eng8.play_card("p1", 1211, ["p0"])["success"]), "拆陆逊最后一张")
	clear_nullify(eng8)
	eng8.respond_pick_card("p1", 1210)
	check(lx.is_alive and lx.hand_cards.size() == 1, "连营：失去最后手牌摸一张")


func test_turn_cycle_and_state() -> void:
	var eng: GameEngine = engine_with(5, ["刘备", "刘备", "刘备", "刘备", "刘备"])
	var cur := eng.current_player_id
	check(eng._pending_type() == "await_play", "开局出牌窗口")
	var p: GameEngine.PlayerState = eng.players[cur]
	# 灌手牌 -> end_turn -> 弃牌 -> 轮转
	while p.hand_cards.size() <= p.hand_limit():
		give_card(eng, cur, mk_card(2000 + p.hand_cards.size(), 0, 1, "闪", 1, 2))
	var r: Dictionary = eng.end_turn(cur)
	check(eng.turn_phase == ENGINE.TurnPhase.DISCARD, "进入弃牌阶段：%s" % str(r["message"]))
	while p.hand_cards.size() > p.hand_limit():
		var c = p.hand_cards[p.hand_cards.size() - 1]
		var rr: Dictionary = eng.discard_to_limit(cur, [int(c["card_id"])])
		if not bool(rr["success"]):
			check(false, "弃牌失败：%s" % str(rr["message"]))
			break
	check(eng.current_player_id != cur, "弃牌后回合轮转")
	check(eng.turn_phase in [ENGINE.TurnPhase.START, ENGINE.TurnPhase.PLAY, ENGINE.TurnPhase.JUDGE], "新一轮已开始（%d）" % eng.turn_phase)
	# 非当前玩家操作被拒
	var other := ""
	for pid in eng.seat_order:
		if str(pid) != eng.current_player_id:
			other = str(pid)
			break
	check(not bool(eng.end_turn(other)["success"]), "非回合玩家不能结束回合")
	# get_game_state 隐私与字段
	var state: Dictionary = eng.get_game_state(other)
	var hidden := true
	for info in state["players"]:
		if str(info["player_id"]) != other and info.has("hand_cards") and (info["hand_cards"] as Array).size() > 0:
			hidden = false
	check(hidden, "他人手牌不公开")
	check(state["players"].size() == 5, "5 名玩家状态")
	check(str(state["current_player_id"]) == eng.current_player_id, "current 字段正确")
	check(not state["deck_count"] is String and int(state["deck_count"]) >= 0, "deck_count 字段")
	var full_state: Dictionary = eng.get_game_state("")
	check((full_state["players"] as Array).size() == 5, "全量状态")
	check(full_state.has("pending_action") and full_state.has("game_log"), "状态包含 pending/log")
	check((full_state["game_log"] as Array).size() <= 30, "日志尾部裁剪")
	# 抽干牌堆触发洗牌
	var rounds := 0
	while rounds < 300:
		rounds += 1
		var drew = eng.draw_cards(eng.current_player_id, 5)
		if drew.is_empty() and eng.deck.is_empty() and eng.discard_pile.is_empty():
			break
	check(rounds < 300, "牌堆可循环（弃牌回收）")


func test_more_hero_skills() -> void:
	# 谦逊 + 奇袭（甘宁 / 陆逊）
	var eng: GameEngine = engine_with(4, ["甘宁", "陆逊", "刘备", "刘备"], true)
	set_turn(eng, "p0")
	give_card(eng, "p0", mk_card(1400, 1, 5, "融侨楼废墟", 0, 5))
	var rr: Dictionary = eng.play_card("p0", 1400, ["p1"])
	check(not bool(rr["success"]) and str(rr["message"]).find("谦逊") != -1, "谦逊挡顺手：%s" % str(rr["message"]))
	give_card(eng, "p1", mk_card(1401, 0, 2, "大台北", 1, 3))
	var p1_n: int = eng.players["p1"].hand_cards.size()
	give_card(eng, "p0", mk_card(1402, 0, 1, "闪", 2, 3))
	var rr2: Dictionary = eng.play_card("p0", 1402, ["p1"])
	check(bool(rr2["success"]), "奇袭：黑色闪当小测：%s" % str(rr2["message"]))
	clear_nullify(eng)
	if eng._pending_type() == "await_pick_card":
		check(bool(eng.respond_pick_card("p0", -1)["success"]), "奇袭选牌")
	var p1_after: int = eng.players["p1"].hand_cards.size()
	check(p1_after == p1_n - 1, "奇袭使目标少一张（%d -> %d）" % [p1_n, p1_after])

	# 反馈（司马懿）
	## 手里没闪就不会有「是否出闪」这一问（#119），肘会在 play_card 里一口气结算完，
	## 反馈也跟着走完——那时再取手牌数就已经是「之后」了。先塞一张闪把这一问钉住，
	## 断言才真的断的是「不闪 → 受伤 → 反馈」。
	var eng2: GameEngine = engine_with(3, ["司马懿", "刘备", "刘备"], true)
	set_turn(eng2, "p1")
	give_card(eng2, "p1", mk_card(1410, 0, 0, "肘"))
	give_card(eng2, "p0", mk_card(1411, 0, 1, "闪", 1, 3))
	eng2.play_card("p1", 1410, ["p0"])
	var sima: GameEngine.PlayerState = eng2.players["p0"]
	var sima_before: int = sima.hand_cards.size()
	var src_before: int = eng2.players["p1"].hand_cards.size()
	check(eng2._pending_type() == "await_dodge", "反馈用例：司马懿被问到出不出闪")
	eng2.respond_dodge("p0", -1)
	clear_peach(eng2)
	if sima.is_alive:
		check(sima.hand_cards.size() == sima_before + 1, "反馈：司马懿获得来源一张牌")
		check(eng2.players["p1"].hand_cards.size() == src_before - 1, "反馈后来源少一张牌")

	# 仁德（刘备）
	var eng3: GameEngine = engine_with(3, ["刘备", "刘备", "刘备"], true)
	var lb: GameEngine.PlayerState = eng3.players["p0"]
	lb.hp = 2
	var ids: Array = []
	for c in lb.hand_cards.slice(0, 2):
		ids.append(int(c["card_id"]))
	var recv: GameEngine.PlayerState = eng3.players["p1"]
	var recv0: int = recv.hand_cards.size()
	var rr3: Dictionary = eng3.use_skill("p0", "仁德", {"cards": ids, "target": "p1"})
	check(bool(rr3["success"]), "仁德交牌：%s" % str(rr3["message"]))
	check(recv.hand_cards.size() == recv0 + 2, "仁德：对方手牌 +2")
	check(lb.hp == 3, "仁德给出 2 张回复 1 点体力")
	var ids2: Array = []
	if not lb.hand_cards.is_empty():
		ids2.append(int(lb.hand_cards[0]["card_id"]))
	check(not bool(eng3.use_skill("p0", "仁德", {"cards": ids2, "target": "p1"})["success"]), "仁德每回合限一次")
	# 超过 2 张被拒（新开局验证上限）
	var eng4: GameEngine = engine_with(3, ["刘备", "刘备", "刘备"], true)
	var ids3: Array = []
	for c in eng4.players["p0"].hand_cards.slice(0, 3):
		ids3.append(int(c["card_id"]))
	check(not bool(eng4.use_skill("p0", "仁德", {"cards": ids3, "target": "p1"})["success"]), "仁德每次最多 2 张")


## 周瑜【反间】：那张牌由引擎随机抽，所以用例把手牌钉成一张，
## 「随机」就退化成可预测的，断言才真的落在结算上而不是抽牌运气上。
func test_fanjian() -> void:
	var eng: GameEngine = engine_with(3, ["周瑜", "刘备", "刘备"], true)
	set_turn(eng, "p0")
	var zy: GameEngine.PlayerState = eng.players["p0"]
	var victim: GameEngine.PlayerState = eng.players["p1"]
	clear_hand(eng, "p0")
	give_card(eng, "p0", mk_card(1700, 0, 0, "肘", 2, 7))	# 梅花肘

	check(not bool(eng.use_skill("p0", "反间", {"target": "p0"})["success"]), "反间：不能对自己发动")
	check(eng._pending_type() == "await_play", "反间被拒时不该留下那一问")
	var rr: Dictionary = eng.use_skill("p0", "反间", {"target": "p1"})
	check(bool(rr["success"]), "反间发动：%s" % str(rr["message"]))
	check(eng._pending_type() == "await_fanjian", "反间：桌上挂出猜花色那一问")
	check(not bool(eng.respond_fanjian("p2", "梅花")["success"]), "反间：不是被问的人答不了")
	check(eng._pending_type() == "await_fanjian", "答错了人，那一问还挂着")
	var vhp: int = victim.hp
	var h0: int = victim.hand_cards.size()
	var right: Dictionary = eng.respond_fanjian("p1", "梅花")
	check(bool(right["success"]), "反间猜对：%s" % str(right["message"]))
	check(victim.hand_cards.size() == h0 + 1, "猜对：那张牌归了猜的人")
	check(zy.hand_cards.is_empty(), "猜对：牌也确实离了周瑜的手")
	check(victim.hp == vhp, "猜对：不掉血")
	check(eng._pending_type() == "await_play", "猜对后回到出牌阶段")
	check(not bool(eng.use_skill("p0", "反间", {"target": "p2"})["success"]), "反间每回合限一次")

	## 猜错：牌照样给他，再挨 1 点。
	zy.fanjian_used = false
	give_card(eng, "p0", mk_card(1701, 0, 0, "肘", 1, 9))	# 红桃肘
	var h1: int = victim.hand_cards.size()
	check(bool(eng.use_skill("p0", "反间", {"target": "p1"})["success"]), "反间第二手")
	check(bool(eng.respond_fanjian("p1", "黑桃")["success"]), "猜错也算响应")
	check(victim.hp == vhp - 1, "猜错：受 1 点伤害")
	check(victim.hand_cards.size() == h1 + 1, "猜错：牌照样归他")

	## 问话挂在桌上的这段时间里牌被人顺走了：没得猜，这一手收回，谁也不掉血。
	zy.fanjian_used = false
	clear_hand(eng, "p0")
	give_card(eng, "p0", mk_card(1702, 0, 1, "闪", 3, 2))
	victim.hp = victim.max_hp
	zy.hp = zy.max_hp
	check(bool(eng.use_skill("p0", "反间", {"target": "p1"})["success"]), "反间第三手")
	clear_hand(eng, "p0")
	var vhp2: int = victim.hp
	var h2: int = victim.hand_cards.size()
	var gone: Dictionary = eng.respond_fanjian("p1", "方块")
	check(bool(gone["success"]), "牌已被顺走：响应照样收尾：%s" % str(gone["message"]))
	check(victim.hand_cards.size() == h2, "牌已被顺走：无牌可给")
	check(victim.hp == vhp2, "牌已被顺走：不该凭一张不在手的牌打人")
	check(eng._pending_type() == "await_play", "牌已被顺走：那一问已经收掉")

	## 猜错把人打进濒死：求桃那一问不能被 await_play 盖掉。
	zy.fanjian_used = false
	clear_hand(eng, "p0")
	give_card(eng, "p0", mk_card(1703, 0, 1, "闪", 3, 2))	# 方块闪
	## 濒死那一问只发给手里有大台北的人，先给victim留一张。
	give_card(eng, "p1", mk_card(1704, 0, 2, "大台北", 1, 3))
	victim.hp = 1
	check(bool(eng.use_skill("p0", "反间", {"target": "p1"})["success"]), "反间第四手：往死里猜")
	check(bool(eng.respond_fanjian("p1", "黑桃")["success"]), "打进濒死时响应照样成立")
	check(eng._pending_type() == "await_peach", "猜错打进濒死：桌上挂的是求桃")
	clear_peach(eng)


## 非周瑜发动不了【反间】，这一手在别的武将手里必须是死的。
func test_fanjian_other_hero() -> void:
	var eng: GameEngine = engine_with(3, ["刘备", "刘备", "刘备"], true)
	set_turn(eng, "p0")
	var rr: Dictionary = eng.use_skill("p0", "反间", {"target": "p1"})
	check(not bool(rr["success"]) and str(rr["message"]).find("周瑜") != -1, "反间：只有周瑜能使：%s" % str(rr["message"]))
	var empty: GameEngine = engine_with(3, ["周瑜", "刘备", "刘备"], true)
	set_turn(empty, "p0")
	clear_hand(empty, "p0")
	check(not bool(empty.use_skill("p0", "反间", {"target": "p1"})["success"]), "反间：空手发动不了")
	check(empty._pending_type() == "await_play", "反间空手被拒时不该留下那一问")


func test_archery_draw2_peach_garden() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var cur := eng.current_player_id
	var hp_map := {}
	for pid in eng.seat_order:
		hp_map[str(pid)] = int(eng.players[pid].hp)
	# 月考
	## 手里没闪的人不会被列入响应队列（#87/#119 同一套规矩），月考会在 play_card 里
	## 直接把没闪的人打死。所以这张闪必须在出牌之前就塞好，否则 p1 到底有没有被问到、
	## 「出闪免伤」这条断言有没有真跑过，全看发牌随机不随机。
	give_card(eng, "p1", mk_card(1301, 0, 1, "闪", 1, 2))
	give_card(eng, cur, mk_card(1300, 1, 2, "月考", 1, 12))
	check(bool(eng.play_card(cur, 1300, [])["success"]), "使用月考")
	clear_nullify(eng)
	check(eng._pending_type() == "await_aoe", "月考进入 await_aoe")
	check(eng.pending_action.get("queue", []).has("p1"), "有闪的 p1 被列进响应队列")
	var guard := 0
	while eng._pending_type() == "await_aoe" and guard < 20:
		guard += 1
		var pid := head_pid(eng)
		if pid == "":
			break
		if pid == "p1":
			check(bool(eng.respond_aoe(pid, 1301)["success"]), "月考：p1 出闪")
		else:
			check(bool(eng.respond_aoe(pid, -1)["success"]), "月考：响应 %s" % pid)
		clear_nullify(eng)
		clear_peach(eng)
	check(int(eng.players["p1"].hp) == int(hp_map["p1"]), "出闪者不受月考伤害")
	for pid in eng.seat_order:
		var k := str(pid)
		if k != cur and k != "p1" and eng.players[pid].is_alive:
			check(int(eng.players[pid].hp) == int(hp_map[k]) - 1, "%s 受月考伤害" % k)
	# 底盘
	set_turn(eng, cur)
	var hn: int = eng.players[cur].hand_cards.size()
	give_card(eng, cur, mk_card(1302, 1, 3, "底盘", 1, 5))
	check(bool(eng.play_card(cur, 1302, [])["success"]), "使用底盘")
	clear_nullify(eng)
	check(eng.players[cur].hand_cards.size() == hn + 2, "底盘：-1 用牌 +2 摸牌 = 净 +1")
	# 桃园结义
	var hurt := "p2"
	(eng.players[hurt]).hp = maxi(1, int(eng.players[hurt].hp) - 1)
	var hurt_hp0: int = eng.players[hurt].hp
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(1303, 1, 6, "放假", 1, 7))
	check(bool(eng.play_card(cur, 1303, [])["success"]), "使用放假")
	clear_nullify(eng)
	check(int(eng.players[hurt].hp) == hurt_hp0 + 1, "放假回复受伤角色")


func test_armor_weapon_effects() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var cur := eng.current_player_id
	# 青釭剑无视藤甲
	var p1: GameEngine.PlayerState = eng.players["p1"]
	p1.equipment["armor"] = mk_card(1310, 2, 1, "藤甲", 0, 4)
	set_turn(eng, cur)
	(eng.players[cur]).equipment["weapon"] = mk_card(1311, 2, 0, "青釭剑", 0, 6, 2)
	give_card(eng, cur, mk_card(1312, 0, 0, "肘", 1, 8))
	var p1_hp0: int = p1.hp
	check(bool(eng.play_card(cur, 1312, ["p1"])["success"]), "青釭剑肘无视藤甲")
	if eng._pending_type() == "await_dodge":
		eng.respond_dodge("p1", -1)
		clear_peach(eng)
	check(p1.hp == p1_hp0 - 1, "青釭剑命中掉血")
	p1.equipment["armor"] = {}
	(eng.players[cur]).equipment["weapon"] = {}
	# 八卦阵：判定红色直接抵消（用牌堆顶固定判定牌）
	var p3: GameEngine.PlayerState = eng.players["p3"]
	p3.equipment["armor"] = mk_card(1313, 2, 1, "八卦阵", 0, 2)
	set_turn(eng, cur)
	clear_hand(eng, "p3")
	give_card(eng, cur, mk_card(1314, 0, 0, "肘", 1, 8))
	## 手里留一张【闪】，这一问才会真的挂出来等人答。
	give_card(eng, "p3", mk_card(1330, 0, 1, "闪", 1, 7))
	var p3_hp0: int = p3.hp
	eng.deck.insert(0, mk_card(1320, 0, 1, "闪", 3, 6))
	var rr: Dictionary = eng.play_card(cur, 1314, ["p3"])
	check(bool(rr["success"]), "对八卦阵目标使用肘：%s" % str(rr["message"]))
	## 判定改到「答不出闪」的那一刻才翻牌（和服务器同一条路）：问闪照旧挂出来，
	## 是响应里的红色判定把这一刀挡回去的。
	check(eng._pending_type() == "await_dodge", "八卦阵照样挂出【闪】询问")
	eng.respond_dodge("p3", -1)
	clear_peach(eng)
	check(p3.hp == p3_hp0, "八卦阵判定红色：肘被抵消")
	# 判定黑色：手里有闪就仍要问他，不出则掉血
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(1314, 0, 0, "肘", 1, 8))
	give_card(eng, "p3", mk_card(1322, 0, 1, "闪", 1, 7))
	var p3_hp1: int = p3.hp
	eng.deck.insert(0, mk_card(1321, 0, 1, "闪", 0, 6))
	check(bool(eng.play_card(cur, 1314, ["p3"])["success"]), "八卦阵判定黑色：仍可出肘")
	check(eng._pending_type() == "await_dodge", "八卦阵判定黑色：手里有闪则照常询问")
	eng.respond_dodge("p3", -1)
	clear_peach(eng)
	check(p3.hp == p3_hp1 - 1, "八卦阵判定黑色：不出闪则掉血")
	p3.equipment["armor"] = {}
	# 白银狮子：被拆时回复 1 点体力
	var p2: GameEngine.PlayerState = eng.players["p2"]
	p2.hp = 2
	p2.equipment["armor"] = mk_card(1315, 2, 1, "白银狮子", 2, 12)
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(1316, 1, 4, "小测", 0, 3))
	check(bool(eng.play_card(cur, 1316, ["p2"])["success"]), "拆白银狮子")
	clear_nullify(eng)
	if eng._pending_type() == "await_pick_card":
		check(bool(eng.respond_pick_card(cur, 1315)["success"]), "选定白银狮子")
	check(p2.equipment["armor"] == {}, "白银狮子已离开装备区")
	check(p2.hp == 3, "白银狮子失去时回 1 点体力")
	clear_hand(eng, cur)
	p2.equipment["armor"] = {}


## 选将发牌：每个座位三张牌面、同座位内不重样；
## 同一角色可以跨座位重复出现。
func test_hero_draft() -> void:
	var offers: Array = HeroData.deal_offers(8)
	check(offers.size() == 8, "发牌：8 个座位各一份")
	for i in offers.size():
		var hand: Array = offers[i]
		check(hand.size() == 3, "发牌：座位 %d 收到 3 张" % i)
		check(_distinct(hand).size() == hand.size(), "发牌：座位 %d 牌面互不重复" % i)
		for h in hand:
			check(not HeroData.get_hero(str(h)).is_empty(), "发牌：%s 是在册武将" % str(h))
	check((offers[0] as Array).size() == HeroData.OFFER_COUNT, "发牌：张数取自 OFFER_COUNT")

	## 引擎自己兜底：五个人都点名要同一张，只能发出去一张，其余随机补位。
	var collide: GameEngine = ENGINE.new()
	for i in 5:
		collide.add_player("p%d" % i, "玩家%d" % i)
	check(collide.start_game({"p0": "关羽", "p1": "关羽", "p2": "关羽", "p3": "关羽", "p4": "关羽"}),
			"自选撞车也能开局")
	var names: Array = []
	for pid in collide.seat_order:
		names.append(str(collide.players[pid].hero_name))
	check(_distinct(names).size() == 1, "全桌可同选关羽")
	check(names.count("关羽") == 5, "五名角色均选中关羽")

	var bad: GameEngine = ENGINE.new()
	bad.add_player("p0", "玩家0")
	bad.add_player("p1", "玩家1")
	check(bad.start_game({"p0": "查无此人"}), "自选名字不存在也能开局")
	check(str(bad.players["p0"].hero_name) != "" and str(bad.players["p1"].hero_name) != "",
			"名字不存在时补位仍拿到武将")


func _distinct(arr: Array) -> Array:
	var out: Array = []
	for v in arr:
		if not out.has(v):
			out.append(v)
	return out


# ------------------------------------------------------------------ 丈八蛇矛

## 【丈八蛇矛】：两张手牌当一张【肘】。
## 校验顺序逐条对着服务器那版 use_zhangba 钉：单机练手摸出来的直觉，
## 到了联机不该被一句没见过理由驳回。
func test_zhangba() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var cur := eng.current_player_id
	var me: GameEngine.PlayerState = eng.players[cur]
	var near := seat_at(eng, cur, 1)
	var ids: Array = [1001, 1002]
	var tgt: Array[String] = [near]
	set_turn(eng, cur)
	clear_hand(eng, cur)
	give_card(eng, cur, mk_card(1001, 0, 1, "闪", 1, 3))
	give_card(eng, cur, mk_card(1002, 0, 1, "闪", 1, 4))

	check(not eng.zhangba_ready(me), "蛇矛：没装武器时不亮按钮")
	check(str(eng.use_zhangba(cur, ids, tgt)["message"]) == "你没有装备【丈八蛇矛】",
			"蛇矛：没装武器被驳回")

	me.equipment["weapon"] = mk_card(1000, 2, 0, "丈八蛇矛", 0, 5, 3)
	check(eng.zhangba_ready(me), "蛇矛：装好且手牌够两张")
	me.hand_cards.resize(1)
	check(not eng.zhangba_ready(me), "蛇矛：只剩一张手牌时不亮按钮")
	check(str(eng.use_zhangba(cur, [1001], tgt)["message"]) == "请选择两张手牌",
			"蛇矛：一张不成肘")
	me.hand_cards.append(mk_card(1002, 0, 1, "闪", 1, 4))
	check(str(eng.use_zhangba(cur, [1001, 1001], tgt)["message"]) == "请选择两张手牌",
			"蛇矛：同一张点两下不算两张")
	check(str(eng.use_zhangba(cur, [1001, 1003], tgt)["message"]) == "所选的牌不在你的手牌中",
			"蛇矛：牌不在自己手里")
	var nobody: Array[String] = []
	check(str(eng.use_zhangba(cur, ids, nobody)["message"]) == "请选择目标", "蛇矛：没点目标")
	var self_ids: Array[String] = [cur]
	check(str(eng.use_zhangba(cur, ids, self_ids)["message"]) == "无效的目标", "蛇矛：打自己无效")

	## 走通一张：目标手里没有闪，按「手里没牌就别问」当场替他答完，直接掉血
	clear_hand(eng, near)
	var near_hp: int = (eng.players[near] as GameEngine.PlayerState).hp
	var disc_before := eng.discard_pile.size()
	check(bool(eng.use_zhangba(cur, ids, tgt)["success"]), "蛇矛：两张手牌当成肘打出")
	check(eng._pending_type() != "await_dodge", "蛇矛：目标没闪就不挂询问")
	check(me.hand_cards.is_empty(), "蛇矛：两张手牌都离了手")
	check(eng.discard_pile.size() == disc_before + 2, "蛇矛：两张牌都进弃牌堆")
	check(me.attack_used == 1, "蛇矛：算作本回合那一肘")
	check((eng.players[near] as GameEngine.PlayerState).hp == near_hp - 1, "蛇矛：没闪就掉血")
	var spoke := false
	for line in eng.game_log:
		if str(line).contains("发动【丈八蛇矛】"):
			spoke = true
	check(spoke, "蛇矛：日志写了发动记录")

	give_card(eng, cur, mk_card(1003, 0, 1, "闪", 1, 5))
	give_card(eng, cur, mk_card(1004, 0, 1, "闪", 1, 6))
	check(str(eng.use_zhangba(cur, [1003, 1004], tgt)["message"]) == "本回合已经出过【肘】了",
			"蛇矛：一回合只有一肘")

	## 防具：两张全黑才算黑色肘；一红一黑没有颜色，仁王盾挡不住
	set_turn(eng, cur)
	clear_hand(eng, cur)
	(eng.players[near] as GameEngine.PlayerState).equipment["armor"] = mk_card(1010, 2, 1, "仁王盾", 2, 3)
	give_card(eng, cur, mk_card(1011, 0, 1, "闪", 0, 2))
	give_card(eng, cur, mk_card(1012, 0, 1, "闪", 2, 3))
	give_card(eng, cur, mk_card(1013, 0, 1, "闪", 1, 4))
	check(str(eng.use_zhangba(cur, [1011, 1012], tgt)["message"]).contains("仁王盾"),
			"蛇矛：两张黑牌被仁王盾挡住")
	var mid_hp: int = (eng.players[near] as GameEngine.PlayerState).hp
	check(bool(eng.use_zhangba(cur, [1011, 1013], tgt)["success"]), "蛇矛：一红一黑仁王盾不挡")
	check((eng.players[near] as GameEngine.PlayerState).hp == mid_hp - 1,
			"蛇矛：一红一黑这肘真落了伤害")

	## 藤甲：不管牌什么颜色，普通肘一律无效
	set_turn(eng, cur)
	clear_hand(eng, cur)
	(eng.players[near] as GameEngine.PlayerState).equipment["armor"] = mk_card(1020, 2, 1, "藤甲", 0, 4)
	give_card(eng, cur, mk_card(1021, 0, 1, "闪", 1, 2))
	give_card(eng, cur, mk_card(1022, 0, 1, "闪", 3, 5))
	check(str(eng.use_zhangba(cur, [1021, 1022], tgt)["message"]).contains("藤甲"),
			"蛇矛：藤甲免疫这一肘")


## 蛇矛把攻击范围拉到 3：距离 3 够得着，距离 4 仍然打不到。
func test_zhangba_range() -> void:
	var eng: GameEngine = ENGINE.new()
	for i in 8:
		eng.add_player("w%d" % i, "玩家%d" % i)
	var choices := {}
	for i in 8:
		choices["w%d" % i] = ["刘备","甘宁","黄盖","大乔","孙权","关羽","赵云","张辽"][i]
	check(eng.start_game(choices,false),"蛇矛：8 人局开局")
	var cur := eng.current_player_id
	set_turn(eng, cur)
	var me: GameEngine.PlayerState = eng.players[cur]
	me.equipment["weapon"] = mk_card(1050, 2, 0, "丈八蛇矛", 0, 5, 3)
	clear_hand(eng, cur)
	give_card(eng, cur, mk_card(1051, 0, 1, "闪", 1, 2))
	give_card(eng, cur, mk_card(1052, 0, 1, "闪", 1, 3))
	var ids: Array = [1051, 1052]
	var too_far := seat_at(eng, cur, 4)
	var just_ok := seat_at(eng, cur, 3)
	var far_ids: Array[String] = [too_far]
	var ok_ids: Array[String] = [just_ok]
	check(me.distance_to(too_far, eng.seat_order, eng.players) == 4, "蛇矛：正对面距离 4")
	check(str(eng.use_zhangba(cur, ids, far_ids)["message"]).contains("距离太远"),
			"蛇矛：距离 4 打不到")
	check(bool(eng.use_zhangba(cur, ids, ok_ids)["success"]), "蛇矛：距离 3 够得着")
	if eng._pending_type() == "await_dodge":
		eng.respond_dodge(just_ok, -1)
		clear_peach(eng)


## 2V2：蛇矛 range 3 本来就够得着对角那位队友，引擎得替规则兜住。
func test_zhangba_teammate() -> void:
	var eng: GameEngine = ENGINE.new()
	for i in 4:
		eng.add_player("t%d" % i, "玩家%d" % i)
	check(eng.start_game({"t0": "刘备", "t1": "孙权", "t2": "甘宁", "t3": "黄盖"},
			false, {}, true, true), "蛇矛：明牌 2V2 开局")
	var cur := "t0"
	set_turn(eng, cur)
	var me: GameEngine.PlayerState = eng.players[cur]
	me.equipment["weapon"] = mk_card(1060, 2, 0, "丈八蛇矛", 0, 5, 3)
	clear_hand(eng, cur)
	give_card(eng, cur, mk_card(1061, 0, 1, "闪", 1, 2))
	give_card(eng, cur, mk_card(1062, 0, 1, "闪", 1, 3))
	var mate := ""
	for pid in eng.seat_order:
		if str(pid) != cur and not eng.foes_of(cur).has(str(pid)):
			mate = str(pid)
	check(mate != "", "蛇矛：2V2 找得到队友")
	check(me.distance_to(mate, eng.seat_order, eng.players) <= me.attack_range(),
			"蛇矛：队友其实够得着")
	var ids: Array = [1061, 1062]
	var mids: Array[String] = [mate]
	check(str(eng.use_zhangba(cur, ids, mids)["message"]).contains("队友"), "蛇矛：打不了队友")
	check(not me.hand_cards.is_empty(), "蛇矛：被驳回时两张牌还在手里")
	var foe := str(eng.foes_of(cur)[0])
	clear_hand(eng, foe)
	var foe_hp: int = (eng.players[foe] as GameEngine.PlayerState).hp
	check(bool(eng.use_zhangba(cur, ids, [foe])["success"]), "蛇矛：对手照打")
	check((eng.players[foe] as GameEngine.PlayerState).hp == foe_hp - 1, "蛇矛：对手掉了一血")


## ---------------------------------------------------------------------------
## 武器追加效果：四把「问一手」的武器 + 朱雀羽扇的火肘 + 方天画戟的三连目标
## 盯的是结算链本身：该不该问、答了之后代价从谁身上扣、放弃之后这一刀怎么收。
## ---------------------------------------------------------------------------

func _chain_stage(heroes: Array) -> Dictionary:
	var eng: GameEngine = engine_with(4, heroes, false)
	var cur := eng.current_player_id
	for pid in eng.seat_order:
		clear_hand(eng, str(pid))
		(eng.players[str(pid)] as GameEngine.PlayerState).equipment["weapon"] = {}
		(eng.players[str(pid)] as GameEngine.PlayerState).equipment["armor"] = {}
	## 名单按座位顺序取，别拿 foes_of 的洗牌结果当坐标。
	var foes: Array[String] = []
	for raw in eng.seat_order:
		if str(raw) != cur:
			foes.append(str(raw))
	return {"eng": eng, "cur": cur, "foes": foes}


func _chain_weapon(eng: GameEngine, pid: String, name: String, id: int, rng: int) -> void:
	(eng.players[pid] as GameEngine.PlayerState).equipment["weapon"] = \
			mk_card(id, 2, 0, name, 0, 5, rng)


## 被【闪】挡下的那一手：青龙偃月刀追一刀、贯石斧弃两张硬砸，答「放弃」就收链。
func test_weapon_on_dodge() -> void:
	var st := _chain_stage(["孙权", "甘宁", "黄盖", "刘备"])
	var eng: GameEngine = st["eng"]
	var cur := str(st["cur"])
	var foes: Array[String] = st["foes"]
	var foe := foes[0]
	var me: GameEngine.PlayerState = eng.players[cur]
	var victim: GameEngine.PlayerState = eng.players[foe]

	_chain_weapon(eng, cur, "青龙偃月刀", 1400, 3)
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(1401, 0, 0, "肘", 1, 8))
	give_card(eng, cur, mk_card(1402, 0, 0, "肘", 3, 9))
	give_card(eng, foe, mk_card(1403, 0, 1, "闪", 1, 2))
	var vhp: int = victim.hp
	check(bool(eng.play_card(cur, 1401, [foe])["success"]), "青龙：第一刀出手")
	check(bool(eng.respond_dodge(foe, 1403)["success"]), "青龙：目标打出【闪】")
	check(eng._pending_type() == "await_weapon_choice", "青龙：被闪掉后问追不追")
	check(str(eng.pending_action.get("weapon", "")) == "青龙偃月刀", "青龙：问的是青龙偃月刀")
	check(str(eng.pending_action.get("stage", "")) == "on_dodge", "青龙：现在是「被闪掉」这一格")
	check(bool(eng.respond_weapon_choice(cur, true)["success"]), "青龙：答应追一刀")
	## 追的这刀他手里已经没有闪，_open_dodge 当场替他答完，伤害直接落地。
	check(victim.hp == vhp - 1, "青龙：追的这刀落了伤害")
	check(_discard_ids(eng).has(1402), "青龙：追的那张肘照样进弃牌堆")

	## 答「放弃」：这一刀就到此为止，第二张肘留在手里。
	set_turn(eng, cur)
	clear_hand(eng, cur)
	clear_hand(eng, foe)
	give_card(eng, cur, mk_card(1411, 0, 0, "肘", 1, 8))
	give_card(eng, cur, mk_card(1412, 0, 0, "肘", 3, 9))
	give_card(eng, foe, mk_card(1413, 0, 1, "闪", 1, 2))
	vhp = victim.hp
	eng.play_card(cur, 1411, [foe])
	eng.respond_dodge(foe, 1413)
	check(eng._pending_type() == "await_weapon_choice", "青龙：再次问追不追")
	check(bool(eng.respond_weapon_choice(cur, false)["success"]), "青龙：答放弃")
	check(victim.hp == vhp, "青龙：放弃后没人掉血")
	check(not _discard_ids(eng).has(1412), "青龙：放弃后那张追的肘还在手里")
	check(eng._pending_type() == "await_play", "青龙：放弃后回到出牌")

	## 贯石斧：拿两张手牌做代价，把这被闪掉的一刀硬砸回去。
	_chain_weapon(eng, cur, "贯石斧", 1420, 3)
	set_turn(eng, cur)
	clear_hand(eng, cur)
	clear_hand(eng, foe)
	give_card(eng, cur, mk_card(1421, 0, 0, "肘", 1, 8))
	give_card(eng, cur, mk_card(1422, 0, 1, "闪", 1, 2))
	give_card(eng, cur, mk_card(1423, 0, 1, "闪", 3, 3))
	give_card(eng, foe, mk_card(1424, 0, 1, "闪", 1, 4))
	vhp = victim.hp
	eng.play_card(cur, 1421, [foe])
	eng.respond_dodge(foe, 1424)
	check(str(eng.pending_action.get("weapon", "")) == "贯石斧", "贯石斧：被闪掉后问的是它")
	check(bool(eng.respond_weapon_choice(cur, true)["success"]), "贯石斧：答应弃两张硬砸")
	## 弃哪两张由发动的人自己挑：答应之后先挂一道选牌问句，这一刀还没落。
	check(eng._pending_type() == "await_axe_discard", "贯石斧：先问弃哪两张")
	check(str(eng.pending_action.get("player", "")) == cur, "贯石斧：问的是出肘的人")
	check(victim.hp == vhp, "贯石斧：没挑牌之前谁也不掉血")
	check(not bool(eng.respond_axe_discard(cur, [1422])["success"]), "贯石斧：只给一张要打回")
	check(eng._pending_type() == "await_axe_discard", "贯石斧：没选够，问句还挂着")
	check(not bool(eng.respond_axe_discard(foe, [1422, 1423])["success"]), "贯石斧：别人不能替他选")
	check(bool(eng.respond_axe_discard(cur, [1422, 1423])["success"]), "贯石斧：选好两张")
	check(victim.hp == vhp - 1, "贯石斧：弃两张牌换来的一刀落了地")
	var paid := 0
	for cid in [1422, 1423]:
		if _discard_ids(eng).has(cid):
			paid += 1
	check(paid == 2, "贯石斧：两张代价都进了弃牌堆")

	## 挂机/人机那条路：牌号传空就是「随便弃两张」，结算照样走完。
	set_turn(eng, cur)
	clear_hand(eng, cur)
	clear_hand(eng, foe)
	give_card(eng, cur, mk_card(1425, 0, 0, "肘", 1, 8))
	give_card(eng, cur, mk_card(1426, 0, 1, "闪", 1, 2))
	give_card(eng, cur, mk_card(1427, 0, 1, "闪", 3, 3))
	give_card(eng, foe, mk_card(1428, 0, 1, "闪", 1, 4))
	vhp = victim.hp
	eng.play_card(cur, 1425, [foe])
	eng.respond_dodge(foe, 1428)
	eng.respond_weapon_choice(cur, true)
	check(eng._pending_type() == "await_axe_discard", "贯石斧：空牌号也一样先问")
	check(bool(eng.respond_axe_discard(cur, [])["success"]), "贯石斧：空牌号＝自动弃两张")
	check(victim.hp == vhp - 1, "贯石斧：托管这一刀照样命中")
	check(me.hand_cards.is_empty(), "贯石斧：托管弃掉了两张")

	## 手里只剩一张牌时付不起代价：这一问根本不该挂出来。
	set_turn(eng, cur)
	clear_hand(eng, cur)
	clear_hand(eng, foe)
	give_card(eng, cur, mk_card(1431, 0, 0, "肘", 1, 8))
	give_card(eng, foe, mk_card(1432, 0, 1, "闪", 1, 2))
	check(bool(eng.play_card(cur, 1431, [foe])["success"]), "贯石斧：只有一张肘也能出手")
	eng.respond_dodge(foe, 1432)
	check(eng._pending_type() != "await_weapon_choice", "贯石斧：付不起两张就不问")
	check(eng._pending_type() != "await_axe_discard", "贯石斧：付不起就不会问弃哪两张")


## 命中那一格：寒冰剑把伤害换成拆两张牌；麒麟弓打完再拆一匹马。
func test_weapon_on_hit() -> void:
	var st := _chain_stage(["孙权", "甘宁", "黄盖", "刘备"])
	var eng: GameEngine = st["eng"]
	var cur := str(st["cur"])
	var foes: Array[String] = st["foes"]
	var foe := foes[0]
	var victim: GameEngine.PlayerState = eng.players[foe]

	_chain_weapon(eng, cur, "寒冰剑", 1440, 2)
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(1441, 0, 0, "肘", 1, 8))
	give_card(eng, foe, mk_card(1442, 0, 1, "闪", 1, 2))
	give_card(eng, foe, mk_card(1443, 0, 1, "闪", 3, 3))
	var vhp: int = victim.hp
	check(bool(eng.play_card(cur, 1441, [foe])["success"]), "寒冰剑：肘出手")
	check(eng._pending_type() == "await_dodge", "寒冰剑：他手里有闪，照常被问")
	eng.respond_dodge(foe, -1)
	check(eng._pending_type() == "await_weapon_choice", "寒冰剑：命中前问一句")
	check(str(eng.pending_action.get("stage", "")) == "pre_damage", "寒冰剑：现在是「伤害即将结算」")
	check(bool(eng.respond_weapon_choice(cur, true)["success"]), "寒冰剑：答应改拆牌")
	check(victim.hp == vhp, "寒冰剑：伤害换成了拆两张牌")
	check(victim.hand_cards.is_empty(), "寒冰剑：两张牌都被弃掉")

	## 答「放弃」：这一刀原样落下。
	set_turn(eng, cur)
	clear_hand(eng, cur)
	clear_hand(eng, foe)
	_chain_weapon(eng, cur, "寒冰剑", 1450, 2)
	give_card(eng, cur, mk_card(1451, 0, 0, "肘", 1, 8))
	give_card(eng, foe, mk_card(1452, 0, 1, "闪", 1, 2))
	give_card(eng, foe, mk_card(1453, 0, 1, "闪", 3, 3))
	vhp = victim.hp
	eng.play_card(cur, 1451, [foe])
	eng.respond_dodge(foe, -1)
	check(bool(eng.respond_weapon_choice(cur, false)["success"]), "寒冰剑：答放弃")
	check(victim.hp == vhp - 1, "寒冰剑：放弃后这一刀照常造成伤害")

	## 手里没牌可拆时不问：这一换等于白送伤害。
	set_turn(eng, cur)
	clear_hand(eng, cur)
	clear_hand(eng, foe)
	give_card(eng, cur, mk_card(1459, 0, 0, "肘", 1, 8))
	eng.play_card(cur, 1459, [foe])
	check(eng._pending_type() != "await_weapon_choice", "寒冰剑：他身上一张牌都没有就不问")
	clear_peach(eng)

	## 麒麟弓：这一刀落了地，再问一句要不要拆他的马。
	set_turn(eng, cur)
	clear_hand(eng, cur)
	clear_hand(eng, foe)
	_chain_weapon(eng, cur, "麒麟弓", 1460, 5)
	## 装个 +1 马把距离拉开，否则可能被上一段的状态干扰。
	(eng.players[foe] as GameEngine.PlayerState).hp = 4
	(eng.players[foe] as GameEngine.PlayerState).equipment["horse_plus"] = mk_card(1462, 2, 3, "的卢", 1, 5)
	give_card(eng, cur, mk_card(1461, 0, 0, "肘", 1, 8))
	vhp = victim.hp
	check(bool(eng.play_card(cur, 1461, [foe])["success"]), "麒麟弓：肘出手")
	check(eng._pending_type() == "await_weapon_choice", "麒麟弓：命中后问拆马")
	check(str(eng.pending_action.get("stage", "")) == "post_damage", "麒麟弓：现在是「已造成伤害」")
	check(victim.hp == vhp - 1, "麒麟弓：问之前伤害已经结算")
	check(bool(eng.respond_weapon_choice(cur, true)["success"]), "麒麟弓：答应拆马")
	check((eng.players[foe] as GameEngine.PlayerState).equipment["horse_plus"] == {}, "麒麟弓：马离开装备区")
	check(_discard_ids(eng).has(1462), "麒麟弓：拆下的马进弃牌堆")

	## 身上没马：这一问不该挂出来占着整桌。
	set_turn(eng, cur)
	clear_hand(eng, cur)
	clear_hand(eng, foe)
	(eng.players[foe] as GameEngine.PlayerState).hp = 4
	give_card(eng, cur, mk_card(1471, 0, 0, "肘", 1, 8))
	eng.play_card(cur, 1471, [foe])
	check(eng._pending_type() != "await_weapon_choice", "麒麟弓：没马可拆就不问")
	clear_peach(eng)


## 朱雀羽扇的火肘：烧藤甲多 1 点，藤甲不再免疫普通肘。
func test_fire_attack() -> void:
	var st := _chain_stage(["孙权", "甘宁", "黄盖", "刘备"])
	var eng: GameEngine = st["eng"]
	var cur := str(st["cur"])
	var foes: Array[String] = st["foes"]
	var foe := foes[0]
	var victim: GameEngine.PlayerState = eng.players[foe]
	_chain_weapon(eng, cur, "朱雀羽扇", 1480, 4)
	(eng.players[foe] as GameEngine.PlayerState).equipment["armor"] = mk_card(1481, 2, 1, "藤甲", 0, 4)
	set_turn(eng, cur)
	give_card(eng, cur, mk_card(1482, 0, 0, "肘", 1, 8))
	var vhp: int = victim.hp
	check(bool(eng.play_card(cur, 1482, [foe])["success"]), "羽扇：藤甲挡不住火肘")
	## 他手里没闪，_open_dodge 当场替他答完；这里只管把求桃那一段清掉。
	clear_peach(eng)
	check(victim.hp == vhp - 2, "羽扇：火肘烧藤甲多 1 点")
	var fired := false
	for ln in eng.game_log:
		if str(ln).contains("朱雀羽扇") and str(ln).contains("火【肘】"):
			fired = true
	check(fired, "羽扇：日志说明了这一刀是火肘")

	## 没装羽扇时，藤甲仍然把普通肘整个挡掉。
	_chain_weapon(eng, cur, "青龙偃月刀", 1490, 3)
	set_turn(eng, cur)
	clear_hand(eng, cur)
	give_card(eng, cur, mk_card(1491, 0, 0, "肘", 1, 8))
	vhp = victim.hp
	check(not bool(eng.play_card(cur, 1491, [foe])["success"]), "藤甲：普通肘依旧打不进")
	check(victim.hp == vhp, "藤甲：没羽扇时这一点血没掉")


## 方天画戟：手里的最后一张肘可以一次点三名对手，逐个问闪、逐个结算。
func test_halberd_multi_targets() -> void:
	var st := _chain_stage(["孙权", "甘宁", "黄盖", "刘备"])
	var eng: GameEngine = st["eng"]
	var cur := str(st["cur"])
	var foes: Array[String] = st["foes"]
	_chain_weapon(eng, cur, "方天画戟", 1500, 4)
	set_turn(eng, cur)
	var me: GameEngine.PlayerState = eng.players[cur]
	var snapshot := {}
	for pid in foes:
		snapshot[pid] = int((eng.players[pid] as GameEngine.PlayerState).hp)

	## 手里还捏着第二张牌时点不满三个人：多出来的名字被砍掉，只打第一位（与服务器一致）。
	give_card(eng, cur, mk_card(1501, 0, 0, "肘", 1, 8))
	give_card(eng, cur, mk_card(1502, 0, 1, "闪", 3, 2))
	check(bool(eng.play_card(cur, 1501, foes)["success"]), "画戟：不是最后一张也能出肘")
	check(int((eng.players[foes[0]] as GameEngine.PlayerState).hp) == int(snapshot[foes[0]]) - 1,
			"画戟：这一肘只落在第一位头上")
	check(int((eng.players[foes[1]] as GameEngine.PlayerState).hp) == int(snapshot[foes[1]]),
			"画戟：没凑齐「最后一张手牌」就多点不到人")
	snapshot[foes[0]] = int((eng.players[foes[0]] as GameEngine.PlayerState).hp)

	## 换成「手里只剩这一张肘」：同一张牌一次点满三个人。
	set_turn(eng, cur)
	clear_hand(eng, cur)
	give_card(eng, cur, mk_card(1503, 0, 0, "肘", 1, 8))
	check(bool(eng.play_card(cur, 1503, foes)["success"]), "画戟：最后一张肘能点三名目标")
	var guarded := 0
	while eng._blocking_pending() and guarded < 30:
		guarded += 1
		var t := str(eng.pending_action.get("target", ""))
		if t == "":
			break
		eng.respond_dodge(t, -1)
		clear_peach(eng)
	for pid in foes:
		check(int((eng.players[pid] as GameEngine.PlayerState).hp) == int(snapshot[pid]) - 1,
				"画戟：%s 各挨了一刀" % pid)
	var names := 0
	for ln in eng.game_log:
		if str(ln).contains("发动【方天画戟】"):
			names += 1
	check(names == 1, "画戟：三连只播报一次发动")
	## 这一肘是一次性打出去的：三名目标共用同一张牌，不该被算成三张。
	check(me.hand_cards.is_empty(), "画戟：那张肘已经离手")

	## 打成濒死会把链子挂起来：第一位获救之后，后面两位还得接着挨刀。
	var st2 := _chain_stage(["孙权", "甘宁", "黄盖", "刘备"])
	var eng2: GameEngine = st2["eng"]
	var cur2 := str(st2["cur"])
	var foes2: Array[String] = st2["foes"]
	_chain_weapon(eng2, cur2, "方天画戟", 1520, 4)
	set_turn(eng2, cur2)
	clear_hand(eng2, cur2)
	for pid in foes2:
		clear_hand(eng2, pid)
	(eng2.players[foes2[0]] as GameEngine.PlayerState).hp = 1
	give_card(eng2, cur2, mk_card(1521, 0, 0, "肘", 1, 8))
	give_card(eng2, foes2[0], mk_card(1522, 0, 2, "大台北", 1, 3))
	var second_hp: int = int((eng2.players[foes2[1]] as GameEngine.PlayerState).hp)
	check(bool(eng2.play_card(cur2, 1521, foes2)["success"]), "画戟：第一刀就把人打进濒死")
	check(eng2._pending_type() == "await_peach", "画戟：濒死把整条链挂起")
	var dying := str(eng2.pending_action.get("dying", ""))
	check(bool(eng2.respond_peach(dying, true, 1522)["success"]), "画戟：他自己吃一颗大台北")
	var guard2 := 0
	while eng2._blocking_pending() and guard2 < 30:
		guard2 += 1
		var t2 := str(eng2.pending_action.get("target", ""))
		if t2 == "":
			break
		eng2.respond_dodge(t2, -1)
		clear_peach(eng2)
	check(int((eng2.players[foes2[1]] as GameEngine.PlayerState).hp) == second_hp - 1,
			"画戟：救回第一位之后，后面两位照样挨刀")


## 弃牌阶段一次点几张：引擎按「需要的那几张」收，多选的那几张留在手里。
## 桌面一次点三张、人机一把弃完、托管替挂机的人凑数都走这一条，
## 「只能弃一张」的场合不能因为玩家多点了一下就多掉一张牌。
func test_discard_multi_select() -> void:
	var eng: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var p: GameEngine.PlayerState = eng.players["p0"]
	set_turn(eng, "p0")
	clear_hand(eng, "p0")
	var limit := p.hand_limit()
	for i in limit + 3:
		give_card(eng, "p0", mk_card(1600 + i, 0, 1, "闪", 1, 2 + i))
	var ids: Array[int] = []
	for c in p.hand_cards:
		ids.append(int(c.get("card_id", -1)))
	check(bool(eng.end_turn("p0")["success"]), "结束回合")
	check(eng.turn_phase == ENGINE.TurnPhase.DISCARD, "进入弃牌阶段")
	## 一次点三张正好弃够：当场收尾并轮转，不再逐张问第二遍。
	var r := eng.discard_to_limit("p0", ids.slice(0, 3))
	check(bool(r.get("success", false)), "一次弃三张")
	check(str(r.get("message", "")) == "弃牌完成", "弃够之后直接完成：%s" % str(r.get("message", "")))
	check(p.hand_cards.size() == limit, "手里正好留下上限那么多张")
	check(eng.current_player_id != "p0", "弃够之后回合轮转")

	## 只超上限一张：点两张也只掉一张。
	var eng2: GameEngine = engine_with(4, ["刘备", "刘备", "刘备", "刘备"], true)
	var q: GameEngine.PlayerState = eng2.players["p1"]
	set_turn(eng2, "p1")
	clear_hand(eng2, "p1")
	for i in q.hand_limit() + 1:
		give_card(eng2, "p1", mk_card(1700 + i, 0, 1, "闪", 1, 2 + i))
	eng2.end_turn("p1")
	check(eng2.turn_phase == ENGINE.TurnPhase.DISCARD, "超上限一张：进入弃牌阶段")
	var two: Array[int] = [int(q.hand_cards[0].get("card_id", -1)),
			int(q.hand_cards[1].get("card_id", -1))]
	var rr := eng2.discard_to_limit("p1", two)
	check(bool(rr.get("success", false)), "点两张也只按一张算")
	check(q.hand_cards.size() == q.hand_limit(), "多选的哪一张都还留在手里")

	## 没超上限时不该被当成「你没牌可弃」的错误：弃牌阶段里手牌被别人拿光也是这条。
	set_turn(eng2, "p1")
	eng2.turn_phase = ENGINE.TurnPhase.DISCARD
	clear_hand(eng2, "p1")
	for i in q.hand_limit():
		give_card(eng2, "p1", mk_card(1750 + i, 0, 1, "闪", 1, 2 + i))
	var ok := eng2.discard_to_limit("p1", [int(q.hand_cards[0].get("card_id", -1))])
	check(bool(ok.get("success", false)) and str(ok.get("message", "")) == "手牌未超出上限，无需弃置",
			"未超上限：回一句明白话（%s）" % str(ok.get("message", "")))
