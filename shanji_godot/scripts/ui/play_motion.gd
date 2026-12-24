extends Control
## 一次已确认的主动出牌。一张牌或合成出牌共用一条时间轴，绝不等待动画推进规则。
const MOVE := 0.30
const LINK := 0.25
const STAY := 1.0
const TOTAL := MOVE + STAY + MOVE

var table
var actor: String
var destination: String
var targets: Array[String] = []
var views: Array[CardView] = []
var origins: Array[Vector2] = []
var segments: Array[PackedVector2Array] = []
var progress := 0.0


func start(owner_table, play: Dictionary) -> void:
	table = owner_table
	actor = str(play["player_id"])
	destination = str(play["destination"])
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	name = "ActivePlay_" + str(play["seq"])
	for raw in play["targets"]:
		var pid := str(raw)
		if pid != actor and not targets.has(pid):
			targets.append(pid)
	for card in play["cards"]:
		var v := CardView.new()
		v.setup(card)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.set_process(false)
		add_child(v)
		views.append(v)
		var hand_view := table._hand_views.get(v.card_id()) as CardView
		if actor == table.player_id and is_instance_valid(hand_view):
			origins.append(table._fx_local(hand_view.visual_center()))
		else:
			origins.append(table._fx_dir._row_center(actor))
	_step(0.0)
	var timeline := create_tween()
	timeline.tween_method(_step, 0.0, TOTAL, TOTAL)
	timeline.tween_callback(_finish)


func _center(node: Control) -> Vector2:
	return table._fx_local(node.get_global_rect().get_center())


func _landing() -> Vector2:
	if destination == "discard":
		return _center(table._discard_pile)
	var pid := actor
	if destination == "judge" and not targets.is_empty():
		pid = targets[0]
	if destination != "judge" and pid == table.player_id:
		var bar := table._own_hero_box.get_node_or_null("EquipBar") as Control
		if bar != null and bar.is_visible_in_tree() and destination in EquipSlots.SLOT_KEYS:
			var slot := bar.get_node_or_null("Tip_" + destination) as Control
			if slot != null:
				return _center(slot)
	var strip := (table._seat_judge if destination == "judge" else table._seat_equip).get(pid) as MiniStrip
	if strip != null and is_instance_valid(strip):
		for i in strip._cards.size():
			var card: Dictionary = strip._cards[i]
			if int(card.get("card_id", -1)) == views[0].card_id() or (
					destination != "judge" and GameEngine.card_tag(card) == destination):
				return table._fx_local(strip.global_position + Vector2(
						i * (MiniStrip.TILE_W + MiniStrip.GAP) + MiniStrip.TILE_W / 2, MiniStrip.TILE_H / 2))
		if destination == "judge" and not table.engine._blocking_pending():
			return _center(table._discard_pile)
		return _center(strip)
	return table._fx_dir._row_center(pid)


func _step(seconds: float) -> void:
	progress = seconds
	var zone := _center(table._play_zone)
	var arrive := smoothstep(0.0, MOVE, seconds)
	var leave := smoothstep(MOVE + STAY, TOTAL, seconds)
	var dst := _landing() if leave > 0 else zone
	var fit := CardPile.FACE_SIZE / Vector2(CardView.W, CardView.H)
	for i in views.size():
		var v := views[i]
		var offset := Vector2((i - (views.size() - 1) * 0.5) * 12.0, 0)
		var pos := origins[i].lerp(zone + offset, arrive).lerp(dst, leave)
		v.position = pos - v.size / 2
		v.scale = Vector2.ONE.lerp(fit, arrive)
		if destination != "discard":
			v.scale = v.scale.lerp(Vector2(0.34, 0.34), leave)
	segments.clear()
	var elapsed := seconds - MOVE
	if elapsed >= 0 and elapsed < LINK * 2:
		# 先将线头推至目标，再让线尾同向追上。每条线同时开始和结束。
		var head := smoothstep(0.0, LINK, elapsed)
		var tail := smoothstep(LINK, LINK * 2, elapsed)
		for pid in targets:
			var end: Vector2 = table._fx_dir._row_center(pid)
			var delta := end - zone
			# 从牌边缘开始绘制，避免前半段被牌面盖住。
			var half := CardPile.FACE_SIZE / 2
			var ratio := maxf(absf(delta.x / half.x), absf(delta.y / half.y))
			if ratio <= 1.0:
				continue
			var from := zone + delta / ratio
			segments.append(PackedVector2Array([from.lerp(end, tail), from.lerp(end, head)]))
	queue_redraw()


func _draw() -> void:
	for segment in segments:
		draw_line(segment[0], segment[1], Color.WHITE, 2.5, true)


func _finish() -> void:
	var flying: Dictionary = table._fx_dir.in_flight
	for v in views:
		if flying.get(v.card_id()) == get_instance_id():
			flying.erase(v.card_id())
	var bar := table._own_hero_box.get_node_or_null("EquipBar") as Control
	if bar != null:
		bar.queue_redraw()
	for strips in [table._seat_equip, table._seat_judge]:
		for strip in strips.values():
			strip.queue_redraw()
	var state: Dictionary = table.engine.get_game_state(table.player_id)
	if not state.is_empty():
		table._update_top_bar(state)
	if destination == "discard":
		table._discard_pile.land()
		if table.online_mode:
			table._discard_pile.set_top(views.back().card)
	queue_free()
