class_name Panorama
extends Control

## 全景横扫：一张很宽的白天照片从左往右推着走，走到右端不硬切回起点，
## 而是让下一份从左边露头、两份溶在一起接上，所以循环看不出接缝。
## 只做摆位，整层的明暗（和夜景交叉淡入淡出）仍由 Backdrop 管这一节点的 modulate.a。

## 一整趟横扫的时长：慢到只是让背景活着，不抢牌桌的注意力。
const PAN_SECONDS := 66.0

## 首尾相接那一段的溶解时长。
const WRAP_FADE_SECONDS := 1.8

## 竖向多铺一点点：取整之后左右边缘不会漏出底色。
const OVERSCAN := 1.04

var texture: Texture2D

var _clock := 0.0
var _copies: Array[TextureRect] = []


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 2:
		var copy := TextureRect.new()
		copy.name = "Pan%d" % i
		copy.texture = texture
		copy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		copy.stretch_mode = TextureRect.STRETCH_SCALE
		copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(copy)
		_copies.append(copy)
	_lay(0.0)


func _process(delta: float) -> void:
	if not visible or texture == null or modulate.a <= 0.0:
		return
	seek(_clock + delta)


## 把表拨到 seconds 处并立刻重排一次。_process 每帧走这里，自检也走这里——
## 用例据此把时间钉死，不必跟着真实帧率猜。
func seek(seconds: float) -> void:
	_clock = fmod(seconds, PAN_SECONDS)
	_lay(_clock / PAN_SECONDS)


## head 是当前这一份走到的位置（0 在最左，1 在最右）；
## 另一份是「上一趟」，它已经到头，继续往左滑的同时淡出。
func _lay(head: float) -> void:
	var view := size
	if view.x <= 0.0 or view.y <= 0.0:
		return
	var photo_h := view.y * OVERSCAN
	var photo_w := photo_h * float(texture.get_width()) / float(texture.get_height())
	var sweep := photo_w - view.x
	if sweep <= 0.0:
		## 窗口宽过照片能铺满的极限时没有可扫的余量：那就不扫，摆正、只留一份。
		_copies[0].size = Vector2(photo_w, photo_h)
		_copies[0].position = Vector2((view.x - photo_w) * 0.5, (view.y - photo_h) * 0.5)
		_copies[0].modulate.a = 1.0
		_copies[1].modulate.a = 0.0
		return
	var wrap := clampf(WRAP_FADE_SECONDS / PAN_SECONDS, 0.02, 0.45)
	var top := (view.y - photo_h) * 0.5
	_place(_copies[0], head, photo_w, photo_h, top, sweep, head / wrap if head < wrap else 1.0)
	## 交接那一下「上一趟」停在右端不动、只淡出：跟着一起滑就会把照片右边缘拖出窗外，
	## 露出后面那张夜景来。
	_place(_copies[1], minf(head + 1.0, 1.0), photo_w, photo_h, top, sweep, maxf(0.0, 1.0 - head / wrap))


func _place(
	copy: TextureRect, phase: float, w: float, h: float, top: float, sweep: float, alpha: float
) -> void:
	copy.size = Vector2(w, h)
	copy.position = Vector2(-phase * sweep, top)
	copy.modulate.a = alpha
