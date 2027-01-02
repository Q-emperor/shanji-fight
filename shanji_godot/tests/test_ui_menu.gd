extends SceneTree
## 主菜单自检：视频背景 → 模式选择 → 机器人数量联动（含每个模式的下限）
## → 选将三张牌面 → 开局把模式和武将传到桌面。
## 运行：godot --headless --path . --script res://tests/test_ui_menu.gd

const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const SETTINGS_SCRIPT := "res://scripts/ui/settings.gd"
const RL_STORE := preload("res://scripts/roguelike/roguelike_store.gd")
const RL_DATA := preload("res://scripts/roguelike/roguelike_data.gd")

var _fails: Array[String] = []


func _eq(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])


func _check_scroll_origin_center(menu: Node, what: String) -> void:
	var overlay := menu.find_child("PaperScrollTransition", true, false)
	var at_center := overlay != null and (overlay.get("_origin") as Vector2).distance_to((menu as Control).size * 0.5) < 1.0
	_eq(what, at_center, true)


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
	await _check_intro(menu)
	await _check_home_layout(menu)
	var profile := root.get_node_or_null("Profile")
	if profile == null:
		_fails.append("Profile autoload 没有起来")
		print("==== ui menu: 1 failures ====")
		quit(1)
		return

	await _check_codex_pages(menu)
	await _check_profile_page(menu)
	await _check_keyboard_sfx(menu)
	await _check_settings(menu)
	await _check_grand_modes(menu)
	_check_mode_wiring(menu)
	await _check_identity_floor(menu)
	await _check_draft_then_start(menu)
	await _check_random_start(menu)
	await _check_home_buttons(menu)

	print("==== ui menu: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


func _check_intro(menu: Node) -> void:
	var screen := menu.get_node_or_null("StartScreen") as Control
	if screen == null:
		_fails.append("缺少开始界面")
		return
	var profile := root.get_node("Profile")
	var old_name: String = profile.get("player_name")
	var configured: bool = profile.get("nickname_set")
	var home := menu.get_node("Home") as Control
	_eq("开始界面隐藏大厅", home.visible, false)
	var prompt := screen.get_node("StartPrompt") as Label
	_eq("开场提示", prompt.text, "点击屏幕开始游戏")
	var logo := screen.get("logo") as TextureRect
	_eq("开场图标占短边六成", logo.size.x, roundf(minf(screen.size.x, screen.size.y) * 0.6))
	_eq("提示与图标相隔48像素", prompt.position.y - logo.get_rect().end.y, 48.0)
	_eq("提示无描边", prompt.get_theme_constant("outline_size"), 0)
	profile.set("nickname_set", false)
	_click_control(screen)
	await process_frame
	var edit := screen.find_child("StartNickname", true, false) as LineEdit
	var button := screen.find_child("SubmitNickname", true, false) as Button
	_eq("点击后出现输入框", edit.is_visible_in_tree() and edit.has_focus(), true)
	_eq("输入框提示", edit.placeholder_text, "请输入玩家昵称")
	_eq("允许输入超长内容", edit.max_length, 0)
	_eq("光标闪动", edit.caret_blink and is_equal_approx(edit.caret_blink_interval, 0.5), true)
	for valid in ["一二三四五六七八", "一二三四五六ABCD", "1234567890123456", "  云游  "]:
		_eq("有效昵称：" + valid, profile.call("nickname_error", valid), "")
	for invalid in ["一二三四五六七八九", "一二三四五六ABCDE", "12345678901234567", "繁體字測試名稱甲乙"]:
		_eq("超长昵称：" + invalid, profile.call("nickname_error", invalid), "昵称长度超过限制")
	_eq("全角空格", profile.call("nickname_error", "　 "), "昵称不能为空")
	_eq("合并空格并去首尾", profile.call("clean_nickname", "  山   鸡  杀　"), "山 鸡 杀")
	_eq("空格占一格正好满", profile.call("nickname_error", "一二三四五六七   A"), "")
	_eq("空格导致超限", profile.call("nickname_error", "一二三四五六七 AB"), "昵称长度超过限制")
	edit.text = "山鸡"
	edit.caret_column = 1
	edit.insert_text_at_caret("   A   ")
	# 脚本插入不会自动发出用户粘贴时的 text_changed。
	edit.text_changed.emit(edit.text)
	await process_frame
	_eq("开场粘贴合并空格", edit.text, "山 A 鸡")
	_eq("中间粘贴光标", edit.caret_column, 4)
	_eq("按钮为方形", button.size, Vector2(56, 56))
	edit.text = "   "
	edit.text_submitted.emit(edit.text)
	_eq("拒绝空白", home.visible, false)
	var warning := screen.find_child("NicknameError", true, false) as Label
	_eq("开场提示字号", warning.get_theme_font_size("font_size"), 20)
	_eq("错误提示无光晕", warning.has_node("NoticeGlow"), false)
	_eq("空名红字", warning.text, "昵称不能为空")
	_eq("无描边", warning.get_theme_constant("outline_size"), 0)
	edit.text = "一二三四五六七八九"
	button.pressed.emit()
	_eq("超长输入不进大厅", home.visible, false)
	_eq("超长保留原输入", edit.text, "一二三四五六七八九")
	_eq("错误提示加粗", (warning.get_theme_font("font") as FontVariation).variation_embolden > 0, true)
	warning.call("_shake", 1.0 / 24.0)
	var first_peak := absf(warning.position.x)
	warning.call("_shake", 21.0 / 24.0)
	_eq("末次振幅减弱", absf(warning.position.x) < first_peak and first_peak > 14, true)
	_eq("超长提示", warning.text, "昵称长度超过限制")
	_eq("原名不变", profile.get("player_name"), old_name)
	await create_timer(0.65).timeout
	_eq("抖动后归位", warning.position.x, 0.0)
	_eq("停留时不透明", warning.modulate.a, 1.0)
	await create_timer(2.3).timeout
	_eq("淡出后隐藏", warning.visible, false)
	edit.text = "  云间  "
	button.pressed.emit()
	await process_frame
	_eq("进入大厅", home.visible, true)
	_eq("大厅恢复遮罩", (menu.get_node("MenuBgDim") as ColorRect).color, Color(0.020, 0.038, 0.060, 0.62))
	_eq("同步档案", profile.get("player_name"), "云间")
	_eq("同步联机", root.get_node("Net").get("player_name"), "云间")
	profile.call("load_profile")
	_eq("重新加载仍记住昵称", profile.get("nickname_set"), true)
	menu.call("_show_start_screen")
	menu.get_node("StartScreen").set("force_nickname", false)
	_click_control(menu.get_node("StartScreen"))
	await process_frame
	_eq("老玩家直接进入大厅", home.visible, true)
	menu.call("_show_start_screen")
	screen = menu.get_node("StartScreen")
	screen.set("force_nickname", true)
	_click_control(screen)
	_eq("测试时已有昵称也显示输入框", (screen.find_child("StartNickname", true, false) as Control).is_visible_in_tree(), true)
	edit = screen.find_child("StartNickname", true, false)
	edit.text = "玩家"
	edit.text_submitted.emit(edit.text)
	await process_frame
	profile.call("load_profile")
	_eq("回车提交并记住主动选择的默认名", home.visible and profile.get("nickname_set"), true)
	menu.call("_show_start_screen")
	await process_frame
	var start_screen := menu.get_node_or_null("StartScreen") as Control
	_eq("开始界面不再挂模式切换", menu.find_child("ModeSwitch", true, false) == null, true)
	_eq("开始界面不再有模式页签", menu.find_child("ModeTabRogue", true, false) == null, true)
	_eq("开始界面重新显示", start_screen != null, true)
	if start_screen != null:
		start_screen.set("force_nickname", false)
		_click_control(start_screen)
		await process_frame
	_eq("开始游戏后默认进入纸上谈兵主页", home.visible and String(menu.get("_grand_mode")) == "paper", true)
	profile.set("player_name", old_name)
	profile.emit_signal("profile_changed")
	profile.set("nickname_set", configured)
	profile.call("save_profile")


## 一个静音循环的流云视频覆盖大厅，原暗色遮罩仍在视频上方。
func _check_background(menu: Node, settings: Node) -> void:
	var bg := menu.get_node_or_null("MenuBg") as AspectRatioContainer
	var video := menu.get_node_or_null("MenuBg/CampusClouds") as VideoStreamPlayer
	var dim := menu.get_node_or_null("MenuBgDim") as ColorRect
	if bg == null or video == null or dim == null:
		_fails.append("主菜单缺少视频背景或压暗层")
		return
	await process_frame
	_eq("校园流云视频已加载", video.stream.resource_path, "res://assets/campus_clouds.ogv")
	_eq("背景自动播放并循环", video.autoplay and video.loop and video.is_playing(), true)
	_eq("视频静音", is_zero_approx(video.volume), true)
	_eq("铺满并裁切", bg.clip_contents and bg.stretch_mode == AspectRatioContainer.STRETCH_COVER, true)
	_eq("保持原片比例", absf(video.size.aspect() - 1582.0 / 996.0) < 0.005, true)
	_eq("视频铺满大厅", video.size.x >= bg.size.x and video.size.y >= bg.size.y, true)
	_eq("视频居中", video.get_rect().get_center().distance_to(bg.size * 0.5) < 1.5, true)
	_eq("压暗层在视频上方", dim.get_index() > bg.get_index(), true)
	_eq("开场减淡遮罩", dim.color, Color(0.020, 0.038, 0.060, 0.42))
	for layer in [bg, video, dim]:
		_eq("背景不吃点击", layer.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	_eq("大厅不再显示石碑", menu.get_node_or_null("MenuBgBlocks"), null)
	_eq("设置里不再存背景档位", settings.get("menu_bg_mode"), null)
	menu.hide()
	_eq("大厅隐藏时暂停解码", video.paused, true)
	menu.show()
	_eq("返回大厅恢复播放", video.paused, false)


## 主页左上：玩家头像（可点换）+ 玩家名称；大厅不再有立绘卡/立绘欣赏/语音行/左右切换。
func _check_home_layout(menu: Node) -> void:
	var name_lbl := menu.find_child("BrandName", true, false) as Label
	if name_lbl == null:
		_fails.append("主菜单没有把玩家名称做成标题")
	else:
		_eq("标题是玩家名称", name_lbl.text, menu.get_node("/root/Profile").get("player_name"))
		_eq("玩家名称占比较大", name_lbl.get_theme_font_size("font_size") >= 44, true)
		var original := name_lbl.text
		var row := menu.find_child("MenuProfile", true, false) as Control
		var row_width := row.size.x
		for sample in ["一二三四五六七八", "WWWWWWWWWWWWWWWW"]:
			name_lbl.text = sample
			await process_frame
			await process_frame
			var width := name_lbl.get_theme_font("font").get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, 46).x
			_eq("主页昵称保持46号字", name_lbl.get_theme_font_size("font_size"), 46)
			_eq("主页昵称完整显示", name_lbl.size.x >= floorf(width) and not name_lbl.clip_text, true)
			_eq("长昵称不撑开菜单", row.size.x, row_width)
		name_lbl.text = original
		await process_frame
	var avatar := menu.find_child("HomeAvatar", true, false) as Control
	_eq("左上角是玩家头像", avatar != null, true)
	if avatar != null:
		_eq("头像可点击", avatar.clickable, true)
		_eq("头像占比较大", avatar.custom_minimum_size.x >= 88.0, true)
	var sub := menu.find_child("BrandSubtitle", true, false) as Label
	if sub == null:
		_fails.append("主菜单没有把破局者/ID 做成副标题")
	else:
		_eq("副标题带破局者", sub.text.contains("破局者"), true)
	_eq("图鉴入口在", menu.find_child("MenuCodex", true, false) != null, true)
	_eq("山鸡往事入口在", menu.find_child("MenuHistory", true, false) != null, true)
	_eq("个人档案入口在", menu.find_child("MenuProfile", true, false) != null, true)
	_eq("旧的事件入口已合并进图鉴", menu.find_child("MenuEvents", true, false), null)
	_eq("左上角不再写山鸡杀", menu.find_child("BrandTitle", true, false), null)
	_eq("主页不再摆全息卡", menu.get("_home_art"), null)
	_eq("主页不再摆滚动舞台", menu.get("_home_stage"), null)
	_eq("立绘欣赏按钮已移除", menu.find_child("ArtButton", true, false), null)
	_eq("上一位按钮已移除", menu.find_child("ArtPrevButton", true, false), null)
	_eq("下一位按钮已移除", menu.find_child("ArtNextButton", true, false), null)
	_eq("台词栏已移除", menu.find_child("VoiceLine", true, false), null)
	_eq("移除右上角按钮容器", menu.find_child("TopButtons", true, false), null)
	var profile_btn := menu.find_child("MenuProfile", true, false) as Button
	var settings_btn := menu.find_child("MenuSettingsButton", true, false) as Button
	_eq("设置入口唯一", menu.find_children("MenuSettingsButton", "Button", true, false).size(), 1)
	if settings_btn != null and profile_btn != null:
		_eq("设置和个人档案同列", settings_btn.get_parent(), profile_btn.get_parent())
		_eq("设置紧接个人档案", settings_btn.get_index(), profile_btn.get_index() + 1)
		_eq("设置使用齿轮图标", settings_btn.get_meta("kind", ""), "settings")
	for n in ["MenuCodex", "MenuHistory", "MenuProfile", "MenuSettingsButton"]:
		var b := menu.find_child(n, true, false) as Button
		if b != null:
			_eq("菜单按键尺寸不变：" + n, b.custom_minimum_size, Vector2(0, 88))
			_eq("菜单按键仍在左列：" + n, b.size.x <= 360.0, true)

	## 左下角 Tips：定时轮换三条语录
	var tips := menu.find_child("HomeTips", true, false) as Label
	if tips == null:
		_fails.append("左下角没有 Tips 语录")
	else:
		_eq("Tips 带前缀", tips.text.begins_with("Tips: "), true)
		_eq("Tips 是约定语录之一",
				tips.text in ["Tips: 巅峰产生假拥护，黄昏见证真信徒",
						"Tips: 铁粉是黑的，钾粉是白的",
						"Tips: 滚木滚木滚木~~~"], true)
	_eq("Tips 定时器在跑", menu.get("_tips_timer") != null, true)
	var timer := menu.get("_tips_timer") as Timer
	if timer != null:
		_eq("Tips 定时轮换间隔 5 秒", timer.wait_time, 5.0)
		_eq("Tips 定时器循环触发", timer.one_shot, false)

	## 悬停菜单项：该项放大，右侧显示放大图标 + 简介
	var preview := menu.find_child("HomeMenuPreview", true, false) as Control
	_eq("主页有菜单简介预览", preview != null, true)
	var hist := menu.find_child("MenuHistory", true, false) as Button
	if preview != null and hist != null:
		_eq("未悬停时预览隐藏", preview.visible, false)
		hist.emit_signal("mouse_entered")
		await create_timer(0.25).timeout
		_eq("悬停山鸡往事显示预览", preview.visible, true)
		var picon := menu.find_child("HomeMenuPreviewIcon", true, false) as LobbyIcon
		if picon != null:
			_eq("右侧预览图标实际尺寸", picon.size, Vector2(400, 400))
			_eq("右侧预览图标线宽", is_equal_approx(picon.stroke_width, 6.8), true)
		_eq("预览图标来自悬停项", picon != null and picon.kind == "history", true)
		var pdesc := menu.find_child("HomeMenuPreviewDesc", true, false) as Label
		_eq("山鸡往事预览简介", pdesc != null and pdesc.text == "希望在这里，能有你们的影子", true)
		var codex_btn := menu.find_child("MenuCodex", true, false) as Button
		if codex_btn != null and preview != null:
			codex_btn.emit_signal("mouse_entered")
			await process_frame
			_eq("图鉴预览简介", pdesc != null and pdesc.text == "那么何时，才能与你们重逢", true)
			codex_btn.emit_signal("mouse_exited")
			await create_timer(0.2).timeout
		var prof_btn := menu.find_child("MenuProfile", true, false) as Button
		if prof_btn != null and preview != null:
			prof_btn.emit_signal("mouse_entered")
			await process_frame
			_eq("个人档案预览简介", pdesc != null and pdesc.text == "你好，破局者", true)
			prof_btn.emit_signal("mouse_exited")
			await create_timer(0.2).timeout
		var row := hist.get_meta("row", false) as Control
		_eq("悬停的菜单项放大", row != null and row.scale.x > 1.05, true)
		if row != null:
			var small := row.get_child(0) as LobbyIcon
			_eq("左列图标保持原尺寸", small != null and small.size == Vector2(42, 42), true)
			_eq("左列图标保持原线宽", small != null and is_equal_approx(small.stroke_width, 2.0), true)
		hist.emit_signal("mouse_exited")
		await create_timer(0.25).timeout
		_eq("移开后预览隐藏", preview.visible, false)
		_eq("移开后菜单项恢复", row != null and is_equal_approx(row.scale.x, 1.0), true)


## 图鉴：入口三张闪光牌 → 角色图鉴（头像格+全息详情）/ 牌意一览 / 事件。
func _check_codex_pages(menu: Node) -> void:
	menu.call("_open_codex_hub")
	await process_frame
	_eq("图鉴入口页已打开", String(menu.get("_page_kind")), "codex")
	var page := menu.get("_page") as Control
	if page == null:
		_fails.append("图鉴入口页没挂出来")
		return
	var hub := page.find_child("CodexHub", true, false) as Node
	if hub == null:
		_fails.append("图鉴入口页没有 CodexHub")
		return
	var cards: Array = hub.call("cards")
	_eq("图鉴入口三张闪光牌", cards.size(), 3)
	var codex_faces: Array = []
	for c in cards:
		codex_faces.append((c as Node).get("_face_tex"))
	var bg_rect := page.find_child("CodexBg", true, false) as TextureRect
	_eq("图鉴页使用夜景阶梯背景图", bg_rect != null and bg_rect.texture != null, true)
	var codex_nav := page.find_child("CodexBottomNav", true, false) as Control
	_eq("图鉴回到大厅按钮移到左下角",
			codex_nav != null and is_equal_approx(codex_nav.anchor_top, 1.0)
			and is_equal_approx(codex_nav.anchor_bottom, 1.0), true)
	_eq("左下角返回按钮就是大厅返回", codex_nav != null and codex_nav.find_child("PageBack", true, false) != null, true)
	_eq("图鉴背景带暗色遮罩与上下渐变",
			page.find_child("CodexBgTint", true, false) != null
			and page.find_child("CodexBgShade", true, false) != null, true)
	var titles: Array = []
	for c in cards:
		titles.append(String((c as Node).get("title")))
	_eq("三张牌名称是角色图鉴/牌意一览/事件", titles, ["角色图鉴", "牌意一览", "事件"])
	_eq("三张牌都挂了闪光牌脚本",
			String((cards[0] as Node).get_script().resource_path).ends_with("codex_flash_card.gd"), true)
	_eq("牌面中心有图标",
			(cards[0] as Node).find_child("CodexCardIcon", true, false) != null, true)
	_eq("三张牌使用手牌类型配色", [String(cards[0].get("card_type")), String(cards[1].get("card_type")),
			String(cards[2].get("card_type"))], ["基本", "锦囊", "装备"])
	_eq("三张牌带手牌式角标", [String(cards[0].get("badge_text")), String(cards[1].get("badge_text")),
			String(cards[2].get("badge_text"))], ["鉴", "牌", "事"])
	_eq("三张牌都有生图牌面", [
			(cards[0] as Node).get("_face_tex") != null,
			(cards[1] as Node).get("_face_tex") != null,
			(cards[2] as Node).get("_face_tex") != null], [true, true, true])
	_eq("三张牌牌面各不相同",
			(cards[0] as Node).get("_face_tex") != (cards[1] as Node).get("_face_tex")
			and (cards[1] as Node).get("_face_tex") != (cards[2] as Node).get("_face_tex")
			and (cards[0] as Node).get("_face_tex") != (cards[2] as Node).get("_face_tex"), true)
	await process_frame
	_eq("图鉴入口三张牌有角落飞入动画", bool(hub.call("is_intro_running")), true)
	hub.call("finish_intro")
	await process_frame
	await process_frame
	var left_card := cards[0] as Control
	var mid_card := cards[1] as Control
	var right_card := cards[2] as Control
	_eq("三张牌扇形排布：左牌外倾", left_card.rotation < -0.05, true)
	_eq("三张牌扇形排布：右牌外倾", right_card.rotation > 0.05, true)
	_eq("三张牌扇形排布：中间高两边低", mid_card.position.y < left_card.position.y and mid_card.position.y < right_card.position.y, true)
	_eq("三张牌摆开：相邻牌不叠在一起",
			mid_card.position.x - left_card.position.x >= 188.0, true)
	_eq("三张牌摆开：右牌在中间牌右侧",
			right_card.position.x - mid_card.position.x >= 188.0, true)
	var left_x_before := left_card.position.x
	var right_x_before := right_card.position.x
	hub.call("force_hover", 1)
	hub.call("_process", 1.0)
	_eq("悬停的牌放大", mid_card.scale.x > 1.4, true)
	_eq("悬停的牌回正", absf(mid_card.rotation) < 0.01, true)
	_eq("悬停时左牌向左散开", left_card.position.x < left_x_before - 50.0, true)
	_eq("悬停时右牌向右散开", right_card.position.x > right_x_before + 50.0, true)
	hub.call("force_hover", -1)
	hub.call("_process", 1.0)

	## 角色图鉴：左列表 + 右详情（与选将详情同款的分栏）
	(cards[0] as Node).emit_signal("chosen")
	await process_frame
	_eq("点角色图鉴进角色页", String(menu.get("_page_kind")), "heroes")
	page = menu.get("_page") as Control
	var hero_list := page.find_child("CodexHeroList", true, false) if page != null else null
	var hero_detail_panel := page.find_child("CodexHeroDetailPanel", true, false) if page != null else null
	if hero_list == null:
		_fails.append("角色图鉴页没有左侧列表 CodexHeroList")
	else:
		_eq("角色图鉴列表行数=全部武将", hero_list.get_child_count(), HeroData.hero_names().size())
		_eq("角色图鉴有右侧详情面板", hero_detail_panel != null, true)
		var first_btn := hero_list.get_child(0) as Button
		_eq("列表行是按钮", first_btn != null, true)
		if first_btn != null:
			_eq("列表行有头像控件",
					first_btn.find_children("*", "HeroPortrait", true, false).size() >= 1, true)
			_eq("列表行有名称文字",
					first_btn.find_children("*", "Label", true, false).size() >= 1, true)
			_eq("列表第一行默认选中", String(menu.get("_codex_hero_name_lbl").text) == String(first_btn.get_meta("hero", "")), true)
			var second_btn := hero_list.get_child(1) as Button if hero_list.get_child_count() > 1 else null
			if second_btn != null:
				second_btn.pressed.emit()
				await process_frame
				var holo := menu.get("_codex_hero_card") as Node
				_eq("点列表行不弹浮层", menu.get("_detail_overlay"), null)
				_eq("右侧全息卡切到所选武将", String(holo.get("hero_name")) == String(second_btn.get_meta("hero", "")), true)
				_eq("右侧详情名称同步", String(menu.get("_codex_hero_name_lbl").text) == String(second_btn.get_meta("hero", "")), true)
				_eq("右侧有技能说明", (menu.get("_codex_hero_skills_box") as Node).get_child_count() >= 1, true)
	## ESC 从角色图鉴回图鉴入口，再 ESC 回大厅
	menu.call("_on_page_back")
	await process_frame
	_eq("角色图鉴返回图鉴入口", String(menu.get("_page_kind")), "codex")
	menu.call("_on_page_back")
	await process_frame
	_eq("图鉴入口返回大厅", String(menu.get("_page_kind")), "")

	## 牌意一览第一层：基本牌/锦囊牌/装备牌三张牌
	menu.call("_open_codex_hub")
	await process_frame
	page = menu.get("_page") as Control
	hub = page.find_child("CodexHub", true, false)
	cards = hub.call("cards")
	(cards[1] as Node).emit_signal("chosen")
	await process_frame
	_eq("点牌意一览进牌类入口", String(menu.get("_page_kind")), "card_types")
	page = menu.get("_page") as Control
	var type_hub := page.find_child("CardTypeHub", true, false) as Node
	if type_hub == null:
		_fails.append("牌类入口没有 CardTypeHub")
	else:
		var type_cards: Array = type_hub.call("cards")
		_eq("牌类入口三张牌", type_cards.size(), 3)
		var type_titles: Array = []
		for c in type_cards:
			type_titles.append(String((c as Node).get("title")))
		_eq("牌类入口分为基本牌/锦囊牌/装备牌", type_titles, ["基本牌", "锦囊牌", "装备牌"])
		_eq("牌类入口沿用类型配色", [String(type_cards[0].get("card_type")), String(type_cards[1].get("card_type")),
				String(type_cards[2].get("card_type"))], ["基本", "锦囊", "装备"])
		_eq("牌类入口角标为基/锦/装", [String(type_cards[0].get("badge_text")), String(type_cards[1].get("badge_text")),
				String(type_cards[2].get("badge_text"))], ["基", "锦", "装"])
		_eq("牌类入口三张牌有独立牌面",
				[String(type_cards[0].get("face_key")), String(type_cards[1].get("face_key")),
				String(type_cards[2].get("face_key"))], ["basic", "stratagem", "equipment"])
		var type_faces: Array = []
		for c in type_cards:
			type_faces.append((c as Node).get("_face_tex"))
		_eq("牌类入口三张牌面都加载成功",
				[type_faces[0] != null, type_faces[1] != null, type_faces[2] != null], [true, true, true])
		_eq("牌类入口牌面与图鉴入口三张牌不同",
				[type_faces[0] != codex_faces[0], type_faces[1] != codex_faces[1], type_faces[2] != codex_faces[2]],
				[true, true, true])
		_eq("牌类入口三张牌面各不相同",
				type_faces[0] != type_faces[1] and type_faces[1] != type_faces[2] and type_faces[0] != type_faces[2], true)
		await process_frame
		_eq("牌类入口三张牌也有角落飞入动画", bool(type_hub.call("is_intro_running")), true)
		type_hub.call("finish_intro")
		await process_frame
		await process_frame
		_eq("牌类入口也是扇形排布", (type_cards[0] as Control).rotation < -0.05 and (type_cards[2] as Control).rotation > 0.05, true)
		(type_cards[0] as Node).emit_signal("chosen")
		await process_frame
		_eq("点基本牌进牌义内页", String(menu.get("_page_kind")), "cards")
		page = menu.get("_page") as Control
		var card_list := page.find_child("CardCodexList", true, false) if page != null else null
		var card_preview := page.find_child("CodexCardPreview", true, false) if page != null else null
		var card_detail_panel := page.find_child("CardCodexDetailPanel", true, false) if page != null else null
		if card_list == null:
			_fails.append("牌义内页没有左侧列表 CardCodexList")
		else:
			_eq("基本牌列表非空", card_list.get_child_count() >= 1, true)
			_eq("牌义内页右侧有详情面板", card_detail_panel != null, true)
			_eq("牌义内页有牌面预览", card_preview != null and String(card_preview.get_script().resource_path).ends_with("card_view.gd"), true)
			_eq("牌义内页不再有看明白了按钮", _find_button_with_text(page, "看明白了"), null)
			var first_row := card_list.get_child(0) as Button
			if first_row != null:
				var rows: Dictionary = menu.get("_codex_card_rows")
				var selected_name := String(first_row.get_meta("card", ""))
				_eq("默认选中第一张牌", CardData.display_name(menu.get("_codex_card_preview").get("card")) == selected_name, true)
				for row_key in rows.keys():
					if String(row_key) != selected_name:
						(rows[row_key] as Button).pressed.emit()
						await process_frame
						_eq("点牌义列表行切换右侧预览",
								CardData.display_name(menu.get("_codex_card_preview").get("card")) == String(row_key), true)
						_eq("点牌义列表行切换标题",
								String(menu.get("_codex_card_title_lbl").text) == CardData.titled(String(row_key)), true)
						_eq("右侧规则说明非空", String(menu.get("_codex_card_desc_lbl").text) != "", true)
						break
		menu.call("_on_page_back")
		await process_frame
		_eq("牌义内页返回牌类入口", String(menu.get("_page_kind")), "card_types")
	menu.call("_on_page_back")
	await process_frame
	_eq("牌类入口返回图鉴入口", String(menu.get("_page_kind")), "codex")
	menu.call("_on_page_back")

	## 事件
	menu.call("_open_codex_hub")
	await process_frame
	page = menu.get("_page") as Control
	hub = page.find_child("CodexHub", true, false)
	cards = hub.call("cards")
	(cards[2] as Node).emit_signal("chosen")
	await process_frame
	_eq("点事件进事件页", String(menu.get("_page_kind")), "events")
	menu.call("_on_page_back")
	await process_frame
	_eq("事件页返回图鉴入口", String(menu.get("_page_kind")), "codex")
	menu.call("_on_page_back")
	await process_frame


## 头像自定义：点大厅头像弹选择器；个人档案左侧头像同样可换。
func _check_profile_page(menu: Node) -> void:
	var avatar := menu.find_child("HomeAvatar", true, false) as Control
	if avatar != null:
		_eq("大厅头像可接收鼠标点击", avatar.mouse_filter == Control.MOUSE_FILTER_STOP, true)
		_click_control(avatar)
		await process_frame
		var picker := menu.find_child("AvatarPickerOverlay", true, false)
		_eq("点大厅头像弹出头像选择器", picker != null, true)
		var pnode := menu.find_child("AvatarPicker", true, false)
		if pnode != null:
			pnode.call("close")
		await process_frame
	_eq("选择器关闭后清掉", menu.find_child("AvatarPickerOverlay", true, false), null)

	menu.call("_open_profile_page")
	await process_frame
	var pv := menu.find_child("ProfileAvatar", true, false) as Control
	_eq("个人档案徽章里是玩家头像", pv != null, true)
	if pv != null:
		_eq("档案头像可接收鼠标点击", pv.mouse_filter == Control.MOUSE_FILTER_STOP, true)
		_click_control(pv)
		await process_frame
		var picker2 := menu.find_child("AvatarPickerOverlay", true, false)
		_eq("点档案头像弹出选择器", picker2 != null, true)
		var pnode2 := menu.find_child("AvatarPicker", true, false)
		if pnode2 != null:
			pnode2.call("close")
		await process_frame
	## 选内置头像：点选择器里的一条，Profile 与存档文件都要跟着变。
	var profile := menu.get_node("/root/Profile")
	var old_name: String = String(profile.get("player_name"))
	var old_set: bool = profile.get("nickname_set")
	var old_hero: String = String(profile.get("avatar_hero"))
	var old_custom: bool = bool(profile.get("avatar_custom"))
	var old_custom_bytes := PackedByteArray()
	if old_custom:
		old_custom_bytes = FileAccess.get_file_as_bytes("user://avatar_custom.png")
	_click_control(avatar)
	await process_frame
	var picker3 := menu.find_child("AvatarPicker", true, false)
	var picked_hero := "赵云" if old_hero != "赵云" else "关羽"
	if picker3 != null:
		var option: Button = null
		for node in picker3.find_children("*", "Button", true, false):
			if String((node as Button).get_meta("hero", "")) == picked_hero:
				option = node as Button
				break
		if option != null:
			option.pressed.emit()
			await process_frame
	_eq("选了内置头像后 Profile 更新", String(profile.get("avatar_hero")), picked_hero)
	_eq("选了内置头像后自定义开关关闭", bool(profile.get("avatar_custom")), false)
	var cfg := ConfigFile.new()
	var cfg_ok := cfg.load("user://profile.cfg") == OK
	_eq("头像存档文件写入成功", cfg_ok, true)
	if cfg_ok:
		_eq("存档里记下所选头像", String(cfg.get_value("profile", "avatar_hero", "")), picked_hero)
	profile.call("load_profile")
	_eq("重读存档后头像仍是所选武将", String(profile.get("avatar_hero")), picked_hero)

	## 改名：走个人档案的输入框 + 回车提交，检查落盘、状态提示与主页同步
	var save_status := menu.find_child("ProfileSaveStatus", true, false) as Label
	_eq("档案页有存档状态提示", save_status != null, true)
	var name_edit: LineEdit = null
	if save_status != null:
		for c in save_status.get_parent().get_children():
			if c is LineEdit:
				name_edit = c as LineEdit
				break
	_eq("档案页有称呼输入框", name_edit != null, true)
	if name_edit != null:
		name_edit.text = "山 "
		name_edit.caret_column = 2
		name_edit.grab_focus()
		var space := InputEventKey.new()
		space.keycode = KEY_SPACE
		space.unicode = 32
		space.pressed = true
		name_edit.get_viewport().push_input(space)
		await process_frame
		_eq("档案连续空格合并", name_edit.text, "山 ")
		name_edit.text = "一二三四五六七八九"
		var audio := root.get_node("Sfx")
		audio.call("stop_all")
		audio.set("_next", 0)
		name_edit.focus_exited.emit()
		_eq("档案昵称错误播 error", audio.get("_players")[0].stream, audio.get("_streams")["error"])
		_eq("个人档案失焦不保存超长昵称", profile.get("player_name"), old_name)
		_eq("失焦保留超长输入", name_edit.text, "一二三四五六七八九")
		var warning := save_status.get_node("NicknameError") as Label
		_eq("档案提示字号", warning.get_theme_font_size("font_size"), 14)
		_eq("档案提示常规字重", warning.get_theme_font("font") is FontVariation, false)
		_eq("档案提示左对齐", warning.horizontal_alignment, HORIZONTAL_ALIGNMENT_LEFT)
		var save_button := save_status.get_parent().get_child(save_status.get_index() - 1) as Button
		_eq("档案提示距保存按钮 16 像素", warning.global_position.x - save_button.get_global_rect().end.x, 16.0)
		_eq("档案显示超长提示", save_status.get_node("NicknameError").get("text"), "昵称长度超过限制")
		name_edit.text = "   "
		name_edit.text_submitted.emit(name_edit.text)
		_eq("档案拒绝空白", profile.get("player_name"), old_name)
		_eq("档案重复报错", save_status.get_node("NicknameError").get("text"), "昵称不能为空")
		name_edit.text = "山鸡测试"
		name_edit.text_submitted.emit(name_edit.text)
		await process_frame
	_eq("回车提交后档案名更新", String(profile.get("player_name")), "山鸡测试")
	var name_lbl := menu.find_child("BrandName", true, false) as Label
	_eq("改名后主页标题跟着变", name_lbl.text if name_lbl != null else "", "山鸡测试")
	_eq("改名后档案页还在", String(menu.get("_page_kind")), "profile")
	var status2 := menu.find_child("ProfileSaveStatus", true, false) as Label
	_eq("保存状态显示已保存", status2.text if status2 != null else "", "已保存")
	var cfg2 := ConfigFile.new()
	var cfg2_ok := cfg2.load("user://profile.cfg") == OK
	if cfg2_ok:
		_eq("存档里记下新名字", String(cfg2.get_value("profile", "player_name", "")), "山鸡测试")
	profile.call("load_profile")
	_eq("重读存档后名字仍是新名字", String(profile.get("player_name")), "山鸡测试")

	## 回放列表：档案页展示最近回放，点「观看回放」打开查看器。
	var replay_store := root.get_node_or_null("ReplayStore")
	var old_base := ""
	if replay_store != null:
		old_base = String(replay_store.get("base_dir"))
		replay_store.set("base_dir", "user://_replay_menu_test")
		replay_store.call("clear_all")
		replay_store.call("save_replay", {
			"mode": "identity", "mode_label": "身份局", "hero": "刘备",
			"player_name": "山鸡测试", "role": "反贼", "won": true, "turns": 1,
			"time": "2026-12-24 12:00:00", "viewer": "local_player",
			"states": [
				{"phase": 1, "turn_phase_name": "PLAY", "current_player_id": "",
					"seat_order": [], "players": [], "log_index": 1},
				{"phase": 3, "turn_phase_name": "PLAY", "current_player_id": "",
					"seat_order": [], "players": [], "log_index": 1},
			],
			"log": ["测试日志"],
		})
		menu.call("_open_profile_page")
		await process_frame
		var replay_list := menu.find_child("ReplayList", true, false)
		_eq("档案页显示回放列表", replay_list != null, true)
		var has_role := false
		if replay_list != null:
			for n in replay_list.find_children("*", "Label", true, false):
				if (n as Label).text.contains("身份 小黑子"):
					has_role = true
		_eq("回放列表显示该局身份", has_role, true)
		var watch: Button = null
		if replay_list != null:
			for n in replay_list.find_children("*", "Button", true, false):
				if (n as Button).text == "观看回放":
					watch = n as Button
					break
		_eq("档案页有观看回放按钮", watch != null, true)
		if watch != null:
			watch.pressed.emit()
			await process_frame
			var viewer := menu.find_child("ReplayViewer", true, false)
			_eq("观看回放打开查看器", viewer != null, true)
			if viewer != null:
				_eq("查看器从第 1 步开始", int(viewer.get("_step")), 0)
				var close_btn := viewer.find_child("ReplayClose", true, false) as Button
				_eq("查看器有关闭按钮", close_btn != null, true)
				if close_btn != null:
					close_btn.pressed.emit()
					await process_frame
					_eq("关闭后查看器销毁", menu.find_child("ReplayViewer", true, false), null)
		replay_store.call("clear_all")
		replay_store.set("base_dir", old_base)

	## 还原测试前的档案，避免污染测试存档。
	profile.set("player_name", old_name)
	profile.emit_signal("profile_changed")
	profile.set("nickname_set", old_set)
	profile.call("save_profile")
	if old_custom and not old_custom_bytes.is_empty():
		var old_img := Image.new()
		if old_img.load_png_from_buffer(old_custom_bytes) == OK:
			profile.call("set_avatar_image", old_img)
	else:
		profile.call("set_avatar_hero", old_hero)
	await process_frame
	menu.call("_close_page")
	await process_frame


## 真正走控件的点击路径（mouse_filter + _gui_input），不只发信号。
func _click_control(ctrl: Control) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = ctrl.size * 0.5
	ctrl.call("_gui_input", ev)


func _find_button_with_text(node: Node, text: String) -> Button:
	for n in node.find_children("*", "Button", true, false):
		if (n as Button).text == text:
			return n as Button
	return null


## 键盘快捷键：1 图鉴 / 2 山鸡往事 / 3 个人档案 / 4 设置 / ENTER 进入对战；ESC 返回。
func _check_keyboard_sfx(menu: Node) -> void:
	var sfx := root.get_node_or_null("Sfx")
	if sfx == null:
		_fails.append("Sfx autoload 没有起来，键盘音效没处测")
		return
	var keypress: Variant = (sfx.get("_streams") as Dictionary).get("keypress")
	menu.call("_close_page")
	var cases := [
		[KEY_ENTER, "mode_select"], [KEY_1, "codex"],
		[KEY_2, "history"], [KEY_3, "profile"],
	]
	for c in cases:
		var key := int(c[0])
		var kind := String(c[1])
		var got: Variant = _key_stream(sfx, menu, key)
		_eq("键盘快捷键打开 %s 页" % kind, String(menu.get("_page_kind")), kind)
		_eq("键盘打开 %s 页播 keypress" % kind, got, keypress)
		var back: Variant = _key_stream(sfx, menu, KEY_ESCAPE)
		if kind == "mode_select":
			## 模式选择页回大厅现在走真实手卷转场，等它卷完再看页面是否收起。
			await create_timer(1.40).timeout
			await process_frame
		_eq("ESC 从 %s 页返回大厅" % kind, String(menu.get("_page_kind")), "")
		_eq("ESC 关闭 %s 页播 keypress" % kind, back, keypress)
		_eq("ESC 返回后页面层收起", bool((menu.get("_page_layer") as Control).visible), false)
	_eq("按 4 打开设置播 keypress", _key_stream(sfx, menu, KEY_4), keypress)
	var hub := menu.get("_settings") as Node
	_eq("按 4 打开设置", hub != null, true)
	if hub != null:
		hub.call("close")
		await process_frame
	_eq("没绑定的按键不出声", _key_stream(sfx, menu, KEY_Z), null)
	menu.call("_close_page")
	await process_frame


## 直接喂一次按键，返回 Sfx 第一路播放器拿到的流；没出声返回 null。
func _key_stream(sfx: Node, menu: Node, keycode: int) -> Variant:
	sfx.call("stop_all")
	var players: Array = sfx.get("_players")
	for p in players:
		(p as Node).set("stream", null)
	sfx.set("_next", 0)
	var ev := InputEventKey.new()
	ev.keycode = keycode
	ev.physical_keycode = keycode
	ev.pressed = true
	menu.call("_unhandled_key_input", ev)
	return (players[0] as Node).get("stream")


## 设置里不再有牌意一览页签。
func _check_settings(menu: Node) -> void:
	var btn := menu.find_child("MenuSettingsButton", true, false) as Button
	if btn == null:
		_fails.append("缺少左列设置入口")
		return
	btn.mouse_entered.emit()
	await create_timer(0.25).timeout
	var icon := menu.find_child("HomeMenuPreviewIcon", true, false) as LobbyIcon
	_eq("悬停设置显示齿轮", icon != null and icon.is_visible_in_tree() and icon.kind == "settings", true)
	btn.pressed.emit()
	_eq("打开设置后收起预览", icon != null and not icon.is_visible_in_tree(), true)
	await process_frame
	var hub := menu.get("_settings") as Node
	if hub == null:
		_fails.append("设置面板没打开")
		return
	var codex := hub.find_child("CardCodex", true, false)
	_eq("设置里不再嵌牌意一览", codex, null)
	var settings := root.get_node("Settings")
	var tabs: Array = hub.get("_tabs")
	_eq("设置分栏为四个页签", tabs.size(), 4)
	var expected_tabs := ["外观与牌面", "对局", "声音", "数据与回放"]
	for i in mini(tabs.size(), expected_tabs.size()):
		_eq("设置第 %d 个页签是%s" % [i + 1, expected_tabs[i]],
				String((tabs[i] as Button).get_meta("tab_title", "")), expected_tabs[i])
	_eq("设置默认落在外观与牌面页", int(hub.call("current_tab")), 0)
	var appearance_page := hub.find_child("SettingsPage_appearance", true, false) as Control
	var gameplay_page := hub.find_child("SettingsPage_gameplay", true, false) as Control
	var audio_page := hub.find_child("SettingsPage_audio", true, false) as Control
	var data_page := hub.find_child("SettingsPage_data", true, false) as Control
	_eq("外观页默认显示", appearance_page != null and appearance_page.visible, true)
	_eq("对局页默认隐藏", gameplay_page != null and not gameplay_page.visible, true)
	_eq("设置含一个实时预览桌面", hub.find_children("*", "TableSurface", true, false).size(), 1)
	_eq("设置含三张实时预览样牌", hub.find_children("*", "CardView", true, false).size(), 3)
	## 外观页：换桌面 / 换牌面仍然写入设置，测试后恢复原值。
	var old_table: String = String(settings.get("table_skin"))
	var old_card: String = String(settings.get("card_skin"))
	var table_btn: Button = null
	var card_btn: Button = null
	for node in hub.find_children("*", "Button", true, false) as Array:
		var b := node as Button
		if b.name == "SettingsSkin_table_track":
			table_btn = b
		elif b.name == "SettingsSkin_card_celadon":
			card_btn = b
	_eq("外观页有桌面皮肤按钮", table_btn != null, true)
	_eq("外观页有牌面皮肤按钮", card_btn != null, true)
	if table_btn != null:
		table_btn.pressed.emit()
	_eq("点桌面皮肤写入设置", String(settings.get("table_skin")), "track")
	if card_btn != null:
		card_btn.pressed.emit()
	_eq("点牌面皮肤写入设置", String(settings.get("card_skin")), "celadon")
	settings.call("set_table_skin", old_table)
	settings.call("set_card_skin", old_card)
	## 切到「对局」页签：只显示对局页，新手提示与隐藏日志都在这里。
	if tabs.size() == 4:
		(tabs[1] as Button).pressed.emit()
		await process_frame
	_eq("点对局页签后切换到对局页", int(hub.call("current_tab")), 1)
	_eq("对局页签显示对局页", gameplay_page != null and gameplay_page.visible, true)
	_eq("切到对局页后外观页隐藏", appearance_page != null and not appearance_page.visible, true)
	## 新增：新手提示、隐藏日志、回放保留局数
	var novice_check: CheckBox = null
	var hide_check: CheckBox = null
	for node in hub.find_children("*", "CheckBox", true, false) as Array:
		var cb := node as CheckBox
		if cb.text == "新手提示":
			novice_check = cb
		elif cb.text == "隐藏日志":
			hide_check = cb
	_eq("设置有新手提示开关", novice_check != null, true)
	_eq("设置有隐藏日志开关", hide_check != null, true)
	var old_novice: bool = bool(settings.get("novice_mode"))
	var old_hide: bool = bool(settings.get("hide_log"))
	var old_keep: int = int(settings.get("replay_keep"))
	if novice_check != null:
		novice_check.button_pressed = not old_novice
	_eq("新手提示开关写入设置", bool(settings.get("novice_mode")), not old_novice)
	if hide_check != null:
		hide_check.button_pressed = not old_hide
	_eq("隐藏日志开关写入设置", bool(settings.get("hide_log")), not old_hide)
	## 切到「数据与回放」页签：回放保留按钮在这里。
	if tabs.size() == 4:
		(tabs[3] as Button).pressed.emit()
		await process_frame
	_eq("点数据页签后切换到数据与回放页", int(hub.call("current_tab")), 3)
	_eq("数据页签显示回放设置", data_page != null and data_page.visible, true)
	var keep3: Button = null
	for node in hub.find_children("*", "Button", true, false) as Array:
		if (node as Button).text == "3 局":
			keep3 = node as Button
			break
	_eq("设置里有回放保留 3 局按钮", keep3 != null, true)
	if keep3 != null:
		keep3.pressed.emit()
	_eq("回放保留局数写入设置", int(settings.get("replay_keep")), 3)
	settings.call("set_novice_mode", old_novice)
	settings.call("set_hide_log", old_hide)
	settings.call("set_replay_keep", old_keep)
	## 切到「声音」页签：声音页显示。
	if tabs.size() == 4:
		(tabs[2] as Button).pressed.emit()
		await process_frame
	_eq("点声音页签后切换到声音页", int(hub.call("current_tab")), 2)
	_eq("声音页签显示声音页", audio_page != null and audio_page.visible, true)
	hub.call("close")
	await process_frame


## 双模式入口：开始游戏 → 纸上谈兵 / 山鸡往事·残卷两张卡并列 → 各自进入对应模式 → 返回模式选择。
func _check_grand_modes(menu: Node) -> void:
	await process_frame
	_eq("默认大模式是纸上谈兵", String(menu.get("_grand_mode")), "paper")
	_eq("顶部模式切换已移除", menu.find_child("ModeSwitch", true, false) == null, true)
	_eq("主页默认显示纸上谈兵", String(menu.get("_page_kind")), "")
	_eq("旧隐藏残卷热区已移除", menu.find_child("HistoryPortalHot", true, false), null)
	_eq("旧残卷选项已移除", menu.find_child("RoguePortalOption", true, false), null)
	_eq("旧残卷预览已移除", menu.find_child("RoguePortalPreview", true, false), null)
	_eq("旧残卷入口函数已移除", menu.has_method("_open_history_portal"), false)
	_eq("主页退出按钮仍保留在主页", menu.find_child("MenuQuit", true, false) != null, true)
	var enter_btn := menu.find_child("EnterBattleButton", true, false) as Button
	_eq("大厅有开始游戏按钮", enter_btn != null and enter_btn.text.contains("开始游戏"), true)
	if enter_btn != null:
		enter_btn.pressed.emit()
	await process_frame
	await process_frame
	_eq("开始游戏后进入模式选择页", String(menu.get("_page_kind")), "mode_select")
	_eq("模式选择页隐藏主页", (menu.get("_home") as Control).visible, false)
	var mode_page := menu.get("_page") as Control
	_eq("模式选择页有引导语", mode_page != null and mode_page.find_child("ModeSelectHint", true, false) != null, true)
	var mode_labels: Array = []
	if mode_page != null:
		for n in mode_page.find_children("*", "Label", true, false):
			mode_labels.append((n as Label).text)
	_eq("模式选择页并列纸上谈兵标题", mode_labels.has("纸上谈兵"), true)
	_eq("模式选择页并列残卷标题", mode_labels.has("山鸡往事 · 残卷"), true)
	_eq("纸上谈兵卡片有进入按钮文案", mode_labels.has("进入纸上谈兵  ›"), true)
	_eq("残卷卡片有进入按钮文案", mode_labels.has("进入残卷  ›"), true)
	var paper_card := mode_page.find_child("ModeCardPaper", true, false) as Button if mode_page != null else null
	var rogue_card := mode_page.find_child("ModeCardRogue", true, false) as Button if mode_page != null else null
	var paper_panel := mode_page.find_child("ModeCardPaperPanel", true, false) as Control if mode_page != null else null
	var rogue_panel := mode_page.find_child("ModeCardRoguePanel", true, false) as Control if mode_page != null else null
	_eq("模式选择页有纸上谈兵卡片", paper_card != null and paper_panel != null, true)
	_eq("模式选择页有残卷卡片", rogue_card != null and rogue_panel != null, true)
	_eq("两张模式卡并排且等高", paper_panel != null and rogue_panel != null
			and is_equal_approx(paper_panel.position.y, rogue_panel.position.y)
			and is_equal_approx(paper_panel.size.y, rogue_panel.size.y)
			and paper_panel.position.x < rogue_panel.position.x, true)
	_eq("两张模式卡等宽铺满", paper_panel != null and rogue_panel != null
			and is_equal_approx(paper_panel.size.x, rogue_panel.size.x) and paper_panel.size.x > 400.0, true)
	var paper_portrait := mode_page.find_child("PaperModePortrait", true, false) as TextureRect if mode_page != null else null
	var rogue_portrait := mode_page.find_child("RogueModePortrait", true, false) as TextureRect if mode_page != null else null
	_eq("纸上谈兵立绘已接入模式卡", paper_portrait != null and paper_portrait.texture != null
			and paper_portrait.is_visible_in_tree()
			and paper_portrait.texture.resource_path == "res://assets/ui/paper_mode_portrait.webp", true)
	_eq("残卷卡使用原卷轴立绘", rogue_portrait != null and rogue_portrait.texture != null
			and rogue_portrait.is_visible_in_tree()
			and rogue_portrait.texture.resource_path == "res://assets/ui/rogue_portal_card.jpg", true)
	_eq("两张模式卡立绘显示尺寸一致", paper_portrait != null and rogue_portrait != null
			and paper_portrait.size.x > 200.0 and paper_portrait.size.y > 300.0
			and is_equal_approx(paper_portrait.size.x, rogue_portrait.size.x)
			and is_equal_approx(paper_portrait.size.y, rogue_portrait.size.y), true)
	# 纸上谈兵卡 → 原单机/联机页 → 返回模式选择。
	if paper_card != null:
		paper_card.pressed.emit()
	await process_frame
	await process_frame
	_eq("点击纸上谈兵出现墨卷转场遮罩", menu.find_child("PaperScrollTransition", true, false) != null, true)
	_eq("墨卷转场已开始铺开单机/联机页", String(menu.get("_page_kind")), "platform")
	var scroll_overlay := menu.find_child("PaperScrollTransition", true, false)
	var scroll_reveal := menu.find_child("ScrollReveal", true, false) as ColorRect
	var scroll_mat := scroll_reveal.material as ShaderMaterial if scroll_reveal != null else null
	var scroll_art_tex: Texture2D = scroll_mat.get_shader_parameter("scroll_art") if scroll_mat != null else null
	_eq("墨卷转场使用真实手卷贴图", scroll_mat != null and scroll_art_tex != null
			and scroll_art_tex.resource_path == "res://assets/ui/scroll_handscroll.webp", true)
	_eq("墨卷卷面为横向 16:9 手卷", scroll_art_tex != null
			and scroll_art_tex.get_width() == 1536 and scroll_art_tex.get_height() == 860, true)
	_eq("墨卷卷面起手铺在两侧、中间露出旧页快照", scroll_overlay != null and scroll_mat != null
			and float(scroll_overlay.call("get_left")) < 5.0
			and float(scroll_overlay.call("get_right")) > 1275.0
			and float(scroll_mat.get_shader_parameter("show_snapshot")) > 0.5, true)
	# 手动拨到关键帧：先验证「卷进去 → 两轴合拢」，再验证「卷出去 → 向两翼打开」。
	scroll_overlay.call("set_t", 0.20)
	_eq("墨卷卷进去中段：两轴相向而行且仍盖着旧页", scroll_overlay != null
			and float(scroll_overlay.call("get_left")) > 5.0
			and float(scroll_overlay.call("get_right")) < 1275.0
			and float(scroll_overlay.call("get_left")) < float(scroll_overlay.call("get_right"))
			and float(scroll_mat.get_shader_parameter("show_snapshot")) > 0.5, true)
	scroll_overlay.call("set_t", 0.39)
	_eq("墨卷卷进去结束：两轴在点击处合拢成卷", scroll_overlay != null
			and absf(float(scroll_overlay.call("get_left")) - float(scroll_overlay.call("get_right"))) < 0.01
			and float(scroll_overlay.call("get_left")) > 100.0
			and float(scroll_mat.get_shader_parameter("show_snapshot")) < 0.5, true)
	scroll_overlay.call("set_t", 0.72)
	_eq("墨卷卷出去：两轴向两翼打开露出新页", scroll_overlay != null
			and float(scroll_overlay.call("get_left")) < float(scroll_overlay.call("get_right"))
			and float(scroll_overlay.call("get_right")) > 600.0
			and float(scroll_mat.get_shader_parameter("show_snapshot")) < 0.5, true)
	await create_timer(1.40).timeout
	_eq("点击纸上谈兵进入单机/联机选择", String(menu.get("_page_kind")), "platform")
	_eq("墨卷转场结束后遮罩清空", menu.find_child("PaperScrollTransition", true, false) == null, true)
	_eq("墨卷转场结束后不再锁定交互", bool(menu.get("_mode_transition_active")), false)
	var platform_page := menu.get("_page") as Control
	var plat_titles: Array = []
	if platform_page != null:
		for n in platform_page.find_children("*", "Label", true, false):
			plat_titles.append((n as Label).text)
	_eq("单机/联机选择页有单机入口", plat_titles.has("单机对战"), true)
	_eq("单机/联机选择页有联机入口", plat_titles.has("联机对战"), true)
	var platform_back := platform_page.find_child("PageBack", true, false) as Button if platform_page != null else null
	_eq("单机/联机页返回按钮指向选择模式", platform_back != null and platform_back.text.contains("选择模式"), true)
	var solo_entry := platform_page.find_child("PlatformCardSolo", true, false) as Button if platform_page != null else null
	var online_entry := platform_page.find_child("PlatformCardOnline", true, false) as Button if platform_page != null else null
	_eq("单机/联机选择页有单机大卡按钮", solo_entry != null, true)
	_eq("单机/联机选择页有联机大卡按钮", online_entry != null, true)
	var solo_entry_art := platform_page.find_child("PlatformCardSoloArt", true, false) as TextureRect if platform_page != null else null
	var online_entry_art := platform_page.find_child("PlatformCardOnlineArt", true, false) as TextureRect if platform_page != null else null
	_eq("单机大卡使用套一单机专属图", solo_entry_art != null and solo_entry_art.texture != null
			and solo_entry_art.is_visible_in_tree()
			and solo_entry_art.texture.resource_path == "res://assets/ui/set1_single.webp", true)
	_eq("联机大卡使用套一联机专属图", online_entry_art != null and online_entry_art.texture != null
			and online_entry_art.is_visible_in_tree()
			and online_entry_art.texture.resource_path == "res://assets/ui/set1_online.webp", true)
	# 单机大卡 → 翻牌入局（旧页定格 → 大卡翻面预览目标页 → 展开）→ 新单机备战页 → 返回单机/联机选择页。
	if solo_entry != null:
		solo_entry.pressed.emit()
	await process_frame
	await process_frame
	_eq("点击单机大卡出现翻牌入局转场", menu.find_child("ModeTransitionBlocker", true, false) != null
			and menu.get_tree().root.find_child("CardFlipTransition", true, false) != null, true)
	_eq("翻牌入局期间单机备战页已就绪", String(menu.get("_page_kind")), "single")
	_eq("翻牌入局期间锁定交互", bool(menu.get("_mode_transition_active")), true)
	await create_timer(1.0).timeout
	await process_frame
	await process_frame
	_eq("单机翻牌结束后转场遮罩清空", menu.get_tree().root.find_child("CardFlipTransition", true, false) == null, true)
	_eq("单机翻牌结束后不再锁定交互", bool(menu.get("_mode_transition_active")), false)
	var single_page := menu.get("_page") as Control
	var single_grid := single_page.find_child("SingleModeGrid", true, false) as GridContainer if single_page != null else null
	_eq("单机备战页有四张小模式卡并排成 2 列", single_grid != null and single_grid.columns == 2
			and single_grid.get_child_count() == 4, true)
	var interval := single_page.find_child("BotIntervalInput", true, false) as LineEdit
	var slider := single_page.find_child("BotIntervalSlider", true, false) as HSlider
	var cfg := root.get_node("/root/Settings")
	var previous := float(cfg.get("bot_step_seconds"))
	_eq("操作间隔光标闪动", interval.caret_blink, true)
	interval.grab_focus()
	interval.text = "1.26"
	var outside := InputEventMouseButton.new()
	outside.button_index = MOUSE_BUTTON_LEFT
	outside.position = Vector2(5, 5)
	outside.pressed = true
	interval.get_viewport().push_input(outside, true)
	outside.pressed = false
	interval.get_viewport().push_input(outside, true)
	_eq("点击空白处释放焦点", interval.has_focus(), false)
	_eq("点击空白处确认间隔", interval.text, "1.3")
	_eq("失焦后保存间隔", is_equal_approx(float(cfg.get("bot_step_seconds")), 1.3), true)
	for pair in [["4.1", "3.0"], ["-1", "0.1"], ["1.26", "1.3"], ["0.15", "0.2"]]:
		interval.text = pair[0]
		interval.text_submitted.emit(interval.text)
		_eq("输入间隔 " + pair[0], interval.text, pair[1])
		_eq("滑条同步", is_equal_approx(slider.value, float(pair[1])), true)
	interval.text = "1秒"
	menu.call("_on_start_single_player")
	_eq("非法间隔不启动", is_instance_valid(menu.get("_draft")), false)
	_eq("错误提示", menu.get("_bot_interval_error").text, "输入违规")
	var interval_error := menu.get("_bot_interval_error") as Label
	_eq("间隔提示使用常规字体", interval_error.get_theme_font("font") == interval.get_theme_font("font"), true)
	_eq("间隔提示字号", interval_error.get_theme_font_size("font_size"), 14)
	slider.value = 1.7
	_eq("滑条刷新秒数", interval.text, "1.7")
	cfg.call("load_settings")
	_eq("操作间隔保存", is_equal_approx(float(cfg.get("bot_step_seconds")), 1.7), true)
	slider.value = previous
	var single_art := single_page.find_child("SingleDetailArt", true, false) as TextureRect if single_page != null else null
	_eq("单机备战页右侧详情有纸上谈兵立绘", single_art != null and single_art.texture != null
			and single_art.texture.resource_path == "res://assets/ui/paper_mode_portrait.webp", true)
	var single_title := single_page.find_child("SingleModeTitle", true, false) as Label if single_page != null else null
	_eq("单机备战页默认展示身份局详情", single_title != null and single_title.text == "身份局"
			and menu.get("_single_detail_duration") is Label
			and (menu.get("_single_detail_duration") as Label).text == "约 8-15 分钟", true)
	_eq("单机备战页详情有当前设置摘要", menu.get("_single_detail_setting") is Label
			and (menu.get("_single_detail_setting") as Label).text.begins_with("4 个机器人")
			and (menu.get("_single_detail_setting") as Label).text.contains("普通难度"), true)
	var brawl_card := single_page.find_child("ModeBox_brawl", true, false) as Button if single_page != null else null
	if brawl_card != null:
		brawl_card.pressed.emit()
	await process_frame
	_eq("点击大乱斗卡后右侧详情切换", String(menu.get("_mode")) == "brawl"
			and single_title != null and single_title.text == "大乱斗", true)
	_eq("切换大乱斗后预计时长更新", menu.get("_single_detail_duration") is Label
			and (menu.get("_single_detail_duration") as Label).text == "约 4-10 分钟", true)
	var identity_card := single_page.find_child("ModeBox_identity", true, false) as Button if single_page != null else null
	if identity_card != null:
		identity_card.pressed.emit()
	await process_frame
	_eq("单机备战页切回身份局", String(menu.get("_mode")), "identity")
	var single_back := single_page.find_child("PageBack", true, false) as Button if single_page != null else null
	_eq("单机备战页返回按钮指向选择对战方式", single_back != null and single_back.text.contains("选择对战方式"), true)
	if single_back != null:
		single_back.pressed.emit()
	await process_frame
	await process_frame
	_eq("单机备战页返回出现手卷转场", menu.find_child("PaperScrollTransition", true, false) != null, true)
	_check_scroll_origin_center(menu, "单机备战页返回手卷默认向画面正中合拢")
	_eq("单机备战页返回已切回单机/联机选择页", String(menu.get("_page_kind")), "platform")
	await create_timer(1.40).timeout
	_eq("单机备战页返回后手卷遮罩清空", menu.find_child("PaperScrollTransition", true, false) == null, true)
	_eq("单机备战页返回单机/联机选择页", String(menu.get("_page_kind")), "platform")
	platform_page = menu.get("_page") as Control
	# 联机大卡 → 翻牌入局 → 联机大厅（独立场景）→ 关闭大厅回到入口页。
	online_entry = platform_page.find_child("PlatformCardOnline", true, false) as Button if platform_page != null else null
	if online_entry != null:
		online_entry.pressed.emit()
	await process_frame
	await process_frame
	_eq("点击联机大卡出现翻牌入局转场", menu.get_tree().root.find_child("CardFlipTransition", true, false) != null, true)
	_eq("联机翻牌期间已创建联机大厅", menu.get("_lobby") != null, true)
	_eq("联机翻牌期间入口页暂时隐藏", (menu as Control).visible, false)
	await create_timer(1.0).timeout
	await process_frame
	await process_frame
	_eq("联机翻牌结束后转场遮罩清空", menu.get_tree().root.find_child("CardFlipTransition", true, false) == null, true)
	_eq("联机翻牌结束后不再锁定交互", bool(menu.get("_mode_transition_active")), false)
	var test_lobby = menu.get("_lobby")
	_eq("联机翻牌结束后停留在联机大厅", test_lobby != null and is_instance_valid(test_lobby), true)
	if test_lobby != null and is_instance_valid(test_lobby):
		_eq("联机大厅退出时主菜单接手手卷转场", bool(menu.call("_on_online_lobby_back_with_snapshot", null)), true)
		test_lobby.queue_free()
	await process_frame
	await process_frame
	_eq("关闭联机大厅后出现手卷转场", menu.find_child("PaperScrollTransition", true, false) != null, true)
	_check_scroll_origin_center(menu, "联机大厅退出时手卷默认向画面正中合拢")
	_eq("关闭联机大厅后回到单机/联机入口页", String(menu.get("_page_kind")) == "platform"
			and (menu as Control).visible, true)
	await create_timer(1.40).timeout
	_eq("联机大厅退出转场结束后手卷遮罩清空", menu.find_child("PaperScrollTransition", true, false) == null, true)
	platform_page = menu.get("_page") as Control
	platform_back = platform_page.find_child("PageBack", true, false) as Button if platform_page != null else null
	if platform_back != null:
		platform_back.pressed.emit()
	await process_frame
	await process_frame
	_eq("单机/联机页返回出现手卷转场", menu.find_child("PaperScrollTransition", true, false) != null, true)
	_check_scroll_origin_center(menu, "单机/联机页返回手卷默认向画面正中合拢")
	_eq("单机/联机页返回模式选择", String(menu.get("_page_kind")), "mode_select")
	await create_timer(1.40).timeout
	_eq("单机/联机页返回后手卷遮罩清空", menu.find_child("PaperScrollTransition", true, false) == null, true)
	_eq("返回后主页仍隐藏", (menu.get("_home") as Control).visible, false)
	mode_page = menu.get("_page") as Control
	rogue_card = mode_page.find_child("ModeCardRogue", true, false) as Button if mode_page != null else null
	if rogue_card != null:
		rogue_card.pressed.emit()
	await create_timer(1.25).timeout
	_eq("点击残卷卡片进入残卷模式", String(menu.get("_grand_mode")), "grand_2")
	_eq("点击残卷卡片进入残卷主页", String(menu.get("_page_kind")), "roguelike_lobby")
	_eq("过渡结束后遮罩清空", menu.find_child("ModeRippleOverlay", true, false) == null, true)
	var lobby_page0 := menu.get("_page") as Control
	var lobby0 := lobby_page0.find_child("RoguelikeLobby", true, false) if lobby_page0 != null else null
	_eq("肉鸽大厅已挂出 RoguelikeLobby",
			lobby0 != null, true)
	_eq("肉鸽大厅使用新生成背景", lobby_page0 != null and lobby_page0.find_child("RogueLobbyBg", true, false) != null, true)
	_eq("残卷大厅已删除退出游戏按钮", lobby_page0 != null and lobby_page0.find_child("RogueLobbyQuit", true, false) == null, true)
	_eq("残卷大厅已移除退出信号", lobby0 != null and not lobby0.has_signal("quit_requested"), true)
	var lobby_has_quit_label := false
	if lobby0 != null:
		for n in lobby0.find_children("*", "Button", true, false):
			if (n as Button).text == "退出游戏":
				lobby_has_quit_label = true
	_eq("残卷大厅菜单不再有退出游戏文字", lobby_has_quit_label, false)
	var return_btn := lobby_page0.find_child("RogueLobbyReturnPaper", true, false) as Button if lobby_page0 != null else null
	_eq("肉鸽大厅有返回选择模式按钮", return_btn != null and return_btn.text == "‹ 返回选择模式", true)
	if return_btn != null:
		return_btn.pressed.emit()
	await create_timer(1.25).timeout
	_eq("残卷大厅返回纸上谈兵大模式", String(menu.get("_grand_mode")), "paper")
	_eq("残卷大厅返回模式选择页", String(menu.get("_page_kind")), "mode_select")
	_eq("返回后主页仍隐藏", (menu.get("_home") as Control).visible, false)
	_eq("返回后页面层仍可见", (menu.get("_page_layer") as Control).visible, true)
	mode_page = menu.get("_page") as Control
	_eq("返回后两张模式卡仍在", mode_page != null
			and mode_page.find_child("ModeCardPaper", true, false) != null
			and mode_page.find_child("ModeCardRogue", true, false) != null, true)
	_eq("返回后过渡遮罩清空", menu.find_child("ModeRippleOverlay", true, false) == null, true)
	menu.call("_on_page_back")
	await process_frame
	await process_frame
	_eq("模式选择页返回也走手卷转场", menu.find_child("PaperScrollTransition", true, false) != null, true)
	_check_scroll_origin_center(menu, "模式选择页返回手卷默认向画面正中合拢")
	_eq("模式选择页返回大厅", String(menu.get("_page_kind")), "")
	_eq("返回大厅后主页可见", (menu.get("_home") as Control).visible, true)
	await create_timer(1.40).timeout
	_eq("模式选择页返回后手卷遮罩清空", menu.find_child("PaperScrollTransition", true, false) == null, true)
	_eq("模式选择页返回后不再锁定交互", bool(menu.get("_mode_transition_active")), false)
	menu.call("_open_roguelike_lobby_page")
	await process_frame
	var rl_store = RL_STORE.new()
	rl_store.base_path = "user://roguelike_test_menu_store.json"
	rl_store.fallback_path = "user://roguelike_test_menu_store_fallback.json"
	rl_store.clear()
	var rng_menu := RandomNumberGenerator.new()
	rng_menu.seed = 4242
	var seed_a: Array = rl_store.add_items([RL_DATA.make_item("weapon", 1, rng_menu, "triangle")])
	var seed_c: Array = rl_store.add_items([RL_DATA.make_item("weapon", 4, rng_menu, "triangle")])
	var seed_d: Array = rl_store.add_items([RL_DATA.make_item("weapon", 4, rng_menu, "triangle")])
	var weapon_a_uid := String((seed_a[0] as Dictionary).get("uid", ""))
	var weapon_c_uid := String((seed_c[-1] as Dictionary).get("uid", ""))
	var weapon_d_uid := String((seed_d[-1] as Dictionary).get("uid", ""))
	rl_store.add_relic_shards(50)
	var brk_seed: Dictionary = rl_store.upgrade_break_stat("triangle", "def")
	_eq("测试预置：破局者先升到 2 级（秘法上限 3）", bool(brk_seed.get("ok", false)), true)
	menu.set("_rl_store_ref", rl_store)
	var lobby_page := menu.get("_page") as Control
	_eq("肉鸽大厅已挂出 RoguelikeLobby",
			lobby_page != null and lobby_page.find_child("RoguelikeLobby", true, false) != null, true)
	var skills_entry := lobby_page.find_child("RogueMenu_skills", true, false) as Button if lobby_page != null else null
	_eq("肉鸽大厅有技能预设入口", skills_entry != null, true)
	if skills_entry != null:
		skills_entry.pressed.emit()
	_eq("大厅进入技能预设页", String(menu.get("_page_kind")), "rl_skills")
	var skills_page := menu.get("_page") as Control
	_eq("技能预设页有职业页签", skills_page != null and skills_page.find_child("RlSkillsClass_triangle", true, false) != null, true)
	_eq("技能预设页是三栏卡牌布局", skills_page != null
			and skills_page.find_child("RlSkillsLibraryPanel", true, false) != null
			and skills_page.find_child("RlSkillsPresetsPanel", true, false) != null
			and skills_page.find_child("RlSkillsDetailPanel", true, false) != null, true)
	var presets_box := skills_page.find_child("RlSkillsPresets", true, false) if skills_page != null else null
	_eq("技能预设页有三套预设", presets_box != null and presets_box.get_child_count() == 3, true)
	_eq("技能预设页有卡牌详情预览", skills_page != null and skills_page.find_child("RlSkillDetailCard", true, false) != null, true)
	_eq("技能预设页不再有全部页签", skills_page != null and skills_page.find_child("RlSkillsTab_all", true, false) == null, true)
	_eq("技能预设页有战技与秘法页签", skills_page != null
			and skills_page.find_child("RlSkillsTab_skill", true, false) != null
			and skills_page.find_child("RlSkillsTab_passive", true, false) != null, true)
	_eq("技能预设默认是浏览模式", bool(menu.get("_rl_skills_editing")), false)
	var lib_panel := skills_page.find_child("RlSkillsLibraryPanel", true, false) as Control if skills_page != null else null
	_eq("浏览模式隐藏左侧技能库", lib_panel != null and lib_panel.visible, false)
	_eq("预设行显示秘法锁定槽（Lv.1 上限 2）", skills_page != null
			and skills_page.find_child("RlLockedSkillSlot", true, false) != null, true)
	var edit_btn := skills_page.find_child("RlSkillsEdit", true, false) as Button if skills_page != null else null
	_eq("技能预设页有编辑预设按钮", edit_btn != null, true)
	if edit_btn != null:
		edit_btn.pressed.emit()
	_eq("点编辑进入编辑模式", bool(menu.get("_rl_skills_editing")), true)
	_eq("编辑模式显示技能库", lib_panel != null and lib_panel.visible, true)
	var passive_tab := skills_page.find_child("RlSkillsTab_passive", true, false) as Button if skills_page != null else null
	if passive_tab != null:
		passive_tab.pressed.emit()
	_eq("切到秘法页签显示秘法选项", skills_page != null
			and skills_page.find_child("RlPassiveOption_tough", true, false) != null
			and skills_page.find_child("RlSkillOption_bladestorm", true, false) == null, true)
	var passive_opt := skills_page.find_child("RlPassiveOption_tough", true, false) as Button if skills_page != null else null
	if passive_opt != null:
		passive_opt.pressed.emit()
	_eq("点技能卡后在右侧显示详情", skills_page != null
			and (skills_page.find_child("RlSkillDetailTitle", true, false) as Label).text.find("坚韧") >= 0, true)
	var equip_toggle := skills_page.find_child("RlSkillEquipToggle", true, false) as Button if skills_page != null else null
	_eq("编辑模式显示装入/卸下按钮", equip_toggle != null and equip_toggle.visible, true)
	if equip_toggle != null:
		equip_toggle.pressed.emit()
	var name_edit := skills_page.find_child("RlSkillsPresetName", true, false) as LineEdit if skills_page != null else null
	_eq("编辑模式有预设名称输入框", name_edit != null and name_edit.editable, true)
	if name_edit != null:
		name_edit.text = "战士方案"
		name_edit.text_changed.emit("战士方案")
	var preset2_btn := skills_page.find_child("RlPresetSetActive_1", true, false) as Button if skills_page != null else null
	_eq("预设行有设为出战按钮", preset2_btn != null, true)
	if preset2_btn != null:
		preset2_btn.pressed.emit()
	var save_btn := skills_page.find_child("RlSkillsSave", true, false) as Button if skills_page != null else null
	_eq("编辑模式显示保存按钮", save_btn != null and save_btn.visible, true)
	if save_btn != null:
		save_btn.pressed.emit()
	var saved_presets: Dictionary = rl_store.load_skill_presets()
	_eq("技能预设写进仓库存档", saved_presets.has("triangle"), true)
	var tri_preset: Dictionary = saved_presets.get("triangle", {})
	_eq("技能预设存档有三套预设", (tri_preset.get("slots", []) as Array).size() == 3, true)
	_eq("技能预设可设为出战", int(tri_preset.get("active_slot", -1)) == 1, true)
	var tri_slots: Array = tri_preset.get("slots", [])
	_eq("预设可改名并持久化", String((tri_slots[0] as Dictionary).get("name", "")) == "战士方案", true)
	_eq("点装入按钮能把技能装进预设", ((tri_slots[0] as Dictionary).get("passives", []) as Array).has("tough"), true)
	menu.call("_open_roguelike_lobby_page")
	var lobby_page2 := menu.get("_page") as Control
	var stash_entry := lobby_page2.find_child("RogueMenu_stash", true, false) as Button if lobby_page2 != null else null
	if stash_entry != null:
		stash_entry.pressed.emit()
	_eq("大厅进入仓库页", String(menu.get("_page_kind")), "rl_stash")
	var stash_page := menu.get("_page") as Control
	_eq("仓库页有职业页签", stash_page != null and stash_page.find_child("StashClass_triangle", true, false) != null, true)
	_eq("仓库页有槽位替换按钮", stash_page != null and stash_page.find_child("StashPick_triangle_weapon", true, false) != null, true)
	var stash_pick_btn := stash_page.find_child("StashPick_triangle_weapon", true, false) as Button if stash_page != null else null
	var stash_item_uid := ""
	var stash_items: Array = rl_store.load_items()
	if not stash_items.is_empty() and stash_items[0] is Dictionary:
		stash_item_uid = String((stash_items[0] as Dictionary).get("uid", ""))
	if stash_pick_btn != null:
		stash_pick_btn.pressed.emit()
	var stash_pick_page := menu.get("_page") as Control
	var take_btn := stash_pick_page.find_child("RlPickerTake_" + stash_item_uid, true, false) as Button if stash_pick_page != null else null
	_eq("装备选择器列出可出阵装备并带出阵按钮", take_btn != null, true)
	if take_btn != null:
		take_btn.pressed.emit()
	var loadout_after_pick: Dictionary = rl_store.load_loadout()
	var tri_after_pick: Dictionary = loadout_after_pick.get("triangle", {}) if loadout_after_pick.get("triangle", {}) is Dictionary else {}
	_eq("点击出阵后装备写入对应槽位", String(tri_after_pick.get("weapon", "")), stash_item_uid)
	menu.call("_open_roguelike_lobby_page")
	var lobby_page3 := menu.get("_page") as Control
	var upgrade_entry := lobby_page3.find_child("RogueMenu_upgrade", true, false) as Button if lobby_page3 != null else null
	if upgrade_entry != null:
		upgrade_entry.pressed.emit()
	_eq("大厅进入强化页", String(menu.get("_page_kind")), "rl_upgrade")
	var upgrade_page := menu.get("_page") as Control
	_eq("强化页合并为五槽装备展示", upgrade_page != null
			and upgrade_page.find_child("RlUpgradeSlots", true, false) != null
			and upgrade_page.find_child("UpgradeLoadout", true, false) != null, true)
	_eq("强化页不再有单独装备轮播", upgrade_page != null
			and upgrade_page.find_child("RlUpgradeCarousel", true, false) == null
			and upgrade_page.find_child("RlUpgradeEnter", true, false) == null, true)
	var slot_cards := upgrade_page.find_children("RlUpgradeCard_*", "Button", true, false) if upgrade_page != null else []
	_eq("强化页展示五个装备槽卡牌", slot_cards.size(), 5)
	var weapon_card := upgrade_page.find_child("RlUpgradeCard_weapon", true, false) as Button if upgrade_page != null else null
	var weapon_lv_lbl := upgrade_page.find_child("RlUpgradeSlotLevel_weapon", true, false) as Label if upgrade_page != null else null
	_eq("已装备槽位显示装备牌与强化等级", weapon_card != null and weapon_lv_lbl != null and weapon_lv_lbl.text == "+0", true)
	_eq("槽位展示页未进入详情时不显示强化按钮", upgrade_page.find_child("UpgradeEnhance", true, false) == null, true)
	var armor_card := upgrade_page.find_child("RlUpgradeCard_armor", true, false) as Button if upgrade_page != null else null
	var armor_lv_lbl := upgrade_page.find_child("RlUpgradeSlotLevel_armor", true, false) as Label if upgrade_page != null else null
	_eq("空槽位以空白加号卡牌加入装备展示", armor_card != null and armor_lv_lbl != null and armor_lv_lbl.text == "空槽位", true)
	if armor_card != null:
		armor_card.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	var empty_picker := upgrade_page.find_child("RlSlotPicker", true, false) if upgrade_page != null else null
	_eq("点击空白槽位卡牌打开装备选择器", empty_picker != null, true)
	var picker_close := empty_picker.find_child("RlPickerClose", true, false) as Button if empty_picker != null else null
	if picker_close != null:
		picker_close.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	var weapon_card2 := upgrade_page.find_child("RlUpgradeCard_weapon", true, false) as Button if upgrade_page != null else null
	if weapon_card2 != null:
		weapon_card2.pressed.emit()
	_upgrade_detail_assertions(menu, upgrade_page)
	# 进入详情，切换到替换/洗练/强化页签，验证按钮可用后回到强化页签点强化。
	upgrade_page = menu.get("_page") as Control
	var enh_btn := upgrade_page.find_child("UpgradeEnhance", true, false) as Button if upgrade_page != null else null
	_eq("强化详情页有强化按钮", enh_btn != null, true)
	var shards_before := int(rl_store.load_relic_shards())
	if enh_btn != null:
		enh_btn.pressed.emit()
	_eq("强化页按钮强化的是装备槽位", int(rl_store.enhance_levels_for_class("triangle").get("weapon", 0)), 1)
	_eq("强化页消耗碎片", int(rl_store.load_relic_shards()) < shards_before, true)
	var raw_after: Array = rl_store.load_items()
	var raw_still_clean := true
	for it in raw_after:
		if (it as Dictionary).has("enhance"):
			raw_still_clean = false
	_eq("强化只提升槽位等级，不写入装备本体", raw_still_clean, true)
	_eq("强化后仍停留在强化详情", String(menu.get("_page_kind")), "rl_upgrade")
	upgrade_page = menu.get("_page") as Control
	var enhanced_ring := upgrade_page.find_child("RlUpgradeDetailRing", true, false) if upgrade_page != null else null
	_eq("点击强化触发装备圆环爆发", enhanced_ring != null and float(enhanced_ring.get("_burst_t")) > 0.0, true)
	var up_back := upgrade_page.find_child("RlUpgradeBack", true, false) as Button if upgrade_page != null else null
	_eq("强化详情有返回装备槽按钮", up_back != null, true)
	if up_back != null:
		up_back.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	_eq("从详情返回五槽展示页", upgrade_page != null
			and upgrade_page.find_child("RlUpgradeSlots", true, false) != null
			and upgrade_page.find_child("RlUpgradeDetailModal", true, false) == null, true)
	var weapon_lv_after := upgrade_page.find_child("RlUpgradeSlotLevel_weapon", true, false) as Label if upgrade_page != null else null
	_eq("返回槽位页显示强化后的 +1", weapon_lv_after != null and weapon_lv_after.text == "+1", true)
	# 换装继承：进入武器槽详情 → 替换页签 → 选择新武器，槽位 +1 等级自动继承。
	var weapon_card3 := upgrade_page.find_child("RlUpgradeCard_weapon", true, false) as Button if upgrade_page != null else null
	if weapon_card3 != null:
		weapon_card3.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	var replace_tab2 := upgrade_page.find_child("RlUpgradeModeReplace", true, false) as Button if upgrade_page != null else null
	if replace_tab2 != null:
		replace_tab2.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	var replace_open := upgrade_page.find_child("RlUpgradeReplaceOpen", true, false) as Button if upgrade_page != null else null
	_eq("替换页签显示打开替换面板按钮", replace_open != null, true)
	if replace_open != null:
		replace_open.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	var swap_picker := upgrade_page.find_child("RlSlotPicker", true, false) if upgrade_page != null else null
	var take_c := swap_picker.find_child("RlPickerTake_" + weapon_c_uid, true, false) as Button if swap_picker != null else null
	_eq("替换选择器列出仓库中的另一把武器", take_c != null, true)
	if take_c != null:
		take_c.pressed.emit()
	var tri_after_swap: Dictionary = rl_store.load_loadout().get("triangle", {}) if rl_store.load_loadout().get("triangle", {}) is Dictionary else {}
	_eq("替换后武器槽换成新装备", String(tri_after_swap.get("weapon", "")), weapon_c_uid)
	_eq("换装后槽位强化等级仍为 +1", int(rl_store.enhance_levels_for_class("triangle").get("weapon", 0)), 1)
	_eq("换上的装备自动继承槽位强化 +1", int(rl_store.equipped_item("triangle", "weapon").get("enhance", 0)), 1)
	var swap_clean := true
	for it in rl_store.load_items():
		if (it as Dictionary).has("enhance"):
			swap_clean = false
	_eq("换装后装备本体仍不带强化字段", swap_clean, true)
	upgrade_page = menu.get("_page") as Control
	_eq("替换后仍停留在强化详情", upgrade_page != null and upgrade_page.find_child("RlUpgradeDetailModal", true, false) != null, true)
	# 仓库分解：出阵装备不可分解，未出阵装备二次确认后获得洗练石。
	menu.call("_open_roguelike_lobby_page")
	var lobby_page_dis := menu.get("_page") as Control
	var stash_entry2 := lobby_page_dis.find_child("RogueMenu_stash", true, false) as Button if lobby_page_dis != null else null
	if stash_entry2 != null:
		stash_entry2.pressed.emit()
	var dis_page := menu.get("_page") as Control
	_eq("仓库页展示分解按钮", dis_page != null and dis_page.find_child("StashDismantle_" + weapon_a_uid, true, false) != null, true)
	_eq("出阵中的装备不可分解（不显示分解按钮）", dis_page != null and dis_page.find_child("StashDismantle_" + weapon_c_uid, true, false) == null, true)
	var stones_before_dis := int(rl_store.load_refine_stones())
	var count_before_dis: int = rl_store.load_items().size()
	var dis_a := dis_page.find_child("StashDismantle_" + weapon_a_uid, true, false) as Button if dis_page != null else null
	if dis_a != null:
		dis_a.pressed.emit()
	dis_page = menu.get("_page") as Control
	_eq("点分解先弹出二次确认", dis_page != null
			and dis_page.find_child("StashDismantleConfirm_" + weapon_a_uid, true, false) != null, true)
	_eq("未确认前装备仍在仓库", rl_store.load_items().size(), count_before_dis)
	var cancel_a := dis_page.find_child("StashDismantleCancel_" + weapon_a_uid, true, false) as Button if dis_page != null else null
	if cancel_a != null:
		cancel_a.pressed.emit()
	dis_page = menu.get("_page") as Control
	_eq("取消分解后按钮还原", dis_page != null
			and dis_page.find_child("StashDismantle_" + weapon_a_uid, true, false) != null
			and dis_page.find_child("StashDismantleConfirm_" + weapon_a_uid, true, false) == null, true)
	var dis_a2 := dis_page.find_child("StashDismantle_" + weapon_a_uid, true, false) as Button if dis_page != null else null
	if dis_a2 != null:
		dis_a2.pressed.emit()
	dis_page = menu.get("_page") as Control
	var confirm_a := dis_page.find_child("StashDismantleConfirm_" + weapon_a_uid, true, false) as Button if dis_page != null else null
	if confirm_a != null:
		confirm_a.pressed.emit()
	dis_page = menu.get("_page") as Control
	_eq("确认分解后装备从仓库移除", rl_store.load_items().size(), count_before_dis - 1)
	_eq("分解精良装备获得 5 洗练石", int(rl_store.load_refine_stones()), stones_before_dis + 5)
	var dis_d := dis_page.find_child("StashDismantle_" + weapon_d_uid, true, false) as Button if dis_page != null else null
	if dis_d != null:
		dis_d.pressed.emit()
	dis_page = menu.get("_page") as Control
	var confirm_d := dis_page.find_child("StashDismantleConfirm_" + weapon_d_uid, true, false) as Button if dis_page != null else null
	if confirm_d != null:
		confirm_d.pressed.emit()
	dis_page = menu.get("_page") as Control
	_eq("分解传说装备获得 50 洗练石", int(rl_store.load_refine_stones()), stones_before_dis + 55)
	_eq("分解后仓库只剩出阵武器", rl_store.load_items().size(), 1)
	_eq("分解后仍留在仓库页", String(menu.get("_page_kind")), "rl_stash")
	menu.call("_open_roguelike_lobby_page")
	var lobby_page_brk := menu.get("_page") as Control
	var brk_entry := lobby_page_brk.find_child("RogueMenu_breakthrough", true, false) as Button if lobby_page_brk != null else null
	_eq("肉鸽大厅有破局者入口", brk_entry != null, true)
	if brk_entry != null:
		brk_entry.pressed.emit()
	_eq("大厅进入破局者页", String(menu.get("_page_kind")), "rl_break")
	var brk_page := menu.get("_page") as Control
	_eq("破局者页显示等级与残片", brk_page != null
			and brk_page.find_child("RlBreakLevel", true, false) != null
			and brk_page.find_child("RlBreakShards", true, false) != null, true)
	_eq("破局者页有职业页签", brk_page != null
			and brk_page.find_child("RlBreakClass_triangle", true, false) != null, true)
	_eq("破局者页已删除左侧属性信息栏", brk_page != null
			and brk_page.find_child("RlBreakStat_atk", true, false) == null
			and brk_page.find_child("RlBreakStat_def", true, false) == null
			and brk_page.find_child("RlBreakStat_hp", true, false) == null, true)
	_eq("破局者页有放大的中央圆环", brk_page != null
			and brk_page.find_child("RlBreakRing", true, false) != null
			and (brk_page.find_child("RlBreakRing", true, false) as Control).custom_minimum_size.x >= 420, true)
	var ring_before := brk_page.find_child("RlBreakRing", true, false) if brk_page != null else null
	_eq("破局者圆环带动态演出接口", ring_before != null
			and ring_before.has_method("play_intro") and ring_before.has_method("play_upgrade")
			and ring_before.has_method("set_selected"), true)
	if ring_before != null:
		ring_before.emit_signal("stat_selected", "def")
	brk_page = menu.get("_page") as Control
	var ring_after := brk_page.find_child("RlBreakRing", true, false) if brk_page != null else null
	_eq("切换属性只刷新页面内容、不重建圆环", ring_before != null and ring_before == ring_after, true)
	var def_title := brk_page.find_child("RlBreakStatTitle", true, false) as Label if brk_page != null else null
	_eq("点击属性行显示对应倍率预览", def_title != null and def_title.text.contains("防御"), true)
	var brk_before := int(rl_store.load_break_progress().get("level", 1))
	var def_before := int((rl_store.load_break_upgrades().get("triangle", {}) as Dictionary).get("def", 0))
	var shards_brk_before := int(rl_store.load_relic_shards())
	var brk_up_btn := brk_page.find_child("RlBreakUpgrade", true, false) as Button if brk_page != null else null
	_eq("破局者页有升级按钮", brk_up_btn != null, true)
	if brk_up_btn != null and not brk_up_btn.disabled:
		brk_up_btn.pressed.emit()
	_eq("破局者按钮能用残片强化属性", int((rl_store.load_break_upgrades().get("triangle", {}) as Dictionary).get("def", 0)), def_before + 1)
	_eq("破局者强化推进等级", int(rl_store.load_break_progress().get("level", 1)), brk_before + 1)
	_eq("破局者强化消耗残片", int(rl_store.load_relic_shards()) < shards_brk_before, true)
	menu.call("_open_roguelike_lobby_page")
	var lobby_page4 := menu.get("_page") as Control
	_eq("肉鸽大厅不再有右下开始按钮", lobby_page4 != null and lobby_page4.find_child("RogueLobbyStart", true, false) == null, true)
	var start_btn := lobby_page4.find_child("RogueMenu_start", true, false) as Button if lobby_page4 != null else null
	_eq("肉鸽大厅有开始残卷入口", start_btn != null, true)
	if start_btn != null:
		start_btn.pressed.emit()
	_eq("大厅开始进入对局页", String(menu.get("_page_kind")), "roguelike")
	var rl_page := menu.get("_page") as Control
	_eq("肉鸽页已挂出 RoguelikePlay",
			rl_page != null and rl_page.find_child("RoguelikePlay", true, false) != null, true)
	menu.set("_rl_store_ref", null)
	for p in ["user://roguelike_test_menu_store.json", "user://roguelike_test_menu_store_fallback.json"]:
		var abs_path := ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)
	_eq("肉鸽玩法不改三国杀玩法选项", String(menu.get("_mode")), "identity")



