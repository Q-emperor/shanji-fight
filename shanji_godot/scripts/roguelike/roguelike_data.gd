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
const WAVES_PER_ROUND := 5
const REST_DURATION := 8.0

const WAVE_BASE_COUNT := 4
const ENEMY_MIN_STOP := 54.0
const ENEMY_RANK_GAP := 30.0
const ENEMY_ATTACK_RANGE := 68.0
const ENEMY_SPAWN_X := 72.0
const START_PIECE_TOKENS := 2
const REFINE_STONES_PER_WAVE := 1
const PIECE_SLOW_SCALE := 0.1
const SLOT_HALF := 24.0

## 战斗：小怪只有原数值的 30%，并可以一起攻击；多出的敌人绕过英雄攻击基地。
const ENEMY_WEAK_SCALE := 0.3
## 敌人不再闪避；精准改为抵消格挡率。敌人有基础格挡率与格挡减伤。
const ENEMY_BLOCK_VALUE := 20.0
const ENEMY_BLOCK_VALUE_BOSS := 30.0
const ENEMY_BLOCK_RATE := 0.10
const ENEMY_BOSS_BLOCK_RATE := 0.15
const ENEMY_BLOCK_RESIST := 30.0
const ENEMY_MASTERY_BASE := 10.0
const ENEMY_MASTERY_PER_WAVE := 10.0
## 残片与破局者：每清 5 波发一次残片，发放数量按 5 波段递增（第 5 波 1 个、第 10 波 2 个…）。
const WAVE_SHARD_BLOCK := 5
## 破局者：四个职业各自用残片强化三项基础属性倍率。基础属性在开局时按所属职业的倍率放大，
## 再加上装备词条的固定加成。每升 1 级该属性倍率 +BREAK_STAT_UPGRADE_STEP。
const BREAK_STAT_KEYS := ["atk", "def", "hp"]
const BREAK_STAT_NAMES := {"atk": "攻击", "def": "防御", "hp": "生命"}
const BREAK_STAT_UPGRADE_STEP := 0.05
const BREAK_STAT_COSTS := {"atk": 3, "def": 1, "hp": 2}
## 破局者总等级每 10 级需突破一次；突破消耗残片，不显示突破次数。
const BREAK_STEP_LEVELS := 10
const BREAK_BREAKTHROUGH_COST_BASE := 10
## 单个职业的全部强化次数上限：每次突破 +5。
const BREAK_CLASS_CAP_PER_BREAK := 5
## 洗练石：按品质基础消耗；每锁定一条子词条消耗倍率递增（传说：100/300/1200/3200/8000）。
const REFINE_BASE_COST_BY_RARITY := [5, 10, 20, 50, 100]
const REFINE_LOCK_COST_MULT := [1, 3, 12, 32, 80]
const REFINE_MAX_LOCKS := 4
const BREAK_LEVEL_CLASS_MULT := {
	"triangle": {"atk": 1.25, "def": 1.0, "hp": 1.15},
	"square": {"atk": 0.85, "def": 1.35, "hp": 1.25},
	"circle": {"atk": 0.95, "def": 0.9, "hp": 0.9},
	"diamond": {"atk": 1.1, "def": 0.85, "hp": 0.9},
}
const BASE_MAX_HP := 100.0
const BASE_X := 900.0
const BASE_STOP_GAP := 54.0
const BASE_RADIUS := 22.0
## 阻挡：敌人被英雄挡住后排列在英雄左侧弧形位置的偏移（最多显示 4 个）。
const BLOCK_ARC_RADIUS := 54.0
const BLOCK_ARC_ANGLES := {
	1: [0.0],
	2: [-0.45, 0.45],
	3: [0.0, -0.55, 0.55],
	4: [-0.28, 0.28, -0.62, 0.62],
}

## 棋子：全局收益，不再有影响范围。
const SOLDIER_BUFF_DMG := 0.15
const HORSE_BUFF_HASTE := 15.0

