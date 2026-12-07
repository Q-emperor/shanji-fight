extends SceneTree

const B = preload("res://tools/_probe_base.gd")
const D = preload("res://tools/_probe_derived.gd")

func _init() -> void:
	var inst = D.new()
	print("call_derived=", inst.call_derived())
	print("use_static=", inst.use_static())
	print("field=", inst.field)
	print("D.E.B=", D.E.B)
	print("D.Inner=", D.Inner.new().v)
	print("B.tag=", B.tag())
	quit(0)
