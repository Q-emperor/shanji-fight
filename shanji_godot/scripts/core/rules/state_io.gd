## 规则块：StateIORules（由 game_engine.gd 转发调用，行为与原引擎逐字节一致）。
##
## 这里只通过 `e`（GameEngine 实例）读写状态，不 preload 引擎，避免循环依赖。
## 改函数签名时记得同步 game_engine.gd 里的转发壳。
extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")

var e   # GameEngine 实例，故意不写类型（类型会形成循环 preload）


func _init(engine) -> void:
	e = engine


func get_game_state(for_player_id: String = "") -> Dictionary:
	## 全量状态导出（供 UI/网络层）。for_player_id 非空时只公开其本人手牌；
	## 为空时全部公开（调试/机器人用）。
	var out_players: Array[Dictionary] = []
	for pid in e.seat_order:
		var p: PlayerState = e.players[pid]
		var show_hand = for_player_id == "" or pid == for_player_id
		var info = {
			"player_id": pid,
			"name": p.name,
			"hero_name": p.hero_name,
			"hero": HeroData.get_hero(p.hero_name),
			"hp": p.hp, "shield":p.shield,"face_down":p.face_down,"play_index":p.play_index,"sealed":p.sealed,
			"max_hp": p.max_hp,
			"hand_count": p.hand_cards.size(),
			"hand_limit": p.hand_limit(),
			"equipment": p.equipment.duplicate(true),
			"disabled_slots": p.disabled_slots.duplicate(),
			"marks": p.marks.duplicate(), "favor":p.favor.duplicate(),
			"awakened": p.awakened,
			"awakening_eligible": not p.awakened and not p.no_skills and p.is_alive and (
				(p.hero_name == "余力钧" and p.marks.get("练",0)>=3 and p.max_hp>1) or
				(p.hero_name == "余嘉星" and e.is_last_of_side(pid)) or
				(p.hero_name == "星·张子烨" and p.marks.get("P",0)>=3 and p.max_hp>1)) ,
			"wang_active": p.wang_active,
			"used_er": p.used_er,
			"bonus_limit": p.bonus_limit,
			"jun_count": p.jun.size(),
			"mission_complete": p.mission_complete,
			"shen_mode": p.hero_name == "神·薛祺畅" and e.shen_enabled(p),
			"granted_skills": p.granted_skills.duplicate(),
			"weak_marks": p.weak_marks,
			"recorded_names": p.recorded_names.duplicate(),
			"lin_origin_ids": p.lin_origin_ids.duplicate() if show_hand else [],
			"judge_area": p.judge_area.duplicate(true),
			"attack_range": p.attack_range(),
			"is_alive": p.is_alive,
			"is_dying": p.is_dying,
			"is_current": pid == e.current_player_id,
			"attack_used": p.attack_used,
			"number_marks": p.number_marks,
			"qin_marks": p.qin_marks,
			"jiuzu_ready": p.jiuzu_ready,
			"jiuzu_used": p.jiuzu_used,
			"delayed_draw": p.delayed_draw,
			"no_draw": p.no_draw,
			"no_skills": p.no_skills,
			"team": int(e.teams.get(pid, -1)),
		}
		## 身份牌：大乱斗没有身份（写空串）；2V2 只对自己那一队翻开，对面藏着。
		info["role"] = "" if e.brawl_mode else (
				e.ROLE_NAMES.get(p.role, "") if e._role_visible(for_player_id, pid) else "??")
		if show_hand:
			info["hand_cards"] = p.hand_cards.duplicate(true)
		if pid == for_player_id and p.inspection_id > 0:
			info["inspection"] = p.inspection
			info["inspection_id"] = p.inspection_id
		out_players.append(info)

	var result = {
		"phase": e.phase,
		"phase_name": e.GamePhase.keys()[e.phase],
		"turn_phase": e.turn_phase,
		"turn_phase_name": e.TurnPhase.keys()[e.turn_phase],
		"turn_number": e.turn_number,"round_number":e.round_number,
		"current_player_id": e.current_player_id,
		"seat_order": e.seat_order.duplicate(),
		"players": out_players,
		"deck_count": e.deck.size(),
		"discard_pile": e.discard_pile.duplicate(true),
		"brawl_mode": e.brawl_mode,
		"team_mode": e.team_mode,
		"team_open": e.team_open,
		"team_lords": e._visible_team_lords(for_player_id),
		"lord_player_id": e.lord_player_id if e._role_visible(for_player_id, e.lord_player_id) else "",
		"winner_team": e.winner_team,
		"winner_id": e.winner_id,
		"game_log": e.game_log.slice(maxi(0, e.game_log.size() - 30)),
		"pending_action": e._serialize_pending(),
		"resolving_cards": e.resolving_cards.duplicate(true),
		## 「打进绝境」是牌桌的状态、与观众是谁无关：每一份状态包都带同一个布尔值，
		## 所以活着的那位、已经阵亡那一格、观战席听到的是同一首歌。
		"last_stand": e.last_stand_now(),
		"music_cue": e.music_cue(for_player_id),
	}
	var action: Dictionary = result.pending_action
	if action.get("type")=="await_pick_card" and action.mode=="discard" and action.player==for_player_id:
		var target: PlayerState = e.players[action.target]
		for option in action.options:
			if option.get("hidden",false):
				var item: Dictionary = e._find_hand_card(target,int(option.card_id))
				if not item.is_empty():
					option.name = e.card_label(item)
					option.hidden = false
					option.face = item.duplicate()
	return result


