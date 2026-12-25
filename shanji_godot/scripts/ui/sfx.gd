extends Node

## 音效单例（autoload: Sfx）。
## 素材是退役的 Tk 侧 sfx.py 合成后缓存的 WAV，这一份直接复用同一批文件。
## 例外：man（爱给网《男人man1》），以及 2026-12-18 新增的 keypress（对战前界面按键音），
## 出处与授权口径见 素材出处.md。
## 用一小池 AudioStreamPlayer 轮转，避免连续出牌时互相掐断。
## 音量分三层：DEFAULT_DB（整体基准） + 各音效 TRIM_DB（响度拉平） + 设置里的两档音量。

const DIR := "res://assets/sfx/"
const VOICES := 5
const DEFAULT_DB := -14.0

const SOUNDS := ["click", "keypress", "card", "hit", "dodge", "heal", "death",
		"turn", "skill", "win", "lose", "error", "man"]
## 响度拉平：按各音效「最响的 20ms 短时 RMS」统一拉到同一档（约 -16.9 dBFS）所需的修正量。
## 素材本身峰值差最大 15 dB（dodge -16.3 → keypress -1.2），这里逐个补齐，
## 之后再用 DEFAULT_DB 统一整体下压。素材文件未改，实测数据见更新日志 0.7.1。
const TRIM_DB := {
	"dodge": 3.5, "skill": 3.3, "card": 2.8, "click": 2.3, "heal": 2.2,
	"man": 1.9, "turn": 1.7, "error": -1.0, "death": -1.8, "lose": -2.3,
	"win": -4.1, "keypress": -4.3, "hit": -4.4,
}
## 界面按键音：点按钮、点牌、操作被拒时的那一声，跟对局音分开一档音量。
## click 是牌桌内沿用的旧短音，keypress 是对战前界面用的敲击声，error 是驳回提示。
const UI_SOUNDS := ["click", "keypress", "error"]

var _streams := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _button_frame := -1
var _button_player: AudioStreamPlayer
var enabled := true
## 线性音量 0..1，落在 DEFAULT_DB 之下再送出。
var play_volume := 0.8
var ui_volume := 0.8


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cfg := get_node_or_null("/root/Settings")
	if cfg != null:
		enabled = bool(cfg.get("sfx_enabled"))
		play_volume = float(cfg.get("sfx_play_volume"))
		ui_volume = float(cfg.get("sfx_ui_volume"))
		## 字符串连信号，编译期不去认 Settings 这个 autoload 标识符。
		cfg.connect("settings_changed", _on_setting_changed)
	for sound in SOUNDS:
		var res := load(DIR + sound + ".wav") as AudioStream
		if res != null:
			_streams[sound] = res
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		player.bus = "Master"
		add_child(player)
		_players.append(player)


func _on_setting_changed(key: String) -> void:
	if key == "sfx_enabled":
		set_enabled(bool(get_node_or_null("/root/Settings").get("sfx_enabled")))
	elif key == "sfx_play_volume":
		set_play_volume(float(get_node_or_null("/root/Settings").get("sfx_play_volume")))
	elif key == "sfx_ui_volume":
		set_ui_volume(float(get_node_or_null("/root/Settings").get("sfx_ui_volume")))


func set_enabled(on: bool) -> void:
	enabled = on
	if not on:
		stop_all()


func set_play_volume(v: float) -> void:
	play_volume = clampf(v, 0.0, 1.0)


func set_ui_volume(v: float) -> void:
	ui_volume = clampf(v, 0.0, 1.0)


func play(sound: String, volume_db: float = DEFAULT_DB) -> void:
	if not enabled or _players.is_empty():
		return
	var stream: AudioStream = _streams.get(sound)
	if stream == null:
		return
	var level := ui_volume if UI_SOUNDS.has(sound) else play_volume
	if level <= 0.001:
		return
	# 按钮通用音先于业务校验触发。操作被拒时，在同一声道用错误音替换按键音。
	var frame := Engine.get_process_frames()
	var player: AudioStreamPlayer
	if sound == "error" and _button_frame == frame and _button_player != null:
		player = _button_player
		_button_player = null
	else:
		player = _take_player()
	if sound == "click" or sound == "keypress":
		_button_frame = frame
		_button_player = player
	elif player == _button_player:
		_button_player = null
	player.stream = stream
	player.volume_db = volume_db + linear_to_db(level) + float(TRIM_DB.get(sound, 0.0))
	player.play()
	if sound == "click" or sound == "keypress":
		var music := get_node_or_null("/root/Music")
		if music != null:
			music.call("duck")


func stop_all() -> void:
	_button_player = null
	for player in _players:
		player.stop()


func _take_player() -> AudioStreamPlayer:
	for i in VOICES:
		var idx := (_next + i) % VOICES
		if not _players[idx].is_playing():
			_next = (idx + 1) % VOICES
			return _players[idx]
	# 全部占用则抢最旧的一路，保证最新的事件一定有声音。
	var player := _players[_next]
	player.stop()
	_next = (_next + 1) % VOICES
	return player
