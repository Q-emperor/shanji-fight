extends RefCounted
class_name RoguelikeSim

## 肉鸽塔防雏形：纯逻辑模拟，界面只负责画和点。
## 状态：select（选英雄）/ playing / reward（三选一装备）/ victory / defeat。

const D := preload("res://scripts/roguelike/roguelike_data.gd")

var rng := RandomNumberGenerator.new()
var state := "select"
var class_id := ""
var hero_class: Dictionary = {}
var wave := 0
var pieces: Array = []
var piece_tokens := 0
var equipment: Dictionary = {"weapon": {}, "armor": {}, "accessory": {}}
var enemies: Array = []
var reward_options: Array = []
var hp := 0.0
var max_hp := 0.0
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
	equipment = {"weapon": {}, "armor": {}, "accessory": {}}
	enemies = []
	reward_options = []
	hp = 0.0
	max_hp = 0.0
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
	attack_cd = 0.0
	skill_cd = 0.0
	var st := stats()
	max_hp = float(st.get("max_hp", 100.0))
	hp = max_hp
	_start_wave()


func stats() -> Dictionary:
	var flat := {
		"atk": 0.0, "atk_pct": 0.0, "hp": 0.0, "armor": 0.0,
		"haste_pct": 0.0, "atkspd_pct": 0.0,
	}
	for slot in D.EQUIP_SLOTS:
		var item: Dictionary = equipment.get(slot, {})
		if item.is_empty():
			continue
		var entries: Array = []
		if item.has("main"):
			entries.append(item["main"])
		for sub in item.get("subs", []):
			entries.append(sub)
		for entry in entries:
			var key := String(entry.get("stat", ""))
			if flat.has(key):
				flat[key] = float(flat[key]) + float(entry.get("value", 0.0))
	var counts := piece_buff_counts()
	var soldier := int(counts.get("soldier", 0))
	var horses := int(counts.get("horse", 0))
	var atk := (float(hero_class.get("atk", 10.0)) + float(flat.get("atk", 0.0))) \
			* (1.0 + float(flat.get("atk_pct", 0.0)) / 100.0) \
			* (1.0 + D.SOLDIER_BUFF_DMG * soldier)
	var mhp := float(hero_class.get("hp", 100.0)) + float(flat.get("hp", 0.0))
	var armor := float(hero_class.get("armor", 0.0)) + float(flat.get("armor", 0.0))
	var haste := float(flat.get("haste_pct", 0.0)) + D.HORSE_BUFF_HASTE * horses
	var scd := float(hero_class.get("skill_cd", 5.0)) / (1.0 + haste / 100.0)
	var interval := float(hero_class.get("atk_interval", 1.0)) / (1.0 + float(flat.get("atkspd_pct", 0.0)) / 100.0)
	return {
		"atk": atk, "max_hp": mhp, "armor": armor, "skill_cd": scd,
		"atk_interval": interval, "soldiers": soldier, "horses": horses,
	}


func piece_buff_counts() -> Dictionary:
	var counts := {"soldier": 0, "horse": 0}
	var slots: Array = D.slot_positions()
	var hero_pos := Vector2(D.HERO_X, D.HERO_Y)
	for i in pieces.size():
		var kind := String(pieces[i])
		if kind == "":
			continue
		var pos: Vector2 = slots[i]
		if pos.distance_to(hero_pos) <= D.BUFF_RADIUS:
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


