class_name CardData

## 卡牌静态数据表，由 Python 版 game.py 的 create_deck() 逐张移植。
## 一副牌共 122 张：基本牌 63 + 锦囊牌 39 + 装备牌 20。
## create_deck() 返回固定顺序的牌堆，洗牌由引擎自行负责。
##
## 字典字段：card_id / suit / number / card_type / kind / name / attack_range。
## 学科【肘】（文肘 / 理肘 / 体肘）的 name 仍是「肘」，额外带 variant = "文"/"理"/"体"，
## 这样无特殊学科技能时它们和普通【肘】走完全相同的规则与 AI 分支。
## kind 的取值依赖 card_type 对应的枚举（BasicKind / StratagemKind / EquipKind），
## 三者可能存在相同的整数，判断牌义时必须先看 card_type 再看 kind。
## number 用 2~13 表示 2~K，1 表示 A（牌堆里只有【直升机】的黑桃 A 会用到）。

enum Suit {
	SPADES = 0, ## 黑桃
	HEARTS = 1, ## 红桃
	CLUBS = 2, ## 梅花
	DIAMONDS = 3, ## 方块
}

enum CardType {
	BASIC = 0, ## 基本牌
	STRATAGEM = 1, ## 锦囊牌
	EQUIPMENT = 2, ## 装备牌
}

enum BasicKind {
	ATTACK = 0, ## 肘
	DODGE = 1, ## 闪
	PEACH = 2, ## 大台北
	YOXI = 3, ## 哟西（回复 2 点体力）
}

enum StratagemKind {
	DUEL = 0, ## 垫脚
	BARBARIAN = 1, ## 跑操
	ARCHERY = 2, ## 月考
	DRAW2 = 3, ## 底盘
	DISCARD = 4, ## 小测
	STEAL = 5, ## 融侨楼废墟
	PEACH_GARDEN = 6, ## 放假
	BORROW_SWORD = 7, ## 借刀杀人
	NULLIFICATION = 8, ## 烦死了
	HARVEST = 9, ## 家委会（五谷丰登）
	INDULGENCE = 10, ## 音乐（乐不思蜀）
	LIGHTNING = 11, ## 直升机（闪电）
	VOID = 12, ## 无（弃延时锦囊 / 受伤时变摸牌）
	DELAY = 13, ## 延时锦囊（3 回合后摸 3 张）
	DICE = 14, ## 骰子（猜 6 点，中了 1 伤害，没中摸 1）
	PHYSICS = 15,
	MATH = 16,
	CHEMISTRY = 17,
}

enum EquipKind {
	WEAPON = 0, ## 武器
	ARMOR = 1, ## 防具
	HORSE_PLUS = 2, ## +1 马
	HORSE_MINUS = 3, ## -1 马
}

const DECK_SIZE := 122
const ELBOW_VARIANTS := ["文", "理", "体"]

const SUIT_CN := ["黑桃", "红桃", "梅花", "方块"] ## 下标与 Suit 枚举一致
const TYPE_CN := {CardType.BASIC: "基本牌", CardType.STRATAGEM: "锦囊牌",
		CardType.EQUIPMENT: "装备牌"}

## 花色 → 颜色。红桃/方块为红色，黑桃/梅花为黑色。
static func suit_color(suit: int) -> String:
	if suit == Suit.HEARTS or suit == Suit.DIAMONDS:
		return "red"
	return "black"


static func suit_name(suit: int) -> String:
	return String(SUIT_CN[suit]) if suit >= 0 and suit < SUIT_CN.size() else "?"


static func rank_label(number: int) -> String:
	if number == 1:
		return "A"
	return String({11: "J", 12: "Q", 13: "K"}.get(number, str(number)))


## 构造完整牌堆（122 张），card_id 按加入顺序从 0 递增。
static func create_deck() -> Array[Dictionary]:
	var deck: Array[Dictionary] = []

	_append_attacks(deck)
	_append_dodges(deck)
	_append_peaches(deck)
	_append_stratagems(deck)
	_append_equipment(deck)
	# 旧卡编号保持不变。学科独立于肘的 variant。
	for spec in [[StratagemKind.PHYSICS, "物竞", 7, Suit.HEARTS, Suit.SPADES],
			[StratagemKind.MATH, "数竞", 8, Suit.DIAMONDS, Suit.CLUBS],
			[StratagemKind.CHEMISTRY, "化竞", 9, Suit.HEARTS, Suit.CLUBS]]:
		for suit in spec.slice(3):
			_add_card(deck, suit, spec[2], CardType.STRATAGEM, spec[0], spec[1], 0)
			deck.back()["subject"] = spec[1].left(1)

	assert(deck.size() == DECK_SIZE, "牌堆数量应为 %d，实际为 %d" % [DECK_SIZE, deck.size()])
	return deck


