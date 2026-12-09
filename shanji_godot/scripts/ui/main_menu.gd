extends Control

## 主菜单：标题 + 单人模式设置 + 联机入口。

const GAME_TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const ONLINE_LOBBY_SCENE := "res://scenes/ui/online_lobby.tscn"

## 主菜单背景：同一处校门的白天 / 夜晚两张照片，上面再压一层暗色给文字让路。
## 不压的话标题正好落在墙面射灯的光斑上，金字会糊成一片。
## 两张怎么挑、怎么渐变，都写在 Backdrop 里（大厅用的也是它）。
const MENU_BG_NODE := "MenuBg"
const MENU_BG_DIM := Color(0.043, 0.063, 0.125, 0.45)
## 白天那张整幅都亮（天空占了大半张），照夜景那档压会糊成一层灰，所以另给一档轻的；
## 再轻下面那行小字就要开始看不清了。
const MENU_BG_DIM_DAY := Color(0.043, 0.063, 0.125, 0.32)

## 单人模式表：bots 是该模式的默认座位配置，fixed=true 时机器人数量锁死
## （2V2 只有 4 人局成立，人数一变规则就塌了，所以不给玩家改）。
## min_bots 是人机数量下限：这套身份至少要几张座位才发得出来（连本人一起算），
## 不写就是 1 个起步。低于下限的人数引擎会直接转成大乱斗，所以列表里干脆不给。
const MODES := [
		{"key": "identity", "label": "身份局（5 人）", "bots": 4, "min_bots": 4, "fixed": false,
				"hint": "主公 +1 体力上限，并由主公先动手，身份选完即公开。"
						+ "身份局最少 4 个人才有身份可分，人机锁死在 4 个以上。"},
		{"key": "team_open", "label": "2V2 明牌（4 人）", "bots": 3, "min_bots": 3, "fixed": true,
				"hint": "四家身份全部翻开，每队一名主公、主公 +1 体力上限。"
						+ "出牌顺序固定：一方主公 → 另一方主公 → 一方忠臣 → 另一方忠臣。"
						+ "任一方主公阵亡，对局立刻结束。"},
		{"key": "team_hidden", "label": "2V2 谜底（4 人）", "bots": 3, "min_bots": 3, "fixed": true,
				"hint": "身份只对自己和队友翻开，对面两位谁是主公全靠自己读；"
						+ "主公没有体力加成，从血珠上看不出来。出牌顺序随机。"
						+ "任一方主公阵亡，对局立刻结束。"},
		{"key": "brawl", "label": "大乱斗", "bots": 2, "fixed": false,
				"hint": "没有身份，各打各的，最后活下来的那个人获胜。出牌顺序随机。"},
]

## 人机数量上限：顶到 8 个（加本人最多 9 张座位，引擎上限 12），下限交给每个模式自己报。
const BOT_COUNT_MAX := 8

var _player_name := "玩家"
var _bot_count := 4
## 单机人机难度：easy / normal / hard，默认 normal（老行为）。
var _difficulty := "normal"
var _mode := "identity"
var _mode_dropdown: OptionButton
var _bot_dropdown: OptionButton
var _lobby: Node
var _draft: HeroDraft
var _settings: SettingsHub
var _bg_toggle: Button


func _ready() -> void:
	name = "MainMenu"
	theme = GameTheme.tooltip_theme()
	## 标题栏尾巴上的 " (DEBUG)" 来自调试版可执行文件本身（本机没装导出模板，
	## 打包用的是改名后的编辑器程序），脚本里无论怎么写都盖不掉，装好模板
	## 做一次 release 导出即可消失。
	get_window().title = GameTheme.WINDOW_TITLE
	_build_background()
	_build_ui()
	_build_bg_toggle()
	_build_settings_button()
	## 从牌桌/大厅返回时只有可见性变化这个可靠的钩子，音乐和背景都跟着它走。
	visibility_changed.connect(_sync_music)
	visibility_changed.connect(func(): _sync_background())
	## 档位只有 Settings 一个来源，背景和按钮文案都跟着它走，不在两处各写一遍。
	Settings.settings_changed.connect(_on_settings_changed)
	_sync_music()
	_sync_background(true)
	_start_bg_clock()
	if not _maybe_auto_start():
		_maybe_shot()


