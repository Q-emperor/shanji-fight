extends SceneTree
## 皮肤与声音自检：桌面/牌面皮肤表 → 武将立绘表 → 设置落盘回读 → 控件取色
## → 面板点击 → 音乐模块 → 桌面接线（含「皮肤」按钮）。
## 运行：godot --headless --path . --script res://tests/test_ui_skin.gd
##
## 约定：入口脚本里不能静态引用依赖 autoload 的类（GameTheme/Sfx/Settings/Music…），
## 只有纯数据的 Skins 可以直接写名字；其余一律 load() + call()/get()，
## 控件则按类名/节点名自己递归找（headless 里 find_children 不可靠）。

const SETTINGS_SCRIPT := "res://scripts/ui/settings.gd"
const PANEL_SCRIPT := "res://scripts/ui/settings_panel.gd"
const CODEX_SCRIPT := "res://scripts/ui/card_codex.gd"
const HUB_SCRIPT := "res://scripts/ui/settings_hub.gd"
const CARD_VIEW_SCRIPT := "res://scripts/ui/card_view.gd"
const CARD_PILE_SCRIPT := "res://scripts/ui/card_pile.gd"
const SURFACE_SCRIPT := "res://scripts/ui/table_surface.gd"
const GAME_TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const UI_FONT_PATH := "res://assets/fonts/YeZiGongChangZuiHanJiangXingCao.ttf"
const UI_FONT_DRAW_SCRIPTS := ["res://scripts/ui/card_view.gd", "res://scripts/ui/card_pile.gd",
		"res://scripts/ui/equip_slots.gd", "res://scripts/ui/fx_layer.gd",
		"res://scripts/ui/mini_strip.gd", "res://scripts/ui/holo_card.gd"]
const UI_FONT_THEME_ITEM := {"Label": "font", "Button": "font", "LineEdit": "font",
		"OptionButton": "font", "ItemList": "font", "PopupMenu": "font", "TextEdit": "font",
		"RichTextLabel": "normal_font"}

const TABLE_KEYS := ["texture", "tint_center", "tint_edge", "grad_base",
		"grad_top", "grad_bottom", "emblem", "trim", "pattern"]
const TABLE_COLORS := ["tint_center", "tint_edge", "grad_base", "grad_top",
		"grad_bottom", "emblem", "trim"]
const CARD_KEYS := ["top", "bottom", "ink_red", "ink_dark", "back", "back_edge", "pattern"]
const CARD_COLORS := ["top", "bottom", "ink_red", "ink_dark", "back", "back_edge"]
const PATTERNS := ["diamond", "grid", "ring", "dots"]
## _played_db 用来表示「这一声根本没放出去」。
const MUTED := -1000.0

var _fails: Array[String] = []
var _host: Control
var _backup := {}


func _eq(what: String, got: Variant, want: Variant) -> void:
	if got != want:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])


func _true(what: String, ok: bool) -> void:
	if not ok:
		_fails.append(what)


func _near(what: String, got: float, want: float) -> void:
	if absf(got - want) > 0.001:
		_fails.append("%s：期望 %s，实际 %s" % [what, str(want), str(got)])


func _init() -> void:
	await process_frame
	var settings := root.get_node_or_null("Settings")
	var music := root.get_node_or_null("Music")
	var sfx := root.get_node_or_null("Sfx")
	if settings == null or music == null or sfx == null:
		_fails.append("Settings/Music/Sfx autoload 没有全部起来")
		_report()
		return

	_backup = _snapshot(settings)
	_host = Control.new()
	root.add_child(_host)
	await process_frame

	_check_registry()
	_check_hero_skins()
	await _check_store(settings, music, sfx)
	_check_palette(settings)
	_check_font()
	await _check_panel(settings, music, sfx)
	await _check_keyboard_sfx(sfx)
	_check_music(music)
	await _check_table(settings, music)

	_host.queue_free()
	await process_frame
	_restore(settings)
	_report()


func _report() -> void:
	print("==== ui skin: %d failures ====" % _fails.size())
	for f in _fails:
		print("  - ", f)
	quit(0 if _fails.is_empty() else 1)


func _snapshot(settings: Node) -> Dictionary:
	return {
			"table_skin": settings.get("table_skin"),
			"card_skin": settings.get("card_skin"),
			"sfx_enabled": settings.get("sfx_enabled"),
			"sfx_play_volume": settings.get("sfx_play_volume"),
			"sfx_ui_volume": settings.get("sfx_ui_volume"),
			"music_enabled": settings.get("music_enabled"),
			"music_volume": settings.get("music_volume"),
	}


