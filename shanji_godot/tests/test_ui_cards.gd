extends SceneTree
## 卡牌说明的两条通路：悬停详情（含装备牌）+ 牌义一览。
## 改名过的牌（肘 / 大台北 / 融侨楼废墟…）字面看不出用途，所以原名和规则
## 必须出现在每一张能摸到的牌面上：手牌、装备栏、牌堆、图鉴。
## 运行：godot --headless --path . --script res://tests/test_ui_cards.gd

const TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const HUMAN := "local_player"

var _fails: Array[String] = []


func _init() -> void:
	await process_frame
	_check_origin_table()
	_check_describe()

	var table := _make_table("测试谦", "关羽", 2)
	if table == null:
		print("==== ui cards: 1 failure (场景无法实例化) ====")
		quit(1)
		return
	_check_hand_hover(table)
	await _check_hand_hover_keeps_order(table)
	await _check_hand_reuse(table)
	_check_equip_hover(table)
	_check_pile_hover(table)
	await _check_codex(table)

	print("==== ui cards: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


func _make_table(pname: String, hero: String, bot_count: int) -> Control:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		_fails.append("无法加载 %s" % TABLE_SCENE)
		return null
	var node := packed.instantiate()
	node.call("setup_single_player", pname, hero, bot_count)
	root.add_child(node)
	return node


func _engine(table: Control) -> GameEngine:
	return table.get("engine") as GameEngine


func _mk_card(cid: int, suit: int, number: int, name: String, ctype: int,
		kind: int = 0, ar: int = 0) -> Dictionary:
	return {"card_id": cid, "suit": suit, "number": number,
			"card_type": ctype, "kind": kind, "name": name, "attack_range": ar}


## 改名对照表里的每一张，都得有自己的规则正文，不能只剩一个梗名。
func _check_origin_table() -> void:
	for card_name in CardData.CARD_ORIGIN.keys():
		var origin := CardData.origin_of(card_name)
		if origin == "":
			_fails.append("%s 在对照表里却查不到原名" % card_name)
		var desc := CardData.desc_of(card_name)
		if desc == "无额外说明" or desc.length() < 6:
			_fails.append("%s 没有规则说明" % card_name)
		var titled := CardData.titled(card_name)
		if not titled.contains(card_name) or not titled.contains(origin):
			_fails.append("%s 的带名说明不完整：%s" % [card_name, titled])


## describe() 是三行文案的总出口：手牌悬停、装备格、图鉴都从这儿走。
func _check_describe() -> void:
	var steal := _mk_card(801, 3, 4, "融侨楼废墟", CardData.CardType.STRATAGEM, 1)
	var text := CardData.describe(steal)
	for want in ["融侨楼废墟（原【顺手牵羊】）", "方块4", "锦囊牌"]:
		if not text.contains(want):
			_fails.append("【融侨楼废墟】说明缺「%s」：%s" % [want, text])
	if text.contains("无额外说明"):
		_fails.append("【融侨楼废墟】说明落到占位文案")

	var blade := _mk_card(802, 0, 5, "青龙偃月刀", CardData.CardType.EQUIPMENT,
			CardData.EquipKind.WEAPON, 3)
	var btext := CardData.describe(blade)
	for want in ["青龙偃月刀", "装备牌", "攻击范围 3"]:
		if not btext.contains(want):
			_fails.append("装备牌说明缺「%s」：%s" % [want, btext])
	if CardData.describe({}) != "":
		_fails.append("空牌的说明应当是空串")

	## 学科肘：大牌面仍是「肘」，悬停 / 图鉴文案要带上「文肘」等展示名和原名。
	for v in CardData.ELBOW_VARIANTS:
		var subject := _mk_card(803, 2, 8, "肘", CardData.CardType.BASIC, CardData.BasicKind.ATTACK)
		subject["variant"] = v
		var stext := CardData.describe(subject)
		for want in [v + "肘（原【杀】）", "与普通【肘】完全相同"]:
			if not stext.contains(want):
				_fails.append("【%s肘】说明缺「%s」：%s" % [v, want, stext])
		if CardData.display_name(subject) != v + "肘":
			_fails.append("【%s肘】展示名错误：%s" % [v, CardData.display_name(subject)])


## 手牌悬停：CardView 自带 tooltip，另有一条铺在手牌区上方的即时说明。
func _check_hand_hover(table: Control) -> void:
	var eng := _engine(table)
	var hand: Array[Dictionary] = [
			_mk_card(810, 0, 5, "直升机", CardData.CardType.STRATAGEM,
					CardData.StratagemKind.LIGHTNING),
			_mk_card(811, 1, 7, "闪", CardData.CardType.BASIC, CardData.BasicKind.DODGE),
			_mk_card(812, 0, 1, "诸葛连弩", CardData.CardType.EQUIPMENT,
					CardData.EquipKind.WEAPON, 5)]
	eng.get_player(HUMAN).hand_cards = hand
	table.call("_refresh")

	var views: Array = []
	_collect(table.get("_hand_box") as Node, views, "card_view.gd")
	if views.size() != hand.size():
		_fails.append("手牌只建了 %d 张 CardView（应为 %d）" % [views.size(), hand.size()])
	var crossbow_tip := ""
	for view in views:
		var tip := String((view as Control).tooltip_text)
		if tip.length() < 12:
			_fails.append("手牌悬停说明是空的：%s" % tip)
		elif tip.contains("无额外说明"):
			_fails.append("手牌悬停说明缺正文：%s" % tip)
		if tip.contains("诸葛连弩"):
			crossbow_tip = tip
	## 装备牌也常攥在手里等着装，同样得写清攻击范围。
	if not crossbow_tip.contains("攻击范围 5"):
		_fails.append("手里的装备牌没写攻击范围：%s" % crossbow_tip)

	table.call("_on_hand_card_hovered", hand[0])
	var label := table.get("_card_info_label") as Label
	## 显隐挂在整块浮层板上（只藏里面那行字会留一条空底板的黑杠），
	## 所以查的是牌子本身，标签的 visible 一直是 true。
	var float_panel := table.get("_info_float") as Control
	if label == null or float_panel == null or not float_panel.visible:
		_fails.append("悬停手牌后没有出现即时牌义行")
	elif not label.text.contains("闪电"):
		_fails.append("即时牌义行没带原名：%s" % label.text)
	table.call("_on_hand_card_left")
	if float_panel != null and float_panel.visible:
		_fails.append("鼠标移开后即时牌义行没有收起")


## 鼠标在手牌上扫过：次序、横间距和竖向位置都不许变。
## 以前 CardView 悬停时 move_to_front()，把 _hand_box 的子节点序打乱，
## 而 _layout_hand() 照子节点序摆位置，牌就「随机重新排序」了。
## 这里一律用 Node/Control + call() 摸卡牌：--script 自检里静态引用
## class_name 脚本会把 theme.gd 在 autoload 之前拉进来，整份编译失败。
func _check_hand_hover_keeps_order(table: Control) -> void:
	var eng := _engine(table)
	var hand: Array[Dictionary] = []
	for i in 10:
		hand.append(_mk_card(830 + i, 1, i + 2, "闪",
				CardData.CardType.BASIC, CardData.BasicKind.DODGE))
	eng.get_player(HUMAN).hand_cards = hand
	table.set("selected_card_id", 834)
	table.call("_refresh")

	var box := table.get("_hand_box") as Control
	if box == null:
		_fails.append("拿不到 _hand_box")
		return
	await process_frame

	var kids := box.get_children()
	var ids: Array = []
	var xs: Array = []
	var ys: Array = []
	for kid in kids:
		var c := kid as Control
		ids.append(int(kid.call("card_id")))
		xs.append(c.global_position.x)
		ys.append(c.global_position.y)
	if ids.size() != hand.size():
		_fails.append("手牌节点数 %d != 手牌数 %d" % [ids.size(), hand.size()])
		return
	## 先确认这一排牌确实摆开了（父链走完过布局），下面的比对才有意义。
	for i in range(1, xs.size()):
		if xs[i] <= xs[i - 1]:
			_fails.append("手牌一开始就没按次序摆开：%s" % xs)
			return

	## 从右往左扫一遍：每进每出都成对触发，模拟鼠标横穿整排手牌。
	for i in range(ids.size() - 1, -1, -1):
		var cv := box.get_child(i)
		cv.call("_on_hover_in")
		cv.call("_on_hover_out")

	var now_ids: Array = []
	for kid in box.get_children():
		now_ids.append(int(kid.call("card_id")))
	if now_ids != ids:
		_fails.append("鼠标扫过手牌后次序变了：%s → %s" % [ids, now_ids])
	for i in ids.size():
		var c := box.get_child(i) as Control
		if not is_equal_approx(c.global_position.x, xs[i]):
			_fails.append("第 %d 张牌横移了（%s → %s）" % [i, xs[i], c.global_position.x])

	## 叠压时选中牌要压住邻居，但只能靠 z_index，不能改子节点序。
	for i in ids.size():
		var c := box.get_child(i) as Control
		var want_z := 1 if ids[i] == 834 else 0
		if c.z_index != want_z:
			_fails.append("第 %d 张牌悬停后层次没复位（z=%d，应为 %d）"
					% [i, c.z_index, want_z])

	## 牌义行出现/收起时整排手牌不能跟着上下跳：说明那行走的是桌面余量，
	## 不该把手牌区挪位子。显隐在浮层板上，这里就开关那块板。
	var info := table.get("_card_info_label") as Label
	if info == null:
		_fails.append("拿不到 _card_info_label")
		return
	var float_panel := table.get("_info_float") as Control
	if float_panel == null:
		_fails.append("拿不到牌义浮层")
		return
	info.text = "【闪】原【闪】：出牌阶段对攻击范围内的角色使用，" \
			+ "目标角色需打出一张闪，否则受到 1 点伤害。这句话够长，会换行。"
	float_panel.visible = true
	await process_frame
	for i in ids.size():
		var c := box.get_child(i) as Control
		if not is_equal_approx(c.global_position.y, ys[i]):
			_fails.append("牌义行出现后第 %d 张牌上下跳了（%s → %s）"
					% [i, ys[i], c.global_position.y])
	float_panel.visible = false
	table.set("selected_card_id", -1)


## 刷新不重建已有手牌控件：鼠标停在同张牌上时悬停层级与抬升姿态都要保住，
## 不能每次行动都重播一遍手牌入场动画。走掉的牌要清掉，留下的牌沿用原控件。
func _check_hand_reuse(table: Control) -> void:
	var eng := _engine(table)
	var hand: Array[Dictionary] = [
			_mk_card(840, 1, 3, "大台北", CardData.CardType.BASIC, CardData.BasicKind.PEACH),
			_mk_card(841, 2, 7, "肘", CardData.CardType.BASIC, CardData.BasicKind.ATTACK),
			_mk_card(842, 0, 5, "直升机", CardData.CardType.STRATAGEM,
					CardData.StratagemKind.LIGHTNING)]
	eng.get_player(HUMAN).hand_cards = hand
	table.call("_refresh")
	await process_frame
	var views := table.get("_hand_views") as Dictionary
	if views == null or views.size() != hand.size():
		_fails.append("手牌复用表里的牌数不对：%s" % str(views))
		return
	var v0 := views.get(840) as Control
	var v1 := views.get(841) as Control
	if v0 == null or v1 == null:
		_fails.append("手牌复用表里缺了手牌控件")
		return
	v0.call("_on_hover_in")
	v0.set("_cur_lift", -6.0)
	eng.get_player(HUMAN).hand_cards = hand
	table.call("_refresh")
	await process_frame
	if not (table.get("_hand_views") as Dictionary).get(840) == v0:
		_fails.append("同一手牌刷新后 CardView 被重建了（悬停与动画会被重置）")
	if not bool(v0.get("_hovered")):
		_fails.append("刷新后悬停状态丢了（鼠标还停在同一张牌上）")
	if v0.z_index != 2:
		_fails.append("刷新后悬停层级掉回 %d（应为 2）" % v0.z_index)
	if float(v0.get("_cur_lift")) > -1.0:
		_fails.append("刷新把悬停抬升姿态打回原地了（动画重播）")
	v0.call("_on_hover_out")

	eng.get_player(HUMAN).hand_cards = [hand[0], hand[2]]
	table.call("_refresh")
	await process_frame
	var views2 := table.get("_hand_views") as Dictionary
	if views2.size() != 2 or views2.get(840) != v0:
		_fails.append("换牌后留下的牌没有复用原控件")
	if views2.has(841):
		_fails.append("走掉的牌还留在手牌控件表里")
	if is_instance_valid(v1):
		_fails.append("走掉的牌控件没有被释放")
	if (table.get("_hand_box") as Node).get_child_count() != 2:
		_fails.append("手牌节点数没跟着手牌变（应为 2）")


## 装备栏：四格各有一条悬停说明，空格也要说清这一格是干什么的。
func _check_equip_hover(table: Control) -> void:
	var eng := _engine(table)
	var me: GameEngine.PlayerState = eng.get_player(HUMAN)
	me.equipment = {"weapon": _mk_card(820, 0, 5, "青龙偃月刀",
			CardData.CardType.EQUIPMENT, CardData.EquipKind.WEAPON, 3),
			"armor": _mk_card(821, 2, 2, "仁王盾",
			CardData.CardType.EQUIPMENT, CardData.EquipKind.ARMOR, 0)}
	table.call("_refresh")

	var bars: Array = []
	_collect(table, bars, "equip_slots.gd")
	if bars.is_empty():
		_fails.append("桌面上找不到装备栏")
		return
	var weapon_tip := ""
	var empty_tip := ""
	for bar in bars:
		for child in (bar as Node).get_children():
			var tip := String((child as Control).tooltip_text)
			if tip.contains("青龙偃月刀"):
				weapon_tip = tip
			elif tip.contains("空"):
				empty_tip = tip
	if not weapon_tip.contains("武器"):
		_fails.append("武器格说明没说是武器：%s" % weapon_tip)
	if not weapon_tip.contains("攻击范围 3"):
		_fails.append("武器格说明没写攻击范围：%s" % weapon_tip)
	if empty_tip == "":
		_fails.append("空装备格没有悬停说明")


## 牌堆/弃牌堆：堆顶那张牌也要能问出牌义。
func _check_pile_hover(table: Control) -> void:
	var eng := _engine(table)
	eng.discard_pile.append(_mk_card(830, 1, 9, "垫脚", CardData.CardType.STRATAGEM, 1))
	table.call("_refresh")
	var discard := table.get("_discard_pile") as Control
	var deck := table.get("_deck_pile") as Control
	if discard == null or deck == null:
		_fails.append("桌面上缺牌堆控件")
		return
	if not String(discard.tooltip_text).contains("【垫脚】（原【决斗】）"):
		_fails.append("弃牌堆悬停没带堆顶牌义：%s" % discard.tooltip_text)
	if not String(deck.tooltip_text).contains("牌堆"):
		_fails.append("牌堆悬停说明缺失：%s" % deck.tooltip_text)


## 牌义一览：改名对照和规则一屏能查完，关掉不残留、重复点不叠层。
func _check_codex(table: Control) -> void:
	table.call("_on_open_codex")
	await process_frame
	var panels: Array = []
	_collect(table, panels, "card_codex.gd")
	if panels.size() != 1:
		_fails.append("牌义面板数量不对：%d" % panels.size())
		return
	var body := _all_text(panels[0] as Node)
	for want in ["直升机", "闪电", "音游", "乐不思蜀", "大台北", "桃", "文肘", "理肘", "体肘"]:
		if not body.contains(want):
			_fails.append("牌义一览缺「%s」" % want)

	panels[0].call("close")
	await process_frame
	## 连点两下只该有一层：遮罩是全屏的，叠两层会把亮度叠成灰白。
	table.call("_on_open_codex")
	table.call("_on_open_codex")
	await process_frame
	var again: Array = []
	_collect(table, again, "card_codex.gd")
	if again.size() != 1:
		_fails.append("重复点【牌义】后面板层数为 %d" % again.size())


## 收一遍桌面上的说明控件：它们没有固定路径，排版一改就会挪位置。
## 这里按脚本文件名认人，不写 `node is CardView`：静态引用 UI 类会把 theme.gd
## 拽进本脚本的编译依赖，而 --script 模式下自动加载单例还没注册，直接编译失败。
func _collect(node: Node, out: Array, script_name: String) -> void:
	if node == null:
		return
	for child in node.get_children():
		var s := child.get_script() as GDScript
		if s != null and String(s.resource_path.get_file()) == script_name:
			out.append(child)
		_collect(child, out, script_name)


func _all_text(node: Node) -> String:
	var out := ""
	for c in node.get_children():
		if c is Label:
			out += (c as Label).text + "|"
		elif c is RichTextLabel:
			out += (c as RichTextLabel).get_parsed_text() + "|"
		else:
			out += _all_text(c)
	return out
