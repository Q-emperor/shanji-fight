## 规则块：DeckRules（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。
##
## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。
## 改函数签名时记得同步 game_engine.gd 里的转发壳。
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）


func _init(engine) -> void:
	e = engine


## Fisher-Yates 洗牌。Godot 的 Array 没有 shuffle()，RandomNumberGenerator
## 也没有 shuffle_array()，因此自己实现，统一走 _rng 以便复现。
func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j = e._rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _reshuffle() -> void:
	## 牌堆耗尽时将弃牌堆洗回牌堆。
	if e.discard_pile.is_empty():
		return
	e._shuffle(e.discard_pile)
	e.deck.append_array(e.discard_pile)
	e.discard_pile = []
	e._log("牌堆已重新洗牌")


func _take_deck_card() -> Dictionary:
	## 取牌堆顶一张；牌堆空则自动洗牌，无牌可洗返回空字典。
	if e.deck.is_empty():
		e._reshuffle()
	if e.deck.is_empty():
		return {}
	return e.deck.pop_front()


func draw_cards(pid: String, count: int) -> Array[Dictionary]:
	## 摸牌：牌堆不足时先回收弃牌堆；返回实际摸到的牌。
	var player: PlayerState = e.players.get(pid)
	var drawn: Array[Dictionary] = []
	if player == null or not player.is_alive:
		return drawn
	if e.deck.size() < count:
		e._reshuffle()
	for _i in count:
		var card: Dictionary
		if not e.dealing and player.hero_name == "谢士桀" and not player.no_skills:
			if e.deck.is_empty():
				e._reshuffle()
			card = {} if e.deck.is_empty() else e.deck.pop_back()
		else:
			card = e._take_deck_card()
		if card.is_empty():
			break
		player.hand_cards.append(card)
		drawn.append(card)
	if not drawn.is_empty():
		e.on_hand_gain(player,drawn.size())
		e._events.balance(drawn.size())
		e._log("%s 摸 %d 张牌" % [player.name, drawn.size()])
	return drawn


func _to_discard(card: Dictionary) -> void:
	e.discard_pile.append(card)


func _after_armor_lost(player: PlayerState, card: Dictionary) -> void:
	## 【白银狮子】：防具离开装备区时回复 1 点体力。
	if player != null and player.hero_name == "余力钧" and player.is_alive and not player.no_skills:
		e.draw_cards(player.player_id,2)
	if str(card.get("name", "")) != "白银狮子":
		return
	if player == null or not player.is_alive or player.hp >= player.max_hp:
		return
	e._heal_player(player, 1, player)
	e._log("%s 的【白银狮子】离开装备区，回复 1 点体力" % player.name)


func _discard_hand_card(player: PlayerState, card: Dictionary) -> void:
	## 从手牌移出一张并放入弃牌堆；陆逊【连营】在失去最后手牌后补一张。
	if not player.hand_cards.has(card):
		## 这张牌已经被结算链拿走了（奸雄捡走、刚烈弃掉），不能再进第二次堆。
		return
	player.hand_cards.erase(card)
	e._to_discard(card)
	e._check_lianying(player)
	e._events.balance(-1)


func _consume_hand_card(player: PlayerState, card: Dictionary) -> void:
	## 从手牌移出一张但不进弃牌堆：延时锦囊的去向要等无懈链结算。
	player.hand_cards.erase(card)
	e._check_lianying(player)


func _discardable_count(target: PlayerState) -> int:
	## 【寒冰剑】要问得值：手牌加装备凑不出两张的人，拆不动也就不问了。
	return target.hand_cards.size() + target.equipment_cards().size()


func _discard_target_cards(target: PlayerState, n: int) -> void:
	## 随机拆走 n 张牌，手牌和装备一起进候选池——被拆的是哪张玩家说了不算。
	var pool: Array[Dictionary] = []
	for card in target.hand_cards:
		pool.append(card)
	for card in target.equipment_cards():
		pool.append(card)
	pool.shuffle()
	var removed := []
	for card in pool:
		if removed.size() >= n:
			break
		if e._detach_card(target, card):
			e._to_discard(card)
			removed.append(card)
			e._log("　　弃置了 %s 的【%s】" % [target.name, str(card.get("name", ""))])
	e.record_discard(target, removed)


func _check_lianying(player: PlayerState) -> void:
	## 【连营】陆逊：当你失去最后的手牌后，你可以摸一张牌。
	if player.hero_name == "神·薛祺畅" and not player.no_skills:
		e._maybe_ban_yi()
	if player.hero_name == "陆逊" and player.is_alive and not player.is_dying \
			and e.phase == e.GamePhase.PLAYING and player.hand_cards.is_empty():
		e.draw_cards(player.player_id, 1)
		e._log("%s 发动【连营】，摸 1 张牌" % player.name)
