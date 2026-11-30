extends Node
## 探针(2026-11-30): 136 千面在别人「技能放到一半」时拽人, 会怎样(用户 11-30「如果你是精英小将或者近战小将, 放那个技能,
##   这个时候你被拉进去是什么情况呢？」)。
## 台子照 verify_skills_not_dead: 确定性模式(每帧恰一步 sim), 每个已实现技能由它自己的龟(小将技能由小将)对假人放;
##   放出去 OFFS 帧后拽一次, 两种拽法:
##     caster  施法者 + 一个非目标敌人进里世界, 技能目标留在主世界
##     target  技能目标 + 施法者的一个队友进里世界, 施法者留在主世界
##   拽完看 WIN 帧, 逐帧记:
##     错世界   单位位置不在它所属世界那块地上(主岛 / 里世界那块地)
##     跨伤     另一个世界的敌人掉血
##     跨控     另一个世界的敌人被晕(stun_until 变大)
##     跨移     另一个世界的敌人(不会走路的假人)被挪动
##     卡住     窗口结束时施法者还悬在空中(height>0.05)或 _slam 没解
## 跑法: <godot> --headless --audio-driver Dummy --path . res://tests/probes/_probe_ow_midcast.tscn --quit-after 400000
##   OW_MC_ONLY=<技能 id, 逗号分隔> 只跑这几个

const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const OFFS := [12, 42]
const WIN := 240
const MINION_SK := {"eliteHammer": {"minion": true, "elite": true, "level": 6},
	"minionBodysurf": {"minion": true, "role": "front", "level": 6},
	"minionRocket": {"minion": true, "role": "back", "level": 6}}
