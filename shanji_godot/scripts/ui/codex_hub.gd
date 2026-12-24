extends Control
class_name CodexHub

## 图鉴入口：三张手牌造型的牌，牌面中心是图标，牌下方写名称。
## 排布参考杀戮尖塔手牌扇形教程：中间高两边低、外牌外倾，
## 悬停的牌抬起放大回正，其他牌向两边散开并略微下沉。
## 默认是 图鉴第一层（角色图鉴 / 牌意一览 / 事件）；
## 传入 entries_override 可复用为牌类第一层（基本牌 / 锦囊牌 / 装备牌）。

signal chosen(kind: String)

var entries_override: Array = []

## 教程参数（card_fan_demo: hand.gd / card_ui.gd）
const ROT_MAX := 0.2             ## 最大旋转角度（弧度，约 11.5°）
const CARD_GAP := 14.0           ## 三张牌之间留一点缝，摆开一点
const SCATTER_OFFSET := 120.0    ## 悬停时其他卡牌散开的额外距离
const ARC_HEIGHT := 40.0         ## 弧形最大高度
const HOVER_LIFT := 100.0        ## 悬停时提升的像素高度
const HOVER_SCALE := 1.5         ## 悬停时放大倍数
const SETTLE_SPEED := 14.0       ## 平滑跟随速度（接近教程 0.3s SINE EASE_OUT）

const CELL_W := CodexFlashCard.CONTROL_W
const CELL_H := CodexFlashCard.CONTROL_H

var _cards: Array[Control] = []
var _kinds: Array[String] = []
var _base_pos: Array[Vector2] = []
var _base_rot: Array[float] = []
var _base_arc: Array[float] = []
var _cur_pos: Array[Vector2] = []
var _cur_rot: Array[float] = []
var _cur_scale: Array[float] = []
var _hovered := -1
var _forced_hover := -1
var _layout_ready := false


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	resized.connect(_recalc_base)
	set_process(true)


func _build() -> void:
	var entries := entries_override
	if entries.is_empty():
		entries = [
			{"kind": "heroes", "title": "角色图鉴", "en": "PERSONNEL", "icon": "codex",
				"type": "基本", "badge": "鉴", "node": "CodexCardHeroes"},
			{"kind": "cards", "title": "牌意一览", "en": "CARD GUIDE", "icon": "cards",
				"type": "锦囊", "badge": "牌", "node": "CodexCardCards"},
			{"kind": "events", "title": "事件", "en": "FIELD GUIDE", "icon": "events",
				"type": "装备", "badge": "事", "node": "CodexCardEvents"},
		]
	for e in entries:
		var card := CodexFlashCard.new()
		card.name = String(e["node"])
		card.title = String(e["title"])
		card.en = String(e["en"])
		card.icon_kind = String(e["icon"])
		card.card_type = String(e["type"])
		card.badge_text = String(e["badge"])
		card.chosen.connect(func(): chosen.emit(String(e["kind"])))
		add_child(card)
		_cards.append(card)
		_kinds.append(String(e["kind"]))
		_cur_pos.append(Vector2.ZERO)
		_cur_rot.append(0.0)
		_cur_scale.append(1.0)
	_recalc_base()


## 扇形基准排布：t 从 -1（最左）到 1（最右），外牌倾斜、两翼下沉。
func _recalc_base() -> void:
	var n := _cards.size()
	if n == 0 or size.x <= 0.0 or size.y <= 0.0:
		return
	var card_w := CodexFlashCard.CARD_W
	## 三张牌摆开一点：每张牌之间留 CARD_GAP 的缝；窗口窄时再收紧。
	var spacing := card_w + CARD_GAP
	if n > 1:
		spacing = minf(card_w + CARD_GAP, (size.x - 80.0 - card_w * float(n)) / float(n - 1))
		spacing = maxf(spacing, -card_w * 0.7)
	var step := card_w + spacing
	var total_width := spacing * float(n - 1) + card_w * float(n)
	var start_x := (size.x - total_width) * 0.5
	## 竖向基准：既给悬停抬升留出上方空间，也让牌下标题落在窗口内。
	var base_y := clampf(size.y * 0.38, 150.0, maxf(150.0, size.y - 310.0))

	_base_pos.resize(n)
	_base_rot.resize(n)
	_base_arc.resize(n)
	var control_offset_x := (CELL_W - card_w) * 0.5
	for i in n:
		var t := 0.0 if n <= 1 else (float(i) / float(n - 1)) * 2.0 - 1.0
		var rot := t * ROT_MAX
		var arc := -ARC_HEIGHT * t * t + ARC_HEIGHT
		var visual_left := start_x + step * float(i)
		_base_pos[i] = Vector2(visual_left - control_offset_x, base_y - arc)
		_base_rot[i] = rot
		_base_arc[i] = arc
	_layout_ready = true
	## 首次排布直接落位，不做入场漂移；之后窗口变化时平滑跟上。
	for i in n:
		_apply_target(i, true)


