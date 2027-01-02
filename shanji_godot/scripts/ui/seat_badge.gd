extends Panel
class_name SeatBadge

## 桌面座位牌：把「谁坐哪个方位、还剩几点体力、手里几张牌」摆进桌面本身。
## 左侧名册是一次看一个人的详情，这一圈要的是全局视野 —— 抬头就知道谁在我
## 下家、谁隔着三个人，不用在一列文字里重建座位关系。
## 点击等于点同名座位行：选目标、确认自用锦囊都走那条通路。

signal pressed_seat(pid: String, event: InputEvent)
## 右下角那颗「?」：弹出这张牌位对应武将的介绍（和图鉴同一份数据）。
signal info_pressed(pid: String)

const BG := Color(0.055, 0.075, 0.13, 0.90)
const EDGE := Color(0.34, 0.37, 0.50)
const EDGE_MARK := Color(0.86, 0.36, 0.30)
## 140 是「方位 + 手牌 + 距离」一行念完的下限：再窄就要把「距 2 太远」顶出省略号。
## 62 是三行字加上下留白的实际高度：桌面按这个尺寸摆，牌子才不会自己长高。
const WIDE := Vector2(140, 62)
## 内容与边框之间的留白，跟样式边那份 set_content_margin 是同一个数。
const PAD := Vector2(7, 4)
## 珠子和数字之间的距离，跟 HpRow 那份 separation 是同一个数。
const HP_GAP := 5
## 色块和名字之间的距离，跟 TitleRow 那份 separation 是同一个数。
const CHIP_GAP := 4

var pid := ""

