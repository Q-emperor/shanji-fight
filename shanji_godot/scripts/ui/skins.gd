extends RefCounted
class_name Skins

## 桌面 / 牌面皮肤登记表 + 当前选择。
## 刻意不引用 GameTheme 和任何 autoload：一是 headless 测试脚本要能静态引用它，
## 二是皮肤表是被 theme 反向读取的底层数据，反过来依赖上层会把依赖绕成环。
## 加一套皮肤只改这两张表；换美术素材则只要把图丢进 assets/ 并填 texture。

const DEFAULT_TABLE := "felt"
const DEFAULT_CARD := "cream"

## 桌面皮肤：
##   texture 为空时走运行时渐变绘制（不需要美术素材也能成立）；
##   tint_center / tint_edge 是压在有素材上的暗角顶点色，
##   grad_* 是无素材时的渐变，emblem / trim 是中央纹样与金边。
const TABLES := [
		{
			"id": "felt", "name": "讲堂青呢",
			"texture": "res://assets/table_bg.webp",
			"tint_center": Color(0.60, 0.58, 0.56), "tint_edge": Color(0.30, 0.29, 0.29),
			"grad_base": Color("#2a2620"), "grad_top": Color("#3a332a"), "grad_bottom": Color("#1d1a15"),
			"emblem": Color("#f0c040"), "trim": Color("#f0c040"), "pattern": "diamond",
		},
		{
			"id": "slate", "name": "青瓦天台",
			"texture": "",
			"tint_center": Color(0.24, 0.31, 0.38), "tint_edge": Color(0.07, 0.10, 0.14),
			"grad_base": Color("#1f2a33"), "grad_top": Color("#2c3d49"), "grad_bottom": Color("#141d24"),
			"emblem": Color("#a8d4e4"), "trim": Color("#8ea6b6"), "pattern": "grid",
		},
		{
			"id": "track", "name": "暮云操场",
			"texture": "",
			"tint_center": Color(0.42, 0.30, 0.22), "tint_edge": Color(0.12, 0.08, 0.07),
			"grad_base": Color("#2b1f1c"), "grad_top": Color("#483026"), "grad_bottom": Color("#1d1412"),
			"emblem": Color("#ffd9a8"), "trim": Color("#c98a52"), "pattern": "ring",
		},
		{
			"id": "ink", "name": "墨玉自习室",
			"texture": "",
			"tint_center": Color(0.15, 0.19, 0.19), "tint_edge": Color(0.04, 0.06, 0.07),
			"grad_base": Color("#12141a"), "grad_top": Color("#1d2029"), "grad_bottom": Color("#0b0d12"),
			"emblem": Color("#9fd8c4"), "trim": Color("#6f9a88"), "pattern": "dots",
		},
]

## 牌面皮肤：纸色（top/bottom 渐变两端）、两种墨色、牌背底色与纹色。
## 类型色带（基本蓝 / 锦囊紫 / 装备金）仍由 GameTheme.TYPE_THEME 提供，
## 这里只换「纸」和「牌背」，免得换肤后看不出牌的种类。
const CARDS := [
		{
			"id": "cream", "name": "米白宣纸",
			"top": Color("#fdf8ec"), "bottom": Color("#e8e0cb"),
			"ink_red": Color("#c41e33"), "ink_dark": Color("#1c1c22"),
			"back": Color("#1d3a2c"), "back_edge": Color("#c8a94a"), "pattern": "diamond",
		},
		{
			"id": "celadon", "name": "青瓷牌面",
			"top": Color("#eef7f2"), "bottom": Color("#cbe0d6"),
			"ink_red": Color("#b8324a"), "ink_dark": Color("#16242a"),
			"back": Color("#17323c"), "back_edge": Color("#8fc3b8"), "pattern": "ring",
		},
		{
			"id": "aged", "name": "旧木牌面",
			"top": Color("#f4e7ca"), "bottom": Color("#d8bf94"),
			"ink_red": Color("#9c2b1f"), "ink_dark": Color("#241a12"),
			"back": Color("#3a2418"), "back_edge": Color("#d8b878"), "pattern": "grid",
		},
]

static var _table_id := DEFAULT_TABLE
static var _card_id := DEFAULT_CARD


static func table_ids() -> Array[String]:
	var out: Array[String] = []
	for s in TABLES:
		out.append(String(s["id"]))
	return out


static func card_ids() -> Array[String]:
	var out: Array[String] = []
	for s in CARDS:
		out.append(String(s["id"]))
	return out


## 取皮肤：认不出来落回默认，别让一个写坏的存档把界面画崩。
static func table(id: String) -> Dictionary:
	return _pick(TABLES, id, DEFAULT_TABLE)


static func card(id: String) -> Dictionary:
	return _pick(CARDS, id, DEFAULT_CARD)


static func table_name(id: String) -> String:
	return String(table(id)["name"])


static func card_name(id: String) -> String:
	return String(card(id)["name"])


static func normalize_table(id: String) -> String:
	return String(table(id)["id"])


static func normalize_card(id: String) -> String:
	return String(card(id)["id"])


## 当前选择存在这里而不是各控件里：桌面、牌堆、飞牌 chip 共用一套，
## 设置面板改一次就全同步，控件无需互相引用。
static func set_current(table_id: String, card_id: String) -> void:
	_table_id = normalize_table(table_id)
	_card_id = normalize_card(card_id)


static func set_current_table(table_id: String) -> void:
	_table_id = normalize_table(table_id)


static func set_current_card(card_id: String) -> void:
	_card_id = normalize_card(card_id)


static func current_table_id() -> String:
	return _table_id


static func current_card_id() -> String:
	return _card_id


static func current_table() -> Dictionary:
	return table(_table_id)


static func current_card() -> Dictionary:
	return card(_card_id)


static func _pick(list: Array, id: String, fallback: String) -> Dictionary:
	for entry in list:
		if String(entry["id"]) == id:
			return entry
	for entry in list:
		if String(entry["id"]) == fallback:
			return entry
	return list[0]
