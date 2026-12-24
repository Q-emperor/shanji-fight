extends SceneTree
## 牌桌选项与单机回放自检：
## 新手提示开关 → 牌桌提示条显隐与文案；隐藏日志开关 → 日志面板与把手；
## 单机终局 → ReplayStore 自动落盘一局，改 replay_keep → 立即裁剪旧回放。

const TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const HUMAN := "local_player"
const TEST_BOT_HEROES := ["张飞", "赵云", "关羽", "陆逊"]

var _fails: Array[String] = []


func _eq(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])


func _init() -> void:
	await process_frame
	var settings: Node = root.get_node_or_null("Settings")
	var store: Node = root.get_node_or_null("ReplayStore")
	if settings == null or store == null:
		print("==== ui table options: 1 failure (Settings/ReplayStore 缺失) ====")
		quit(1)
		return
	var old_novice := bool(settings.get("novice_mode"))
	var old_hide := bool(settings.get("hide_log"))
	var old_keep := int(settings.get("replay_keep"))
	var old_base := String(store.get("base_dir"))
	store.set("base_dir", "user://_replay_table_options_test")
	store.call("clear_all")

	var table := _make_table()
	if table == null:
		print("==== ui table options: 1 failure (场景无法实例化) ====")
		quit(1)
		return

	## 1) 新手提示开关
	settings.call("set_novice_mode", true)
	table.call("_refresh")
	var hint := table.get("_novice_hint") as Label
	if hint == null:
		_fails.append("拿不到新手提示 Label")
	else:
		_eq("新手提示打开后可见", hint.visible, true)
		if not hint.text.begins_with("新手提示："):
			_fails.append("新手提示文案缺少前缀：%s" % hint.text)
	settings.call("set_novice_mode", false)
	table.call("_refresh")
	if hint != null:
		_eq("新手提示关闭后隐藏", hint.visible, false)

	## 2) 隐藏日志开关
	var handle := table.get("_log_handle") as Button
	var panel := table.get("_log_panel") as Control
	var log_open := bool(table.get("_log_open"))
	settings.call("set_hide_log", true)
	if handle != null:
		_eq("隐藏日志后把手不可见", handle.visible, false)
	if panel != null:
		_eq("隐藏日志后面板不可见", panel.visible, false)
	settings.call("set_hide_log", false)
	if handle != null:
		_eq("恢复日志后把手可见", handle.visible, true)
	if panel != null:
		_eq("恢复日志后面板跟随 _log_open", panel.visible, log_open)

	## 3) 单机回放：开局已有快照，终局自动写入 ReplayStore
	var states := table.get("_replay_states") as Array
	if states == null or states.is_empty():
		_fails.append("开局后没有录到任何回放快照")
	var eng := table.get("engine") as GameEngine
	eng.phase = GameEngine.GamePhase.FINISHED
	eng.winner_team = "主忠胜"
	eng.winner_id = HUMAN
	table.call("_record_replay_step", {})
	var listed := store.call("list_replays") as Array
	_eq("终局后回放列表数量", listed.size(), 1)
	if listed.size() == 1:
		var meta: Dictionary = listed[0]
		_eq("回放模式", String(meta.get("mode", "")), "identity")
		_eq("回放武将", String(meta.get("hero", "")), "关羽")
		var replay := store.call("load_replay", String(meta.get("id", ""))) as Dictionary
		if replay.is_empty():
			_fails.append("回放文件读不回来")
		else:
			var rp_states := replay.get("states", []) as Array
			if rp_states.size() < 2:
				_fails.append("回放快照太少：%d" % rp_states.size())
			if (replay.get("log", []) as Array).is_empty():
				_fails.append("回放没有保存日志")

	## 4) 设置改小保留局数：立即裁剪（只接受允许档位 1/3/5/10/20）
	settings.call("set_replay_keep", 3)
	store.call("save_replay", {"mode": "identity", "hero": "张飞", "player_name": "测试", "won": false, "turns": 1, "states": [], "log": []})
	store.call("save_replay", {"mode": "identity", "hero": "赵云", "player_name": "测试", "won": true, "turns": 2, "states": [], "log": []})
	_eq("保留 3 局时列表数量", (store.call("list_replays") as Array).size(), 3)
	settings.call("set_replay_keep", 1)
	_eq("改小保留局数后立即裁剪", (store.call("list_replays") as Array).size(), 1)

	table.queue_free()
	store.call("clear_all")
	store.set("base_dir", old_base)
	settings.call("set_novice_mode", old_novice)
	settings.call("set_hide_log", old_hide)
	settings.call("set_replay_keep", old_keep)

	print("==== ui table options: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


func _make_table() -> Control:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		_fails.append("无法加载 %s" % TABLE_SCENE)
		return null
	var node := packed.instantiate()
	node.call("setup_single_player", "测试谦", "关羽", 4, "identity", "normal", TEST_BOT_HEROES)
	root.add_child(node)
	return node
