## 规则块：PlayRules（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。
##
## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。
## 改函数签名时记得同步 game_engine.gd 里的转发壳。
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）


func _init(engine) -> void:
	e = engine


func play_card(pid: String, card_id: int, targets: Array[String] = [],
		use_as: String = "") -> Dictionary:
	## 在当前出牌阶段使用一张手牌。targets 为目标玩家 id 列表。
	if e.phase != e.GamePhase.PLAYING:
		return e._fail("游戏未在进行中")
	if e._blocking_pending():
		return e._fail("请先处理当前待响应的操作")
	var player: PlayerState = e.players.get(pid)
	if player == null or not player.is_alive:
		return e._fail("玩家不存在或已阵亡")
	if pid != e.current_player_id:
		return e._fail("还没到你的回合")
	if e.turn_phase != e.TurnPhase.PLAY:
		return e._fail("当前不能出牌")

	var card = e._find_hand_card(player, card_id)
	if card.is_empty():
		return e._fail("你没有这张牌")

	var tag = e.card_tag(card)
	var result: Dictionary
	# 装备牌被成功"使用"时进入装备区而非弃牌堆；但若是被技能当其他牌使用
	# （如甘宁【奇袭】把装备当小测），它仍然要正常消耗，否则会重复使用。
	var placed_in_equipment = false
	# 延时锦囊使用后先去判定区，无懈链结束才知道该弃还是该留，这里不能进弃牌堆。
	var convert = e.attack_convert_skill(player, card, tag)
	var trick_convert = e.trick_convert_tag(player, card, tag)
	## 代答的那一路会在 play_card 内部一路走到伤害结算，先记下这张牌，
	## 结算链开跑前由 _settle_cause_card() 把它按正常路线落进弃牌堆。
	# 群体牌可能当场造成阵亡，取出牌时的存活名单。技能转化以实际用途决定动画。
	var effect: String = tag
	var converted_draw: Dictionary = {}
	var group: Array = []
	if tag in ["barbarian", "archery", "peach_garden", "harvest"]:
		group = e._alive_ids_without(pid)
	var attack_limit: int = e._attack_max_targets(player)
	e._casting_card = card
	## 先挂到待结算展示里：如果这一次出牌当场就结算完了，内部收链会统一清掉它。
	e._hold_resolving_card(player, card)
	if use_as == "想玩":
		if player.hero_name!="刘晓珲" or player.no_skills or e.card_color(card)!="black":
			e._unhold_resolving_card(card)
			e._casting_card = {}
			return e._fail("想玩需要一张黑色手牌")
		effect = "duel"
		var duel: Dictionary = card.duplicate()
		duel.name = "垫脚"
		duel.kind = CardData.StratagemKind.DUEL
		duel.card_type = CardData.CardType.STRATAGEM
		duel.variant = ""
		result = e._play_stratagem(player,duel,"duel",targets,"想玩")
	elif use_as == "会玩":
		if not player.mission_complete or player.no_skills or player.hero_name != "刘晓珲" or tag != "attack":
			e._unhold_resolving_card(card)
			e._casting_card = {}
			return e._fail("不能发动会玩")
		var converted: Dictionary = card.duplicate()
		converted["variant"] = ""
		result = e._play_attack(player,converted,targets,"会玩")
	elif convert != "":
		# 武将技能转化：关羽【武圣】红色牌当肘 / 赵云【龙胆】闪当肘（需指定目标）
		effect = "attack"
		result = e._play_attack(player, card, targets, convert)
	elif trick_convert != "" and not targets.is_empty():
		# 甘宁【奇袭】：黑色牌当【小测】使用（需指定目标）
		effect = "discard"
		result = e._play_stratagem(player, card, trick_convert, targets, "奇袭")
	elif use_as == "attack" and not player.no_skills and player.hero_name == "神·薛祺畅" and e.shen_enabled(player) and int(card.suit) == CardData.Suit.CLUBS:
		effect = "attack"
		var plain: Dictionary = card.duplicate()
		plain["variant"] = ""
		result = e._play_attack(player,plain,targets,"全能的神")
	elif use_as == "attack" and not player.no_skills and player.hero_name == "神·薛祺畅" and e._can_use_as_attack(player, card):
		## 神·薛祺畅【全能的神】：梅花牌当【肘】。神模式开着一路自动就走到这。
		effect = "attack"
		result = e._play_attack(player, card, targets, "全能的神")
	elif use_as == "peach" and e._peach_convert_tag(player, card, tag) != "":
		## 神·薛祺畅【全能的神】：红桃牌当【大台北】。
		## 这是可选技能——不传 use_as 就按牌面本身打，免得红桃装备/锦囊全被吃成桃。
		effect = "peach"
		result = e._play_basic(player, card, "peach", targets)
	elif use_as == "dizhi" and player.hero_name == "神·林慕远" \
			and not player.no_skills and player.lin_origin_ids.has(card_id):
		## 神·林慕远【古一中在恒一掌管底盘的神】：本回合原有手牌当【底盘】用
		effect = "draw2"
		converted_draw = card.duplicate()
		converted_draw.merge({"name":"底盘","kind":CardData.StratagemKind.DRAW2,
				"card_type":CardData.CardType.STRATAGEM,"attack_range":0},true)
		converted_draw.erase("variant")
		converted_draw.erase("subject")
		if e.card_color(card) == "black":
			converted_draw.suit = CardData.Suit.HEARTS if e._rng.randi_range(0,1)==0 else CardData.Suit.DIAMONDS
		e._log("%s 将 %s 转化为【底盘】%s" % [player.name,e.card_label(card),e.card_label(converted_draw)])
		result = e._play_stratagem(player, converted_draw, "draw2", targets)
	elif tag == "yoxi":
		result = e._play_yoxi(player)
	elif tag == "attack" or tag == "dodge" or tag == "peach":
		result = e._play_basic(player, card, tag, targets)
	elif tag == "weapon" or tag == "armor" or tag == "horse_plus" or tag == "horse_minus":
		result = e._play_equipment(player, card)
		placed_in_equipment = bool(result.get("success", false))
	else:
		result = e._play_stratagem(player, card, tag, targets)
	e._casting_card = {}
	if result.get("success",false) and not player.no_skills and player.hero_name == "陈日炫" and effect in ["archery","barbarian","harvest","draw2","duel","competition","discard","steal","peach_garden","borrow_sword"]:
		if e._blocking_pending():
			player.gather_after = true
		else:
			e.pending_action = {"type":"await_skill","player":pid,"skill":"专注"}

	if result.get("success", false):
		var linked: Array = []
		var destination := "discard"
		match effect:
			"attack":
				linked = targets.slice(0, attack_limit)
			"barbarian", "archery", "harvest", "peach_garden":
				linked = group
			"borrow_sword":
				linked = targets.slice(0, 2)
			"competition", "duel", "discard", "steal", "void", "dice", "indulgence":
				linked = targets.slice(0, 1)
		if placed_in_equipment:
			destination = effect
		elif effect in ["indulgence", "lightning"]:
			destination = "judge"
		e.record_active_play(pid, [card], linked, destination)
		if not converted_draw.is_empty():
			e.recent_plays.back()["converted"] = converted_draw
		e._number_life(player, tag)
	if result.get("success", false) and not placed_in_equipment:
		if effect in ["indulgence","lightning"]:
			# 延时锦囊从手牌摘出但暂存于无懈链，等结算决定去留
			e._consume_hand_card(player, card)
			## 还没进弃牌堆：展示归展示，弃牌堆数字先不把它算进去；
			## 若稍后被【烦死了】抵消，_to_discard 会把它重新标回 to_discard。
			e._mark_resolving_kept(card)
		else:
			# 基本/锦囊牌（含被技能转化的装备牌）结算后置入弃牌堆
			if effect != "competition":
				e._discard_hand_card(player, card)
		## 跳过响应链（直接回出牌阶段）的牌不留在桌面中央。
		if not e._blocking_pending():
			e._clear_resolving_cards()
	else:
		## 出牌失败，或者装备直接进了装备区：不该留在待结算展示里。
		e._unhold_resolving_card(card)
	return result


