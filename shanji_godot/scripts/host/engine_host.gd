extends SceneTree

## 联机引擎宿主（route B 的新增件）。
##
## 一桌规则只有一个实现：本进程里的 GDScript GameEngine。Python 那边的
## server.py 从此只做房间、连接与转发，game.py 退役。
##
## 启动（端口由服务器指定，避免撞车）：
##   山鸡杀.exe --headless --script res://scripts/host/engine_host.gd -- --port=8790
##
## 线协议：127.0.0.1 上的行分隔 JSON（一行一单）。控制连接只有一条，
## 由服务器持有；宿主用 TCPServer 而不是 WebSocket，因为这版导出模板
## 里没有 WebSocketServer 类。
## 请求  {"id":1,"op":"act","room":"A","fn":"play_card","pid":"p0","args":[3,[]]}
## 回执  {"id":1,"ok":true,...}          —— 与请求同一个 id，服务器按 id 配对
## 主动  {"ev":"changed","room":"A"}     —— 人机代打/超时托管推进了状态
##
## 状态包由宿主按观众生成（get_game_state 已经做过手牌与身份屏蔽），
## 房间层的 is_ready / 暂停 / 观战人数仍由服务器盖进去。

const ENGINE := preload("res://scripts/core/game_engine.gd")
const BOT := preload("res://scripts/core/bot_ai.gd")
const HERO := preload("res://scripts/core/hero_data.gd")

## 默认人机节拍：与单机牌桌看到的节奏一致，太快看不清出了什么牌
const BOT_CADENCE_MS := 650
## 超时代答时最多连走几步（一步一张牌/一个响应），防止原地打转
const AUTO_STEP_CAP := 40
## 单位等待：pending 签名没变就认为还压在同一个询问上
const TICK_EPS_MS := 250

const PHASE_WIRE := {
		ENGINE.GamePhase.LOBBY: "waiting",
		ENGINE.GamePhase.PLAYING: "playing",
		ENGINE.GamePhase.FINISHED: "finished",
}
const TURN_PHASE_WIRE := {
		ENGINE.TurnPhase.START: "准备阶段",
		ENGINE.TurnPhase.JUDGE: "判定阶段",
		ENGINE.TurnPhase.PLAY: "出牌阶段",
		ENGINE.TurnPhase.DISCARD: "弃牌阶段",
		ENGINE.TurnPhase.END: "结束阶段",
}
const CARD_TYPE_WIRE := {0: "基本", 1: "锦囊", 2: "装备"}
const SUIT_WIRE := ["黑桃", "红桃", "梅花", "方块"]
const BASIC_KIND_WIRE := ["肘", "闪", "大台北"]
const STRAT_KIND_WIRE := ["垫脚", "跑操", "月考", "底盘", "小测", "融侨楼废墟",
		"放假", "借刀杀人", "烦死了", "家委会", "音游", "直升机",
		"无", "延时锦囊", "骰子", "物竞", "数竞", "化竞"]
const EQUIP_KIND_WIRE := ["武器", "防具", "+1马", "-1马"]

## 服务器会调的动作名 -> 引擎方法。fn 是协议里的字段，改这里就等于改协议。
const ACT_FNS := [
		"play_card", "end_turn", "discard_to_limit", "use_skill", "use_zhangba",
		"respond_dodge", "respond_nullify", "respond_aoe", "respond_duel",
		"respond_pick_card", "respond_borrow_sword", "respond_peach",
		"respond_harvest", "respond_weapon_choice", "respond_axe_discard",
		"respond_fanjian",
]

var _port := 8790
var _tcp = null
var _peer = null
var _buf := PackedByteArray()
var _rooms := {}
var _seq := 0

func _init() -> void:
	_port = _arg_int("--port=", 8790)
	_tcp = TCPServer.new()
	var err: int = _tcp.listen(_port, "127.0.0.1")
	if err != OK:
		prints("HOST_FATAL listen", err, _port)
		quit(1)
		return
	## 标准输出这一行是服务器判断「宿主起来了」的凭据，别改文案。
	print("HOST_READY %d" % _port)

func _process(delta: float) -> bool:
	_accept()
	_drain()
	_pump(delta)
	return false

# ---------------------------------------------------------------------------
# 连接与收发
# ---------------------------------------------------------------------------

