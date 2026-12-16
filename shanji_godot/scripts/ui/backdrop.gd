class_name Backdrop
extends RefCounted

## 首页与联机大厅共用的一张背景（assets/menu_bg.webp），上面只盖一层压暗。
## 只摆图、不换图：以前那套白天/夜晚两张 + 自动档位已经去掉了。

const SRC := "res://assets/menu_bg.webp"
const FloatLayer := preload("res://scripts/ui/bg_float_layer.gd")


## 摆一层铺满屏幕的背景 + 一层上下浮动的石碑方块 + 一层压暗（给界面文字让路，不吃点击）。
static func build(parent: Node, base_name: String, dim_color: Color) -> void:
	var photo := TextureRect.new()
	photo.name = base_name
	photo.texture = load(SRC) as Texture2D
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo.set_anchors_preset(Control.PRESET_FULL_RECT)
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(photo)

	## 悬浮方块层：在底图和压暗层之间，随底图一起被压暗。
	var blocks := FloatLayer.new()
	blocks.name = base_name + "Blocks"
	blocks.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(blocks)

	var dim := ColorRect.new()
	dim.name = base_name + "Dim"
	dim.color = dim_color
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(dim)
