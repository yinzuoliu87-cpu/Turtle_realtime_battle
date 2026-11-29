extends Node
## verify_sword_storm_chain.gd — 006 千刃风暴的【因果链 + 画面对判定】门禁 (2026-09-07 立; 2026-11-29 画面重做后改写)
##
## ══════════════════════════════════════════════════════════════════
##  ★这个文件要守住的是用户的哪几句话
## ══════════════════════════════════════════════════════════════════
## 用户 2026-09-07:「你不能凭空没有逻辑出现」⇒ 召唤缝 → 剑从缝里长出来 → 剑排前推, 每一步都有因,
##   而且**缝的位置与数量就是剑的位置与数量**(预兆自带信息量)。
## 用户 2026-09-08:「剑飞的时候是竖着的？」「怎么转，你是瞬间吗」⇒ 飞的时候剑尖朝飞行方向, 转锋要有过程。
## 用户 11-28:「这个装备特效比较生硬…需要重做。强度挺适合的，不需要动」⇒ 11-29 画面整层换成 SwordStormVfx
##   (docs/studies/20261129-千刃风暴-分层设计表.md), 判定一行没动(verify_rules_fingerprint 守结果)。
##   文案「召出一排剑穿过全体敌人，对每名敌人造成…」= 规格 ⇒ 每个挨打的人在结算那一步身上要有斩光, 且剑排正从他身上过。
##
## 判据(全部跑真入口 `_eq_sword_storm`, 每帧恰一步 sim):
##   ① 召唤缝**先于**剑出现, 两者都是 7(= SWORD_RANK_N)
##   ② 每把剑出生的支点与某道召唤缝重合(< 0.06 米)
##   ③ 剑是长出来的: 第一帧看得见时只露最上一截(≤ 20%); 长的过程里【下沿钉在支点】(offset.y×2 == 露出行数); 剑任何时刻不钻地
##   ④ 预兆不比正主大: 召唤缝长 ≤ 剑长 × 1.2(0.075 那版灰缝把剑盖住的教训), 也不小于一半
##   ⑤ 有开就有合: 召唤缝最后全部收掉
##   ⑥ 转锋不是一帧跳过去: 剑身和竖直的夹角在 20°~80° 之间被采到至少 2 个不同值(后仰蓄势只有 14°, 不算)
##   ⑦ 飞的时候剑尖朝飞行方向(轴向与 dir 点积 > 0.95)、在空中(中心离地 > 0.3 米)、真的在动(跨度 ≥ 1 米)
##   ⑧ 每名敌人掉血的那一帧: 身边有斩光, 且有一把剑的前后位置正和他重合(< 0.9 米) —— 画面命中 = 结算命中
##   ⑨ 收得干净: 打完 1 秒后场上不剩任何 swordstormfx 贴图的节点
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const EQ := preload("res://scripts/systems/equip/equip_system.gd")
const FX := preload("res://scripts/scenes/battle/sword_storm_vfx.gd")

var _s = null
var _n := 0
var _fail := 0


func _ok(msg: String, cond: bool, extra: String = "") -> void:
	_n += 1
	if cond:
		print("  [OK] %s" % msg)
	else:
		_fail += 1
		print("  [FAIL] %s  %s" % [msg, extra])


func _path(c) -> String:
	if not (c is Sprite3D) or (c as Node).is_queued_for_deletion():
		return ""
	var t: Texture2D = (c as Sprite3D).texture
	return t.resource_path if t != null else ""


func _collect(name: String, main_only: bool = false) -> Array:
	var out: Array = []
	if _s == null or not is_instance_valid(_s) or not is_instance_valid(_s._world):
		return out
	for c in _s._world.get_children():
		if _path(c) == FX.TD + name:
			if main_only and (c as Sprite3D).material_override != null:
				continue
			out.append(c)
	return out


