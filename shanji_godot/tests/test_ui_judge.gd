extends SceneTree
## 桌面 UI 对新增机制的反应：判定区显示、【音乐】需要选目标、【家委会】选牌面板。
## 运行：godot --headless --path . --script res://tests/test_ui_judge.gd

const TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const HUMAN := "local_player"

var _fails: Array[String] = []


func _init() -> void:
	await process_frame
	var table := _make_table("测试谦", "张飞", 2)
	if table == null:
		print("==== ui judge: 1 failure (场景无法实例化) ====")
		quit(1)
		return
	await _check_zone(table)
	_check_judge_area(table)
	_check_indulgence_needs_target(table)
	_check_lightning_self_cast(table)
	await _check_harvest_panel(table)
	await _check_pick_card(table)

	print("==== ui judge: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


func _make_table(pname: String, hero: String, bot_count: int) -> Control:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		_fails.append("无法加载 %s" % TABLE_SCENE)
		return null
	var node := packed.instantiate()
	node.call("setup_single_player", pname, hero, bot_count)
	root.add_child(node)
	return node


func _engine(table: Control) -> GameEngine:
	return table.get("engine") as GameEngine


func _mk_card(cid: int, suit: int, number: int, name: String, ctype: int, kind: int) -> Dictionary:
	return {"card_id": cid, "suit": suit, "number": number,
			"card_type": ctype, "kind": kind, "name": name, "attack_range": 0}


## 判定区里有【音乐】时，玩家栏必须写出来，否则玩家不知道下回合会跳过出牌。
func _check_judge_area(table: Control) -> void:
	var eng := _engine(table)
	eng.get_player(HUMAN).judge_area = [
			_mk_card(900, 0, 6, "音游", CardData.CardType.STRATAGEM,
					CardData.StratagemKind.INDULGENCE)]
	table.call("_refresh")
	var rows: Dictionary = table.get("_player_rows")
	var texts := ""
	for pid in rows.keys():
		texts += _all_text(rows[pid] as Node)
	if not texts.contains("音游"):
		_fails.append("玩家栏没有显示判定区里的【音乐】：%s" % texts)


## 【音乐】是目标指向的延时锦囊：选中后要进入瞄准模式。
func _check_indulgence_needs_target(table: Control) -> void:
	var eng := _engine(table)
	var card := _mk_card(901, 2, 6, "音游", CardData.CardType.STRATAGEM,
			CardData.StratagemKind.INDULGENCE)
	eng.get_player(HUMAN).hand_cards.append(card)
	## 再点一次是取消选中，所以这里必须从「未选中」状态点下去。
	table.set("selected_card_id", -1)
	table.call("_on_card_clicked", 901)
	if not bool(table.get("targeting_mode")):
		_fails.append("选中【音乐】后没有进入选目标模式")
	table.call("_clear_aim")


## 【直升机】是自己的延时锦囊：不需要选目标，点出牌区后进入自己的判定区。
func _check_lightning_self_cast(table: Control) -> void:
	var eng := _engine(table)
	_set_my_play_turn(table, eng)
	eng.get_player(HUMAN).judge_area = []
	# 固定一张本人的反制牌，验证使用者也能回应，避免随机发牌影响结果。
	eng.get_player(HUMAN).hand_cards.append(_mk_card(903, 0, 8, "烦死了",
			CardData.CardType.STRATAGEM, CardData.StratagemKind.NULLIFICATION))
	var card := _mk_card(902, 0, 1, "直升机", CardData.CardType.STRATAGEM,
			CardData.StratagemKind.LIGHTNING)
	eng.get_player(HUMAN).hand_cards.append(card)
	table.set("selected_card_id", -1)
	table.call("_on_card_clicked", 902)
	if bool(table.get("targeting_mode")):
		_fails.append("【直升机】不该进入选目标模式")
	var playable: Array = table.call("_playable_card_ids", eng.get_game_state(HUMAN))
	if not 902 in playable:
		_fails.append("【直升机】没有被标成可打出：%s" % playable)
	table.call("_on_player_row_clicked", _click_event(), HUMAN)
	if int(table.get("selected_card_id")) != 902 or not eng.get_player(HUMAN).judge_area.is_empty():
		_fails.append("点本人不应提交【直升机】")
	(table.get("_play_zone") as Panel).gui_input.emit(_click_event())
	if eng._pending_type() == "await_nullify":
		_fails.append("放置直升机不得出现反制窗口")
	if eng.get_player(HUMAN).judge_area.is_empty():
		_fails.append("点击出牌区后【直升机】没有进判定区")


func _set_my_play_turn(table: Control, eng: GameEngine) -> void:
	eng.phase = GameEngine.GamePhase.PLAYING
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	eng.get_player(HUMAN).attack_used = 0
	table.call("_refresh")


func _click_event() -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	return ev


## 【家委会】结算时轮到本人：面板要亮出牌堆里的每一张供点击。
func _check_harvest_panel(table: Control) -> void:
	var eng := _engine(table)
	var pool: Array[Dictionary] = [
			_mk_card(910, 1, 4, "闪", CardData.CardType.BASIC, CardData.BasicKind.DODGE),
			_mk_card(911, 0, 8, "肘", CardData.CardType.BASIC, CardData.BasicKind.ATTACK)]
	eng.pending_action = {"type": "await_harvest", "user": HUMAN,
			"pool": pool, "queue": [HUMAN], "picker": HUMAN}
	table.call("_refresh")
	await process_frame

	var box := table.get("_response_box") as Control
	var labels := _all_text(box)
	if not labels.contains("家委会"):
		_fails.append("选牌面板没有标题：%s" % labels)
	var overlay := table.get("_harvest_overlay") as Control
	var shown := []
	if overlay != null:
		for node in overlay.find_children("*", "Control", true, false):
			if node.has_method("card_id") and node.is_visible_in_tree():
				shown.append(node.card_id())
	if shown != [910, 911]:
		_fails.append("家委会应按顺序显示两张候选牌，实际 %s" % str(shown))

	## 点第一张牌应当真的把牌收进手牌（引擎 → UI → 引擎闭环）
	var before := eng.get_player(HUMAN).hand_cards.size()
	table.call("_on_harvest_pick", 911)
	await process_frame
	if eng.get_player(HUMAN).hand_cards.size() != before + 1:
		_fails.append("点击亮牌后手牌没有增加")
	if eng.pending_action.get("type", "") == "await_harvest":
		_fails.append("选完牌后仍停留在 await_harvest")


func _all_text(node: Node) -> String:
	var out := ""
	for c in node.get_children():
		if c is Label:
			out += (c as Label).text + "|"
		elif c is RichTextLabel:
			out += (c as RichTextLabel).get_parsed_text() + "|"
		else:
			out += _all_text(c)
	return out


func _check_zone(table: Control) -> void:
	await process_frame
	var judge := table.get("_judge_zone") as Control
	var zone := table.get("_play_zone") as Control
	if not judge.visible or judge.get("face").visible or judge.size != Vector2(94, 126):
		_fails.append("判定区应默认空置")
	var r := judge.get_global_rect()
	var z := zone.get_global_rect()
	if not is_equal_approx(z.position.x - r.end.x, 16.0) or r.get_center().y != z.get_center().y:
		_fails.append("判定区未贴出牌区左侧居中")

func _check_pick_card(table: Control) -> void:
	var eng := _engine(table)
	var chip := table.get("_fx")._back_chip() as TextureRect
	if chip.texture != load("res://assets/cards/card_back.png") or chip.size != Vector2(54, 72):
		_fails.append("摸牌动画应使用对战牌背并保留原尺寸")
	chip.free()
	var target := eng.get_player("bot_0")
	target.hand_cards = [_mk_card(920, 1, 4, "闪", 0, 1)]
	target.equipment.weapon = _mk_card(921, 0, 8, "寒冰剑", 2, 0)
	eng._open_pick_card(HUMAN, target.player_id, "discard")
	table.call("_refresh")
	await process_frame
	var overlay: Control = table.get("_pick_overlay")
	if overlay == null:
		_fails.append("小测缺少中央选牌层")
		return
	var row := overlay.find_child("PickCards", true, false) as Control
	if row.get_global_rect().get_center().distance_to(table.get_global_rect().get_center()) > 2:
		_fails.append("小测选牌未居中 %s / %s" % [row.get_global_rect(), table.get_global_rect()])
	table.call("_refresh")
	if table.get("_pick_overlay") != overlay:
		_fails.append("刷新重复创建了小测面板")
	var back := row.get_child(0) as Button
	var equip = row.get_child(1).get_child(0)
	_check_pick_bounds(row)
	if back == null or not back.get_child(0).single_back or equip.card.name != "寒冰剑":
		_fails.append("小测应显示手牌背面和装备正面")
		return
	back.pressed.emit()
	if overlay.visible:
		_fails.append("小测选中后未关闭")
	var motion = table.get("_fx").get_node_or_null("ActivePlay_" + str(eng.recent_plays.back().seq))
	if motion == null or not motion.views[0].discarded or motion.views[0].card_id() != 920:
		_fails.append("小测选中后应展示带弃字的牌面")

	var zone = table.get("_judge_zone")
	zone.enqueue(_mk_card(922, 1, 4, "闪", 0, 1))
	zone.enqueue(_mk_card(923, 0, 8, "肘", 0, 0))
	zone.sync(eng, table.get("_deck_pile"), 0.2)
	if not zone.face.visible or zone.face.card_id() != 922 or not zone.face.get_global_rect().is_equal_approx(zone.get_global_rect()):
		_fails.append("即时判定牌未落在判定区")
	zone.sync(eng, table.get("_deck_pile"), 0.5)
	if zone.face.card_id() != 923:
		_fails.append("即时判定未按顺序展示")
	zone.sync(eng, table.get("_deck_pile"), 0.7)
	if zone.face.visible:
		_fails.append("即时判定结束应清空展示区")

	var batch := []
	for i in 12:
		batch.append(_mk_card(950 + i, 0, 8, "肘", 0, 0))
	eng.record_discard(target, batch)
	eng.record_discard(eng.get_player(HUMAN), [_mk_card(980, 1, 4, "闪", 0, 1)])
	table.call("_refresh")
	var queue: Array = table.get("_fx_dir")._discards
	if queue.size() != 4:
		_fails.append("连续弃置未按批次排队")
		return
	for count in [1, 10, 2, 1]:
		var current = queue.front()
		current._process(0.5)
		if not current.visible or current.views.size() != count:
			_fails.append("弃牌展示数量不匹配")
		var rects: Array[Rect2] = []
		for view in current.views:
			var rect: Rect2 = view.get_global_rect()
			for other in rects:
				if rect.intersects(other):
					_fails.append("弃牌展示相互遮挡")
			rects.append(rect)
		for waiting in queue.slice(1):
			if waiting.visible:
				_fails.append("后续弃牌提前覆盖展示")
		current._process(1.2)

	for i in 10:
		target.hand_cards.append(_mk_card(1000 + i, 1, 4, "闪", 0, 1))
	eng._open_pick_card(HUMAN, target.player_id, "discard")
	table.call("_refresh")
	await process_frame
	var grid := table.get("_pick_overlay").find_child("PickCards", true, false) as GridContainer
	_check_pick_bounds(grid)
	if grid.get_child(8).position.y <= grid.get_child(0).position.y:
		_fails.append("多张牌应换行展示")

	eng._open_pick_card(HUMAN, target.player_id, "steal")
	table.call("_refresh")
	await process_frame
	var steal := table.get("_pick_overlay") as Control
	grid = steal.find_child("PickCards", true, false) as GridContainer
	_check_pick_bounds(grid)
	if not _all_text(steal).contains("【融侨楼废墟】选择要获得的牌"):
		_fails.append("融侨楼废墟应使用居中获得牌提示")
	var hidden := grid.get_child(0) as Button
	var tile := hidden.get_child(0) as Control
	if not tile.get("single_back") or not hidden.get_global_rect().encloses(tile.get_global_rect()):
		_fails.append("融侨楼废墟应完整显示对战牌背")
	var before := eng.get_player(HUMAN).hand_cards.size()
	hidden.pressed.emit()
	if steal.visible or eng.get_player(HUMAN).hand_cards.size() != before + 1:
		_fails.append("融侨楼废墟应关闭选牌并获得所选手牌")


func _check_pick_bounds(grid: Control) -> void:
	var viewport_rect := (grid.get_parent() as Control).get_global_rect()
	for button in grid.get_children():
		var tile := button.get_child(0) as Control
		var rect := tile.get_global_rect()
		if rect.size != Vector2(90, 127) or not button.get_global_rect().encloses(rect) or not viewport_rect.encloses(rect):
			_fails.append("小测牌面被裁切 %s / %s" % [rect, viewport_rect])
