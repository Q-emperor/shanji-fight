class_name Backdrop
extends RefCounted

## 首页与联机大厅的「白天 / 夜晚」背景：同一处校门的两张照片叠在一起，
## 夜晚那张一直躺在下面，白天那张盖在上面只调透明度，所以中间过程天然是交叉溶解。
## 档位存在 Settings.menu_bg_mode：auto 按表挑，day / night 由玩家钉死。

const NIGHT := "res://assets/menu_bg.webp"
const DAY := "res://assets/menu_bg_day.webp"

## 渐变时长：再短就看不出是「淡进去」，再长会让左下角那颗按钮显得迟钝。
const FADE_SECONDS := 0.9

## 自动档的白天区间：[6, 18) 点。傍晚六点整就该切回夜景——
## 天黑得早的城市里，六点半的校门已经看不清了。
const DAY_START_HOUR := 6
const DAY_END_HOUR := 18

## 白天那张宽到超过这个宽高比就当全景横扫，否则按普通照片铺满。
## 16:9 的屏幕是 1.78，32:9 的带鱼屏也才 3.56，中间留足了换图的余地。
const PAN_ASPECT := 2.2

## 人挂在菜单上不动也会跨过点，所以每隔一会儿复核一次小时数。
const AUTO_RECHECK_SECONDS := 60.0

const MODE_AUTO := "auto"
const MODE_DAY := "day"
const MODE_NIGHT := "night"
const MODES := [MODE_AUTO, MODE_DAY, MODE_NIGHT]

const MODE_LABEL := {MODE_AUTO: "自动", MODE_DAY: "白天", MODE_NIGHT: "夜晚"}


static func is_daytime(hour: int) -> bool:
	return hour >= DAY_START_HOUR and hour < DAY_END_HOUR


static func hour_now() -> int:
	return int(Time.get_datetime_dict_from_system().hour)


## 这一档要的是白天那张还是夜晚那张：auto 看表，另两档不看表。
static func wants_day(mode: String, hour: int) -> bool:
	match mode:
		MODE_DAY:
			return true
		MODE_NIGHT:
			return false
		_:
			return is_daytime(hour)


## 左下角那颗按钮点一下走一格：自动 → 白天 → 夜晚 → 自动。
static func next_mode(mode: String) -> String:
	var i := MODES.find(mode)
	return MODES[(i + 1) % MODES.size()] if i >= 0 else MODE_AUTO


## 按钮文案：钉死时只说钉死的那档，自动时把「现在实际是哪档」也写出来，
## 不然玩家看着一张夜景图配「自动」两个字，会以为按钮坏了。
static func toggle_text(mode: String, hour: int) -> String:
	var label := String(MODE_LABEL.get(mode, MODE_LABEL[MODE_AUTO]))
	if mode != MODE_AUTO:
		return "背景：%s" % label
	return "背景：自动（现在 %s）" % (MODE_LABEL[MODE_DAY] if is_daytime(hour) else MODE_LABEL[MODE_NIGHT])


## 摆两层照片 + 一层压暗。base_name 是夜晚那层的节点名，白天那层在其后加 "Day"。
## 压暗层给文字让路，但两张照片需要的量不一样：夜景那张有射灯的光斑，压得狠；
## 白天那张整幅都亮，照同一个数压下去就成了一层灰，所以另给一档（不给就沿用）。
static func build(parent: Node, base_name: String, dim_night: Color, dim_day := Color()) -> void:
	_photo(parent, base_name, NIGHT)
	var day := _day_layer(parent, base_name + "Day")
	day.modulate.a = 0.0

	var dim := ColorRect.new()
	dim.name = base_name + "Dim"
	dim.color = dim_night
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(dim)
	if dim_day.a > 0.0:
		## 两档 alpha 都存下来：压暗层自己那份会被 tween 改掉，来回切要靠这两个数复原。
		dim.set_meta("night_alpha", dim_night.a)
		dim.set_meta("day_alpha", dim_day.a)


## 按档位把背景切过去，返回切完之后显示的是不是白天那张。
## instant=true 用于界面刚建起来时：没有「上一张」可溶，直接落位。
static func refresh(parent: Node, base_name: String, mode: String, instant := false) -> bool:
	var day := parent.get_node_or_null(NodePath(base_name + "Day")) as CanvasItem
	if day == null:
		return false
	var dim := parent.get_node_or_null(NodePath(base_name + "Dim")) as ColorRect
	var want := wants_day(mode, hour_now())
	var target := 1.0 if want else 0.0
	if is_equal_approx(day.modulate.a, target):
		## 已经到位也要把在飞的旧 tween 收掉：连点两下时，前一段渐变要是继续跑完，
		## 会把刚定下来的这一层又拽回上一张去。
		_kill_fade(day)
		return want
	_kill_fade(day)
	if instant:
		_set_alphas(day, dim, target)
		return want
	var tw := day.create_tween()
	tw.tween_method(func(t: float): _set_alphas(day, dim, t), day.modulate.a, target, FADE_SECONDS)
	day.set_meta("fade", tw)
	return want


## 照片和压暗层一起走：透明度从 0 走到 1 的过程里，压暗量也在两档之间线性过渡。
static func _set_alphas(day: CanvasItem, dim: ColorRect, t: float) -> void:
	day.modulate.a = t
	if dim == null or not dim.has_meta("day_alpha"):
		return
	var c := dim.color
	c.a = lerpf(float(dim.get_meta("night_alpha")), float(dim.get_meta("day_alpha")), t)
	dim.color = c


static func _kill_fade(day: CanvasItem) -> void:
	if not day.has_meta("fade"):
		return
	var tw = day.get_meta("fade")
	if tw is Tween:
		tw.kill()
	day.remove_meta("fade")


## 照片按 16:9 裁好，铺满时不再二次裁切；窗口更宽（带鱼屏）才由 COVERED 切上下。
static func _photo(parent: Node, node_name: String, path: String) -> CanvasItem:
	return _photo_rect(parent, node_name, load(path) as Texture2D)


static func _photo_rect(parent: Node, node_name: String, tex: Texture2D) -> CanvasItem:
	var photo := TextureRect.new()
	photo.name = node_name
	photo.texture = tex
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo.set_anchors_preset(Control.PRESET_FULL_RECT)
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(photo)
	return photo


## 白天那一层：全景图交给 Panorama 横扫，普通比例的图还是原地铺满。
## 走哪条路只看图本身的宽高比，换图不用改代码，也就不会出现「换了图还在扫」。
static func _day_layer(parent: Node, node_name: String) -> CanvasItem:
	var tex := load(DAY) as Texture2D
	if tex == null or float(tex.get_width()) / float(tex.get_height()) <= PAN_ASPECT:
		return _photo_rect(parent, node_name, tex)
	var pan := Panorama.new()
	pan.name = node_name
	pan.texture = tex
	pan.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(pan)
	return pan
