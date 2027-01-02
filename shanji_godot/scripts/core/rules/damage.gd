## 规则块：DamageRules（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。
##
## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。
## 改函数签名时记得同步 game_engine.gd 里的转发壳。
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）


func _init(engine) -> void:
	e = engine


func _detach_card(player: PlayerState, card: Dictionary) -> bool:
	## 将一张牌从玩家手牌或装备区移出（不放入弃牌堆，去向由调用方决定）。
	var idx = player.hand_cards.find(card)
	if idx != -1:
		player.hand_cards.remove_at(idx)
		e._check_lianying(player)
		return true
	for slot in e.EQUIP_SLOTS:
		var eq: Dictionary = player.equipment.get(slot, {})
		if not eq.is_empty() and int(eq.get("card_id", -1)) == int(card.get("card_id", -1)):
			player.equipment[slot] = {}
			e._after_armor_lost(player, eq)
			return true
	return false


func respond_peach(pid: String, play: bool, card_id: int = -1) -> Dictionary:
	## await_peach 响应：轮询求大台北队列。打出【大台北】使濒死者体力 +1，
	## 体力回到 1 以上则获救；队列耗尽仍 <=0 则阵亡。
	if e._pending_type() != "await_peach":
		return e._fail("当前没有濒死求大台北")
	var pa = e.pending_action
	var queue: Array = pa.get("ask_queue", [])
	if queue.is_empty() or pid != str(queue[0]):
		return e._fail("还没轮到你出大台北")
	var dying: PlayerState = e.players.get(str(pa.get("dying", "")))
	if dying == null:
		e.pending_action = {}
		return e._fail("求大台北对象异常")

	if play:
		var saver: PlayerState = e.players.get(pid)
		if saver == null or not saver.is_alive:
			return e._fail("玩家不存在")
		var card = e._find_hand_card(saver, card_id)
		if card.is_empty() or not e._is_peach_card(saver, card):
			return e._fail("你没有【大台北】")
		e.play_response(saver, card)
		e._heal_player(dying, 1, saver)
		e._log("%s 对 %s 使用【大台北】（濒死者体力 %d）" % [saver.name, dying.name, dying.hp])
		if dying.hp >= 1:
			e.change_favor(saver,dying,3)
			e._rescue_dying(dying, pa)
			return e._ok("%s 被救回" % dying.name)
		if not e._holds_peach(pid):
			queue.pop_front()
		if queue.is_empty():
			after_rescue_attempts(dying,pa)
			return e._ok("常规求救结束")
		return e._ok("继续求大台北")

	queue.pop_front()
	if queue.is_empty():
		after_rescue_attempts(dying,pa)
		return e._ok("常规求救结束")
	return e._ok("放弃出大台北")


func _rescue_dying(dying: PlayerState, peach_pa: Dictionary) -> void:
	## 濒死者获救：清除濒死标记，尝试恢复被 await_peach 打断的结算链。
	dying.is_dying = false
	e._events.recover_material(dying,peach_pa.get("resume",{}))
	e._log("%s 脱离濒死状态" % dying.name)
	if not dying.no_skills and dying.hero_name == "陈子谦" and not dying.jiuzu_used:
		dying.jiuzu_ready = true
		e._jiuzu_parent = peach_pa.get("resume", {})
		e.pending_action = {"type":"await_skill","skill":"朕要诛你九族","player":dying.player_id}
		return
	## 【kamisama】：脱离濒死状态后摸一张牌。
	if not dying.no_skills and dying.hero_name == "神·薛祺畅":
		e.draw_cards(dying.player_id, 1)
	e.pending_action = {}
	resume_rescue(peach_pa.get("resume", {}))


