extends Control
class_name RoguelikePlay

## 山鸡往事·残卷：肉鸽塔防雏形界面（单路，可扩展多路）。
## 左侧战场，右侧面板；逻辑在 scripts/roguelike/roguelike_sim.gd。

const D := preload("res://scripts/roguelike/roguelike_data.gd")
const S := preload("res://scripts/roguelike/roguelike_sim.gd")

const SIDE_W := 286.0
const TOP_H := 34.0
const BOARD_BG := Color(0.035, 0.060, 0.090, 0.88)
const LANE_BG := Color(0.075, 0.125, 0.165, 0.95)
const LANE_LINE := Color(0.94, 0.78, 0.30, 0.30)
const SLOT_BG := Color(0.05, 0.09, 0.13, 0.9)
const SLOT_EDGE := Color(0.62, 0.74, 0.84, 0.45)
const GOLD := Color("#f0c040")
const TEXT := Color("#e9eef5")
const DIM := Color("#8a99a9")

var sim: RefCounted = S.new()
var _font: Font
var _piece_mode := ""
var _hover_slot := -1
var _floaters: Array = []
var _flashes: Array = []
var _last_state := ""
var _last_wave := -1
var _last_class := ""
var _class_overlay: Control
var _reward_overlay: Control
var _result_overlay: Control
var _side_title: Label
var _btn_soldier: Button
var _btn_horse: Button
var _btn_restart: Button
var _piece_group: ButtonGroup
var _reward_list: HBoxContainer
var _reward_title: Label
var _result_title: Label
var _result_info: Label
var _result_again: Button
var _result_switch: Button
var _class_buttons: Array = []
var _board_scale := 1.0
var _board_origin := Vector2.ZERO
var _board_rect := Rect2()


func _ready() -> void:
	_font = GameTheme.ui_font()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)
	_build_controls()
	_layout_controls()
	_show_class_overlay(true)
	queue_redraw()


