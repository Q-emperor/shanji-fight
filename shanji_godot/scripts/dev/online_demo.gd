extends Control

## 联机链路自检（开发工具，不属于游戏内容）。
##
## 合成模式：不连服务器，把 Python 服务器会下发的报文按顺序喂给大厅，
## 验证 网络层身份 → 大厅页面 → NetEngine 适配 → 游戏桌面渲染 → 响应回包
## → 断线/超时/回大厅 这条通路。
## 实时模式（--live）：真的连上本机 server.py，用大厅 UI 走一遍建房、
## 加机器人、准备、开局、结束回合。
## 截图模式（--shot）：只把大厅和选将弹窗摆出来存一张图，用来看牌面好不好看。
##
## 运行：
##   godot --headless --path . res://scenes/dev/online_demo.tscn
##   godot --headless --path . res://scenes/dev/online_demo.tscn -- --live
##   godot --path . res://scenes/dev/online_demo.tscn -- --shot

const LOBBY_SCENE := "res://scenes/ui/online_lobby.tscn"
const MY_ID := "p1"
const BOT_ID := "bot_0"

var _fails: Array[String] = []
var _notes: Array[String] = []
var _oks := 0
var _captured: Array[Dictionary] = []
var _type_counts := {}
## 实时模式里最近一条服务器报错，用来确认「驳回的理由」就是我们要测的那条
var _last_error := ""


func _ready() -> void:
	if OS.get_cmdline_user_args().has("--shot"):
		await _draft_shot()
		return
	# 自检不该被音效/悬停动画拖慢，也不需要窗口。
	await _synthetic()
	if OS.get_cmdline_user_args().has("--live"):
		await _live()
	else:
		_notes.append("未跑实时模式（加 --live 并先启动 server.py）")
	print("==== online flow: %d ok / %d failure(s) ====" % [_oks, _fails.size()])
	for f in _fails:
		print("  [FAIL] ", f)
	for n in _notes:
		print("  [note] ", n)
	get_tree().quit(1 if not _fails.is_empty() else 0)


## 大厅 + 选将弹窗的实拍图：排版本身要等几帧才稳定，所以存图前留 1.2 秒。
func _draft_shot() -> void:
	var lobby: Control = (load(LOBBY_SCENE) as PackedScene).instantiate()
	add_child(lobby)
	await _frames(3)
	_feed({"type": "room_created", "room_id": "r1", "room_name": "截图房",
			"player_id": MY_ID, "host_id": MY_ID, "is_host": true, "token": "tk",
			"announcement": "欢迎来到截图房",
			"hero_choices": ["关羽", "赵云", "吕蒙"]})
	_feed({"type": "player_joined", "player_id": BOT_ID, "name": "机器人1",
			"is_bot": true, "hero_name": "张辽"})
	_feed({"type": "chat", "name": "机器人1", "text": "房间人齐了"})
	lobby.call("_on_pick_hero")
	await _frames(2)
	var draft: Node = lobby._draft
	if draft != null:
		draft.call("_on_card_pressed", "赵云")
	await get_tree().create_timer(1.2).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://lobby_shot.png")
	print("截图已存 ", OS.get_user_data_dir(), "/lobby_shot.png")
	get_tree().quit(0)


# ---------------------------------------------------------------------------
# 合成模式
# ---------------------------------------------------------------------------

