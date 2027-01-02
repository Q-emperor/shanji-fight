extends Control
class_name CardPile

## 桌面左下角的牌堆 / 弃牌堆：一摞错开的牌 + 底部数字。
## 数字用 tween 滚动，摸牌时牌堆掉数、弃牌时弃牌堆涨数，
## 再配 fx 层的飞牌和落牌那一下，玩家才看得见「牌从哪来、往哪去、最后落在哪儿」。

## 以原弃牌堆的 60×80 为基准放大 30%，摸牌堆与弃牌堆等大。
const FACE_SIZE := Vector2(78, 104)
const RADIUS := 5.0
const DETAIL := 6
## 每往下一层，牌背往左上错开这么多像素：三层的错位就够读出「这是一摞」。
const SKEW := 3.0
const LAYERS := 3
const BADGE_H := 15.0

const BACK := Color("#1d3a2c")
const BACK_EDGE := Color("#c8a94a")
const FACE := Color("#efe9d8")
const FACE_EDGE := Color("#8a7a4a")

## 落牌那一下的时长：牌歪着砸下来、再摆正，比「数字 +1」读得清楚。
const SETTLE := 0.26
const SETTLE_TILT := 0.17
const SETTLE_POP := 0.14

## 弃牌堆要把最近一张画成真正的牌，牌堆只画牌背。
var single_back := false
var face_up := false

var _count := 0
var _shown := 0
## 堆顶那张牌：本地引擎给完整字典（含花色点数），联机只给名字，缺的就什么都不画。
var _top: Dictionary = {}
var _top_name := ""
var _roll: Tween
var _pop: Tween
var _settle: Tween
var _settle_t := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = FACE_SIZE


## 牌堆计数变化时有短暂的弹跳缩放。摸牌和弃牌都按静止时的牌面定位。
func face_origin() -> Vector2:
	return get_parent_control().global_position + position


func _ready() -> void:
	var cfg := get_node_or_null("/root/Settings")
	if cfg != null:
		cfg.connect("settings_changed", _on_setting_changed)


func make_face_up() -> void:
	face_up = true
	queue_redraw()


func _on_setting_changed(key: String) -> void:
	if key == "card_skin":
		queue_redraw()


## 牌背/牌面的纸色取自当前皮肤，认不出来落回默认色。
func _palette() -> Dictionary:
	var skin := Skins.current_card()
	return {"back": skin.get("back", BACK), "back_edge": skin.get("back_edge", BACK_EDGE),
			"face": skin.get("top", FACE), "face_edge": skin.get("back_edge", FACE_EDGE),
			"pattern": skin.get("pattern", "diamond")}


## 更新数量：数字滚动一段，牌摞轻轻弹一下，让「变了」这件事被看见。
func set_count(n: int, bump := false) -> void:
	n = maxi(0, n)
	var changed := n != _count
	_count = n
	if changed:
		_roll_to(n)
	if changed or bump:
		_pop_scale()
	tooltip_text = _summary()
	queue_redraw()


## 堆顶那张牌。空字典 = 不知道是哪张（联机牌堆内容不下发，或刚被一堆无名牌压住）。
func set_top(card: Dictionary) -> void:
	var name := "" if card.is_empty() else String(card.get("name", ""))
	if name == _top_name and int(card.get("card_id", -1)) == int(_top.get("card_id", -1)):
		return
	_top = card
	_top_name = name
	tooltip_text = _summary()
	queue_redraw()


## 一张牌刚落到这摞上：歪着砸下来再摆正，牌摞跟着沉一下。
func land() -> void:
	if _settle != null and _settle.is_valid():
		_settle.kill()
	_settle = create_tween()
	_settle.tween_method(_set_settle, 1.0, 0.0, SETTLE) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pop_scale()


func _set_settle(v: float) -> void:
	_settle_t = v
	queue_redraw()


func count() -> int:
	return _count


func _summary() -> String:
	if face_up:
		var out := "弃牌堆 %d 张：打出、弃置和判定过的牌都落在这里" % _count
		if _top_name != "":
			## 堆顶这张是「刚刚发生过什么」的唯一线索，改过名的顺手带上原名。
			var origin := CardData.origin_of(_top_name)
			var tail := "（原【%s】）" % origin if origin != "" else ""
			out += "\n堆顶【%s】%s：%s" % [_top_name, tail, CardData.desc_of(_top_name)]
		return out
	return "牌堆 %d 张：摸牌和判定的来源，摸空了会把弃牌堆洗回去" % _count


func _roll_to(n: int) -> void:
	if _roll != null and _roll.is_valid():
		_roll.kill()
	_roll = create_tween()
	_roll.tween_method(_set_shown, float(_shown), float(n), 0.32) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_shown(v: float) -> void:
	_shown = int(round(v))
	queue_redraw()


## 只缩牌摞本身，不动控件矩形：外层是容器布局，改尺寸会把整排控件挤来挤去。
func _pop_scale() -> void:
	pivot_offset = Vector2(size.x / 2.0, size.y)
	if _pop != null and _pop.is_valid():
		_pop.kill()
	scale = Vector2.ONE
	_pop = create_tween()
	_pop.tween_property(self, "scale", Vector2(1.10, 1.10), 0.10)
	_pop.tween_property(self, "scale", Vector2.ONE, 0.22)


