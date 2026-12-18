extends Control

## 主界面（大厅）：参考《极之零境》的左侧菜单 + 右侧立绘风格，分页独立绘制。
## 页面层级：大厅 → 大模式 → 单机/联机 → 单机小模式（或联机大厅）。
## 其余入口：角色图鉴 / 事件（留空）/ 山鸡往事（留空）/ 个人档案（单机战绩）/ 立绘欣赏。
## 背景用一张图（Backdrop），不再分白天/夜晚，也没有左下角切换按钮。

const GAME_TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const ONLINE_LOBBY_SCENE := "res://scenes/ui/online_lobby.tscn"

const MENU_BG_NODE := "MenuBg"
const MENU_BG_DIM := Color(0.020, 0.038, 0.060, 0.62)

## 左侧栏宽度 = 屏幕宽度 × 黄金分割的一半（0.618 / 2 ≈ 0.309）。
## 左菜单列和立绘左缘都读这一个数。
const LEFT_FRAC := 0.30901699437494745
## 大厅主页换人时全息卡左右滚动的时长（秒）。
const HOME_SLIDE_SEC := 0.45

## 单人小模式表（规则与引擎一致；key 与服务器/桌面共用）。
const MODES := [
		{"key": "identity", "label": "身份局", "sub": "5 人身份局", "bots": 4, "min_bots": 4, "fixed": false,
				"hint": "主公 +1 体力上限，并由主公先动手，身份选完即公开。身份局最少 4 个人才有身份可分，人机锁死在 4 个以上。"},
		{"key": "team_open", "label": "2V2 明牌", "sub": "四人 · 身份全开", "bots": 3, "min_bots": 3, "fixed": true,
				"hint": "四家身份全部翻开，每队一名主公、主公 +1 体力上限。出牌顺序固定：一方主公 → 另一方主公 → 一方忠臣 → 另一方忠臣。任一方主公阵亡，对局立刻结束。"},
		{"key": "team_hidden", "label": "2V2 谜底", "sub": "四人 · 身份暗置", "bots": 3, "min_bots": 3, "fixed": true,
				"hint": "身份只对自己和队友翻开，对面两位谁是主公全靠自己读；主公没有体力加成，从血珠上看不出来。出牌顺序随机。任一方主公阵亡，对局立刻结束。"},
		{"key": "brawl", "label": "大乱斗", "sub": "无身份 · 各打各的", "bots": 2, "fixed": false,
				"hint": "没有身份，各打各的，最后活下来的那个人获胜。出牌顺序随机。"},
]

## 三个大模式：第一个就是现在的三国杀规则框架，另外两个先占位。
const GRAND_MODES := [
		{"key": "paper", "title": "纸上谈兵", "en": "GRAND · 01", "desc": "身份局 · 2V2 · 大乱斗，三国杀规则框架下的全部玩法。", "enabled": true},
		{"key": "grand_2", "title": "筹备中", "en": "GRAND · 02", "desc": "第二个大模式，以后开放。", "enabled": false},
		{"key": "grand_3", "title": "筹备中", "en": "GRAND · 03", "desc": "第三大模式，以后开放。", "enabled": false},
]

const BOT_COUNT_MAX := 8

const MODE_ALIASES := {"2v2": "team_open", "2": "team_open", "team": "team_open",
		"team_open": "team_open", "open": "team_open", "明牌": "team_open",
		"team_hidden": "team_hidden", "hidden": "team_hidden", "谜底": "team_hidden",
		"身份": "identity", "身份局": "identity", "identity": "identity",
		"乱斗": "brawl", "大乱斗": "brawl", "brawl": "brawl"}

const HERO_ORDER := {"神": 0, "星": 1, "友": 2, "蜀": 3, "魏": 4, "吴": 5}

## 参考界面的配色
const TEXT := Color("#e9eef5")
const TEXT_DIM := Color("#8a99a9")
const LINE := Color(0.62, 0.74, 0.84, 0.22)
const PANEL_BG := Color(0.052, 0.094, 0.135, 0.86)
const PANEL_HOVER := Color(0.085, 0.145, 0.200, 0.94)
const GOLD := Color("#f0c040")
const ORANGE := Color("#e07b2f")
const CYAN := Color("#8fd3e8")

var _player_name := "玩家"
var _bot_count := 4
var _difficulty := "normal"
var _mode := "identity"
var _grand_mode := "paper"

var _bot_dropdown: OptionButton
var _lobby: Node
var _draft: HeroDraft
var _settings: SettingsHub
var _enter_btn: Button
var _top_buttons: HBoxContainer

var _home: Control
var _home_stage: Control
var _home_art: HoloCard
var _page_layer: Control
var _page: Control
var _page_kind := ""
var _page_back := Callable()
var _mode_boxes: Dictionary = {}
var _single_mode_title: Label
var _single_mode_desc: Label
var _codex_buttons: Dictionary = {}
var _codex_detail: VBoxContainer
var _profile_box: VBoxContainer

