extends Control
class_name FxLayer

## 桌面特效层：飞牌、出牌展示、伤害飘字、受击闪光。
##
## 整层忽略鼠标事件，叠在场景最上方，只做表现、不参与逻辑，
## 因此任何特效失败都不会影响对局。

const CHIP_W := 54.0
const CHIP_H := 72.0
const MAX_PLAQUES := 3
const PENDING_NAME_H := 18.0

const KIND_COLOR := {
	"基本": Color("#2f6fa8"),
	"锦囊": Color("#8e44ad"),
	"装备": Color("#8a6d1f"),
}
const KIND_FALLBACK := Color("#6a6a78")

## 待结算牌：压在桌面中央等响应链结束，结算完再飞回弃牌堆。
var _pending_layer: Control
var _pending: Array = []
var _pending_dst := Vector2.ZERO
var _pending_on_release := Callable()

## 中央展示区：最近打出的牌，自上而下堆叠、自动淡出。
var _plaques: VBoxContainer
var _pulse_tweens := {}
## 目标候选框（特效层坐标系内的矩形），空数组时不跑 _process。
var _marks: Array = []
## 当前行动者的座位框：非空就一直呼吸，抬眼就知道这一手是谁的。
var _focus := Rect2()
## 出牌落点的扩散光环：{at, color, r, t, node}
var _bursts: Array = []
var _mark_t := 0.0


func _init() -> void:
	name = "FxLayer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(false)

	_pending_layer = Control.new()
	_pending_layer.name = "PendingCards"
	_pending_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pending_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_pending_layer)

	_plaques = VBoxContainer.new()
	_plaques.name = "Plaques"
	_plaques.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plaques.alignment = BoxContainer.ALIGNMENT_BEGIN
	_plaques.add_theme_constant_override("separation", 6)
	add_child(_plaques)


## 由宿主布局决定展示区位置：在特效层坐标系内水平居中。
## 高度必须给足，容器高度为 0 时子节点拿不到有效尺寸。
func place_plaques(center_x: float, top_y: float, width: float, height: float = 150.0) -> void:
	_plaques.offset_left = center_x - width / 2.0
	_plaques.offset_right = center_x + width / 2.0
	_plaques.offset_top = top_y
	_plaques.offset_bottom = top_y + height
	_plaques.grow_horizontal = Control.GROW_DIRECTION_BOTH


# ---------------------------------------------------------------------------
# 出牌展示
# ---------------------------------------------------------------------------

## 在桌面中央挂出「谁 使用【什么】」，停留后淡出。
func show_played(actor: String, card_name: String, kind: String = "锦囊") -> void:
	if actor.is_empty() and card_name.is_empty():
		return
	## 桌面中央正在展示待结算牌时，文本牌先让位，避免叠在牌面上。
	if not _pending.is_empty():
		return
	var tint := kind_color(kind)

	var plaque := PanelContainer.new()
	plaque.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plaque.add_theme_stylebox_override("panel", _plaque_style(tint))

	var lbl := GameTheme.label(
			"%s 使用【%s】" % [actor, card_name], GameTheme.FONT_SIZE_BODY, Color("#f5f0e0"))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	plaque.add_child(lbl)

	# 只保留最近几条，超出的直接摘掉，避免长时间堆积。
	while _plaques.get_child_count() >= MAX_PLAQUES:
		var oldest := _plaques.get_child(0)
		_plaques.remove_child(oldest)
		oldest.queue_free()

	_plaques.add_child(plaque)
	plaque.pivot_offset = Vector2(150, 12)
	plaque.modulate.a = 0.0
	plaque.scale = Vector2(0.92, 0.92)

	var tw := create_tween()
	# set_parallel(true) 会影响之后所有步骤，所以并行段结束必须显式切回串行，
	# 否则尾部的 queue_free 回调会在第 0 秒就执行，展示牌一闪即消失。
	tw.set_parallel(true)
	tw.tween_property(plaque, "modulate:a", 1.0, 0.14)
	tw.tween_property(plaque, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK)
	tw.set_parallel(false)
	tw.tween_interval(1.7)
	tw.tween_property(plaque, "modulate:a", 0.0, 0.5).set_ease(Tween.EASE_IN)
	tw.tween_callback(plaque.queue_free)


func _plaque_style(tint: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.05, 0.06, 0.10, 0.92)
	box.border_color = Color(tint, 0.9)
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 6
	box.content_margin_bottom = 6
	return box


static func kind_color(kind: String) -> Color:
	return KIND_COLOR.get(kind, KIND_FALLBACK)