## 存档是 user:// 下的公共文件，收尾必须还原玩家原来的选择，
## 不然这个套件会把后面套件的界面也一起换掉。
func _restore(settings: Node) -> void:
	settings.call("set_table_skin", _backup["table_skin"])
	settings.call("set_card_skin", _backup["card_skin"])
	settings.call("set_sfx_enabled", _backup["sfx_enabled"])
	settings.call("set_sfx_play_volume", _backup["sfx_play_volume"])
	settings.call("set_sfx_ui_volume", _backup["sfx_ui_volume"])
	settings.call("set_music_enabled", _backup["music_enabled"])
	settings.call("set_music_volume", _backup["music_volume"])
	_eq("还原后桌面回到原值", String(settings.get("table_skin")), String(_backup["table_skin"]))
	_eq("还原后牌面回到原值", String(settings.get("card_skin")), String(_backup["card_skin"]))


## 武将立绘：核对自创武将的默认图、素材齐全、切换能落盘也能还原。
func _check_hero_skins() -> void:
	var heroes: Array = HeroData.HEROES.keys()
	_true("武将太少，测不出皮肤表", heroes.size() >= 15)
	var originals := {
		"神·林慕远": "linmuyuan",
		"陈子谦": "chenziqian",
		"神·薛祺畅": "xueqichang",
		"王熠": "wangyi",
		"叶宸哲": "yechenzhe",
		"张梓昊": "zhangzihao",
		"陈冠融": "chenguanrong",
		"林俊熙": "linjunxi",
		"张启杰": "zhangqijie",
		"神·张启杰": "zhangqijie",
		"狗牌策划·卢昊": "luhao",
	}
	for hero in originals:
		var expected := "res://assets/heroes/%s.webp" % originals[hero]
		var texture := HeroData.skin_texture(hero)
		_eq("%s 默认立绘" % hero, texture.resource_path if texture else "", expected)
	var thin := ""
	var broken := ""
	var dup := ""
	for h in heroes:
		var name := String(h)
		var list: Array = HeroData.skins(name)
		if list.size() < 2 and not originals.has(name):
			thin += name + " "
		var names: Array = []
		for s in list:
			var skin: Dictionary = s
			var label := String(skin.get("name", ""))
			var path := String(skin.get("texture", ""))
			names.append(label)
			if label == "" or path == "" or not ResourceLoader.exists(path):
				broken += "%s(%s) " % [name, path]
			if HeroData.skin_texture(name, names.size() - 1) == null:
				broken += "%s 取不到贴图 " % name
		if _distinct(names).size() != names.size():
			dup += name + " "
	_eq("缺第二张立绘的武将", thin, "")
	_eq("立绘名字或贴图有问题", broken, "")
	_eq("同一武将皮肤重名", dup, "")

	## 用有多张皮肤的刘备做实验：换肤、落盘、越界夹取，最后按原值写回。
	var probe := "刘备"
	var count := int(HeroData.skin_count(probe))
	var before := int(HeroData.current_skin_index(probe))
	var nxt := int(HeroData.cycle_skin(probe))
	_eq("点一次皮肤换到下一张", nxt, (before + 1) % count)
	_eq("切换写进了 user://hero_skins.cfg", _cfg_skin_index(probe), nxt)
	var tex := HeroData.portrait_texture(probe)
	if tex == null:
		_fails.append("切换后取不到当前立绘：%s" % probe)
	else:
		_eq("当前立绘就是切过去的那张", String(tex.resource_path),
				String(HeroData.skin_texture(probe, nxt).resource_path))
	HeroData.set_current_skin(probe, count + 7)
	_eq("越界索引夹到最后一张", int(HeroData.current_skin_index(probe)), count - 1)
	HeroData.set_current_skin(probe, before)
	_eq("还原后回到原来那张", int(HeroData.current_skin_index(probe)), before)


## 直接读盘，证明写进去的不只是进程内缓存。
func _cfg_skin_index(hero: String) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(HeroData.SKIN_CFG) != OK:
		return -1
	return int(cfg.get_value(HeroData.SKIN_SECTION, hero, -1))


