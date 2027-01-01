class_name HeroData

## 武将静态数据表，键为武将名。
## 字段：name / hp / max_hp / kingdom / gender / skills / skins。
## skills 每项为 {name, description, is_passive}，is_passive 为 true 表示锁定技或
## 无需主动发动的技能，引擎据此决定是否弹出选择框。
## implemented 为 false 表示只在图鉴里占位（名字/体力/技能文案已录入，技能未实装），
## 选将、随机池、联机发牌都不会抽到；缺省视为 true（已实装）。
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
		"max_hp": 4,
		"kingdom": "神",
		"gender": "男",
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3(+1)",
		"skills": [
			{"name":"卷死各位","description":"游戏开始时，你可以扣除 1 点体力上限，废除场上除你以外所有人的 1 个装备栏。","is_passive":false},
			{"name":"真的在卖弱","description":"当你受到伤害后，你给伤害来源一个「弱」标记；其回合结束后，移除其「弱」标记，并获得其所有手牌。","is_passive":true},
			{"name":"古一中在恒一掌管底盘的神","description":"当你的手牌数不超过你的体力值时，本回合你所有原有手牌可当作「底盘」使用。黑牌点数不变，结算时随机视为红桃或方块，结算后恢复原花色。","is_passive":false},
		],
	},
	"陈子谦": {
		"name": "陈子谦",
		"hp": 4,
		"max_hp": 7,
		"kingdom": "神",
		"gender": "男",
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4+3",
		"skills": [
			{"name":"朕要诛你九族","description":"（限定技）当你脱离濒死状态后，你可以发动「朕要诛你九族」：对全场除你以外的其他玩家造成 a+b 点伤害（a 为你当前体力，b 为你手牌的花色数）。","is_passive":false},
			{"name":"Big胆","description":"你攻击范围内的、除你以外的角色无法对你使用「肘」「垫脚」和「音游」。","is_passive":true},
			{"name":"把你做成冰冰冰","description":"你对场上其他角色每造成 1 点伤害或受到 1 点伤害后，你获得 1 个「秦」标记。当你有「秦」标记时，若有以你为目标的「肘」，你可以弃置一点「秦」并选择一项：1.使此「肘」对你失效；2.接受此「肘」的伤害，并视为使用一张「月考」，当即生效。","is_passive":false},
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
		"design_hp": "1",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「理肘」「文肘」伤害。","is_passive":true},
			{"name":"kamisama","description":"（锁定技）你受到的伤害均视为 1。当你进入濒死状态时，你摸 1 张牌；当你脱离濒死状态后，你摸 1 张牌。","is_passive":true},
			{"name":"般一","description":"（锁定技）回合外，你手牌数不足 3 时补全至 3 张。","is_passive":true},
			{"name":"全能的神","description":"你的红桃牌均可当作「大台北」打出，黑桃牌均可当作「烦死了」打出，方片牌可视为「闪」打出，梅花牌均可当作无学科效果的黑色「肘」打出。","is_passive":false},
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
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「体肘」伤害。","is_passive":true},
			{"name":"爆发力","description":"出牌阶段，你与其他角色的计算距离 −1；回合结束后，转为其他人计算与你的距离 +1。","is_passive":true},
			{"name":"兵王","description":"当你对一名角色使用「肘」时，可以将与其体力值一致的手牌扣在其武器牌上；你的出牌阶段结束后，这些牌由该角色收回。","is_passive":false},
			{"name":"意志力","description":"当你不是满体力状态时，每造成一点伤害，摸一张牌。仅剩 1 点体力时，你的「肘」无视距离、无效果，伤害 +1。","is_passive":true},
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
	"施子诚": {
		"name": "施子诚",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3",
		"skills": [
			{"name":"好搬掌","description":"你的回合中（弃牌阶段除外），场上手牌总数若减少 X，你摸 X 张牌；若增加 X，你弃 X 张牌。","is_passive":false},
			{"name":"团结铜鞋","description":"每回合限 1 次，你可以操作 2 名玩家的手牌：将他们的手牌分别倒扣、任意交换位置，但最终要每人手牌相等；若有一名不足，则从牌堆底补 1 张。","is_passive":false},
			{"name":"鬼叫","description":"你阵亡后，若游戏未结束，你可以指定 1 名角色，然后所有红色牌视为目标为其的「垫脚」。","is_passive":false},
		],
	},
	"叶宸哲": {
		"name": "叶宸哲",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「物竞」伤害；你使用的「理肘」不计入次数。","is_passive":true},
			{"name":"皮梭","description":"（限定技）你令一名角色的所有技能失效，直到游戏结束。","is_passive":false},
			{"name":"皮梭王","description":"（限定技）你可以移去所有「米」，将牌堆和玩家手牌中所有的「闪」「大台北」「哟西」移出游戏，直到你阵亡。","is_passive":false},
			{"name":"米人","description":"每次你获得手牌时，获得 1 点「米」；每当你受到伤害或造成伤害时，获得 2 点「米」。当「米」达到 3 点，获得「绿尸」；6 点，获得「OUT」；9 点，「皮梭」；12 点，「皮梭王」。","is_passive":false},
			{"name":"绿尸","description":"当你成为某张牌的唯一目标时，你可以打出一张花色或点数与之相同的牌，令其无效并将此牌置于牌堆顶。","is_passive":false},
			{"name":"OUT","description":"当你成为某个技能的目标时，你可以弃置一张基本牌，使此技能本回合内对你无效。","is_passive":false},
		],
	},
	"张梓昊": {
		"name": "张梓昊",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「化竞」「文肘」伤害；你使用的「文肘」不计入次数。","is_passive":true},
			{"name":"可靠","description":"你可以将一张红色手牌当作「家委会」使用；当场上有玩家使用「家委会」时，你可以选择任意名玩家使「家委会」对其失效。","is_passive":false},
			{"name":"台球","description":"当你用「肘」指定目标时，其手中的「肘」必须依座次（无视攻击距离限制）向除你以外的角色使用，每次使用一张。","is_passive":false},
			{"name":"感恩","description":"当其他角色对你使用「肘」时，须弃置一张基本牌，否则此「肘」失效。","is_passive":false},
		],
	},
	"陈冠融": {
		"name": "陈冠融",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「物竞」「理肘」伤害。","is_passive":true},
			{"name":"gal高手","description":"当你攻击范围内除你以外的角色成为伤害牌的目标时，你可以展示一张点数更大的牌，代替其对该伤害牌进行响应。竞赛中你替目标暗选并承伤，不能代答自己发起的竞赛。若你因此受伤害，则该角色对你好感度 +2X（X 为你本次受到的伤害值），若未受伤则 +1；在你的回合内，你可以给一名其他角色至多 2 张牌，然后使其对你的好感度 +2；若你使一名濒死的角色脱离濒死，其对你好感度 +3；若你对场上一名好感度未达上限的角色造成伤害，则其对你好感度 −1。","is_passive":false},
			{"name":"好感度","description":"所有除你以外的角色出现好感度，上限为 9；每经过完整的一轮、各角色回合结束后，对你的好感 +1。达到上限 9 后，该角色使用伤害牌对你无效；其获得牌时，你摸一张牌。你的出牌阶段限一次，你可以向所有满好感的角色索要指定类型的牌，如果对方没有该类牌则失去一点体力。","is_passive":false},
			{"name":"天才高松灯","description":"当你给其他角色牌时，获得「石」标记；当「石」标记达到 5 时，你可以大喊一声「咕咕嘎嘎」！然后移去所有「石」标记，场上所有角色对你的好感度 +3。","is_passive":false},
		],
	},
	"余嘉星": {
		"name": "余嘉星",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「理肘」伤害。","is_passive":true},
			{"name":"孤独的教父","description":"（觉醒技）若友方势力仅剩你一人时，你可以扣除一点体力上限并觉醒。","is_passive":false},
			{"name":"教父","description":"对于与你计算距离不超过 2 的角色：若你的手牌数大于等于其，则其无法响应你对其使用的「肘」；若你的体力值小于等于其，则此「肘」伤害 +1。","is_passive":false},
			{"name":"宿舍里的怨气","description":"对于与你计算距离为 1 的角色，你对其使用「肘」无次数限制。","is_passive":false},
			{"name":"球场上的意志","description":"对于与你计算距离大于 1 的角色，你每对其造成 1 点伤害，回合结束后加 1 点体力上限，出牌阶段结束后，若你因此增加过体力上限，则恢复一点体力。","is_passive":false},
		],
	},
	"严晨昀": {
		"name": "严晨昀",
		"hp": 4,
		"max_hp": 6,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4(+2)",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫无学科效果的「肘」。","is_passive":true},
			{"name":"颜艺","description":"（锁定技）每次你的准备阶段，你失去 1 点体力上限；此时，你的红色手牌视为无次数限制且无学科效果的「肘」，其中红桃牌伤害 +1；黑色手牌可视为「小测」。","is_passive":true},
			{"name":"史黄","description":"游戏开始时，你获得一点「史」标记。出牌阶段开始时，你给一名其他角色「史」标记，获得「史」标记的角色回合开始时，可以将此标记转换为无视距离且无学科效果的肘，不计入出牌次数，然后将「史」标记移给你标记。","is_passive":false},
		],
	},
	"谢士桀": {
		"name": "谢士桀",
		"hp": 7,
		"max_hp": 9,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "7(+2)",
		"skills": [
			{"name":"震业","description":"（锁定技）你的体力上限 +2。","is_passive":true},
			{"name":"科技","description":"摸牌时，你改为从牌堆底摸。","is_passive":false},
			{"name":"救球","description":"你进入濒死状态后，你可以翻开牌堆顶的一张牌，并回复至 1 点体力；你记录这些牌的点数，直到出现相同点数的牌，然后你阵亡。","is_passive":false},
		],
	},
	"林韩戈": {
		"name": "林韩戈",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）你使用「文肘」不计入次数；免疫「文肘」伤害，无法响应「理肘」。","is_passive":true},
			{"name":"超跑","description":"（限定技）你进入濒死状态后，若求救失败，你可以放弃所有护甲上限、扣除 1 点体力上限和失去「妙传」，将体力恢复 3 点并摸 3 张牌。然后三个回合内，你使用的前三张牌无法被响应。","is_passive":false},
			{"name":"妙传","description":"你获得牌时，你可以将至少 2 张手牌给任意其他角色。若你给出基本牌，则增加 1 点护甲；若给出锦囊牌，则你失去 1 点体力，并增加 2 点护甲。","is_passive":false},
			{"name":"Mamba never out","description":"你失去一点护甲时，你可以选择失去一点体力，并摸 2 张牌；回合结束后，若你的手牌数小于体力值，则摸一张牌。","is_passive":false},
		],
	},
	"林智轩": {
		"name": "林智轩",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）其他角色对你使用的「文肘」不计入次数，免疫「理肘」「数竞」伤害。","is_passive":true},
			{"name":"智马","description":"当你获得牌时，你获得 1 个「智」标记。「智」标记可以与手牌一起使用，并使手牌点数 +1；回合结束后，弃置所有「智」标记。","is_passive":false},
			{"name":"进制","description":"你记录你使用的牌的点数，将其求和并转化为二进制；二进制下的和每进位一次，你摸一张牌、失去一点「智」标记。你可用「智」标记进行补「1」，即用「智」标记视为 1，替换和中的「0」；当点数和恰为「11111」时，则失去「进制」，获得「同余」。","is_passive":false},
			{"name":"同余","description":"将你使用的最后 3 张牌的点数记为 x、y、z，若满足 x ≡ y（mod z）你摸张牌，然后获得新的出牌阶段。","is_passive":false},
		],
	},
	"刘晓珲": {
		"name": "刘晓珲",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫无学科效果的「肘」。","is_passive":true},
			{"name":"会玩","description":"（使命技）当你用「爱玩」获得 5 张「肘」时，你可以将你的「肘」修改为无学科效果的「肘」，其中黑色「肘」无法被响应，红色「肘」无距离限制。","is_passive":false},
			{"name":"爱玩","description":"当你使用的单目标锦囊牌结算完成后，或你成为单目标锦囊牌的目标时，你可以观看该锦囊牌指定目标或使用锦囊牌来源的手牌，并获得其中所有的「肘」。","is_passive":false},
			{"name":"能玩","description":"若回合开始时你不是满体力，你可以扣除一点体力上限，回复 2 点体力，获得一点护甲，修改「爱玩」和「会玩」，接着失去「能玩」「会玩」。（修改关系：「爱玩」→「想玩」，「会玩」→「就玩」）","is_passive":false},
			{"name":"想玩","description":"你可以将一张黑色手牌当「垫脚」使用；若你因此受到伤害，你获得因「想玩」使用的所有牌。","is_passive":false},
			{"name":"就玩","description":"弃牌阶段结束后，你可以选择将一名角色的一张手牌放置于牌堆顶，然后选择任意一名角色对其使用「来玩」。","is_passive":false},
			{"name":"来玩","description":"展示牌堆顶的四张牌，并对指定角色使用其中的「肘」；若没有「肘」，你受一点伤害。","is_passive":false},
		],
	},
	"林俊熙": {
		"name": "林俊熙",
		"hp": 1,
		"max_hp": 1,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "1",
		"skills": [
			{"name":"是熙熙学姐呢～♡","description":"（锁定技）在回合外失去手牌时，你进行判定：若结果为红色，则补充 1 个「俊」；为黑色则补充 1 张手牌。你的手牌上限为「俊」的数量。","is_passive":true},
			{"name":"是熙熙公主叮～♡","description":"游戏开始时，你将牌堆顶的 5 张牌倒扣在角色牌上，称为「俊」；「俊」可当任意基本牌打出（除了「哟西」）。「俊」上限为 7。","is_passive":false},
			{"name":"还是音游达人哟～♡","description":"你进行「音游」判定时，你可以在判定牌生效前弃置一个「俊」使这张「音游」失效，并将判定牌收为手牌。","is_passive":false},
		],
	},
	"神·张启杰": {
		"name": "神·张启杰",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "神",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3",
		"skills": [
			{"name":"恶氚怼獐","description":"摸牌阶段结束时，你翻开牌堆顶的一张牌进行判定，直到出现相同花色的牌；接着你拿走所有判定牌，并加上与之数量相同的体力上限。达到体力上限 9 以后，修改「恶臭对撞」为：你以此法产生的判定牌，「红色」视为「脏」，「黑色」视为「电」。","is_passive":false},
			{"name":"心黑被电击","description":"你可以将「脏」或「电」交给一名角色（每名角色只能获得一张「脏」或「电」）。","is_passive":false},
			{"name":"电","description":"获得「电」标记的角色受到来源为你的伤害时，其下家受一点视你为伤害来源的雷电伤害，然后摸一张牌；此后，场上所有「脏」变为「电」，「电」变为「脏」。","is_passive":false},
			{"name":"脏","description":"当你对获得「脏」标记的角色使用牌时，你可以扣除一点体力上限，令这张牌结算次数 +1；获得「脏」标记的角色对你使用伤害牌时，你可以移去其「脏」标记，并将此伤害牌的目标修改为另一名角色，同时扣除一点体力上限，修改伤害来源为你。此伤害结算后，所有「脏」改为「电」，「电」改为「脏」。","is_passive":false},
			{"name":"班脏","description":"当仅剩 3 点体力上限时，你移除所有「脏」「电」标记，并将「恶氚怼獐」恢复为原始状态。","is_passive":false},
		],
	},
	"神·张子烨": {
		"name": "神·张子烨",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "神",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"广交友","description":"场上出现以下角色时获得对应技能。","is_passive":false},
			{"name":"M·A·T·H·O","description":"【广交友】郭伟宸、卢昊、林智轩在场时获得。你成为「肘」的目标时，若此「肘」的点数小于等于你手牌中点数最小的一张牌，则你修改目标为原使用对象；大于，则你响应此「肘」后将其收为手牌。","is_passive":false},
			{"name":"S·T·U·D·Y","description":"【广交友】谢塨捷在场时获得。限定技：当场上有角色阵亡时，你可以继承其所有技能，但以此法获得的技能均修改为限定技。","is_passive":false},
			{"name":"内卷","description":"【广交友】叶宸哲、林慕远、陈日炫在场时获得。在任意一位角色的回合内，若你从回合开始至结束手牌数没有变化，则你在其回合结束后、下一角色回合开始前摸一张牌。","is_passive":false},
			{"name":"B·BALL","description":"【广交友】余嘉星、林韩戈在场时获得。当你响应「肘」后，你可以视为对伤害来源使用一张「肘」。","is_passive":false},
			{"name":"干部","description":"【广交友】叶飞扬、张启杰、施子诚在场时获得。当你仅剩一点体力时，在你回合开始时，你可以扣除一点体力上限然后在出牌阶段，可以指定一名角色摸二弃一或摸一弃二。","is_passive":false},
			{"name":"文·政","description":"【广交友】张梓昊、黄宇程在场时获得。你的「理肘」可以视为「文肘」。","is_passive":false},
			{"name":"饮油","description":"【广交友】林俊熙、陈裕宸在场时获得。你可以将一张红桃牌当「音游」并对自己使用。当你的判定栏中存在「音游」时，你使用锦囊牌指定目标后，可摸取与其目标数相同的手牌。","is_passive":false},
			{"name":"V·BALL","description":"【广交友】王熠、谢士桀在场时获得。当你进入濒死状态后，若求救失败，你可以弃置所有手牌，将体力回满。","is_passive":false},
			{"name":"磅FANS","description":"【广交友】林昊在场时获得。出牌阶段限一次，你可以将一张红桃牌放于一名角色的判定栏中（替换其中一张原有牌），然后其下一回合无法对你造成伤害，回复效果 +1；回合结束后进行判定，若结果为梅花，下一回合继续生效。","is_passive":false},
			{"name":"周P","description":"【广交友】薛祺畅在场时获得。摸牌阶段，你可以少摸一张牌，然后额外进行一个出牌阶段。","is_passive":false},
			{"name":"AW","description":"【广交友】陈子谦在场时获得。如果你没有与该玩家做同样的游戏操作，你将没有出牌阶段和弃牌阶段。","is_passive":false},
		],
	},
	"叶飞扬": {
		"name": "叶飞扬",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「理肘」伤害，「理肘」伤害 +1。","is_passive":true},
			{"name":"管理","description":"回合内限 1 次，你可以取用一张手牌但不展示，令指定角色翻面，此时其可「质疑」；若猜中花色，则无视其「管理」，你摸一张牌；若未猜中，其翻面并获得此牌，你可以再使用一次「管理」。","is_passive":false},
			{"name":"强权","description":"在角色发起「质疑」前，你可以弃置一张手牌，使「管理」生效。","is_passive":false},
		],
	},
	"余力钧": {
		"name": "余力钧",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫无学科效果「肘」伤害。","is_passive":true},
			{"name":"超进化","description":"（觉醒技）当你装备 1 次装备时，你获得 1 个「练」标记；当标记达到 3 个时，你可以扣除一点体力上限并获得「精准」「muscle」「淡定」。","is_passive":false},
			{"name":"尖身难","description":"当你失去装备区中的牌时，你摸 2 张牌。","is_passive":false},
			{"name":"精准","description":"你的「肘」可指定攻击范围内除你以外的任意名角色。","is_passive":false},
			{"name":"muscle","description":"对其他角色造成伤害时，你可弃 1 点「练」，在此伤害牌结算完成后收回此牌。","is_passive":false},
			{"name":"淡定","description":"当你的装备区中全为黑色时，你的「肘」伤害 +1；全为红色时，你的「肘」要用 2 张「闪」响应。","is_passive":false},
		],
	},
	"张启杰": {
		"name": "张启杰",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「数竞」「体肘」伤害；其他人对你使用的「文肘」不计入次数。","is_passive":true},
			{"name":"班脏","description":"你对其他角色使用「肘」后，若判定结果为黑色，则附加 1 点雷电伤害。","is_passive":false},
			{"name":"恶氚怼脏","description":"摸牌阶段，你多摸 1 张牌，手牌上限 +1。","is_passive":false},
			{"name":"心黑被电击","description":"你使用「闪」后，可对目标进行判定：若为黑桃，则对目标造成 2 点雷电伤害。","is_passive":false},
		],
	},
	"谢塨捷": {
		"name": "谢塨捷",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「理肘」「文肘」伤害。","is_passive":true},
			{"name":"速成","description":"（限定技）当你仅剩 1 点体力时，你可扣除 1 点体力上限或废除自己一个装备栏，然后获得场上任意一名角色的 1 个技能。","is_passive":false},
			{"name":"博学","description":"你可以将无学科效果的「肘」改为任意学科效果的「肘」。","is_passive":false},
			{"name":"人善被人欺","description":"当你受到伤害，你摸 2 张牌并交出其中 1～2 张给任意一名角色。","is_passive":false},
		],
	},
	"星·张子烨": {
		"name": "星·张子烨",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "星",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「化竞」「理肘」「体肘」伤害。","is_passive":true},
			{"name":"PenBeater","description":"（觉醒技）你每对其他角色造成 1 点伤害，获得 1 个「P」标记；当标记达到 3 个时，可扣除 1 点体力上限并获得「Pen」「Beat」「er」。","is_passive":false},
			{"name":"Pen","description":"准备阶段，弃置 1 点标记；摸牌阶段多摸 1 张牌，本回合「肘」伤害 +1，你的恢复效果 −1。","is_passive":false},
			{"name":"Beat","description":"出牌阶段，弃置 2 点标记，从上家或下家抽取至多 2 张牌，并对另一名其他角色造成 1 点伤害。","is_passive":false},
			{"name":"er","description":"出牌阶段限 1 次，弃置 1 点标记，本回合手牌上限 +1，与其他角色距离 −1。","is_passive":false},
		],
	},
	"林昊": {
		"name": "林昊",
		"hp": 3,
		"max_hp": 7,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3+4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）「理肘」伤害 +1，免疫「理肘」、「数竞」伤害；无法响应「文肘」。","is_passive":true},
			{"name":"理论","description":"摸牌阶段，少摸 1 张牌，可以发动：\n一、你的手牌数大于体力值时：① 对牌数少于你的玩家发动「理论」，若你的「肘」被其「闪」响应后，你可以弃置与这张「闪」相同花色的手牌，将这张「肘」的伤害转移给其攻击范围内的 1 名角色，不可重复发动；② 对牌数大于你的玩家发动「理论」，目标为该名角色的「肘」无次数、距离限制，不可重复发动。\n二、你的手牌数小于体力值时：① 对牌数少于你的角色发动，你可以将手牌倒扣在该角色的角色牌上；其下一回合对你伤害 −1、计算距离 +1、回复效果 −1，其回合结束后获得这 1 张牌，不可重复发动；② 对牌数大于你的玩家发动，你可以将累计至多 4 张手牌倒扣在其角色牌上，当该角色死亡后，你获得与之相等数量的牌。","is_passive":false},
			{"name":"偶像","description":"你进入濒死状态后，任意一名玩家可以将手牌倒扣在你的角色牌上（此后只能由这名玩家进行此操作），此时你的体力视为 1；对你造成致命伤害的玩家回合结束后，救你的玩家获得所有倒扣在你角色牌上的牌，并从你处获得 1 张手牌，你的体力为 1 并继续游戏。","is_passive":false},
		],
	},
	"郭伟宸": {
		"name": "郭伟宸",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）免疫「理肘」、「数竞」伤害；无法响应「文肘」。","is_passive":true},
			{"name":"郭伟宸谁都不怕","description":"（锁定技）其他角色在你的回合外首次使用的目标为你的牌和技能对你无效；若为牌，则你弃置一张手牌并获得这张牌；若为技能，则你与该角色各摸一张牌。","is_passive":true},
			{"name":"你为什么要欺负 wòwèi 啊！！！","description":"（锁定技）你的体力减少 X 点后，你可以对你看不顺眼的一名角色多使用 X 张「肘」；你以此法对其中 1 名角色使用 2 次「肘」后，可以在你的回合结束时恢复一点体力。","is_passive":true},
			{"name":"还要学数学呢","description":"场上有人使用锦囊牌时，你可以记录牌名（上限为 5）；当记录牌名的牌再次被使用时，你可以摸一张牌。游戏开始时，你记录「物竞」「化竞」。记录牌名的牌对你无效。你可以移除记录的牌名，视为使用一次此牌。","is_passive":false},
		],
	},
	"陈裕宸": {
		"name": "陈裕宸",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）全学科竞赛伤害免疫。","is_passive":true},
			{"name":"学习の殇","description":"（锁定技）全学科竞赛伤害免疫；受「文肘」伤害 +1。","is_passive":true},
			{"name":"大洋の彼岸","description":"你不能成为「音游」「融侨楼办公室」和「融侨楼废墟」的目标；你与其他人的计算距离 +1，其他人与你的计算距离 +2。","is_passive":false},
			{"name":"学長の祝福","description":"当你使用手牌和为 9 的因数或倍数时，你摸 1 张牌；然后可多使用一张由使用次数限制的基本牌，并重新计数。","is_passive":false},
		],
	},
	"狗牌策划·卢昊": {
		"name": "狗牌策划·卢昊",
		"hp": 1,
		"max_hp": 1,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "1",
		"skills": [
			{"name":"场外人","description":"角色体力 ≤0 后，你亦结算为「场外人」，并弃置所有牌；接着进入下一个你的回合时，你摸牌数与弃置牌数相同的手牌，但仅能使用基本牌；若你无牌可出时，你即进入濒死。在「场外人」期间，其他角色的所有牌与技能均对你无效，你仍享有装备效果。","is_passive":false},
		],
	},
	"陈日炫": {
		"name": "陈日炫",
		"hp": 4,
		"max_hp": 4,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "4",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）你使用的「物竞」伤害 +1，免疫「文肘」「理肘」「物竞」「数竞」伤害。","is_passive":true},
			{"name":"勤奋","description":"（锁定技）你的锦囊牌无距离限制。","is_passive":true},
			{"name":"专注","description":"（锁定技）你使用 1 张普通锦囊牌后可摸 1 张牌。","is_passive":true},
			{"name":"你真日炫","description":"你使用 1 张学科「肘」时获得 1 点「炫」标记；当有角色使用「肘」时你可以弃置 1 点「炫」标记，使这张「肘」不计入次数并不享有学科效果；若此「肘」为红色，你摸一张牌。","is_passive":false},
		],
	},
	"黄宇程": {
		"name": "黄宇程",
		"hp": 3,
		"max_hp": 3,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"design_hp": "3",
		"skills": [
			{"name":"学习の殇","description":"（锁定技）「文肘」伤害 +1，免疫「文肘」伤害。","is_passive":true},
			{"name":"裁决","description":"当角色判定牌生效前，你可以使用一张牌替换之。","is_passive":false},
			{"name":"天籁之音","description":"回合内，你可以弃置 1 张黑色手牌为一名角色恢复一点体力；回合外，你可以将红色手牌当「大台北」使用。","is_passive":false},
			{"name":"大清洗","description":"回合内限 1 次，你可以展示一张红桃牌。然后其他角色可将 1 张手牌扣置在其武将牌上，视为「忠」；获得「忠」的角色在下一个自己的回合中不能对你使用「杀」，所有非延时性锦囊牌对其无效；其回合结束后，你获得其「忠」并收为手牌。若你本回合发动过「大清洗」，没有「忠」的角色在你回合结束后受到 1 点伤害。","is_passive":false},
		],
	},
	"张子烨": {
		"name": "张子烨",
		"hp": 8,
		"max_hp": 12,
		"kingdom": "友",
		"gender": "男",
		"implemented": false,
		"skins": [
			{"name": "滚木占位", "texture": "res://assets/heroes/_placeholder.webp"},
			{"name": "滚木占位·二", "texture": "res://assets/heroes/_placeholder.webp"},
		],
		"skills": [
			{
				"name": "待补充",
				"description": "总览表列有此角色，整理稿正文中没有对应的技能内容。",
				"is_passive": true,
			},
		],
	},
}


