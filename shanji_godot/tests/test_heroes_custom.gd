extends SceneTree
## 自创武将（神·薛祺畅 / 王熠）的规则单测：只测新钩子，不碰原有金标准流程。

const ENGINE := preload("res://scripts/core/game_engine.gd")
const CARD := preload("res://scripts/core/card_data.gd")

var _fails := 0


func _init() -> void:
	_test_kamisama()
	_test_ban_yi()
	_test_ban_yi_immediate()
	_test_wang_yi()
	_test_bingwang()
	_test_conversion()
	_test_shen_gate()
	_test_yuxin()
	_test_shen_mode()
	_test_zhangba_limit()
	_test_music_cue()
	_test_spade_nullify()
	_test_club_trick_not_auto_attack()
	_test_quanneng_optional()
	if _fails == 0:
		print("==== custom heroes: 0 failures ====")
		quit(0)
	else:
		print("==== custom heroes: %d failures ====" % _fails)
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
	var ok: bool = eng.start_game(choices, true, {}, false, false)
	_check(ok, "开局")
	return eng


func _card(id: int, suit: int, number: int, type: int, kind: int, name: String) -> Dictionary:
	return {"card_id": id, "suit": suit, "number": number,
			"card_type": type, "kind": kind, "name": name}


func _test_kamisama() -> void:
	var eng = _make(["神·薛祺畅", "刘备"])
	var xue = eng.players["p0"]
	var liu = eng.players["p1"]
	_check(xue.hp == 1 and xue.max_hp == 1, "薛祺畅 1 血")
	eng._deal_damage(liu, xue, 3)
	## kamisama 封顶 1 点：1 血接 1 点会进濒死，随后摸一张（濒死）再判死/求桃。
	_check(xue.is_dying or not xue.is_alive, "薛祺畅挨 1 点就濒死")
	## 没人救就会阵亡、手牌进弃牌堆，所以查日志里那一行，而不是查手牌数。
	_check(str(eng.game_log).contains("kamisama"), "kamisama 濒死摸牌记录")


func _test_ban_yi() -> void:
	var eng = _make(["神·薛祺畅", "刘备"])
	var xue = eng.players["p0"]
	xue.hand_cards.clear()
	eng.phase = ENGINE.GamePhase.PLAYING
	## 薛祺畅自己的回合里当然不补牌；把回合交给刘备，他才算「回合外」。
	eng.current_player_id = "p0"
	eng._advance_turn()
	_check(xue.hand_cards.size() == 3, "般一把回合外的薛祺畅补到 3 张（实际 %d）" % xue.hand_cards.size())


func _test_ban_yi_immediate() -> void:
	var eng = _make(["神·薛祺畅", "刘备", "周瑜"])
	var xue = eng.players["p0"]
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p1"
	xue.hand_cards = xue.hand_cards.slice(0, 1)
	var before: int = xue.hand_cards.size()
	eng.get_game_state("p0")
	_check(xue.hand_cards.size() == 3,
			"回合外手牌一少就立刻补到 3（%d → %d）" % [before, xue.hand_cards.size()])


func _test_wang_yi() -> void:
	var eng = _make(["王熠", "刘备"])
	var wy = eng.players["p0"]
	wy.hp = 1
	_check(eng._effective_attack_range(wy, "p1") == 99, "1 血王熠肘无距离限制")
	wy.hp = 4
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng._enter_play()
	_check(wy.wang_active and wy.distance_to("p1", eng.seat_order, eng.players) == 1, "王熠出牌阶段距离修正")


