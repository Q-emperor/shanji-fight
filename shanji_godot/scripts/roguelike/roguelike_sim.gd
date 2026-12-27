extends RefCounted
class_name RoguelikeSim

## 肉鸽塔防：纯逻辑模拟，界面只负责画和点。
## 状态：select（选英雄）/ playing / reward（三选一：2 件装备 + 1 枚古遗物，只选一个）/ leave_choice（离开或继续）/
##       victory（兼容旧流程）/ extracted（主动离开并带出）/ defeat（阵亡，本局装备全丢）。
## 每 WAVES_PER_ROUND 波为一轮；每轮结束才可选择离开或继续，其余波清完后只进入中场休息。

const D := preload("res://scripts/roguelike/roguelike_data.gd")

var rng := RandomNumberGenerator.new()
var state := "select"
var class_id := ""
var hero_class: Dictionary = {}
var wave := 0
var pieces: Array = []
var piece_tokens := 0
var refine_stones := 0
var breakthroughs := 0
var reward_chosen := false
var reward_choices: Array = []
var last_reward_choice: Dictionary = {}
var battle_log: Array = []
var elapsed := 0.0
var break_level := 1
var break_progress := 0
var break_upgrades: Dictionary = {}
var run_layers_cleared := 0
var run_shard_base := 0
var run_shards_total := 0
var run_wave_shards := 0
var rest_time := 0.0
var last_run_result: Dictionary = {}
## 洗练预览：{source, key, old, new, cost, locks}；洗练先扣洗练石，再由玩家选择保留新词条或原词条。
var refine_preview: Dictionary = {}
var equipment: Dictionary = {}
var slot_enhance: Dictionary = {}
var backpack: Array = []
var enemies: Array = []
var extracted_items: Array = []
var lost_items: Array = []
var last_reward_item: Dictionary = {}
var hp := 0.0
var max_hp := 0.0
var base_hp := 0.0
var base_max_hp := 0.0
var shield := 0.0
var attack_cd := 0.0
var skill_cd := 0.0
var active_skills: Array = []
var active_passives: Array = []
var skill_cds: Array = []
var hero_statuses: Array = []
var relics: Array = []
var relic_shards := 0
var last_relic_choice: Dictionary = {}
var total_kills := 0
var total_damage := 0.0
var events: Array = []
var _wave_total := 0
var _wave_spawned := 0
var _spawn_timer := 0.0
var _next_id := 1
var _hero_dot_accum := 0.0


func _init() -> void:
	rng.randomize()
	state = "select"
	pieces.resize(D.PIECE_SLOT_OFFSETS.size())
	for i in pieces.size():
		pieces[i] = ""
	equipment = D.empty_equipment()


func set_seed(value: int) -> void:
	rng.seed = value


func reset() -> void:
	state = "select"
	class_id = ""
	hero_class = {}
	wave = 0
	_reset_run_state()


func _reset_run_state() -> void:
	pieces.resize(D.PIECE_SLOT_OFFSETS.size())
	for i in pieces.size():
		pieces[i] = ""
	piece_tokens = 0
	refine_stones = 0
	reward_chosen = false
	reward_choices = []
	last_reward_choice = {}
	battle_log = []
	elapsed = 0.0
	break_level = 1
	break_progress = 0
	break_upgrades = D.empty_break_upgrades()
	run_layers_cleared = 0
	run_shard_base = 0
	run_shards_total = 0
	run_wave_shards = 0
	rest_time = 0.0
	last_run_result = {}
	refine_preview = {}
	equipment = D.empty_equipment()
	slot_enhance = D.empty_slot_enhance()
	backpack = []
	enemies = []
	extracted_items = []
	lost_items = []
	last_reward_item = {}
	hp = 0.0
	max_hp = 0.0
	base_hp = 0.0
	base_max_hp = 0.0
	shield = 0.0
	attack_cd = 0.0
	skill_cd = 0.0
	active_skills = []
	active_passives = []
	skill_cds = []
	hero_statuses = []
	relics = []
	relic_shards = 0
	last_relic_choice = {}
	total_kills = 0
	total_damage = 0.0
	events = []
	_wave_total = 0
	_wave_spawned = 0
	_spawn_timer = 0.0
	_next_id = 1
	_hero_dot_accum = 0.0


func start_run(cid: String, initial_equipment: Dictionary = {}, skill_preset: Dictionary = {}, brk_level: int = 1, brk_progress: int = 0, brk_upgrades = null, stones: int = 0, bt: int = 0, initial_enhance = null) -> void:
	_reset_run_state()
	if initial_enhance is Dictionary:
		slot_enhance = D.clean_slot_enhance(initial_enhance)
	hero_class = D.class_by_id(cid).duplicate(true)
	class_id = String(hero_class.get("id", "triangle"))
	if brk_upgrades is Dictionary:
		break_upgrades = D.clean_break_upgrades(brk_upgrades)
		break_level = D.break_level_from_upgrades(break_upgrades)
	else:
		break_upgrades = D.empty_break_upgrades()
		break_level = maxi(1, brk_level)
	break_progress = clampi(brk_progress, 0, 9)
	breakthroughs = maxi(0, bt)
	var chosen_skills: Array = D.default_skills_for(class_id)
	var chosen_passives: Array = D.default_passives_for(class_id)
	if not skill_preset.is_empty():
		var raw_skills = skill_preset.get("skills", null)
		if raw_skills is Array:
			var picked: Array = []
			for sid in raw_skills:
				if picked.size() >= D.MAX_ACTIVE_SKILLS:
					break
				var sid_s := String(sid)
				var sk := D.skill_by_id(class_id, sid_s)
				if picked.has(sid_s) or sk.is_empty() or bool(sk.get("base", false)):
					continue
				picked.append(sid_s)
			if not picked.is_empty():
				chosen_skills = picked
		if skill_preset.has("passives"):
			var chosen: Array = []
			var raw_passives = skill_preset.get("passives", [])
			var pcap := D.break_passive_cap(break_level)
			if raw_passives is Array:
				for pid in raw_passives:
					if chosen.size() >= pcap:
						break
					var pid_s := String(pid)
					if not chosen.has(pid_s) and not D.passive_by_id(class_id, pid_s).is_empty():
						chosen.append(pid_s)
				chosen_passives = chosen
	active_skills = D.base_skill_ids_for(class_id) + chosen_skills
	active_passives = chosen_passives
	skill_cds = []
	for i in active_skills.size():
		skill_cds.append(0.0)
	if not initial_equipment.is_empty():
		for slot in D.EQUIP_SLOTS:
			var item = initial_equipment.get(slot, null)
			if not (item is Dictionary) or (item as Dictionary).is_empty():
				continue
			var copy: Dictionary = (item as Dictionary).duplicate(true)
			if not D.is_compatible(copy, class_id) or String(copy.get("slot", "")) != String(slot):
				continue
			# 强化属于槽位，不随带入的装备携带。
			copy.erase("enhance")
			equipment[slot] = copy
	state = "playing"
	wave = 1
	piece_tokens = D.START_PIECE_TOKENS
	refine_stones = maxi(0, stones)
	attack_cd = 0.0
	skill_cd = 0.0
	var st := stats()
	max_hp = float(st.get("max_hp", 100.0))
	hp = max_hp
	base_max_hp = D.BASE_MAX_HP
	base_hp = base_max_hp
	_start_wave()


func slot_enhance_level(slot: String) -> int:
	return D.slot_enhance_level(slot_enhance, slot)


