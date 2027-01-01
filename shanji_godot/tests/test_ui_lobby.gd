extends SceneTree
## 联机大厅选将自检（无头运行，不连真服务器）。
##
## 覆盖：服务器私发牌面落到 _offers、选将弹窗三张牌、确认后收起并发包、
##       重抽两次（请求先出去、次数等服务器回包才落地）、
##       player_hero_changed 回填已选、回大厅作废旧选择、没有牌面时按钮锁死、
##       房间列表的「可加入 / 对局中 · 可观战 / 座位满了」与观战入口、
##       对局中进来直接挂只读桌面（含 Net 缓存补的第一屏）与接管回座位、
##       模式的人数闸门（身份局不满 4 座按住开始，服务器发的下限和钉死座位数各说各话）、
##       背景与主菜单同一档位（白天 / 夜晚两张照片，压暗各按各的）。
##
## 这里一律用 root.get_node("Net") 和 .call() 取接口，不在编译期静态引用
## HeroDraft/GameTheme 这些 class_name：--script 启动时 autoload 还没注册，
## 静态引用会让本脚本连编译都过不去。
##
## 运行：godot --headless --path . --script res://tests/test_ui_lobby.gd

const LOBBY_SCENE := "res://scenes/ui/online_lobby.tscn"

var _fails: Array[String] = []


func _eq(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])


