extends Control
## 开场与大厅共用同一层流云和音乐。只在启动时创建一次。
signal entered

var logo := TextureRect.new()
var glow := TextureRect.new()
var prompt := Label.new()
var form := HBoxContainer.new()
var edit := GameTheme.make_input("请输入玩家昵称")
var notice := preload("res://scripts/ui/nickname_error.gd").new()
var notice_glow := TextureRect.new()
var pulse: Tween
var force_nickname := OS.get_environment("SHANJI_TEST_NICKNAME") == "1"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var light := GradientTexture2D.new()
	light.width = 512
	light.height = 512
	light.fill = GradientTexture2D.FILL_RADIAL
	light.fill_from = Vector2(0.5, 0.5)
	light.fill_to = Vector2(1, 0.5)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.38, 0.62, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 0.40), Color(1, 1, 1, 0.312), Color(1, 1, 1, 0.168), Color(1, 1, 1, 0)])
	light.gradient = grad
	glow.texture = light
	logo.texture = preload("res://assets/start_logo.png")
	for image in [glow, logo]:
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(image)

	prompt.name = "StartPrompt"
	prompt.text = "点击屏幕开始游戏"
	prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bold := FontVariation.new()
	bold.base_font = GameTheme.ui_font()
	bold.variation_embolden = 0.65
	bold.spacing_glyph = 3
	prompt.add_theme_font_override("font", bold)
	prompt.add_theme_font_size_override("font_size", 30)
	prompt.add_theme_color_override("font_color", Color.WHITE)
	prompt.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	prompt.add_theme_constant_override("outline_size", 0)
	add_child(prompt)
	pulse = create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	pulse.tween_property(prompt, "modulate:a", 0.34, 1.0)
	pulse.tween_property(prompt, "modulate:a", 1.0, 1.0)

	form.add_theme_constant_override("separation", 0)
	form.hide()
	add_child(form)
	edit.name = "StartNickname"
	edit.caret_blink = true
	edit.caret_blink_interval = 0.5
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", 21)
	edit.add_theme_color_override("font_placeholder_color", Color("#c9d2da"))
	for state in ["normal", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#0a1825ed")
		style.border_color = Color("#efd194") if state == "focus" else Color("#9caab8")
		style.set_border_width_all(1)
		style.border_width_right = 0
		style.content_margin_left = 18
		style.content_margin_right = 10
		edit.add_theme_stylebox_override(state, style)
	edit.text_submitted.connect(_submit)
	form.add_child(edit)
	var submit := Button.new()
	submit.name = "SubmitNickname"
	submit.tooltip_text = "确认昵称（回车）"
	submit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	submit.custom_minimum_size = Vector2(56, 56)
	for state in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = {"normal": Color("#efd194"), "hover": Color("#ffe7b7"), "pressed": Color("#dcb477")}[state]
		submit.add_theme_stylebox_override(state, box)
	# 以线段绘制 ↩︎，不依赖行草字库有无此符号。
	var arrow := Line2D.new()
	var points := PackedVector2Array([Vector2(41, 17), Vector2(41, 23)])
	for i in range(1, 13):
		points.append(Vector2(32, 23) + Vector2.from_angle(PI * i / 24.0) * 9)
	points.append(Vector2(15, 32))
	points.append(Vector2(23, 24))
	arrow.points = points
	arrow.width = 3
	arrow.default_color = Color("#18202b")
	arrow.antialiased = true
	submit.add_child(arrow)
	var wing := Line2D.new()
	wing.points = PackedVector2Array([Vector2(15,32), Vector2(23,40)])
	wing.width = arrow.width
	wing.default_color = arrow.default_color
	wing.antialiased = true
	submit.add_child(wing)
	submit.pressed.connect(func(): _submit(edit.text))
	form.add_child(submit)
	add_child(notice)
	# 共享白色渐变，让光晕随错误文字一起移动、淡出。
	notice_glow.name = "NoticeGlow"
	notice_glow.texture = light
	notice_glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	notice_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notice_glow.show_behind_parent = true
	notice.add_child(notice_glow)
	notice_glow.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	var short_side := minf(size.x, size.y)
	var side := roundf(short_side * 0.60)
	var center := size * 0.5
	# 保留原提示和输入框的位置，只调整 Logo。
	var y := roundf(center.y + roundf(short_side * 0.40) * 0.5 + 48)
	var logo_center := Vector2(center.x, y - 28 - 48 - side * 0.5)
	logo.size = Vector2.ONE * side
	glow.size = logo.size * 1.85
	for image in [logo, glow]:
		image.position = (logo_center - image.size * 0.5).round()
	prompt.size = Vector2(size.x, 56)
	prompt.position = Vector2(0, y - 28)
	form.size = Vector2(minf(396, size.x - 40), 56)
	form.position = Vector2(roundf(center.x - form.size.x * 0.5), y - 28)
	notice.position = Vector2(0, y + 36)
	notice.size = Vector2(size.x, 30)


func _gui_input(event: InputEvent) -> void:
	if not prompt.visible:
		return
	if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		accept_event()
		_begin()


func _begin() -> void:
	Sfx.play("keypress")
	pulse.kill()
	prompt.hide()
	if Profile.nickname_set and not force_nickname:
		entered.emit()
		return
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	form.show()
	_layout()
	edit.grab_focus()


func _submit(value: String) -> void:
	if not form.is_visible_in_tree():
		return
	get_viewport().set_input_as_handled()
	var problem := Profile.nickname_error(value)
	if problem != "":
		notice.display(problem)
		notice_glow.show()
		notice_glow.set_size(Vector2(notice.get_minimum_size().x * 1.8, 48))
		notice_glow.position = (notice.size - notice_glow.size) * 0.5
	elif not Profile.set_player_name(value):
		notice_glow.hide()
		notice.display(Profile.save_status_text())
	else:
		Sfx.play("keypress")
		entered.emit()
		return
	Sfx.play("error")
	edit.grab_focus()