func _upgrade_detail_assertions(menu: Node, page_before: Control) -> void:
	var upgrade_page := menu.get("_page") as Control
	_eq("点击已装备卡牌原地进入强化详情，不重建整页", upgrade_page != null and upgrade_page == page_before
			and upgrade_page.find_child("RlUpgradeDetailModal", true, false) != null, true)
	var page_identity := upgrade_page
	var back_identity := upgrade_page.find_child("PageBack", true, false)
	_eq("强化详情页有装备大牌", upgrade_page != null and upgrade_page.find_child("RlUpgradeDetailCard", true, false) != null, true)
	var detail_ring := upgrade_page.find_child("RlUpgradeDetailRing", true, false) if upgrade_page != null else null
	_eq("强化详情大牌背后有装饰圆环", detail_ring != null and detail_ring.has_method("play_enhance")
			and detail_ring.has_method("play_pulse"), true)
	_eq("强化详情有培养/替换页签", upgrade_page != null
			and upgrade_page.find_child("RlUpgradeModeTrain", true, false) != null
			and upgrade_page.find_child("RlUpgradeModeReplace", true, false) != null, true)
	var replace_tab := upgrade_page.find_child("RlUpgradeModeReplace", true, false) as Button if upgrade_page != null else null
	if replace_tab != null:
		replace_tab.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	_eq("替换页签显示打开替换面板按钮", upgrade_page != null and upgrade_page.find_child("RlUpgradeReplaceOpen", true, false) != null, true)
	var train_tab := upgrade_page.find_child("RlUpgradeModeTrain", true, false) as Button if upgrade_page != null else null
	if train_tab != null:
		train_tab.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	var refine_tab := upgrade_page.find_child("RlUpgradeTrainRefine", true, false) as Button if upgrade_page != null else null
	if refine_tab != null:
		refine_tab.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	_eq("洗练页签有锁定词条或洗练按钮", upgrade_page != null and (upgrade_page.find_child("RlUpgradeLock_0", true, false) == null
			or upgrade_page.find_child("RlUpgradeRefineGo", true, false) != null), true)
	var enh_tab := upgrade_page.find_child("RlUpgradeTrainEnhance", true, false) as Button if upgrade_page != null else null
	if enh_tab != null:
		enh_tab.pressed.emit()
	upgrade_page = menu.get("_page") as Control
	_eq("详情内切换页签不重建整页", upgrade_page == page_identity
			and upgrade_page.find_child("PageBack", true, false) == back_identity, true)


