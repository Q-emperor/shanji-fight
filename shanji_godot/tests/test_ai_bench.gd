extends SceneTree
## 困难 AI 的对抗基准：2V2 明牌，硬档队与普通档队按种子奇偶左右轮换，
## 统计「硬档队伍」的胜率。改 AI 之前先跑一次拿基线，改完再跑一次看有没有变强。
##
## 不进发布闸门（不影响 verify 的 25 套），只在调 AI 时手动跑：
##   godot --headless --path . --script res://tests/test_ai_bench.gd
## 输出：BENCH games=120 hard_wins=.. normal_wins=.. draw=.. rate=..%

const ENGINE := preload("res://scripts/core/game_engine.gd")
const BOT := preload("res://scripts/core/bot_ai.gd")

const GAMES := 300
const STEP_CAP := 20000


func _init() -> void:
	var hard_wins := 0
	var normal_wins := 0
	var draws := 0
	for i in GAMES:
		var r := _run_game(5001 + i)
		match r:
			0:
				hard_wins += 1
			1:
				normal_wins += 1
			_:
				draws += 1
	var decided := hard_wins + normal_wins
	var rate := (100.0 * hard_wins / decided) if decided > 0 else 0.0
	print("BENCH games=%d hard_wins=%d normal_wins=%d draw=%d rate=%.1f%%" % [
		GAMES, hard_wins, normal_wins, draws, rate])
	print("BENCH_OK")
	## 闸门按 `==== N failures ====` 这一行判定通过与否；这里只是数据采集，
	## 放进闸门主要是兜住「改 AI 改到崩溃」这种明显事故。
	print("==== ai bench: 0 failures ====")
	quit(0)


## 座位奇偶分两队，硬档队按种子奇偶左右轮换——
## 2V2 明牌里 0 号位队伍有天然优势（A/A 测试约 62%），不轮换会把座次偏差算成 AI 强度。
func _run_game(game_seed: int) -> int:
	seed(game_seed)
	var eng = ENGINE.new()
	eng._rng.seed = game_seed
	for i in 4:
		eng.add_player("p%d" % i, "玩家%d" % i)
	## 队伍 = 座位奇偶（与引擎 _assign_teams 一致）；硬档坐哪队由种子决定。
	var hard_team := game_seed % 2
	var bots: Array = []
	for i in 4:
		var b := BOT.new(eng, "")
		b.use_named_seats = true
		b.bot_ids = ["p%d" % i]
		b.difficulty = "hard" if i % 2 == hard_team else "normal"
		b._rng.seed = game_seed * 7 + i + 1
		bots.append(b)
	var ok := eng.start_game({}, false, {}, true, true)
	if not ok:
		return -1
	var steps := 0
	while eng.phase == ENGINE.GamePhase.PLAYING and steps < STEP_CAP:
		var moved := false
		for b in bots:
			if b.step_once():
				moved = true
				break
		if not moved:
			break
		steps += 1
	if eng.phase == ENGINE.GamePhase.PLAYING:
		return -1
	## winner_team 是给人看的字符串（"红队 获胜"/"平局"），要认队伍得用 winner_id 查 teams。
	var wid := str(eng.winner_id)
	if wid == "":
		return -1
	var wt := int(eng.teams.get(wid, -1))
	if wt == -1:
		return -1
	return 0 if wt == hard_team else 1
