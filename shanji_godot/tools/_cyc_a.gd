extends RefCounted
## 探针：循环 preload 是否被允许（A 预载 B，B 预载 A）
const B := preload("res://tools/_cyc_b.gd")

var b


func hello() -> String:
	return "a"


func make_b():
	b = B.new()
	return b
