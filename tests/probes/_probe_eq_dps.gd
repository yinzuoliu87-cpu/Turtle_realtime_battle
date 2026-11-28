extends Node
## 探针: 1 费输出件实测(11-28 装备逐件审 #28 用户「肯定去实测看看嘛」)。
## 假人 15 护甲 / 15 魔抗、血量极厚、不动不打; 携带者 = 近战小将(不动, 只普攻), 龟能锁住不放技能。
## 每件 × ★1/★2/★3 × 场景(1 个假人 / 3 个假人挤在一起), 跑 20 秒真 sim(每帧恰一步),
## 量这件装备自己记的伤害(_st_eq: 物理 + 魔法 + 真实; 流血 / 灼烧的跳伤也记在装备上)。
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const DT := 1.0 / 30.0
const SEC := 20.0
const ITEMS := ["p2eq_048", "p2eq_109", "p2eq_097", "p2eq_108", "p2eq_073"]


func _ready() -> void:
	await get_tree().process_frame
	for eid in ITEMS:
		for n_dummy in [1, 3]:
			for star in [1, 2, 3]:
				var s = RB.new()
				add_child(s)
				for _j in range(3):
					await get_tree().process_frame
				s._deterministic = true
				s.set_process(false)
				s._battle_rng.seed = 20261128
				s._dl_sys._dl_clear_units()
				var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
				var u: Dictionary = s._spawn._make_unit("basic", "left", c + Vector2(-40, 0))
				u["maxHp"] = 1.0e7; u["hp"] = 1.0e7; u["no_move"] = true
				s._units.clear()
				s._units.append(u)
				var ds: Array = []
				var spots := [Vector2(40, 0), Vector2(70, -30), Vector2(70, 30)]
				for i in range(n_dummy):
					var d: Dictionary = s._spawn._make_unit("basic", "right", c + spots[i])
					d["maxHp"] = 1.0e7; d["hp"] = 1.0e7; d["no_move"] = true; d["no_basic"] = true
					s._units.append(d)
					ds.append(d)
				s._edit_mode = false
				s._over = false
				u["equips"] = [{"id": eid, "star": star}]
				u["eq_state"] = {eid: {}}
				s._equip_sys._stats._eq_apply_all_stats()
				u["energy_lock_until"] = 1.0e9
				for d in ds:
					d["base_def"] = 15.0; d["def"] = 15.0; d["base_mr"] = 15.0; d["mr"] = 15.0
					d["energy_lock_until"] = 1.0e9
				for k in range(int(SEC / DT)):
					s._sim_step(DT, false, false)
				var st: Dictionary = ((u.get("_st_eq", {}) as Dictionary).get(eid, {}) as Dictionary)
				var dmg: float = float(st.get("phy", 0.0)) + float(st.get("mag", 0.0)) + float(st.get("tru", 0.0))
				var per: Array = []
				for d in ds:
					per.append(int(round(1.0e7 - float(d["hp"]))))
				print("DPS %s star=%d dummies=%d atk=%d item_dmg=%d dummy_hp_lost=%s" % [eid, star, n_dummy, int(u.get("atk", 0)), int(round(dmg)), str(per)])
				s.queue_free()
				await get_tree().process_frame
	get_tree().quit()
