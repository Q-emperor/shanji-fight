extends Control
class_name RoguelikeLobby

## 山鸡往事·残卷的大厅：布局与主页一致（左列菜单 + 右侧悬停预览 + 右下主按钮），
## 背景由 main_menu 的视频背景透出；仓库 / 技能预设 / 强化子页由 main_menu 打开。

signal start_requested
signal open_stash
signal open_skills
signal open_upgrade
signal open_breakthrough
signal return_requested
signal quit_requested

const D := preload("res://scripts/roguelike/roguelike_data.gd")
const STORE := preload("res://scripts/roguelike/roguelike_store.gd")

const LEFT_FRAC := 0.30901699437494745
const MENU_HOVER_SCALE := 1.12
const GOLD := Color("#f0c040")
const CYAN := Color("#8fd3e8")
const TEXT := Color("#f2f5f9")
const TEXT_DIM := Color("#9a9ab0")
const LINE := Color(0.80, 0.86, 0.92, 0.22)

const MENU_ITEMS := [
	{"key": "start", "title": "开始残卷", "en": "START RUN", "icon": "grand",
		"desc": "选择英雄进入残卷。仓库里配置的出阵装备与保存的技能预设会自动带入本局。"},
	{"key": "skills", "title": "技能预设", "en": "SKILL PRESETS", "icon": "skill",
		"desc": "为每个职业预先挑选战技与秘法，开局自动生效。"},
	{"key": "upgrade", "title": "强化", "en": "UPGRADE", "icon": "upgrade",
		"desc": "消耗残卷碎片强化仓库里的装备，提升主词条数值。"},
	{"key": "breakthrough", "title": "破局者", "en": "BREAKTHROUGH", "icon": "upgrade",
		"desc": "用残片提升破局者等级，获得基础属性成长；不同职业吃到的倍率不同。"},
	{"key": "stash", "title": "仓库", "en": "STASH", "icon": "chest",
		"desc": "查看跨局保留的装备，并为各职业配置出阵的 5 件装备。"},
]

var store = STORE.new()
var _menu_buttons: Dictionary = {}
var _preview: Control
var _preview_icon: LobbyIcon
var _preview_desc: Label
var _preview_tween: Tween
var _summary_lbl: Label
var _enter_btn: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_left()
	_build_preview()
	_build_enter_button()
	_build_return_button()
	_refresh_summary()
	queue_redraw()


func _build_left() -> void:
	var margin := MarginContainer.new()
	margin.anchor_left = 0.0
	margin.anchor_right = LEFT_FRAC
	margin.anchor_top = 0.0
	margin.anchor_bottom = 1.0
	margin.offset_right = 0.0
	margin.add_theme_constant_override("margin_left", 46)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 26)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	margin.add_child(col)

	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation", 16)
	col.add_child(brand)
	var brand_icon := LobbyIcon.new()
	brand_icon.custom_minimum_size = Vector2(64, 64)
	brand_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_icon.setup("grand", GOLD)
	brand.add_child(brand_icon)
	var brand_col := VBoxContainer.new()
	brand_col.alignment = BoxContainer.ALIGNMENT_CENTER
	brand_col.add_theme_constant_override("separation", 2)
	brand_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.add_child(brand_col)
	var title := Label.new()
	title.name = "RogueLobbyTitle"
	title.text = "山鸡往事·残卷"
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", TEXT)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand_col.add_child(title)
	var en := Label.new()
	en.text = "ROGUELIKE  ·  CHRONICLE"
	en.add_theme_font_size_override("font_size", 11)
	en.add_theme_color_override("font_color", TEXT_DIM)
	en.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand_col.add_child(en)

	col.add_child(_spacer(10))
	_summary_lbl = Label.new()
	_summary_lbl.name = "RogueLobbySummary"
	_summary_lbl.text = ""
	_summary_lbl.add_theme_font_size_override("font_size", 13)
	_summary_lbl.add_theme_color_override("font_color", Color(0.72, 0.86, 0.92, 0.9))
	_summary_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_summary_lbl)
	col.add_child(_hline(18, 18))

	for item in MENU_ITEMS:
		var key := String(item.get("key", ""))
		col.add_child(_menu_row(key, item))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	var tips := Label.new()
	tips.text = "Tips: 与主页一致，仓库与预设跨局保留；局内阵亡则本局装备全部丢失。"
	tips.add_theme_font_size_override("font_size", 14)
	tips.add_theme_color_override("font_color", Color(0.82, 0.88, 0.93, 0.85))
	tips.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(tips)
	col.add_child(_spacer(8))

	var hint := Label.new()
	hint.text = "ENTER 开始残卷  ·  1 技能预设  2 强化  3 破局者  4 仓库"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.72, 0.79, 0.86, 0.65))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(hint)

	var quit_btn := _ghost_button("退出游戏", func(): quit_requested.emit())
	quit_btn.name = "RogueLobbyQuit"
	quit_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	quit_btn.custom_minimum_size = Vector2(120, 34)
	col.add_child(_spacer(10))
	col.add_child(quit_btn)


