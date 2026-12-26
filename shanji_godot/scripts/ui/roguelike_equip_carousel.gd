extends Control
class_name RogueEquipCarousel

## 装备牌轮播：中央牌最大，左右牌缩小、旋转并逐层后退；点击两侧旋转切换，点击中央进入强化详情。

signal selection_changed(index: int)
signal item_activated(index: int)

const CARD_SIZE := Vector2(240, 340)
const EQUIP_CARD := preload("res://scripts/ui/roguelike_equip_card.gd")
const EQUIP_RING := preload("res://scripts/ui/roguelike_equip_ring.gd")

var items: Array = []
var compact_cards := true
var selected_index := 0
var cards: Array = []
var _tween: Tween
var _idle_tween: Tween
var _ring: Control


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = false
	_ring = EQUIP_RING.new()
	_ring.name = "RlUpgradeCarouselRing"
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.z_index = 0
	add_child(_ring)
	move_child(_ring, 0)
	resized.connect(_relayout_instant)


func set_items(list: Array, selected_uid: String = "") -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	items = list.duplicate(true)
	for c in cards:
		if is_instance_valid(c):
			c.queue_free()
	cards.clear()
	selected_index = 0
	for i in items.size():
		var uid := String((items[i] as Dictionary).get("uid", ""))
		if selected_uid != "" and uid == selected_uid:
			selected_index = i
			break
	for i in items.size():
		var card: Control = EQUIP_CARD.new()
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.custom_minimum_size = CARD_SIZE
		card.size = CARD_SIZE
		card.pivot_offset = CARD_SIZE * 0.5
		card.setup(items[i], false, compact_cards)
		card.pressed.connect(_on_card_pressed.bind(i))
		add_child(card)
		cards.append(card)
	if _ring != null and is_instance_valid(_ring):
		_ring.call("play_intro")
	call_deferred("_relayout_instant")


func _relayout_instant() -> void:
	if not is_inside_tree():
		return
	_apply_layout(false)


func _on_card_pressed(index: int) -> void:
	if index < 0 or index >= items.size():
		return
	if index == selected_index:
		item_activated.emit(index)
		return
	selected_index = index
	_apply_layout(true)
	if _ring != null and is_instance_valid(_ring):
		_ring.call("play_pulse")
	selection_changed.emit(selected_index)


func select_index(index: int, animate: bool = true) -> void:
	if items.is_empty():
		return
	index = clampi(index, 0, items.size() - 1)
	if index == selected_index:
		return
	selected_index = index
	_apply_layout(animate)
	if _ring != null and is_instance_valid(_ring):
		_ring.call("play_pulse")
	selection_changed.emit(selected_index)


func move_selection(step: int) -> void:
	if items.is_empty():
		return
	var next_index := clampi(selected_index + step, 0, items.size() - 1)
	if next_index != selected_index:
		select_index(next_index, true)


func get_selected_item() -> Dictionary:
	if items.is_empty() or selected_index < 0 or selected_index >= items.size():
		return {}
	return items[selected_index]


func _fallback_size() -> Vector2:
	var w := size.x if size.x > 100.0 else 860.0
	var h := size.y if size.y > 100.0 else 430.0
	return Vector2(w, h)


func _apply_layout(animate: bool) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if _idle_tween != null and _idle_tween.is_valid():
		_idle_tween.kill()
	var area := _fallback_size()
	if _ring != null and is_instance_valid(_ring):
		_ring.position = Vector2.ZERO
		_ring.size = area
		_ring.call("setup", get_selected_item())
	var center := Vector2(area.x * 0.5, area.y * 0.5 - 4.0)
	var spacing := minf(205.0, area.x * 0.23)
	if animate:
		_tween = create_tween()
		_tween.set_parallel(true)
		_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for i in cards.size():
		var card: Control = cards[i]
		if not is_instance_valid(card):
			continue
		if not (card.get("item") is Dictionary) or (card.item as Dictionary).is_empty():
			card.setup(items[i], false, compact_cards)
		var d := i - selected_index
		var ad := absi(d)
		card.visible = ad <= 2
		if not card.visible:
			continue
		var scale_value := 1.0 if ad == 0 else (0.74 if ad == 1 else 0.55)
		var alpha := 1.0 if ad == 0 else (0.84 if ad == 1 else 0.46)
		var target_pos := center - CARD_SIZE * 0.5 + Vector2(float(d) * spacing, float(ad) * 22.0)
		var target_scale := Vector2.ONE * scale_value
		var target_rot := float(d) * 0.11
		card.z_index = 10 - ad * 2
		card.highlighted = d == 0
		card.queue_redraw()
		if animate and is_inside_tree():
			_tween.tween_property(card, "position", target_pos, 0.22)
			_tween.tween_property(card, "scale", target_scale, 0.22)
			_tween.tween_property(card, "rotation", target_rot, 0.22)
			_tween.tween_property(card, "modulate:a", alpha, 0.22)
		else:
			card.position = target_pos
			card.scale = target_scale
			card.rotation = target_rot
			card.modulate.a = alpha
	if animate and _tween != null and _tween.is_valid() and is_inside_tree():
		_tween.finished.connect(_start_idle_bob)
	else:
		call_deferred("_start_idle_bob")


func _start_idle_bob() -> void:
	if not is_inside_tree() or cards.is_empty():
		return
	if _idle_tween != null and _idle_tween.is_valid():
		_idle_tween.kill()
	if selected_index < 0 or selected_index >= cards.size():
		return
	var card: Control = cards[selected_index]
	if card == null or not is_instance_valid(card):
		return
	var base_y := card.position.y
	_idle_tween = create_tween()
	_idle_tween.set_loops()
	_idle_tween.tween_property(card, "position:y", base_y - 5.0, 1.7) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_idle_tween.tween_property(card, "position:y", base_y, 1.7) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
