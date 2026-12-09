extends VBoxContainer
class_name HeroDraft

## 选将面板：把发到的三张武将牌横排铺开，点中一张再确认。
## 单人（主菜单自己发牌）和联机（服务器下发牌面）共用这一个控件，
## 差别只在牌面从哪来。皮肤不进选将界面，进桌面后点立绘换。
##
## 每人有两次「重抽」：换一批三张牌面重新挑。次数归调用方管
## （联机是服务器数着，单人由主菜单数），面板只按 rerolls_left 画按钮。

signal picked(hero_name: String)
signal cancelled
## 玩家点了重抽：调用方负责发一批新牌面回来（set_choices + rerolls_left）。
signal reroll_requested

const CARD_W := 176
const CARD_H := 222
const HINT_W := 560
## 随意选将：单机把全部武将铺成四列，玩家自己挑，不再发三张。
const FREE_COLS := 4
## 重抽次数上限，服务器下发时没带数字就按这个兜底。
const REROLLS_MAX := 2

## 返回按钮：主菜单要能退回设置表单，联机大厅不需要（不换将也能开局）。
var show_cancel := true

var _choices: Array[String] = []
var _title := "选将 · 三张里挑一张"
var _selected := ""
var _built := false
var _title_lbl: Label
var _cards_box: HBoxContainer
var _hint: Label
var _confirm: Button
var _reroll: Button
var _rerolls_left := REROLLS_MAX
var _group := ButtonGroup.new()
var _overlay: Control
var _free := false
var _grid: GridContainer
var _scroll: ScrollContainer


var rerolls_left: int:
	get:
		return _rerolls_left
	set(value):
		## 数字由调用方给（服务器下发几次就剩几次），这里只管夹住区间和刷新按钮。
		_rerolls_left = clampi(value, 0, REROLLS_MAX)
		_sync_reroll()


## 弹出式选将：在 parent 上铺一层吃点击的遮罩，把三张牌居中端出来。
## 返回控件本身，picked / cancelled 之后调用方 close() 整体收起。
static func popup(parent: Control, choices: Array, title: String, free := false) -> HeroDraft:
	var overlay := ColorRect.new()
	overlay.name = "DraftOverlay"
	## 随意选将是一整屏列表，底下的主菜单透出来会乱；单机这一层压得更暗。
	overlay.color = Color(0, 0, 0, 0.96 if free else 0.72)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var draft := HeroDraft.new()
	## show_cancel 要在挂树前定：_ready 里就决定要不要生成返回按钮。
	draft.show_cancel = true
	draft._free = free
	center.add_child(draft)
	draft._overlay = overlay
	draft.set_choices(choices, title)
	return draft


## 收起自己（连同遮罩）。挂在遮罩上而不是面板上，调用方不用记两个引用。
func close() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


## 换一批牌面。可以在挂到树上之前调，也可以在收到服务器消息后再调。
func set_choices(cs: Array, title := "") -> void:
	_choices.clear()
	for c in cs:
		var hero_name := String(c)
		## 服务器可能比客户端新：认不出来的名字直接丢掉，别画一张空牌。
		if HeroData.get_hero(hero_name).is_empty():
			continue
		_choices.append(hero_name)
	if title != "":
		_title = title
		if _title_lbl != null:
			_title_lbl.text = title
	_rebuild()


func hero_choices() -> Array[String]:
	return _choices.duplicate()


func selected() -> String:
	return _selected


func _ready() -> void:
	if _built:
		return
	_built = true
	add_theme_constant_override("separation", 10)

	_title_lbl = GameTheme.label(_title, GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_title_lbl)

	if _free:
		## 全部武将一屏摆不下，给四列网格套一层滚动：滑一下就能看到所有人。
		_scroll = ScrollContainer.new()
		_scroll.name = "DraftScroll"
		_scroll.custom_minimum_size = Vector2(CARD_W * FREE_COLS + 16 * (FREE_COLS - 1) + 8, 470)
		_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		add_child(_scroll)
		_grid = GridContainer.new()
		_grid.name = "DraftCards"
		_grid.columns = FREE_COLS
		_grid.add_theme_constant_override("h_separation", 16)
		_grid.add_theme_constant_override("v_separation", 14)
		_scroll.add_child(_grid)
	else:
		_cards_box = HBoxContainer.new()
		_cards_box.name = "DraftCards"
		_cards_box.alignment = BoxContainer.ALIGNMENT_CENTER
		_cards_box.add_theme_constant_override("separation", 14)
		add_child(_cards_box)

	_hint = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_hint.name = "DraftHint"
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(HINT_W, 0)
	add_child(_hint)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 10)

	_reroll = GameTheme.make_button("重抽武将", GameTheme.PANEL)
	_reroll.name = "DraftReroll"
	_reroll.pressed.connect(_on_reroll)
	footer.add_child(_reroll)

	var random_btn := GameTheme.make_button("随机一个", GameTheme.ACCENT2)
	random_btn.pressed.connect(_on_random)
	footer.add_child(random_btn)

	_confirm = GameTheme.make_button("确认选将", GameTheme.ACCENT)
	_confirm.name = "DraftConfirm"
	_confirm.disabled = true
	_confirm.pressed.connect(_on_confirm)
	footer.add_child(_confirm)

	if show_cancel:
		var cancel := GameTheme.make_button("返回", GameTheme.DANGER)
		cancel.name = "DraftCancel"
		cancel.pressed.connect(_on_cancel)
		footer.add_child(cancel)

	add_child(footer)
	_rebuild()


func _rebuild() -> void:
	if not _built:
		return
	var box: Node = _grid if _free else _cards_box
	GameTheme.clear_children_sync(box)
	_selected = ""
	for h in _choices:
		box.add_child(_make_card(String(h)))
	if _confirm != null:
		_confirm.disabled = true
	_hint.text = _preview_hint()
	_sync_reroll()


