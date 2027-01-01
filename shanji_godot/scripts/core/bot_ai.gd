class_name BotAI
extends RefCounted
## 山鸡杀 —— 机器人 AI（决策规则由退役的 Tk 客户端移植）。
##
## 职责：在当前引擎里，替所有机器人座位做出响应（闪/无懈/群体/垫脚/选牌/
## 借刀/求大台北/武器追加/反间猜花色）并推进机器人回合，直到轮到真人（human_player_id）或游戏结束。
## 推进粒度是 step_once()（一次一个响应或一张牌），牌桌按节拍逐次调用它；
## settle() 只是把它转一圈的快捷入口，给自检脚本用。
##
## 与 Python 原版的差异（有意为之）：
##   - 周瑜【反间】：机器人只负责猜（照 server.py 那样四选一瞎蒙）。
##     Python 的机器人从没有主动发动过任何武将技，这里也不开这个先例。
##   - 濒死会挂起 await_peach（求大台北），逐个座位轮询；这里补上
##     _bot_respond_peach，保证机器人濒死/求大台北能被推进（否则会卡住）。
##     Python 服务器的单人/联机侧同样加了这条分支，两边行为一致。
##   - “机器人”的判定从 Python 的 `pid.startswith("bot_")` 泛化为
##     “除 human_player_id 之外的所有座位”（见 _is_bot），逻辑上等价，且便于
##     测试时把真人座位也交给 AI 驱动。
##   - 朱雀羽扇【火肘】/青釭剑无视防具这两格，人机不自己另算一套口径，
##     直接问引擎的 _armor_blocks_attack；能点几名目标也问 _attack_max_targets（画戟）。

var engine: GameEngine
var human_player_id: String  # 唯一的非机器人座位；机器人会在此停手让位

## 联机宿主用的第二种模式：不再「除真人外全打」，而是只驱动点名的那几位。
## 一桌可能同时有几位真人，也可能只临时托管某一位（超时自动代答），
## 单靠 human_player_id 那一个位子表达不了。
var use_named_seats := false
var bot_ids: Array = []

## 三档难度。默认 normal 就是 0.3.x 的老行为——自对弈金标准按 normal 跑，
## 动 normal 分支之前先想清楚：`selfplay_0.3.1.txt` 会逐字节对不上。
## easy 主动放水（该闪不闪、该杀不杀、锦囊乱丢），hard 把几处概率拉满、
## 点人时优先补刀残血且手牌少的。
const DIFFICULTIES := ["easy", "normal", "hard"]
var difficulty := "normal"


const SETTLE_CAP := 4000     # settle 内部总步数上限

var _rng := RandomNumberGenerator.new()

## 本回合的策略账：引擎只判合法性，「这回合用了几张锦囊」这类计数归 AI 管。
## 逐步驱动时一次调用只做一件事，账必须存在成员变量里才连得上下一拍。
var _step_pid := ""
var _step_turn := -1
var _step_stratagems := 0
var _step_attacks := 0
## 本回合打失败的牌 id：同一张牌反复重试会原地打转，失败一次就拉黑到回合结束。
var _step_failed := {}


func _init(p_engine: GameEngine, p_human_player_id: String) -> void:
	engine = p_engine
	human_player_id = p_human_player_id
	_rng.randomize()


func is_easy() -> bool:
	return difficulty == "easy"


func is_hard() -> bool:
	return difficulty == "hard"


## easy 档的「放水」掷骰：掷中就是故意不做这件事（不该闪、不该杀、乱丢锦囊）。
## 只给 easy 用；normal/hard 一律返回 false，行为和老版本逐字节一致。
func _easy_pass(p: float) -> bool:
	return difficulty == "easy" and _rng.randf() < p


# ---------------------------------------------------------------------------
# 座位判定
# ---------------------------------------------------------------------------

func _is_bot(pid: String) -> bool:
	## 点名模式（联机宿主代打、超时托管）只认名单里那几位；
	## 单机沿用「除真人外全打」，行为一字不变。
	if use_named_seats:
		return pid != "" and bot_ids.has(pid)
	## 除真人外的存活/在场座位都由 AI 驱动；真人 id 或空 id 视为非机器人。
	return pid != "" and pid != human_player_id


func _pending_signature(pa: Dictionary) -> String:
	## 濒死求桃要带上「濒死者的体力/手牌」：同一个人连吃两张桃还没救回来时，
	## ask_queue 原样不变，只看队列会误判成「机器人推不动」，自对弈就此卡死。
	var dying_state := ""
	var dying_id := str(pa.get("dying", ""))
	if dying_id != "":
		var d = engine.get_player(dying_id)
		if d != null:
			dying_state = "%d/%d" % [d.hp, d.hand_cards.size()]
	## stage / 牌 id 也要算进去：判定窗口换了一张牌、或换成另一个 stage，
	## 类型和队列可能长得一模一样，只比那几个字段会误判成「没变化」而卡死。
	return "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s" % [
		str(pa.get("type", "")), str(pa.get("player", "")), str(pa.get("target", "")),
		str(pa.get("current", "")), str(pa.get("other", "")), str(pa.get("effective", "")),
		str(pa.get("ask_queue", [])), str(pa.get("queue", [])), str(pa.get("weapon", "")),
		str(pa.get("stage", "")), str((pa.get("card", {}) as Dictionary).get("card_id", "")),
		dying_id, dying_state,
	]


# ---------------------------------------------------------------------------
# 主入口
# ---------------------------------------------------------------------------

## 一口气推进到轮到真人 / 游戏结束 / 有请求等真人处理。
## 自检脚本用这条；牌桌为了让玩家看清机器人出了什么牌，改成逐次调用 step_once()。
func settle() -> void:
	var guard := 0
	while guard < SETTLE_CAP and step_once():
		guard += 1


## 推进「一小步」：一个机器人响应，或机器人这回合里的一张牌。
## 返回 true 表示状态确实动了，调用方据此决定要不要再等一个节拍；
## 轮到真人、有请求正等真人、已经终局 —— 一律返回 false 并停在原地。
func step_once() -> bool:
	if engine.phase != GameEngine.GamePhase.PLAYING:
		return false
	if _respond_one():
		return true
	## 悬着的请求不是机器人能答的（等真人点），出牌只能停在半路。
	if engine._blocking_pending():
		return false
	var cur := engine.current_player()
	if cur == null or not _is_bot(cur.player_id):
		return false
	_begin_step(cur.player_id)
	if not cur.is_alive:
		engine.pending_action = {}
		engine.end_turn(cur.player_id)
		return true
	match engine.turn_phase:
		GameEngine.TurnPhase.PLAY:
			return _step_play(cur.player_id, cur)
		GameEngine.TurnPhase.DISCARD:
			_discard_excess(cur.player_id)
			if engine.turn_phase == GameEngine.TurnPhase.DISCARD:
				engine.end_turn(cur.player_id)
			return true
		_:
			engine.pending_action = {}
			engine.end_turn(cur.player_id)
			return true