## 各层页头右上角的主页按钮：无论在哪一层，点一下都直接回大厅。
func _check_home_buttons(menu: Node) -> void:
	if String(menu.get("_page_kind")) != "":
		menu.call("_return_to_hall")
	await process_frame
	_eq("主页按钮自检前已在大厅", String(menu.get("_page_kind")), "")
	_eq("主页按钮自检前大厅可见", (menu.get("_home") as Control).visible, true)

	# 模式选择页
	menu.call("_open_mode_select_page")
	await process_frame
	await process_frame
	var home := menu.find_child("PageHome", true, false) as Button
	_eq("选择模式页右上角有返回大厅按钮", home != null, true)
	_eq("返回大厅按钮提示为返回大厅", home != null and home.tooltip_text == "返回大厅", true)
	_eq("返回大厅按钮是约 40 的方形", home != null and home.size.x >= 36.0
			and absf(home.size.x - home.size.y) < 1.0, true)
	var back_btn := menu.find_child("PageBack", true, false) as Button
	_eq("返回大厅按钮挂在同一页头横排容器中", home != null and back_btn != null
			and home.get_parent() == back_btn.get_parent(), true)
	if home != null:
		home.pressed.emit()
	await process_frame
	_eq("选择模式页点主页按钮直接回大厅", String(menu.get("_page_kind")), "")
	_eq("选择模式页回大厅后大厅可见", (menu.get("_home") as Control).visible, true)

	# 单机/联机选择页与单机备战页
	for page_call in ["_open_platform_page", "_open_single_page"]:
		menu.call(page_call)
		await process_frame
		home = menu.find_child("PageHome", true, false) as Button
		_eq("%s 页右上角有返回大厅按钮" % page_call, home != null, true)
		if home != null:
			home.pressed.emit()
		await process_frame
		_eq("%s 页点主页按钮直接回大厅" % page_call,
				String(menu.get("_page_kind")) == "" and (menu.get("_home") as Control).visible, true)

	# 残卷大厅与残卷子页
	menu.call("_open_roguelike_lobby_page")
	await process_frame
	var rl_home := menu.find_child("RogueLobbyHome", true, false) as Button
	_eq("残卷大厅右上角有返回大厅按钮", rl_home != null and rl_home.tooltip_text == "返回大厅", true)
	var stash_entry := menu.find_child("RogueMenu_stash", true, false) as Button
	if stash_entry != null:
		stash_entry.pressed.emit()
	await process_frame
	_eq("进入残卷仓库子页", String(menu.get("_page_kind")), "rl_stash")
	home = menu.find_child("PageHome", true, false) as Button
	_eq("残卷仓库子页右上角有返回大厅按钮", home != null, true)
	if home != null:
		home.pressed.emit()
	await process_frame
	_eq("残卷子页点主页按钮直接回大厅", String(menu.get("_page_kind")) == ""
			and String(menu.get("_grand_mode")) == "paper"
			and (menu.get("_home") as Control).visible, true)

	menu.call("_open_roguelike_lobby_page")
	await process_frame
	rl_home = menu.find_child("RogueLobbyHome", true, false) as Button
	if rl_home != null:
		rl_home.pressed.emit()
	await process_frame
	_eq("残卷大厅点主页按钮直接回大厅", String(menu.get("_page_kind")) == ""
			and String(menu.get("_grand_mode")) == "paper"
			and (menu.get("_home") as Control).visible, true)

	# 联机大厅是独立场景：从单机/联机选择页点联机大卡，等翻牌落定后点联机大厅的主页按钮。
	menu.call("_open_platform_page")
	await process_frame
	menu.call("_on_open_online")
	await create_timer(1.1).timeout
	await process_frame
	await process_frame
	var online_lobby = menu.get("_lobby")
	_eq("联机大厅已打开", online_lobby != null and is_instance_valid(online_lobby), true)
	var online_home: Button = null
	if online_lobby != null and is_instance_valid(online_lobby):
		online_home = online_lobby.find_child("OnlineHome", true, false) as Button
	_eq("联机大厅右上角有返回大厅按钮", online_home != null and online_home.tooltip_text == "返回大厅", true)
	if online_home != null:
		online_home.pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	_eq("联机大厅点主页按钮直接回大厅且不再走卷轴转场",
			String(menu.get("_page_kind")) == ""
			and String(menu.get("_grand_mode")) == "paper"
			and (menu.get("_home") as Control).visible
			and (menu as Control).visible
			and menu.find_child("PaperScrollTransition", true, false) == null
			and menu.get_tree().root.find_child("CardFlipTransition", true, false) == null, true)
	_eq("联机大厅点主页按钮后大厅实例已释放", menu.get("_lobby") == null, true)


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
			String(bots_tip(menu)).contains("由凤凰先动手"), true)
	_eq("说明挂在当前玩法卡上（没有旧提示行）", menu.get("_mode_hint"), null)

	## 身份局人机锁死在 4 个以上：引擎那边 4 个人就发得出身份，但单机这一档
	## 给的是标准 5 人局，低于 4 个的选项根本不该摆在数量框里。
	_eq("身份局数量框只给 4 或 7", bots.get_item_count(), 2)
	_eq("身份局数量框第一个是 4 个", int(bots.get_item_id(0)), 4)

	## 值被压到下限以下（比如 --bots 2）时，sync 要把它抬回 4 并把选中项跟着挪过去。
	menu.set("_bot_count", 1)
	menu.call("_sync_bot_option")
	_eq("低于下限抬回 4 个", int(menu.get("_bot_count")), 4)
	_eq("抬回后选中第一项", bots.selected, 0)
	## 玩家真去点最低那一档，读的也是项目 id 而不是 index（重建列表后两者已经不对应了）。
	bots.item_selected.emit(1)
	_eq("点第二项读到 7 个", int(menu.get("_bot_count")), 7)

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
	## 上一段身份局测试把桌面关掉后主菜单还是隐藏的；选将必须可见才会排版。
	(menu as Control).show()
	menu.call("_select_mode", "2v2")
	menu.call("_on_start_single_player")
	await process_frame

	var draft: Node = menu.get("_draft")
	if draft == null:
		_fails.append("点开始后没有弹出选将面板")
		return
	var offers: Array = draft.call("hero_choices")
	## 单机改成随意选将：整本武将表都摆出来，不再发三张。
	_eq("牌面张数=已实装武将", offers.size(), HeroData.selectable_names().size())
	_eq("牌面互不重复", _distinct(offers).size(), offers.size())
	for h in offers:
		_eq("牌面 %s 是已实装的武将" % str(h), HeroData.is_implemented(String(h)), true)
	_eq("未选时确认键不可点", bool((draft.get("_confirm") as Button).disabled), true)

	## 遮罩必须吃掉点击，不然玩家会点穿到后面的菜单按钮上。
	var overlay := draft.get("_overlay") as Control
	if overlay == null:
		_fails.append("选将面板没有铺遮罩")
		return
	_eq("遮罩挡住下层", overlay.mouse_filter == Control.MOUSE_FILTER_STOP, true)
	var free_mode := bool(draft.get("_free"))
	_eq("单机走自由选将", free_mode, true)
	var cards_root: Control = draft.get("_list") as Control
	if cards_root == null:
		cards_root = draft.get("_grid") as Control
	_eq("牌面摆满整个将池", cards_root.get_child_count(), offers.size())
	## 选将每条是横条（左头像右简介），不再是大卡片。
	var first_row := cards_root.get_child(0) as Button
	if first_row != null:
		_eq("选择条是横的", float(first_row.custom_minimum_size.x) > float(first_row.custom_minimum_size.y) * 4.0, true)
		_eq("选择条高 96", int(first_row.custom_minimum_size.y), 96)
		_eq("选择条左侧有方形头像",
				first_row.find_children("*", "HeroPortrait", true, false).size() >= 1, true)
		_eq("选择条右侧有文字",
				first_row.find_children("*", "Label", true, false).size() >= 1, true)
	var reroll := draft.find_child("DraftReroll", true, false) as Button
	_eq("自由选将隐藏重抽键", reroll == null or not reroll.visible, true)
	var hint_lbl := draft.find_child("DraftHint", true, false) as Label
	if hint_lbl != null:
		_eq("选将底部提示再次点击看详细", hint_lbl.text.contains("再次点击查看"), true)
	## 旧的逐格网格没了，列表是竖着的 VBox。
	_eq("列表是纵向容器", cards_root is VBoxContainer, true)
	## 悬停放大 1.035 倍时，第一行不能越出滚动框把头像裁掉。
	await process_frame
	await process_frame
	var list_pad := draft.find_child("DraftListMargin", true, false) as MarginContainer
	_eq("选将列表留了悬停安全边距",
			list_pad != null and list_pad.get_theme_constant("margin_left") >= 12, true)
	var scroll_box := draft.find_child("DraftScroll", true, false) as ScrollContainer
	if scroll_box != null and first_row != null:
		var row_rect := first_row.get_global_rect()
		var view_rect := scroll_box.get_global_rect()
		var grow := row_rect.size.x * 0.035 * 0.5
		_eq("悬停放大后不越过滚动框左边 row=%s view=%s grow=%.2f" % [str(row_rect), str(view_rect), grow],
				row_rect.position.x - grow >= view_rect.position.x - 0.5, true)
		_eq("悬停放大后不越过滚动框右边",
				row_rect.end.x + grow <= view_rect.end.x + 0.5, true)

	## 随机一个改成转轮：转完自动选中目标武将。
	await _check_random_roulette(draft, menu, offers)

	## 重抽之后牌面是新的，挑牌要按换过的这批来。
	offers = draft.call("hero_choices")
	var want := String(offers[1])
	if want == String(draft.call("selected")):
		want = String(offers[0])
	draft.call("_on_card_pressed", want)
	_eq("点牌面记下选中武将", String(draft.call("selected")), want)
	_eq("选中后确认键可点", bool((draft.get("_confirm") as Button).disabled), false)
	## 再点一次已选中的条目：打开详情浮层，详情里可直接选将。
	draft.call("_on_card_pressed", want)
	await process_frame
	var detail := draft.get("_detail") as Node
	if detail == null:
		_fails.append("再点已选中的武将没有打开详情")
	else:
		_eq("选将详情允许直接选将", bool(detail.get("allow_pick")), true)
		var holo := detail.get("_card") as Node
		_eq("选将详情里是全息立绘", holo != null and String(holo.get_script().resource_path).ends_with("holo_card.gd"), true)
		var pick := detail.find_child("HeroDetailPick", true, false) as Button
		_eq("详情里有选择该武将按钮", pick != null, true)
		if pick != null:
			pick.pressed.emit()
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


