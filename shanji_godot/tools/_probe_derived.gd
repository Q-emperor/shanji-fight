extends "res://tools/_probe_base.gd"

func derived_only() -> String:
	return "derived:" + str(Inner.new().v) + ":" + str(E.B) + ":" + str(field)

func use_static() -> String:
	return tag()