func _synthetic() -> void:
	var packed := load(LOBBY_SCENE) as PackedScene
	if packed == null:
		_fail("联机大厅场景无法加载")
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	await _frames(3)
	_check("大厅 UI 已构建", lobby.get_child_count() > 0)

	# 1) 身份：room_created 里的房间信息要落到 Net 单例上
	_feed({"type": "room_created", "room_id": "r1", "room_name": "自检房",
			"player_id": MY_ID, "host_id": MY_ID, "is_host": true,
			"token": "tk", "announcement": "欢迎自检",
			"hero_choices": ["关羽", "赵云", "吕蒙", "服务器新加的武将"]})
	_check("房间身份已记录", Net.player_id == MY_ID and Net.room_id == "r1"
			and Net.is_host and Net.token == "tk")
	await _frames(2)
	_check("已进入房间页", bool(lobby._in_room))

	# 1b) 选将：服务器私发的牌面里认不出的名字不能摆成空牌
	_check("牌面只收认得出的武将", (lobby._offers as Array).size() == 3,
			"实际 %s" % str(lobby._offers))
	_check("有牌面时选将按钮可点", not bool(lobby._hero_btn.disabled))
	_check("点选将能开弹窗", _press_button(lobby, "选将"))
	await _frames(2)
	var draft: Node = lobby._draft
	var cards := (draft.get("_cards_box") as Control).get_child_count() if draft != null else -1
	_check("弹窗摆了三张牌", cards == 3, "实际 %d 张" % cards)
	if draft != null:
		draft.call("_on_card_pressed", String(lobby._offers[0]))
		_press_button(draft, "确认选将")
		await _frames(2)
		_check("确认之后弹窗收起", lobby._draft == null)

	# 2) 大厅阶段的 your_state 用来兜底成员表（含 is_ready）
	_feed({"type": "your_state", "data": _lobby_state()})
	await _frames(2)
	_check("成员表已同步", (lobby._members as Dictionary).size() == 2)
	_check("本人准备状态", bool(lobby._my_ready))

	# 2b) 模式：服务器广播换模式后，大厅要认下模式，并按人数锁住「开始」
	_feed(_wire({"type": "room_mode_changed", "mode": "team_open", "mode_text": "2V2 明牌",
			"mode_seats": 4}))
	await _frames(2)
	_check("大厅记下房间模式", String(lobby._room_mode) == "team_open",
			"读到 %s" % str(lobby._room_mode))
	_check("2V2 要求 4 个座位", int(lobby._room_mode_seats) == 4)
	_check("座位不足时开始按钮锁住", bool(lobby._start_btn.disabled),
			"%d 座 / 房主=%s" % [(lobby._members as Dictionary).size(), Net.is_host])
	_check("模式下拉选中 2V2 明牌", int((lobby._room_mode_option as OptionButton).selected) == 1)
	## 旧服务器只会发 "team"，没有明牌/谜底之分：按明牌接，别退回身份局糊弄玩家。
	_feed(_wire({"type": "room_mode_changed", "mode": "team", "mode_text": "2V2",
			"mode_seats": 4}))
	await _frames(2)
	_check("旧写法 team 接成明牌档", String(lobby._room_mode) == "team_open",
			"读到 %s" % str(lobby._room_mode))
	## 自检里本人就是房主，所以只验「房主看得见」这一半；
	## 非房主那一半由服务器兜底（set_mode 会驳回「只有房主能切换模式」）。
	_check("房主看得见模式下拉", bool((lobby._room_mode_option as OptionButton).visible))
	## 身份局的下限也来自服务器（mode_min_seats）：两把椅子坐不出四张身份，按钮就该按住。
	_feed(_wire({"type": "room_mode_changed", "mode": "identity", "mode_seats": null,
			"mode_min_seats": 4}))
	await _frames(2)
	_check("身份局的 null 座位数读成不限制", int(lobby._room_mode_seats) == 0)
	_check("身份局下限读成 4", int(lobby._room_mode_min) == 4)
	_check("不足下限时开始按钮锁住", bool(lobby._start_btn.disabled))
	_check("小字写着还差两个", String(lobby._room_mode_caption.text).contains("还差 2 个"),
			String(lobby._room_mode_caption.text))
	## 老服务器不发这个字段：读成不限，人数够不够归服务器驳回，客户端不多拦一道。
	_feed(_wire({"type": "room_mode_changed", "mode": "identity", "mode_seats": null}))
	await _frames(2)
	_check("切回身份局后按钮复位", not bool(lobby._start_btn.disabled))

	# 3) game_started → 大厅生成桌面并注入 NetEngine
	_feed({"type": "game_started", "brawl_mode": false, "mode_text": "身份模式"})
	await _frames(4)
	var table: Node = lobby._current_table
	_check("桌面已创建", table != null and is_instance_valid(table))
	if table == null:
		_fail("桌面未创建，后续自检中止")
		return
	_check("桌面处于联机模式", bool(table.online_mode))
	_check("桌面引擎是 NetEngine", table.engine is NetEngine)

	# 4) 对局状态推入：顶部栏 / 手牌 / 日志 / 响应面板都应有变化
	table.engine.sender = _capture
	_feed({"type": "your_state", "data": _play_state(
			["%s 进入出牌阶段" % "谦", "%s 对 机器人1 使用【肘】" % "谦"],
			{"type": "await_dodge", "target": MY_ID, "attacker": BOT_ID,
					"card": _card(3, "黑桃", 8, "基本", "肘", "肘", 0),
					"remaining_targets": []})})
	await _frames(3)
	_check("回合标题渲染", String(table._turn_label.text).contains("第 3 回合")
			and String(table._turn_label.text).contains("出牌阶段"))
	_check("牌堆/弃牌计数", String(table._deck_label.text).contains("牌堆 55")
			and String(table._deck_label.text).contains("弃牌 12"))
	_check("本人手牌已渲染", table._hand_box.get_child_count() >= 3,
			"实际 %d 张" % table._hand_box.get_child_count())
	_check("日志已写入", _log_dump(table).contains("使用【肘】"),
			"读到 %d 字" % _log_dump(table).length())
	_check("等待响应面板出现", table._response_box.get_child_count() > 0)
	_check("当前玩家不是本人时禁用结束回合", bool(table._end_turn_btn.disabled))

	# 5) 点击「放弃」→ 应发出 respond_dodge，card_id 为 null
	var pressed := _press_button(table._response_box, "放弃")
	_check("响应按钮可点击", pressed)
	_check("已发出响应包", _captured.size() == 1
			and String(_captured[0].get("type", "")) == "respond_dodge"
			and _captured[0].get("card_id") == null)

	# 6) 日志滑动窗口：满 20 条后仍要认出新增行
	table._prev_log_lines = ["a", "b", "c"]
	_check("滑动窗口新行识别", table._log_overlap(["b", "c", "d"]) == 2)
	_check("全新窗口不误判", table._log_overlap(["x", "y"]) == 0)
	table._prev_log_lines = []
	var long_log: Array = []
	for i in 20:
		long_log.append("第%d条" % i)
	_feed({"type": "your_state", "data": _play_state(long_log)})
	await _frames(2)
	long_log.append("最后一刀")
	_feed({"type": "your_state", "data": _play_state(long_log)})
	await _frames(2)
	_check("窗口满 20 条后仍在更新", _log_dump(table).contains("最后一刀"),
			"读到 %d 字" % _log_dump(table).length())

	# 7) 武器追加效果 / 反间：只有服务器会问，界面要能答
	_feed({"type": "your_state", "data": _play_state(["寒冰剑询问"],
			{"type": "await_weapon_choice", "player": MY_ID, "weapon": "寒冰剑",
					"stage": "pre_damage", "target": BOT_ID})})
	await _frames(2)
	_check("武器追加效果面板", table._response_box.get_child_count() > 0)
	_captured.clear()
	if _press_button(table._response_box, "发动"):
		_check("武器选择已发包", _captured.size() == 1
				and String(_captured[0].get("type", "")) == "respond_weapon_choice"
				and bool(_captured[0].get("accept", false)))
	else:
		_fail("武器追加效果面板缺少「发动」按钮")

	_feed({"type": "your_state", "data": _play_state(["反间询问"],
			{"type": "await_fanjian", "source": BOT_ID, "target": MY_ID})})
	await _frames(2)
	_captured.clear()
	if _press_button(table._response_box, "红桃"):
		_check("反间猜花色已发包", _captured.size() == 1
				and String(_captured[0].get("suit", "")) == "红桃")
	else:
		_fail("反间面板缺少「红桃」按钮")

	# 8) 失败提示与超时托管：必须写在界面上，不能静默
	_feed({"type": "action_result", "data": {"success": false, "message": "这个不能对你自己用"}})
	await _frames(2)
	_check("操作失败已内联提示",
			table._toast_label != null and is_instance_valid(table._toast_label)
			and String(table._toast_label.text).contains("不能对你自己用"))
	_feed({"type": "player_timeout_act", "player_id": MY_ID, "name": "谦"})
	await _frames(2)
	_check("超时托管已提示", String(table._toast_label.text).contains("自动代为操作"))

	# 9) 断线：房间凭证要留着，状态行要说话，重连计时器真的跑起来
	Net._set_connected(false, "自检：连接中断")
	await _frames(2)
	_check("断线后仍可重连", Net.can_reconnect())
	_check("状态行提示断线", String(table._status_label.text).contains("已断开服务器"))
	_check("断线后自动重连计时器已启动", lobby._reconnect_timer != null
			and not lobby._reconnect_timer.is_stopped())
	lobby._stop_reconnect()
	## 恢复连接：桌面回调是同步刷新的，这里不隔帧断言，
	## 免得 Net._process 发现「已连接却没有 peer」又把状态复位。
	Net._set_connected(true, "已连接 ws://127.0.0.1:8765")
	_check("恢复连接后状态行复位", not String(table._status_label.text).contains("已断开服务器"))

	# 10) 服务器把房间收回大厅：桌面必须被大厅收走，且不会误显示主菜单
	_feed({"type": "return_to_lobby"})
	await _frames(4)
	_check("桌面已收回", not bool(lobby._table_active) and not is_instance_valid(table))
	_check("大厅仍在房间页", bool(lobby._in_room))

	# 11) 2V2 适配层：服务器下发的队籍要变成 NetEngine 的 teams / team_lords
	_check_team_adapter()

	lobby.queue_free()
	await _frames(3)
	## 合成模式里的「连接」是假的：走一次真正的断开，把 is_connected/peer 归位，
	## 否则后面的实时模式会把它当成已连接、点一下变成断开。
	Net.disconnect_from_server()


