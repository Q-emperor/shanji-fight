## 规则块：SkillRules（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。
##
## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。
## 改函数签名时记得同步 game_engine.gd 里的转发壳。
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）


func _init(engine) -> void:
	e = engine


func use_skill(pid: String, skill_name: String, params: Dictionary = {}) -> Dictionary:
	## 主动技统一入口。当前实现：仁德（params: target + cards）、制衡（cards）、
	## 苦肉、反间（target，那张手牌由引擎随机抽）；
	## 奸雄/刚烈/反馈等在受伤时自动结算，不走这个入口。
	if skill_name == "竞赛选择":
		return e._competition.choose(pid,params)
	if skill_name == "神模式":
		if e._pending_type() == "await_competition":
			return e._fail("竞赛期间不能切换神模式")
		var owner: PlayerState = e.players.get(pid)
		if owner == null or owner.no_skills or not owner.is_alive or owner.hero_name != "神·薛祺畅" or typeof(params.get("on")) != TYPE_BOOL:
			return e._fail("当前无法切换神模式")
		e.shen_by_seat[pid] = params.on
		return e._ok("已切换神模式")
	if skill_name == "秦响应":
		return e.respond_qin(pid, str(params.get("choice","none")))
	if skill_name == "响应技能":
		return answer(pid, params)
	if e.phase != e.GamePhase.PLAYING or e._blocking_pending():
		return e._fail("当前无法使用技能")
	var player: PlayerState = e.players.get(pid)
	if player == null or not player.is_alive:
		return e._fail("玩家不存在")
	if pid != e.current_player_id or e.turn_phase != e.TurnPhase.PLAY:
		return e._fail("只能在你的出牌阶段使用技能")
	if player.no_skills:
		return e._fail("【音游】判定影响：本回合不能使用技能")

	match skill_name:
		"还要学数学呢":
			return e._competition.use_record(player,params)
		"皮梭","皮梭王","天才高松灯","好感度":
			return e._events.activate(player,skill_name,params)
		"想玩":
			var cards = params.get("cards",[])
			if not cards is Array or cards.size()!=1 or player.hero_name!="刘晓珲":
				return e._fail("请选择一张黑色手牌")
			var ids: Array[String] = [str(params.get("target",""))]
			return e.play_card(pid,int(cards[0]),ids,"想玩")
		"会玩":
			var ids = params.get("cards",[])
			if not ids is Array or ids.size() != 1 or typeof(ids[0]) not in [TYPE_INT,TYPE_FLOAT]:
				return e._fail("请选择一张肘")
			var targets: Array[String] = [str(params.get("target",""))]
			return e.play_card(pid,int(ids[0]),targets,"会玩")
		"天籁之音", "可靠", "gal高手":
			return play_hero_skill(player,skill_name,params)
		"er":
			if player.hero_name != "星·张子烨" or not player.awakened or player.used_er or player.marks.get("P",0) < 1:
				return e._fail("尚未觉醒、已经使用或没有足够的 P")
			player.marks["P"] -= 1
			player.used_er = true
			player.bonus_limit += 1
			e._log("%s 发动【er】，手牌上限 +1，距离 -1" % player.name)
			return e._ok("发动 er")
		"制衡":
			return e._use_zhiheng(player, params)
		"苦肉":
			return e._use_kurou(player)
		"仁德":
			return e._use_rende(player, params)
		"反间":
			return e._use_fanjian(player, params)
		"肘击":
			return e._use_zhouji(player, params)
		"诛九族":
			return e._use_jiuzu(player)
		_:
			return e._fail("【%s】不是可主动发动的技能" % skill_name)


func _use_zhiheng(player: PlayerState, params: Dictionary) -> Dictionary:
	## 【制衡】孙权：出牌阶段限一次，弃任意张手牌并摸等量的牌。
	if player.hero_name != "孙权":
		return e._fail("只有孙权可以制衡")
	if player.zhiheng_used:
		return e._fail("本回合已经使用过【制衡】")
	var card_ids: Array = params.get("cards", [])
	if card_ids.is_empty():
		return e._fail("请选择要弃置的牌")
	var dropped := []
	for cid in card_ids:
		var card = e._find_hand_card(player, int(cid))
		if not card.is_empty():
			e._discard_hand_card(player, card)
			dropped.append(card)
	e.record_discard(player, dropped)
	var discarded := dropped.size()
	if discarded == 0:
		return e._fail("没有有效的手牌")
	e.draw_cards(player.player_id, discarded)
	player.zhiheng_used = true
	e._log("%s 发动【制衡】，弃 %d 摸 %d" % [player.name, discarded, discarded])
	return e._ok("制衡：弃 %d 摸 %d" % [discarded, discarded])