func stats() -> Dictionary:
	var flat: Dictionary = {}
	for stat in D.STATS:
		flat[stat] = 0.0
	for slot in D.EQUIP_SLOTS:
		var item: Dictionary = equipment.get(slot, {})
		if item.is_empty():
			continue
		for entry in D.item_stat_entries(item, slot_enhance_level(slot)):
			var key := String(entry.get("stat", ""))
			if flat.has(key):
				flat[key] = float(flat[key]) + float(entry.get("value", 0.0))
	var mods := _collect_mods()
	var counts := piece_buff_counts()
	var soldier := int(counts.get("soldier", 0))
	var horses := int(counts.get("horse", 0))
	var soldier_bonus := D.SOLDIER_BUFF_DMG + float(mods.get("soldier_bonus_pct", 0.0)) / 100.0
	var horse_bonus := D.HORSE_BUFF_HASTE + float(mods.get("horse_bonus_pct", 0.0))
	var brk_mults := D.break_class_mults(class_id, break_upgrades)
	var atk := (float(hero_class.get("atk", 10.0)) * float(brk_mults.get("atk", 1.0)) + float(flat.get("atk", 0.0))) \
			* (1.0 + float(mods.get("atk_pct", 0.0)) / 100.0) * (1.0 + soldier_bonus * soldier)
	var mhp := (float(hero_class.get("hp", 100.0)) * float(brk_mults.get("hp", 1.0)) + float(flat.get("hp", 0.0))) \
			* (1.0 + float(mods.get("hp_pct", 0.0)) / 100.0)
	var defense := (float(hero_class.get("def", 0.0)) * float(brk_mults.get("def", 1.0)) + float(flat.get("def", 0.0))) \
			* (1.0 + float(mods.get("def_pct", 0.0)) / 100.0)
	var atkspd_pct := float(flat.get("atkspd_pct", 0.0)) + float(mods.get("atkspd_pct", 0.0))
	var haste_pct := horse_bonus * horses + float(mods.get("skill_haste", 0.0))
	var base_cd := float(hero_class.get("skill_cd", 5.0))
	if not active_skills.is_empty():
		var first_skill := D.skill_by_id(class_id, String(active_skills[0]))
		if not first_skill.is_empty():
			base_cd = float(first_skill.get("cd", base_cd))
	var scd := base_cd / (1.0 + haste_pct / 100.0)
	var interval := float(hero_class.get("atk_interval", 1.0)) / (1.0 + atkspd_pct / 100.0)
	var mastery_add: Dictionary = mods.get("mastery_add", {})
	return {
		"atk": atk, "max_hp": mhp, "def": defense, "armor": defense,
		"regen": float(flat.get("regen", 0.0)) + float(mods.get("regen_add", 0.0)),
		"atkspd_pct": atkspd_pct,
		"skill_cd": scd, "skill_haste_pct": haste_pct, "atk_interval": interval,
		"skill_dmg_pct": float(mods.get("skill_dmg_pct", 0.0)),
		"shield_gain_pct": float(mods.get("shield_gain_pct", 0.0)),
		"wave_shield": float(mods.get("wave_shield", 0.0)),
		"afflicted_dmg_pct": float(mods.get("afflicted_dmg_pct", 0.0)),
		"soldiers": soldier, "horses": horses,
		"block": maxi(0, int(hero_class.get("block", 1)) + int(round(float(mods.get("block_add", 0.0))))),
		"damage_type": String(hero_class.get("damage_type", "physical")),
		"crit_rate": clampf(float(hero_class.get("crit_rate", 0.0)) + float(flat.get("crit_rate", 0.0)) + float(mods.get("crit_rate_add", 0.0)), 0.0, 100.0),
		"crit_dmg": maxf(100.0, float(hero_class.get("crit_dmg", 150.0)) + float(flat.get("crit_dmg", 0.0)) + float(mods.get("crit_dmg_add", 0.0))),
		"crit_res": clampf(float(hero_class.get("crit_res", 0.0)) + float(flat.get("crit_res", 0.0)) + float(mods.get("crit_res_add", 0.0)), 0.0, 100.0),
		"block_value": maxf(0.0, float(hero_class.get("block_value", 0.0)) + float(flat.get("block_value", 0.0)) + float(mods.get("block_value_add", 0.0))),
		"effect_hit": maxf(0.0, float(hero_class.get("effect_hit", 0.0)) + float(flat.get("effect_hit", 0.0)) + float(mods.get("effect_hit_add", 0.0))),
		"effect_resist": maxf(0.0, float(hero_class.get("effect_resist", 0.0)) + float(flat.get("effect_resist", 0.0)) + float(mods.get("effect_resist_add", 0.0))),
		"phys_mastery": float(hero_class.get("phys_mastery", 0.0)) + float(flat.get("phys_mastery", 0.0)) + float(mastery_add.get("phys_mastery", 0.0)),
		"elem_mastery": float(hero_class.get("elem_mastery", 0.0)) + float(flat.get("elem_mastery", 0.0)) + float(mastery_add.get("elem_mastery", 0.0)),
		"phys_resist": float(hero_class.get("phys_resist", 0.0)) + float(flat.get("phys_resist", 0.0)) + float(mastery_add.get("phys_resist", 0.0)),
		"elem_resist": float(hero_class.get("elem_resist", 0.0)) + float(flat.get("elem_resist", 0.0)) + float(mastery_add.get("elem_resist", 0.0)),
	}


func _collect_mods() -> Dictionary:
	var mods := {
		"atk_pct": 0.0, "def_pct": 0.0, "hp_pct": 0.0, "atkspd_pct": 0.0,
		"crit_rate_add": 0.0, "crit_dmg_add": 0.0, "crit_res_add": 0.0, "block_value_add": 0.0,
		"block_add": 0.0, "effect_hit_add": 0.0, "effect_resist_add": 0.0,
		"regen_add": 0.0, "skill_haste": 0.0, "skill_dmg_pct": 0.0, "shield_gain_pct": 0.0,
		"wave_shield": 0.0, "soldier_bonus_pct": 0.0, "horse_bonus_pct": 0.0,
		"afflicted_dmg_pct": 0.0, "mastery_add": {},
	}
	for i in active_passives.size():
		var passive := D.passive_by_id(class_id, String(active_passives[i]))
		if passive.is_empty():
			continue
		for effect in passive.get("effects", []):
			_add_effect_mod(mods, effect)
	for rid in relics:
		var relic := D.relic_by_id(String(rid))
		if relic.is_empty():
			continue
		var effect2: Dictionary = relic.get("effect", {})
		if not effect2.is_empty():
			_add_effect_mod(mods, effect2)
	return mods


func _add_effect_mod(mods: Dictionary, effect: Dictionary) -> void:
	if effect.is_empty():
		return
	var typ := String(effect.get("type", ""))
	var value := float(effect.get("value", 0.0))
	if typ == "block_rate_add":
		typ = "block_value_add"
	if typ == "accuracy_add":
		typ = "effect_hit_add"
	if typ == "mastery_add":
		var stat_name := String(effect.get("stat", ""))
		if stat_name == "":
			return
		var md: Dictionary = mods.get("mastery_add", {})
		md[stat_name] = float(md.get(stat_name, 0.0)) + value
		mods["mastery_add"] = md
	elif mods.has(typ):
		mods[typ] = float(mods[typ]) + value