# ---------------------------------------------------------------------------
# 实时模式
# ---------------------------------------------------------------------------

## 需要本机先跑着 Python 服务器：python server.py
func _live() -> void:
	var args: Array = OS.get_cmdline_user_args()
	var port := 8765
	var idx := args.find("--port")
	if idx >= 0 and idx + 1 < args.size() and String(args[idx + 1]).is_valid_int():
		port = int(args[idx + 1])

	var packed := load(LOBBY_SCENE) as PackedScene
	if packed == null:
		_fail("联机大厅场景无法加载")
		return
	var lobby: Control = packed.instantiate()
	add_child(lobby)
	Net.message_received.connect(_count_type)
	await _frames(2)

	lobby._host_edit.text = "127.0.0.1"
	lobby._port_edit.text = str(port)
	lobby._name_edit.text = "自检甲"
	lobby._room_name_edit.text = "自检房%d" % (int(Time.get_unix_time_from_system()) % 100000)
	lobby._on_connect_pressed()
	if not await _until(func(): return Net.is_connected, 6000):
		var why := Net.status_text
		if Net.peer != null:
			why += " / state=%d" % Net.peer.get_ready_state()
		_notes.append("跳过实时模式：127.0.0.1:%d 连不上（%s）" % [port, why])
		Net.disconnect_from_server()
		lobby.queue_free()
		return
	_ok("已连上真实服务器")

	lobby._on_create_room()
	if not await _until(func(): return Net.player_id != "", 5000):
		_fail("建房后没拿到玩家身份")
		lobby.queue_free()
		return
	_ok("房间已创建：%s（%s）" % [Net.room_name, Net.player_id])

	# 选将：服务器私发三张牌面 → 弹窗挑一张 → 服务器认账
	if not await _until(func(): return (lobby._offers as Array).size() == 3, 5000):
		_fail("服务器没发够三张武将牌面：%s" % str(lobby._offers))
	else:
		_ok("服务器私发牌面：%s" % str(lobby._offers))
		_press_button(lobby, "选将")
		await _frames(3)
		var draft: Node = lobby._draft
		if draft == null:
			_fail("有牌面却开不了选将窗")
		else:
			var want := String(lobby._offers[0])
			draft.call("_on_card_pressed", want)
			_press_button(draft, "确认选将")
			if not await _until(func(): return String(lobby._my_hero) == want, 5000):
				_fail("选好的 %s 服务器没认账（当前 %s）" % [want, str(lobby._my_hero)])
			else:
				_ok("服务器已记下调到的武将：%s" % want)
		# 牌面之外的武将必须被服务器挡回来
		var stray := ""
		for h in HeroData.hero_names():
			if not (lobby._offers as Array).has(String(h)):
				stray = String(h)
				break
		var errs := int(_type_counts.get("error", 0))
		Net.send({"type": "select_hero", "hero_name": stray})
		if await _until(func(): return int(_type_counts.get("error", 0)) > errs, 4000):
			_ok("牌面外的 %s 被服务器拒绝" % stray)
		else:
			_fail("牌面外的 %s 竟然被接受了" % stray)

	lobby._on_add_bot()
	await _wait(400)
	lobby._on_toggle_ready()
	await _wait(250)
	_check("成员里有机器人", (lobby._members as Dictionary).size() >= 2)
	var bot_hero := ""
	for pid in (lobby._members as Dictionary).keys():
		if String(pid).begins_with("bot_"):
			bot_hero = String((lobby._members[pid] as Dictionary).get("hero", ""))
	_check("机器人入场就带着武将", bot_hero != "", "读到「%s」" % bot_hero)

	# 模式：房主改成 2V2 明牌 → 服务器广播回来 → 大厅按人数把「开始」锁住 → 开局被驳回
	var mode_errs := int(_type_counts.get("error", 0))
	lobby._on_room_mode_picked("team_open")
	if await _until(func(): return String(lobby._room_mode) == "team_open", 5000):
		_ok("房间模式已切到 2V2 明牌（服务器要求 %s 座）" % str(lobby._room_mode_seats))
	else:
		_fail("切 2V2 后大厅没收到服务器确认（新增报错 %d 条：%s）" % [
				int(_type_counts.get("error", 0)) - mode_errs, _last_error])
	_check("座位不足时开始按钮锁住", bool(lobby._start_btn.disabled),
			"当前 %d 座" % (lobby._members as Dictionary).size())
	lobby._on_start_game()
	if await _until(func(): return int(_type_counts.get("error", 0)) > mode_errs, 4000):
		_ok("2 座开 2V2 被服务器驳回：%s" % _last_error)
	else:
		_fail("2 座开 2V2 没有报错，服务器把模式悄悄退化了")
	await _wait(400)
	_check("驳回后不会生成桌面", not bool(lobby._table_active))

	# 补到 4 座：这才是 2V2 真正开局的那一步
	lobby._on_add_bot()
	await _wait(400)
	lobby._on_add_bot()
	await _wait(400)
	_check("补到四个座位", (lobby._members as Dictionary).size() >= 4,
			"当前 %d 座" % (lobby._members as Dictionary).size())
	_check("座位齐了按钮解禁", not bool(lobby._start_btn.disabled))

	lobby._on_start_game()
	if not await _until(func(): return bool(lobby._table_active), 8000):
		_fail("开局后桌面没出现（服务器可能拒绝：人数/准备状态）")
		lobby.queue_free()
		return
	var table: Node = lobby._current_table
	if not await _until(func(): return table._hand_box.get_child_count() > 0, 8000):
		_fail("桌面一直没收到手牌状态（收到报文：%s）" % str(_type_counts))
		for line in _state_dump(table):
			_notes.append(line)
	else:
		_ok("联机桌面已渲染：%s" % String(table._turn_label.text))
		_check("联机模式引擎", table.engine is NetEngine)
		var tnet := table.engine as NetEngine
		## 2V2 的一切判断都建立在队籍上：桌面能不能圈队友、结算页认哪个队赢。
		_check("桌面认下 2V2", bool(tnet.team_mode)
				and bool(tnet.snapshot.get("team_mode", false)))
		_check("队籍同步到四个座位", tnet.teams.size() == 4, "读到 %d 条" % tnet.teams.size())
		_check("每队都记了一名主公", bool(tnet.team_lords.has(0)) and bool(tnet.team_lords.has(1)),
				"读到 %s" % str(tnet.team_lords))
		_check("标题栏带 2V2 明牌标签", String(table._turn_label.text).contains("[2V2 明牌]"),
				"读到「%s」" % String(table._turn_label.text))
		## 明牌档的三样东西全都能直接验：身份一律翻开、主公带着 +1 体力、
		## 前两手一定是两家主公。谜底档的隐藏与随机顺序由离线套件（test_team）覆盖。
		var secret_roles := 0
		for pid in tnet.teams.keys():
			var sp: GameEngine.PlayerState = tnet.players.get(String(pid))
			if sp != null and sp.role != GameEngine.Role.LORD \
					and sp.role != GameEngine.Role.LOYALIST:
				secret_roles += 1
		var lord_hp_ok := true
		for team in tnet.team_lords.keys():
			var lord: GameEngine.PlayerState = tnet.players.get(String(tnet.team_lords[team]))
			if lord == null:
				lord_hp_ok = false
			elif lord.max_hp != int(HeroData.get_hero(lord.hero_name).get("max_hp", 4)) + 1:
				lord_hp_ok = false
		var head_ok := false
		var head := "-"
		if tnet.seat_order.size() >= 2:
			var a: GameEngine.PlayerState = tnet.players.get(String(tnet.seat_order[0]))
			var b: GameEngine.PlayerState = tnet.players.get(String(tnet.seat_order[1]))
			head_ok = a != null and b != null and a.role == GameEngine.Role.LORD \
					and b.role == GameEngine.Role.LORD
			if a != null and b != null:
				head = "%s|%s" % [String(GameEngine.ROLE_NAMES.get(a.role, "?")),
						String(GameEngine.ROLE_NAMES.get(b.role, "?"))]
		_check("明牌档四家身份全部翻开", secret_roles == 0, "有 %d 位认不出身份" % secret_roles)
		_check("明牌档主公体力上限 +1", lord_hp_ok)
		_check("开局先动的是两家主公", head_ok, "前两手身份 %s" % head)
		var my_team := int(tnet.teams.get(Net.player_id, -1))
		var mate := ""
		for pid in tnet.teams.keys():
			if int(tnet.teams[pid]) == my_team and String(pid) != Net.player_id:
				mate = String(pid)
		_check("队友不在可指定目标里", mate != "" and not tnet.foes_of(Net.player_id).has(mate),
				"队友=%s" % mate)
		_check("手牌数与状态一致",
				table._hand_box.get_child_count() == (table.engine.players[Net.player_id]
						as GameEngine.PlayerState).hand_cards.size())
		var mine: GameEngine.PlayerState = (table.engine as NetEngine).players.get(Net.player_id)
		if mine != null and String(lobby._my_hero) != "":
			_check("开局武将就是选中的那张", mine.hero_name == String(lobby._my_hero),
					"桌上 %s / 选了 %s" % [mine.hero_name, str(lobby._my_hero)])

	# 结束回合。服务器可能直接把回合交给机器人，也可能先把我推进弃牌阶段，
	# 两条路都算「服务器接受并推进」，弃牌阶段就顺手把弃牌按钮点一遍。
	var eng := table.engine as NetEngine
	var seen_turn := int(eng.turn_number)
	var states_before := int(_type_counts.get("your_state", 0))
	eng.end_turn(Net.player_id)
	var synced := func() -> bool:
		return int(_type_counts.get("your_state", 0)) > states_before
	if not await _until(synced, 8000):
		_fail("结束回合后服务器没有回送任何状态")
	else:
		_ok("结束回合已被服务器接受，状态已回送")

	var still_me := func() -> bool:
		return eng.turn_phase == GameEngine.TurnPhase.DISCARD \
				and eng.current_player_id == Net.player_id
	if await _until(still_me, 500):
		_check("弃牌阶段提示已出现", table._response_box.get_child_count() > 0)
		var clicks := 0
		var left := 0
		while clicks < 8:
			## apply_state 每次都重建 players，旧引用不会随状态更新，必须重新取。
			var my: GameEngine.PlayerState = eng.players[Net.player_id]
			if my == null:
				break
			left = my.hand_cards.size()
			if left <= my.hand_limit():
				break
			table.selected_card_id = int(my.hand_cards[0].get("card_id", -1))
			_press_button(table._response_box, "弃置选中的牌")
			await _wait(350)
			clicks += 1
		var me_now: GameEngine.PlayerState = eng.players[Net.player_id]
		_ok("弃了 %d 轮，手上剩 %d 张（上限 %d）" % [
				clicks, left if me_now == null else me_now.hand_cards.size(),
				4 if me_now == null else me_now.hand_limit()])

	var moved := func() -> bool:
		return eng.current_player_id != "" \
				and (eng.turn_number != seen_turn or eng.current_player_id != Net.player_id)
	## 人机每步都有刻意留下的延迟，一个机器人回合走下来加上求桃链可能很久，
	## 12 秒在实时模式下会偶发不够用，这里放宽到 25 秒。
	if not await _until(moved, 25000):
		_fail("回合没能推进给别人（第 %d 回合 / %s / %s）" % [
				eng.turn_number, eng.current_player_id,
				GameEngine.TurnPhase.keys()[eng.turn_phase]])
	else:
		_ok("回合已推进：第 %d 回合 · %s" % [eng.turn_number, eng.current_player_id])

	var logins := (table.engine as NetEngine).game_log.size()
	if logins > 0:
		_ok("日志同步 %d 条" % logins)
	else:
		_fail("服务器没同步任何日志")

	## 公屏与暂停都是「客户端发一句、服务器替全房转一句」的通路：
	## 单元测试里用假连接只能验到协议，真连一趟才知道字段名没写错。
	var chat_before := int(_type_counts.get("chat", 0))
	table.call("_on_chat_submitted", "自检发一句话")
	if await _until(func(): return int(_type_counts.get("chat", 0)) > chat_before, 4000):
		var board := String(table._chat_view.get_parsed_text())
		_check("公屏写上了自己那句话", board.contains("自检发一句话"), "读到「%s」" % board)
	else:
		_fail("发出的聊天没被服务器转回来")

	## 这房只有自检甲一个真人，他一点就该立刻挂起，不用等谁的票。
	table.call("_on_pause_pressed")
	if await _until(func(): return bool(table._pause_state.get("paused", false)), 4000):
		_ok("单人房的暂停当场生效")
	else:
		_fail("点了暂停，服务器没挂起牌局：%s" % str(table._pause_state))
	table.call("_on_pause_pressed")
	if await _until(func(): return not bool(table._pause_state.get("paused", false)), 4000):
		_ok("再点一次就恢复了")
	else:
		_fail("点了继续，服务器还停在暂停里：%s" % str(table._pause_state))

	_notes.append("实时模式收到报文：%s" % str(_type_counts))

	Net.message_received.disconnect(_count_type)
	Net.disconnect_from_server()
	await _frames(10)
	lobby.queue_free()
	await _frames(3)


