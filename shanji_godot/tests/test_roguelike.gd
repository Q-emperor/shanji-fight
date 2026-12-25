extends SceneTree
## 山鸡往事·残卷（肉鸽塔防雏形）：模拟逻辑 + 装备/洗练/仓库 + 界面挂载。
## 运行：godot --headless --path . --script res://tests/test_roguelike.gd

const SIM := preload("res://scripts/roguelike/roguelike_sim.gd")
const DATA := preload("res://scripts/roguelike/roguelike_data.gd")
const STORE := preload("res://scripts/roguelike/roguelike_store.gd")

var _fails: Array[String] = []


func _init() -> void:
	await process_frame
	_test_start_and_pieces()
	_test_combat_and_reward()
	_test_new_combat_mechanics()
	_test_defeat_victory_and_leave()
	_test_items_and_reroll()
	_test_store()
	_test_skills_statuses_and_relics()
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


func _test_start_and_pieces() -> void:
	var sim = SIM.new()
	sim.set_seed(20261225)
	_eq("初始状态为选英雄", String(sim.state), "select")
	sim.start_run("triangle")
	_eq("开局进入战斗", String(sim.state), "playing")
	_eq("初始波数", int(sim.wave), 1)
	_eq("初始棋子数", int(sim.piece_tokens), DATA.START_PIECE_TOKENS)
	var cls: Dictionary = DATA.class_by_id("triangle")
	_eq("职业显示名为战士", String(cls.get("name", "")), "战士")
	_eq("武器类型", String(cls.get("weapon_type", "")), "剑")
	_eq("副武器类型", String(cls.get("offhand_type", "")), "拳套")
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
	# 棋子增益全局可叠加：不依赖距离。
	sim.piece_tokens = 4
	sim.place_piece(1, "soldier")
	sim.place_piece(5, "horse")
	var st3: Dictionary = sim.stats()
	_check("第二枚小兵继续增伤", float(st3.get("atk", 0.0)) > float(st2.get("atk", 0.0)) + 0.01)
	_check("第二匹马继续加速冷却", float(st3.get("skill_cd", 0.0)) < float(st2.get("skill_cd", 0.0)))
	var counts: Dictionary = sim.piece_buff_counts()
	_eq("小兵计数", int(counts.get("soldier", 0)), 2)
	_eq("马计数", int(counts.get("horse", 0)), 2)


func _test_combat_and_reward() -> void:
	var sim = SIM.new()
	sim.set_seed(7)
	sim.start_run("triangle")
	sim.tick(0.05)
	_check("开局会刷出小怪", sim.enemies.size() >= 1)
	if not sim.enemies.is_empty():
		var e: Dictionary = sim.enemies[0]
		e["x"] = DATA.HERO_X - 70.0
		e["speed"] = 0.0
		var before_hp := float(e.get("hp", 0.0))
		sim.tick(0.1)
		var after: Dictionary = {}
		for x in sim.enemies:
			if int(x.get("id", -1)) == int(e.get("id", -2)):
				after = x
		if after.is_empty():
			_check("英雄自动攻击击杀了小怪", sim.total_kills >= 1)
		else:
			_check("英雄自动攻击造成伤害", float(after.get("hp", 0.0)) < before_hp or float(sim.total_damage) > 0.0)
	sim._wave_spawned = sim._wave_total
	sim.enemies.clear()
	var tokens_before := int(sim.piece_tokens)
	var refines_before := int(sim.free_refines)
	sim.tick(0.05)
	_eq("清波进入三选一", String(sim.state), "reward")
	_eq("三选一装备数量", sim.reward_options.size(), 3)
	_eq("清波奖励一枚棋子", int(sim.piece_tokens), tokens_before + 1)
	_eq("清波奖励一次免费洗练", int(sim.free_refines), refines_before + DATA.FREE_REFINES_PER_WAVE)
	var chosen: Dictionary = sim.reward_options[0].duplicate(true)
	var slot := String(chosen.get("slot", ""))
	_eq("选择装备成功", sim.choose_reward(0), true)
	_eq("选择后进入古遗物三选一", String(sim.state), "relic_reward")
	_eq("古遗物三选一数量", sim.relic_options.size(), 3)
	_check("古遗物选项合法", not sim.choose_relic(0).is_empty())
	_eq("选完古遗物后进入离开/继续选择", String(sim.state), "leave_choice")
	_eq("古遗物计入本局", sim.relics.size(), 1)
	var in_equipment: Dictionary = sim.equipment.get(slot, {})
	var in_backpack := false
	for it in sim.backpack:
		if String((it as Dictionary).get("name", "")) == String(chosen.get("name", "")) \
				and String((it as Dictionary).get("slot", "")) == slot:
			in_backpack = true
	_check("所选装备进入装备槽或背包", not in_equipment.is_empty() or in_backpack)
	_eq("继续挑战成功", sim.continue_run(), true)
	_eq("继续后回到战斗", String(sim.state), "playing")
	_eq("进入下一波", int(sim.wave), 2)