## 26 张【肘】：普通 11 张 + 文肘 5 张 + 理肘 5 张 + 体肘 5 张。
## 花色与点数仍与 game.py 的 attack_numbers / attack_suits 完全一致。
static func _append_attacks(deck: Array[Dictionary]) -> void:
	var attack_numbers: Array[int] = [
		8, 9, 10, 11, 12, 13, 2, 3, 4, 5, 6, 7, 8, 9, 10,
		2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12
	]
	var attack_suits: Array[int] = []
	_repeat_suit(Suit.SPADES, 7, attack_suits)
	_repeat_suit(Suit.CLUBS, 7, attack_suits)
	_repeat_suit(Suit.HEARTS, 3, attack_suits)
	_repeat_suit(Suit.DIAMONDS, 3, attack_suits)
	_repeat_suit(Suit.SPADES, 3, attack_suits)
	_repeat_suit(Suit.CLUBS, 3, attack_suits)

	for i in attack_numbers.size():
		var variant := ""
		if i >= 11 and i < 16:
			variant = "文"
		elif i >= 16 and i < 21:
			variant = "理"
		elif i >= 21:
			variant = "体"
		_add_card(deck, attack_suits[i], attack_numbers[i], CardType.BASIC, BasicKind.ATTACK, "肘", 0, variant)


## 22 张【闪】：红桃 2-12 共 11 张，方块 K、2-11 共 11 张。
static func _append_dodges(deck: Array[Dictionary]) -> void:
	var dodge_numbers: Array[int] = [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
	for i in dodge_numbers.size():
		var suit: int = Suit.HEARTS if i < 11 else Suit.DIAMONDS
		_add_card(deck, suit, dodge_numbers[i], CardType.BASIC, BasicKind.DODGE, "闪", 0)


## 14 张【大台北】：红桃 3,4,6,8,9,10,J 与 方块 2-8。
static func _append_peaches(deck: Array[Dictionary]) -> void:
	var peach_numbers: Array[int] = [3, 4, 6, 8, 9, 10, 11, 2, 3, 4, 5, 6, 7, 8]
	for i in peach_numbers.size():
		var suit: int = Suit.HEARTS if i < 7 else Suit.DIAMONDS
		_add_card(deck, suit, peach_numbers[i], CardType.BASIC, BasicKind.PEACH, "大台北", 0)
	## 哟西：自创的基本牌，一次回复 2 点体力。
	_add_card(deck, Suit.HEARTS, 2, CardType.BASIC, BasicKind.YOXI, "哟西", 0)


## 33 张锦囊牌。
static func _append_stratagems(deck: Array[Dictionary]) -> void:
	# 垫脚 x3
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.DUEL, "垫脚", [
		[Suit.SPADES, 7], [Suit.CLUBS, 8], [Suit.DIAMONDS, 9]
	])
	# 跑操 x2
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.BARBARIAN, "跑操", [
		[Suit.SPADES, 10], [Suit.CLUBS, 11]
	])
	# 月考 x1
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.ARCHERY, "月考", [
		[Suit.HEARTS, 12]
	])
	# 底盘 x4
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.DRAW2, "底盘", [
		[Suit.HEARTS, 3], [Suit.HEARTS, 4], [Suit.HEARTS, 5], [Suit.HEARTS, 6]
	])
	# 小测 x5
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.DISCARD, "小测", [
		[Suit.SPADES, 3], [Suit.CLUBS, 4], [Suit.DIAMONDS, 5], [Suit.SPADES, 6], [Suit.CLUBS, 7]
	])
	# 融侨楼废墟 x4
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.STEAL, "融侨楼废墟", [
		[Suit.SPADES, 5], [Suit.CLUBS, 6], [Suit.DIAMONDS, 7], [Suit.SPADES, 8]
	])
	# 放假 x1
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.PEACH_GARDEN, "放假", [
		[Suit.HEARTS, 7]
	])
	# 借刀杀人 x2
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.BORROW_SWORD, "借刀杀人", [
		[Suit.DIAMONDS, 8], [Suit.CLUBS, 9]
	])
	# 烦死了 x4
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.NULLIFICATION, "烦死了", [
		[Suit.SPADES, 10], [Suit.CLUBS, 11], [Suit.SPADES, 12], [Suit.CLUBS, 13]
	])
	# 家委会 x2（五谷丰登）
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.HARVEST, "家委会", [
		[Suit.HEARTS, 3], [Suit.HEARTS, 4]
	])
	# 音乐 x3（乐不思蜀，延时锦囊）
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.INDULGENCE, "音游", [
		[Suit.SPADES, 6], [Suit.HEARTS, 6], [Suit.CLUBS, 6]
	])
	# 直升机 x2（闪电，延时锦囊）
	_add_pairs(deck, CardType.STRATAGEM, StratagemKind.LIGHTNING, "直升机", [
		[Suit.SPADES, 1], [Suit.CLUBS, 2]
	])