func _play_basic(player: PlayerState, card: Dictionary, tag: String, targets: Array[String]) -> Dictionary:
	if tag == "attack":
		return e._play_attack(player, card, targets)
	if tag == "dodge":
		return e._fail("【闪】只能在成为【肘】的目标后打出")
	# 大台北：仅在自己受伤时可用（濒死救人在 await_peach 流程中）
	if player.hp >= player.max_hp:
		return e._fail("体力已满，不能使用【大台北】")
	e._heal_player(player, 1, player)
	e._log("%s 使用【大台北】，回复 1 点体力（%d/%d）" % [player.name, player.hp, player.max_hp])
	return e._ok("回复 1 点体力")


func _play_yoxi(player: PlayerState) -> Dictionary:
	## 【哟西】：自己回复 2 点体力，上限封顶。
	if player.hp >= player.max_hp:
		return e._fail("体力已满，不能使用【哟西】")
	var heal := mini(2, player.max_hp - player.hp)
	e._heal_player(player, heal, player)
	e._log("%s 使用【哟西】，回复 %d 点体力（%d/%d）"
			% [player.name, heal, player.hp, player.max_hp])
	return e._ok("回复 %d 点体力" % heal)


func _can_use_as_attack(player: PlayerState, card: Dictionary) -> bool:
	## 【武圣】关羽：红色牌当肘；【龙胆】赵云：闪当肘。
	var tag = e.card_tag(card)
	if tag == "attack":
		return true
	if tag == "dodge" and player.hero_name == "赵云":
		return true
	if player.hero_name == "关羽" and e.card_color(card) == "red":
		return true
	## 神·薛祺畅【全能的神】：梅花牌均能当【肘】。
	if not player.no_skills and player.hero_name == "神·薛祺畅" and e.shen_enabled(player) \
			and int(card.get("suit", -1)) == CardData.Suit.CLUBS:
		return true
	return false


