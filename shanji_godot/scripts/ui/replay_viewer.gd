extends Control

## 单机对局回放查看器：把 ReplayStore 保存的快照按步回放。
## 只读展示，不跑规则引擎；支持 上一步/下一步/播放/倍速/键盘控制。

const STEP_INTERVAL := 0.7
const SPEEDS := [0.5, 1.0, 2.0]
const PHASE_ZH := {
	"START": "准备阶段", "JUDGE": "判定阶段", "PLAY": "出牌阶段",
	"DISCARD": "弃牌阶段", "END": "结束阶段",
}

var _replay: Dictionary = {}
var _states: Array = []
var _log: Array = []
var _step := 0
var _playing := false
var _speed_index := 1
var _accum := 0.0

var _step_label: Label
var _play_btn: Button
var _speed_btn: Button
var _phase_label: Label
var _action_label: Label
var _meta_label: Label
var _seats_box: VBoxContainer
var _hand_box: Control
var _hand_info: Label
var _log_view: RichTextLabel
var _hand_views: Array = []


## 打开回放：把查看器挂到 host（主菜单根控件）上，铺满全屏。
func setup(host: Control, replay: Dictionary) -> void:
	_replay = replay
	host.add_child(self)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 60
	var states_raw = _replay.get("states", [])
	_states = states_raw if states_raw is Array else []
	var raw_log = _replay.get("log", [])
	_log = []
	if raw_log is Array:
		for line in raw_log:
			_log.append(GameTheme.role_log(str(line)))
	_build_ui()
	if _states.is_empty():
		_phase_label.text = "这局回放没有可用画面"
		_set_step(0)
	else:
		_set_step(0)


