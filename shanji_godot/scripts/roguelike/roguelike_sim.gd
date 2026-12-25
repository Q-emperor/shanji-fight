extends RefCounted
class_name RoguelikeSim

## 肉鸽塔防：纯逻辑模拟，界面只负责画和点。
## 状态：select（选英雄）/ playing / reward（三选一装备）/ leave_choice（离开或继续）/
##       victory（通关并带出）/ extracted（主动离开并带出）/ defeat（阵亡，本局装备全丢）。

const D := preload("res://scripts/roguelike/roguelike_data.gd")

var rng := RandomNumberGenerator.new()
var state := "select"
var class_id := ""
var hero_class: Dictionary = {}
var wave := 0
var pieces: Array = []
var piece_tokens := 0
var free_refines := 0
var equipment: Dictionary = {}
var backpack: Array = []
var enemies: Array = []
var reward_options: Array = []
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
var total_kills := 0
var total_damage := 0.0
var events: Array = []
var _wave_total := 0
var _wave_spawned := 0
var _spawn_timer := 0.0
var _next_id := 1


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
	free_refines = 0
	equipment = D.empty_equipment()
	backpack = []
	enemies = []
	reward_options = []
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
	total_kills = 0
	total_damage = 0.0
	events = []
	_wave_total = 0
	_wave_spawned = 0
	_spawn_timer = 0.0
	_next_id = 1


func start_run(cid: String) -> void:
	_reset_run_state()
	hero_class = D.class_by_id(cid).duplicate(true)
	class_id = String(hero_class.get("id", "triangle"))
	state = "playing"
	wave = 1
	piece_tokens = D.START_PIECE_TOKENS
	free_refines = 0
	attack_cd = 0.0
	skill_cd = 0.0
	var st := stats()
	max_hp = float(st.get("max_hp", 100.0))
	hp = max_hp
	base_max_hp = D.BASE_MAX_HP
	base_hp = base_max_hp
	_start_wave()


func stats() -> Dictionary:
	var flat: Dictionary = {}
	for stat in D.STATS:
		flat[stat] = 0.0
	for slot in D.EQUIP_SLOTS:
		var item: Dictionary = equipment.get(slot, {})
		if item.is_empty():
			continue
		for entry in D.item_stat_entries(item):
			var key := String(entry.get("stat", ""))
			if flat.has(key):
				flat[key] = float(flat[key]) + float(entry.get("value", 0.0))
	var counts := piece_buff_counts()
	var soldier := int(counts.get("soldier", 0))
	var horses := int(counts.get("horse", 0))
	var atk := (float(hero_class.get("atk", 10.0)) + float(flat.get("atk", 0.0))) \
			* (1.0 + D.SOLDIER_BUFF_DMG * soldier)
	var mhp := float(hero_class.get("hp", 100.0)) + float(flat.get("hp", 0.0))
	var defense := float(hero_class.get("def", 0.0)) + float(flat.get("def", 0.0))
	var haste_pct := D.HORSE_BUFF_HASTE * horses
	var scd := float(hero_class.get("skill_cd", 5.0)) / (1.0 + haste_pct / 100.0)
	var interval := float(hero_class.get("atk_interval", 1.0)) / (1.0 + float(flat.get("atkspd_pct", 0.0)) / 100.0)
	return {
		"atk": atk, "max_hp": mhp, "def": defense, "armor": defense,
		"regen": float(flat.get("regen", 0.0)), "atkspd_pct": float(flat.get("atkspd_pct", 0.0)),
		"skill_cd": scd, "atk_interval": interval,
		"soldiers": soldier, "horses": horses,
		"block": maxi(0, int(hero_class.get("block", 1))),
		"damage_type": String(hero_class.get("damage_type", "physical")),
		"crit_rate": clampf(float(hero_class.get("crit_rate", 0.0)) + float(flat.get("crit_rate", 0.0)), 0.0, 100.0),
		"crit_dmg": maxf(100.0, float(hero_class.get("crit_dmg", 150.0)) + float(flat.get("crit_dmg", 0.0))),
		"block_rate": clampf(float(hero_class.get("block_rate", 0.0)) + float(flat.get("block_rate", 0.0)), 0.0, 100.0),
		"block_resist": clampf(float(hero_class.get("block_resist", 0.0)) + float(flat.get("block_resist", 0.0)), 0.0, 100.0),
		"accuracy": maxf(0.0, float(hero_class.get("accuracy", 0.0)) + float(flat.get("accuracy", 0.0))),
		"phys_mastery": float(hero_class.get("phys_mastery", 0.0)) + float(flat.get("phys_mastery", 0.0)),
		"elem_mastery": float(hero_class.get("elem_mastery", 0.0)) + float(flat.get("elem_mastery", 0.0)),
		"phys_resist": float(hero_class.get("phys_resist", 0.0)) + float(flat.get("phys_resist", 0.0)),
		"elem_resist": float(hero_class.get("elem_resist", 0.0)) + float(flat.get("elem_resist", 0.0)),
	}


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
func refine_item(source: String, key) -> bool:
	if not _can_manage_items():
		return false
	if free_refines <= 0:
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
		var refined := D.reroll_subs(item, rng)
		equipment[slot] = refined
		free_refines -= 1
		_sync_hp(old_max)
		_emit({"type": "refine", "slot": slot, "name": String(refined.get("name", ""))})
		return true
	if source == "backpack":
		var idx := int(key)
		if idx < 0 or idx >= backpack.size():
			return false
		item = backpack[idx]
		var refined2 := D.reroll_subs(item, rng)
		backpack[idx] = refined2
		free_refines -= 1
		_sync_hp(old_max)
		_emit({"type": "refine", "slot": String(refined2.get("slot", "")), "name": String(refined2.get("name", ""))})
		return true
	return false


