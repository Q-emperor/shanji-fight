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
