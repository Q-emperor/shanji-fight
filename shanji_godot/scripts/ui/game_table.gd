extends Control

## 游戏主桌面：玩家栏 + 手牌 + 日志 + 回合横幅 + 响应面板。

const HUMAN_ID := "local_player"
const DevTools := preload("res://scripts/ui/table_dev_tools.gd")
const FxDir := preload("res://scripts/ui/table_fx.gd")

## 日志 -> 特效的导演（table_fx.gd）。这里只留转发壳，外部调用点不用改。
var _fx_dir
## 开发自检工具的实例：RefCounted，必须由本节点持有，否则截图等 await 协程会被提前回收。
var _dev_runner: RefCounted = null

var engine: GameEngine
var bots: RefCounted          # BotAI，机器人座位的响应与推进都由它代打
## 单机人机难度（easy/normal/hard），开局时从菜单传进来，只影响机器人怎么打。
var _bot_difficulty := "normal"
## 单机开局参数（昵称/武将/机器人数/模式/难度），供结算页「再来一局」复用。
var _setup: Dictionary = {}
var player_id: String = HUMAN_ID
var online_mode := false
## 观战：牌局中途进来的人，看全桌但不落座位、不出牌；界面切成只读，
## 并在每个正由 AI 代打的位子上挂一个「接管」入口。
var spectating := false

# 交互状态
var selected_card_id := -1
var pending_target_card_ids: Array[int] = []
var targeting_mode := false
var _borrow_holder := ""      # 借刀杀人第一步选出的武器持有者
var _skill_aim := ""          # 正在等待点击目标的主动技（仁德）
## 【方天画戟】那一张肘可以一次点三个人：攒着名单，点自己才发出去。
var _halberd_targets: Array[String] = []
## 从自己手里挑牌的排队状态：【贯石斧】弃两张、弃牌阶段弃若干张都走这一套。
## need = 引擎要的最多张数（0 = 现在没在挑），kind 认是哪一个问句在用。
var _hand_pick_need := 0
var _hand_pick_kind := ""
var _hand_pick_ids: Array[int] = []

# 节点引用
var _turn_label: Label
var _deck_label: Label
var _hand_box: Control
## 手牌 CardView 复用表：card_id -> CardView。只增删变化的牌，
## 已有的牌原地刷新状态，悬停与动画不会每次行动都被重置。
var _hand_views: Dictionary = {}
var _log_view: RichTextLabel
var _chat_box: VBoxContainer
var _chat_view: RichTextLabel
var _chat_edit: LineEdit
var _player_rows := {}
## 桌面那一圈座位牌：pid → SeatBadge，位置和名册行共用一套特效锚点。
var _seat_badges := {}
## 每个座位外侧的装备条、内侧的判定条：座位牌只写名字和体力，
## 装了什么叫牌面，判定区压着谁的延时锦囊，抬头看桌子就知道。
var _seat_equip := {}
var _seat_judge := {}
## 正在动手的那一家：座位圈的高光只跟着他，轮到自己时桌布再一起泛暖。
var _focus_pid := ""
var _own_hero_box: VBoxContainer
var _own_hero_key := "?"
var _response_box: VBoxContainer
var _hand_info_label: Label
var _card_info_label: Label
var _skill_info_label: Label
## 手牌区本体 + 牌义浮层：浮层靠手牌区上沿定位，自己不在任何容器里。
var _hand_panel: Control
var _info_float: PanelContainer
## 浮层固定宽度：比最长的牌义窄一点，让它折成两三行而不是横穿整块桌面。
const INFO_FLOAT_W := 392.0
## 浮层内容与边框的留白：定位时要按同一个数算高度，所以钉成常量。
const INFO_PAD := Vector2(12, 7)
var _skill_line_key := ""
## 正铺着牌义的那张手牌：牌被打出去后要收掉这一行，不然说明会赖在桌上。
var _card_info_id := -1
## 「怎么打这张牌」这类操作提示：键是牌的类别，一局之内只发一次。
var _cast_hint_shown := {}
var _banner: Label
var _status_label: Label
var _novice_hint: Label
var _skill_buttons := {}
## 【丈八蛇矛】的入口：只在装了这把武器、又还出得动肘时才露出来，
## 按钮名压成两个字跟技能按钮一样宽，全名写在浮层和状态行里。
var _zhangba_btn: Button
var _end_turn_btn: Button
var _hint_btn: Button
## 神·薛祺畅的「神模式」：开着一律按花色自动转换，不用每张牌再问一句。
var _shen_btn: Button
## 神·林慕远【古一中…】的一键开关：开着的回合里，原有手牌点出去按【底盘】结算。
var _lin_btn: Button
var _lin_mode := false
var _qin_chip: Label
var _shen_mode := false
var _shen_as := ""
## 观战条：只在观战时出现，含「观战中」说明 + 每个托管位子的接管按钮。
var _spectate_bar: HBoxContainer
var _spectate_label: Label
var _takeover_box: HBoxContainer
var _takeover_sig := ""
## 「返回主菜单」那颗按钮：观战时要改名成「退出观战」，走的是断开连接那条路。
var _back_btn: Button
var _log_panel: Control
var _log_handle: Button
var _menu_btn: Button
var _menu_overlay: Control
var _menu_hint: Label
var _menu_continue_btn: Button
var _menu_auto_paused := false
var _log_open := true
var _log_dragging := false
var _log_drag_grab := Vector2.ZERO
var _log_drag_moved := false
var _spectate_hint: Label
var _roster_btn: Button
var _roster_scroll: ScrollContainer
var _victory_panel: PanelContainer
## 本局战绩是否已写入个人档案（防止重复记）。
var _stats_recorded := false
## 单机回放：每次局面变化存一份快照，终局写进 ReplayStore。
var _replay_states: Array = []
var _replay_last_fp := ""
var _replay_saved := false
## 结算框底下那层整窗遮罩：居中靠它，淡入也归它。
var _victory_veil: Control
var _fx: FxLayer
var _surface: TableSurface
var _table_area: Control
var _deck_pile: CardPile
var _discard_pile: CardPile
const TABLE_MARGIN := 4
const PILE_EDGE := 20.0
const PILE_GAP := 16.0
const JUDGE_GAP := 16.0
const PLAY_ZONE_SIZE := Vector2(109, 146)
var _play_zone: Panel
const JudgeZone := preload("res://scripts/ui/judge_zone.gd")
var _judge_zone: JudgeZone
var _zone_idle := StyleBoxFlat.new()
var _zone_active := StyleBoxFlat.new()
var _settings_hub: SettingsHub
var _codex_panel: CardCodex
## 暂停：联机读服务器的 pause_state，单机用 _local_paused 顶住机器人节拍。
var _pause_btn: Button
var _pause_state := {}
var _local_paused := false
var _pause_overlay: Control
var _pause_title: Label
var _pause_detail: Label
var _pause_main_btn: Button
var _pause_yes_btn: Button
var _pause_no_btn: Button
## 当前该被金框圈住的座位，只在 _refresh() 里重算。
var _mark_pids: Array[String] = []


var _prev_log_lines: Array = []
var _banner_tween: Tween

# 联机接线
var _net_bound := false
var _net_down := false
var _net_note := ""
var _online_name := ""


func _ready() -> void:
	_fx_dir = FxDir.new(self)
	theme = GameTheme.tooltip_theme()
	_build_layout()
	_build_bot_timer()
	get_window().title = GameTheme.WINDOW_TITLE
	if online_mode and _online_name != "":
		get_window().title = "%s · %s" % [GameTheme.WINDOW_TITLE, _online_name]
	if spectating:
		get_window().title = "%s · 观战" % GameTheme.WINDOW_TITLE
	## 先按身份收好界面，再补第一屏：_bind_net 会重放缓存的状态包并画出一整列
	## 座位行，那时 _apply_mode_ui 再清一次行就等于把自己刚画完的东西扔掉重画。
	_apply_mode_ui()
	if online_mode:
		_bind_net()
	if engine != null:
		_refresh()
		## 开局有可能直接轮到机器人（座位不保证真人在前），那时没有任何真人操作
		## 会踩到 _after_action，得在这里先推一把节拍器。
		_kick_bots()
	## 皮肤改的是静态登记表，重画由 TableSurface/牌堆自己响应，这里只需重建手牌行。
	var cfg := get_node_or_null("/root/Settings")
	if cfg != null:
		cfg.connect("settings_changed", _on_settings_changed)
	Music.play_track("battle")
	## 开发自检工具拆在 table_dev_tools.gd，正式对局不实例化。
	var dev = DevTools.new(self)
	_dev_runner = dev
	if OS.get_cmdline_user_args().has("--fxtest"):
		dev.fx_check()
	if OS.get_cmdline_user_args().has("--banner"):
		dev.banner()
	if OS.get_cmdline_user_args().has("--codex"):
		_on_open_codex()
	if OS.get_cmdline_user_args().has("--shot"):
		dev.screenshot()
	if OS.get_cmdline_user_args().has("--skin"):
		dev.skin()


func _on_settings_changed(key: String) -> void:
	if key == "hide_log":
		_apply_log_visibility()
		return
	if key != "table_skin" and key != "card_skin" and key != "novice_mode":
		return
	## 桌布和牌堆自己会重画，手牌/牌位是控件树，重建一次才换纸。
	_refresh()


## 单人模式开局。mode 取 main_menu.MODES 的 key：
## identity / team_open / team_hidden / brawl。
## 人数与模式的兼容交给引擎（不足 3 人自动转大乱斗，2V2 只认 4 人局）。
func setup_single_player(p_name: String, hero_name: String, bot_count: int,
		mode := "identity", difficulty := "normal", bot_heroes: Array = []) -> void:
	online_mode = false
	_bot_difficulty = difficulty if difficulty in ["easy", "normal", "hard"] else "normal"
	## 记住本局参数：结算页「再来一局」原样复刻，不用再走选将。
	_setup = {"name": p_name, "hero": hero_name, "bots": bot_count,
			"mode": mode, "difficulty": _bot_difficulty}
	_local_paused = false
	_pause_state = {}
	_cast_hint_shown = {}
	_stats_recorded = false
	_replay_states.clear()
	_replay_last_fp = ""
	_replay_saved = false
	engine = GameEngine.new()
	engine.animate_judges = true
	engine.add_player(HUMAN_ID, p_name)
	var choices := {HUMAN_ID: hero_name}
	for i in bot_count:
		var pid := "bot_%d" % i
		engine.add_player(pid, "机器人%d" % (i + 1))
		## 自检可以点名机器人拿什么将（不点就照旧随机）。
		if i < bot_heroes.size():
			choices[pid] = String(bot_heroes[i])
	## 老写法 "team" 还没分明牌/谜底，一律按明牌接：主公 +1 这条老规矩才保得住。
	var m := "team_open" if mode == "team" else mode
	engine.start_game(choices, m == "brawl", {},
			m == "team_open" or m == "team_hidden", m == "team_open")
	bots = _make_bots()


func _make_bots() -> RefCounted:
	var bot_script := load("res://scripts/core/bot_ai.gd") as GDScript
	if bot_script == null:
		return null
	var bot: RefCounted = bot_script.new(engine, HUMAN_ID)
	bot.set("difficulty", _bot_difficulty)
	return bot


## 联机模式：外部注入已同步的引擎。桌面自己订阅服务器消息。
## p_spectating=true 时这张桌面是观战席：只读渲染，等谁退位就能接管。
func setup_online(p_engine: GameEngine, p_player_id: String, p_name := "",
		p_spectating := false) -> void:
	online_mode = true
	spectating = p_spectating
	_local_paused = false
	_pause_state = {}
	engine = p_engine
	player_id = p_player_id
	_online_name = p_name
	if p_engine is NetEngine:
		_merge_pause_state((p_engine as NetEngine).raw_state)


# ---------------------------------------------------------------------------
# 联机消息：服务器是唯一权威，桌面只负责把 your_state 画出来
# ---------------------------------------------------------------------------

func _bind_net() -> void:
	if _net_bound or Net == null:
		return
	Net.message_received.connect(_on_net_message)
	Net.connection_changed.connect(_on_net_connection)
	_net_bound = true
	## 桌面是延迟挂到树上的，开局那批状态可能整包都赶在订阅之前发完了。
	## 补一次 Net 缓存的本人状态，手牌才不会一直空着。
	if spectating:
		## 观战席没有逐人包，第一屏全靠这份共享状态。
		if not Net.last_game_state.is_empty():
			_on_net_message({"type": "game_state", "data": Net.last_game_state})
	elif not Net.last_your_state.is_empty():
		_on_net_message({"type": "your_state", "data": Net.last_your_state})
	## 大厅里聊过的话同样赶在订阅之前，桌面一进来不该是块空白公屏。
	_fill_chat(Net.last_chat_log)


func _unbind_net() -> void:
	if not _net_bound or Net == null:
		return
	if Net.message_received.is_connected(_on_net_message):
		Net.message_received.disconnect(_on_net_message)
	if Net.connection_changed.is_connected(_on_net_connection):
		Net.connection_changed.disconnect(_on_net_connection)
	_net_bound = false


func _on_net_message(msg: Dictionary) -> void:
	match String(msg.get("type", "")):
		"game_state":
			## 观战席看的就是这份全桌共享状态；坐着的人一律以逐人包 your_state 为准，
			## 这里不收，否则会把本人那行真手牌覆盖成一屏暗牌。
			if spectating:
				var net0 := engine as NetEngine
				var shared: Variant = msg.get("data")
				if net0 != null and typeof(shared) == TYPE_DICTIONARY:
					_merge_pause_state(shared)
					net0.apply_state(shared)
					_refresh()
		"took_over":
			## 接管成功：观战席换成手里这把椅子，从下一帧的 your_state 起就是真人操作。
			spectating = false
			var seat := String(msg.get("player_id", player_id))
			if seat != "":
				player_id = seat
			var net1 := engine as NetEngine
			if net1 != null:
				net1.my_id = player_id
			_apply_mode_ui()
			## 立刻按新身份重画一遍：等下一份 your_state 才有牌面上的一秒钟空档，
			## 头顶牌位会先立在那儿却是块白板。
			_refresh()
			_show_toast("你已接管这个座位，轮到你就能出牌", true)
		"your_state":
			var net := engine as NetEngine
			var data: Variant = msg.get("data")
			if net != null and typeof(data) == TYPE_DICTIONARY:
				_merge_pause_state(data)
				net.apply_state(data)
				_refresh()
		"action_result":
			var res := _as_dict(msg.get("data"))
			if not bool(res.get("success", false)):
				_show_toast(String(res.get("message", "这个操作没有被服务器接受")))
		"player_timeout_act":
			if String(msg.get("player_id", "")) == player_id:
				_show_toast("响应超时，服务器已自动代为操作")
				_net_prompt_seconds = 0
			_refresh()
		"prompt_timeout":
			## 服务器的托管时长：联机牌桌只拿它做显示，到点由服务器替玩家收尾。
			if String(msg.get("player_id", "")) == player_id:
				_net_prompt_seconds = int(msg.get("seconds", 0))
			else:
				_net_prompt_seconds = 0
			_refresh()
		"chat":
			_append_chat(msg)
		"chat_log":
			_fill_chat(_as_array(msg.get("data")))
		"pause_state":
			_pause_state = msg
			_refresh()
		"pause_notice":
			_show_toast(String(msg.get("text", "暂停状态有变化")), true)
		"error":
			_show_toast(String(msg.get("message", "服务器拒绝了这个操作")))
		"player_disconnected":
			## 有人中途退出、座位转交 AI：观战的人这才在牌上看到「托」字和接管入口。
			if spectating:
				_show_toast(String(msg.get("text", "有人退出，座位交给 AI 代打")), true)
		"player_took_over":
			if spectating and String(msg.get("player_id", "")) != player_id:
				_show_toast(String(msg.get("text", "有人接管了一个座位")), true)
		_:
			## 房间级消息（return_to_lobby / room_closed / kicked）由大厅处理。
			## 坐着的人一律以 your_state 为准：全桌那份 game_state 不含本人手牌，
			## 收下来只会把自己那行真牌盖成一排暗牌（所以它只在观战时被用上）。
			pass


func _on_net_connection(connected: bool, text: String) -> void:
	_net_down = not connected
	_net_note = text
	if connected:
		_show_toast("已重新连接服务器", true)
	_refresh()


func _as_dict(v: Variant) -> Dictionary:
	return v if typeof(v) == TYPE_DICTIONARY else {}


func _as_array(v: Variant) -> Array:
	return v if typeof(v) == TYPE_ARRAY else []


# ---------------------------------------------------------------------------
# 布局
# ---------------------------------------------------------------------------

func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.color = GameTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	for m in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		root.add_theme_constant_override(m, TABLE_MARGIN)
	add_child(root)

	var main := Control.new()
	main.name = "TableMain"
	main.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(main)

	## ① 底层：桌面铺满整扇窗口。手牌也是浮层，压在桌面下沿，不再切走桌面高度。
	var board := _build_table_area()
	board.set_anchors_preset(Control.PRESET_FULL_RECT)
	main.add_child(board)

	var hand := _build_hand_area()
	hand.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hand.offset_left = 8
	hand.offset_right = -8
	hand.offset_top = -268
	hand.offset_bottom = -2
	main.add_child(hand)
	# 手牌面板有透明区域，牌堆和出牌区放在其上以保留悬停提示和点击。
	_build_card_zones(main)

	## ② 顶栏：浮在桌面上沿的窄条，半透明，不占桌面高度。
	## 顶栏不再铺底：底衬一压就是一条半透明的蓝框，看着像窗口标题栏。
	## 现在只让按钮浮在桌面上，桌面从字缝里透出来。
	var top_wrap := GameTheme.make_panel(Color(0, 0, 0, 0), 8)
	top_wrap.name = "TopBarFloat"
	top_wrap.mouse_filter = Control.MOUSE_FILTER_PASS
	top_wrap.add_child(_build_top_bar())
	top_wrap.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_wrap.offset_left = 8
	top_wrap.offset_right = -8
	top_wrap.offset_top = 6
	top_wrap.offset_bottom = 46
	main.add_child(top_wrap)

	## ③ 自己的牌位：左上浮层，内容多高就多高，不参与布局。
	var own := _build_player_panel()
	own.name = "OwnPlaqueFloat"
	own.offset_left = 10
	own.offset_top = 240
	own.offset_right = 10
	own.offset_bottom = 240
	own.custom_minimum_size = Vector2(238, 0)
	main.add_child(own)
	_own_hero_box.item_rect_changed.connect(_layout_own_judge)
	own.item_rect_changed.connect(_layout_own_judge)

	## ④ 游戏日志：默认收起，点右下角的「日志」小钮展开；那颗钮可以拖着走。
	## 挂在桌布下面而不是 main 下：座位牌是后建的，会画在它上面——
	## 十人局坐在右下角那位不能被日志整个盖住，宁可日志被牌压一角。
	var log_panel := _build_log_panel()
	log_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	log_panel.visible = false
	_log_panel = log_panel
	board.add_child(log_panel)

	## ④b 日志把手：收起时只剩这一颗小钮，拖到哪就停在哪。
	_log_handle = GameTheme.make_table_button("日志", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL, 8)
	_log_handle.name = "LogHandle"
	_log_handle.tooltip_text = "单击展开/收起游戏日志；按住可拖动位置"
	_log_handle.custom_minimum_size = Vector2(0, 30)
	_log_handle.gui_input.connect(_on_log_handle_input)
	main.add_child(_log_handle)

	# 特效层最后加入：盖住整块桌面，但忽略鼠标，不参与任何布局。
	## 主菜单压在特效层上面：暂停/设置/退出都从这里进。
	add_child(_build_main_menu())

	_fx = FxLayer.new()
	add_child(_fx)
	_build_banner()
	_build_card_float()
	_surface.resized.connect(_sync_fx_area)
	_sync_fx_area.call_deferred()
	_init_log_handle.call_deferred()


## 把手默认停在右下、手牌条上方；之后就跟玩家拖到的地方走。
func _init_log_handle() -> void:
	if _log_handle == null:
		return
	_log_handle.position = Vector2(size.x - 112.0, size.y - 316.0)
	_log_handle.size = Vector2(92, 30)
	## 日志默认摊开：玩家一坐下就能看到开局记录，想收再点把手。
	_log_handle.text = "收起"
	_apply_log_visibility()
	_place_log_panel.call_deferred()


func _on_log_handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_log_dragging = true
			_log_drag_moved = false
			_log_drag_grab = get_global_mouse_position() - _log_handle.global_position
		else:
			_log_dragging = false
			if not _log_drag_moved:
				_toggle_log()
		return
	if event is InputEventMouseMotion and _log_dragging:
		var limit := Vector2(size.x - _log_handle.size.x - 8.0,
				size.y - _log_handle.size.y - 8.0)
		_log_handle.global_position = (get_global_mouse_position() - _log_drag_grab) \
				.clamp(Vector2(8, 8), limit)
		_log_drag_moved = true
		if _log_open:
			_place_log_panel()


func _toggle_log() -> void:
	_log_open = not _log_open
	if _log_panel != null:
		_log_panel.visible = _log_open and not bool(Settings.hide_log)
		if _log_open and not bool(Settings.hide_log):
			_place_log_panel()
	if _log_handle != null:
		_log_handle.text = "收起" if _log_open else "日志"


## 设置里的「隐藏日志」：把日志面板和拖拽把手一起藏起来，对局里不再占地方。
func _apply_log_visibility() -> void:
	var hidden := bool(Settings.hide_log)
	if _log_handle != null:
		_log_handle.visible = not hidden
	if _log_panel != null:
		_log_panel.visible = _log_open and not hidden
		if _log_open and not hidden:
			_place_log_panel()


## 日志面板贴着把手展开：面板右边缘对齐把手右缘，底边压在把手上面一点。
func _place_log_panel() -> void:
	if _log_panel == null or _log_handle == null:
		return
	var panel_size := _log_panel.get_combined_minimum_size()
	_log_panel.size = panel_size
	var target := _log_handle.global_position \
			- Vector2(panel_size.x - _log_handle.size.x, panel_size.y + 6.0)
	target = target.clamp(Vector2(8, 8),
			Vector2(size.x - panel_size.x - 8.0, size.y - panel_size.y - 8.0))
	## 面板挂在桌布底下，坐标系和 main 一致（都是全屏铺满），减一次父节点坐标即可。
	_log_panel.position = target - _log_panel.get_parent().global_position


## 悬停手牌时的即时牌义：一块浮在桌面上的小牌，不属于任何容器。
## 改过名的牌（肘 / 大台北 / 融侨楼废墟…）光看牌面猜不出用途，鼠标一停就得讲清楚；
## 但原生 tooltip 要等半秒，而写在布局里的版本会把手牌面板一撑一缩。
## 浮层两个毛病都没有：立刻出现，且桌面一寸不动。
func _build_card_float() -> void:
	var panel := GameTheme.make_panel(Color("#0b111cf2"), 6)
	panel.name = "CardInfoFloat"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if box != null:
		box.content_margin_left = int(INFO_PAD.x)
		box.content_margin_right = int(INFO_PAD.x)
		box.content_margin_top = int(INFO_PAD.y)
		box.content_margin_bottom = int(INFO_PAD.y)
	## 宽度写死：不写死的话每张牌的文字长短不同，框子跟着忽宽忽窄。
	panel.custom_minimum_size = Vector2(INFO_FLOAT_W, 0)

	_card_info_label = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.GOLD)
	_card_info_label.name = "CardInfo"
	_card_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_card_info_label)
	## 整块板子跟着内容显隐：只藏里面那行字的话，桌面上会留一条空底板的黑杠。
	panel.visible = false
	add_child(panel)
	_info_float = panel


## 手牌说明浮在手牌上方，窗口高度不足时让到出牌区左侧。
func _place_card_float() -> void:
	if _info_float == null or _hand_panel == null:
		return
	## 自动换行的 Label 按「自己当前的宽度」算要几行：浮层刚显示时它还没排过版，
	## 宽度是 0，于是报出几百像素的假高度。这块板子又不在任何容器里，被撑大之后
	## 没人替它缩，屏幕上就留下一块盖住半张桌子的空底板。先把真正的排版宽度喂给它，
	## 再按最小尺寸收一次，高度才是这一张牌真正要的那几行。
	var hand_top := make_canvas_position_local(_hand_panel.global_position).y
	var zone := Rect2(_play_zone.global_position - global_position, _play_zone.size)
	var width := INFO_FLOAT_W
	var x := (size.x - width) * 0.5
	if hand_top - 100.0 < zone.end.y:
		var left := _own_hero_box.global_position.x - global_position.x + _own_hero_box.size.x + 24
		var judge := _seat_judge.get(player_id) as MiniStrip
		if judge != null and judge.is_visible_in_tree():
			left = maxf(left, judge.get_global_rect().end.x - global_position.x + 12)
		width = clampf(zone.position.x - left - 12, 180, INFO_FLOAT_W)
		x = zone.position.x - width - 12
	_info_float.custom_minimum_size.x = width
	_card_info_label.size.x = width - INFO_PAD.x * 2.0
	_info_float.reset_size()
	_info_float.position = Vector2(roundf(x), roundf(hand_top - _info_float.size.y - 6.0))


## 回合横幅挂在根控件上，不参与容器排版。
func _build_banner() -> void:
	_banner = GameTheme.label("", 34, GameTheme.GOLD)
	_banner.name = "TurnBanner"
	_banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	# 横幅留在出牌区上方。
	_banner.offset_bottom = -PLAY_ZONE_SIZE.y - 96.0
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.82))
	_banner.add_theme_constant_override("shadow_offset_x", 2)
	_banner.add_theme_constant_override("shadow_offset_y", 2)
	_banner.modulate.a = 0.0
	add_child(_banner)


## 牌桌主菜单：顶栏那颗「菜单」摊开的一层。
## 单机打开即自动暂停（继续游戏恢复）；联机打开不动牌局，暂停走服务器投票。
func _build_main_menu() -> Control:
	_menu_overlay = ColorRect.new()
	_menu_overlay.name = "MainMenuOverlay"
	_menu_overlay.color = Color(0.02, 0.02, 0.05, 0.68)
	_menu_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_menu_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_overlay.visible = false

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_overlay.add_child(center)

	var panel := GameTheme.make_panel(GameTheme.CARD_BG, 10)
	panel.custom_minimum_size = Vector2(400, 0)
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(GameTheme.label("菜单", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD))

	_menu_hint = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_menu_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_menu_hint)

	_menu_continue_btn = GameTheme.make_table_button("继续游戏", GameTheme.ACCENT,
			GameTheme.FONT_SIZE_BODY)
	_menu_continue_btn.custom_minimum_size = Vector2(0, 40)
	_menu_continue_btn.pressed.connect(func(): _close_main_menu(true))
	box.add_child(_menu_continue_btn)

	_pause_btn = GameTheme.make_table_button("暂停", GameTheme.ACCENT2, GameTheme.FONT_SIZE_BODY)
	_pause_btn.tooltip_text = "联机要全房真人点头才暂停，任何一人点继续就恢复；单机直接挂住机器人"
	_pause_btn.custom_minimum_size = Vector2(0, 40)
	_pause_btn.pressed.connect(_on_pause_pressed)
	box.add_child(_pause_btn)

	var cfg := GameTheme.make_table_button("设置", GameTheme.ACCENT2, GameTheme.FONT_SIZE_BODY)
	cfg.tooltip_text = "外观与声音、牌意一览都在这里"
	cfg.custom_minimum_size = Vector2(0, 40)
	cfg.pressed.connect(_on_open_settings)
	box.add_child(cfg)

	_back_btn = GameTheme.make_table_button("退出", GameTheme.DANGER, GameTheme.FONT_SIZE_BODY)
	_back_btn.tooltip_text = "结束对局，回主菜单"
	_back_btn.custom_minimum_size = Vector2(0, 40)
	_back_btn.pressed.connect(_on_back_to_menu)
	box.add_child(_back_btn)
	return _menu_overlay


func _open_main_menu() -> void:
	if _menu_overlay == null:
		return
	Sfx.play("click")
	_menu_auto_paused = false
	if not online_mode and not _is_paused():
		## 单机打开菜单就替玩家按下暂停：牌桌先定住，再慢慢看设置。
		_local_paused = true
		_menu_auto_paused = true
		if _bot_timer != null:
			_bot_timer.stop()
		_refresh()
	_menu_hint.text = ("已自动暂停；点「继续游戏」恢复牌局。" if not online_mode
			else "联机中：开菜单不会停牌局；暂停需要全房真人同意，投票只影响暂停，不影响出牌。")
	move_child(_menu_overlay, get_child_count() - 1)
	_menu_overlay.visible = true
	if _pause_btn != null:
		_pause_btn.text = "继续" if _is_paused() else "暂停"


