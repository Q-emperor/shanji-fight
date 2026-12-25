extends Control
class_name RoguelikePlay

## 山鸡往事·残卷：肉鸽塔防雏形界面（单路，可扩展多路）。
## 左侧战场，右侧面板；逻辑在 scripts/roguelike/roguelike_sim.gd。

const D := preload("res://scripts/roguelike/roguelike_data.gd")
const S := preload("res://scripts/roguelike/roguelike_sim.gd")
const STORE := preload("res://scripts/roguelike/roguelike_store.gd")

const SIDE_W := 292.0
const TOP_H := 34.0
const BOARD_BG := Color(0.035, 0.060, 0.090, 0.88)
const LANE_BG := Color(0.075, 0.125, 0.165, 0.95)
const LANE_LINE := Color(0.94, 0.78, 0.30, 0.30)
const SLOT_BG := Color(0.05, 0.09, 0.13, 0.9)
const SLOT_EDGE := Color(0.62, 0.74, 0.84, 0.45)
const PANEL_BG := Color(0.045, 0.080, 0.115, 0.97)
const GOLD := Color("#f0c040")
const TEXT := Color("#e9eef5")
const DIM := Color("#8a99a9")
const CYAN := Color("#8fd3e8")
const RED := Color("#ff6b6b")

var sim = S.new()
var store = STORE.new()
var _font: Font
var _warehouse_items: Array = []
var _hover_slot := -1
var _floaters: Array = []
var _flashes: Array = []
var _last_state := ""
var _last_wave := -1
var _last_class := ""
var _last_free_refines := -1
var _class_overlay: Control
var _reward_overlay: Control
var _leave_overlay: Control
var _result_overlay: Control
var _piece_overlay: Control
var _bag_overlay: Control
var _refine_overlay: Control
var _refine_title: Label
var _refine_old_box: VBoxContainer
var _refine_new_box: VBoxContainer
var _warehouse_overlay: Control
var _relic_overlay: Control
var _plan_overlay: Control
var _side_title: Label
var _btn_bag: Button
var _btn_warehouse: Button
var _btn_restart: Button
var _reward_list: HBoxContainer
var _reward_title: Label
var _leave_title: Label
var _leave_info: Label
var _relic_title: Label
var _relic_sub: Label
var _relic_list: HBoxContainer
var _plan_title: Label
var _plan_skill_box: VBoxContainer
var _plan_passive_box: VBoxContainer
var _plan_start_btn: Button
var _plan_skill_btns: Dictionary = {}
var _plan_passive_btns: Dictionary = {}
var _plan_class_id := ""
var _plan_skills: Array = []
var _plan_passives: Array = []
var _stored_shards := 0
var _saved_result_state := ""
var _result_title: Label
var _result_info: Label
var _result_again: Button
var _result_switch: Button
var _class_buttons: Array = []
var _piece_panel: PanelContainer
var _piece_title: Label
var _piece_preview_lbl: Label
var _piece_choice_buttons: Dictionary = {}
var _piece_confirm_btn: Button
var _piece_cancel_btn: Button
var _chooser_slot := -1
var _chooser_kind := "soldier"
var _bag_resource_lbl: Label
var _bag_equip_list: VBoxContainer
var _bag_backpack_list: VBoxContainer
var _bag_close_btn: Button
var _warehouse_info: Label
var _warehouse_list: VBoxContainer
var _warehouse_close_btn: Button
var _board_scale := 1.0
var _board_origin := Vector2.ZERO
var _board_rect := Rect2()


func _ready() -> void:
	_font = GameTheme.ui_font()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)
	_set_music("roguelike_battle")
	_stored_shards = store.load_relic_shards()
	_build_controls()
	_layout_controls()
	_refresh_warehouse()
	_show_class_overlay(true)
	queue_redraw()


func _exit_tree() -> void:
	var music := get_node_or_null("/root/Music")
	if music != null and String(music.call("current")) == "roguelike_battle":
		music.call("play_track", "menu")


func _set_music(key: String) -> void:
	var music := get_node_or_null("/root/Music")
	if music != null:
		music.call("play_track", key)


func _build_controls() -> void:
	_side_title = GameTheme.label("山鸡往事 · 残卷", 17, GOLD)
	_side_title.position = Vector2(0, 0)
	add_child(_side_title)

	_btn_bag = GameTheme.make_button("背包", Color("#3d4f6e"), 13, 10)
	_btn_bag.name = "BagButton"
	_btn_bag.pressed.connect(_on_bag_pressed)
	add_child(_btn_bag)
	_btn_warehouse = GameTheme.make_button("仓库", Color("#3f5a4b"), 13, 10)
	_btn_warehouse.name = "WarehouseButton"
	_btn_warehouse.pressed.connect(_on_warehouse_pressed)
	add_child(_btn_warehouse)
	_btn_restart = GameTheme.make_button("重开", Color("#4a3a4f"), 13, 10)
	_btn_restart.name = "RestartRun"
	_btn_restart.pressed.connect(_on_restart_pressed)
	add_child(_btn_restart)

	_build_class_overlay()
	_build_reward_overlay()
	_build_relic_overlay()
	_build_plan_overlay()
	_build_leave_overlay()
	_build_result_overlay()
	_build_piece_overlay()
	_build_bag_overlay()
	_build_refine_overlay()
	_build_warehouse_overlay()


func _build_class_overlay() -> void:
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
	var class_panel := GameTheme.make_panel(PANEL_BG, 8)
	class_panel.add_theme_constant_override("margin_left", 26)
	class_panel.add_theme_constant_override("margin_right", 26)
	class_panel.add_theme_constant_override("margin_top", 20)
	class_panel.add_theme_constant_override("margin_bottom", 20)
	class_center.add_child(class_panel)
	var class_col := VBoxContainer.new()
	class_col.add_theme_constant_override("separation", 10)
	class_panel.add_child(class_col)
	var class_title := GameTheme.label("选一个英雄，进入残卷", 26, Color("#f2f5f9"))
	class_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	class_col.add_child(class_title)
	var class_sub := GameTheme.label("肉鸽塔防 · 自动攻击与技能 · 棋子全局增益 · 5 槽装备 · 阻挡/会心/格挡/精准/精通", 13, DIM)
	class_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	class_col.add_child(class_sub)
	var class_row := HBoxContainer.new()
	class_row.add_theme_constant_override("separation", 12)
	class_col.add_child(class_row)
	for i in D.CLASSES.size():
		var cls: Dictionary = D.CLASSES[i]
		var color := Color(String(cls.get("color", "e07b2f")))
		var btn := GameTheme.make_button(
				"%s · %s\n生命 %d 攻击 %d 防御 %d\n阻挡 %d · 攻速 %.2f 射程 %d\n会心 %.0f%%/%.0f%% · 格挡 %.0f%%\n精准 %.0f%% · 效果 %.0f/%.0f\n战技：%s（%d 秒）\n武器：%s / %s" % [
					String(cls.get("name", "")), String(cls.get("role", "")),
					int(cls.get("hp", 0)), int(cls.get("atk", 0)), int(cls.get("def", 0)),
					int(cls.get("block", 1)), float(cls.get("atk_interval", 1.0)), int(cls.get("attack_range", 100)),
					float(cls.get("crit_rate", 0.0)), float(cls.get("crit_dmg", 150.0)),
					float(cls.get("block_rate", 0.0)), float(cls.get("accuracy", 0.0)),
					float(cls.get("effect_hit", 0.0)), float(cls.get("effect_resist", 0.0)),
					String(cls.get("skill_name", "")), int(cls.get("skill_cd", 5)),
					String(cls.get("weapon_type", "")), String(cls.get("offhand_type", ""))],
				Color(color.r * 0.35, color.g * 0.35, color.b * 0.35, 1.0), 12, 12)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.custom_minimum_size = Vector2(218, 208)
		btn.tooltip_text = "%s\n%s\n技能：%s\n伤害类型：%s\n精通 物%d/元%d · 抵抗 物%d/元%d" % [String(cls.get("name", "")),
			String(cls.get("desc", "")), String(cls.get("skill_desc", "")),
			("物理" if String(cls.get("damage_type", "physical")) == "physical" else "元素"),
			int(cls.get("phys_mastery", 0)), int(cls.get("elem_mastery", 0)),
			int(cls.get("phys_resist", 0)), int(cls.get("elem_resist", 0))]
		btn.name = "ClassCard_" + String(cls.get("id", ""))
		btn.pressed.connect(_on_class_pressed.bind(i))
		class_row.add_child(btn)
		_class_buttons.append(btn)
	class_col.add_child(GameTheme.label("棋子：小兵 = 全局伤害 +15%；马 = 全局技能急速 +15%（均可叠加）。每清一波 +1 棋子、+1 免费洗练。",
			12, DIM))
	add_child(_class_overlay)


func _build_reward_overlay() -> void:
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
	var reward_panel := GameTheme.make_panel(PANEL_BG, 8)
	reward_panel.custom_minimum_size = Vector2(960, 0)
	reward_panel.add_theme_constant_override("margin_left", 22)
	reward_panel.add_theme_constant_override("margin_right", 22)
	reward_panel.add_theme_constant_override("margin_top", 18)
	reward_panel.add_theme_constant_override("margin_bottom", 18)
	reward_center.add_child(reward_panel)
	var reward_col := VBoxContainer.new()
	reward_col.add_theme_constant_override("separation", 12)
	reward_panel.add_child(reward_col)
	_reward_title = GameTheme.label("清空一波！选一件装备放入背包", 24, GOLD)
	_reward_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reward_col.add_child(_reward_title)
	_reward_list = HBoxContainer.new()
	_reward_list.add_theme_constant_override("separation", 14)
	_reward_list.alignment = BoxContainer.ALIGNMENT_CENTER
	reward_col.add_child(_reward_list)
	var foot := GameTheme.label("装备先进背包；对应槽位为空时自动装备。主词条固定；副词条掉落即定；子词条随品质 1/2/3/4 条且可洗练。", 12, DIM)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reward_col.add_child(foot)
	add_child(_reward_overlay)
	_reward_overlay.visible = false


