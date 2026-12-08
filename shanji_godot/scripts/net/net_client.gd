extends Node
## 联机网络层（autoload 名：Net）。
##
## 直接对接 Python 版 server.py（websockets 库，默认 ws://127.0.0.1:8765）：
## 一条消息 = 一个文本帧 = 一段 JSON，字段照 server.py 的协议来，
## 所以已打包的服务器端不用改任何代码。
##
## 注意：本机 Godot 构建里没有 WebSocketClient 这个类（只有 WebSocketPeer），
## 因此这里用裸 WebSocketPeer 自己在 _process 里轮询收发。

signal message_received(msg: Dictionary)
signal connection_changed(connected: bool, text: String)

const DEFAULT_HOST := "127.0.0.1"
const DEFAULT_PORT := 8765
const INBOUND_BYTES := 1024 * 1024

var peer: WebSocketPeer
var is_connected := false
var status_text := "未连接"
var server_url := ""

# 房间身份：断线重连时要原样送回服务器，本地也用它判断权限
var player_id := ""
var player_name := "玩家"
var room_id := ""
var room_name := ""
var host_id := ""
var is_host := false
var token := ""
var announcement := ""
## 观战席：牌局打到一半进来的人，看得到桌面但不占座位、不出牌。
## 服务器在 room_joined 里用 spectating 标出来；接管成功（took_over）后归零。
var is_spectating := false
## 这一间房的出牌时限（秒）：房主随时能改，服务器在进房回包和改动广播里带过来。
## 0 表示还没听服务器说过，界面按它自己的默认值画。
var prompt_seconds := 0

## 最近一次服务器下发的本人状态。
## 桌面是收到 game_started 之后延迟挂到树上的，而 _drain 会把同一帧收到的
## 整批报文一口气发完，开局那份含手牌的状态往往就赶在桌面订阅之前过去了。
## 留着它，桌面 _ready 时补一次即可。
var last_your_state: Dictionary = {}
## 观战的人收不到逐人包（那张椅子没有主人），桌面全靠共享的 game_state 画。
## 同样是延迟挂树，进来那一刻那一份也得缓存下来，等桌面订阅后补画一次。
var last_game_state: Dictionary = {}

## 房间里说过的话，攒着给晚挂树的桌面补画一遍：
## 大厅里聊到一半，进牌桌不该像断了片一样什么都看不见。
var last_chat_log: Array = []

var _closed_reported := true
## 本次连接有没有真正握手成功过。握手都没成功就断（常见于地址/端口错、
## 隧道是 HTTP 类型），提示要说得更具体，不能只丢一句「连接已断开」。
var _ever_open := false
## 最近一次连接用的协议：true = wss（HTTPS 隧道），false = ws（明文）。
## 自动重连要沿用同一个选择，否则 HTTPS 隧道会重连到明文端口上。
var use_tls := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	if peer == null:
		## 连接对象已经不在了却还标着已连接（例如异常路径），补一次状态复位，
		## 否则界面上的「断开连接」按钮会点出奇怪的行为。
		if is_connected:
			_set_connected(false, "连接已关闭")
		return
	peer.poll()
	var state := peer.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		_ever_open = true
		if not is_connected:
			_set_connected(true, "已连接 %s" % server_url)
		_drain()
	elif state == WebSocketPeer.STATE_CLOSED:
		if not _closed_reported:
			var reason := String(peer.get_close_reason())
			if reason == "" and not _ever_open:
				reason = "连接断开：地址/端口不对，或隧道不是 TCP 类型"
			_set_connected(false, reason if reason != "" else "连接已断开")
		peer = null


func _set_connected(value: bool, text: String) -> void:
	is_connected = value
	status_text = text
	if not value:
		_closed_reported = true
		## 注意：这里不清房间身份，重连要用到 room_name/player_id/token。
		## 主动断开和被踢出才调 clear_room()。
	connection_changed.emit(value, text)


## 建立连接。真正的成功/失败在 _process 里通过 connection_changed 回报。
func connect_to_server(host: String = DEFAULT_HOST, port: int = DEFAULT_PORT,
		secure: bool = false) -> bool:
	## 只拆旧连接，不清房间身份：断线重连要靠 room_name/player_id/token 回原椅子。
	## 主动「断开连接」走 disconnect_from_server()，那里才调 clear_room()。
	if peer != null:
		peer.close()
		peer = null
		_closed_reported = true
	is_connected = false
	var trimmed := host.strip_edges()
	if trimmed == "":
		status_text = "服务器地址不能为空"
		return false
	_ever_open = false
	use_tls = secure
	peer = WebSocketPeer.new()
	peer.set_inbound_buffer_size(INBOUND_BYTES)
	## IPv6 字面量必须带方括号，不然 ws://2408:...:8765 会被当成「主机:端口」解析错。
	var shown := trimmed
	if shown.contains(":") and not shown.begins_with("["):
		shown = "[%s]" % shown
	server_url = "%s://%s:%d" % ["wss" if secure else "ws", shown, port]
	var err := peer.connect_to_url(server_url)
	if err != OK:
		peer = null
		status_text = "无法发起连接：%s" % server_url
		return false
	_closed_reported = false
	status_text = "正在连接 %s …" % server_url
	return true


