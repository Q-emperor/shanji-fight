extends SceneTree
## 固定座位、手牌与牌序，测试规则边界，不依赖随机选将。
const EngineRules = preload("res://scripts/core/game_engine.gd")
var failures := 0
var assertions := 0

func check(ok: bool, note: String) -> void:
	assertions += 1
	if not ok:
		failures += 1
		print("FAIL: ", note)

func table() -> GameEngine:
	var g := EngineRules.new()
	for pid in ["a","b","c","d"]:
		g.add_player(pid,pid)
	g.start_game({"a":"刘备","b":"孙权","c":"大乔","d":"甘宁"},false,{"a":EngineRules.Role.LORD})
	g.current_player_id = "a"
	g.seat_order.assign(["a","b","c","d"])
	g._enter_play()
	for p in g.players.values():
		p.hand_cards.clear()
		p.hp = 4
		p.max_hp = 4
	g.deck.clear()
	g.discard_pile.clear()
	for i in 24:
		g.deck.append(card(100+i,"闪"))
	return g

func card(id: int, title: String, subject := "") -> Dictionary:
	var trick := {"跑操":1,"月考":2,"底盘":3,"放假":6,"烦死了":8,"家委会":9,"音游":10,"直升机":11}
	var basic := {"肘":0,"闪":1,"大台北":2}
	return {"card_id":id,"suit":1,"number":5,"card_type":int(trick.has(title)),
			"kind":trick.get(title,basic.get(title,0)),"name":title,"variant":subject}

func grant(g: GameEngine, pid: String, id: int, title: String, subject := "") -> void:
	g.players[pid].hand_cards.append(card(id,title,subject))

func _init() -> void:
	test_counter()
	test_group()
	test_delay()
	test_heroes()
	test_interrupts()
	test_extensions()
	print("rule_revision: ",assertions," checks, ",failures," failures")
	quit(int(failures > 0))

func test_counter() -> void:
	for n in range(4):
		var g := table()
		grant(g,"a",1,"底盘")
		for i in n:
			grant(g,["a","b","c"][i],2+i,"烦死了")
		check(g.play_card("a",1,[]).success,"底盘出牌")
		for i in n:
			check(g.pending_action.get("target") == "a","反制底盘的摸牌者")
			check(g.respond_nullify(["a","b","c"][i],true,2+i).success,"使用者与后续角色依次反制")
		check(g.players.a.hand_cards.size() == (2 if n%2 == 0 else 0),"反制奇偶性 %d" % n)
		check(g.discard_pile.size() == 1+n and g._pending_type() == "await_play","反制完成，实体牌各弃一次")

func test_group() -> void:
	for title in ["月考","跑操","放假"]:
		var g := table()
		for p in g.players.values():
			p.hp = 3
		grant(g,"a",1,title)
		grant(g,"d",2,"烦死了")
		g.play_card("a",1,[])
		if title == "放假":
			check(g.pending_action.get("target") == "a","放假包含使用者")
			g.respond_nullify("d",false)
		check(g.get_game_state("d").pending_action.get("target") == "b","当前对象对响应者可见")
		g.respond_nullify("d",true,2)
		var delta := 1 if title == "放假" else -1
		check(g.players.b.hp == 3 and g.players.c.hp == 3+delta and g.players.d.hp == 3+delta,title+" 只保护 b")
		check(g.players.a.hp == (4 if title=="放假" else 3) and g._pending_type()=="await_play","回到出牌阶段")
	var h := table()
	grant(h,"a",1,"家委会")
	grant(h,"c",2,"烦死了")
	h.play_card("a",1,[])
	h.respond_nullify("c",false)
	check(h.pending_action.get("picker") == "a","使用者先选")
	h.respond_harvest("a",100)
	h.respond_nullify("c",true,2)
	check(h.pending_action.get("picker") == "c" and h.pending_action.get("pool",[]).size() == 3,"跳过一人不移去亮牌")
	h.respond_harvest("c",101)
	h.respond_harvest("d",102)
	check(h.discard_pile.has(card(103,"闪")) and h.players.b.hand_cards.is_empty(),"剩余亮牌入弃牌堆")