func _close_main_menu(resume: bool) -> void:
	if _menu_overlay == null or not _menu_overlay.visible:
		return
	_menu_overlay.visible = false
	if resume and _menu_auto_paused and not online_mode and _local_paused:
		_local_paused = false
		_after_action()
	_menu_auto_paused = false


## 顶栏只放信息。按钮放在手牌行右侧：一来离手牌更近，
## 二来避免「标签 + 三个按钮」的最小宽度之和把右侧日志面板挤出窗口。
func _build_top_bar() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.custom_minimum_size = Vector2(440, 34)

	# 标签一律不换行：autowrap 会把最小高度撑成多行，
	# 连带把同一 HBox 里的控件拉变形。
	_turn_label = _bar_label("", GameTheme.FONT_SIZE_HERO, GameTheme.TEXT, 170)
	_turn_label.size_flags_stretch_ratio = 3.0
	row.add_child(_turn_label)

	## 牌堆/弃牌不写在顶栏：桌面左下角那两个数字就是它，同一份信息不再抄一遍。
	_status_label = _bar_label("", GameTheme.FONT_SIZE_SMALL, GameTheme.GOLD, 128)
	_status_label.size_flags_stretch_ratio = 2.0
	row.add_child(_status_label)

	## 顶栏只留一颗「菜单」：暂停、设置、退出全收进菜单面板，
	## 免得三颗按钮在十人局里横过去正好压在右上家的装备栏上。
	_menu_btn = GameTheme.make_table_button("菜单", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL, 8)
	_menu_btn.tooltip_text = "暂停 / 设置 / 返回主菜单"
	_menu_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_menu_btn.custom_minimum_size = Vector2(0, 30)
	_menu_btn.pressed.connect(_open_main_menu)
	row.add_child(_menu_btn)
	return row


## 操作按钮行：主动技 + 结束回合 + 返回主菜单。
## h_pad 从默认的 22 收到 12（主按钮 16）：这一排七个按钮各带 44 像素的横向留白，
## 加起来 648，比中央列能拿到的 660 只少 12 —— 整张桌面就这么点余量，
## 再宽一点右侧日志面板就被顶出窗口（全屏被遮挡的实际出处）。
## 按钮高度维持 34，缩的只是字两侧的空，点击区域够用。
func _build_action_buttons() -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)

	for s in _active_skills():
		var btn := GameTheme.make_table_button("【%s】" % s, GameTheme.ACCENT2,
				GameTheme.FONT_SIZE_SMALL, 12)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.custom_minimum_size = Vector2(0, 34)
		btn.pressed.connect(_on_skill_pressed.bind(s))
		box.add_child(btn)
		_skill_buttons[s] = btn

	## 武器主动技：装了【丈八蛇矛】才可能用得上，默认收起，由 _update_top_bar
	## 每回合现决定露不露——用不上的按钮摆在操作排里，就是把能按的挤窄。
	_zhangba_btn = GameTheme.make_table_button("【蛇矛】", GameTheme.ACCENT2,
			GameTheme.FONT_SIZE_SMALL, 12)
	_zhangba_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_zhangba_btn.custom_minimum_size = Vector2(0, 34)
	_zhangba_btn.tooltip_text = "【丈八蛇矛】：点两张手牌，再点目标，把它们当一张【肘】打出"
	_zhangba_btn.visible = false
	_zhangba_btn.pressed.connect(_on_zhangba_pressed)
	box.add_child(_zhangba_btn)

	## 神模式开关只对神·薛祺畅露面，_refresh 里按武将决定显示。
	_shen_btn = GameTheme.make_table_button("神模式", GameTheme.ACCENT2,
			GameTheme.FONT_SIZE_SMALL, 12)
	_shen_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_shen_btn.custom_minimum_size = Vector2(0, 34)
	_shen_btn.tooltip_text = "神·薛祺畅：开启后红桃自动当大台北、梅花自动当肘；再点一次恢复普通出牌"
	_shen_btn.visible = false
	_shen_btn.pressed.connect(_toggle_shen_mode)
	## 「秦」计数贴在技能排最前面：没有秦时整颗隐藏，不占眼睛。
	_qin_chip = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, Color(0.86, 0.62, 1.0))
	_qin_chip.name = "QinChip"
	_qin_chip.tooltip_text = "陈子谦的「秦」：被【肘】指定时可弃 1 个令其失效或反手【月考】"
	_qin_chip.visible = false
	box.add_child(_qin_chip)
	box.add_child(_shen_btn)
	_lin_btn = GameTheme.make_table_button("古一中", GameTheme.ACCENT2,
			GameTheme.FONT_SIZE_SMALL, 12)
	_lin_btn.pressed.connect(_toggle_lin_mode)
	_lin_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_lin_btn.custom_minimum_size = Vector2(0, 34)
	_lin_btn.tooltip_text = "神·林慕远：开启后本回合原有手牌按【底盘】结算；再点一次恢复原牌"
	_lin_btn.visible = false
	box.add_child(_lin_btn)

	_hint_btn = GameTheme.make_table_button("提示", GameTheme.ACCENT2,
			GameTheme.FONT_SIZE_SMALL, 12)
	_hint_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hint_btn.custom_minimum_size = Vector2(0, 34)
	_hint_btn.tooltip_text = "让机器人替你想一手：建议出哪张牌、点谁（单机可用）"
	_hint_btn.pressed.connect(_on_hint_pressed)
	box.add_child(_hint_btn)

	_end_turn_btn = GameTheme.make_table_button("结束回合", GameTheme.ACCENT,
			GameTheme.FONT_SIZE_BODY, 16)
	_end_turn_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_end_turn_btn.custom_minimum_size = Vector2(0, 34)
	_end_turn_btn.pressed.connect(_on_end_turn)
	box.add_child(_end_turn_btn)

	return box


## 观战条：只在观战时可见。左边一句「观战中 · N 人观看」，
## 右边每个正由 AI 代打的位子挂一颗「接管·某某」按钮（_refresh_takeover 现挂）。
## 观战席不出牌、不暂停，所以操作按钮整排收起，换成这一条。
func _build_spectate_bar() -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	_spectate_bar = bar

	_spectate_label = GameTheme.label("观战中", GameTheme.FONT_SIZE_BODY, GameTheme.GOLD)
	_spectate_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(_spectate_label)

	_takeover_box = HBoxContainer.new()
	_takeover_box.add_theme_constant_override("separation", 6)
	bar.add_child(_takeover_box)

	bar.visible = false
	return bar


## 接管按钮按当前托管名单现挂：谁退位就多冒出一颗，接上手就少一颗。
## 每次刷新都算一遍签名，只有名单变了才重建，免得每帧白烧控件。
func _refresh_takeover(state: Dictionary) -> void:
	if _takeover_box == null:
		return
	if not spectating:
		_spectate_label.text = "观战中"
		return
	var names := {}
	for info in _as_array(state.get("players")):
		var d := info as Dictionary
		if bool(d.get("ai_controlled", false)) and bool(d.get("is_alive", true)):
			names[String(d.get("player_id", ""))] = String(d.get("name", "玩家"))
	var watch := int(state.get("spectators", 0))
	_spectate_label.text = "观战中 · %d 人观看" % watch if watch > 0 else "观战中"
	var keys := names.keys()
	keys.sort()
	var sig := ",".join(keys)
	if sig == _takeover_sig:
		return
	_takeover_sig = sig
	GameTheme.clear_children_sync(_takeover_box)
	for pid in keys:
		var btn := GameTheme.make_table_button("接管 · %s" % String(names[pid]),
				GameTheme.ACCENT, GameTheme.FONT_SIZE_SMALL, 12)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.custom_minimum_size = Vector2(0, 34)
		btn.tooltip_text = "%s 中途退出，位子正由 AI 代打；点这里接手继续打" % String(names[pid])
		btn.pressed.connect(_on_take_over_pressed.bind(String(pid)))
		_takeover_box.add_child(btn)


func _on_take_over_pressed(seat: String) -> void:
	if Net != null:
		Net.take_over(seat)


## 提示：拿机器人那套判断，替玩家算一手「接下来该干嘛」。
## 只给建议不动牌；点一次闪一下建议的牌和目标，再点还是同一套判断。
func _on_hint_pressed() -> void:
	if bots == null or engine == null:
		return
	var sug: Dictionary = bots.call("suggest_for", player_id)
	if sug.is_empty():
		_show_toast("现在没有可提示的动作", true)
		return
	_show_toast("提示：" + String(sug.get("text", "")), true)
	var cid := int(sug.get("card_id", -1))
	if cid >= 0:
		_flash_hand_card(cid)
	for raw in (sug.get("targets", []) as Array):
		_flash_row(str(raw))


## 把建议的那张手牌临时点亮两秒（不动真正的 selected_card_id）。
func _flash_hand_card(cid: int) -> void:
	for node in _hand_box.get_children():
		var view := node as CardView
		if view == null or view.card_id() != cid:
			continue
		view.selected = true
		view.queue_redraw()
		get_tree().create_timer(2.0).timeout.connect(func():
			if is_instance_valid(view) and view.card_id() == cid and cid != selected_card_id:
				view.selected = false
				view.queue_redraw())
		return


## 建议的目标座位闪一圈暖光，和「轮到谁」的金字横幅区分开。
func _flash_row(pid: String) -> void:
	var row := _player_rows.get(pid) as Control
	if row == null:
		return
	row.modulate = Color(1.35, 1.22, 0.72)
	var tw := create_tween()
	tw.tween_property(row, "modulate", Color.WHITE, 1.1)


## 【古一中…】按钮：只在林慕远的出牌阶段、且本回合快照非空时出现。
func _update_lin_button() -> void:
	if _lin_btn == null or engine == null:
		return
	var me_l := engine.players.get(player_id) as GameEngine.PlayerState
	var mine := _my_hero_name() == "神·林慕远"
	var snap := me_l != null and not me_l.lin_origin_ids.is_empty()
	var act := engine.current_player_id == player_id \
			and engine.turn_phase == GameEngine.TurnPhase.PLAY
	_lin_btn.visible = mine and snap and act and not spectating
	_lin_btn.text = "古一中 ON" if _lin_mode else "古一中"
	_lin_btn.modulate = Color(1.3, 1.12, 0.62) if _lin_mode else Color(1, 1, 1)


## 「秦」计数跟着每一帧状态走：陈子谦以外或没有秦时整颗隐藏。
var _last_inspection := 0


func _update_qin_chip() -> void:
	if _qin_chip == null or engine == null:
		return
	var me_qin: GameEngine.PlayerState = engine.players.get(player_id)
	if me_qin != null and not spectating and me_qin.inspection_id > _last_inspection:
		_last_inspection = me_qin.inspection_id
		_show_toast("【爱玩】查看手牌：" + me_qin.inspection,true)
	var qin_n: int = int(me_qin.qin_marks) if me_qin != null else 0
	var parts := PackedStringArray()
	if qin_n > 0:
		parts.append("秦 ×%d" % qin_n)
	if me_qin != null:
		for key in me_qin.marks:
			if key != "已询问":
				parts.append("%s ×%d" % [key,me_qin.marks[key]])
		if me_qin.weak_marks > 0:
			parts.append("弱 ×%d" % me_qin.weak_marks)
		if me_qin.mission_complete:
			parts.append("会玩已达成")
		if not me_qin.granted_skills.is_empty():
			parts.append("广交友 ×%d" % me_qin.granted_skills.size())
		if me_qin.awakened:
			parts.append("已觉醒")
	_qin_chip.visible = not parts.is_empty()
	_qin_chip.text = "  ".join(parts)
	if me_qin != null and me_qin.hero_name != "陈子谦":
		_qin_chip.tooltip_text = "、".join(me_qin.granted_skills) if not me_qin.granted_skills.is_empty() else _qin_chip.text


## 观战 / 上桌两套界面之间切换：坐着的走操作按钮，观战的走观战条。
## 只在开局和接管成功两个时刻调用一次，具体接管按钮由 _refresh_takeover 现挂。
func _apply_mode_ui() -> void:
	var actions := not spectating
	if _end_turn_btn != null:
		_end_turn_btn.visible = actions
	if _pause_btn != null:
		## 单机开菜单就自动暂停了，不需要再摆一颗「暂停/继续」；
		## 联机才把暂停按钮留出来（走服务器投票）。
		_pause_btn.visible = actions and online_mode
	if _hint_btn != null:
		## 提示只在单机有意义：联机里没有本地 AI，问了也没人答。
		_hint_btn.visible = actions and not online_mode
	if _shen_btn != null:
		_shen_btn.visible = actions and _my_hero_name() == "神·薛祺畅"
	if _lin_btn != null:
		var lin_p := engine.get_player(player_id)
		_lin_btn.visible = actions and _my_hero_name() == "神·林慕远" \
				and lin_p != null and not lin_p.lin_origin_ids.is_empty()
		_lin_btn.text = "古一中 ON" if _lin_mode else "古一中"
		_lin_btn.modulate = Color(1.3, 1.12, 0.62) if _lin_mode else Color(1, 1, 1)
	_update_qin_chip()
	for s in _skill_buttons:
		var b := _skill_buttons[s] as Button
		if b != null:
			b.visible = actions
			if s in engine._competition.KINDS:
				b.visible = actions and s in engine.get_player(player_id).recorded_names
				b.text = "移除记录·" + s
	if _spectate_bar != null:
		_spectate_bar.visible = spectating
	if _back_btn != null:
		_back_btn.text = "退出观战" if spectating else "退出"
	## 观战席没有「我自己」这块牌位：全桌的人都当普通座位行画。
	if _own_hero_box != null:
		## 名册展开时把大牌位让出来：两块上下叠着，左栏会被挤出窗口。
		_own_hero_box.visible = not spectating \
				and (_roster_scroll == null or not _roster_scroll.visible)
	if _spectate_hint != null:
		_spectate_hint.visible = spectating
	## 接管后本人座位号变了：观战时那一整列座位行里含「自己」这一行，
	## 现在它该并进头顶牌位。清掉旧的行，让 _update_players 按新身份重画一遍，
	## 免得左边既有一行「自己」又有一块「自己」的牌位。
	if _player_rows.has("list"):
		var list_node = _player_rows["list"]
		for key in _player_rows.keys():
			if key == "list":
				continue
			var node = _player_rows[key]
			if node is Control and node != _own_hero_box:
				(node as Control).queue_free()
		_player_rows = {"list": list_node}
		_takeover_sig = ""


func _toggle_roster() -> void:
	if _roster_scroll == null:
		return
	_roster_scroll.visible = not _roster_scroll.visible
	if _own_hero_box != null:
		_own_hero_box.visible = not _roster_scroll.visible and not spectating
	## 名册一开一合，目标框的锚点就换了（行 ↔ 桌面座位牌），立刻重画一次。
	_sync_mark_rects()
	if _roster_btn != null:
		_roster_btn.text = "收起名册" if _roster_scroll.visible else "展开名册"
	## 名册展开时把左栏放宽：座位行里那条四格装备栏在 240 宽里会被挤断。
	var panel := _roster_scroll.get_parent().get_parent() as Control
	if panel != null:
		panel.custom_minimum_size = Vector2(300 if _roster_scroll.visible else 240, 0)
	Sfx.play("click")


func _on_open_settings() -> void:
	if is_instance_valid(_settings_hub):
		_settings_hub.show_tab(SettingsHub.TAB_APPEARANCE)
		return
	_settings_hub = SettingsHub.popup(self)
	_settings_hub.closed.connect(func(): _settings_hub = null)


## 图鉴入口留在方法里：牌义并进了设置面板的那一页，旧调用点（快捷键/自检）
## 不用改，落到的还是同一层。
func _on_open_codex() -> void:
	## 牌义一览从设置里独立出来了，直接铺一层牌义面板；连点两下只留一层。
	if is_instance_valid(_codex_panel):
		return
	_codex_panel = CardCodex.popup(self)
	_codex_panel.closed.connect(func(): _codex_panel = null)


# ---------------------------------------------------------------------------
# 暂停
# ---------------------------------------------------------------------------

## 状态包里的暂停信息并进来：断线重连只补得到 your_state，
## 停没停、谁发起的、还欠谁一票，都得跟着这一包回来。
func _merge_pause_state(data: Dictionary) -> void:
	_contest_sync_ms = int(data.get("contest_left_ms", -2))
	var vote: Variant = data.get("pause_vote")
	if typeof(vote) == TYPE_DICTIONARY and not (vote as Dictionary).is_empty():
		_pause_state = (vote as Dictionary).duplicate(true)
		return
	_pause_state["paused"] = bool(data.get("paused", false))
	var prop := String(data.get("pause_proposer", ""))
	if prop != "":
		_pause_state["proposer"] = prop
	elif not _is_paused():
		## 没人发起就把残留票数抹掉：按钮不该挂在桌上等一张已经不存在的票。
		_pause_state["proposer"] = ""
		_pause_state["waiting"] = []


## 单机自己挂住；联机交给服务器裁决——在线真人全票才停，任何一人点继续就恢复。
func _on_pause_pressed() -> void:
	Sfx.play("click")
	if not online_mode:
		_local_paused = not _local_paused
		if _local_paused:
			if _bot_timer != null:
				_bot_timer.stop()
			_show_toast("已暂停，机器人和倒计时都停住", true)
			_refresh()
		else:
			_show_toast("牌局继续", true)
			## 暂停时把节拍器掐停了，恢复得自己再踹一脚：
			## 不然停在机器人回合上时没人接手，桌子就永远卡在那一帧。
			_after_action()
		return
	if Net == null or not Net.is_connected:
		_show_toast("还没连上服务器，暂时发不出暂停请求")
		return
	Net.send({"type": "pause_resume"} if _is_paused() else {"type": "pause_request"})


func _is_paused() -> bool:
	return bool(_pause_state.get("paused", false)) if online_mode else _local_paused


## 别人发起了暂停、这张票还欠着我。
func _pause_vote_pending() -> bool:
	if not online_mode or _is_paused():
		return false
	if String(_pause_state.get("proposer", "")) == "":
		return false
	return player_id in _as_array(_pause_state.get("waiting", []))


func _send_pause_vote(accept: bool) -> void:
	Sfx.play("click")
	if Net != null:
		Net.send({"type": "pause_vote", "accept": accept})


## 遮罩盖住整张桌子：暂停时点不到牌也点不到按钮，免得手快把牌打出去。
func _update_pause_overlay() -> void:
	## 菜单自己就是暂停面板：菜单开着时不再铺第二层「牌局已暂停」，
	## 否则那层的深色底会把菜单按钮整个盖住。
	if _menu_overlay != null and _menu_overlay.visible:
		if is_instance_valid(_pause_overlay):
			_pause_overlay.queue_free()
		_pause_overlay = null
		return
	if _pause_btn != null:
		_pause_btn.text = "继续" if _is_paused() else "暂停"
	var voting := _pause_vote_pending()
	if not _is_paused() and not voting:
		if is_instance_valid(_pause_overlay):
			_pause_overlay.queue_free()
		_pause_overlay = null
		return
	if not is_instance_valid(_pause_overlay):
		_pause_overlay = _build_pause_overlay()
		add_child(_pause_overlay)

	if _is_paused():
		var who := String(_pause_state.get("proposer_name", ""))
		_pause_title.text = "牌局已暂停"
		_pause_detail.text = "单机暂停：机器人与倒计时都停住" \
				if not online_mode else ("%s 发起，全房同意" % who if who != "" else "全房同意，牌局暂停")
		_pause_main_btn.visible = true
		_pause_yes_btn.visible = false
		_pause_no_btn.visible = false
	else:
		var name2 := String(_pause_state.get("proposer_name", "有人"))
		_pause_title.text = "%s 请求暂停" % name2
		_pause_detail.text = "要全房在线玩家都同意才停得下来（%d/%d）" \
				% [int(_pause_state.get("voted", 0)), int(_pause_state.get("total", 1))]
		_pause_main_btn.visible = false
		_pause_yes_btn.visible = true
		_pause_no_btn.visible = true


func _build_pause_overlay() -> Control:
	var shade := ColorRect.new()
	shade.name = "PauseOverlay"
	shade.color = Color(0.02, 0.02, 0.05, 0.74)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP

	var center := CenterContainer.new()
	center.name = "VictoryCenter"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.add_child(center)

	var shell := GameTheme.make_panel(GameTheme.PANEL, 12)
	center.add_child(shell)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.custom_minimum_size = Vector2(380, 0)
	shell.add_child(box)

	_pause_title = GameTheme.label("", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	_pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_pause_title)

	_pause_detail = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_pause_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pause_detail.custom_minimum_size = Vector2(340, 0)
	box.add_child(_pause_detail)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)

	_pause_main_btn = GameTheme.make_table_button("继续牌局", GameTheme.ACCENT, GameTheme.FONT_SIZE_BODY)
	_pause_main_btn.pressed.connect(_on_pause_pressed)
	row.add_child(_pause_main_btn)

	_pause_yes_btn = GameTheme.make_table_button("同意暂停", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL)
	_pause_yes_btn.pressed.connect(func(): _send_pause_vote(true))
	row.add_child(_pause_yes_btn)

	_pause_no_btn = GameTheme.make_table_button("不同意", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL)
	_pause_no_btn.pressed.connect(func(): _send_pause_vote(false))
	row.add_child(_pause_no_btn)
	return shade


## 顶栏标签：固定最小宽度 + 单行裁剪，保证窗口再窄也不会把按钮挤变形。
func _bar_label(text: String, size_px: int, color: Color, min_w: int) -> Label:
	var lbl := GameTheme.label(text, size_px, color)
	lbl.custom_minimum_size = Vector2(min_w, 0)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return lbl


func _build_table_area() -> Control:
	var wrap := Control.new()
	wrap.name = "TableArea"
	wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrap.custom_minimum_size = Vector2(0, 190)
	wrap.clip_contents = true
	_table_area = wrap

	_surface = TableSurface.new()
	_surface.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(_surface)
	return wrap


func _build_card_zones(main: Control) -> void:
	_deck_pile = CardPile.new()
	_deck_pile.name = "DeckPile"
	_discard_pile = CardPile.new()
	_discard_pile.name = "DiscardPile"
	_discard_pile.make_face_up()
	var inset := PILE_EDGE - TABLE_MARGIN
	var x := inset
	for pile: CardPile in [_deck_pile, _discard_pile]:
		main.add_child(pile)
		pile.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		pile.size = CardPile.FACE_SIZE
		pile.position = Vector2(x, main.size.y - inset - pile.size.y)
		x += pile.size.x + PILE_GAP

	_play_zone = Panel.new()
	_play_zone.name = "PlayZone"
	_play_zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play_zone.gui_input.connect(_on_zone_input)
	_zone_idle.bg_color = Color("#96969659")
	_zone_idle.border_color = Color("#484848")
	_zone_active.bg_color = Color("#ffda395e")
	_zone_active.border_color = Color("#ffdc39")
	for style in [_zone_idle, _zone_active]:
		style.set_border_width_all(3)
		style.set_corner_radius_all(6)
	_play_zone.add_theme_stylebox_override("panel", _zone_idle)
	main.add_child(_play_zone)
	_play_zone.set_anchors_preset(Control.PRESET_CENTER)
	_play_zone.size = PLAY_ZONE_SIZE
	_play_zone.position = (main.size - PLAY_ZONE_SIZE) / 2.0
	_judge_zone = JudgeZone.new()
	_judge_zone.add_theme_stylebox_override("panel", _zone_idle)
	main.add_child(_judge_zone)
	_judge_zone.set_anchors_preset(Control.PRESET_CENTER)
	_judge_zone.position = (main.size - _judge_zone.size) / 2.0
	_judge_zone.position.x -= (PLAY_ZONE_SIZE.x + _judge_zone.size.x) / 2 + JUDGE_GAP


func _tick_judge(delta: float) -> void:
	if _is_paused() or _net_down:
		return
	if online_mode:
		# 联机结算由宿主推进。
		engine.judge_elapsed = minf(GameEngine.JUDGE_TOTAL_SEC, engine.judge_elapsed + delta)
	elif engine.advance_judge(delta):
		_after_action()
		return
	_judge_zone.sync(engine, _deck_pile)


## 只给可直接打出或合法响应的选牌亮灯。可拿去弃置、送人不等于能打出。
func _can_play_selection(state: Dictionary) -> bool:
	if spectating or _net_down or _is_paused() or _hand_pick_need > 0 or _skill_aim != "":
		return false
	if _response_kind() != "":
		return _response_pick >= 0 and _pending_waits_for_me(engine.pending_action) and _response_card_ok(_response_pick)
	if selected_card_id < 0 or not _is_my_play_turn(state) or _has_blocking_pending(state):
		return false
	var card := _find_card(selected_card_id)
	return not card.is_empty() and _can_play_now(card, engine.players[player_id], engine.foes_of(player_id))


func _update_play_zone(state: Dictionary) -> void:
	var style := _zone_active if _can_play_selection(state) else _zone_idle
	if _play_zone.get_theme_stylebox("panel") != style:
		_play_zone.add_theme_stylebox_override("panel", style)
	var can_submit := style == _zone_active and _response_kind() == "" and _zone_card(_find_card(selected_card_id))
	_play_zone.mouse_filter = Control.MOUSE_FILTER_STOP if can_submit else Control.MOUSE_FILTER_IGNORE
	_play_zone.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_submit else Control.CURSOR_ARROW


## 按实际用法判断，不让需要指定对象的牌借出牌区跳过选人。
func _zone_card(card: Dictionary) -> bool:
	if card.is_empty():
		return false
	var my := engine.get_player(player_id)
	if my == null:
		return false
	if _lin_mode and my.hero_name == "神·林慕远" and my.lin_origin_ids.has(selected_card_id):
		return true
	var tag := GameEngine.card_tag(card)
	if engine.attack_convert_skill(my, card, tag) != "":
		return false
	if _shen_as == "attack" and not engine._attack_limit_reached(my):
		return false
	if _shen_as == "peach" and my.hp < my.max_hp:
		return true
	return not _needs_target(card) and tag not in ["dodge", "nullification"]


func _on_zone_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed):
		return
	if engine == null or selected_card_id < 0 or _response_kind() != "" or _menu_overlay.visible:
		return
	if not _zone_card(_find_card(selected_card_id)) or not _can_play_selection(engine.get_game_state(player_id)):
		return
	_play_zone.accept_event()
	_play_selected([])


## 待结算牌和短提示放在出牌区右边。
func _sync_fx_area() -> void:
	if _fx == null or _surface == null:
		return
	_layout_seat_badges()
	var center: Vector2 = _fx_dir._table_center()
	var width := _pending_width()
	_fx.place_plaques(center.x + PLAY_ZONE_SIZE.x / 2 + 24 + width / 2, center.y - 75, width)
	if engine != null:
		_sync_pending_cards(engine.get_game_state(player_id))
	## 窗口一改尺寸，浮层和手牌区的相对位置就偏了，跟着重摆一次。
	_place_card_float()


