extends SceneTree

## 截图助手：把界面真渲染出来存成 PNG，用于人工核对立绘与排版。
##
## 必须用带窗口的二进制跑（--headless 用的是空渲染器，画不出东西）：
##   Godot_v4.7.2-stable_win64.exe --path shanji_godot --script res://tools/screenshot.gd -- ^
##       --mode table|menu|heroes --out user://shot.png --hero 刘备 --bots 4 --cycle 1
##
## 参数缺省：mode=table、hero=刘备、bots=4、frames=8、cycle=0、out=user://shot_<mode>.png。
## --cycle N 是真去点 N 次桌面上的「皮肤」按钮（走 UI 自己的处理函数），
## 用来验证换装、越界回落和 user:// 记忆在多次启动之间是否对得上。
##
## 注意：本脚本刻意不在编译期引用 GameTheme / HeroPortrait。SceneTree 脚本比
## autoload 更早编译，静态引用会让 theme.gd 里的 Sfx 解析失败刷一堆错误；
## 统一等第一帧后再 load()，和 tests/ 里的做法保持一致。

const TABLE_SCENE := "res://scenes/ui/game_table.tscn"
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const PORTRAIT_SCRIPT := "res://scripts/ui/hero_portrait.gd"
const HUMAN := "local_player"

const BG_COLOR := Color("#1a1a2e")
const TEXT_COLOR := Color("#eaeaea")
const DANGER_COLOR := Color("#a83232")
const CELL_W := 96.0
const CELL_H := 128.0

var _mode := "table"
var _out := ""
var _hero := "刘备"
var _bots := 4
var _frames := 8
var _cycle := 0
var _table: Node


func _init() -> void:
	_parse_args(OS.get_cmdline_user_args())
	await process_frame

	match _mode:
		"menu":
			_mount(load(MENU_SCENE).instantiate())
		"heroes":
			_mount(_build_gallery())
		_:
			_mount_table()

	## 多等几帧：容器排版要跑完一轮 size 计算，控件才有真实尺寸。
	for i in _frames:
		await process_frame
	if _cycle > 0 and _table != null:
		## 点按钮 → 下一帧刷新，模拟人手连点。
		for i in _cycle:
			_table.call("_on_cycle_skin")
			await process_frame
		await process_frame
		var hd = load("res://scripts/core/hero_data.gd")
		var idx: int = hd.current_skin_index(_hero)
		print("CYCLE 点了 %d 次：index=%d 皮肤=%s 立绘=%s" % [
				_cycle, idx, hd.skin_name(_hero, idx),
				"有" if hd.skin_texture(_hero, idx) != null else "缺"])

	await RenderingServer.frame_post_draw

	var path := _out if _out != "" else "user://shot_%s.png" % _mode
	var img := root.get_texture().get_image()
	var err := img.save_png(path)
	print("SHOT mode=%s size=%dx%d err=%d -> %s" % [
			_mode, img.get_width(), img.get_height(), err, path])
	quit(0 if err == OK else 1)


func _mount(node: Node) -> void:
	if node != null:
		root.add_child(node)


func _mount_table() -> void:
	var packed := load(TABLE_SCENE) as PackedScene
	if packed == null:
		push_error("无法加载 %s" % TABLE_SCENE)
		return
	var table := packed.instantiate()
	table.call("setup_single_player", "测试谦", _hero, _bots)
	_table = table
	_mount(table)


## 全武将立绘墙：一眼看出风格是否统一、谁的图没导进来。
func _build_gallery() -> Control:
	var portrait := load(PORTRAIT_SCRIPT)
	var hero_data := load("res://scripts/core/hero_data.gd")

	var bg := ColorRect.new()
	bg.color = BG_COLOR
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)

	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.set_anchors_preset(Control.PRESET_CENTER_TOP)
	grid.offset_left = -620
	grid.offset_right = 620
	grid.offset_top = 14
	bg.add_child(grid)

	for entry in hero_data.hero_names():
		var hero := String(entry)
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 3)
		var art = portrait.try_make(hero, CELL_W, CELL_H, 0.32)
		cell.add_child(art if art != null else _label("缺图 " + hero, DANGER_COLOR))
		var kingdom := String((hero_data.HEROES[hero] as Dictionary).get("kingdom", ""))
		cell.add_child(_label("%s·%s" % [kingdom, hero], TEXT_COLOR))
		grid.add_child(cell)
	return bg


func _label(text: String, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", color)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return lbl


func _parse_args(args: Array) -> void:
	for i in args.size():
		var a := String(args[i])
		if not a.begins_with("--"):
			continue
		var val := String(args[i + 1]) if i + 1 < args.size() else ""
		match a.trim_prefix("--"):
			"mode": _mode = val
			"out": _out = val
			"hero": _hero = val
			"bots": _bots = int(val) if val.is_valid_int() else _bots
			"frames": _frames = int(val) if val.is_valid_int() else _frames
			"cycle": _cycle = int(val) if val.is_valid_int() else _cycle
