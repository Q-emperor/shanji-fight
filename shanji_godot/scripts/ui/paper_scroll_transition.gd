extends Control

## 「墨卷入画」转场叠层：旧页面快照只在卷轴展开带之外可见，带内露出下方新页面。
## 调用方负责把新页面放进场景树，并用 tween 驱动 set_t(0 -> 1)（约 1.05 秒）。
## 线条、纸边、卷轴、金环与点击高亮全部自绘，不依赖额外贴图。

const SHADER := preload("res://scripts/ui/paper_scroll_reveal.gdshader")
const GOLD := Color("#f0c040")
const PAPER := Color("#f6e8cb")
const PAPER_DARK := Color("#d8bd8e")
const ROLLER_COLORS: Array[Color] = [
	Color("#241710"), Color("#3a2618"), Color("#6b4a2b"), Color("#d7b273"),
	Color("#8a673e"), Color("#3a2618"), Color("#241710"),
]
const ROLLER_WIDTHS: Array[float] = [3.0, 4.0, 4.0, 2.0, 3.0, 2.0, 2.0]

var _snapshot_rect: ColorRect
var _shader_mat: ShaderMaterial
var _paint: PaintLayer
var _t := 0.0
var _origin := Vector2(336.0, 408.0)
var _press_rect := Rect2(44.0, 122.0, 585.0, 570.0)
var _left := 336.0
var _right := 336.0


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
	_snapshot_rect.name = "SnapshotReveal"
	_snapshot_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_snapshot_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if snapshot_tex != null:
		_shader_mat = ShaderMaterial.new()
		_shader_mat.shader = SHADER
		_shader_mat.set_shader_parameter("snapshot", snapshot_tex)
		_snapshot_rect.material = _shader_mat
	else:
		_snapshot_rect.visible = false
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
	var left_u := _origin.x / maxf(w, 1.0)
	var right_u := left_u
	_left = _origin.x
	_right = _origin.x
	if w > 1.0:
		_left = lerpf(_origin.x, 0.0, _ease_out_cubic(clampf(_t / 0.42, 0.0, 1.0)))
		_right = lerpf(_origin.x, w, _ease_in_out_cubic(clampf((_t - 0.04) / 0.84, 0.0, 1.0)))
		left_u = _left / w
		right_u = _right / w
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("left_edge", clampf(left_u, 0.0, 1.0))
		_shader_mat.set_shader_parameter("right_edge", clampf(right_u, 0.0, 1.0))
		_shader_mat.set_shader_parameter("dim", _dim_amount())
	if _paint != null and is_instance_valid(_paint):
		_paint.queue_redraw()


func _dim_amount() -> float:
	return 0.42 * clampf(_t / 0.2, 0.0, 1.0) * (1.0 - clampf((_t - 0.55) / 0.4, 0.0, 1.0))