func _build_relic_overlay() -> void:
	_relic_overlay = Control.new()
	_relic_overlay.name = "RelicOverlay"
	_relic_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_relic_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.022, 0.036, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_relic_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_relic_overlay.add_child(center)
	var panel := GameTheme.make_panel(PANEL_BG, 8)
	panel.custom_minimum_size = Vector2(900, 0)
	panel.add_theme_constant_override("margin_left", 22)
	panel.add_theme_constant_override("margin_right", 22)
	panel.add_theme_constant_override("margin_top", 18)
	panel.add_theme_constant_override("margin_bottom", 18)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	_relic_title = GameTheme.label("选择一枚古遗物", 24, GOLD)
	_relic_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_relic_title)
	_relic_sub = GameTheme.label("", 13, CYAN)
	_relic_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_relic_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_relic_sub)
	_relic_list = HBoxContainer.new()
	_relic_list.add_theme_constant_override("separation", 14)
	_relic_list.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(_relic_list)
	var foot := GameTheme.label("古遗物在本局内持续生效；再次获得同名古遗物会转化为碎片，碎片跨局保留。", 12, DIM)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(foot)
	add_child(_relic_overlay)
	_relic_overlay.visible = false


func _build_plan_overlay() -> void:
	_plan_overlay = Control.new()
	_plan_overlay.name = "LoadoutOverlay"
	_plan_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plan_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.022, 0.036, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plan_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plan_overlay.add_child(center)
	var panel := GameTheme.make_panel(PANEL_BG, 8)
	panel.custom_minimum_size = Vector2(980, 560)
	panel.add_theme_constant_override("margin_left", 22)
	panel.add_theme_constant_override("margin_right", 22)
	panel.add_theme_constant_override("margin_top", 16)
	panel.add_theme_constant_override("margin_bottom", 16)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	_plan_title = GameTheme.label("选择战技与秘法", 24, GOLD)
	_plan_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_plan_title)
	var hint := GameTheme.label("最多携带 2 个战技与 2 个秘法：战技自动施放，秘法自动生效，进入残卷后本局内不可更改。", 12, DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(hint)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 6)
	body.add_child(left)
	left.add_child(GameTheme.label("战技（自动施放）", 15, GOLD))
	var sk_scroll := ScrollContainer.new()
	sk_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sk_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(sk_scroll)
	_plan_skill_box = VBoxContainer.new()
	_plan_skill_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_plan_skill_box.add_theme_constant_override("separation", 6)
	sk_scroll.add_child(_plan_skill_box)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	body.add_child(right)
	right.add_child(GameTheme.label("秘法（被动）", 15, CYAN))
	var ps_scroll := ScrollContainer.new()
	ps_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ps_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(ps_scroll)
	_plan_passive_box = VBoxContainer.new()
	_plan_passive_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_plan_passive_box.add_theme_constant_override("separation", 6)
	ps_scroll.add_child(_plan_passive_box)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 10)
	col.add_child(foot)
	var back := GameTheme.make_button("返回选择英雄", Color("#4a3a4f"), 14, 14)
	back.name = "PlanCancel"
	back.pressed.connect(_on_plan_cancel_pressed)
	foot.add_child(back)
	_plan_start_btn = GameTheme.make_button("进入残卷", Color("#3d6b52"), 15, 18)
	_plan_start_btn.name = "PlanStart"
	_plan_start_btn.pressed.connect(_on_plan_start_pressed)
	foot.add_child(_plan_start_btn)
	add_child(_plan_overlay)
	_plan_overlay.visible = false


func _build_leave_overlay() -> void:
	_leave_overlay = Control.new()
	_leave_overlay.name = "LeaveOverlay"
	_leave_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_leave_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.022, 0.036, 0.80)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_leave_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_leave_overlay.add_child(center)
	var panel := GameTheme.make_panel(PANEL_BG, 8)
	panel.custom_minimum_size = Vector2(720, 0)
	panel.add_theme_constant_override("margin_left", 28)
	panel.add_theme_constant_override("margin_right", 28)
	panel.add_theme_constant_override("margin_top", 22)
	panel.add_theme_constant_override("margin_bottom", 22)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	_leave_title = GameTheme.label("", 24, GOLD)
	_leave_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_leave_title)
	_leave_info = GameTheme.label("", 14, TEXT)
	_leave_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_leave_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_leave_info)
	var tip := GameTheme.label("继续挑战：下一波更难，通关后同样带出全部装备。\n离开：本局已获得的装备全部存入仓库；阵亡：本局装备全部丢失。", 12, DIM)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(tip)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)
	var cont := GameTheme.make_button("继续挑战", Color("#3d6b52"), 16, 20)
	cont.name = "ContinueRun"
	cont.pressed.connect(_on_continue_pressed)
	row.add_child(cont)
	var leave := GameTheme.make_button("离开并带走装备", Color("#7a5a2a"), 16, 20)
	leave.name = "LeaveRun"
	leave.pressed.connect(_on_leave_pressed)
	row.add_child(leave)
	add_child(_leave_overlay)
	_leave_overlay.visible = false


func _build_result_overlay() -> void:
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
	var result_panel := GameTheme.make_panel(PANEL_BG, 8)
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
	_result_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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


func _build_piece_overlay() -> void:
	_piece_overlay = Control.new()
	_piece_overlay.name = "PieceChooser"
	_piece_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_piece_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_piece_overlay.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.022, 0.036, 0.32)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(func(ev): if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed: _close_piece_chooser())
	_piece_overlay.add_child(dim)
	_piece_panel = GameTheme.make_panel(PANEL_BG, 8)
	_piece_panel.custom_minimum_size = Vector2(430, 0)
	_piece_panel.add_theme_constant_override("margin_left", 18)
	_piece_panel.add_theme_constant_override("margin_right", 18)
	_piece_panel.add_theme_constant_override("margin_top", 14)
	_piece_panel.add_theme_constant_override("margin_bottom", 14)
	_piece_overlay.add_child(_piece_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_piece_panel.add_child(col)
	_piece_title = GameTheme.label("放置棋子", 20, GOLD)
	col.add_child(_piece_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	for kind in ["soldier", "horse"]:
		var info: Dictionary = D.PIECE_TYPES[kind]
		var btn := GameTheme.make_button("%s棋子" % String(info.get("name", kind)).trim_suffix("棋子"), Color("#3d4f6e"), 15, 12)
		btn.name = "PieceChoice_" + kind
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.mouse_entered.connect(_preview_piece.bind(kind))
		btn.focus_entered.connect(_preview_piece.bind(kind))
		btn.pressed.connect(_preview_piece.bind(kind))
		row.add_child(btn)
		_piece_choice_buttons[kind] = btn
	_piece_preview_lbl = GameTheme.label("", 13, TEXT)
	_piece_preview_lbl.name = "PiecePreview"
	_piece_preview_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_piece_preview_lbl.custom_minimum_size = Vector2(390, 76)
	col.add_child(_piece_preview_lbl)
	var hint := GameTheme.label("悬停/点击可预览效果；确认后才会放置，选择时游戏减速 90%。", 12, DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(hint)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	btns.add_theme_constant_override("separation", 10)
	col.add_child(btns)
	_piece_cancel_btn = GameTheme.make_button("取消", Color("#4a3a4f"), 14, 14)
	_piece_cancel_btn.name = "PieceCancel"
	_piece_cancel_btn.pressed.connect(_close_piece_chooser)
	btns.add_child(_piece_cancel_btn)
	_piece_confirm_btn = GameTheme.make_button("确认放置", Color("#3d6b52"), 14, 14)
	_piece_confirm_btn.name = "PieceConfirm"
	_piece_confirm_btn.pressed.connect(_on_piece_confirm_pressed)
	btns.add_child(_piece_confirm_btn)
	add_child(_piece_overlay)


func _build_bag_overlay() -> void:
	_bag_overlay = Control.new()
	_bag_overlay.name = "BagOverlay"
	_bag_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bag_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.022, 0.036, 0.80)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bag_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bag_overlay.add_child(center)
	var panel := GameTheme.make_panel(PANEL_BG, 8)
	panel.custom_minimum_size = Vector2(960, 580)
	panel.add_theme_constant_override("margin_left", 22)
	panel.add_theme_constant_override("margin_right", 22)
	panel.add_theme_constant_override("margin_top", 16)
	panel.add_theme_constant_override("margin_bottom", 16)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var title := GameTheme.label("背包与装备", 22, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_bag_close_btn = GameTheme.make_button("关闭", Color("#6a2a2a"), 13, 12)
	_bag_close_btn.name = "BagClose"
	_bag_close_btn.pressed.connect(func(): _bag_overlay.visible = false)
	head.add_child(_bag_close_btn)
	_bag_resource_lbl = GameTheme.label("", 13, CYAN)
	col.add_child(_bag_resource_lbl)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	col.add_child(body)
	# 左：已装备 5 槽。
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(430, 0)
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 6)
	body.add_child(left)
	left.add_child(GameTheme.label("已装备（5 槽）", 15, GOLD))
	var equip_scroll := ScrollContainer.new()
	equip_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	equip_scroll.custom_minimum_size = Vector2(430, 420)
	equip_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(equip_scroll)
	_bag_equip_list = VBoxContainer.new()
	_bag_equip_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_equip_list.add_theme_constant_override("separation", 6)
	equip_scroll.add_child(_bag_equip_list)
	# 右：背包。
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	body.add_child(right)
	right.add_child(GameTheme.label("背包", 15, GOLD))
	var bag_scroll := ScrollContainer.new()
	bag_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_scroll.custom_minimum_size = Vector2(430, 420)
	bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(bag_scroll)
	_bag_backpack_list = VBoxContainer.new()
	_bag_backpack_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_backpack_list.add_theme_constant_override("separation", 6)
	bag_scroll.add_child(_bag_backpack_list)
	var foot := GameTheme.label("洗练只随机子词条（主词条与副词条不变）。武器/副武器限本职业，其余装备通用。", 12, DIM)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(foot)
	add_child(_bag_overlay)
	_bag_overlay.visible = false


func _build_refine_overlay() -> void:
	_refine_overlay = Control.new()
	_refine_overlay.name = "RefineOverlay"
	_refine_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_refine_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.022, 0.036, 0.84)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_refine_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_refine_overlay.add_child(center)
	var panel := GameTheme.make_panel(PANEL_BG, 8)
	panel.custom_minimum_size = Vector2(760, 0)
	panel.add_theme_constant_override("margin_left", 24)
	panel.add_theme_constant_override("margin_right", 24)
	panel.add_theme_constant_override("margin_top", 18)
	panel.add_theme_constant_override("margin_bottom", 18)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	_refine_title = GameTheme.label("洗练结果", 24, GOLD)
	_refine_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_refine_title)
	var sub := GameTheme.label("主词条与副词条保持不变，仅子词条重新随机。本次已消耗 1 次免费洗练，请选择保留哪一份：", 13, DIM)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(sub)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	col.add_child(row)
	for side in ["old", "new"]:
		var box_panel := PanelContainer.new()
		box_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box_style := StyleBoxFlat.new()
		box_style.bg_color = Color(0.055, 0.090, 0.128, 0.95)
		box_style.border_color = Color(0.45, 0.52, 0.62, 0.55) if side == "old" else Color(0.94, 0.76, 0.32, 0.75)
		box_style.set_border_width_all(1)
		box_style.set_corner_radius_all(6)
		box_style.content_margin_left = 14
		box_style.content_margin_right = 14
		box_style.content_margin_top = 10
		box_style.content_margin_bottom = 10
		box_panel.add_theme_stylebox_override("panel", box_style)
		row.add_child(box_panel)
		var col2 := VBoxContainer.new()
		col2.add_theme_constant_override("separation", 6)
		box_panel.add_child(col2)
		var head := GameTheme.label("原词条" if side == "old" else "新词条", 17,
			Color("#aeb9c6") if side == "old" else GOLD)
		col2.add_child(head)
		var list := VBoxContainer.new()
		list.add_theme_constant_override("separation", 5)
		list.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col2.add_child(list)
		if side == "old":
			_refine_old_box = list
		else:
			_refine_new_box = list
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(actions)
	var discard := GameTheme.make_button("放弃，保留原词条", Color("#4a3a4f"), 14, 20)
	discard.name = "RefineDiscard"
	discard.pressed.connect(_on_refine_decision.bind(false))
	actions.add_child(discard)
	var keep := GameTheme.make_button("保留新词条", Color("#3f6b52"), 14, 20)
	keep.name = "RefineKeep"
	keep.pressed.connect(_on_refine_decision.bind(true))
	actions.add_child(keep)
	add_child(_refine_overlay)
	_refine_overlay.visible = false