func _test_bingwang() -> void:
	var eng = _make(["王熠", "刘备"])
	var wy = eng.players["p0"]
	var liu = eng.players["p1"]
	liu.hp = 1
	liu.equipment["weapon"] = _card(900, 0, 1, 3, 0, "青龙偃月刀")
	wy.hand_cards = [
		_card(1, 0, 1, 0, 0, "肘"),
		_card(2, 1, 2, 0, 1, "闪"),
		_card(3, 2, 3, 0, 2, "大台北"),
	]
	eng.current_player_id = "p0"
	eng._enter_play()
	liu.hand_cards.clear()
	liu.hand_cards.append(_card(4, 1, 2, 0, 1, "闪"))
	_check(eng.play_card("p0",1,["p1"] as Array[String]).success, "王熠出肘")
	_check(eng.pending_action.get("skill") == "兵王","选择扣牌")
	_check(eng.use_skill("p0","响应技能",{"skill":"兵王","ids":[2],"accept":true}).success,"选一张手牌")
	_check(wy.hand_cards.size() == 1, "使用肘并扣了一张")
	eng.respond_dodge("p1",4)
	_check(eng._bingwang.has("p1"), "扣置记录挂在目标身上")
	## 【兵王】的归还在「出牌阶段结束」——也就是 end_turn 里，而不是 _finish_turn 之后。
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng.end_turn("p0")
	_check(wy.hand_cards.size() == 1 and not eng._find_hand_card(liu,2).is_empty(),"出牌阶段结束扣牌归武器持有者")


func _test_conversion() -> void:
	var eng = _make(["神·薛祺畅", "刘备"])
	eng.shen_mode = true
	var xue = eng.players["p0"]
	_check(eng._can_use_as_attack(xue, _card(10, CARD.Suit.CLUBS, 5, 0, 0, "肘")), "梅花当肘")
	_check(eng._can_use_as_dodge(xue, _card(11, CARD.Suit.DIAMONDS, 5, 0, 1, "闪")), "方片当闪")
	xue.hp = 1
	_check(eng._is_peach_card(xue, _card(12, CARD.Suit.HEARTS, 5, 0, 2, "大台北")), "红桃当大台北")


func _test_yuxin() -> void:
	var eng = _make(["余鑫", "刘备"])
	var yu = eng.players["p0"]
	_check(yu.hero_name == "余鑫", "余鑫上场")
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	_check(not eng._attack_limit_reached(yu), "肘宗师：第一刀可用")
	yu.attack_used = 1
	_check(not eng._attack_limit_reached(yu), "肘宗师：第二刀可用")
	yu.attack_used = 2
	_check(eng._attack_limit_reached(yu), "两刀之后才到头")
	yu.attack_used = 0
	yu.hand_cards = [
		_card(21, 0, 3, 0, 0, "肘"),
		_card(23, 0, 5, 0, 0, "肘"),
		_card(22, 1, 7, 0, 1, "闪"),
	]
	eng.players["p1"].hand_cards.clear()
	var r: Dictionary = eng.use_skill("p0", "肘击", {"target": "p1", "cards": [21, 23]})
	_check(bool(r.get("success", false)), "肘击发动成功（%s）" % r.get("message", ""))
	_check(yu.zhouji_used, "肘击本回合标记")
	_check(yu.hand_cards.size() == 1, "两张【肘】都弃掉了")
	## 刘备手里清空了，没有【闪】可响应时这套会当场结算：基础 1 + 多带一张 1 = 2。
	_check(eng.players["p1"].hp == 2, "多带一张【肘】伤害 2 点（实际 %d）" % eng.players["p1"].hp)
	_check(yu.attack_used == 0, "肘击走技能名额，不占普通出肘次数")
	eng.pending_action = {}
	_check(not bool(eng.use_skill("p0", "肘击", {"target": "p1"}).get("success", true)),
			"同一回合第二次肘击被拒")


