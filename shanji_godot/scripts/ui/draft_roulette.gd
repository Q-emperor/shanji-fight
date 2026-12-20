extends VBoxContainer

## 「随机一个」转轮：在 host 上盖全屏遮罩，横向滚过武将牌，
## 减速停在随机到的武将上，闪一下后通过 landed 把它交给选将面板自动选中。
## 参考炉石传说开包/转轮的手感：快速滚过 → 慢下来 → 停在金框里。

signal landed(hero_name: String)

const WIN_W := 780.0
const WIN_H := 176.0
const TILE_W := 136.0
const TILE_H := 156.0
const TILE_GAP := 10.0
const STEP := TILE_W + TILE_GAP
const FADE_W := 64.0
const PORTRAIT := 104.0
## 目标之前塞的填充牌数量，保证目标停在中间时左右两侧都有牌。
const LEADING := 3
const TRAILING := 6
const SPIN_TIME := 2.1
const HOLD_TIME := 0.35

var target_hero := ""

var _choices: Array = []
var _overlay: Control
var _window: Panel
var _strip: Control
var _selector: Panel
var _target_index := 0
var _tween: Tween
var _finished := false
var _cancelled := false


static func play(host: Control, choices: Array, target: String) -> VBoxContainer:
	var overlay := ColorRect.new()
	overlay.name = "DraftRouletteOverlay"
	overlay.color = Color(0.01, 0.014, 0.024, 0.88)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var shell := GameTheme.make_panel(Color(0.055, 0.075, 0.11, 0.98), 12)
	center.add_child(shell)

	var roulette := (load("res://scripts/ui/draft_roulette.gd") as Script).new() as VBoxContainer
	roulette.name = "DraftRoulette"
	roulette.set("target_hero", target)
	roulette.set("_overlay", overlay)
	roulette.set("_choices", choices.duplicate())
	roulette.custom_minimum_size = Vector2(WIN_W, 0)
	roulette.mouse_filter = Control.MOUSE_FILTER_STOP
	shell.add_child(roulette)
	return roulette


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var title := GameTheme.label("随机选将", GameTheme.FONT_SIZE_HERO, GameTheme.GOLD)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)
	_build_window()
	var tip := GameTheme.label("转轮停下的武将自动选中", GameTheme.FONT_SIZE_SMALL, GameTheme.TEXT_DIM)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tip)
	_start_spin()


func _build_window() -> void:
	_window = Panel.new()
	_window.name = "ReelWindow"
	_window.custom_minimum_size = Vector2(WIN_W, WIN_H)
	_window.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_window.clip_contents = true
	_window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.028, 0.040, 0.064)
	box.border_color = Color(0.24, 0.30, 0.44)
	box.set_border_width_all(1)
	box.set_corner_radius_all(8)
	_window.add_theme_stylebox_override("panel", box)
	add_child(_window)

	_strip = Control.new()
	_strip.name = "ReelStrip"
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.size = Vector2(WIN_W, WIN_H)
	_window.add_child(_strip)

	var n := _choices.size()
	if n <= 0:
		return
	_target_index = LEADING + n
	var total := LEADING + n + 1 + TRAILING
	for i in range(total):
		var hero_name: String
		if i == _target_index:
			hero_name = target_hero
		else:
			hero_name = String(_choices[i % n])
		_add_tile(i, hero_name, i == _target_index)

	_selector = Panel.new()
	_selector.name = "ReelSelector"
	_selector.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_selector.size = Vector2(TILE_W + 12.0, TILE_H + 10.0)
	_selector.position = Vector2((WIN_W - _selector.size.x) * 0.5, (WIN_H - _selector.size.y) * 0.5)
	var sel := StyleBoxFlat.new()
	sel.bg_color = Color(0.83, 0.66, 0.17, 0.05)
	sel.border_color = GameTheme.GOLD
	sel.set_border_width_all(2)
	sel.set_corner_radius_all(8)
	_selector.add_theme_stylebox_override("panel", sel)
	_window.add_child(_selector)

	var left_fade := _make_fade(false)
	left_fade.position = Vector2.ZERO
	left_fade.size = Vector2(FADE_W, WIN_H)
	_window.add_child(left_fade)
	var right_fade := _make_fade(true)
	right_fade.position = Vector2(WIN_W - FADE_W, 0.0)
	right_fade.size = Vector2(FADE_W, WIN_H)
	_window.add_child(right_fade)


