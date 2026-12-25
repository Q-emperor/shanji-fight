extends Node

## 背景音乐单例（autoload: Music）。
##
## 分层策略：
##   1. 素材优先——assets/music/<key>.wav|ogg|mp3 一旦存在就直接播它，丢文件即接管，不用改代码；
##   2. 没有素材时播一段运行时合成的铺底音垫，让「背景音乐」开关当场有反馈，
##      也把这个模块真正接进场景生命周期（菜单=menu，对局=battle）。
## 合成的旋律刻意做得很低很缓，只是过渡底噪，不是最终曲目。

const MUSIC_DIR := "res://assets/music/"
const EXTENSIONS := ["ogg", "wav", "mp3"]
## 场景曲位：菜单/大厅用 menu，牌桌用 battle，
## last_stand 是牌桌打进绝境（某条阵营线只剩一个活人，或场上只剩两个人）时顶上那首——
## 它没有内置合成，素材不在就安静，不拿底噪冒充一首歌。
const KEYS := ["menu", "battle", "roguelike_battle", "last_stand", "rain", "underground", "victory", "defeat"]
## 雨爱就是绝境那首：素材只放一份 last_stand.ogg，两个曲位共用它。
const FILE_ALIAS := {"rain": "last_stand"}
## 个别曲目从指定秒数开始播放（胜利曲《die for you》跳片头）。
const TRACK_START := {"victory": 46.0}
## 这些素材曲位需要循环播放（mp3 导入默认 loop=false，运行时显式打开）。
const LOOP_KEYS := ["menu", "roguelike_battle"]
const SAMPLE_RATE := 22050
## 满音量时的电平：背景音乐不能盖过出牌音效。
const TOP_DB := -14.0
const FADE := 0.7

var enabled := true
var volume := 0.45

var _players: Array[AudioStreamPlayer] = []
var _fades: Array[Tween] = []
var _active := 0
var _current := ""
var _duck_tween: Tween = null
var _streams := {}
var _cfg: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	## 用节点路径取 Settings，不写死 autoload 标识符：
	## autoload 之间的静态引用会把编译顺序绑住，headless 脚本里尤其容易炸。
	var cfg := get_node_or_null("/root/Settings")
	if cfg != null:
		_cfg = cfg
		enabled = bool(cfg.get("music_enabled"))
		volume = float(cfg.get("music_volume"))
		## 用字符串连信号：这里只把它当普通 Node，编译期不依赖 autoload 标识符。
		cfg.connect("settings_changed", _on_setting_changed)
	for i in 2:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		p.volume_db = -80.0
		add_child(p)
		_players.append(p)
		_fades.append(null)


func _on_setting_changed(key: String) -> void:
	if _cfg == null:
		return
	if key == "music_enabled":
		set_enabled(bool(_cfg.get("music_enabled")))
	elif key == "music_volume":
		set_volume(float(_cfg.get("music_volume")))


## 只认已知的曲位，避免界面拼错一个 key 就静默不出声。
func play_track(key: String) -> void:
	if not KEYS.has(key):
		push_warning("未知的音乐曲位: " + key)
		return
	if key == _current and _is_audible():
		return
	_current = key
	_stop_duck()
	if not enabled:
		_fade_all_out()
		return
	var stream := track_stream(key)
	if stream == null:
		_fade_all_out()
		return
	var outgoing := _active
	_active = (_active + 1) % _players.size()
	var incoming := _players[_active]
	incoming.stream = stream
	incoming.volume_db = -80.0
	incoming.play(float(TRACK_START.get(key, 0.0)))
	_fade_to(incoming, target_db(), FADE)
	_fade_to(_players[outgoing], -80.0, FADE, true)


func stop_track() -> void:
	_current = ""
	_stop_duck()
	_fade_all_out()


func current() -> String:
	return _current


func is_playing() -> bool:
	for p in _players:
		if p.is_playing():
			return true
	return false


