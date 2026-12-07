extends Control
class_name TableSurface

## 桌面底图：材质 + 中心高光暗角 + 金边 + 中央纹样。
## 全运行时绘制，尺寸随窗口变化自动重画，不依赖任何预渲染底图。
## 皮肤来自 Skins.current_table()：有素材的叠素材，没素材的走渐变 + 纹样，
## 所以加一套桌面不一定要先有美术。

const RADIUS := 12.0
const DETAIL := 14

## 素材底部有「Qoder AI 生成」水印条，采样时直接裁掉。
const UV_CROP_BOTTOM := 0.07

var _tex: Texture2D
var _tex_path := ""
## 轮到自己时桌布泛的那层暖金：0 = 别人的回合（原样），1 = 我的回合。
## 只在切换的那几帧跑 _process 把值推到位，落定就停帧，平时一分钱不花。
var _mine_turn := false
var _glow := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	set_process(false)


## 连设置在 _ready 做：.new() 那一刻还不在树上，取 /root 下的 autoload 会报错。
func _ready() -> void:
	var cfg := get_node_or_null("/root/Settings")
	if cfg != null:
		cfg.connect("settings_changed", _on_setting_changed)


func _on_setting_changed(key: String) -> void:
	if key == "table_skin":
		queue_redraw()


## 轮到谁：自己的回合把桌布染暖一点，别人回合退回原样。
## 变色走的是整块底布的极淡叠色，不是弹窗也不是描边 —— 余光扫得到，
## 正式看牌时又不抢字；亮度上限压在 0.05 alpha，长时间盯着不刺眼。
func set_mine_turn(v: bool) -> void:
	if v == _mine_turn:
		return
	_mine_turn = v
	set_process(true)


func _process(delta: float) -> void:
	## 线性爬 0.3 秒：快过一次的眨眼，又慢过按钮点击的回弹，两头都不突兀。
	_glow = clampf(_glow + (1.0 if _mine_turn else -1.0) * delta / 0.3, 0.0, 1.0)
	queue_redraw()
	if (_mine_turn and _glow >= 1.0) or (not _mine_turn and _glow <= 0.0):
		set_process(false)


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 1.0 or h <= 1.0:
		return

	var skin := Skins.current_table()
	var rect := Rect2(Vector2.ZERO, size)
	var pts := GameTheme.round_rect_points(rect, RADIUS, DETAIL)
	var n := pts.size()
	var center := Vector2(w / 2.0, h / 2.0)

	var fan_pts := PackedVector2Array()
	var fan_cols := PackedColorArray()
	var fan_uvs := PackedVector2Array()
	var center_tint: Color = skin["tint_center"]
	var edge_tint: Color = skin["tint_edge"]

	for i in n:
		var p0: Vector2 = pts[i]
		var p1: Vector2 = pts[(i + 1) % n]
		fan_pts.append(center)
		fan_pts.append(p0)
		fan_pts.append(p1)
		fan_cols.append(center_tint)
		fan_cols.append(edge_tint)
		fan_cols.append(edge_tint)
		fan_uvs.append(_uv_of(center, w, h))
		fan_uvs.append(_uv_of(p0, w, h))
		fan_uvs.append(_uv_of(p1, w, h))

	var tex := _texture(String(skin["texture"]))
	if tex != null:
		draw_polygon(fan_pts, fan_cols, fan_uvs, tex)
	else:
		# 无素材：竖向渐变底 + 同一套扇形做暗角。
		GameTheme.fill_round_rect(self, rect, RADIUS, skin["grad_base"], DETAIL)
		var top_col: Color = skin["grad_top"]
		var bottom_col: Color = skin["grad_bottom"]
		for y in range(0, int(h), 2):
			var t := float(y) / maxf(1.0, h - 1.0)
			var span := GameTheme.round_row_span(w, h, RADIUS, float(y) + 0.5)
			draw_rect(Rect2(Vector2(span.x, float(y)), Vector2(span.y - span.x, 2.0)),
					top_col.lerp(bottom_col, t), false)
		draw_polygon(fan_pts, fan_cols)

	_draw_pattern(String(skin["pattern"]), center, w, h, skin["emblem"])

	## 自己回合：整块桌布压一层暖金，再让内缘先亮起来，读作「桌面在等我动手」。
	## 放在纹样之后、金边之前，边框和暗角始终是原来那两笔。
	if _glow > 0.002:
		var gold := GameTheme.GOLD
		GameTheme.fill_round_rect(self, rect, RADIUS, Color(gold, 0.055 * _glow), DETAIL)
		GameTheme.stroke_round_rect(self, rect.grow(-2.5), RADIUS - 2.0,
				Color(gold, 0.30 * _glow), 2.0, DETAIL)

	var trim: Color = skin["trim"]
	GameTheme.stroke_round_rect(self, rect.grow(-1.0), RADIUS - 1.0,
			Color(trim, 0.34), 1.5, DETAIL)
	GameTheme.stroke_round_rect(self, rect.grow(-4.0), RADIUS - 3.0,
			Color(0, 0, 0, 0.35), 1.0, DETAIL)