## 20 张装备牌：武器 10 + 防具 4 + +1 马 3 + -1 马 3。
static func _append_equipment(deck: Array[Dictionary]) -> void:
	# 武器：[名称, 攻击范围, 花色, 点数]
	var weapons := [
		["青龙偃月刀", 3, Suit.SPADES, 5],
		["雌雄双股剑", 2, Suit.SPADES, 2],
		["寒冰剑", 2, Suit.SPADES, 3],
		["青釭剑", 2, Suit.SPADES, 6],
		["贯石斧", 3, Suit.DIAMONDS, 5],
		["诸葛连弩", 1, Suit.CLUBS, 2],
		["丈八蛇矛", 3, Suit.SPADES, 11],
		["方天画戟", 4, Suit.DIAMONDS, 11],
		["麒麟弓", 5, Suit.HEARTS, 5],
		["朱雀羽扇", 4, Suit.DIAMONDS, 12],
	]
	for weapon in weapons:
		_add_card(deck, int(weapon[2]), int(weapon[3]), CardType.EQUIPMENT, EquipKind.WEAPON,
				String(weapon[0]), int(weapon[1]))

	# 防具：[名称, 花色, 点数]
	var armors := [
		["八卦阵", Suit.SPADES, 2],
		["仁王盾", Suit.CLUBS, 3],
		["藤甲", Suit.SPADES, 4],
		["白银狮子", Suit.CLUBS, 12],
	]
	for armor in armors:
		_add_card(deck, int(armor[1]), int(armor[2]), CardType.EQUIPMENT, EquipKind.ARMOR,
				String(armor[0]), 0)

	# +1 马
	var horses_plus := [
		["绝影", Suit.CLUBS, 5],
		["爪黄飞电", Suit.SPADES, 9],
		["的卢", Suit.DIAMONDS, 13],
	]
	for horse in horses_plus:
		_add_card(deck, int(horse[1]), int(horse[2]), CardType.EQUIPMENT, EquipKind.HORSE_PLUS,
				String(horse[0]), 0)

	# -1 马
	var horses_minus := [
		["赤兔", Suit.HEARTS, 5],
		["大宛", Suit.SPADES, 13],
		["紫骍", Suit.DIAMONDS, 10],
	]
	for horse in horses_minus:
		_add_card(deck, int(horse[1]), int(horse[2]), CardType.EQUIPMENT, EquipKind.HORSE_MINUS,
				String(horse[0]), 0)


static func _add_pairs(
		deck: Array[Dictionary],
		card_type: int,
		kind: int,
		card_name: String,
		pairs: Array) -> void:
	for pair in pairs:
		_add_card(deck, int(pair[0]), int(pair[1]), card_type, kind, card_name, 0)


static func _repeat_suit(suit: int, count: int, out: Array[int]) -> void:
	for _i in count:
		out.append(suit)


static func _add_card(
		deck: Array[Dictionary],
		suit: int,
		number: int,
		card_type: int,
		kind: int,
		card_name: String,
		attack_range: int,
		variant: String = "") -> void:
	var card := {
		"card_id": deck.size(),
		"suit": suit,
		"number": number,
		"card_type": card_type,
		"kind": kind,
		"name": card_name,
		"attack_range": attack_range,
	}
	if variant != "":
		card["variant"] = variant
	deck.append(card)


