## 规则块：AttackRules（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。
##
## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。
## 改函数签名时记得同步 game_engine.gd 里的转发壳。
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）


func _init(engine) -> void:
	e = engine


func tuck(player: PlayerState, target_pid: String, cards: Array) -> void:
	var rec: Dictionary = e._bingwang.get(target_pid, {"owner":player.player_id, "cards":[]})
	for card in cards:
		e._consume_hand_card(player,card)
		rec.cards.append(card)
	e._events.balance(-cards.size())
	e._bingwang[target_pid] = rec
	e._log("%s 发动【兵王】，在 %s 武器上扣置 %d 张牌" % [player.name,e.players[target_pid].name,cards.size()])



func _tuck_value(card: Dictionary) -> int:
	## 越小越先被扣：先扔进攻/锦囊/装备，闪和无懈最后动，大台北钉死在手里。
	match e.card_tag(card):
		"peach":
			return 9
		"dodge", "nullification":
			return 6
		"attack":
			return 4
		_:
			return 1


func _play_attack(player: PlayerState, card: Dictionary, targets: Array[String],
		convert_skill: String = "", bonus: int = 0) -> Dictionary:
	## 使用【肘】：校验距离/武器范围/防具，然后挂起 await_dodge。
	## 【八卦阵】的判定挪到了响应那一步（见 respond_dodge）：
	## 刀被挡下之后还能不能追加一手，是它被闪掉的那一刻才定的事。
	if not e._can_use_as_attack(player, card):
		return e._fail("这张牌不能当【肘】使用")
	if targets.is_empty():
		return e._fail("请选择目标")
	var is_fire = player.has_weapon(e.FIRE_FAN)
	var ignore_armor = player.has_weapon("青釭剑")
	var chosen: Array[String] = []
	var counted := false
	for tid in targets:
		if chosen.size() >= e._attack_max_targets(player):
			break
		var target: PlayerState = e.players.get(tid)
		if target == null or not target.is_alive:
			return e._fail("目标不存在或已阵亡")
		if tid in chosen:
			return e._fail("不能重复指定同一角色")
		if not e.free_attack(player,card,target):
			counted = true
			if e._attack_limit_reached(player):
				return e._fail("本回合已使用过【肘】")
		if tid == player.player_id:
			return e._fail("不能对自己使用【肘】")
		if e._big_dan_blocks(player, target, "attack"):
			return e._fail("%s 的【Big胆】让他无法成为你【肘】的目标" % target.name)
		## 界面已经不让点队友，这里兜的是机器人算错和改包两种情况。
		if not e.foes_of(player.player_id).has(tid):
			return e._fail("%s 是队友，不能成为目标" % target.name)
		var dist = player.distance_to(tid, e.seat_order, e.players)
		var reach: int = e._effective_attack_range(player, tid)
		if dist > reach and not (player.mission_complete and not player.no_skills and convert_skill == "会玩" and e.card_color(card) == "red"):
			return e._fail("%s 距离太远（距离 %d，攻击范围 %d）" % [target.name, dist, reach])
		var block = e._armor_blocks_attack(target, card, ignore_armor, is_fire)
		if block != "":
			return e._fail("%s 的%s" % [target.name, block])
		if ignore_armor and not (target.equipment.get("armor", {}) as Dictionary).is_empty():
			e._log("%s 的【青釭剑】无视 %s 的防具" % [player.name, target.name])
		chosen.append(tid)

	var seats: Array[String] = []
	for id in e.seat_order:
		if id in chosen:
			seats.append(id)
	chosen = seats
	if player.hero_name == "陈日炫" and CardData.variant_of(card) != "":
		e.gain_mark(player,"炫",1)
	if not e._bypass_attack_limit and counted:
		player.attack_used += 1
	var names = ""
	for tid in chosen:
		names += ("、" if names != "" else "") + (e.players.get(tid) as PlayerState).name
	if chosen.size() > 1:
		var skill: String = "精准" if player.hero_name == "余力钧" and player.awakened else e.HALBERD
		e._log("%s 发动【%s】，对 %s 使用了【肘】" % [player.name,skill,names])
	elif convert_skill != "":
		e._log("%s 发动【%s】，以【%s】当【肘】对 %s 使用" % [
			player.name, convert_skill, str(card.get("name", "")), names])
	else:
		e._log("%s 对 %s 使用【肘】" % [player.name, names])
	if is_fire:
		## 这一行只说「视为火【肘】」，不重复「使用了【肘】」：
		## 出牌那一声上一行已经响过，同一刀不该响两遍。
		e._log("【%s】生效，此【肘】视为火【肘】" % e.FIRE_FAN)
	var first: PlayerState = e.players.get(chosen[0])
	var frozen := {}
	if player.hero_name == "余嘉星" and not player.no_skills:
		for target_id in chosen:
			var rival: PlayerState = e.players[target_id]
			frozen[target_id] = {"block":e.no_dodge(player,rival,card),
				"bonus":int(player.distance_to(target_id,e.seat_order,e.players)<=2 and player.hp<=rival.hp)}
	var pa := {
		"type": "await_dodge",
		"target": chosen[0],
		"attacker": player.player_id,
		"card": card,
		## 画戟点名的后面几位排队等结算：闪掉/打完这一位才轮到下一位。
		"remaining_targets": chosen.slice(1, chosen.size()),
		"is_fire": is_fire,
		"ignore_armor": ignore_armor,
		## 【肘击】把多张【肘】叠成一张：多出来的张数转成伤害加成。
		"bonus": bonus,"godfather":frozen,"single":chosen.size()==1,
		"unanswerable": convert_skill == "会玩" and e.card_color(card) == "black",
	}
	## 【冰冰冰】排在【闪】前面问：手里有「秦」时，先让陈子谦决定弃不弃，
	## 选了「不使用秦」再回到正常的闪避流程。
	if player.hero_name == "王熠" and not player.no_skills and first.hp > 0 \
			and not first.equipment.get("weapon",{}).is_empty() and player.hand_cards.size() - 1 >= first.hp:
		e.pending_action = {"type":"await_skill","skill":"兵王","target":first.player_id,
				"player":player.player_id,"chain":pa,"need":first.hp}
		return e._ok("是否发动兵王")
	return e._open_dodge(pa, "等待 %s 响应【闪】" % first.name)


