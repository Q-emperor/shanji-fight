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
var rng := RandomNumberGenerator.new()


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


## 破局者强化：四个职业三项属性的强化等级。旧存档只有全局 break_level 时自动迁移。
func load_break_upgrades() -> Dictionary:
	var best := DATA.empty_break_upgrades()
	var best_level := 1
	for p in _search_paths():
		var raw := _read_dict(String(p))
		if raw.is_empty():
			continue
		var cand: Dictionary
		if raw.has("break_upgrades") and raw.get("break_upgrades") is Dictionary:
			cand = DATA.clean_break_upgrades(raw.get("break_upgrades"))
		else:
			cand = DATA.legacy_break_upgrades(maxi(1, int(raw.get("break_level", 1))))
		var lv := DATA.break_level_from_upgrades(cand)
		if lv > best_level:
			best = cand
			best_level = lv
	return best


## 供大厅/对局显示用：等级由强化次数推导，progress 保留 0 兼容旧接口。
func load_break_progress() -> Dictionary:
	return {"level": DATA.break_level_from_upgrades(load_break_upgrades()), "progress": 0}


## 破局者突破次数（内部用于等级上限与职业强化上限，界面不展示次数）。
func load_break_breakthroughs() -> int:
	var best := 0
	for p in _search_paths():
		var raw := _read_dict(String(p))
		if raw.is_empty():
			continue
		if raw.has("break_breakthroughs"):
			best = maxi(best, int(raw.get("break_breakthroughs", 0)))
		else:
			var lv := maxi(1, int(raw.get("break_level", 1)))
			best = maxi(best, int((lv - 1) / DATA.BREAK_STEP_LEVELS))
	return maxi(0, best)


func load_refine_stones() -> int:
	var best := 0
	for p in _search_paths():
		best = maxi(best, int(_read_dict(String(p)).get("refine_stones", 0)))
	return maxi(0, best)


