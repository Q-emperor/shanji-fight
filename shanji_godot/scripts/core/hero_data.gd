class_name HeroData

## 武将静态数据表，键为武将名。
## 字段：name / hp / max_hp / kingdom / gender / skills / skins。
## skills 每项为 {name, description, is_passive}，is_passive 为 true 表示锁定技或
## 无需主动发动的技能，引擎据此决定是否弹出选择框。
## max_hp 为普通角色体力上限，主公上限 +1 属于引擎逻辑，不在此表中体现。
## skins 每项为 {name, texture}。加皮肤只改这张表 + 往 assets/heroes/ 丢一张图，
## 选将、桌面玩家栏、皮肤按钮都是按数组长度自适应的，不需要动 UI 代码。
## 立绘一律用 .webp：同画质一张 PNG 要 2 MB，32 张会把安装包撑到翻倍，
## 转 WebP 后总共约 8 MB。原始 PNG 存在项目外的 _assets_png_source/ 里。
## 文件名一律用拼音：中文路径在打包与外部工具链里出过问题。

const KINGDOM_SHU := "蜀"
const KINGDOM_WEI := "魏"
## 自创角色不分魏蜀吴：神、星两档先占位，其余归「友」。
const KINGDOM_GOD := "神"
const KINGDOM_STAR := "星"
const KINGDOM_FRIEND := "友"
const KINGDOM_WU := "吴"

