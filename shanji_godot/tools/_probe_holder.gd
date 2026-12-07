extends RefCounted
## 探针：带常量/枚举/类别名的持有者（模拟将来的 game_engine.gd）

enum Phase { A, B, C }
const NUM := 5
const STATE := preload("res://tools/_probe_state.gd")
const PHASE_ENUM := Phase


func make_state() -> STATE:
	return STATE.new()