func zhangba_ready(player: PlayerState) -> bool:
	## 【丈八蛇矛】能不能发动：轮到自己出牌、这一回合还没肘过、手里够两张。
	## 界面拿它决定按钮露不露（用不上的按钮不该摆在桌上），人机拿它决定这一手打不打。
	if player == null or not player.is_alive:
		return false
	if e.phase != e.GamePhase.PLAYING or e._blocking_pending():
		return false
	if player.player_id != e.current_player_id or e.turn_phase != e.TurnPhase.PLAY:
		return false
	if player.no_skills:
		return false
	return player.has_weapon(e.ZHANGBA) and not e._attack_limit_reached(player) \
			and player.hand_cards.size() >= 2


func use_zhangba(pid: String, card_ids: Array, targets: Array[String] = []) -> Dictionary:
	## 发动【丈八蛇矛】：两张手牌当一张【肘】。
	## 校验顺序与服务器那版（game.py 的 use_zhangba）逐条对齐，
	## 这样单机练手时看到的拒绝理由，和联机时被服务器驳回的那句是同一句话。
	if e.phase != e.GamePhase.PLAYING:
		return e._fail("游戏未在进行中")
	if e._blocking_pending():
		return e._fail("请先处理当前待响应的操作")
	var player: PlayerState = e.players.get(pid)
	if player == null or not player.is_alive:
		return e._fail("玩家不存在或已阵亡")
	if pid != e.current_player_id or e.turn_phase != e.TurnPhase.PLAY:
		return e._fail("只能在你的出牌阶段使用")
	if player.no_skills:
		return e._fail("【音游】判定影响：本回合不能使用技能")
	if not player.has_weapon(e.ZHANGBA):
		return e._fail("你没有装备【丈八蛇矛】")
	if e._attack_limit_reached(player):
		return e._fail("本回合已经出过【肘】了")

	## 同一个 card_id 点两次不算两张牌，先去重再数个数。
	var ids: Array = []
	for raw in card_ids:
		if not ids.has(int(raw)):
			ids.append(int(raw))
	if ids.size() != 2:
		return e._fail("请选择两张手牌")
	var cards: Array[Dictionary] = []
	for cid in ids:
		var card = e._find_hand_card(player, int(cid))
		if card.is_empty():
			return e._fail("所选的牌不在你的手牌中")
		cards.append(card)

	if targets.is_empty():
		return e._fail("请选择目标")
	var target: PlayerState = e.players.get(targets[0])
	if target == null or not target.is_alive or target.player_id == player.player_id:
		return e._fail("无效的目标")
	## 界面已经不让点队友，这里兜的是机器人算错和改包两种情况；
	## 蛇矛攻击范围 3，2V2 里对角那位队友本来就够得着。
	if not e.foes_of(player.player_id).has(target.player_id):
		return e._fail("%s 是队友，不能成为目标" % target.name)
	if e._big_dan_blocks(player, target, "attack"):
		return e._fail("%s 的【Big胆】让他无法成为你【肘】的目标" % target.name)
	var dist = player.distance_to(target.player_id, e.seat_order, e.players)
	var reach: int = e._effective_attack_range(player, target.player_id)
	if dist > reach:
		return e._fail("目标距离太远（距离 %d，攻击范围 %d）" % [dist, reach])
	## 两张牌都是黑色才凑成一张黑色【肘】，仁王盾挡得住；一红一黑没有颜色，谁都挡不住。
	var both_black = e.card_color(cards[0]) == "black" and e.card_color(cards[1]) == "black"
	if target.has_armor("藤甲"):
		## 蛇矛和朱雀羽扇抢同一个武器栏，永远凑不出火肘，所以这里没有「普通」之外的分支。
		return e._fail("%s 的【藤甲】使普通【肘】无效" % target.name)
	if target.has_armor("仁王盾") and both_black:
		return e._fail("%s 的【仁王盾】使黑色【肘】无效" % target.name)

	## 两张牌先按正常路线落进弃牌堆，之后的响应链（奸雄捡牌、反馈拿牌）才看得见它们。
	for card in cards:
		e._hold_resolving_card(player, card)
		e._discard_hand_card(player, card)
	player.attack_used += 1

	e._log("%s 发动【%s】，将两张牌当【肘】对 %s 使用" % [player.name, e.ZHANGBA, target.name])
	var result: Dictionary = e._open_dodge({
		"type": "await_dodge",
		"target": target.player_id,
		"attacker": player.player_id,
		"card": {"name":"肘","card_type":CardData.CardType.BASIC,"kind":CardData.BasicKind.ATTACK,"card_id":-1,"suit":-1,"number":0},
		## 防具在这里已经按「两张同黑才算黑色肘」判过一遍了，挂进响应链时别再拿
		## cards[0] 的颜色重判一次——一红一黑那两张会因先哪张而忽而被仁王盾挡住。
		## 只跳过防具这一格，【八卦阵】的判定该翻还是要翻。
		"armor_checked": true,
	}, "等待 %s 响应【闪】" % target.name)
	if result.get("success", false):
		e.record_active_play(pid, cards, [target.player_id])
	if not e._blocking_pending():
		e._clear_resolving_cards()
	return result


