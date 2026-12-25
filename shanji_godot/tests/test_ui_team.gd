extends SceneTree
## 2V2 桌面接线自检：模式开局 → 队色标识 → 不能打队友 → 主公阵亡终局 → 结算文案。
##
## 引擎侧的分队/胜负规则由 test_team.gd 覆盖，这里只验证 UI。
## 明牌与谜底两档各跑一遍：桌面上「对面是主公还是忠臣」到底看不看得见，
## 正是这两档唯一的产品差别，所以身份色块和顶栏标记要分开断。
##
## 运行：godot --headless --path . --script res://tests/test_ui_team.gd

const TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const HUMAN := "local_player"

var _fails: Array[String] = []


func _init() -> void:
	await process_frame
	for mode in ["team_open", "team_hidden"]:
		var key := String(mode)
		var table := _make_table("测试谦", "刘备", 3, key)
		if table == null:
			print("==== ui team: 1 failure (场景无法实例化) ====")
			quit(1)
			return

		_check_setup(table, key)
		_check_badges(table, key)
		_check_roles_masked(table, key)
		await _check_layout(table)
		_check_teammate_untargetable(table)
		_check_last_stand_music(table, key)
		await _check_full_game(table)
		table.queue_free()
		await process_frame

	print("==== ui team: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


func _make_table(pname: String, hero: String, bot_count: int, mode: String) -> Control:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		_fails.append("无法加载 %s" % TABLE_SCENE)
		return null
	var node := packed.instantiate()
	node.call("setup_single_player", pname, hero, bot_count, mode)
	root.add_child(node)
	return node


func _engine(table: Control) -> GameEngine:
	return table.get("engine") as GameEngine


func _eq(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])


func _mode_label(mode: String) -> String:
	return "明牌" if mode == "team_open" else "谜底"


## 开局：4 个座位、洗过的座位仍隔位分队、每队一名主公。
## 主公的体力上限按档位分岔：明牌 +1，谜底没有加成——一亮加成就等于把主公写在血珠上。
func _check_setup(table: Control, mode: String) -> void:
	var tag := _mode_label(mode)
	var eng := _engine(table)
	_eq("座位数", eng.seat_order.size(), 4)
	_eq("进入 2V2", eng.team_mode, true)
	_eq("%s 档位标记" % tag, eng.team_open, mode == "team_open")
	_eq("不是大乱斗", eng.brawl_mode, false)
	for i in eng.seat_order.size():
		_eq("座位 %d 的队号" % i, int(eng.teams[eng.seat_order[i]]), i % 2)
	var lords := 0
	for pid in eng.seat_order:
		if int(eng.get_player(str(pid)).role) == GameEngine.Role.LORD:
			lords += 1
	_eq("每队各一主", lords, 2)
	for team in eng.team_lords.keys():
		var lord := eng.get_player(str(eng.team_lords[team]))
		var base := int(HeroData.get_hero(lord.hero_name).get("max_hp", 4))
		## 随机到神·林慕远当主公时，开局技【卷死各位】会再扣 1 点上限。
		var lin_cut := 1 if lord.hero_name == "神·林慕远" else 0
		_eq("%s 主公体力上限" % tag, lord.max_hp,
				(base + 1 if mode == "team_open" else base) - lin_cut)
	if mode == "team_open":
		var roles: Array[int] = []
		for i in eng.seat_order.size():
			roles.append(int(eng.get_player(str(eng.seat_order[i])).role))
		_eq("明牌两家主公先动", roles[0] == GameEngine.Role.LORD and roles[1] == GameEngine.Role.LORD, true)
		_eq("明牌忠臣垫后", roles[2] == GameEngine.Role.LOYALIST and roles[3] == GameEngine.Role.LOYALIST, true)