static func kind_of_card(card: Dictionary) -> String:
	match int(card.get("card_type", -1)):
		0:
			return "基本"
		1:
			return "锦囊"
		2:
			return "装备"
	return "锦囊"


# ---------------------------------------------------------------------------
# 待结算牌：留在桌面中央，结算完再飞回弃牌堆
# ---------------------------------------------------------------------------

## 把引擎当前这批未结算牌同步到桌上。只增删/移动卡牌控件，不改任何规则状态。
## records 每项：{player_id, player_name, card, to_discard}。
func sync_pending(records: Array, center: Vector2, max_width: float,
		discard_dst: Vector2, on_release: Callable = Callable()) -> void:
	_pending_dst = discard_dst
	_pending_on_release = on_release
	var wanted: Array = []
	var counts := {}
	for raw in records:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = raw
		var card: Dictionary = rec.get("card", {})
		if card.is_empty():
			continue
		var base := "%s:%d" % [String(rec.get("player_id", "")), int(card.get("card_id", -1))]
		var n := int(counts.get(base, 0))
		counts[base] = n + 1
		wanted.append({"key": base + ":" + str(n), "rec": rec})

	## 先摘掉已经结算完的牌。
	var keep: Array = []
	for entry in _pending:
		var still := false
		for item in wanted:
			if String(item["key"]) == String(entry["key"]):
				still = true
				break
		if still:
			entry["rec"] = (wanted.filter(func(w): return String(w["key"]) == String(entry["key"]))[0] as Dictionary)["rec"]
			keep.append(entry)
		else:
			_retire_pending(entry)
	_pending = keep

	## 新打出的牌挂到中央。
	for item in wanted:
		var key := String(item["key"])
		var exists := false
		for entry in _pending:
			if String(entry["key"]) == key:
				exists = true
				break
		if exists:
			continue
		var entry := _make_pending_entry(item["rec"], key, center)
		_pending.append(entry)

	## 有牌挂在中央时收起文本牌，结算完再恢复。
	if not _pending.is_empty():
		while _plaques.get_child_count() > 0:
			var old := _plaques.get_child(0)
			_plaques.remove_child(old)
			old.queue_free()
	_plaques.visible = _pending.is_empty()
	_layout_pending(center, max_width)


## 这张牌是否正挂在中央待结算（TableFx 据此不再把它立刻飞进弃牌堆）。
func pending_covers(pid: String, card_name: String) -> bool:
	for entry in _pending:
		var rec: Dictionary = entry["rec"]
		if String(rec.get("player_id", "")) != pid:
			continue
		var card: Dictionary = rec.get("card", {})
		if String(card.get("name", "")) == card_name:
			return true
	return false


