extends RefCounted
class_name RoguelikeData

## 山鸡往事·残卷（肉鸽塔防雏形）的静态配置与数值公式。
## 约定：1 码 = 1 像素；初始单路，后续难度可扩展多路。

const WORLD_W := 1000.0
const WORLD_H := 420.0
const LANE_Y := 210.0
const LANE_LEFT := 40.0
const LANE_RIGHT := 960.0
const LANE_HALF_H := 56.0
const HERO_X := 560.0
const HERO_Y := 210.0
const HERO_RADIUS := 22.0
const MAX_WAVE := 5

const WAVE_BASE_COUNT := 4
const ENEMY_MIN_STOP := 54.0
const ENEMY_RANK_GAP := 30.0
const ENEMY_ATTACK_RANGE := 68.0
const ENEMY_SPAWN_X := 72.0
const BUFF_RADIUS := 160.0
const SOLDIER_BUFF_DMG := 0.15
const HORSE_BUFF_HASTE := 15.0
const START_PIECE_TOKENS := 2
const SLOT_HALF := 24.0

const CLASSES := [
	{"id": "triangle", "name": "三角 · 近战", "short": "三角", "shape": "triangle",
		"color": "e07b2f", "hp": 140.0, "atk": 16.0, "atk_interval": 0.85, "attack_range": 130.0,
		"armor": 2.0, "skill_name": "回旋斩", "skill_cd": 5.5, "skill_dmg": 1.9, "skill_radius": 125.0,
		"skill_desc": "横扫 125 码内的全部敌人，造成 190% 攻击伤害。",
		"desc": "高攻击的近战几何体，站在路中间顶怪。"},
	{"id": "square", "name": "方块 · 坦克", "short": "方块", "shape": "square",
		"color": "5b9bd5", "hp": 230.0, "atk": 11.0, "atk_interval": 1.05, "attack_range": 110.0,
		"armor": 10.0, "skill_name": "盾击", "skill_cd": 7.0, "skill_dmg": 1.5, "skill_radius": 115.0,
		"skill_desc": "震荡 115 码内的敌人，造成 150% 伤害并获得 35 点护盾。",
		"desc": "血厚甲高的坦克，容错率最高。"},
	{"id": "circle", "name": "圆 · 法师", "short": "圆", "shape": "circle",
		"color": "b07cff", "hp": 115.0, "atk": 12.0, "atk_interval": 1.15, "attack_range": 190.0,
		"armor": 1.0, "skill_name": "陨火", "skill_cd": 5.0, "skill_dmg": 2.0, "skill_radius": 165.0,
		"skill_desc": "在 165 码范围降下陨火，造成 200% 攻击伤害。",
		"desc": "远程范围法师，清小怪很快。"},
	{"id": "diamond", "name": "菱形 · 射手", "short": "菱形", "shape": "diamond",
		"color": "5fc9b8", "hp": 120.0, "atk": 13.0, "atk_interval": 0.62, "attack_range": 220.0,
		"armor": 1.0, "skill_name": "穿云箭", "skill_cd": 5.0, "skill_dmg": 2.4, "skill_radius": 180.0,
		"skill_desc": "连射 180 码内最多 3 名敌人，每箭造成 240% 攻击伤害。",
		"desc": "攻速极快的远程几何体。"},
]

const PIECE_TYPES := {
	"soldier": {"name": "小兵棋子", "short": "兵", "color": "e07b2f",
		"desc": "使 160 码范围内的英雄伤害 +15%（可叠加）"},
	"horse": {"name": "马棋子", "short": "马", "color": "8fd3e8",
		"desc": "使 160 码范围内的英雄技能冷却速度 +15%（可叠加）"},
}

const PIECE_SLOT_OFFSETS := [
	Vector2(-130, -84), Vector2(-130, 84),
	Vector2(130, -84), Vector2(130, 84),
	Vector2(-260, -84), Vector2(260, 84),
]

const EQUIP_SLOTS := ["weapon", "armor", "accessory"]
const EQUIP_SLOT_NAMES := {"weapon": "武器", "armor": "防具", "accessory": "饰品"}

const STAT_LABEL := {
	"atk": "攻击力", "atk_pct": "攻击力", "hp": "生命", "armor": "护甲",
	"haste_pct": "技能急速", "atkspd_pct": "攻击速度",
}

const RARITIES := [
	{"name": "白", "color": "e8eef5", "mult": 1.0, "subs": 0, "prefix": ""},
	{"name": "蓝", "color": "5aa9ff", "mult": 1.35, "subs": 1, "prefix": "精良的"},
	{"name": "紫", "color": "b78cff", "mult": 1.8, "subs": 2, "prefix": "稀有的"},
	{"name": "橙", "color": "ffac4d", "mult": 2.4, "subs": 2, "prefix": "传说的"},
]
const RARITY_WEIGHTS := [50, 32, 14, 4]

