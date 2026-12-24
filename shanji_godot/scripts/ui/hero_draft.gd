extends VBoxContainer
class_name HeroDraft

## 选将面板：横条式武将列表（左头像、右简介）。
## 单人（主菜单自己发牌）和联机（服务器下发牌面）共用这一个控件，
## 差别只在牌面从哪来。皮肤不进选将界面，进桌面后点立绘换。
##
## 交互：点一条 = 选中；再点已选中的同一条 = 打开全息立绘详情，
## 详情里「选择该武将」直接确认。每人有两次「重抽」，次数归调用方管。

signal picked(hero_name: String)
signal cancelled
## 玩家点了重抽：调用方负责发一批新牌面回来（set_choices + rerolls_left）。
signal reroll_requested

const DraftRouletteScript := preload("res://scripts/ui/draft_roulette.gd")
const CARD_W := 760
const CARD_H := 96
const AVATAR := 76
const HINT_W := 620
## 悬停时按钮会放大 1.035 倍（GameTheme.attach_click_fx），滚动容器必须留出
## 左右余量，否则第一列头像放大后会被 ScrollContainer 裁掉。
const LIST_PAD_X := 16
const LIST_PAD_Y := 10
## 随意选将：单机把全部武将铺成一列，玩家自己挑，不再发三张。
const FREE_COLS := 1
## 重抽次数上限，服务器下发时没带数字就按这个兜底。
const REROLLS_MAX := 2
const ROW_SEP := 10

## 返回按钮：主菜单要能退回设置表单，联机大厅不需要（不换将也能开局）。
var show_cancel := true

var _choices: Array[String] = []
var _title := "选将"
var _selected := ""
var _built := false
var _title_lbl: Label
var _list: VBoxContainer
## 兼容旧字段名（测试 / online_demo 用）。
var _cards_box: VBoxContainer
var _grid: VBoxContainer
var _hint: Label
var _confirm: Button
var _reroll: Button
var _rerolls_left := REROLLS_MAX
var _overlay: Control
var _host: Control
var _detail: HeroDetailOverlay
var _free := false
var _scroll: ScrollContainer
var _random_btn: Button
var _roulette = null


var rerolls_left: int:
	get:
		return _rerolls_left
	set(value):
		## 数字由调用方给（服务器下发几次就剩几次），这里只管夹住区间和刷新按钮。
		_rerolls_left = clampi(value, 0, REROLLS_MAX)
		_sync_reroll()


## 弹出式选将：在 parent 上铺一层吃点击的遮罩，把列表居中端出来。
static func popup(parent: Control, choices: Array, title: String, free := false) -> HeroDraft:
	var overlay := ColorRect.new()
	overlay.name = "DraftOverlay"
	## 随意选将是整屏列表，底下的主菜单透出来会乱；单机这一层压得更暗。
	overlay.color = Color(0, 0, 0, 0.96 if free else 0.72)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var draft := HeroDraft.new()
	## show_cancel 要在挂树前定：_ready 里就决定要不要生成返回按钮。
	draft.show_cancel = true
	draft._free = free
	draft._host = parent
	center.add_child(draft)
	draft._overlay = overlay
	draft.set_choices(choices, title)
	return draft


## 收起自己（连同遮罩）。挂在遮罩上而不是面板上，调用方不用记两个引用。
func close() -> void:
	_cancel_roulette()
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null


## 换一批牌面。可以在挂到树上之前调，也可以在收到服务器消息后再调。
func set_choices(cs: Array, title := "") -> void:
	_choices.clear()
	for c in cs:
		var hero_name := String(c)
		## 服务器可能比客户端新：认不出来的名字直接丢掉，别画一条空栏。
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

	## 列表：三选一给不算高的滚动框，随意选将给 470 高的滚动框。
	_scroll = ScrollContainer.new()
	_scroll.name = "DraftScroll"
	_scroll.custom_minimum_size = Vector2(CARD_W + LIST_PAD_X * 2 + 32,
			470 if _free else (CARD_H + ROW_SEP) * 3 - ROW_SEP + LIST_PAD_Y * 2 + 4)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	var list_pad := MarginContainer.new()
	list_pad.name = "DraftListMargin"
	list_pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	list_pad.add_theme_constant_override("margin_left", LIST_PAD_X)
	list_pad.add_theme_constant_override("margin_right", LIST_PAD_X)
	list_pad.add_theme_constant_override("margin_top", LIST_PAD_Y)
	list_pad.add_theme_constant_override("margin_bottom", LIST_PAD_Y)
	_scroll.add_child(list_pad)
	_list = VBoxContainer.new()
	_list.name = "DraftCards"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", ROW_SEP)
	list_pad.add_child(_list)
	## 旧代码里的两个名字都并到这个列表上。
	_cards_box = _list
	_grid = _list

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

	_random_btn = GameTheme.make_button("随机一个", GameTheme.ACCENT2)
	_random_btn.name = "DraftRandom"
	_random_btn.pressed.connect(_on_random)
	footer.add_child(_random_btn)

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
	_cancel_roulette()
	GameTheme.clear_children_sync(_list)
	_selected = ""
	if is_instance_valid(_detail):
		_detail.close()
	for h in _choices:
		_list.add_child(_make_card(String(h)))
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


