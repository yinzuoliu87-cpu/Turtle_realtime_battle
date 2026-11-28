extends Node
## 探针(11-28): 006 千刃风暴在干净小场里数满 7 秒后不出手 —— 打出卡在哪一道闸
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
func _ready() -> void:
	await get_tree().process_frame
	var s = RB.new()
	add_child(s)
	for _j in range(6):
		await get_tree().process_frame
	s._deterministic = true
	s.set_process(false)
	s._dl_sys._dl_clear_units()
	var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
	var u: Dictionary = s._spawn._make_unit("basic", "left", c + Vector2(-60, 0))
	u["maxHp"] = 1.0e6; u["hp"] = 5.0e5; u["no_move"] = true
	var e: Dictionary = s._spawn._make_unit("basic", "right", c + Vector2(60, 0))
	e["maxHp"] = 1.0e7; e["hp"] = 1.0e7; e["no_move"] = true
	s._units.clear(); s._units.append(u); s._units.append(e)
	s._edit_mode = false; s._over = false
	u["equips"] = [{"id": "p2eq_006", "star": 1}]
	u["eq_state"] = {"p2eq_006": {}}
	s._equip_sys._stats._eq_apply_all_stats()
	u["range_add"] = float(u.get("range_add", 0.0)) + 400.0
	u["atk"] = 60.0
	for k in range(600):
		s._sim_step(1.0 / 30.0, false, false)
		if k % 15 == 14:
			var eq: Dictionary = u["equips"][0]
			print("t=%.1f storm_t=%s ctl=%s near=%s alive=%s cd=%s ch=%.2f st=%.2f air=%s asm=%s en=%s" % [float(k + 1) / 30.0, str(eq.get("storm_t", "无")), str(s._damage.is_controlled(u)), str(s._targeting._nearest_enemy(u) != null), str(u.get("alive")), str(u.get("_eq_cd", {})), float(u.get("channel_until", 0.0)) - s._t, float(u.get("stun_until", 0.0)) - s._t, str(u.get("airborne", false)), str(u.get("_assembling", false)), str(u.get("energy"))])
	get_tree().quit()
