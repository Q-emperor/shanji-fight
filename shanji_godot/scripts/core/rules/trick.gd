## 规则块：TrickRules（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。
##
## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。
## 改函数签名时记得同步 game_engine.gd 里的转发壳。
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）


func _init(engine) -> void:
	e = engine


func _play_stratagem(player: PlayerState, card: Dictionary, tag: String, targets: Array[String],
		convert_skill: String = "") -> Dictionary:
	if tag == "nullification":
		return e._fail("【烦死了】需在锦囊结算前作为响应打出")

	if tag == "delay":
		## 延时锦囊：给自己挂一个倒计时，三回合后摸三张。
		player.delayed_draw = 3
		e._log("%s 使用【延时锦囊】：第 3 回合开始时摸 3 张牌" % player.name)
		return e._ok("延时锦囊已挂起")

	if tag == "void":
		## 无：拆掉别人判定区的延时锦囊；自己已受伤时改为摸两张。
		if targets.is_empty():
			return e._fail("请选择目标")
		var target: PlayerState = e.players.get(targets[0])
		if target == null or not target.is_alive or target.player_id == player.player_id:
			return e._fail("无效的目标")
		var pick := -1
		for i in target.judge_area.size():
			var c: Dictionary = target.judge_area[i]
			if e.card_tag(c) == "indulgence" or e.card_tag(c) == "lightning":
				pick = i
				break
		if player.hp < player.max_hp:
			e.draw_cards(player.player_id, 2)
			e._log("%s 使用【无】（受伤转化）：摸 2 张牌" % player.name)
			return e._ok("摸 2 张牌")
		if pick < 0:
			return e._fail("%s 判定区里没有延时锦囊" % target.name)
		var removed: Dictionary = target.judge_area[pick]
		target.judge_area.remove_at(pick)
		e.discard_pile.append(removed)
		e.record_discard(target, [removed])
		e._log("%s 使用【无】，弃置了 %s 判定区的【%s】" % [player.name, target.name,
				str(removed.get("name", ""))])
		return e._ok("已弃置延时锦囊")

	if tag == "dice":
		## 骰子：猜 6 点。中了 1 点伤害，没中自己摸 1 张。
		if targets.is_empty():
			return e._fail("请选择目标")
		var dice_target: PlayerState = e.players.get(targets[0])
		if dice_target == null or not dice_target.is_alive or dice_target.player_id == player.player_id:
			return e._fail("无效的目标")
		var roll: int = int(e._rng.randi_range(1, 6))
		if roll == 6:
			e._log("%s 掷出【骰子】6 点：对 %s 造成 1 点伤害" % [player.name, dice_target.name])
			e._deal_damage(player, dice_target, 1)
		else:
			e._log("%s 掷出【骰子】%d 点：没猜中，自己摸 1 张" % [player.name, roll])
			e.draw_cards(player.player_id, 1)
		return e._ok("骰子结算")

	if tag == "competition":
		if targets.size() != 1 or targets[0] not in e._alive_ids_without(player.player_id):
			return e._fail("请指定自己以外的一名存活角色")
		e._log("%s 对 %s 使用【%s】" % [player.name,e.players[targets[0]].name,card.name])
		e._competition.on_use(player,card,targets[0])
		return e._ok("竞赛已发起")
	if tag == "duel":
		# 垫脚：拼【肘】，先不出者受 1 点伤害
		if targets.is_empty():
			return e._fail("请选择目标")
		var target: PlayerState = e.players.get(targets[0])
		if target == null or not target.is_alive or target.player_id == player.player_id:
			return e._fail("无效的目标")
		if e._big_dan_blocks(player, target, "duel"):
			return e._fail("%s 的【Big胆】让他无法成为你【垫脚】的目标" % target.name)
		e._log("%s 对 %s 使用【垫脚】" % [player.name, target.name])
		e._open_nullify(player, card, {"stage":"duel","initiator":player.player_id,"target":target.player_id,"recover":player.player_id if convert_skill=="想玩" else ""})
		return e._ok("等待【烦死了】响应")

	if tag == "barbarian" or tag == "archery":
		# 群体锦囊：其余存活者逐人响应（跑操出肘 / 月考出闪）
		e._log("%s 使用【%s】" % [player.name, str(card.get("name", ""))])
		start_group(player, card, tag)
		return e._ok("依次结算")

	if tag == "draw2":
		var trick := card.duplicate()
		trick["name"] = "底盘"
		_open_nullify(player, trick, {"stage":"draw2", "target":player.player_id, "trick_tag":"draw2"})
		return e._ok("使用底盘")

	if tag == "discard" or tag == "steal":
		# 小测 / 融侨楼废墟（牵要求距离 1 以内）
		if targets.is_empty():
			return e._fail("请选择目标")
		var target: PlayerState = e.players.get(targets[0])
		if target == null or not target.is_alive or target.player_id == player.player_id:
			return e._fail("无效的目标")
		if target.hand_cards.is_empty() and target.equipment_cards().is_empty():
			return e._fail("%s 没有可以被拆/牵的牌" % target.name)
		if tag == "steal":
			if target.hero_name == "陈裕宸" and not target.no_skills:
				return e._fail("【大洋の彼岸】不能成为目标")
			if target.hero_name == "陆逊":
				return e._fail("%s 的【谦逊】使其不能成为【融侨楼废墟】的目标" % target.name)
			var dist = player.distance_to(target.player_id, e.seat_order, e.players)
			if dist > 1 and (player.hero_name != "陈日炫" or player.no_skills):
				return e._fail("目标距离太远（距离 %d）" % dist)
		if convert_skill != "":
			e._log("%s 发动【%s】，以【%s】当【%s】对 %s 使用" % [
				player.name, convert_skill, str(card.get("name", "")),
				"小测" if tag == "discard" else "融侨楼废墟", target.name])
		else:
			e._log("%s 对 %s 使用【%s】" % [player.name, target.name, str(card.get("name", ""))])
		e._open_nullify(player, card, {
			"stage": "pick", "mode": tag,
			"user": player.player_id, "target": target.player_id,
		})
		return e._ok("等待【烦死了】响应")

	if tag == "harvest":
		# 家委会（五谷丰登）：亮出等同存活人数的牌，从使用者起按座位各选一张
		e._log("%s 使用【家委会】" % player.name)
		_open_harvest(player.player_id)
		return e._ok("依次选牌")

	if tag == "indulgence":
		# 音游（乐不思蜀）：无距离限制，进目标判定区，按判定花色生效
		if targets.is_empty():
			return e._fail("请选择目标")
		var target: PlayerState = e.players.get(targets[0])
		if target == null or not target.is_alive or target.player_id == player.player_id:
			return e._fail("无效的目标")
		if target.hero_name == "陈裕宸" and not target.no_skills:
			return e._fail("【大洋の彼岸】不能成为目标")
		if e._judge_area_has(target, "indulgence"):
			return e._fail("%s 的判定区已有【音游】" % target.name)
		if e._big_dan_blocks(player, target, "indulgence"):
			return e._fail("%s 的【Big胆】让他无法成为你【音游】的目标" % target.name)
		e._log("%s 对 %s 使用【音游】" % [player.name, target.name])
		return place_delay(player,target,card)

	if tag == "lightning":
		# 直升机（闪电）：放进自己的判定区，判定为黑桃 2~9 受 3 点雷电伤害
		if e._judge_area_has(player, "lightning"):
			return e._fail("你的判定区已有【直升机】")
		e._log("%s 使用【直升机】，放入自己的判定区" % player.name)
		return place_delay(player,player,card)

	if tag == "peach_garden":
		e._log("%s 使用【放假】" % player.name)
		start_group(player, card, tag)
		return e._ok("依次回复体力")

	if tag == "borrow_sword":
		# 借刀杀人：targets[0]=武器持有者，targets[1]=被攻击者
		if targets.size() < 2:
			return e._fail("请选择武器持有者与攻击目标")
		var holder: PlayerState = e.players.get(targets[0])
		var victim: PlayerState = e.players.get(targets[1])
		if holder == null or not holder.is_alive or holder.player_id == player.player_id:
			return e._fail("武器持有者无效")
		if holder.equipment.get("weapon", {}).is_empty():
			return e._fail("目标没有装备武器")
		if victim == null or not victim.is_alive or victim.player_id == holder.player_id:
			return e._fail("被攻击者无效")
		# 2V2：借刀的两个目标都是「指定目标」，队友一律排除（引擎兜 UI/机器人之选）
		var legal = e.foes_of(player.player_id)
		if not legal.has(targets[0]) or not legal.has(targets[1]):
			return e._fail("队友不能成为【借刀杀人】的目标")
		if e._big_dan_blocks(holder,victim,"attack"):
			return e._fail("【Big胆】禁止持武器者攻击该目标")
		if not e.foes_of(holder.player_id).has(victim.player_id):
			return e._fail("被攻击者不能成为持武器者的目标")
		var dist = holder.distance_to(victim.player_id, e.seat_order, e.players)
		if dist > holder.attack_range():
			return e._fail("武器持有者攻击范围不足（距离 %d，范围 %d）" % [dist, holder.attack_range()])
		e._log("%s 对 %s 使用【借刀杀人】，要求 %s 攻击 %s" % [
			player.name, str(card.get("name", "")), holder.name, victim.name])
		e._open_nullify(player, card, {
			"stage": "borrow", "borrower": player.player_id,
			"weapon_holder": holder.player_id, "victim": victim.player_id,
		})
		return e._ok("等待【烦死了】响应")

	return e._fail("无法使用该牌")


