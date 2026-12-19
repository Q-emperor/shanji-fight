extends Control
class_name CodexFlashCard

## 图鉴入口的一张闪光牌：牌面画成手牌那种圆角纸卡，中心是线框图标，
## 牌下方写名称；外圈蓝白辉光呼吸，牌面有一道斜向扫光。

signal chosen

const CARD_W := 172.0
const CARD_H := 232.0
const RADIUS := 10.0
const HOVER_LIFT := 6.0

var title := ""
var en := ""
var icon_kind := "codex"

var _hovered := false
var _lift := 0.0
var _t := 0.0
var _press := 0.0
var _icon: LobbyIcon


func _init() -> void:
	custom_minimum_size = Vector2(220.0, 318.0)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(func(): _hovered = true)
	mouse_exited.connect(func(): _hovered = false)
	gui_input.connect(_handle_gui_input)


func _ready() -> void:
	_icon = LobbyIcon.new()
	_icon.name = "CodexCardIcon"
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.position = Vector2((size.x - CARD_W) * 0.5 + (CARD_W - 70.0) * 0.5,
			(CARD_H - 70.0) * 0.5)
	_icon.size = Vector2(70, 70)
	_icon.setup(icon_kind, Color(0.20, 0.34, 0.46, 0.96))
	add_child(_icon)
	set_process(true)


func _handle_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		Sfx.play("keypress")
		_press = 1.0
		chosen.emit()
		accept_event()


func _process(delta: float) -> void:
	_t += delta
	var k := 1.0 - exp(-14.0 * delta)
	_lift = lerpf(_lift, (-HOVER_LIFT if _hovered else 0.0), k)
	_press = maxf(0.0, _press - delta * 5.0)
	_icon.position.y = (CARD_H - 70.0) * 0.5 + _lift
	_icon.modulate.a = 1.0
	queue_redraw()


func _draw() -> void:
	var origin := Vector2((size.x - CARD_W) * 0.5, _lift)
	var rect := Rect2(origin, Vector2(CARD_W, CARD_H))
	var skin := Skins.current_card()
	var paper_top: Color = (skin["top"] as Color).lerp(Color(0.96, 0.93, 0.84), 0.35)
	var paper_bottom: Color = (skin["bottom"] as Color).lerp(Color(0.80, 0.82, 0.86), 0.35)
	var accent := Color(0.24, 0.46, 0.62)
	var glow := GameTheme.FX_GLOW
	var breath := 0.55 + 0.45 * sin(_t * 2.1)

	## 外圈蓝白辉光：呼吸 + 悬停增强
	var glow_a := (0.38 + 0.22 * breath) * (1.25 if _hovered else 1.0)
	GameTheme.stroke_round_rect(self, rect.grow(5.0), RADIUS + 5.0, Color(glow, 0.30 * glow_a), 2.5)
	GameTheme.stroke_round_rect(self, rect.grow(9.0), RADIUS + 9.0, Color(glow, 0.14 * glow_a), 3.0)

	## 纸面：竖向渐变逐行铺
	GameTheme.fill_round_rect(self, rect, RADIUS, paper_bottom)
	for y in int(CARD_H):
		var t := float(y) / float(int(CARD_H - 1))
		var span := GameTheme.round_row_span(CARD_W, CARD_H, RADIUS, float(y) + 0.5)
		draw_rect(Rect2(Vector2(origin.x + span.x, origin.y + float(y)),
				Vector2(span.y - span.x, 1.0)), paper_top.lerp(paper_bottom, t), true)

	## 左上/右下对角装饰（呼应手牌的点数/花色位置）
	draw_circle(origin + Vector2(18, 18), 3.2, Color(accent, 0.75))
	draw_circle(origin + Vector2(CARD_W - 18, CARD_H - 18), 3.2, Color(accent, 0.75))
	## 中心柔光圆
	var center := origin + Vector2(CARD_W * 0.5, CARD_H * 0.5)
	draw_circle(center, 62.0, Color(glow, 0.07 + 0.05 * breath))

	## 斜向扫光：一条淡白斜带从左到右循环扫过，遇到悬停更亮
	var sweep := fposmod(_t * 0.55, 1.0)
	var band_x := lerpf(-CARD_W * 0.6, CARD_W * 1.6, sweep)
	var half := 26.0
	var cols := PackedColorArray([
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.14 if _hovered else 0.09),
		Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0)])
	draw_polygon(PackedVector2Array([
		origin + Vector2(band_x - half, 0), origin + Vector2(band_x, 0),
		origin + Vector2(band_x - half + 70.0, CARD_H), origin + Vector2(band_x - half * 2.0 + 70.0, CARD_H)]),
		cols)

	## 边框 + 内描线
	GameTheme.stroke_round_rect(self, rect.grow(-1.5), RADIUS - 1.5, Color(accent, 0.9), 2.0)
	GameTheme.stroke_round_rect(self, rect.grow(-4.5), RADIUS - 4.0, Color(1, 1, 1, 0.35), 1.0)
	if _hovered:
		GameTheme.stroke_round_rect(self, rect.grow(1.5), RADIUS + 1.5, Color(glow.lightened(0.3), 0.85), 2.0)
	if _press > 0.01:
		GameTheme.fill_round_rect(self, rect, RADIUS, Color(1, 1, 1, 0.12 * _press))

	## 牌下方：名称 + 英文小字
	var font := GameTheme.ui_font()
	var name_size := 22
	var name_w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x
	draw_string(font, Vector2((size.x - name_w) * 0.5, _lift + CARD_H + 34.0), title,
			HORIZONTAL_ALIGNMENT_LEFT, -1, name_size, GameTheme.TEXT)
	var en_size := 11
	var en_w := font.get_string_size(en, HORIZONTAL_ALIGNMENT_LEFT, -1, en_size).x
	draw_string(font, Vector2((size.x - en_w) * 0.5, _lift + CARD_H + 54.0), en,
			HORIZONTAL_ALIGNMENT_LEFT, -1, en_size, GameTheme.TEXT_DIM)