func _process(delta: float) -> void:
	if not _layout_ready:
		return
	_update_hover()
	var k := 1.0 - exp(-SETTLE_SPEED * delta)
	for i in _cards.size():
		var card := _cards[i]
		var target := _target_of(i)
		_cur_pos[i] = _cur_pos[i].lerp(target["pos"], k)
		_cur_rot[i] = lerpf(_cur_rot[i], float(target["rot"]), k)
		_cur_scale[i] = lerpf(_cur_scale[i], float(target["scale"]), k)
		card.position = _cur_pos[i]
		card.rotation = _cur_rot[i]
		card.scale = Vector2.ONE * _cur_scale[i]


func _target_of(i: int) -> Dictionary:
	var pos := _base_pos[i]
	var rot := _base_rot[i]
	var scl := 1.0
	if _hovered >= 0:
		if i == _hovered:
			## 悬停牌：抬起、放大、回正（教程 card_ui.gd）
			rot = 0.0
			pos.y -= HOVER_LIFT
			scl = HOVER_SCALE
		else:
			## 其他牌往悬停牌两侧散开，弧高减半略下沉（教程 hand.gd）
			var dir := -1.0 if i < _hovered else 1.0
			pos.x += dir * SCATTER_OFFSET
			pos.y += _base_arc[i] * 0.5
	return {"pos": pos, "rot": rot, "scale": scl}


func _apply_target(i: int, snap: bool) -> void:
	var card := _cards[i]
	var target := _target_of(i)
	if snap:
		_cur_pos[i] = target["pos"]
		_cur_rot[i] = float(target["rot"])
		_cur_scale[i] = float(target["scale"])
	card.position = _cur_pos[i]
	card.rotation = _cur_rot[i]
	card.scale = Vector2.ONE * _cur_scale[i]


## 悬停判定不靠 mouse_entered（牌一抬起就会从鼠标下跑掉而闪烁）：
## 直接量鼠标是否落在牌面矩形内；当前悬停牌额外保留它的基准矩形，避免边缘抖动。
func _update_hover() -> void:
	var next := _hovered
	if _forced_hover >= 0:
		next = _forced_hover if _forced_hover < _cards.size() else -1
	else:
		var mouse := get_global_mouse_position()
		if _hovered >= 0 and _card_contains(_hovered, mouse, true):
			next = _hovered
		else:
			next = -1
			for i in range(_cards.size() - 1, -1, -1):
				if _card_contains(i, mouse, false):
					next = i
					break
	if next == _hovered:
		return
	if _hovered >= 0 and _hovered < _cards.size():
		_cards[_hovered].call("set_hovered", false)
		_cards[_hovered].z_index = 0
	_hovered = next
	if _hovered >= 0 and _hovered < _cards.size():
		_cards[_hovered].call("set_hovered", true)
		_cards[_hovered].z_index = 2


func _card_contains(index: int, mouse_global: Vector2, allow_base: bool) -> bool:
	var card := _cards[index]
	var local: Vector2 = card.get_global_transform().affine_inverse() * mouse_global
	var rect := Rect2((CELL_W - CodexFlashCard.CARD_W) * 0.5 - 4.0, -4.0,
			CodexFlashCard.CARD_W + 8.0, CodexFlashCard.CARD_H + 8.0)
	if rect.has_point(local):
		return true
	if allow_base:
		var hub_local: Vector2 = get_global_transform().affine_inverse() * mouse_global
		var base_local := Vector2(_base_pos[index].x + (CELL_W - CodexFlashCard.CARD_W) * 0.5,
				_base_pos[index].y)
		if Rect2(base_local - Vector2(4, 4),
				Vector2(CodexFlashCard.CARD_W + 8.0, CodexFlashCard.CARD_H + 8.0)).has_point(hub_local):
			return true
	return false


## 测试/截图用：强制悬停某张牌（-1 取消），走同一套目标位移动画。
func force_hover(index: int) -> void:
	_forced_hover = index
	if _layout_ready:
		_process(0.016)


## 三张牌（测试/截图用）。
func cards() -> Array:
	return _cards.duplicate()


func hovered_index() -> int:
	return _hovered