func _accept() -> void:
	if _tcp == null or not _tcp.is_connection_available():
		return
	var incoming = _tcp.take_connection()
	if _peer != null and _peer.get_status() == 2: ## StreamPeerTCP.STATUS_CONNECTED
		## 服务器重连（换进程/重启）：旧连接直接顶掉，房间留在原地。
		_peer.disconnect_from_host()
	_peer = incoming
	_peer.set_no_delay(true)
	_buf.clear()
	print("HOST_LINKED")

func _drain() -> void:
	if _peer == null:
		return
	_peer.poll()
	if _peer.get_status() != 2:
		_peer = null
		_buf.clear()
		return
	var want: int = _peer.get_available_bytes()
	if want <= 0:
		return
	var res: Array = _peer.get_data(want)
	if int(res[0]) != OK:
		return
	_buf.append_array(res[1])
	var nl := _buf.find(10) ## '\n'
	while nl >= 0:
		var line := _buf.slice(0, nl)
		_buf = _buf.slice(nl + 1)
		_handle_line(line.get_string_from_utf8())
		nl = _buf.find(10)

func _handle_line(text: String) -> void:
	if text.strip_edges() == "":
		return
	var req = JSON.parse_string(text)
	if typeof(req) != TYPE_DICTIONARY:
		_out({"id": -1, "ok": false, "error": "bad json"})
		return
	_out(_dispatch(req))

func _out(obj: Dictionary) -> void:
	if _peer == null or _peer.get_status() != 2:
		return
	var payload: PackedByteArray = (JSON.stringify(obj) + "\n").to_utf8_buffer()
	_peer.put_data(payload)

func _arg_int(prefix: String, fallback: int) -> int:
	for arg in OS.get_cmdline_user_args():
		if String(arg).begins_with(prefix):
			return int(String(arg).substr(prefix.length()))
	return fallback

# ---------------------------------------------------------------------------
# 房间
# ---------------------------------------------------------------------------

func _room(name: String) -> Dictionary:
	return _rooms.get(name, {})

func _new_room(name: String) -> Dictionary:
	var r := {
		"name": name,
		"eng": ENGINE.new(),
		"bot": null,
		"ai_seats": [],
		"prompt_ms": 0,
		"prompt_by_pid": {},
		"cadence_ms": BOT_CADENCE_MS,
		"paused": false,
		"paused_at_ms": 0,
		"contest_running": false,
		"next_bot_ms": 0,
		"since_ms": Time.get_ticks_msec(),
		"retry_ms": 0,
		"sig": "",
		"roster": {},
	}
	r["eng"].animate_judges = true
	_rooms[name] = r
	return r

# ---------------------------------------------------------------------------
# 请求分发
# ---------------------------------------------------------------------------

