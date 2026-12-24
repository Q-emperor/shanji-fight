extends RefCounted
## 桌面开发自检工具：只吃开发参数（--skin / --shot / --gear / --fxtest / --banner），
## 正式对局永远不会走到这里，所以从 game_table.gd 单独拆出来，免得主桌面文件越滚越大。
##
## 这里不 preload game_table（它没有 class_name，也避免两种脚本互相依赖），
## 只用 `t` 这个不做类型标注的引用去调桌面的成员。

const CardData := preload("res://scripts/core/card_data.gd")
const GameEngine := preload("res://scripts/core/game_engine.gd")

var t   # GameTable


func _init(table) -> void:
	t = table


## --skin <桌面>:<牌面> 直接切皮肤，用来看换肤后的桌面截图。
## 只改内存不改 Settings：走 set_* 会写盘，把玩家自己选的皮肤冲掉。
func skin() -> void:
	var raw := ""
	var args: Array = OS.get_cmdline_user_args()
	for i in args.size():
		if String(args[i]) == "--skin" and i + 1 < args.size():
			raw = String(args[i + 1])
	if raw == "":
		return
	var parts := raw.split(":", false, 1)
	if parts.size() < 2:
		return
	## 此刻控件还没画第一帧，直接改登记表就全桌生效。
	Skins.set_current(parts[0], parts[1])


