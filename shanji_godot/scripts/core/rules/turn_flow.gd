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
	player.gifted = false
	player.play_index = 0
	player.extra_play = 0
	player.flipped_skips = false
	player.costs.erase("团结铜鞋")
	if player.face_down:
		player.face_down = false
		e._log("%s 翻回正面并跳过本回合" % player.name)
		_skip_rest_of_turn(player)
		return
	player.attack_used = 0
	player.zhiheng_used = false
	player.zhouji_used = false
	player.rende_used = false
	player.fanjian_used = false
	player.no_draw = false
	player.no_skills = false
	if not player.no_skills and player.hero_name == "星·张子烨" and player.awakened and player.marks.get("P",0) > 0:
		player.marks["P"] -= 1
		player.pen_active = true
		e._log("%s 的【Pen】生效" % player.name)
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
	var tag: String = e.card_tag(card)
	if tag in ["indulgence", "lightning"] and not e._nullify_ask_order("").is_empty():
		e._open_judge_nullify(player, card, {}, tag)
		return
	reveal_next(player)


func reveal_next(player: PlayerState) -> void:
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
		e.pending_action = {"type": "judge_roll", "seq": e._judge_serial, "card": judged.duplicate(),
				"suit": int(judged["suit"]), "number": int(judged.get("number", 0)),
				"trick_name": str(card.get("name", ""))}
		return
	reveal_judge(player, judged)


func reveal_judge(player: PlayerState, judged: Dictionary) -> void:
	var card: Dictionary = player.judge_area.pop_front()
	var tag = e.card_tag(card)
	e._log("%s 的【%s】判定：%s" % [player.name, str(card.get("name", "")), e.card_label(judged)])
	if tag == "indulgence" and player.hero_name == "林俊熙" and not player.no_skills and not player.jun.is_empty():
		e.pending_action = {"type":"await_skill","skill":"还是音游达人哟～♡","player":player.player_id,
				"card":card, "judged":judged}
		return
	e._to_discard(judged)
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
				e._log("【音游】判定方块：GREAT！%s 跳过摸牌阶段" % player.name)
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
		var next_id := ""
		for step in range(1,e.seat_order.size()):
			var seat: String = e.seat_order[(e.seat_order.find(player.player_id)+step)%e.seat_order.size()]
			if e.players[seat].is_alive and not e._judge_area_has(e.players[seat],"lightning"):
				next_id = seat
				break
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
		e._log("%s 受【音游】判定影响，跳过摸牌阶段" % player.name)
		e._enter_play()
		return
	if not player.no_skills and player.granted_skills.has("周P"):
		e.pending_action = {"type":"await_skill","player":player.player_id,"skill":"周P"}
		return
	complete_draw(player,false)


func complete_draw(player: PlayerState, less: bool) -> void:
	var count := 2
	if less:
		count -= 1
		player.extra_play = 1
		e._log("%s 发动【周P】，少摸一张并追加出牌阶段" % player.name)
	if player.hero_name == "周瑜" or (player.hero_name == "张启杰" and not player.no_skills) or (player.pen_active and not player.no_skills):
		count += 1
	e.draw_cards(player.player_id, count)
	if player.hero_name == "神·张启杰" and not player.no_skills and player.max_hp < 9:
		var suits := {}
		var taken := 0
		while true:
			var card: Dictionary = e._take_deck_card()
			if card.is_empty():
				break
			player.hand_cards.append(card)
			taken += 1
			e._log("【恶氚怼獐】翻开 %s" % e.card_label(card))
			if suits.has(card.suit):
				break
			suits[card.suit] = true
		e.on_hand_gain(player,taken)
		player.max_hp += taken
	e._enter_play()