func resume_rescue(resume: Dictionary) -> void:
	e.pending_action = {}
	match str(resume.get("type", "")):
		"competition_end":
			e._competition.finish(resume)
		"favor_request":
			e._events.request_card(resume)
		"qin_exam":
			resume_exam(resume)
		"jiuzu":
			e._skills.continue_jiuzu(resume)
		"await_aoe":
			e.pending_action = resume
			e._aoe_advance(resume)
		"await_duel":
			var a: PlayerState = e.players.get(str(resume.get("current", "")))
			var b: PlayerState = e.players.get(str(resume.get("other", "")))
			if a != null and b != null and a.is_alive and b.is_alive:
				e.pending_action = resume
			else:
				e._back_to_play()
		"await_nullify":
			e.pending_action = resume
			e._prune_nullify_queue(resume)
		"await_judge":
			# 直升机把人劈进濒死又被救回：接着判判定区里剩下的牌
			e._judge_next(e.current_player())
		"skip_turn":
			e.current_player().flipped_skips = true
			# 【音游】梅花：判定的回合主人扣血进濒死，救回后直接跳过本回合
			e._return_bingwang()
			e._lin_clear(e.current_player())
			e._finish_turn()
		"attack_chain":
			# 这一刀还没结算完就被求桃打断：救回来接着砍剩下的目标
			var chain: Dictionary = resume.get("pa", {})
			if bool(resume.get("weapon", false)):
				e._weapon_continue(chain, str(resume.get("msg", "")))
			else:
				e._advance_attack(chain, str(resume.get("msg", "")))
		_:
			e._back_to_play()