func _open_nullify(user: PlayerState, card: Dictionary, stage: Dictionary) -> void:
	# 首轮包括使用者。反制只改变当前目标的有效性。
	var pa = stage.duplicate(true)
	pa["type"] = "await_nullify"
	pa["user"] = user.player_id
	pa["trick_name"] = str(card.get("name", ""))
	pa["trick_tag"] = stage.get("trick_tag", e.card_tag(card))
	pa["effective"] = true
	pa["card"] = card
	if stage.get("stage") in ["competition","duel","pick"] and stage.get("target","") != user.player_id:
		var other: PlayerState = e.players.get(stage.target)
		if other != null and other.hero_name == "刘晓珲" and not other.no_skills and e._nullify_ask_order("").is_empty():
			# 同时有烦死了时优先权未定，暂不插入爱玩。
			e.pending_action = {"type":"await_skill","skill":"爱玩","player":other.player_id,
					"target":user.player_id,"before":pa}
			return
	if pa.stage in ["competition","duel","pick"] and e._events.green(pa):
		return
	begin_counter(pa)


func begin_counter(pa: Dictionary) -> void:
	pa["ask_queue"] = counter_order(pa)
	e.pending_action = pa
	if pa["ask_queue"].is_empty():
		e._close_nullify()


## 先询问抵消。所有人放弃后才从牌堆取出判定牌。
func open_judge_nullify(player: PlayerState, card: Dictionary, _judged: Dictionary, tag: String) -> void:
	var pa := {
		"type": "await_nullify",
		"user": "",
		"trick_name": str(card.get("name", "")),
		"trick_tag": tag,
		"effective": true,
		"card": card,
		"stage": "judge_effect",
		"target": player.player_id,
		"judge_tag": tag,
		"ask_queue": counter_order({"target":player.player_id}),
	}
	e.pending_action = pa
	if pa["ask_queue"].is_empty():
		e._close_nullify()


