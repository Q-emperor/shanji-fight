extends Control
## 联机大厅：连接服务器 → 房间列表 → 房间内准备/选将/聊天 → 开始对局。
##
## 服务器仍是 Python 版 server.py（websockets），一条消息一个文本帧。
## 本节点只做展示与发包，游戏逻辑全部在桌面 + NetEngine 里。

const TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const HOME_BUTTON := preload("res://scripts/ui/home_button.gd")

## 页头右上角的房子按钮：由主菜单接住并回主大厅（断开联机后触发）。
signal home_requested

## 选将面板的标题：第一次弹出和重抽后换牌面都用同一句，重抽不改口径。
const DRAFT_TITLE := "选将 · 三张里挑一张"

## 大厅背景与主菜单同一张图：从菜单点进大厅不该像换了个游戏。
## 压暗层比菜单稍重一点——大厅全是列表和小字，照片的灯斑会糊字。
const LOBBY_BG_NODE := "LobbyBg"
const LOBBY_BG_DIM := Color(0.018, 0.032, 0.050, 0.84)

## 联机可选模式：key 与服务器 ROOM_MODES、主菜单 MODES 三处一字不差。
## 单机靠机器人补位，联机按实际坐了几个座位判断，所以这里只留名字和说明。
const MODE_CHOICES := [
		{"key": "identity", "label": "身份局",
				"hint": "凤凰 +1 体力上限，由凤凰先动手；身份在阵亡或终局时公开。"
						+ "身份局限 5 或 8 人，4 人请选择 2V2。"},
		{"key": "team_open", "label": "2V2 明牌",
				"hint": "隔位同队，每队一名凤凰，四家身份全部翻开、凤凰 +1 体力上限。"
						+ "出牌顺序固定：一方凤凰 → 另一方凤凰 → 一方山鸡 → 另一方山鸡。"
						+ "任一方凤凰阵亡，对局立刻结束。固定 4 个座位。"},
		{"key": "team_hidden", "label": "2V2 谜底",
				"hint": "隔位同队，身份只对自己和队友翻开，对面谁是凤凰全靠自己读；"
						+ "凤凰没有体力加成，出牌顺序随机。"
						+ "任一方凤凰阵亡，对局立刻结束。固定 4 个座位。"},
		{"key": "brawl", "label": "大乱斗",
				"hint": "没有身份，各打各的，最后活下来的那个人获胜。出牌顺序随机。"},
]
const DEFAULT_MODE := "identity"

## 出牌时限的常用档：下拉里给这六个，房主想选别的数不在这里，够用了。
## 真正的下限 5 / 上限 600 由服务器把关，这里只列值，不重复那道校验。
const PROMPT_CHOICES := [15, 30, 45, 60, 90, 120]

var _host_edit: LineEdit
var _port_edit: LineEdit
var _status_label: Label
var _connect_btn: Button
var _room_list: ItemList
var _room_name_edit: LineEdit
var _join_btn: Button
var _create_btn: Button
var _create_mode_row: HBoxContainer
var _create_mode_option: OptionButton
## 建房时选的模式，创建成功后就是房间的模式
var _create_mode := DEFAULT_MODE
## 建房可见性：勾上「私人房」就得填密码；密码只随 join_room 发出去，
## 列表里只露一个「有锁」标记，绝不下发密码本身。
var _create_box: VBoxContainer
## 未连接时：左边列表区只留一句指路话
var _offline_hint: Label
## 已在房间里时：左边列表保留可浏览，建房/加入入口收起，用一句话说明去哪儿切换。
var _in_room_hint: Label
## 没进房时：中间那栏显示的空态提示
var _room_empty: Label
var _room_content: VBoxContainer
var _create_private: CheckBox
var _create_password_row: HBoxContainer
var _create_password_edit: LineEdit
## 私人房密码弹窗：选中带锁的房间时弹出来；服务器回 bad_password 就再弹一次。
var _join_dialog: Control
var _dialog_room := ""
var _dialog_password: LineEdit
## 当前房间是不是带锁的：房间页标题上挂一把锁，房主自己也知道别人进房要报密码。
var _room_locked := false

var _server_box: VBoxContainer
var _room_wrap: PanelContainer
var _room_title: Label
var _announcement_label: Label
var _announcement_edit: LineEdit
var _members_box: VBoxContainer
var _hero_row: HBoxContainer
var _hero_btn: Button
var _hero_caption: Label
var _hero_art: VBoxContainer
var _ready_btn: Button
var _start_btn: Button
var _room_mode_row: HBoxContainer
var _room_mode_option: OptionButton
var _room_mode_caption: Label
var _add_bot_btn: Button
var _remove_bot_btn: Button
## 出牌时限那一行：下拉框只有房主能按，说明文字大家都看得见。
var _prompt_row: HBoxContainer
var _prompt_option: OptionButton
var _prompt_caption: Label
var _chat_view: RichTextLabel
var _chat_edit: LineEdit
var _toast: Label
var _toast_tween: Tween

## pid -> {name, is_ready, is_bot, hero}
var _members := {}
## 房间列表 item 索引 -> 服务器那份 room.info()，选中项的按钮文案从这里取
var _room_rows := {}
## 服务器私发给本人的三张武将牌面，以及已经交上去的选择
var _offers: Array[String] = []
## 这一局还能重抽几次，由服务器在牌面报文里带回来
var _hero_rerolls := HeroDraft.REROLLS_MAX
var _my_hero := ""
var _draft: HeroDraft
var _in_room := false
## 当前房间的模式：key 见 MODE_CHOICES，seats 是服务器要求的固定座位数（0 = 不限），
## min_seats 是服务器开桌至少要几个人（0 = 老服务器没发这个数，按不限处理）
var _room_mode := DEFAULT_MODE
var _room_mode_seats := 0
var _room_mode_min := 0
var _table_active := false
var _my_ready := false
var _current_table: Node

## 断线重连：服务器掉线时座位会挂到 AI 名下等人回来，客户端这边得真的隔一会儿
## 敲一次门。只弹一句「正在自动重连」却不再发起连接，玩家就会对着假提示干等。
const RECONNECT_INTERVAL := 2.5
const RECONNECT_MAX_TRIES := 40   ## 100 秒：再久就当这局不要了，回大厅手动连
var _reconnect_timer: Timer
var _reconnect_tries := 0
var _last_host := ""
var _last_port := 0
## 仅供 --shot --lobby-demo 截图时展示「已连接」视觉状态，不影响真实联机。
var _demo_connected := false


func _ready() -> void:
	name = "OnlineLobby"
	theme = GameTheme.tooltip_theme()
	get_window().title = GameTheme.WINDOW_TITLE
	_build_layout()
	Net.message_received.connect(_on_net_message)
	Net.connection_changed.connect(_on_connection_changed)
	_reconnect_timer = Timer.new()
	_reconnect_timer.wait_time = RECONNECT_INTERVAL
	_reconnect_timer.one_shot = false
	_reconnect_timer.timeout.connect(_retry_reconnect)
	add_child(_reconnect_timer)
	if Net.is_connected:
		Net.send({"type": "get_rooms"})
	_refresh_page()


func _exit_tree() -> void:
	## 节点释放前退订，避免收到广播时访问已销毁的控件。
	if Net.message_received.is_connected(_on_net_message):
		Net.message_received.disconnect(_on_net_message)
	if Net.connection_changed.is_connected(_on_connection_changed):
		Net.connection_changed.disconnect(_on_connection_changed)


# ---------------------------------------------------------------------------
# 布局
# ---------------------------------------------------------------------------

## 一个带圆角背板的竖排面板；返回外层容器，内部用 _box_of() 取。
func _make_panel(width: float, expand: bool = false) -> PanelContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.024, 0.047, 0.069, 0.88)
	style.border_color = Color(0.64, 0.76, 0.86, 0.20)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 13.0
	style.content_margin_right = 13.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0

	var wrap := PanelContainer.new()
	wrap.add_theme_stylebox_override("panel", style)
	wrap.custom_minimum_size = Vector2(width, 0)
	if expand:
		wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if width > 0.0:
		wrap.size_flags_vertical = Control.SIZE_FILL
	wrap.add_child(box)
	return wrap


func _box_of(wrap: PanelContainer) -> VBoxContainer:
	return wrap.get_child(0) as VBoxContainer


func _section(text: String) -> HBoxContainer:
	const EN := {"房间大厅": "ROOMS", "新建房间": "CREATE ROOM", "房间": "ROOM", "聊天": "CHAT"}
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 22 if text != "新建房间" else 16)
	lbl.add_theme_color_override("font_color", Color("#f2e2b6") if text != "新建房间" else Color("#dccfa9"))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lbl)
	var en := Label.new()
	en.text = String(EN.get(text, ""))
	en.add_theme_font_size_override("font_size", 9)
	en.add_theme_color_override("font_color", Color(0.62, 0.69, 0.75, 0.70))
	en.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	en.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(en)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sp)
	return row