## 皮肤表：字段齐全、颜色类型正确、未知 id 落回默认，指向的素材必须存在。
func _check_registry() -> void:
	var table_ids := Skins.table_ids()
	var card_ids := Skins.card_ids()
	_true("桌面皮肤至少 3 套", table_ids.size() >= 3)
	_true("牌面皮肤至少 3 套", card_ids.size() >= 3)
	_eq("桌面皮肤 id 不重复", _distinct(table_ids).size(), table_ids.size())
	_eq("牌面皮肤 id 不重复", _distinct(card_ids).size(), card_ids.size())
	_true("默认桌面皮肤在表里", table_ids.has(Skins.DEFAULT_TABLE))
	_true("默认牌面皮肤在表里", card_ids.has(Skins.DEFAULT_CARD))

	for id in table_ids:
		var skin := Skins.table(id)
		_eq("桌面 %s 的 id 对得上" % id, String(skin["id"]), id)
		for key in TABLE_KEYS:
			_true("桌面 %s 缺字段 %s" % [id, key], skin.has(key))
		for key in TABLE_COLORS:
			_true("桌面 %s 的 %s 不是颜色" % [id, key], skin[key] is Color)
		_true("桌面 %s 的纹样不认识" % id, PATTERNS.has(String(skin["pattern"])))
		var tex := String(skin["texture"])
		_true("桌面 %s 指向了不存在的素材 %s" % [id, tex],
				tex == "" or ResourceLoader.exists(tex))
	for id in card_ids:
		var skin := Skins.card(id)
		_eq("牌面 %s 的 id 对得上" % id, String(skin["id"]), id)
		for key in CARD_KEYS:
			_true("牌面 %s 缺字段 %s" % [id, key], skin.has(key))
		for key in CARD_COLORS:
			_true("牌面 %s 的 %s 不是颜色" % [id, key], skin[key] is Color)
		_true("牌面 %s 的纹样不认识" % id, PATTERNS.has(String(skin["pattern"])))

	## 认不出来的皮肤 id 必须落回默认，不然一个坏存档就能把界面画崩。
	_eq("未知桌面落回默认", String(Skins.table("查无此肤")["id"]), Skins.DEFAULT_TABLE)
	_eq("未知牌面落回默认", String(Skins.card("查无此肤")["id"]), Skins.DEFAULT_CARD)
	_eq("normalize 桌面", Skins.normalize_table("胡说"), Skins.DEFAULT_TABLE)
	_eq("normalize 牌面", Skins.normalize_card("胡说"), Skins.DEFAULT_CARD)
	_true("桌面皮肤名可显示", Skins.table_name(Skins.DEFAULT_TABLE) != "")
	_true("牌面皮肤名可显示", Skins.card_name(Skins.DEFAULT_CARD) != "")


## 设置：写入即生效、即落盘、即推给 Sfx/Music；重复写不该再发信号。
func _check_store(settings: Node, music: Node, sfx: Node) -> void:
	var hits := [0]
	settings.connect("settings_changed", func(_key: String): hits[0] += 1)

	settings.call("set_table_skin", "slate")
	_eq("桌面写进设置", String(settings.get("table_skin")), "slate")
	_eq("桌面同步到登记表", Skins.current_table_id(), "slate")
	settings.call("set_table_skin", "slate")
	_eq("重复写同一个皮肤不该发信号", hits[0], 1)

	settings.call("set_table_skin", "不存在的皮肤")
	_eq("坏皮肤 id 被 normalize", String(settings.get("table_skin")), Skins.DEFAULT_TABLE)

	settings.call("set_card_skin", "aged")
	_eq("牌面同步到登记表", Skins.current_card_id(), "aged")

	settings.call("set_sfx_enabled", true)
	settings.call("set_sfx_play_volume", 0.42)
	settings.call("set_sfx_ui_volume", 0.1)
	_near("出牌音量推到 Sfx", float(sfx.get("play_volume")), 0.42)
	_near("按键音量推到 Sfx", float(sfx.get("ui_volume")), 0.1)
	## 两档要真分流：同一个打底 dB 下，【肘】语音按出牌音量、点击按按键音量；
	## 另外每个音效还会叠一层 TRIM_DB（响度拉平），比对时先把它扣掉。
	var consts: Dictionary = (sfx.get_script() as GDScript).get_script_constant_map()
	var trims: Dictionary = consts["TRIM_DB"]
	var sounds: Array = consts["SOUNDS"]
	_eq("响度拉平表覆盖全部音效", trims.size(), sounds.size())
	for snd in sounds:
		_true("响度拉平表缺少 %s" % String(snd), trims.has(snd))
	_near("整体基准增益是 -14 dB", float(consts["DEFAULT_DB"]), -14.0)
	var man_trim := float(trims["man"])
	var click_trim := float(trims["click"])
	var key_trim := float(trims["keypress"])
	var man_db := _played_db(sfx, "man")
	var click_db := _played_db(sfx, "click")
	_near("出牌音与按键音各走各的", (man_db - man_trim) - (click_db - click_trim), linear_to_db(0.42) - linear_to_db(0.1))
	## 新按键音 keypress 也走按键音档；战前按钮默认播它，牌桌按钮仍播旧 click。
	## 它的素材峰值最高，所以 TRIM_DB 里是负的（往下压）。
	_true("keypress 音源已加载", _played_db(sfx, "keypress") != MUTED)
	_true("keypress 拉平修正为负（压掉过高峰值）", key_trim < 0.0)
	_near("keypress 与 click 同走按键音档", _played_db(sfx, "keypress") - key_trim, click_db - click_trim)
	var theme_script: GDScript = load("res://scripts/ui/theme.gd")
	var pre_btn: Button = theme_script.make_button("战前按钮", Color(0.1, 0.1, 0.1))
	var table_btn: Button = theme_script.make_table_button("牌桌按钮", Color(0.1, 0.1, 0.1))
	_host.add_child(pre_btn)
	_host.add_child(table_btn)
	var streams: Dictionary = sfx.get("_streams")
	_eq("战前按钮点下去播 keypress", _btn_stream(sfx, pre_btn), streams.get("keypress"))
	_eq("牌桌按钮点下去仍是旧 click", _btn_stream(sfx, table_btn), streams.get("click"))
	pre_btn.queue_free()
	table_btn.queue_free()
	settings.call("set_sfx_play_volume", 0.0)
	_eq("出牌音量归零后语音一声不出", _played_db(sfx, "man"), MUTED)
	_near("出牌音量归零不牵连按键音", _played_db(sfx, "click"), click_db)
	settings.call("set_sfx_play_volume", 0.42)
	settings.call("set_sfx_enabled", false)
	_eq("音效开关推到 Sfx", bool(sfx.get("enabled")), false)
	settings.call("set_music_volume", 0.9)
	_near("音乐音量推到 Music", float(music.get("volume")), 0.9)
	settings.call("set_music_enabled", false)
	_eq("音乐开关推到 Music", bool(music.get("enabled")), false)
	settings.call("set_sfx_ui_volume", 9.0)
	_eq("音量超界被夹住", float(settings.get("sfx_ui_volume")), 1.0)

	## 另起一个 Settings 读同一份存档：值必须回得来。
	var probe: Node = load(SETTINGS_SCRIPT).new()
	_host.add_child(probe)
	await process_frame
	await process_frame
	_eq("存档里的桌面回读一致", String(probe.get("table_skin")), String(settings.get("table_skin")))
	_eq("存档里的牌面回读一致", String(probe.get("card_skin")), String(settings.get("card_skin")))
	_eq("存档里的出牌音量回读一致", float(probe.get("sfx_play_volume")), float(settings.get("sfx_play_volume")))
	_eq("存档里的按键音量回读一致", float(probe.get("sfx_ui_volume")), float(settings.get("sfx_ui_volume")))
	_eq("存档里的音乐开关回读一致", bool(probe.get("music_enabled")), bool(settings.get("music_enabled")))
	probe.queue_free()


