extends SceneTree
## 平衡数据采集：全机器人自对弈，逐局打印每个玩家的「武将 / 身份 / 胜负」。
##
## 这不是断言测试，也不进发布闸门（文件名故意不带 test_ 前缀）——它是 `tools/balance_report.py` 的数据源。
## 用固定种子跑固定人数，输出格式一行一个样本：
##   BAL|<seed>|<pid>|<hero>|<role>|<result>
##   BAL_OK|<games>
## result：1 胜 / 0 负 / -1 未分出胜负（卡住或提前中断）。
##
## 运行：
##   godot --headless --path . --script res://tests/balance_collect.gd

const ENGINE := preload("res://scripts/core/game_engine.gd")
const BOT := preload("res://scripts/core/bot_ai.gd")

## 人口按 4/5/5/6/6/8/8/10 循环，塞进身份局里；每 5 局掺一局大乱斗，
## 让统计里既有「有身份的局」也有「纯乱斗的局」。
const SEATS := [4, 5, 5, 6, 6, 8, 8, 10]
const GAMES := 60
const STEP_CAP := 6000


func _init() -> void:
	for i in GAMES:
		var game_seed := 2001 + i
		var seats: int = SEATS[i % SEATS.size()]
		var mode := "brawl" if i % 5 == 4 else "identity"
		_run_game(game_seed, mode, seats)
	print("BAL_OK|%d" % GAMES)
	quit(0)


func _run_game(game_seed: int, mode: String, seats: int) -> void:
	seed(game_seed)
	var eng = ENGINE.new()
	eng._rng.seed = game_seed
	for i in seats:
		eng.add_player("p%d" % i, "玩家%d" % i)
	var bot = BOT.new(eng, "")
	bot._rng.seed = game_seed * 7 + 1
	var ok := eng.start_game({}, mode == "brawl", {}, mode.begins_with("team"),
			mode == "team_open")
	if not ok:
		return
	var steps := 0
	while eng.phase == ENGINE.GamePhase.PLAYING and steps < STEP_CAP:
		if not bot.step_once():
			break
		steps += 1
	var decided: bool = eng.phase != ENGINE.GamePhase.PLAYING
	## 胜负判定要按引擎自己的结算方式拆：
	## 大乱斗看 winner_id；2V2 看获胜方主公所在阵营；身份局看 winner_team（反贼/内奸/主忠），
	## 反贼与主忠这两个结局引擎只设 winner_team、不设 winner_id。
	var winner_team := str(eng.winner_team)
	for pid in eng.seat_order:
		var p = eng.players[pid]
		if p == null:
			continue
		var result := -1
		if decided:
			if eng.brawl_mode:
				result = 1 if pid == str(eng.winner_id) else 0
			elif eng.team_mode:
				var my_team := int(eng.teams.get(pid, -1))
				var win_team := int(eng.teams.get(str(eng.winner_id), -2))
				result = 1 if my_team == win_team else 0
			else:
				match winner_team:
					"反贼":
						result = 1 if p.role == ENGINE.Role.REBEL else 0
					"内奸":
						result = 1 if p.role == ENGINE.Role.RENEGADE else 0
					"主忠":
						result = 1 if p.role == ENGINE.Role.LORD \
								or p.role == ENGINE.Role.LOYALIST else 0
		print("BAL|%d|%s|%s|%s|%s|%d" % [
			game_seed, mode, pid, str(p.hero_name),
			ENGINE.ROLE_NAMES.get(p.role, ""), result])
