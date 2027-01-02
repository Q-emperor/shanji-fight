extends Control

## 主界面（大厅）：参考《极之零境》的左侧菜单 + 右侧立绘风格，分页独立绘制。
## 页面层级：大厅 → 选择模式（纸上谈兵 / 山鸡往事·残卷）→ 纸上谈兵：单机/联机 → 单机小模式（或联机大厅）。
## 其余入口：图鉴（角色图鉴 / 牌意一览 / 事件合一）/ 山鸡往事（留空）/ 个人档案（单机战绩）。
## 大厅和子页面共用同一个校园流云播放器，联机房间另用 Backdrop。

const GAME_TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const ONLINE_LOBBY_SCENE := "res://scenes/ui/online_lobby.tscn"
const HOME_BUTTON := preload("res://scripts/ui/home_button.gd")

const MENU_BG_NODE := "MenuBg"
const MENU_VIDEO := preload("res://assets/campus_clouds.ogv")
const REPLAY_VIEWER := preload("res://scripts/ui/replay_viewer.gd")
const ROGUELIKE_PLAY := preload("res://scripts/ui/roguelike_play.gd")
const ROGUELIKE_LOBBY := preload("res://scripts/ui/roguelike_lobby.gd")
const RL_SKILL_CARD := preload("res://scripts/ui/roguelike_skill_card.gd")
const RL_EQUIP_CARD := preload("res://scripts/ui/roguelike_equip_card.gd")
const RL_EQUIP_CAROUSEL := preload("res://scripts/ui/roguelike_equip_carousel.gd")
const RL_BREAK_RING := preload("res://scripts/ui/roguelike_break_ring.gd")
const RL_EQUIP_RING := preload("res://scripts/ui/roguelike_equip_ring.gd")
const ROGUE_AMBIENT := preload("res://scripts/ui/roguelike_ambient.gd")
const MODE_ROGUE_BG := preload("res://assets/ui/mode_roguelike_bg.png")
const MODE_ROGUE_PORTAL := preload("res://assets/ui/rogue_portal_card.jpg")
const MODE_PAPER_PORTRAIT := preload("res://assets/ui/paper_mode_portrait.webp")
const MODE_SINGLE_ART := preload("res://assets/ui/set1_single.webp")
const MODE_ONLINE_ART := preload("res://assets/ui/set1_online.webp")
const MODE_RIPPLE_SHADER := preload("res://scripts/ui/mode_ripple.gdshader")
const MODE_PAPER_SCROLL := preload("res://scripts/ui/paper_scroll_transition.gd")
const MODE_CARD_FLIP := preload("res://scripts/ui/card_flip_transition.gd")
const RL_DATA := preload("res://scripts/roguelike/roguelike_data.gd")
const RL_STORE := preload("res://scripts/roguelike/roguelike_store.gd")
const CODEX_BG_PATH := "res://assets/ui/codex_bg.webp"
const CODEX_PAGE_KINDS := ["codex", "heroes", "card_types", "cards", "events"]
const MENU_BG_DIM := Color(0.020, 0.038, 0.060, 0.62)

## 左侧栏宽度 = 屏幕宽度 × 黄金分割的一半（0.618 / 2 ≈ 0.309）。
## 左菜单列和立绘左缘都读这一个数。
const LEFT_FRAC := 0.30901699437494745

## 单人小模式表（规则与引擎一致；key 与服务器/桌面共用）。
const MODES := [
		{"key": "identity", "label": "身份局", "sub": "5 人身份局", "bots": 4, "min_bots": 4, "fixed": false,
				"hint": "凤凰 +1 体力上限，并由凤凰先动手，仅凤凰公开，其他身份阵亡或终局揭晓。可选 5 人或 8 人。"},
		{"key": "team_open", "label": "2V2 明牌", "sub": "四人 · 身份全开", "bots": 3, "min_bots": 3, "fixed": true,
				"hint": "四家身份全部翻开，每队一名凤凰、凤凰 +1 体力上限。出牌顺序固定：一方凤凰 → 另一方凤凰 → 一方山鸡 → 另一方山鸡。任一方凤凰阵亡，对局立刻结束。"},
		{"key": "team_hidden", "label": "2V2 谜底", "sub": "四人 · 身份暗置", "bots": 3, "min_bots": 3, "fixed": true,
				"hint": "身份只对自己和队友翻开，对面两位谁是凤凰全靠自己读；凤凰没有体力加成，从血珠上看不出来。出牌顺序随机。任一方凤凰阵亡，对局立刻结束。"},
		{"key": "brawl", "label": "大乱斗", "sub": "无身份 · 各打各的", "bots": 2, "fixed": false,
				"hint": "没有身份，各打各的，最后活下来的那个人获胜。出牌顺序随机。"},
]

const BOT_COUNT_MAX := 8

## 单机备战页的卡片文案与局内说明（模式规则以 MODES 里的 hint 为准）。
const MODE_PRESENTATION := {
	"identity": {
		"grid_sub": "5 或 8 人 · 身份推理", "grid_meta": "凤凰 / 山鸡 / 小黑子 / 卷王",
		"en": "IDENTITY MODE", "tag": "经典",
		"desc": "凤凰与山鸡，找出藏在暗处的小黑子。",
		"bullets": [
			"凤凰 +1 体力上限，并由凤凰先手",
			"仅凤凰公开，其他身份阵亡或终局揭晓",
			"5 人局含 2 名小黑子，8 人局含 4 名小黑子",
		],
		"duration": "约 8-15 分钟",
	},
	"team_open": {
		"grid_sub": "四人 · 身份全开", "grid_meta": "明牌对弈 · 配合为王",
		"en": "TEAM OPEN", "tag": "2V2",
		"desc": "四家身份全开，与队友明牌配合击破对方凤凰。",
		"bullets": [
			"四家身份全部翻开，每队一名凤凰并 +1 体力上限",
			"出牌顺序固定：一方凤凰 → 另一方凤凰 → 山鸡",
			"任一方凤凰阵亡，对局立刻结束",
		],
		"duration": "约 5-10 分钟",
	},
	"team_hidden": {
		"grid_sub": "四人 · 身份暗置", "grid_meta": "暗置身份 · 猜位连携",
		"en": "TEAM HIDDEN", "tag": "2V2",
		"desc": "身份暗置，靠推理找出对面凤凰。",
		"bullets": [
			"身份只对本人和队友可见，对方凤凰全靠判断",
			"凤凰没有体力加成，体力上限相同",
			"出牌顺序随机，任一方凤凰阵亡即结束",
		],
		"duration": "约 5-10 分钟",
	},
	"brawl": {
		"grid_sub": "无身份 · 各自为战", "grid_meta": "活到最后 · 唯我独尊",
		"en": "BRAWL", "tag": "乱斗",
		"desc": "没有身份与队友，活到最后的人获胜。",
		"bullets": [
			"无身份、无阵营，所有人各自为战",
			"出牌顺序随机，落单也可能翻盘",
			"机器人数量与难度自由调整，随开随玩",
		],
		"duration": "约 4-10 分钟",
	},
}

const MODE_ALIASES := {"2v2": "team_open", "2": "team_open", "team": "team_open",
		"team_open": "team_open", "open": "team_open", "明牌": "team_open",
		"team_hidden": "team_hidden", "hidden": "team_hidden", "谜底": "team_hidden",
		"身份": "identity", "身份局": "identity", "identity": "identity",
		"乱斗": "brawl", "大乱斗": "brawl", "brawl": "brawl"}

const HERO_ORDER := {"神": 0, "星": 1, "友": 2, "蜀": 3, "魏": 4, "吴": 5}

## 牌意一览第一层的三个入口（复用 CodexHub 的三牌扇面）。
const CARD_KIND_INFO := {
	"basic": {"title": "基本牌", "en": "BASIC", "icon": "basic", "badge": "基", "type": "基本"},
	"stratagem": {"title": "锦囊牌", "en": "STRATAGEM", "icon": "stratagem", "badge": "锦", "type": "锦囊"},
	"equipment": {"title": "装备牌", "en": "EQUIPMENT", "icon": "equipment", "badge": "装", "type": "装备"},
}

## 参考界面的配色
const TEXT := Color("#e9eef5")
const TEXT_DIM := Color("#8a99a9")
const LINE := Color(0.62, 0.74, 0.84, 0.22)
const PANEL_BG := Color(0.052, 0.094, 0.135, 0.86)
const PANEL_HOVER := Color(0.085, 0.145, 0.200, 0.94)
const GOLD := Color("#f0c040")
const ORANGE := Color("#e07b2f")
const CYAN := Color("#8fd3e8")

## 左下角轮播语录与菜单简介占位。
const HOME_TIPS := [
		"巅峰产生假拥护，黄昏见证真信徒",
		"铁粉是黑的，钾粉是白的",
		"滚木滚木滚木~~~",
]
## 主页菜单悬停时右侧显示的简介；设置沿用原来的「外观与声音」。
const HOME_MENU_DESC := {
	"codex": "那么何时，才能与你们重逢",
	"history": "希望在这里，能有你们的影子",
	"profile": "你好，破局者",
	"settings": "外观与声音",
}
const HOME_TIP_INTERVAL := 5.0
const HOME_MENU_HOVER_SCALE := 1.12

var _start_screen: Control
var _menu_dim: ColorRect
var _bot_count := 4
var _difficulty := "normal"
var _mode := "identity"
var _grand_mode := "paper"

var _bot_dropdown: OptionButton
var _bot_interval_edit: LineEdit
var _bot_interval_slider: HSlider
var _bot_interval_error: Label
var _lobby: Node
var _draft: HeroDraft
var _settings: SettingsHub
var _detail_overlay: HeroDetailOverlay
var _enter_btn: Button
var _enter_btn_tween: Tween
const ENTER_BTN_BASE_OFFSETS := [-300.0, -92.0, -36.0, -34.0]
var _mode_transition_active := false
var _mode_transition_overlay: Control
var _mode_transition_blocker: Control
var _mode_transition_tween: Tween
var _debug_ripple_freeze := -1.0
var _paper_scroll_overlay: Control
var _paper_scroll_tween: Tween
var _debug_paper_scroll_freeze := -1.0
var _card_flip_layer: CanvasLayer
var _card_flip_overlay: Control
var _card_flip_tween: Tween
var _debug_card_flip_freeze := -1.0
var _pending_lobby_back_scroll := false
var _pending_lobby_back_snap: Texture2D = null

var _home: Control
var _home_avatar: PlayerAvatar
var _brand_name: Label
var _home_preview: Control
var _home_preview_icon: LobbyIcon
var _home_preview_desc: Label
var _preview_tween: Tween
var _menu_buttons: Dictionary = {}
var _tips_label: Label
var _tips_timer: Timer
var _tip_index := 0
var _page_layer: Control
var _page: Control
var _page_kind := ""
var _page_back := Callable()
var _codex_bg_tex: Texture2D
var _codex_bg_shade: GradientTexture2D
var _codex_page_tween: Tween
var _codex_exit_overlay: Control
var _codex_exit_tween: Tween
var _mode_boxes: Dictionary = {}
var _single_mode_title: Label
var _single_mode_desc: Label
var _single_detail_tag: Label
var _single_detail_en: Label
var _single_detail_bullets: VBoxContainer
var _single_detail_setting: Label
var _single_detail_duration: Label
var _codex_buttons: Dictionary = {}
var _codex_detail: VBoxContainer
var _profile_box: VBoxContainer
var _codex_hero_card: HoloCard
var _codex_hero_name_lbl: Label
var _codex_hero_meta_lbl: Label
var _codex_hero_quote_lbl: Label
var _codex_hero_skills_box: VBoxContainer
var _codex_card_entries: Dictionary = {}
var _codex_card_rows: Dictionary = {}
var _codex_card_group := ""
var _codex_card_preview: CardView
var _codex_card_title_lbl: Label
var _codex_card_meta_lbl: Label
var _codex_card_desc_lbl: Label

## 肉鸽大厅 / 仓库 / 技能预设子页。
var _rl_store_ref
var _rl_page_class := "triangle"
var _rl_page_note := ""
var _rl_page_body: VBoxContainer
var _rl_upgrade_modal_was_open := false
var _rl_skills_class := "triangle"
var _rl_skills_skills: Array = []
var _rl_skills_passives: Array = []
var _rl_skill_btns: Dictionary = {}
var _rl_base_skill_btns: Dictionary = {}
var _rl_passive_btns: Dictionary = {}
var _rl_skills_status: Label
var _rl_skills_tab := "skill"
var _rl_skills_equip_skill_box: HBoxContainer
var _rl_skills_equip_passive_box: HBoxContainer
var _rl_skills_equip_skill_title: Label
var _rl_skills_equip_passive_title: Label
var _rl_skills_list: VBoxContainer
var _rl_skills_tab_skill_btn: Button
var _rl_skills_tab_passive_btn: Button
var _rl_skills_tab_btns: Dictionary = {}
var _rl_skills_presets: Dictionary = {}
var _rl_skills_slot := 0
var _rl_skills_active_slot := 0
var _rl_skills_selected_id := ""
var _rl_skills_selected_type := "skill"
var _rl_skills_library_grid: GridContainer
var _rl_skills_presets_box: VBoxContainer
var _rl_skills_detail_card
var _rl_skills_detail_title: Label
var _rl_skills_detail_meta: Label
var _rl_skills_detail_desc: Label
var _rl_skills_detail_hint: Label
var _rl_skills_equip_btn: Button
var _rl_skills_dirty := false
var _rl_skills_editing := false
var _rl_skills_library_panel: PanelContainer
var _rl_skills_presets_panel: PanelContainer
var _rl_skills_intro: Label
var _rl_skills_edit_btn: Button
var _rl_skills_reset_btn: Button
var _rl_skills_save_btn: Button
var _rl_skills_name_edit: LineEdit
var _rl_skills_name_row: HBoxContainer
var _rl_skills_break_level := 1
var _rl_skills_passive_cap := 2
var _rl_break_note := ""
var _rl_break_cid := ""
var _rl_break_stat := "atk"
var _rl_break_focus := false
var _brk_tabs: HBoxContainer
var _brk_level_lbl: Label
var _brk_cap_lbl: Label
var _brk_shards_lbl: Label
var _brk_note_lbl: Label
var _brk_rows_box: VBoxContainer
var _brk_ring
var _brk_right_box: VBoxContainer
var _brk_up_btn: Button
var _brk_bt_btn: Button
var _brk_lack_lbl: Label
var _rl_page_enter_tween: Tween
var _rl_upgrade_cid := ""
var _rl_upgrade_uid := ""
var _rl_upgrade_slot := ""
var _rl_upgrade_note := ""
var _rl_upgrade_view := "slots"
var _rl_stash_dismantle_uid := ""
var _rl_upgrade_subtab := "train"
var _rl_upgrade_train_tab := "enhance"
var _rl_upgrade_locks: Array = []
var _rl_upgrade_preview: Dictionary = {}
var _rl_upgrade_ring: Control
var _rl_debug_pick := ""

var _gallery: Array = []


func _ready() -> void:
	name = "MainMenu"
	theme = GameTheme.tooltip_theme()
	get_window().title = GameTheme.WINDOW_TITLE
	Net.player_name = Profile.player_name
	_gallery = _sorted_heroes()
	if _gallery.is_empty():
		_gallery = [""]
	_build_background()
	_build_home()
	_build_enter_button()
	_page_layer = Control.new()
	_page_layer.name = "PageLayer"
	_page_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_page_layer.visible = false
	add_child(_page_layer)

	visibility_changed.connect(_sync_music)
	Profile.profile_changed.connect(_on_profile_changed)
	_sync_music()
	if _maybe_auto_start():
		return
	var args := OS.get_cmdline_user_args()
	if not args.has("--shot") or args.has("--intro"):
		_show_start_screen()
	_maybe_shot()


func _show_start_screen() -> void:
	_menu_dim.color.a = 0.42
	_home.hide()
	_enter_btn.hide()
	_tips_timer.stop()
	_start_screen = preload("res://scripts/ui/start_screen.gd").new()
	_start_screen.name = "StartScreen"
	add_child(_start_screen)
	_start_screen.connect("entered", _enter_home, CONNECT_ONE_SHOT)


func _enter_home() -> void:
	_menu_dim.color = MENU_BG_DIM
	if is_instance_valid(_start_screen):
		_start_screen.hide()
		_start_screen.queue_free()
	_start_screen = null
	_home.show()
	_enter_btn.show()
	_tips_timer.start()
	_grand_mode = "paper"


# ---------------------------------------------------------------------------
# 基础：背景 / 音乐 / 排序
# ---------------------------------------------------------------------------

func _sync_music() -> void:
	if visible:
		Music.play_track("menu")


func _sorted_heroes() -> Array:
	return _sorted_names(HeroData.hero_names())


func _sorted_names(names: Array) -> Array:
	var arr: Array = names.duplicate()
	arr.sort_custom(func(a, b): return _hero_sort_key(str(a)) < _hero_sort_key(str(b)))
	return arr


func _hero_sort_key(hero_name: String) -> String:
	var kingdom := str(HeroData.get_hero(hero_name).get("kingdom", ""))
	return "%s%s" % [HERO_ORDER.get(kingdom, 9), hero_name]


## 体力显示：上限高于初始时写「3/7」（初始/上限），否则只写一个数。
func _hp_text(data: Dictionary) -> String:
	var hp := int(data.get("hp", 0))
	var max_hp := int(data.get("max_hp", hp))
	if max_hp > hp:
		return "%d/%d" % [hp, max_hp]
	return str(hp)


func _build_background() -> void:
	var bg := ColorRect.new()
	bg.color = GameTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var cover := AspectRatioContainer.new()
	cover.name = MENU_BG_NODE
	cover.ratio = 1582.0 / 996.0
	cover.stretch_mode = AspectRatioContainer.STRETCH_COVER
	cover.clip_contents = true
	cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cover)

	var video := VideoStreamPlayer.new()
	video.name = "CampusClouds"
	video.expand = true
	video.stream = MENU_VIDEO
	video.volume = 0.0
	video.loop = true
	video.autoplay = true
	video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.add_child(video)
	## 进入联机房间或对局时大厅隐藏，暂停解码；返回时继续播放。
	video.visibility_changed.connect(func(): video.paused = not video.is_visible_in_tree())

	var dim := ColorRect.new()
	_menu_dim = dim
	dim.name = MENU_BG_NODE + "Dim"
	dim.color = MENU_BG_DIM
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)


# ---------------------------------------------------------------------------
# 大厅主页
# ---------------------------------------------------------------------------

func _build_home() -> void:
	_home = Control.new()
	_home.name = "Home"
	_home.set_anchors_preset(Control.PRESET_FULL_RECT)
	_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_home)

	## 左列：头像+玩家名 → 菜单 → 底部
	var margin := MarginContainer.new()
	margin.anchor_left = 0.0
	margin.anchor_right = LEFT_FRAC
	margin.anchor_top = 0.0
	margin.anchor_bottom = 1.0
	margin.offset_right = 0.0
	margin.add_theme_constant_override("margin_left", 46)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_bottom", 26)
	_home.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	margin.add_child(col)

	## 标题：玩家头像（点一下可换，放大占比）+ 玩家名称
	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation", 18)
	col.add_child(brand)
	_home_avatar = PlayerAvatar.new()
	_home_avatar.name = "HomeAvatar"
	_home_avatar.custom_minimum_size = Vector2(92, 92)
	_home_avatar.enable_click()
	_home_avatar.tooltip_text = "点击更换头像"
	_home_avatar.clicked.connect(_open_avatar_picker)
	brand.add_child(_home_avatar)
	var brand_col := VBoxContainer.new()
	brand_col.alignment = BoxContainer.ALIGNMENT_CENTER
	brand_col.add_theme_constant_override("separation", 2)
	brand_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.add_child(brand_col)
	var title := Label.new()
	title.name = "BrandName"
	title.text = Profile.player_name
	title.add_theme_font_size_override("font_size", 46)
	title.add_theme_color_override("font_color", Color("#f2f5f9"))
	# 标题按文字的自然宽度向右伸展，避免把下方菜单和分隔线一起撑宽。
	var title_slot := Control.new()
	title_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand_col.add_child(title_slot)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_slot.add_child(title)
	title_slot.custom_minimum_size.y = title.get_minimum_size().y
	title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_brand_name = title
	var title_en := Label.new()
	title_en.name = "BrandSubtitle"
	title_en.text = "破局者  ·  ID. 0001"
	title_en.add_theme_font_size_override("font_size", 13)
	title_en.add_theme_color_override("font_color", TEXT_DIM)
	title_en.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand_col.add_child(title_en)

	col.add_child(_hline(20.0, 20.0))

	## 菜单：图鉴（角色图鉴/牌意一览/事件合一）/ 山鸡往事 / 个人档案
	col.add_child(_menu_row("codex", "图鉴", "CODEX", func(): _open_codex_hub(), "MenuCodex"))
	col.add_child(_menu_row("history", "山鸡往事", "CHRONICLE", func(): _open_history_page(), "MenuHistory"))
	col.add_child(_menu_row("profile", "个人档案", "PROFILE", func(): _open_profile_page(), "MenuProfile"))
	col.add_child(_menu_row("settings", "设置", "SETTINGS", _on_open_settings, "MenuSettingsButton"))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	_tip_index = 0
	_tips_label = Label.new()
	_tips_label.name = "HomeTips"
	_tips_label.text = "Tips: " + str(HOME_TIPS[_tip_index])
	_tips_label.add_theme_font_size_override("font_size", 14)
	_tips_label.add_theme_color_override("font_color", Color(0.82, 0.88, 0.93, 0.85))
	_tips_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tips_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_tips_label)
	col.add_child(_spacer(8))

	var hint := Label.new()
	hint.text = "ENTER 开始游戏  1 图鉴  2 往事  3 档案  4 设置"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.72, 0.79, 0.86, 0.65))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(hint)

	var quit := _ghost_button("退出游戏", func(): get_tree().quit())
	quit.name = "MenuQuit"
	quit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	quit.custom_minimum_size = Vector2(120, 34)
	col.add_child(_spacer(10))
	col.add_child(quit)

	_build_home_preview()
	_start_tips_timer()


## 右侧悬停预览：放大后的图标 + 简介（鼠标不在菜单上时淡出隐藏）。
func _build_home_preview() -> void:
	_home_preview = Control.new()
	_home_preview.name = "HomeMenuPreview"
	_home_preview.anchor_left = LEFT_FRAC
	_home_preview.anchor_right = 1.0
	_home_preview.anchor_top = 0.08
	_home_preview.anchor_bottom = 0.88
	_home_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home_preview.modulate.a = 0.0
	_home_preview.visible = false
	_home.add_child(_home_preview)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home_preview.add_child(center)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 18)
	box.custom_minimum_size = Vector2(460, 0)
	center.add_child(box)

	_home_preview_icon = LobbyIcon.new()
	_home_preview_icon.name = "HomeMenuPreviewIcon"
	_home_preview_icon.stroke_width = 6.8
	_home_preview_icon.custom_minimum_size = Vector2(400, 400)
	_home_preview_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_home_preview_icon.setup("history", Color(0.93, 0.96, 1.0, 0.95))
	box.add_child(_home_preview_icon)

	_home_preview_desc = Label.new()
	_home_preview_desc.name = "HomeMenuPreviewDesc"
	_home_preview_desc.text = ""
	_home_preview_desc.add_theme_font_size_override("font_size", 21)
	_home_preview_desc.add_theme_color_override("font_color", Color(0.93, 0.96, 1.0, 0.88))
	_home_preview_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_home_preview_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_home_preview_desc.custom_minimum_size = Vector2(460, 0)
	_home_preview_desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_home_preview_desc)


func _leave_roguelike_to_modes() -> void:
	if _mode_transition_active:
		return
	_transition_to_mode("mode_select", Vector2(size.x - 150.0, 46.0))


func _start_tips_timer() -> void:
	if _tips_timer != null and is_instance_valid(_tips_timer):
		return
	_tips_timer = Timer.new()
	_tips_timer.name = "TipsTimer"
	_tips_timer.wait_time = HOME_TIP_INTERVAL
	_tips_timer.one_shot = false
	_tips_timer.timeout.connect(_rotate_home_tip)
	add_child(_tips_timer)
	_tips_timer.start()


func _rotate_home_tip() -> void:
	if _tips_label == null or not is_instance_valid(_tips_label):
		return
	if HOME_TIPS.size() <= 1:
		_tip_index = 0
	else:
		var next := _tip_index
		while next == _tip_index:
			next = randi_range(0, HOME_TIPS.size() - 1)
		_tip_index = next
	_tips_label.text = "Tips: " + str(HOME_TIPS[_tip_index])


func _show_home_preview(kind: String) -> void:
	if _home_preview == null or not is_instance_valid(_home_preview):
		return
	if _home_preview_icon != null and is_instance_valid(_home_preview_icon):
		_home_preview_icon.setup(kind, Color(0.93, 0.96, 1.0, 0.95))
	if _home_preview_desc != null and is_instance_valid(_home_preview_desc):
		_home_preview_desc.text = String(HOME_MENU_DESC.get(kind, ""))
	_home_preview.visible = true
	if _preview_tween != null and _preview_tween.is_valid():
		_preview_tween.kill()
	_preview_tween = create_tween()
	_preview_tween.tween_property(_home_preview, "modulate:a", 1.0, 0.15)


func _hide_home_preview() -> void:
	if _home_preview == null or not is_instance_valid(_home_preview):
		return
	if _preview_tween != null and _preview_tween.is_valid():
		_preview_tween.kill()
	_preview_tween = create_tween()
	_preview_tween.tween_property(_home_preview, "modulate:a", 0.0, 0.12)
	_preview_tween.tween_callback(func():
		if is_instance_valid(_home_preview):
			_home_preview.visible = false)


func _on_menu_hover_in(btn: Button, kind: String) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	_show_home_preview(kind)
	var row: Control = btn.get_meta("row", false) as Control
	if row == null or not is_instance_valid(row):
		return
	row.pivot_offset = row.size * 0.5
	_tween_menu_row(row, Vector2(HOME_MENU_HOVER_SCALE, HOME_MENU_HOVER_SCALE), 0.15)


func _on_menu_hover_out(btn: Button) -> void:
	_hide_home_preview()
	if btn == null or not is_instance_valid(btn):
		return
	var row: Control = btn.get_meta("row", false) as Control
	if row == null or not is_instance_valid(row):
		return
	_tween_menu_row(row, Vector2.ONE, 0.14)


func _tween_menu_row(row: Control, target: Vector2, dur: float) -> void:
	var old = row.get_meta("_hover_tw", false)
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var tw := row.create_tween()
	row.set_meta("_hover_tw", tw)
	tw.tween_property(row, "scale", target, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _reset_home_hover() -> void:
	if _preview_tween != null and _preview_tween.is_valid():
		_preview_tween.kill()
	if _home_preview != null and is_instance_valid(_home_preview):
		_home_preview.visible = false
		_home_preview.modulate.a = 0.0
	for b in _menu_buttons.values():
		if b == null or not is_instance_valid(b):
			continue
		var row: Control = (b as Button).get_meta("row", false) as Control
		if row == null or not is_instance_valid(row):
			continue
		var old = row.get_meta("_hover_tw", false)
		if old is Tween and (old as Tween).is_valid():
			(old as Tween).kill()
		row.scale = Vector2.ONE


## 点左上角头像：弹头像选择器；选了会在 Profile 里落盘。
func _open_avatar_picker() -> void:
	Sfx.play("keypress")
	var picker := AvatarPicker.popup(self)
	picker.closed.connect(func(): pass)


func _build_enter_button() -> void:
	_enter_btn = Button.new()
	_enter_btn.name = "EnterBattleButton"
	_enter_btn.text = "开始游戏  ▶"
	_enter_btn.add_theme_font_size_override("font_size", 20)
	_enter_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_enter_btn.offset_left = ENTER_BTN_BASE_OFFSETS[0]
	_enter_btn.offset_top = ENTER_BTN_BASE_OFFSETS[1]
	_enter_btn.offset_right = ENTER_BTN_BASE_OFFSETS[2]
	_enter_btn.offset_bottom = ENTER_BTN_BASE_OFFSETS[3]
	var normal := _flat_box(Color(0.10, 0.20, 0.27, 0.92), GOLD, 1)
	var hover := _flat_box(Color(0.14, 0.27, 0.35, 0.98), GOLD.lightened(0.1), 1)
	var pressed := _flat_box(Color(0.07, 0.15, 0.21, 0.98), GOLD, 1)
	_enter_btn.add_theme_stylebox_override("normal", normal)
	_enter_btn.add_theme_stylebox_override("hover", hover)
	_enter_btn.add_theme_stylebox_override("pressed", pressed)
	_enter_btn.add_theme_color_override("font_color", GOLD)
	_enter_btn.add_theme_color_override("font_hover_color", Color("#fff3c4"))
	_enter_btn.add_theme_color_override("font_pressed_color", GOLD)
	_enter_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	GameTheme.attach_click_fx(_enter_btn)
	_enter_btn.pressed.connect(func():
		Sfx.play("keypress")
		_open_mode_select_page())
	add_child(_enter_btn)


func _menu_row(kind: String, title: String, en: String, on_press: Callable, node_name: String) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 88)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	## 菜单项只保留悬停/按下时的放大反馈，不再铺一层白色底板。
	var empty := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty)
	btn.add_theme_stylebox_override("hover", empty)
	btn.add_theme_stylebox_override("pressed", empty)
	GameTheme.attach_click_fx(btn)
	btn.pressed.connect(func():
		Sfx.play("keypress")
		on_press.call())

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 4.0
	row.offset_right = 14.0
	row.add_theme_constant_override("separation", 16)
	btn.add_child(row)
	btn.set_meta("row", row)
	btn.set_meta("kind", kind)
	btn.set_meta("title", title)
	_menu_buttons[kind] = btn
	btn.mouse_entered.connect(func(): _on_menu_hover_in(btn, kind))
	btn.mouse_exited.connect(func(): _on_menu_hover_out(btn))

	var icon := LobbyIcon.new()
	icon.setup(kind, Color(0.86, 0.90, 0.95))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.alignment = BoxContainer.ALIGNMENT_CENTER
	text_col.add_theme_constant_override("separation", 1)
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text_col)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 23)
	t.add_theme_color_override("font_color", TEXT)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(t)
	var e := Label.new()
	e.text = en
	e.add_theme_font_size_override("font_size", 11)
	e.add_theme_color_override("font_color", TEXT_DIM)
	e.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(e)

	var arrow := Label.new()
	arrow.text = "›"
	arrow.add_theme_font_size_override("font_size", 24)
	arrow.add_theme_color_override("font_color", Color(0.8, 0.86, 0.92, 0.7))
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(arrow)

	var line := ColorRect.new()
	line.color = LINE
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.anchor_left = 0.0
	line.anchor_right = 1.0
	line.anchor_top = 1.0
	line.anchor_bottom = 1.0
	line.offset_top = -1.0
	btn.add_child(line)
	return btn


# ---------------------------------------------------------------------------
# 通用样式件
# ---------------------------------------------------------------------------

func _flat_box(bg: Color, border: Color, border_w: int = 1, radius: int = 2) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_w)
	box.set_corner_radius_all(radius)
	box.content_margin_left = 18
	box.content_margin_right = 18
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	return box


func _panel_box(active: bool = false, hover: bool = false) -> StyleBoxFlat:
	var bg := PANEL_HOVER if hover else PANEL_BG
	var border := GOLD if active else LINE
	var w := 2 if active else 1
	return _flat_box(bg, border, w, 3)