const HEROES := {
	"神·林慕远": {
		"name": "神·林慕远",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "神",
		"gender": "男",
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"skills": [
			{"name": "卷死各位", "description": "游戏开始时，你可以扣除 1 点体力上限，废除场上除你以外所有人的 1 个装备栏。", "is_passive": false},
			{"name": "真的在卖弱", "description": "当你受到伤害后，你给伤害来源一个「弱」标记；其回合结束后，移除其「弱」标记，并获得其所有手牌。", "is_passive": false},
			{"name": "古一中在恒一掌管底盘的神", "description": "你的回合开始时，当你的手牌数不超过你的体力值时，本回合你所有原有手牌（不包括摸牌阶段获得的牌）可当作【底盘】使用。", "is_passive": false},
		],
	},
	"陈子谦": {
		"name": "陈子谦",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "神",
		"gender": "男",
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"skills": [
			{
				"name": "Big胆",
				"description": "锁定技，你攻击范围内的、除你以外的角色无法对你使用【肘】【垫脚】和【音游】。",
				"is_passive": true,
			},
			{
				"name": "把你做成冰冰冰",
				"description": "你对其他角色每造成 1 点伤害或受到 1 点伤害后，获得 1 个「秦」标记。当你有「秦」标记时，若有以你为目标的【肘】，你可以弃置 1 个「秦」并选择：1. 使此【肘】对你失效；2. 接受此【肘】的伤害，并视为使用一张【月考】，当即生效。",
				"is_passive": true,
			},
			{
				"name": "朕要诛你九族",
				"description": "限定技，当你脱离濒死状态后，你可以发动：对全场除你以外的其他玩家造成 a+b 点伤害（a 为你当前体力，b 为你手牌的花色数）。",
				"is_passive": false,
			},
		],
	},

	"神·薛祺畅": {
		"name": "神·薛祺畅",
		"hp": 1,
		"max_hp": 1,
		## 自创武将，暂时没有阵营：图鉴里排在最后，选将池与三国武将一起随机。
		"kingdom": KINGDOM_GOD,
		"gender": "男",
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"skills": [
			{
				"name": "kamisama",
				"description": "锁定技：你受到的伤害视为1点；进入濒死状态时摸一张牌；脱离濒死状态后摸一张牌",
				"is_passive": true,
			},
			{
				"name": "全能的神",
				"description": "你的红桃牌均能当【大台北】使用；方片牌均能当【闪】使用；梅花牌均能当【肘】使用；黑桃牌均能当【烦死了】使用",
				"is_passive": true,
			},
			{
				"name": "般一",
				"description": "锁定技：回合外，当你的手牌数小于3张时，你将手牌摸至3张",
				"is_passive": true,
			},
		],
	},
	"王熠": {
		"name": "王熠",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_FRIEND,
		"gender": "男",
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"skills": [
			{
				"name": "爆发力",
				"description": "出牌阶段，你计算与其距离-1；回合结束后，其他角色计算与你的距离+1",
				"is_passive": true,
			},
			{
				"name": "意志力",
				"description": "当你对一名角色造成伤害后，你摸等同于此次伤害点数的牌；当你的体力值为1时，你的【肘】无距离限制且伤害+1",
				"is_passive": true,
			},
			{
				"name": "兵王",
				"description": "觉醒技·MVP：当你使用【肘】指定目标后，可扣置等同于其体力值张牌于其武器上；出牌阶段结束后，这些牌由该角色收回",
				"is_passive": true,
			},
		],
	},
	"余鑫": {
		"name": "余鑫",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_FRIEND,
		"gender": "男",
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"skills": [
			{
				"name": "肘击",
				"description": "出牌阶段限一次：你可以将自己至少一张【肘】视作一张【肘】使用",
				"is_passive": false,
			},
			{
				"name": "肘宗师",
				"description": "锁定技，回合内或回合外，你的攻击次数+1",
				"is_passive": true,
			},
		],
	},
	"刘备": {
		"name": "刘备",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_SHU,
		"gender": "男",
		"skins": [
			{"name": "仁德之主", "texture": "res://assets/heroes/liubei.webp"},
			{"name": "桃园煮酒", "texture": "res://assets/heroes/liubei_2.webp"},
		],
		"skills": [
			{
				"name": "仁德",
				"description": "出牌阶段，可将不超过2张手牌交给其他角色，每回合限一次",
				"is_passive": false,
			},
		],
	},
	"关羽": {
		"name": "关羽",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_SHU,
		"gender": "男",
		"skins": [
			{"name": "武圣临风", "texture": "res://assets/heroes/guanyu.webp"},
			{"name": "夜读春秋", "texture": "res://assets/heroes/guanyu_2.webp"},
		],
		"skills": [
			{
				"name": "武圣",
				"description": "你可以将一张红色牌当【肘】使用或打出",
				"is_passive": true,
			},
		],
	},
	"张飞": {
		"name": "张飞",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_SHU,
		"gender": "男",
		"skins": [
			{"name": "燕人咆哮", "texture": "res://assets/heroes/zhangfei.webp"},
			{"name": "长坂横矛", "texture": "res://assets/heroes/zhangfei_2.webp"},
		],
		"skills": [
			{
				"name": "咆哮",
				"description": "出牌阶段无次数限制地使用【肘】",
				"is_passive": true,
			},
		],
	},
	"赵云": {
		"name": "赵云",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_SHU,
		"gender": "男",
		"skins": [
			{"name": "银枪白袍", "texture": "res://assets/heroes/zhaoyun.webp"},
			{"name": "单骑救主", "texture": "res://assets/heroes/zhaoyun_2.webp"},
		],
		"skills": [
			{
				"name": "龙胆",
				"description": "你可以将【肘】当【闪】、【闪】当【肘】使用或打出",
				"is_passive": true,
			},
		],
	},
	"曹操": {
		"name": "曹操",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_WEI,
		"gender": "男",
		"skins": [
			{"name": "治世能臣", "texture": "res://assets/heroes/caocao.webp"},
			{"name": "横槊赋诗", "texture": "res://assets/heroes/caocao_2.webp"},
		],
		"skills": [
			{
				"name": "奸雄",
				"description": "当你受到伤害后，你可以获得造成此伤害的牌",
				"is_passive": false,
			},
		],
	},
	"司马懿": {
		"name": "司马懿",
		"hp": 3,
		"max_hp": 3,
		"kingdom": KINGDOM_WEI,
		"gender": "男",
		"skins": [
			{"name": "鹰视狼顾", "texture": "res://assets/heroes/simayi.webp"},
			{"name": "冢虎潜渊", "texture": "res://assets/heroes/simayi_2.webp"},
		],
		"skills": [
			{
				"name": "反馈",
				"description": "当你受到伤害后，你可以获得伤害来源的一张牌",
				"is_passive": false,
			},
		],
	},
	"夏侯惇": {
		"name": "夏侯惇",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_WEI,
		"gender": "男",
		"skins": [
			{"name": "独目刚烈", "texture": "res://assets/heroes/xiahoudun.webp"},
			{"name": "拔矢啖睛", "texture": "res://assets/heroes/xiahoudun_2.webp"},
		],
		"skills": [
			{
				"name": "刚烈",
				"description": "当你受到伤害后，你可以令伤害来源选择：弃置两张手牌或受到1点伤害",
				"is_passive": false,
			},
		],
	},
	"张辽": {
		"name": "张辽",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_WEI,
		"gender": "男",
		"skins": [
			{"name": "威震逍遥津", "texture": "res://assets/heroes/zhangliao.webp"},
			{"name": "夜突敌营", "texture": "res://assets/heroes/zhangliao_2.webp"},
		],
		"skills": [
			{
				"name": "突袭",
				"description": "（本版还没做这条规则）摸牌阶段少摸任意张牌，然后获得等量的其他角色的牌",
				"is_passive": false,
			},
		],
	},
	"孙权": {
		"name": "孙权",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_WU,
		"gender": "男",
		"skins": [
			{"name": "碧眼紫髯", "texture": "res://assets/heroes/sunquan.webp"},
			{"name": "临流引弓", "texture": "res://assets/heroes/sunquan_2.webp"},
		],
		"skills": [
			{
				"name": "制衡",
				"description": "出牌阶段限一次，你可以弃置任意张牌，然后摸等量的牌",
				"is_passive": false,
			},
		],
	},
	"甘宁": {
		"name": "甘宁",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_WU,
		"gender": "男",
		"skins": [
			{"name": "锦帆铃响", "texture": "res://assets/heroes/ganning.webp"},
			{"name": "百骑劫营", "texture": "res://assets/heroes/ganning_2.webp"},
		],
		"skills": [
			{
				"name": "奇袭",
				"description": "你可以将一张黑色牌当【小测】使用",
				"is_passive": false,
			},
		],
	},
	"吕蒙": {
		"name": "吕蒙",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_WU,
		"gender": "男",
		"skins": [
			{"name": "士别三日", "texture": "res://assets/heroes/lvmeng.webp"},
			{"name": "白衣渡江", "texture": "res://assets/heroes/lvmeng_2.webp"},
		],
		"skills": [
			{
				"name": "克己",
				"description": "若你于出牌阶段内未使用或打出过【肘】，则你跳过弃牌阶段",
				"is_passive": true,
			},
		],
	},
	"黄盖": {
		"name": "黄盖",
		"hp": 4,
		"max_hp": 4,
		"kingdom": KINGDOM_WU,
		"gender": "男",
		"skins": [
			{"name": "烈火忠骨", "texture": "res://assets/heroes/huanggai.webp"},
			{"name": "火船诈降", "texture": "res://assets/heroes/huanggai_2.webp"},
		],
		"skills": [
			{
				"name": "苦肉",
				"description": "出牌阶段，你可以失去1点体力，然后摸两张牌",
				"is_passive": false,
			},
		],
	},
	"周瑜": {
		"name": "周瑜",
		"hp": 3,
		"max_hp": 3,
		"kingdom": KINGDOM_WU,
		"gender": "男",
		"skins": [
			{"name": "雄姿英发", "texture": "res://assets/heroes/zhouyu.webp"},
			{"name": "楼船把盏", "texture": "res://assets/heroes/zhouyu_2.webp"},
		],
		"skills": [
			{
				"name": "英姿",
				"description": "摸牌阶段，你额外摸一张牌",
				"is_passive": true,
			},
			{
				"name": "反间",
				"description": "出牌阶段限一次，你可以令一名其他角色选择一种花色，然后该角色获得你的一张手牌并展示之，若该牌花色与其选择的不同，你对其造成1点伤害",
				"is_passive": false,
			},
		],
	},
	"大乔": {
		"name": "大乔",
		"hp": 3,
		"max_hp": 3,
		"kingdom": KINGDOM_WU,
		"gender": "女",
		"skins": [
			{"name": "乔家芙蓉", "texture": "res://assets/heroes/daqiao.webp"},
			{"name": "芙蓉执扇", "texture": "res://assets/heroes/daqiao_2.webp"},
		],
		"skills": [
			{
				"name": "国色",
				"description": "（本版还没做这条规则）将一张方块牌当【音游】使用",
				"is_passive": false,
			},
		],
	},
	"陆逊": {
		"name": "陆逊",
		"hp": 3,
		"max_hp": 3,
		"kingdom": KINGDOM_WU,
		"gender": "男",
		"skins": [
			{"name": "白面儒帅", "texture": "res://assets/heroes/luxun.webp"},
			{"name": "火烧连营", "texture": "res://assets/heroes/luxun_2.webp"},
		],
		"skills": [
			{
				"name": "谦逊",
				"description": "锁定技，你不能成为【融侨楼废墟】的目标。（本版还没做【音游】的那一半）",
				"is_passive": true,
			},
			{
				"name": "连营",
				"description": "当你失去最后的手牌后，你可以摸一张牌",
				"is_passive": false,
			},
		],
	},
}


