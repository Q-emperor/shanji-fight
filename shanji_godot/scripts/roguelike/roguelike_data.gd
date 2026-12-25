extends RefCounted
class_name RoguelikeData

## 山鸡往事·残卷（肉鸽塔防）静态配置与数值公式。
## 约定：1 码 = 1 像素；单路 6 个棋子格。
## 数值与 数值表/肉鸽数值.xlsx 对应；改数值时两边同步。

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
const START_PIECE_TOKENS := 2
const FREE_REFINES_PER_WAVE := 1
const PIECE_SLOW_SCALE := 0.1
const SLOT_HALF := 24.0

## 棋子：全局收益，不再有影响范围。
const SOLDIER_BUFF_DMG := 0.15
const HORSE_BUFF_HASTE := 15.0

## 职业：id 保留旧值以兼容存档/测试，显示名按 骑士/战士/法师/射手。
const CLASSES := [
	{"id": "triangle", "name": "战士", "short": "战士", "role": "近战", "shape": "triangle",
		"color": "e07b2f", "hp": 140.0, "atk": 16.0, "atk_interval": 0.85, "attack_range": 130.0,
		"def": 2.0, "skill_name": "回旋斩", "skill_cd": 5.5, "skill_dmg": 1.9, "skill_radius": 125.0,
		"skill_desc": "横扫 125 码内的全部敌人，造成 190% 攻击伤害。",
		"desc": "高攻击的近战职业，站在路中间顶怪。", "weapon_type": "剑", "offhand_type": "拳套"},
	{"id": "square", "name": "骑士", "short": "骑士", "role": "坦克", "shape": "square",
		"color": "5b9bd5", "hp": 230.0, "atk": 11.0, "atk_interval": 1.05, "attack_range": 110.0,
		"def": 10.0, "skill_name": "盾击", "skill_cd": 7.0, "skill_dmg": 1.5, "skill_radius": 115.0,
		"skill_desc": "震荡 115 码内的敌人，造成 150% 伤害并获得 35 点护盾。",
		"desc": "血厚防高的坦克，容错率最高。", "weapon_type": "剑", "offhand_type": "盾牌"},
	{"id": "circle", "name": "法师", "short": "法师", "role": "法师", "shape": "circle",
		"color": "b07cff", "hp": 115.0, "atk": 12.0, "atk_interval": 1.15, "attack_range": 190.0,
		"def": 1.0, "skill_name": "陨火", "skill_cd": 5.0, "skill_dmg": 2.0, "skill_radius": 165.0,
		"skill_desc": "在 165 码范围降下陨火，造成 200% 攻击伤害。",
		"desc": "远程范围法师，清小怪很快。", "weapon_type": "法杖", "offhand_type": "法球"},
	{"id": "diamond", "name": "射手", "short": "射手", "role": "射手", "shape": "diamond",
		"color": "5fc9b8", "hp": 120.0, "atk": 13.0, "atk_interval": 0.62, "attack_range": 220.0,
		"def": 1.0, "skill_name": "穿云箭", "skill_cd": 5.0, "skill_dmg": 2.4, "skill_radius": 180.0,
		"skill_desc": "连射 180 码内最多 3 名敌人，每箭造成 240% 攻击伤害。",
		"desc": "攻速极快的远程职业。", "weapon_type": "弓", "offhand_type": "箭囊"},
]

const PIECE_TYPES := {
	"soldier": {"name": "小兵棋子", "short": "兵", "color": "e07b2f",
		"desc": "全局效果：每枚已放置的小兵使英雄伤害 +15%（可叠加，不再受范围限制）"},
	"horse": {"name": "马棋子", "short": "马", "color": "8fd3e8",
		"desc": "全局效果：每枚已放置的马使英雄技能冷却速度 +15%（可叠加，不再受范围限制）"},
}

const PIECE_SLOT_OFFSETS := [
	Vector2(-130, -84), Vector2(-130, 84),
	Vector2(130, -84), Vector2(130, 84),
	Vector2(-260, -84), Vector2(260, 84),
]

## 装备：5 个槽位；武器/副武器职业专属，其余通用。
const EQUIP_SLOTS := ["weapon", "offhand", "armor", "helmet", "boots"]
const EQUIP_SLOT_NAMES := {
	"weapon": "主武器", "offhand": "副武器", "armor": "防具", "helmet": "头盔", "boots": "鞋子",
}
const CLASS_SPECIFIC_SLOTS := ["weapon", "offhand"]
const MAIN_STAT := {
	"weapon": "atk", "offhand": "atk", "armor": "hp", "helmet": "def", "boots": "atkspd_pct",
}
## 主词条：按品质 白/蓝/紫/橙 的 [最小值, 最大值]（攻击/防御/生命为整数，攻速为百分比）。
const MAIN_RANGES := {
	"weapon": [[2.0, 3.0], [3.0, 4.0], [4.0, 6.0], [6.0, 8.0]],
	"offhand": [[2.0, 3.0], [3.0, 4.0], [4.0, 6.0], [6.0, 8.0]],
	"armor": [[20.0, 30.0], [30.0, 42.0], [42.0, 58.0], [58.0, 80.0]],
	"helmet": [[2.0, 3.0], [3.0, 4.0], [4.0, 6.0], [6.0, 8.0]],
	"boots": [[5.0, 7.0], [7.0, 9.0], [9.0, 12.0], [12.0, 16.0]],
}

