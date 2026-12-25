## 规则块：TurnRules（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。
##
## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。
## 改函数签名时记得同步 game_engine.gd 里的转发壳。
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）


func _init(engine) -> void:
	e = engine


func _start_turn() -> void:
	## START 阶段：重置每回合标记，随后判定、摸牌进入 PLAY。
	var player = e.current_player()
	if player == null:
		return
	player.attack_used = 0
	player.zhiheng_used = false
	player.zhouji_used = false
	player.rende_used = false
	player.fanjian_used = false
	player.no_draw = false
	player.no_skills = false
	e._lin_snapshot(player)
	## 【延时锦囊】：挂上去后每回合开始 -1，归零那回合摸三张。
	if player.delayed_draw > 0:
		player.delayed_draw -= 1
		if player.delayed_draw == 0:
			e.draw_cards(player.player_id, 3)
			e._log("%s 的【延时锦囊】生效：摸 3 张牌" % player.name)
	e.turn_phase = e.TurnPhase.START
	e._log("=== 第 %d 回合：%s(%s) ===" % [e.turn_number, player.name, player.hero_name])

	e._judge_phase()


func _judge_phase() -> void:
	## JUDGE 阶段：依次结算判定区里的延时锦囊，判完进入摸牌阶段。
	var player = e.current_player()
	if player == null or not player.is_alive:
		return
	e.turn_phase = e.TurnPhase.JUDGE
	if player.judge_area.is_empty():
		e._draw_phase()
		return
	e._judge_next(player)


func _judge_next(player: PlayerState) -> void:
	## 判定区最前面那张牌的判定。判定牌翻开后进弃牌堆，
	## 延时锦囊本身按牌义销毁（直升机命中）或下家转交（未命中）。
	if e.phase != e.GamePhase.PLAYING:
		return
	if player == null or not player.is_alive or player.judge_area.is_empty():
		e._draw_phase()
		return
	var card: Dictionary = player.judge_area[0]
	var judged = e._take_deck_card()
	if judged.is_empty():
		player.judge_area.pop_front()
		e._to_discard(card)
		e._log("%s 的【%s】无牌可判，置入弃牌堆" % [player.name, str(card.get("name", ""))])
		e._judge_next(player)
		return
	if e.animate_judges and e.card_tag(card) in ["indulgence", "lightning"]:
		# 锁定真实判定牌，暂不移除锦囊、写结果日志、置入弃牌堆或引发响应。
		e._judge_serial += 1
		e._judge_draw = judged
		e.judge_elapsed = 0.0
		e.pending_action = {"type": "judge_roll", "seq": e._judge_serial,
				"suit": int(judged["suit"]), "number": int(judged.get("number", 0)),
				"trick_name": str(card.get("name", ""))}
		return
	reveal_judge(player, judged)


func reveal_judge(player: PlayerState, judged: Dictionary) -> void:
	var card: Dictionary = player.judge_area.pop_front()
	e._to_discard(judged)
	var tag = e.card_tag(card)
	e._log("%s 的【%s】判定：%s" % [player.name, str(card.get("name", "")), e.card_label(judged)])

	## 音游/直升机在判定生效前给一次【烦死了】的机会：只要桌上有一个人攥着，
	## 就把结果挂起来问一圈；问完再回到 _apply_judge_effect 收尾。
	if (tag == "indulgence" or tag == "lightning") \
			and not e._nullify_ask_order("").is_empty():
		e._open_judge_nullify(player, card, judged, tag)
		return
	e._apply_judge_effect(player, card, judged, tag)


