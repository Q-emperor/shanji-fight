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
const MODE_ORDER := ["identity", "team_open", "team_hidden", "brawl"]
const MODE_LABELS := {
	"identity": "身份局",
	"team_open": "2V2 明牌",
	"team_hidden": "2V2 谜底",
	"brawl": "大乱斗",
}
const ROLE_ORDER := ["主公", "忠臣", "反贼", "内奸"]

var player_name := "玩家"
var avatar_hero := DEFAULT_AVATAR_HERO
var avatar_custom := false
var _modes: Dictionary = {}


func _ready() -> void:
	load_profile()


func load_profile() -> void:
	_modes.clear()
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		player_name = str(cfg.get_value(SECTION, "player_name", player_name))
		if player_name.strip_edges() == "":
			player_name = "玩家"
		avatar_hero = str(cfg.get_value(SECTION, "avatar_hero", avatar_hero))
		avatar_custom = bool(cfg.get_value(SECTION, "avatar_custom", avatar_custom))
		if HeroData.get_hero(avatar_hero).is_empty():
			avatar_hero = DEFAULT_AVATAR_HERO
		if avatar_custom and not FileAccess.file_exists(AVATAR_CUSTOM_PATH):
			avatar_custom = false
		for key in MODE_ORDER:
			_modes[key] = _read_mode(cfg, key)
	for key in MODE_ORDER:
		if not _modes.has(key):
			_modes[key] = _empty_mode()


func save_profile() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "player_name", player_name)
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
		for role in ROLE_ORDER:
			cfg.set_value(sec, "win_" + String(role), int(roles.get(role, 0)))
	cfg.save(PATH)


func set_player_name(new_name: String) -> void:
	var clean := new_name.strip_edges()
	if clean == "":
		clean = "玩家"
	if clean.length() > 16:
		clean = clean.substr(0, 16)
	if clean == player_name:
		return
	player_name = clean
	save_profile()
	profile_changed.emit()


## 选内置武将头像：传空名/未知名直接忽略；选完清掉自定义头像开关。
func set_avatar_hero(hero: String) -> void:
	if hero == "" or HeroData.get_hero(hero).is_empty():
		return
	if avatar_hero == hero and not avatar_custom:
		return
	avatar_hero = hero
	avatar_custom = false
	save_profile()
	profile_changed.emit()


## 选自定义头像图片：统一转成 PNG 存进 user://，返回是否写盘成功。
func set_avatar_image(image: Image) -> bool:
	if image == null or image.is_empty():
		return false
	var img := image.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	if img.save_png(AVATAR_CUSTOM_PATH) != OK:
		return false
	avatar_custom = true
	save_profile()
	profile_changed.emit()
	return true


func _empty_mode() -> Dictionary:
	return {"matches": 0, "wins": 0, "damage": 0, "healing": 0, "wins_by_role": {}}


func _read_mode(cfg: ConfigFile, key: String) -> Dictionary:
	var sec := "mode_" + String(key)
	var out := _empty_mode()
	out["matches"] = maxi(0, int(cfg.get_value(sec, "matches", 0)))
	out["wins"] = maxi(0, int(cfg.get_value(sec, "wins", 0)))
	out["damage"] = maxi(0, int(cfg.get_value(sec, "damage", 0)))
	out["healing"] = maxi(0, int(cfg.get_value(sec, "healing", 0)))
	var roles := {}
	for role in ROLE_ORDER:
		roles[role] = maxi(0, int(cfg.get_value(sec, "win_" + String(role), 0)))
	out["wins_by_role"] = roles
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
			var roles: Dictionary = m.get("wins_by_role", {})
			roles[role] = int(roles.get(role, 0)) + 1
			m["wins_by_role"] = roles
	m["damage"] = int(m.get("damage", 0)) + maxi(0, damage)
	m["healing"] = int(m.get("healing", 0)) + maxi(0, healing)
	_modes[mode_key] = m
	save_profile()
	profile_changed.emit()


func totals() -> Dictionary:
	var out := _empty_mode()
	var total_roles := {}
	for role in ROLE_ORDER:
		total_roles[role] = 0
	for key in MODE_ORDER:
		var m: Dictionary = _modes.get(key, _empty_mode())
		out["matches"] = int(out["matches"]) + int(m.get("matches", 0))
		out["wins"] = int(out["wins"]) + int(m.get("wins", 0))
		out["damage"] = int(out["damage"]) + int(m.get("damage", 0))
		out["healing"] = int(out["healing"]) + int(m.get("healing", 0))
		var roles: Dictionary = m.get("wins_by_role", {})
		for role in ROLE_ORDER:
			total_roles[role] = int(total_roles.get(role, 0)) + int(roles.get(role, 0))
	out["wins_by_role"] = total_roles
	return out
