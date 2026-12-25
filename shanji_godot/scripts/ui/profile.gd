extends Node

## 个人档案（autoload: Profile）：单机战绩与玩家昵称的落盘处。
## 只统计单机对局；联机由服务器说话，这里不掺和。
## 各小模式分开记账，个人档案页同时给出合计。
## 身份胜场按「主公 / 忠臣 / 反贼 / 内奸」四种身份分别统计，大乱斗没有身份。
## 也记录造成伤害与治疗（实际回复的体力）。

signal profile_changed

const PATH := "user://profile.cfg"
const SECTION := "profile"
## 玩家头像：内置头像取武将头像（头部附近的正方形裁切），也可自定义一张图片。
## 自定义图片落盘成 PNG，只保留最近一次选择。
const AVATAR_CUSTOM_PATH := "user://avatar_custom.png"
const DEFAULT_AVATAR_HERO := "刘备"
## 个别环境（受控文件夹/权限异常）可能写不了 user://：自动退回 exe 同目录存档，
## 读取时两边都找，避免改完名字/头像一重启就丢。
const FALLBACK_FILE_NAME := "山鸡杀存档.cfg"
const FALLBACK_AVATAR_NAME := "山鸡杀头像.png"
const MODE_ORDER := ["identity", "team_open", "team_hidden", "brawl"]
const MODE_LABELS := {
	"identity": "身份局",
	"team_open": "2V2 明牌",
	"team_hidden": "2V2 谜底",
	"brawl": "大乱斗",
}
const ROLE_ORDER := ["主公", "忠臣", "反贼", "内奸"]

const NAME_LIMIT := 16
var _han := RegEx.create_from_string(r"\p{Han}")
var _spaces := RegEx.create_from_string(r"(*UCP)\s{2,}")
var _edges := RegEx.create_from_string(r"(*UCP)^\s+|\s+$")
var player_name := "玩家"
var nickname_set := false
var avatar_hero := DEFAULT_AVATAR_HERO
var avatar_custom := false
var last_save_ok := true
var last_save_attempted := false
var _active_path := PATH
var _using_fallback := false
var _modes: Dictionary = {}


func _ready() -> void:
	load_profile()


func _fallback_path() -> String:
	var dir := OS.get_executable_path().get_base_dir()
	if dir == "":
		return ""
	return dir.path_join(FALLBACK_FILE_NAME)


func _fallback_avatar_path() -> String:
	var dir := OS.get_executable_path().get_base_dir()
	if dir == "":
		return ""
	return dir.path_join(FALLBACK_AVATAR_NAME)


## 当前自定义头像文件的实际路径（优先与存档同一处的文件，找不到再找另一边）。
func avatar_file_path() -> String:
	var fb := _fallback_avatar_path()
	var order: Array = [fb, AVATAR_CUSTOM_PATH] if _using_fallback else [AVATAR_CUSTOM_PATH, fb]
	for p in order:
		if String(p) != "" and FileAccess.file_exists(p):
			return String(p)
	return AVATAR_CUSTOM_PATH


func save_status_text() -> String:
	if not last_save_attempted:
		return "自动保存"
	if not last_save_ok:
		return "保存失败：存档目录不可写"
	if _using_fallback:
		return "已保存（游戏目录）"
	return "已保存"


func load_profile() -> void:
	_modes.clear()
	player_name = "玩家"
	nickname_set = false
	var cfg := ConfigFile.new()
	var loaded_path := ""
	if cfg.load(PATH) == OK:
		loaded_path = PATH
	else:
		var fb := _fallback_path()
		if fb != "" and fb != PATH and cfg.load(fb) == OK:
			loaded_path = fb
	_active_path = loaded_path if loaded_path != "" else PATH
	_using_fallback = loaded_path != "" and loaded_path == _fallback_path()
	if loaded_path != "":
		player_name = str(cfg.get_value(SECTION, "player_name", player_name)).strip_edges()
		if player_name.strip_edges() == "":
			player_name = "玩家"
		else:
			nickname_set = bool(cfg.get_value(SECTION, "nickname_set", player_name != "玩家"))
		avatar_hero = str(cfg.get_value(SECTION, "avatar_hero", avatar_hero))
		avatar_custom = bool(cfg.get_value(SECTION, "avatar_custom", avatar_custom))
		if HeroData.get_hero(avatar_hero).is_empty():
			avatar_hero = DEFAULT_AVATAR_HERO
		if avatar_custom and not FileAccess.file_exists(avatar_file_path()):
			avatar_custom = false
		for key in MODE_ORDER:
			_modes[key] = _read_mode(cfg, key)
	for key in MODE_ORDER:
		if not _modes.has(key):
			_modes[key] = _empty_mode()


