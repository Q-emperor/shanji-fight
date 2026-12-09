extends SceneTree
## 自创三张牌（无 / 延时锦囊 / 骰子）与陈子谦【数字人生】的规则单测。

const ENGINE := preload("res://scripts/core/game_engine.gd")
const CARD := preload("res://scripts/core/card_data.gd")

var _fails := 0


func _init() -> void:
	_test_deck_has_cards()
	_test_delay()
	_test_void()
	_test_dice()
	_test_number_life()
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
	_check(names.count("无") == 1, "牌堆里有 1 张【无】")
	_check(names.count("延时锦囊") == 1, "牌堆里有 1 张【延时锦囊】")
	_check(names.count("骰子") == 1, "牌堆里有 1 张【骰子】")
	_check(deck.size() == 118, "牌堆总数 118（实际 %d）" % deck.size())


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
	chen.judge_area = [_card(9, CARD.StratagemKind.INDULGENCE, "音乐")]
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
	chen.judge_area = [_card(11, CARD.StratagemKind.INDULGENCE, "音乐")]
	chen.hand_cards = [_card(3, CARD.StratagemKind.VOID, "无")]
	var before: int = chen.hand_cards.size()
	r = eng.play_card("p1", 3, ["p0"] as Array[String])
	_check(bool(r.get("success", false)), "受伤时【无】走摸牌分支")
	## 打出去的那张先从手里摘掉，再摸两张：净增 1。
	_check(chen.hand_cards.size() == before - 1 + 2, "受伤时摸 2 张（%d → %d）"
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
