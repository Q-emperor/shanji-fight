extends RefCounted
class_name RoguelikeStore

## 肉鸽仓库持久化。
## 局内装备放背包（RoguelikeSim.backpack），离开/通关后带出到仓库；
## 大厅的出阵装备与技能预设也保存在同一份存档里。
## user:// 写不了时自动退回 exe 同目录的「山鸡杀仓库.json」。

const DEFAULT_PATH := "user://roguelike_store.json"
const FALLBACK_FILE := "山鸡杀仓库.json"
const DATA := preload("res://scripts/roguelike/roguelike_data.gd")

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


func _read_dict(path: String) -> Dictionary:
	var abs := _abs_path(path)
	if not FileAccess.file_exists(abs):
		return {}
	var f := FileAccess.open(abs, FileAccess.READ)
	if f == null:
		return {}
	var raw = JSON.parse_string(f.get_as_text())
	f.close()
	if raw is Dictionary:
		return raw
	return {}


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


func _read_shards_file(path: String) -> int:
	var raw := _read_dict(path)
	return maxi(0, int(raw.get("relic_shards", 0)))


func load_relic_shards() -> int:
	var best := 0
	for p in _search_paths():
		best = maxi(best, _read_shards_file(String(p)))
	return best


func _clean_loadout(loadout, valid_uids: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {}
	if not (loadout is Dictionary):
		return out
	var seen: Dictionary = {}
	for cid_raw in (loadout as Dictionary).keys():
		var cid := String(cid_raw)
		var slots_raw = (loadout as Dictionary)[cid_raw]
		if not (slots_raw is Dictionary):
			continue
		var slots_out: Dictionary = {}
		for slot_raw in (slots_raw as Dictionary).keys():
			var slot := String(slot_raw)
			var uid := String((slots_raw as Dictionary)[slot_raw])
			if not DATA.EQUIP_SLOTS.has(slot) or uid == "":
				continue
			if seen.has(uid):
				continue
			if not valid_uids.is_empty() and not valid_uids.has(uid):
				continue
			seen[uid] = true
			slots_out[slot] = uid
		if not slots_out.is_empty():
			out[cid] = slots_out
	return out


const PRESET_SLOT_COUNT := 3


func _clean_preset_name(raw, index: int) -> String:
	var nm := str(raw).strip_edges()
	if nm == "":
		return "预设 %d" % (index + 1)
	if nm.length() > 12:
		nm = nm.substr(0, 12)
	return nm


func _clean_preset_slot(src: Dictionary, cid: String, valid_skills: Array, valid_passives: Array, index: int = 0) -> Dictionary:
	var skills: Array = []
	var sk_raw = src.get("skills", null)
	if sk_raw is Array:
		for sid in sk_raw:
			var s := String(sid)
			if valid_skills.has(s) and not skills.has(s) and skills.size() < DATA.MAX_ACTIVE_SKILLS:
				skills.append(s)
	if skills.is_empty():
		skills = DATA.default_skills_for(cid)
	var passives: Array = []
	var ps_raw = src.get("passives", null)
	if ps_raw is Array:
		for pid in ps_raw:
			var pid_s := String(pid)
			if valid_passives.has(pid_s) and not passives.has(pid_s) and passives.size() < DATA.MAX_PASSIVES:
				passives.append(pid_s)
	else:
		passives = DATA.default_passives_for(cid)
	return {"name": _clean_preset_name(src.get("name", ""), index), "skills": skills, "passives": passives}


func _clean_presets(presets) -> Dictionary:
	var out: Dictionary = {}
	if not (presets is Dictionary):
		return out
	for cls in DATA.CLASSES:
		var cid := String(cls.get("id", ""))
		var raw = (presets as Dictionary).get(cid, null)
		if not (raw is Dictionary):
			continue
		var src: Dictionary = raw
		var valid_skills: Array = []
		for sk in DATA.skills_of(cid):
			valid_skills.append(String(sk.get("id", "")))
		var valid_passives: Array = []
		for ps in DATA.passives_of(cid):
			valid_passives.append(String(ps.get("id", "")))
		var slots: Array = []
		var slots_raw = src.get("slots", null)
		if slots_raw is Array:
			for i in PRESET_SLOT_COUNT:
				if i < (slots_raw as Array).size() and (slots_raw as Array)[i] is Dictionary:
					slots.append(_clean_preset_slot((slots_raw as Array)[i] as Dictionary, cid, valid_skills, valid_passives, i))
				else:
					slots.append({
						"name": "预设 %d" % (i + 1),
						"skills": DATA.default_skills_for(cid),
						"passives": DATA.default_passives_for(cid),
					})
		else:
			# 旧存档只有单套：作为预设 1，另外两个预设填默认方案。
			slots.append(_clean_preset_slot(src, cid, valid_skills, valid_passives, 0))
			while slots.size() < PRESET_SLOT_COUNT:
				var si := slots.size()
				slots.append({
					"name": "预设 %d" % (si + 1),
					"skills": DATA.default_skills_for(cid),
					"passives": DATA.default_passives_for(cid),
				})
		var active := clampi(int(src.get("active_slot", 0)), 0, PRESET_SLOT_COUNT - 1)
		var active_slot: Dictionary = slots[active]
		out[cid] = {
			"name": String(active_slot.get("name", "预设 %d" % (active + 1))),
			"skills": (active_slot.get("skills", []) as Array).duplicate(),
			"passives": (active_slot.get("passives", []) as Array).duplicate(),
			"slots": slots,
			"active_slot": active,
		}
	return out


## 出阵装备（按职业）：{ class_id: { slot: uid } }；跨路径按先到先得合并。
func load_loadout() -> Dictionary:
	var merged: Dictionary = {}
	for p in _search_paths():
		var raw := _read_dict(String(p))
		var lo = raw.get("loadout", {})
		if not (lo is Dictionary):
			continue
		for cid_raw in (lo as Dictionary).keys():
			var cid := String(cid_raw)
			if not merged.has(cid):
				merged[cid] = {}
			var slots_raw = (lo as Dictionary)[cid_raw]
			if not (slots_raw is Dictionary):
				continue
			for slot_raw in (slots_raw as Dictionary).keys():
				var slot := String(slot_raw)
				if not (merged[cid] as Dictionary).has(slot):
					var uid := String((slots_raw as Dictionary)[slot_raw])
					if uid != "" and DATA.EQUIP_SLOTS.has(slot):
						(merged[cid] as Dictionary)[slot] = uid
	return _clean_loadout(merged)


func load_skill_presets() -> Dictionary:
	var merged: Dictionary = {}
	for p in _search_paths():
		var raw := _read_dict(String(p))
		var presets = raw.get("skill_presets", {})
		if not (presets is Dictionary):
			continue
		for cid_raw in (presets as Dictionary).keys():
			var cid := String(cid_raw)
			if merged.has(cid):
				continue
			if (presets as Dictionary)[cid_raw] is Dictionary:
				merged[cid] = ((presets as Dictionary)[cid_raw] as Dictionary).duplicate(true)
	return _clean_presets(merged)


## 破局者等级：消耗残片在肉鸽大厅升级（upgrade_break_level）；等级无上限，升级不回退。
func load_break_progress() -> Dictionary:
	var best_level := 1
	var best_progress := 0
	for p in _search_paths():
		var raw := _read_dict(String(p))
		var lv := maxi(1, int(raw.get("break_level", 1)))
		var pr := clampi(int(raw.get("break_progress", 0)), 0, 4)
		if lv > best_level or (lv == best_level and pr > best_progress):
			best_level = lv
			best_progress = pr
	return {"level": best_level, "progress": best_progress}


func _save_state(items: Array, shards: int, loadout, presets, break_level: int = -1, break_progress: int = -1) -> bool:
	var clean: Array = []
	var valid_uids: Dictionary = {}
	for it in items:
		if it is Dictionary and not (it as Dictionary).is_empty():
			var copy: Dictionary = (it as Dictionary).duplicate(true)
			if String(copy.get("uid", "")) == "":
				copy["uid"] = new_uid()
			valid_uids[String(copy.get("uid", ""))] = true
			clean.append(copy)
	if break_level < 0 or break_progress < 0:
		var brk := load_break_progress()
		if break_level < 0:
			break_level = int(brk.get("level", 1))
		if break_progress < 0:
			break_progress = int(brk.get("progress", 0))
	var payload := {
		"version": 4,
		"items": clean,
		"relic_shards": maxi(0, shards),
		"loadout": _clean_loadout(loadout, valid_uids),
		"skill_presets": _clean_presets(presets),
		"break_level": maxi(1, break_level),
		"break_progress": clampi(break_progress, 0, 4),
	}
	var text := JSON.stringify(payload, "  ")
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


func save_items(items: Array) -> bool:
	return _save_state(items, load_relic_shards(), load_loadout(), load_skill_presets())


func save_loadout(loadout: Dictionary) -> bool:
	return _save_state(load_items(), load_relic_shards(), loadout, load_skill_presets())


func save_skill_presets(presets: Dictionary) -> bool:
	return _save_state(load_items(), load_relic_shards(), load_loadout(), presets)


func add_relic_shards(amount: int) -> int:
	if amount <= 0:
		return load_relic_shards()
	var total := load_relic_shards() + amount
	_save_state(load_items(), total, load_loadout(), load_skill_presets())
	return total


## 结算一局：带出的装备入仓，残片入账；破局者等级只能在“破局者”页用残片手动提升。
func record_run_result(items: Array, shard_gain: int, _layers_cleared: int = 0) -> Dictionary:
	var all := load_items()
	for it in items:
		if not (it is Dictionary) or (it as Dictionary).is_empty():
			continue
		var copy: Dictionary = (it as Dictionary).duplicate(true)
		if String(copy.get("uid", "")) == "":
			copy["uid"] = new_uid()
		all.append(copy)
	var shards := load_relic_shards() + maxi(0, shard_gain)
	var brk := load_break_progress()
	var level := int(brk.get("level", 1))
	var progress := int(brk.get("progress", 0))
	var ok := _save_state(all, shards, load_loadout(), load_skill_presets(), level, progress)
	return {"ok": ok, "items": all, "shards": shards, "level": level, "progress": progress,
		"before_level": level, "leveled_up": 0}


## 用残片提升破局者等级；等级不回退，秘法上限随等级解锁。
func upgrade_break_level() -> Dictionary:
	var brk := load_break_progress()
	var level := maxi(1, int(brk.get("level", 1)))
	var shards := load_relic_shards()
	var cost := DATA.break_upgrade_cost(level)
	if shards < cost:
		return {"ok": false, "reason": "残片不足（需要 %d，当前 %d）" % [cost, shards],
			"cost": cost, "shards": shards, "level": level}
	var left := shards - cost
	if not _save_state(load_items(), left, load_loadout(), load_skill_presets(), level + 1, 0):
		return {"ok": false, "reason": "存档写入失败", "cost": cost, "shards": shards, "level": level}
	return {"ok": true, "reason": "", "cost": cost, "shards": left, "level": level + 1}


## 强化一件仓库装备：消耗残卷碎片提升一级；返回 {ok, reason, item, cost, shards}。
func enhance_item(uid: String) -> Dictionary:
	var all := load_items()
	var target_index := -1
	for i in all.size():
		if String((all[i] as Dictionary).get("uid", "")) == uid:
			target_index = i
			break
	if target_index < 0:
		return {"ok": false, "reason": "仓库里找不到这件装备"}
	var item: Dictionary = all[target_index]
	var level := DATA.enhance_level(item)
	if level >= DATA.MAX_ENHANCE:
		return {"ok": false, "reason": "已强化到最高等级 +%d" % DATA.MAX_ENHANCE, "item": item.duplicate(true), "cost": 0, "shards": load_relic_shards()}
	var cost := DATA.enhance_cost(level)
	var shards := load_relic_shards()
	if shards < cost:
		return {"ok": false, "reason": "残卷碎片不足（需要 %d，当前 %d）" % [cost, shards], "item": item.duplicate(true), "cost": cost, "shards": shards}
	var upgraded := DATA.enhanced_item(item, level + 1)
	all[target_index] = upgraded
	var left := shards - cost
	if not _save_state(all, left, load_loadout(), load_skill_presets()):
		return {"ok": false, "reason": "存档写入失败", "item": item.duplicate(true), "cost": cost, "shards": shards}
	return {"ok": true, "reason": "", "item": upgraded.duplicate(true), "cost": cost, "shards": left}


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
	var loadout := load_loadout()
	for cid in loadout.keys():
		var slots: Dictionary = loadout[cid]
		for slot in slots.keys():
			if String(slots[slot]) == uid:
				slots.erase(slot)
		if slots.is_empty():
			loadout.erase(cid)
	_save_state(out, load_relic_shards(), loadout, load_skill_presets())
	return true


## 取出一套按职业配置的出阵装备：把这些装备从仓库移走并清掉引用。
func take_loadout(class_id: String) -> Array:
	var all := load_items()
	var by_uid: Dictionary = {}
	for it in all:
		by_uid[String((it as Dictionary).get("uid", ""))] = it
	var loadout := load_loadout()
	var chosen: Dictionary = loadout.get(class_id, {})
	var out: Array = []
	var taken: Dictionary = {}
	for slot in DATA.EQUIP_SLOTS:
		var uid := String(chosen.get(slot, ""))
		if uid == "" or taken.has(uid) or not by_uid.has(uid):
			continue
		var item: Dictionary = by_uid[uid]
		if not DATA.is_compatible(item, class_id) or String(item.get("slot", "")) != String(slot):
			continue
		out.append((item as Dictionary).duplicate(true))
		taken[uid] = true
	if out.is_empty():
		return out
	var remaining: Array = []
	for it in all:
		if taken.has(String((it as Dictionary).get("uid", ""))):
			continue
		remaining.append(it)
	for cid in loadout.keys():
		var slots: Dictionary = loadout[cid]
		for slot in slots.keys():
			if taken.has(String(slots[slot])):
				slots.erase(slot)
		if slots.is_empty():
			loadout.erase(cid)
	_save_state(remaining, load_relic_shards(), loadout, load_skill_presets())
	return out


func clear() -> bool:
	return _save_state([], load_relic_shards(), {}, load_skill_presets())


func new_uid() -> String:
	_uid_counter += 1
	return "%d_%d_%d" % [int(Time.get_unix_time_from_system()), _uid_counter, randi() % 100000]