func _role_visible(viewer: String, pid: String) -> bool:
	## 这一位的身份能不能亮给 viewer 看。
	## 明牌档四家全亮：主公那 +1 体力本来就写在血珠上，藏是藏不住的，索性摊开来打。
	## 谜底档按队号走：队内翻开，队外按住。2V2 每队一主一忠，认得出自己就知道队友，
	## 真正要藏的只有「对面这两位里哪一位是主公」——明牌摆出来第一个回合就被点死。
	## viewer 传空是给机器人/调试用的全量视图；阵亡要翻面公示，打完仗也不必再藏。
	if e.phase == e.GamePhase.FINISHED:
		return true
	if not e.team_mode:
		return viewer == "" or viewer == pid or pid == e.lord_player_id or not e.players[pid].is_alive
	if e.team_open:
		return true
	if viewer == "" or pid == viewer:
		return true
	var p: PlayerState = e.players.get(pid)
	if p == null or not p.is_alive:
		return true
	var mine = int(e.teams.get(viewer, -1))
	var theirs = int(e.teams.get(pid, -1))
	## 认不出队号（观战位、脏状态）就当他是一伙的，别把整张桌子糊成问号。
	if mine < 0 or theirs < 0:
		return true
	return theirs == mine


func _visible_team_lords(viewer: String) -> Dictionary:
	## 队主公表是给牌位画皇冠、AI 集火用的。谜底档逐人视图里只留他自己那一队那条：
	## 漏出去就等于绕过 role 又开一扇门，谁都能反查对面主公是谁。明牌档本来就全亮。
	if viewer == "" or not e.team_mode or e.team_open or e.phase == e.GamePhase.FINISHED:
		return e.team_lords.duplicate(true)
	var mine = int(e.teams.get(viewer, -1))
	if mine < 0:
		return e.team_lords.duplicate(true)
	var out = {}
	for team in e.team_lords.keys():
		if int(team) == mine:
			out[team] = e.team_lords[team]
	return out


func _serialize_pending() -> Dictionary:
	## 导出 pending_action 的深拷贝（卡牌本来就是字典）。
	if e.pending_action.is_empty():
		return {}
	var pending: Dictionary = e.pending_action.duplicate(true)
	for key in ["ctx","windows","chain","before","resume","outer","continuation","pre_dodge_pa","after_qin","billiard","helpers"]:
		pending.erase(key)
	if e.is_judging():
		pending["elapsed"] = e.judge_elapsed
	return pending
