extends RefCounted
class_name GameTheme

## 全局配色与字体规范。

## 调试版 Godot 二进制会在窗口标题后自动追加 " (DEBUG)"，运行时统一覆盖回产品名。
const WINDOW_TITLE := "山鸡杀"

## 全局界面字体：也字工厂醉寒江行草（行草书法体）。
## 控件文字靠 project.godot 的 gui/theme/custom_font 全局生效，这里再给
## 代码创建的按钮/标签/输入框/提示挂显式覆盖，自绘文字统一走 ui_font()；
## 字体缺的字与符号由导入项 allow_system_fallback=true 自动回退系统字体。
const UI_FONT_PATH := "res://assets/fonts/YeZiGongChangZuiHanJiangXingCao.ttf"

static func ui_font() -> Font:
	return load(UI_FONT_PATH) as Font

const BG := Color("#1a1a2e")
const PANEL := Color("#16213e")
const CARD_BG := Color("#0f1626")
const TEXT := Color("#eaeaea")
const TEXT_DIM := Color("#9a9ab0")
const GOLD := Color("#f0c040")
## 与大厅立绘圆环同款的蓝白辉光，按钮/卡牌动效统一用它。
const FX_GLOW := Color(0.5, 0.72, 1.0)
const ACCENT := Color("#4a7c59")
const ACCENT2 := Color("#3d5a80")
const DANGER := Color("#a83232")
const SUIT_RED := Color("#c41e33")
const SUIT_BLACK := Color("#1c1c22")

## 卡牌类型主题：边框 / 渐变两端 / 角标 / 主色
const TYPE_THEME := {
	"基本": {"border": Color("#2f6fa8"), "top": Color("#fdf8ec"), "bottom": Color("#e8eef7"), "badge": "基", "accent": Color("#1d4f7c")},
	"锦囊": {"border": Color("#8e44ad"), "top": Color("#fdf3fb"), "bottom": Color("#efe2f7"), "badge": "锦", "accent": Color("#6a2c86")},
	"装备": {"border": Color("#8a6d1f"), "top": Color("#fbf6e6"), "bottom": Color("#eee2c4"), "badge": "装", "accent": Color("#6b5312")},
}
const FALLBACK_THEME := {"border": Color("#555555"), "top": Color("#f4f4f4"), "bottom": Color("#dcdcdc"), "badge": "牌", "accent": Color("#333333")}

const CARD_W := 102
const CARD_H := 144
## 按钮悬停波纹：子节点自绘并自毁，不参与布局。
const RIPPLE_SCRIPT := preload("res://scripts/ui/ui_ripple.gd")

const FONT_SIZE_TITLE := 44
const FONT_SIZE_HERO := 20
const FONT_SIZE_BODY := 15
const FONT_SIZE_SMALL := 12

const SUIT_SYMBOL := {
	0: "\u2660",  # 黑桃
	1: "\u2665",  # 红桃
	2: "\u2663",  # 梅花
	3: "\u2666",  # 方块
}
const SUIT_NAME := {0: "黑桃", 1: "红桃", 2: "梅花", 3: "方块"}

const KINGDOM_COLOR := {
	"蜀": Color("#2e8b57"),
	"魏": Color("#3d6cb0"),
	"吴": Color("#b04534"),
	"群": Color("#7a7a8c"),
}

## 2V2 队色：与 TEAM_NAMES 下标一一对应，深色底配近黑文字保证小色块可读。
const TEAM_COLOR := {
	0: Color("#d9534f"),
	1: Color("#5b9bd5"),
}

## 身份牌色：座位行的小色块用，和大乱斗（无身份）区分开。
const ROLE_COLOR := {
	"主公": Color("#d9a441"),
	"忠臣": Color("#5aa46a"),
	"反贼": Color("#c05050"),
	"内奸": Color("#a06bb0"),
}