func _use_rende(player: PlayerState, params: Dictionary) -> Dictionary:
	## 【仁德】刘备：出牌阶段限一次，将至多两张手牌交给一名其他角色；
	## 给出两张时回复 1 点体力。
	if player.hero_name != "刘备":
		return e._fail("只有刘备可以仁德")
	if player.rende_used:
		return e._fail("本回合已经使用过【仁德】")
	var target_id = str(params.get("target", ""))
	var target: PlayerState = e.players.get(target_id)
	if target == null or not target.is_alive or target_id == player.player_id:
		return e._fail("无效的目标")
	var card_ids: Array = params.get("cards", [])
	if card_ids.is_empty():
		return e._fail("请选择要交给对方的手牌")
	if card_ids.size() > 2:
		return e._fail("仁德每次最多交给对方 2 张手牌")
	var moved = 0
	for cid in card_ids:
		var card = e._find_hand_card(player, int(cid))
		if not card.is_empty():
			player.hand_cards.erase(card)
			target.hand_cards.append(card)
			moved += 1
	if moved == 0:
		return e._fail("没有有效的手牌")
	e.on_hand_gain(target,moved)
	player.rende_used = true
	e._log("%s 发动【仁德】，交给 %s %d 张手牌" % [player.name, target.name, moved])
	if moved >= 2 and player.hp < player.max_hp:
		e._heal_player(player, 1, player)
		e._log("%s 仁德满两张，回复 1 点体力（%d/%d）" % [player.name, player.hp, player.max_hp])
		e._check_lianying(player)
	return e._ok("仁德：交给 %s %d 张牌" % [target.name, moved])


func _use_fanjian(player: PlayerState, params: Dictionary) -> Dictionary:
	## 【反间】周瑜：交出一张手牌让另一名角色猜花色，猜错受 1 点伤害。
	## 那张牌由系统随机抽，连周瑜自己都不知道是哪张：赌的是猜的人。
	if player.hero_name != "周瑜":
		return e._fail("只有周瑜可以反间")
	if player.fanjian_used:
		return e._fail("本回合已经使用过【反间】")
	var target_id = str(params.get("target", ""))
	var target: PlayerState = e.players.get(target_id)
	if target == null or not target.is_alive or target_id == player.player_id:
		return e._fail("无效的目标")
	if player.hand_cards.is_empty():
		return e._fail("手里没有牌可以交出去")
	player.fanjian_used = true
	var card: Dictionary = player.hand_cards[randi() % player.hand_cards.size()]
	e._log("%s 对 %s 发动【反间】" % [player.name, target.name])
	e.pending_action = {
		"type": "await_fanjian",
		"source": player.player_id,
		"target": target.player_id,
		"card": card,
	}
	return e._ok("等待 %s 猜测花色" % target.name)


func _use_kurou(player: PlayerState) -> Dictionary:
	## 【苦肉】黄盖：失去 1 点体力摸 2 张；若因此濒死则进入求大台北。
	if player.hero_name != "黄盖":
		return e._fail("只有黄盖可以苦肉")
	player.hp -= 1
	e._log("%s 发动【苦肉】" % player.name)
	if player.hp <= 0:
		e._handle_dying(player, player)
		return e._ok("苦肉后进入濒死")
	e.draw_cards(player.player_id, 2)
	return e._ok("苦肉：摸 2 张牌")


func _use_zhouji(player: PlayerState, params: Dictionary) -> Dictionary:
	## 【肘击】余鑫：出牌阶段限一次，把手里至少一张【肘】当一张【肘】打出去。
	## 多选的那几张也跟着弃——文档原话是「至少一张视作一张」，不当额外次数用。
	if player.hero_name != "余鑫":
		return e._fail("只有余鑫可以发动【肘击】")
	if player.zhouji_used:
		return e._fail("本回合已经使用过【肘击】")
	var target_id := str(params.get("target", ""))
	var target: PlayerState = e.players.get(target_id)
	if target == null or not target.is_alive:
		return e._fail("目标不存在或已阵亡")
	if target_id == player.player_id:
		return e._fail("不能对自己使用【肘】")
	if not e.foes_of(player.player_id).has(target_id):
		return e._fail("%s 是队友，不能成为目标" % target.name)
	var picked: Array = []
	for cid in (params.get("cards", []) as Array):
		var card: Dictionary = e._find_hand_card(player, int(cid))
		if not card.is_empty() and e._can_use_as_attack(player, card):
			picked.append(card)
	if picked.is_empty():
		for card in player.hand_cards:
			if e._can_use_as_attack(player, card):
				picked.append(card)
				break
	if picked.is_empty():
		return e._fail("手里没有可以当【肘】的牌")
	if player.distance_to(target_id, e.seat_order, e.players) > e._effective_attack_range(player, target_id):
		return e._fail("%s 距离太远" % target.name)
	var ignore_armor := player.has_weapon("青釭剑")
	var block: String = e._armor_blocks_attack(target, picked[0],
			ignore_armor, player.has_weapon(e.FIRE_FAN))
	if block != "":
		return e._fail("%s 的%s" % [target.name, block])
	player.zhouji_used = true
	var shown_card: Dictionary = picked[0]
	e._hold_resolving_card(player, shown_card)
	for card in picked:
		e._discard_hand_card(player, card)
	e._bypass_attack_limit = true
	var ids: Array[String] = [target_id]
	var result: Dictionary = e._play_attack(player, picked[0], ids, "肘击", picked.size() - 1)
	e._bypass_attack_limit = false
	if bool(result.get("success", false)):
		e.record_active_play(player.player_id, picked, ids)
		e._log("%s 发动【肘击】，以 %d 张【肘】当一张【肘】对 %s 使用" % [
				player.name, picked.size(), target.name])
		if not e._blocking_pending():
			e._clear_resolving_cards()
	else:
		e._unhold_resolving_card(shown_card)
	return result


