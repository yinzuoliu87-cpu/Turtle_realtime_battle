extends Node
## verify_eq_countdown.gd — 周期装备「下一次还要多久」画成装备格充能条(用户 11-28「信息面板那里…向玩家去展示, 比如说下个东西还有多少秒释放」;
##   同日 #13「不需要加倒计时…以充能条形式去展示」⇒ 取代「本局」第一行写字)。
## 数据: EqCountdown 每帧把各件已有计时器换算成进度(0~FILL_Q)写进 u._eq_cd; 头像下装备格 / 信息面板装备格的条读它。
##   ① 静态对账: 文案写「每 X 秒」的装备, 每件要么登记了读哪个计时器(SRC), 要么在 LEDGER 写明不接的原因; 两边不重叠
##   ② 真跑: 每件登记的装备单独带上、逐步推进 sim —— 条必须真的「攒满又清空」, 两次清空的间隔 = 这一件的周期。
##      读错计时器(键名写错 / 读了别的件的)⇒ 不会清空或间隔不对 ⇒ 红。
##   ③ 条真画出来: 头像下装备格 + 信息面板装备格都挂了条, 填充比例 = 镜像的进度; 「本局」不再写「N 秒后」
##   ④ 直播: `_eq_cd` 在 StreamRecorder.UKEYS_INFO(观战 / 回放也看得到)
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const DT := 1.0 / 30.0
var s = null
var _n := 0
var _fail := 0


func _ok(name: String, cond: bool, detail: String = "") -> void:
	_n += 1
	if cond:
		print("  [PASS] ", name)
	else:
		_fail += 1
		print("  [FAIL] ", name, "  ", detail)


func _ready() -> void:
	await get_tree().process_frame
	_static()
	await _live()
	_ok("④ _eq_cd 随直播下发(UKEYS_INFO)", StreamRecorder.UKEYS_INFO.has("_eq_cd"))
	print("")
	print("  (共 %d 条断言)" % _n)
	if _fail == 0:
		print("ALL PASS — 周期装备充能条")
	else:
		print("FAIL x%d" % _fail)
	get_tree().quit()


func _periodic_ids() -> Array:
	var re := RegEx.create_from_string("每\\s*(\\{C:[^}]+\\}|[\\d./]+)\\s*秒")
	var out: Array = []
	var f := FileAccess.open("res://data/phase2-equipment.json", FileAccess.READ)
	var arr = JSON.parse_string(f.get_as_text())
	for e in arr:
		if re.search(str((e as Dictionary).get("effectDesc1", ""))) != null:
			out.append(str(e["id"]))
	return out


func _static() -> void:
	print("── ① 静态对账 ──")
	var ids := _periodic_ids()
	_ok("★分母: 文案写「每 X 秒」的装备 ≥ 50 件", ids.size() >= 50, str(ids.size()))
	var miss: Array = []
	for id in ids:
		if not EqCountdown.SRC.has(id) and not EqCountdown.LEDGER.has(id):
			miss.append(id)
	_ok("★★每件周期件要么接了倒计时、要么在台账写明原因", miss.is_empty(), str(miss))
	var both: Array = []
	for id in EqCountdown.SRC:
		if EqCountdown.LEDGER.has(id):
			both.append(id)
	_ok("SRC 与 LEDGER 不重叠", both.is_empty(), str(both))
	var stale: Array = []
	for id in EqCountdown.LEDGER:
		if not ids.has(id):
			stale.append(id)
	_ok("台账里没有已不是周期件的旧条目", stale.is_empty(), str(stale))
	print("  (接了 %d 件 · 台账 %d 件)" % [EqCountdown.SRC.size(), EqCountdown.LEDGER.size()])


func _period(battle, id: String) -> float:
	var src: Array = EqCountdown.SRC[id]
	match str(src[0]):
		"iv":
			var iv: float = float(battle._EQ_CUSTOM_IV.get(id, 0.0))
			return iv if iv > 0.0 else float(EquipSystem.EQ_IV_BATCH1.get(id, 0.0))
		"e", "s":
			return EqCountdown._iv_of(src[2], 0)
		"acc", "cnt":
			return EqCountdown._iv_of(src[3], 0)
	match id:
		"p2eq_014": return EquipTickSystem.FORTRESS_IV
		"p2eq_035": return float(EquipTickSystem.GEAR_IV[0])
		"p2eq_095": return ShieldSynergySystem.HOLY_PERIOD
		"p2eq_060": return EqSpiritBatch.PARASOL_IDLE + EqSpiritBatch.PARASOL_OPEN
		"p2eq_041": return EquipSystem.TIDE_DELAY + 12.0
		"p2eq_027": return 3.0
		"p2eq_078": return EqGunBatch.EEL_IV
		"p2eq_126": return float(EqMagicBatch.PAGE_REGEN[0])
	return 0.0