func save_profile() -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "player_name", player_name)
	cfg.set_value(SECTION, "nickname_set", nickname_set)
	cfg.set_value(SECTION, "avatar_hero", avatar_hero)
	cfg.set_value(SECTION, "avatar_custom", avatar_custom)
	for key in MODE_ORDER:
		var m: Dictionary = _modes.get(key, _empty_mode())
		var sec := "mode_" + String(key)
		cfg.set_value(sec, "matches", int(m.get("matches", 0)))
		cfg.set_value(sec, "wins", int(m.get("wins", 0)))
		cfg.set_value(sec, "damage", int(m.get("damage", 0)))
		cfg.set_value(sec, "healing", int(m.get("healing", 0)))
		var roles: Dictionary = m.get("wins_by_role", {})
		var losses: Dictionary = m.get("losses_by_role", {})
		for role in ROLE_ORDER:
			cfg.set_value(sec, "win_" + String(role), int(roles.get(role, 0)))
			cfg.set_value(sec, "lose_" + String(role), int(losses.get(role, 0)))
	last_save_attempted = true
	var err := cfg.save(PATH)
	if err == OK:
		_active_path = PATH
		_using_fallback = false
		last_save_ok = true
		return true
	var fb := _fallback_path()
	if fb != "" and fb != PATH and cfg.save(fb) == OK:
		_active_path = fb
		_using_fallback = true
		last_save_ok = true
		return true
	last_save_ok = false
	return false


func configure_nickname_input(edit: LineEdit) -> void:
	edit.caret_blink = true
	edit.caret_blink_interval = 0.5
	edit.text_changed.connect(func(value: String) -> void:
		var merged := _spaces.sub(value, " ", true)
		if merged != value:
			# 从光标前的内容计算新位置，避免在昵称中间粘贴后跳到末尾。
			var prefix := value.left(edit.caret_column)
			edit.text = merged
			edit.caret_column = _spaces.sub(prefix, " ", true).length()
	)


func clean_nickname(value: String) -> String:
	var trimmed := _edges.sub(value.strip_edges(), "", true)
	return _spaces.sub(trimmed, " ", true)


func nickname_error(value: String) -> String:
	var clean := clean_nickname(value)
	if clean.is_empty():
		return "昵称不能为空"
	# 每个字符先计一格，汉字额外计一格。超长时保留输入，绝不截断。
	if clean.length() > NAME_LIMIT or clean.length() + _han.search_all(clean).size() > NAME_LIMIT:
		return "昵称长度超过限制"
	return ""


func set_player_name(new_name: String) -> bool:
	var clean := clean_nickname(new_name)
	if not nickname_error(clean).is_empty():
		return false
	if clean == player_name and nickname_set and last_save_ok:
		return true
	var previous := player_name
	var was_set := nickname_set
	player_name = clean
	nickname_set = true
	if not save_profile():
		player_name = previous
		nickname_set = was_set
		return false
	profile_changed.emit()
	return true


## 选内置武将头像：传空名/未知名直接忽略；选完清掉自定义头像开关。
func set_avatar_hero(hero: String) -> bool:
	if hero == "" or HeroData.get_hero(hero).is_empty():
		return false
	if avatar_hero == hero and not avatar_custom:
		return last_save_ok
	avatar_hero = hero
	avatar_custom = false
	var ok := save_profile()
	profile_changed.emit()
	return ok