## 素材按皮肤懒加载并缓存：换皮肤只多重做一次 load，之后每帧仍然零开销。
func _texture(path: String) -> Texture2D:
	if path != _tex_path:
		_tex_path = path
		_tex = null
		if path != "" and ResourceLoader.exists(path):
			_tex = load(path) as Texture2D
	return _tex


## cover 裁切：短边贴满，长边按比例溢出，桌面不会被拉伸变形。
func _uv_of(p: Vector2, w: float, h: float) -> Vector2:
	if _tex == null:
		return p / Vector2(maxf(w, 1.0), maxf(h, 1.0))
	var tw := float(_tex.get_width())
	var th := float(_tex.get_height())
	var s := maxf(w / maxf(tw, 1.0), h / maxf(th, 1.0))
	var drawn := Vector2(tw * s, th * s)
	var offset := (Vector2(w, h) - drawn) / 2.0
	var uv := (p - offset) / drawn
	uv.y *= 1.0 - UV_CROP_BOTTOM
	return uv


## 中央纹样：极低透明度，只作视觉锚点，不能和牌面抢注意力。
## 无素材皮肤的纹样是画在深色底上的细线，alpha 要单独给足才看得见。
func _draw_pattern(kind: String, center: Vector2, w: float, h: float, emblem: Color) -> void:
	var ink_a := 1.0 if _texture(String(Skins.current_table()["texture"])) != null else 2.1
	var r := minf(w, h) * 0.30
	match kind:
		"grid":
			## 瓦垄：横竖两道细格，铺在中央一块菱形范围内。
			var span := Vector2(w * 0.30, h * 0.34)
			var origin := center - span / 2.0
			for i in 5:
				var x := origin.x + span.x * float(i) / 4.0
				var y := origin.y + span.y * float(i) / 4.0
				draw_line(Vector2(x, origin.y), Vector2(x, origin.y + span.y),
						Color(emblem, 0.055 * ink_a), 1.5)
				draw_line(Vector2(origin.x, y), Vector2(origin.x + span.x, y),
						Color(emblem, 0.045 * ink_a), 1.5)
		"ring":
			## 跑道：三道同心椭圆，取很扁的比例才像操场。
			for i in 3:
				var k := 1.0 - 0.24 * float(i)
				var pts := PackedVector2Array()
				var segs := 44
				for s in segs + 1:
					var ang := TAU * float(s) / float(segs)
					pts.append(center + Vector2(cos(ang) * r * 1.5 * k, sin(ang) * r * 0.66 * k))
				draw_polyline(pts, Color(emblem, (0.06 - 0.012 * float(i)) * ink_a), 1.6)
		"dots":
			## 砚面细麻点：规则小点阵，够密才不显得是噪点。
			var step := maxf(28.0, minf(w, h) / 16.0)
			var half := Vector2(w * 0.30, h * 0.30)
			var x := center.x - half.x
			while x <= center.x + half.x:
				var y := center.y - half.y
				while y <= center.y + half.y:
					draw_circle(Vector2(x, y), 1.4, Color(emblem, 0.055 * ink_a))
					y += step
				x += step
		_:
			var diamond := PackedVector2Array([
					center + Vector2(0, -r),
					center + Vector2(r * 1.35, 0),
					center + Vector2(0, r),
					center + Vector2(-r * 1.35, 0),
					center + Vector2(0, -r)])
			draw_polyline(diamond, Color(emblem, 0.07 * ink_a), 2.0)

			var inner := PackedVector2Array()
			var segs := 40
			for i in segs + 1:
				var ang := TAU * float(i) / float(segs)
				inner.append(center + Vector2(cos(ang), sin(ang)) * r * 0.62)
			draw_polyline(inner, Color(emblem, 0.05 * ink_a), 1.5)