var _chips: HBoxContainer
var _title: Label
var _orbs: HpOrbs
var _hp_text: Label
var _sub: Label
var _current := false
var _marked := false
var _frame_key := ""
var _min := WIDE
var _name_part := ""
var _hero_part := ""

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = WIDE
	## 挤到 8 家时牌宽会收到比名字还窄，溢出的一截裁掉，别画到邻座脸上去。
	clip_contents = true
	gui_input.connect(_on_gui_input)

	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 1)
	## 用 Panel 而不是 PanelContainer：容器类会拿子节点的最小尺寸当自己的下限，
	## 于是「桌面给了 90 宽、牌子自己长成 120」，一圈全歪。Panel 听覆写的话，
	## 内容区就按样式边的留白手工框出来，窄了让名字走省略号。
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = PAD.x
	box.offset_top = PAD.y
	box.offset_right = -PAD.x
	box.offset_bottom = -PAD.y
	add_child(box)

	var title_row := HBoxContainer.new()
	title_row.name = "TitleRow"
	title_row.add_theme_constant_override("separation", CHIP_GAP)
	box.add_child(title_row)

	_chips = HBoxContainer.new()
	_chips.name = "Chips"
	_chips.add_theme_constant_override("separation", 2)
	title_row.add_child(_chips)

	_title = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT)
	_title.name = "Title"
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(_title)

	var hp_row := HBoxContainer.new()
	hp_row.name = "HpRow"
	hp_row.add_theme_constant_override("separation", HP_GAP)
	box.add_child(hp_row)

	_orbs = HpOrbs.new()
	_orbs.name = "HpOrbs"
	_orbs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(_orbs)

	_hp_text = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_hp_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(_hp_text)

	_sub = GameTheme.label("", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	_sub.name = "Sub"
	_sub.clip_text = true
	_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(_sub)

	## 右下角的「?」独立成按钮：点牌位是「选他当目标」，点这里只是看介绍，
	## 两个动作不能挤同一次点击，所以按钮自己吃掉鼠标事件。
	var info := Button.new()
	info.name = "InfoBtn"
	info.text = "?"
	info.flat = true
	info.tooltip_text = "查看武将介绍"
	info.focus_mode = Control.FOCUS_NONE
	info.add_theme_font_size_override("font_size", 10)
	info.add_theme_color_override("font_color", GameTheme.TEXT_DIM)
	info.add_theme_color_override("font_hover_color", GameTheme.GOLD)
	info.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	info.offset_left = -17
	info.offset_top = -17
	info.offset_right = -2
	info.offset_bottom = -2
	info.pressed.connect(func(): info_pressed.emit(pid))
	add_child(info)


## 内容一次写完：桌面每动一下都会刷新，牌面上只留最需要秒读的四件事。
func setup(info: Dictionary, relation: String, distance: String) -> void:
	pid = String(info.get("player_id", ""))
	var alive := bool(info.get("is_alive", true))
	var dying := bool(info.get("is_dying", false))
	var hp := int(info.get("hp", 0))
	var max_hp := int(info.get("max_hp", 1))
	var role := String(info.get("role", ""))
	var hero_name := String(info.get("hero_name", ""))

	_name_part = String(info.get("name", pid))
	_hero_part = hero_name
	_title.text = _full_title()
	_orbs.setup(hp, max_hp, not alive, role == "主公")
	_hp_text.text = "阵亡" if not alive \
			else ("%d/%d ⚠" % [hp, max_hp] if dying else "%d/%d" % [hp, max_hp])
	_hp_text.add_theme_color_override("font_color",
			GameTheme.SUIT_RED if (not alive or dying or hp <= 1) else GameTheme.TEXT_DIM)
	_sub.text = _sub_text(info, relation, distance)
	_fill_chips(info, role)

	_current = bool(info.get("is_current", false))
	_title.add_theme_color_override("font_color", GameTheme.GOLD if _current else GameTheme.TEXT)
	modulate.a = 0.42 if not alive else 1.0
	_apply_frame()


## 桌面说了算的尺寸。
## 默认不覆写的话，PanelContainer 的最小尺寸跟着名字长度走：桌面让它 90 宽，
## 它自己长成 120，一圈牌子就会互相压住、中线也跟着偏。
## 覆写之后牌宽是硬约束，名字长了就走省略号，座位排布量出来的间距才作数。
func fit(w: float, h: float) -> void:
	_min = Vector2(w, h)
	custom_minimum_size = _min
	update_minimum_size()
	_fit_title(w)
	_fit_hp_row(w)


func _full_title() -> String:
	return _name_part + ("·" + _hero_part if _hero_part != "" else "")


## 名字和武将名一起塞不下的时候，先扔武将名，保住「谁是谁」：
## 一圈七张牌全被省略成「机器人…」，桌上就再也分不出下家和对家了。
## 名册那一行和悬停提示里两份都在，牌面这一格只要认得人。
func _fit_title(w: float) -> void:
	_title.text = _full_title()
	if _hero_part == "":
		return
	var chips_w := _chips.get_combined_minimum_size().x
	if chips_w > 0.0:
		chips_w += CHIP_GAP
	if _text_w(_title) + chips_w <= w - PAD.x * 2.0 - _border_w() * 2.0:
		return
	_title.text = _name_part


## Label 开了 clip_text 之后最小尺寸不再跟着文字长度走（这正是它能出省略号的原因），
## 所以「这一行字到底多宽」只能按字体自己量，问 get_combined_minimum_size 会量到 0。
func _text_w(lbl: Label) -> float:
	var f := lbl.get_theme_font("font")
	if f == null:
		return 0.0
	return f.get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			lbl.get_theme_font_size("font_size")).x


## 体力那一行是横排：珠子不会省略号，数字也不会，宽度一不够就被 clip_contents 从
## 「4/5」中间切一刀，看着像渲染坏了。所以量着桌面给的牌宽分三档让位：
## 标准珠 + 数字 → 收紧一档的珠子 + 数字 → 只留数字（名字和小字自己有省略号）。
## 每次刷新都会走到这里，三档都是幂等的，不会来回抖。
func _fit_hp_row(w: float) -> void:
	var room := w - PAD.x * 2.0 - _border_w() * 2.0
	var text_w := _hp_text.get_combined_minimum_size().x
	_orbs.set_narrow(false)
	_orbs.visible = true
	_hp_text.visible = true
	if room >= _orbs.needed_width() + HP_GAP + text_w:
		return
	_orbs.set_narrow(true)
	if room >= _orbs.needed_width() + HP_GAP + text_w:
		return
	if room >= _orbs.needed_width():
		_hp_text.visible = false
		return
	_orbs.visible = false


