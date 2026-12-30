extends VBoxContainer
class_name SettingsHub

## 设置总入口（方案 A「分栏页签」）：
## 左侧四类目录（外观与牌面 / 对局 / 声音 / 数据与回放），右侧只摆当前这一类；
## 底部固定「恢复默认 / 完成」，不用在一列长页里上下翻找。所有改动仍走 Settings
## 单例即时生效并落盘；底部与左栏同时给出「已自动保存」的反馈。

signal closed

const TAB_APPEARANCE := 0
const TAB_GAMEPLAY := 1
const TAB_AUDIO := 2
const TAB_DATA := 3

const W := 1120.0
const H := 632.0
const RAIL_W := 190.0
const F_TITLE := 26
const F_PAGE := 22
const F_BODY := 15
const F_SMALL := 12
const F_TINY := 11

const TABS := [
	{"key": "appearance", "title": "外观与牌面", "en": "APPEARANCE"},
	{"key": "gameplay", "title": "对局", "en": "GAMEPLAY"},
	{"key": "audio", "title": "声音", "en": "AUDIO"},
	{"key": "data", "title": "数据与回放", "en": "DATA & REPLAY"},
]

const TABLE_HINTS := {
	"felt": "深青 · 沉稳",
	"slate": "雾蓝 · 清冷",
	"track": "暖棕 · 怀旧",
	"ink": "墨绿 · 安静",
}
const CARD_HINTS := {
	"cream": "温润 · 清晰",
	"celadon": "清透 · 青绿",
	"aged": "古朴 · 暖黄",
}

const GOLD_SOFT := Color("#f4e7c0")
const CYAN_SOFT := Color("#8fd3e8")
const SAVE_GREEN := Color("#7fd3a8")
const LINE_COLOR := Color(1, 1, 1, 0.08)
const CARD_BG := Color("#0c1727")
const CARD_BORDER := Color(1, 1, 1, 0.10)
const CHECK_ON_TEX := preload("res://assets/ui/settings_check_on.png")
const CHECK_OFF_TEX := preload("res://assets/ui/settings_check_off.png")

const PREVIEW_H := 180.0
## 预览用的三张样牌：一类一张，够看出纸色与墨色换没换。
const SAMPLES := [
	{"card_id": 1, "suit": CardData.Suit.SPADES, "number": 7,
			"card_type": CardData.CardType.BASIC, "kind": CardData.BasicKind.ATTACK, "name": "肘"},
	{"card_id": 2, "suit": CardData.Suit.HEARTS, "number": 3,
			"card_type": CardData.CardType.STRATAGEM, "kind": CardData.StratagemKind.DUEL, "name": "垫脚"},
	{"card_id": 3, "suit": CardData.Suit.CLUBS, "number": 5,
			"card_type": CardData.CardType.EQUIPMENT, "name": "青龙偃月刀", "attack_range": 3},
]

var _overlay: Control
var _tabs: Array[Button] = []
var _tab_title_labels: Array[Label] = []
var _tab_en_labels: Array[Label] = []
var _tab_bars: Array[ColorRect] = []
var _pages: Array[Control] = []
var _current := TAB_APPEARANCE

var _table_buttons := {}
var _card_buttons := {}
var _preview: Control
var _preview_surface: TableSurface
var _preview_cards: Array[Control] = []
var _current_table_label: Label
var _current_card_label: Label

var _prompt_buttons := {}
var _novice_check: CheckBox
var _hide_log_check: CheckBox
var _replay_buttons := {}
var _replay_summary: Label

var _sfx_check: CheckBox
var _sfx_play_slider: HSlider
var _sfx_play_value: Label
var _sfx_ui_slider: HSlider
var _sfx_ui_value: Label
var _music_check: CheckBox
var _music_slider: HSlider
var _music_value: Label
var _music_source: Label

var _saved_hint: Label


## 铺一层遮罩把面板摆在正中；重复调用会铺出独立的一层，调用方自己挡一下。
## tab 可指定打开时默认落在哪一类（默认「外观与牌面」）。
static func popup(host: Control, tab := TAB_APPEARANCE) -> SettingsHub:
	var overlay := ColorRect.new()
	overlay.name = "SettingsHubOverlay"
	overlay.color = Color(0.015, 0.025, 0.045, 0.80)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var shell := GameTheme.make_panel(Color("#101c2e"), 10)
	var shell_style := shell.get_theme_stylebox("panel") as StyleBoxFlat
	if shell_style != null:
		shell_style = shell_style.duplicate() as StyleBoxFlat
		shell_style.border_color = Color(GameTheme.GOLD, 0.52)
		shell_style.set_border_width_all(1)
		shell_style.content_margin_left = 12
		shell_style.content_margin_right = 12
		shell_style.content_margin_top = 10
		shell_style.content_margin_bottom = 10
		shell.add_theme_stylebox_override("panel", shell_style)
	center.add_child(shell)

	var panel := SettingsHub.new()
	panel.name = "SettingsHub"
	panel._overlay = overlay
	shell.add_child(panel)
	panel.show_tab(tab)
	return panel