## 随机一个：弹出转轮，滚完自动把停下的武将选中；期间按钮锁住、遮罩挡住下层。
func _check_random_roulette(draft: Node, menu: Node, offers: Array) -> void:
	var random_btn := draft.find_child("DraftRandom", true, false) as Button
	if random_btn == null:
		_fails.append("选将面板没有随机按钮")
		return
	draft.call("_on_random")
	await process_frame
	var roulette: Node = draft.get("_roulette")
	if roulette == null:
		_fails.append("点随机一个没有弹出转轮")
		return
	var target := String(roulette.get("target_hero"))
	_eq("转轮目标是可选武将", offers.has(target), true)
	_eq("转轮期间随机按钮锁住", random_btn.disabled, true)
	_eq("转轮期间不提前选中", String(draft.call("selected")), "")
	Engine.time_scale = 4.0
	await create_timer(2.9).timeout
	Engine.time_scale = 1.0
	await process_frame
	await process_frame
	_eq("转轮结束后随机按钮恢复", random_btn.disabled, false)
	_eq("转轮停下的武将自动选中", String(draft.call("selected")), target)
	_eq("自动选中后确认键可点", bool((draft.get("_confirm") as Button).disabled), false)
	_eq("转轮遮罩已关闭", menu.find_child("DraftRouletteOverlay", true, false), null)
	_eq("转轮引用已清空", draft.get("_roulette"), null)
	## 转轮落地后直接弹出随机到的武将详情，主按钮写着「阅读完毕」。
	var detail := draft.get("_detail") as Node
	_eq("随机落地后打开武将详情", detail != null, true)
	if detail != null:
		_eq("随机详情是全息立绘", String((detail.get("hero_name") as String)), target)
		_eq("随机详情允许确认", bool(detail.get("allow_pick")), true)
		var pick := detail.find_child("HeroDetailPick", true, false) as Button
		_eq("随机详情的按钮是阅读完毕", pick != null and pick.text == "阅读完毕", true)
		var back := detail.find_child("HeroDetailBack", true, false) as Button
		if back != null:
			back.pressed.emit()
		await process_frame
		await process_frame
	_eq("关闭随机详情后选将面板还在", is_instance_valid(draft), true)


