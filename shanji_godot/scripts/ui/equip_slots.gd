extends Control
class_name EquipSlots

## 装备四槽（武器 / 防具 / +1马 / -1马）：固定四格，有牌画缩略牌面，没牌留槽名。
## 顺序写死成 GameEngine.EQUIP_SLOTS 的顺序，位置本身就说明是哪一格，
## 所以装了牌的格子上不再重复标槽名，只留花色和点数——一眼认得出是哪张牌。
##
## 整条装备栏一次 _draw() 画完：座位行每次刷新都要重建，
## 五个座位 × 四格 × 每格几个控件会把主线程吃掉。

const TILE_W := 47.0
const TILE_H := 27.0
const GAP := 2.0
const RADIUS := 3.0

const SLOT_KEYS: Array[String] = ["weapon", "armor", "horse_plus", "horse_minus"]
const SLOT_TAG := {
	"weapon": "武器",
	"armor": "防具",
	"horse_plus": "+1马",
	"horse_minus": "-1马",
}

var in_flight := {}
var _equip := {}
var _attack_range := 1
var _disabled: Array = []
var _slot_tips: Array[Control] = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(TILE_W * 4.0 + GAP * 3.0, TILE_H)
	_build_slot_tips()


## 每格盖一个透明控件专门吃悬停：牌面还是一次 _draw() 画完，
## 但鼠标停在武器上就只看武器的说明，不会四张牌糊在同一条提示里。
## PASS 而不是 STOP：点击要透过去落到座位上，选目标不能因为摸到装备栏就失灵。
func _build_slot_tips() -> void:
	_slot_tips.clear()
	for i in SLOT_KEYS.size():
		var tip := Control.new()
		tip.name = "Tip_" + String(SLOT_KEYS[i])
		tip.mouse_filter = Control.MOUSE_FILTER_PASS
		tip.position = Vector2(float(i) * (TILE_W + GAP), 0.0)
		tip.size = Vector2(TILE_W, TILE_H)
		add_child(tip)
		_slot_tips.append(tip)


func setup(equip: Dictionary, attack_range: int, disabled: Array = []) -> void:
	_equip = equip
	_attack_range = attack_range
	_disabled = disabled
	tooltip_text = _summary()
	for i in SLOT_KEYS.size():
		var card: Dictionary = _equip.get(SLOT_KEYS[i], {})
		(_slot_tips[i] as Control).tooltip_text = _slot_tip(String(SLOT_KEYS[i]), card)
	queue_redraw()


## 单格悬停文案：装了牌给完整牌义，空槽说清这一格是干什么的。
func _slot_tip(slot: String, card: Dictionary) -> String:
	var tag := String(SLOT_TAG[slot])
	if card.is_empty():
		return "%s：空\n出牌阶段把同类型的装备牌装到这里。" % tag
	return "%s\n%s" % [tag, CardData.describe(card)]


func _summary() -> String:
	var out := ""
	for slot in SLOT_KEYS:
		var card: Dictionary = _equip.get(slot, {})
		if out != "":
			out += "\n"
		out += "%s：%s" % [String(SLOT_TAG[slot]),
				_card_text(card) if not card.is_empty() else "（空）"]
	return out + "\n当前攻击范围 %d" % _attack_range


func _card_text(card: Dictionary) -> String:
	var suit := String(GameTheme.SUIT_NAME.get(int(card.get("suit", 0)), "?"))
	var out := "%s %s%s" % [String(card.get("name", "?")), suit,
			_rank(int(card.get("number", 0)))]
	var range := int(card.get("attack_range", 0))
	if int(card.get("card_type", -1)) == CardData.CardType.EQUIPMENT and range > 0:
		out += "（攻击范围 %d）" % range
	return out


func _rank(number: int) -> String:
	if number == 1:
		return "A"
	return String({11: "J", 12: "Q", 13: "K"}.get(number, str(number)))


func _draw() -> void:
	for i in SLOT_KEYS.size():
		var rect := Rect2(float(i) * (TILE_W + GAP), 0.0, TILE_W, TILE_H)
		var card: Dictionary = _equip.get(SLOT_KEYS[i], {})
		if _disabled.has(SLOT_KEYS[i]):
			_draw_disabled(rect)
			continue
		if card.is_empty() or in_flight.has(int(card.get("card_id", -1))):
			_draw_empty(rect, String(SLOT_TAG[SLOT_KEYS[i]]))
		else:
			_draw_card(rect, card)


## 被【卷死各位】废掉的栏：灰底、红「废」，一眼看出这格不能再装。
func _draw_disabled(rect: Rect2) -> void:
	GameTheme.fill_round_rect(self, rect, RADIUS, Color(0.10, 0.07, 0.07, 0.95), 4)
	GameTheme.stroke_round_rect(self, rect.grow(-0.5), RADIUS, Color(0.55, 0.22, 0.22), 1.0, 4)
	_centered("废", rect, 12, Color(0.85, 0.42, 0.40))


func _draw_empty(rect: Rect2, tag: String) -> void:
	GameTheme.fill_round_rect(self, rect, RADIUS, Color(0.075, 0.09, 0.145, 0.92), 4)
	GameTheme.stroke_round_rect(self, rect.grow(-0.5), RADIUS, Color(0.30, 0.32, 0.42), 1.0, 4)
	_centered(tag, rect, 11 if tag.length() <= 2 else 10, Color(0.52, 0.54, 0.66))


func _draw_card(rect: Rect2, card: Dictionary) -> void:
	var th: Dictionary = GameTheme.TYPE_THEME["装备"]
	var face: Color = (th["top"] as Color).lerp(th["bottom"] as Color, 0.55)
	GameTheme.fill_round_rect(self, rect, RADIUS, face, 4)

	var suit := int(card.get("suit", 0))
	var is_red := suit == CardData.Suit.HEARTS or suit == CardData.Suit.DIAMONDS
	var ink := GameTheme.SUIT_RED if is_red else GameTheme.SUIT_BLACK
	var f := GameTheme.ui_font()

	## 牌名最长五个字（青龙偃月刀），字号跟着字数收，宁可小一点也不出格。
	var name := String(card.get("name", "?"))
	var size := clampi(int((TILE_W - 12.0) / float(maxi(1, name.length()))), 8, 12)
	_centered(name, Rect2(rect.position, Vector2(rect.size.x, rect.size.y - 10.0)),
			size, th["accent"])

	var symbol := String(GameTheme.SUIT_SYMBOL.get(suit, "?"))
	draw_string(f, rect.position + Vector2(4.0, rect.size.y - 3.0), symbol,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink)
	draw_string(f, rect.position + Vector2(rect.size.x - 15.0, rect.size.y - 3.0),
			_rank(int(card.get("number", 1))), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, ink)

	GameTheme.stroke_round_rect(self, rect.grow(-0.5), RADIUS, th["border"], 1.2, 4)
	if int(card.get("attack_range", 0)) > 0:
		## 武器右上角一个金数字＝这把刀够得着几格。
		draw_string(f, rect.position + Vector2(rect.size.x - 12.0, 11.0),
				str(int(card["attack_range"])), HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
				GameTheme.GOLD)


func _centered(text: String, rect: Rect2, size: int, color: Color) -> void:
	var f := GameTheme.ui_font()
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(f, Vector2(rect.position.x + (rect.size.x - w) / 2.0,
			rect.position.y + rect.size.y * 0.5 + size * 0.34), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