## 方案 A「月下军帐」的统一按钮样式；逻辑仍由原按钮和原信号负责。
func _style_online_button(btn: Button, kind: String = "secondary", height: int = 32, font_size: int = 13) -> void:
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(btn.custom_minimum_size.x, maxf(btn.custom_minimum_size.y, float(height)))
	btn.add_theme_font_size_override("font_size", font_size)
	var bg := Color(0.052, 0.094, 0.124, 0.94)
	var border := Color(0.56, 0.70, 0.82, 0.36)
	var fg := Color("#e8eef2")
	var hover_bg := Color(0.078, 0.132, 0.170, 0.98)
	var hover_border := Color(GameTheme.GOLD.r, GameTheme.GOLD.g, GameTheme.GOLD.b, 0.72)
	var pressed_bg := Color(0.040, 0.074, 0.100, 0.98)
	match kind:
		"primary":
			bg = Color("#d9ad4f")
			border = Color("#f5dea0")
			fg = Color("#14212b")
			hover_bg = Color("#edc56a")
			hover_border = Color("#fff0c4")
			pressed_bg = Color("#c49a40")
		"secondary":
			bg = Color(0.055, 0.110, 0.135, 0.94)
			border = Color(0.46, 0.62, 0.70, 0.52)
			fg = Color("#e6eef2")
			hover_bg = Color(0.075, 0.140, 0.170, 0.98)
			hover_border = Color(0.86, 0.72, 0.42, 0.80)
		"outline":
			bg = Color(0.030, 0.055, 0.076, 0.78)
			border = Color(GameTheme.GOLD.r, GameTheme.GOLD.g, GameTheme.GOLD.b, 0.62)
			fg = Color("#f0d796")
			hover_bg = Color(0.075, 0.105, 0.120, 0.95)
			hover_border = Color(GameTheme.GOLD.r, GameTheme.GOLD.g, GameTheme.GOLD.b, 0.95)
		"danger":
			bg = Color(0.085, 0.050, 0.055, 0.82)
			border = Color(0.72, 0.36, 0.36, 0.55)
			fg = Color("#f0b4b4")
			hover_bg = Color(0.14, 0.07, 0.075, 0.95)
			hover_border = Color(0.90, 0.50, 0.50, 0.85)
		"ghost":
			bg = Color(0.035, 0.066, 0.090, 0.72)
			border = Color(0.55, 0.67, 0.78, 0.24)
			fg = Color("#cfd8e0")
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(4)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = hover_bg
	hover.border_color = hover_border
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = pressed_bg
	pressed.border_color = hover_border
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.040, 0.060, 0.075, 0.60)
	disabled.border_color = Color(0.48, 0.58, 0.68, 0.20)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg if kind == "primary" else Color("#fff0c9"))
	btn.add_theme_color_override("font_pressed_color", fg)
	btn.add_theme_color_override("font_disabled_color", Color(0.58, 0.64, 0.70, 0.6))
	btn.add_theme_color_override("font_focus_color", fg)


func _style_online_option(opt: OptionButton) -> void:
	opt.focus_mode = Control.FOCUS_NONE
	opt.add_theme_font_size_override("font_size", 12)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.030, 0.056, 0.080, 0.92)
	normal.border_color = Color(0.58, 0.70, 0.82, 0.30)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(3)
	normal.content_margin_left = 8
	normal.content_margin_right = 6
	normal.content_margin_top = 2
	normal.content_margin_bottom = 2
	var hover := normal.duplicate() as StyleBoxFlat
	hover.border_color = Color(GameTheme.GOLD.r, GameTheme.GOLD.g, GameTheme.GOLD.b, 0.65)
	opt.add_theme_stylebox_override("normal", normal)
	opt.add_theme_stylebox_override("hover", hover)
	opt.add_theme_stylebox_override("pressed", hover)
	opt.add_theme_stylebox_override("disabled", normal)
	opt.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	opt.add_theme_color_override("font_color", Color("#e6edf2"))
	opt.add_theme_color_override("font_hover_color", Color("#f8e8b8"))
	opt.add_theme_color_override("font_pressed_color", Color("#f8e8b8"))
	opt.add_theme_color_override("font_disabled_color", Color(0.82, 0.86, 0.90, 0.94))


func _style_compact_input(edit: LineEdit, width: float = 0.0, height: float = 30.0) -> void:
	edit.custom_minimum_size = Vector2(width, height)
	edit.add_theme_font_size_override("font_size", 12)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.028, 0.052, 0.074, 0.94)
	normal.border_color = Color(0.58, 0.70, 0.82, 0.26)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(3)
	normal.content_margin_left = 9
	normal.content_margin_right = 9
	normal.content_margin_top = 2
	normal.content_margin_bottom = 2
	var focus := normal.duplicate() as StyleBoxFlat
	focus.border_color = Color(GameTheme.GOLD.r, GameTheme.GOLD.g, GameTheme.GOLD.b, 0.75)
	edit.add_theme_stylebox_override("normal", normal)
	edit.add_theme_stylebox_override("focus", focus)
	edit.add_theme_stylebox_override("read_only", normal)
	edit.add_theme_color_override("font_color", Color("#e8eef2"))
	edit.add_theme_color_override("font_placeholder_color", Color(0.60, 0.66, 0.72, 0.70))


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


## 背景图压在纯色底上，再盖一层暗色给列表让路；再叠一层月夜画意，和纸上谈兵入口同属一套。
func _build_background() -> void:
	Backdrop.build(self, LOBBY_BG_NODE, LOBBY_BG_DIM)
	var wash := TextureRect.new()
	wash.name = "OnlineArtWash"
	wash.texture = preload("res://assets/ui/mode_roguelike_bg.png")
	wash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	wash.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	wash.set_anchors_preset(Control.PRESET_FULL_RECT)
	wash.modulate = Color(1.0, 1.0, 1.0, 0.30)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wash)


func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.color = GameTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_build_background()

	var root := MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("margin_left", 28)
	root.add_theme_constant_override("margin_top", 12)
	root.add_theme_constant_override("margin_right", 28)
	root.add_theme_constant_override("margin_bottom", 14)
	add_child(root)

	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 8)
	root.add_child(main)

	## 页头与主菜单同一套语言：‹ 返回 ESC 标题 EN。
	main.add_child(_build_header())
	## 连接信息收进顶部一条：房间列表要的是竖着的空间，服务器地址不需要占一栏。
	main.add_child(_build_topbar())

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(body)

	var server_wrap := _make_panel(360)
	server_wrap.name = "OnlineServerPanel"
	_server_box = _box_of(server_wrap)
	body.add_child(server_wrap)

	var room_wrap := _make_panel(0, true)
	room_wrap.name = "OnlineRoomPanel"
	_room_wrap = room_wrap
	var room_box := _box_of(room_wrap)
	## 没进房时这一栏别空着：给一句指路话，省得玩家以为界面崩了。
	_room_empty = GameTheme.label("先在左边选一间房，或新建一间。\n房间列表会显示模式、人数与状态。",
			15, Color(0.68, 0.74, 0.80, 0.82))
	_room_empty.name = "OnlineRoomEmpty"
	_room_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_room_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room_box.add_child(_room_empty)
	_room_content = VBoxContainer.new()
	_room_content.add_theme_constant_override("separation", 4)
	_room_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room_box.add_child(_room_content)
	body.add_child(room_wrap)

	var chat_wrap := _make_panel(300)
	chat_wrap.name = "OnlineChatPanel"
	var chat_box := _box_of(chat_wrap)
	body.add_child(chat_wrap)

	_build_server_page()
	_build_room_page(_room_content)
	_build_chat_page(chat_box)
	_build_join_dialog()

	_toast = GameTheme.label("", GameTheme.FONT_SIZE_BODY, GameTheme.GOLD)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.position = Vector2(430, 132)
	_toast.size = Vector2(420, 26)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	add_child(_toast)


func _build_header() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var back := Button.new()
	back.text = "‹ 选择对战方式"
	_style_online_button(back, "ghost", 32, 13)
	GameTheme.attach_click_fx(back)
	back.pressed.connect(func():
		Sfx.play("keypress")
		_on_back_to_menu())
	row.add_child(back)
	var esc := Label.new()
	esc.text = "ESC"
	esc.add_theme_font_size_override("font_size", 10)
	esc.add_theme_color_override("font_color", Color(0.72, 0.79, 0.86, 0.55))
	esc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(esc)
	var title := Label.new()
	title.text = "联机对战"
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color("#f2f5f9"))
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)
	var en := Label.new()
	en.text = "ONLINE · LOBBY"
	en.add_theme_font_size_override("font_size", 10)
	en.add_theme_color_override("font_color", Color(0.58, 0.66, 0.74, 0.9))
	en.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(en)
	var line := ColorRect.new()
	line.color = Color(0.38, 0.50, 0.60, 0.26)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	var crumb := Label.new()
	crumb.text = "纸上谈兵 · 与友对弈 ｜ 界面示意 · 示例数据"
	crumb.add_theme_font_size_override("font_size", 11)
	crumb.add_theme_color_override("font_color", Color(0.62, 0.70, 0.78, 0.75))
	crumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(crumb)
	var home: Button = HOME_BUTTON.new()
	home.name = "OnlineHome"
	home.custom_minimum_size = Vector2(36, 36)
	home.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	home.pressed.connect(func():
		Sfx.play("keypress")
		_on_home_pressed())
	row.add_child(home)
	return row


## 离开联机大厅回主大厅：先断开联机连接，再交给主菜单收尾。
func _on_home_pressed() -> void:
	Net.disconnect_from_server()
	home_requested.emit()