## 随机选将的完整收尾：转轮停下 → 详情 → 点「阅读完毕」直接开局。
func _check_random_start(menu: Node) -> void:
	if not is_instance_valid(menu):
		return
	(menu as Control).show()
	menu.call("_select_mode", "2v2")
	menu.call("_on_start_single_player")
	await process_frame
	var draft: Node = menu.get("_draft")
	if draft == null:
		_fails.append("随机开局测试没弹出选将面板")
		return
	draft.call("_on_random")
	await process_frame
	var roulette: Node = draft.get("_roulette")
	if roulette == null:
		_fails.append("随机开局测试没弹出转轮")
		return
	var target := String(roulette.get("target_hero"))
	Engine.time_scale = 4.0
	await create_timer(2.9).timeout
	Engine.time_scale = 1.0
	await process_frame
	await process_frame
	var detail := draft.get("_detail") as Node
	if detail == null:
		_fails.append("随机开局测试没有弹出武将详情")
		return
	var pick := detail.find_child("HeroDetailPick", true, false) as Button
	if pick == null:
		_fails.append("随机开局测试详情里没有阅读完毕按钮")
		return
	pick.pressed.emit()
	await process_frame
	await process_frame
	var table := root.get_node_or_null("GameTable")
	if table == null:
		_fails.append("点阅读完毕没有直接开始游戏")
		return
	var eng: GameEngine = table.get("engine")
	if eng == null:
		_fails.append("随机开局桌面没有引擎")
		table.queue_free()
		return
	_eq("阅读完毕直接开始随机到的武将", str(eng.get_player("local_player").hero_name), target)
	_eq("随机开局后选将面板已关闭", menu.get("_draft"), null)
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
