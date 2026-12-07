extends SceneTree
## 自对弈确定性回放（回归金标准）。
##
## 用固定随机种子把一局「全机器人」从头打到尾，逐步对状态取哈希，
## 把每一局压成一行摘要。重构规则文件前后各跑一次，逐行比对即可证明
## 「行为一字未变」——单靠 13 套断言测试覆盖不到的分支，这里能兜住。
##
## 运行：
##   godot --headless --path . --script res://tests/test_selfplay.gd
## 输出（stdout）形如：
##   GAME seed=1001 mode=identity seats=5 winner=p3 turns=27 steps=812 log=431 hash=1234567
##   全部跑完：SELFPLAY_OK 12
## 退出码：0 = 无异常；1 = 有对局卡死/异常。

const ENGINE := preload("res://scripts/core/game_engine.gd")
const BOT := preload("res://scripts/core/bot_ai.gd")

## 覆盖四种开局：身份局、大乱斗、2V2 明牌、2V2 谜底。
## 每个种子固定人数，保证可比。
const CASES := [
	{"seed": 1001, "mode": "identity", "seats": 4},
	{"seed": 1002, "mode": "identity", "seats": 5},
	{"seed": 1013, "mode": "identity", "seats": 8},
	{"seed": 1004, "mode": "identity", "seats": 6},
	{"seed": 1005, "mode": "brawl", "seats": 5},
	{"seed": 1006, "mode": "brawl", "seats": 7},
	{"seed": 1007, "mode": "team_open", "seats": 4},
	{"seed": 1008, "mode": "team_hidden", "seats": 4},
	{"seed": 1009, "mode": "identity", "seats": 7},
	{"seed": 1010, "mode": "identity", "seats": 9},
	{"seed": 1011, "mode": "brawl", "seats": 4},
	{"seed": 1012, "mode": "identity", "seats": 10},
]

const STEP_CAP := 6000


func _init() -> void:
	var fails := 0
	for case in CASES:
		var line := _run_game(int(case["seed"]), str(case["mode"]), int(case["seats"]))
		if line.begins_with("STUCK"):
			fails += 1
		print(line)
	if fails > 0:
		print("SELFPLAY_FAILED %d" % fails)
		quit(1)
		return
	print("SELFPLAY_OK %d" % CASES.size())
	quit(0)


func _run_game(game_seed: int, mode: String, seats: int) -> String:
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
		return "STUCK seed=%d mode=%s start_game=false" % [game_seed, mode]
	var h := 17
	var steps := 0
	while eng.phase == ENGINE.GamePhase.PLAYING and steps < STEP_CAP:
		var moved: bool = bot.step_once()
		h = (h * 1000003 + str(eng.get_game_state("")).hash()) & 0x3fffffffffff
		if not moved:
			break
		steps += 1
	if eng.phase == ENGINE.GamePhase.PLAYING:
		return "STUCK seed=%d mode=%s seats=%d steps=%d turn=%d pending=%s" % [
			game_seed, mode, seats, steps, eng.turn_number, str(eng.pending_action)]
	return "GAME seed=%d mode=%s seats=%d phase=%d winner=%s team=%s turns=%d steps=%d log=%d hash=%d" % [
		game_seed, mode, seats, eng.phase, eng.winner_id, eng.winner_team,
		eng.turn_number, steps, eng.game_log.size(), h]