## 顶部一条：左边标题与状态，右边地址/端口/昵称/连接。
## 连接断开时输入框锁住，状态那行跟着 Net.status_text 走，不另记一份。
func _build_topbar() -> PanelContainer:
	var wrap := _make_panel(0, true)
	wrap.name = "OnlineTopbar"
	var box := _box_of(wrap)
	box.add_theme_constant_override("separation", 0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var dot := Label.new()
	dot.name = "OnlineStatusDot"
	dot.text = "●"
	dot.add_theme_font_size_override("font_size", 11)
	dot.add_theme_color_override("font_color", Color(0.56, 0.86, 0.74, 0.9))
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)

	_status_label = GameTheme.label(Net.status_text, 13, Color("#dfe8ee"))
	_status_label.custom_minimum_size = Vector2(76, 0)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_status_label)

	var tag := GameTheme.label("联机大厅", 11, Color(0.64, 0.72, 0.79, 0.72))
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tag)

	row.add_child(_field_caption("服务器"))
	_host_edit = GameTheme.make_input("服务器地址", "127.0.0.1")
	_style_compact_input(_host_edit, 132, 30)
	row.add_child(_host_edit)

	row.add_child(_field_caption("端口"))
	_port_edit = GameTheme.make_input("端口", "8765")
	_style_compact_input(_port_edit, 56, 30)
	row.add_child(_port_edit)

	Net.player_name = Profile.player_name
	row.add_child(_field_caption("昵称"))
	var nickname := GameTheme.label(Profile.player_name, 13, GameTheme.TEXT)
	nickname.name = "OnlineNickname"
	nickname.custom_minimum_size = Vector2(76, 0)
	nickname.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nickname.tooltip_text = Profile.player_name
	nickname.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(nickname)

	_connect_btn = GameTheme.make_button("连接", GameTheme.ACCENT, GameTheme.FONT_SIZE_SMALL)
	_style_online_button(_connect_btn, "secondary", 30, 12)
	_connect_btn.custom_minimum_size = Vector2(76, 30)
	_connect_btn.pressed.connect(_on_connect_pressed)
	row.add_child(_connect_btn)

	box.add_child(row)
	return wrap


func _field_caption(text: String) -> Label:
	var lbl := GameTheme.label(text, 11, Color(0.66, 0.74, 0.81, 0.85))
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return lbl


func _build_server_page() -> void:
	var list_head := HBoxContainer.new()
	list_head.add_theme_constant_override("separation", 8)
	var rooms_title := _section("房间大厅")
	rooms_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_head.add_child(rooms_title)
	var refresh := GameTheme.make_button("刷新", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL)
	_style_online_button(refresh, "ghost", 26, 11)
	refresh.custom_minimum_size = Vector2(48, 26)
	refresh.pressed.connect(_on_refresh_rooms)
	list_head.add_child(refresh)
	_server_box.add_child(list_head)

	_room_list = ItemList.new()
	_room_list.name = "OnlineRoomList"
	_room_list.custom_minimum_size = Vector2(0, 132)
	_room_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_room_list.add_theme_font_size_override("font_size", 13)
	var list_bg := StyleBoxFlat.new()
	list_bg.bg_color = Color(0.020, 0.040, 0.058, 0.74)
	list_bg.border_color = Color(0.56, 0.68, 0.80, 0.22)
	list_bg.set_border_width_all(1)
	list_bg.set_corner_radius_all(4)
	list_bg.content_margin_left = 4
	list_bg.content_margin_right = 4
	list_bg.content_margin_top = 4
	list_bg.content_margin_bottom = 4
	_room_list.add_theme_stylebox_override("panel", list_bg)
	_room_list.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var sel := StyleBoxFlat.new()
	sel.bg_color = Color(0.085, 0.145, 0.190, 0.96)
	sel.border_color = Color(GameTheme.GOLD.r, GameTheme.GOLD.g, GameTheme.GOLD.b, 0.78)
	sel.set_border_width_all(1)
	sel.set_corner_radius_all(3)
	sel.content_margin_left = 5
	sel.content_margin_right = 5
	sel.content_margin_top = 3
	sel.content_margin_bottom = 3
	_room_list.add_theme_stylebox_override("selected", sel)
	_room_list.add_theme_stylebox_override("selected_focus", sel)
	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(1, 1, 1, 0.06)
	hov.set_corner_radius_all(3)
	hov.content_margin_left = 5
	hov.content_margin_right = 5
	hov.content_margin_top = 3
	hov.content_margin_bottom = 3
	_room_list.add_theme_stylebox_override("hovered", hov)
	_room_list.add_theme_color_override("font_color", Color("#d8e2ea"))
	_room_list.add_theme_color_override("font_selected_color", Color("#f8e8b8"))
	_room_list.add_theme_color_override("font_disabled_color", Color(0.55, 0.61, 0.67, 0.70))
	_room_list.item_activated.connect(_on_room_activated)
	_room_list.item_selected.connect(func(_i: int): _update_join_btn())
	_server_box.add_child(_room_list)

	_offline_hint = GameTheme.label("未连接服务器：先填好右上角的地址和端口，点「连接」。\n也可以直接开一台本地服务器，连 127.0.0.1:8765。",
			12, Color(0.68, 0.74, 0.80, 0.78))
	_offline_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_server_box.add_child(_offline_hint)

	_join_btn = GameTheme.make_button("加入房间", GameTheme.ACCENT2)
	_style_online_button(_join_btn, "secondary", 36, 14)
	_join_btn.pressed.connect(_on_join_room)
	_server_box.add_child(_join_btn)

	## 建房表单一整块收起来：没连服务器时把它藏掉，左边只剩「连接」一条指路话。
	_create_box = VBoxContainer.new()
	_create_box.add_theme_constant_override("separation", 5)
	_create_box.add_child(_section("新建房间"))

	## 建房时就把模式定下来，进房后房主随时还能改（见房间页那一排）。
	var create_mode_row := HBoxContainer.new()
	create_mode_row.add_theme_constant_override("separation", 6)
	var create_mode_title := _field_caption("模式")
	create_mode_title.custom_minimum_size = Vector2(28, 0)
	create_mode_row.add_child(create_mode_title)
	_create_mode_option = _make_mode_option(_create_mode,
			func(i: int): _choose_create_mode(String(MODE_CHOICES[i].get("key", DEFAULT_MODE))))
	_create_mode_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create_mode_row.add_child(_create_mode_option)
	_create_mode_row = create_mode_row
	_create_box.add_child(create_mode_row)

	_room_name_edit = GameTheme.make_input("新房间名", "")
	_style_compact_input(_room_name_edit, 0, 32)
	_room_name_edit.text_submitted.connect(func(_t: String):
		Sfx.play("keypress")
		_on_create_room())
	_create_box.add_child(_room_name_edit)

	## 公开 / 私人：勾上私人房就多出一行密码，不勾密码框直接收起来。
	_create_private = CheckBox.new()
	_create_private.text = "私人房（需要密码）"
	_create_private.focus_mode = Control.FOCUS_NONE
	_create_private.add_theme_font_size_override("font_size", 12)
	_create_private.add_theme_color_override("font_color", Color(0.82, 0.87, 0.92, 0.88))
	_create_private.add_theme_color_override("font_hover_color", Color("#f8e8b8"))
	_create_private.add_theme_color_override("font_pressed_color", Color("#f0d796"))
	_create_private.toggled.connect(func(on: bool): _refresh_create_password_row())
	_create_box.add_child(_create_private)

	_create_password_row = HBoxContainer.new()
	_create_password_row.add_theme_constant_override("separation", 6)
	var pwd_title := _field_caption("密码")
	_create_password_row.add_child(pwd_title)
	_create_password_edit = GameTheme.make_input("进入房间要报的密码", "")
	_create_password_edit.secret = true
	_create_password_edit.max_length = 16
	_style_compact_input(_create_password_edit, 0, 30)
	_create_password_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_create_password_edit.text_submitted.connect(func(_t: String):
		Sfx.play("keypress")
		_on_create_room())
	_create_password_row.add_child(_create_password_edit)
	_create_password_row.visible = false
	_create_box.add_child(_create_password_row)

	_create_btn = GameTheme.make_button("创建房间", GameTheme.ACCENT)
	_style_online_button(_create_btn, "outline", 34, 14)
	_create_btn.pressed.connect(_on_create_room)
	_create_box.add_child(_create_btn)
	_server_box.add_child(_create_box)

	_in_room_hint = GameTheme.label("你已在房间中。\n离开当前房间后，可在这里加入或新建其他房间。",
			12, Color(0.66, 0.73, 0.80, 0.78))
	_in_room_hint.name = "OnlineInRoomHint"
	_in_room_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_in_room_hint.visible = false
	_server_box.add_child(_in_room_hint)

	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_server_box.add_child(grow)