func choose_reward(index: int) -> bool:
	if state != "reward":
		return false
	if index < 0 or index >= reward_options.size():
		return false
	var item: Dictionary = reward_options[index]
	var old_max := float(stats().get("max_hp", 100.0))
	equipment[String(item.get("slot", "weapon"))] = item
	var new_max := float(stats().get("max_hp", 100.0))
	if new_max > old_max:
		hp = minf(new_max, hp + (new_max - old_max))
	max_hp = new_max
	hp = minf(hp, max_hp)
	reward_options = []
	_emit({"type": "equip", "slot": String(item.get("slot", "")), "name": String(item.get("name", ""))})
	wave += 1
	state = "playing"
	_start_wave()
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
	var base_hp := 26.0 + 12.0 * w
	var base_atk := 5.0 + 2.0 * w
	var shape_idx := int(rng.randi_range(0, 3))
	var shapes := ["triangle", "square", "circle", "diamond"]
	var color_idx := int(rng.randi_range(0, D.ENEMY_COLORS.size() - 1))
	var enemy := {
		"id": _next_id, "x": D.ENEMY_SPAWN_X, "y": D.LANE_Y,
		"hp": base_hp, "max_hp": base_hp, "atk": base_atk,
		"speed": float(rng.randf_range(64.0, 84.0)),
		"attack_interval": 1.6, "attack_range": D.ENEMY_ATTACK_RANGE,
		"attack_cd": float(rng.randf_range(0.4, 1.0)),
		"skill_cd": float(rng.randf_range(2.4, 4.2)), "skill_interval": 4.2,
		"shape": String(shapes[shape_idx]), "color": String(D.ENEMY_COLORS[color_idx]),
		"size": 17.0, "boss": false,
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
	var armor := float(st.get("armor", 0.0))
	var atk := float(st.get("atk", 10.0))
	var interval := float(st.get("atk_interval", 1.0))
	var scd := float(st.get("skill_cd", 5.0))
	var attack_range := float(hero_class.get("attack_range", 120.0))
	var skill_radius := float(hero_class.get("skill_radius", 120.0))

	# 敌人按离英雄最近（x 最大）排名，依次停在英雄前方。
	enemies.sort_custom(func(a, b): return float(a.get("x", 0.0)) > float(b.get("x", 0.0)))
	var hero_pos := Vector2(D.HERO_X, D.HERO_Y)
	for rank in enemies.size():
		var e: Dictionary = enemies[rank]
		var stop_x := maxf(D.LANE_LEFT + 12.0, D.HERO_X - D.ENEMY_MIN_STOP - float(rank) * D.ENEMY_RANK_GAP)
		e["x"] = minf(stop_x, float(e.get("x", 0.0)) + float(e.get("speed", 70.0)) * dt)
		e["attack_cd"] = maxf(0.0, float(e.get("attack_cd", 0.0)) - dt)
		e["skill_cd"] = maxf(0.0, float(e.get("skill_cd", 0.0)) - dt)
		var pos := Vector2(float(e.get("x", 0.0)), float(e.get("y", D.LANE_Y)))
		var dist := pos.distance_to(hero_pos)
		if dist > float(e.get("attack_range", D.ENEMY_ATTACK_RANGE)):
			continue
		if float(e.get("skill_cd", 0.0)) <= 0.0:
			e["skill_cd"] = float(e.get("skill_interval", 4.2))
			_emit({"type": "enemy_skill", "x": pos.x, "y": pos.y - 34.0})
			_damage_hero(float(e.get("atk", 5.0)) * 1.75, armor)
		elif float(e.get("attack_cd", 0.0)) <= 0.0:
			e["attack_cd"] = float(e.get("attack_interval", 1.6))
			_damage_hero(float(e.get("atk", 5.0)), armor)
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

	# 清完一波 → 选装备（最后一波 → 胜利）。
	if _wave_spawned >= _wave_total and enemies.is_empty():
		if wave >= D.MAX_WAVE:
			state = "victory"
			_emit({"type": "victory"})
		else:
			state = "reward"
			piece_tokens += 1
			reward_options = _roll_rewards()
			_emit({"type": "reward"})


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


func _damage_enemy(enemy: Dictionary, amount: float, kind: String) -> void:
	if float(enemy.get("hp", 0.0)) <= 0.0:
		return
	var dmg := maxf(1.0, amount)
	enemy["hp"] = float(enemy.get("hp", 0.0)) - dmg
	total_damage += dmg
	_emit({"type": "hit", "kind": kind, "x": float(enemy.get("x", 0.0)),
		"y": float(enemy.get("y", D.LANE_Y)) - float(enemy.get("size", 17.0)) - 16.0,
		"amount": dmg, "target": String(enemy.get("shape", "circle")), "skill": kind == "skill"})


func _damage_hero(raw: float, armor: float) -> void:
	var dmg := raw * (1.0 - armor / (armor + 100.0))
	if shield > 0.0:
		var absorbed := minf(shield, dmg)
		shield -= absorbed
		dmg -= absorbed
	if dmg > 0.0:
		hp = maxf(0.0, hp - dmg)
	_emit({"type": "hit", "kind": "enemy", "x": D.HERO_X, "y": D.HERO_Y - 34.0, "amount": maxf(1.0, raw - (raw - dmg))})
	if hp <= 0.0 and state == "playing":
		state = "defeat"
		_emit({"type": "defeat"})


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
	for slot in slots:
		var rarity := D.roll_rarity(rng)
		out.append(D.make_item(String(slot), rarity, rng))
	return out


func take_events() -> Array:
	var out := events.duplicate()
	events.clear()
	return out


func _emit(ev: Dictionary) -> void:
	events.append(ev)