## 按武将名取数据，返回可安全修改的副本；不存在时返回空字典。
# 旧版本存档的名字仍可查询，图鉴、选将只列现名。
static func canonical_name(value: String) -> String:
	return {"谭士桀":"谢士桀", "谢仕桀":"谢士桀", "里·张子烨":"星·张子烨", "谢塔捷":"谢塨捷"}.get(value, value)


# 只识别技能表中明确列名的组合。不按姓氏或去掉神、星前缀进行猜测。
const FRIEND_SKILLS := {
	"M·A·T·H·O": ["郭伟宸", "卢昊", "林智轩"],
	"S·T·U·D·Y": ["谢塨捷"],
	"内卷": ["叶宸哲", "林慕远", "陈日炫"],
	"B·BALL": ["余嘉星", "林韩戈"],
	"干部": ["叶飞扬", "张启杰", "施子诚"],
	"文·政": ["张梓昊", "黄宇程"],
	"饮油": ["林俊熙", "陈裕宸"],
	"V·BALL": ["王熠", "谢士桀"],
	"磅FANS": ["林昊"],
	"周P": ["薛祺畅"],
	"AW": ["陈子谦"],
}


static func friend_matches(roster: Array) -> Array[String]:
	var found: Array[String] = []
	for skill in FRIEND_SKILLS:
		for actor in roster:
			if str(canonical_name(str(actor)).split("·")[-1]) in FRIEND_SKILLS[skill]:
				found.append(skill)
				break
	return found