## 选自定义头像图片：统一转成 PNG 存进 user://（失败时退回 exe 同目录），返回是否写盘成功。
func set_avatar_image(image: Image) -> bool:
	if image == null or image.is_empty():
		return false
	var img := image.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var err := img.save_png(AVATAR_CUSTOM_PATH)
	if err != OK:
		var fb := _fallback_avatar_path()
		if fb != "":
			err = img.save_png(fb)
	if err != OK:
		last_save_attempted = true
		last_save_ok = false
		return false
	avatar_custom = true
	var ok := save_profile()
	profile_changed.emit()
	return ok


func _empty_mode() -> Dictionary:
	return {"matches": 0, "wins": 0, "damage": 0, "healing": 0,
			"wins_by_role": {}, "losses_by_role": {}}


func _read_mode(cfg: ConfigFile, key: String) -> Dictionary:
	var sec := "mode_" + String(key)
	var out := _empty_mode()
	out["matches"] = maxi(0, int(cfg.get_value(sec, "matches", 0)))
	out["wins"] = maxi(0, int(cfg.get_value(sec, "wins", 0)))
	out["damage"] = maxi(0, int(cfg.get_value(sec, "damage", 0)))
	out["healing"] = maxi(0, int(cfg.get_value(sec, "healing", 0)))
	var roles := {}
	var losses := {}
	for role in ROLE_ORDER:
		roles[role] = maxi(0, int(cfg.get_value(sec, "win_" + String(role), 0)))
		losses[role] = maxi(0, int(cfg.get_value(sec, "lose_" + String(role), 0)))
	out["wins_by_role"] = roles
	out["losses_by_role"] = losses
	return out


func mode_data(mode_key: String) -> Dictionary:
	return (_modes.get(mode_key, _empty_mode()) as Dictionary).duplicate(true)


func mode_label(mode_key: String) -> String:
	return String(MODE_LABELS.get(mode_key, mode_key))


func record_single_game(mode_key: String, won: bool, role: String,
		damage: int, healing: int) -> void:
	if not MODE_ORDER.has(mode_key):
		mode_key = "identity"
	var m: Dictionary = _modes.get(mode_key, _empty_mode())
	m["matches"] = int(m.get("matches", 0)) + 1
	if won:
		m["wins"] = int(m.get("wins", 0)) + 1
	if ROLE_ORDER.has(role):
		var bucket := "wins_by_role" if won else "losses_by_role"
		var roles: Dictionary = m.get(bucket, {})
		roles[role] = int(roles.get(role, 0)) + 1
		m[bucket] = roles
	m["damage"] = int(m.get("damage", 0)) + maxi(0, damage)
	m["healing"] = int(m.get("healing", 0)) + maxi(0, healing)
	_modes[mode_key] = m
	save_profile()
	profile_changed.emit()


func totals() -> Dictionary:
	var out := _empty_mode()
	var total_roles := {}
	var total_losses := {}
	for role in ROLE_ORDER:
		total_roles[role] = 0
		total_losses[role] = 0
	for key in MODE_ORDER:
		var m: Dictionary = _modes.get(key, _empty_mode())
		out["matches"] = int(out["matches"]) + int(m.get("matches", 0))
		out["wins"] = int(out["wins"]) + int(m.get("wins", 0))
		out["damage"] = int(out["damage"]) + int(m.get("damage", 0))
		out["healing"] = int(out["healing"]) + int(m.get("healing", 0))
		var roles: Dictionary = m.get("wins_by_role", {})
		for role in ROLE_ORDER:
			total_roles[role] = int(total_roles.get(role, 0)) + int(roles.get(role, 0))
		var losses: Dictionary = m.get("losses_by_role", {})
		for role in ROLE_ORDER:
			total_losses[role] = int(total_losses.get(role, 0)) + int(losses.get(role, 0))
	out["wins_by_role"] = total_roles
	out["losses_by_role"] = total_losses
	return out