func _build_player_panel() -> Control:
	var panel := GameTheme.make_panel(Color("#0b111ce0"), 8)
	## 只放自己的牌位：别人的名字、体力、手牌、装备桌面的座位牌上都有。
	## 它是浮在桌面上的，宽 238，够立绘 + 两行字，不再占一列布局。
	panel.custom_minimum_size = Vector2(238, 0)

	var sb := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		## 五张座位 + 本人牌位要在 720 高的窗口里全露出来，留白只能抠着给。
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	## 「玩家」标题由 _rebuild_own_hero() 一并发出来：本人有武将时，
	## 这里换成一块更大的立绘 + 皮肤按钮，没有立绘时它就只是一行标题。
	## 这块牌位同时充当本人的座位：点它等于点自己的座位行
	## （直升机这类自残锦囊要靠它落到自己头上）。
	_own_hero_box = VBoxContainer.new()
	_own_hero_box.name = "OwnPlaque"
	_own_hero_box.add_theme_constant_override("separation", 3)
	_own_hero_box.mouse_filter = Control.MOUSE_FILTER_STOP
	## 用 lambda 现读 player_id：接管成功后本人座位号会从观战 id 换成椅子 id，
	## bind 当初捕获的是建桌那一刻的旧值，不这样改就会把自残锦囊打到空气上。
	_own_hero_box.gui_input.connect(func(e: InputEvent): _on_player_row_clicked(e, player_id))
	box.add_child(_own_hero_box)
	_rebuild_own_hero("", {}, {})

	## 观战时没有「自己」这块牌位，留一句说明，免得左栏整片空着。
	_spectate_hint = GameTheme.label("观战中：座位信息看桌面",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_spectate_hint.name = "SpectateHint"
	_spectate_hint.visible = false
	box.add_child(_spectate_hint)

	## 名册默认收起：桌面座位牌上已经有名字、体力、手牌、距离，
	## 展开只是给「想一次看全所有人装备」的时候用。
	_roster_btn = GameTheme.make_table_button("展开名册", GameTheme.ACCENT2,
			GameTheme.FONT_SIZE_SMALL, 8)
	_roster_btn.tooltip_text = "展开左侧座位名册（详细信息都在桌面座位牌上）"
	_roster_btn.custom_minimum_size = Vector2(0, 30)
	_roster_btn.pressed.connect(_toggle_roster)
	box.add_child(_roster_btn)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 236)
	scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.visible = false
	_roster_scroll = scroll
	## 名册是滚动的：滚动条一动，目标框画在旧位置就会「飘」出可视区。
	## 拼滚动回调不让它自己发事件，直接重算一遍所有描框位置。
	scroll.get_v_scroll_bar().value_changed.connect(func(_v): _sync_mark_rects())
	box.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	_player_rows["list"] = list

	## 快捷键不摆在这里了：牌位一长就会压到手牌条，快捷键写进设置页的说明。
	return panel