## 底部只留操作提示：选将横条不再摊开技能描述，详情统一在立绘浮层里看。
func _preview_hint() -> String:
	if _choices.is_empty():
		return "没有可选的武将。"
	if _selected != "":
		return "已选 %s · 再次点击查看详细" % _selected
	if _free:
		return "点一条选中，再次点击查看立绘与详细；详情里可直接选将。"
	return "点一条武将选中，再次点击查看立绘与详细；详情里可直接选将。"


func _make_card(hero_name: String) -> Button:
	var hero: Dictionary = HeroData.get_hero(hero_name)
	var kingdom := String(hero.get("kingdom", ""))
	var kcol: Color = GameTheme.KINGDOM_COLOR.get(kingdom, GameTheme.TEXT_DIM)
	var hp_txt := _hp_text(hero)
	var done_txt := "" if HeroData.is_implemented(hero_name) else " · 未完成"

	var btn := GameTheme.make_button("", GameTheme.CARD_BG, GameTheme.FONT_SIZE_BODY, 6)
	btn.name = "DraftCard"
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(CARD_W, CARD_H)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.set_meta("hero", hero_name)
	btn.set_meta("accent", kcol)
	btn.tooltip_text = "%s · %s\n再点一次看立绘与详情" % [kingdom, hero_name]
	btn.pressed.connect(_on_card_pressed.bind(hero_name))
	_apply_row_style(btn, kcol, false)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10.0
	row.offset_right = -14.0
	row.offset_top = 8.0
	row.offset_bottom = -8.0
	btn.add_child(row)

	var art := HeroPortrait.try_make(hero_name, float(AVATAR), float(AVATAR), PlayerAvatar.HERO_FOCUS)
	if art != null:
		art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(art)
	else:
		var ph := Control.new()
		ph.custom_minimum_size = Vector2(AVATAR, AVATAR)
		row.add_child(ph)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var nm := GameTheme.label(hero_name, 20, kcol.lightened(0.42))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(nm)
	var meta := GameTheme.label("%s · 体力 %s%s" % [kingdom, hp_txt, done_txt],
			12, GameTheme.TEXT_DIM)
	meta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(meta)
	return btn


## 简介：技能名 + 第一条技能说明（太长就由 Label 截两行）。
func _hero_intro(hero: Dictionary) -> String:
	var names := ""
	var first_desc := ""
	for s in hero.get("skills", []):
		var sd: Dictionary = s
		if names != "":
			names += " / "
		names += String(sd.get("name", ""))
		if first_desc == "":
			first_desc = String(sd.get("description", ""))
	if names == "":
		return "暂无技能说明。"
	return "技能：%s　%s" % [names, first_desc]


func _hp_text(data: Dictionary) -> String:
	var hp := int(data.get("hp", 0))
	var max_hp := int(data.get("max_hp", hp))
	if max_hp > hp:
		return "%d/%d" % [hp, max_hp]
	return str(hp)