func _draw_overlay(canvas: Control) -> void:
	var w := canvas.size.x
	var h := canvas.size.y
	if w <= 1.0 or h <= 1.0:
		return
	var t := _t
	var out := clampf((t - 0.88) / 0.12, 0.0, 1.0)
	var fade := 1.0 - out
	var glow_in := clampf((t - 0.05) / 0.1, 0.0, 1.0)
	var wash := 0.6 * (1.0 - clampf((t - 0.52) / 0.38, 0.0, 1.0))

	if wash > 0.001 and _right > _left:
		var bw := _right - _left
		canvas.draw_rect(Rect2(_left, 0.0, bw, h), Color(0.95, 0.79, 0.46, 0.22 * wash))
		canvas.draw_rect(Rect2(_left, 0.0, bw * 0.46, h), Color(1.0, 0.88, 0.6, 0.12 * wash))
		canvas.draw_rect(Rect2(_right - bw * 0.46, 0.0, bw * 0.46, h), Color(0.55, 0.82, 0.9, 0.10 * wash))

	if fade > 0.001 and glow_in > 0.001:
		var ga := fade * glow_in * 0.85
		for i in 8:
			var a := 0.20 * ga * pow(float(i + 1) / 8.0, 2.0)
			canvas.draw_rect(Rect2(_left - 84.0 + i * 10.0, 0.0, 10.0, h), Color(GOLD.r, GOLD.g, GOLD.b, a))
			var a2 := 0.20 * ga * pow(float(8 - i) / 8.0, 2.0)
			canvas.draw_rect(Rect2(_right + 4.0 + i * 10.0, 0.0, 10.0, h), Color(GOLD.r, GOLD.g, GOLD.b, a2))

	if fade > 0.001:
		var outside := 22.0 * out
		_draw_roller(canvas, _left - outside - 10.0, h, fade)
		_draw_roller(canvas, _right + outside - 10.0, h, fade)
		canvas.draw_rect(Rect2(_left + 3.0, 0.0, 10.0, h), Color(PAPER.r, PAPER.g, PAPER.b, 0.92 * fade))
		canvas.draw_rect(Rect2(_right - 13.0, 0.0, 10.0, h), Color(PAPER.r, PAPER.g, PAPER.b, 0.92 * fade))
		canvas.draw_rect(Rect2(_left + 3.0, 0.0, 2.0, h), Color(PAPER_DARK.r, PAPER_DARK.g, PAPER_DARK.b, 0.8 * fade))
		canvas.draw_rect(Rect2(_right - 5.0, 0.0, 2.0, h), Color(PAPER_DARK.r, PAPER_DARK.g, PAPER_DARK.b, 0.8 * fade))

	var seam := 1.0 - clampf(t / 0.16, 0.0, 1.0)
	if seam > 0.001:
		canvas.draw_rect(Rect2(_origin.x - 7.0, 0.0, 14.0, h), Color(1.0, 0.9, 0.64, 0.35 * seam))
		canvas.draw_rect(Rect2(_origin.x - 2.0, 0.0, 4.0, h), Color(1.0, 0.93, 0.72, 0.95 * seam))
		canvas.draw_rect(Rect2(_origin.x - 1.0, 0.0, 2.0, h), Color(1.0, 0.98, 0.88, seam))

	var ring_u := clampf(t / 0.36, 0.0, 1.0)
	if ring_u < 0.999:
		var rad := 18.0 + _ease_out_cubic(ring_u) * 180.0
		var ra := (1.0 - ring_u) * 0.85
		canvas.draw_arc(_origin, rad, 0.0, TAU, 72, Color(GOLD.r, GOLD.g, GOLD.b, ra), 2.0, true)
		canvas.draw_arc(_origin, rad + 5.0, 0.0, TAU, 72, Color(1.0, 0.93, 0.72, ra * 0.35), 6.0, true)

	var press_a := 1.0 - clampf(t / 0.32, 0.0, 1.0)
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
		sb.border_color = Color(1.0, 0.88, 0.58, 0.85 * press_a)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		canvas.draw_style_box(sb, _press_rect)


func _draw_roller(canvas: Control, x: float, h: float, alpha: float) -> void:
	canvas.draw_rect(Rect2(x - 6.0, 0.0, 32.0, h), Color(1.0, 0.9, 0.65, 0.10 * alpha))
	var xx := x
	for i in ROLLER_COLORS.size():
		var col: Color = ROLLER_COLORS[i]
		canvas.draw_rect(Rect2(xx, 0.0, ROLLER_WIDTHS[i], h), Color(col.r, col.g, col.b, alpha * 0.96))
		xx += ROLLER_WIDTHS[i]
	_draw_cap(canvas, x - 7.0, -8.0, 34.0, 26.0, alpha)
	_draw_cap(canvas, x - 7.0, h - 18.0, 34.0, 26.0, alpha)


func _draw_cap(canvas: Control, x: float, y: float, w: float, h: float, alpha: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.84, 0.66, 0.35, 0.98 * alpha)
	sb.border_color = Color(0.36, 0.25, 0.12, 0.9 * alpha)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	canvas.draw_style_box(sb, Rect2(x, y, w, h))
	canvas.draw_rect(Rect2(x + 6.0, y + 4.0, w - 12.0, 4.0), Color(1.0, 0.9, 0.65, 0.75 * alpha))
	canvas.draw_rect(Rect2(x + 4.0, y + h - 8.0, w - 8.0, 4.0), Color(0.35, 0.24, 0.12, 0.55 * alpha))


func _ease_out_cubic(x: float) -> float:
	var u := 1.0 - clampf(x, 0.0, 1.0)
	return 1.0 - u * u * u


func _ease_in_out_cubic(x: float) -> float:
	var v := clampf(x, 0.0, 1.0)
	if v < 0.5:
		return 4.0 * v * v * v
	var u := -2.0 * v + 2.0
	return 1.0 - u * u * u / 2.0