func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.028, 0.045, 0.965)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for m in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(m, 22)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	# ---- 标题栏 ----
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	root.add_child(head)
	head.add_child(GameTheme.label("对局回放", 28, GameTheme.GOLD))
	_meta_label = GameTheme.label("", 13, GameTheme.TEXT_DIM)
	_meta_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_meta_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var close_btn := GameTheme.make_button("关闭", GameTheme.ACCENT2, 14, 18)
	close_btn.name = "ReplayClose"
	close_btn.pressed.connect(_close)
	head.add_child(close_btn)

	# ---- 主体三栏 ----
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	# 左：座位
	var left_panel := GameTheme.make_panel(Color("#0c1422dd"), 8)
	left_panel.custom_minimum_size = Vector2(286, 0)
	body.add_child(left_panel)
	var left_box := VBoxContainer.new()
	left_box.add_theme_constant_override("separation", 8)
	left_panel.add_child(left_box)
	left_box.add_child(GameTheme.label("座位", 16, GameTheme.GOLD))
	var seats_scroll := ScrollContainer.new()
	seats_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	seats_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_box.add_child(seats_scroll)
	_seats_box = VBoxContainer.new()
	_seats_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seats_box.add_theme_constant_override("separation", 6)
	seats_scroll.add_child(_seats_box)

	# 中：阶段 + 最近动作 + 手牌
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_theme_constant_override("separation", 10)
	body.add_child(center)

	var top_panel := GameTheme.make_panel(Color("#0c1422cc"), 8)
	top_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(top_panel)
	var top_box := VBoxContainer.new()
	top_box.add_theme_constant_override("separation", 10)
	top_panel.add_child(top_box)
	_phase_label = GameTheme.label("", 20, GameTheme.GOLD)
	_phase_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top_box.add_child(_phase_label)
	_action_label = GameTheme.label("", 14, GameTheme.TEXT)
	_action_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_action_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_box.add_child(_action_label)
	top_box.add_child(GameTheme.label("回放仅展示已保存的牌局画面，不会重新结算规则。", 11, GameTheme.TEXT_DIM))

	var hand_panel := GameTheme.make_panel(Color("#0c1422cc"), 8)
	center.add_child(hand_panel)
	var hand_v := VBoxContainer.new()
	hand_v.add_theme_constant_override("separation", 4)
	hand_panel.add_child(hand_v)
	_hand_info = GameTheme.label("我的手牌", 13, GameTheme.TEXT_DIM)
	hand_v.add_child(_hand_info)
	_hand_box = Control.new()
	_hand_box.name = "ReplayHand"
	_hand_box.custom_minimum_size = Vector2(0, 164)
	_hand_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand_box.clip_contents = true
	hand_v.add_child(_hand_box)
	_hand_box.resized.connect(_layout_preview_cards)

	# 右：日志
	var right_panel := GameTheme.make_panel(Color("#0c1422dd"), 8)
	right_panel.custom_minimum_size = Vector2(300, 0)
	body.add_child(right_panel)
	var right_box := VBoxContainer.new()
	right_box.add_theme_constant_override("separation", 8)
	right_panel.add_child(right_box)
	right_box.add_child(GameTheme.label("游戏日志", 16, GameTheme.GOLD))
	_log_view = RichTextLabel.new()
	_log_view.bbcode_enabled = false
	_log_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_view.scroll_following = true
	_log_view.add_theme_font_override("normal_font", GameTheme.ui_font())
	_log_view.add_theme_font_size_override("normal_font_size", GameTheme.FONT_SIZE_SMALL)
	right_box.add_child(_log_view)

	# ---- 底部控制条 ----
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	root.add_child(foot)
	var first_btn := GameTheme.make_button("⏮", GameTheme.ACCENT2, 14, 12)
	first_btn.name = "ReplayFirst"
	first_btn.pressed.connect(func(): _set_step(0))
	foot.add_child(first_btn)
	var prev_btn := GameTheme.make_button("◀ 上一步", GameTheme.ACCENT2, 14, 12)
	prev_btn.name = "ReplayPrev"
	prev_btn.pressed.connect(func(): _set_step(_step - 1))
	foot.add_child(prev_btn)
	_play_btn = GameTheme.make_button("▶ 播放", GameTheme.ACCENT, 14, 16)
	_play_btn.name = "ReplayPlay"
	_play_btn.pressed.connect(_toggle_play)
	foot.add_child(_play_btn)
	var next_btn := GameTheme.make_button("下一步 ▶", GameTheme.ACCENT2, 14, 12)
	next_btn.name = "ReplayNext"
	next_btn.pressed.connect(func(): _set_step(_step + 1))
	foot.add_child(next_btn)
	var last_btn := GameTheme.make_button("⏭", GameTheme.ACCENT2, 14, 12)
	last_btn.name = "ReplayLast"
	last_btn.pressed.connect(func(): _set_step(_states.size() - 1))
	foot.add_child(last_btn)
	_speed_btn = GameTheme.make_button("速度 1x", GameTheme.ACCENT2, 14, 12)
	_speed_btn.name = "ReplaySpeed"
	_speed_btn.pressed.connect(_cycle_speed)
	foot.add_child(_speed_btn)
	var fspacer := Control.new()
	fspacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fspacer)
	_step_label = GameTheme.label("", 13, GameTheme.TEXT_DIM)
	_step_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(_step_label)


# ---------------------------------------------------------------------------
# 回放推进
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _playing or _states.is_empty():
		return
	_accum += delta * float(SPEEDS[_speed_index])
	if _accum < STEP_INTERVAL:
		return
	_accum = 0.0
	if _step >= _states.size() - 1:
		_playing = false
		_sync_buttons()
		return
	_step += 1
	_render()


func _toggle_play() -> void:
	if _states.is_empty():
		return
	if _playing:
		_playing = false
	elif _step >= _states.size() - 1:
		_step = 0
		_playing = true
		_render()
	else:
		_playing = true
	_accum = 0.0
	_sync_buttons()


func _cycle_speed() -> void:
	_speed_index = (_speed_index + 1) % SPEEDS.size()
	_speed_btn.text = "速度 %.1fx" % float(SPEEDS[_speed_index])
	_accum = 0.0


func _set_step(i: int) -> void:
	_playing = false
	_step = clampi(i, 0, maxi(0, _states.size() - 1))
	_render()