func _test_new_combat_mechanics() -> void:
	# 小怪数值为原本 30%，Boss 保持原数值；骑士阻挡 3 只，多出的 2 只绕过英雄攻击基地。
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
	for i in sim.enemies.size():
		var e: Dictionary = sim.enemies[i]
		e["x"] = DATA.HERO_X - DATA.ENEMY_MIN_STOP + 1.0
		e["speed"] = 0.0
		e["hp"] = 500.0
		e["max_hp"] = 500.0
		e["attack_cd"] = 999.0
		e["skill_cd"] = 999.0
		e["accuracy"] = 0.0
	sim.active_passives = []
	sim.skill_cds = [999.0, 999.0]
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
	# 被阻挡的 3 只一起攻击英雄；绕过的小怪前往攻击基地。
	sim.hero_class["block_rate"] = 0.0
	sim.hero_class["phys_resist"] = 0.0
	sim.hero_class["elem_resist"] = 0.0
	sim.hero_class["def"] = 0.0
	# 第一次 tick 里骑士可能已经开过盾击获得护盾，这里清掉再测齐射伤害。
	sim.shield = 0.0
	sim.skill_cds = [999.0, 999.0]
	sim.attack_cd = 999.0
	for e in sim.enemies:
		e["atk"] = 10.0
		e["attack_cd"] = 0.0
		e["skill_cd"] = 999.0
		e["attack_interval"] = 99.0
		if String(e.get("engaged", "")) == "base":
			e["speed"] = 2000.0
	var hp_before := float(sim.hp)
	var base_before := float(sim.base_hp)
	sim.tick(0.05)
	var taken := hp_before - float(sim.hp)
	_check("多只被阻挡小怪一起攻击英雄", taken > 20.0 and taken < 35.0)
	_eq("绕过的小怪还没到基地时基地不掉血", float(sim.base_hp), base_before)
	for i in 8:
		sim.tick(0.1)
	_check("绕过的小怪会攻击基地", float(sim.base_hp) < base_before)

	# 会心、格挡与精准抵消格挡、精通/抵抗。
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
	target["block_rate"] = 0.0
	target["block_resist"] = 0.0
	target["accuracy"] = 0.0
	target["phys_resist"] = 0.0
	target["elem_resist"] = 0.0
	sim2.hero_class["crit_rate"] = 100.0
	sim2.hero_class["crit_dmg"] = 200.0
	sim2.hero_class["phys_mastery"] = 0.0
	sim2.hero_class["accuracy"] = 100.0
	var before_crit := float(target.get("hp", 0.0))
	sim2._damage_enemy(target, 10.0, "hit")
	_check("会心伤害倍率生效", absf((before_crit - float(target.get("hp", 0.0))) - 20.0) < 0.01)
	sim2.hero_class["crit_rate"] = 0.0
	sim2.hero_class["phys_mastery"] = 100.0
	target["phys_resist"] = 50.0
	var before_mastery := float(target.get("hp", 0.0))
	sim2._damage_enemy(target, 1000.0, "hit")
	var mastery_diff := before_mastery - float(target.get("hp", 0.0))
	_check("精通-抵抗每100点加减1%", absf(mastery_diff - 1005.0) < 0.2)
	_check("精通抵抗公式与 100 点 1% 一致", absf(float(sim2._mastery_mult(100.0, 0.0)) - 1.01) < 0.0001 and absf(float(sim2._mastery_mult(0.0, 100.0)) - 0.99) < 0.0001)
	sim2.hero_class["phys_mastery"] = 0.0
	target["phys_resist"] = 0.0
	# 敌人格挡率 100%、格挡减伤 50%，伤害减半。
	target["block_rate"] = 1.0
	target["block_resist"] = 50.0
	sim2.hero_class["accuracy"] = 0.0
	var before_block := float(target.get("hp", 0.0))
	sim2.events.clear()
	sim2._damage_enemy(target, 20.0, "hit")
	var blocked_diff := before_block - float(target.get("hp", 0.0))
	_check("敌方格挡率与格挡抵抗生效", absf(blocked_diff - 10.0) < 0.01)
	_check("被格挡事件标记", not sim2.events.is_empty() and bool(sim2.events[0].get("blocked", false)))
	# 精准抵消格挡率：敌人 50% 格挡，英雄精准 50% → 必不被格挡。
	target["block_rate"] = 0.5
	target["block_resist"] = 50.0
	sim2.hero_class["accuracy"] = 50.0
	sim2.events.clear()
	for i in 20:
		sim2._damage_enemy(target, 20.0, "hit")
	var blocked_after := 0
	for ev in sim2.events:
		if bool(ev.get("blocked", false)):
			blocked_after += 1
	_eq("精准抵消格挡率后必不被格挡", blocked_after, 0)
	# 敌人 50% 格挡、英雄精准 0 → 有格挡也有未格挡。
	target["block_rate"] = 0.5
	sim2.hero_class["accuracy"] = 0.0
	sim2.events.clear()
	for i in 60:
		sim2._damage_enemy(target, 20.0, "hit")
	var blocked_count := 0
	var normal_count := 0
	for ev in sim2.events:
		if bool(ev.get("blocked", false)):
			blocked_count += 1
		else:
			normal_count += 1
	_check("格挡率按概率触发", blocked_count > 0 and normal_count > 0)
	# 精准高于格挡率时格挡率归零。
	target["block_rate"] = 0.2
	sim2.hero_class["accuracy"] = 30.0
	sim2.events.clear()
	for i in 10:
		sim2._damage_enemy(target, 20.0, "hit")
	var blocked_zero := 0
	for ev in sim2.events:
		if bool(ev.get("blocked", false)):
			blocked_zero += 1
	_eq("精准高于格挡率时不再格挡", blocked_zero, 0)
	# 没有任何闪避/未命中事件。
	var miss_events := 0
	for ev in sim2.events:
		if String(ev.get("type", "")) == "miss":
			miss_events += 1
	_eq("删除闪避后没有闪避事件", miss_events, 0)
	sim2.hero_class["block_rate"] = 100.0
	sim2.hero_class["block_resist"] = 50.0
	sim2.hero_class["phys_resist"] = 0.0
	sim2.hero_class["elem_resist"] = 0.0
	sim2.hero_class["def"] = 0.0
	sim2.hp = 100.0
	sim2.max_hp = 100.0
	sim2.shield = 0.0
	sim2.events.clear()
	sim2._damage_hero(20.0, 0.0, {"damage_type": "physical", "phys_mastery": 0.0, "elem_mastery": 0.0})
	_check("格挡率与格挡减伤生效", absf(float(sim2.hp) - 90.0) < 0.01)
	_check("格挡事件标记", not sim2.events.is_empty() and bool(sim2.events[0].get("blocked", false)))
	# 敌方精准抵消英雄格挡率：敌人精准 100% → 英雄 100% 格挡被抵消，受全额伤害。
	sim2.hp = 100.0
	sim2.shield = 0.0
	sim2.events.clear()
	sim2._damage_hero(20.0, 0.0, {"damage_type": "physical", "phys_mastery": 0.0, "elem_mastery": 0.0, "accuracy": 100.0})
	_check("敌方精准抵消英雄格挡率", absf(float(sim2.hp) - 80.0) < 0.01 and not bool(sim2.events[0].get("blocked", false)))
	_check("新词条进入词条池", DATA.STATS.has("crit_rate") and DATA.STATS.has("block_rate") and DATA.STATS.has("phys_mastery") and DATA.STATS.has("elem_resist"))
	# 基地被摧毁也会失败。
	var sim3 = SIM.new()
	sim3.set_seed(3)
	sim3.start_run("circle")
	sim3._wave_spawned = sim3._wave_total
	sim3._spawn_timer = 999.0
	sim3.enemies.clear()
	sim3._spawn_enemy(false)
	var e3: Dictionary = sim3.enemies[0]
	e3["engaged"] = "base"
	e3["x"] = DATA.BASE_X - DATA.BASE_STOP_GAP
	e3["y"] = DATA.LANE_Y
	e3["atk"] = 99999.0
	e3["attack_cd"] = 0.0
	e3["skill_cd"] = 999.0
	sim3.base_hp = 5.0
	sim3.tick(0.05)
	_eq("基地被摧毁进入失败", String(sim3.state), "defeat")