func _build_controls() -> void:
	# 右侧面板顶部按钮。
	_side_title = GameTheme.label("山鸡往事 · 残卷", 17, GOLD)
	_side_title.position = Vector2(0, 0)
	add_child(_side_title)

	_piece_group = ButtonGroup.new()
	_piece_group.allow_unpress = true
	_btn_soldier = GameTheme.make_button("小兵棋子", Color("#4a3a6c"), 14, 10)
	_btn_soldier.toggle_mode = true
	_btn_soldier.button_group = _piece_group
	_btn_soldier.name = "PieceSoldier"
	_btn_soldier.toggled.connect(func(on: bool): _on_piece_toggled("soldier", on))
	add_child(_btn_soldier)

	_btn_horse = GameTheme.make_button("马棋子", Color("#2f5a6b"), 14, 10)
	_btn_horse.toggle_mode = true
	_btn_horse.button_group = _piece_group
	_btn_horse.name = "PieceHorse"
	_btn_horse.toggled.connect(func(on: bool): _on_piece_toggled("horse", on))
	add_child(_btn_horse)

	_btn_restart = GameTheme.make_button("重开", Color("#4a3a4f"), 13, 12)
	_btn_restart.name = "RestartRun"
	_btn_restart.pressed.connect(_on_restart_pressed)
	add_child(_btn_restart)

	# 选英雄浮层。
	_class_overlay = Control.new()
	_class_overlay.name = "ClassOverlay"
	_class_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_class_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var class_dim := ColorRect.new()
	class_dim.color = Color(0.012, 0.022, 0.036, 0.78)
	class_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_class_overlay.add_child(class_dim)
	var class_center := CenterContainer.new()
	class_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_class_overlay.add_child(class_center)
	var class_panel := GameTheme.make_panel(Color(0.045, 0.080, 0.115, 0.97), 8)
	class_panel.add_theme_constant_override("margin_left", 26)
	class_panel.add_theme_constant_override("margin_right", 26)
	class_panel.add_theme_constant_override("margin_top", 20)
	class_panel.add_theme_constant_override("margin_bottom", 20)
	class_center.add_child(class_panel)
	var class_col := VBoxContainer.new()
	class_col.add_theme_constant_override("separation", 10)
	class_panel.add_child(class_col)
	var class_title := GameTheme.label("选一个几何英雄，进入残卷", 26, Color("#f2f5f9"))
	class_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	class_col.add_child(class_title)
	var class_sub := GameTheme.label("肉鸽塔防雏形 · 自动攻击与技能 · 清波选装备 · 路旁可放棋子", 13, DIM)
	class_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	class_col.add_child(class_sub)
	var class_row := HBoxContainer.new()
	class_row.add_theme_constant_override("separation", 12)
	class_col.add_child(class_row)
	for i in D.CLASSES.size():
		var cls: Dictionary = D.CLASSES[i]
		var color := Color(String(cls.get("color", "e07b2f")))
		var btn := GameTheme.make_button(
				"%s\n生命 %d · 攻击 %d\n攻速 %.2f 秒 · 射程 %d\n技能：%s（%d 秒）" % [
					String(cls.get("name", "")), int(cls.get("hp", 0)), int(cls.get("atk", 0)),
					float(cls.get("atk_interval", 1.0)), int(cls.get("attack_range", 100)),
					String(cls.get("skill_name", "")), int(cls.get("skill_cd", 5))],
				Color(color.r * 0.35, color.g * 0.35, color.b * 0.35, 1.0), 14, 14)
		btn.custom_minimum_size = Vector2(196, 152)
		btn.tooltip_text = "%s\n%s\n技能：%s" % [String(cls.get("desc", "")),
			String(cls.get("desc", "")), String(cls.get("skill_desc", ""))]
		btn.name = "ClassCard_" + String(cls.get("id", ""))
		btn.pressed.connect(_on_class_pressed.bind(i))
		class_row.add_child(btn)
		_class_buttons.append(btn)
	class_col.add_child(GameTheme.label("棋子：小兵 = 范围内英雄增伤；马 = 范围内英雄技能冷却更快。每清一波 +1 枚棋子。",
			12, DIM))
	add_child(_class_overlay)

	# 三选一装备浮层。
	_reward_overlay = Control.new()
	_reward_overlay.name = "RewardOverlay"
	_reward_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reward_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var reward_dim := ColorRect.new()
	reward_dim.color = Color(0.012, 0.022, 0.036, 0.80)
	reward_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reward_overlay.add_child(reward_dim)
	var reward_center := CenterContainer.new()
	reward_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reward_overlay.add_child(reward_center)
	var reward_panel := GameTheme.make_panel(Color(0.045, 0.080, 0.115, 0.97), 8)
	reward_panel.custom_minimum_size = Vector2(880, 0)
	reward_panel.add_theme_constant_override("margin_left", 22)
	reward_panel.add_theme_constant_override("margin_right", 22)
	reward_panel.add_theme_constant_override("margin_top", 18)
	reward_panel.add_theme_constant_override("margin_bottom", 18)
	reward_center.add_child(reward_panel)
	var reward_col := VBoxContainer.new()
	reward_col.add_theme_constant_override("separation", 12)
	reward_panel.add_child(reward_col)
	_reward_title = GameTheme.label("清空一波！选一件装备", 24, GOLD)
	_reward_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reward_col.add_child(_reward_title)
	_reward_list = HBoxContainer.new()
	_reward_list.add_theme_constant_override("separation", 14)
	_reward_list.alignment = BoxContainer.ALIGNMENT_CENTER
	reward_col.add_child(_reward_list)
	reward_col.add_child(GameTheme.label("装备三槽：武器 / 防具 / 饰品，新装备会替换同槽旧装备。", 12, DIM))
	add_child(_reward_overlay)
	_reward_overlay.visible = false

	# 结算浮层。
	_result_overlay = Control.new()
	_result_overlay.name = "ResultOverlay"
	_result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var result_dim := ColorRect.new()
	result_dim.color = Color(0.012, 0.022, 0.036, 0.82)
	result_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.add_child(result_dim)
	var result_center := CenterContainer.new()
	result_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.add_child(result_center)
	var result_panel := GameTheme.make_panel(Color(0.045, 0.080, 0.115, 0.97), 8)
	result_panel.add_theme_constant_override("margin_left", 34)
	result_panel.add_theme_constant_override("margin_right", 34)
	result_panel.add_theme_constant_override("margin_top", 22)
	result_panel.add_theme_constant_override("margin_bottom", 22)
	result_center.add_child(result_panel)
	var result_col := VBoxContainer.new()
	result_col.add_theme_constant_override("separation", 14)
	result_panel.add_child(result_col)
	_result_title = GameTheme.label("", 30, GOLD)
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_col.add_child(_result_title)
	_result_info = GameTheme.label("", 15, TEXT)
	_result_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_col.add_child(_result_info)
	var result_row := HBoxContainer.new()
	result_row.alignment = BoxContainer.ALIGNMENT_CENTER
	result_row.add_theme_constant_override("separation", 14)
	result_col.add_child(result_row)
	_result_again = GameTheme.make_button("再来一局", Color("#3d5a80"), 16, 22)
	_result_again.pressed.connect(_on_result_again)
	result_row.add_child(_result_again)
	_result_switch = GameTheme.make_button("换英雄", Color("#4a3a6c"), 16, 22)
	_result_switch.pressed.connect(_on_result_switch)
	result_row.add_child(_result_switch)
	add_child(_result_overlay)
	_result_overlay.visible = false


