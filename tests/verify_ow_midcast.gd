extends Node
## verify_ow_midcast.gd — 136 千面「技能放到一半被拽」两个世界互不影响(2026-11-30)
##
## 用户 11-30:「你自己想想，如果你拉进去之前呢，你是一个精英小将，或者是你是近战小将，放那个技能，那这个时候你被拉进去是什么情况呢？」
## 探针 tests/probes/_probe_ow_midcast(87 个技能 × 拽施法者 / 拽目标 × 放出后 0.2 / 0.7 秒拽, 348 次)修之前量到:
##   约 35 个技能跨世界掉血 / 被晕 / 被推, 人站到另一块地上, 人体浪板 / 熔岩龟悬在半空 _slam 不解。
## 修法三层(OtherworldSystem.block / snap_worlds + 技能自己收招), 这里挑 8 个代表技能各跑 2 种拽法 × 2 个时刻:
##   人体浪板(抓 + 拉 + 悬空) / 过肩摔(抱起拖人 + 晕) / 精英铁锤(砸地击飞) / 无头触手(不分敌我的晕) /
##   熔岩地震(地面区域) / 猎人射击(弹道) / 钻石冲撞(冲刺) / 忍者背刺(瞬移)
## 判据(逐帧): 错世界(位置不在自己那块地) / 跨伤 / 跨控 / 跨移(拽之前就在动的不算) / 卡住(悬空或 _slam 没解) 一律 0;
##   分母: 32 次都真拽了; 落地闸至少挡下过一次、归位至少发生过一次(否则闸是空的)。
## 台子同 verify_skills_not_dead: 确定性模式每帧恰一步 sim; 陪衬单位每帧龟能清零, 只让施法者出手。

const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const SKILLS := ["minionBodysurf", "basicSlam", "eliteHammer", "headlessTendrils", "lavaQuake", "hunterShot", "diamondSmash", "ninjaBackstab"]
const OFFS := [12, 42]
const WIN := 240
const MINION_SK := {"eliteHammer": {"minion": true, "elite": true, "level": 6},
	"minionBodysurf": {"minion": true, "role": "front", "level": 6}}
var _s = null
var _n := 0
var _fail := 0


func _ok(t: String, c: bool, ex: String = "") -> void:
	_n += 1
	if not c:
		_fail += 1
	print("  [%s] %s  %s" % ["PASS" if c else "FAIL", t, ex])


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	get_node_or_null("/root/GameState").test_mode = true
	_s = RB.new()
	add_child(_s)
	_s._deterministic = true
	for _i in range(30):
		await get_tree().process_frame
	_s._sd_stacks = 0
	var owner_of := {}
	for p in DataRegistry.all_pets:
		for sk in (p.get("skillPool", []) if p is Dictionary else []):
			owner_of[str((sk as Dictionary).get("type", ""))] = str(p.get("id", ""))
	for k in MINION_SK:
		owner_of[k] = "__minion__"
	var runs := 0
	var pulled := 0
	var blocks := 0
	var snaps := 0
	for st in SKILLS:
		_ok("分母 · %s 有主人(%s)" % [st, str(owner_of.get(st, "?"))], owner_of.has(st))
		for mode in ["caster", "target"]:
			for off in OFFS:
				var r: Dictionary = await _run(str(st), str(owner_of.get(st, "basic")), mode, int(off))
				runs += 1
				pulled += 1 if bool(r["pulled"]) else 0
				blocks += int(r["blocks"])
				snaps += int(r["snaps"])
				_ok("%s · 拽%s · 放出 %d 帧后拽 ⇒ 两个世界互不影响" % [st, "施法者" if mode == "caster" else "目标", off],
					(r["issues"] as Array).is_empty(), " | ".join(PackedStringArray(r["issues"])))
	_ok("分母 · %d 次全都真拽进去了(%d 次)" % [runs, pulled], pulled == runs and runs == SKILLS.size() * 2 * OFFS.size())
	_ok("落地闸真的挡下过东西(%d 次) · 归位真的发生过(%d 次) —— 0 就是闸没接上, 上面的全绿不算数" % [blocks, snaps], blocks > 0 and snaps > 0)
	_s.queue_free()
	print("分母: %d 条断言" % _n)
	print("ALL PASS — 千面技能放到一半被拽 (%d 条)" % _n if _fail == 0 else "FAIL x%d" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)


func _mk(pid: String, side: String, pos: Vector2, spec: Dictionary = {}) -> Dictionary:
	var u: Dictionary = _s._spawn._make_unit(pid, side, pos, spec)
	u["maxHp"] = 1.0e6
	u["hp"] = 1.0e6
	u["shield"] = 0.0
	u["no_basic"] = true
	u["no_move"] = true
	return u