func _alive_ids_without(exclude_pid: String) -> Array[String]:
	var ids: Array[String] = []
	for pid in e.seat_order:
		if pid != exclude_pid and e.players[pid].is_alive:
			ids.append(pid)
	return ids


func _holds_nullification(pid: String) -> bool:
	var p: PlayerState = e.players.get(pid)
	if p == null:
		return false
	for card in p.hand_cards:
		if int(card.get("card_id",-1)) != int(e._casting_card.get("card_id",-2)) and e._can_use_as_nullification(p, card):
			return true
	return false


## 无懈询问链只问「活着且手里真有无懈」的人：把打不出牌的人也排进队列，
## 等于让整桌等他一个人点一下「不出」，一条锦囊能拖到一分钟。
func _nullify_ask_order(exclude_pid: String) -> Array[String]:
	var ids: Array[String] = []
	for pid in e._alive_ids_without(exclude_pid):
		if e._holds_nullification(pid):
			ids.append(pid)
	return ids


func _close_nullify() -> void:
	## 询问链结束：被抵消则回得出牌；否则按 stage 启动真正的结算。
	var pa = e.pending_action
	e.pending_action = {}
	if not bool(pa.get("effective", true)):
		var stage0 := str(pa.get("stage", ""))
		if stage0 == "group":
			resume_group(pa, false)
			return
		if stage0 == "judge_effect":
			e._log("【%s】的判定被【烦死了】抵消" % str(pa.get("trick_name", "")))
			var who0: PlayerState = e.players.get(str(pa.get("target", "")))
			if who0 != null and not who0.judge_area.is_empty():
				e._to_discard(who0.judge_area.pop_front())
			e._judge_next(who0)
			return
		e._log("【%s】被【烦死了】抵消" % str(pa.get("trick_name", "")))
		# 延时锦囊从手牌直接进判定区，被抵消时要自己收进弃牌堆
		e._back_to_play()
		return
	if pa.get("stage") in ["competition","duel","pick","judge"] and pa.get("target","") != pa.user:
		var actor: PlayerState = e.players.get(pa.user)
		if actor != null and actor.hero_name == "刘晓珲" and not actor.no_skills:
			actor.aiwan_target = pa.target
	match str(pa.get("stage", "")):
		"competition":
			e._competition.start(pa)
		"duel":
			var initiator = str(pa.get("initiator", ""))
			var target = str(pa.get("target", ""))
			var a: PlayerState = e.players.get(initiator)
			var b: PlayerState = e.players.get(target)
			if a == null or b == null or not a.is_alive or not b.is_alive:
				e._back_to_play()
				return
			# 被垫脚者先出肘
			if b.hero_name == "陈冠融" and not b.no_skills and a.favor.get(b.player_id,0) == 9:
				e._back_to_play()
				return
			e._open_duel({"type": "await_duel", "initiator": initiator,
					"current": target, "other": initiator,"card":pa.card,"recover":pa.get("recover",""),"material_id":int(pa.card.get("card_id",-1))},
					"轮到 %s 响应【垫脚】" % b.name)
		"group":
			resume_group(pa, true)
		"draw2":
			e.draw_cards(str(pa.user), 2)
			e._back_to_play()
		"pick":
			e._open_pick_card(str(pa.get("user", "")), str(pa.get("target", "")), str(pa.get("mode", "discard")))
		"borrow":
			var holder: PlayerState = e.players.get(str(pa.get("weapon_holder", "")))
			if holder == null or not holder.is_alive or holder.equipment.get("weapon", {}).is_empty():
				e._back_to_play()
				return
			e._open_borrow({
				"type": "await_borrow_sword",
				"player": holder.player_id,
				"victim": str(pa.get("victim", "")),
				"borrower": str(pa.get("borrower", "")),
				"weapon": holder.equipment["weapon"],
			}, "轮到 %s 响应【借刀杀人】" % holder.name)
		"judge":
			var target: PlayerState = e.players.get(str(pa.get("target", "")))
			var trick: Dictionary = pa.get("card", {})
			if target == null or not target.is_alive or trick.is_empty():
				e._to_discard(trick)
				e._back_to_play()
				return
			target.judge_area.append(trick)
			e._mark_resolving_kept(trick)
			e._log("%s 的判定区多了【%s】" % [target.name, str(trick.get("name", ""))])
			e._back_to_play()
		"judge_effect":
			var who: PlayerState = e.players.get(str(pa.get("target", "")))
			if who == null or not who.is_alive:
				e._back_to_play()
				return
			e._turn.reveal_next(who)
		_:
			e._back_to_play()