## 换了人或换了回合就把分段计数清零：引擎不管策略账，
## 逐步驱动时「这回合用了几张锦囊」只能由 AI 自己记住。
func _begin_step(bot_id: String) -> void:
	if _step_pid == bot_id and _step_turn == engine.turn_number:
		return
	_step_pid = bot_id
	_step_turn = engine.turn_number
	_step_stratagems = 0
	_step_attacks = 0
	_step_failed = {}


## 替队列头上那个机器人答一次；这事不归机器人管就返回 false。
func _respond_one() -> bool:
	var pa: Dictionary = engine.pending_action
	if pa.is_empty() or engine.phase != GameEngine.GamePhase.PLAYING:
		return false
	var before_sig := _pending_signature(pa)
	match str(pa.get("type", "")):
		"await_dodge":
			var pid := str(pa.get("target", ""))
			if not _is_bot(pid):
				return false
			_bot_respond_dodge(pid)
		"await_borrow_sword":
			var pid2 := str(pa.get("player", ""))
			if not _is_bot(pid2):
				return false
			_bot_respond_borrow_sword(pid2)
		"await_weapon_choice":
			var pidw := str(pa.get("player", ""))
			if not _is_bot(pidw):
				return false
			_bot_respond_weapon_choice(pidw)
		"await_axe_discard":
			var pidx := str(pa.get("player", ""))
			if not _is_bot(pidx):
				return false
			_bot_respond_axe_discard(pidx)
		"await_fanjian":
			var pidj := str(pa.get("target", ""))
			if not _is_bot(pidj):
				return false
			_bot_respond_fanjian(pidj)
		"await_skill":
			var asker := str(pa.player)
			if not _is_bot(asker):
				return false
			var skill := str(pa.skill)
			var ids: Array = []
			var actor := engine.get_player(asker)
			var take := true
			if skill == "还是音游达人哟～♡":
				take = int(pa.judged.suit) != CardData.Suit.HEARTS
			if skill == "兵王":
				take = _bot_is_ally(asker, str(pa.target))
			if skill == "可靠":
				take = not _bot_is_ally(asker,str(pa.target)) and pa.target != asker
			for item in actor.hand_cards:
				if pa.get("event",false) and not engine._events.valid_cost(pa,item):
					continue
				if ids.size() >= int(pa.get("need", 0)):
					break
				ids.append(item.card_id)
			if ids.size() < int(pa.get("need",0)):
				take = false
			engine.use_skill(asker,"响应技能",{"skill":skill,"accept":take,"ids":ids})
		"await_qin":
			var pidq := str(pa.get("player", ""))
			if not _is_bot(pidq):
				return false
			_bot_respond_qin(pidq)
		"await_nullify":
			var q: Array = pa.get("ask_queue", [])
			var pid3 := str(q[0]) if not q.is_empty() else ""
			if not _is_bot(pid3):
				return false
			_bot_respond_nullify(pid3)
		"await_aoe":
			var q2: Array = pa.get("queue", [])
			var pid4 := str(q2[0]) if not q2.is_empty() else ""
			if not _is_bot(pid4):
				return false
			_bot_respond_aoe(pid4)
		"await_competition":
			for pid in pa.waiting:
				if _is_bot(pid):
					return engine._competition.auto_pick(pid).success
			return false
		"await_duel":
			var pid5 := str(pa.get("current", ""))
			if not _is_bot(pid5):
				return false
			_bot_respond_duel(pid5)
		"await_pick_card":
			var pid7 := str(pa.get("player", ""))
			if not _is_bot(pid7):
				return false
			_bot_respond_pick_card(pid7)
		"await_harvest":
			var pid9 := str(pa.get("picker", ""))
			if not _is_bot(pid9):
				return false
			_bot_respond_harvest(pid9)
		"await_peach":
			var q3: Array = pa.get("ask_queue", [])
			var pid8 := str(q3[0]) if not q3.is_empty() else ""
			if not _is_bot(pid8):
				return false
			_bot_respond_peach(pid8)
		_:
			return false
	# 答完还是原来那个请求：机器人没推动它，别再原地重试。
	return _pending_signature(engine.pending_action) != before_sig



# ---------------------------------------------------------------------------
# 响应类策略
# ---------------------------------------------------------------------------

## 找到手里第一张满足 tag 的牌（tag 走 GameEngine.card_tag）。
## skip_failed：出牌阶段用，本回合已经打失败过的牌别再捡起来重试。
func _find_tag(player: GameEngine.PlayerState, tag: String, skip_failed := false) -> Dictionary:
	if player == null:
		return {}
	for card in player.hand_cards:
		if engine.card_tag(card) != tag:
			continue
		if skip_failed and _step_failed.has(int(card.get("card_id", -1))):
			continue
		return card
	return {}


## 手里第一张还没装上的装备牌。
func _next_equipment(player: GameEngine.PlayerState) -> Dictionary:
	if player == null:
		return {}
	for card in player.hand_cards:
		var cid := int(card.get("card_id", -1))
		if _step_failed.has(cid):
			continue
		var tag := engine.card_tag(card)
		if tag == "weapon" or tag == "armor" or tag == "horse_plus" or tag == "horse_minus":
			return card
	return {}


func _bot_respond_dodge(bot_id: String) -> void:
	var player := engine.get_player(bot_id)
	if player == null or not player.is_alive:
		engine.respond_dodge(bot_id, -1)
		return
	## easy 档：血还厚就懒得闪，给玩家留出「一刀命中」的成就感。
	if player.hp >= 2 and _easy_pass(0.4):
		engine.respond_dodge(bot_id, -1)
		return
	# 常规【闪】或赵云【龙胆】的肘当闪：用引擎的合法性判定挑选
	for card in player.hand_cards:
		if engine._can_use_as_dodge(player, card):
			engine.respond_dodge(bot_id, int(card.get("card_id", -1)))
			return
	engine.respond_dodge(bot_id, -1)


func _bot_respond_borrow_sword(bot_id: String) -> void:
	var player := engine.get_player(bot_id)
	if player == null or not player.is_alive:
		engine.respond_borrow_sword(bot_id, -1)
		return
	var victim := engine.get_player(str(engine.pending_action.get("victim", "")))
	if victim != null and engine._big_dan_blocks(player, victim, "attack"):
		# 【陈子谦·Big胆】挡着，这一刀不能出，只能交出武器。
		engine.respond_borrow_sword(bot_id, -1)
		return
	for card in player.hand_cards:
		if engine._can_use_as_attack(player, card):
			engine.respond_borrow_sword(bot_id, int(card.get("card_id", -1)))
			return
	# 不出肘：把武器交给借刀者
	engine.respond_borrow_sword(bot_id, -1)