func _make_pending_entry(rec: Dictionary, key: String, center: Vector2) -> Dictionary:
	var card: Dictionary = rec.get("card", {})
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size = Vector2(CardView.W, CardView.H + PENDING_NAME_H)
	holder.position = center - holder.size / 2.0
	holder.pivot_offset = holder.size / 2.0

	var lbl := Label.new()
	lbl.text = String(rec.get("player_name", ""))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.position = Vector2.ZERO
	lbl.size = Vector2(CardView.W, PENDING_NAME_H)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.add_theme_font_override("font", GameTheme.ui_font())
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color("#e8eefc"))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("outline_size", 4)
	holder.add_child(lbl)

	var view := CardView.new()
	view.position = Vector2(0, PENDING_NAME_H)
	view.size = Vector2(CardView.W, CardView.H)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.setup(card, false, true)
	view.set_process(false)
	holder.add_child(view)

	_pending_layer.add_child(holder)
	holder.modulate.a = 0.0
	holder.scale = Vector2(0.84, 0.84)
	var tw := holder.create_tween()
	tw.set_parallel(true)
	tw.tween_property(holder, "modulate:a", 1.0, 0.14)
	tw.tween_property(holder, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return {"key": key, "rec": rec, "holder": holder}


func _retire_pending(entry: Dictionary) -> void:
	var holder := entry["holder"] as Control
	if holder == null or not is_instance_valid(holder):
		return
	var rec: Dictionary = entry["rec"]
	var card: Dictionary = rec.get("card", {})
	var card_name := String(card.get("name", ""))
	var kind := kind_of_card(card)
	if not bool(rec.get("to_discard", true)):
		var fade := holder.create_tween()
		fade.tween_property(holder, "modulate:a", 0.0, 0.22)
		fade.tween_callback(holder.queue_free)
		return
	var src := holder.position + holder.size / 2.0
	var dst := _pending_dst
	var dist := src.distance_to(dst)
	var duration := clampf(dist / 1000.0, 0.18, 0.42)
	var flight := {
		"node": holder,
		"src": src,
		"dst": dst,
		"ctrl": (src + dst) / 2.0 + Vector2(0, -maxf(36.0, dist * 0.16)),
		"half": holder.size / 2.0,
	}
	var on_release := _pending_on_release
	var tw := holder.create_tween()
	tw.tween_method(_step_flight.bind(flight), 0.0, 1.0, duration).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(func():
		if on_release.is_valid():
			on_release.call(card_name, kind, dst))
	tw.tween_property(holder, "modulate:a", 0.0, 0.14)
	tw.tween_callback(holder.queue_free)


func _layout_pending(center: Vector2, max_width: float) -> void:
	var n := _pending.size()
	if n == 0:
		return
	var w := float(CardView.W)
	var h := float(CardView.H + PENDING_NAME_H)
	var step := w + 12.0
	var max_w := maxf(max_width, w)
	if n > 1 and w + step * float(n - 1) > max_w:
		step = maxf(26.0, (max_w - w) / float(n - 1))
	var total := w + step * float(n - 1)
	var start_x := center.x - total / 2.0
	var base_y := center.y - h / 2.0
	for i in n:
		var holder := _pending[i]["holder"] as Control
		if holder == null or not is_instance_valid(holder):
			continue
		var target := Vector2(start_x + step * float(i), base_y)
		holder.pivot_offset = holder.size / 2.0
		if holder.position.distance_to(target) > 0.5 and holder.modulate.a >= 1.0:
			var tw := holder.create_tween()
			tw.tween_property(holder, "position", target, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		else:
			holder.position = target


# ---------------------------------------------------------------------------
# 飞牌
# ---------------------------------------------------------------------------

## 卡牌沿贝塞尔弧线从 src 飞到 dst。给了 on_land 就在触到落点那一刻回调一次
## （弃牌堆据此让牌摞沉一下），随后牌片淡出——读起来是「交到了那一摞上」，
## 而不是凭空消失。
func fly_card(card_name: String, kind: String, src: Vector2, dst: Vector2,
		on_land: Callable = Callable()) -> void:
	if card_name.is_empty():
		return
	_launch(_face_chip(card_name, kind), src, dst, on_land)


## 牌背飞行：从牌堆摸出来的牌，落到手上之前不该剧透牌名。
func fly_back(src: Vector2, dst: Vector2, on_land: Callable = Callable()) -> void:
	_launch(_back_chip(), src, dst, on_land)


func _launch(chip: Control, src: Vector2, dst: Vector2, on_land: Callable = Callable()) -> void:
	chip.position = src - chip.size / 2.0
	add_child(chip)
	chip.move_to_front()

	var dist := src.distance_to(dst)
	var duration := clampf(dist / 1000.0, 0.16, 0.42)
	var flight := {
		"node": chip,
		"src": src,
		"dst": dst,
		"ctrl": (src + dst) / 2.0 + Vector2(0, -maxf(36.0, dist * 0.16)),
		"half": chip.size / 2.0,
	}

	var tw := create_tween()
	tw.tween_method(_step_flight.bind(flight), 0.0, 1.0, duration)
	if on_land.is_valid():
		tw.tween_callback(on_land)
	tw.tween_property(chip, "modulate:a", 0.0, 0.14)
	tw.tween_callback(chip.queue_free)


func _face_chip(card_name: String, kind: String) -> Panel:
	var tint := kind_color(kind)
	var chip := _chip_panel()
	chip.add_theme_stylebox_override("panel", _chip_style(tint))

	var lbl := GameTheme.label(card_name, 13, tint.darkened(0.25))
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	lbl.clip_text = true
	lbl.max_lines_visible = 3
	chip.add_child(lbl)
	return chip


func _back_chip() -> Panel:
	var chip := _chip_panel()
	chip.add_theme_stylebox_override("panel", _back_style())
	return chip


func _chip_panel() -> Panel:
	var chip := Panel.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.custom_minimum_size = Vector2(CHIP_W, CHIP_H)
	chip.size = Vector2(CHIP_W, CHIP_H)
	chip.pivot_offset = Vector2(CHIP_W / 2.0, CHIP_H / 2.0)
	return chip


func _step_flight(t: float, flight: Dictionary) -> void:
	var node := flight["node"] as Control
	if node == null or not is_instance_valid(node):
		return
	var u := 1.0 - t
	var src: Vector2 = flight["src"]
	var ctrl: Vector2 = flight["ctrl"]
	var dst: Vector2 = flight["dst"]
	var p := src * (u * u) + ctrl * (2.0 * u * t) + dst * (t * t)
	node.position = p - (flight["half"] as Vector2)
	var s := 1.0 - 0.42 * t
	node.scale = Vector2(s, s)


func _chip_style(tint: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.95, 0.93, 0.86)
	box.border_color = tint
	box.set_border_width_all(2)
	box.set_corner_radius_all(5)
	box.shadow_color = Color(0, 0, 0, 0.45)
	box.shadow_size = 6
	return box


## 牌背：与 CardPile 同一套绿底金边，飞起来才认得出是从牌堆拿的。
func _back_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	## 飞出去的牌背要跟牌堆上那一摞同色，否则「从牌堆摸出来」读起来就断了。
	var skin := Skins.current_card()
	box.bg_color = skin.get("back", Color("#1d3a2c"))
	box.border_color = skin.get("back_edge", Color("#c8a94a"))
	box.set_border_width_all(2)
	box.set_corner_radius_all(5)
	box.shadow_color = Color(0, 0, 0, 0.45)
	box.shadow_size = 6
	return box


# ---------------------------------------------------------------------------
# 飘字
# ---------------------------------------------------------------------------

## 在 at 位置弹出一个上浮消失的数字（-3 / +1）。
func float_number(text: String, color: Color, at: Vector2, font_size: int = 26) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	lbl.add_theme_constant_override("outline_size", 6)

	var f := GameTheme.ui_font()
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 10.0
	lbl.size = Vector2(w, font_size + 10)
	lbl.position = at - Vector2(w / 2.0, 0)
	lbl.pivot_offset = Vector2(w / 2.0, 0)

	add_child(lbl)
	lbl.move_to_front()
	lbl.scale = Vector2(1.5, 1.5)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK)
	tw.tween_property(lbl, "position:y", lbl.position.y - 48.0, 0.95).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.55).set_delay(0.4)
	tw.set_parallel(false)
	tw.tween_callback(lbl.queue_free)