func set_enabled(on: bool) -> void:
	if on == enabled:
		return
	enabled = on
	if not enabled:
		_stop_duck()
	if enabled:
		if _current != "":
			play_track(_current)
	else:
		_fade_all_out()


func set_volume(v: float) -> void:
	volume = clampf(v, 0.0, 1.0)
	if is_playing():
		for p in _players:
			if p.is_playing():
				p.volume_db = target_db()


func target_db() -> float:
	if volume <= 0.001:
		return -80.0
	return TOP_DB + linear_to_db(volume)


## 点击音效响起时把当前背景音乐短暂压低：快压、微停、慢起。
## 只动当前正在播放的那一路，不影响换曲与开关逻辑。
func duck(amount_db: float = -5.0, hold: float = 0.16, recover: float = 0.32) -> void:
	if not enabled or volume <= 0.001 or _players.is_empty() or _current == "":
		return
	var player: AudioStreamPlayer = _players[_active]
	if not player.is_playing():
		return
	_stop_duck()
	var idx := _players.find(player)
	if idx >= 0:
		var fade: Tween = _fades[idx]
		if fade != null and fade.is_valid():
			fade.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_property(player, "volume_db", target_db() + amount_db, 0.07)
	_duck_tween.tween_interval(hold)
	_duck_tween.tween_property(player, "volume_db", target_db(), recover)


func _stop_duck() -> void:
	if _duck_tween != null and _duck_tween.is_valid():
		_duck_tween.kill()
	_duck_tween = null


## 曲位对应的流：有素材用素材，没有就合成一份并缓存。
func track_stream(key: String) -> AudioStream:
	if _streams.has(key):
		return _streams[key]
	var stream: AudioStream = null
	var file_key: String = FILE_ALIAS.get(key, key)
	for ext in EXTENSIONS:
		var path: String = MUSIC_DIR + file_key + "." + String(ext)
		if ResourceLoader.exists(path):
			stream = load(path) as AudioStream
			if stream is AudioStreamMP3 and LOOP_KEYS.has(key):
				(stream as AudioStreamMP3).loop = true
			break
	if stream == null:
		stream = build_loop(key)
	if stream != null:
		_streams[key] = stream
	return stream


## 界面上告诉玩家这路音乐现在来自素材还是内置合成。
func track_source(key: String) -> String:
	var file_key: String = FILE_ALIAS.get(key, key)
	for ext in EXTENSIONS:
		if ResourceLoader.exists(MUSIC_DIR + file_key + "." + String(ext)):
			return "素材"
	return "内置合成"


func _is_audible() -> bool:
	return enabled and is_playing() and volume > 0.001


func _fade_to(player: AudioStreamPlayer, db: float, time: float, stop_after := false) -> void:
	var idx := _players.find(player)
	if idx < 0:
		return
	var prev: Tween = _fades[idx]
	if prev != null and prev.is_valid():
		prev.kill()
	var tw := create_tween()
	tw.tween_property(player, "volume_db", db, maxf(0.05, time))
	if stop_after:
		tw.tween_callback(player.stop)
	_fades[idx] = tw


func _fade_all_out() -> void:
	for p in _players:
		if p.is_playing():
			_fade_to(p, -80.0, FADE, true)


# ---------------------------------------------------------------------------
# 内置铺底音垫：没有素材时的过渡。
# 做法是把每个音的频率微调到「在整段循环里刚好走完整数个周期」，
# 这样循环点听不出接缝——合成音最怕的就是咔一下。
# ---------------------------------------------------------------------------

