extends Control
## 「翻牌入局」转场叠层：点击入口大卡后，旧页面定格为快照；大卡原地 3D 翻面，
## 卡背露出目标页预览，再朝屏幕四周展开直至铺满，揭开下方已经就绪的新页面。
## t = 0..1 对应 0.90 秒；0.00–0.34 翻面，0.34–0.80 展开，0.80 以后只露出底层新页面。

const FLIP_END := 0.34
const EXPAND_END := 0.80
const CARD_RADIUS := 10.0
const GOLD := Color("#f0c040")
const CYAN := Color("#8fd3e8")

var _old_tex: Texture2D
var _target_tex: Texture2D
var _front_tex: Texture2D
var _start_rect := Rect2(44.0, 127.0, 585.0, 567.0)
var _logical_size := Vector2(1280.0, 720.0)
var _kind := "solo"
var _accent := GOLD
var _t := 0.0

var _card: Panel
var _card_sb: StyleBoxFlat
var _card_tex: TextureRect
var _tint: TextureRect
var _shine: TextureRect
var _flash_tex: Texture2D
var _last_radius := -1
var _showing_back := false


func setup(old_tex: Texture2D, card_rect: Rect2, kind: String, stage_size: Vector2) -> void:
	_old_tex = old_tex
	_start_rect = card_rect
	_kind = kind
	_logical_size = stage_size if stage_size.x > 1.0 and stage_size.y > 1.0 else Vector2(1280.0, 720.0)
	_accent = CYAN if _kind == "online" else GOLD
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	size = _logical_size
	_front_tex = _make_front_texture()
	_build_nodes()
	set_t(0.0)


func set_target_snapshot(tex: Texture2D) -> void:
	_target_tex = tex
	if _showing_back:
		_apply_face()
	queue_redraw()


func set_t(value: float) -> void:
	_t = clampf(value, 0.0, 1.0)
	_apply_state()
	queue_redraw()


func _build_nodes() -> void:
	_flash_tex = _make_radial_texture(_accent)
	_card = Panel.new()
	_card.name = "FlipCard"
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_card_sb = StyleBoxFlat.new()
	_card_sb.bg_color = Color(0.02, 0.035, 0.05, 1.0)
	_card_sb.border_color = Color(_accent.r, _accent.g, _accent.b, 0.92)
	_card_sb.set_border_width_all(1)
	_card_sb.set_corner_radius_all(int(CARD_RADIUS))
	_card_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	_card_sb.shadow_size = 20
	_card_sb.shadow_offset = Vector2(0.0, 8.0)
	_card.add_theme_stylebox_override("panel", _card_sb)
	add_child(_card)

	_card_tex = TextureRect.new()
	_card_tex.name = "FlipCardFace"
	_card_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_card_tex.stretch_mode = TextureRect.STRETCH_SCALE
	_card_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_card_tex)

	_tint = TextureRect.new()
	_tint.name = "FlipCardTint"
	_tint.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tint.stretch_mode = TextureRect.STRETCH_SCALE
	_tint.texture = _make_tint_texture(_accent)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_tint)

	_shine = TextureRect.new()
	_shine.name = "FlipCardShine"
	_shine.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shine.stretch_mode = TextureRect.STRETCH_SCALE
	_shine.texture = _make_shine_texture()
	_shine.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_shine)

	_apply_face()


func _apply_face() -> void:
	if _card_tex == null:
		return
	if _showing_back:
		_card_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_card_tex.texture = _target_tex
	else:
		_card_tex.stretch_mode = TextureRect.STRETCH_SCALE
		_card_tex.texture = _front_tex
	if _tint != null:
		_tint.visible = _showing_back


func _apply_state() -> void:
	var show := _t < EXPAND_END
	if _card != null:
		_card.visible = show
	if not show or _card == null:
		return
	var flip_e := _ease_in_out_cubic(clampf(_t / FLIP_END, 0.0, 1.0))
	var exp_e := _ease_in_out_cubic(clampf((_t - FLIP_END) / (EXPAND_END - FLIP_END), 0.0, 1.0))
	var rect := _base_rect_at(_t)
	_card.position = rect.position
	_card.size = rect.size
	_card.pivot_offset = rect.size * 0.5
	_card.scale = Vector2(maxf(0.035, absf(cos(PI * flip_e))), 1.0)

	var radius := int(round(lerpf(CARD_RADIUS, 0.0, exp_e)))
	if radius != _last_radius:
		_last_radius = radius
		_card_sb.set_corner_radius_all(radius)
		_card.queue_redraw()

	var back := flip_e >= 0.5
	if back != _showing_back:
		_showing_back = back
		_apply_face()

	for c in [_card_tex, _tint, _shine]:
		var child := c as Control
		child.position = Vector2.ZERO
		child.size = rect.size
	_tint.modulate.a = clampf(1.0 - exp_e * 1.2, 0.0, 1.0)
	var shine := pow(sin(PI * clampf(_t / 0.57, 0.0, 1.0)), 2.0) * 0.9
	_shine.modulate.a = shine


