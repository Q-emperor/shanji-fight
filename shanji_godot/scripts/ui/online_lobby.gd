extends Control
## 联机大厅：连接服务器 → 房间列表 → 房间内准备/选将/聊天 → 开始对局。
##
## 服务器仍是 Python 版 server.py（websockets），一条消息一个文本帧。
## 本节点只做展示与发包，游戏逻辑全部在桌面 + NetEngine 里。

const TABLE_SCENE := "res://scenes/ui/game_table.tscn"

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
				"hint": "主公 +1 体力上限，由主公先动手；身份在阵亡或终局时公开。"
						+ "主公、忠臣、反贼、内奸各要一个座位，所以不足 4 人开不了桌。"},
		{"key": "team_open", "label": "2V2 明牌",
				"hint": "隔位同队，每队一名主公，四家身份全部翻开、主公 +1 体力上限。"
						+ "出牌顺序固定：一方主公 → 另一方主公 → 一方忠臣 → 另一方忠臣。"
						+ "任一方主公阵亡，对局立刻结束。固定 4 个座位。"},
		{"key": "team_hidden", "label": "2V2 谜底",
				"hint": "隔位同队，身份只对自己和队友翻开，对面谁是主公全靠自己读；"
						+ "主公没有体力加成，出牌顺序随机。"
						+ "任一方主公阵亡，对局立刻结束。固定 4 个座位。"},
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
	box.add_theme_constant_override("separation", 8)

	var style := StyleBoxFlat.new()
	style.bg_color = GameTheme.PANEL
	style.set_corner_radius_all(10)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0

	var wrap := PanelContainer.new()
	wrap.add_theme_stylebox_override("panel", style)
	wrap.custom_minimum_size = Vector2(width, 0)
	if expand:
		wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(box)
	return wrap


func _box_of(wrap: PanelContainer) -> VBoxContainer:
	return wrap.get_child(0) as VBoxContainer


func _section(text: String) -> Label:
	var lbl := GameTheme.label(text, GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return lbl


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


## 背景图压在纯色底上，再盖一层暗色给列表让路。
func _build_background() -> void:
	Backdrop.build(self, LOBBY_BG_NODE, LOBBY_BG_DIM)


func _build_layout() -> void:
	var bg := ColorRect.new()
	bg.color = GameTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_build_background()

	var root := MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	for m in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		root.add_theme_constant_override(m, 14)
	add_child(root)

	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 10)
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
	_server_box = _box_of(server_wrap)
	body.add_child(server_wrap)

	var room_wrap := _make_panel(0, true)
	_room_wrap = room_wrap
	var room_box := _box_of(room_wrap)
	## 没进房时这一栏别空着：给一句指路话，省得玩家以为界面崩了。
	_room_empty = GameTheme.label("先在左边挑一间房，或者新建一间。\n房间列表里能看到模式、人数和状态。",
			GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
	_room_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_room_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room_box.add_child(_room_empty)
	_room_content = VBoxContainer.new()
	_room_content.add_theme_constant_override("separation", 8)
	_room_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room_box.add_child(_room_content)
	body.add_child(room_wrap)

	var chat_wrap := _make_panel(300)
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
	back.focus_mode = Control.FOCUS_NONE
	back.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	back.add_theme_font_size_override("font_size", 14)
	back.add_theme_color_override("font_color", Color("#e8edf2"))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.05, 0.08, 0.12, 0.9)
	normal.border_color = Color(0.22, 0.30, 0.38, 0.6)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(3)
	normal.content_margin_left = 12
	normal.content_margin_right = 12
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6
	var hover := normal.duplicate()
	hover.bg_color = Color(0.08, 0.12, 0.17, 0.95)
	hover.border_color = Color(0.85, 0.70, 0.38, 0.7)
	back.add_theme_stylebox_override("normal", normal)
	back.add_theme_stylebox_override("hover", hover)
	back.add_theme_stylebox_override("pressed", hover)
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
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color("#f2f5f9"))
	row.add_child(title)
	var en := Label.new()
	en.text = "ONLINE"
	en.add_theme_font_size_override("font_size", 11)
	en.add_theme_color_override("font_color", Color(0.55, 0.62, 0.70, 0.9))
	en.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(en)
	var line := ColorRect.new()
	line.color = Color(0.22, 0.30, 0.38, 0.35)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	return row


