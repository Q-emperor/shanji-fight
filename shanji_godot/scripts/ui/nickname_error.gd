extends Label
## 由独立提示层承担位移，不移动输入框或相邻按钮。
var animation: Tween
var rest_x := 0.0


func _ready() -> void:
	name = "NicknameError"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var bold := FontVariation.new()
	bold.base_font = GameTheme.ui_font()
	bold.variation_embolden = 0.65
	add_theme_font_override("font", bold)
	add_theme_font_size_override("font_size", 20)
	add_theme_color_override("font_color", Color("#ff4444"))
	add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	add_theme_constant_override("outline_size", 0)
	hide()


func clear_error() -> void:
	if animation != null and animation.is_valid():
		animation.kill()
	position.x = rest_x
	hide()


func display(message: String) -> void:
	Sfx.play("error")
	clear_error()
	text = message
	modulate.a = 1.0
	show()
	animation = create_tween()
	animation.tween_method(_shake, 0.0, 1.0, 0.5)
	animation.tween_interval(2.0)
	animation.tween_property(self, "modulate:a", 0.0, 0.3)
	animation.tween_callback(hide)


func _shake(progress: float) -> void:
	position.x = rest_x + roundf(16.0 * (1.0 - progress) * sin(TAU * 6.0 * progress))
