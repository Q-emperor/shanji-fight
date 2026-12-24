## 桌面特效导演（从 game_table.gd 抽出，行为不变）。
## 只通过 `t` 读写桌面成员；这一簇里唯一进规则的地方是照着引擎日志派生特效，
## 所以拆出去以后单机/联机都不受影响。
extends RefCounted
class_name TableFx

## game_table.gd 的实例。故意不写类型，避免与 game_table 形成循环依赖。
var t

const PlayMotion = preload("res://scripts/ui/play_motion.gd")
var _last_play := -1
var _active_actors := {}
var _animated_cards := {}
# 槽位共享此表，仅暂缓画出牌面；规则、技能与倒计时始终读取真实状态。
var in_flight := {}

# 伤害、响应等仍由原日志触发，主动出牌只认引擎成功确认的事件。
var _rx_damage: RegEx
var _rx_heal: RegEx
var _rx_use_on: RegEx
var _rx_use: RegEx
var _rx_equip: RegEx
var _rx_play: RegEx
var _rx_skill: RegEx
var _rx_death: RegEx
var _rx_draw: RegEx
var _rx_discard: RegEx
var _rx_judge: RegEx
var _rx_shuffle: RegEx


func _init(table) -> void:
	t = table
	_compile_regexes()

## 玩家名不含空格，所以用 \S+ 锁定主语，避免把整句当成名字。
## 联机时日志来自 Python 服务器，措辞和本引擎差一个「了」字、阵亡行还带 💀 前缀，
## 所以这些式子都得把「了」写成可选，否则联机桌面演不出飞牌、摸牌和阵亡。
## 初次进入或中途观战先对齐序号，避免把历史出牌重播一遍。
func sync_plays(plays: Array) -> void:
	_active_actors.clear()
	if _last_play < 0:
		_last_play = 0 if plays.is_empty() else int(plays.back()["seq"])
		return
	for play in plays:
		var serial := int(play["seq"])
		if serial <= _last_play:
			continue
		_last_play = serial
		var pid := str(play["player_id"])
		_active_actors[pid] = true
		for card in play["cards"]:
			_animated_cards[int(card["card_id"])] = pid
		var motion := PlayMotion.new()
		t._fx.add_child(motion)
		for card in play["cards"]:
			in_flight[int(card["card_id"])] = motion.get_instance_id()
		motion.start(t, play)
		Sfx.play("card")


## 主动牌已有独立时间轴，原待结算区仅保留响应牌及旧服务器发来的牌。
func is_active_card(rec: Dictionary) -> bool:
	var cid := int(rec.get("card", {}).get("card_id", -1))
	return _animated_cards.get(cid) == rec.get("player_id", "")


func pending_without_plays(records: Array) -> Array:
	var remaining: Array = []
	var held := {}
	for rec in records:
		var cid := int(rec.get("card", {}).get("card_id", -1))
		if is_active_card(rec):
			held[cid] = _animated_cards[cid]
		else:
			remaining.append(rec)
	_animated_cards = held
	return remaining


func _compile_regexes() -> void:
	_rx_damage = _rx("^(\\S+) 受到 (\\d+) 点伤害")
	_rx_heal = _rx("^(\\S+).*?回复 ?(\\d+) ?点体力")
	_rx_use_on = _rx("^(\\S+) 对 (\\S+) 使用了?【(.+?)】")
	_rx_use = _rx("^(\\S+) 使用了?【(.+?)】")
	_rx_equip = _rx("^(\\S+) 装备了?【(.+?)】")
	_rx_play = _rx("^(\\S+)(?: 在【[^】]+】中| )(?:打出|出)了?【(.+?)】")
	_rx_skill = _rx("^(\\S+) 发动【(.+?)】")
	_rx_death = _rx("^(?:💀 )?(\\S+) 阵亡")
	_rx_draw = _rx("^(\\S+) 摸了? ?(\\d+) 张牌")
	_rx_discard = _rx("^(\\S+) 弃置 (\\d+) 张")
	_rx_judge = _rx("^(\\S+) 的【(.+?)】判定：(.+)$")
	_rx_shuffle = _rx("^牌堆已重新洗牌")