func _ready() -> void:
	_build()
	show_tab(_current)
	_sync_from_settings()
	var cfg := get_node_or_null("/root/Settings")
	if cfg != null:
		cfg.connect("settings_changed", _on_setting_changed)


func _on_setting_changed(_key: String) -> void:
	_sync_from_settings()
	if _saved_hint != null:
		_saved_hint.text = "已自动保存 · 刚刚"


## 收遮罩就等于收面板；没有遮罩（被直接挂进场景）时释放自己。
func close() -> void:
	closed.emit()
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	else:
		queue_free()


## 面板开着时 ESC 该收设置，不该顺手把选目标也取消掉。
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Sfx.play("keypress")
		close()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# 外壳：页头 + 左栏目录 + 右侧页面 + 固定页脚
# ---------------------------------------------------------------------------

func _build() -> void:
	custom_minimum_size = Vector2(W, H)
	add_theme_constant_override("separation", 0)
	add_child(_header())
	add_child(_hline())
	add_child(_main())
	add_child(_hline())
	add_child(_footer())


func _header() -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 8)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	margin.add_child(row)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	row.add_child(col)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	col.add_child(title_row)
	var title := GameTheme.label("设置", F_TITLE, GOLD_SOFT)
	title.name = "SettingsTitle"
	title_row.add_child(title)
	var en := GameTheme.label("SETTINGS", 10, GameTheme.TEXT_DIM)
	en.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(en)
	var subtitle := GameTheme.label("外观、对局、声音与数据分开摆；改完即存，不用翻长页。", F_TINY, GameTheme.TEXT_DIM)
	subtitle.name = "SettingsSubtitle"
	subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(subtitle)

	var close_btn := Button.new()
	close_btn.name = "SettingsCloseButton"
	close_btn.text = "×"
	close_btn.tooltip_text = "关闭设置（Esc）"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(36, 34)
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close_btn.add_theme_font_override("font", GameTheme.ui_font())
	close_btn.add_theme_font_size_override("font_size", 20)
	close_btn.add_theme_color_override("font_color", Color.WHITE)
	close_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	close_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.add_theme_stylebox_override("normal", _solid_box(GameTheme.DANGER, GameTheme.DANGER, 5))
	close_btn.add_theme_stylebox_override("hover", _solid_box(GameTheme.DANGER.lightened(0.14), GameTheme.DANGER.lightened(0.2), 5))
	close_btn.add_theme_stylebox_override("pressed", _solid_box(GameTheme.DANGER.darkened(0.15), GameTheme.DANGER, 5))
	close_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	GameTheme.attach_click_fx(close_btn)
	close_btn.pressed.connect(func():
		Sfx.play("keypress")
		close())
	row.add_child(close_btn)
	return margin


func _hline() -> Control:
	var line := ColorRect.new()
	line.color = LINE_COLOR
	line.custom_minimum_size = Vector2(0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


func _main() -> Control:
	var margin := MarginContainer.new()
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 10)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(row)

	row.add_child(_rail())

	var divider := ColorRect.new()
	divider.color = LINE_COLOR
	divider.custom_minimum_size = Vector2(1, 0)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(divider)

	var content := VBoxContainer.new()
	content.name = "SettingsContent"
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 0)
	row.add_child(content)

	_pages.append(_build_appearance_page())
	_pages.append(_build_gameplay_page())
	_pages.append(_build_audio_page())
	_pages.append(_build_data_page())
	for i in _pages.size():
		var page := _pages[i]
		page.name = "SettingsPage_%s" % String(TABS[i]["key"])
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		page.visible = false
		content.add_child(page)
	return margin


func _rail() -> Control:
	var rail := VBoxContainer.new()
	rail.name = "SettingsRail"
	rail.custom_minimum_size = Vector2(RAIL_W, 0)
	rail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail.add_theme_constant_override("separation", 7)

	for i in TABS.size():
		var info: Dictionary = TABS[i]
		var btn := Button.new()
		btn.name = "SettingsTab_%s" % String(info["key"])
		btn.text = ""
		btn.tooltip_text = "切换到「%s」" % String(info["title"])
		btn.set_meta("tab_title", String(info["title"]))
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 56)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		GameTheme.attach_click_fx(btn)
		btn.pressed.connect(_on_tab_pressed.bind(i))
		rail.add_child(btn)

		var row := HBoxContainer.new()
		row.name = "TabRow"
		row.set_anchors_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 9
		row.offset_right = -8
		row.offset_top = 5
		row.offset_bottom = -5
		row.add_theme_constant_override("separation", 9)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(row)

		var bar := ColorRect.new()
		bar.color = GameTheme.GOLD
		bar.custom_minimum_size = Vector2(3, 0)
		bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.visible = false
		row.add_child(bar)

		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(col)
		var title_lbl := GameTheme.label(String(info["title"]), 17, GameTheme.TEXT)
		title_lbl.name = "TabTitle"
		title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(title_lbl)
		var en_lbl := GameTheme.label(String(info["en"]), 9, GameTheme.TEXT_DIM)
		en_lbl.name = "TabEn"
		en_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(en_lbl)

		_tabs.append(btn)
		_tab_bars.append(bar)
		_tab_title_labels.append(title_lbl)
		_tab_en_labels.append(en_lbl)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail.add_child(spacer)

	var saved := HBoxContainer.new()
	saved.add_theme_constant_override("separation", 6)
	saved.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dot := GameTheme.label("●", 9, SAVE_GREEN)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	saved.add_child(dot)
	var saved_lbl := GameTheme.label("所有修改自动保存", 11, Color(GameTheme.TEXT_DIM, 0.9))
	saved.add_child(saved_lbl)
	rail.add_child(saved)
	return rail