func _sync_music() -> void:
	if visible:
		Music.play_track("menu")


## 开发/自检用快捷入口：godot --path . -- --demo [--mode 2v2] [--bots 4] [--hero 刘备]
## 跳过菜单直接开局，便于自动化验证游戏桌面；--hero 不给就随机取一张牌面。
## 返回 true 表示已经接管界面。
func _maybe_auto_start() -> bool:
	var args: Array = OS.get_cmdline_user_args()
	if not args.has("--demo"):
		return false
	_select_mode(_str_arg(args, "--mode", _mode))
	_bot_count = _int_arg(args, "--bots", _bot_count)
	## --difficulty easy|普通|hard 都认，写错的按 normal 走。
	var diff := _str_arg(args, "--difficulty", _difficulty)
	_difficulty = diff if diff in ["easy", "normal", "hard"] else "normal"
	## 命令行给的数字也归模式下限管：--mode 身份局 --bots 2 不该偷偷开成一局大乱斗。
	_sync_bot_option()
	var hero := _str_arg(args, "--hero", "")
	if hero == "" or HeroData.get_hero(hero).is_empty():
		var offers: Array = HeroData.deal_offers(1)
		var choices: Array = offers[0] if offers.size() > 0 else []
		hero = String(choices[0]) if not choices.is_empty() else ""
	_start_table(hero)
	return true


## --shot：等排版稳定后存一张菜单截图再退出，用来自检表单和立绘板。
## 加 --draft 会先把选将面板铺出来，用来自检三张武将牌。
func _maybe_shot() -> void:
	var args: Array = OS.get_cmdline_user_args()
	if not args.has("--shot"):
		return
	if args.has("--draft"):
		_show_hero_draft()
	if args.has("--settings"):
		_on_open_settings()
		if args.has("--tab") and is_instance_valid(_settings):
			_settings.show_tab(_int_arg(args, "--tab", 0))
	if args.has("--lobby"):
		## 联机大厅截图：不连服务器也能看排版（列表区空着、状态条写「未连接」）。
		_on_open_online()
		await get_tree().create_timer(0.8).timeout
	await get_tree().create_timer(1.2).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://menu_shot.png")
	print("截图已存 ", OS.get_user_data_dir(), "/menu_shot.png")
	get_tree().quit()


func _int_arg(args: Array, key: String, fallback: int) -> int:
	var raw := _str_arg(args, key, "")
	return int(raw) if raw.is_valid_int() else fallback


func _str_arg(args: Array, key: String, fallback: String) -> String:
	for i in args.size():
		var a := String(args[i])
		if a == key and i + 1 < args.size():
			return String(args[i + 1])
		if a.begins_with(key + "="):
			return a.trim_prefix(key + "=")
	return fallback


func _build_background() -> void:
	var bg := ColorRect.new()
	bg.color = GameTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	## 白天 / 夜晚两张照片叠着摆，压暗层盖在最上面给文字让路（切换见 _sync_background）。
	Backdrop.build(self, MENU_BG_NODE, MENU_BG_DIM, MENU_BG_DIM_DAY)

	# 顶部金色装饰条
	var strip := ColorRect.new()
	strip.color = Color(GameTheme.GOLD, 0.55)
	strip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	strip.offset_left = 0
	strip.offset_right = 0
	strip.offset_top = 0
	strip.offset_bottom = 3
	add_child(strip)