const ITEM_NAMES := {
	"weapon": ["铁剑", "长枪", "断刃", "猎弓", "战斧"],
	"armor": ["布甲", "皮甲", "铁甲", "锁子甲", "板甲"],
	"accessory": ["护符", "玉佩", "铜环", "战旗", "吊坠"],
}

const MAIN_POOL := {
	"weapon": {"atk": 5.0, "atk_pct": 6.0},
	"armor": {"hp": 26.0, "armor": 4.0},
	"accessory": {"haste_pct": 7.0, "atkspd_pct": 7.0},
}

const SUB_POOL := [
	{"stat": "atk", "base": 2.0},
	{"stat": "atk_pct", "base": 3.0},
	{"stat": "hp", "base": 10.0},
	{"stat": "armor", "base": 2.0},
	{"stat": "haste_pct", "base": 3.0},
	{"stat": "atkspd_pct", "base": 3.0},
]

const ENEMY_COLORS := ["b04534", "8a3b4f", "a06bb0", "3d6cb0"]


static func class_by_id(class_id: String) -> Dictionary:
	for c in CLASSES:
		if String(c.get("id", "")) == class_id:
			return c
	return CLASSES[0]


static func slot_positions() -> Array:
	var out: Array = []
	for off in PIECE_SLOT_OFFSETS:
		out.append(Vector2(HERO_X, HERO_Y) + off)
	return out


static func stat_value_text(stat: String, value: float) -> String:
	var suffix := "%"
	var label := String(STAT_LABEL.get(stat, stat))
	if stat in ["atk", "hp", "armor"]:
		suffix = ""
	return "%s +%s%s" % [label, str(int(round(value))), suffix]


static func roll_rarity(rng: RandomNumberGenerator) -> int:
	var total := 0
	for w in RARITY_WEIGHTS:
		total += int(w)
	var pick := rng.randi_range(1, total)
	var acc := 0
	for i in RARITY_WEIGHTS.size():
		acc += int(RARITY_WEIGHTS[i])
		if pick <= acc:
			return i
	return 0


static func make_item(slot: String, rarity: int, rng: RandomNumberGenerator) -> Dictionary:
	var rar: Dictionary = RARITIES[clampi(rarity, 0, RARITIES.size() - 1)]
	var mult := float(rar.get("mult", 1.0))
	var main_pool: Dictionary = MAIN_POOL[slot]
	var main_keys: Array = main_pool.keys()
	var main_stat := String(main_keys[int(rng.randi_range(0, main_keys.size() - 1))])
	var main_value := float(main_pool[main_stat]) * mult
	if main_stat == "hp":
		main_value = round(main_value / 2.0) * 2.0
	else:
		main_value = round(main_value)

	# 副词条：和主词条不重复，按品质抽 0~2 条。
	var subs: Array = []
	var wanted := int(rar.get("subs", 0))
	var pool: Array = SUB_POOL.duplicate(true)
	for i in range(pool.size() - 1, 0, -1):
		var j := int(rng.randi_range(0, i))
		var tmp: Dictionary = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	for entry in pool:
		if subs.size() >= wanted:
			break
		if String(entry.get("stat", "")) == main_stat:
			continue
		var v: float = round(float(entry.get("base", 2.0)) * (0.85 + mult * 0.22))
		if String(entry.get("stat", "")) == "hp":
			v = round(v / 2.0) * 2.0
		subs.append({"stat": String(entry.get("stat", "")), "value": maxf(1.0, v)})

	var names: Array = ITEM_NAMES[slot]
	var base_name := String(names[int(rng.randi_range(0, names.size() - 1))])
	var item_name := String(rar.get("prefix", "")) + base_name
	return {
		"slot": slot, "slot_name": String(EQUIP_SLOT_NAMES.get(slot, slot)),
		"name": item_name, "rarity": clampi(rarity, 0, RARITIES.size() - 1),
		"rarity_name": String(rar.get("name", "白")), "color": String(rar.get("color", "e8eef5")),
		"main": {"stat": main_stat, "value": main_value},
		"subs": subs,
	}


static func item_lines(item: Dictionary) -> Array:
	if item.is_empty():
		return []
	var out: Array = [String(item.get("name", "?"))]
	var main: Dictionary = item.get("main", {})
	if not main.is_empty():
		out.append(stat_value_text(String(main.get("stat", "")), float(main.get("value", 0.0))))
	for sub in item.get("subs", []):
		out.append(stat_value_text(String(sub.get("stat", "")), float(sub.get("value", 0.0))))
	return out