func _build_room_page(box: VBoxContainer) -> void:
	var kick := Label.new()
	kick.text = "ROOM · 房间"
	kick.add_theme_font_size_override("font_size", 9)
	kick.add_theme_color_override("font_color", Color(0.64, 0.72, 0.79, 0.78))
	box.add_child(kick)

	_room_title = Label.new()
	_room_title.text = "尚未加入房间"
	_room_title.add_theme_font_size_override("font_size", 22)
	_room_title.add_theme_color_override("font_color", Color("#f2e2b6"))
	_room_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_room_title)

	## 模式一整排：房主用下拉改，其他人只看得见当前模式和还差几个座位。
	_room_mode_row = HBoxContainer.new()
	_room_mode_row.add_theme_constant_override("separation", 6)
	_room_mode_option = _make_mode_option(_room_mode,
			func(i: int): _on_room_mode_picked(String(MODE_CHOICES[i].get("key", DEFAULT_MODE))))
	_room_mode_row.add_child(_room_mode_option)
	_room_mode_caption = GameTheme.label("", 12, Color(0.76, 0.82, 0.88, 0.90))
	_room_mode_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_mode_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room_mode_row.add_child(_room_mode_caption)
	box.add_child(_room_mode_row)

	var ann_box := PanelContainer.new()
	var ann_style := StyleBoxFlat.new()
	ann_style.bg_color = Color(0.030, 0.055, 0.077, 0.70)
	ann_style.border_color = Color(0.56, 0.68, 0.80, 0.20)
	ann_style.set_border_width_all(1)
	ann_style.set_corner_radius_all(4)
	ann_style.content_margin_left = 10
	ann_style.content_margin_right = 10
	ann_style.content_margin_top = 6
	ann_style.content_margin_bottom = 6
	ann_box.add_theme_stylebox_override("panel", ann_style)
	_announcement_label = GameTheme.label("公告：无", 12, Color(0.76, 0.82, 0.88, 0.90))
	_announcement_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ann_box.add_child(_announcement_label)
	box.add_child(ann_box)

	_announcement_edit = GameTheme.make_input("房间公告（回车保存）", "")
	_style_compact_input(_announcement_edit, 0, 28)
	_announcement_edit.text_submitted.connect(_on_announcement_submitted)
	box.add_child(_announcement_edit)

	var scroll := ScrollContainer.new()
	scroll.name = "OnlineMembersScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 108)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_members_box = VBoxContainer.new()
	_members_box.name = "OnlineMembersBox"
	_members_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_members_box.add_theme_constant_override("separation", 3)
	scroll.add_child(_members_box)
	box.add_child(scroll)

	_hero_row = HBoxContainer.new()
	_hero_row.add_theme_constant_override("separation", 8)
	_hero_btn = GameTheme.make_button("选将", GameTheme.ACCENT, GameTheme.FONT_SIZE_SMALL)
	_style_online_button(_hero_btn, "secondary", 34, 13)
	_hero_btn.custom_minimum_size = Vector2(84, 34)
	_hero_btn.tooltip_text = "从服务器发给你的三张武将牌面里挑一张"
	_hero_btn.pressed.connect(_on_pick_hero)
	_hero_row.add_child(_hero_btn)
	_hero_caption = GameTheme.label("", 12, Color(0.76, 0.82, 0.88, 0.90))
	_hero_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hero_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hero_row.add_child(_hero_caption)
	## 立绘用 VBox 当壳子：没图时壳子是 0 尺寸，不会在面板上留个空位。
	_hero_art = VBoxContainer.new()
	_hero_row.add_child(_hero_art)
	box.add_child(_hero_row)

	_ready_btn = GameTheme.make_button("准备", GameTheme.ACCENT2)
	_style_online_button(_ready_btn, "primary", 36, 16)
	_ready_btn.pressed.connect(_on_toggle_ready)
	box.add_child(_ready_btn)

	var host_row := HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 8)
	_add_bot_btn = GameTheme.make_button("添加机器人", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL)
	_style_online_button(_add_bot_btn, "ghost", 28, 12)
	_add_bot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_bot_btn.pressed.connect(_on_add_bot)
	host_row.add_child(_add_bot_btn)
	_remove_bot_btn = GameTheme.make_button("移除机器人", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL)
	_style_online_button(_remove_bot_btn, "danger", 28, 12)
	_remove_bot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_remove_bot_btn.pressed.connect(_on_remove_bot)
	host_row.add_child(_remove_bot_btn)
	box.add_child(host_row)

	## 出牌时限一整排：房主用下拉改，改完这一轮就按新数倒；
	## 其他人只看见右边那行小字，知道自己在被几分钟催。
	_prompt_row = HBoxContainer.new()
	_prompt_row.add_theme_constant_override("separation", 6)
	_prompt_option = OptionButton.new()
	_prompt_option.custom_minimum_size = Vector2(76, 30)
	_prompt_option.focus_mode = Control.FOCUS_NONE
	for s in PROMPT_CHOICES:
		_prompt_option.add_item("%d 秒" % int(s), int(s))
	_prompt_option.select(_prompt_index(PROMPT_CHOICES[0]))
	_style_online_option(_prompt_option)
	_prompt_option.item_selected.connect(_on_prompt_picked)
	_prompt_row.add_child(_prompt_option)
	_prompt_caption = GameTheme.label("", 11, Color(0.68, 0.75, 0.82, 0.86))
	_prompt_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_prompt_row.add_child(_prompt_caption)
	box.add_child(_prompt_row)

	_start_btn = GameTheme.make_button("开始游戏", GameTheme.GOLD, GameTheme.FONT_SIZE_BODY)
	_style_online_button(_start_btn, "primary", 34, 15)
	_start_btn.pressed.connect(_on_start_game)
	box.add_child(_start_btn)

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 8)
	var leave := GameTheme.make_button("离开房间", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL)
	_style_online_button(leave, "danger", 28, 12)
	leave.custom_minimum_size = Vector2(92, 28)
	leave.pressed.connect(_on_leave_room)
	bottom_row.add_child(leave)
	var bottom_sp := Control.new()
	bottom_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_row.add_child(bottom_sp)
	box.add_child(bottom_row)


func _build_chat_page(box: VBoxContainer) -> void:
	box.add_child(_section("聊天"))
	_chat_view = RichTextLabel.new()
	_chat_view.name = "OnlineChatView"
	_chat_view.scroll_following = true
	_chat_view.custom_minimum_size = Vector2(0, 120)
	_chat_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_view.add_theme_font_size_override("normal_font_size", 13)
	var chat_style := StyleBoxFlat.new()
	chat_style.bg_color = Color(0.020, 0.040, 0.058, 0.74)
	chat_style.border_color = Color(0.56, 0.68, 0.80, 0.22)
	chat_style.set_border_width_all(1)
	chat_style.set_corner_radius_all(4)
	chat_style.content_margin_left = 10
	chat_style.content_margin_right = 10
	chat_style.content_margin_top = 8
	chat_style.content_margin_bottom = 8
	_chat_view.add_theme_stylebox_override("normal", chat_style)
	_chat_view.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_chat_view.add_theme_color_override("default_color", Color("#dfe8ee"))
	box.add_child(_chat_view)
	var input_row := HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 6)
	_chat_edit = GameTheme.make_input("说点什么…", "")
	_style_compact_input(_chat_edit, 0, 32)
	_chat_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_edit.text_submitted.connect(_on_chat_submitted)
	input_row.add_child(_chat_edit)
	var send_btn := GameTheme.make_button("发送", GameTheme.ACCENT2, 12)
	_style_online_button(send_btn, "outline", 32, 12)
	send_btn.custom_minimum_size = Vector2(48, 32)
	send_btn.name = "OnlineChatSend"
	send_btn.pressed.connect(func():
		Sfx.play("keypress")
		_on_chat_submitted(_chat_edit.text))
	input_row.add_child(send_btn)
	box.add_child(input_row)


# ---------------------------------------------------------------------------
# 连接与房间列表
# ---------------------------------------------------------------------------

func _my_name() -> String:
	return Profile.player_name


func _on_connect_pressed() -> void:
	if Net.is_connected:
		_stop_reconnect()
		Net.disconnect_from_server()
		_on_connection_changed(false, "已断开", true)
		return
	var port := int(_port_edit.text) if _port_edit.text.is_valid_int() else Net.DEFAULT_PORT
	_last_host = _host_edit.text.strip_edges()
	_last_port = port
	if not Net.connect_to_server(_last_host, port):
		_toast_error(Net.status_text)
	_status_label.text = Net.status_text


func _on_connection_changed(connected: bool, text: String, manual := false) -> void:
	_status_label.text = text
	if connected:
		_stop_reconnect()
		## 意外断线后凭证还在，就直接重连回原房间；否则拉房间列表。
		if not Net.try_reconnect():
			Net.send({"type": "get_rooms"})
		_refresh_page()
		return
	if not manual:
		Sfx.play("error")
	if _table_active or Net.can_reconnect():
		## 观战席的 token 是空的，这条线一断就等于下场：服务器那边已经把观众摘了，
		## 手里也没凭证可交，再怎么「自动重连」也回不到那张桌子。
		## 所以只有还坐得住的人（有重连凭证，或压根不是观战）才原地等下一帧。
		if not manual and (Net.can_reconnect() or not Net.is_spectating):
			_toast_msg("%s，正在自动重连…" % text)
			_start_reconnect()
			return
	_end_table()
	_leave_room_local()
	_room_list.clear()
	_refresh_page()


## 开始按秒重试。凭证（room/token）在断线时会留着，重连成功由服务器认人。
func _start_reconnect() -> void:
	_reconnect_tries = 0
	if _reconnect_timer != null:
		_reconnect_timer.start()


func _stop_reconnect() -> void:
	_reconnect_tries = 0
	if _reconnect_timer != null:
		_reconnect_timer.stop()


func _retry_reconnect() -> void:
	if Net.is_connected:
		_stop_reconnect()
		return
	_reconnect_tries += 1
	if _reconnect_tries > RECONNECT_MAX_TRIES:
		_abort_reconnect("重连失败：服务器一直没有回应，先回大厅")
		return
	_status_label.text = "正在重连（第 %d 次）…" % _reconnect_tries
	var host := _last_host if _last_host != "" else Net.DEFAULT_HOST
	var port := _last_port if _last_port > 0 else Net.DEFAULT_PORT
	if not Net.connect_to_server(host, port):
		_toast_error(Net.status_text)


