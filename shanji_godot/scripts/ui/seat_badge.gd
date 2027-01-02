extends Panel
class_name SeatBadge

## 所有座位共用一套固定尺寸，桌面按人数调整整体缩放。
const BASE := Vector2(238, 214)
const OTHER_SCALE := 0.8
const EDGE := Color("#565e7f")
const MARK := Color("#db5c4d")

var content := VBoxContainer.new()
var signature := []
var _frame := StyleBoxFlat.new()
var _current := false
var _marked := false


func _init() -> void:
	size = BASE
	mouse_filter = Control.MOUSE_FILTER_STOP
	_frame.bg_color = Color("#0b111ce0")
	_frame.set_corner_radius_all(8)
	add_theme_stylebox_override("panel", _frame)
	_update_frame()
	content.name = "Plaque"
	content.position = Vector2(10, 6)
	content.size = BASE - content.position * 2
	content.add_theme_constant_override("separation", 3)
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(content)


func set_current(value: bool) -> void:
	if value != _current:
		_current = value
		_update_frame()


func set_marked(value: bool) -> void:
	if value != _marked:
		_marked = value
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if value else Control.CURSOR_ARROW
		_update_frame()


func _update_frame() -> void:
	_frame.border_color = GameTheme.GOLD if _current else (MARK if _marked else EDGE)
	_frame.set_border_width_all(3 if _current else (2 if _marked else 1))
