extends "res://tests/test_rule_revision.gd"


func _init() -> void:
	sessions()
	counter()
	rescue()
	timing()
	heroes()
	reactions()
	windows()
	print("review291: ",assertions," checks, ",failures," failures")
	quit(int(failures>0))


func sessions() -> void:
	for count in [4,5,6,7,8]:
		var g := EngineRules.new()
		for i in count:
			g.add_player(str(i),str(i))
		var ok: bool = g.start_game({"0":"陈子谦","1":"陈子谦"})
		if count in [6,7]:
			check(not ok,"拒绝非标准身份人数")
			continue
		check(ok and g.players["0"].hero_name==g.players["1"].hero_name,"允许同名")
		if count == 4:
			check(g.team_mode and not g.brawl_mode and g.teams.size()==4,"四人2v2")
			continue
		var roles: Array = g.role_distribution.values()
		check(roles.count(g.Role.REBEL)==(4 if count==8 else 2) and roles.count(g.Role.RENEGADE)==1,"身份分布")
		check(g.players["0"].max_hp-g.players["0"].hp==3,"初始体力与上限分别计算")
		for seat in g.get_game_state("0").players:
			check((seat.role!="??")== (seat.player_id=="0" or seat.player_id==g.lord_player_id),"暗身份")
	var hero := HeroData.get_hero("谢士桀")
	check(hero.hp==7 and hero.max_hp==9,"震业上限不重复叠加")
	check(HeroData.friend_matches(["神·薛祺畅","薛祺畅","神·薛祺畅"]).count("周P")==1,"去前缀去重")


func counter() -> void:
	var g := table()
	grant(g,"a",1,"烦死了")
	grant(g,"c",2,"烦死了")
	grant(g,"c",3,"烦死了")
	g._open_nullify(g.players.a,card(4,"底盘"),{"target":"c","stage":"draw2"})
	check(g.pending_action.ask_queue==["c","a"],"从目标开始询问")
	g.respond_nullify("c",true,2)
	check(g.pending_action.ask_queue==["a"],"不能自己连续反制")
	g.respond_nullify("a",true,1)
	check(g.pending_action.ask_queue==["c"],"他人反制后可以再次打出")
	g.respond_nullify("c",true,3)
	g.players.b.judge_area.append(card(21,"直升机"))
	var judge := card(22,"闪")
	judge.suit = CardData.Suit.HEARTS
	g._apply_judge_effect(g.players.a,card(23,"直升机"),judge,"lightning")
	check(g.players.c.judge_area.size()==1,"跳过已放置直升机的下家")
	g.players.d.judge_area.append(card(24,"直升机"))
	g._apply_judge_effect(g.players.a,card(25,"直升机"),judge,"lightning")
	check(g.discard_pile.has(card(25,"直升机")),"无人可接时弃置")
	g = table()
	grant(g,"b",71,"肘","文")
	g._open_pick_card("a","b","discard")

	for viewer in ["a","","c","d"]:
		var o: Dictionary = g.get_game_state(viewer).pending_action.options[0]
		check(o.hidden and not o.has("face"),"不向旁人展示")
	check(g.respond_pick_card("a",71).success and g.recent_plays.back().destination=="discarded"
			and g.recent_plays.back().cards[0].card_id==71 and g.discard_pile.back().card_id==71,"小测弃置后公开展示")
	grant(g,"b",72,"肘","理")
	g._open_pick_card("a","b","steal")
	check(g.get_game_state("a").pending_action.options[0].hidden,"不影响其他选牌")


func rescue() -> void:
	var g := table()
	g.players.b.hp = 1
	for i in 2:
		grant(g,"c",i+1,"大台北")
	g._deal_damage(g.players.a,g.players.b,2)
	g.respond_peach("c",true,1)
	check(g.pending_action.get("ask_queue",[])==["c"],"其他玩家可以连续救援")
	g.respond_peach("c",true,2)
	check(g.players.b.is_alive and g.players.b.hp==1,"救到正血量")
	g.players.a.hero_name="王熠"
	g.players.a.hp=1
	g.players.b.hero_name="神·薛祺畅"
	g.players.b.hp=4
	g._deal_damage(g.players.a,g.players.b,1,card(6,"肘"))
	check(g.players.b.hp==3,"最后固定伤害为一")
	g.players.b.no_skills=true
	g._deal_damage(g.players.a,g.players.b,1,card(6,"肘"))
	check(g.players.b.hp==1,"音游连锁定技也封锁")
	g.players.b.shield=2
	g._deal_damage(g.players.a,g.players.b,1,card(6,"肘"))
	check(g.players.b.hp==1 and g.players.b.shield==0,"先结算护甲")
	for yes in [true,false]:
		g = table()
		g.players.b.hero_name="陈子谦"
		g.players.b.hp=1
		g.players.b.qin_marks=1
		g.seat_order.assign(["a","d","b","c"])
		g.players.a.equipment.weapon={"attack_range":2,"name":"青釭剑"}
		grant(g,"a",10,"肘")
		grant(g,"d",11,"大台北")
		g.play_card("a",10,["b"])
		g.respond_qin("b","accept")
		check(g._pending_type()=="await_peach","反击前先求救")
		g.respond_peach("d",true,11)
		check(g.pending_action.get("skill")=="朕要诛你九族" and g.players.c.hp==4,"先询问九族")
		g.use_skill("b","响应技能",{"skill":"朕要诛你九族","accept":yes})
		check(g.players.c.hp==(2 if yes else 3) and g.players.b.jiuzu_used==yes,"九族后补虚拟月考，放弃不消耗限定")
		check(g.deck.size()==24 and g.discard_pile.size()==2 and g._pending_type()=="await_play","虚拟月考不消耗实体牌")