## 播一声并把落在哪路播放器上的 dB 读回来：先清池、把轮转指针归零，
## 这一声就一定落在 _players[0]。没放出去（静音/关掉）返回 MUTED。
func _played_db(sfx: Node, sound: String) -> float:
	sfx.call("stop_all")
	var players: Array = sfx.get("_players")
	for p in players:
		(p as Node).set("stream", null)
	sfx.set("_next", 0)
	sfx.call("play", sound)
	var first: Node = players[0]
	if first.get("stream") == null:
		return MUTED
	return float(first.get("volume_db"))


## 按一下按钮，看 Sfx 第一路播放器落到的流；没出声返回 null。
func _btn_stream(sfx: Node, btn: Button) -> Variant:
	sfx.call("stop_all")
	var players: Array = sfx.get("_players")
	for p in players:
		(p as Node).set("stream", null)
	sfx.set("_next", 0)
	btn.emit_signal("pressed")
	var first: Node = players[0]
	return first.get("stream")


## 控件取色：牌面皮肤换纸色和墨色，但类型色带必须原地不动。
func _check_palette(settings: Node) -> void:
	var view: Control = load(CARD_VIEW_SCRIPT).new()
	_host.add_child(view)
	view.call("setup", _sample_card(CardData.CardType.STRATAGEM), false, true)

	settings.call("set_card_skin", "cream")
	var cream: Dictionary = view.call("_paper")
	settings.call("set_card_skin", "aged")
	var aged: Dictionary = view.call("_paper")
	_true("换牌面皮肤后纸色没变", cream["top"] != aged["top"])
	_true("换牌面皮肤后底色没变", cream["bottom"] != aged["bottom"])
	_eq("换肤后类型边框不能跟着变", str(cream["border"]), str(aged["border"]))
	_eq("换肤后类型角标不能跟着变", str(cream["badge"]), str(aged["badge"]))
	_eq("换肤后类型主色不能跟着变", str(cream["accent"]), str(aged["accent"]))

	settings.call("set_card_skin", "cream")
	var red: Color = view.call("_ink", true)
	var black: Color = view.call("_ink", false)
	_true("红黑墨色没分家", red != black)
	settings.call("set_card_skin", "celadon")
	_true("墨色没跟皮肤走", view.call("_ink", true) != red)

	var pile: Control = load(CARD_PILE_SCRIPT).new()
	_host.add_child(pile)
	pile.call("set_count", 5, false)
	settings.call("set_card_skin", "aged")
	var back := load("res://assets/cards/card_back.png") as Texture2D
	_true("对战牌背贴图加载", back != null)
	for id in ["cream", "aged", "celadon"]:
		settings.call("set_card_skin", id)
		_eq("对战牌背不随皮肤变化 " + id, pile.get_script().BACK_TEXTURE, back)
		_eq("弃牌堆正面仍随皮肤变化 " + id, pile.call("_palette").face, Skins.card(id).top)

	## 桌面：有素材的加载得到，没素材/坏路径的必须安静走渐变。
	var surface: Control = load(SURFACE_SCRIPT).new()
	_host.add_child(surface)
	_eq("空素材路径不加载纹理", surface.call("_texture", ""), null)
	_true("默认桌面素材能加载",
			surface.call("_texture", String(Skins.table(Skins.DEFAULT_TABLE)["texture"])) != null)
	_true("不存在的素材不报错", surface.call("_texture", "res://assets/没有这个.png") == null)

	view.queue_free()
	pile.queue_free()
	surface.queue_free()


