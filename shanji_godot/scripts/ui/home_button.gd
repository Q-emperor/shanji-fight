extends Button
class_name HomeButton

## 统一的「返回大厅」主页按钮：圆角小方框 + 房子线性图标。
## 放在各层页头的右上角；尺寸可随父容器调整，图标会按短边等比缩放。

const DEFAULT_SIZE := 40.0
const GOLD := Color("#f0c040")


func _ready() -> void:
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(DEFAULT_SIZE, DEFAULT_SIZE)
	focus_mode = Control.FOCUS_NONE
	flat = true
	tooltip_text = "返回大厅"
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		add_theme_color_override(state, Color(0, 0, 0, 0))
	resized.connect(queue_redraw)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	button_down.connect(queue_redraw)
	button_up.connect(queue_redraw)
	GameTheme.attach_click_fx(self)


func _draw() -> void:
	var w := size.x
	var h := size.y
	var s := minf(w, h)
	if s <= 0.0:
		return
	var hovered := is_hovered()
	var held := is_pressed()
	var bg := Color(0.055, 0.090, 0.125, 0.94)
	if hovered:
		bg = Color(0.095, 0.155, 0.205, 0.98)
	if held:
		bg = Color(0.040, 0.070, 0.100, 0.98)
	var border := Color(GOLD.r, GOLD.g, GOLD.b, 0.60)
	if hovered:
		border = GOLD

	## 有圆角的小方框。
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(maxi(6, int(round(s * 0.22))))
	box.anti_aliasing = true
	draw_style_box(box, Rect2(Vector2.ZERO, Vector2(w, h)))

	## 房子图标：画在 24×24 的逻辑方格里，随按钮短边缩放。
	var c := Vector2(w, h) * 0.5
	var k := s * 0.58 / 24.0
	var col := Color("#ffe9a8") if hovered else GOLD
	if held:
		col = col.darkened(0.10)
	var stroke := maxf(1.5, 1.9 * k)

	## 烟囱。
	draw_line(c + Vector2(5.2, -5.8) * k, c + Vector2(5.2, -9.2) * k, col, stroke, true)
	draw_line(c + Vector2(5.2, -9.2) * k, c + Vector2(8.0, -9.2) * k, col, stroke, true)
	draw_line(c + Vector2(8.0, -9.2) * k, c + Vector2(8.0, -4.0) * k, col, stroke, true)

	## 屋顶。
	var roof := PackedVector2Array([
		c + Vector2(-10.2, -1.6) * k,
		c + Vector2(0.0, -9.4) * k,
		c + Vector2(10.2, -1.6) * k,
	])
	draw_polyline(roof, col, stroke, true)

	## 墙体。
	var walls := PackedVector2Array([
		c + Vector2(-7.4, -2.1) * k,
		c + Vector2(-7.4, 8.6) * k,
		c + Vector2(7.4, 8.6) * k,
		c + Vector2(7.4, -2.1) * k,
	])
	draw_polyline(walls, col, stroke, true)

	## 门。
	var door := PackedVector2Array([
		c + Vector2(-2.1, 8.6) * k,
		c + Vector2(-2.1, 3.9) * k,
		c + Vector2(0.0, 2.1) * k,
		c + Vector2(2.1, 3.9) * k,
		c + Vector2(2.1, 8.6) * k,
	])
	draw_polyline(door, col, maxf(1.3, 1.6 * k), true)