var _gallery: Array = []
var _art_gallery: Array = []
var _art_index := 0
var _home_voice_hero: Label
var _home_voice_line: Label
var _art_page_stage: Control
var _art_page_art: HoloCard
var _art_page_voice_hero: Label


func _ready() -> void:
	name = "MainMenu"
	theme = GameTheme.tooltip_theme()
	get_window().title = GameTheme.WINDOW_TITLE
	_player_name = Profile.player_name
	_gallery = _sorted_heroes()
	if _gallery.is_empty():
		_gallery = [""]
	## 客厅右侧立绘只轮换已实装的角色（未完成的先留在图鉴里）。
	var art_names: Array = HeroData.selectable_names()
	_art_gallery = _sorted_names(art_names)
	if _art_gallery.is_empty():
		_art_gallery = _gallery.duplicate()
	_build_background()
	_build_home()
	_top_buttons = _build_top_buttons()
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
	if not _maybe_auto_start():
		_maybe_shot()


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
	Backdrop.build(self, MENU_BG_NODE, MENU_BG_DIM)


# ---------------------------------------------------------------------------
# 大厅主页
# ---------------------------------------------------------------------------

func _build_home() -> void:
	_home = Control.new()
	_home.name = "Home"
	_home.set_anchors_preset(Control.PRESET_FULL_RECT)
	_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_home)

	## 右侧全息 3D 卡（与立绘欣赏同款）；换人时新旧两张卡左右滚动切换。
	_home_stage = Control.new()
	_home_stage.name = "HomeStage"
	_home_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_home_stage.anchor_left = LEFT_FRAC
	_home_stage.offset_left = 16.0
	_home_stage.offset_top = 40.0
	_home_stage.offset_right = -24.0
	_home_stage.offset_bottom = -44.0
	_home_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home_stage.clip_contents = true
	_home.add_child(_home_stage)
	_home_stage.resized.connect(_sync_home_cards)
	_home_art = HoloCard.new()
	_home_art.name = "HomeArt"
	_home_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home_stage.add_child(_home_art)
	_sync_home_cards()
	_home_art.set_hero(String(_art_gallery[_art_index]))

	## 左列：标题 → 破局者 → 菜单 → 底部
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

	## 标题：既有 logo 图标 + 「山鸡杀」
	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation", 14)
	col.add_child(brand)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(48, 48)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon_tex := load("res://assets/icon.svg") as Texture2D
	if icon_tex != null:
		icon.texture = icon_tex
	brand.add_child(icon)
	var brand_col := VBoxContainer.new()
	brand_col.alignment = BoxContainer.ALIGNMENT_CENTER
	brand_col.add_theme_constant_override("separation", 0)
	brand.add_child(brand_col)
	var title := Label.new()
	title.text = "山鸡杀"
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", Color("#f2f5f9"))
	brand_col.add_child(title)
	## 副标题：破局者 + ID（原先单独一行，现在收在「山鸡杀」下面）
	var title_en := Label.new()
	title_en.name = "BrandSubtitle"
	title_en.text = "破局者  ·  ID. 0001"
	title_en.add_theme_font_size_override("font_size", 11)
	title_en.add_theme_color_override("font_color", TEXT_DIM)
	brand_col.add_child(title_en)

	col.add_child(_hline(18.0, 20.0))

	## 菜单：角色图鉴 / 事件 / 山鸡往事 / 个人档案
	col.add_child(_menu_row("codex", "角色图鉴", "PERSONNEL", func(): _open_heroes_page(), "MenuCodex"))
	col.add_child(_menu_row("events", "事件", "FIELD GUIDE", func(): _open_events_page(), "MenuEvents"))
	col.add_child(_menu_row("history", "山鸡往事", "CHRONICLE", func(): _open_history_page(), "MenuHistory"))
	col.add_child(_menu_row("profile", "个人档案", "PROFILE", func(): _open_profile_page(), "MenuProfile"))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)

	## 左下角：角色名 + 左右切换 + 台词（台词还没做，先写「滚木」）
	var voice_row := HBoxContainer.new()
	voice_row.name = "VoiceRow"
	voice_row.add_theme_constant_override("separation", 10)
	col.add_child(voice_row)
	var note := Label.new()
	note.text = "♪"
	note.add_theme_font_size_override("font_size", 18)
	note.add_theme_color_override("font_color", CYAN)
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	voice_row.add_child(note)
	var hero_lbl := Label.new()
	hero_lbl.name = "VoiceHero"
	hero_lbl.text = String(_art_gallery[_art_index])
	hero_lbl.add_theme_font_size_override("font_size", 18)
	hero_lbl.add_theme_color_override("font_color", TEXT)
	hero_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_home_voice_hero = hero_lbl
	voice_row.add_child(hero_lbl)
	var row_grow := Control.new()
	row_grow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	voice_row.add_child(row_grow)
	voice_row.add_child(_art_step_button("‹", -1, "ArtPrevButton", "上一位角色"))
	voice_row.add_child(_art_step_button("›", 1, "ArtNextButton", "下一位角色"))

	var line_row := HBoxContainer.new()
	line_row.name = "VoiceLineRow"
	line_row.add_theme_constant_override("separation", 8)
	col.add_child(line_row)
	var q_icon := Label.new()
	q_icon.text = "❯"
	q_icon.add_theme_font_size_override("font_size", 12)
	q_icon.add_theme_color_override("font_color", ORANGE)
	q_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line_row.add_child(q_icon)
	var quote := Label.new()
	quote.name = "VoiceLine"
	quote.text = "滚木"
	quote.add_theme_font_size_override("font_size", 14)
	quote.add_theme_color_override("font_color", Color(0.86, 0.90, 0.96, 0.92))
	quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quote.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_home_voice_line = quote
	line_row.add_child(quote)

	col.add_child(_spacer(12))

	var hint := Label.new()
	hint.text = "ENTER 进入对战  ·  1 图鉴  2 事件  3 往事  4 档案  ·  H 立绘欣赏"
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