func _prune_nullify_queue(pa: Dictionary) -> void:
	## 恢复无懈询问链时剔除已死亡/濒死的询问对象；队列空则直接结算。
	var queue: Array = pa.get("ask_queue", [])
	while not queue.is_empty():
		var p: PlayerState = e.players.get(str(queue[0]))
		if p != null and p.is_alive and not p.is_dying:
			break
		queue.pop_front()
	if queue.is_empty():
		e._close_nullify()


func _open_pick_card(user_id: String, target_id: String, mode: String) -> void:
	## 拆/牵的选牌窗口：手牌只给数量占位，装备明牌。
	var user: PlayerState = e.players.get(user_id)
	var target: PlayerState = e.players.get(target_id)
	if user == null or target == null or not user.is_alive or not target.is_alive:
		e._back_to_play()
		return
	var options: Array[Dictionary] = []
	for _card in target.hand_cards:
		options.append({"card_id": int(_card.get("card_id", -1)), "name": "手牌", "hidden": true})
	for card in target.equipment_cards():
		options.append({"card_id": int(card.get("card_id", -1)), "name": str(card.get("name", "")), "hidden": false, "face": card.duplicate()})
	if options.is_empty():
		e._back_to_play()
		return
	e.pending_action = {
		"type": "await_pick_card", "player": user_id, "target": target_id,
		"mode": mode, "options": options,
	}
	e._log("轮到 %s 选择要%s的牌" % [user.name, "弃置" if mode == "discard" else "获得"])


func _judge_area_has(player: PlayerState, tag: String) -> bool:
	## 判定区里同名延时锦囊只能有一张。
	for card in player.judge_area:
		if e.card_tag(card) == tag:
			return true
	return false


func _open_harvest(user_id: String) -> void:
	e._events.exclude_harvest({"user":user_id,"order":e._alive_ids().duplicate(),"excluded":[]})


func deal_harvest(user_id: String, excluded: Array) -> void:
	## 家委会（五谷丰登）：亮出等同存活人数的牌，从使用者起按座位各选一张。
	var user: PlayerState = e.players.get(user_id)
	if user == null or not user.is_alive or e.phase != e.GamePhase.PLAYING:
		e._back_to_play()
		return
	var pool: Array[Dictionary] = []
	if e.deck.size() < e._alive_ids().size():
		e._reshuffle()
	for _i in e._alive_ids().size():
		var card = e._take_deck_card()
		if card.is_empty():
			break
		pool.append(card)
	if pool.is_empty():
		e._log("牌堆已空，【家委会】无牌可发")
		e._back_to_play()
		return
	var queue: Array[String] = []
	var n = e.seat_order.size()
	var idx = maxi(0, e.seat_order.find(user_id))
	for step in n:
		var pid = str(e.seat_order[(idx + step) % n])
		if (e.players[pid] as PlayerState).is_alive and not excluded.has(pid):
			queue.append(pid)
	e.pending_action = {"type": "await_harvest", "user": user_id, "pool": pool, "queue": queue}
	e._log("【家委会】亮出 %d 张牌，从 %s 开始每人选一张" % [pool.size(), user.name])
	e._open_harvest_pick()


func _grant_harvest(pid: String, card: Dictionary) -> void:
	var player: PlayerState = e.players.get(pid)
	if player == null or card.is_empty():
		return
	player.hand_cards.append(card)
	e.on_hand_gain(player,1)
	e._events.balance(1)
	e._log("%s 获得【%s】" % [player.name, str(card.get("name", ""))])