func respond_dodge(pid: String, card_id: int = -1) -> Dictionary:
	## await_dodge 响应：打出【闪】（含赵云龙胆）抵消肘，或跳过受到伤害。
	if e._pending_type() != "await_dodge":
		return e._fail("当前不需要响应【闪】")
	var pa = e.pending_action
	if pid != str(pa.get("target", "")):
		return e._fail("不是你的响应")
	var player: PlayerState = e.players.get(pid)
	var attacker: PlayerState = e.players.get(str(pa.get("attacker", "")))
	if player == null or attacker == null or not player.is_alive:
		e.pending_action = {}
		e._back_to_play()
		return e._fail("响应异常")

	if card_id >= 0:
		var card = e._find_hand_card(player, card_id)
		if card.is_empty():
			return e._fail("你没有这张牌")
		if not e._can_use_as_dodge(player, card):
			return e._fail("这张牌不能作为【闪】打出")
		e.play_response(player, card)
		if int(pa.get("flashes",1)) > 1:
			pa.flashes = 1
			return e._open_dodge(pa,"【淡定】还需一张闪")
		e._log("%s 打出【闪】，抵消了【肘】" % player.name)
		return e._attack_dodged(attacker, player, pa)

	## 没出【闪】：先翻【八卦阵】的判定，再看防具，和服务器那版同一个先后。
	## ignore_armor 是【青釭剑】，判定连同防具一起免；
	## armor_checked 是蛇矛那条「两张牌的颜色已经判过」的记号，只免防具这一格。
	var ignore_armor = bool(pa.get("ignore_armor", false))
	if not ignore_armor and e._bagua_repels(player):
		if int(pa.get("flashes",1)) > 1:
			pa.flashes = 1
			return e._open_dodge(pa,"【淡定】还需一张闪")
		return e._attack_dodged(attacker, player, pa)
	e._log("%s 未打出【闪】" % player.name)
	return e._resolve_attack_hit(attacker, player, pa)


