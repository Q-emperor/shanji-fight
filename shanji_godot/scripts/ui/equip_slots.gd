extends Control
class_name EquipSlots

## 装备格使用与手牌相同的 CardView，空槽与废槽单独绘制。
const TILE_W := 33.0
const TILE_H := TILE_W * GameTheme.CARD_H / GameTheme.CARD_W
const GAP := 12.0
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


## 用槽位承接悬停，点击继续传给角色面板。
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
		var tip := _slot_tips[i]
		tip.tooltip_text = _slot_tip(String(SLOT_KEYS[i]), card)
		GameTheme.clear_children_sync(tip)
		if not card.is_empty() and not _disabled.has(SLOT_KEYS[i]):
			var face := CardView.new()
			face.setup(card)
			face.mouse_filter = Control.MOUSE_FILTER_IGNORE
			face.pivot_offset = Vector2.ZERO
			face.scale = Vector2.ONE * (TILE_W / GameTheme.CARD_W)
			tip.add_child(face)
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
		var hidden := card.is_empty() or in_flight.has(int(card.get("card_id", -1)))
		if _slot_tips[i].get_child_count():
			_slot_tips[i].get_child(0).visible = not hidden
		if hidden:
			_draw_empty(rect, String(SLOT_TAG[SLOT_KEYS[i]]))


## 被【卷死各位】废掉的栏：灰底、红「废」，一眼看出这格不能再装。
func _draw_disabled(rect: Rect2) -> void:
	GameTheme.fill_round_rect(self, rect, RADIUS, Color(0.10, 0.07, 0.07, 0.95), 4)
	GameTheme.stroke_round_rect(self, rect.grow(-0.5), RADIUS, Color(0.55, 0.22, 0.22), 1.0, 4)
	_centered("废", rect, 12, Color(0.85, 0.42, 0.40))


func _draw_empty(rect: Rect2, tag: String) -> void:
	GameTheme.fill_round_rect(self, rect, RADIUS, Color(0.075, 0.09, 0.145, 0.92), 4)
	GameTheme.stroke_round_rect(self, rect.grow(-0.5), RADIUS, Color(0.30, 0.32, 0.42), 1.0, 4)
	_centered(tag, rect, 11 if tag.length() <= 2 else 10, Color(0.52, 0.54, 0.66))


func _centered(text: String, rect: Rect2, size: int, color: Color) -> void:
	var f := GameTheme.ui_font()
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(f, Vector2(rect.position.x + (rect.size.x - w) / 2.0,
			rect.position.y + rect.size.y * 0.5 + size * 0.34), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