func _dispatch(req: Dictionary) -> Dictionary:
	var id: int = int(req.get("id", 0))
	var op := String(req.get("op", ""))
	var out := {"id": id, "ok": true}
	match op:
		"ping":
			out["version"] = Engine.get_version_info().string
			out["rooms"] = _rooms.keys()
		"heroes":
			## 选将牌池：服务器发牌面、验点名都读这一份，Python 那本武将表从此退役。
			out["names"] = HERO.selectable_names()
			out["offer_count"] = HERO.OFFER_COUNT
		"room_open":
			var name := String(req.get("room", ""))
			if not _rooms.has(name):
				_new_room(name)
			out["rooms"] = _rooms.keys()
		"room_close":
			_rooms.erase(String(req.get("room", "")))
		"add_player":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				var pid := String(req.get("pid", ""))
				var pname := String(req.get("name", pid))
				out["added"] = r["eng"].add_player(pid, pname)
				if out["added"]:
					## 名单留在房间结构里：回到大厅要按原名单重新坐人（引擎没有 reset）。
					r["roster"][pid] = pname
		"remove_player":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				_seat_remove(r, String(req.get("pid", "")))
				_rebind_bot(r)
		"rename":
			## 观战的人接管了某把椅子：座位还是那个座位，牌位上的名字要换。
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				var pid := String(req.get("pid", ""))
				var pname := String(req.get("name", pid))
				if r["eng"].players.has(pid):
					r["eng"].players[pid].name = pname
					r["roster"][pid] = pname
		"reset":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				_reset_room(r)
		"start":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				out["started"] = r["eng"].start_game(
						_str_dict(req.get("hero_choices", {})),
						bool(req.get("brawl", false)),
						_int_dict(req.get("forced_roles", {})),
						bool(req.get("team", false)),
						bool(req.get("team_open", false)))
				_rebind_bot(r)
				_touch(r)
		"log":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				r["eng"]._log(String(req.get("text", "")))
		"ai_seats":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				r["ai_seats"] = _str_array(req.get("pids", []))
				_rebind_bot(r)
		"prompt":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				r["prompt_ms"] = int(float(req.get("seconds", 0)) * 1000.0)
				## 个别座位另给时限：掉线的真人不会再回来，服务器把他催得比在线的紧。
				var over := {}
				var by := _dict(req.get("by_pid", {}))
				for k in by.keys():
					over[String(k)] = int(float(by[k]) * 1000.0)
				r["prompt_by_pid"] = over
				if not r.contest_running:
					r["since_ms"] = Time.get_ticks_msec()
		"paused":
			var r := _room(String(req.get("room", "")))
			if not r.is_empty():
				var on := bool(req.get("on", false))
				if on != r.paused:
					var now := Time.get_ticks_msec()
					if on:
						r.paused_at_ms = now
					elif r.contest_running:
						r.since_ms += now - int(r.paused_at_ms)
					else:
						r.since_ms = now
					r.paused = on
		"act":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				var res := _apply_act(r, String(req.get("fn", "")), String(req.get("pid", "")),
						_array(req.get("args", [])))
				out["success"] = bool(res.get("success", false))
				out["message"] = String(res.get("message", ""))
				_touch(r)
		"skip_turn":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				out["success"] = _force_skip_turn(r, String(req.get("pid", "")))
				_touch(r)
		"state":
			var r := _room(String(req.get("room", "")))
			if r.is_empty():
				out = {"id": id, "ok": false, "error": "no such room"}
			else:
				out["shared"] = _wire_state(r["eng"], "")
				var states := {}
				var now := Time.get_ticks_msec()
				for viewer in _str_array(req.get("viewers", [])):
					states[viewer] = _wire_state(r["eng"], String(viewer))
					if r.eng._pending_type() == "await_competition" and viewer in r.eng.pending_action.waiting:
						states[viewer]["contest_left_ms"] = _contest_left_ms(r, viewer, now)
				out["states"] = states
		"quit":
			quit(0)
		_:
			out = {"id": id, "ok": false, "error": "unknown op " + op}
	return out

func _apply_act(r: Dictionary, fn: String, pid: String, args: Array) -> Dictionary:
	if not ACT_FNS.has(fn):
		return {"success": false, "message": "未知操作 " + fn}
	var eng = r["eng"]
	# 网络请求先于本帧的托管检查到达，也必须遵守同一截止时间。
	if eng._pending_type() == "await_competition":
		if r.paused:
			return {"success": false, "message": "牌局已暂停"}
		if pid in eng.pending_action.waiting and _contest_left_ms(r, pid, Time.get_ticks_msec()) == 0:
			return {"success": false, "message": "竞赛选择已超时"}
	if eng.is_judging():
		return {"success": false, "message": "正在判定，请稍候"}
	match fn:
		"play_card":
			## 第三个参数是可选的「当作什么牌用」（当前只有全能的神「当大台北」）。
			var use_as := str(args[2]) if args.size() > 2 else ""
			return eng.play_card(pid, _card(args[0]), _str_array(args[1]), use_as)
		"end_turn":
			return eng.end_turn(pid)
		"discard_to_limit":
			return eng.discard_to_limit(pid, _int_array(args[0]))
		"use_skill":
			return eng.use_skill(pid, String(args[0]), _dict(args[1]))
		"use_zhangba":
			return eng.use_zhangba(pid, _int_array(args[0]), _str_array(args[1]))
		"respond_dodge":
			return eng.respond_dodge(pid, _card(args[0]))
		"respond_nullify":
			return eng.respond_nullify(pid, bool(args[0]), _card(args[1]))
		"respond_aoe":
			return eng.respond_aoe(pid, _card(args[0]))
		"respond_duel":
			return eng.respond_duel(pid, _card(args[0]))
		"respond_pick_card":
			return eng.respond_pick_card(pid, _card(args[0]))
		"respond_borrow_sword":
			return eng.respond_borrow_sword(pid, _card(args[0]))
		"respond_peach":
			return eng.respond_peach(pid, bool(args[0]), _card(args[1]))
		"respond_harvest":
			return eng.respond_harvest(pid, _card(args[0]))
		"respond_weapon_choice":
			return eng.respond_weapon_choice(pid, bool(args[0]))
		"respond_axe_discard":
			return eng.respond_axe_discard(pid, _int_array(args[0]))
		"respond_fanjian":
			return eng.respond_fanjian(pid, String(args[0]))
	return {"success": false, "message": "未知操作 " + fn}