# ---------------------------------------------------------------------------
# 小工具
# ---------------------------------------------------------------------------

## 模拟 Net._drain 收到一条服务器消息：先记身份，再广播给界面。
func _feed(msg: Dictionary) -> void:
	Net._track_identity(msg)
	Net.message_received.emit(msg)


func _capture(data: Dictionary) -> void:
	_captured.append(data)


## 统计实时模式收到的报文类型，失败时能一眼看出服务器根本没推状态。
func _count_type(msg: Dictionary) -> void:
	var t := String(msg.get("type", ""))
	_type_counts[t] = int(_type_counts.get(t, 0)) + 1
	if t == "error":
		_last_error = String(msg.get("message", ""))


## 在容器（含嵌套一层）里找文字完全匹配的按钮并模拟点击。
func _press_button(root: Node, text: String) -> bool:
	for child in root.get_children():
		var btn := child as Button
		if btn != null and btn.text == text and not btn.disabled:
			btn.pressed.emit()
			return true
		if _press_button(child, text):
			return true
	return false


## 过一遍 JSON，让合成报文和真实网络长一样：数字是 float，缺字段是 null。
## 只看 GDScript 字面量的话，TYPE_INT 那一类判断在自检里会假绿。
func _wire(msg: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(msg))


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


## 等真实时间过完（无头模式帧率不限，不能用帧数当秒表）
func _wait(msec: int) -> void:
	var deadline := Time.get_ticks_msec() + msec
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