func _hline(top: float, bottom: float) -> Control:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", int(top))
	m.add_theme_constant_override("margin_bottom", int(bottom))
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var line := ColorRect.new()
	line.color = LINE
	line.custom_minimum_size = Vector2(0, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(line)
	return m


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _ghost_button(text: String, on_press: Callable, font_size: int = 14) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", TEXT)
	btn.add_theme_color_override("font_hover_color", GOLD)
	btn.add_theme_color_override("font_pressed_color", GOLD)
	var n := _flat_box(Color(0.06, 0.10, 0.14, 0.55), LINE, 1)
	var h := _flat_box(Color(0.10, 0.16, 0.21, 0.80), GOLD, 1)
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	GameTheme.attach_click_fx(btn)
	btn.pressed.connect(func():
		Sfx.play("keypress")
		on_press.call())
	return btn


func _nav_button(text: String, on_press: Callable) -> Button:
	return _ghost_button(text, on_press, 15)


func _section_title(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", CYAN)
	return lbl


# ---------------------------------------------------------------------------
# 分页框架：每层独立绘制，页头「‹ 返回 ESC 标题 EN」
# ---------------------------------------------------------------------------

func _is_codex_page_kind(kind: String) -> bool:
	return CODEX_PAGE_KINDS.has(kind)


func _codex_bg_texture() -> Texture2D:
	if _codex_bg_tex == null and ResourceLoader.exists(CODEX_BG_PATH):
		_codex_bg_tex = load(CODEX_BG_PATH) as Texture2D
	return _codex_bg_tex


func _codex_bg_shade_texture() -> Texture2D:
	if _codex_bg_shade == null:
		var grad := Gradient.new()
		grad.offsets = PackedFloat32Array([0.0, 0.18, 0.40, 0.58, 0.78, 1.0])
		grad.colors = PackedColorArray([
			Color(0.012, 0.024, 0.040, 0.88),
			Color(0.012, 0.024, 0.040, 0.42),
			Color(0.012, 0.024, 0.040, 0.26),
			Color(0.012, 0.024, 0.040, 0.50),
			Color(0.012, 0.024, 0.040, 0.82),
			Color(0.012, 0.024, 0.040, 0.95),
		])
		var tex := GradientTexture2D.new()
		tex.gradient = grad
		tex.width = 8
		tex.height = 256
		tex.fill_from = Vector2(0.0, 0.0)
		tex.fill_to = Vector2(0.0, 1.0)
		_codex_bg_shade = tex
	return _codex_bg_shade


func _build_codex_bg(page: Control) -> TextureRect:
	var bg := TextureRect.new()
	bg.name = "CodexBg"
	bg.texture = _codex_bg_texture()
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(bg)
	var tint := ColorRect.new()
	tint.name = "CodexBgTint"
	tint.color = Color(0.018, 0.032, 0.050, 0.28)
	tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(tint)
	var shade := TextureRect.new()
	shade.name = "CodexBgShade"
	shade.texture = _codex_bg_shade_texture()
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_child(shade)
	return bg


func _build_codex_bottom_nav(back_label: String, on_back: Callable) -> void:
	var nav := HBoxContainer.new()
	nav.name = "CodexBottomNav"
	nav.anchor_left = 0.0
	nav.anchor_top = 1.0
	nav.anchor_right = 0.0
	nav.anchor_bottom = 1.0
	nav.offset_left = 44.0
	nav.offset_top = -66.0
	nav.offset_right = 400.0
	nav.offset_bottom = -24.0
	nav.alignment = BoxContainer.ALIGNMENT_BEGIN
	nav.add_theme_constant_override("separation", 12)
	nav.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := _nav_button("‹ " + back_label, func():
		Sfx.play("keypress")
		on_back.call())
	back.name = "PageBack"
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nav.add_child(back)
	var esc := Label.new()
	esc.text = "ESC"
	esc.add_theme_font_size_override("font_size", 10)
	esc.add_theme_color_override("font_color", Color(0.72, 0.79, 0.86, 0.62))
	esc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nav.add_child(esc)
	_page.add_child(nav)


func _start_codex_bg_motion(bg: TextureRect) -> void:
	await get_tree().process_frame
	if not is_instance_valid(bg) or bg.get_parent() != _page:
		return
	bg.pivot_offset = bg.size * 0.5
	bg.scale = Vector2(1.055, 1.055)
	var tw := bg.create_tween()
	tw.tween_property(bg, "scale", Vector2.ONE, 1.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _play_codex_page_in(prev_codex: bool, margin: MarginContainer, bg: TextureRect) -> void:
	if _page == null or not is_instance_valid(_page):
		return
	if _codex_page_tween != null and _codex_page_tween.is_valid():
		_codex_page_tween.kill()
	_codex_page_tween = create_tween()
	_codex_page_tween.set_parallel(true)
	if not prev_codex:
		_page.modulate.a = 0.0
		_codex_page_tween.tween_property(_page, "modulate:a", 1.0, 0.42) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		if bg != null:
			call_deferred("_start_codex_bg_motion", bg)
	margin.offset_top = 14.0
	margin.offset_bottom = 14.0
	margin.modulate.a = 0.0
	_codex_page_tween.tween_property(margin, "offset_top", 0.0, 0.32) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).set_delay(0.04)
	_codex_page_tween.tween_property(margin, "offset_bottom", 0.0, 0.32) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT).set_delay(0.04)
	_codex_page_tween.tween_property(margin, "modulate:a", 1.0, 0.30).set_delay(0.04)


func _make_page(kind: String, title: String, en: String, back_label: String,
		on_back: Callable) -> VBoxContainer:
	var prev_codex := _is_codex_page_kind(_page_kind)
	var codex_page := _is_codex_page_kind(kind)
	if _codex_exit_overlay != null and is_instance_valid(_codex_exit_overlay):
		_codex_exit_overlay.queue_free()
		_codex_exit_overlay = null
	if _codex_exit_tween != null and _codex_exit_tween.is_valid():
		_codex_exit_tween.kill()
		_codex_exit_tween = null
	_clear_page()
	_reset_home_hover()
	_page_kind = kind
	_page_back = on_back
	_home.visible = false
	_enter_btn.visible = false
	_page_layer.visible = true

	_page = Control.new()
	_page.name = "Page_" + kind
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page_layer.add_child(_page)

	var bg_node: TextureRect = null
	var rl_page := kind == "roguelike" or kind.begins_with("rl_")
	if codex_page:
		bg_node = _build_codex_bg(_page)
	else:
		var overlay := ColorRect.new()
		overlay.color = Color(0.018, 0.032, 0.050, 0.90)
		overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_page.add_child(overlay)
		if rl_page:
			var ambient := ROGUE_AMBIENT.new()
			ambient.name = "RogueAmbient"
			_page.add_child(ambient)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 44)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_right", 44)
	margin.add_theme_constant_override("margin_bottom", 74 if codex_page else 26)
	_page.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	root.add_child(header)
	if not codex_page:
		var back := _nav_button("‹ " + back_label, func():
			Sfx.play("keypress")
			on_back.call())
		back.name = "PageBack"
		header.add_child(back)
		var esc := Label.new()
		esc.text = "ESC"
		esc.add_theme_font_size_override("font_size", 10)
		esc.add_theme_color_override("font_color", Color(0.72, 0.79, 0.86, 0.55))
		esc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(esc)
	var title_lbl := Label.new()
	title_lbl.text = title
	title_lbl.add_theme_font_size_override("font_size", 34)
	title_lbl.add_theme_color_override("font_color", Color("#f2f5f9"))
	if codex_page:
		title_lbl.add_theme_color_override("font_outline_color", Color(0.010, 0.020, 0.034, 0.92))
		title_lbl.add_theme_constant_override("outline_size", 6)
	header.add_child(title_lbl)
	var en_lbl := Label.new()
	en_lbl.text = en
	en_lbl.add_theme_font_size_override("font_size", 11)
	en_lbl.add_theme_color_override("font_color", TEXT_DIM)
	if codex_page:
		en_lbl.add_theme_color_override("font_outline_color", Color(0.010, 0.020, 0.034, 0.88))
		en_lbl.add_theme_constant_override("outline_size", 4)
	en_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(en_lbl)
	var header_spacer := Control.new()
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_spacer)
	var home_btn: Button = HOME_BUTTON.new()
	home_btn.name = "PageHome"
	home_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	home_btn.pressed.connect(func():
		Sfx.play("keypress")
		_return_to_hall())
	header.add_child(home_btn)

	var line := ColorRect.new()
	line.color = LINE
	line.custom_minimum_size = Vector2(0, 1)
	root.add_child(line)

	var body := VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)
	_rl_page_body = body
	if codex_page:
		_build_codex_bottom_nav(back_label, on_back)
		_play_codex_page_in(prev_codex, margin, bg_node)
	elif rl_page:
		_play_rl_page_enter(margin)
	return body


func _rl_remove_upgrade_modal() -> bool:
	var had := false
	if _page != null and is_instance_valid(_page):
		for child in _page.get_children():
			if String(child.name) == "RlUpgradeDetailModal":
				_page.remove_child(child)
				child.queue_free()
				had = true
	_rl_upgrade_ring = null
	return had


## 同一页面内的选项切换只重建 body，不销毁整页、不重播整页入场动画，避免闪屏。
func _rl_begin_in_place_refresh(kind: String) -> VBoxContainer:
	if _page_kind != kind or _rl_page_body == null or not is_instance_valid(_rl_page_body):
		return null
	if kind == "rl_upgrade":
		_rl_upgrade_modal_was_open = _rl_remove_upgrade_modal()
	else:
		_rl_upgrade_modal_was_open = false
	for child in _rl_page_body.get_children():
		_rl_page_body.remove_child(child)
		child.queue_free()
	return _rl_page_body


func _play_rl_page_enter(margin: MarginContainer) -> void:
	if _page == null or not is_instance_valid(_page):
		return
	if _rl_page_enter_tween != null and _rl_page_enter_tween.is_valid():
		_rl_page_enter_tween.kill()
	margin.modulate.a = 0.0
	margin.offset_top = 42.0
	margin.offset_bottom = 30.0
	_rl_page_enter_tween = create_tween()
	_rl_page_enter_tween.set_parallel(true)
	_rl_page_enter_tween.tween_property(margin, "modulate:a", 1.0, 0.48) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_rl_page_enter_tween.tween_property(margin, "offset_top", 0.0, 0.58) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_rl_page_enter_tween.tween_property(margin, "offset_bottom", 0.0, 0.58) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _clear_page() -> void:
	if _codex_page_tween != null and _codex_page_tween.is_valid():
		_codex_page_tween.kill()
	_codex_page_tween = null
	if _rl_page_enter_tween != null and _rl_page_enter_tween.is_valid():
		_rl_page_enter_tween.kill()
	_rl_page_enter_tween = null
	_brk_tabs = null
	_brk_level_lbl = null
	_brk_cap_lbl = null
	_brk_shards_lbl = null
	_brk_note_lbl = null
	_brk_rows_box = null
	_brk_ring = null
	_brk_right_box = null
	_brk_up_btn = null
	_brk_bt_btn = null
	_brk_lack_lbl = null
	_rl_upgrade_ring = null
	_rl_page_body = null
	_rl_upgrade_modal_was_open = false
	_mode_boxes.clear()
	_single_mode_title = null
	_single_mode_desc = null
	_single_detail_tag = null
	_single_detail_en = null
	_single_detail_bullets = null
	_single_detail_setting = null
	_single_detail_duration = null
	_codex_buttons.clear()
	_codex_detail = null
	_profile_box = null
	_codex_hero_card = null
	_codex_hero_name_lbl = null
	_codex_hero_meta_lbl = null
	_codex_hero_quote_lbl = null
	_codex_hero_skills_box = null
	_codex_card_entries.clear()
	_codex_card_rows.clear()
	_codex_card_group = ""
	_codex_card_preview = null
	_codex_card_title_lbl = null
	_codex_card_meta_lbl = null
	_codex_card_desc_lbl = null
	_bot_dropdown = null
	_bot_interval_edit = null
	_bot_interval_slider = null
	_bot_interval_error = null
	_page_kind = ""
	_page_back = Callable()
	_page = null
	if _page_layer != null:
		for child in _page_layer.get_children():
			child.queue_free()
		_page_layer.visible = false
	if _home != null:
		_home.visible = true
	if _enter_btn != null:
		_enter_btn.visible = true


func _close_page() -> void:
	if _is_codex_page_kind(_page_kind):
		_play_codex_exit_snapshot()
	_clear_page()


## 退回大厅时留一张图鉴页快照，向左下角收拢淡出。
func _play_codex_exit_snapshot() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var vp := get_viewport()
	if vp == null:
		return
	var vtex := vp.get_texture()
	if vtex == null:
		return
	var img := vtex.get_image()
	if img == null or img.is_empty():
		return
	if _codex_exit_overlay != null and is_instance_valid(_codex_exit_overlay):
		_codex_exit_overlay.queue_free()
		_codex_exit_overlay = null
	if _codex_exit_tween != null and _codex_exit_tween.is_valid():
		_codex_exit_tween.kill()
		_codex_exit_tween = null
	var overlay := TextureRect.new()
	overlay.name = "CodexExitSnapshot"
	overlay.texture = ImageTexture.create_from_image(img)
	overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	overlay.stretch_mode = TextureRect.STRETCH_SCALE
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.z_index = 100
	overlay.pivot_offset = Vector2(0.0, size.y)
	add_child(overlay)
	_codex_exit_overlay = overlay
	_codex_exit_tween = create_tween()
	_codex_exit_tween.set_parallel(true)
	_codex_exit_tween.tween_property(overlay, "position", Vector2(-170.0, 120.0), 0.42) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_codex_exit_tween.tween_property(overlay, "scale", Vector2(0.80, 0.80), 0.42) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_codex_exit_tween.tween_property(overlay, "modulate:a", 0.0, 0.26).set_delay(0.16)
	_codex_exit_tween.chain().tween_callback(func():
		if is_instance_valid(overlay):
			overlay.queue_free()
		if _codex_exit_overlay == overlay:
			_codex_exit_overlay = null)


func _on_page_back() -> void:
	if _page_kind == "" or _mode_transition_active:
		return
	if _page_back.is_valid():
		_page_back.call()


## 各层页头右上角的房子按钮：无论在哪一层页面，都直接回主大厅。
func _return_to_hall() -> void:
	if _mode_transition_active or _page_kind == "":
		return
	_grand_mode = "paper"
	_close_page()


# ---------------------------------------------------------------------------
# 页面：大模式 → 单机/联机 → 单机小模式
# ---------------------------------------------------------------------------

func _rl_store():
	if _rl_store_ref == null:
		_rl_store_ref = RL_STORE.new()
	return _rl_store_ref


func _open_roguelike_lobby_page() -> void:
	_clear_page()
	_reset_home_hover()
	_rl_page_note = ""
	_grand_mode = "grand_2"
	_page_kind = "roguelike_lobby"
	_page_back = _leave_roguelike_to_modes
	_home.visible = false
	_enter_btn.visible = false
	_page_layer.visible = true
	_page = Control.new()
	_page.name = "Page_roguelike_lobby"
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page_layer.add_child(_page)
	var bg := TextureRect.new()
	bg.name = "RogueLobbyBg"
	bg.texture = MODE_ROGUE_BG
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(bg)
	var bg_shade := ColorRect.new()
	bg_shade.name = "RogueLobbyShade"
	bg_shade.color = Color(0.012, 0.022, 0.036, 0.16)
	bg_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(bg_shade)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.34, 0.62])
	grad.colors = PackedColorArray([
		Color(0.010, 0.020, 0.032, 0.88),
		Color(0.010, 0.020, 0.032, 0.42),
		Color(0.010, 0.020, 0.032, 0.0),
	])
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.width = 256
	gtex.height = 4
	gtex.fill_from = Vector2(0.0, 0.0)
	gtex.fill_to = Vector2(1.0, 0.0)
	var left_shade := TextureRect.new()
	left_shade.name = "RogueLobbyLeftShade"
	left_shade.texture = gtex
	left_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	left_shade.stretch_mode = TextureRect.STRETCH_SCALE
	left_shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	left_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(left_shade)
	var ambient := ROGUE_AMBIENT.new()
	ambient.name = "RogueLobbyAmbient"
	_page.add_child(ambient)
	_page.move_child(ambient, left_shade.get_index())
	var lobby: Control = ROGUELIKE_LOBBY.new()
	lobby.name = "RoguelikeLobby"
	lobby.set_anchors_preset(Control.PRESET_FULL_RECT)
	lobby.set("store", _rl_store())
	lobby.start_requested.connect(_open_roguelike_page)
	lobby.open_stash.connect(func(): _open_roguelike_stash_page(_rl_page_class))
	lobby.open_skills.connect(func(): _open_roguelike_skills_page(_rl_page_class))
	lobby.open_upgrade.connect(_open_roguelike_upgrade_page)
	lobby.open_breakthrough.connect(_open_roguelike_break_page)
	lobby.return_requested.connect(_leave_roguelike_to_modes)
	lobby.home_requested.connect(_return_to_hall)
	_page.add_child(lobby)
	if lobby.has_method("play_intro"):
		lobby.call("play_intro")
	_play_lobby_enter(lobby)


func _play_lobby_enter(lobby: Control) -> void:
	if _rl_page_enter_tween != null and _rl_page_enter_tween.is_valid():
		_rl_page_enter_tween.kill()
	if lobby == null or not is_instance_valid(lobby):
		return
	lobby.modulate.a = 0.0
	lobby.position = Vector2(28.0, 18.0)
	_rl_page_enter_tween = create_tween()
	_rl_page_enter_tween.set_parallel(true)
	_rl_page_enter_tween.tween_property(lobby, "modulate:a", 1.0, 0.55) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_rl_page_enter_tween.tween_property(lobby, "position", Vector2.ZERO, 0.64) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _transition_to_mode(target: String, origin: Vector2) -> void:
	if _mode_transition_active:
		return
	if target == "paper" and _page_kind == "":
		return
	if target == "grand_2" and _page_kind == "roguelike_lobby":
		return
	if target == "mode_select" and _page_kind == "mode_select":
		return
	_mode_transition_active = true
	var blocker := Control.new()
	blocker.name = "ModeTransitionBlocker"
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(blocker)
	_mode_transition_blocker = blocker

	var snap_img: Image = null
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
	else:
		await RenderingServer.frame_post_draw
		if is_inside_tree():
			var vtex := get_viewport().get_texture()
			if vtex != null:
				snap_img = vtex.get_image()
	if not is_inside_tree():
		return

	var target_content: Control = null
	if target == "grand_2":
		_grand_mode = "grand_2"
		_open_roguelike_lobby_page()
		target_content = _page_layer
		if _page != null and is_instance_valid(_page):
			_page.position = Vector2(0.0, 16.0)
		if _page_layer != null:
			_page_layer.modulate.a = 0.0
	elif target == "mode_select":
		_open_mode_select_page()
		target_content = _page_layer
		if _page != null and is_instance_valid(_page):
			_page.position = Vector2(0.0, 16.0)
		if _page_layer != null:
			_page_layer.modulate.a = 0.0
	else:
		_grand_mode = "paper"
		_close_page()
		target_content = _home
		if _home != null:
			_home.position = Vector2(0.0, 12.0)
			_home.modulate.a = 0.0
		if _enter_btn != null:
			_enter_btn.modulate.a = 0.0

	var overlay := ColorRect.new()
	overlay.name = "ModeRippleOverlay"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.color = Color.WHITE
	add_child(overlay)
	_mode_transition_overlay = overlay
	var use_snapshot := snap_img != null and not snap_img.is_empty()
	var mat: ShaderMaterial = null
	if use_snapshot:
		mat = ShaderMaterial.new()
		mat.shader = MODE_RIPPLE_SHADER
		mat.set_shader_parameter("snapshot", ImageTexture.create_from_image(snap_img))
		mat.set_shader_parameter("progress", 0.0)
		mat.set_shader_parameter("center", Vector2(clampf(origin.x / maxf(size.x, 1.0), 0.0, 1.0),
				clampf(origin.y / maxf(size.y, 1.0), 0.0, 1.0)))
		mat.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))
		mat.set_shader_parameter("gold", GOLD)
		mat.set_shader_parameter("jade", CYAN)
		overlay.material = mat
	else:
		overlay.color = Color(0.02, 0.038, 0.06, 1.0)

	if _debug_ripple_freeze >= 0.0:
		if mat != null:
			mat.set_shader_parameter("progress", _debug_ripple_freeze)
		if target_content != null:
			target_content.modulate.a = 1.0
		if _home != null:
			_home.position = Vector2.ZERO
			_home.modulate.a = 1.0
		if _enter_btn != null:
			_enter_btn.modulate.a = 1.0
		if _page != null and is_instance_valid(_page):
			_page.position = Vector2.ZERO
		return

	if _mode_transition_tween != null and _mode_transition_tween.is_valid():
		_mode_transition_tween.kill()
	_mode_transition_tween = create_tween()
	_mode_transition_tween.set_parallel(true)
	if mat != null:
		_mode_transition_tween.tween_method(func(v: float): mat.set_shader_parameter("progress", v),
				0.0, 1.0, 0.95).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	else:
		_mode_transition_tween.tween_property(overlay, "modulate:a", 0.0, 0.5) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if target_content != null:
		_mode_transition_tween.tween_property(target_content, "modulate:a", 1.0, 0.72) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if (target == "grand_2" or target == "mode_select") and _page != null and is_instance_valid(_page):
		_mode_transition_tween.tween_property(_page, "position", Vector2.ZERO, 0.75) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	elif target == "paper" and _home != null:
		_mode_transition_tween.tween_property(_home, "position", Vector2.ZERO, 0.65) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if target == "paper" and _enter_btn != null:
		_mode_transition_tween.tween_property(_enter_btn, "modulate:a", 1.0, 0.55) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_mode_transition_tween.chain().tween_callback(_finish_mode_transition)


func _finish_mode_transition() -> void:
	if _mode_transition_overlay != null and is_instance_valid(_mode_transition_overlay):
		_mode_transition_overlay.queue_free()
	if _mode_transition_blocker != null and is_instance_valid(_mode_transition_blocker):
		_mode_transition_blocker.queue_free()
	_mode_transition_overlay = null
	_mode_transition_blocker = null
	_mode_transition_tween = null
	if _home != null:
		_home.modulate.a = 1.0
		_home.position = Vector2.ZERO
	if _enter_btn != null:
		_enter_btn.modulate.a = 1.0
	if _page_layer != null:
		_page_layer.modulate.a = 1.0
	if _page != null and is_instance_valid(_page):
		_page.position = Vector2.ZERO
	_mode_transition_active = false


func _open_roguelike_page() -> void:
	var body := _make_page("roguelike", "山鸡往事·残卷", "ROGUELIKE · 残卷", "肉鸽大厅", _open_roguelike_lobby_page)
	var play := ROGUELIKE_PLAY.new()
	play.name = "RoguelikePlay"
	play.set("store", _rl_store())
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(play)


func _rl_class_tabs(prefix: String, current: String, on_pick: Callable) -> HBoxContainer:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	for cls in RL_DATA.CLASSES:
		var cid := String(cls.get("id", ""))
		var btn := GameTheme.make_button(String(cls.get("name", cid)),
				Color("#445f3c") if cid == current else Color("#243247"), 15, 22)
		btn.name = prefix + "_" + cid
		btn.pressed.connect(func():
			Sfx.play("keypress")
			on_pick.call(cid))
		tabs.add_child(btn)
	return tabs


func _rl_item_title(item: Dictionary) -> String:
	var level := RL_DATA.enhance_level(item)
	var suffix := " +%d" % level if level > 0 else ""
	return "[%s] %s%s" % [String(item.get("rarity_name", "白")), String(item.get("name", "?")), suffix]


func _rl_item_color(item: Dictionary) -> Color:
	return Color(String(item.get("color", "e8eef5")))


func _rl_item_summary(item: Dictionary) -> String:
	var parts: Array = []
	var entries: Array = RL_DATA.item_stat_entries(item)
	if not entries.is_empty():
		var e: Dictionary = entries[0]
		parts.append("主 " + RL_DATA.stat_value_text(String(e.get("stat", "")), float(e.get("value", 0.0))))
	var sub: Dictionary = item.get("sub", {})
	if not sub.is_empty():
		parts.append("副 " + RL_DATA.stat_value_text(String(sub.get("stat", "")), float(sub.get("value", 0.0))))
	var subs: Array = item.get("subs", [])
	parts.append("子 %d" % subs.size())
	return "  ｜  ".join(PackedStringArray(parts))


func _rl_equipped_map(loadout: Dictionary, items: Array) -> Dictionary:
	var by_uid: Dictionary = {}
	for it in items:
		if it is Dictionary:
			by_uid[String((it as Dictionary).get("uid", ""))] = it
	var used: Dictionary = {}
	for cid_raw in loadout.keys():
		var cid := String(cid_raw)
		var slots = loadout[cid_raw]
		if not (slots is Dictionary):
			continue
		for slot_raw in (slots as Dictionary).keys():
			var slot := String(slot_raw)
			var uid := String((slots as Dictionary)[slot_raw])
			if uid != "":
				used[uid] = {"class_id": cid, "slot": slot}
	return used


func _rl_save_loadout_slot(cid: String, slot: String, uid: String) -> bool:
	var store = _rl_store()
	var loadout: Dictionary = store.load_loadout()
	if uid != "":
		for cc in loadout.keys():
			var slots = loadout[cc]
			if not (slots is Dictionary):
				continue
			for sl in (slots as Dictionary).keys():
				if String((slots as Dictionary)[sl]) == uid:
					(slots as Dictionary).erase(sl)
			if (slots as Dictionary).is_empty():
				loadout.erase(cc)
		if not loadout.has(cid) or not (loadout[cid] is Dictionary):
			loadout[cid] = {}
		(loadout[cid] as Dictionary)[slot] = uid
	else:
		if loadout.has(cid) and loadout[cid] is Dictionary:
			(loadout[cid] as Dictionary).erase(slot)
			if (loadout[cid] as Dictionary).is_empty():
				loadout.erase(cid)
	return bool(store.save_loadout(loadout))


func _rl_close_slot_picker() -> void:
	if not is_instance_valid(_page):
		return
	var old := (_page as Control).get_node_or_null("RlSlotPicker")
	if old != null:
		var parent := old.get_parent()
		if parent != null:
			parent.remove_child(old)
		old.queue_free()


func _rl_picker_take(cid: String, slot: String, uid: String, refresh: Callable, dim: Node) -> void:
	_rl_save_loadout_slot(cid, slot, uid)
	if is_instance_valid(dim):
		dim.queue_free()
	if refresh.is_valid():
		refresh.call()


func _rl_open_slot_picker(cid: String, slot: String, refresh: Callable) -> void:
	if not is_instance_valid(_page):
		return
	_rl_close_slot_picker()
	var page := _page as Control
	var store = _rl_store()
	var items: Array = store.load_items()
	var loadout: Dictionary = store.load_loadout()
	var cur_slots: Dictionary = loadout.get(cid, {}) if loadout.get(cid, {}) is Dictionary else {}
	var cur_uid := String(cur_slots.get(slot, ""))
	var used: Dictionary = _rl_equipped_map(loadout, items)
	var compatible: Array = []
	for it in items:
		if it is Dictionary and String((it as Dictionary).get("slot", "")) == slot and RL_DATA.is_compatible(it, cid):
			compatible.append(it)
	compatible.sort_custom(func(a, b):
		return int((a as Dictionary).get("rarity", 0)) > int((b as Dictionary).get("rarity", 0)))
	var slot_name := String(RL_DATA.EQUIP_SLOT_NAMES.get(slot, slot))
	var levels: Dictionary = store.load_enhance_levels()
	var cur_it := _rl_upgrade_find(items, cur_uid)
	if not cur_it.is_empty():
		cur_it = RL_DATA.with_slot_enhance(cur_it, levels.get(cid, {}), slot)
	var cur_name := _rl_item_title(cur_it) if not cur_it.is_empty() else "空"

	var dim := ColorRect.new()
	dim.name = "RlSlotPicker"
	dim.z_index = 80
	dim.color = Color(0.01, 0.02, 0.035, 0.80)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_child(dim)
	dim.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			dim.queue_free())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(680, 0)
	panel.add_theme_stylebox_override("panel", _flat_box(Color(0.045, 0.075, 0.11, 0.985),
			Color(GOLD.r, GOLD.g, GOLD.b, 0.55), 1, 8))
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var title := GameTheme.label("%s · %s · %s" % ["替换装备" if cur_uid != "" else "选择装备", RL_DATA.class_name_of(cid), slot_name], 20, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_btn := _ghost_button("关闭", func(): dim.queue_free(), 12)
	close_btn.name = "RlPickerClose"
	head.add_child(close_btn)
	col.add_child(GameTheme.label("当前出阵：%s ｜ 同一件装备只能出阵一处；换上的装备自动继承该槽位强化等级 +%d。" % [cur_name, RL_DATA.slot_enhance_level(levels.get(cid, {}), slot)], 12, TEXT_DIM))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 300)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.name = "RlPickerList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	if compatible.is_empty():
		var empty := GameTheme.label("仓库里还没有可用于 %s · %s 的装备。\n通关或主动离开残卷时会把本局装备存进仓库。" % [
				RL_DATA.class_name_of(cid), slot_name], 13, TEXT_DIM)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(empty)
	for it_raw in compatible:
		var it: Dictionary = it_raw
		var uid := String(it.get("uid", ""))
		var show_it: Dictionary = it
		if uid == cur_uid:
			show_it = RL_DATA.with_slot_enhance(it, levels.get(cid, {}), slot)
		elif used.has(uid):
			var used_info: Dictionary = used[uid]
			var owner_cid := String(used_info.get("class_id", ""))
			var owner_slot := String(used_info.get("slot", ""))
			show_it = RL_DATA.with_slot_enhance(it, levels.get(owner_cid, {}), owner_slot)
		var rar_col := _rl_item_color(show_it)
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel",
				_flat_box(Color(0.06, 0.10, 0.14, 0.80), Color(rar_col.r, rar_col.g, rar_col.b, 0.55), 1, 4))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row_panel.add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 1)
		row.add_child(info)
		var nm := GameTheme.label(_rl_item_title(show_it), 15, rar_col)
		nm.clip_text = true
		info.add_child(nm)
		info.add_child(GameTheme.label(_rl_item_summary(show_it), 11, Color(0.75, 0.82, 0.90)))
		var status := "未出阵"
		if uid == cur_uid:
			status = "当前出阵 · 继承槽位强化 +%d" % RL_DATA.slot_enhance_level(levels.get(cid, {}), slot)
		elif used.has(uid):
			var u: Dictionary = used[uid]
			var u_cid := String(u.get("class_id", ""))
			var u_slot := String(u.get("slot", ""))
			status = "出阵中：%s · %s（槽位强化 +%d）" % [RL_DATA.class_name_of(u_cid),
					String(RL_DATA.EQUIP_SLOT_NAMES.get(u_slot, "")),
					RL_DATA.slot_enhance_level(levels.get(u_cid, {}), u_slot)]
		info.add_child(GameTheme.label(status, 11, GOLD if status != "未出阵" else Color(0.62, 0.68, 0.74, 0.8)))
		if uid == cur_uid:
			var off := _ghost_button("卸下", _rl_picker_take.bind(cid, slot, "", refresh, dim), 12)
			off.name = "RlPickerUnequip"
			off.custom_minimum_size = Vector2(74, 32)
			off.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(off)
		else:
			var on := GameTheme.make_button("替换" if used.has(uid) else "出阵", Color("#3d6b52"), 12, 16)
			on.name = "RlPickerTake_" + uid
			on.custom_minimum_size = Vector2(74, 32)
			on.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			on.pressed.connect(_rl_picker_take.bind(cid, slot, uid, refresh, dim))
			row.add_child(on)
		list.add_child(row_panel)


## 强化/洗练页只展示当前职业已出阵的五个装备槽：已装备显示装备牌，空槽显示带加号的空白卡牌。
func _rl_build_loadout_strip(cid: String) -> Control:
	var store = _rl_store()
	var equipped: Dictionary = store.equipped_slots(cid)
	var levels: Dictionary = store.enhance_levels_for_class(cid)
	var panel := PanelContainer.new()
	panel.name = "UpgradeLoadout"
	panel.add_theme_stylebox_override("panel", _flat_box(Color(0.045, 0.075, 0.105, 0.92),
			Color(0.45, 0.55, 0.62, 0.35), 1, 6))
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 12)
	mg.add_theme_constant_override("margin_right", 12)
	mg.add_theme_constant_override("margin_top", 8)
	mg.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(mg)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	mg.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	col.add_child(head)
	var lead := GameTheme.label("出阵装备槽 · %s（已装备 %d / %d）" % [RL_DATA.class_name_of(cid), equipped.size(), RL_DATA.EQUIP_SLOTS.size()], 13, GOLD)
	lead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(lead)
	var tip := GameTheme.label("强化绑定槽位 · 换装自动继承 · 点击装备牌培养 / 点击空白槽装备", 11, TEXT_DIM)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(tip)
	var row := HBoxContainer.new()
	row.name = "RlUpgradeSlots"
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(row)
	for slot in RL_DATA.EQUIP_SLOTS:
		var slot_s := String(slot)
		var slot_name := String(RL_DATA.EQUIP_SLOT_NAMES.get(slot_s, slot_s))
		var lv := int(levels.get(slot_s, 0))
		var has_item := equipped.has(slot_s)
		var col_box := VBoxContainer.new()
		col_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col_box.add_theme_constant_override("separation", 4)
		row.add_child(col_box)
		var slot_head := HBoxContainer.new()
		slot_head.add_theme_constant_override("separation", 6)
		col_box.add_child(slot_head)
		var slot_lbl := GameTheme.label(slot_name, 13, Color("#d7e2ee"))
		slot_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_head.add_child(slot_lbl)
		var lv_lbl := GameTheme.label(("+%d" % lv) if has_item else "空槽位", 13,
				GOLD if (has_item and lv > 0) else (Color(0.68, 0.76, 0.85, 0.8) if has_item else Color(0.55, 0.62, 0.70, 0.7)))
		lv_lbl.name = "RlUpgradeSlotLevel_" + slot_s
		lv_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		slot_head.add_child(lv_lbl)
		var card: Button = RL_EQUIP_CARD.new()
		card.name = "RlUpgradeCard_" + slot_s
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, 252)
		card.clip_contents = true
		if has_item:
			var item: Dictionary = equipped[slot_s]
			card.call("setup", item, false, false, "点击培养")
			card.tooltip_text = "%s槽位（槽位强化 +%d）\n%s\n点击打开详情：强化 / 洗练 / 替换" % [slot_name, lv, _rl_item_summary(item)]
			card.pressed.connect(_rl_on_upgrade_slot_pressed.bind(slot_s))
		else:
			card.call("setup_empty", slot_s)
			card.tooltip_text = "%s槽位尚未装备\n点击从仓库选择一件装备，槽位强化等级为 +%d" % [slot_name, lv]
			card.pressed.connect(_rl_open_slot_picker.bind(cid, slot_s, _open_roguelike_upgrade_page.bind(cid)))
		col_box.add_child(card)
	return panel