func _fill_refine_subs(box: VBoxContainer, item: Dictionary, color: Color) -> void:
	_clear_list(box)
	var subs: Array = item.get("subs", [])
	if subs.is_empty():
		box.add_child(GameTheme.label("（无子词条）", 13, DIM))
		return
	var idx := 0
	for s in subs:
		idx += 1
		if not (s is Dictionary):
			continue
		var stat := String((s as Dictionary).get("stat", ""))
		var val := float((s as Dictionary).get("value", 0.0))
		box.add_child(GameTheme.label("子词条 %d｜%s" % [idx, D.stat_value_text(stat, val)], 14, color))


func _show_refine_overlay() -> void:
	if sim.refine_preview.is_empty():
		_refine_overlay.visible = false
		return
	var old_item: Dictionary = sim.refine_preview.get("old", {})
	var new_item: Dictionary = sim.refine_preview.get("new", {})
	_refine_title.text = "洗练结果 · [%s] %s" % [String(new_item.get("rarity_name", "白")), String(new_item.get("name", "装备"))]
	_fill_refine_subs(_refine_old_box, old_item, Color("#aeb9c6"))
	_fill_refine_subs(_refine_new_box, new_item, Color("#f0e2b4"))
	_refine_overlay.visible = true
	_refine_overlay.move_to_front()


func _on_refine_decision(keep_new: bool) -> void:
	if sim.confirm_refine(keep_new):
		_refine_overlay.visible = false
		_rebuild_bag()
		queue_redraw()


func _build_warehouse_overlay() -> void:
	_warehouse_overlay = Control.new()
	_warehouse_overlay.name = "WarehouseOverlay"
	_warehouse_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_warehouse_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.022, 0.036, 0.80)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_warehouse_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_warehouse_overlay.add_child(center)
	var panel := GameTheme.make_panel(PANEL_BG, 8)
	panel.custom_minimum_size = Vector2(840, 560)
	panel.add_theme_constant_override("margin_left", 22)
	panel.add_theme_constant_override("margin_right", 22)
	panel.add_theme_constant_override("margin_top", 18)
	panel.add_theme_constant_override("margin_bottom", 18)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var title := GameTheme.label("仓库", 22, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_warehouse_close_btn = GameTheme.make_button("关闭", Color("#3d4f6e"), 13, 12)
	_warehouse_close_btn.name = "WarehouseClose"
	_warehouse_close_btn.pressed.connect(func(): _warehouse_overlay.visible = false)
	head.add_child(_warehouse_close_btn)
	_warehouse_info = GameTheme.label("", 13, CYAN)
	col.add_child(_warehouse_info)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(790, 430)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_warehouse_list = VBoxContainer.new()
	_warehouse_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_warehouse_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_warehouse_list)
	var foot := GameTheme.label("通关或主动离开残卷时，本局装备（已装备 + 背包）会全部存入仓库并跨局保留；阵亡则不会存入。", 12, DIM)
	foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(foot)
	add_child(_warehouse_overlay)
	_warehouse_overlay.visible = false


func _layout_controls() -> void:
	for overlay in [_class_overlay, _reward_overlay, _relic_overlay, _plan_overlay, _leave_overlay, _result_overlay, _piece_overlay, _bag_overlay, _warehouse_overlay]:
		if overlay != null:
			(overlay as Control).set_anchors_preset(Control.PRESET_FULL_RECT)
	var sx := size.x - SIDE_W
	_side_title.position = Vector2(sx + 8, 10)
	var bw := 82.0
	_btn_bag.position = Vector2(sx + 8, 44)
	_btn_bag.size = Vector2(bw, 34)
	_btn_warehouse.position = Vector2(sx + 8 + bw + 6, 44)
	_btn_warehouse.size = Vector2(bw, 34)
	_btn_restart.position = Vector2(sx + 8 + (bw + 6) * 2, 44)
	_btn_restart.size = Vector2(SIDE_W - 16 - (bw + 6) * 2, 34)
	_recalc_board()
	if _piece_overlay != null and _piece_overlay.visible:
		_layout_piece_chooser()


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
	var presets: Dictionary = store.load_skill_presets()
	var preset: Dictionary = presets.get(cid, {})
	var loadout: Array = store.take_loadout(cid)
	var initial: Dictionary = {}
	for item in loadout:
		if not (item is Dictionary):
			continue
		var slot := String((item as Dictionary).get("slot", ""))
		if slot != "" and D.EQUIP_SLOTS.has(slot):
			initial[slot] = item
	sim.start_run(cid, initial, preset)
	_saved_result_state = ""
	_warehouse_items = store.load_items()
	_floaters.clear()
	_flashes.clear()
	_close_all_overlays()
	_show_class_overlay(false)
	_last_state = ""
	_last_wave = -1
	_last_class = ""
	_last_free_refines = -1
	_sync_controls()
	queue_redraw()


func _close_all_overlays() -> void:
	for overlay in [_reward_overlay, _relic_overlay, _plan_overlay, _leave_overlay, _result_overlay, _piece_overlay, _bag_overlay, _refine_overlay, _warehouse_overlay]:
		if overlay != null:
			(overlay as Control).visible = false
	_chooser_slot = -1


func _on_restart_pressed() -> void:
	sim.reset()
	_saved_result_state = ""
	_floaters.clear()
	_flashes.clear()
	_close_all_overlays()
	_show_class_overlay(true)
	_sync_controls()
	queue_redraw()