func _rx(pattern: String) -> RegEx:
	var re := RegEx.new()
	re.compile(pattern)
	return re




## 这一行日志算不算「有人真把一张【肘】打了出去」：只认紧挨着【肘】的
## 使用 / 打出 / 当 三个动词，于是「拒绝出【肘】」「未出【肘】」
## 「【仁王盾】挡住了黑色的【肘】」「此【肘】视为火【肘】」这些结果行都不会误响；
## 装备说明里那句「你使用【肘】无视目标的防具」用「效果：」挡掉。
## 两个引擎的措辞都在这条规则里（联机时日志来自 Python 服务器）。
static func is_attack_play_line(line: String) -> bool:
	if not line.contains("【肘】") or line.contains("效果："):
		return false
	for verb in ["使用了【肘】", "使用【肘】", "打出了【肘】", "打出【肘】", "当【肘】"]:
		if line.contains(verb):
			return true
	return false


## 这一批新日志里只要有人打出过【肘】就叫一声。不走 _play_fx：
## 那边一次只演最近 4 个特效，机器人连打时这声会被挤掉。
func _play_attack_voices(lines: Array) -> void:
	for raw in lines:
		if is_attack_play_line(String(raw)):
			Sfx.play("man")
			return


# ---------------------------------------------------------------------------


# 桌面特效：全部由引擎日志派生
# ---------------------------------------------------------------------------

## 把新增日志行翻译成特效事件，按时间顺序错峰播放。
## 机器人连续行动时一次刷新可能积压十几条，只演最近 4 条，避免糊屏。
func _play_fx(lines: Array, state: Dictionary) -> void:
	if t._fx == null or lines.is_empty():
		return
	var events := _fx_events(lines, state)
	if events.is_empty():
		return
	var first := maxi(0, events.size() - 4)
	for i in range(first, events.size()):
		var ev: Dictionary = events[i]
		var delay := float(i - first) * 0.14
		var kind := String(ev.get("k", ""))
		match kind:
			"damage":
				_after(delay, _fx_damage.bind(String(ev["pid"]), int(ev["amount"])))
			"heal":
				_after(delay, _fx_heal.bind(String(ev["pid"]), int(ev["amount"])))
			"card":
				_after(delay, _fx_card.bind(String(ev["pid"]), String(ev["name"]), String(ev["kind"])))
			"aim":
				# 等飞牌落到桌面后再点亮目标行。
				_after(delay + 0.28, _fx_aim.bind(String(ev["pid"])))
			"skill":
				_after(delay, _fx_skill.bind(String(ev["pid"]), String(ev["name"])))
			"death":
				_after(delay, _fx_death.bind(String(ev["pid"])))
			"draw":
				_after(delay, _fx_draw.bind(String(ev["pid"]), int(ev["n"])))
			"discard":
				_after(delay, _fx_discard.bind(String(ev["pid"]), int(ev["n"])))
			"judge":
				_after(delay, _fx_judge.bind(String(ev["pid"]), String(ev["label"])))
			"shuffle":
				_after(delay, _fx_shuffle)


## 延迟执行：Tween 绑在特效层上，桌面释放时自动作废。
func _after(delay: float, fn: Callable) -> void:
	if delay <= 0.0:
		fn.call()
		return
	var tw: Tween = t._fx.create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(fn)


