extends SceneTree
## 单机对局回放：ReplayStore 存取/清理 + ReplayViewer 打开与步进。
## 运行：godot --headless --path . --script res://tests/test_ui_replay.gd

const CARD_DATA := preload("res://scripts/core/card_data.gd")

var _fails: Array[String] = []


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS: ", label)
	else:
		print("FAIL: ", label)
		_fails.append(label)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	_test_store()
	_test_store_fallback()
	_test_profile_roles()
	await _test_viewer()
	print("\n==== ui replay: %d failures ====" % _fails.size())
	quit(0 if _fails.is_empty() else 1)


func _fake_replay(tag: String = "测试局") -> Dictionary:
	var deck: Array = CARD_DATA.create_deck()
	var card = deck[0] if not deck.is_empty() else {}
	var p0 := {
		"player_id": "p0", "name": "测试玩家", "hero_name": "刘备", "role": "主公",
		"hp": 4, "max_hp": 4, "hand_count": 1, "is_alive": true, "is_dying": false,
		"no_draw": false, "no_skills": false, "judge_area": [], "hand_cards": [card],
	}
	var p1 := {
		"player_id": "p1", "name": "机器人1", "hero_name": "孙权", "role": "反贼",
		"hp": 4, "max_hp": 4, "hand_count": 0, "is_alive": true, "is_dying": false,
		"no_draw": false, "no_skills": false, "judge_area": [], "hand_cards": [],
	}
	var s0 := {
		"phase": 1, "phase_name": "PLAYING", "turn_phase": 2, "turn_phase_name": "PLAY",
		"turn_number": 1, "current_player_id": "p0", "seat_order": ["p0", "p1"],
		"players": [p0.duplicate(true), p1.duplicate(true)], "log_index": 1,
		"winner_team": "", "winner_id": "",
	}
	var s1 := s0.duplicate(true)
	s1["turn_number"] = 2
	s1["current_player_id"] = "p1"
	s1["log_index"] = 2
	(s1["players"] as Array)[0]["hp"] = 3
	return {
		"version": 1, "mode": "identity", "mode_label": "身份局", "hero": "刘备",
		"player_name": "测试玩家", "role": "主公", "won": true, "turns": 2,
		"time": "2026-12-24 12:00:00",
		"viewer": "p0", "states": [s0, s1], "log": ["开局", tag],
	}


func _test_store() -> void:
	var store := root.get_node("ReplayStore")
	var settings := root.get_node("Settings")
	var old_dir: String = String(store.get("base_dir"))
	var old_keep: int = int(settings.get("replay_keep"))
	store.set("base_dir", "user://_replay_test")
	store.call("clear_all")
	settings.call("set_replay_keep", 3)

	var id1 := String(store.call("save_replay", _fake_replay("第一局")))
	var id2 := String(store.call("save_replay", _fake_replay("第二局")))
	var list: Array = store.call("list_replays")
	check(id1 != "" and id2 != "" and id1 != id2, "保存回放得到 id")
	check(list.size() == 2, "列表能列出两局回放")
	if list.size() == 2:
		check(String(list[0].get("id", "")) == id2, "最新一局排在最前")
		check(String(list[0].get("hero", "")) == "刘备", "列表带武将信息")
		check(int(list[0].get("steps", 0)) == 2, "列表带步数")
	var loaded: Dictionary = store.call("load_replay", id2)
	check(String(loaded.get("player_name", "")) == "测试玩家", "读取回放内容")
	check((loaded.get("states", []) as Array).size() == 2, "回放里带两步快照")

	## 保留局数改成 1：保存新局时淘汰旧文件
	settings.call("set_replay_keep", 1)
	list = store.call("list_replays")
	check(list.size() == 1, "把保留局数改小后立刻裁剪")
	check(String(list[0].get("id", "")) == id2, "裁剪后留下最新一局")
	check((store.call("load_replay", id1) as Dictionary).is_empty(), "被裁剪的旧回放读不到")

	## 删除与清空
	var id3 := String(store.call("save_replay", _fake_replay("第三局")))
	settings.call("set_replay_keep", 3)
	store.call("delete_replay", id3)
	check((store.call("load_replay", id3) as Dictionary).is_empty(), "删除回放后读不到")
	store.call("clear_all")
	check((store.call("list_replays") as Array).is_empty(), "清空后列表为空")

	settings.call("set_replay_keep", old_keep)
	store.set("base_dir", old_dir)
	store.call("clear_all")


