extends RefCounted
## 探针：B 预载 A，并用 A 作为成员类型
const A := preload("res://tools/_cyc_a.gd")

var e: A


func hi() -> String:
	return e.hello() if e != null else ""