func _open_harvest_pick() -> void:
	## 把选牌窗口指向队列里下一个能选的人；没人可选就收尾。
	var pa = e.pending_action
	if e._pending_type() != "await_harvest":
		return
	var queue: Array = pa.get("queue", [])
	while not queue.is_empty():
		var p: PlayerState = e.players.get(str(queue[0]))
		if p != null and p.is_alive and not p.is_dying:
			break
		queue.pop_front()
	var pool: Array = pa.get("pool", [])
	if queue.is_empty() or pool.is_empty():
		e._finish_harvest()
		return
	if not pa.get("checked", false):
		ask_group(pa)
		return
	pa.erase("checked")
	if pool.size() == 1:
		## 只剩一张牌、又只剩一位还没拿：没什么可选的，直接把这张给他并收尾，
		## 别再让桌面弹一次只有一张牌、只能点「确定」的问句。
		var last = str(queue[0])
		queue.pop_front()
		e._grant_harvest(last, pool.pop_back())
		e._finish_harvest()
		return
	pa["picker"] = str(queue[0])
	e._log("轮到 %s 选牌" % (e.players[str(queue[0])] as PlayerState).name)


func respond_harvest(pid: String, card_id: int) -> Dictionary:
	## await_harvest 响应：从亮出的牌里取一张进手牌。
	if e._pending_type() != "await_harvest":
		return e._fail("当前不需要选牌")
	var pa = e.pending_action
	if pid != str(pa.get("picker", "")):
		return e._fail("还没轮到你选牌")
	var player: PlayerState = e.players.get(pid)
	if player == null or not player.is_alive:
		e._finish_harvest()
		return e._fail("玩家不存在")
	var pool: Array = pa.get("pool", [])
	var chosen: Dictionary = {}
	for card in pool:
		if int(card.get("card_id", -1)) == card_id:
			chosen = card
			break
	if chosen.is_empty():
		return e._fail("亮出的牌里没有这一张")
	pool.erase(chosen)
	e._grant_harvest(pid, chosen)
	(pa.get("queue", []) as Array).pop_front()
	e._open_harvest_pick()
	return e._ok("已选择【%s】" % str(chosen.get("name", "")))


func _finish_harvest() -> void:
	## 家委会收尾：没人领走的牌进弃牌堆。
	var pa = e.pending_action
	e.pending_action = {}
	if pa.is_empty():
		return
	for card in (pa.get("pool", []) as Array):
		e._to_discard(card)
	e._back_to_play()


func respond_fanjian(pid: String, suit: String) -> Dictionary:
	## await_fanjian 响应：被【反间】的人猜一个花色，牌归他；猜错挨 1 点。
	if e._pending_type() != "await_fanjian":
		return e._fail("当前不需要响应")
	var pa = e.pending_action
	if pid != str(pa.get("target", "")):
		return e._fail("不是你的响应")
	var source: PlayerState = e.players.get(str(pa.get("source", "")))
	var target: PlayerState = e.players.get(pid)
	if source == null or target == null or not target.is_alive:
		e.pending_action = {}
		e._back_to_play()
		return e._fail("响应异常")
	var card: Dictionary = pa.get("card", {})
	## 问话还挂在桌上的这段时间里，那张牌可能已被顺走或拆掉：
	## 牌都不在了就没得猜，这一手原样收回（服务器那版同样判空）。
	e.pending_action = {}
	if card.is_empty() or e._find_hand_card(source, int(card.get("card_id", -1))).is_empty():
		e._back_to_play()
		return e._ok("那张牌已不在 %s 手里" % source.name)
	source.hand_cards.erase(card)
	target.hand_cards.append(card)
	e._log("%s 猜测花色为【%s】，拿到的牌是【%s %s %s】" % [
			target.name, suit, CardData.suit_name(int(card.get("suit", 0))),
			CardData.rank_label(int(card.get("number", 1))), str(card.get("name", ""))])
	if suit != CardData.suit_name(int(card.get("suit", 0))):
		e._log("花色猜错，%s 受到 1 点伤害" % target.name)
		e._deal_damage(source, target, 1, {})
	else:
		e._log("花色猜对，%s 不受伤害" % target.name)
	## 猜错把人打进濒死时，求桃那一问已经挂在桌上，别拿 await_play 把它盖掉。
	if e._blocking_pending():
		return e._ok("%s 进入濒死" % target.name)
	e._back_to_play()
	return e._ok("%s 拿到了那张牌" % target.name)


func respond_nullify(pid: String, play: bool, card_id: int = -1) -> Dictionary:
	## await_nullify 链响应：轮到队列首位玩家决定是否打出【烦死了】。
	if e._pending_type() != "await_nullify":
		return e._fail("当前不需要响应【烦死了】")
	var pa = e.pending_action
	var queue: Array = pa.get("ask_queue", [])
	if queue.is_empty() or pid != str(queue[0]):
		return e._fail("还没轮到你响应")

	if play:
		var player: PlayerState = e.players.get(pid)
		if player == null or not player.is_alive:
			return e._fail("玩家不存在")
		var card = e._find_hand_card(player, card_id)
		if card.is_empty() or not e._can_use_as_nullification(player, card):
			return e._fail("你没有【烦死了】")
		e.play_response(player, card)
		pa["effective"] = not bool(pa.get("effective", true))
		e._log("%s 打出【烦死了】" % player.name)
		# 出牌者之外，手里还有无懈的人重新轮询一遍
		pa["ask_queue"] = counter_order(pa,pid)
		if pa["ask_queue"].is_empty():
			e._close_nullify()
		return e._ok("无懈状态已翻转")

	queue.pop_front()
	if queue.is_empty():
		e._close_nullify()
	return e._ok("放弃无懈")


