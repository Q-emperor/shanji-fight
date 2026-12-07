extends RefCounted
## 探针：独立的状态类，验证「engine 里的 const 别名能否当外部类型用」。

var v := 1


func hello() -> String:
	return "state-ok"
