extends VBoxContainer
class_name HeroDetailOverlay

## 武将详情浮层：全息立绘卡 + 技能信息。
## 角色图鉴里点方形头像打开；选将里再点一次已选中的武将打开，
## 这时底部会多一颗「选择该武将」按钮，直接确认这名武将。

signal closed
signal picked(hero_name: String)

var hero_name := ""
var allow_pick := false
## 右下角主按钮文案：手动选将时是「选择该武将」，随机转轮跳过来时是「阅读完毕」。
var pick_text := "选择该武将"

var _overlay: Control
var _card: HoloCard


static func popup(host: Control, hero: String, can_pick := false, pick_label := "选择该武将") -> HeroDetailOverlay:
	var overlay := ColorRect.new()
	overlay.name = "HeroDetailOverlay"
	overlay.color = Color(0.01, 0.014, 0.024, 0.86)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var shell := GameTheme.make_panel(Color(0.055, 0.075, 0.11, 0.97), 10)
	center.add_child(shell)

	var panel := HeroDetailOverlay.new()
	panel.name = "HeroDetail"
	panel._overlay = overlay
	panel.hero_name = hero
	panel.allow_pick = can_pick
	panel.pick_text = pick_label
	panel.custom_minimum_size = Vector2(760, 540)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	shell.add_child(panel)
	return panel


func _ready() -> void:
	_build()


func close() -> void:
	closed.emit()
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	else:
		queue_free()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Sfx.play("keypress")
		close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	add_theme_constant_override("separation", 12)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	add_child(head)
	var title := GameTheme.label("武将详情", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var x := GameTheme.make_button("关闭", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL, 12)
	x.custom_minimum_size = Vector2(0, 30)
	x.pressed.connect(close)
	head.add_child(x)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 26)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(row)

	_card = HoloCard.new()
	_card.name = "HeroDetailCard"
	_card.custom_minimum_size = Vector2(720, 560)
	_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_card.set_hero(hero_name)
	row.add_child(_card)

	var data := HeroData.get_hero(hero_name)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 6)
	right.custom_minimum_size = Vector2(360, 440)
	row.add_child(right)

	var nm := GameTheme.label(hero_name, 28, GameTheme.GOLD)
	right.add_child(nm)
	var kingdom := String(data.get("kingdom", ""))
	var hp := _hp_text(data)
	var done := "" if HeroData.is_implemented(hero_name) else " · 未完成（暂不可上场）"
	right.add_child(GameTheme.label("%s · 体力 %s%s" % [kingdom, hp, done],
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM))
	var quote := String(data.get("title", ""))
	if quote != "":
		var q := GameTheme.label("「%s」" % quote, 14, Color(0.80, 0.86, 0.92, 0.9))
		q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		right.add_child(q)

	var skills_scroll := ScrollContainer.new()
	skills_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	skills_scroll.custom_minimum_size = Vector2(360, 250)
	skills_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(skills_scroll)
	var skills_box := VBoxContainer.new()
	skills_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skills_box.add_theme_constant_override("separation", 10)
	skills_scroll.add_child(skills_box)
	var skills: Array = data.get("skills", [])
	if skills.is_empty():
		skills_box.add_child(GameTheme.label("暂无技能说明。", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM))
	for sk in skills:
		var sd: Dictionary = sk
		var kind_txt := "被动" if bool(sd.get("is_passive", false)) else "主动"
		var sk_name := GameTheme.label("【%s】%s" % [String(sd.get("name", "")), kind_txt],
				17, Color(0.56, 0.83, 0.91))
		skills_box.add_child(sk_name)
		var sk_desc := GameTheme.label(String(sd.get("description", "")), 14, GameTheme.TEXT)
		sk_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		skills_box.add_child(sk_desc)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	right.add_child(footer)
	if allow_pick:
		var pick := GameTheme.make_button(pick_text, GameTheme.ACCENT)
		pick.name = "HeroDetailPick"
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.pressed.connect(func():
			Sfx.play("keypress")
			picked.emit(hero_name)
			close())
		footer.add_child(pick)
	var back := GameTheme.make_button("返回", GameTheme.DANGER)
	back.name = "HeroDetailBack"
	back.custom_minimum_size = Vector2(120, 0)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL if allow_pick else Control.SIZE_SHRINK_END
	back.pressed.connect(close)
	footer.add_child(back)


func _hp_text(data: Dictionary) -> String:
	var hp := int(data.get("hp", 0))
	var max_hp := int(data.get("max_hp", hp))
	if max_hp > hp:
		return "%d/%d" % [hp, max_hp]
	return str(hp)