func _deal_damage(source: PlayerState, target: PlayerState, amount: int, cause_card: Dictionary = {},
		is_fire: bool = false, ignore_armor: bool = false, resume: Dictionary = {}) -> void:
	## 造成伤害入口：扣血 -> 濒死流程或受击技能（奸雄/刚烈）。
	## 藤甲是火攻的靶子：烧它多 1 点，但【青釭剑】那一路连这个便宜也不给。
	if target == null or not target.is_alive or amount <= 0:
		return
	if e.card_tag(cause_card) == "competition":
		if e._competition.immune(target,cause_card):
			e._log("%s 免疫【%s】伤害" % [target.name,cause_card.name])
			return
		if source != null and not source.no_skills and source.hero_name == "陈日炫" and cause_card.name == "物竞":
			amount += 1
	var hit: bool = (e.card_tag(cause_card) == "attack" or resume.get("type") == "attack_chain") and e._pending_type()!="await_duel"
	if hit and e.ignores_attack(target,cause_card):
		e._log("%s 免疫本次肘伤害" % target.name)
		return
	if hit and source != null and not source.no_skills:
		var subject := CardData.variant_of(cause_card)
		if (source.hero_name in ["叶飞扬","林昊"] and subject == "理") or (source.hero_name == "黄宇程" and subject == "文"):
			amount += 1
		if source.hero_name == "余嘉星":
			var chain: Dictionary = resume.get("pa",resume.get("prior",{}).get("pa",{}))
			var snapshot: Dictionary = chain.get("godfather",{}).get(target.player_id,{})
			amount += int(snapshot.get("bonus",int(source.hp <= target.hp and source.distance_to(target.player_id,e.seat_order,e.players)<=2)))
		if source.hero_name == "余力钧" and source.awakened and e.equipment_color(source) == "black":
			amount += 1
		if source.pen_active:
			amount += 1
	if is_fire and not ignore_armor and target.has_armor("藤甲"):
		amount += 1
		e._log("%s 的【藤甲】遇火，伤害 +1" % target.name)
	# 【白银狮子】锁定技：每次受到的伤害最多 1 点
	if target.has_armor("白银狮子") and amount > 1:
		amount = 1
		e._log("%s 的【白银狮子】使本次伤害减为 1 点" % target.name)
	## 【kamisama】锁定技：神·薛祺畅受到的伤害视为 1 点。
	if source != null and not source.no_skills and source.hero_name == "王熠" and source.hp == 1 and hit:
		amount += 1
		e._log("%s 的【意志力】使本次伤害 +1" % source.name)
	if not target.no_skills and target.hero_name == "神·薛祺畅" and amount > 1:
		amount = 1
		e._log("%s 的【kamisama】将本次伤害视为 1 点" % target.name)
	## 【把你做成冰冰冰】：陈子谦手里有「秦」时，【肘】打中他可以弃 1 个「秦」二选一。
	if not target.no_skills and target.hero_name == "陈子谦" and target.qin_marks > 0 \
			and e.card_tag(cause_card) == "attack" \
			and not bool(resume.get("qin_accept", false)) \
			and not bool(resume.get("qin_none", false)) \
			and not bool((resume.get("pa", {}) as Dictionary).get("qin_checked", false)) \
			and (e.pending_action.is_empty() \
					or String(e.pending_action.get("type", "")) == "await_dodge"):
		e.pending_action = {
			"type": "await_qin",
			"player": target.player_id,
			"source": source.player_id if source != null else "",
			"card": cause_card,
			"amount": amount,
			"resume": resume,
		}
		return
	## 战绩统计：伤害来源记入造成伤害（个人档案用）。
	if target.shield > 0:
		var lost := mini(amount,target.shield)
		target.shield -= lost
		target.marks["损失护甲"] = int(target.marks.get("损失护甲",0)) + lost
		amount -= lost
		if amount <= 0:
			return
	if source != null:
		source.damage_dealt += amount
		if resume.get("type") == "competition_end":
			resume.dealt = true
	if source != null and source != target and not source.no_skills:
		if source.hero_name == "星·张子烨":
			e.gain_mark(source,"P",amount)
		if source.hero_name == "叶宸哲":
			e.gain_mark(source,"米",2)
		if source.hero_name == "余嘉星" and source.distance_to(target.player_id,e.seat_order,e.players) > 1:
			source.distant_damage += amount
	if target.hero_name == "叶宸哲":
		e.gain_mark(target,"米",2)
	if resume.get("pa",{}).has("protected"):
		resume.pa.taken = amount
		if e.pending_action.has("protected"):
			e.pending_action.taken = amount
	if e._pending_type() in ["await_duel","await_aoe","await_competition"]:
		e._events.assist_done(e.pending_action,target,amount)
	target.hp -= amount
	e.change_favor(source,target,-1)
	e._log("%s 受到 %d 点伤害（%d/%d）" % [target.name, amount, target.hp, target.max_hp])
	## 【真的在卖弱】：林慕远受伤后给伤害来源一个「弱」标记。
	if not target.no_skills and target.hero_name == "神·林慕远" and source != null and source.is_alive:
		source.weak_marks += 1
		e._log("%s 的【真的在卖弱】给 %s 贴了一个「弱」标记" % [target.name, source.name])
	## 【把你做成冰冰冰】：造成 1 点 -> 1 个「秦」；受到 1 点 -> 1 个「秦」。
	if source != null and not source.no_skills and source.hero_name == "陈子谦":
		source.qin_marks += amount
		e._log("%s 获得 %d 个「秦」标记（共 %d 个）"
				% [source.name, amount, source.qin_marks])
	if not target.no_skills and target.hero_name == "陈子谦":
		target.qin_marks += amount
		e._log("%s 获得 %d 个「秦」标记（共 %d 个）"
				% [target.name, amount, target.qin_marks])
	## 【意志力】：王熠没满血时每造成 1 点伤害摸 1 张牌。
	if source != null and source.is_alive and not source.no_skills and source.hero_name == "王熠" \
			and source.hp < source.max_hp:
		e.draw_cards(source.player_id, amount)
		e._log("%s 的【意志力】摸 %d 张牌" % [source.name, amount])
	if e.phase != e.GamePhase.PLAYING:
		e._check_win()
		return
	if target.hp <= 0:
		if e._pending_type()=="await_duel" and e.pending_action.has("recover"):
			resume["recover"] = e.pending_action.recover
			resume["material_id"] = e.pending_action.material_id
		e._handle_dying(target, source, resume)
	else:
		var duel: Dictionary = e.pending_action if e._pending_type()=="await_duel" else {}
		e._trigger_damage_skills(source, target, cause_card, resume)
		if not duel.is_empty():
			e._events.recover_material(target,duel)