func _menu_row(kind: String, item: Dictionary) -> Button:
	var btn := Button.new()
	btn.name = "RogueMenu_" + kind
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 74)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var empty := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty)
	btn.add_theme_stylebox_override("hover", empty)
	btn.add_theme_stylebox_override("pressed", empty)
	GameTheme.attach_click_fx(btn)
	btn.pressed.connect(func():
		Sfx.play("keypress")
		_on_menu_pressed(kind))

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 4.0
	row.offset_right = 14.0
	row.add_theme_constant_override("separation", 16)
	btn.add_child(row)
	btn.set_meta("row", row)
	btn.set_meta("kind", kind)
	_menu_buttons[kind] = btn
	btn.mouse_entered.connect(func(): _on_hover_in(btn, kind))
	btn.mouse_exited.connect(func(): _on_hover_out(btn))

	var icon := LobbyIcon.new()
	icon.setup(String(item.get("icon", "grand")), Color(0.86, 0.90, 0.95))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.alignment = BoxContainer.ALIGNMENT_CENTER
	text_col.add_theme_constant_override("separation", 1)
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text_col)
	var t := Label.new()
	t.text = String(item.get("title", ""))
	t.add_theme_font_size_override("font_size", 23)
	t.add_theme_color_override("font_color", TEXT)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(t)
	var e := Label.new()
	e.text = String(item.get("en", ""))
	e.add_theme_font_size_override("font_size", 11)
	e.add_theme_color_override("font_color", TEXT_DIM)
	e.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(e)

	var arrow := Label.new()
	arrow.text = "›"
	arrow.add_theme_font_size_override("font_size", 24)
	arrow.add_theme_color_override("font_color", Color(0.8, 0.86, 0.92, 0.7))
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(arrow)

	var line := ColorRect.new()
	line.color = LINE
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.anchor_left = 0.0
	line.anchor_right = 1.0
	line.anchor_top = 1.0
	line.anchor_bottom = 1.0
	line.offset_top = -1.0
	btn.add_child(line)
	return btn


func _build_preview() -> void:
	_preview = Control.new()
	_preview.name = "RogueLobbyPreview"
	_preview.anchor_left = LEFT_FRAC
	_preview.anchor_right = 1.0
	_preview.anchor_top = 0.08
	_preview.anchor_bottom = 0.88
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.modulate.a = 0.0
	_preview.visible = false
	add_child(_preview)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.add_child(center)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 18)
	box.custom_minimum_size = Vector2(460, 0)
	center.add_child(box)
	_preview_icon = LobbyIcon.new()
	_preview_icon.stroke_width = 6.8
	_preview_icon.custom_minimum_size = Vector2(380, 380)
	_preview_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_preview_icon.setup("grand", Color(0.93, 0.96, 1.0, 0.95))
	box.add_child(_preview_icon)
	_preview_desc = Label.new()
	_preview_desc.text = ""
	_preview_desc.add_theme_font_size_override("font_size", 21)
	_preview_desc.add_theme_color_override("font_color", Color(0.93, 0.96, 1.0, 0.88))
	_preview_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview_desc.custom_minimum_size = Vector2(460, 0)
	_preview_desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_preview_desc)


func _build_enter_button() -> void:
	_enter_btn = Button.new()
	_enter_btn.name = "RogueLobbyStart"
	_enter_btn.text = "开始残卷  ▶"
	_enter_btn.add_theme_font_size_override("font_size", 20)
	_enter_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_enter_btn.offset_left = -300.0
	_enter_btn.offset_top = -92.0
	_enter_btn.offset_right = -36.0
	_enter_btn.offset_bottom = -34.0
	var normal := _flat_box(Color(0.10, 0.20, 0.27, 0.92), GOLD, 1)
	var hover := _flat_box(Color(0.14, 0.27, 0.35, 0.98), GOLD.lightened(0.1), 1)
	var pressed := _flat_box(Color(0.07, 0.15, 0.21, 0.98), GOLD, 1)
	_enter_btn.add_theme_stylebox_override("normal", normal)
	_enter_btn.add_theme_stylebox_override("hover", hover)
	_enter_btn.add_theme_stylebox_override("pressed", pressed)
	_enter_btn.add_theme_color_override("font_color", GOLD)
	_enter_btn.add_theme_color_override("font_hover_color", Color("#fff3c4"))
	_enter_btn.add_theme_color_override("font_pressed_color", GOLD)
	_enter_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	GameTheme.attach_click_fx(_enter_btn)
	_enter_btn.pressed.connect(func():
		Sfx.play("keypress")
		start_requested.emit())
	add_child(_enter_btn)