func trick_convert_tag(player: PlayerState, card: Dictionary, tag: String) -> String:
	## 判断这张牌能否依靠武将技能当锦囊使用，返回锦囊 tag（空串表示不能）。
	## 甘宁【奇袭】：一张黑色牌当【小测】使用。
	## 只转化本身没有“指定目标的用法”的牌（闪/大台北/装备），否则会与牌本身的用法冲突
	## （例如甘宁的黑色【肘】仍按【肘】结算，黑色【融侨楼废墟】仍按锦囊结算）。
	if tag != "dodge" and tag != "peach" and tag != "weapon" \
			and tag != "armor" and tag != "horse_plus" and tag != "horse_minus":
		return ""
	if player.hero_name == "甘宁" and e.card_color(card) == "black":
		return "discard"
	return ""


func _peach_convert_tag(player: PlayerState, card: Dictionary, tag: String) -> String:
	## 这张牌能不能当【大台北】用（目前只有神·薛祺畅的红桃牌）。
	## 本身就是大台北、或者场上有真大台北时按原牌结算，不抢牌面。
	if tag == "peach" or tag == "attack" or tag == "dodge":
		return ""
	if player.no_skills or player.hero_name != "神·薛祺畅" or not e.shen_enabled(player):
		return ""
	if player.hp >= player.max_hp:
		return ""
	if int(card.get("suit", -1)) == CardData.Suit.HEARTS:
		return "全能的神"
	return ""


func _can_use_as_dodge(player: PlayerState, card: Dictionary) -> bool:
	## 常规【闪】；赵云可用【肘】当闪。
	var tag = e.card_tag(card)
	if tag == "dodge":
		return true
	if tag == "attack" and player.hero_name == "赵云":
		return true
	## 神·薛祺畅【全能的神】：方片牌均能当【闪】。
	if not player.no_skills and player.hero_name == "神·薛祺畅" and e.shen_enabled(player) \
			and int(card.get("suit", -1)) == CardData.Suit.DIAMONDS:
		return true
	return false


func _find_attack_card(player: PlayerState) -> Dictionary:
	## 手里能当【肘】打出的第一张牌：先找真【肘】，再看武将的转化牌。
	## 顺序和服务器那版一致，【青龙偃月刀】追的那一刀就按它烧牌。
	for card in player.hand_cards:
		if e.card_tag(card) == "attack":
			return card
	for card in player.hand_cards:
		if e._can_use_as_attack(player, card):
			return card
	return {}


func _has_attack_answer(player: PlayerState) -> bool:
	## 手里有没有能当【肘】打出的牌（垫脚、跑操、借刀都按这一条问人）。
	return not e._find_attack_card(player).is_empty()


func _has_dodge_answer(player: PlayerState) -> bool:
	## 手里有没有能当【闪】打出的牌。【龙胆】把肘当闪，所以也算。
	for card in player.hand_cards:
		if e._can_use_as_dodge(player, card):
			return true
	return false


func _has_aoe_answer(player: PlayerState, trick_tag: String) -> bool:
	## 这一位能不能应答群体锦囊。本引擎的【八卦阵】只在【肘】命中前判一次，
	## 群体锦囊够不着，所以这里不算它。
	if trick_tag == "barbarian":
		return e._has_attack_answer(player)
	return e._has_dodge_answer(player)


