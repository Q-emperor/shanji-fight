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


## 槽位强化等级：{ class_id: { slot: 等级 } }；跨存档路径取每项最高值。
## 旧存档没有 enhance_levels 时，把旧版出阵装备上的 enhance 迁移为对应槽位等级。
func load_enhance_levels() -> Dictionary:
	var merged: Dictionary = DATA.empty_enhance_levels()
	for p in _search_paths():
		var raw := _read_dict(String(p))
		if raw.is_empty():
			continue
		var cand: Dictionary = {}
		if raw.has("enhance_levels") and raw.get("enhance_levels") is Dictionary:
			cand = DATA.clean_enhance_levels(raw.get("enhance_levels"))
		else:
			cand = DATA.empty_enhance_levels()
			var items_by_uid: Dictionary = {}
			var raw_items = raw.get("items", [])
			if raw_items is Array:
				for it in raw_items:
					if it is Dictionary:
						items_by_uid[String((it as Dictionary).get("uid", ""))] = it
			var lo = raw.get("loadout", {})
			if lo is Dictionary:
				for cid_raw in (lo as Dictionary).keys():
					var cid := String(cid_raw)
					if not cand.has(cid):
						continue
					var slots_raw = (lo as Dictionary)[cid_raw]
					if not (slots_raw is Dictionary):
						continue
					for slot_raw in (slots_raw as Dictionary).keys():
						var slot := String(slot_raw)
						if not DATA.EQUIP_SLOTS.has(slot):
							continue
						var uid := String((slots_raw as Dictionary)[slot_raw])
						if not items_by_uid.has(uid):
							continue
						var item: Dictionary = items_by_uid[uid]
						if String(item.get("slot", "")) != slot or not DATA.is_compatible(item, cid):
							continue
						var lv := clampi(int(item.get("enhance", 0)), 0, DATA.MAX_ENHANCE)
						if lv > int((cand[cid] as Dictionary).get(slot, 0)):
							(cand[cid] as Dictionary)[slot] = lv
		for cid_raw2 in cand.keys():
			var cid2 := String(cid_raw2)
			for slot_raw2 in (cand[cid_raw2] as Dictionary).keys():
				var slot2 := String(slot_raw2)
				var cur2 := int((merged[cid2] as Dictionary).get(slot2, 0))
				merged[cid2][slot2] = maxi(cur2, int((cand[cid2] as Dictionary).get(slot2, 0)))
	return DATA.clean_enhance_levels(merged)


func enhance_levels_for_class(class_id: String) -> Dictionary:
	var all_levels := load_enhance_levels()
	return DATA.clean_slot_enhance(all_levels.get(class_id, {}))


## 当前职业已出阵的装备：{ slot: 装备副本 }，副本的 enhance 已填入槽位强化等级。
func equipped_slots(class_id: String) -> Dictionary:
	var items := load_items()
	var by_uid: Dictionary = {}
	for it in items:
		if it is Dictionary:
			by_uid[String((it as Dictionary).get("uid", ""))] = it
	var levels := enhance_levels_for_class(class_id)
	var chosen: Dictionary = load_loadout().get(class_id, {}) if load_loadout().get(class_id, {}) is Dictionary else {}
	var out: Dictionary = {}
	for slot in DATA.EQUIP_SLOTS:
		var uid := String(chosen.get(slot, ""))
		if uid == "" or not by_uid.has(uid):
			continue
		var item: Dictionary = by_uid[uid]
		if String(item.get("slot", "")) != String(slot) or not DATA.is_compatible(item, class_id):
			continue
		out[slot] = DATA.with_slot_enhance(item, levels, String(slot))
	return out