func _sync_buttons() -> void:
	_play_btn.text = "⏸ 暂停" if _playing else "▶ 播放"
	_speed_btn.text = "速度 %.1fx" % float(SPEEDS[_speed_index])
	var n := _states.size()
	_step_label.text = "第 %d / %d 步" % [(_step + 1) if n > 0 else 0, n]


func _close() -> void:
	queue_free()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).keycode
		var handled := true
		match key:
			KEY_LEFT:
				_set_step(_step - 1)
			KEY_RIGHT:
				_set_step(_step + 1)
			KEY_SPACE:
				_toggle_play()
			KEY_ESCAPE:
				_close()
			_:
				handled = false
		if handled:
			get_viewport().set_input_as_handled()


func _render() -> void:
	_sync_buttons()
	if _states.is_empty() or _step < 0 or _step >= _states.size():
		return
	var state: Dictionary = _states[_step]
	_render_meta()
	_render_seats(state)
	_render_center(state)
	_render_log(state)
	_render_hand(state)


func _render_meta() -> void:
	var mode_label := String(_replay.get("mode_label", ""))
	var won := bool(_replay.get("won", false))
	var role_txt := GameTheme.role_label(String(_replay.get("role", "")))
	if role_txt == "":
		role_txt = "无身份" if String(_replay.get("mode", "")) == "brawl" else "身份未知"
	_meta_label.text = "%s · %s · %s · 身份 %s · %s · %s" % [
		mode_label,
		String(_replay.get("hero", "")),
		String(_replay.get("player_name", "")),
		role_txt,
		"胜利" if won else "失利",
		String(_replay.get("time", "")),
	]


func _players_by_id(state: Dictionary) -> Dictionary:
	var out := {}
	for p in (state.get("players", []) as Array):
		if p is Dictionary:
			out[String((p as Dictionary).get("player_id", ""))] = p
	return out


func _name_of(players: Dictionary, pid: String) -> String:
	var info = players.get(pid, {})
	if info is Dictionary:
		return String((info as Dictionary).get("name", pid))
	return pid


func _render_seats(state: Dictionary) -> void:
	for c in _seats_box.get_children():
		c.queue_free()
	var players := _players_by_id(state)
	var cur := String(state.get("current_player_id", ""))
	var viewer := String(_replay.get("viewer", ""))
	var order_raw = state.get("seat_order", [])
	var order: Array = order_raw if order_raw is Array else []
	for raw_pid in order:
		var pid := String(raw_pid)
		var info = players.get(pid, {})
		if not (info is Dictionary):
			continue
		var d: Dictionary = info
		var is_cur := pid == cur
		var is_me := pid == viewer
		var color := "#162a45" if is_cur else "#101a2e"
		var panel := GameTheme.make_panel(Color(color), 6)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		panel.add_child(row)
		var hero_name := String(d.get("hero_name", ""))
		var portrait := HeroPortrait.try_make(hero_name, 42, 56, 0.26)
		if portrait != null:
			row.add_child(portrait)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 1)
		row.add_child(col)
		var name_txt := String(d.get("name", pid))
		if is_me:
			name_txt += "（你）"
		col.add_child(GameTheme.label(name_txt, 14, GameTheme.GOLD if is_cur else GameTheme.TEXT))
		var sub := hero_name
		var role := String(d.get("role", ""))
		if role != "" and role != "-":
			sub += " · " + GameTheme.role_label(role, true)
		col.add_child(GameTheme.label(sub, 11, GameTheme.TEXT_DIM))
		var hp := int(d.get("hp", 0))
		var max_hp := int(d.get("max_hp", 0))
		var hp_row := HBoxContainer.new()
		col.add_child(hp_row)
		var orbs := HpOrbs.new()
		orbs.name = "HpOrbs"
		orbs.setup(hp, max_hp, not bool(d.get("is_alive", true)), role == "主公")
		orbs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hp_row.add_child(orbs)
		var hp_txt := "%d/%d · 手牌 %d" % [hp, max_hp, int(d.get("hand_count", 0))]
		hp_row.add_child(GameTheme.label(hp_txt, 11, GameTheme.TEXT))
		var flags: Array[String] = []
		if not bool(d.get("is_alive", true)):
			flags.append("阵亡")
		if bool(d.get("is_dying", false)):
			flags.append("濒死")
		if bool(d.get("no_draw", false)):
			flags.append("不能摸牌")
		if bool(d.get("no_skills", false)):
			flags.append("不能使用技能")
		var judge_area = d.get("judge_area", [])
		if judge_area is Array and not (judge_area as Array).is_empty():
			flags.append("判定区 %d" % (judge_area as Array).size())
		if is_cur:
			flags.append("当前行动")
		if not flags.is_empty():
			col.add_child(GameTheme.label(" / ".join(flags), 11, GameTheme.GOLD.lightened(0.1)))
		_seats_box.add_child(panel)