func _settle_cause_card() -> void:
	## 代答前先把刚打出的这张牌落进弃牌堆。
	## 正常打问的路线里 play_card 一返回就把它弃了，响应者看到的是「牌已进堆」的盘面；
	## 代答却在 play_card 内部一路打到伤害结算，不先弃牌奸雄就捡不到牌、
	## 反馈和刚烈还能把这整张牌再从出牌者手里拿走一次。
	if e._casting_card.is_empty():
		return
	var cid = int(e._casting_card.get("card_id", -1))
	for pid in e.seat_order:
		var p: PlayerState = e.players.get(pid)
		if p == null:
			continue
		for i in p.hand_cards.size():
			if int(p.hand_cards[i].get("card_id", -1)) == cid:
				e._discard_hand_card(p, p.hand_cards[i])
				return


func _open_dodge(pa: Dictionary, wait_msg: String) -> Dictionary:
	## 挂出 await_dodge；手里没有【闪】可打的人，这一问只有「不出」一个答案，
	## 当场替他答完——走的还是那个 respond_dodge，防具、伤害、阵亡一样都不绕。
	e.pending_action = pa
	var target: PlayerState = e.players.get(str(pa.get("target", "")))
	var attacker: PlayerState = e.players.get(str(pa.get("attacker","")))
	if target != null and target.is_alive and attacker != null:
		if e._events.before_dodge(attacker,target,pa):
			return e._ok("处理指定目标技能")
		if target.hero_name == "陈子谦" and target.qin_marks > 0 and not target.no_skills and not pa.get("qin_checked",false):
			e.pending_action = {"type":"await_qin","stage":"pre_dodge","player":target.player_id,
					"source":attacker.player_id,"card":pa.card,"amount":1+int(pa.get("bonus",0)),"pre_dodge_pa":pa}
			return e._ok("等待 %s 决定【冰冰冰】" % target.name)
		if not pa.has("flashes") and attacker.hero_name == "余力钧" and attacker.awakened and not attacker.no_skills and e.equipment_color(attacker) == "red":
			pa.flashes = 2
		var locked: Dictionary = pa.get("godfather",{}).get(target.player_id,{})
		var blocked: bool = locked.get("block",e.no_dodge(attacker,target,pa.get("card",{})))
		if pa.get("unanswerable",false) or blocked:
			e._settle_cause_card()
			e._log("%s 不能响应此肘" % target.name)
			return e._resolve_attack_hit(attacker,target,pa)
	if target == null or not target.is_alive or e._has_dodge_answer(target):
		return e._ok(wait_msg)
	e._settle_cause_card()
	return e.respond_dodge(target.player_id, -1)


func _open_duel(pa: Dictionary, wait_msg: String) -> Dictionary:
	## 挂出 await_duel；轮值的那位一张肘都拿不出来就直接判他失败。
	e.pending_action = pa
	var cur: PlayerState = e.players.get(str(pa.get("current", "")))
	if cur != null and not pa.get("asked",false) and e._events.assist(pa,cur.player_id):
		return e._ok("等待代答")
	pa.asked = true
	if cur == null or not cur.is_alive or e._has_attack_answer(cur):
		e._log(wait_msg)
		return e._ok(wait_msg)
	e._settle_cause_card()
	return e.respond_duel(cur.player_id, -1)


func _open_borrow(pa: Dictionary, wait_msg: String) -> Dictionary:
	## 挂出 await_borrow_sword；持有者没有肘可打，这一问就只剩「交出武器」。
	e.pending_action = pa
	var holder: PlayerState = e.players.get(str(pa.get("player", "")))
	if holder == null or not holder.is_alive or e._has_attack_answer(holder):
		e._log(wait_msg)
		return e._ok(wait_msg)
	e._settle_cause_card()
	return e.respond_borrow_sword(holder.player_id, -1)


func _attack_limit_reached(player: PlayerState) -> bool:
	## 每回合限一次【肘】；张飞【咆哮】与诸葛连弩不限次数；
	## 余鑫【肘宗师】多给一次；【肘击】走技能名额（_bypass_attack_limit）不占普通次数。
	if e._bypass_attack_limit:
		return false
	if player.hero_name == "张飞" or player.has_weapon("诸葛连弩"):
		return false
	var limit := 2 if player.hero_name == "余鑫" else 1
	return player.attack_used >= limit


