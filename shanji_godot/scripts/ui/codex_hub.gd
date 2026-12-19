extends Control
class_name CodexHub

## 图鉴入口：三张闪光的牌（造型参考手牌），牌面中心是图标，牌下方写名称。
## 点哪张进入对应子页：角色图鉴 / 牌意一览 / 事件。

signal chosen(kind: String)

const CARD_W := 172.0
const CARD_H := 232.0
const CELL_W := 220.0
const CELL_H := 318.0
const GAP := 44.0

var _cards: Array[Control] = []


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()


func _build() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var row := HBoxContainer.new()
	row.name = "CodexCards"
	row.add_theme_constant_override("separation", int(GAP))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(row)

	var entries := [
		{"kind": "heroes", "title": "角色图鉴", "en": "PERSONNEL", "icon": "codex",
			"type": "基本", "badge": "鉴", "node": "CodexCardHeroes"},
		{"kind": "cards", "title": "牌意一览", "en": "CARD GUIDE", "icon": "cards",
			"type": "锦囊", "badge": "牌", "node": "CodexCardCards"},
		{"kind": "events", "title": "事件", "en": "FIELD GUIDE", "icon": "events",
			"type": "装备", "badge": "事", "node": "CodexCardEvents"},
	]
	for e in entries:
		var card := CodexFlashCard.new()
		card.name = String(e["node"])
		card.title = String(e["title"])
		card.en = String(e["en"])
		card.icon_kind = String(e["icon"])
		card.card_type = String(e["type"])
		card.badge_text = String(e["badge"])
		card.chosen.connect(func(): chosen.emit(String(e["kind"])))
		row.add_child(card)
		_cards.append(card)


## 三张牌（测试/截图用）。
func cards() -> Array:
	return _cards.duplicate()