static func get_hero(hero_name: String) -> Dictionary:
	hero_name = canonical_name(hero_name)
	if not HEROES.has(hero_name):
		return {}
	return (HEROES[hero_name] as Dictionary).duplicate(true)


## 全部武将名，按 HEROES 声明顺序（图鉴、资料展示用，包含未实装的占位角色）。
static func hero_names() -> Array[String]:
	var names: Array[String] = []
	for key in HEROES.keys():
		names.append(String(key))
	return names


## 是否已实装（可上场）。缺省 true。
static func is_implemented(hero_name: String) -> bool:
	hero_name = canonical_name(hero_name)
	if not HEROES.has(hero_name):
		return false
	return bool((HEROES[hero_name] as Dictionary).get("implemented", true))


## 可选用武将名：只含已实装的，选将 / 随机 / 发牌统一走这里。
static func selectable_names() -> Array[String]:
	var names: Array[String] = []
	for key in HEROES.keys():
		if bool((HEROES[key] as Dictionary).get("implemented", true)):
			names.append(String(key))
	return names


## 选将每次发的牌面张数。
const OFFER_COUNT := 3


## 发选将牌面：返回 seat_count 份、每份 per_seat 张的武将名数组（下标即座位号）。
## 将池 16 张，够 5 个座位各发 3 张且彼此不撞；座位更多时把将池重洗一轮接着发，
## 于是可能两个人拿到同一张——不影响规则，start_game 会给后选的人随机补位。
static func deal_offers(seat_count: int, per_seat: int = OFFER_COUNT) -> Array:
	var rest := selectable_names()
	var offers: Array = []
	for i in maxi(0, seat_count):
		if rest.size() < per_seat:
			rest = selectable_names()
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
	hero_name = canonical_name(hero_name)
	if not HEROES.has(hero_name):
		return []
	return (HEROES[hero_name] as Dictionary).get("skins", []) as Array


## 只读技能表。座位行每次刷新都要读一遍，不能走 get_hero() 的深拷贝。
static func skills(hero_name: String) -> Array:
	hero_name = canonical_name(hero_name)
	if not HEROES.has(hero_name):
		return []
	return (HEROES[hero_name] as Dictionary).get("skills", []) as Array


## 势力名（蜀/魏/吴），武将不存在时返回空串。
static func kingdom(hero_name: String) -> String:
	hero_name = canonical_name(hero_name)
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
