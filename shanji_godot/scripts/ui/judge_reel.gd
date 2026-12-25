extends Control
## 判定滚轮只读取判定时钟和真实花色，不抽牌、不自行结算。
const REEL_SIZE := Vector2(36, 73)
const PITCH := 24.0
const ORDER := [CardData.Suit.SPADES, CardData.Suit.HEARTS, CardData.Suit.CLUBS, CardData.Suit.DIAMONDS]
var _position := 0.0
var stopped := false
var center_suit := -1


func _init() -> void:
	name = "JudgeReel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	size = REEL_SIZE
	hide()


func sync(suit: int, elapsed: float) -> void:
	var target := ORDER.find(suit)
	if target < 0:
		hide()
		return
	var progress := clampf(elapsed / GameEngine.JUDGE_SPIN_SEC, 0.0, 1.0)
	# 三圈后对准结果，二次缓出使速度连续降至零。
	_position = (3 * ORDER.size() + target) * progress * (2.0 - progress)
	center_suit = ORDER[roundi(_position) % ORDER.size()]
	stopped = progress >= 1.0
	show()
	queue_redraw()


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	var mid := size * 0.5
	var gold := Color("#ffda68") if stopped else Color("#b39961")
	GameTheme.fill_round_rect(self, box, 5, Color("#181615"), 5)
	GameTheme.fill_round_rect(self, box.grow(-2), 4, Color("#d1c6af"), 5)
	var band := Rect2(2, mid.y - 13, size.x - 4, 26)
	draw_rect(band, Color("#fff0b8") if stopped else Color("#fff9ed"))
	var font := GameTheme.ui_font()
	var first := floori(_position)
	for i in range(first - 1, first + 3):
		var dy := (i - _position) * PITCH
		var weight := clampf(1.0 - absf(dy) / PITCH, 0.0, 1.0)
		var suit: int = ORDER[posmod(i, ORDER.size())]
		var ink := Color("#c32238") if CardData.suit_color(suit) == "red" else Color("#1b1a20")
		ink.a = lerpf(0.52, 1.0, weight)
		var px := roundi(lerpf(15, 24, weight))
		var baseline := mid.y + dy + (font.get_ascent(px) - font.get_descent(px)) * 0.5
		draw_string(font, Vector2(0, roundf(baseline)), str(GameTheme.SUIT_SYMBOL[suit]),
				HORIZONTAL_ALIGNMENT_CENTER, size.x, px, ink)
	for y in [band.position.y, band.end.y]:
		draw_line(Vector2(2, y), Vector2(size.x - 2, y), gold, 1)
	for side: int in [-1, 1]:
		var x := mid.x + side * (mid.x - 1)
		draw_colored_polygon(PackedVector2Array([Vector2(x, mid.y - 4),
				Vector2(x - side * 5, mid.y), Vector2(x, mid.y + 4)]), gold)
	GameTheme.stroke_round_rect(self, box.grow(-1), 5, gold, 1.5, 5)