func _render_center(state: Dictionary) -> void:
	var players := _players_by_id(state)
	var phase_name := String(state.get("turn_phase_name", ""))
	var cur := String(state.get("current_player_id", ""))
	var finished := int(state.get("phase", 0)) == GameEngine.GamePhase.FINISHED
	if finished:
		var winner_team := String(state.get("winner_team", ""))
		var winner_id := String(state.get("winner_id", ""))
		var winner := GameTheme.role_label(winner_team)
		if winner == "" and winner_id != "":
			winner = _name_of(players, winner_id)
		if winner == "":
			winner = "未知"
		_phase_label.text = "对局结束 · 胜者：%s" % winner
	else:
		_phase_label.text = "第 %d 回合 · %s · 当前：%s" % [
			int(state.get("turn_number", 0)),
			String(PHASE_ZH.get(phase_name, phase_name)),
			_name_of(players, cur),
		]
	var logs := _visible_log(state)
	var tail: Array = []
	if logs.size() > 3:
		tail = logs.slice(logs.size() - 3)
	else:
		tail = logs
	var lines: Array[String] = []
	for line in tail:
		lines.append(String(line))
	_action_label.text = "\n".join(lines) if not lines.is_empty() else "（这一步没有新的日志）"


func _visible_log(state: Dictionary) -> Array:
	var idx := int(state.get("log_index", _log.size()))
	idx = clampi(idx, 0, _log.size())
	return _log.slice(0, idx)


func _render_log(state: Dictionary) -> void:
	var lines := _visible_log(state)
	var out: Array[String] = []
	for line in lines:
		out.append(String(line))
	_log_view.text = "\n".join(out)
	_log_view.call_deferred("scroll_to_line", maxi(0, _log_view.get_line_count() - 1))


func _render_hand(state: Dictionary) -> void:
	var viewer := String(_replay.get("viewer", ""))
	var players := _players_by_id(state)
	var me = players.get(viewer, {})
	var cards: Array = []
	if me is Dictionary and (me as Dictionary).get("hand_cards", []) is Array:
		cards = (me as Dictionary).get("hand_cards", [])
	_hand_info.text = "我的手牌（%d 张 · 回放可见全部手牌）" % cards.size()
	for c in _hand_box.get_children():
		c.queue_free()
	_hand_views.clear()
	for card in cards:
		if not (card is Dictionary):
			continue
		var view := CardView.new()
		view.setup(card as Dictionary, false, false)
		view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		view.size = Vector2(CardView.W, CardView.H)
		_hand_box.add_child(view)
		_hand_views.append(view)
	_layout_preview_cards.call_deferred()


func _layout_preview_cards() -> void:
	var n := _hand_views.size()
	if n == 0:
		return
	var box_w := maxf(_hand_box.size.x, 240.0)
	var card_w := float(CardView.W)
	var step := 94.0
	if n > 1:
		step = minf(94.0, (box_w - card_w - 24.0) / float(n - 1))
	step = maxf(step, 26.0)
	var total := card_w + step * float(n - 1)
	var x0 := (box_w - total) * 0.5
	for i in n:
		var t := 0.0 if n <= 1 else lerpf(-1.0, 1.0, float(i) / float(n - 1))
		var v := _hand_views[i] as CardView
		if v == null:
			continue
		v.position = Vector2(x0 + step * float(i), 12.0 + absf(t) * 10.0)
		v.z_index = i
		v.set_fan_pose(t * 0.16, absf(t) * 8.0, 0.0)
