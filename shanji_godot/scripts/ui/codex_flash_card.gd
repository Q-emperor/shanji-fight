extends Control
class_name CodexFlashCard

## 图鉴入口的一张牌：牌面沿用对局手牌的画法（纸面渐变 + 类型色边框 +
## 右上角角标 + 左上/右下装饰），中心是线框图标，牌下方写名称。
## 牌面不再做外圈辉光/扫光等闪光特效，保持干净的纸面。
## 扇形排布与悬停抬起/放大由父节点 CodexHub 统一驱动（整张 Control 的
## position / rotation / scale），这里只负责牌面绘制与点击信号。

signal chosen

const CARD_W := 188.0
const CARD_H := 254.0
## 包含牌下方标题的整个控件尺寸。
const CONTROL_W := 236.0
const CONTROL_H := 340.0
const RADIUS := 10.0
const ICON_SIZE := 78.0
## 图鉴入口牌面：按牌类型取用；资源缺失时退回纯纸色渐变。
const FACE_BY_TYPE := {
	"基本": "res://assets/ui/codex_face_heroes.webp",
	"锦囊": "res://assets/ui/codex_face_cards.webp",
	"装备": "res://assets/ui/codex_face_events.webp",
}
## 牌义一览三张牌单独设计的牌面（face_key 优先于 card_type）。
const FACE_BY_KEY := {
	"basic": "res://assets/ui/codex_face_basic.webp",
	"stratagem": "res://assets/ui/codex_face_stratagem.webp",
	"equipment": "res://assets/ui/codex_face_equipment.webp",
}

var title := ""
var en := ""
var icon_kind := "codex"
## 手牌类型主题："基本" / "锦囊" / "装备"，决定纸色、边框与角标配色。
var card_type := "基本"
## 右上角角标文字；空串时用类型主题里的「基/锦/装」。
var badge_text := ""
## 可选：指定独立牌面键（basic / stratagem / equipment），空串时按 card_type 取图鉴牌面。
var face_key := ""

var _hovered := false
var _press := 0.0
var _icon: LobbyIcon
var _face_tex: Texture2D


func _init() -> void:
	custom_minimum_size = Vector2(CONTROL_W, CONTROL_H)
	size = custom_minimum_size
	## 旋转与缩放绕牌面中心，扇形倾斜和悬停放大都从这里起算。
	pivot_offset = Vector2(CONTROL_W * 0.5, CARD_H * 0.5)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	gui_input.connect(_handle_gui_input)


func _theme() -> Dictionary:
	return GameTheme.TYPE_THEME.get(card_type, GameTheme.FALLBACK_THEME)


## 纸色跟手牌同一个算法：皮肤纸色只往类型色偏一点，边框/角标/图标色用类型色。
func _paper() -> Dictionary:
	var skin := Skins.current_card()
	var th := _theme()
	return {
		"top": (skin["top"] as Color).lerp(th["top"], 0.22),
		"bottom": (skin["bottom"] as Color).lerp(th["bottom"], 0.32),
		"border": th["border"],
		"accent": th["accent"],
	}


func _ready() -> void:
	var th := _paper()
	var face_path := String(FACE_BY_KEY.get(face_key, "")) if face_key != "" else ""
	if face_path == "":
		face_path = String(FACE_BY_TYPE.get(card_type, ""))
	if face_path != "" and ResourceLoader.exists(face_path):
		_face_tex = load(face_path) as Texture2D
	_icon = LobbyIcon.new()
	_icon.name = "CodexCardIcon"
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.position = _icon_origin()
	_icon.size = Vector2(ICON_SIZE, ICON_SIZE)
	_icon.setup(icon_kind, (th["accent"] as Color).darkened(0.05))
	add_child(_icon)
	set_process(false)


func _icon_origin() -> Vector2:
	return Vector2((size.x - CodexFlashCard.CARD_W) * 0.5 + (CARD_W - ICON_SIZE) * 0.5,
			(CARD_H - ICON_SIZE) * 0.5)


## 父节点（扇形排布）用它通知悬停状态，驱动悬停描边。
func set_hovered(value: bool) -> void:
	if _hovered != value:
		_hovered = value
		queue_redraw()


func _handle_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		Sfx.play("keypress")
		_press = 1.0
		set_process(true)
		chosen.emit()
		accept_event()


func _process(delta: float) -> void:
	_press = maxf(0.0, _press - delta * 5.0)
	if _press <= 0.0:
		_press = 0.0
		set_process(false)
	queue_redraw()