func _fx_events(lines: Array, state: Dictionary) -> Array:
	var out: Array = []
	var names := _name_to_pid(state)
	for raw in lines:
		var line := String(raw)
		var m := _rx_damage.search(line)
		if m != null:
			var pid := _pid_of(names, m.get_string(1))
			if pid != "":
				out.append({"k": "damage", "pid": pid, "amount": m.get_string(2).to_int()})
			continue
		m = _rx_heal.search(line)
		if m != null:
			var hid := _pid_of(names, m.get_string(1))
			if hid != "":
				out.append({"k": "heal", "pid": hid, "amount": m.get_string(2).to_int()})
			continue
		m = _rx_death.search(line)
		if m != null:
			var did := _pid_of(names, m.get_string(1))
			if did != "":
				out.append({"k": "death", "pid": did})
			continue
		m = _rx_use_on.search(line)
		if m != null:
			if _active_actors.has(_pid_of(names, m.get_string(1))):
				continue
			_append_card_event(out, names, m.get_string(1), m.get_string(3))
			var tid := _pid_of(names, m.get_string(2))
			if tid != "":
				out.append({"k": "aim", "pid": tid})
			continue
		m = _rx_use.search(line)
		if m != null:
			if _active_actors.has(_pid_of(names, m.get_string(1))):
				continue
			_append_card_event(out, names, m.get_string(1), m.get_string(2))
			continue
		m = _rx_equip.search(line)
		if m != null:
			if _active_actors.has(_pid_of(names, m.get_string(1))):
				continue
			_append_card_event(out, names, m.get_string(1), m.get_string(2))
			continue
		m = _rx_play.search(line)
		if m != null:
			_append_card_event(out, names, m.get_string(1), m.get_string(2))
			continue
		m = _rx_draw.search(line)
		if m != null:
			var drw := _pid_of(names, m.get_string(1))
			if drw != "":
				out.append({"k": "draw", "pid": drw, "n": m.get_string(2).to_int()})
			continue
		m = _rx_discard.search(line)
		if m != null:
			var dsc := _pid_of(names, m.get_string(1))
			if dsc != "":
				out.append({"k": "discard", "pid": dsc, "n": m.get_string(2).to_int()})
			continue
		m = _rx_judge.search(line)
		if m != null:
			var jid := _pid_of(names, m.get_string(1))
			if jid != "":
				out.append({"k": "judge", "pid": jid, "label": m.get_string(3)})
			continue
		if _rx_shuffle.search(line) != null:
			out.append({"k": "shuffle"})
			continue
		m = _rx_skill.search(line)
		if m != null:
			var sid := _pid_of(names, m.get_string(1))
			if sid != "":
				out.append({"k": "skill", "pid": sid, "name": m.get_string(2)})
	return out


func _append_card_event(out: Array, names: Dictionary, actor: String, card_name: String) -> void:
	var pid := _pid_of(names, actor)
	if pid == "":
		return
	out.append({"k": "card", "pid": pid, "name": card_name, "kind": _kind_of_name(card_name)})


func _name_to_pid(state: Dictionary) -> Dictionary:
	var map := {}
	for info in (state.get("players") as Array):
		var entry := info as Dictionary
		if entry == null:
			continue
		map[String(entry.get("name", ""))] = String(entry.get("player_id", ""))
	return map


func _pid_of(names: Dictionary, display: String) -> String:
	if display == "":
		return ""
	return String(names.get(display, ""))


const BASIC_CARD_NAMES := ["肘", "闪", "大台北", "酒"]
const EQUIP_HINTS := ["刀", "剑", "斧", "盾", "甲", "扇", "戟", "矛", "弓", "马",
		"袍", "铠", "靴", "冠", "坠", "绶", "鼎", "印"]


func _kind_of_name(card_name: String) -> String:
	if BASIC_CARD_NAMES.has(card_name):
		return "基本"
	for hint in EQUIP_HINTS:
		if card_name.contains(hint):
			return "装备"
	return "锦囊"


func _fx_damage(pid: String, amount: int) -> void:
	var row := t._player_rows.get(pid) as Control
	if row == null:
		return
	t._fx.float_number("-%d" % amount, Color("#ff5252"), _row_top_center(pid))
	## 数字往上飘的同时，座位正中心炸一圈红的：余光扫到才知道哪儿挨了一下。
	t._fx.burst(_row_center(pid), Color("#ff5252"), 34.0 + 5.0 * float(amount))
	_pulse_seat(pid, Color(1.6, 0.5, 0.5))
	Sfx.play("hit")


func _fx_heal(pid: String, amount: int) -> void:
	var row := t._player_rows.get(pid) as Control
	if row == null:
		return
	t._fx.float_number("+%d" % amount, Color("#69f0ae"), _row_top_center(pid))
	t._fx.burst(_row_center(pid), Color("#69f0ae"), 30.0)
	_pulse_seat(pid, Color(0.7, 1.5, 0.9), 0.4)
	Sfx.play("heal")