func _count_fx() -> int:
	var k := 0
	if _s == null or not is_instance_valid(_s) or not is_instance_valid(_s._world):
		return 0
	for c in _s._world.get_children():
		if _path(c).begins_with(FX.TD):
			k += 1
	return k


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	var gs = get_node_or_null("/root/GameState")
	if gs != null:
		gs.test_mode = true          # ★绝不写玩家存档
	print("=== 006 千刃风暴: 召唤缝 → 剑长出来 → 转锋 → 剑排穿过每一个敌人 ===")

	# ── ④ 纯几何: 预兆不比正主大 ──
	print("-- 4 召唤缝不比剑大(纯几何) --")
	var slot_tex: Texture2D = load(FX.TD + "slot.png")
	var sword_tex: Texture2D = load(FX.TD + "sword.png")
	_ok("★分母: 两张素材都在盘上", slot_tex != null and sword_tex != null)
	if slot_tex == null or sword_tex == null:
		_done()
		return
	var slot_len: float = float(slot_tex.get_width()) * (0.42 / float(slot_tex.get_height()))
	_ok("缝长 %.2f 米 <= 剑长 %.2f 米 x 1.2" % [slot_len, FX.SWORD_LEN], slot_len <= FX.SWORD_LEN * 1.2)
	_ok("缝长 %.2f 米 >= 剑长 %.2f 米 x 0.5" % [slot_len, FX.SWORD_LEN], slot_len >= FX.SWORD_LEN * 0.5)
	_ok("剑贴图高 = SWORD_PX(%d)" % int(FX.SWORD_PX), sword_tex.get_height() == int(FX.SWORD_PX))

	# ── 建场 ──
	_s = RB.new()
	add_child(_s)
	_s._deterministic = true   # 每帧恰一步 sim(判据量的是演出节拍, 不许跟机器快慢挂钩)
	for _i in range(30):
		await get_tree().process_frame
	var c2: Vector2 = _s.ARENA.position + _s.ARENA.size * 0.5
	var owner_u: Dictionary = _s._spawn._make_unit("basic", "left", c2 + Vector2(-300, 0))
	owner_u["no_basic"] = true
	owner_u["no_move"] = true
	_s._units.append(owner_u)
	var foes: Array = []
	for d in [Vector2(150, 0), Vector2(260, -180), Vector2(380, 170)]:
		var foe: Dictionary = _s._spawn._make_unit("basic", "right", c2 + d)
		foe["maxHp"] = 1.0e8
		foe["hp"] = 1.0e8
		foe["no_basic"] = true
		foe["no_move"] = true
		_s._units.append(foe)
		foes.append(foe)
	var dir := Vector2.RIGHT
	var d3 := Vector3(1, 0, 0)

	_s._equip_sys._eq_sword_storm(owner_u, 1)   # ★真入口, 不 await(它自己是协程)

	var first_slot := -1
	var first_sword := -1
	var max_slot := 0
	var max_sword := 0
	var slot_gone := -1
	var born_pos: Array = []
	var born_rows: Array = []
	var slot_pos: Array = []
	var pin_bad := 0
	var pin_n := 0
	var dig := 0
	var mid_angles := {}
	var fly_bad := 0
	var fly_n := 0
	var fly_lo := 999.0
	var fly_x0 := 1.0e9
	var fly_x1 := -1.0e9
	var hp_prev: Array = []
	for fo in foes:
		hp_prev.append(float(fo["hp"]))
	var hit_ok := 0
	var hit_seen := 0
	var hit_done: Array = [false, false, false]
	var hit_note := ""
	var peak_fx := 0
	var done_f := -1
	var f := 0
	var t0: int = Time.get_ticks_msec()
	while f < 2000 and Time.get_ticks_msec() - t0 < 60000:
		await get_tree().process_frame
		f += 1
		var sl: Array = _collect("slot.png")
		var sw: Array = _collect("sword.png", true)
		peak_fx = maxi(peak_fx, _count_fx())
		if sl.size() > 0 and first_slot < 0:
			first_slot = f
		if sw.size() > 0 and first_sword < 0:
			first_sword = f
			for q in sl:
				slot_pos.append((q as Node3D).global_position)
		max_slot = maxi(max_slot, sl.size())
		max_sword = maxi(max_sword, sw.size())
		if first_sword > 0 and sl.size() == 0 and slot_gone < 0:
			slot_gone = f
		for x in sw:
			var sp: Sprite3D = x
			var ax: Vector3 = sp.global_transform.basis.y.normalized()
			if sp.region_enabled and sp.region_rect.size.y < FX.SWORD_PX - 0.5:
				pin_n += 1
				if absf(sp.offset.y * 2.0 - sp.region_rect.size.y) > 0.01:
					pin_bad += 1
				if sp.modulate.a > 0.5 and born_rows.size() < 7 and sp.region_rect.size.y <= FX.SWORD_PX * 0.2:
					var dup := false
					for bp in born_pos:
						if (bp as Vector3).distance_to(sp.global_position) < 0.01:
							dup = true
					if not dup:
						born_pos.append(sp.global_position)
						born_rows.append(sp.region_rect.size.y)
			## 剑最低点(柄头支点 / 剑尖)都不许钻地
			var tipp: Vector3 = sp.global_position + ax * FX.SWORD_LEN
			if sp.modulate.a > 0.05 and (sp.global_position.y < -0.01 or tipp.y < -0.01):
				dig += 1
			var ang: float = rad_to_deg(acos(clampf(ax.dot(Vector3.UP), -1.0, 1.0)))
			if ang > 20.0 and ang < 80.0:
				mid_angles[int(round(ang))] = true
			if ang > 85.0:
				fly_n += 1
				if ax.dot(d3) < 0.95:
					fly_bad += 1
				var cy: float = (sp.global_position + ax * FX.SWORD_LEN * 0.5).y
				fly_lo = minf(fly_lo, cy)
				fly_x0 = minf(fly_x0, sp.global_position.x)
				fly_x1 = maxf(fly_x1, sp.global_position.x)
		## ⑧ 掉血那一帧
		for i in range(foes.size()):
			var fo: Dictionary = foes[i]
			var hp: float = float(fo["hp"])
			if hp < float(hp_prev[i]) - 0.5 and not bool(hit_done[i]):   # 只看每人第一次掉血(= 剑排越过他那一步)
				hit_done[i] = true
				hit_seen += 1
				var body: Vector3 = _s._world_pos(fo["pos"], 0.0)
				var near_slash := false
				for x2 in _collect("slash.png"):
					var p: Vector3 = (x2 as Node3D).global_position
					if Vector2(p.x - body.x, p.z - body.z).length() < 0.6:
						near_slash = true
				var best := 1.0e9
				for x3 in sw:
					var sp3: Sprite3D = x3
					var cen: Vector3 = sp3.global_position + sp3.global_transform.basis.y.normalized() * FX.SWORD_LEN * 0.5
					best = minf(best, absf((cen - body).dot(d3)))
				if near_slash and best < 0.9:
					hit_ok += 1
				hit_note += " 敌%d(斩光 %s, 最近剑前后差 %.2f 米)" % [i, str(near_slash), best]
			hp_prev[i] = hp
		if hit_seen >= foes.size() and done_f < 0:
			done_f = f
		if done_f > 0 and f > done_f + 150:
			break

	_ok("★分母: 召唤缝真的建出来了(最多同时 %d 道)" % max_slot, max_slot == EQ.SWORD_RANK_N)
	_ok("★分母: 剑真的建出来了(最多同时 %d 把)" % max_sword, max_sword == EQ.SWORD_RANK_N)
	_ok("1 召唤缝(第 %d 帧)早于剑(第 %d 帧)" % [first_slot, first_sword], first_slot > 0 and first_sword > first_slot)
	var matched := 0
	var worst := 0.0
	for bp2 in born_pos:
		var best2 := 1.0e9
		for q2 in slot_pos:
			best2 = minf(best2, Vector2((bp2 as Vector3).x - (q2 as Vector3).x, (bp2 as Vector3).z - (q2 as Vector3).z).length())
		worst = maxf(worst, best2)
		if best2 < 0.06:
			matched += 1
	_ok("2 七把剑全部长在召唤缝上(最远偏 %.3f 米)" % worst, matched == EQ.SWORD_RANK_N and born_pos.size() == EQ.SWORD_RANK_N,
		"配上 %d/%d" % [matched, born_pos.size()])
	var born_max := 0.0
	for r in born_rows:
		born_max = maxf(born_max, float(r))
	_ok("3 剑出生(第一帧看得见时)只露最上 %.0f 行(<= 全长 20%% = %.0f 行)" % [born_max, FX.SWORD_PX * 0.2], born_rows.size() == EQ.SWORD_RANK_N and born_max <= FX.SWORD_PX * 0.2)
	_ok("3 长出来的过程里下沿钉在支点(采 %d 次, 坏 %d 次)" % [pin_n, pin_bad], pin_n > 20 and pin_bad == 0)
	_ok("3 剑不钻地(钻地 %d 次)" % dig, dig == 0)
	_ok("5 召唤缝在第 %d 帧全部收掉" % slot_gone, slot_gone > 0)
	_ok("6 转锋有过程: 20°~80° 之间采到 %d 个不同角度 %s" % [mid_angles.size(), str(mid_angles.keys())], mid_angles.size() >= 2)
	_ok("★分母: 采到飞行中的剑 %d 次, 跨度 %.2f 米" % [fly_n, fly_x1 - fly_x0], fly_n > 50 and fly_x1 - fly_x0 >= 1.0)
	_ok("7 飞的时候剑尖朝飞行方向(不合 %d 次)" % fly_bad, fly_bad == 0)
	_ok("7 剑在空中飞(中心最低 %.2f 米 > 0.3)" % fly_lo, fly_lo > 0.3)
	_ok("★分母: %d 名敌人都挨了(掉血 %d 次)" % [foes.size(), hit_seen], hit_seen == foes.size())
	_ok("8 每名敌人掉血那一帧身上有斩光、且有剑正从他身上过(%d/%d)%s" % [hit_ok, foes.size(), hit_note], hit_ok == foes.size())
	## ⑨ 再推 1 秒: 全部收掉
	for _j in range(60):
		await get_tree().process_frame
	var left: int = _count_fx()
	_ok("★分母: 演出最多同时 %d 个节点" % peak_fx, peak_fx >= 30)
	_ok("9 打完 1 秒后不剩节点(剩 %d)" % left, left == 0)
	_done()


func _done() -> void:
	if _s != null and is_instance_valid(_s):
		_s._units.clear()
		_s.set_process(false)
		await get_tree().process_frame
		_s.queue_free()
	print("")
	print("  (共 %d 条断言)" % _n)
	print("ALL PASS — 006 因果链: 召唤缝 → 剑长出来 → 转锋 → 剑排穿过每一个敌人" if _fail == 0 else "FAIL x%d" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)