func _layout_controls() -> void:
	if _class_overlay != null:
		_class_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	if _reward_overlay != null:
		_reward_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	if _result_overlay != null:
		_result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sx := size.x - SIDE_W
	_side_title.position = Vector2(sx + 8, 10)
	var bw := 106.0
	_btn_soldier.position = Vector2(sx + 8, 44)
	_btn_soldier.size = Vector2(bw, 38)
	_btn_horse.position = Vector2(sx + 8 + bw + 6, 44)
	_btn_horse.size = Vector2(bw, 38)
	_btn_restart.position = Vector2(sx + 8 + (bw + 6) * 2, 44)
	_btn_restart.size = Vector2(SIDE_W - 16 - (bw + 6) * 2, 38)
	_recalc_board()


func _recalc_board() -> void:
	var avail_w := maxf(200.0, size.x - SIDE_W - 12.0)
	var avail_h := maxf(160.0, size.y - TOP_H - 8.0)
	_board_scale = minf(avail_w / D.WORLD_W, avail_h / D.WORLD_H)
	var bw := D.WORLD_W * _board_scale
	var bh := D.WORLD_H * _board_scale
	_board_origin = Vector2(6.0 + (avail_w - bw) * 0.5, TOP_H + (avail_h - bh) * 0.5)
	_board_rect = Rect2(_board_origin, Vector2(bw, bh))


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_controls()
		queue_redraw()


func _on_class_pressed(index: int) -> void:
	if index < 0 or index >= D.CLASSES.size():
		return
	var cls: Dictionary = D.CLASSES[index]
	_start_class(String(cls.get("id", "triangle")))


func _start_class(cid: String) -> void:
	sim.start_run(cid)
	_piece_mode = ""
	_clear_piece_buttons()
	_floaters.clear()
	_flashes.clear()
	_show_class_overlay(false)
	_reward_overlay.visible = false
	_result_overlay.visible = false
	_last_state = ""
	_last_wave = -1
	_last_class = ""
	_sync_controls()
	queue_redraw()


func _clear_piece_buttons() -> void:
	if _btn_soldier != null:
		_btn_soldier.set_pressed_no_signal(false)
	if _btn_horse != null:
		_btn_horse.set_pressed_no_signal(false)


func _on_piece_toggled(kind: String, on: bool) -> void:
	if on:
		_piece_mode = kind
	else:
		if _piece_mode == kind:
			_piece_mode = ""
	queue_redraw()


func _on_restart_pressed() -> void:
	sim.reset()
	_piece_mode = ""
	_clear_piece_buttons()
	_floaters.clear()
	_flashes.clear()
	_reward_overlay.visible = false
	_result_overlay.visible = false
	_show_class_overlay(true)
	_sync_controls()
	queue_redraw()


func _on_reward_choice(index: int) -> void:
	if sim.choose_reward(index):
		_reward_overlay.visible = false
		_sync_controls()
		queue_redraw()


func _on_result_again() -> void:
	if String(sim.get("class_id")) != "":
		_start_class(String(sim.get("class_id")))


func _on_result_switch() -> void:
	_on_restart_pressed()


func _process(delta: float) -> void:
	if sim.state == "playing":
		sim.tick(delta)
	_drain_events()
	for f in _floaters:
		f["age"] = float(f.get("age", 0.0)) + delta
	_floaters = _floaters.filter(func(f): return float(f.get("age", 0.0)) < float(f.get("life", 0.9)))
	for sf in _flashes:
		sf["age"] = float(sf.get("age", 0.0)) + delta
	_flashes = _flashes.filter(func(f): return float(f.get("age", 0.0)) < float(f.get("life", 0.4)))
	_sync_state_ui()
	queue_redraw()


func _drain_events() -> void:
	for ev in sim.take_events():
		match String(ev.get("type", "")):
			"hit":
				var kind := String(ev.get("kind", ""))
				var color := Color("#ff6b6b") if kind == "enemy" else (Color("#8fd3e8") if bool(ev.get("skill", false)) else Color("#f0c040"))
				var txt := "-%d" % int(round(float(ev.get("amount", 1.0))))
				_add_floater(Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0))), txt, color, 15 if kind != "enemy" else 16)
			"skill":
				var p := Vector2(float(ev.get("x", D.HERO_X)), float(ev.get("y", D.HERO_Y)))
				_add_floater(p + Vector2(0, -46), String(ev.get("name", "技能")), Color(String(ev.get("color", "f0c040"))), 17)
				_flashes.append({"x": p.x, "y": p.y, "radius": float(ev.get("radius", 120.0)),
					"color": Color(String(ev.get("color", "f0c040"))), "age": 0.0, "life": 0.42})
			"enemy_skill":
				_add_floater(Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0))), "重击！", Color("#ff5f5f"), 15)
			"shield":
				_add_floater(Vector2(D.HERO_X, D.HERO_Y - 54), "护盾 +%d" % int(ev.get("amount", 0.0)), Color("#8fd3e8"), 14)
			"death":
				_add_floater(Vector2(float(ev.get("x", 0.0)), float(ev.get("y", D.LANE_Y))), "击破", Color("#f0c040"), 13)
			"piece":
				var slots: Array = D.slot_positions()
				var idx := int(ev.get("slot", 0))
				if idx >= 0 and idx < slots.size():
					_add_floater(slots[idx] + Vector2(0, -32), "已放置", Color("#8fd3e8"), 12)


