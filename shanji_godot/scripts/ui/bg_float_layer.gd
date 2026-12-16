extends Control
## 背景里悬浮石碑的浮动层：由 Backdrop 摆在背景图与压暗层之间（跟着界面一起被压暗）。
## 素材由 tools/process_menu_bg.py 生成：透明 PNG + blocks.json，坐标以 1920x1080 为准。
## 每块石碑按 sin 上下浮动，周期/相位/振幅各不相同；同名层只做展示，不接鼠标。

const BLOCKS_JSON := "res://assets/bg_blocks/blocks.json"
const BLOCK_DIR := "res://assets/bg_blocks/"
const IMG_W := 1920.0
const IMG_H := 1080.0

var _blocks: Array = []
var _t := 0.0
var _frozen_time := -1.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_load_blocks()
	set_process(true)


func _load_blocks() -> void:
	_blocks.clear()
	if not FileAccess.file_exists(BLOCKS_JSON):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(BLOCKS_JSON))
	if typeof(data) != TYPE_DICTIONARY:
		return
	for item in data.get("blocks", []):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var fname := String(item.get("file", ""))
		var tex := load(BLOCK_DIR + fname) as Texture2D
		if tex == null:
			continue
		_blocks.append({
			"tex": tex,
			"x": float(item.get("x", 0)),
			"y": float(item.get("y", 0)),
			"amp": float(item.get("amp", 0)),
			"period": float(item.get("period", 6.0)),
			"phase": float(item.get("phase", 0.0)),
			"file": fname,
		})


func _process(delta: float) -> void:
	if _frozen_time >= 0.0:
		return
	_t += delta
	queue_redraw()


func block_count() -> int:
	return _blocks.size()


## 测试用：把时间拨到 t 秒并立刻重画（_frozen_time 为负时恢复走表）。
func set_time(t: float) -> void:
	_t = t
	if _frozen_time >= 0.0:
		_frozen_time = t
	queue_redraw()


## 截图用：冻结在某个时间点（不动），传负数恢复。
func freeze_at(t: float) -> void:
	_frozen_time = t
	if t >= 0.0:
		_t = t
	queue_redraw()


func _draw() -> void:
	if _blocks.is_empty():
		return
	var rect := get_rect()
	## 与 TextureRect 的 STRETCH_KEEP_ASPECT_COVERED 同一套换算
	var scale := maxf(rect.size.x / IMG_W, rect.size.y / IMG_H)
	var off := (rect.size - Vector2(IMG_W, IMG_H) * scale) * 0.5
	for b in _blocks:
		var period := maxf(float(b["period"]), 0.1)
		var dy := sin(_t * TAU / period + float(b["phase"])) * float(b["amp"])
		var tex: Texture2D = b["tex"]
		var pos := off + Vector2(float(b["x"]), float(b["y"]) + dy) * scale
		draw_texture_rect(tex, Rect2(pos, Vector2(tex.get_width(), tex.get_height()) * scale), false)
