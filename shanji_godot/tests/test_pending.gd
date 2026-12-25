extends SceneTree
## 待结算牌展示：只追踪“杀/锦囊这类还在结算中的主动牌”，
## 响应牌（闪、大台北、烦死了、垫脚/借刀里的肘）不该挂在桌面中央。
## 运行：godot --headless --path . --script res://tests/test_pending.gd

const ENGINE := preload("res://scripts/core/game_engine.gd")
const TABLE_SCENE := "res://scenes/ui/game_table.tscn"

var _fails: Array[String] = []


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS: ", label)
	else:
		print("FAIL: ", label)
		_fails.append(label)


func _mk(cid: int, ctype: int, kind: int, cname: String, suit: int = 1, number: int = 7) -> Dictionary:
	return {"card_id": cid, "suit": suit, "number": number,
			"card_type": ctype, "kind": kind, "name": cname, "attack_range": 0}


func _engine() -> GameEngine:
	var eng: GameEngine = ENGINE.new()
	var heroes := ["孙权", "甘宁", "黄盖", "大乔"]
	for i in 4:
		eng.add_player("p%d" % i, "玩家%d" % i)
	eng.start_game({"p0": heroes[0], "p1": heroes[1], "p2": heroes[2], "p3": heroes[3]}, true)
	eng.phase = ENGINE.GamePhase.PLAYING
	eng.current_player_id = "p0"
	eng.turn_phase = ENGINE.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": "p0"}
	eng.resolving_cards = []
	eng.discard_pile.clear()
	for pid in eng.seat_order:
		(eng.players[pid] as GameEngine.PlayerState).hand_cards = []
		(eng.players[pid] as GameEngine.PlayerState).attack_used = 0
	(eng.players["p0"] as GameEngine.PlayerState).attack_used = 0
	return eng


func _give(eng: GameEngine, pid: String, card: Dictionary) -> void:
	(eng.players[pid] as GameEngine.PlayerState).hand_cards.append(card)


func _names(eng: GameEngine) -> Array:
	var out: Array = []
	for rec in eng.resolving_cards:
		out.append(String((rec.get("card", {}) as Dictionary).get("name", "")))
	return out


func _has_discard(eng: GameEngine, cid: int) -> bool:
	for card in eng.discard_pile:
		if int(card.get("card_id", -1)) == cid:
			return true
	return false


