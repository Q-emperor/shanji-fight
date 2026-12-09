extends VBoxContainer
class_name SettingsHub

## 设置总入口：外观与音量、牌意一览都收进这一层。
## 主菜单和牌桌都只留一颗「设置」，主体让给模式和牌桌本身——以前这两项
## 各占一颗大按钮，菜单还没开始游戏就先摆了一屏设置。
## 结构沿用选将/外观面板：遮罩 + CenterContainer + 面板本体，close() 收的是遮罩。
## 页签自己画，不引 TabContainer：默认主题那套页签和这套深色牌桌不是一个风格。

signal closed

const TAB_APPEARANCE := 0
const TAB_CODEX := 1
const TAB_HEROES := 2

## 740 比牌义那一页的 640 宽出两侧留白；530 是两页里较高的那一页，
## 内容再长就在页面内部滚，面板本身不跟着长高（720 高的窗口才放得下）。
const W := 740.0
const CONTENT_H := 500.0

var _overlay: Control
var _tabs: Array[Button] = []
var _pages: Array[Control] = []
var _current := TAB_APPEARANCE


## 铺一层遮罩把面板摆在正中；重复调用会铺出独立的一层，调用方自己挡一下。
## tab 决定打开时停在哪一页：牌桌上点「设置」走外观，图鉴入口直接翻到牌义。
static func popup(host: Control, tab := TAB_APPEARANCE) -> SettingsHub:
	var overlay := ColorRect.new()
	overlay.name = "SettingsHubOverlay"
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

	var panel := SettingsHub.new()
	panel.name = "SettingsHub"
	panel._overlay = overlay
	shell.add_child(panel)
	panel.show_tab(tab)
	return panel


func _ready() -> void:
	_build()
	show_tab(_current)


## 收遮罩就等于收面板；没有遮罩（被直接挂进场景）时释放自己。
## 两页里的「完成 / 看明白了」都接到 close_hook 上，最终落到这里。
func close() -> void:
	closed.emit()
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	else:
		queue_free()


## 面板开着时 ESC 该收设置，不该顺手把选目标也取消掉。两页自己不再处理 ESC。
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	custom_minimum_size = Vector2(W, 0)
	add_theme_constant_override("separation", 10)
	add_child(_title_row())
	add_child(_tab_row())
	add_child(_body())


func _title_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	var title := GameTheme.label("设置", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	box.add_child(title)
	var hint := GameTheme.label("外观与音量、牌意一览都在这里；对局中随时可以打开。",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	row.add_child(box)
	var x := GameTheme.make_button("关闭", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL, 12)
	x.custom_minimum_size = Vector2(0, 30)
	x.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	x.pressed.connect(close)
	row.add_child(x)
	return row


## 两颗页签平分一行：选中项描金边，和外观页里的皮肤按钮同一套「选中」语义。
func _tab_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var labels := ["外观 · 声音", "牌义一览", "角色图鉴"]
	for i in labels.size():
		var btn := GameTheme.make_button(String(labels[i]), GameTheme.PANEL,
				GameTheme.FONT_SIZE_BODY)
		btn.custom_minimum_size = Vector2(0, 38)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(show_tab.bind(i))
		_tabs.append(btn)
		row.add_child(btn)
	return row


## 两页叠在同一块滚动区里，只露当前这一页：窗口矮的时候在面板内部滚，
## 不把整块设置面板顶出屏幕。
func _body() -> Control:
	var scroll := ScrollContainer.new()
	scroll.name = "SettingsBody"
	scroll.custom_minimum_size = Vector2(0, CONTENT_H)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)

	## 两页都按「嵌进壳子」的方式建：不铺自己的遮罩、不画标题栏，
	## 收口交回壳子；不然 ESC 会被里外两层各关一次。
	var appearance := SettingsPanel.new()
	appearance.name = "AppearancePage"
	appearance.embedded = true
	appearance.show_title = false
	appearance.close_hook = close
	box.add_child(appearance)
	_pages.append(appearance)

	var codex := CardCodex.new()
	codex.name = "CodexPage"
	codex.embedded = true
	codex.show_title = false
	codex.close_hook = close
	box.add_child(codex)
	_pages.append(codex)

	## 角色图鉴：武将表是唯一数据源，加了新人这里自动多一张卡。
	var heroes := HeroCodex.new()
	heroes.name = "HeroCodexPage"
	heroes.embedded = true
	heroes.show_title = false
	heroes.close_hook = close
	box.add_child(heroes)
	_pages.append(heroes)
	return scroll


func show_tab(index: int) -> void:
	_current = clampi(index, 0, _pages.size() - 1) if _pages.size() > 0 else TAB_APPEARANCE
	for i in _pages.size():
		(_pages[i] as Control).visible = i == _current
	for i in _tabs.size():
		_paint_tab(_tabs[i], i == _current)


func current_tab() -> int:
	return _current


## 选中的页签描金边、底色提亮一档；未选中的只留一层底色，不抢眼。
func _paint_tab(btn: Button, selected: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = GameTheme.PANEL.lightened(0.16) if selected else GameTheme.PANEL
	normal.set_corner_radius_all(5)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	normal.border_color = GameTheme.GOLD if selected else Color(GameTheme.ACCENT2, 0.55)
	normal.set_border_width_all(3 if selected else 1)
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = normal.bg_color.lightened(0.12)
	btn.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = normal.bg_color.darkened(0.12)
	btn.add_theme_stylebox_override("pressed", pressed)

	btn.add_theme_color_override("font_color", GameTheme.GOLD if selected else GameTheme.TEXT)
	btn.add_theme_color_override("font_hover_color", GameTheme.TEXT.lightened(0.2))
	btn.add_theme_color_override("font_pressed_color", GameTheme.TEXT)