func _step_art(delta: int) -> void:
	_art_index = wrapi(_art_index + delta, 0, _art_gallery.size())
	_refresh_art_view(delta)


## 左下角左右切换按钮：text 是箭头，delta=-1 上一位 / +1 下一位。
func _art_step_button(text: String, delta: int, node_name: String, tip: String) -> Button:
	var btn := _ghost_button(text, func(): _step_art(delta), 16)
	btn.name = node_name
	btn.custom_minimum_size = Vector2(34, 30)
	btn.tooltip_text = tip
	return btn


## 让 HomeStage 里的全息卡铺满舞台；舞台尺寸变化时同步。
func _sync_home_cards() -> void:
	if _home_stage == null or not is_instance_valid(_home_stage):
		return
	for child in _home_stage.get_children():
		if child is HoloCard:
			(child as HoloCard).size = _home_stage.size


## 让立绘欣赏页舞台里的全息卡铺满舞台；舞台尺寸变化时同步。
func _sync_art_page_cards() -> void:
	if _art_page_stage == null or not is_instance_valid(_art_page_stage):
		return
	for child in _art_page_stage.get_children():
		if child is HoloCard:
			(child as HoloCard).size = _art_page_stage.size


## 收尾（或中断）舞台上的滚动：杀掉 tween，清掉其余卡，把当前卡归位并改名。
## 舞台 meta 里没有当前卡时（第一次切换）用 fallback 指向的卡，不能把它一起清掉。
func _settle_stage_slide(stage: Control, base_name: String, kill_tween: bool, fallback: HoloCard = null) -> HoloCard:
	if stage == null or not is_instance_valid(stage):
		return null
	if stage.has_meta("slide_tween"):
		var tw = stage.get_meta("slide_tween")
		if kill_tween and tw is Tween and (tw as Tween).is_valid():
			(tw as Tween).kill()
		stage.remove_meta("slide_tween")
	var live: HoloCard = null
	if stage.has_meta("slide_card"):
		var m = stage.get_meta("slide_card")
		if m != null and is_instance_valid(m):
			live = m as HoloCard
	if live == null and fallback != null and is_instance_valid(fallback):
		live = fallback
	for child in stage.get_children():
		if child is HoloCard and child != live:
			child.queue_free()
	if live != null:
		live.position = Vector2.ZERO
		live.name = base_name
		stage.set_meta("slide_card", live)
	return live


## 通用：在裁剪舞台里把当前卡向 dir 的反方向滚出，新角色卡从 dir 一侧滚入（dir=+1 下一位，从右侧进）。
## 返回新卡；舞台用 meta 记录滚动中的 tween 与当前卡，结束后旧卡释放、新卡归位并改名 base_name。
func _slide_stage_card(stage: Control, current: HoloCard, hero: String, dir: int, base_name: String) -> HoloCard:
	if stage == null or not is_instance_valid(stage):
		return current
	var live := _settle_stage_slide(stage, base_name, true, current)
	if live == null or not is_instance_valid(live):
		return current
	var step := float(dir)
	if step == 0.0:
		step = 1.0
	var w := maxf(stage.size.x, 1.0)
	var incoming := HoloCard.new()
	incoming.name = base_name + "Next"
	incoming.mouse_filter = Control.MOUSE_FILTER_IGNORE
	incoming.size = stage.size
	incoming.position = Vector2(step * w, 0.0)
	stage.add_child(incoming)
	incoming.set_hero(hero)
	live.position = Vector2.ZERO
	live.name = base_name + "Out"
	stage.set_meta("slide_card", incoming)

	var tw := stage.create_tween()
	tw.set_parallel(true)
	tw.set_trans(Tween.TRANS_CUBIC)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(live, "position:x", -step * w, HOME_SLIDE_SEC)
	tw.tween_property(incoming, "position:x", 0.0, HOME_SLIDE_SEC)
	tw.chain().tween_callback(func(): _settle_stage_slide(stage, base_name, false))
	stage.set_meta("slide_tween", tw)
	return incoming