## 队色块 + 顶部模式标记 + 身份牌：明牌四家全亮，谜底只亮自己和队友。
## 色块上只放一个字、全称进 tooltip，所以这里比的是色块本身，不是整行文字。
func _check_badges(table: Control, mode: String) -> void:
	var tag := _mode_label(mode)
	var eng := _engine(table)
	table.call("_refresh")
	_eq("顶栏标了 2V2", _turn_label_text(table).contains("[2V2 %s]" % tag), true)

	var my_team := int(eng.teams[HUMAN])
	var rows: Dictionary = table.get("_player_rows")
	for pid in eng.seat_order:
		var key := str(pid)
		var row := rows[key] as Node
		var team_name := String(GameEngine.TEAM_NAMES[int(eng.teams[key])])
		_eq("%s 队色块" % key, _chip_text(row, "TeamChip"), team_name.substr(0, 1))
		_eq("%s 队色块提示" % key, _chip_tooltip(row, "TeamChip"), team_name)
		var role_name := String(GameEngine.ROLE_NAMES.get(int(eng.get_player(key).role), ""))
		if role_name == "":
			_fails.append("%s 身份缺失：%s" % [key, str(eng.get_player(key).role)])
			continue
		var secret := mode != "team_open" and int(eng.teams[key]) != my_team
		if secret:
			## 对面那两位：桌面上只看得见「这里藏着东西」，看不见藏着的是什么。
			_eq("%s 对面身份打码" % key, _chip_text(row, "RoleChip"), "?")
			_eq("%s 打码提示" % key, _chip_tooltip(row, "RoleChip"),
					"身份未公开，阵亡时才会翻开")
			continue
		_eq("%s 身份牌" % key, _chip_text(row, "RoleChip"), role_name.substr(0, 1))
		_eq("%s 身份牌提示" % key, _chip_tooltip(row, "RoleChip"), "身份：" + role_name)


## 桌上的问号来自引擎那份按座位定制的视图，这里直接查视图本身。
## 明牌档四家全亮、队主公表两条都给；谜底档对面一律 "??"、队主公表只留自己那一行。
## 全量视图（for_player_id 传空，机器人与调试用）两档都必须还是明牌，
## 不然 bot 在 2V2 里连该集火谁都不知道了。
func _check_roles_masked(table: Control, mode: String) -> void:
	var tag := _mode_label(mode)
	var eng := _engine(table)
	var my_team := int(eng.teams[HUMAN])
	var mate := ""
	var foe := ""
	for pid in eng.seat_order:
		var key := str(pid)
		if key == HUMAN:
			continue
		if int(eng.teams[key]) == my_team:
			mate = key
		elif foe == "":
			foe = key
	if mate == "" or foe == "":
		_fails.append("凑不齐队友与对面座位，身份屏蔽检查在空转")
		return

	var roles := {}
	for info in (eng.get_game_state(HUMAN)["players"] as Array):
		var d := info as Dictionary
		roles[str(d["player_id"])] = String(d["role"])
	_eq("本人身份不藏", roles[HUMAN],
			String(GameEngine.ROLE_NAMES.get(int(eng.get_player(HUMAN).role), "")))
	_eq("队友身份翻开", roles[mate] != "??", true)
	var want_foe := "??" if mode != "team_open" else \
			String(GameEngine.ROLE_NAMES.get(int(eng.get_player(foe).role), ""))
	_eq("%s：对面身份%s" % [tag, "按住" if mode != "team_open" else "摊开"],
			roles[foe], want_foe)

	var lords: Dictionary = eng.get_game_state(HUMAN)["team_lords"]
	var want_lords := 2 if mode == "team_open" else 1
	_eq("%s：逐人包里的队主公记录条数" % tag, lords.size(), want_lords)
	_eq("留下的那条是本队的", str(lords.get(my_team, "")), str(eng.team_lords[my_team]))

	var open_roles: Array = eng.get_game_state("")["players"]
	for info in open_roles:
		var d := info as Dictionary
		_eq("%s 在全量视图里仍是明牌" % str(d["player_id"]), String(d["role"]) != "??", true)
	_eq("全量视图带着两队的主公表",
			(eng.get_game_state("")["team_lords"] as Dictionary).size(), 2)


func _chip_text(row: Node, tag: String) -> String:
	var chip := _find_named(row, tag) as PanelContainer
	if chip == null:
		return "<缺色块>"
	for child in chip.get_children():
		if child is Label:
			return (child as Label).text
	return "<色块无文字>"


func _chip_tooltip(row: Node, tag: String) -> String:
	var chip := _find_named(row, tag) as PanelContainer
	if chip == null:
		return "<缺色块>"
	return String(chip.tooltip_text)


func _turn_label_text(table: Control) -> String:
	var lbl := table.get("_turn_label") as Label
	return lbl.text if lbl != null else ""


## 色块钉在名字前面，最容易出的状况是把标题挤到换行、连带把座位行撑高。
## 玩家栏是定高的，所以这里量一次真实布局，别等肉眼去发现。
## 名册默认收起（界面整洁化之后），量行宽前先展开，否则行宽只有 1px。
func _open_roster(table: Control) -> void:
	var scroll := table.get("_roster_scroll") as Control
	if scroll != null and not scroll.visible:
		table.call("_toggle_roster")
	for _i in 3:
		await process_frame