func _add_floater(world_pos: Vector2, text: String, color: Color, font_size: int) -> void:
	_floaters.append({"x": world_pos.x, "y": world_pos.y, "text": text, "color": color,
		"age": 0.0, "life": 0.85, "size": font_size})
	if _floaters.size() > 48:
		_floaters.pop_front()


func _sync_state_ui() -> void:
	var st := String(sim.state)
	if st != _last_state or int(sim.wave) != _last_wave or String(sim.class_id) != _last_class:
		_last_state = st
		_last_wave = int(sim.wave)
		_last_class = String(sim.class_id)
		_sync_controls()
		if st == "reward":
			_show_reward_overlay()
		elif st == "victory" or st == "defeat":
			_show_result_overlay()
		elif st == "select":
			_show_class_overlay(true)


func _sync_controls() -> void:
	var playing := String(sim.state) == "playing"
	var no_tokens := int(sim.piece_tokens) <= 0
	_btn_soldier.disabled = not playing or no_tokens
	_btn_horse.disabled = not playing or no_tokens
	if not playing or no_tokens:
		_piece_mode = ""
		_clear_piece_buttons()


func _show_class_overlay(show_it: bool) -> void:
	_class_overlay.visible = show_it
	if show_it:
		_class_overlay.move_to_front()


func _show_reward_overlay() -> void:
	for c in _reward_list.get_children():
		_reward_list.remove_child(c)
		c.queue_free()
	_reward_title.text = "第 %d 波清空！棋子 +1 —— 选一件装备" % int(sim.wave)
	for i in sim.reward_options.size():
		var item: Dictionary = sim.reward_options[i]
		var rar_color := Color(String(item.get("color", "e8eef5")))
		var panel := GameTheme.make_panel(Color(0.06, 0.10, 0.14, 0.95), 6)
		panel.custom_minimum_size = Vector2(266, 0)
		var edge := StyleBoxFlat.new()
		edge.bg_color = Color(0.06, 0.10, 0.14, 0.95)
		edge.border_color = rar_color
		edge.set_border_width_all(2)
		edge.set_corner_radius_all(6)
		edge.content_margin_left = 16
		edge.content_margin_right = 16
		edge.content_margin_top = 12
		edge.content_margin_bottom = 12
		panel.add_theme_stylebox_override("panel", edge)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 6)
		panel.add_child(col)
		var title := GameTheme.label("[%s] %s" % [String(item.get("rarity_name", "白")), String(item.get("name", "?"))], 18, rar_color)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(title)
		col.add_child(GameTheme.label(String(item.get("slot_name", "")), 12, DIM))
		var main: Dictionary = item.get("main", {})
		col.add_child(GameTheme.label("主词条：" + D.stat_value_text(String(main.get("stat", "")), float(main.get("value", 0.0))), 14, TEXT))
		var subs: Array = item.get("subs", [])
		if subs.is_empty():
			col.add_child(GameTheme.label("副词条：无", 12, DIM))
		else:
			for sub in subs:
				col.add_child(GameTheme.label("+" + D.stat_value_text(String(sub.get("stat", "")), float(sub.get("value", 0.0))), 12, Color("#b8c8da")))
		var pick := GameTheme.make_button("选择这件", Color("#3f6b52"), 14, 16)
		pick.pressed.connect(_on_reward_choice.bind(i))
		col.add_child(pick)
		_reward_list.add_child(panel)
	_reward_overlay.visible = true
	_reward_overlay.move_to_front()


func _show_result_overlay() -> void:
	var win := String(sim.state) == "victory"
	_result_title.text = "残卷通关" if win else "英雄倒下了"
	_result_title.add_theme_color_override("font_color", GOLD if win else Color("#e07b2f"))
	_result_info.text = "到达第 %d / %d 波 · 击破 %d · 造成伤害 %d" % [
		int(sim.wave), D.MAX_WAVE, int(sim.total_kills), int(round(sim.total_damage))]
	_result_overlay.visible = true
	_result_overlay.move_to_front()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var idx := _slot_at((event as InputEventMouseMotion).position)
		if idx != _hover_slot:
			_hover_slot = idx
			queue_redraw()
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and String(sim.state) == "playing":
			var idx := _slot_at(mb.position)
			if idx >= 0:
				_try_place(idx)
				accept_event()