func _open_roguelike_stash_page(cid: String = "") -> void:
	if cid == "":
		cid = _rl_page_class
	if RL_DATA.class_by_id(cid).is_empty():
		cid = "triangle"
	_rl_page_class = cid
	var store = _rl_store()
	var body := _rl_begin_in_place_refresh("rl_stash")
	if body == null:
		body = _make_page("rl_stash", "仓库", "STASH", "大厅", _open_roguelike_lobby_page)
	body.add_child(_rl_class_tabs("StashClass", cid, _open_roguelike_stash_page))
	if _rl_page_note != "":
		var note := GameTheme.label(_rl_page_note, 13, GOLD)
		note.name = "RlPageNote"
		body.add_child(note)
		_rl_page_note = ""
	var items: Array = store.load_items()
	var loadout: Dictionary = store.load_loadout()
	var levels: Dictionary = store.load_enhance_levels()
	var stones: int = int(store.load_refine_stones())
	var used: Dictionary = _rl_equipped_map(loadout, items)
	if _rl_stash_dismantle_uid != "":
		var still_present := false
		for it in items:
			if it is Dictionary and String((it as Dictionary).get("uid", "")) == _rl_stash_dismantle_uid:
				still_present = true
				break
		if not still_present:
			_rl_stash_dismantle_uid = ""
	body.add_child(GameTheme.label("仓库共 %d 件 ｜ 洗练石 %d；同一件装备只能出阵到一个职业的槽位。出阵装备在开局时从仓库带入残卷，阵亡则丢失。" % [items.size(), stones], 13, TEXT_DIM))
	var dismantle_tip := GameTheme.label("装备分解可获得洗练石：普通 2 / 精良 5 / 稀有 12 / 史诗 25 / 传说 50（传说装备 50 洗练石）。出阵中的装备需先卸下，分解后不可恢复。", 12, TEXT_DIM)
	dismantle_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(dismantle_tip)

	var content := HBoxContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 18)
	body.add_child(content)

	var left_panel := PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_theme_stylebox_override("panel", _panel_box(false))
	content.add_child(left_panel)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left_panel.add_child(left)
	left.add_child(_section_title("装备仓库"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	var list := VBoxContainer.new()
	list.name = "StashList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	if items.is_empty():
		list.add_child(GameTheme.label("仓库里还没有装备。通关或主动离开残卷时会把本局装备存进来。", 14, TEXT_DIM))
	for item in items:
		list.add_child(_rl_stash_item_row(item, cid, used, loadout, levels))

	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(430, 0)
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", _panel_box(false))
	content.add_child(right_panel)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 10)
	right_panel.add_child(right)
	right.add_child(_section_title("出阵配置 · %s" % RL_DATA.class_name_of(cid)))
	var cur_slots: Dictionary = loadout.get(cid, {})
	var by_uid: Dictionary = {}
	for it in items:
		if it is Dictionary:
			by_uid[String((it as Dictionary).get("uid", ""))] = it
	var equipped_count := 0
	for slot in RL_DATA.EQUIP_SLOTS:
		var slot_s := String(slot)
		var slot_name := String(RL_DATA.EQUIP_SLOT_NAMES.get(slot_s, slot_s))
		var uid := String(cur_slots.get(slot_s, ""))
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.06, 0.10, 0.14, 0.70), LINE, 1, 3))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row_panel.add_child(row)
		var slot_lbl := GameTheme.label(slot_name, 15, TEXT)
		slot_lbl.custom_minimum_size = Vector2(78, 0)
		row.add_child(slot_lbl)
		var item_lbl := GameTheme.label("— 空 —", 14, Color(0.62, 0.70, 0.78, 0.7))
		item_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(item_lbl)
		if uid != "" and by_uid.has(uid):
			var it: Dictionary = RL_DATA.with_slot_enhance(by_uid[uid], levels.get(cid, {}), slot_s)
			item_lbl.text = _rl_item_title(it) + "\n" + _rl_item_summary(it)
			item_lbl.add_theme_color_override("font_color", _rl_item_color(it))
			item_lbl.add_theme_font_size_override("font_size", 12)
			equipped_count += 1
			var btn := _ghost_button("卸下", func(): _rl_unequip_stash(cid, slot_s), 12)
			btn.name = "StashUnequip_%s_%s" % [cid, slot_s]
			btn.custom_minimum_size = Vector2(64, 30)
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(btn)
		var pick_btn := _ghost_button("替换" if uid != "" else "选择",
				_rl_open_slot_picker.bind(cid, slot_s, _open_roguelike_stash_page.bind(cid)), 12)
		pick_btn.name = "StashPick_%s_%s" % [cid, slot_s]
		pick_btn.custom_minimum_size = Vector2(64, 30)
		pick_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pick_btn)
		right.add_child(row_panel)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(spacer)
	right.add_child(GameTheme.label("当前出阵 %d / %d 件。开局时从仓库取出并自动装备；强化等级绑定当前职业的装备槽位，换上的装备自动继承。" % [equipped_count, RL_DATA.EQUIP_SLOTS.size()], 12, TEXT_DIM))
	var save_back := _ghost_button("返回大厅", _open_roguelike_lobby_page, 14)
	save_back.name = "StashBack"
	right.add_child(save_back)


func _rl_stash_item_row(item: Dictionary, cid: String, used: Dictionary, loadout: Dictionary, levels: Dictionary = {}) -> Control:
	var uid := String(item.get("uid", ""))
	var slot := String(item.get("slot", ""))
	var rar_color := _rl_item_color(item)
	var display_item: Dictionary = item
	var where := "未出阵"
	if used.has(uid):
		var u: Dictionary = used[uid]
		var u_cid := String(u.get("class_id", ""))
		var u_slot := String(u.get("slot", ""))
		display_item = RL_DATA.with_slot_enhance(item, levels.get(u_cid, {}), u_slot)
		where = "出阵：%s · %s（槽位强化 +%d）" % [RL_DATA.class_name_of(u_cid),
				String(RL_DATA.EQUIP_SLOT_NAMES.get(u_slot, "")),
				RL_DATA.slot_enhance_level(levels.get(u_cid, {}), u_slot)]
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _flat_box(Color(0.06, 0.10, 0.14, 0.72), Color(rar_color.r, rar_color.g, rar_color.b, 0.6), 1, 3))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 2)
	row.add_child(info)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	info.add_child(top)
	var title := GameTheme.label(_rl_item_title(display_item), 16, rar_color)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var cls_txt := "通用"
	if String(item.get("class_id", "")) != "":
		cls_txt = RL_DATA.class_name_of(String(item.get("class_id", "")))
	top.add_child(GameTheme.label("%s · %s" % [String(RL_DATA.EQUIP_SLOT_NAMES.get(slot, slot)), cls_txt], 11, TEXT_DIM))
	info.add_child(GameTheme.label(_rl_item_summary(display_item), 12, Color(0.75, 0.82, 0.90)))
	info.add_child(GameTheme.label(where, 11, GOLD if used.has(uid) else Color(0.62, 0.68, 0.74, 0.8)))
	var equipped_here := uid != "" and String((loadout.get(cid, {}) as Dictionary).get(slot, "")) == uid
	if equipped_here:
		var off := _ghost_button("卸下", func(): _rl_unequip_stash(cid, slot), 12)
		off.custom_minimum_size = Vector2(64, 30)
		off.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(off)
	elif RL_DATA.is_compatible(item, cid):
		var on := _ghost_button("出阵", func(): _rl_equip_stash(uid, cid), 12)
		on.custom_minimum_size = Vector2(64, 30)
		on.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(on)
	else:
		var no := GameTheme.label("当前职业不可用", 11, Color(0.62, 0.68, 0.74, 0.75))
		no.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(no)
	# 分解：出阵中不可分解；未出阵装备需二次确认，分解获得洗练石。
	var gain := RL_DATA.dismantle_stones(item)
	if used.has(uid):
		var lock_lbl := GameTheme.label("出阵中不可分解", 11, Color(0.62, 0.68, 0.74, 0.70))
		lock_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(lock_lbl)
	elif _rl_stash_dismantle_uid == uid:
		var confirm := _ghost_button("确认分解 +%d" % gain, func(): _rl_stash_dismantle_confirm(uid, cid), 11)
		confirm.name = "StashDismantleConfirm_" + uid
		confirm.custom_minimum_size = Vector2(112, 30)
		confirm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(confirm)
		var cancel := _ghost_button("取消", func(): _rl_stash_dismantle_cancel(cid), 11)
		cancel.name = "StashDismantleCancel_" + uid
		cancel.custom_minimum_size = Vector2(50, 30)
		cancel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(cancel)
	else:
		var dis := _ghost_button("分解 +%d" % gain, func(): _rl_stash_dismantle_ask(uid, cid), 11)
		dis.name = "StashDismantle_" + uid
		dis.custom_minimum_size = Vector2(82, 30)
		dis.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dis.tooltip_text = "分解可获得 %d 洗练石（%s品质），分解后不可恢复" % [gain, String(item.get("rarity_name", "白"))]
		row.add_child(dis)
	return panel


func _rl_stash_dismantle_ask(uid: String, cid: String) -> void:
	_rl_stash_dismantle_uid = uid
	_rl_page_note = "再次确认分解：确认后装备消失并转化为洗练石，不可恢复"
	_open_roguelike_stash_page(cid)


func _rl_stash_dismantle_cancel(cid: String) -> void:
	_rl_stash_dismantle_uid = ""
	_rl_page_note = ""
	_open_roguelike_stash_page(cid)


func _rl_stash_dismantle_confirm(uid: String, cid: String) -> void:
	var res: Dictionary = _rl_store().dismantle_item(uid)
	_rl_stash_dismantle_uid = ""
	if bool(res.get("ok", false)):
		var item: Dictionary = res.get("item", {})
		_rl_page_note = "分解成功：%s → 获得 %d 洗练石（当前拥有 %d）" % [
			String(item.get("name", "装备")), int(res.get("stones_gained", 0)), int(res.get("stones", 0))]
	else:
		_rl_page_note = "分解失败：%s" % String(res.get("reason", "未知原因"))
	_open_roguelike_stash_page(cid)

func _rl_equip_stash(uid: String, cid: String) -> void:
	if uid == "":
		return
	_rl_stash_dismantle_uid = ""
	var store = _rl_store()
	var items: Array = store.load_items()
	var target: Dictionary = {}
	for it in items:
		if it is Dictionary and String((it as Dictionary).get("uid", "")) == uid:
			target = it
			break
	if target.is_empty():
		return
	if not RL_DATA.is_compatible(target, cid):
		_rl_page_note = "该装备不适用于当前职业"
		_open_roguelike_stash_page(cid)
		return
	var slot := String(target.get("slot", ""))
	var loadout: Dictionary = store.load_loadout()
	for cc in loadout.keys():
		var slots = loadout[cc]
		if not (slots is Dictionary):
			continue
		for sl in (slots as Dictionary).keys():
			if String((slots as Dictionary)[sl]) == uid:
				(slots as Dictionary).erase(sl)
		if (slots as Dictionary).is_empty():
			loadout.erase(cc)
	if not loadout.has(cid) or not (loadout[cid] is Dictionary):
		loadout[cid] = {}
	(loadout[cid] as Dictionary)[slot] = uid
	store.save_loadout(loadout)
	_rl_page_note = "已保存出阵：%s · %s" % [RL_DATA.class_name_of(cid), String(RL_DATA.EQUIP_SLOT_NAMES.get(slot, slot))]
	_open_roguelike_stash_page(cid)


func _rl_unequip_stash(cid: String, slot: String) -> void:
	_rl_stash_dismantle_uid = ""
	var store = _rl_store()
	var loadout: Dictionary = store.load_loadout()
	if loadout.has(cid) and loadout[cid] is Dictionary:
		(loadout[cid] as Dictionary).erase(slot)
		if (loadout[cid] as Dictionary).is_empty():
			loadout.erase(cid)
	store.save_loadout(loadout)
	_rl_page_note = "已卸下：%s · %s" % [RL_DATA.class_name_of(cid), String(RL_DATA.EQUIP_SLOT_NAMES.get(slot, slot))]
	_open_roguelike_stash_page(cid)


func _rl_clear_children(box: Node) -> void:
	if box == null:
		return
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func _rl_skills_class_color(cid: String) -> Color:
	return Color(String(RL_DATA.class_by_id(cid).get("color", "8fd3e8")))


func _rl_skills_default_slot(cid: String, idx: int = 0) -> Dictionary:
	return {
		"name": "预设 %d" % (idx + 1),
		"skills": RL_DATA.default_skills_for(cid),
		"passives": RL_DATA.default_passives_for(cid),
	}


func _rl_skills_preset_entry(cid: String) -> Dictionary:
	if not _rl_skills_presets.has(cid) or not (_rl_skills_presets[cid] is Dictionary):
		_rl_skills_presets[cid] = {
			"skills": RL_DATA.default_skills_for(cid),
			"passives": RL_DATA.default_passives_for(cid),
			"slots": [],
			"active_slot": 0,
		}
	var entry: Dictionary = _rl_skills_presets[cid]
	var slots = entry.get("slots", null)
	if not (slots is Array):
		slots = []
		entry["slots"] = slots
	while (slots as Array).size() < RL_STORE.PRESET_SLOT_COUNT:
		var si := (slots as Array).size()
		(slots as Array).append(_rl_skills_default_slot(cid, si))
	for i in (slots as Array).size():
		if not ((slots as Array)[i] is Dictionary):
			(slots as Array)[i] = _rl_skills_default_slot(cid, i)
		elif String(((slots as Array)[i] as Dictionary).get("name", "")).strip_edges() == "":
			((slots as Array)[i] as Dictionary)["name"] = "预设 %d" % (i + 1)
	entry["active_slot"] = clampi(int(entry.get("active_slot", 0)), 0, RL_STORE.PRESET_SLOT_COUNT - 1)
	return entry


func _rl_skills_passive_cap_now() -> int:
	return RL_DATA.break_passive_cap(_rl_skills_break_level)


func _rl_preset_display_name(slot_data: Dictionary, idx: int) -> String:
	var nm := String(slot_data.get("name", "")).strip_edges()
	if nm == "":
		nm = "预设 %d" % (idx + 1)
	return nm


func _rl_skills_sync_slot_memory() -> void:
	var entry := _rl_skills_preset_entry(_rl_skills_class)
	var slots: Array = entry.get("slots", [])
	if _rl_skills_slot >= 0 and _rl_skills_slot < slots.size():
		var old_slot: Dictionary = slots[_rl_skills_slot] if slots[_rl_skills_slot] is Dictionary else {}
		var old_name := String(old_slot.get("name", "预设 %d" % (_rl_skills_slot + 1))).strip_edges()
		if old_name == "":
			old_name = "预设 %d" % (_rl_skills_slot + 1)
		slots[_rl_skills_slot] = {
			"name": old_name,
			"skills": _rl_skills_skills.duplicate(),
			"passives": _rl_skills_passives.duplicate(),
		}
	var active_idx := clampi(int(entry.get("active_slot", 0)), 0, slots.size() - 1)
	if active_idx >= 0 and active_idx < slots.size():
		var active_slot: Dictionary = slots[active_idx]
		entry["name"] = String(active_slot.get("name", "预设 %d" % (active_idx + 1)))
		entry["skills"] = (active_slot.get("skills", []) as Array).duplicate()
		entry["passives"] = (active_slot.get("passives", []) as Array).duplicate()


func _rl_skills_load_slot(slot_idx: int) -> void:
	var entry := _rl_skills_preset_entry(_rl_skills_class)
	var slots: Array = entry.get("slots", [])
	var idx := clampi(slot_idx, 0, slots.size() - 1)
	_rl_skills_slot = idx
	var slot_data: Dictionary = slots[idx]
	_rl_skills_skills = (slot_data.get("skills", RL_DATA.default_skills_for(_rl_skills_class)) as Array).duplicate()
	_rl_skills_passives = (slot_data.get("passives", RL_DATA.default_passives_for(_rl_skills_class)) as Array).duplicate()
	if _rl_skills_skills.is_empty():
		_rl_skills_skills = RL_DATA.default_skills_for(_rl_skills_class)
	var pcap := _rl_skills_passive_cap_now()
	if _rl_skills_passives.size() > pcap:
		_rl_skills_passives.resize(pcap)
	_rl_skills_dirty = false


func _open_roguelike_skills_page(cid: String = "") -> void:
	if cid == "":
		cid = _rl_page_class
	if RL_DATA.class_by_id(cid).is_empty():
		cid = "triangle"
	_rl_page_class = cid
	_rl_skills_class = cid
	var store = _rl_store()
	_rl_skills_presets = store.load_skill_presets()
	if not _rl_skills_presets.has(cid):
		var slots: Array = []
		for i in RL_STORE.PRESET_SLOT_COUNT:
			slots.append(_rl_skills_default_slot(cid, i))
		_rl_skills_presets[cid] = {
			"skills": RL_DATA.default_skills_for(cid),
			"passives": RL_DATA.default_passives_for(cid),
			"slots": slots,
			"active_slot": 0,
		}
	var entry := _rl_skills_preset_entry(cid)
	_rl_skills_active_slot = clampi(int(entry.get("active_slot", 0)), 0, RL_STORE.PRESET_SLOT_COUNT - 1)
	_rl_skills_slot = _rl_skills_active_slot
	_rl_skills_load_slot(_rl_skills_slot)
	_rl_skills_break_level = int(store.load_break_progress().get("level", 1))
	_rl_skills_passive_cap = _rl_skills_passive_cap_now()
	_rl_skills_editing = false
	_rl_skills_tab = "skill"
	_rl_skills_tab_btns.clear()
	_rl_skill_btns.clear()
	_rl_base_skill_btns.clear()
	_rl_passive_btns.clear()
	_rl_skills_selected_type = "skill"
	_rl_skills_selected_id = String(_rl_skills_skills[0]) if not _rl_skills_skills.is_empty() else ""

	var body := _rl_begin_in_place_refresh("rl_skills")
	if body == null:
		body = _make_page("rl_skills", "技能预设", "SKILL PRESETS", "大厅", _open_roguelike_lobby_page)
	body.add_child(_rl_class_tabs("RlSkillsClass", cid, _open_roguelike_skills_page))
	if _rl_page_note != "":
		var note := GameTheme.label(_rl_page_note, 13, GOLD)
		note.name = "RlPageNote"
		body.add_child(note)
		_rl_page_note = ""
	var top_line := HBoxContainer.new()
	top_line.add_theme_constant_override("separation", 10)
	body.add_child(top_line)
	_rl_skills_intro = GameTheme.label("", 12, TEXT_DIM)
	_rl_skills_intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rl_skills_intro.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_line.add_child(_rl_skills_intro)
	_rl_skills_edit_btn = _ghost_button("编辑预设", _rl_toggle_skills_edit, 12)
	_rl_skills_edit_btn.name = "RlSkillsEdit"
	_rl_skills_edit_btn.custom_minimum_size = Vector2(112, 30)
	top_line.add_child(_rl_skills_edit_btn)

	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 12)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(split)

	# ---------- 左：已解锁技能卡牌库 ----------
	var left_panel := PanelContainer.new()
	left_panel.name = "RlSkillsLibraryPanel"
	left_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.045, 0.075, 0.105, 0.94), Color(0.42, 0.52, 0.60, 0.42), 1, 6))
	left_panel.custom_minimum_size = Vector2(300, 0)
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 0.75
	split.add_child(left_panel)
	_rl_skills_library_panel = left_panel
	var lmargin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		lmargin.add_theme_constant_override("margin_" + side, 10)
	left_panel.add_child(lmargin)
	var lcol := VBoxContainer.new()
	lcol.add_theme_constant_override("separation", 8)
	lmargin.add_child(lcol)
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 6)
	lcol.add_child(filters)
	for pair in [["skill", "战技"], ["passive", "秘法"]]:
		var key := String(pair[0])
		var fbtn := _ghost_button(String(pair[1]), func(): _rl_show_skills_tab(key), 12)
		fbtn.name = "RlSkillsTab_" + key
		fbtn.toggle_mode = true
		fbtn.focus_mode = Control.FOCUS_NONE
		fbtn.custom_minimum_size = Vector2(0, 30)
		fbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		filters.add_child(fbtn)
		_rl_skills_tab_btns[key] = fbtn
	_rl_skills_tab_skill_btn = _rl_skills_tab_btns.get("skill", null) as Button
	_rl_skills_tab_passive_btn = _rl_skills_tab_btns.get("passive", null) as Button
	var lib_head := HBoxContainer.new()
	lcol.add_child(lib_head)
	var lib_title := GameTheme.label("已解锁技能", 13, CYAN)
	lib_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lib_head.add_child(lib_title)
	var lib_count := GameTheme.label("战技 %d（基础 %d 固定）· 秘法 %d" % [RL_DATA.skills_of(cid).size(), RL_DATA.BASE_SKILL_COUNT, RL_DATA.passives_of(cid).size()], 10, Color(0.72, 0.80, 0.88, 0.65))
	lib_head.add_child(lib_count)
	var lscroll := ScrollContainer.new()
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lcol.add_child(lscroll)
	_rl_skills_library_grid = GridContainer.new()
	_rl_skills_library_grid.name = "RlSkillsLibrary"
	_rl_skills_library_grid.columns = 3
	_rl_skills_library_grid.add_theme_constant_override("h_separation", 8)
	_rl_skills_library_grid.add_theme_constant_override("v_separation", 8)
	_rl_skills_library_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lscroll.add_child(_rl_skills_library_grid)

	# ---------- 中：三套预设方案 ----------
	var center_panel := PanelContainer.new()
	center_panel.name = "RlSkillsPresetsPanel"
	center_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.045, 0.075, 0.105, 0.94), Color(0.42, 0.52, 0.60, 0.42), 1, 6))
	center_panel.custom_minimum_size = Vector2(300, 0)
	center_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_panel.size_flags_stretch_ratio = 0.75
	split.add_child(center_panel)
	_rl_skills_presets_panel = center_panel
	var cmargin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		cmargin.add_theme_constant_override("margin_" + side, 10)
	center_panel.add_child(cmargin)
	var ccol := VBoxContainer.new()
	ccol.add_theme_constant_override("separation", 7)
	cmargin.add_child(ccol)
	var c_head := HBoxContainer.new()
	ccol.add_child(c_head)
	var c_title := GameTheme.label("预设方案", 13, CYAN)
	c_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c_head.add_child(c_title)
	c_head.add_child(GameTheme.label("点击预设查看 / 编辑", 11, Color(0.72, 0.80, 0.88, 0.65)))
	var pscroll := ScrollContainer.new()
	pscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pscroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ccol.add_child(pscroll)
	_rl_skills_presets_box = VBoxContainer.new()
	_rl_skills_presets_box.name = "RlSkillsPresets"
	_rl_skills_presets_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rl_skills_presets_box.add_theme_constant_override("separation", 4)
	pscroll.add_child(_rl_skills_presets_box)

	# ---------- 右：技能详情与保存 ----------
	var right_panel := PanelContainer.new()
	right_panel.name = "RlSkillsDetailPanel"
	right_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.045, 0.075, 0.105, 0.94), Color(0.42, 0.52, 0.60, 0.42), 1, 6))
	right_panel.custom_minimum_size = Vector2(320, 0)
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_stretch_ratio = 1.0
	split.add_child(right_panel)
	var rmargin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		rmargin.add_theme_constant_override("margin_" + side, 8)
	right_panel.add_child(rmargin)
	var rcol := VBoxContainer.new()
	rcol.add_theme_constant_override("separation", 3)
	rmargin.add_child(rcol)
	var r_title := GameTheme.label("技能详情", 14, GOLD)
	r_title.name = "RlSkillsDetailHead"
	rcol.add_child(r_title)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 6)
	_rl_skills_name_row = name_row
	rcol.add_child(name_row)
	name_row.add_child(GameTheme.label("预设名", 11, TEXT_DIM))
	_rl_skills_name_edit = LineEdit.new()
	_rl_skills_name_edit.name = "RlSkillsPresetName"
	_rl_skills_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rl_skills_name_edit.max_length = 12
	_rl_skills_name_edit.placeholder_text = "预设名称"
	_rl_skills_name_edit.editable = false
	_rl_skills_name_edit.text_changed.connect(_rl_on_preset_name_changed)
	name_row.add_child(_rl_skills_name_edit)
	_rl_skills_detail_card = RL_SKILL_CARD.new()
	_rl_skills_detail_card.name = "RlSkillDetailCard"
	_rl_skills_detail_card.custom_minimum_size = Vector2(112, 142)
	_rl_skills_detail_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_rl_skills_detail_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rl_skills_detail_card.focus_mode = Control.FOCUS_NONE
	rcol.add_child(_rl_skills_detail_card)
	_rl_skills_detail_title = Label.new()
	_rl_skills_detail_title.name = "RlSkillDetailTitle"
	_rl_skills_detail_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rl_skills_detail_title.clip_text = true
	_rl_skills_detail_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rl_skills_detail_title.add_theme_font_size_override("font_size", 20)
	_rl_skills_detail_title.add_theme_color_override("font_color", Color("#f0ead9"))
	rcol.add_child(_rl_skills_detail_title)
	_rl_skills_detail_meta = GameTheme.label("", 10, CYAN)
	_rl_skills_detail_meta.name = "RlSkillDetailMeta"
	_rl_skills_detail_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rl_skills_detail_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rcol.add_child(_rl_skills_detail_meta)
	_rl_skills_detail_desc = GameTheme.label("", 12, TEXT)
	_rl_skills_detail_desc.name = "RlSkillDetailDesc"
	_rl_skills_detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rl_skills_detail_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rl_skills_detail_desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	rcol.add_child(_rl_skills_detail_desc)
	_rl_skills_detail_hint = GameTheme.label("", 10, Color(0.72, 0.80, 0.88, 0.7))
	_rl_skills_detail_hint.name = "RlSkillDetailHint"
	_rl_skills_detail_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rcol.add_child(_rl_skills_detail_hint)
	_rl_skills_equip_btn = GameTheme.make_button("装入预设", Color("#31465e"), 14, 18)
	_rl_skills_equip_btn.name = "RlSkillEquipToggle"
	_rl_skills_equip_btn.custom_minimum_size = Vector2(0, 30)
	_rl_skills_equip_btn.pressed.connect(_rl_toggle_selected_skill)
	rcol.add_child(_rl_skills_equip_btn)
	_rl_skills_status = GameTheme.label("", 11, CYAN)
	_rl_skills_status.name = "RlSkillsStatus"
	_rl_skills_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rcol.add_child(_rl_skills_status)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	rcol.add_child(actions)
	var reset_btn := _ghost_button("恢复默认", _rl_reset_skills_default, 12)
	reset_btn.name = "RlSkillsReset"
	_rl_skills_reset_btn = reset_btn
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.custom_minimum_size = Vector2(0, 28)
	actions.add_child(reset_btn)
	var save_btn := GameTheme.make_button("保存预设", Color("#3d6b52"), 14, 16)
	save_btn.name = "RlSkillsSave"
	_rl_skills_save_btn = save_btn
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_btn.custom_minimum_size = Vector2(0, 28)
	save_btn.pressed.connect(_rl_save_skills_preset)
	actions.add_child(save_btn)

	_rl_rebuild_skills_library()
	_rl_refresh_skills_view()


func _rl_show_skills_tab(tab: String) -> void:
	if _rl_skills_tab == tab:
		_rl_refresh_skills_view()
		return
	_rl_skills_tab = tab
	_rl_rebuild_skills_library()
	_rl_refresh_skills_view()


func _rl_rebuild_skills_library() -> void:
	if _rl_skills_library_grid == null or not is_instance_valid(_rl_skills_library_grid):
		return
	_rl_skill_btns.clear()
	_rl_base_skill_btns.clear()
	_rl_passive_btns.clear()
	_rl_clear_children(_rl_skills_library_grid)
	var cid := _rl_skills_class
	var class_color := _rl_skills_class_color(cid)
	if _rl_skills_tab == "skill":
		for bsk in RL_DATA.base_skills_of(cid):
			var bsid := String(bsk.get("id", ""))
			var bcard = RL_SKILL_CARD.new()
			bcard.name = "RlBaseOption_" + bsid
			bcard.custom_minimum_size = Vector2(92, 128)
			bcard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bcard.setup(bsk, "skill", class_color, false)
			bcard.set_card_state(false, true)
			bcard.pressed.connect(_rl_select_skill.bind(bsid, "skill"))
			_rl_skills_library_grid.add_child(bcard)
			_rl_base_skill_btns[bsid] = bcard
		for sk in RL_DATA.skills_of(cid):
			var sid := String(sk.get("id", ""))
			var card = RL_SKILL_CARD.new()
			card.name = "RlSkillOption_" + sid
			card.custom_minimum_size = Vector2(92, 128)
			card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			card.setup(sk, "skill", class_color, false)
			card.pressed.connect(_rl_select_skill.bind(sid, "skill"))
			_rl_skills_library_grid.add_child(card)
			_rl_skill_btns[sid] = card
	else:
		for ps in RL_DATA.passives_of(cid):
			var pid := String(ps.get("id", ""))
			var card = RL_SKILL_CARD.new()
			card.name = "RlPassiveOption_" + pid
			card.custom_minimum_size = Vector2(92, 128)
			card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			card.setup(ps, "passive", class_color, false)
			card.pressed.connect(_rl_select_skill.bind(pid, "passive"))
			_rl_skills_library_grid.add_child(card)
			_rl_passive_btns[pid] = card


func _rl_empty_skill_slot() -> Control:
	var p := PanelContainer.new()
	p.name = "RlEmptySkillSlot"
	p.custom_minimum_size = Vector2(40, 46)
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", _flat_box(Color(0.05, 0.075, 0.10, 0.55), Color(0.5, 0.58, 0.66, 0.34), 1, 6))
	var lbl := GameTheme.label("+", 16, Color(0.55, 0.62, 0.70, 0.55))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(lbl)
	return p


func _rl_locked_skill_slot(tip: String) -> Control:
	var p := PanelContainer.new()
	p.name = "RlLockedSkillSlot"
	p.custom_minimum_size = Vector2(40, 46)
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.tooltip_text = tip
	p.add_theme_stylebox_override("panel", _flat_box(Color(0.04, 0.05, 0.07, 0.5), Color(0.35, 0.38, 0.42, 0.3), 1, 6))
	var lbl := GameTheme.label("锁", 11, Color(0.48, 0.52, 0.58, 0.7))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(lbl)
	return p


func _rl_mini_skill_card(card_id: String, card_type: String, cid: String, interactive: bool = true) -> Control:
	var data: Dictionary = RL_DATA.skill_by_id(cid, card_id) if card_type == "skill" else RL_DATA.passive_by_id(cid, card_id)
	if data.is_empty():
		return _rl_empty_skill_slot()
	var card = RL_SKILL_CARD.new()
	card.name = "RlMiniCard_" + card_id
	card.custom_minimum_size = Vector2(40, 46)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
	card.setup(data, card_type, _rl_skills_class_color(cid), true)
	card.set_card_state(_rl_skills_selected_type == card_type and _rl_skills_selected_id == card_id, true)
	if interactive:
		card.pressed.connect(_rl_select_skill.bind(card_id, card_type))
	return card


func _rl_rebuild_skills_presets_box() -> void:
	if _rl_skills_presets_box == null or not is_instance_valid(_rl_skills_presets_box):
		return
	_rl_clear_children(_rl_skills_presets_box)
	var cid := _rl_skills_class
	var entry := _rl_skills_preset_entry(cid)
	var slots: Array = entry.get("slots", [])
	var pcap := _rl_skills_passive_cap_now()
	for i in RL_STORE.PRESET_SLOT_COUNT:
		var slot_data: Dictionary = slots[i] if i < slots.size() and slots[i] is Dictionary else _rl_skills_default_slot(cid, i)
		var is_selected := i == _rl_skills_slot
		var is_active := i == _rl_skills_active_slot
		var row := PanelContainer.new()
		row.name = "RlPreset_%d" % i
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		var row_bg := Color(0.08, 0.125, 0.17, 0.96) if is_selected else Color(0.045, 0.07, 0.10, 0.86)
		var row_border := GOLD if is_selected else (Color(0.55, 0.68, 0.80, 0.55) if is_active else Color(0.34, 0.43, 0.52, 0.42))
		var row_w := 2 if is_selected else 1
		row.add_theme_stylebox_override("panel", _flat_box(row_bg, row_border, row_w, 6))
		row.set_drag_forwarding(Callable(), _rl_can_drop_on_preset, _rl_drop_on_preset.bind(i))
		row.gui_input.connect(_rl_on_preset_row_input.bind(i))
		_rl_skills_presets_box.add_child(row)
		var margin := MarginContainer.new()
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for side in ["left", "right", "top", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, 3)
		row.add_child(margin)
		var col := VBoxContainer.new()
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_theme_constant_override("separation", 1)
		margin.add_child(col)
		var head := HBoxContainer.new()
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(head)
		var title := GameTheme.label(_rl_preset_display_name(slot_data, i), 15, GOLD if is_selected else TEXT)
		title.name = "RlPresetTitle_%d" % i
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(title)
		if is_selected and _rl_skills_editing:
			var edit_tag := GameTheme.label("编辑中", 10, CYAN)
			edit_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			head.add_child(edit_tag)
		if is_active:
			var active_tag := GameTheme.label("出战中", 10, Color("#9de6b8"))
			active_tag.name = "RlPresetActive_%d" % i
			active_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			head.add_child(active_tag)
		var grow := Control.new()
		grow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(grow)
		var sk_ids_opt: Array = slot_data.get("skills", [])
		var ps_ids: Array = slot_data.get("passives", [])
		var ps_shown := mini(ps_ids.size(), pcap)
		var counts := GameTheme.label("战技 %d/%d · 秘法 %d/%d" % [
			mini(RL_DATA.BASE_SKILL_COUNT + sk_ids_opt.size(), RL_DATA.TOTAL_SKILL_SLOTS), RL_DATA.TOTAL_SKILL_SLOTS,
			ps_shown, pcap], 9, Color(0.72, 0.80, 0.88, 0.65))
		counts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(counts)
		if not is_active:
			var set_btn := _ghost_button("设为出战", func(): _rl_on_preset_set_active(i), 9)
			set_btn.name = "RlPresetSetActive_%d" % i
			set_btn.custom_minimum_size = Vector2(64, 22)
			set_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			set_btn.mouse_filter = Control.MOUSE_FILTER_STOP
			head.add_child(set_btn)
		var sk_row := HBoxContainer.new()
		sk_row.alignment = BoxContainer.ALIGNMENT_CENTER
		sk_row.add_theme_constant_override("separation", 3)
		sk_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(sk_row)
		for bsk in RL_DATA.base_skills_of(cid):
			sk_row.add_child(_rl_mini_skill_card(String(bsk.get("id", "")), "skill", cid))
		for j in RL_DATA.MAX_ACTIVE_SKILLS:
			if j < sk_ids_opt.size():
				sk_row.add_child(_rl_mini_skill_card(String(sk_ids_opt[j]), "skill", cid))
			else:
				sk_row.add_child(_rl_empty_skill_slot())
		var ps_row := HBoxContainer.new()
		ps_row.alignment = BoxContainer.ALIGNMENT_CENTER
		ps_row.add_theme_constant_override("separation", 3)
		ps_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(ps_row)
		for j in RL_DATA.MAX_PASSIVES:
			if j < ps_ids.size() and j < pcap:
				ps_row.add_child(_rl_mini_skill_card(String(ps_ids[j]), "passive", cid))
			elif j < pcap:
				ps_row.add_child(_rl_empty_skill_slot())
			else:
				ps_row.add_child(_rl_locked_skill_slot("破局者 Lv.%d 解锁（当前秘法上限 %d）" % [_rl_skills_break_level, pcap]))


