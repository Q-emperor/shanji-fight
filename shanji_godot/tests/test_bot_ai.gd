extends SceneTree
## 机器人 AI 自检（无头运行）。
##
## 浸泡：真人座位用哨兵 "" 表示 —— 即所有座位都由 BotAI 驱动，
##       断言每局都能在步数上限内到达 FINISHED，且身份局结束时必须有胜方。
## 定点：【丈八蛇矛】那几个分支——有【肘】别烧两张、没【肘】才用蛇矛、
##       用哪两张看牌的价值；周瑜【反间】那一问，是机器人就答、是真人就留着；
##       身份局忠臣不主公当敌人，大乱斗与 2V2 又没有这条规矩。
##
## 运行：godot --headless --path . --script res://tests/test_bot_ai.gd

const ENGINE := preload("res://scripts/core/game_engine.gd")
const BOT := preload("res://scripts/core/bot_ai.gd")

const GAMES := 40
const STEP_CAP := 5000

var _fails: Array[String] = []


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS: ", label)
	else:
		print("FAIL: ", label)
		_fails.append(label)


func mk_card(id: int, ctype: int, kind: int, cname: String, suit: int = 1, number: int = 7, rng: int = 0) -> Dictionary:
	return {"card_id": id, "suit": suit, "number": number, "card_type": ctype, "kind": kind, "name": cname, "attack_range": rng}


func give_card(eng: GameEngine, pid: String, card: Dictionary) -> void:
	(eng.players[pid] as GameEngine.PlayerState).hand_cards.append(card)


func clear_hand(eng: GameEngine, pid: String) -> void:
	(eng.players[pid] as GameEngine.PlayerState).hand_cards = []


func set_turn(eng: GameEngine, pid: String) -> void:
	eng.current_player_id = pid
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": pid}
	(eng.players[pid] as GameEngine.PlayerState).attack_used = 0


func _init() -> void:
	for g in GAMES:
		var pc := 3 + (g % 6)  # 3..8 人
		var eng: GameEngine = ENGINE.new()
		for i in pc:
			eng.add_player("p%d" % i, "P%d" % i)
		var brawl := pc <= ENGINE.BRAWL_MAX_PLAYERS
		eng.test_layout = true
		if not eng.start_game({}, brawl):
			_fails.append("game %d: start_game failed" % g)
			continue

		var bot: BotAI = BOT.new(eng, "")
		var steps := 0
		while eng.phase == ENGINE.GamePhase.PLAYING and steps < STEP_CAP:
			bot.settle()
			steps += 1

		if eng.phase != ENGINE.GamePhase.FINISHED:
			_fails.append("game %d pc %d NOT finished (steps=%d, cur=%s, pending=%s)" % [
				g, pc, steps, eng.current_player_id, str(eng.pending_action.get("type", "")),
			])
			continue

		var alive := 0
		for pid in eng.seat_order:
			if eng.players[pid].is_alive:
				alive += 1
		if not eng.brawl_mode and eng.winner_team == "":
			_fails.append("game %d: identity game finished without winner_team" % g)
		if eng.brawl_mode and eng.winner_id == "":
			_fails.append("game %d: brawl finished without winner_id" % g)
		if alive <= 0 and not eng.brawl_mode:
			_fails.append("game %d: nobody left alive in identity mode" % g)

	test_bot_zhangba()
	test_bot_fanjian()
	test_bot_protects_lord()
	test_bot_big_dan()

	print("==== bot soak: %d games, %d failures ====" % [GAMES, _fails.size()])
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


# ------------------------------------------------------------------ 丈八蛇矛