func _open_plan_overlay(cid: String) -> void:
	var cls := D.class_by_id(cid)
	if cls.is_empty():
		return
	_plan_class_id = String(cls.get("id", "triangle"))
	_plan_skills = D.default_skills_for(_plan_class_id)
	_plan_passives = D.default_passives_for(_plan_class_id)
	_plan_skill_btns.clear()
	_plan_passive_btns.clear()
	_clear_list(_plan_skill_box)
	_clear_list(_plan_passive_box)
	_plan_title.text = "选择战技与秘法 · %s" % String(cls.get("name", ""))
	for sk in D.skills_of(_plan_class_id):
		var sid := String(sk.get("id", ""))
		var btn := GameTheme.make_button("", Color("#31465e"), 13, 10)
		btn.name = "PlanSkill_" + sid
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.custom_minimum_size = Vector2(0, 70)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.toggle_mode = true
		btn.button_pressed = _plan_skills.has(sid)
		btn.text = "%s（冷却 %.1f 秒）\n%s" % [String(sk.get("name", sid)), float(sk.get("cd", 5.0)), String(sk.get("desc", ""))]
		btn.toggled.connect(_on_plan_skill_toggled.bind(sid))
		_plan_skill_box.add_child(btn)
		_plan_skill_btns[sid] = btn
	for ps in D.passives_of(_plan_class_id):
		var pid := String(ps.get("id", ""))
		var btn2 := GameTheme.make_button("", Color("#2f3f4f"), 13, 10)
		btn2.name = "PlanPassive_" + pid
		btn2.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn2.custom_minimum_size = Vector2(0, 58)
		btn2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn2.toggle_mode = true
		btn2.button_pressed = _plan_passives.has(pid)
		btn2.text = "%s\n%s" % [String(ps.get("name", pid)), String(ps.get("desc", ""))]
		btn2.toggled.connect(_on_plan_passive_toggled.bind(pid))
		_plan_passive_box.add_child(btn2)
		_plan_passive_btns[pid] = btn2
	_refresh_plan_buttons()
	_show_class_overlay(false)
	_plan_overlay.visible = true
	_plan_overlay.move_to_front()


func _refresh_plan_buttons() -> void:
	for sid in _plan_skill_btns.keys():
		var btn: Button = _plan_skill_btns[sid]
		var on := _plan_skills.has(sid)
		btn.disabled = (not on) and _plan_skills.size() >= D.MAX_ACTIVE_SKILLS
		btn.self_modulate = Color(1.0, 0.94, 0.74) if on else Color(0.78, 0.85, 0.93)
		btn.button_pressed = on
	for pid in _plan_passive_btns.keys():
		var btn2: Button = _plan_passive_btns[pid]
		var on2 := _plan_passives.has(pid)
		btn2.disabled = (not on2) and _plan_passives.size() >= D.MAX_PASSIVES
		btn2.self_modulate = Color(0.82, 1.0, 0.94) if on2 else Color(0.78, 0.85, 0.93)
		btn2.button_pressed = on2


func _on_plan_skill_toggled(pressed: bool, sid: String) -> void:
	if pressed:
		if not _plan_skills.has(sid):
			if _plan_skills.size() >= D.MAX_ACTIVE_SKILLS:
				if _plan_skill_btns.has(sid):
					(_plan_skill_btns[sid] as Button).set_pressed_no_signal(false)
				_refresh_plan_buttons()
				return
			_plan_skills.append(sid)
	elif _plan_skills.has(sid):
		if _plan_skills.size() <= 1:
			if _plan_skill_btns.has(sid):
				(_plan_skill_btns[sid] as Button).set_pressed_no_signal(true)
			return
		_plan_skills.erase(sid)
	_refresh_plan_buttons()


func _on_plan_passive_toggled(pressed: bool, pid: String) -> void:
	if pressed:
		if not _plan_passives.has(pid):
			if _plan_passives.size() >= D.MAX_PASSIVES:
				if _plan_passive_btns.has(pid):
					(_plan_passive_btns[pid] as Button).set_pressed_no_signal(false)
				_refresh_plan_buttons()
				return
			_plan_passives.append(pid)
	elif _plan_passives.has(pid):
		_plan_passives.erase(pid)
	_refresh_plan_buttons()


func _on_plan_cancel_pressed() -> void:
	_plan_overlay.visible = false
	_show_class_overlay(true)


func _on_plan_start_pressed() -> void:
	if _plan_class_id == "":
		return
	var presets: Dictionary = store.load_skill_presets()
	var cur: Dictionary = (presets.get(_plan_class_id, {}) as Dictionary).duplicate(true)
	var slots: Array = (cur.get("slots", []) as Array).duplicate(true)
	while slots.size() < STORE.PRESET_SLOT_COUNT:
		slots.append({
			"skills": D.default_skills_for(_plan_class_id),
			"passives": D.default_passives_for(_plan_class_id),
		})
	var active := clampi(int(cur.get("active_slot", 0)), 0, slots.size() - 1)
	slots[active] = {"skills": _plan_skills.duplicate(), "passives": _plan_passives.duplicate()}
	cur["slots"] = slots
	cur["active_slot"] = active
	cur["skills"] = _plan_skills.duplicate()
	cur["passives"] = _plan_passives.duplicate()
	presets[_plan_class_id] = cur
	store.save_skill_presets(presets)
	_plan_overlay.visible = false
	_start_class(_plan_class_id)



func _on_bag_pressed() -> void:
	if _bag_overlay == null:
		return
	_rebuild_bag()
	_bag_overlay.visible = true
	_bag_overlay.move_to_front()


func _on_warehouse_pressed() -> void:
	_refresh_warehouse()
	_warehouse_overlay.visible = true
	_warehouse_overlay.move_to_front()


func _on_continue_pressed() -> void:
	if sim.continue_run():
		_leave_overlay.visible = false
		_sync_controls()
		queue_redraw()


func _on_leave_pressed() -> void:
	if not sim.leave_run():
		return
	_leave_overlay.visible = false
	_show_result_overlay()


func _on_result_again() -> void:
	if String(sim.get("class_id")) != "":
		_start_class(String(sim.get("class_id")))


func _on_result_switch() -> void:
	_on_restart_pressed()


func _on_reward_choice(index: int) -> void:
	if sim.choose_reward(index):
		_reward_overlay.visible = false
		_sync_controls()
		# state 已变为 leave_choice，让 _sync_state_ui 立即处理。
		_last_state = ""
		_sync_state_ui()
		queue_redraw()


func _on_relic_choice(index: int) -> void:
	if sim.choose_relic(index) == "":
		return
	_relic_overlay.visible = false
	_sync_controls()
	_last_state = ""
	_sync_state_ui()
	queue_redraw()


func _show_relic_overlay() -> void:
	for c in _relic_list.get_children():
		_relic_list.remove_child(c)
		c.queue_free()
	_relic_title.text = "第 %d 波清空！选择一枚古遗物" % int(sim.wave)
	var names: Array = []
	for rid in sim.relics:
		var rel := D.relic_by_id(String(rid))
		if not rel.is_empty():
			names.append(String(rel.get("name", rid)))
	_relic_sub.text = "本局已有：%s ｜ 碎片：%d" % ["、".join(names) if not names.is_empty() else "无", _stored_shards]
	for i in sim.relic_options.size():
		_relic_list.add_child(_make_relic_card(i))
	_relic_overlay.visible = true
	_relic_overlay.move_to_front()