func _refresh_art_view(dir: int = 0) -> void:
	var hero := String(_art_gallery[_art_index])
	if _home_art != null and is_instance_valid(_home_art):
		if dir != 0 and _home_stage != null and is_instance_valid(_home_stage):
			_home_art = _slide_stage_card(_home_stage, _home_art, hero, dir, "HomeArt")
		else:
			_home_art.set_hero(hero)
	if _home_voice_hero != null and is_instance_valid(_home_voice_hero):
		_home_voice_hero.text = hero
	if _art_page_art != null and is_instance_valid(_art_page_art):
		if dir != 0 and _art_page_stage != null and is_instance_valid(_art_page_stage):
			_art_page_art = _slide_stage_card(_art_page_stage, _art_page_art, hero, dir, "ArtHoloCard")
		else:
			_art_page_art.set_hero(hero)
	if _art_page_voice_hero != null and is_instance_valid(_art_page_voice_hero):
		_art_page_voice_hero.text = hero


func _build_top_buttons() -> HBoxContainer:
	## 右上角：立绘欣赏 + 设置（设置里还有外观/声音、牌义一览两页签）。
	var box := HBoxContainer.new()
	box.name = "TopButtons"
	box.add_theme_constant_override("separation", 10)
	box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	box.offset_left = -320.0
	box.offset_top = 20.0
	box.offset_right = -28.0
	box.offset_bottom = 58.0
	add_child(box)

	var art_btn := _ghost_button("立绘欣赏", func(): _open_art_page())
	art_btn.name = "ArtButton"
	art_btn.tooltip_text = "全屏看当前角色的立绘"
	art_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(art_btn)

	var set_btn := _ghost_button("设置", func(): _on_open_settings())
	set_btn.name = "MenuSettingsButton"
	set_btn.tooltip_text = "外观与声音、牌意一览"
	set_btn.custom_minimum_size = Vector2(92, 38)
	box.add_child(set_btn)
	return box


func _build_enter_button() -> void:
	_enter_btn = Button.new()
	_enter_btn.name = "EnterBattleButton"
	_enter_btn.text = "进入对战  ▶"
	_enter_btn.add_theme_font_size_override("font_size", 20)
	_enter_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_enter_btn.offset_left = -300.0
	_enter_btn.offset_top = -92.0
	_enter_btn.offset_right = -36.0
	_enter_btn.offset_bottom = -34.0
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
		_open_grand_page())
	add_child(_enter_btn)


func _menu_row(kind: String, title: String, en: String, on_press: Callable, node_name: String) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0, 88)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var empty := StyleBoxEmpty.new()
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1, 1, 1, 0.045)
	hover.content_margin_left = 0
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = Color(1, 1, 1, 0.09)
	btn.add_theme_stylebox_override("normal", empty)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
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
	text_col.add_child(t)
	var e := Label.new()
	e.text = en
	e.add_theme_font_size_override("font_size", 11)
	e.add_theme_color_override("font_color", TEXT_DIM)
	text_col.add_child(e)

	var arrow := Label.new()
	arrow.text = "›"
	arrow.add_theme_font_size_override("font_size", 24)
	arrow.add_theme_color_override("font_color", Color(0.8, 0.86, 0.92, 0.7))
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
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

func _make_page(kind: String, title: String, en: String, back_label: String,
		on_back: Callable) -> VBoxContainer:
	_clear_page()
	_page_kind = kind
	_page_back = on_back
	_home.visible = false
	_top_buttons.visible = false
	_enter_btn.visible = false
	_page_layer.visible = true

	_page = Control.new()
	_page.name = "Page_" + kind
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page_layer.add_child(_page)

	var overlay := ColorRect.new()
	overlay.color = Color(0.018, 0.032, 0.050, 0.90)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(overlay)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 44)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_right", 44)
	margin.add_theme_constant_override("margin_bottom", 26)
	_page.add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	root.add_child(header)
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
	header.add_child(title_lbl)
	var en_lbl := Label.new()
	en_lbl.text = en
	en_lbl.add_theme_font_size_override("font_size", 11)
	en_lbl.add_theme_color_override("font_color", TEXT_DIM)
	en_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(en_lbl)

	var line := ColorRect.new()
	line.color = LINE
	line.custom_minimum_size = Vector2(0, 1)
	root.add_child(line)

	var body := VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)
	return body


func _clear_page() -> void:
	_mode_boxes.clear()
	_single_mode_title = null
	_single_mode_desc = null
	_codex_buttons.clear()
	_codex_detail = null
	_profile_box = null
	_bot_dropdown = null
	_art_page_stage = null
	_art_page_art = null
	_art_page_voice_hero = null
	_page_kind = ""
	_page_back = Callable()
	_page = null
	if _page_layer != null:
		for child in _page_layer.get_children():
			child.queue_free()
		_page_layer.visible = false
	if _home != null:
		_home.visible = true
	if _top_buttons != null:
		_top_buttons.visible = true
	if _enter_btn != null:
		_enter_btn.visible = true


