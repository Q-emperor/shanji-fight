extends SceneTree
## 探针：循环 preload 与「用 class_name 全局类断环」两种做法哪个能跑

func _init() -> void:
	var ok := 0
	# 1) 循环 preload：A -> B -> A
	var a = load("res://tools/_cyc_a.gd")
	if a != null:
		var inst = a.new()
		var b = inst.make_b()
		if b != null and b.hi() == "a":
			print("PASS 1 cyclic preload with type hint")
			ok += 1
		else:
			print("FAIL 1b cyclic preload runtime")
	else:
		print("FAIL 1a cyclic preload load")
	# 2) 全局类名互指：C <-> D（无 preload）
	var c = load("res://tools/_cyc_c.gd")
	if c != null:
		var ci = c.new()
		var ci2 = load("res://tools/_cyc_d.gd").new()
		ci2.c = ci
		if ci2.c.yo() == "c":
			print("PASS 2 global class_name cycle")
			ok += 1
		else:
			print("FAIL 2b global class cycle runtime")
	else:
		print("FAIL 2a global class cycle load")
	print("PROBE_RESULT %d/2" % ok)
	quit(0 if ok == 2 else 1)