func _slot_at(screen_pos: Vector2) -> int:
	if _board_scale <= 0.0:
		return -1
	var world := (screen_pos - _board_origin) / _board_scale
	var slots: Array = D.slot_positions()
	for i in slots.size():
		var p: Vector2 = slots[i]
		if absf(world.x - p.x) <= D.SLOT_HALF + 4.0 and absf(world.y - p.y) <= D.SLOT_HALF + 4.0:
			return i
	return -1


func _try_place(idx: int) -> void:
	if String(sim.pieces[idx]) != "":
		_add_floater(_world_to_screen(D.slot_positions()[idx]) / _board_scale, "这里已有棋子", DIM, 12)
		return
	if _piece_mode == "":
		_add_floater(D.slot_positions()[idx] + Vector2(0, -30), "先选一种棋子", GOLD, 12)
		return
	if not sim.place_piece(idx, _piece_mode):
		_add_floater(D.slot_positions()[idx] + Vector2(0, -30), "棋子不足", Color("#ff6b6b"), 12)
		return
	if int(sim.piece_tokens) <= 0:
		_piece_mode = ""
		_clear_piece_buttons()
	_sync_controls()
	queue_redraw()


func _world_to_screen(world_pos: Vector2) -> Vector2:
	return _board_origin + world_pos * _board_scale


func _draw() -> void:
	# 战场底板与右侧面板底板。
	draw_rect(Rect2(0, 0, size.x, size.y), BOARD_BG, true)
	if _board_rect.size.x > 0.0:
		_draw_board()
	_draw_sidebar()
	_draw_top_hud()