## 牌位参数：客户端把「我不出这张牌」写成 null，引擎认的是 -1。
## 直接 int(null) 会得到 0，而 0 是一张真牌的编号——那就等于替玩家把牌打了。
func _card(v) -> int:
	return -1 if v == null else int(v)

## 踢掉当前回合玩家：Python 版 force_skip_turn 的等价实现（引擎里没有这条公开方法）。
## 不做【克己】豁免，与 Python 一致：人是被请走的，牌该弃就弃。
func _force_skip_turn(r: Dictionary, pid: String) -> bool:
	var eng = r["eng"]
	if eng.phase != ENGINE.GamePhase.PLAYING or eng.current_player_id != pid:
		return false
	var cur = eng.current_player()
	if cur == null:
		return false
	# 管理操作跳过当前玩家时也要收回已翻出的判定牌。
	if eng.is_judging():
		eng._to_discard(eng._judge_draw)
		eng._judge_draw = {}
		eng.judge_elapsed = 0.0
	eng.pending_action = {}
	eng._log("%s 的回合被跳过" % cur.name)
	var over: int = cur.hand_cards.size() - cur.hand_limit()
	if over > 0:
		eng.turn_phase = ENGINE.TurnPhase.DISCARD
		var ids: Array = []
		for i in range(maxi(0, cur.hand_cards.size() - over), cur.hand_cards.size()):
			ids.append(int(cur.hand_cards[i].get("card_id", -1)))
		eng.discard_to_limit(pid, ids)
	else:
		eng._finish_turn()
	return true

func _seat_remove(r: Dictionary, pid: String) -> void:
	var eng = r["eng"]
	if not eng.players.has(pid):
		return
	# 广播失败也可能直接移除座位。判定中先交棒，避免滚轮结束后访问空座。
	if eng.current_player_id == pid and eng.is_judging():
		_force_skip_turn(r, pid)
	var pname := String(eng.players[pid].name)
	eng.players.erase(pid)
	eng.seat_order.erase(pid)
	eng.teams.erase(pid)
	r["roster"].erase(pid)
	if eng.current_player_id == pid:
		eng.current_player_id = ""
	eng._log("%s 离开了游戏" % pname)

## 回到大厅：引擎没有 reset，直接把这一桌的引擎换成新的再按原名单坐人。
func _reset_room(r: Dictionary) -> void:
	var roster: Dictionary = (r["roster"] as Dictionary).duplicate()
	r["eng"] = ENGINE.new()
	r["eng"].animate_judges = true
	r["bot"] = null
	r["ai_seats"] = []
	r["paused"] = false
	r.contest_running = false
	r["sig"] = ""
	for pid in roster.keys():
		r["eng"].add_player(String(pid), String(roster[pid]))
	r["since_ms"] = Time.get_ticks_msec()

func _rebind_bot(r: Dictionary) -> void:
	var eng = r["eng"]
	var seats: Array = r["ai_seats"]
	if seats.is_empty():
		r["bot"] = null
		return
	var bot = BOT.new(eng, "")
	bot.use_named_seats = true
	bot.bot_ids = seats.duplicate()
	r["bot"] = bot

# ---------------------------------------------------------------------------
# 推进：人机代打 + 超时托管
# ---------------------------------------------------------------------------