func _ensure_skill_cds(reset: bool = false) -> void:
	while skill_cds.size() < active_skills.size():
		skill_cds.append(0.0)
	if reset:
		for i in skill_cds.size():
			skill_cds[i] = 0.0
	while skill_cds.size() > active_skills.size():
		skill_cds.pop_back()


func active_skill_defs() -> Array:
	var out: Array = []
	for sid in active_skills:
		var sk := D.skill_by_id(class_id, String(sid))
		if not sk.is_empty():
			out.append(sk)
	return out


## 战前方案：自由战技最多 2 个（另 2 个基础防御/治疗技固定），秘法最多 4 个；自由战技至少保留 1 个。
func set_loadout(skill_ids: Array, passive_ids: Array) -> bool:
	if state == "select" or hero_class.is_empty():
		return false
	var valid_skills: Array = []
	for sid in skill_ids:
		var skill_key := String(sid)
		var sk := D.skill_by_id(class_id, skill_key)
		if sk.is_empty() or bool(sk.get("base", false)) or valid_skills.has(skill_key):
			continue
		valid_skills.append(skill_key)
		if valid_skills.size() >= D.MAX_ACTIVE_SKILLS:
			break
	if valid_skills.is_empty():
		valid_skills = D.default_skills_for(class_id)
	var valid_passives: Array = []
	for pid in passive_ids:
		var passive_key := String(pid)
		if D.passive_by_id(class_id, passive_key).is_empty() or valid_passives.has(passive_key):
			continue
		valid_passives.append(passive_key)
		if valid_passives.size() >= D.break_passive_cap(break_level):
			break
	var old_max := float(max_hp)
	active_skills = D.base_skill_ids_for(class_id) + valid_skills
	active_passives = valid_passives
	_ensure_skill_cds(true)
	skill_cd = 0.0
	if max_hp > 0.0 and old_max > 0.0:
		_sync_hp(old_max)
	_emit({"type": "loadout"})
	return true


## 棋子收益为全局，不再按距离判断。
func piece_buff_counts() -> Dictionary:
	var counts := {"soldier": 0, "horse": 0}
	for i in pieces.size():
		var kind := String(pieces[i])
		if kind == "":
			continue
		counts[kind] = int(counts.get(kind, 0)) + 1
	return counts


func place_piece(slot_idx: int, kind: String) -> bool:
	if state != "playing":
		return false
	if slot_idx < 0 or slot_idx >= pieces.size():
		return false
	if not D.PIECE_TYPES.has(kind):
		return false
	if String(pieces[slot_idx]) != "" or piece_tokens <= 0:
		return false
	pieces[slot_idx] = kind
	piece_tokens -= 1
	_emit({"type": "piece", "slot": slot_idx, "kind": kind})
	return true


func _sync_hp(old_max: float) -> void:
	var new_max := float(stats().get("max_hp", 100.0))
	if new_max > old_max:
		hp = minf(new_max, hp + (new_max - old_max))
	max_hp = new_max
	hp = minf(hp, max_hp)


func _run_items() -> Array:
	var items: Array = []
	for slot in D.EQUIP_SLOTS:
		var item: Dictionary = equipment.get(slot, {})
		if not item.is_empty():
			items.append(item.duplicate(true))
	for item in backpack:
		if item is Dictionary and not (item as Dictionary).is_empty():
			items.append((item as Dictionary).duplicate(true))
	return items


func _clear_run_items() -> Array:
	var items := _run_items()
	equipment = D.empty_equipment()
	backpack = []
	refine_preview = {}
	return items


func _can_manage_items() -> bool:
	return state == "playing" or state == "leave_choice"


func equip_from_backpack(index: int) -> bool:
	if not _can_manage_items():
		return false
	if index < 0 or index >= backpack.size():
		return false
	var item: Dictionary = backpack[index]
	if not D.is_compatible(item, class_id):
		return false
	var slot := String(item.get("slot", ""))
	if not D.EQUIP_SLOTS.has(slot):
		return false
	var old_max := float(stats().get("max_hp", 100.0))
	backpack.remove_at(index)
	var old_item: Dictionary = equipment.get(slot, {})
	equipment[slot] = item
	if not old_item.is_empty():
		backpack.append(old_item)
	_sync_hp(old_max)
	_emit({"type": "equip", "slot": slot, "name": String(item.get("name", ""))})
	return true


func unequip_slot(slot: String) -> bool:
	if not _can_manage_items():
		return false
	if not D.EQUIP_SLOTS.has(slot):
		return false
	var item: Dictionary = equipment.get(slot, {})
	if item.is_empty():
		return false
	var old_max := float(stats().get("max_hp", 100.0))
	equipment[slot] = {}
	backpack.append(item)
	_sync_hp(old_max)
	_emit({"type": "unequip", "slot": slot, "name": String(item.get("name", ""))})
	return true


## 洗练：只随机子词条；source = "equip"（key 为槽位）或 "backpack"（key 为编号）。
## 洗练预览：按品质与锁定数量扣除洗练石，生成新子词条但暂不替换，等待玩家确认保留哪一份。
func refine_stone_cost_for(item: Dictionary, locked_indices: Array) -> int:
	return D.refine_stone_cost(int(item.get("rarity", 0)), locked_indices.size())


func _clean_lock_indices(locked_indices: Array, subs_count: int) -> Array:
	return D.clean_refine_locks(locked_indices, subs_count)


func preview_refine(source: String, key, locked_indices: Array = []) -> bool:
	if not _can_manage_items() or not refine_preview.is_empty():
		return false
	var item: Dictionary = {}
	if source == "equip":
		var slot := String(key)
		if not D.EQUIP_SLOTS.has(slot):
			return false
		item = equipment.get(slot, {})
	elif source == "backpack":
		var idx := int(key)
		if idx < 0 or idx >= backpack.size():
			return false
		item = backpack[idx]
	else:
		return false
	if item.is_empty():
		return false
	var subs: Array = item.get("subs", [])
	var locks := _clean_lock_indices(locked_indices, subs.size())
	var cost := refine_stone_cost_for(item, locks)
	if refine_stones < cost:
		return false
	var old_item: Dictionary = item.duplicate(true)
	var new_item: Dictionary = D.reroll_subs(item, rng, locks)
	refine_stones -= cost
	refine_preview = {"source": source, "key": key, "old": old_item, "new": new_item,
		"cost": cost, "locks": locks.duplicate()}
	_emit({"type": "refine_preview", "slot": String(old_item.get("slot", "")),
		"name": String(old_item.get("name", "")), "cost": cost})
	return true


## 确认洗练：keep_new=true 保留新子词条，false 保留原词条（免费次数已扣，不返还）。
func confirm_refine(keep_new: bool) -> bool:
	if refine_preview.is_empty():
		return false
	var source := String(refine_preview.get("source", ""))
	var key = refine_preview.get("key", "")
	var chosen: Dictionary = refine_preview.get("new" if keep_new else "old", {})
	var old_max := float(stats().get("max_hp", 100.0))
	if source == "equip":
		var slot := String(key)
		if not D.EQUIP_SLOTS.has(slot):
			refine_preview = {}
			return false
		equipment[slot] = chosen
	elif source == "backpack":
		var idx := int(key)
		if idx < 0 or idx >= backpack.size():
			refine_preview = {}
			return false
		backpack[idx] = chosen
	else:
		refine_preview = {}
		return false
	refine_preview = {}
	_sync_hp(old_max)
	_emit({"type": "refine", "slot": String(chosen.get("slot", "")), "name": String(chosen.get("name", "")), "kept": keep_new})
	return true