## 武器追加效果问这一手付不付：白讨的便宜一律占，
## 唯独【贯石斧】要拿两张手牌换一刀，得先看手里的牌舍不舍得。
## 判据与服务器机器人（server.py:_bot_respond_weapon_choice）保持一致。
func _bot_respond_weapon_choice(bot_id: String) -> void:
	## 追加效果一律不发动：这些问句链条长（青龙再闪、贯石斧弃两张），
	## 机器人答错或反复重开都会让整局停在同一个问句上——先保守放弃，宁可少打一点。
	var player := engine.get_player(bot_id)
	var accept := false
	engine.respond_weapon_choice(bot_id, accept)


## 【贯石斧】要弃两张：先挑救不了命也拦不住牌的，
## 【大台北】和【烦死了】压箱底，实在不够数才动它们。
func _bot_respond_axe_discard(bot_id: String) -> void:
	var player := engine.get_player(bot_id)
	if player == null:
		engine.respond_axe_discard(bot_id, [])
		return
	var spare: Array = []
	var rest: Array = []
	for card in player.hand_cards:
		var cid := int(card.get("card_id", -1))
		if engine.card_tag(card) in ["peach", "nullification"]:
			rest.append(cid)
		else:
			spare.append(cid)
	engine.respond_axe_discard(bot_id, (spare + rest).slice(0, 2))


## 被【反间】猜花色：那张牌扣着不看，四选一纯猜，
## 和服务器机器人（server.py:_bot_respond_fanjian）一样不装聪明。
func _bot_respond_fanjian(bot_id: String) -> void:
	var suits: Array = CardData.SUIT_CN
	engine.respond_fanjian(bot_id, String(suits[_rng.randi_range(0, suits.size() - 1)]))


func _bot_respond_nullify(bot_id: String) -> void:
	var pa: Dictionary = engine.pending_action
	var player := engine.get_player(bot_id)
	var card := _find_tag(player, "nullification")
	if card.is_empty():
		for held in player.hand_cards:
			if engine._can_use_as_nullification(player, held):
				card = held
				break
	## 无懈的掷骰随难度走：easy 手里攥着也懒得用，hard 该拆就拆、自己贴的也要护住。
	var hurt_odds := 0.6
	var own_odds := 0.5
	match difficulty:
		"easy":
			hurt_odds = 0.3
			own_odds = 0.2
		"hard":
			hurt_odds = 1.0
			own_odds = 0.9
	var play := false
	if not card.is_empty():
		var target := str(pa.get("target", ""))
		var protect := target == bot_id or (target != "" and _bot_is_ally(bot_id, target))
		var benefit: bool = pa.get("trick_tag") in ["draw2","peach_garden","harvest"]
		if bool(pa.get("effective", true)):
			play = _trick_hurts(bot_id, pa) and _rng.randf() < hurt_odds
		else:
			play = (protect if benefit else str(pa.get("user", "")) == bot_id) and _rng.randf() < own_odds
	var cid := int(card.get("card_id", -1)) if play else -1
	engine.respond_nullify(bot_id, play, cid)


## 这张正在被询问的锦囊是否会伤到 / 不利于 bot（决定是否值得无懈）。
func _trick_hurts(bot_id: String, pa: Dictionary) -> bool:
	var stage := str(pa.get("stage", ""))
	if stage in ["group", "draw2", "judge_effect"]:
		var tid := str(pa.get("target", ""))
		var protect := tid == bot_id or _bot_is_ally(bot_id, tid)
		if pa.get("trick_tag") in ["peach_garden","draw2","harvest"]:
			return not protect and str(pa.get("user","")) != bot_id and is_hard()
		return protect
	if is_hard() and stage != "aoe":
		for key in ["target", "victim", "weapon_holder"]:
			var pid := str(pa.get(key, ""))
			if pid != "" and pid != bot_id and _bot_is_ally(bot_id, pid):
				return true
	if stage == "aoe":
		return true
	if stage in ["duel","pick","competition"]:
		return str(pa.get("target", "")) == bot_id
	if stage == "borrow":
		return str(pa.get("weapon_holder", "")) == bot_id or str(pa.get("victim", "")) == bot_id
	if stage == "judge":
		# 延时锦囊：被别人贴音乐难受；自己贴直升机是主动出手，不算吃亏
		if str(pa.get("trick_tag", "")) == "lightning":
			return false
		return str(pa.get("target", "")) == bot_id
	return false


## 群体锦囊划不划算：一起挨打的人里「敌人多于队友」才放（hard 档专用）。
func _aoe_worthwhile(bot_id: String) -> bool:
	var allies := 0
	var foes := 0
	for pid in engine._alive_ids():
		if str(pid) == bot_id:
			continue
		if _bot_is_ally(bot_id, str(pid)):
			allies += 1
		else:
			foes += 1
	return foes > allies


func _bot_respond_aoe(bot_id: String) -> void:
	var pa: Dictionary = engine.pending_action
	var player := engine.get_player(bot_id)
	var trick_tag := str(pa.get("trick_tag", "barbarian"))
	var card_id := -1
	if player != null and player.is_alive:
		var acceptable := false
		for card in player.hand_cards:
			if trick_tag == "barbarian":
				acceptable = engine._can_use_as_attack(player, card)
			elif trick_tag == "archery":
				acceptable = engine._can_use_as_dodge(player, card)
			if acceptable:
				card_id = int(card.get("card_id", -1))
				break
	# 血量健康时偶尔故意不响应（保留肘/闪），对应 Python 的 0.15 概率；
	# easy 放得更开，hard 一张都不省——群体锦囊前先躲，是硬档的基本功。
	if card_id >= 0 and player.hp > 2:
		if difficulty == "easy" and _rng.randf() < 0.55:
			card_id = -1
		elif difficulty == "normal" and _rng.randf() < 0.15:
			card_id = -1
	engine.respond_aoe(bot_id, card_id)


func _bot_respond_duel(bot_id: String) -> void:
	var player := engine.get_player(bot_id)
	var card_id := -1
	if player != null and player.is_alive:
		var atk: Dictionary = {}
		for card in player.hand_cards:
			if engine._can_use_as_attack(player, card):
				atk = card
				break
		var play := false
		if not atk.is_empty():
			match difficulty:
				"easy":
					play = _rng.randf() < 0.5
				"hard":
					play = true
				_:
					play = player.hp <= 2 or _rng.randf() < 0.8
		if play:
			card_id = int(atk.get("card_id", -1))
	engine.respond_duel(bot_id, card_id)


func _bot_respond_pick_card(bot_id: String) -> void:
	var options: Array = engine.pending_action.get("options", [])
	if options.is_empty():
		return
	var visible: Array = []
	for opt in options:
		if not bool(opt.get("hidden", false)):
			visible.append(opt)
	# 装备优先级：武器(0) > 防具(1) > 马(2) > 手牌(3)，取最优
	visible.sort_custom(_pick_score_asc)
	var chosen: Dictionary
	if not visible.is_empty():
		chosen = visible[0]
	else:
		chosen = options[0]
	engine.respond_pick_card(bot_id, int(chosen.get("card_id", -1)))