func _test_quanneng_optional() -> void:
	## 全能的神是可选技：不传 use_as 时，红桃装备/锦囊必须按原牌生效。
	var eng = _make(["神·薛祺畅", "刘备"])
	eng.shen_mode = true
	var xue = eng.players["p0"]
	xue.max_hp = 2
	xue.hp = 1
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng.pending_action = {}
	xue.hand_cards = [
		{"card_id": 31, "suit": CARD.Suit.HEARTS, "number": 5,
				"card_type": CARD.CardType.EQUIPMENT, "kind": 0, "name": "青龙偃月刀"},
	]
	var r: Dictionary = eng.play_card("p0", 31, [] as Array[String])
	_check(bool(r.get("success", false)), "受伤时红桃装备按原牌使用（%s）" % r.get("message", ""))
	_check(String(xue.equipment["weapon"].get("name", "")) == "青龙偃月刀", "武器装上而不是被吃成桃")
	_check(xue.hp == 1, "原牌使用不回血")

	## 明确选「当大台北」才回血、才弃牌。
	var eng2 = _make(["神·薛祺畅", "刘备"])
	eng2.shen_mode = true
	var xue2 = eng2.players["p0"]
	xue2.max_hp = 2
	xue2.hp = 1
	eng2.phase = ENGINE.GamePhase.PLAYING
	eng2.current_player_id = "p0"
	eng2.turn_phase = ENGINE.TurnPhase.PLAY
	eng2.pending_action = {}
	xue2.hand_cards = [
		{"card_id": 41, "suit": CARD.Suit.HEARTS, "number": 9,
				"card_type": CARD.CardType.STRATAGEM, "kind": 0, "name": "烦死了"},
	]
	_check(eng2._peach_convert_tag(xue2, xue2.hand_cards[0], "nullification") == "全能的神",
			"红桃锦囊可当大台北")
	xue2.hp = 1
	var r2: Dictionary = eng2.play_card("p0", 41, [] as Array[String], "peach")
	_check(bool(r2.get("success", false)), "选了当大台北才结算（%s）" % r2.get("message", ""))
	_check(xue2.hp == 2, "当大台北使用回 1 点血")


func _test_shen_mode() -> void:
	## 神模式在 UI 层按花色选 use_as；引擎这一侧要能接住「梅花牌当肘」。
	var eng = _make(["神·薛祺畅", "刘备"])
	eng.shen_mode = true
	var xue = eng.players["p0"]
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	xue.hand_cards = [
		_card(31, CARD.Suit.CLUBS, 4, 3, 0, "仁王盾"),
		_card(32, CARD.Suit.SPADES, 5, 0, 0, "肘"),
	]
	## 刘备手里有【闪】就会先挂 await_dodge，伤害要等响应完才落地；先把他清空。
	eng.players["p1"].hand_cards.clear()
	var sm_targets: Array[String] = ["p1"]
	var r: Dictionary = eng.play_card("p0", 31, sm_targets, "attack")
	_check(bool(r.get("success", false)), "梅花装备当肘打出（%s）" % r.get("message", ""))
	_check(eng.players["p1"].hp == 3, "当肘造成 1 点伤害（实际 %d）" % eng.players["p1"].hp)


func _test_spade_nullify() -> void:
	var eng = _make(["神·薛祺畅", "刘备"])
	eng.shen_mode = true
	var xue = eng.players["p0"]
	var spade: Dictionary = _card(41, CARD.Suit.SPADES, 7, 2, 0, "音游")
	xue.hand_cards = [spade]
	_check(eng._can_use_as_nullification(xue, spade), "黑桃可以当【烦死了】")
	_check(eng._holds_nullification("p0"), "握黑桃的薛祺畅会进无懈询问名单")
	var other: Dictionary = _card(42, CARD.Suit.SPADES, 8, 2, 0, "跑操")
	_check(not eng._can_use_as_nullification(eng.players["p1"], other),
			"别的武将黑桃不能当无懈")


