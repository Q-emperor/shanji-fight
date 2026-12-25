extends Node
## 单机对局回放存储。
##
## 只保存「最近 N 局」（N 来自设置 replay_keep，默认 5，可改 1/3/5/10/20）。
## 每局一个 JSON 文件放在 user://replays/ 下，索引另存 index.cfg；超过上限时
## 从最旧的开始删。存档目录只存单机回放，不碰联机协议。
##
## 个别环境（受控文件夹/权限异常）写不了 user://：与 Profile 一样自动退回
## exe 同目录的「山鸡杀回放」目录，读取时两个目录合并（按 id 去重、新的在前）。

const INDEX_FILE := "index.cfg"
const SECTION := "replays"
const MAX_STATES := 2500
const DEFAULT_BASE := "user://replays"
const FALLBACK_DIR_NAME := "山鸡杀回放"

## 目录可被测试改写，正式运行保持 user://replays。
var base_dir := DEFAULT_BASE
## 回退目录；空串 = exe 同目录/山鸡杀回放（测试可改写）。
var fallback_base_dir := ""


func _ready() -> void:
	var s := get_node_or_null("/root/Settings")
	if s != null and s.has_signal("settings_changed"):
		s.connect("settings_changed", _on_settings_changed)


func _on_settings_changed(key: String) -> void:
	if key == "replay_keep":
		trim_to_keep()


func _fallback_dir() -> String:
	if fallback_base_dir != "":
		return fallback_base_dir
	var exe_dir := OS.get_executable_path().get_base_dir()
	if exe_dir == "":
		return ""
	return exe_dir.path_join(FALLBACK_DIR_NAME)


## 实际参与读写的目录：正常时 user://replays → exe 同目录兜底；
## 测试改写 base_dir 时只用该目录，除非显式给了 fallback_base_dir。
func _search_dirs() -> Array:
	var out: Array = [base_dir]
	if base_dir == DEFAULT_BASE or fallback_base_dir != "":
		var fb := _fallback_dir()
		if fb != "" and not out.has(fb):
			out.append(fb)
	return out


func _abs_path(path: String) -> String:
	return ProjectSettings.globalize_path(path)


func _ensure_dir_in(dir: String) -> bool:
	var abs := _abs_path(dir)
	if DirAccess.dir_exists_absolute(abs):
		return true
	return DirAccess.make_dir_recursive_absolute(abs) == OK


func _exists(path: String) -> bool:
	return FileAccess.file_exists(_abs_path(path))


func _remove(path: String) -> void:
	var abs := _abs_path(path)
	if FileAccess.file_exists(abs):
		DirAccess.remove_absolute(abs)


func _load_index_from(dir: String) -> Array:
	var cfg := ConfigFile.new()
	if cfg.load(dir.path_join(INDEX_FILE)) != OK:
		return []
	var raw = cfg.get_value(SECTION, "items", [])
	if raw is Array:
		return (raw as Array).duplicate(true)
	return []


func _save_index_to(dir: String, items: Array) -> bool:
	if not _ensure_dir_in(dir):
		return false
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "items", items)
	return cfg.save(dir.path_join(INDEX_FILE)) == OK


## 合并所有候选目录的索引，过滤缺文件/重复项，按 saved_at 新→旧排序。
## 返回 [{dir, item, seq}]。
func _all_entries() -> Array:
	var seen := {}
	var out: Array = []
	var seq := 0
	for dir in _search_dirs():
		for item in _load_index_from(String(dir)):
			if not (item is Dictionary):
				continue
			var d: Dictionary = item
			var id := String(d.get("id", ""))
			var f := String(d.get("file", ""))
			if id == "" or f == "" or seen.has(id):
				continue
			if not _exists(String(dir).path_join(f)):
				continue
			seen[id] = true
			out.append({"dir": String(dir), "item": d, "seq": seq})
			seq += 1
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := int((a["item"] as Dictionary).get("saved_at", 0))
		var sb := int((b["item"] as Dictionary).get("saved_at", 0))
		if sa != sb:
			return sa > sb
		return int(a["seq"]) < int(b["seq"])
	)
	return out


