extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")
var e
var settling := false


func _init(engine) -> void:
	e = engine


func ask(owner: PlayerState, skill: String, ctx: Dictionary, text: String, need := 0, other := "") -> bool:
	var pa := {"type":"await_skill","skill":skill,"player":owner.player_id,"prompt":text,
		"need":need,"event":true,"ctx":ctx,"target":other}
	if need > 0 and not owner.hand_cards.any(func(item): return valid_cost(pa,item)):
		return false
	e.pending_action = pa
	return true


func valid_cost(pa: Dictionary, item: Dictionary) -> bool:
	match pa.skill:
		"感恩","OUT":
			return item.get("card_type",-1) == CardData.CardType.BASIC and item.card_id != pa.ctx.get("card",{}).get("card_id",-1)
		"绿尸":
			var inc: Dictionary = pa.ctx.card
			return (inc.get("suit",-1)>=0 and item.suit == inc.suit) or (inc.get("number",0)>0 and item.number == inc.number)
		"gal高手":
			return item.number > pa.ctx.card.number and item.card_id != pa.ctx.card.card_id
		"索牌":
			return item.card_type == pa.ctx.kind
	return true


func activate(p: PlayerState, skill: String, args: Dictionary) -> Dictionary:
	if p.hero_name == "陈冠融":
		if skill == "天才高松灯" and p.marks.get("石",0)>=5:
			p.marks["石"] = 0
			for id in e._alive_ids():
				e.change_favor(p,e.players[id],3)
			e._log("%s 发动【天才高松灯】咕咕嘎嘎！" % p.name)
			return e._ok("已结算")
		if skill == "好感度" and not p.demanded and args.get("kind",-1) in [0,1,2]:
			var queue := []
			for id in e._alive_ids():
				if e.players[id].favor.get(p.player_id,0) == 9:
					queue.append(id)
			if not queue.is_empty():
				p.demanded = true
				request_card({"type":"favor_request","owner":p.player_id,"kind":int(args.kind),"queue":queue})
				return e._ok("依次索牌")
	if p.hero_name != "叶宸哲" or not p.granted_skills.has(skill) or p.costs.has(skill):
		return e._fail("未解锁或已经发动")
	if skill == "皮梭":
		var t: PlayerState = e.players.get(str(args.get("target","")))
		if t == null or not t.is_alive or t == p or t.sealed:
			return e._fail("请选择其他未被封技的存活角色")
		p.costs[skill] = true
		var key := p.player_id + "/皮梭"
		if t.out_sources.has(key):
			return e._ok("OUT 已生效")
		if not t.no_skills and t.granted_skills.has("OUT") and ask(t,"OUT",{"key":key},"弃一张基本牌，阻止本次皮梭？",1):
			return e._ok("等待OUT")
		t.sealed = true
		e._log("%s 被皮梭封技" % t.name)
		return e._ok("已封技")
	if skill != "皮梭王":
		return e._fail("技能无效")
	p.costs[skill] = true
	p.marks["米"] = 0
	remove_from(p,e.deck)
	for id in e.seat_order:
		var holder: PlayerState = e.players[id]
		var old := holder.hand_cards.size()
		remove_from(p,holder.hand_cards)
		if old != holder.hand_cards.size():
			e._check_lianying(holder)
	e._log("皮梭王暂时移出 %d 张牌" % p.removed_cards.size())
	return e._ok("已移出")


func request_card(ctx: Dictionary) -> void:
	while not ctx.queue.is_empty() and e.phase == e.GamePhase.PLAYING:
		var who: PlayerState = e.players[ctx.queue.pop_front()]
		if not who.is_alive:
			continue
		if ask(who,"索牌",ctx,"交出一张%s" % ["基本牌","锦囊牌","装备牌"][ctx.kind],1):
			return
		who.hp -= 1
		if who.hp <= 0:
			e._handle_dying(who,null,ctx)
			return
	e._chain_finished()


func remove_from(owner: PlayerState, pile: Array) -> void:
	for item in pile.duplicate():
		if e.card_tag(item) in ["dodge","peach","yoxi"]:
			pile.erase(item)
			owner.removed_cards.append(item)


func restore(owner: PlayerState) -> void:
	if owner.removed_cards.is_empty():
		return
	e.deck.append_array(owner.removed_cards)
	owner.removed_cards.clear()
	e._shuffle(e.deck)
	e._log("皮梭王移出的牌已洗回牌堆")


func green(ctx: Dictionary) -> bool:
	var t: PlayerState = e.players.get(ctx.target)
	if t == null or t.no_skills or not t.granted_skills.has("绿尸") or ctx.card.get("card_id",-1)<0:
		return false
	return ask(t,"绿尸",ctx,"打出同花色或同点数牌，使来牌无效并置顶？",1)


