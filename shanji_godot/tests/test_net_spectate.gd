extends SceneTree
## 观战 / 接管的纯逻辑自检（无头运行）。
##
## 覆盖两块不用联网就能验证的地方：
##   1) NetEngine 把服务器共享状态还原成快照时，观战席人数与托管名单要一并带上，
##      每个座位的 ai_controlled 标记不能丢，别人的手牌仍然只是占位暗牌。
##   2) net_client 收到 room_joined / took_over / game_state 时，
##      is_spectating 与缓存状态要跟服务器说的对齐——桌面延迟挂树全靠它补第一屏。
##
## 运行：godot --headless --path . --script res://tests/test_net_spectate.gd

var _fails: Array[String] = []


func _init() -> void:
	_check_state()
	_check_identity()

	print("==== net spectate: %d failure(s) ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(1 if not _fails.is_empty() else 0)


func _card(cid: int) -> Dictionary:
	return {"card_id": cid, "suit": "黑桃", "number": 8,
			"card_type": "基本", "kind": "肘", "name": "肘", "attack_range": 0}


## 观战者收到的共享包：没有人是他的「本人」，所以每个座位都只有 hand_count。
func _shared_state() -> Dictionary:
	return {
		"phase": "playing",
		"turn_phase": "出牌阶段",
		"turn_number": 5,
		"current_player_id": "a1",
		"players": [
			{"player_id": "a1", "name": "甲", "hp": 3, "max_hp": 4,
					"hero": {"name": "刘备"}, "hand_count": 4, "is_alive": true,
					"is_dying": false, "role": "??", "ai_controlled": false,
					"equipment": {}},
			{"player_id": "a2", "name": "乙", "hp": 1, "max_hp": 4,
					"hero": {"name": "关羽"}, "hand_count": 2, "is_alive": true,
					"is_dying": false, "role": "??", "ai_controlled": true,
					"equipment": {}},
			{"player_id": "a3", "name": "丙", "hp": 0, "max_hp": 4,
					"hero": {"name": "张飞"}, "hand_count": 0, "is_alive": false,
					"is_dying": false, "role": "反贼", "ai_controlled": false,
					"equipment": {}},
		],
		"deck_count": 40,
		"discard_count": 8,
		"game_log": ["对局进行中"],
		"spectators": 2,
		"ai_controlled": ["a2"],
	}


func _check_state() -> void:
	var eng := NetEngine.new()
	eng.setup(func(_d: Dictionary) -> void: pass, "spec_1")
	eng.apply_state(_shared_state())
	var st: Dictionary = eng.get_game_state("spec_1")

	_eq("观战席人数进快照", int(st.get("spectators", -1)), 2)
	var ai: Array = st.get("ai_controlled", [])
	_eq("托管名单进快照", ai.size(), 1)
	_eq("托管名单是 a2", String(ai[0]), "a2")

	var list: Array = st.get("players", [])
	_eq("三个座位都在", list.size(), 3)
	var a2: Dictionary = list[1]
	_eq("座位各自的 ai_controlled 没丢", bool(a2.get("ai_controlled", false)), true)
	_eq("没托管的座位标 false", bool((list[0] as Dictionary).get("ai_controlled", true)), false)
	## 观战者眼里别人的手牌都是占位暗牌，绝不能是牌面本身。
	_eq("座位不泄露真手牌", (a2.get("hand_cards") == null) or not a2.has("hand_cards"), true)
	_eq("座位手牌数照样可读", int(a2.get("hand_count", -1)), 2)


func _check_identity() -> void:
	var net = load("res://scripts/net/net_client.gd").new()

	# 进房当观众：room_joined 带 spectating → is_spectating 立起来，缓存共享包。
	net._track_identity({"type": "room_joined", "room_id": "r", "room_name": "房",
			"player_id": "spec_1", "host_id": "a1", "is_host": false, "spectating": true,
			"token": ""})
	_eq("进房即观战", bool(net.is_spectating), true)
	_eq("观战席 id 记下", String(net.player_id), "spec_1")
	_eq("观战没有重连凭证", String(net.token), "")
	net._track_identity({"type": "game_state", "data": _shared_state()})
	_eq("共享状态被缓存", int((net.last_game_state as Dictionary).get("spectators", -1)), 2)

	# 接管成功：观战席换成椅子，身份、token 一起换过来，观战标记归零。
	net._track_identity({"type": "took_over", "player_id": "a2", "room_id": "r",
			"room_name": "房", "host_id": "a1", "is_host": false, "token": "tk123"})
	_eq("接管后不再是观战", bool(net.is_spectating), false)
	_eq("接管后坐到椅子上", String(net.player_id), "a2")
	_eq("接管后拿到重连凭证", String(net.token), "tk123")

	# 普通坐席进房：不该被误判成观战。
	var host = load("res://scripts/net/net_client.gd").new()
	host._track_identity({"type": "room_joined", "room_id": "r", "room_name": "房",
			"player_id": "a1", "host_id": "a1", "is_host": true, "token": "t",
			"prompt_seconds": 20,
			"hero_choices": ["刘备", "关羽", "张飞"]})
	_eq("正常进房不是观战", bool(host.is_spectating), false)

	## 房主交接只写在 player_left 的 host 字段里：谁接手那一刻就得认出自己
	## 成了房主，否则「加人机 / 踢出 / 开始游戏」那排按钮会一直藏着。
	net._track_identity({"type": "player_left", "player_id": "a1", "host": "a2"})
	_eq("接手的人坐上了房主位", bool(net.is_host), true)
	_eq("房主 id 跟着换", String(net.host_id), "a2")
	host._track_identity({"type": "player_left", "player_id": "a1", "host": "a2"})
	_eq("走掉的原房主不再算房主", bool(host.is_host), false)
	## 请出人机那条广播没有 host 字段（房主没换），不能把房主 id 抹成空串。
	host._track_identity({"type": "player_left", "player_id": "bot_1", "count": 3})
	_eq("没写交接就不动房主 id", String(host.host_id), "a2")
	_eq("没写交接就不动按钮", bool(host.is_host), false)

	## 出牌时限是一间房一份，进房回包就得带着：房间页那颗下拉框照它画。
	_eq("进房回包里的时限落地", int(host.prompt_seconds), 20)
	## 上面那条观战回包没带这个字段（旧服务器）：不能瞎猜一个数摆在界面上。
	_eq("没听过就还是 0", int(net.prompt_seconds), 0)

	## 房主改了时限：服务器广播 prompt_timeout_changed，桌上桌下都跟着换数。
	host._track_identity({"type": "prompt_timeout_changed", "seconds": 90, "player_id": "a1"})
	_eq("改时限的广播跟着换数", int(host.prompt_seconds), 90)
	net._track_identity({"type": "prompt_timeout_changed", "seconds": 90, "player_id": "a1"})
	_eq("观战那边也收到同一条", int(net.prompt_seconds), 90)

	## 接管上来的椅子坐进的是别人原来的位子，时限跟着这间房走。
	net._track_identity({"type": "took_over", "player_id": "a3", "room_id": "r",
			"room_name": "房", "host_id": "a1", "is_host": false, "token": "tk9",
			"prompt_seconds": 30})
	_eq("接管回包也带着时限", int(net.prompt_seconds), 30)

	# 断线清房：观战标记与缓存一起抹掉。
	net._track_identity({"type": "room_closed", "reason": "x"})
	_eq("清房后观战标记复位", bool(net.is_spectating), false)
	_eq("清房后缓存清空", (net.last_game_state as Dictionary).is_empty(), true)
	## 换了房间就是另一份时限了，留着上一间的数会把新房间说错。
	_eq("清房后时限也忘掉", int(net.prompt_seconds), 0)
	host._track_identity({"type": "room_closed", "reason": "x"})
	_eq("房主那边同样忘掉", int(host.prompt_seconds), 0)

	## 这两个是自己 new 出来的 Node（不是 autoload 那份），不 free 就会在退出时
	## 留一串 ObjectDB 泄漏警告，把真正的回归噪声混进日志里。
	net.free()
	host.free()


func _eq(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])