## 洗练：只随机子词条；source = "equip"（key 为槽位）或 "backpack"（key 为编号）。直接应用版（保留兼容）。
func refine_item(source: String, key, locked_indices: Array = []) -> bool:
	if not _can_manage_items():
		return false
	var item: Dictionary = {}
	var old_max := float(stats().get("max_hp", 100.0))
	if source == "equip":
		var slot := String(key)
		if not D.EQUIP_SLOTS.has(slot):
			return false
		item = equipment.get(slot, {})
		if item.is_empty():
			return false
		var locks := _clean_lock_indices(locked_indices, (item.get("subs", []) as Array).size())
		var cost := refine_stone_cost_for(item, locks)
		if refine_stones < cost:
			return false
		var refined := D.reroll_subs(item, rng, locks)
		equipment[slot] = refined
		refine_stones -= cost
		_sync_hp(old_max)
		_emit({"type": "refine", "slot": slot, "name": String(refined.get("name", "")), "cost": cost})
		return true
	if source == "backpack":
		var idx := int(key)
		if idx < 0 or idx >= backpack.size():
			return false
		item = backpack[idx]
		var locks2 := _clean_lock_indices(locked_indices, (item.get("subs", []) as Array).size())
		var cost2 := refine_stone_cost_for(item, locks2)
		if refine_stones < cost2:
			return false
		var refined2 := D.reroll_subs(item, rng, locks2)
		backpack[idx] = refined2
		refine_stones -= cost2
		_sync_hp(old_max)
		_emit({"type": "refine", "slot": String(refined2.get("slot", "")), "name": String(refined2.get("name", "")), "cost": cost2})
		return true
	return false


## 清波后的统一奖励：三选一（2 件装备 + 1 枚古遗物），只能选其中一个；选完进入继续/离开选择。
func choose_reward(index: int) -> bool:
	if state != "reward" or reward_chosen:
		return false
	if index < 0 or index >= reward_choices.size():
		return false
	var choice: Dictionary = reward_choices[index]
	var kind := String(choice.get("kind", ""))
	if kind == "relic":
		var rid := String(choice.get("relic_id", ""))
		var relic := D.relic_by_id(rid)
		if relic.is_empty():
			return false
		var duplicate := relics.has(rid)
		var gained := 0
		if duplicate:
			gained = int(relic.get("shard", 10))
			relic_shards += gained
		else:
			relics.append(rid)
		last_relic_choice = {"id": rid, "name": String(relic.get("name", rid)), "duplicate": duplicate,
			"shards": gained, "rarity": int(relic.get("rarity", 0))}
		last_reward_choice = {"kind": "relic", "id": rid, "name": String(relic.get("name", rid))}
		_emit({"type": "relic", "id": rid, "name": String(relic.get("name", rid)),
			"duplicate": duplicate, "shards": gained})
	elif kind == "item":
		var item: Dictionary = (choice.get("item", {}) as Dictionary).duplicate(true)
		if item.is_empty():
			return false
		var old_max := float(stats().get("max_hp", 100.0))
		backpack.append(item)
		if D.is_compatible(item, class_id):
			var slot := String(item.get("slot", ""))
			if D.EQUIP_SLOTS.has(slot) and (equipment.get(slot, {}) as Dictionary).is_empty():
				backpack.erase(item)
				equipment[slot] = item
		_sync_hp(old_max)
		last_reward_item = item
		last_reward_choice = {"kind": "item", "item": item,
			"slot": String(item.get("slot", "")), "name": String(item.get("name", ""))}
		_emit({"type": "pick", "slot": String(item.get("slot", "")), "name": String(item.get("name", ""))})
	else:
		return false
	reward_chosen = true
	if wave % D.WAVES_PER_ROUND == 0:
		state = "leave_choice"
		_emit({"type": "leave_choice"})
	else:
		state = "rest"
		rest_time = D.REST_DURATION
		_emit({"type": "rest", "seconds": rest_time})
	return true


## 兼容旧调用：只有三选一里那枚古遗物能被 choose_relic 选中；重复获得同一遗物时转为碎片（返回遗物 id；失败返回空串）。
func choose_relic(index: int) -> String:
	if state != "reward" or reward_chosen:
		return ""
	if index < 0 or index >= reward_choices.size():
		return ""
	var choice: Dictionary = reward_choices[index]
	if String(choice.get("kind", "")) != "relic":
		return ""
	var rid := String(choice.get("relic_id", ""))
	if not choose_reward(index):
		return ""
	return rid


func has_relic(relic_id: String) -> bool:
	return relics.has(relic_id)


func relic_count() -> int:
	return relics.size()


func reward_shown_count() -> int:
	return 1 if reward_chosen else 0


func _compute_run_shards() -> void:
	run_shard_base = run_wave_shards
	run_shards_total = run_shard_base + relic_shards


## 选择「继续」后进入中场休息（可跳过）；休息结束进入下一层。
func continue_run() -> bool:
	if state != "leave_choice":
		return false
	state = "rest"
	rest_time = D.REST_DURATION
	_emit({"type": "rest", "seconds": rest_time})
	return true


## 跳过中场休息。
func skip_rest() -> bool:
	if state != "rest":
		return false
	_finish_rest()
	return true


func _finish_rest() -> void:
	if state != "rest":
		return
	rest_time = 0.0
	wave += 1
	state = "playing"
	_emit({"type": "rest_done"})
	_start_wave()


func leave_run() -> bool:
	if state != "leave_choice":
		return false
	_finish_run("extracted")
	return true


func _finish_run(kind: String) -> void:
	_compute_run_shards()
	var items := _clear_run_items()
	if kind == "victory":
		extracted_items = items
		state = "victory"
		last_run_result = {"kind": "victory", "layers": run_layers_cleared, "shards": run_shards_total,
			"base_shards": run_shard_base, "break_level": break_level, "refine_stones": refine_stones,
			"break_upgrades": break_upgrades.duplicate(true)}
		_emit({"type": "victory", "items": extracted_items.duplicate(true), "count": extracted_items.size(),
			"shards": run_shards_total, "base_shards": run_shard_base, "layers": run_layers_cleared})
	else:
		extracted_items = items
		state = "extracted"
		last_run_result = {"kind": "extracted", "layers": run_layers_cleared, "shards": run_shards_total,
			"base_shards": run_shard_base, "break_level": break_level, "refine_stones": refine_stones,
			"break_upgrades": break_upgrades.duplicate(true)}
		_emit({"type": "extracted", "items": extracted_items.duplicate(true), "count": extracted_items.size(),
			"shards": run_shards_total, "base_shards": run_shard_base, "layers": run_layers_cleared})


func _start_wave() -> void:
	_wave_total = D.WAVE_BASE_COUNT + wave
	_wave_spawned = 0
	_spawn_timer = 0.0
	enemies = []
	attack_cd = 0.0
	_ensure_skill_cds(true)
	skill_cd = 0.0
	hero_statuses = []
	var st := stats()
	var wave_sh := float(st.get("wave_shield", 0.0))
	if wave_sh > 0.0:
		shield = minf(D.SHIELD_CAP, shield + wave_sh)
		_emit({"type": "shield", "amount": wave_sh})
	_emit({"type": "wave_start", "wave": wave, "total": _wave_total})