## 按武将名取数据，返回可安全修改的副本；不存在时返回空字典。
static func get_hero(hero_name: String) -> Dictionary:
	if not HEROES.has(hero_name):
		return {}
	return (HEROES[hero_name] as Dictionary).duplicate(true)


## 全部武将名，按 HEROES 声明顺序。
static func hero_names() -> Array[String]:
	var names: Array[String] = []
	for key in HEROES.keys():
		names.append(String(key))
	return names


## 选将每次发的牌面张数。
const OFFER_COUNT := 3


## 发选将牌面：返回 seat_count 份、每份 per_seat 张的武将名数组（下标即座位号）。
## 将池 16 张，够 5 个座位各发 3 张且彼此不撞；座位更多时把将池重洗一轮接着发，
## 于是可能两个人拿到同一张——不影响规则，start_game 会给后选的人随机补位。
static func deal_offers(seat_count: int, per_seat: int = OFFER_COUNT) -> Array:
	var rest := hero_names()
	var offers: Array = []
	for i in maxi(0, seat_count):
		if rest.size() < per_seat:
			rest = hero_names()
		rest.shuffle()
		var hand: Array[String] = []
		for j in per_seat:
			hand.append(String(rest.pop_front()))
		offers.append(hand)
	return offers


# ---------------------------------------------------------------------------
# 立绘皮肤：数据 → 贴图 → 玩家偏好
# ---------------------------------------------------------------------------