## 主动断开（离开房间在 Python 版里就是断线，服务器据此清理房间）。
func disconnect_from_server() -> void:
	if peer != null:
		peer.close()
		peer = null
	_closed_reported = true
	is_connected = false
	clear_room()
	status_text = "已断开"


func clear_room() -> void:
	player_id = ""
	room_id = ""
	room_name = ""
	host_id = ""
	is_host = false
	token = ""
	announcement = ""
	is_spectating = false
	prompt_seconds = 0
	last_your_state = {}
	last_game_state = {}
	last_chat_log = []


func send(data: Dictionary) -> bool:
	if peer == null or peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		status_text = "未连接，发送失败"
		return false
	return peer.send_text(JSON.stringify(data)) == OK


## 是否还有可用的重连凭证（意外断线后回到原房间）
func can_reconnect() -> bool:
	return room_name != "" and player_id != "" and token != ""


## 断线重连：凭证有效时服务器会把你放回原房间。调用前需已经连上服务器。
func try_reconnect() -> bool:
	if not can_reconnect():
		return false
	return send({
		"type": "reconnect",
		"room_name": room_name,
		"player_id": player_id,
		"token": token,
	})


## 观战的人接管一个正由 AI 代打的座位。seat 是那个位子的 player_id。
## 只发请求：接不接得成、接手后坐哪一把椅子，都由服务器说了才算（见 took_over）。
func take_over(seat: String) -> bool:
	return send({"type": "take_over", "seat": seat})


## 收包：JSON 解析后先记录房间身份，再原样转发给界面。
func _drain() -> void:
	if peer == null:
		return
	for _i in peer.get_available_packet_count():
		var raw := peer.get_packet()
		var text := raw.get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(text)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var msg: Dictionary = parsed
		_track_identity(msg)
		message_received.emit(msg)


func _track_identity(msg: Dictionary) -> void:
	var t := String(msg.get("type", ""))
	match t:
		"room_created", "reconnected":
			player_id = String(msg.get("player_id", ""))
			room_id = String(msg.get("room_id", ""))
			room_name = String(msg.get("room_name", ""))
			host_id = String(msg.get("host_id", ""))
			is_host = bool(msg.get("is_host", false))
			token = String(msg.get("token", ""))
			announcement = String(msg.get("announcement", ""))
			is_spectating = false
			prompt_seconds = int(msg.get("prompt_seconds", prompt_seconds))
		"room_joined":
			player_id = String(msg.get("player_id", ""))
			room_id = String(msg.get("room_id", ""))
			room_name = String(msg.get("room_name", ""))
			host_id = String(msg.get("host_id", ""))
			is_host = bool(msg.get("is_host", false))
			token = String(msg.get("token", ""))
			announcement = String(msg.get("announcement", ""))
			## 观战席没有重连凭证（token 是空串）：断了就重新进房，不用回原椅子。
			is_spectating = bool(msg.get("spectating", false))
			prompt_seconds = int(msg.get("prompt_seconds", prompt_seconds))
		"took_over":
			## 接管成功：观战席换成那张椅子，从这一刻起是要打牌的人了。
			## 座位号、身份、已选武将、token 全都跟着这把椅子走。
			player_id = String(msg.get("player_id", ""))
			room_id = String(msg.get("room_id", ""))
			room_name = String(msg.get("room_name", ""))
			host_id = String(msg.get("host_id", ""))
			is_host = bool(msg.get("is_host", false))
			token = String(msg.get("token", ""))
			is_spectating = false
			last_game_state = {}
			prompt_seconds = int(msg.get("prompt_seconds", prompt_seconds))
		"room_closed", "kicked":
			clear_room()
		"prompt_timeout_changed":
			## 房主改了出牌时限：房间页那颗下拉框和别人的倒计时都要跟着换数。
			prompt_seconds = int(msg.get("seconds", 0))
		"player_left":
			## 房主走了，服务器把椅子交给下一个连着的人，交接只写在这条广播的 host 字段里。
			## 不跟着改，新房主永远看不到「加人机 / 踢出 / 开始游戏」那几颗按钮，
			## 只能在旧大厅里干瞪眼——看起来就像这些功能坏了。
			var host := String(msg.get("host", ""))
			if host != "":
				host_id = host
				is_host = host == player_id
		"your_state":
			var state: Variant = msg.get("data")
			if typeof(state) == TYPE_DICTIONARY:
				last_your_state = state as Dictionary
		"game_state":
			## 观战的人只有这一份共享状态可看，桌面延迟挂树时靠它补画第一屏。
			var shared: Variant = msg.get("data")
			if typeof(shared) == TYPE_DICTIONARY:
				last_game_state = shared as Dictionary
		"chat_log":
			var lines: Variant = msg.get("data")
			if typeof(lines) == TYPE_ARRAY:
				last_chat_log = (lines as Array).duplicate()
		"chat":
			## 攒一份给晚挂树的桌面：公屏的话不该因为换了个界面就断片。
			last_chat_log.append(msg)
			if last_chat_log.size() > 100:
				last_chat_log.pop_front()
		"game_started", "return_to_lobby":
			## 作废上一局的残留状态，新桌面一挂载不会先画出旧手牌。
			last_your_state = {}
			last_game_state = {}