func _apply_judge_effect(player: PlayerState, card: Dictionary, judged: Dictionary, tag: String) -> void:
	## 判定结果落地：音游决定跳不跳出牌阶段，直升机决定打不打 3 点。
	if e.phase != e.GamePhase.PLAYING:
		return
	if player == null or not player.is_alive:
		e._to_discard(card)
		e._judge_next(player)
		return
	if tag == "indulgence":
		e._to_discard(card)
		var suit := int(judged.get("suit", -1))
		match suit:
			CardData.Suit.HEARTS:
				e._log("【音游】判定红桃：PERFECT！%s 本回合不受影响" % player.name)
			CardData.Suit.DIAMONDS:
				player.no_draw = true
				e._log("【音游】判定方块：GREAT！%s 本回合不能摸牌" % player.name)
			CardData.Suit.SPADES:
				player.no_skills = true
				e._log("【音游】判定黑桃：GOOD！%s 本回合不能使用技能" % player.name)
			CardData.Suit.CLUBS:
				e._log("【音游】判定梅花：BAD！%s 跳过回合并失去 1 点体力" % player.name)
				player.hp -= 1
				e._log("%s 失去 1 点体力（%d/%d）" % [player.name, player.hp, player.max_hp])
				if player.hp <= 0:
					e._handle_dying(player, null, {"type": "skip_turn"})
					return
				e._skip_rest_of_turn(player)
				return
		e._judge_next(player)
		return

	if tag == "lightning":
		var suit = int(judged.get("suit", -1))
		var number = int(judged.get("number", 0))
		if suit == CardData.Suit.SPADES and number >= 2 and number <= 9:
			e._to_discard(card)
			e._log("判定为黑桃 %d，【直升机】对 %s 造成 3 点雷电伤害" % [number, player.name])
			# 先挂上 await_judge，濒死求大台北结算完才能继续判后面的牌
			e.pending_action = {"type": "await_judge", "player": player.player_id}
			e._deal_damage(null, player, 3, {})
			if e.phase != e.GamePhase.PLAYING or e._pending_type() == "await_peach":
				return
			e.pending_action = {}
			if not player.is_alive:
				return
			e._judge_next(player)
			return
		# 未命中：整张牌原封不动交给下家的判定区
		var next_id = e._next_alive_after(player.player_id)
		if next_id == "":
			e._to_discard(card)
			e._log("已无人可接手，【直升机】置入弃牌堆")
		else:
			var next_player: PlayerState = e.players[next_id]
			next_player.judge_area.append(card)
			e._log("判定未触发，【直升机】交给 %s" % next_player.name)
		e._judge_next(player)
		return

	# 不是延时锦囊（不该出现在判定区）：直接弃置
	e._to_discard(card)
	e._judge_next(player)


func _next_alive_after(pid: String) -> String:
	## 座位顺序上下一位存活玩家（含回绕），没人存活时返回空串。
	var n = e.seat_order.size()
	if n == 0:
		return ""
	var idx = e.seat_order.find(pid)
	if idx < 0:
		idx = 0
	for step in range(1, n + 1):
		var candidate = str(e.seat_order[(idx + step) % n])
		var p: PlayerState = e.players.get(candidate)
		if p != null and p.is_alive:
			return candidate
	return ""


func _draw_phase() -> void:
	## 摸 2 张（周瑜【英姿】摸 3），随后进入出牌阶段。
	var player = e.current_player()
	if player == null:
		return
	if player.no_draw:
		e._log("%s 受【音游】判定影响，本回合不能摸牌" % player.name)
		e._enter_play()
		return
	var count = 2
	if player.hero_name == "周瑜":
		count = 3
		e._log("%s 发动【英姿】，摸 3 张牌" % player.name)
	e.draw_cards(player.player_id, count)
	e._enter_play()


func _enter_play() -> void:
	## 进入出牌阶段；被【音游】判中的玩家直接跳过出牌，走结束回合流程。
	e.turn_phase = e.TurnPhase.PLAY
	e._back_to_play()


func _back_to_play() -> void:
	## 结算链结束后回到当前玩家的出牌窗口。
	e._clear_resolving_cards()
	if e.phase != e.GamePhase.PLAYING or e.current_player_id == "":
		e.pending_action = {}
		return
	var player = e.current_player()
	if player == null or not player.is_alive or player.is_dying:
		# 回合主人已阵亡/濒死：交由死亡/求大台北流程处理轮转
		e.pending_action = {}
		return
	e.pending_action = {"type": "await_play", "player": e.current_player_id}


