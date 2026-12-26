extends Control

## 破局者强化页中央圆环：职业图形 + 攻击/防御/生命三个节点。
## 节点可点击（与左侧属性列表同步选中），显示当前倍率，升级后数值由页面右侧详情展示。

const DATA := preload("res://scripts/roguelike/roguelike_data.gd")
const GOLD := Color("#f0c040")
const TEXT := Color("#e8eef5")
const TEXT_DIM := Color(0.66, 0.72, 0.78, 1.0)

signal stat_selected(stat: String)

var class_id := "triangle"
var class_shape := "triangle"
var class_name_text := "战士"
var class_color := Color("#e07b2f")
var counts: Dictionary = {"atk": 0, "def": 0, "hp": 0}
var mults: Dictionary = {"atk": 1.25, "def": 1.0, "hp": 1.15}
var selected_stat := "atk"
var level := 1
var _font: Font
var _hovered := ""


func _ready() -> void:
	_font = GameTheme.ui_font()
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if not resized.is_connected(queue_redraw):
		resized.connect(queue_redraw)
	mouse_exited.connect(func():
		_hovered = ""
		queue_redraw())


func setup(cid: String, cls: Dictionary, upgrades: Dictionary, selected: String, all_mults: Dictionary, brk_level: int) -> void:
	class_id = cid
	class_shape = String(cls.get("shape", "triangle"))
	class_name_text = String(cls.get("name", cid))
	class_color = Color(String(cls.get("color", "e07b2f")))
	var row: Dictionary = upgrades.get(cid, {}) if upgrades is Dictionary else {}
	counts = {"atk": int(row.get("atk", 0)), "def": int(row.get("def", 0)), "hp": int(row.get("hp", 0))}
	mults = all_mults
	selected_stat = selected if DATA.BREAK_STAT_KEYS.has(selected) else "atk"
	level = brk_level
	queue_redraw()


func _node_layout() -> Dictionary:
	var c := Vector2(size.x * 0.5, size.y * 0.5)
	var r := minf(size.x * 0.30, size.y * 0.31)
	r = clampf(r, 64.0, 132.0)
	return {
		"center": c,
		"radius": r,
		"atk": c + Vector2(0.0, -r),
		"def": c + Vector2(r * 0.866, r * 0.5),
		"hp": c + Vector2(-r * 0.866, r * 0.5),
	}


func _node_radius() -> float:
	return clampf(minf(size.x, size.y) * 0.06, 18.0, 25.0)


func _stat_at(pos: Vector2) -> String:
	var layout := _node_layout()
	var hit := _node_radius() + 8.0
	for stat in DATA.BREAK_STAT_KEYS:
		if pos.distance_to(layout[stat]) <= hit:
			return stat
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var s := _stat_at(event.position)
		if s != _hovered:
			_hovered = s
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var picked := _stat_at(event.position)
		if picked != "":
			stat_selected.emit(picked)
			accept_event()


