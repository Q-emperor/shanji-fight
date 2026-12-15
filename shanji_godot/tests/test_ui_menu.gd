extends SceneTree
## 主菜单自检：白天/夜晚背景与左下角开关 → 模式选择 → 机器人数量联动（含每个模式的下限）
## → 选将三张牌面 → 开局把模式和武将传到桌面。
## 运行：godot --headless --path . --script res://tests/test_ui_menu.gd

const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const SETTINGS_SCRIPT := "res://scripts/ui/settings.gd"

var _fails: Array[String] = []


func _eq(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])


func _init() -> void:
	await process_frame
	var packed := load(MENU_SCENE) as PackedScene
	if packed == null:
		print("==== ui menu: 1 failure (场景无法加载) ====")
		quit(1)
		return
	var menu := packed.instantiate()
	root.add_child(menu)
	await process_frame

	var settings := root.get_node_or_null("Settings")
	if settings == null:
		_fails.append("Settings autoload 没有起来，背景档位没处存")
	else:
		await _check_background(menu, settings)
	_check_grand_modes(menu)
	_check_mode_wiring(menu)
	await _check_identity_floor(menu)
	await _check_draft_then_start(menu)

	print("==== ui menu: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


## 白天 / 夜晚两张校门的整套规矩：几点算白天、三档怎么循环、界面是不是真摆了两层照片、
## 左下角那颗按钮点一下走一格，以及档位落不落盘。
## 这一项排在最前面跑：后面开局会把菜单 hide() 掉，背景同步在该状态下本来就该跳过。
func _check_background(menu: Node, settings: Node) -> void:
	var saved_mode := String(settings.get("menu_bg_mode"))

	_eq("零点算夜晚", Backdrop.is_daytime(0), false)
	_eq("五点还是夜晚", Backdrop.is_daytime(5), false)
	_eq("六点整起白天", Backdrop.is_daytime(6), true)
	_eq("十七点仍是白天", Backdrop.is_daytime(17), true)
	_eq("十八点整切回夜晚", Backdrop.is_daytime(18), false)
	_eq("二十三点算夜晚", Backdrop.is_daytime(23), false)

	_eq("自动档看表（白天）", Backdrop.wants_day(Backdrop.MODE_AUTO, 9), true)
	_eq("自动档看表（夜晚）", Backdrop.wants_day(Backdrop.MODE_AUTO, 21), false)
	_eq("钉死白天就不看表", Backdrop.wants_day(Backdrop.MODE_DAY, 21), true)
	_eq("钉死夜晚就不看表", Backdrop.wants_day(Backdrop.MODE_NIGHT, 9), false)
	_eq("没这个档位按自动算", Backdrop.wants_day("中午", 21), false)

	_eq("自动点一下是白天", Backdrop.next_mode(Backdrop.MODE_AUTO), Backdrop.MODE_DAY)
	_eq("白天点一下是夜晚", Backdrop.next_mode(Backdrop.MODE_DAY), Backdrop.MODE_NIGHT)
	_eq("夜晚点一下回自动", Backdrop.next_mode(Backdrop.MODE_NIGHT), Backdrop.MODE_AUTO)
	_eq("坏值点一下回自动", Backdrop.next_mode("随便"), Backdrop.MODE_AUTO)
	_eq("自动档文案要说出现在是哪张",
			Backdrop.toggle_text(Backdrop.MODE_AUTO, 21).contains("夜晚"), true)
	_eq("钉死档文案不再提自动", Backdrop.toggle_text(Backdrop.MODE_DAY, 21).contains("自动"), false)

	var day := menu.get_node_or_null("MenuBgDay") as CanvasItem
	var night := menu.get_node_or_null("MenuBg") as CanvasItem
	var dim := menu.get_node_or_null("MenuBgDim") as ColorRect
	if day == null or night == null or dim == null:
		_fails.append("主菜单没有摆出 MenuBg / MenuBgDay / MenuBgDim 三层")
		return
	_eq("白天那张照片进来了", day.get("texture") != null, true)
	_eq("夜晚那张照片进来了", night.get("texture") != null, true)
	_eq("两张不是同一张", day.get("texture") == night.get("texture"), false)
	_eq("照片不吃点击", day.mouse_filter == Control.MOUSE_FILTER_IGNORE, true)
	_eq("压暗层也不吃点击", dim.mouse_filter == Control.MOUSE_FILTER_IGNORE, true)
	await _check_panorama(day)

	# 自动档按表落位（instant：界面刚建起来，没有上一张可溶）。
	Backdrop.refresh(menu, "MenuBg", Backdrop.MODE_AUTO, true)
	_eq("自动档按当前小时落位", float(day.modulate.a),
			1.0 if Backdrop.is_daytime(Backdrop.hour_now()) else 0.0)

	# 钉死夜晚 → 压暗层用重的那档；再钉死白天 → 渐变过去，压暗层跟着轻一档。
	Backdrop.refresh(menu, "MenuBg", Backdrop.MODE_NIGHT, true)
	var night_dim := dim.color.a
	_eq("夜晚先摆回夜景", float(day.modulate.a), 0.0)
	Backdrop.refresh(menu, "MenuBg", Backdrop.MODE_DAY)
	await process_frame
	await process_frame
	await process_frame
	_eq("渐变路上停在两张之间", day.modulate.a > 0.0 and day.modulate.a < 1.0, true)
	await create_timer(Backdrop.FADE_SECONDS + 0.3).timeout
	_eq("渐变落定是白天", float(day.modulate.a), 1.0)
	_eq("白天压得比夜晚轻", dim.color.a < night_dim, true)
	# 同一档再刷一次不该把已经到位的渐变重新点起来。
	Backdrop.refresh(menu, "MenuBg", Backdrop.MODE_DAY)
	_eq("到位后再刷不动手", float(day.modulate.a), 1.0)

	# 左下角那颗按钮。
	var btn := menu.get_node_or_null("MenuBgToggle") as Button
	if btn == null:
		_fails.append("主菜单左下角没有背景切换按钮")
		_restore_mode(settings, saved_mode)
		return
	_eq("按钮摆在左下角", btn.position.x < menu.size.x / 2.0 \
			and btn.position.y > menu.size.y / 2.0, true)
	_eq("按钮没出画", btn.position.y + btn.size.y <= menu.size.y + 1.0, true)
	_eq("按钮有悬停说明", btn.tooltip_text.length() > 0, true)

	settings.call("set_menu_bg_mode", Backdrop.MODE_AUTO)
	_eq("自动档按钮写着自动", btn.text.contains("自动"), true)
	btn.pressed.emit()
	_eq("点一下钉死白天", String(settings.get("menu_bg_mode")), Backdrop.MODE_DAY)
	_eq("按钮跟着改口", btn.text.contains("白天"), true)
	await create_timer(Backdrop.FADE_SECONDS + 0.3).timeout
	_eq("点完背景真的换到白天", float(day.modulate.a), 1.0)
	btn.pressed.emit()
	_eq("再点钉死夜晚", String(settings.get("menu_bg_mode")), Backdrop.MODE_NIGHT)
	btn.pressed.emit()
	_eq("第三下回到自动", String(settings.get("menu_bg_mode")), Backdrop.MODE_AUTO)

	## 同一帧里连改两次档：停在哪儿由最后一档说了算。前一段没跑完的渐变要是没收掉，
	## 它会自顾自跑完，把已经定下来的那张又拽回上一张——这条支路就是自检抓出来的。
	Backdrop.refresh(menu, "MenuBg", Backdrop.MODE_NIGHT, true)
	Backdrop.refresh(menu, "MenuBg", Backdrop.MODE_DAY)
	await process_frame
	day.modulate.a = 1.0
	Backdrop.refresh(menu, "MenuBg", Backdrop.MODE_DAY)
	await create_timer(Backdrop.FADE_SECONDS + 0.3).timeout
	_eq("已到位时把在飞的渐变收掉", float(day.modulate.a), 1.0)

	# 档位要活得过重启，坏值进不了存档。
	settings.call("set_menu_bg_mode", "中午")
	_eq("没这个档位退回自动", String(settings.get("menu_bg_mode")), Backdrop.MODE_AUTO)
	settings.call("set_menu_bg_mode", Backdrop.MODE_NIGHT)
	var probe: Node = load(SETTINGS_SCRIPT).new()
	menu.add_child(probe)
	await process_frame
	await process_frame
	_eq("存档读回夜晚档", String(probe.get("menu_bg_mode")), Backdrop.MODE_NIGHT)
	probe.queue_free()
	await process_frame

	_restore_mode(settings, saved_mode)


## 白天那张是 5.6:1 的校园全景：这一层该由 Panorama 推着从左往右扫，
## 扫到右端不许硬切回起点，得让另一份从左边露头、两份溶在一起接上。
func _check_panorama(day: CanvasItem) -> void:
	var pan := day as Panorama
	if pan == null:
		_fails.append("全景白天图没交给 Panorama 来铺")
		return
	var tex := pan.texture as Texture2D
	_eq("全景够宽才去扫", float(tex.get_width()) / float(tex.get_height()) > Backdrop.PAN_ASPECT, true)
	_eq("横扫层裁掉画外", pan.clip_contents, true)
	var copies := pan.get_children()
	_eq("摆了两份等着互相接刀", copies.size(), 2)
	var a := copies[0] as TextureRect
	var b := copies[1] as TextureRect
	_eq("两份是同一张图", a.texture == b.texture, true)
	_eq("两份都不吃点击",
			a.mouse_filter == Control.MOUSE_FILTER_IGNORE and b.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			true)

	## 这一层暗着的时候 Panorama 本来就该歇着，测横扫得先把它点亮。
	day.modulate.a = 1.0
	## 表交给用例拨：跟着真实帧率走，交接那一瞬就测不准了。
	pan.set_process(false)
	var sweep := a.size.x - pan.size.x

	## 中段：只该有当前那份亮着，另一份停在右端全黑。
	pan.seek(Panorama.PAN_SECONDS * 0.40)
	_eq("中段只有当前那份在显示", float(a.modulate.a) > 0.9 and float(b.modulate.a) < 0.1, true)
	var x0 := a.position.x
	pan.seek(Panorama.PAN_SECONDS * 0.40 + 0.5)
	_eq("画面从左往右走（照片往左推）", a.position.x < x0, true)
	_eq("往左走的量对得上表速",
			absf((a.position.x - x0) + 0.5 / Panorama.PAN_SECONDS * sweep) < 1.0, true)
	var limit := -(a.size.x - pan.size.x) - 1.0
	_eq("横扫没把照片推过头", a.position.x >= limit and b.position.x >= limit, true)

	## 交接那一瞬：两份半明半暗、加起来仍然不透明，中间不许闪出夜景来。
	pan.seek(Panorama.PAN_SECONDS * 0.01)
	var sa := float(a.modulate.a)
	var sb := float(b.modulate.a)
	_eq("交接时两份都在半明半暗", sa > 0.02 and sa < 0.98 and sb > 0.02 and sb < 0.98, true)
	_eq("交接时两份加起来不透明", absf(sa + sb - 1.0) < 0.02, true)
	## 上一份停在右端淡出，不许跟着一起滑——滑过头就把照片外头露出来了。
	_eq("交接时旧那份停在右端", absf(b.position.x + sweep) < 1.0, true)
	var before := a.position.x
	pan.seek(Panorama.PAN_SECONDS * 0.02)
	_eq("交接完接手那份继续往左", a.position.x < before, true)

	## 跨过起点那一帧：亮着的该还是右端，跳回左边缘就是硬切。
	pan.seek(Panorama.PAN_SECONDS - 0.01)
	_eq("到头时当前那份正亮着", float(a.modulate.a) > 0.9, true)
	pan.seek(0.01)
	_eq("跨过起点仍停在右端", float(b.modulate.a) > 0.9 and absf(b.position.x + sweep) < 1.0, true)
	pan.set_process(true)
	day.modulate.a = 0.0


## 自检不该把玩家自己选的档位留在存档里。
func _restore_mode(settings: Node, saved_mode: String) -> void:
	settings.call("set_menu_bg_mode", saved_mode if Backdrop.MODES.has(saved_mode) else "auto")


## 大模式独立页：纸上谈兵（现役，唯一可点）+ 两个筹备占位。
func _check_grand_modes(menu: Node) -> void:
	menu.call("_open_grand_page")
	var page := menu.get("_page") as Control
	_eq("大模式独立页已打开", String(menu.get("_page_kind")), "grand")
	var texts: Array[String] = []
	if page != null:
		for node in page.find_children("*", "Label", true, false):
			if (node as Label).is_visible_in_tree():
				texts.append((node as Label).text)
	var paper_count := 0
	var prep_count := 0
	for node in page.find_children("*", "Label", true, false) as Array:
		var lbl := node as Label
		if not lbl.is_visible_in_tree():
			continue
		if lbl.get_theme_font_size("font_size") == 24:
			if lbl.text == "纸上谈兵":
				paper_count += 1
			elif lbl.text == "筹备中":
				prep_count += 1
	_eq("大模式：纸上谈兵有且只有一张", paper_count, 1)
	_eq("大模式：留了两个筹备空位", prep_count, 2)
	var card_btns: Array = []
	if page != null:
		for node in page.find_children("*", "Button", true, false):
			var b := node as Button
			if b.text == "":
				card_btns.append(b)
	_eq("大模式：只有现役那张能点", card_btns.size(), 1)
	if card_btns.size() == 1:
		(card_btns[0] as Button).pressed.emit()
	_eq("点纸上谈兵进入单机/联机层", String(menu.get("_page_kind")), "platform")
	menu.call("_open_grand_page")
	_eq("大模式页不改变具体玩法", String(menu.get("_mode")), "identity")
	menu.call("_close_page")


## 模式改了，数量框该锁的锁、该回默认值的回、该抬的下限抬，提示行跟着换。
## 2V2 现在有明牌/谜底两档，两档的说明必须各说各的：玩家选的就是那点差别。
func bots_tip(menu: Node) -> String:
	var boxes := menu.get("_mode_boxes") as Dictionary
	var btn := boxes.get(String(menu.get("_mode")), null) as Button
	return String(btn.tooltip_text) if btn != null else ""


func _check_mode_wiring(menu: Node) -> void:
	menu.call("_open_single_page")
	var bots := menu.get("_bot_dropdown") as OptionButton
	menu.call("_select_mode", "2v2")
	_eq("2V2 老写法落到明牌档", String(menu.get("_mode")), "team_open")
	_eq("2V2 机器人数量", int(menu.get("_bot_count")), 3)
	_eq("2V2 锁死数量框", bool(bots.disabled), true)
	_eq("2V2 数量框也从 3 个起", int(bots.get_item_id(0)), 3)
	_eq("当前玩法卡写着 2V2 明牌", String((menu.get("_single_mode_title") as Label).text).contains("明牌"), true)
	_eq("明牌说明挂在悬停提示上",
			String(bots_tip(menu)).contains("身份全部翻开"), true)

	menu.call("_select_mode", "谜底")
	_eq("谜底模式 key", String(menu.get("_mode")), "team_hidden")
	_eq("谜底机器人数量", int(menu.get("_bot_count")), 3)
	_eq("谜底同样锁死数量框", bool((menu.get("_bot_dropdown") as OptionButton).disabled), true)
	_eq("当前玩法卡写着 2V2 谜底", String((menu.get("_single_mode_title") as Label).text).contains("谜底"), true)
	_eq("谜底说明挂在悬停提示上",
			String(bots_tip(menu)).contains("全靠自己读"), true)

	menu.call("_select_mode", "身份局")
	_eq("身份局模式 key", String(menu.get("_mode")), "identity")
	_eq("身份局机器人数量", int(menu.get("_bot_count")), 4)
	_eq("身份局放开数量框", bool(bots.disabled), false)
	_eq("当前玩法卡写着身份局", String((menu.get("_single_mode_title") as Label).text).contains("身份局"), true)
	_eq("身份局说明挂在悬停提示上",
			String(bots_tip(menu)).contains("由主公先动手"), true)
	_eq("说明挂在当前玩法卡上（没有旧提示行）", menu.get("_mode_hint"), null)

	## 身份局人机锁死在 4 个以上：引擎那边 4 个人就发得出身份，但单机这一档
	## 给的是标准 5 人局，低于 4 个的选项根本不该摆在数量框里。
	_eq("身份局数量框只给 4~8", bots.get_item_count(), 5)
	_eq("身份局数量框第一个是 4 个", int(bots.get_item_id(0)), 4)

	## 值被压到下限以下（比如 --bots 2）时，sync 要把它抬回 4 并把选中项跟着挪过去。
	menu.set("_bot_count", 1)
	menu.call("_sync_bot_option")
	_eq("低于下限抬回 4 个", int(menu.get("_bot_count")), 4)
	_eq("抬回后选中第一项", bots.selected, 0)
	## 玩家真去点最低那一档，读的也是项目 id 而不是 index（重建列表后两者已经不对应了）。
	bots.item_selected.emit(2)
	_eq("点第三项读到 6 个", int(menu.get("_bot_count")), 6)

	## 玩家自己调过数量后，切模式要按新模式重置（2V2 的 4 人是硬规则）。
	menu.set("_bot_count", 7)
	menu.call("_select_mode", "brawl")
	_eq("大乱斗回到默认数量", int(menu.get("_bot_count")), 2)
	_eq("当前玩法卡写着大乱斗", String((menu.get("_single_mode_title") as Label).text).contains("大乱斗"), true)
	## 大乱斗没有身份可发，人数门槛不存在，下限仍是 1 个。
	_eq("大乱斗数量框仍从 1 个起", int(bots.get_item_id(0)), 1)
	_eq("大乱斗数量框给满 1~8", bots.get_item_count(), 8)
	_eq("大乱斗说明挂在悬停提示上",
			String(bots_tip(menu)).contains("出牌顺序随机"), true)

	## 认不出来的写法不该把模式搞坏。
	menu.call("_select_mode", "不存在")
	_eq("未知写法保持当前模式", String(menu.get("_mode")), "brawl")

	## 难度下拉只有三档裸名字，不带括号说明。
	var diff_opt := menu.call("_make_difficulty_option") as OptionButton
	_eq("难度下拉三档", diff_opt.get_item_count(), 3)
	_eq("难度第一项是简单", diff_opt.get_item_text(0), "简单")
	_eq("难度第二项是普通", diff_opt.get_item_text(1), "普通")
	_eq("难度第三项是困难", diff_opt.get_item_text(2), "困难")

## 下限那一档真开一局：身份局人机锁死在 4 个起步（连本人 5 人），
## 必须是货真价实的身份局，不能是引擎按「不足 4 人」退回来的大乱斗。
func _check_identity_floor(menu: Node) -> void:
	menu.call("_select_mode", "身份局")
	menu.set("_bot_count", 3)
	menu.call("_sync_bot_option")
	_eq("低于 4 个会被抬上来", int(menu.get("_bot_count")), 4)
	menu.call("_on_start_single_player")
	await process_frame

	var draft: Node = menu.get("_draft")
	if draft == null:
		_fails.append("身份局下限那档点开始没弹出选将面板")
		return
	var offers: Array = draft.call("hero_choices")
	draft.call("_on_card_pressed", String(offers[0]))
	draft.call("_on_confirm")
	await process_frame
	await process_frame

	var table := root.get_node_or_null("GameTable")
	if table == null:
		_fails.append("身份局下限那档没有开出桌面")
		return
	var eng: GameEngine = table.get("engine")
	if eng == null:
		_fails.append("身份局下限那档的桌面没有引擎")
		table.queue_free()
		return
	_eq("人机 4 个共 5 张座位", eng.seat_order.size(), 5)
	_eq("身份局下限不是大乱斗", eng.brawl_mode, false)
	_eq("身份局下限有主公", eng.lord_player_id != "", true)
	var roles: Array = []
	for pid in eng.seat_order:
		roles.append(int(eng.get_player(str(pid)).role))
	## 5 人局的身份是主忠各一、反贼两名、内奸一名（引擎 _build_role_list 的那一行）。
	var distinct: Array = []
	for r in roles:
		if not distinct.has(r):
			distinct.append(r)
	_eq("4 人身份齐了主忠反内", distinct.size(), 4)
	_eq("没有无身份的人", roles.has(-1), false)
	table.queue_free()
	await process_frame


## 开始按钮只发牌，不直接开局：三张牌面 →（可重抽两批）→ 点一张 → 确认 → 桌面。
func _check_draft_then_start(menu: Node) -> void:
	menu.call("_select_mode", "2v2")
	menu.call("_on_start_single_player")
	await process_frame

	var draft: Node = menu.get("_draft")
	if draft == null:
		_fails.append("点开始后没有弹出选将面板")
		return
	var offers: Array = draft.call("hero_choices")
	## 单机改成随意选将：整本武将表都摆出来，不再发三张。
	_eq("牌面张数=全部武将", offers.size(), HeroData.hero_names().size())
	_eq("牌面互不重复", _distinct(offers).size(), offers.size())
	for h in offers:
		_eq("牌面 %s 是能用的武将" % str(h), not HeroData.get_hero(String(h)).is_empty(), true)
	_eq("未选时确认键不可点", bool((draft.get("_confirm") as Button).disabled), true)

	## 遮罩必须吃掉点击，不然玩家会点穿到后面的菜单按钮上。
	var overlay := draft.get("_overlay") as Control
	if overlay == null:
		_fails.append("选将面板没有铺遮罩")
		return
	_eq("遮罩挡住下层", overlay.mouse_filter == Control.MOUSE_FILTER_STOP, true)
	var free_mode := bool(draft.get("_free"))
	_eq("单机走自由选将", free_mode, true)
	var cards_root: Control = draft.get("_grid") if free_mode else draft.get("_cards_box")
	_eq("牌面摆满整个将池", cards_root.get_child_count(), offers.size())
	## 自由选将不再有次数限制，重抽按钮收起来。
	var reroll := draft.find_child("DraftReroll", true, false) as Button
	_eq("自由选将隐藏重抽键", reroll == null or not reroll.visible, true)

	## 重抽之后牌面是新的，挑牌要按换过的这批来。
	offers = draft.call("hero_choices")
	var want := String(offers[1])
	draft.call("_on_card_pressed", want)
	_eq("点牌面记下选中武将", String(draft.call("selected")), want)
	_eq("选中后确认键可点", bool((draft.get("_confirm") as Button).disabled), false)
	draft.call("_on_confirm")
	await process_frame
	await process_frame

	var table := root.get_node_or_null("GameTable")
	if table == null:
		_fails.append("确认选将后没有挂出游戏桌面")
		return
	var eng: GameEngine = table.get("engine")
	if eng == null:
		_fails.append("游戏桌面没有引擎")
		return
	_eq("本人武将是选中的那张", str(eng.get_player("local_player").hero_name), want)
	_eq("桌面进入 2V2", eng.team_mode, true)
	## 菜单上写的 "2v2" 是老的单一 2V2，落到桌面得按明牌档开：主公 +1 这条老规矩才保得住。
	_eq("老写法开成明牌档", eng.team_open, true)
	_eq("2V2 共 4 人", eng.seat_order.size(), 4)
	_eq("桌面不是大乱斗", eng.brawl_mode, false)
	_eq("一桌武将不重样", _distinct(_heroes(eng)).size(), eng.seat_order.size())
	table.queue_free()
	await process_frame


## 重抽两次：换一批三张牌面、次数就地扣掉，第三次按钮就该锁死。
## 单人档由主菜单自己发牌记账，联机那份归服务器数（见 test_ui_lobby）。
func _check_reroll(draft: Node) -> void:
	var reroll := draft.find_child("DraftReroll", true, false) as Button
	if reroll == null:
		_fails.append("选将面板没有重抽按钮")
		return
	## 上限两次，写死在这里是为了和 HeroDraft.REROLLS_MAX、server 的 HERO_REROLLS_MAX 对齐。
	_eq("一人两次重抽", int(draft.get("rerolls_left")), 2)
	_eq("按钮写着剩两次", reroll.text.contains("剩 2 次"), true)

	var first: Array = draft.call("hero_choices")
	draft.call("_on_card_pressed", String(first[0]))
	draft.call("_on_reroll")
	var second: Array = draft.call("hero_choices")
	_eq("重抽后还是三张", second.size(), 3)
	_eq("重抽后互不重样", _distinct(second).size(), 3)
	_eq("重抽把选中的作废", String(draft.call("selected")), "")
	_eq("重抽后确认键锁回去", bool((draft.get("_confirm") as Button).disabled), true)
	_eq("次数就地扣掉", int(draft.get("rerolls_left")), 1)
	_eq("按钮跟着改口", reroll.text.contains("剩 1 次"), true)
	var swapped := false
	for h in second:
		if not first.has(h):
			swapped = true
	## 将池发完会重洗，所以只要求「至少换掉一张」，三张全同不该出现。
	_eq("至少换掉一张", swapped, true)

	draft.call("_on_reroll")
	_eq("两次用完", int(draft.get("rerolls_left")), 0)
	_eq("用完时按钮锁死", bool(reroll.disabled), true)
	_eq("用完时按钮改文案", reroll.text.contains("用完"), true)
	var third: Array = draft.call("hero_choices")
	draft.call("_on_reroll")
	_eq("用完后再点不换牌", third == (draft.call("hero_choices") as Array), true)


func _heroes(eng: GameEngine) -> Array:
	var out: Array = []
	for pid in eng.seat_order:
		out.append(str(eng.get_player(str(pid)).hero_name))
	return out


func _distinct(arr: Array) -> Array:
	var out: Array = []
	for v in arr:
		if not out.has(v):
			out.append(v)
	return out
