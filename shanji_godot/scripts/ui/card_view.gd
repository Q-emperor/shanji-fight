extends Control
class_name CardView

## 单张卡牌的绘制控件。用 _draw() 直接画，GPU 加速，不走逐像素预渲染。

signal clicked(card_id: int)
signal right_clicked(card_id: int)
## 点到了暂时不能打出的牌：卡牌自己不清楚回合状态，把原因交给桌面去说。
signal blocked(card_id: int)

const W := GameTheme.CARD_W
const H := GameTheme.CARD_H
const RADIUS := 7.0

## 叠放层次用 z_index 而不是 move_to_front：后者会真的改子节点顺序，
## 手牌布局照子节点序摆位置，鼠标扫一遍牌就「随机重新排序」了。
const Z_SELECTED := 1
const Z_HOVER := 2

var card: Dictionary = {}
var selected := false
var playable := true
## 神·薛祺畅开神模式时，这张牌会被当成什么（"peach" / "attack"），空串=按原牌。
var shen_tag := ""

var _bg_color := GameTheme.CARD_BG

## 扇形手牌的静态姿态：绕底边中点倾斜多少弧度、比基准线往下沉多少像素、视觉上左右让开多少像素。
## 只通过 draw_set_transform_matrix 改绘制，不动 Control 的 position/rotation，
## 这样测试里对所有牌 global_position 的断言仍然成立。
var _base_rot := 0.0
var _base_drop := 0.0
var _spread_x := 0.0
var _cur_rot := 0.0
var _cur_drop := 0.0
var _cur_spread := 0.0
var _cur_lift := 0.0
var _cur_scale := 1.0
var _hovered := false
var _glow := 0.0
var _press := 0.0
var _pop := 0.0
var _ripples: Array[float] = []