func _save_state(items: Array, shards: int, loadout, presets, break_upgrades = null,
		breakthroughs: int = -1, refine_stones: int = -1) -> bool:
	var clean: Array = []
	var valid_uids: Dictionary = {}
	for it in items:
		if it is Dictionary and not (it as Dictionary).is_empty():
			var copy: Dictionary = (it as Dictionary).duplicate(true)
			if String(copy.get("uid", "")) == "":
				copy["uid"] = new_uid()
			valid_uids[String(copy.get("uid", ""))] = true
			clean.append(copy)
	var use_brk: Dictionary
	if break_upgrades is Dictionary:
		use_brk = DATA.clean_break_upgrades(break_upgrades)
	else:
		use_brk = load_break_upgrades()
	var use_bt := breakthroughs
	if use_bt < 0:
		use_bt = load_break_breakthroughs()
	use_bt = maxi(0, use_bt)
	var use_stones := refine_stones
	if use_stones < 0:
		use_stones = load_refine_stones()
	use_stones = maxi(0, use_stones)
	var brk_level := DATA.break_level_from_upgrades(use_brk)
	var payload := {
		"version": 6,
		"items": clean,
		"relic_shards": maxi(0, shards),
		"loadout": _clean_loadout(loadout, valid_uids),
		"skill_presets": _clean_presets(presets),
		"break_upgrades": use_brk,
		"break_level": brk_level,
		"break_progress": 0,
		"break_breakthroughs": use_bt,
		"refine_stones": use_stones,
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
func record_run_result(items: Array, shard_gain: int, _layers_cleared: int = 0, refine_stones: int = -1) -> Dictionary:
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
	var stones := refine_stones if refine_stones >= 0 else load_refine_stones()
	var ok := _save_state(all, shards, load_loadout(), load_skill_presets(), load_break_upgrades(),
		load_break_breakthroughs(), stones)
	return {"ok": ok, "items": all, "shards": shards, "level": level, "progress": 0,
		"before_level": level, "leveled_up": 0, "refine_stones": maxi(0, stones),
		"break_upgrades": load_break_upgrades()}


## 消耗残片强化某个职业的一项破局者倍率；每升 1 级该属性倍率 +0.05。
func upgrade_break_stat(class_id: String, stat: String) -> Dictionary:
	var cur := load_break_upgrades()
	var bt := load_break_breakthroughs()
	var level := DATA.break_level_from_upgrades(cur)
	var shards := load_relic_shards()
	if not cur.has(class_id) or not (cur[class_id] as Dictionary).has(stat):
		return {"ok": false, "reason": "未知的强化项目", "class_id": class_id, "stat": stat,
			"cost": 0, "shards": shards, "level": level}
	if DATA.break_needs_breakthrough(cur, bt):
		return {"ok": false, "reason": "破局者等级已达上限，需要先突破", "class_id": class_id, "stat": stat,
			"cost": 0, "shards": shards, "level": level, "need_breakthrough": true}
	var class_cap := DATA.break_class_stat_cap(bt)
	if DATA.break_class_total_upgrades(cur, class_id) >= class_cap:
		return {"ok": false, "reason": "该职业强化已达上限（需突破提升）", "class_id": class_id, "stat": stat,
			"cost": 0, "shards": shards, "level": level, "class_cap": class_cap}
	var cost := DATA.break_stat_cost(stat)
	if shards < cost:
		return {"ok": false, "reason": "残片不足（需要 %d，当前 %d）" % [cost, shards],
			"cost": cost, "shards": shards, "level": level, "class_id": class_id, "stat": stat}
	var nxt: Dictionary = cur.duplicate(true)
	nxt[class_id][stat] = int(nxt[class_id].get(stat, 0)) + 1
	var left := shards - cost
	if not _save_state(load_items(), left, load_loadout(), load_skill_presets(), nxt, bt):
		return {"ok": false, "reason": "存档写入失败", "cost": cost, "shards": shards, "level": level,
			"class_id": class_id, "stat": stat}
	return {"ok": true, "reason": "", "cost": cost, "shards": left,
		"level": DATA.break_level_from_upgrades(nxt), "class_id": class_id, "stat": stat,
		"value": int(nxt[class_id].get(stat, 0)), "break_upgrades": nxt}


## 突破：破局者总等级达到当前 10 级上限时，消耗残片突破一次。
func breakthrough_break() -> Dictionary:
	var cur := load_break_upgrades()
	var bt := load_break_breakthroughs()
	var level := DATA.break_level_from_upgrades(cur)
	var max_level := DATA.break_max_level_for(bt)
	var shards := load_relic_shards()
	if level < max_level:
		return {"ok": false, "reason": "等级尚未达到突破要求（%d / %d）" % [level, max_level],
			"shards": shards, "level": level, "max_level": max_level}
	var cost := DATA.breakthrough_cost(bt)
	if shards < cost:
		return {"ok": false, "reason": "残片不足（需要 %d，当前 %d）" % [cost, shards],
			"shards": shards, "level": level, "max_level": max_level, "cost": cost}
	var next_bt := bt + 1
	if not _save_state(load_items(), shards - cost, load_loadout(), load_skill_presets(), cur, next_bt):
		return {"ok": false, "reason": "存档写入失败", "shards": shards, "level": level, "max_level": max_level}
	return {"ok": true, "reason": "", "cost": cost, "shards": shards - cost, "level": level,
		"max_level": DATA.break_max_level_for(next_bt), "breakthroughs": next_bt}


func set_refine_stones(amount: int) -> bool:
	var v := maxi(0, amount)
	return _save_state(load_items(), load_relic_shards(), load_loadout(), load_skill_presets(),
		null, -1, v)


func add_refine_stones(amount: int) -> int:
	var total := load_refine_stones() + maxi(0, amount)
	set_refine_stones(total)
	return total


## 仓库装备洗练：生成预览时立即扣除洗练石，确认保留新/旧词条时不再重复扣。
func preview_refine_item(uid: String, locked_indices: Array = []) -> Dictionary:
	var all := load_items()
	var item: Dictionary = {}
	for it in all:
		if String((it as Dictionary).get("uid", "")) == uid:
			item = it
			break
	if item.is_empty():
		return {"ok": false, "reason": "仓库里找不到这件装备"}
	var locks := DATA.clean_refine_locks(locked_indices, (item.get("subs", []) as Array).size())
	var cost := DATA.refine_stone_cost(int(item.get("rarity", 0)), locks.size())
	var stones := load_refine_stones()
	if stones < cost:
		return {"ok": false, "reason": "洗练石不足（需要 %d，当前 %d）" % [cost, stones],
			"cost": cost, "stones": stones, "item": item.duplicate(true)}
	var preview: Dictionary = DATA.reroll_subs(item, rng, locks)
	var left := stones - cost
	if not _save_state(all, load_relic_shards(), load_loadout(), load_skill_presets(), null, -1, left):
		return {"ok": false, "reason": "存档写入失败", "cost": cost, "stones": stones, "item": item.duplicate(true)}
	return {"ok": true, "reason": "", "cost": cost, "stones": left, "locks": locks,
		"old": item.duplicate(true), "new": preview, "item": item.duplicate(true)}


func apply_refine_item(uid: String, new_subs: Array, cost: int) -> Dictionary:
	var all := load_items()
	var target := -1
	for i in all.size():
		if String((all[i] as Dictionary).get("uid", "")) == uid:
			target = i
			break
	if target < 0:
		return {"ok": false, "reason": "仓库里找不到这件装备"}
	var stones := load_refine_stones()
	var use_cost := maxi(0, cost)
	if stones < use_cost:
		return {"ok": false, "reason": "洗练石不足（需要 %d，当前 %d）" % [use_cost, stones],
			"cost": use_cost, "shards": load_relic_shards(), "stones": stones}
	var updated: Dictionary = (all[target] as Dictionary).duplicate(true)
	var cleaned: Array = []
	for s in new_subs:
		if s is Dictionary:
			cleaned.append((s as Dictionary).duplicate(true))
	updated["subs"] = cleaned
	all[target] = updated
	var left := stones - use_cost
	if not _save_state(all, load_relic_shards(), load_loadout(), load_skill_presets(), null, -1, left):
		return {"ok": false, "reason": "存档写入失败", "cost": use_cost, "stones": stones}
	return {"ok": true, "reason": "", "item": updated.duplicate(true), "cost": use_cost,
		"stones": left, "shards": load_relic_shards()}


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