func choose_reward(index: int) -> bool:
	if state != "reward":
		return false
	if index < 0 or index >= reward_options.size():
		return false
	var item: Dictionary = (reward_options[index] as Dictionary).duplicate(true)
	var old_max := float(stats().get("max_hp", 100.0))
	backpack.append(item)
	if D.is_compatible(item, class_id):
		var slot := String(item.get("slot", ""))
		if D.EQUIP_SLOTS.has(slot) and (equipment.get(slot, {}) as Dictionary).is_empty():
			backpack.erase(item)
			equipment[slot] = item
	_sync_hp(old_max)
	last_reward_item = item
	reward_options = []
	state = "leave_choice"
	_emit({"type": "pick", "slot": String(item.get("slot", "")), "name": String(item.get("name", ""))})
	return true


func continue_run() -> bool:
	if state != "leave_choice":
		return false
	wave += 1
	state = "playing"
	_start_wave()
	return true


func leave_run() -> bool:
	if state != "leave_choice":
		return false
	extracted_items = _clear_run_items()
	state = "extracted"
	_emit({"type": "extracted", "items": extracted_items.duplicate(true), "count": extracted_items.size()})
	return true


func _start_wave() -> void:
	_wave_total = D.WAVE_BASE_COUNT + wave
	_wave_spawned = 0
	_spawn_timer = 0.0
	enemies = []
	attack_cd = 0.0
	skill_cd = 0.0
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
	var block_rate := D.ENEMY_BOSS_BLOCK_RATE if is_boss else D.ENEMY_BLOCK_RATE
	var enemy := {
		"id": _next_id, "x": D.ENEMY_SPAWN_X, "y": D.LANE_Y,
		"hp": base_hp, "max_hp": base_hp, "atk": base_atk,
		"speed": float(rng.randf_range(64.0, 84.0)),
		"attack_interval": 1.6, "attack_range": D.ENEMY_ATTACK_RANGE,
		"attack_cd": float(rng.randf_range(0.4, 1.0)),
		"skill_cd": float(rng.randf_range(2.4, 4.2)), "skill_interval": 4.2,
		"shape": String(shapes[shape_idx]), "color": String(D.ENEMY_COLORS[color_idx]),
		"size": 17.0, "boss": false,
		"wave": wave, "engaged": "", "block_slot": -1,
		"damage_type": dtype, "block_rate": block_rate, "block_resist": D.ENEMY_BLOCK_RESIST,
		"accuracy": 0.0,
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
	if state != "playing":
		return
	dt = clampf(dt, 0.0, 0.1)

	# 出怪。
	if _wave_spawned < _wave_total:
		_spawn_timer -= dt
		if _spawn_timer <= 0.0:
			var is_boss := wave >= D.MAX_WAVE and _wave_spawned >= _wave_total - 1
			_spawn_enemy(is_boss)
			_wave_spawned += 1
			_spawn_timer = 0.72

	var st := stats()
	max_hp = float(st.get("max_hp", 100.0))
	hp = minf(hp, max_hp)
	if float(st.get("regen", 0.0)) > 0.0:
		hp = minf(max_hp, hp + float(st.get("regen", 0.0)) * dt)
	var defense := float(st.get("def", 0.0))
	var atk := float(st.get("atk", 10.0))
	var interval := float(st.get("atk_interval", 1.0))
	var scd := float(st.get("skill_cd", 5.0))
	var attack_range := float(hero_class.get("attack_range", 120.0))
	var skill_radius := float(hero_class.get("skill_radius", 120.0))

	# 敌人移动与阻挡：最多 block 只被英雄挡住并一起攻击英雄；多余的小怪绕过英雄攻击基地。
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
		var engaged := String(e.get("engaged", ""))
		var ex := float(e.get("x", 0.0))
		var ey := float(e.get("y", D.LANE_Y))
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

	# 英雄攻击。
	attack_cd = maxf(0.0, attack_cd - dt)
	skill_cd = maxf(0.0, skill_cd - dt)
	if attack_cd <= 0.0:
		var target := _nearest_enemy_in_range(attack_range)
		if not target.is_empty():
			attack_cd = interval
			_damage_enemy(target, atk, "hit")
	if state != "playing":
		return
	if skill_cd <= 0.0:
		var in_skill: Array = _enemies_in_range(skill_radius)
		if not in_skill.is_empty():
			skill_cd = scd
			_cast_skill(atk, in_skill)
			if state != "playing":
				return

	_cleanup_dead()

	# 清完一波：非最后一波弹出三选一；最后一波通关并带出装备。
	if _wave_spawned >= _wave_total and enemies.is_empty():
		if wave >= D.MAX_WAVE:
			extracted_items = _clear_run_items()
			state = "victory"
			_emit({"type": "victory", "items": extracted_items.duplicate(true), "count": extracted_items.size()})
		else:
			state = "reward"
			piece_tokens += 1
			free_refines += D.FREE_REFINES_PER_WAVE
			reward_options = _roll_rewards()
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


func _cast_skill(atk: float, targets: Array) -> void:
	var skill_name := String(hero_class.get("skill_name", "技能"))
	var color := String(hero_class.get("color", "f0c040"))
	var radius := float(hero_class.get("skill_radius", 120.0))
	_emit({"type": "skill", "name": skill_name, "color": color, "radius": radius,
		"x": D.HERO_X, "y": D.HERO_Y})
	var mult := float(hero_class.get("skill_dmg", 1.5))
	if class_id == "square":
		shield = minf(80.0, shield + 35.0)
		_emit({"type": "shield", "amount": 35.0})
	if class_id == "diamond":
		for i in mini(targets.size(), 3):
			_damage_enemy(targets[i], atk * mult, "skill")
	else:
		for e in targets:
			_damage_enemy(e, atk * mult, "skill")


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
	# 精准抵消敌方格挡率；敌人格挡时按格挡伤害抵抗减伤。
	var block_chance := clampf(float(enemy.get("block_rate", D.ENEMY_BLOCK_RATE)) - float(st.get("accuracy", 0.0)) / 100.0, 0.0, 0.6)
	var blocked := rng.randf() < block_chance
	if blocked:
		dmg *= 1.0 - clampf(float(enemy.get("block_resist", D.ENEMY_BLOCK_RESIST)) / 100.0, 0.0, 1.0)
	dmg = maxf(1.0, dmg)
	enemy["hp"] = float(enemy.get("hp", 0.0)) - dmg
	total_damage += dmg
	_emit({"type": "hit", "kind": kind, "x": pos_x, "y": pos_y,
		"amount": dmg, "target": String(enemy.get("shape", "circle")),
		"skill": kind == "skill", "crit": critical, "blocked": blocked, "damage_type": dtype})


func _damage_hero(raw: float, defense: float, attacker: Dictionary = {}) -> void:
	var st := stats()
	var dtype := String(attacker.get("damage_type", "physical")) if not attacker.is_empty() else "physical"
	var mult := 1.0
	if not attacker.is_empty():
		var resist := float(st.get("phys_resist" if dtype == "physical" else "elem_resist", 0.0))
		mult = _mastery_mult(_enemy_mastery_of(attacker, dtype), resist)
	var dmg := raw * mult * (1.0 - defense / (defense + 100.0))
	var blocked := false
	# 敌方精准抵消英雄格挡率。
	var enemy_accuracy := float(attacker.get("accuracy", 0.0)) if not attacker.is_empty() else 0.0
	var block_chance := clampf(float(st.get("block_rate", 0.0)) - enemy_accuracy, 0.0, 100.0)
	if rng.randf() * 100.0 < block_chance:
		blocked = true
		dmg *= 1.0 - clampf(float(st.get("block_resist", 0.0)) / 100.0, 0.0, 1.0)
	var absorbed := 0.0
	if shield > 0.0:
		absorbed = minf(shield, dmg)
		shield -= absorbed
		dmg -= absorbed
	if dmg > 0.0:
		hp = maxf(0.0, hp - dmg)
	_emit({"type": "hit", "kind": "enemy", "x": D.HERO_X, "y": D.HERO_Y - 34.0,
		"amount": dmg + absorbed, "blocked": blocked, "absorbed": absorbed > 0.0})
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
	_emit({"type": "hit", "kind": "base", "x": D.BASE_X, "y": D.LANE_Y - 38.0, "amount": dmg})
	if base_hp <= 0.0:
		_defeat()


func _defeat() -> void:
	if state != "playing":
		return
	lost_items = _clear_run_items()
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