## 出牌三件套：牌名挂出来、牌飞过去、落点炸一圈同色光环，
## 顺带让出牌者自己的座位亮一下 —— 光看飞牌不容易认出发起人。
## 装备牌落在玩家身上（它确实挂在那儿），其余一律砸进桌角的弃牌堆。
func _fx_card(pid: String, card_name: String, kind: String) -> void:
	## 还挂在中央待结算的牌：中央已经有真牌面了，不再弹文本牌、也不提前飞走。
	if t._fx != null and t._fx.pending_covers(pid, card_name):
		_pulse_seat(pid, Color(1.3, 1.22, 0.85), 0.26)
		Sfx.play("card")
		return
	t._fx.show_played(t._display_name(pid), card_name, kind)
	var tint := FxLayer.kind_color(kind)
	if kind == "装备" or t._discard_pile == null:
		var at := _row_center(pid)
		t._fx.fly_card(card_name, kind, _action_origin(pid), at,
				_burst_at.bind(at, tint, 34.0))
	else:
		var at := _pile_center(t._discard_pile)
		t._fx.fly_card(card_name, kind, _action_origin(pid), at,
				_on_pile_landed.bind(card_name, kind, at))
	_pulse_seat(pid, Color(1.3, 1.22, 0.85), 0.26)
	Sfx.play("card")


## 牌片触到落点那一刻：牌摞沉一下、炸一圈光。数字会涨、面会换成这张新牌，
## 三件事同一帧发生，玩家才知道「刚才那张牌落这儿了」。
## card_name 为空 = 落进来一张看不清的牌（弃置、判定），联机下堆顶就此作废。
func _on_pile_landed(card_name: String, kind: String, at: Vector2) -> void:
	_burst_at(at, FxLayer.kind_color(kind) if kind != "" else GameTheme.GOLD, 44.0)
	if t._discard_pile == null:
		return
	t._discard_pile.land()
	if t.online_mode:
		t._discard_pile.set_top({} if card_name == "" else {"name": card_name, "type": kind})


func _burst_at(at: Vector2, color: Color, radius: float) -> void:
	if t._fx != null:
		t._fx.burst(at, color, radius)


func _fx_skill(pid: String, skill: String) -> void:
	t._fx.float_text("【%s】" % skill, GameTheme.GOLD, _row_top_center(pid) - Vector2(0, 26))
	_pulse_seat(pid, Color(1.4, 1.25, 0.7), 0.4)
	Sfx.play("skill")


## 被锦囊/肘指定为目标时，座位金闪一下。
func _fx_aim(pid: String) -> void:
	_pulse_seat(pid, Color(1.35, 1.15, 0.6), 0.45)


## 闪光同时打在左侧名册行和桌上的座位牌上：这一眼往哪儿看都有可能，
## 只亮一处的那处就成了「刚才到底谁挨了一下」的盲点。
func _pulse_seat(pid: String, color: Color, duration := 0.32) -> void:
	t._fx.pulse(t._player_rows.get(pid) as Control, color, duration)
	t._fx.pulse(t._seat_badges.get(pid) as Control, color, duration)


## 摸牌：牌堆顶飞牌背到该玩家座位上，牌堆数字在下一次刷新时自己滚下去。
## 摸 2 张只演 2 片，再多就糊成一片了。
func _fx_draw(pid: String, n: int) -> void:
	if t._deck_pile == null or t._player_rows.get(pid) == null:
		return
	var dst := _row_center(pid)
	for i in mini(n, 2):
		_after(float(i) * 0.12, _fly_deck_to.bind(dst))
	Sfx.play("card")


## 弃牌阶段移出你的手牌：从座位飞回弃牌堆。
func _fx_discard(pid: String, n: int) -> void:
	if t._discard_pile == null or t._player_rows.get(pid) == null:
		return
	for i in mini(n, 2):
		_after(float(i) * 0.12, _fly_to_discard.bind(pid))


## 判定：翻开的判定牌从座位落进弃牌堆，判的是什么也一并飘在座位上方。
func _fx_judge(pid: String, label: String) -> void:
	if t._player_rows.get(pid) == null:
		return
	t._fx.float_text("判定 %s" % label, GameTheme.GOLD, _row_top_center(pid) - Vector2(0, 26))
	if t._discard_pile != null:
		## 判定牌面上写的是「黑桃 7」而不是牌名，飞过去认得出是张牌就够了，
		## 别把它塞进弃牌堆堆顶——那一格要留给真正的牌名。
		t._fx.fly_card(label, "", _row_center(pid), _pile_center(t._discard_pile),
				_on_pile_landed.bind("", "", _pile_center(t._discard_pile)))