## 顶部一条：左边标题与状态，右边地址/端口/昵称/连接。
## 连接断开时输入框锁住，状态那行跟着 Net.status_text 走，不另记一份。
func _build_topbar() -> PanelContainer:
	var wrap := _make_panel(0, true)
	var box := _box_of(wrap)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var title := GameTheme.label("连接", GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)

	_status_label = GameTheme.label(Net.status_text, GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_status_label)

	_host_edit = GameTheme.make_input("服务器地址", "127.0.0.1")
	_host_edit.custom_minimum_size = Vector2(210, 0)
	row.add_child(_host_edit)

	_port_edit = GameTheme.make_input("端口", "8765")
	_port_edit.custom_minimum_size = Vector2(72, 0)
	row.add_child(_port_edit)

	Net.player_name = Profile.player_name
	var nickname := GameTheme.label(Profile.player_name, 16, GameTheme.TEXT)
	nickname.name = "OnlineNickname"
	nickname.custom_minimum_size = Vector2(120, 0)
	nickname.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nickname.tooltip_text = Profile.player_name
	row.add_child(nickname)

	_connect_btn = GameTheme.make_button("连接", GameTheme.ACCENT, GameTheme.FONT_SIZE_SMALL)
	_connect_btn.pressed.connect(_on_connect_pressed)
	row.add_child(_connect_btn)

	box.add_child(row)
	return wrap