func _build_return_button() -> void:
	var btn := _ghost_button("‹ 返回纸上谈兵", func(): return_requested.emit())
	btn.name = "RogueLobbyReturnPaper"
	btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btn.offset_left = -232.0
	btn.offset_top = 24.0
	btn.offset_right = -36.0
	btn.offset_bottom = 62.0
	btn.add_theme_font_size_override("font_size", 14)
	add_child(btn)


func _refresh_summary() -> void:
	if _summary_lbl == null or not is_instance_valid(_summary_lbl):
		return
	var items: Array = store.load_items()
	var shards: int = store.load_relic_shards()
	var presets: Dictionary = store.load_skill_presets()
	var loadout: Dictionary = store.load_loadout()
	var equipped: int = 0
	for cid in loadout.keys():
		var slots: Dictionary = loadout[cid]
		for slot in slots.keys():
			if String(slots[slot]) != "":
				equipped += 1
	var bp: Dictionary = store.load_break_progress()
	var blv := int(bp.get("level", 1))
	_summary_lbl.text = "破局者 %s Lv.%d  ·  仓库 %d 件  ·  出阵 %d  ·  残片 %d  ·  预设 %d/%d" % [
		Profile.player_name, blv, items.size(), equipped, shards, presets.size(), D.CLASSES.size()]


func _on_menu_pressed(key: String) -> void:
	match key:
		"start":
			start_requested.emit()
		"skills":
			open_skills.emit()
		"upgrade":
			open_upgrade.emit()
		"breakthrough":
			open_breakthrough.emit()
		"stash":
			open_stash.emit()


func _on_hover_in(btn: Button, kind: String) -> void:
	var data: Dictionary = {}
	for item in MENU_ITEMS:
		if String(item.get("key", "")) == kind:
			data = item
			break
	if data.is_empty():
		return
	if _preview_icon != null and is_instance_valid(_preview_icon):
		_preview_icon.setup(String(data.get("icon", "grand")), Color(0.93, 0.96, 1.0, 0.95))
	if _preview_desc != null and is_instance_valid(_preview_desc):
		_preview_desc.text = String(data.get("desc", ""))
	_preview.visible = true
	if _preview_tween != null and _preview_tween.is_valid():
		_preview_tween.kill()
	_preview_tween = create_tween()
	_preview_tween.tween_property(_preview, "modulate:a", 1.0, 0.15)
	var row: Control = btn.get_meta("row", false) as Control
	if row == null or not is_instance_valid(row):
		return
	row.pivot_offset = row.size * 0.5
	var old = row.get_meta("_hover_tw", false)
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var tw := row.create_tween()
	row.set_meta("_hover_tw", tw)
	tw.tween_property(row, "scale", Vector2(MENU_HOVER_SCALE, MENU_HOVER_SCALE), 0.15) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _on_hover_out(btn: Button) -> void:
	if _preview != null and is_instance_valid(_preview):
		if _preview_tween != null and _preview_tween.is_valid():
			_preview_tween.kill()
		_preview_tween = create_tween()
		_preview_tween.tween_property(_preview, "modulate:a", 0.0, 0.12)
		_preview_tween.tween_callback(func():
			if is_instance_valid(_preview):
				_preview.visible = false)
	if btn == null or not is_instance_valid(btn):
		return
	var row: Control = btn.get_meta("row", false) as Control
	if row == null or not is_instance_valid(row):
		return
	var old = row.get_meta("_hover_tw", false)
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var tw := row.create_tween()
	row.set_meta("_hover_tw", tw)
	tw.tween_property(row, "scale", Vector2.ONE, 0.14) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not is_visible_in_tree():
		return
	if not event.is_pressed() or event.is_echo():
		return
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			Sfx.play("keypress")
			start_requested.emit()
			accept_event()
		KEY_1:
			Sfx.play("keypress")
			open_skills.emit()
			accept_event()
		KEY_2:
			Sfx.play("keypress")
			open_upgrade.emit()
			accept_event()
		KEY_3:
			Sfx.play("keypress")
			open_stash.emit()
			accept_event()


func _flat_box(bg: Color, border: Color, width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _ghost_button(text: String, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_size_override("font_size", 13)
	btn.add_theme_color_override("font_color", Color(0.82, 0.86, 0.9))
	btn.add_theme_color_override("font_hover_color", Color("#fff3c4"))
	var normal := _flat_box(Color(0.08, 0.12, 0.17, 0.7), Color(0.4, 0.45, 0.5, 0.45), 1)
	var hover := _flat_box(Color(0.12, 0.18, 0.24, 0.9), Color(0.6, 0.66, 0.72, 0.65), 1)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	GameTheme.attach_click_fx(btn)
	btn.pressed.connect(func():
		Sfx.play("keypress")
		on_press.call())
	return btn


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _hline(top: float, bottom: float) -> Control:
	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_top", int(top))
	m.add_theme_constant_override("margin_bottom", int(bottom))
	var line := ColorRect.new()
	line.color = LINE
	line.custom_minimum_size = Vector2(0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(line)
	return m