func _init() -> void:
	await process_frame
	_check_attack_and_dodge()
	_check_duel_and_nullify()
	_check_delayed_trick()
	await _check_table_display()
	print("\n==== %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


func _check_attack_and_dodge() -> void:
	var eng := _engine()
	# 大乱斗会随机洗座。固定相邻座位，让无武器的 p0 确实能够对 p1 出肘。
	eng.seat_order.assign(["p0", "p1", "p2", "p3"])
	_give(eng, "p0", _mk(900, 0, 0, "肘"))
	_give(eng, "p1", _mk(901, 0, 1, "闪"))
	var invalid := eng.play_card("p0", 900, ["p2"])
	check(not invalid.get("success", false) and eng.recent_plays.is_empty(), "超出攻击范围不播放出牌动画")
	var r: Dictionary = eng.play_card("p0", 900, ["p1"])
	check(bool(r.get("success", false)), "出肘成功并挂起响应")
	check(eng._pending_type() == "await_dodge", "进入 await_dodge")
	check(_names(eng) == ["肘"], "待结算只挂出【肘】，不含【闪】：%s" % str(_names(eng)))
	check(not eng.resolving_cards.is_empty() and bool(eng.resolving_cards[0].get("to_discard", false)),
			"【肘】已进弃牌堆但标为 to_discard")
	var state: Dictionary = eng.get_game_state("")
	check((state.get("resolving_cards", []) as Array).size() == 1, "状态包带出 resolving_cards")
	var r2: Dictionary = eng.respond_dodge("p1", 901)
	check(bool(r2.get("success", false)), "打出闪响应成功")
	check(eng.recent_plays.size() == 2 and eng.recent_plays[0]["targets"] == ["p1"]
			and eng.recent_plays[0]["cards"][0]["card_id"] == 900
			and eng.recent_plays[1]["response"] and eng.recent_plays[1]["targets"].is_empty()
			and eng.recent_plays[1]["cards"][0]["card_id"] == 901, "先出肘，再叠放不连线的响应闪")
	check(eng.resolving_cards.is_empty(), "响应结算完清空待结算")
	check(_has_discard(eng, 900) and _has_discard(eng, 901), "肘和闪都进了弃牌堆")
	check(not eng.resolving_cards.any(func(rec): return String((rec.get("card", {}) as Dictionary).get("name", "")) == "闪"),
			"闪从未挂进待结算列表")


func _check_duel_and_nullify() -> void:
	var eng := _engine()
	_give(eng, "p0", _mk(950, 1, 0, "垫脚", 0, 7))
	_give(eng, "p0", _mk(953, 0, 0, "肘"))
	_give(eng, "p1", _mk(951, 0, 0, "肘"))
	_give(eng, "p1", _mk(952, 0, 0, "肘"))
	var r: Dictionary = eng.play_card("p0", 950, ["p1"])
	check(bool(r.get("success", false)) and eng._pending_type() == "await_duel", "垫脚进入 await_duel")
	check(_names(eng) == ["垫脚"], "垫脚窗口只挂【垫脚】：%s" % str(_names(eng)))
	var r2: Dictionary = eng.respond_duel("p1", 951)
	check(bool(r2.get("success", false)), "p1 打出第一张肘")
	check(eng.recent_plays.back().get("response", false) and eng.recent_plays.back()["targets"].is_empty(),
			"决斗出肘只播放响应动画")
	check(eng._pending_type() == "await_duel" and str(eng.pending_action.get("current", "")) == "p0", "垫脚继续等 p0 响应")
	check(_names(eng) == ["垫脚"], "响应打出的【肘】不挂到中央：%s" % str(_names(eng)))
	var r3: Dictionary = eng.respond_duel("p0", -1)
	check(bool(r3.get("success", false)), "p0 不出肘，垫脚结束")
	check(eng.resolving_cards.is_empty(), "垫脚结算完清空待结算")
	check(_has_discard(eng, 950) and _has_discard(eng, 951), "垫脚和响应肘进弃牌堆")

	var eng2 := _engine()
	_give(eng2, "p0", _mk(960, 1, 0, "垫脚", 0, 7))
	_give(eng2, "p1", _mk(961, 1, 8, "烦死了", 0, 10))
	var r4: Dictionary = eng2.play_card("p0", 960, ["p1"])
	check(bool(r4.get("success", false)) and eng2._pending_type() == "await_nullify", "有烦死了时进入 await_nullify")
	check(_names(eng2) == ["垫脚"], "无懈窗口只挂原锦囊【垫脚】：%s" % str(_names(eng2)))
	var r5: Dictionary = eng2.respond_nullify("p1", true, 961)
	check(bool(r5.get("success", false)), "打出烦死了抵消垫脚")
	check(eng2.recent_plays.back().get("response", false) and eng2.recent_plays.back()["cards"][0].card_id == 961,
			"无懈实际出牌进入出牌区")
	check(eng2.resolving_cards.is_empty(), "抵消后清空待结算")
	check(_has_discard(eng2, 960) and _has_discard(eng2, 961), "被抵消的垫脚和烦死了进弃牌堆")


func _check_delayed_trick() -> void:
	var eng := _engine()
	_give(eng, "p0", _mk(970, 1, 10, "音游", 0, 6))
	## 先把 p1 的响应队列看住：没有烦死了 -> 直接进判定区。
	var r: Dictionary = eng.play_card("p0", 970, ["p1"])
	check(bool(r.get("success", false)), "使用音游成功")
	check(eng.resolving_cards.is_empty(), "延时锦囊直接落进判定区后清空待结算")
	check(eng.players["p1"].judge_area.any(func(c): return int(c.get("card_id", -1)) == 970),
			"音游进入 p1 判定区")
	check(not _has_discard(eng, 970), "音游没有进弃牌堆")

	## 有烦死了时，音游在无懈窗口里不算弃牌堆里的牌（to_discard=false）。
	var eng2 := _engine()
	_give(eng2, "p0", _mk(971, 1, 10, "音游", 0, 6))
	_give(eng2, "p1", _mk(972, 1, 8, "烦死了", 0, 10))
	var r2: Dictionary = eng2.play_card("p0", 971, ["p1"])
	check(bool(r2.get("success", false)) and eng2._pending_type() == "await_nullify", "音游进入无懈窗口")
	var recs: Array = eng2.resolving_cards
	check(recs.size() == 1 and not bool((recs[0] as Dictionary).get("to_discard", true)),
			"判定区窗口中的音游标记为不进弃牌堆")
	var r3: Dictionary = eng2.respond_nullify("p1", true, 972)
	check(bool(r3.get("success", false)), "烦死了抵消音游")
	check(_has_discard(eng2, 971) and _has_discard(eng2, 972), "被抵消的音游和烦死了进弃牌堆")


func _check_table_display() -> void:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		_fails.append("无法加载 %s" % TABLE_SCENE)
		return
	var table := packed.instantiate()
	table.call("setup_single_player", "测试待结算", "关羽", 1)
	root.add_child(table)
	await process_frame
	var eng = table.get("engine")
	var fx = table.get("_fx")
	if eng == null or fx == null:
		_fails.append("牌桌未生成引擎或特效层")
		table.queue_free()
		return
	eng.set("resolving_cards", [{
		"player_id": "local_player",
		"player_name": "测试待结算",
		"card": _mk(880, 0, 0, "肘"),
		"to_discard": true,
	}])
	table.call("_refresh")
	await process_frame
	check((fx.get("_pending") as Array).size() == 1, "牌桌中央显示 1 张待结算牌")
	check(not bool(fx.get("_plaques").visible), "有待结算牌时隐藏文本牌，避免重叠")
	check(bool(fx.call("pending_covers", "local_player", "肘")), "pending_covers 识别待结算牌")
	var state: Dictionary = eng.get_game_state("local_player")
	var shown_count: int = table.call("_discard_count", state)
	var pile_count: int = (state.get("discard_pile", []) as Array).size()
	check(shown_count == maxi(0, pile_count - 1), "顶部弃牌数不把还在中央的牌算进去")
	eng.set("resolving_cards", [])
	table.call("_refresh")
	await process_frame
	check((fx.get("_pending") as Array).is_empty(), "结算后待结算列表清空")
	check(bool(fx.get("_plaques").visible), "结算后文本牌恢复显示")
	table.queue_free()
	await process_frame