## 回不去就干脆退干净：留一张连不上服务器的桌子，只会让人以为还能接着打。
func _abort_reconnect(text: String) -> void:
	_stop_reconnect()
	_toast_error(text)
	_end_table()
	_leave_room_local()
	Net.clear_room()
	_refresh_page()


func _on_refresh_rooms() -> void:
	if not Net.is_connected:
		_toast_error("请先连接服务器")
		return
	Net.send({"type": "get_rooms"})


func _fill_rooms(msg: Dictionary) -> void:
	_room_list.clear()
	_room_rows.clear()
	var rooms: Variant = msg.get("rooms")
	if typeof(rooms) != TYPE_ARRAY:
		rooms = []
	for r in (rooms as Array):
		var info: Dictionary = r
		## 服务器已经把「进得去吗」算好写成一句话（可加入 / 对局中 · 可观战 /
		## 座位满了 / 刚打完 · 马上回大厅），大厅直接照抄，别在客户端重算一遍
		## 结果两边口径对不上。老服务器没这句就本地补一句。
		var status := String(info.get("status", ""))
		if status == "":
			status = _fallback_status(info)
		var mode_tag := "［%s］" % _mode_label(_mode_key_or(info.get("mode", DEFAULT_MODE)))
		## 座位按模式的硬上限显示（2V2=4，其余到 8）；观战人数只有真有人在看了
		## 才缀上去，平时别在每一行后面都挂个「观战 0」。
		var seats := "%d/%d" % [int(info.get("seats", info.get("player_count", 0))),
				int(info.get("seat_cap", 8))]
		var watch := int(info.get("spectators", 0))
		var watch_tag := ("　观战 %d" % watch) if watch > 0 else ""
		## 带锁的房间在名字前戳一个锁：列表里不用点进去就该看得出这是私人房。
		var lock_tag := "🔒 " if bool(info.get("locked", false)) else ""
		var title := "%s%s　%s　%s　%s%s" % [lock_tag, String(info.get("room_name", "")),
				mode_tag, seats, status, watch_tag]
		## 只有还进得去的才让点：坐满且没开打、或刚打完正在重置的，点了也只会被
		## 服务器驳回。对局中的房间不拦着——进去就是观战。
		var can_enter := bool(info.get("joinable", false)) or bool(info.get("watchable", false))
		var idx := _room_list.add_item(title)
		_room_list.set_item_metadata(idx, String(info.get("room_name", "")))
		_room_list.set_item_disabled(idx, not can_enter)
		_room_list.set_item_custom_fg_color(idx,
				GameTheme.TEXT_DIM if not can_enter else GameTheme.TEXT)
		_room_rows[idx] = info
	if _room_list.item_count == 0:
		_room_list.add_item("暂无房间，创建一个吧")
		_room_list.set_item_disabled(0, true)
	_update_join_btn()


## 老服务器不带 status 时的兜底：只说清「能不能进、是不是在打」。
func _fallback_status(info: Dictionary) -> String:
	if bool(info.get("in_game", false)):
		return "对局中 · 可观战"
	if bool(info.get("joinable", true)):
		return "可加入"
	return "座位满了"


func _selected_room_info() -> Dictionary:
	var sel := _room_list.get_selected_items()
	if sel.is_empty():
		return {}
	return _room_rows.get(int(sel[0]), {}) as Dictionary


## 加入按钮跟着选中的房间换字：对局中的写「观战」，还差人的写「加入」。
## 服务器收到 join_room 会自己判断该给座位还是给观战席，这里只管叫法。
func _update_join_btn() -> void:
	var info := _selected_room_info()
	if info.is_empty():
		_join_btn.text = "加入房间"
		_join_btn.tooltip_text = "加入选中的房间"
		return
	if bool(info.get("watchable", false)) and not bool(info.get("joinable", false)):
		_join_btn.text = "观战"
		_join_btn.tooltip_text = "这局正在打，进去当观众；谁退位就能接管他的座位"
	else:
		_join_btn.text = "加入房间"
		_join_btn.tooltip_text = "加入选中的房间"
	if bool(info.get("locked", false)):
		_join_btn.text += "（需密码）" if _join_btn.text.begins_with("加入") else ""
		_join_btn.tooltip_text = "私人房间，进入要报密码"


func _selected_room() -> String:
	var sel := _room_list.get_selected_items()
	if sel.is_empty():
		return ""
	return String(_room_list.get_item_metadata(int(sel[0])))


func _on_room_activated(index: int) -> void:
	if bool(_room_list.is_item_disabled(index)):
		return
	_join_room_by_name(String(_room_list.get_item_metadata(index)))


func _on_join_room() -> void:
	var target := _selected_room()
	if target == "":
		_toast_error("请先在列表里选一个房间")
		return
	_join_room_by_name(target)


func _join_room_by_name(target: String, password := "") -> void:
	if not Net.is_connected:
		_toast_error("请先连接服务器")
		return
	if _in_room:
		_toast_msg("你已在房间中，先离开当前房间")
		return
	## 目标房带锁：先弹密码框，别把空密码发过去白吃一条服务器报错。
	if password == "" and _room_is_locked(target):
		_open_join_dialog(target)
		return
	Net.send({"type": "join_room", "room_name": target,
			"player_name": _my_name(), "password": password})


## 列表行里记着这一项的 info；按房名回溯比「拿选中索引」稳，
## 因为弹窗回包时选中项可能已经变了。
func _room_is_locked(target: String) -> bool:
	for idx in _room_list.item_count:
		if String(_room_list.get_item_metadata(idx)) == target:
			var info: Dictionary = _room_rows.get(idx, {})
			return bool(info.get("locked", false))
	return false


func _refresh_create_password_row() -> void:
	if _create_password_row == null or _create_private == null:
		return
	_create_password_row.visible = _create_private.button_pressed
	if not _create_private.button_pressed:
		_create_password_edit.text = ""


func _on_create_room() -> void:
	if not Net.is_connected:
		_toast_error("请先连接服务器")
		return
	var room := _room_name_edit.text.strip_edges()
	if room == "":
		_toast_error("请先填写房间名")
		return
	var private_room := _create_private != null and _create_private.button_pressed
	var password := _create_password_edit.text.strip_edges() if _create_password_edit else ""
	if private_room and password == "":
		_toast_error("私人房要设一个密码")
		_create_password_edit.grab_focus()
		return
	Net.send({"type": "create_room", "name": room,
			"player_name": _my_name(), "mode": _create_mode,
			"public": not private_room, "password": password})