func _close_page() -> void:
	_clear_page()


func _on_page_back() -> void:
	if _page_kind == "":
		return
	if _page_back.is_valid():
		_page_back.call()


# ---------------------------------------------------------------------------
# 页面：大模式 → 单机/联机 → 单机小模式
# ---------------------------------------------------------------------------

func _open_grand_page() -> void:
	var body := _make_page("grand", "大模式", "GRAND MODES", "大厅", _close_page)
	var intro := Label.new()
	intro.text = "先挑一个大模式；每个大模式里再挑单机还是联机。"
	intro.add_theme_font_size_override("font_size", 14)
	intro.add_theme_color_override("font_color", TEXT_DIM)
	body.add_child(intro)
	for i in GRAND_MODES.size():
		var m: Dictionary = GRAND_MODES[i]
		body.add_child(_battle_card(
				String(m.get("title", "")), String(m.get("en", "")),
				String(m.get("desc", "")),
				"可用" if bool(m.get("enabled", false)) else "筹备中",
				"grand", bool(m.get("enabled", false)),
				func(): _open_platform_page()))


func _open_platform_page() -> void:
	var body := _make_page("platform", "选择对战方式", "BATTLE MODE", "大模式", _open_grand_page)
	var intro := Label.new()
	intro.text = "纸上谈兵 · 选单机还是联机。"
	intro.add_theme_font_size_override("font_size", 14)
	intro.add_theme_color_override("font_color", TEXT_DIM)
	body.add_child(intro)
	body.add_child(_battle_card(
			"单机对战", "SOLO", "和机器人打一局：身份局、2V2 明牌/谜底、大乱斗，开局自由选将。",
			"进入", "solo", true,
			func(): _open_single_page()))
	body.add_child(_battle_card(
			"联机对战", "ONLINE", "连上服务器，创建或加入房间，和真人一起打。",
			"进入", "online", true,
			func(): _on_open_online()))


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
	var body := _make_page("single", "单机对战", "SOLO · SETUP", "选择对战方式", _open_platform_page)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 26)
	body.add_child(row)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	row.add_child(left)
	left.add_child(_section_title("小模式"))
	for m in MODES:
		var key := String(m.get("key", ""))
		var btn := Button.new()
		btn.text = ""
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 66)
		btn.tooltip_text = String(m.get("hint", ""))
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_stylebox_override("normal", _panel_box(false))
		btn.add_theme_stylebox_override("hover", _panel_box(false, true))
		btn.add_theme_stylebox_override("pressed", _panel_box(true))
		GameTheme.attach_click_fx(btn)
		btn.pressed.connect(func():
			Sfx.play("keypress")
			_select_mode(key))
		var h := HBoxContainer.new()
		h.set_anchors_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 18.0
		h.offset_right = 18.0
		h.add_theme_constant_override("separation", 14)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(h)
		var tc := VBoxContainer.new()
		tc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tc.alignment = BoxContainer.ALIGNMENT_CENTER
		tc.add_theme_constant_override("separation", 0)
		tc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(tc)
		var t := Label.new()
		t.text = String(m.get("label", ""))
		t.add_theme_font_size_override("font_size", 19)
		t.add_theme_color_override("font_color", TEXT)
		tc.add_child(t)
		var s := Label.new()
		s.text = String(m.get("sub", ""))
		s.add_theme_font_size_override("font_size", 12)
		s.add_theme_color_override("font_color", TEXT_DIM)
		tc.add_child(s)
		var mark := Label.new()
		mark.text = "›"
		mark.add_theme_font_size_override("font_size", 22)
		mark.add_theme_color_override("font_color", GOLD)
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(mark)
		left.add_child(btn)
		_mode_boxes[key] = btn

	left.add_child(_spacer(2))
	left.add_child(_section_title("设置"))
	left.add_child(_field("昵称", _make_name_input()))
	left.add_child(_field("机器人数量", _make_bot_option()))
	left.add_child(_field("人机难度", _make_difficulty_option()))
	var hero_note := Label.new()
	hero_note.text = "选将：自由选将，全部武将里挑一张。"
	hero_note.add_theme_font_size_override("font_size", 13)
	hero_note.add_theme_color_override("font_color", TEXT_DIM)
	left.add_child(_field("选将", hero_note))
	left.add_child(_spacer(2))
	var start := GameTheme.make_button("开始对战", GameTheme.ACCENT, 17)
	start.name = "StartSingleButton"
	start.custom_minimum_size = Vector2(0, 48)
	start.pressed.connect(_on_start_single_player)
	left.add_child(start)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(330, 0)
	right.add_theme_constant_override("separation", 10)
	row.add_child(right)
	right.add_child(_section_title("当前玩法"))
	_single_mode_title = Label.new()
	_single_mode_title.add_theme_font_size_override("font_size", 24)
	_single_mode_title.add_theme_color_override("font_color", GOLD)
	right.add_child(_single_mode_title)
	_single_mode_desc = Label.new()
	_single_mode_desc.add_theme_font_size_override("font_size", 14)
	_single_mode_desc.add_theme_color_override("font_color", TEXT)
	_single_mode_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_single_mode_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_single_mode_desc)

	_refresh_mode_boxes()
	_sync_bot_option()


