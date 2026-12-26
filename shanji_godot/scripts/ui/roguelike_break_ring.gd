extends Control

## 破局者强化页中央圆环：职业图形 + 攻击/防御/生命三个实心节点。
## 支持点击/悬停选择、持续旋转的刻度与流光、选中脉冲、强化爆发动画。
## 由页面在属性升级后调用 play_upgrade() 播放一圈能量爆发。

const DATA := preload("res://scripts/roguelike/roguelike_data.gd")
const GOLD := Color("#f0c040")
const CYAN := Color("#8fd3e8")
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
var _t := 0.0
var _select_pulse := 0.0
var _intro_t := 0.0
var _burst_t := 0.0
var _burst_stat := ""
var _flash_t := 0.0


func _ready() -> void:
	_font = GameTheme.ui_font()
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	if not resized.is_connected(queue_redraw):
		resized.connect(queue_redraw)
	mouse_exited.connect(func():
		_hovered = ""
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		queue_redraw())
	set_process(true)


func _process(delta: float) -> void:
	if not visible or not is_visible_in_tree():
		return
	_t += delta
	if _select_pulse > 0.0:
		_select_pulse = maxf(0.0, _select_pulse - delta / 0.80)
	if _intro_t < 1.0:
		_intro_t = minf(1.0, _intro_t + delta / 0.85)
	if _burst_t > 0.0:
		_burst_t = maxf(0.0, _burst_t - delta / 1.15)
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - delta / 0.65)
	queue_redraw()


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


func set_selected(stat: String, animate: bool = true) -> void:
	if not DATA.BREAK_STAT_KEYS.has(stat):
		return
	selected_stat = stat
	if animate:
		_select_pulse = 1.0
	queue_redraw()


func play_intro() -> void:
	_intro_t = 0.0
	_select_pulse = 1.0
	queue_redraw()


func play_upgrade(stat: String) -> void:
	if not DATA.BREAK_STAT_KEYS.has(stat):
		stat = selected_stat
	_burst_stat = stat
	_burst_t = 1.0
	_flash_t = 1.0
	_select_pulse = 1.0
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
		var cursor := Control.CURSOR_POINTING_HAND if s != "" else Control.CURSOR_ARROW
		if mouse_default_cursor_shape != cursor:
			mouse_default_cursor_shape = cursor
		if s != _hovered:
			_hovered = s
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var picked := _stat_at(event.position)
		if picked != "":
			select_pulse_at(picked)
			stat_selected.emit(picked)
			accept_event()


func select_pulse_at(stat: String) -> void:
	if DATA.BREAK_STAT_KEYS.has(stat):
		_set_selected_visual(stat)


func _set_selected_visual(stat: String) -> void:
	selected_stat = stat
	_select_pulse = 1.0
	queue_redraw()