func _on_tab_pressed(index: int) -> void:
	Sfx.play("keypress")
	show_tab(index)


func show_tab(index: int) -> void:
	_current = clampi(index, 0, _pages.size() - 1) if _pages.size() > 0 else TAB_APPEARANCE
	for i in _pages.size():
		(_pages[i] as Control).visible = i == _current
	for i in _tabs.size():
		_paint_tab(i, i == _current)


func current_tab() -> int:
	return _current


func _paint_tab(index: int, selected: bool) -> void:
	var btn := _tabs[index]
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#1c3047") if selected else Color(0, 0, 0, 0)
	normal.border_color = GameTheme.GOLD if selected else Color(1, 1, 1, 0)
	normal.set_border_width_all(1 if selected else 0)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 8
	normal.content_margin_right = 8
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#223a55") if selected else Color(1, 1, 1, 0.05)
	hover.border_color = GameTheme.GOLD if selected else Color(GameTheme.ACCENT2, 0.55)
	hover.set_border_width_all(1)
	btn.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = (Color("#1c3047") if selected else Color(0, 0, 0, 0)).darkened(0.12)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	_tab_bars[index].visible = selected
	_tab_title_labels[index].add_theme_color_override("font_color", GameTheme.GOLD if selected else GameTheme.TEXT)
	_tab_en_labels[index].add_theme_color_override("font_color",
			Color("#d6c48e") if selected else Color(GameTheme.TEXT_DIM, 0.8))


# ---------------------------------------------------------------------------
# 通用小件
# ---------------------------------------------------------------------------