## 左下角那颗背景开关：自动 → 白天 → 夜晚 → 自动，点一下走一格，换图是渐变的。
func _build_bg_toggle() -> void:
	var btn := GameTheme.make_button(_bg_toggle_text(), GameTheme.ACCENT2, 14, 12)
	btn.name = "MenuBgToggle"
	btn.tooltip_text = "白天那张校门照片按早 6 点到晚 6 点自动换上，其余时间是夜景。\n" \
			+ "点这里可以钉死成其中一张，再点回自动。"
	btn.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	btn.offset_left = 16
	btn.offset_top = -58
	btn.offset_right = 252
	btn.offset_bottom = -16
	btn.pressed.connect(_on_bg_toggle)
	add_child(btn)
	_bg_toggle = btn


func _on_bg_toggle() -> void:
	Settings.set_menu_bg_mode(Backdrop.next_mode(Settings.menu_bg_mode))


## 右下角那颗「设置」：外观/音量/牌义都收在里面，菜单主体只留开局相关的东西。
## 和左下角的背景开关一左一右，各占一角，不挤进中间的开始按钮列。
func _build_settings_button() -> void:
	var btn := GameTheme.make_button("设置", GameTheme.ACCENT2, 16)
	btn.name = "MenuSettingsButton"
	btn.tooltip_text = "外观与声音、牌意一览"
	btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn.offset_left = -112
	btn.offset_top = -58
	btn.offset_right = -16
	btn.offset_bottom = -16
	btn.pressed.connect(_on_open_settings)
	add_child(btn)


## 档位一改，背景和按钮文案一起跟上（切换本身是渐变的）。
func _on_settings_changed(key: String) -> void:
	if key == "menu_bg_mode":
		_sync_background()


func _bg_toggle_text() -> String:
	return Backdrop.toggle_text(Settings.menu_bg_mode, Backdrop.hour_now())


## 把背景摆成当前档位该有的那张，并让按钮说实话（自动档要写出现在实际是哪一张）。
func _sync_background(instant := false) -> void:
	if not visible:
		return
	Backdrop.refresh(self, MENU_BG_NODE, Settings.menu_bg_mode, instant)
	if _bg_toggle != null:
		_bg_toggle.text = _bg_toggle_text()


## 挂在菜单上跨过早上六点 / 傍晚六点也该换图，所以留一个每分钟复核小时数的表。
func _start_bg_clock() -> void:
	var tick := Timer.new()
	tick.name = "BgClock"
	tick.wait_time = Backdrop.AUTO_RECHECK_SECONDS
	tick.timeout.connect(func(): _sync_background())
	add_child(tick)
	tick.start()