func _use_jiuzu(player: PlayerState) -> Dictionary:
	## 限定技：脱离濒死后才能发动，对全场其他角色造成 a+b 点伤害。
	if player.hero_name != "陈子谦":
		return e._fail("只有陈子谦能发动【朕要诛你九族】")
	if not player.jiuzu_ready:
		return e._fail("你还没有脱离过濒死状态")
	if player.jiuzu_used:
		return e._fail("【朕要诛你九族】是限定技，已经用过了")
	if player.hp <= 0:
		return e._fail("你现在的体力不足以发动")
	player.jiuzu_ready = false
	player.jiuzu_used = true
	var suits := {}
	for card in player.hand_cards:
		suits[int(card.get("suit", -1))] = true
	var dmg: int = player.hp + suits.size()
	e._log("%s 发动【朕要诛你九族】：体力 %d + 花色 %d，对全场造成 %d 点伤害"
			% [player.name, player.hp, suits.size(), dmg])
	continue_jiuzu({"type":"jiuzu", "source":player.player_id, "amount":dmg,
			"parent":e._jiuzu_parent,"queue":e._alive_ids_without(player.player_id)})
	return e._ok("发动【朕要诛你九族】")


func continue_jiuzu(state: Dictionary) -> void:
	var source: PlayerState = e.players[state.source]
	while not state.queue.is_empty() and e.phase == e.GamePhase.PLAYING:
		var target: PlayerState = e.players[state.queue.pop_front()]
		if not target.is_alive:
			continue
		e.pending_action = {}
		e._deal_damage(source, target, state.amount, {}, false, false, state)
		if target.is_dying or not target.is_alive or e._blocking_pending():
			return
	if e.phase == e.GamePhase.PLAYING:
		var prior: Dictionary = state.get("parent",{})
		e._jiuzu_parent = {}
		if not e.current_player().is_alive and prior.get("type") not in ["qin_exam","await_aoe"]:
			e._advance_turn()
		else:
			e._damage.resume_rescue(prior)