func _chain_finished() -> void:
	## 一次伤害/锦囊结算链结束后的统一出口：
	## 若已插入濒死求大台北或游戏结束，则不恢复出牌窗口。
	if e.phase != e.GamePhase.PLAYING:
		e.pending_action = {}
		return
	if e._pending_type() == "await_peach":
		return
	if e._any_dying():
		# 防御：结算链被打断导致求大台北窗口丢失，这里补发求大台北
		e.pending_action = {}
		for p in e.players.values():
			if p.is_dying:
				e._handle_dying(p, null)
				return
		return
	e.pending_action = {}
	var cp = e.current_player()
	if cp == null or not cp.is_alive:
		# 回合主人已阵亡：轮转下一位
		e._advance_turn()
		return
	e._back_to_play()


func _any_dying() -> bool:
	for p in e.players.values():
		if p.is_dying:
			return true
	return false


func end_turn(pid: String) -> Dictionary:
	## 结束出牌：进入弃牌阶段（克己可跳过），随后轮转下一位存活玩家。
	if e.phase != e.GamePhase.PLAYING:
		return e._fail("游戏未在进行中")
	if e._blocking_pending():
		return e._fail("请先处理当前待响应的操作")
	if e._any_dying():
		return e._fail("还有角色处于濒死状态，请先结算求大台北")
	if pid != e.current_player_id:
		return e._fail("还没到你的回合")
	var player = e.current_player()
	if player == null or not player.is_alive:
		return e._fail("玩家不存在或已阵亡")
	if e.turn_phase != e.TurnPhase.PLAY:
		return e._fail("当前阶段不能结束回合")

	e.pending_action = {}
	e._clear_resolving_cards()
	## 【兵王】出牌阶段结束：扣在别人武器上的牌收回。
	e._return_bingwang()
	## 【真的在卖弱】回合结束：还回手牌、摘掉标记。
	e._resolve_weak(player)
	## 【古一中…】本回合结束，快照作废。
	e._lin_clear(player)
	# 【克己】吕蒙：本回合未使用【肘】则跳过弃牌阶段
	if player.hero_name == "吕蒙" and player.attack_used == 0 \
			and player.hand_cards.size() > player.hand_limit():
		e._log("%s 发动【克己】，跳过弃牌阶段" % player.name)
		e._finish_turn()
		return e._ok("克己：已跳过弃牌阶段")

	if player.hand_cards.size() > player.hand_limit():
		e.turn_phase = e.TurnPhase.DISCARD
		var over = player.hand_cards.size() - player.hand_limit()
		e._log("%s 进入弃牌阶段，需弃置 %d 张" % [player.name, over])
		return e._ok("请弃置 %d 张牌" % over)

	e._finish_turn()
	return e._ok("回合结束")


func discard_to_limit(pid: String, card_ids: Array) -> Dictionary:
	## 弃牌阶段：弃置指定手牌，直到不超过手牌上限。
	if e.phase != e.GamePhase.PLAYING:
		return e._fail("游戏未在进行中")
	var player: PlayerState = e.players.get(pid)
	if player == null:
		return e._fail("玩家不存在")
	if pid != e.current_player_id or e.turn_phase != e.TurnPhase.DISCARD:
		return e._fail("当前不需要弃牌")
	if card_ids.is_empty():
		return e._fail("请选择要弃置的手牌")
	## 一次点几张都收，但只按需要的那几张算：多选的留在手里，不算弃过头。
	var need = maxi(0, player.hand_cards.size() - player.hand_limit())
	if need == 0:
		## 已经在上限之内：这一句不该被当成「你没牌可弃」的错误。
		return e._ok("手牌未超出上限，无需弃置")
	var moved = 0
	for cid in card_ids:
		if moved >= need:
			break
		var card = e._find_hand_card(player, int(cid))
		if not card.is_empty():
			e._discard_hand_card(player, card)
			moved += 1
	if moved == 0:
		return e._fail("手牌中没有这些牌")
	if player.hand_cards.size() > player.hand_limit():
		# 允许 UI 逐张弃牌：已弃置的牌生效，返回剩余需弃置数量
		var left = player.hand_cards.size() - player.hand_limit()
		e._log("%s 弃置 %d 张，还需弃置 %d 张" % [player.name, moved, left])
		return e._ok("还需弃置 %d 张" % left)
	e._log("%s 弃牌完毕，保留 %d 张" % [player.name, player.hand_cards.size()])
	e._finish_turn()
	return e._ok("弃牌完成")


