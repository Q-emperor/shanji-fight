extends Control
## 按钮悬停时的蓝白波纹：从按钮中心扩散一圈，淡出后自毁。
## 作为按钮的子节点挂上，全控件忽略鼠标，不阻挡按钮自己的点击与悬停。

var _progress := 0.0:
	set(v):
		_progress = v
		queue_redraw()
var _color := Color(0.5, 0.72, 1.0)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func play(color: Color) -> void:
	_color = color
	z_index = 3
	var tw := create_tween()
	tw.tween_property(self, "_progress", 1.0, 0.42) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(queue_free)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var p := clampf(_progress, 0.0, 1.0)
	var center := size * 0.5
	var start_r := minf(size.x, size.y) * 0.30
	var end_r := Vector2(size.x, size.y).length() * 0.62 + 4.0
	var r := lerpf(start_r, end_r, p)
	var fade := 1.0 - p
	var ring := _color
	ring.a = 0.9 * fade
	draw_arc(center, r, 0.0, TAU, 56, ring, 2.4, true)
	draw_arc(center, maxf(start_r, r - 5.0), 0.0, TAU, 56,
			Color(1.0, 1.0, 1.0, 0.55 * fade), 1.2, true)
	var glow := _color
	glow.a = 0.18 * fade
	draw_circle(center, start_r, glow)