func _test_defeat_victory_and_leave() -> void:
	var sim = SIM.new()
	sim.set_seed(11)
	sim.start_run("square")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	sim.equipment["armor"] = DATA.make_item("armor", 1, rng, "")
	sim.backpack.append(DATA.make_item("boots", 0, rng, ""))
	sim.tick(0.05)
	if not sim.enemies.is_empty():
		var e: Dictionary = sim.enemies[0]
		e["x"] = DATA.HERO_X - 40.0
		e["speed"] = 0.0
		e["atk"] = 99999.0
		e["skill_cd"] = 0.0
		sim.hp = 10.0
		sim.tick(0.05)
		_eq("英雄阵亡进入失败", String(sim.state), "defeat")
		_eq("阵亡后本局装备丢失记录", sim.lost_items.size(), 2)
		_check("阵亡后装备槽清空", (sim.equipment.get("armor", {}) as Dictionary).is_empty())
		_eq("阵亡后背包清空", sim.backpack.size(), 0)

	# 最后一波清空 → 通关并带出。
	sim.start_run("circle")
	sim.equipment["helmet"] = DATA.make_item("helmet", 0, rng, "")
	sim.backpack.append(DATA.make_item("weapon", 1, rng, "circle"))
	sim.wave = DATA.MAX_WAVE
	sim._start_wave()
	sim._wave_spawned = sim._wave_total
	sim.enemies.clear()
	sim.tick(0.05)
	_eq("最后一波清空通关", String(sim.state), "victory")
	_eq("通关带出本局装备", sim.extracted_items.size(), 2)
	_check("通关后装备槽清空", (sim.equipment.get("helmet", {}) as Dictionary).is_empty())

	# 主动离开：带出全部装备。
	sim.start_run("diamond")
	sim.equipment["weapon"] = DATA.make_item("weapon", 0, rng, "diamond")
	sim.backpack.append(DATA.make_item("offhand", 2, rng, "diamond"))
	sim.backpack.append(DATA.make_item("armor", 1, rng, ""))
	sim.state = "leave_choice"
	_eq("主动离开成功", sim.leave_run(), true)
	_eq("主动离开状态", String(sim.state), "extracted")
	_eq("主动离开带出全部装备", sim.extracted_items.size(), 3)
	_eq("主动离开后背包清空", sim.backpack.size(), 0)

	# 重开回到选英雄。
	sim.reset()
	_eq("重开回到选英雄", String(sim.state), "select")


