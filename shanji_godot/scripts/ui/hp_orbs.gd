extends Control
class_name HpOrbs

## 每格一点体力，从左到右循环使用四张图，扣血后原位只留空心圈。
## 座位栏宽窄有限，珠子按体力上限排开；桌面给的宽度不够时由座位牌叫 set_narrow()
## 收紧一档，上限 5（主公 +1）也塞得进最窄的那张牌。
##
## 本控件只画不做排版，也不吃点击（PASS）：座位行要靠整行点击来选目标，
## 珠子插在中间不能把这条通路截断。

const RADIUS := 5.5
const GAP := 3.0
const PAD := 2.0
## 桌面挤到 8 家时牌宽只剩 110 上下：五颗标准珠 + 数字要 119，正好把「4/5」切掉半截。
## 收紧一档（珠径 8、间距 2）后连上限 5 的主公也能带着数字塞进最窄的那张牌。
const NARROW_RADIUS := 4.0
const NARROW_GAP := 2.0

const ICONS: Array[Texture2D] = [
	preload("res://assets/ui/hp/basketball.png"),
	preload("res://assets/ui/hp/paddle.png"),
	preload("res://assets/ui/hp/volleyball.png"),
	preload("res://assets/ui/hp/eight_ball.png"),
]
const EMPTY_EDGE := Color(0.44, 0.46, 0.58)
const DEAD := Color(0.34, 0.34, 0.40)
const LORD_EDGE := Color("#f0c040")

var _hp := 0
var _max_hp := 1
var _dead := false
var _lord := false
var _narrow := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_sync_size()


## 数值没变就不碰 tooltip 和最小尺寸：玩家栏每次刷新都会走到这里。
func setup(hp: int, max_hp: int, dead := false, lord := false) -> void:
	if hp == _hp and max_hp == _max_hp and dead == _dead and lord == _lord:
		return
	_hp = hp
	_max_hp = maxi(1, max_hp)
	_dead = dead
	_lord = lord
	tooltip_text = "已阵亡" if _dead \
			else "体力 %d/%d%s" % [_hp, _max_hp, "（凤凰上限 +1）" if _lord else ""]
	_sync_size()
	queue_redraw()


func _sync_size() -> void:
	custom_minimum_size = Vector2(needed_width(), _radius() * 2.0 + PAD * 2.0)


## 座位牌要量着桌面给的宽度决定这行留不留数字，所以「这一排珠子要多宽」得能问出来。
func needed_width() -> float:
	return float(_max_hp) * (_radius() * 2.0 + _gap()) + PAD


func _radius() -> float:
	return NARROW_RADIUS if _narrow else RADIUS


func _gap() -> float:
	return NARROW_GAP if _narrow else GAP


## 桌面给的牌宽不够时收紧一档：宁可珠子小两个像素，也别把「4/5」切成「4/」。
func set_narrow(v: bool) -> void:
	if v == _narrow:
		return
	_narrow = v
	_sync_size()
	queue_redraw()


func _icon_at(index: int) -> Texture2D:
	if _dead or index < 0 or index >= mini(_hp, _max_hp):
		return null
	return ICONS[index % ICONS.size()]


func _draw() -> void:
	var r := _radius()
	var cy := r + PAD
	for i in _max_hp:
		var c := Vector2(PAD + r + float(i) * (r * 2.0 + _gap()), cy)
		var icon := _icon_at(i)
		if icon != null:
			var dims := icon.get_size()
			dims *= 2.0 * r / maxf(dims.x, dims.y)
			draw_texture_rect(icon, Rect2(c - dims / 2, dims), false)
		if icon == null or icon == ICONS[3]:
			draw_arc(c, r - 0.5, 0.0, TAU, 24, DEAD if _dead else EMPTY_EDGE, 1.0, true)
	## 主公多出来的那颗描金圈：免得「上限 5」被看成显示出错。
	if _lord and not _dead and _max_hp > 1:
		var last := Vector2(PAD + r + float(_max_hp - 1) * (r * 2.0 + _gap()), cy)
		draw_arc(last, r + (1.0 if _narrow else 1.2), 0.0, TAU, 20, LORD_EDGE, 1.2)
