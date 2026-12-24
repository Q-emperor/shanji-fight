extends VBoxContainer
class_name SettingsPanel

## 外观与声音面板（autoload: Settings 的唯一写入口之一）。
## 覆盖在当前场景之上，主菜单和牌桌都能弹；改动即时生效并落盘。
## 中间那块预览用真的 TableSurface + CardView：所见即所得，
## 不用先开局再发现「这套牌面看不清」。
## 结构和选将面板一致：遮罩 + CenterContainer + 面板本体，close() 收的是遮罩。

signal closed

const PREVIEW_W := 520.0
const PREVIEW_H := 176.0

var _overlay: Control
var _table_buttons := {}
var _card_buttons := {}
var _preview: Control
var _preview_cards: Array[Control] = []
var _sfx_check: CheckBox
var _sfx_play_slider: HSlider
var _sfx_play_value: Label
var _sfx_ui_slider: HSlider
var _sfx_ui_value: Label
var _music_check: CheckBox
var _music_slider: HSlider
var _music_value: Label
var _music_source: Label
var _prompt_buttons := {}
var _novice_check: CheckBox
var _hide_log_check: CheckBox
var _replay_buttons := {}

## 嵌进 SettingsHub 时设为 true：不铺自己的遮罩、不画标题栏，ESC 也交给壳子，
## 「完成」按 close_hook 收整层，而不是把自己从页签里 free 掉。
var embedded := false
var show_title := true
var close_hook := Callable()

## 预览用的三张样牌：一类一张，够看出纸色与墨色换没换。
const SAMPLES := [
		{"card_id": 1, "suit": CardData.Suit.SPADES, "number": 7,
				"card_type": CardData.CardType.BASIC, "kind": CardData.BasicKind.ATTACK, "name": "肘"},
		{"card_id": 2, "suit": CardData.Suit.HEARTS, "number": 3,
				"card_type": CardData.CardType.STRATAGEM, "kind": CardData.StratagemKind.DUEL, "name": "垫脚"},
		{"card_id": 3, "suit": CardData.Suit.CLUBS, "number": 5,
				"card_type": CardData.CardType.EQUIPMENT, "name": "青龙偃月刀", "attack_range": 3},
]


## 铺一层遮罩把面板摆在正中；重复调用会铺出独立的一层，调用方自己挡一下。
static func popup(host: Control) -> SettingsPanel:
	var overlay := ColorRect.new()
	overlay.name = "SettingsOverlay"
	overlay.color = Color(0.02, 0.02, 0.05, 0.74)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	## 面板本体是 VBoxContainer，不会自己画底，套一层圆角壳子才不像浮在空中的控件。
	var shell := GameTheme.make_panel(GameTheme.PANEL, 10)
	center.add_child(shell)

	var panel := SettingsPanel.new()
	panel.name = "SettingsPanel"
	panel._overlay = overlay
	shell.add_child(panel)
	return panel


func _ready() -> void:
	_build()
	_sync_from_settings()
	## 跟着设置走：滑条写完值要把百分比标签刷回来，
	## 别处改了设置（比如另一层面板）面板也不会显示旧值。
	var cfg := get_node_or_null("/root/Settings")
	if cfg != null:
		cfg.connect("settings_changed", _on_setting_changed)


func _on_setting_changed(_key: String) -> void:
	_sync_from_settings()


## 收遮罩就等于收面板；没有遮罩（被直接挂进场景）时释放自己。
## 嵌在设置壳子里时，把自己这一页交还给壳子收——只 free 自己的话，
## 页签里会留一块空白，壳子还以为这一页在。
func close() -> void:
	closed.emit()
	if embedded:
		if close_hook.is_valid():
			close_hook.call()
		return
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
	else:
		queue_free()


func _input(event: InputEvent) -> void:
	## 嵌在壳子里时 ESC 归壳子管：两层都响应会把整层关两次。
	if embedded:
		return
	if event.is_action_pressed("ui_cancel"):
		## 面板盖在牌桌上时 ESC 该关面板，不该顺手把选目标也取消掉。
		Sfx.play("keypress")
		close()
		get_viewport().set_input_as_handled()