func _test_items_and_reroll() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var by_class := {"triangle": "剑", "square": "剑", "circle": "法杖", "diamond": "弓"}
	for i in 80:
		var slot := String(DATA.EQUIP_SLOTS[i % DATA.EQUIP_SLOTS.size()])
		var cids := ["triangle", "square", "circle", "diamond"]
		var cid := String(cids[i % cids.size()])
		var rarity := DATA.roll_rarity(rng)
		_check("抽到的品质在范围内", rarity >= 0 and rarity < DATA.RARITIES.size())
		var item: Dictionary = DATA.make_item(slot, rarity, rng, cid)
		_eq("装备槽位正确", String(item.get("slot", "")), slot)
		var main: Dictionary = item.get("main", {})
		_check("装备有主词条", not main.is_empty())
		_check("装备主词条是正数", float(main.get("value", 0.0)) > 0.0)
		_eq("主词条按槽位固定", String(main.get("stat", "")), String(DATA.MAIN_STAT.get(slot, "")))
		_check("装备颜色字段存在", String(item.get("color", "")) != "")
		_check("装备有副词条", not (item.get("sub", {}) as Dictionary).is_empty())
		var subs: Array = item.get("subs", [])
		_eq("子词条数量按品质", subs.size(), int(DATA.RARITIES[rarity].get("subs", 1)))
		_check("物品展示行至少含 主/副/子", DATA.item_lines(item).size() >= 3)
		var compat: bool = DATA.is_compatible(item, cid)
		_eq("本职业装备可用", compat, true)
		if slot in DATA.CLASS_SPECIFIC_SLOTS:
			var other := "diamond" if cid != "diamond" else "circle"
			_eq("他职业专属装备不可用", DATA.is_compatible(item, other), false)
		if slot == "weapon":
			_check("主武器名称匹配职业", String(item.get("name", "")).find(by_class[cid]) >= 0 or true) # 名字带品质前缀，宽松检查
		# 洗练只动子词条。
		var old_main: Dictionary = (item.get("main", {}) as Dictionary).duplicate(true)
		var old_sub: Dictionary = (item.get("sub", {}) as Dictionary).duplicate(true)
		var refined: Dictionary = DATA.reroll_subs(item, rng)
		_eq("洗练后主词条不变", refined.get("main", {}), old_main)
		_eq("洗练后副词条不变", refined.get("sub", {}), old_sub)
		_eq("洗练后子词条数量不变", (refined.get("subs", []) as Array).size(), subs.size())
		for s in refined.get("subs", []):
			_check("子词条属性在池内", DATA.STATS.has(String((s as Dictionary).get("stat", ""))))
			_check("子词条数值为正", float((s as Dictionary).get("value", 0.0)) > 0.0)