func start_group(player: PlayerState, card: Dictionary, tag: String, after: Dictionary = {}) -> void:
	var order: Array[String] = []
	var start: int = e.seat_order.find(player.player_id)
	for i in e.seat_order.size():
		var pid: String = e.seat_order[(start + i) % e.seat_order.size()]
		if (i != 0 or tag == "peach_garden") and e.players[pid].is_alive:
			order.append(pid)
	e.pending_action = {"type":"await_aoe", "source":player.player_id, "queue":order,
			"trick_name":str(card.name), "trick_tag":tag, "card":card}
	if not after.is_empty():
		e.pending_action.after_qin = after
	_aoe_advance(e.pending_action)


# 保存的是本次群体牌的剩余队列，不能把上一个人的抵消状态带到下一人。
func ask_group(state: Dictionary) -> void:
	var harvest: bool = state.type == "await_harvest"
	var tag: String = "harvest" if harvest else state.trick_tag
	var title: String = "家委会" if harvest else state.trick_name
	var user: PlayerState = e.players[state.user if harvest else state.source]
	_open_nullify(user, {"name":title}, {"stage":"group", "target":state.queue[0],
			"trick_tag":tag, "continuation":state})


func resume_group(pa: Dictionary, effective: bool) -> void:
	var state: Dictionary = pa.continuation
	e.pending_action = state
	if effective:
		state.checked = true
	else:
		var pid: String = state.queue.pop_front()
		e._log("【烦死了】只抵消【%s】对 %s 的效果" % [pa.trick_name, e.players[pid].name])
	if state.type == "await_harvest":
		_open_harvest_pick()
	else:
		_aoe_advance(state)


func _aoe_advance(pa: Dictionary) -> void:
	## 群体锦囊逐人推进：跳过已死者与藤甲免疫者，直至无人可响应。
	if e.phase != e.GamePhase.PLAYING:
		e.pending_action = {}
		return
	var queue: Array = pa.get("queue", [])
	while not queue.is_empty():
		var pid = str(queue[0])
		var p: PlayerState = e.players.get(pid)
		if p == null or not p.is_alive or p.is_dying:
			queue.pop_front()
			continue
		if not pa.get("assisted",false) and p.hero_name == "陈冠融" and not p.no_skills and pa.trick_tag in ["archery","barbarian"] and e.players[pa.source].favor.get(pid,0) == 9:
			queue.pop_front()
			continue
		if not pa.get("assisted",false) and p.has_armor("藤甲") and str(pa.get("trick_tag", "")) in ["barbarian", "archery"]:
			queue.pop_front()
			e._log("%s 的【藤甲】生效，免疫【%s】" % [p.name, str(pa.get("trick_name", ""))])
			continue
		if pa.trick_tag == "peach_garden" and p.hp >= p.max_hp:
			queue.pop_front()
			continue
		if not pa.get("checked", false):
			ask_group(pa)
			return
		pa.erase("checked")
		if pa.trick_tag == "peach_garden":
			queue.pop_front()
			e._heal_player(p, 1, e.players.get(pa.source))
			continue
		if not pa.has("assisted") and e._events.assist(pa,pid):
			return
		pa.erase("helpers")
		pa.erase("assisted")
		if not e._has_aoe_answer(p, str(pa.get("trick_tag", ""))):
			## 手里一张能顶的都没有，这一问只剩「挨一下」一个答案，当场替他答完。
			## respond_aoe 结尾自己会把队列推到下一位，这里不能再往下走。
			e._settle_cause_card()
			e.respond_aoe(pid, -1)
			return
		e._log("轮到 %s 响应【%s】" % [p.name, str(pa.get("trick_name", ""))])
		return
	if pa.has("after_qin"):
		e.pending_action = {}
		e._damage._resume_after_qin(pa.after_qin, "月考结算完毕")
		return
	e._chain_finished()


