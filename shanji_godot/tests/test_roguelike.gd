extends SceneTree
## 山鸡往事·残卷：战斗模拟、五档装备/强化/洗练、状态与遗物、战技/秘法、预设与仓库、界面挂载。

const SIM := preload("res://scripts/roguelike/roguelike_sim.gd")
const DATA := preload("res://scripts/roguelike/roguelike_data.gd")
const STORE := preload("res://scripts/roguelike/roguelike_store.gd")

var _fails: Array[String] = []


func _init() -> void:
	await process_frame
	_test_start_and_pieces()
	_test_wave_flow()
	_test_combat_mechanics()
	_test_skills_statuses_relics()
	_test_items_and_enhance()
	_test_store_and_break()
	_test_break_growth()
	await _test_ui()
	print("==== roguelike: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


func _eq(label: String, got, want) -> void:
	if got != want:
		_fails.append("%s（期望 %s，实际 %s）" % [label, str(want), str(got)])


func _check(label: String, ok: bool) -> void:
	if not ok:
		_fails.append(label)


func _approx(label: String, got: float, want: float, tol: float = 0.05) -> void:
	if absf(got - want) > tol:
		_fails.append("%s（期望 %.3f，实际 %.3f）" % [label, want, got])


func _test_start_and_pieces() -> void:
	var sim = SIM.new()
	sim.set_seed(20261225)
	_eq("初始状态为选英雄", String(sim.state), "select")
	var cls: Dictionary = DATA.class_by_id("triangle")
	_eq("职业显示名为战士", String(cls.get("name", "")), "战士")
	_eq("主武器类型", String(cls.get("weapon_type", "")), "剑")
	_eq("副武器类型", String(cls.get("offhand_type", "")), "拳套")
	_eq("每职业 4 个可选战技", DATA.skills_of("circle").size(), 4)
	_eq("每职业 2 个基础战技", DATA.base_skills_of("circle").size(), DATA.BASE_SKILL_COUNT)
	_eq("每职业 4 个秘法", DATA.passives_of("circle").size(), 4)
	_eq("状态表含 3 种异常", DATA.STATUSES.has("armor_break") and DATA.STATUSES.has("stun") and DATA.STATUSES.has("erosion"), true)
	_eq("古遗物池有 15 个", DATA.RELICS.size(), 15)
	_eq("品质为五档", DATA.RARITIES.size(), 5)
	sim.start_run("triangle")
	_eq("开局进入战斗", String(sim.state), "playing")
	_eq("初始波数", int(sim.wave), 1)
	_eq("初始棋子数", int(sim.piece_tokens), DATA.START_PIECE_TOKENS)
	_check("默认战技为 2 基础 + 2 携带", sim.active_skills.size() == 4)
	_check("默认秘法 2 个（破局者 Lv.1 上限）", sim.active_passives.size() == 2)
	_eq("战技冷却数组与战技数量一致", sim.skill_cds.size(), sim.active_skills.size())
	var st0: Dictionary = sim.stats()
	_eq("近处小兵放置成功", sim.place_piece(0, "soldier"), true)
	var st1: Dictionary = sim.stats()
	_check("小兵提高攻击", float(st1.get("atk", 0.0)) > float(st0.get("atk", 0.0)) + 0.01)
	_eq("放置后棋子减少", int(sim.piece_tokens), 1)
	_eq("远处格子也能放置", sim.place_piece(4, "horse"), true)
	var st2: Dictionary = sim.stats()
	_check("远处马棋子同样全局缩短技能冷却", float(st2.get("skill_cd", 0.0)) < float(st1.get("skill_cd", 0.0)))
	_eq("没有棋子时不能继续放", sim.place_piece(2, "soldier"), false)
	_eq("同一格不能重复放", sim.place_piece(0, "horse"), false)
	_eq("棋子格数量", DATA.slot_positions().size(), 6)
	# 战技/秘法负载。
	_eq("携带单个战技时总战技 3", sim.set_loadout(["whirl"], ["keen_edge"]), true)
	_eq("方案切换后保留 1 个携带战技+2 基础", sim.active_skills.size(), 3)
	_eq("秘法只带 1 个", sim.active_passives.size(), 1)
	_eq("超量携带被裁剪", sim.set_loadout(["whirl", "quake", "bladestorm"], ["bloodlust", "keen_edge", "battle_trance", "tough", "venom"]), true)
	_eq("携带战技最多 2 个", sim.active_skills.size(), DATA.BASE_SKILL_COUNT + DATA.MAX_ACTIVE_SKILLS)
	_eq("Lv.1 秘法最多 2 个", sim.active_passives.size(), DATA.break_passive_cap(1))


func _test_wave_flow() -> void:
	var sim = SIM.new()
	sim.set_seed(7)
	sim.start_run("triangle")
	sim.tick(0.05)
	_check("开局会刷出小怪", sim.enemies.size() >= 1)
	sim._wave_spawned = sim._wave_total
	sim.enemies.clear()
	var tokens_before := int(sim.piece_tokens)
	var refines_before := int(sim.refine_stones)
	sim.tick(0.05)
	_eq("清波进入三选一", String(sim.state), "reward")
	_eq("装备与遗物合并为三选一", sim.reward_choices.size(), 3)
	var item_opts := 0
	var relic_opts := 0
	for ch in sim.reward_choices:
		if String(ch.get("kind", "")) == "item":
			item_opts += 1
		elif String(ch.get("kind", "")) == "relic":
			relic_opts += 1
	_eq("奖励里有 2 件装备", item_opts, 2)
	_eq("奖励里有 1 枚古遗物", relic_opts, 1)
	_eq("清波奖励一枚棋子", int(sim.piece_tokens), tokens_before + 1)
	_eq("清波奖励一枚洗练石", int(sim.refine_stones), refines_before + DATA.REFINE_STONES_PER_WAVE)
	var pick_item := -1
	for i in sim.reward_choices.size():
		if String(sim.reward_choices[i].get("kind", "")) == "item":
			pick_item = i
			break
	_eq("选择装备成功", sim.choose_reward(pick_item), true)
	_eq("非轮末波次选完进入中场休息", String(sim.state), "rest")
	_eq("奖励只能选一次", sim.choose_reward(pick_item), false)
	_eq("非轮末不允许离开", sim.leave_run(), false)
	_check("休息时长 8 秒", absf(float(sim.rest_time) - DATA.REST_DURATION) < 0.01)
	_eq("跳过休息进入下一波", sim.skip_rest(), true)
	_eq("跳过休息后回到战斗", String(sim.state), "playing")
	_eq("进入下一波", int(sim.wave), 2)
	# 清到第 5 波（一轮结束），轮末选择离开带出装备。
	for w in range(2, DATA.WAVES_PER_ROUND + 1):
		sim._wave_spawned = sim._wave_total
		sim.enemies.clear()
		sim.tick(0.05)
		_eq("第 %d 波清完进入三选一" % w, String(sim.state), "reward")
		_eq("第 %d 波奖励也是三选一" % w, sim.reward_choices.size(), 3)
		var pick_w := 0
		for i in sim.reward_choices.size():
			if String(sim.reward_choices[i].get("kind", "")) == "item":
				pick_w = i
				break
		sim.choose_reward(pick_w)
		if w < DATA.WAVES_PER_ROUND:
			_eq("第 %d 波选完进入中场休息" % w, String(sim.state), "rest")
			_eq("第 %d 波跳过休息" % w, sim.skip_rest(), true)
	_eq("第 5 波选完进入轮末离开/继续选择", String(sim.state), "leave_choice")
	_eq("离开成功", sim.leave_run(), true)
	_eq("离开后结算状态", String(sim.state), "extracted")
	_check("带出装备", sim.extracted_items.size() >= 1)
	_check("结算层数含五波", int(sim.last_run_result.get("layers", 0)) == DATA.WAVES_PER_ROUND)
	_eq("满一轮给 1 残片", int(sim.last_run_result.get("base_shards", 0)), 1)
	_eq("满一轮带出 5 洗练石", int(sim.last_run_result.get("refine_stones", 0)),
			DATA.WAVES_PER_ROUND * DATA.REFINE_STONES_PER_WAVE)


func _test_combat_mechanics() -> void:
	var sim = SIM.new()
	sim.set_seed(21)
	sim.start_run("square")
	sim._wave_spawned = sim._wave_total
	sim._spawn_timer = 999.0
	sim.enemies.clear()
	sim._spawn_enemy(false)
	var mob: Dictionary = sim.enemies[0]
	_check("小怪生命为原本30%", absf(float(mob.get("hp", 0.0)) - (26.0 + 12.0) * DATA.ENEMY_WEAK_SCALE) < 0.01)
	_check("小怪攻击为原本30%", absf(float(mob.get("atk", 0.0)) - (5.0 + 2.0) * DATA.ENEMY_WEAK_SCALE) < 0.01)
	sim.enemies.clear()
	sim._spawn_enemy(true)
	_check("Boss数值未被削弱", float(sim.enemies[0].get("hp", 0.0)) > 100.0)
	sim.enemies.clear()
	for i in 5:
		sim._spawn_enemy(false)
	for e in sim.enemies:
		e["x"] = DATA.HERO_X - DATA.ENEMY_MIN_STOP + 1.0
		e["speed"] = 0.0
		e["hp"] = 500.0
		e["max_hp"] = 500.0
		e["attack_cd"] = 999.0
		e["skill_cd"] = 999.0
		e["crit_rate"] = 0.0
	sim.active_passives = []
	sim.hero_class["crit_rate"] = 0.0
	sim.hero_class["atk"] = 0.0
	sim.hero_class["block_value"] = 0.0
	sim.hero_class["def"] = 0.0
	sim.hero_class["phys_resist"] = 0.0
	sim.hero_class["elem_resist"] = 0.0
	for i in sim.skill_cds.size():
		sim.skill_cds[i] = 999.0
	sim.attack_cd = 999.0
	sim.tick(0.01)
	var blocked := 0
	var bypass := 0
	for e in sim.enemies:
		if String(e.get("engaged", "")) == "hero":
			blocked += 1
		elif String(e.get("engaged", "")) == "base":
			bypass += 1
	_eq("骑士阻挡3只小怪", blocked, 3)
	_eq("多余的2只绕过英雄", bypass, 2)
	# 多只被阻挡的小怪同时攻击英雄；绕过的小怪会攻击基地。
	sim.hero_class["block_value"] = 0.0
	sim.hero_class["def"] = 0.0
	sim.hero_class["phys_resist"] = 0.0
	sim.hero_class["elem_resist"] = 0.0
	sim.shield = 0.0
	sim.hero_class["hp"] = 10000.0
	sim.hero_class["crit_res"] = 100.0
	sim.max_hp = 10000.0
	sim.hp = 10000.0
	var base_before := float(sim.base_hp)
	for e in sim.enemies:
		e["atk"] = 10.0
		e["attack_cd"] = 0.0
		e["skill_cd"] = 999.0
		e["attack_interval"] = 99.0
		e["crit_rate"] = 0.0
		if String(e.get("engaged", "")) == "base":
			e["x"] = DATA.BASE_X - DATA.BASE_STOP_GAP
			e["speed"] = 0.0
	for i in sim.skill_cds.size():
		sim.skill_cds[i] = 999.0
	sim.attack_cd = 999.0
	var hp_before := float(sim.hp)
	sim.tick(0.05)
	var taken := hp_before - float(sim.hp)
	_check("多只被阻挡小怪一起攻击英雄", taken > 25.0 and taken < 32.0)
	_check("绕过的小怪会攻击基地", float(sim.base_hp) < base_before)
	# 会心、精通/抵抗、格挡值。
	var sim2 = SIM.new()
	sim2.set_seed(5)
	sim2.start_run("triangle")
	sim2.active_passives = []
	sim2._wave_spawned = sim2._wave_total
	sim2._spawn_timer = 999.0
	sim2.enemies.clear()
	sim2._spawn_enemy(false)
	var target: Dictionary = sim2.enemies[0]
	target["hp"] = 10000.0
	target["max_hp"] = 10000.0
	target["block_value"] = 0.0
	target["phys_resist"] = 0.0
	target["elem_resist"] = 0.0
	target["effect_resist"] = 0.0
	sim2.hero_class["crit_rate"] = 100.0
	sim2.hero_class["crit_dmg"] = 200.0
	sim2.hero_class["phys_mastery"] = 0.0
	sim2.rng.seed = 5
	var before_crit := float(target.get("hp", 0.0))
	sim2._damage_enemy(target, 10.0, "hit")
	_approx("会心伤害倍率生效", before_crit - float(target.get("hp", 0.0)), 20.0, 0.01)
	sim2.hero_class["crit_rate"] = 0.0
	sim2.hero_class["phys_mastery"] = 100.0
	target["phys_resist"] = 50.0
	var before_mastery := float(target.get("hp", 0.0))
	sim2._damage_enemy(target, 1000.0, "hit")
	_approx("精通-抵抗每100点加减1%", before_mastery - float(target.get("hp", 0.0)), 1005.0, 0.2)
	_check("精通公式", absf(float(sim2._mastery_mult(100.0, 0.0)) - 1.01) < 0.0001 and absf(float(sim2._mastery_mult(0.0, 100.0)) - 0.99) < 0.0001)
	sim2.hero_class["phys_mastery"] = 0.0
	target["phys_resist"] = 0.0
	# 格挡值 100：格挡率 50%，格挡减伤 80%。
	target["block_value"] = 100.0
	var blocked_count := 0
	for i in 40:
		sim2.events.clear()
		var before_b := float(target.get("hp", 0.0))
		sim2._damage_enemy(target, 20.0, "hit")
		if not sim2.events.is_empty() and bool(sim2.events[0].get("blocked", false)):
			blocked_count += 1
			_approx("格挡减伤80%", before_b - float(target.get("hp", 0.0)), 4.0, 0.01)
	_check("格挡率按概率触发", blocked_count > 0 and blocked_count < 40)
	# 英雄格挡值减伤。
	sim2.hero_class["hp"] = 10000.0
	sim2.max_hp = 10000.0
	sim2.hp = 10000.0
	var hp0 := float(sim2.hp)
	sim2.hero_class["block_value"] = 100.0
	sim2.hero_class["def"] = 0.0
	sim2.hero_class["crit_res"] = 100.0
	var saw_block := false
	for i in 40:
		sim2.events.clear()
		var hb := float(sim2.hp)
		sim2._damage_hero(10.0, 0.0, {"crit_rate": 0.0, "damage_type": "physical"})
		if not sim2.events.is_empty() and bool(sim2.events[0].get("blocked", false)):
			saw_block = true
			_approx("英雄格挡减伤80%", hb - float(sim2.hp), 2.0, 0.05)
	_check("英雄格挡生效", saw_block)
	_check("英雄受伤统计", float(sim2.hp) < hp0)
	# 没有闪避/未命中事件字段。
	sim2.events.clear()
	sim2.hero_class["block_value"] = 0.0
	sim2._damage_hero(10.0, 0.0, {"crit_rate": 0.0, "damage_type": "physical"})
	_check("命中事件不再含闪避字段", sim2.events.is_empty() or not (sim2.events[0] as Dictionary).has("dodged"))


func _test_skills_statuses_relics() -> void:
	var sim = SIM.new()
	sim.set_seed(33)
	sim.start_run("circle")
	_eq("开始运行成功", String(sim.state), "playing")
	_eq("默认总战技 4 个（2 基础+2 可选）", sim.active_skills.size(), 4)
	_eq("默认秘法 2 个", sim.active_passives.size(), 2)
	_eq("允许选择少于 2 个（1 个）", sim.set_loadout(["meteor"], []), true)
	_eq("方案切换后总战技 3 个", sim.active_skills.size(), 3)
	_eq("秘法 0 个", sim.active_passives.size(), 0)
	# 异常状态：效果命中/抵抗、破甲、侵蚀、眩晕。
	var dummy := {
		"hp": 10000.0, "max_hp": 10000.0, "x": DATA.HERO_X + 40.0, "y": DATA.LANE_Y,
		"size": 17.0, "shape": "circle", "block_value": 0.0,
		"phys_resist": 0.0, "elem_resist": 0.0, "effect_resist": 0.0,
		"statuses": [], "dot_accum": 0.0, "engaged": "hero", "block_slot": 0, "crit_rate": 0.0,
	}
	sim.enemies = [dummy]
	sim._wave_spawned = sim._wave_total
	sim._spawn_timer = 999.0
	sim.active_passives = []
	for i in sim.skill_cds.size():
		sim.skill_cds[i] = 999.0
	sim.attack_cd = 999.0
	sim.hero_class["effect_hit"] = 100.0
	sim.hero_class["effect_resist"] = 0.0
	sim.hero_class["crit_rate"] = 0.0
	sim.hero_class["elem_mastery"] = 0.0
	sim.hero_class["phys_mastery"] = 0.0
	sim.hero_class["damage_type"] = "physical"
	sim.hero_class["afflicted_dmg_pct"] = 0.0
	sim.rng.seed = 1
	_eq("高效果命中必施加破甲", sim._try_apply_enemy_status(dummy, "armor_break", 0.5, 2.0), true)
	_check("敌人身上存在破甲", sim._has_status(dummy.get("statuses", []), "armor_break"))
	var before_armor := float(dummy.get("hp", 0.0))
	sim._damage_enemy(dummy, 100.0, "hit")
	_approx("破甲使伤害提高 25%", before_armor - float(dummy.get("hp", 0.0)), 125.0, 0.2)
	dummy["statuses"] = []
	dummy["block_value"] = 0.0
	_eq("高效果命中必施加侵蚀", sim._try_apply_enemy_status(dummy, "erosion", 1.0, 3.0, 8.0), true)
	var before_dot := float(dummy.get("hp", 0.0))
	sim._tick_enemy_statuses(dummy, 1.0)
	_approx("侵蚀每秒造成持续伤害", before_dot - float(dummy.get("hp", 0.0)), 8.0, 0.2)
	dummy["statuses"] = []
	dummy["hp"] = 10000.0
	sim.hero_statuses = [{"id": "stun", "time": 1.0}]
	sim.attack_cd = 0.0
	for i in sim.skill_cds.size():
		sim.skill_cds[i] = 0.0
	var hp_stunned := float(dummy.get("hp", 0.0))
	sim.tick(0.05)
	_check("眩晕时英雄不普攻不施放战技", absf(float(dummy.get("hp", 0.0)) - hp_stunned) < 0.01)
	sim.hero_statuses = []
	sim.attack_cd = 0.0
	for i in sim.skill_cds.size():
		sim.skill_cds[i] = 999.0
	sim.tick(0.05)
	_check("眩晕结束后恢复攻击", float(dummy.get("hp", 0.0)) < hp_stunned)
	# 古遗物：统一三选一、重复转碎片、选完直接离开选择。
	var sim2 = SIM.new()
	sim2.set_seed(44)
	sim2.start_run("triangle")
	sim2.state = "reward"
	sim2.reward_choices = [
		{"kind": "relic", "relic_id": "war_banner"},
		{"kind": "item", "item": DATA.make_item("weapon", 0, sim2.rng, "triangle")},
		{"kind": "item", "item": DATA.make_item("armor", 0, sim2.rng, "triangle")},
	]
	sim2.reward_chosen = false
	sim2.relics = ["war_banner"]
	sim2.relic_shards = 0
	_eq("重复古遗物仍可选择", sim2.choose_relic(0), "war_banner")
	_eq("重复古遗物转为碎片", int(sim2.relic_shards), int(DATA.relic_by_id("war_banner").get("shard", 10)))
	_eq("重复古遗物不重复计数", sim2.relic_count(), 1)
	_eq("非轮末古遗物选择后进入中场休息", String(sim2.state), "rest")
	_eq("奖励只能选一次", sim2.choose_reward(1), false)


func _test_items_and_enhance() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var cid := "triangle"
	for rarity in DATA.RARITIES.size():
		for slot in DATA.EQUIP_SLOTS:
			var item: Dictionary = DATA.make_item(slot, rarity, rng, cid)
			_eq("装备槽位", String(item.get("slot", "")), slot)
			_eq("装备品质", int(item.get("rarity", -1)), rarity)
			_eq("子词条数量按品质", (item.get("subs", []) as Array).size(), int(DATA.RARITIES[rarity].get("subs", 1)))
			var main: Dictionary = item.get("main", {})
			_eq("主词条按槽位固定", String(main.get("stat", "")), String(DATA.MAIN_STAT.get(slot, "")))
			_check("装备颜色字段存在", String(item.get("color", "")) != "")
			_check("装备有副词条", not (item.get("sub", {}) as Dictionary).is_empty())
			_eq("本职业装备可用", DATA.is_compatible(item, cid), true)
			if slot in DATA.CLASS_SPECIFIC_SLOTS:
				_eq("他职业专属装备不可用", DATA.is_compatible(item, "diamond" if cid != "diamond" else "circle"), false)
			var old_main: Dictionary = main.duplicate(true)
			var old_sub: Dictionary = (item.get("sub", {}) as Dictionary).duplicate(true)
			var refined: Dictionary = DATA.reroll_subs(item, rng)
			_eq("洗练后主词条不变", refined.get("main", {}), old_main)
			_eq("洗练后副词条不变", refined.get("sub", {}), old_sub)
			_eq("洗练后子词条数量不变", (refined.get("subs", []) as Array).size(), (item.get("subs", []) as Array).size())
			for s in refined.get("subs", []):
				_check("子词条属性在池内", DATA.STATS.has(String((s as Dictionary).get("stat", ""))))
				_check("子词条数值为正", float((s as Dictionary).get("value", 0.0)) > 0.0)
	# 五档强化：主词条提升、副词条子词条不变。
	var weapon: Dictionary = DATA.make_item("weapon", 0, rng, cid)
	var before_main := float(DATA.item_stat_entries(weapon)[0].get("value", 0.0))
	var enhanced: Dictionary = DATA.enhanced_item(weapon, 1)
	_check("强化提升主词条", float(DATA.item_stat_entries(enhanced)[0].get("value", 0.0)) > before_main)
	_eq("强化不改副词条", enhanced.get("sub", {}), weapon.get("sub", {}))
	_eq("强化不改子词条", enhanced.get("subs", []), weapon.get("subs", []))
	_check("强化消耗递增", DATA.enhance_cost(1) > DATA.enhance_cost(0))
	_check("品质越高子词条越多", int(DATA.RARITIES[4].get("subs", 0)) == 5)
	# 槽位强化：装备本体不带等级，展示时按槽位等级叠加；只认当前槽位。
	var slot_decor: Dictionary = DATA.with_slot_enhance(weapon, {"weapon": 3}, "weapon")
	_eq("槽位展示叠加强化 +3", DATA.enhance_level(slot_decor), 3)
	_check("槽位展示不改装备本体", not weapon.has("enhance"))
	_check("槽位展示强化后主词条提升", float(DATA.item_stat_entries(slot_decor)[0].get("value", 0.0)) > before_main)
	_eq("其他槽位强化不串到本槽位", DATA.enhance_level(DATA.with_slot_enhance(weapon, {"armor": 3}, "weapon")), 0)
	# 局内开局注入槽位强化；换上的新装备继续继承槽位等级。
	var sim_base = SIM.new()
	sim_base.set_seed(5)
	var w_base: Dictionary = DATA.make_item("weapon", 1, rng, cid)
	sim_base.start_run(cid, {"weapon": w_base}, {}, 1, 0, null, 0, 0)
	var main_stat := String(DATA.MAIN_STAT["weapon"])
	var base_stat := float(sim_base.stats().get(main_stat, 0.0))
	var sim_enh = SIM.new()
	sim_enh.set_seed(5)
	var w_enh: Dictionary = DATA.make_item("weapon", 1, rng, cid)
	sim_enh.start_run(cid, {"weapon": w_enh}, {}, 1, 0, null, 0, 0, {"weapon": 2})
	_eq("开局读取槽位强化等级", sim_enh.slot_enhance_level("weapon"), 2)
	_eq("开局装备继承槽位强化（本体无字段）", (sim_enh.equipment.get("weapon", {}) as Dictionary).has("enhance"), false)
	var sim_plain = SIM.new()
	sim_plain.set_seed(5)
	sim_plain.start_run(cid, {"weapon": w_enh.duplicate(true)}, {}, 1, 0, null, 0, 0)
	_check("槽位强化提升带入装备主词条", float(sim_enh.stats().get(main_stat, 0.0)) > float(sim_plain.stats().get(main_stat, 0.0)))
	# 槽位 +2 应等价于同一件装备的主词条直接抬高 2 个强化步长（槽位强化按主词条数值生效）。
	var w_plus: Dictionary = w_enh.duplicate(true)
	w_plus["main"]["value"] = float(w_plus["main"].get("value", 0.0)) + 2.0 * float(DATA.ENHANCE_STEP.get("weapon", 1.0))
	var sim_legacy = SIM.new()
	sim_legacy.set_seed(5)
	sim_legacy.start_run(cid, {"weapon": w_plus}, {}, 1, 0, null, 0, 0)
	_approx("槽位 +2 与主词条抬高两个强化步长等效", float(sim_enh.stats().get(main_stat, 0.0)),
			float(sim_legacy.stats().get(main_stat, 0.0)), 0.001)
	var w_new: Dictionary = DATA.make_item("weapon", 4, rng, cid)
	sim_enh.backpack.append(w_new)
	_eq("局内换装成功", sim_enh.equip_from_backpack(sim_enh.backpack.size() - 1), true)
	_eq("局内换装后槽位强化等级不变", sim_enh.slot_enhance_level("weapon"), 2)
	_check("局内换上的装备本体不带强化字段", not (sim_enh.equipment.get("weapon", {}) as Dictionary).has("enhance"))
	_eq("局内换装后仍为出阵装备", String((sim_enh.equipment.get("weapon", {}) as Dictionary).get("uid", "")), String(w_new.get("uid", "")))
	var sim_ref_enh = SIM.new()
	sim_ref_enh.set_seed(5)
	sim_ref_enh.start_run(cid, {"weapon": w_new}, {}, 1, 0, null, 0, 0, {"weapon": 2})
	_approx("局内换装继承槽位等级后的属性与直接带入一致", float(sim_enh.stats().get(main_stat, 0.0)),
			float(sim_ref_enh.stats().get(main_stat, 0.0)), 0.001)
	_eq("局内卸下装备不丢槽位强化等级", sim_enh.unequip_slot("weapon"), true)
	_eq("卸下后槽位强化等级仍在", sim_enh.slot_enhance_level("weapon"), 2)


func _test_store_and_break() -> void:
	var st = STORE.new()
	var path := "user://roguelike_test_store.json"
	st.base_path = path
	st.fallback_path = "user://roguelike_test_store_fallback.json"
	for p in [path, "user://roguelike_test_store_fallback.json"]:
		var ap := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(ap):
			DirAccess.remove_absolute(ap)
	st.clear()
	_eq("仓库初始为空", st.load_items().size(), 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var items: Array = [
		DATA.make_item("weapon", 1, rng, "triangle"),
		DATA.make_item("armor", 2, rng, ""),
		DATA.make_item("boots", 0, rng, ""),
	]
	st.add_items(items)
	_eq("仓库读回 3 件", st.load_items().size(), 3)
	var uid := String((st.load_items()[0] as Dictionary).get("uid", ""))
	_eq("仓库删除单件", st.remove_uid(uid), true)
	_eq("仓库删除后剩 2 件", st.load_items().size(), 2)
	# 槽位强化：强化绑定「职业 + 装备槽」，必须已装备；不写入装备本体；换装自动继承。
	st.add_relic_shards(100)
	var all_weapons: Array = st.add_items([DATA.make_item("weapon", 1, rng, "triangle")])
	var weapon_uid := String((all_weapons[-1] as Dictionary).get("uid", ""))
	_eq("出阵装备槽强化（槽位空时拒绝）", bool(st.enhance_slot("triangle", "weapon").get("ok", true)), false)
	st.save_loadout({"triangle": {"weapon": weapon_uid}})
	var cost0 := DATA.enhance_cost(0)
	var res: Dictionary = st.enhance_slot("triangle", "weapon")
	_eq("槽位强化成功", bool(res.get("ok", false)), true)
	_eq("槽位强化扣碎片", int(res.get("shards", 0)), 100 - cost0)
	_eq("槽位强化等级 +1", int(res.get("level", 0)), 1)
	_eq("槽位强化后装备展示继承 +1", DATA.enhance_level(res.get("item", {})), 1)
	_eq("槽位强化等级写入存档", int(st.enhance_levels_for_class("triangle").get("weapon", 0)), 1)
	var raw_after_enhance: Array = st.load_items()
	var raw_weapon: Dictionary = {}
	for it in raw_after_enhance:
		if String((it as Dictionary).get("uid", "")) == weapon_uid:
			raw_weapon = it
	_check("槽位强化不写入装备本体", not raw_weapon.has("enhance"))
	_eq("空槽位不能强化", bool(st.enhance_slot("triangle", "armor").get("ok", true)), false)
	_eq("未知槽位不能强化", bool(st.enhance_slot("triangle", "wing").get("ok", true)), false)
	# 换上一件新武器：新装备自动继承槽位的 +1 等级，且继续强化提升的是槽位等级。
	var next_weapons: Array = st.add_items([DATA.make_item("weapon", 2, rng, "triangle")])
	var next_weapon_uid := String((next_weapons[-1] as Dictionary).get("uid", ""))
	st.save_loadout({"triangle": {"weapon": next_weapon_uid}})
	var equipped_after_swap: Dictionary = st.equipped_item("triangle", "weapon")
	_eq("换装自动继承槽位强化 +1", int(equipped_after_swap.get("enhance", 0)), 1)
	_eq("换装后展示主词条按 +1 生效", float(DATA.item_stat_entries(equipped_after_swap)[0].get("value", 0.0)),
			float(DATA.item_stat_entries(DATA.with_slot_enhance(next_weapons[-1], st.enhance_levels_for_class("triangle"), "weapon"))[0].get("value", 0.0)))
	var res_next: Dictionary = st.enhance_slot("triangle", "weapon")
	_eq("换装后继续强化槽位 +2", int(res_next.get("level", 0)), 2)
	_eq("换装后强化扣第二次费用", int(res_next.get("shards", 0)), 100 - cost0 - DATA.enhance_cost(1))
	_eq("不兼容职业槽位不能强化", bool(st.enhance_slot("square", "weapon").get("ok", true)), false)
	var raw_after_second: Array = st.load_items()
	for it in raw_after_second:
		if String((it as Dictionary).get("uid", "")) == next_weapon_uid:
			_check("二次强化仍不改装备本体", not (it as Dictionary).has("enhance"))
	st.remove_uid(next_weapon_uid)
	# 技能预设三槽与出战槽。
	var presets := {
		"triangle": {
			"active_slot": 1,
			"slots": [
				{"name": "预设 1", "skills": ["whirl"], "passives": ["bloodlust"]},
				{"name": "预设 2", "skills": ["quake", "bladestorm"], "passives": ["keen_edge", "tough"]},
				{"name": "预设 3", "skills": [], "passives": []},
			],
		}
	}
	_eq("保存三槽预设", st.save_skill_presets(presets), true)
	var loaded: Dictionary = st.load_skill_presets()
	_eq("预设读回出战槽", int(loaded.get("triangle", {}).get("active_slot", -1)), 1)
	_eq("预设读回第 2 槽战技", loaded.get("triangle", {}).get("slots", [])[1].get("skills", []), ["quake", "bladestorm"])
	_eq("兼容字段同步第 2 槽", loaded.get("triangle", {}).get("skills", []), ["quake", "bladestorm"])
	# 出阵配置与 take_loadout。
	var saved2: Array = st.load_items()
	var armor_uid := ""
	for it in saved2:
		if String((it as Dictionary).get("slot", "")) == "armor":
			armor_uid = String((it as Dictionary).get("uid", ""))
	_eq("出阵配置写入", st.save_loadout({"triangle": {"weapon": weapon_uid, "armor": armor_uid}}), true)
	var ld: Dictionary = st.load_loadout()
	_eq("出阵配置读回职业", ld.has("triangle"), true)
	_eq("出阵配置读回 2 槽", (ld.get("triangle", {}) as Dictionary).size(), 2)
	var taken: Array = st.take_loadout("triangle")
	_eq("出阵取回 2 件", taken.size(), 2)
	_eq("出阵装备不因取回而失去槽位强化等级", st.enhance_levels_for_class("triangle").get("weapon", 0), 2)
	_eq("取回后清掉职业配置", st.load_loadout().has("triangle"), false)
	_eq("取回不清技能预设", st.load_skill_presets().has("triangle"), true)
	# 装备分解：获得洗练石（普通 2 / 精良 5 / 稀有 12 / 史诗 25 / 传说 50）；出阵中不可分解。
	var dis_legend: Array = st.add_items([DATA.make_item("weapon", 4, rng, "triangle")])
	var dis_legend_uid := String((dis_legend[-1] as Dictionary).get("uid", ""))
	_eq("传说装备分解值 50 洗练石", DATA.dismantle_stones(dis_legend[-1]), 50)
	_eq("普通装备分解值 2 洗练石", DATA.dismantle_stones(DATA.make_item("boots", 0, rng, "")), 2)
	_eq("精良装备分解值 5 洗练石", DATA.dismantle_stones(DATA.make_item("armor", 1, rng, "")), 5)
	_eq("稀有装备分解值 12 洗练石", DATA.dismantle_stones(DATA.make_item("helmet", 2, rng, "")), 12)
	_eq("史诗装备分解值 25 洗练石", DATA.dismantle_stones(DATA.make_item("offhand", 3, rng, "")), 25)
	var stock_before_dis: int = st.load_items().size()
	st.save_loadout({"triangle": {"weapon": dis_legend_uid}})
	var dis_equipped: Dictionary = st.dismantle_item(dis_legend_uid)
	_eq("出阵中的装备不可分解", bool(dis_equipped.get("ok", true)), false)
	_eq("出阵中分解失败不扣装备", st.load_items().size(), stock_before_dis)
	st.save_loadout({})
	var stones_before_dis: int = st.load_refine_stones()
	var items_before_dis: int = st.load_items().size()
	var dis_ok: Dictionary = st.dismantle_item(dis_legend_uid)
	_eq("传说法杖分解成功", bool(dis_ok.get("ok", false)), true)
	_eq("传说装备分解获得 50 洗练石", int(dis_ok.get("stones_gained", 0)), 50)
	_eq("分解后洗练石入账", int(st.load_refine_stones()), stones_before_dis + 50)
	_eq("分解后装备从仓库移除", st.load_items().size(), items_before_dis - 1)
	_eq("分解不存在装备失败", bool(st.dismantle_item("no_such_uid").get("ok", true)), false)
	# 出阵装备如果被卸下，仍可分解且不影响其他槽位。
	var dis_keep_weapon := String((st.load_items()[0] as Dictionary).get("uid", ""))
	_eq("仓库中未出阵的另一件装备可分解", bool(st.dismantle_item(dis_keep_weapon).get("ok", false)), true)
	# 结算：装备入仓、残片入账；破局者不再自动升级，必须手动消耗残片。
	st.clear()
	for p in [path, "user://roguelike_test_store_fallback.json"]:
		var ap := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(ap):
			DirAccess.remove_absolute(ap)
	st.clear()
	var brk0: Dictionary = st.load_break_progress()
	_eq("初始破局者 1 级", int(brk0.get("level", 1)), 1)
	var shards_before := st.load_relic_shards()
	var res6: Dictionary = st.record_run_result([DATA.make_item("helmet", 1, rng, "")], 12, 6, 7)
	_eq("结算写入装备", (res6.get("items", []) as Array).size(), 1)
	_eq("结算写入残片", int(res6.get("shards", 0)), shards_before + 12)
	_eq("结算带出洗练石", int(res6.get("refine_stones", 0)), 7)
	_eq("洗练石写入存档", int(st.load_refine_stones()), 7)
	_eq("结算不自动升级破局者", int(res6.get("level", 1)), 1)
	var brk1: Dictionary = st.load_break_progress()
	_eq("破局者等级与进度不变", int(brk1.get("level", 0)) == 1 and int(brk1.get("progress", 0)) == 0, true)
	var up_res: Dictionary = st.upgrade_break_stat("triangle", "def")
	_eq("残片强化破局者属性成功", bool(up_res.get("ok", false)), true)
	_eq("强化扣除残片", int(up_res.get("shards", -1)), shards_before + 12 - DATA.break_stat_cost("def"))
	_eq("破局者升至 2 级", int(up_res.get("level", 0)), 2)
	_eq("升级后秘法上限 3", DATA.break_passive_cap(2), 3)
	_eq("职业强化次数写入存档", int(((st.load_break_upgrades().get("triangle", {}) as Dictionary).get("def", 0))), 1)
	var brk2: Dictionary = st.load_break_progress()
	_eq("破局者升级持久化", int(brk2.get("level", 0)), 2)
	_eq("未到 10 级不能突破", bool(st.breakthrough_break().get("ok", true)), false)
	st.add_relic_shards(300)
	var extra_tri := 0
	for i in 4:
		var rr: Dictionary = st.upgrade_break_stat("triangle", ["atk", "hp", "def"][i % 3])
		if bool(rr.get("ok", false)):
			extra_tri += 1
	_eq("单职业初段最多强化 5 次", extra_tri, 4)
	_eq("达到职业强化上限后拒绝", bool(st.upgrade_break_stat("triangle", "atk").get("ok", true)), false)
	var extra_sq := 0
	for i in 4:
		var rs: Dictionary = st.upgrade_break_stat("square", ["atk", "def", "hp"][i % 3])
		if bool(rs.get("ok", false)):
			extra_sq += 1
	_eq("其他职业补 4 次成功", extra_sq, 4)
	_eq("凑满总等级 10", DATA.break_level_from_upgrades(st.load_break_upgrades()), 10)
	var bt_block: Dictionary = st.upgrade_break_stat("diamond", "atk")
	_eq("10 级后未突破不能继续强化", bool(bt_block.get("ok", true)), false)
	_eq("拒绝原因提示突破", String(bt_block.get("reason", "")).contains("突破"), true)
	var shards_bt := int(st.load_relic_shards())
	var bt_ok: Dictionary = st.breakthrough_break()
	_eq("达到 10 级后用残片突破", bool(bt_ok.get("ok", false)), true)
	_eq("突破扣除 10 残片", int(bt_ok.get("shards", -1)), shards_bt - 10)
	_eq("突破后上限 20 级", int(bt_ok.get("max_level", 0)), 20)
	_eq("突破次数写入存档", st.load_break_breakthroughs(), 1)
	_eq("突破后可继续强化", bool(st.upgrade_break_stat("diamond", "atk").get("ok", false)), true)
	_eq("突破后破局者 11 级", int(st.load_break_progress().get("level", 0)), 11)
	for p in [path, "user://roguelike_test_store_fallback.json"]:
		var ap := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(ap):
			DirAccess.remove_absolute(ap)
	st.clear()
	var up_fail: Dictionary = st.upgrade_break_stat("triangle", "def")
	_eq("残片不足升级失败", bool(up_fail.get("ok", true)), false)
	# 仓库洗练：锁定词条消耗与确认流程。
	st.clear()
	rng.seed = 41
	var legend_arr: Array = st.add_items([DATA.make_item("weapon", 4, rng, "triangle")])
	var legend_uid := String((legend_arr[0] as Dictionary).get("uid", ""))
	st.record_run_result([], 0, 0, 500)
	var prev: Dictionary = st.preview_refine_item(legend_uid, [0])
	_eq("仓库预览洗练成功", bool(prev.get("ok", false)), true)
	_eq("锁定 1 条消耗 300 洗练石", int(prev.get("cost", 0)), 300)
	_eq("预览时立即扣洗练石", int(st.load_refine_stones()), 200)
	var prev_new_subs: Array = (prev.get("new", {}) as Dictionary).get("subs", [])
	_eq("锁定词条预览保持不变", prev_new_subs[0], ((prev.get("old", {}) as Dictionary).get("subs", []) as Array)[0])
	var applied: Dictionary = st.apply_refine_item(legend_uid, prev_new_subs, 0)
	_eq("确认保留新词条成功", bool(applied.get("ok", false)), true)
	_eq("确认不重复扣洗练石", int(st.load_refine_stones()), 200)
	var stored_after: Array = st.load_items()
	_eq("洗练结果写入仓库", (stored_after[0] as Dictionary).get("subs", []), prev_new_subs)
	st.clear()
	# 旧存档迁移：装备身上的 enhance 迁移为槽位强化等级，新存档只写槽位等级。
	var legacy_uid := "legacy_weapon_1"
	var legacy := {
		"version": 6,
		"items": [{"uid": legacy_uid, "slot": "weapon", "class_id": "triangle", "rarity": 1, "enhance": 3,
			"main": {"stat": "atk", "value": 10.0}, "sub": {"stat": "crit", "value": 5.0}, "subs": []}],
		"loadout": {"triangle": {"weapon": legacy_uid}},
		"relic_shards": 0,
		"refine_stones": 0,
	}
	var legacy_abs := ProjectSettings.globalize_path(path)
	var lf := FileAccess.open(legacy_abs, FileAccess.WRITE)
	if lf != null:
		lf.store_string(JSON.stringify(legacy))
		lf.close()
	var migrated_levels: Dictionary = st.load_enhance_levels()
	_eq("旧存档装备强化迁移到槽位", int((migrated_levels.get("triangle", {}) as Dictionary).get("weapon", 0)), 3)
	_eq("旧存档迁移后出阵装备展示继承 +3", int(st.equipped_item("triangle", "weapon").get("enhance", 0)), 3)
	var saved_migrated: bool = st.save_items(st.load_items())
	_eq("迁移后保存成功", saved_migrated, true)
	var saved_raw = JSON.parse_string(FileAccess.get_file_as_string(legacy_abs))
	_check("新存档包含槽位强化等级", saved_raw is Dictionary and (saved_raw as Dictionary).get("enhance_levels", null) is Dictionary)
	_eq("新存档槽位强化等级为 3", int(((saved_raw.get("enhance_levels", {}) as Dictionary).get("triangle", {}) as Dictionary).get("weapon", 0)), 3)
	var saved_items = saved_raw.get("items", []) if saved_raw is Dictionary else []
	_check("新存档装备本体不写强化字段", saved_items is Array and not saved_items.is_empty()
			and not (saved_items[0] as Dictionary).has("enhance"))
	_eq("迁移后重载槽位等级", int(st.enhance_levels_for_class("triangle").get("weapon", 0)), 3)
	for p in [path, "user://roguelike_test_store_fallback.json"]:
		var ap := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(ap):
			DirAccess.remove_absolute(ap)
	st.clear()


func _test_break_growth() -> void:
	_eq("每 5 波给 1 残片", DATA.wave_shard_reward(5), 1)
	_eq("非 5 的倍数不发残片", DATA.wave_shard_reward(7), 0)
	_eq("第 10 波给 2 残片（五波段递增）", DATA.wave_shard_reward(10), 2)
	_eq("秘法上限 Lv.1=2", DATA.break_passive_cap(1), 2)
	_eq("秘法上限 Lv.2=3", DATA.break_passive_cap(2), 3)
	_eq("秘法上限 Lv.3=4", DATA.break_passive_cap(3), 4)
	_eq("秘法上限封顶 Lv.9=4", DATA.break_passive_cap(9), 4)
	_eq("攻击强化消耗 3 残片", DATA.break_stat_cost("atk"), 3)
	_eq("防御强化消耗 1 残片", DATA.break_stat_cost("def"), 1)
	_eq("生命强化消耗 2 残片", DATA.break_stat_cost("hp"), 2)
	var up0: Dictionary = DATA.empty_break_upgrades()
	_eq("初始破局者 Lv.1", DATA.break_level_from_upgrades(up0), 1)
	_approx("战士基础攻击倍率 1.25", DATA.break_stat_mult("triangle", up0, "atk"), 1.25, 0.001)
	_approx("战士基础生命倍率 1.15", DATA.break_stat_mult("triangle", up0, "hp"), 1.15, 0.001)
	_approx("骑士基础防御倍率 1.35", DATA.break_stat_mult("square", up0, "def"), 1.35, 0.001)
	_approx("骑士基础攻击倍率 0.85", DATA.break_stat_mult("square", up0, "atk"), 0.85, 0.001)
	var up1: Dictionary = up0.duplicate(true)
	up1["triangle"]["atk"] = 1
	up1["triangle"]["hp"] = 1
	up1["square"]["def"] = 1
	_eq("强化次数决定破局者等级", DATA.break_level_from_upgrades(up1), 4)
	_approx("战士攻击倍率随强化 +0.05", DATA.break_stat_mult("triangle", up1, "atk"), 1.30, 0.001)
	_approx("战士生命倍率随强化 +0.05", DATA.break_stat_mult("triangle", up1, "hp"), 1.20, 0.001)
	_approx("骑士防御倍率随强化 +0.05", DATA.break_stat_mult("square", up1, "def"), 1.40, 0.001)
	_eq("旧版升级自动折算强化不丢等级", DATA.break_level_from_upgrades(DATA.legacy_break_upgrades(4)), 4)
	# 破局者强化进入开局属性；同一次强化只影响对应职业对应属性。
	var sim_l1 = SIM.new()
	sim_l1.set_seed(5)
	sim_l1.start_run("triangle", {}, {}, 1, 0, up0)
	sim_l1.set_loadout([], [])
	var st_l1: Dictionary = sim_l1.stats()
	var sim_l2 = SIM.new()
	sim_l2.set_seed(5)
	sim_l2.start_run("triangle", {}, {}, 2, 0, up1)
	sim_l2.set_loadout([], [])
	var st_l2: Dictionary = sim_l2.stats()
	_approx("强化战士攻击后开局攻击 +0.8", float(st_l2.get("atk", 0.0)) - float(st_l1.get("atk", 0.0)), 16.0 * 0.05, 0.01)
	_approx("强化生命后开局生命 +7.0", float(st_l2.get("max_hp", 0.0)) - float(st_l1.get("max_hp", 0.0)), 140.0 * 0.05, 0.01)
	_approx("战士基础开局生命 140×1.15", float(st_l1.get("max_hp", 0.0)), 140.0 * 1.15, 0.01)
	var sim_sq = SIM.new()
	sim_sq.set_seed(5)
	sim_sq.start_run("square", {}, {}, 4, 0, up1)
	sim_sq.set_loadout([], [])
	var st_sq: Dictionary = sim_sq.stats()
	_approx("骑士不享受战士攻击强化", float(st_sq.get("atk", 0.0)), 11.0 * 0.85, 0.01)
	_approx("骑士享受自身防御强化", float(st_sq.get("def", 0.0)), 10.0 * 1.40, 0.01)
	# 清 10 波：第 5 波给 1 残片、第 10 波给 2 残片；轮末可离开结算。
	var sim = SIM.new()
	sim.set_seed(11)
	sim.start_run("triangle")
	for w in range(1, DATA.WAVES_PER_ROUND * 2 + 1):
		sim._wave_spawned = sim._wave_total
		sim._spawn_timer = 999.0
		sim.enemies.clear()
		sim.tick(0.05)
		_eq("第 %d 波进入奖励" % w, String(sim.state), "reward")
		sim.choose_reward(0)
		if w % DATA.WAVES_PER_ROUND != 0:
			_eq("第 %d 波选完进入中场休息" % w, String(sim.state), "rest")
			sim.skip_rest()
		elif w < DATA.WAVES_PER_ROUND * 2:
			_eq("第 %d 波轮末可离开" % w, String(sim.state), "leave_choice")
			_eq("第 %d 波选择继续" % w, sim.continue_run(), true)
			sim.skip_rest()
	_eq("第 10 波轮末进入离开选择", String(sim.state), "leave_choice")
	_eq("本局波次残片累计 3", int(sim.run_wave_shards), 3)
	_eq("本局洗练石累计 10", int(sim.refine_stones), DATA.WAVES_PER_ROUND * 2 * DATA.REFINE_STONES_PER_WAVE)
	_eq("离开成功", sim.leave_run(), true)
	_eq("离开结算基础残片 3", int(sim.last_run_result.get("base_shards", 0)), 3)
	# 洗练石品质/锁定消耗与突破规则。
	_eq("白装洗练石 5", DATA.refine_stone_cost(0, 0), 5)
	_eq("传说装备 100 洗练石", DATA.refine_stone_cost(4, 0), 100)
	_eq("传说锁 1 条 300", DATA.refine_stone_cost(4, 1), 300)
	_eq("传说锁 2 条 1200", DATA.refine_stone_cost(4, 2), 1200)
	_eq("传说锁 3 条 3200", DATA.refine_stone_cost(4, 3), 3200)
	_eq("传说锁 4 条 8000", DATA.refine_stone_cost(4, 4), 8000)
	_eq("锁词条最多 4 且至少留 1 条可洗", DATA.clean_refine_locks([0, 1, 2, 3, 4], 5), [0, 1, 2, 3])
	_eq("初段等级上限 10", DATA.break_max_level_for(0), 10)
	_eq("初段职业强化上限 5", DATA.break_class_stat_cap(0), 5)
	_eq("首次突破消耗 10 残片", DATA.breakthrough_cost(0), 10)
	_eq("突破后上限 +10 级", DATA.break_max_level_for(1), 20)
	_eq("突破后职业上限 +5 次", DATA.break_class_stat_cap(1), 10)
	_eq("突破后再次突破消耗 20 残片", DATA.breakthrough_cost(1), 20)
	# 锁定词条洗练只重随未锁定项；消耗洗练石。
	var rng_lock := RandomNumberGenerator.new()
	rng_lock.seed = 99
	var test_item: Dictionary = DATA.make_item("weapon", 4, rng_lock, "triangle")
	var locked_before: Dictionary = ((test_item.get("subs", []) as Array)[0] as Dictionary).duplicate(true)
	var rerolled: Dictionary = DATA.reroll_subs(test_item, rng_lock, [0])
	_eq("锁定词条保持不变", (rerolled.get("subs", []) as Array)[0], locked_before)
	_eq("洗练石按品质与锁定扣费", DATA.refine_stone_cost(int(test_item.get("rarity", 0)), 1), 300)


func _test_ui() -> void:
	var play_script: Script = load("res://scripts/ui/roguelike_play.gd")
	var play = play_script.new()
	play.store.base_path = "user://roguelike_test_ui_store.json"
	play.store.fallback_path = "user://roguelike_test_ui_store_fallback.json"
	play.store.clear()
	root.add_child(play)
	play.size = Vector2(1160, 520)
	await process_frame
	var music := root.get_node_or_null("Music")
	if music != null:
		_eq("肉鸽对战界面切到专属 BGM", String(music.call("current")), "roguelike_battle")
	_eq("界面默认显示选英雄浮层", bool(play.get("_class_overlay").visible), true)
	_eq("四个职业按钮", (play.get("_class_buttons") as Array).size(), 4)
	var rng_ui := RandomNumberGenerator.new()
	rng_ui.seed = 77
	var pre_weapon: Dictionary = DATA.make_item("weapon", 1, rng_ui, "triangle")
	var added_ui: Array = play.store.add_items([pre_weapon])
	var pre_uid := String((added_ui[0] as Dictionary).get("uid", ""))
	play.store.save_loadout({"triangle": {"weapon": pre_uid}})
	play.call("_on_class_pressed", 0)
	await process_frame
	var sim = play.get("sim")
	_eq("选职业后直接开局", String(sim.state), "playing")
	_eq("开局带入出阵装备", String(sim.equipment.get("weapon", {}).get("uid", "")), pre_uid)
	_eq("开局后出阵装备已从仓库取出", play.store.load_items().size(), 0)
	_eq("默认总战技 4 个", sim.active_skills.size(), DATA.TOTAL_SKILL_SLOTS)
	_eq("默认秘法 2 个（Lv.1 上限）", sim.active_passives.size(), DATA.break_passive_cap(1))
	_eq("选职业后关闭选英雄浮层", bool(play.get("_class_overlay").visible), false)
	# 技能预设（三槽结构）开局生效。
	play.store.save_skill_presets({"diamond": {
		"active_slot": 0,
		"slots": [
			{"name": "预设 1", "skills": ["pierce", "shock_arrow"], "passives": ["precision_shot"]},
			{"name": "预设 2", "skills": [], "passives": []},
			{"name": "预设 3", "skills": [], "passives": []},
		],
	}})
	play.call("_start_class", "diamond")
	await process_frame
	sim = play.get("sim")
	_eq("开局应用已保存战技预设（2 基础+2 可选）", sim.active_skills.size(), DATA.TOTAL_SKILL_SLOTS)
	_check("预设可选战技已生效", sim.active_skills.has("pierce") and sim.active_skills.has("shock_arrow"))
	_eq("开局应用已保存秘法预设", sim.active_passives, ["precision_shot"])
	play.call("debug_start", "diamond", true, false)
	await process_frame
	sim = play.get("sim")
	_eq("界面开始战斗", String(sim.state), "playing")
	_eq("界面演示棋子已摆放", String(sim.pieces[0]), "soldier")
	_eq("界面马棋子全局已摆放", String(sim.pieces[1]), "horse")
	_approx("未打开选择时正常速度", float(play.call("_time_scale")), 1.0, 0.001)
	# 点击空格 → 棋子选择浮层，确认放置，期间减速 90%。
	sim.piece_tokens = 1
	play.call("debug_open_chooser", 2)
	await process_frame
	_eq("棋子选择浮层显示", bool(play.get("_piece_overlay").visible), true)
	_approx("选择棋子时游戏减速 90%", float(play.call("_time_scale")), DATA.PIECE_SLOW_SCALE, 0.001)
	play.call("_on_piece_confirm_pressed")
	await process_frame
	_eq("确认后放置成功", String(sim.pieces[2]), String(play.get("_chooser_kind")))
	_eq("确认后关闭选择浮层", bool(play.get("_piece_overlay").visible), false)
	# 背包/洗练（锁词条选择 → 预览 → 选择保留/放弃）。
	sim.refine_stones = 400
	play.call("debug_demo_items")
	await process_frame
	var wpn_before: Dictionary = (sim.equipment.get("weapon", {}) as Dictionary).duplicate(true)
	play.call("debug_open_bag")
	await process_frame
	_eq("背包浮层显示", bool(play.get("_bag_overlay").visible), true)
	_eq("已装备列表 5 行", (play.get("_bag_equip_list") as Node).get_child_count(), 5)
	var stones_before := int(sim.refine_stones)
	play.call("_on_refine_pressed", "equip", "weapon")
	await process_frame
	_check("打开洗练锁定选择浮层", bool(play.get("_refine_setup_overlay").visible))
	play.call("_on_refine_lock_toggled", true, 0)
	await process_frame
	play.call("_on_refine_setup_confirm")
	await process_frame
	_eq("锁定后扣对应洗练石", int(sim.refine_stones), stones_before - DATA.refine_stone_cost(int(wpn_before.get("rarity", 0)), 1))
	_check("洗练结果浮层显示", bool(play.get("_refine_overlay").visible))
	_eq("锁定词条保持不变", (sim.refine_preview.get("new", {}).get("subs", []) as Array)[0], (wpn_before.get("subs", []) as Array)[0])
	_eq("预览时装备尚未改变", sim.equipment.get("weapon", {}).get("subs", []), wpn_before.get("subs", []))
	play.call("_on_refine_decision", false)
	await process_frame
	_eq("放弃后关闭洗练浮层", bool(play.get("_refine_overlay").visible), false)
	_eq("放弃后保留原子词条", sim.equipment.get("weapon", {}).get("subs", []), wpn_before.get("subs", []))
	# 清波 → 三选一 → 非轮末中场休息 → 跳过 → 下一层。
	play.call("_close_all_overlays")
	play.call("debug_start", "diamond", true, true)
	await process_frame
	sim = play.get("sim")
	_eq("界面能弹出三选一", String(sim.state), "reward")
	_eq("三选一浮层显示", bool(play.get("_reward_overlay").visible), true)
	_eq("合并奖励卡片数量为三选一", (play.get("_reward_list") as Node).get_child_count(), 3)
	play.call("_on_reward_choice", 0)
	await process_frame
	_eq("非轮末选完一项进入中场休息", String(sim.state), "rest")
	_eq("休息浮层显示", bool(play.get("_rest_overlay").visible), true)
	play.call("_on_rest_skip_pressed")
	await process_frame
	_eq("跳过后进入下一层", int(sim.wave), 2)
	_eq("跳过后回到战斗", String(sim.state), "playing")
	# 清到轮末离开，带出装备并结算。
	play.call("debug_start", "diamond", true, true)
	sim = play.get("sim")
	sim.wave = DATA.WAVES_PER_ROUND
	var pick_reward := 0
	for ri in sim.reward_choices.size():
		if String(sim.reward_choices[ri].get("kind", "")) == "item":
			pick_reward = ri
			break
	play.call("_on_reward_choice", pick_reward)
	await process_frame
	_eq("轮末选完进入离开选择", String(sim.state), "leave_choice")
	_eq("离开浮层显示", bool(play.get("_leave_overlay").visible), true)
	play.call("_on_leave_pressed")
	await process_frame
	_eq("离开后结果状态", String(sim.state), "extracted")
	_eq("离开后显示结算", bool(play.get("_result_overlay").visible), true)
	var wh: Array = play.store.load_items()
	_check("离开后装备存入仓库", wh.size() >= 1)
	play.store.clear()
	for p in ["user://roguelike_test_ui_store.json", "user://roguelike_test_ui_store_fallback.json"]:
		var ap := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(ap):
			DirAccess.remove_absolute(ap)
	play.queue_free()
	await process_frame
	if music != null:
		_eq("离开肉鸽界面恢复菜单曲", String(music.call("current")), "menu")