## 轮询等待条件成立，最多等 max_msec 毫秒。
## 无头模式不会按 60FPS 跑，用帧数计时会瞬间超时，所以这里按真实时间等。
func _until(cond: Callable, max_msec: int) -> bool:
	var deadline := Time.get_ticks_msec() + max_msec
	while Time.get_ticks_msec() < deadline:
		if bool(cond.call()):
			return true
		await get_tree().process_frame
	return bool(cond.call())


## 2V2 联机适配自检：不借桌面的 UI，直接喂一份 Python 形状的四座状态给 NetEngine。
## 这里盯的是三件事：队籍有没有落进 teams、team_lords 的键有没有从字符串转回整数、
## 终局那句「蓝队 获胜！红队 主公 X 阵亡」能不能被认成蓝队赢。
func _check_team_adapter() -> void:
	var eng := NetEngine.new()
	eng.setup(_capture, MY_ID)
	eng.apply_state(_team_state(false))
	_check("适配层认下 2V2", bool(eng.team_mode))
	_check("适配层认下明牌档", bool(eng.team_open) and bool(eng.snapshot.get("team_open", false)))
	_check("队籍落到四个座位", eng.teams.size() == 4, "读到 %d 条" % eng.teams.size())
	_check("队号键已是整数", bool(eng.team_lords.has(0)) and bool(eng.team_lords.has(1)),
			"键=%s" % str(eng.team_lords.keys()))
	var foes := eng.foes_of(MY_ID)
	_check("可指定目标只剩对面两位", foes.size() == 2 and not foes.has("p2"),
			"读到 %s" % str(foes))
	_check("快照带上模式与主公", bool(eng.snapshot.get("team_mode", false))
			and ((eng.snapshot.get("team_lords", {}) as Dictionary).size() == 2))
	var infos: Array = eng.snapshot.get("players", []) as Array
	var tagged := 0
	for info in infos:
		if typeof(info) == TYPE_DICTIONARY and (info as Dictionary).has("team"):
			tagged += 1
	_check("每个座位快照都有队籍", tagged == infos.size(), "%d/%d" % [tagged, infos.size()])

	eng.apply_state(_team_state(true))
	_check("结算认下获胜队", String(eng.snapshot.get("winner_team", "")) == "蓝队",
			"读到「%s」" % String(eng.snapshot.get("winner_team", "")))

	## 「打进绝境」由宿主算好、全桌共用一个布尔：
	## 谜底档里别人的 role 是 ??，客户端这一侧既凑不出战友名单也数不清谁还活着。
	var alone := _team_state(false)
	alone["last_stand"] = true
	eng.apply_state(alone)
	_check("绝境标记随状态包到达", bool(eng.snapshot.get("last_stand", false)))
	_check("镜像直接认宿主的绝境", eng.last_stand_now())
	_check("换个座位看的也是同一个答案",
			bool((eng.get_game_state("p2") as Dictionary).get("last_stand", false)))
	alone["last_stand"] = false
	eng.apply_state(alone)
	_check("宿主收回绝境后镜像跟着回落", not eng.last_stand_now())