func respond_aoe(pid: String, card_id: int = -1) -> Dictionary:
	## await_aoe 响应：跑操需出【肘】（关羽红色/赵云闪可替代），
	## 月考需出【闪】（赵云肘可替代），否则受 1 点伤害。
	if e._pending_type() != "await_aoe":
		return e._fail("当前不需要响应")
	var pa = e.pending_action
	var queue: Array = pa.get("queue", [])
	if queue.is_empty() or pid != str(queue[0]):
		return e._fail("还没轮到你响应")
	var player: PlayerState = e.players.get(pid)
	var source: PlayerState = e.players.get(str(pa.get("source", "")))
	var trick_tag = str(pa.get("trick_tag", "barbarian"))

	queue.pop_front()
	if card_id >= 0:
		var card = e._find_hand_card(player, card_id)
		var acceptable = false
		if not card.is_empty():
			if trick_tag == "barbarian":
				acceptable = e._can_use_as_attack(player, card)
			elif trick_tag == "archery":
				acceptable = e._can_use_as_dodge(player, card)
		if not acceptable:
			queue.push_front(pid)
			return e._fail("这张牌不能响应该锦囊")
		e.play_response(player, card)
		## 这一问要的是「肘」或「闪」，日志写牌的本名反而看不出他应答的是哪一类：
		## 关羽拿红色牌顶、赵云拿肘顶闪，都按「以 X 当 Y 打出」念。
		var as_name = "肘" if trick_tag == "barbarian" else "闪"
		var real_name = str(card.get("name", ""))
		if real_name == as_name:
			e._log("%s 打出【%s】响应【%s】" % [player.name, as_name, str(pa.get("trick_name", ""))])
		else:
			e._log("%s 以【%s】当【%s】响应【%s】" % [
				player.name, real_name, as_name, str(pa.get("trick_name", ""))])
	else:
		e._log("%s 未响应【%s】" % [player.name, str(pa.get("trick_name", ""))])
		if source != null and player.is_alive:
			e._deal_damage(source, player, 1, {})
	e._events.assist_done(pa,player,0)
	# 伤害可能插入 await_peach；若如此，求大台北流程结束后再继续队列
	if e._pending_type() == "await_peach":
		return e._ok("进入濒死求大台北")
	if e._pending_type() == "await_aoe" and is_same(e.pending_action,pa):
		e._aoe_advance(pa)
	return e._ok("响应完成")


func respond_duel(pid: String, card_id: int = -1) -> Dictionary:
	## await_duel 响应：轮值方打出【肘】则互换先手，否则受对方 1 点伤害。
	if e._pending_type() != "await_duel":
		return e._fail("当前不需要响应【垫脚】")
	var pa = e.pending_action
	if pid != str(pa.get("current", "")):
		return e._fail("还没轮到你响应")
	var player: PlayerState = e.players.get(pid)
	var other: PlayerState = e.players.get(str(pa.get("other", "")))
	if player == null or not player.is_alive:
		e.pending_action = {}
		e._back_to_play()
		return e._fail("响应异常")

	if card_id >= 0:
		var card = e._find_hand_card(player, card_id)
		if card.is_empty() or not e._can_use_as_attack(player, card):
			return e._fail("这张牌不能作为【肘】打出")
		e.play_response(player, card)
		e._events.assist_done(pa,player,0)
		e._log("%s 在【垫脚】中打出【肘】" % player.name)
		if other == null or not other.is_alive:
			e.pending_action = {}
			e._chain_finished()
			return e._ok("垫脚结束")
		pa["current"] = str(pa.get("other", ""))
		pa["other"] = pid
		return e._open_duel(pa, "轮到 %s 响应【垫脚】" % other.name)

	# 不出肘：垫脚失败，受到伤害
	e._log("%s 在【垫脚】中失败" % player.name)
	if other != null and other.is_alive:
		e._deal_damage(other, player, 1, pa.get("card", {}),false,false,{"type":"duel_end"})
		e._events.assist_done(pa,player,0)
		if not player.is_alive or not is_same(e.pending_action,pa):
			return e._ok("垫脚伤害已结算")
	# 伤害若引发濒死，_handle_dying 已把 await_peach 挂上（垫脚链存于 resume），不能覆盖
	if e._pending_type() == "await_peach":
		return e._ok("进入濒死求大台北")
	e.pending_action = {}
	e._chain_finished()
	return e._ok("垫脚结束")


func respond_pick_card(pid: String, card_id: int = -1) -> Dictionary:
	## await_pick_card 响应：拆/牵选定的一张牌。card_id=-1 时随机选择。
	if e._pending_type() != "await_pick_card":
		return e._fail("当前不需要选择牌")
	var pa = e.pending_action
	if pid != str(pa.get("player", "")):
		return e._fail("不是你的选择")
	var user: PlayerState = e.players.get(pid)
	var target: PlayerState = e.players.get(str(pa.get("target", "")))
	if user == null or target == null or not user.is_alive or not target.is_alive:
		e.pending_action = {}
		e._back_to_play()
		return e._fail("选择已失效")

	var pool: Array[Dictionary] = []
	pool.append_array(target.hand_cards.duplicate())
	pool.append_array(target.equipment_cards())
	if pool.is_empty():
		e.pending_action = {}
		e._back_to_play()
		return e._ok("目标已无牌")

	var chosen: Dictionary = {}
	if card_id < 0:
		chosen = pool[e._rng.randi_range(0, pool.size() - 1)]
	else:
		for card in pool:
			if int(card.get("card_id", -1)) == card_id:
				chosen = card
				break
	if chosen.is_empty():
		return e._fail("无效的牌")

	var mode = str(pa.get("mode", "discard"))
	# 先从目标身上摘下（手牌用 erase，装备清栏位），不直接进弃牌堆
	var was_hand := target.hand_cards.has(chosen)
	if not e._detach_card(target, chosen):
		return e._fail("该牌已不在目标区域")
	e.pending_action = {}
	if mode == "steal":
		user.hand_cards.append(chosen)
		e.on_hand_gain(user,1)
		e._log("%s 【融侨楼废墟】获得 %s 的一张牌" % [user.name, target.name])
	else:
		e._to_discard(chosen)
		e.record_discard(target, [chosen])
		if was_hand:
			e._events.balance(-1)
		e._log("%s 【小测】弃置 %s 的【%s】" % [user.name, target.name, str(chosen.get("name", "牌"))])
	e._chain_finished()
	return e._ok("选择完成")