func _pick_score_asc(a: Dictionary, b: Dictionary) -> bool:
	return _pick_score(a) < _pick_score(b)


func _pick_score(opt: Dictionary) -> int:
	var name := str(opt.get("name", ""))
	for w in ["剑", "刀", "矛", "斧", "弓", "戟", "扇"]:
		if name.find(w) != -1:
			return 0
	for w in ["甲", "盾", "阵", "狮子"]:
		if name.find(w) != -1:
			return 1
	if name.find("马") != -1:
		return 2
	return 3


## 家委会选牌：亮出来的都是明牌，按牌名价值挑最有用的一张。
func _bot_respond_harvest(bot_id: String) -> void:
	var pool: Array = engine.pending_action.get("pool", [])
	if pool.is_empty():
		return
	var value := {"大台北": 5, "肘": 4, "闪": 3, "烦死了": 4, "底盘": 4, "垫脚": 3,
			"跑操": 3, "月考": 3, "小测": 3, "融侨楼废墟": 3, "借刀杀人": 2,
			"放假": 2, "家委会": 2, "音游": 3, "直升机": 1}
	var best: Dictionary = pool[0]
	var best_score := -1
	for card in pool:
		var score := int(value.get(str(card.get("name", "")), 1))
		if score > best_score:
			best_score = score
			best = card
	engine.respond_harvest(bot_id, int(best.get("card_id", -1)))


## 求大台北：濒死者自救；忠/主救主忠、反救反；不救敌人（推进终局）。
func _bot_respond_peach(bot_id: String) -> void:
	var pa: Dictionary = engine.pending_action
	var dying_id := str(pa.get("dying", ""))
	var player := engine.get_player(bot_id)
	if player == null or not player.is_alive:
		engine.respond_peach(bot_id, false, -1)
		return
	var peach := _find_tag(player, "peach")
	if peach.is_empty():
		engine.respond_peach(bot_id, false, -1)
		return
	var play := false
	if dying_id == bot_id:
		play = difficulty != "easy" or _rng.randf() >= 0.25
	elif _bot_is_ally(bot_id, dying_id):
		play = difficulty != "easy" or _rng.randf() >= 0.4
	engine.respond_peach(bot_id, play, int(peach.get("card_id", -1)) if play else -1)


# ---------------------------------------------------------------------------
# 出牌阶段策略
# ---------------------------------------------------------------------------

func _bot_is_ally(bot_id: String, pid: String) -> bool:
	if engine.team_mode:
		return int(engine.teams.get(bot_id, -1)) == int(engine.teams.get(pid, -2))
	if engine.brawl_mode:
		return false
	var a := engine.get_player(bot_id)
	var b := engine.get_player(pid)
	if a == null or b == null:
		return false
	if a.role == GameEngine.Role.NONE or b.role == GameEngine.Role.NONE:
		return false
	if a.role == GameEngine.Role.REBEL:
		return b.role == GameEngine.Role.REBEL
	if a.role == GameEngine.Role.LOYALIST or a.role == GameEngine.Role.LORD:
		return b.role == GameEngine.Role.LOYALIST or b.role == GameEngine.Role.LORD
	return false


## 这一位要不要护着主公：只算身份局里的忠臣。
## 2V2 的「主公」是对面队伍的人（必须打），大乱斗根本没有主公。
func _protects_lord(bot_id: String) -> bool:
	if engine.team_mode or engine.brawl_mode:
		return false
	var p := engine.get_player(bot_id)
	return p != null and p.role == GameEngine.Role.LOYALIST


## 机器人点名用的敌人名单。忠臣的主公不进这份名单——
## 【肘】【丈八蛇矛】这类要自己挑人的招数都从这里取人，
## 走引擎的 foes_of() 会把主公当成普通敌人排进来。
func _bot_foes(bot_id: String) -> Array[String]:
	var pool: Array[String] = []
	for pid in engine.foes_of(bot_id):
		pool.append(str(pid))
	if not _protects_lord(bot_id):
		return pool
	var lord := engine.lord_player_id
	if lord != "" and lord != bot_id:
		pool.erase(lord)
	return pool


func _enemy_lord(bot_id: String) -> String:
	## 对面队伍还活着的主公，用于 2V2 集火。
	var my_team := int(engine.teams.get(bot_id, -1))
	for t in engine.team_lords.keys():
		if int(t) == my_team:
			continue
		var pid := str(engine.team_lords[t])
		var p := engine.get_player(pid)
		if p != null and p.is_alive:
			return pid
	return ""


## 依据身份与体力挑选攻击目标（反贼优先主公，主忠避开主公，内奸打最高血）。
func _bot_pick_victim(bot_id: String) -> String:
	var player := engine.get_player(bot_id)
	if player == null:
		return ""
	var pool := _bot_foes(bot_id)
	if pool.is_empty():
		return ""
	if engine.team_mode:
		## 2V2：打死对面主公就直接获胜，所以集火主公。
		var enemy_lord := _enemy_lord(bot_id)
		if enemy_lord != "" and pool.has(enemy_lord):
			return enemy_lord
	var lord_id := ""
	for pid in engine.seat_order:
		var p := engine.get_player(str(pid))
		if p != null and p.is_alive and p.role == GameEngine.Role.LORD:
			lord_id = str(pid)
			break
	var candidates: Array[String] = pool.duplicate()
	if player.role == GameEngine.Role.REBEL and pool.has(lord_id):
		candidates = []
		candidates.append(lord_id)
	elif (player.role == GameEngine.Role.LOYALIST or player.role == GameEngine.Role.LORD) and lord_id != "":
		candidates = []
		for pid in pool:
			if pid != lord_id:
				candidates.append(pid)
		if candidates.is_empty():
			## 忠臣手上只剩主公可点：那就别点。护主这件事不讲性价比。
			## （主公自己走这一支时 pool 里没有他，永远轮不到这个 return。）
			return ""
	elif player.role == GameEngine.Role.RENEGADE:
		var sorted_pool := pool.duplicate()
		sorted_pool.sort_custom(_by_hp_desc)
		candidates = []
		if not sorted_pool.is_empty():
			candidates.append(str(sorted_pool[0]))
	candidates.sort_custom(_by_hp_then_hand if is_hard() else _by_hp_asc)
	if is_easy() and not candidates.is_empty():
		## easy 档点人随机，不挑软柿子——玩家才有机会看它出昏招。
		return str(candidates[_rng.randi_range(0, candidates.size() - 1)])
	return str(candidates[0]) if not candidates.is_empty() else ""


