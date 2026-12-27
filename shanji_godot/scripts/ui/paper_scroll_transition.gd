extends Control

## 「墨卷入画」转场叠层：先让真实手卷从两侧向点击处合拢，把旧页面卷进去；
## 停顿一瞬后两轴再把卷面向两翼卷出去，露出下方的新页面。
## 调用方负责把新页面放进场景树，并用 tween 驱动 set_t(0 -> 1)（约 1.25 秒）。

const SHADER := preload("res://scripts/ui/paper_scroll_reveal.gdshader")
const SCROLL_ART := preload("res://assets/ui/scroll_handscroll.webp")
const GOLD := Color("#f0c040")
## 归一化时间线（对应 1.25 秒）：0.36 两轴合拢 → 0.42 停顿结束 → 0.92/0.96 两翼卷尽。
const ROLL_IN_END := 0.36
const HOLD_END := 0.42
const LEFT_END := 0.92
const RIGHT_END := 0.96

var _snapshot_rect: ColorRect
var _shader_mat: ShaderMaterial
var _paint: PaintLayer
var _t := 0.0
var _origin := Vector2(336.0, 408.0)
var _press_rect := Rect2(44.0, 122.0, 585.0, 570.0)
var _left := 0.0
var _right := 1280.0


class PaintLayer extends Control:
	var host: Control

	func _draw() -> void:
		if host != null and is_instance_valid(host):
			host._draw_overlay(self)


func setup(snapshot_tex: Texture2D, origin: Vector2, press_rect: Rect2) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_origin = origin
	_press_rect = press_rect
	_snapshot_rect = ColorRect.new()
	_snapshot_rect.name = "ScrollReveal"
	_snapshot_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_snapshot_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = SHADER
	_shader_mat.set_shader_parameter("scroll_art", SCROLL_ART)
	_shader_mat.set_shader_parameter("snapshot", snapshot_tex if snapshot_tex != null else SCROLL_ART)
	_shader_mat.set_shader_parameter("fade", 1.0)
	_shader_mat.set_shader_parameter("show_snapshot", 1.0)
	_snapshot_rect.material = _shader_mat
	add_child(_snapshot_rect)
	_paint = PaintLayer.new()
	_paint.name = "PaperOverlay"
	_paint.host = self
	_paint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_paint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_paint)
	set_t(0.0)


func set_t(value: float) -> void:
	_t = clampf(value, 0.0, 1.0)
	_apply()


func get_left() -> float:
	return _left


func get_right() -> float:
	return _right


func _apply() -> void:
	var w := size.x if size.x > 1.0 else 1280.0
	var origin_x := clampf(_origin.x, 0.0, w)
	var left_u := 0.0
	var right_u := 1.0
	var show_old := false
	if _t < ROLL_IN_END:
		# 卷进去：两轴分别从左右屏边出发，带着卷面向点击处合拢；中间仍是旧页快照。
		var p := _ease_in_out_cubic(clampf(_t / ROLL_IN_END, 0.0, 1.0))
		_left = lerpf(0.0, origin_x, p)
		_right = lerpf(w, origin_x, p)
		show_old = true
	elif _t <= HOLD_END:
		# 合拢停顿：整屏都是合上的手卷。
		_left = origin_x
		_right = origin_x
	else:
		# 卷出去：两轴从点击处分别向左右屏边卷开，中间露出新页。
		var lp := _ease_in_out_cubic(clampf((_t - HOLD_END) / (LEFT_END - HOLD_END), 0.0, 1.0))
		var rp := _ease_in_out_cubic(clampf((_t - HOLD_END) / (RIGHT_END - HOLD_END), 0.0, 1.0))
		_left = lerpf(origin_x, 0.0, lp)
		_right = lerpf(origin_x, w, rp)
	if w > 1.0:
		left_u = _left / w
		right_u = _right / w
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("left_edge", clampf(left_u, 0.0, 1.0))
		_shader_mat.set_shader_parameter("right_edge", clampf(right_u, 0.0, 1.0))
		_shader_mat.set_shader_parameter("show_snapshot", 1.0 if show_old else 0.0)
		_shader_mat.set_shader_parameter("fade", 1.0)
	if _paint != null and is_instance_valid(_paint):
		_paint.queue_redraw()