func _check_layout(table: Control) -> void:
	await _open_roster(table)
	for _i in 4:
		await process_frame
	var rows: Dictionary = table.get("_player_rows")
	var list := rows["list"] as VBoxContainer
	if list == null:
		_fails.append("没有座位列表，量不了布局")
		return
	var panel := (list.get_parent().get_parent() as Node).get_parent() as Control
	if panel != null and panel.size.x > 0:
		var need := list.get_combined_minimum_size()
		if need.x > panel.size.x + 1:
			_fails.append("座位列表宽 %.1f 超出玩家栏宽 %.1f" % [need.x, panel.size.x])

	## 色块齐不齐：4 个队色块 + 4 张身份牌，一个都不能少。
	var team_chips := 0
	for key in rows.keys():
		if str(key) == "list":
			continue
		var row := rows[str(key)] as Control
		if _find_named(row, "TeamChip") != null:
			team_chips += 1
		if _find_named(row, "RoleChip") == null:
			_fails.append("%s 没有身份牌色块" % str(key))
	_eq("队色块数量", team_chips, 4)

	for key in rows.keys():
		if str(key) == "list":
			continue
		var row := rows[str(key)] as Control
		var title_row := _find_named(row, "TitleRow")
		if title_row == null:
			_fails.append("%s 没有标题行" % str(key))
			continue
		var name_lbl: Label = null
		for child in title_row.get_children():
			if child is Label:
				name_lbl = child as Label
		if name_lbl == null:
			_fails.append("%s 标题行里没有名字标签" % str(key))
		elif name_lbl.get_line_count() > 1:
			_fails.append("%s 的名字被色块挤到换行（%d 行 / %.1f px）：%s" % [
					str(key), name_lbl.get_line_count(), name_lbl.size.x, name_lbl.text])


func _find_named(node: Node, target: String) -> Node:
	if node == null:
		return null
	for child in node.get_children():
		if String(child.name) == target:
			return child
		var found := _find_named(child, target)
		if found != null:
			return found
	return null


## 选中【肘】点队友：应当被挡下，牌还留在手里、选中态不丢。
func _check_teammate_untargetable(table: Control) -> void:
	var eng := _engine(table)
	var mate := ""
	for pid in eng.seat_order:
		if str(pid) != HUMAN and int(eng.teams[str(pid)]) == int(eng.teams[HUMAN]):
			mate = str(pid)
	var foe := ""
	for pid in eng.seat_order:
		if int(eng.teams[str(pid)]) != int(eng.teams[HUMAN]):
			foe = str(pid)
	_eq("找到队友", mate != "", true)
	_eq("找到对手", foe != "", true)

	eng.current_player_id = HUMAN
	eng.turn_phase = GameEngine.TurnPhase.PLAY
	eng.pending_action = {"type": "await_play", "player": HUMAN}
	var my := eng.get_player(HUMAN)
	my.attack_used = 0
	my.hand_cards = [{"card_id": 930, "suit": CardData.Suit.SPADES, "number": 7,
			"card_type": CardData.CardType.BASIC, "kind": CardData.BasicKind.ATTACK,
			"name": "肘", "attack_range": 0}]
	table.call("_refresh")

	## 目标合法性不能把队友算进去
	table.set("selected_card_id", 930)
	var targets: Array = table.call("_legal_attack_targets", my.hand_cards[0], my)
	if targets.has(mate):
		_fails.append("队友 %s 出现在【肘】的合法目标里：%s" % [mate, str(targets)])
	table.call("_clear_aim")

	## 真的点下去：应当被拦下，手牌一张不少
	var before := my.hand_cards.size()
	table.set("selected_card_id", 930)
	table.set("targeting_mode", true)
	table.call("_on_player_row_clicked", _click_event(), mate)
	_eq("点队友后手牌未减少", my.hand_cards.size(), before)
	_eq("点队友后仍是选中态", int(table.get("selected_card_id")), 930)
	table.call("_clear_aim")


func _click_event() -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	return ev


## 桌面接线：任何一条阵营线被打到只剩一个活人，全桌一起换绝境歌；队友回到桌上就换回战斗曲。
## 「谁算绝境」的口径由引擎判（test_team.gd 盯着），这里只验布尔值送到桌面之后曲子跟不跟。
func _check_last_stand_music(table: Control, mode: String) -> void:
	var tag := _mode_label(mode)
	var music := root.get_node_or_null("Music")
	if music == null:
		_fails.append("Music autoload 没起来，绝境曲接线没测到")
		return
	var eng := _engine(table)
	var mate := ""
	for pid in eng.seat_order:
		if str(pid) != HUMAN and int(eng.teams[str(pid)]) == int(eng.teams[HUMAN]):
			mate = str(pid)
	_eq("%s：找到队友座位" % tag, mate != "", true)

	table.call("_refresh")
	_eq("%s：满编时还是战斗曲" % tag, String(music.call("current")), "battle")

	## 直接把队友按住（不走死亡结算链，那套由 test_team.gd 覆盖）：
	## 引擎当场判成绝境，桌面下一次刷新就该换曲子。
	var mate_state := eng.get_player(mate)
	mate_state.is_alive = false
	table.call("_refresh")
	## 2V2 队友阵亡、对面两人都活着：此时该放的是翻盘曲 underground。
	_eq("%s：只剩自己一个时换成翻盘歌" % tag, String(music.call("current")), "underground")
	_eq("%s：全桌绝境送到了桌面" % tag,
			bool(eng.get_game_state(HUMAN).get("last_stand", false)), true)

	mate_state.is_alive = true
	table.call("_refresh")
	_eq("%s：队友回到桌上就换回战斗曲" % tag, String(music.call("current")), "battle")