## 选中态要一眼看出来：整条换成金色描边 + 亮底；hover 用势力色。
func _apply_row_style(btn: Button, accent: Color, chosen: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = GameTheme.CARD_BG
	normal.border_color = Color(0.32, 0.32, 0.44)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 0
	normal.content_margin_right = 0
	normal.content_margin_top = 0
	normal.content_margin_bottom = 0

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = GameTheme.PANEL
	hover.border_color = accent.lightened(0.25)

	var active := normal.duplicate() as StyleBoxFlat
	active.bg_color = GameTheme.PANEL
	active.border_color = GameTheme.GOLD
	active.set_border_width_all(2)

	btn.add_theme_stylebox_override("normal", active if chosen else normal)
	btn.add_theme_stylebox_override("hover", active if chosen else hover)
	btn.add_theme_stylebox_override("pressed", active)
	btn.add_theme_stylebox_override("hover_pressed", active)
	btn.add_theme_stylebox_override("pressed_disabled", active)
	btn.add_theme_color_override("font_color", GameTheme.TEXT)
	if btn.get_child_count() > 0:
		var row := btn.get_child(0) as HBoxContainer
		if row != null:
			for top in row.get_children():
				var col := top as VBoxContainer
				if col == null:
					continue
				for c in col.get_children():
					if c is Label and (c as Label).get_theme_font_size("font_size") >= 20:
						(c as Label).add_theme_color_override("font_color",
								GameTheme.GOLD if chosen else accent.lightened(0.42))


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
	## 已选中的同一条再点一次：打开立绘详情（详情里可直接选将）。
	if _selected == hero_name:
		_open_detail(hero_name)
		return
	_selected = hero_name
	_confirm.disabled = false
	_hint.text = _preview_hint()
	_sync_pressed()


## 鼠标点在已选中的条目上时也要能弹出详情：Button 的 pressed 就够用。
## pick_text 决定右下角主按钮文案：手动看详情是「选择该武将」，随机转轮落地后是「阅读完毕」。
func _open_detail(hero_name: String, pick_text := "选择该武将") -> void:
	if is_instance_valid(_detail):
		return
	var host: Control = _host
	if host == null:
		host = get_tree().current_scene as Control
	if host == null:
		return
	_detail = HeroDetailOverlay.popup(host, hero_name, true, pick_text)
	_detail.picked.connect(_on_detail_picked)
	_detail.closed.connect(func(): _detail = null)


func _on_detail_picked(hero_name: String) -> void:
	_selected = hero_name
	_confirm.disabled = false
	_hint.text = _preview_hint()
	_sync_pressed()
	picked.emit(hero_name)


## 选中态由 _selected 说了算：鼠标点的和「随机一个」选出来的得长一个样。
func _sync_pressed() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		var btn := child as Button
		if btn == null:
			continue
		var hero_name := String(btn.get_meta("hero", ""))
		var accent: Color = btn.get_meta("accent", GameTheme.TEXT_DIM)
		_apply_row_style(btn, accent, hero_name == _selected)


## 选将横条的悬停只负责样式；技能描述统一进详情浮层，底部不再跟着鼠标换字。
func _on_card_hover(_hero_name: String) -> void:
	pass


## 随机一个改成转轮：先把目标武将定下来，转轮停在谁身上，就把谁选中。
func _on_random() -> void:
	if _choices.is_empty() or is_instance_valid(_roulette):
		return
	var target: String = _choices[randi() % _choices.size()]
	var host: Control = _host
	if host == null:
		host = get_tree().current_scene as Control
	if host == null:
		return
	if _random_btn != null:
		_random_btn.disabled = true
	_roulette = DraftRouletteScript.play(host, _choices, target)
	_roulette.landed.connect(_on_random_landed)


func _on_random_landed(hero_name: String) -> void:
	_roulette = null
	if is_instance_valid(_random_btn):
		_random_btn.disabled = false
	if not _choices.has(hero_name):
		return
	_selected = hero_name
	_confirm.disabled = false
	_hint.text = _preview_hint()
	_sync_pressed()
	_scroll_to_row(hero_name)
	## 转轮落地后直接展示随机到的武将详情；点「阅读完毕」即确认该武将并开局。
	_open_detail(hero_name, "阅读完毕")


func _scroll_to_row(hero_name: String) -> void:
	if _scroll == null or _list == null:
		return
	for child in _list.get_children():
		var btn := child as Button
		if btn != null and String(btn.get_meta("hero", "")) == hero_name:
			_scroll.ensure_control_visible(btn)
			return


func _cancel_roulette() -> void:
	if is_instance_valid(_roulette):
		_roulette.cancel()
	_roulette = null
	if is_instance_valid(_random_btn):
		_random_btn.disabled = false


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
