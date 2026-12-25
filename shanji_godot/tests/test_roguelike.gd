extends SceneTree
## 山鸡往事·残卷（肉鸽塔防雏形）：模拟逻辑 + 界面挂载。
## 运行：godot --headless --path . --script res://tests/test_roguelike.gd

const SIM := preload("res://scripts/roguelike/roguelike_sim.gd")
const DATA := preload("res://scripts/roguelike/roguelike_data.gd")

var _fails: Array[String] = []


func _init() -> void:
	await process_frame
	_test_start_and_pieces()
	_test_combat_and_reward()
	_test_defeat_and_victory()
	_test_items()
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
	var st0: Dictionary = sim.stats()
	_eq("近处小兵放置成功", sim.place_piece(0, "soldier"), true)
	var st1: Dictionary = sim.stats()
	_check("近处小兵提高攻击", float(st1.get("atk", 0.0)) > float(st0.get("atk", 0.0)) + 0.01)
	_eq("放置后棋子减少", int(sim.piece_tokens), 1)
	_eq("远处小兵也可以摆放", sim.place_piece(4, "soldier"), true)
	var st1b: Dictionary = sim.stats()
	_check("范围外的小兵不增伤", is_equal_approx(float(st1b.get("atk", 0.0)), float(st1.get("atk", 0.0))))
	_eq("没有棋子时不能继续放", sim.place_piece(2, "horse"), false)
	sim.piece_tokens = 1
	_eq("近处马棋子放置成功", sim.place_piece(1, "horse"), true)
	var st2: Dictionary = sim.stats()
	_check("近处马棋子缩短技能冷却", float(st2.get("skill_cd", 0.0)) < float(st1.get("skill_cd", 0.0)))
	_eq("同一格不能重复放", sim.place_piece(0, "horse"), false)
	# 多路可扩展：道路和格位来自数据层，当前为单路 6 格。
	_eq("预设棋子格数量", DATA.slot_positions().size(), 6)


func _test_combat_and_reward() -> void:
	var sim = SIM.new()
	sim.set_seed(7)
	sim.start_run("triangle")
	sim.tick(0.05)
	_check("开局会刷出小怪", sim.enemies.size() >= 1)
	if sim.enemies.is_empty():
		return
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
	# 清波 → 选装备。
	sim._wave_spawned = sim._wave_total
	sim.enemies.clear()
	var tokens_before := int(sim.piece_tokens)
	sim.tick(0.05)
	_eq("清波进入三选一", String(sim.state), "reward")
	_eq("三选一装备数量", sim.reward_options.size(), 3)
	_eq("清波奖励一枚棋子", int(sim.piece_tokens), tokens_before + 1)
	var chosen: Dictionary = sim.reward_options[0]
	_eq("选择装备成功", sim.choose_reward(0), true)
	_eq("选择后回到战斗", String(sim.state), "playing")
	_eq("进入下一波", int(sim.wave), 2)
	_eq("装备装入对应槽位", sim.equipment[String(chosen.get("slot", ""))], chosen)


func _test_defeat_and_victory() -> void:
	var sim = SIM.new()
	sim.set_seed(11)
	sim.start_run("square")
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
	# 最后一波清空 → 通关。
	sim.start_run("circle")
	sim.wave = DATA.MAX_WAVE
	sim._start_wave()
	sim._wave_spawned = sim._wave_total
	sim.enemies.clear()
	sim.tick(0.05)
	_eq("最后一波清空通关", String(sim.state), "victory")
	# 重开回到选英雄。
	sim.reset()
	_eq("重开回到选英雄", String(sim.state), "select")


func _test_items() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in 60:
		var slot := String(DATA.EQUIP_SLOTS[i % DATA.EQUIP_SLOTS.size()])
		var rarity := DATA.roll_rarity(rng)
		_check("抽到的品质在范围内", rarity >= 0 and rarity < DATA.RARITIES.size())
		var item: Dictionary = DATA.make_item(slot, rarity, rng)
		_eq("装备槽位正确", String(item.get("slot", "")), slot)
		var main: Dictionary = item.get("main", {})
		_check("装备有主词条", not main.is_empty())
		_check("装备主词条是正数", float(main.get("value", 0.0)) > 0.0)
		_check("装备颜色字段存在", String(item.get("color", "")) != "")
		_check("物品展示行不为空", DATA.item_lines(item).size() >= 2)


func _test_ui() -> void:
	var play_script: Script = load("res://scripts/ui/roguelike_play.gd")
	var play = play_script.new()
	root.add_child(play)
	play.size = Vector2(1160, 520)
	await process_frame
	_eq("界面默认显示选英雄浮层", bool(play.get("_class_overlay").visible), true)
	_eq("四个职业按钮", (play.get("_class_buttons") as Array).size(), 4)
	play.call("debug_start", "diamond", true, false)
	await process_frame
	var sim = play.get("sim")
	_eq("界面开始战斗", String(sim.state), "playing")
	_eq("界面演示棋子已摆放", String(sim.pieces[0]), "soldier")
	play.call("debug_start", "diamond", true, true)
	await process_frame
	_eq("界面能弹出三选一", String(sim.state), "reward")
	_eq("三选一浮层显示", bool(play.get("_reward_overlay").visible), true)
	_eq("三选一选项卡片数量", (play.get("_reward_list") as Node).get_child_count(), 3)
	play.queue_free()
	await process_frame