func _on_dodge_weapon_option(attacker: PlayerState) -> String:
	## 这一刀被闪掉之后能追加的那一手：付得起才问，
	## 青龙偃月刀要手里还有一张【肘】，贯石斧要两张牌做代价。
	if attacker.has_weapon(e.CHASE_SWORD) and not e._find_attack_card(attacker).is_empty():
		return e.CHASE_SWORD
	if attacker.has_weapon(e.ROCK_AXE) and attacker.hand_cards.size() >= 2:
		return e.ROCK_AXE
	return ""


func _attack_dodged(attacker: PlayerState, target: PlayerState, pa: Dictionary) -> Dictionary:
	## 被闪掉/被【八卦阵】挡下：问出肘的人追不追这一手，不问就收链。
	var weapon = e._on_dodge_weapon_option(attacker)
	if weapon != "":
		e.pending_action = e._weapon_choice_pa(attacker, weapon, "on_dodge", target.player_id, pa)
		return e._ok("%s 可以发动【%s】" % [attacker.name, weapon])
	return e._advance_attack(pa, "%s 闪避了【肘】" % target.name)


func _qilin_ready(attacker: PlayerState, target: PlayerState) -> bool:
	## 麒麟弓只拆马：目标还活着、装备区里确实有一匹马才值得问。
	## 刚被这一刀打进濒死的先不管——救回来也来不及再拆，求大台北优先。
	return attacker.has_weapon(e.QILIN_BOW) and target.is_alive and not target.is_dying \
			and (target.has_horse_plus() or target.has_horse_minus())


func _resolve_attack_hit(attacker: PlayerState, target: PlayerState, pa: Dictionary) -> Dictionary:
	## 命中路径：防具 -> 【寒冰剑】问一手 -> 造成伤害 -> 【麒麟弓】问一手 -> 下一位目标。
	var card: Dictionary = pa.get("card", {})
	var is_fire = bool(pa.get("is_fire", false))
	var ignore_armor = bool(pa.get("ignore_armor", false))
	if not bool(pa.get("armor_checked", false)):
		var block = e._armor_blocks_attack(target, card, ignore_armor, is_fire)
		if block != "":
			e._log("%s 的%s" % [target.name, block])
			return e._advance_attack(pa, "%s 的%s" % [target.name, block])
	if e.ignores_attack(target,card):
		e._log("%s 的【学习の殇】免疫本次肘伤害" % target.name)
		return e._advance_attack(pa,"免疫伤害")
	if attacker.has_weapon(e.ICE_SWORD) and e._discardable_count(target) >= 2:
		e.pending_action = e._weapon_choice_pa(attacker, e.ICE_SWORD, "pre_damage", target.player_id, pa)
		return e._ok("%s 可以发动【%s】" % [attacker.name, e.ICE_SWORD])
	## 打成濒死会把整条链挂起来，快照得带着「获救后接着结算」这条尾巴。
	e._deal_damage(attacker, target, 1 + int(pa.get("bonus", 0)), card, is_fire, ignore_armor,
			e._attack_chain_resume(pa, "%s 未闪避，受到伤害" % target.name))
	if e._pending_type() == "await_qin":
		## 伤害被【冰冰冰】挂起：这里停手，等陈子谦选完再继续，别把选择覆盖成下一手的询问。
		return e._ok("%s 的【冰冰冰】等待选择" % target.name)
	if not target.is_alive or e._pending_type() == "await_peach" or e._pending_type()=="await_skill":
		return e._ok("%s 进入濒死" % target.name)
	if e._qilin_ready(attacker, target):
		e.pending_action = e._weapon_choice_pa(attacker, e.QILIN_BOW, "post_damage", target.player_id, pa)
		return e._ok("%s 可以发动【%s】" % [attacker.name, e.QILIN_BOW])
	return e._advance_attack(pa, "%s 未闪避，受到伤害" % target.name)


