extends Button
class_name RogueEquipCard

## 肉鸽装备牌：深墨底 + 品质色边框/光晕 + 槽位字印 + 主/副词条摘要。
## 用于装备强化页的轮播选择与强化详情。

var item: Dictionary = {}
var highlighted := false
var compact_view := false
var empty_slot := ""
var footer_text := ""
var _hovered := false


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = true
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	mouse_entered.connect(func():
		_hovered = true
		queue_redraw())
	mouse_exited.connect(func():
		_hovered = false
		queue_redraw())
	queue_redraw()


func setup(item_data: Dictionary, is_highlighted: bool = false, compact: bool = false, footer: String = "") -> void:
	item = item_data
	highlighted = is_highlighted
	compact_view = compact
	footer_text = footer
	empty_slot = ""
	queue_redraw()


## 空装备槽：空白卡牌 + 中央加号，点击后打开装备替换面板。
func setup_empty(slot: String) -> void:
	item = {}
	highlighted = false
	compact_view = false
	footer_text = ""
	empty_slot = slot
	queue_redraw()


func _draw() -> void:
	if size.x < 4.0 or size.y < 4.0:
		return
	var w := size.x
	var h := size.y
	var s := minf(w / 240.0, h / 340.0)
	if empty_slot != "":
		_draw_empty_card(w, h, s)
		return
	if item.is_empty():
		return
	var rar_color := Color(String(item.get("color", "e8eef5")))
	var font := GameTheme.ui_font()
	var bg_box := StyleBoxFlat.new()
	bg_box.bg_color = Color(0.038, 0.058, 0.094, 0.98)
	bg_box.border_color = GameTheme.GOLD if highlighted else rar_color
	bg_box.set_border_width_all(3 if highlighted else 2)
	bg_box.set_corner_radius_all(int(round(9.0 * s)))
	if highlighted or _hovered:
		bg_box.shadow_color = Color(rar_color.r, rar_color.g, rar_color.b, 0.42 if highlighted else 0.26)
		bg_box.shadow_size = 16 if highlighted else 9
	draw_style_box(bg_box, Rect2(2, 2, w - 4, h - 4))

	var inner := Rect2(Vector2(9, 9) * s, Vector2(w - 18 * s, h - 18 * s))
	var inner_box := StyleBoxFlat.new()
	inner_box.bg_color = Color(0, 0, 0, 0)
	inner_box.border_color = Color(0.92, 0.84, 0.62, 0.30)
	inner_box.set_border_width_all(1)
	inner_box.set_corner_radius_all(int(round(5.0 * s)))
	draw_style_box(inner_box, inner)

	var top_h := h * 0.57
	draw_rect(Rect2(inner.position.x + 2 * s, inner.position.y + 2 * s,
		inner.size.x - 4 * s, top_h - 6 * s), Color(rar_color.r, rar_color.g, rar_color.b, 0.13))

	# 四角折线纹
	var corner := 11.0 * s
	var corner_col := Color(0.92, 0.84, 0.62, 0.55)
	for sx in [inner.position.x, inner.end.x]:
		for sy in [inner.position.y, inner.end.y]:
			var dx := corner if sx == inner.position.x else -corner
			var dy := corner if sy == inner.position.y else -corner
			draw_line(Vector2(sx, sy), Vector2(sx + dx, sy), corner_col, 1.2 * s)
			draw_line(Vector2(sx, sy), Vector2(sx, sy + dy), corner_col, 1.2 * s)

	# 左上槽位角标
	var slot := String(item.get("slot", ""))
	var slot_short := String(RoguelikeData.EQUIP_SLOT_NAMES.get(slot, "装")).substr(0, 1)
	var badge_size := 25.0 * s
	var badge_rect := Rect2(inner.position.x + 6 * s, inner.position.y + 6 * s, badge_size, badge_size)
	var badge_box := StyleBoxFlat.new()
	badge_box.bg_color = Color(rar_color.r * 0.42, rar_color.g * 0.42, rar_color.b * 0.42, 0.95)
	badge_box.border_color = Color(rar_color.lightened(0.25), 0.85)
	badge_box.set_border_width_all(1)
	badge_box.set_corner_radius_all(int(round(4.0 * s)))
	draw_style_box(badge_box, badge_rect)
	_draw_text_center(font, slot_short, badge_rect, int(round(14.0 * s)), Color("#f6edd8"))

	# 右上强化等级
	var level := RoguelikeData.enhance_level(item)
	var lv_txt := "+%d" % level if level > 0 else "未强化"
	var lv_col := GameTheme.GOLD if level > 0 else Color(0.72, 0.78, 0.86, 0.55)
	draw_string(font, Vector2(inner.position.x, inner.position.y + 24 * s), lv_txt,
		HORIZONTAL_ALIGNMENT_RIGHT, inner.size.x - 8 * s, int(round(11.0 * s)), lv_col)

	# 中央字印圆环
	var center := Vector2(w * 0.5, inner.position.y + top_h * 0.5)
	var ring_r := minf(w, h) * 0.185
	draw_circle(center, ring_r * 1.22, Color(rar_color.r, rar_color.g, rar_color.b, 0.07))
	draw_arc(center, ring_r, 0.0, TAU, 40, Color(rar_color.r, rar_color.g, rar_color.b, 0.86), 2.2 * s, true)
	draw_arc(center, ring_r * 0.79, 0.0, TAU, 32, Color(rar_color.r, rar_color.g, rar_color.b, 0.32), 1.1 * s, true)
	for dir in [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]:
		var p: Vector2 = center + dir * ring_r * 1.16
		var d := 4.2 * s
		var side := Vector2(-dir.y, dir.x) * d * 0.55
		draw_colored_polygon(PackedVector2Array([p + dir * d, p + side, p - dir * d, p - side]),
			Color(rar_color.r, rar_color.g, rar_color.b, 0.85))
	var nm := String(item.get("name", "?"))
	var glyph := nm.substr(0, 1) if nm != "" else "?"
	var glyph_size := int(round(minf(w, h) * 0.23))
	var glyph_rect := Rect2(0, center.y - glyph_size * 0.95, w, glyph_size * 1.9)
	_draw_text_center(font, glyph, glyph_rect, glyph_size, Color(0.96, 0.93, 0.84, 0.96),
		Color(rar_color.r, rar_color.g, rar_color.b, 0.55))

	# 下半信息区
	var bottom_y := inner.position.y + top_h
	draw_line(Vector2(inner.position.x + 8 * s, bottom_y),
		Vector2(inner.end.x - 8 * s, bottom_y), Color(rar_color.r, rar_color.g, rar_color.b, 0.28), 1.0 * s)
	var cls_txt := "通用"
	if String(item.get("class_id", "")) != "":
		cls_txt = RoguelikeData.class_name_of(String(item.get("class_id", "")))
	var slot_name := String(RoguelikeData.EQUIP_SLOT_NAMES.get(slot, slot))
	draw_string(font, Vector2(inner.position.x + 10 * s, bottom_y + 17 * s),
		"%s · %s" % [slot_name, cls_txt], HORIZONTAL_ALIGNMENT_LEFT, inner.size.x - 20 * s,
		int(round(10.0 * s)), Color(0.72, 0.79, 0.86, 0.75))

	var name_size := int(round(22.0 * s))
	var name_w := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x
	while name_w > inner.size.x - 18 * s and name_size > 10:
		name_size -= 1
		name_w = font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x
	_draw_text_center(font, nm, Rect2(inner.position.x, bottom_y + 30 * s, inner.size.x, 28 * s),
		name_size, Color(0.96, 0.93, 0.84, 0.97))

	if highlighted:
		var star_c := Vector2(w - 18 * s, 18 * s)
		draw_circle(star_c, 2.6 * s, GameTheme.GOLD)

	if compact_view:
		# 轮播常态只展示强化次数，词条留给点击后的详情弹窗
		var cnt_rect := Rect2(inner.position.x + 14 * s, bottom_y + 56 * s, inner.size.x - 28 * s, 58 * s)
		var cnt_box := StyleBoxFlat.new()
		cnt_box.bg_color = Color(rar_color.r, rar_color.g, rar_color.b, 0.08)
		cnt_box.border_color = Color(rar_color.r, rar_color.g, rar_color.b, 0.55)
		cnt_box.set_border_width_all(1)
		cnt_box.set_corner_radius_all(int(round(5.0 * s)))
		draw_style_box(cnt_box, cnt_rect)
		_draw_text_center(font, "强化次数", Rect2(cnt_rect.position.x, cnt_rect.position.y + 2 * s,
			cnt_rect.size.x, 17 * s), int(round(9.0 * s)), Color(0.70, 0.76, 0.84, 0.72))
		var enh_txt := "+%d / %d" % [level, RoguelikeData.MAX_ENHANCE]
		_draw_text_center(font, enh_txt, Rect2(cnt_rect.position.x, cnt_rect.position.y + 18 * s,
			cnt_rect.size.x, 36 * s), int(round(21.0 * s)),
			GameTheme.GOLD if level > 0 else Color("#e8ddc4"))
		_draw_text_center(font, "点击查看详情", Rect2(inner.position.x, h - 26 * s, inner.size.x, 20 * s),
			int(round(9.0 * s)), Color(0.65, 0.72, 0.80, 0.55))
	else:
		var entries: Array = RoguelikeData.affix_entries(item)
		for i in range(mini(entries.size(), 2)):
			var entry: Dictionary = entries[i]
			var kind := String(entry.get("kind", ""))
			var tag_txt := String(entry.get("label", ""))
			var val_txt := String(entry.get("text", ""))
			var tag_size_i := int(round((10.0 if kind == "main" else 9.0) * s))
			var val_size_i := int(round((13.0 if kind == "main" else 11.0) * s))
			var y_base := bottom_y + (66.0 if i == 0 else 88.0) * s
			_draw_tagged_center(font, w, y_base, tag_txt, val_txt, tag_size_i, val_size_i,
				GameTheme.GOLD if kind == "main" else Color(0.70, 0.76, 0.84, 0.72),
				Color("#efe6d2") if kind == "main" else Color("#c4cfdc"))

		# 底部留白
		var footer := footer_text
		if footer == "":
			footer = "装备牌 · 点击查看"
			if not highlighted:
				footer = "点击切换"
		_draw_text_center(font, footer, Rect2(inner.position.x, h - 26 * s, inner.size.x, 20 * s),
			int(round(9.0 * s)), Color(0.65, 0.72, 0.80, 0.50))


