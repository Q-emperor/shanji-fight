extends "res://tests/test_rule_revision.gd"


func _init() -> void:
	deck_and_choices()
	roles()
	assist()
	records()
	converted()
	links()
	print("competition: ",assertions," checks, ",failures," failures")
	quit(int(failures > 0))


func give(g: GameEngine, title := "物竞") -> int:
	for item in CardData.create_deck():
		if item.name == title:
			g.players.a.hand_cards.append(item)
			return item.card_id
	return -1


func pick(g: GameEngine,pid: String,value: String) -> bool:
	return g.use_skill(pid,"竞赛选择",{"choice":value}).success


func deck_and_choices() -> void:
	var deck := CardData.create_deck()
	check(deck.size()==122,"总数")
	for spec in [["物竞",7,1,0],["数竞",8,3,2],["化竞",9,1,2]]:
		var items := deck.filter(func(it):return it.name==spec[0])
		check(items.size()==2 and items[0].suit==spec[2] and items[1].suit==spec[3],"对应花色")
		for it in items:
			check(it.number==spec[1] and it.subject==spec[0].left(1) and GameEngine.card_tag(it)=="competition" and CardData.desc_of(it.name).contains("虚拟"),"图鉴与学科")
		for x in ["肘","闪"]:
			for y in ["肘","闪"]:
				var g := table()
				var id := give(g,spec[0])
				check(not g.play_card("a",id,["a"]).success and not g.play_card("a",id,["b","c"]).success,"不能选自己或两人")
				g.team_mode = true
				g.teams.merge({"a":0,"c":0,"b":1,"d":1},true)
				check(g.play_card("a",id,["c"]).success and g._pending_type()=="await_competition","远距离队友可选")
				var before := g.game_log.size()
				check(not pick(g,"d",x) and not pick(g,"a","桃"),"拒绝非参与人及非法选择")
				check(pick(g,"c",y) and not pick(g,"c",x),"可先锁定目标且不可修改")
				check(g.game_log.size()==before and g._serialize_pending().waiting==["a"] and g.players.c.hp==4,"第一次选择不公布")
				check(pick(g,"a",x) and g.players.c.hp==(3 if x==y else 4),"同选伤害")
				check(g.players.a.attack_used==0 and g.deck.size()==24 and g.discard_pile.size()==1 and g.recent_plays.size()==1 and g._pending_type()=="await_play","空手选择不生成卡牌事件")
	for n in [1,2]:
		var g := table()
		grant(g,"b",1,"烦死了")
		if n==2:
			grant(g,"c",2,"烦死了")
		g.play_card("a",give(g),["b"])
		check(g._pending_type()=="await_nullify" and not pick(g,"a","肘"),"反制先于暗选")
		g.respond_nullify("b",true,1)
		if n==2:
			g.respond_nullify("c",true,2)
			check(g._pending_type()=="await_competition","偶数恢复")
			var bot = preload("res://scripts/core/bot_ai.gd").new(g,"a")
			check(bot.step_once() and g.pending_action.waiting==["a"],"机器人可先暗选")
			g._competition.auto_pick("a")
		check(g._pending_type()=="await_play" and (n==2 or g.players.b.hp==4),"反制或托管结束")


func roles() -> void:
	var mapping := {"叶宸哲":"物","陈冠融":"物","张梓昊":"化","星·张子烨":"化","林智轩":"数","张启杰":"数","林昊":"数","郭伟宸":"数","陈裕宸":"物数化","陈日炫":"物数"}
	for name in mapping:
		for subject in ["物","数","化"]:
			var g := table()
			g.players.b.hero_name = name
			g.play_card("a",give(g,subject+"竞"),["b"])
			if name=="郭伟宸":
				g.use_skill("b","响应技能",{"skill":"还要学数学呢","accept":false})
			check(pick(g,"a","闪") and pick(g,"b","闪"),"免伤仍需选择 "+name+subject)
			check(g.players.b.hp==(4 if subject in mapping[name] else 3),"免伤范围 "+name+subject)
	for s in ["物竞","数竞","化竞"]:
		var g := table()
		g.players.a.hero_name="陈日炫"
		g.play_card("a",give(g,s),["b"])
		pick(g,"b","肘")
		pick(g,"a","肘")
		check(g.players.b.hp==(2 if s=="物竞" else 3) and g.pending_action.get("skill")=="专注","加伤、专注")
	var g := table()
	g.players.a.hero_name="林昊"
	g._deal_damage(g.players.a,g.players.b,1,card(8,"肘","理"))
	check(g.players.b.hp==2 and g.ignores_attack(g.players.a,card(8,"肘","理")) and g.no_dodge(g.players.b,g.players.a,card(8,"肘","文")),"林昊新版")
	g.players.b.hero_name="陈裕宸"
	g.players.b.no_skills=true
	g.players.b.hp=1
	grant(g,"d",7,"大台北")
	g.play_card("a",give(g),["b"])
	pick(g,"b","闪")
	pick(g,"a","闪")
	check(g._pending_type()=="await_peach","封技及濒死")
	g.respond_peach("d",true,7)
	check(g.players.b.hp==1 and g._pending_type()=="await_play","获救返回")