func _arena(id: String) -> Dictionary:
	s._battle_rng.seed = 20261128
	s._dl_sys._dl_clear_units()
	var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
	var u: Dictionary = s._spawn._make_unit("basic", "left", c + Vector2(-60, 0))
	u["maxHp"] = 1.0e6; u["hp"] = 5.0e5; u["atk"] = 60.0; u["no_move"] = true
	var al: Dictionary = s._spawn._make_unit("basic", "left", c + Vector2(-120, 30))
	al["maxHp"] = 1.0e6; al["hp"] = 5.0e5; al["no_basic"] = true; al["no_move"] = true
	s._units.clear()
	s._units.append(u)
	s._units.append(al)
	for i in range(3):
		var e: Dictionary = s._spawn._make_unit("basic", "right", c + Vector2(40.0 + 60.0 * float(i), -30.0 + 30.0 * float(i)))
		e["maxHp"] = 1.0e7; e["hp"] = 1.0e7; e["atk"] = 1.0; e["no_move"] = true
		s._units.append(e)
	s._edit_mode = false
	s._over = false
	u["equips"] = [{"id": id, "star": 1}]
	u["eq_state"] = {id: {}}
	s._equip_sys._stats._eq_apply_all_stats()
	u["range_add"] = float(u.get("range_add", 0.0)) + 400.0
	## 锁住龟能: 小龟攒满会放「打击」施法定身 1.9 秒, 周期件按被控规则等它放完 ⇒ 间隔被拉长(不是倒计时的错)
	u["energy_lock_until"] = 1.0e9
	if id == "p2eq_126":
		## 浮空魔典只有远程携带才补书页: 摆成远程、书页清空(真实开战由 on_spawn 按近战 / 远程定 pmode)
		u["_magic_acc"] = {"pmode:" + id: 2.0, "pages:" + id: 0.0}
	if id == "p2eq_014":
		## 深海堡垒甲叠满硬化才开始汲取(没叠满时不显示倒计时, 见 EqCountdown._special)
		var st: Dictionary = u["eq_state"].get(id, {})
		st["harden_stacks"] = int(st.get("harden_cap", EquipTickSystem.FORTRESS_CAP))
		u["eq_state"][id] = st
	return u