func _rl_on_preset_row_input(event: InputEvent, slot_idx: int) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_rl_select_skills_slot(slot_idx)


func _rl_select_skills_slot(slot_idx: int) -> void:
	var entry := _rl_skills_preset_entry(_rl_skills_class)
	var slots: Array = entry.get("slots", [])
	var idx := clampi(slot_idx, 0, slots.size() - 1)
	if idx == _rl_skills_slot:
		_rl_refresh_skills_view()
		return
	_rl_skills_sync_slot_memory()
	_rl_skills_load_slot(idx)
	if not _rl_skills_editing:
		var first_id := ""
		if not _rl_skills_skills.is_empty():
			first_id = String(_rl_skills_skills[0])
		elif not RL_DATA.base_skills_of(_rl_skills_class).is_empty():
			first_id = String((RL_DATA.base_skills_of(_rl_skills_class)[0] as Dictionary).get("id", ""))
		_rl_skills_selected_type = "skill"
		_rl_skills_selected_id = first_id
	_rl_refresh_skills_view()


func _rl_on_preset_set_active(slot_idx: int) -> void:
	_rl_skills_sync_slot_memory()
	var entry := _rl_skills_preset_entry(_rl_skills_class)
	entry["active_slot"] = clampi(slot_idx, 0, RL_STORE.PRESET_SLOT_COUNT - 1)
	_rl_skills_active_slot = int(entry["active_slot"])
	_rl_skills_sync_slot_memory()
	var store = _rl_store()
	if store.save_skill_presets(_rl_skills_presets):
		_rl_skills_status.text = "预设 %d 已设为出战" % (_rl_skills_active_slot + 1)
	else:
		_rl_skills_status.text = "保存失败：仓库写入不可用"
	_rl_refresh_skills_view()
	_rl_skills_status.text = "预设 %d 已设为出战" % (_rl_skills_active_slot + 1)


func _rl_select_skill(id: String, skill_type: String = "skill") -> void:
	_rl_skills_selected_id = id
	_rl_skills_selected_type = skill_type
	_rl_refresh_skills_view()


func _rl_selected_skill_data() -> Dictionary:
	if _rl_skills_selected_type == "passive":
		return RL_DATA.passive_by_id(_rl_skills_class, _rl_skills_selected_id)
	return RL_DATA.skill_by_id(_rl_skills_class, _rl_skills_selected_id)


func _rl_is_base_skill(id: String) -> bool:
	return RL_DATA.base_skill_ids_for(_rl_skills_class).has(id)


func _rl_toggle_selected_skill() -> void:
	if not _rl_skills_editing:
		if _rl_skills_status != null and is_instance_valid(_rl_skills_status):
			_rl_skills_status.text = "点击「编辑预设」后再装配"
		return
	var data := _rl_selected_skill_data()
	if data.is_empty():
		return
	if _rl_skills_selected_type == "skill" and _rl_is_base_skill(_rl_skills_selected_id):
		if _rl_skills_status != null and is_instance_valid(_rl_skills_status):
			_rl_skills_status.text = "基础战技固定，无法卸下"
		return
	var sk_name := String(data.get("name", _rl_skills_selected_id))
	var pcap := _rl_skills_passive_cap_now()
	if _rl_skills_selected_type == "passive":
		if _rl_skills_passives.has(_rl_skills_selected_id):
			_rl_skills_passives.erase(_rl_skills_selected_id)
		else:
			if _rl_skills_passives.size() >= pcap:
				if _rl_skills_status != null and is_instance_valid(_rl_skills_status):
					_rl_skills_status.text = "秘法最多装入 %d 个（破局者 Lv.%d 解锁）" % [pcap, _rl_skills_break_level]
				return
			_rl_skills_passives.append(_rl_skills_selected_id)
	else:
		if _rl_skills_skills.has(_rl_skills_selected_id):
			_rl_skills_skills.erase(_rl_skills_selected_id)
		else:
			if _rl_skills_skills.size() >= RL_DATA.MAX_ACTIVE_SKILLS:
				if _rl_skills_status != null and is_instance_valid(_rl_skills_status):
					_rl_skills_status.text = "自选战技最多装入 %d 个（共 %d 格，基础 %d 固定）" % [RL_DATA.MAX_ACTIVE_SKILLS, RL_DATA.TOTAL_SKILL_SLOTS, RL_DATA.BASE_SKILL_COUNT]
				return
			_rl_skills_skills.append(_rl_skills_selected_id)
	_rl_skills_dirty = true
	_rl_skills_sync_slot_memory()
	_rl_refresh_skills_view()
	if _rl_skills_status != null and is_instance_valid(_rl_skills_status):
		_rl_skills_status.text = "%s 已%s预设 %s（未保存）" % [
			sk_name, "装入" if (_rl_skills_skills.has(_rl_skills_selected_id) if _rl_skills_selected_type == "skill" else _rl_skills_passives.has(_rl_skills_selected_id)) else "卸下",
			_rl_preset_display_name(_rl_skills_preset_entry(_rl_skills_class).get("slots", [])[_rl_skills_slot], _rl_skills_slot)]


func _rl_refresh_skills_view() -> void:
	_rl_refresh_skills_visibility()
	for key in _rl_skills_tab_btns.keys():
		var tab_btn := _rl_skills_tab_btns[key] as Button
		if tab_btn == null or not is_instance_valid(tab_btn):
			continue
		tab_btn.button_pressed = String(key) == _rl_skills_tab
		tab_btn.self_modulate = Color(1.0, 0.94, 0.74) if String(key) == _rl_skills_tab else Color(0.78, 0.85, 0.93)
	for bsid in _rl_base_skill_btns.keys():
		var bcard = _rl_base_skill_btns[bsid]
		if bcard != null and is_instance_valid(bcard):
			bcard.set_card_state(_rl_skills_selected_type == "skill" and String(bsid) == _rl_skills_selected_id, true)
	for sid in _rl_skill_btns.keys():
		var card = _rl_skill_btns[sid]
		if card != null and is_instance_valid(card):
			card.set_card_state(_rl_skills_selected_type == "skill" and String(sid) == _rl_skills_selected_id, _rl_skills_skills.has(String(sid)))
	for pid in _rl_passive_btns.keys():
		var pcard = _rl_passive_btns[pid]
		if pcard != null and is_instance_valid(pcard):
			pcard.set_card_state(_rl_skills_selected_type == "passive" and String(pid) == _rl_skills_selected_id, _rl_skills_passives.has(String(pid)))
	_rl_rebuild_skills_presets_box()
	_rl_refresh_skill_detail()
	_rl_refresh_skills_status()


func _rl_refresh_skills_visibility() -> void:
	if _rl_skills_intro != null and is_instance_valid(_rl_skills_intro):
		_rl_skills_intro.text = "编辑中：拖拽技能卡到预设，或点选后装入/卸下；可改预设名，保存后生效。" if _rl_skills_editing else "点选预设或技能卡查看详情；点击「编辑预设」进入装配。"
	if _rl_skills_edit_btn != null and is_instance_valid(_rl_skills_edit_btn):
		_rl_skills_edit_btn.text = "退出编辑" if _rl_skills_editing else "编辑预设"
	if _rl_skills_library_panel != null and is_instance_valid(_rl_skills_library_panel):
		_rl_skills_library_panel.visible = _rl_skills_editing
	if _rl_skills_equip_btn != null and is_instance_valid(_rl_skills_equip_btn):
		_rl_skills_equip_btn.visible = _rl_skills_editing
	if _rl_skills_reset_btn != null and is_instance_valid(_rl_skills_reset_btn):
		_rl_skills_reset_btn.visible = _rl_skills_editing
	if _rl_skills_save_btn != null and is_instance_valid(_rl_skills_save_btn):
		_rl_skills_save_btn.visible = _rl_skills_editing
	if _rl_skills_name_row != null and is_instance_valid(_rl_skills_name_row):
		_rl_skills_name_row.visible = _rl_skills_editing
	if _rl_skills_name_edit != null and is_instance_valid(_rl_skills_name_edit):
		_rl_skills_name_edit.editable = _rl_skills_editing
		var entry := _rl_skills_preset_entry(_rl_skills_class)
		var slots: Array = entry.get("slots", [])
		if _rl_skills_slot >= 0 and _rl_skills_slot < slots.size() and slots[_rl_skills_slot] is Dictionary:
			var nm := _rl_preset_display_name(slots[_rl_skills_slot], _rl_skills_slot)
			if _rl_skills_name_edit.text != nm:
				_rl_skills_name_edit.text = nm


func _rl_toggle_skills_edit() -> void:
	if _rl_skills_editing:
		if _rl_skills_dirty:
			if _rl_skills_status != null and is_instance_valid(_rl_skills_status):
				_rl_skills_status.text = "有未保存的改动：请先保存或恢复默认"
			return
		_rl_skills_editing = false
	else:
		_rl_skills_editing = true
	_rl_refresh_skills_view()


func _rl_on_preset_name_changed(new_text: String) -> void:
	if not _rl_skills_editing:
		return
	var entry := _rl_skills_preset_entry(_rl_skills_class)
	var slots: Array = entry.get("slots", [])
	if _rl_skills_slot < 0 or _rl_skills_slot >= slots.size() or not (slots[_rl_skills_slot] is Dictionary):
		return
	var nm := new_text.strip_edges().substr(0, 12)
	if nm == "":
		nm = "预设 %d" % (_rl_skills_slot + 1)
	(slots[_rl_skills_slot] as Dictionary)["name"] = nm
	if _rl_skills_active_slot == _rl_skills_slot:
		entry["name"] = nm
	_rl_skills_dirty = true
	_rl_rebuild_skills_presets_box()
	_rl_refresh_skills_status()


func _rl_can_drop_on_preset(data: Variant) -> bool:
	if not _rl_skills_editing:
		return false
	if not (data is Dictionary):
		return false
	var d: Dictionary = data
	return String(d.get("rl_skill_id", "")) != "" and (String(d.get("rl_skill_type", "skill")) == "skill" or String(d.get("rl_skill_type", "skill")) == "passive")


func _rl_drop_on_preset(data: Variant, slot_idx: int) -> void:
	if not _rl_can_drop_on_preset(data):
		return
	var d: Dictionary = data
	var sid := String(d.get("rl_skill_id", ""))
	var stype := String(d.get("rl_skill_type", "skill"))
	var idx := clampi(slot_idx, 0, RL_STORE.PRESET_SLOT_COUNT - 1)
	if idx != _rl_skills_slot:
		_rl_skills_sync_slot_memory()
		_rl_skills_load_slot(idx)
	_rl_skills_selected_type = stype
	_rl_skills_selected_id = sid
	var nm := ""
	var pcap := _rl_skills_passive_cap_now()
	if stype == "skill":
		if _rl_is_base_skill(sid):
			_rl_skills_status.text = "基础战技固定，无法装配"
			_rl_refresh_skills_view()
			return
		var sk := RL_DATA.skill_by_id(_rl_skills_class, sid)
		nm = String(sk.get("name", sid))
		if _rl_skills_skills.has(sid):
			_rl_skills_status.text = "%s 已在预设中" % nm
			_rl_refresh_skills_view()
			return
		if _rl_skills_skills.size() >= RL_DATA.MAX_ACTIVE_SKILLS:
			_rl_skills_status.text = "自选战技格已满（基础 %d + 自选 %d = %d 格）" % [RL_DATA.BASE_SKILL_COUNT, RL_DATA.MAX_ACTIVE_SKILLS, RL_DATA.TOTAL_SKILL_SLOTS]
			_rl_refresh_skills_view()
			return
		_rl_skills_skills.append(sid)
	else:
		var ps := RL_DATA.passive_by_id(_rl_skills_class, sid)
		nm = String(ps.get("name", sid))
		if _rl_skills_passives.has(sid):
			_rl_skills_status.text = "%s 已在预设中" % nm
			_rl_refresh_skills_view()
			return
		if _rl_skills_passives.size() >= pcap:
			_rl_skills_status.text = "秘法格已满：当前上限 %d（破局者 Lv.%d）" % [pcap, _rl_skills_break_level]
			_rl_refresh_skills_view()
			return
		_rl_skills_passives.append(sid)
	_rl_skills_dirty = true
	_rl_skills_sync_slot_memory()
	_rl_refresh_skills_view()
	_rl_skills_status.text = "%s 已拖入预设 %s（未保存）" % [nm, _rl_preset_display_name(_rl_skills_preset_entry(_rl_skills_class).get("slots", [])[idx], idx)]


func _rl_refresh_skill_detail() -> void:
	if _rl_skills_detail_card == null or not is_instance_valid(_rl_skills_detail_card):
		return
	var data := _rl_selected_skill_data()
	if data.is_empty():
		var first_skill: Dictionary = {}
		if not _rl_skills_skills.is_empty():
			first_skill = RL_DATA.skill_by_id(_rl_skills_class, String(_rl_skills_skills[0]))
		if first_skill.is_empty():
			for bsk in RL_DATA.base_skills_of(_rl_skills_class):
				if bool(bsk.get("base", false)):
					first_skill = bsk
					break
		if not first_skill.is_empty():
			_rl_skills_selected_type = "skill"
			_rl_skills_selected_id = String(first_skill.get("id", ""))
			data = first_skill
	if data.is_empty():
		return
	var is_base := _rl_skills_selected_type == "skill" and _rl_is_base_skill(_rl_skills_selected_id)
	var eq := is_base or (_rl_skills_skills.has(_rl_skills_selected_id) if _rl_skills_selected_type == "skill" else _rl_skills_passives.has(_rl_skills_selected_id))
	_rl_skills_detail_card.setup(data, _rl_skills_selected_type, _rl_skills_class_color(_rl_skills_class), false)
	_rl_skills_detail_card.show_name = false
	_rl_skills_detail_card.set_card_state(true, eq)
	_rl_skills_detail_title.text = String(data.get("name", _rl_skills_selected_id))
	if _rl_skills_selected_type == "skill":
		var radius := int(round(float(data.get("radius", 0.0))))
		var targets := int(data.get("max_targets", 0))
		var target_txt := "全部敌人" if targets <= 0 else "最多 %d 人" % targets
		var meta := "战技 · 冷却 %.1f 秒\n范围 %d 码 · %s" % [float(data.get("cd", 0.0)), radius, target_txt]
		var eff: Dictionary = data.get("effect", {})
		if not eff.is_empty():
			var st := String(eff.get("status", ""))
			var st_name := String(((RL_DATA.STATUSES.get(st, {}) as Dictionary).get("name", st)))
			meta += "\n尝试%s · 基础概率 %d%% · 持续 %.1f 秒" % [st_name, int(round(float(eff.get("chance", 0.0)) * 100.0)), float(eff.get("duration", 0.0))]
		if is_base:
			meta = "基础战技 · 固定（无法卸下）\n" + meta
		_rl_skills_detail_meta.text = meta
	else:
		_rl_skills_detail_meta.text = "秘法 · 被动效果"
	_rl_skills_detail_desc.text = String(data.get("desc", ""))
	var names: Array = []
	for bsk in RL_DATA.base_skills_of(_rl_skills_class):
		names.append(String(bsk.get("name", "")))
	for sid in _rl_skills_skills:
		var sk := RL_DATA.skill_by_id(_rl_skills_class, String(sid))
		if not sk.is_empty():
			names.append(String(sk.get("name", sid)))
	var pnames: Array = []
	for pid in _rl_skills_passives:
		var ps := RL_DATA.passive_by_id(_rl_skills_class, String(pid))
		if not ps.is_empty():
			pnames.append(String(ps.get("name", pid)))
	var entry := _rl_skills_preset_entry(_rl_skills_class)
	var slots: Array = entry.get("slots", [])
	var pname := _rl_preset_display_name(slots[_rl_skills_slot], _rl_skills_slot) if _rl_skills_slot < slots.size() else "预设 %d" % (_rl_skills_slot + 1)
	_rl_skills_detail_hint.text = "预设 %s%s\n战技：%s\n秘法：%s" % [
		pname, "（未保存）" if _rl_skills_dirty else "",
		"、".join(names) if not names.is_empty() else "无",
		"、".join(pnames) if not pnames.is_empty() else "无"]
	if _rl_skills_equip_btn != null and is_instance_valid(_rl_skills_equip_btn):
		_rl_skills_equip_btn.disabled = is_base
		_rl_skills_equip_btn.text = "基础战技（固定）" if is_base else ("从预设卸下" if eq else "装入预设")
		_rl_skills_equip_btn.add_theme_color_override("font_color", Color("#c9b98a") if is_base else (Color("#ffd6d6") if eq else Color("#eaeaea")))


func _rl_refresh_skills_status() -> void:
	if _rl_skills_status == null or not is_instance_valid(_rl_skills_status):
		return
	if _rl_skills_dirty and _rl_skills_status.text.ends_with("未保存）"):
		return
	var entry := _rl_skills_preset_entry(_rl_skills_class)
	var slots: Array = entry.get("slots", [])
	var pname := _rl_preset_display_name(slots[_rl_skills_slot], _rl_skills_slot) if _rl_skills_slot < slots.size() else "预设 %d" % (_rl_skills_slot + 1)
	var pcap := _rl_skills_passive_cap_now()
	var head := "编辑 %s" % pname if _rl_skills_editing else "查看 %s" % pname
	_rl_skills_status.text = "%s%s · 战技 %d/%d · 秘法 %d/%d（破局者 Lv.%d）" % [
		head, "（未保存）" if _rl_skills_dirty else "",
		mini(RL_DATA.BASE_SKILL_COUNT + _rl_skills_skills.size(), RL_DATA.TOTAL_SKILL_SLOTS), RL_DATA.TOTAL_SKILL_SLOTS,
		_rl_skills_passives.size(), pcap, _rl_skills_break_level]


func _rl_reset_skills_default() -> void:
	_rl_skills_skills = RL_DATA.default_skills_for(_rl_skills_class)
	_rl_skills_passives = RL_DATA.default_passives_for(_rl_skills_class)
	if _rl_skills_passives.size() > _rl_skills_passive_cap_now():
		_rl_skills_passives.resize(_rl_skills_passive_cap_now())
	_rl_skills_dirty = true
	_rl_skills_sync_slot_memory()
	_rl_refresh_skills_view()
	if _rl_skills_status != null and is_instance_valid(_rl_skills_status):
		_rl_skills_status.text = "预设 %s 已恢复默认（尚未保存）" % _rl_preset_display_name(_rl_skills_preset_entry(_rl_skills_class).get("slots", [])[_rl_skills_slot], _rl_skills_slot)


func _rl_save_skills_preset() -> void:
	_rl_skills_sync_slot_memory()
	var store = _rl_store()
	var entry := _rl_skills_preset_entry(_rl_skills_class)
	var slots: Array = entry.get("slots", [])
	var pname := _rl_preset_display_name(slots[_rl_skills_slot], _rl_skills_slot) if _rl_skills_slot < slots.size() else "预设 %d" % (_rl_skills_slot + 1)
	if store.save_skill_presets(_rl_skills_presets):
		_rl_skills_dirty = false
		_rl_page_note = "已保存 %s 的 %s" % [RL_DATA.class_name_of(_rl_skills_class), pname]
		_rl_refresh_skills_view()
		if _rl_skills_status != null and is_instance_valid(_rl_skills_status):
			_rl_skills_status.text = "已保存 %s（战技 %d/%d · 秘法 %d/%d）" % [
				pname, mini(RL_DATA.BASE_SKILL_COUNT + _rl_skills_skills.size(), RL_DATA.TOTAL_SKILL_SLOTS), RL_DATA.TOTAL_SKILL_SLOTS,
				_rl_skills_passives.size(), _rl_skills_passive_cap_now()]
	else:
		if _rl_skills_status != null and is_instance_valid(_rl_skills_status):
			_rl_skills_status.text = "保存失败：仓库写入不可用"


func _rl_refresh_skill_detail_hint() -> void:
	_rl_refresh_skill_detail()


func _rl_break_preview_stats(cid: String, mults: Dictionary) -> Dictionary:
	var cls: Dictionary = RL_DATA.class_by_id(cid)
	return {
		"atk": float(cls.get("atk", 0.0)) * float(mults.get("atk", 1.0)),
		"def": float(cls.get("def", 0.0)) * float(mults.get("def", 1.0)),
		"hp": float(cls.get("hp", 0.0)) * float(mults.get("hp", 1.0)),
	}


func _rl_break_stat_row(cid: String, stat: String, upgrades: Dictionary, shards: int, bt: int) -> Control:
	var selected := stat == _rl_break_stat
	var all_mults: Dictionary = RL_DATA.break_class_mults(cid, upgrades)
	var cur_mult := float(all_mults.get(stat, 1.0))
	var next_mult := cur_mult + RL_DATA.BREAK_STAT_UPGRADE_STEP
	var counts: Dictionary = upgrades.get(cid, {}) if upgrades.get(cid, {}) is Dictionary else {}
	var now_stats := _rl_break_preview_stats(cid, all_mults)
	var next_mults: Dictionary = all_mults.duplicate()
	next_mults[stat] = next_mult
	var next_stats := _rl_break_preview_stats(cid, next_mults)
	var cost: int = RL_DATA.break_stat_cost(stat)
	var stat_name := String(RL_DATA.BREAK_STAT_NAMES.get(stat, stat))
	var short_name := String({"atk": "攻", "def": "防", "hp": "命"}.get(stat, "?"))
	var level: int = RL_DATA.break_level_from_upgrades(upgrades)
	var at_level_cap: bool = level >= RL_DATA.break_max_level_for(bt)
	var at_class_cap: bool = RL_DATA.break_class_total_upgrades(upgrades, cid) >= RL_DATA.break_class_stat_cap(bt)
	var blocked := at_level_cap or at_class_cap
	var btn := Button.new()
	btn.name = "RlBreakStat_" + stat
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(0, 72)
	var border := GOLD if selected else Color(LINE.r, LINE.g, LINE.b, 0.9)
	var n_box := _flat_box(Color(0.10, 0.15, 20.0 / 100.0, 0.94) if selected else Color(0.055, 0.088, 0.125, 0.85),
			border, 2 if selected else 1, 4)
	var h_box := _flat_box(Color(0.12, 0.18, 0.23, 0.96) if selected else Color(0.075, 0.115, 0.155, 0.95),
			GOLD if selected else LINE, 2 if selected else 1, 4)
	btn.add_theme_stylebox_override("normal", n_box)
	btn.add_theme_stylebox_override("hover", h_box)
	btn.add_theme_stylebox_override("pressed", n_box)
	GameTheme.attach_click_fx(btn)
	btn.pressed.connect(func():
		_rl_pick_break_stat(stat))
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.offset_left = 10.0
	margin.offset_right = -10.0
	margin.offset_top = 5.0
	margin.offset_bottom = -5.0
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(36, 36)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bbox := StyleBoxFlat.new()
	bbox.bg_color = Color(0.16, 0.12, 0.04, 0.9) if selected else Color(0.08, 0.12, 0.16, 0.85)
	bbox.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.75 if selected else 0.35)
	bbox.set_border_width_all(1)
	bbox.set_corner_radius_all(18)
	badge.add_theme_stylebox_override("panel", bbox)
	row.add_child(badge)
	var char_lbl := GameTheme.label(short_name, 17, GOLD if selected else TEXT)
	char_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	char_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	char_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(char_lbl)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var line1 := HBoxContainer.new()
	line1.add_theme_constant_override("separation", 8)
	line1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(line1)
	var nm := GameTheme.label(stat_name, 16, GOLD if selected else TEXT)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line1.add_child(nm)
	var base_now := float(now_stats.get(stat, 0.0))
	var base_next := float(next_stats.get(stat, 0.0))
	var val_text := ("基础 %.1f" % base_now) if blocked else ("基础 %.1f → %.1f" % [base_now, base_next])
	var val_lbl := GameTheme.label(val_text, 14, GOLD if not blocked else TEXT_DIM)
	val_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line1.add_child(val_lbl)
	var line2_text := "×%.2f → ×%.2f · 耗 %d 残片 · 已强化 %d" % [cur_mult, next_mult, cost, int(counts.get(stat, 0))]
	if at_level_cap:
		line2_text = "×%.2f · 等级已达上限，突破后可继续强化" % cur_mult
	elif at_class_cap:
		line2_text = "×%.2f · 本职业强化已达上限，突破后可提升" % cur_mult
	var line2 := GameTheme.label(line2_text, 10, Color(0.72, 0.80, 0.88) if shards >= cost and not blocked else Color("#d99a9a") if not blocked else Color(0.78, 0.70, 0.58))
	line2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(line2)
	return btn


func _rl_info_box(title: String, value: String, accent: Color, highlight: bool = false) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _flat_box(
			Color(0.10, 0.15, 0.20, 0.94) if highlight else Color(0.055, 0.088, 0.125, 0.86),
			Color(accent.r, accent.g, accent.b, 0.85 if highlight else 0.38), 2 if highlight else 1, 5))
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 12)
	mg.add_theme_constant_override("margin_right", 12)
	mg.add_theme_constant_override("margin_top", 7)
	mg.add_theme_constant_override("margin_bottom", 7)
	panel.add_child(mg)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	mg.add_child(row)
	var t := GameTheme.label(title, 12, TEXT_DIM)
	t.custom_minimum_size = Vector2(76, 0)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(t)
	var v := GameTheme.label(value, 13, accent)
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	return panel


func _open_roguelike_break_page() -> void:
	var cid := _rl_break_cid
	if cid == "" or RL_DATA.class_by_id(cid).is_empty():
		cid = _rl_page_class
		if cid == "" or RL_DATA.class_by_id(cid).is_empty():
			cid = "triangle"
	_rl_break_cid = cid
	if not RL_DATA.BREAK_STAT_KEYS.has(_rl_break_stat):
		_rl_break_stat = "atk"
	_rl_break_note = ""
	_rl_break_focus = false
	var body := _make_page("rl_break", "破局者", "BREAKTHROUGH", "大厅", _open_roguelike_lobby_page)
	_brk_tabs = HBoxContainer.new()
	_brk_tabs.name = "RlBreakClassTabs"
	_brk_tabs.add_theme_constant_override("separation", 10)
	body.add_child(_brk_tabs)
	_brk_note_lbl = GameTheme.label("", 12, TEXT_DIM)
	_brk_note_lbl.name = "RlBreakNote"
	_brk_note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_brk_note_lbl)

	var main := HBoxContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 16)
	body.add_child(main)

	_brk_ring = RL_BREAK_RING.new()
	_brk_ring.name = "RlBreakRing"
	_brk_ring.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_brk_ring.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_brk_ring.custom_minimum_size = Vector2(420, 390)
	main.add_child(_brk_ring)
	_brk_ring.stat_selected.connect(func(stat): _rl_pick_break_stat(stat))
	_brk_ring.focus_cleared.connect(_rl_clear_break_focus)

	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(386, 0)
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel", _flat_box(Color(0.045, 0.075, 0.105, 0.92),
			Color(0.35, 0.45, 0.55, 0.45), 1, 6))
	main.add_child(right_panel)
	var right_mg := MarginContainer.new()
	right_mg.add_theme_constant_override("margin_left", 14)
	right_mg.add_theme_constant_override("margin_right", 14)
	right_mg.add_theme_constant_override("margin_top", 10)
	right_mg.add_theme_constant_override("margin_bottom", 10)
	right_panel.add_child(right_mg)
	var right_col := VBoxContainer.new()
	right_col.add_theme_constant_override("separation", 4)
	right_mg.add_child(right_col)

	var info_row := HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 12)
	right_col.add_child(info_row)
	var lv_box := VBoxContainer.new()
	lv_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv_box.add_theme_constant_override("separation", 0)
	info_row.add_child(lv_box)
	lv_box.add_child(GameTheme.label("破局者等级（四职业通用）", 10, CYAN))
	_brk_level_lbl = GameTheme.label("", 22, GOLD)
	_brk_level_lbl.name = "RlBreakLevel"
	lv_box.add_child(_brk_level_lbl)
	var sh_box := VBoxContainer.new()
	sh_box.custom_minimum_size = Vector2(108, 0)
	sh_box.add_theme_constant_override("separation", 0)
	info_row.add_child(sh_box)
	var sh_head := GameTheme.label("持有残片", 10, CYAN)
	sh_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sh_box.add_child(sh_head)
	_brk_shards_lbl = GameTheme.label("", 22, GOLD)
	_brk_shards_lbl.name = "RlBreakShards"
	_brk_shards_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sh_box.add_child(_brk_shards_lbl)
	_brk_cap_lbl = GameTheme.label("", 11, TEXT_DIM)
	_brk_cap_lbl.name = "RlBreakCap"
	_brk_cap_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_col.add_child(_brk_cap_lbl)

	_brk_right_box = VBoxContainer.new()
	_brk_right_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_brk_right_box.add_theme_constant_override("separation", 4)
	right_col.add_child(_brk_right_box)

	_brk_lack_lbl = GameTheme.label("", 12, Color("#ec8a8a"))
	_brk_lack_lbl.name = "RlBreakLack"
	_brk_lack_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right_col.add_child(_brk_lack_lbl)
	_brk_up_btn = GameTheme.make_button("", Color("#3d6b52"), 14, 16)
	_brk_up_btn.name = "RlBreakUpgrade"
	_brk_up_btn.custom_minimum_size = Vector2(0, 40)
	_brk_up_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_brk_up_btn.pressed.connect(_rl_on_break_upgrade)
	right_col.add_child(_brk_up_btn)
	_brk_bt_btn = GameTheme.make_button("", Color("#6a4d2d"), 13, 14)
	_brk_bt_btn.name = "RlBreakThrough"
	_brk_bt_btn.custom_minimum_size = Vector2(0, 40)
	_brk_bt_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_brk_bt_btn.pressed.connect(_rl_on_break_through)
	right_col.add_child(_brk_bt_btn)
	var hint := GameTheme.label("等级与秘法上限四职业通用；基础值 = 职业基础 × 倍率。", 10, TEXT_DIM)
	right_col.add_child(hint)

	_refresh_break_page(false)
	if _brk_ring != null and is_instance_valid(_brk_ring):
		_brk_ring.call("play_intro")