func _draw() -> void:
	if _font == null:
		_font = GameTheme.ui_font()
	var layout := _node_layout()
	var c: Vector2 = layout["center"]
	var r: float = layout["radius"]
	var nr := _node_radius()
	# 外环与刻度
	draw_arc(c, r, 0.0, TAU, 96, Color(GOLD, 0.55), 2.0, true)
	draw_arc(c, r * 0.985, 0.0, TAU, 96, Color(GOLD, 0.20), 6.0, true)
	# 虚线内环
	var dash_n := 36
	for i in dash_n:
		var a0 := TAU * float(i) / float(dash_n)
		var a1 := a0 + TAU / float(dash_n) * 0.45
		draw_arc(c, r * 0.78, a0, a1, 4, Color(GOLD, 0.30), 1.2, true)
	for i in 24:
		var a := TAU * float(i) / 24.0
		var p0 := c + Vector2(cos(a), sin(a)) * (r + 2.0)
		var p1 := c + Vector2(cos(a), sin(a)) * (r + (9.0 if i % 6 == 0 else 5.0))
		draw_line(p0, p1, Color(GOLD, 0.55), 1.5, true)
	# 中心圆
	var core_r := r * 0.52
	draw_circle(c, core_r, Color(0.025, 0.05, 0.08, 0.92))
	draw_arc(c, core_r, 0.0, TAU, 72, Color(class_color, 0.55), 2.0, true)
	draw_arc(c, core_r + 5.0, 0.0, TAU, 72, Color(GOLD, 0.18), 1.0, true)
	_draw_class_shape(c + Vector2(0.0, -core_r * 0.28), core_r * 0.36, class_color)
	_draw_centered(class_name_text, c + Vector2(0.0, core_r * 0.34), 15, class_color)
	_draw_centered("破局者 Lv.%d" % level, c + Vector2(0.0, core_r * 0.62), 13, GOLD)
	var total_up := int(counts.get("atk", 0)) + int(counts.get("def", 0)) + int(counts.get("hp", 0))
	_draw_centered("本职业强化 %d 次" % total_up, c + Vector2(0.0, core_r * 0.86), 10, TEXT_DIM)

	for stat in DATA.BREAK_STAT_KEYS:
		var pos: Vector2 = layout[stat]
		var dir := (pos - c).normalized()
		# 从中心圆外沿到节点的连线
		draw_line(c + dir * (core_r + 8.0), pos - dir * nr, Color(GOLD, 0.28), 1.2, true)
		var sel: bool = stat == selected_stat
		var hov: bool = stat == _hovered
		var col := GOLD if sel else Color(0.70, 0.77, 0.84, 0.85)
		if hov and not sel:
			col = Color(0.92, 0.95, 1.0, 0.95)
		if sel:
			draw_circle(pos, nr + 9.0, Color(GOLD, 0.10))
			draw_arc(pos, nr + 5.0, 0.0, TAU, 36, Color(GOLD, 0.55), 1.5, true)
		draw_circle(pos, nr, Color(0.035, 0.065, 0.095, 0.96) if not sel else Color(class_color.darkened(0.55), 0.98))
		draw_arc(pos, nr, 0.0, TAU, 40, Color(col, 0.95 if sel else 0.6), 2.2 if sel else 1.5, true)
		var short := String(DATA.BREAK_STAT_NAMES.get(stat, stat)).substr(0, 1)
		_draw_centered(short, pos, 20, GOLD if sel else TEXT)
		var stat_name := String(DATA.BREAK_STAT_NAMES.get(stat, stat))
		var mult_val := float(mults.get(stat, 1.0))
		var val_txt := "×%.2f" % mult_val
		var lvl := int(counts.get(stat, 0))
		if pos.y <= c.y:
			_draw_centered(stat_name, pos + Vector2(0.0, -nr - 38.0), 13, col)
			_draw_centered(val_txt, pos + Vector2(0.0, -nr - 19.0), 14, GOLD if sel else TEXT_DIM)
		else:
			_draw_centered(stat_name, pos + Vector2(0.0, nr + 27.0), 13, col)
			_draw_centered(val_txt, pos + Vector2(0.0, nr + 45.0), 14, GOLD if sel else TEXT_DIM)
			_draw_centered("Lv.%d" % lvl, pos + Vector2(0.0, nr + 62.0), 10, Color(0.65, 0.72, 0.8, 0.75))


func _draw_centered(text: String, center: Vector2, font_size: int, color: Color) -> void:
	var w := 150.0
	draw_string(_font, Vector2(center.x - w * 0.5, center.y + font_size * 0.36), text,
			HORIZONTAL_ALIGNMENT_CENTER, w, font_size, color)


func _draw_class_shape(center: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	match class_shape:
		"square":
			pts = PackedVector2Array([center + Vector2(-r, -r), center + Vector2(r, -r),
					center + Vector2(r, r), center + Vector2(-r, r)])
		"circle":
			draw_circle(center, r, Color(col, 0.9))
			draw_arc(center, r + 4.0, 0.0, TAU, 40, Color(col, 0.4), 1.5, true)
			return
		"diamond":
			pts = PackedVector2Array([center + Vector2(0.0, -r * 1.15), center + Vector2(r, 0.0),
					center + Vector2(0.0, r * 1.15), center + Vector2(-r, 0.0)])
		_:
			pts = PackedVector2Array([center + Vector2(0.0, -r * 1.05), center + Vector2(r, r * 0.85),
					center + Vector2(-r, r * 0.85)])
	draw_colored_polygon(pts, Color(col, 0.9))
	var outline := PackedVector2Array(pts)
	outline.append(pts[0])
	draw_polyline(outline, Color(col.lightened(0.35), 0.85), 1.5, true)