## hard 档的排序：先补刀残血，血量相同时挑手牌少的（更难闪开）。
func _by_hp_then_hand(a, b) -> bool:
	var pa := engine.get_player(str(a))
	var pb := engine.get_player(str(b))
	if pa.hp != pb.hp:
		return pa.hp < pb.hp
	return pa.hand_cards.size() < pb.hand_cards.size()



func _by_hp_asc(a, b) -> bool:
	return engine.get_player(str(a)).hp < engine.get_player(str(b)).hp


func _by_hp_desc(a, b) -> bool:
	return engine.get_player(str(a)).hp > engine.get_player(str(b)).hp


func _by_hand_desc(a, b) -> bool:
	return engine.get_player(str(a)).hand_cards.size() > engine.get_player(str(b)).hand_cards.size()


## 锦囊使用优先级，返回 {"card": Dictionary, "targets": Array[String]} 或 {}。
func _bot_stratagem_play(bot_id: String, player: GameEngine.PlayerState) -> Dictionary:
	## easy 档偶尔根本想不起用锦囊，直接空过。
	if difficulty == "easy" and _rng.randf() < 0.3:
		return {}
	var others: Array[String] = []
	for pid in engine._alive_ids():
		if pid != bot_id:
			others.append(pid)
	if others.is_empty():
		return {}

	# 底盘：白摸
	var card := _find_tag(player, "draw2")
	if not card.is_empty():
		return {"card": card, "targets": [] as Array[String]}

	# 家委会：手牌少时补一轮（每人都会拿到一张，落后时最划算）
	card = _find_tag(player, "harvest")
	if not card.is_empty() and player.hand_cards.size() <= others.size():
		return {"card": card, "targets": [] as Array[String]}

	# 放假：我方受伤多于敌方才用
	card = _find_tag(player, "peach_garden")
	if not card.is_empty():
		var hurt: Array[String] = []
		for pid in engine._alive_ids():
			var p := engine.get_player(pid)
			if p != null and p.hp < p.max_hp:
				hurt.append(pid)
		var allies := 0
		for pid in hurt:
			if pid == bot_id or _bot_is_ally(bot_id, pid):
				allies += 1
		if allies > hurt.size() - allies:
			return {"card": card, "targets": [] as Array[String]}

	# 群体锦囊：>=2 敌人时跑操/月考
	## hard 档先数敌我：南蛮/万箭连自己人一起扫，队友比敌人多就是亏本买卖。
	if others.size() >= 2:
		for tag in ["barbarian", "archery"]:
			card = _find_tag(player, tag)
			if not card.is_empty():
				if is_hard() and not _aoe_worthwhile(bot_id):
					continue
				return {"card": card, "targets": [] as Array[String]}

	# 音乐：贴给手牌最多的敌人，跳过他的出牌阶段
	card = _find_tag(player, "indulgence")
	if not card.is_empty():
		var marks: Array[String] = []
		for pid in others:
			if _bot_is_ally(bot_id, pid):
				continue
			var p := engine.get_player(pid)
			if p == null or not p.is_alive or engine._judge_area_has(p, "indulgence"):
				continue
			if engine._big_dan_blocks(player, p, "indulgence"):
				continue
			marks.append(pid)
		if not marks.is_empty():
			marks.sort_custom(_by_hand_desc)
			return {"card": card, "targets": [str(marks[0])]}

	# 直升机：血线健康才敢往自己判定区挂
	card = _find_tag(player, "lightning")
	if not card.is_empty() and player.hp >= 3 and not engine._judge_area_has(player, "lightning"):
		return {"card": card, "targets": [] as Array[String]}

	var victim := _bot_pick_victim(bot_id)
	if victim == "":
		return {}
	var target := engine.get_player(victim)
	if target == null or not target.is_alive:
		return {}

	# 垫脚：目标有手牌才拼；陈子谦的【Big胆】挡着就换一个能拼的敌人。
	card = _find_tag(player, "competition")
	if not card.is_empty() and not engine._competition.immune(target,card) and not engine._competition.ineffective(player,target,card):
		return {"card":card,"targets":[victim]}
	card = _find_tag(player, "duel")
	if not card.is_empty():
		if not target.hand_cards.is_empty() and not engine._big_dan_blocks(player, target, "duel"):
			return {"card": card, "targets": [victim]}
		var duel_victim := _big_dan_fallback_victim(bot_id, player, "duel")
		if duel_victim != "" and not engine.get_player(duel_victim).hand_cards.is_empty():
			return {"card": card, "targets": [duel_victim]}

	# 借刀杀人：找一个射程够到受害者的持械者。
	# 两个目标都得是敌人（引擎会驳回队友），别白扔一张锦囊。
	card = _find_tag(player, "borrow_sword")
	if not card.is_empty() and not _bot_is_ally(bot_id, victim):
		for pid in others:
			if pid == victim or _bot_is_ally(bot_id, pid):
				continue
			var p := engine.get_player(pid)
			if p == null or not p.is_alive:
				continue
			var weapon: Dictionary = p.equipment.get("weapon", {})
			if weapon.is_empty():
				continue
			if p.distance_to(victim, engine.seat_order, engine.players) <= p.attack_range() \
					and not engine._big_dan_blocks(p, target, "attack"):
				return {"card": card, "targets": [pid, victim]}
	# 原定受害者被【Big胆】挡住时，换一个能借刀成功的敌人组合。
	if not card.is_empty():
		var combo := _big_dan_borrow_combo(bot_id, player, others)
		if not combo.is_empty():
			return {"card": card, "targets": combo}

	if target.hand_cards.is_empty() and target.equipment_cards().is_empty():
		return {}

	# 小测
	card = _find_tag(player, "discard")
	if not card.is_empty():
		return {"card": card, "targets": [victim]}

	# 融侨楼废墟：距离 1 以内
	card = _find_tag(player, "steal")
	if not card.is_empty() and player.distance_to(victim, engine.seat_order, engine.players) <= 1:
		return {"card": card, "targets": [victim]}

	return {}


## 陈子谦【Big胆】让原定目标不合法时，换一个不吃这类牌的敌人。
## 按血量从低到高挑（hard 再看手牌数），不消耗 RNG，保证 easy 以外的确定性。
func _big_dan_fallback_victim(bot_id: String, player: GameEngine.PlayerState, tag: String) -> String:
	var candidates: Array[String] = []
	for pid in _bot_foes(bot_id):
		if pid == bot_id or _bot_is_ally(bot_id, pid):
			continue
		var p := engine.get_player(str(pid))
		if p == null or not p.is_alive or p == player:
			continue
		if engine._big_dan_blocks(player, p, tag):
			continue
		candidates.append(str(pid))
	if candidates.is_empty():
		return ""
	candidates.sort_custom(_by_hp_then_hand if is_hard() else _by_hp_asc)
	return str(candidates[0])