func _draw() -> void:
	if single_back:
		_draw_back(Rect2(Vector2.ZERO, FACE_SIZE), 1.0)
		return
	if _count <= 0:
		## 空堆只留一圈虚位：摆一张白牌会让人盯着找「牌呢」。
		var slot := Rect2(Vector2.ZERO, FACE_SIZE).grow(-0.75)
		GameTheme.fill_round_rect(self, slot, RADIUS, Color(0.04, 0.05, 0.09, 0.32), DETAIL)
		GameTheme.stroke_round_rect(self, slot, RADIUS, Color(1, 1, 1, 0.36), 1.5, DETAIL)
		_draw_badge()
		return
	var layers := mini(LAYERS, _count)
	for i in range(layers - 1, -1, -1):
		var off := -Vector2.ONE * SKEW * float(i)
		var rect := Rect2(off, FACE_SIZE)
		# 越靠下的层越暗，叠出厚度；最上面那张才是玩家真正看的牌。
		var shade := 1.0 - 0.34 * float(layers - 1 - i)
		if face_up:
			## 底下那几层只露一条边，画成纸色就够；画三张同名牌反而像三张一样的牌。
			if i == 0:
				_draw_top(rect)
			else:
				_draw_paper(rect, shade)
		else:
			_draw_back(rect, shade)
	_draw_badge()


## 堆顶这张：落牌那零点几秒歪着、放大一点，然后摆正，读起来才是「砸在桌上」。
func _draw_top(rect: Rect2) -> void:
	if _settle_t <= 0.001:
		_draw_card(rect)
		return
	var c := rect.get_center()
	var s := 1.0 + SETTLE_POP * _settle_t
	draw_set_transform(c, SETTLE_TILT * _settle_t, Vector2(s, s))
	_draw_card(Rect2(rect.position - c, rect.size))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 一张能读出来的牌：纸底 + 类型色边 + 左上点数花色 + 中央牌名 + 右上类型角标。
func _draw_card(rect: Rect2) -> void:
	var th := _kind_theme()
	var paper: Color = (_palette()["face"] as Color).lerp(th["top"] as Color, 0.24)
	var border: Color = th["border"]
	var accent: Color = th["accent"]
	GameTheme.fill_round_rect(self, rect, RADIUS, paper, DETAIL)
	GameTheme.stroke_round_rect(self, rect.grow(-1.0), RADIUS - 1.0, border, 1.4, DETAIL)
	## 纸面下缘压一点，免得整张牌在暗桌布上像个发光的方块。
	var bottom := Rect2(Vector2(rect.position.x + 2.0, rect.position.y + rect.size.y * 0.62),
			Vector2(rect.size.x - 4.0, rect.size.y * 0.34))
	GameTheme.fill_round_rect(self, bottom, RADIUS - 2.0, Color(0, 0, 0, 0.05), DETAIL)
	if _top_name == "":
		## 联机只给数量时面上什么都不写：宁可是一摞看不清的牌，也别贴一张早就被压走的旧牌名。
		var f := GameTheme.ui_font()
		draw_circle(rect.get_center(), minf(rect.size.x, rect.size.y) * 0.20,
				Color(accent, 0.18))
		_stamp(f, rect, String(th["badge"]), accent)
		return
	_draw_corner(rect, accent)
	_draw_name(rect, accent)
	draw_string(GameTheme.ui_font(), rect.position + Vector2(57, 18), "弃", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color("#ce2027"))


