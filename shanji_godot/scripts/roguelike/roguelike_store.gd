extends RefCounted
class_name RoguelikeStore

## 肉鸽仓库持久化。
## 局内装备放背包（RoguelikeSim.backpack），离开/通关后带出到仓库；
## user:// 写不了时自动退回 exe 同目录的「山鸡杀仓库.json」。

const DEFAULT_PATH := "user://roguelike_store.json"
const FALLBACK_FILE := "山鸡杀仓库.json"

var base_path := DEFAULT_PATH
var fallback_path := ""
var _uid_counter := 0


func _fallback_path() -> String:
	if fallback_path != "":
		return fallback_path
	var exe_dir := OS.get_executable_path().get_base_dir()
	if exe_dir == "":
		return ""
	return exe_dir.path_join(FALLBACK_FILE)


func _search_paths() -> Array:
	var out: Array = [base_path]
	if base_path == DEFAULT_PATH or fallback_path != "":
		var fb := _fallback_path()
		if fb != "" and not out.has(fb):
			out.append(fb)
	return out


func _abs_path(path: String) -> String:
	return ProjectSettings.globalize_path(path)


func _ensure_parent_dir(path: String) -> bool:
	var abs := _abs_path(path)
	var dir := abs.get_base_dir()
	if dir == "" or DirAccess.dir_exists_absolute(dir):
		return true
	return DirAccess.make_dir_recursive_absolute(dir) == OK


func _read_file(path: String) -> Array:
	var abs := _abs_path(path)
	if not FileAccess.file_exists(abs):
		return []
	var f := FileAccess.open(abs, FileAccess.READ)
	if f == null:
		return []
	var raw = JSON.parse_string(f.get_as_text())
	f.close()
	if raw is Dictionary:
		var items = (raw as Dictionary).get("items", [])
		if items is Array:
			var out: Array = []
			for it in items:
				if it is Dictionary and not (it as Dictionary).is_empty():
					out.append((it as Dictionary).duplicate(true))
			return out
	elif raw is Array:
		var out2: Array = []
		for it in raw:
			if it is Dictionary and not (it as Dictionary).is_empty():
				out2.append((it as Dictionary).duplicate(true))
		return out2
	return []


## 读取所有候选路径并合并（按 uid 去重）。
func load_items() -> Array:
	var seen := {}
	var out: Array = []
	for p in _search_paths():
		for it in _read_file(String(p)):
			var uid := String((it as Dictionary).get("uid", ""))
			if uid != "":
				if seen.has(uid):
					continue
				seen[uid] = true
			out.append(it)
	return out


func save_items(items: Array) -> bool:
	var clean: Array = []
	for it in items:
		if it is Dictionary and not (it as Dictionary).is_empty():
			var copy: Dictionary = (it as Dictionary).duplicate(true)
			if String(copy.get("uid", "")) == "":
				copy["uid"] = new_uid()
			clean.append(copy)
	var text := JSON.stringify({"version": 1, "items": clean}, "  ")
	for p in _search_paths():
		var path := String(p)
		if not _ensure_parent_dir(path):
			continue
		var f := FileAccess.open(_abs_path(path), FileAccess.WRITE)
		if f == null:
			continue
		f.store_string(text)
		f.close()
		return true
	return false


func add_items(items: Array) -> Array:
	var all := load_items()
	for it in items:
		if not (it is Dictionary) or (it as Dictionary).is_empty():
			continue
		var copy: Dictionary = (it as Dictionary).duplicate(true)
		if String(copy.get("uid", "")) == "":
			copy["uid"] = new_uid()
		all.append(copy)
	save_items(all)
	return all


func remove_uid(uid: String) -> bool:
	var all := load_items()
	var out: Array = []
	var removed := false
	for it in all:
		if String((it as Dictionary).get("uid", "")) == uid:
			removed = true
			continue
		out.append(it)
	if not removed:
		return false
	save_items(out)
	return true


func clear() -> bool:
	return save_items([])


func new_uid() -> String:
	_uid_counter += 1
	return "%d_%d_%d" % [int(Time.get_unix_time_from_system()), _uid_counter, randi() % 100000]