func answer(pid: String, params: Dictionary) -> Dictionary:
	var pa: Dictionary = e.pending_action
	if e.phase != e.GamePhase.PLAYING or pa.get("type") != "await_skill" or pa.player != pid or pa.skill != params.get("skill"):
		return e._fail("当前没有该技能的选择")
	var accept: bool = params.get("accept") == true
	var player: PlayerState = e.players[pid]
	if not player.is_alive:
		return e._fail("角色已阵亡")
	var cards: Array = []
	if accept and pa.get("need",0) > 0:
		if not params.get("ids") is Array or params.ids.size() != pa.need:
			return e._fail("选择张数有误")
		for cid in params.ids:
			if typeof(cid) not in [TYPE_INT, TYPE_FLOAT]:
				return e._fail("牌编号有误")
			var card: Dictionary = e._find_hand_card(player,int(cid))
			if card.is_empty() or cards.has(card):
				return e._fail("请选择不同的手牌")
			cards.append(card)
	if pa.get("event",false):
		return e._events.reply(player,pa,accept,cards)
	e.pending_action = {}
	match pa.skill:
		"周P":
			e._turn.complete_draw(player,accept and not player.no_skills)
		"爱玩":
			var other: PlayerState = e.players.get(str(pa.target))
			if accept and other != null and other.is_alive:
				var seen := PackedStringArray()
				var gained := 0
				for held in other.hand_cards.duplicate():
					seen.append(e.card_label(held))
					if e.card_tag(held) == "attack":
						other.hand_cards.erase(held)
						player.hand_cards.append(held)
						gained += 1
				if gained > 0:
					e._check_lianying(other)
					e.gain_mark(player,"爱玩",gained)
				e._log("%s 发动【爱玩】，获得 %d 张肘" % [player.name,gained])
				if not player.mission_complete and player.marks.get("爱玩",0) >= 5:
					player.mission_complete = true
					e._log("%s 完成【会玩】" % player.name)
				# 手牌只放入查看者自己的状态，动作返回值、日志均不带明细。
				player.inspection = "、".join(seen)
				player.inspection_id += 1
				resume_aiwan(pa)
				return e._ok("爱玩已结算")
			resume_aiwan(pa)
		"还是音游达人哟～♡":
			if accept and not player.jun.is_empty():
				e.record_discard(player, [player.jun.front()])
				e._to_discard(player.jun.pop_front())
				player.marks["俊"] = player.jun.size()
				player.hand_cards.append(pa.judged)
				e._to_discard(pa.card)
				e._log("%s 弃置一张俊，音游失效，获得判定牌" % player.name)
				e._judge_next(player)
			else:
				e._to_discard(pa.judged)
				e._apply_judge_effect(player,pa.card,pa.judged,"indulgence")
		"卷死各位":
			if accept:
				e._lobby._lin_opening(pid)
			e._lobby.opening_from(int(pa.get("next",e.seat_order.size())))
		"朕要诛你九族":
			if accept:
				return _use_jiuzu(player)
			player.jiuzu_ready = false
			var parent: Dictionary = e._jiuzu_parent
			e._jiuzu_parent = {}
			e._damage.resume_rescue(parent)
		"兵王":
			if accept:
				e._attack.tuck(player,pa.target,cards)
			return e._open_dodge(pa.chain,"等待目标出闪")
		"超进化", "PenBeater":
			if accept and player.max_hp > 1:
				player.max_hp -= 1
				player.hp = mini(player.hp, player.max_hp)
				player.awakened = true
				e._log("%s 发动【%s】" % [player.name,pa.skill])
			e._back_to_play()
		"专注":
			if accept:
				e.draw_cards(pid,1)
			e._back_to_play()
	return e._ok("已处理技能选择")


func resume_aiwan(pa: Dictionary) -> void:
	if pa.has("before"):
		e.pending_action = pa.before
		e._close_nullify()
	else:
		e._back_to_play()


func play_hero_skill(actor: PlayerState, skill: String, args: Dictionary) -> Dictionary:
	var cast := {"可靠":"张梓昊","天籁之音":"黄宇程","gal高手":"陈冠融"}
	if cast.get(skill,"") != actor.hero_name:
		return e._fail("角色不具备该技能")
	var ids = args.get("cards",[])
	if not ids is Array or ids.is_empty() or ids.size() > (2 if skill == "gal高手" else 1):
		return e._fail("所选手牌数量不符")
	var chosen: Array = []
	for cid in ids:
		if typeof(cid) not in [TYPE_INT,TYPE_FLOAT]:
			return e._fail("牌编号不正确")
		var c: Dictionary = e._find_hand_card(actor,int(cid))
		if c.is_empty() or chosen.has(c):
			return e._fail("只能选择自己不同的手牌")
		chosen.append(c)
	var first: Dictionary = chosen[0]
	if skill == "可靠":
		if e.card_color(first) != "red":
			return e._fail("可靠需要红色手牌")
		e._discard_hand_card(actor,first)
		e.record_active_play(actor.player_id,[first],e._alive_ids_without(actor.player_id))
		e._open_harvest(actor.player_id)
		return e._ok("发动可靠")
	var target: PlayerState = e.players.get(str(args.get("target","")))
	if target == null or not target.is_alive:
		return e._fail("目标无效")
	if skill == "天籁之音":
		if target.hp >= target.max_hp or e.card_color(first) != "black":
			return e._fail("请选一张黑色手牌和一名受伤角色")
		e._discard_hand_card(actor,first)
		e.record_discard(actor, [first])
		e._heal_player(target,1,actor)
		e._log("%s 发动【天籁之音】，为 %s 回复体力" % [actor.name,target.name])
	else:
		if actor.gifted or target == actor:
			return e._fail("每回合限赠送一次且不能给自己")
		actor.gifted = true
		for card in chosen:
			e._consume_hand_card(actor,card)
			target.hand_cards.append(card)
		e.on_hand_gain(target,chosen.size())
		e.change_favor(actor,target,2)
		e.gain_mark(actor,"石",1)
		e._log("%s 交给 %s %d 张手牌" % [actor.name,target.name,chosen.size()])
	return e._ok("已结算")