## 左上角点数 + 花色：弃牌堆上这张离手牌最远，字号仍要给够，不然只能靠猜。
func _draw_corner(rect: Rect2, accent: Color) -> void:
	if not _top.has("suit") or not _top.has("number"):
		return
	var f := GameTheme.ui_font()
	var suit := int(_top.get("suit", -1))
	var ink := GameTheme.SUIT_RED if suit == CardData.Suit.HEARTS or suit == CardData.Suit.DIAMONDS \
			else GameTheme.SUIT_BLACK
	var rank := _rank_label(int(_top.get("number", 0)))
	draw_string(f, Vector2(rect.position.x + 4.0, rect.position.y + 13.0), rank,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
	var variant := CardData.variant_of(_top)
	if variant != "":
		draw_string(f, rect.position + Vector2(4, 27), variant, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, accent)
	draw_string(f, rect.position + Vector2(4, 25 if variant == "" else 41),
			String(GameTheme.SUIT_SYMBOL.get(suit, "?")),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ink)


## 牌名塞在中央：一两个字横着写最大，三四个字先收字号，收不动就折成两行。
func _draw_name(rect: Rect2, accent: Color) -> void:
	var f := GameTheme.ui_font()
	var n := _top_name.length()
	var max_w := rect.size.x - 9.0
	var size_px := clampi(int(max_w / float(n) * 1.5), 9, 19)
	if _name_w(f, _top_name, size_px) > max_w:
		size_px = clampi(int(max_w / float(n) * 1.15), 9, 17)
	var lines: Array[String] = [_top_name]
	if _name_w(f, _top_name, size_px) > max_w:
		## 按半字数断行：五字的【融侨楼废墟】拆成 3+2，字号仍按两字一行给。
		var half := int(ceil(float(n) / 2.0))
		lines = [_top_name.substr(0, half), _top_name.substr(half)]
		size_px = clampi(int(max_w / 2.0 * 0.86), 9, 17)
	var y := rect.get_center().y + 8.0 - float(lines.size() * (size_px + 2) - 2) / 2.0 \
			+ float(size_px)
	for line in lines:
		draw_string(f, Vector2(rect.get_center().x - _name_w(f, line, size_px) / 2.0, y),
				line, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, accent)
		y += float(size_px + 2)


func _name_w(f: Font, text: String, size_px: int) -> float:
	return f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x


## 右上角类型角标：换肤之后也要一眼看出这张是基本、锦囊还是装备。
func _stamp(f: Font, rect: Rect2, badge_text: String, accent: Color) -> void:
	var box := Rect2(Vector2(rect.position.x + rect.size.x - 15.0, rect.position.y + 4.0),
			Vector2(12.0, 12.0))
	GameTheme.fill_round_rect(self, box, 3.0, accent, DETAIL)
	draw_string(f, box.position + Vector2(1.5, 9.5), badge_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.95))


## 牌面类型：本地引擎给 card_type，联机只有名字带过来的 kind，两头都认一下。
func _kind_theme() -> Dictionary:
	var key := String(_top.get("type", ""))
	if key == "" or not GameTheme.TYPE_THEME.has(key):
		match int(_top.get("card_type", -1)):
			CardData.CardType.BASIC:
				key = "基本"
			CardData.CardType.STRATAGEM:
				key = "锦囊"
			CardData.CardType.EQUIPMENT:
				key = "装备"
			_:
				key = ""
	var th: Dictionary = GameTheme.TYPE_THEME.get(key, GameTheme.FALLBACK_THEME)
	return th


## 牌摞里露出来的那几条纸边。
func _draw_paper(rect: Rect2, shade: float) -> void:
	var pal := _palette()
	var face: Color = pal["face"]
	var edge: Color = pal["face_edge"]
	GameTheme.fill_round_rect(self, rect, RADIUS, face * shade, DETAIL)
	GameTheme.stroke_round_rect(self, rect.grow(-1.0), RADIUS - 1.0,
			Color(edge, 0.7 * shade), 1.2, DETAIL)


func _draw_back(rect: Rect2, shade: float) -> void:
	var pal := _palette()
	var back: Color = pal["back"]
	var edge: Color = pal["back_edge"]
	GameTheme.fill_round_rect(self, rect, RADIUS, back * shade, DETAIL)
	GameTheme.stroke_round_rect(self, rect.grow(-1.0), RADIUS - 1.0,
			Color(edge, 0.75 * shade), 1.2, DETAIL)
	## 中央纹样：和牌面皮肤同一套语言，一眼是「牌」而不是一块色板。
	var c := rect.get_center()
	var r := minf(rect.size.x, rect.size.y) * 0.22
	match String(pal["pattern"]):
		"ring":
			draw_arc(c, r, 0.0, TAU, 20, Color(edge, 0.55 * shade), 1.2, true)
			draw_circle(c, r * 0.30, Color(edge, 0.30 * shade))
		"grid":
			for k in [-1.0, 1.0]:
				draw_line(c + Vector2(-r, -r * k), c + Vector2(r, r * k),
						Color(edge, 0.42 * shade), 1.1, true)
			draw_circle(c, r * 0.24, Color(edge, 0.28 * shade))
		_:
			var diamond := PackedVector2Array([
					c + Vector2(0, -r), c + Vector2(r * 0.8, 0),
					c + Vector2(0, r), c + Vector2(-r * 0.8, 0), c + Vector2(0, -r)])
			draw_polyline(diamond, Color(edge, 0.55 * shade), 1.2)
			draw_circle(c, r * 0.30, Color(edge, 0.30 * shade))


func _rank_label(number: int) -> String:
	if number == 1:
		return "A"
	return String({11: "J", 12: "Q", 13: "K"}.get(number, str(number)))


## 数字钉在牌摞下沿：牌背再花也不挡计数。
func _draw_badge() -> void:
	var f := GameTheme.ui_font()
	var text := str(_shown)
	var size_px := GameTheme.FONT_SIZE_SMALL
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x + 12.0
	var rect := Rect2(Vector2((size.x - w) * 0.5, size.y - BADGE_H - 2.0), Vector2(minf(w, size.x - 4.0), BADGE_H - 2.0))
	GameTheme.fill_round_rect(self, rect, 4.0, Color(0.04, 0.05, 0.09, 0.88), DETAIL)
	var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	draw_string(f, Vector2(rect.get_center().x - tw / 2.0, rect.position.y + 11.5), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, GameTheme.GOLD)