func _refresh_mode_boxes() -> void:
	for key in _mode_boxes.keys():
		var btn: Button = _mode_boxes[key]
		if btn == null:
			continue
		btn.add_theme_stylebox_override("normal", _panel_box(key == _mode))
		btn.add_theme_stylebox_override("hover", _panel_box(key == _mode, true))
		btn.add_theme_stylebox_override("pressed", _panel_box(true))
	if _single_mode_title != null:
		_single_mode_title.text = _mode_label()
	if _single_mode_desc != null:
		_single_mode_desc.text = _mode_hint_text()


func _open_heroes_page() -> void:
	var body := _make_page("heroes", "角色图鉴", "PERSONNEL", "大厅", _close_page)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 24)
	body.add_child(row)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(370, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	for hero in _gallery:
		var btn := Button.new()
		btn.text = ""
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = Vector2(0, 58)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_stylebox_override("normal", _panel_box(false))
		btn.add_theme_stylebox_override("hover", _panel_box(false, true))
		btn.add_theme_stylebox_override("pressed", _panel_box(true))
		GameTheme.attach_click_fx(btn)
		btn.pressed.connect(func():
			Sfx.play("keypress")
			_select_codex_hero(String(hero)))
		var h := HBoxContainer.new()
		h.set_anchors_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 14.0
		## 列表滚动条会盖住右沿 12px，信息列多留一点，别让「体力 3」被切掉。
		h.offset_right = 28.0
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(h)
		var data := HeroData.get_hero(String(hero))
		var nm := Label.new()
		## 名字和势力/体力并到一行写，列宽不够时自动省略，不会再被滚动条切掉。
		var hp_txt := _hp_text(data)
		var done_txt := "" if HeroData.is_implemented(String(hero)) else " · 未完成"
		nm.text = "%s   %s · 体力 %s%s" % [String(hero),
				str(data.get("kingdom", "")), hp_txt, done_txt]
		nm.add_theme_font_size_override("font_size", 16)
		nm.add_theme_color_override("font_color", TEXT)
		nm.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nm.clip_text = true
		h.add_child(nm)
		list.add_child(btn)
		_codex_buttons[String(hero)] = btn

	var detail_scroll := ScrollContainer.new()
	detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(detail_scroll)
	_codex_detail = VBoxContainer.new()
	_codex_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_codex_detail.add_theme_constant_override("separation", 14)
	detail_scroll.add_child(_codex_detail)
	if not _gallery.is_empty():
		_select_codex_hero(String(_gallery[0]))


func _select_codex_hero(hero: String) -> void:
	for key in _codex_buttons.keys():
		var b: Button = _codex_buttons[key]
		if b != null:
			b.add_theme_stylebox_override("normal", _panel_box(key == hero))
			b.add_theme_stylebox_override("hover", _panel_box(key == hero, true))
			b.add_theme_stylebox_override("pressed", _panel_box(true))
	if _codex_detail == null:
		return
	for c in _codex_detail.get_children():
		c.queue_free()
	var data := HeroData.get_hero(hero)
	if data.is_empty():
		return
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 20)
	_codex_detail.add_child(head)
	var portrait := TextureRect.new()
	portrait.custom_minimum_size = Vector2(190, 254)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var skins: Array = data.get("skins", [])
	if not skins.is_empty():
		portrait.texture = load(String(skins[0].get("texture", ""))) as Texture2D
	head.add_child(portrait)
	var head_col := VBoxContainer.new()
	head_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_col.add_theme_constant_override("separation", 4)
	head.add_child(head_col)
	var nm := Label.new()
	nm.text = hero
	nm.add_theme_font_size_override("font_size", 30)
	nm.add_theme_color_override("font_color", GOLD)
	head_col.add_child(nm)
	var meta := Label.new()
	meta.text = "%s · 体力 %s%s" % [str(data.get("kingdom", "")), _hp_text(data),
			"" if HeroData.is_implemented(hero) else " · 未完成（暂不可上场）"]
	meta.add_theme_font_size_override("font_size", 15)
	meta.add_theme_color_override("font_color", TEXT_DIM)
	head_col.add_child(meta)
	var quote := Label.new()
	quote.text = str(data.get("title", ""))
	quote.add_theme_font_size_override("font_size", 14)
	quote.add_theme_color_override("font_color", Color(0.75, 0.82, 0.88, 0.8))
	quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head_col.add_child(quote)

	var skills: Array = data.get("skills", [])
	for sk in skills:
		var skill_row := VBoxContainer.new()
		skill_row.add_theme_constant_override("separation", 2)
		_codex_detail.add_child(skill_row)
		var sk_name := Label.new()
		var kind_txt := "被动" if bool(sk.get("is_passive", false)) else "主动"
		sk_name.text = "【%s】%s" % [str(sk.get("name", "")), kind_txt]
		sk_name.add_theme_font_size_override("font_size", 18)
		sk_name.add_theme_color_override("font_color", CYAN)
		skill_row.add_child(sk_name)
		var sk_desc := Label.new()
		sk_desc.text = str(sk.get("description", ""))
		sk_desc.add_theme_font_size_override("font_size", 15)
		sk_desc.add_theme_color_override("font_color", TEXT)
		sk_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		skill_row.add_child(sk_desc)