## 副词条 / 子词条池：5 种基础词条。
## 原表（杖剑传说）基础词条概率均为 4.750%，这里保留同权重（归一化后各 20%）。
const STATS := ["atk", "def", "hp", "atkspd_pct", "regen"]
const STAT_LABEL := {
	"atk": "攻击", "def": "防御", "hp": "生命",
	"atkspd_pct": "攻击速度", "regen": "自回血",
}
const AFFIX_WEIGHTS := {
	"atk": 4.75, "def": 4.75, "hp": 4.75, "atkspd_pct": 4.75, "regen": 4.75,
}
## 副词条/子词条数值范围：按品质 白/蓝/紫/橙。
const AFFIX_RANGES := {
	"atk": [[1.0, 2.0], [2.0, 3.0], [3.0, 4.0], [4.0, 6.0]],
	"def": [[1.0, 2.0], [2.0, 3.0], [3.0, 4.0], [4.0, 6.0]],
	"hp": [[8.0, 14.0], [14.0, 22.0], [22.0, 32.0], [32.0, 46.0]],
	"atkspd_pct": [[3.0, 4.5], [4.5, 6.5], [6.5, 9.0], [9.0, 12.0]],
	"regen": [[0.5, 0.9], [0.9, 1.4], [1.4, 2.0], [2.0, 2.8]],
}

## 品质：白 1 / 蓝 2 / 紫 3 / 橙 4 个子词条；副词条恒为 1 条。
const RARITIES := [
	{"name": "白", "color": "e8eef5", "subs": 1, "prefix": "", "weight": 50.0},
	{"name": "蓝", "color": "5aa9ff", "subs": 2, "prefix": "精良的", "weight": 32.0},
	{"name": "紫", "color": "b78cff", "subs": 3, "prefix": "稀有的", "weight": 14.0},
	{"name": "橙", "color": "ffac4d", "subs": 4, "prefix": "传说的", "weight": 4.0},
]
const RARITY_WEIGHTS := [50, 32, 14, 4]

const WEAPON_NAMES := {
	"triangle": ["铁剑", "青铜剑", "精铁剑", "阔剑", "破军剑"],
	"square": ["短剑", "骑士剑", "守卫剑", "光辉剑", "圣盾剑"],
	"circle": ["木杖", "法杖", "元素杖", "秘法杖", "星辉杖"],
	"diamond": ["短弓", "猎弓", "角弓", "长弓", "穿云弓"],
}
const OFFHAND_NAMES := {
	"triangle": ["布拳套", "皮拳套", "铁拳套", "钢拳套", "战拳套"],
	"square": ["木盾", "铁盾", "圆盾", "塔盾", "骑士盾"],
	"circle": ["小法球", "法球", "元素球", "秘法球", "星界球"],
	"diamond": ["小箭囊", "皮箭囊", "猎箭囊", "长箭囊", "军用箭囊"],
}
const UNIVERSAL_NAMES := {
	"armor": ["布甲", "皮甲", "铁甲", "锁子甲", "板甲"],
	"helmet": ["头巾", "皮盔", "铁盔", "钢盔", "战盔"],
	"boots": ["草鞋", "皮靴", "铁靴", "疾风靴", "战靴"],
}

const ENEMY_COLORS := ["b04534", "8a3b4f", "a06bb0", "3d6cb0"]


static func class_by_id(class_id: String) -> Dictionary:
	for c in CLASSES:
		if String(c.get("id", "")) == class_id:
			return c
	return CLASSES[0]


static func class_name_of(class_id: String) -> String:
	for c in CLASSES:
		if String(c.get("id", "")) == class_id:
			return String(c.get("name", class_id))
	return "通用"


static func slot_positions() -> Array:
	var out: Array = []
	for off in PIECE_SLOT_OFFSETS:
		out.append(Vector2(HERO_X, HERO_Y) + off)
	return out


static func stat_value_text(stat: String, value: float) -> String:
	var label := String(STAT_LABEL.get(stat, stat))
	if stat == "atkspd_pct":
		return "%s +%.1f%%" % [label, value]
	if stat == "regen":
		return "%s +%.1f/秒" % [label, value]
	if stat in ["atk", "def", "hp"]:
		return "%s +%d" % [label, int(round(value))]
	return "%s +%s" % [label, str(value)]


static func empty_equipment() -> Dictionary:
	var eq: Dictionary = {}
	for slot in EQUIP_SLOTS:
		eq[slot] = {}
	return eq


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


static func _round_stat(stat: String, value: float) -> float:
	if stat in ["atkspd_pct", "regen"]:
		return roundf(value * 10.0) / 10.0
	return roundf(value)