## 机器人用【丈八蛇矛】的三条规矩：有【肘】就先打【肘】（一张换一肘，
## 蛇矛要两张）、没【肘】才拿两张牌当一肘、烧的是手里最不值钱的那两张。
func test_bot_zhangba() -> void:
	var eng: GameEngine = ENGINE.new()
	for i in 4:
		eng.add_player("p%d" % i, "P%d" % i)
	check(eng.start_game({"p0": "刘备", "p1": "孙权", "p2": "甘宁", "p3": "黄盖"}, true),
			"蛇矛人机：4 人大乱斗开局")

	var bot: BotAI = BOT.new(eng, "p1")
	var me: GameEngine.PlayerState = eng.players["p0"]
	me.equipment["weapon"] = mk_card(500, 2, 0, "丈八蛇矛", 0, 5, 3)

	## 一手里两张【闪】：出牌阶段谁也轮不上，只能喂给蛇矛。
	clear_hand(eng, "p0")
	give_card(eng, "p0", mk_card(501, 0, 1, "闪", 1, 3))
	give_card(eng, "p0", mk_card(502, 0, 1, "闪", 1, 4))
	set_turn(eng, "p0")
	check(bot.step_once(), "蛇矛人机：没【肘】时机器人确实动了这一步")
	check(me.hand_cards.is_empty(), "蛇矛人机：两张【闪】被当成【肘】打出去了")
	check(me.attack_used == 1, "蛇矛人机：这一肘照样占掉本回合唯一一次出肘")
	var logged := false
	for line in eng.game_log:
		if str(line).find("丈八蛇矛") != -1:
			logged = true
	check(logged, "蛇矛人机：日志里记着发动【丈八蛇矛】")

	## 手里有【肘】就该先省那张蛇矛：一次 step 只打一张【肘】，两张【闪】留着。
	clear_hand(eng, "p0")
	give_card(eng, "p0", mk_card(503, 0, 0, "肘", 1, 9))
	give_card(eng, "p0", mk_card(501, 0, 1, "闪", 1, 3))
	give_card(eng, "p0", mk_card(502, 0, 1, "闪", 1, 4))
	set_turn(eng, "p0")
	bot.step_once()
	check(me.hand_cards.size() == 2 and _has_id(me, 501) and _has_id(me, 502),
			"蛇矛人机：有【肘】时不浪费两张牌")

	## 垫哪两张：装备(0) < 用不上的锦囊(1) < 肘/闪/大台北/无懈(3)。
	clear_hand(eng, "p0")
	give_card(eng, "p0", mk_card(601, 0, 1, "闪", 1, 3))
	give_card(eng, "p0", mk_card(602, 0, 2, "大台北", 1, 6))
	give_card(eng, "p0", mk_card(603, 1, 3, "底盘", 1, 8))
	give_card(eng, "p0", mk_card(604, 2, 0, "贯石斧", 0, 1, 5))
	var pair: Array[int] = bot._zhangba_pair(me)
	check(pair.size() == 2 and int(pair[0]) == 604 and int(pair[1]) == 603,
			"蛇矛人机：先烧装备，再烧用不上的锦囊")
	## 不足两张就没得烧。
	me.hand_cards.resize(1)
	check(bot._zhangba_pair(me).is_empty(), "蛇矛人机：手牌不足两张时凑不出蛇矛")


# ------------------------------------------------------------------ 反间猜花色

## 被【反间】问到的若是机器人：四选一猜出去，这一问不能挂在桌上等一个不会来的人；
## 问的若是真人，机器人不许代答。猜中猜错由随机花色决定，所以只咬死结果的范围。
func test_bot_fanjian() -> void:
	var eng: GameEngine = ENGINE.new()
	for i in 4:
		eng.add_player("p%d" % i, "P%d" % i)
	check(eng.start_game({"p0": "周瑜", "p1": "孙权", "p2": "甘宁", "p3": "黄盖"}, true),
			"反间人机：4 人大乱斗开局")
	var bot: BotAI = BOT.new(eng, "p0")
	var zy: GameEngine.PlayerState = eng.players["p0"]
	var sun: GameEngine.PlayerState = eng.players["p1"]
	sun.hp = sun.max_hp
	set_turn(eng, "p0")
	clear_hand(eng, "p0")
	give_card(eng, "p0", mk_card(1800, 0, 0, "肘", 2, 7))
	var h0 := sun.hand_cards.size()
	var hp0 := sun.hp
	check(bool(eng.use_skill("p0", "反间", {"target": "p1"})["success"]), "反间人机：真人这一手发得出去")
	check(eng._pending_type() == "await_fanjian", "反间人机：那一问挂在桌上")
	check(bot.step_once(), "反间人机：机器人替被问的人猜了花色")
	check(eng._pending_type() != "await_fanjian", "反间人机：猜完那一问就收掉了")
	check(sun.hand_cards.size() == h0 + 1, "反间人机：猜完那张牌归他")
	check(zy.hand_cards.is_empty(), "反间人机：交出的那张确实离了手")
	var lost := hp0 - sun.hp
	check(lost == 0 or lost == 1, "反间人机：伤害最多了猜错那 1 点（实际 %d）" % lost)

	## 问的是真人座位：这一问得留给真人自己点。
	sun.hero_name = "周瑜"
	sun.fanjian_used = false
	set_turn(eng, "p1")
	clear_hand(eng, "p1")
	give_card(eng, "p1", mk_card(1801, 0, 1, "闪", 1, 3))
	check(bool(eng.use_skill("p1", "反间", {"target": "p0"})["success"]), "反间人机：机器人那侧也发得出去")
	check(eng._pending_type() == "await_fanjian", "反间人机：这一问点名要真人答")
	check(not bot.step_once(), "反间人机：真人那一问不由机器人代答")
	check(eng._pending_type() == "await_fanjian", "反间人机：那一问还原样挂着")