## 技能 / 装备等提示性文字，落在飘字上方一点，字号更小。
func float_text(text: String, color: Color, at: Vector2) -> void:
	float_number(text, color, at - Vector2(0, 22), 16)


# ---------------------------------------------------------------------------
# 高亮 / 闪光
# ---------------------------------------------------------------------------

## 受击闪光：整块面板短暂偏色。
## 用 modulate 而不是改 position，因为玩家行由容器布局，位置会被下一帧覆盖。
func pulse(node: Control, color: Color, duration: float = 0.32) -> void:
	if node == null or not is_instance_valid(node):
		return
	if bool(_pulse_tweens.get(node.get_instance_id(), false)):
		return
	_pulse_tweens[node.get_instance_id()] = true

	## 回到调用前那份 modulate，不是回到纯白：阵亡座位本来就压了透明度，
	## 硬写 WHITE 会把灰掉的牌位顺手点亮。
	var base := node.modulate
	var tw := create_tween()
	tw.tween_property(node, "modulate", Color(Color(color), base.a), duration * 0.25)
	tw.tween_property(node, "modulate", base, duration)
	tw.tween_callback(func(): _pulse_tweens.erase(node.get_instance_id()))


# ---------------------------------------------------------------------------
# 落点光环
# ---------------------------------------------------------------------------

## 在 at 炸开一圈扩散光 + 八点火星：出牌命中、锦囊生效那一刻补一下视野。
## 不引粒子系统：桌面同时最多挂两三发，画几条线既够看也好收。
func burst(at: Vector2, color: Color, radius := 46.0, life := 0.42) -> void:
	if _bursts.size() > 8:
		_bursts.pop_front()
	_bursts.append({"at": at, "color": color, "r": radius, "age": 0.0,
			"life": life, "spin": randf() * TAU})
	_wake()


func bursts() -> Array:
	return _bursts


func _draw_burst(b: Dictionary) -> void:
	var k := clampf(float(b["age"]) / maxf(0.001, float(b["life"])), 0.0, 1.0)
	var col: Color = b["color"]
	var at: Vector2 = b["at"]
	var rad := float(b["r"]) * (0.34 + 0.66 * k)
	var fade := 1.0 - k
	draw_arc(at, rad, 0.0, TAU, 40, Color(col.r, col.g, col.b, 0.72 * fade), 2.4)
	var spin := float(b["spin"])
	for i in 8:
		var ang := TAU * float(i) / 8.0 + spin
		draw_circle(at + Vector2(cos(ang), sin(ang)) * rad * 1.14,
				2.2 * fade + 0.5, Color(col.r, col.g, col.b, 0.5 * fade))