## 牌名 -> 规则说明。悬停提示、右键查牌和「牌义」图鉴都读这张表。
## 移植自 Python 版 game.py 的 CARD_DESC / EQUIP_DESC。
const COMPETITION_DESC := "单目标普通锦囊。指定自己以外的一名存活角色，可选队友，无距离限制。先结算【烦死了】，双方再各自暗选虚拟【肘】或【闪】，锁定后同时公开。空手也可选择，不消耗牌，无花色、点数，不算使用或打出。选择相同，使用者对目标造成 1 点伤害。不同则无伤害。超时或由电脑操作时随机选择。"
const CARD_DESC := {
	"物竞": "物理竞赛。" + COMPETITION_DESC,
	"数竞": "数学竞赛。" + COMPETITION_DESC,
	"化竞": "化学竞赛。" + COMPETITION_DESC,
	"肘": "出牌阶段，对攻击范围内的一名角色使用。目标需打出【闪】，否则受到 1 点伤害。",
	"文肘": "出牌阶段，对攻击范围内的一名角色使用。目标需打出【闪】，否则受到 1 点伤害。无对应学科技能时与普通【肘】完全相同。",
	"理肘": "出牌阶段，对攻击范围内的一名角色使用。目标需打出【闪】，否则受到 1 点伤害。无对应学科技能时与普通【肘】完全相同。",
	"体肘": "出牌阶段，对攻击范围内的一名角色使用。目标需打出【闪】，否则受到 1 点伤害。无对应学科技能时与普通【肘】完全相同。",
	"闪": "当你成为【肘】的目标时打出，抵消此【肘】。",
	"大台北": "出牌阶段或有人濒死时使用，回复 1 点体力。",
	"哟西": "出牌阶段，对自己使用，回复 2 点体力（不超过体力上限）。",
	"垫脚": "出牌阶段，对一名其他角色使用。双方轮流打出【肘】，先不出者受到 1 点伤害。",
	"跑操": "出牌阶段，对所有其他角色使用。每人需打出一张【肘】，否则受到 1 点伤害。",
	"月考": "出牌阶段，对所有其他角色使用。每人需打出一张【闪】，否则受到 1 点伤害。",
	"底盘": "出牌阶段，对自己使用。摸两张牌。原牌均为红色。黑牌转化时点数不变，本次随机视为红桃或方块，各占一半。",
	"小测": "出牌阶段，对距离 1 以内的一名其他角色使用。弃置其区域里的一张牌。",
	"融侨楼废墟": "出牌阶段，对距离 1 以内的一名其他角色使用。获得其区域里的一张牌。",
	"放假": "所有受伤角色依次回复 1 点体力。每人回复前可分别抵消。",
	"借刀杀人": "出牌阶段，对装备区里有武器的一名其他角色使用。令其对指定目标出【肘】，否则将武器交给你。",
	"烦死了": "任何人可在锦囊生效前打出。群体锦囊仅抵消对当前角色的效果。可连续反制，奇数抵消、偶数恢复。延时锦囊仅在判定牌公布前的判定窗口可抵消，放置时不能抵消。从当前目标起按座次询问，不可连续反制自己的牌。",
	"家委会": "出牌阶段，对所有角色使用。亮出等同存活人数的牌，按行动顺序各选一张。",
	"音游": "出牌阶段，对一名其他角色使用，放入其判定区。判定红桃：完美，本回合不受影响；方块：本回合不能摸牌；黑桃：本回合不能使用技能；梅花：跳过回合并失去 1 点体力。",
	"直升机": "出牌阶段，对自己使用，放入判定区。判定为黑桃 2~9 时受 3 点雷电伤害，否则顺座传给首名没有直升机的其他存活角色，无人可接则弃置。",
	"青龙偃月刀": "攻击范围 3。当你使用的【肘】被【闪】抵消时，你可以立即对该目标再使用一张【肘】。",
	"雌雄双股剑": "（本版还没做这条特效）攻击范围 2。你使用【肘】指定异性角色为目标后，可令其弃一张牌或让你摸一张牌。",
	"寒冰剑": "攻击范围 2。当你造成伤害时，可改为弃置目标的两张牌。",
	"青釭剑": "攻击范围 2。你使用【肘】无视目标的防具。",
	"贯石斧": "攻击范围 3。当你使用的【肘】被【闪】抵消时，可弃两张牌令此【肘】强制命中。",
	"诸葛连弩": "攻击范围 1。你使用【肘】无次数限制。",
	"丈八蛇矛": "攻击范围 3。你可以将两张手牌当【肘】使用或打出。",
	"方天画戟": "攻击范围 4。当你使用的【肘】是最后一张手牌时，可额外指定至多两个目标。",
	"麒麟弓": "攻击范围 5。当你使用【肘】对目标造成伤害时，可弃置其装备区里的一匹坐骑。",
	"朱雀羽扇": "攻击范围 4。你可以将一张普通【肘】当火属性【肘】使用。",
	"八卦阵": "当你需要打出【闪】时，可进行判定：红色则视为打出了一张【闪】。",
	"仁王盾": "锁定技，黑色的【肘】对你无效。",
	"藤甲": "【跑操】【月考】和普通【肘】对你无效；但你受到火焰伤害时 +1。",
	"白银狮子": "锁定技，当你受到超过 1 点的伤害时，防止多余的伤害；当此牌离开装备区时，你回复 1 点体力。",
	"绝影": "+1 马。其他角色计算与你的距离时 +1。",
	"爪黄飞电": "+1 马。其他角色计算与你的距离时 +1。",
	"的卢": "+1 马。其他角色计算与你的距离时 +1。",
	"赤兔": "-1 马。你计算与其他角色的距离时 -1。",
	"大宛": "-1 马。你计算与其他角色的距离时 -1。",
	"紫骍": "-1 马。你计算与其他角色的距离时 -1。",
}