func _spawn_enemy(is_boss: bool) -> void:
	var w := float(wave)
	# 小怪数值削弱到原来的 30%；Boss 保持原数值作为波次首领。
	var weak := 1.0 if is_boss else D.ENEMY_WEAK_SCALE
	var base_hp := (26.0 + 12.0 * w) * weak
	var base_atk := (5.0 + 2.0 * w) * weak
	var shape_idx := int(rng.randi_range(0, 3))
	var shapes := ["triangle", "square", "circle", "diamond"]
	var color_idx := int(rng.randi_range(0, D.ENEMY_COLORS.size() - 1))
	var mastery := D.ENEMY_MASTERY_BASE + D.ENEMY_MASTERY_PER_WAVE * w
	var dtype := "elemental" if shape_idx == 2 else "physical"
	var block_value := D.ENEMY_BLOCK_VALUE_BOSS if is_boss else D.ENEMY_BLOCK_VALUE
	var enemy := {
		"id": _next_id, "name": "残卷首领" if is_boss else "残卷魔物", "x": D.ENEMY_SPAWN_X, "y": D.LANE_Y,
		"hp": base_hp, "max_hp": base_hp, "atk": base_atk,
		"speed": float(rng.randf_range(64.0, 84.0)),
		"attack_interval": 1.6, "attack_range": D.ENEMY_ATTACK_RANGE,
		"attack_cd": float(rng.randf_range(0.4, 1.0)),
		"skill_cd": float(rng.randf_range(2.4, 4.2)), "skill_interval": 4.2,
		"shape": String(shapes[shape_idx]), "color": String(D.ENEMY_COLORS[color_idx]),
		"size": 17.0, "boss": false,
		"wave": wave, "engaged": "", "block_slot": -1,
		"damage_type": dtype, "block_value": block_value, "crit_rate": 6.0 + 1.0 * w,
		"effect_hit": 8.0 + 2.5 * w + (10.0 if is_boss else 0.0),
		"effect_resist": 8.0 + 2.0 * w + (8.0 if is_boss else 0.0),
		"statuses": [], "dot_accum": 0.0,
		"phys_mastery": mastery, "elem_mastery": mastery,
		"phys_resist": mastery, "elem_resist": mastery,
	}
	if is_boss:
		enemy["hp"] = base_hp * 4.2
		enemy["max_hp"] = base_hp * 4.2
		enemy["atk"] = base_atk * 1.35
		enemy["size"] = 30.0
		enemy["boss"] = true
		enemy["shape"] = "square"
		enemy["color"] = "c41e33"
		enemy["speed"] = 42.0
		enemy["damage_type"] = "elemental"
	enemies.append(enemy)
	_next_id += 1


func tick(dt: float) -> void:
	if state == "rest":
		rest_time = maxf(0.0, rest_time - dt)
		if rest_time <= 0.0:
			_finish_rest()
		return
	if state != "playing":
		return
	dt = clampf(dt, 0.0, 0.1)
	elapsed += dt

	# 出怪。
	if _wave_spawned < _wave_total:
		_spawn_timer -= dt
		if _spawn_timer <= 0.0:
			var is_boss := wave % D.WAVES_PER_ROUND == 0 and _wave_spawned >= _wave_total - 1
			_spawn_enemy(is_boss)
			_wave_spawned += 1
			_spawn_timer = 0.72

	var st := stats()
	max_hp = float(st.get("max_hp", 100.0))
	hp = minf(hp, max_hp)
	if float(st.get("regen", 0.0)) > 0.0:
		hp = minf(max_hp, hp + float(st.get("regen", 0.0)) * dt)
	_tick_hero_statuses(dt)
	if state != "playing":
		return
	var defense := float(st.get("def", 0.0))
	var atk := float(st.get("atk", 10.0))
	var interval := float(st.get("atk_interval", 1.0))
	var skill_haste := float(st.get("skill_haste_pct", 0.0))
	var skill_mult := 1.0 + float(st.get("skill_dmg_pct", 0.0)) / 100.0
	var attack_range := float(hero_class.get("attack_range", 120.0))
	var hero_stunned := _has_status(hero_statuses, "stun")

	# 敌人移动到英雄与基地。被阻挡的敌人按槽位同时围攻英雄，眩晕中的敌人停留在原地。
	enemies.sort_custom(func(a, b): return float(a.get("x", 0.0)) > float(b.get("x", 0.0)))
	var st_block := int(st.get("block", 1))
	var occupied: Dictionary = {}
	for e in enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		if String(e.get("engaged", "")) == "hero":
			var slot0 := int(e.get("block_slot", -1))
			if slot0 >= 0 and slot0 < st_block:
				occupied[slot0] = true
	for idx in enemies.size():
		var e: Dictionary = enemies[idx]
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		e["attack_cd"] = maxf(0.0, float(e.get("attack_cd", 0.0)) - dt)
		e["skill_cd"] = maxf(0.0, float(e.get("skill_cd", 0.0)) - dt)
		_tick_enemy_statuses(e, dt)
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		var engaged := String(e.get("engaged", ""))
		var ex := float(e.get("x", 0.0))
		var ey := float(e.get("y", D.LANE_Y))
		var stunned := _has_status(e.get("statuses", []), "stun")
		if stunned:
			if engaged == "hero":
				var off_s := D.enemy_block_slot_offset(int(e.get("block_slot", 0)), st_block)
				ex = D.HERO_X + off_s.x
				ey = D.HERO_Y + off_s.y
			e["x"] = ex
			e["y"] = ey
			continue
		if engaged == "":
			ex = minf(ex + float(e.get("speed", 70.0)) * dt, D.BASE_X - D.BASE_STOP_GAP)
			if ex >= D.HERO_X - D.ENEMY_MIN_STOP and state == "playing":
				var free_slot := -1
				for i in st_block:
					if not occupied.has(i):
						free_slot = i
						break
				if free_slot >= 0:
					var off := D.enemy_block_slot_offset(free_slot, st_block)
					ex = D.HERO_X + off.x
					ey = D.HERO_Y + off.y
					e["engaged"] = "hero"
					e["block_slot"] = free_slot
					occupied[free_slot] = true
					engaged = "hero"
				else:
					e["engaged"] = "base"
					engaged = "base"
			e["x"] = ex
			e["y"] = ey
		elif engaged == "hero":
			var off2 := D.enemy_block_slot_offset(int(e.get("block_slot", 0)), st_block)
			ex = D.HERO_X + off2.x
			ey = D.HERO_Y + off2.y
			e["x"] = ex
			e["y"] = ey
		if engaged == "base":
			ex = minf(ex + float(e.get("speed", 70.0)) * dt, D.BASE_X - D.BASE_STOP_GAP)
			ey = D.LANE_Y
			e["x"] = ex
			e["y"] = ey
		var pos := Vector2(float(e.get("x", 0.0)), float(e.get("y", D.LANE_Y)))
		var target := ""
		if engaged == "hero" and state == "playing":
			target = "hero"
		elif engaged == "base" and float(e.get("x", 0.0)) >= D.BASE_X - D.BASE_STOP_GAP - 0.5:
			target = "base"
		if target == "":
			continue
		if float(e.get("skill_cd", 0.0)) <= 0.0:
			e["skill_cd"] = float(e.get("skill_interval", 4.2))
			var evx := pos.x if target == "hero" else D.BASE_X
			var evy := (pos.y - 34.0) if target == "hero" else (D.LANE_Y - 40.0)
			_emit({"type": "enemy_skill", "x": evx, "y": evy, "target": target})
			if target == "hero":
				_damage_hero(float(e.get("atk", 5.0)) * 1.75, defense, e)
				if state == "playing":
					var is_boss_e := bool(e.get("boss", false))
					_try_apply_hero_status("erosion", 0.55 if is_boss_e else 0.40, 4.0, float(e.get("atk", 5.0)) * 0.30, e)
					if is_boss_e and state == "playing":
						_try_apply_hero_status("stun", 0.40, 1.2, 0.0, e)
			else:
				_damage_base(float(e.get("atk", 5.0)) * 1.75, e)
		elif float(e.get("attack_cd", 0.0)) <= 0.0:
			e["attack_cd"] = float(e.get("attack_interval", 1.6))
			if target == "hero":
				_damage_hero(float(e.get("atk", 5.0)), defense, e)
			else:
				_damage_base(float(e.get("atk", 5.0)), e)
		if state != "playing":
			return

	# 英雄普通攻击与携带的战技（各自独立冷却，眩晕时暂停行动）。
	attack_cd = maxf(0.0, attack_cd - dt)
	_ensure_skill_cds()
	for i in skill_cds.size():
		skill_cds[i] = maxf(0.0, float(skill_cds[i]) - dt)
	skill_cd = float(skill_cds[0]) if skill_cds.size() > 0 else 0.0
	if not hero_stunned:
		if attack_cd <= 0.0:
			var target2 := _nearest_enemy_in_range(attack_range)
			if not target2.is_empty():
				attack_cd = interval
				_damage_enemy(target2, atk, "hit")
		if state != "playing":
			return
		for i in skill_cds.size():
			if state != "playing":
				return
			if float(skill_cds[i]) > 0.0:
				continue
			if i >= active_skills.size():
				continue
			var sk := D.skill_by_id(class_id, String(active_skills[i]))
			if sk.is_empty():
				continue
			if bool(sk.get("self_cast", false)):
				var need_heal := float(sk.get("heal_pct", 0.0)) > 0.0 and hp < max_hp - 0.01
				var need_shield := float(sk.get("shield_pct", 0.0)) > 0.0 and shield < D.SHIELD_CAP - 0.01
				if not need_heal and not need_shield:
					continue
				skill_cds[i] = float(sk.get("cd", 6.0)) / (1.0 + skill_haste / 100.0)
				_cast_active_skill(sk, atk, [], skill_mult)
				continue
			var in_range: Array = _enemies_in_range(float(sk.get("radius", 120.0)))
			if in_range.is_empty():
				continue
			skill_cds[i] = float(sk.get("cd", 5.0)) / (1.0 + skill_haste / 100.0)
			_cast_active_skill(sk, atk, in_range, skill_mult)
		if skill_cds.size() > 0:
			skill_cd = float(skill_cds[0])

	if state != "playing":
		return
	_cleanup_dead()

	# 清完一波：三选一；每轮（5 波）结束才在选完后进入离开/继续选择，其余波自动进入中场休息。
	if _wave_spawned >= _wave_total and enemies.is_empty():
		run_layers_cleared += 1
		var shard_gain := D.wave_shard_reward(run_layers_cleared)
		if shard_gain > 0:
			run_wave_shards += shard_gain
			_emit({"type": "shards", "amount": shard_gain, "total": run_wave_shards})
		refine_stones += D.REFINE_STONES_PER_WAVE
		_emit({"type": "refine_stones", "amount": D.REFINE_STONES_PER_WAVE, "total": refine_stones})
		_emit({"type": "wave_clear", "wave": wave, "layers": run_layers_cleared})
		state = "reward"
		reward_chosen = false
		piece_tokens += 1
		reward_choices = _roll_reward_choices()
		_emit({"type": "reward"})
		return