func _test_club_trick_not_auto_attack() -> void:
	## 神模式关着：梅花【垫脚】必须还是锦囊，不能被当成【肘】。
	var eng = _make(["神·薛祺畅", "刘备"])
	var xue = eng.players["p0"]
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	xue.hand_cards = [_card(51, CARD.Suit.CLUBS, 6, 2, 0, "垫脚")]
	var liu = eng.players["p1"]
	liu.hand_cards.clear()
	var trick_targets: Array[String] = ["p1"]
	var r: Dictionary = eng.play_card("p0", 51, trick_targets, "")
	_check(bool(r.get("success", false)), "梅花锦囊按原牌打出（%s）" % r.get("message", ""))
	_check(xue.attack_used == 0, "打锦囊不占出肘次数")


func _test_shen_gate() -> void:
	## 关模式时四色都不许再「视为」：规则侧和 UI 侧要一起关。
	var eng = _make(["神·薛祺畅", "刘备"])
	eng.shen_mode = false
	var xue = eng.players["p0"]
	_check(not eng._can_use_as_attack(xue, _card(50, CARD.Suit.CLUBS, 3, 3, 0, "八卦阵")),
			"关模式：梅花装备不能当肘")
	_check(not eng._can_use_as_dodge(xue, _card(51, CARD.Suit.DIAMONDS, 3, 3, 0, "仁王盾")),
			"关模式：方片装备不能当闪")
	_check(not eng._can_use_as_nullification(xue, _card(52, CARD.Suit.SPADES, 3, 3, 0, "八卦阵")),
			"关模式：黑桃装备不能当无懈")
	xue.hp = 1
	xue.max_hp = 4
	_check(not eng._is_peach_card(xue, _card(53, CARD.Suit.HEARTS, 3, 3, 0, "仁王盾")),
			"关模式：红桃装备不能当桃")
	eng.shen_mode = true
	_check(eng._can_use_as_attack(xue, _card(54, CARD.Suit.CLUBS, 3, 3, 0, "八卦阵")),
			"开模式：梅花装备能当肘")


func _test_zhangba_limit() -> void:
	var eng = _make(["关羽", "刘备"])
	var guan = eng.players["p0"]
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	guan.equipment["weapon"] = _card(41, 0, 1, 3, 0, "丈八蛇矛")
	guan.equipment["weapon"]["attack_range"] = 3
	guan.hand_cards = [
		_card(42, CARD.Suit.CLUBS, 3, 0, 0, "肘"),
		_card(43, CARD.Suit.SPADES, 4, 0, 0, "肘"),
	]
	eng.players["p1"].hand_cards.clear()
	var ids: Array = [42, 43]
	var tg: Array[String] = ["p1"]
	var r: Dictionary = eng.use_zhangba("p0", ids, tg)
	_check(bool(r.get("success", false)), "蛇矛打出（%s）" % r.get("message", ""))
	_check(guan.attack_used == 1, "蛇矛计入本回合出肘次数（实际 %d）" % guan.attack_used)
	_check(eng._attack_limit_reached(guan), "蛇矛之后普通出肘被封")
	_check(not eng.zhangba_ready(guan), "蛇矛之后不能再蛇矛")
	eng.pending_action = {}
	var again: Array = [1, 2]
	_check(not bool(eng.use_zhangba("p0", again, tg).get("success", true)), "第二把蛇矛被拒")


func _test_music_cue() -> void:
	var eng = ENGINE.new()
	for i in 4:
		eng.add_player("p%d" % i, "玩家%d" % i)
	var forced := {"p0": 0, "p1": 1, "p2": 2, "p3": 2}
	var ok: bool = eng.start_game({"p0": "刘备", "p1": "关羽", "p2": "张飞", "p3": "赵云"},
			false, forced, false, false)
	_check(ok, "音乐测试开 4 人身份局")
	_check(eng.music_cue("p0") == "", "四人健在时不切歌")
	eng.players["p2"].is_alive = false
	_check(eng.music_cue("p3") == "underground", "反贼只剩一人：翻盘曲")
	_check(eng.music_cue("p0") == "", "主公侧三人不受影响")
	eng.players["p1"].is_alive = false
	_check(eng.music_cue("") == "rain" and eng.music_cue("p3") == "rain", "一挑一：全场雨爱")
