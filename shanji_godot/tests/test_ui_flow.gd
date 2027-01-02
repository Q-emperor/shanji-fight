extends SceneTree
## 游戏桌面 UI 逻辑自检（无头运行，不依赖真实点击）。
##
## 覆盖：开局构建 → 手牌渲染数量 → 选中/出牌 → 响应面板生成 →
##       结束回合/弃牌 → 响应倒计时 → 机器人推进 → 暂停与投票 → 聊天公屏 →
##       身份保密角标 → 马蹄形座位排布 → 座位牌按牌宽分档 → 问句不撑破布局 →
##       观战席只读渲染与接管入口 → 终局结算面板 → 联机桌面按服务器报文摆出整池牌
##       并把点牌响应发出去 →
##       武器主动技【蛇矛】的按钮显隐与「两张牌 + 一个目标」这条链 →
##       【画戟】一次点三名的攒名单 → 武器追加效果那句问话 →
##       周瑜【反间】「不挑牌、点人就发」与那四颗花色按钮 →
##       技能排只摆发动得了的按钮（突袭/国色/奇袭都不该有哑按钮）→
##       真实按下事件点手牌（牌控件自己也在被测之列）：点击出牌区确认、
##       【音乐】跳过出牌后的弃牌勾选与一次弃齐。
##
## 运行：godot --headless --path . --script res://tests/test_ui_flow.gd

const TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const HUMAN := "local_player"
## 联机用例里「我」的座位号：逐人包靠它认自己那一格。
const ON := "online_me"

var _fails: Array[String] = []
var _net_sent: Array[Dictionary] = []


func _eq(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])