func _trigger_damage_skills(source: PlayerState, target: PlayerState, cause_card: Dictionary,
		resume: Dictionary = {}) -> void:
	## 受击反馈类技能。一次伤害只触发一个技能（与原 Python 逻辑一致）。
	if not target.no_skills and target.hero_name == "曹操" and cause_card.get("card_id",-1)>=0:
		# 【奸雄】：获得造成伤害的牌
		var cid = int(cause_card.get("card_id", -1))
		for i in e.discard_pile.size():
			if int(e.discard_pile[i].get("card_id", -1)) == cid:
				var card: Dictionary = e.discard_pile[i]
				e.discard_pile.remove_at(i)
				e._mark_resolving_kept(card)
				target.hand_cards.append(card)
				e.on_hand_gain(target,1)
				e._log("%s 发动【奸雄】，获得【%s】" % [target.name, str(card.get("name", ""))])
				break
	elif not target.no_skills and target.hero_name == "司马懿" and source != null and source.is_alive:
		# 【反馈】：获得伤害来源的一张牌（自动随机取手牌，无手牌则取装备）
		e._log("%s 发动【反馈】" % target.name)
		var stolen: Dictionary = {}
		if not source.hand_cards.is_empty():
			stolen = source.hand_cards[e._rng.randi_range(0, source.hand_cards.size() - 1)]
		else:
			var src_equip = source.equipment_cards()
			if not src_equip.is_empty():
				stolen = src_equip[e._rng.randi_range(0, src_equip.size() - 1)]
		if not stolen.is_empty() and e._detach_card(source, stolen):
			target.hand_cards.append(stolen)
			e.on_hand_gain(target,1)
			e._log("%s 获得 %s 的一张牌" % [target.name, source.name])
	elif target.hero_name == "夏侯惇" and source != null and source.is_alive:
		# 【刚烈】：判定不为红桃则来源弃两张手牌，不足则受 1 点伤害
		e._log("%s 发动【刚烈】" % target.name)
		var judge = e._take_deck_card()
		if judge.is_empty():
			return
		e._record_play(target.player_id, [judge], [], "reveal", false)
		e._to_discard(judge)
		e._log("判定牌：%s（%s）" % [str(judge.get("name", "")), e.card_color(judge)])
		if int(judge.get("suit", -1)) == CardData.Suit.HEARTS:
			e._log("判定为红桃，【刚烈】未生效")
			return
		if source.hand_cards.size() >= 2:
			var take = source.hand_cards.slice(0, 2)
			for card in take:
				e._discard_hand_card(source, card)
			e.record_discard(source, take)
			e._log("%s 弃置两张手牌" % source.name)
		else:
			source.hp -= 1
			e._log("%s 手牌不足，受到 1 点伤害" % source.name)
			if source.hp <= 0:
				e._handle_dying(source, target, resume)


func _holds_peach(pid: String) -> bool:
	## 手里有没有一张能救人的【大台北】。
	var p: PlayerState = e.players.get(pid)
	if p == null:
		return false
	for card in p.hand_cards:
		if e._is_peach_card(p, card):
			return true
	return false


## 求大台北的询问链：濒死者在前，其余按座位序，且只问手里真有大台北的人。
## 把打不出牌的人也排进队列，等于让整桌等他一个人点一下「不出」——
## 和无懈/闪/垫脚同一原理（见 _nullify_ask_order、_has_dodge_answer）。
func _peach_ask_order(dying_pid: String) -> Array[String]:
	var ids: Array[String] = []
	if e._holds_peach(dying_pid):
		ids.append(dying_pid)
	for i in e.seat_order.size():
		var pid: String = e.seat_order[(e.seat_order.find(dying_pid)+i)%e.seat_order.size()]
		if pid != dying_pid and e.players[pid].is_alive and e._holds_peach(pid):
			ids.append(pid)
	return ids