func _skip_rest_of_turn(player: PlayerState) -> void:
	## 跳过当前回合（音游梅花）：与正常结束回合保持同样的收尾清理，然后轮转。
	e.pending_action = {}
	e._clear_resolving_cards()
	e._return_bingwang()
	e._resolve_weak(player)
	e._lin_clear(player)
	e._finish_turn()


func _finish_turn() -> void:
	## END 阶段：触发回合结束效果（当前无）并轮转。
	var player = e.current_player()
	if player != null:
		player.no_draw = false
		player.no_skills = false
	e.turn_phase = e.TurnPhase.END
	e._bingwang.clear()
	e._advance_turn()


## 【兵王】出牌阶段结束：把扣在别人武器上的牌还给原主人。
func _return_bingwang() -> void:
	for target_pid in e._bingwang.keys():
		var rec: Dictionary = e._bingwang[target_pid]
		var owner: PlayerState = e.players.get(str(rec.get("owner", "")))
		if owner != null:
			for card in rec.get("cards", []):
				owner.hand_cards.append(card)
			var tname := "？"
			if e.players.has(str(target_pid)):
				tname = (e.players.get(str(target_pid)) as PlayerState).name
			e._log("%s 收回了扣在 %s 武器上的牌" % [owner.name, tname])
	e._bingwang.clear()


## 【真的在卖弱】：带「弱」标记的人回合结束，把整手牌交给林慕远，然后摘标记。
func _resolve_weak(player: PlayerState) -> void:
	if player == null or player.weak_marks <= 0:
		return
	var lin: PlayerState = null
	for pid in e.seat_order:
		var p: PlayerState = e.players[pid]
		if p.hero_name == "神·林慕远" and p.is_alive:
			lin = p
			break
	if lin == null:
		player.weak_marks = 0
		return
	var moved: Array = player.hand_cards.duplicate()
	for card in moved:
		player.hand_cards.erase(card)
		lin.hand_cards.append(card)
	player.weak_marks = 0
	e._log("%s 的「弱」标记结算：%d 张手牌交给 %s" % [player.name, moved.size(), lin.name])


## 【古一中…】：回合开始时手牌 ≤ 体力，就把「原有手牌」记下来（摸牌阶段前）。
func _lin_snapshot(player: PlayerState) -> void:
	player.lin_origin_ids.clear()
	if player.hero_name != "神·林慕远":
		return
	if player.hand_cards.size() <= player.hp:
		for card in player.hand_cards:
			player.lin_origin_ids.append(int(card.get("card_id", -1)))


## 回合结束清空快照。
func _lin_clear(player: PlayerState) -> void:
	player.lin_origin_ids.clear()


func _advance_turn() -> void:
	## 移动到下一位存活玩家的回合。
	e._clear_resolving_cards()
	if e.phase != e.GamePhase.PLAYING:
		return
	var alive = e._alive_ids()
	if alive.is_empty():
		e._check_win()
		return
	var idx = e.seat_order.find(e.current_player_id)
	if idx < 0:
		idx = 0
	# 沿座位号顺序找下一位存活者（含回绕）
	var n = e.seat_order.size()
	for step in range(1, n + 1):
		var pid = e.seat_order[(idx + step) % n]
		var p: PlayerState = e.players[pid]
		if p.is_alive:
			e.current_player_id = pid
			break
	e.turn_number += 1
	## 【般一】锁定技：回合外神·薛祺畅的手牌少于 3 张时补到 3 张。
	for pid in e._alive_ids():
		if str(pid) == e.current_player_id:
			continue
		var p: PlayerState = e.players[pid]
		if p != null and p.hero_name == "神·薛祺畅" and p.hand_cards.size() < 3:
			e.draw_cards(str(pid), 3 - p.hand_cards.size())
	e._check_win()
	if e.phase == e.GamePhase.PLAYING:
		e._start_turn()