## 重抽按钮把剩余次数写在脸上：玩家得知道自己还能反悔几次。
func _sync_reroll() -> void:
	if _reroll == null:
		return
	_reroll.visible = not _free
	_reroll.text = "重抽武将（剩 %d 次）" % _rerolls_left if _rerolls_left > 0 else "重抽次数已用完"
	_reroll.disabled = _rerolls_left <= 0 or _choices.is_empty()
	_reroll.tooltip_text = "换一批三张武将牌重新挑，每人 %d 次" % REROLLS_MAX


## 没选之前把第一张的详情摊开，省得玩家对着三张牌猜技能。
func _preview_hint() -> String:
	if _choices.is_empty():
		return "没有可选的武将。"
	if _selected != "":
		return "已选 %s\n%s" % [_selected, _hero_detail(_selected)]
	if _free:
		return "全部武将都在这里，点一张选中，再点「确认选将」。"
	return "%s\n点一张武将牌选中，再点「确认选将」。" % _hero_detail(_choices[0])


func _make_card(hero_name: String) -> Button:
	var hero: Dictionary = HeroData.get_hero(hero_name)
	var kingdom := String(hero.get("kingdom", ""))
	var kcol: Color = GameTheme.KINGDOM_COLOR.get(kingdom, GameTheme.TEXT_DIM)

	var btn := GameTheme.make_button("", GameTheme.CARD_BG, GameTheme.FONT_SIZE_BODY, 6)
	btn.name = "DraftCard"
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(CARD_W, CARD_H)
	btn.toggle_mode = true
	btn.button_group = _group
	btn.set_meta("hero", hero_name)
	btn.tooltip_text = "%s · %s\n%s" % [kingdom, hero_name, _hero_detail(hero_name)]
	btn.pressed.connect(_on_card_pressed.bind(hero_name))
	btn.mouse_entered.connect(_on_card_hover.bind(hero_name))
	_style_card(btn, kcol)

	var col := VBoxContainer.new()
	## 按钮自己不做子节点排版，套一层满幅 VBox 让内容跟着牌面走。
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 3)
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_child(col)

	var art := HeroPortrait.try_make(hero_name, float(CARD_W - 16), 122.0, 0.26)
	if art != null:
		art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(art)

	var caption := GameTheme.label("%s · %s" % [kingdom, hero_name],
			GameTheme.FONT_SIZE_HERO, kcol.lightened(0.42))
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(caption)

	## 项目字体没有 ♂/♀ 这两个字形，画出来是个方框，所以性别不上牌面。
	var stats := GameTheme.label("体力 %d" % int(hero.get("max_hp", 4)),
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(stats)

	var names := ""
	for s in hero.get("skills", []):
		var sd: Dictionary = s
		names += "【%s%s】" % [String(sd.get("name", "")),
				"·锁" if bool(sd.get("is_passive", false)) else ""]
	if names == "":
		names = "无技能"
	var skill_lbl := GameTheme.label(names, GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT)
	skill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	skill_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(skill_lbl)
	return btn


## 选中态要一眼看出来：整张牌换成势力色描边 + 亮底。
func _style_card(btn: Button, accent: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = GameTheme.CARD_BG
	normal.border_color = Color(0.32, 0.32, 0.44)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 6
	normal.content_margin_right = 6
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = GameTheme.PANEL
	hover.border_color = accent.lightened(0.25)

	var active := normal.duplicate() as StyleBoxFlat
	active.bg_color = GameTheme.PANEL
	active.border_color = GameTheme.GOLD
	active.set_border_width_all(2)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	## 选中后再把鼠标移上去，金色描边不能被 hover 色盖掉。
	btn.add_theme_stylebox_override("hover_pressed", active)
	btn.add_theme_stylebox_override("pressed", active)
	btn.add_theme_stylebox_override("pressed_disabled", active)
	btn.add_theme_color_override("font_color", GameTheme.TEXT)


func _hero_detail(hero_name: String) -> String:
	var hero: Dictionary = HeroData.get_hero(hero_name)
	if hero.is_empty():
		return ""
	var out := "技能："
	for s in hero.get("skills", []):
		var sd: Dictionary = s
		out += "【%s】%s　" % [String(sd.get("name", "")), String(sd.get("description", ""))]
	return out.strip_edges()


func _on_card_pressed(hero_name: String) -> void:
	_selected = hero_name
	_confirm.disabled = false
	_hint.text = _preview_hint()
	_sync_pressed()


## 选中态由 _selected 说了算：鼠标点的和「随机一个」选出来的得长一个样。
func _sync_pressed() -> void:
	if _cards_box == null:
		return
	for child in _cards_box.get_children():
		var btn := child as Button
		if btn != null:
			btn.button_pressed = String(btn.get_meta("hero", "")) == _selected


## 还没决定时，鼠标划过哪张就先看哪张的技能；选完就不再被 hover 带走。
func _on_card_hover(hero_name: String) -> void:
	if _selected != "":
		return
	_hint.text = _preview_hint() + "\n（预览：%s）" % hero_name


func _on_random() -> void:
	if _choices.is_empty():
		return
	_on_card_pressed(_choices[randi() % _choices.size()])


## 点重抽只是提请求：次数不在这里扣。联机要等服务器认账，
## 单人由主菜单记账——谁发新牌面，谁把剩下的次数写回来。
func _on_reroll() -> void:
	if _rerolls_left <= 0 or _choices.is_empty():
		return
	reroll_requested.emit()


func _on_confirm() -> void:
	if _selected != "":
		picked.emit(_selected)


func _on_cancel() -> void:
	cancelled.emit()