## 借刀杀人的备选组合：先按血量挑一个合法受害者，再按座位顺序找持械者。
func _big_dan_borrow_combo(bot_id: String, player: GameEngine.PlayerState,
		others: Array[String]) -> Array[String]:
	var victims: Array[String] = []
	for pid in _bot_foes(bot_id):
		if pid == bot_id or _bot_is_ally(bot_id, pid):
			continue
		var v := engine.get_player(str(pid))
		if v == null or not v.is_alive or v == player:
			continue
		victims.append(str(pid))
	victims.sort_custom(_by_hp_then_hand if is_hard() else _by_hp_asc)
	for victim in victims:
		var vt := engine.get_player(victim)
		for pid in others:
			if pid == victim or pid == player.player_id or _bot_is_ally(bot_id, pid):
				continue
			var p := engine.get_player(pid)
			if p == null or not p.is_alive:
				continue
			if p.equipment.get("weapon", {}).is_empty():
				continue
			if p.distance_to(victim, engine.seat_order, engine.players) > p.attack_range():
				continue
			if engine._big_dan_blocks(p, vt, "attack"):
				continue
			return [pid, victim]
	return [] as Array[String]


## 为一把【肘】挑选合法且合适的目标：点名一个人还是一串人，
## 由引擎的 _attack_max_targets 说了算（【方天画戟】握着最后一张手牌时才给到三名）。
func _bot_attack_targets(bot_id: String, player: GameEngine.PlayerState,
		atk_card: Dictionary) -> Array[String]:
	var ignore_armor := player.has_weapon("青釭剑")
	## 装了【朱雀羽扇】这一刀就是火刀，【藤甲】非但不挡还多烧 1 点，别把他当成打不动。
	var is_fire := player.has_weapon(GameEngine.FIRE_FAN)
	var candidates: Array[String] = []
	for pid in _bot_foes(bot_id):
		var t := engine.get_player(pid)
		if t == null:
			continue
		if engine._big_dan_blocks(player, t, "attack"):
			continue
		# 防具抵消（除非持青釭剑无视）
		if engine._armor_blocks_attack(t, atk_card, ignore_armor, is_fire) != "":
			continue
		if not engine.attack_allowed(player,atk_card,t) or player.distance_to(str(pid),engine.seat_order,engine.players) > engine._effective_attack_range(player,str(pid)):
			continue
		candidates.append(str(pid))
	if candidates.is_empty():
		return []
	var preferred := _bot_pick_victim(bot_id)
	if candidates.has(preferred):
		candidates.erase(preferred)
		candidates.push_front(preferred)
	else:
		candidates.sort_custom(_by_hp_asc)
	var out: Array[String] = []
	for pid in candidates:
		if out.size() >= engine._attack_max_targets(player):
			break
		out.append(str(pid))
	return out


## 出牌阶段的一小步，优先级和整回合版一致：
## 上装备 → 吃大台北 → 锦囊（≤4）→ 出肘（≤5）→ 结束回合。
## 每次只落一张牌，剩下的交给下一个节拍，牌桌才能把动作摊在时间轴上。
func _step_play(bot_id: String, player: GameEngine.PlayerState) -> bool:
	if player.mission_complete and not player.no_skills and not engine._attack_limit_reached(player):
		for held in player.hand_cards:
			if engine.card_tag(held) == "attack":
				for victim in _bot_foes(bot_id):
					if engine.use_skill(bot_id,"会玩",{"target":victim,"cards":[held.card_id]}).success:
						return true
	## easy 档：血线还厚时三成概率直接收手，把出牌机会让出去。
	if difficulty == "easy" and player.hp >= 3 and _rng.randf() < 0.35:
		engine.end_turn(bot_id)
		return true
	if player.hero_name == "星·张子烨" and player.awakened and not player.used_er and player.marks.get("P",0) >= 1 and not player.no_skills:
		engine.use_skill(bot_id,"er",{})
		return true
	if player.hero_name == "黄宇程" and not player.no_skills and player.hp < player.max_hp:
		for held in player.hand_cards:
			if engine.card_color(held) == "black":
				engine.use_skill(bot_id,"天籁之音",{"target":bot_id,"cards":[held.card_id]})
				return true
	if player.hero_name == "张梓昊" and not player.no_skills and _step_stratagems < 2:
		for held in player.hand_cards:
			if engine.card_color(held) == "red" and engine.card_tag(held) != "peach":
				_step_stratagems += 1
				engine.use_skill(bot_id,"可靠",{"cards":[held.card_id]})
				return true
	var equip := _next_equipment(player)
	if not equip.is_empty():
		_play_step(bot_id, equip, [] as Array[String])
		return true

	if player.hp < player.max_hp:
		var yoxi := _find_tag(player, "yoxi", true)
		if not yoxi.is_empty():
			_play_step(bot_id, yoxi, [] as Array[String])
			return true
		var peach := _find_tag(player, "peach", true)
		if not peach.is_empty():
			_play_step(bot_id, peach, [] as Array[String])
			return true

	if _step_stratagems < 4:
		var pick := _bot_stratagem_play(bot_id, player)
		if not pick.is_empty():
			_step_stratagems += 1
			var targets: Array[String] = []
			for x in (pick["targets"] as Array):
				targets.append(str(x))
			## 打不出去就别再碰锦囊了，和整回合版那个 break 一个意思；
			## 逐步驱动没有循环可退，只能把计数直接推到上限。
			if not _play_step(bot_id, pick["card"], targets):
				_step_stratagems = 4
			return true

	## 出肘：张飞【咆哮】/诸葛连弩不限次数，其余打出一把就到头。
	if _step_attacks < 5:
		var atk := _find_tag(player,"attack")
		if engine._attack_limit_reached(player):
			atk = {}
			for held in player.hand_cards:
				if engine.card_tag(held) == "attack" and not _bot_attack_targets(bot_id,player,held).is_empty():
					atk = held
					break
		if not atk.is_empty():
			var victims := _bot_attack_targets(bot_id, player, atk)
			if not victims.is_empty():
				_step_attacks += 1
				if not _play_step(bot_id, atk, victims):
					_step_attacks = 5
				return true

	## 手里没有【肘】才轮到蛇矛：正常一张牌换一肘，蛇矛要两张，能省就省。
	if _step_attacks < 5 and engine.zhangba_ready(player):
		var pair := _zhangba_pair(player)
		var victim2 := _zhangba_target(bot_id, player, pair)
		if not pair.is_empty() and victim2 != "":
			_step_attacks += 1
			var ids: Array[String] = [victim2]
			if not bool(engine.use_zhangba(bot_id, pair, ids).get("success", false)):
				_step_attacks = 5
			return true

	engine.end_turn(bot_id)
	return true


## 这张牌留在手里的价值：【丈八蛇矛】先烧掉最没用的两张。
func _zhangba_cost(card: Dictionary) -> int:
	match GameEngine.card_tag(card):
		"weapon", "armor", "horse_plus", "horse_minus":
			## 装备到这一步还没装出去（多半是射程外没机会或同类已上身），占手牌最亏。
			return 0
		"attack", "dodge", "peach":
			## 进攻、防身、救命，这三样最后才动。
			return 3
		"nullification":
			return 3
		_:
			return 1


