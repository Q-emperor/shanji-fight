extends VBoxContainer
class_name CardCodex

## 牌义一览：把整副牌的改名对照和规则摆在一页里。
## 这套牌沿用三国杀的规则，只把牌名换成了校园梗，玩家第一眼看不懂牌名是正常的，
## 所以对局中随时能翻这一页比对着打，比只靠悬停提示稳。
## 结构和外观面板一致：遮罩 + CenterContainer + 面板本体，close() 收的是遮罩。

signal closed

const W := 640.0
const LIST_H := 400.0

var _overlay: Control

## 嵌进 SettingsHub 时设为 true：不铺自己的遮罩、不画标题栏，ESC 交给壳子，
## 「看明白了」按 close_hook 收整层——这里只是设置里的一页。
var embedded := false
var show_title := true
var close_hook := Callable()


## 铺一层遮罩把面板摆在正中；重复调用会铺出独立的一层，调用方自己挡一下。
static func popup(host: Control) -> CardCodex:
	var overlay := ColorRect.new()
	overlay.name = "CodexOverlay"
	overlay.color = Color(0.02, 0.02, 0.05, 0.74)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var shell := GameTheme.make_panel(GameTheme.PANEL, 10)
	center.add_child(shell)

	var panel := CardCodex.new()
	panel.name = "CardCodex"
	panel._overlay = overlay
	shell.add_child(panel)
	return panel


func _ready() -> void:
	_build()


## 收遮罩就等于收面板；没有遮罩（被直接挂进场景）时释放自己。
## 嵌在设置壳子里时把收口交回壳子，页签里不留一块空白。
func close() -> void:
	closed.emit()
	if embedded:
		if close_hook.is_valid():
			close_hook.call()
		return
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	else:
		queue_free()


func _input(event: InputEvent) -> void:
	## 嵌在壳子里时 ESC 归壳子管：两层都响应会把整层关两次。
	if embedded:
		return
	if event.is_action_pressed("ui_cancel"):
		Sfx.play("keypress")
		close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	custom_minimum_size = Vector2(W, 0)
	add_theme_constant_override("separation", 8)
	if show_title:
		add_child(_title_row())
	add_child(_intro())

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(W - 24.0, LIST_H)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	var groups := _group_by_type()
	## 图鉴页（嵌在大厅页面里）横向很宽，排两列；对局中的弹窗只有 640，排一列。
	var columns := 2 if embedded else 1
	for group in groups.keys():
		list.add_child(_section_header(String(group)))
		var grid := GridContainer.new()
		grid.name = "CardGrid"
		grid.columns = columns
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 16)
		grid.add_theme_constant_override("v_separation", 10)
		list.add_child(grid)
		for entry in groups[group]:
			grid.add_child(_entry_row(entry as Dictionary))
	add_child(_footer())


func _title_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var title := GameTheme.label("牌义一览", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var x := GameTheme.make_button("关闭", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL, 12)
	x.custom_minimum_size = Vector2(0, 30)
	x.pressed.connect(close)
	row.add_child(x)
	return row


func _intro() -> Control:
	var lbl := GameTheme.label(
			"规则与三国杀一致，只有牌名换成了校园梗。括号里是原牌名，鼠标停在任意牌上也会显示说明。",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lbl


func _section_header(group: String) -> Control:
	var th: Dictionary = GameTheme.TYPE_THEME.get(group, GameTheme.FALLBACK_THEME)
	var bar := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(th["border"], 0.24)
	box.set_corner_radius_all(4)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	bar.add_theme_stylebox_override("panel", box)
	bar.add_child(GameTheme.label("%s（牌面右上角标「%s」）" % [group, String(th["badge"])],
			GameTheme.FONT_SIZE_BODY, th["accent"].lightened(0.45)))
	return bar


## 一张牌的一格：左侧是手牌同款的牌面图片，右侧是牌名（原名）、张数与规则正文。
func _entry_row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)

	var sample: Dictionary = entry.get("sample", {})
	if not sample.is_empty():
		var preview := CardView.new()
		preview.name = "CardPreview"
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preview.focus_mode = Control.FOCUS_NONE
		preview.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		preview.setup(sample, false, true)
		preview.tooltip_text = ""
		row.add_child(preview)

	var card_name := String(entry["name"])
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	row.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	col.add_child(head)
	var title := GameTheme.label(CardData.titled(card_name), GameTheme.FONT_SIZE_BODY, GameTheme.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_child(title)
	var count := GameTheme.label("×%d" % int(entry["count"]), GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	count.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.add_child(count)

	var desc := GameTheme.label(CardData.desc_of(card_name), GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(desc)
	return row


func _footer() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var hint := GameTheme.label("延时锦囊（音游、直升机）会在判定阶段翻开判定，判定结果写在日志里。",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(hint)
	var ok := GameTheme.make_button("看明白了", GameTheme.ACCENT, GameTheme.FONT_SIZE_SMALL)
	ok.custom_minimum_size = Vector2(0, 34)
	ok.pressed.connect(close)
	row.add_child(ok)
	return row


## 按类型分组去重：一副 115 张里同名牌很多，图鉴要的是「有几种牌」而不是「有几张牌」。
func _group_by_type() -> Dictionary:
	var seen := {}
	var groups := {}
	for card in CardData.create_deck():
		var card_name := String(card.get("name", ""))
		var group := String(CardData.TYPE_CN.get(int(card.get("card_type", -1)), "其他"))
		if seen.has(card_name):
			seen[card_name]["count"] = int(seen[card_name]["count"]) + 1
			continue
		var entry := {"name": card_name, "count": 1, "sample": card}
		seen[card_name] = entry
		if not groups.has(group):
			groups[group] = []
		groups[group].append(entry)
	return groups
