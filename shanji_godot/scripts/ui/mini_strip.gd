## 贴在座位两侧的迷你牌条：装备画在远离桌面中心的一侧，判定区的牌画在靠近中心的一侧。
## 只画真有的牌（空格子不上桌），桌面那一圈本来就窄。
extends Control
class_name MiniStrip

const TILE_W := 40.0
const TILE_H := 22.0
const GAP := 2.0
const RADIUS := 3.0

var in_flight := {}
var _cards: Array = []
var _kind := "装备"
var _caption := ""


func setup(cards: Array, kind: String, caption: String) -> void:
	_cards = cards
	_kind = kind
	_caption = caption
	custom_minimum_size = Vector2(_width(), TILE_H)
	size = custom_minimum_size
	tooltip_text = _summary()
	queue_redraw()


func _width() -> float:
	var n := maxi(1, _cards.size())
	return n * TILE_W + (n - 1) * GAP


## 牌面本身按装备/锦囊各自的主题色铺底，一眼分得出这两条各是什么。
func _draw() -> void:
	var th: Dictionary = GameTheme.TYPE_THEME.get(_kind, GameTheme.TYPE_THEME["装备"])
	var face: Color = (th["top"] as Color).lerp(th["bottom"] as Color, 0.55)
	var f := GameTheme.ui_font()
	if _cards.is_empty() or (_cards.size() == 1 and in_flight.has(int(_cards[0].get("card_id", -1)))):
		## 一条空槽：说清这一格是留给什么的，不然玩家会以为渲染漏了一块。
		var empty := Rect2(0.0, 0.0, TILE_W, TILE_H)
		GameTheme.fill_round_rect(self, empty, RADIUS, Color(0.075, 0.09, 0.145, 0.92), 4)
		GameTheme.stroke_round_rect(self, empty.grow(-0.5), RADIUS, Color(0.30, 0.32, 0.42), 1.0, 4)
		_centered(_caption, empty, 9, Color(0.52, 0.54, 0.66))
		return
	for i in _cards.size():
		var rect := Rect2(float(i) * (TILE_W + GAP), 0.0, TILE_W, TILE_H)
		var card: Dictionary = _cards[i]
		if in_flight.has(int(card.get("card_id", -1))):
			continue
		GameTheme.fill_round_rect(self, rect, RADIUS, face, 4)
		var name := String(card.get("name", "?"))
		_centered(name, Rect2(rect.position, Vector2(rect.size.x, rect.size.y - 9.0)),
				clampi(int((TILE_W - 8.0) / float(maxi(1, name.length()))), 8, 11), th["accent"])
		var suit := int(card.get("suit", 0))
		var is_red := suit == CardData.Suit.HEARTS or suit == CardData.Suit.DIAMONDS
		var ink := GameTheme.SUIT_RED if is_red else GameTheme.SUIT_BLACK
		draw_string(f, rect.position + Vector2(3.0, rect.size.y - 2.0),
				String(GameTheme.SUIT_SYMBOL.get(suit, "?")),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink)
		draw_string(f, rect.position + Vector2(rect.size.x - 14.0, rect.size.y - 2.0),
				_rank(int(card.get("number", 1))), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink)
		GameTheme.stroke_round_rect(self, rect.grow(-0.5), RADIUS, th["border"], 1.2, 4)
		if int(card.get("attack_range", 0)) > 0:
			## 武器右上角那个金数字＝这把刀够得着几格。
			draw_string(f, rect.position + Vector2(rect.size.x - 11.0, 10.0),
					str(int(card["attack_range"])), HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
					GameTheme.GOLD)


func _centered(text: String, rect: Rect2, size: int, color: Color) -> void:
	var f := GameTheme.ui_font()
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(f, Vector2(rect.position.x + (rect.size.x - w) / 2.0,
			rect.position.y + rect.size.y * 0.5 + size * 0.34), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _rank(number: int) -> String:
	if number == 1:
		return "A"
	return String({11: "J", 12: "Q", 13: "K"}.get(number, str(number)))


func _summary() -> String:
	if _cards.is_empty():
		return "%s：空" % _caption
	var out := ""
	for raw in _cards:
		var card: Dictionary = raw
		if out != "":
			out += "\n"
		out += CardData.describe(card)
	return out