## 蛇矛该弃的两张手牌 id；不足两张返回空数组。
func _zhangba_pair(player: GameEngine.PlayerState) -> Array[int]:
	var out: Array[int] = []
	var left: Array[int] = []
	for i in player.hand_cards.size():
		left.append(i)
	while out.size() < 2 and not left.is_empty():
		var best := 0
		for i in left.size():
			if _zhangba_cost(player.hand_cards[left[i]]) < _zhangba_cost(player.hand_cards[left[best]]):
				best = i
		out.append(int(player.hand_cards[left[best]].get("card_id", -1)))
		left.remove_at(best)
	return out if out.size() == 2 else ([] as Array[int])


## 蛇矛这肘打给谁：和 `_bot_attack_targets` 一个思路，只是黑色与否看那两张牌。
func _zhangba_target(bot_id: String, player: GameEngine.PlayerState,
		pair: Array[int]) -> String:
	if pair.is_empty():
		return ""
	var both_black := true
	for cid in pair:
		var card := _find_hand_by_id(player, cid)
		if card.is_empty():
			return ""
		if GameEngine.card_color(card) != "black":
			both_black = false
	var candidates: Array[String] = []
	for pid in _bot_foes(bot_id):
		var t := engine.get_player(pid)
		if t == null:
			continue
		if engine._big_dan_blocks(player, t, "attack"):
			continue
		if t.has_armor("藤甲") or (both_black and t.has_armor("仁王盾")):
			continue
		if player.distance_to(str(pid), engine.seat_order, engine.players) > player.attack_range():
			continue
		candidates.append(str(pid))
	if candidates.is_empty():
		return ""
	var preferred := _bot_pick_victim(bot_id)
	if candidates.has(preferred):
		return preferred
	candidates.sort_custom(_by_hp_asc)
	return str(candidates[0])


func _find_hand_by_id(player: GameEngine.PlayerState, card_id: int) -> Dictionary:
	for card in player.hand_cards:
		if int(card.get("card_id", -1)) == card_id:
			return card
	return {}


## 替机器人打出一张牌，返回有没有打出去。打失败的牌拉黑到回合结束：
## 逐步驱动没有 break 可退，不拉黑就会拿着同一张牌原地打转。
func _play_step(bot_id: String, card: Dictionary, targets: Array[String]) -> bool:
	var cid := int(card.get("card_id", -1))
	var ok := bool(engine.play_card(bot_id, cid, targets).get("success", false))
	if not ok:
		_step_failed[cid] = true
	return ok


## 弃掉超出上限的手牌（保留前 limit 张），触发回合结束。
func _discard_excess(bot_id: String) -> void:
	var player := engine.get_player(bot_id)
	if player == null:
		return
	var limit := player.hand_limit()
	if player.hand_cards.size() <= limit:
		engine.end_turn(bot_id)
		return
	var ids: Array = []
	if is_hard():
		## hard 按「留牌价值」弃：闪/桃/无懈最后动，重复装备和锦囊先扔；
		## normal/easy 仍按原顺序从尾巴弃（金标准不碰）。
		var pool: Array = []
		for i in player.hand_cards.size():
			pool.append({"id": int(player.hand_cards[i].get("card_id", -1)),
					"v": _keep_value(player.hand_cards[i])})
		pool.sort_custom(_keep_value_asc)
		for i in range(player.hand_cards.size() - limit):
			ids.append(int(pool[i]["id"]))
	else:
		for i in range(limit, player.hand_cards.size()):
			ids.append(int(player.hand_cards[i].get("card_id", -1)))
	engine.discard_to_limit(bot_id, ids)


func _keep_value_asc(a: Dictionary, b: Dictionary) -> bool:
	return int(a["v"]) < int(b["v"])


## 手牌留着的价值：越大越该留。闪/桃/无懈是命根子，装备和锦囊容易打出去。
func _keep_value(card: Dictionary) -> int:
	match GameEngine.card_tag(card):
		"peach":
			return 5
		"dodge", "nullification":
			return 4
		"attack":
			return 3
		_:
			return 2


# ---------------------------------------------------------------------------
# 给真人看的「提示」：只算不打
# ---------------------------------------------------------------------------

## 建议这一手怎么打（单机「提示」按钮用）。返回：
## {"text": 给玩家看的一句话, "card_id": 建议点的手牌, "targets": [建议点的人]}
## 复用机器人自己的判断（_find_tag / _bot_stratagem_play / _bot_attack_targets），
## 区别只是不执行、也不动 _step_* 配额——连点几次不会把建议算乱。
func suggest_for(pid: String) -> Dictionary:
	var player := engine.get_player(pid)
	if player == null or not player.is_alive:
		return {}
	var pa: Dictionary = engine.pending_action
	## await_play 只是「轮到你出牌」的标记，不是要你应答的请求，按出牌给建议。
	if not pa.is_empty() and str(pa.get("type", "")) != "await_play":
		var asked := pid if pa.get("type")=="await_competition" and pid in pa.waiting else _asked_player(pa)
		if asked == pid:
			return _suggest_response(pid, pa)
	if str(engine.current_player_id) != pid or engine.turn_phase != GameEngine.TurnPhase.PLAY:
		return {}
	var equip := _next_equipment(player)
	if not equip.is_empty():
		return _suggest_play(equip, [], "装【%s】" % _card_name(equip))
	if player.hp < player.max_hp:
		var peach := _find_tag(player, "peach", true)
		if not peach.is_empty() and player.hp <= 1:
			return _suggest_play(peach, [], "吃【%s】把血补回来" % _card_name(peach))
	var pick := _bot_stratagem_play(pid, player)
	if not pick.is_empty():
		var tgt: Array[String] = []
		for x in (pick["targets"] as Array):
			tgt.append(str(x))
		var say := "用【%s】" % _card_name(pick["card"])
		if not tgt.is_empty():
			say += "，点 %s" % _names_of(tgt)
		return _suggest_play(pick["card"], tgt, say)
	if not engine._attack_limit_reached(player):
		var atk := _find_tag(player, "attack")
		if not atk.is_empty():
			var victims := _bot_attack_targets(pid, player, atk)
			if not victims.is_empty():
				return _suggest_play(atk, victims, "对 %s 出【%s】" % [_names_of(victims), _card_name(atk)])
	if engine.zhangba_ready(player):
		var pair := _zhangba_pair(player)
		var victim := _zhangba_target(pid, player, pair)
		if not pair.is_empty() and victim != "":
			return {"text": "用【丈八蛇矛】把两张牌当【肘】打给 %s" % _name_of(victim),
					"card_id": -1, "targets": [victim]}
	return {"text": "这手没什么可出的，结束回合吧", "card_id": -1, "targets": []}