const RIPPLE_TIME := 0.42


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = Vector2(W, H)
	pivot_offset = Vector2(W / 2.0, H / 2.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(_on_hover_in)
	mouse_exited.connect(_on_hover_out)
	gui_input.connect(_on_gui_input)
	set_process(false)


## 父容器背景色，用于圆角外的遮罩补色。
func set_backdrop(color: Color) -> void:
	if color != _bg_color:
		_bg_color = color
		queue_redraw()


func setup(p_card: Dictionary, p_selected: bool = false, p_playable: bool = true) -> void:
	card = p_card
	selected = p_selected
	playable = p_playable
	## 悬停层次要保住：刷新时鼠标可能还停在这张牌上，不能把 z 压回选中层。
	z_index = Z_HOVER if _hovered else (Z_SELECTED if selected else 0)
	## 悬停即出详细说明：改名过的牌光看牌面猜不出用途，不能逼玩家右键试。
	tooltip_text = CardData.describe(card)
	## 手型光标只给打得出的牌：鼠标一挪就分得清能点与不能点。
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if playable else Control.CURSOR_ARROW
	## 选中/可出状态变化时让姿态平滑过去；状态没变时目标值与当前位置一致，
	## 下一帧就会自己停下，不会重播任何入场动画。
	_kick()
	queue_redraw()


## 神模式：给牌描一圈金边、左下角贴一个「桃/肘」的小签，手牌一眼看出会变成什么。
func set_shen_tag(tag: String) -> void:
	if tag == shen_tag:
		return
	shen_tag = tag
	queue_redraw()


## 扇形手牌摆位：倾斜弧度 / 下沉像素 / 视觉左右偏移，由 _layout_hand 计算。
func set_fan_pose(rot: float, drop: float, spread: float) -> void:
	if is_equal_approx(_base_rot, rot) and is_equal_approx(_base_drop, drop) and is_equal_approx(_spread_x, spread):
		return
	_base_rot = rot
	_base_drop = drop
	_spread_x = spread
	_kick()


## 神模式逐张弹一下用的「顶一下」。
func pop() -> void:
	_pop = 1.0
	_kick()


func _kick() -> void:
	if not card.is_empty():
		set_process(true)


func _target_values() -> Array:
	var rot := _base_rot
	var lift := 0.0
	var scale_t := 1.0
	var glow_t := 0.0
	if _hovered:
		rot = 0.0
		lift = -22.0
		scale_t = 1.12
		glow_t = 0.9
	elif selected:
		rot = 0.0
		lift = -17.0
		scale_t = 1.12
		glow_t = 0.55
	return [rot, _base_drop, _spread_x, lift, scale_t, glow_t]


func _process(delta: float) -> void:
	if card.is_empty():
		set_process(false)
		return
	var tg := _target_values()
	var k := 1.0 - exp(-18.0 * delta)
	_cur_rot = lerpf(_cur_rot, float(tg[0]), k)
	_cur_drop = lerpf(_cur_drop, float(tg[1]), k)
	_cur_spread = lerpf(_cur_spread, float(tg[2]), k)
	_cur_lift = lerpf(_cur_lift, float(tg[3]), k)
	_cur_scale = lerpf(_cur_scale, float(tg[4]), k)
	_glow = lerpf(_glow, float(tg[5]), k)
	_press = maxf(0.0, _press - delta * 6.0)
	_pop = maxf(0.0, _pop - delta * 5.0)
	var i := _ripples.size() - 1
	while i >= 0:
		_ripples[i] += delta / RIPPLE_TIME
		if _ripples[i] >= 1.0:
			_ripples.remove_at(i)
		i -= 1
	queue_redraw()
	var settled := _ripples.is_empty() and _press <= 0.0 and _pop <= 0.0
	settled = settled and absf(_cur_rot - float(tg[0])) < 0.001
	settled = settled and absf(_cur_drop - float(tg[1])) < 0.12
	settled = settled and absf(_cur_spread - float(tg[2])) < 0.12
	settled = settled and absf(_cur_lift - float(tg[3])) < 0.12
	settled = settled and absf(_cur_scale - float(tg[4])) < 0.001
	settled = settled and absf(_glow - float(tg[5])) < 0.01
	if settled:
		set_process(false)


func card_id() -> int:
	return int(card.get("card_id", -1))


func _theme() -> Dictionary:
	match int(card.get("card_type", -1)):
		CardData.CardType.BASIC:
			return GameTheme.TYPE_THEME["基本"]
		CardData.CardType.STRATAGEM:
			return GameTheme.TYPE_THEME["锦囊"]
		CardData.CardType.EQUIPMENT:
			return GameTheme.TYPE_THEME["装备"]
	return GameTheme.FALLBACK_THEME


## 取色集中在这里：纸色/墨色跟皮肤走，类型色带（边框/角标/主色）保留——
## 换肤之后仍要一眼看出这张是基本牌还是锦囊。
func _paper() -> Dictionary:
	var skin := Skins.current_card()
	var th := _theme()
	## 纸色以皮肤为主，只往类型色偏一点点：偏多了三套皮肤看着没区别，
	## 类型靠边框、角标和描边色区分就够。
	return {
			"top": (skin["top"] as Color).lerp(th["top"], 0.22),
			"bottom": (skin["bottom"] as Color).lerp(th["bottom"], 0.32),
			"border": th["border"],
			"badge": th["badge"],
			"accent": th["accent"],
	}


func visual_center() -> Vector2:
	return get_global_transform() * (_pose() * (size / 2.0))


func _pose() -> Transform2D:
	## 扇形倾角/悬停抬起/选中放大/按压缩放都走绘制变换，底边中点作轴。
	var pivot := Vector2(W * 0.5, H)
	var sc := _cur_scale * (1.0 - 0.08 * _press) + 0.14 * _pop
	var xf := Transform2D(0.0, Vector2.ONE, 0.0, pivot + Vector2(_cur_spread, _cur_lift + _cur_drop))
	xf = xf * Transform2D(_cur_rot, Vector2(sc, sc), 0.0, Vector2.ZERO)
	xf = xf * Transform2D(0.0, Vector2.ONE, 0.0, -pivot)
	return xf


func _draw() -> void:
	if card.is_empty():
		return
	draw_set_transform_matrix(_pose())
	var th := _paper()
	var border_col: Color = th["border"]
	var top_col: Color = th["top"]
	var bottom_col: Color = th["bottom"]
	var accent_col: Color = th["accent"]
	var rect := Rect2(Vector2.ZERO, Vector2(W, H))

	# 背景：竖向渐变逐行绘制，行宽按圆角边界裁剪，角落不会露出方角毛刺
	GameTheme.fill_round_rect(self, rect, RADIUS, bottom_col)
	for y in H:
		var t := float(y) / float(maxi(1, H - 1))
		var span := GameTheme.round_row_span(float(W), float(H), RADIUS, float(y) + 0.5)
		draw_rect(Rect2(Vector2(span.x, float(y)), Vector2(span.y - span.x, 1.0)),
				top_col.lerp(bottom_col, t), true)

	var suit := int(card.get("suit", 0))
	var number := int(card.get("number", 1))
	var name := String(card.get("name", ""))
	var variant := CardData.variant_of(card)
	var is_red := suit == CardData.Suit.HEARTS or suit == CardData.Suit.DIAMONDS
	var ink := _ink(is_red)
	var symbol := String(GameTheme.SUIT_SYMBOL.get(suit, "?"))

	# 左上角：点数 + 花色。牌只有 78 宽，角上的数字是玩家扫手牌时唯一在读的东西，
	# 字号往大给一档，宁可占掉一点边距，也别让人凑近看花色。
	draw_string(_font(15), Vector2(6, 21), _rank_label(number),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, ink)
	draw_string(_font(17), Vector2(6, 39), symbol,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 17, ink)

	# 右上角类型角标
	var badge := Rect2(W - 23, 6, 17, 17)
	GameTheme.fill_round_rect(self, badge, 3.0, accent_col, 4)
	draw_string(_font(12), badge.position + Vector2(2.5, 13.5), String(th["badge"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.95))

	## 神模式的金框与转换签画在牌面内容之前，不挡点数与牌名。
	if shen_tag != "":
		## 神模式贴图：整张牌罩一层暖金、描两圈发光边、左下角贴「桃/肘」金签，
		## 和普通手牌一眼分开——不用读牌名也知道这张按神模式会变成什么。
		var gold := Color(1.0, 0.84, 0.32)
		draw_rect(rect, Color(1.0, 0.82, 0.34, 0.34), true)
		draw_rect(rect.grow(2.0), Color(gold, 0.30), false, 4.0)
		draw_rect(rect.grow(-0.5), Color(gold, 0.55), false, 4.0)
		draw_rect(rect.grow(-2.5), Color(1.0, 0.93, 0.62), false, 2.0)
		var chip_text := "桃"
		match shen_tag:
			"attack": chip_text = "肘"
			"dodge": chip_text = "闪"
			"nullification": chip_text = "无懈"
		var chip := Rect2(3, H - 30, 40 if shen_tag == "nullification" else 26, 24)
		GameTheme.fill_round_rect(self, chip, 5.0, gold, 4)
		draw_string(_font(17), chip.position + Vector2(6, 18), chip_text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.12, 0.08, 0.02))

	_draw_card_name(name, accent_col, variant)

	# 右下角花色
	draw_string(_font(16), Vector2(W - 22, H - 8), symbol,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, ink)

	# 边框
	var border := border_col
	if selected:
		border = GameTheme.GOLD
	elif not playable:
		border = Color(0.45, 0.45, 0.5)
	GameTheme.stroke_round_rect(self, rect.grow(-1.0), RADIUS - 1.0, border, 2.0)

	if selected:
		GameTheme.stroke_round_rect(self, rect.grow(-2.5), RADIUS, Color(GameTheme.GOLD, 0.9), 2.5)
		GameTheme.stroke_round_rect(self, rect.grow(3.0), RADIUS + 3.0, Color(GameTheme.GOLD, 0.28), 2.0)

	if not playable:
		GameTheme.fill_round_rect(self, rect, RADIUS, Color(0.12, 0.12, 0.16, 0.5))

	## 蓝白辉光与圆环动效同色系：悬停/选中时外圈发光，按下时扩散一圈波纹。
	var glow := GameTheme.FX_GLOW
	if _glow > 0.01:
		GameTheme.stroke_round_rect(self, rect.grow(2.0), RADIUS + 2.0,
				Color(glow.lightened(0.35), 0.55 * _glow), 2.0)
		GameTheme.stroke_round_rect(self, rect.grow(5.0), RADIUS + 5.0,
				Color(glow, 0.24 * _glow), 2.5)
	for t in _ripples:
		var p := clampf(t, 0.0, 1.0)
		var grow_px := 4.0 + 22.0 * p
		var fade := (1.0 - p) * (1.0 - p)
		GameTheme.stroke_round_rect(self, rect.grow(grow_px), RADIUS + grow_px,
				Color(glow.lightened(0.25), 0.6 * fade), 2.2)


func _rank_label(number: int) -> String:
	if number == 1:
		return "A"
	return String({11: "J", 12: "Q", 13: "K"}.get(number, str(number)))


## 墨色也归皮肤管：红黑分开登记，换肤后花色卡的对比度仍要各自成立。
func _ink(is_red: bool) -> Color:
	var skin := Skins.current_card()
	return skin["ink_red"] if is_red else skin["ink_dark"]


## 牌名占牌面中间那一块。字号先按牌高估，再拿实测宽度往牌框里收：
## 汉字不是等宽的，旧写法给两个字固定 44 号，算出来 88px 比 78 宽的牌还宽，
## 「音乐」「垫脚」就是这么把左右边框压没的。
func _draw_card_name(name: String, accent: Color, variant: String = "") -> void:
	var n := name.length()
	if n == 0:
		return

	if n <= 2:
		## 学科【肘】把大字稍缩小上移，在正下方留给「文 / 理 / 体」小字；
		## 小字水平居中，避开右下角花色与左下角神模式签。
		var size := int(H * (0.35 if variant != "" else 0.40))
		var tw := _text_w(name, size)
		if tw > W - 14.0:
			size = maxi(12, int(float(size) * (W - 14.0) / tw))
			tw = _text_w(name, size)
		var baseline := H * (0.55 if variant != "" else 0.62) + size * 0.30
		draw_string(_font(size), Vector2((W - tw) / 2.0, baseline), name,
				HORIZONTAL_ALIGNMENT_LEFT, -1, size, accent)
		if variant != "":
			var v_size := 18
			var vw := _text_w(variant, v_size)
			draw_string(_font(v_size), Vector2((W - vw) / 2.0, H - 9.0), variant,
					HORIZONTAL_ALIGNMENT_LEFT, -1, v_size, accent)
		return

	# 长牌名竖排：一格一个字，字号受牌宽和可用高度两头夹
	var size := clampi(int(min(W * 0.44, (H * 0.66) / float(n))), 12, 28)
	var widest := 0.0
	for ch in name:
		widest = maxf(widest, _text_w(String(ch), size))
	if widest > W - 10.0:
		size = maxi(11, int(float(size) * (W - 10.0) / widest))
	var f := _font(size)
	var y := (H - size * n) / 2.0 + size * 0.85
	for ch in name:
		var cw := f.get_string_size(String(ch), HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		draw_string(f, Vector2((W - cw) / 2.0, y), String(ch),
				HORIZONTAL_ALIGNMENT_LEFT, -1, size, accent)
		y += size


func _text_w(text: String, size: int) -> float:
	return _font(size).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func _font(size: int) -> Font:
	return GameTheme.ui_font()


func _on_hover_in() -> void:
	_hovered = true
	z_index = Z_HOVER
	_kick()


func _on_hover_out() -> void:
	_hovered = false
	z_index = Z_SELECTED if selected else 0
	_kick()


func _press_fx() -> void:
	_press = 1.0
	_ripples.append(0.0)
	_kick()


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				## 只发 clicked：这版 Godot 的 InputEventMouseButton 没有 click_count，
				## 读它会让整次按下当场报错、一个信号也发不出去。双击由桌面掐表。
				_press_fx()
				if not playable:
					blocked.emit(card_id())
				else:
					clicked.emit(card_id())
			MOUSE_BUTTON_RIGHT:
				## 查牌不受回合限制：暂时打不出的牌也总得让人看清牌面。
				_press_fx()
				right_clicked.emit(card_id())
