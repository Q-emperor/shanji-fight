extends Control
class_name LobbyArt

## 大厅 / 图鉴 / 立绘欣赏共用的「圆环 + 立绘」舞台。
## 只做展示：暗色圆盘 + 带刻度的亮环 + 压成圆形的立绘，不碰任何游戏逻辑。
## 占位立绘（滚木）同样能显示——以后换成正式立绘只改 HeroData 的贴图路径。

const RING_COLOR := Color(0.86, 0.93, 1.0, 0.78)
const FACE_GLOW := Color(0.5, 0.72, 1.0)

var hero_name := ""
var _tex_rect: TextureRect
var _name_lbl: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tex_rect = TextureRect.new()
	_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nuniform float roundness = 0.5;\nvoid fragment() {\n\tvec2 uv = UV - vec2(0.5);\n\tfloat d = length(uv);\n\tfloat a = smoothstep(0.5, 0.492, d);\n\tCOLOR = texture(TEXTURE, UV);\n\tCOLOR.a *= a;\n}\n"
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_tex_rect.material = mat
	add_child(_tex_rect)
	_name_lbl = Label.new()
	_name_lbl.add_theme_font_size_override("font_size", 15)
	_name_lbl.add_theme_color_override("font_color", Color(0.81, 0.86, 0.92))
	_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_name_lbl)
	resized.connect(_layout)
	_layout()


func set_hero(hero: String) -> void:
	hero_name = hero
	var tex: Texture2D = null
	if hero != "":
		var data := HeroData.get_hero(hero)
		var skins: Array = data.get("skins", [])
		if not skins.is_empty():
			tex = load(String(skins[0].get("texture", ""))) as Texture2D
	_tex_rect.texture = tex
	_name_lbl.text = hero
	queue_redraw()


func _layout() -> void:
	var s := minf(size.x, size.y)
	var r := s * 0.40
	var c := size * 0.5 - Vector2(0, s * 0.035)
	var side := r * 1.52
	_tex_rect.position = c - Vector2(side, side) * 0.5 - Vector2(0, 4)
	_tex_rect.size = Vector2(side, side)
	_name_lbl.position = Vector2(0, c.y + r + 22)
	_name_lbl.size = Vector2(size.x, 24)
	queue_redraw()


func _draw() -> void:
	var s := minf(size.x, size.y)
	var r := s * 0.40
	var c := size * 0.5 - Vector2(0, s * 0.035)
	## 光晕：一圈圈往外淡的冷色。
	for i in 8:
		var rr := r + 6.0 + i * 7.0
		draw_arc(c, rr, 0, TAU, 96, Color(FACE_GLOW, 0.10 * float(8 - i) / 8.0), 7.0, true)
	draw_circle(c, r, Color(0.03, 0.055, 0.085, 0.88))
	draw_arc(c, r, 0, TAU, 160, RING_COLOR, 2.5, true)
	draw_arc(c, r - 6.0, 0, TAU, 160, Color(RING_COLOR, 0.25), 1.2, true)
	## 刻度
	for i in 72:
		var ang := TAU * float(i) / 72.0
		var long_tick := i % 6 == 0
		var l := 13.0 if long_tick else 6.0
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(c + dir * (r + 3.0), c + dir * (r + 3.0 + l),
				Color(RING_COLOR, 0.7 if long_tick else 0.32), 1.4 if long_tick else 1.0, true)
	## 四个方向的十字准星
	for ang in [0.0, PI * 0.5, PI, PI * 1.5]:
		var dir := Vector2(cos(ang), sin(ang))
		var tip := c + dir * (r + 20.0)
		draw_line(c + dir * (r - 10.0), tip, Color(RING_COLOR, 0.55), 1.4, true)
		var side := Vector2(-dir.y, dir.x)
		draw_line(tip + side * 5.0, tip - side * 5.0, Color(RING_COLOR, 0.55), 1.4, true)
