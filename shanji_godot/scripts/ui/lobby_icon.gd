extends Control
class_name LobbyIcon

## 大厅左侧菜单的线框小图标：纯绘制，不依赖贴图。
## 每个 kind 一个画法，颜色默认亮白，可随主题改。

var kind := "codex"
var color := Color("#e8eef5")
var stroke_width := 2.0


func _ready() -> void:
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(42, 42)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(k: String, c: Color = Color("#e8eef5")) -> void:
	kind = k
	color = c
	queue_redraw()


func _p(x: float, y: float) -> Vector2:
	return Vector2(x * size.x, y * size.y)


func _draw() -> void:
	var w := stroke_width
	match kind:
		"codex":
			## 相框里的人像：身份牌 / 角色图鉴
			var r := Rect2(_p(0.16, 0.14), Vector2(size.x * 0.68, size.y * 0.72))
			draw_rect(r, color, false, w)
			draw_arc(_p(0.5, 0.40), size.x * 0.10, 0, TAU, 24, color, w)
			draw_arc(_p(0.5, 0.78), size.x * 0.22, PI, TAU, 24, color, w)
		"cards":
			## 叠放的两张牌 + 牌面横线：牌意一览
			var back_card := Rect2(_p(0.30, 0.12), Vector2(size.x * 0.48, size.y * 0.64))
			draw_rect(back_card, color, false, w)
			var front := Rect2(_p(0.14, 0.24), Vector2(size.x * 0.48, size.y * 0.64))
			draw_rect(front, color, false, w)
			draw_line(_p(0.24, 0.44), _p(0.52, 0.44), color, w)
			draw_line(_p(0.24, 0.58), _p(0.52, 0.58), color, w)
			draw_line(_p(0.24, 0.72), _p(0.42, 0.72), color, w)
		"events":
			## 四角星：事件 / 奇遇
			var pts: Array[Vector2] = [
				_p(0.5, 0.08), _p(0.60, 0.40), _p(0.92, 0.5), _p(0.60, 0.60),
				_p(0.5, 0.92), _p(0.40, 0.60), _p(0.08, 0.5), _p(0.40, 0.40),
			]
			pts.append(pts[0])
			draw_polyline(pts, color, w)
			draw_arc(_p(0.5, 0.5), size.x * 0.07, 0, TAU, 16, color, w)
		"history":
			## 翻开的书：山鸡往事
			var left_page: Array[Vector2] = [
				_p(0.08, 0.26), _p(0.30, 0.20), _p(0.50, 0.26), _p(0.50, 0.86),
				_p(0.30, 0.78), _p(0.08, 0.84), _p(0.08, 0.26),
			]
			draw_polyline(left_page, color, w)
			var right_page: Array[Vector2] = [
				_p(0.92, 0.26), _p(0.70, 0.20), _p(0.50, 0.26), _p(0.50, 0.86),
				_p(0.70, 0.78), _p(0.92, 0.84), _p(0.92, 0.26),
			]
			draw_polyline(right_page, color, w)
			draw_line(_p(0.17, 0.42), _p(0.40, 0.38), color, w)
			draw_line(_p(0.17, 0.56), _p(0.40, 0.52), color, w)
			draw_line(_p(0.60, 0.38), _p(0.83, 0.42), color, w)
			draw_line(_p(0.60, 0.52), _p(0.83, 0.56), color, w)
		"profile":
			## 六边形 + 指针：个人档案
			var hex: Array[Vector2] = []
			for i in 7:
				var a := TAU * float(i) / 6.0 - PI / 6.0
				hex.append(_p(0.5 + cos(a) * 0.38, 0.5 + sin(a) * 0.38))
			draw_polyline(hex, color, w)
			draw_line(_p(0.5, 0.5), _p(0.5, 0.26), color, w)
			draw_line(_p(0.5, 0.5), _p(0.66, 0.58), color, w)
		"settings":
			## 八齿轮廓与轴孔，左列和悬停预览共用。
			var center := size * 0.5
			var side := minf(size.x, size.y)
			var outline := PackedVector2Array()
			for i in 8:
				var angle := TAU * i / 8.0
				outline.append(center + Vector2.from_angle(angle - 0.23) * side * 0.30)
				outline.append(center + Vector2.from_angle(angle - 0.15) * side * 0.40)
				outline.append(center + Vector2.from_angle(angle + 0.15) * side * 0.40)
				outline.append(center + Vector2.from_angle(angle + 0.23) * side * 0.30)
			outline.append(outline[0])
			draw_polyline(outline, color, w, true)
			draw_arc(center, side * 0.13, 0, TAU, 48, color, w, true)
		"grand":
			## 叠层方块：大模式
			draw_rect(Rect2(_p(0.18, 0.28), Vector2(size.x * 0.5, size.y * 0.5)), color, false, w)
			draw_rect(Rect2(_p(0.32, 0.14), Vector2(size.x * 0.5, size.y * 0.5)), color, false, w)
		"solo":
			## 单人 + 播放三角
			draw_arc(_p(0.34, 0.34), size.x * 0.12, 0, TAU, 20, color, w)
			draw_polyline([_p(0.12, 0.80), _p(0.24, 0.56), _p(0.44, 0.56), _p(0.56, 0.80)], color, w)
			var tri := PackedVector2Array([_p(0.66, 0.40), _p(0.86, 0.52), _p(0.66, 0.64)])
			draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), color, w)
		"online":
			## 地球：联机
			draw_arc(_p(0.5, 0.5), size.x * 0.36, 0, TAU, 36, color, w)
			draw_arc(_p(0.5, 0.5), size.x * 0.16, 0, TAU, 24, color, w)
			draw_line(_p(0.14, 0.5), _p(0.86, 0.5), color, w)
			draw_line(_p(0.5, 0.14), _p(0.5, 0.86), color, w)
		"gallery":
			## 画框 + 山 + 日：立绘欣赏
			draw_rect(Rect2(_p(0.14, 0.18), Vector2(size.x * 0.72, size.y * 0.64)), color, false, w)
			draw_polyline([_p(0.20, 0.70), _p(0.40, 0.46), _p(0.54, 0.60), _p(0.66, 0.48), _p(0.80, 0.70)], color, w)
			draw_arc(_p(0.66, 0.32), size.x * 0.06, 0, TAU, 16, color, w)
		"basic":
			## 单张牌，中间一个菱形牌意：基本牌
			draw_rect(Rect2(_p(0.28, 0.12), Vector2(size.x * 0.44, size.y * 0.76)), color, false, w)
			draw_polyline([
				_p(0.5, 0.34), _p(0.62, 0.5), _p(0.5, 0.66), _p(0.38, 0.5), _p(0.5, 0.34)
			], color, w)
		"stratagem":
			## 叠放的三张牌与牌面横线：锦囊牌
			draw_rect(Rect2(_p(0.34, 0.10), Vector2(size.x * 0.44, size.y * 0.62)), color, false, w)
			draw_rect(Rect2(_p(0.24, 0.18), Vector2(size.x * 0.44, size.y * 0.62)), color, false, w)
			draw_rect(Rect2(_p(0.14, 0.26), Vector2(size.x * 0.44, size.y * 0.62)), color, false, w)
			draw_line(_p(0.24, 0.44), _p(0.48, 0.44), color, w)
			draw_line(_p(0.24, 0.56), _p(0.48, 0.56), color, w)
			draw_line(_p(0.24, 0.68), _p(0.40, 0.68), color, w)
		"equipment":
			## 交叉的剑与盾：装备牌
			draw_line(_p(0.28, 0.76), _p(0.72, 0.24), color, w)
			draw_line(_p(0.26, 0.50), _p(0.48, 0.72), color, w)
			draw_polyline([
				_p(0.44, 0.46), _p(0.56, 0.34), _p(0.72, 0.34), _p(0.72, 0.52),
				_p(0.62, 0.70), _p(0.44, 0.78), _p(0.36, 0.60)
			], color, w)
		"chest":
			## 宝箱：仓库
			draw_rect(Rect2(_p(0.14, 0.36), Vector2(size.x * 0.72, size.y * 0.44)), color, false, w)
			draw_polyline([_p(0.14, 0.36), _p(0.24, 0.20), _p(0.76, 0.20), _p(0.86, 0.36)], color, w)
			draw_line(_p(0.14, 0.52), _p(0.86, 0.52), color, w)
			draw_rect(Rect2(_p(0.44, 0.46), Vector2(size.x * 0.12, size.y * 0.14)), color, false, w)
		"skill":
			## 书上菱形：技能预设
			draw_rect(Rect2(_p(0.18, 0.14), Vector2(size.x * 0.64, size.y * 0.72)), color, false, w)
			draw_line(_p(0.5, 0.14), _p(0.5, 0.86), color, w)
			draw_polyline([_p(0.5, 0.34), _p(0.62, 0.5), _p(0.5, 0.66), _p(0.38, 0.5), _p(0.5, 0.34)], color, w)
		"upgrade":
			## 向上的双箭头：强化
			draw_line(_p(0.5, 0.84), _p(0.5, 0.26), color, w)
			draw_polyline([_p(0.28, 0.46), _p(0.5, 0.22), _p(0.72, 0.46)], color, w)
			draw_polyline([_p(0.30, 0.70), _p(0.5, 0.48), _p(0.70, 0.70)], color, w)
			draw_line(_p(0.26, 0.84), _p(0.74, 0.84), color, w)
		"arrow":
			draw_polyline([_p(0.36, 0.20), _p(0.66, 0.50), _p(0.36, 0.80)], color, w)
		_:
			draw_arc(_p(0.5, 0.5), size.x * 0.3, 0, TAU, 28, color, w)