func _refresh_break_page(animate: bool = true) -> void:
	if _page == null or not is_instance_valid(_page) or _page_kind != "rl_break":
		return
	if _brk_right_box == null or not is_instance_valid(_brk_right_box):
		return
	var store = _rl_store()
	var brk_up: Dictionary = store.load_break_upgrades()
	var level: int = RL_DATA.break_level_from_upgrades(brk_up)
	var bt: int = int(store.load_break_breakthroughs())
	var max_level: int = RL_DATA.break_max_level_for(bt)
	var class_cap: int = RL_DATA.break_class_stat_cap(bt)
	var shards: int = int(store.load_relic_shards())
	var pcap: int = RL_DATA.break_passive_cap(level)
	var cid := _rl_break_cid
	var cls: Dictionary = RL_DATA.class_by_id(cid)
	if cls.is_empty():
		cid = "triangle"
		cls = RL_DATA.class_by_id(cid)
		_rl_break_cid = cid
	if not RL_DATA.BREAK_STAT_KEYS.has(_rl_break_stat):
		_rl_break_stat = "atk"
	var all_mults: Dictionary = RL_DATA.break_class_mults(cid, brk_up)
	var counts: Dictionary = brk_up.get(cid, {}) if brk_up.get(cid, {}) is Dictionary else {}
	var class_used: int = RL_DATA.break_class_total_upgrades(brk_up, cid)
	var at_level_cap: bool = level >= max_level
	var at_class_cap: bool = class_used >= class_cap
	var bt_cost: int = RL_DATA.breakthrough_cost(bt)

	if _brk_tabs != null and is_instance_valid(_brk_tabs):
		_rl_clear_children(_brk_tabs)
		for tab_cls in RL_DATA.CLASSES:
			var tab_cid := String(tab_cls.get("id", ""))
			var tab_btn := GameTheme.make_button(String(tab_cls.get("name", tab_cid)),
					Color("#445f3c") if tab_cid == cid else Color("#243247"), 15, 22)
			tab_btn.name = "RlBreakClass_" + tab_cid
			tab_btn.pressed.connect(func(): _rl_on_break_class(tab_cid))
			_brk_tabs.add_child(tab_btn)
	if _brk_level_lbl != null and is_instance_valid(_brk_level_lbl):
		_brk_level_lbl.text = "Lv.%d / %d" % [level, max_level]
	if _brk_cap_lbl != null and is_instance_valid(_brk_cap_lbl):
		_brk_cap_lbl.text = "秘法上限 %d / %d · 本职业强化 %d / %d" % [pcap, RL_DATA.MAX_PASSIVES, class_used, class_cap]
	if _brk_shards_lbl != null and is_instance_valid(_brk_shards_lbl):
		_brk_shards_lbl.text = "%d" % shards
	var note_text := _rl_break_note
	if note_text == "":
		if _rl_break_focus:
			note_text = "已聚焦 %s：数值在圆环中央放大，背景圆环虚化；右侧查看强化前后变化。" % String(RL_DATA.BREAK_STAT_NAMES.get(_rl_break_stat, _rl_break_stat))
		else:
			note_text = "点击圆环节点，数值会在中央放大并显示强化详情；再次点击或点空白处收起。"
	if _brk_note_lbl != null and is_instance_valid(_brk_note_lbl):
		_brk_note_lbl.text = note_text
		_brk_note_lbl.add_theme_color_override("font_color", GOLD if _rl_break_note != "" else TEXT_DIM)

	var stat_s := _rl_break_stat
	var next_mults: Dictionary = all_mults.duplicate()
	next_mults[stat_s] = float(all_mults.get(stat_s, 1.0)) + RL_DATA.BREAK_STAT_UPGRADE_STEP
	var now_stats := _rl_break_preview_stats(cid, all_mults)
	var next_stats := _rl_break_preview_stats(cid, next_mults)
	if _brk_ring != null and is_instance_valid(_brk_ring):
		_brk_ring.call("setup", cid, cls, brk_up, stat_s, all_mults, level, now_stats, next_stats, bt, class_cap)
		_brk_ring.call("set_focus", _rl_break_focus)
		if animate:
			_brk_ring.call("set_selected", stat_s, true)

	if _brk_right_box == null or not is_instance_valid(_brk_right_box):
		return
	_rl_clear_children(_brk_right_box)
	var stat_name := String(RL_DATA.BREAK_STAT_NAMES.get(stat_s, stat_s))
	var stat_short := String({"atk": "攻击", "def": "防御", "hp": "生命"}.get(stat_s, stat_s))
	var cur_mult := float(all_mults.get(stat_s, 1.0))
	var next_mult := cur_mult + RL_DATA.BREAK_STAT_UPGRADE_STEP
	var cost: int = RL_DATA.break_stat_cost(stat_s)
	var cur_base := float(now_stats.get(stat_s, 0.0))
	var next_base := float(next_stats.get(stat_s, 0.0))
	var blocked := at_level_cap or at_class_cap
	var can_afford := shards >= cost

	_brk_right_box.add_child(GameTheme.label("属性详情 · %s" % String(cls.get("name", cid)), 12, CYAN))
	var stat_title := GameTheme.label("%s 强化" % stat_name, 22, GOLD)
	stat_title.name = "RlBreakStatTitle"
	_brk_right_box.add_child(stat_title)
	_brk_right_box.add_child(_rl_info_box("当前数值", "基础 %.1f · 倍率 ×%.2f" % [cur_base, cur_mult], TEXT, false))
	var arrow_lbl := GameTheme.label("▼  强化后", 10, TEXT_DIM)
	arrow_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_brk_right_box.add_child(arrow_lbl)
	var after_text := "基础 %.1f · 倍率 ×%.2f" % [next_base, next_mult]
	if at_level_cap:
		after_text = "等级已达上限，先突破后才能继续强化"
	elif at_class_cap:
		after_text = "本职业强化已达上限，需突破提升上限"
	_brk_right_box.add_child(_rl_info_box("强化后", after_text, GOLD if not blocked else Color("#d8b47a"), not blocked))
	_brk_right_box.add_child(GameTheme.label("三项属性变化", 12, CYAN))
	var attr_lines: PackedStringArray = PackedStringArray()
	for key in RL_DATA.BREAK_STAT_KEYS:
		var key_s := String(key)
		var key_name := String(RL_DATA.BREAK_STAT_NAMES.get(key_s, key_s))
		var s_now := float(now_stats.get(key_s, 0.0))
		var s_next := float(next_stats.get(key_s, 0.0))
		var m_now := float(all_mults.get(key_s, 1.0))
		if key_s == stat_s:
			attr_lines.append("%s  %.1f → %.1f  ×%.2f → ×%.2f" % [key_name, s_now, s_next, m_now, m_now + RL_DATA.BREAK_STAT_UPGRADE_STEP])
		else:
			attr_lines.append("%s  %.1f  ×%.2f" % [key_name, s_now, m_now])
	_brk_right_box.add_child(_rl_info_box("三项属性", "\n".join(attr_lines), Color(0.86, 0.91, 0.96), false))
	var cost_txt := "%d 残片 ｜ 持有 %d" % [cost, shards]
	var cost_col := GOLD if can_afford and not blocked else Color("#e08a8a")
	_brk_right_box.add_child(_rl_info_box("本次消耗", cost_txt, cost_col, false))
	if at_level_cap:
		_brk_right_box.add_child(_rl_info_box("等级上限", "Lv.%d / %d 已满。突破消耗 %d 残片：等级上限 → Lv.%d，职业强化上限 → %d。" % [
				level, max_level, bt_cost, max_level + RL_DATA.BREAK_STEP_LEVELS, class_cap + RL_DATA.BREAK_CLASS_CAP_PER_BREAK],
				GOLD if shards >= bt_cost else Color("#e08a8a"), true))
	elif at_class_cap:
		_brk_right_box.add_child(_rl_info_box("职业上限", "本职业强化 %d / %d 已满；突破后可提升至 %d。" % [class_used, class_cap, class_cap + RL_DATA.BREAK_CLASS_CAP_PER_BREAK],
				Color("#f0c040"), true))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_brk_right_box.add_child(spacer)
	var desc := GameTheme.label("开局基础值 = 职业基础 × 倍率，再加装备固定加成；职业强化上限随突破提升。", 10, TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_brk_right_box.add_child(desc)

	if _brk_up_btn != null and is_instance_valid(_brk_up_btn):
		_brk_up_btn.visible = not at_level_cap
		if at_level_cap:
			_brk_up_btn.text = "等级已达上限 · 请先突破"
			_brk_up_btn.disabled = true
		elif at_class_cap:
			_brk_up_btn.text = "本职业强化已达上限"
			_brk_up_btn.disabled = true
		else:
			_brk_up_btn.text = "消耗 %d 残片强化  %s ×%.2f → ×%.2f" % [cost, stat_short, cur_mult, next_mult]
			_brk_up_btn.disabled = not can_afford
	if _brk_bt_btn != null and is_instance_valid(_brk_bt_btn):
		_brk_bt_btn.visible = at_level_cap
		_brk_bt_btn.text = "突破等级上限  ·  消耗 %d 残片" % bt_cost
		_brk_bt_btn.disabled = shards < bt_cost
	if _brk_lack_lbl != null and is_instance_valid(_brk_lack_lbl):
		if at_level_cap:
			_brk_lack_lbl.visible = shards < bt_cost
			_brk_lack_lbl.text = "突破还差 %d 残片" % maxi(0, bt_cost - shards)
		elif at_class_cap:
			_brk_lack_lbl.visible = false
		else:
			_brk_lack_lbl.visible = not can_afford
			_brk_lack_lbl.text = "还差 %d 残片" % maxi(0, cost - shards)


func _rl_on_break_class(cid: String) -> void:
	Sfx.play("keypress")
	_rl_break_cid = cid
	_rl_break_stat = "atk"
	_rl_break_note = ""
	_rl_break_focus = false
	_refresh_break_page(true)


func _rl_pick_break_stat(stat: String) -> void:
	if not RL_DATA.BREAK_STAT_KEYS.has(stat):
		return
	var toggle_off := stat == _rl_break_stat and _rl_break_focus
	_rl_break_stat = stat
	_rl_break_focus = not toggle_off
	_rl_break_note = ""
	_refresh_break_page(true)


func _rl_clear_break_focus() -> void:
	if not _rl_break_focus:
		return
	_rl_break_focus = false
	_rl_break_note = ""
	_refresh_break_page(false)


func _rl_on_break_upgrade() -> void:
	var store = _rl_store()
	var res: Dictionary = store.upgrade_break_stat(_rl_break_cid, _rl_break_stat)
	var ok := bool(res.get("ok", false))
	if ok:
		_rl_break_note = "强化成功：%s·%s 倍率升至 ×%.2f（消耗 %d 残片，剩余 %d，破局者 Lv.%d）" % [
				RL_DATA.class_name_of(_rl_break_cid), String(RL_DATA.BREAK_STAT_NAMES.get(_rl_break_stat, _rl_break_stat)),
				float(res.get("value", 1.0)), int(res.get("cost", 0)), int(res.get("shards", 0)), int(res.get("level", 1))]
	else:
		_rl_break_note = "强化失败：%s" % String(res.get("reason", "未知原因"))
	_refresh_break_page(false)
	if ok and _brk_ring != null and is_instance_valid(_brk_ring):
		_brk_ring.call("play_upgrade", _rl_break_stat)


func _rl_on_break_through() -> void:
	var store = _rl_store()
	var res: Dictionary = store.breakthrough_break()
	if bool(res.get("ok", false)):
		_rl_break_note = "突破成功：等级上限提升至 Lv.%d，职业强化上限提升至 %d（消耗 %d 残片，剩余 %d）" % [
				int(res.get("max_level", 0)), RL_DATA.break_class_stat_cap(int(res.get("breakthroughs", 0))),
				int(res.get("cost", 0)), int(res.get("shards", 0))]
	else:
		_rl_break_note = "突破失败：%s" % String(res.get("reason", "未知原因"))
	_refresh_break_page(false)
	if bool(res.get("ok", false)) and _brk_ring != null and is_instance_valid(_brk_ring):
		_brk_ring.call("play_breakthrough")


func _rl_upgrade_find(items: Array, uid: String) -> Dictionary:
	for it in items:
		if it is Dictionary and String((it as Dictionary).get("uid", "")) == uid:
			return it
	return {}


func _rl_on_upgrade_item_pressed(uid: String) -> void:
	if uid == "":
		return
	var equipped: Dictionary = _rl_store().equipped_slots(_rl_upgrade_cid)
	for slot in RL_DATA.EQUIP_SLOTS:
		var slot_s := String(slot)
		if equipped.has(slot_s) and String((equipped[slot_s] as Dictionary).get("uid", "")) == uid:
			_rl_on_upgrade_slot_pressed(slot_s)
			return
	if _rl_upgrade_slot != "" and equipped.has(_rl_upgrade_slot):
		_rl_on_upgrade_slot_pressed(_rl_upgrade_slot)


## 点击合并后的装备槽卡片：已装备 → 打开详情培养；空槽 → 打开装备选择面板。
func _rl_on_upgrade_slot_pressed(slot: String) -> void:
	if not RL_DATA.EQUIP_SLOTS.has(slot):
		return
	if not _rl_upgrade_preview.is_empty():
		_rl_upgrade_note = "请先选择保留新词条或放弃洗练结果"
		_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")
		return
	var equipped: Dictionary = _rl_store().equipped_item(_rl_upgrade_cid, slot)
	if equipped.is_empty():
		_rl_open_slot_picker(_rl_upgrade_cid, slot, _open_roguelike_upgrade_page.bind(_rl_upgrade_cid))
		return
	_rl_upgrade_view = "detail"
	_rl_upgrade_slot = slot
	_rl_upgrade_uid = String(equipped.get("uid", ""))
	_rl_upgrade_subtab = "train"
	_rl_upgrade_train_tab = "enhance"
	_rl_upgrade_locks = []
	_rl_upgrade_preview = {}
	_rl_upgrade_note = ""
	_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")


func _rl_on_upgrade_back() -> void:
	if not _rl_upgrade_preview.is_empty():
		_rl_upgrade_note = "请先选择保留新词条或放弃洗练结果"
		_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")
		return
	_rl_upgrade_view = "slots"
	_rl_upgrade_note = ""
	_rl_upgrade_locks = []
	_rl_upgrade_preview = {}
	_open_roguelike_upgrade_page(_rl_upgrade_cid, "slots")
	# 保持返回后的槽位展示
	_rl_upgrade_view = "slots"


func _rl_on_upgrade_mode(tab: String) -> void:
	if not _rl_upgrade_preview.is_empty():
		_rl_upgrade_note = "请先选择保留新词条或放弃洗练结果"
		_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")
		return
	_rl_upgrade_subtab = tab
	_rl_upgrade_locks = []
	_rl_upgrade_note = ""
	_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")


func _rl_on_upgrade_train(tab: String) -> void:
	if not _rl_upgrade_preview.is_empty():
		_rl_upgrade_note = "请先选择保留新词条或放弃洗练结果"
		_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")
		return
	_rl_upgrade_train_tab = tab
	_rl_upgrade_locks = []
	_rl_upgrade_note = ""
	_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")


func _rl_on_upgrade_enhance() -> void:
	var store = _rl_store()
	var slot := _rl_upgrade_slot
	if slot == "":
		_rl_upgrade_note = "请先选择要培养的装备槽"
		_open_roguelike_upgrade_page(_rl_upgrade_cid, "slots")
		return
	var res: Dictionary = store.enhance_slot(_rl_upgrade_cid, slot)
	if bool(res.get("ok", false)):
		var it: Dictionary = res.get("item", {})
		var slot_name := String(RL_DATA.EQUIP_SLOT_NAMES.get(slot, slot))
		_rl_upgrade_note = "强化成功：%s槽位 → +%d（消耗 %d 残片，剩余 %d，更换装备自动继承等级）" % [
			slot_name, int(res.get("level", 0)), int(res.get("cost", 0)), int(res.get("shards", 0))]
	else:
		_rl_upgrade_note = "强化失败：%s" % String(res.get("reason", "未知原因"))
	_rl_upgrade_view = "detail"
	_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")
	if bool(res.get("ok", false)) and _rl_upgrade_ring != null and is_instance_valid(_rl_upgrade_ring):
		_rl_upgrade_ring.call("play_enhance")


func _rl_toggle_upgrade_lock(index: int) -> void:
	var cur: Dictionary = _rl_store().equipped_item(_rl_upgrade_cid, _rl_upgrade_slot)
	if cur.is_empty():
		return
	var sub_count := (cur.get("subs", []) as Array).size()
	if sub_count <= 0 or index < 0 or index >= sub_count:
		return
	var locks: Array = _rl_upgrade_locks.duplicate()
	var max_locks := mini(RL_DATA.REFINE_MAX_LOCKS, maxi(0, sub_count - 1))
	if locks.has(index):
		locks.erase(index)
		_rl_upgrade_note = ""
	elif locks.size() >= max_locks:
		_rl_upgrade_note = "最多可锁定 %d 条子词条" % max_locks
	else:
		locks.append(index)
		_rl_upgrade_note = ""
	_rl_upgrade_locks = RL_DATA.clean_refine_locks(locks, sub_count)
	_rl_upgrade_preview = {}
	_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")


func _rl_on_upgrade_refine_preview() -> void:
	var store = _rl_store()
	var cur: Dictionary = store.equipped_item(_rl_upgrade_cid, _rl_upgrade_slot)
	if cur.is_empty():
		_rl_upgrade_note = "找不到这件装备"
		_open_roguelike_upgrade_page(_rl_upgrade_cid, "slots")
		return
	var res: Dictionary = store.preview_refine_item(_rl_upgrade_uid, _rl_upgrade_locks)
	if not bool(res.get("ok", false)):
		_rl_upgrade_note = String(res.get("reason", "洗练失败"))
		_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")
		return
	_rl_upgrade_preview = res
	_rl_upgrade_note = "洗练完成：已消耗 %d 洗练石，请选择保留原词条或新词条" % int(res.get("cost", 0))
	_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")


func _rl_on_upgrade_refine_apply(keep_new: bool) -> void:
	if _rl_upgrade_preview.is_empty():
		return
	var res: Dictionary = _rl_upgrade_preview
	var key := "new" if keep_new else "old"
	var chosen: Dictionary = res.get(key, {}) if res.get(key, {}) is Dictionary else {}
	var use_subs: Array = chosen.get("subs", [])
	var applied: Dictionary = _rl_store().apply_refine_item(_rl_upgrade_uid, use_subs, 0)
	if bool(applied.get("ok", false)):
		_rl_upgrade_note = "已保留%s词条（洗练石剩余 %d）" % ["新" if keep_new else "原", int(applied.get("stones", 0))]
	else:
		_rl_upgrade_note = "应用词条失败：%s" % String(applied.get("reason", ""))
	_rl_upgrade_preview = {}
	_rl_upgrade_locks = []
	_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")
	if bool(applied.get("ok", false)) and _rl_upgrade_ring != null and is_instance_valid(_rl_upgrade_ring):
		_rl_upgrade_ring.call("play_pulse")


func _rl_on_upgrade_replace() -> void:
	if _rl_upgrade_slot == "":
		return
	_rl_open_slot_picker(_rl_upgrade_cid, _rl_upgrade_slot,
		_open_roguelike_upgrade_page.bind(_rl_upgrade_cid, "detail"))


func _rl_upgrade_tab_btn(text: String, active: bool, callback: Callable, node_name: String) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(0, 34)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", GOLD if active else TEXT_DIM)
	btn.add_theme_color_override("font_hover_color", Color(1, 1, 1, 0.95))
	btn.add_theme_color_override("font_pressed_color", GOLD)
	btn.add_theme_color_override("font_focus_color", GOLD)
	btn.add_theme_stylebox_override("normal", _flat_box(
		Color(0.085, 0.13, 0.18, 0.96) if active else Color(0.04, 0.065, 0.10, 0.85),
		Color(GOLD.r, GOLD.g, GOLD.b, 0.82 if active else 0.35), 1, 5))
	btn.add_theme_stylebox_override("hover", _flat_box(Color(0.10, 0.15, 0.20, 0.96),
		Color(GOLD.r, GOLD.g, GOLD.b, 0.75), 1, 5))
	btn.add_theme_stylebox_override("pressed", _flat_box(Color(0.08, 0.125, 0.175, 0.96),
		Color(GOLD.r, GOLD.g, GOLD.b, 0.9), 1, 5))
	GameTheme.attach_click_fx(btn)
	btn.pressed.connect(callback)
	return btn


func _rl_upgrade_value_box(title: String, value: String, accent: Color, highlight: bool = false) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _flat_box(
		Color(0.10, 0.15, 0.20, 0.94) if highlight else Color(0.055, 0.088, 0.125, 0.86),
		Color(accent.r, accent.g, accent.b, 0.85 if highlight else 0.36), 2 if highlight else 1, 5))
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 10)
	mg.add_theme_constant_override("margin_right", 10)
	mg.add_theme_constant_override("margin_top", 6)
	mg.add_theme_constant_override("margin_bottom", 6)
	panel.add_child(mg)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	mg.add_child(row)
	var t := GameTheme.label(title, 11, TEXT_DIM)
	t.custom_minimum_size = Vector2(56, 0)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(t)
	var v := GameTheme.label(value, 13, accent)
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)
	return panel


func _rl_upgrade_cost_box(lines: Array, button: Control) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _flat_box(Color(0.05, 0.082, 0.12, 0.95),
		Color(GOLD.r, GOLD.g, GOLD.b, 0.30), 1, 5))
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 12)
	mg.add_theme_constant_override("margin_right", 12)
	mg.add_theme_constant_override("margin_top", 8)
	mg.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(mg)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	mg.add_child(col)
	for line in lines:
		var line_d: Dictionary = line
		var lc: Color = line_d.get("color", TEXT)
		var lbl := GameTheme.label(String(line_d.get("text", "")), int(line_d.get("size", 13)), lc)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(lbl)
	if button != null:
		col.add_child(button)
	return panel


func _rl_refine_subs_panel(title: String, subs: Array, border_col: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _flat_box(Color(0.055, 0.088, 0.125, 0.88), border_col, 1, 5))
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 10)
	mg.add_theme_constant_override("margin_right", 10)
	mg.add_theme_constant_override("margin_top", 8)
	mg.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(mg)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	mg.add_child(col)
	col.add_child(GameTheme.label(title, 12, GOLD if border_col.a > 0.7 else TEXT_DIM))
	for i in subs.size():
		var sdict: Dictionary = subs[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		col.add_child(row)
		var tag := GameTheme.label("子%d" % (i + 1), 10, Color(0.62, 0.70, 0.78, 0.8))
		tag.custom_minimum_size = Vector2(24, 0)
		row.add_child(tag)
		row.add_child(GameTheme.label(RL_DATA.stat_value_text(String(sdict.get("stat", "")),
			float(sdict.get("value", 0.0))), 12, Color("#dbe5f0")))
	return panel


func _rl_upgrade_build_enhance(parent: VBoxContainer, cur: Dictionary, shards: int) -> void:
	var level := RL_DATA.enhance_level(cur)
	var is_max := level >= RL_DATA.MAX_ENHANCE
	var next_level := mini(level + 1, RL_DATA.MAX_ENHANCE)
	var cost := RL_DATA.enhance_cost(level)
	parent.add_child(GameTheme.label("槽位强化预览（等级由槽位继承，换装保留）", 13, GOLD))
	var main: Dictionary = cur.get("main", {})
	var main_stat := String(main.get("stat", ""))
	var step := float(RL_DATA.ENHANCE_STEP.get(String(cur.get("slot", "")), 1.0))
	var main_before := float(main.get("value", 0.0)) + step * float(level)
	var main_after := main_before + step
	var main_val := "%s  →  %s" % [RL_DATA.stat_value_text(main_stat, main_before),
		RL_DATA.stat_value_text(main_stat, main_after) if not is_max else "已满级"]
	parent.add_child(_rl_upgrade_value_box("主词条", main_val, GOLD, true))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	parent.add_child(grid)
	var sub: Dictionary = cur.get("sub", {})
	if not sub.is_empty():
		grid.add_child(_rl_upgrade_value_box("副词条",
			RL_DATA.stat_value_text(String(sub.get("stat", "")), float(sub.get("value", 0.0))),
			Color(0.90, 0.82, 0.60, 0.95)))
	var subs: Array = cur.get("subs", [])
	for i in subs.size():
		var sdict: Dictionary = subs[i]
		grid.add_child(_rl_upgrade_value_box("子词条 %d" % (i + 1),
			RL_DATA.stat_value_text(String(sdict.get("stat", "")), float(sdict.get("value", 0.0))),
			Color(0.76, 0.84, 0.93)))
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(fill)
	var btn := GameTheme.make_button("已满级" if is_max else "强化槽位到 +%d" % next_level, Color("#3d6b52"), 15, 20)
	btn.name = "UpgradeEnhance"
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.disabled = is_max or shards < cost
	btn.pressed.connect(_rl_on_upgrade_enhance)
	var line_col := Color("#ff7b86") if (not is_max and shards < cost) else (TEXT_DIM if is_max else TEXT)
	parent.add_child(_rl_upgrade_cost_box([
		{"text": "强化消耗 · 残片（绑定槽位）", "size": 13, "color": GOLD},
		{"text": "已满级" if is_max else "需要残片 %d ｜ 当前拥有 %d ｜ 后续换上的装备自动继承 +%d" % [cost, shards, next_level], "size": 14, "color": line_col},
	], btn))


func _rl_upgrade_build_refine(parent: VBoxContainer, cur: Dictionary, stones: int) -> void:
	var subs: Array = cur.get("subs", [])
	parent.add_child(GameTheme.label("洗练 · 锁定词条", 13, GOLD))
	var hint := GameTheme.label("洗练只重随子词条；锁定后该词条保持不变，但每次洗练消耗更多洗练石。", 11, TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(hint)
	if subs.is_empty():
		parent.add_child(GameTheme.label("这件装备没有子词条，无法洗练。", 13, TEXT_DIM))
		return
	var sub_count := subs.size()
	var locks: Array = RL_DATA.clean_refine_locks(_rl_upgrade_locks, sub_count)
	_rl_upgrade_locks = locks
	var max_locks := mini(RL_DATA.REFINE_MAX_LOCKS, maxi(0, sub_count - 1))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	parent.add_child(grid)
	for i in sub_count:
		var sdict: Dictionary = subs[i]
		var locked := locks.has(i)
		var row_panel := PanelContainer.new()
		row_panel.add_theme_stylebox_override("panel", _flat_box(
			Color(0.10, 0.15, 0.20, 0.94) if locked else Color(0.055, 0.088, 0.125, 0.86),
			Color(GOLD.r, GOLD.g, GOLD.b, 0.80) if locked else Color(0.45, 0.55, 0.62, 0.36), 1, 5))
		var mg := MarginContainer.new()
		mg.add_theme_constant_override("margin_left", 10)
		mg.add_theme_constant_override("margin_right", 8)
		mg.add_theme_constant_override("margin_top", 5)
		mg.add_theme_constant_override("margin_bottom", 5)
		row_panel.add_child(mg)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		mg.add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 0)
		row.add_child(info)
		info.add_child(GameTheme.label("子词条 %d" % (i + 1), 10, Color(0.65, 0.72, 0.80, 0.80)))
		info.add_child(GameTheme.label(RL_DATA.stat_value_text(String(sdict.get("stat", "")),
			float(sdict.get("value", 0.0))), 12, GOLD if locked else Color("#dbe5f0")))
		var lock_btn := _ghost_button("已锁定" if locked else "锁定", _rl_toggle_upgrade_lock.bind(i), 11)
		lock_btn.name = "RlUpgradeLock_%d" % i
		lock_btn.custom_minimum_size = Vector2(64, 28)
		lock_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(lock_btn)
		grid.add_child(row_panel)
	var cost := RL_DATA.refine_stone_cost(int(cur.get("rarity", 0)), locks.size())
	var enough := stones >= cost
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(fill)
	var btn := GameTheme.make_button("开始洗练", Color("#3d6b52"), 15, 20)
	btn.name = "RlUpgradeRefineGo"
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.disabled = not enough
	btn.pressed.connect(_rl_on_upgrade_refine_preview)
	var base_cost := RL_DATA.refine_stone_cost(int(cur.get("rarity", 0)), 0)
	parent.add_child(_rl_upgrade_cost_box([
		{"text": "洗练消耗 · 洗练石", "size": 13, "color": GOLD},
		{"text": "本次需要 %d ｜ 当前拥有 %d ｜ 已锁定 %d / %d 条" % [cost, stones, locks.size(), max_locks],
			"size": 13, "color": TEXT if enough else Color("#ff7b86")},
		{"text": "品质基础消耗 %d；锁 1 / 2 / 3 / 4 条依次 ×3 / ×12 / ×32 / ×80" % base_cost,
			"size": 10, "color": Color(0.62, 0.70, 0.78, 0.8)},
	], btn))


func _rl_upgrade_build_refine_preview(parent: VBoxContainer, cur: Dictionary, stones: int) -> void:
	var res: Dictionary = _rl_upgrade_preview
	var old_item: Dictionary = res.get("old", {}) if res.get("old", {}) is Dictionary else {}
	var new_item: Dictionary = res.get("new", {}) if res.get("new", {}) is Dictionary else {}
	parent.add_child(GameTheme.label("洗练结果 · 请选择保留哪一份（已消耗 %d 洗练石）" % int(res.get("cost", 0)), 13, GOLD))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 10)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(cols)
	cols.add_child(_rl_refine_subs_panel("原词条", old_item.get("subs", []), Color(0.72, 0.78, 0.86, 0.55)))
	cols.add_child(_rl_refine_subs_panel("新词条", new_item.get("subs", []), Color(GOLD.r, GOLD.g, GOLD.b, 0.8)))
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(fill)
	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 10)
	parent.add_child(btns)
	var discard := _ghost_button("放弃，保留原词条", _rl_on_upgrade_refine_apply.bind(false), 14)
	discard.name = "RlUpgradeRefineDiscard"
	discard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	discard.custom_minimum_size = Vector2(0, 42)
	btns.add_child(discard)
	var keep := GameTheme.make_button("保留新词条", Color("#3d6b52"), 14, 20)
	keep.name = "RlUpgradeRefineKeep"
	keep.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keep.custom_minimum_size = Vector2(0, 42)
	keep.pressed.connect(_rl_on_upgrade_refine_apply.bind(true))
	btns.add_child(keep)


func _rl_upgrade_build_replace(parent: VBoxContainer, cur: Dictionary) -> void:
	parent.add_child(GameTheme.label("替换装备", 13, GOLD))
	var hint := GameTheme.label("同一件装备只能出阵一处。点击下方按钮打开替换面板，为当前职业的该槽位选择仓库里的其他装备。", 12, TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(hint)
	var slot := String(cur.get("slot", ""))
	var slot_name := String(RL_DATA.EQUIP_SLOT_NAMES.get(slot, slot))
	var equipped: Dictionary = _rl_store().equipped_item(_rl_upgrade_cid, slot)
	var eq_name := _rl_item_title(equipped) if not equipped.is_empty() else "空"
	parent.add_child(_rl_info_box("当前槽位", "%s · %s" % [slot_name, eq_name], GOLD, true))
	parent.add_child(_rl_info_box("当前装备", _rl_item_title(cur), _rl_item_color(cur), false))
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(fill)
	var btn := GameTheme.make_button("打开替换面板", Color("#3d6b52"), 15, 20)
	btn.name = "RlUpgradeReplaceOpen"
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(_rl_on_upgrade_replace)
	parent.add_child(btn)




func _rl_upgrade_build_detail_modal(cur: Dictionary, shards: int, stones: int, note_text: String) -> void:
	if not is_instance_valid(_page):
		return
	var page := _page as Control
	var dim := ColorRect.new()
	dim.name = "RlUpgradeDetailModal"
	dim.z_index = 70
	dim.color = Color(0.01, 0.018, 0.03, 0.78)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_child(dim)
	dim.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_rl_on_upgrade_back())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(center)
	var panel := PanelContainer.new()
	panel.name = "RlUpgradeDetailPanel"
	panel.custom_minimum_size = Vector2(1040, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _flat_box(Color(0.045, 0.072, 0.105, 0.99),
		Color(GOLD.r, GOLD.g, GOLD.b, 0.55), 1, 8))
	center.add_child(panel)
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 22)
	mg.add_theme_constant_override("margin_right", 22)
	mg.add_theme_constant_override("margin_top", 14)
	mg.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(mg)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	mg.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var detail_slot_name := String(RL_DATA.EQUIP_SLOT_NAMES.get(String(cur.get("slot", _rl_upgrade_slot)), _rl_upgrade_slot))
	var title_lbl := GameTheme.label("装备槽详情 · %s" % detail_slot_name, 21, GOLD)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_lbl)
	var close_btn := _ghost_button("返回装备槽", _rl_on_upgrade_back, 12)
	close_btn.name = "RlUpgradeBack"
	close_btn.custom_minimum_size = Vector2(110, 32)
	head.add_child(close_btn)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 12)
	col.add_child(name_row)
	var nm := GameTheme.label(_rl_item_title(cur), 23, _rl_item_color(cur))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(nm)
	var level := RL_DATA.enhance_level(cur)
	name_row.add_child(GameTheme.label("槽位强化 +%d / +%d" % [level, RL_DATA.MAX_ENHANCE], 15,
		GOLD if level < RL_DATA.MAX_ENHANCE else CYAN))
	var slot_text := "部位：%s ｜ 职业：%s ｜ 品质：%s ｜ 强化等级绑定槽位，更换装备自动继承" % [
		String(cur.get("slot_name", cur.get("slot", ""))),
		"通用" if String(cur.get("class_id", "")) == "" else RL_DATA.class_name_of(String(cur.get("class_id", ""))),
		String(cur.get("rarity_name", "白"))]
	col.add_child(GameTheme.label(slot_text, 12, TEXT_DIM))
	if note_text != "":
		var note_lbl := GameTheme.label(note_text, 12, GOLD)
		note_lbl.name = "RlUpgradeNote"
		note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(note_lbl)
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 22)
	col.add_child(cols)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(380, 0)
	cols.add_child(left)
	var stage := Control.new()
	stage.name = "RlUpgradeDetailStage"
	stage.custom_minimum_size = Vector2(380, 400)
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(stage)
	var equip_ring: Control = RL_EQUIP_RING.new()
	equip_ring.name = "RlUpgradeDetailRing"
	equip_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(equip_ring)
	equip_ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	equip_ring.call("setup", cur)
	if not _rl_upgrade_modal_was_open:
		equip_ring.call("play_intro")
	_rl_upgrade_ring = equip_ring
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(cc)
	var big_card: Control = RL_EQUIP_CARD.new()
	big_card.name = "RlUpgradeDetailCard"
	big_card.custom_minimum_size = Vector2(246, 348)
	big_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	big_card.call("setup", cur, true, false)
	cc.add_child(big_card)
	var hint := GameTheme.label("点击空白或「返回装备槽」关闭详情", 10, Color(0.62, 0.70, 0.78, 0.65))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(hint)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 7)
	cols.add_child(right)
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 8)
	right.add_child(modes)
	modes.add_child(_rl_upgrade_tab_btn("培养", _rl_upgrade_subtab == "train", _rl_on_upgrade_mode.bind("train"), "RlUpgradeModeTrain"))
	modes.add_child(_rl_upgrade_tab_btn("替换", _rl_upgrade_subtab == "replace", _rl_on_upgrade_mode.bind("replace"), "RlUpgradeModeReplace"))
	if _rl_upgrade_subtab == "replace":
		_rl_upgrade_build_replace(right, cur)
	else:
		var trains := HBoxContainer.new()
		trains.add_theme_constant_override("separation", 8)
		right.add_child(trains)
		trains.add_child(_rl_upgrade_tab_btn("强化", _rl_upgrade_train_tab == "enhance", _rl_on_upgrade_train.bind("enhance"), "RlUpgradeTrainEnhance"))
		trains.add_child(_rl_upgrade_tab_btn("洗练", _rl_upgrade_train_tab == "refine", _rl_on_upgrade_train.bind("refine"), "RlUpgradeTrainRefine"))
		if _rl_upgrade_train_tab == "refine" and not _rl_upgrade_preview.is_empty():
			_rl_upgrade_build_refine_preview(right, cur, stones)
		elif _rl_upgrade_train_tab == "refine":
			_rl_upgrade_build_refine(right, cur, stones)
		else:
			_rl_upgrade_build_enhance(right, cur, shards)
	dim.modulate = Color(1, 1, 1, 0)
	var tw := dim.create_tween()
	tw.tween_property(dim, "modulate:a", 1.0, 0.18)