func _build() -> void:
	custom_minimum_size = Vector2(PREVIEW_W + 40.0, 0)
	add_theme_constant_override("separation", 10)
	if show_title:
		add_child(_title_row())
	add_child(_skin_row("桌面", Skins.table_ids(), _table_buttons, true))
	add_child(_skin_row("牌面", Skins.card_ids(), _card_buttons, false))
	add_child(_preview_area())
	add_child(_audio_row())
	add_child(_prompt_row())
	add_child(_gameplay_row())
	add_child(_footer())


func _title_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var title := GameTheme.label("外观 · 声音 · 对局", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(title)
	var x := GameTheme.make_button("关闭", GameTheme.DANGER, GameTheme.FONT_SIZE_SMALL, 12)
	x.custom_minimum_size = Vector2(0, 30)
	x.pressed.connect(close)
	row.add_child(x)
	return row


## 一行皮肤按钮：色板就是皮肤本身的颜色，选中项描金边。
func _skin_row(caption: String, ids: Array, bucket: Dictionary, is_table: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl := GameTheme.label(caption, GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
	lbl.custom_minimum_size = Vector2(46, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lbl)
	for raw in ids:
		var id := String(raw)
		var btn := Button.new()
		btn.text = Skins.table_name(id) if is_table else Skins.card_name(id)
		btn.custom_minimum_size = Vector2(0, 38)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", GameTheme.FONT_SIZE_SMALL)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		GameTheme.attach_click_fx(btn)
		btn.pressed.connect(_on_skin_pressed.bind(id, is_table))
		bucket[id] = btn
		row.add_child(btn)
	return row


## 皮肤只有两类，合用一个处理函数省掉一串 bind 变体。
func _on_skin_pressed(id: String, is_table: bool) -> void:
	Sfx.play("keypress")
	if is_table:
		Settings.set_table_skin(id)
	else:
		Settings.set_card_skin(id)
	_sync_from_settings()


func _preview_area() -> Control:
	_preview = Control.new()
	_preview.custom_minimum_size = Vector2(PREVIEW_W, PREVIEW_H)
	_preview.clip_contents = true

	var surface := TableSurface.new()
	surface.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview.add_child(surface)

	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 10)
	cards.set_anchors_preset(Control.PRESET_CENTER)
	cards.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cards.grow_vertical = Control.GROW_DIRECTION_BOTH
	_preview.add_child(cards)
	for sample in SAMPLES:
		var view := CardView.new()
		view.setup(sample, false, true)
		cards.add_child(view)
		_preview_cards.append(view)
	return _preview


func _audio_row() -> Control:
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)

	_sfx_check = CheckBox.new()
	_sfx_check.text = "音效"
	_sfx_check.add_theme_font_size_override("font_size", GameTheme.FONT_SIZE_BODY)
	_sfx_check.toggled.connect(func(on: bool): Settings.set_sfx_enabled(on))
	_sfx_play_slider = _slider(Settings.sfx_play_volume, Settings.set_sfx_play_volume)
	_sfx_play_slider.tooltip_text = "出牌、命中、【肘】语音这类对局音的音量"
	_sfx_play_value = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	grid.add_child(_sfx_check)
	grid.add_child(_sfx_play_slider)
	grid.add_child(_sfx_play_value)
	grid.add_child(_preview_btn("man", "听一声【肘】的“man”，试的就是左边这一档音量"))

	## 第二行没有开关：上面那颗复选框统管两档音量，这里只是给按键音单独立一档。
	var ui_cap := GameTheme.label("按键音", GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
	ui_cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sfx_ui_slider = _slider(Settings.sfx_ui_volume, Settings.set_sfx_ui_volume)
	_sfx_ui_slider.tooltip_text = "点按钮、点牌、操作被驳回时的按键音量"
	_sfx_ui_value = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	grid.add_child(ui_cap)
	grid.add_child(_sfx_ui_slider)
	grid.add_child(_sfx_ui_value)
	grid.add_child(_preview_btn("keypress", "听一声按键音，试的就是左边这一档音量"))

	_music_check = CheckBox.new()
	_music_check.text = "背景音乐"
	_music_check.add_theme_font_size_override("font_size", GameTheme.FONT_SIZE_BODY)
	_music_check.toggled.connect(func(on: bool): Settings.set_music_enabled(on))
	_music_slider = _slider(Settings.music_volume, Settings.set_music_volume)
	_music_value = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_music_source = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	grid.add_child(_music_check)
	grid.add_child(_music_slider)
	grid.add_child(_music_value)
	grid.add_child(_music_source)
	return grid


## 「试听」摆在滑条右边那一列：拖之前先听一声，才知道这一档是吵还是轻。
## 样品音和档位是绑死的——man 走出牌档、keypress 走按键音档，
## 归哪一档由 Sfx 自己按名单判，这里不再抄一遍那张表。
func _preview_btn(sample: String, tip: String) -> Button:
	var btn := GameTheme.make_button("试听", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL, 14)
	btn.tooltip_text = tip
	btn.custom_minimum_size = Vector2(96, 30)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.pressed.connect(_on_preview_pressed.bind(sample))
	return btn


## 音效正关着时按试听：先把开关打开再出声。
## 点下去一片安静、界面却什么都不说，比多勾一格更容易让人以为按钮坏了。
func _on_preview_pressed(sample: String) -> void:
	if not Settings.sfx_enabled:
		Settings.set_sfx_enabled(true)
	Sfx.play(sample)


## 操作时限：轮到自己却迟迟不动，到点就替你收尾（放弃响应 / 弃牌 / 结束回合）。
## 联机这一栏只是照着服务器下发的秒数显示——真正代玩家操作的是服务器托管，
## 联机的时长现在由房主在房间里改（房间页那排「出牌时限」下拉），只影响那一间；
## 启动参数第二个数或环境变量 SHANJI_TIMEOUT 退成了新房主的初始值。
func _prompt_row() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var lbl := GameTheme.label("操作时限", GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
	lbl.custom_minimum_size = Vector2(96, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(lbl)
	for secs in Settings.PROMPT_CHOICES:
		var btn := Button.new()
		btn.text = "不限" if int(secs) <= 0 else "%d 秒" % int(secs)
		btn.tooltip_text = "单机到点替你收尾；联机显示的是房主定的那一间房的时长"
		btn.custom_minimum_size = Vector2(0, 34)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", GameTheme.FONT_SIZE_SMALL)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		GameTheme.attach_click_fx(btn)
		btn.pressed.connect(_on_prompt_pressed.bind(int(secs)))
		_prompt_buttons[int(secs)] = btn
		row.add_child(btn)
	return row


func _on_prompt_pressed(secs: int) -> void:
	Sfx.play("keypress")
	Settings.set_prompt_seconds(secs)
	_sync_from_settings()


## 新手提示、日志开关与回放保留局数。
func _gameplay_row() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	box.add_child(row)
	_novice_check = CheckBox.new()
	_novice_check.text = "新手提示"
	_novice_check.tooltip_text = "打开后对局中显示更详细的阶段说明与操作提示"
	_novice_check.add_theme_font_size_override("font_size", GameTheme.FONT_SIZE_BODY)
	_novice_check.toggled.connect(func(on: bool): Settings.set_novice_mode(on))
	row.add_child(_novice_check)
	_hide_log_check = CheckBox.new()
	_hide_log_check.text = "隐藏日志"
	_hide_log_check.tooltip_text = "打开后对局中不显示游戏日志"
	_hide_log_check.add_theme_font_size_override("font_size", GameTheme.FONT_SIZE_BODY)
	_hide_log_check.toggled.connect(func(on: bool): Settings.set_hide_log(on))
	row.add_child(_hide_log_check)

	var replay_row := HBoxContainer.new()
	replay_row.add_theme_constant_override("separation", 8)
	box.add_child(replay_row)
	var lbl := GameTheme.label("回放保留", GameTheme.FONT_SIZE_BODY, GameTheme.TEXT_DIM)
	lbl.custom_minimum_size = Vector2(96, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	replay_row.add_child(lbl)
	for n in Settings.REPLAY_CHOICES:
		var btn := Button.new()
		btn.text = "%d 局" % int(n)
		btn.tooltip_text = "个人档案里保留最近 %d 局回放" % int(n)
		btn.custom_minimum_size = Vector2(0, 34)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", GameTheme.FONT_SIZE_SMALL)
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		GameTheme.attach_click_fx(btn)
		btn.pressed.connect(_on_replay_keep_pressed.bind(int(n)))
		_replay_buttons[int(n)] = btn
		replay_row.add_child(btn)
	return box


func _on_replay_keep_pressed(n: int) -> void:
	Sfx.play("keypress")
	Settings.set_replay_keep(n)
	_sync_from_settings()


func _slider(initial: float, setter: Callable) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = initial
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(160, 20)
	slider.value_changed.connect(func(v: float): setter.call(v))
	return slider


func _footer() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var reset := GameTheme.make_button("恢复默认", GameTheme.ACCENT2, GameTheme.FONT_SIZE_SMALL)
	reset.custom_minimum_size = Vector2(0, 34)
	reset.pressed.connect(_on_reset)
	row.add_child(reset)
	var hint := GameTheme.label("想换成自己的音乐：把 ogg/wav 命名为 menu / battle / last_stand "
			+ "放进 assets/music/ 即可覆盖（last_stand 是牌桌打进绝境时那首）",
			GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(hint)
	var ok := GameTheme.make_button("完成", GameTheme.ACCENT, GameTheme.FONT_SIZE_SMALL)
	ok.custom_minimum_size = Vector2(0, 34)
	ok.pressed.connect(close)
	row.add_child(ok)
	return row


func _on_reset() -> void:
	Settings.set_table_skin(Skins.DEFAULT_TABLE)
	Settings.set_card_skin(Skins.DEFAULT_CARD)
	Settings.set_sfx_enabled(true)
	Settings.set_sfx_play_volume(0.8)
	Settings.set_sfx_ui_volume(0.8)
	Settings.set_music_enabled(true)
	Settings.set_music_volume(0.45)
	Settings.set_prompt_seconds(60)
	Settings.set_novice_mode(false)
	Settings.set_hide_log(false)
	Settings.set_replay_keep(5)
	_sync_from_settings()


## 把 Settings 的当前值刷回控件与按钮样式；皮肤改动会让预览重画。
func _sync_from_settings() -> void:
	_sfx_check.set_pressed_no_signal(Settings.sfx_enabled)
	_sfx_play_slider.value = Settings.sfx_play_volume
	_sfx_play_value.text = "%d%%" % int(round(Settings.sfx_play_volume * 100.0))
	_sfx_ui_slider.value = Settings.sfx_ui_volume
	_sfx_ui_value.text = "%d%%" % int(round(Settings.sfx_ui_volume * 100.0))
	_music_check.set_pressed_no_signal(Settings.music_enabled)
	_music_slider.value = Settings.music_volume
	_music_value.text = "%d%%" % int(round(Settings.music_volume * 100.0))
	_music_source.text = "来源：%s" % Music.track_source("menu")

	for secs in _prompt_buttons:
		_paint_button(_prompt_buttons[secs], GameTheme.PANEL, GameTheme.ACCENT2,
				int(secs) == Settings.prompt_seconds, false)
	if _novice_check != null:
		_novice_check.set_pressed_no_signal(Settings.novice_mode)
	if _hide_log_check != null:
		_hide_log_check.set_pressed_no_signal(Settings.hide_log)
	for n in _replay_buttons:
		_paint_button(_replay_buttons[n], GameTheme.PANEL, GameTheme.ACCENT2,
				int(n) == Settings.replay_keep, false)

	for id in _table_buttons:
		var skin := Skins.table(String(id))
		_paint_button(_table_buttons[id],
				(skin["grad_top"] as Color).lerp(skin["grad_bottom"], 0.45),
				skin["trim"], String(id) == Settings.table_skin, false)
	for id in _card_buttons:
		var skin := Skins.card(String(id))
		_paint_button(_card_buttons[id], skin["top"], skin["back_edge"],
				String(id) == Settings.card_skin, true)

	if _preview != null:
		## 预览里的桌面自己会重画，牌面控件不会，这里手动催一次。
		for view in _preview_cards:
			view.queue_redraw()


## dark_text：牌面皮肤是浅色纸，正文得换成墨色才看得见。
func _paint_button(btn: Button, bg: Color, accent: Color, selected: bool, dark_text: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg if not selected else bg.lightened(0.16)
	normal.set_corner_radius_all(5)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	normal.border_color = GameTheme.GOLD if selected else Color(accent, 0.55)
	normal.set_border_width_all(3 if selected else 1)
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.22)
	btn.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.12)
	btn.add_theme_stylebox_override("pressed", pressed)

	var font := GameTheme.SUIT_BLACK if dark_text else GameTheme.TEXT
	btn.add_theme_color_override("font_color", font)
	btn.add_theme_color_override("font_hover_color", font.lightened(0.2))
	btn.add_theme_color_override("font_pressed_color", font)