func _open_events_page() -> void:
	var body := _make_page("events", "事件", "FIELD GUIDE", "大厅", _close_page)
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
	bcol.add_theme_constant_override("separation", 2)
	badge.add_child(bcol)
	var b1 := Label.new()
	b1.text = "破局者"
	b1.add_theme_font_size_override("font_size", 18)
	b1.add_theme_color_override("font_color", ORANGE)
	b1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bcol.add_child(b1)
	var b2 := Label.new()
	b2.text = Profile.player_name
	b2.add_theme_font_size_override("font_size", 26)
	b2.add_theme_color_override("font_color", TEXT)
	b2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bcol.add_child(b2)
	var b3 := Label.new()
	b3.text = "ID. 0001"
	b3.add_theme_font_size_override("font_size", 12)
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
	edit.max_length = 16
	edit.custom_minimum_size = Vector2(240, 36)
	name_row.add_child(edit)
	var save := GameTheme.make_button("保存", GameTheme.ACCENT2, 14, 16)
	save.pressed.connect(func(): Profile.set_player_name(edit.text))
	name_row.add_child(save)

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
	_profile_box.add_child(_section_title("身份胜场（合计）"))
	var role_row := HBoxContainer.new()
	role_row.add_theme_constant_override("separation", 34)
	_profile_box.add_child(role_row)
	for role in ["主公", "忠臣", "反贼", "内奸"]:
		role_row.add_child(_stat_block(role, str(int(roles.get(role, 0))), 24))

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


func _open_art_page() -> void:
	var body := _make_page("art", "立绘欣赏", "GALLERY", "大厅", _close_page)
	var holder := Control.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(holder)
	## 裁剪舞台：换人时新旧卡在这里左右滚动。
	var stage := Control.new()
	stage.name = "ArtStage"
	stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage.offset_top = -4.0
	stage.offset_bottom = -10.0
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.clip_contents = true
	holder.add_child(stage)
	_art_page_stage = stage
	stage.resized.connect(_sync_art_page_cards)
	var art := HoloCard.new()
	art.name = "ArtHoloCard"
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(art)
	art.set_hero(String(_art_gallery[_art_index]))
	_art_page_art = art
	_sync_art_page_cards()

	## 左下角：角色名 + 左右切换 + 台词（和主页同一套）
	var voice_row := HBoxContainer.new()
	voice_row.name = "ArtVoiceRow"
	voice_row.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	voice_row.offset_left = 12.0
	voice_row.offset_top = -92.0
	voice_row.offset_right = 560.0
	voice_row.offset_bottom = -58.0
	voice_row.add_theme_constant_override("separation", 12)
	holder.add_child(voice_row)
	var note := Label.new()
	note.text = "♪"
	note.add_theme_font_size_override("font_size", 20)
	note.add_theme_color_override("font_color", CYAN)
	note.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	voice_row.add_child(note)
	var hero_lbl := Label.new()
	hero_lbl.name = "VoiceHero"
	hero_lbl.text = String(_art_gallery[_art_index])
	hero_lbl.add_theme_font_size_override("font_size", 22)
	hero_lbl.add_theme_color_override("font_color", TEXT)
	hero_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_art_page_voice_hero = hero_lbl
	voice_row.add_child(hero_lbl)
	voice_row.add_child(_art_step_button("‹", -1, "ArtPrevButton", "上一位角色"))
	voice_row.add_child(_art_step_button("›", 1, "ArtNextButton", "下一位角色"))

	var line_row := HBoxContainer.new()
	line_row.name = "VoiceLineRow"
	line_row.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	line_row.offset_left = 12.0
	line_row.offset_top = -48.0
	line_row.offset_right = 720.0
	line_row.offset_bottom = -18.0
	line_row.add_theme_constant_override("separation", 8)
	holder.add_child(line_row)
	var q_icon := Label.new()
	q_icon.text = "❯"
	q_icon.add_theme_font_size_override("font_size", 13)
	q_icon.add_theme_color_override("font_color", ORANGE)
	q_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line_row.add_child(q_icon)
	var quote := Label.new()
	quote.name = "VoiceLine"
	quote.text = "滚木"
	quote.add_theme_font_size_override("font_size", 16)
	quote.add_theme_color_override("font_color", Color(0.86, 0.90, 0.96, 0.92))
	quote.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quote.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line_row.add_child(quote)

	var foot := Label.new()
	foot.text = "← → 切换角色   ·   ESC 返回"
	foot.add_theme_font_size_override("font_size", 12)
	foot.add_theme_color_override("font_color", Color(0.72, 0.79, 0.86, 0.7))
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(foot)