static func _roll_range(rng: RandomNumberGenerator, stat: String, pair: Array) -> float:
	var lo := float(pair[0]) if pair.size() > 0 else 1.0
	var hi := float(pair[1]) if pair.size() > 1 else lo
	var v := rng.randf_range(lo, hi)
	return maxf(1.0, _round_stat(stat, v)) if stat in ["atk", "def", "hp"] else maxf(0.1, _round_stat(stat, v))


static func roll_affix(rng: RandomNumberGenerator, rarity: int) -> Dictionary:
	var tier := clampi(rarity, 0, RARITIES.size() - 1)
	var total := 0.0
	for stat in STATS:
		total += float(AFFIX_WEIGHTS.get(stat, 0.0))
	var pick := rng.randf_range(0.0, total)
	var acc := 0.0
	var chosen := String(STATS[0])
	for stat in STATS:
		acc += float(AFFIX_WEIGHTS.get(stat, 0.0))
		if pick <= acc:
			chosen = String(stat)
			break
	var ranges: Array = AFFIX_RANGES.get(chosen, [[1.0, 2.0]])
	var pair: Array = ranges[tier] if tier < ranges.size() else ranges[0]
	return {"stat": chosen, "value": _roll_range(rng, chosen, pair)}


static func _base_name(slot: String, class_id: String, rng: RandomNumberGenerator) -> String:
	var list: Array = []
	match slot:
		"weapon":
			list = WEAPON_NAMES.get(class_id, WEAPON_NAMES["triangle"])
		"offhand":
			list = OFFHAND_NAMES.get(class_id, OFFHAND_NAMES["triangle"])
		_:
			list = UNIVERSAL_NAMES.get(slot, ["装备"])
	if list.is_empty():
		list = ["装备"]
	return String(list[int(rng.randi_range(0, list.size() - 1))])


static func make_item(slot: String, rarity: int, rng: RandomNumberGenerator, class_id: String = "") -> Dictionary:
	var tier := clampi(rarity, 0, RARITIES.size() - 1)
	var rar: Dictionary = RARITIES[tier]
	var restricted := slot in CLASS_SPECIFIC_SLOTS
	var cid := class_id
	if restricted and cid == "":
		cid = String(CLASSES[0].get("id", "triangle"))
	var main_stat := String(MAIN_STAT.get(slot, "atk"))
	var main_ranges: Array = MAIN_RANGES.get(slot, [[1.0, 2.0]])
	var main_pair: Array = main_ranges[tier]
	var main_value := _roll_range(rng, main_stat, main_pair)
	var sub := roll_affix(rng, tier)
	var sub_count := int(rar.get("subs", 1))
	var subs: Array = []
	for i in sub_count:
		subs.append(roll_affix(rng, tier))
	var base_name := _base_name(slot, cid, rng)
	var item_name := String(rar.get("prefix", "")) + base_name
	return {
		"slot": slot, "slot_name": String(EQUIP_SLOT_NAMES.get(slot, slot)),
		"class_id": cid if restricted else "",
		"name": item_name, "rarity": tier,
		"rarity_name": String(rar.get("name", "白")), "color": String(rar.get("color", "e8eef5")),
		"main": {"stat": main_stat, "value": main_value},
		"sub": sub,
		"subs": subs,
	}


static func is_compatible(item: Dictionary, class_id: String) -> bool:
	if item.is_empty():
		return false
	var slot := String(item.get("slot", ""))
	if slot in CLASS_SPECIFIC_SLOTS:
		return String(item.get("class_id", "")) == class_id
	return true


## 只洗子词条：主词条与副词条不变，子词条数量不变、重新随机属性与数值。
static func reroll_subs(item: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	if item.is_empty():
		return {}
	var out: Dictionary = item.duplicate(true)
	var tier := clampi(int(out.get("rarity", 0)), 0, RARITIES.size() - 1)
	var subs: Array = out.get("subs", [])
	var count := subs.size()
	if count <= 0:
		count = int(RARITIES[tier].get("subs", 1))
	var fresh: Array = []
	for i in count:
		fresh.append(roll_affix(rng, tier))
	out["subs"] = fresh
	return out


static func item_stat_entries(item: Dictionary) -> Array:
	var out: Array = []
	if item.is_empty():
		return out
	if item.has("main"):
		out.append(item["main"])
	if item.has("sub"):
		out.append(item["sub"])
	for entry in item.get("subs", []):
		out.append(entry)
	return out


static func item_lines(item: Dictionary) -> Array:
	if item.is_empty():
		return []
	var out: Array = [String(item.get("name", "?"))]
	var main: Dictionary = item.get("main", {})
	if not main.is_empty():
		out.append("主｜" + stat_value_text(String(main.get("stat", "")), float(main.get("value", 0.0))))
	var sub: Dictionary = item.get("sub", {})
	if not sub.is_empty():
		out.append("副｜" + stat_value_text(String(sub.get("stat", "")), float(sub.get("value", 0.0))))
	for s in item.get("subs", []):
		out.append("子｜" + stat_value_text(String(s.get("stat", "")), float(s.get("value", 0.0))))
	return out