func timing() -> void:
	var g := table()
	g.deck.resize(1)
	g.discard_pile.append(card(200,"肘"))
	g.discard_pile.append(card(201,"肘"))
	var drawn := g.draw_cards("a",2)
	check(drawn[0].card_id==100 and g.discard_pile.is_empty() and g.deck.size()==1,"不足一次摸牌时洗弃牌置底")
	g = table()
	g.players.a.granted_skills.append("周P")
	g._start_turn()
	check(g.pending_action.get("skill")=="周P" and g.players.a.hand_cards.is_empty(),"先询问少摸")
	g.use_skill("a","响应技能",{"skill":"周P","accept":true})
	g.players.a.attack_used=1
	g.end_turn("a")
	check(g.current_player_id=="a" and g.players.a.play_index==2 and g.players.a.attack_used==1 and g.players.a.hand_cards.size()==1,"追加阶段不刷新回合额度")
	g.players.b.flip()
	g.end_turn("a")
	check(g.current_player_id=="c" and not g.players.b.face_down and not g.round_seats.has("b"),"翻回并计入本轮")
	g.players.d.flip()
	g.players.d.flip()
	check(not g.players.d.face_down,"翻面两次还原")


func heroes() -> void:
	var g := table()
	var a: EngineRules.PlayerState = g.players.a
	a.hero_name="叶宸哲"
	g.draw_cards("a",3)
	check(a.marks.get("米")==1,"一次摸多张只加一米")
	g.gain_mark(a,"米",12)
	check(a.granted_skills.size()==4,"跨过阈值即解锁")
	grant(g,"b",22,"大台北")
	check(g.use_skill("a","皮梭王").success and a.removed_cards.size()==25 and a.marks["米"]==0,"皮梭王移出指定牌")
	g._events.restore(a)
	check(g.deck.size()==25 and g.players.b.hand_cards.is_empty() and not g.use_skill("a","皮梭王").success,"只洗回牌堆且限定不刷新")
	check(g.use_skill("a","皮梭",{"target":"b"}).success and g.players.b.no_skills,"封锁其他角色")
	g.players.b.no_skills=false
	check(g.players.b.no_skills,"到期清理不移除永久封锁")
	g = table()
	g.players.b.hero_name="叶宸哲"
	g.gain_mark(g.players.b,"米",3)
	grant(g,"a",1,"肘")
	grant(g,"b",2,"闪")
	g.play_card("a",1,["b"])
	check(g.pending_action.get("skill")=="绿尸","唯一目标可选绿尸")
	g.use_skill("b","响应技能",{"skill":"绿尸","accept":true,"ids":[2]})
	check(g.deck.front().card_id==1 and g.discard_pile.size()==1 and g.players.b.hp==4,"来牌置顶，应答弃置")
	g = table()
	g.players.b.hero_name="张梓昊"
	grant(g,"a",1,"肘")
	g.play_card("a",1,["b"])
	check(g.players.b.hp==4 and g.players.a.hand_cards.is_empty(),"感恩不允许支付原肘")
	g = table()
	g.players.a.hero_name="张梓昊"
	grant(g,"a",1,"肘")
	grant(g,"b",2,"肘")
	g.play_card("a",1,["b"])
	check(g.players.c.hp==3 and g.players.b.hp==3 and g.players.b.attack_used==0,"台球先向下家用肘再恢复原攻击")
	g = table()
	g.players.a.hero_name="陈冠融"
	grant(g,"a",1,"闪")
	grant(g,"a",2,"闪")
	check(g.use_skill("a","gal高手",{"target":"b","cards":[1]}).success and not g.use_skill("a","gal高手",{"target":"b","cards":[2]}).success,"赠送回合限一次")
	g.change_favor(g.players.a,g.players.b,9)
	g.change_favor(g.players.a,g.players.b,-1)
	g.draw_cards("b",2)
	check(g.players.b.favor.a==9 and g.players.a.hand_cards.size()==2,"满好感不减，得牌事件只摸一张")