## 改名对照：新牌名 → 三国杀原牌名。没改名的牌不在表里。
## 这套梗名光看字面猜不出牌义（「融侨楼废墟」谁能想到是顺手牵羊），
## 所以悬停说明、右键查牌、图鉴都要把原名带上。
const CARD_ORIGIN := {
	"肘": "杀",
	"文肘": "杀",
	"理肘": "杀",
	"体肘": "杀",
	"大台北": "桃",
	"底盘": "无中生有",
	"融侨楼废墟": "顺手牵羊",
	"小测": "过河拆桥",
	"垫脚": "决斗",
	"跑操": "南蛮入侵",
	"月考": "万箭齐发",
	"家委会": "五谷丰登",
	"音游": "乐不思蜀",
	"放假": "桃园结义",
	"直升机": "闪电",
}


## 这张牌的原名，没改名返回空串。
static func origin_of(card_name: String) -> String:
	return String(CARD_ORIGIN.get(card_name, ""))


## 带原名的牌名：「肘（原【杀】）」，没改名的就只剩牌名。
static func titled(card_name: String) -> String:
	var origin := origin_of(card_name)
	return "%s（原【%s】）" % [card_name, origin] if origin != "" else card_name


## 带学科小字的展示名：普通牌返回 name，学科【肘】返回「文肘」/「理肘」/「体肘」。
static func display_name(card: Dictionary) -> String:
	var card_name := String(card.get("name", ""))
	var variant := String(card.get("variant", ""))
	if card_name == "肘" and variant != "":
		return variant + card_name
	return card_name


## 取牌上的学科小字；普通牌返回空串。
static func variant_of(card: Dictionary) -> String:
	if String(card.get("name", "")) != "肘":
		return ""
	return String(card.get("variant", ""))


## 这张牌的规则说明，查不到返回占位文案。
static func desc_of(card_name: String) -> String:
	if card_name == "桃园结义":
		card_name = "放假"
	return String(CARD_DESC.get(card_name, "无额外说明"))


## 悬停/查牌用的完整说明：牌名（原名）+ 花色点数类型 + 规则正文，共三行。
static func describe(card: Dictionary) -> String:
	if card.is_empty():
		return ""
	var card_name := display_name(card)
	var meta := "%s%s · %s" % [suit_name(int(card.get("suit", 0))),
			rank_label(int(card.get("number", 1))),
			String(TYPE_CN.get(int(card.get("card_type", -1)), "牌"))]
	var range := int(card.get("attack_range", 0))
	if range > 0:
		meta += " · 攻击范围 %d" % range
	return "%s\n%s\n%s" % [titled(card_name), meta, desc_of(card_name)]