func _pump(delta: float) -> void:
	if _peer == null:
		return
	var now := Time.get_ticks_msec()
	for name in _rooms.keys():
		var r: Dictionary = _rooms[name]
		if r["paused"]:
			continue
		var eng = r["eng"]
		if eng.phase != ENGINE.GamePhase.PLAYING:
			continue
		var before := String(r["sig"])
		if eng.is_judging():
			# 只有宿主能结束联机判定。结束后新询问从零计时，本帧不让机器人抢答。
			if not eng.advance_judge(delta):
				continue
			_touch(r)
			r["next_bot_ms"] = now + int(r["cadence_ms"])
			_out({"ev": "changed", "room": String(name)})
			continue
		if r["bot"] != null and now >= int(r["next_bot_ms"]):
			_drive_bot(r)
			r["next_bot_ms"] = now + int(r["cadence_ms"])
			if r.contest_running or eng._pending_type() == "await_competition":
				_touch(r)
		## 时限可以按座位另给（掉线的真人催得紧），所以先问出这一步在等谁
		var timed_out: Array[String] = []
		if eng._pending_type() == "await_competition":
			# 同一时刻检查所有待选座位。auto_pick 会修改 waiting，最后一人会触发结算。
			for pid in eng.pending_action.waiting.duplicate():
				if _contest_left_ms(r, pid, now) == 0 and eng._competition.auto_pick(pid).success:
					timed_out.append(pid)
		else:
			var responder := _responder(eng)
			var allowance := _prompt_ms(r, responder)
			if responder != "" and allowance > 0 and now >= int(r["retry_ms"]) \
					and now - int(r["since_ms"]) >= allowance - TICK_EPS_MS:
				r["retry_ms"] = now + 500
				if _auto_step(r, responder):
					timed_out.append(responder)
		## 只有询问签名真的变了才广播。代打原地打转时不拦一手会每帧刷一条，
		## 服务器读不完、宿主写不动，两头一起堵死（2026-10-16 踩过）。
		var after := _sig(eng)
		if after == before:
			continue
		_touch(r)
		for pid in timed_out:
			_out({"ev": "timeout", "room": String(name), "pid": pid})
		_out({"ev": "changed", "room": String(name)})

func _drive_bot(r: Dictionary) -> void:
	var bot = r["bot"]
	if bot == null:
		return
	## 一次拍子把所有卡住的询问都答完，然后最多出一张牌，让人看得清节奏
	for _i in range(4):
		if r["eng"].is_judging() or not bot.step_once():
			break

## 这一位欠的时限（毫秒）：按座位另给的优先，没另给就用房间默认。0 = 不催。
func _prompt_ms(r: Dictionary, pid: String) -> int:
	var over: Dictionary = r["prompt_by_pid"]
	if pid != "" and over.has(pid):
		return int(over[pid])
	return int(r["prompt_ms"])

## 询问签名：回合数 + 当前位 + 挂在桌上的询问。与服务器过去的 _reschedule_timeout 同源。
func _sig(eng) -> String:
	return "%d|%s|%s|%s" % [eng.turn_number, eng.current_player_id,
			eng.turn_phase, JSON.stringify(eng.pending_action)]

## 询问变了就重新计时（服务器下发的动作也走这条）。
func _touch(r: Dictionary) -> void:
	var sig := _sig(r["eng"])
	if sig != String(r["sig"]):
		r["sig"] = sig
		# 双方共用开始时间，先锁定的一方不重置对方倒计时。
		var contest: bool = r["eng"]._pending_type() == "await_competition"
		if not contest or not r.get("contest_running",false):
			r["since_ms"] = Time.get_ticks_msec()
		r["contest_running"] = contest


## -1 表示不限时。与普通出牌分开，暗选双方均享有完整时限。
func _contest_left_ms(r: Dictionary, pid: String, now: int) -> int:
	var limit := _prompt_ms(r, pid)
	if limit <= 0:
		return -1
	var clock := int(r.paused_at_ms) if r.paused else now
	return maxi(0, limit - maxi(0, clock - int(r.since_ms)))

## 借道人机的那套判定来代答：临时只把这一位交给他驱动，问完就收回。
func _auto_step(r: Dictionary, pid: String) -> bool:
	var bot = r["bot"]
	if bot == null:
		bot = BOT.new(r["eng"], "")
		bot.use_named_seats = true
		r["bot"] = bot
	var saved: Array = bot.bot_ids
	bot.bot_ids = [pid]
	var moved := false
	for _i in range(AUTO_STEP_CAP):
		if r["eng"].is_judging() or not bot.step_once():
			break
		moved = true
	bot.bot_ids = saved
	return moved

