extends Control
class_name PlayerAvatar

## 玩家头像：优先自定义图片（user://avatar_custom.png），否则取内置武将头像
## 的头部附近正方形区域（focus_y=0.26，与选将/图鉴里的头像一致）。
## 读 Profile 的 avatar_hero / avatar_custom，Profile 变更时自动刷新。

signal clicked

const HERO_FOCUS := 0.26

var clickable := false
var border_color := Color(0.94, 0.75, 0.25)
var _tex: Texture2D
var _hero_crop := true


func _ready() -> void:
	## enable_click() 可能在 add_child 之前调：_ready 不能把 MOUSE_FILTER_STOP 盖回 IGNORE，
	## 否则大厅/档案里的头像点了没反应。
	if clickable:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	else:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(48, 48)
	if not Profile.profile_changed.is_connected(refresh):
		Profile.profile_changed.connect(refresh)
	refresh()


## 让头像可点：大厅左上角点击换头像。
func enable_click() -> void:
	clickable = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _gui_input(event: InputEvent) -> void:
	if not clickable:
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		clicked.emit()
		accept_event()


func refresh() -> void:
	_tex = null
	_hero_crop = true
	var custom_path := Profile.avatar_file_path()
	if Profile.avatar_custom and FileAccess.file_exists(custom_path):
		var abs_path := ProjectSettings.globalize_path(custom_path)
		var img := Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			_tex = ImageTexture.create_from_image(img)
			_hero_crop = false
	if _tex == null:
		_tex = HeroData.portrait_texture(Profile.avatar_hero)
		_hero_crop = true
	if _tex == null:
		_tex = load("res://assets/icon.svg") as Texture2D
		_hero_crop = false
	queue_redraw()


func _draw() -> void:
	if _tex == null:
		return
	var s := minf(size.x, size.y)
	if s <= 0.0:
		s = 48.0
	var dst := Rect2((size.x - s) * 0.5, (size.y - s) * 0.5, s, s)
	var tw := float(_tex.get_width())
	var th := float(_tex.get_height())
	if _hero_crop:
		var side := minf(tw, th)
		var src := Rect2((tw - side) * 0.5,
				clampf((th - side) * HERO_FOCUS, 0.0, th - side), side, side)
		draw_texture_rect_region(_tex, dst, src)
	else:
		## 自定义图片也按正方形居中裁切，不变形。
		var side2 := minf(tw, th)
		var src2 := Rect2((tw - side2) * 0.5, (th - side2) * 0.5, side2, side2)
		draw_texture_rect_region(_tex, dst, src2)
	draw_rect(dst, Color(0, 0, 0, 0.55), false, 3.0)
	draw_rect(dst.grow(-1.5), Color(border_color, 0.9), false, 2.0)