func _advance_attack(pa: Dictionary, msg: String) -> Dictionary:
	## 一位目标结算完：后面还点着名就接着问闪（【方天画戟】三连），没有就收链。
	if pa.has("protected"):
		e._events.assist_done(pa,e.players[pa.target],int(pa.get("taken",0)))
	if pa.has("outer"):
		var parent: Dictionary = pa.outer
		if e.players[parent.target].is_alive:
			return e._open_dodge(parent,"继续原肘")
		return e._advance_attack(parent,msg)
	var remaining: Array = pa.get("remaining_targets", [])
	while not remaining.is_empty():
		var tid = str(remaining[0])
		remaining.pop_front()
		var t: PlayerState = e.players.get(tid)
		if t == null or not t.is_alive:
			continue
		return e._open_dodge({
			"type": "await_dodge",
			"target": tid,
			"attacker": str(pa.get("attacker", "")),
			"card": pa.get("card", {}),
			"remaining_targets": remaining.duplicate(),"single":false,"godfather":pa.get("godfather",{}),
			"unanswerable": pa.get("unanswerable",false),
			"is_fire": bool(pa.get("is_fire", false)),
			"ignore_armor": bool(pa.get("ignore_armor", false)),
			"armor_checked": bool(pa.get("armor_checked", false)),
		}, "等待 %s 响应【闪】" % t.name)
	e._chain_finished()
	return e._ok(msg)


func _weapon_choice_pa(attacker: PlayerState, weapon: String, stage: String,
		target_id: String, pa: Dictionary) -> Dictionary:
	## 组装 await_weapon_choice：把这一刀的现场原样带过去。
	## 追加的那一手无论发动与否，剩下的结算还得按原来的花色、火、防具记号走。
	return {
		"type": "await_weapon_choice",
		"player": attacker.player_id,
		"weapon": weapon,
		"stage": stage,
		"target": target_id,
		"card": pa.get("card", {}),
		"remaining_targets": (pa.get("remaining_targets", []) as Array).duplicate(),
		"is_fire": bool(pa.get("is_fire", false)),
		"ignore_armor": bool(pa.get("ignore_armor", false)),
		"armor_checked": bool(pa.get("armor_checked", false)),
	}


func _attack_chain_resume(pa: Dictionary, msg: String, weapon: bool = false) -> Dictionary:
	## 濒死求桃打断这一刀时留下的尾巴：获救/阵亡后按它接着往下走。
	## weapon 为真时从武器追加的现场继续（贯石斧那一路）。
	return {"type": "attack_chain", "weapon": weapon, "pa": pa.duplicate(true), "msg": msg}


func _weapon_continue(pa: Dictionary, msg: String) -> Dictionary:
	## 武器追加效果办完，回到这一刀原本的流程：还有下一个目标就继续。
	return e._advance_attack({
		"attacker": str(pa.get("player", "")),
		"card": pa.get("card", {}),
		"remaining_targets": (pa.get("remaining_targets", []) as Array).duplicate(),
		"is_fire": bool(pa.get("is_fire", false)),
		"ignore_armor": bool(pa.get("ignore_armor", false)),
		"armor_checked": bool(pa.get("armor_checked", false)),
	}, msg)