## --shot 等界面稳定后存一张桌面截图再退出，用来核对排版。
## 配 --gear 会先往装备栏和判定区塞几张牌，好核对四格装备栏的排版。
## 配 --pile 会往弃牌堆塞牌，用来看堆顶那张牌面画得对不对。
## 配 --info 会把牌义浮层钉在某一张手牌上方，用来看它压住桌面哪一块。
## 配 --hint 会先按一下提示按钮，看浮字与亮牌。
func screenshot() -> void:
	if OS.get_cmdline_user_args().has("--gear"):
		gear()
	if OS.get_cmdline_user_args().has("--aim"):
		aim()
	if OS.get_cmdline_user_args().has("--pile"):
		pile()
	## --victory：直接摊开结算页，用来看「共 N 回合 / 再来一局 / 返回主菜单」这一版。
	if OS.get_cmdline_user_args().has("--victory"):
		t._show_victory(t.engine.get_game_state(t.player_id))
	## --roster：展开左侧名册，截图看展开后的排版（日志常驻，不用开关）。
	if OS.get_cmdline_user_args().has("--roster"):
		t._toggle_roster()
	if OS.get_cmdline_user_args().has("--menu"):
		t._open_main_menu()
	## --respond：伪造一个「需要出闪」的询问 + 三张闪，验证「点手牌挑一张」的界面。
	if OS.get_cmdline_user_args().has("--respond"):
		var me2 = t.engine.players[t.player_id]
		me2.hand_cards = [
			{"card_id": 81, "suit": CardData.Suit.HEARTS, "number": 4, "card_type": 0, "kind": 1, "name": "闪"},
			{"card_id": 82, "suit": CardData.Suit.DIAMONDS, "number": 6, "card_type": 0, "kind": 1, "name": "闪"},
			{"card_id": 83, "suit": CardData.Suit.SPADES, "number": 9, "card_type": 0, "kind": 0, "name": "肘"},
			{"card_id": 84, "suit": CardData.Suit.DIAMONDS, "number": 11, "card_type": 3, "kind": 0, "name": "的卢"},
		]
		t.engine.pending_action = {
			"type": "await_dodge", "target": t.player_id,
			"attacker": "p1", "amount": 1, "source_card": {"name": "肘"},
		}
		## 点一张「不合格」的装备牌：编辑后的逻辑应该照样能选中，按按钮才校验。
		t._on_card_clicked(84)
		t._refresh()
	## --lin：把林慕远的「原有手牌」快照强行喂满，专门看古一中按钮。
	if OS.get_cmdline_user_args().has("--lin"):
		var lme = t.engine.players[t.player_id]
		lme.lin_origin_ids.clear()
		for c in lme.hand_cards:
			lme.lin_origin_ids.append(int(c.get("card_id", -1)))
		t._refresh()
	## --shenhand：塞一手「红桃装备/梅花装备/方片锦囊/黑桃」的牌，专门看神模式贴图换没换。
	if OS.get_cmdline_user_args().has("--shenhand"):
		var me = t.engine.players[t.player_id]
		me.hand_cards = [
			{"card_id": 91, "suit": CardData.Suit.CLUBS, "number": 13, "card_type": 2, "kind": 0, "name": "烦死了"},
			{"card_id": 92, "suit": CardData.Suit.DIAMONDS, "number": 6, "card_type": 3, "kind": 0, "name": "仁王盾"},
			{"card_id": 93, "suit": CardData.Suit.SPADES, "number": 9, "card_type": 3, "kind": 0, "name": "八卦阵"},
			{"card_id": 94, "suit": CardData.Suit.HEARTS, "number": 4, "card_type": 3, "kind": 0, "name": "藤甲"},
		]
		t._refresh()
	## --harvest：摊开一张「家委会」选牌界面（4 张），看居中的排版。
	if OS.get_cmdline_user_args().has("--harvest"):
		var pool: Array = []
		var names := ["肘", "大台北", "闪", "音游"]
		for i in names.size():
			pool.append({"card_id": 90 + i, "suit": i % 4, "number": 3 + i,
					"card_type": 0, "kind": i % 3, "name": names[i]})
		t.engine.pending_action = {"type": "await_harvest", "picker": t.player_id,
				"pool": pool, "queue": [t.player_id]}
		t._refresh()
	## --newhand：把「无 / 延时锦囊 / 骰子」塞进手牌，看新牌的卡面。
	if OS.get_cmdline_user_args().has("--newhand"):
		var me = t.engine.players[t.player_id]
		me.hand_cards = [
			{"card_id": 95, "suit": CardData.Suit.SPADES, "number": 9, "card_type": 1,
				"kind": CardData.StratagemKind.VOID, "name": "无"},
			{"card_id": 96, "suit": CardData.Suit.HEARTS, "number": 10, "card_type": 1,
				"kind": CardData.StratagemKind.DELAY, "name": "延时锦囊"},
			{"card_id": 97, "suit": CardData.Suit.DIAMONDS, "number": 10, "card_type": 1,
				"kind": CardData.StratagemKind.DICE, "name": "骰子"},
			{"card_id": 98, "suit": CardData.Suit.CLUBS, "number": 5, "card_type": 0,
				"kind": 0, "name": "肘"},
		]
		t._refresh()
	## --pending：往引擎的待结算列表塞两张牌，截图看桌面中央的展示。
	if OS.get_cmdline_user_args().has("--pending"):
		var me_p = t.engine.players[t.player_id]
		var other_id := ""
		for pid in t.engine.players.keys():
			if String(pid) != t.player_id:
				other_id = String(pid)
				break
		var other_p = t.engine.players.get(other_id)
		if other_p == null:
			other_p = me_p
		var c1 := {"card_id": 8301, "suit": CardData.Suit.SPADES, "number": 9,
				"card_type": 0, "kind": 0, "name": "肘"}
		var c2 := {"card_id": 8302, "suit": CardData.Suit.HEARTS, "number": 4,
				"card_type": 1, "kind": 0, "name": "垫脚"}
		t.engine.resolving_cards = [
			{"player_id": other_id, "player_name": String(other_p.name), "card": c1, "to_discard": true},
			{"player_id": t.player_id, "player_name": String(me_p.name), "card": c2, "to_discard": true},
		]
		t._refresh()
	## --qin：给陈子谦塞两个「秦」，截图看技能排上的计数。
	if OS.get_cmdline_user_args().has("--qin"):
		var me_qin = t.engine.players[t.player_id]
		me_qin.qin_marks = 2
		t._refresh()
	## --shen：把神模式打开，截图看按钮亮起来的样子。
	if OS.get_cmdline_user_args().has("--shen"):
		t._toggle_shen_mode()
	## --intro：把武将介绍浮层直接摊开，用来截这张图。
	if OS.get_cmdline_user_args().has("--intro"):
		t._show_hero_intro(str(t.engine.players[t.player_id].hero_name))
	await t.get_tree().create_timer(1.8).timeout
	## 提示按钮的浮字与亮牌要一帧才铺得开，自检截图先点一下再看。
	if OS.get_cmdline_user_args().has("--hint"):
		t._on_hint_pressed()
		await t.get_tree().create_timer(0.4).timeout
	## 浮层要等布局落定再挂：_ready 那会儿容器还没排过版，
	## 手牌区的位置还是初始的 (0,0)，量出来的上沿自然对不上。
	if OS.get_cmdline_user_args().has("--info"):
		info_float()
		await t.get_tree().create_timer(0.3).timeout
	## 截图前把鼠标挪到角落：窗口里留着真实光标时，悬停牌义浮层会盖住牌桌，截出来不干净。
	t.get_viewport().warp_mouse(Vector2(4, 4))
	await t.get_tree().create_timer(0.25).timeout
	## --hovercard：把第一张手牌的悬停态钉住，截扇形抬起 + 邻居让位的效果。
	if OS.get_cmdline_user_args().has("--hovercard") and t._hand_box != null and t._hand_box.get_child_count() > 0:
		var hv := t._hand_box.get_child(1) as Control if t._hand_box.get_child_count() > 1 else t._hand_box.get_child(0) as Control
		if hv != null and hv.has_method("_on_hover_in"):
			if t._bot_timer != null:
				t._bot_timer.stop()
			hv.call("_on_hover_in")
			t.call("_layout_hand")
			await t.get_tree().create_timer(0.45).timeout
	var img: Image = t.get_viewport().get_texture().get_image()
	img.save_png("user://table_shot.png")
	print("截图已存 ", OS.get_user_data_dir(), "/table_shot.png")
	t.get_tree().quit()