func _draw_empty_card(w: float, h: float, s: float) -> void:
	var font := GameTheme.ui_font()
	var accent := Color(0.62, 0.72, 0.82, 0.80 if _hovered else 0.50)
	var bg_box := StyleBoxFlat.new()
	bg_box.bg_color = Color(0.030, 0.046, 0.072, 0.90 if _hovered else 0.78)
	bg_box.border_color = Color(0.50, 0.60, 0.70, 0.20)
	bg_box.set_border_width_all(1)
	bg_box.set_corner_radius_all(int(round(9.0 * s)))
	draw_style_box(bg_box, Rect2(2, 2, w - 4, h - 4))
	# 虚线空白牌框
	var edge := Rect2(6 * s, 6 * s, w - 12 * s, h - 12 * s)
	var dash_col := Color(accent.r, accent.g, accent.b, 0.72 if _hovered else 0.42)
	var dash := 9.0 * s
	draw_dashed_line(edge.position, Vector2(edge.end.x, edge.position.y), dash_col, 1.6 * s, dash)
	draw_dashed_line(Vector2(edge.end.x, edge.position.y), edge.end, dash_col, 1.6 * s, dash)
	draw_dashed_line(edge.end, Vector2(edge.position.x, edge.end.y), dash_col, 1.6 * s, dash)
	draw_dashed_line(Vector2(edge.position.x, edge.end.y), edge.position, dash_col, 1.6 * s, dash)
	var inner := Rect2(Vector2(13, 13) * s, Vector2(w - 26 * s, h - 26 * s))
	var corner := 11.0 * s
	var corner_col := Color(0.92, 0.84, 0.62, 0.36 if not _hovered else 0.58)
	for sx in [inner.position.x, inner.end.x]:
		for sy in [inner.position.y, inner.end.y]:
			var dx := corner if sx == inner.position.x else -corner
			var dy := corner if sy == inner.position.y else -corner
			draw_line(Vector2(sx, sy), Vector2(sx + dx, sy), corner_col, 1.2 * s)
			draw_line(Vector2(sx, sy), Vector2(sx, sy + dy), corner_col, 1.2 * s)
	# 左上槽位角标
	var slot_name := String(RoguelikeData.EQUIP_SLOT_NAMES.get(empty_slot, empty_slot))
	var slot_short := slot_name.substr(0, 1) if slot_name != "" else "装"
	var badge_size := 25.0 * s
	var badge_rect := Rect2(inner.position.x + 4 * s, inner.position.y + 4 * s, badge_size, badge_size)
	var badge_box := StyleBoxFlat.new()
	badge_box.bg_color = Color(0.12, 0.17, 0.23, 0.85)
	badge_box.border_color = Color(0.62, 0.72, 0.82, 0.42)
	badge_box.set_border_width_all(1)
	badge_box.set_corner_radius_all(int(round(4.0 * s)))
	draw_style_box(badge_box, badge_rect)
	_draw_text_center(font, slot_short, badge_rect, int(round(14.0 * s)), Color(0.82, 0.88, 0.94, 0.90))
	draw_string(font, Vector2(inner.position.x, inner.position.y + 24 * s), "空槽位",
		HORIZONTAL_ALIGNMENT_RIGHT, inner.size.x - 8 * s, int(round(11.0 * s)), Color(0.66, 0.74, 0.84, 0.62))
	# 中央加号
	var center := Vector2(w * 0.5, h * 0.46)
	var plus_r := minf(w, h) * 0.15
	var glow_col := Color(0.62, 0.74, 0.86, 0.12 if _hovered else 0.06)
	draw_circle(center, plus_r * 1.55, glow_col)
	draw_arc(center, plus_r, 0.0, TAU, 48, Color(accent.r, accent.g, accent.b, 0.55 if _hovered else 0.34), 1.6 * s, true)
	var arm := plus_r * 0.56
	var plus_col := Color(0.86, 0.91, 0.96, 0.86 if _hovered else 0.62)
	draw_line(center - Vector2(arm, 0), center + Vector2(arm, 0), plus_col, 5.0 * s, true)
	draw_line(center - Vector2(0, arm), center + Vector2(0, arm), plus_col, 5.0 * s, true)
	draw_circle(center, 2.2 * s, Color(0.92, 0.84, 0.62, 0.72))
	# 槽位名与提示
	_draw_text_center(font, slot_name, Rect2(0, h * 0.66, w, 30 * s),
		int(round(17.0 * s)), Color(0.86, 0.91, 0.96, 0.86))
	_draw_text_center(font, "尚未装备 · 点击选择装备", Rect2(0, h * 0.66 + 30 * s, w, 20 * s),
		int(round(10.0 * s)), Color(0.64, 0.72, 0.82, 0.66))
	_draw_text_center(font, "＋ 空白装备槽", Rect2(0, h - 30 * s, w, 18 * s),
		int(round(9.0 * s)), Color(0.62, 0.70, 0.80, 0.45))