func _draw_overlay(canvas: Control) -> void:
	var w := canvas.size.x
	var h := canvas.size.y
	if w <= 1.0 or h <= 1.0:
		return
	var t := _t
	var gap := _right - _left
	var stage := 1.0 - clampf((t - RIGHT_END) / 0.04, 0.0, 1.0)
	var glow_in := clampf(t / 0.08, 0.0, 1.0)
	var roll_out := clampf((t - HOLD_END) / (RIGHT_END - HOLD_END), 0.0, 1.0)

	# 两轴内侧的投影：卷进去时压在旧页上，卷出去时压在新页上。
	if gap > 0.5 and t < RIGHT_END:
		var shadow_strength := clampf(t / 0.07, 0.0, 1.0) * (1.0 - clampf((t - (RIGHT_END - 0.07)) / 0.07, 0.0, 1.0))
		if shadow_strength > 0.001:
			var steps := 10
			for i in steps:
				var u := float(i) / float(steps)
				var falloff := (1.0 - u) * (1.0 - u)
				var sw := 6.0
				var a := 0.46 * shadow_strength * falloff
				var inset := 2.0 + u * 6.0
				canvas.draw_rect(Rect2(_left + inset, 0.0, sw, h), Color(0.015, 0.02, 0.028, a))
				canvas.draw_rect(Rect2(_right - inset - sw, 0.0, sw, h), Color(0.015, 0.02, 0.028, a))

	# 卷出去后，新页刚露出时带一点暖色纸气，很快褪净。
	if t > HOLD_END and gap > 0.5:
		var wash := 0.34 * (1.0 - roll_out)
		if wash > 0.001:
			canvas.draw_rect(Rect2(_left, 0.0, gap * 0.5, h), Color(0.96, 0.80, 0.50, wash * 0.22))
			canvas.draw_rect(Rect2(_left + gap * 0.5, 0.0, gap * 0.5, h), Color(0.55, 0.82, 0.90, wash * 0.14))

	# 两轴边缘的暖金光晕：贴着卷面内侧，让木轴与纸边更立体。
	if t < RIGHT_END and glow_in > 0.001:
		var ga := stage * glow_in * 0.9
		for i in 6:
			var a := 0.15 * ga * pow(float(i + 1) / 6.0, 2.0)
			canvas.draw_rect(Rect2(_left - 42.0 + i * 7.0, 0.0, 7.0, h), Color(GOLD.r, GOLD.g, GOLD.b, a))
			var a2 := 0.15 * ga * pow(float(6 - i) / 6.0, 2.0)
			canvas.draw_rect(Rect2(_right - 8.0 + i * 7.0, 0.0, 7.0, h), Color(GOLD.r, GOLD.g, GOLD.b, a2))

	# 两轴合拢成卷的一瞬：中缝金色封印线亮起，再随卷开收束。
	var seam := _smoothstep(ROLL_IN_END - 0.07, ROLL_IN_END, t) * (1.0 - clampf((t - HOLD_END) / 0.12, 0.0, 1.0))
	if seam > 0.001:
		canvas.draw_rect(Rect2(_origin.x - 14.0, 0.0, 28.0, h), Color(1.0, 0.86, 0.54, 0.16 * seam))
		canvas.draw_rect(Rect2(_origin.x - 5.0, 0.0, 10.0, h), Color(1.0, 0.90, 0.64, 0.42 * seam))
		canvas.draw_rect(Rect2(_origin.x - 1.5, 0.0, 3.0, h), Color(1.0, 0.97, 0.84, 0.95 * seam))

	# 点击处起手金环（贯穿卷进去阶段）。
	var ring_u := clampf(t / 0.40, 0.0, 1.0)
	if ring_u < 0.999:
		var rad := 18.0 + _ease_out_cubic(ring_u) * 190.0
		var ra := (1.0 - ring_u) * 0.78
		canvas.draw_arc(_origin, rad, 0.0, TAU, 80, Color(GOLD.r, GOLD.g, GOLD.b, ra), 2.4, true)
		canvas.draw_arc(_origin, rad + 6.0, 0.0, TAU, 80, Color(1.0, 0.94, 0.76, ra * 0.40), 6.0, true)

	# 合卷封缄的一圈金环（合拢瞬间扩散，接着随卷轴卷出去）。
	if t >= ROLL_IN_END:
		var seal_u := clampf((t - ROLL_IN_END) / 0.22, 0.0, 1.0)
		if seal_u < 0.999:
			var seal_rad := 14.0 + _ease_out_cubic(seal_u) * 130.0
			var seal_a := (1.0 - seal_u) * 0.72
			canvas.draw_arc(_origin, seal_rad, 0.0, TAU, 72, Color(1.0, 0.92, 0.72, seal_a), 2.6, true)
			canvas.draw_arc(_origin, seal_rad + 5.0, 0.0, TAU, 72, Color(1.0, 0.98, 0.90, seal_a * 0.35), 5.0, true)

	# 金屑从两根木轴旁飘出（卷进去与卷出去两个阶段都有）。
	if t > 0.04 and t < RIGHT_END:
		var dust_life := clampf((t - 0.04) / (RIGHT_END - 0.04), 0.0, 1.0)
		var dust_a := sin(PI * dust_life)
		for i in 18:
			var side := float(i % 2)
			var seed := float(i) * 0.6180339
			var fall := fmod(seed * 3.7 + dust_life * (0.9 + 0.6 * fmod(seed, 1.0)), 1.0)
			var edge_x := _left if side < 0.5 else _right
			var dir := 1.0 if side < 0.5 else -1.0
			var dx := dir * (8.0 + 42.0 * fall + 9.0 * sin(seed * 31.0 + t * 7.0))
			var px := edge_x + dx
			var py := fmod(seed * 613.0 + fall * 180.0, h)
			if px > _left + 4.0 and px < _right - 4.0:
				var a := (1.0 - fall) * dust_a * 0.72
				var r := 1.1 + 1.7 * fmod(seed * 7.3, 1.0)
				canvas.draw_circle(Vector2(px, py), r, Color(1.0, 0.85, 0.48, a))
				canvas.draw_circle(Vector2(px, py), r * 2.4, Color(1.0, 0.72, 0.34, a * 0.15))

	# 点击的「纸上谈兵」大卡金框：被卷进去之前的一瞬高光。
	var press_a := 1.0 - clampf(t / 0.24, 0.0, 1.0)
	if press_a > 0.001 and _press_rect.size.x > 0.0:
		var glow := StyleBoxFlat.new()
		glow.bg_color = Color(0, 0, 0, 0)
		glow.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.22 * press_a)
		glow.set_border_width_all(8)
		glow.set_corner_radius_all(12)
		glow.expand_margin_left = 4.0
		glow.expand_margin_right = 4.0
		glow.expand_margin_top = 4.0
		glow.expand_margin_bottom = 4.0
		canvas.draw_style_box(glow, _press_rect)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.10 * press_a)
		sb.border_color = Color(1.0, 0.90, 0.62, 0.85 * press_a)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		canvas.draw_style_box(sb, _press_rect)


func _smoothstep(edge0: float, edge1: float, value: float) -> float:
	var u := clampf((value - edge0) / maxf(edge1 - edge0, 0.00001), 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


func _ease_out_cubic(x: float) -> float:
	var u := 1.0 - clampf(x, 0.0, 1.0)
	return 1.0 - u * u * u


func _ease_in_out_cubic(x: float) -> float:
	var v := clampf(x, 0.0, 1.0)
	if v < 0.5:
		return 4.0 * v * v * v
	var u := -2.0 * v + 2.0
	return 1.0 - u * u * u / 2.0
