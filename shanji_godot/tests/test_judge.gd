extends SceneTree
## 判定阶段与延时锦囊（音乐 / 直升机）+ 家委会 的引擎测试。
## 运行：godot --headless --path . --script res://tests/test_judge.gd

const ENGINE := preload("res://scripts/core/game_engine.gd")

var _fails: Array[String] = []


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS: ", label)
	else:
		print("FAIL: ", label)
		_fails.append(label)


func _init() -> void:
	test_new_cards_in_deck()
	test_timed_judges()
	test_indulgence_hearts_perfect()
	test_indulgence_diamonds_no_draw()
	test_indulgence_spades_no_skills()
	test_indulgence_clubs_bad_skips_and_hurts()
	test_indulgence_can_be_nullified()
	test_lightning_hits_and_transfers()
	test_lightning_kills_current_player()
	test_judge_nullify_window()
	test_harvest()
	test_judge_area_dumped_on_death()
	print("\n==== %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


# ------------------------------------------------------------------ 工具

func mk_card(id: int, ctype: int, kind: int, cname: String, suit: int = 1, number: int = 7, rng: int = 0) -> Dictionary:
	return {"card_id": id, "suit": suit, "number": number, "card_type": ctype, "kind": kind,
			"name": cname, "attack_range": rng}


## 判定测试用的武将表：一桌不能重复武将，所以按座位各取一张。
## 这几张都没有回合开始触发的技能，也不会自动多摸牌，判定牌的位置才可控。
const HERO_POOL := ["张飞", "刘备", "孙权", "甘宁", "黄盖", "大乔", "关羽", "赵云"]


func engine_with(n: int) -> GameEngine:
	## 身份也要固定：p0 若不是反贼，直升机打死他时可能直接终局，回合就不会轮转。
	var eng: GameEngine = ENGINE.new()
	for i in n:
		eng.add_player("p%d" % i, "玩家%d" % i)
	var choices := {}
	var roles := {"p0": ENGINE.Role.REBEL, "p1": ENGINE.Role.LORD,
			"p2": ENGINE.Role.LOYALIST, "p3": ENGINE.Role.RENEGADE}
	for i in n:
		choices["p%d" % i] = str(HERO_POOL[i])
		if i > 3:
			roles["p%d" % i] = ENGINE.Role.REBEL
	check(eng.start_game(choices, false, roles), "start_game n=%d" % n)
	## 判定类用例默认假设桌上没人能出【烦死了】：现在判定生效前会开无懈窗口，
	## 随机手牌里带着的那几张会把断言全带偏。需要测窗口的用例自己再塞回去。
	strip_nullify(eng)
	return eng


func strip_nullify(eng: GameEngine) -> void:
	for pid in eng.seat_order:
		var p = eng.players[pid]
		var keep: Array = []
		for c in p.hand_cards:
			if GameEngine.card_tag(c) != "nullification":
				keep.append(c)
		p.hand_cards = keep


func top_up_deck(eng: GameEngine, judged: Dictionary) -> void:
	## 判定牌放牌堆顶，后面再垫几张，避免摸牌时触发洗牌把判定牌捞回去。
	eng.deck = [judged,
			mk_card(700, 0, 0, "肘", 1, 3),
			mk_card(701, 0, 0, "肘", 1, 4),
			mk_card(702, 0, 0, "肘", 1, 5),
			mk_card(703, 0, 0, "肘", 1, 6)]


func ps(eng: GameEngine, pid: String) -> GameEngine.PlayerState:
	return eng.players[pid] as GameEngine.PlayerState


func give_card(eng: GameEngine, pid: String, card: Dictionary) -> void:
	ps(eng, pid).hand_cards.append(card)


func clear_hand(eng: GameEngine, pid: String) -> void:
	ps(eng, pid).hand_cards = []


func set_turn(eng: GameEngine, pid: String) -> void:
	eng.current_player_id = pid
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": pid}
	ps(eng, pid).attack_used = 0


func head_pid(eng: GameEngine) -> String:
	var pa: Dictionary = eng.pending_action
	match str(pa.get("type", "")):
		"await_peach", "await_nullify":
			var q: Array = pa.get("ask_queue", [])
			return str(q[0]) if not q.is_empty() else ""
		"await_harvest":
			return str(pa.get("picker", ""))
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


func log_has(eng: GameEngine, needle: String) -> bool:
	for line in eng.game_log:
		if str(line).find(needle) >= 0:
			return true
	return false


func in_discard(eng: GameEngine, card_id: int) -> bool:
	for card in eng.discard_pile:
		if int(card.get("card_id", -1)) == card_id:
			return true
	return false


func play_indulgence(eng: GameEngine) -> void:
	clear_hand(eng, "p0")
	give_card(eng, "p0", mk_card(500, 1, 10, "音游", 0, 6))
	set_turn(eng, "p0")
	var r := eng.play_card("p0", 500, ["p1"])
	check(bool(r.get("success", false)), "使用【音乐】")
	clear_nullify(eng)


func play_lightning(eng: GameEngine, card_id: int) -> void:
	clear_hand(eng, "p0")
	give_card(eng, "p0", mk_card(card_id, 1, 11, "直升机", 0, 1))
	set_turn(eng, "p0")
	var r := eng.play_card("p0", card_id, [])
	check(bool(r.get("success", false)), "使用【直升机】")
	clear_nullify(eng)


# ------------------------------------------------------------------ 各测试

func test_new_cards_in_deck() -> void:
	var deck := CardData.create_deck()
	check(deck.size() == 122, "牌堆共 122 张")
	var counts := {}
	for card in deck:
		var name := str(card.get("name", ""))
		counts[name] = int(counts.get(name, 0)) + 1
	check(int(counts.get("音游", 0)) == 3, "【音乐】3 张")
	check(int(counts.get("直升机", 0)) == 2, "【直升机】2 张")
	check(int(counts.get("家委会", 0)) == 2, "【家委会】2 张")
	for card in deck:
		if str(card.get("name", "")) == "直升机":
			check(int(card.get("number", 0)) == 1 or int(card.get("number", 0)) == 2, "【直升机】点数为 A 或 2")


func test_indulgence_hearts_perfect() -> void:
	var eng := engine_with(4)
	play_indulgence(eng)
	var p1 := ps(eng, "p1")
	check(p1.judge_area.size() == 1, "【音乐】进入 p1 判定区")
	check(ps(eng, "p0").hand_cards.is_empty(), "【音乐】已离开手牌")
	check(not in_discard(eng, 500), "【音乐】不在弃牌堆")
	clear_hand(eng, "p1")
	# 判定牌：红桃 7 → PERFECT，本回合不受影响（正常摸 2 张、进入出牌阶段）
	top_up_deck(eng, mk_card(600, 0, 0, "肘", 1, 7))
	eng.current_player_id = "p1"
	eng._start_turn()
	check(log_has(eng, "判定红桃") and log_has(eng, "PERFECT"), "红桃：PERFECT")
	check(not p1.no_draw and not p1.no_skills, "红桃：没有负面效果")
	check(p1.hand_cards.size() == 2, "红桃：正常摸 2 张")
	check(eng.turn_phase == ENGINE.TurnPhase.PLAY, "红桃：正常进入出牌阶段")
	check(str(eng.pending_action.get("type", "")) == "await_play", "红桃：轮到 p1 出牌")
	check(p1.judge_area.is_empty(), "判定完毕后判定区清空")
	check(in_discard(eng, 600), "判定牌进弃牌堆")
	check(in_discard(eng, 500), "判完的【音乐】进弃牌堆")


func test_indulgence_diamonds_no_draw() -> void:
	var eng := engine_with(4)
	play_indulgence(eng)
	var p1 := ps(eng, "p1")
	clear_hand(eng, "p1")
	# 判定牌：方块 7 → GREAT，本回合不能摸牌
	top_up_deck(eng, mk_card(610, 0, 0, "肘", 3, 7))
	eng.current_player_id = "p1"
	eng._start_turn()
	check(log_has(eng, "判定方块") and log_has(eng, "GREAT"), "方块：GREAT")
	check(p1.no_draw, "方块：挂上不能摸牌标记")
	check(p1.hand_cards.is_empty(), "方块：摸牌阶段一张也不摸")
	check(eng.turn_phase == ENGINE.TurnPhase.PLAY, "方块：仍然进入出牌阶段")
	check(str(eng.pending_action.get("type", "")) == "await_play", "方块：轮到 p1 出牌")


func test_indulgence_spades_no_skills() -> void:
	var eng := engine_with(4)
	play_indulgence(eng)
	var p1 := ps(eng, "p1")
	clear_hand(eng, "p1")
	# 判定牌：黑桃 7 → GOOD，本回合不能使用技能
	top_up_deck(eng, mk_card(620, 0, 0, "肘", 0, 7))
	eng.current_player_id = "p1"
	eng._start_turn()
	check(log_has(eng, "判定黑桃") and log_has(eng, "GOOD"), "黑桃：GOOD")
	check(p1.no_skills, "黑桃：挂上不能使用技能标记")
	check(p1.hand_cards.size() == 2, "黑桃：仍正常摸 2 张")
	check(eng.turn_phase == ENGINE.TurnPhase.PLAY, "黑桃：正常进入出牌阶段")
	var cid := int(p1.hand_cards[0].get("card_id", -1))
	var r: Dictionary = eng.use_skill("p1", "仁德", {"cards": [cid], "target": "p0"})
	check(not bool(r.get("success", false)), "黑桃：技能被禁")
	check(String(r.get("message", "")).find("不能使用技能") >= 0, "黑桃：提示不能使用技能")


func test_indulgence_clubs_bad_skips_and_hurts() -> void:
	var eng := engine_with(4)
	play_indulgence(eng)
	var p1 := ps(eng, "p1")
	clear_hand(eng, "p1")
	p1.hp = 4
	# 判定牌：梅花 7 → BAD，跳过回合并扣 1 点体力；轮转直接到 p2
	top_up_deck(eng, mk_card(630, 0, 0, "肘", 2, 7))
	eng.current_player_id = "p1"
	eng._start_turn()
	check(log_has(eng, "判定梅花") and log_has(eng, "BAD"), "梅花：BAD")
	check(p1.hp == 3, "梅花：失去 1 点体力（4→3）")
	check(p1.hand_cards.is_empty(), "梅花：整个回合被跳过，不摸牌")
	check(eng.current_player_id == "p2", "梅花：回合直接轮转到 p2")
	check(p1.judge_area.is_empty(), "判定完毕后判定区清空")
	check(in_discard(eng, 630), "判定牌进弃牌堆")
	check(in_discard(eng, 500), "判完的【音乐】进弃牌堆")
	check(str(eng.pending_action.get("type", "")) == "await_play" \
			and str(eng.pending_action.get("player", "")) == "p2", "梅花：p2 正常开始出牌")


func test_indulgence_can_be_nullified() -> void:
	var eng := engine_with(4)
	## 询问链只问手里有无懈的人：先清干净再单独给 p1 一张，
	## 被问到的就是他（开局手牌随机，可能一张无懈都没有）。
	for pid in eng.seat_order:
		clear_hand(eng, pid)
	give_card(eng, "p0", mk_card(502, 1, 10, "音游", 2, 6))
	give_card(eng, "p1", mk_card(503, 1, 8, "烦死了", 0, 10))
	set_turn(eng, "p0")
	var r := eng.play_card("p0", 502, ["p1"])
	check(r.success and eng._pending_type() != "await_nullify", "放置音游不询问")
	eng.current_player_id = "p1"
	eng._start_turn()
	check(eng._pending_type() == "await_nullify", "开启【烦死了】询问")
	var q: Array = eng.pending_action.get("ask_queue", [])
	check(q.size() == 1 and str(q[0]) == "p1", "询问链里只有手里有无懈的 p1")
	var nr := eng.respond_nullify("p1", true, 503)
	check(bool(nr.get("success", false)), "p1 打出【烦死了】")
	clear_nullify(eng)
	check(ps(eng, "p1").judge_area.is_empty(), "被抵消：判定区没有【音乐】")
	check(in_discard(eng, 502), "被抵消：【音乐】进弃牌堆")


func test_lightning_hits_and_transfers() -> void:
	var eng := engine_with(4)
	eng.animate_judges = true
	play_lightning(eng, 510)
	var p0 := ps(eng, "p0")
	check(p0.judge_area.size() == 1, "【直升机】进入自己的判定区")

	# 判定红桃 → 不触发，交给下家
	top_up_deck(eng, mk_card(610, 0, 0, "肘", 1, 7))
	eng.current_player_id = "p0"
	eng._start_turn()
	check(eng.advance_judge(2.0), "直升机转移前展示判定牌")
	check(p0.judge_area.is_empty(), "判定后判定区清空")
	check(ps(eng, "p1").judge_area.size() == 1, "【直升机】转交给 p1")
	check(p0.hp == ps(eng, "p0").max_hp, "未命中不掉血")
	check(log_has(eng, "交给 玩家1"), "日志记录了转交")

	# p1 判定黑桃 5 → 命中，3 点雷电伤害
	top_up_deck(eng, mk_card(611, 0, 0, "肘", 0, 5))
	eng.current_player_id = "p1"
	eng._start_turn()
	check(eng.advance_judge(2.0), "转移给下家后再次展示判定牌")
	check(p0.hp == ps(eng, "p0").max_hp, "p0 体力不变")
	var p1 := ps(eng, "p1")
	check(p1.hp == p1.max_hp - 3, "p1 受到 3 点雷电伤害")
	check(in_discard(eng, 510), "命中的【直升机】进弃牌堆")
	check(p1.judge_area.is_empty(), "命中后判定区清空")


func test_lightning_kills_current_player() -> void:
	var eng := engine_with(4)
	play_lightning(eng, 520)
	var p0 := ps(eng, "p0")
	p0.hp = 1
	## 手里留一张大台北：现在桌上没人持有就不会问，那一环会被整段跳过。
	p0.hand_cards.append(mk_card(540, 0, 2, "大台北", 1, 2))
	top_up_deck(eng, mk_card(620, 0, 0, "肘", 0, 2))
	eng.current_player_id = "p0"
	eng._start_turn()
	check(eng._pending_type() == "await_peach", "直升机致死进入求大台北")
	clear_peach(eng)
	check(not p0.is_alive, "p0 阵亡")
	check(eng.current_player_id != "p0", "回合已轮转离开死者")
	check(p0.judge_area.is_empty(), "死者判定区已清空")


func test_harvest() -> void:
	var eng := engine_with(4)
	for id in eng.seat_order:
		clear_hand(eng,id)
	give_card(eng, "p0", mk_card(530, 1, 9, "家委会", 1, 3))
	set_turn(eng, "p0")
	var r := eng.play_card("p0", 530, [])
	check(bool(r.get("success", false)), "使用【家委会】")
	clear_nullify(eng)
	var hand_p0 := ps(eng, "p0").hand_cards.size()
	check(eng._pending_type() == "await_harvest", "进入选牌窗口")
	var pa: Dictionary = eng.pending_action
	check((pa.get("pool", []) as Array).size() == 4, "亮出 4 张（等于存活人数）")
	check(str(eng.pending_action.get("picker", "")) == "p0", "从使用者 p0 开始选")

	var picked := 0
	var hand_p3 := ps(eng, "p3").hand_cards.size()
	for i in 4:
		var picker := str(eng.pending_action.get("picker", ""))
		if picker == "":
			break
		var pool: Array = eng.pending_action.get("pool", [])
		if pool.size() <= 1:
			## 只剩一张牌、又只剩一位还没拿：这时候没什么可选的，
			## 引擎已经把这张直接发给他并收尾了，问句不会再挂出来。
			check(false, "末位不该再被询问：%s 还收到一张只能点「确定」的问句" % picker)
			break
		var cid := int(pool[0].get("card_id", -1))
		var rr := eng.respond_harvest(picker, cid)
		check(bool(rr.get("success", false)), "%s 选中第 %d 张" % [picker, i + 1])
		clear_nullify(eng)
		picked += 1
	check(picked == 3, "前三名各选一张")
	check(ps(eng, "p0").hand_cards.size() == hand_p0 + 1, "选到的牌进手牌")
	check(ps(eng, "p3").hand_cards.size() == hand_p3 + 1, "末位自动拿到最后一张")
	check(str(eng.pending_action.get("type", "")) == "await_play", "选完回到出牌阶段")
	check((eng.pending_action.get("pool", []) as Array).is_empty(), "选完无残留亮牌")


func test_judge_area_dumped_on_death() -> void:
	var eng := engine_with(4)
	play_indulgence(eng)
	var p2 := ps(eng, "p2")
	p2.judge_area = [mk_card(540, 1, 10, "音游", 0, 6)]
	p2.hp = 1
	## 手里留一张大台北：现在桌上没人持有就不会问，那一环会被整段跳过。
	p2.hand_cards.append(mk_card(541, 0, 2, "大台北", 1, 3))
	# 直接杀死 p2：走求大台北 -> 阵亡
	eng._deal_damage(ps(eng, "p0"), p2, 1, {})
	check(eng._pending_type() == "await_peach", "p2 濒死")
	clear_peach(eng)
	check(not p2.is_alive, "p2 阵亡")
	check(p2.judge_area.is_empty(), "阵亡清空判定区")
	check(in_discard(eng, 540), "判定区的【音乐】进弃牌堆")


func test_judge_nullify_window() -> void:
	## 音游判定翻开前，任何人可以出一张【烦死了】把这次判定效果抵消。
	var eng := engine_with(4)
	play_indulgence(eng)
	var p2 := ps(eng, "p2")
	p2.judge_area = [mk_card(550, 1, 10, "音游", 0, 7)]
	var snort := mk_card(551, CardData.CardType.STRATAGEM,
			CardData.StratagemKind.NULLIFICATION, "烦死了", 0, 3)
	p2.hand_cards.append(snort)
	## 判定牌用方块：若不抵消会挂上「不能摸牌」。
	top_up_deck(eng, mk_card(631, 0, 0, "肘", 3, 7))
	eng.current_player_id = "p2"
	eng.animate_judges = true
	eng._start_turn()
	check(not eng.is_judging() and eng.deck.front().card_id == 631 and not eng.pending_action.has("judged"),
			"判定前反制，未抽取或公布判定牌")
	check(String(eng.pending_action.get("type", "")) == "await_nullify",
			"判定生效前挂起【烦死了】询问")
	var queue: Array = eng.pending_action.get("ask_queue", [])
	check(queue.has("p2"), "本人也在询问队列里")
	var who := String(queue[0])
	var hand_card := -1
	for c in eng.players[who].hand_cards:
		if GameEngine.card_tag(c) == "nullification":
			hand_card = int(c.get("card_id", -1))
			break
	var rr: Dictionary = eng.respond_nullify(who, true, hand_card)
	check(bool(rr.get("success", false)), "打出【烦死了】（%s）" % rr.get("message", ""))
	## 抵消后不施加判定效果，并且回合必须接着往下走（不能停在判定里卡死）。
	check(not ps(eng, "p2").no_draw and not ps(eng, "p2").no_skills, "判定被抵消，不施加音游效果")
	check(eng.turn_phase != ENGINE.TurnPhase.JUDGE and eng.phase == ENGINE.GamePhase.PLAYING,
			"判定被抵消后回合继续（不在 JUDGE 卡住）")


func test_timed_judges() -> void:
	var eng := engine_with(4)
	eng.animate_judges = true
	var who := ps(eng, "p1")
	clear_hand(eng, "p1")
	who.judge_area = [mk_card(870, 1, 10, "音游"), mk_card(871, 1, 11, "直升机")]
	top_up_deck(eng, mk_card(873, 0, 0, "肘", CardData.Suit.SPADES, 5))
	eng.deck.push_front(mk_card(872, 0, 1, "闪", CardData.Suit.DIAMONDS))
	eng.current_player_id = "p1"
	var initial_hp := who.hp
	eng._start_turn()
	check(eng.is_judging() and eng.pending_action.card.card_id == 872 and eng.pending_action.get("suit") == CardData.Suit.DIAMONDS,
			"第一张判定取真实牌堆顶")
	check(not eng.end_turn("p1").success and not eng.advance_judge(0.2),
			"移牌时不能结束回合，到位后保留结果")
	check(who.judge_area.size() == 2 and not who.no_draw and not in_discard(eng, 872)
			and not log_has(eng, "GREAT"), "不提前弃置判定牌或结算效果")
	check(eng.advance_judge(0.5) and eng.is_judging() and who.no_draw
			and eng.pending_action.get("suit") == CardData.Suit.SPADES
			and eng.pending_action.get("seq") == 2 and eng.judge_elapsed == 0.0,
			"方片判定生效后，直升机重新计时")
	check(not eng.advance_judge(0.69) and who.hp == initial_hp, "直升机不提前扣血")
	check(eng.advance_judge(0.01) and who.hp == initial_hp - 3 and who.hand_cards.is_empty()
			and who.judge_area.is_empty() and eng._pending_type() == "await_play",
			"两次判定后才进入出牌阶段，保留点数规则和禁止摸牌效果")
	check(not eng.advance_judge(2.0) and who.hp == initial_hp - 3, "不会重复判定")