func test_delay() -> void:
	for title in ["音游","直升机"]:
		for drop in [true,false]:
			var g := table()
			var targets: Array[String] = []
			var pid := "a"
			if title == "音游":
				targets.append("b")
				pid = "b"
			grant(g,"a",1,title)
			grant(g,"d",2,"烦死了")
			g.play_card("a",1,targets)
			check(g.players[pid].judge_area.size()==1 and g._pending_type()!="await_nullify","放置时不能反制")
			check(not g.respond_nullify("d",true,2).success,"拒绝直接反制放置")
			g.current_player_id = pid
			g.animate_judges = true
			g._start_turn()
			check(g.pending_action.get("stage")=="judge_effect" and not g.pending_action.has("judged") and g.deck.size()==24,"判定窗口不泄露结果")
			g.respond_nullify("d",drop,2)
			if drop:
				check(g.players[pid].judge_area.is_empty() and g.deck.size()==22 and not g.is_judging(),"取消判定，只消耗正常摸牌")
			else:
				check(g.is_judging() and not g.respond_nullify("d",true,2).success,"亮牌后不能反制")

func test_heroes() -> void:
	check(HeroData.get_hero("谭士桀").name == "谢士桀" and not HeroData.hero_names().has("谭士桀"),"旧名只读兼容")
	check(not HeroData.selectable_names().has("谢士桀"),"不开放未完整实现的角色")
	var related := HeroData.friend_matches(["王熠","谢士桀","余嘉星","谢塨捷"])
	check(related.size()==3 and "V·BALL" in related and "S·T·U·D·Y" in related and "B·BALL" in related,"广交友条件去重与异名区分")
	var tally := {}
	for c in CardData.create_deck():
		if c.name=="肘":
			var key := CardData.variant_of(c)
			tally[key] = tally.get(key,0)+1
	check(tally == {"":11,"文":5,"理":5,"体":5},"学科肘数量")
	var g := table()
	g.players.a.hero_name="叶宸哲"
	g.players.b.hero_name="神·薛祺畅"
	g.players.a.attack_used=1
	grant(g,"a",1,"肘","理")
	check(g.play_card("a",1,["b"]).success and g.players.a.attack_used==1,"理肘不计次")
	check(g.players.b.hp==4,"文理免伤")
	g.players.b.hero_name="谢士桀"
	var bottom: int = g.deck.back().card_id
	check(g.draw_cards("b",1)[0].card_id == bottom,"科技从牌底摸牌")
	g.players.a.hero_name="黄宇程"
	g.players.c.hp=2
	var black := card(6,"肘")
	black.suit=2
	g.players.a.hand_cards.append(black)
	check(g.use_skill("a","天籁之音",{"cards":[6],"target":"c"}).success and g.players.c.hp==3,"弃黑牌治疗")
	check(not g.use_skill("a","天籁之音",{"cards":[6],"target":"c"}).success,"已付代价不能重用")
	g.players.b.hero_name="陈裕宸"
	grant(g,"a",8,"音游")
	check(not g.play_card("a",8,["b"]).success,"大洋の彼岸禁选")
	g.players.d.hero_name="张启杰"
	check(g.players.d.hand_limit()==5,"手牌上限加一")

func test_interrupts() -> void:
	var g := table()
	g.players.b.hp = 1
	grant(g,"a",1,"月考")
	grant(g,"d",2,"大台北")
	g.play_card("a",1,[])
	check(g._pending_type()=="await_peach","濒死先暂停群体牌")
	g.respond_peach("d",true,2)
	check(g.players.b.hp==1 and g.players.c.hp==3 and g.players.d.hp==3 and g._pending_type()=="await_play","获救后恢复剩余队列")
	g = table()
	g.players.b.hero_name = "陈子谦"
	g.players.b.qin_marks = 1
	g.seat_order.assign(["a","d","b","c"])
	g.players.a.equipment.weapon = {"attack_range":2,"name":"青釭剑"}
	grant(g,"a",1,"肘")
	grant(g,"d",2,"烦死了")
	check(g.play_card("a",1,["b"]).success and g._pending_type()=="await_qin","从 Big胆 范围外发动攻击")
	g.respond_qin("b","accept")
	check(g._pending_type()=="await_nullify" and g.pending_action.get("target")=="c","冰冰冰衍生月考可反制")
	g.respond_nullify("d",true,2)
	check(g.players.c.hp==4 and g.players.d.hp==3 and g.players.a.hp==3 and g._pending_type()=="await_play","反击结束后恢复原攻击")