func _build_server_page() -> void:
	var list_head := HBoxContainer.new()
	list_head.add_theme_constant_override("separation", 8)
	var rooms_title := _section("房间列表")
	rooms_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_head.add_child(rooms_title)
	var refresh := GameTheme.make_button("刷新", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL)
	refresh.pressed.connect(_on_refresh_rooms)
	list_head.add_child(refresh)
	_server_box.add_child(list_head)

	_room_list = ItemList.new()
	_room_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_room_list.item_activated.connect(_on_room_activated)
	_room_list.item_selected.connect(func(_i: int): _update_join_btn())
	_server_box.add_child(_room_list)

	_offline_hint = GameTheme.label("未连接服务器：先填好右上角的地址和端口，点「连接」。\n也可以直接开一台本地服务器，连 127.0.0.1:8765。",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_offline_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_server_box.add_child(_offline_hint)

	_join_btn = GameTheme.make_button("加入房间", GameTheme.ACCENT2)
	_join_btn.pressed.connect(_on_join_room)
	_server_box.add_child(_join_btn)

	## 建房表单一整块收起来：没连服务器时把它藏掉，左边只剩「连接」一条指路话。
	_create_box = VBoxContainer.new()
	_create_box.add_theme_constant_override("separation", 6)
	_create_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_create_box.add_child(_spacer(4))
	_create_box.add_child(_section("新建房间"))

	## 建房时就把模式定下来，进房后房主随时还能改（见房间页那一排）。
	var create_mode_row := HBoxContainer.new()
	create_mode_row.add_theme_constant_override("separation", 6)
	var create_mode_title := GameTheme.label("模式",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	create_mode_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	create_mode_row.add_child(create_mode_title)
	_create_mode_option = _make_mode_option(_create_mode,
			func(i: int): _choose_create_mode(String(MODE_CHOICES[i].get("key", DEFAULT_MODE))))
	_create_mode_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create_mode_row.add_child(_create_mode_option)
	_create_mode_row = create_mode_row
	_create_box.add_child(create_mode_row)

	_room_name_edit = GameTheme.make_input("新房间名", "")
	_room_name_edit.text_submitted.connect(func(_t: String):
		Sfx.play("keypress")
		_on_create_room())
	_create_box.add_child(_room_name_edit)

	## 公开 / 私人：勾上私人房就多出一行密码，不勾密码框直接收起来。
	_create_private = CheckBox.new()
	_create_private.text = "私人房（需要密码）"
	_create_private.add_theme_font_size_override("font_size", GameTheme.FONT_SIZE_SMALL)
	_create_private.toggled.connect(func(on: bool): _refresh_create_password_row())
	_create_box.add_child(_create_private)

	_create_password_row = HBoxContainer.new()
	_create_password_row.add_theme_constant_override("separation", 6)
	var pwd_title := GameTheme.label("密码", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	pwd_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_create_password_row.add_child(pwd_title)
	_create_password_edit = GameTheme.make_input("进入房间要报的密码", "")
	_create_password_edit.secret = true
	_create_password_edit.max_length = 16
	_create_password_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_create_password_edit.text_submitted.connect(func(_t: String):
		Sfx.play("keypress")
		_on_create_room())
	_create_password_row.add_child(_create_password_edit)
	_create_password_row.visible = false
	_create_box.add_child(_create_password_row)

	_create_btn = GameTheme.make_button("创建房间", GameTheme.ACCENT)
	_create_btn.pressed.connect(_on_create_room)
	_create_box.add_child(_create_btn)
	_create_box.add_child(_spacer(4))
	_server_box.add_child(_create_box)

	var grow := Control.new()
	grow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_server_box.add_child(grow)


func _build_room_page(box: VBoxContainer) -> void:
	box.add_child(_section("房间"))

	_room_title = GameTheme.label("尚未加入房间", GameTheme.FONT_SIZE_BODY, GameTheme.TEXT)
	_room_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_room_title)

	## 模式一整排：房主用下拉改，其他人只看得见当前模式和还差几个座位。
	_room_mode_row = HBoxContainer.new()
	_room_mode_row.add_theme_constant_override("separation", 6)
	_room_mode_option = _make_mode_option(_room_mode,
			func(i: int): _on_room_mode_picked(String(MODE_CHOICES[i].get("key", DEFAULT_MODE))))
	_room_mode_row.add_child(_room_mode_option)
	_room_mode_caption = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_room_mode_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_mode_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room_mode_row.add_child(_room_mode_caption)
	box.add_child(_room_mode_row)

	_announcement_label = GameTheme.label("公告：无", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_announcement_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_announcement_label)

	_announcement_edit = GameTheme.make_input("房间公告（回车保存）", "")
	_announcement_edit.text_submitted.connect(_on_announcement_submitted)
	box.add_child(_announcement_edit)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 180)
	_members_box = VBoxContainer.new()
	_members_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_members_box)
	box.add_child(scroll)

	_hero_row = HBoxContainer.new()
	_hero_row.add_theme_constant_override("separation", 8)
	_hero_btn = GameTheme.make_button("选将", GameTheme.ACCENT, GameTheme.FONT_SIZE_SMALL)
	_hero_btn.tooltip_text = "从服务器发给你的三张武将牌面里挑一张"
	_hero_btn.pressed.connect(_on_pick_hero)
	_hero_row.add_child(_hero_btn)
	_hero_caption = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_hero_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hero_row.add_child(_hero_caption)
	## 立绘用 VBox 当壳子：没图时壳子是 0 尺寸，不会在面板上留个空位。
	_hero_art = VBoxContainer.new()
	_hero_row.add_child(_hero_art)
	box.add_child(_hero_row)

	_ready_btn = GameTheme.make_button("准备", GameTheme.ACCENT2)
	_ready_btn.pressed.connect(_on_toggle_ready)
	box.add_child(_ready_btn)

	var host_row := HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 8)
	_add_bot_btn = GameTheme.make_button("添加机器人", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL)
	_add_bot_btn.pressed.connect(_on_add_bot)
	host_row.add_child(_add_bot_btn)
	_remove_bot_btn = GameTheme.make_button("移除机器人", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL)
	_remove_bot_btn.pressed.connect(_on_remove_bot)
	host_row.add_child(_remove_bot_btn)
	box.add_child(host_row)

	## 出牌时限一整排：房主用下拉改，改完这一轮就按新数倒；
	## 其他人只看见右边那行小字，知道自己在被几分钟催。
	_prompt_row = HBoxContainer.new()
	_prompt_row.add_theme_constant_override("separation", 6)
	_prompt_option = OptionButton.new()
	_prompt_option.custom_minimum_size = Vector2(118, 32)
	GameTheme.attach_click_fx(_prompt_option)
	for s in PROMPT_CHOICES:
		_prompt_option.add_item("%d 秒" % int(s), int(s))
	_prompt_option.select(_prompt_index(PROMPT_CHOICES[0]))
	_prompt_option.item_selected.connect(_on_prompt_picked)
	_prompt_row.add_child(_prompt_option)
	_prompt_caption = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_prompt_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prompt_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prompt_row.add_child(_prompt_caption)
	box.add_child(_prompt_row)

	_start_btn = GameTheme.make_button("开始游戏", GameTheme.GOLD, GameTheme.FONT_SIZE_BODY)
	_start_btn.pressed.connect(_on_start_game)
	box.add_child(_start_btn)

	var leave := GameTheme.make_button("离开房间", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL)
	leave.pressed.connect(_on_leave_room)
	box.add_child(leave)