func _armor_blocks_attack(target: PlayerState, card: Dictionary,
		ignore_armor: bool = false, is_fire: bool = false) -> String:
	## 藤甲只挡普通肘，火肘不但穿甲还多烧 1 点（见 _deal_damage）；仁王盾免疫黑色肘。
	## ignore_armor 是【青釭剑】：它连藤甲带仁王盾一起无视。
	if ignore_armor:
		return ""
	if target.has_armor("藤甲") and not is_fire:
		return "【藤甲】使普通【肘】无效"
	if target.has_armor("仁王盾") and e.card_color(card) == "black":
		return "【仁王盾】使黑色【肘】无效"
	return ""


func _bagua_repels(target: PlayerState) -> bool:
	## 【八卦阵】判定：翻出红色视同打出一张【闪】，判定牌进弃牌堆。
	if not target.has_armor("八卦阵"):
		return false
	var judge = e._take_deck_card()
	if judge.is_empty():
		return false
	e._record_play(target.player_id, [judge], [], "reveal", false)
	e._to_discard(judge)
	if e.card_color(judge) == "red":
		e._log("%s 的【八卦阵】判定为红色（【%s】），视同打出【闪】" % [
			target.name, str(judge.get("name", ""))])
		return true
	e._log("%s 的【八卦阵】判定为黑色（【%s】），仍需打出【闪】" % [
		target.name, str(judge.get("name", ""))])
	return false


func attack_convert_skill(player: PlayerState, card: Dictionary, tag: String) -> String:
	## 判断这张牌能否依靠武将技能当【肘】使用，返回技能名（空串表示不能）。
	## 关羽【武圣】：任意红色牌当肘；赵云【龙胆】：闪当肘。
	## 注意：牌本身就是【肘】时返回空串，走正常结算。
	if tag == "attack":
		return ""
	if not e._can_use_as_attack(player, card):
		return ""
	if player.hero_name == "关羽":
		return "武圣"
	if player.hero_name == "赵云":
		return "龙胆"
	## 神·薛祺畅的梅花当肘是「神模式」手动开的，不在这里自动转——
	## 否则模式关着，手里的梅花锦囊也会被吃成肘，决斗/跑操都打不出去。
	return ""


func _attack_max_targets(player: PlayerState) -> int:
	## 【方天画戟】：手里只剩这一张【肘】时能一次点三名对手，
	## 多一个目标就是多挨一刀，所以画戟的那张肘要留到最后再打。
	if player.hero_name == "余力钧" and player.awakened and not player.no_skills:
		return e.seat_order.size() - 1
	if player.has_weapon(e.HALBERD) and player.hand_cards.size() == 1:
		return 3
	return 1


func _play_equipment(player: PlayerState, card: Dictionary) -> Dictionary:
	## 将装备放入对应栏位，替换旧装备（旧装备进弃牌堆）。
	var tag = e.card_tag(card)
	if player.disabled_slots.has(tag):
		return e._fail("这个装备栏已经被【卷死各位】废除")
	if player.hand_cards.find(card) == -1:
		return e._fail("手牌中没有该装备")
	player.hand_cards.erase(card)
	e._events.balance(-1)
	var old: Dictionary = player.equipment.get(tag, {})
	if not old.is_empty():
		e._to_discard(old)
		e.record_discard(player, [old])
		e._after_armor_lost(player, old)
	player.equipment[tag] = card
	if player.hero_name == "余力钧" and not player.no_skills:
		e.gain_mark(player,"练",1)
		if not player.awakened and player.marks["练"] >= 3 and player.max_hp > 1:
			e.pending_action = {"type":"await_skill","skill":"超进化","player":player.player_id}
	match tag:
		"weapon":
			e._log("%s 装备【%s】（攻击范围 %d）" % [player.name, str(card.get("name", "")), int(card.get("attack_range", 1))])
		"armor":
			e._log("%s 装备【%s】" % [player.name, str(card.get("name", ""))])
		"horse_plus":
			e._log("%s 装备【%s】（他人计算与其距离 +1）" % [player.name, str(card.get("name", ""))])
		"horse_minus":
			e._log("%s 装备【%s】（其计算与他人距离 -1）" % [player.name, str(card.get("name", ""))])
	return e._ok("装备了【%s】" % str(card.get("name", "")))


func _unequip(player: PlayerState, slot: String) -> Dictionary:
	## 卸下栏位装备并置入弃牌堆，返回被卸下的牌。
	var old: Dictionary = player.equipment.get(slot, {})
	if old.is_empty():
		return {}
	player.equipment[slot] = {}
	e._to_discard(old)
	e.record_discard(player, [old])
	e._after_armor_lost(player, old)
	return old