func _page_header(title: String, en: String, desc: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	row.add_child(col)
	var title_lbl := GameTheme.label(title, F_PAGE, GOLD_SOFT)
	title_lbl.name = "PageTitle"
	col.add_child(title_lbl)
	var desc_lbl := GameTheme.label(desc, F_TINY, GameTheme.TEXT_DIM)
	desc_lbl.name = "PageDesc"
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(desc_lbl)
	var en_lbl := GameTheme.label(en, 9, GameTheme.TEXT_DIM)
	en_lbl.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(en_lbl)
	return row


func _section_header(title: String, en: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := GameTheme.label("◆", 8, GameTheme.GOLD)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(mark)
	var lbl := GameTheme.label(title, 13, GOLD_SOFT)
	row.add_child(lbl)
	var en_lbl := GameTheme.label(en, 9, GameTheme.TEXT_DIM)
	en_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(en_lbl)
	return row


func _card_panel(radius: int = 6) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _frame_box(CARD_BG, CARD_BORDER, 1, radius, 16, 14, 12, 14))
	return panel


func _frame_box(bg: Color, border: Color, width: int, radius: int,
		left: int = 0, top: int = 0, right: int = 0, bottom: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = left
	sb.content_margin_right = right
	sb.content_margin_top = top
	sb.content_margin_bottom = bottom
	return sb


func _solid_box(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var sb := _frame_box(bg, border, 1, radius, 8, 4, 8, 4)
	return sb


func _thin_rule() -> ColorRect:
	var line := ColorRect.new()
	line.color = LINE_COLOR
	line.custom_minimum_size = Vector2(0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


# ---------------------------------------------------------------------------
# 页 1：外观与牌面
# ---------------------------------------------------------------------------

func _build_appearance_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	page.add_child(_page_header("外观与牌面", "APPEARANCE",
			"选一套顺眼的牌桌与牌面；下方是真实预览，所见即所得。"))

	page.add_child(_section_header("桌面皮肤", "TABLE SKIN"))
	page.add_child(_skin_row("table"))
	page.add_child(_section_header("牌面皮肤", "CARD SKIN"))
	page.add_child(_skin_row("card"))

	var preview_row := HBoxContainer.new()
	preview_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_row.add_theme_constant_override("separation", 12)
	preview_row.add_child(_preview_frame())
	preview_row.add_child(_selection_panel())
	page.add_child(preview_row)
	return page


func _skin_row(kind: String) -> Control:
	var row := HBoxContainer.new()
	row.name = "SettingsSkinRow_%s" % kind
	row.add_theme_constant_override("separation", 8)
	var is_table := kind == "table"
	var ids: Array = Skins.table_ids() if is_table else Skins.card_ids()
	for raw in ids:
		var id := String(raw)
		var btn := Button.new()
		btn.name = "SettingsSkin_%s_%s" % [kind, id]
		btn.text = ""
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 52)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.set_meta("skin_id", id)
		btn.set_meta("skin_kind", kind)
		btn.tooltip_text = ("桌面皮肤：%s" if is_table else "牌面皮肤：%s") % (Skins.table_name(id) if is_table else Skins.card_name(id))
		GameTheme.attach_click_fx(btn)
		btn.pressed.connect(_on_skin_pressed.bind(id, is_table))

		var content := HBoxContainer.new()
		content.name = "SkinContent"
		content.set_anchors_preset(Control.PRESET_FULL_RECT)
		content.offset_left = 9
		content.offset_right = -8
		content.offset_top = 5
		content.offset_bottom = -5
		content.add_theme_constant_override("separation", 8)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(content)

		var swatch := PanelContainer.new()
		swatch.custom_minimum_size = Vector2(28, 36)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var swatch_box := StyleBoxFlat.new()
		swatch_box.set_corner_radius_all(4)
		swatch_box.set_border_width_all(1)
		if is_table:
			var skin: Dictionary = Skins.table(id)
			swatch_box.bg_color = (skin["grad_top"] as Color).lerp(skin["grad_bottom"], 0.45)
			swatch_box.border_color = Color(skin["trim"], 0.75)
			swatch.add_theme_stylebox_override("panel", swatch_box)
		else:
			var card: Dictionary = Skins.card(id)
			swatch_box.bg_color = (card["top"] as Color).lerp(card["bottom"], 0.35)
			swatch_box.border_color = Color(card["back_edge"], 0.9)
			swatch.add_theme_stylebox_override("panel", swatch_box)
			var mini := GameTheme.label("肘", 12, card["ink_dark"])
			mini.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			mini.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			mini.mouse_filter = Control.MOUSE_FILTER_IGNORE
			swatch.add_child(mini)
		content.add_child(swatch)

		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		col.add_theme_constant_override("separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(col)
		var name_lbl := GameTheme.label(Skins.table_name(id) if is_table else Skins.card_name(id), 14, GameTheme.TEXT)
		name_lbl.name = "SkinName"
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(name_lbl)
		var hint_text := String(TABLE_HINTS.get(id, "")) if is_table else String(CARD_HINTS.get(id, ""))
		var hint_lbl := GameTheme.label(hint_text, 10, GameTheme.TEXT_DIM)
		hint_lbl.name = "SkinHint"
		hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(hint_lbl)

		var mark := GameTheme.label("✓", 13, GameTheme.GOLD)
		mark.name = "SkinMark"
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.visible = false
		content.add_child(mark)

		if is_table:
			_table_buttons[id] = btn
		else:
			_card_buttons[id] = btn
		row.add_child(btn)
	return row


func _preview_frame() -> Control:
	var frame := PanelContainer.new()
	frame.name = "SettingsPreviewFrame"
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.custom_minimum_size = Vector2(0, PREVIEW_H)
	frame.add_theme_stylebox_override("panel",
			_frame_box(Color("#0b1524"), Color(GameTheme.GOLD, 0.34), 1, 6, 1, 1, 1, 1))

	_preview = Control.new()
	_preview.name = "SettingsPreview"
	_preview.clip_contents = true
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(_preview)

	_preview_surface = TableSurface.new()
	_preview_surface.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.add_child(_preview_surface)

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 10)
	cards.set_anchors_preset(Control.PRESET_CENTER)
	cards.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cards.grow_vertical = Control.GROW_DIRECTION_BOTH
	cards.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.add_child(cards)
	for sample in SAMPLES:
		var view := CardView.new()
		view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		view.setup(sample, false, true)
		cards.add_child(view)
		_preview_cards.append(view)

	var badge := PanelContainer.new()
	badge.name = "PreviewBadge"
	badge.set_anchors_preset(Control.PRESET_TOP_LEFT)
	badge.position = Vector2(10, 10)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_stylebox_override("panel",
			_frame_box(Color(0.02, 0.04, 0.07, 0.82), Color(GameTheme.GOLD, 0.38), 1, 4, 9, 4, 9, 4))
	var badge_lbl := GameTheme.label("实时预览 · LIVE PREVIEW", 10, Color("#f0d996"))
	badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(badge_lbl)
	_preview.add_child(badge)
	return frame


func _selection_panel() -> Control:
	var panel := PanelContainer.new()
	panel.name = "SettingsSelectionPanel"
	panel.custom_minimum_size = Vector2(196, 0)
	panel.add_theme_stylebox_override("panel",
			_frame_box(CARD_BG, CARD_BORDER, 1, 6, 13, 12, 13, 12))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)

	var cap1 := GameTheme.label("当前桌面", 10, GameTheme.TEXT_DIM)
	col.add_child(cap1)
	_current_table_label = GameTheme.label("", 17, GOLD_SOFT)
	_current_table_label.name = "CurrentTableLabel"
	col.add_child(_current_table_label)
	var gap1 := Control.new()
	gap1.custom_minimum_size = Vector2(0, 4)
	col.add_child(gap1)
	col.add_child(_thin_rule())
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 4)
	col.add_child(gap2)

	var cap2 := GameTheme.label("当前牌面", 10, GameTheme.TEXT_DIM)
	col.add_child(cap2)
	_current_card_label = GameTheme.label("", 17, GOLD_SOFT)
	_current_card_label.name = "CurrentCardLabel"
	col.add_child(_current_card_label)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	var note := GameTheme.label("改动即时保存。\n下次开局仍沿用这套搭配。", 11, GameTheme.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(note)
	return panel


func _on_skin_pressed(id: String, is_table: bool) -> void:
	Sfx.play("keypress")
	if is_table:
		Settings.set_table_skin(id)
	else:
		Settings.set_card_skin(id)
	_sync_from_settings()


func _paint_skin_button(btn: Button, accent: Color, selected: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#162a42") if selected else Color("#0e1b2c")
	normal.border_color = GameTheme.GOLD if selected else Color(accent, 0.48)
	normal.set_border_width_all(2 if selected else 1)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 4
	normal.content_margin_right = 4
	normal.content_margin_top = 2
	normal.content_margin_bottom = 2
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = normal.bg_color.lightened(0.10)
	hover.border_color = GameTheme.GOLD if selected else Color(accent, 0.85)
	btn.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = normal.bg_color.darkened(0.12)
	btn.add_theme_stylebox_override("pressed", pressed)

	var mark := btn.find_child("SkinMark", true, false) as Label
	if mark != null:
		mark.visible = selected


# ---------------------------------------------------------------------------
# 页 2：对局
# ---------------------------------------------------------------------------

func _build_gameplay_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	page.add_child(_page_header("对局", "GAMEPLAY",
			"操作时限与局内提示；改完即生效，不用点保存。"))

	var prompt_panel := _card_panel()
	prompt_panel.name = "SettingsPromptPanel"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	prompt_panel.add_child(col)
	col.add_child(_section_header("操作时限", "TIME LIMIT"))
	var desc := GameTheme.label("轮到自己却迟迟不动时：单机到点自动替你收尾；联机显示的是房主为这一间房定的时长。",
			F_SMALL, GameTheme.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(desc)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for secs in Settings.PROMPT_CHOICES:
		var btn := Button.new()
		btn.name = "SettingsPrompt_%d" % int(secs)
		btn.text = "不限" if int(secs) <= 0 else "%d 秒" % int(secs)
		btn.tooltip_text = "单机到点替你收尾；联机显示的是房主定的那一间房的时长"
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 38)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_override("font", GameTheme.ui_font())
		btn.add_theme_font_size_override("font_size", 14)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		GameTheme.attach_click_fx(btn)
		btn.pressed.connect(_on_prompt_pressed.bind(int(secs)))
		_prompt_buttons[int(secs)] = btn
		row.add_child(btn)
	col.add_child(row)
	page.add_child(prompt_panel)

	var hint_panel := _card_panel()
	hint_panel.name = "SettingsHintPanel"
	var hint_col := VBoxContainer.new()
	hint_col.add_theme_constant_override("separation", 4)
	hint_panel.add_child(hint_col)
	hint_col.add_child(_section_header("对局提示", "IN-GAME HINTS"))
	_novice_check = _check_row(hint_col, "新手提示",
			"打开后对局中显示更详细的阶段说明与操作提示。",
			"打开后对局中显示更详细的阶段说明与操作提示",
			Settings.novice_mode, Settings.set_novice_mode)
	hint_col.add_child(_thin_rule())
	_hide_log_check = _check_row(hint_col, "隐藏日志",
			"打开后对局中不显示日志面板，只留关键结算记录。",
			"打开后对局中不显示游戏日志",
			Settings.hide_log, Settings.set_hide_log)
	page.add_child(hint_panel)

	var footer_note := GameTheme.label("以上设置只影响之后的界面显示与单机对局；不会改动你的存档与已有回放。",
			F_SMALL, GameTheme.TEXT_DIM)
	footer_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(footer_note)
	return page


func _check_row(parent: VBoxContainer, title: String, desc_text: String, tip: String,
		pressed_now: bool, setter: Callable) -> CheckBox:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	parent.add_child(row)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	row.add_child(col)
	var check := CheckBox.new()
	check.text = title
	check.tooltip_text = tip
	_style_checkbox(check)
	check.button_pressed = pressed_now
	check.toggled.connect(func(on: bool): setter.call(on))
	col.add_child(check)
	var desc := GameTheme.label(desc_text, F_SMALL, GameTheme.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(desc)
	return check


## 设置里的复选框统一走金/墨两态图标和亮色标题，避免继承主菜单的暗色字。
func _style_checkbox(check: CheckBox) -> void:
	check.add_theme_icon_override("checked", CHECK_ON_TEX)
	check.add_theme_icon_override("unchecked", CHECK_OFF_TEX)
	check.add_theme_icon_override("checked_disabled", CHECK_ON_TEX)
	check.add_theme_icon_override("unchecked_disabled", CHECK_OFF_TEX)
	check.add_theme_color_override("font_color", GameTheme.TEXT)
	check.add_theme_color_override("font_hover_color", GOLD_SOFT)
	check.add_theme_color_override("font_pressed_color", GOLD_SOFT)
	check.add_theme_color_override("font_focus_color", GameTheme.TEXT)
	check.add_theme_color_override("font_hover_pressed_color", GOLD_SOFT)
	check.add_theme_color_override("font_disabled_color", Color(GameTheme.TEXT_DIM, 0.7))
	check.add_theme_font_size_override("font_size", 15)
	check.add_theme_constant_override("h_separation", 8)
	check.focus_mode = Control.FOCUS_NONE
	check.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _on_prompt_pressed(secs: int) -> void:
	Sfx.play("keypress")
	Settings.set_prompt_seconds(secs)
	_sync_from_settings()


# ---------------------------------------------------------------------------
# 页 3：声音
# ---------------------------------------------------------------------------

func _build_audio_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	page.add_child(_page_header("声音", "AUDIO",
			"对局音、按键音与背景音乐分开调整；拖动即生效，可先试听。"))

	var panel := _card_panel()
	panel.name = "SettingsAudioPanel"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	col.add_child(_section_header("音量", "VOLUME"))

	_sfx_check = CheckBox.new()
	_sfx_check.text = "音效"
	_sfx_check.tooltip_text = "出牌、命中、【肘】语音这类对局音的总开关"
	_sfx_check.custom_minimum_size = Vector2(110, 0)
	_style_checkbox(_sfx_check)
	_sfx_check.toggled.connect(func(on: bool): Settings.set_sfx_enabled(on))
	_sfx_play_slider = _slider(Settings.sfx_play_volume, Settings.set_sfx_play_volume)
	_sfx_play_slider.tooltip_text = "出牌、命中、【肘】语音这类对局音的音量"
	_sfx_play_value = GameTheme.label("", F_SMALL, GameTheme.TEXT_DIM)
	_sfx_play_value.custom_minimum_size = Vector2(42, 0)
	_sfx_play_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	col.add_child(_audio_row(_sfx_check, _sfx_play_slider, _sfx_play_value,
			_preview_btn("man", "听一声【肘】的“man”，试的就是左边这一档音量")))

	var ui_cap := GameTheme.label("按键音", 15, GameTheme.TEXT)
	ui_cap.custom_minimum_size = Vector2(110, 0)
	ui_cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sfx_ui_slider = _slider(Settings.sfx_ui_volume, Settings.set_sfx_ui_volume)
	_sfx_ui_slider.tooltip_text = "点按钮、点牌、操作被驳回时的按键音量"
	_sfx_ui_value = GameTheme.label("", F_SMALL, GameTheme.TEXT_DIM)
	_sfx_ui_value.custom_minimum_size = Vector2(42, 0)
	_sfx_ui_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	col.add_child(_audio_row(ui_cap, _sfx_ui_slider, _sfx_ui_value,
			_preview_btn("keypress", "听一声按键音，试的就是左边这一档音量")))

	col.add_child(_thin_rule())

	_music_check = CheckBox.new()
	_music_check.text = "背景音乐"
	_music_check.tooltip_text = "大厅与对局背景音乐的总开关"
	_music_check.custom_minimum_size = Vector2(110, 0)
	_style_checkbox(_music_check)
	_music_check.toggled.connect(func(on: bool): Settings.set_music_enabled(on))
	_music_slider = _slider(Settings.music_volume, Settings.set_music_volume)
	_music_slider.tooltip_text = "背景音乐的播放音量"
	_music_value = GameTheme.label("", F_SMALL, GameTheme.TEXT_DIM)
	_music_value.custom_minimum_size = Vector2(42, 0)
	_music_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_music_source = GameTheme.label("", F_SMALL, GameTheme.TEXT_DIM)
	_music_source.custom_minimum_size = Vector2(86, 0)
	_music_source.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	col.add_child(_audio_row(_music_check, _music_slider, _music_value, _music_source))

	var note := GameTheme.label("想换成自己的音乐：把 ogg/wav 命名为 menu / battle / last_stand "
			+ "放进 assets/music/ 即可覆盖（last_stand 是牌桌打进绝境时那首）。",
			F_SMALL, GameTheme.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(note)
	page.add_child(panel)
	return page


func _audio_row(caption: Control, slider: HSlider, value_lbl: Label, tail: Control) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size = Vector2(0, 38)
	row.add_child(caption)
	row.add_child(slider)
	row.add_child(value_lbl)
	row.add_child(tail)
	return row


func _slider(initial: float, setter: Callable) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = initial
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(160, 22)
	slider.value_changed.connect(func(v: float): setter.call(v))
	return slider


func _preview_btn(sample: String, tip: String) -> Button:
	var btn := Button.new()
	btn.text = "试听"
	btn.tooltip_text = tip
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(64, 30)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_override("font", GameTheme.ui_font())
	btn.add_theme_font_size_override("font_size", F_SMALL)
	btn.add_theme_color_override("font_color", GameTheme.TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", GameTheme.TEXT)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_stylebox_override("normal", _frame_box(Color("#1d3049"), Color(GameTheme.ACCENT2, 0.7), 1, 5, 10, 4, 10, 4))
	btn.add_theme_stylebox_override("hover", _frame_box(Color("#29425f"), Color(GameTheme.GOLD, 0.8), 1, 5, 10, 4, 10, 4))
	btn.add_theme_stylebox_override("pressed", _frame_box(Color("#16253a"), Color(GameTheme.GOLD, 0.8), 1, 5, 10, 4, 10, 4))
	GameTheme.attach_click_fx(btn)
	btn.pressed.connect(_on_preview_pressed.bind(sample))
	return btn


## 音效正关着时按试听：先把开关打开再出声。
func _on_preview_pressed(sample: String) -> void:
	Sfx.play("keypress")
	if not Settings.sfx_enabled:
		Settings.set_sfx_enabled(true)
	Sfx.play(sample)


# ---------------------------------------------------------------------------
# 页 4：数据与回放
# ---------------------------------------------------------------------------

func _build_data_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	page.add_child(_page_header("数据与回放", "DATA & REPLAY",
			"回放只存在本机；只保留最近几局，超出后自动清理最旧一局。"))

	var panel := _card_panel()
	panel.name = "SettingsReplayPanel"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	col.add_child(_section_header("回放保留", "REPLAY KEEP"))
	var desc := GameTheme.label("保留最近几局本地回放；可以在「个人档案」里查看。超出后自动清理最旧的一局，不占用额外空间。",
			F_SMALL, GameTheme.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(desc)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for n in Settings.REPLAY_CHOICES:
		var btn := Button.new()
		btn.name = "SettingsReplay_%d" % int(n)
		btn.text = "%d 局" % int(n)
		btn.tooltip_text = "个人档案里保留最近 %d 局回放" % int(n)
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 38)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_override("font", GameTheme.ui_font())
		btn.add_theme_font_size_override("font_size", 14)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		GameTheme.attach_click_fx(btn)
		btn.pressed.connect(_on_replay_keep_pressed.bind(int(n)))
		_replay_buttons[int(n)] = btn
		row.add_child(btn)
	col.add_child(row)
	_replay_summary = GameTheme.label("", F_SMALL, GOLD_SOFT)
	_replay_summary.name = "ReplaySummary"
	col.add_child(_replay_summary)
	page.add_child(panel)

	var info_panel := _card_panel()
	var info_col := VBoxContainer.new()
	info_col.add_theme_constant_override("separation", 8)
	info_panel.add_child(info_col)
	info_col.add_child(_section_header("恢复默认会做什么", "RESET BEHAVIOR"))
	var info_txt := GameTheme.label("「恢复默认」只重置外观、声音、对局与回放偏好，不会删除你的存档、个人档案与已有回放。",
			F_SMALL, GameTheme.TEXT_DIM)
	info_txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_col.add_child(info_txt)
	var info_txt2 := GameTheme.label("所有改动都在点击后立即保存；关闭设置窗口或直接点「完成」都会保留当前设置。",
			F_SMALL, GameTheme.TEXT_DIM)
	info_txt2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_col.add_child(info_txt2)
	page.add_child(info_panel)
	return page


func _on_replay_keep_pressed(n: int) -> void:
	Sfx.play("keypress")
	Settings.set_replay_keep(n)
	_sync_from_settings()


# ---------------------------------------------------------------------------
# 页脚
# ---------------------------------------------------------------------------

func _footer() -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 12)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	margin.add_child(row)

	var dot := GameTheme.label("●", 9, SAVE_GREEN)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	_saved_hint = GameTheme.label("已自动保存 · 刚刚", F_SMALL, SAVE_GREEN)
	_saved_hint.name = "SettingsSavedHint"
	row.add_child(_saved_hint)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	var reset := _footer_button("恢复默认", false)
	reset.name = "SettingsResetButton"
	reset.pressed.connect(_on_reset)
	row.add_child(reset)
	var ok := _footer_button("完成", true)
	ok.name = "SettingsDoneButton"
	ok.pressed.connect(func():
		Sfx.play("keypress")
		close())
	row.add_child(ok)
	return margin


func _footer_button(text: String, primary: bool) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(104, 36)
	btn.add_theme_font_override("font", GameTheme.ui_font())
	btn.add_theme_font_size_override("font_size", 14)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if primary:
		btn.add_theme_color_override("font_color", Color("#172232"))
		btn.add_theme_color_override("font_hover_color", Color("#172232"))
		btn.add_theme_color_override("font_pressed_color", Color("#172232"))
		btn.add_theme_stylebox_override("normal", _frame_box(GameTheme.GOLD, GameTheme.GOLD, 1, 5, 16, 5, 16, 5))
		btn.add_theme_stylebox_override("hover", _frame_box(GameTheme.GOLD.lightened(0.14), GameTheme.GOLD.lightened(0.14), 1, 5, 16, 5, 16, 5))
		btn.add_theme_stylebox_override("pressed", _frame_box(GameTheme.GOLD.darkened(0.12), GameTheme.GOLD, 1, 5, 16, 5, 16, 5))
	else:
		btn.add_theme_color_override("font_color", GameTheme.TEXT)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", GameTheme.TEXT)
		btn.add_theme_stylebox_override("normal", _frame_box(Color("#16283e"), Color(GameTheme.ACCENT2, 0.65), 1, 5, 16, 5, 16, 5))
		btn.add_theme_stylebox_override("hover", _frame_box(Color("#1f3651"), Color(GameTheme.ACCENT2, 0.95), 1, 5, 16, 5, 16, 5))
		btn.add_theme_stylebox_override("pressed", _frame_box(Color("#101f31"), Color(GameTheme.ACCENT2, 0.95), 1, 5, 16, 5, 16, 5))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	GameTheme.attach_click_fx(btn)
	return btn


func _on_reset() -> void:
	Sfx.play("keypress")
	Settings.set_table_skin(Skins.DEFAULT_TABLE)
	Settings.set_card_skin(Skins.DEFAULT_CARD)
	Settings.set_sfx_enabled(true)
	Settings.set_sfx_play_volume(0.8)
	Settings.set_sfx_ui_volume(0.8)
	Settings.set_music_enabled(true)
	Settings.set_music_volume(0.45)
	Settings.set_prompt_seconds(60)
	Settings.set_novice_mode(false)
	Settings.set_hide_log(false)
	Settings.set_replay_keep(5)
	_sync_from_settings()
	if _saved_hint != null:
		_saved_hint.text = "已恢复默认并保存"


# ---------------------------------------------------------------------------
# 状态同步
# ---------------------------------------------------------------------------

func _sync_from_settings() -> void:
	if _sfx_check == null:
		return
	_sfx_check.set_pressed_no_signal(Settings.sfx_enabled)
	_sfx_play_slider.value = Settings.sfx_play_volume
	_sfx_play_value.text = "%d%%" % int(round(Settings.sfx_play_volume * 100.0))
	_sfx_ui_slider.value = Settings.sfx_ui_volume
	_sfx_ui_value.text = "%d%%" % int(round(Settings.sfx_ui_volume * 100.0))
	_music_check.set_pressed_no_signal(Settings.music_enabled)
	_music_slider.value = Settings.music_volume
	_music_value.text = "%d%%" % int(round(Settings.music_volume * 100.0))
	_music_source.text = "来源：%s" % Music.track_source("menu")

	for secs in _prompt_buttons:
		_paint_choice(_prompt_buttons[secs], int(secs) == Settings.prompt_seconds)
	if _novice_check != null:
		_novice_check.set_pressed_no_signal(Settings.novice_mode)
	if _hide_log_check != null:
		_hide_log_check.set_pressed_no_signal(Settings.hide_log)
	for n in _replay_buttons:
		_paint_choice(_replay_buttons[n], int(n) == Settings.replay_keep)
	if _replay_summary != null:
		_replay_summary.text = "当前保留最近 %d 局回放" % Settings.replay_keep

	for id in _table_buttons:
		var skin: Dictionary = Skins.table(String(id))
		var mid := (skin["grad_top"] as Color).lerp(skin["grad_bottom"], 0.45)
		_paint_skin_button(_table_buttons[id], skin["trim"], String(id) == Settings.table_skin)
		_paint_swatch(_table_buttons[id], mid, skin["trim"])
	for id in _card_buttons:
		var card: Dictionary = Skins.card(String(id))
		_paint_skin_button(_card_buttons[id], card["back_edge"], String(id) == Settings.card_skin)

	if _current_table_label != null:
		_current_table_label.text = Skins.table_name(Settings.table_skin)
	if _current_card_label != null:
		_current_card_label.text = Skins.card_name(Settings.card_skin)
	if _preview_surface != null:
		_preview_surface.queue_redraw()
	for view in _preview_cards:
		view.queue_redraw()


func _paint_swatch(btn: Button, fill: Color, border: Color) -> void:
	var swatch := btn.find_child("SkinContent", true, false)
	if swatch == null or swatch.get_child_count() == 0:
		return
	var panel := swatch.get_child(0) as PanelContainer
	if panel == null:
		return
	var box := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if box == null:
		return
	box = box.duplicate() as StyleBoxFlat
	box.bg_color = fill
	box.border_color = Color(border, 0.75)
	panel.add_theme_stylebox_override("panel", box)


func _paint_choice(btn: Button, selected: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#1c3049") if selected else Color("#0d1929")
	normal.border_color = GameTheme.GOLD if selected else Color(GameTheme.ACCENT2, 0.55)
	normal.set_border_width_all(2 if selected else 1)
	normal.set_corner_radius_all(5)
	normal.content_margin_left = 8
	normal.content_margin_right = 8
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = normal.bg_color.lightened(0.10)
	btn.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = normal.bg_color.darkened(0.12)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", Color("#ffe9a8") if selected else GameTheme.TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", GameTheme.TEXT)
