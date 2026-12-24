extends Node
## 单机对局回放存储。
##
## 只保存「最近 N 局」（N 来自设置 replay_keep，默认 5，可改 1/3/5/10/20）。
## 每局一个 JSON 文件放在 user://replays/ 下，索引另存 index.cfg；超过上限时
## 从最旧的开始删。存档目录只存单机回放，不碰联机协议。

const INDEX_FILE := "index.cfg"
const SECTION := "replays"
const MAX_STATES := 2500

## 目录可被测试改写，正式运行保持 user://replays。
var base_dir := "user://replays"


func _ready() -> void:
	var s := get_node_or_null("/root/Settings")
	if s != null and s.has_signal("settings_changed"):
		s.connect("settings_changed", _on_settings_changed)


func _on_settings_changed(key: String) -> void:
	if key == "replay_keep":
		trim_to_keep()


## 设置改小了保留局数：立即按新上限清理旧文件。
func trim_to_keep() -> void:
	var items := _load_index()
	var keep := _keep_count()
	if items.size() <= keep:
		return
	while items.size() > keep:
		var old: Dictionary = items.pop_back()
		var old_file := String(old.get("file", ""))
		if old_file != "":
			var abs := ProjectSettings.globalize_path(_file_path(old_file))
			if FileAccess.file_exists(abs):
				DirAccess.remove_absolute(abs)
	_save_index(items)


func _absolute_dir() -> String:
	return ProjectSettings.globalize_path(base_dir)


func _index_path() -> String:
	return base_dir.path_join(INDEX_FILE)


func _file_path(file_name: String) -> String:
	return base_dir.path_join(file_name)


func _ensure_dir() -> bool:
	var abs := _absolute_dir()
	if DirAccess.dir_exists_absolute(abs):
		return true
	return DirAccess.make_dir_recursive_absolute(abs) == OK


func _keep_count() -> int:
	var s: Node = get_node_or_null("/root/Settings")
	var keep := 5
	if s != null:
		keep = int(s.get("replay_keep"))
	return clampi(keep, 1, 50)


func _load_index() -> Array:
	var cfg := ConfigFile.new()
	if cfg.load(_index_path()) != OK:
		return []
	var raw = cfg.get_value(SECTION, "items", [])
	if raw is Array:
		return (raw as Array).duplicate(true)
	return []


func _save_index(items: Array) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "items", items)
	cfg.save(_index_path())


## 返回所有有效回放的元数据，最新的在前。
func list_replays() -> Array:
	var out: Array = []
	for item in _load_index():
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		var f := String(d.get("file", ""))
		if f == "" or not FileAccess.file_exists(_file_path(f)):
			continue
		out.append(d)
	return out


## 保存一局回放，返回回放 id；失败返回空串。
func save_replay(replay: Dictionary) -> String:
	if not _ensure_dir():
		return ""
	var ts := int(Time.get_unix_time_from_system())
	var id := "r%d_%d" % [ts, randi() % 100000]
	var file_name := id + ".json"
	var data: Dictionary = replay.duplicate(true)
	data["id"] = id
	data["saved_at"] = ts
	var f := FileAccess.open(_file_path(file_name), FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(JSON.stringify(data))
	f.close()

	var items := _load_index()
	var entry := {
		"id": id,
		"file": file_name,
		"saved_at": ts,
		"time": String(data.get("time", "")),
		"mode": String(data.get("mode", "identity")),
		"mode_label": String(data.get("mode_label", "")),
		"hero": String(data.get("hero", "")),
		"player_name": String(data.get("player_name", "")),
		"won": bool(data.get("won", false)),
		"turns": int(data.get("turns", 0)),
		"steps": (data.get("states", []) as Array).size(),
	}
	items.push_front(entry)
	var keep := _keep_count()
	while items.size() > keep:
		var old: Dictionary = items.pop_back()
		var old_file := String(old.get("file", ""))
		if old_file != "":
			var abs := ProjectSettings.globalize_path(_file_path(old_file))
			if FileAccess.file_exists(abs):
				DirAccess.remove_absolute(abs)
	_save_index(items)
	return id


## 读取一局回放；不存在或损坏时返回空字典。
func load_replay(id: String) -> Dictionary:
	for item in _load_index():
		if String(item.get("id", "")) != id:
			continue
		var f := FileAccess.open(_file_path(String(item.get("file", ""))), FileAccess.READ)
		if f == null:
			return {}
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if parsed is Dictionary:
			return parsed
		return {}
	return {}


func delete_replay(id: String) -> void:
	var items := _load_index()
	var kept: Array = []
	for item in items:
		if String(item.get("id", "")) == id:
			var files: Array = []
			for key in ["file"]:
				files.append(String(item.get(key, "")))
			for file_name in files:
				if file_name == "":
					continue
				var abs := ProjectSettings.globalize_path(_file_path(file_name))
				if FileAccess.file_exists(abs):
					DirAccess.remove_absolute(abs)
		else:
			kept.append(item)
	_save_index(kept)


func clear_all() -> void:
	for item in _load_index():
		var abs := ProjectSettings.globalize_path(_file_path(String(item.get("file", ""))))
		if FileAccess.file_exists(abs):
			DirAccess.remove_absolute(abs)
	_save_index([])