func _build_hand_area() -> Control:
	## 手牌条同理：去掉底衬和边，只让牌和按钮浮在桌面上。
	var panel := GameTheme.make_panel(Color(0, 0, 0, 0), 8)
	panel.custom_minimum_size = Vector2(0, 140)
	_hand_panel = panel

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	box.add_child(header)

	var hand_info := GameTheme.label("手牌 0 / 上限 0", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	hand_info.name = "HandInfo"
	## 个数和上限是每帧都要读的数字，不给它省略号：这一格被切成「上限…」就等于没显示。
	_hand_info_label = hand_info
	header.add_child(hand_info)

	## 后半句是入门提示，看一遍就会了，让它先被省略号吃掉。
	## 整行不裁字的话它的最小宽度会把手牌面板撑到 750 宽，中央列跟着一起撑，
	## 右侧日志面板被挤出窗口 —— 全屏时看到的是日志最后一列字被切掉。
	var hint := GameTheme.label("选牌后点击目标或出牌区",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	hint.name = "HandHint"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.clip_text = true
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(hint)

	## 右列：技能/提示/结束回合在上，技能正文紧贴按钮下面。
	## 说明原来铺在左下角，和「先点牌，再点人」挤成一行，读起来像脚注。
	var right := VBoxContainer.new()
	right.name = "HandRight"
	right.add_theme_constant_override("separation", 2)
	right.size_flags_horizontal = Control.SIZE_SHRINK_END
	right.add_child(_build_action_buttons())
	right.add_child(_build_spectate_bar())
	header.add_child(right)

	## 新手提示：设置里打开后才出现，把当前阶段该做什么、受什么限制写清楚。
	_novice_hint = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.GOLD.lightened(0.15))
	_novice_hint.name = "NoviceHint"
	_novice_hint.clip_text = true
	_novice_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_novice_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_novice_hint.visible = false
	box.add_child(_novice_hint)

	## 技能说明不再铺在按钮下面：要看技能点左侧牌位旁的「?」，整段说明都在那里。
	_skill_info_label = null

	_response_box = VBoxContainer.new()
	_response_box.add_theme_constant_override("separation", 6)
	box.add_child(_response_box)

	var clip := Control.new()
	clip.custom_minimum_size = Vector2(0, GameTheme.CARD_H + 16)
	clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(clip)

	_hand_box = Control.new()
	_hand_box.name = "HandBox"
	_hand_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hand_box.resized.connect(_layout_hand)
	clip.add_child(_hand_box)
	return panel


func _build_log_panel() -> Control:
	## 常驻右下的一小块：半透明、固定大小、内部滚动，贴着桌面而不是把桌面挤窄。
	var panel := GameTheme.make_panel(Color("#0b111cd8"), 8)
	panel.custom_minimum_size = Vector2(336, 224)

	var box := VBoxContainer.new()
	panel.add_child(box)
	box.add_child(GameTheme.label("游戏日志", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD))

	_log_view = RichTextLabel.new()
	_log_view.bbcode_enabled = true
	_log_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_view.scroll_following = true
	_log_view.add_theme_font_size_override("normal_font_size", GameTheme.FONT_SIZE_SMALL)
	box.add_child(_log_view)
	box.add_child(_build_chat_block())
	return panel


## 牌桌公屏：说话不用退出对局回大厅。联机才有意义，单机那块直接收掉——
## 机器人不会接话，留个空输入框只会让人以为能打字聊天。
func _build_chat_block() -> Control:
	_chat_box = VBoxContainer.new()
	_chat_box.name = "ChatBox"
	_chat_box.add_theme_constant_override("separation", 4)
	_chat_box.custom_minimum_size = Vector2(0, 150)
	_chat_box.visible = online_mode
	_chat_box.add_child(GameTheme.label("房间聊天", GameTheme.FONT_SIZE_BODY, GameTheme.GOLD))

	_chat_view = RichTextLabel.new()
	_chat_view.bbcode_enabled = true
	_chat_view.scroll_following = true
	_chat_view.custom_minimum_size = Vector2(0, 92)
	_chat_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_view.add_theme_font_size_override("normal_font_size", GameTheme.FONT_SIZE_SMALL)
	_chat_box.add_child(_chat_view)

	_chat_edit = GameTheme.make_input("说点什么，回车发送", "")
	_chat_edit.max_length = 120
	_chat_edit.text_submitted.connect(_on_chat_submitted)
	_chat_box.add_child(_chat_edit)
	return _chat_box


func _on_chat_submitted(raw: String) -> void:
	var text := raw.strip_edges()
	_chat_edit.text = ""
	if text == "":
		return
	if Net == null or not Net.is_connected:
		_show_toast("还没连上服务器，消息发不出去")
		return
	Sfx.play("click")
	Net.send({"type": "chat", "text": text})


## 名字上色、正文原样。自己说的话也走这条路径：服务器把消息原样广播回来，
## 本地再回显一次就会重复一行。
func _append_chat(msg: Dictionary) -> void:
	if _chat_view == null:
		return
	_chat_view.push_color(GameTheme.GOLD)
	_chat_view.add_text("%s：" % String(msg.get("name", "有人")))
	_chat_view.pop()
	_chat_view.add_text(String(msg.get("text", "")) + "\n")


func _fill_chat(lines: Array) -> void:
	if _chat_view == null:
		return
	_chat_view.clear()
	for line in lines:
		if typeof(line) == TYPE_DICTIONARY:
			_append_chat(line as Dictionary)


# ---------------------------------------------------------------------------
# 刷新
# ---------------------------------------------------------------------------

func _refresh() -> void:
	if engine == null:
		return
	var state: Dictionary = engine.get_game_state(player_id)
	if state.is_empty():
		return

	# 旧手牌还在树上，此时能取到选中牌真实的扇形位置。
	_judge_zone.sync(engine, _deck_pile)
	if engine.is_judging():
		_clear_card_info()
		_bot_timer.stop()
	_fx_dir.sync_plays(engine.recent_plays)
	_update_top_bar(state)
	## 待结算牌挂在中央；要在日志特效之前同步，TableFx 才知道哪些牌不用立刻飞弃牌堆。
	_sync_pending_cards(state)
	## 行动者一确定就把高光和桌布颜色一起定下来：整回合（判定/出牌/弃牌）都算我的，
	## 不只出牌那一段，否则颜色会在阶段切换时一闪一闪。
	var playing := int(state.get("phase", 0)) == GameEngine.GamePhase.PLAYING
	var cur := String(state.get("current_player_id", ""))
	_set_turn_focus(cur if playing else "", playing and cur == player_id)
	_update_status_line(state)
	_update_novice_hint(state)
	_update_players(state)
	_update_own_hero(state)
	_update_skill_line()
	_update_qin_chip()
	_update_lin_button()
	## 座位牌要在日志特效之前排好：飞牌、脉冲这些锚点现在就指着桌上的牌子。
	_update_seat_badges(state)
	_refresh_takeover(state)
	_update_hand(state)
	_update_log(state)
	_record_replay_step(state)
	_update_response_panel(state)
	_update_play_zone(state)
	## 放在最后：座位行这时已经重建完，框才量得准。
	_paint_target_marks(state)
	_update_pause_overlay()
	_sync_scene_music(state)

	if int(state.get("phase", 0)) == GameEngine.GamePhase.FINISHED:
		_show_victory(state)


## 牌桌打进绝境时换那首绝境歌，循环到这一局打完。
## 口径在引擎那边（某条阵营线只剩一个活人，或场上只剩两个活人单挑），
## 而且是全桌同一个布尔值——活着的那位、已经阵亡那一格、观战席一起听到。
## 这里只看引擎随状态包送来的布尔：单机是本地引擎算的，联机是宿主算的。
func _sync_scene_music(state: Dictionary) -> void:
	## 对局中的音乐分三档：常规战斗曲、一挑一的《雨爱》、己方只剩自己时的翻盘曲。
	## 雨爱是「全场的歌」——桌上一打一就放，不管玩家站哪边；
	## underground 是「私人的歌」——只有自己这条线只剩自己时才响。
	var cue := String(state.get("music_cue", ""))
	match cue:
		"rain":
			Music.play_track("rain")
		"underground":
			Music.play_track("underground")
		_:
			if Music.current() in ["rain", "underground", "last_stand"]:
				Music.play_track("battle")


func _update_top_bar(state: Dictionary) -> void:
	var turn := int(state.get("turn_number", 0))
	var current := String(state.get("current_player_id", ""))
	var current_name := _name_of(state, current)
	var phase_name := String(state.get("turn_phase_name", ""))
	## 顶栏把 2V2 的两档分开写：明牌/谜底打的是完全不同的牌，
	## 只标一个 [2V2] 的话，玩家分不清自己这局该不该猜对面主公是谁。
	var mode_tag := ("[2V2 %s] " % ("明牌" if bool(state.get("team_open", false)) else "谜底")) \
			if bool(state.get("team_mode", false)) \
			else ("[大乱斗] " if bool(state.get("brawl_mode", false)) else "")

	var zh_phase := String({"START": "准备阶段", "JUDGE": "判定阶段", "PLAY": "出牌阶段",
			"DISCARD": "弃牌阶段", "END": "结束阶段"}.get(phase_name, phase_name))
	## 当前是谁放到右边状态条里说；顶栏只留「第几回合 · 什么阶段」。
	_turn_label.text = "%s第 %d 回合 · %s" % [mode_tag, turn, zh_phase]
	var deck_n := int(state.get("deck_count", 0))
	var disc_n := _discard_count(state)
	if _deck_label != null:
		_deck_label.text = "牌堆 %d | 弃牌 %d" % [deck_n, disc_n]

	## 顶栏是数字，桌角是牌摞：牌摞会滚动计数并轻弹一下，
	## 玩家不必盯着文字看也知道牌从哪来、往哪去。
	if _deck_pile != null:
		_deck_pile.set_count(deck_n)
	if _discard_pile != null:
		_discard_pile.set_count(disc_n)
		## 本地引擎给完整牌堆，面上那张以它为准；联机只下发数量，
		## 面上那张改由落牌事件填（_on_card_landed），这里不去盖掉。
		if not online_mode:
			_discard_pile.set_top(_top_discard_card(state))

	var play_turn := _is_my_play_turn(state)
	var me_p = engine.get_player(player_id) if engine != null else null
	var skill_blocked := play_turn and me_p != null and bool(me_p.no_skills)
	_end_turn_btn.disabled = not play_turn or _has_blocking_pending(state)

	for s in _skill_buttons:
		var sk_btn := _skill_buttons[s] as Button
		sk_btn.disabled = not play_turn or _has_blocking_pending(state) or skill_blocked
		sk_btn.tooltip_text = "本回合不能使用技能（音游判定：黑桃）" if skill_blocked else ""
	if _shen_btn != null:
		_shen_btn.disabled = skill_blocked or engine._pending_type() == "await_competition"
	if _lin_btn != null:
		_lin_btn.disabled = skill_blocked

	if _zhangba_btn != null:
		## 观战席没有座位，get_player 拿不到人，zhangba_ready 直接判 false。
		_zhangba_btn.visible = engine.zhangba_ready(engine.get_player(player_id))


## 本地引擎给出弃牌堆数组，服务器只给数量。
## 已进弃牌堆但还挂在桌面中央等结算的牌先不算进数字，结算后才飞回去。
func _discard_count(state: Dictionary) -> int:
	var held := _held_discard_ids(state)
	if state.has("discard_count"):
		return maxi(0, int(state.get("discard_count")) - held.size())
	var pile := _as_array(state.get("discard_pile"))
	var count := pile.size()
	for card in pile:
		if held.has(int(card.get("card_id", -1))):
			count -= 1
	return count


func _held_discard_ids(state: Dictionary) -> Dictionary:
	var held := {}
	if not online_mode:
		held = _fx_dir.in_flight.duplicate()
	for raw in _as_array(state.get("resolving_cards")):
		if typeof(raw) != TYPE_DICTIONARY or not bool(raw.get("to_discard", true)):
			continue
		var cid := int(raw.get("card", {}).get("card_id", -1))
		if not _fx_dir.is_active_card(raw) or _fx_dir.in_flight.has(cid):
			held[cid] = true
	return held


## 已飞完的主动牌可以落堆，即使响应尚未结束。
func _top_discard_card(state: Dictionary) -> Dictionary:
	var pile := _as_array(state.get("discard_pile"))
	var held_ids := _held_discard_ids(state)
	for i in range(pile.size() - 1, -1, -1):
		var card := pile[i] as Dictionary
		if card == null:
			continue
		if held_ids.has(int(card.get("card_id", -1))):
			continue
		return card
	return {}


func _pending_width() -> float:
	return clampf(_table_area.size.x * 0.15, float(CardView.W), 260.0)


## 其余待结算牌放在出牌区右侧，结算后飞回左下角的弃牌堆。
func _sync_pending_cards(state: Dictionary) -> void:
	if _fx == null:
		return
	var records: Array = _fx_dir.pending_without_plays(_as_array(state.get("resolving_cards")))
	var center: Vector2 = _fx_dir._table_center()
	var width := _pending_width()
	center.x += PLAY_ZONE_SIZE.x / 2 + 24 + width / 2
	var dst: Vector2 = center
	if _discard_pile != null:
		dst = _fx_dir._pile_center(_discard_pile)
	_fx.sync_pending(records, center, width, dst, _fx_dir._on_pile_landed)


## 顶部提示行：把“现在该做什么”说清楚，避免玩家靠猜。
func _update_status_line(state: Dictionary) -> void:
	if _status_label == null:
		return
	if _net_down:
		_status_label.text = "⚠ 已断开服务器（%s），正在自动重连…" % _net_note
		return
	if engine.is_judging():
		_status_label.text = "%s 正在判定【%s】" % [_name_of(state, engine.current_player_id),
				str(engine.pending_action.get("trick_name", ""))]
		return
	if _skill_aim != "":
		if _skill_aim == GameEngine.ZHANGBA:
			## 蛇矛吃两张牌：没点齐就催他继续点牌，点齐了才催他点人。
			var picked := pending_target_card_ids.size()
			_status_label.text = "【丈八蛇矛】已选 %d/2 张 · %s" % [
					picked, "点击目标出【肘】" if picked >= 2 else "继续点击手牌"]
		elif _skill_aim == "反间":
			_status_label.text = "【反间】交出的牌随机抽 · 点击一名其他角色"
		elif _skill_aim in engine._competition.KINDS:
			_status_label.text = "移除【%s】记录，点击一名其他角色使用" % _skill_aim
		elif _skill_aim == "肘击":
			_status_label.text = "【肘击】点击一名攻击范围内的其他角色"
		else:
			_status_label.text = "【%s】已选 %d 张，点击玩家送出" % [
					_skill_aim, pending_target_card_ids.size()]
		return
	if selected_card_id >= 0:
		var card := _find_card(selected_card_id)
		if not card.is_empty():
			if _zone_card(card):
				_status_label.text = "已选【%s】· 点击出牌区" % String(card.get("name", ""))
			else:
				var borrow_step1 := GameEngine.card_tag(card) == "borrow_sword" and _borrow_holder == ""
				var hint := "点击武器持有者" if borrow_step1 else "点击目标玩家"
				_status_label.text = "已选【%s】· %s" % [String(card.get("name", "")), hint]
			return
		_status_label.text = ""
		return
	var pa: Dictionary = state.get("pending_action", {})
	if not pa.is_empty() and String(pa.get("type", "")) != "await_play" \
			and _pending_waits_for_me(pa):
		_status_label.text = "等待你的响应"
		return
	var cur := String(state.get("current_player_id", ""))
	if cur == player_id:
		var my: GameEngine.PlayerState = engine.players.get(player_id)
		if my != null and not _is_my_play_turn(state):
			_status_label.text = "弃牌阶段：手牌需 ≤ %d" % my.hand_limit()
		elif my != null:
			var flags := ""
			if bool(my.no_draw):
				flags += " · 本回合不能摸牌"
			if bool(my.no_skills):
				flags += " · 本回合不能使用技能"
			_status_label.text = "出牌阶段（本回合已出肘 %d）%s" % [my.attack_used, flags]
		else:
			_status_label.text = "轮到你行动"
	else:
		_status_label.text = "等待 %s 行动" % _display_name(cur)


## 新手模式提示：打开后把当前阶段该做什么、受什么限制写全。
func _update_novice_hint(state: Dictionary) -> void:
	if _novice_hint == null:
		return
	var on := bool(Settings.novice_mode)
	_novice_hint.visible = on
	if on:
		_novice_hint.text = _novice_tip_text(state)


func _novice_tip_text(state: Dictionary) -> String:
	var phase := String(state.get("turn_phase_name", ""))
	var base := {
		"START": "准备阶段：本回合即将开始，接着进入判定与摸牌。",
		"JUDGE": "判定阶段：先结算判定区里的【音游】等延时牌。",
		"PLAY": "出牌阶段：先点手牌，再点目标；打出【肘】后会有响应窗口。",
		"DISCARD": "弃牌阶段：手牌数量要弃到体力上限以内。",
		"END": "结束阶段：结算结束阶段效果，然后轮到下一位。",
	}
	var tips: Array[String] = [String(base.get(phase, phase))]
	var cur := String(state.get("current_player_id", ""))
	if cur == player_id and engine != null:
		var my = engine.get_player(player_id)
		if my != null:
			if phase == "PLAY":
				tips.append("技能按钮在右下，技能说明看牌位旁的「?」。")
			if bool(my.no_draw):
				tips.append("【音游】影响：本回合不能摸牌。")
			if bool(my.no_skills):
				tips.append("【音游】影响：本回合不能使用技能。")
			if phase == "DISCARD":
				tips.append("当前手牌 %d，需弃到 %d。" % [my.hand_cards.size(), my.hand_limit()])
	elif phase == "PLAY":
		tips.append("现在轮到 %s 行动；需要你响应时，屏幕中央会出现提示按钮。" % _name_of(state, cur))
	return "新手提示：" + " ".join(tips)


func _update_players(state: Dictionary) -> void:
	var list := _player_rows.get("list") as VBoxContainer
	var seen := {}
	for info in (state.get("players") as Array):
		var pid := String(info["player_id"])
		seen[pid] = true
		## 本人不占座位行：头顶那块武将牌位就是我的座位，装备、手牌、判定都写在上面。
		## 少一行等于省出一整格行高，五个座位才挤得进 720 的窗口。
		## 注册进 _player_rows 是为了让飞牌、脉冲、瞄准这些特效照样能找到「我」。
		if pid == player_id:
			_player_rows[player_id] = _own_hero_box
			continue
		## 左侧只留自己：别人的信息在桌面的座位牌上，不再另起一行名册。
		if list == null:
			continue
		var row: PanelContainer = _player_rows.get(pid)
		if row == null:
			row = _make_player_row(pid)
			_player_rows[pid] = row
			list.add_child(row)
		_fill_player_row(row, info, state)

	# 清理已不存在的行（重开局人数变化）
	for key in _player_rows.keys():
		if key == "list" or key == player_id or seen.has(key):
			continue
		(_player_rows[key] as Control).queue_free()
		_player_rows.erase(key)


func _make_player_row(pid: String) -> PanelContainer:
	var row := GameTheme.make_panel(GameTheme.PANEL, 6)
	row.name = "Row_" + pid
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.gui_input.connect(_on_player_row_clicked.bind(pid))

	## 行内留白收一收：宽度让给牌位后面的文字列，高度让给装备栏，
	## 五个座位全塞在一张不用滚动的玩家栏里。
	var sb := row.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.content_margin_left = 9
		sb.content_margin_right = 9
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
	return row


## 桌面那一圈座位牌：谁在哪个方位、还剩几点体力、手里几张牌，抬头就能读。
## 左侧名册是逐人详情，这一圈给的是全局视野；特效锚点也一并挪到桌上，
## 飞牌和伤害数字从此长在座位本身，而不是名册里那一行字。
func _update_seat_badges(state: Dictionary) -> void:
	if _table_area == null:
		return
	var seen := {}
	for raw in (state.get("players") as Array):
		var info := raw as Dictionary
		var pid := String(info.get("player_id", ""))
		seen[pid] = true
		var badge := _seat_badges.get(pid) as SeatBadge
		if badge == null:
			badge = SeatBadge.new()
			badge.name = "Seat_" + pid
			badge.pressed_seat.connect(_on_seat_badge_pressed)
			badge.info_pressed.connect(_on_seat_info)
			_seat_badges[pid] = badge
			_table_area.add_child(badge)
		badge.setup(info, _seat_relation(pid), _distance_text(state, pid))
		badge.tooltip_text = _seat_tooltip(info, state)
		## 本人装备已在左侧人物栏显示，其他座位保留装备条。
		if pid != player_id:
			_upsert_strip(_seat_equip, pid, "Equip_" + pid,
					_equipped_cards(info), "装备", "装备")
		_upsert_strip(_seat_judge, pid, "Judge_" + pid,
				_as_array(info.get("judge_area", [])), "锦囊", "判定")

	## 重开局人数变少时把多余的牌子收掉，不然旧座位会一直杵在桌上。
	for key in _seat_badges.keys():
		if seen.has(key):
			continue
		(_seat_badges[key] as SeatBadge).queue_free()
		_seat_badges.erase(key)
	for strips in [_seat_equip, _seat_judge]:
		for key2 in strips.keys():
			if seen.has(key2) and not (key2 == player_id and is_same(strips, _seat_equip)):
				continue
			(strips[key2] as Control).queue_free()
			strips.erase(key2)
	_layout_seat_badges()


## 外侧装备 / 内侧判定共用的一种小条：没有就摆一条写着用途的空槽，
## 免得玩家以为这块地方漏画了。
func _upsert_strip(store: Dictionary, pid: String, node_name: String,
		cards: Array, kind: String, caption: String) -> void:
	if _table_area == null:
		return
	var strip := store.get(pid) as MiniStrip
	if strip == null:
		strip = MiniStrip.new()
		strip.name = node_name
		strip.mouse_filter = Control.MOUSE_FILTER_PASS
		store[pid] = strip
		_table_area.add_child(strip)
	strip.in_flight = _fx_dir.in_flight
	strip.setup(cards, kind, caption)


## 状态包里那一格装备（槽位 → 牌）摊成按槽位排序的牌面列表。
func _equipped_cards(info: Dictionary) -> Array:
	var out: Array = []
	var equip: Dictionary = info.get("equipment", {})
	for slot in GameEngine.EQUIP_SLOTS:
		var card: Dictionary = equip.get(slot, {})
		if not card.is_empty():
			out.append(card)
	return out


func _on_seat_badge_pressed(pid: String, event: InputEvent) -> void:
	_on_player_row_clicked(event, pid)


func _on_seat_info(pid: String) -> void:
	var p = engine.players.get(pid) if engine != null else null
	if p == null:
		return
	_show_hero_intro(String(p.hero_name))


## 武将介绍浮层：和主菜单「角色图鉴」同一份数据，牌桌上看当前谁是什么技能。
func _show_hero_intro(hero: String) -> void:
	if hero == "":
		return
	var overlay := ColorRect.new()
	overlay.name = "HeroIntroOverlay"
	overlay.color = Color(0.02, 0.02, 0.05, 0.74)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var panel := GameTheme.make_panel(GameTheme.CARD_BG, 10)
	panel.custom_minimum_size = Vector2(460, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(GameTheme.label("武将介绍", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD))

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	box.add_child(top)
	var portrait := HeroPortrait.try_make(hero, 96, 120, 0.35)
	if portrait != null:
		top.add_child(portrait)
	var meta := VBoxContainer.new()
	meta.add_theme_constant_override("separation", 4)
	meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(meta)
	meta.add_child(GameTheme.label(hero, GameTheme.FONT_SIZE_BODY, GameTheme.GOLD))
	var hp := int(HeroData.get_hero(hero).get("hp", 4))
	var kingdom := String(HeroData.get_hero(hero).get("kingdom", ""))
	var hp_text := "体力 %d" % hp
	if hp_text != "":
		pass
	meta.add_child(GameTheme.label("%s · 体力 %d" % [kingdom, hp],
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM))

	for s in HeroData.skills(hero):
		var skill: Dictionary = s
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		var kind := "锁定技" if bool(skill.get("is_passive", false)) else "主动技"
		var name_lbl := GameTheme.label("【%s】%s" % [String(skill.get("name", "")), kind],
				GameTheme.FONT_SIZE_SMALL, GameTheme.GOLD)
		name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(name_lbl)
		var desc := GameTheme.label(String(skill.get("description", "")),
				GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(desc)
		box.add_child(row)

	var close := GameTheme.make_table_button("关闭", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL, 10)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(func(): overlay.queue_free())
	box.add_child(close)


## 方位称呼按回合顺序算：下家、上家，隔了别人的统称对家。
## 阵亡座位仍留在 seat_order 里，所以人死了牌子也不会跟着跳位。
func _seat_relation(pid: String) -> String:
	var n := engine.seat_order.size()
	if pid == player_id or n < 2:
		return ""
	var step := _seat_after_me(pid)
	if step < 0:
		return ""
	if step == 1:
		return "下家"
	if step == n - 1:
		return "上家"
	return "对家"


func _seat_after_me(pid: String) -> int:
	var seats: Array = engine.seat_order
	var mine := seats.find(player_id)
	var idx := seats.find(pid)
	if mine < 0 or idx < 0:
		return -1
	return (idx - mine + seats.size()) % seats.size()


func _by_seat_after_me(a, b) -> bool:
	return _seat_after_me(str(a)) < _seat_after_me(str(b))


## 沿桌布椭圆排开：真人钉在下沿正中，其余从右手边顺时针绕到左手边，
## 于是「下家永远在我右边、上家在左边」，不用念名字也知道行动往下走到哪。
## 座位越多牌子越窄：一周弧长塞不下就会互相压住，宁可让名字早一步出省略号。
func _layout_seat_badges() -> void:
	if _table_area == null or _seat_badges.is_empty():
		return
	var area := _table_area.size
	if area.x < 160.0 or area.y < 140.0:
		return
	var n := _seat_badges.size()
	var bw := clampf(area.x * PI * 0.36 / float(maxi(1, n)), 84.0, SeatBadge.WIDE.x)
	## 高度恒等于牌面自己那三行字：八人局也不缩，缩了「手 5」就被切掉半截。
	var bh := SeatBadge.WIDE.y
	## 环整体下移一点：顶栏是浮层，最上面那排座位牌别顶到它。
	var center := area / 2.0 + Vector2(0, 16)
	## 环要贴着桌布边走：0.42/0.40 那一档八人局一圈量下来每家只有 76 宽，
	## 体力行的「4/4」正被切在半道上。横竖各多让几个百分点，牌宽回到 100 上下，
	## 收紧珠加数字就都塞得下了，代价只是桌子中间少一圈空地——那块本来也只放展示牌。
	var rx := area.x * 0.48 - bw * 0.5
	var ry := area.y * 0.60 - bh * 0.5
	## 但也不能大过桌布：牌子一贴边就会被 _place_badge 往里推进桌布，
	## 被推进来的那几家跟邻座挤成同一排，而下面收牌宽量的是理想间距，那种叠法量不到。
	rx = minf(rx, (area.x - bw) * 0.5 - 2.0 - STRIP_ROOM)
	ry = minf(ry, (area.y - bh) * 0.5 - 2.0 - STRIP_ROOM)

	var others: Array[String] = []
	for key in _seat_badges.keys():
		if str(key) != player_id:
			others.append(str(key))
	others.sort_custom(_by_seat_after_me)

	var k := others.size()
	var thetas := _arc_thetas(k, rx, ry)
	var spots: Array[Vector2] = []
	for i in k:
		spots.append(center + _arc_pos(thetas[i], rx, ry))

	## 邻座能不能各摆一张宽牌：竖着已经错开一个牌高就怎么宽都不叠，
	## 只横向排开的那几对（顶上那一弧）按横向间距收，收到 76 为止。
	if k > 1:
		for i in range(1, k):
			var d := spots[i] - spots[i - 1]
			if absf(d.y) < bh:
				bw = minf(bw, absf(d.x) - 4.0)
		bw = maxf(bw, 76.0)

	## 自己那块牌位不压在桌面下沿了：手牌条是浮层、挡住了它。
	## 改成骑在手牌条正上方，血珠和手牌数随时看得见。
	var hand_h := maxf(_hand_panel.size.y, 140.0) if _hand_panel != null else 140.0
	var own_y := area.y - hand_h - bh * 0.5 - 10.0
	_place_badge(player_id, Vector2(center.x, own_y), bw, bh)
	## 我方状态只看左侧大牌位：桌面那块小牌留在下沿只会和手牌挤，藏掉。
	var mine_badge := _seat_badges.get(player_id) as SeatBadge
	if mine_badge != null:
		mine_badge.visible = false
	for i in k:
		_place_badge(others[i], spots[i], bw, bh)
	_settle_badge_overlaps(center)
	_layout_strips(center, bw, bh)


## 摆完再揉一遍：两只牌哪怕只压到一个角，也把更靠边的那只往外挪开；
## 一圈挤在一起时宁可让整圈略微散开，也不要两块牌叠着读不出字。
func _settle_badge_overlaps(center: Vector2) -> void:
	if _table_area == null:
		return
	var pid_list: Array = []
	for key in _seat_badges.keys():
		if str(key) == player_id:
			continue
		var b := _seat_badges[key] as SeatBadge
		if b != null and b.visible and b.size.x > 1.0:
			pid_list.append(key)
	if pid_list.size() < 2:
		return
	var area := _table_area.size
	for _pass in 4:
		var moved := false
		for i in pid_list.size():
			var a := _seat_badges[pid_list[i]] as SeatBadge
			for j in range(i + 1, pid_list.size()):
				var b := _seat_badges[pid_list[j]] as SeatBadge
				var ra := Rect2(a.position, a.size).grow(2.0)
				var rb := Rect2(b.position, b.size).grow(2.0)
				if not ra.intersects(rb):
					continue
				## 谁更靠边谁先让：往外推开半个牌宽 + 一点缝。
				var dir := 1.0 if a.position.x >= center.x else -1.0
				var dx := minf(a.size.x, b.size.x) * 0.5 + 6.0
				a.position.x = clampf(a.position.x + dir * dx, 8.0,
						area.x - a.size.x - 8.0)
				b.position.x = clampf(b.position.x - dir * dx, 8.0,
						area.x - b.size.x - 8.0)
				moved = true
		if not moved:
			break


## 座位外侧/内侧那两条小牌带占的径向空间：环要往里收这么多，
## 不然最外圈的装备条会被 _place_strip 推进座位牌里。
const STRIP_ROOM := 26.0
const STRIP_GAP := 4.0


## 本人牌位由容器决定最终尺寸，头像、技能或名册改变布局时重新对齐。
func _layout_own_judge() -> void:
	var judge := _seat_judge.get(player_id) as MiniStrip
	if judge == null or _own_hero_box == null:
		return
	var plaque := _own_hero_box.get_global_rect()
	judge.global_position = Vector2(plaque.end.x + JUDGE_GAP, plaque.get_center().y - judge.size.y / 2)


## 其他座位的装备和判定区仍按原来的内外侧排列。
## 装备在远离桌面中心的一侧，判定区在靠近中心的一侧：同一条半径上分两侧，
## 谁的牌带压着谁的座位就说不清了，所以按座位到中心的方位推出去。
func _layout_strips(table_center: Vector2, bw: float, bh: float) -> void:
	for key in _seat_badges.keys():
		var pid := str(key)
		var badge := _seat_badges[key] as SeatBadge
		if badge == null:
			continue
		if pid == player_id:
			_layout_own_judge()
			continue
		var at := badge.position + Vector2(bw, bh) / 2.0
		var d := at - table_center
		var dir := Vector2(0.0, 1.0) if d.length() < 1.0 else d.normalized()
		_place_strip(_seat_equip.get(pid), at, dir, bw, bh, true)
		_place_strip(_seat_judge.get(pid), at, dir, bw, bh, false)


## outward = 装备（往外推），false = 判定区（往桌面中心收）。
func _place_strip(strip: MiniStrip, at: Vector2, dir: Vector2,
		bw: float, bh: float, outward: bool) -> void:
	if strip == null:
		return
	## 座位牌和牌带都是矩形，沿这个方向的半宽各按 x/y 分量占多少来估，
	## 斜着那几家才不会把牌带压在牌面上。
	var edge := (absf(dir.x) * bw + absf(dir.y) * bh) * 0.5
	var span := (absf(dir.x) * strip.size.x + absf(dir.y) * strip.size.y) * 0.5
	var step := edge + STRIP_GAP + span
	var mid := at + dir * (step if outward else -step)
	var pos := mid - strip.size / 2.0
	pos.x = clampf(pos.x, 2.0, _table_area.size.x - strip.size.x - 2.0)
	pos.y = clampf(pos.y, 2.0, _table_area.size.y - strip.size.y - 2.0)
	strip.position = pos


## 扁桌布上直接套圆环会「两头挤、顶上空」：同一个角度增量在两端几乎只竖着挪一点点，
## 邻座的横向间距被压到 80 以下，牌宽跟着一起塌。换成超椭圆（指数 4）把两端往上提、
## 顶上那一段摊平，八人局也能保住 100 宽。指数 2 就是普通椭圆。
const ARC_POWER := 4.0


## 环上一点（相对桌面中心，y 轴向上为正 → 屏幕坐标取负）。
func _arc_pos(theta: float, rx: float, ry: float) -> Vector2:
	var c := cos(theta)
	var s := sin(theta)
	var e := 2.0 / ARC_POWER
	return Vector2(rx * signf(c) * pow(absf(c), e), -ry * signf(s) * pow(absf(s), e))


## 上半圈按弧长均分，返回 k 个参数角（0 = 我右手边，PI = 左手边）。
## 按角度等分会把牌子堆在左右两端、顶上白留一大片空：桌子是扁的，
## 同一个 dθ 在顶部横着挪得远、在两端只竖着挪一点点。改成量着弧长分，
## 邻座之间的桌面距离才真的处处相等，六人局往上加到八人也不会挤成一坨。
## 两头各让出一格，避免第一家的牌子压到我这张上。
func _arc_thetas(k: int, rx: float, ry: float) -> Array[float]:
	var out: Array[float] = []
	if k <= 0:
		return out
	const SAMPLES := 96
	var step := PI / float(SAMPLES)
	var cum := PackedFloat64Array()
	cum.resize(SAMPLES + 1)
	cum[0] = 0.0
	for i in SAMPLES:
		var a := _arc_pos(step * float(i), rx, ry)
		var b := _arc_pos(step * float(i) + step, rx, ry)
		cum[i + 1] = cum[i] + a.distance_to(b)
	var total := maxf(cum[SAMPLES], 0.001)
	for i in k:
		var want := total * float(i + 1) / float(k + 1)
		var lo := 0
		var hi := SAMPLES
		while hi - lo > 1:
			var mid := (lo + hi) >> 1
			if cum[mid] < want:
				lo = mid
			else:
				hi = mid
		var seg := cum[hi] - cum[lo]
		var f := 0.0 if seg <= 0.000001 else (want - cum[lo]) / seg
		out.append(step * (float(lo) + f))
	return out


func _place_badge(pid: String, at: Vector2, bw: float, bh: float) -> void:
	var badge := _seat_badges.get(pid) as SeatBadge
	if badge == null:
		return
	## 尺寸先钉死再定位：牌子跟着名字长，一圈的位置就全歪了。
	badge.fit(bw, bh)
	var pos := at - Vector2(bw, bh) / 2.0
	## 左上那块「自己」的牌位是浮层，人数一多会和左家撞上：
	## 先往上让，让不出去再往右挪，保证这张牌不会被整块吃掉。
	if pid != player_id and _own_hero_box != null and _own_hero_box.is_visible_in_tree():
		## 排版还没轮到牌位时它的 size 是 0，rect 判不出碰撞，左家就会被压住。
		## 这时候按「牌位大概多高」估一块，宁可多让一寸，也别让状态牌被吃掉。
		var mine_size := _own_hero_box.size
		if mine_size.y < 60.0:
			mine_size = Vector2(maxf(mine_size.x, 238.0), 420.0)
		var mine := Rect2(_own_hero_box.global_position - _table_area.global_position,
				mine_size)
		var rect := Rect2(pos, Vector2(bw, bh))
		if mine.intersects(rect):
			## 让位顺序：先往上，看到别的座位牌就再往右，两边都塞不下就维持原位。
			var up := mine.position.y - bh - 4.0
			if up >= 2.0 and not _rect_hits_badge(Rect2(Vector2(pos.x, up), Vector2(bw, bh)), pid):
				pos.y = up
				rect = Rect2(pos, Vector2(bw, bh))
			if mine.intersects(rect):
				var right := mine.position.x + mine.size.x + 4.0
				if not _rect_hits_badge(Rect2(Vector2(right, pos.y), Vector2(bw, bh)), pid):
					pos.x = right
	## 压出界的那一截会被 TableArea 裁掉，宁可整块往里收进桌布。
	pos.x = clampf(pos.x, 2.0, _table_area.size.x - bw - 2.0)
	pos.y = clampf(pos.y, 2.0, _table_area.size.y - bh - 2.0)
	badge.position = pos
	badge.size = Vector2(bw, bh)


## 这块矩形会不会压到别的座位牌（自己不算）。布局挪位时用来判断「让到这儿行不行」。
func _rect_hits_badge(rect: Rect2, except_pid: String) -> bool:
	for key in _seat_badges.keys():
		if str(key) == except_pid:
			continue
		var b := _seat_badges[key] as SeatBadge
		if b == null or b.size.x <= 1.0:
			continue
		if Rect2(b.position, b.size).grow(2.0).intersects(rect):
			return true
	return false


func _fill_player_row(row: PanelContainer, info: Dictionary, state: Dictionary) -> void:
	# 同步重建：先摘除旧节点，避免 queue_free 的延迟导致同一帧内重复计数。
	GameTheme.clear_children_sync(row)

	var pid := String(info["player_id"])
	var is_current := bool(info.get("is_current", false))
	var is_alive := bool(info.get("is_alive", true))
	var hero_name := String(info.get("hero_name", ""))
	var role := String(info.get("role", ""))

	var box := VBoxContainer.new()
	box.name = "RowBox"
	box.add_theme_constant_override("separation", 2)
	row.add_child(box)
	row.tooltip_text = _seat_tooltip(info, state)

	var outer := HBoxContainer.new()
	outer.name = "TopRow"
	outer.add_theme_constant_override("separation", 6)
	box.add_child(outer)

	## 牌位左列：立绘在上、技能角标往下排。这两样每个座位都要有，
	## 竖着排只撑左列高度，右侧文字列不必为它们各多出一行。
	var plaque := VBoxContainer.new()
	plaque.name = "HeroPlaque"
	plaque.add_theme_constant_override("separation", 2)
	plaque.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	plaque.add_child(_hero_slot(hero_name))
	outer.add_child(plaque)

	var fresh := VBoxContainer.new()
	fresh.add_theme_constant_override("separation", 1)
	fresh.name = "Box"
	fresh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_child(fresh)

	var hp := int(info.get("hp", 0))
	var max_hp := int(info.get("max_hp", 1))
	var pname := String(info.get("name", ""))

	## 名册一行只有 116px 左右：带阵营前缀的「神·薛祺畅」会换行，
	## 这里只留名字本体（神/星/友 属于图鉴分类，牌位上不必反复念）。
	var shown_hero := hero_name.get_slice("·", 1) if hero_name.contains("·") else hero_name
	var title := "%s %s" % [pname, ("·" + shown_hero) if shown_hero != "" else ""]
	var title_lbl := GameTheme.label(title, GameTheme.FONT_SIZE_BODY,
			GameTheme.GOLD if is_current else GameTheme.TEXT)
	## 行宽不够时用省略号收尾，别折成两行把整行撑高。
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	title_lbl.clip_text = true
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	## 进了 HBox 就得自己声明占满剩余宽度：色块只有几十字像素，
	## 不给 EXPAND_FILL 的话标签会被压成 1px，名字竖着一行一个字。
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	## 队色块和身份牌都钉在名字前面：整行描边会和选中/回合高亮打架，
	## 小色块既一眼分得清敌我，又不额外占行高。
	var team := int(info.get("team", -1))
	var title_row := HBoxContainer.new()
	title_row.name = "TitleRow"
	title_row.add_theme_constant_override("separation", 5)
	if bool(state.get("team_mode", false)) and team >= 0:
		title_row.add_child(_team_chip(team))
	## 大乱斗没有身份（role 为空串）；联机多人身份局里别人的身份是 "??"，
	## 那种情况要摆个灰问号，不能和「这一局压根没身份」画成同一个样子。
	if role != "":
		title_row.add_child(_role_chip(role))
	title_row.add_child(title_lbl)
	## 名册里也能查对方武将介绍：按钮吃掉鼠标事件，不会误触「选他当目标」。
	if hero_name != "":
		var info_btn := Button.new()
		info_btn.name = "RowInfo"
		info_btn.text = "?"
		info_btn.flat = true
		info_btn.focus_mode = Control.FOCUS_NONE
		info_btn.add_theme_font_size_override("font_size", 13)
		info_btn.add_theme_color_override("font_color", GameTheme.ACCENT)
		info_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info_btn.tooltip_text = "查看 %s 的武将介绍" % hero_name
		GameTheme.attach_click_fx(info_btn)
		info_btn.pressed.connect(func(): _show_hero_intro(hero_name))
		title_row.add_child(info_btn)
	fresh.add_child(title_row)

	## 体力珠 + 一行数值：掉血是这局里最需要秒读的信息，数字排在珠子后面。
	var hp_row := HBoxContainer.new()
	hp_row.name = "HpRow"
	hp_row.add_theme_constant_override("separation", 6)
	var orbs := HpOrbs.new()
	orbs.name = "HpOrbs"
	orbs.setup(hp, max_hp, not is_alive, role == "主公")
	orbs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(orbs)
	var hp_lbl := GameTheme.label(_hp_text(hp, max_hp, is_alive, bool(info.get("is_dying", false))),
			GameTheme.FONT_SIZE_SMALL, _hp_color(hp, is_alive, bool(info.get("is_dying", false))))
	hp_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(hp_lbl)
	fresh.add_child(hp_row)

	if not is_alive:
		row.modulate.a = 0.45
		return

	## 手牌数 + 判定区里的延时锦囊，一行写完。座位行和本人牌位共用。
	var summary := _summary_text(info)
	var dist := _distance_text(state, pid)
	if dist != "":
		summary += " · " + dist
	var sum_lbl := _row_line(summary, GameTheme.ACCENT if dist.contains("可肘") else GameTheme.TEXT_DIM)
	sum_lbl.name = "SummaryRow"
	fresh.add_child(sum_lbl)

	for s in HeroData.skills(hero_name):
		plaque.add_child(_skill_chip(s as Dictionary))

	var bar := EquipSlots.new()
	bar.name = "EquipBar"
	bar.in_flight = _fx_dir.in_flight
	bar.setup(info.get("equipment", {}) as Dictionary, int(info.get("attack_range", 1)), info.get("disabled_slots", []))
	box.add_child(bar)


## 体力行的文案：阵亡和濒死都要写在脸上，不能只靠珠子颜色猜。
func _hp_text(hp: int, max_hp: int, alive: bool, dying: bool) -> String:
	if not alive:
		return "已阵亡"
	## 求大台北已经改成逐位询问，濒死标记必须让所有人看到（含联机）。
	return "%d/%d   ⚠ 濒死" % [hp, max_hp] if dying else "%d/%d" % [hp, max_hp]


func _hp_color(hp: int, alive: bool, dying: bool) -> Color:
	if not alive or dying or hp <= 1:
		return GameTheme.SUIT_RED
	return GameTheme.TEXT_DIM


func _row_line(text: String, color: Color) -> Label:
	var lbl := GameTheme.label(text, GameTheme.FONT_SIZE_SMALL, color)
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return lbl


## 座位行/牌位共用的那一行小字：手牌数和判定区挨在一起，
## 判定区单独占一行的话五个座位就把整张玩家栏顶出窗口了。
func _summary_text(info: Dictionary) -> String:
	var out := "手牌 %d / 上限 %d" % [int(info.get("hand_count", 0)), int(info.get("hand_limit", 1))]
	var judge: Array = info.get("judge_area", []) as Array
	if info.get("awakening_eligible",false):
		out += " · 已满足觉醒条件"
	if not judge.is_empty():
		var delayed := ""
		for c in judge:
			if delayed != "":
				delayed += "、"
			delayed += String((c as Dictionary).get("name", "?"))
		out += " · 判定 " + delayed
	return out


## 座位悬停说明：判定区里的延时锦囊在行里只剩个牌名，效果写在这里。
func _seat_tooltip(info: Dictionary, state: Dictionary) -> String:
	var out := "%s · %s　体力 %d/%d　手牌 %d" % [
			String(info.get("name", "")), String(info.get("hero_name", "")),
			int(info.get("hp", 0)), int(info.get("max_hp", 1)),
			int(info.get("hand_count", 0))]
	var role := String(info.get("role", ""))
	if role != "" and role != "??":
		out += "　身份：" + role
	elif role == "??":
		out += "　身份未公开"
	var dist := _distance_text(state, String(info.get("player_id", "")))
	if dist != "":
		out += "　" + dist
	for c in (info.get("judge_area", []) as Array):
		var jname := String((c as Dictionary).get("name", ""))
		out += "\n判定区【%s】%s" % [jname, CardData.desc_of(jname)]
	return out


## 牌位左列：有立绘用立绘，没有就用同尺寸的暗格 + 武将首字顶着，
## 保证每行的文字列起点一致。
func _hero_slot(hero_name: String) -> Control:
	var avatar := HeroPortrait.try_make(hero_name, 36, 48, 0.30)
	if avatar != null:
		avatar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		return avatar
	var slot := PanelContainer.new()
	slot.name = "HeroSlot"
	slot.mouse_filter = Control.MOUSE_FILTER_PASS
	slot.custom_minimum_size = Vector2(36, 48)
	slot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.11, 0.17, 0.9)
	sb.set_corner_radius_all(3)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.32, 0.34, 0.45)
	slot.add_theme_stylebox_override("panel", sb)
	var initial := GameTheme.label(_initial(hero_name) if hero_name != "" else "?",
			GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	slot.add_child(initial)
	return slot


## 技能角标：主动技蓝、锁定/被动灰，一个字说明类型，全称和说明放 tooltip。
## 名字超过阈值就固定宽度换行，免得长技能名把信息栏撑宽。
const SKILL_CHIP_WRAP_CHARS := 5
const SKILL_CHIP_WRAP_WIDTH := 78.0
const TOOLTIP_WRAP_CHARS := 18
func _skill_chip(sd: Dictionary) -> PanelContainer:
	var skill_name := String(sd.get("name", ""))
	var passive := bool(sd.get("is_passive", false))
	var mark := "锁" if passive else "主"
	var bg := GameTheme.ACCENT if passive else GameTheme.ACCENT2
	## 同名兄弟会被 Godot 自动改名成 @PanelContainer@N，前缀匹配就漏数了。
	## 拿技能名当后缀，一个武将两颗角标也各不重复。
	var chip := _chip("%s·%s" % [skill_name, mark], bg, "SkillChip_" + skill_name)
	## 牌位那一列是 VBox/HFlow：不声明起始对齐，角标会被拉成整列宽。
	chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if skill_name.length() > SKILL_CHIP_WRAP_CHARS:
		var lbl := chip.get_child(0) as Label
		if lbl != null:
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lbl.custom_minimum_size.x = SKILL_CHIP_WRAP_WIDTH
			lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chip.tooltip_text = _wrap_tooltip("【%s】%s技：%s" % [
			skill_name, mark, String(sd.get("description", ""))], TOOLTIP_WRAP_CHARS)
	return chip


## 悬停说明按字数插入换行（原生 tooltip 不会自动折行）。
func _wrap_tooltip(text: String, per_line: int = TOOLTIP_WRAP_CHARS) -> String:
	if text == "" or per_line <= 0:
		return text
	var out := ""
	var lines := text.split("\n")
	for li in lines.size():
		if li > 0:
			out += "\n"
		var line := String(lines[li])
		var off := 0
		while off < line.length():
			if off > 0:
				out += "\n"
			out += line.substr(off, per_line)
			off += per_line
	return out


## 小色块标签。Label 不画主题样式盒，所以套一层 PanelContainer 上底色。
## 座位栏只有 ~150px 给名字，色块一律收成一个字，全称放 tooltip，悬停看细节。
func _chip(text: String, bg: Color, tag: String, full: String = "") -> PanelContainer:
	var box := PanelContainer.new()
	box.name = tag
	## 色块只是装饰，不能把点击吃掉：PanelContainer 默认 STOP，
	## 例如用【方天画戟】点本人确认多名目标时，点角标也应当有效。
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	box.add_theme_stylebox_override("panel", sb)
	var lbl := GameTheme.label(text, GameTheme.FONT_SIZE_SMALL, Color("#0d1220"))
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(lbl)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if full != "":
		box.tooltip_text = full
	return box


func _team_chip(team: int) -> PanelContainer:
	var names: Array = GameEngine.TEAM_NAMES
	var team_name := String(names[team]) if team >= 0 and team < names.size() else "?"
	var bg: Color = GameTheme.TEAM_COLOR.get(team, GameTheme.ACCENT2)
	return _chip(_initial(team_name), bg, "TeamChip", team_name)


## 身份牌明牌后，座位行用色块直接标出身份，不用去日志里翻。
## "??" 是服务器替你把别人的身份藏起来了：给个灰问号，看得见「藏着」这件事。
func _role_chip(role_name: String) -> PanelContainer:
	if role_name == "??":
		return _chip("?", GameTheme.TEXT_DIM, "RoleChip", "身份未公开，阵亡时才会翻开")
	var bg: Color = GameTheme.ROLE_COLOR.get(role_name, GameTheme.TEXT_DIM)
	return _chip(_initial(role_name), bg, "RoleChip", "身份：" + role_name)


func _initial(text: String) -> String:
	return text.substr(0, 1) if text != "" else "?"


# ---------------------------------------------------------------------------
# 本人立绘 / 皮肤
# ---------------------------------------------------------------------------

## 武将、皮肤或体力变了才重建：玩家栏每帧都在刷新，这里不能跟着造控件。
func _update_own_hero(state: Dictionary) -> void:
	var hero := _my_hero_name()
	var info := _my_info(state)
	## 牌位现在兼作本人的座位行，装备、手牌、判定都写在这里，
	## 所以这些也得进重建的 key：只按武将/体力重建的话，
	## 装上一把武器牌位上的装备栏不会动。
	var key := "%s|%d|%d/%d|%s|%s|%s|%d|%s|%s" % [
			hero, HeroData.current_skin_index(hero),
			int(info.get("hp", 0)), int(info.get("max_hp", 1)),
			str(bool(info.get("is_alive", true))), String(info.get("role", "")),
			_equip_signature(info), int(info.get("hand_count", 0)),
			_judge_signature(info), str(bool(info.get("is_current", false)))]
	if key == _own_hero_key:
		return
	_own_hero_key = key
	_rebuild_own_hero(hero, info, state)


## 装备槽签名：只要哪个槽的牌名变了就要重画牌位。
func _equip_signature(info: Dictionary) -> String:
	var equip: Dictionary = info.get("equipment", {}) as Dictionary
	var sig := ""
	for slot in GameEngine.EQUIP_SLOTS:
		var c: Dictionary = equip.get(slot, {}) as Dictionary
		sig += ("-" if c.is_empty() else String(c.get("name", "?")))
	return sig


func _judge_signature(info: Dictionary) -> String:
	var out := ""
	for c in (info.get("judge_area", []) as Array):
		out += String((c as Dictionary).get("name", "?"))
	return out


## 状态快照里属于本人的一行；联机时以服务器下发的为准。
func _my_info(state: Dictionary) -> Dictionary:
	for info in (state.get("players") as Array):
		if String((info as Dictionary).get("player_id", "")) == player_id:
			return info as Dictionary
	return {}


func _rebuild_own_hero(hero: String, info: Dictionary, state: Dictionary) -> void:
	GameTheme.clear_children_sync(_own_hero_box)
	## 没配皮肤的旧武将：这块退回原来那行「玩家」标题。
	if hero == "" or HeroData.skin_count(hero) == 0:
		_own_hero_box.add_child(GameTheme.label("玩家", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD))
		return

	var alive := bool(info.get("is_alive", true))
	_own_hero_box.modulate.a = 1.0 if alive else 0.45
	_own_hero_box.tooltip_text = _seat_tooltip(info, state)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_own_hero_box.add_child(row)

	var big := HeroPortrait.try_make(hero, 50, 66, 0.32)
	if big != null:
		big.enable_click()
		big.clicked.connect(_on_cycle_skin)
		row.add_child(big)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)

	var title_row := HBoxContainer.new()
	title_row.name = "TitleRow"
	title_row.add_theme_constant_override("separation", 5)
	col.add_child(title_row)
	## 牌位兼作本人座位，队色块和身份牌都得在这儿摆齐，不然 2V2 认不出敌我。
	var team := int(info.get("team", -1))
	if bool(state.get("team_mode", false)) and team >= 0:
		title_row.add_child(_team_chip(team))
	var kingdom := HeroData.kingdom(hero)
	if kingdom != "":
		var kcol: Color = GameTheme.KINGDOM_COLOR.get(kingdom, GameTheme.TEXT_DIM)
		title_row.add_child(_chip(kingdom, kcol, "KingdomChip", "势力：" + kingdom))
	## 身份牌在牌位上再摆一次：座位行里那份跟着列表滚，这份始终在眼前。
	var my_role := String(info.get("role", ""))
	if my_role != "" and my_role != "??":
		title_row.add_child(_role_chip(my_role))
	## 轮到本人时箭头写在名字前——没有座位行可高亮了，这里得自己报信。
	var title := GameTheme.label(("▶ " if bool(info.get("is_current", false)) else "") + hero,
			GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(title)
	var my_name := GameTheme.label(String(info.get("name", "")),
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	my_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	my_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	my_name.clip_text = true
	my_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_row.add_child(my_name)

	## 体力珠紧跟名字那一行：本人最关心的就是自己还剩几格。
	var dying := bool(info.get("is_dying", false))
	var my_hp := int(info.get("hp", 0))
	var my_max := int(info.get("max_hp", 1))
	var hp_row := HBoxContainer.new()
	hp_row.name = "OwnHpRow"
	hp_row.add_theme_constant_override("separation", 6)
	col.add_child(hp_row)
	var orbs := HpOrbs.new()
	orbs.name = "OwnHpOrbs"
	orbs.setup(my_hp, my_max, not alive, my_role == "主公")
	orbs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(orbs)
	var hp_lbl := GameTheme.label(_hp_text(my_hp, my_max, alive, dying),
			GameTheme.FONT_SIZE_SMALL, _hp_color(my_hp, alive, dying))
	hp_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(hp_lbl)

	var skin_row := HBoxContainer.new()
	skin_row.add_theme_constant_override("separation", 6)
	col.add_child(skin_row)

	var skin := HeroData.skin_name(hero, HeroData.current_skin_index(hero))
	if skin != "":
		var skin_lbl := GameTheme.label("「%s」" % skin,
				GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
		skin_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		skin_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		skin_lbl.clip_text = true
		skin_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		skin_row.add_child(skin_lbl)

	var btn := GameTheme.make_table_button("皮肤", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL, 10)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.tooltip_text = "切换立绘皮肤（选择记在 user://hero_skins.cfg）"
	btn.pressed.connect(_on_cycle_skin)
	skin_row.add_child(btn)

	var info_btn := GameTheme.make_table_button("?", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL, 10)
	info_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info_btn.tooltip_text = "查看武将介绍"
	info_btn.pressed.connect(func(): _show_hero_intro(hero))
	skin_row.add_child(info_btn)

	## 牌位上只摆技能名，说明正文铺在下方手牌区那一整行——这里宽度不够，
	## 硬塞两行说明会把最后一个座位挤出可视区。
	var skill_row := HFlowContainer.new()
	skill_row.name = "OwnSkillRow"
	skill_row.add_theme_constant_override("h_separation", 4)
	skill_row.add_theme_constant_override("v_separation", 3)
	for s in HeroData.skills(hero):
		skill_row.add_child(_skill_chip(s as Dictionary))
	col.add_child(skill_row)

	## 阵亡了就没有手牌和装备可报了，座位行那边也是同样处理。
	if not alive:
		return

	var sum_lbl := _row_line(_summary_text(info), GameTheme.TEXT_DIM)
	sum_lbl.name = "SummaryRow"
	_own_hero_box.add_child(sum_lbl)

	var bar := EquipSlots.new()
	bar.name = "EquipBar"
	bar.in_flight = _fx_dir.in_flight
	bar.setup(info.get("equipment", {}) as Dictionary, int(info.get("attack_range", 1)), info.get("disabled_slots", []))
	_own_hero_box.add_child(bar)


## 只有一张皮肤时给句说明，不做「点了没反应」的哑按钮。
func _on_cycle_skin() -> void:
	var hero := _my_hero_name()
	if hero == "":
		return
	## 立绘这块同时是本人的座位：手里已经选了牌、或者技能正在瞄准，
	## 已选牌时交给座位点击逻辑处理，
	## 不能拿去换皮肤。真要换皮肤还有旁边的「皮肤」按钮。
	if _skill_aim != "" or selected_card_id >= 0:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		_on_player_row_clicked(ev, player_id)
		return
	if HeroData.skin_count(hero) <= 1:
		_show_toast("%s 目前只有「%s」一张立绘" % [hero, HeroData.skin_name(hero)], true)
		return
	HeroData.cycle_skin(hero)
	_refresh()


func _distance_text(state: Dictionary, pid: String) -> String:
	if pid == player_id:
		return ""
	if not engine.players.has(player_id) or not engine.players.has(pid):
		return ""
	var me: GameEngine.PlayerState = engine.players[player_id]
	var target: GameEngine.PlayerState = engine.players[pid]
	if not me.is_alive or not target.is_alive:
		return ""
	var d := me.distance_to(pid, engine.seat_order, engine.players)
	var reachable := d <= me.attack_range()
	## 这一行要跟方位、判定区、手牌数挤在同一条座位牌小字里，
	## 「可攻击 / 超出范围」那种写法会把句尾顶出省略号，一律压成两个字。
	return "距%d%s" % [d, "可肘" if reachable else "太远"]


# ---------------------------------------------------------------------------
# 手牌
# ---------------------------------------------------------------------------

func _update_hand(state: Dictionary) -> void:
	var cards := _my_hand_from_state(state)
	## 手牌换了（打出、被弃、被顺）就把还挂在下面的说明收掉。
	if _card_info_id >= 0:
		var still := false
		for held in cards:
			if int((held as Dictionary).get("card_id", -1)) == _card_info_id:
				still = true
		if not still:
			_clear_card_info()
	var my: GameEngine.PlayerState = engine.players.get(player_id)
	var limit := 4
	if my != null:
		limit = my.hand_limit()

	var info: Label = _hand_area_info()
	if info != null:
		## 观战席不落座位，本就没有手牌；写清楚「只看不出」，别让人以为渲染坏了。
		info.text = "观战席 · 只看不出牌" if spectating \
				else "手牌 %d / 上限 %d" % [cards.size(), limit]

	var playable_ids := _playable_card_ids(state)
	# 弃牌阶段所有手牌都可以选（都要作为弃牌候选），不能整排置灰
	var in_my_discard := String(state.get("current_player_id", "")) == player_id \
			and String(state.get("turn_phase_name", "")) == "DISCARD"
	var live_ids := {}
	for raw in cards:
		var card: Dictionary = raw
		var cid := int(card.get("card_id", -1))
		live_ids[cid] = true
		## 挑牌模式下整排都要亮着：这时候没有哪张牌「打不出」，只有「弃不弃」。
		var can := in_my_discard or _hand_pick_need > 0 or _response_kind() != "" \
				or cid in playable_ids
		## 送牌模式下已经点进去的那几张也要保持「选中」的样子：
		## 【仁德】【丈八蛇矛】都要攒两三张，弃牌和贯石斧又能一次点好几张，
		## 只有头顶一句「已选 2 张」的话，玩家回头就得自己数牌。
		var chosen := cid == selected_card_id or cid == _response_pick or cid in pending_target_card_ids \
				or cid in _hand_pick_ids

		var view := _hand_views.get(cid) as CardView
		if view == null or not is_instance_valid(view):
			view = CardView.new()
			view.set_backdrop(GameTheme.CARD_BG)
			view.clicked.connect(_on_card_clicked)
			view.blocked.connect(_on_card_blocked)
			view.right_clicked.connect(_on_card_info)
			## 悬停即在下面那行铺开牌义：改名过的牌必须先看懂才谈得上出。
			view.mouse_entered.connect(_on_hand_card_hovered.bind(card))
			view.mouse_exited.connect(_on_hand_card_left)
			_hand_box.add_child(view)
			_hand_views[cid] = view
		## 已有控件只原地更新状态：悬停/选中/扇形姿态由 CardView 自己平滑，
		## 不重建控件就不会每次刷新都把整排动画重播一遍。
		view.setup(card, chosen, can)
		view.set_shen_tag(_shen_convert(card))

	## 清掉已经离开手牌的旧控件，并保证子节点顺序与手牌顺序一致。
	for key in _hand_views.keys():
		if live_ids.has(key):
			continue
		var stale := _hand_views[key] as CardView
		if stale != null and is_instance_valid(stale):
			_hand_box.remove_child(stale)
			stale.queue_free()
		_hand_views.erase(key)
	for i in cards.size():
		var cid2 := int((cards[i] as Dictionary).get("card_id", -1))
		var v := _hand_views.get(cid2) as CardView
		if v != null and is_instance_valid(v) and v.get_index() != i:
			_hand_box.move_child(v, i)
	_layout_hand()

## 手牌排布：杀戮尖塔式扇形——中间最高、两侧下沉并向外倾。
## 倾角/下沉/让位都走 CardView 的绘制变换，Control 位置仍是递增整齐的（测试断言依赖这一点）。
func _layout_hand() -> void:
	if _hand_box == null:
		return
	var kids := _hand_box.get_children()
	var n := kids.size()
	var avail := _hand_box.size.x
	if n == 0 or avail <= 0:
		return
	var card_w := float(GameTheme.CARD_W)
	# 短手牌仍在屏幕中央。长手牌给左侧牌堆、扇形倾斜和悬停让位留出空间。
	var fan_margin := 72.0
	var pile_end := PILE_EDGE + 2 * CardPile.FACE_SIZE.x + PILE_GAP
	var left := pile_end + fan_margin - (_hand_box.global_position.x - global_position.x)
	var right := avail - fan_margin
	var step := minf(card_w - 18.0, maxf(1.0, right - left - card_w) / maxi(1, n - 1))
	var row_w := step * float(n - 1) + card_w
	var start := maxf(left, (avail - row_w) / 2.0)
	var mid := float(n - 1) * 0.5
	## 扇面角度：外牌最多 ±16°；牌越多扇面越开，单张时是平的。
	var max_tilt := deg_to_rad(clampf(3.4 * float(n - 1), 0.0, 16.0))
	## 两翼下沉：最多 24px；整排基准线上提一点，外牌底边不出面板。
	var edge_drop := clampf(3.4 * float(n - 1), 0.0, 24.0)
	var base_y := maxf(2.0, (_hand_box.size.y - GameTheme.CARD_H) * 0.5 - edge_drop * 0.38)
	## 悬停优先，其次选中：邻居往两侧让开，让当前这张完整露出来（不被邻牌压住边）。
	var focus_i := -1
	var push := 28.0
	for i in n:
		var v := kids[i] as CardView
		if v != null and v._hovered:
			focus_i = i
			break
	if focus_i < 0:
		push = 24.0
		for i in n:
			var v := kids[i] as CardView
			if v != null and v.selected:
				focus_i = i
				break
	for i in n:
		var c := kids[i] as CardView
		if c == null:
			continue
		var t := 0.0 if mid <= 0.0 else (float(i) - mid) / mid
		var rot := max_tilt * t
		var drop := edge_drop * t * t
		var spread := 0.0
		if focus_i >= 0 and i != focus_i:
			var d := float(i - focus_i)
			var dir := -1.0 if d < 0.0 else 1.0
			var falloff := clampf(1.0 - (absf(d) - 1.0) / 5.0, 0.0, 1.0)
			spread = dir * push * falloff
		c.position = Vector2(start + step * float(i), base_y)
		c.set_fan_pose(rot, drop, spread)


func _hand_area_info() -> Label:
	return _hand_info_label


## 从状态快照中取本人手牌（联机模式下以服务端下发的状态为准）。
func _my_hand_from_state(state: Dictionary) -> Array:
	for info in state.get("players", []):
		if String(info["player_id"]) == player_id:
			var hand: Array = info.get("hand_cards", []) as Array
			return hand
	return []


## 当前真正可以打出的手牌 id 集合：能出的高亮、出不了的置灰，
## 玩家不必点下去才知道规则不允许。合法性尽量复用引擎自带的判定函数。
func _playable_card_ids(state: Dictionary) -> Array[int]:
	var out: Array[int] = []
	if _has_blocking_pending(state) or not _is_my_play_turn(state):
		return out
	var my: GameEngine.PlayerState = engine.players.get(player_id)
	if my == null:
		return out
	var opponents := engine.foes_of(player_id)
	## 【制衡】【仁德】吃的是任意手牌：这两个技能本回合还没用过时，
	## 全部手牌都得保持可选，否则孙权想制衡一张【闪】连选都选不上。
	var feedable := _can_feed_skill(my)
	for card in my.hand_cards:
		if feedable or _can_play_now(card as Dictionary, my, opponents):
			out.append(int((card as Dictionary).get("card_id", -1)))
	return out


## 这张牌除了自己打出，还有没有第二条出路（喂给主动技）。
func _can_feed_skill(my: GameEngine.PlayerState) -> bool:
	if my == null:
		return false
	if _skill_aim != "":
		return true   # 已经在送牌了，中途别把手牌锁住
	if my.has_weapon(GameEngine.ZHANGBA):
		## 【丈八蛇矛】吃的是任意两张手牌：装了它，一整排牌都得点得动，
		## 否则手里那把【闪】明明能当肘使，界面却先把它按灰了。
		return true
	var acts := _active_skills()
	if acts.has("制衡") and not my.zhiheng_used:
		return true
	if acts.has("会玩") or acts.has("天籁之音") or acts.has("可靠") or acts.has("gal高手"):
		return true
	return acts.has("仁德") and not my.rende_used


func _can_play_now(card: Dictionary, my: GameEngine.PlayerState, opponents: Array[String]) -> bool:
	return _play_block_reason(card, my, opponents) == ""


## 这张牌现在打不打得出：空串代表可以，否则是不成立的原因。
## 置灰、点灰牌的提示、目标金框三处都从这里取值。写成一张表而不是散在
## 三个 if 里，规则才不会各说各话。
func _play_block_reason(card: Dictionary, my: GameEngine.PlayerState, opponents: Array[String]) -> String:
	## 【古一中…】：本回合快照里的原有手牌一律可出（当【底盘】）。
	if _lin_mode and my != null and my.hero_name == "神·林慕远" \
			and my.lin_origin_ids.has(int(card.get("card_id", -1))):
		return ""
	var tag_now := GameEngine.card_tag(card)
	# 与引擎的优先级一致，武圣、龙胆按实际打出的肘检查出牌条件。
	if engine.attack_convert_skill(my, card, tag_now) != "":
		tag_now = "attack"
	## 神模式把牌变出来的「肘/桃」也要按肘/桃的手感判断能不能出：
	## 梅花无懈在技能里是肘，不能因为原牌是无懈就整张灰掉。
	var conv := _shen_convert(card)
	## 转换只负责「多一条出路」：能按神模式打就放行，打不了就按原牌继续判断
	## （梅花装备照样能装、梅花锦囊照样能放、满血时红桃装备照样能装）。
	if conv == "attack" and tag_now != "attack" \
			and not engine._attack_limit_reached(my) \
			and not _legal_attack_targets(card, my).is_empty():
		return ""
	if conv == "peach" and tag_now != "peach" and my.hp < my.max_hp:
		return ""
	match tag_now:
		"attack":
			if _legal_attack_targets(card, my).is_empty():
				return "没有够得着的【肘】目标"
			return ""
		"dodge", "nullification":
			return "仅在对应的响应窗口打出"
		"peach", "yoxi":
			return "" if my.hp < my.max_hp else "体力已满，用不上【%s】" % str(card.get("name", ""))
		"competition":
			return "" if not engine._alive_ids_without(player_id).is_empty() else "没有其他存活角色"
		"duel", "dice", "void":
			return "" if not opponents.is_empty() else "没有能当【%s】目标的角色" % str(card.get("name", ""))
		"discard":
			return "" if not _lose_targets(opponents).is_empty() else "没有人身上有牌可拆"
		"steal":
			return "" if not _steal_targets(my, opponents).is_empty() else "距离 1 内没有牌可拿"
		"borrow_sword":
			return "" if not _borrow_holders(opponents).is_empty() else "没人拿着能打到的武器"
		"barbarian", "archery":
			return "" if not opponents.is_empty() else "场上没有其他人"
		"draw2", "peach_garden", "harvest", "delay":
			return ""
		## 延时锦囊进判定区：同一区域不许有两张同名牌。
		"indulgence":
			return "" if not _indulgence_targets(opponents).is_empty() else "他们的判定区都有【音游】"
		"lightning":
			return "" if not engine._judge_area_has(my, "lightning") else "自己的判定区已经有【直升机】"
		"weapon", "armor", "horse_plus", "horse_minus":
			return "这个装备栏已废除" if my.disabled_slots.has(tag_now) else ""
	return "现在打不出这张牌"


## 可以成为【肘】目标的座位（距离 / 防具 / 青釭剑无视）。
func _legal_attack_targets(card: Dictionary, my: GameEngine.PlayerState) -> Array[String]:
	var out: Array[String] = []
	var ignore_armor := my.has_weapon("青釭剑")
	## 装了【朱雀羽扇】，这一刀就是火刀：【藤甲】非但挡不住，还多烧 1 点，
	## 所以戴着藤甲的那个人照样是框得住的目标。
	var is_fire := my.has_weapon(GameEngine.FIRE_FAN)
	var foes := engine.foes_of(player_id)
	for pid in engine.seat_order:
		var t := engine.get_player(str(pid))
		if t == null or not t.is_alive or not foes.has(str(pid)):
			continue
		if not engine.attack_allowed(my,card,t) or engine._big_dan_blocks(my,t,"attack"):
			continue
		if engine._armor_blocks_attack(t, card, ignore_armor, is_fire) != "":
			continue
		if my.distance_to(str(pid), engine.seat_order, engine.players) > engine._effective_attack_range(my, str(pid)):
			continue
		out.append(str(pid))
	return out


## 【小测】目标：手里或装备区得有牌。
func _lose_targets(opponents: Array[String]) -> Array[String]:
	var out: Array[String] = []
	for pid in opponents:
		var t := engine.get_player(pid)
		if t != null and (not t.hand_cards.is_empty() or not t.equipment_cards().is_empty()):
			out.append(pid)
	return out


## 【音游】目标：判定区里还没有【音游】的人。
func _indulgence_targets(opponents: Array[String]) -> Array[String]:
	var out: Array[String] = []
	for pid in opponents:
		var t := engine.get_player(pid)
		if t != null and (t.hero_name != "陈裕宸" or t.no_skills) and not engine._judge_area_has(t, "indulgence"):
			out.append(pid)
	return out


## 【融侨楼废墟】可用目标：距离 1 内、非陆逊、有牌可拿。
func _steal_targets(my: GameEngine.PlayerState, opponents: Array[String]) -> Array[String]:
	var out: Array[String] = []
	for pid in opponents:
		var t := engine.get_player(pid)
		if t == null or t.hero_name == "陆逊" or (t.hero_name == "陈裕宸" and not t.no_skills):
			continue
		if t.hand_cards.is_empty() and t.equipment_cards().is_empty():
			continue
		if (my.hero_name == "陈日炫" and not my.no_skills) or my.distance_to(pid, engine.seat_order, engine.players) <= 1:
			out.append(pid)
	return out


## 【借刀杀人】可选的武器持有者：有武器，且武器范围能够到别的活人。
## 传进来的是「我能指定为目标的那些座位」（引擎也只收这个名单里的两位）：
## 持有者要能打到其中除他自己以外的某一位，这张牌才有的谈。
func _borrow_holders(opponents: Array[String]) -> Array[String]:
	var out: Array[String] = []
	for pid in opponents:
		var holder := engine.get_player(pid)
		if holder == null:
			continue
		var weapon: Dictionary = holder.equipment.get("weapon", {})
		if weapon.is_empty():
			continue
		var found := false
		for vid in opponents:
			if vid == pid:
				continue
			if holder.distance_to(vid, engine.seat_order, engine.players) <= holder.attack_range():
				found = true
				break
		if found:
			out.append(pid)
	return out


## 借刀杀人第二步：那位持有者能【肘】到的目标。
## 名单口径跟引擎一字不差——两个目标都得在「我能指定为目标」的集合里，
## 所以我自己那格和 2V2 的队友都不该被框住（框了点下去必然被挡，比不框更坑）。
func _borrow_victims() -> Array[String]:
	var out: Array[String] = []
	var holder: GameEngine.PlayerState = engine.get_player(_borrow_holder)
	if holder == null or not holder.is_alive:
		return out
	for other in engine.foes_of(player_id):
		if other == _borrow_holder:
			continue
		var t: GameEngine.PlayerState = engine.get_player(other)
		if t == null or not t.is_alive:
			continue
		if holder.distance_to(other, engine.seat_order, engine.players) <= holder.attack_range():
			out.append(other)
	return out


## 这一格能不能作为「这一下点击」的目标：2V2 的队友一律排除，
## 出牌选人时不允许指定队友。
func _clickable(pid: String) -> bool:
	if pid == player_id:
		return true
	return not engine.team_mode or engine.foes_of(player_id).has(pid)


## 选中这张牌后「点下去有意义」的座位集合，桌面金框按它来画。
## 自用和群体牌只亮出牌区，不再给本人牌位套选人框。
func _legal_targets(card: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if engine == null or card.is_empty():
		return out
	var my: GameEngine.PlayerState = engine.get_player(player_id)
	if my == null or not my.is_alive:
		return out
	var opponents := engine.foes_of(player_id)
	var tag := GameEngine.card_tag(card)
	if engine.trick_convert_tag(my, card, tag) != "":
		return _lose_targets(opponents)
	if _zone_card(card):
		return out
	if engine.attack_convert_skill(my, card, tag) != "" or _shen_as == "attack":
		return _legal_attack_targets(card, my)
	match tag:
		"attack":
			return _legal_attack_targets(card, my)
		"competition":
			return engine._alive_ids_without(player_id)
		"duel", "dice", "void":
			return opponents
		"discard":
			return _lose_targets(opponents)
		"steal":
			return _steal_targets(my, opponents)
		"indulgence":
			return _indulgence_targets(opponents)
		"borrow_sword":
			if _borrow_holder == "":
				return _borrow_holders(opponents)
			return _borrow_victims()
		"dodge", "nullification":
			return out
	return out


## 【仁德】送牌：活着的其他角色都能接，2V2 里给队友也算。
## 【丈八蛇矛】是当【肘】打：目标要够得着、防具也得过一遍。
func _skill_aim_targets() -> Array[String]:
	var out: Array[String] = []
	if engine == null:
		return out
	if _skill_aim == GameEngine.ZHANGBA:
		## 两张牌没点齐就不框人：这时候点谁都发不出去，框住反而像骗他点。
		return _zhangba_targets() if pending_target_card_ids.size() >= 2 else out
	for raw in engine.seat_order:
		var other := str(raw)
		if other == player_id:
			continue
		var t: GameEngine.PlayerState = engine.get_player(other)
		if t != null and t.is_alive:
			out.append(other)
	return out


## 【肘击】能够到谁：普通距离 + 王熠修正，防具照旧要过。
func _zhouji_targets() -> Array[String]:
	var out: Array[String] = []
	if engine == null:
		return out
	var my: GameEngine.PlayerState = engine.get_player(player_id)
	if my == null:
		return out
	var card: Dictionary = _find_card(pending_target_card_ids[0]) if pending_target_card_ids.size() > 0 else {}
	for raw in engine.seat_order:
		var pid := str(raw)
		if pid == player_id:
			continue
		var t := engine.get_player(pid)
		if t == null or not t.is_alive or not engine.foes_of(player_id).has(pid):
			continue
		if my.distance_to(pid, engine.seat_order, engine.players) > engine._effective_attack_range(my, pid):
			continue
		if not card.is_empty() and engine._armor_blocks_attack(t, card,
				my.has_weapon("青釭剑"), my.has_weapon(GameEngine.FIRE_FAN)) != "":
			continue
		out.append(pid)
	return out


## 蛇矛这一肘能够到谁：距离按武器范围算，两张全黑才算黑色【肘】。
func _zhangba_targets() -> Array[String]:
	var out: Array[String] = []
	var my: GameEngine.PlayerState = engine.get_player(player_id)
	if my == null:
		return out
	var both_black := _zhangba_both_black()
	var foes := engine.foes_of(player_id)
	for raw in engine.seat_order:
		var pid := str(raw)
		var t := engine.get_player(pid)
		if t == null or not t.is_alive or not foes.has(pid):
			continue
		if t.has_armor("藤甲") or (both_black and t.has_armor("仁王盾")):
			continue
		if my.distance_to(pid, engine.seat_order, engine.players) > my.attack_range():
			continue
		out.append(pid)
	return out


func _zhangba_both_black() -> bool:
	var ids := pending_target_card_ids
	if ids.size() < 2:
		return false
	for cid in ids:
		var card := _find_card(cid)
		if card.is_empty() or GameEngine.card_color(card) != "black":
			return false
	return true


## 该被框住的座位。回合不对、正在等响应、这张牌其实打不出——一律不框：
## 框住了却点不动，比不框更容易让人误判规则。
func _marked_pids(state: Dictionary) -> Array[String]:
	if engine == null or _has_blocking_pending(state):
		return []
	if _skill_aim != "":
		return _skill_aim_targets()
	if selected_card_id < 0 or not _is_my_play_turn(state):
		return []
	var card := _find_card(selected_card_id)
	if card.is_empty():
		return []
	var my: GameEngine.PlayerState = engine.get_player(player_id)
	if my == null:
		return []
	if _play_block_reason(card, my, engine.foes_of(player_id)) != "":
		return []
	var out: Array[String] = []
	for pid in _legal_targets(card):
		if GameEngine.card_tag(card) == "competition" or _clickable(pid):
			out.append(pid)
	return out


## 把目标框交给特效层，并顺手调整各座位的光标形状。
## 非法座位只是不框，不禁点：点下去还能听到具体原因，比没反应强。
func _paint_target_marks(state: Dictionary) -> void:
	if _fx == null:
		return
	_mark_pids = _marked_pids(state)
	_apply_aim_cursor(_mark_pids)
	_sync_mark_rects()
	_sync_focus_rect()


## 谁在动手：桌面上那圈座位牌里，当前行动者被特效层罩一层呼吸金光；
## 轮到自己时桌布整块泛暖，两条线索分开 —— 一个说「看这个人」，
## 一个说「现在该你出手」。回合结束、别人接手时金光跟着搬走，桌布退回原色。
func _set_turn_focus(pid: String, mine: bool) -> void:
	_focus_pid = pid
	if _surface != null:
		_surface.set_mine_turn(mine)
	_sync_focus_rect()


## 座位牌由桌面排版，位置每帧都可能变（窗口一拉就重排），所以每帧重量一次；
## Rect2 相同就原地返回，静息时只是几个浮点比较。
func _sync_focus_rect() -> void:
	if _fx == null:
		return
	var anchor := _seat_anchor(_focus_pid)
	if anchor == null:
		_fx.set_focus(Rect2())
		return
	_fx.set_focus(Rect2(_fx_local(anchor.global_position - Vector2(3, 3)),
			anchor.size + Vector2(6, 6)), _focus_pid == player_id)


## 框的位置每帧重量一次：座位行由容器排版，刚重建的那一帧尺寸还是 0，
## 只在刷新时量一次会画出一张空框。目标集合本身仍只在 _refresh() 里变。
func _sync_mark_rects() -> void:
	if _fx == null:
		return
	var rects: Array = []
	for pid in _mark_pids:
		## 名册收起时座位行是隐藏的（尺寸为 0），这时要把框画到桌面座位牌上；
		## 两侧都露着就两边一起描，眼睛看哪儿都能确认点的是谁。
		for ctl in [_player_rows.get(pid), _seat_badges.get(pid)]:
			var c := ctl as Control
			if c == null or c.size.x <= 1.0 or not c.is_visible_in_tree():
				continue
			var r := Rect2(c.global_position, c.size)
			## 座位行装在 ScrollContainer 里：滚出可视区的部分不能再描框，
			## 不然框会画在名册外面的桌面上；只取和滚动窗口相交的那截。
			if c.get_parent() != null and _roster_scroll != null 					and _roster_scroll.is_ancestor_of(c):
				var view := _roster_scroll.get_global_rect()
				r = r.intersection(view)
				if r.size.x <= 1.0 or r.size.y <= 1.0:
					continue
			rects.append(Rect2(_fx_local(r.position - Vector2(2, 2)),
					r.size + Vector2(4, 4)))
	_fx.set_marks(rects)


func _apply_aim_cursor(ids: Array[String]) -> void:
	for key in _player_rows.keys():
		if str(key) == "list":
			continue
		var row := _player_rows[key] as Control
		if row == null:
			continue
		row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND \
				if ids.has(str(key)) else Control.CURSOR_ARROW
	## 桌上的座位牌也要跟着亮：狙人的时候眼睛盯着桌面，不会去扫左侧名册。
	## 牌自己描红框就够了，不再往 _sync_mark_rects 里加一份特效框，免得叠成双重边。
	for key in _seat_badges.keys():
		var badge := _seat_badges[key] as SeatBadge
		if badge != null:
			badge.set_marked(ids.has(str(key)))


func _is_my_play_turn(state: Dictionary) -> bool:
	return String(state.get("current_player_id", "")) == player_id \
			and String(state.get("turn_phase_name", "")) == "PLAY" \
			and int(state.get("phase", 0)) == GameEngine.GamePhase.PLAYING


func _has_blocking_pending(state: Dictionary) -> bool:
	var pa: Dictionary = state.get("pending_action", {})
	if pa.is_empty():
		return false
	return engine._blocking_pending()


## 该 pending 是否在等本人操作。
func _pending_waits_for_me(pa: Dictionary) -> bool:
	if pa.is_empty():
		return false
	var t := String(pa.get("type", ""))
	match t:
		"await_play", "await_qin", "await_skill":
			return String(pa.get("player", "")) == player_id
		"await_dodge":
			return String(pa.get("target", "")) == player_id
		"await_competition":
			return player_id in pa.waiting
		"await_duel":
			return String(pa.get("current", "")) == player_id
		"await_aoe":
			var q: Array = pa.get("queue", [])
			return not q.is_empty() and String(q[0]) == player_id
		"await_nullify":
			var aq: Array = pa.get("ask_queue", [])
			return not aq.is_empty() and String(aq[0]) == player_id
		"await_peach":
			var pq: Array = pa.get("ask_queue", [])
			return not pq.is_empty() and String(pq[0]) == player_id
		"await_borrow_sword":
			return String(pa.get("player", "")) == player_id
		"await_pick_card":
			return String(pa.get("player", "")) == player_id
		"await_harvest":
			return String(pa.get("picker", "")) == player_id
		## 这两问都挂在「某一个人」身上：武器追加问出肘的人，反间问被猜牌的人。
		"await_weapon_choice", "await_axe_discard":
			return String(pa.get("player", "")) == player_id
		"await_fanjian":
			return String(pa.get("target", "")) == player_id
	return false


## 手牌中第一张可用于该响应的牌 id（-1 表示没有）。
## 肘/闪走引擎合法性判定，这样赵云【龙胆】等转化牌也能被选中。
func _my_hand_card_id(tag: String) -> int:
	var my: GameEngine.PlayerState = engine.players.get(player_id) if engine != null else null
	if my == null:
		return -1
	for card in my.hand_cards:
		var usable := false
		match tag:
			"attack":
				usable = engine._can_use_as_attack(my, card)
			"dodge":
				usable = engine._can_use_as_dodge(my, card)
			"nullification":
				usable = engine._can_use_as_nullification(my, card)
			"peach":
				usable = engine._is_peach_card(my, card)
			_:
				usable = GameEngine.card_tag(card) == tag
		if usable:
			return int(card.get("card_id", -1))
	return -1


## 当前问句要求出哪种牌（空串 = 眼前没有响应问句）。
func _response_kind() -> String:
	if engine == null or engine.pending_action.is_empty():
		return ""
	var pa: Dictionary = engine.pending_action
	match String(pa.get("type", "")):
		"await_dodge":
			return "dodge"
		"await_duel":
			return "attack"
		"await_aoe":
			return "barbarian" if String(pa.get("trick_tag", "")) == "barbarian" else "archery"
		"await_nullify":
			return "nullification"
		"await_peach":
			return "peach"
		"await_borrow_sword":
			return "attack"
	return ""


## 当前问句是不是「要出一张牌来响应」，以及这张牌能不能顶上。
func _response_card_ok(card_id: int) -> bool:
	if engine == null or engine.pending_action.is_empty():
		return false
	var my = engine.players.get(player_id)
	if my == null:
		return false
	var card := _find_card(card_id)
	if card.is_empty():
		return false
	var pa: Dictionary = engine.pending_action
	match String(pa.get("type", "")):
		"await_dodge":
			return engine._can_use_as_dodge(my, card)
		"await_duel":
			return engine._can_use_as_attack(my, card)
		"await_aoe":
			if String(pa.get("trick_tag", "")) == "barbarian":
				return engine._can_use_as_attack(my, card)
			return engine._can_use_as_dodge(my, card)
		"await_nullify":
			return engine._can_use_as_nullification(my, card)
		"await_peach":
			return engine._is_peach_card(my, card)
		"await_borrow_sword":
			return engine._can_use_as_attack(my, card)
	return false


## 手里能满足这类响应的牌有几张：>1 时提示「可点手牌挑一张」。
func _response_candidate_count(kind: String) -> int:
	var my = engine.players.get(player_id)
	if my == null:
		return 0
	var n := 0
	for card in my.hand_cards:
		var ok := false
		match kind:
			"attack":
				ok = engine._can_use_as_attack(my, card)
			"dodge":
				ok = engine._can_use_as_dodge(my, card)
			"nullification":
				ok = engine._can_use_as_nullification(my, card)
			"peach":
				ok = engine._is_peach_card(my, card)
			_:
				ok = GameEngine.card_tag(card) == kind
		if ok:
			n += 1
	return n


func _pick_hint(_kind: String) -> String:
	## 提示行只负责「该出什么牌」；具体点哪张、出哪张交给下面按钮和正常出牌流程。
	return ""


## 响应按钮该用哪张：玩家点过就用点的那张，否则按种类取第一张。
## 这张牌能不能当 kind 用（按钮按下前的最后一道判断）。
func _response_valid(kind: String, card_id: int) -> bool:
	var my: GameEngine.PlayerState = engine.players.get(player_id) if engine != null else null
	var card := _find_card(card_id)
	if my == null or card.is_empty():
		return false
	match kind:
		"attack":
			return engine._can_use_as_attack(my, card)
		"dodge":
			return engine._can_use_as_dodge(my, card)
		"nullification":
			return engine._can_use_as_nullification(my, card)
		"peach":
			return engine._is_peach_card(my, card)
	return true


func _kind_label(kind: String) -> String:
	match kind:
		"attack":
			return "肘"
		"dodge":
			return "闪"
		"nullification":
			return "烦死了"
		"peach":
			return "大台北"
	return kind


## 按响应种类取牌 → 校验 → 交给引擎。校验不过只提示，不把这条问句答死。
func _respond_with(kind: String, act: Callable) -> void:
	var cid := _response_id(kind)
	if cid < 0:
		return
	if not _response_valid(kind, cid):
		_show_toast("这张不能当【%s】用：先点一张【%s】，再按按钮" % [_kind_label(kind), _kind_label(kind)])
		_response_pick = -1
		_refresh()
		return
	_do_respond(act.call(cid))


func _response_id(kind: String) -> int:
	## 玩家点过哪张就用哪张：合不合格交给引擎判，判不过再由 _do_respond 退回。
	if _response_pick >= 0:
		return _response_pick
	return _my_hand_card_id(kind)


## 双击选牌。计时只能挂在桌面这里——手牌控件每次刷新都被
## 重建，牌自己记不住上一拍。挑牌（弃牌/贯石斧）和送牌模式下不认双击：
## 那两种模式里再点一下这张牌的意思是「取消勾选」。
const DOUBLE_TAP_MS := 320
## 响应问句（出闪/出肘/无懈/大台北）里玩家点选手牌的那一张：-1 = 用默认第一张。
## 允许先点任意一张，点按钮时再校验；不合格就把选择退回去。
var _response_pick := -1
var _response_pick_type := ""

var _tap_card_id := -1
var _tap_msec := -1


func _on_card_clicked(card_id: int) -> void:
	Sfx.play("click")
	var quick := _tap_card_id == card_id and _tap_msec >= 0 \
			and Time.get_ticks_msec() - _tap_msec <= DOUBLE_TAP_MS
	if quick and _hand_pick_need == 0 and _skill_aim == "" and _response_kind() == "":
		_tap_msec = -1
		_on_card_double_clicked(card_id)
		return
	_tap_card_id = card_id
	_tap_msec = Time.get_ticks_msec()
	## 响应问句（是否出闪之类）：先点牌再说——点哪张都行，点按钮时才校验，
	## 不合格就退回重选；再点一次同一张 = 取消。这样不用在一堆牌里找「哪张能选」。
	if _hand_pick_need == 0 and _skill_aim == "" and _response_kind() != "":
		_response_pick = -1 if _response_pick == card_id else card_id
		selected_card_id = -1
		_refresh()
		return
	## 挑牌模式（贯石斧 / 弃牌阶段）下，点手牌是在勾选要弃的那几张。
	if _hand_pick_need > 0:
		_toggle_hand_pick(card_id)
		return
	# 技能瞄准模式（仁德）下，点手牌是在累积要送出的牌（最多两张）
	if _skill_aim != "":
		if card_id in pending_target_card_ids:
			pending_target_card_ids.erase(card_id)
		elif _skill_aim == "反间":
			## 反间那张牌随机抽，选牌没用：说清楚，别让人以为界面卡住了。
			_show_toast("【反间】送出的那张牌是随机抽的，不用挑：直接点目标")
			return
		elif pending_target_card_ids.size() >= _skill_aim_max():
			if _skill_aim == GameEngine.ZHANGBA:
				_show_toast("【丈八蛇矛】只用两张手牌：先点掉一张再换")
			else:
				_show_toast("【%s】一次最多送出 %d 张" % [_skill_aim, _skill_aim_max()])
			return
		else:
			pending_target_card_ids.append(card_id)
		_refresh()
		return

	if selected_card_id == card_id:
		selected_card_id = -1
		targeting_mode = false
	else:
		selected_card_id = card_id
		_shen_as = _shen_convert(_find_card(card_id))
		targeting_mode = not _zone_card(_find_card(card_id))
		_borrow_holder = ""
		_hint_self_cast(_find_card(card_id))
	## 换牌、撤牌都算重开一手：画戟攒到一半的名单不该跟着下一张牌走。
	_halberd_targets.clear()
	_refresh()


## 挑牌模式下点手牌＝勾选/取消。上限就是引擎要的那几张：
## 只能弃一张的场合多点一下不会偷偷多弃，说清楚比吞掉更好。
func _toggle_hand_pick(card_id: int) -> void:
	if _hand_pick_ids.has(card_id):
		_hand_pick_ids.erase(card_id)
	elif _hand_pick_ids.size() >= _hand_pick_need:
		_show_toast("只需要弃 %d 张：先点掉一张再换" % _hand_pick_need)
		return
	else:
		_hand_pick_ids.append(card_id)
	_refresh()


## 双击保留选牌，不绕过出牌区或选人步骤。
func _on_card_double_clicked(card_id: int) -> void:
	if engine == null or spectating or _hand_pick_need > 0 or _skill_aim != "":
		return
	var state: Dictionary = engine.get_game_state(player_id)
	if _has_blocking_pending(state) or not _is_my_play_turn(state):
		return
	var card := _find_card(card_id)
	var my: GameEngine.PlayerState = engine.players.get(player_id)
	if card.is_empty() or my == null:
		return
	if not _playable_card_ids(state).has(card_id):
		_on_card_blocked(card_id)
		return
	selected_card_id = card_id
	_borrow_holder = ""
	_halberd_targets.clear()
	_shen_as = _shen_convert(card)
	## 能直接从出牌区打出的牌，双击就是直接打出；要指定目标的牌只进入瞄准。
	if _zone_card(card):
		targeting_mode = false
		_play_selected([])
		return
	targeting_mode = true
	_show_toast("已选中【%s】：再点一名角色就打出去" % String(card.get("name", "")))
	_refresh()


## 点到置灰的牌：不选中，但要说清为什么。只把牌摁灰却不吭声，
## 玩家只能一张张试，比不能点更烦。
func _on_card_blocked(card_id: int) -> void:
	Sfx.play("click")
	if engine == null:
		return
	var state: Dictionary = engine.get_game_state(player_id)
	if _has_blocking_pending(state):
		_show_toast("正在等其他角色响应，稍等")
		return
	if not _is_my_play_turn(state):
		_show_toast("现在不是你的出牌阶段")
		return
	var my: GameEngine.PlayerState = engine.players.get(player_id)
	var card := _find_card(card_id)
	if my == null or card.is_empty():
		return
	var reason := _play_block_reason(card, my, engine.foes_of(player_id))
	_show_toast("现在打不出【%s】：%s" % [String(card.get("name", "")), reason])


## 自用、装备和群体牌可从出牌区确认，指定其他角色的牌不提示。
func _hint_self_cast(card: Dictionary) -> void:
	if not _zone_card(card):
		return
	var key := "装备" if int(card.get("card_type", -1)) == CardData.CardType.EQUIPMENT else GameEngine.card_tag(card)
	if not _cast_hint_shown.has(key):
		_cast_hint_shown[key] = true
		_show_toast("点击出牌区打出【%s】" % String(card.get("name", "")), true)


func _skill_aim_max() -> int:
	return 2 if _skill_aim == "仁德" or _skill_aim == GameEngine.ZHANGBA else 99


func _aim_cards_or_selected() -> Array[int]:
	var ids := pending_target_card_ids.duplicate()
	if selected_card_id >= 0 and not selected_card_id in ids:
		ids.append(selected_card_id)
	return ids


func _clear_aim() -> void:
	selected_card_id = -1
	_borrow_holder = ""
	targeting_mode = false
	_skill_aim = ""
	pending_target_card_ids.clear()
	_halberd_targets.clear()


func _on_player_row_clicked(event: InputEvent, pid: String) -> void:
	if spectating:
		## 观战席不出牌，点座位只是看，不触发选目标那套流程。
		return
	if not (event is InputEventMouseButton) or not event.pressed:
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return

	if _skill_aim != "":
		_fire_skill_aim(pid)
		return

	if selected_card_id < 0:
		_show_toast("请先选择一张手牌")
		return
	var card := _find_card(selected_card_id)
	if card.is_empty():
		return

	var tag := GameEngine.card_tag(card)
	if _zone_card(card):
		# 甘宁可把黑色牌当小测，点他人仍是转化，点出牌区按原牌使用。
		if pid == player_id or engine.trick_convert_tag(engine.get_player(player_id), card, tag) == "":
			_show_toast("请点击出牌区确认出牌", true)
			return
	if _shen_as == "attack" or engine.attack_convert_skill(engine.get_player(player_id), card, tag) != "":
		_play_selected([pid])
		return
	## 2V2：队友不能成为牌的目标。
	if tag != "competition" and engine.team_mode and pid != player_id and not engine.foes_of(player_id).has(pid):
		_show_toast("%s 是你的队友，不能成为目标" % _display_name(pid))
		return
	if tag == "nullification":
		_show_toast("【烦死了】仅能在锦囊生效前响应")
		return
	if tag == "borrow_sword":
		_pick_borrow_target(pid)
		return
	if tag == "attack" and _halberd_multi():
		_pick_halberd_target(pid)
		return

	var targets: Array[String] = [pid]
	_play_selected(targets)


## 【方天画戟】把最后一张手牌当【肘】打时能一次点三个人：
## 这时候点座位不再是「打」，而是攒名单，得再点自己那下才出手。
func _halberd_multi() -> bool:
	if engine == null:
		return false
	var my: GameEngine.PlayerState = engine.get_player(player_id)
	return my != null and my.is_alive and engine._attack_max_targets(my) > 1


func _pick_halberd_target(pid: String) -> void:
	if pid == player_id:
		if _halberd_targets.is_empty():
			_show_toast("【方天画戟】：先点要【肘】的角色（最多三名），再点自己开打", true)
			return
		var chosen: Array[String] = []
		for t in _halberd_targets:
			chosen.append(t)
		_halberd_targets.clear()
		_play_selected(chosen)
		return
	if _halberd_targets.has(pid):
		_halberd_targets.erase(pid)
		_show_toast("已取消 %s，现在点着 %d 名目标" % [_display_name(pid), _halberd_targets.size()], true)
		_refresh()
		return
	if _halberd_targets.size() >= engine._attack_max_targets(engine.get_player(player_id)):
		_show_toast("【方天画戟】一次最多三名目标，点自己的玩家栏开打")
		return
	var card := _find_card(selected_card_id)
	if not _legal_targets(card).has(pid):
		_show_toast("%s 不在这一肘的范围内" % _display_name(pid))
		return
	_halberd_targets.append(pid)
	_show_toast("已选 %d 名目标：%s" % [_halberd_targets.size(), _halberd_names()], true)
	_refresh()


func _halberd_names() -> String:
	var out := ""
	for pid in _halberd_targets:
		out += ("、" if out != "" else "") + _display_name(pid)
	return out


## 借刀杀人需要两个目标：先点武器持有者，再点被【肘】的人。
func _pick_borrow_target(pid: String) -> void:
	if pid == player_id:
		_show_toast("不能选择自己")
		return
	if _borrow_holder == "":
		## 判断口径要和金框那一份完全一致：拿「我所有能指定为目标的座位」去筛持有者。
		## 以前这里传的是 [pid] 一个人，那位持有者在这份名单里够得到的只有他自己，
		## 于是每次点持有者都被挡回来——【借刀杀人】在桌面上根本用不出去。
		if not _borrow_holders(engine.foes_of(player_id)).has(pid):
			_show_toast("%s 当不了持有者：死了、没武器，或武器够不到别人" % _display_name(pid))
			return
		_borrow_holder = pid
		_show_toast("已取 %s 的武器，再点击被【肘】的目标" % _display_name(pid), true)
		_refresh()
		return
	var both: Array[String] = [_borrow_holder, pid]
	_borrow_holder = ""
	_play_selected(both)


## 技能瞄准模式下点击玩家：把已选手牌交出去。
func _fire_skill_aim(pid: String) -> void:
	var skill := _skill_aim
	if skill in engine._competition.KINDS:
		_clear_aim()
		_do_respond(engine.use_skill(player_id,"还要学数学呢",{"name":skill,"target":pid}))
		return
	if skill == "反间":
		## 【反间】不吃手牌选择：那张牌由引擎随机抽，这里只把目标送过去。
		_clear_aim()
		if pid == player_id:
			_show_toast("【反间】的目标必须是其他角色")
			_refresh()
			return
		var fr: Dictionary = engine.use_skill(player_id, "反间", {"target": pid})
		if not bool(fr.get("success", false)):
			_show_toast(String(fr.get("message", "发动失败")))
		_after_action()
		return
	var cards := _aim_cards_or_selected()
	if skill == GameEngine.ZHANGBA:
		## 牌没点齐就点人：留在瞄准态让他继续挑，别把他已经选好的牌清空。
		if cards.size() < 2:
			_show_toast("【丈八蛇矛】要两张手牌，现在只选了 %d 张" % cards.size())
			return
		if pid == player_id:
			_show_toast("【丈八蛇矛】的目标必须是其他角色")
			return
		_clear_aim()
		var ids: Array[String] = [pid]
		var result: Dictionary = engine.use_zhangba(player_id, cards, ids)
		if not bool(result.get("success", false)):
			_show_toast(String(result.get("message", "发动失败")))
		_after_action()
		return
	_clear_aim()
	if pid == player_id and skill != "天籁之音":
		_show_toast("【%s】的目标必须是其他角色" % skill)
		_refresh()
		return
	if cards.is_empty():
		_show_toast("请先选中要送出的手牌")
		_refresh()
		return
	var result: Dictionary = engine.use_skill(player_id, skill, {"target": pid, "cards": cards})
	if not bool(result.get("success", false)):
		_show_toast(String(result.get("message", "发动失败")))
	_after_action()


func _display_name(pid: String) -> String:
	var p := engine.get_player(pid) if engine != null else null
	return p.name if p != null else pid


func _toggle_lin_mode() -> void:
	_lin_mode = not _lin_mode
	_show_toast("【古一中】%s：本回合原有手牌%s按【底盘】结算"
			% ["开启" if _lin_mode else "关闭", "将" if _lin_mode else "不再"], true)
	if _lin_mode:
		_fx.pulse(_own_hero_box, GameTheme.GOLD, 0.5)
	Sfx.play("click")
	_refresh()


func _toggle_shen_mode() -> void:
	_shen_mode = not _shen_mode
	## 规则侧也认这个开关：关掉之后红桃/梅花/方片/黑桃都不再被当成对应牌，
	## 响应链（求桃、无懈、闪）也跟着退回原牌面。
	if engine != null:
		engine.use_skill(player_id,"神模式",{"on":_shen_mode})
	_shen_as = ""
	if _shen_btn != null:
		_shen_btn.text = "神模式 ON" if _shen_mode else "神模式"
		_shen_btn.add_theme_color_override("font_color",
				GameTheme.GOLD if _shen_mode else GameTheme.TEXT)
		## 开启时整颗按钮浸一层金色，和普通按钮一眼分得开。
		_shen_btn.modulate = Color(1.3, 1.12, 0.62) if _shen_mode else Color(1, 1, 1)
	if _own_hero_box != null:
		## 开着的时候头像镀一层金边呼吸光，一眼知道现在不是普通出牌。
		var tween := create_tween().set_loops() if _shen_mode else null
		if tween != null:
			tween.tween_property(_own_hero_box, "modulate", Color(1.25, 1.12, 0.75), 0.6)
			tween.tween_property(_own_hero_box, "modulate", Color(1, 1, 1), 0.6)
		else:
			_own_hero_box.modulate = Color(1, 1, 1)
	## 开/关都来一遍：屏幕金光一闪、头像炸一圈、手牌挨个弹一下。
	if _shen_mode:
		_shen_flash()
		_shen_burst()
		_shen_hand_pulse()
	Sfx.play("click" if not _shen_mode else "skill")
	_show_toast("神模式：开" if _shen_mode else "神模式：关", true)
	_refresh()


## 全屏金色闪光：铺一层 ColorRect，透明度 0→0.22→0 后自己回收。
func _shen_flash() -> void:
	var flash := ColorRect.new()
	flash.name = "ShenFlash"
	flash.color = Color(1.0, 0.84, 0.3, 0.0)
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flash)
	var tw := create_tween()
	tw.tween_interval(0.02)
	tw.tween_property(flash, "color", Color(1.0, 0.84, 0.3, 0.22), 0.12)
	tw.tween_property(flash, "color", Color(1.0, 0.84, 0.3, 0.0), 0.4)
	tw.tween_callback(flash.queue_free)


## 头像上炸一圈金环：复用特效层的 pulse。
func _shen_burst() -> void:
	if _fx == null or _own_hero_box == null:
		return
	_fx.pulse(_own_hero_box, Color(1.0, 0.84, 0.3), 0.6)


## 手牌逐张弹一下，像被神力点过一遍。
func _shen_hand_pulse() -> void:
	if _hand_box == null:
		return
	var kids := _hand_box.get_children()
	for i in kids.size():
		var view := kids[i] as Control
		if view == null:
			continue
		if not view.has_method("pop"):
			continue
		var tw := create_tween()
		tw.tween_interval(0.05 * i)
		tw.tween_callback(func():
			if is_instance_valid(view):
				view.call("pop"))


## 神模式下一张牌会被当成什么：红桃→大台北、梅花→肘；其余返回空串按原牌打。
func _shen_convert(card: Dictionary) -> String:
	if not _shen_mode:
		return ""
	if _my_hero_name() != "神·薛祺畅":
		return ""
	var my = engine.get_player(player_id) if engine != null else null
	if my == null:
		return ""
	## 四种花色四种金卡：红桃当桃、方片当闪、梅花当肘、黑桃当无懈。
	## 牌本身是不是基本牌都不打紧——发出去时由 _play_selected 决定能不能按原牌打。
	match int(card.get("suit", -1)):
		CardData.Suit.HEARTS:
			return "peach"
		CardData.Suit.DIAMONDS:
			return "dodge"
		CardData.Suit.CLUBS:
			return "attack"
		CardData.Suit.SPADES:
			return "nullification"
	return ""


func _play_selected(targets: Array[String]) -> void:
	var card_id := selected_card_id
	var card := _find_card(card_id)
	var tag := GameEngine.card_tag(card)
	selected_card_id = -1
	targeting_mode = false
	_borrow_holder = ""
	## 【全能的神】是可选技：受伤时红桃牌能当大台北，但默认按原牌打。
	## 这里先问一句，玩家点「当大台北」才传 use_as，否则红桃装备、锦囊照原样生效。
	var my = engine.get_player(player_id) if engine != null else null
	var as_tag := _shen_as
	_shen_as = ""
	if _lin_mode and my != null and my.hero_name == "神·林慕远" \
			and my.lin_origin_ids.has(card_id):
		## 【古一中…】：开着的回合里，快照里的原有手牌点出去按【底盘】结算。
		_do_play(card_id, [] as Array[String], "dizhi")
		return
	if as_tag == "attack":
		if my != null and not engine._attack_limit_reached(my):
			_do_play(card_id, targets, "attack")
			return
		## 本回合已经出过【肘】：这张梅花牌按原样打（装备照装、锦囊照放），
		## 不然一开神模式，梅花装备就全变成「不能出的牌」。
		_do_play(card_id, targets if _needs_target(card) else ([] as Array[String]), "")
		return
	if as_tag == "peach" and my != null and my.hp < my.max_hp:
		_do_play(card_id, targets, "peach")
		return
	## 方片「闪」、黑桃「无懈」只能响应不能主动打：按原牌出，别卡住操作。
	## 不在神模式里才逐张问；开着模式就按花色直接转换。
	if my != null and engine._peach_convert_tag(my, card, tag) != "":
		_ask_peach_convert(card_id, card, targets)
		return
	_do_play(card_id, targets, "")


## 红桃牌可当【大台北】时的小选择框：两个按钮之外也给「取消」，免得误点。
func _ask_peach_convert(card_id: int, card: Dictionary, targets: Array[String]) -> void:
	var overlay := Control.new()
	overlay.name = "PeachChoice"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.01, 0.03, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var panel := GameTheme.make_panel(GameTheme.CARD_BG, 8)
	panel.custom_minimum_size = Vector2(400, 0)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(GameTheme.label("【全能的神】可以把这张【%s】当【大台北】使用" % str(card.get("name", "")),
			GameTheme.FONT_SIZE_BODY, GameTheme.TEXT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var use_peach := GameTheme.make_table_button("当大台北", GameTheme.ACCENT, GameTheme.FONT_SIZE_BODY)
	use_peach.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	use_peach.pressed.connect(func():
		overlay.queue_free()
		_do_play(card_id, targets, "peach"))
	row.add_child(use_peach)
	var keep := GameTheme.make_table_button("按原牌使用", GameTheme.ACCENT2, GameTheme.FONT_SIZE_BODY)
	keep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keep.pressed.connect(func():
		overlay.queue_free()
		_do_play(card_id, targets, ""))
	row.add_child(keep)
	var cancel := GameTheme.make_table_button("取消", GameTheme.PANEL, GameTheme.FONT_SIZE_SMALL)
	cancel.pressed.connect(func():
		overlay.queue_free()
		_refresh())
	box.add_child(cancel)


func _do_play(card_id: int, targets: Array[String], use_as: String) -> void:
	var result: Dictionary = engine.play_card(player_id, card_id, targets, use_as)
	if not bool(result.get("success", false)):
		_show_toast(String(result.get("message", "无法使用")))
		_refresh()
		return
	_after_action()


func _on_card_info(card_id: int) -> void:
	var card := _find_card(card_id)
	if card.is_empty():
		return
	_show_toast(CardData.describe(card), true)


func _find_card(card_id: int) -> Dictionary:
	var my = engine.players.get(player_id)
	if my == null:
		return {}
	for card in my.hand_cards:
		if int(card.get("card_id", -1)) == card_id:
			return card
	return {}


func _needs_target(card: Dictionary) -> bool:
	if card.is_empty():
		return false
	match GameEngine.card_tag(card):
		"attack", "competition", "duel", "discard", "steal", "borrow_sword", "indulgence", "void", "dice":
			return true
	return false


# ---------------------------------------------------------------------------
# 日志
# ---------------------------------------------------------------------------

func _update_log(state: Dictionary) -> void:
	var logs: Array = _as_array(state.get("game_log"))
	## 服务器只回传最近 20 条，日志是一个滑动窗口，用条数判断新增会在满 20 条后
	## 永久失效。这里改用「上次窗口的尾部 = 这次窗口的头部」求重叠，
	## 重叠之后的行才是这一帧新出现的。
	var fresh := logs.slice(_log_overlap(logs))
	var first_window := _prev_log_lines.is_empty()
	_prev_log_lines = logs.duplicate()
	if fresh.is_empty():
		return
	_log_view.clear()
	for line in logs:
		_log_view.append_text(_colorize_log(String(line)) + "\n")
	_play_fx(fresh, state)
	## 刚进桌拿到的那 20 行是历史，不是这一帧新写的：不认地基的话一坐下就替别人喊一声。
	if not first_window:
		_play_attack_voices(fresh)


## 返回 logs 开头有多少行已经在上一版窗口里出现过（即新增行的起始下标）。
func _log_overlap(logs: Array) -> int:
	var prev := _prev_log_lines
	var n := mini(prev.size(), logs.size())
	for k in range(n, 0, -1):
		var matched := true
		for i in k:
			if String(prev[prev.size() - k + i]) != String(logs[i]):
				matched = false
				break
		if matched:
			return k
	return 0


# ---------------------------------------------------------------------------
# 桌面特效：实现在 table_fx.gd（TableFx）。
# 转发壳保证 _update_log、焦点框、飞牌动画这些旧调用点一行不用改。
# ---------------------------------------------------------------------------

static func is_attack_play_line(line: String) -> bool:
	return FxDir.is_attack_play_line(line)


func _play_attack_voices(lines: Array) -> void:
	_fx_dir._play_attack_voices(lines)


func _play_fx(lines: Array, state: Dictionary) -> void:
	_fx_dir._play_fx(lines, state)


## 测试与开发工具直接按名字 call 这个两个：留壳，别让 call 找不到。
func _fx_events(lines: Array, state: Dictionary) -> Array:
	return _fx_dir._fx_events(lines, state)


func _fx_damage(pid: String, amount: int) -> void:
	_fx_dir._fx_damage(pid, amount)


func _fx_local(p: Vector2) -> Vector2:
	return _fx_dir._fx_local(p)


func _seat_anchor(pid: String) -> Control:
	return _fx_dir._seat_anchor(pid)


func _colorize_log(line: String) -> String:
	## 关键输赢信息加重：阵亡/濒死/受伤/判定 用粗红并打头一个 ◆，
	## 一眼能从流水里挑出来；技能和用牌只上色不加粗，免得整屏都在喊。
	if line.contains("阵亡") or line.contains("濒死") or line.contains("受到") \
			or line.contains("判定"):
		return "[color=#ff8a80][b]◆ %s[/b][/color]" % line
	if line.contains("回复") or line.contains("大台北"):
		return "[color=#8be28f]%s[/color]" % line
	if line.contains("发动"):
		return "[color=#f0c040][b]%s[/b][/color]" % line
	if line.contains("回合") or line.contains("==="):
		return "[color=#f0c040]%s[/color]" % line
	if line.contains("使用"):
		return "[color=#8ab4f8]%s[/color]" % line
	return "[color=#9a9ab0]%s[/color]" % line


# ---------------------------------------------------------------------------
# 响应面板
# ---------------------------------------------------------------------------

func _update_response_panel(state: Dictionary) -> void:
	GameTheme.clear_children_sync(_response_box)
	## 每次重建都重新认一遍「超时该点谁」，别拿上一轮的闭包替玩家按按钮。
	_prompt_auto = Callable()
	_prompt_note = "放弃"
	## 换了一类问句（比如从「出闪」变成「出无懈」）才把旧选择丢掉；
	## 同一类问句里刷新状态时保留玩家选好的那张。
	var now_kind := _response_kind()
	## 只在「上一类问句非空且换了类」时清选择：问句刚出现时 ptype 还是空的，
	## 这时清掉会把玩家刚点的那张一并抹掉（第一下点了没反应就是这个）。
	if now_kind == "" or (_response_pick_type != "" and now_kind != _response_pick_type):
		_response_pick = -1
	_response_pick_type = now_kind

	var pa: Dictionary = state.get("pending_action", {})
	if pa.get("type") != "await_pick_card" or pa.get("mode") != "discard" or not _pending_waits_for_me(pa):
		_close_pick_overlay()
	if String(pa.get("type", "")) != "await_harvest":
		_close_harvest_overlay()
	if String(pa.get("type", "")) != "await_nullify":
		## 「已经替他跳过」只在同一条询问链里算数：链一换人就得重新判断。
		_nullify_skip_key = ""
	## 选牌模式只服务两个问句，别的状态一进来就收掉：
	## 留着它的话，下一次点手牌会被当成还在挑弃牌。
	if String(pa.get("type", "")) not in ["await_axe_discard","await_skill"] and not _in_my_discard(state):
		_close_hand_pick()
	if pa.get("type") == "await_competition" and player_id not in pa.waiting:
		var tip := "已锁定，等待对方选择" if player_id in [pa.source,pa.target] else "等待双方暗选"
		_build_response("【%s】%s" % [pa.card.name,tip],[])
	if pa.is_empty() or not _pending_waits_for_me(pa):
		if String(state.get("turn_phase_name", "")) == "DISCARD" \
				and String(state.get("current_player_id", "")) == player_id:
			_build_discard_prompt(state)
		_sync_prompt_countdown(state)
		return

	var t := String(pa.get("type", ""))
	match t:
		"await_dodge":
			_build_response("需要打出【闪】" + _pick_hint("dodge"), [
					["出【闪】", func(): _respond_with("dodge", func(cid): return engine.respond_dodge(player_id, cid))],
					["放弃", func(): _do_respond(engine.respond_dodge(player_id, -1))],
			])
		"await_competition":
			_build_response("【%s】暗选，不消耗手牌" % pa.card.name, [
				["锁定【肘】", _choose_competition.bind("肘")],
				["锁定【闪】", _choose_competition.bind("闪")],
			])
			_prompt_note = "随机选择"
			_prompt_auto = _auto_competition
		"await_duel":
			_build_response("【垫脚】轮到你出【肘】" + _pick_hint("attack"), [
					["出【肘】", func(): _respond_with("attack", func(cid): return engine.respond_duel(player_id, cid))],
					["不出", func(): _do_respond(engine.respond_duel(player_id, -1))],
			])
		"await_aoe":
			var trick := String(pa.get("trick_name", "锦囊"))
			var need := "肘" if String(pa.get("trick_tag", "")) == "barbarian" else "闪"
			var need_tag := "attack" if need == "肘" else "dodge"
			_build_response("【%s】：请打出【%s】%s" % [trick, need, _pick_hint(need_tag)], [
					["出【%s】" % need, func(): _respond_with(need_tag, func(cid): return engine.respond_aoe(player_id, cid))],
					["承受伤害", func(): _do_respond(engine.respond_aoe(player_id, -1))],
			])
		"await_nullify":
			var trick2 := String(pa.get("trick_name", "锦囊"))
			var nid := _response_id("nullification")
			if nid < 0:
				## 手里一张【烦死了】都没有，这一轮就没有第二种结果：
				## 摆个灰按钮让全桌等玩家点一下「不出」纯属排队，直接替他跳过。
				_auto_skip_nullify(state)
				return
			var who := String(pa.get("target", pa.get("weapon_holder", "")))
			var scope := "对 " + _name_of(state, who) if who != "" else ""
			if pa.get("stage") == "judge_effect":
				scope += "（判定前）"
			var verb := "抵消" if pa.get("effective", true) else "恢复"
			var label := "用【烦死了】%s【%s】%s的效果？%s" % [verb, trick2, scope, _pick_hint("nullification")]
			_build_response(label, [
					["出【烦死了】", func(): _respond_with("nullification", func(cid): return engine.respond_nullify(player_id, true, cid))],
					["不出", func(): _do_respond(engine.respond_nullify(player_id, false, -1))],
			])
		"await_skill":
			var skill := String(pa.skill)
			var need := int(pa.get("need", 0))
			if need > 0:
				_open_hand_pick(state, need, skill)
			else:
				_close_hand_pick()
			var info := "是否发动【%s】？" % skill
			if pa.has("prompt"):
				info = str(pa.prompt)
			if skill == "周P":
				info = "发动【周P】少摸一张牌，追加一次出牌阶段？"
			if need > 0:
				info += " 选 %d 张手牌 %s" % [need, _hand_pick_note()]
			_build_response(info, [
				["发动", func(): _answer_skill(skill, true), need > 0 and _hand_pick_ids.size() != need],
				["放弃", func(): _answer_skill(skill, false)],
			])
		"await_qin":
			var src2 := _name_of(state, String(pa.get("source", "")))
			var ask := "【%s】打在你身上：弃 1 个「秦」——令其失效，还是吃伤害并用【月考】反击？" % src2
			_build_response(ask, [
					["弃秦·令其失效", func(): _do_respond(engine.respond_qin(player_id, "cancel"))],
					["弃秦·吃伤害发月考", func(): _do_respond(engine.respond_qin(player_id, "accept"))],
					["不使用秦", func(): _do_respond(engine.respond_qin(player_id, "none"))],
			])
		"await_play":
			## 出牌轮到自己也要有时间限制：整桌都在等这一手，挂机不该白占。
			## 到点结束回合，和服务器托管同一条路（它会顺手把超上限的牌弃掉）。
			_prompt_auto = _on_end_turn
			_prompt_note = "结束回合"
		"await_peach":
			var dying_pid := String(pa.get("dying", ""))
			var dying_name := "你" if dying_pid == player_id else _name_of(state, dying_pid)
			var pid2 := _response_id("peach")
			_build_response("%s 濒死，使用【大台北】预计回复 %d 点。是否救援？%s" % [dying_name,int(pa.get("expected_heal",1)), _pick_hint("peach")], [
					["出【大台北】", func(): _respond_with("peach", func(cid): return engine.respond_peach(player_id, true, cid)), pid2 < 0],
					["不出", func(): _do_respond(engine.respond_peach(player_id, false, -1))],
			])
		"await_borrow_sword":
			var victim := _name_of(state, String(pa.get("victim", "")))
			var bid := _response_id("attack")
			_build_response("【借刀杀人】：对 %s 出【肘】或交出武器%s" % [victim, _pick_hint("attack")], [
					["出【肘】", func(): _respond_with("attack", func(cid): return engine.respond_borrow_sword(player_id, cid)), bid < 0],
					["拒绝", func(): _do_respond(engine.respond_borrow_sword(player_id, -1))],
			])
		"await_pick_card":
			_build_pick_card_prompt(pa)
		"await_harvest":
			_build_harvest_prompt(pa)
		"await_weapon_choice":
			## 武器追加效果：这一刀已经落地，接下来的一手要额外付代价，
			## 所以问一句。单机和联机走的是同一个引擎方法，不用再分 NetEngine。
			var wname := String(pa.get("weapon", "武器"))
			var wtarget := _name_of(state, String(pa.get("target", "")))
			_build_response(_weapon_choice_label(wname, wtarget), [
					["发动", func(): _do_respond(engine.respond_weapon_choice(player_id, true))],
					["放弃", func(): _do_respond(engine.respond_weapon_choice(player_id, false))],
			])
		"await_axe_discard":
			_build_axe_prompt(state, pa)
		"await_fanjian":
			## 【反间】那张牌由发动的人随机交出，猜的人只赌花色：
			## 四选一，无论猜没猜中牌都归他，猜错再挨 1 点。
			var fsrc := _name_of(state, String(pa.get("source", "")))
			_build_response("【反间】：%s 交出一张手牌，猜中花色免这 1 点伤害" % fsrc, [
					["黑桃", func(): _do_respond(engine.respond_fanjian(player_id, "黑桃"))],
					["红桃", func(): _do_respond(engine.respond_fanjian(player_id, "红桃"))],
					["梅花", func(): _do_respond(engine.respond_fanjian(player_id, "梅花"))],
					["方块", func(): _do_respond(engine.respond_fanjian(player_id, "方块"))],
			])
		_:
			pass
	_sync_prompt_countdown(state)


func _choose_competition(choice: String) -> void:
	if _is_paused():
		return
	if not online_mode and _contest_deadline_ms > 0 and Time.get_ticks_msec() >= _contest_deadline_ms:
		_auto_competition()
		return
	_do_respond(engine.use_skill(player_id,"竞赛选择",{"choice":choice}))


func _auto_competition() -> void:
	if not online_mode and not _is_paused() and engine._pending_type() == "await_competition" \
			and player_id in engine.pending_action.waiting:
		_do_respond(engine._competition.auto_pick(player_id))


func _answer_skill(skill: String, accept: bool) -> void:
	var ids := _hand_pick_ids.duplicate()
	_close_hand_pick()
	var response: Dictionary = engine.use_skill(player_id, "响应技能", {"skill":skill,"accept":accept,"ids":ids})
	_do_respond(response)


var _nullify_skip_key := ""


## 替手里没有【烦死了】的人直接答「不出」。
## 引擎开链时按持牌情况排队，问不到不该问的人，但队列是开链那一刻算的：
## 中途牌被顺走、或服务器与本地手牌镜像差一拍，就会出现「问一个交不出牌的人」。
## 同一轮只发一次：状态包回来之前面板还会被反复重建，
## 联机时每发一次就是往服务器塞一条多余的操作。
func _auto_skip_nullify(state: Dictionary) -> void:
	var key := _prompt_key_of(state)
	if key == _nullify_skip_key:
		return
	_nullify_skip_key = key
	engine.respond_nullify(player_id, false, -1)
	_after_action()


## 武器追加效果的问话：四把武器代价各不相同，一句话讲清「发动」要付什么。
func _weapon_choice_label(weapon: String, target: String) -> String:
	match weapon:
		"青龙偃月刀":
			return "【青龙偃月刀】：再对 %s 出一张【肘】" % target
		"贯石斧":
			return "【贯石斧】：弃两张手牌，这刀照样命中 %s" % target
		"寒冰剑":
			return "【寒冰剑】：不造成伤害，改弃 %s 两张牌" % target
		"麒麟弓":
			return "【麒麟弓】：弃掉 %s 的一匹马" % target
	return "是否发动【%s】" % weapon


## 长度随牌数变的那一排（顺手牵羊的候选牌、家委会亮出的整池牌）必须
## 装在横向 ScrollContainer 里：直接挂到 _response_box 上的话，它那 8×78=652 的最小宽度
## 会一路传到中央列，把右侧日志面板挤出窗口 —— 和「全屏被遮挡」是同一个病。
## 横向让给滚动条，纵向照旧按内容长（vertical 关掉滚动，最小高度才会往上冒）。
func _scroll_row(sep: int) -> HBoxContainer:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_response_box.add_child(sc)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", sep)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	sc.add_child(row)
	return row


func _build_response(caption: String, actions: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_response_box.add_child(row)

	row.add_child(GameTheme.label(caption, GameTheme.FONT_SIZE_BODY, GameTheme.GOLD))
	for spec in actions:
		var text := String(spec[0])
		var cb: Callable = spec[1]
		var disabled := bool(spec[2]) if spec.size() > 2 else false
		var btn := GameTheme.make_table_button(text, GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL)
		btn.disabled = disabled
		btn.pressed.connect(cb)
		row.add_child(btn)
	## 约定：最后一个可点按钮就是「被动选项」（不出 / 放弃 / 承受伤害），
	## 倒计时到点替玩家点的正是它——玩家不表态时本来就该走这条。
	if not actions.is_empty():
		var last: Array = actions[actions.size() - 1]
		var can_press := not (bool(last[2]) if last.size() > 2 else false)
		if can_press and last[1] is Callable:
			_prompt_auto = last[1]


var _pick_overlay: ColorRect
var _pick_options := []


func _close_pick_overlay() -> void:
	if is_instance_valid(_pick_overlay):
		_pick_overlay.hide()
		_pick_overlay.queue_free()
	_pick_overlay = null
	_pick_options = []


const PICK_PADDING := 4
const PICK_GAP := 8
const PICK_SIZE := Vector2(CardView.W, CardView.H) + Vector2.ONE * PICK_PADDING * 2


func _center_pick_grid(target_name: String, count: int) -> GridContainer:
	_pick_overlay = ColorRect.new()
	_pick_overlay.name = "PickCardOverlay"
	_pick_overlay.color = Color(0.02, 0.02, 0.05, 0.55)
	add_child(_pick_overlay)
	_pick_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	_pick_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := GameTheme.make_panel(Color("#0b111cf2"), 10)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var title := GameTheme.label("【小测】选择要弃置的牌", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var columns := clampi(floori((size.x - 80 + PICK_GAP) / (PICK_SIZE.x + PICK_GAP)), 1, 8)
	var rows := ceili(float(count) / columns)
	var visible_rows := clampi(floori((size.y - 160 + PICK_GAP) / (PICK_SIZE.y + PICK_GAP)), 1, 3)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	scroll.custom_minimum_size.y = mini(rows, visible_rows) * (PICK_SIZE.y + PICK_GAP) - PICK_GAP
	box.add_child(scroll)
	var grid := GridContainer.new()
	grid.name = "PickCards"
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", PICK_GAP)
	grid.add_theme_constant_override("v_separation", PICK_GAP)
	scroll.add_child(grid)
	var note := GameTheme.label("%s 的手牌朝下，装备朝上" % target_name, GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.custom_minimum_size.y = title.get_combined_minimum_size().y
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_child(note)
	_pick_overlay.modulate.a = 0.0
	_pick_overlay.create_tween().tween_property(_pick_overlay, "modulate:a", 1.0, 0.14)
	return grid


func _build_pick_card_prompt(pa: Dictionary) -> void:
	var mode := String(pa.get("mode", "discard"))
	var verb := "弃置" if mode == "discard" else "获得"
	var target_name := _name_of(engine.get_game_state(player_id), String(pa.get("target", "")))
	_build_response("请选择要%s %s 的一张牌" % [verb, target_name], [])

	var opts: Array = pa.get("options", [])
	if mode == "discard":
		_prompt_auto = _do_respond_pick.bind(-1)
		_prompt_note = "随机弃置一张牌"
		if is_instance_valid(_pick_overlay) and _pick_options == opts:
			return
		_close_pick_overlay()
		_pick_options = opts.duplicate(true)
		var cards := _center_pick_grid(target_name, opts.size())
		var target := engine.get_player(String(pa.get("target", "")))
		var equipment := {}
		if target != null:
			for item in target.equipment_cards():
				equipment[int(item.card_id)] = item
		for option in opts:
			var cid := int(option.get("card_id", -1))
			var button := Button.new()
			button.flat = true
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			button.custom_minimum_size = PICK_SIZE
			if not equipment.has(cid):
				button.tooltip_text = "手牌"
				var back := CardPile.new()
				back.single_back = true
				back.custom_minimum_size = Vector2(CardView.W, CardView.H)
				button.add_child(back)
			else:
				var view := CardView.new()
				view.setup(equipment[cid])
				button.tooltip_text = view.tooltip_text
				button.add_child(view)
			var tile := button.get_child(0) as Control
			tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.size = Vector2(CardView.W, CardView.H)
			tile.position = Vector2.ONE * PICK_PADDING
			button.pressed.connect(_do_respond_pick.bind(cid))
			cards.add_child(button)
		return
	var grid := _scroll_row(6)
	for o in opts:
		var od: Dictionary = o
		var text := String(od.get("name", "?"))
		var btn := GameTheme.make_table_button(text, GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL)
		if bool(od.get("hidden", false)):
			btn.tooltip_text = text
			btn.text = ""
			btn.flat = true
			btn.custom_minimum_size = CardPile.FACE_SIZE + Vector2.ONE * PICK_PADDING * 2
			var back := CardPile.new()
			back.single_back = true
			back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			back.size = CardPile.FACE_SIZE
			back.position = Vector2.ONE * PICK_PADDING
			btn.add_child(back)
		btn.pressed.connect(_do_respond_pick.bind(int(od.get("card_id", -1))))
		grid.add_child(btn)
	var cancel := GameTheme.make_table_button("放弃", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL)
	cancel.pressed.connect(_do_respond_pick.bind(-1))
	grid.add_child(cancel)
	_prompt_auto = _do_respond_pick.bind(-1)


func _do_respond_pick(card_id: int) -> void:
	_do_respond(engine.respond_pick_card(player_id, card_id))


## 【家委会】：亮出与存活人数等量的牌，从使用者起按座位各选一张。
## 选牌界面直接铺在屏幕正中：这是五个人轮流看同一堆牌，挤在手牌条里没人看得清。
var _harvest_overlay: Control


func _build_harvest_prompt(pa: Dictionary) -> void:
	if _harvest_overlay != null and is_instance_valid(_harvest_overlay):
		return
	var picker := _name_of(engine.get_game_state(player_id), String(pa.get("picker", "")))
	_build_response("【家委会】：轮到 %s 选牌" % picker, [])
	var pool := _as_array(pa.get("pool", []))

	var overlay := ColorRect.new()
	overlay.name = "HarvestOverlay"
	overlay.color = Color(0.02, 0.02, 0.05, 0.55)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	move_child(overlay, get_child_count() - 1)
	_harvest_overlay = overlay

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	var panel := GameTheme.make_panel(Color("#0b111cf2"), 10)
	panel.custom_minimum_size = Vector2(660, 0)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	box.add_child(GameTheme.label("【家委会】：%s 选一张牌" % picker,
			GameTheme.FONT_SIZE_HERO, GameTheme.GOLD))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	for raw in pool:
		var card: Dictionary = raw
		var view := CardView.new()
		view.setup(card, false, true)
		view.set_backdrop(GameTheme.CARD_BG)
		view.clicked.connect(_on_harvest_pick)
		row.add_child(view)
	box.add_child(GameTheme.label("选一张收进手里；超时自动拿第一张",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM))
	if not pool.is_empty():
		## 家委会必须选一张，没有「不出」可点，超时就拿第一张。
		_prompt_auto = _on_harvest_pick.bind(int((pool[0] as Dictionary).get("card_id", -1)))


func _close_harvest_overlay() -> void:
	if _harvest_overlay != null and is_instance_valid(_harvest_overlay):
		_harvest_overlay.queue_free()
	_harvest_overlay = null


func _on_harvest_pick(card_id: int) -> void:
	_close_harvest_overlay()
	_do_respond(engine.respond_harvest(player_id, card_id))


func _build_discard_prompt(state: Dictionary) -> void:
	var my: GameEngine.PlayerState = engine.players.get(player_id)
	if my == null:
		return
	var over := my.hand_cards.size() - my.hand_limit()
	if over <= 0:
		_build_response("手牌未超出上限，可直接结束回合", [])
		_prompt_auto = _on_end_turn
		_prompt_note = "结束回合"
		return
	_open_hand_pick(state, over, "discard")
	_build_response("弃牌阶段：点手牌选要弃置的牌（还需弃置 %d 张，可一次点几张）%s" % [
			over, _hand_pick_note()], [
			["弃置选中的 %d 张" % _hand_pick_ids.size(), _confirm_hand_pick,
					_hand_pick_ids.is_empty()],
	])
	## 最后一张按钮要先选中牌才有效，倒计时不能点它，单独给一条自动弃牌。
	_prompt_auto = _auto_discard.bind(over)
	_prompt_note = "弃牌"


## 弃牌阶段挂机：引擎不替玩家判断哪张更有用，从手牌末尾凑够数弃掉。
func _auto_discard(over: int) -> void:
	var my: GameEngine.PlayerState = engine.players.get(player_id)
	if my == null:
		return
	var ids: Array[int] = []
	for i in range(my.hand_cards.size() - 1, -1, -1):
		if ids.size() >= over:
			break
		ids.append(int(my.hand_cards[i].get("card_id", -1)))
	_do_respond(engine.discard_to_limit(player_id, ids))


## 【贯石斧】的选牌问句：这一刀已经决定要落，代价是弃两张自己挑的手牌。
## 没有「放弃」可点——引擎开这道问句之前就已经确认过手里够两张了。
func _build_axe_prompt(state: Dictionary, pa: Dictionary) -> void:
	var need := maxi(1, int(pa.get("need", 2)))
	_open_hand_pick(state, need, "axe")
	var target := _name_of(state, String(pa.get("target", "")))
	_build_response("【贯石斧】：点两张手牌弃置，这刀照样命中 %s　%s" % [
			target, _hand_pick_note()], [
			["弃置这 %d 张并命中" % _hand_pick_ids.size(), _confirm_hand_pick,
					_hand_pick_ids.size() < need],
	])
	## 到点没挑：不作废这一刀，按引擎的默认顺序弃前两张把结算走完。
	_prompt_auto = func(): _do_respond(engine.respond_axe_discard(player_id, []))
	_prompt_note = "自动弃牌"


func _confirm_hand_pick() -> void:
	if _hand_pick_ids.is_empty():
		_show_toast("请先点击选择手牌")
		return
	var ids := _hand_pick_ids.duplicate()
	var result: Dictionary = engine.discard_to_limit(player_id, ids) \
			if _hand_pick_kind == "discard" \
			else engine.respond_axe_discard(player_id, ids)
	if not bool(result.get("success", false)):
		## 没 accepted 就别把玩家挑的牌抹掉：让他看清那句原因，改两张再点一次。
		_show_toast(String(result.get("message", "操作失败")))
		_refresh()
		return
	_close_hand_pick()
	_after_action()


func _in_my_discard(state: Dictionary) -> bool:
	return String(state.get("turn_phase_name", "")) == "DISCARD" \
			and String(state.get("current_player_id", "")) == player_id


## 打开/保持「从手里挑牌」模式。同一张问句反复重建面板时不能清掉已选的牌，
## 所以只有问句换了、或者张数上限变了才重开一轮。
func _open_hand_pick(state: Dictionary, need: int, kind: String) -> void:
	if _hand_pick_kind != kind or _hand_pick_need != need:
		_hand_pick_ids.clear()
	_hand_pick_kind = kind
	_hand_pick_need = maxi(1, need)
	_prune_hand_pick(state)


func _close_hand_pick() -> void:
	if _hand_pick_need == 0 and _hand_pick_ids.is_empty():
		return
	_hand_pick_need = 0
	_hand_pick_kind = ""
	_hand_pick_ids.clear()


## 挑到一半牌被顺走、或者上一轮没清干净：把手里已经不存在的牌号摘掉。
func _prune_hand_pick(state: Dictionary) -> void:
	var live := {}
	for raw in _my_hand_from_state(state):
		live[int((raw as Dictionary).get("card_id", -1))] = true
	for i in range(_hand_pick_ids.size() - 1, -1, -1):
		if not live.has(_hand_pick_ids[i]):
			_hand_pick_ids.remove_at(i)


func _hand_pick_note() -> String:
	if _hand_pick_ids.is_empty():
		return ""
	return "已选 %d/%d 张：%s" % [_hand_pick_ids.size(), _hand_pick_need, _hand_pick_names()]


func _hand_pick_names() -> String:
	var out := ""
	for cid in _hand_pick_ids:
		out += ("、" if out != "" else "") + String(_find_card(cid).get("name", "?"))
	return out


# ---------------------------------------------------------------------------
# 响应倒计时
# ---------------------------------------------------------------------------

## 询问挂在那儿最磨人：给个上限，到点替玩家点掉被动选项。
## 单机真的代点；联机只把服务器的托管时长显示出来，收尾交给服务器，
## 两边都点会各发一次操作，第二次必然被引擎判成「现在不需要响应」。
var _prompt_left := 0.0
var _contest_deadline_ms := 0
# -2 表示没有新的宿主计时数据，-1 表示不限时。
var _contest_sync_ms := -2
var _prompt_shown := -1
var _prompt_auto := Callable()
var _prompt_key := ""
var _prompt_label: Label
var _net_prompt_seconds := 0
## 到点替玩家做的那件事，写进文案里：只说「放弃」没人看得出是结束回合还是弃牌。
var _prompt_note := "放弃"


func _tick_prompt(delta: float) -> void:
	if _prompt_left <= 0.0 and (_contest_deadline_ms == 0 or online_mode):
		return
	if _is_paused():
		if _prompt_key.begins_with("await_competition|"):
			return
		## 暂停时这张问句也一起冻住，恢复后由状态广播重记时。
		_prompt_left = 0.0
		_prompt_key = ""
		return
	if _contest_deadline_ms > 0:
		_prompt_left = maxi(0, _contest_deadline_ms - Time.get_ticks_msec()) / 1000.0
	else:
		_prompt_left = maxf(0.0, _prompt_left - delta)
	var shown := int(ceilf(_prompt_left))
	if shown != _prompt_shown and _prompt_label != null and is_instance_valid(_prompt_label):
		_prompt_shown = shown
		_prompt_label.text = _prompt_text(shown)
	if _prompt_left > 0.0:
		return
	var action := _prompt_auto
	_prompt_auto = Callable()
	if not _prompt_key.begins_with("await_competition|"):
		_prompt_key = ""
	if online_mode:
		return
	_show_toast("超时，已自动%s" % _prompt_note)
	if action.is_valid():
		action.call()


func _prompt_text(sec: int) -> String:
	return "%d 秒后系统托管" % sec if online_mode \
			else "%d 秒后自动%s" % [sec, _prompt_note]


## 挂在这轮的同一件事上就别重置倒计时：乱点一通把牌拖住的人，
## 不该靠无效操作一直白拿时间。
func _sync_prompt_countdown(state: Dictionary) -> void:
	_prompt_label = null
	var key := _prompt_key_of(state)
	if state.get("pending_action", {}).get("type") == "await_competition" and _prompt_waits_me(state):
		var now := Time.get_ticks_msec()
		if online_mode and _contest_sync_ms != -2:
			_prompt_left = maxi(0, _contest_sync_ms) / 1000.0
			_contest_sync_ms = -2
			_contest_deadline_ms = 0
		elif key != _prompt_key:
			_prompt_left = float(_net_prompt_seconds if online_mode else Settings.prompt_seconds)
			_contest_deadline_ms = 0
		elif _contest_deadline_ms > 0:
			_prompt_left = maxi(0, _contest_deadline_ms - now) / 1000.0
		_prompt_key = key
		if _is_paused():
			# 恰好到期时暂停，恢复后仍应执行代选，不能变成不限时。
			if _prompt_left > 0:
				_contest_deadline_ms = 0
			return
		if _contest_deadline_ms == 0 and _prompt_left > 0:
			_contest_deadline_ms = now + roundi(_prompt_left * 1000)
	else:
		_contest_deadline_ms = 0
		var secs := _prompt_limit_seconds(state)
		if secs <= 0.0:
			_prompt_left = 0.0
			_prompt_key = ""
			return
		if key != _prompt_key:
			_prompt_key = key
			_prompt_left = secs
	if _prompt_left <= 0.0:
		return
	_prompt_shown = -1
	var lbl := GameTheme.label(_prompt_text(int(ceilf(_prompt_left))),
			GameTheme.FONT_SIZE_SMALL,
			GameTheme.DANGER if _prompt_left <= 5.0 else GameTheme.GOLD)
	_response_box.add_child(lbl)
	_prompt_label = lbl


func _prompt_limit_seconds(state: Dictionary) -> float:
	if int(state.get("phase", 0)) != GameEngine.GamePhase.PLAYING:
		return 0.0
	if _is_paused():
		## 暂停期间服务器的托管也停了，别再拿进度条催人。
		return 0.0
	if not _prompt_waits_me(state):
		return 0.0
	if online_mode:
		return float(_net_prompt_seconds) if _net_prompt_seconds > 0 else 0.0
	if not _prompt_auto.is_valid():
		return 0.0
	return float(Settings.prompt_seconds)


## 只要「桌上有人在等我」就计时：别人的问句、我该弃的牌、轮到我出牌都算。
## 出牌阶段从前不催，可整桌同样在等这一手——限时是给牌桌节奏用的，
## 嫌它紧可以在设置里调大或干脆关掉（0 = 不限时）。
func _prompt_waits_me(state: Dictionary) -> bool:
	var pa: Dictionary = state.get("pending_action", {})
	if pa.is_empty():
		return String(state.get("turn_phase_name", "")) == "DISCARD" \
				and String(state.get("current_player_id", "")) == player_id
	return _pending_waits_for_me(pa)


## 和服务器 key 的思路一致：类型 + 该谁答 + 回合数 + 日志条数。
## 链条换人（无懈队首从 bot 变成我）日志会多一行、队首也会变，倒计时自然重来。
func _prompt_key_of(state: Dictionary) -> String:
	var pa: Dictionary = state.get("pending_action", {})
	var logs: Array = state.get("game_log", [])
	return "%s|%s|%d|%d|%s|%s|%s" % [String(pa.get("type", "discard")), _prompt_responder(pa),
			int(state.get("turn_number", 0)), logs.size(), pa.get("target",""),pa.get("effective",true),pa.get("skill","")]


func _prompt_responder(pa: Dictionary) -> String:
	match String(pa.get("type", "")):
		"await_dodge":
			return String(pa.get("target", ""))
		"await_competition":
			return player_id if player_id in pa.waiting else ""
		"await_duel":
			return String(pa.get("current", ""))
		"await_aoe", "await_nullify", "await_peach":
			var q: Array = pa.get("ask_queue", [])
			if q.is_empty():
				q = pa.get("queue", [])
			return String(q[0]) if not q.is_empty() else ""
		"await_harvest":
			return String(pa.get("picker", ""))
		"await_fanjian":
			return String(pa.get("target", ""))
		_:
			return String(pa.get("player", ""))


# ---------------------------------------------------------------------------
# 技能 / 回合
# ---------------------------------------------------------------------------

## 技能排上的按钮：只列真能点一下发动的。
## 数据表里 is_passive=false 的技不止这些——奸雄/连营是自动触发的，
## 奇袭是「拿黑牌当小测打出去」，突袭/国色这一版还没做规则。
## 把它们也做成按钮，玩家点到的只是一句驳回，还不如不摆。
func _active_skills() -> Array[String]:
	var out: Array[String] = []
	if _my_hero_name() == "郭伟宸":
		out.append_array(["物竞","数竞","化竞"])
	for s in HeroData.skills(_my_hero_name()):
		var sd: Dictionary = s
		var name := String(sd.get("name", ""))
		if not bool(sd.get("is_passive", false)) and GameEngine.CAST_SKILLS.has(name):
			out.append(name)
	return out


## 技能说明整行：只有换将时才重新拼字符串，玩家栏每帧刷新不跟着重排。
func _update_skill_line() -> void:
	if _skill_info_label == null:
		return
	var hero := _my_hero_name()
	if hero == _skill_line_key:
		return
	_skill_line_key = hero

	var out := ""
	for s in HeroData.skills(hero):
		var sd: Dictionary = s
		if out != "":
			out += "　"
		out += "【%s】%s" % [String(sd.get("name", "")), String(sd.get("description", ""))]
	_skill_info_label.text = out
	_skill_info_label.visible = false
	## 右侧一行放不下整段技能：截断显示，悬停给全文。
	_skill_info_label.tooltip_text = out


## 悬停手牌：把这一张的完整牌义铺在手牌区上方。
## 改名过的牌（肘 / 大台北 / 融侨楼废墟…）字面看不出用途，鼠标一停就得讲清楚。
func _on_hand_card_hovered(card: Dictionary) -> void:
	if engine != null and engine.is_judging():
		return
	if _card_info_label == null or _info_float == null:
		return
	_card_info_id = int(card.get("card_id", -1))
	_card_info_label.text = CardData.describe(card)
	_info_float.visible = true
	## 尺寸要等这一帧排完才知道，定位推到下一帧：先显示再量，框子才不会歪一半。
	_place_card_float.call_deferred()
	_layout_hand()


func _on_hand_card_left() -> void:
	_clear_card_info()
	_layout_hand()


func _clear_card_info() -> void:
	_card_info_id = -1
	if _info_float != null:
		_info_float.visible = false


func _my_hero_name() -> String:
	if engine == null or not engine.players.has(player_id):
		return ""
	var my: GameEngine.PlayerState = engine.players[player_id]
	return my.hero_name


func _on_skill_pressed(skill: String) -> void:
	if skill in engine._competition.KINDS:
		_clear_aim()
		_skill_aim = skill
		targeting_mode = true
		_refresh()
		return
	match skill:
		"苦肉":
			_do_respond(engine.use_skill(player_id, "苦肉", {}))
		"制衡":
			var ids := _aim_cards_or_selected()
			if ids.is_empty():
				_show_toast("请先点击要弃置的手牌（可多张）")
				return
			_clear_aim()
			_do_respond(engine.use_skill(player_id, "制衡", {"cards": ids}))
		"er":
			_do_respond(engine.use_skill(player_id,skill,{}))
		"可靠":
			var red := _aim_cards_or_selected()
			_clear_aim()
			_do_respond(engine.use_skill(player_id,skill,{"cards":red}))
		"仁德", "天籁之音", "gal高手", "会玩":
			var give := _aim_cards_or_selected()
			if give.is_empty():
				_show_toast("请先选择技能需要的手牌")
				return
			_skill_aim = skill
			pending_target_card_ids = give
			selected_card_id = -1
			targeting_mode = true
			_show_toast("再点击玩家栏中的目标", true)
			_refresh()
		"诛九族":
			_do_respond(engine.use_skill(player_id, "诛九族", {}))
		"肘击":
			var me: GameEngine.PlayerState = engine.get_player(player_id)
			if me == null or me.hero_name != "余鑫":
				_show_toast("只有余鑫可以发动【肘击】")
				return
			if me.zhouji_used:
				_show_toast("本回合已经使用过【肘击】")
				return
			var first_attack := -1
			for card in me.hand_cards:
				if engine._can_use_as_attack(me, card):
					first_attack = int(card.get("card_id", -1))
					break
			if first_attack < 0:
				_show_toast("手里没有【肘】，发不了【肘击】")
				return
			_skill_aim = "肘击"
			pending_target_card_ids = [first_attack]
			selected_card_id = -1
			targeting_mode = true
			_show_toast("再点击一名攻击范围内的其他角色：以【肘】击之", true)
			_refresh()
		"反间":
			## 反间不挑牌，那一手随机抽，所以进瞄准态前只要手里有牌就行。
			var zhou: GameEngine.PlayerState = engine.get_player(player_id)
			if zhou == null or zhou.hand_cards.is_empty():
				_show_toast("现在发动不了【反间】：手里得留一张牌交出去")
				return
			_skill_aim = "反间"
			pending_target_card_ids.clear()
			selected_card_id = -1
			targeting_mode = true
			_show_toast("再点击一名其他角色：随机交出一张手牌让他猜花色", true)
			_refresh()
		_:
			_show_toast("【%s】当前不可主动发动" % skill)


## 【丈八蛇矛】：点一下进选牌模式（再点一次退出），两张点齐后由玩家点目标出肘。
func _on_zhangba_pressed() -> void:
	Sfx.play("click")
	if engine == null:
		return
	if _skill_aim == GameEngine.ZHANGBA:
		_clear_aim()
		_show_toast("已收回【丈八蛇矛】", true)
		_refresh()
		return
	var my: GameEngine.PlayerState = engine.get_player(player_id)
	if not engine.zhangba_ready(my):
		_show_toast("现在发动不了【丈八蛇矛】：要轮到你出牌、这回合还没肘过、手里有两张牌")
		return
	var picked := _aim_cards_or_selected()
	_skill_aim = GameEngine.ZHANGBA
	pending_target_card_ids = picked
	selected_card_id = -1
	targeting_mode = false
	if picked.size() >= 2:
		_show_toast("已取两张手牌，再点击目标玩家", true)
	else:
		_show_toast("再点击 %d 张手牌，然后点目标" % (2 - picked.size()), true)
	_refresh()


## 键盘：H 提示、空格结束回合、Esc 让结算先退场。
## 只在没有输入框吃键的时候生效；聊天框获得焦点时整段跳过。
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if _chat_edit != null and _chat_edit.has_focus():
		return
	if engine != null and engine.is_judging() and key.keycode in [KEY_SPACE, KEY_H]:
		return
	match key.keycode:
		KEY_H:
			Sfx.play("click")
			_on_hint_pressed()
			get_viewport().set_input_as_handled()
		KEY_SPACE:
			if engine != null and engine.phase == GameEngine.GamePhase.PLAYING:
				Sfx.play("click")
				_on_end_turn()
				get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			if _menu_overlay != null and _menu_overlay.visible:
				Sfx.play("click")
				_close_main_menu(true)
				get_viewport().set_input_as_handled()
				return
			if _victory_panel != null and is_instance_valid(_victory_panel):
				Sfx.play("click")
				_on_back_to_menu()
				get_viewport().set_input_as_handled()


func _on_end_turn() -> void:
	var result := engine.end_turn(player_id)
	if not bool(result.get("success", false)):
		_show_toast(String(result.get("message", "无法结束回合")))
	_after_action()


## 机器人节拍：一次只走一步（一张牌或一次响应），中间停这么久。
## 以前整回合在同一帧里打完，飞牌和伤害数字全挤成一团，玩家根本看不清谁打了谁。
## 出牌要盯牌落在谁身上，响应（出闪/无懈/求大台北）拖太久反而卡手，所以两套时长。
const BOT_PLAY_SEC := 0.7
const BOT_REPLY_SEC := 0.32
## 一条链的步数上限：机器人之间理论上会收敛，真卡住了也不能把桌子永久占住。
const BOT_STEP_LIMIT := 400

var _bot_timer: Timer
var _bot_steps := 0


## 一次操作后刷新，并把机器人交给节拍器逐步接管。
func _after_action() -> void:
	_refresh()
	_kick_bots()


func _build_bot_timer() -> void:
	_bot_timer = Timer.new()
	_bot_timer.name = "BotStep"
	_bot_timer.one_shot = true
	_bot_timer.wait_time = BOT_PLAY_SEC
	_bot_timer.timeout.connect(_on_bot_step)
	add_child(_bot_timer)


## 让节拍器转起来；已经在跑就不重启，免得每一步都被拖回起点。
func _kick_bots() -> void:
	if bots == null or _bot_timer == null or engine == null or engine.is_judging():
		return
	if _is_paused():
		return
	if engine.phase != GameEngine.GamePhase.PLAYING:
		return
	_bot_steps = 0
	if not _bot_timer.is_stopped():
		return
	_bot_timer.start()


func _on_bot_step() -> void:
	if bots == null or engine == null or not bots.has_method("step_once"):
		return
	if _is_paused():
		return
	if engine.is_judging() or engine.phase != GameEngine.GamePhase.PLAYING or _bot_steps >= BOT_STEP_LIMIT:
		return
	var was_reply := _is_reply_pending()
	_bot_steps += 1
	var moved: bool = bots.call("step_once")
	_refresh()
	## 这一步确实推进了才排下一拍；轮到真人或有请求等真人时 step_once 返回 false，链条自己停下。
	if moved and not engine.is_judging():
		_bot_timer.wait_time = BOT_REPLY_SEC if was_reply else BOT_PLAY_SEC
		_bot_timer.start()


## 此刻悬着的是不是「响应类」请求（await_play 只是轮到的标记，不算）。
func _is_reply_pending() -> bool:
	if engine == null:
		return false
	var pa: Dictionary = engine.pending_action
	return not pa.is_empty() and String(pa.get("type", "")) != "await_play"


func _do_respond(result: Dictionary) -> void:
	if not bool(result.get("success", false)):
		_show_toast(String(result.get("message", "操作失败")))
		## 选了张不合格的牌：把这手退回去，玩家可以重新点一张再按按钮。
		_response_pick = -1
		_refresh()
		return
	_after_action()


func _name_of(state: Dictionary, pid: String) -> String:
	for info in state.get("players", []):
		if String(info["player_id"]) == pid:
			return String(info["name"])
	return pid


# ---------------------------------------------------------------------------
# 反馈
# ---------------------------------------------------------------------------

var _toast_label: Label
var _toast_panel: PanelContainer


## 顶部短提示。查牌义这类长文案也从这里走，所以套一块深色底板并放开行宽：
## 纯金字浮在桌布上读不清，长句还会被右侧日志面板切掉半截。
func _show_toast(msg: String, silent := false) -> void:
	if not silent:
		Sfx.play("error")
	if _toast_panel != null and is_instance_valid(_toast_panel):
		_toast_panel.queue_free()
	var panel := GameTheme.make_panel(Color("#0d1420ee"), 6)
	var box := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if box != null:
		box.content_margin_left = 14
		box.content_margin_right = 14
		box.content_margin_top = 8
		box.content_margin_bottom = 8
	panel.custom_minimum_size = Vector2(minf(520.0, size.x - 140.0), 0)

	_toast_label = GameTheme.label(msg, GameTheme.FONT_SIZE_BODY, GameTheme.GOLD)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(_toast_label)
	add_child(panel)
	_toast_panel = panel
	## 宽度要等排版才知道，居中放到下一帧；纵向贴顶栏下方，不压手牌。
	panel.position = Vector2(maxf(10.0, (size.x - panel.size.x) / 2.0), 84.0)
	_center_toast.call_deferred(panel)

	var tw := create_tween()
	panel.modulate.a = 1.0
	tw.tween_interval(2.2 if msg.length() > 40 else 1.4)
	tw.tween_property(panel, "modulate:a", 0.0, 0.5)
	tw.tween_callback(panel.queue_free)


func _center_toast(panel: PanelContainer) -> void:
	if not is_instance_valid(panel):
		return
	## 和 _place_card_float 同一个坑：autowrap 的 Label 排版前宽度是 0，
	## 报出的高度能顶到两三百像素，这块不在容器里的底板被撑大后没人替它缩。
	## 先按真宽度喂一次，再收最小尺寸，短提示才不会被画成一块盖住桌布的大黑框。
	var w := panel.custom_minimum_size.x
	if _toast_label != null and is_instance_valid(_toast_label):
		_toast_label.custom_minimum_size = Vector2(maxf(60.0, w - 28.0), 0)
	panel.reset_size()
	panel.position = Vector2(maxf(10.0, (size.x - panel.size.x) / 2.0), 84.0)


## 轮到谁就在牌堆上方打一行大字。自己的回合更大、更亮，并且从高处砸下来，
## 玩家切去看别的窗口，回来也能一眼知道该自己动了。
func _show_turn_banner(text: String, mine := false) -> void:
	if _banner == null:
		return
	var target := 62 if mine else 34
	_banner.text = text
	_banner.add_theme_color_override("font_color",
			GameTheme.GOLD if mine else Color(0.80, 0.83, 0.90))
	_banner.modulate.a = 0.0
	Sfx.play("turn")
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.set_parallel(true)
	## 字号从 1.8 倍收到本数＝「砸下来」的手感。动字号而不是动 scale，
	## 是为了不依赖 pivot：横幅尺寸随文字变化，锚点算不准中心。
	_banner_tween.tween_method(_set_banner_size.bind(target), float(target) * 1.8, float(target), 0.22) \
			.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.16)
	_banner_tween.chain()
	_banner_tween.tween_interval(1.1 if mine else 0.7)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.5)


func _set_banner_size(v: float, target: int) -> void:
	if _banner == null:
		return
	_banner.add_theme_font_size_override("font_size", maxi(target, int(round(v))))


var _last_turn_pid := ""


func _process(_delta: float) -> void:
	## 目标框跟着排版走：座位行可能刚被容器挪过位置。
	## 没选中牌时 _mark_pids 为空，这里一分钱不花。
	if not _mark_pids.is_empty():
		_sync_mark_rects()
	if not _focus_pid.is_empty():
		_sync_focus_rect()
	if engine == null:
		return
	if engine.is_judging():
		_tick_judge(_delta)
	else:
		if not _is_paused() and not _net_down:
			_judge_zone.sync(engine, _deck_pile, _delta)
		_tick_prompt(_delta)
	if engine.phase == GameEngine.GamePhase.FINISHED:
		# 终局可能由机器人的一步操作触发，而那时并不会再走 _refresh()，
		# 这里兜底补一次刷新，保证结算面板一定出现。
		if _victory_panel == null or not is_instance_valid(_victory_panel):
			_refresh()
		return
	if engine.phase != GameEngine.GamePhase.PLAYING:
		return
	# 只读引擎字段，避免每帧重建完整状态快照
	var cur := engine.current_player_id
	if cur == "" or cur == _last_turn_pid:
		return
	_last_turn_pid = cur
	var p := engine.get_player(cur)
	var mine := cur == player_id
	_show_turn_banner("▶ 你的回合 ◀" if mine else "%s 的回合" % (p.name if p != null else cur), mine)


func _show_victory(state: Dictionary) -> void:
	if _victory_panel != null and is_instance_valid(_victory_panel):
		return
	## 单机终局记一次个人档案；联机由服务器说话，这里不记。
	if not online_mode and not spectating and not _stats_recorded \
			and not _setup.is_empty() and engine != null \
			and engine.phase == GameEngine.GamePhase.FINISHED:
		_stats_recorded = true
		_record_single_result(state)
	## 结算要落在整扇窗口的正中：中间那一列被左右两块面板夹着，
	## 挂在它里面算出来的「中心」其实是偏右的，所以浮层直接挂在桌面上。
	## CenterContainer 负责居中，窗口拉大缩小都跟着走，不需要自己量尺寸。
	## 外层用普通 Control 铺满整窗：底幕和居中板都挂在它下面。
	## 不能让底幕直接当 CenterContainer 的孩子——容器会按最小尺寸居中摆放，
	## anchors 对容器里的子节点不生效，底幕就只压住中间一条。
	var veil := Control.new()
	veil.name = "VictoryVeil"
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	## STOP：结算已经定局，这一层底下不该再有按钮能吃点击。
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(veil)
	_victory_veil = veil

	var dim := ColorRect.new()
	dim.name = "VictoryDim"
	dim.color = Color(0.02, 0.03, 0.05, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(dim)

	var center := CenterContainer.new()
	center.name = "VictoryCenter"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(center)

	var panel := GameTheme.make_panel(Color("#0d1420ee"), 12)
	panel.name = "VictoryPanel"
	panel.custom_minimum_size = Vector2(460, 260)
	## 高度交给内容：八个人的名单比固定的 260 长，写死会把最后几行裁掉。
	var sb := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.content_margin_left = 18
		sb.content_margin_top = 16
		sb.content_margin_right = 18
		sb.content_margin_bottom = 16
	## 缩放动画绕自己的中心长，不先定 pivot_offset 的话会从左上角「甩」出来。
	panel.resized.connect(func(): panel.pivot_offset = panel.size / 2.0)
	center.add_child(panel)
	_victory_panel = panel
	Sfx.play("win" if _i_won(state) else "lose")
	## 胜负曲只在结算页响：赢了上 die for you、输了上 that girl；
	## 素材没放就保持安静，不塞合成音糊弄。
	Music.play_track("victory" if _i_won(state) else "defeat")

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	var brawl := bool(state.get("brawl_mode", false))
	var winner_id := String(state.get("winner_id", ""))
	var winner_team := String(state.get("winner_team", ""))
	var headline := ""
	if brawl:
		headline = "%s 获胜" % _name_of(state, winner_id)
	else:
		headline = "%s 获胜" % winner_team
	if not brawl:
		headline += "（你%s）" % ("胜利！" if _i_won(state) else "失败")

	var title := GameTheme.label(headline, 30, GameTheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	## 一局打了多久：回合数是玩家最容易拿来复盘的数字，摆在名单上面一行。
	var turns := int(state.get("turn_number", 0))
	if turns > 0:
		var turn_lbl := GameTheme.label("共 %d 回合" % turns,
				GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
		turn_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(turn_lbl)

	var stats := _victory_stats(state)
	for line in stats:
		var lbl := GameTheme.label(line, GameTheme.FONT_SIZE_BODY, GameTheme.TEXT)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(lbl)

	## 单机才有「再来一局」：联机的下一局由房间决定，桌面不能自作主张。
	if not online_mode and not _setup.is_empty():
		var again := GameTheme.make_table_button("再来一局", GameTheme.ACCENT)
		again.pressed.connect(_on_rematch)
		box.add_child(again)

	var back := GameTheme.make_table_button(
			"返回房间" if online_mode else "返回主菜单", GameTheme.ACCENT2)
	back.pressed.connect(_on_back_to_menu)
	box.add_child(back)

	## 入场动画：底幕淡入、牌框从八成大小顶到正中。
	## 结算之前是一整局最需要一个「到此为止」的动作的时刻，直接啪一下贴上来太硬。
	veil.modulate.a = 0.0
	panel.scale = Vector2(0.84, 0.84)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(veil, "modulate:a", 1.0, 0.16)
	tw.tween_property(panel, "scale", Vector2.ONE, 0.32) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## 单机回放录制：把每次局面变化拍一张快照（去掉日志和立绘等冗余字段），
## 终局时一次性存进 ReplayStore。联机/观战不录。
func _record_replay_step(state: Dictionary) -> void:
	if online_mode or spectating or engine == null or _setup.is_empty():
		return
	var full: Dictionary = engine.get_game_state("")
	if full.is_empty():
		return
	var phase := int(full.get("phase", 0))
	if phase != GameEngine.GamePhase.PLAYING and phase != GameEngine.GamePhase.FINISHED:
		return
	var slim: Dictionary = full.duplicate(true)
	slim.erase("game_log")
	slim.erase("music_cue")
	slim.erase("discard_pile")
	for info in (slim.get("players", []) as Array):
		if info is Dictionary:
			(info as Dictionary).erase("hero")
	var fp := JSON.stringify(slim)
	if fp == _replay_last_fp:
		return
	_replay_last_fp = fp
	if _replay_states.size() >= ReplayStore.MAX_STATES:
		return
	slim["log_index"] = engine.game_log.size()
	_replay_states.append(slim)
	if phase == GameEngine.GamePhase.FINISHED and not _replay_saved:
		_replay_saved = true
		_save_replay(full)


func _save_replay(full_state: Dictionary) -> void:
	if _replay_states.is_empty():
		return
	var mode_key := "identity"
	if engine.brawl_mode:
		mode_key = "brawl"
	elif engine.team_mode:
		mode_key = "team_open" if engine.team_open else "team_hidden"
	var data := {
		"version": 1,
		"mode": mode_key,
		"mode_label": Profile.mode_label(mode_key),
		"hero": String(_setup.get("hero", "")),
		"player_name": String(_setup.get("name", "")),
		"role": _my_role(full_state),
		"won": _i_won(full_state),
		"turns": int(full_state.get("turn_number", 0)),
		"time": Time.get_datetime_string_from_system().replace("T", " "),
		"viewer": player_id,
		"states": _replay_states.duplicate(true),
		"log": engine.game_log.duplicate(),
	}
	ReplayStore.save_replay(data)


func _my_role(state: Dictionary) -> String:
	for info in state.get("players", []):
		if String(info.get("player_id", "")) == player_id:
			var role := String(info.get("role", ""))
			if role == "??" or role == "-":
				return ""
			return role
	return ""


func _record_single_result(state: Dictionary) -> void:
	## 把这一局的模式、胜负、身份、伤害、治疗写进个人档案。
	var mode_key := "identity"
	if engine.brawl_mode:
		mode_key = "brawl"
	elif engine.team_mode:
		mode_key = "team_open" if engine.team_open else "team_hidden"
	var role := _my_role(state)
	var me = engine.players.get(player_id)
	var dmg := int(me.damage_dealt) if me != null else 0
	var heal := int(me.healing_done) if me != null else 0
	Profile.record_single_game(mode_key, _i_won(state), role, dmg, heal)


func _i_won(state: Dictionary) -> bool:
	if bool(state.get("brawl_mode", false)):
		return String(state.get("winner_id", "")) == player_id
	if engine != null and engine.team_mode:
		## 2V2 只认队色：winner_team 是引擎写的队名，和我所在队名相同即取胜。
		var my_team := int(engine.teams.get(player_id, -1))
		if my_team < 0:
			return false
		var names: Array = GameEngine.TEAM_NAMES
		return my_team < names.size() and String(state.get("winner_team", "")) == String(names[my_team])
	var my = engine.players.get(player_id)
	if my == null:
		return false
	var team := String(state.get("winner_team", ""))
	match my.role:
		GameEngine.Role.LORD, GameEngine.Role.LOYALIST:
			return team.contains("主忠") or team.contains("忠臣") or team.contains("主公")
		GameEngine.Role.REBEL:
			return team.contains("反")
		GameEngine.Role.RENEGADE:
			return String(state.get("winner_id", "")) == player_id
	return false


func _victory_stats(state: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var team_mode := bool(state.get("team_mode", false))
	var names: Array = GameEngine.TEAM_NAMES
	for info in state.get("players", []):
		var mark := "★" if String(info["player_id"]) == player_id else "·"
		var team := int(info.get("team", -1))
		var badge := String(names[team]) + " " \
				if team_mode and team >= 0 and team < names.size() else ""
		out.append("%s %s%s (%s)  身份:%s  %s" % [
			mark,
			badge,
			String(info["name"]),
			String(info["hero_name"]),
			String(info.get("role", "??" )) if String(info.get("role", "")) != "" else "-",
			"存活" if bool(info["is_alive"]) else "阵亡",
		])
	return out


func _on_rematch() -> void:
	## 结算页的「再来一局」：同参数直接重开。旧桌面先退场，新桌面交给菜单挂。
	if online_mode or _setup.is_empty():
		return
	var menu := get_tree().root.get_node_or_null("MainMenu")
	var args := _setup.duplicate()
	queue_free()
	if menu != null:
		menu.call("_start_table_from", args)


func _on_back_to_menu() -> void:
	## 桌面是主菜单/大厅额外挂到 root 上的节点，change_scene 不会清理它，
	## 因此这里主动释放自己并重新显示上一层界面。
	if online_mode and spectating:
		## 观战没有「回房间坐着」这回事：退出观战即断开这条连接，
		## 服务器随之把观战席摘掉；想上桌等下一局重新进房。
		_unbind_net()
		Net.disconnect_from_server()
		queue_free()
		return
	if online_mode:
		## 房间与连接都还在，只是收起这张桌面，大厅监听 tree_exited 接回房间页。
		_unbind_net()
		queue_free()
		return
	var menu := get_tree().root.get_node_or_null("MainMenu")
	queue_free()
	if menu != null:
		menu.show()
