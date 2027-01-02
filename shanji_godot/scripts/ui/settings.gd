extends Node

## 设置单例（autoload: Settings）：皮肤选择与声音开关的落盘处。
## 只依赖 ConfigFile 和纯数据的 Skins——Sfx / Music 反过来订阅这里，
## 这样「谁读设置」永远指向下游，测试里也能单独把这类建起来。

signal settings_changed(key: String)

const PATH := "user://settings.cfg"
const SECTION := "ui"

var table_skin := Skins.DEFAULT_TABLE
var card_skin := Skins.DEFAULT_CARD
var sfx_enabled := true
## 线性音量 0..1，交给 AudioStreamPlayer 前再转 dB。
## 出牌/对局音（含【肘】那类语音）与界面按键音分开两档：
## 语音的响度和合成音差着一个量级，玩家通常只想压语音，不想把点击也弄哑。
var sfx_play_volume := 0.8
var sfx_ui_volume := 0.8
var music_enabled := true
var music_volume := 0.45
## 操作时限秒数：0 = 不限制。轮到自己却迟迟不动时，
## 单机牌桌真的代玩家收尾（放弃响应 / 弃牌 / 结束回合）。
## 联机时秒数由服务器的托管时间决定，这里只当显示，改服务器启动参数才能变。
var prompt_seconds := 60
var bot_step_seconds := 0.7
## 新手模式：对局中显示更详细的阶段说明与操作提示。
var novice_mode := false
## 隐藏对局日志：牌桌右侧日志面板不显示。
var hide_log := false
## 对局回放保留局数（个人档案里可看最近 N 局）。
var replay_keep := 5

## 一分钟左右最贴合「走神了但没离席」，太短会让玩家觉得被催。
const PROMPT_CHOICES := [0, 30, 60, 90, 120]
const REPLAY_CHOICES := [1, 3, 5, 10, 20]


func _ready() -> void:
	load_settings()
	Skins.set_current(table_skin, card_skin)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		## 首次运行没有存档，直接用默认值，不算错误。
		return
	table_skin = Skins.normalize_table(str(cfg.get_value(SECTION, "table_skin", table_skin)))
	card_skin = Skins.normalize_card(str(cfg.get_value(SECTION, "card_skin", card_skin)))
	sfx_enabled = bool(cfg.get_value(SECTION, "sfx_enabled", sfx_enabled))
	sfx_play_volume = _clampf(float(cfg.get_value(SECTION, "sfx_play_volume", sfx_play_volume)))
	sfx_ui_volume = _clampf(float(cfg.get_value(SECTION, "sfx_ui_volume", sfx_ui_volume)))
	music_enabled = bool(cfg.get_value(SECTION, "music_enabled", music_enabled))
	music_volume = _clampf(float(cfg.get_value(SECTION, "music_volume", music_volume)))
	bot_step_seconds = _bot_delay(float(cfg.get_value(SECTION, "bot_step_seconds", 0.7)))
	prompt_seconds = _prompt_seconds(int(cfg.get_value(SECTION, "prompt_seconds", prompt_seconds)))
	novice_mode = bool(cfg.get_value(SECTION, "novice_mode", novice_mode))
	hide_log = bool(cfg.get_value(SECTION, "hide_log", hide_log))
	replay_keep = _replay_keep(int(cfg.get_value(SECTION, "replay_keep", replay_keep)))
	Skins.set_current(table_skin, card_skin)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "table_skin", table_skin)
	cfg.set_value(SECTION, "card_skin", card_skin)
	cfg.set_value(SECTION, "sfx_enabled", sfx_enabled)
	cfg.set_value(SECTION, "sfx_play_volume", sfx_play_volume)
	cfg.set_value(SECTION, "sfx_ui_volume", sfx_ui_volume)
	cfg.set_value(SECTION, "music_enabled", music_enabled)
	cfg.set_value(SECTION, "music_volume", music_volume)
	cfg.set_value(SECTION, "prompt_seconds", prompt_seconds)
	cfg.set_value(SECTION, "bot_step_seconds", bot_step_seconds)
	cfg.set_value(SECTION, "novice_mode", novice_mode)
	cfg.set_value(SECTION, "hide_log", hide_log)
	cfg.set_value(SECTION, "replay_keep", replay_keep)
	cfg.save(PATH)


func set_table_skin(id: String) -> void:
	var normalized := Skins.normalize_table(id)
	if normalized == table_skin:
		return
	table_skin = normalized
	Skins.set_current_table(table_skin)
	_emit("table_skin")


func set_card_skin(id: String) -> void:
	var normalized := Skins.normalize_card(id)
	if normalized == card_skin:
		return
	card_skin = normalized
	Skins.set_current_card(card_skin)
	_emit("card_skin")


func set_sfx_enabled(on: bool) -> void:
	if on == sfx_enabled:
		return
	sfx_enabled = on
	_emit("sfx_enabled")


func set_sfx_play_volume(v: float) -> void:
	var clamped := _clampf(v)
	if is_equal_approx(clamped, sfx_play_volume):
		return
	sfx_play_volume = clamped
	_emit("sfx_play_volume")


func set_sfx_ui_volume(v: float) -> void:
	var clamped := _clampf(v)
	if is_equal_approx(clamped, sfx_ui_volume):
		return
	sfx_ui_volume = clamped
	_emit("sfx_ui_volume")


func set_music_enabled(on: bool) -> void:
	if on == music_enabled:
		return
	music_enabled = on
	_emit("music_enabled")


func set_music_volume(v: float) -> void:
	var clamped := _clampf(v)
	if is_equal_approx(clamped, music_volume):
		return
	music_volume = clamped
	_emit("music_volume")


func _bot_delay(value: float) -> float:
	return roundf(clampf(value, 0.1, 3.0) * 10.0) / 10.0


func set_bot_step_seconds(value: float) -> void:
	var seconds := _bot_delay(value)
	if is_equal_approx(seconds, bot_step_seconds):
		return
	bot_step_seconds = seconds
	_emit("bot_step_seconds")


func set_prompt_seconds(v: int) -> void:
	var normalized := _prompt_seconds(v)
	if normalized == prompt_seconds:
		return
	prompt_seconds = normalized
	_emit("prompt_seconds")


## 只认菜单里给的那几档，存档被手改成别的数字就退回默认值。
func _prompt_seconds(v: int) -> int:
	return v if PROMPT_CHOICES.has(v) else 60


func set_novice_mode(on: bool) -> void:
	if on == novice_mode:
		return
	novice_mode = on
	_emit("novice_mode")


func set_hide_log(on: bool) -> void:
	if on == hide_log:
		return
	hide_log = on
	_emit("hide_log")


func set_replay_keep(v: int) -> void:
	var normalized := _replay_keep(v)
	if normalized == replay_keep:
		return
	replay_keep = normalized
	_emit("replay_keep")


func _replay_keep(v: int) -> int:
	return v if REPLAY_CHOICES.has(v) else 5


func _emit(key: String) -> void:
	save_settings()
	settings_changed.emit(key)


func _clampf(v: float) -> float:
	return clampf(v, 0.0, 1.0)