func _handle_dying(player: PlayerState, source: PlayerState, resume: Dictionary = {}) -> void:
	## 濒死流程：挂起 await_peach，按 濒死者 -> 其余存活者 顺序求大台北。
	## 当前结算链（如 AoE 队列）快照到 resume，获救/死亡后恢复。
	## 伤害那一路会自己交代尾巴（见 _attack_chain_resume），没交代才快照现场。
	if not player.is_alive or player.hp > 0:
		return
	player.is_dying = true
	e._log("💀 %s 进入濒死状态！" % player.name)
	## 【kamisama】：进入濒死状态时摸一张牌。
	if not player.no_skills and player.hero_name == "神·薛祺畅":
		e.draw_cards(player.player_id, 1)
		e._log("%s 的【kamisama】摸一张牌" % player.name)
	var queue = e._peach_ask_order(player.player_id)
	var expected := mini(1,player.max_hp-player.hp)
	if player.pen_active and not player.no_skills:
		expected = 0
		queue.clear()
		e._log("预计回复 0，跳过无效的大台北救援")
	var snap: Dictionary = resume
	if snap.is_empty() and not e.pending_action.is_empty() and e._pending_type() != "await_peach":
		snap = e.pending_action.duplicate(true)
	var source_id = source.player_id if source != null else ""
	if queue.is_empty():
		# 空队列和全部放弃共用同一结算入口。
		after_rescue_attempts(player, {"source":source_id,"resume":snap})
		return
	e.pending_action = {
		"type": "await_peach",
		"dying": player.player_id,"expected_heal":expected,
		"source": source_id,  # 补发求大台北时来源未知
		"ask_queue": queue,
		"resume": snap,
	}


# 只注册已裁定的技能。回调返回 true 表示需要等待玩家答复。
var rescue_hooks := {"替代":{}, "自救":{}}


func after_rescue_attempts(dying: PlayerState, state: Dictionary) -> void:
	if not dying.is_alive or e.phase!=e.GamePhase.PLAYING:
		return
	if not state.has("windows"):
		state.windows = []
		for stage in ["替代","自救"]:
			for seat in e.seat_order:
				for skill in rescue_hooks[stage]:
					state.windows.append([stage,seat,skill])
	while not state.windows.is_empty() and dying.hp<=0:
		var step: Array = state.windows.pop_front()
		var actor: PlayerState = e.players[step[1]]
		if not actor.is_alive or actor.no_skills:
			continue
		var hook: Callable = rescue_hooks[step[0]][step[2]]
		if hook.call(actor,dying,state):
			return
		if not dying.is_alive or e.phase!=e.GamePhase.PLAYING:
			return
	if dying.hp>0:
		_rescue_dying(dying,state)
	else:
		_finish_death(dying,state)


