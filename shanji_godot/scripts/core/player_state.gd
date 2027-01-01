## 单个玩家的状态（从 game_engine.gd 的内部类抽出，行为不变）。
## engine 里用 `const PlayerState := preload(...)` 保 `GameEngine.PlayerState` 兼容。
extends RefCounted

## 单个玩家的完整状态。卡牌一律使用 Dictionary 表示。

var player_id: String = ""
var name: String = ""
var hero_name: String = ""
var hp: int = 0
var max_hp: int = 4
## 【真的在卖弱】挂在伤害来源身上的「弱」标记数
var weak_marks: int = 0
## 【古一中…】：本回合开始时快照的「原有手牌」id
var lin_origin_ids: Array[int] = []
## 被【卷死各位】废除的装备栏
var disabled_slots: Array[String] = []
## 手牌。equipment 各槽位存卡牌字典，空槽为 {}。
## 注：这里刻意不写 Array[Dictionary]——规则块（rules/）通过 e 从外部赋值/清空，
## 带类型的 Array 属性不接受跨脚本传来的无类型数组（会报 Invalid assignment）。
var hand_cards: Array = []
var equipment: Dictionary = {
	"weapon": {}, "armor": {}, "horse_plus": {}, "horse_minus": {},
}
## 判定区：延时锦囊（音乐 / 直升机）按使用顺序排队，回合开始时依次判定。
var judge_area: Array = []
## 【音游】方块判定：本回合不能摸牌
var no_draw: bool = false
## 【音游】黑桃判定：本回合不能使用技能
var sealed := false
var no_skills: bool = false:
	get:
		return sealed or no_skills
var shield := 0:
	set(value):
		shield = clampi(value,0,3) if hero_name == "林韩戈" else maxi(0,value)
var face_down := false
var extra_play := 0
var play_index := 0
var gifted := false
var demanded := false
var removed_cards: Array = []
var out_sources := {}
var favor := {}
var costs := {}
var flipped_skips := false
## Role 数值（-1 表示无身份）
var role: int = -1
var is_alive: bool = true
## 已阵亡
var is_dying: bool = false
## 濒死中
var marks: Dictionary = {}
var awakened := false
var wang_active := false
var bonus_limit := 0
var used_er := false
var pen_active := false
var gather_after := false
var jun: Array[Dictionary] = []
var aiwan_target := ""
var inspection := ""
var inspection_id := 0
var mission_complete := false
var granted_skills: Array[String] = []
var attack_used: int = 0
var recorded_names: Array[String] = []
var distant_damage := 0
## 孙权【制衡】每回合限一次的标记
var zhiheng_used: bool = false
## 余鑫【肘击】每回合限一次
var zhouji_used: bool = false
## 刘备【仁德】每回合限一次的标记
var rende_used: bool = false
## 周瑜【反间】每回合限一次的标记
var fanjian_used: bool = false
## 陈子谦【数字人生】攒下的「数字」标记，目前只做展示与计数。
var number_marks: int = 0
## 陈子谦【把你做成冰冰冰】的「秦」标记。
var qin_marks: int = 0
## 陈子谦【朕要诛你九族】：脱离濒死后就绪，限定技只能用一次。
var jiuzu_ready: bool = false
var jiuzu_used: bool = false
## 【延时锦囊】剩余回合数：每回合开始 -1，归零时摸 3 张并清空。
var delayed_draw: int = 0
## 单机战绩统计：本局造成的伤害 / 实际回复的体力（个人档案用）。
var damage_dealt: int = 0
var healing_done: int = 0

func flip() -> void:
	face_down = not face_down


func hand_limit() -> int:
	## 手牌上限 = 当前体力（至少保留 1 张，濒死/阵亡后不再弃牌）
	if hero_name == "林俊熙" and not no_skills:
		return jun.size()
	return maxi(1, hp) + bonus_limit + int(hero_name == "张启杰" and not no_skills)

func attack_range() -> int:
	## 攻击范围：武器 attack_range，无武器时为 1
	var weapon: Dictionary = equipment.get("weapon", {})
	if weapon.is_empty():
		return 1
	return int(weapon.get("attack_range", 1))

func has_weapon(weapon_name: String) -> bool:
	var weapon: Dictionary = equipment.get("weapon", {})
	return not weapon.is_empty() and str(weapon.get("name", "")) == weapon_name

func has_armor(armor_name: String) -> bool:
	var armor: Dictionary = equipment.get("armor", {})
	return not armor.is_empty() and str(armor.get("name", "")) == armor_name

func has_horse_plus() -> bool:
	return not equipment.get("horse_plus", {}).is_empty()

func has_horse_minus() -> bool:
	return not equipment.get("horse_minus", {}).is_empty()

func equipment_cards() -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	for slot in ["weapon", "armor", "horse_plus", "horse_minus"]:
		var card: Dictionary = equipment.get(slot, {})
		if not card.is_empty():
			cards.append(card)
	return cards

func distance_to(target_id: String, all_seat_order: Array, all_players: Dictionary) -> int:
	## 座位距离（取顺时针/逆时针较小者），再按马匹修正：
	## 目标的 +1 马使其更难够到，自己的 -1 马拉近距离。
	## 只统计存活玩家（死人不再隔开距离）。
	if target_id == player_id:
		return 0
	var order: Array[String] = []
	for pid in all_seat_order:
		var p = all_players.get(str(pid))
		if p != null and p.is_alive:
			order.append(str(pid))
	if not order.has(player_id) or not order.has(target_id):
		return 99
	var n := order.size()
	var my_idx := order.find(player_id)
	var their_idx := order.find(target_id)
	var clockwise := (their_idx - my_idx + n) % n
	var counter := (my_idx - their_idx + n) % n
	var base := mini(clockwise, counter)
	var target = all_players.get(target_id)
	if target != null and target.has_horse_plus():
		base += 1
	if has_horse_minus():
		base -= 1
	if not no_skills:
		if hero_name == "陈裕宸":
			base += 1
		if wang_active or used_er:
			base -= 1
	if target != null and not target.no_skills:
		if target.hero_name == "陈裕宸":
			base += 2
		if target.hero_name == "王熠" and not target.wang_active:
			base += 1
	return maxi(1, base)
