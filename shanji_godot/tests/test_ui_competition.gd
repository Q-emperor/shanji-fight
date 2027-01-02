extends "res://tests/test_ui_judge.gd"


func _init() -> void:
	await process_frame
	var table := _make_table("竞赛测试","刘备",3)
	var cfg := root.get_node("/root/Settings")
	var previous: int = cfg.get("prompt_seconds")
	cfg.set("prompt_seconds", 5)
	var eng := _engine(table)
	_set_my_play_turn(table,eng)
	eng.team_mode = true
	var mate: String = eng._alive_ids_without(HUMAN)[1]
	for p in eng.players.values():
		p.hero_name="刘备"
		p.hand_cards.clear()
		eng.teams[p.player_id] = 0 if p.player_id in [HUMAN,mate] else 1
	var card: Dictionary = CardData.create_deck().back()
	eng.players[HUMAN].hand_cards.append(card)
	table.call("_refresh")
	table.call("_on_card_clicked",card.card_id)
	var marks: Array = table.call("_marked_pids",eng.get_game_state(HUMAN))
	if mate not in marks or HUMAN in marks or marks.size()!=3:
		_fails.append("队友应当高亮，自己不可选")
	table.call("_on_player_row_clicked",_click_event(),mate)
	if eng._pending_type()!="await_competition" or not table.call("_pending_waits_for_me",eng.pending_action):
		_fails.append("双方应能立即暗选")
	var buttons: Array = table.get("_response_box").find_children("*","Button",true,false)
	var found := []
	for btn in buttons:
		if "锁定" in btn.text:
			found.append(btn.text)
	if "锁定【肘】" not in found or "锁定【闪】" not in found:
		_fails.append("缺少暗选按钮")
	if not table.get("_prompt_auto").is_valid():
		_fails.append("超时未绑定")
	# 模拟已消耗三秒，刷新和暂停都不得重新获得完整五秒。
	table.set("_contest_deadline_ms", Time.get_ticks_msec() + 2000)
	table.call("_on_pause_pressed")
	var frozen: float = table.get("_prompt_left")
	table.call("_tick_prompt", 8.0)
	table.call("_choose_competition","闪")
	if frozen <= 0 or frozen > 2.0 or table.get("_prompt_left") != frozen or HUMAN not in eng.pending_action.waiting:
		_fails.append("暂停中应冻结竞赛剩余时间并拒绝暗选")
	table.call("_on_pause_pressed")
	table.call("_refresh")
	if table.get("_prompt_left") <= 0 or table.get("_prompt_left") > frozen:
		_fails.append("恢复时应保留竞赛剩余时间")
	table.set("_contest_deadline_ms", Time.get_ticks_msec() - 1)
	table.call("_refresh")
	table.call("_tick_prompt", 0.01)
	if eng._pending_type()=="await_competition" and table.call("_pending_waits_for_me",eng.pending_action):
		_fails.append("到期刷新后仍需自动锁定")
	if eng.use_skill(HUMAN, "竞赛选择", {"choice":"闪"}).success:
		_fails.append("已选择的一方不能改选")
	cfg.set("prompt_seconds", previous)
	print("ui_competition: ",_fails.size()," failures ",_fails)
	quit(int(not _fails.is_empty()))