## 这一步在等谁 —— 询问的字段顺序与客户端 _prompt_responder 同一套。
## 弃牌阶段没有 pending_action，可它同样是「等这一位点牌」，得把当前回合的人报出来：
## 不然真人挂机在弃牌阶段没人催，整桌跟着停摆（2026-10-17 成品探针的 2V2 就这么冻住的）。
func _responder(eng) -> String:
	var pa: Dictionary = eng.pending_action
	if pa.is_empty():
		return String(eng.current_player_id) \
				if int(eng.turn_phase) == ENGINE.TurnPhase.DISCARD else ""
	match String(pa.get("type", "")):
		"await_play":
			return String(pa.get("player", ""))
		"await_dodge":
			return String(pa.get("target", ""))
		"await_competition":
			return String(pa.waiting[0]) if not pa.waiting.is_empty() else ""
		"await_duel":
			return String(pa.get("current", ""))
		"await_aoe":
			var q := _str_array(pa.get("queue", []))
			return String(q[0]) if not q.is_empty() else ""
		"await_nullify", "await_peach":
			var aq := _str_array(pa.get("ask_queue", []))
			return String(aq[0]) if not aq.is_empty() else ""
		"await_borrow_sword":
			return String(pa.get("player", ""))
		"await_pick_card":
			return String(pa.get("player", ""))
		"await_harvest":
			return String(pa.get("picker", ""))
		"await_weapon_choice", "await_axe_discard", "await_qin", "await_skill":
			return String(pa.get("player", ""))
		"await_fanjian":
			return String(pa.get("target", ""))
	return ""

# ---------------------------------------------------------------------------
# 状态导出：把引擎的本机格式翻成线上格式
# ---------------------------------------------------------------------------
## 线上形状以现在服务器下发的为准（花色牌类是中文、阶段是 waiting/playing/finished），
## 这样 net_engine.gd 里那套 *_BY_NAME 反查表一个字节都不用改。

func _wire_state(eng, viewer: String) -> Dictionary:
	var raw: Dictionary = eng.get_game_state(viewer)
	var out_players: Array = []
	for info in _array(raw.get("players", [])):
		var one: Dictionary = (info as Dictionary).duplicate(true)
		if viewer == "":
			one.erase("hand_cards")
			one.erase("lin_origin_ids")
		one["equipment"] = _wire_equipment(_dict(info.get("equipment")))
		one["judge_area"] = _wire_cards(_array(info.get("judge_area")))
		if one.has("hand_cards"):
			one["hand_cards"] = _wire_cards(_array(info.get("hand_cards")))
		out_players.append(one)
	var log_tail: Array = _array(raw.get("game_log", []))
	if log_tail.size() > 20:
		log_tail = log_tail.slice(log_tail.size() - 20, log_tail.size())
	var tp: Variant = null
	if int(raw.get("phase", 0)) == ENGINE.GamePhase.PLAYING:
		tp = TURN_PHASE_WIRE.get(int(raw.get("turn_phase", 0)), "准备阶段")
	return {
		"phase": String(PHASE_WIRE.get(int(raw.get("phase", 0)), "waiting")),
		"phase_name": String(raw.get("phase_name", "")),
		"turn_phase": tp,
		"turn_phase_name": String(raw.get("turn_phase_name", "")),
		"turn_number": int(raw.get("turn_number", 0)),
		"current_player_id": String(raw.get("current_player_id", "")),
		"seat_order": _str_array(raw.get("seat_order", [])),
		"players": out_players,
		"deck_count": int(raw.get("deck_count", 0)),
		"discard_count": eng.discard_pile.size(),
		"game_log": log_tail,
		"brawl_mode": bool(raw.get("brawl_mode", false)),
		"team_mode": bool(raw.get("team_mode", false)),
		"team_open": bool(raw.get("team_open", false)),
		"team_lords": _dict(raw.get("team_lords", {})),
		"lord_player_id": String(raw.get("lord_player_id", "")),
		"winner_team": int(raw.get("winner_team", -1)),
		"winner_id": String(raw.get("winner_id", "")),
		"pending_action": _wire_deep(_dict(raw.get("pending_action", {}))),
		"recent_plays": _wire_deep(eng.recent_plays),
		"resolving_cards": _wire_deep(_array(raw.get("resolving_cards", []))),
		## 「打进绝境」是引擎算好的牌桌状态（全桌同一个布尔值），服务器原样转给每一座位。
		"last_stand": bool(raw.get("last_stand", false)),
		"stats": {},
	}

