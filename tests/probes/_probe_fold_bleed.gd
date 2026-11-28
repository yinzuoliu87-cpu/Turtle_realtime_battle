extends Node
## 探针: 108 折叠小刀 —— 15 护甲 / 15 魔抗的假人挨一刀, 这一刀的流血一共掉多少血(★1 / ★2 / ★3)。
## 用户 11-28 #27「搞个十五双抗的假人放那儿, 你一刀扎上去, 这个流血能留多少伤害」。
## 走真 sim(_sim_step, 每帧恰一步): 携带者打出第一刀后不再普攻, 只量流血; 每秒记一次假人掉血。
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const DT := 1.0 / 30.0


func _ready() -> void:
	await get_tree().process_frame
	for star in [1, 2, 3]:
		var s = RB.new()
		add_child(s)
		for _j in range(4):
			await get_tree().process_frame
		s._deterministic = true
		s.set_process(false)
		s._battle_rng.seed = 20261128
		s._dl_sys._dl_clear_units()
		var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
		var u: Dictionary = s._spawn._make_unit("basic", "left", c + Vector2(-40, 0))
		u["maxHp"] = 1.0e6; u["hp"] = 1.0e6; u["no_move"] = true
		var d: Dictionary = s._spawn._make_unit("basic", "right", c + Vector2(40, 0))
		d["maxHp"] = 1.0e6; d["hp"] = 1.0e6; d["no_move"] = true; d["no_basic"] = true
		s._units.clear()
		s._units.append(u); s._units.append(d)
		s._edit_mode = false
		s._over = false
		u["equips"] = [{"id": "p2eq_108", "star": star}]
		u["eq_state"] = {"p2eq_108": {}}
		s._equip_sys._stats._eq_apply_all_stats()
		u["energy_lock_until"] = 1.0e9
		## 假人: 15 护甲 / 15 魔抗(在属性重算之后写死)
		d["base_def"] = 15.0; d["def"] = 15.0; d["base_mr"] = 15.0; d["mr"] = 15.0
		var hp_before_stab := 0.0
		var stab_dmg := 0.0
		var stacks0 := 0
		var t_stab := -1.0
		var per_sec: Array = []
		var last := 0.0
		for k in range(int(40.0 / DT)):
			if t_stab < 0.0:
				hp_before_stab = float(d["hp"])
			s._sim_step(DT, false, false)
			var stk: int = int((d.get("dot_stacks", {}) as Dictionary).get("bleed", 0)) if d.get("dot_stacks") is Dictionary else 0
			if t_stab < 0.0 and stk > 0:
				t_stab = float(k + 1) * DT
				stacks0 = stk
				stab_dmg = hp_before_stab - float(d["hp"])
				u["no_basic"] = true   # 只扎这一刀
				last = float(d["hp"])
				continue
			if t_stab >= 0.0 and int(round(float(k + 1) * DT * 30.0)) % 30 == 0:
				per_sec.append(int(round(last - float(d["hp"]))))
				last = float(d["hp"])
		var bleed_total := 0
		for v in per_sec:
			bleed_total += int(v)
		var st: Dictionary = ((u.get("_st_eq", {}) as Dictionary).get("p2eq_108", {}) as Dictionary)
		print("FOLD star=%d stacks=%d stab_hit=%d bleed_total=%d eq_stat_bleed=%d per_sec=%s" % [star, stacks0, int(round(stab_dmg)), bleed_total, int(round(float(st.get("dot_bleed", 0.0)))), str(per_sec)])
		s.queue_free()
		await get_tree().process_frame
	get_tree().quit()