func _nearest_enemy_in_range(limit: float) -> Dictionary:
	var best: Dictionary = {}
	var best_dx := 1e9
	for e in enemies:
		var dx := absf(float(e.get("x", 0.0)) - D.HERO_X)
		if dx <= limit and dx < best_dx:
			best = e
			best_dx = dx
	return best


func _enemies_in_range(radius: float) -> Array:
	var out: Array = []
	for e in enemies:
		var dx := absf(float(e.get("x", 0.0)) - D.HERO_X)
		if dx <= radius:
			out.append(e)
	out.sort_custom(func(a, b):
		return absf(float(a.get("x", 0.0)) - D.HERO_X) < absf(float(b.get("x", 0.0)) - D.HERO_X))
	return out


func _cast_active_skill(skill: Dictionary, atk: float, targets: Array, skill_mult: float) -> void:
	var skill_name := String(skill.get("name", "技能"))
	var color := String(hero_class.get("color", "f0c040"))
	var radius := float(skill.get("radius", 120.0))
	var style := "ring"
	if String(hero_class.get("damage_type", "physical")) == "physical" and class_id in ["diamond"]:
		style = "arrow"
	elif bool(skill.get("self_cast", false)):
		style = "self"
	_emit({"type": "skill", "name": skill_name, "color": color, "radius": radius,
		"style": style, "x": D.HERO_X, "y": D.HERO_Y})
	var st := stats()
	var raw_shield := float(skill.get("shield", 0.0))
	var shield_pct := float(skill.get("shield_pct", 0.0))
	if shield_pct > 0.0:
		raw_shield += float(st.get("max_hp", 100.0)) * shield_pct
	if raw_shield > 0.0:
		var gain := raw_shield * (1.0 + float(st.get("shield_gain_pct", 0.0)) / 100.0)
		var before := shield
		shield = minf(D.SHIELD_CAP, shield + gain)
		_emit({"type": "shield", "amount": shield - before, "x": D.HERO_X, "y": D.HERO_Y})
	var heal_pct := float(skill.get("heal_pct", 0.0))
	if heal_pct > 0.0:
		var before_hp := hp
		hp = minf(float(st.get("max_hp", 100.0)), hp + float(st.get("max_hp", 100.0)) * heal_pct)
		_emit({"type": "heal", "amount": hp - before_hp, "x": D.HERO_X, "y": D.HERO_Y})
	var max_targets := int(skill.get("max_targets", 0))
	var hit_targets: Array = targets if max_targets <= 0 else targets.slice(0, mini(max_targets, targets.size()))
	var effect: Dictionary = skill.get("effect", {})
	var mult := float(skill.get("dmg", 1.0)) * skill_mult
	for e in hit_targets:
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		_emit({"type": "skill_hit", "x": float(e.get("x", 0.0)), "y": float(e.get("y", D.LANE_Y)),
			"color": color, "skill": skill_name, "style": style})
		_damage_enemy(e, atk * mult, "skill")
		if not effect.is_empty() and float(e.get("hp", 0.0)) > 0.0:
			_try_apply_enemy_status(e, String(effect.get("status", "")),
				float(effect.get("chance", 0.5)), float(effect.get("duration", 3.0)),
				atk * float(effect.get("value", 0.0)))


func _has_status(statuses: Array, status_id: String) -> bool:
	for s in statuses:
		if String(s.get("id", "")) == status_id and float(s.get("time", 0.0)) > 0.0:
			return true
	return false