func respond_weapon_choice(pid: String, accept: bool) -> Dictionary:
	## await_weapon_choice 响应：出肘的人决定这一手追加付不付。
	## 四把武器的代价和收益各不相同，分支与服务器那版（game.py）逐条对齐。
	if e._pending_type() != "await_weapon_choice":
		return e._fail("当前不需要发动武器")
	var pa = e.pending_action
	if pid != str(pa.get("player", "")):
		return e._fail("不是你的响应")
	var attacker: PlayerState = e.players.get(pid)
	if attacker == null:
		return e._fail("玩家不存在")
	var weapon = str(pa.get("weapon", ""))
	var target: PlayerState = e.players.get(str(pa.get("target", "")))
	## 问话还挂在桌上，武器却已经被拆走、目标也已经不在：当作放弃，别让它空转。
	if not attacker.has_weapon(weapon):
		e._log("%s 的【%s】已不在装备区" % [attacker.name, weapon])
		accept = false
	if accept and (target == null or not target.is_alive):
		e._log("【%s】的目标已失效" % weapon)
		accept = false
	if accept and weapon == e.CHASE_SWORD and e._find_attack_card(attacker).is_empty():
		accept = false
	if accept and weapon == e.ROCK_AXE and attacker.hand_cards.size() < 2:
		accept = false
	if accept:
		return e._apply_weapon_choice(attacker, target, weapon, pa)

	e._log("%s 未发动【%s】" % [attacker.name, weapon])
	e.pending_action = {}
	match str(pa.get("stage", "")):
		"pre_damage":
			return e._decline_pre_damage(attacker, target, pa)
		"on_dodge":
			return e._advance_attack(pa, "%s 闪避了【肘】" % target.name)
	return e._weapon_continue(pa, "已放弃")


func respond_axe_discard(pid: String, card_ids: Array) -> Dictionary:
	## await_axe_discard 响应：【贯石斧】弃哪两张自己挑，挑完这一刀照样命中。
	## card_ids 传空 = 随便弃两张，超时托管和人机走这条。
	if e._pending_type() != "await_axe_discard":
		return e._fail("当前不需要选择弃置的牌")
	var pa = e.pending_action
	if pid != str(pa.get("player", "")):
		return e._fail("不是你的响应")
	var chain: Dictionary = pa.get("chain", {})
	var need = int(pa.get("need", 2))
	var attacker: PlayerState = e.players.get(pid)
	var target: PlayerState = e.players.get(str(chain.get("target", "")))
	if attacker == null:
		return e._fail("玩家不存在")
	var picked = e._axe_chosen(attacker, card_ids, need)
	if picked.is_empty():
		return e._fail("请从手牌里选 %d 张" % need)
	e.pending_action = {}
	## 问话还挂在桌上，代价却付不出了（武器被拆走、目标已经不在）：追加作废，
	## 这一刀按「闪掉了」原来的样子收尾，别让链路断在这里。
	if target == null or not target.is_alive \
			or not attacker.has_weapon(str(chain.get("weapon", ""))):
		e._log("【%s】已发动不了" % str(chain.get("weapon", "")))
		var gone = "这一刀作废" if target == null else "%s 闪避了【肘】" % target.name
		return e._advance_attack(chain, gone)
	for card in picked:
		e._discard_hand_card(attacker, card)
	e.record_discard(attacker, picked)
	e._log("%s 发动【%s】，弃置两张牌，【肘】依然命中 %s" % [
			attacker.name, str(chain.get("weapon", "")), target.name])
	e._deal_damage(attacker, target, 1, chain.get("card", {}),
			bool(chain.get("is_fire", false)), bool(chain.get("ignore_armor", false)),
			e._attack_chain_resume(chain, "【贯石斧】命中", true))
	if e._pending_type() == "await_qin":
		## 伤害被【冰冰冰】挂起：这里停手，等陈子谦选完再继续，别把选择覆盖成下一手的询问。
		return e._ok("%s 的【冰冰冰】等待选择" % target.name)
	if not target.is_alive or e._pending_type() == "await_peach" or e._pending_type()=="await_skill":
		return e._ok("%s 进入濒死" % target.name)
	return e._weapon_continue(chain, "【贯石斧】命中")