## 四个座位：0/2 同队（红），1/3 同队（蓝），每队一名主公。
func _team_state(finished: bool) -> Dictionary:
	var seats := [[MY_ID, "谦", 0, "主公"], [BOT_ID, "机器人1", 1, "主公"],
			["p2", "小明", 0, "忠臣"], ["p3", "小红", 1, "忠臣"]]
	var players: Array = []
	for s in seats:
		var dead := finished and int(s[2]) == 0
		players.append({
			"player_id": String(s[0]), "name": String(s[1]),
			"team": int(s[2]), "role": String(s[3]),
			"hero": {"name": "刘备", "hp": 4, "max_hp": 4, "kingdom": "蜀",
					"skills": [{"name": "仁德", "description": "…"}], "gender": "男"},
			"hp": 0 if dead else (5 if String(s[3]) == "主公" else 4),
			"max_hp": 5 if String(s[3]) == "主公" else 4,
			"hand_count": 2, "equipment": {}, "judge_area": [],
			"is_alive": not dead, "is_dying": false,
		})
	return {
		"phase": "finished" if finished else "playing",
		"turn_phase": "出牌阶段",
		"turn_number": 6,
		"current_player_id": "" if finished else BOT_ID,
		"brawl_mode": false,
		"team_mode": true,
		"team_open": true,
		# Python 把 {0: "p1"} 序列化后键就是字符串 "0"
		"team_lords": {"0": MY_ID, "1": BOT_ID},
		"deck_count": 40,
		"discard_count": 8,
		"game_log": (["=== 蓝队 获胜！红队 主公 谦 阵亡 ==="] if finished
				else ["第 6 回合开始"]),
		"pending_action": null,
		"players": players,
		"stats": {},
	}