func _get_minimum_size() -> Vector2:
	return _min


func set_marked(v: bool) -> void:
	if v == _marked:
		return
	_marked = v
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if v else Control.CURSOR_ARROW
	_apply_frame()
	## 描边从 1 变 2，能用的宽度少 2 像素：不重量的话瞄准那一瞬间数字会切错。
	_fit_hp_row(_min.x)


## 小字那一行：方位、距离、判定区、手牌数，全部压成一串。
## 顺序按「先看能不能打到他、再看他头上挂着什么、最后数他手里几张」排，
## 真挤不下的时候被省略号吃掉的是手牌数——左侧名册里那份是全文。
func _sub_text(info: Dictionary, relation: String, distance: String) -> String:
	var parts: Array[String] = []
	if relation != "":
		parts.append(relation)
	if distance != "":
		parts.append(distance)
	var judge: Array = info.get("judge_area", []) as Array
	if not judge.is_empty():
		var names := ""
		for c in judge:
			names += ("、" if names != "" else "") + String((c as Dictionary).get("name", "?"))
		parts.append("判" + names)
	var count := int(info.get("hand_count", 0))
	parts.append("手牌 %d" % count if parts.is_empty() else "手%d" % count)
	return "·".join(parts)


## 队色 / 身份各一个字钉在名字前面，跟左侧名册一套语言。
## 只有 2V2 会给 team 赋值，身份局和大乱斗这里恒为 -1，不会多冒出色块。
## 联机多人身份局里别人的身份是 "??"，那种情况钉个灰问号：
## 「藏着」和「这局没身份」得一眼分得开。
func _fill_chips(info: Dictionary, role: String) -> void:
	GameTheme.clear_children_sync(_chips)
	var team := int(info.get("team", -1))
	var names: Array = GameEngine.TEAM_NAMES
	if team >= 0 and team < names.size():
		_chips.add_child(_chip(String(names[team]).substr(0, 1),
				GameTheme.TEAM_COLOR.get(team, GameTheme.ACCENT2)))
	if role != "":
		var badge := GameTheme.label(role.substr(0, 1), 10, Color("#0d1220"))
		badge.name = "RoleChip"
		var style := StyleBoxFlat.new()
		style.bg_color = GameTheme.ROLE_COLOR.get(role, GameTheme.TEXT_DIM)
		style.set_corner_radius_all(3)
		style.content_margin_left = 3
		style.content_margin_right = 3
		badge.add_theme_stylebox_override("normal", style)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_chips.add_child(badge)
	## 中途退出、正由 AI 代打的座位钉一个「托」字：观战的人一眼看出哪把椅子空着，
	## 点它的接管按钮就能上桌接着打。
	if bool(info.get("ai_controlled", false)):
		_chips.add_child(_chip("托", GameTheme.ACCENT2))


func _chip(text: String, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", color)
	## 桌布是深色花纹，字不带描边就会被花纹吃掉。
	lbl.add_theme_constant_override("outline_size", 3)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	return lbl


## 回合中 = 金框，被圈成目标 = 红框，其余一圈灰边足够。
## 每次刷新都会走到这里，所以用样式串去重，免得白建 StyleBoxFlat。
func _border_w() -> float:
	return 3.0 if _current else (2.0 if _marked else 1.0)


func _apply_frame() -> void:
	var key := "c%d|m%d" % [1 if _current else 0, 1 if _marked else 0]
	if key == _frame_key:
		return
	_frame_key = key

	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	sb.border_color = GameTheme.GOLD if _current else (EDGE_MARK if _marked else EDGE)
	sb.set_border_width_all(int(_border_w()))
	add_theme_stylebox_override("panel", sb)


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		pressed_seat.emit(pid, event)