func _has_id(player: GameEngine.PlayerState, card_id: int) -> bool:
	for card in player.hand_cards:
		if int(card.get("card_id", -1)) == card_id:
			return true
	return false


# ------------------------------------------------------------------ 陈子谦 Big胆

## 【Big胆】挡着射程内陈子谦时，机器人不能拿【肘】/丈八蛇矛/【垫脚】/【音乐】选他，
## 【借刀杀人】也不能明知打不了还逼持刀者出肘；但被借刀时可以乖乖交武器。
func test_bot_big_dan() -> void:
	## 3 人大乱斗：p0 陈子谦、p1 刘备（机器人当前回合）、p2 周瑜，三人互为敌人且距离都是 1。
	var eng: GameEngine = ENGINE.new()
	for i in 3:
		eng.add_player("p%d" % i, "P%d" % i)
	check(eng.start_game({"p0": "陈子谦", "p1": "刘备", "p2": "周瑜"}, true),
			"Big胆人机：3 人大乱斗开局")
	for pid in ["p0", "p1", "p2"]:
		clear_hand(eng, pid)
		eng.players[pid].equipment["weapon"] = {}
		eng.players[pid].equipment["armor"] = {}
		eng.players[pid].judge_area.clear()
	var bot: BotAI = BOT.new(eng, "")
	var p1 = eng.players["p1"]
	var atk := mk_card(901, 0, 0, "肘", 0, 7)
	var targets: Array[String] = bot._bot_attack_targets("p1", p1, atk)
	check(not targets.has("p0"), "Big胆人机：普通【肘】不再选射程内的陈子谦")
	check(targets.has("p2"), "Big胆人机：普通【肘】改选其他合法敌人")

	p1.hand_cards = [mk_card(902, 0, 1, "闪", 1, 3), mk_card(903, 0, 1, "闪", 1, 4)]
	p1.equipment["weapon"] = mk_card(904, 2, 0, "丈八蛇矛", 0, 5, 3)
	var pair: Array[int] = [902, 903]
	var zb_target: String = bot._zhangba_target("p1", p1, pair)
	check(zb_target == "p2", "Big胆人机：丈八蛇矛改打其他合法敌人（实际 %s）" % zb_target)

	## 垫脚/音乐：原来靠 _bot_pick_victim 挑人，现在遇到陈子谦必须换另一个敌人。
	for item in [["垫脚", 0, 905], ["音乐", 10, 906]]:
		clear_hand(eng, "p0")
		clear_hand(eng, "p2")
		give_card(eng, "p0", mk_card(920, 0, 1, "闪", 1, 2))
		give_card(eng, "p2", mk_card(921, 0, 1, "闪", 1, 2))
		p1.hand_cards = [mk_card(int(item[2]), 1, int(item[1]), str(item[0]), 0, 7)]
		var pick: Dictionary = bot._bot_stratagem_play("p1", p1)
		check(not pick.is_empty(), "Big胆人机：%s 仍能选择其他敌人" % item[0])
		if not pick.is_empty():
			var tg: Array = pick.get("targets", [])
			check(tg.size() == 1 and str(tg[0]) == "p2",
					"Big胆人机：%s 不选陈子谦，改选 p2（实际 %s）" % [item[0], str(tg)])

	## 借刀杀人：只有 p1 持械、p1 打不到陈子谦，p2 手里只有借刀——应直接不借，不要空选。
	p1.equipment["weapon"] = mk_card(907, 2, 0, "青龙偃月刀", 0, 5, 3)
	clear_hand(eng, "p1")
	give_card(eng, "p1", mk_card(908, 0, 0, "肘", 0, 6))
	clear_hand(eng, "p2")
	give_card(eng, "p2", mk_card(909, 1, 7, "借刀杀人", 0, 8))
	var only_borrow: Dictionary = bot._bot_stratagem_play("p2", eng.players["p2"])
	check(only_borrow.is_empty(), "Big胆人机：借刀只有被挡组合时不硬打")

	clear_hand(eng, "p0")
	eng.players["p0"].hp = 4
	set_turn(eng, "p2")
	check(bot.step_once(), "Big胆人机：不硬打借刀也能正常结束回合")
	check(int(eng.players["p0"].hp) == 4, "Big胆人机：陈子谦没有无故掉血")
	check(str(eng.pending_action.get("type", "")) != "await_borrow_sword", "Big胆人机：没有挂起非法借刀")

	## 4 人局有别的合法组合：p1 持械射程 3，受害者从陈子谦换成别人。
	var eng4: GameEngine = ENGINE.new()
	for i in 4:
		eng4.add_player("p%d" % i, "P%d" % i)
	check(eng4.start_game({"p0": "陈子谦", "p1": "刘备", "p2": "周瑜", "p3": "张飞"}, true),
			"Big胆人机：4 人大乱斗开局")
	for pid in ["p0", "p1", "p2", "p3"]:
		clear_hand(eng4, pid)
		eng4.players[pid].equipment["weapon"] = {}
		eng4.players[pid].equipment["armor"] = {}
		eng4.players[pid].judge_area.clear()
	## 座位排成 p0-p2-p3-p1：刘备离陈子谦 2 格（Big胆按陈子谦攻击范围 1 判，挡不住），
	## 离 p3 只有 1 格；再把陈子谦设为残血首选，逼 AI 走“原定目标被挡→换人”的备选路径。
	eng4.seat_order.clear()
	for pid in ["p0", "p2", "p3", "p1"]:
		eng4.seat_order.append(pid)
	eng4.players["p0"].hp = 1
	eng4.players["p3"].hp = 3
	eng4.players["p1"].equipment["weapon"] = mk_card(930, 2, 0, "青龙偃月刀", 0, 5, 3)
	eng4.players["p2"].hand_cards = [mk_card(931, 1, 7, "借刀杀人", 0, 8)]
	var bot4: BotAI = BOT.new(eng4, "")
	var pick4: Dictionary = bot4._bot_stratagem_play("p2", eng4.players["p2"])
	var tg4: Array = pick4.get("targets", [])
	check(tg4.size() == 2 and str(tg4[0]) == "p1" and str(tg4[1]) != "p0",
			"Big胆人机：借刀换成其他可打目标（实际 %s）" % str(tg4))

	## 被借刀且自己被 Big胆挡着：不出肘，交武器，不能继续尝试非法攻击。
	clear_hand(eng, "p1")
	give_card(eng, "p1", mk_card(908, 0, 0, "肘", 0, 6))
	var weapon_before: Dictionary = p1.equipment["weapon"]
	clear_hand(eng, "p2")
	set_turn(eng, "p2")
	eng.pending_action = {"type": "await_borrow_sword", "player": "p1", "victim": "p0",
			"borrower": "p2", "weapon": weapon_before}
	bot._bot_respond_borrow_sword("p1")
	check(p1.hand_cards.size() == 1, "Big胆人机：被借刀时不出肘")
	check(p1.equipment.get("weapon", {}).is_empty(), "Big胆人机：被借刀时交出武器")
	check(eng.players["p2"].hand_cards.size() == 1, "Big胆人机：借刀者拿到武器")
	check(str(eng.pending_action.get("type", "")) == "await_play", "Big胆人机：交武器后回到出牌窗口")