func _live() -> void:
	print("── ② / ③ 真跑每一件 ──")
	var bad_wrap: Array = []
	var bad_line: Array = []
	var bad_bar: Array = []
	var tried := 0
	for id in EqCountdown.SRC:
		## 每件新开一个战斗场: 共用一个场时前一件留下的全局状态(时停 / 在途弹道…)会拖慢后一件(11-28 实测 093 钟只走了 18.8/25.5 秒)
		if s != null:
			s.queue_free()
			await get_tree().process_frame
		s = RB.new()
		add_child(s)
		for _j in range(3):
			await get_tree().process_frame
		s._deterministic = true
		s.set_process(false)
		var u: Dictionary = _arena(id)
		var iv: float = _period(s, id)
		var steps: int = int(ceil((2.0 * iv + 1.5) / DT))
		var t_start: float = float(s._t)
		var prev := -9
		var prev_ph := 0
		var wraps: Array = []
		var line_ok := true
		var seen := {}
		var ph_max := {}
		var bar_ok := false
		for k in range(steps):
			s._sim_step(DT, false, false)
			var vp: Array = EqCountdown.decode(u, id)
			## 进度量化成整数级(0~FILL_Q)比较
			var v: int = roundi(float(vp[0]) * EqCountdown.FILL_Q) if float(vp[0]) >= 0.0 else -1
			var ph: int = int(vp[1])
			seen["%d@%d" % [v, ph]] = true
			if v >= 0:
				ph_max[ph] = maxi(int(ph_max.get(ph, 0)), v)
			## 清空 = 第 0 段(攒着)进度往回掉 / 第 1 段(进行中)进度往上跳 / 换段
			if prev >= 0 and v >= 0 and ((ph == 0 and v < prev - 20) or (ph == 1 and v > prev + 20) or ph != prev_ph):
				wraps.append(float(k + 1) * DT)
			prev = v
			prev_ph = ph
			if v >= 30 and v <= 70 and not bar_ok:
				bar_ok = _bars_match(u, id, float(vp[0]))
				if s._info_sys.eq_stats_text_live(u, id).contains("秒后"):
					line_ok = false
		if not bar_ok:
			bad_bar.append(id)
		tried += 1
		var gap: float = (float(wraps[1]) - float(wraps[0])) if wraps.size() >= 2 else -1.0
		var ok_w: bool = wraps.size() >= 2 and absf(gap - iv) <= 0.25
		match id:
			"p2eq_060":
				## 两段交替: 收 7 秒 → 撑 2.5 秒 → 收 7 秒…: 第一次跳在 7 秒(撑开), 之后间隔 2.5 / 7 交替
				ok_w = wraps.size() >= 3 and absf(float(wraps[0]) - EqSpiritBatch.PARASOL_IDLE) <= 0.25 \
					and absf(float(wraps[1]) - float(wraps[0]) - EqSpiritBatch.PARASOL_OPEN) <= 0.25 \
					and absf(float(wraps[2]) - float(wraps[1]) - EqSpiritBatch.PARASOL_IDLE) <= 0.25
			"p2eq_027":
				## 就绪后满格等下一次攻击才放 ⇒ 两次清空的间隔 = 3 秒 + 等攻击(不超过一个攻击间隔)
				ok_w = wraps.size() >= 2 and gap >= 3.0 - 0.25 and gap <= 3.0 + 1.6
			"p2eq_117":
				## 按攻击次数(不是秒): 每 3 次一发 ⇒ 条只有 0 / 33 / 67 三格, 至少清空一次
				ok_w = not wraps.is_empty() and seen.has("0@0") and seen.has("33@0") and seen.has("67@0") and seen.size() == 3
			"p2eq_041":
				## 一次性两段: 涨潮前攒满(5 秒) → 涨潮中从满往下走(12 秒) → 退潮后不显示
				ok_w = int(ph_max.get(0, -1)) >= 95 and int(ph_max.get(1, -1)) >= 95 and prev == -1 \
					and not wraps.is_empty() and absf(float(wraps[0]) - EquipSystem.TIDE_DELAY) <= 0.25
		if not ok_w:
			bad_wrap.append("%s(周期 %.1f, 跳回 %s, 见过 %s, 对局钟走了 %.2f / 步长合计 %.2f)" % [id, iv, str(wraps), str(seen.keys()), float(s._t) - t_start, float(steps) * DT])
		if not line_ok:
			bad_line.append(id)
	_ok("★分母: 真跑了 %d 件" % tried, tried == EqCountdown.SRC.size() and tried >= 40)
	_ok("★★② 每件的条都攒满再清空, 间隔 = 这件的周期", bad_wrap.is_empty(), "\n      " + "\n      ".join(bad_wrap))
	_ok("★★③ 头像下装备格 + 信息面板装备格都画了条, 填充比例 = 进度", bad_bar.is_empty(), str(bad_bar))
	_ok("③ 「本局」不再写「N 秒后…」(改成条)", bad_line.is_empty(), str(bad_line))


## 两处装备格真建出来、刷一遍, 量填充比例(锚点)是不是等于镜像的进度
func _bars_match(u: Dictionary, id: String, f: float) -> bool:
	u["panel_charge_bars"] = []
	u["panel_count_labels"] = []
	var slot: Control = s._make_panel_equip_slot(u, id)
	var ok_h := false
	for cb in u["panel_charge_bars"]:
		if bool((cb as Dictionary).get("cd", false)):
			ok_h = absf(((cb as Dictionary)["fill"] as ColorRect).anchor_right - f) < 0.011
	slot.free()
	if EquipReadouts.CHARGE.has(id):
		return true   # 已有自己的充能条(075): 两处画的是它自己那条, 不画周期条
	var vb := VBoxContainer.new()
	add_child(vb)
	s._info_sys._info_equip_slots(vb, u)
	var cdb: Node = vb.find_child("CdBar", true, false)
	var ok_i: bool = cdb != null and (cdb as Control).visible and absf(((cdb as Control).get_child(0) as ColorRect).anchor_right - f) < 0.011
	vb.free()
	return ok_h and ok_i