func _draw_text_center(font: Font, text: String, rect: Rect2, font_size: int, color: Color,
		shadow_color: Color = Color(0, 0, 0, 0)) -> void:
	if text == "" or font_size <= 0:
		return
	var ascent := font.get_ascent(font_size)
	var descent := font.get_descent(font_size)
	var base_y := rect.position.y + (rect.size.y - (ascent + descent)) * 0.5 + ascent
	if shadow_color.a > 0.0:
		draw_string(font, Vector2(rect.position.x + 1.5, base_y + 2.0), text,
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, shadow_color)
	draw_string(font, Vector2(rect.position.x, base_y), text,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, color)


func _draw_tagged_center(font: Font, width: float, base_y: float, tag_txt: String, val_txt: String,
		tag_size: int, val_size: int, tag_col: Color, val_col: Color) -> void:
	var tag_w := font.get_string_size(tag_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_size).x
	var gap := 6.0
	var val_w := font.get_string_size(val_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, val_size).x
	var start_x := (width - (tag_w + gap + val_w)) * 0.5
	var tag_ascent := font.get_ascent(tag_size)
	var tag_desc := font.get_descent(tag_size)
	var val_ascent := font.get_ascent(val_size)
	var val_desc := font.get_descent(val_size)
	var tag_y := base_y - (tag_ascent + tag_desc) * 0.5 + tag_ascent
	var val_y := base_y - (val_ascent + val_desc) * 0.5 + val_ascent
	draw_string(font, Vector2(start_x, tag_y), tag_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_size, tag_col)
	draw_string(font, Vector2(start_x + tag_w + gap, val_y), val_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, val_size, val_col)