func _add_tile(index: int, hero_name: String, highlight: bool) -> void:
	var tile := Control.new()
	tile.name = "ReelTile%d" % index
	tile.position = Vector2(index * STEP, (WIN_H - TILE_H) * 0.5)
	tile.size = Vector2(TILE_W, TILE_H)
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip.add_child(tile)

	var hero: Dictionary = HeroData.get_hero(hero_name)
	var kingdom := String(hero.get("kingdom", ""))
	var kcol: Color = GameTheme.KINGDOM_COLOR.get(kingdom, GameTheme.TEXT_DIM)

	var bg := Panel.new()
	bg.position = Vector2.ZERO
	bg.size = Vector2(TILE_W, TILE_H)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = GameTheme.CARD_BG
	box.border_color = Color(kcol.r, kcol.g, kcol.b, 0.62)
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	bg.add_theme_stylebox_override("panel", box)
	tile.add_child(bg)

	var art := HeroPortrait.try_make(hero_name, PORTRAIT, PORTRAIT, PlayerAvatar.HERO_FOCUS)
	if art != null:
		art.position = Vector2((TILE_W - PORTRAIT) * 0.5, 8.0)
		tile.add_child(art)
	else:
		var ph := ColorRect.new()
		ph.color = GameTheme.PANEL
		ph.position = Vector2((TILE_W - PORTRAIT) * 0.5, 8.0)
		ph.size = Vector2(PORTRAIT, PORTRAIT)
		ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(ph)

	var nm := GameTheme.label(hero_name, 14, GameTheme.GOLD if highlight else GameTheme.TEXT)
	nm.position = Vector2(4.0, 8.0 + PORTRAIT + 5.0)
	nm.size = Vector2(TILE_W - 8.0, TILE_H - (8.0 + PORTRAIT + 5.0) - 2.0)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(nm)


func _make_fade(flip: bool) -> TextureRect:
	var bg := Color(0.028, 0.040, 0.064, 1.0)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 1.0])
	if flip:
		g.colors = PackedColorArray([Color(bg.r, bg.g, bg.b, 0.0), bg])
	else:
		g.colors = PackedColorArray([bg, Color(bg.r, bg.g, bg.b, 0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.width = 64
	tex.height = 1
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(1.0, 0.0)
	var rect := TextureRect.new()
	rect.texture = tex
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _start_spin() -> void:
	var start_x := (WIN_W - TILE_W) * 0.5
	var end_x := start_x - _target_index * STEP
	_strip.position = Vector2(start_x, 0.0)
	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_QUART)
	_tween.set_ease(Tween.EASE_OUT)
	_tween.tween_property(_strip, "position:x", end_x, SPIN_TIME)
	_tween.tween_callback(_on_stop_sound)
	_tween.tween_interval(HOLD_TIME)
	_tween.tween_callback(_finish)


func _on_stop_sound() -> void:
	if _cancelled:
		return
	Sfx.play("click")
	if _selector != null:
		var pulse := create_tween()
		pulse.tween_property(_selector, "modulate", Color(1.5, 1.35, 0.85), 0.10)
		pulse.tween_property(_selector, "modulate", Color.WHITE, 0.18)


func _finish() -> void:
	if _cancelled or _finished:
		return
	_finished = true
	landed.emit(target_hero)
	_close_overlay()


func cancel() -> void:
	if _cancelled:
		return
	_cancelled = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_close_overlay()


func _close_overlay() -> void:
	if _overlay != null:
		_overlay.queue_free()
		_overlay = null