func _make_relic_card(index: int) -> PanelContainer:
	var rid := String(sim.relic_options[index])
	var relic := D.relic_by_id(rid)
	var rinfo := D.relic_rarity_info(relic)
	var rar_color := Color(String(rinfo.get("color", "c8d2de")))
	var panel := GameTheme.make_panel(Color(0.06, 0.10, 0.14, 0.96), 6)
	panel.custom_minimum_size = Vector2(264, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var edge := StyleBoxFlat.new()
	edge.bg_color = Color(0.06, 0.10, 0.14, 0.96)
	edge.border_color = rar_color
	edge.set_border_width_all(2)
	edge.set_corner_radius_all(6)
	edge.content_margin_left = 14
	edge.content_margin_right = 14
	edge.content_margin_top = 12
	edge.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", edge)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	var title := GameTheme.label("[%s] %s" % [String(rinfo.get("name", "普通")), String(relic.get("name", "?"))], 18, rar_color)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)
	col.add_child(GameTheme.label("古遗物", 11, DIM))
	var desc := GameTheme.label(String(relic.get("desc", "")), 13, TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(0, 86)
	col.add_child(desc)
	var own := sim.has_relic(rid)
	col.add_child(GameTheme.label("已拥有 · 重复获得转碎片 +%d" % int(relic.get("shard", 10)) if own else "重复获得转碎片 +%d" % int(relic.get("shard", 10)),
		12, GOLD if own else DIM))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var pick := GameTheme.make_button("选择遗物", Color("#3f6b52"), 14, 14)
	pick.name = "RelicPick_%d" % index
	pick.pressed.connect(_on_relic_choice.bind(index))
	col.add_child(pick)
	return panel


func _process(delta: float) -> void:
	_sync_state_ui()
	if String(sim.state) == "playing":
		sim.tick(delta * _time_scale())
	_drain_events()
	for f in _floaters:
		f["age"] = float(f.get("age", 0.0)) + delta
	_floaters = _floaters.filter(func(f): return float(f.get("age", 0.0)) < float(f.get("life", 0.9)))
	for sf in _flashes:
		sf["age"] = float(sf.get("age", 0.0)) + delta
	_flashes = _flashes.filter(func(f): return float(f.get("age", 0.0)) < float(f.get("life", 0.4)))
	if _bag_overlay != null and _bag_overlay.visible:
		if int(sim.free_refines) != _last_free_refines or String(sim.state) != _last_state:
			pass
	_sync_controls()
	queue_redraw()


func _time_scale() -> float:
	if _piece_overlay != null and _piece_overlay.visible:
		return D.PIECE_SLOW_SCALE
	return 1.0


func _drain_events() -> void:
	for ev in sim.take_events():
		match String(ev.get("type", "")):
			"hit":
				var kind := String(ev.get("kind", ""))
				var color := RED if (kind == "enemy" or kind == "base") else (CYAN if bool(ev.get("skill", false)) else GOLD)
				var txt := "-%d" % int(round(float(ev.get("amount", 1.0))))
				var fsize := 15 if kind != "enemy" else 16
				if kind == "erosion":
					color = Color("#c78cff")
					fsize = 12
				if kind == "base":
					fsize = 15
				elif kind == "enemy" and bool(ev.get("blocked", false)):
					color = CYAN
					txt = "格挡 " + txt if float(ev.get("amount", 0.0)) >= 0.5 else "格挡"
				elif kind != "enemy" and kind != "base":
					if bool(ev.get("blocked", false)):
						txt = "格挡 " + txt
						color = Color("#b8c4d0")
					elif bool(ev.get("crit", false)):
						txt = "会心 " + txt
						color = Color("#ffe08a")
						fsize = 17
				_add_floater(Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0))), txt, color, fsize)
			"skill":
				var p := Vector2(float(ev.get("x", D.HERO_X)), float(ev.get("y", D.HERO_Y)))
				_add_floater(p + Vector2(0, -46), String(ev.get("name", "技能")), Color(String(ev.get("color", "f0c040"))), 17)
				_flashes.append({"x": p.x, "y": p.y, "radius": float(ev.get("radius", 120.0)),
					"color": Color(String(ev.get("color", "f0c040"))), "age": 0.0, "life": 0.42})
			"enemy_skill":
				_add_floater(Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0))), "重击！", Color("#ff5f5f"), 15)
			"shield":
				_add_floater(Vector2(D.HERO_X, D.HERO_Y - 54), "护盾 +%d" % int(ev.get("amount", 0.0)), CYAN, 14)
			"death":
				_add_floater(Vector2(float(ev.get("x", 0.0)), float(ev.get("y", D.LANE_Y))), "击破", GOLD, 13)
			"piece":
				var slots: Array = D.slot_positions()
				var idx := int(ev.get("slot", 0))
				if idx >= 0 and idx < slots.size():
					_add_floater(slots[idx] + Vector2(0, -32), "已放置", CYAN, 12)
			"refine":
				_add_floater(Vector2(D.HERO_X, D.HERO_Y - 60), "洗练完成", CYAN, 13)
			"status":
				var sid := String(ev.get("status", ""))
				var sinfo: Dictionary = D.STATUSES.get(sid, {})
				var applied := bool(ev.get("applied", false))
				var stxt := String(sinfo.get("name", sid)) if applied else "抵抗"
				var scol := Color(String(sinfo.get("color", "ffffff"))) if applied else DIM
				_add_floater(Vector2(float(ev.get("x", 0.0)), float(ev.get("y", 0.0))), stxt, scol, 13)
			"relic":
				var gained := int(ev.get("shards", 0))
				if bool(ev.get("duplicate", false)):
					_stored_shards = store.add_relic_shards(gained)
					_add_floater(Vector2(D.HERO_X, D.HERO_Y - 62), "重复【%s】 +%d 碎片" % [String(ev.get("name", "")), gained], GOLD, 14)
					_refresh_warehouse()
				else:
					_add_floater(Vector2(D.HERO_X, D.HERO_Y - 62), "获得【%s】" % String(ev.get("name", "")), GOLD, 14)
			"extracted":
				_add_floater(Vector2(D.HERO_X, D.HERO_Y - 60), "带出 %d 件装备" % int(ev.get("count", 0)), GOLD, 14)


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
		match st:
			"reward":
				_show_reward_overlay()
			"relic_reward":
				_show_relic_overlay()
			"leave_choice":
				_show_leave_overlay()
			"victory", "extracted", "defeat":
				_show_result_overlay()
			"select":
				_show_class_overlay(true)
		if _bag_overlay != null and _bag_overlay.visible:
			_rebuild_bag()
		if _refine_overlay != null and _refine_overlay.visible and sim.refine_preview.is_empty():
			_refine_overlay.visible = false
		var fr := int(sim.free_refines)
		if fr != _last_free_refines:
			_last_free_refines = fr


func _sync_controls() -> void:
	if _btn_bag != null:
		_btn_bag.disabled = String(sim.state) == "select"
	if _piece_overlay != null and _piece_overlay.visible:
		_piece_confirm_btn.disabled = int(sim.piece_tokens) <= 0


func _show_class_overlay(show_it: bool) -> void:
	_class_overlay.visible = show_it
	if show_it:
		_class_overlay.move_to_front()


func _show_reward_overlay() -> void:
	for c in _reward_list.get_children():
		_reward_list.remove_child(c)
		c.queue_free()
	_reward_title.text = "第 %d 波清空！棋子 +1 · 洗练 +%d —— 选一件装备放入背包" % [int(sim.wave), D.FREE_REFINES_PER_WAVE]
	for i in sim.reward_options.size():
		var item: Dictionary = sim.reward_options[i]
		_reward_list.add_child(_make_item_card(item, i))
	_reward_overlay.visible = true
	_reward_overlay.move_to_front()


func _make_item_card(item: Dictionary, index: int) -> PanelContainer:
	var rar_color := Color(String(item.get("color", "e8eef5")))
	var panel := GameTheme.make_panel(Color(0.06, 0.10, 0.14, 0.96), 6)
	panel.custom_minimum_size = Vector2(292, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var edge := StyleBoxFlat.new()
	edge.bg_color = Color(0.06, 0.10, 0.14, 0.96)
	edge.border_color = rar_color
	edge.set_border_width_all(2)
	edge.set_corner_radius_all(6)
	edge.content_margin_left = 14
	edge.content_margin_right = 14
	edge.content_margin_top = 12
	edge.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", edge)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	panel.add_child(col)
	var title := GameTheme.label("[%s] %s" % [String(item.get("rarity_name", "白")), String(item.get("name", "?"))], 17, rar_color)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)
	var cls_txt := "通用"
	if String(item.get("class_id", "")) != "":
		cls_txt = D.class_name_of(String(item.get("class_id", "")))
	col.add_child(GameTheme.label("%s · %s" % [String(item.get("slot_name", "")), cls_txt], 12, DIM))
	var main: Dictionary = item.get("main", {})
	col.add_child(GameTheme.label("主词条：" + D.stat_value_text(String(main.get("stat", "")), float(main.get("value", 0.0))), 14, TEXT))
	var sub: Dictionary = item.get("sub", {})
	col.add_child(GameTheme.label("副词条：" + D.stat_value_text(String(sub.get("stat", "")), float(sub.get("value", 0.0))), 13, Color("#b8c8da")))
	for s in item.get("subs", []):
		col.add_child(GameTheme.label("子词条：" + D.stat_value_text(String(s.get("stat", "")), float(s.get("value", 0.0))), 13, Color("#b8c8da")))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var pick := GameTheme.make_button("选择这件", Color("#3f6b52"), 14, 16)
	pick.pressed.connect(_on_reward_choice.bind(index))
	col.add_child(pick)
	return panel


func _show_leave_overlay() -> void:
	if _reward_overlay != null:
		_reward_overlay.visible = false
	if _relic_overlay != null:
		_relic_overlay.visible = false
	var count: int = sim._run_items().size()
	_leave_title.text = "第 %d 波清空！继续还是离开？" % int(sim.wave)
	_leave_info.text = "当前本局共有 %d 件装备（已装备 + 背包）。离开后全部存入仓库；继续则进入第 %d 波。" % [
		count, int(sim.wave) + 1]
	_leave_overlay.visible = true
	_leave_overlay.move_to_front()


func _show_result_overlay() -> void:
	var st := String(sim.state)
	var win := st == "victory"
	var left := st == "extracted"
	if (win or left) and _saved_result_state != st:
		_saved_result_state = st
		if not sim.extracted_items.is_empty():
			_warehouse_items = store.add_items(sim.extracted_items)
			_refresh_warehouse()
	if win:
		_result_title.text = "残卷通关"
		_result_title.add_theme_color_override("font_color", GOLD)
		_result_info.text = "到达第 %d / %d 波 · 击破 %d · 造成伤害 %d\n带出装备 %d 件，已存入仓库。" % [
			int(sim.wave), D.MAX_WAVE, int(sim.total_kills), int(round(sim.total_damage)),
			int(sim.extracted_items.size())]
	elif left:
		_result_title.text = "已离开残卷"
		_result_title.add_theme_color_override("font_color", CYAN)
		_result_info.text = "到达第 %d / %d 波 · 击破 %d · 造成伤害 %d\n带出装备 %d 件，已存入仓库。" % [
			int(sim.wave), D.MAX_WAVE, int(sim.total_kills), int(round(sim.total_damage)),
			int(sim.extracted_items.size())]
	else:
		_result_title.text = "英雄倒下了"
		_result_title.add_theme_color_override("font_color", Color("#e07b2f"))
		_result_info.text = "到达第 %d / %d 波 · 击破 %d · 造成伤害 %d\n本局 %d 件装备全部丢失。" % [
			int(sim.wave), D.MAX_WAVE, int(sim.total_kills), int(round(sim.total_damage)),
			int(sim.lost_items.size())]
	if _leave_overlay != null:
		_leave_overlay.visible = false
	if _relic_overlay != null:
		_relic_overlay.visible = false
	_result_overlay.visible = true
	_result_overlay.move_to_front()