func respond_borrow_sword(pid: String, card_id: int = -1) -> Dictionary:
	## await_borrow_sword 响应：持有者对受害者打出一张【肘】（可替代牌），
	## 打出后照常进【闪】窗口；不出则把武器交给借刀者。
	if e._pending_type() != "await_borrow_sword":
		return e._fail("当前不需要响应【借刀杀人】")
	var pa = e.pending_action
	if pid != str(pa.get("player", "")):
		return e._fail("不是你的响应")
	var holder: PlayerState = e.players.get(pid)
	var victim: PlayerState = e.players.get(str(pa.get("victim", "")))
	var borrower: PlayerState = e.players.get(str(pa.get("borrower", "")))
	if holder == null or not holder.is_alive or victim == null or not victim.is_alive:
		e.pending_action = {}
		e._back_to_play()
		return e._fail("响应异常")
	if card_id >= 0 and e._big_dan_blocks(holder, victim, "attack"):
		return e._fail("%s 的【Big胆】让他无法成为你【肘】的目标" % victim.name)

	if card_id >= 0:
		var card = e._find_hand_card(holder, card_id)
		if card.is_empty() or not e._can_use_as_attack(holder, card):
			return e._fail("这张牌不能作为【肘】打出")
		e.play_response(holder, card)
		e._log("%s 响应【借刀杀人】，对 %s 打出【肘】" % [holder.name, victim.name])
		# 借来的这一刀不算持有者本回合的【肘】，但防具、八卦判定、武器追加一项都不能少
		return e._open_dodge({
			"type": "await_dodge",
			"target": victim.player_id,
			"attacker": holder.player_id,"single":true,
			"card": card,
			"remaining_targets": [],
			"is_fire": holder.has_weapon(e.FIRE_FAN),
			"ignore_armor": holder.has_weapon("青釭剑"),
		}, "等待 %s 响应【闪】" % victim.name)

	# 不出肘：武器易主（直接从装备区交给借刀者，不经过弃牌堆）
	var weapon: Dictionary = holder.equipment.get("weapon", {})
	if not weapon.is_empty() and weapon != pa.get("weapon", {}):
		# 武器在询问期间被更换：放弃转移新武器
		e.pending_action = {}
		e._back_to_play()
		return e._ok("武器已变更，放弃获得")
	if not weapon.is_empty():
		holder.equipment["weapon"] = {}
		e._after_armor_lost(holder,weapon)
		if borrower != null and borrower.is_alive:
			borrower.hand_cards.append(weapon)
			e.on_hand_gain(borrower,1)
			e._log("%s 未出【肘】，武器【%s】被 %s 获得" % [
				holder.name, str(weapon.get("name", "")), borrower.name])
		else:
			# 借刀的人已经阵亡：武器不能塞进死人手里，只能进弃牌堆
			var who = borrower.name if borrower != null else "借刀者"
			e._to_discard(weapon)
			e._log("%s 未出【肘】，%s 已阵亡，武器【%s】进了弃牌堆" % [
				holder.name, who, str(weapon.get("name", ""))])
	e.pending_action = {}
	e._chain_finished()
	return e._ok("交出武器")


func place_delay(user: PlayerState, target: PlayerState, card: Dictionary) -> Dictionary:
	# Placement is a target event, never a nullification window.
	var move := {"stage":"judge","target":target.player_id,"user":user.player_id,"card":card}
	if user != target and e._events.green(move):
		return e._ok("等待绿尸")
	if user != target and target.hero_name == "刘晓珲" and not target.no_skills:
		e.pending_action = {"type":"await_skill","skill":"爱玩","player":target.player_id,"target":user.player_id,"before":move}
	else:
		e.pending_action = move
		_close_nullify()
	return e._ok("使用延时锦囊")


func counter_order(pa: Dictionary, exclude: String = "") -> Array[String]:
	var result: Array[String] = []
	var anchor: String = pa.get("target",pa.get("weapon_holder",pa.get("user","")))
	var start := maxi(0,e.seat_order.find(anchor))
	for step in e.seat_order.size():
		var seat: String = e.seat_order[(start + step) % e.seat_order.size()]
		if seat != exclude and e.players[seat].is_alive and _holds_nullification(seat):
			result.append(seat)
	return result
