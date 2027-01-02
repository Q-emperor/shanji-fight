extends Control
class_name HeroPortrait

## 立绘显示控件：把竖版立绘「短边铺满、长边裁切」画进一个方块，加一圈势力色描边。
##
## 兜底约定：try_make() 在贴图缺失时直接返回 null，调用方据此跳过插桩，
## 于是界面退回原来的纯文字样式——缺图不该报错，也不该在桌面上留个空洞。
## 尺寸由父容器决定，本控件不参与任何文字排版。

const MIN_SIZE := 8.0

var hero_name := ""

## 纵向取景点：0 贴顶、0.5 居中、1 贴底。立绘的脸在上三分之一处，
## 小头像用偏上的取值才不会把脑袋裁掉。
var focus_y := 0.5
var show_full := false

var _tex: Texture2D
var _frame := Color(1, 1, 1, 0.5)

signal clicked()


## 工厂：按武将当前皮肤造一个 w×h 的立绘框；无图返回 null。
static func try_make(p_hero: String, w: float, h: float, focus := -1.0) -> HeroPortrait:
	if p_hero == "":
		return null
	var tex := HeroData.portrait_texture(p_hero)
	if tex == null:
		return null
	var node := HeroPortrait.new()
	node.hero_name = p_hero
	node._tex = tex
	if focus >= 0.0:
		node.focus_y = clampf(focus, 0.0, 1.0)
	node.custom_minimum_size = Vector2(w, h)
	node._frame = _kingdom_frame(p_hero)
	return node


static func _kingdom_frame(p_hero: String) -> Color:
	## 直读常量表：玩家栏每帧重建，走 get_hero() 的深拷贝太浪费。
	var hero: Dictionary = HeroData.HEROES.get(p_hero, {})
	var col: Color = GameTheme.KINGDOM_COLOR.get(String(hero.get("kingdom", "")), GameTheme.TEXT_DIM)
	return Color(col.r, col.g, col.b, 0.85)


func _init() -> void:
	## 默认不吃鼠标：座位行的点击要落到玩家栏上去选目标。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


## 打开后本控件会吞掉自己的点击并广播 clicked()，用于「点立绘换皮肤」。
func enable_click() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	gui_input.connect(_on_gui_input)


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		clicked.emit()
		accept_event()


func _draw() -> void:
	if _tex == null:
		return
	var w := size.x
	var h := size.y
	if w < MIN_SIZE or h < MIN_SIZE:
		return
	var tw := float(_tex.get_width())
	var th := float(_tex.get_height())
	if tw < 1.0 or th < 1.0:
		return

	if show_full:
		var dims := Vector2(tw, th) * minf(w / tw, h / th)
		var dest := Rect2((size - dims) / 2, dims)
		draw_texture_rect(_tex, dest, false)
		draw_rect(dest, _frame, false, 1.0)
		return
	var scale := maxf(w / tw, h / th)
	var vis_w := w / scale
	var vis_h := h / scale
	var src := Rect2((tw - vis_w) * 0.5, clampf((th - vis_h) * focus_y, 0.0, th - vis_h),
			vis_w, vis_h)
	draw_texture_rect_region(_tex, Rect2(Vector2.ZERO, size), src)

	# 底部压一道暗，小尺寸下轮廓更清楚，也接得住旁边的文字
	draw_rect(Rect2(0, h - maxf(4.0, h * 0.10), w, maxf(4.0, h * 0.10)),
			Color(0, 0, 0, 0.30))
	draw_rect(Rect2(Vector2.ZERO, size), _frame, false, 1.5)
	draw_rect(Rect2(0.75, 0.75, w - 1.5, h - 1.5), Color(0, 0, 0, 0.45), false, 1.0)