func _make_item_row(item: Dictionary, mode: String, key) -> PanelContainer:
	var rar_color := Color(String(item.get("color", "e8eef5")))
	var panel := GameTheme.make_panel(Color(0.06, 0.10, 0.14, 0.92), 5)
	var edge := StyleBoxFlat.new()
	edge.bg_color = Color(0.06, 0.10, 0.14, 0.92)
	edge.border_color = rar_color
	edge.set_border_width_all(1)
	edge.set_corner_radius_all(5)
	edge.content_margin_left = 10
	edge.content_margin_right = 10
	edge.content_margin_top = 6
	edge.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", edge)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)
	var top := HBoxContainer.new()
	col.add_child(top)
	var title := GameTheme.label("[%s] %s" % [String(item.get("rarity_name", "白")), String(item.get("name", "?"))], 15, rar_color)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(title)
	var cls_txt := "通用"
	if String(item.get("class_id", "")) != "":
		cls_txt = D.class_name_of(String(item.get("class_id", "")))
	top.add_child(GameTheme.label("%s · %s" % [String(item.get("slot_name", "")), cls_txt], 11, DIM))
	for line_i in range(1, D.item_lines(item).size()):
		var line_txt := String(D.item_lines(item)[line_i])
		col.add_child(GameTheme.label(line_txt, 12, Color("#b8c8da")))
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 6)
	col.add_child(btns)
	if mode == "equip":
		var un := GameTheme.make_button("卸下", Color("#4a3a4f"), 12, 6)
		un.name = "Unequip_" + String(key)
		un.pressed.connect(_on_unequip_pressed.bind(String(key)))
		btns.add_child(un)
		var rf := GameTheme.make_button("洗练", Color("#2f5a6b"), 12, 6)
		rf.name = "Refine_" + String(key)
		rf.disabled = int(sim.free_refines) <= 0
		rf.pressed.connect(_on_refine_pressed.bind("equip", key))
		btns.add_child(rf)
	elif mode == "backpack":
		var eq := GameTheme.make_button("装备", Color("#3f6b52"), 12, 6)
		eq.name = "Equip_" + str(key)
		eq.disabled = not D.is_compatible(item, String(sim.class_id))
		eq.pressed.connect(_on_equip_pressed.bind(int(key)))
		btns.add_child(eq)
		var rf2 := GameTheme.make_button("洗练", Color("#2f5a6b"), 12, 6)
		rf2.name = "RefineBag_" + str(key)
		rf2.disabled = int(sim.free_refines) <= 0
		rf2.pressed.connect(_on_refine_pressed.bind("backpack", key))
		btns.add_child(rf2)
	elif mode == "warehouse":
		var drop := GameTheme.make_button("丢弃", Color("#5a2f2f"), 12, 6)
		drop.name = "Drop_" + str(key)
		drop.pressed.connect(_on_warehouse_drop.bind(int(key)))
		btns.add_child(drop)
	return panel