func exclude_harvest(ctx: Dictionary) -> void:
	while not ctx.order.is_empty():
		var z: PlayerState = e.players[ctx.order.front()]
		if not z.no_skills and z.hero_name == "张梓昊":
			if not ctx.has("ask"):
				ctx.ask = e._alive_ids().duplicate()
			while not ctx.ask.is_empty() and ctx.excluded.size()<e._alive_ids().size()-1:
				var id: String = ctx.ask.pop_front()
				if not ctx.excluded.has(id):
					ask(z,"可靠",ctx,"让家委会对 %s 无效？" % e.players[id].name,0,id)
					return
		ctx.erase("ask")
		ctx.order.pop_front()
	e._trick.deal_harvest(ctx.user,ctx.excluded)


func before_dodge(a: PlayerState,t: PlayerState,pa: Dictionary) -> bool:
	if pa.get("specified",false):
		return false
	if t.hero_name=="陈冠融" and not t.no_skills and a.favor.get(t.player_id,0)==9:
		e._advance_attack(pa,"满好感度，伤害牌失效")
		return true
	if not pa.has("billiard") and not a.no_skills and a.hero_name == "张梓昊" and not pa.get("forced",false):
		pa.billiard = []
		for item in t.hand_cards:
			if e.card_tag(item) == "attack":
				pa.billiard.append(item.card_id)
		pa.next_seat = e.seat_order.find(t.player_id)
	while not pa.get("billiard",[]).is_empty():
		var item: Dictionary = e._find_hand_card(t,pa.billiard.pop_front())
		if item.is_empty():
			continue
		var rival: PlayerState
		for i in e.seat_order.size():
			pa.next_seat = (pa.next_seat+1)%e.seat_order.size()
			var p: PlayerState = e.players[e.seat_order[pa.next_seat]]
			if p == a or p == t or not p.is_alive or not e.foes_of(t.player_id).has(p.player_id):
				continue
			if e._big_dan_blocks(t,p,"attack") or e._armor_blocks_attack(p,item,t.has_weapon("青釭剑"),t.has_weapon(e.FIRE_FAN)) != "":
				continue
			rival = p
			break
		if rival == null:
			pa.billiard.clear()
			break
		e._discard_hand_card(t,item)
		e.record_active_play(t.player_id,[item],[rival.player_id])
		e._open_dodge({"type":"await_dodge","target":rival.player_id,"attacker":t.player_id,"card":item,
			"single":true,"forced":true,"outer":pa,"is_fire":t.has_weapon(e.FIRE_FAN),"ignore_armor":t.has_weapon("青釭剑")}, "台球，请响应")
		return true
	if not pa.has("paid"):
		pa.paid = false
		if t.hero_name == "张梓昊" and not t.no_skills:
			if not ask(a,"感恩",pa,"弃置一张基本牌以继续攻击张梓昊？",1):
				e._advance_attack(pa,"未支付感恩，此肘对张梓昊失效")
			return true
	if not pa.has("green_checked") and pa.get("single",false) and not pa.get("unanswerable",false):
		pa.green_checked = true
		if green(pa):
			return true
	if assist(pa,t.player_id):
		return true
	pa.specified = true
	return false


func reply(p: PlayerState,pa: Dictionary,yes: bool,cards: Array) -> Dictionary:
	var ctx: Dictionary = pa.ctx
	if yes and pa.need and (cards.is_empty() or not valid_cost(pa,cards[0])):
		return e._fail("所选牌不符合条件")
	if pa.skill == "索牌" and not yes:
		cards = p.hand_cards.filter(func(item): return valid_cost(pa,item))
		if cards.is_empty():
			return e._fail("没有可交的牌")
	e.pending_action = {}
	match pa.skill:
		"饮油":
			if yes:
				e.draw_cards(p.player_id,1)
			e._competition.next_record(ctx)
		"muscle":
			if yes and p.marks.get("练",0) > 0:
				p.marks["练"] -= 1
				recover_material(p,ctx)
			e._chain_finished()
		"还要学数学呢":
			e._competition.record_reply(p,ctx,yes)
		"可靠":
			if yes:
				ctx.excluded.append(pa.target)
			exclude_harvest(ctx)
		"感恩":
			if yes:
				e._discard_hand_card(p,cards[0])
				e.record_discard(p, [cards[0]])
				ctx.paid = true
				e._open_dodge(ctx,"继续响应")
			else:
				e._advance_attack(ctx,"感恩未支付")
		"gal高手":
			if yes:
				e._log("%s 展示 %s 并代答" % [p.name,e.card_label(cards[0])])
				ctx.protected = pa.target
				ctx.helpers = []
			match ctx.type:
				"await_dodge":
					if yes:
						ctx.target = p.player_id
						ctx.specified = true
						ctx.erase("godfather")
						ctx.erase("unanswerable")
					e._open_dodge(ctx,"继续响应")
				"await_aoe":
					if yes:
						ctx.queue[0] = p.player_id
						ctx.assisted = true
					ctx.checked = true
					e.pending_action = ctx
					e._aoe_advance(ctx)
				"await_competition":
					if yes:
						ctx.target = p.player_id
					e._competition.offer(ctx)
				"await_duel":
					if yes:
						ctx.current = p.player_id
					e._open_duel(ctx,"继续垫脚")
		"绿尸":
			if yes:
				e.play_response(p,cards[0])
				var idx: int = e.discard_pile.find_custom(func(item): return item.card_id == ctx.card.card_id)
				if idx>=0:
					e.deck.push_front(e.discard_pile.pop_at(idx))
				elif ctx.get("stage")=="judge":
					e.deck.push_front(ctx.card)
				e._mark_resolving_kept(ctx.card)
				if ctx.has("outer"):
					e._advance_attack(ctx,"绿尸")
				else:
					e._chain_finished()
			elif ctx.get("type")=="await_dodge":
				e._open_dodge(ctx,"继续响应")
			elif ctx.get("stage")=="judge":
				e.pending_action = ctx
				e._close_nullify()
			else:
				e._trick.begin_counter(ctx)
		"OUT":
			if yes:
				e._discard_hand_card(p,cards[0])
				e.record_discard(p, [cards[0]])
				p.out_sources[ctx.key] = true
			else:
				p.sealed = true
			e._back_to_play()
		"索牌":
			e._consume_hand_card(p,cards[0])
			e.players[ctx.owner].hand_cards.append(cards[0])
			e.on_hand_gain(e.players[ctx.owner],1)
			request_card(ctx)
	return e._ok("技能结算")