func _build_ui() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(box)

	var title := GameTheme.label("山 鸡 杀", GameTheme.FONT_SIZE_TITLE, GameTheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_with_text_shadow(title))

	var subtitle := GameTheme.label("三国杀风格 · 卡牌对战", GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_with_text_shadow(subtitle))

	## 大模式一层：现在只有「纸上谈兵」这一套（三国杀规则框架下的身份局/2V2/大乱斗），
	## 旁边两个格子先占着，以后第二个、第三个大模式做出来直接换内容，不用再动布局。
	box.add_child(_build_grand_modes())
	box.add_child(_spacer(14))

	var panel := GameTheme.make_panel()
	panel.custom_minimum_size = Vector2(420, 0)
	box.add_child(panel)

	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 12)
	panel.add_child(form)

	form.add_child(_field("昵称", _make_name_input()))
	form.add_child(_field("玩法", _make_mode_option()))
	form.add_child(_field("机器人数量", _make_bot_option()))
	form.add_child(_field("人机难度", _make_difficulty_option()))
	var hero_note := GameTheme.label("开局随机发 3 张武将牌面，从中挑一张",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	hero_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_child(_field("选将", hero_note))

	form.add_child(_spacer(6))

	var start := GameTheme.make_button("开始单人游戏", GameTheme.ACCENT, 17)
	start.pressed.connect(_on_start_single_player)
	form.add_child(start)

	var online := GameTheme.make_button("联机对战", GameTheme.ACCENT2, 17)
	online.pressed.connect(_on_open_online)
	form.add_child(online)

	var quit := GameTheme.make_button("退出游戏", GameTheme.DANGER)
	quit.custom_minimum_size = Vector2(0, 36)
	quit.pressed.connect(func(): get_tree().quit())
	form.add_child(quit)


# ---------------------------------------------------------------------------
# 选将：随机三张牌面，挑一张
# ---------------------------------------------------------------------------

func _on_start_single_player() -> void:
	_show_hero_draft()


## 铺一层遮罩，把三张武将牌端端正正摆在中间；点返回就把整层摘掉。
func _show_hero_draft() -> void:
	if is_instance_valid(_draft):
		return
	## 单机随意选将：全部武将按阵营排好，玩家自己挑，不用等发牌。
	var choices: Array = HeroData.hero_names()
	choices.sort_custom(func(a, b): return _hero_sort_key(str(a)) < _hero_sort_key(str(b)))
	if choices.is_empty():
		_start_table("")
		return

	_draft = HeroDraft.popup(self, choices, "选将 · %s" % _mode_label(), true)
	_draft.picked.connect(_on_draft_picked)
	_draft.cancelled.connect(_close_draft)
	_draft.reroll_requested.connect(_on_draft_reroll)


## 单人档的重抽自己发牌：换一批三张牌面，次数就地扣掉。
## 联机那份不一样，得等服务器认账后把剩余次数发回来（见 online_lobby）。
func _on_draft_reroll() -> void:
	if not is_instance_valid(_draft) or _draft.rerolls_left <= 0:
		return
	var offers: Array = HeroData.deal_offers(1)
	var choices: Array = offers[0] if offers.size() > 0 else []
	_draft.set_choices(choices, "选将 · %s" % _mode_label())
	_draft.rerolls_left = _draft.rerolls_left - 1


## 图鉴和选将同一套排序：神 → 星 → 友 → 蜀 → 魏 → 吴，同阵营按名字。
func _hero_sort_key(hero_name: String) -> String:
	var kingdom := str(HeroData.get_hero(hero_name).get("kingdom", ""))
	var rank := {"神": "0", "星": "1", "友": "2", "蜀": "3", "魏": "4", "吴": "5"}
	return "%s%s" % [rank.get(kingdom, "9"), hero_name]


func _close_draft() -> void:
	if is_instance_valid(_draft):
		_draft.close()
	_draft = null


func _on_draft_picked(hero_name: String) -> void:
	_close_draft()
	_start_table(hero_name)


func _mode_label() -> String:
	return String(MODES[_mode_index()].get("label", ""))


func _start_table(hero_name: String) -> void:
	var scene := load(GAME_TABLE_SCENE) as PackedScene
	if scene == null:
		_show_toast("无法加载游戏场景")
		return
	var table := scene.instantiate()
	table.call("setup_single_player", _player_name, hero_name, _bot_count, _mode, _difficulty)
	get_tree().root.add_child.call_deferred(table)
	hide()


## 结算页「再来一局」：沿用上一局的参数直接开桌（不再走选将）。
func _start_table_from(args: Dictionary) -> void:
	var scene := load(GAME_TABLE_SCENE) as PackedScene
	if scene == null:
		_show_toast("无法加载游戏场景")
		return
	var table := scene.instantiate()
	table.call("setup_single_player",
			String(args.get("name", _player_name)),
			String(args.get("hero", "")),
			int(args.get("bots", _bot_count)),
			String(args.get("mode", _mode)),
			String(args.get("difficulty", _difficulty)))
	get_tree().root.add_child.call_deferred(table)
	hide()


## 大模式这一排：三格等宽，第一格是现在的全部玩法，后两格只占位。
## 等以后第二、第三个大模式做出来，把 title/note/是否可点换掉就行，布局不用动。
func _build_grand_modes() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_grand_card("纸上谈兵", "身份局 · 2V2 · 大乱斗", "三国杀规则框架下的全部玩法", Callable()))
	row.add_child(_grand_card("筹备中", "", "先留一个入口，以后开放", Callable(), false))
	row.add_child(_grand_card("筹备中", "", "先留一个入口，以后开放", Callable(), false))
	return row