func _open_roguelike_upgrade_page(cid: String = "", view: String = "") -> void:
	if view != "":
		_rl_upgrade_view = view
	if cid == "":
		cid = _rl_page_class
		_rl_upgrade_view = "slots"
		_rl_upgrade_slot = ""
		_rl_upgrade_uid = ""
		_rl_upgrade_subtab = "train"
		_rl_upgrade_train_tab = "enhance"
		_rl_upgrade_locks = []
		_rl_upgrade_preview = {}
	if RL_DATA.class_by_id(cid).is_empty():
		cid = "triangle"
	_rl_upgrade_cid = cid
	_rl_page_class = cid
	var store = _rl_store()
	var shards: int = int(store.load_relic_shards())
	var stones: int = int(store.load_refine_stones())
	var equipped: Dictionary = store.equipped_slots(cid)
	var levels: Dictionary = store.enhance_levels_for_class(cid)
	if _rl_upgrade_view == "detail":
		if _rl_upgrade_slot == "" and _rl_upgrade_uid != "":
			for slot in RL_DATA.EQUIP_SLOTS:
				var slot_s := String(slot)
				if equipped.has(slot_s) and String((equipped[slot_s] as Dictionary).get("uid", "")) == _rl_upgrade_uid:
					_rl_upgrade_slot = slot_s
					break
		if _rl_upgrade_slot == "" or not equipped.has(_rl_upgrade_slot):
			_rl_upgrade_view = "slots"
			_rl_upgrade_slot = ""
			_rl_upgrade_uid = ""
			_rl_upgrade_locks = []
			_rl_upgrade_preview = {}
		else:
			_rl_upgrade_uid = String((equipped[_rl_upgrade_slot] as Dictionary).get("uid", ""))
	else:
		_rl_upgrade_view = "slots"
		# 槽位展示态：默认记录第一个已装备槽，方便调试参数/键盘流程直接定位。
		var first_slot := ""
		for slot in RL_DATA.EQUIP_SLOTS:
			if equipped.has(String(slot)):
				first_slot = String(slot)
				break
		_rl_upgrade_slot = first_slot
		_rl_upgrade_uid = String((equipped[first_slot] as Dictionary).get("uid", "")) if first_slot != "" else ""
	var pending_note := _rl_upgrade_note
	_rl_upgrade_note = ""
	var body := _rl_begin_in_place_refresh("rl_upgrade")
	if body == null:
		_rl_upgrade_modal_was_open = false
		body = _make_page("rl_upgrade", "装备强化", "ENHANCE", "大厅", _open_roguelike_lobby_page)
	body.add_child(_rl_class_tabs("RlUpgradeClass", cid, func(new_cid):
		if not _rl_upgrade_preview.is_empty():
			_rl_upgrade_note = "请先选择保留新词条或放弃洗练结果"
			_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")
			return
		_rl_upgrade_slot = ""
		_rl_upgrade_uid = ""
		_rl_upgrade_note = ""
		_rl_upgrade_view = "slots"
		_rl_upgrade_subtab = "train"
		_rl_upgrade_train_tab = "enhance"
		_rl_upgrade_locks = []
		_rl_upgrade_preview = {}
		_open_roguelike_upgrade_page(new_cid)))
	body.add_child(GameTheme.label("强化与洗练只针对当前职业的装备槽位：强化消耗残片提升槽位等级，更换装备自动继承；洗练消耗洗练石重随子词条。当前残片：%d ｜ 洗练石：%d。" % [shards, stones], 12, TEXT_DIM))
	if pending_note != "" and _rl_upgrade_view != "detail":
		var note := GameTheme.label(pending_note, 13, GOLD)
		note.name = "RlUpgradeNote"
		body.add_child(note)
	body.add_child(_rl_build_loadout_strip(cid))
	if _rl_upgrade_view == "detail" and equipped.has(_rl_upgrade_slot):
		var cur: Dictionary = equipped[_rl_upgrade_slot]
		_rl_upgrade_build_detail_modal(cur, shards, stones, pending_note)
	_rl_upgrade_modal_was_open = false

func _open_mode_select_page() -> void:
	_grand_mode = "paper"
	var body := _make_page("mode_select", "选择模式", "CHOOSE YOUR MODE", "返回大厅", _leave_modes_to_home)
	var intro := Label.new()
	intro.name = "ModeSelectHint"
	intro.text = "纸上谈兵，还是踏入残卷？两条路，各自成局。"
	intro.add_theme_font_size_override("font_size", 14)
	intro.add_theme_color_override("font_color", TEXT_DIM)
	body.add_child(intro)
	var row := HBoxContainer.new()
	row.name = "ModeSelectRow"
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 22)
	body.add_child(row)
	row.add_child(_mode_card(
			"paper", "纸上谈兵", "BATTLE OF WITS", "CLASSIC · 经典对战",
			"身份局 · 2V2 · 大乱斗\n和机器人或好友来一局纯粹对决。",
			["16 名武将自由选将", "单机 / 联机对战", "身份 · 2V2 明牌与谜底 · 大乱斗"],
			"进入纸上谈兵", MODE_PAPER_PORTRAIT, "ModeCardPaper", "PaperModePortrait",
			func(): _open_platform_from_modes()))
	row.add_child(_mode_card(
			"rogue", "山鸡往事 · 残卷", "ROGUELIKE · CHRONICLE", "ROGUELIKE · 肉鸽塔防",
			"肉鸽塔防 · 词条装备 · 古遗物\n选英雄入局，每一趟都是新的往事。",
			["四大职业与自动战技", "随机词条装备与古遗物", "残片强化 · 破局者成长"],
			"进入残卷", MODE_ROGUE_PORTAL, "ModeCardRogue", "RogueModePortrait",
			func(): _open_rogue_from_modes()))


func _open_rogue_from_modes() -> void:
	if _mode_transition_active:
		return
	var origin := get_local_mouse_position()
	if DisplayServer.get_name() == "headless" or (origin.x <= 1.0 and origin.y <= 1.0):
		var card: Control = null
		if _page != null and is_instance_valid(_page):
			card = _page.find_child("ModeCardRogue", true, false) as Control
		if card != null:
			origin = card.get_global_rect().get_center() - get_global_rect().position
		else:
			origin = size * 0.5
	_transition_to_mode("grand_2", origin)


func _mode_card_style(hover: bool) -> StyleBoxFlat:
	var sb := _flat_box(
			Color(0.045, 0.082, 0.112, 0.97) if hover else Color(0.032, 0.060, 0.086, 0.95),
			Color(GOLD.r, GOLD.g, GOLD.b, 0.95 if hover else 0.34),
			2 if hover else 1, 8)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 10 if hover else 6
	return sb


func _mode_card(kind: String, title: String, en: String, kicker: String, desc: String, bullets: Array,
		cta: String, art: Texture2D, node_name: String, art_name: String, on_press: Callable) -> Control:
	var panel := PanelContainer.new()
	panel.name = node_name + "Panel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _mode_card_style(false))

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 20)
	margin.add_child(row)

	var art_frame := PanelContainer.new()
	art_frame.name = art_name + "Frame"
	art_frame.custom_minimum_size = Vector2(300, 0)
	art_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.clip_contents = true
	var frame_style := _flat_box(Color(0.02, 0.035, 0.05, 1.0),
			Color(GOLD.r, GOLD.g, GOLD.b, 0.72 if kind == "paper" else 0.42), 1, 4)
	frame_style.content_margin_left = 1
	frame_style.content_margin_right = 1
	frame_style.content_margin_top = 1
	frame_style.content_margin_bottom = 1
	art_frame.add_theme_stylebox_override("panel", frame_style)
	row.add_child(art_frame)
	var portrait := TextureRect.new()
	portrait.name = art_name
	portrait.texture = art
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.add_child(portrait)

	var info_margin := MarginContainer.new()
	info_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_margin.add_theme_constant_override("margin_left", 0)
	info_margin.add_theme_constant_override("margin_right", 4)
	info_margin.add_theme_constant_override("margin_top", 8)
	info_margin.add_theme_constant_override("margin_bottom", 8)
	row.add_child(info_margin)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 8)
	info_margin.add_child(info)

	var kicker_lbl := Label.new()
	kicker_lbl.text = kicker
	kicker_lbl.add_theme_font_size_override("font_size", 11)
	kicker_lbl.add_theme_color_override("font_color", CYAN if kind == "paper" else GOLD.lightened(0.12))
	kicker_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(kicker_lbl)

	var title_lbl := Label.new()
	title_lbl.text = title
	title_lbl.add_theme_font_size_override("font_size", 34 if kind == "paper" else 25)
	title_lbl.add_theme_color_override("font_color", Color("#f6e7b6"))
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(title_lbl)

	var en_lbl := Label.new()
	en_lbl.text = en
	en_lbl.add_theme_font_size_override("font_size", 10)
	en_lbl.add_theme_color_override("font_color", TEXT_DIM)
	en_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(en_lbl)

	var sep := ColorRect.new()
	sep.color = LINE
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(sep)

	var desc_lbl := Label.new()
	desc_lbl.text = desc
	desc_lbl.add_theme_font_size_override("font_size", 14)
	desc_lbl.add_theme_color_override("font_color", Color(0.88, 0.92, 0.96, 0.93))
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(desc_lbl)

	var bullet_col := VBoxContainer.new()
	bullet_col.add_theme_constant_override("separation", 6)
	bullet_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(bullet_col)
	for b in bullets:
		var bl := Label.new()
		bl.text = "· " + String(b)
		bl.add_theme_font_size_override("font_size", 12)
		bl.add_theme_color_override("font_color", Color(0.74, 0.82, 0.88, 0.92))
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bullet_col.add_child(bl)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(spacer)

	var cta_box := PanelContainer.new()
	cta_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cta_style := _flat_box(Color(0.09, 0.17, 0.23, 0.92), Color(GOLD.r, GOLD.g, GOLD.b, 0.72), 1, 3)
	cta_style.content_margin_left = 14
	cta_style.content_margin_right = 14
	cta_style.content_margin_top = 8
	cta_style.content_margin_bottom = 8
	cta_box.add_theme_stylebox_override("panel", cta_style)
	info.add_child(cta_box)
	var cta_lbl := Label.new()
	cta_lbl.name = node_name + "Cta"
	cta_lbl.text = cta + "  ›"
	cta_lbl.add_theme_font_size_override("font_size", 16)
	cta_lbl.add_theme_color_override("font_color", GOLD)
	cta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cta_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cta_box.add_child(cta_lbl)

	var btn := Button.new()
	btn.name = node_name
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	var hover_box := StyleBoxFlat.new()
	hover_box.bg_color = Color(1, 1, 1, 0.035)
	hover_box.set_corner_radius_all(8)
	btn.add_theme_stylebox_override("hover", hover_box)
	btn.add_theme_stylebox_override("pressed", hover_box)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	GameTheme.attach_click_fx(btn)
	btn.mouse_entered.connect(func(): panel.add_theme_stylebox_override("panel", _mode_card_style(true)))
	btn.mouse_exited.connect(func(): panel.add_theme_stylebox_override("panel", _mode_card_style(false)))
	btn.pressed.connect(func():
		Sfx.play("keypress")
		on_press.call())
	panel.add_child(btn)
	return panel


func _open_platform_from_modes() -> void:
	if _mode_transition_active:
		return
	var origin := get_local_mouse_position()
	var press_rect := Rect2(44.0, 122.0, 585.0, 570.0)
	if _page != null and is_instance_valid(_page):
		var card := _page.find_child("ModeCardPaper", true, false) as Control
		if card != null:
			press_rect = card.get_global_rect()
			press_rect.position -= get_global_rect().position
			if DisplayServer.get_name() == "headless" or (origin.x <= 1.0 and origin.y <= 1.0) or _debug_paper_scroll_freeze >= 0.0:
				origin = press_rect.get_center()
	if origin.x <= 1.0 and origin.y <= 1.0:
		origin = press_rect.get_center()
	_play_paper_scroll_transition(_open_platform_page, origin, press_rect)


## 返回 / 退出时，手卷默认向画面正中合拢，不再跟随各页的返回按钮。
func _paper_scroll_back_geo() -> Array:
	return [size * 0.5, Rect2()]


func _leave_modes_to_home() -> void:
	if _mode_transition_active:
		return
	var geo := _paper_scroll_back_geo()
	_play_paper_scroll_transition(_close_page, geo[0], geo[1])


func _leave_platform_to_modes() -> void:
	if _mode_transition_active:
		return
	var geo := _paper_scroll_back_geo()
	_play_paper_scroll_transition(_open_mode_select_page, geo[0], geo[1])


func _leave_single_to_platform() -> void:
	if _mode_transition_active:
		return
	var geo := _paper_scroll_back_geo()
	_play_paper_scroll_transition(_open_platform_page, geo[0], geo[1])


## 「墨卷入画」：真实手卷先从两侧卷到点击处，把旧页面卷进去；停顿一瞬后再向两翼卷出去，露出「选择对战方式」。
## old_tex 不为空时直接当作旧页快照；capture_old 为 false 时不再抓当前视口（供联机大厅退出时传入自己的截图）。
func _play_paper_scroll_transition(target: Callable, origin: Vector2, press_rect: Rect2,
		old_tex: Texture2D = null, capture_old: bool = true) -> void:
	if _mode_transition_active:
		return
	_mode_transition_active = true
	_paper_scroll_tween = null
	var blocker := Control.new()
	blocker.name = "ModeTransitionBlocker"
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(blocker)
	_mode_transition_blocker = blocker

	var snap_tex: Texture2D = old_tex
	if snap_tex == null and capture_old and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
		snap_tex = _capture_viewport_texture()
	if not is_inside_tree():
		return
	if target.is_valid():
		target.call()
	var overlay: Control = MODE_PAPER_SCROLL.new()
	overlay.name = "PaperScrollTransition"
	overlay.call("setup", snap_tex, origin, press_rect)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	_paper_scroll_overlay = overlay
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if _page != null and is_instance_valid(_page):
		_page.pivot_offset = _page.size * 0.5
	_set_paper_scroll_progress(0.0)
	if _debug_paper_scroll_freeze >= 0.0:
		_set_paper_scroll_progress(_debug_paper_scroll_freeze)
		return
	_paper_scroll_tween = create_tween()
	_paper_scroll_tween.tween_method(_set_paper_scroll_progress, 0.0, 1.0, 1.25) \
			.set_trans(Tween.TRANS_LINEAR)
	_paper_scroll_tween.tween_callback(_finish_paper_scroll_transition)


func _set_paper_scroll_progress(v: float) -> void:
	if _paper_scroll_overlay != null and is_instance_valid(_paper_scroll_overlay):
		_paper_scroll_overlay.call("set_t", v)
	if _page != null and is_instance_valid(_page):
		## 卷进去阶段新页还盖在卷面后面，卷出去开始（0.42）后再从略放大收到正常尺寸。
		var settle := clampf((v - 0.42) / 0.50, 0.0, 1.0)
		var inv := 1.0 - settle
		_page.scale = Vector2.ONE * (1.035 - 0.035 * (1.0 - inv * inv * inv))


func _finish_paper_scroll_transition() -> void:
	if _paper_scroll_overlay != null and is_instance_valid(_paper_scroll_overlay):
		_paper_scroll_overlay.queue_free()
	_paper_scroll_overlay = null
	if _mode_transition_blocker != null and is_instance_valid(_mode_transition_blocker):
		_mode_transition_blocker.queue_free()
	_mode_transition_blocker = null
	_paper_scroll_tween = null
	if _page != null and is_instance_valid(_page):
		_page.scale = Vector2.ONE
	_mode_transition_active = false


## 「翻牌入局」：点击「单机对战」或「联机对战」大卡，旧页定格，大卡翻面露出目标页预览，
## 再朝全屏展开并揭开已经就绪的新页面；单机卡用暖金，联机卡用青蓝。
func _open_single_from_platform() -> void:
	_open_platform_card_target("solo", "PlatformCardSolo")


func _open_online_from_platform() -> void:
	_open_platform_card_target("online", "PlatformCardOnline")


func _platform_card_rect(kind: String, node_name: String) -> Rect2:
	var fallback := Rect2(44.0, 127.0, 585.0, 567.0) if kind == "solo" else Rect2(651.0, 127.0, 585.0, 567.0)
	if _page == null or not is_instance_valid(_page):
		return fallback
	var card := _page.find_child(node_name, true, false) as Control
	if card == null:
		return fallback
	var rect := card.get_global_rect()
	rect.position -= get_global_rect().position
	return rect


func _open_platform_card_target(kind: String, node_name: String) -> void:
	if _mode_transition_active:
		return
	_play_card_flip_transition(kind, _platform_card_rect(kind, node_name))


func _play_card_flip_transition(kind: String, card_rect: Rect2) -> void:
	if _mode_transition_active:
		return
	_mode_transition_active = true
	_card_flip_tween = null
	var blocker := Control.new()
	blocker.name = "ModeTransitionBlocker"
	blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(blocker)
	_mode_transition_blocker = blocker

	# 先定格旧「选择对战方式」页。
	var old_tex: Texture2D = null
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
		old_tex = _capture_viewport_texture()
	if not is_inside_tree():
		return
	var stage_size := get_viewport().get_visible_rect().size
	var layer := CanvasLayer.new()
	layer.name = "CardFlipLayer"
	layer.layer = 60
	get_tree().root.add_child(layer)
	var overlay: Control = MODE_CARD_FLIP.new()
	overlay.name = "CardFlipTransition"
	overlay.call("setup", old_tex, card_rect, kind, stage_size)
	layer.add_child(overlay)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_flip_layer = layer
	_card_flip_overlay = overlay

	# 转场背后马上打开目标页（单机备战 / 联机大厅），翻到卡背时已有目标页预览。
	if kind == "online":
		_on_open_online()
	else:
		_open_single_page()

	var target_tex: Texture2D = null
	await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		await get_tree().process_frame
		if not is_inside_tree():
			return
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
		# 临时隐藏叠层，离屏强制画一帧目标页再抓图（不交换缓冲，避免屏幕闪一下目标页）。
		if layer != null and is_instance_valid(layer):
			layer.visible = false
			RenderingServer.force_draw(false)
			target_tex = _capture_viewport_texture()
			layer.visible = true
	if not is_instance_valid(overlay):
		return
	overlay.call("set_target_snapshot", target_tex)
	if _debug_card_flip_freeze >= 0.0:
		overlay.call("set_t", clampf(_debug_card_flip_freeze, 0.0, 1.0))
		return
	_card_flip_tween = create_tween()
	_card_flip_tween.tween_method(_set_card_flip_progress, 0.0, 1.0, 0.90) \
			.set_trans(Tween.TRANS_LINEAR)
	_card_flip_tween.tween_callback(_finish_card_flip_transition)


func _capture_viewport_texture() -> Texture2D:
	if not is_inside_tree():
		return null
	var vtex := get_viewport().get_texture()
	if vtex == null:
		return null
	var img := vtex.get_image()
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


func _set_card_flip_progress(v: float) -> void:
	if _card_flip_overlay != null and is_instance_valid(_card_flip_overlay):
		_card_flip_overlay.call("set_t", v)


func _finish_card_flip_transition() -> void:
	if _card_flip_layer != null and is_instance_valid(_card_flip_layer):
		_card_flip_layer.queue_free()
	elif _card_flip_overlay != null and is_instance_valid(_card_flip_overlay):
		_card_flip_overlay.queue_free()
	_card_flip_layer = null
	_card_flip_overlay = null
	if _mode_transition_blocker != null and is_instance_valid(_mode_transition_blocker):
		_mode_transition_blocker.queue_free()
	_mode_transition_blocker = null
	_card_flip_tween = null
	_mode_transition_active = false


func _open_platform_page() -> void:
	var body := _make_page("platform", "选择对战方式", "BATTLE MODE", "选择模式", _leave_platform_to_modes)
	if _page != null and is_instance_valid(_page):
		var bg := TextureRect.new()
		bg.name = "PlatformBg"
		bg.texture = MODE_ROGUE_BG
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.modulate = Color(0.88, 0.94, 1.0, 0.78)
		_page.add_child(bg)
		_page.move_child(bg, 0)
		var shade := _page.get_child(1) as ColorRect
		if shade != null:
			shade.color = Color(0.014, 0.028, 0.044, 0.66)

	var intro_row := HBoxContainer.new()
	intro_row.name = "PlatformIntro"
	intro_row.add_theme_constant_override("separation", 14)
	body.add_child(intro_row)
	var intro_title := Label.new()
	intro_title.text = "纸上谈兵 · 与谁对局？"
	intro_title.add_theme_font_size_override("font_size", 21)
	intro_title.add_theme_color_override("font_color", Color("#f3e5b8"))
	intro_row.add_child(intro_title)
	var intro_sub := Label.new()
	intro_sub.text = "先选对手，再定战场。"
	intro_sub.add_theme_font_size_override("font_size", 13)
	intro_sub.add_theme_color_override("font_color", TEXT_DIM)
	intro_sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	intro_row.add_child(intro_sub)
	var intro_sp := Control.new()
	intro_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	intro_row.add_child(intro_sp)
	var intro_right := Label.new()
	intro_right.text = "单机 SOLO  /  联机 ONLINE"
	intro_right.add_theme_font_size_override("font_size", 11)
	intro_right.add_theme_color_override("font_color", Color(0.82, 0.74, 0.54, 0.9))
	intro_right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	intro_row.add_child(intro_right)

	var row := HBoxContainer.new()
	row.name = "PlatformCardRow"
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 22)
	body.add_child(row)
	row.add_child(_platform_entry_card(
			"solo", "单机对战", "SOLO · 单人推演", "SOLO BATTLE",
			"与机器人对局：身份局、2V2、大乱斗。",
			["身份局 · 2V2 明牌 / 谜底 · 大乱斗", "单人推演，三档人机难度与机器人数量可选", "16 名武将自由选将，即开即玩"],
			"无需联网 · 即开即玩", "进入单机备战  ›", MODE_SINGLE_ART,
			"纸 上 谈 兵 · 单 机", "SOLO", "PlatformCardSolo",
			func(): _open_single_from_platform()))
	row.add_child(_platform_entry_card(
			"online", "联机对战", "ONLINE · 与友对弈", "ONLINE BATTLE",
			"连接大厅，创建或加入房间，与好友来一局。",
			["房间大厅 · 自定义房名与模式", "私人房密码保护，好友凭密入局", "断线重连 · 观战 · 房主管理"],
			"本地 / 局域网 / 服务器", "进入联机大厅  ›", MODE_ONLINE_ART,
			"纸 上 谈 兵 · 联 机", "ONLINE", "PlatformCardOnline",
			func(): _open_online_from_platform()))


func _platform_entry_card_style(hover: bool) -> StyleBoxFlat:
	var sb := _flat_box(
			Color(0.045, 0.082, 0.112, 0.97) if hover else Color(0.032, 0.060, 0.086, 0.95),
			Color(GOLD.r, GOLD.g, GOLD.b, 0.95 if hover else 0.62), 2 if hover else 1, 8)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
	sb.shadow_size = 10 if hover else 6
	return sb


func _entry_bullet(text: String, font_size: int = 13) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dot := Label.new()
	dot.text = "◆"
	dot.add_theme_font_size_override("font_size", 9)
	dot.add_theme_color_override("font_color", GOLD)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(dot)
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", Color(0.80, 0.86, 0.91, 0.92))
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(lbl)
	return line


func _platform_entry_card(kind: String, title: String, kicker: String, en: String, desc: String,
		bullets: Array, footnote: String, cta: String, art: Texture2D, art_caption: String, badge: String,
		node_name: String, on_press: Callable) -> Control:
	var primary := kind == "online"
	var panel := PanelContainer.new()
	panel.name = node_name + "Panel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _platform_entry_card_style(false))

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 20)
	margin.add_child(row)

	var art_frame := PanelContainer.new()
	art_frame.name = node_name + "ArtFrame"
	art_frame.custom_minimum_size = Vector2(242, 0)
	art_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.clip_contents = true
	var frame_style := _flat_box(Color(0.02, 0.035, 0.05, 1.0), Color(GOLD.r, GOLD.g, GOLD.b, 0.55), 1, 4)
	frame_style.content_margin_left = 1
	frame_style.content_margin_right = 1
	frame_style.content_margin_top = 1
	frame_style.content_margin_bottom = 1
	art_frame.add_theme_stylebox_override("panel", frame_style)
	row.add_child(art_frame)
	var art_wrap := Control.new()
	art_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_wrap.clip_contents = true
	art_frame.add_child(art_wrap)
	var art_tex := TextureRect.new()
	art_tex.name = node_name + "Art"
	art_tex.texture = art
	art_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	art_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_wrap.add_child(art_tex)
	var badge_lbl := Label.new()
	badge_lbl.text = " " + badge + " "
	badge_lbl.add_theme_font_size_override("font_size", 9)
	badge_lbl.add_theme_color_override("font_color", Color("#f1dfb0"))
	var badge_box := StyleBoxFlat.new()
	badge_box.bg_color = Color(0.02, 0.035, 0.05, 0.72)
	badge_box.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.55)
	badge_box.set_border_width_all(1)
	badge_box.set_corner_radius_all(2)
	badge_box.content_margin_left = 6
	badge_box.content_margin_right = 6
	badge_box.content_margin_top = 2
	badge_box.content_margin_bottom = 2
	badge_lbl.add_theme_stylebox_override("normal", badge_box)
	badge_lbl.position = Vector2(10.0, 10.0)
	badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_wrap.add_child(badge_lbl)
	var cap_lbl := Label.new()
	cap_lbl.text = art_caption
	cap_lbl.add_theme_font_size_override("font_size", 16)
	cap_lbl.add_theme_color_override("font_color", Color("#f4e4b7"))
	cap_lbl.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.03, 0.9))
	cap_lbl.add_theme_constant_override("outline_size", 5)
	cap_lbl.anchor_left = 0.0
	cap_lbl.anchor_top = 1.0
	cap_lbl.anchor_right = 1.0
	cap_lbl.anchor_bottom = 1.0
	cap_lbl.offset_left = 12.0
	cap_lbl.offset_top = -36.0
	cap_lbl.offset_right = -8.0
	cap_lbl.offset_bottom = -10.0
	cap_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_wrap.add_child(cap_lbl)

	var info_margin := MarginContainer.new()
	info_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_margin.add_theme_constant_override("margin_left", 0)
	info_margin.add_theme_constant_override("margin_right", 4)
	info_margin.add_theme_constant_override("margin_top", 8)
	info_margin.add_theme_constant_override("margin_bottom", 8)
	row.add_child(info_margin)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 8)
	info_margin.add_child(info)

	var kicker_lbl := Label.new()
	kicker_lbl.text = kicker
	kicker_lbl.add_theme_font_size_override("font_size", 11)
	kicker_lbl.add_theme_color_override("font_color", GOLD.lightened(0.12) if primary else CYAN)
	kicker_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(kicker_lbl)
	var title_lbl := Label.new()
	title_lbl.name = node_name + "Title"
	title_lbl.text = title
	title_lbl.add_theme_font_size_override("font_size", 34)
	title_lbl.add_theme_color_override("font_color", Color("#f6e7b6"))
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(title_lbl)
	var en_lbl := Label.new()
	en_lbl.text = en
	en_lbl.add_theme_font_size_override("font_size", 10)
	en_lbl.add_theme_color_override("font_color", TEXT_DIM)
	en_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(en_lbl)
	var sep := ColorRect.new()
	sep.color = LINE
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(sep)
	var desc_lbl := Label.new()
	desc_lbl.text = desc
	desc_lbl.add_theme_font_size_override("font_size", 14)
	desc_lbl.add_theme_color_override("font_color", Color(0.90, 0.93, 0.96, 0.95))
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(desc_lbl)
	var bullet_col := VBoxContainer.new()
	bullet_col.add_theme_constant_override("separation", 7)
	bullet_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(bullet_col)
	for b in bullets:
		bullet_col.add_child(_entry_bullet(String(b)))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(spacer)
	var foot_lbl := Label.new()
	foot_lbl.text = footnote
	foot_lbl.add_theme_font_size_override("font_size", 12)
	foot_lbl.add_theme_color_override("font_color", TEXT_DIM)
	foot_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(foot_lbl)
	var cta_box := PanelContainer.new()
	cta_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cta_style := _flat_box(
			Color("#e2b653") if primary else Color(0.07, 0.13, 0.18, 0.92),
			Color("#f7e1a4") if primary else Color(GOLD.r, GOLD.g, GOLD.b, 0.72), 1, 3)
	cta_style.content_margin_left = 14
	cta_style.content_margin_right = 14
	cta_style.content_margin_top = 8
	cta_style.content_margin_bottom = 8
	cta_box.add_theme_stylebox_override("panel", cta_style)
	info.add_child(cta_box)
	var cta_lbl := Label.new()
	cta_lbl.name = node_name + "Cta"
	cta_lbl.text = cta
	cta_lbl.add_theme_font_size_override("font_size", 16)
	cta_lbl.add_theme_color_override("font_color", Color("#14212b") if primary else GOLD)
	cta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cta_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cta_box.add_child(cta_lbl)

	var btn := Button.new()
	btn.name = node_name
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	var hover_box := StyleBoxFlat.new()
	hover_box.bg_color = Color(1, 1, 1, 0.035)
	hover_box.set_corner_radius_all(8)
	btn.add_theme_stylebox_override("hover", hover_box)
	btn.add_theme_stylebox_override("pressed", hover_box)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	GameTheme.attach_click_fx(btn)
	btn.mouse_entered.connect(func(): panel.add_theme_stylebox_override("panel", _platform_entry_card_style(true)))
	btn.mouse_exited.connect(func(): panel.add_theme_stylebox_override("panel", _platform_entry_card_style(false)))
	btn.pressed.connect(func():
		Sfx.play("keypress")
		on_press.call())
	panel.add_child(btn)
	return panel


func _battle_card(title: String, en: String, desc: String, tag: String,
		icon_kind: String, enabled: bool, on_press: Callable) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, 118)
	panel.add_theme_stylebox_override("panel", _panel_box(false))
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var icon := LobbyIcon.new()
	icon.setup(icon_kind, GOLD if enabled else TEXT_DIM)
	icon.custom_minimum_size = Vector2(46, 46)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 2)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var t_row := HBoxContainer.new()
	t_row.add_theme_constant_override("separation", 12)
	col.add_child(t_row)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 24)
	t.add_theme_color_override("font_color", TEXT if enabled else Color(0.55, 0.60, 0.66))
	t_row.add_child(t)
	var e := Label.new()
	e.text = en
	e.add_theme_font_size_override("font_size", 11)
	e.add_theme_color_override("font_color", TEXT_DIM)
	e.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t_row.add_child(e)
	var d := Label.new()
	d.text = desc
	d.add_theme_font_size_override("font_size", 14)
	d.add_theme_color_override("font_color", TEXT_DIM)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(d)
	var tag_lbl := Label.new()
	tag_lbl.text = tag + ("  ›" if enabled else "")
	tag_lbl.add_theme_font_size_override("font_size", 14)
	tag_lbl.add_theme_color_override("font_color", GOLD if enabled else TEXT_DIM)
	tag_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tag_lbl)

	if enabled:
		var btn := Button.new()
		btn.text = ""
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.set_anchors_preset(Control.PRESET_FULL_RECT)
		var empty := StyleBoxEmpty.new()
		btn.add_theme_stylebox_override("normal", empty)
		var hover := StyleBoxFlat.new()
		hover.bg_color = Color(1, 1, 1, 0.04)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_stylebox_override("pressed", hover)
		GameTheme.attach_click_fx(btn)
		panel.add_child(btn)
		btn.pressed.connect(func():
			Sfx.play("keypress")
			on_press.call())
	return panel


func _open_single_page() -> void:
	var body := _make_page("single", "单机对战", "SOLO · SETUP", "选择对战方式", _leave_single_to_platform)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 26)
	body.add_child(row)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(600, 0)
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 9)
	row.add_child(left)
	left.add_child(_single_section_header("小模式", "CHOOSE A MODE"))

	var grid := GridContainer.new()
	grid.name = "SingleModeGrid"
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	left.add_child(grid)
	for i in MODES.size():
		var m: Dictionary = MODES[i]
		var key := String(m.get("key", ""))
		grid.add_child(_single_mode_grid_card(key, String(m.get("label", "")), String(m.get("hint", "")), i))

	left.add_child(_single_section_header("对局设置", "SETTINGS"))
	var settings := GridContainer.new()
	settings.name = "SingleSettingsGrid"
	settings.columns = 2
	settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings.add_theme_constant_override("h_separation", 10)
	settings.add_theme_constant_override("v_separation", 8)
	left.add_child(settings)
	settings.add_child(_single_setting_box("昵称", GameTheme.label(Profile.player_name, 15, TEXT)))
	settings.add_child(_single_setting_box("机器人数量", _make_bot_option()))
	settings.add_child(_single_setting_box("人机难度", _make_difficulty_option()))
	var hero_note := Label.new()
	hero_note.text = "自由选将 · 16 名武将"
	hero_note.add_theme_font_size_override("font_size", 14)
	hero_note.add_theme_color_override("font_color", TEXT)
	hero_note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	settings.add_child(_single_setting_box("选将", hero_note))
	left.add_child(_make_bot_interval())

	var left_sp := Control.new()
	left_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(left_sp)
	var start := Button.new()
	start.name = "StartSingleButton"
	start.text = "开始对战  ▶"
	start.focus_mode = Control.FOCUS_NONE
	start.custom_minimum_size = Vector2(0, 48)
	start.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var start_normal := _flat_box(Color("#d9ad4f"), Color("#f7e1a4"), 1, 4)
	start_normal.content_margin_left = 18
	start_normal.content_margin_right = 18
	start_normal.content_margin_top = 6
	start_normal.content_margin_bottom = 6
	var start_hover := _flat_box(Color("#efc76d"), Color("#fff0c4"), 1, 4)
	start_hover.content_margin_left = 18
	start_hover.content_margin_right = 18
	start_hover.content_margin_top = 6
	start_hover.content_margin_bottom = 6
	var start_pressed := _flat_box(Color("#c49a40"), Color("#e6cd92"), 1, 4)
	start_pressed.content_margin_left = 18
	start_pressed.content_margin_right = 18
	start_pressed.content_margin_top = 6
	start_pressed.content_margin_bottom = 6
	start.add_theme_stylebox_override("normal", start_normal)
	start.add_theme_stylebox_override("hover", start_hover)
	start.add_theme_stylebox_override("pressed", start_pressed)
	start.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	start.add_theme_font_size_override("font_size", 18)
	start.add_theme_color_override("font_color", Color("#14212b"))
	start.add_theme_color_override("font_hover_color", Color("#0f1a22"))
	start.add_theme_color_override("font_pressed_color", Color("#0f1a22"))
	GameTheme.attach_click_fx(start)
	start.pressed.connect(_on_start_single_player)
	left.add_child(start)

	row.add_child(_build_single_detail_panel())

	_refresh_mode_boxes()
	_sync_bot_option()