const LOOPS := {
		"menu": {
			"dur": 12.0,
			"drone": [[73.42, 0.085, 0.10], [110.0, 0.055, 0.13]],
			# [起始秒, 频率, 衰减时长, 音量]
			"notes": [
					[0.0, 440.0, 3.0, 0.16], [1.7, 587.33, 2.6, 0.12],
					[3.2, 493.88, 3.0, 0.14], [5.0, 369.99, 2.8, 0.11],
					[6.4, 440.0, 3.4, 0.15], [8.1, 293.66, 3.0, 0.10],
					[9.0, 587.33, 2.6, 0.12], [10.2, 440.0, 1.6, 0.09]],
		},
		"battle": {
			"dur": 9.6,
			"drone": [[55.0, 0.09, 0.22], [82.41, 0.05, 0.30]],
			"notes": [
					[0.0, 220.0, 2.0, 0.14], [1.2, 329.63, 1.8, 0.11],
					[2.4, 261.63, 2.0, 0.13], [3.6, 392.0, 1.6, 0.10],
					[4.8, 220.0, 2.0, 0.14], [5.6, 440.0, 1.6, 0.09],
					[6.8, 293.63, 1.8, 0.12], [8.0, 329.63, 1.4, 0.10]],
		},
}

## 渲染一段循环的浮点采样，供 build_loop 打包成 WAV，测试也直接读它。
func render_samples(key: String) -> PackedFloat32Array:
	var spec: Dictionary = LOOPS.get(key, {})
	var out := PackedFloat32Array()
	if spec.is_empty():
		return out
	var dur := float(spec["dur"])
	var n := int(round(dur * float(SAMPLE_RATE)))
	out.resize(n)
	for part in spec["drone"]:
		_add_drone(out, float(part[0]), float(part[1]), float(part[2]), dur)
	for note in spec["notes"]:
		_add_pluck(out, float(note[0]), float(note[1]), float(note[2]), float(note[3]))
	return out


func build_loop(key: String) -> AudioStreamWAV:
	var samples := render_samples(key)
	if samples.is_empty():
		return null
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	var peak := 0.0001
	for v in samples:
		peak = maxf(peak, absf(v))
	## 归一到 0.32 再写 PCM16：留足余量，叠到音效上也不劈。
	var gain := 0.32 / peak
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i] * gain, -1.0, 1.0) * 32767.0))
	wav.data = data
	## 整段首尾相接：循环点因此听不出接缝。
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples.size()
	return wav


## 铺底长音：基音 + 弱八度，加一层慢呼吸的幅度起伏，呼吸次数同样取整。
func _add_drone(buf: PackedFloat32Array, freq: float, amp: float,
		breath_hz: float, dur: float) -> void:
	var f := _tuned(freq, dur)
	var breath_cycles := maxi(1, int(round(breath_hz * dur)))
	var rate := float(SAMPLE_RATE)
	for i in buf.size():
		var t := float(i) / rate
		var breath := 0.72 + 0.28 * sin(TAU * float(breath_cycles) * t / dur)
		buf[i] += amp * breath * (sin(TAU * f * t) + 0.28 * sin(TAU * 2.0 * f * t))


## 拨弦：微攻击 + 指数衰减，二次泛音给一点亮度。
func _add_pluck(buf: PackedFloat32Array, at: float, freq: float,
		length: float, amp: float) -> void:
	if length <= 0.0 or amp <= 0.0:
		return
	var f := _tuned(freq, length)
	var rate := float(SAMPLE_RATE)
	var start := int(round(at * rate))
	var count := mini(buf.size() - start, int(round(length * rate)))
	if count <= 0:
		return
	var decay := 5.5 / length
	var attack := maxf(0.004, length * 0.02)
	for i in count:
		var t := float(i) / rate
		var env := exp(-decay * t)
		if t < attack:
			env *= t / attack
		buf[start + i] += amp * env * (sin(TAU * f * t) + 0.30 * sin(TAU * 2.0 * f * t))


## 把频率调成在给定长度内走完整数个周期，误差远小于人耳能听出的音高偏移。
func _tuned(freq: float, dur: float) -> float:
	var cycles := maxf(1.0, round(freq * dur))
	return cycles / dur