func _tick_enemy_statuses(enemy: Dictionary, dt: float) -> void:
	var arr: Array = enemy.get("statuses", [])
	if arr.is_empty():
		return
	var keep: Array = []
	for st_eff in arr:
		st_eff["time"] = float(st_eff.get("time", 0.0)) - dt
		if String(st_eff.get("id", "")) == "erosion" and float(enemy.get("hp", 0.0)) > 0.0:
			var dmg := maxf(0.1, float(st_eff.get("dps", 0.0)) * dt)
			enemy["hp"] = float(enemy.get("hp", 0.0)) - dmg
			total_damage += dmg
			enemy["dot_accum"] = float(enemy.get("dot_accum", 0.0)) + dmg
			if float(enemy.get("dot_accum", 0.0)) >= 0.5:
				enemy["dot_accum"] = 0.0
				_emit({"type": "hit", "kind": "erosion", "x": float(enemy.get("x", 0.0)),
					"y": float(enemy.get("y", D.LANE_Y)) - float(enemy.get("size", 17.0)) - 16.0,
					"amount": dmg * 30.0, "target": String(enemy.get("shape", "circle")), "dot": true})
		if float(st_eff.get("time", 0.0)) > 0.0:
			keep.append(st_eff)
	enemy["statuses"] = keep


func _try_apply_enemy_status(enemy: Dictionary, status_id: String, chance: float, duration: float, dot_dps: float = 0.0) -> bool:
	if status_id == "" or enemy.is_empty() or float(enemy.get("hp", 0.0)) <= 0.0:
		return false
	if not D.STATUSES.has(status_id):
		return false
	var st := stats()
	var actual := clampf(chance * (1.0 + (float(st.get("effect_hit", 0.0)) - float(enemy.get("effect_resist", 0.0))) / 100.0), 0.05, 1.0)
	var applied := rng.randf() < actual
	_emit({"type": "status", "target": "enemy", "status": status_id, "applied": applied,
		"x": float(enemy.get("x", 0.0)), "y": float(enemy.get("y", D.LANE_Y)) - float(enemy.get("size", 17.0)) - 30.0})
	if not applied:
		return false
	var arr: Array = enemy.get("statuses", [])
	var found := false
	for st_eff in arr:
		if String(st_eff.get("id", "")) == status_id:
			st_eff["time"] = maxf(float(st_eff.get("time", 0.0)), duration)
			if dot_dps > 0.0:
				st_eff["dps"] = maxf(float(st_eff.get("dps", 0.0)), dot_dps)
			found = true
	if not found:
		var entry := {"id": status_id, "time": duration}
		if dot_dps > 0.0:
			entry["dps"] = dot_dps
		arr.append(entry)
	enemy["statuses"] = arr
	return true


func _tick_hero_statuses(dt: float) -> void:
	var keep: Array = []
	for st_eff in hero_statuses:
		st_eff["time"] = float(st_eff.get("time", 0.0)) - dt
		if String(st_eff.get("id", "")) == "erosion" and hp > 0.0:
			var dmg := float(st_eff.get("dps", 0.0)) * dt
			hp = maxf(0.0, hp - dmg)
			_hero_dot_accum += dmg
			if _hero_dot_accum >= 0.5:
				_hero_dot_accum = 0.0
				_emit({"type": "hit", "kind": "enemy", "x": D.HERO_X, "y": D.HERO_Y - 34.0,
					"amount": maxf(0.1, dmg * 30.0), "dot": true, "erosion": true})
		if float(st_eff.get("time", 0.0)) > 0.0:
			keep.append(st_eff)
	hero_statuses = keep
	if hp <= 0.0 and state == "playing":
		_defeat()


func _try_apply_hero_status(status_id: String, chance: float, duration: float, dot_dps: float, attacker: Dictionary) -> bool:
	if status_id == "" or state != "playing":
		return false
	if not D.STATUSES.has(status_id):
		return false
	var st := stats()
	var enemy_hit := float(attacker.get("effect_hit", 0.0)) if not attacker.is_empty() else 0.0
	var actual := clampf(chance * (1.0 + (enemy_hit - float(st.get("effect_resist", 0.0))) / 100.0), 0.05, 1.0)
	var applied := rng.randf() < actual
	_emit({"type": "status", "target": "hero", "status": status_id, "applied": applied,
		"x": D.HERO_X, "y": D.HERO_Y - 46.0})
	if not applied:
		return false
	var found := false
	for st_eff in hero_statuses:
		if String(st_eff.get("id", "")) == status_id:
			st_eff["time"] = maxf(float(st_eff.get("time", 0.0)), duration)
			if dot_dps > 0.0:
				st_eff["dps"] = maxf(float(st_eff.get("dps", 0.0)), dot_dps)
			found = true
	if not found:
		var entry := {"id": status_id, "time": duration}
		if dot_dps > 0.0:
			entry["dps"] = dot_dps
		hero_statuses.append(entry)
	return true


## 精通与抵抗为加减关系：每 100 点精通对同等级目标 +1% 伤害，抵抗反向抵消。
func _mastery_mult(attack_value: float, resist_value: float) -> float:
	return maxf(0.2, 1.0 + (attack_value - resist_value) / 10000.0)


func _enemy_mastery_of(enemy: Dictionary, dtype: String) -> float:
	return float(enemy.get("phys_mastery" if dtype == "physical" else "elem_mastery", 0.0))


func _enemy_resist_of(enemy: Dictionary, dtype: String) -> float:
	return float(enemy.get("phys_resist" if dtype == "physical" else "elem_resist", 0.0))


func _damage_enemy(enemy: Dictionary, amount: float, kind: String) -> void:
	if float(enemy.get("hp", 0.0)) <= 0.0:
		return
	var st := stats()
	var pos_y := float(enemy.get("y", D.LANE_Y)) - float(enemy.get("size", 17.0)) - 16.0
	var pos_x := float(enemy.get("x", 0.0))
	# 会心。
	var critical := rng.randf() * 100.0 < float(st.get("crit_rate", 0.0))
	var dmg := amount * (float(st.get("crit_dmg", 150.0)) / 100.0 if critical else 1.0)
	# 精通 vs 抵抗（按英雄伤害类型取对应数值）。
	var dtype := String(st.get("damage_type", "physical"))
	var mastery := float(st.get("phys_mastery" if dtype == "physical" else "elem_mastery", 0.0))
	dmg *= _mastery_mult(mastery, _enemy_resist_of(enemy, dtype))
	# 格挡值同时决定格挡率与格挡减伤；已移除精准。
	var enemy_bv := float(enemy.get("block_value", D.ENEMY_BLOCK_VALUE))
	var block_chance := clampf(enemy_bv * 0.005, 0.0, 0.6)
	var blocked := rng.randf() < block_chance
	if blocked:
		dmg *= 1.0 - clampf(enemy_bv * 0.01, 0.0, 0.8)
	if _has_status(enemy.get("statuses", []), "armor_break"):
		dmg *= D.ARMOR_BREAK_TAKEN
	if _has_status(enemy.get("statuses", []), "armor_break") or _has_status(enemy.get("statuses", []), "erosion"):
		dmg *= 1.0 + float(st.get("afflicted_dmg_pct", 0.0)) / 100.0
	dmg = maxf(1.0, dmg)
	enemy["hp"] = float(enemy.get("hp", 0.0)) - dmg
	total_damage += dmg
	_emit({"type": "hit", "kind": kind, "x": pos_x, "y": pos_y,
		"amount": dmg, "target": String(enemy.get("shape", "circle")),
		"skill": kind == "skill", "crit": critical, "blocked": blocked, "damage_type": dtype,
		"enemy_boss": bool(enemy.get("boss", false))})


