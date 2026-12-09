extends VBoxContainer
class_name HeroCodex

## 角色图鉴：把武将表里的每个角色连同技能数值摆出来，一页看完。
## 数据只有一处来源（HeroData.HEROES），以后加武将、改技能说明，
## 图鉴会自动跟着变，不需要在界面里再抄一份。
##
## 和牌义一览一样按「嵌进设置壳子」的方式建：不铺自己的遮罩、不画标题栏，
## 收口交回 SettingsHub。

const PORTRAIT_W := 64.0
const PORTRAIT_H := 86.0

var embedded := false
var show_title := true
var close_hook: Callable


func _ready() -> void:
	_build()


func _build() -> void:
	add_theme_constant_override("separation", 8)
	if show_title:
		add_child(GameTheme.label("角色图鉴", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD))
	var hint := GameTheme.label(
			"按势力排列；体力为普通体力上限（主公 +1 由对局开始时给）。",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.name = "CodexScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 420)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	var names := HeroData.hero_names()
	names.sort_custom(_sort_key)
	for hero_name in names:
		list.add_child(_hero_card(str(hero_name)))


## 先按势力（蜀魏吴），同势力内按表里的顺序 —— 和选将页的阅读顺序一致。
func _sort_key(a: String, b: String) -> bool:
	var rank := {"神": 0, "星": 1, "友": 2, "蜀": 3, "魏": 4, "吴": 5}
	var ra: int = rank.get(HeroData.kingdom(a), 9)
	var rb: int = rank.get(HeroData.kingdom(b), 9)
	if ra != rb:
		return ra < rb
	return HeroData.hero_names().find(a) < HeroData.hero_names().find(b)


func _hero_card(hero_name: String) -> Control:
	var data := HeroData.get_hero(hero_name)
	var panel := GameTheme.make_panel(GameTheme.PANEL, 6)
	var box := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if box != null:
		box.content_margin_left = 10
		box.content_margin_right = 10
		box.content_margin_top = 8
		box.content_margin_bottom = 8

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	row.add_child(_portrait(hero_name))

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 3)
	row.add_child(col)

	var hp := int(data.get("hp", 4))
	var head := GameTheme.label(
			"%s  ·  %s  ·  体力 %d" % [hero_name, HeroData.kingdom(hero_name), hp],
			GameTheme.FONT_SIZE_BODY, GameTheme.GOLD)
	col.add_child(head)

	for s in HeroData.skills(hero_name):
		var skill: Dictionary = s as Dictionary
		var tag := "锁定技" if bool(skill.get("is_passive", false)) else "主动技"
		var name_line := GameTheme.label("【%s】%s" % [String(skill.get("name", "")), tag],
				GameTheme.FONT_SIZE_SMALL, GameTheme.ACCENT2)
		col.add_child(name_line)
		var desc := GameTheme.label(String(skill.get("description", "")),
				GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(560, 0)
		col.add_child(desc)

	return panel


func _portrait(hero_name: String) -> Control:
	var slot := TextureRect.new()
	slot.custom_minimum_size = Vector2(PORTRAIT_W, PORTRAIT_H)
	slot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	slot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var skins := HeroData.skins(hero_name)
	if not skins.is_empty():
		var path := String((skins[0] as Dictionary).get("texture", ""))
		if path != "" and ResourceLoader.exists(path):
			slot.texture = load(path)
	slot.tooltip_text = String((skins[0] as Dictionary).get("name", "")) if not skins.is_empty() else ""
	return slot
