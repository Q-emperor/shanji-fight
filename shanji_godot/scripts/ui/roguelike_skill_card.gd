extends Button
class_name RogueSkillCard

## 肉鸽技能预设页的卡牌：深墨底 + 职业/技能色徽记 + 书法字印。
## 参考卡牌式布局，但配色和纹样统一走山鸡杀的墨蓝鎏金风格。

var card_data: Dictionary = {}
var skill_type := "skill"
var accent := Color("#4da3ff")
var selected := false
var equipped := false
var compact := false
var show_name := true
var _hovered := false
var _down := false
var payload_id := ""
var payload_type := "skill"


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
		_down = false
		queue_redraw())
	button_down.connect(func():
		_down = true
		queue_redraw())
	button_up.connect(func():
		_down = false
		queue_redraw())
	queue_redraw()


func setup(data: Dictionary, type: String, color: Color, compact_mode := false) -> void:
	card_data = data
	skill_type = type
	payload_id = String(data.get("id", ""))
	payload_type = type
	accent = color
	compact = compact_mode
	tooltip_text = String(data.get("name", ""))
	queue_redraw()


func _get_drag_data(_at_position: Vector2) -> Variant:
	if payload_id == "" or bool(card_data.get("base", false)):
		return null
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var preview := RogueSkillCard.new()
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.focus_mode = Control.FOCUS_NONE
	preview.size = Vector2(92, 128)
	preview.position = -preview.size * 0.5
	preview.setup(card_data, skill_type, accent, false)
	preview.set_card_state(true, equipped)
	preview.modulate.a = 0.92
	holder.add_child(preview)
	set_drag_preview(holder)
	return {"rl_skill_id": payload_id, "rl_skill_type": payload_type}


func set_card_state(is_selected: bool, is_equipped: bool) -> void:
	selected = is_selected
	equipped = is_equipped
	queue_redraw()