func _enter_play() -> void:
	## 进入出牌阶段；被【音游】判中的玩家直接跳过出牌，走结束回合流程。
	var player = e.current_player()
	player.play_index += 1
	player.demanded = false
	player.used_er = false
	player.wang_active = player.hero_name == "王熠" and not player.no_skills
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
	if player.aiwan_target != "":
		var other: PlayerState = e.players.get(player.aiwan_target)
		player.aiwan_target = ""
		if other != null and other.is_alive:
			e.pending_action = {"type":"await_skill","skill":"爱玩","player":player.player_id,"target":other.player_id}
			return
	if player.gather_after:
		player.gather_after = false
		e.pending_action = {"type":"await_skill","skill":"专注","player":player.player_id}
		return
	if player.hero_name == "星·张子烨" and not player.awakened and not player.no_skills and player.marks.get("P",0) >= 3 and player.max_hp > 1 and not player.marks.get("已询问",false):
		player.marks["已询问"] = true
		e.pending_action = {"type":"await_skill","skill":"PenBeater","player":player.player_id}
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
	if player.extra_play > 0 and player.play_index == 1:
		player.extra_play = 0
		e._log("%s 进入第二个出牌阶段" % player.name)
		_enter_play()
		return e._ok("继续出牌")
	player.wang_active = false
	## 【古一中…】本回合结束，快照作废。
	e._lin_clear(player)
	# 【克己】吕蒙：本回合未使用【肘】则跳过弃牌阶段
	if player.hero_name == "吕蒙" and player.attack_used == 0 \
			and player.hand_cards.size() > player.hand_limit():
		e._log("%s 发动【克己】，跳过弃牌阶段" % player.name)
		e._finish_turn()
		return e._ok("克己：已跳过弃牌阶段")

	e.turn_phase = e.TurnPhase.DISCARD
	if player.hand_cards.size() > player.hand_limit():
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
	var discarded := []
	for cid in card_ids:
		if discarded.size() >= need:
			break
		var card = e._find_hand_card(player, int(cid))
		if not card.is_empty():
			e._discard_hand_card(player, card)
			discarded.append(card)
	var moved := discarded.size()
	if moved == 0:
		return e._fail("手牌中没有这些牌")
	e.record_discard(player, discarded)
	if player.hand_cards.size() > player.hand_limit():
		# 允许 UI 逐张弃牌：已弃置的牌生效，返回剩余需弃置数量
		var left = player.hand_cards.size() - player.hand_limit()
		e._log("%s 弃置 %d 张，还需弃置 %d 张" % [player.name, moved, left])
		return e._ok("还需弃置 %d 张" % left)
	e._log("%s 弃牌完毕，保留 %d 张" % [player.name, player.hand_cards.size()])
	e._finish_turn()
	return e._ok("弃牌完成")


func _skip_rest_of_turn(player: PlayerState) -> void:
	player.flipped_skips = true
	## 跳过当前回合（音游梅花）：与正常结束回合保持同样的收尾清理，然后轮转。
	e.pending_action = {}
	e._clear_resolving_cards()
	e._return_bingwang()
	e._lin_clear(player)
	e._finish_turn()


func _finish_turn() -> void:
	## END 阶段：触发回合结束效果（当前无）并轮转。
	var player = e.current_player()
	if player != null:
		player.bonus_limit = 0
		player.used_er = false
		player.pen_active = false
		player.marks.erase("已询问")
		player.marks.erase("智")
		if not player.flipped_skips and player.hero_name == "林韩戈" and not player.no_skills and player.hand_cards.size() < player.hp:
			e.draw_cards(player.player_id,1)
		if not player.flipped_skips:
			for seat in e.seat_order:
				var owner: PlayerState = e.players[seat]
				if owner.is_alive and owner.hero_name == "陈冠融":
					e.change_favor(owner,player,1)
		if player.hero_name == "余嘉星":
			if not player.flipped_skips and not player.no_skills:
				player.max_hp += player.distant_damage
			player.distant_damage = 0
		if not player.flipped_skips:
			e._resolve_weak(player)
		for seat in e.seat_order:
			e.players[seat].out_sources.clear()
		player.no_draw = false
		player.no_skills = false
	e.turn_phase = e.TurnPhase.END
	e._bingwang.clear()
	e._advance_turn()


## 【兵王】出牌阶段结束，扣置牌交给武器持有者。
func _return_bingwang() -> void:
	for target_pid in e._bingwang.keys():
		var rec: Dictionary = e._bingwang[target_pid]
		var recipient: PlayerState = e.players.get(str(target_pid))
		for card in rec.get("cards", []):
			if recipient != null and recipient.is_alive:
				recipient.hand_cards.append(card)
			else:
				e._to_discard(card)
		if recipient != null and recipient.is_alive:
			e.on_hand_gain(recipient,rec.cards.size())
			e._events.balance(rec.cards.size())
			e._log("%s 收回【兵王】扣置的牌" % recipient.name)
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
	e.on_hand_gain(lin,moved.size())
	e._check_lianying(player)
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
	e.round_seats.erase(e.current_player_id)
	for id in e.round_seats.duplicate():
		if not alive.has(id):
			e.round_seats.erase(id)
	if e.round_seats.is_empty():
		e.round_number += 1
		e.round_seats.assign(alive)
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
		if p != null and not p.no_skills and p.hero_name == "神·薛祺畅" and p.hand_cards.size() < 3:
			e.draw_cards(str(pid), 3 - p.hand_cards.size())
	e._check_win()
	if e.phase == e.GamePhase.PLAYING:
		e._start_turn()