func _init() -> void:
	await process_frame
	var net := root.get_node_or_null("Net")
	if net == null:
		print("==== ui lobby: 1 failure (autoload Net 不在树上) ====")
		quit(1)
		return
	var packed := load(LOBBY_SCENE) as PackedScene
	if packed == null:
		print("==== ui lobby: 1 failure (场景无法加载) ====")
		quit(1)
		return
	var lobby := packed.instantiate()
	root.add_child(lobby)
	await process_frame

	var audio := root.get_node("Sfx")
	audio.call("stop_all")
	audio.set("_next", 0)
	audio.call("play", "keypress")
	lobby.call("_on_net_message", {"type":"error", "message":"操作失败"})
	_eq("联机报错替换按键音", audio.get("_players")[0].stream, audio.get("_streams")["error"])
	_eq("报错不叠加第二路声音", audio.get("_next"), 1)
	var nickname := lobby.find_child("OnlineNickname", true, false) as Label
	var saved_name := str(root.get_node("Profile").get("player_name"))
	_eq("联机昵称来自个人档案", lobby.call("_my_name"), saved_name)
	_eq("联机昵称只读", nickname != null and nickname.text == saved_name, true)
	net.set("player_id", "me")
	net.set("host_id", "me")
	net.set("is_host", true)
	net.set("room_name", "自检房")

	_check_room_entry(lobby)
	await _check_background(lobby)
	await _check_pick_flow(lobby, net)
	await _check_reroll(lobby, net)
	await _check_cancel_and_reset(lobby)
	_check_without_offers(lobby)
	_check_room_list(lobby)
	await _check_spectate_mount(lobby, net)
	_check_kick_rows(lobby, net)
	_check_prompt_limit(lobby, net)
	_check_mode_gate(lobby, net)
	_check_home_button(lobby)

	print("==== ui lobby: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


## 进房报文带着三张牌面：认不出的名字不能摆成一张空牌。
## 联机大厅页头右上角的返回大厅按钮：只负责断开联机并发信号，由主菜单接住回主页。
func _check_home_button(lobby: Node) -> void:
	var home := lobby.find_child("OnlineHome", true, false) as Button
	_eq("联机大厅有返回大厅按钮", home != null, true)
	_eq("联机大厅返回大厅按钮有提示", home != null and home.tooltip_text == "返回大厅", true)
	_eq("联机大厅返回大厅按钮是圆角方形", home != null and home.size.x >= 34.0
			and absf(home.size.x - home.size.y) < 1.0, true)
	var hits := [0]
	lobby.connect("home_requested", func(): hits[0] += 1)
	if home != null:
		home.pressed.emit()
	_eq("联机大厅返回大厅按钮发出 home_requested", hits[0], 1)


func _check_room_entry(lobby: Node) -> void:
	lobby.call("_on_net_message", {
		"type": "room_created",
		"player_id": "me", "room_id": "r1", "room_name": "自检房",
		"host_id": "me", "is_host": true, "token": "tk",
		"hero_choices": ["关羽", "赵云", "吕蒙", "不存在的武将"],
	})
	_eq("进入房间", bool(lobby.get("_in_room")), true)
	var offers: Array = lobby.get("_offers")
	_eq("牌面张数", offers.size(), 3)
	_eq("挑牌按钮可点", bool((lobby.get("_hero_btn") as Button).disabled), false)
	_eq("还没选将", (lobby.get("_hero_caption") as Label).text.contains("未选将"), true)


## 大厅背景和主菜单同一张图：一层背景 + 一层压暗，不再分白天/夜晚，也不用 Panorama 横扫。
func _check_background(lobby: Node) -> void:
	var bg := lobby.get_node_or_null("LobbyBg") as TextureRect
	var dim := lobby.get_node_or_null("LobbyBgDim") as ColorRect
	if bg == null or dim == null:
		_fails.append("大厅没有摆出 LobbyBg / LobbyBgDim 两层")
		return
	_eq("背景照片进来了", bg.texture != null, true)
	_eq("照片铺满不拉伸", bg.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_COVERED, true)
	_eq("照片不吃点击", bg.mouse_filter == Control.MOUSE_FILTER_IGNORE, true)
	_eq("不再有白天那层", lobby.get_node_or_null("LobbyBgDay"), null)
	_eq("压暗层够重", dim.color.a >= 0.6, true)
	var floats := lobby.get_node_or_null("LobbyBgBlocks")
	if floats == null:
		_fails.append("大厅没有摆出悬浮石碑层 LobbyBgBlocks")
	else:
		_eq("大厅悬浮石碑都加载进来了", int(floats.call("block_count")), 6)
		_eq("大厅悬浮石碑层在压暗层下面", floats.get_index() < dim.get_index(), true)


## 弹窗 → 点一张 → 确认：面板收起，选择发出去，服务器回执再回填界面。
func _check_pick_flow(lobby: Node, net: Node) -> void:
	lobby.call("_on_pick_hero")
	await process_frame
	var draft: Node = lobby.get("_draft")
	if draft == null:
		_fails.append("点选将没有弹出牌面")
		return
	var overlay := draft.get("_overlay") as Control
	if overlay == null:
		_fails.append("选将弹窗没有遮罩")
		return
	_eq("遮罩挡住下层", overlay.mouse_filter == Control.MOUSE_FILTER_STOP, true)
	_eq("牌面摆了三张", (draft.get("_cards_box") as Control).get_child_count(), 3)
	_eq("未选时确认键不可点", bool((draft.get("_confirm") as Button).disabled), true)

	var want := String((draft.call("hero_choices") as Array)[0])
	draft.call("_on_card_pressed", want)
	_eq("选中后确认键可点", bool((draft.get("_confirm") as Button).disabled), false)
	draft.call("_on_confirm")
	await process_frame

	_eq("确认后面板收起", lobby.get("_draft"), null)
	## 没连服务器时 Net.send 会失败，状态文本正好证明大厅确实尝试发过包。
	_eq("确认后发出 select_hero", String(net.get("status_text")).contains("发送失败"), true)
	net.set("status_text", "")

	lobby.call("_on_net_message", {
		"type": "player_hero_changed", "player_id": "me", "hero_name": want,
	})
	_eq("回填已选武将", String(lobby.get("_my_hero")), want)
	_eq("面板写出已选", (lobby.get("_hero_caption") as Label).text.contains(want), true)


## 重抽：面板只报「我要换一批」，次数由服务器记账。
## 回包之前面板上的数字不能动；新三张到手就地下发，用完之后按钮锁死不再发包。
func _check_reroll(lobby: Node, net: Node) -> void:
	lobby.call("_on_pick_hero")
	await process_frame
	var draft: Node = lobby.get("_draft")
	if draft == null:
		_fails.append("重抽检查：选将面板没弹开")
		return
	var reroll := draft.find_child("DraftReroll", true, false) as Button
	if reroll == null:
		_fails.append("选将面板没有重抽按钮")
		return
	## 进房那条报文没带 rerolls_left，客户端按上限兜底（2，与 HeroDraft.REROLLS_MAX 一致）。
	_eq("没带次数按满额算", int(draft.get("rerolls_left")), 2)
	_eq("重抽按钮可点", bool(reroll.disabled), false)
	_eq("按钮写着剩两次", reroll.text.contains("剩 2 次"), true)

	net.set("status_text", "")
	draft.call("_on_reroll")
	_eq("点重抽发出 reroll_hero", String(net.get("status_text")).contains("发送失败"), true)
	_eq("回包前次数不落账", int(draft.get("rerolls_left")), 2)

	lobby.call("_on_net_message", {
		"type": "hero_choices", "choices": ["张飞", "周瑜", "陆逊"], "rerolls_left": 1,
	})
	_eq("重抽后面板还开着", lobby.get("_draft") == draft, true)
	var fresh: Array = draft.call("hero_choices")
	_eq("就地换成新的三张", str(fresh) == str(["张飞", "周瑜", "陆逊"]), true)
	_eq("牌面同步到 _offers", str(lobby.get("_offers")) == str(["张飞", "周瑜", "陆逊"]), true)
	_eq("次数按服务器说的算", int(draft.get("rerolls_left")), 1)
	_eq("大厅记下剩余次数", int(lobby.get("_hero_rerolls")), 1)
	_eq("按钮跟着改口", reroll.text.contains("剩 1 次"), true)

	## 服务器给的数字也要夹住：报个 9 不能变成九次。
	lobby.call("_on_net_message", {
		"type": "hero_choices", "choices": ["关羽", "赵云", "吕蒙"], "rerolls_left": 9,
	})
	_eq("次数夹在上限内", int(draft.get("rerolls_left")), 2)

	lobby.call("_on_net_message", {
		"type": "hero_choices", "choices": ["张飞", "周瑜", "陆逊"], "rerolls_left": 0,
	})
	_eq("用完时按钮锁死", bool(reroll.disabled), true)
	_eq("用完时改文案", reroll.text.contains("用完"), true)
	net.set("status_text", "")
	draft.call("_on_reroll")
	_eq("用完后再点不发包", String(net.get("status_text")), "")

	lobby.call("_close_draft")


## 换一批牌面（一局打完回大厅）：旧作废、弹窗收起，点返回也要能收掉。
func _check_cancel_and_reset(lobby: Node) -> void:
	lobby.call("_on_net_message", {
		"type": "hero_choices", "choices": ["张飞", "周瑜", "陆逊"],
	})
	_eq("新牌面换掉了旧的", String(lobby.get("_my_hero")), "")
	_eq("牌面重新数三张", (lobby.get("_offers") as Array).size(), 3)

	lobby.call("_on_pick_hero")
	await process_frame
	var draft: Node = lobby.get("_draft")
	if draft == null:
		_fails.append("回大厅后点不开选将面板")
		return
	var cancel := draft.find_child("DraftCancel", true, false) as Button
	if cancel == null:
		_fails.append("选将面板没有返回按钮")
		return
	draft.call("_on_cancel")
	await process_frame
	_eq("返回键收起面板", lobby.get("_draft"), null)

	lobby.set("_my_hero", "张飞")
	lobby.call("_end_table")
	_eq("桌面收回时作废选择", String(lobby.get("_my_hero")), "")


## 牌面还没发下来（或服务器发了别的东西）时不许开窗，也不能留个能点的按钮。
func _check_without_offers(lobby: Node) -> void:
	lobby.call("_on_net_message", {"type": "hero_choices", "choices": {"不是": "数组"}})
	_eq("畸形牌面当成没有", (lobby.get("_offers") as Array).size(), 0)
	_eq("挑牌按钮锁死", bool((lobby.get("_hero_btn") as Button).disabled), true)
	_eq("提示牌面未到", (lobby.get("_hero_caption") as Label).text.contains("还没"), true)
	lobby.call("_on_pick_hero")
	_eq("没有牌面不开窗", lobby.get("_draft"), null)


## 房间列表那一列：能不能进、能不能看，都得写在行上。
## 对局中的房间点「加入」其实是被领去看台，所以按钮要改口叫「观战」，
## 而满座又没开打的那种——点了也只会被服务器驳回——直接摆成点不动的。
func _check_room_list(lobby: Node) -> void:
	lobby.call("_fill_rooms", {"rooms": [
		{"room_name": "等人房", "mode": "identity", "seats": 3, "seat_cap": 8,
				"joinable": true, "watchable": false, "spectators": 0,
				"status": "可加入", "in_game": false, "takeover": []},
		{"room_name": "开打房", "mode": "identity", "seats": 5, "seat_cap": 8,
				"joinable": false, "watchable": true, "spectators": 2,
				"status": "对局中 · 可观战", "in_game": true, "takeover": ["b1"]},
		{"room_name": "满座房", "mode": "team_open", "seats": 4, "seat_cap": 4,
				"joinable": false, "watchable": false, "spectators": 0,
				"status": "座位满了", "in_game": false, "takeover": []},
		{"room_name": "私人房", "mode": "identity", "seats": 2, "seat_cap": 8,
				"joinable": true, "watchable": false, "spectators": 0,
				"status": "可加入", "in_game": false, "takeover": [],
				"locked": true, "public": false},
	]})
	var list := lobby.get("_room_list") as ItemList
	_eq("四间房都列出来", list.item_count, 4)
	_eq("等人房点得动", list.is_item_disabled(0), false)
	_eq("对局中的房也点得动（进去当观众）", list.is_item_disabled(1), false)
	_eq("满座又没开打的点不动", list.is_item_disabled(2), true)
	var row1 := list.get_item_text(1)
	_eq("行上写着状态", row1.contains("对局中 · 可观战"), true)
	_eq("行上写着座位数", row1.contains("5/8"), true)
	_eq("有人在看的要把人数报出来", row1.contains("观战 2"), true)
	_eq("没人看就别挂个「观战 0」", list.get_item_text(0).contains("观战"), false)
	_eq("私人房名字前戳个锁", list.get_item_text(3).begins_with("🔒"), true)
	_eq("公开房没有锁", list.get_item_text(0).begins_with("🔒"), false)
	_eq("锁房能被认出来", lobby.call("_room_is_locked", "私人房"), true)
	_eq("公开房不被当成锁房", lobby.call("_room_is_locked", "等人房"), false)

	var btn := lobby.get("_join_btn") as Button
	list.select(0)
	lobby.call("_update_join_btn")
	_eq("还差人的房间叫「加入房间」", btn.text, "加入房间")
	list.select(1)
	lobby.call("_update_join_btn")
	_eq("对局中的房间改口叫「观战」", btn.text, "观战")
	_eq("顺便说清进去是看不是坐", btn.tooltip_text.contains("接管"), true)
	list.select(3)
	lobby.call("_update_join_btn")
	_eq("锁房按钮提醒要密码", btn.text.contains("需密码"), true)
	_eq("锁房 tooltip 说清要报密码", btn.tooltip_text.contains("密码"), true)


## 对局中进来当观众：大厅不开准备页，直接挂一张只读桌面。
## 桌面是延迟挂树的，第一屏全靠 Net 缓存的那份共享状态——少了这一步，
## 观众进来会先看见一张空桌。
func _check_spectate_mount(lobby: Node, net: Node) -> void:
	## 前面几步把大厅留在了「已进房」的状态；看客是全新的一张观战席，
	## 先把房间页清干净，才看得出观战这条路确实没走进去。
	lobby.set("_in_room", false)
	lobby.set("_my_ready", false)
	lobby.set("_my_hero", "")
	net.set("player_id", "spec_1")
	net.set("is_spectating", true)
	net.set("last_game_state", _shared_state())
	lobby.call("_on_net_message", {
		"type": "room_joined", "spectating": true, "player_id": "spec_1",
		"room_id": "r1", "room_name": "开打房", "host_id": "a1", "is_host": false,
		"token": "", "mode": "identity", "mode_text": "身份模式", "takeover": ["a2"],
	})
	_eq("直接开桌", bool(lobby.get("_table_active")), true)
	_eq("看客不进准备页", bool(lobby.get("_in_room")), false)
	await process_frame
	await process_frame

	var table := lobby.get("_current_table") as Control
	if table == null:
		_fails.append("观战桌面没挂上来")
		return
	_eq("桌面是观战态", bool(table.get("spectating")), true)
	_eq("本人编号是观战席", String(table.get("player_id")), "spec_1")
	## NetEngine 是 RefCounted 不是 Node，这里只能按 Variant 接住再动态调方法。
	var eng = table.get("engine")
	var st: Dictionary = eng.call("get_game_state", "spec_1")
	_eq("三个座位都画出来", (st.get("players") as Array).size(), 3)
	_eq("观战条露出来", bool((table.get("_spectate_bar") as Control).visible), true)
	_eq("条上报观看人数", (table.get("_spectate_label") as Label).text, "观战中 · 2 人观看")
	_eq("只有托管那把椅子给接管入口",
			(table.get("_takeover_box") as Control).get_child_count(), 1)
	_eq("接管按钮点名是谁的位子",
			((table.get("_takeover_box") as Control).get_child(0) as Button).text,
			"接管 · 乙")
	_eq("退出键写成退出观战", (table.get("_back_btn") as Button).text, "退出观战")
	_eq("观战时结束回合收起", bool((table.get("_end_turn_btn") as Button).visible), false)

	## 接管成功：真实顺序是 Net 先跟着报文把身份换好，再把同一条消息分发给
	## 大厅和桌面 —— 两边都挂在 Net.message_received 上，这里照样手动走一遍。
	var took := {"type": "took_over", "player_id": "a2", "token": "tk",
			"hero_name": "关羽", "room_id": "r1", "room_name": "开打房",
			"host_id": "a1", "is_host": false, "mode": "identity",
			"mode_text": "身份模式", "takeover": []}
	net.call("_track_identity", took)
	lobby.call("_on_net_message", took)
	table.call("_on_net_message", took)
	_eq("接管后不再观战", bool(table.get("spectating")), false)
	_eq("接管后坐到椅子上", String(table.get("player_id")), "a2")
	_eq("接管后观战条收掉", bool((table.get("_spectate_bar") as Control).visible), false)
	_eq("接管后结束回合回来", bool((table.get("_end_turn_btn") as Button).visible), true)
	_eq("Net 那边的编号也换过去了", String(net.get("player_id")), "a2")
	_eq("Net 不再标观战", bool(net.get("is_spectating")), false)
	## 大厅那边只负责把「在房间里」这套状态立起来：
	## 这局打完他要像普通玩家一样留在房间页，而不是被当成看客请出去。
	_eq("大厅认他做了房内人", bool(lobby.get("_in_room")), true)
	_eq("接管后武将跟着座位走", String(lobby.get("_my_hero")), "关羽")

	table.call("_unbind_net")
	table.free()
	net.set("is_spectating", false)
	net.set("last_game_state", {})
	net.set("player_id", "me")


## 座位表上的「踢出」只归房主，而且跟着房主交接一起挪。
## 按钮绑的是行上的座位号（不是第几行），所以这里主要盯两件事：
## 别人那一行有没有按钮、自己那一行没有；交接之后整套跟着换人。
func _check_kick_rows(lobby: Node, net: Node) -> void:
	lobby.set("_table_active", false)
	lobby.set("_in_room", true)
	lobby.set("_members", {})
	net.set("player_id", "me")
	net.set("host_id", "me")
	net.set("is_host", true)
	lobby.call("_on_net_message", {"type": "player_joined", "player_id": "me", "name": "我"})
	lobby.call("_on_net_message", {"type": "player_joined", "player_id": "b1", "name": "乙"})
	lobby.call("_on_net_message", {"type": "player_joined", "player_id": "bot_0",
			"name": "机器人1", "is_bot": true})
	var box: Control = lobby.get("_members_box")
	_eq("三把椅子各占一行", box.get_child_count(), 3)
	_eq("自己那一行不摆踢自己的按钮", _kicks_in(box, 0), 0)
	_eq("别人那一行有踢出", _kicks_in(box, 1), 1)
	_eq("人机那一行也踢得动", _kicks_in(box, 2), 1)

	## 换成乙的屏幕：非房主一行按钮都不该有。
	net.set("player_id", "b1")
	net.set("is_host", false)
	net.set("host_id", "me")
	lobby.call("_on_net_message", {"type": "player_joined", "player_id": "b1", "name": "乙"})
	_eq("非房主的屏幕上没有按钮", _kicks_in(box, 0) + _kicks_in(box, 1) + _kicks_in(box, 2), 0)

	## 房主走掉：交接只写在 player_left 的 host 字段里，走的是真实那条路——
	## Net 先跟着报文把身份换好，再分发给大厅重画座位表。
	var handed := {"type": "player_left", "player_id": "me", "name": "我",
			"host": "b1", "count": 2}
	net.call("_track_identity", handed)
	lobby.call("_on_net_message", handed)
	_eq("交接把乙变成房主", bool(net.get("is_host")), true)
	_eq("座位表少了一行", box.get_child_count(), 2)
	_eq("新房主那一行不摆给自己", _kicks_in(box, 0), 0)
	_eq("新房主看得见人机的踢出口", _kicks_in(box, 1), 1)

	net.set("player_id", "me")
	net.set("is_host", true)
	net.set("host_id", "me")


## 某一行的座位表里，「踢出」按钮有几颗。
func _kicks_in(box: Control, row: int) -> int:
	if box == null or row >= box.get_child_count():
		return -1
	var n := 0
	for w in (box.get_child(row) as Control).get_children():
		if w is Button and String((w as Button).text) == "踢出":
			n += 1
	return n


## 房间页那排「出牌时限」：下拉只归房主，那行说明大家都看得见。
## 盯四件事——服务器给的数不在常用档里要照实摆出来、点档位只发包不抢先落地、
## 广播回来才改数、已经就是这个数时不再重复发包。
func _check_prompt_limit(lobby: Node, net: Node) -> void:
	var opt := lobby.get("_prompt_option") as OptionButton
	var caption := lobby.get("_prompt_caption") as Label
	var row := lobby.get("_prompt_row") as Control
	if opt == null or caption == null or row == null:
		var missing: Array[String] = []
		if row == null:
			missing.append("_prompt_row")
		if opt == null:
			missing.append("_prompt_option")
		if caption == null:
			missing.append("_prompt_caption")
		_fails.append("房间页没建出出牌时限那一排（缺 %s）" % ", ".join(missing))
		return

	## 服务器用启动参数起了 20 秒——不在 [15,30,45,60,90,120] 里。
	net.set("prompt_seconds", 20)
	lobby.call("_refresh_room")
	_eq("在房里就露出这一行", bool(row.visible), true)
	_eq("房主按得动下拉", bool(opt.visible), true)
	_eq("非常用档也补进下拉", _idx_of(opt, 20) >= 0, true)
	_eq("下拉选中的就是 20", opt.get_item_id(opt.selected), 20)
	_eq("说明写的是 20 秒", caption.text.contains("20 秒"), true)

	## 挑 60 秒：只把请求发出去，本机那份数得等服务器点头才改。
	var idx60: int = _idx_of(opt, 60)
	opt.select(idx60)
	net.set("status_text", "")
	lobby.call("_on_prompt_picked", idx60)
	_eq("挑档位会发出 set_prompt_timeout", String(net.get("status_text")).contains("发送失败"), true)
	_eq("广播没回来就不改数", int(net.get("prompt_seconds")), 20)
	_eq("说明也还停在 20 秒", caption.text.contains("20 秒"), true)

	## 真实顺序：Net 先跟着报文把时限换好，大厅再重画。
	var changed := {"type": "prompt_timeout_changed", "seconds": 45, "player_id": "me"}
	net.call("_track_identity", changed)
	lobby.call("_on_net_message", changed)
	_eq("广播把时限换成 45", int(net.get("prompt_seconds")), 45)
	_eq("下拉跟着选到 45", opt.get_item_id(opt.selected), 45)
	_eq("说明也改成 45 秒", caption.text.contains("45 秒"), true)

	## 已经就是 45 了再点一次：不该再发一份包出去。
	net.set("status_text", "")
	lobby.call("_on_prompt_picked", _idx_of(opt, 45))
	_eq("同值再点不再发包", String(net.get("status_text")).contains("发送失败"), false)

	## 换成乙的屏幕：下拉收掉，但那行说明还得告诉他现在是几秒。
	net.set("is_host", false)
	lobby.call("_refresh_page")
	_eq("非房主看不到下拉", bool(opt.visible), false)
	_eq("非房主仍然看得见这一行", bool(row.visible), true)
	_eq("非房主也读得到时长", caption.text.contains("45 秒"), true)
	net.set("is_host", true)
	lobby.call("_refresh_page")
	_eq("换回房主又能改", bool(opt.visible), true)


## 房间页的模式小字与「开始」按钮，按服务器报的座位要求办：
## 身份局四张身份各要一个座位，不满 4 人就按住——以前这里写着「不足 4 人自动转大乱斗」，
## 房主选的模式和实际打起来的不是一回事，所以现在改成摆住不动。
## 钉死的（2V2 恰好 4 座）和只有下限的（身份局 4 座起）说的是两句话，都照服务器给的数念。
func _check_mode_gate(lobby: Node, net: Node) -> void:
	lobby.set("_table_active", false)
	lobby.set("_in_room", true)
	lobby.set("_members", {})
	net.set("player_id", "me")
	net.set("host_id", "me")
	net.set("is_host", true)
	var caption := lobby.get("_room_mode_caption") as Label
	var start := lobby.get("_start_btn") as Button
	if caption == null or start == null:
		var missing: Array[String] = []
		if caption == null:
			missing.append("_room_mode_caption")
		if start == null:
			missing.append("_start_btn")
		_fails.append("房间页没建出模式小字或开始按钮（缺 %s）" % ", ".join(missing))
		return
	lobby.call("_on_net_message", {"type": "player_joined", "player_id": "me", "name": "我"})
	lobby.call("_on_net_message", {"type": "player_joined", "player_id": "b1", "name": "乙"})

	lobby.call("_on_net_message", {"type": "room_mode_changed", "mode": "identity",
			"mode_text": "身份局", "mode_seats": null, "mode_min_seats": 5})
	_eq("身份局下限为 5", int(lobby.get("_room_mode_min")), 5)
	_eq("两座的身份局按不动开始", bool(start.disabled), true)
	_eq("显示两档人数", caption.text.contains("5 或 8"), true)
	lobby.call("_on_net_message", {"type": "player_joined", "player_id": "bot_0",
			"name": "机器人1", "is_bot": true})
	lobby.call("_on_net_message", {"type": "player_joined", "player_id": "bot_1",
			"name": "机器人2", "is_bot": true})
	_eq("四个座位不能开身份局", bool(start.disabled), true)
	_eq("提示改用2V2",caption.text.contains("2V2"),true)

	## 2V2 是钉死的：多摆一个座位也开不了，那句话得说成「多了」。
	lobby.call("_on_net_message", {"type": "player_joined", "player_id": "bot_2",
			"name": "机器人3", "is_bot": true})
	_eq("五个座位可开身份局",bool(start.disabled),false)
	lobby.call("_on_net_message", {"type": "room_mode_changed", "mode": "team_open",
			"mode_text": "2V2 明牌", "mode_seats": 4, "mode_min_seats": 4})
	_eq("五个座位的 2V2 按不动", bool(start.disabled), true)
	_eq("钉死的档多了人要说多了", caption.text.contains("多了 1 个"), true)

	## 大乱斗只有 2 座的下限，坐 5 个照样开得了。
	lobby.call("_on_net_message", {"type": "room_mode_changed", "mode": "brawl",
			"mode_text": "大乱斗", "mode_seats": null, "mode_min_seats": 2})
	_eq("大乱斗按下限放行", bool(start.disabled), false)
	_eq("大乱斗的小字报座位数", caption.text.contains("大乱斗 · 5 个座位"), true)

	## 老服务器不发 mode_min_seats：读成没有下限，按不住按钮这件事归服务器驳回，
	## 客户端不替它多拦一道（不然旧的房主连两开的大乱斗都按不动了）。
	lobby.call("_on_net_message", {"type": "room_mode_changed", "mode": "brawl",
			"mode_text": "大乱斗", "mode_seats": null})
	_eq("老服务器没发下限就读成不限", int(lobby.get("_room_mode_min")), 0)
	_eq("这种情况下按钮照旧能按", bool(start.disabled), false)

	lobby.set("_members", {})


## 这一版 OptionButton 没有 get_index_from_id，自检里也自己扫一遍。
func _idx_of(opt: OptionButton, secs: int) -> int:
	for i in opt.get_item_count():
		if int(opt.get_item_id(i)) == secs:
			return i
	return -1


## 服务器发给观战席的共享包：没有人是他的「本人」，谁都没有 hand_cards。
func _shared_state() -> Dictionary:
	return {
		"phase": "playing",
		"turn_phase": "出牌阶段",
		"turn_number": 5,
		"current_player_id": "a1",
		"players": [
			{"player_id": "a1", "name": "甲", "hp": 3, "max_hp": 4,
					"hero": {"name": "刘备", "hp": 4, "max_hp": 4, "kingdom": "蜀",
							"skills": [], "gender": "男"},
					"hand_count": 4, "is_alive": true, "is_dying": false,
					"role": "??", "ai_controlled": false, "equipment": {}},
			{"player_id": "a2", "name": "乙", "hp": 1, "max_hp": 4,
					"hero": {"name": "关羽", "hp": 4, "max_hp": 4, "kingdom": "蜀",
							"skills": [], "gender": "男"},
					"hand_count": 2, "is_alive": true, "is_dying": false,
					"role": "??", "ai_controlled": true, "equipment": {}},
			{"player_id": "a3", "name": "丙", "hp": 0, "max_hp": 4,
					"hero": {"name": "张飞", "hp": 4, "max_hp": 4, "kingdom": "蜀",
							"skills": [], "gender": "男"},
					"hand_count": 0, "is_alive": false, "is_dying": false,
					"role": "反贼", "ai_controlled": false, "equipment": {}},
		],
		"deck_count": 40,
		"discard_count": 8,
		"game_log": ["对局进行中"],
		"spectators": 2,
		"ai_controlled": ["a2"],
	}