func _draw() -> void:
	if size.x <= 2.0 or size.y <= 2.0:
		return
	var rect := Rect2(Vector2(1.5, 1.5), size - Vector2(3, 3))
	var radius := 8 if not compact else 6
	var glow_on := selected or equipped
	var card_bg := Color(0.035, 0.055, 0.095, 0.98)
	var base := StyleBoxFlat.new()
	base.bg_color = card_bg
	base.border_color = GameTheme.GOLD if selected else (accent.lightened(0.15) if equipped else Color(accent.r, accent.g, accent.b, 0.55))
	base.set_border_width_all(2 if selected else 1)
	base.set_corner_radius_all(radius)
	if glow_on:
		base.shadow_color = Color(accent.r, accent.g, accent.b, 0.28 if not selected else 0.42)
		base.shadow_size = 7 if not compact else 4
	draw_style_box(base, rect)

	var inner := rect.grow(-3.0)
	if inner.size.x > 4.0 and inner.size.y > 4.0:
		var top_h := inner.size.y * 0.46
		draw_rect(Rect2(inner.position, Vector2(inner.size.x, top_h)), Color(accent.r, accent.g, accent.b, 0.16))
		draw_rect(Rect2(inner.position + Vector2(0, top_h), Vector2(inner.size.x, 2)), Color(accent.r, accent.g, accent.b, 0.25))
		var corner := 10.0 if not compact else 6.0
		var corner_col := Color(GameTheme.GOLD.r, GameTheme.GOLD.g, GameTheme.GOLD.b, 0.62)
		# 四角折线纹
		for sx in [inner.position.x, inner.end.x]:
			for sy in [inner.position.y, inner.end.y]:
				var dx := corner if sx == inner.position.x else -corner
				var dy := corner if sy == inner.position.y else -corner
				draw_line(Vector2(sx, sy), Vector2(sx + dx, sy), corner_col, 1.2)
				draw_line(Vector2(sx, sy), Vector2(sx, sy + dy), corner_col, 1.2)

		var cx := size.x * 0.5
		var cy := size.y * (0.40 if show_name else 0.5)
		if compact:
			cy = size.y * (0.40 if show_name else 0.5)
		var ring_r := minf(size.x, size.y) * (0.23 if compact else 0.27)
		draw_arc(Vector2(cx, cy), ring_r, 0.0, TAU, 30, Color(accent.lightened(0.2), 0.78), 2.0, true)
		draw_arc(Vector2(cx, cy), ring_r * 0.78, 0.0, TAU, 24, Color(accent.lightened(0.1), 0.34), 1.0, true)
		_draw_ornament(Vector2(cx, cy), ring_r * 1.18, accent)

		var nm := String(card_data.get("name", ""))
		var glyph := nm.substr(0, 1) if nm != "" else "?"
		var glyph_size := int(minf(size.x, size.y) * (0.30 if compact else 0.32))
		_draw_center_text(glyph, Rect2(0, cy - glyph_size * 0.82, size.x, glyph_size * 1.7),
			glyph_size, Color(0.96, 0.93, 0.84, 0.95), accent)

		# 类型角标
		var badge_txt := "战" if skill_type == "skill" else "秘"
		var badge_bg := accent.darkened(0.25) if skill_type == "skill" else Color("#6f5a2e")
		var bsize := 18.0 if compact else 22.0
		var brect := Rect2(6.0, 6.0, bsize, bsize)
		var bsb := StyleBoxFlat.new()
		bsb.bg_color = Color(badge_bg.r, badge_bg.g, badge_bg.b, 0.92)
		bsb.border_color = Color(0.96, 0.90, 0.72, 0.55)
		bsb.set_border_width_all(1)
		bsb.set_corner_radius_all(3)
		draw_style_box(bsb, brect)
		_draw_center_text(badge_txt, brect, int(12 if not compact else 10), Color("#f6edd8"))

		# 右上角状态 / 冷却
		if skill_type == "skill":
			var cd_txt := "%.1fs" % float(card_data.get("cd", 0.0))
			if not compact:
				var cd_size := 10
				draw_string(GameTheme.ui_font(), Vector2(rect.position.x, rect.position.y + 18.0),
					cd_txt, HORIZONTAL_ALIGNMENT_RIGHT, rect.size.x - 9.0, cd_size, Color(0.82, 0.88, 0.95, 0.85))
		if equipped:
			var star_c := Vector2(size.x - 13.0, 13.0)
			var star_r := 5.0 if not compact else 4.0
			var pts := PackedVector2Array([
				star_c + Vector2(0, -star_r), star_c + Vector2(star_r * 0.45, -star_r * 0.35),
				star_c + Vector2(star_r, 0), star_c + Vector2(star_r * 0.45, star_r * 0.35),
				star_c + Vector2(0, star_r), star_c + Vector2(-star_r * 0.45, star_r * 0.35),
				star_c + Vector2(-star_r, 0), star_c + Vector2(-star_r * 0.45, -star_r * 0.35),
			])
			draw_colored_polygon(pts, Color("#ffd865"))

		if selected and not compact:
			var sel_glow := StyleBoxFlat.new()
			sel_glow.bg_color = Color(0, 0, 0, 0)
			sel_glow.border_color = GameTheme.GOLD
			sel_glow.set_border_width_all(2)
			sel_glow.set_corner_radius_all(radius)
			draw_style_box(sel_glow, rect.grow(1.0))

		if show_name:
			var plate_h := 26.0 if compact else 32.0
			var plate := Rect2(rect.position.x, rect.end.y - plate_h, rect.size.x, plate_h)
			draw_rect(plate, Color(0.02, 0.03, 0.055, 0.86))
			draw_line(Vector2(plate.position.x + 7, plate.position.y), Vector2(plate.end.x - 7, plate.position.y),
				Color(accent.r, accent.g, accent.b, 0.50), 1.0)
			var name_size := int(13 if compact else 16)
			if name.length() > 4 and not compact:
				name_size = 13
			_draw_center_text(nm, plate, name_size, Color("#f0ead9"), accent)

	if _hovered or _down:
		var hov := StyleBoxFlat.new()
		hov.bg_color = Color(1, 1, 1, 0.035 if not _down else 0.08)
		hov.border_color = Color(1.0, 0.92, 0.70, 0.42 if not _down else 0.7)
		hov.set_border_width_all(1)
		hov.set_corner_radius_all(radius)
		draw_style_box(hov, rect)


func _draw_ornament(center: Vector2, radius: float, col: Color) -> void:
	var c := Color(col.r, col.g, col.b, 0.62)
	for i in 4:
		var a := PI * 0.25 + PI * 0.5 * float(i)
		var d := Vector2(cos(a), sin(a))
		var p := center + d * radius
		draw_circle(p, 1.8 if not compact else 1.3, c)
		draw_line(center + d * (radius - 4.0), p, Color(col.r, col.g, col.b, 0.35), 1.0)


func _draw_center_text(text: String, box: Rect2, font_size: int, color: Color, shadow := Color(0, 0, 0, 0)) -> void:
	var font := GameTheme.ui_font()
	var asc := font.get_ascent(font_size)
	var desc := font.get_descent(font_size)
	var baseline := box.position.y + (box.size.y - asc - desc) * 0.5 + asc
	if shadow.a > 0.0:
		draw_string(font, Vector2(box.position.x + 1.0, baseline + 1.0), text,
			HORIZONTAL_ALIGNMENT_CENTER, box.size.x, font_size, Color(0, 0, 0, shadow.a))
	draw_string(font, Vector2(box.position.x, baseline), text,
		HORIZONTAL_ALIGNMENT_CENTER, box.size.x, font_size, color)