const SKIN_SECTION := "hero_skins"
const SKIN_CFG := "user://hero_skins.cfg"

## 偏好做进程内缓存：玩家栏每帧重建，不能反复读 user://。
## 贴图则不自己缓存——引擎的 ResourceCache 本来就是 CACHE_REUSE，
## 自己再存一份只会到退出时还攥着引用（"resources still in use"）。
static var _pref_cache := {}
static var _pref_loaded := false


## 该武将的皮肤列表，可能为空。
static func skins(hero_name: String) -> Array:
	if not HEROES.has(hero_name):
		return []
	return (HEROES[hero_name] as Dictionary).get("skins", []) as Array


## 只读技能表。座位行每次刷新都要读一遍，不能走 get_hero() 的深拷贝。
static func skills(hero_name: String) -> Array:
	if not HEROES.has(hero_name):
		return []
	return (HEROES[hero_name] as Dictionary).get("skills", []) as Array


## 势力名（蜀/魏/吴），武将不存在时返回空串。
static func kingdom(hero_name: String) -> String:
	if not HEROES.has(hero_name):
		return ""
	return String((HEROES[hero_name] as Dictionary).get("kingdom", ""))


static func skin_count(hero_name: String) -> int:
	return skins(hero_name).size()


## 皮肤名；没有皮肤时返回空串。
static func skin_name(hero_name: String, skin_index: int = 0) -> String:
	var list := skins(hero_name)
	if list.is_empty():
		return ""
	var i := clampi(skin_index, 0, list.size() - 1)
	return String((list[i] as Dictionary).get("name", ""))


## 取皮肤贴图。文件缺失 / 尚未导入 / 武将不存在一律返回 null，
## 由调用方退回纯文字样式——缺图不该报错，更不该在桌面上开个空洞。
static func skin_texture(hero_name: String, skin_index: int = 0) -> Texture2D:
	var list := skins(hero_name)
	if list.is_empty():
		return null
	var i := clampi(skin_index, 0, list.size() - 1)
	var path := String((list[i] as Dictionary).get("texture", ""))
	if path == "":
		return null
	## exists() 为假时 load() 会往控制台刷错误，先挡一层。
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## 当前应当显示的皮肤下标，越界自动收回到有效范围。
static func current_skin_index(hero_name: String) -> int:
	var list := skins(hero_name)
	if list.is_empty():
		return 0
	return clampi(int(_prefs().get(hero_name, 0)), 0, list.size() - 1)


static func set_current_skin(hero_name: String, skin_index: int) -> void:
	var list := skins(hero_name)
	if list.is_empty():
		return
	var clamped := clampi(skin_index, 0, list.size() - 1)
	_pref_cache[hero_name] = clamped
	var cfg := ConfigFile.new()
	## 首次运行时配置文件还不存在，load 失败也继续往下写。
	cfg.load(SKIN_CFG)
	cfg.set_value(SKIN_SECTION, hero_name, clamped)
	cfg.save(SKIN_CFG)


## 切到下一张皮肤，只有一张时原地不动。
static func cycle_skin(hero_name: String) -> int:
	var count := skin_count(hero_name)
	if count <= 1:
		return current_skin_index(hero_name)
	var next := (current_skin_index(hero_name) + 1) % count
	set_current_skin(hero_name, next)
	return next


## UI 一般只用这个：本人当前立绘。
static func portrait_texture(hero_name: String) -> Texture2D:
	return skin_texture(hero_name, current_skin_index(hero_name))


static func _prefs() -> Dictionary:
	if _pref_loaded:
		return _pref_cache
	_pref_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SKIN_CFG) == OK:
		for key in cfg.get_section_keys(SKIN_SECTION):
			_pref_cache[String(key)] = int(cfg.get_value(SKIN_SECTION, key, 0))
	return _pref_cache