func _axe_chosen(player: PlayerState, card_ids: Array, need: int) -> Array[Dictionary]:
	## 按 card_id 从手牌里凑够 need 张；凑不够交回空表，让调用方把问句留着。
	## 结尾不能写成 `return picked if ... else []`：三元把类型退回普通 Array，
	## 赋给 Array[Dictionary] 的返回值时当场报错，整个响应断在半路（问句永远挂着）。
	var picked: Array[Dictionary] = []
	if card_ids.is_empty():
		for card in player.hand_cards.slice(0, need):
			picked.append(card)
	else:
		for cid in card_ids:
			if picked.size() >= need:
				break
			var card = e._find_hand_card(player, int(cid))
			if not card.is_empty() and not picked.has(card):
				picked.append(card)
	if picked.size() != need:
		picked.clear()
	return picked


func _apply_weapon_choice(attacker: PlayerState, target: PlayerState,
		weapon: String, pa: Dictionary) -> Dictionary:
	var is_fire = bool(pa.get("is_fire", false))
	var ignore_armor = bool(pa.get("ignore_armor", false))
	if weapon == e.CHASE_SWORD:
		## 追的是新的一刀：手里下一张能当肘的牌照常进弃牌堆，目标重新被问一次闪。
		var again = e._find_attack_card(attacker)
		e.play_response(attacker, again)
		attacker.attack_used += 1
		e._log("%s 发动【%s】，再次对 %s 使用【肘】" % [attacker.name, weapon, target.name])
		var chase_result: Dictionary = e._open_dodge({
			"type": "await_dodge",
			"target": target.player_id,
			"attacker": attacker.player_id,
			"card": again,
			"remaining_targets": [],
			"is_fire": is_fire,
			"ignore_armor": ignore_armor,
		}, "等待 %s 响应【闪】" % target.name)
		if not e._blocking_pending():
			e._clear_resolving_cards()
		return chase_result
	if weapon == e.ROCK_AXE:
		## 弃哪两张由发动的人自己挑：先挂一道选牌问句，选完才落这一刀。
		## target/weapon 也写进 payload：桌面那句问话要报名字，不能只显示「选择弃置的牌」。
		e.pending_action = {
			"type": "await_axe_discard", "player": attacker.player_id,
			"target": target.player_id, "weapon": weapon,
			"need": 2, "chain": pa.duplicate(true),
		}
		return e._ok("请选择要弃置的两张牌")
	if weapon == e.ICE_SWORD:
		## 这一刀换成拆两张牌：伤害没了，奸雄/反馈/刚烈这些「受伤后」的技能也一并落空。
		e._log("%s 发动【%s】，防止伤害并弃置 %s 两张牌" % [attacker.name, weapon, target.name])
		e._discard_target_cards(target, 2)
		return e._weapon_continue(pa, "【寒冰剑】生效")
	var horse = e._take_horse(target)
	e._log("%s 发动【%s】，弃置了 %s 的【%s】" % [
			attacker.name, weapon, target.name, str(horse.get("name", ""))])
	return e._weapon_continue(pa, "【麒麟弓】生效")


func _decline_pre_damage(attacker: PlayerState, target: PlayerState, pa: Dictionary) -> Dictionary:
	## 放弃【寒冰剑】：这一刀原样落下，落完之后仍然可以问【麒麟弓】。
	var msg = "%s 受到伤害" % target.name
	e._deal_damage(attacker, target, 1, pa.get("card", {}), bool(pa.get("is_fire", false)),
			bool(pa.get("ignore_armor", false)), e._attack_chain_resume(pa, msg))
	if e._pending_type() == "await_qin":
		## 伤害被【冰冰冰】挂起：这里停手，等陈子谦选完再继续，别把选择覆盖成下一手的询问。
		return e._ok("%s 的【冰冰冰】等待选择" % target.name)
	if not target.is_alive or e._pending_type() == "await_peach" or e._pending_type()=="await_skill":
		return e._ok("%s 进入濒死" % target.name)
	if e._qilin_ready(attacker, target):
		e.pending_action = e._weapon_choice_pa(attacker, e.QILIN_BOW, "post_damage", target.player_id, pa)
		return e._ok("%s 可以发动【%s】" % [attacker.name, e.QILIN_BOW])
	return e._advance_attack(pa, msg)


func _take_horse(target: PlayerState) -> Dictionary:
	## 【麒麟弓】的战利品：+1 马先拆（它才是把人推远的那匹）。
	return e._unequip(target, "horse_plus" if target.has_horse_plus() else "horse_minus")
