extends Control
class_name HoloCard

## 立绘欣赏页的 3D 全息卡：金框 + 彩虹箔 + 流沙金屑 + 随鼠标倾斜。
## 画面本体在 holo_card.gdshader 里做透视反投影，本脚本只管喂纹理、
## 算倾斜角与上下轻浮，以及卡后面的柔光和投影。
## 素材来自 holo-card-3d（MIT）：design 目录的 classic_sar_gold 金框。

const FRAME_PATH := "res://assets/cards/holo_frame_gold.webp"
const FALLBACK_ART := "res://assets/heroes/_placeholder.webp"
const CARD_ASPECT := 0.75

const MAX_YAW := 0.42
const MAX_PITCH := 0.28
const IDLE_YAW := 0.20
const IDLE_PITCH := 0.12
const BOB_PIXELS := 4.0

var hero_name := ""
## 固定牌高（像素）；0=按控件宽高比例自适应（立绘欣赏/详情浮层），
## >0 时把牌限制在这个高度内并水平居中（内嵌图鉴页用）。
var fixed_card_h := 0.0

var _rect: ColorRect
var _mat: ShaderMaterial
var _art_tex: Texture2D
var _time := 0.0
var _yaw := 0.0
var _pitch := 0.0
var _roll := 0.0
var _bob_px := 0.0
var _flash := 0.0
var _card_w_px := 0.0
var _card_h_px := 0.0
var _forced_pose := false
var _forced_yaw := 0.0
var _forced_pitch := 0.0
var _forced_roll := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://scripts/ui/holo_card.gdshader") as Shader
	_mat.set_shader_parameter("u_frame", load(FRAME_PATH) as Texture2D)
	if _art_tex == null:
		_art_tex = load(FALLBACK_ART) as Texture2D
	_mat.set_shader_parameter("u_art", _art_tex)
	_mat.set_shader_parameter("u_art_aspect", _tex_aspect(_art_tex))
	_rect = ColorRect.new()
	_rect.name = "HoloCardRect"
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.material = _mat
	add_child(_rect)
	resized.connect(_layout)
	_layout()


func set_hero(hero: String) -> void:
	hero_name = hero
	var path := ""
	if hero != "":
		var data := HeroData.get_hero(hero)
		var skins: Array = data.get("skins", [])
		if not skins.is_empty():
			path = String((skins[0] as Dictionary).get("texture", ""))
	if path == "":
		path = FALLBACK_ART
	var tex := load(path) as Texture2D
	if tex == null:
		tex = load(FALLBACK_ART) as Texture2D
	_art_tex = tex
	_flash = 1.0
	if _mat != null and _art_tex != null:
		_mat.set_shader_parameter("u_art", _art_tex)
		_mat.set_shader_parameter("u_art_aspect", _tex_aspect(_art_tex))
	queue_redraw()


## 截图/自检用：钉死一个倾斜角度，不走鼠标与待机摇摆。
func set_forced_pose(yaw_deg: float, pitch_deg: float, roll_deg: float = 0.0) -> void:
	_forced_pose = true
	_forced_yaw = deg_to_rad(yaw_deg)
	_forced_pitch = deg_to_rad(pitch_deg)
	_forced_roll = deg_to_rad(roll_deg)


func clear_forced_pose() -> void:
	_forced_pose = false


func _tex_aspect(tex: Texture2D) -> float:
	if tex == null:
		return 0.6666667
	return float(tex.get_width()) / float(maxi(1, tex.get_height()))