func reactions() -> void:
	var g := table()
	g.players.a.hero_name="张梓昊"
	grant(g,"a",1,"家委会")
	g.play_card("a",1,[])
	for i in 3:
		check(g.use_skill("a","响应技能",{"skill":"可靠","accept":true}).success,"排除一名家委会目标")
	check(g.pending_action.get("picker")=="d" and g.pending_action.pool.size()==4,"至少保留一人，亮牌数不减")
	g.respond_harvest("d",100)
	check(g.discard_pile.size()==4 and g._pending_type()=="await_play","余牌弃置")
	g = table()
	g.players.a.hero_name="叶宸哲"
	g.players.b.hero_name="叶宸哲"
	g.gain_mark(g.players.a,"米",9)
	g.gain_mark(g.players.b,"米",6)
	grant(g,"b",1,"闪")
	g.use_skill("a","皮梭",{"target":"b"})
	check(g.pending_action.get("skill")=="OUT","封锁前允许OUT")
	g.use_skill("b","响应技能",{"skill":"OUT","accept":true,"ids":[1]})
	check(not g.players.b.sealed and g.players.b.hand_cards.is_empty(),"基本牌支付后保留技能")
	g = table()
	g.players.c.hero_name="陈冠融"
	grant(g,"a",1,"肘","理")
	grant(g,"c",2,"大台北")
	g.players.c.hand_cards[0].number=10
	g.play_card("a",1,["b"])
	check(g.pending_action.get("skill")=="gal高手","指定时展示代答")
	g.use_skill("c","响应技能",{"skill":"gal高手","accept":true,"ids":[2]})
	check(g.players.c.hp==4 and g.players.c.hand_cards.size()==1 and g.players.b.favor.get("c")==1,"展示后留手，实际承伤者免理肘")
	g = table()
	g.players.a.hero_name="刘晓珲"
	grant(g,"a",1,"闪")
	g.players.a.hand_cards[0].suit=CardData.Suit.SPADES
	grant(g,"b",2,"肘","理")
	check(g.use_skill("a","想玩",{"cards":[1],"target":"b"}).success,"想玩转垫脚")
	g.respond_duel("b",2)
	check(g.players.a.hp==3 and g.players.a.hand_cards.size()==1 and g.players.a.hand_cards[0].card_id==1,"只回收本次转化材料，不复制响应肘")
	g = table()
	g.players.a.hero_name="施子诚"
	g.draw_cards("a",2)
	check(g.players.a.hand_cards.is_empty() and g.discard_pile.size()==2,"好搬掌正常摸牌且补偿不重入")
	grant(g,"c",1,"肘")
	check(g._events.exchange(g.players.a,{"first":"b","second":"c","positions":[0]}).success,"按暗牌位置重排")
	check(g.players.b.hand_cards.size()==1 and g.players.c.hand_cards.size()==1 and g.players.c.hand_cards[0].card_id==123,"奇数从底部补牌")
	g = table()
	g.players.b.hero_name="神·薛祺畅"
	g.players.c.hero_name="神·薛祺畅"
	g.use_skill("b","神模式",{"on":true})
	check(g.shen_enabled(g.players.b) and not g.shen_enabled(g.players.c),"同名角色模式开关独立")
	g = table()
	g.players.b.hp=1
	g.players.b.pen_active=true
	grant(g,"d",1,"大台北")
	g._deal_damage(g.players.a,g.players.b,1)
	check(not g.players.b.is_alive and g.players.d.hand_cards.size()==1,"无效救援不消耗牌")
	g = table()
	g.players.b.hero_name="陈子谦"
	g.players.b.qin_marks=1
	g.players.b.hp=1
	g.seat_order.assign(["a","d","b","c"])
	g.players.a.equipment.weapon={"attack_range":2,"name":"青釭剑"}
	grant(g,"a",10,"肘")
	g.play_card("a",10,["b"])
	g.respond_qin("b","accept")
	check(not g.players.b.is_alive and g.players.c.hp==4,"阵亡不补发月考")


func windows() -> void:
	for offer in [false,true]:
		var g := table()
		var events := []
		g._damage.rescue_hooks["替代"]["test"] = func(actor,dying,_state):
			if actor == dying:
				events.append("替代")
			return false
		g._damage.rescue_hooks["自救"]["test"] = func(actor,dying,_state):
			if actor == dying:
				events.append("自救")
				dying.hp=1
			return false
		if offer:
			grant(g,"a",1,"大台北")
		g._deal_damage(g.players.a,g.players.c,4)
		if offer:
			check(events.is_empty(),"在常规救援之前不询问自救")
			g.respond_peach("a",false)
		check(g.players.c.is_alive and g.players.c.hp==1 and events==["替代","自救"],"求救失败的共同入口与复核")