## 面板：按钮铺齐皮肤名，点一下立刻生效，滑条/开关推到模块，恢复默认能整体回位。
## 全局界面字体（也字工厂醉寒江行草）：工程默认字体 + 每一类控件都拿到书法体，
## 代码创建的按钮/标签/输入框/悬停提示显式覆盖，自绘文字走 GameTheme.ui_font()。
func _check_font() -> void:
	var font := load(UI_FONT_PATH) as FontFile
	_true("界面字体能加载为 FontFile", font != null)
	if font == null:
		return
	_eq("工程默认字体指向书法字体",
			String(ProjectSettings.get_setting("gui/theme/custom_font", "")), UI_FONT_PATH)
	_true("字体缺字允许回退系统字体", font.allow_system_fallback)
	for ch in ["山", "鸡", "杀", "牌", "武", "将", "血", "防"]:
		_true("字体包含「%s」" % ch, font.has_char(ch.unicode_at(0)))
	# 无头环境枚举不到系统字体，这里只确认「缺字确实由系统回退开关兜底」：
	# ‹ 不在字库内，导入项 allow_system_fallback=true 由上面那条断言守住。
	_true("‹ 不在行草字库内（走系统回退）", not font.has_char("‹".unicode_at(0)))
	for cls in UI_FONT_THEME_ITEM:
		var c = ClassDB.instantiate(cls)
		_true("%s 默认字体是书法体" % cls,
				c.get_theme_font(String(UI_FONT_THEME_ITEM[cls])) == font)
		c.free()
	var theme_script = load("res://scripts/ui/theme.gd")
	var btn: Button = theme_script.call("make_button", "开始", Color("#4a7c59"))
	_true("make_button 显式挂书法体", btn.get_theme_font("font") == font)
	btn.free()
	var lbl: Label = theme_script.call("label", "标题", 20, Color("#f0c040"))
	_true("label 显式挂书法体", lbl.get_theme_font("font") == font)
	lbl.free()
	var edit: LineEdit = theme_script.call("make_input", "昵称")
	_true("make_input 显式挂书法体", edit.get_theme_font("font") == font)
	edit.free()
	var tip: Theme = theme_script.call("tooltip_theme")
	_true("悬停提示主题用书法体", tip.default_font == font)
	for path in UI_FONT_DRAW_SCRIPTS:
		var src := FileAccess.get_file_as_string(String(path))
		_true("%s 自绘字体走 GameTheme.ui_font()" % String(path).get_file(),
				src.contains("GameTheme.ui_font()") and not src.contains("ThemeDB.fallback_font"))