# ---------------------------------------------------------------------------
# 单机设置与选将（沿用原有接口，方便自检脚本驱动）
# ---------------------------------------------------------------------------

func _on_start_single_player() -> void:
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
	table.call("setup_single_player", _player_name, hero_name, _bot_count, _mode, _difficulty)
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
			String(args.get("name", _player_name)),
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


func _make_name_input() -> LineEdit:
	var edit := GameTheme.make_input("请输入昵称", _player_name)
	edit.text_changed.connect(func(t: String):
		_player_name = t.strip_edges() if not t.strip_edges().is_empty() else "玩家")
	edit.text_submitted.connect(func(t: String):
		Sfx.play("keypress")
		Profile.set_player_name(t))
	edit.focus_exited.connect(func(): Profile.set_player_name(edit.text))
	return edit


func _make_bot_option() -> OptionButton:
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(0, 36)
	opt.item_selected.connect(func(i: int): _bot_count = int(opt.get_item_id(i)))
	_bot_dropdown = opt
	_sync_bot_option()
	return opt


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
	_bot_dropdown.select(_bot_count - lo)
	_bot_dropdown.disabled = bool(MODES[_mode_index()].get("fixed", false))


func _bot_min() -> int:
	return int(MODES[_mode_index()].get("min_bots", 1))


# ---------------------------------------------------------------------------
# 设置 / 联机 / 提示
# ---------------------------------------------------------------------------

func _on_open_settings() -> void:
	if is_instance_valid(_settings):
		_settings.show_tab(SettingsHub.TAB_APPEARANCE)
		return
	_settings = SettingsHub.popup(self)
	_settings.closed.connect(func(): _settings = null)


func _on_profile_changed() -> void:
	_player_name = Profile.player_name
	if _page_kind == "profile":
		_open_profile_page()


func _on_open_online() -> void:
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
	if not event.is_pressed() or event.is_echo():
		return
	if is_instance_valid(_settings) or is_instance_valid(_draft):
		return
	if _page_layer != null and _page_layer.visible:
		if event.keycode == KEY_ESCAPE:
			Sfx.play("keypress")
			_on_page_back()
			accept_event()
		elif _page_kind == "art" and event.keycode == KEY_LEFT:
			Sfx.play("keypress")
			_step_art(-1)
		elif _page_kind == "art" and event.keycode == KEY_RIGHT:
			Sfx.play("keypress")
			_step_art(1)
		return
	if not visible:
		return
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			Sfx.play("keypress")
			_open_grand_page()
		KEY_1:
			Sfx.play("keypress")
			_open_heroes_page()
		KEY_2:
			Sfx.play("keypress")
			_open_events_page()
		KEY_3:
			Sfx.play("keypress")
			_open_history_page()
		KEY_4:
			Sfx.play("keypress")
			_open_profile_page()
		KEY_H:
			Sfx.play("keypress")
			_open_art_page()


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
		"grand":
			_open_grand_page()
		"platform":
			_open_platform_page()
		"single":
			_open_platform_page()
			_open_single_page()
		"heroes":
			_open_heroes_page()
		"events":
			_open_events_page()
		"history":
			_open_history_page()
		"profile":
			_open_profile_page()
		"art":
			_open_art_page()
	if args.has("--page-index"):
		_art_index = clampi(_int_arg(args, "--page-index", 0), 0, _art_gallery.size() - 1)
		if page == "art":
			_open_art_page()
	if page == "art" and args.has("--tilt") and _art_page_art != null:
		var parts := _str_arg(args, "--tilt", "0,0").split(",")
		var ty := float(parts[0]) if parts.size() > 0 and parts[0].is_valid_float() else 0.0
		var tp := float(parts[1]) if parts.size() > 1 and parts[1].is_valid_float() else 0.0
		_art_page_art.set_forced_pose(ty, tp)
	if args.has("--draft"):
		_show_hero_draft()
	if args.has("--settings"):
		_on_open_settings()
		if args.has("--tab") and is_instance_valid(_settings):
			_settings.show_tab(_int_arg(args, "--tab", 0))
	if args.has("--lobby"):
		_on_open_online()
		await get_tree().create_timer(0.8).timeout
	await get_tree().create_timer(1.2).timeout
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://menu_shot.png")
	print("截图已存 ", OS.get_user_data_dir(), "/menu_shot.png")
	get_tree().quit()