## 创建主色按钮（带 Godot 原生 hover / pressed / disabled 态）。
## h_pad 是左右留白：Button 的最小宽度由样式盒的 content_margin 决定，
## 两三个字的短按钮要用它收窄，不然会把同行标签挤到出省略号。
static func make_button(text: String, bg: Color, font_size: int = FONT_SIZE_BODY,
		h_pad: int = 22, ui_sound: String = "keypress") -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_override("font", ui_font())
	btn.add_theme_font_size_override("font_size", font_size)
	btn.custom_minimum_size = Vector2(0, 42)

	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.set_corner_radius_all(5)
	normal.content_margin_left = h_pad
	normal.content_margin_right = h_pad
	normal.content_margin_top = 9
	normal.content_margin_bottom = 9

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.16)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.18)

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = bg.darkened(0.45)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_color_override("font_color", TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_disabled_color", Color(0.55, 0.55, 0.6))
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# 统一给所有按钮加点击音；Sfx 是 autoload，静态函数里同样可访问。
	# 对战前界面默认用新的 keypress 敲击声；牌桌内按钮用 make_table_button 沿用旧 click。
	btn.pressed.connect(func(): Sfx.play(ui_sound))
	attach_click_fx(btn)
	return btn


## 牌桌内按钮：沿用旧的 click 按键音；对战前界面统一用 make_button 的 keypress 新音。
static func make_table_button(text: String, bg: Color, font_size: int = FONT_SIZE_BODY,
		h_pad: int = 22) -> Button:
	return make_button(text, bg, font_size, h_pad, "click")


## 给任意 BaseButton 挂上统一的「悬停亮一下 + 蓝白波纹 + 微浮 / 按下回弹 / 点击闪」反馈。
## 只动视觉属性（scale / position.y / modulate）和瞬时子节点，不改布局与信号，
## 测试里 emit pressed 不受影响。
static func attach_click_fx(btn: BaseButton) -> void:
	if btn == null or btn.has_meta("click_fx"):
		return
	btn.set_meta("click_fx", true)
	if btn.mouse_default_cursor_shape == Control.CURSOR_ARROW:
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.resized.connect(func(): btn.pivot_offset = btn.size * 0.5)
	btn.mouse_entered.connect(func():
		if btn.disabled:
			return
		_fx_pose(btn, Vector2(1.04, 1.04), 0.12, true)
		_fx_flash(btn)
		_fx_ripple(btn))
	btn.mouse_exited.connect(func():
		_fx_pose(btn, Vector2.ONE, 0.14, false))
	btn.button_down.connect(func():
		if btn.disabled:
			return
		_fx_pose(btn, Vector2(0.955, 0.955), 0.06, btn.is_hovered()))
	btn.button_up.connect(func():
		if btn.disabled:
			return
		_fx_pose(btn, Vector2(1.04, 1.04) if btn.is_hovered() else Vector2.ONE,
				0.16, btn.is_hovered()))
	btn.pressed.connect(func(): _fx_flash(btn))


static func _fx_tween(btn: BaseButton, key: String = "fx_tween") -> Tween:
	var old = btn.get_meta(key, false)
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var tw := btn.create_tween()
	btn.set_meta(key, tw)
	return tw


## 缩放与上浮共用一条位移动画：两者都改视觉位置，分开两条会互相覆盖。
static func _fx_pose(btn: BaseButton, target: Vector2, dur: float, lifted: bool) -> void:
	if btn.pivot_offset == Vector2.ZERO:
		btn.pivot_offset = btn.size * 0.5
	var base_y := btn.position.y
	if lifted:
		if not bool(btn.get_meta("fx_lifted", false)):
			btn.set_meta("fx_base_y", btn.position.y)
			btn.set_meta("fx_lifted", true)
		base_y = float(btn.get_meta("fx_base_y"))
	elif bool(btn.get_meta("fx_lifted", false)):
		base_y = float(btn.get_meta("fx_base_y"))
	var tw := _fx_tween(btn)
	tw.set_parallel(true)
	tw.tween_property(btn, "scale", target, dur) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(btn, "position:y", base_y - (3.0 if lifted else 0.0), dur) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if not lifted and bool(btn.get_meta("fx_lifted", false)):
		## 回位动画结束后才允许下一次悬停重新记录基准位置，
		## 避免鼠标一进一出把还没归位的坐标当成新基准，越悬越歪。
		tw.chain().tween_callback(func():
			if not btn.is_hovered():
				btn.set_meta("fx_lifted", false))


static func _fx_ripple(btn: BaseButton) -> void:
	if not btn.is_inside_tree():
		return
	var ripple: Control = RIPPLE_SCRIPT.new()
	btn.add_child(ripple)
	ripple.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ripple.call("play", FX_GLOW)


static func _fx_flash(btn: BaseButton) -> void:
	## 亮度动画单独一条 tween：不然一入场就把缩放/上浮那条当场掐掉。
	var tw := _fx_tween(btn, "fx_glow_tween")
	btn.modulate = Color(0.86, 0.95, 1.12)
	tw.tween_property(btn, "modulate", Color.WHITE, 0.28) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## 创建输入框。
static func make_input(placeholder: String, initial: String = "") -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.text = initial
	edit.add_theme_font_override("font", ui_font())
	edit.add_theme_font_size_override("font_size", FONT_SIZE_BODY)
	edit.custom_minimum_size = Vector2(200, 36)

	var box := StyleBoxFlat.new()
	box.bg_color = CARD_BG
	box.border_color = Color(0.3, 0.3, 0.42)
	box.set_border_width_all(1)
	box.set_corner_radius_all(4)
	box.content_margin_left = 10
	box.content_margin_right = 10
	edit.add_theme_stylebox_override("normal", box)
	var focus := box.duplicate() as StyleBoxFlat
	focus.border_color = GOLD
	edit.add_theme_stylebox_override("focus", focus)
	edit.add_theme_color_override("font_color", TEXT)
	edit.add_theme_color_override("font_placeholder_color", TEXT_DIM)
	return edit


## 创建带圆角的面板容器。
static func make_panel(bg: Color = PANEL, radius: int = 8) -> PanelContainer:
	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.set_corner_radius_all(radius)
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", box)
	return panel


static func label(text: String, size: int = FONT_SIZE_BODY, color: Color = TEXT) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_override("font", ui_font())
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	return lbl


## 悬停说明的统一外观。引擎默认 tooltip 字号小、底色和桌面糊成一片，
## 而牌义动辄两三行，不放大根本读不动。挂到界面根控件上，子控件自动继承。
static func tooltip_theme() -> Theme:
	var t := Theme.new()
	t.default_font = ui_font()
	var box := StyleBoxFlat.new()
	box.bg_color = Color("#0b111cf5")
	box.border_color = Color(GOLD, 0.5)
	box.set_border_width_all(1)
	box.set_corner_radius_all(5)
	box.content_margin_left = 11
	box.content_margin_right = 11
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	t.set_stylebox("panel", "TooltipPanel", box)
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 14)
	return t


