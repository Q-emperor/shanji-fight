extends VBoxContainer
class_name AvatarPicker

## 头像选择器：内置头像取每个武将的头像图（头部附近正方形区域），
## 也可以选择一张本地图片作为自定义头像。选中后写 Profile 并关闭。

signal closed

const W := 760.0
const SCROLL_H := 410.0
const COLS := 6

var _overlay: Control
var _error_label: Label
var _dialog: FileDialog


static func popup(host: Control) -> AvatarPicker:
	var overlay := ColorRect.new()
	overlay.name = "AvatarPickerOverlay"
	overlay.color = Color(0.02, 0.02, 0.05, 0.78)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var shell := GameTheme.make_panel(GameTheme.PANEL, 10)
	center.add_child(shell)

	var picker := AvatarPicker.new()
	picker.name = "AvatarPicker"
	picker._overlay = overlay
	shell.add_child(picker)
	return picker


func _ready() -> void:
	custom_minimum_size = Vector2(W, 0)
	add_theme_constant_override("separation", 10)
	_build()


func close() -> void:
	closed.emit()
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	else:
		queue_free()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		Sfx.play("keypress")
		close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	add_child(head)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 2)
	head.add_child(title_box)
	var title := GameTheme.label("选择头像", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	title_box.add_child(title)
	var hint := GameTheme.label("内置头像取自每个武将的头像；也可以选一张本地图片（png / jpg / webp）。",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_box.add_child(hint)
	var x := GameTheme.make_button("关闭", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL, 12)
	x.custom_minimum_size = Vector2(0, 30)
	x.pressed.connect(close)
	head.add_child(x)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(W, SCROLL_H)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var grid := GridContainer.new()
	grid.name = "AvatarGrid"
	grid.columns = COLS
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	scroll.add_child(grid)

	for hero in HeroData.hero_names():
		grid.add_child(_hero_button(String(hero)))

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	add_child(footer)
	var custom_btn := GameTheme.make_button("自定义图片…", GameTheme.ACCENT2)
	custom_btn.name = "AvatarCustomButton"
	custom_btn.tooltip_text = "选一张本地图片作为头像"
	custom_btn.pressed.connect(_open_file_dialog)
	footer.add_child(custom_btn)
	_error_label = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.DANGER.lightened(0.25))
	_error_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(_error_label)


func _hero_button(hero: String) -> Button:
	var btn := GameTheme.make_button("", GameTheme.CARD_BG, GameTheme.FONT_SIZE_SMALL, 4)
	btn.name = "AvatarOption"
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(108, 116)
	btn.set_meta("hero", hero)
	btn.tooltip_text = "%s · 设为头像" % hero
	btn.pressed.connect(func():
		Sfx.play("keypress")
		if Profile.set_avatar_hero(hero):
			close()
		else:
			_show_error("头像保存失败：存档目录不可写。"))
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 8.0
	col.offset_right = 8.0
	col.offset_top = 8.0
	col.offset_bottom = 6.0
	col.add_theme_constant_override("separation", 3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(col)
	var art := HeroPortrait.try_make(hero, 72.0, 72.0, PlayerAvatar.HERO_FOCUS)
	if art != null:
		art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(art)
	var nm := GameTheme.label(hero, GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(nm)
	return btn


func _open_file_dialog() -> void:
	if _dialog != null and is_instance_valid(_dialog):
		_dialog.popup_centered(Vector2i(760, 520))
		return
	_dialog = FileDialog.new()
	_dialog.name = "AvatarFileDialog"
	_dialog.title = "选择头像图片"
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.filters = PackedStringArray(["*.png ; PNG 图片", "*.jpg, *.jpeg ; JPG 图片", "*.webp ; WebP 图片"])
	_dialog.size = Vector2i(760, 520)
	_dialog.file_selected.connect(_on_file_chosen)
	add_child(_dialog)
	_dialog.popup_centered(Vector2i(760, 520))


func _show_error(message: String) -> void:
	Sfx.play("error")
	_error_label.text = message


func _on_file_chosen(path: String) -> void:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		_show_error("这张图片读不出来，换一张 png / jpg / webp 试试。")
		return
	if not Profile.set_avatar_image(img):
		_show_error("头像保存失败：无法写入头像文件（存档目录不可写？）")
		return
	Sfx.play("keypress")
	close()