func _draw_board() -> void:
	var s := _board_scale
	draw_rect(_board_rect, Color(0.028, 0.050, 0.075, 0.85), true)
	draw_rect(_board_rect, Color(0.62, 0.74, 0.84, 0.22), false, 1.0)

	# 道路。
	var lane_y0 := _world_to_screen(Vector2(0, D.LANE_Y - D.LANE_HALF_H))
	var lane_y1 := _world_to_screen(Vector2(0, D.LANE_Y + D.LANE_HALF_H))
	var lane_x0 := _world_to_screen(Vector2(D.LANE_LEFT, 0)).x
	var lane_x1 := _world_to_screen(Vector2(D.LANE_RIGHT, 0)).x
	var lane_rect := Rect2(lane_x0, lane_y0.y, lane_x1 - lane_x0, lane_y1.y - lane_y0.y)
	draw_rect(lane_rect, LANE_BG, true)
	draw_rect(lane_rect, Color(0.62, 0.74, 0.84, 0.30), false, 1.0)
	# 车道中线（虚线）。
	var cy := _world_to_screen(Vector2(0, D.LANE_Y)).y
	var x := lane_x0 + 12.0
	while x < lane_x1 - 12.0:
		draw_line(Vector2(x, cy), Vector2(minf(x + 22.0, lane_x1 - 12.0), cy), LANE_LINE, 2.0)
		x += 40.0
	# 出怪口。
	var sx := _world_to_screen(Vector2(D.LANE_LEFT - 18.0, D.LANE_Y))
	draw_arc(sx, 26.0 * s, -PI * 0.5, PI * 0.5, 18, Color(0.9, 0.35, 0.3, 0.7), 2.0)
	draw_string(_font, Vector2(lane_x0 + 6.0, lane_rect.position.y - 8.0), "出怪口", HORIZONTAL_ALIGNMENT_LEFT, 80.0, 12, Color(0.9, 0.55, 0.5, 0.8))

	# 棋子格。
	var slots: Array = D.slot_positions()
	var hero_screen := _world_to_screen(Vector2(D.HERO_X, D.HERO_Y))
	if _piece_mode != "":
		var buff_col := Color(String(D.PIECE_TYPES[_piece_mode].get("color", "f0c040")))
		draw_arc(hero_screen, D.BUFF_RADIUS * s, 0.0, TAU, 64, Color(buff_col.r, buff_col.g, buff_col.b, 0.22), 1.5)
	for i in slots.size():
		var p := _world_to_screen(slots[i])
		var half := D.SLOT_HALF * s
		var rect := Rect2(p.x - half, p.y - half, half * 2.0, half * 2.0)
		var kind := String(sim.pieces[i])
		var hovered := i == _hover_slot and String(sim.state) == "playing"
		if kind == "":
			draw_rect(rect, SLOT_BG, true)
			draw_rect(rect, GOLD if hovered and _piece_mode != "" else SLOT_EDGE, false, 2.0 if hovered else 1.0)
			draw_string(_font, Vector2(p.x - 5.0, p.y + 6.0), "+", HORIZONTAL_ALIGNMENT_LEFT, 20.0, 16, Color(0.62, 0.74, 0.84, 0.45))
		else:
			var pc := Color(String(D.PIECE_TYPES[kind].get("color", "f0c040")))
			draw_rect(rect, Color(pc.r * 0.25, pc.g * 0.25, pc.b * 0.25, 0.95), true)
			draw_rect(rect, pc if hovered else Color(pc.r, pc.g, pc.b, 0.75), false, 2.0 if hovered else 1.5)
			var slot_pos: Vector2 = slots[i]
			var active: bool = slot_pos.distance_to(Vector2(D.HERO_X, D.HERO_Y)) <= D.BUFF_RADIUS
			if active:
				draw_rect(rect.grow(3.0), Color(pc.r, pc.g, pc.b, 0.35), false, 1.5)
			draw_string(_font, Vector2(p.x - 10.0, p.y + 8.0), String(D.PIECE_TYPES[kind].get("short", "棋")),
				HORIZONTAL_ALIGNMENT_LEFT, 24.0, 22, pc.lightened(0.35))

	# 技能范围闪光。
	for sf in _flashes:
		var t := float(sf.get("age", 0.0)) / maxf(0.01, float(sf.get("life", 0.4)))
		var col: Color = sf.get("color", GOLD)
		var c := _world_to_screen(Vector2(float(sf.get("x", 0.0)), float(sf.get("y", 0.0))))
		draw_arc(c, float(sf.get("radius", 100.0)) * s * (0.7 + 0.3 * t), 0.0, TAU, 48, Color(col.r, col.g, col.b, 0.55 * (1.0 - t)), 3.0)

	# 敌人。
	for e in sim.enemies:
		var pos := _world_to_screen(Vector2(float(e.get("x", 0.0)), float(e.get("y", D.LANE_Y))))
		var col := Color("#ce4b4b")
		if String(e.get("color", "")) != "":
			col = Color(String(e.get("color", "ce4b4b")))
		var radius := float(e.get("size", 17.0)) * s
		_draw_shape(pos, radius, String(e.get("shape", "circle")), col)
		if bool(e.get("boss", false)):
			draw_arc(pos, radius + 5.0, 0.0, TAU, 24, Color(1.0, 0.72, 0.25, 0.85), 2.0)
		var ratio := clampf(float(e.get("hp", 0.0)) / maxf(1.0, float(e.get("max_hp", 1.0))), 0.0, 1.0)
		var bw := maxf(34.0, radius * 2.2)
		var by := pos.y - radius - 11.0
		draw_rect(Rect2(pos.x - bw * 0.5, by, bw, 4.0), Color(0.05, 0.06, 0.08, 0.9), true)
		draw_rect(Rect2(pos.x - bw * 0.5, by, bw * ratio, 4.0), Color("#e05656"), true)
		if absf(float(e.get("skill_cd", 1.0))) <= 0.01:
			draw_string(_font, Vector2(pos.x - 10.0, pos.y - radius - 15.0), "技", HORIZONTAL_ALIGNMENT_LEFT, 20.0, 11, Color("#ff8a5c"))

	# 英雄。
	if not sim.hero_class.is_empty():
		var hcol := Color(String(sim.hero_class.get("color", "e07b2f")))
		var hr := D.HERO_RADIUS * s
		draw_arc(hero_screen, hr + 8.0 * s, 0.0, TAU, 40, Color(hcol.r, hcol.g, hcol.b, 0.25), 2.0)
		_draw_shape(hero_screen, hr, String(sim.hero_class.get("shape", "triangle")), hcol)
		# 英雄血条 + 护盾条。
		var hbw := 84.0 * s
		var hby := hero_screen.y - hr - 20.0 * s
		var hratio := clampf(float(sim.hp) / maxf(1.0, float(sim.max_hp)), 0.0, 1.0)
		draw_rect(Rect2(hero_screen.x - hbw * 0.5, hby, hbw, 6.0), Color(0.04, 0.05, 0.07, 0.95), true)
		draw_rect(Rect2(hero_screen.x - hbw * 0.5, hby, hbw * hratio, 6.0), Color("#4fd08a"), true)
		if float(sim.shield) > 0.0:
			var sratio := clampf(float(sim.shield) / maxf(1.0, float(sim.max_hp)), 0.0, 1.0)
			draw_rect(Rect2(hero_screen.x - hbw * 0.5, hby + 7.0, hbw * sratio, 3.0), Color("#8fd3e8"), true)
		var st: Dictionary = sim.stats()
		var skill_left := float(sim.skill_cd)
		var skill_txt := "技能就绪" if skill_left <= 0.01 else "技能 %.1fs" % skill_left
		draw_string(_font, Vector2(hero_screen.x - 34.0, hby - 8.0), skill_txt, HORIZONTAL_ALIGNMENT_LEFT, 110.0, 12,
			Color("#8fd3e8") if skill_left <= 0.01 else Color(0.62, 0.74, 0.84, 0.8))
		draw_string(_font, Vector2(hero_screen.x - 26.0, hero_screen.y + hr + 16.0), String(sim.hero_class.get("short", "")),
			HORIZONTAL_ALIGNMENT_LEFT, 70.0, 12, hcol.lightened(0.35))

	# 飘字。
	for f in _floaters:
		var p := _world_to_screen(Vector2(float(f.get("x", 0.0)), float(f.get("y", 0.0))))
		var age := float(f.get("age", 0.0))
		var life := maxf(0.01, float(f.get("life", 0.85)))
		var t := clampf(age / life, 0.0, 1.0)
		var col: Color = f.get("color", GOLD)
		col.a = 1.0 - t
		draw_string(_font, p + Vector2(-30.0, -26.0 * t), String(f.get("text", "")), HORIZONTAL_ALIGNMENT_CENTER, 60.0, int(f.get("size", 14)), col)