func _single_section_header(title: String, en: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dot := Label.new()
	dot.text = "◆"
	dot.add_theme_font_size_override("font_size", 10)
	dot.add_theme_color_override("font_color", GOLD)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(dot)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 17)
	t.add_theme_color_override("font_color", Color("#e8d7a6"))
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(t)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sp)
	var e := Label.new()
	e.text = en
	e.add_theme_font_size_override("font_size", 10)
	e.add_theme_color_override("font_color", Color(0.66, 0.72, 0.78, 0.75))
	e.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	e.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(e)
	return row


func _a_mode_box_style(active: bool, hover: bool) -> StyleBoxFlat:
	var bg := Color(0.032, 0.062, 0.090, 0.82)
	if active:
		bg = Color(0.055, 0.108, 0.145, 0.94)
	elif hover:
		bg = Color(0.050, 0.090, 0.126, 0.90)
	var border := Color(0.64, 0.75, 0.84, 0.24)
	if active:
		border = Color(1.0, 0.84, 0.48, 0.96)
	elif hover:
		border = Color(GOLD.r, GOLD.g, GOLD.b, 0.58)
	var sb := _flat_box(bg, border, 2 if active else 1, 4)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	return sb


func _single_mode_grid_card(key: String, title: String, hint: String, index: int) -> Button:
	var pres: Dictionary = MODE_PRESENTATION.get(key, {})
	var btn := Button.new()
	btn.name = "ModeBox_" + key
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 122)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.tooltip_text = hint
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_stylebox_override("normal", _a_mode_box_style(false, false))
	btn.add_theme_stylebox_override("hover", _a_mode_box_style(false, true))
	btn.add_theme_stylebox_override("pressed", _a_mode_box_style(true, false))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	GameTheme.attach_click_fx(btn)
	btn.pressed.connect(func():
		Sfx.play("keypress")
		_select_mode(key))

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(col)
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 20)
	t.add_theme_color_override("font_color", TEXT)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(t)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(sp)
	var num := Label.new()
	num.text = "%02d" % (index + 1)
	num.add_theme_font_size_override("font_size", 10)
	num.add_theme_color_override("font_color", Color(0.60, 0.66, 0.72, 0.7))
	num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(num)
	var s := Label.new()
	s.text = String(pres.get("grid_sub", ""))
	s.add_theme_font_size_override("font_size", 12)
	s.add_theme_color_override("font_color", TEXT_DIM)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(s)
	var mid := Control.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(mid)
	var bottom := HBoxContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(bottom)
	var m := Label.new()
	m.text = String(pres.get("grid_meta", ""))
	m.add_theme_font_size_override("font_size", 11)
	m.add_theme_color_override("font_color", Color(0.70, 0.76, 0.82, 0.82))
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(m)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(sp2)
	var check := Label.new()
	check.text = "●"
	check.add_theme_font_size_override("font_size", 11)
	check.add_theme_color_override("font_color", GOLD)
	check.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(check)
	btn.set_meta("title_lbl", t)
	btn.set_meta("sub_lbl", s)
	btn.set_meta("meta_lbl", m)
	btn.set_meta("check_lbl", check)
	_mode_boxes[key] = btn
	return btn


func _single_setting_box(caption: String, ctrl: Control) -> PanelContainer:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.custom_minimum_size = Vector2(0, 56)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	var sb := _flat_box(Color(0.030, 0.056, 0.080, 0.86), Color(0.62, 0.74, 0.84, 0.20), 1, 4)
	sb.content_margin_left = 12
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	box.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(col)
	var cap := Label.new()
	cap.text = caption
	cap.add_theme_font_size_override("font_size", 10)
	cap.add_theme_color_override("font_color", Color(0.60, 0.67, 0.73, 0.85))
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(cap)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_child(ctrl)
	return box


func _build_single_detail_panel() -> Control:
	var panel := PanelContainer.new()
	panel.name = "SingleDetailPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.clip_contents = true
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := _flat_box(Color(0.026, 0.052, 0.076, 0.96), Color(GOLD.r, GOLD.g, GOLD.b, 0.42), 1, 6)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	panel.add_theme_stylebox_override("panel", sb)

	var wrap := Control.new()
	wrap.clip_contents = true
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(wrap)
	var art := TextureRect.new()
	art.name = "SingleDetailArt"
	art.texture = MODE_PAPER_PORTRAIT
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.anchor_left = 0.52
	art.anchor_right = 1.0
	art.anchor_top = 0.0
	art.anchor_bottom = 1.0
	art.offset_left = 0.0
	art.offset_right = 0.0
	art.offset_top = 0.0
	art.offset_bottom = 0.0
	art.modulate = Color(0.86, 0.95, 1.05, 0.52)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(art)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray([
		Color(0.022, 0.043, 0.062, 0.97),
		Color(0.022, 0.043, 0.062, 0.88),
		Color(0.022, 0.043, 0.062, 0.36),
	])
	var gtex := GradientTexture2D.new()
	gtex.gradient = grad
	gtex.width = 256
	gtex.height = 4
	gtex.fill_from = Vector2(0.0, 0.0)
	gtex.fill_to = Vector2(1.0, 0.0)
	var shade := TextureRect.new()
	shade.name = "SingleDetailShade"
	shade.texture = gtex
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(shade)

	var content_margin := MarginContainer.new()
	content_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	content_margin.add_theme_constant_override("margin_left", 26)
	content_margin.add_theme_constant_override("margin_right", 24)
	content_margin.add_theme_constant_override("margin_top", 22)
	content_margin.add_theme_constant_override("margin_bottom", 18)
	content_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(content_margin)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 7)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content_margin.add_child(col)

	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var kicker := Label.new()
	kicker.text = "CURRENT MODE · 当前玩法"
	kicker.add_theme_font_size_override("font_size", 10)
	kicker.add_theme_color_override("font_color", Color(0.91, 0.72, 0.40, 0.95))
	kicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kicker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(kicker)
	_single_detail_tag = Label.new()
	_single_detail_tag.name = "SingleDetailTag"
	_single_detail_tag.add_theme_font_size_override("font_size", 10)
	_single_detail_tag.add_theme_color_override("font_color", Color("#f1d487"))
	var tag_style := StyleBoxFlat.new()
	tag_style.bg_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.10)
	tag_style.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.55)
	tag_style.set_border_width_all(1)
	tag_style.set_corner_radius_all(10)
	tag_style.content_margin_left = 12
	tag_style.content_margin_right = 12
	tag_style.content_margin_top = 3
	tag_style.content_margin_bottom = 3
	_single_detail_tag.add_theme_stylebox_override("normal", tag_style)
	_single_detail_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_single_detail_tag)

	_single_mode_title = Label.new()
	_single_mode_title.name = "SingleModeTitle"
	_single_mode_title.add_theme_font_size_override("font_size", 38)
	_single_mode_title.add_theme_color_override("font_color", Color("#f6e7b6"))
	_single_mode_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_single_mode_title)
	_single_detail_en = Label.new()
	_single_detail_en.add_theme_font_size_override("font_size", 10)
	_single_detail_en.add_theme_color_override("font_color", TEXT_DIM)
	_single_detail_en.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_single_detail_en)
	_single_mode_desc = Label.new()
	_single_mode_desc.name = "SingleModeDesc"
	_single_mode_desc.add_theme_font_size_override("font_size", 15)
	_single_mode_desc.add_theme_color_override("font_color", Color(0.92, 0.94, 0.96, 0.95))
	_single_mode_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_single_mode_desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_single_mode_desc)
	var sep := ColorRect.new()
	sep.color = Color(0.92, 0.74, 0.40, 0.45)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sep)
	_single_detail_bullets = VBoxContainer.new()
	_single_detail_bullets.name = "SingleDetailBullets"
	_single_detail_bullets.add_theme_constant_override("separation", 7)
	_single_detail_bullets.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_single_detail_bullets)
	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(sp)
	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", 10)
	summary_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(summary_row)
	var set_box := PanelContainer.new()
	set_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	set_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sum_style := _flat_box(Color(0.030, 0.058, 0.082, 0.86), Color(0.62, 0.74, 0.84, 0.22), 1, 4)
	sum_style.content_margin_left = 12
	sum_style.content_margin_right = 10
	sum_style.content_margin_top = 7
	sum_style.content_margin_bottom = 7
	set_box.add_theme_stylebox_override("panel", sum_style)
	summary_row.add_child(set_box)
	var set_col := VBoxContainer.new()
	set_col.add_theme_constant_override("separation", 1)
	set_box.add_child(set_col)
	var set_cap := Label.new()
	set_cap.text = "当前设置"
	set_cap.add_theme_font_size_override("font_size", 10)
	set_cap.add_theme_color_override("font_color", Color(0.62, 0.69, 0.75, 0.85))
	set_col.add_child(set_cap)
	_single_detail_setting = Label.new()
	_single_detail_setting.add_theme_font_size_override("font_size", 13)
	_single_detail_setting.add_theme_color_override("font_color", TEXT)
	set_col.add_child(_single_detail_setting)
	var dur_box := PanelContainer.new()
	dur_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dur_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dur_style := sum_style.duplicate() as StyleBoxFlat
	dur_box.add_theme_stylebox_override("panel", dur_style)
	summary_row.add_child(dur_box)
	var dur_col := VBoxContainer.new()
	dur_col.add_theme_constant_override("separation", 1)
	dur_box.add_child(dur_col)
	var dur_cap := Label.new()
	dur_cap.text = "预计时长"
	dur_cap.add_theme_font_size_override("font_size", 10)
	dur_cap.add_theme_color_override("font_color", Color(0.62, 0.69, 0.75, 0.85))
	dur_col.add_child(dur_cap)
	_single_detail_duration = Label.new()
	_single_detail_duration.add_theme_font_size_override("font_size", 13)
	_single_detail_duration.add_theme_color_override("font_color", TEXT)
	dur_col.add_child(_single_detail_duration)
	return panel


func _refresh_mode_boxes() -> void:
	var pres: Dictionary = MODE_PRESENTATION.get(_mode, {})
	for key in _mode_boxes.keys():
		var btn: Button = _mode_boxes[key]
		if btn == null or not is_instance_valid(btn):
			continue
		var active: bool = String(key) == _mode
		btn.add_theme_stylebox_override("normal", _a_mode_box_style(active, false))
		btn.add_theme_stylebox_override("hover", _a_mode_box_style(active, true))
		btn.add_theme_stylebox_override("pressed", _a_mode_box_style(active, false))
		var t := btn.get_meta("title_lbl", null) as Label
		if t != null:
			t.add_theme_color_override("font_color", Color("#f8e8b8") if active else TEXT)
		var c := btn.get_meta("check_lbl", null) as Label
		if c != null:
			c.visible = active
		var m := btn.get_meta("meta_lbl", null) as Label
		if m != null:
			m.add_theme_color_override("font_color",
					Color(0.86, 0.75, 0.54, 0.95) if active else Color(0.70, 0.76, 0.82, 0.82))
	if _single_mode_title != null:
		_single_mode_title.text = _mode_label()
	if _single_mode_desc != null:
		_single_mode_desc.text = String(pres.get("desc", ""))
	if _single_detail_tag != null:
		_single_detail_tag.text = String(pres.get("tag", ""))
	if _single_detail_en != null:
		_single_detail_en.text = String(pres.get("en", ""))
	if _single_detail_bullets != null and is_instance_valid(_single_detail_bullets):
		for child in _single_detail_bullets.get_children():
			_single_detail_bullets.remove_child(child)
			child.queue_free()
		for b in pres.get("bullets", []):
			_single_detail_bullets.add_child(_entry_bullet(String(b), 14))
	if _single_detail_duration != null:
		_single_detail_duration.text = String(pres.get("duration", ""))
	_refresh_single_setting_summary()


func _refresh_single_setting_summary() -> void:
	if _single_detail_setting == null or not is_instance_valid(_single_detail_setting):
		return
	if bool(MODES[_mode_index()].get("fixed", false)):
		_single_detail_setting.text = "%d 个机器人（固定）" % _bot_count
		return
	var diff_txt := "普通"
	if _difficulty == "easy":
		diff_txt = "简单"
	elif _difficulty == "hard":
		diff_txt = "困难"
	_single_detail_setting.text = "%d 个机器人 · %s难度" % [_bot_count, diff_txt]


## 图鉴入口页：三张牌面（角色图鉴 / 牌意一览 / 事件），牌面不做闪光特效。
func _open_codex_hub() -> void:
	var body := _make_page("codex", "图鉴", "CODEX", "大厅", _close_page)
	var hub := CodexHub.new()
	hub.name = "CodexHub"
	body.add_child(hub)
	hub.chosen.connect(_on_codex_chosen)


func _on_codex_chosen(kind: String) -> void:
	match kind:
		"heroes":
			_open_heroes_page(true)
		"cards":
			_open_card_type_hub()
		"events":
			_open_events_page(true)


## 图鉴 / 牌义分栏的通用外框：左列列表 + 右列详情。
func _codex_split_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "CodexSplitRow"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 18)
	return row


func _codex_list_scroll(list_name: String) -> Array:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(400, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	scroll.add_child(margin)
	var list := VBoxContainer.new()
	list.name = list_name
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	margin.add_child(list)
	return [scroll, list]


func _codex_panel() -> StyleBoxFlat:
	var box := _flat_box(Color(0.035, 0.06, 0.095, 0.86),
			Color(0.62, 0.74, 0.84, 0.22), 1, 6)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 14
	box.content_margin_bottom = 14
	return box


## 列表行样式：普通 / 悬停 / 选中，与选将横条一致。
func _codex_row_style(btn: Button, accent: Color, chosen: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = GameTheme.CARD_BG
	normal.border_color = Color(0.32, 0.32, 0.44)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 0
	normal.content_margin_right = 0
	normal.content_margin_top = 0
	normal.content_margin_bottom = 0
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = GameTheme.PANEL
	hover.border_color = accent.lightened(0.25)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = GameTheme.PANEL
	pressed.border_color = GameTheme.GOLD
	pressed.set_border_width_all(2)
	var active := normal.duplicate() as StyleBoxFlat
	active.bg_color = GameTheme.PANEL
	active.border_color = GameTheme.GOLD
	active.set_border_width_all(2)
	btn.add_theme_stylebox_override("normal", active if chosen else normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var nm := btn.get_meta("name_label", null) as Label
	if nm != null:
		nm.add_theme_color_override("font_color",
				GameTheme.GOLD if chosen else accent.lightened(0.42))


func _codex_row_art(hero_name: String, px: float) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(px, px)
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art := HeroPortrait.try_make(hero_name, px, px, PlayerAvatar.HERO_FOCUS)
	if art != null:
		holder.add_child(art)
	else:
		var empty := ColorRect.new()
		empty.color = Color(0.18, 0.16, 0.14)
		empty.set_anchors_preset(Control.PRESET_FULL_RECT)
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(empty)
	return holder


## 角色图鉴：左侧长方形列表，右侧全息立绘 + 详细信息（与选将详情同款）。
func _open_heroes_page(from_hub := true) -> void:
	var body := _make_page("heroes", "角色图鉴", "PERSONNEL",
			"图鉴" if from_hub else "大厅",
			_open_codex_hub if from_hub else _close_page)
	var row := _codex_split_row()
	body.add_child(row)

	var parts := _codex_list_scroll("CodexHeroList")
	var scroll: ScrollContainer = parts[0]
	var list: VBoxContainer = parts[1]
	row.add_child(scroll)
	for hero in _gallery:
		var hero_name := String(hero)
		var btn := _codex_hero_row(hero_name)
		list.add_child(btn)
		_codex_buttons[hero_name] = btn

	var panel := PanelContainer.new()
	panel.name = "CodexHeroDetailPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _codex_panel())
	row.add_child(panel)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(hbox)

	_codex_hero_card = HoloCard.new()
	_codex_hero_card.name = "CodexHeroHolo"
	_codex_hero_card.custom_minimum_size = Vector2(330, 0)
	_codex_hero_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_codex_hero_card.fixed_card_h = 400.0
	hbox.add_child(_codex_hero_card)

	var info := VBoxContainer.new()
	info.name = "CodexHeroInfo"
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 6)
	hbox.add_child(info)

	_codex_hero_name_lbl = GameTheme.label("", 30, GameTheme.GOLD)
	_codex_hero_name_lbl.name = "CodexHeroName"
	_codex_hero_name_lbl.clip_text = true
	_codex_hero_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(_codex_hero_name_lbl)
	_codex_hero_meta_lbl = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_codex_hero_meta_lbl.name = "CodexHeroMeta"
	info.add_child(_codex_hero_meta_lbl)
	_codex_hero_quote_lbl = GameTheme.label("", 14, Color(0.80, 0.86, 0.92, 0.9))
	_codex_hero_quote_lbl.name = "CodexHeroQuote"
	_codex_hero_quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_child(_codex_hero_quote_lbl)

	var skills_scroll := ScrollContainer.new()
	skills_scroll.name = "CodexHeroSkillsScroll"
	skills_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	skills_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skills_scroll.custom_minimum_size = Vector2(0, 260)
	skills_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	info.add_child(skills_scroll)
	_codex_hero_skills_box = VBoxContainer.new()
	_codex_hero_skills_box.name = "CodexHeroSkills"
	_codex_hero_skills_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_codex_hero_skills_box.add_theme_constant_override("separation", 10)
	skills_scroll.add_child(_codex_hero_skills_box)

	var default_hero := String(_gallery[0]) if not _gallery.is_empty() else ""
	if default_hero != "":
		_select_codex_hero(default_hero)


func _codex_hero_row(hero_name: String) -> Button:
	var data := HeroData.get_hero(hero_name)
	var kingdom := String(data.get("kingdom", ""))
	var kcol: Color = GameTheme.KINGDOM_COLOR.get(kingdom, GameTheme.TEXT_DIM)
	var btn := GameTheme.make_button("", GameTheme.CARD_BG, GameTheme.FONT_SIZE_BODY, 6)
	btn.name = "CodexHeroRow"
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 92)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.set_meta("hero", hero_name)
	btn.set_meta("accent", kcol)
	btn.pressed.connect(func(): _select_codex_hero(hero_name))

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10.0
	row.offset_right = -14.0
	row.offset_top = 8.0
	row.offset_bottom = -8.0
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)
	row.add_child(_codex_row_art(hero_name, 70.0))

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var nm := GameTheme.label(hero_name, 19, kcol.lightened(0.42))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(nm)
	btn.set_meta("name_label", nm)
	var hp_txt := _hp_text(data)
	var done_txt := "" if HeroData.is_implemented(hero_name) else " · 未完成"
	var meta := GameTheme.label("%s · 体力 %s%s" % [kingdom, hp_txt, done_txt],
			12, GameTheme.TEXT_DIM)
	meta.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(meta)
	_codex_row_style(btn, kcol, false)
	return btn


func _select_codex_hero(hero_name: String) -> void:
	if not _codex_buttons.has(hero_name):
		return
	for key in _codex_buttons.keys():
		var btn := _codex_buttons[key] as Button
		if btn == null:
			continue
		var accent: Color = btn.get_meta("accent", GameTheme.TEXT_DIM)
		_codex_row_style(btn, accent, String(key) == hero_name)
	var data := HeroData.get_hero(hero_name)
	var kingdom := String(data.get("kingdom", ""))
	var hp_txt := _hp_text(data)
	var done_txt := "" if HeroData.is_implemented(hero_name) else " · 未完成（暂不可上场）"
	if _codex_hero_card != null:
		_codex_hero_card.set_hero(hero_name)
		_codex_hero_card.hero_name = hero_name
	if _codex_hero_name_lbl != null:
		_codex_hero_name_lbl.text = hero_name
	if _codex_hero_meta_lbl != null:
		_codex_hero_meta_lbl.text = "%s · 体力 %s%s" % [kingdom, hp_txt, done_txt]
	if _codex_hero_quote_lbl != null:
		var quote := String(data.get("title", ""))
		_codex_hero_quote_lbl.text = "「%s」" % quote if quote != "" else ""
		_codex_hero_quote_lbl.visible = quote != ""
	if _codex_hero_skills_box != null:
		for child in _codex_hero_skills_box.get_children():
			_codex_hero_skills_box.remove_child(child)
			child.queue_free()
		var skills: Array = data.get("skills", [])
		if skills.is_empty():
			_codex_hero_skills_box.add_child(GameTheme.label(
					"暂无技能说明。", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM))
		for sk in skills:
			var sd: Dictionary = sk
			var kind_txt := "被动" if bool(sd.get("is_passive", false)) else "主动"
			var sk_name := GameTheme.label("【%s】%s" % [String(sd.get("name", "")), kind_txt],
					17, Color(0.56, 0.83, 0.91))
			_codex_hero_skills_box.add_child(sk_name)
			var sk_desc := GameTheme.label(String(sd.get("description", "")), 14, GameTheme.TEXT)
			sk_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_codex_hero_skills_box.add_child(sk_desc)


## 牌意一览第一层：基本牌 / 锦囊牌 / 装备牌，三张牌使用单独设计的牌面。
func _open_card_type_hub() -> void:
	var body := _make_page("card_types", "牌意一览", "CARD GUIDE", "图鉴", _open_codex_hub)
	var hub := CodexHub.new()
	hub.name = "CardTypeHub"
	var entries: Array = []
	for kind in ["basic", "stratagem", "equipment"]:
		var info: Dictionary = CARD_KIND_INFO[kind]
		entries.append({
			"kind": kind,
			"title": String(info["title"]),
			"en": String(info["en"]),
			"icon": String(info["icon"]),
			"type": String(info["type"]),
			"badge": String(info["badge"]),
			"face": kind,
			"node": "CodexCard%s" % String(kind).capitalize(),
		})
	hub.entries_override = entries
	body.add_child(hub)
	hub.chosen.connect(_on_card_type_chosen)


func _on_card_type_chosen(kind: String) -> void:
	_open_card_list_page(kind)


## 牌义内页：左侧该类型卡牌列表，右侧牌面预览 + 规则说明。
func _open_card_list_page(kind: String) -> void:
	var info: Dictionary = CARD_KIND_INFO.get(kind, CARD_KIND_INFO["basic"])
	var title := String(info["title"])
	var en := String(info["en"])
	var body := _make_page("cards", title, en, "牌意一览", _open_card_type_hub)
	_codex_card_group = title
	_codex_card_entries.clear()
	_codex_card_rows.clear()
	_codex_card_preview = null
	_codex_card_title_lbl = null
	_codex_card_meta_lbl = null
	_codex_card_desc_lbl = null

	var row := _codex_split_row()
	body.add_child(row)
	var parts := _codex_list_scroll("CardCodexList")
	var scroll: ScrollContainer = parts[0]
	var list: VBoxContainer = parts[1]
	row.add_child(scroll)
	var entries := _codex_card_entries_for(title)
	for entry in entries:
		var card_name := String(entry["name"])
		var btn := _codex_card_row(entry)
		list.add_child(btn)
		_codex_card_entries[card_name] = entry
		_codex_card_rows[card_name] = btn

	var panel := PanelContainer.new()
	panel.name = "CardCodexDetailPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _codex_panel())
	row.add_child(panel)
	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	panel.add_child(hbox)

	var wrap := Control.new()
	wrap.name = "CardPreviewWrap"
	wrap.custom_minimum_size = Vector2(240, 320)
	wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(wrap)
	_codex_card_preview = CardView.new()
	_codex_card_preview.name = "CodexCardPreview"
	_codex_card_preview.focus_mode = Control.FOCUS_NONE
	_codex_card_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_codex_card_preview.tooltip_text = ""
	## CardView 绕中心缩放；补偿 pivot 偏移，让放大后的牌面从 wrap 左上 16,14 开始。
	_codex_card_preview.position = Vector2(74.5, 96.5)
	_codex_card_preview.scale = Vector2(2.3, 2.3)
	wrap.add_child(_codex_card_preview)

	var detail := VBoxContainer.new()
	detail.name = "CodexCardInfo"
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 8)
	hbox.add_child(detail)
	_codex_card_title_lbl = GameTheme.label("", 26, GameTheme.GOLD)
	_codex_card_title_lbl.name = "CodexCardTitle"
	_codex_card_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(_codex_card_title_lbl)
	_codex_card_meta_lbl = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_codex_card_meta_lbl.name = "CodexCardMeta"
	detail.add_child(_codex_card_meta_lbl)
	_codex_card_desc_lbl = GameTheme.label("", 16, GameTheme.TEXT)
	_codex_card_desc_lbl.name = "CodexCardDesc"
	_codex_card_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(_codex_card_desc_lbl)

	if not entries.is_empty():
		_select_codex_card(String(entries[0]["name"]))
	elif _codex_card_title_lbl != null:
		_codex_card_title_lbl.text = "该类别暂无卡牌"


func _codex_card_entries_for(group: String) -> Array:
	var seen := {}
	var out: Array = []
	for card in CardData.create_deck():
		var ctype := String(CardData.TYPE_CN.get(int(card.get("card_type", -1)), ""))
		if ctype != group:
			continue
		var card_name := CardData.display_name(card)
		if seen.has(card_name):
			seen[card_name]["count"] = int(seen[card_name]["count"]) + 1
			continue
		var entry := {"name": card_name, "count": 1, "sample": card}
		seen[card_name] = entry
		out.append(entry)
	return out


func _card_group_type(group: String) -> String:
	for k in CARD_KIND_INFO:
		if String(CARD_KIND_INFO[k]["title"]) == group:
			return String(CARD_KIND_INFO[k]["type"])
	return "基本"


func _codex_card_row(entry: Dictionary) -> Button:
	var card_name := String(entry["name"])
	var group := _codex_card_group
	var th: Dictionary = GameTheme.TYPE_THEME.get(_card_group_type(group), GameTheme.FALLBACK_THEME)
	var accent: Color = th.get("accent", GameTheme.TEXT)
	var btn := GameTheme.make_button("", GameTheme.CARD_BG, GameTheme.FONT_SIZE_BODY, 6)
	btn.name = "CodexCardRow"
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 92)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.set_meta("card", card_name)
	btn.set_meta("accent", accent)
	btn.pressed.connect(func(): _select_codex_card(card_name))

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10.0
	row.offset_right = -14.0
	row.offset_top = 8.0
	row.offset_bottom = -8.0
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)
	var pv_wrap := Control.new()
	pv_wrap.custom_minimum_size = Vector2(52, 72)
	pv_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pv_wrap.clip_contents = true
	pv_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(pv_wrap)
	var pv := CardView.new()
	pv.name = "CardRowPreview"
	pv.focus_mode = Control.FOCUS_NONE
	pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pv.tooltip_text = ""
	pv.setup(entry["sample"], false, true)
	## 绕中心缩放到 0.55，补偿 pivot 偏移使视觉牌面从 wrap 左上 1,1 开始。
	pv.position = Vector2(-19.25, -27.58)
	pv.scale = Vector2(0.55, 0.55)
	pv_wrap.add_child(pv)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(top)
	var nm := GameTheme.label(CardData.titled(card_name), 17, accent.lightened(0.42))
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(nm)
	btn.set_meta("name_label", nm)
	var cnt := GameTheme.label("×%d" % int(entry["count"]), 12, GameTheme.TEXT_DIM)
	cnt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(cnt)
	_codex_row_style(btn, accent, false)
	return btn


func _select_codex_card(card_name: String) -> void:
	if not _codex_card_entries.has(card_name):
		return
	for key in _codex_card_rows.keys():
		var row := _codex_card_rows[key] as Button
		if row == null:
			continue
		var accent: Color = row.get_meta("accent", GameTheme.TEXT)
		_codex_row_style(row, accent, String(key) == card_name)
	var entry: Dictionary = _codex_card_entries[card_name]
	var sample: Dictionary = entry["sample"]
	var th: Dictionary = GameTheme.TYPE_THEME.get(_card_group_type(_codex_card_group),
			GameTheme.FALLBACK_THEME)
	var badge := String(th.get("badge", ""))
	var meta_txt := "共 %d 张 · 牌面右上角标「%s」" % [int(entry["count"]), badge]
	var rng := int(sample.get("attack_range", 0))
	if rng > 0:
		meta_txt += " · 攻击范围 %d" % rng
	if _codex_card_preview != null:
		_codex_card_preview.setup(sample, false, true)
		_codex_card_preview.tooltip_text = ""
	if _codex_card_title_lbl != null:
		_codex_card_title_lbl.text = CardData.titled(card_name)
	if _codex_card_meta_lbl != null:
		_codex_card_meta_lbl.text = meta_txt
	if _codex_card_desc_lbl != null:
		_codex_card_desc_lbl.text = CardData.desc_of(card_name)


## 打开武将详情浮层（全息立绘 + 技能）。同一时间只留一层。
func _open_hero_detail(hero_name: String, can_pick := false, on_pick := Callable()) -> void:
	if is_instance_valid(_detail_overlay):
		return
	_detail_overlay = HeroDetailOverlay.popup(self, hero_name, can_pick)
	_detail_overlay.closed.connect(func(): _detail_overlay = null)
	if can_pick and on_pick.is_valid():
		_detail_overlay.picked.connect(on_pick)


## 牌意一览页：复用牌义面板，嵌进图鉴页里。
func _open_cards_page() -> void:
	var body := _make_page("cards", "牌意一览", "CARD GUIDE",
			"图鉴", _open_codex_hub)
	var codex := CardCodex.new()
	codex.name = "PageCardCodex"
	codex.embedded = true
	codex.show_title = false
	codex.close_hook = _on_page_back
	body.add_child(codex)


func _open_events_page(from_hub := false) -> void:
	var body := _make_page("events", "事件", "FIELD GUIDE",
			"图鉴" if from_hub else "大厅",
			_open_codex_hub if from_hub else _close_page)
	body.add_child(_empty_state("事件系统筹备中", "这里以后会放各种事件——先留空。"))


func _open_history_page() -> void:
	var body := _make_page("history", "山鸡往事", "CHRONICLE", "大厅", _close_page)
	body.add_child(_empty_state("山鸡往事筹备中", "这里以后会讲山鸡杀的故事——先留空。"))


func _empty_state(title: String, desc: String) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _flat_box(Color(0.03, 0.06, 0.09, 0.5), Color(0.62, 0.74, 0.84, 0.28), 1))
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 26)
	t.add_theme_color_override("font_color", TEXT_DIM)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(t)
	var d := Label.new()
	d.text = desc
	d.add_theme_font_size_override("font_size", 15)
	d.add_theme_color_override("font_color", Color(0.62, 0.70, 0.78, 0.8))
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(d)
	return panel


func _open_profile_page() -> void:
	var body := _make_page("profile", "个人档案", "PROFILE", "大厅", _close_page)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 30)
	body.add_child(row)

	## 左侧徽章
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(250, 0)
	left.add_theme_constant_override("separation", 12)
	row.add_child(left)
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(220, 220)
	badge.add_theme_stylebox_override("panel", _flat_box(Color(0.04, 0.075, 0.11, 0.8), GOLD, 1, 110))
	left.add_child(badge)
	var bcol := VBoxContainer.new()
	bcol.alignment = BoxContainer.ALIGNMENT_CENTER
	bcol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bcol.add_theme_constant_override("separation", 4)
	badge.add_child(bcol)
	var badge_avatar := PlayerAvatar.new()
	badge_avatar.name = "ProfileAvatar"
	badge_avatar.custom_minimum_size = Vector2(132, 132)
	badge_avatar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	badge_avatar.enable_click()
	badge_avatar.tooltip_text = "点击更换头像"
	badge_avatar.clicked.connect(_open_avatar_picker)
	bcol.add_child(badge_avatar)
	var b1 := Label.new()
	b1.text = "破局者"
	b1.add_theme_font_size_override("font_size", 14)
	b1.add_theme_color_override("font_color", ORANGE)
	b1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bcol.add_child(b1)
	var b2 := Label.new()
	b2.text = Profile.player_name
	b2.add_theme_font_size_override("font_size", 18)
	b2.add_theme_color_override("font_color", TEXT)
	b2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bcol.add_child(b2)
	var b3 := Label.new()
	b3.text = "ID. 0001"
	b3.add_theme_font_size_override("font_size", 11)
	b3.add_theme_color_override("font_color", TEXT_DIM)
	b3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bcol.add_child(b3)
	var note := Label.new()
	note.text = "只记录单机对战\n各模式分开统计，可看合计"
	note.add_theme_font_size_override("font_size", 12)
	note.add_theme_color_override("font_color", TEXT_DIM)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(note)

	## 右侧数据
	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(right_scroll)
	_profile_box = VBoxContainer.new()
	_profile_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_box.add_theme_constant_override("separation", 14)
	right_scroll.add_child(_profile_box)
	_fill_profile()


