extends "res://tests/test_ui_judge.gd"


func _init() -> void:
	await process_frame
	var table := _make_table("竞赛测试","刘备",3)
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
	table.call("_choose_competition","闪")
	if eng._pending_type()=="await_competition" and table.call("_pending_waits_for_me",eng.pending_action):
		_fails.append("已选择的一方不能改选")
	print("ui_competition: ",_fails.size()," failures ",_fails)
	quit(int(not _fails.is_empty()))