func _draw_shape(center: Vector2, radius: float, shape: String, color: Color) -> void:
	match shape:
		"triangle":
			var pts := PackedVector2Array([
				center + Vector2(0.0, -radius * 1.15),
				center + Vector2(radius * 1.05, radius * 0.85),
				center + Vector2(-radius * 1.05, radius * 0.85)])
			draw_colored_polygon(pts, color)
			pts.append(pts[0])
			draw_polyline(pts, color.darkened(0.45), 2.0)
		"square":
			var r := Rect2(center - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
			draw_rect(r, color, true)
			draw_rect(r, color.darkened(0.45), false, 2.0)
		"diamond":
			var pts := PackedVector2Array([
				center + Vector2(0.0, -radius * 1.15),
				center + Vector2(radius * 0.85, 0.0),
				center + Vector2(0.0, radius * 1.15),
				center + Vector2(-radius * 0.85, 0.0)])
			draw_colored_polygon(pts, color)
			pts.append(pts[0])
			draw_polyline(pts, color.darkened(0.45), 2.0)
		_:
			draw_circle(center, radius, color)
			draw_arc(center, radius, 0.0, TAU, 28, color.darkened(0.45), 2.0)


func _draw_top_hud() -> void:
	var wave_txt := "第 %d / %d 波" % [int(sim.wave), D.MAX_WAVE]
	var remain := int(sim.enemies.size()) + maxi(0, int(sim._wave_total) - int(sim._wave_spawned))
	var hp_txt := "生命 %d / %d" % [int(round(float(sim.hp))), int(round(float(sim.max_hp)))] if not sim.hero_class.is_empty() else "未选择英雄"
	var token_txt := "棋子 ×%d" % int(sim.piece_tokens)
	var hint := "选棋子 → 点路旁格子放置（兵增伤 / 马加速技能冷却）"
	draw_string(_font, Vector2(8.0, 21.0), wave_txt, HORIZONTAL_ALIGNMENT_LEFT, 140.0, 16, GOLD)
	draw_string(_font, Vector2(142.0, 21.0), "剩余 %d" % remain, HORIZONTAL_ALIGNMENT_LEFT, 90.0, 13, DIM)
	draw_string(_font, Vector2(236.0, 21.0), hp_txt, HORIZONTAL_ALIGNMENT_LEFT, 150.0, 13, TEXT)
	draw_string(_font, Vector2(392.0, 21.0), token_txt, HORIZONTAL_ALIGNMENT_LEFT, 100.0, 13, Color("#8fd3e8"))
	draw_string(_font, Vector2(496.0, 21.0), hint, HORIZONTAL_ALIGNMENT_LEFT, maxf(100.0, size.x - SIDE_W - 510.0), 11, DIM)


func _draw_sidebar() -> void:
	var sx := size.x - SIDE_W
	draw_rect(Rect2(sx, 0, SIDE_W, size.y), Color(0.040, 0.068, 0.098, 0.92), true)
	draw_rect(Rect2(sx, 0, 1.0, size.y), Color(0.62, 0.74, 0.84, 0.22), true)
	var y := 98.0
	var x := sx + 10.0
	var w := SIDE_W - 20.0
	if sim.hero_class.is_empty():
		draw_string(_font, Vector2(x, y + 10.0), "选择英雄后开始战斗。", HORIZONTAL_ALIGNMENT_LEFT, w, 13, DIM)
		return
	var st: Dictionary = sim.stats()
	var cls: Dictionary = sim.hero_class
	draw_string(_font, Vector2(x, y), String(cls.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, w, 18, Color(String(cls.get("color", "f0c040"))))
	y += 22.0
	draw_string(_font, Vector2(x, y), "攻击 %d · 间隔 %.2fs · 护甲 %d · 技能CD %.2fs" % [
		int(round(float(st.get("atk", 0.0)))), float(st.get("atk_interval", 1.0)),
		int(round(float(st.get("armor", 0.0)))), float(st.get("skill_cd", 5.0))],
		HORIZONTAL_ALIGNMENT_LEFT, w, 11, TEXT)
	y += 16.0
	draw_string(_font, Vector2(x, y), "增益：兵 ×%d（伤害+%d%%） · 马 ×%d（急速+%d%%）" % [
		int(st.get("soldiers", 0)), int(round(D.SOLDIER_BUFF_DMG * 100.0 * int(st.get("soldiers", 0)))),
		int(st.get("horses", 0)), int(round(D.HORSE_BUFF_HASTE * int(st.get("horses", 0))))],
		HORIZONTAL_ALIGNMENT_LEFT, w, 11, Color("#8fd3e8"))
	y += 17.0
	draw_string(_font, Vector2(x, y), "技能：%s" % String(cls.get("skill_name", "")), HORIZONTAL_ALIGNMENT_LEFT, w, 12, GOLD)
	y += 15.0
	y = _draw_wrapped(String(cls.get("skill_desc", "")), x, y, w, 10, DIM, 14.0)
	y += 10.0
	draw_line(Vector2(x, y), Vector2(x + w, y), Color(0.62, 0.74, 0.84, 0.18), 1.0)
	y += 16.0
	draw_string(_font, Vector2(x, y), "装备", HORIZONTAL_ALIGNMENT_LEFT, w, 14, GOLD)
	y += 8.0
	for slot in D.EQUIP_SLOTS:
		var item: Dictionary = sim.equipment.get(slot, {})
		y += 14.0
		var slot_name := String(D.EQUIP_SLOT_NAMES.get(slot, slot))
		if item.is_empty():
			draw_string(_font, Vector2(x, y), "%s：空" % slot_name, HORIZONTAL_ALIGNMENT_LEFT, w, 11, DIM)
			y += 4.0
			continue
		var color := Color(String(item.get("color", "e8eef5")))
		var lines: Array = D.item_lines(item)
		draw_string(_font, Vector2(x, y), "%s：[%s] %s" % [slot_name, String(item.get("rarity_name", "白")), String(lines[0])],
			HORIZONTAL_ALIGNMENT_LEFT, w, 12, color)
		for li in range(1, lines.size()):
			y += 14.0
			draw_string(_font, Vector2(x + 10.0, y), "+" + String(lines[li]), HORIZONTAL_ALIGNMENT_LEFT, w - 10.0, 10, Color("#b8c8da"))
		y += 4.0
	var bottom_y := size.y - 62.0
	draw_line(Vector2(x, bottom_y - 10.0), Vector2(x + w, bottom_y - 10.0), Color(0.62, 0.74, 0.84, 0.18), 1.0)
	draw_string(_font, Vector2(x, bottom_y + 2.0), "棋子剩余 %d · 每清一波 +1" % int(sim.piece_tokens), HORIZONTAL_ALIGNMENT_LEFT, w, 11, Color("#8fd3e8"))
	draw_string(_font, Vector2(x, bottom_y + 18.0), "击破 %d · 总伤害 %d" % [int(sim.total_kills), int(round(sim.total_damage))],
		HORIZONTAL_ALIGNMENT_LEFT, w, 11, DIM)
	draw_string(_font, Vector2(x, bottom_y + 34.0), "1 码 = 1 像素 · 雏形版本", HORIZONTAL_ALIGNMENT_LEFT, w, 10, Color(0.5, 0.58, 0.66, 0.8))


func _draw_wrapped(text: String, x: float, y: float, width: float, font_size: int, color: Color, line_h: float) -> float:
	var line := ""
	for ch in text:
		var test := line + ch
		if _font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width and line != "":
			draw_string(_font, Vector2(x, y), line, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, color)
			y += line_h
			line = ch
		else:
			line = test
	if line != "":
		draw_string(_font, Vector2(x, y), line, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, color)
		y += line_h
	return y


func debug_start(class_id: String, place_demo: bool = true, to_reward: bool = false) -> void:
	_start_class(class_id)
	if place_demo:
		sim.place_piece(0, "soldier")
		sim.place_piece(1, "horse")
	_piece_mode = ""
	_clear_piece_buttons()
	_sync_controls()
	if to_reward:
		sim._wave_spawned = sim._wave_total
		sim.enemies.clear()
		sim.tick(0.01)
	queue_redraw()