func _draw() -> void:
	var origin := Vector2((size.x - CARD_W) * 0.5, 0.0)
	var rect := Rect2(origin, Vector2(CARD_W, CARD_H))
	var paper := _paper()
	var paper_top: Color = paper["top"]
	var paper_bottom: Color = paper["bottom"]
	var border: Color = paper["border"]
	var accent: Color = paper["accent"]

	## 纸面：竖向渐变逐行铺（与手牌一致）
	GameTheme.fill_round_rect(self, rect, RADIUS, paper_bottom)
	for y in int(CARD_H):
		var t := float(y) / float(int(CARD_H - 1))
		var span := GameTheme.round_row_span(CARD_W, CARD_H, RADIUS, float(y) + 0.5)
		draw_rect(Rect2(Vector2(origin.x + span.x, origin.y + float(y)),
				Vector2(span.y - span.x, 1.0)), paper_top.lerp(paper_bottom, t), true)

	## 生图牌面（水墨/紫墨/古铜三款，已带圆角透明与金色边饰）。
	if _face_tex != null:
		draw_texture_rect(_face_tex, rect, false, Color(1, 1, 1, 0.97))

	## 左上/右下角装饰（呼应手牌的点数/花色位置）
	_draw_corner_mark(origin + Vector2(20, 22), accent, 1.0)
	_draw_corner_mark(origin + Vector2(CARD_W - 20, CARD_H - 22), accent, -1.0)

	## 右上角类型角标（手牌同款白字彩底）
	var badge_str := badge_text
	if badge_str == "":
		badge_str = String(_theme().get("badge", "牌"))
	var badge := Rect2(origin.x + CARD_W - 34.0, origin.y + 10.0, 24.0, 24.0)
	GameTheme.fill_round_rect(self, badge, 4.0, accent, 5)
	var font := GameTheme.ui_font()
	var bw := font.get_string_size(badge_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	draw_string(font, badge.position + Vector2((24.0 - bw) * 0.5, 17.0), badge_str,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, 0.96))

	## 类型色边框 + 内白描线（手牌同款）
	GameTheme.stroke_round_rect(self, rect.grow(-1.5), RADIUS - 1.5, border, 2.2)
	GameTheme.stroke_round_rect(self, rect.grow(-5.0), RADIUS - 4.5, Color(1, 1, 1, 0.42), 1.0)
	if _hovered:
		GameTheme.stroke_round_rect(self, rect.grow(1.5), RADIUS + 1.5,
				Color((accent as Color).lightened(0.35), 0.9), 2.0)
	if _press > 0.01:
		GameTheme.fill_round_rect(self, rect, RADIUS, Color(1, 1, 1, 0.12 * _press))

	## 牌下方：名称 + 英文小字
	var name_size := 24
	var name_w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x
	var name_pos := Vector2((size.x - name_w) * 0.5, CARD_H + 34.0)
	draw_string(font, name_pos + Vector2(0.0, 2.0), title,
			HORIZONTAL_ALIGNMENT_LEFT, -1, name_size, Color(0.012, 0.020, 0.032, 0.82))
	draw_string(font, name_pos, title,
			HORIZONTAL_ALIGNMENT_LEFT, -1, name_size, GameTheme.TEXT)
	var en_size := 11
	var en_w := font.get_string_size(en, HORIZONTAL_ALIGNMENT_LEFT, -1, en_size).x
	var en_pos := Vector2((size.x - en_w) * 0.5, CARD_H + 55.0)
	draw_string(font, en_pos + Vector2(0.0, 1.4), en,
			HORIZONTAL_ALIGNMENT_LEFT, -1, en_size, Color(0.012, 0.020, 0.032, 0.78))
	draw_string(font, en_pos, en,
			HORIZONTAL_ALIGNMENT_LEFT, -1, en_size, GameTheme.TEXT_DIM)


## 四角的小菱形装饰，pips=1 左上 / -1 右下，呼应手牌角标。
func _draw_corner_mark(pos: Vector2, color: Color, dir: float) -> void:
	var r := 5.0
	var pts := PackedVector2Array([
		pos + Vector2(0, -r), pos + Vector2(r, 0),
		pos + Vector2(0, r), pos + Vector2(-r, 0)])
	draw_colored_polygon(pts, Color(color, 0.8))
	var r2 := 2.0
	draw_colored_polygon(PackedVector2Array([
		pos + Vector2(0, -r2), pos + Vector2(r2, 0),
		pos + Vector2(0, r2), pos + Vector2(-r2, 0)]), Color(1, 1, 1, 0.75))
	if dir < 0.0:
		draw_line(pos + Vector2(9, -8), pos + Vector2(9, 8), Color(color, 0.6), 4.0)
