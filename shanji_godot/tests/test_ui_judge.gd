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
	await _check_reel(table)
	_check_judge_area(table)
	_check_indulgence_needs_target(table)
	_check_lightning_self_cast(table)
	await _check_harvest_panel(table)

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
	if (box as Control).get_child_count() < 2:
		_fails.append("选牌面板没有渲染牌面（只有 %d 个子节点）" % (box as Control).get_child_count())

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


func _check_reel(table: Control) -> void:
	await process_frame
	var reel := table.get("_judge_reel") as Control
	var zone := table.get("_play_zone") as Control
	if reel.visible or reel.size != Vector2(64, 73):
		_fails.append("滚轮应为 64×73 且默认隐藏")
	for suit in 4:
		for number in [1, 7, 13]:
			reel.call("sync", suit, number, 1.49)
			if reel.get("stopped"):
				_fails.append("滚轮过早停止")
			reel.call("sync", suit, number, 1.5)
			if not reel.get("stopped") or reel.get("center_suit") != suit \
					or int(reel.get("center_number")) != number:
				_fails.append("停下的花色/数字与判定不一致")
	var r := reel.get_global_rect()
	var z := zone.get_global_rect()
	if not is_equal_approx(z.position.x - r.end.x, 16.0) or r.get_center().y != z.get_center().y:
		_fails.append("判定滚轮未贴出牌区左侧居中")
	table.call("_refresh")
	if reel.visible:
		_fails.append("非判定阶段未收起滚轮")