func _check_panel(settings: Node, music: Node, sfx: Node) -> void:
	settings.call("set_table_skin", "ink")
	settings.call("set_card_skin", "cream")
	settings.call("set_sfx_enabled", true)
	settings.call("set_music_enabled", true)
	settings.call("set_sfx_play_volume", 0.8)
	settings.call("set_sfx_ui_volume", 0.8)

	var panel: Control = load(PANEL_SCRIPT).new()
	panel.name = "SettingsPanel"
	_host.add_child(panel)
	await process_frame

	var buttons := _buttons(panel)
	for id in Skins.table_ids():
		_true("面板缺桌面按钮 %s" % Skins.table_name(id),
				_has_button(buttons, Skins.table_name(id)))
	for id in Skins.card_ids():
		_true("面板缺牌面按钮 %s" % Skins.card_name(id),
				_has_button(buttons, Skins.card_name(id)))
	for want in ["恢复默认", "完成", "关闭"]:
		_true("面板缺按钮 %s" % want, _has_button(buttons, want))

	## 预览必须是真控件：拿真桌布和真牌摆，才算所见即所得。
	_eq("预览里的桌面数量", _nodes_of_class(panel, "TableSurface").size(), 1)
	_eq("预览里的样牌数量", _nodes_of_class(panel, "CardView").size(), 3)

	var checks := _nodes_of_class(panel, "CheckBox")
	_true("面板上音效/音乐开关不足两个", checks.size() >= 2)
	_eq("音乐开关跟着设置", bool(checks[1].get("button_pressed")), true)
	checks[1].emit_signal("toggled", false)
	_eq("关掉开关落到设置", bool(settings.get("music_enabled")), false)
	_eq("关掉开关推到 Music", bool(music.get("enabled")), false)
	checks[1].emit_signal("toggled", true)

	## 三条滑条：出牌音量、按键音量、音乐音量，各写各的键，互不串台。
	var sliders := _nodes_of_class(panel, "HSlider")
	_true("面板上音量滑条不足三条", sliders.size() >= 3)
	sliders[0].value = 0.25
	_near("出牌滑条写进设置", float(settings.get("sfx_play_volume")), 0.25)
	_near("出牌滑条推到 Sfx", float(sfx.get("play_volume")), 0.25)
	_near("出牌滑条不动按键音量", float(settings.get("sfx_ui_volume")), 0.8)
	sliders[1].value = 0.6
	_near("按键滑条写进设置", float(settings.get("sfx_ui_volume")), 0.6)
	_near("按键滑条推到 Sfx", float(sfx.get("ui_volume")), 0.6)
	_near("按键滑条不动出牌音量", float(settings.get("sfx_play_volume")), 0.25)
	## 百分比写在各自那一格的第三列（网格每行四列：开关/占位、滑条、百分比、试听）。
	var grid: Node = sliders[0].get_parent()
	_true("出牌滑条旁边没显示百分比", String(grid.get_child(2).get("text")) == "25%")
	_true("按键滑条旁边没显示百分比", String(grid.get_child(6).get("text")) == "60%")

	## 第四列不是空占位：两档音量各配一颗「试听」，样品音跟着自己那一档走。
	var prev_play := grid.get_child(3) as Button
	var prev_ui := grid.get_child(7) as Button
	_true("出牌音量那一行没有试听按钮", prev_play != null and String(prev_play.text) == "试听")
	_true("按键音量那一行没有试听按钮", prev_ui != null and String(prev_ui.text) == "试听")
	## 音效关着时按试听：先把开关带开再出声。点下去一片安静又不说原因，
	## 玩家只会当成按钮坏了，而那颗开关就在同一列的左手边。
	settings.call("set_sfx_enabled", false)
	prev_play.emit_signal("pressed")
	_eq("按试听把关着的音效打开", bool(settings.get("sfx_enabled")), true)
	_true("出牌那行试听的是 man 这一声", _sfx_heard(sfx).find("man.wav") != -1)
	prev_ui.emit_signal("pressed")
	_true("按键那行试听的是 click 这一声", _sfx_heard(sfx).find("click.wav") != -1)
	_near("试听不改音量", float(settings.get("sfx_play_volume")), 0.25)

	_click(buttons, Skins.table_name("track"))
	await process_frame
	_eq("点桌面按钮换肤", String(settings.get("table_skin")), "track")
	_eq("点桌面按钮同步登记表", Skins.current_table_id(), "track")
	_click(buttons, Skins.card_name("celadon"))
	await process_frame
	_eq("点牌面按钮换肤", String(settings.get("card_skin")), "celadon")
	_eq("点牌面按钮同步登记表", Skins.current_card_id(), "celadon")

	_click(buttons, "恢复默认")
	await process_frame
	_eq("恢复默认回到默认桌面", String(settings.get("table_skin")), Skins.DEFAULT_TABLE)
	_eq("恢复默认回到默认牌面", String(settings.get("card_skin")), Skins.DEFAULT_CARD)
	_true("恢复默认把音乐打开", bool(settings.get("music_enabled")))
	_near("恢复默认把出牌音量带回默认", float(settings.get("sfx_play_volume")), 0.8)
	_near("恢复默认把按键音量带回默认", float(settings.get("sfx_ui_volume")), 0.8)

	_click(buttons, "完成")
	await process_frame
	_true("点完成后面板该释放", not is_instance_valid(panel))


## 键盘 ESC 关闭面板/壳子也要播按键音（跟鼠标点「关闭 / 完成」同一档）。
func _check_keyboard_sfx(sfx: Node) -> void:
	sfx.call("set_enabled", true)
	sfx.call("set_play_volume", 0.8)
	sfx.call("set_ui_volume", 0.8)
	var keypress: Variant = (sfx.get("_streams") as Dictionary).get("keypress")
	var ev := InputEventAction.new()
	ev.action = "ui_cancel"
	ev.pressed = true

	var panel: Control = load(PANEL_SCRIPT).new()
	panel.name = "EscPanelProbe"
	_host.add_child(panel)
	await process_frame
	_eq("设置面板 ESC 播 keypress", _input_stream(sfx, panel, ev), keypress)
	await process_frame
	_eq("设置面板 ESC 后面板释放自己", is_instance_valid(panel), false)

	var codex: Control = load(CODEX_SCRIPT).new()
	codex.name = "EscCodexProbe"
	_host.add_child(codex)
	await process_frame
	_eq("牌义一览 ESC 播 keypress", _input_stream(sfx, codex, ev), keypress)
	await process_frame
	_eq("牌义一览 ESC 后面板释放自己", is_instance_valid(codex), false)

	var hub: Control = load(HUB_SCRIPT).new()
	hub.name = "EscHubProbe"
	_host.add_child(hub)
	await process_frame
	_eq("设置壳子 ESC 播 keypress", _input_stream(sfx, hub, ev), keypress)
	await process_frame
	_eq("设置壳子 ESC 后壳子释放自己", is_instance_valid(hub), false)