func _lobby_state() -> Dictionary:
	return {
		"phase": "waiting",
		"turn_phase": null,
		"turn_number": 0,
		"current_player_id": "",
		"brawl_mode": false,
		"deck_count": 108,
		"discard_count": 0,
		"game_log": [],
		"pending_action": null,
		"players": [
			{"player_id": MY_ID, "name": "谦", "hero": null, "hp": 4, "max_hp": 4,
					"hand_count": 0, "equipment": {}, "is_alive": true,
					"is_dying": false, "role": null, "is_ready": true},
			{"player_id": BOT_ID, "name": "机器人1", "hero": null, "hp": 4, "max_hp": 4,
					"hand_count": 0, "equipment": {}, "is_alive": true,
					"is_dying": false, "role": null, "is_ready": true},
		],
		"stats": {},
	}


func _play_state(logs: Array, pending: Dictionary = {}) -> Dictionary:
	return {
		"phase": "playing",
		"turn_phase": "出牌阶段",
		"turn_number": 3,
		"current_player_id": BOT_ID,
		"brawl_mode": false,
		"deck_count": 55,
		"discard_count": 12,
		"game_log": logs,
		"pending_action": pending,
		"players": [
			{"player_id": MY_ID, "name": "谦", "hp": 3, "max_hp": 4,
					"hero": {"name": "刘备", "hp": 4, "max_hp": 4, "kingdom": "蜀",
							"skills": [{"name": "仁德", "description": "…"}], "gender": "男"},
					"hand_count": 3,
					"equipment": {"weapon": _card(90, "黑桃", 5, "装备", "武器", "青龙偃月刀", 6),
							"armor": null, "horse_plus": null, "horse_minus": null},
					"is_alive": true, "is_dying": false, "role": "主公",
					"attack_used": 1,
					"hand_cards": [
						_card(3, "黑桃", 8, "基本", "肘", "肘", 0),
						_card(30, "红桃", 2, "基本", "闪", "闪", 0),
						_card(31, "方块", 9, "基本", "闪", "闪", 0),
					]},
			{"player_id": BOT_ID, "name": "机器人1", "hp": 4, "max_hp": 4,
					"hero": {"name": "张辽", "hp": 4, "max_hp": 4, "kingdom": "魏",
							"skills": [], "gender": "男"},
					"hand_count": 2,
					"equipment": {"weapon": null, "armor": null,
							"horse_plus": null, "horse_minus": null},
					"is_alive": true, "is_dying": false},
		],
		"stats": {},
	}