## 真人只负责结束回合，其余交给机器人，一路打到某队主公阵亡。
func _check_full_game(table: Control) -> void:
	var eng := _engine(table)
	var guard := 0
	while eng.phase == GameEngine.GamePhase.PLAYING and guard < 8000:
		guard += 1
		if eng.is_judging():
			# 全局加速测试也走正式的判定结束路径。
			eng.advance_judge(GameEngine.JUDGE_TOTAL_SEC)
			continue
		if eng._blocking_pending() and bool(table.call("_pending_waits_for_me", eng.pending_action)):
			_auto_answer(table, eng)
		elif eng.current_player_id == HUMAN and not eng._blocking_pending():
			match eng.turn_phase:
				GameEngine.TurnPhase.PLAY:
					table.call("_on_end_turn")
				GameEngine.TurnPhase.DISCARD:
					var my := eng.get_player(HUMAN)
					if my.hand_cards.size() > my.hand_limit():
						var cid := int(my.hand_cards[my.hand_limit()].get("card_id", -1))
						eng.discard_to_limit(HUMAN, [cid])
		else:
			var bots = table.get("bots")
			if bots == null:
				_fails.append("机器人 AI 未加载")
				break
			bots.call("settle")
		if guard % 50 == 0:
			await process_frame

	_eq("对局在步数上限内结束", eng.phase == GameEngine.GamePhase.FINISHED, true)
	if eng.phase != GameEngine.GamePhase.FINISHED:
		return

	_eq("获胜方是某一队", GameEngine.TEAM_NAMES.has(eng.winner_team), true)
	var dead_lord := ""
	for team in eng.team_lords.keys():
		var lord := eng.get_player(str(eng.team_lords[team]))
		if not lord.is_alive:
			dead_lord = lord.player_id
	_eq("终局是因为某队主公阵亡", dead_lord != "", true)

	await process_frame
	var panel: Node = table.get("_victory_panel")
	if panel == null:
		_fails.append("终局后没有生成结算面板")
		return
	var text := _all_text(panel)
	if not text.contains(eng.winner_team):
		_fails.append("结算面板没写获胜队伍 %s：%s" % [eng.winner_team, text])
	var expected := eng.winner_team == String(GameEngine.TEAM_NAMES[int(eng.teams[HUMAN])])
	_eq("结算胜负与本人队伍一致", bool(table.call("_i_won", eng.get_game_state(HUMAN))), expected)


## 代为点击最保守的响应，让对局能继续推进。
func _auto_answer(table: Control, eng: GameEngine) -> void:
	var pa: Dictionary = eng.pending_action
	match str(pa.get("type", "")):
		"await_dodge":
			eng.respond_dodge(HUMAN, -1)
		"await_duel":
			eng.respond_duel(HUMAN, -1)
		"await_aoe":
			eng.respond_aoe(HUMAN, -1)
		"await_nullify":
			eng.respond_nullify(HUMAN, false, -1)
		"await_peach":
			eng.respond_peach(HUMAN, false, -1)
		"await_borrow_sword":
			eng.respond_borrow_sword(HUMAN, -1)
		"await_pick_card":
			eng.respond_pick_card(HUMAN, -1)
		"await_harvest":
			var pool: Array = pa.get("pool", [])
			var want := -1
			if not pool.is_empty():
				var first: Dictionary = pool[0]
				want = int(first.get("card_id", -1))
			eng.respond_harvest(HUMAN, want)
		_:
			eng.pending_action = {}
	table.call("_refresh")


func _all_text(node: Node) -> String:
	var out := ""
	for c in node.get_children():
		if c is Label:
			out += (c as Label).text + "|"
		elif c is RichTextLabel:
			out += (c as RichTextLabel).get_parsed_text() + "|"
		else:
			out += _all_text(c)
	return out