func _init() -> void:
	await process_frame
	var table := _make_table("测试谦", "刘备", 4)
	if table == null:
		print("==== ui flow: 1 failure (场景无法实例化) ====")
		for f in _fails:
			print("  - ", f)
		quit(1)
		return

	_check_opening(table)
	await _check_row_layout(table)
	await _check_panel_blocks(table)
	await _check_two_skill_layout(table)
	_check_piles(table)
	_check_pile_events(table)
	_check_online_wording(table)
	_check_victory_rematch()
	_check_attack_voice()
	_check_target_marks()
	_check_zhangba_ui()
	_check_halberd_ui()
	_check_borrow_sword_ui()
	_check_weapon_choice_prompt()
	_check_axe_discard_pick()
	_check_double_click_play()
	_check_discard_multi_pick()
	_check_indulgence_discard_click()
	_check_seat_strips()
	_check_fanjian_ui()
	_check_skill_button_row()
	_check_seat_row()
	_check_badge_fit()
	_check_turn_focus()
	await _check_play_and_end_turn(table)
	_check_response_panel(table)
	_check_harvest_online()
	_check_layout_width(table)
	_check_prompt_countdown(table)
	_check_nullify_auto_skip(table)
	_check_bot_pacing()
	_check_pause()
	await _check_chat()
	await _check_roles_secret()
	_check_spectate()
	await _check_full_game(table)
	## 自对弈加速跳过了动画时间。最后一批牌落地后，堆顶和数量都要追上引擎。
	var pages := maxi(1, table.get("_fx_dir")._discards.size())
	var timeout := create_timer(pages * (load("res://scripts/ui/play_motion.gd").TOTAL + 0.15))
	while not table.get("_fx_dir").in_flight.is_empty() and timeout.time_left > 0:
		await process_frame
	_eq("结算后没有残留飞牌", table.get("_fx_dir").in_flight.size(), 0)
	_check_piles(table, true)
	await _check_keyboard_sfx()

	print("==== ui flow: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


## 机器人固定拿「没有主动技、不会中途插响应」的将，免得随机到陈子谦/林慕远之类
## 让用例结果时好时坏（比如自保技能把画戟三刀挡掉、开场技扣主公上限）。
const TEST_BOT_HEROES := ["张飞", "赵云", "关羽", "陆逊", "吕蒙", "王熠", "神·薛祺畅"]

func _make_table(pname: String, hero: String, bot_count: int) -> Control:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		_fails.append("无法加载 %s" % TABLE_SCENE)
		return null
	var node := packed.instantiate()
	var bots: Array = []
	for i in mini(bot_count, TEST_BOT_HEROES.size()):
		bots.append(TEST_BOT_HEROES[i])
	node.call("setup_single_player", pname, hero, bot_count, "identity", "normal", bots)
	root.add_child(node)   # _ready 同步触发，界面已构建
	return node


func _engine(table: Control) -> GameEngine:
	return table.get("engine") as GameEngine


func _hand_count(table: Control) -> int:
	return _engine(table).get_player(HUMAN).hand_cards.size()


func _card_nodes(table: Control) -> Array:
	return (table.get("_hand_box") as Control).get_children()


func _log_text(table: Control) -> String:
	return (table.get("_log_view") as RichTextLabel).get_text()


func _check_opening(table: Control) -> void:
	var eng := _engine(table)
	if eng.phase != GameEngine.GamePhase.PLAYING:
		_fails.append("开局后 phase 应为 PLAYING")
		return
	if eng.get_player(HUMAN).hero_name != "刘备":
		_fails.append("自选武将未生效：%s" % eng.get_player(HUMAN).hero_name)
	if eng.seat_order.size() != 5:
		_fails.append("座位数应为 5，实际 %d" % eng.seat_order.size())
	if bots_missing(table):
		_fails.append("bots 未加载：game_table 无法驱动机器人")
	_eq("桌面包含本人及四名对手", table.get("_player_rows").size(), 5)
	_eq("移除名册入口", table.has_method("_toggle_roster"), false)
	if _card_nodes(table).size() != _hand_count(table):
		_fails.append("手牌节点数 %d != 手牌数 %d" % [_card_nodes(table).size(), _hand_count(table)])
	var view := table.get("_log_view") as RichTextLabel
	var log_text := view.get_parsed_text() if view != null else ""
	if log_text.strip_edges() == "":
		_fails.append("日志没有渲染任何一行")


func bots_missing(table: Control) -> bool:
	return table.get("bots") == null


## 牌桌键盘快捷键也要出声：H 提示、空格结束回合、ESC 收菜单都跟鼠标点按钮一样播 click。
func _check_keyboard_sfx() -> void:
	var sfx := root.get_node_or_null("Sfx")
	if sfx == null:
		_fails.append("Sfx autoload 没有起来，牌桌键盘音效没处测")
		return
	var click: Variant = (sfx.get("_streams") as Dictionary).get("click")
	var table := _make_table("键测", "刘备", 4)
	if table == null:
		return
	await process_frame
	var got: Variant = _table_key_stream(sfx, table, KEY_H)
	_eq("牌桌 H 键提示播 click", got, click)
	table.call("_open_main_menu")
	_eq("牌桌菜单已打开", bool((table.get("_menu_overlay") as Control).visible), true)
	got = _table_key_stream(sfx, table, KEY_ESCAPE)
	_eq("牌桌 ESC 收起菜单播 click", got, click)
	_eq("ESC 后菜单已收起", bool((table.get("_menu_overlay") as Control).visible), false)
	## 空格只有在玩家自己的出牌阶段才有效；先固定到玩家回合，避免随机首手导致误播错误音。
	var eng := _engine(table)
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	got = _table_key_stream(sfx, table, KEY_SPACE)
	_eq("牌桌空格结束回合播 click", got, click)
	table.queue_free()
	await process_frame


func _table_key_stream(sfx: Node, table: Node, keycode: int) -> Variant:
	sfx.call("stop_all")
	var players: Array = sfx.get("_players")
	for p in players:
		(p as Node).set("stream", null)
	sfx.set("_next", 0)
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	table.call("_unhandled_input", ev)
	return (players[0] as Node).get("stream")


## 身份牌明牌 + 色块上钉在名字前面，量一次真实布局：
## 名字不许被挤到换行，每个座位都要有一张身份牌。
func _check_row_layout(table: Control) -> void:
	for _i in 4:
		await process_frame
	var eng := _engine(table)
	var rows: Dictionary = table.get("_player_rows")
	for pid in eng.seat_order:
		var key := str(pid)
		var row := rows[key] as Control
		if row == null:
			_fails.append("%s 没有玩家行" % key)
			continue
		var title_row := row.find_child("TitleRow", true, false)
		if title_row == null:
			_fails.append("%s 没有标题行" % key)
			continue
		var chips := 0
		for child in title_row.get_children():
			if String(child.name) in ["TeamChip", "RoleChip"]:
				chips += 1
		var role_name := String(GameEngine.ROLE_NAMES.get(int(eng.get_player(key).role), ""))
		var want := 0 if role_name == "" else 1
		if chips != want:
			_fails.append("%s 标题行色块数 %d，应有 %d（身份 %s）" % [key, chips, want, role_name])
		var lbl := _name_label(row)
		if lbl == null:
			_fails.append("%s 标题行里没有名字标签" % key)
		elif lbl.get_line_count() > 1:
			_fails.append("%s 的名字被色块挤到换行（%.1f px）：%s" % [key, lbl.size.x, lbl.text])


func _name_label(row: Node) -> Label:
	var title_row := row.find_child("TitleRow", true, false)
	if title_row == null:
		return null
	for child in title_row.get_children():
		if child is Label:
			return child as Label
	return null


## 装备栏 / 体力珠 / 技能角标：三块在每个座位行里各就各位，
## 顺带确认整张玩家栏在 1280×720 下不需要滚动——要滚就等于最后一座看不见。
func _check_panel_blocks(table: Control) -> void:
	for _i in 3:
		await process_frame
	var eng := _engine(table)
	var rows: Dictionary = table.get("_player_rows")
	for pid in eng.seat_order:
		var key := str(pid)
		## 本人不占座位行：头顶那块牌位就是自己的座位，下面单独量它。
		if key == HUMAN:
			continue
		var row := rows[key] as Control
		if row == null:
			_fails.append("%s 没有玩家行" % key)
			continue
		var bar := row.find_child("EquipBar", true, false)
		if bar == null:
			_fails.append("%s 缺少装备栏" % key)
		elif String(bar.get("tooltip_text")).find("当前攻击范围") < 0:
			_fails.append("%s 装备栏提示里没有攻击范围" % key)
		if row.find_child("HpOrbs", true, false) == null:
			_fails.append("%s 缺少体力珠" % key)
		var want := HeroData.skills(String(eng.get_player(key).hero_name)).size()
		var plaque_col := row.find_child("HeroPlaque", true, false)
		if plaque_col == null:
			_fails.append("%s 缺少武将牌位列" % key)
			continue
		var chips := 0
		for c in plaque_col.get_children():
			## 角标按技能名命名（SkillChip_反间），两颗也数得全。
			if String(c.name).begins_with("SkillChip"):
				chips += 1
		if chips != want:
			_fails.append("%s 技能角标 %d 个，应有 %d 个" % [key, chips, want])

	## 整块座位行/牌位都要能接住点击：按住【直升机】点自己，光标落在角标、
	## 装备格、体力珠上都得算点中，所以装饰节点一律不许吃鼠标。
	for pid in rows.keys():
		if str(pid) == "list":
			continue
		var host := rows[str(pid)] as Control
		if host == null:
			continue
		var kids: Array = []
		_collect_controls(host, kids)
		## 扫不到几个控件就说明这条检查在空转，宁可报错也不要它假绿。
		if kids.size() < 10:
			_fails.append("%s 只扫到 %d 个控件，点击放行检查失效" % [str(pid), kids.size()])
		var blockers := ""
		for n in kids:
			if n.mouse_filter != Control.MOUSE_FILTER_STOP:
				continue
			## 按钮要吞点击才按得住；立绘在选牌时兼作「点自己」，
			## 见 _on_cycle_skin 的分流，所以这两类放行。
			if n is BaseButton or n is ScrollBar:
				continue
			var scr := n.get_script() as Script
			if scr != null and String(scr.resource_path).ends_with("hero_portrait.gd"):
				continue
			blockers += String(n.name) + " "
		if blockers != "":
			_fails.append("%s 里有吞点击的装饰节点：%s" % [str(pid), blockers])

	## 本人牌位顶替了那一格座位，装备栏、体力珠、手牌数、角标就都要在它上面。
	var plaque := table.get("_own_hero_box") as Control
	if plaque == null:
		_fails.append("没有本人武将牌位")
		return
	if plaque.find_child("OwnHpOrbs", true, false) == null:
		_fails.append("本人牌位缺少体力珠")
	if plaque.find_child("EquipBar", true, false) == null:
		_fails.append("本人牌位缺少装备栏")
	if plaque.find_child("SummaryRow", true, false) == null:
		_fails.append("本人牌位没有手牌数那一行")
	var own_row := plaque.find_child("OwnSkillRow", true, false)
	if own_row == null:
		_fails.append("本人牌位缺少技能角标")
	else:
		var own_chips := 0
		for c in own_row.get_children():
			if String(c.name).begins_with("SkillChip"):
				own_chips += 1
		var own_want := HeroData.skills(String(eng.get_player(HUMAN).hero_name)).size()
		if own_chips != own_want:
			_fails.append("本人牌位技能角标 %d 个，应有 %d 个" % [own_chips, own_want])

	## 技能说明行已经撤掉：出牌区只留按钮，技能正文在左侧牌位的「技能说明」浮层里。
	var info := table.find_child("SkillInfo", true, false)
	if info != null:
		_fails.append("技能说明行应已移除，手牌区仍挂着 SkillInfo")

	var own := rows[HUMAN] as Control
	for pid in rows:
		var seat := rows[pid] as Control
		var ratio := 1.0 if pid == HUMAN else 0.8
		if not seat.get_global_rect().size.is_equal_approx(own.get_global_rect().size * ratio):
			_fails.append("面板比例不符 " + str(pid))
		var portrait := seat.find_child("Portrait", true, false) as Control
		if portrait == null or (portrait.has_method("enable_click") and not portrait.get("show_full")):
			_fails.append("立绘需完整显示")
		var scroll := seat.find_child("SkillScroll", true, false) as ScrollContainer
		if scroll == null or not (scroll.get_child(0) is VBoxContainer) or scroll.size.y < 18:
			_fails.append("技能应在固定单列中滚动")
		var equip := seat.find_child("EquipBar", true, false) as Control
		var button := seat.find_child("InfoBtn", true, false) as Control
		var count := seat.find_child("SummaryRow", true, false) as Control
		_eq("技能说明在装备右侧", button.global_position.x >= equip.get_global_rect().end.x, true)
		_eq("技能说明不高于装备", button.global_position.y >= equip.global_position.y, true)
		_eq("手牌数在说明下方", count.global_position.y >= button.get_global_rect().end.y, true)
		for name in ["Portrait", "EquipBar", "SkillScroll", "TitleRow", "SummaryRow"]:
			var node := seat.find_child(name, true, false) as Control
			if node == null or not seat.get_global_rect().grow(1).encloses(node.get_global_rect()):
				_fails.append("%s 面板内容越界 %s" % [pid, name])
	var sample := {"hand_count": 5, "hand_limit": 4, "hero_name": "陈子谦"}
	_eq("普通上限隐藏", table.call("_hand_text", sample), "手牌 5")
	for hero in ["林俊熙", "张启杰"]:
		sample.hero_name = hero
		_eq("技能改变上限", table.call("_hand_text", sample), "手牌5 上限4")
	sample.no_skills = true
	_eq("技能失效恢复默认提示", table.call("_hand_text", sample), "手牌 5")
	sample.bonus_limit = 1
	_eq("临时增加上限", table.call("_hand_text", sample), "手牌5 上限4")
	var kinds := []
	for skill in table.call("_ordered_skills", "陈子谦"):
		kinds.append(table.call("_skill_kind", skill))
	_eq("主动限定锁定排序", kinds, ["主动技", "限定技", "锁定技"])
	var slots = load("res://scripts/ui/equip_slots.gd").new()
	slots.setup({"weapon": _weapon_card(939, "贯石斧", 3)}, 3)
	var slot := slots.get_node("Tip_weapon") as Control
	var face = slot.get_child(0)
	_eq("装备采用手牌牌面", face.card_id(), 939)
	_eq("装备等比缩放", (face.size * face.scale).is_equal_approx(slot.size), true)
	slots.free()
	_eq("本人面板净下移6%", absf(own.position.y - 240 - table.size.y * 0.06) < 1, true)
	var log_panel := table.get("_log_panel") as Control
	var handle := table.get("_log_handle") as Button
	_eq("日志默认收起", table.get("_log_open"), false)
	_eq("收起按钮对齐本人面板", absf(handle.global_position.y - own.global_position.y) < 1, true)
	table.call("_toggle_log")
	_eq("日志对齐本人面板", absf(log_panel.global_position.y - own.global_position.y) < 1, true)
	_eq("操作按钮间距", absf(table.get("_turn_actions").position.y - handle.position.y - handle.size.y - 6) < 1, true)
	var expanded_top := log_panel.global_position.y
	table.call("_toggle_log")
	_eq("日志按钮回到原上沿", absf(handle.global_position.y - expanded_top) < 1, true)
	_eq("面板外无重复手牌数", table.get("_hand_info_label").visible, false)
	_eq("日志身份保留昵称", table.call("_colorize_log", "主公 阵亡！身份：反贼").contains("主公 阵亡！身份：小黑子"), true)


## 最坏情况：把五个座位全按住双技能武将（周瑜/陆逊），
## 每个座位的牌位列都会多出一颗角标、行高拉到最高。
## 随机发将撞不齐这种牌面，所以手动按住再量一次，量完立刻还原。
func _check_two_skill_layout(table: Control) -> void:
	var eng := _engine(table)
	if HeroData.skills("周瑜").size() != 2:
		_fails.append("将池里没有双技能武将了，这项检查已经失效")
		return
	var pool: Array = ["周瑜", "陆逊", "周瑜", "陆逊", "周瑜"]
	var backup := {}
	for pid in eng.seat_order:
		backup[str(pid)] = eng.get_player(str(pid)).hero_name
	for i in eng.seat_order.size():
		eng.get_player(str(eng.seat_order[i])).hero_name = String(pool[i % pool.size()])
	table.call("_refresh")
	for _i in 3:
		await process_frame

	var rows: Dictionary = table.get("_player_rows")
	for pid in eng.seat_order:
		var key := str(pid)
		var host := rows[key] as Control
		if host == null:
			_fails.append("%s 没有座位" % key)
			continue
		var want := HeroData.skills(String(eng.get_player(key).hero_name)).size()
		var got := _count_chips(host)
		if got != want:
			_fails.append("%s（%s）技能角标 %d 个，应有 %d 个" % [
					key, eng.get_player(key).hero_name, got, want])

		_eq("双技能不改变面板高度", is_equal_approx(host.size.y, 214.0), true)

	var own := rows[HUMAN] as Control
	var scroll := own.find_child("SkillScroll", true, false) as ScrollContainer
	_eq("短列表隐藏滑条", scroll.get_v_scroll_bar().visible, false)
	eng.get_player(HUMAN).hero_name = "星·张子烨"
	table.call("_refresh")
	for i in 3:
		await process_frame
	scroll = own.find_child("SkillScroll", true, false) as ScrollContainer
	var slider := scroll.get_v_scroll_bar()
	_eq("长列表滑条可见", slider.visible, true)
	_eq("滑条位于技能左侧", slider.get_global_rect().end.x <= scroll.get_child(0).global_position.x + 1, true)
	scroll.scroll_vertical = 999
	_eq("可以滚动到最后一个技能", scroll.scroll_vertical > 0, true)
	eng.get_player(HUMAN).hero_name = "神·林慕远"
	table.call("_refresh")
	for i in 3:
		await process_frame
	var skill := own.find_child("SkillChip_古一中在恒一掌管底盘的神", true, false)
	if skill != null:
		var label := skill.get_child(0) as Label
		_eq("长名称换行显示", label.get_line_count() > 1, true)
		_eq("技能文字左对齐", label.horizontal_alignment, HORIZONTAL_ALIGNMENT_LEFT)
	else:
		_fails.append("缺少长名称技能")
	for pid in eng.seat_order:
		eng.get_player(str(pid)).hero_name = String(backup[str(pid)])
	table.call("_refresh")


func _count_chips(node: Node) -> int:
	if node == null:
		return 0
	var n := 0
	if String(node.name).begins_with("SkillChip"):
		n += 1
	for c in node.get_children():
		n += _count_chips(c)
	return n


## 中央牌摞：数量要跟状态一致，弃牌堆要翻面并写出堆顶那张牌的牌名。
## strict 用于一局打完之后：那时弃牌堆必然有牌，空着就说明这条检查在空转。
func _check_piles(table: Control, strict := false) -> void:
	var deck := table.find_child("DeckPile", true, false)
	var disc := table.find_child("DiscardPile", true, false)
	if deck == null or disc == null:
		_fails.append("桌面缺少 DeckPile / DiscardPile")
		return

	var state: Dictionary = _engine(table).get_game_state(HUMAN)
	var zone := table.get("_play_zone") as Panel
	var board := table.get_global_rect()
	# 只量布局坐标，排除数字变化时牌堆的临时弹跳缩放。
	var draw_pos := (deck.get_parent() as Control).global_position + (deck as Control).position
	var discard_pos := (disc.get_parent() as Control).global_position + (disc as Control).position
	_eq("摸牌堆尺寸", deck.get("size"), Vector2(78, 104))
	_eq("弃牌堆与摸牌堆等大", disc.get("size"), deck.get("size"))
	_eq("左下角留白", draw_pos, Vector2(board.position.x + 20, board.end.y - 124))
	_eq("弃牌堆在右侧且间隔16像素", discard_pos, draw_pos + Vector2(94, 0))
	_eq("出牌区宽高放大四成", zone.size, Vector2(109, 146))
	_eq("出牌区居中", zone.get_global_rect().get_center().distance_to(board.get_center()) <= 0.71, true)
	_eq("出牌区不接管点击", zone.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	_eq("本人装备只留左侧", table.find_child("Equip_" + HUMAN, true, false), null)
	var judge := table.get("_seat_judge")[HUMAN] as Control
	var plaque := (table.get("_own_panel") as Control).get_global_rect()
	_eq("本人判定右移16像素", judge.global_position.x, plaque.end.x + 16)
	_eq("本人判定与牌位垂直居中", absf(judge.get_global_rect().get_center().y - plaque.get_center().y) <= 0.5, true)
	var want_deck := int(state.get("deck_count", -1))
	var want_disc := int(state.get("discard_count")) if state.has("discard_count") \
			else (state.get("discard_pile") as Array).size()
	if int(deck.call("count")) != want_deck:
		_fails.append("牌堆摞显示 %d 张，状态里是 %d 张" % [int(deck.call("count")), want_deck])
	if int(disc.call("count")) != want_disc:
		_fails.append("弃牌摞显示 %d 张，状态里是 %d 张" % [int(disc.call("count")), want_disc])
	if bool(deck.get("face_up")):
		_fails.append("牌堆摞不该翻面")
	if not bool(disc.get("face_up")):
		_fails.append("弃牌堆摞该翻面摆出堆顶那张")
	if want_disc > 0:
		if String(disc.get("_top_name")) == "":
			_fails.append("弃牌堆有 %d 张，面上却没写堆顶牌名" % want_disc)
	elif strict:
		_fails.append("一局打完弃牌堆还是空的，牌摞检查在空转")


## 引擎日志 → 飞牌事件：摸牌、弃牌、判定、洗牌都要各自译成一条。
func _check_pile_events(table: Control) -> void:
	var state: Dictionary = _engine(table).get_game_state(HUMAN)
	var who := ""
	for info in (state.get("players") as Array):
		who = String((info as Dictionary).get("name", ""))
		break
	if who == "":
		_fails.append("取不到玩家名，飞牌事件检查在空转")
		return

	var cases := [
			["%s 摸 2 张牌" % who, "draw"],
			["%s 弃置 3 张，还需弃置 1 张" % who, "discard"],
			["%s 的【直升机】判定：黑桃 5" % who, "judge"],
			["牌堆已重新洗牌", "shuffle"],
	]
	for c in cases:
		var events: Array = table.call("_fx_events", [c[0]], state)
		if events.is_empty():
			_fails.append("日志「%s」没译出特效事件" % c[0])
			continue
		var got := String((events[0] as Dictionary).get("k", ""))
		if got != String(c[1]):
			_fails.append("日志「%s」译成 %s，应为 %s" % [c[0], got, c[1]])

	## 摸几张决定飞几张牌，数量必须带出来。
	var drawn: Array = table.call("_fx_events", ["%s 摸 3 张牌" % who], state)
	if drawn.is_empty() or int((drawn[0] as Dictionary).get("n", 0)) != 3:
		_fails.append("摸牌事件没带上张数")

	## 八卦阵那行也含「判定」二字，但不该被当成延时锦囊判定。
	var tricky: Array = table.call("_fx_events",
			["%s 使用【肘】，%s 的【八卦阵】判定为红色（【闪】），视同打出【闪】" % [who, who]], state)
	for ev in tricky:
		if String((ev as Dictionary).get("k", "")) == "judge":
			_fails.append("八卦阵那行被误译成延时锦囊判定")


## 联机时日志来自 Python 服务器：句子比本地多个「了」字，阵亡行前面还挂着 💀。
## 式子只按本地写法认的话，联机桌面就成了哑巴——牌不飞、牌堆不动、人不倒，
## 出【肘】那一声配音也一样听不见。所以两个引擎的措辞都得在同一条规则里过。
func _check_online_wording(table: Control) -> void:
	var state := {
		"players": [{"player_id": "a", "name": "甲"}, {"player_id": "b", "name": "乙"}],
	}
	var cases := [
			{"line": "甲 对 乙 使用了【肘】", "k": "card", "pid": "a"},
			{"line": "甲 使用了【跑操】", "k": "card", "pid": "a"},
			{"line": "甲 装备了【青釭剑】（攻击范围 2）", "k": "card", "pid": "a"},
			{"line": "甲 打出了【闪】", "k": "card", "pid": "a"},
			{"line": "甲 在【垫脚】中打出了【肘】", "k": "card", "pid": "a"},
			{"line": "甲 摸了 2 张牌", "k": "draw", "pid": "a", "n": 2},
			{"line": "💀 乙 阵亡了！", "k": "death", "pid": "b"},
			{"line": "甲 使用了【大台北】，回复1点体力（当前3/4）", "k": "heal", "pid": "a", "amount": 1},
			{"line": "乙 受到 1 点伤害（当前体力: 3/4）", "k": "damage", "pid": "b", "amount": 1},
			{"line": "甲 的【音乐】判定：梅花 7", "k": "judge", "pid": "a"},
	]
	for c in cases:
		var line := String(c["line"])
		var events: Array = table.call("_fx_events", [line], state)
		if events.is_empty():
			_fails.append("联机日志「%s」没译出特效事件" % line)
			continue
		var ev := events[0] as Dictionary
		if String(ev.get("k", "")) != String(c["k"]) or String(ev.get("pid", "")) != String(c["pid"]):
			_fails.append("联机日志「%s」译成 %s/%s，应为 %s/%s" % [
				line, ev.get("k", ""), ev.get("pid", ""), c["k"], c["pid"]])
			continue
		for key in ["n", "amount"]:
			if c.has(key) and int(ev.get(key, -1)) != int(c[key]):
				_fails.append("联机日志「%s」的 %s 没带对：%s" % [line, key, ev.get(key, "空")])

	## 只是没出、拒绝、或者整局结束的行，不许译成谁打了张牌。
	for quiet in ["甲 没有出【闪】", "甲 拒绝出【肘】", "乙 未响应【跑操】", "甲 未打出【闪】",
			"=== 蓝队 获胜！红队 主公 甲 阵亡 ==="]:
		if not (table.call("_fx_events", [quiet], state) as Array).is_empty():
			_fails.append("否定行被误译成特效：「%s」" % quiet)


## 出【肘】配音的识别规则：只要真打出一张肘就得认出来，光提到【肘】的不许响。
## 用例里的措辞逐条对着两个引擎的日志语句抄。
func _check_attack_voice() -> void:
	var script := load("res://scripts/ui/game_table.gd") as GDScript
	if script == null:
		_fails.append("取不到 game_table.gd，出肘配音识别没测成")
		return
	var played := [
			"关羽 对 吕布 使用了【肘】",
			"关羽 对 吕布 使用【肘】",
			"关羽 发动【方天画戟】，对 吕布、赵云 使用了【肘】",
			"关羽 发动【青龙偃月刀】，再次对 吕布 使用【肘】",
			"吕布 对 刘备 打出了【肘】",
			"吕布 响应【借刀杀人】，对 刘备 打出【肘】",
			"赵云 在【垫脚】中打出了【肘】",
			"赵云 在【垫脚】中打出【肘】",
			"关羽 打出了【肘】",
			"关羽 打出【肘】响应【跑操】",
			"张飞 发动【丈八蛇矛】，将两张牌当【肘】对 吕布 使用",
			"关羽 发动【武圣】，以【闪】当【肘】对 吕布 使用",
			"关羽 以【赤兔马】当【肘】打出",
			"关羽 以【赤兔马】当【肘】响应【跑操】",
	]
	var quiet := [
			"吕布 拒绝出【肘】",
			"吕布 拒绝出【肘】，刘备 获得了【青釭剑】",
			"吕布 未出【肘】，武器【青釭剑】被 刘备 获得",
			"吕布 的【仁王盾】使黑色【肘】无效",
			"吕布 的【藤甲】使普通【肘】无效",
			"关羽 的【肘】被 吕布 的【八卦阵】抵消",
			"【朱雀羽扇】生效，此【肘】视为火【肘】",
			"吕布 闪避了【肘】",
			"等待 吕布 响应【肘】",
			"关羽 本回合已使用过【肘】",
			"　　效果：攻击范围 2。你使用【肘】无视目标的防具。",
			"　　效果：当你的【肘】被【闪】抵消后，你可以立即对该角色再使用一张【肘】。",
	]
	for line in played:
		if not bool(script.call("is_attack_play_line", line)):
			_fails.append("这一行明明打出了肘却没配音：%s" % line)
	for line in quiet:
		if bool(script.call("is_attack_play_line", line)):
			_fails.append("只是提到【肘】的一行被误配音：%s" % line)


## 目标金框：只框「这一下点下去有意义」的座位。
## 另开一块桌面：这里要改回合归属、往手里塞牌，别污染后面的用例。
func _check_target_marks() -> void:
	var solo := _make_table("测试谦", "刘备", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var me := eng.get_player(HUMAN)
	me.hand_cards.append({"card_id": 910, "suit": CardData.Suit.SPADES, "number": 7,
			"card_type": CardData.CardType.BASIC, "kind": CardData.BasicKind.ATTACK,
			"name": "肘", "attack_range": 0})
	me.hand_cards.append({"card_id": 911, "suit": CardData.Suit.DIAMONDS, "number": 2,
			"card_type": CardData.CardType.BASIC, "kind": CardData.BasicKind.DODGE,
			"name": "闪", "attack_range": 0})
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	## 桌面可能还挂着上一张牌的响应问句：那时整桌都不该出牌，
	## 高亮和可选牌自然全空，用例就会随机红一次。先把问句换成「轮到我出牌」。
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	me.attack_used = false

	solo.set("selected_card_id", 910)
	solo.call("_refresh")
	var state: Dictionary = eng.get_game_state(HUMAN)
	var marked: Array = solo.call("_marked_pids", state)
	if marked.is_empty():
		_fails.append("选中【肘】后一个合法目标都没有，高亮检查在空转")
	for pid in marked:
		if not eng.foes_of(HUMAN).has(str(pid)):
			_fails.append("%s 不是对手，却被框成了目标" % str(pid))

	solo.call("_sync_mark_rects")
	var fx := solo.get("_fx") as Control
	if fx == null:
		_fails.append("拿不到特效层，目标框无从检查")
	elif (fx.call("marks") as Array).size() != marked.size():
		_fails.append("特效层收到 %d 个框，合法目标 %d 个" % [
				(fx.call("marks") as Array).size(), marked.size()])

	## 出牌阶段打不出的牌不该有框；取消选择后框要收回去。
	solo.set("selected_card_id", 911)
	solo.call("_refresh")
	if not (solo.call("_marked_pids", state) as Array).is_empty():
		_fails.append("【闪】在出牌阶段打不出，却仍然框出了目标")
	solo.set("selected_card_id", -1)
	solo.call("_refresh")
	if not (solo.call("_marked_pids", state) as Array).is_empty():
		_fails.append("取消选牌后目标框没收回去")

	## 灰掉的牌仍要能点：【仁德】【制衡】吃的就是任意手牌，
	## 把它们一并禁点，孙权刘备连一张【闪】都送不出去。
	var ids: Array = solo.call("_playable_card_ids", state)
	if not ids.has(911):
		_fails.append("仁德还没用过，【闪】就被摁成不可选，技能没牌可喂")
	me.rende_used = true
	if (solo.call("_playable_card_ids", state) as Array).has(911):
		_fails.append("仁德已用过，【闪】仍被当成可打出的牌")
	solo.queue_free()


## 【蛇矛】那颗按钮和「点两张牌 → 点人」这条链。
## 界面这边只管三件事：发动不了就别摆按钮、牌没点齐就别框人、
## 点齐之后那两张牌要真的当一张【肘】交出去。规则本身由 test_engine 盯。
func _check_zhangba_ui() -> void:
	var solo := _make_table("测试谦", "刘备", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var btn := solo.get("_zhangba_btn") as Button
	if btn == null:
		_fails.append("桌面上没有【蛇矛】按钮")
		solo.queue_free()
		return
	var me := eng.get_player(HUMAN)
	me.hand_cards = [_dodge_card(930), _dodge_card(931), _dodge_card(932)]
	me.attack_used = 0
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	solo.call("_refresh")
	var state: Dictionary = eng.get_game_state(HUMAN)

	if btn.visible:
		_fails.append("没装【丈八蛇矛】也把按钮摆上了操作排")
	me.equipment["weapon"] = {"card_id": 929, "suit": CardData.Suit.SPADES, "number": 5,
			"card_type": CardData.CardType.EQUIPMENT, "kind": CardData.EquipKind.WEAPON,
			"name": "丈八蛇矛", "attack_range": 3}
	solo.call("_refresh")
	if not btn.visible:
		_fails.append("装了【丈八蛇矛】、轮到自己出牌、手里三张牌，按钮却没露出来")

	solo.call("_on_zhangba_pressed")
	if String(solo.get("_skill_aim")) != "丈八蛇矛":
		_fails.append("点【蛇矛】没进入选牌模式")
	if not (solo.call("_marked_pids", state) as Array).is_empty():
		_fails.append("两张牌还没点齐就框出了目标")

	solo.call("_on_card_clicked", 930)
	solo.call("_on_card_clicked", 931)
	var marks: Array = solo.call("_marked_pids", state)
	if marks.is_empty():
		_fails.append("点齐两张牌后一个合法目标都没框，蛇矛用例在空转")
	for pid in marks:
		if not eng.foes_of(HUMAN).has(str(pid)):
			_fails.append("%s 不是对手，却被蛇矛框成了目标" % str(pid))

	## 第三张不许悄悄改选：已经点齐两张时再点第三张，只给一句原因。
	solo.call("_on_card_clicked", 932)
	if (solo.get("pending_target_card_ids") as Array).size() != 2:
		_fails.append("蛇矛选牌超过两张时没管住")

	## 再点一次已经选中的那张是取消它：只剩一张时点人不该把状态弄丢。
	solo.call("_on_card_clicked", 930)
	solo.call("_fire_skill_aim", str(marks[0]))
	if String(solo.get("_skill_aim")) != "丈八蛇矛" or me.hand_cards.size() != 3:
		_fails.append("蛇矛牌没点齐就点人，把瞄准态和手牌弄没了")

	## 把取消掉的那张点回来，两张齐了再点人：这才真发出去。
	var victim := str(marks[0])
	## 受击者钉成赵云。挨了这一刀之后能动「来源手牌」的那几条被动——司马懿【反馈】
	## 抽走来源一张、夏侯惇【刚烈】要来源弃两张——都会把下面「手里只剩 932」的读数改掉，
	## 随机发到这两位就红一次。这些被动各自的规矩由 test_engine 盯，这一支只看界面这条链。
	eng.get_player(victim).hero_name = "赵云"
	solo.call("_on_card_clicked", 930)
	if (solo.get("pending_target_card_ids") as Array).size() != 2:
		_fails.append("蛇矛：把牌点回来之后没凑满两张，后面这步测不到发动")
		solo.queue_free()
		return
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	solo.call("_on_player_row_clicked", click, victim)
	if me.hand_cards.size() != 1 or _has_card(me, 930) or _has_card(me, 931):
		_fails.append("点齐两张牌点目标后，那两张没当【肘】打出去")
	if me.attack_used != 1:
		_fails.append("蛇矛这张【肘】没占掉本回合的出肘次数")
	if String(solo.get("_skill_aim")) != "":
		_fails.append("蛇矛发动之后还挂在瞄准态")
	solo.queue_free()


func _dodge_card(cid: int) -> Dictionary:
	return {"card_id": cid, "suit": CardData.Suit.DIAMONDS, "number": 2,
			"card_type": CardData.CardType.BASIC, "kind": CardData.BasicKind.DODGE,
			"name": "闪", "attack_range": 0}


func _attack_card(cid: int) -> Dictionary:
	return {"card_id": cid, "suit": CardData.Suit.SPADES, "number": 7,
			"card_type": CardData.CardType.BASIC, "kind": CardData.BasicKind.ATTACK,
			"name": "肘", "attack_range": 0}


func _weapon_card(cid: int, wname: String, rng: int) -> Dictionary:
	return {"card_id": cid, "suit": CardData.Suit.SPADES, "number": 5,
			"card_type": CardData.CardType.EQUIPMENT, "kind": CardData.EquipKind.WEAPON,
			"name": wname, "attack_range": rng}


## 结算页：回合数必须写出来，单机桌面必须给「再来一局」。
## 不真打一整局，直接把引擎切到终局，结算面板按终局渲染即可。
func _check_victory_rematch() -> void:
	var solo := _make_table("测试结算", "刘备", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	eng.phase = GameEngine.GamePhase.FINISHED
	eng.turn_number = 7
	eng.winner_id = HUMAN
	eng.winner_team = "主忠"
	solo.call("_show_victory", eng.get_game_state(""))
	var panel := solo.get("_victory_panel") as Control
	if panel == null:
		_fails.append("结算面板没出现")
		solo.queue_free()
		return
	var texts := _node_texts(panel)
	if not texts.has("共 7 回合"):
		_fails.append("结算面板没写回合数：%s" % str(texts))
	if _find_button_deep(panel, "再来一局") == null:
		_fails.append("单机结算面板没有「再来一局」按钮")
	if _find_button_deep(panel, "返回主菜单") == null:
		_fails.append("结算面板没有「返回主菜单」按钮")
	solo.queue_free()


func _node_texts(node: Node) -> Array[String]:
	var out: Array[String] = []
	if node is Label:
		out.append(String((node as Label).text))
	elif node is Button:
		out.append(String((node as Button).text))
	for child in node.get_children():
		out.append_array(_node_texts(child))
	return out


func _find_button_deep(node: Node, text: String) -> Button:
	if node is Button and String((node as Button).text) == text:
		return node as Button
	for child in node.get_children():
		var b := _find_button_deep(child, text)
		if b != null:
			return b
	return null


## 把桌上某一颗按钮按下去：自检里没有真鼠标，直接发它的 pressed 信号。
func _press_button(box: Control, text: String) -> bool:
	for child in box.get_children():
		for node in (child as Control).get_children():
			if node is Button and String((node as Button).text) == text:
				(node as Button).pressed.emit()
				return true
	return false


## 按标题找那颗按钮本身（要看它灰没灰，光按下去看不出来）。
func _find_button(box: Control, text: String) -> Button:
	for child in box.get_children():
		for node in (child as Control).get_children():
			if node is Button and String((node as Button).text) == text:
				return node as Button
	return null


## 桌面上「挑牌模式」记下的那几张牌号，拿出来跟期望比。
func _pick_ids(table: Control) -> Array:
	var out: Array = []
	for cid in (table.get("_hand_pick_ids") as Array):
		out.append(int(cid))
	return out


## 问句面板上那一行的文字和按钮标题，一起摊平了好比对。
func _prompt_parts(box: Control) -> Dictionary:
	var caption := ""
	var titles: Array[String] = []
	for child in box.get_children():
		for node in (child as Control).get_children():
			if node is Button:
				titles.append(String((node as Button).text))
			elif node is Label:
				caption = String((node as Label).text)
	return {"caption": caption, "titles": titles}


## 【方天画戟】把最后一张手牌当【肘】打时能一次点三名对手，界面上就此多了一层：
## 点座位不再等于「打出去」，而是攒名单，要再点自己那一下才真的开打。
## 三刀各落谁家这种规则归 test_engine 盯，这里只量界面三条：
## 名单空着时点自己不许把牌白烧掉、点满三名就收不进第四个、点过的座位还能退掉。
func _check_halberd_ui() -> void:
	var solo := _make_table("测试谦", "刘备", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var me := eng.get_player(HUMAN)
	## 一桌的手牌、武器、防具全清空，只留「我」那一张【肘】：
	## 画戟要的就是「最后一张手牌」，别人手里还捏着【闪】的话，
	## 这一串结算会挂在等响应上，界面这边什么都量不到。
	for raw in eng.seat_order:
		var p := eng.get_player(str(raw))
		if p == null:
			continue
		p.hand_cards = []
		p.equipment["weapon"] = {}
		p.equipment["armor"] = {}
		p.equipment["horse_plus"] = {}
		p.equipment["horse_minus"] = {}
	me.attack_used = 0
	me.equipment["weapon"] = _weapon_card(939, GameEngine.HALBERD, 4)
	me.hand_cards = [_attack_card(940)]
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	solo.call("_refresh")
	var state: Dictionary = eng.get_game_state(HUMAN)

	var foes: Array = eng.foes_of(HUMAN)
	if not bool(solo.call("_halberd_multi")):
		_fails.append("装了【方天画戟】、手里只剩一张【肘】，却没进一次点三名的模式")
	if foes.size() < 3:
		_fails.append("画戟用例凑不出三名对手：%d 名" % foes.size())
		solo.queue_free()
		return

	solo.call("_on_card_clicked", 940)
	var marks: Array = solo.call("_marked_pids", state)
	if marks.size() < 3:
		_fails.append("画戟这一肘只框出 %d 名目标，用例在空转" % marks.size())
		solo.queue_free()
		return

	## 名单还空着就点自己：只许提醒一句，不许把那张肘烧掉。
	solo.call("_pick_halberd_target", HUMAN)
	if me.hand_cards.size() != 1 or not (solo.get("_halberd_targets") as Array).is_empty():
		_fails.append("名单空着点自己，那张【肘】就被打出去了")

	## 攒满三名：第四个只进得来一句「最多三名」。
	var picked: Array[String] = []
	for pid in marks:
		if picked.size() >= 3:
			break
		picked.append(str(pid))
	for pid in picked:
		solo.call("_pick_halberd_target", pid)
	var got: Array = solo.get("_halberd_targets")
	if got.size() != 3 or not got.has(picked[0]) or not got.has(picked[1]) or not got.has(picked[2]):
		_fails.append("点满三名之后名单不对：%s" % str(got))
	var extra := ""
	for pid in marks:
		if not picked.has(str(pid)):
			extra = str(pid)
			break
	if extra != "":
		solo.call("_pick_halberd_target", extra)
		if (solo.get("_halberd_targets") as Array).size() != 3:
			_fails.append("画戟点满三名还收得进第四个")

	## 再点一次已经点着的座位是退掉它，退完再点回来。
	solo.call("_pick_halberd_target", picked[1])
	if (solo.get("_halberd_targets") as Array).has(picked[1]):
		_fails.append("再点一次没把 %s 从名单里退掉" % picked[1])
	solo.call("_pick_halberd_target", picked[1])
	if (solo.get("_halberd_targets") as Array).size() != 3:
		_fails.append("退掉再点回来，名单没凑满三名")

	## 撤掉选中的那张牌：攒到一半的名单要一起收干净，下一手是另一回事。
	_untap(solo)
	solo.call("_on_card_clicked", 940)
	if int(solo.get("selected_card_id")) != -1:
		_fails.append("再点一次【肘】没取消选中")
		solo.queue_free()
		return
	if not (solo.get("_halberd_targets") as Array).is_empty():
		_fails.append("取消选牌之后，上一串攒的名单还跟着下一手")
	if me.hand_cards.size() != 1:
		_fails.append("取消选牌却把那张【肘】打出去了")
	_untap(solo)
	solo.call("_on_card_clicked", 940)

	## 目标手里/身上的防具都清掉：八卦阵会随机判定出【闪】，一刀落空就不再是
	## 「三刀都命中」的用例本意，跟抽到谁有关，属于测试自己没控好变量。
	for pid in picked:
		var tp = eng.get_player(str(pid))
		tp.equipment["armor"] = {}
		tp.equipment["horse_plus"] = {}
		tp.equipment["horse_minus"] = {}
		tp.hand_cards.clear()
	eng.pending_action = {"type": "await_play", "player": HUMAN}

	var hp_before := {}
	for pid in eng.seat_order:
		hp_before[str(pid)] = int(eng.get_player(str(pid)).hp)
	for pid in picked:
		solo.call("_pick_halberd_target", pid)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	solo.call("_on_player_row_clicked", click, HUMAN)

	if not me.hand_cards.is_empty():
		_fails.append("点自己那一下没把攒好的三名打出去（目标=%s 日志尾=%s）" % [str(picked), str(eng.game_log.slice(-3))])
	var multi := solo.find_child("ActivePlay_1", true, false)
	if multi == null:
		_fails.append("画戟未生成主动出牌动画")
	else:
		multi.call("_step", 0.425)
		var growing: Array = multi.get("segments").duplicate(true)
		multi.call("_step", 0.55)
		var full: Array = multi.get("segments").duplicate(true)
		_eq("画戟同时连三条线", full.size(), 3)
		multi.call("_step", 0.675)
		var shrinking: Array = multi.get("segments")
		if growing.size() == 3 and full.size() == 3 and shrinking.size() == 3:
			for i in 3:
				_eq("线头向目标伸出", growing[i][0].is_equal_approx(full[i][0]), true)
				_eq("线尾同向追上", shrinking[i][0].is_equal_approx(growing[i][1]), true)
				_eq("消失时目标端固定", shrinking[i][1].is_equal_approx(full[i][1]), true)
		else:
			_fails.append("三条连线没有同步伸出、消失")
		multi.call("_step", 0.81)
		_eq("连线收完", multi.get("segments").size(), 0)
	var hit := 0
	for pid in picked:
		if int(eng.get_player(pid).hp) == int(hp_before[pid]) - 1:
			hit += 1
	if hit != picked.size():
		_fails.append("画戟三刀只落了 %d 刀（目标=%s 日志尾=%s）" % [hit, str(picked), str(eng.game_log.slice(-4))])
	for raw in eng.seat_order:
		var pid := str(raw)
		if picked.has(pid) or pid == HUMAN:
			continue
		if int(eng.get_player(pid).hp) != int(hp_before[pid]):
			_fails.append("%s 没被点着，却挨了刀" % pid)
	var declared := 0
	for ln in eng.game_log:
		if str(ln).contains("发动【%s】" % GameEngine.HALBERD):
			declared += 1
	if declared != 1:
		_fails.append("一次肘打三名，发动画戟的日志却有 %d 行" % declared)
	if not (solo.get("_halberd_targets") as Array).is_empty():
		_fails.append("打出去之后名单没收干净")
	solo.queue_free()


## 借刀杀人在桌面上是「两下点击」：先点武器持有者，再点被【肘】的人。
## 引擎那条结算链 test_engine.gd 已经钉死，这里专盯桌面的分流——
## 玩家报的「还是用不了」就出在这一段：牌该不该亮、两下点完问话有没有挂到持有者头上。
func _check_borrow_sword_ui() -> void:
	var solo := _make_table("测试谦", "刘备", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var me := eng.get_player(HUMAN)
	var foes: Array = eng.foes_of(HUMAN)
	if foes.size() < 2:
		_fails.append("借刀用例凑不出两名对手：%d 名" % foes.size())
		solo.queue_free()
		return
	## 全桌清空手牌与装备，只留：我一张【借刀杀人】、一位对手一把武器外加一张【肘】。
	## 清空有两个用处——【烦死了】没人能响应（两下点完当场就问到达人），
	## 以及除「那位有武器的」之外别的人都不该被框住，免得用例数错框。
	for raw in eng.seat_order:
		var p := eng.get_player(str(raw))
		if p == null:
			continue
		p.hand_cards = []
		for slot in GameEngine.EQUIP_SLOTS:
			p.equipment[slot] = {}
	var holder := str(foes[0])
	var victim := str(foes[1])
	eng.get_player(holder).equipment["weapon"] = _weapon_card(960, "贯石斧", 3)
	eng.get_player(holder).hand_cards = [_attack_card(961)]
	me.hand_cards = [_mk_stratagem(962, "借刀杀人", CardData.StratagemKind.BORROW_SWORD)]
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	solo.call("_refresh")
	var state: Dictionary = eng.get_game_state(HUMAN)

	if not (solo.call("_playable_card_ids", state) as Array).has(962):
		_fails.append("对手拿着够得着的武器，【借刀杀人】却被按灰了：%s"
				% str(solo.call("_play_block_reason", me.hand_cards[0], me, foes)))
		solo.queue_free()
		return

	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT

	## 第一步的框：只有拿武器的那位，不含我自己，也不含没武器的受害者。
	solo.call("_on_card_clicked", 962)
	state = eng.get_game_state(HUMAN)
	var marks: Array = solo.call("_marked_pids", state)
	if not marks.has(holder):
		_fails.append("选了【借刀杀人】却没框住武器持有者：%s" % str(marks))
	if marks.has(HUMAN) or marks.has(victim):
		_fails.append("第一步的框里混进了不能当持有者的座位：%s" % str(marks))

	## 先点没武器的那位：只许提醒一句，那张【借刀杀人】还得原封不动在手里。
	solo.call("_on_player_row_clicked", click, victim)
	if str(solo.get("_borrow_holder")) != "" or me.hand_cards.size() != 1:
		_fails.append("点了没武器的人，牌却被用掉了")

	## 点到持有者：这一步只是记账，还不该出手。
	solo.call("_on_player_row_clicked", click, holder)
	state = eng.get_game_state(HUMAN)
	if str(solo.get("_borrow_holder")) != holder:
		_fails.append("点了武器持有者却没记下来：%s" % str(solo.get("_borrow_holder")))
	if me.hand_cards.size() != 1 or eng._pending_type() == "await_borrow_sword":
		_fails.append("第一步就把手牌打出去了")
	var second: Array = solo.call("_marked_pids", state)
	if not second.has(victim):
		_fails.append("选好持有者后没框住能被打到的目标：%s" % str(second))
	if second.has(holder) or second.has(HUMAN):
		_fails.append("第二步的框里混进了持有者自己或我：%s" % str(second))

	## 第二下点受害者：整张牌这才算打出去，问话要挂到持有者头上。
	solo.call("_on_player_row_clicked", click, victim)
	if eng._pending_type() != "await_borrow_sword":
		_fails.append("两下点完没问到持有者，现在是「%s」" % str(eng.pending_action.get("type", "")))
	else:
		var pa: Dictionary = eng.pending_action
		if str(pa.get("player", "")) != holder or str(pa.get("victim", "")) != victim:
			_fails.append("问话挂错了人：player=%s victim=%s" % [str(pa.get("player", "")), str(pa.get("victim", ""))])
	if me.hand_cards.size() != 0:
		_fails.append("打出去后【借刀杀人】还留在手里")
	if str(solo.get("_borrow_holder")) != "":
		_fails.append("出手后第一步没清干净")
	solo.queue_free()


## 武器追加效果那句问话：这一刀已经落地，还想多要一手就得另付代价。
## 界面上要保证两件事：问话得说清「发动」要付什么，「放弃」得排在最后一颗——
## 倒计时到点是替玩家按最后一颗的，按错了就是把他手里那张牌白白烧掉。
func _check_weapon_choice_prompt() -> void:
	var solo := _make_table("测试谦", "刘备", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var me := eng.get_player(HUMAN)
	var victim := str(eng.foes_of(HUMAN)[0])
	var tg: Array[String] = [victim]
	for raw in eng.seat_order:
		var p := eng.get_player(str(raw))
		if p == null:
			continue
		p.hand_cards = []
		p.equipment["weapon"] = {}
		p.equipment["armor"] = {}
	me.attack_used = 0
	me.equipment["weapon"] = _weapon_card(950, GameEngine.CHASE_SWORD, 3)
	me.hand_cards = [_attack_card(951), _attack_card(952)]
	## 他真打出一张【闪】：这一刀被挡下，才轮到问出肘的人追不追。
	eng.get_player(victim).hand_cards = [_dodge_card(953)]
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	var vhp := int(eng.get_player(victim).hp)
	eng.play_card(HUMAN, 951, tg)
	eng.respond_dodge(victim, 953)
	if String(eng.pending_action.get("type", "")) != "await_weapon_choice":
		_fails.append("【青龙偃月刀】那一刀被闪掉后没问追加，问话用例在空转")
		solo.queue_free()
		return

	solo.call("_refresh")
	var attack := solo.find_child("ActivePlay_1", true, false)
	var dodge := solo.find_child("ActivePlay_2", true, false)
	if attack == null or dodge == null:
		_fails.append("同一帧收到【肘】和【闪】时，出牌区应保留两张牌的动画")
	else:
		_eq("后出的闪位于肘上方", dodge.get_index() > attack.get_index(), true)
		dodge.call("_step", 0.45)
		var face := dodge.get("views")[0] as Control
		var zone := solo.get("_play_zone") as Control
		_eq("响应牌停在出牌区内", face.get_global_rect().is_equal_approx(zone.get_global_rect()), true)
		_eq("响应牌没有额外连线", dodge.get("segments").size(), 0)
		_eq("闪移入弃牌堆", dodge.get("destination"), "discard")
	var box := solo.get("_response_box") as Control
	if box == null or box.get_child_count() == 0:
		_fails.append("await_weapon_choice 没有生成响应面板")
		solo.queue_free()
		return
	var parts: Dictionary = _prompt_parts(box)
	var caption := String(parts["caption"])
	if not caption.contains("青龙偃月刀") or not caption.contains("再对"):
		_fails.append("武器问句没说清这一手要付什么：%s" % caption)
	var titles: Array = parts["titles"]
	if not titles.has("发动") or not titles.has("放弃"):
		_fails.append("武器问句缺了「发动 / 放弃」按钮：%s" % str(titles))
	elif String(titles[titles.size() - 1]) != "放弃":
		_fails.append("「放弃」不是最后一颗按钮，倒计时到点会替玩家乱点：%s" % str(titles))

	## 挂到超时：系统只能替玩家放弃，不能替他把手里那张肘烧出去。
	solo.set("_prompt_left", 0.05)
	solo.call("_tick_prompt", 0.1)
	if String(eng.pending_action.get("type", "")) == "await_weapon_choice":
		_fails.append("倒计时到点没替玩家放弃武器追加")
	if int(eng.get_player(victim).hp) != vhp:
		_fails.append("放弃了追加，那一刀却还是打在身上")
	if not _has_card(me, 952):
		_fails.append("放弃追加，手里那张【肘】却被追走了")

	## 再问一次，这回点「发动」：按钮接的必须是「愿意付」那一支。
	me.attack_used = 0
	me.hand_cards = [_attack_card(960), _attack_card(961)]
	eng.get_player(victim).hand_cards = [_dodge_card(962)]
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	eng.play_card(HUMAN, 960, tg)
	eng.respond_dodge(victim, 962)
	## 受击者钉成陆逊：【连营】在失去最后的手牌后补一张，追出去的这一手于是真有东西可挡，
	## 那时候挂一问是对的。这一支测的是「没人挡就当场落刀」，所以补来的那张一并清掉，
	## 把前提摆在明面上——不钉死的话，发到陆逊的那几轮会随机红。
	eng.get_player(victim).hero_name = "陆逊"
	eng.get_player(victim).hand_cards = []
	solo.call("_refresh")
	if String(eng.pending_action.get("type", "")) != "await_weapon_choice":
		_fails.append("第二刀没问出武器追加，发动按钮没测到")
		solo.queue_free()
		return
	if not _press_button(box, "发动"):
		_fails.append("响应面板上找不到【发动】按钮")
		solo.queue_free()
		return
	## 他那张闪刚用来挡第一刀，追出去的这一手没人挡：当场落刀，不用再挂一问。
	if String(eng.pending_action.get("type", "")) == "await_dodge":
		_fails.append("手里没【闪】了，青龙追的这一手还在等人响应")
	if int(eng.get_player(victim).hp) != vhp - 1:
		_fails.append("点【发动】没让青龙追出第二刀")
	if _has_card(me, 961):
		_fails.append("青龙追的那张【肘】没离手")
	solo.queue_free()


## 【贯石斧】那一刀的代价改成自己挑：界面上必须真的开一轮「点手牌」的模式，
## 而不是像以前那样闷声弃掉最上面两张。四条要盯住：
## 问句得报出目标是谁、上限就是两张（第三下点不动）、点过的能退掉、
## 确认按钮没凑够张数时是灰的。规则本身（弃完照样命中）归 test_engine 管。
func _check_axe_discard_pick() -> void:
	var solo := _make_table("测试谦", "刘备", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var me := eng.get_player(HUMAN)
	var victim := str(eng.foes_of(HUMAN)[0])
	var tg: Array[String] = [victim]
	for raw in eng.seat_order:
		var p := eng.get_player(str(raw))
		if p == null:
			continue
		p.hand_cards = []
		p.equipment["weapon"] = {}
		p.equipment["armor"] = {}
	me.attack_used = 0
	me.equipment["weapon"] = _weapon_card(970, GameEngine.ROCK_AXE, 3)
	me.hand_cards = [_attack_card(971), _dodge_card(972), _attack_card(973), _dodge_card(974)]
	eng.get_player(victim).hand_cards = [_dodge_card(975)]
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	eng.play_card(HUMAN, 971, tg)
	eng.respond_dodge(victim, 975)
	eng.respond_weapon_choice(HUMAN, true)
	if String(eng.pending_action.get("type", "")) != "await_axe_discard":
		_fails.append("【贯石斧】没问出选牌，界面用例在空转（当前 %s）"
				% String(eng.pending_action.get("type", "")))
		solo.queue_free()
		return

	solo.call("_refresh")
	var box := solo.get("_response_box") as Control
	if box == null or box.get_child_count() == 0:
		_fails.append("await_axe_discard 没有生成响应面板")
		solo.queue_free()
		return
	if int(solo.get("_hand_pick_need")) != 2 or String(solo.get("_hand_pick_kind")) != "axe":
		_fails.append("贯石斧没开成挑两张的模式：need=%d kind=%s"
				% [int(solo.get("_hand_pick_need")), String(solo.get("_hand_pick_kind"))])
	var parts: Dictionary = _prompt_parts(box)
	var caption := String(parts["caption"])
	if not caption.contains("贯石斧"):
		_fails.append("选牌问句没说是【贯石斧】：%s" % caption)
	if not caption.contains(eng.get_player(victim).name):
		_fails.append("选牌问句没报名字，只说「选择弃置的牌」：%s" % caption)

	## 还没挑：确认按钮写着 0 张而且是灰的，倒计时另有其人（自动弃两张）。
	var titles: Array = parts["titles"]
	if titles.is_empty() or not String(titles[0]).contains(" 0 张"):
		_fails.append("一张都没挑时按钮没写明 0 张：%s" % str(titles))
	var btn := _find_button(box, String(titles[0]))
	if btn != null and not btn.disabled:
		_fails.append("没挑够两张，确认按钮却是可点的")
	var vhp := int(eng.get_player(victim).hp)
	solo.call("_on_card_clicked", 972)
	solo.call("_on_card_clicked", 973)
	if _pick_ids(solo) != [972, 973]:
		_fails.append("点两张手牌没都记上：%s" % str(solo.get("_hand_pick_ids")))
	## 第三下点不动（974 还在手里，只是超出张数）。
	solo.call("_on_card_clicked", 974)
	if (solo.get("_hand_pick_ids") as Array).size() != 2:
		_fails.append("只能弃两张，第三下却还是收进了名单")
	## 再点已选的那张是退掉，不是再加。
	solo.call("_on_card_clicked", 973)
	if _pick_ids(solo) != [972]:
		_fails.append("重复点同一张没能退掉：%s" % str(solo.get("_hand_pick_ids")))
	solo.call("_on_card_clicked", 973)
	if not _press_button(box, "弃置这 2 张并命中"):
		_fails.append("挑满两张后找不到【弃置这 2 张并命中】按钮：%s" % str(titles))
		solo.queue_free()
		return
	if int(eng.get_player(victim).hp) >= vhp:
		_fails.append("点了确认，贯石斧这一刀却没落：%d → %d" % [vhp, eng.get_player(victim).hp])
	if _has_card(me, 972) or _has_card(me, 973):
		_fails.append("贯石斧没把挑中的那两张弃掉，剩 %d 张" % me.hand_cards.size())
	if int(solo.get("_hand_pick_need")) != 0 or not (solo.get("_hand_pick_ids") as Array).is_empty():
		_fails.append("这一刀结算完了，挑牌模式却没关掉")
	solo.queue_free()


## 自用牌只接受出牌区确认，目标牌仍需点人。
func _check_double_click_play() -> void:
	## 用曹操而不是刘备：仁德、制衡把「任意手牌」都算成可打出的牌，
	## 第三拍「这一回合已经出过【肘】」就永远量不到置灰那一路。
	## 名字必须是在册武将——点名失败的座位会补一张随机将，用例就跟着随机了。
	var solo := _make_table("测试谦", "曹操", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var me := eng.get_player(HUMAN)
	if me.hero_name != "曹操":
		_fails.append("双击用例没拿到点名的武将（实际 %s），置灰那一路量不准" % me.hero_name)
	var victim := str(eng.foes_of(HUMAN)[0])
	for raw in eng.seat_order:
		var p := eng.get_player(str(raw))
		if p == null:
			continue
		p.hand_cards = []
		p.equipment["weapon"] = {}
		p.equipment["armor"] = {}
	me.equipment["weapon"] = {}
	me.hand_cards = [_equip_card(980, "青龙偃月刀", CardData.EquipKind.WEAPON, 3)]
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	solo.call("_refresh")
	var zone := solo.get("_play_zone") as Panel
	_eq("未选牌时灰色", zone.get_theme_stylebox("panel"), solo.get("_zone_idle"))
	if not _press_hand_card(solo, 980):
		_fails.append("手牌排里找不到那张装备牌，点击路径没测到")
		solo.queue_free()
		return
	_eq("可出装备激活黄色出牌区", zone.get_theme_stylebox("panel"), solo.get("_zone_active"))
	if int(solo.get("selected_card_id")) != 980:
		_fails.append("按一下装备牌没把它选中")
	## 连着第二下才算双击：桌面自己掐表，走的是真实按下事件。
	## 第一下会触发整手牌的刷新，调试运行时偶尔慢过 320ms 就被当成两次单击了——
	## 这里是测「双点逻辑」，把计时起点拨到此刻，不让机器快慢决定用例结果。
	solo.set("_tap_msec", Time.get_ticks_msec())
	if not _press_hand_card(solo, 980):
		_fails.append("第一下之后手牌重建，第二下的牌控件找不到了")
	_eq("双击直接打出装备", me.hand_cards.size(), 0)
	_eq("双击后选中状态清掉", int(solo.get("selected_card_id")), -1)
	_eq("双击直接出牌仅记录一次", eng.recent_plays.size(), 1)
	var flight := solo.find_child("ActivePlay_1", true, false)
	if flight == null:
		_fails.append("没有出现装备平移动画")
	else:
		_eq("武器落入武器槽", flight.get("destination"), "weapon")
		_eq("自用牌没有连线", flight.get("targets").size(), 0)
		_eq("装备到达前槽位暂不画牌", solo.get("_fx_dir").in_flight.has(980), true)
		flight.call("_step", 0.45)
		_eq("装备在出牌区停留", flight.get("segments").size(), 0)
		var view := flight.get("views")[0] as Control
		_eq("停留牌面覆盖出牌区", view.get_global_rect().is_equal_approx(zone.get_global_rect()), true)
		flight.call("_step", 1.6)
		var slot := (solo.get("_own_hero_box") as Control).find_child("Tip_weapon", true, false) as Control
		if slot == null:
			_fails.append("找不到本人武器槽")
		else:
			_eq("落地缩放至装备槽尺寸", view.get_global_rect().is_equal_approx(slot.get_global_rect()), true)
	var weapon: Dictionary = me.equipment["weapon"]
	if String(weapon.get("name", "")) != "青龙偃月刀" or me.hand_cards.size() != 0:
		_fails.append("双击出牌后未装备（手里还剩 %d 张）" % me.hand_cards.size())
	if int(solo.get("selected_card_id")) != -1:
		_fails.append("牌都装上身了，手里那张还挂着选中态")
	_eq("双击出牌后恢复灰色", zone.get_theme_stylebox("panel"), solo.get("_zone_idle"))

	## 单击选中 + 出牌区确认仍然可用。
	me.hand_cards = [_equip_card(982, "青釭剑", CardData.EquipKind.WEAPON, 2)]
	solo.call("_refresh")
	if not _press_hand_card(solo, 982):
		_fails.append("找不到第二张装备牌")
	_eq("单击装备仍激活出牌区", zone.mouse_filter, Control.MOUSE_FILTER_STOP)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	solo.call("_on_player_row_clicked", click, HUMAN)
	_eq("单击装备点本人不直接打出", me.hand_cards.size(), 1)
	zone.gui_input.emit(click)
	if me.hand_cards.size() != 0 or String((me.equipment["weapon"] as Dictionary).get("name", "")) != "青釭剑":
		_fails.append("出牌区确认后未装备青釭剑（手里还剩 %d 张）" % me.hand_cards.size())
	_eq("出牌区确认也记录主动出牌", eng.recent_plays.size() >= 2, true)

	## 要点人的牌：双击只选中、瞄准，不许替玩家挑目标。
	me.attack_used = 0
	me.hand_cards = [_attack_card(981)]
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	solo.call("_refresh")
	var vhp := int(eng.get_player(victim).hp)
	_press_hand_card(solo, 981)
	_press_hand_card(solo, 981)
	if int(solo.get("selected_card_id")) != 981 or not bool(solo.get("targeting_mode")):
		_fails.append("双击【肘】没进瞄准态，玩家还得再点一次那张牌")
	if int(eng.get_player(victim).hp) != vhp or not _has_card(me, 981):
		_fails.append("双击把【肘】自己打出去了，目标都没选")

	## 打不出的牌：双击只解释原因，不能悄悄把牌选中。
	me.attack_used = 1
	solo.set("selected_card_id", -1)
	solo.set("targeting_mode", false)
	solo.call("_refresh")
	_press_hand_card(solo, 981)
	_press_hand_card(solo, 981)
	if int(solo.get("selected_card_id")) == 981:
		_fails.append("这一回合已经出过【肘】，双击却还是把它选中了")
	_eq("不可出手牌不会激活", zone.get_theme_stylebox("panel"), solo.get("_zone_idle"))

	## 响应选牌允许任意手牌被点起，但只有合规的那张能让出牌区变黄。
	me.hand_cards.append(_dodge_card(982))
	eng.pending_action = {"type": "await_dodge", "target": HUMAN, "source": victim, "card": {}}
	solo.call("_refresh")
	solo.call("_on_card_clicked", 981)
	_eq("不能以肘响应闪", zone.get_theme_stylebox("panel"), solo.get("_zone_idle"))
	solo.call("_on_card_clicked", 982)
	_eq("选中闪激活出牌区", zone.get_theme_stylebox("panel"), solo.get("_zone_active"))
	solo.call("_on_card_clicked", 982)
	_eq("取消响应选牌后恢复灰色", zone.get_theme_stylebox("panel"), solo.get("_zone_idle"))

	## 轮到别人时双击什么也不做：托管/联机下这张牌是别人的手牌。
	me.attack_used = 0
	solo.set("selected_card_id", -1)
	solo.set("targeting_mode", false)
	eng.current_player_id = victim
	eng.pending_action = {"type": "await_play", "player": victim}
	solo.call("_refresh")
	_press_hand_card(solo, 981)
	_press_hand_card(solo, 981)
	if int(solo.get("selected_card_id")) == 981 or bool(solo.get("targeting_mode")):
		_fails.append("不是自己的回合，双击照样选中了手牌")
	solo.queue_free()


## 弃牌阶段一次点几张：以前是一张张点、每点一张就重问一遍，
## 弃五张要点五轮。现在攒够了一起按「弃置选中的 N 张」。
## 上限跟着「还需弃置几张」走：只能弃一张的时候，第二下点不动。
func _check_discard_multi_pick() -> void:
	var solo := _make_table("测试谦", "刘备", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var me := eng.get_player(HUMAN)
	var limit := me.hand_limit()
	me.hand_cards = []
	for i in limit + 3:
		me.hand_cards.append(_dodge_card(990 + i))
	var over := me.hand_cards.size() - limit
	if over < 2:
		_fails.append("弃牌用例凑不出「一次弃多张」，手牌上限 %d" % limit)
		solo.queue_free()
		return
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.DISCARD
	eng.pending_action = {}
	solo.call("_refresh")
	if int(solo.get("_hand_pick_need")) != over:
		_fails.append("弃牌阶段的张数上限没跟上（还需弃 %d，界面记 %d）"
				% [over, int(solo.get("_hand_pick_need"))])
	var box := solo.get("_response_box") as Control
	if box == null:
		_fails.append("弃牌阶段没有响应面板")
		solo.queue_free()
		return
	var caption := String((_prompt_parts(box))["caption"])
	if not caption.contains("可一次点几张"):
		_fails.append("弃牌问句还写着一张张点：%s" % caption)

	## 一张都没挑：按钮是灰的，标题写着 0 张。
	var titles: Array = (_prompt_parts(box))["titles"]
	if titles.is_empty() or not String(titles[0]).contains(" 0 张"):
		_fails.append("没选牌时按钮没写明 0 张：%s" % str(titles))

	## 一次点 over 张，一起弃掉，回合交给下一家。
	for i in over:
		solo.call("_on_card_clicked", 990 + i)
	if (solo.get("_hand_pick_ids") as Array).size() != over:
		_fails.append("只记上了 %d 张，用例要 %d 张"
				% [(solo.get("_hand_pick_ids") as Array).size(), over])
	titles = (_prompt_parts(box))["titles"]
	if not _press_button(box, "弃置选中的 %d 张" % over):
		_fails.append("凑够张数后找不到那颗按钮：%s" % str(titles))
	if me.hand_cards.size() != limit:
		_fails.append("一次弃 %d 张没收到位，剩 %d 张" % [over, me.hand_cards.size()])
	if eng.current_player_id == HUMAN:
		_fails.append("弃够了回合却没交给下一家")
	if int(solo.get("_hand_pick_need")) != 0:
		_fails.append("回合都走了，挑牌模式还开着")

	## 只差一张的时候：第二下点不动，弃掉那一张才轮转。
	## 这一轮交给引擎自己的 end_turn 进弃牌阶段，不手动挂 DISCARD：
	## 上一家刚被用例接力走过一拍，手牌、pending 都要归位才量得准。
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	me.attack_used = 0
	me.hand_cards = []
	for i in limit + 1:
		me.hand_cards.append(_dodge_card(1010 + i))
	solo.call("_on_end_turn")
	if eng.turn_phase != GameEngine.TurnPhase.DISCARD:
		_fails.append("结束回合没进弃牌阶段，只差一张的用例没法测")
		solo.queue_free()
		return
	if int(solo.get("_hand_pick_need")) != 1:
		_fails.append("只差一张时上限记成了 %d" % int(solo.get("_hand_pick_need")))
	solo.call("_on_card_clicked", 1010)
	solo.call("_on_card_clicked", 1011)
	if _pick_ids(solo) != [1010]:
		_fails.append("只能弃一张，界面却收了两张：%s" % str(solo.get("_hand_pick_ids")))
	solo.call("_on_card_clicked", 1010)
	if not (solo.get("_hand_pick_ids") as Array).is_empty():
		_fails.append("点掉之后名单没清空")
		solo.queue_free()
		return
	## 名单空着按确认不算数：牌一张没弃，回合也还不该走。
	solo.call("_confirm_hand_pick")
	if me.hand_cards.size() != limit + 1 or eng.current_player_id != HUMAN:
		_fails.append("空名单按确认，弃牌阶段竟然被算成了已处理")
	solo.call("_on_card_clicked", 1011)
	solo.call("_confirm_hand_pick")
	if me.hand_cards.size() != limit:
		_fails.append("补选一张后按确认没弃掉（剩 %d 张）" % me.hand_cards.size())
	if eng.current_player_id == HUMAN:
		_fails.append("弃完最后一张，回合还挂在自己身上")
	solo.queue_free()


## 【音乐】判定方块（GREAT：本回合不能摸牌）后，仍在出牌阶段；主动结束回合
## 才会因手牌超限进入弃牌阶段——弃牌这条路全程只能点手牌。
## 2026-10-17 那次「音乐的弃牌选不了手牌」不在引擎，而在牌控件读了一个
## 这版 Godot 没有的属性（click_count），按下当场报错、信号一个也发不出来，
## 桌面根本收不到「点了这张」。所以这里必须走真实按下事件，不能直接调桌面方法。
func _check_indulgence_discard_click() -> void:
	var solo := _make_table("测试谦", "刘备", 3)
	if solo == null:
		return
	var eng := _engine(solo)
	var me := eng.get_player(HUMAN)
	## 牌堆钉成方块：【音乐】判定方块 → GREAT，本回合不能摸牌但不会跳过出牌阶段
	eng.deck.clear()
	for i in 12:
		eng.deck.append(_dodge_card(1300 + i))
	me.judge_area = [_mk_stratagem(1320, "音游", CardData.StratagemKind.INDULGENCE)]
	me.hand_cards = []
	for i in me.hand_limit() + 3:
		me.hand_cards.append(_dodge_card(1330 + i))
	## 判定翻开后新增了「烦死了」窗口：别的玩家手里要是正好有，就会先挂在响应上，
	## 这个用例只关心方块判定后的出牌→弃牌，所以先把全桌的【烦死了】摘掉。
	for p in eng.players.values():
		var kept: Array = []
		for c in p.hand_cards:
			if eng.card_tag(c) != "nullification":
				kept.append(c)
		p.hand_cards = kept
	## 由上一家交棒：判定方块后进入自己的出牌阶段，但本回合不能摸牌
	var n := eng.seat_order.size()
	var idx := eng.seat_order.find(HUMAN)
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {}
	eng.current_player_id = eng.seat_order[(idx - 1 + n) % n]
	eng._advance_turn()
	solo.call("_refresh")
	var face = solo.get("_judge_zone").face
	if not eng.is_judging() or not face.visible or float(solo.get("_prompt_left")) > 0:
		_fails.append("【音游】判定期间应显示判定牌，暂停出牌倒计时")
	solo.set("_local_paused", true)
	solo.call("_tick_judge", 1.0)
	if not is_zero_approx(eng.judge_elapsed):
		_fails.append("【音游】暂停时判定牌仍在计时")
	solo.set("_local_paused", false)
	solo.call("_tick_judge", 0.2)
	if not eng.is_judging() or face.card != eng.pending_action.card or face.card.suit != CardData.Suit.DIAMONDS:
		_fails.append("【音游】应展示实际方块判定牌")
	solo.call("_tick_judge", 0.5)
	if face.visible or eng.is_judging():
		_fails.append("【音游】结果展示结束后判定牌应隐藏")
	if eng.turn_phase != GameEngine.TurnPhase.PLAY:
		_fails.append("【音乐】方块判定后应进出牌阶段（现在 %d）" % int(eng.turn_phase))
		solo.queue_free()
		return
	if not me.no_draw:
		_fails.append("【音乐】方块判定后 no_draw 没置上")
	## 手牌已超上限：主动结束出牌阶段，应进入弃牌阶段
	eng.end_turn(HUMAN)
	if eng.turn_phase != GameEngine.TurnPhase.DISCARD:
		_fails.append("【音乐】结束后没进弃牌阶段（现在 %d）" % int(eng.turn_phase))
		solo.queue_free()
		return
	solo.call("_refresh")
	var over := me.hand_cards.size() - me.hand_limit()
	if int(solo.get("_hand_pick_need")) != over:
		_fails.append("弃牌阶段没开成挑 %d 张：need=%d"
				% [over, int(solo.get("_hand_pick_need"))])
		solo.queue_free()
		return
	var cid := int(me.hand_cards[0].get("card_id", -1))
	if not _press_hand_card(solo, cid):
		_fails.append("弃牌阶段手牌排里找不到牌，点击路径没测到")
		solo.queue_free()
		return
	if _pick_ids(solo) != [cid]:
		_fails.append("点了一下手牌却没勾上：%s" % str(solo.get("_hand_pick_ids")))
	## 再点一下是取消勾选：挑牌模式下这两下不算双击出牌
	if not _press_hand_card(solo, cid):
		_fails.append("取消勾选时那张牌控件找不到了")
	elif not (solo.get("_hand_pick_ids") as Array).is_empty():
		_fails.append("再点一下没能取消勾选：%s" % str(solo.get("_hand_pick_ids")))
	for i in over:
		_press_hand_card(solo, int(me.hand_cards[i].get("card_id", -1)))
	if _pick_ids(solo).size() != over:
		_fails.append("点了 %d 张只记上 %d 张" % [over, _pick_ids(solo).size()])
	solo.call("_confirm_hand_pick")
	if me.hand_cards.size() != me.hand_limit():
		_fails.append("弃完手里还剩 %d 张（上限 %d）" % [me.hand_cards.size(), me.hand_limit()])
	if eng.current_player_id == HUMAN:
		_fails.append("【音乐】这一回合弃完没交给下一家")
	solo.queue_free()


## 抹掉桌面上「上一拍点了哪张牌」的记录：连着两下在本自检里是同毫秒发的，
## 真实玩家中间隔的是几百毫秒。要测「再点一下取消选中」就得先松开这块表。
func _untap(table: Control) -> void:
	table.set("_tap_msec", -1)


## 真的按下那张牌：从手牌排里找到它，喂一个左键按下事件给牌控件。
## 走这条路才测得到 CardView 自己那段代码——直接调桌面的 _on_card_clicked 会整段绕过。
func _press_hand_card(table: Control, cid: int) -> bool:
	var box := table.get("_hand_box") as Control
	if box == null:
		return false
	for view in box.get_children():
		## 认牌不认类：这里一旦写上 CardView，自检就要在编译期把牌控件连同
		## 主题脚本一起编一遍，而 --script 起手的 autoload 还没就位。
		if not view.has_method("card_id") or int(view.call("card_id")) != cid:
			continue
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		view.call("_on_gui_input", ev)
		return true
	return false


func _mk_stratagem(cid: int, cname: String, kind: int) -> Dictionary:
	return {"card_id": cid, "suit": CardData.Suit.HEARTS, "number": 6,
			"card_type": CardData.CardType.STRATAGEM, "kind": kind,
			"name": cname, "attack_range": 0}


## 装备摊在座位牌外侧、判定区的牌摊在内侧：这是这一轮桌面唯一的位置约定，
## 量的是「沿座位到中心的这条半径，装备比座位更外、判定比座位更里」。
## 人自己那张钉在下沿，外侧会被桌布边 clamp 回来，所以量对家那一家。
func _check_seat_strips() -> void:
	var solo := _make_table("测试谦", "刘备", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var far := str(eng.seat_order[(eng.seat_order.find(HUMAN) + eng.seat_order.size() / 2) % eng.seat_order.size()])
	var p := eng.get_player(far)
	p.equipment["weapon"] = _weapon_card(1000, "贯石斧", 3)
	p.equipment["armor"] = _equip_card(1001, "八卦阵", CardData.EquipKind.ARMOR, 0)
	p.judge_area = [{"card_id": 1002, "suit": CardData.Suit.HEARTS, "number": 6,
			"card_type": CardData.CardType.STRATAGEM,
			"kind": CardData.StratagemKind.INDULGENCE,
			"name": "音游", "attack_range": 0}]
	solo.call("_refresh")
	var area := solo.get("_table_area") as Control
	if area == null:
		_fails.append("没有桌布，牌带用例量不了")
		solo.queue_free()
		return
	area.size = Vector2(940, 460)
	solo.call("_layout_seat_badges")
	var badges := solo.get("_player_rows") as Dictionary
	var judge := solo.get("_seat_judge") as Dictionary
	var badge := badges[far] as Control
	var bar := badge.find_child("EquipBar", true, false) as Control
	if bar == null or not bar.tooltip_text.contains("贯石斧") or not bar.tooltip_text.contains("八卦阵"):
		_fails.append("对家装备应放入面板四槽")
	if solo.find_child("Equip_" + far, true, false) != null:
		_fails.append("装备重复显示在面板外侧")
	var strip := judge[far] as Control
	if strip.get_global_rect().intersects(badge.get_global_rect()) or not area.get_global_rect().encloses(strip.get_global_rect()):
		_fails.append("判定区应紧贴面板外侧且不出界")
	solo.queue_free()


## 周瑜【反间】在界面上的两条腿：发动的一侧「一张牌都不用挑，点人就完事」，
## 被问的一侧摆出四颗花色按钮。规则本身由 test_engine 盯，这里只盯接线。
func _check_fanjian_ui() -> void:
	var solo := _make_table("测试谦", "周瑜", 4)
	if solo == null:
		return
	var eng := _engine(solo)
	var me := eng.get_player(HUMAN)
	for raw in eng.seat_order:
		var p := eng.get_player(str(raw))
		if p == null:
			continue
		p.hand_cards = []
	## 武将牌上的主动技该有一颗按钮，否则这条链在界面上是断的。
	var btns: Dictionary = solo.get("_skill_buttons")
	if not btns.has("反间"):
		_fails.append("周瑜的技能排上没有【反间】按钮：%s" % str(btns.keys()))
		solo.queue_free()
		return
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	me.fanjian_used = false
	me.hand_cards = [_attack_card(970)]		# 黑桃肘：待会儿猜黑桃就算猜对
	solo.call("_refresh")

	solo.call("_on_skill_pressed", "反间")
	if String(solo.get("_skill_aim")) != "反间":
		_fails.append("点【反间】没进入瞄准态")
	## 反间吃的是随机那一张，不是玩家挑的那一张：点手牌不许攒进送出名单。
	solo.call("_on_card_clicked", 970)
	if not (solo.get("pending_target_card_ids") as Array).is_empty():
		_fails.append("【反间】不需要挑牌，点手牌却进了送出名单")
	if int(solo.get("selected_card_id")) != -1:
		_fails.append("【反间】瞄准态里点手牌把选牌态也带起来了")
	var state: Dictionary = eng.get_game_state(HUMAN)
	var marks: Array = solo.call("_marked_pids", state)
	if marks.is_empty():
		_fails.append("【反间】瞄准态下一个目标都没框，这条链在空转")
		solo.queue_free()
		return
	var victim := str(marks[0])
	var vhp := int(eng.get_player(victim).hp)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	solo.call("_on_player_row_clicked", click, victim)
	if String(eng.pending_action.get("type", "")) != "await_fanjian":
		_fails.append("点目标没把【反间】那一问挂上桌")
		solo.queue_free()
		return
	if String(solo.get("_skill_aim")) != "":
		_fails.append("【反间】发动之后还挂在瞄准态")
	## 被问的是机器人座位：这一问轮不到真人点，桌面上不该有面板。
	solo.call("_refresh")
	var quiet_box := solo.get("_response_box") as Control
	if quiet_box != null and quiet_box.get_child_count() != 0:
		_fails.append("【反间】问的是机器人，桌面却给真人摆出了一块面板")
	eng.respond_fanjian(victim, "黑桃")

	## 反过来问的是真人：四颗花色按钮，点哪颗就把那一问答掉。
	var caster := eng.get_player(victim)
	caster.hero_name = "周瑜"
	caster.fanjian_used = false
	caster.hand_cards = [_attack_card(971)]
	eng.current_player_id = victim
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": victim}
	var h0 := me.hand_cards.size()
	if not bool(eng.use_skill(victim, "反间", {"target": HUMAN})["success"]):
		_fails.append("另一侧的【反间】发不起来，问句用例在空转")
		solo.queue_free()
		return
	solo.call("_refresh")
	var box := solo.get("_response_box") as Control
	if box == null or box.get_child_count() == 0:
		_fails.append("await_fanjian 没有生成响应面板")
		solo.queue_free()
		return
	var parts: Dictionary = _prompt_parts(box)
	if not String(parts["caption"]).contains("反间"):
		_fails.append("反间问句没提【反间】：%s" % String(parts["caption"]))
	var titles: Array = parts["titles"]
	for s in CardData.SUIT_CN:
		if not titles.has(str(s)):
			_fails.append("反间问句缺了「%s」这颗按钮：%s" % [str(s), str(titles)])
	if not _press_button(box, "黑桃"):
		_fails.append("反间问句上点不到【黑桃】")
		solo.queue_free()
		return
	if String(eng.pending_action.get("type", "")) == "await_fanjian":
		_fails.append("点了花色却没把那一问答掉")
	if not _has_card(me, 971):
		_fails.append("猜完花色，那张牌没落到被问的人手里")
	if me.hand_cards.size() != h0 + 1:
		_fails.append("反间那张牌没进手（%d -> %d）" % [h0, me.hand_cards.size()])
	if int(me.hp) != int(me.max_hp):
		_fails.append("牌是黑桃、猜的也是黑桃，猜对了不该挨这 1 点")
	## 上一轮那张已经归了猜的人，这一轮再塞一张黑桃：猜红桃就是猜错。
	eng.pending_action = {"type": "await_play", "player": victim}
	caster.fanjian_used = false
	caster.hand_cards = [_attack_card(972)]
	if not bool(eng.use_skill(victim, "反间", {"target": HUMAN})["success"]):
		_fails.append("第二轮【反间】发不起来，猜错那一支没测到")
		solo.queue_free()
		return
	var mhp := int(me.hp)
	solo.call("_refresh")
	if not _press_button(box, "红桃"):
		_fails.append("反间问句上点不到【红桃】")
		solo.queue_free()
		return
	if int(me.hp) != mhp - 1:
		_fails.append("猜错花色没挨上那 1 点伤害")
	solo.queue_free()


## 技能排上只该留真能点一下发动的按钮。
## 数据表里 is_passive=false 的技远不止这四个：奸雄/刚烈/反馈/连营是自动触发的，
## 奇袭走的是「把黑牌当小测打出去」那条路，突袭/国色这一版还没做规则。
## 把这些也做成按钮，点下去只换来一句驳回，玩家只会以为界面坏了。
func _check_skill_button_row() -> void:
	var want := {
		"周瑜": ["反间"], "孙权": ["制衡"], "黄盖": ["苦肉"], "刘备": ["仁德"],
		"曹操": [], "甘宁": [], "陆逊": [], "张辽": [], "大乔": [],
	}
	for hero in want:
		var solo := _make_table("测试谦", String(hero), 2)
		if solo == null:
			return
		var eng := _engine(solo)
		if eng != null and eng.get_player(HUMAN).hero_name != String(hero):
			_fails.append("%s 这桌没把武将钉上：%s" % [hero, eng.get_player(HUMAN).hero_name])
		var got: Array = []
		for s in (solo.get("_skill_buttons") as Dictionary):
			got.append(String(s))
		var names: Array = want[hero]
		for n in names:
			if not got.has(String(n)):
				_fails.append("%s 的技能排上少了【%s】：%s" % [hero, String(n), str(got)])
		for s in got:
			if not names.has(String(s)):
				_fails.append("%s 的技能排上多了一颗按不动的按钮【%s】" % [hero, String(s)])
		solo.queue_free()


func _has_card(player: GameEngine.PlayerState, cid: int) -> bool:
	for card in player.hand_cards:
		if int(card.get("card_id", -1)) == cid:
			return true
	return false


## 桌面一圈座位牌：真人守下沿正中，其余顺时针绕上半圈，八个人也得匀开不叠。
## 老写法把上半圈按「角度」等分，可桌布是扁的——同样的 dθ 在顶上横着挪得远、
## 在两头只竖着挪一点点，于是人一多就变成两头挤一坨、顶上空一片，牌子直接互相压住。
## 上方座位水平对齐，判定区在各自面板下方。
func _check_seat_row() -> void:
	var table := _make_table("测试谦", "刘备", 7)
	if table == null:
		return
	table.call("_refresh")
	var area := table.get("_table_area") as Control
	var badges := table.get("_player_rows") as Dictionary
	if area == null or badges == null or badges.size() != 8:
		_fails.append("八人局凑不齐 8 张座位牌：%d 张"
				% (0 if badges == null else badges.size()))
		table.queue_free()
		return

	## 无头模式容器还没排版，先把手牌上方那块桌布撑成常见尺寸再量。
	area.size = Vector2(940, 460)
	table.call("_layout_seat_badges")

	var order: Array = _engine(table).seat_order
	var n := order.size()
	var me_idx := order.find(HUMAN)
	if me_idx < 0:
		_fails.append("座位顺序里没有真人")
		table.queue_free()
		return

	var centers := {}
	var rects: Array[Rect2] = []
	for pid in order:
		var badge := badges.get(str(pid)) as Control
		if badge == null:
			_fails.append("%s 没有座位牌" % str(pid))
			continue
		var r := Rect2(badge.position, badge.size * badge.scale)
		rects.append(r)
		if pid != HUMAN:
			_eq("座位顶边对齐", is_equal_approx(r.position.y, 49.0), true)
			var judge := table.get("_seat_judge")[pid] as Control
			_eq("判定区在下方", judge.position.y > r.end.y, true)
		centers[str(pid)] = r.get_center()
		if r.position.x < 0.0 or r.position.y < 0.0 \
				or r.end.x > area.size.x + 0.5 or r.end.y > area.size.y + 0.5:
			_fails.append("%s 的座位牌压出了桌布：%s" % [str(pid), r])

	for i in rects.size():
		for j in range(i + 1, rects.size()):
			if rects[i].grow(-1.0).intersects(rects[j].grow(-1.0)):
				_fails.append("两张座位牌叠在一起：%s / %s" % [rects[i], rects[j]])

	var mid := area.size.x / 2.0
	var mine: Vector2 = centers[HUMAN]
	if mine.x >= mid:
		_fails.append("本人面板应在左侧")

	## 顺时针一家家往左：右手边的下家最靠右，一路 x 递减到左手边的上家。
	## 我自己那张钉在手牌条上方正中，不在这条单调序列里，从第一家开始比。
	var prev_x := 0.0
	for step in range(1, n):
		var at: Vector2 = centers[str(order[(me_idx + step) % n])]
		if step > 1 and at.x >= prev_x:
			_fails.append("顺时针第 %d 家没有更靠左（x=%.1f，上一家 %.1f）"
					% [step, at.x, prev_x])
		prev_x = at.x

	## 左右对称：右手第 k 家与左手第 k 家关于中线镜像。
	for step in range(1, maxi(2, n >> 1) + 1):
		var a: Vector2 = centers[str(order[(me_idx + step) % n])]
		var b: Vector2 = centers[str(order[(me_idx - step + n * 2) % n])]
		if absf(a.x - mid + (b.x - mid)) > 2.0 or absf(a.y - b.y) > 2.0:
			_fails.append("第 %d 家左右不对称：(%.1f,%.1f) / (%.1f,%.1f)"
					% [step, a.x, a.y, b.x, b.y])

	## 间距均匀：绕一圈最挤的一对不该明显挤过最松的一对。
	var gaps: Array[float] = []
	for step in range(2, n):
		var p: Vector2 = centers[str(order[(me_idx + step - 1) % n])]
		var q: Vector2 = centers[str(order[(me_idx + step) % n])]
		gaps.append(p.distance_to(q))
	var lo: float = gaps.min()
	var hi: float = gaps.max()
	if hi > lo * 1.3:
		_fails.append("邻座间距不匀：最松 %.1f，最挤 %.1f" % [hi, lo])

	table.queue_free()


func _check_badge_fit() -> void:
	var table := _make_table("测试谦", "刘备", 7)
	var area := table.get("_table_area") as Control
	var rows: Dictionary = table.get("_player_rows")
	for dims in [Vector2(1280, 720), Vector2(1024, 600), Vector2(1600, 900)]:
		area.size = dims
		table.call("_layout_seat_badges")
		var own := rows[HUMAN] as Control
		var regions: Array[Rect2] = []
		for pid in rows:
			var seat := rows[pid] as Control
			var rect := Rect2(seat.position, seat.size * seat.scale)
			if pid != HUMAN and not rect.size.is_equal_approx(own.size * own.scale * 0.8):
				_fails.append("缩放后未保持八成比例")
			for region in regions:
				if region.intersects(rect):
					_fails.append("角色面板重叠 %s" % dims)
			regions.append(rect)
	table.queue_free()


## 谁在动手得一眼看出来：行动者那张座位牌罩一层呼吸金光，轮到自己时整块桌布泛暖。
## 两条线索各管各的，所以分开断言 —— 金光跟的是当前行动者，暖色只在我这一回合亮起。
## 挨一下炸开的那圈光环也一样：它只负责瞄一眼，过完寿命要自己收掉，
## 桌面彻底静下来时特效层连帧回调都不该再占着（舒适度也包括不白烧帧）。
func _check_turn_focus() -> void:
	var table := _make_table("测试谦", "刘备", 3)
	if table == null:
		return
	table.call("_refresh")
	var eng := _engine(table)
	var area := table.get("_table_area") as Control
	## 无头模式没有排版，先把桌布撑开量出座位牌，锚点才带得上尺寸。
	area.size = Vector2(940, 460)
	table.call("_layout_seat_badges")
	var fx := table.get("_fx") as Control
	var surface := table.get("_surface") as Control
	if fx == null or surface == null:
		_fails.append("拿不到特效层或桌布，回合高光检查在空转")
		table.queue_free()
		return

	var other := String(eng.seat_order[(eng.seat_order.find(HUMAN) + 1) % eng.seat_order.size()])
	eng.phase = GameEngine.GamePhase.PLAYING
	eng.current_player_id = other
	table.call("_refresh")
	var own_box := table.get("_own_hero_box") as Control
	var own_title := own_box.find_child("OwnHeroTitle", true, false) as Label
	var other_title := table.get("_player_rows")[other].find_child("HeroTitle", true, false) as Label
	if own_box.find_child("KingdomChip", true, false) != null:
		_fails.append("本人面板仍有势力方框")
	var gold := Color("#f0c040")
	if own_title == null or own_title.get_theme_color("font_color") == gold or other_title.get_theme_color("font_color") != gold:
		_fails.append("对手回合应只高亮对手名字")
	if String(table.get("_focus_pid")) != other:
		_fails.append("别人的回合，高光没有跟到行动者身上：%s"
				% String(table.get("_focus_pid")))
	if (fx.call("focus_rect") as Rect2).size.x <= 0.0:
		_fails.append("行动者的座位框是空的，金光罩不到人")
	if bool(surface.get("_mine_turn")):
		_fails.append("不是自己的回合，桌布已经泛暖")
	if not bool(fx.call("is_processing")):
		_fails.append("有金光在呼吸却没开帧回调，动画根本不会动")

	## 轮到自己：金光搬到我这张牌上，桌布同时暖起来。
	eng.current_player_id = HUMAN
	table.call("_refresh")
	own_title = own_box.find_child("OwnHeroTitle", true, false) as Label
	if own_title == null or own_title.text.contains("▶") or own_title.get_theme_color("font_color") != gold:
		_fails.append("本人回合应显示金色名字且无三角")
	other_title = table.get("_player_rows")[other].find_child("HeroTitle", true, false) as Label
	if other_title.get_theme_color("font_color") == gold:
		_fails.append("回合结束后对手名字仍为金色")
	if not bool(surface.get("_mine_turn")):
		_fails.append("轮到自己，桌布没有泛暖")
	if String(table.get("_focus_pid")) != HUMAN:
		_fails.append("轮到自己，高光还挂在别人身上")

	## 一局结束：两条线索一起收，别让金色桌面陪着结算面板站场。
	eng.phase = GameEngine.GamePhase.FINISHED
	table.call("_refresh")
	if not String(table.get("_focus_pid")).is_empty():
		_fails.append("对局已经结束，高光还跟着某一家")
	if bool(surface.get("_mine_turn")):
		_fails.append("对局已经结束，桌布还在泛暖")

	## 掉血：飘字旁边要炸出一圈光环，并且到点自己消失。
	eng.phase = GameEngine.GamePhase.PLAYING
	table.call("_refresh")
	table.call("_fx_damage", other, 1)
	if (fx.call("bursts") as Array).is_empty():
		_fails.append("掉血没有炸出光环，命中少了那一下反馈")
	fx.call("_process", 0.5)
	if not (fx.call("bursts") as Array).is_empty():
		_fails.append("光环过完寿命还赖在桌上")

	table.set("_focus_pid", "")
	fx.call("set_focus", Rect2())
	fx.call("set_marks", [])
	fx.call("_process", 0.016)
	if bool(fx.call("is_processing")):
		_fails.append("特效层静息时仍在跑 _process")

	table.queue_free()


## 选中一张可打出的牌并打出，验证手牌确实减少。
func _check_play_and_end_turn(table: Control) -> void:
	var eng := _engine(table)
	if eng.current_player_id != HUMAN or eng.turn_phase != GameEngine.TurnPhase.PLAY:
		return   # 首回合可能不属于真人，全量对局会覆盖这条路径
	var victim := ""
	for pid in eng.seat_order:
		if str(pid) != HUMAN:
			victim = str(pid)
			break
	if victim == "":
		_fails.append("没有对手座位")
		return

	## 随机初手可能全是响应牌，固定加入一张无需指定目标的武器。
	eng.get_player(HUMAN).hand_cards.push_front(_weapon_card(9831, "贯石斧", 3))
	table.call("_refresh")
	var state: Dictionary = eng.get_game_state(HUMAN)
	var playable: Array = table.call("_playable_card_ids", state)
	if playable.is_empty():
		var hand: Array = eng.get_player(HUMAN).hand_cards
		if not hand.is_empty():
			_fails.append("出牌阶段没有任何可打出的牌（手牌 %d 张）" % hand.size())
		return

	var played_any := false
	var skipped: Array[int] = []
	for _try in playable.size():
		var hand2: Array = eng.get_player(HUMAN).hand_cards
		var cid := -1
		for c in hand2:
			var one := int((c as Dictionary).get("card_id", -1))
			if one in playable and not skipped.has(one):
				cid = one
				break
		if cid < 0:
			break
		## 要不要目标交给桌面自己判断，测试不再抄一份牌表（抄漏一次就误报）。
		var card := _find_in_hand(eng, cid)
		var targets: Array[String] = []
		if bool(table.call("_needs_target", card)):
			if GameEngine.card_tag(card) == "borrow_sword":
				skipped.append(cid)   # 借刀要连点两个人，由全量对局那段覆盖
				continue
			targets.append(victim)
		var before := _hand_count(table)
		table.call("_on_card_clicked", cid)
		if targets.is_empty():
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = true
			(table.get("_play_zone") as Panel).gui_input.emit(click)
		else:
			table.call("_play_selected", targets)
		if _hand_count(table) < before:
			played_any = true
		else:
			skipped.append(cid)
		if eng._blocking_pending():
			break
		await process_frame
	if not played_any:
		_fails.append("出牌阶段一张牌都打不出去")


func _find_in_hand(eng: GameEngine, cid: int) -> Dictionary:
	for c in eng.get_player(HUMAN).hand_cards:
		if int((c as Dictionary).get("card_id", -1)) == cid:
			return c as Dictionary
	return {}


func _check_response_panel(table: Control) -> void:
	var eng := _engine(table)
	eng.pending_action = {"type": "await_dodge", "target": HUMAN, "source": "bot_0", "card": {}}
	table.call("_refresh")
	var box: VBoxContainer = table.get("_response_box")
	if box.get_child_count() == 0:
		_fails.append("await_dodge 时响应面板没有生成任何控件")
	var has_cancel := false
	for child in box.get_children():
		for btn in child.get_children():
			if btn is Button and str(btn.text).contains("放弃"):
				has_cancel = true
	if not has_cancel:
		_fails.append("响应面板缺少【放弃】按钮")
	eng.pending_action = {}
	table.call("_refresh")
	if box.get_child_count() != 0:
		_fails.append("pending 清空后响应面板未收起")


## 联机桌面走的是服务器报文这条路：桌面只认逐人包 your_state，别人那一格靠
## 共享包 game_state 补画。单人那套直接塞 pending_action，量不到适配层与订阅
## 环节——「点了牌面却没把响应发出去」恰恰只可能断在这里，所以照着真服务器的
## 包形状再走一遍：家委会那一池牌是桌上唯一要点牌面作答的问句。
func _check_harvest_online() -> void:
	var table := _make_table("联机选牌", "周瑜", 0)
	if table == null:
		return
	var eng = load("res://scripts/net/net_engine.gd").new()
	_net_sent.clear()
	eng.call("setup", _capture_net, ON)
	table.call("setup_online", eng, ON, "联机选牌")
	table.call("_on_net_message", {"type": "your_state", "data": _net_state_with_harvest()})

	var views := _row_card_views(table)
	if views.size() != 4:
		_fails.append("联机选牌没摆齐家委会的整池牌：%d 张（逐人包里有 4 张）" % views.size())
	else:
		table.call("_on_harvest_pick", 18)
		var pkt: Dictionary = _net_sent[_net_sent.size() - 1] if not _net_sent.is_empty() else {}
		if String(pkt.get("type", "")) != "harvest_pick":
			_fails.append("点牌没发出 harvest_pick：%s" % str(pkt.get("type", "")))
		elif int(pkt.get("card_id", -1)) != 18:
			_fails.append("发出去的牌号不对：%s（应 18）" % str(pkt.get("card_id")))

	## 重连/接管时共享包也会补一份进来：坐着的人不能被它抹成空白屏。
	table.call("_on_net_message", {"type": "game_state", "data": _net_state_with_harvest()})
	if _row_card_views(table).size() != 4:
		_fails.append("共享包把联机选牌的整池牌抹空了：只剩 %d 张"
				% _row_card_views(table).size())
	table.call("_unbind_net")
	table.queue_free()


func _capture_net(data: Dictionary) -> void:
	_net_sent.append(data)


func _net_card(cid: int, cname: String, kind: String, ctype: String) -> Dictionary:
	return {"card_id": cid, "suit": "黑桃", "suit_color": "black", "number": (cid % 13) + 1,
			"card_type": ctype, "kind": kind, "name": cname, "attack_range": 0}


func _net_harvest_cards() -> Array:
	return [_net_card(16, "小测", "小测", "锦囊"), _net_card(17, "肘", "肘", "基本"),
			_net_card(18, "闪", "闪", "基本"), _net_card(19, "方天画戟", "武器", "装备")]


func _net_state_with_harvest() -> Dictionary:
	var cards := _net_harvest_cards()
	var pa := {"type": "await_harvest", "user": ON, "picker": ON, "queue": [ON],
			"pool": cards.duplicate(true)}
	var me := {"player_id": ON, "name": "联机选牌", "hp": 4, "max_hp": 4,
			"hero": {"name": "周瑜", "hp": 4, "max_hp": 4, "kingdom": "吴", "gender": "男",
					"skills": [{"name": "英姿", "description": "摸牌阶段多摸一张牌。"},
							{"name": "反间", "description": "让一个人猜手里那张牌的花色。"}]},
			"hand_count": 4, "hand_cards": cards.duplicate(true),
			"equipment": {"weapon": null, "armor": null, "horse_plus": null, "horse_minus": null},
			"judge_area": [], "is_alive": true, "is_dying": false, "role": "主公", "team": -1,
			"is_ready": true, "ai_controlled": false}
	## 别人只给张数：服务器不把旁人手牌发出来，桌面靠占位牌补画。
	var other := {"player_id": "bot_1", "name": "机器人1", "hp": 4, "max_hp": 4,
			"hero": {"name": "刘备", "hp": 4, "max_hp": 4, "kingdom": "蜀", "gender": "男",
					"skills": [{"name": "仁德", "description": "把牌交给别人。"}]},
			"hand_count": 4, "equipment": me.duplicate(true).get("equipment"),
			"judge_area": [], "is_alive": true, "is_dying": false, "role": "忠臣", "team": -1,
			"is_ready": true, "ai_controlled": false}
	return {"phase": "playing", "turn_phase": "出牌阶段", "turn_number": 1,
			"current_player_id": ON, "players": [me, other], "deck_count": 40,
			"discard_count": 0, "hand_cards": cards.duplicate(true), "hand_limit": 4,
			"game_log": ["\n=== 第 1 回合 - 联机选牌(周瑜) 的回合 ===",
					"联机选牌 发动【家委会】，亮出 4 张牌"],
			"pending_action": pa, "roles_secret": false, "brawl_mode": false,
			"team_mode": false, "team_open": false, "team_lords": {}, "stats": {},
			"ai_controlled": [], "spectators": 0, "paused": false, "pause_proposer": ""}


## CardView 有 card_id()，按钮和标签没有——无头脚本里不能写类名，只能这样认。
func _row_card_views(table: Control) -> Array:
	## 家委会现在是全屏一格一格摆牌，牌挂在 _harvest_overlay 里；
	## 老的响应条路径留着兜底，哪个在就用哪个。
	var out: Array = []
	var roots: Array = []
	for key in ["_harvest_overlay", "_response_box"]:
		var n = table.get(key)
		if n != null and is_instance_valid(n):
			roots.append(n)
	for root in roots:
		for g in (root as Node).find_children("*", "Control", true, false):
			if g.has_method("card_id"):
				out.append(g)
		if not out.is_empty():
			return out
	return out


## 全屏时右侧日志面板被挤出窗口，起因是中央列的「最小宽度」涨过了视口——
## 谁都不报错，只是那块东西看不见。最容易涨的是响应面板里整排摆开的牌：
## 家委会一次亮 8 张就是 8×78+7×4=652，再叠左栏 300、右栏 280 和两道间隔，
## 主横排最小宽度顶到 1260 以上。这里把最宽的几种问句都摆出来按真实布局量一遍。
func _check_layout_width(table: Control) -> void:
	var area := table.get("_table_area") as Control
	if area == null or area.get_parent() == null or area.get_parent().get_parent() == null:
		_fails.append("找不到桌面区域，量不了布局宽度")
		return
	var main := area.get_parent().get_parent() as Container
	## 基准视口 1280 宽，扣掉外圈 MarginContainer 左右各 10。
	var room := 1260.0
	var eng := _engine(table)

	var cases: Array[Dictionary] = [
		{"type": "await_harvest", "picker": HUMAN, "pool": _dev_cards(table, 8)},
		{"type": "await_pick_card", "player": HUMAN, "mode": "discard",
			"target": "bot_0", "options": _dev_cards(table, 8)},
	]
	for pa: Dictionary in cases:
		eng.pending_action = pa
		table.call("_refresh")
		var need := main.get_combined_minimum_size().x
		if need > room:
			_fails.append("问句 %s 把布局撑到 %.0f，超过视口 %.0f：右侧日志会被挤出窗口" % [
				String(pa.get("type", "")), need, room])
			_dump_min(main, 0)
	eng.pending_action = {}
	table.call("_refresh")


func _dump_min(node: Node, depth: int) -> void:
	if depth > 4:
		return
	var c := node as Control
	if c == null:
		return
	print("  ".repeat(depth), c.name, " min=", c.get_combined_minimum_size())
	for kid in c.get_children():
		_dump_min(kid, depth + 1)


## 直接造几张能渲染的牌（开发工具拆走后不再借桌面自己的建牌函数）。
func _dev_cards(table: Control, n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append({"card_id": 900 + i, "suit": i % 4, "number": i + 1,
				"card_type": 0, "kind": 1, "name": "闪", "attack_range": 0})
	return out


## 提示倒计时：问句挂太久最磨人，到点要替玩家点掉「放弃」。
## 四条规矩都要量到：同一问不许被反复刷新回满、换问才重记时、
## 轮到自己出牌也限时（到点结束回合）、设置成关就彻底没有。
## Settings 用 get_node 摸：--script 自检里静态引用 autoload 会赶在注册之前编译。
func _check_prompt_countdown(table: Control) -> void:
	var cfg := root.get_node("/root/Settings")
	cfg.set("prompt_seconds", 3)
	var eng := _engine(table)
	eng.pending_action = {"type": "await_dodge", "target": HUMAN, "source": "bot_0", "card": {}}
	table.call("_refresh")

	var text := _prompt_label_text(table)
	if text == "":
		_fails.append("await_dodge 没有出现倒计时提示")
		cfg.set("prompt_seconds", 0)
		return
	if not text.contains("自动放弃"):
		_fails.append("倒计时文案不对：%s" % text)
	var secs := float(table.get("_prompt_left"))
	if not is_equal_approx(secs, 3.0):
		_fails.append("倒计时没按设置起表：%f" % secs)

	## 同一问反复刷新（乱点、状态重发）：时间只许往下走。
	table.set("_prompt_left", 1.0)
	table.call("_refresh")
	table.call("_refresh")
	if not is_equal_approx(float(table.get("_prompt_left")), 1.0):
		_fails.append("重复刷新把倒计时刷回了起点，无效操作可以一直拖时间")

	## 日志多一行 = 新的一问，倒计时重来。
	eng.game_log.append("测试用日志一行")
	table.call("_refresh")
	if not is_equal_approx(float(table.get("_prompt_left")), secs):
		_fails.append("换到新的一问却没有重记时：%f" % float(table.get("_prompt_left")))

	## 到点：替玩家放弃，问句跟着消失（下一问的时限另算）。
	table.set("_prompt_left", 0.05)
	table.call("_tick_prompt", 0.1)
	if String(eng.pending_action.get("type", "")) == "await_dodge":
		_fails.append("倒计时到点没有自动放弃响应")
	if _prompt_label_text(table).contains("放弃"):
		_fails.append("放弃之后那条问句的倒计时还挂在面板上：%s" % _prompt_label_text(table))

	## 轮到自己出牌同样限时：整桌都在等这一手，挂机不该白占着桌子。
	## 到点替玩家结束回合，文案要写清是「结束回合」而不是「放弃」，
	## 玩家扫一眼就知道系统接下来会替自己干什么。
	var keep_cur := String(eng.current_player_id)
	var keep_phase = eng.turn_phase
	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	table.call("_refresh")
	var play_text := _prompt_label_text(table)
	if not play_text.contains("结束回合"):
		_fails.append("轮到自己出牌没有显示操作时限：%s" % play_text)
	table.set("_prompt_left", 0.05)
	table.call("_tick_prompt", 0.1)
	## 只看 type 不够：回合交给下一家，挂着的同样是 await_play。
	## 要认的是「这一手还挂在我名下吗」——在，就说明时限没接住。
	if String(eng.pending_action.get("type", "")) == "await_play" \
			and String(eng.pending_action.get("player", "")) == HUMAN:
		_fails.append("出牌时限到点没有替玩家结束回合")
	eng.current_player_id = keep_cur
	eng.turn_phase = keep_phase

	## 设置关掉就一根进度条都不留。
	eng.pending_action = {"type": "await_dodge", "target": HUMAN, "source": "bot_0", "card": {}}
	cfg.set("prompt_seconds", 0)
	table.call("_refresh")
	if _prompt_label_text(table) != "":
		_fails.append("设置成「关」之后仍然显示倒计时")

	eng.pending_action = {}
	table.call("_refresh")
	table.set("_prompt_left", 0.0)
	table.set("_prompt_key", "")
	## 后面的整局自检靠 _process 推进，别再让超时替玩家动手，免得两边抢同一次响应。
	cfg.set("prompt_seconds", 0)


func _prompt_label_text(table: Control) -> String:
	var box: VBoxContainer = table.get("_seat_notes")
	for child in box.get_children():
		if child is Label and str(child.text).contains("秒后"):
			return str(child.text)
	return ""


## 机器人节拍：一个动作一拍、摊在多帧里。
## 从前 _after_action 当场把整个机器人回合打完，玩家看不见「谁出了什么、轮到谁」。
func _check_bot_pacing() -> void:
	var table := _make_table("测试谦", "刘备", 2)
	if table == null:
		return
	var eng := _engine(table)
	var bot := eng.get_player("bot_0")
	## 只塞两件装备：不触发任何响应窗口，也不牵连真人，推进完全确定。
	bot.hand_cards = [_equip_card(930, "青龙偃月刀", CardData.EquipKind.WEAPON, 3),
			_equip_card(931, "八卦阵", CardData.EquipKind.ARMOR, 0)]
	eng.current_player_id = "bot_0"
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": "bot_0"}
	var t0 := eng.turn_number
	var delay := float(root.get_node("/root/Settings").get("bot_step_seconds"))
	var timer := table.get("_bot_timer") as Timer
	timer.stop()
	eng.pending_action = {"type":"await_dodge", "target":"bot_0"}
	table.call("_kick_bots")
	_eq("机器人响应间隔减半", is_equal_approx(timer.wait_time, delay * 0.5), true)
	timer.stop()
	eng.pending_action = {"type":"await_play", "player":"bot_0"}
	table.call("_kick_bots")
	_eq("机器人操作间隔", is_equal_approx(timer.wait_time, delay), true)

	## 踢一脚只排节拍，不该有任何动作在这一帧发生。
	table.call("_kick_bots")
	if eng.turn_number != t0 or bot.hand_cards.size() != 2:
		_fails.append("_kick_bots 当场打完了机器人回合，节拍器没起作用")
		(table.get("_bot_timer") as Timer).stop()
		return
	## 下面用手动拍子量节拍器，真计时器先停住——不然机器忙的时候它会抢在测试前面走一步。
	(table.get("_bot_timer") as Timer).stop()

	table.call("_on_bot_step")
	if bot.hand_cards.size() != 1 or eng.turn_number != t0:
		_fails.append("第一拍不只装一件装备（剩 %d 张手牌，回合 %d）" % [
				bot.hand_cards.size(), eng.turn_number])
	table.call("_on_bot_step")
	if bot.hand_cards.size() != 0 or eng.turn_number != t0:
		_fails.append("第二拍没装上第二件装备（剩 %d 张手牌）" % bot.hand_cards.size())
	table.call("_on_bot_step")
	if eng.turn_number == t0:
		_fails.append("手牌打空后第三拍仍未结束机器人回合")
	(table.get("_bot_timer") as Timer).stop()


func _equip_card(cid: int, cname: String, kind: int, ar: int) -> Dictionary:
	return {"card_id": cid, "suit": 0, "number": 5, "card_type": CardData.CardType.EQUIPMENT,
			"kind": kind, "name": cname, "attack_range": ar}


## 暂停：单机一按就真停住——机器人、倒计时一起冻住，点继续又能接着跑；
## 联机的暂停不是自己说了算，得全房在线玩家点头，没点头时桌面只摆出同意/不同意。
func _check_pause() -> void:
	var table := _make_table("测试谦", "刘备", 2)
	if table == null:
		return
	var cfg := root.get_node("/root/Settings")
	var eng := _engine(table)
	var bot := eng.get_player("bot_0")
	bot.hand_cards = [_equip_card(940, "青龙偃月刀", CardData.EquipKind.WEAPON, 3),
			_equip_card(941, "八卦阵", CardData.EquipKind.ARMOR, 0)]
	eng.current_player_id = "bot_0"
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": "bot_0"}
	var t0 := eng.turn_number

	var btn: Button = table.get("_pause_btn")
	if btn == null:
		_fails.append("桌面上没有暂停按钮")
		(table.get("_bot_timer") as Timer).stop()
		return
	if btn.text != "暂停":
		_fails.append("开局按钮写着「%s」" % btn.text)

	table.call("_on_pause_pressed")
	if not bool(table.call("_is_paused")):
		_fails.append("按下暂停却没有进入暂停")
	if btn.text != "继续":
		_fails.append("暂停后按钮没变成「继续」，还是「%s」" % btn.text)
	if not is_instance_valid(table.get("_pause_overlay")):
		_fails.append("暂停后没有遮罩，手一快还能照着牌打出去")
	if not (table.get("_bot_timer") as Timer).is_stopped():
		_fails.append("暂停后机器人节拍器还在跑")

	## 停住期间机器人一步都不许走。
	table.call("_kick_bots")
	table.call("_on_bot_step")
	if eng.turn_number != t0 or bot.hand_cards.size() != 2:
		_fails.append("暂停期间机器人照样动了（剩 %d 张，回合 %d）" % [
				bot.hand_cards.size(), eng.turn_number])

	## 倒计时一起冻住：暂停时不该催玩家，也不该到点替他放弃。
	cfg.set("prompt_seconds", 3)
	eng.pending_action = {"type": "await_dodge", "target": HUMAN, "source": "bot_0", "card": {}}
	table.call("_refresh")
	table.call("_tick_prompt", 1.0)
	if float(table.get("_prompt_left")) > 0.0:
		_fails.append("暂停中倒计时还在往下走")
	table.call("_refresh")
	if _prompt_label_text(table) != "":
		_fails.append("暂停中仍然显示响应倒计时")
	eng.pending_action = {}
	cfg.set("prompt_seconds", 0)

	## 点继续：遮罩收掉、机器人重新排表。
	table.call("_on_pause_pressed")
	if bool(table.call("_is_paused")):
		_fails.append("点继续却没恢复")
	if is_instance_valid(table.get("_pause_overlay")):
		_fails.append("恢复后遮罩还盖着桌子")
	if (table.get("_bot_timer") as Timer).is_stopped():
		_fails.append("恢复后没把机器人节拍器重新踹起来，桌子会永远停住")
	table.call("_on_bot_step")
	if bot.hand_cards.size() != 1:
		_fails.append("恢复后机器人依然不动（剩 %d 张）" % bot.hand_cards.size())
	(table.get("_bot_timer") as Timer).stop()

	## 联机：别人发起的暂停，我手里只是一票。
	## player_id 不换：座位行是按它登记的，换了会让旧行拿到错类型的节点。
	table.set("online_mode", true)
	table.set("_pause_state", {"paused": false, "proposer": "buddy", "proposer_name": "阿谦",
			"waiting": [HUMAN], "voted": 1, "total": 2})
	table.call("_refresh")
	if not bool(table.call("_pause_vote_pending")):
		_fails.append("联机有人发起暂停却没算出「欠我一票」")
	var yes := table.get("_pause_yes_btn") as Button
	var nope := table.get("_pause_no_btn") as Button
	var main := table.get("_pause_main_btn") as Button
	if yes == null or not yes.visible:
		_fails.append("待投票时没有「同意暂停」按钮")
	if nope == null or not nope.visible:
		_fails.append("待投票时没有「不同意」按钮")
	if main != null and main.visible:
		_fails.append("还没暂停就摆出了「继续牌局」")
	var detail := String(table.get("_pause_detail").text)
	if not detail.contains("1/2"):
		_fails.append("投票面板没写清楚要几个人点头：%s" % detail)

	table.set("_pause_state", {"paused": true, "proposer": "buddy", "proposer_name": "阿谦",
			"waiting": [], "voted": 2, "total": 2})
	table.call("_refresh")
	if bool(table.call("_pause_vote_pending")):
		_fails.append("已经暂停了还算着欠我一票")
	if not (table.get("_pause_main_btn") as Button).visible:
		_fails.append("暂停后没有「继续牌局」按钮")
	elif (table.get("_pause_yes_btn") as Button).visible:
		_fails.append("暂停后还摆着同意/不同意")

	table.set("_pause_state", {})
	table.call("_refresh")
	if is_instance_valid(table.get("_pause_overlay")):
		_fails.append("没人发起暂停时遮罩还挂着")

	## 断线重连只补得到 your_state：欠的那一票必须跟着状态包回来，
	## 不然这个人永远看不见按钮，这轮暂停也就永远差他一票。
	table.call("_merge_pause_state", {"paused": false, "pause_proposer": "buddy",
			"pause_vote": {"paused": false, "proposer": "buddy", "proposer_name": "阿谦",
					"waiting": [HUMAN], "voted": 1, "total": 2}})
	if not bool(table.call("_pause_vote_pending")):
		_fails.append("重连时状态包带的欠票没并进来，按钮不会再出现")
	## 这一轮投票已经撤了：状态包不再带 pause_vote，本地残留得自己抹掉。
	table.call("_merge_pause_state", {"paused": false, "pause_proposer": ""})
	if bool(table.call("_pause_vote_pending")):
		_fails.append("发起人都没了，同意/不同意还挂在桌上")
	table.set("online_mode", false)


## 观战席：只读渲染 + 托管标识 + 接管入口。
## --script 环境里没有 Net autoload，所以这里挂的是单机桌面、手动切观战态，
## 量的是「界面跟着身份怎么变」；联机那侧的状态还原（观战席没有手牌、
## 托管名单怎么进快照）由 tests/test_net_spectate.gd 负责。
func _check_spectate() -> void:
	var table := _make_table("观战测试", "刘备", 4)
	if table == null:
		return
	var eng := _engine(table)
	var seat := ""
	for pid in eng.seat_order:
		if String(pid) != HUMAN:
			seat = String(pid)
			break

	table.set("spectating", true)
	table.call("_apply_mode_ui")
	table.call("_refresh")

	if (table.get("_end_turn_btn") as Button).visible:
		_fails.append("观战还摆着「结束回合」")
	if (table.get("_pause_btn") as Button).visible:
		_fails.append("观战还能发起暂停")
	for s in (table.get("_skill_buttons") as Dictionary):
		if (table.get("_skill_buttons")[s] as Button).visible:
			_fails.append("观战还能用技能：%s" % String(s))
	if (table.get("_own_panel") as Control).visible:
		_fails.append("观战席不落座位，不该有自己的牌位")
	if not (table.get("_spectate_bar") as Control).visible:
		_fails.append("观战时没有那条观战条")
	if String(table.get("_back_btn").text) != "退出观战":
		_fails.append("观战时返回键写着：%s" % String(table.get("_back_btn").text))
	if String(table.call("_hand_area_info").text) != "观战席 · 只看不出牌":
		_fails.append("观战时手牌那行没说明是看台：%s" % String(table.call("_hand_area_info").text))

	## 点座位只是看：不许替人出牌。
	var hand_before := eng.get_player(HUMAN).hand_cards.size()
	var log_before := (eng.game_log as Array).size()
	table.set("selected_card_id", _first_card_id(table))
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	table.call("_on_player_row_clicked", click, seat)
	if eng.get_player(HUMAN).hand_cards.size() != hand_before \
			or (eng.game_log as Array).size() != log_before:
		_fails.append("观战席点座位真的打出了一张牌")
	table.set("selected_card_id", -1)

	## 接管入口跟着托管名单走：两个活着的位子两颗按钮，阵亡的那个不算。
	var box := table.get("_takeover_box") as Control
	table.call("_refresh_takeover", {
		"players": [
			{"player_id": "b2", "name": "乙", "ai_controlled": true, "is_alive": true},
			{"player_id": "b1", "name": "甲", "ai_controlled": true, "is_alive": true},
			{"player_id": "b3", "name": "丙", "ai_controlled": false, "is_alive": true},
			{"player_id": "b4", "name": "丁", "ai_controlled": true, "is_alive": false},
		],
		"spectators": 3,
	})
	if box.get_child_count() != 2:
		_fails.append("接管按钮应有两颗，实际 %d 颗" % box.get_child_count())
	var texts := ""
	for c in box.get_children():
		texts += "%s|" % String((c as Button).text)
	if texts != "接管 · 甲|接管 · 乙|":
		_fails.append("接管按钮按座位号排好序、带着位子名：%s" % texts)
	if String(table.get("_spectate_label").text) != "观战中 · 3 人观看":
		_fails.append("观战条没报观看人数：%s" % String(table.get("_spectate_label").text))
	## 名单没变就不该重建按钮：桌面每动一下都会刷到这里。
	var first_btn = box.get_child(0)
	table.call("_refresh_takeover", {
		"players": [
			{"player_id": "b1", "name": "甲", "ai_controlled": true, "is_alive": true},
			{"player_id": "b2", "name": "乙", "ai_controlled": true, "is_alive": true},
		],
		"spectators": 3,
	})
	if box.get_child_count() != 2 or box.get_child(0) != first_btn:
		_fails.append("名单没变却把接管按钮重建了一遍")

	## 座位牌上的「托」字：谁正由 AI 代打，抬头就得看得见。
	var badges: Dictionary = table.get("_player_rows")
	if badges.is_empty():
		_fails.append("桌上没有座位牌，验不了托管标识")
	else:
		var badge = badges.values()[0]
		var info := {"player_id":"b1", "name":"甲", "hp":3, "max_hp":4, "ai_controlled":true}
		table.call("_fill_plaque", badge.content, "刘备", info, {}, false, "")
		if not _has_chip(badge, "托"):
			_fails.append("AI 代打的座位上少了那个「托」字")
		info.ai_controlled = false
		table.call("_fill_plaque", badge.content, "刘备", info, {}, false, "")
		if _has_chip(badge, "托"):
			_fails.append("没人托管的座位也画了「托」")

	## 接管成功那一刻：桌面从看台切回座位，按钮收掉、操作按钮回来。
	table.call("_on_net_message", {"type": "took_over", "player_id": seat})
	if bool(table.get("spectating")):
		_fails.append("接管后还标着观战")
	if String(table.get("player_id")) != seat:
		_fails.append("接管后本人座位没换成：%s" % String(table.get("player_id")))
	if (table.get("_spectate_bar") as Control).visible:
		_fails.append("接管后观战条还挂在桌上")
	if not (table.get("_end_turn_btn") as Button).visible:
		_fails.append("接管后「结束回合」没收回来")
	if not (table.get("_own_panel") as Control).visible:
		_fails.append("接管后没有自己的牌位")
	## 顶栏放不下「返回主菜单」六个字：按钮写「退出」，全称进 tooltip。
	if String(table.get("_back_btn").text) != "退出":
		_fails.append("接管后返回键还写着：%s" % String(table.get("_back_btn").text))

	table.free()
	## 这张桌子是额外挂上去的：不收干净就会跟着后面的检查一路跑下去，
	## 两台桌子的定时器和界面全搅在一起。
	if is_instance_valid(table):
		_fails.append("观战那张桌子没收干净")


func _first_card_id(table: Control) -> int:
	var cards: Array = _engine(table).get_player(HUMAN).hand_cards
	return int(cards[0].get("card_id")) if not cards.is_empty() else -1


## 座位牌第一行是「字钉 + 名字」：往里翻两层找那颗字钉。
func _has_chip(node: Node, text: String) -> bool:
	if node is Label and String((node as Label).text) == text:
		return true
	for c in node.get_children():
		if _has_chip(c, text):
			return true
	return false


## 公屏：牌桌上要能说话，也要看得见大厅里说过的话；
## 单机没有服务器，那块输入框干脆收掉，免得对着机器人自言自语。
## 读文本一律用 get_parsed_text()：add_text 走的是流式接口，get_text() 量不到。
func _check_chat() -> void:
	var solo := _make_table("测试谦", "刘备", 2)
	if solo == null:
		return
	var solo_box: Control = solo.get("_chat_box")
	if solo_box == null:
		_fails.append("牌桌没建聊天块")
	elif solo_box.visible:
		_fails.append("单机也摆出了聊天输入框")
	solo.queue_free()

	var table := _make_online_table()
	if table == null:
		return
	var box: Control = table.get("_chat_box")
	if box == null or not box.visible:
		_fails.append("联机桌面没显示聊天栏")
		table.queue_free()
		return

	table.call("_on_net_message", {"type": "chat", "name": "阿谦", "text": "稳住，我能赢"})
	await process_frame
	var view: RichTextLabel = table.get("_chat_view")
	var text := view.get_parsed_text()
	if not text.contains("阿谦：稳住，我能赢"):
		_fails.append("公屏没写上新消息：%s" % text)

	## 服务器换房/重连会整包发记录，桌面要整块重画而不是叠上去。
	table.call("_on_net_message", {"type": "chat_log", "data": [
			{"name": "小刘", "text": "开一把"},
			{"name": "阿谦", "text": "来"},
	]})
	await process_frame
	text = view.get_parsed_text()
	if not text.contains("小刘：开一把") or not text.contains("阿谦：来"):
		_fails.append("历史记录没补全：%s" % text)
	if text.contains("稳住，我能赢"):
		_fails.append("补历史时把旧内容叠上了：%s" % text)

	## 空消息不发；没连上服务器时也不能把输入框里的字留下。
	table.call("_on_chat_submitted", "   ")
	if String(table.get("_chat_edit").text) != "":
		_fails.append("空消息没清掉输入框")
	table.call("_on_chat_submitted", " heads up ")
	if String(table.get("_chat_edit").text) != "":
		_fails.append("发送后没清输入框")
	table.queue_free()


## 联机身份局的保密牌：服务器把别人的身份发成 "??"，桌面得摆个灰问号，
## 不能和「这一局压根没身份」画成同一个样子；自己的那份和阵亡的那位照旧明牌。
func _check_roles_secret() -> void:
	var table := _make_online_table()
	if table == null:
		return
	table.call("_on_net_message", {"type": "your_state", "data": _secret_state()})
	for _i in 3:
		await process_frame

	var rows: Dictionary = table.get("_player_rows")
	var other := rows.get("b1") as Control
	if other == null:
		_fails.append("保密局里没有 b1 的座位行")
	else:
		var chip := other.find_child("RoleChip", true, false)
		if chip == null:
			_fails.append("别人的身份被藏起来时没摆灰问号，看着像这一局没有身份")
		else:
			if _chip_text(chip) != "?":
				_fails.append("灰问号没写成 ?：%s" % _chip_text(chip))
			if not String(chip.tooltip_text).contains("未公开"):
				_fails.append("灰问号没说明白：%s" % chip.tooltip_text)

	var mine := rows.get(HUMAN) as Control
	if mine == null:
		_fails.append("保密局里没有自己的座位行")
	else:
		var my_chip := mine.find_child("RoleChip", true, false)
		if my_chip == null or _chip_text(my_chip) != "凤凰":
			_fails.append("自己的身份被一起藏了：%s" % _chip_text(my_chip))

	## 阵亡本来就要翻面公示，服务器发的真身份不能被保密逻辑抹掉。
	var dead := rows.get("b2") as Control
	if dead != null:
		var dead_chip := dead.find_child("RoleChip", true, false)
		if dead_chip == null or _chip_text(dead_chip) != "黑子":
			_fails.append("阵亡玩家的身份没翻开：%s" % _chip_text(dead_chip))

	var st: Dictionary = _engine(table).get_game_state(HUMAN)
	var infos := {}
	for info in (st.get("players") as Array):
		infos[String((info as Dictionary).get("player_id", ""))] = info
	var tip := String(table.call("_seat_tooltip", infos.get("b1", {}), st))
	if not tip.contains("身份未公开"):
		_fails.append("座位悬停没说明身份未公开：%s" % tip)

	var hidden := {"player_id":"b1", "team":0, "ai_controlled":true, "role":"内奸"}
	table.call("_fill_plaque", other.content, "刘备", hidden, {"team_mode":true}, false, "")
	if not _has_chip(other, "卷王") or not _has_chip(other, "托") or not other.find_child("TeamChip", true, false):
		_fails.append("队伍、身份和托管标记应保留")
	hidden.role = ""
	table.call("_fill_plaque", other.content, "刘备", hidden, {}, false, "")
	if other.find_child("RoleChip", true, false) != null:
		_fails.append("大乱斗无身份不显示身份框")
	table.queue_free()


## 服务器发来的保密状态：只有自己的身份是真的，别人一律 "??", 阵亡的那个已翻开。
func _secret_state() -> Dictionary:
	var seats: Array = []
	seats.append(_secret_seat(HUMAN, "测试谦", "刘备", 4, 4, "主公", true))
	seats.append(_secret_seat("b1", "小明", "关羽", 4, 4, "??", true))
	seats.append(_secret_seat("b2", "小红", "张飞", 0, 4, "反贼", false))
	return {
		"phase": "playing", "turn_phase": "出牌阶段", "turn_number": 2,
		"current_player_id": "b1", "players": seats,
		"deck_count": 40, "discard_count": 3,
		"game_log": ["=== 游戏开始！身份局 共 3 名玩家 ===",
				"身份牌只对自己可见：别人的身份要等他阵亡才会翻开"],
		"brawl_mode": false, "team_mode": false, "roles_secret": true,
		"pending_action": {}, "stats": {},
	}


func _secret_seat(pid: String, pname: String, hero: String, hp: int,
		max_hp: int, role: String, alive: bool) -> Dictionary:
	return {
		"player_id": pid, "name": pname, "hp": hp, "max_hp": max_hp,
		"hero": {"name": hero, "hp": max_hp, "max_hp": max_hp,
				"kingdom": "蜀", "skills": [], "gender": "男"},
		"hand_count": 1 if alive else 0,
		"equipment": {"weapon": null, "armor": null,
				"horse_plus": null, "horse_minus": null},
		"judge_area": [], "hand_cards": [],
		"is_alive": alive, "is_dying": false, "role": role,
	}


## 色块是 PanelContainer 套 Label，测试只关心那个字。
func _chip_text(chip: Node) -> String:
	if chip == null:
		return "<无>"
	for child in (chip as Node).get_children():
		if child is Label:
			return String((child as Label).text)
	return "<无标签>"


func _make_online_table() -> Control:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		_fails.append("无法加载 %s（联机桌面）" % TABLE_SCENE)
		return null
	var eng := NetEngine.new()
	eng.setup(func(_data: Dictionary) -> void: pass, HUMAN)
	var node := packed.instantiate()
	node.call("setup_online", eng, HUMAN, "测试谦")
	root.add_child(node)
	return node


## 真人只点“结束回合/弃牌”，其余交给机器人，一路打到终局。
func _check_full_game(table: Control) -> void:
	var eng := _engine(table)
	var guard := 0
	while eng.phase == GameEngine.GamePhase.PLAYING and guard < 6000:
		guard += 1
		if eng.is_judging():
			# 全局加速测试也走正式的判定结束路径。
			eng.advance_judge(GameEngine.JUDGE_TOTAL_SEC)
			continue
		var pending := eng._blocking_pending() and _waits_for_human(table, eng)
		if pending:
			_auto_answer(table, eng)
		elif eng.current_player_id == HUMAN and not eng._blocking_pending():
			match eng.turn_phase:
				GameEngine.TurnPhase.PLAY:
					table.call("_on_end_turn")
				GameEngine.TurnPhase.DISCARD:
					var my := eng.get_player(HUMAN)
					if my.hand_cards.size() > my.hand_limit():
						var cid := int(my.hand_cards[my.hand_limit()].get("card_id", -1))
						eng.discard_to_limit(HUMAN, [cid])
		else:
			var bots = table.get("bots")
			if bots == null:
				break
			bots.call("settle")
		if guard % 50 == 0:
			await process_frame

	if eng.phase != GameEngine.GamePhase.FINISHED:
		_fails.append("全量对局未在步数上限内结束（guard=%d cur=%s pending=%s）" % [
				guard, eng.current_player_id, str(eng.pending_action.get("type", ""))])
		return

	for _i in 3:
		await process_frame
	var panel := table.get("_victory_panel") as Control
	if panel == null:
		_fails.append("终局后没有生成结算面板")
		return
	## 结算要落在整扇窗口正中：浮层挂在桌面上（不是中间那一列里），
	## 外层 Control 铺满整窗，底下是压暗的 ColorRect，里面再用 CenterContainer 居中。
	var veil := table.get("_victory_veil") as Control
	if veil == null:
		_fails.append("结算面板背后没有那层居中遮罩")
		return
	var dialogs := table.get("_dialogs") as Control
	if veil.get_parent() != dialogs or dialogs.get_parent() != table or not dialogs.get_global_rect().is_equal_approx(table.get_global_rect()):
		_fails.append("结算遮罩应位于覆盖整张桌面的弹窗层")
	if dialogs.z_index <= table.get("_fx").z_index + 2 or table.get("_menu_overlay").get_parent() != dialogs:
		_fails.append("菜单、结算等弹窗应位于飞牌和手牌悬停动画上方")
	var dim := veil.get_node_or_null("VictoryDim") as ColorRect
	if dim == null:
		_fails.append("结算遮罩下没有 VictoryDim 底幕")
	else:
		if dim.get_global_rect().size.x < veil.size.x - 2.0:
			_fails.append("底幕没铺满窗口：遮罩 %.0f 宽，底幕 %.0f 宽"
					% [veil.size.x, dim.get_global_rect().size.x])
		if dim.color.a < 0.2:
			_fails.append("底幕几乎透明，桌面按钮看起来还能点")
	var center := veil.get_node_or_null("VictoryCenter") as CenterContainer
	if center == null:
		_fails.append("结算面板外没有 CenterContainer 居中层，靠算坐标会随窗口跑偏")
	var trect := Rect2(table.global_position, table.size)
	var vrect := veil.get_global_rect()
	if trect.size.x > 1.0 and absf(vrect.size.x - trect.size.x) > 2.0:
		_fails.append("遮罩没铺满整扇窗口：桌布 %.0f 宽，遮罩 %.0f 宽"
				% [trect.size.x, vrect.size.x])
	var off := vrect.get_center() - trect.get_center()
	if absf(off.x) > 2.0 or absf(off.y) > 2.0:
		_fails.append("遮罩中心偏出窗口中心 %.1f,%.1f" % [off.x, off.y])
	var poff := panel.get_global_rect().get_center() - vrect.get_center()
	if absf(poff.x) > 2.0 or absf(poff.y) > 2.0:
		_fails.append("结算框没在遮罩正中，偏了 %.1f,%.1f" % [poff.x, poff.y])
	if not bool(panel.visible):
		_fails.append("结算框被藏起来了")


## 该 pending 是否正等真人处理（用 UI 自己的判定，避免逻辑重复）。
func _waits_for_human(table: Control, _eng: GameEngine) -> bool:
	return bool(table.call("_pending_waits_for_me", _eng.pending_action))


## 代为点击最保守的响应（放弃/不出），让对局能继续推进。
func _auto_answer(table: Control, eng: GameEngine) -> void:
	var pa: Dictionary = eng.pending_action
	match str(pa.get("type", "")):
		"await_dodge":
			eng.respond_dodge(HUMAN, -1)
		"await_duel":
			eng.respond_duel(HUMAN, -1)
		"await_aoe":
			eng.respond_aoe(HUMAN, -1)
		"await_nullify":
			eng.respond_nullify(HUMAN, false, -1)
		"await_peach":
			eng.respond_peach(HUMAN, false, -1)
		"await_borrow_sword":
			eng.respond_borrow_sword(HUMAN, -1)
		"await_pick_card":
			eng.respond_pick_card(HUMAN, -1)
		"await_axe_discard":
			## 【贯石斧】那两张由引擎按默认顺序弃：托管也是这条路。
			eng.respond_axe_discard(HUMAN, [])
		_:
			eng.pending_action = {}
	table.call("_refresh")


## 递归收一遍子树里的 Control：find_children("*") 在无头模式下数不出东西，
## 只能自己走。
func _collect_controls(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is Control:
			out.append(c as Control)
		_collect_controls(c, out)


func _response_text(table: Control) -> String:
	var out := ""
	var controls: Array = []
	_collect_controls(table.get("_response_box") as Node, controls)
	for c in controls:
		if c is Label:
			out += String((c as Label).text) + " "
		elif c is Button:
			out += String((c as Button).text) + " "
	return out


## 手里没有【烦死了】时别把问句摆上桌。
## 询问链是开链那一刻排的队，中途牌被顺走、或本地手牌镜像与服务器差一拍，
## 就会问到一个交不出牌的人——那条「不出」除了让整桌干等，什么也不改变。
func _check_nullify_auto_skip(table: Control) -> void:
	var eng := _engine(table)
	var me: GameEngine.PlayerState = eng.get_player(HUMAN)
	me.hand_cards.clear()
	eng.pending_action = {"type": "await_nullify", "user": "bot_0",
			"trick_name": "音游", "effective": true, "card": {},
			"ask_queue": [HUMAN, "bot_1"]}
	table.call("_refresh")
	if _response_text(table).contains("烦死了"):
		_fails.append("手里一张无懈都没有，却还是摆出了【烦死了】问句")
	var queue: Array = (eng.pending_action as Dictionary).get("ask_queue", [])
	if queue.is_empty() or String(queue[0]) != "bot_1":
		_fails.append("没替玩家跳过这一问，队首还是 %s" % str(queue))
	## 状态包回来之前面板会被反复重建：每次重建都发一遍「不出」，
	## 联机就是往服务器塞一串重复操作，队列会被吃空。
	table.call("_refresh")
	table.call("_refresh")
	queue = (eng.pending_action as Dictionary).get("ask_queue", [])
	if queue.size() != 1 or String(queue[0]) != "bot_1":
		_fails.append("重复刷新把跳过发了好几轮，队首现在是 %s" % str(queue))

	## 手里真有一张时才问，而且要把「出【烦死了】」点亮摆出来。
	eng.pending_action = {"type": "await_nullify", "user": "bot_0",
			"trick_name": "音游", "effective": true, "card": {},
			"ask_queue": [HUMAN]}
	me.hand_cards.append({"card_id": 971, "suit": 1, "number": 8, "name": "烦死了",
			"card_type": CardData.CardType.STRATAGEM,
			"kind": CardData.StratagemKind.NULLIFICATION})
	table.call("_refresh")
	if not _response_text(table).contains("烦死了"):
		_fails.append("手里有【烦死了】却没有被问")
	if String((eng.pending_action as Dictionary).get("type", "")) != "await_nullify":
		_fails.append("手里有牌时也被自动跳过了")
	me.hand_cards.clear()
	eng.pending_action = {}
	table.call("_refresh")