# ------------------------------------------------------------------ 忠臣护主

## 人机忠臣永远不把主公当敌人：点名名单里没有他，【肘】也点不到他。
## 反贼正相反，主公是他最该集的那一位；大乱斗根本没有主公，2V2 的「主公」
## 是对面队伍的人（必须打），所以那两档不许有这条规矩。
func test_bot_protects_lord() -> void:
	var eng: GameEngine = ENGINE.new()
	for i in 4:
		eng.add_player("p%d" % i, "P%d" % i)
	var forced := {
		"p0": ENGINE.Role.LORD,
		"p1": ENGINE.Role.LOYALIST,
		"p2": ENGINE.Role.REBEL,
		"p3": ENGINE.Role.RENEGADE,
	}
	check(eng.start_game({"p0": "刘备", "p1": "曹操", "p2": "甘宁", "p3": "黄盖"}, false, forced),
			"护主人机：4 人身份局开局")
	check(eng.lord_player_id == "p0", "护主人机：主公那一格记的是 p0")

	var bot: BotAI = BOT.new(eng, "")
	var foes: Array[String] = bot._bot_foes("p1")
	check(not foes.has("p0"), "护主人机：忠臣的敌人名单里没有主公")
	check(foes.has("p2") and foes.has("p3"), "护主人机：忠臣照样看得见反贼和内奸")
	check(bot._bot_pick_victim("p1") != "p0", "护主人机：忠臣点名的不是主公")

	## 主公血最少，按性价比本该最好捏，反贼就是冲着这一口来的。
	check(bot._bot_foes("p2").has("p0"), "护主人机：反贼名单里有主公")
	check(bot._bot_pick_victim("p2") == "p0", "护主人机：反贼第一手点主公")

	## 反贼内奸都阵亡：忠臣手上只剩主公可点，那就别点，护驾不讲性价比。
	(eng.players["p2"] as GameEngine.PlayerState).is_alive = false
	(eng.players["p3"] as GameEngine.PlayerState).is_alive = false
	check(bot._bot_pick_victim("p1") == "", "护主人机：只剩主公可点时忠臣收了手")

	## 真人真打一遍：忠臣手里一张【肘】，主公 1 血站在那儿，掉的必须是别人的血。
	for pid in ["p2", "p3"]:
		var other: GameEngine.PlayerState = eng.players[pid]
		other.is_alive = true
		other.hp = other.max_hp
	var lord: GameEngine.PlayerState = eng.players["p0"]
	lord.hp = 1
	lord.is_dying = false
	set_turn(eng, "p1")
	clear_hand(eng, "p1")
	give_card(eng, "p1", mk_card(1900, 0, 0, "肘", 1, 9))
	check(bot.step_once(), "护主人机：忠臣这一步确实打出了牌")
	check((eng.players["p1"] as GameEngine.PlayerState).hand_cards.is_empty(),
			"护主人机：那张【肘】离了忠臣的手")
	check(lord.hp == 1 and not lord.is_dying, "护主人机：那一张【肘】没落在主公身上")
	var pa := eng.pending_action
	check(str(pa.get("type", "")) != "await_dodge" or str(pa.get("player", "")) != "p0",
			"护主人机：【闪】那一问也没发给主公")

	## 大乱斗：没有身份，名单就是引擎那份，一条规矩都不加。
	var brawl: GameEngine = ENGINE.new()
	for i in 4:
		brawl.add_player("b%d" % i, "B%d" % i)
	check(brawl.start_game({}, true), "护主人机：4 人大乱斗开局")
	var brawl_bot: BotAI = BOT.new(brawl, "")
	check(brawl_bot._bot_foes("b0").size() == brawl.foes_of("b0").size(),
			"护主人机：大乱斗不删任何人")

	## 2V2：对面主公是必须打的那个，护驾这条不适用。
	var duel: GameEngine = ENGINE.new()
	for i in 4:
		duel.add_player("t%d" % i, "T%d" % i)
	check(duel.start_game({}, false, {}, true, true), "护主人机：4 人 2V2 明牌开局")
	var duel_bot: BotAI = BOT.new(duel, "")
	var my_lord := str(duel.team_lords.get(0, ""))
	var foe_lord := str(duel.team_lords.get(1, ""))
	var mate := ""
	for pid in duel.seat_order:
		var id := str(pid)
		if int(duel.teams.get(id, -1)) == 0 and id != my_lord:
			mate = id
	check(mate != "" and duel_bot._bot_foes(mate).has(foe_lord),
			"护主人机：2V2 的忠臣名单里有对面主公")
	check(duel_bot._bot_pick_victim(mate) == foe_lord, "护主人机：2V2 集火对面主公")

	## 难度三档：都能把一局推到终局（贪心地推进，不要求胜负）。
	for diff in ["easy", "normal", "hard"]:
		var de: GameEngine = ENGINE.new()
		for i in 5:
			de.add_player("d%d" % i, "D%d" % i)
		de.start_game({}, false)
		var db: BotAI = BOT.new(de, "")
		db.difficulty = diff
		## easy 会连续空过，一局可能要几千步；单次 settle 有 4000 步上限，接力跑完（多给几棒，免得长局偶发打不完）。
		for _pass in 8:
			if de.phase == GameEngine.GamePhase.FINISHED:
				break
			db.settle()
		check(de.phase == GameEngine.GamePhase.FINISHED, "难度 %s：能打到终局" % diff)

	## 提示只算不打：轮到真人时给得出一句话，且手牌与悬着的请求都没动。
	var he: GameEngine = ENGINE.new()
	he.add_player("h0", "真人")
	for i in 4:
		he.add_player("hb%d" % i, "B%d" % i)
	he.start_game({"h0": "刘备"}, false)
	var hb: BotAI = BOT.new(he, "h0")
	hb.settle()
	var hand_before := he.get_player("h0").hand_cards.size()
	var pa_before := str(he.pending_action)
	var sug := hb.suggest_for("h0")
	check(not sug.is_empty() and String(sug.get("text", "")) != "", "提示：轮到真人时给得出一句话")
	check(he.get_player("h0").hand_cards.size() == hand_before 			and str(he.pending_action) == pa_before, "提示：只看不动")
