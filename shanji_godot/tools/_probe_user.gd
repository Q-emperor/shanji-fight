extends RefCounted
## 探针：从「外部」用别名类型（模拟 bot_ai.gd 用 GameEngine.PlayerState）。

const Holder := preload("res://tools/_probe_holder.gd")


func run() -> int:
	var x: Holder.STATE = Holder.STATE.new()
	var p = Holder.STATE.new()
	var q: Holder.STATE = Holder.new().make_state()
	return int(x.v) + int(p.v) + int(q.v)