var _s = null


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
			var t = str((sk as Dictionary).get("type", ""))
			if t != "" and _s._IMPL_SKILLS.has(t):
				owner_of[t] = str(p.get("id", ""))
	for k in MINION_SK:
		owner_of[k] = "__minion__"
	var keys: Array = owner_of.keys()
	keys.sort()
	var only := OS.get_environment("OW_MC_ONLY")
	if only != "":
		keys = Array(only.split(","))
	print("[MC] 技能 %d 个 · 拽的时刻 %s 帧 · 窗口 %d 帧" % [keys.size(), str(OFFS), WIN])
	var bad := {}
	var nrun := 0
	for st in keys:
		for mode in (["caster", "target"] if OS.get_environment("OW_MC_MODE") == "" else [OS.get_environment("OW_MC_MODE")]):
			for off in OFFS:
				var r: Dictionary = await _run(str(st), str(owner_of.get(st, "basic")), mode, int(off))
				nrun += 1
				if not (r["issues"] as Array).is_empty():
					print("  [MC] %-24s %-6s %-2d帧: %s" % [st, mode, off, " | ".join(PackedStringArray(r["issues"]))])
					for i in r["issues"]:
						var kind := str(i).split(" ")[0]
						if not bad.has(kind):
							bad[kind] = []
						if not (bad[kind] as Array).has(st):
							(bad[kind] as Array).append(st)
	print("[MC 汇总] 跑了 %d 次" % nrun)
	for k in bad:
		print("  %s: %d 个技能 %s" % [k, (bad[k] as Array).size(), str(bad[k])])
	_s.queue_free()
	print("ALL PASS")
	get_tree().quit(0)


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
		ow.close("probe")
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
	if pid == "hiding":
		_s._spawn._spawn_hiding_minion(u)
	var a: Dictionary = _mk("basic", "left", c + Vector2(-260.0, 160.0))
	var foes: Array = []
	for k in range(3):
		var e: Dictionary = _mk("basic", "right", c + Vector2(-40.0 + 80.0 * k, -40.0 + 40.0 * k))
		foes.append(e)
		_s._units.append(e)
	_s._units.append(u)
	_s._units.append(a)
	u["energy"] = 999.0
	_s._do_skill(u, foes[0], st)
	var props: Array = [a] + foes   # 陪衬: 每帧龟能清零, 只让施法者一个人出手(否则留在主世界的队友自己放技能打人, 记成「跨伤」)
	for _f in range(off - 1):
		await get_tree().process_frame
		for x in props:
			x["energy"] = 0.0
	var pre_pos := {}
	for e in foes:
		pre_pos[foes.find(e)] = Vector2(e["pos"])
	await get_tree().process_frame
	## 拽(与 OtherworldSystem.tick 进人那一步同样的几个动作)
	var pulled: Array = [u, foes[2]] if mode == "caster" else [foes[0], a]
	ow.active = true
	ow.t0 = float(_s._t)
	ArenaShape.ow_rect = OtherworldSystem.ow_rect_of(_s.ARENA)
	ow._snap_live = true
	for p in pulled:
		ow._enter(p)
	ow._drop_cross_targets()
	## 另一个世界的敌人(相对施法者)
	var other: Array = [foes[0], foes[1]] if mode == "caster" else [foes[0]]
	var hp0 := {}
	var st0 := {}
	var pos0 := {}
	var moving := {}
	for i in range(other.size()):
		## 拽之前那一帧已经在动(被击飞 / 被拉, 拽之前开始的) ⇒ 之后的位移是那一下的余程, 不算跨世界
		moving[i] = Vector2(other[i]["pos"]).distance_to(pre_pos[foes.find(other[i])]) > 0.5 or float(other[i].get("height", 0.0)) > 0.01 or bool(other[i].get("airborne", false))   # 拽那一帧刚挨的击退: 只写了速度, 位置下一帧才动
		hp0[i] = float(other[i]["hp"])
		st0[i] = float(other[i].get("stun_until", 0.0))
		pos0[i] = Vector2(other[i]["pos"])
	var issues: Array = []
	var seen := {}
	var all_u: Array = [u, a] + foes
	for _f in range(WIN):
		await get_tree().process_frame
		for x in props:
			x["energy"] = 0.0
		for o in all_u:
			if not o.get("alive", false):
				continue
			var rect: Rect2 = ArenaShape.ow_rect if bool(o.get("_ow", false)) else _s.ARENA
			if ow.active and not rect.grow(80.0).has_point(Vector2(o["pos"])) and not seen.has("w" + str(all_u.find(o))):
				seen["w" + str(all_u.find(o))] = true
				issues.append("错世界 %s(%s) 在 %s 帧后跑到 %s" % ["施法者" if is_same(o, u) else ("队友" if is_same(o, a) else "敌%d" % foes.find(o)),
					"里" if bool(o.get("_ow", false)) else "主", _f, str(Vector2(o["pos"]).round())])
		if not ow.active:
			break
	for i in range(other.size()):
		var o: Dictionary = other[i]
		var d: float = hp0[i] - float(o["hp"])
		if d > 0.5:
			issues.append("跨伤 敌%d 掉 %.0f" % [foes.find(o), d])
		if float(o.get("stun_until", 0.0)) > float(st0[i]) + 1e-3:
			issues.append("跨控 敌%d 被晕到 %.2f" % [foes.find(o), float(o["stun_until"]) - float(_s._t)])
		if not bool(moving[i]) and Vector2(o["pos"]).distance_to(pos0[i]) > 5.0:
			issues.append("跨移 敌%d 被挪 %.0f" % [foes.find(o), Vector2(o["pos"]).distance_to(pos0[i])])
	if float(u.get("height", 0.0)) > 0.05:
		issues.append("卡住 施法者悬空 height=%.2f" % float(u["height"]))
	if bool(u.get("_slam", false)):
		issues.append("卡住 施法者 _slam 没解")
	if not ow.active:
		var dead: Array = []
		for o in all_u:
			if not o.get("alive", false):
				dead.append("施法者" if is_same(o, u) else ("队友" if is_same(o, a) else "敌%d" % foes.find(o)))
		issues.append("提前关 %s 死了%s" % [ow.last_close_reason, str(dead)])
	var blk: Array = []
	for k in ow.stat:
		if str(k).begins_with("block_") and int(ow.stat[k]) > 0:
			blk.append("%s=%d" % [str(k).substr(6), int(ow.stat[k])])
	if not blk.is_empty():
		print("    [挡] %s %s %d: %s" % [st, mode, off, ", ".join(PackedStringArray(blk))])
	return {"issues": issues}