## 设置改小了保留局数：立即按新上限清理旧文件。
func trim_to_keep() -> void:
	var all := _all_entries()
	var keep := _keep_count()
	if all.size() <= keep:
		return
	var kept_by_dir := {}
	for i in range(all.size()):
		var e: Dictionary = all[i]
		var dir := String(e["dir"])
		var item: Dictionary = e["item"]
		if i < keep:
			if not kept_by_dir.has(dir):
				kept_by_dir[dir] = []
			(kept_by_dir[dir] as Array).append(item)
		else:
			_remove(dir.path_join(String(item.get("file", ""))))
	for dir in _search_dirs():
		var dname := String(dir)
		_save_index_to(dname, kept_by_dir.get(dname, []))


func _keep_count() -> int:
	var s: Node = get_node_or_null("/root/Settings")
	var keep := 5
	if s != null:
		keep = int(s.get("replay_keep"))
	return clampi(keep, 1, 50)


## 返回所有有效回放的元数据，最新的在前。
func list_replays() -> Array:
	var out: Array = []
	for e in _all_entries():
		out.append((e["item"] as Dictionary))
	return out


## 保存一局回放，返回回放 id；失败返回空串。
func save_replay(replay: Dictionary) -> String:
	var ts := int(Time.get_unix_time_from_system())
	var id := "r%d_%d" % [ts, randi() % 100000]
	var file_name := id + ".json"
	var data: Dictionary = replay.duplicate(true)
	data["id"] = id
	data["saved_at"] = ts
	var saved_dir := ""
	for dir in _search_dirs():
		var dname := String(dir)
		if not _ensure_dir_in(dname):
			continue
		var f := FileAccess.open(dname.path_join(file_name), FileAccess.WRITE)
		if f == null:
			continue
		f.store_string(JSON.stringify(data))
		f.close()
		saved_dir = dname
		break
	if saved_dir == "":
		return ""

	var items := _load_index_from(saved_dir)
	var entry := {
		"id": id,
		"file": file_name,
		"saved_at": ts,
		"time": String(data.get("time", "")),
		"mode": String(data.get("mode", "identity")),
		"mode_label": String(data.get("mode_label", "")),
		"hero": String(data.get("hero", "")),
		"player_name": String(data.get("player_name", "")),
		"role": String(data.get("role", "")),
		"won": bool(data.get("won", false)),
		"turns": int(data.get("turns", 0)),
		"steps": (data.get("states", []) as Array).size(),
	}
	items.push_front(entry)
	if not _save_index_to(saved_dir, items):
		_remove(saved_dir.path_join(file_name))
		return ""
	trim_to_keep()
	return id


## 读取一局回放；不存在或损坏时返回空字典。
func load_replay(id: String) -> Dictionary:
	for e in _all_entries():
		var item: Dictionary = e["item"]
		if String(item.get("id", "")) != id:
			continue
		var path := String(e["dir"]).path_join(String(item.get("file", "")))
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return {}
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if parsed is Dictionary:
			return parsed
		return {}
	return {}


func delete_replay(id: String) -> void:
	for dir in _search_dirs():
		var dname := String(dir)
		var items := _load_index_from(dname)
		var kept: Array = []
		var changed := false
		for item in items:
			if item is Dictionary and String((item as Dictionary).get("id", "")) == id:
				var f := String((item as Dictionary).get("file", ""))
				if f != "":
					_remove(dname.path_join(f))
				changed = true
			else:
				kept.append(item)
		if changed:
			_save_index_to(dname, kept)


func clear_all() -> void:
	for dir in _search_dirs():
		var dname := String(dir)
		for item in _load_index_from(dname):
			if not (item is Dictionary):
				continue
			var f := String((item as Dictionary).get("file", ""))
			if f != "":
				_remove(dname.path_join(f))
		_save_index_to(dname, [])