func _layout() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var max_h := size.y * 0.80
	var max_w := size.x * 0.46
	if fixed_card_h > 0.0:
		_card_h_px = minf(minf(size.y * 0.88, fixed_card_h), size.x * 0.88 / CARD_ASPECT)
	else:
		_card_h_px = minf(max_h, max_w / CARD_ASPECT)
	_card_w_px = _card_h_px * CARD_ASPECT
	if _mat != null:
		_mat.set_shader_parameter("u_view_aspect", size.x / size.y)
		_mat.set_shader_parameter("u_card_h", _card_h_px / size.y)
		_mat.set_shader_parameter("u_card_w", _card_w_px / size.y)
		_mat.set_shader_parameter("u_radius", _card_w_px * 0.030 / size.y)
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	_flash = maxf(0.0, _flash - delta * 2.2)
	if _forced_pose:
		_yaw = _forced_yaw
		_pitch = _forced_pitch
		_roll = _forced_roll
	else:
		var ty := 0.0
		var tp := 0.0
		var tr := 0.0
		var mp := get_local_mouse_position()
		if Rect2(Vector2.ZERO, size).has_point(mp) and size.x > 0.0 and size.y > 0.0:
			var c := size * 0.5
			var nx := clampf((mp.x - c.x) / maxf(size.x * 0.42, 1.0), -1.0, 1.0)
			var ny := clampf((mp.y - c.y) / maxf(size.y * 0.42, 1.0), -1.0, 1.0)
			ty = nx * MAX_YAW
			tp = ny * MAX_PITCH
			tr = -nx * 0.035
		else:
			ty = sin(_time * 0.55) * IDLE_YAW
			tp = sin(_time * 0.41 + 1.1) * IDLE_PITCH
			tr = sin(_time * 0.33) * 0.022
		var k := 1.0 - exp(-6.0 * delta)
		_yaw = lerpf(_yaw, ty, k)
		_pitch = lerpf(_pitch, tp, k)
		_roll = lerpf(_roll, tr, k)
	_bob_px = sin(_time * 1.25) * BOB_PIXELS
	if _mat != null and size.y > 0.0:
		_mat.set_shader_parameter("u_yaw", _yaw)
		_mat.set_shader_parameter("u_pitch", _pitch)
		_mat.set_shader_parameter("u_roll", _roll)
		_mat.set_shader_parameter("u_bob", _bob_px / size.y)
		_mat.set_shader_parameter("u_time", _time)
		_mat.set_shader_parameter("u_flash", _flash)
	queue_redraw()


func _draw() -> void:
	if _card_w_px <= 0.0:
		return
	var c := size * 0.5 - Vector2(0.0, size.y * 0.02) + Vector2(0.0, _bob_px)
	var cw := _card_w_px
	var ch := _card_h_px
	var breath := 0.5 + 0.5 * sin(_time * 1.1)
	var glow := Color(0.42, 0.62, 1.0)

	## 冷色外发光：一圈圈往外淡，带呼吸。
	for i in 6:
		var k := float(6 - i) / 6.0
		draw_set_transform(c, 0.0, Vector2(1.0, 1.26))
		draw_circle(Vector2.ZERO, cw * (0.60 + 0.085 * i), Color(glow, 0.020 * k * (0.8 + 0.2 * breath)))

	## 换人波纹：椭圆向外扩一圈再消失。
	if _flash > 0.0:
		draw_set_transform(c, 0.0, Vector2(1.0, ch / cw * 1.02))
		var pr := cw * (0.62 + 0.20 * (1.0 - _flash))
		draw_arc(Vector2.ZERO, pr, 0.0, TAU, 96, Color(glow.lightened(0.3), 0.55 * _flash), 2.0, true)

	## 卡下投影：几层叠出软边。
	draw_set_transform(c + Vector2(0.0, ch * 0.085), 0.0, Vector2(1.0, 1.14))
	for i in 4:
		draw_circle(Vector2.ZERO, cw * (0.52 - 0.035 * i), Color(0.0, 0.0, 0.0, 0.085 + 0.03 * i))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	## 卡名写在卡下方，沿用 LobbyArt 的位置与字号。
	if hero_name != "":
		var font := GameTheme.ui_font()
		var fs := 15
		var tw := font.get_string_size(hero_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var by := c.y + ch * 0.5 + 26.0
		draw_string(font, Vector2((size.x - tw) * 0.5, by), hero_name,
				HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.81, 0.86, 0.92))