# ---------------------------------------------------------------------------
# 圆角矩形绘制
# 本引擎版本的 CanvasItem 没有 draw_round_rect()，
# 这里用「四角圆弧采样 + draw_polygon / draw_polyline」自行实现。
# ---------------------------------------------------------------------------

## 圆角矩形轮廓采样点（屏幕上顺时针，从左上角的左端点开始）。
static func round_rect_points(rect: Rect2, radius: float, detail: int = 8) -> PackedVector2Array:
	var w := rect.size.x
	var h := rect.size.y
	var r := clampf(radius, 0.0, minf(w, h) * 0.5)
	if r <= 0.6:
		return PackedVector2Array([
				rect.position,
				Vector2(rect.position.x + w, rect.position.y),
				Vector2(rect.position.x + w, rect.position.y + h),
				Vector2(rect.position.x, rect.position.y + h)])

	var centers := [
			Vector2(rect.position.x + r, rect.position.y + r),           # 左上
			Vector2(rect.position.x + w - r, rect.position.y + r),        # 右上
			Vector2(rect.position.x + w - r, rect.position.y + h - r),    # 右下
			Vector2(rect.position.x + r, rect.position.y + h - r),        # 左下
	]
	var start_deg := [180.0, 270.0, 0.0, 90.0]
	var steps := maxi(2, detail)
	var pts := PackedVector2Array()
	for i in 4:
		var a0 := deg_to_rad(float(start_deg[i]))
		for s in steps + 1:
			var ang := a0 + deg_to_rad(90.0) * float(s) / float(steps)
			pts.append(centers[i] + Vector2(cos(ang), sin(ang)) * r)
	return pts


## 填充圆角矩形。
static func fill_round_rect(item: CanvasItem, rect: Rect2, radius: float,
		color: Color, detail: int = 8) -> void:
	var pts := round_rect_points(rect, radius, detail)
	var colors := PackedColorArray()
	colors.resize(pts.size())
	colors.fill(color)
	item.draw_polygon(pts, colors)


## 描边圆角矩形。
static func stroke_round_rect(item: CanvasItem, rect: Rect2, radius: float,
		color: Color, width: float = 1.0, detail: int = 8) -> void:
	var pts := round_rect_points(rect, radius, detail)
	pts.append(pts[0])
	item.draw_polyline(pts, color, maxf(1.0, width), true)


## 第 y 行在圆角矩形内的水平范围 (x0, x1)，供逐行渐变裁剪使用。
static func round_row_span(width: float, height: float, radius: float, y: float) -> Vector2:
	var r := clampf(radius, 0.0, minf(width, height) * 0.5)
	if r <= 0.6:
		return Vector2(0.0, width)
	var dy := 0.0
	if y < r:
		dy = r - y
	elif y > height - r:
		dy = y - (height - r)
	else:
		return Vector2(0.0, width)
	var half := sqrt(maxf(0.0, r * r - dy * dy))
	return Vector2(r - half, width - r + half)


## 同步清空子节点：queue_free() 是帧末才真正释放，若只靠它，
## 同一帧内连续两次刷新会让旧控件残留、新控件叠加计数错误。
## 先 remove_child 立即摘除，再 queue_free 释放内存。
static func clear_children_sync(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