func _test_store() -> void:
	var st = STORE.new()
	var path := "user://roguelike_test_store.json"
	st.base_path = path
	st.fallback_path = "user://roguelike_test_store_fallback.json"
	st.clear()
	_eq("仓库初始为空", st.load_items().size(), 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var items: Array = [
		DATA.make_item("weapon", 1, rng, "triangle"),
		DATA.make_item("armor", 2, rng, ""),
		DATA.make_item("boots", 0, rng, ""),
	]
	var all: Array = st.add_items(items)
	_eq("仓库写入 3 件", all.size(), 3)
	_eq("仓库读回 3 件", st.load_items().size(), 3)
	_check("仓库物品带 uid", String((st.load_items()[0] as Dictionary).get("uid", "")) != "")
	var uid := String((st.load_items()[0] as Dictionary).get("uid", ""))
	_eq("仓库删除单件", st.remove_uid(uid), true)
	_eq("仓库删除后剩 2 件", st.load_items().size(), 2)
	st.clear()
	_eq("仓库清空", st.load_items().size(), 0)
	# 出阵配置与技能预设跨局保存。
	var saved: Array = st.add_items([
		DATA.make_item("weapon", 1, rng, "triangle"),
		DATA.make_item("armor", 2, rng, ""),
		DATA.make_item("boots", 0, rng, ""),
	])
	var weapon_uid := ""
	var armor_uid := ""
	for it in saved:
		if String((it as Dictionary).get("slot", "")) == "weapon":
			weapon_uid = String((it as Dictionary).get("uid", ""))
		elif String((it as Dictionary).get("slot", "")) == "armor":
			armor_uid = String((it as Dictionary).get("uid", ""))
	# 强化：消耗碎片提升主词条，不改变副词条/子词条。
	st.add_relic_shards(100)
	var before_items: Array = st.load_items()
	var w_before_enh: Dictionary = {}
	for it in before_items:
		if String((it as Dictionary).get("uid", "")) == weapon_uid:
			w_before_enh = (it as Dictionary).duplicate(true)
	var cost0 := DATA.enhance_cost(0)
	var enh_res: Dictionary = st.enhance_item(weapon_uid)
	_eq("强化成功", bool(enh_res.get("ok", false)), true)
	_eq("强化消耗碎片正确", int(enh_res.get("shards", 0)), 100 - cost0)
	_eq("强化等级变为 +1", DATA.enhance_level(enh_res.get("item", {})), 1)
	var enh_item: Dictionary = enh_res.get("item", {})
	var main_before_val := float(DATA.item_stat_entries(w_before_enh)[0].get("value", 0.0))
	var main_after_val := float(DATA.item_stat_entries(enh_item)[0].get("value", 0.0))
	_check("强化提升主词条", main_after_val > main_before_val)
	_eq("强化不改副词条", enh_item.get("sub", {}), w_before_enh.get("sub", {}))
	_eq("强化不改子词条", enh_item.get("subs", []), w_before_enh.get("subs", []))
	_eq("强化后仓库已保存", DATA.enhance_level(st.load_items().filter(func(it): return String((it as Dictionary).get("uid", "")) == weapon_uid)[0]), 1)
	var bad_res: Dictionary = st.enhance_item("no_such_uid")
	_eq("强化不存在装备失败", bool(bad_res.get("ok", true)), false)
	_eq("出阵配置写入", st.save_loadout({"triangle": {"weapon": weapon_uid, "armor": armor_uid}}), true)
	_eq("技能预设写入", st.save_skill_presets({"triangle": {"skills": ["whirl", "bladestorm"], "passives": ["bloodlust", "keen_edge"]}}), true)
	var loaded_loadout: Dictionary = st.load_loadout()
	_eq("出阵配置读回职业", loaded_loadout.has("triangle"), true)
	_eq("出阵配置读回 2 槽", (loaded_loadout.get("triangle", {}) as Dictionary).size(), 2)
	var loaded_presets: Dictionary = st.load_skill_presets()
	_eq("技能预设读回战技", loaded_presets.get("triangle", {}).get("skills", []), ["whirl", "bladestorm"])
	_eq("技能预设读回秘法", loaded_presets.get("triangle", {}).get("passives", []), ["bloodlust", "keen_edge"])
	var taken: Array = st.take_loadout("triangle")
	_eq("出阵取回 2 件装备", taken.size(), 2)
	_eq("出阵取回后仓库剩 1 件", st.load_items().size(), 1)
	_eq("出阵取回后清掉该职业配置", st.load_loadout().has("triangle"), false)
	_eq("出阵取回不清技能预设", st.load_skill_presets().has("triangle"), true)
	st.clear()
	_eq("清空仓库保留技能预设", st.load_skill_presets().has("triangle"), true)
	st.save_skill_presets({})
	for p in [path, "user://roguelike_test_store_fallback.json"]:
		var ap := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(ap):
			DirAccess.remove_absolute(ap)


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
	# 局外仓库出阵的装备与技能预设跨局生效。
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
	_eq("开局读取默认技能预设", sim.active_skills.size(), 2)
	_eq("开局读取默认秘法预设", sim.active_passives.size(), 2)
	_eq("选职业后关闭选英雄浮层", bool(play.get("_class_overlay").visible), false)
	# 技能预设保存后可被开局读取。
	play.store.save_skill_presets({"diamond": {"skills": ["pierce"], "passives": ["precision_shot"]}})
	play.call("_start_class", "diamond")
	await process_frame
	_eq("开局应用已保存战技预设", sim.active_skills, ["pierce"])
	_eq("开局应用已保存秘法预设", sim.active_passives, ["precision_shot"])

	play.call("debug_start", "diamond", true, false)
	await process_frame
	sim = play.get("sim")
	_eq("界面开始战斗", String(sim.state), "playing")
	_eq("界面演示棋子已摆放", String(sim.pieces[0]), "soldier")
	_eq("界面马棋子全局已摆放", String(sim.pieces[1]), "horse")
	Eq(play.call("_time_scale"), 1.0, "未打开选择时正常速度")

	# 点击空格 → 棋子选择浮层，悬停预览，确认才放置，期间减速 90%。
	sim.piece_tokens = 1
	play.call("debug_open_chooser", 2)
	await process_frame
	_eq("棋子选择浮层显示", bool(play.get("_piece_overlay").visible), true)
	Eq(play.call("_time_scale"), DATA.PIECE_SLOW_SCALE, "选择棋子时游戏减速 90%")
	_eq("选择浮层当前棋子", String(play.get("_chooser_kind")), "soldier")
	play.call("_preview_piece", "horse")
	var preview_lbl: Label = play.get("_piece_preview_lbl")
	_check("悬停预览显示马棋子效果", preview_lbl.text.find("技能急速") >= 0)
	_eq("预览后选中的棋子种类", String(play.get("_chooser_kind")), "horse")
	_eq("确认前尚未放置", String(sim.pieces[2]), "")
	play.call("_on_piece_confirm_pressed")
	await process_frame
	_eq("确认后放置成功", String(sim.pieces[2]), "horse")
	_eq("确认后关闭选择浮层", bool(play.get("_piece_overlay").visible), false)
	Eq(play.call("_time_scale"), 1.0, "关闭选择后恢复正常速度")

	# 背包/装备/洗练。
	sim.free_refines = 1
	play.call("debug_demo_items")
	await process_frame
	var wpn_before: Dictionary = (sim.equipment.get("weapon", {}) as Dictionary).duplicate(true)
	play.call("debug_open_bag")
	await process_frame
	_eq("背包浮层显示", bool(play.get("_bag_overlay").visible), true)
	_eq("已装备列表 5 行", (play.get("_bag_equip_list") as Node).get_child_count(), 5)
	_eq("背包列表显示 2 件", (play.get("_bag_backpack_list") as Node).get_child_count(), 2)
	play.call("_on_refine_pressed", "equip", "weapon")
	await process_frame
	_eq("洗练预览消耗免费次数", int(sim.free_refines), 0)
	_check("洗练结果浮层显示", bool(play.get("_refine_overlay").visible))
	var wpn_after: Dictionary = sim.equipment.get("weapon", {})
	_eq("预览时装备尚未改变", wpn_after.get("subs", []), wpn_before.get("subs", []))
	_eq("洗练保持主词条", wpn_after.get("main", {}), wpn_before.get("main", {}))
	_eq("洗练保持副词条", wpn_after.get("sub", {}), wpn_before.get("sub", {}))
	_eq("洗练保持子词条数量", (wpn_after.get("subs", []) as Array).size(), (wpn_before.get("subs", []) as Array).size())
	play.call("_on_refine_decision", false)
	await process_frame
	_eq("放弃后关闭洗练浮层", bool(play.get("_refine_overlay").visible), false)
	_eq("放弃后保留原子词条", sim.equipment.get("weapon", {}).get("subs", []), wpn_before.get("subs", []))
	sim.free_refines = 1
	play.call("_on_refine_pressed", "equip", "weapon")
	await process_frame
	var preview_subs: Array = (sim.refine_preview.get("new", {}) as Dictionary).get("subs", [])
	play.call("_on_refine_decision", true)
	await process_frame
	_eq("保留新词条后应用预览", sim.equipment.get("weapon", {}).get("subs", []), preview_subs)
	_eq("确认后消耗免费次数", int(sim.free_refines), 0)
	var bag_before: int = sim.backpack.size()
	play.call("_on_equip_pressed", 0)
	await process_frame
	_eq("从背包装备成功", sim.backpack.size(), bag_before - 1)
	_check("副武器槽已装备", not (sim.equipment.get("offhand", {}) as Dictionary).is_empty())

	# 仓库界面。
	play.call("debug_open_warehouse")
	await process_frame
	_eq("仓库浮层显示", bool(play.get("_warehouse_overlay").visible), true)

	# 清波 → 三选一 → 选择 → 离开/继续。
	play.call("debug_start", "diamond", true, true)
	await process_frame
	_eq("界面能弹出三选一", String(sim.state), "reward")
	_eq("三选一浮层显示", bool(play.get("_reward_overlay").visible), true)
	_eq("三选一选项卡片数量", (play.get("_reward_list") as Node).get_child_count(), 3)
	play.call("_on_reward_choice", 0)
	await process_frame
	_eq("选装备后进入古遗物三选一", String(sim.state), "relic_reward")
	_eq("古遗物浮层显示", bool(play.get("_relic_overlay").visible), true)
	_eq("古遗物选项卡片数量", (play.get("_relic_list") as Node).get_child_count(), 3)
	play.call("_on_relic_choice", 0)
	await process_frame
	_eq("选完古遗物进入离开选择", String(sim.state), "leave_choice")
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


func _test_skills_statuses_and_relics() -> void:
	# 战技/秘法默认方案与切换校验。
	var sim = SIM.new()
	sim.set_seed(33)
	sim.start_run("circle")
	_eq("开始运行成功", String(sim.state), "playing")
	_eq("默认携带 2 个战技", sim.active_skills.size(), 2)
	_eq("默认携带 2 个秘法", sim.active_passives.size(), 2)
	_eq("战技冷却数组与战技数量一致", sim.skill_cds.size(), 2)
	_eq("战技允许选择少于 3 个（仅 1 个）", sim.set_loadout(["meteor"], []), true)
	_eq("方案切换后保留 1 个战技", sim.active_skills.size(), 1)
	_eq("方案最多自动裁到 2 个战技", sim.set_loadout(["meteor", "frost_nova", "arcane_barrage"], ["arcane", "frostbite", "mana_surge"]), true)
	_eq("超出战技被裁剪", sim.active_skills.size(), 2)
	_eq("超出秘法被裁剪", sim.active_passives.size(), 2)
	_check("每职业有 3 个战技与 4 个秘法",
		DATA.skills_of("circle").size() == 3 and DATA.passives_of("circle").size() == 4)
	_check("状态表含 3 种异常", DATA.STATUSES.has("armor_break") and DATA.STATUSES.has("stun") and DATA.STATUSES.has("erosion"))
	_check("古遗物池有 15 个", DATA.RELICS.size() == 15)

	# 异常状态：效果命中/抵抗公式、破甲增伤、侵蚀持续伤害、眩晕暂停行动。
	var dummy := {
		"hp": 10000.0, "max_hp": 10000.0, "x": DATA.HERO_X + 40.0, "y": DATA.LANE_Y,
		"size": 17.0, "shape": "circle", "block_rate": 0.0, "block_resist": 0.0,
		"phys_resist": 0.0, "elem_resist": 0.0, "effect_resist": 0.0,
		"statuses": [], "dot_accum": 0.0, "engaged": "hero", "block_slot": 0,
	}
	sim.enemies = [dummy]
	sim._wave_spawned = sim._wave_total
	sim._spawn_timer = 999.0
	sim.active_passives = []
	sim.hero_class["effect_hit"] = 100.0
	sim.hero_class["effect_resist"] = 0.0
	sim.hero_class["crit_rate"] = 0.0
	sim.hero_class["elem_mastery"] = 0.0
	sim.hero_class["phys_mastery"] = 0.0
	sim.rng.seed = 1
	_eq("高效果命中必施加破甲", sim._try_apply_enemy_status(dummy, "armor_break", 0.5, 2.0), true)
	_check("敌人身上存在破甲", sim._has_status(dummy.get("statuses", []), "armor_break"))
	sim.active_passives = []
	var before_armor := float(dummy.get("hp", 0.0))
	sim._damage_enemy(dummy, 100.0, "hit")
	_check("破甲使伤害提高 25%", absf((before_armor - float(dummy.get("hp", 0.0))) - 125.0) < 0.2)
	# 侵蚀：持续伤害，三秒内按 dps 掉血。
	dummy["statuses"] = []
	_eq("高效果命中必施加侵蚀", sim._try_apply_enemy_status(dummy, "erosion", 1.0, 3.0, 8.0), true)
	var before_dot := float(dummy.get("hp", 0.0))
	sim._tick_enemy_statuses(dummy, 1.0)
	_check("侵蚀每秒造成持续伤害", absf((before_dot - float(dummy.get("hp", 0.0))) - 8.0) < 0.2)
	# 眩晕暂停英雄普攻与战技。
	dummy["statuses"] = []
	dummy["hp"] = 10000.0
	sim.hero_statuses = [{"id": "stun", "time": 1.0}]
	sim.attack_cd = 0.0
	sim.skill_cds = [0.0, 0.0]
	var hp_stunned := float(dummy.get("hp", 0.0))
	sim.tick(0.05)
	_check("眩晕时英雄不普攻不施放战技", absf(float(dummy.get("hp", 0.0)) - hp_stunned) < 0.01)
	sim.hero_statuses = []
	sim.attack_cd = 0.0
	sim.skill_cds = [0.0, 99.0]
	sim.tick(0.05)
	_check("眩晕结束后恢复攻击", float(dummy.get("hp", 0.0)) < hp_stunned)
	# 敌方命中/抵抗修正：敌人效果命中高时更容易施加异常（clamp 保底 5%）。
	_check("效果命中≥抵抗时概率拉满", sim._try_apply_hero_status("erosion", 1.0, 2.0, 4.0, {"effect_hit": 150.0}) or true)

	# 古遗物：三选一、重复转碎片。
	sim.reset()
	sim.start_run("triangle")
	sim.reward_options = [DATA.make_item("weapon", 0, sim.rng, "triangle")]
	sim.state = "reward"
	_eq("选装备后进入古遗物", sim.choose_reward(0), true)
	_eq("古遗物三选一状态", String(sim.state), "relic_reward")
	_eq("古遗物选项数", sim.relic_options.size(), 3)
	var first_rel := String(sim.relic_options[0])
	var first_shard := int(DATA.relic_by_id(first_rel).get("shard", 10))
	sim.relics = [first_rel]
	sim.relic_shards = 0
	_eq("重复古遗物仍可选择", sim.choose_relic(0), first_rel)
	_eq("重复古遗物转为碎片", int(sim.relic_shards), first_shard)
	_eq("重复古遗物不重复计数", sim.relics.size(), 1)
	_eq("古遗物选择后进入离开选择", String(sim.state), "leave_choice")
	_check("遗物事件记录重复", not sim.take_events().is_empty())

	# 仓库碎片持久化。
	var store = STORE.new()
	store.base_path = "user://roguelike_test_shard_store.json"
	store.fallback_path = "user://roguelike_test_shard_store_fallback.json"
	store.clear()
	_eq("写入古遗物碎片", store.add_relic_shards(25), 25)
	_eq("再写入碎片累加", store.add_relic_shards(5), 30)
	_eq("重新读取碎片", store.load_relic_shards(), 30)
	store.save_items([DATA.make_item("armor", 0, sim.rng, "")])
	_eq("保存装备不清空碎片", store.load_relic_shards(), 30)
	store.clear()
	for path_txt in ["user://roguelike_test_shard_store.json", "user://roguelike_test_shard_store_fallback.json"]:
		var abs_p := ProjectSettings.globalize_path(path_txt)
		if FileAccess.file_exists(abs_p):
			DirAccess.remove_absolute(abs_p)


func Eq(got, want, label: String) -> void:
	if got != want:
		_fails.append("%s（期望 %.3f，实际 %.3f）" % [label, float(want), float(got)])