func _build_chat_page(box: VBoxContainer) -> void:
	box.add_child(_section("聊天"))
	_chat_view = RichTextLabel.new()
	_chat_view.scroll_following = true
	_chat_view.custom_minimum_size = Vector2(0, 320)
	_chat_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_chat_view)
	_chat_edit = GameTheme.make_input("说点什么…", "")
	_chat_edit.text_submitted.connect(_on_chat_submitted)
	box.add_child(_chat_edit)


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
	_dialog_password.text_submitted.connect(func(_t: String):
		Sfx.play("keypress")
		_confirm_join())
	box.add_child(_dialog_password)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 8)
	var cancel := GameTheme.make_button("取消", GameTheme.PANEL, GameTheme.FONT_SIZE_SMALL)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(func(): _join_dialog.visible = false)
	btns.add_child(cancel)
	var enter := GameTheme.make_button("进入房间", GameTheme.ACCENT)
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
	opt.custom_minimum_size = Vector2(118, 32)
	GameTheme.attach_click_fx(opt)
	for i in MODE_CHOICES.size():
		opt.add_item(String(MODE_CHOICES[i].get("label", "")))
		opt.set_item_tooltip(i, String(MODE_CHOICES[i].get("hint", "")))
		if String(MODE_CHOICES[i].get("key", "")) == current:
			opt.select(i)
	if opt.selected < 0:
		opt.select(0)
	opt.item_selected.connect(on_pick)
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
	Net.disconnect_from_server()
	queue_free()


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
	var connected := Net.is_connected
	## 主动断开（退出观战就走这条）不发 connection_changed，状态行没人写，
	## 只能在这里跟着 Net 现读一次，否则人已经下场，界面上还挂着「已连接」。
	_status_label.text = Net.status_text
	_connect_btn.text = "断开连接" if connected else "连接"
	_host_edit.editable = not connected
	_port_edit.editable = not connected
	_room_list.visible = connected and not _in_room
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
		if hero != "":
			caption += "　" + hero
		var lbl := GameTheme.label(caption, GameTheme.FONT_SIZE_SMALL,
				GameTheme.GOLD if is_me else GameTheme.TEXT)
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
				GameTheme.FONT_SIZE_SMALL,
				GameTheme.ACCENT if is_ready else GameTheme.TEXT_DIM))
		if Net.is_host and not is_me:
			var kick := GameTheme.make_button("踢出", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL)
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
