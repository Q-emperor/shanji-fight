extends SceneTree
## 2V2 团队赛引擎测试：分队、双主公、座位距离、主公阵亡即终局、机器人浸泡。
##
## 2V2 有两档，规矩差在「主公亮不亮」上，所以每个用例都跑两遍：
## 明牌（open=true）四家身份全翻、主公体力上限 +1、两家主公先动；
## 谜底（open=false）只对自己和队友翻开身份、主公没有加成、座位洗随机。
## 运行：godot --headless --path . --script res://tests/test_team.gd

const ENGINE := preload("res://scripts/core/game_engine.gd")
const BOT := preload("res://scripts/core/bot_ai.gd")

const GAMES := 12
const STEP_CAP := 2000

var _fails: Array[String] = []


func check(cond: bool, label: String) -> void:
	if cond:
		print("PASS: ", label)
	else:
		print("FAIL: ", label)
		_fails.append(label)


func _init() -> void:
	for open in [true, false]:
		var tag := "明牌" if open else "谜底"
		test_team_setup(open, tag)
		test_lin_lord_opening(open, tag)
		test_seat_distance_and_foes(open, tag)
		test_lord_death_ends_game(open, tag)
		test_loyalist_death_continues(open, tag)
		test_team_full_side_never_last(open, tag)
		test_state_exposes_teams(open, tag)
	test_open_locks_lord_order()
	test_bot_soak()
	print("\n==== 2v2: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


# ------------------------------------------------------------------ 工具

func test_lin_lord_opening(open: bool, tag: String) -> void:
	# 点名相同武将，让两名随机主公分别发动和放弃，不依赖抽将或分队结果。
	var eng: GameEngine = ENGINE.new()
	var choices := {}
	for i in 4:
		var pid := "p%d" % i
		eng.add_player(pid, pid)
		choices[pid] = "神·林慕远"
	if not eng.start_game(choices, false, {}, true, open):
		check(false, tag + " 神·林慕远开局失败")
		return
	var lords := 0
	for i in 4:
		var pa := eng.pending_action
		if pa.get("skill") != "卷死各位":
			check(false, tag + " 缺少开局询问")
			return
		var pid := str(pa.player)
		var player := ps(eng, pid)
		var lord := player.role == GameEngine.Role.LORD
		var accept := lord and lords == 0
		var initial := 5 if lord and open else 4
		check(player.max_hp == initial, tag + " 询问前不预扣体力上限")
		var result := eng.use_skill(pid, "响应技能", {"skill":"卷死各位", "accept":accept})
		check(result.success, tag + " 响应卷死各位")
		if lord:
			lords += 1
			check(player.max_hp == initial - int(accept),
					tag + (" 主公发动后上限减一" if accept else " 主公放弃后上限不变"))
	check(lords == 2, tag + " 两位主公均已响应")


func team_engine(open: bool) -> GameEngine:
	## 一桌武将不能重复，按座位各取一张安静武将：没有回合开始触发的技能，
	## 队伍测试不受武将技干扰。
	var eng: GameEngine = ENGINE.new()
	for i in 4:
		eng.add_player("p%d" % i, "玩家%d" % i)
	var choices := {}
	var pool := ["张飞", "刘备", "孙权", "甘宁"]
	for i in 4:
		choices["p%d" % i] = pool[i]
	var label := "明牌" if open else "谜底"
	check(eng.start_game(choices, false, {}, true, open), "start_game 2v2 %s" % label)
	return eng


func ps(eng: GameEngine, pid: String) -> GameEngine.PlayerState:
	return eng.players[pid] as GameEngine.PlayerState


func seat_pid(eng: GameEngine, i: int) -> String:
	return str(eng.seat_order[i])


func refuse_peach(eng: GameEngine) -> void:
	var i := 0
	while eng._pending_type() == "await_peach" and i < 80:
		i += 1
		var q: Array = eng.pending_action.get("ask_queue", [])
		if q.is_empty():
			break
		eng.respond_peach(str(q[0]), false)


func lords_of(eng: GameEngine) -> Array[String]:
	var out: Array[String] = []
	for pid in eng.seat_order:
		if ps(eng, str(pid)).role == ENGINE.Role.LORD:
			out.append(str(pid))
	return out


# ------------------------------------------------------------------ 用例

func test_team_setup(open: bool, tag: String) -> void:
	var eng := team_engine(open)
	check(eng.team_mode and not eng.brawl_mode, "%s：2V2 不开大乱斗" % tag)
	check(eng.team_open == open, "%s：档位标记 team_open=%s" % [tag, str(open)])
	## 分队看的是洗过的座位顺序，不是玩家编号：谜底档 p0/p2 未必同队。
	for i in eng.seat_order.size():
		check(int(eng.teams[seat_pid(eng, i)]) == i % 2,
				"%s：座位 %d 的队号是 %d" % [tag, i, i % 2])
	var lords := lords_of(eng)
	check(lords.size() == 2, "%s：每队一名主公，共 2 名" % tag)
	check(eng.team_lords.size() == 2, "%s：team_lords 记录了两队主公" % tag)
	var t0 := str(eng.team_lords[0])
	var t1 := str(eng.team_lords[1])
	check(int(eng.teams[t0]) == 0 and int(eng.teams[t1]) == 1, "%s：各队主公归属正确" % tag)
	for pid in [t0, t1]:
		var base := int(HeroData.get_hero(str(ps(eng, pid).hero_name)).get("max_hp", 4))
		var want := base + 1 if open else base
		## 谜底档一亮加成，血珠数就把主公写在脸上了，「谁是主公自己读」当场作废。
		check(ps(eng, pid).max_hp == want,
				"%s：主公 %s 体力上限 %d（应为 %d）" % [tag, pid, ps(eng, pid).max_hp, want])
	for pid in eng.seat_order:
		var role: int = ps(eng, str(pid)).role
		check(role == ENGINE.Role.LORD or role == ENGINE.Role.LOYALIST,
				"%s：%s 身份为主公或忠臣" % [tag, pid])


## 明牌档的出牌顺序是产品写死的规矩：主 → 主 → 忠 → 忠，且重排后仍隔位同队。
func test_open_locks_lord_order() -> void:
	var order_ok := true
	for run in 8:
		var eng := team_engine(true)
		var roles: Array[int] = []
		for i in eng.seat_order.size():
			roles.append(int(ps(eng, seat_pid(eng, i)).role))
		var want: Array[int] = [ENGINE.Role.LORD, ENGINE.Role.LORD,
				ENGINE.Role.LOYALIST, ENGINE.Role.LOYALIST]
		if roles != want:
			order_ok = false
			_fails.append("明牌第 %d 局顺序不是主→主→忠→忠：%s" % [run, str(roles)])
			break
	check(order_ok, "明牌：8 局全部两主先动、忠臣垫后")
	## 谜底档不能跟着排座位：它连主公是谁都藏着，顺序只能交给洗牌。
	var seen := {}
	for run in 12:
		var hidden := team_engine(false)
		seen[str(hidden.seat_order)] = true
	check(seen.size() > 1, "谜底：座位洗过（12 局 %d 种排法）" % seen.size())


func test_seat_distance_and_foes(open: bool, tag: String) -> void:
	var eng := team_engine(open)
	var me := seat_pid(eng, 0)
	var other := ps(eng, me)
	check(other.distance_to(seat_pid(eng, 1), eng.seat_order, eng.players) == 1,
			"%s：座位 0 到对手（座位 1）距离 1" % tag)
	check(other.distance_to(seat_pid(eng, 3), eng.seat_order, eng.players) == 1,
			"%s：座位 0 到对手（座位 3）距离 1" % tag)
	check(other.distance_to(seat_pid(eng, 2), eng.seat_order, eng.players) == 2,
			"%s：座位 0 到队友（座位 2）距离 2" % tag)
	var foes := eng.foes_of(me)
	check(foes.size() == 2 and foes.has(seat_pid(eng, 1)) and foes.has(seat_pid(eng, 3)),
			"%s：foes_of 只剩对面两个座位" % tag)
	check(not foes.has(seat_pid(eng, 2)), "%s：foes_of 不含队友" % tag)
	check(eng._alive_ids_without(me).size() == 3, "%s：全员询问链仍然包含队友" % tag)


func test_lord_death_ends_game(open: bool, tag: String) -> void:
	for team in [0, 1]:
		var eng := team_engine(open)
		var victim := str(eng.team_lords[team])
		var victim_hp := ps(eng, victim).hp
		_deal_damage(eng, seat_pid(eng, 0), victim, victim_hp)
		refuse_peach(eng)
		check(eng.phase == ENGINE.GamePhase.FINISHED,
				"%s：队 %d 主公阵亡后终局" % [tag, team])
		check(not ps(eng, victim).is_alive, "%s：%s 确认阵亡" % [tag, victim])
		check(eng.winner_team == ENGINE.TEAM_NAMES[1 - team],
				"%s：胜方队名是 %s（实际 %s）" % [tag, ENGINE.TEAM_NAMES[1 - team], eng.winner_team])


func test_loyalist_death_continues(open: bool, tag: String) -> void:
	var eng := team_engine(open)
	var target := ""
	for pid in eng.seat_order:
		if ps(eng, str(pid)).role == ENGINE.Role.LOYALIST:
			target = str(pid)
			break
	check(target != "", "%s：存在忠臣座位" % tag)
	_deal_damage(eng, seat_pid(eng, 0), target, ps(eng, target).hp)
	refuse_peach(eng)
	check(eng.phase == ENGINE.GamePhase.PLAYING, "%s：忠臣阵亡不打断对局" % tag)
	check(not ps(eng, target).is_alive, "%s：%s 已阵亡" % [tag, target])
	## 队友倒下的那一刻，活着的这位就成孤家寡人了——绝境曲位靠的就是这个判断。
	var lord := str(eng.team_lords[int(eng.teams[target])])
	check(eng.is_last_of_side(lord), "%s：忠臣阵亡后 %s 己方只剩一人" % [tag, lord])
	check(not eng.is_last_of_side(target), "%s：阵亡的 %s 不算这条线上的绝境（人已经不在桌上）" % [tag, target])
	var foe := ""
	for pid in eng.seat_order:
		if int(eng.teams[str(pid)]) != int(eng.teams[lord]):
			foe = str(pid)
			break
	check(not eng.is_last_of_side(foe), "%s：对面两队还在，%s 自己不算独苗" % [tag, foe])
	## 但曲子是全桌一起切的：任何一条阵营线被打到只剩一个活人，桌上每一格都收到同一个布尔。
	check(eng.last_stand_now(), "%s：一队只剩一人 → 全场绝境" % tag)
	check(bool(eng.get_game_state(lord).get("last_stand", false)),
			"%s：%s 的状态包里全场绝境" % [tag, lord])
	check(bool(eng.get_game_state(foe).get("last_stand", false)),
			"%s：对面 %s 也一起听到" % [tag, foe])
	check(bool(eng.get_game_state(target).get("last_stand", false)),
			"%s：刚阵亡的 %s 那一格也跟着切" % [tag, target])


## 开局满编时谁都不该是绝境，否则一坐下就响起哀乐。
## 观战席（for_player_id 传空）也一样：全桌还没打进绝境，它就不该听见。
func test_team_full_side_never_last(open: bool, tag: String) -> void:
	var eng := team_engine(open)
	for pid in eng.seat_order:
		check(not eng.is_last_of_side(str(pid)), "%s：开局 %s 不算绝境" % [tag, str(pid)])
	check(not eng.last_stand_now(), "%s：开局两队都还有人，曲子不响" % tag)
	check(not bool(eng.get_game_state("").get("last_stand", true)),
			"%s：观战/全量视图不是绝境" % tag)


func _deal_damage(eng: GameEngine, source: String, target: String, amount: int) -> void:
	eng._deal_damage(ps(eng, source), ps(eng, target), amount, {})


func test_state_exposes_teams(open: bool, tag: String) -> void:
	var eng := team_engine(open)
	var state: Dictionary = eng.get_game_state(seat_pid(eng, 0))
	check(bool(state.get("team_mode", false)), "%s：状态里带 team_mode" % tag)
	check(bool(state.get("team_open", false)) == open, "%s：状态里带 team_open" % tag)
	var list: Array = state.get("players", [])
	check(list.size() == 4, "%s：状态含 4 名玩家" % tag)
	var me := seat_pid(eng, 0)
	var my_team := int(eng.teams[me])
	for entry in list:
		var info := entry as Dictionary
		var pid := str(info.get("player_id", ""))
		var role := String(info.get("role", ""))
		var want_name := String(ENGINE.ROLE_NAMES.get(int(ps(eng, pid).role), ""))
		check(info.has("team"), "%s：%s 暴露 team 字段" % [tag, pid])
		## 明牌档四家全亮；谜底档只翻开自己和同队那位。
		## 对面那位是不是主公一旦摊开，第一个回合就被点死，队伍配合没得玩了。
		var secret := not open and pid != me and int(eng.teams[pid]) != my_team
		check(role == "??" if secret else role == want_name,
				"%s：%s 身份对 %s %s（%s）" % [tag, pid, me,
						"该按住" if secret else "该公开", role])

	## 全量视图（for_player_id 传空，机器人与调试用）必须还是明牌，
	## 不然 bot 在 2V2 里连该集火谁都不知道了。
	for entry in (eng.get_game_state("")["players"] as Array):
		var info := entry as Dictionary
		check(String(info.get("role", "")) != "??",
				"%s：%s 在全量视图里仍是明牌" % [tag, str(info.get("player_id", ""))])
	var mine: Dictionary = eng.get_game_state(me)["team_lords"]
	## 队主公表是「谁是主公」的第二扇门，谜底档逐人视图里只能留自己那一队那条。
	check(mine.size() == (2 if open else 1),
			"%s：逐人视图里的队主公记录 %d 条" % [tag, mine.size()])
	if not open:
		check(str(mine.get(my_team, "")) == str(eng.team_lords[my_team]),
				"%s：留下的那条是本队的" % tag)
	check((eng.get_game_state("")["team_lords"] as Dictionary).size() == 2,
			"%s：全量视图留着两队主公表供 AI 集火" % tag)


func test_bot_soak() -> void:
	for open in [true, false]:
		var tag := "明牌" if open else "谜底"
		for g in GAMES:
			var eng: GameEngine = ENGINE.new()
			for i in 4:
				eng.add_player("p%d" % i, "P%d" % i)
			if not eng.start_game({}, false, {}, true, open):
				_fails.append("game %s %d: start_game failed" % [tag, g])
				continue
			var bot: BotAI = BOT.new(eng, "")
			var steps := 0
			while eng.phase == ENGINE.GamePhase.PLAYING and steps < STEP_CAP:
				bot.settle()
				steps += 1
			if eng.phase != ENGINE.GamePhase.FINISHED:
				_fails.append("game %s %d: 2v2 未终局 steps=%d pending=%s" % [
						tag, g, steps, str(eng.pending_action.get("type", ""))])
				continue
			if not ENGINE.TEAM_NAMES.has(eng.winner_team):
				_fails.append("game %s %d: 胜方不是队伍名（%s）" % [tag, g, eng.winner_team])
				continue
			var loser := 1 - ENGINE.TEAM_NAMES.find(eng.winner_team)
			var loser_lord := str(eng.team_lords[loser])
			if ps(eng, loser_lord).is_alive:
				_fails.append("game %s %d: %s 获胜时对面主公 %s 还活着" % [
						tag, g, eng.winner_team, loser_lord])
	var soak_fails := 0
	for f in _fails:
		if str(f).begins_with("game "):
			soak_fails += 1
	check(soak_fails == 0, "机器人 2V2 浸泡两档各 %d 局全部正常终局" % GAMES)
