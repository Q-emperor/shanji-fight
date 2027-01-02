extends Control
## 主动牌和响应牌共用同一时间轴，新加入的牌自然叠在前一张上面。
const COLUMNS := 5
const PAGE_SIZE := COLUMNS * 2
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
		v.discarded = destination == "discarded"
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
	set_process(destination == "discarded")
	if destination == "discarded":
		z_index = 1
		hide()
		return
	_step(0.0)
	var timeline := create_tween()
	timeline.tween_method(_step, 0.0, TOTAL, TOTAL)
	timeline.tween_callback(_finish)


func _process(delta: float) -> void:
	if not table._fx_dir.discard_ready(self):
		hide()
		return
	if table._is_paused() or table._net_down:
		return
	if progress == 0.0:
		Sfx.play("card")
	show()
	_step(minf(progress + delta, TOTAL))
	if progress >= TOTAL:
		set_process(false)
		table._fx_dir.discard_finished()
		_finish()


func _center(node: Control) -> Vector2:
	return table._fx_local(node.get_global_rect().get_center())


func _discard_rect() -> Rect2:
	var pile: CardPile = table._discard_pile
	return Rect2(table._fx_local(pile.face_origin()), pile.size)


func _landing_rect() -> Rect2:
	if destination in ["discard", "discarded"]:
		return _discard_rect()
	var pid := actor
	if destination == "judge" and not targets.is_empty():
		pid = targets[0]
	if destination != "judge" and pid == table.player_id:
		var bar := table._own_hero_box.get_node_or_null("EquipBar") as Control
		if bar != null and bar.is_visible_in_tree() and destination in EquipSlots.SLOT_KEYS:
			var slot := bar.get_node_or_null("Tip_" + destination) as Control
			if slot != null:
				return Rect2(table._fx_local(slot.global_position), slot.size)
	var strip := (table._seat_judge if destination == "judge" else table._seat_equip).get(pid) as MiniStrip
	if strip != null and is_instance_valid(strip):
		for i in strip._cards.size():
			var card: Dictionary = strip._cards[i]
			if int(card.get("card_id", -1)) == views[0].card_id() or (
					destination != "judge" and GameEngine.card_tag(card) == destination):
				var tile := strip.global_position + Vector2(i * (MiniStrip.TILE_W + MiniStrip.GAP), 0)
				return Rect2(table._fx_local(tile), Vector2(MiniStrip.TILE_W, MiniStrip.TILE_H))
		if destination == "judge" and not table.engine._blocking_pending():
			return _discard_rect()
		return Rect2(table._fx_local(strip.global_position), strip.size)
	var tile_size := Vector2(MiniStrip.TILE_W, MiniStrip.TILE_H)
	return Rect2(table._fx_dir._row_center(pid) - tile_size / 2, tile_size)


func _step(seconds: float) -> void:
	progress = seconds
	var zone := _center(table._play_zone)
	var arrive := smoothstep(0.0, MOVE, seconds)
	var leave := smoothstep(MOVE + STAY, TOTAL, seconds)
	var zone_size: Vector2 = table._play_zone.size
	var discarded := destination == "discarded"
	var rows := ceili(float(views.size()) / COLUMNS)
	if discarded:
		var bounds: Vector2 = table._fx.size
		var columns := mini(COLUMNS, views.size())
		var width := (bounds.x - 32.0 - (columns - 1) * 10) / columns
		var height := (bounds.y - 32.0 - (rows - 1) * 10) / rows
		zone_size *= clampf(minf(width / zone_size.x, height / zone_size.y), 0.1, 1.0)
		var half := (zone_size * Vector2(columns, rows) + Vector2(columns - 1, rows - 1) * 10) / 2
		zone = zone.clamp(half, bounds - half)
	var landing := _landing_rect() if leave > 0 else Rect2(zone - zone_size / 2, zone_size)
	var display_size := Vector2(CardView.W, CardView.H).lerp(zone_size, arrive).lerp(landing.size, leave)
	for i in views.size():
		var v := views[i]
		var offset := Vector2((i - (views.size() - 1) * 0.5) * 12.0, 0)
		if discarded:
			var row := floori(float(i) / COLUMNS)
			var count := mini(COLUMNS, views.size() - row * COLUMNS)
			offset.x = (i % COLUMNS - (count - 1) * 0.5) * (zone_size.x + 10)
			offset.y = (row - (rows - 1) * 0.5) * (zone_size.y + 10)
		var pos := origins[i].lerp(zone + offset, arrive).lerp(landing.get_center(), leave)
		v.position = pos - v.size / 2
		v.scale = display_size / v.size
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
			var half := zone_size / 2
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
	if destination in ["discard", "discarded"]:
		table._discard_pile.land()
		if table.online_mode:
			table._discard_pile.set_top(views.back().card)
	queue_free()
