extends Panel

var face := CardView.new()
var _queue: Array[Dictionary] = []
var _elapsed := 0.0


func _init() -> void:
	name = "JudgeZone"
	size = Vector2(94, 126)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := GameTheme.label("判定", GameTheme.FONT_SIZE_BODY, Color("#e3ded8a0"))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.hide()
	add_child(face)


# 八卦阵与刚烈即时结算，同一帧内的多次翻牌依次展示。
func enqueue(card: Dictionary) -> void:
	_queue.append(card)


func sync(engine: GameEngine, deck: CardPile, delta := 0.0) -> void:
	var card: Dictionary
	var elapsed: float
	if engine.is_judging():
		card = engine.pending_action.get("card", {})
		elapsed = engine.judge_elapsed
	elif not _queue.is_empty():
		_elapsed += delta
		if _elapsed >= GameEngine.JUDGE_TOTAL_SEC:
			_queue.pop_front()
			_elapsed = 0.0
		if not _queue.is_empty():
			card = _queue.front()
			elapsed = _elapsed
	if card.is_empty() or engine.phase != GameEngine.GamePhase.PLAYING:
		face.hide()
		return
	if face.card != card:
		face.setup(card)
		face.set_process(false)
	var t := smoothstep(0.0, GameEngine.JUDGE_MOVE_SEC, elapsed)
	var origin := deck.face_origin() + CardPile.FACE_SIZE / 2 - global_position
	face.position = origin.lerp(size / 2, t) - face.size / 2
	face.scale = CardPile.FACE_SIZE.lerp(size, t) / face.size
	face.show()