## 喂一个事件给节点的 _input，返回 Sfx 第一路播放器拿到的流；没出声返回 null。
func _input_stream(sfx: Node, node: Node, event: InputEvent) -> Variant:
	sfx.call("stop_all")
	var players: Array = sfx.get("_players")
	for p in players:
		(p as Node).set("stream", null)
	sfx.set("_next", 0)
	node.call("_input", event)
	return (players[0] as Node).get("stream")


## 音乐模块：采样可用、循环无缝、WAV 参数正确、未知曲位不炸。
func _check_music(music: Node) -> void:
	for key in ["menu", "battle"]:
		var samples: PackedFloat32Array = music.call("render_samples", key)
		_true("曲位 %s 没渲染出采样" % key, samples.size() > 20000)
		var peak := 0.0
		var bad := 0
		for v in samples:
			if is_nan(v) or is_inf(v):
				bad += 1
			peak = maxf(peak, absf(v))
		_eq("曲位 %s 采样里有 NaN/Inf" % key, bad, 0)
		_true("曲位 %s 整段是静音" % key, peak > 0.01)
		## 循环点接缝：首尾样本差得越少越听不出「咔」。
		var seam := absf(samples[0] - samples[samples.size() - 1])
		_true("曲位 %s 循环点接缝太大：%s / 峰值 %s" % [key, str(seam), str(peak)],
				seam < 0.2 * peak)

		var wav = music.call("build_loop", key)
		_true("曲位 %s 没能打包成 WAV" % key, wav != null)
		if wav != null:
			_eq("曲位 %s 的采样位深" % key, int(wav.format), AudioStreamWAV.FORMAT_16_BITS)
			_eq("曲位 %s 的字节数" % key, wav.data.size(), samples.size() * 2)
			_eq("曲位 %s 的采样率" % key, int(wav.mix_rate), 22050)
			_eq("曲位 %s 不该是立体声" % key, bool(wav.stereo), false)
			_eq("曲位 %s 没开循环" % key, int(wav.loop_mode), AudioStreamWAV.LOOP_FORWARD)
			_eq("曲位 %s 的循环终点" % key, int(wav.loop_end), samples.size())

	var src := String(music.call("track_source", "menu"))
	_true("track_source 返回值不认识：%s" % src, src == "素材" or src == "内置合成")
	_eq("大厅曲换成用户提供的素材", src, "素材")
	var menu_stream = music.call("track_stream", "menu")
	_true("大厅曲加载不出流", menu_stream != null)
	if menu_stream != null:
		_eq("大厅曲没开循环", bool(menu_stream.get("loop")), true)
		_true("大厅曲太短：%s 秒" % str(menu_stream.get_length()), float(menu_stream.get_length()) > 30.0)
	_true("Music 没有点击音效压低方法", music.has_method("duck"))
	_true("未知曲位渲染出东西了",
			(music.call("render_samples", "查无此曲") as PackedFloat32Array).is_empty())
	_eq("未知曲位打包不出 WAV", music.call("build_loop", "查无此曲"), null)

	## 绝境曲（己方只剩一人时顶上那首）走的是随包素材，不是内置合成。
	## 循环一定要在导入侧打开：一段 58 秒的副歌一旦没开循环，放完就是一片安静，
	## 玩家只会以为游戏卡住了。这里连长度一起量，免得哪天换错了文件。
	_eq("绝境曲来源", String(music.call("track_source", "last_stand")), "素材")
	var stand = music.call("track_stream", "last_stand")
	_true("绝境曲加载不出流", stand != null)
	if stand != null:
		_eq("绝境曲没开循环", bool(stand.get("loop")), true)
		_true("绝境曲短得不像一段副歌：%s 秒" % str(stand.get_length()),
				float(stand.get_length()) > 30.0)
	music.call("play_track", "last_stand")
	_eq("能切到绝境曲位", String(music.call("current")), "last_stand")

	## 肉鸽对战曲：用户提供的史诗循环版，必须走素材并打开循环。
	_eq("肉鸽对战曲来源", String(music.call("track_source", "roguelike_battle")), "素材")
	var rl_bgm = music.call("track_stream", "roguelike_battle")
	_true("肉鸽对战曲加载不出流", rl_bgm != null)
	if rl_bgm != null:
		_eq("肉鸽对战曲没开循环", bool(rl_bgm.get("loop")), true)
		_true("肉鸽对战曲短得不像循环版：%s 秒" % str(rl_bgm.get_length()),
				float(rl_bgm.get_length()) > 30.0)

	## 关掉时也要记住玩家想要的曲位，重新打开才接得上。
	music.call("set_enabled", false)
	music.call("play_track", "battle")
	_eq("关着时也记下曲位", String(music.call("current")), "battle")
	music.call("set_enabled", true)
	_eq("重新打开后接上同一曲位", String(music.call("current")), "battle")
	music.call("play_track", "menu")
	_eq("切曲后当前曲位更新", String(music.call("current")), "menu")
	music.call("stop_track")
	_eq("停止后清空曲位", String(music.call("current")), "")
	## 未知曲位只该被拦下，不该把当前播放打断。
	music.call("play_track", "menu")
	music.call("play_track", "查无此曲")
	_eq("未知曲位不改当前曲", String(music.call("current")), "menu")