func test_extensions() -> void:
	var g := table()
	g.players.b.hero_name = "刘晓珲"
	for i in 5:
		grant(g,"a",i,"肘","文")
	grant(g,"a",8,"音游")
	check(g.play_card("a",8,["b"]).success and g.pending_action.get("skill")=="爱玩","单体指定开启爱玩")
	check(not g.use_skill("c","响应技能",{"skill":"爱玩","accept":true}).success,"不能越权代答")
	g.use_skill("b","响应技能",{"skill":"爱玩","accept":true})
	check(g.players.b.hand_cards.size()==5 and g.players.b.mission_complete,"取得五张肘完成使命")
	check(g.get_game_state("b").players[1].has("inspection") and not g.get_game_state("d").players[1].has("inspection"),"查看明细仅本人可见")
	check(g.players.b.judge_area.size()==1,"爱玩后继续放置")
	g.current_player_id = "b"
	g._enter_play()
	check(g.use_skill("b","会玩",{"target":"d","cards":[0]}).success and g.players.d.hp==3,"会玩红肘越过距离")
	g = table()
	g.players.a.hero_name = "林俊熙"
	g.players.a.jun.append(card(30,"肘"))
	g.players.a.judge_area.append(card(33,"音游"))
	g.deck.front().suit=2
	g._start_turn()
	check(g.pending_action.get("skill")=="还是音游达人哟～♡","判定公布后询问俊")
	g.use_skill("a","响应技能",{"skill":"还是音游达人哟～♡","accept":true})
	check(g.players.a.hp==4 and g.players.a.jun.is_empty() and g.players.a.hand_cards.size()==3,"弃俊免音游并拿走判定牌")
	g=table()
	g.players.a.hero_name="神·薛祺畅"
	check(not g.use_skill("b","神模式",{"on":true}).success,"他人不能切换神模式")
	g.use_skill("a","神模式",{"on":true})
	var draw := card(20,"底盘")
	draw.suit=0
	g.players.a.hand_cards.append(draw)
	g.play_card("a",20,[])
	check(g._pending_type()=="await_play" and g.players.a.hand_cards.size()==2,"正在用的黑桃底盘不能再次充当反制")
	g=table()
	g.players.b.hero_name="陈子谦"
	g.players.b.hp=1
	g.players.c.hp=1
	grant(g,"b",1,"大台北")
	grant(g,"d",2,"大台北")
	g._deal_damage(g.players.a,g.players.b,1)
	g.respond_peach("b",true,1)
	check(g.pending_action.get("skill")=="朕要诛你九族","脱离濒死即询问")
	g.use_skill("b","响应技能",{"skill":"朕要诛你九族","accept":true})
	check(g.pending_action.get("dying")=="c" and g.players.d.hp==4,"九族在首个求救处暂停")
	g.respond_peach("d",true,2)
	check(g.players.d.hp==3 and g.players.c.hp==1 and g._pending_type()=="await_play","九族恢复后不重复扣血")
	g=table()
	g.players.b.hero_name="神·林慕远"
	g.players.a.weak_marks=1
	g.players.a.hp=1
	grant(g,"a",3,"闪")
	grant(g,"a",4,"肘")
	g.end_turn("a")
	check(g.players.b.hand_cards.is_empty() and g.turn_phase==EngineRules.TurnPhase.DISCARD,"弱等待弃牌完成")
	g.discard_to_limit("a",[3])
	check(not g._find_hand_card(g.players.b,4).is_empty() and g._find_hand_card(g.players.b,3).is_empty(),"弱只交剩余牌")