func info_float() -> void:
	if t.engine == null:
		return
	var me = t.engine.players.get(t.player_id)
	if me == null or me.hand_cards.is_empty():
		return
	## 挑最长的那张：说明折几行、会不会盖住邻座，只有长牌义才量得出来。
	t._on_hand_card_hovered(me.hand_cards[me.hand_cards.size() - 1])


## --aim 把回合挪到自己手上、塞两张牌并选中【音游】，
## 用来看牌堆摞和目标金框在真实布局里的位置关系。
func aim() -> void:
	if t.engine == null:
		return
	var me = t.engine.players.get(t.player_id)
	if me == null:
		return
	t.engine.current_player_id = t.player_id
	t.engine.turn_phase = GameEngine.TurnPhase.PLAY
	me.hand_cards.append(dev_card(910, CardData.Suit.SPADES, 7,
			CardData.CardType.BASIC, "肘", 0))
	me.hand_cards.append(dev_card(911, CardData.Suit.HEARTS, 3,
			CardData.CardType.STRATAGEM, "音游", 0, CardData.StratagemKind.INDULGENCE))
	t.selected_card_id = 911
	t.targeting_mode = true
	t._refresh()


## --pile 往弃牌堆塞三张牌，堆顶那张是五字的【融侨楼废墟】——
## 牌名最长、最容易塞不下，它画得开其余那些就都画得开。
func pile() -> void:
	if t.engine == null:
		return
	for i in 2:
		t.engine.discard_pile.append(dev_card(920 + i, CardData.Suit.CLUBS, 12,
				CardData.CardType.EQUIPMENT, "贯石斧", 3))
	t.engine.discard_pile.append(dev_card(922, CardData.Suit.HEARTS, 9,
			CardData.CardType.STRATAGEM, "融侨楼废墟", 0, CardData.StratagemKind.STEAL))
	t._refresh()


## 只在开发参数下走这条路：正式对局不会碰它。
func gear() -> void:
	if t.engine == null:
		return
	var me = t.engine.players.get(t.player_id)
	if me != null:
		me.equipment["weapon"] = dev_card(900, CardData.Suit.SPADES, 5,
				CardData.CardType.EQUIPMENT, "青龙偃月刀", 3)
		me.equipment["armor"] = dev_card(901, CardData.Suit.CLUBS, 2,
				CardData.CardType.EQUIPMENT, "仁王盾", 0)
		me.equipment["horse_plus"] = dev_card(902, CardData.Suit.HEARTS, 13,
				CardData.CardType.EQUIPMENT, "的卢", 0)
	for pid in ["bot_0", "bot_1"]:
		var p = t.engine.players.get(pid)
		if p == null:
			continue
		p.equipment["weapon"] = dev_card(903, CardData.Suit.DIAMONDS, 8,
				CardData.CardType.EQUIPMENT, "朱雀羽扇", 4)
		p.equipment["horse_minus"] = dev_card(905, CardData.Suit.SPADES, 7,
				CardData.CardType.EQUIPMENT, "赤兔", 0)
		p.judge_area.append(dev_card(904, CardData.Suit.SPADES, 9,
				CardData.CardType.STRATAGEM, "音游", 0, CardData.StratagemKind.INDULGENCE))
	t._refresh()


## kind 必须给对：card_tag() 认的是 kind 而不是牌名，塞错 kind 的假牌
## 会让目标合法性判定走错分支，截图看着像 bug。
func dev_card(cid: int, suit: int, number: int, ctype: int, cname: String,
		ar: int, kind := 0) -> Dictionary:
	return {"card_id": cid, "suit": suit, "number": number, "card_type": ctype,
			"kind": kind, "name": cname, "attack_range": ar}


## --fxtest 启动时循环播放一轮桌面特效，便于截图核对。
func fx_check() -> void:
	await t.get_tree().create_timer(1.2).timeout
	for i in 4:
		t._fx.show_played("玩家", "肘", "基本")
		t._fx_card("bot_0", "垫脚", "锦囊")
		t._fx_card("bot_1", "赤兔", "装备")
		t._fx.float_number("-2", Color("#ff5252"), t._row_top_center("bot_0"))
		t._fx.float_text("【仁德】", GameTheme.GOLD,
				t._row_top_center("bot_1") - Vector2(0, 24))
		t._pulse_seat("bot_2", Color(1.6, 0.5, 0.5))
		t._fx_draw("bot_0", 2)
		t._fx_discard("bot_1", 2)
		t._fx_judge("bot_2", "黑桃 7")
		t._fx_shuffle()
		await t.get_tree().create_timer(1.5).timeout
	t.get_tree().quit()


## --banner 卡在截图前 0.3 秒把横幅重新砸一次，用来看居中和字号。
func banner() -> void:
	await t.get_tree().create_timer(1.45).timeout
	t._show_turn_banner("▶ 你的回合 ◀", true)
