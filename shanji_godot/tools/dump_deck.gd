extends SceneTree

## 打印 / 导出牌堆构成，用于和 Python 版 create_deck 对账。
## godot --headless --path . --script res://tools/dump_deck.gd
## 产出 res://tools/deck_godot.txt，每行「牌名|花色|点数」，按字典序排列。

const OUT := "res://tools/deck_godot.txt"


func _initialize() -> void:
	var deck := CardData.create_deck()
	var lines: Array[String] = []
	for card in deck:
		lines.append("%s|%s|%d" % [String(card.get("name", "")),
				_suit_name(int(card.get("suit", 0))), int(card.get("number", 0))])
	lines.sort()
	print("TOTAL %d" % deck.size())
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	quit()


func _suit_name(suit: int) -> String:
	match suit:
		0: return "黑桃"
		1: return "红桃"
		2: return "梅花"
		3: return "方块"
	return "?"