func exchange(p: PlayerState, args: Dictionary) -> Dictionary:
	var a: PlayerState = e.players.get(str(args.get("first","")))
	var b: PlayerState = e.players.get(str(args.get("second","")))
	if p.hero_name!="施子诚" or p.no_skills or not p.is_alive or a == null or b == null or a == b or p == a or p == b or not a.is_alive or not b.is_alive or p.costs.has("团结铜鞋"):
		return e._fail("须选两名其他存活角色，每回合限一次")
	var deck: Array = a.hand_cards + b.hand_cards
	var positions = args.get("positions",[])
	if not positions is Array or positions.size() != deck.size():
		return e._fail("按牌背位置指定完整排列")
	var order := []
	for index in positions:
		if typeof(index) not in [TYPE_INT,TYPE_FLOAT] or index != int(index) or index<0 or index>=deck.size() or order.has(deck[int(index)]):
			return e._fail("牌背编号无效")
		order.append(deck[int(index)])
	p.costs["团结铜鞋"] = true
	var odd := order.size()%2
	if odd:
		if e.deck.is_empty():
			e._reshuffle()
		if e.deck.is_empty():
			p.costs.erase("团结铜鞋")
			return e._fail("没有可补的牌")
		order.append(e.deck.pop_back())
	var half := order.size()>>1
	var gained_a := order.slice(0,half).filter(func(item):return not a.hand_cards.has(item)).size()
	var gained_b := order.slice(half).filter(func(item):return not b.hand_cards.has(item)).size()
	a.hand_cards = order.slice(0,half)
	b.hand_cards = order.slice(half)
	e.on_hand_gain(a,gained_a)
	e.on_hand_gain(b,gained_b)
	balance(odd)
	return e._ok("暗置均分完成")


func balance(delta: int) -> void:
	var p: PlayerState = e.current_player()
	if settling or e.dealing or delta==0 or p==null or not p.is_alive or p.no_skills or p.hero_name!="施子诚" or e.turn_phase==e.TurnPhase.DISCARD:
		return
	settling = true
	if delta<0:
		e.draw_cards(p.player_id,-delta)
	else:
		var dropped := p.hand_cards.slice(0,mini(delta,p.hand_cards.size()))
		for item in dropped:
			e._discard_hand_card(p,item)
		e.record_discard(p, dropped)
	settling = false


func assist(ctx: Dictionary, who: String) -> bool:
	var item: Dictionary = ctx.get("card",{})
	if item.get("number",0)<=0 or item.get("card_id",-1)<0:
		return false
	if not ctx.has("helpers"):
		ctx.helpers = e._alive_ids().duplicate()
	while not ctx.helpers.is_empty():
		var helper: PlayerState = e.players[ctx.helpers.pop_front()]
		if ctx.get("type") == "await_competition" and helper.player_id == ctx.source:
			continue
		if helper.hero_name == "陈冠融" and not helper.no_skills and helper.player_id != who and helper.distance_to(who,e.seat_order,e.players)<=helper.attack_range():
			if ask(helper,"gal高手",ctx,"展示一张点数更大的牌，替 %s 响应？" % e.players[who].name,1,who):
				return true
	return false


func assist_done(ctx: Dictionary, helper: PlayerState, amount: int) -> void:
	if ctx.has("protected"):
		e.change_favor(helper,e.players[ctx.protected],maxi(1,amount*2))
		ctx.erase("protected")


func recover_material(owner: PlayerState, ctx: Dictionary) -> void:
	# 伤者已先取得的牌不再位于弃牌堆。只回收有唯一编号的实际材料。
	if owner == null or not owner.is_alive or owner.no_skills or owner.player_id!=ctx.get("recover",""):
		return
	var id := int(ctx.get("material_id",-1))
	if id < 0:
		return
	for item in e.discard_pile:
		if item.get("card_id",-2)==id:
			e.discard_pile.erase(item)
			e._mark_resolving_kept(item)
			owner.hand_cards.append(item)
			e.on_hand_gain(owner,1)
			return
