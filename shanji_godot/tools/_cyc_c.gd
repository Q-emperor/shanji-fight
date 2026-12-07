class_name ProbeCycC
extends RefCounted
## 探针：全局类名互指的一端（不 preload D）

var c: ProbeCycD


func yo() -> String:
	return "c"