func _finish_death(dying: PlayerState, peach_pa: Dictionary) -> void:
	## 求大台北失败：正式死亡，揭示身份，处理赏罚与胜负，再恢复结算链。
	dying.is_alive = false
	dying.is_dying = false
	if dying.player_id == e.current_player_id:
		e._return_bingwang()
		dying.wang_active = false
	dying.hp = 0
	for token in dying.jun:
		e._to_discard(token)
	dying.jun.clear()
	e.pending_action = {}
	e._log("%s 阵亡！身份：%s" % [dying.name, e.ROLE_NAMES.get(dying.role, "")])

	var source_id = str(peach_pa.get("source", ""))
	var killer: PlayerState = e.players.get(source_id) if source_id != "" else null

	if not e.brawl_mode and not e.team_mode:
		if dying.role == e.Role.REBEL and killer != null and killer.is_alive:
			# 击杀反贼：奖摸三张
			e.draw_cards(killer.player_id, 3)
			e._log("%s 击杀反贼，摸三张牌" % killer.name)
		elif dying.role == e.Role.LOYALIST and killer != null and killer.role == e.Role.LORD:
			# 主公杀忠臣：弃光全部手牌与装备
			e.record_discard(killer, killer.hand_cards + killer.equipment_cards())
			for card in killer.hand_cards.duplicate():
				e._to_discard(card)
			killer.hand_cards = []
			for slot in e.EQUIP_SLOTS:
				var old: Dictionary = killer.equipment.get(slot, {})
				if not old.is_empty():
					e._to_discard(old)
					killer.equipment[slot] = {}
					e._after_armor_lost(killer, old)
			e._log("主公杀了忠臣！%s 弃置所有手牌和装备" % killer.name)

	# 死者牌入库
	e.record_discard(dying, dying.hand_cards + dying.judge_area + dying.equipment_cards())
	for card in dying.hand_cards:
		e._to_discard(card)
	dying.hand_cards = []
	for card in dying.judge_area:
		e._to_discard(card)
	dying.judge_area = []
	for slot in e.EQUIP_SLOTS:
		var old: Dictionary = dying.equipment.get(slot, {})
		if not old.is_empty():
			e._to_discard(old)
			dying.equipment[slot] = {}

	e._events.restore(dying)
	e._check_win()
	if e.phase != e.GamePhase.PLAYING:
		return

	# 恢复被打断的结算链 / 轮转
	var resume: Dictionary = peach_pa.get("resume", {})
	if dying.player_id == e.current_player_id and resume.get("type") not in ["jiuzu","await_aoe","qin_exam"]:
		# 回合主人阵亡：直接轮转下一位
		e._advance_turn()
		return
	match str(resume.get("type", "")):
		"competition_end":
			e._competition.finish(resume)
		"favor_request":
			e._events.request_card(resume)
		"qin_exam":
			resume_exam(resume)
		"jiuzu":
			e._skills.continue_jiuzu(resume)
		"await_aoe":
			e.pending_action = resume
			e._aoe_advance(resume)
		"await_duel":
			var a: PlayerState = e.players.get(str(resume.get("current", "")))
			var b: PlayerState = e.players.get(str(resume.get("other", "")))
			if a != null and b != null and a.is_alive and b.is_alive:
				# 垫脚双方均存活：继续垫脚（pending 保持 resume 不动）
				if e.pending_action.is_empty():
					e.pending_action = resume
				e._log("垫脚继续，轮到 %s" % a.name)
			else:
				e._back_to_play()
		"await_nullify":
			e.pending_action = resume
			e._prune_nullify_queue(resume)
		"attack_chain":
			# 这一刀砍死了人，剩下的目标还得照砍
			var chain: Dictionary = resume.get("pa", {})
			if bool(resume.get("weapon", false)):
				e._weapon_continue(chain, str(resume.get("msg", "")))
			else:
				e._advance_attack(chain, str(resume.get("msg", "")))
		_:
			e._back_to_play()