func _test_store_fallback() -> void:
	## user:// 不可写（受控文件夹等）时，回放要退到 exe 同目录的兜底目录。
	var store := root.get_node("ReplayStore")
	var settings := root.get_node("Settings")
	var old_dir: String = String(store.get("base_dir"))
	var old_fb: String = String(store.get("fallback_base_dir"))
	var old_keep: int = int(settings.get("replay_keep"))
	var blocker := "user://_replay_blocker"
	var blocker_abs := ProjectSettings.globalize_path(blocker)
	if FileAccess.file_exists(blocker_abs):
		DirAccess.remove_absolute(blocker_abs)
	var bf := FileAccess.open(blocker, FileAccess.WRITE)
	bf.store_string("blocker")
	bf.close()
	store.set("base_dir", blocker + "/sub")
	store.set("fallback_base_dir", "user://_replay_fallback")
	store.call("clear_all")
	settings.call("set_replay_keep", 3)

	var id := String(store.call("save_replay", _fake_replay("回退")))
	check(id != "", "user:// 不可写时能回退保存回放")
	var listed := store.call("list_replays") as Array
	check(listed.size() == 1, "回退目录里的回放能列出来")
	if listed.size() == 1:
		check(String(listed[0].get("id", "")) == id, "回退目录列表带回放 id")
		var loaded := store.call("load_replay", id) as Dictionary
		check(String(loaded.get("player_name", "")) == "测试玩家", "回退目录里的回放能读回")
	store.call("delete_replay", id)
	check((store.call("list_replays") as Array).is_empty(), "回退目录里的回放能删除")
	store.set("base_dir", old_dir)
	store.set("fallback_base_dir", old_fb)
	settings.call("set_replay_keep", old_keep)
	if FileAccess.file_exists(blocker_abs):
		DirAccess.remove_absolute(blocker_abs)


func _test_profile_roles() -> void:
	var profile := root.get_node("Profile")
	var old_modes: Dictionary = (profile.get("_modes") as Dictionary).duplicate(true)
	var before: Dictionary = profile.call("mode_data", "identity")
	var before_win := int((before.get("wins_by_role", {}) as Dictionary).get("主公", 0))
	var before_lose := int((before.get("losses_by_role", {}) as Dictionary).get("主公", 0))
	profile.call("record_single_game", "identity", true, "主公", 2, 1)
	profile.call("record_single_game", "identity", false, "主公", 1, 0)
	var after: Dictionary = profile.call("mode_data", "identity")
	check(int((after.get("wins_by_role", {}) as Dictionary).get("主公", 0)) == before_win + 1,
			"身份胜场按主公累计")
	check(int((after.get("losses_by_role", {}) as Dictionary).get("主公", 0)) == before_lose + 1,
			"身份负场按主公累计")
	var totals: Dictionary = profile.call("totals")
	check((totals.get("losses_by_role", {}) as Dictionary).has("主公"),
			"身份胜负合计里有主公")
	profile.set("_modes", old_modes)
	profile.call("save_profile")


func _test_viewer() -> void:
	var viewer_script = load("res://scripts/ui/replay_viewer.gd")
	var host := Control.new()
	host.size = Vector2(1280, 720)
	root.add_child(host)
	var viewer = viewer_script.new()
	viewer.setup(host, _fake_replay())
	await process_frame
	await process_frame
	check(viewer.get_parent() == host, "回放查看器挂到宿主上")
	check(viewer.find_child("ReplayNext", true, false) != null, "回放查看器有下一步按钮")
	check(viewer.find_child("ReplayPrev", true, false) != null, "回放查看器有上一步按钮")
	check(viewer.find_child("ReplayClose", true, false) != null, "回放查看器有关闭按钮")
	check(int(viewer.get("_step")) == 0, "回放默认从第 1 步开始")
	var orbs := viewer.find_child("HpOrbs", true, false) as Control
	check(orbs != null and orbs.call("_icon_at", 3) == load("res://assets/ui/hp/eight_ball.png"),
			"回放首帧第四点体力显示黑八")
	var meta_lbl := viewer.get("_meta_label") as Label
	check(meta_lbl != null and meta_lbl.text.contains("身份 凤凰"), "回放查看器显示本局身份")
	viewer.call("_set_step", 1)
	await process_frame
	orbs = viewer.find_child("HpOrbs", true, false) as Control
	check(orbs != null and orbs.call("_icon_at", 3) == null and orbs.call("_icon_at", 2) != null,
			"回放扣血从右侧变成空圈")
	if orbs != null:
		var order := ["basketball", "paddle", "volleyball", "eight_ball"]
		orbs.call("setup", 8, 8)
		for i in 8:
			check(orbs.call("_icon_at", i) == load("res://assets/ui/hp/%s.png" % order[i % 4]),
					"第 %d 点体力按四张图循环" % (i + 1))
		check(orbs.custom_minimum_size == Vector2(114, 15), "保留原体力行尺寸")
		orbs.call("setup", 0, 8, true)
		check(orbs.call("_icon_at", 0) == null, "阵亡时没有实心图标")
	check(int(viewer.get("_step")) == 1, "下一步切到第 2 步")
	viewer.call("_set_step", 0)
	viewer.call("_close")
	await process_frame
	check(not is_instance_valid(viewer), "关闭后回放查看器销毁")
	host.queue_free()
	await process_frame