func _fill_profile() -> void:
	if _profile_box == null:
		return
	for c in _profile_box.get_children():
		c.queue_free()
	_profile_box.add_child(_section_title("CAREER  /  LOCAL RECORD"))

	## 改名
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	_profile_box.add_child(name_row)
	var name_lbl := Label.new()
	name_lbl.text = "称呼"
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", TEXT_DIM)
	name_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(name_lbl)
	var edit := GameTheme.make_input("你的称呼", Profile.player_name)
	Profile.configure_nickname_input(edit)
	edit.custom_minimum_size = Vector2(240, 36)
	name_row.add_child(edit)
	var save := GameTheme.make_button("保存", GameTheme.ACCENT2, 14, 16)
	name_row.add_child(save)
	var save_msg := Label.new()
	save_msg.name = "ProfileSaveStatus"
	save_msg.text = Profile.save_status_text()
	save_msg.add_theme_font_size_override("font_size", 12)
	save_msg.add_theme_color_override("font_color",
			TEXT_DIM if Profile.last_save_ok else GameTheme.DANGER.lightened(0.25))
	save_msg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	save_msg.custom_minimum_size = Vector2(216, 36)
	save_msg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_row.add_child(save_msg)
	var error := preload("res://scripts/ui/nickname_error.gd").new()
	save_msg.add_child(error)
	error.add_theme_font_override("font", GameTheme.ui_font())
	error.add_theme_font_size_override("font_size", 14)
	error.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	# 仅调整错误提示的静止位置，保留输入框、按钮与普通存档状态的间距。
	error.rest_x = 16.0 - name_row.get_theme_constant("separation")
	error.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var commit := func(_text: String = "") -> void:
		var clean := Profile.clean_nickname(edit.text)
		if clean == Profile.player_name:
			error.clear_error()
			edit.text = Profile.player_name
			save_msg.text = Profile.save_status_text()
			return
		var problem := Profile.nickname_error(clean)
		if problem != "":
			save_msg.text = ""
			error.display(problem)
			return
		error.clear_error()
		if not Profile.set_player_name(clean):
			Sfx.play("error")
			save_msg.text = Profile.save_status_text()
	save.pressed.connect(func(): commit.call(edit.text))
	edit.text_submitted.connect(commit)
	edit.focus_exited.connect(commit)

	var total: Dictionary = Profile.totals()
	var matches := int(total.get("matches", 0))
	var wins := int(total.get("wins", 0))
	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 34)
	_profile_box.add_child(stats_row)
	stats_row.add_child(_stat_block("累计场次", str(matches)))
	stats_row.add_child(_stat_block("胜利场次", str(wins)))
	stats_row.add_child(_stat_block("胜率", ("%d%%" % roundi(100.0 * wins / matches)) if matches > 0 else "—"))
	stats_row.add_child(_stat_block("造成伤害", str(int(total.get("damage", 0)))))
	stats_row.add_child(_stat_block("治疗量", str(int(total.get("healing", 0)))))

	var roles: Dictionary = total.get("wins_by_role", {})
	var losses: Dictionary = total.get("losses_by_role", {})
	_profile_box.add_child(_section_title("身份胜负（合计）"))
	var role_row := HBoxContainer.new()
	role_row.add_theme_constant_override("separation", 26)
	_profile_box.add_child(role_row)
	for role in ["主公", "忠臣", "反贼", "内奸"]:
		role_row.add_child(_stat_block(GameTheme.role_label(role),
				"胜 %d / 负 %d" % [int(roles.get(role, 0)), int(losses.get(role, 0))], 20))

	_profile_box.add_child(_section_title("各模式战绩"))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 8)
	_profile_box.add_child(grid)
	for h in ["模式", "场次", "胜场", "造成伤害", "治疗量"]:
		var hl := Label.new()
		hl.text = h
		hl.add_theme_font_size_override("font_size", 13)
		hl.add_theme_color_override("font_color", TEXT_DIM)
		hl.custom_minimum_size = Vector2(120, 0)
		grid.add_child(hl)
	for key in Profile.MODE_ORDER:
		var m: Dictionary = Profile.mode_data(key)
		var cells := [
			Profile.mode_label(key),
			str(int(m.get("matches", 0))),
			str(int(m.get("wins", 0))),
			str(int(m.get("damage", 0))),
			str(int(m.get("healing", 0))),
		]
		for txt in cells:
			var l := Label.new()
			l.text = txt
			l.add_theme_font_size_override("font_size", 15)
			l.add_theme_color_override("font_color", TEXT)
			l.custom_minimum_size = Vector2(120, 0)
			grid.add_child(l)
	var sum_cells := [
		"合计", str(matches), str(wins),
		str(int(total.get("damage", 0))), str(int(total.get("healing", 0))),
	]
	for txt in sum_cells:
		var l := Label.new()
		l.text = txt
		l.add_theme_font_size_override("font_size", 15)
		l.add_theme_color_override("font_color", GOLD)
		l.custom_minimum_size = Vector2(120, 0)
		grid.add_child(l)



	## 对局回放：最近 N 局单机自动保存，点击直接看回放。
	_profile_box.add_child(_section_title("对局回放"))
	var replay_tip := Label.new()
	replay_tip.text = "单机对局结束后自动保存最近 %d 局（设置 → 游戏里可改）" % Settings.replay_keep
	replay_tip.add_theme_font_size_override("font_size", 12)
	replay_tip.add_theme_color_override("font_color", TEXT_DIM)
	_profile_box.add_child(replay_tip)
	var replays: Array = ReplayStore.list_replays()
	if replays.is_empty():
		var empty_replay := Label.new()
		empty_replay.name = "ReplayEmpty"
		empty_replay.text = "还没有回放。打完一局单机对战后，会自动出现在这里。"
		empty_replay.add_theme_font_size_override("font_size", 13)
		empty_replay.add_theme_color_override("font_color", TEXT_DIM)
		_profile_box.add_child(empty_replay)
	else:
		var replay_list := VBoxContainer.new()
		replay_list.name = "ReplayList"
		replay_list.add_theme_constant_override("separation", 6)
		_profile_box.add_child(replay_list)
		for raw in replays:
			if not (raw is Dictionary):
				continue
			var item: Dictionary = raw
			var rr := HBoxContainer.new()
			rr.add_theme_constant_override("separation", 10)
			var won := bool(item.get("won", false))
			var res_lbl := Label.new()
			res_lbl.text = "胜" if won else "负"
			res_lbl.add_theme_font_size_override("font_size", 15)
			res_lbl.add_theme_color_override("font_color", GOLD if won else GameTheme.DANGER.lightened(0.25))
			res_lbl.custom_minimum_size = Vector2(24, 0)
			rr.add_child(res_lbl)
			var title_lbl := Label.new()
			var role_txt := GameTheme.role_label(String(item.get("role", "")))
			if role_txt == "":
				role_txt = "无身份" if String(item.get("mode", "")) == "brawl" else "身份未知"
			title_lbl.text = "%s · %s · 武将 %s · 身份 %s" % [
				String(item.get("time", "")),
				String(item.get("mode_label", "")),
				String(item.get("hero", "")),
				role_txt,
			]
			title_lbl.add_theme_font_size_override("font_size", 13)
			title_lbl.add_theme_color_override("font_color", TEXT)
			title_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			rr.add_child(title_lbl)
			var meta_lbl := Label.new()
			meta_lbl.text = "%d 回合 · %d 步" % [int(item.get("turns", 0)), int(item.get("steps", 0))]
			meta_lbl.add_theme_font_size_override("font_size", 12)
			meta_lbl.add_theme_color_override("font_color", TEXT_DIM)
			meta_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			rr.add_child(meta_lbl)
			var sp := Control.new()
			sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rr.add_child(sp)
			var watch := GameTheme.make_button("观看回放", GameTheme.ACCENT2, 12, 12)
			watch.custom_minimum_size = Vector2(0, 30)
			watch.pressed.connect(_open_replay.bind(String(item.get("id", ""))))
			rr.add_child(watch)
			replay_list.add_child(rr)

## 打开一条单机对局回放。
func _open_replay(replay_id: String) -> void:
	var replay: Dictionary = ReplayStore.load_replay(replay_id)
	if replay.is_empty():
		_show_toast("回放文件丢失或损坏")
		return
	var viewer = REPLAY_VIEWER.new()
	viewer.name = "ReplayViewer"
	viewer.setup(self, replay)


func _stat_block(caption: String, value: String, value_size: int = 30) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	var cap := Label.new()
	cap.text = caption
	cap.add_theme_font_size_override("font_size", 13)
	cap.add_theme_color_override("font_color", TEXT_DIM)
	box.add_child(cap)
	var val := Label.new()
	val.text = value
	val.add_theme_font_size_override("font_size", value_size)
	val.add_theme_color_override("font_color", GOLD)
	box.add_child(val)
	return box


# ---------------------------------------------------------------------------
# 单机设置与选将（沿用原有接口，方便自检脚本驱动）
# ---------------------------------------------------------------------------

func _on_start_single_player() -> void:
	if _confirm_bot_interval():
		_show_hero_draft()


func _show_hero_draft() -> void:
	if is_instance_valid(_draft):
		return
	var choices: Array = HeroData.selectable_names()
	choices.sort_custom(func(a, b): return _hero_sort_key(str(a)) < _hero_sort_key(str(b)))
	if choices.is_empty():
		_start_table("")
		return
	_draft = HeroDraft.popup(self, choices, "选将 · %s" % _mode_label(), true)
	_draft.picked.connect(_on_draft_picked)
	_draft.cancelled.connect(_close_draft)
	_draft.reroll_requested.connect(_on_draft_reroll)


func _on_draft_reroll() -> void:
	if not is_instance_valid(_draft) or _draft.rerolls_left <= 0:
		return
	var offers: Array = HeroData.deal_offers(1)
	var choices: Array = offers[0] if offers.size() > 0 else []
	_draft.set_choices(choices, "选将 · %s" % _mode_label())
	_draft.rerolls_left = _draft.rerolls_left - 1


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
	table.call("setup_single_player", Profile.player_name, hero_name, _bot_count, _mode, _difficulty)
	get_tree().root.add_child.call_deferred(table)
	hide()


func _start_table_from(args: Dictionary) -> void:
	## 结算页「再来一局」沿用上一局参数。
	var scene := load(GAME_TABLE_SCENE) as PackedScene
	if scene == null:
		_show_toast("无法加载游戏场景")
		return
	var table := scene.instantiate()
	table.call("setup_single_player",
			Profile.player_name,
			String(args.get("hero", "")),
			int(args.get("bots", _bot_count)),
			String(args.get("mode", _mode)),
			String(args.get("difficulty", _difficulty)))
	get_tree().root.add_child.call_deferred(table)
	hide()


func _field(caption: String, ctrl: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var lbl := Label.new()
	lbl.text = caption
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", TEXT_DIM)
	lbl.custom_minimum_size = Vector2(96, 0)
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ctrl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(ctrl)
	return row


func _style_single_option(opt: OptionButton) -> void:
	var empty := StyleBoxFlat.new()
	empty.bg_color = Color(0, 0, 0, 0)
	empty.content_margin_left = 0
	empty.content_margin_right = 0
	empty.content_margin_top = 0
	empty.content_margin_bottom = 0
	var hover := empty.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1.0, 1.0, 1.0, 0.05)
	opt.add_theme_stylebox_override("normal", empty)
	opt.add_theme_stylebox_override("hover", hover)
	opt.add_theme_stylebox_override("pressed", hover)
	opt.add_theme_stylebox_override("disabled", empty)
	opt.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	opt.add_theme_color_override("font_color", TEXT)
	opt.add_theme_color_override("font_hover_color", Color("#f7e1a4"))
	opt.add_theme_color_override("font_pressed_color", TEXT)
	opt.add_theme_color_override("font_disabled_color", Color(0.86, 0.88, 0.90, 0.92))
	opt.add_theme_font_size_override("font_size", 14)
	opt.custom_minimum_size = Vector2(0, 26)


func _make_bot_interval() -> Control:
	var panel := PanelContainer.new()
	panel.name = "BotInterval"
	panel.tooltip_text = "单机机器人每步操作的时间间隔，响应时等待一半时间"
	var style := _flat_box(Color(0.030, 0.056, 0.080, 0.86), Color(0.62, 0.74, 0.84, 0.20), 1, 4)
	style.content_margin_left = 12
	style.content_margin_right = 10
	style.content_margin_top = 5
	style.content_margin_bottom = 5
	panel.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	row.add_child(GameTheme.label("机器人操作间隔", 14, TEXT))
	var slider := HSlider.new()
	_bot_interval_slider = slider
	slider.name = "BotIntervalSlider"
	slider.min_value = 0.1
	slider.max_value = 3.0
	slider.step = 0.1
	slider.value = Settings.bot_step_seconds
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	var edit := GameTheme.make_input("秒", "%.1f" % slider.value)
	_bot_interval_edit = edit
	edit.name = "BotIntervalInput"
	edit.caret_blink = true
	edit.caret_blink_interval = 0.5
	edit.custom_minimum_size = Vector2(70, 30)
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	row.add_child(edit)
	row.add_child(GameTheme.label("秒", 14, TEXT))
	var confirm := GameTheme.make_table_button("确认", GameTheme.ACCENT2, 13, 10)
	confirm.name = "ConfirmBotInterval"
	confirm.custom_minimum_size = Vector2(0, 30)
	confirm.focus_mode = Control.FOCUS_NONE
	row.add_child(confirm)
	var hint := GameTheme.label("0.1～3.0 秒", 13, TEXT_DIM)
	hint.custom_minimum_size.x = 96
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(hint)
	var error := preload("res://scripts/ui/nickname_error.gd").new()
	_bot_interval_error = error
	error.ready.connect(func():
		error.add_theme_font_override("font", GameTheme.ui_font())
		error.add_theme_font_size_override("font_size", 14))
	hint.add_child(error)
	error.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	error.visibility_changed.connect(func(): hint.text = "" if error.visible else "0.1～3.0 秒")
	edit.text_changed.connect(func(_value: String): error.clear_error())
	edit.text_submitted.connect(func(_value: String): _confirm_bot_interval())
	edit.focus_exited.connect(_confirm_bot_interval)
	confirm.pressed.connect(_confirm_bot_interval)
	slider.value_changed.connect(func(value: float):
		error.clear_error()
		edit.text = "%.1f" % value
		Settings.set_bot_step_seconds(value))
	return panel


func _input(event: InputEvent) -> void:
	# 空白区域和无焦点按钮不会主动接收焦点，点击时也要触发失焦确认。
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if is_instance_valid(_bot_interval_edit) and _bot_interval_edit.has_focus():
		var click := _bot_interval_edit.make_input_local(event) as InputEventMouseButton
		if not Rect2(Vector2.ZERO, _bot_interval_edit.size).has_point(click.position):
			_bot_interval_edit.release_focus()


func _confirm_bot_interval() -> bool:
	if not is_instance_valid(_bot_interval_edit):
		return true
	var raw := _bot_interval_edit.text.strip_edges()
	if not raw.is_valid_float() or raw.to_lower().contains("e"):
		if not _bot_interval_error.visible:
			_bot_interval_error.display("输入违规")
		return false
	_bot_interval_error.clear_error()
	Settings.set_bot_step_seconds(raw.to_float())
	_bot_interval_slider.set_value_no_signal(Settings.bot_step_seconds)
	_bot_interval_edit.text = "%.1f" % Settings.bot_step_seconds
	return true


func _make_bot_option() -> OptionButton:
	var opt := OptionButton.new()
	_style_single_option(opt)
	opt.item_selected.connect(func(i: int):
		_bot_count = int(opt.get_item_id(i))
		_refresh_single_setting_summary())
	_bot_dropdown = opt
	_sync_bot_option()
	return opt


func _make_difficulty_option() -> OptionButton:
	var opt := OptionButton.new()
	_style_single_option(opt)
	var names := ["简单", "普通", "困难"]
	var keys := ["easy", "normal", "hard"]
	for i in names.size():
		opt.add_item(names[i], i)
		if keys[i] == _difficulty:
			opt.selected = i
	opt.item_selected.connect(func(i: int):
		_difficulty = keys[i]
		_refresh_single_setting_summary())
	return opt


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
	_refresh_mode_boxes()


func _mode_hint_text() -> String:
	return String(MODES[_mode_index()].get("hint", ""))


func _mode_index() -> int:
	for i in MODES.size():
		if String(MODES[i].get("key", "")) == _mode:
			return i
	return 0


func _sync_bot_option() -> void:
	if _bot_dropdown == null:
		return
	var lo := _bot_min()
	_bot_count = clampi(_bot_count, lo, BOT_COUNT_MAX)
	_bot_dropdown.clear()
	for n in range(lo, BOT_COUNT_MAX + 1):
		_bot_dropdown.add_item("%d 个" % n, n)
	if _mode == "identity":
		_for_identity_seats()
	else:
		_bot_dropdown.select(_bot_count - lo)
	_bot_dropdown.disabled = bool(MODES[_mode_index()].get("fixed", false))
	_refresh_single_setting_summary()


func _bot_min() -> int:
	return int(MODES[_mode_index()].get("min_bots", 1))


# ---------------------------------------------------------------------------
# 设置 / 联机 / 提示
# ---------------------------------------------------------------------------

func _on_open_settings() -> void:
	_reset_home_hover()
	if is_instance_valid(_settings):
		_settings.show_tab(SettingsHub.TAB_APPEARANCE)
		return
	_settings = SettingsHub.popup(self)
	_settings.closed.connect(func(): _settings = null)


func _on_profile_changed() -> void:
	Net.player_name = Profile.player_name
	if _brand_name != null and is_instance_valid(_brand_name):
		_brand_name.text = Profile.player_name
	if _page_kind == "profile":
		_open_profile_page()


func _on_open_online() -> void:
	var scene := load(ONLINE_LOBBY_SCENE) as PackedScene
	if scene == null:
		_show_toast("无法加载联机大厅")
		return
	_pending_lobby_back_scroll = false
	_pending_lobby_back_snap = null
	_lobby = scene.instantiate()
	_lobby.tree_exited.connect(_on_lobby_closed)
	if _lobby.has_signal("home_requested"):
		_lobby.connect("home_requested", _on_online_lobby_home)
	get_tree().root.add_child.call_deferred(_lobby)
	hide()


## 联机大厅点「返回」时先把自己的画面交给主菜单，由主菜单用同一套手卷转场卷回「选择对战方式」。
func _on_online_lobby_back_with_snapshot(snapshot: Texture2D = null) -> bool:
	if _lobby == null or not is_instance_valid(_lobby) or _page_kind != "platform" or _mode_transition_active:
		return false
	_pending_lobby_back_scroll = true
	_pending_lobby_back_snap = snapshot
	return true


func _on_lobby_closed() -> void:
	_lobby = null
	show()
	if _pending_lobby_back_scroll:
		_pending_lobby_back_scroll = false
		var snap := _pending_lobby_back_snap
		_pending_lobby_back_snap = null
		_play_paper_scroll_transition(_open_platform_page, size * 0.5, Rect2(), snap, false)


## 联机大厅页头右上角的主页按钮：断开联机并回主大厅，不保留大厅快照。
func _on_online_lobby_home() -> void:
	if _lobby == null or not is_instance_valid(_lobby):
		return
	_pending_lobby_back_scroll = false
	_pending_lobby_back_snap = null
	_grand_mode = "paper"
	_close_page()
	if is_instance_valid(_lobby):
		_lobby.queue_free()


func _show_toast(msg: String) -> void:
	Sfx.play("error")
	var lbl := GameTheme.label(msg, GameTheme.FONT_SIZE_BODY, GameTheme.GOLD)
	lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	lbl.position = Vector2(size.x / 2.0 - 200, 24)
	lbl.size = Vector2(400, 30)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(lbl)
	var tw := create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.4)
	tw.tween_callback(lbl.queue_free)


# ---------------------------------------------------------------------------
# 键盘
# ---------------------------------------------------------------------------

func _unhandled_key_input(event: InputEvent) -> void:
	if _mode_transition_active:
		return
	if is_instance_valid(_start_screen):
		return
	if not event.is_pressed() or event.is_echo():
		return
	if is_instance_valid(_settings) or is_instance_valid(_draft):
		return
	if _page_layer != null and _page_layer.visible:
		if event.keycode == KEY_ESCAPE:
			Sfx.play("keypress")
			_on_page_back()
			accept_event()
		return
	if not visible:
		return
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			Sfx.play("keypress")
			_open_mode_select_page()
		KEY_1:
			Sfx.play("keypress")
			_open_codex_hub()
		KEY_2:
			Sfx.play("keypress")
			_open_history_page()
		KEY_3:
			Sfx.play("keypress")
			_open_profile_page()
		KEY_4:
			Sfx.play("keypress")
			_on_open_settings()


# ---------------------------------------------------------------------------
# 开发/自检快捷入口（与原 --demo/--shot 保持兼容）
# ---------------------------------------------------------------------------

func _str_arg(args: Array, key: String, fallback: String) -> String:
	for i in args.size():
		var a := String(args[i])
		if a == key and i + 1 < args.size():
			return String(args[i + 1])
		if a.begins_with(key + "="):
			return a.trim_prefix(key + "=")
	return fallback


func _int_arg(args: Array, key: String, fallback: int) -> int:
	var raw := _str_arg(args, key, "")
	return int(raw) if raw.is_valid_int() else fallback


func _maybe_auto_start() -> bool:
	var args: Array = OS.get_cmdline_user_args()
	if not args.has("--demo"):
		return false
	_select_mode(_str_arg(args, "--mode", _mode))
	_bot_count = _int_arg(args, "--bots", _bot_count)
	var diff := _str_arg(args, "--difficulty", _difficulty)
	_difficulty = diff if diff in ["easy", "normal", "hard"] else "normal"
	_sync_bot_option()
	var hero := _str_arg(args, "--hero", "")
	if hero == "" or HeroData.get_hero(hero).is_empty():
		var offers: Array = HeroData.deal_offers(1)
		var choices: Array = offers[0] if offers.size() > 0 else []
		hero = String(choices[0]) if not choices.is_empty() else ""
	_start_table(hero)
	return true


func _maybe_shot() -> void:
	var args: Array = OS.get_cmdline_user_args()
	if not args.has("--shot"):
		return
	var page := _str_arg(args, "--page", "")
	match page:
		"grand", "modes", "mode_select":
			_open_mode_select_page()
		"platform":
			_open_platform_page()
		"single":
			_open_platform_page()
			_open_single_page()
		"codex":
			_open_codex_hub()
		"heroes":
			_open_heroes_page(true)
			if args.has("--hero"):
				_select_codex_hero(_str_arg(args, "--hero", "刘备"))
		"card_types":
			_open_card_type_hub()
		"cards":
			if args.has("--kind"):
				_open_card_list_page(_str_arg(args, "--kind", "basic"))
			else:
				_open_card_type_hub()
		"events":
			_open_events_page(true)
		"history":
			_open_history_page()
		"profile":
			_open_profile_page()
		"roguelike_lobby":
			_open_roguelike_lobby_page()
			var rl_view := _str_arg(args, "--rl-lobby-view", "")
			if rl_view == "stash":
				var stash_cid := _str_arg(args, "--rl-class", "triangle")
				_open_roguelike_stash_page(stash_cid)
				if args.has("--rl-stash-pick") and is_instance_valid(_page):
					_rl_open_slot_picker(stash_cid, _str_arg(args, "--rl-stash-pick", "weapon"),
							_open_roguelike_stash_page.bind(stash_cid))
			elif rl_view == "skills":
				var sk_cid := _str_arg(args, "--rl-class", "triangle")
				_open_roguelike_skills_page(sk_cid)
				if args.has("--rl-slot"):
					_rl_select_skills_slot(int(_str_arg(args, "--rl-slot", "0")))
				if args.has("--rl-skill"):
					var sk_type := "passive" if args.has("--rl-passive") else "skill"
					_rl_select_skill(_str_arg(args, "--rl-skill", ""), sk_type)
				if args.has("--rl-edit"):
					_rl_toggle_skills_edit()
			elif rl_view == "break":
				_rl_break_cid = _str_arg(args, "--rl-break-class", "triangle")
				_rl_break_stat = _str_arg(args, "--rl-break-stat", "atk")
				_open_roguelike_break_page()
				if args.has("--rl-break-focus") and is_instance_valid(_page):
					_rl_pick_break_stat(_rl_break_stat)
			elif rl_view == "upgrade":
				_open_roguelike_upgrade_page(_str_arg(args, "--rl-class", ""))
				if args.has("--rl-upgrade-detail") and is_instance_valid(_page):
					var up_page := _page as Control
					var first_uid := _rl_upgrade_uid
					if first_uid != "":
						_rl_on_upgrade_item_pressed(first_uid)
					up_page = _page as Control
					if args.has("--rl-upgrade-train-tab"):
						var ttab := _str_arg(args, "--rl-upgrade-train-tab", "refine")
						if ttab == "refine":
							_rl_on_upgrade_train("refine")
						if args.has("--rl-upgrade-locks"):
							for part in _str_arg(args, "--rl-upgrade-locks", "").split(","):
								if part.strip_edges().is_valid_int():
									_rl_upgrade_locks.append(int(part.strip_edges()))
							_open_roguelike_upgrade_page(_rl_upgrade_cid, "detail")
						if args.has("--rl-upgrade-refine-preview"):
							_rl_on_upgrade_refine_preview()
					if args.has("--rl-upgrade-mode-replace"):
						_rl_on_upgrade_mode("replace")
				if args.has("--rl-upgrade-pick") and is_instance_valid(_page):
					_rl_open_slot_picker(_rl_upgrade_cid, _str_arg(args, "--rl-upgrade-pick", "weapon"),
							_open_roguelike_upgrade_page.bind(_rl_upgrade_cid))
			elif args.has("--rl-lobby-hover") and is_instance_valid(_page):
				var lobby_node := _page.find_child("RoguelikeLobby", true, false)
				if lobby_node != null:
					var hover_key := _str_arg(args, "--rl-lobby-hover", "stash")
					var hover_btn := lobby_node.find_child("RogueMenu_" + hover_key, true, false)
					if hover_btn is Button:
						lobby_node.call("_on_hover_in", hover_btn, hover_key)
		"roguelike":
			_open_roguelike_page()
			if args.has("--rl-class") and is_instance_valid(_page):
				var play_node := _page.find_child("RoguelikePlay", true, false)
				if play_node != null:
					if not args.has("--rl-select"):
						play_node.call("debug_start", _str_arg(args, "--rl-class", "triangle"),
							not args.has("--rl-empty"), args.has("--rl-reward"))
						if args.has("--rl-items"):
							play_node.call("debug_demo_items")
						if args.has("--rl-chooser"):
							play_node.call("debug_open_chooser", 2)
						if args.has("--rl-bag"):
							play_node.call("debug_open_bag")
						if args.has("--rl-refine"):
							play_node.call("debug_open_refine")
						if args.has("--rl-warehouse"):
							play_node.call("debug_open_warehouse")
						if args.has("--rl-warehouse-demo"):
							play_node.call("debug_seed_warehouse")
						if args.has("--rl-leave"):
							play_node.call("debug_to_leave")
						if args.has("--rl-relic"):
							play_node.call("debug_to_relic")
						if args.has("--rl-plan"):
							play_node.call("debug_open_plan", _str_arg(args, "--rl-class", "triangle"))
						if args.has("--rl-shards"):
							play_node.call("debug_seed_shards", int(_str_arg(args, "--rl-shards", "60")))
	if args.has("--detail"):
		_open_hero_detail(_str_arg(args, "--detail", "刘备"))
		if args.has("--tilt") and is_instance_valid(_detail_overlay) and _detail_overlay.get("_card") != null:
			var parts := _str_arg(args, "--tilt", "0,0").split(",")
			var ty := float(parts[0]) if parts.size() > 0 and parts[0].is_valid_float() else 0.0
			var tp := float(parts[1]) if parts.size() > 1 and parts[1].is_valid_float() else 0.0
			(_detail_overlay.get("_card") as HoloCard).set_forced_pose(ty, tp)
	if args.has("--avatar-picker"):
		_open_avatar_picker()
	if args.has("--draft"):
		_show_hero_draft()
		if args.has("--detail"):
			if is_instance_valid(_draft):
				_draft.call("_open_detail", _str_arg(args, "--detail", "刘备"))
		if args.has("--draft-random") and is_instance_valid(_draft):
			_draft.call("_on_random")
			var rw := float(_str_arg(args, "--random-wait", "1.2"))
			if rw > 0.0:
				await get_tree().create_timer(rw).timeout
		if args.has("--draft-hover") and is_instance_valid(_draft):
			await get_tree().process_frame
			await get_tree().process_frame
			var draft_list := _draft.get("_list") as Control
			if draft_list != null and draft_list.get_child_count() > 0:
				var first_btn := draft_list.get_child(0) as BaseButton
				if first_btn != null:
					first_btn.mouse_entered.emit()
					await get_tree().create_timer(0.4).timeout
	if args.has("--settings"):
		_on_open_settings()
		if args.has("--tab") and is_instance_valid(_settings):
			_settings.show_tab(_int_arg(args, "--tab", 0))
	if args.has("--lobby"):
		if args.has("--lobby-back-scroll"):
			_open_platform_page()
		_on_open_online()
		await get_tree().create_timer(0.8).timeout
		if args.has("--lobby-demo") and _lobby != null and is_instance_valid(_lobby):
			_lobby.call("_debug_apply_demo_state", args.has("--lobby-demo-host"))
			await get_tree().create_timer(0.25).timeout
	if args.has("--hover"):
		await get_tree().process_frame
		await get_tree().process_frame
		var hk := _str_arg(args, "--hover", "history")
		if _menu_buttons.has(hk) and is_instance_valid(_menu_buttons[hk]):
			_on_menu_hover_in(_menu_buttons[hk] as Button, hk)
	if args.has("--card-hover") and _page_kind == "codex" and is_instance_valid(_page):
		await get_tree().process_frame
		await get_tree().process_frame
		var hub_node := _page.find_child("CodexHub", true, false)
		if hub_node != null:
			hub_node.call("force_hover", _int_arg(args, "--card-hover", 1))
			await get_tree().create_timer(0.5).timeout
	if args.has("--codex-intro") and (_page_kind == "codex" or _page_kind == "card_types") and is_instance_valid(_page):
		await get_tree().process_frame
		await get_tree().process_frame
		var intro_hub := _page.find_child("CodexHub", true, false)
		if intro_hub == null:
			intro_hub = _page.find_child("CardTypeHub", true, false)
		if intro_hub != null:
			var raw_intro_t := _str_arg(args, "--codex-intro", "0.22")
			intro_hub.call("debug_hold_intro", float(raw_intro_t) if raw_intro_t.is_valid_float() else 0.22)
	if args.has("--ripple"):
		await get_tree().process_frame
		await get_tree().process_frame
		var rtarget := _str_arg(args, "--ripple", "grand_2")
		if rtarget != "paper" and rtarget != "grand_2":
			rtarget = "grand_2"
		var raw_at := _str_arg(args, "--ripple-at", "0.45")
		_debug_ripple_freeze = clampf(float(raw_at) if raw_at.is_valid_float() else 0.45, 0.0, 1.0)
		var already_there := (rtarget == "paper" and _page_kind == "") or (rtarget == "grand_2" and _page_kind == "roguelike_lobby")
		if already_there:
			_debug_ripple_freeze = -1.0
		else:
			await _transition_to_mode(rtarget, size * Vector2(0.55, 0.5))
	if args.has("--lobby-back-scroll") and args.has("--lobby") and _lobby != null and is_instance_valid(_lobby):
		await get_tree().process_frame
		var raw_lobby_back := _str_arg(args, "--scroll-at", "0.45")
		_debug_paper_scroll_freeze = clampf(
				float(raw_lobby_back) if raw_lobby_back.is_valid_float() else 0.45, 0.0, 1.0)
		_lobby.call("_on_back_to_menu")
	elif args.has("--paper-scroll-back") and _page_kind in ["mode_select", "platform", "single"]:
		await get_tree().process_frame
		await get_tree().process_frame
		var raw_scroll_back := _str_arg(args, "--scroll-at", "0.45")
		_debug_paper_scroll_freeze = clampf(
				float(raw_scroll_back) if raw_scroll_back.is_valid_float() else 0.45, 0.0, 1.0)
		_on_page_back()
	if args.has("--paper-scroll") and _page_kind == "mode_select":
		await get_tree().process_frame
		await get_tree().process_frame
		var raw_scroll := _str_arg(args, "--scroll-at", "0.45")
		_debug_paper_scroll_freeze = clampf(
				float(raw_scroll) if raw_scroll.is_valid_float() else 0.45, 0.0, 1.0)
		_open_platform_from_modes()
	if args.has("--card-flip") and _page_kind == "platform":
		await get_tree().process_frame
		await get_tree().process_frame
		var flip_kind := _str_arg(args, "--card-flip", "solo")
		var raw_flip := _str_arg(args, "--flip-at", "0.45")
		_debug_card_flip_freeze = clampf(
				float(raw_flip) if raw_flip.is_valid_float() else 0.45, 0.0, 1.0)
		if flip_kind == "online":
			_open_online_from_platform()
		else:
			_open_single_from_platform()
	if args.has("--codex-exit") and (_page_kind == "codex" or _page_kind == "card_types"):
		await get_tree().create_timer(0.9).timeout
		_on_page_back()
		await get_tree().create_timer(0.17).timeout
		var img_exit := get_viewport().get_texture().get_image()
		img_exit.save_png("user://codex_exit_shot.png")
		print("退场截图已存 ", OS.get_user_data_dir(), "/codex_exit_shot.png")
		get_tree().quit()
		return
	await get_tree().create_timer(1.2).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://menu_shot.png")
	print("截图已存 ", OS.get_user_data_dir(), "/menu_shot.png")
	get_tree().quit()


func _for_identity_seats() -> void:
	_bot_dropdown.clear()
	for number in [4,7]:
		_bot_dropdown.add_item("%d 个" % number,number)
	if _bot_count != 7:
		_bot_count = 4
	_bot_dropdown.select(int(_bot_count == 7))