# ---------------------------------------------------------------------------
# 目标候选高亮
# ---------------------------------------------------------------------------

## 把所有「这一下点下去有意义」的座位框起来；传空数组即清除。
## 只在本层 _draw，不往座位行里塞子节点：座位行每次刷新都重建，挂上去的框会被一起清掉。
func set_marks(rects: Array) -> void:
	if _same_marks(rects):
		return
	_marks = rects.duplicate()
	_wake()
	queue_redraw()


## 当前行动者的座位框（特效层坐标系），传空 Rect2 即清除。
## 桌面一圈牌里只有一块在慢慢呼吸，玩家抬眼就知道这一手归谁，
## 不用去顶栏念那行「第 3 回合 · 出牌阶段 · 小明」。
func set_focus(rect: Rect2) -> void:
	if rect == _focus:
		return
	_focus = rect
	_wake()
	queue_redraw()


func focus_rect() -> Rect2:
	return _focus


## 有东西在呼吸才要帧：两样都空了就停掉 _process，静息时一分钱不花。
func _wake() -> void:
	set_process(not _marks.is_empty() or _focus.size.x > 0.0 or not _bursts.is_empty())


func marks() -> Array:
	return _marks


## 座位行位置每帧都可能在变，但目标集合变得没这么快；
## 内容一致就跳过，免得每帧都重画一次呼吸动画的相位被重置。
func _same_marks(rects: Array) -> bool:
	if rects.size() != _marks.size():
		return false
	for i in rects.size():
		if (rects[i] as Rect2) != _marks[i]:
			return false
	return true


func _process(delta: float) -> void:
	_mark_t += delta
	## 光环靠年龄推进，不挂 tween：一次性特效不该再各自占一条 tween，
	## 机器人连打十张牌时这里最多也就同时挂着几条，删干净就停帧。
	for i in range(_bursts.size() - 1, -1, -1):
		var b := _bursts[i] as Dictionary
		b["age"] = float(b["age"]) + delta
		if float(b["age"]) >= float(b["life"]):
			_bursts.remove_at(i)
	_wake()
	queue_redraw()


func _draw() -> void:
	_draw_focus()
	for raw in _marks:
		_draw_mark(raw as Rect2)
	for raw in _bursts:
		_draw_burst(raw as Dictionary)


## 行动者那块牌：底色先染一层暖金，再沿边描一道越来越亮的呼吸光。
## 亮度只到「一眼挑得出来」，压不住牌上的体力数字和手牌数。
func _draw_focus() -> void:
	if _focus.size.x <= 0.0 or _focus.size.y <= 0.0:
		return
	var gold := GameTheme.GOLD
	var breath := 0.5 + 0.5 * sin(_mark_t * 2.1)
	var body := Rect2(_focus.position + Vector2(1, 1), _focus.size - Vector2(2, 2))
	draw_rect(body, Color(gold.r, gold.g, gold.b, 0.13 + 0.09 * breath), true)
	GameTheme.stroke_round_rect(self, _focus, 6.0,
			Color(gold.r, gold.g, gold.b, 0.55 + 0.35 * breath), 2.2, 10)
	GameTheme.stroke_round_rect(self, _focus.grow(-1.6), 4.6,
			Color(1, 0.94, 0.72, 0.28 + 0.30 * breath), 1.0, 10)


## 四角括号 + 一层极淡的金底：远读作「这块能点」，近看又不挡座位上的字。
func _draw_mark(rect: Rect2) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var breath := 0.5 + 0.5 * sin(_mark_t * 4.2)
	var gold := GameTheme.GOLD
	var body := Rect2(rect.position + Vector2(1, 1), rect.size - Vector2(2, 2))
	draw_rect(body, Color(gold.r, gold.g, gold.b, 0.08 + 0.07 * breath), true)
	draw_rect(body, Color(gold.r, gold.g, gold.b, 0.20), false, 1.0)

	var l := clampf(minf(rect.size.x, rect.size.y) * 0.32, 8.0, 20.0)
	var hard := Color(gold.r, gold.g, gold.b, 0.55 + 0.40 * breath)
	var corners := [
			[body.position, Vector2(1, 1)],
			[Vector2(body.end.x, body.position.y), Vector2(-1, 1)],
			[body.end, Vector2(-1, -1)],
			[Vector2(body.position.x, body.end.y), Vector2(1, -1)],
	]
	for entry in corners:
		var at: Vector2 = entry[0]
		var dir: Vector2 = entry[1]
		draw_line(at, at + dir * Vector2(l, 0.0), hard, 2.5)
		draw_line(at, at + dir * Vector2(0.0, l), hard, 2.5)