func _base_rect_at(t: float) -> Rect2:
	var exp_e := _ease_in_out_cubic(clampf((t - FLIP_END) / (EXPAND_END - FLIP_END), 0.0, 1.0))
	var base: Rect2
	if t <= FLIP_END:
		base = _start_rect
	else:
		base = Rect2(_start_rect.position.lerp(Vector2.ZERO, exp_e), _start_rect.size.lerp(_logical_size, exp_e))
	var lift := 1.0 + 0.045 * sin(PI * clampf(t / 0.40, 0.0, 1.0))
	var center := base.get_center()
	var lifted := base.size * lift
	return Rect2(center - lifted * 0.5, lifted)


func _draw() -> void:
	if _t >= EXPAND_END or _logical_size.x <= 1.0 or _logical_size.y <= 1.0:
		return
	var w := _logical_size.x
	var h := _logical_size.y
	var up_old := clampf(_t / 0.36, 0.0, 1.0)

	# 旧页面快照：略推近并压暗。
	if _old_tex != null:
		var zoom := 1.0 + 0.03 * up_old
		var ds := Vector2(w, h) * zoom
		var dr := Rect2((w - ds.x) * 0.5, (h - ds.y) * 0.5, ds.x, ds.y)
		var br := 1.0 - 0.26 * up_old
		draw_texture_rect(_old_tex, dr, false, Color(br, br, br, 1.0))
	else:
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.02, 0.035, 0.055, 1.0))

	var dim := 0.58 * clampf(_t / 0.30, 0.0, 1.0) * (1.0 - clampf((_t - 0.55) / 0.25, 0.0, 1.0))
	if dim > 0.001:
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.0, 0.0, 0.0, dim))

	# 翻面瞬间的中心光爆（单机金 / 联机青）。
	var cur_rect := _base_rect_at(_t)
	var f := sin(PI * clampf((_t - 0.23) / 0.24, 0.0, 1.0))
	if f > 0.001 and _flash_tex != null:
		var radius := (maxf(cur_rect.size.x, cur_rect.size.y) * 0.72 + 120.0) * (0.45 + 0.7 * f)
		var center := cur_rect.get_center()
		draw_texture_rect(_flash_tex, Rect2(center.x - radius, center.y - radius, radius * 2.0, radius * 2.0),
				false, Color(1.0, 1.0, 1.0, f * 0.55))

	# 卡片外圈分层光晕。
	var breathe := 0.55 + 0.45 * sin(PI * clampf(_t / 0.70, 0.0, 1.0))
	for i in range(3):
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		box.border_color = Color(_accent.r, _accent.g, _accent.b, (0.26 - 0.07 * float(i)) * breathe)
		box.set_border_width_all(2)
		box.set_corner_radius_all(12 + i * 2)
		draw_style_box(box, cur_rect.grow(4.0 + float(i) * 6.0))


func _make_front_texture() -> Texture2D:
	if _old_tex == null:
		return null
	var ts := _old_tex.get_size()
	if ts.x <= 0.0 or ts.y <= 0.0:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = _old_tex
	atlas.region = Rect2(
			_start_rect.position.x / _logical_size.x * ts.x,
			_start_rect.position.y / _logical_size.y * ts.y,
			_start_rect.size.x / _logical_size.x * ts.x,
			_start_rect.size.y / _logical_size.y * ts.y)
	return atlas


func _make_radial_texture(accent: Color) -> Texture2D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.34, 0.68, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 0.97, 0.88, 0.95),
		Color(accent.r, accent.g, accent.b, 0.68),
		Color(accent.r, accent.g, accent.b, 0.22),
		Color(accent.r, accent.g, accent.b, 0.0),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 256
	tex.height = 256
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	return tex


func _make_tint_texture(accent: Color) -> Texture2D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.40, 1.0])
	grad.colors = PackedColorArray([
		Color(accent.r, accent.g, accent.b, 0.24),
		Color(1.0, 0.96, 0.86, 0.03),
		Color(0.0, 0.02, 0.035, 0.34),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 128
	tex.height = 128
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(1.0, 1.0)
	return tex


func _make_shine_texture() -> Texture2D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.40, 0.50, 0.60, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 0.96, 0.82, 0.0),
		Color(1.0, 0.96, 0.82, 0.0),
		Color(1.0, 0.98, 0.90, 0.36),
		Color(1.0, 0.96, 0.82, 0.0),
		Color(1.0, 0.96, 0.82, 0.0),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 128
	tex.height = 128
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(1.0, 1.0)
	return tex


func _ease_in_out_cubic(x: float) -> float:
	if x < 0.5:
		return 4.0 * x * x * x
	return 1.0 - pow(-2.0 * x + 2.0, 3.0) * 0.5