func _draw() -> void:
	if _font == null:
		_font = GameTheme.ui_font()
	var layout := _node_layout()
	var c: Vector2 = layout["center"]
	var r: float = layout["radius"]
	var nr := _node_radius()
	var intro := 1.0 - pow(1.0 - _intro_t, 3.0)
	# ---- 外环与旋转刻度 ----
	draw_arc(c, r, 0.0, TAU, 96, Color(GOLD, 0.52), 2.0, true)
	draw_arc(c, r * 0.985, 0.0, TAU, 96, Color(GOLD, 0.16 + 0.05 * sin(_t * 1.4)), 7.0, true)
	var tick_rot := _t * 0.055
	for i in 48:
		var a := TAU * float(i) / 48.0 + tick_rot
		var major := i % 6 == 0
		var p0 := c + Vector2(cos(a), sin(a)) * (r + 2.0)
		var p1 := c + Vector2(cos(a), sin(a)) * (r + (12.0 if major else 6.0))
		draw_line(p0, p1, Color(GOLD, 0.55 if major else 0.30), 1.6 if major else 1.0, true)
	# 逆向旋转的虚线内环
	var dash_rot := -_t * 0.085
	for i in 34:
		var a0 := TAU * float(i) / 34.0 + dash_rot
		var a1 := a0 + TAU / 34.0 * 0.42
		draw_arc(c, r * 0.78, a0, a1, 4, Color(GOLD, 0.26 + 0.06 * sin(_t * 1.1 + float(i))), 1.2, true)
	# 沿外环滑动的流光彗尾
	var head_a := -PI * 0.5 + _t * 0.62
	for k in 22:
		var seg_a := head_a - float(k) * 0.036
		var seg_alpha := pow(1.0 - float(k) / 22.0, 2.2) * 0.62
		draw_arc(c, r * 0.992, seg_a - 0.040, seg_a + 0.040, 5,
				Color(GOLD.lightened(0.22), seg_alpha), 3.1, true)
	var head_pos := c + Vector2(cos(head_a), sin(head_a)) * r * 0.992
	draw_circle(head_pos, 9.0, Color(GOLD.lightened(0.25), 0.14))
	draw_circle(head_pos, 3.4, Color(1.0, 0.95, 0.76, 0.95))
	# 轨道光点
	for i in 3:
		var ma := _t * 0.26 + TAU * float(i) / 3.0
		var mp := c + Vector2(cos(ma), sin(ma)) * r * 0.88
		var pulse := 0.45 + 0.45 * sin(_t * 1.8 + float(i) * 2.1)
		draw_circle(mp, 4.6, Color(CYAN.r, CYAN.g, CYAN.b, 0.10 * pulse))
		draw_circle(mp, 1.8 + 0.6 * pulse, Color(CYAN.lightened(0.25), 0.55 + 0.35 * pulse))
	# ---- 中心圆 ----
	var core_r := r * 0.50
	draw_circle(c, core_r + 15.0 + 2.5 * sin(_t * 1.7), Color(class_color, 0.055))
	draw_circle(c, core_r, Color(0.022, 0.046, 0.075, 0.94))
	# 核心双旋转弧
	draw_arc(c, core_r + 4.0, _t * 0.36, _t * 0.36 + PI * 0.82, 40, Color(class_color, 0.62), 2.2, true)
	draw_arc(c, core_r + 4.0, _t * 0.36 + PI, _t * 0.36 + PI * 1.62, 40, Color(GOLD, 0.38), 1.8, true)
	draw_arc(c, core_r, 0.0, TAU, 72, Color(class_color, 0.45), 1.4, true)
	draw_arc(c, core_r + 8.5, 0.0, TAU, 72, Color(GOLD, 0.14 + 0.06 * sin(_t * 2.0)), 1.0, true)
	# 总强化次数的进度弧（外圈上方起，顺时针）
	var total_up := int(counts.get("atk", 0)) + int(counts.get("def", 0)) + int(counts.get("hp", 0))
	var prog := clampf(float(total_up) / 24.0, 0.0, 1.0)
	if prog > 0.001:
		var start_a := -PI * 0.5
		draw_arc(c, r * 0.70, start_a, start_a + TAU * prog, 64, Color(GOLD, 0.24), 6.0, true)
		draw_arc(c, r * 0.70, start_a, start_a + TAU * prog, 64, Color(GOLD, 0.75), 1.6, true)
	var bob := sin(_t * 1.35) * 2.0
	_draw_class_shape(c + Vector2(0.0, -core_r * 0.28 + bob), core_r * 0.36 * (0.86 + 0.14 * intro), class_color)
	_draw_centered(class_name_text, c + Vector2(0.0, core_r * 0.32), 15, class_color)
	_draw_centered("破局者 Lv.%d" % level, c + Vector2(0.0, core_r * 0.60), 13, GOLD)
	_draw_centered("本职业强化 %d 次" % total_up, c + Vector2(0.0, core_r * 0.84), 10, TEXT_DIM)
	# ---- 三节点 ----
	for stat in DATA.BREAK_STAT_KEYS:
		var pos: Vector2 = layout[stat]
		var dir := (pos - c).normalized()
		var sel: bool = stat == selected_stat
		var hov: bool = stat == _hovered
		var col: Color = GOLD if sel else Color(0.70, 0.77, 0.84, 0.85)
		if hov and not sel:
			col = Color(0.94, 0.97, 1.0, 0.98)
		# 连线
		var line_a := 0.26 if not sel else 0.55 + 0.18 * sin(_t * 2.4)
		draw_line(c + dir * (core_r + 9.0), pos - dir * (nr + 2.0),
				Color(GOLD if sel else col, line_a), 1.3 if not sel else 2.0, true)
		if sel:
			# 沿连线流向节点的能量光点
			for m in 2:
				var ft := fposmod(_t * 0.55 + float(m) * 0.5, 1.0)
				var dot_pos := c + dir * (core_r + 9.0) + (pos - dir * (nr + 2.0) - (c + dir * (core_r + 9.0))) * ft
				draw_circle(dot_pos, 3.8, Color(GOLD.lightened(0.3), 0.22 * (1.0 - absf(ft - 0.5) * 1.6)))
				draw_circle(dot_pos, 1.6, Color(1.0, 0.95, 0.78, 0.9))
		# 选中/悬停光晕与脉冲
		if sel:
			draw_circle(pos, nr + 11.0, Color(GOLD, 0.10 + 0.04 * sin(_t * 2.2)))
			draw_arc(pos, nr + 5.0, 0.0, TAU, 36, Color(GOLD, 0.55), 1.5, true)
			if _select_pulse > 0.0:
				var pp := 1.0 - _select_pulse
				draw_arc(pos, nr + 7.0 + pp * 34.0, 0.0, TAU, 44,
						Color(GOLD.lightened(0.25), 0.55 * _select_pulse), 2.2, true)
		elif hov:
			draw_circle(pos, nr + 7.0, Color(0.85, 0.92, 1.0, 0.06))
		# 节点本体
		var bit := 1.0 + (0.05 * sin(_t * 2.2) if sel else 0.0) + (0.05 if hov else 0.0)
		var nd_r := nr * bit
		draw_circle(pos, nd_r, Color(0.032, 0.060, 0.090, 0.97) if not sel else Color(class_color.darkened(0.55), 0.98))
		draw_arc(pos, nd_r, 0.0, TAU, 40, Color(col, 0.98 if sel else 0.65), 2.4 if sel else 1.5, true)
		var short := String(DATA.BREAK_STAT_NAMES.get(stat, stat)).substr(0, 1)
		_draw_centered(short, pos, 20, GOLD if sel else TEXT)
		var stat_name := String(DATA.BREAK_STAT_NAMES.get(stat, stat))
		var mult_val := float(mults.get(stat, 1.0))
		var val_txt := "×%.2f" % mult_val
		var lvl := int(counts.get(stat, 0))
		if pos.y <= c.y:
			_draw_centered(stat_name, pos + Vector2(0.0, -nr - 40.0), 13, col)
			_draw_centered(val_txt, pos + Vector2(0.0, -nr - 20.0), 14, GOLD if sel else TEXT_DIM)
		else:
			_draw_centered(stat_name, pos + Vector2(0.0, nr + 28.0), 13, col)
			_draw_centered(val_txt, pos + Vector2(0.0, nr + 46.0), 14, GOLD if sel else TEXT_DIM)
			_draw_centered("Lv.%d" % lvl, pos + Vector2(0.0, nr + 63.0), 10, Color(0.65, 0.72, 0.8, 0.75))
		# 强化爆发
		if _burst_t > 0.0 and stat == _burst_stat:
			var bt := 1.0 - _burst_t
			draw_arc(pos, nr + 8.0 + bt * 62.0, 0.0, TAU, 48,
					Color(GOLD.lightened(0.3), 0.75 * _burst_t), 2.8, true)
			draw_arc(pos, nr + 4.0 + bt * 34.0, 0.0, TAU, 40,
					Color(1.0, 1.0, 1.0, 0.4 * _burst_t), 1.6, true)
			for sp in 12:
				var sa := TAU * float(sp) / 12.0 + 0.2
				var p0 := pos + Vector2(cos(sa), sin(sa)) * (nr + 10.0 + bt * 22.0)
				var p1 := pos + Vector2(cos(sa), sin(sa)) * (nr + 18.0 + bt * 46.0)
				draw_line(p0, p1, Color(GOLD.lightened(0.25), 0.7 * _burst_t), 2.0, true)
			_draw_centered("+1", pos + Vector2(0.0, -nr - 26.0 - bt * 34.0), 16,
					Color(1.0, 0.95, 0.72, _burst_t))
	if _flash_t > 0.0:
		draw_arc(c, r * 0.985, 0.0, TAU, 96, Color(1.0, 0.93, 0.72, 0.28 * _flash_t), 5.0, true)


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