func _damage_hero(raw: float, defense: float, attacker: Dictionary = {}) -> void:
	var st := stats()
	var dtype := String(attacker.get("damage_type", "physical")) if not attacker.is_empty() else "physical"
	var mult := 1.0
	if not attacker.is_empty():
		var resist := float(st.get("phys_resist" if dtype == "physical" else "elem_resist", 0.0))
		mult = _mastery_mult(_enemy_mastery_of(attacker, dtype), resist)
	var dmg := raw * mult * (1.0 - defense / (defense + 100.0))
	var blocked := false
	# 格挡值同时决定格挡率与格挡减伤。
	var hero_bv := float(st.get("block_value", 0.0))
	var block_chance := clampf(hero_bv * 0.005, 0.0, 0.6)
	if rng.randf() < block_chance:
		blocked = true
		dmg *= 1.0 - clampf(hero_bv * 0.01, 0.0, 0.8)
	# 敌方暴击：暴击抵抗可降低概率。
	var enemy_crit := false
	if not attacker.is_empty():
		var base_crit := float(attacker.get("crit_rate", 5.0)) + float(wave) * 1.0
		var crit_chance := clampf((base_crit - float(st.get("crit_res", 0.0))) / 100.0, 0.0, 0.5)
		if rng.randf() < crit_chance:
			enemy_crit = true
			dmg *= 1.5
	var absorbed := 0.0
	if shield > 0.0:
		absorbed = minf(shield, dmg)
		shield -= absorbed
		dmg -= absorbed
	if dmg > 0.0:
		hp = maxf(0.0, hp - dmg)
	_emit({"type": "hit", "kind": "enemy", "x": D.HERO_X, "y": D.HERO_Y - 34.0,
		"amount": dmg + absorbed, "blocked": blocked, "absorbed": absorbed > 0.0, "crit": enemy_crit})
	if hp <= 0.0 and state == "playing":
		_defeat()


func _damage_base(raw: float, attacker: Dictionary) -> void:
	if state != "playing":
		return
	var mult := 1.0
	if not attacker.is_empty():
		var dtype := String(attacker.get("damage_type", "physical"))
		mult = _mastery_mult(_enemy_mastery_of(attacker, dtype), 0.0)
	var dmg := maxf(1.0, raw * mult)
	base_hp = maxf(0.0, base_hp - dmg)
	_emit({"type": "hit", "kind": "base", "x": D.BASE_X, "y": D.LANE_Y - 38.0, "amount": dmg, "crit": false})
	if base_hp <= 0.0:
		_defeat()


func _defeat() -> void:
	if state != "playing":
		return
	lost_items = _clear_run_items()
	last_run_result = {"kind": "defeat", "layers": run_layers_cleared, "shards": 0, "refine_stones": refine_stones}
	state = "defeat"
	_emit({"type": "defeat", "lost": lost_items.duplicate(true), "count": lost_items.size()})


func _cleanup_dead() -> void:
	var alive: Array = []
	for e in enemies:
		if float(e.get("hp", 0.0)) <= 0.0:
			total_kills += 1
			_emit({"type": "death", "x": float(e.get("x", 0.0)), "y": float(e.get("y", D.LANE_Y)),
				"boss": bool(e.get("boss", false))})
		else:
			alive.append(e)
	enemies = alive


func _roll_relic_options() -> Array:
	var ids: Array = []
	for relic in D.RELICS:
		ids.append(String(relic.get("id", "")))
	for i in range(ids.size() - 1, 0, -1):
		var j := int(rng.randi_range(0, i))
		var tmp = ids[i]
		ids[i] = ids[j]
		ids[j] = tmp
	var out: Array = []
	for i in mini(3, ids.size()):
		out.append(ids[i])
	return out


## 清波奖励三选一：2 件随机装备 + 1 枚随机古遗物，洗牌后发给玩家只选其一。
func _roll_reward_choices() -> Array:
	var out: Array = []
	var items := _roll_rewards()
	for i in mini(2, items.size()):
		out.append({"kind": "item", "item": items[i]})
	var relic_ids := _roll_relic_options()
	if not relic_ids.is_empty():
		out.append({"kind": "relic", "relic_id": String(relic_ids[0])})
	for i in range(out.size() - 1, 0, -1):
		var j := int(rng.randi_range(0, i))
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


func _roll_rewards() -> Array:
	var slots: Array = D.EQUIP_SLOTS.duplicate()
	for i in range(slots.size() - 1, 0, -1):
		var j := int(rng.randi_range(0, i))
		var tmp = slots[i]
		slots[i] = slots[j]
		slots[j] = tmp
	var out: Array = []
	for i in mini(3, slots.size()):
		var slot := String(slots[i])
		var rarity := D.roll_rarity(rng)
		out.append(D.make_item(slot, rarity, rng, class_id))
	return out


func take_events() -> Array:
	var out: Array = events.duplicate()
	events.clear()
	return out


func _emit(ev: Dictionary) -> void:
	events.append(ev)
	var t := String(ev.get("type", ""))
	var line := ""
	match t:
		"wave_start":
			line = "第 %d 层开始，敌人 ×%d" % [int(ev.get("wave", 1)), int(ev.get("total", 0))]
		"wave_clear":
			line = "第 %d 层清理完成" % int(ev.get("wave", 1))
		"refine_stones":
			line = "洗练石 +%d（共 %d）" % [int(ev.get("amount", 0)), int(ev.get("total", 0))]
		"shards":
			line = "残片 +%d（本局 %d）" % [int(ev.get("amount", 0)), int(ev.get("total", 0))]
		"skill":
			line = "施放【%s】" % String(ev.get("name", ""))
		"skill_hit":
			line = "【%s】命中" % String(ev.get("skill", ""))
		"hit":
			if String(ev.get("kind", "")) == "enemy" or String(ev.get("kind", "")) == "base":
				line = "受到 %.1f 伤害%s%s" % [float(ev.get("amount", 0.0)),
					"（暴击）" if bool(ev.get("crit", false)) else "",
					"（格挡）" if bool(ev.get("blocked", false)) else ""]
		"heal":
			line = "回复 %.1f 生命" % float(ev.get("amount", 0.0))
		"shield":
			line = "获得 %.1f 护盾" % float(ev.get("amount", 0.0))
		"pick":
			line = "获得装备【%s】" % String(ev.get("name", ""))
		"relic":
			if bool(ev.get("duplicate", false)):
				line = "重复古遗物【%s】转化为 %d 残片" % [String(ev.get("name", "")), int(ev.get("shards", 0))]
			else:
				line = "获得古遗物【%s】" % String(ev.get("name", ""))
		"rest":
			line = "进入中场休息"
		"rest_done":
			line = "继续挑战下一层"
		"victory":
			line = "通关！带出装备，获得残片 %d" % int(ev.get("shards", 0))
		"extracted":
			line = "离开残卷，获得残片 %d" % int(ev.get("shards", 0))
		"defeat":
			line = "挑战失败，本局装备丢失，无残片"
		"death":
			line = "击败敌人"
		"enemy_skill":
			line = "敌人施放技能"
		"refine":
			line = "洗练了【%s】" % String(ev.get("name", ""))
		"reward":
			line = "选择一件装备与一枚古遗物"
	if line != "":
		battle_log.append({"t": elapsed, "text": line})
		while battle_log.size() > 80:
			battle_log.pop_front()