func _card(id: int, suit: String, number: int, ctype: String,
		kind: String, cname: String, range_: int) -> Dictionary:
	return {"card_id": id, "suit": suit, "suit_color": "red" if suit == "红桃" else "black",
			"number": number, "card_type": ctype, "kind": kind, "name": cname,
			"attack_range": range_}


func _check(what: String, ok: bool, detail := "") -> void:
	if ok:
		_oks += 1
	elif detail == "":
		_fails.append(what)
	else:
		_fails.append("%s（%s）" % [what, detail])


## 无头模式下 RichTextLabel 的 get_text() 可能还是空的，两种读法都试一遍。
func _log_dump(table: Node) -> String:
	var view := table._log_view as RichTextLabel
	var text := view.get_text()
	if text == "":
		text = view.get_parsed_text()
	return text


## 手牌画不出来时把服务器原始状态摊开，免得再另开抓包脚本。
func _state_dump(table: Node) -> Array[String]:
	var out: Array[String] = []
	var net := table.engine as NetEngine
	if net == null:
		return ["桌面 engine 不是 NetEngine"]
	out.append("player_id：桌面=%s / Net=%s" % [String(table.player_id), Net.player_id])
	out.append("raw_state keys=%s" % str(net.raw_state.keys()))
	out.append("snapshot 座位数=%d" % (net.snapshot.get("players", []) as Array).size())
	for entry in net.raw_state.get("players", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var info: Dictionary = entry
		var hand: Variant = info.get("hand_cards")
		var n := (hand as Array).size() if typeof(hand) == TYPE_ARRAY else -1
		out.append("座位 %s：hand_cards 类型=%d 张数=%d hand_count=%s" % [
				String(info.get("player_id")), typeof(hand), n,
				str(info.get("hand_count"))])
	return out


func _ok(what: String) -> void:
	_oks += 1
	_notes.append(what)


func _fail(what: String) -> void:
	_fails.append(what)
