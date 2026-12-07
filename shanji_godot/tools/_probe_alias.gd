extends SceneTree
## 探针：验证拆分规则文件所需的 GDScript 语义
##   1) 通过实例访问脚本常量 / 枚举
##   2) const 别名指向脚本类，能否 .new() / 当类型
##   3) 外部脚本通过 const 别名拿到类型

const Holder := preload("res://tools/_probe_holder.gd")


func _init() -> void:
	var ok := 0
	var o = Holder.new()
	if int(o.NUM) == 5:
		print("PASS 1a instance const")
		ok += 1
	else:
		print("FAIL 1a instance const -> ", o.NUM)
	if int(o.Phase.B) == 1:
		print("PASS 1b instance enum member")
		ok += 1
	else:
		print("FAIL 1b instance enum member")
	var s = o.STATE.new()
	if s.hello() == "state-ok":
		print("PASS 2 const->script .new()")
		ok += 1
	else:
		print("FAIL 2")
	var u = load("res://tools/_probe_user.gd").new()
	var got: int = u.run()
	if got == 3:
		print("PASS 3 external alias type + new")
		ok += 1
	else:
		print("FAIL 3 -> ", got)
	print("PROBE_RESULT %d/3" % ok)
	quit(0 if ok == 3 else 1)
