extends Control
class_name RogueEquipRing

## 装备强化页的装饰圆环：与破局者圆环同款的金色刻度、流光彗尾、轨道光点与爆发。
## 放在装备牌背后；点击切换装备时脉冲，强化成功时爆发并飘出 +1。

const DATA := preload("res://scripts/roguelike/roguelike_data.gd")
const GOLD := Color("#f0c040")
const CYAN := Color("#8fd3e8")

var rarity_color := Color("#e8eef5")
var _font: Font
var _t := 0.0
var _pulse := 0.0
var _burst_t := 0.0
var _flash_t := 0.0
var _intro_t := 0.0


func _ready() -> void:
	_font = GameTheme.ui_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not resized.is_connected(queue_redraw):
		resized.connect(queue_redraw)
	set_process(true)


func setup(item: Dictionary) -> void:
	if item.is_empty():
		rarity_color = Color("#e8eef5")
	else:
		rarity_color = Color(String(item.get("color", "e8eef5")))
	queue_redraw()


func play_intro() -> void:
	_intro_t = 0.0
	_pulse = 1.0
	queue_redraw()


func play_pulse() -> void:
	_pulse = 1.0
	queue_redraw()


func play_enhance() -> void:
	_burst_t = 1.0
	_flash_t = 1.0
	_pulse = 1.0
	queue_redraw()


func _process(delta: float) -> void:
	if not visible or not is_visible_in_tree():
		return
	_t += delta
	if _intro_t < 1.0:
		_intro_t = minf(1.0, _intro_t + delta / 0.65)
	if _pulse > 0.0:
		_pulse = maxf(0.0, _pulse - delta / 0.75)
	if _flash_t > 0.0:
		_flash_t = maxf(0.0, _flash_t - delta / 0.85)
	if _burst_t > 0.0:
		_burst_t = maxf(0.0, _burst_t - delta / 1.45)
	queue_redraw()


func _rarity_color(alpha: float = 1.0) -> Color:
	return Color(rarity_color.r, rarity_color.g, rarity_color.b, alpha)


func _draw() -> void:
	if _font == null:
		_font = GameTheme.ui_font()
	var min_side := minf(size.x, size.y)
	if min_side < 20.0:
		return
	var c := Vector2(size.x * 0.5, size.y * 0.5)
	var r := min_side * 0.55
	var intro := 1.0 - pow(1.0 - _intro_t, 3.0)
	var glow := 0.62 + 0.38 * intro
	# 光晕
	draw_circle(c, r + 26.0, _rarity_color(0.055 * glow))
	draw_circle(c, r * 0.86, _rarity_color(0.04 * glow))
	# 外环
	draw_arc(c, r, 0.0, TAU, 96, Color(GOLD, 0.48 * glow), 2.0, true)
	draw_arc(c, r * 0.985, 0.0, TAU, 96, Color(GOLD, 0.14 + 0.05 * sin(_t * 1.4)), 8.0, true)
	draw_arc(c, r * 0.79, 0.0, TAU, 80, _rarity_color(0.34 * glow), 2.0, true)
	# 旋转刻度
	var tick_rot := _t * 0.055
	for i in 60:
		var a := TAU * float(i) / 60.0 + tick_rot
		var major := i % 5 == 0
		var p0 := c + Vector2(cos(a), sin(a)) * (r + 2.0)
		var p1 := c + Vector2(cos(a), sin(a)) * (r + (13.0 if major else 7.0))
		draw_line(p0, p1, Color(GOLD, 0.52 if major else 0.26), 1.6 if major else 1.0, true)
	# 逆向虚线内环
	var dash_rot := -_t * 0.085
	for i in 38:
		var a0 := TAU * float(i) / 38.0 + dash_rot
		var a1 := a0 + TAU / 38.0 * 0.42
		draw_arc(c, r * 0.84, a0, a1, 4, Color(GOLD, 0.25 + 0.06 * sin(_t * 1.1 + float(i))), 1.2, true)
	# 流光彗尾
	var head_a := -PI * 0.5 + _t * 0.55
	for k in 24:
		var seg_a := head_a - float(k) * 0.034
		var seg_alpha := pow(1.0 - float(k) / 24.0, 2.2) * 0.62
		draw_arc(c, r * 0.992, seg_a - 0.038, seg_a + 0.038, 5,
				Color(GOLD.lightened(0.22), seg_alpha), 3.0, true)
	var head_pos := c + Vector2(cos(head_a), sin(head_a)) * r * 0.992
	draw_circle(head_pos, 10.0, Color(GOLD.lightened(0.25), 0.14))
	draw_circle(head_pos, 3.6, Color(1.0, 0.95, 0.76, 0.95))
	# 轨道光点
	for i in 3:
		var ma := -_t * 0.28 + TAU * float(i) / 3.0 + PI * 0.5
		var mp := c + Vector2(cos(ma), sin(ma)) * r * 0.92
		var pulse := 0.45 + 0.45 * sin(_t * 1.8 + float(i) * 2.1)
		var pcol: Color = rarity_color.lightened(0.25) if i == 0 else CYAN.lightened(0.2)
		draw_circle(mp, 4.8, Color(pcol.r, pcol.g, pcol.b, 0.10 * pulse))
		draw_circle(mp, 1.8 + 0.6 * pulse, Color(pcol.r, pcol.g, pcol.b, 0.55 + 0.35 * pulse))
	# 选择脉冲
	if _pulse > 0.0:
		var pp := 1.0 - _pulse
		draw_arc(c, r + 2.0 + pp * 46.0, 0.0, TAU, 72,
				Color(GOLD.lightened(0.25), 0.55 * _pulse), 2.6, true)
	# 强化爆发
	if _flash_t > 0.0:
		var ft := 1.0 - _flash_t
		draw_arc(c, r + 6.0 + ft * 26.0, 0.0, TAU, 96,
				Color(1.0, 0.94, 0.74, 0.34 * _flash_t), 5.0, true)
	if _burst_t > 0.0:
		var bt := 1.0 - _burst_t
		for k in 3:
			var kb := clampf(bt - float(k) * 0.12, 0.0, 1.0)
			if kb <= 0.0:
				continue
			draw_arc(c, r + 10.0 + kb * 74.0, 0.0, TAU, 80,
					Color(GOLD.lightened(0.25), 0.55 * (1.0 - kb)), 2.6, true)
		for i in 20:
			var sa := TAU * float(i) / 20.0 + 0.18
			var dir := Vector2(cos(sa), sin(sa))
			var d0 := r + 8.0 + bt * 26.0
			var d1 := r + 16.0 + bt * 58.0
			draw_line(c + dir * d0, c + dir * d1,
					Color(GOLD.lightened(0.15), 0.78 * _burst_t), 2.0, true)
		for i in 8:
			var a2 := TAU * float(i) / 8.0 + 0.4
			var d2 := r + 20.0 + bt * 48.0 + 6.0 * sin(_t * 4.0 + float(i))
			var sp := c + Vector2(cos(a2), sin(a2)) * d2
			draw_circle(sp, 3.0, Color(1.0, 0.93, 0.72, 0.72 * _burst_t))
		var rise := bt * 34.0
		draw_string(_font, Vector2(c.x - 44.0, c.y - r + 6.0 - rise + 10.0), "+1",
				HORIZONTAL_ALIGNMENT_CENTER, 88.0, 28, Color(1.0, 0.95, 0.72, _burst_t))
