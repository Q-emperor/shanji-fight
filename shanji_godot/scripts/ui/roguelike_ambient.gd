extends Control
## 肉鸽界面的氛围层：缓慢漂浮的残片光尘、呼吸光晕和浅淡流光波纹。
## 只做绘制，不接收输入；由肉鸽子页 / 大厅挂在背景之上、内容之下。

const GOLD := Color("#f0c040")
const CYAN := Color("#8fd3e8")
const MOTE_COUNT := 30

var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_process(true)


func _process(delta: float) -> void:
	if not visible or not is_visible_in_tree():
		return
	_t += delta
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 2.0 or h <= 2.0:
		return
	var short_side := minf(w, h)
	# 呼吸的角落光晕
	var pulse_a := 0.035 + 0.015 * sin(_t * 0.55)
	draw_circle(Vector2(w * 0.78, h * 0.2), short_side * 0.36,
			Color(0.34, 0.58, 0.70, pulse_a))
	draw_circle(Vector2(w * 0.16, h * 0.84), short_side * 0.42,
			Color(0.94, 0.72, 0.26, pulse_a * 0.8))
	# 缓慢起伏的流光波纹
	for k in 3:
		var pts := PackedVector2Array()
		var base_y := h * (0.30 + float(k) * 0.22) + sin(_t * 0.22 + float(k) * 1.4) * 14.0
		for j in 28:
			var x := w * float(j) / 27.0
			var y := base_y + sin(x * 0.0045 + _t * 0.32 + float(k) * 1.8) * 16.0
			pts.append(Vector2(x, y))
		draw_polyline(pts, Color(GOLD.r, GOLD.g, GOLD.b, 0.050 - float(k) * 0.010), 1.4, true)
	# 漂浮光尘
	for i in MOTE_COUNT:
		var fi := float(i)
		var phase := fposmod(fi * 0.37, 1.0)
		var speed := 0.012 + fposmod(fi * 0.017, 0.026)
		var rise := fposmod(phase + _t * speed, 1.0)
		var base_x := 0.04 + fposmod(fi * 0.618 + 0.07, 0.92)
		var sway := sin(_t * (0.45 + phase * 0.6) + fi * 1.7) * w * 0.014
		var pos := Vector2(base_x * w + sway, (1.0 - rise) * h)
		var twinkle := 0.5 + 0.5 * sin(_t * (0.8 + phase * 0.7) + fi * 1.3)
		var alpha := 0.06 + 0.20 * twinkle
		var col := CYAN if i % 5 == 0 else GOLD
		var rad := 1.1 + 1.7 * fposmod(fi * 0.29, 1.0)
		draw_circle(pos, rad * 3.4, Color(col.r, col.g, col.b, alpha * 0.16))
		draw_circle(pos, rad, Color(col.r, col.g, col.b, alpha))