func _suggest_play(card: Dictionary, targets: Array[String], text: String) -> Dictionary:
	return {"text": text, "card_id": int(card.get("card_id", -1)), "targets": targets}


## 正在被问的人是队列头那位（各请求字段不一样，统一收在这）。
func _asked_player(pa: Dictionary) -> String:
	match str(pa.get("type", "")):
		"await_dodge":
			return str(pa.get("target", ""))
		"await_borrow_sword", "await_weapon_choice", "await_axe_discard", "await_pick_card":
			return str(pa.get("player", ""))
		"await_fanjian", "await_duel":
			return str(pa.get("target", "")) if str(pa.get("type", "")) == "await_fanjian" else str(pa.get("current", ""))
		"await_qin", "await_skill":
			return str(pa.get("player", ""))
		"await_nullify", "await_peach":
			var q: Array = pa.get("ask_queue", [])
			return str(q[0]) if not q.is_empty() else ""
		"await_aoe":
			var q2: Array = pa.get("queue", [])
			return str(q2[0]) if not q2.is_empty() else ""
		"await_harvest":
			return str(pa.get("picker", ""))
		"await_play":
			return str(pa.get("player", ""))
	return ""


## 被请求时给一句应付建议（出哪张 / 不出）。
func _suggest_response(pid: String, pa: Dictionary) -> Dictionary:
	var player := engine.get_player(pid)
	if player == null:
		return {}
	match str(pa.get("type", "")):
		"await_dodge":
			for card in player.hand_cards:
				if engine._can_use_as_dodge(player, card):
					return _suggest_play(card, [], "打出【%s】" % _card_name(card))
			return {"text": "手里没有能当【闪】的牌，只能硬吃", "card_id": -1, "targets": []}
		"await_peach":
			var peach := _find_tag(player, "peach")
			if not peach.is_empty():
				return _suggest_play(peach, [], "出【%s】救人" % _card_name(peach))
			return {"text": "手里没桃，只能看着他倒", "card_id": -1, "targets": []}
		"await_aoe":
			var tag := str(pa.get("trick_tag", "barbarian"))
			for card in player.hand_cards:
				if tag == "barbarian" and engine._can_use_as_attack(player, card):
					return _suggest_play(card, [], "打出【%s】挡下【跑操】" % _card_name(card))
				if tag == "archery" and engine._can_use_as_dodge(player, card):
					return _suggest_play(card, [], "打出【%s】挡下【月考】" % _card_name(card))
			return {"text": "没有能挡的牌，只能掉血", "card_id": -1, "targets": []}
		"await_competition":
			return {"text":"暗选【肘】或【闪】，双方锁定后同时公开","card_id":-1,"targets":[]}
		"await_duel":
			for card in player.hand_cards:
				if engine._can_use_as_attack(player, card):
					return _suggest_play(card, [], "打出【%s】接【垫脚】" % _card_name(card))
			return {"text": "没有【肘】可出，认输这一下", "card_id": -1, "targets": []}
		"await_nullify":
			var card := _find_tag(player, "nullification")
			if not card.is_empty() and _trick_hurts(pid, pa):
				return _suggest_play(card, [], "用【%s】拆掉这张锦囊" % _card_name(card))
			return {"text": "这张锦囊对你不痛不痒，无懈攥着别动", "card_id": -1, "targets": []}
		"await_borrow_sword":
			var victim := engine.get_player(str(pa.get("victim", "")))
			if victim != null and engine._big_dan_blocks(player, victim, "attack"):
				return {"text": "【Big胆】挡着，打不了 %s，只能交出武器" % victim.name,
						"card_id": -1, "targets": []}
			for card in player.hand_cards:
				if engine._can_use_as_attack(player, card):
					return _suggest_play(card, [], "打出【%s】留下武器" % _card_name(card))
			return {"text": "没有【肘】可出，武器保不住了", "card_id": -1, "targets": []}
		"await_fanjian":
			return {"text": "花色是纯猜的，随便挑一个", "card_id": -1, "targets": []}
		"await_weapon_choice":
			if str(pa.get("weapon", "")) == "贯石斧" and player.hand_cards.size() >= 3:
				return {"text": "手里牌够多，用【贯石斧】的重击", "card_id": -1, "targets": []}
			return {"text": "不付这个代价，省下牌", "card_id": -1, "targets": []}
		"await_pick_card":
			var opts: Array = pa.get("options", [])
			var best: Dictionary = {}
			var best_score := 99
			for opt in opts:
				if bool(opt.get("hidden", false)):
					continue
				var s := _pick_score(opt)
				if s < best_score:
					best_score = s
					best = opt
			if not best.is_empty():
				return {"text": "拿这张：%s" % str(best.get("name", "牌")), "card_id": int(best.get("card_id", -1)), "targets": []}
			return {"text": "暗牌，随便挑一张", "card_id": -1, "targets": []}
		"await_harvest":
			var pool: Array = pa.get("pool", [])
			var value := {"大台北": 5, "肘": 4, "闪": 3, "烦死了": 4, "底盘": 4, "垫脚": 3,
				"跑操": 3, "月考": 3, "小测": 3, "融侨楼废墟": 3, "借刀杀人": 2,
				"放假": 2, "家委会": 2, "音游": 3, "直升机": 1}
			var top: Dictionary = {}
			var top_score := -1
			for c in pool:
				var sc := int(value.get(str(c.get("name", "")), 1))
				if sc > top_score:
					top_score = sc
					top = c
			if not top.is_empty():
				return {"text": "摸这张：%s" % str(top.get("name", "牌")), "card_id": int(top.get("card_id", -1)), "targets": []}
		"await_axe_discard":
			var spare: Array = []
			for c in player.hand_cards:
				if not (engine.card_tag(c) in ["peach", "nullification"]):
					spare.append(str(c.get("name", "")))
			return {"text": "弃最不打紧的：" + _join(spare.slice(0, 2)), "card_id": -1, "targets": []}
	return {}


func _card_name(card: Dictionary) -> String:
	return str(card.get("name", "牌"))


func _name_of(pid: String) -> String:
	var p := engine.get_player(pid)
	return p.name if p != null else pid


func _names_of(pids: Array[String]) -> String:
	var out: Array[String] = []
	for pid in pids:
		out.append(_name_of(pid))
	return _join(out)


func _join(names: Array) -> String:
	var parts := PackedStringArray()
	for n in names:
		parts.append(str(n))
	return "、".join(parts)


func _bot_respond_qin(bot_id: String) -> void:
	## 陈子谦自己选：血少时先保命（失效），血够就吃伤害+月考反打。
	var me := engine.get_player(bot_id)
	var choice := "cancel"
	if me != null and me.hp >= 3:
		choice = "accept"
	engine.respond_qin(bot_id, choice)