func _clear_list(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _rebuild_bag() -> void:
	if _bag_equip_list == null:
		return
	_clear_list(_bag_equip_list)
	_clear_list(_bag_backpack_list)
	_bag_resource_lbl.text = "免费洗练次数：%d（每清一波 +%d） · 背包 %d 件 · 本局装备合计 %d 件 · 遗物碎片 %d" % [
		int(sim.free_refines), D.FREE_REFINES_PER_WAVE, sim.backpack.size(), sim._run_items().size(), _stored_shards]
	if String(sim.class_id) == "":
		_bag_equip_list.add_child(GameTheme.label("尚未选择英雄。", 13, DIM))
	else:
		for slot in D.EQUIP_SLOTS:
			var item: Dictionary = sim.equipment.get(slot, {})
			if item.is_empty():
				_bag_equip_list.add_child(GameTheme.label("%s：空" % String(D.EQUIP_SLOT_NAMES.get(slot, slot)), 12, DIM))
			else:
				_bag_equip_list.add_child(_make_item_row(item, "equip", slot))
	if sim.backpack.is_empty():
		_bag_backpack_list.add_child(GameTheme.label("背包是空的。", 13, DIM))
	else:
		for i in sim.backpack.size():
			var it: Dictionary = sim.backpack[i]
			_bag_backpack_list.add_child(_make_item_row(it, "backpack", i))


func _refresh_warehouse() -> void:
	_warehouse_items = store.load_items()
	if _warehouse_list == null:
		return
	_clear_list(_warehouse_list)
	_warehouse_info.text = "仓库中共有 %d 件装备（跨局保留） · 古遗物碎片：%d" % [_warehouse_items.size(), _stored_shards]
	if _warehouse_items.is_empty():
		_warehouse_list.add_child(GameTheme.label("仓库里还没有装备。通关或主动离开残卷时带出的装备会自动存进来。", 13, DIM))
	else:
		for i in _warehouse_items.size():
			var it: Dictionary = _warehouse_items[i]
			_warehouse_list.add_child(_make_item_row(it, "warehouse", i))


func _on_unequip_pressed(slot: String) -> void:
	if sim.unequip_slot(slot):
		_rebuild_bag()
		_last_state = ""
		_sync_state_ui()
		queue_redraw()


func _on_equip_pressed(index: int) -> void:
	if sim.equip_from_backpack(index):
		_rebuild_bag()
		queue_redraw()


func _on_refine_pressed(source: String, key) -> void:
	if sim.preview_refine(source, key):
		_show_refine_overlay()


func _on_warehouse_drop(index: int) -> void:
	if index < 0 or index >= _warehouse_items.size():
		return
	var uid := String((_warehouse_items[index] as Dictionary).get("uid", ""))
	if uid != "" and store.remove_uid(uid):
		_refresh_warehouse()
	elif uid == "":
		_warehouse_items.remove_at(index)
		store.save_items(_warehouse_items)
		_refresh_warehouse()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var idx := _slot_at((event as InputEventMouseMotion).position)
		if idx != _hover_slot:
			_hover_slot = idx
			queue_redraw()
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and String(sim.state) == "playing":
			var idx2 := _slot_at(mb.position)
			if idx2 >= 0:
				_on_slot_clicked(idx2)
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


func _on_slot_clicked(idx: int) -> void:
	if String(sim.pieces[idx]) != "":
		_add_floater(D.slot_positions()[idx] + Vector2(0, -30), "这里已有棋子", DIM, 12)
		return
	if int(sim.piece_tokens) <= 0:
		_add_floater(D.slot_positions()[idx] + Vector2(0, -30), "没有棋子了", RED, 12)
		return
	_open_piece_chooser(idx)


func _open_piece_chooser(idx: int) -> void:
	_chooser_slot = idx
	_chooser_kind = "soldier"
	_piece_title.text = "放置棋子到 %d 号格" % (idx + 1)
	_preview_piece("soldier")
	_piece_overlay.visible = true
	_piece_overlay.move_to_front()
	_layout_piece_chooser()
	queue_redraw()


func _layout_piece_chooser() -> void:
	if _piece_panel == null or _chooser_slot < 0:
		return
	_piece_panel.reset_size()
	_piece_panel.size = _piece_panel.get_combined_minimum_size()
	var slots: Array = D.slot_positions()
	if _chooser_slot >= slots.size():
		return
	var p := _world_to_screen(slots[_chooser_slot])
	var ps := _piece_panel.size
	var x := clampf(p.x - ps.x * 0.5, 8.0, maxf(8.0, size.x - SIDE_W - ps.x - 8.0))
	var y := p.y - ps.y - 16.0
	if y < TOP_H + 4.0:
		y = p.y + 40.0
	_piece_panel.position = Vector2(x, y)


func _preview_piece(kind: String) -> void:
	if not D.PIECE_TYPES.has(kind):
		return
	_chooser_kind = kind
	var info: Dictionary = D.PIECE_TYPES[kind]
	var counts: Dictionary = sim.piece_buff_counts()
	for k in _piece_choice_buttons.keys():
		var btn: Button = _piece_choice_buttons[k]
		var nm := String(D.PIECE_TYPES[k].get("name", k))
		btn.text = ("● " if k == kind else "　") + nm
	if kind == "soldier":
		var n := int(counts.get("soldier", 0))
		_piece_preview_lbl.text = "【%s】\n%s\n当前已放置 %d 枚 → 英雄伤害 +%d%%" % [
			String(info.get("name", "小兵棋子")), String(info.get("desc", "")),
			n, int(round(D.SOLDIER_BUFF_DMG * 100.0 * n))]
	else:
		var m := int(counts.get("horse", 0))
		_piece_preview_lbl.text = "【%s】\n%s\n当前已放置 %d 枚 → 技能急速 +%d%%" % [
			String(info.get("name", "马棋子")), String(info.get("desc", "")),
			m, int(round(D.HORSE_BUFF_HASTE * m))]
	_piece_confirm_btn.disabled = int(sim.piece_tokens) <= 0


func _on_piece_confirm_pressed() -> void:
	if _chooser_slot < 0:
		return
	if sim.place_piece(_chooser_slot, _chooser_kind):
		_close_piece_chooser()
		_sync_controls()
		queue_redraw()
	else:
		_preview_piece(_chooser_kind)


func _close_piece_chooser() -> void:
	if _piece_overlay != null:
		_piece_overlay.visible = false
	_chooser_slot = -1
	queue_redraw()


func _world_to_screen(world_pos: Vector2) -> Vector2:
	return _board_origin + world_pos * _board_scale


func _draw() -> void:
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
	var cy := _world_to_screen(Vector2(0, D.LANE_Y)).y
	var x := lane_x0 + 12.0
	while x < lane_x1 - 12.0:
		draw_line(Vector2(x, cy), Vector2(minf(x + 22.0, lane_x1 - 12.0), cy), LANE_LINE, 2.0)
		x += 40.0
	# 出怪口。
	var sx := _world_to_screen(Vector2(D.LANE_LEFT - 18.0, D.LANE_Y))
	draw_arc(sx, 26.0 * s, -PI * 0.5, PI * 0.5, 18, Color(0.9, 0.35, 0.3, 0.7), 2.0)
	draw_string(_font, Vector2(lane_x0 + 6.0, lane_rect.position.y - 8.0), "出怪口", HORIZONTAL_ALIGNMENT_LEFT, 80.0, 12, Color(0.9, 0.55, 0.5, 0.8))

	# 棋子格（全局增益，不再绘制影响范围）。
	var slots: Array = D.slot_positions()
	var hero_screen := _world_to_screen(Vector2(D.HERO_X, D.HERO_Y))
	for i in slots.size():
		var p := _world_to_screen(slots[i])
		var half := D.SLOT_HALF * s
		var rect := Rect2(p.x - half, p.y - half, half * 2.0, half * 2.0)
		var kind := String(sim.pieces[i])
		var hovered := i == _hover_slot and String(sim.state) == "playing"
		if kind == "":
			draw_rect(rect, SLOT_BG, true)
			draw_rect(rect, GOLD if hovered else SLOT_EDGE, false, 2.0 if hovered else 1.0)
			draw_string(_font, Vector2(p.x - 5.0, p.y + 6.0), "+", HORIZONTAL_ALIGNMENT_LEFT, 20.0, 16, Color(0.62, 0.74, 0.84, 0.45))
		else:
			var pc := Color(String(D.PIECE_TYPES[kind].get("color", "f0c040")))
			draw_rect(rect, Color(pc.r * 0.25, pc.g * 0.25, pc.b * 0.25, 0.95), true)
			draw_rect(rect, pc if hovered else Color(pc.r, pc.g, pc.b, 0.75), false, 2.0 if hovered else 1.5)
			draw_string(_font, Vector2(p.x - 10.0, p.y + 8.0), String(D.PIECE_TYPES[kind].get("short", "棋")),
				HORIZONTAL_ALIGNMENT_LEFT, 24.0, 22, pc.lightened(0.35))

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
		var tags: Array = e.get("statuses", [])
		var tag_y := pos.y + radius + 14.0
		for ti in tags.size():
			var stag := String((tags[ti] as Dictionary).get("id", ""))
			var tinfo: Dictionary = D.STATUSES.get(stag, {})
			if tinfo.is_empty():
				continue
			var tcol := Color(String(tinfo.get("color", "ffffff")))
			draw_string(_font, Vector2(pos.x - 14.0 + ti * 14.0, tag_y), String(tinfo.get("short", "?")),
				HORIZONTAL_ALIGNMENT_LEFT, 16.0, 11, tcol)

	# 英雄。
	if not sim.hero_class.is_empty():
		var hcol := Color(String(sim.hero_class.get("color", "e07b2f")))
		var hr := D.HERO_RADIUS * s
		draw_arc(hero_screen, hr + 8.0 * s, 0.0, TAU, 40, Color(hcol.r, hcol.g, hcol.b, 0.25), 2.0)
		_draw_shape(hero_screen, hr, String(sim.hero_class.get("shape", "triangle")), hcol)
		var hbw := 84.0 * s
		var hby := hero_screen.y - hr - 20.0 * s
		var hratio := clampf(float(sim.hp) / maxf(1.0, float(sim.max_hp)), 0.0, 1.0)
		draw_rect(Rect2(hero_screen.x - hbw * 0.5, hby, hbw, 6.0), Color(0.04, 0.05, 0.07, 0.95), true)
		draw_rect(Rect2(hero_screen.x - hbw * 0.5, hby, hbw * hratio, 6.0), Color("#4fd08a"), true)
		if float(sim.shield) > 0.0:
			var sratio := clampf(float(sim.shield) / maxf(1.0, float(sim.max_hp)), 0.0, 1.0)
			draw_rect(Rect2(hero_screen.x - hbw * 0.5, hby + 7.0, hbw * sratio, 3.0), Color("#8fd3e8"), true)
		var ready_count := 0
		var min_left := 999.0
		for i in sim.active_skills.size():
			var left_cd := float(sim.skill_cds[i]) if i < sim.skill_cds.size() else 0.0
			if left_cd <= 0.01:
				ready_count += 1
			else:
				min_left = minf(min_left, left_cd)
		var skill_txt := "战技就绪×%d" % ready_count if ready_count > 0 else "战技 %.1fs" % min_left
		draw_string(_font, Vector2(hero_screen.x - 42.0, hby - 8.0), skill_txt, HORIZONTAL_ALIGNMENT_LEFT, 120.0, 12,
			CYAN if ready_count > 0 else Color(0.62, 0.74, 0.84, 0.8))
		var hero_label := "%s · 阻挡%d" % [String(sim.hero_class.get("short", "")), int(sim.stats().get("block", 1))]
		draw_string(_font, Vector2(hero_screen.x - 42.0, hero_screen.y + hr + 16.0), hero_label,
			HORIZONTAL_ALIGNMENT_LEFT, 120.0, 12, hcol.lightened(0.35))
		if not sim.hero_statuses.is_empty():
			var htags: Array = sim.hero_statuses
			for hi in htags.size():
				var hid := String((htags[hi] as Dictionary).get("id", ""))
				var hinfo: Dictionary = D.STATUSES.get(hid, {})
				if hinfo.is_empty():
					continue
				var hcol2 := Color(String(hinfo.get("color", "ffffff")))
				draw_string(_font, Vector2(hero_screen.x - 44.0 + hi * 46.0, hero_screen.y + hr + 30.0),
					"%s %.1f" % [String(hinfo.get("short", "?")), float((htags[hi] as Dictionary).get("time", 0.0))],
					HORIZONTAL_ALIGNMENT_LEFT, 46.0, 10, hcol2)

	# 基地：未被阻挡的小怪会绕过英雄攻击它。
	if float(sim.base_max_hp) > 0.0:
		var base_screen := _world_to_screen(Vector2(D.BASE_X, D.LANE_Y))
		var base_col := Color("#c9a35a")
		_draw_shape(base_screen, D.BASE_RADIUS * s, "square", base_col)
		_draw_shape(base_screen, D.BASE_RADIUS * 0.48 * s, "diamond", base_col.darkened(0.25))
		var bbw := 88.0 * s
		var bby := base_screen.y - D.BASE_RADIUS * s - 18.0 * s
		var bratio := clampf(float(sim.base_hp) / maxf(1.0, float(sim.base_max_hp)), 0.0, 1.0)
		draw_rect(Rect2(base_screen.x - bbw * 0.5, bby, bbw, 6.0), Color(0.04, 0.05, 0.07, 0.95), true)
		draw_rect(Rect2(base_screen.x - bbw * 0.5, bby, bbw * bratio, 6.0), Color("#e0b45a"), true)
		draw_string(_font, Vector2(base_screen.x - 36.0, bby - 7.0), "基地 %d" % int(round(float(sim.base_hp))),
			HORIZONTAL_ALIGNMENT_LEFT, 100.0, 11, base_col.lightened(0.2))
		draw_string(_font, Vector2(base_screen.x - 18.0, base_screen.y + D.BASE_RADIUS * s + 14.0), "基地",
			HORIZONTAL_ALIGNMENT_LEFT, 60.0, 11, base_col.lightened(0.15))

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
	var base_txt := "基地 %d / %d" % [int(round(float(sim.base_hp))), int(round(float(sim.base_max_hp)))]
	var token_txt := "棋子 ×%d" % int(sim.piece_tokens)
	var refine_txt := "洗练 ×%d" % int(sim.free_refines)
	var hint := "点空格放棋子(减速90%)·兵增伤/马加速(全局)"
	draw_string(_font, Vector2(8.0, 21.0), wave_txt, HORIZONTAL_ALIGNMENT_LEFT, 120.0, 16, GOLD)
	draw_string(_font, Vector2(118.0, 21.0), "剩余 %d" % remain, HORIZONTAL_ALIGNMENT_LEFT, 72.0, 12, DIM)
	draw_string(_font, Vector2(196.0, 21.0), hp_txt, HORIZONTAL_ALIGNMENT_LEFT, 130.0, 12, TEXT)
	draw_string(_font, Vector2(326.0, 21.0), base_txt, HORIZONTAL_ALIGNMENT_LEFT, 130.0, 12, Color("#e0b45a"))
	draw_string(_font, Vector2(458.0, 21.0), token_txt, HORIZONTAL_ALIGNMENT_LEFT, 80.0, 12, CYAN)
	draw_string(_font, Vector2(538.0, 21.0), refine_txt, HORIZONTAL_ALIGNMENT_LEFT, 80.0, 12, Color("#c7a9ff"))
	draw_string(_font, Vector2(622.0, 21.0), hint, HORIZONTAL_ALIGNMENT_LEFT, maxf(120.0, size.x - SIDE_W - 636.0), 10, DIM)


func _draw_sidebar() -> void:
	var sx := size.x - SIDE_W
	draw_rect(Rect2(sx, 0, SIDE_W, size.y), Color(0.040, 0.068, 0.098, 0.92), true)
	draw_rect(Rect2(sx, 0, 1.0, size.y), Color(0.62, 0.74, 0.84, 0.22), true)
	var x := sx + 10.0
	var w := SIDE_W - 20.0
	var y := 102.0
	if sim.hero_class.is_empty():
		draw_string(_font, Vector2(x, y + 10.0), "选择英雄后开始战斗。", HORIZONTAL_ALIGNMENT_LEFT, w, 13, DIM)
		return
	var st: Dictionary = sim.stats()
	var cls: Dictionary = sim.hero_class
	var hcol := Color(String(cls.get("color", "f0c040")))
	draw_string(_font, Vector2(x, y), "%s · %s" % [String(cls.get("name", "")), String(cls.get("role", ""))],
		HORIZONTAL_ALIGNMENT_LEFT, w, 18, hcol.lightened(0.15))
	y += 21.0
	draw_string(_font, Vector2(x, y), "属性", HORIZONTAL_ALIGNMENT_LEFT, w, 12, GOLD)
	y += 7.0
	draw_line(Vector2(x, y), Vector2(x + w, y), Color(0.62, 0.74, 0.84, 0.18), 1.0)
	y += 16.0
	var defense := float(st.get("def", 0.0))
	var dr := defense / (defense + 100.0) * 100.0
	_draw_kv(x, y, w, "攻击力", "%d" % int(round(float(st.get("atk", 0.0)))), TEXT)
	y += 17.0
	_draw_kv(x, y, w, "攻速", "%.2f 秒 · +%.1f%%" % [float(st.get("atk_interval", 1.0)), float(st.get("atkspd_pct", 0.0))], Color("#b8c8da"))
	y += 17.0
	_draw_kv(x, y, w, "防御", "%d（减伤 %.1f%%）" % [int(round(defense)), dr], TEXT)
	y += 17.0
	_draw_kv(x, y, w, "生命", "%d / %d" % [int(round(float(sim.hp))), int(round(float(sim.max_hp)))], TEXT)
	y += 17.0
	_draw_kv(x, y, w, "自回血", "%.1f / 秒" % float(st.get("regen", 0.0)), TEXT)
	y += 17.0
	_draw_kv(x, y, w, "阻挡值", "%d" % int(st.get("block", 1)) + "   兵/马 %d/%d" % [int(st.get("soldiers", 0)), int(st.get("horses", 0))], Color("#e0b45a"))
	y += 17.0
	_draw_kv(x, y, w, "会心", "率 %.1f%% / 伤 %.0f%%" % [float(st.get("crit_rate", 0.0)), float(st.get("crit_dmg", 150.0))], Color("#ffe08a"))
	y += 17.0
	_draw_kv(x, y, w, "格挡", "率 %.1f%% / 减 %.0f%%" % [float(st.get("block_rate", 0.0)), float(st.get("block_resist", 0.0))], Color("#9fd8ff"))
	y += 17.0
	_draw_kv(x, y, w, "精准", "%.1f%%" % float(st.get("accuracy", 0.0)), Color("#b8f0e0"))
	y += 17.0
	_draw_kv(x, y, w, "效果", "命中 %.0f%% / 抵抗 %.0f%%" % [float(st.get("effect_hit", 0.0)), float(st.get("effect_resist", 0.0))], Color("#f0b8e0"))
	y += 17.0
	_draw_kv(x, y, w, "精通", "物 %d / 元 %d" % [int(round(float(st.get("phys_mastery", 0.0)))), int(round(float(st.get("elem_mastery", 0.0))))], Color("#ffcf9e"))
	y += 17.0
	_draw_kv(x, y, w, "抵抗", "物 %d / 元 %d" % [int(round(float(st.get("phys_resist", 0.0)))), int(round(float(st.get("elem_resist", 0.0))))], Color("#c7b4ff"))
	y += 17.0
	draw_line(Vector2(x, y), Vector2(x + w, y), Color(0.62, 0.74, 0.84, 0.18), 1.0)
	y += 13.0
	draw_string(_font, Vector2(x, y), "战技（自动施放）", HORIZONTAL_ALIGNMENT_LEFT, w, 12, GOLD)
	y += 15.0
	for i in sim.active_skills.size():
		var sk := D.skill_by_id(String(sim.class_id), String(sim.active_skills[i]))
		if sk.is_empty():
			continue
		var left_cd := float(sim.skill_cds[i]) if i < sim.skill_cds.size() else 0.0
		var cd_txt := "就绪" if left_cd <= 0.01 else "%.1fs" % left_cd
		_draw_kv(x, y, w, "· " + String(sk.get("name", "")), cd_txt, CYAN if left_cd <= 0.01 else Color(0.62, 0.74, 0.84, 0.85))
		y += 15.0
	if sim.active_passives.is_empty():
		draw_string(_font, Vector2(x, y), "· 无秘法", HORIZONTAL_ALIGNMENT_LEFT, w, 10, DIM)
		y += 13.0
	else:
		draw_string(_font, Vector2(x, y), "秘法（被动）", HORIZONTAL_ALIGNMENT_LEFT, w, 12, CYAN)
		y += 14.0
		for pid in sim.active_passives:
			var ps := D.passive_by_id(String(sim.class_id), String(pid))
			if ps.is_empty():
				continue
			y = _draw_wrapped("· %s：%s" % [String(ps.get("name", "")), String(ps.get("desc", ""))],
				x, y, w, 10, Color("#b8c8da"), 12.0)
		y += 3.0
	draw_line(Vector2(x, y), Vector2(x + w, y), Color(0.62, 0.74, 0.84, 0.18), 1.0)
	y += 13.0
	draw_string(_font, Vector2(x, y), "装备（5 槽 · 详情看背包）", HORIZONTAL_ALIGNMENT_LEFT, w, 12, GOLD)
	y += 14.0
	var short_slot := {"weapon": "主", "offhand": "副", "armor": "防", "helmet": "头", "boots": "鞋"}
	var equip_w := (w - 8.0) * 0.5
	for i in D.EQUIP_SLOTS.size():
		var slot := String(D.EQUIP_SLOTS[i])
		var item: Dictionary = sim.equipment.get(slot, {})
		var cx := x + float(i % 2) * (equip_w + 8.0)
		var cy := y + float(i / 2) * 14.0
		var prefix := String(short_slot.get(slot, slot))
		if item.is_empty():
			draw_string(_font, Vector2(cx, cy), "%s：空" % prefix, HORIZONTAL_ALIGNMENT_LEFT, equip_w, 10, DIM)
		else:
			var color := Color(String(item.get("color", "e8eef5")))
			draw_string(_font, Vector2(cx, cy), "%s：[%s] %s" % [prefix, String(item.get("rarity_name", "白")), String(item.get("name", "?"))],
				HORIZONTAL_ALIGNMENT_LEFT, equip_w, 10, color)
	var bottom_y := size.y - 50.0
	draw_line(Vector2(x, bottom_y - 12.0), Vector2(x + w, bottom_y - 12.0), Color(0.62, 0.74, 0.84, 0.18), 1.0)
	draw_string(_font, Vector2(x, bottom_y), "棋子 %d · 洗练 %d · 背包 %d 件 · 碎片 %d" % [
		int(sim.piece_tokens), int(sim.free_refines), sim.backpack.size(), _stored_shards], HORIZONTAL_ALIGNMENT_LEFT, w, 11, CYAN)
	draw_string(_font, Vector2(x, bottom_y + 16.0), "击破 %d · 总伤害 %d · 1 码 = 1 像素" % [
		int(sim.total_kills), int(round(sim.total_damage))], HORIZONTAL_ALIGNMENT_LEFT, w, 10, Color(0.5, 0.58, 0.66, 0.9))


func _draw_kv(x: float, y: float, w: float, label_text: String, value_text: String, value_color: Color) -> void:
	draw_string(_font, Vector2(x, y), label_text, HORIZONTAL_ALIGNMENT_LEFT, w * 0.45, 11, DIM)
	draw_string(_font, Vector2(x + w * 0.38, y), value_text, HORIZONTAL_ALIGNMENT_RIGHT, w * 0.62, 12, value_color)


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
	_sync_controls()
	if to_reward:
		sim._wave_spawned = sim._wave_total
		sim.enemies.clear()
		sim.tick(0.01)
	_last_state = ""
	_sync_state_ui()
	queue_redraw()


func debug_demo_items() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var cid := String(sim.class_id)
	sim.equipment["weapon"] = D.make_item("weapon", 2, rng, cid)
	sim.equipment["armor"] = D.make_item("armor", 1, rng, "")
	sim.equipment["helmet"] = D.make_item("helmet", 0, rng, "")
	sim.backpack.append(D.make_item("offhand", 3, rng, cid))
	sim.backpack.append(D.make_item("boots", 1, rng, ""))
	_rebuild_bag()
	queue_redraw()


func debug_open_chooser(slot_idx: int = 2) -> void:
	if String(sim.state) != "playing":
		_start_class("triangle")
		sim.piece_tokens = maxi(1, int(sim.piece_tokens))
	if slot_idx < 0 or slot_idx >= sim.pieces.size():
		slot_idx = 2
	if String(sim.pieces[slot_idx]) != "":
		sim.pieces[slot_idx] = ""
		sim.piece_tokens += 1
	_open_piece_chooser(slot_idx)


func debug_open_bag() -> void:
	_rebuild_bag()
	_bag_overlay.visible = true
	_bag_overlay.move_to_front()


func debug_open_warehouse() -> void:
	_refresh_warehouse()
	_warehouse_overlay.visible = true
	_warehouse_overlay.move_to_front()


func debug_open_refine() -> void:
	if sim.equipment.get("weapon", {}).is_empty():
		debug_demo_items()
	if int(sim.free_refines) <= 0:
		sim.free_refines = 1
	_rebuild_bag()
	_bag_overlay.visible = true
	_bag_overlay.move_to_front()
	_on_refine_pressed("equip", "weapon")


func debug_seed_warehouse() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var cid := String(sim.class_id) if String(sim.class_id) != "" else "triangle"
	store.add_items([
		D.make_item("weapon", 2, rng, cid),
		D.make_item("armor", 1, rng, ""),
		D.make_item("boots", 3, rng, ""),
	])
	_refresh_warehouse()
	_warehouse_overlay.visible = true
	_warehouse_overlay.move_to_front()


func debug_to_leave() -> void:
	debug_start("triangle", true, true)
	if String(sim.state) == "reward":
		sim.choose_reward(0)
	if String(sim.state) == "relic_reward":
		sim.choose_relic(0)
	if _reward_overlay != null:
		_reward_overlay.visible = false
	_last_state = ""
	_sync_state_ui()
	queue_redraw()


func debug_to_relic() -> void:
	debug_start("triangle", true, true)
	if String(sim.state) == "reward":
		sim.choose_reward(0)
	if _reward_overlay != null:
		_reward_overlay.visible = false
	_last_state = ""
	_sync_state_ui()
	queue_redraw()


func debug_open_plan(cid: String = "triangle") -> void:
	_open_plan_overlay(cid)


func debug_seed_shards(amount: int = 60) -> void:
	_stored_shards = store.add_relic_shards(amount)
	_refresh_warehouse()
	queue_redraw()
