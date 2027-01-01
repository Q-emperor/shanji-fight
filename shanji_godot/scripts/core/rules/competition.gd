extends RefCounted

const PlayerState := preload("res://scripts/core/player_state.gd")
const CardData := preload("res://scripts/core/card_data.gd")
const KINDS := {"物竞":CardData.StratagemKind.PHYSICS, "数竞":CardData.StratagemKind.MATH,
		"化竞":CardData.StratagemKind.CHEMISTRY}
const IMMUNITIES := {
	"物竞":["叶宸哲","陈冠融","陈日炫","陈裕宸"],
	"数竞":["林智轩","张启杰","林昊","郭伟宸","陈日炫","陈裕宸"],
	"化竞":["张梓昊","星·张子烨","陈裕宸"],
}

var e
# 绝不将锁定内容放入公共 pending_action，手牌与日志在揭示前也不变。
var locked := {}


func _init(engine) -> void:
	e = engine


func immune(target: PlayerState, card: Dictionary) -> bool:
	return not target.no_skills and target.hero_name in IMMUNITIES.get(card.name,[])


func ineffective(source: PlayerState, target: PlayerState, card: Dictionary) -> bool:
	if target.no_skills:
		return false
	return (target.hero_name == "郭伟宸" and card.name in target.recorded_names) or (
		target.hero_name == "陈冠融" and source.favor.get(target.player_id,0) == 9)


func use_record(player: PlayerState, args: Dictionary) -> Dictionary:
	var title := str(args.get("name",""))
	var pid := str(args.get("target",""))
	if player.hero_name != "郭伟宸" or title not in KINDS or title not in player.recorded_names or pid not in e._alive_ids_without(player.player_id):
		return e._fail("请选择已记录的竞赛牌名及有效目标")
	var card := {"card_id":-1,"name":title,"number":0,"suit":-1,"subject":title.left(1),
			"card_type":CardData.CardType.STRATAGEM,"kind":KINDS[title]}
	player.recorded_names.erase(title)
	var targets: Array[String] = [pid]
	return e._play_stratagem(player,card,"competition",targets)


func on_use(source: PlayerState, card: Dictionary, target: String) -> void:
	var ctx := {"source":source.player_id,"target":target,"card":card,"seats":[]}
	if card.card_id >= 0:
		e._settle_cause_card()
		ctx.seats = e._alive_ids().duplicate()
	if not source.no_skills and "饮油" in source.granted_skills and e._judge_area_has(source,"indulgence"):
		e._events.ask(source,"饮油",ctx,"竞赛指定一人，是否摸一张牌？")
		return
	next_record(ctx)


func next_record(ctx: Dictionary) -> void:
	while not ctx.seats.is_empty():
		var p: PlayerState = e.players[ctx.seats.pop_front()]
		if p.hero_name != "郭伟宸" or p.no_skills:
			continue
		var known: bool = ctx.card.name in p.recorded_names
		if known or p.recorded_names.size() < 5:
			var prompt := "【%s】已记录，摸一张牌？" if known else "记录【%s】的牌名？"
			e._events.ask(p,"还要学数学呢",ctx,prompt % ctx.card.name)
			return
	e._open_nullify(e.players[ctx.source],ctx.card,{"stage":"competition","target":ctx.target})


func record_reply(p: PlayerState, ctx: Dictionary, accept: bool) -> void:
	if accept:
		if ctx.card.name in p.recorded_names:
			e.draw_cards(p.player_id,1)
		else:
			p.recorded_names.append(ctx.card.name)
			e._log("%s 记录【%s】" % [p.name,ctx.card.name])
	next_record(ctx)


func start(pa: Dictionary) -> void:
	var target: PlayerState = e.players[pa.target]
	if ineffective(e.players[pa.user],target,pa.card):
		e._log("【%s】对 %s 无效" % [pa.card.name,target.name])
		e._back_to_play()
		return
	offer({"type":"await_competition","source":pa.user,"target":pa.target,"card":pa.card})


func offer(ctx: Dictionary) -> void:
	if e._events.assist(ctx,ctx.target):
		return
	locked.clear()
	ctx.erase("helpers")
	e.pending_action = ctx
	ctx.waiting = [ctx.source, ctx.target]


func auto_pick(pid: String) -> Dictionary:
	return choose(pid,{"choice":"肘" if e._rng.randi_range(0,1)==0 else "闪"})


func choose(pid: String, params: Dictionary) -> Dictionary:
	var pa: Dictionary = e.pending_action
	if e.phase != e.GamePhase.PLAYING or pa.get("type") != "await_competition" or pid not in pa.waiting:
		return e._fail("没有需要你选择的竞赛")
	var choice = params.get("choice")
	if choice not in ["肘","闪"]:
		return e._fail("请选择虚拟的肘或闪")
	# 只有符号，没有实体、花色、点数及打出事件。
	locked[pid] = choice
	pa.waiting.erase(pid)
	if not pa.waiting.is_empty():
		return e._ok("已锁定，等待对方")
	var source: PlayerState = e.players[pa.source]
	var target: PlayerState = e.players[pa.target]
	var same: bool = locked[pa.source] == locked[pa.target]
	e._log("【%s】同时揭示：%s 选【%s】，%s 选【%s】。%s" % [
		pa.card.name,source.name,locked[pa.source],target.name,locked[pa.target],
		"选择相同" if same else "选择不同，无伤害"])
	locked.clear()
	var resume := {"type":"competition_end","recover":source.player_id,"material_id":pa.card.card_id}
	if same:
		e._deal_damage(source,target,1,pa.card,false,false,resume)
	e._events.assist_done(pa,target,0)
	if is_same(e.pending_action,pa):
		finish(resume)
	return e._ok("竞赛已揭示")


func finish(resume: Dictionary) -> void:
	var owner: PlayerState = e.players.get(resume.recover)
	if e.phase == e.GamePhase.PLAYING and resume.get("dealt",false) and owner != null and owner.is_alive and not owner.no_skills and owner.hero_name == "余力钧" and owner.awakened and owner.marks.get("练",0) > 0 and resume.material_id >= 0:
		if e.discard_pile.any(func(item): return item.card_id == resume.material_id):
			e._events.ask(owner,"muscle",resume,"弃 1 点练，收回造成伤害的竞赛牌？")
			return
	e._chain_finished()
