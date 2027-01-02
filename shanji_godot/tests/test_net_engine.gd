extends SceneTree
## 联机镜像引擎自检（无头运行）。
##
## 覆盖：Python 服务器状态字典 → GameEngine 形状还原、信息屏蔽、
##       枚举/字段适配、动作发包、从日志反解胜负。
##
## 运行：godot --headless --path . --script res://tests/test_net_engine.gd

var _fails: Array[String] = []
var _sent: Array[Dictionary] = []


func _init() -> void:
	var eng := NetEngine.new()
	eng.setup(_capture, "me")
	eng.apply_state(_sample_state())
	_check_state(eng)
	_check_players(eng)
	_check_roles_masked()
	_check_actions(eng)
	_check_winner(eng)
	_check_last_stand()
	_check_active_plays()
	_check_response_and_judge()

	print("==== net engine: %d failure(s) ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(1 if not _fails.is_empty() else 0)


func _check_response_and_judge() -> void:
	var eng := NetEngine.new()
	eng.setup(_capture, "me")
	var state := _sample_state()
	state["recent_plays"] = [{"seq": 6, "player_id": "b1", "cards": [_attack()],
			"targets": [], "destination": "discard", "response": true}]
	state["pending_action"] = {"type": "judge_roll", "seq": 1, "suit": CardData.Suit.HEARTS,
			"trick_name": "音游", "card": _dodge(), "elapsed": 0.5}
	eng.apply_state(state)
	_eq("保留响应牌标记", eng.recent_plays[0].get("response"), true)
	_eq("判定牌正面", eng.pending_action.card.name, "闪")
	_eq("重连恢复判定进度", eng.judge_elapsed, 0.5)
	eng.judge_elapsed = 0.6
	eng.apply_state(state)
	_eq("同一判定的快照不倒退", eng.judge_elapsed, 0.6)
	state["pending_action"]["seq"] = 2
	state["pending_action"]["elapsed"] = 0.0
	eng.apply_state(state)
	_eq("下一次判定重新计时", eng.judge_elapsed, 0.0)
	state["recent_plays"] = [{"seq": 7, "player_id": "b1", "cards": [_attack(), _dodge()],
			"targets": [], "destination": "discarded"}]
	eng.apply_state(state)
	_eq("其他玩家的弃牌公开", eng.recent_plays[0].destination, "discarded")
	_eq("第一张弃牌可见", eng.recent_plays[0].cards[0].name, "肘")
	_eq("第二张弃牌可见", eng.recent_plays[0].cards[1].name, "闪")


func _check_active_plays() -> void:
	var eng := NetEngine.new()
	eng.setup(_capture, "me")
	var state := _sample_state()
	state["recent_plays"] = [{"seq": 5, "player_id": "b1", "cards": [_attack()],
			"targets": ["me"], "destination": "discard"}]
	eng.apply_state(state)
	eng.apply_state(state)
	_eq("重复快照覆盖出牌历史", eng.recent_plays.size(), 1)
	if not eng.recent_plays.is_empty():
		var event: Dictionary = eng.recent_plays[0]
		_eq("出牌序号", event["seq"], 5)
		_eq("出牌对象", event["targets"], ["me"])
		_eq("出牌牌面", GameEngine.card_tag(event["cards"][0]), "attack")
	eng.apply_state(_sample_state())
	_eq("兼容旧服务器", eng.recent_plays.size(), 0)


func _capture(data: Dictionary) -> void:
	_sent.append(data)


func _weapon() -> Dictionary:
	return {"card_id": 90, "suit": "黑桃", "suit_color": "black", "number": 5,
			"card_type": "装备", "kind": "武器", "name": "青龙偃月刀", "attack_range": 6}


func _attack() -> Dictionary:
	return {"card_id": 3, "suit": "黑桃", "suit_color": "black", "number": 8,
			"card_type": "基本", "kind": "肘", "name": "肘", "attack_range": 0}


func _dodge() -> Dictionary:
	return {"card_id": 30, "suit": "红桃", "suit_color": "red", "number": 2,
			"card_type": "基本", "kind": "闪", "name": "闪", "attack_range": 0}


func _sample_state() -> Dictionary:
	return {
		"phase": "playing",
		"turn_phase": "出牌阶段",
		"turn_number": 3,
		"current_player_id": "me",
		"players": [
			{
				"player_id": "me", "name": "谦", "hp": 3, "max_hp": 4,
				"hero": {"name": "刘备", "hp": 4, "max_hp": 4, "kingdom": "蜀",
						"skills": [{"name": "仁德", "description": "…"}], "gender": "男"},
				"hand_count": 2,
				"equipment": {"weapon": _weapon(), "armor": null,
						"horse_plus": null, "horse_minus": null},
				"is_alive": true, "is_dying": false, "role": "主公",
				"attack_used": 1,
				"hand_cards": [_attack(), _dodge()],
			},
			{
				"player_id": "b1", "name": "机器人1", "hp": 4, "max_hp": 4,
				"hero": {"name": "赵云", "hp": 4, "max_hp": 4, "kingdom": "蜀",
						"skills": [], "gender": "男"},
				"hand_count": 0,
				"equipment": {"weapon": null, "armor": {
						"card_id": 70, "suit": "黑桃", "suit_color": "black", "number": 2,
						"card_type": "装备", "kind": "防具", "name": "仁王盾", "attack_range": 0},
						"horse_plus": null, "horse_minus": null},
				"is_alive": true, "is_dying": false, "role": "反贼",
			},
		],
		"deck_count": 55,
		"discard_count": 12,
		"game_log": ["谦 受到 1 点伤害", "=== 主公阵营获胜！ ==="],
		"brawl_mode": false,
		"pending_action": {"type": "await_dodge", "target": "me", "card": _attack()},
		"stats": {},
	}


func _check_state(eng: NetEngine) -> void:
	var st := eng.get_game_state("me")
	_eq("phase 适配", int(st.get("phase", -1)), GameEngine.GamePhase.PLAYING)
	_eq("turn_phase 适配", String(st.get("turn_phase_name", "")), "PLAY")
	_eq("phase_name", String(st.get("phase_name", "")), "PLAYING")
	_eq("回合数", int(st.get("turn_number", 0)), 3)
	_eq("当前玩家", String(st.get("current_player_id", "")), "me")
	_eq("座位序", (st.get("seat_order") as Array).size(), 2)
	_eq("牌堆", int(st.get("deck_count", 0)), 55)
	_eq("弃牌堆", int(st.get("discard_count", -1)), 12)
	_eq("主公id", String(st.get("lord_player_id", "")), "me")
	_eq("日志条数", (st.get("game_log") as Array).size(), 2)
	var pa: Dictionary = st.get("pending_action", {})
	_eq("pending 类型", String(pa.get("type", "")), "await_dodge")
	var pa_card: Dictionary = pa.get("card", {})
	_eq("pending 卡牌已转枚举", int(pa_card.get("card_type", -1)), CardData.CardType.BASIC)
	_eq("pending 卡牌 kind", int(pa_card.get("kind", -1)), CardData.BasicKind.ATTACK)


func _check_players(eng: NetEngine) -> void:
	var st := eng.get_game_state("me")
	var list: Array = st.get("players", [])
	_eq("玩家数", list.size(), 2)
	var me: Dictionary = list[0]
	var bot: Dictionary = list[1]
	_eq("本人武将名", String(me.get("hero_name", "")), "刘备")
	_eq("本人手牌上限", int(me.get("hand_limit", 0)), 3)
	_eq("本人标记当前", bool(me.get("is_current", false)), true)
	_eq("本人攻击范围", int(me.get("attack_range", 0)), 6)
	_eq("本人身份", String(me.get("role", "")), "主公")
	_eq("本人手牌数", (me.get("hand_cards") as Array).size(), 2)
	var first: Dictionary = (me.get("hand_cards") as Array)[0]
	_eq("手牌花色已转枚举", int(first.get("suit", -1)), CardData.Suit.SPADES)
	_eq("手牌 tag", GameEngine.card_tag(first), "attack")
	_eq("对手不泄露手牌", me != bot and not bot.has("hand_cards"), true)
	_eq("对手武将名", String(bot.get("hero_name", "")), "赵云")
	_eq("对手身份公开", String(bot.get("role", "??")), "反贼")
	var armor: Dictionary = (bot.get("equipment") as Dictionary).get("armor", {})
	_eq("对手防具名", String(armor.get("name", "")), "仁王盾")
	_eq("空槽位是空字典", (bot.get("equipment") as Dictionary).has("weapon")
			and ((bot.get("equipment") as Dictionary).get("weapon") as Dictionary).is_empty(), true)

	# 镜像 PlayerState：占位手牌只用于判定，不影响界面
	var bot_state: GameEngine.PlayerState = eng.players["b1"]
	_eq("对手身份已转枚举", int(bot_state.role), GameEngine.Role.REBEL)
	_eq("对手只给张数，手牌镜像为空", bot_state.hand_cards.is_empty(), true)
	var me_state: GameEngine.PlayerState = eng.players["me"]
	_eq("仁王盾挡黑肘", eng._armor_blocks_attack(bot_state, _attack()), "【仁王盾】使黑色【肘】无效")
	## 「本回合出过几次肘」由服务器随状态包发下来（game.py 的 to_public_dict）：
	## 界面靠它决定第二张【肘】还亮不亮、【蛇矛】按钮还露不露。
	_eq("出肘次数已镜像", me_state.attack_used, 1)
	_eq("本回合的肘已经打过", eng._attack_limit_reached(me_state), true)


## 服务器把别人的身份发成 "??"：镜像层原样交给 UI，别抹成空串。
## 空串等于「这一局没有身份」，"??" 才是「藏着，阵亡才翻开」。
func _check_roles_masked() -> void:
	var eng := NetEngine.new()
	eng.setup(_capture, "me")
	var secret := _sample_state()
	var other: Dictionary = (secret["players"] as Array)[1]
	other["role"] = "??"
	eng.apply_state(secret)

	var list: Array = (eng.get_game_state("me") as Dictionary).get("players", [])
	_eq("本人的身份原样留着", String((list[0] as Dictionary).get("role", "")), "主公")
	_eq("别人的 ?? 原样送到 UI", String((list[1] as Dictionary).get("role", "")), "??")
	## 镜像 PlayerState 认不出 ??，只能落到 NONE —— 正好不让本地逻辑
	## 把没亮身份的人当成主公去算胜负。
	_eq("隐藏身份转枚举为 NONE", int((eng.players["b1"] as GameEngine.PlayerState).role),
			int(GameEngine.Role.NONE))
	_eq("隐藏身份不当主公", String(eng._lord_id()), "me")


func _check_actions(eng: NetEngine) -> void:
	_sent.clear()
	eng.play_card("me", 3, ["b1"])
	eng.end_turn("me")
	eng.discard_to_limit("me", [3, 30])
	eng.respond_dodge("me", -1)
	eng.respond_nullify("me", true, 44)
	eng.respond_harvest("me", 5)
	eng.use_skill("me", "仁德", {"target": "b1", "card_ids": [3]})
	eng.respond_weapon_choice("me", true)
	eng.respond_fanjian("me", "红桃")
	eng.respond_peach("me", true, 3)
	eng.respond_peach("me", false, -1)
	eng.use_zhangba("me", [3, 30], ["b1"])
	_eq("发包数量", _sent.size(), 12)
	_eq("play_card", String(_sent[0].get("type", "")), "play_card")
	_eq("play_card 目标", (_sent[0].get("targets") as Array).size(), 1)
	_eq("end_turn", String(_sent[1].get("type", "")), "end_turn")
	_eq("discard", String(_sent[2].get("type", "")), "discard")
	_eq("弃牌 id", (_sent[2].get("card_ids") as Array).size(), 2)
	_eq("无牌响应发 null", _sent[3].get("card_id") == null, true)
	_eq("烦死了带牌", int(_sent[4].get("card_id", -1)), 44)
	_eq("家委会发包", String(_sent[5].get("type", "")), "harvest_pick")
	_eq("家委会牌号", int(_sent[5].get("card_id", -1)), 5)
	_eq("技能字段", String(_sent[6].get("skill_name", "")), "仁德")
	_eq("技能参数", (_sent[6].get("params") as Dictionary).has("card_ids"), true)
	_eq("武器选择", bool(_sent[7].get("accept", false)), true)
	_eq("反间花色", String(_sent[8].get("suit", "")), "红桃")
	var peach: Dictionary = eng.respond_peach("me", true, 3)
	_eq("求大台北是异步发包", bool(peach.get("pending", false)), true)
	_eq("求大台北发包", String(_sent[9].get("type", "")), "respond_peach")
	_eq("求大台北出牌", bool(_sent[9].get("play", false)), true)
	_eq("求大台北牌 id", int(_sent[9].get("card_id", -1)), 3)
	_eq("求大台北放弃", _sent[10].get("card_id") == null, true)
	_eq("求大台北不救", bool(_sent[10].get("play", true)), false)
	## 蛇矛的牌由服务器结算，本地只送两个牌号和一个目标；字段名要和 server.py 对上。
	_eq("蛇矛发包", String(_sent[11].get("type", "")), "use_zhangba")
	_eq("蛇矛两张牌", (_sent[11].get("card_ids") as Array).size(), 2)
	_eq("蛇矛目标", String((_sent[11].get("targets") as Array)[0]), "b1")


func _check_winner(eng: NetEngine) -> void:
	var st := eng.get_game_state("me")
	_eq("从日志反解获胜方", String(st.get("winner_team", "")), "主公与忠臣")


## 「打进绝境」只能由宿主判：谜底档和保密身份局里别人的 role 是 "??"，
## 镜像连谁的阵营线只剩一个活人都数不清，所以只认包里那个全桌布尔值。
func _check_last_stand() -> void:
	var eng := NetEngine.new()
	eng.setup(_capture, "me")
	var hidden := _sample_state()
	(hidden["players"] as Array)[1]["role"] = "??"
	hidden["last_stand"] = true
	eng.apply_state(hidden)
	_eq("绝境标记进快照", bool(eng.get_game_state("me").get("last_stand", false)), true)
	_eq("镜像直接认宿主的布尔", eng.last_stand_now(), true)
	_eq("换个座位也是同一个答案", eng.last_stand_now(), true)
	## 本地那套阵营数学在镜像上只能数出自己：?? 转成 NONE，谁都不是一家。
	## 这条是防「哪天有人拿 side_of() 在客户端算出个假绝境」。
	_eq("镜像算不出战友", eng.side_of("me").size(), 1)
	eng.apply_state(_sample_state())
	_eq("宿主没说绝境就是常规", bool(eng.get_game_state("me").get("last_stand", true)), false)
	_eq("布尔跟着回落", eng.last_stand_now(), false)


func _eq(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])