func _check_win() -> void:
	## 死亡后胜负判定：
	## 大乱斗：只剩 1 人（或 0 人）即结束；
	## 2V2：任意一方主公阵亡 -> 另一方胜；
	## 身份局：主公阵亡 -> 反贼胜（内奸独活则内奸胜）；
	##          反贼+内奸全部阵亡 -> 主忠胜。
	if e.phase != e.GamePhase.PLAYING:
		return
	var alive = e._alive_ids()

	if e.brawl_mode:
		if alive.size() <= 1:
			e.phase = e.GamePhase.FINISHED
			e.pending_action = {}
			if alive.size() == 1:
				e.winner_id = alive[0]
				e.winner_team = "%s 获胜" % e.players[alive[0]].name
			else:
				e.winner_team = "平局"
			e._log("=== %s ===" % e.winner_team)
		return

	var lord: PlayerState = e.players.get(e.lord_player_id) if e.lord_player_id != "" else null
	if e.team_mode:
		## 2V2：任意一方主公阵亡即终局，另一方获胜。
		for team in e.team_lords.keys():
			var lord_pid = str(e.team_lords[team])
			var team_lord: PlayerState = e.players.get(lord_pid)
			if team_lord != null and team_lord.is_alive:
				continue
			e.phase = e.GamePhase.FINISHED
			e.pending_action = {}
			var other = 1 - int(team)
			e.winner_id = str(e.team_lords.get(other, ""))
			e.winner_team = e.TEAM_NAMES[other]
			e._log("=== %s 获胜！%s 主公 %s 阵亡 ===" % [e.TEAM_NAMES[other],
					e.TEAM_NAMES[int(team)], e.players[lord_pid].name])
			return
		return

	if lord == null or not lord.is_alive:
		e.phase = e.GamePhase.FINISHED
		e.pending_action = {}
		# 内奸最后存活则内奸胜
		if alive.size() == 1 and e.players[alive[0]].role == e.Role.RENEGADE:
			e.winner_id = alive[0]
			e.winner_team = "内奸"
			e._log("=== %s（内奸）获胜！ ===" % e.players[alive[0]].name)
		else:
			e.winner_team = "反贼"
			e._log("=== 反贼获胜！ ===")
		return

	var rebels_alive = false
	var renegade_alive = false
	for pid in alive:
		match e.players[pid].role:
			e.Role.REBEL:
				rebels_alive = true
			e.Role.RENEGADE:
				renegade_alive = true
	if not rebels_alive and not renegade_alive:
		e.phase = e.GamePhase.FINISHED
		e.pending_action = {}
		e.winner_team = "主忠"
		e._log("=== 主公与忠臣获胜！ ===")


func respond_qin(pid: String, choice: String) -> Dictionary:
	## 【冰冰冰】询问的应答：cancel = 弃 1 秦让这刀失效；accept = 吃伤害并视为使用【月考】。
	var pa: Dictionary = e.pending_action
	if str(pa.get("type", "")) != "await_qin" or str(pa.get("player", "")) != pid:
		return e._fail("当前没有等待你处理的【冰冰冰】")
	var qin: PlayerState = e.players.get(pid)
	if qin == null or not qin.is_alive or qin.qin_marks <= 0:
		return e._fail("没有「秦」标记")
	if choice != "cancel" and choice != "accept" and choice != "none":
		return e._fail("无效的选择")

	## 出牌阶段先问的这一路：见 attack.gd 的 pre_dodge 分支。
	## 弃秦 → 这刀直接作废；不吃秦 → 回到正常的【闪】流程；
	## 吃伤害 → 扣秦、吃伤害、反手【月考】，然后继续下一位目标。
	if String(pa.get("stage", "")) == "pre_dodge":
		var dodge_pa: Dictionary = pa.get("pre_dodge_pa", {})
		e.pending_action = {}
		var atk: PlayerState = e.players.get(str(pa.get("source", "")))
		if choice == "cancel":
			qin.qin_marks -= 1
			e._log("%s 弃 1 个「秦」，令这张【肘】失效" % qin.name)
			return e._advance_attack(dodge_pa, "%s 的【肘】被【冰冰冰】抵消" % qin.name)
		if choice == "none":
			dodge_pa["qin_checked"] = true
			return e._open_dodge(dodge_pa, "等待 %s 响应【闪】" % qin.name)
		qin.qin_marks -= 1
		e._log("%s 弃 1 个「秦」，接受这张【肘】的伤害并视为使用【月考】" % qin.name)
		return accept_qin(atk,qin,pa,e._attack_chain_resume(dodge_pa,"弃秦反击"))

	var resume: Dictionary = pa.get("resume", {})
	if choice == "none":
		## 不弃秦：正常吃这一刀，也不发月考。
		e.pending_action = {}
		var src: PlayerState = e.players.get(str(pa.get("source", "")))
		e._log("%s 选择不弃「秦」，正常承受这张【肘】" % qin.name)
		var none_resume: Dictionary = resume.duplicate(true)
		none_resume["qin_none"] = true
		e._deal_damage(src, qin, int(pa.get("amount", 1)),
				pa.get("card", {}), false, false, none_resume)
		if e.phase != e.GamePhase.PLAYING or e._pending_type() == "await_peach":
			return e._ok("已承受伤害")
		## 伤害结算可能因濒死/阵亡恢复过链条；只有 pending 真的空了才由这里续上。
		if not e.pending_action.is_empty():
			return e._ok("已承受伤害")
		return _resume_after_qin(resume, "%s 选择不弃「秦」，承受了这张【肘】" % qin.name)
	qin.qin_marks -= 1
	e.pending_action = {}
	var source: PlayerState = e.players.get(str(pa.get("source", "")))
	if choice == "cancel":
		e._log("%s 弃 1 个「秦」，令这张【肘】失效（剩 %d 个）"
				% [qin.name, qin.qin_marks])
		return _resume_after_qin(resume, "%s 的【肘】被【冰冰冰】抵消" % qin.name)
	e._log("%s 弃 1 个「秦」，接受这张【肘】的伤害并视为使用【月考】" % qin.name)
	return accept_qin(source,qin,pa,resume)


