extends SceneTree
## 自创三张牌（无 / 延时锦囊 / 骰子）与陈子谦【数字人生】的规则单测。

const ENGINE := preload("res://scripts/core/game_engine.gd")
const CARD := preload("res://scripts/core/card_data.gd")

var _fails := 0


func _init() -> void:
	_test_deck_has_cards()
	_test_subject_elbows()
	_test_delay()
	_test_void()
	_test_dice()
	_test_number_life()
	_test_qin_none()
	_test_yoxi()
	_test_qin()
	_test_big_dan_engine_paths()
	_test_jiuzu()
	_test_lin_muyuan()
	if _fails == 0:
		print("==== custom cards: 0 failures ====")
		quit(0)
	else:
		print("==== custom cards: %d failures ====" % _fails)
		quit(1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		print("FAIL: ", what)


func _make(heroes: Array) -> Object:
	var eng = ENGINE.new()
	for i in heroes.size():
		eng.add_player("p%d" % i, "玩家%d" % i)
	var choices := {}
	for i in heroes.size():
		choices["p%d" % i] = heroes[i]
	eng.start_game(choices, true, {}, false, false)
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	return eng


func _card(id: int, kind: int, name: String) -> Dictionary:
	return {"card_id": id, "suit": 0, "number": 3, "card_type": CARD.CardType.STRATAGEM,
			"kind": kind, "name": name}


func _test_deck_has_cards() -> void:
	var deck := CARD.create_deck()
	var names := []
	for c in deck:
		names.append(String(c.get("name", "")))
	_check(names.count("无") == 0, "牌堆里不再有【无】")
	_check(names.count("延时锦囊") == 0, "牌堆里不再有【延时锦囊】")
	_check(names.count("骰子") == 0, "牌堆里不再有【骰子】")
	_check(names.count("哟西") == 1, "牌堆里有 1 张【哟西】")
	_check(deck.size() == 122, "牌堆总数 122（实际 %d）" % deck.size())
	var attacks: Array = []
	var variants := {"": 0, "文": 0, "理": 0, "体": 0}
	for c in deck:
		if int(c.get("card_type", -1)) == CARD.CardType.BASIC and int(c.get("kind", -1)) == CARD.BasicKind.ATTACK:
			attacks.append(c)
			var variant := CARD.variant_of(c)
			if variants.has(variant):
				variants[variant] = int(variants[variant]) + 1
	_check(attacks.size() == 26, "肘总数仍为 26（实际 %d）" % attacks.size())
	_check(int(variants[""]) == 11, "普通肘 11 张（实际 %d）" % int(variants[""]))
	for v in CARD.ELBOW_VARIANTS:
		_check(int(variants.get(v, -1)) == 5, "%s肘 5 张（实际 %d）" % [v, int(variants.get(v, -1))])
	## 新学科肘只往原 26 张肘上贴学科，花色点数序列不能变。
	var origin_pairs := [[0, 8], [0, 9], [0, 10], [0, 11], [0, 12], [0, 13], [0, 2],
			[2, 3], [2, 4], [2, 5], [2, 6], [2, 7], [2, 8], [2, 9],
			[1, 10], [1, 2], [1, 3], [3, 4], [3, 5], [3, 6],
			[0, 7], [0, 8], [0, 9], [2, 10], [2, 11], [2, 12]]
	var got_pairs: Array = []
	for c in attacks:
		got_pairs.append([int(c.get("suit", -1)), int(c.get("number", -1))])
	var pairs_ok := got_pairs.size() == origin_pairs.size()
	for j in mini(got_pairs.size(), origin_pairs.size()):
		if int(got_pairs[j][0]) != int(origin_pairs[j][0]) or int(got_pairs[j][1]) != int(origin_pairs[j][1]):
			pairs_ok = false
			break
	_check(pairs_ok, "26 张肘的花色点数与旧牌堆一致")


func _test_subject_elbows() -> void:
	## 无特殊学科技能时，文肘 / 理肘 / 体肘与普通肘完全等价：规则按 tag 走，
	## 出牌 → 响应闪 → 回到出牌窗口的链路对三种学科都成立。
	for v in CARD.ELBOW_VARIANTS:
		var card := {"card_id": 900, "suit": CARD.Suit.HEARTS, "number": 2,
				"card_type": CARD.CardType.BASIC, "kind": CARD.BasicKind.ATTACK,
				"name": "肘", "attack_range": 0, "variant": v}
		_check(ENGINE.card_tag(card) == "attack", "%s肘按普通【肘】规则结算" % v)
		_check(CARD.display_name(card) == v + "肘", "%s肘展示名为%s肘" % [v, v])
		var eng = _make(["刘备", "关羽"])
		var liu = eng.players["p0"]
		var guan = eng.players["p1"]
		liu.hand_cards = [card]
		guan.hand_cards = [{"card_id": 901, "suit": CARD.Suit.HEARTS, "number": 3,
				"card_type": CARD.CardType.BASIC, "kind": CARD.BasicKind.DODGE, "name": "闪"}]
		eng.pending_action = {"type": "await_play", "player": "p0"}
		var r: Dictionary = eng.play_card("p0", 900, ["p1"] as Array[String])
		_check(bool(r.get("success", false)), "%s肘可正常使用（%s）" % [v, r.get("message", "")])
		_check(str(eng.pending_action.get("type", "")) == "await_dodge", "%s肘进入【闪】响应" % v)
		var hp_before: int = int(guan.hp)
		r = eng.respond_dodge("p1", 901)
		_check(bool(r.get("success", false)), "%s肘被【闪】抵消（%s）" % [v, r.get("message", "")])
		_check(int(guan.hp) == hp_before, "%s肘被闪后不受伤" % v)
		_check(str(eng.pending_action.get("type", "")) == "await_play", "%s肘响应后回到出牌窗口" % v)
		_check(liu.hand_cards.is_empty(), "%s肘已离开手牌" % v)


func _test_delay() -> void:
	var eng = _make(["陈子谦", "刘备"])
	var chen = eng.players["p0"]
	chen.hand_cards = [_card(1, CARD.StratagemKind.DELAY, "延时锦囊")]
	var r: Dictionary = eng.play_card("p0", 1, [] as Array[String])
	_check(bool(r.get("success", false)), "打出【延时锦囊】（%s）" % r.get("message", ""))
	_check(chen.delayed_draw == 3, "挂上 3 回合倒计时（实际 %d）" % chen.delayed_draw)
	eng._start_turn()
	_check(chen.delayed_draw == 2, "回合开始 -1（实际 %d）" % chen.delayed_draw)


func _test_void() -> void:
	var eng = _make(["刘备", "陈子谦"])
	var liu = eng.players["p0"]
	var chen = eng.players["p1"]
	eng.current_player_id = "p1"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	chen.judge_area = [_card(9, CARD.StratagemKind.INDULGENCE, "音游")]
	chen.hand_cards = [_card(2, CARD.StratagemKind.VOID, "无")]
	chen.hp = chen.max_hp
	var r: Dictionary = eng.play_card("p1", 2, ["p0"] as Array[String])
	## 目标身上没有延时锦囊 → 报错，但换成目标 p0 判定区有牌才拆；这里验证错误分支。
	_check(not bool(r.get("success", true)), "目标判定区没牌时【无】被拒")
	eng.pending_action = {}
	liu.judge_area = [_card(10, CARD.StratagemKind.LIGHTNING, "直升机")]
	r = eng.play_card("p1", 2, ["p0"] as Array[String])
	_check(bool(r.get("success", false)), "【无】拆掉目标判定区（%s）" % r.get("message", ""))
	_check(liu.judge_area.is_empty(), "判定区被清空")
	## 受伤转化：自己的判定区不动，改成摸两张。
	chen.hp = chen.max_hp - 1
	chen.judge_area = [_card(11, CARD.StratagemKind.INDULGENCE, "音游")]
	chen.hand_cards = [_card(3, CARD.StratagemKind.VOID, "无")]
	var before: int = chen.hand_cards.size()
	r = eng.play_card("p1", 3, ["p0"] as Array[String])
	_check(bool(r.get("success", false)), "受伤时【无】走摸牌分支")
	## 打出去的那张先从手里摘掉，再摸两张；陈子谦的【数字人生】可能额外再摸 1。
	_check(chen.hand_cards.size() >= before - 1 + 2, "受伤时至少摸 2 张（%d → %d）"
			% [before, chen.hand_cards.size()])


func _test_dice() -> void:
	var eng = _make(["陈子谦", "刘备"])
	var chen = eng.players["p0"]
	var liu = eng.players["p1"]
	liu.hand_cards.clear()
	var hp_before: int = int(liu.hp)
	## 固定种子，直到掷出 6。
	var hit := false
	for s in range(1, 40):
		eng._rng.seed = s
		chen.hand_cards = [_card(4, CARD.StratagemKind.DICE, "骰子")]
		eng.pending_action = {}
		var r: Dictionary = eng.play_card("p0", 4, ["p1"] as Array[String])
		if liu.hp < hp_before:
			hit = true
			_check(bool(r.get("success", false)), "骰子 6 点造成伤害")
			break
	_check(hit, "骰子至少能掷出一次 6 点并造成伤害")


func _test_number_life() -> void:
	var eng = _make(["陈子谦", "刘备"])
	var chen = eng.players["p0"]
	chen.hand_cards = [_card(5, CARD.StratagemKind.DELAY, "延时锦囊")]
	eng.play_card("p0", 5, [] as Array[String])
	## 掷 1 摸 1 / 掷 2 加标记，必有一种结果落在这两个字段上（掷 3 会重判一次）。
	_check(chen.number_marks >= 0, "【数字人生】跑过一轮不报错")


func _test_yoxi() -> void:
	var eng = _make(["刘备", "陈子谦"])
	var liu = eng.players["p0"]
	liu.hp = liu.max_hp - 2
	liu.hand_cards = [{"card_id": 7, "suit": CARD.Suit.HEARTS, "number": 2,
			"card_type": CARD.CardType.BASIC, "kind": CARD.BasicKind.YOXI, "name": "哟西"}]
	var hp_before: int = liu.hp
	var r: Dictionary = eng.play_card("p0", 7, [] as Array[String])
	_check(bool(r.get("success", false)), "打出【哟西】（%s）" % r.get("message", ""))
	_check(liu.hp == mini(liu.max_hp, hp_before + 2), "哟西回复 2 点（%d → %d）"
			% [hp_before, liu.hp])


func _test_qin() -> void:
	## 四人局：陈子谦射程 1，刘备拿距离 2 的武器从射程外打他，不会被【Big胆】挡；
	## 第一刀命中攒出第一个「秦」，第二刀命中就该弹出二选一。
	var eng = ENGINE.new()
	for i in 4:
		eng.add_player("p%d" % i, "玩家%d" % i)
	eng.test_layout = true
	eng.start_game({"p0": "刘备", "p2": "陈子谦"}, false, {}, false, false)
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	var liu = eng.players["p0"]
	var chen = eng.players["p2"]
	liu.equipment["weapon"] = {"card_id": 900, "suit": 0, "number": 1,
			"card_type": CARD.CardType.EQUIPMENT, "kind": 0, "name": "青龙偃月刀",
			"attack_range": 3}
	chen.hand_cards.clear()
	eng.pending_action = {}
	liu.hand_cards = [_card(11, 0, "肘"), _card(12, 0, "肘")]
	liu.hand_cards[0]["card_type"] = CARD.CardType.BASIC
	liu.hand_cards[0]["kind"] = CARD.BasicKind.ATTACK
	liu.hand_cards[1]["card_type"] = CARD.CardType.BASIC
	liu.hand_cards[1]["kind"] = CARD.BasicKind.ATTACK
	var ok := bool(eng._play_attack(liu, liu.hand_cards[0], ["p2"] as Array[String]).get("success", false))
	_check(ok, "射程外可以肘到陈子谦（Big胆 只挡射程内的）")
	_check(chen.hp == chen.max_hp - 4, "第一刀命中（%d/%d）" % [chen.hp, chen.max_hp])
	_check(chen.qin_marks == 1, "受伤攒到 1 个「秦」")
	eng.pending_action = {}
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	liu.attack_used = 0
	var ok2 := bool(eng._play_attack(liu, liu.hand_cards[1], ["p2"] as Array[String]).get("success", false))
	_check(ok2, "第二刀照常打出")
	_check(String(eng.pending_action.get("type", "")) == "await_qin", "挂出【冰冰冰】二选一")
	_check(chen.qin_marks == 1, "先扣 1 个「秦」再问")
	var hp_mid: int = chen.hp
	var r: Dictionary = eng.respond_qin("p2", "cancel")
	_check(bool(r.get("success", false)), "选择令其失效（%s）" % r.get("message", ""))
	_check(chen.hp == hp_mid, "失效后不掉血")
	_check(chen.qin_marks == 0, "「秦」被消耗")


func _test_jiuzu() -> void:
	var eng = ENGINE.new()
	for i in 3:
		eng.add_player("p%d" % i, "玩家%d" % i)
	## 两个靶子点名非减伤武将：随机到 神·薛祺畅（伤害封 1）时数值会不同。
	eng.start_game({"p0": "陈子谦", "p1": "张飞", "p2": "关羽"}, true, {}, false, false)
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	var chen = eng.players["p0"]
	chen.hp = 2
	chen.hand_cards = [
		{"card_id": 31, "suit": 0, "number": 1, "card_type": 0, "kind": 0, "name": "肘"},
		{"card_id": 32, "suit": 1, "number": 2, "card_type": 0, "kind": 0, "name": "肘"},
	]
	## 随机发牌可能自带【白银狮子】把伤害封成 1，先把两家护甲清掉再比数值；
	## 手牌也清空，避免随机摸到桃后触发濒死救援把血拉回来。
	for pid in ["p1", "p2"]:
		eng.players[pid].equipment["armor"] = {}
		eng.players[pid].hand_cards.clear()
	var before1: int = eng.players["p1"].hp
	var before2: int = eng.players["p2"].hp
	chen.jiuzu_ready = true
	var r: Dictionary = eng.use_skill("p0", "诛九族", {})
	_check(bool(r.get("success", false)), "发动【朕要诛你九族】（%s）" % r.get("message", ""))
	_check(eng.players["p1"].hp == before1 - (2 + 2), "全场伤害 = 体力 2 + 花色 2")
	_check(eng.players["p2"].hp == before2 - (2 + 2), "第二名也吃到同样伤害")
	_check(eng.use_skill("p0", "诛九族", {}).get("success") == false, "限定技只能用一次")


func _test_qin_none() -> void:
	## 座位是随机的：挑一个离陈子谦 ≥2 的座位当攻击者，才不会被【Big胆】拦下。
	var eng = _make(["陈子谦", "刘备", "周瑜", "黄盖"])
	var chen = eng.players["p0"]
	var attacker := ""
	for pid in eng.seat_order:
		if str(pid) != "p0" and chen.distance_to(str(pid), eng.seat_order, eng.players) >= 2:
			attacker = str(pid)
			break
	_check(attacker != "", "找一个射程外的攻击者")
	if attacker == "":
		return
	var who = eng.players[attacker]
	chen.qin_marks = 1
	chen.hand_cards.clear()
	eng.current_player_id = attacker
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	## 攻击者得有一把够得着距离 2 的武器，否则「距离太远」先被驳回。
	who.equipment["weapon"] = {"card_id": 900, "suit": 0, "number": 1, "card_type": 3,
			"kind": 0, "name": "青龙偃月刀", "attack_range": 3}
	who.hand_cards = [{"card_id": 51, "suit": 0, "number": 3, "card_type": 0,
			"kind": 0, "name": "肘"}]
	var hp_before: int = int(chen.hp)
	## 手里给一张【闪】：秦的询问必须排在闪之前。
	chen.hand_cards = [{"card_id": 52, "suit": 1, "number": 2, "card_type": 0,
			"kind": 1, "name": "闪"}]
	eng.play_card(attacker, 51, ["p0"] as Array[String])
	_check(String(eng.pending_action.get("type", "")) == "await_qin",
			"有【闪】也先问秦（实际 %s）" % eng.pending_action.get("type", ""))
	var r: Dictionary = eng.respond_qin("p0", "none")
	_check(bool(r.get("success", false)), "选择不使用秦（%s）" % r.get("message", ""))
	_check(String(eng.pending_action.get("type", "")) == "await_dodge", "不使用秦后回到闪避流程")
	r = eng.respond_dodge("p0", -1)
	_check(bool(r.get("success", false)), "放弃闪避")
	_check(chen.hp == hp_before - 1, "照常吃 1 点伤害")
	## 不吃秦不扣标记，但挨了这一刀照常按「受到伤害」+1 秦。
	_check(chen.qin_marks == 2, "秦不被扣、受伤后再 +1（实际 %d）" % chen.qin_marks)



## 神·林慕远：卷死各位 / 真的在卖弱 / 古一中当底盘。
func _test_lin_muyuan() -> void:
	var eng = _make(["神·林慕远", "刘备", "周瑜"])
	_check(eng.pending_action.get("skill") == "卷死各位" and eng.players["p0"].max_hp == 4,"开局先询问，不自动扣体力上限")
	eng.use_skill("p0","响应技能",{"skill":"卷死各位","accept":true})
	var lin = eng.players["p0"]
	_check(lin.max_hp == 3 and lin.hp == 3, "卷死各位：体力上限 -1（实际 %d）" % lin.max_hp)
	_check(eng.players["p1"].disabled_slots.size() == 1, "卷死各位：其他角色各废 1 个装备栏")
	## 真的在卖弱：挨打的人是谁不重要，来源吃一个「弱」。
	var liu = eng.players["p1"]
	eng._deal_damage(liu, lin, 1)
	_check(liu.weak_marks == 1, "卖弱：伤害来源贴 1 个标记")
	## 来源回合结束：手牌交给林慕远，标记摘掉。
	liu.hand_cards = [_card(900, 0, "肘"), _card(901, 0, "闪")]
	eng.current_player_id = "p1"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng.pending_action = {}
	var r: Dictionary = eng.end_turn("p1")
	print("  end_turn> ", r)
	_check(liu.hand_cards.is_empty(), "弱结算：来源手牌清空（剩 %d）" % liu.hand_cards.size())
	_check(liu.weak_marks == 0, "弱结算：标记摘掉")
	## 古一中：回合开始快照原有手牌（摸牌前）。
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng.pending_action = {}
	lin.hp = 2
	lin.max_hp = 2
	lin.hand_cards = [_card(910, 0, "肘"), _card(911, 0, "闪")]
	eng._start_turn()
	_check(lin.lin_origin_ids.size() == 2, "古一中：原有手牌快照 2 张（实际 %d）" % lin.lin_origin_ids.size())
	eng.pending_action = {}
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	var before: int = lin.hand_cards.size()
	r = eng.play_card("p0", 910, [] as Array[String], "dizhi")
	_check(bool(r.get("success", false)), "古一中：原有手牌当底盘（%s）" % r.get("message", ""))
	while eng._pending_type() == "await_nullify":
		eng.respond_nullify(eng.pending_action.ask_queue.front(),false)
	_check(lin.hand_cards.size() == before + 1, "底盘摸 2：手牌净 +1（%d→%d）" % [before, lin.hand_cards.size()])


func _borrow_qin_setup(blocked: bool = false) -> Object:
	## 陈子谦(p0)、持青龙偃月刀的刘备(p1)、借刀的周瑜(p2)、凑座位的张飞(p3)。
	## 默认座位排成 p0-p3-p1-p2：刘备离陈子谦 2 格，不吃【Big胆】，借来的刀能打到；
	## blocked=true 时排成 p0-p1-p3-p2：刘备紧邻陈子谦，出肘会被【Big胆】拒绝。
	## 陈子谦已有 1 个「秦」且无【闪】：借来的这一刀会走到伤害入口的【冰冰冰】。
	var eng = _make(["陈子谦", "刘备", "周瑜", "张飞"])
	for pid in ["p0", "p1", "p2", "p3"]:
		var p = eng.players[pid]
		p.hand_cards.clear()
		p.equipment["weapon"] = {}
		p.equipment["armor"] = {}
		p.judge_area.clear()
	eng.seat_order.clear()
	for pid in (["p0", "p1", "p3", "p2"] if blocked else ["p0", "p3", "p1", "p2"]):
		eng.seat_order.append(pid)
	var chen = eng.players["p0"]
	var holder = eng.players["p1"]
	var borrower = eng.players["p2"]
	chen.qin_marks = 1
	chen.hp = chen.max_hp
	holder.equipment["weapon"] = {"card_id": 700, "suit": 0, "number": 1,
			"card_type": CARD.CardType.EQUIPMENT, "kind": 0, "name": "青龙偃月刀",
			"attack_range": 3}
	holder.hand_cards = [{"card_id": 701, "suit": 0, "number": 2,
			"card_type": CARD.CardType.BASIC, "kind": CARD.BasicKind.ATTACK, "name": "肘"}]
	borrower.hand_cards = [{"card_id": 702, "suit": 0, "number": 3,
			"card_type": CARD.CardType.STRATAGEM,
			"kind": CARD.StratagemKind.BORROW_SWORD, "name": "借刀杀人"}]
	eng.current_player_id = "p2"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": "p2"}
	return eng


func _test_big_dan_engine_paths() -> void:
	## 1）丈八蛇矛把两张牌当【肘】：射程内不能选陈子谦。
	var eng = _make(["陈子谦", "刘备"])
	var chen = eng.players["p0"]
	var liu = eng.players["p1"]
	chen.hand_cards.clear()
	chen.equipment["armor"] = {}
	liu.equipment["weapon"] = {"card_id": 800, "suit": 0, "number": 1, "card_type": 2,
			"kind": 0, "name": "丈八蛇矛", "attack_range": 3}
	liu.hand_cards = [{"card_id": 801, "suit": 1, "number": 2, "card_type": 0,
			"kind": 1, "name": "闪"}, {"card_id": 802, "suit": 1, "number": 3, "card_type": 0,
			"kind": 1, "name": "闪"}]
	liu.attack_used = 0
	eng.pending_action = {"type": "await_play", "player": "p1"}
	eng.current_player_id = "p1"
	var before_hp: int = int(chen.hp)
	var r: Dictionary = eng.use_zhangba("p1", [801, 802] as Array[int], ["p0"] as Array[String])
	_check(not bool(r.get("success", false)), "丈八蛇矛射程内不能肘陈子谦")
	_check(str(r.get("message", "")).find("Big胆") != -1, "丈八蛇矛被拒时说明 Big胆")
	_check(liu.hand_cards.size() == 2, "丈八蛇矛被拒后两张牌没有被消耗")
	_check(int(liu.attack_used) == 0, "丈八蛇矛被拒后不占出肘次数")
	_check(int(chen.hp) == before_hp, "丈八蛇矛被拒后陈子谦不掉血")
	_check(str(eng.pending_action.get("type", "")) == "await_play", "丈八蛇矛被拒后仍停在出牌窗口")

	## 2）G011 要求先验证禁选。首次拒绝不消费，换成合法目标才可交武器。
	eng = _borrow_qin_setup(true)
	r = eng.play_card("p2",702,["p1","p0"] as Array[String])
	var ok: bool = bool(r.get("success",false))
	_check(not ok and str(r.get("message","")).contains("Big胆"),"借刀被禁选时在命令前拒绝")
	_check(eng.players["p2"].hand_cards.size()==1 and eng.players["p2"].hand_cards[0].card_id==702,"预检失败保留借刀")
	_check(eng.players["p1"].hand_cards.size()==1 and not eng.players["p1"].equipment.weapon.is_empty(),"未扣肘或武器")
	_check(eng._pending_type()=="await_play","仍可选择合法目标")
	r = eng.play_card("p2",702,["p1","p3"] as Array[String])
	_check(r.success and eng._pending_type()=="await_borrow_sword","重选后正常询问持刀者")
	r = eng.respond_borrow_sword("p1", -1)
	_check(bool(r.get("success", false)), "借刀改选交武器成功")
	_check(eng.players["p2"].hand_cards.size() == 1, "借刀者拿到武器")
	_check(str(eng.pending_action.get("type", "")) == "await_play", "借刀交武器后回到借刀者出牌窗口")

	## 3）借刀的那一刀若触发【冰冰冰】，三种选择都必须把出牌窗口还回来，
	##    不能停在空 pending 上让真人/机器人无牌可出。
	for choice in ["cancel", "none", "accept"]:
		eng = _borrow_qin_setup()
		chen = eng.players["p0"]
		ok = bool(eng.play_card("p2", 702, ["p1", "p0"] as Array[String]).get("success", false))
		_check(ok, "借刀冰冰冰[%s]：借刀打出" % choice)
		r = eng.respond_borrow_sword("p1", 701)
		_check(bool(r.get("success", false)), "借刀冰冰冰[%s]：持刀者出肘" % choice)
		_check(str(eng.pending_action.get("type", "")) == "await_qin",
				"借刀冰冰冰[%s]：借来的肘进入冰冰冰询问（实际 %s）" % [choice, eng.pending_action.get("type", "")])
		before_hp = int(chen.hp)
		r = eng.respond_qin("p0", choice)
		_check(bool(r.get("success", false)), "借刀冰冰冰[%s]：响应成功（%s）" % [choice, r.get("message", "")])
		_check(eng.phase == ENGINE.GamePhase.PLAYING, "借刀冰冰冰[%s]：对局仍在进行" % choice)
		_check(str(eng.pending_action.get("type", "")) == "await_play",
				"借刀冰冰冰[%s]：响应后回到出牌窗口（实际 %s）" % [choice, eng.pending_action.get("type", "")])
		_check(str(eng.pending_action.get("player", "")) == "p2", "借刀冰冰冰[%s]：轮到借刀者继续出牌" % choice)
		if choice == "cancel":
			_check(int(chen.hp) == before_hp, "借刀冰冰冰[cancel]：抵消后陈子谦不掉血")
		else:
			_check(int(chen.hp) < before_hp, "借刀冰冰冰[%s]：按选择结算后陈子谦受了伤" % choice)