## 密码弹窗：一层压暗 + 居中小面板。它不是 Window，桌面和全屏都能用，
## 也不会像系统窗口那样在无头自检里弹出一个真窗口。
func _build_join_dialog() -> void:
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.visible = false
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(layer)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.08, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)

	var panel := _make_panel(380)
	var box := _box_of(panel)
	var title := GameTheme.label("私人房间", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	box.add_child(title)
	var sub := GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.name = "JoinDialogSub"
	box.add_child(sub)

	_dialog_password = GameTheme.make_input("输入房间密码", "")
	_dialog_password.secret = true
	_dialog_password.max_length = 16
	_style_compact_input(_dialog_password, 0, 34)
	_dialog_password.text_submitted.connect(func(_t: String):
		Sfx.play("keypress")
		_confirm_join())
	box.add_child(_dialog_password)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	var cancel := GameTheme.make_button("取消", GameTheme.PANEL, GameTheme.FONT_SIZE_SMALL)
	_style_online_button(cancel, "secondary", 34, 13)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(func(): _join_dialog.visible = false)
	btns.add_child(cancel)
	var enter := GameTheme.make_button("进入房间", GameTheme.ACCENT)
	_style_online_button(enter, "primary", 34, 13)
	enter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enter.pressed.connect(_confirm_join)
	btns.add_child(enter)
	box.add_child(btns)

	center.add_child(panel)
	_join_dialog = layer


func _open_join_dialog(target: String) -> void:
	_dialog_room = target
	var sub := _join_dialog.find_child("JoinDialogSub", true, false) as Label
	if sub != null:
		sub.text = "「%s」设了密码，报对了才能进；观战也要密码。" % target
	_dialog_password.text = ""
	_join_dialog.visible = true
	_dialog_password.grab_focus()


func _confirm_join() -> void:
	if _dialog_room == "":
		return
	var pwd := _dialog_password.text.strip_edges()
	if pwd == "":
		_toast_error("请输入密码")
		return
	_join_dialog.visible = false
	_join_room_by_name(_dialog_room, pwd)


## 密码错了服务器会退回一条 bad_password：把弹窗再立起来，别让玩家猜。
func _reopen_join_dialog() -> void:
	if _dialog_room != "":
		_open_join_dialog(_dialog_room)


# ---------------------------------------------------------------------------
# 模式：建房时选一次，进房后房主随时还能改
# ---------------------------------------------------------------------------

## 三个模式在单机、联机、服务器三处同名同 key，label 只写模式名，
## 人数够不够由房间那一行的说明实时讲，别塞进按钮里。
func _make_mode_option(current: String, on_pick: Callable) -> OptionButton:
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(118, 30)
	for i in MODE_CHOICES.size():
		opt.add_item(String(MODE_CHOICES[i].get("label", "")))
		opt.set_item_tooltip(i, String(MODE_CHOICES[i].get("hint", "")))
		if String(MODE_CHOICES[i].get("key", "")) == current:
			opt.select(i)
	if opt.selected < 0:
		opt.select(0)
	opt.item_selected.connect(on_pick)
	_style_online_option(opt)
	return opt


func _mode_index(key: String) -> int:
	for i in MODE_CHOICES.size():
		if String(MODE_CHOICES[i].get("key", "")) == key:
			return i
	return 0


## 服务器传来的模式 key：认不出来就退回身份局，客户端不会因为多了一个新模式而崩。
## 旧服务器只有一个 "team"，它带着主公 +1 体力，按明牌档接才对得上桌上的血珠数。
func _mode_key_or(raw: Variant) -> String:
	var key := String(raw)
	if key == "team":
		return "team_open"
	for m in MODE_CHOICES:
		if String(m.get("key", "")) == key:
			return key
	return DEFAULT_MODE


func _mode_label(key: String) -> String:
	return String(MODE_CHOICES[_mode_index(key)].get("label", key))


func _mode_hint(key: String) -> String:
	return String(MODE_CHOICES[_mode_index(key)].get("hint", ""))


func _choose_create_mode(key: String) -> void:
	_create_mode = key
	if _create_mode_option != null:
		_create_mode_option.select(_mode_index(key))


## 房主改模式只发请求，本机不抢先落地：等服务器广播 room_mode_changed，
## 房主和其他人看到的才是同一个模式，改坏了也只是回到原来那个。
func _on_room_mode_picked(key: String) -> void:
	Net.send({"type": "set_mode", "mode": key})


## 出牌时限和模式同一套做法：本机不抢先落地，等服务器广播 prompt_timeout_changed。
## 抢着改的话，房主屏幕上先跳成新数、别人还挂着旧数，倒计时就对不上了。
func _on_prompt_picked(index: int) -> void:
	if _prompt_option == null:
		return
	var secs := int(_prompt_option.get_item_id(index))
	if secs == int(Net.prompt_seconds):
		return
	Net.send({"type": "set_prompt_timeout", "seconds": secs})


## 把下拉框和那行说明对齐到服务器下发的秒数。
## 服务器还没说过（0）就不动档位，只在说明里写明还没拿到。
func _sync_prompt_option() -> void:
	if _prompt_option == null or _prompt_caption == null:
		return
	var secs := int(Net.prompt_seconds)
	if secs > 0:
		var at := _prompt_index(secs)
		if at < 0:
			## 不在常用档里的值（比如服务器用启动参数起了 20 秒）临时补一项，
			## 不然界面只能把它说成另一档，房主还会以为现在就是那个数。
			_prompt_option.add_item("%d 秒" % secs, secs)
			at = _prompt_index(secs)
		_prompt_option.select(at)
		_prompt_caption.text = "出牌时限 %d 秒：轮到自己到点没出手，服务器就替你收尾" % secs
	else:
		_prompt_caption.text = "出牌时限：还在等服务器下发这一间的时长"
	_prompt_option.tooltip_text = "只影响这一间房，改完当前这一轮立刻按新数重排"


## 这一版 OptionButton 没有 get_index_from_id，只能拿着 id 一行行问过去。
## 找不到返回 -1，由调用方决定是补一项还是不做声。
func _prompt_index(secs: int) -> int:
	for i in _prompt_option.get_item_count():
		if int(_prompt_option.get_item_id(i)) == secs:
			return i
	return -1


## 房间列表、建房回执、换模式广播三种报文都带这几个字段，统一从这儿进。
func _set_room_mode(msg: Dictionary) -> void:
	_room_mode = _mode_key_or(msg.get("mode", DEFAULT_MODE))
	## 只有 null 表示「不锁座位」：JSON 把服务器写的 4 解析成 float，
	## 按 TYPE_INT 判的话 2V2 的四人要求会在联机路上凭空丢掉。
	_room_mode_seats = _int_field(msg.get("mode_seats"))
	_room_mode_min = _int_field(msg.get("mode_min_seats"))
	if _room_mode_option != null:
		_room_mode_option.select(_mode_index(_room_mode))


## 服务器发的整数都按这一套读：int 与 float 都收，null（含老版本没发的字段）读成 0。
func _int_field(v: Variant) -> int:
	return int(v) if (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) else 0


## 模式对座位的要求：钉死的（2V2）必须刚好，只有下限的（身份局 4 人起）坐够就行。
## 两个数都由服务器给，客户端不自己另判一套，免得按下去才吃一条报错。
func _mode_seats_ok() -> bool:
	if _room_mode_seats > 0:
		return _members.size() == _room_mode_seats
	if _room_mode == "identity":
		return _members.size() in [5,8]
	return _room_mode_min <= 0 or _members.size() >= _room_mode_min


## 房间页那行小字：先报模式，再说人数差在哪儿，差多少直接写出来，
## 省得房主点了开始才看见服务器弹的错误。
func _room_mode_note() -> String:
	var here := _members.size()
	if _room_mode_seats > 0:
		var gap := _room_mode_seats - here
		if gap > 0:
			return "%s 要 %d 个座位，还差 %d 个" % [_mode_label(_room_mode), _room_mode_seats, gap]
		if gap < 0:
			return "%s 要 %d 个座位，多了 %d 个" % [_mode_label(_room_mode), _room_mode_seats, -gap]
		return "%s · 座位齐了" % _mode_label(_room_mode)
	if _room_mode == "identity" and here not in [5,8]:
		return "身份局限 5 或 8 人，当前 %d 人。4 人请选 2V2。" % here
	if here < _room_mode_min:
		return "%s 要 %d 个座位，还差 %d 个" % [_mode_label(_room_mode), _room_mode_min,
				_room_mode_min - here]
	return "%s · %d 个座位" % [_mode_label(_room_mode), here]


# ---------------------------------------------------------------------------
# 房间内操作
# ---------------------------------------------------------------------------

func _on_toggle_ready() -> void:
	Net.send({"type": "set_ready"})


func _on_add_bot() -> void:
	Net.send({"type": "add_bot"})


func _on_remove_bot() -> void:
	var last := ""
	for pid in _members.keys():
		if bool((_members[pid] as Dictionary).get("is_bot", false)):
			last = String(pid)
	if last == "":
		_toast_error("房间里没有机器人")
		return
	Net.send({"type": "remove_bot", "bot_id": last})


# ---------------------------------------------------------------------------
# 选将：服务器私发三张牌面，挑一张交上去
# ---------------------------------------------------------------------------

## 换一批牌面（进房 / 重连 / 一局打完回大厅 / 重抽）。牌面是新的，上一张选定就作废了。
## msg 里带 rerolls_left 就按服务器说的算；没带（老服务器）就按满额显示，
## 反正点了没回音也不会真扣掉次数——次数是服务器记的，不是这里。
func _set_offers(raw: Variant, msg: Dictionary = {}) -> void:
	_offers.clear()
	_my_hero = ""
	if msg.has("rerolls_left"):
		_hero_rerolls = clampi(int(msg.get("rerolls_left")), 0, HeroDraft.REROLLS_MAX)
	else:
		_hero_rerolls = HeroDraft.REROLLS_MAX
	if typeof(raw) != TYPE_ARRAY:
		return
	for c in (raw as Array):
		var hero_name := String(c)
		## 服务器可能比客户端新：认不出来的名字不摆牌。
		if not HeroData.get_hero(hero_name).is_empty() and HeroData.is_implemented(hero_name):
			_offers.append(hero_name)


func _on_pick_hero() -> void:
	if _offers.is_empty():
		_toast_error("还没收到武将牌面")
		return
	if is_instance_valid(_draft):
		return
	_draft = HeroDraft.popup(self, _offers, DRAFT_TITLE)
	_draft.picked.connect(_on_draft_picked)
	_draft.cancelled.connect(_close_draft)
	_draft.reroll_requested.connect(_on_draft_reroll)
	_draft.rerolls_left = _hero_rerolls


## 重抽只发请求：牌面要等服务器发回来，那时才把剩下的次数写进面板。
## 半路断了也不至于白扣一次，玩家再点一次就行。
func _on_draft_reroll() -> void:
	Net.send({"type": "reroll_hero"})


func _on_draft_picked(hero_name: String) -> void:
	_close_draft()
	Net.send({"type": "select_hero", "hero_name": hero_name})


func _close_draft() -> void:
	if is_instance_valid(_draft):
		_draft.close()
	_draft = null


func _refresh_hero_row() -> void:
	_hero_btn.disabled = _offers.is_empty() or not _in_room
	if _my_hero != "":
		_hero_caption.text = "已选：%s" % _my_hero
	elif _offers.is_empty():
		_hero_caption.text = "牌面还没发下来"
	else:
		_hero_caption.text = "未选将 · 手上有 %s" % _join_names(_offers)
	GameTheme.clear_children_sync(_hero_art)
	var art := HeroPortrait.try_make(_my_hero, 34, 45, 0.30)
	if art != null:
		art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_hero_art.add_child(art)


func _join_names(names: Array) -> String:
	var out := ""
	for n in names:
		if out != "":
			out += "、"
		out += String(n)
	return out


func _on_start_game() -> void:
	Net.send({"type": "start_game"})


func _on_announcement_submitted(text: String) -> void:
	Sfx.play("keypress")
	Net.send({"type": "set_announcement", "text": text.strip_edges()})


func _on_chat_submitted(text: String) -> void:
	var msg := text.strip_edges()
	if msg == "":
		return
	Sfx.play("keypress")
	Net.send({"type": "chat", "text": msg})
	_chat_edit.text = ""


func _on_leave_room() -> void:
	## Python 版没有退房协议：断开即离开，服务器会顺带清理空房间。
	Net.disconnect_from_server()
	_leave_room_local()
	_status_label.text = "已断开"
	_refresh_page()


func _on_back_to_menu() -> void:
	var snap: Texture2D = null
	if DisplayServer.get_name() != "headless":
		var vtex := get_viewport().get_texture()
		if vtex != null:
			var img := vtex.get_image()
			if img != null and not img.is_empty():
				snap = ImageTexture.create_from_image(img)
	var main := _find_main_menu()
	if main != null:
		main.call("_on_online_lobby_back_with_snapshot", snap)
	Net.disconnect_from_server()
	queue_free()


func _find_main_menu() -> Node:
	if not is_inside_tree():
		return null
	var cs := get_tree().current_scene
	if cs != null and cs.has_method("_on_online_lobby_back_with_snapshot"):
		return cs
	for node in get_tree().root.get_children():
		if node.has_method("_on_online_lobby_back_with_snapshot"):
			return node
	return null


# ---------------------------------------------------------------------------
# 消息分发
# ---------------------------------------------------------------------------

func _on_net_message(msg: Dictionary) -> void:
	var t := String(msg.get("type", ""))
	if _table_active:
		## 对局中的状态与响应消息由桌面节点处理，这里只兜住房间级事件。
		match t:
			"room_closed", "kicked":
				_end_table()
				_on_room_closed(msg)
			"return_to_lobby":
				var was_spectating := bool(Net.is_spectating)
				_end_table()
				if was_spectating:
					## 纯观战的人看完这一局就该下场：断开这条连接，观战席随之释放。
					## 中途接管上来的人（is_spectating 已归零）走下面普通玩家那条路。
					Net.disconnect_from_server()
					_toast_msg("本局结束，已退出观战")
				else:
					_toast_msg("对局结束，已回到房间")
			"took_over":
				## 观战的人接管了座位：从现在起他是要打牌的人了。桌面自己会切成
				## 可操作模式，大厅这边只把「在房间里」这套状态立起来，
				## 好让这局打完后他像普通玩家一样留在房间页，而不是被请出去。
				_in_room = true
				_my_ready = false
				_my_hero = String(msg.get("hero_name", ""))
				_offers.clear()
				_members.clear()
				_set_room_mode(msg)
		return
	match t:
		"room_list":
			_fill_rooms(msg)
		"room_created", "room_joined", "reconnected":
			## 对局中进房会被服务器发回一张观战席：不进准备页，直接开一张只读桌面。
			if bool(msg.get("spectating", false)):
				_start_spectate_table(msg)
				return
			if msg.has("locked"):
				_room_locked = bool(msg.get("locked", false))
			_dialog_room = ""
			if _join_dialog != null:
				_join_dialog.visible = false
			_set_offers(msg.get("hero_choices"), msg)
			## 断线重连时服务器还记得断线前选的是谁
			_my_hero = String(msg.get("hero_name", ""))
			_set_room_mode(msg)
			_enter_room()
		"room_mode_changed":
			_set_room_mode(msg)
			_refresh_room()
			_toast_msg("模式已切换为 %s" % _mode_label(_room_mode))
		"prompt_timeout_changed":
			## 时限是房间级设置，服务器已经把新秒数记在 Net.prompt_seconds 上了。
			_sync_prompt_option()
			_toast_msg("出牌时限已改为 %d 秒" % int(msg.get("seconds", 0)))
		"hero_choices":
			_set_offers(msg.get("choices"), msg)
			## 重抽回来的新三张：面板还开着就地换牌，不用关了再开一次。
			if is_instance_valid(_draft):
				_draft.set_choices(_offers, DRAFT_TITLE)
				_draft.rerolls_left = _hero_rerolls
			_refresh_room()
		"player_joined":
			var jpid := String(msg.get("player_id", ""))
			_members[jpid] = {
				"name": String(msg.get("name", "")),
				"is_ready": bool(msg.get("is_bot", false)),
				"is_bot": bool(msg.get("is_bot", false)),
				## 机器人入场就带着它挑好的武将，座位表上立刻能看见
				"hero": String(msg.get("hero_name", "")),
			}
			_refresh_room()
		"player_left", "player_disconnected":
			_members.erase(String(msg.get("player_id", "")))
			_refresh_room()
		"player_reconnected":
			_refresh_room()
		"player_ready_changed":
			var rpid := String(msg.get("player_id", ""))
			var ready := bool(msg.get("is_ready", false))
			if rpid == Net.player_id:
				_my_ready = ready
			if _members.has(rpid):
				(_members[rpid] as Dictionary)["is_ready"] = ready
			_refresh_room()
		"player_hero_changed":
			var hpid := String(msg.get("player_id", ""))
			var hero_name := String(msg.get("hero_name", ""))
			if _members.has(hpid):
				(_members[hpid] as Dictionary)["hero"] = hero_name
			if hpid == Net.player_id:
				_my_hero = hero_name
			_refresh_room()
		"announcement_updated":
			Net.announcement = String(msg.get("text", ""))
			_announcement_label.text = "公告：%s" % Net.announcement
		"chat":
			_append_chat(msg)
		"your_state":
			_sync_members(msg)
		"game_started":
			_start_table(msg)
		"return_to_lobby":
			_end_table()
		"room_closed", "kicked":
			_on_room_closed(msg)
		"error":
			var err := String(msg.get("message", ""))
			## 密码错了：把弹窗再立起来，玩家只需重输，不用从列表重选。
			if String(msg.get("code", "")) == "bad_password":
				_reopen_join_dialog()
			## 服务器重启后房间没了、token 过期：重试也不会成功，别把玩家困在假重连里。
			if err.contains("重连失败"):
				_abort_reconnect(err)
			else:
				_toast_error(err)


func _on_room_closed(msg: Dictionary) -> void:
	var reason := String(msg.get("reason", ""))
	if reason == "":
		reason = String(msg.get("message", "房间已结束"))
	if msg.get("type") == "kicked":
		Sfx.play("error")
	_toast_msg(reason)
	_leave_room_local()
	if Net.is_connected:
		Net.send({"type": "get_rooms"})


## 服务器每次广播都带完整座位表，用它兜底刷新，避免增量事件漏项。
func _sync_members(msg: Dictionary) -> void:
	if not _in_room:
		return
	var data := _as_dict(msg.get("data"))
	var players: Variant = data.get("players")
	if typeof(players) != TYPE_ARRAY:
		return
	var next := {}
	for info in (players as Array):
		var d: Dictionary = info
		var pid := String(d.get("player_id", ""))
		var ready := bool(d.get("is_ready", false))
		var old: Dictionary = _as_dict(_members.get(pid))
		next[pid] = {
			"name": String(d.get("name", "")),
			"is_ready": ready,
			"is_bot": pid.begins_with("bot_"),
			## 大厅阶段服务器不下发武将，保留玩家自己选出来的记录
			"hero": String(d.get("hero_name", "")) if String(d.get("hero_name", "")) != ""
					else String(old.get("hero", "")),
		}
		if pid == Net.player_id:
			## 重连回房间时只有 this 报文带准备状态，不补一下按钮就会显示错。
			_my_ready = ready
	if next.is_empty():
		return
	_members = next
	_refresh_room()


func _as_dict(v: Variant) -> Dictionary:
	return v if typeof(v) == TYPE_DICTIONARY else {}


## 仅开发截图用：把大厅填成「已连接 + 示例房间/成员」状态，不发起网络连接。
func _debug_apply_demo_state(as_host: bool) -> void:
	_demo_connected = true
	Net.status_text = "已连接 · 3 间房在线　本地大厅 · 127.0.0.1:8765"
	Net.player_id = "p_me"
	Net.player_name = "玩家"
	Net.host_id = "p_me" if as_host else "p_zhou"
	Net.is_host = as_host
	Net.room_name = "周瑜的茶局"
	Net.announcement = "今晚先身份局，下一把 2V2。 —— 周瑜"
	Net.prompt_seconds = 45
	_in_room = true
	_room_locked = false
	_room_mode = "identity"
	_room_mode_seats = 0
	_room_mode_min = 4
	_my_ready = false
	_my_hero = ""
	_offers = []
	_members = {
		"p_zhou": {"name": "周瑜", "is_ready": true, "is_bot": false, "hero": "周瑜"},
		"p_daqiao": {"name": "大乔", "is_ready": true, "is_bot": false, "hero": "大乔"},
		"p_caocao": {"name": "曹操", "is_ready": true, "is_bot": true, "hero": "曹操"},
		"p_liubei": {"name": "刘备", "is_ready": true, "is_bot": true, "hero": "刘备"},
		"p_me": {"name": "玩家", "is_ready": false, "is_bot": false, "hero": ""},
	}
	_fill_rooms({"rooms": [
		{"room_name": "周瑜的茶局", "mode": "identity", "seats": 5, "seat_cap": 8,
				"status": "等待中", "joinable": true, "locked": false},
		{"room_name": "赤壁夜谈", "mode": "team_open", "seats": 3, "seat_cap": 4,
				"status": "准备中", "joinable": true, "locked": false},
		{"room_name": "大乱斗 · 试胆", "mode": "brawl", "seats": 6, "seat_cap": 8,
				"status": "对局中 · 可观战", "joinable": false, "watchable": true, "locked": false},
		{"room_name": "建安诗会", "mode": "team_hidden", "seats": 2, "seat_cap": 4,
				"status": "等待中", "joinable": true, "locked": true},
	]})
	_room_list.select(0)
	_update_join_btn()
	_announcement_edit.text = Net.announcement
	_append_chat({"name": "大乔", "text": "来了来了，等我选个将。"})
	_append_chat({"name": "周瑜", "text": "今晚先身份局，下一把 2V2。"})
	_append_chat({"name": "曹操", "text": "准备好了，随时开。"})
	_refresh_room()
	_refresh_page()


func _append_chat(msg: Dictionary) -> void:
	_chat_view.push_color(GameTheme.GOLD)
	_chat_view.add_text("%s：" % String(msg.get("name", "有人")))
	_chat_view.pop()
	_chat_view.add_text(String(msg.get("text", "")) + "\n")


# ---------------------------------------------------------------------------
# 页面刷新
# ---------------------------------------------------------------------------

func _enter_room() -> void:
	_in_room = true
	_my_ready = false
	_members.clear()
	_announcement_edit.text = Net.announcement
	Net.send({"type": "get_rooms"})
	_refresh_room()
	_refresh_page()


func _leave_room_local() -> void:
	_in_room = false
	_my_ready = false
	_room_locked = false
	_dialog_room = ""
	if _join_dialog != null:
		_join_dialog.visible = false
	_room_mode = DEFAULT_MODE
	_room_mode_seats = 0
	_room_mode_min = 0
	_members.clear()
	_offers.clear()
	_my_hero = ""
	_close_draft()
	Net.announcement = ""
	_room_title.text = "尚未加入房间"
	_announcement_label.text = "公告：无"
	GameTheme.clear_children_sync(_members_box)
	GameTheme.clear_children_sync(_hero_art)


func _refresh_page() -> void:
	var connected := Net.is_connected or _demo_connected
	## 主动断开（退出观战就走这条）不发 connection_changed，状态行没人写，
	## 只能在这里跟着 Net 现读一次，否则人已经下场，界面上还挂着「已连接」。
	_status_label.text = Net.status_text
	var dot: Label = null
	if _status_label != null:
		dot = _status_label.get_parent().get_node_or_null("OnlineStatusDot") as Label
	if dot != null:
		dot.add_theme_color_override("font_color",
				Color(0.56, 0.86, 0.74, 0.95) if connected else Color(0.68, 0.62, 0.62, 0.65))
	_connect_btn.text = "断开连接" if connected else "连接"
	_host_edit.editable = not connected
	_port_edit.editable = not connected
	_room_list.visible = connected
	_join_btn.visible = connected and not _in_room
	_create_btn.visible = connected and not _in_room
	_room_name_edit.visible = connected and not _in_room
	_create_mode_row.visible = connected and not _in_room
	if _create_private != null:
		_create_private.visible = connected and not _in_room
	if _create_password_row != null:
		_create_password_row.visible = (connected and not _in_room
				and _create_private != null and _create_private.button_pressed)
	_offline_hint.visible = not connected
	if _in_room_hint != null:
		_in_room_hint.visible = connected and _in_room
	_create_box.visible = connected and not _in_room
	_room_empty.visible = not _in_room
	_room_content.visible = _in_room
	_room_wrap.visible = true
	_room_mode_row.visible = _in_room
	_ready_btn.visible = _in_room
	_hero_row.visible = _in_room
	_start_btn.visible = _in_room and Net.is_host
	_add_bot_btn.visible = _in_room and Net.is_host
	_remove_bot_btn.visible = _in_room and Net.is_host
	_prompt_row.visible = _in_room
	_prompt_option.visible = _in_room and Net.is_host
	_announcement_edit.visible = _in_room and Net.is_host
	if _in_room:
		_ready_btn.text = "取消准备" if _my_ready else "准备"
		## 模式下拉只有房主看得见（OptionButton 没有「只读」状态，灰掉反而读不清），
		## 其他人靠右边那行小字知道当前模式和人够不够。
		_room_mode_option.visible = Net.is_host
		_room_mode_option.tooltip_text = _mode_hint(_room_mode)
		## 人数不满足模式要求时直接按不动，比点了再吃一条服务器报错好读。
		_start_btn.disabled = _members.size() < 2 or not _mode_seats_ok()


func _refresh_room() -> void:
	if not _in_room:
		return
	_room_title.text = "房间：%s%s　房主：%s%s" % ["🔒 " if _room_locked else "",
			Net.room_name, _display_name(Net.host_id),
			"（你）" if Net.is_host else ""]
	if _room_mode_caption != null:
		_room_mode_caption.text = _room_mode_note()
	_sync_prompt_option()
	if Net.announcement != "":
		_announcement_label.text = "公告：%s" % Net.announcement
	_refresh_hero_row()

	GameTheme.clear_children_sync(_members_box)
	for pid in _members.keys():
		var info: Dictionary = _members[pid]
		var id := String(pid)
		var is_me := id == Net.player_id
		var caption := "%s%s" % [String(info.get("name", "?")), "（你）" if is_me else ""]
		if id == Net.host_id:
			caption = "★ " + caption
		var hero := String(info.get("hero", ""))
		if hero != "" and hero != String(info.get("name", "")):
			caption += "  ·  " + hero
		var lbl := GameTheme.label(caption, 13,
				Color("#f5e3ae") if is_me else Color("#e2eaef"))
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.clip_text = true
		lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var art := HeroPortrait.try_make(hero, 20, 27, 0.30)
		if art != null:
			art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(art)
		row.add_child(lbl)
		var is_ready := bool(info.get("is_ready", false))
		row.add_child(GameTheme.label("已准备" if is_ready else "未准备",
				11,
				Color("#8ad6c1") if is_ready else Color(0.62, 0.69, 0.75, 0.78)))
		if Net.is_host and not is_me:
			var kick := GameTheme.make_button("踢出", GameTheme.DANGER, 11)
			_style_online_button(kick, "danger", 24, 11)
			kick.custom_minimum_size = Vector2(44, 24)
			kick.pressed.connect(_on_kick.bind(id))
			row.add_child(kick)
		_members_box.add_child(row)
	_refresh_page()


func _on_kick(pid: String) -> void:
	Net.send({"type": "kick_player", "target_id": pid})


func _display_name(pid: String) -> String:
	if _members.has(pid):
		return String((_members[pid] as Dictionary).get("name", pid))
	return pid if pid != "" else "—"


func _toast_error(text: String) -> void:
	Sfx.play("error")
	_toast_msg(text)


func _toast_msg(text: String) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.8)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.5)