func accept_qin(source: PlayerState, qin: PlayerState, pa: Dictionary, prior: Dictionary) -> Dictionary:
	var after := {"type":"qin_exam","qin_accept":true,"player":qin.player_id,"prior":prior}
	var dodge: Dictionary = pa.get("pre_dodge_pa",{})
	e._deal_damage(source,qin,int(pa.get("amount",1)),pa.get("card",{}),dodge.get("is_fire",false),dodge.get("ignore_armor",false),after)
	if e.phase == e.GamePhase.PLAYING and qin.is_alive and not qin.is_dying and e.pending_action.is_empty():
		resume_rescue(after)
	return e._ok("已承伤")


func resume_exam(state: Dictionary) -> void:
	var qin: PlayerState = e.players[state.player]
	if not qin.is_alive or qin.no_skills:
		resume_rescue(state.prior)
		return
	var virtual := {"card_id":-1,"suit":-1,"number":0,"card_type":CardData.CardType.STRATAGEM,
			"kind":CardData.StratagemKind.ARCHERY,"name":"月考"}
	e._trick.start_group(qin,virtual,"archery",state.prior)


func _resume_after_qin(resume: Dictionary, msg: String) -> Dictionary:
	## 【冰冰冰】在伤害入口挂起时，原攻击链存在 resume 里；
	## 选择完毕后必须接着推进（借刀杀人的那一刀就是从这里回到出牌窗口的）。
	e.pending_action = {}
	match str(resume.get("type", "")):
		"attack_chain":
			var chain: Dictionary = resume.get("pa", {})
			if bool(resume.get("weapon", false)):
				return e._weapon_continue(chain, str(resume.get("msg", msg)))
			return e._advance_attack(chain, str(resume.get("msg", msg)))
		"await_aoe":
			e.pending_action = resume
			e._aoe_advance(resume)
			return e._ok(msg)
		"await_duel":
			var a: PlayerState = e.players.get(str(resume.get("current", "")))
			var b: PlayerState = e.players.get(str(resume.get("other", "")))
			if a != null and b != null and a.is_alive and b.is_alive:
				e.pending_action = resume
			else:
				e._back_to_play()
			return e._ok(msg)
		"await_nullify":
			e.pending_action = resume
			e._prune_nullify_queue(resume)
			return e._ok(msg)
		_:
			e._chain_finished()
			return e._ok(msg)