## 牌堆摸空后洗回弃牌堆：数字会跳回一大截，再补一句「洗牌」。
func _fx_shuffle() -> void:
	if t._deck_pile == null:
		return
	t._fx.float_text("洗牌", GameTheme.GOLD, _pile_center(t._deck_pile) - Vector2(0, 34))
	t._deck_pile.set_count(t._deck_pile.count(), true)


func _fly_deck_to(dst: Vector2) -> void:
	if t._fx != null and t._deck_pile != null:
		t._fx.fly_back(_pile_center(t._deck_pile), dst)


func _fly_to_discard(pid: String) -> void:
	if t._fx != null and t._discard_pile != null:
		var at := _pile_center(t._discard_pile)
		t._fx.fly_back(_row_center(pid), at, _on_pile_landed.bind("", "", at))


## 牌摞中心：飞牌的起落点。取 global_position + size，尺寸未展开时退到桌面中心。
func _pile_center(pile: Control) -> Vector2:
	if pile == null:
		return _table_center()
	return _fx_local(pile.global_position + pile.size / 2.0)


func _fx_death(pid: String) -> void:
	var row := t._player_rows.get(pid) as Control
	if row == null:
		return
	t._fx.float_text("阵亡", Color("#ff1744"), _row_top_center(pid))
	t._fx.pulse(row, Color(1.8, 0.35, 0.35), 0.6)
	Sfx.play("death")


## 飘字锚点：放在玩家行右上角偏内，上浮时不会压到上一行。
## 特效锚点先取桌上的座位牌：牌就摆在玩家席位上，伤害数字和飞牌落在那儿
## 才看得见是谁的事；座位牌还没建好（首帧、观战）才退回左侧名册行。
func _seat_anchor(pid: String) -> Control:
	var badge := t._seat_badges.get(pid) as Control
	if badge != null and badge.is_visible_in_tree() and badge.size.x > 1.0:
		return badge
	var row := t._player_rows.get(pid) as Control
	if row == null or row.size.x <= 1.0:
		return null
	return row


func _row_top_center(pid: String) -> Vector2:
	var anchor := _seat_anchor(pid)
	if anchor == null:
		return _table_center()
	var p: Vector2
	## 座位牌比名册行窄得多，靠右上角排版会飘到牌外头，统一用牌顶中线。
	if anchor != t._player_rows.get(pid):
		p = _fx_local(anchor.global_position + Vector2(anchor.size.x / 2.0, 8.0))
	else:
		p = _fx_local(anchor.global_position + Vector2(anchor.size.x - 34.0, 10.0))
	## 上沿那两张牌的牌顶离桌布边缘只剩几十像素，再往上飘就飘到标题行里去了。
	if t._surface != null:
		p.y = maxf(p.y, _fx_local(t._surface.global_position).y + 14.0)
	return p


## 飞牌锚点：座位正中央，摸来的牌落在这块牌上。
func _row_center(pid: String) -> Vector2:
	var anchor := _seat_anchor(pid)
	if anchor == null:
		return _table_center()
	return _fx_local(anchor.global_position + anchor.size / 2.0)


func _table_center() -> Vector2:
	if t._surface == null or t._fx == null:
		return Vector2(640, 360)
	return _fx_local(t._surface.global_position + t._surface.size / 2.0)


## 飞牌起点：自己出的牌从手牌区起飞，别人出的牌从其玩家行起飞。
func _action_origin(pid: String) -> Vector2:
	if pid == t.player_id and t._hand_box != null:
		return _fx_local(t._hand_box.global_position + t._hand_box.size / 2.0)
	return _row_top_center(pid)


## 全局坐标 → 特效层坐标。Control 没有 to_local，用 make_canvas_position_local，
## 包一层还能统一处理特效层尚未创建的情况。
func _fx_local(global_pos: Vector2) -> Vector2:
	if t._fx == null:
		return global_pos
	return t._fx.make_canvas_position_local(global_pos)
