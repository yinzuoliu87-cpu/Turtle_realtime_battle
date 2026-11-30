extends Node
## 探针(2026-11-30): 136 千面「有概率拉不进人」(用户 11-30)。
## 借 verify_rules_fingerprint 的五局阵容(28 龟全上), 把千面塞进去(两边都挂), 走裁判真入口跑多个种子;
## 每个 sim 步盯 OtherworldSystem 的携带者 / 抓取队列, 每一次「到点」都记结局:
##   pulled          抓取 0.6 秒后真的进了里世界(之后多久关、为什么关)
##   no_victim       到点了挑不到人
##   died_in_grab    抓的 0.6 秒里携带者或被抓的人死了
##   carrier_dead    第 8 秒时携带者已经死了(这一路不会再抓)
## 跑法: <godot> --headless --audio-driver Dummy --path . res://tests/probes/_probe_ow_pull.tscn --quit-after 400000

const FP := preload("res://tests/verify_rules_fingerprint.gd")
const SEEDS := [11, 22, 33, 44]

var _rows: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	OS.set_environment("TURTLE_SUPABASE", " ")
	OS.set_environment("TURTLE_BACKEND", " ")
	await get_tree().process_frame
	var gs = get_node_or_null("/root/GameState")
	gs.test_mode = true
	gs.tutorial_active = false
	var fp = FP.new()
	var cases: Array = FP.CASES
	var n_case := int(OS.get_environment("OW_CASES")) if OS.get_environment("OW_CASES") != "" else cases.size()
	var tot := {}
	var only := int(OS.get_environment("OW_ONLY")) if OS.get_environment("OW_ONLY") != "" else -1
	var seeds: Array = SEEDS if OS.get_environment("OW_SEED") == "" else [int(OS.get_environment("OW_SEED"))]
	for ci in range(mini(n_case, cases.size())):
		if only >= 0 and ci != only:
			continue
		for sd in seeds:
			var c: Dictionary = (cases[ci] as Dictionary).duplicate(true)
			c["seed"] = int(c["seed"]) + int(sd)
			## 两边各挑两个单位, 第一件换成千面(3★ / 2★ 各一)
			var single := OS.get_environment("OW_SINGLE") != ""
			for side in (["a"] if single else ["a", "b"]):
				var eqs: Array = c[side]["eq"]
				for ui in ([0] if single else [0, 3]):
					var lst: Array = eqs[ui]
					lst[0 if ui == 0 else 1] = "p2eq_136"
			var log := {"events": [], "seen_grab": [], "carriers_seen": {}, "lane": ""}
			var res: Dictionary = await RefereeRunner.run(self, fp._job(c), func(bt) -> void:
				bt.sim_stepped.connect(func() -> void: _on_step(bt, log)))
			for e in log["events"]:
				var k := str(e["kind"])
				tot[k] = int(tot.get(k, 0)) + 1
				print("  [OW] 局%d 种子%d %s" % [ci, int(c["seed"]), str(e)])
			print("[局] %d seed %d ok=%s 各路 %s" % [ci, int(c["seed"]), str(res.get("ok")), str(res.get("lane_results", {}))])
	print("[OW 汇总] ", tot)
	fp.free()
	print("ALL PASS")
	get_tree().quit(0)


func _nm(u) -> String:
	if not (u is Dictionary):
		return "?"
	return "%s/%s%s" % [str(u.get("id", "?")), str(u.get("side", "?")), "(召)" if bool(u.get("is_summon", false)) else ""]


func _on_step(bt, log: Dictionary) -> void:
	var ms = bt._equip_sys._mask_sys
	if ms == null:
		return
	var ow = ms.ow
	var t := float(bt._t)
	var el: float = t - float(bt._sd_t0)
	## 换路: 携带者表会被 clear_all 重建
	var lane_key := str(bt.get("_dl_phase")) + "@" + str(snappedf(float(bt._sd_t0), 0.01))
	if lane_key != str(log["lane"]):
		log["lane"] = lane_key
		log["carriers_seen"] = {}
		log["seen_grab"] = []
	## 到点但没进抓取队列的携带者
	for i in range(ow._carriers.size()):
		var c: Dictionary = ow._carriers[i]
		if bool(c["used"]) and not (log["carriers_seen"] as Dictionary).has(i):
			log["carriers_seen"][i] = true
			var found := false
			for g in ow._grabs:
				if is_same(g["thief"], c["u"]):
					found = true
			if not found:
				## 同一步里已经结算掉(抓取 0.6 秒不可能同步结算) ⇒ 挑不到人
				log["events"].append({"kind": "no_victim", "lane": lane_key, "el": snappedf(el, 0.01), "thief": _nm(c["u"]),
					"thief_side": str(bt._tamed_side(c["u"])), "thief_ow": (c["u"] as Dictionary).get("_ow", false)})
				for o in bt._units:
					if o is Dictionary:
						print("    unit %s alive=%s tamed_side=%s side=%s _ow=%s hij=%s egg=%s untouch=%s fence=%s summon=%s" % [_nm(o), str(o.get("alive")),
							str(bt._tamed_side(o)), str(o.get("side")), str(o.get("_ow", false)), str(o.get("hijacked", false)),
							str(o.get("_isEgg", false)), str(bt._is_untouchable(o)), str(o.get("_egg_fence", false)), str(o.get("is_summon", false))])
		elif not bool(c["used"]) and el >= 8.2 and not (log["carriers_seen"] as Dictionary).has(i) and not (c["u"] as Dictionary).get("alive", false):
			log["carriers_seen"][i] = true
			log["events"].append({"kind": "carrier_dead", "lane": lane_key, "el": snappedf(el, 0.01), "thief": _nm(c["u"])})
	## 里世界关了: 开了多久、为什么关
	if int(ow.stat["close"]) != int(log.get("closes", 0)):
		log["closes"] = int(ow.stat["close"])
		log["events"].append({"kind": "close", "lane": lane_key, "el": snappedf(el, 0.01),
			"open_sec": snappedf(t - float(ow.t0), 0.01), "reason": ow.last_close_reason})
	## 抓取队列: 新出现的记下来; 消失的判结局
	var seen: Array = log["seen_grab"]
	for g in ow._grabs:
		var have := false
		for s in seen:
			if is_same(s["g"], g):
				have = true
		if not have:
			seen.append({"g": g, "done": false})
	for s in seen:
		if bool(s["done"]):
			continue
		var g: Dictionary = s["g"]
		var still := false
		for g2 in ow._grabs:
			if is_same(g2, g):
				still = true
		if still:
			continue
		s["done"] = true
		var th: Dictionary = g["thief"]
		var vi: Dictionary = g["victim"]
		var inside := false
		for m in ow.members:
			if is_same(m, vi):
				inside = true
		var ev := {"el": snappedf(el, 0.01), "lane": lane_key, "thief": _nm(th), "victim": _nm(vi),
			"th_alive": th.get("alive", false), "vi_alive": vi.get("alive", false),
			"active": ow.active, "inside_now": inside, "vi_ow": vi.get("_ow", false),
			"close_reason": ow.last_close_reason, "opens": ow.stat["open"], "closes": ow.stat["close"]}
		if not th.get("alive", false) or not vi.get("alive", false):
			ev["kind"] = "died_in_grab"
		elif inside:
			ev["kind"] = "pulled"
		else:
			ev["kind"] = "pulled_then_closed_same_step"
		log["events"].append(ev)