## 桌面接线：开局切到 battle，外观按钮能盖出面板，换肤不打断对局。
func _check_table(settings: Node, music: Node) -> void:
	var packed := load(GAME_TABLE_SCENE) as PackedScene
	if packed == null:
		_fails.append("桌面场景无法加载")
		return
	var table := packed.instantiate()
	table.call("setup_single_player", "测试谦", "刘备", 2, "identity")
	root.add_child(table)
	await process_frame
	_eq("开局切到对局音乐", String(music.call("current")), "battle")

	var buttons := _buttons(table)
	_true("桌面上有设置按钮", _has_button(buttons, "设置"))
	_click(buttons, "设置")
	await process_frame
	_eq("点设置铺出设置壳子", _nodes_of_class(table, "SettingsHub").size(), 1)

	_click(_buttons(table), "设置")
	await process_frame
	_eq("面板开着时再点不该铺第二层", _nodes_of_class(table, "SettingsHub").size(), 1)

	settings.call("set_card_skin", "celadon")
	await process_frame
	_true("换肤后牌堆还在", table.find_child("DeckPile", true, false) != null)
	_true("换肤后手牌区还在", table.find_child("HandBox", true, false) != null)
	var seats: Dictionary = table.get("_player_rows")
	_eq("换肤后三个角色面板都还在", seats.size(), 3)
	for seat in seats.values():
		_true("换肤后角色面板仍可见", is_instance_valid(seat) and seat.is_visible_in_tree())

	## 「皮肤」按钮：本人立绘换到下一张，重建后牌位仍然挂得住。
	var idx0 := int(HeroData.current_skin_index("刘备"))
	var total := int(HeroData.skin_count("刘备"))
	_click(_buttons(table), "皮肤")
	await process_frame
	_eq("点皮肤换到下一张立绘", int(HeroData.current_skin_index("刘备")), (idx0 + 1) % total)
	_true("换肤后本人立绘还在", _nodes_of_class(table, "HeroPortrait").size() >= 1)
	HeroData.set_current_skin("刘备", idx0)

	table.queue_free()
	await process_frame


func _sample_card(ctype: int) -> Dictionary:
	return {"card_id": 1, "suit": CardData.Suit.SPADES, "number": 7,
			"card_type": ctype, "kind": CardData.BasicKind.ATTACK, "name": "肘"}


func _collect(node: Node, out: Array) -> void:
	out.append(node)
	for c in node.get_children():
		_collect(c, out)


func _buttons(pool: Node) -> Array:
	var out: Array = []
	for n in _collect_into(pool):
		if n is Button:
			out.append(n)
	return out


## 按类名找控件：headless 里 find_children 不可靠，只能自己递归。
func _nodes_of_class(pool: Node, cls: String) -> Array:
	var out: Array = []
	for n in _collect_into(pool):
		if _class_of(n) == cls:
			out.append(n)
	return out


func _collect_into(pool: Node) -> Array:
	var out: Array = []
	_collect(pool, out)
	return out


func _class_of(n: Node) -> String:
	var script = n.get_script()
	if script == null:
		return String(n.get_class())
	var path := String(script.resource_path)
	if path.is_empty():
		return String(n.get_class())
	return path.get_file().get_basename().to_pascal_case()


## 试听到底响没响：无头环境听不见，只看音效池里哪一路被塞进了样品音。
func _sfx_heard(sfx: Node) -> String:
	var out := ""
	for p in (sfx.get("_players") as Array):
		var st: Variant = p.get("stream")
		if st != null:
			out += String((st as Resource).resource_path) + "|"
	return out


func _has_button(buttons: Array, text: String) -> bool:
	for b in buttons:
		if String(b.get("text")) == text:
			return true
	return false


func _click(buttons: Array, text: String) -> void:
	for b in buttons:
		if String(b.get("text")) == text:
			b.emit_signal("pressed")
			return
	_fails.append("想点的按钮不存在：%s" % text)


func _distinct(arr: Array) -> Array:
	var out: Array = []
	for v in arr:
		if not out.has(v):
			out.append(v)
	return out