## 职业：id 保留旧值以兼容存档/测试，显示名按 骑士/战士/法师/射手。
const CLASSES := [
	{"id": "triangle", "name": "战士", "short": "战士", "role": "近战", "shape": "triangle",
		"color": "e07b2f", "hp": 140.0, "atk": 16.0, "atk_interval": 0.85, "attack_range": 130.0,
		"def": 2.0, "damage_type": "physical", "block": 2,
		"crit_rate": 6.0, "crit_dmg": 150.0, "crit_res": 2.0, "block_value": 15.0,
		"effect_hit": 5.0, "effect_resist": 5.0,
		"phys_mastery": 60.0, "elem_mastery": 0.0, "phys_resist": 10.0, "elem_resist": 5.0,
		"skill_name": "回旋斩", "skill_cd": 5.5, "skill_dmg": 1.9, "skill_radius": 125.0,
		"skill_desc": "横扫 125 码内的全部敌人，造成 190% 攻击伤害。",
		"desc": "高攻击的近战职业，站在路中间顶怪。", "weapon_type": "剑", "offhand_type": "拳套"},
	{"id": "square", "name": "骑士", "short": "骑士", "role": "坦克", "shape": "square",
		"color": "5b9bd5", "hp": 230.0, "atk": 11.0, "atk_interval": 1.05, "attack_range": 110.0,
		"def": 10.0, "damage_type": "physical", "block": 3,
		"crit_rate": 3.0, "crit_dmg": 150.0, "crit_res": 5.0, "block_value": 45.0,
		"effect_hit": 5.0, "effect_resist": 15.0,
		"phys_mastery": 40.0, "elem_mastery": 0.0, "phys_resist": 20.0, "elem_resist": 10.0,
		"skill_name": "盾击", "skill_cd": 7.0, "skill_dmg": 1.5, "skill_radius": 115.0,
		"skill_desc": "震荡 115 码内的敌人，造成 150% 伤害并获得 35 点护盾。",
		"desc": "血厚防高的坦克，容错率最高。", "weapon_type": "剑", "offhand_type": "盾牌"},
	{"id": "circle", "name": "法师", "short": "法师", "role": "法师", "shape": "circle",
		"color": "b07cff", "hp": 115.0, "atk": 12.0, "atk_interval": 1.15, "attack_range": 190.0,
		"def": 1.0, "damage_type": "elemental", "block": 1,
		"crit_rate": 8.0, "crit_dmg": 160.0, "crit_res": 1.0, "block_value": 6.0,
		"effect_hit": 15.0, "effect_resist": 5.0,
		"phys_mastery": 0.0, "elem_mastery": 70.0, "phys_resist": 5.0, "elem_resist": 15.0,
		"skill_name": "陨火", "skill_cd": 5.0, "skill_dmg": 2.0, "skill_radius": 165.0,
		"skill_desc": "在 165 码范围降下陨火，造成 200% 攻击伤害。",
		"desc": "远程范围法师，清小怪很快。", "weapon_type": "法杖", "offhand_type": "法球"},
	{"id": "diamond", "name": "射手", "short": "射手", "role": "射手", "shape": "diamond",
		"color": "5fc9b8", "hp": 120.0, "atk": 13.0, "atk_interval": 0.62, "attack_range": 220.0,
		"def": 1.0, "damage_type": "physical", "block": 1,
		"crit_rate": 10.0, "crit_dmg": 160.0, "crit_res": 1.0, "block_value": 8.0,
		"effect_hit": 10.0, "effect_resist": 5.0,
		"phys_mastery": 70.0, "elem_mastery": 0.0, "phys_resist": 5.0, "elem_resist": 5.0,
		"skill_name": "穿云箭", "skill_cd": 5.0, "skill_dmg": 2.4, "skill_radius": 180.0,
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
	"weapon": [[2.0, 3.0], [3.0, 4.0], [4.5, 6.0], [6.5, 8.5], [9.0, 11.0]],
	"offhand": [[2.0, 3.0], [3.0, 4.0], [4.5, 6.0], [6.5, 8.5], [9.0, 11.0]],
	"armor": [[20.0, 30.0], [31.0, 43.0], [44.0, 60.0], [61.0, 84.0], [85.0, 115.0]],
	"helmet": [[2.0, 3.0], [3.0, 4.0], [4.5, 6.0], [6.5, 8.5], [9.0, 11.0]],
	"boots": [[5.0, 7.0], [7.5, 9.5], [10.0, 13.0], [13.5, 17.5], [18.0, 23.0]],
}

## 副词条 / 子词条池：战斗属性 + 暴击/格挡值/命中/抵抗/精通/抵抗。
const STATS := [
	"atk", "def", "hp", "atkspd_pct", "regen",
	"crit_rate", "crit_dmg", "crit_res", "block_value",
	"effect_hit", "effect_resist",
	"phys_mastery", "elem_mastery", "phys_resist", "elem_resist",
]
const STAT_LABEL := {
	"atk": "攻击", "def": "防御", "hp": "生命",
	"atkspd_pct": "攻击速度", "regen": "自回血",
	"crit_rate": "暴击", "crit_dmg": "暴击伤害", "crit_res": "暴击抵抗",
	"block_value": "格挡值",
	"effect_hit": "命中", "effect_resist": "抵抗",
	"phys_mastery": "物理精通", "elem_mastery": "元素精通",
	"phys_resist": "物理抵抗", "elem_resist": "元素抵抗",
}
const PCT_STATS := ["atkspd_pct", "regen", "crit_rate", "crit_dmg", "crit_res", "effect_hit", "effect_resist"]
const POINT_STATS := ["block_value", "phys_mastery", "elem_mastery", "phys_resist", "elem_resist"]
const AFFIX_WEIGHTS := {
	"atk": 4.75, "def": 4.75, "hp": 4.75, "atkspd_pct": 4.75, "regen": 4.75,
	"crit_rate": 4.75, "crit_dmg": 4.75, "crit_res": 4.75, "block_value": 4.75,
	"effect_hit": 4.75, "effect_resist": 4.75,
	"phys_mastery": 4.75, "elem_mastery": 4.75, "phys_resist": 4.75, "elem_resist": 4.75,
}
## 副词条/子词条数值范围：按品质 普通/精良/稀有/史诗/传说。
## 精通/抵抗为点数：每 100 点对同等级目标 ±1% 伤害；格挡值同时决定格挡率与格挡减伤。
const AFFIX_RANGES := {
	"atk": [[1.0, 2.0], [2.0, 3.0], [3.0, 4.5], [4.5, 6.5], [6.5, 9.0]],
	"def": [[1.0, 2.0], [2.0, 3.0], [3.0, 4.5], [4.5, 6.5], [6.5, 9.0]],
	"hp": [[8.0, 14.0], [14.0, 22.0], [22.0, 33.0], [33.0, 48.0], [48.0, 68.0]],
	"atkspd_pct": [[3.0, 4.5], [4.5, 6.5], [6.5, 9.0], [9.0, 12.5], [12.5, 17.0]],
	"regen": [[0.5, 0.9], [0.9, 1.4], [1.4, 2.1], [2.1, 3.0], [3.0, 4.2]],
	"crit_rate": [[3.0, 4.5], [4.5, 6.5], [6.5, 9.0], [9.0, 12.5], [12.5, 17.0]],
	"crit_dmg": [[6.0, 9.0], [9.0, 13.0], [13.0, 18.0], [18.0, 24.0], [24.0, 33.0]],
	"crit_res": [[3.0, 4.5], [4.5, 6.5], [6.5, 9.0], [9.0, 12.5], [12.5, 17.0]],
	"block_value": [[4.0, 7.0], [7.0, 11.0], [11.0, 16.0], [16.0, 24.0], [24.0, 34.0]],
	"effect_hit": [[4.0, 6.0], [6.0, 9.0], [9.0, 13.0], [13.0, 18.0], [18.0, 25.0]],
	"effect_resist": [[4.0, 6.0], [6.0, 9.0], [9.0, 13.0], [13.0, 18.0], [18.0, 25.0]],
	"phys_mastery": [[20.0, 36.0], [36.0, 56.0], [56.0, 84.0], [84.0, 120.0], [120.0, 170.0]],
	"elem_mastery": [[20.0, 36.0], [36.0, 56.0], [56.0, 84.0], [84.0, 120.0], [120.0, 170.0]],
	"phys_resist": [[20.0, 36.0], [36.0, 56.0], [56.0, 84.0], [84.0, 120.0], [120.0, 170.0]],
	"elem_resist": [[20.0, 36.0], [36.0, 56.0], [56.0, 84.0], [84.0, 120.0], [120.0, 170.0]],
}

## 品质（五档）：普通/精良/稀有/史诗/传说，对应 1/2/3/4/5 个子词条；副词条恒为 1 条。
const RARITIES := [
	{"name": "普通", "color": "9aa4b2", "subs": 1, "prefix": "", "weight": 40.0},
	{"name": "精良", "color": "6fd08c", "subs": 2, "prefix": "精良的", "weight": 30.0},
	{"name": "稀有", "color": "5aa9ff", "subs": 3, "prefix": "稀有的", "weight": 18.0},
	{"name": "史诗", "color": "b78cff", "subs": 4, "prefix": "史诗的", "weight": 9.0},
	{"name": "传说", "color": "ffac4d", "subs": 5, "prefix": "传说的", "weight": 3.0},
]
const RARITY_WEIGHTS := [40, 30, 18, 9, 3]

## 装备槽强化：消耗残卷碎片提升槽位等级，每级按槽位加固定值；
## 后续放入该槽的装备自动继承槽位等级。
const MAX_ENHANCE := 20
const ENHANCE_COST_BASE := 2
const ENHANCE_STEP := {
	"weapon": 1.0, "offhand": 1.0, "armor": 5.0, "helmet": 1.0, "boots": 1.0,
}

## 装备分解：按品质返还洗练石（普通/精良/稀有/史诗/传说 → 2/5/12/25/50）。
const DISMANTLE_STONES_BY_RARITY := [2, 5, 12, 25, 50]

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

## 技能方案：4 个战技槽（前 2 个固定为职业技能的防御/治疗基础技，后 2 个自由选择），
## 4 个秘法槽（自由选择）。战前预设里只编辑自由槽位；库中打开技能会额外提供第 4 个可选战技。
const MAX_ACTIVE_SKILLS := 2
const MAX_PASSIVES := 4
const TOTAL_SKILL_SLOTS := 4
const BASE_SKILL_COUNT := 2
const SHIELD_CAP := 120.0

## 职业技能：防御 + 治疗两个基础战技，固定占前两个战技槽。
const BASE_SKILLS_BY_CLASS := {
	"triangle": [
		{"id": "iron_skin", "name": "铁壁", "cd": 9.0, "dmg": 0.0, "radius": 0.0, "max_targets": 0,
			"shield": 0.0, "shield_pct": 0.15, "self_cast": true, "base": true, "effect": {},
			"desc": "基础防御：获得等同于最大生命 15% 的护盾。"},
		{"id": "battle_heal", "name": "战愈", "cd": 8.0, "dmg": 0.0, "radius": 0.0, "max_targets": 0,
			"shield": 0.0, "heal_pct": 0.12, "self_cast": true, "base": true, "effect": {},
			"desc": "基础治疗：回复最大生命的 12%。"},
	],
	"square": [
		{"id": "guard_stance", "name": "守护姿态", "cd": 9.5, "dmg": 0.0, "radius": 0.0, "max_targets": 0,
			"shield": 0.0, "shield_pct": 0.20, "self_cast": true, "base": true, "effect": {},
			"desc": "基础防御：获得等同于最大生命 20% 的护盾。"},
		{"id": "holy_mend", "name": "圣愈", "cd": 8.5, "dmg": 0.0, "radius": 0.0, "max_targets": 0,
			"shield": 0.0, "heal_pct": 0.12, "self_cast": true, "base": true, "effect": {},
			"desc": "基础治疗：回复最大生命的 12%。"},
	],
	"circle": [
		{"id": "mana_shield", "name": "法力护盾", "cd": 9.0, "dmg": 0.0, "radius": 0.0, "max_targets": 0,
			"shield": 0.0, "shield_pct": 0.18, "self_cast": true, "base": true, "effect": {},
			"desc": "基础防御：获得等同于最大生命 18% 的护盾。"},
		{"id": "meditation", "name": "冥想", "cd": 8.0, "dmg": 0.0, "radius": 0.0, "max_targets": 0,
			"shield": 0.0, "heal_pct": 0.10, "self_cast": true, "base": true, "effect": {},
			"desc": "基础治疗：回复最大生命的 10%。"},
	],
	"diamond": [
		{"id": "nimble_guard", "name": "灵巧格挡", "cd": 8.0, "dmg": 0.0, "radius": 0.0, "max_targets": 0,
			"shield": 0.0, "shield_pct": 0.12, "self_cast": true, "base": true, "effect": {},
			"desc": "基础防御：获得等同于最大生命 12% 的护盾。"},
		{"id": "field_dressing", "name": "战地包扎", "cd": 8.0, "dmg": 0.0, "radius": 0.0, "max_targets": 0,
			"shield": 0.0, "heal_pct": 0.11, "self_cast": true, "base": true, "effect": {},
			"desc": "基础治疗：回复最大生命的 11%。"},
	],
}

## 异常状态：破甲（受伤提高）、眩晕（无法行动）、侵蚀（持续伤害）。
const STATUSES := {
	"armor_break": {"name": "破甲", "short": "破", "color": "ff9e5e",
		"desc": "受到的伤害提高 25%（持续期间刷新时长）"},
	"stun": {"name": "眩晕", "short": "晕", "color": "ffe36e",
		"desc": "无法移动、普通攻击和施放战技"},
	"erosion": {"name": "侵蚀", "short": "蚀", "color": "c78cff",
		"desc": "每秒受到持续伤害，可被效果抵抗抵消"},
}
const ARMOR_BREAK_TAKEN := 1.25

## 战技：技能 id 在职业内唯一；effect 中的 chance 为效果命中判定前的基础概率。
const SKILLS_BY_CLASS := {
	"triangle": [
		{"id": "whirl", "name": "回旋斩", "cd": 5.5, "dmg": 1.9, "radius": 125.0, "max_targets": 0, "shield": 0.0,
			"effect": {"status": "armor_break", "chance": 0.75, "duration": 4.0},
			"desc": "横扫 125 码内全部敌人，造成 190% 攻击伤害并尝试破甲 4 秒。"},
		{"id": "quake", "name": "裂地重斩", "cd": 8.0, "dmg": 2.6, "radius": 110.0, "max_targets": 0, "shield": 0.0,
			"effect": {"status": "stun", "chance": 0.55, "duration": 1.6},
			"desc": "重斩 110 码内敌人，造成 260% 攻击伤害，并尝试眩晕 1.6 秒。"},
		{"id": "bladestorm", "name": "旋风连斩", "cd": 6.5, "dmg": 1.15, "radius": 140.0, "max_targets": 3, "shield": 0.0,
			"effect": {"status": "armor_break", "chance": 0.5, "duration": 3.5},
			"desc": "斩击 140 码内最多 3 名敌人，各受 115% 攻击伤害并尝试破甲 3.5 秒。"},
		{"id": "sunder", "name": "破军", "cd": 9.0, "dmg": 2.2, "radius": 135.0, "max_targets": 1, "shield": 0.0,
			"effect": {"status": "stun", "chance": 0.35, "duration": 1.0},
			"desc": "斩击 135 码内最近的敌人，造成 220% 攻击伤害并尝试眩晕 1 秒。"},
	],
	"square": [
		{"id": "shield_bash", "name": "盾击", "cd": 7.0, "dmg": 1.5, "radius": 115.0, "max_targets": 0, "shield": 35.0,
			"effect": {"status": "stun", "chance": 0.6, "duration": 1.5},
			"desc": "震荡 115 码内敌人，造成 150% 攻击伤害，获得 35 点护盾并尝试眩晕 1.5 秒。"},
		{"id": "shield_wall", "name": "盾墙冲撞", "cd": 9.0, "dmg": 1.2, "radius": 130.0, "max_targets": 0, "shield": 25.0,
			"effect": {"status": "armor_break", "chance": 0.8, "duration": 4.0},
			"desc": "冲撞 130 码内敌人，造成 120% 攻击伤害，获得 25 点护盾并尝试破甲 4 秒。"},
		{"id": "holy_burst", "name": "圣盾爆裂", "cd": 8.0, "dmg": 2.0, "radius": 120.0, "max_targets": 0, "shield": 20.0,
			"effect": {"status": "stun", "chance": 0.45, "duration": 1.3},
			"desc": "引爆圣盾，对 120 码内敌人造成 200% 攻击伤害，获得 20 点护盾并尝试眩晕 1.3 秒。"},
		{"id": "judgment", "name": "审判", "cd": 10.0, "dmg": 1.8, "radius": 125.0, "max_targets": 0, "shield": 30.0,
			"effect": {"status": "armor_break", "chance": 0.5, "duration": 3.0},
			"desc": "审判 125 码内敌人，造成 180% 攻击伤害，获得 30 点护盾并尝试破甲 3 秒。"},
	],
	"circle": [
		{"id": "meteor", "name": "陨火", "cd": 5.0, "dmg": 2.0, "radius": 165.0, "max_targets": 0, "shield": 0.0,
			"effect": {"status": "erosion", "chance": 0.8, "duration": 4.0, "value": 0.45},
			"desc": "在 165 码范围降下陨火，造成 200% 攻击伤害并尝试施加侵蚀 4 秒。"},
		{"id": "frost_nova", "name": "冰霜新星", "cd": 7.5, "dmg": 1.4, "radius": 150.0, "max_targets": 0, "shield": 0.0,
			"effect": {"status": "stun", "chance": 0.6, "duration": 1.5},
			"desc": "冻结 150 码内敌人，造成 140% 攻击伤害并尝试眩晕 1.5 秒。"},
		{"id": "arcane_barrage", "name": "奥术弹幕", "cd": 6.0, "dmg": 1.2, "radius": 190.0, "max_targets": 4, "shield": 0.0,
			"effect": {"status": "armor_break", "chance": 0.5, "duration": 3.5},
			"desc": "弹幕攻击 190 码内最多 4 名敌人，各受 120% 攻击伤害并尝试破甲 3.5 秒。"},
		{"id": "thunderstorm", "name": "雷暴", "cd": 8.5, "dmg": 1.6, "radius": 170.0, "max_targets": 4, "shield": 0.0,
			"effect": {"status": "stun", "chance": 0.4, "duration": 1.2},
			"desc": "雷击 170 码内最多 4 名敌人，各受 160% 攻击伤害并尝试眩晕 1.2 秒。"},
	],
	"diamond": [
		{"id": "pierce", "name": "穿云箭", "cd": 5.0, "dmg": 2.4, "radius": 180.0, "max_targets": 3, "shield": 0.0,
			"effect": {"status": "armor_break", "chance": 0.6, "duration": 4.0},
			"desc": "连射 180 码内最多 3 名敌人，每箭造成 240% 攻击伤害并尝试破甲 4 秒。"},
		{"id": "shock_arrow", "name": "震荡箭", "cd": 7.5, "dmg": 1.8, "radius": 200.0, "max_targets": 1, "shield": 0.0,
			"effect": {"status": "stun", "chance": 0.65, "duration": 1.6},
			"desc": "射击 200 码内最近的一名敌人，造成 180% 攻击伤害并尝试眩晕 1.6 秒。"},
		{"id": "arrow_rain", "name": "箭雨", "cd": 6.5, "dmg": 1.1, "radius": 170.0, "max_targets": 5, "shield": 0.0,
			"effect": {"status": "erosion", "chance": 0.5, "duration": 4.0, "value": 0.35},
			"desc": "箭雨覆盖 170 码内最多 5 名敌人，各受 110% 攻击伤害并尝试侵蚀 4 秒。"},
		{"id": "hunters_mark", "name": "猎杀标记", "cd": 7.0, "dmg": 2.0, "radius": 190.0, "max_targets": 1, "shield": 0.0,
			"effect": {"status": "armor_break", "chance": 0.85, "duration": 5.0},
			"desc": "标记 190 码内最近敌人，造成 200% 攻击伤害并尝试破甲 5 秒。"},
	],
}

## 秘法：被动效果；effects 中 type 与 roguelike_sim.gd _collect_mods 对应。
const PASSIVES_BY_CLASS := {
	"triangle": [
		{"id": "bloodlust", "name": "嗜战", "desc": "攻击力 +8%。",
			"effects": [{"type": "atk_pct", "value": 8.0}]},
		{"id": "keen_edge", "name": "锋刃", "desc": "暴击伤害 +25%。",
			"effects": [{"type": "crit_dmg_add", "value": 25.0}]},
		{"id": "battle_trance", "name": "战意", "desc": "战技伤害 +15%。",
			"effects": [{"type": "skill_dmg_pct", "value": 15.0}]},
		{"id": "tough", "name": "坚韧", "desc": "防御 +12%。",
			"effects": [{"type": "def_pct", "value": 12.0}]},
	],
	"square": [
		{"id": "bulwark", "name": "壁垒", "desc": "防御 +15%。",
			"effects": [{"type": "def_pct", "value": 15.0}]},
		{"id": "retribution", "name": "反击", "desc": "格挡值 +15。",
			"effects": [{"type": "block_value_add", "value": 15.0}]},
		{"id": "last_guard", "name": "守护", "desc": "生命上限 +12%。",
			"effects": [{"type": "hp_pct", "value": 12.0}]},
		{"id": "shield_mastery", "name": "盾术", "desc": "护盾获取 +25%，每波开始获得 10 点护盾。",
			"effects": [{"type": "shield_gain_pct", "value": 25.0}, {"type": "wave_shield", "value": 10.0}]},
	],
	"circle": [
		{"id": "arcane", "name": "奥术", "desc": "元素精通 +40。",
			"effects": [{"type": "mastery_add", "stat": "elem_mastery", "value": 40.0}]},
		{"id": "frostbite", "name": "霜寒", "desc": "命中 +15%。",
			"effects": [{"type": "effect_hit_add", "value": 15.0}]},
		{"id": "mana_surge", "name": "法力涌动", "desc": "战技冷却 -10%。",
			"effects": [{"type": "skill_haste", "value": 10.0}]},
		{"id": "fire_heart", "name": "炎心", "desc": "战技伤害 +18%。",
			"effects": [{"type": "skill_dmg_pct", "value": 18.0}]},
	],
	"diamond": [
		{"id": "precision_shot", "name": "命中射击", "desc": "命中 +10%。",
			"effects": [{"type": "effect_hit_add", "value": 10.0}]},
		{"id": "rapid", "name": "连射", "desc": "攻击速度 +10%。",
			"effects": [{"type": "atkspd_pct", "value": 10.0}]},
		{"id": "weakspot", "name": "弱点", "desc": "暴击伤害 +20%。",
			"effects": [{"type": "crit_dmg_add", "value": 20.0}]},
		{"id": "venom", "name": "淬毒", "desc": "命中 +15%。",
			"effects": [{"type": "effect_hit_add", "value": 15.0}]},
	],
}

## 局内古遗物：每清一波可在三选一里拿一个；当局再次拿到同名遗物会转为碎片。
const RELIC_RARITY := [
	{"name": "普通", "color": "c8d2de"},
	{"name": "稀有", "color": "5aa9ff"},
	{"name": "史诗", "color": "b78cff"},
]
const RELICS := [
	{"id": "war_banner", "name": "战旗", "rarity": 0, "shard": 10,
		"desc": "攻击力 +12%。", "effect": {"type": "atk_pct", "value": 12.0}},
	{"id": "swift_feather", "name": "疾风羽", "rarity": 0, "shard": 10,
		"desc": "攻击速度 +12%。", "effect": {"type": "atkspd_pct", "value": 12.0}},
	{"id": "iron_heart", "name": "铁心", "rarity": 0, "shard": 10,
		"desc": "防御 +15%。", "effect": {"type": "def_pct", "value": 15.0}},
	{"id": "giant_blood", "name": "巨人血", "rarity": 0, "shard": 10,
		"desc": "生命上限 +20%。", "effect": {"type": "hp_pct", "value": 20.0}},
	{"id": "spring_tear", "name": "泉泪", "rarity": 0, "shard": 10,
		"desc": "自回血 +0.8/秒。", "effect": {"type": "regen_add", "value": 0.8}},
	{"id": "crit_eye", "name": "会心之眼", "rarity": 1, "shard": 20,
		"desc": "会心率 +8%。", "effect": {"type": "crit_rate_add", "value": 8.0}},
	{"id": "heavy_strike", "name": "重击符", "rarity": 1, "shard": 20,
		"desc": "会心伤害 +25%。", "effect": {"type": "crit_dmg_add", "value": 25.0}},
	{"id": "wave_ward", "name": "守护符", "rarity": 1, "shard": 20,
		"desc": "每波开始时获得 20 点护盾。", "effect": {"type": "wave_shield", "value": 20.0}},
	{"id": "echo_stone", "name": "回响石", "rarity": 1, "shard": 20,
		"desc": "全体战技冷却缩短 15%。", "effect": {"type": "skill_haste", "value": 15.0}},
	{"id": "soldier_flag", "name": "兵势旗", "rarity": 1, "shard": 20,
		"desc": "每枚小兵棋子的增伤额外 +5%。", "effect": {"type": "soldier_bonus_pct", "value": 5.0}},
	{"id": "horseshoe", "name": "马蹄铁", "rarity": 1, "shard": 20,
		"desc": "每枚马棋子的技能急速额外 +5%。", "effect": {"type": "horse_bonus_pct", "value": 5.0}},
	{"id": "venom_core", "name": "玄毒珠", "rarity": 2, "shard": 40,
		"desc": "效果命中 +20%。", "effect": {"type": "effect_hit_add", "value": 20.0}},
	{"id": "calm_jade", "name": "静心玉", "rarity": 2, "shard": 40,
		"desc": "效果抵抗 +20%。", "effect": {"type": "effect_resist_add", "value": 20.0}},
	{"id": "blood_edge", "name": "血刃", "rarity": 2, "shard": 40,
		"desc": "对处于破甲或侵蚀的敌人伤害 +15%。", "effect": {"type": "afflicted_dmg_pct", "value": 15.0}},
	{"id": "arcane_core", "name": "奥术核", "rarity": 2, "shard": 40,
		"desc": "战技伤害 +20%。", "effect": {"type": "skill_dmg_pct", "value": 20.0}},
]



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
	if stat == "regen":
		return "%s +%.1f/秒" % [label, value]
	if stat in PCT_STATS:
		return "%s +%.1f%%" % [label, value]
	if stat in ["atk", "def", "hp"] or stat in POINT_STATS:
		return "%s +%d" % [label, int(round(value))]
	return "%s +%s" % [label, str(value)]


static func enemy_block_slot_offset(index: int, total: int) -> Vector2:
	var n := clampi(total, 1, 4)
	var angles: Array = BLOCK_ARC_ANGLES.get(n, BLOCK_ARC_ANGLES[1])
	var a := float(angles[posmod(index, angles.size())])
	return Vector2(-cos(a) * BLOCK_ARC_RADIUS, sin(a) * BLOCK_ARC_RADIUS)


static func empty_equipment() -> Dictionary:
	var eq: Dictionary = {}
	for slot in EQUIP_SLOTS:
		eq[slot] = {}
	return eq


## 槽位强化等级表：{slot: 等级}，缺省槽位为 0。
static func empty_slot_enhance() -> Dictionary:
	var levels: Dictionary = {}
	for slot in EQUIP_SLOTS:
		levels[slot] = 0
	return levels


static func clean_slot_enhance(raw) -> Dictionary:
	var out := empty_slot_enhance()
	if raw is Dictionary:
		for slot in EQUIP_SLOTS:
			out[slot] = clampi(int((raw as Dictionary).get(slot, 0)), 0, MAX_ENHANCE)
	return out


static func slot_enhance_level(levels, slot: String) -> int:
	if levels is Dictionary:
		return clampi(int((levels as Dictionary).get(slot, 0)), 0, MAX_ENHANCE)
	return 0


## 所有职业的槽位强化等级表：{ class_id: { slot: 等级 } }。
static func empty_enhance_levels() -> Dictionary:
	var out: Dictionary = {}
	for cls in CLASSES:
		out[String(cls.get("id", ""))] = empty_slot_enhance()
	return out


static func clean_enhance_levels(raw) -> Dictionary:
	var out := empty_enhance_levels()
	if raw is Dictionary:
		for cid in out.keys():
			out[cid] = clean_slot_enhance((raw as Dictionary).get(cid, {}))
	return out


## 把槽位强化等级写入装备副本，供只读取 item["enhance"] 的牌面/词条展示复用。
static func with_slot_enhance(item: Dictionary, levels, slot: String) -> Dictionary:
	if item.is_empty():
		return {}
	var out: Dictionary = item.duplicate(true)
	out["enhance"] = slot_enhance_level(levels, slot)
	return out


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
	if stat in PCT_STATS:
		return roundf(value * 10.0) / 10.0
	return roundf(value)


static func _roll_range(rng: RandomNumberGenerator, stat: String, pair: Array) -> float:
	var lo := float(pair[0]) if pair.size() > 0 else 1.0
	var hi := float(pair[1]) if pair.size() > 1 else lo
	var v := rng.randf_range(lo, hi)
	return maxf(0.1 if stat in PCT_STATS else 1.0, _round_stat(stat, v))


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


static func enhance_level(item: Dictionary) -> int:
	return clampi(int(item.get("enhance", 0)), 0, MAX_ENHANCE)


static func enhance_cost(level: int) -> int:
	return ENHANCE_COST_BASE + maxi(0, level)


static func enhanced_item(item: Dictionary, level: int) -> Dictionary:
	if item.is_empty():
		return {}
	var out: Dictionary = item.duplicate(true)
	out["enhance"] = clampi(level, 0, MAX_ENHANCE)
	return out


static func dismantle_stones(item: Dictionary) -> int:
	if item.is_empty():
		return 0
	var tier := clampi(int(item.get("rarity", 0)), 0, DISMANTLE_STONES_BY_RARITY.size() - 1)
	return int(DISMANTLE_STONES_BY_RARITY[tier])


static func _main_value_with_enhance(item: Dictionary, slot_level: int = -1) -> float:
	var main: Dictionary = item.get("main", {})
	if main.is_empty():
		return 0.0
	var base := float(main.get("value", 0.0))
	var slot := String(item.get("slot", ""))
	var step := float(ENHANCE_STEP.get(slot, 1.0))
	var level := clampi(slot_level, 0, MAX_ENHANCE) if slot_level >= 0 else enhance_level(item)
	return base + step * float(level)


static func is_compatible(item: Dictionary, class_id: String) -> bool:
	if item.is_empty():
		return false
	var slot := String(item.get("slot", ""))
	if slot in CLASS_SPECIFIC_SLOTS:
		return String(item.get("class_id", "")) == class_id
	return true


## 只洗子词条：主词条与副词条不变，子词条数量不变、重新随机属性与数值。
## locked_indices 为不参与重随的子词条下标列表。
static func reroll_subs(item: Dictionary, rng: RandomNumberGenerator, locked_indices: Array = []) -> Dictionary:
	if item.is_empty():
		return {}
	var out: Dictionary = item.duplicate(true)
	var tier := clampi(int(out.get("rarity", 0)), 0, RARITIES.size() - 1)
	var subs: Array = out.get("subs", [])
	var count := subs.size()
	if count <= 0:
		count = int(RARITIES[tier].get("subs", 1))
	var locked := {}
	for idx in clean_refine_locks(locked_indices, subs.size()):
		var i := int(idx)
		if i >= 0 and i < count:
			locked[i] = true
	var fresh: Array = []
	for i in count:
		if locked.has(i) and i < subs.size():
			fresh.append((subs[i] as Dictionary).duplicate(true))
		else:
			fresh.append(roll_affix(rng, tier))
	out["subs"] = fresh
	return out


static func refine_stone_cost(rarity: int, locked_count: int) -> int:
	var tier := clampi(rarity, 0, REFINE_BASE_COST_BY_RARITY.size() - 1)
	var locks := clampi(locked_count, 0, REFINE_MAX_LOCKS)
	var base := int(REFINE_BASE_COST_BY_RARITY[tier])
	return base * int(REFINE_LOCK_COST_MULT[locks])


## 锁定词条最多 4 条，且不能把全部子词条都锁死（至少留 1 条参与重随）。
static func clean_refine_locks(locked_indices, subs_count: int) -> Array:
	var out: Array = []
	var cap := mini(REFINE_MAX_LOCKS, maxi(0, subs_count - 1))
	for idx in locked_indices:
		var i := int(idx)
		if i < 0 or i >= subs_count or out.has(i):
			continue
		out.append(i)
		if out.size() >= cap:
			break
	return out


static func break_max_level_for(breakthroughs: int) -> int:
	return (maxi(0, breakthroughs) + 1) * BREAK_STEP_LEVELS


static func break_class_stat_cap(breakthroughs: int) -> int:
	return (maxi(0, breakthroughs) + 1) * BREAK_CLASS_CAP_PER_BREAK


static func breakthrough_cost(breakthroughs: int) -> int:
	return BREAK_BREAKTHROUGH_COST_BASE + maxi(0, breakthroughs) * BREAK_BREAKTHROUGH_COST_BASE


static func break_class_total_upgrades(upgrades, class_id: String) -> int:
	var clean := clean_break_upgrades(upgrades)
	var row: Dictionary = clean.get(class_id, {})
	var total := 0
	for stat in BREAK_STAT_KEYS:
		total += int(row.get(stat, 0))
	return total


static func break_needs_breakthrough(upgrades, breakthroughs: int) -> bool:
	return break_level_from_upgrades(upgrades) >= break_max_level_for(breakthroughs)


static func item_stat_entries(item: Dictionary, slot_level: int = -1) -> Array:
	var out: Array = []
	if item.is_empty():
		return out
	if item.has("main"):
		var main: Dictionary = item["main"]
		var stat := String(main.get("stat", ""))
		var value := _main_value_with_enhance(item, slot_level)
		out.append({"stat": stat, "value": value})
	if item.has("sub"):
		out.append(item["sub"])
	for entry in item.get("subs", []):
		out.append(entry)
	return out


## 词条展示数据：主词条（含强化加成）/副词条/子词条；label 固定为「主词条」「副词条」「子词条」，由界面按层级设字号。
static func affix_entries(item: Dictionary, slot_level: int = -1) -> Array:
	var out: Array = []
	if item.is_empty():
		return out
	var main: Dictionary = item.get("main", {})
	if not main.is_empty():
		var main_stat := String(main.get("stat", ""))
		var main_val := _main_value_with_enhance(item, slot_level)
		out.append({"kind": "main", "label": "主词条", "stat": main_stat,
			"value": main_val,
			"text": stat_value_text(main_stat, main_val)})
	var sub: Dictionary = item.get("sub", {})
	if not sub.is_empty():
		var sub_stat := String(sub.get("stat", ""))
		var sub_val := float(sub.get("value", 0.0))
		out.append({"kind": "sub", "label": "副词条", "stat": sub_stat, "value": sub_val,
			"text": stat_value_text(sub_stat, sub_val)})
	for s in item.get("subs", []):
		var sdict: Dictionary = s
		var s_stat := String(sdict.get("stat", ""))
		var s_val := float(sdict.get("value", 0.0))
		out.append({"kind": "subs", "label": "子词条", "stat": s_stat, "value": s_val,
			"text": stat_value_text(s_stat, s_val)})
	return out


static func item_lines(item: Dictionary) -> Array:
	if item.is_empty():
		return []
	var out: Array = [String(item.get("name", "?"))]
	for entry in affix_entries(item):
		out.append("%s｜%s" % [String(entry.get("label", "")), String(entry.get("text", ""))])
	return out


static func skills_of(class_id: String) -> Array:
	return SKILLS_BY_CLASS.get(class_id, SKILLS_BY_CLASS["triangle"])


static func passives_of(class_id: String) -> Array:
	return PASSIVES_BY_CLASS.get(class_id, PASSIVES_BY_CLASS["triangle"])


static func default_skills_for(class_id: String) -> Array:
	var out: Array = []
	for sk in skills_of(class_id):
		out.append(String(sk.get("id", "")))
		if out.size() >= MAX_ACTIVE_SKILLS:
			break
	return out


static func default_passives_for(class_id: String) -> Array:
	var out: Array = []
	for ps in passives_of(class_id):
		out.append(String(ps.get("id", "")))
		if out.size() >= 2:
			break
	return out


## 破局者等级对应的秘法上限：初始 2，每升 1 级 +1，最高 4（升级不回退）。
static func break_passive_cap(level: int) -> int:
	return clampi(2 + (maxi(1, level) - 1), 2, MAX_PASSIVES)


static func break_stat_cost(_stat: String) -> int:
	return int(BREAK_STAT_COSTS.get(_stat, 2))


## 破局者强化存档结构：{class_id: {"atk": 等级, "def": 等级, "hp": 等级}}。
static func empty_break_upgrades() -> Dictionary:
	var out: Dictionary = {}
	for cls in CLASSES:
		out[String(cls.get("id", "triangle"))] = {"atk": 0, "def": 0, "hp": 0}
	return out


static func clean_break_upgrades(raw) -> Dictionary:
	var out := empty_break_upgrades()
	if not (raw is Dictionary):
		return out
	for cid in out.keys():
		var src = (raw as Dictionary).get(cid, {})
		if not (src is Dictionary):
			continue
		for stat in BREAK_STAT_KEYS:
			out[cid][stat] = maxi(0, int((src as Dictionary).get(stat, 0)))
	return out


## 旧版全局破局者等级迁移：把多出来的等级按顺序折算到四项职业的基础强化里，等级不丢。
static func legacy_break_upgrades(level: int) -> Dictionary:
	var out := empty_break_upgrades()
	var remaining := maxi(0, level - 1)
	for cls in CLASSES:
		var cid := String(cls.get("id", "triangle"))
		for stat in BREAK_STAT_KEYS:
			if remaining <= 0:
				return out
			out[cid][stat] = int(out[cid][stat]) + 1
			remaining -= 1
	return out


## 破局者等级（账号通用）= 1 + 四个职业所有属性强化次数总和。
static func break_level_from_upgrades(upgrades) -> int:
	var clean := clean_break_upgrades(upgrades)
	var total := 0
	for cid in clean.keys():
		for stat in BREAK_STAT_KEYS:
			total += int(clean[cid].get(stat, 0))
	return 1 + total


static func break_stat_mult(class_id: String, upgrades, stat: String) -> float:
	var mults := break_class_mults(class_id, upgrades)
	return float(mults.get(stat, 1.0))


static func break_class_mults(class_id: String, upgrades) -> Dictionary:
	var clean := clean_break_upgrades(upgrades)
	var row: Dictionary = clean.get(class_id, clean.get("triangle", {}))
	var base: Dictionary = BREAK_LEVEL_CLASS_MULT.get(class_id, BREAK_LEVEL_CLASS_MULT["triangle"])
	var out: Dictionary = {}
	for stat in BREAK_STAT_KEYS:
		out[stat] = float(base.get(stat, 1.0)) + BREAK_STAT_UPGRADE_STEP * float(int(row.get(stat, 0)))
	return out


## 清掉第 wave 波时发放的残片；不是 5 的倍数时返回 0。
static func wave_shard_reward(wave_cleared: int) -> int:
	if wave_cleared <= 0 or wave_cleared % WAVE_SHARD_BLOCK != 0:
		return 0
	return int(wave_cleared / WAVE_SHARD_BLOCK)


static func base_skills_of(class_id: String) -> Array:
	return BASE_SKILLS_BY_CLASS.get(class_id, BASE_SKILLS_BY_CLASS["triangle"])


static func base_skill_ids_for(class_id: String) -> Array:
	var out: Array = []
	for sk in base_skills_of(class_id):
		out.append(String(sk.get("id", "")))
	return out


static func skill_by_id(class_id: String, skill_id: String) -> Dictionary:
	for sk in skills_of(class_id):
		if String(sk.get("id", "")) == skill_id:
			return sk
	for sk in base_skills_of(class_id):
		if String(sk.get("id", "")) == skill_id:
			return sk
	return {}


static func passive_by_id(class_id: String, passive_id: String) -> Dictionary:
	for ps in passives_of(class_id):
		if String(ps.get("id", "")) == passive_id:
			return ps
	return {}


static func relic_by_id(relic_id: String) -> Dictionary:
	for r in RELICS:
		if String(r.get("id", "")) == relic_id:
			return r
	return {}


static func relic_rarity_info(relic: Dictionary) -> Dictionary:
	var idx := clampi(int(relic.get("rarity", 0)), 0, RELIC_RARITY.size() - 1)
	return RELIC_RARITY[idx]
