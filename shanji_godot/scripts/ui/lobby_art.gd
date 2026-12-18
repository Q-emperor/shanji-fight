extends Control
class_name LobbyArt

## 大厅 / 图鉴 / 立绘欣赏共用的「圆环 + 立绘」舞台。
## 只做展示：暗色圆盘 + 带刻度的亮环 + 压成圆形的立绘，不碰任何游戏逻辑。
## 占位立绘（滚木）同样能显示——以后换成正式立绘只改 HeroData 的贴图路径。
## 圆环是活的：刻度慢慢转、一条扫描光弧绕环走、光晕呼吸；换人时有一圈扩散波纹。

const RING_COLOR := Color(0.86, 0.93, 1.0, 0.78)
const FACE_GLOW := Color(0.5, 0.72, 1.0)
## 刻度圈自转速度（弧度/秒），很慢，只是「活着」不是转盘。
const TICK_SPEED := 0.16
## 扫描光弧绕圈速度（弧度/秒）。
const SWEEP_SPEED := 0.85
## 扫描光弧长度（弧度）。
const SWEEP_LEN := 1.05
## 自动波纹间隔（秒）：没人切人时也定时向外扩一圈。
const RIPPLE_PERIOD := 4.5
## 波纹渐隐速度。
const RIPPLE_DECAY := 1.7

var hero_name := ""
var _tex_rect: TextureRect
var _name_lbl: Label
var _phase := 0.0
var _switch_glow := 0.0
var _ripple_wait := 1.6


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


func _process(delta: float) -> void:
	## 进度只累加、按各自周期取模：以前把 _phase 一到 TAU 就清零，
	## 刻度圈会每隔约 6 秒倒退一截（转一圈有隔断）。现在刻度/扫描弧/呼吸
	## 各自按自己的周期循环，首尾严丝合缝。
	_phase += delta
	if _switch_glow > 0.0:
		_switch_glow = maxf(0.0, _switch_glow - delta * RIPPLE_DECAY)
	## 定时波纹：没人切人时，每隔 RIPPLE_PERIOD 秒也扩一圈。
	_ripple_wait -= delta
	if _ripple_wait <= 0.0:
		_ripple_wait = RIPPLE_PERIOD
		_switch_glow = maxf(_switch_glow, 1.0)
	queue_redraw()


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
	## 切人立刻扩一圈，并把下一次定时波纹的倒计时重置。
	_switch_glow = 1.0
	_ripple_wait = RIPPLE_PERIOD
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


## 刻度圈当前转角（0..TAU，循环取值）。
func tick_turn() -> float:
	return fposmod(_phase * TICK_SPEED, TAU)


## 扫描光弧当前头部角度（0..TAU，循环取值）。
func sweep_head() -> float:
	return fposmod(_phase * SWEEP_SPEED, TAU)


func _draw() -> void:
	var s := minf(size.x, size.y)
	var r := s * 0.40
	var c := size * 0.5 - Vector2(0, s * 0.035)
	var breath := sin(fposmod(_phase * 1.4, TAU))
	## 光晕：一圈圈往外淡的冷色，随呼吸明暗。
	for i in 8:
		var rr := r + 6.0 + i * 7.0
		var k := float(8 - i) / 8.0
		var a := 0.10 * k * (0.86 + 0.14 * breath)
		a += _switch_glow * 0.06 * k
		draw_arc(c, rr, 0, TAU, 96, Color(FACE_GLOW, a), 7.0, true)
	draw_circle(c, r, Color(0.03, 0.055, 0.085, 0.88))
	## 换人波纹：从环边向外扩散一圈再消失。
	if _switch_glow > 0.0:
		var k := 1.0 - _switch_glow
		draw_arc(c, r + 7.0 + k * 38.0, 0, TAU, 160,
				Color(RING_COLOR, 0.5 * _switch_glow), 2.0, true)
	draw_arc(c, r, 0, TAU, 160, RING_COLOR, 2.5, true)
	draw_arc(c, r - 6.0, 0, TAU, 160, Color(RING_COLOR, 0.25), 1.2, true)
	## 刻度：整体极慢地自转；取模后跨过 TAU 是无缝的。
	var turn := tick_turn()
	for i in 72:
		var ang := TAU * float(i) / 72.0 + turn
		var long_tick := i % 6 == 0
		var l := 13.0 if long_tick else 6.0
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(c + dir * (r + 3.0), c + dir * (r + 3.0 + l),
				Color(RING_COLOR, 0.7 if long_tick else 0.32), 1.4 if long_tick else 1.0, true)
	## 扫描光弧：沿主环走一圈，尾巴渐隐、头部带光点。
	var head := sweep_head()
	var segs := 18
	for j in segs:
		var t := float(j + 1) / float(segs)
		var a0 := head - SWEEP_LEN + SWEEP_LEN * float(j) / float(segs)
		var a1 := a0 + SWEEP_LEN / float(segs)
		var glow := t * t * t * (0.65 + 0.15 * breath)
		## 主环上的亮弧 + 外侧一圈更淡的晕，动起来更明显。
		draw_arc(c, r, a0, a1, 4, Color(FACE_GLOW.lightened(0.35), glow), 4.0, true)
		draw_arc(c, r + 5.0, a0, a1, 4, Color(FACE_GLOW, glow * 0.35), 6.0, true)
	var hdir := Vector2(cos(head), sin(head))
	var hpos := c + hdir * r
	draw_circle(hpos, 9.0, Color(FACE_GLOW, 0.25))
	draw_circle(hpos, 3.4, Color(1.0, 1.0, 1.0, 0.95))
	## 四个方向的十字准星，随呼吸微微伸缩。
	var pulse := 0.45 + 0.13 * breath
	var reach := 20.0 + 2.0 * breath
	for ang in [0.0, PI * 0.5, PI, PI * 1.5]:
		var dir := Vector2(cos(ang), sin(ang))
		var tip := c + dir * (r + reach)
		draw_line(c + dir * (r - 10.0), tip, Color(RING_COLOR, pulse), 1.4, true)
		var side := Vector2(-dir.y, dir.x)
		draw_line(tip + side * 5.0, tip - side * 5.0, Color(RING_COLOR, pulse), 1.4, true)