## 一格大模式：上面是可点的标题按钮，下面一行小字说明。
## 没有 open 回调的格子直接禁用——玩家看得到「这里以后有个大模式」，
## 但点不进去，也不该让它的样式看起来和能用的一样。
func _grand_card(title: String, note: String, tip: String, on_open: Callable,
		enabled := true) -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(176, 0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)

	var btn := GameTheme.make_button(title, GameTheme.CARD_BG if enabled else GameTheme.PANEL, 17)
	btn.custom_minimum_size = Vector2(0, 46)
	btn.tooltip_text = tip
	if enabled:
		## 当前大模式：底色深一档 + 金边 + 金字，和设置里的选中页签同一套语义。
		## 不借「开始单人游戏」那颗绿底：同一个颜色摆两处，玩家会以为大模式本身能开局。
		_ring(btn, GameTheme.GOLD)
		btn.add_theme_color_override("font_color", GameTheme.GOLD)
		btn.add_theme_color_override("font_hover_color", GameTheme.GOLD.lightened(0.18))
		btn.add_theme_color_override("font_pressed_color", GameTheme.GOLD)
		if on_open.is_valid():
			btn.pressed.connect(on_open)
	else:
		btn.disabled = true
	col.add_child(btn)

	## 备注留空的格子（比如还没开放的占位）就不再挂一行空标签。
	if note != "":
		var lbl := GameTheme.label(note, GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(lbl)
	return col


## 给按钮三种状态都描同一条边：只改 normal 的话，鼠标一悬停边框就消失。
func _ring(btn: Button, color: Color) -> void:
	for state in ["normal", "hover", "pressed"]:
		var box := btn.get_theme_stylebox(state) as StyleBoxFlat
		if box == null:
			continue
		var ringed := box.duplicate() as StyleBoxFlat
		ringed.border_color = color
		ringed.set_border_width_all(2)
		btn.add_theme_stylebox_override(state, ringed)




func _field(caption: String, ctrl: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var lbl := GameTheme.label(caption, GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
	lbl.custom_minimum_size = Vector2(96, 0)
	row.add_child(lbl)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(ctrl)
	return row


func _make_name_input() -> LineEdit:
	var edit := GameTheme.make_input("请输入昵称", _player_name)
	edit.text_changed.connect(func(t: String): _player_name = t.strip_edges() if not t.strip_edges().is_empty() else "玩家")
	return edit


func _make_bot_option() -> OptionButton:
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(0, 36)
	## 项目 id 直接存人数：切换模式会按新的下限重建列表，index 和人数不再一一对应。
	opt.item_selected.connect(func(i: int): _bot_count = int(opt.get_item_id(i)))
	_bot_dropdown = opt
	_sync_bot_option()
	return opt


## 人机难度：只影响机器人怎么打，不改任何规则。
func _make_difficulty_option() -> OptionButton:
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(0, 36)
	var names := ["简单", "普通", "困难"]
	var keys := ["easy", "normal", "hard"]
	for i in names.size():
		opt.add_item(names[i], i)
		if keys[i] == _difficulty:
			opt.selected = i
	opt.item_selected.connect(func(i: int): _difficulty = keys[i])
	return opt


## 2V2 的人数被规则钉死在 4 人，所以模式下拉直接接管数量框：
## 该锁的时候锁住（灰态说明原因），该放的时候把默认数量填回去。
func _make_mode_option() -> OptionButton:
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(0, 36)
	for i in MODES.size():
		opt.add_item(String(MODES[i].get("label", "")))
		if String(MODES[i].get("key", "")) == _mode:
			opt.selected = i
	if opt.selected < 0:
		opt.selected = 0
	opt.tooltip_text = _mode_hint_text()
	opt.item_selected.connect(func(i: int): _select_mode(String(MODES[i].get("key", "identity"))))
	_mode_dropdown = opt
	_sync_bot_option()
	return opt


## 命令行/别名写法 → 模式 key，让 --mode 2v2 这种常见写法直接可用。
## 老写法 "team" 没有明牌/谜底之分，一律按明牌接——它是原来那副 2V2 里
## 唯一保得住「主公 +1 体力」的一条路，谜底档得玩家自己点名要。
const MODE_ALIASES := {"2v2": "team_open", "2": "team_open", "team": "team_open",
		"team_open": "team_open", "open": "team_open", "明牌": "team_open",
		"team_hidden": "team_hidden", "hidden": "team_hidden", "谜底": "team_hidden",
		"身份": "identity", "身份局": "identity", "identity": "identity",
		"乱斗": "brawl", "大乱斗": "brawl", "brawl": "brawl"}


## 允许 "2v2" / "2V2" / "team" / "身份局" 之类的写法，命令行不用记 key。
func _select_mode(raw: String) -> void:
	var want := raw.strip_edges().to_lower()
	var picked := ""
	for m in MODES:
		var key := String(m.get("key", ""))
		if key == want or String(m.get("label", "")).to_lower() == want:
			picked = key
			break
	if picked == "":
		picked = String(MODE_ALIASES.get(want, ""))
	if picked != "":
		_mode = picked
	_bot_count = int(MODES[_mode_index()].get("bots", _bot_count))
	_sync_bot_option()
	if _mode_dropdown != null:
		_mode_dropdown.select(_mode_index())
		_mode_dropdown.tooltip_text = _mode_hint_text()


## 玩法说明只走悬停提示：主菜单不摆大段文字，鼠标停在下拉上才展开。
func _mode_hint_text() -> String:
	return String(MODES[_mode_index()].get("hint", ""))


func _mode_index() -> int:
	for i in MODES.size():
		if String(MODES[i].get("key", "")) == _mode:
			return i
	return 0


## 数量框归当前模式管：低于下限的选项根本不出现在列表里，而不是摆在下面
## 让人点了之后被引擎悄悄转成大乱斗（身份局少于 4 人就发不出身份）。
func _sync_bot_option() -> void:
	if _bot_dropdown == null:
		return
	var lo := _bot_min()
	_bot_count = clampi(_bot_count, lo, BOT_COUNT_MAX)
	_bot_dropdown.clear()
	for n in range(lo, BOT_COUNT_MAX + 1):
		_bot_dropdown.add_item("%d 个" % n, n)
	_bot_dropdown.select(_bot_count - lo)
	_bot_dropdown.disabled = bool(MODES[_mode_index()].get("fixed", false))


func _bot_min() -> int:
	return int(MODES[_mode_index()].get("min_bots", 1))


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


## 标题那两行是直接压在照片上的：白天那张天空是浅的，
## 不描一层影子，「三国杀风格 · 卡牌对战」那行小字会糊进云里。
func _with_text_shadow(lbl: Label) -> Label:
	lbl.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.08, 0.8))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	return lbl


## 设置：铺一层和选将同构的面板，外观/音量/牌义都在这一层里。
func _on_open_settings() -> void:
	if is_instance_valid(_settings):
		_settings.show_tab(SettingsHub.TAB_APPEARANCE)
		return
	_settings = SettingsHub.popup(self)
	_settings.closed.connect(func(): _settings = null)


func _on_open_online() -> void:
	# 大厅自己订阅 Net 的消息，主菜单只负责让位。
	var scene := load(ONLINE_LOBBY_SCENE) as PackedScene
	if scene == null:
		_show_toast("无法加载联机大厅")
		return
	_lobby = scene.instantiate()
	_lobby.tree_exited.connect(_on_lobby_closed)
	get_tree().root.add_child.call_deferred(_lobby)
	hide()


func _on_lobby_closed() -> void:
	_lobby = null
	show()


func _show_toast(msg: String) -> void:
	var lbl := GameTheme.label(msg, GameTheme.FONT_SIZE_BODY, GameTheme.GOLD)
	lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	lbl.position = Vector2(size.x / 2.0 - 200, 40)
	lbl.size = Vector2(400, 30)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(lbl)

	var tw := create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.4)
	tw.tween_callback(lbl.queue_free)