func equipped_item(class_id: String, slot: String) -> Dictionary:
	return equipped_slots(class_id).get(slot, {})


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
		breakthroughs: int = -1, refine_stones: int = -1, enhance_levels = null) -> bool:
	var clean: Array = []
	var valid_uids: Dictionary = {}
	for it in items:
		if it is Dictionary and not (it as Dictionary).is_empty():
			var copy: Dictionary = (it as Dictionary).duplicate(true)
			if String(copy.get("uid", "")) == "":
				copy["uid"] = new_uid()
			# 强化属于槽位，不再随装备持久化。
			copy.erase("enhance")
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
	var use_enh: Dictionary
	if enhance_levels is Dictionary:
		use_enh = DATA.clean_enhance_levels(enhance_levels)
	else:
		use_enh = load_enhance_levels()
	var brk_level := DATA.break_level_from_upgrades(use_brk)
	var payload := {
		"version": 7,
		"items": clean,
		"relic_shards": maxi(0, shards),
		"loadout": _clean_loadout(loadout, valid_uids),
		"skill_presets": _clean_presets(presets),
		"break_upgrades": use_brk,
		"break_level": brk_level,
		"break_progress": 0,
		"break_breakthroughs": use_bt,
		"refine_stones": use_stones,
		"enhance_levels": use_enh,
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
		copy.erase("enhance")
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


## 强化一个已出阵的槽位：消耗残卷碎片提升槽位等级；后续换上的装备自动继承。
## 返回 {ok, reason, cost, shards, level, slot, item}。
func enhance_slot(class_id: String, slot: String) -> Dictionary:
	var shards := load_relic_shards()
	if not DATA.EQUIP_SLOTS.has(slot) or DATA.class_by_id(class_id).is_empty():
		return {"ok": false, "reason": "未知的装备槽位", "cost": 0, "shards": shards, "level": 0,
			"class_id": class_id, "slot": slot}
	var equipped := equipped_item(class_id, slot)
	if equipped.is_empty():
		return {"ok": false, "reason": "该槽位尚未装备，无法强化", "cost": 0, "shards": shards, "level": 0,
			"class_id": class_id, "slot": slot}
	var levels := load_enhance_levels()
	var level := int((levels.get(class_id, {}) as Dictionary).get(slot, 0))
	if level >= DATA.MAX_ENHANCE:
		return {"ok": false, "reason": "该槽位已强化到最高等级 +%d" % DATA.MAX_ENHANCE, "cost": 0,
			"shards": shards, "level": level, "class_id": class_id, "slot": slot, "item": equipped.duplicate(true)}
	var cost := DATA.enhance_cost(level)
	if shards < cost:
		return {"ok": false, "reason": "残卷碎片不足（需要 %d，当前 %d）" % [cost, shards], "cost": cost,
			"shards": shards, "level": level, "class_id": class_id, "slot": slot, "item": equipped.duplicate(true)}
	var nxt: Dictionary = levels.duplicate(true)
	nxt[class_id][slot] = level + 1
	var left := shards - cost
	if not _save_state(load_items(), left, load_loadout(), load_skill_presets(), null, -1, -1, nxt):
		return {"ok": false, "reason": "存档写入失败", "cost": cost, "shards": shards, "level": level,
			"class_id": class_id, "slot": slot, "item": equipped.duplicate(true)}
	return {"ok": true, "reason": "", "cost": cost, "shards": left, "level": level + 1,
		"class_id": class_id, "slot": slot, "item": DATA.with_slot_enhance(equipped, nxt[class_id], slot)}


## 分解仓库装备：获得洗练石（普通/精良/稀有/史诗/传说 → 2/5/12/25/50）；出阵中的装备需先卸下。
func dismantle_item(uid: String) -> Dictionary:
	var all := load_items()
	var stones := load_refine_stones()
	var target := -1
	for i in all.size():
		if String((all[i] as Dictionary).get("uid", "")) == uid:
			target = i
			break
	if target < 0:
		return {"ok": false, "reason": "仓库里找不到这件装备", "stones_gained": 0, "stones": stones, "refine_stones": stones}
	var loadout := load_loadout()
	for cid_raw in loadout.keys():
		var slots = loadout[cid_raw]
		if not (slots is Dictionary):
			continue
		for slot_raw in (slots as Dictionary).keys():
			if String((slots as Dictionary)[slot_raw]) == uid:
				return {"ok": false, "reason": "装备正在出阵中，请先卸下再分解", "stones_gained": 0,
					"stones": stones, "refine_stones": stones, "class_id": String(cid_raw), "slot": String(slot_raw)}
	var item: Dictionary = all[target]
	var gain := DATA.dismantle_stones(item)
	var out: Array = []
	for i in all.size():
		if i != target:
			out.append(all[i])
	var left_stones := stones + gain
	if not _save_state(out, load_relic_shards(), loadout, load_skill_presets(), null, -1, left_stones):
		return {"ok": false, "reason": "存档写入失败", "stones_gained": 0, "stones": stones, "refine_stones": stones}
	return {"ok": true, "reason": "", "item": item.duplicate(true), "stones_gained": gain,
		"stones": left_stones, "refine_stones": left_stones, "items": out}

func add_items(items: Array) -> Array:
	var all := load_items()
	for it in items:
		if not (it is Dictionary) or (it as Dictionary).is_empty():
			continue
		var copy: Dictionary = (it as Dictionary).duplicate(true)
		if String(copy.get("uid", "")) == "":
			copy["uid"] = new_uid()
		copy.erase("enhance")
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
	return _save_state([], 0, {}, {}, DATA.empty_break_upgrades(), 0, 0, DATA.empty_enhance_levels())


func new_uid() -> String:
	_uid_counter += 1
	return "%d_%d_%d" % [int(Time.get_unix_time_from_system()), _uid_counter, randi() % 100000]