# ---------------------------------------------------------------------------
# 对局切换
# ---------------------------------------------------------------------------

func _start_table(msg: Dictionary) -> void:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		_toast_error("无法加载对局场景")
		return
	var eng := NetEngine.new()
	eng.setup(_send_to_net, Net.player_id)
	var table := packed.instantiate()
	table.call("setup_online", eng, Net.player_id, Profile.player_name)
	table.tree_exited.connect(_on_table_closed)
	_table_active = true
	_show_own_table(table)
	## 服务器说保密才提：不保密时提一句，玩家反而满桌子去找那些看不见的身份。
	## 身份局和 2V2 藏的不是同一件事，文案分开写。
	var note := ""
	if bool(msg.get("roles_secret", false)):
		note = "　对面身份不公开" if bool(msg.get("team_mode", false)) \
				else "　身份已保密，阵亡才翻开"
	_toast_msg("对局开始：%s%s" % [String(msg.get("mode_text", "身份模式")), note])


func _send_to_net(data: Dictionary) -> void:
	Net.send(data)


## 观战桌面：进房时这局已经在打，服务器发的是观战席（room_joined.spectating）。
## 没有选将、没有准备，直接把只读桌面挂上去，全桌靠 game_state 画。
func _start_spectate_table(msg: Dictionary) -> void:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		_toast_error("无法加载对局场景")
		return
	_set_room_mode(msg)
	var eng := NetEngine.new()
	eng.setup(_send_to_net, Net.player_id)
	var table := packed.instantiate()
	table.call("setup_online", eng, Net.player_id, Profile.player_name, true)
	table.tree_exited.connect(_on_table_closed)
	_table_active = true
	_show_own_table(table)
	_toast_msg("观战模式：%s · 谁中途退出就能接管他的座位" % String(msg.get("mode_text", "")))


func _show_own_table(table: Node) -> void:
	if is_instance_valid(_current_table):
		_current_table.queue_free()
	_current_table = table
	if table != null:
		get_tree().root.add_child.call_deferred(table)
		hide()
	else:
		show()


func _on_table_closed() -> void:
	_table_active = false
	_current_table = null
	show()
	_refresh_room()
	## 观战席收回后并不在房间里（_in_room=false），_refresh_room 会提前 return，
	## 得单独刷一次页面，否则连接已断却还留着上一屏的房间列表。
	_refresh_page()


## 服务器把房间重置回大厅（或房间被关闭）时收回桌面。
func _end_table() -> void:
	if is_instance_valid(_current_table):
		_current_table.queue_free()
	_current_table = null
	_table_active = false
	## 上一局的武将作废，新一批牌面马上会私发过来；选将窗也别留在那儿。
	_my_hero = ""
	_close_draft()
	show()
	_refresh_room()