func _run(st: String, pid: String, mode: String, off: int) -> Dictionary:
	var ow = _s._equip_sys._mask_sys.ow
	if ow.active:
		ow.close("test")
	ow.clear_all()
	for k in ow.stat.keys():
		ow.stat[k] = 0
	## 上一场的人一律判死 + 清弹道: 否则上一场留下的岩浆池 / 炮台(来源是上一场的单位, 不在场上也没被拽)接着打这一场的人, 记成「跨伤」(11-30 探针自己踩过)
	for o in _s._units:
		o["alive"] = false
	for pr in _s._projectiles:
		if is_instance_valid(pr.get("node")):
			(pr["node"] as Node).queue_free()
	_s._projectiles.clear()
	_s._pending_shots.clear()
	_s._units.clear()
	var c: Vector2 = _s.ARENA.position + _s.ARENA.size * 0.5
	var u: Dictionary = _mk(pid, "left", c + Vector2(-160.0, 0.0), MINION_SK.get(st, {}))
	var a: Dictionary = _mk("basic", "left", c + Vector2(-260.0, 160.0))
	var foes: Array = []
	for k in range(3):
		var e: Dictionary = _mk("basic", "right", c + Vector2(-40.0 + 80.0 * k, -40.0 + 40.0 * k))
		foes.append(e)
		_s._units.append(e)
	_s._units.append(u)
	_s._units.append(a)
	u["energy"] = 999.0
	var props: Array = [a] + foes
	_s._do_skill(u, foes[0], st)
	for _f in range(off - 1):
		await get_tree().process_frame
		for x in props:
			x["energy"] = 0.0
	var pre_pos := {}
	for e in foes:
		pre_pos[foes.find(e)] = Vector2(e["pos"])
	await get_tree().process_frame
	## 拽: 与 OtherworldSystem.tick 进人那一步同样的动作
	var pull: Array = [u, foes[2]] if mode == "caster" else [foes[0], a]
	ow.active = true
	ow.t0 = float(_s._t)
	ArenaShape.ow_rect = OtherworldSystem.ow_rect_of(_s.ARENA)
	ow._snap_live = true
	for p in pull:
		ow._enter(p)
	ow._drop_cross_targets()
	var pulled_ok: bool = bool(u.get("_ow", false)) if mode == "caster" else bool(foes[0].get("_ow", false))
	var other: Array = [foes[0], foes[1]] if mode == "caster" else [foes[0]]
	var hp0 := {}
	var st0 := {}
	var pos0 := {}
	var moving := {}
	for i in range(other.size()):
		hp0[i] = float(other[i]["hp"])
		st0[i] = float(other[i].get("stun_until", 0.0))
		pos0[i] = Vector2(other[i]["pos"])
		moving[i] = Vector2(other[i]["pos"]).distance_to(pre_pos[foes.find(other[i])]) > 0.5 or float(other[i].get("height", 0.0)) > 0.01 or bool(other[i].get("airborne", false))   # 拽那一帧刚挨的击退: 只写了速度, 位置下一帧才动
	var issues: Array = []
	var seen := {}
	var all_u: Array = [u, a] + foes
	for _f in range(WIN):
		await get_tree().process_frame
		for x in props:
			x["energy"] = 0.0
		if not ow.active:
			break   # 同一个世界里把人打死 ⇒ 按规则关了; 之后两边又是一个世界, 不再量
		for o in all_u:
			if not o.get("alive", false):
				continue
			var rect: Rect2 = ArenaShape.ow_rect if bool(o.get("_ow", false)) else _s.ARENA
			var key := "w%d" % all_u.find(o)
			if not rect.grow(80.0).has_point(Vector2(o["pos"])) and not seen.has(key):
				seen[key] = true
				issues.append("错世界 #%d 第 %d 帧在 %s" % [all_u.find(o), _f, str(Vector2(o["pos"]).round())])
		for i in range(other.size()):
			var o: Dictionary = other[i]
			if hp0[i] - float(o["hp"]) > 0.5 and not seen.has("d%d" % i):
				seen["d%d" % i] = true
				issues.append("跨伤 敌%d 掉 %.0f" % [foes.find(o), hp0[i] - float(o["hp"])])
			if float(o.get("stun_until", 0.0)) > float(st0[i]) + 1e-3 and not seen.has("s%d" % i):
				seen["s%d" % i] = true
				issues.append("跨控 敌%d" % foes.find(o))
			if not bool(moving[i]) and Vector2(o["pos"]).distance_to(pos0[i]) > 5.0 and not seen.has("m%d" % i):
				seen["m%d" % i] = true
				issues.append("跨移 敌%d %.0f" % [foes.find(o), Vector2(o["pos"]).distance_to(pos0[i])])
	if ow.active:
		if float(u.get("height", 0.0)) > 0.05:
			issues.append("卡住 施法者悬空 %.2f" % float(u["height"]))
		if bool(u.get("_slam", false)):
			issues.append("卡住 _slam 没解")
	var blk := 0
	for k in ow.stat:
		if str(k).begins_with("block_"):
			blk += int(ow.stat[k])
	return {"issues": issues, "pulled": pulled_ok, "blocks": blk, "snaps": int(ow.stat.get("snap", 0))}