func assist() -> void:
	for title in ["物竞","数竞"]:
		var g := table()
		g.players.c.hero_name="陈冠融"
		grant(g,"c",20,"闪")
		g.players.c.hand_cards[0].number=12
		g.play_card("a",give(g,title),["b"])
		check(g.pending_action.get("skill")=="gal高手","展示代答窗口")
		g.use_skill("c","响应技能",{"skill":"gal高手","accept":true,"ids":[20]})
		check(not pick(g,"b","肘") and pick(g,"c","肘") and pick(g,"a","肘"),"替换响应者")
		check(g.players.b.hp==4 and g.players.c.hp==(4 if title=="物竞" else 3) and g.players.c.hand_cards.size()==1,"代答免疫与留牌")
		check(g.players.b.favor.get("c")== (1 if title=="物竞" else 2),"代答好感")
	var g := table()
	g.players.a.hero_name="陈冠融"
	grant(g,"a",4,"闪")
	g.players.a.hand_cards[0].number=12
	g.play_card("a",give(g),["b"])
	check(g._pending_type()=="await_competition","禁止替自己发起的竞赛代答")


func records() -> void:
	var g := table()
	g.players.b.hero_name="郭伟宸"
	g.players.b.recorded_names.assign(["物竞","化竞"])
	g.play_card("a",give(g),["b"])
	check(g.pending_action.get("skill")=="还要学数学呢","记录提示")
	g.use_skill("b","响应技能",{"skill":"还要学数学呢","accept":true})
	check(g.players.b.hand_cards.size()==1 and g._pending_type()=="await_play","已记录摸牌且整牌无效")
	g.current_player_id="b"
	g._enter_play()
	check(g.use_skill("b","还要学数学呢",{"name":"物竞","target":"c"}).success and g._pending_type()=="await_competition" and "物竞" not in g.players.b.recorded_names,"移除记录虚拟使用不重入")


func converted() -> void:
	var suits := {}
	var g := table()
	g.players.a.hero_name="神·林慕远"
	g._rng.seed=42
	grant(g,"b",9,"烦死了")
	for i in 20:
		var original := card(200+i,"肘","理")
		original.suit=i%4
		original.number=11
		g.players.a.hand_cards.append(original)
		g.players.a.lin_origin_ids.append(original.card_id)
		g.play_card("a",original.card_id,[],"dizhi")
		var temp: Dictionary = g.pending_action.card
		check(temp.number==11 and temp.suit in [1,3] and g.card_tag(temp)=="draw2" and g.recent_plays.back().converted==temp,"转化信息一致")
		if i%2==0:
			suits[temp.suit]=true
		else:
			check(temp.suit==i%4,"红牌不改")
		g.respond_nullify("b",false)
		check(g.discard_pile.back().name=="肘" and g.discard_pile.back().suit==i%4,"原牌还原")
		for j in 2:
			g.deck.append(card(400+2*i+j,"闪"))
	check(suits.size()==2,"黑牌可转两种花色")
	check(CardData.create_deck().filter(func(it):return it.name=="底盘" and it.suit in [1,3]).size()==4,"原牌四张全红")


func links() -> void:
	var g := table()
	g.players.a.granted_skills.assign(["饮油"])
	g.players.a.judge_area.append(card(5,"音游"))
	g.play_card("a",give(g),["b"])
	check(g.pending_action.get("skill")=="饮油","饮油指定一人")
	g.use_skill("a","响应技能",{"skill":"饮油","accept":true})
	check(g.players.a.hand_cards.size()==1 and g._pending_type()=="await_competition","饮油摸一继续暗选")
	for rescued in [false,true]:
		g=table()
		g.players.a.hero_name="余力钧"
		g.players.a.awakened=true
		g.players.a.marks["练"]=1
		if rescued:
			g.players.b.hp=1
			grant(g,"d",12,"大台北")
		g.play_card("a",give(g),["b"])
		pick(g,"a","肘")
		pick(g,"b","肘")
		if rescued:
			g.respond_peach("d",true,12)
		check(g.pending_action.get("skill")=="muscle","实伤结算后询问收回")
		g.use_skill("a","响应技能",{"skill":"muscle","accept":true})
		check(g.players.a.marks["练"]==0 and g.players.a.hand_cards.size()==1 and g.players.a.hand_cards[0].name=="物竞","一练收回实体牌")
	g=table()
	g.players.b.granted_skills.assign(["绿尸"])
	grant(g,"b",14,"闪")
	g.play_card("a",give(g),["b"])
	g.use_skill("b","响应技能",{"skill":"绿尸","accept":true,"ids":[14]})
	check(g.deck.front().name=="物竞" and g._pending_type()=="await_play","绿尸比较实体竞赛牌")
	g=table()
	g.players.b.hero_name="陈冠融"
	g.players.a.favor["b"]=9
	g.play_card("a",give(g,"化竞"),["b"])
	check(g._pending_type()=="await_play","满好感牌无效")
	g=table()
	g.players.a.hero_name="陈子谦"
	g.players.b.shield=1
	g.play_card("a",give(g,"化竞"),["b"])
	pick(g,"a","闪")
	pick(g,"b","闪")
	check(g.players.b.hp==4 and g.players.b.shield==0 and g.players.a.qin_marks==0 and g.players.a.number_marks==0,"护甲吸收，不触发伤害和数字人生")