func _wire_equipment(src: Dictionary) -> Dictionary:
	var out := {}
	for slot in ENGINE.EQUIP_SLOTS:
		out[slot] = _wire_card(_dict(src.get(slot)))
	return out

func _wire_cards(arr: Array) -> Array:
	var out: Array = []
	for card in arr:
		out.append(_wire_card(_dict(card)))
	return out

func _wire_card(card: Dictionary) -> Dictionary:
	if card.is_empty():
		return {}
	var suit := int(card.get("suit", 0))
	var ctype := int(card.get("card_type", -1))
	var kind := int(card.get("kind", -1))
	var kind_wire := ""
	match ctype:
		0:
			kind_wire = String(BASIC_KIND_WIRE[kind]) if kind >= 0 and kind < BASIC_KIND_WIRE.size() else ""
		1:
			kind_wire = String(STRAT_KIND_WIRE[kind]) if kind >= 0 and kind < STRAT_KIND_WIRE.size() else ""
		2:
			kind_wire = String(EQUIP_KIND_WIRE[kind]) if kind >= 0 and kind < EQUIP_KIND_WIRE.size() else ""
	return {
		"card_id": int(card.get("card_id", -1)),
		"suit": String(SUIT_WIRE[suit]) if suit >= 0 and suit < SUIT_WIRE.size() else "?",
		"suit_color": "red" if (suit == 1 or suit == 3) else "black",
		"number": int(card.get("number", 0)),
		"card_type": String(CARD_TYPE_WIRE.get(ctype, "牌")),
		"kind": kind_wire,
		"name": String(card.get("name", "")),
		"subject": String(card.get("subject", "")),
		"variant": String(card.get("variant", "")),
		"attack_range": int(card.get("attack_range", 0)),
	}

## pending_action 是异构字典，里面可能藏着牌（家委会的 pool、选牌的 options、判定牌）。
## 与其逐类型列字段，不如整棵树下潜，见到「有 card_id 又有 card_type 整数」的字典就换牌。
func _wire_deep(v: Variant) -> Variant:
	match typeof(v):
		TYPE_DICTIONARY:
			var d: Dictionary = v
			if d.has("card_id") and d.has("card_type") and typeof(d.get("card_type")) == TYPE_INT:
				return _wire_card(d)
			var out := {}
			for k in d.keys():
				out[k] = _wire_deep(d[k])
			return out
		TYPE_ARRAY:
			var arr_out: Array = []
			for item in (v as Array):
				arr_out.append(_wire_deep(item))
			return arr_out
	return v

# ---------------------------------------------------------------------------
# JSON 数字归一：GDScript 把 JSON 里的数字都读成 float，键一律是字符串
# ---------------------------------------------------------------------------

func _array(v: Variant) -> Array:
	return v if typeof(v) == TYPE_ARRAY else []

func _dict(v: Variant) -> Dictionary:
	return v if typeof(v) == TYPE_DICTIONARY else {}

func _str_array(v: Variant) -> Array[String]:
	## 返回带类型的 Array[String]：BotAI 的 bot_ids 是 Array[String]，
	## 拿无类型 Array 去赋值会被运行时挡下来。
	var out: Array[String] = []
	for item in _array(v):
		out.append(String(item))
	return out

func _int_array(v: Variant) -> Array:
	var out: Array = []
	for item in _array(v):
		out.append(int(item))
	return out

func _str_dict(v: Variant) -> Dictionary:
	var out := {}
	var d := _dict(v)
	for k in d.keys():
		out[String(k)] = String(d[k])
	return out

func _int_dict(v: Variant) -> Dictionary:
	var out := {}
	var d := _dict(v)
	for k in d.keys():
		out[String(k)] = int(d[k])
	return out
