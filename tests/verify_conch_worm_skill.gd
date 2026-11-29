extends Node
## verify_conch_worm_skill.gd —— 033 魔法海螺【海螺虫】主动技能 + 面板显示装备(11-29 用户设计)
## 用户 11-29:「龟能是八十龟能，满龟能的时候，海螺虫强化自己的下次普通攻击…额外造成百分之五十攻击力的魔法伤害」
##   「你点它的面板的时候…右边是正常显示它带的装备」
## 判据:
##   ① 龟能按召唤物共用规矩充(SummonEnergy): 不到 80 不强化; 到 80 清零并挂上强化
##   ② 强化中不再充龟能(只存一发)
##   ③ 下一次普攻钩: 目标多掉 = 0.5 × 攻击力 走魔抗的魔法伤害(按 _resolve_dmg 同口径算期望), 之后强化取消
##   ④ 不强化时普攻钩不加伤害
##   ⑤ 面板: 带着装备的召唤物(海螺虫)装备格画出来(格数 = 装备数); 没装备的召唤物仍不画
##   ⑥ 图鉴页技能格: 有名字、80 龟能

const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")

var _n := 0
var _fail := 0


func _ok(name: String, cond: bool, detail: String = "") -> void:
	_n += 1
	if not cond:
		_fail += 1
	print("  [%s] %s%s" % ["PASS" if cond else "FAIL", name, ("" if cond or detail == "" else "  " + detail)])


func _ready() -> void:
	print("=== verify_conch_worm_skill ===")
	await get_tree().process_frame
	RB.DEBUG_EDIT = true
	var s = RB.new()
	add_child(s)
	await get_tree().process_frame
	await get_tree().process_frame
	var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
	var owner: Dictionary = s._spawn._make_unit("basic", "left", c, {})
	var foe: Dictionary = s._spawn._make_unit("basic", "right", c + Vector2(60, 0), {})
	s._units.clear()
	s._units.append(owner)
	s._units.append(foe)
	var w = s._spawn._spawn_summon(owner, "worm", 1500.0, 50.0, {"label": "海螺虫"})
	w["equips"] = [{"id": "p2eq_001", "star": 1}, {"id": "p2eq_002", "star": 1}, {"id": "p2eq_003", "star": 1}]
	w["eq_state"] = {}
	var cw = s._equip_sys._conch_worm
	cw.add(w)
	## ① 不到 80 不强化
	w["energy"] = 0.0
	cw.tick(0.075 * 79.0)
	_ok("① 充了 79 点 ⇒ 还没强化(龟能 %.1f)" % float(w["energy"]), not bool(w["_worm_emp"]) and absf(float(w["energy"]) - 79.0) < 0.6)
	cw.tick(0.075 * 2.0)
	_ok("① 再充 ⇒ 到 80 清零并强化", bool(w["_worm_emp"]) and float(w["energy"]) < 0.01, "emp=%s en=%.1f" % [str(w["_worm_emp"]), float(w["energy"])])
	## ② 强化中不再充
	cw.tick(1.0)
	_ok("② 强化中不再充龟能(仍 %.1f)" % float(w["energy"]), float(w["energy"]) < 0.01)
	## ③ 强化的那一下: 多掉 0.5 × 攻击力 的魔法伤害(同口径期望)
	foe["hp"] = 5000.0
	foe["maxHp"] = 5000.0
	foe["shield"] = 0.0
	var want: int = s._resolve_dmg(w, EquipSystem.WORM_EMP_COEF * float(w["atk"]), foe, true, false)
	var h0 := float(foe["hp"])
	cw.on_any_basic(w, foe)
	var got := h0 - float(foe["hp"])
	_ok("③ 强化那一下额外魔法伤害 %.0f(期望约 %d = 50%% × 攻击力 %.0f 过魔抗)" % [got, want, float(w["atk"])], got > 0.0 and absf(got - float(want)) <= maxf(2.0, float(want) * 0.6) and not bool(w["_worm_emp"]))
	## ④ 不强化时不加伤害
	var h1 := float(foe["hp"])
	cw.on_any_basic(w, foe)
	_ok("④ 没强化时普攻钩不加伤害", absf(float(foe["hp"]) - h1) < 0.01)
	## ⑤ 面板装备格
	var vb := VBoxContainer.new()
	add_child(vb)
	s._info_sys._info_equip_slots(vb, w)
	var row = vb.find_child("EquipRow", true, false)
	_ok("⑤ 海螺虫(带 3 件)面板画出装备格", row != null and row.get_child_count() == 3, "格数 %d" % (row.get_child_count() if row != null else -1))
	var vb2 := VBoxContainer.new()
	add_child(vb2)
	var bare = s._spawn._spawn_summon(owner, "bear", 1500.0, 50.0, {"label": "大熊"})
	bare["equips"] = []
	s._info_sys._info_equip_slots(vb2, bare)
	_ok("⑤ 没装备的召唤物仍不画装备格", vb2.find_child("EquipRow", true, false) == null)
	## ⑥ 图鉴页技能格
	var info: Dictionary = load("res://scripts/gamedata/summon_codex.gd").info("worm", 0)
	var sk: Dictionary = info.get("skill", {})
	_ok("⑥ 图鉴技能格: %s · %d 龟能" % [str(sk.get("name", "")), int(sk.get("energy", 0))], str(sk.get("name", "")) != "" and int(sk.get("energy", 0)) == 80)
	print("")
	print("  (共 %d 条断言)" % _n)
	print("ALL PASS — 海螺虫主动技能 / 面板装备" if _fail == 0 else "FAIL x%d" % _fail)
	get_tree().quit(0 if _fail == 0 else 1)
