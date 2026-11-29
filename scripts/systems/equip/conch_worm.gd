extends RefCounted
## conch_worm.gd —— 033 魔法海螺召出的【海螺虫】主动技能(11-29 用户设计)
## 用户 11-29:「要给它加一个主动技能…龟能是八十龟能，满龟能的时候，海螺虫强化自己的下次普通攻击，从而额外造成百分之五十攻击力的魔法伤害」。
## 规矩:
##   · 龟能按召唤物共用规矩充(scripts/gamedata/summon_energy.gd, 与龟同口径; 不许另加「攻击 +X」)
##   · 满 EquipSystem.WORM_EN_MAX ⇒ 清零并挂上「下一次攻击强化」; 强化期间不再充(只存一发)
##   · 下一次普攻命中时(普攻钩 on_any_basic, 命中帧)额外造成 EquipSystem.WORM_EMP_COEF × 攻击力 魔法伤害, 然后取消强化
##   · 海螺虫诞生时已经由 tally.tag 记到 p2eq_033 名下 ⇒ 这份伤害自动算进 033 的统计
## 引用: equip_system._conch_worm(构造注入 battle)
const SummonEnergy := preload("res://scripts/gamedata/summon_energy.gd")
## 数值在 EquipSystem.WORM_EN_MAX / EquipSystem.WORM_EMP_COEF(文案 {C:} 按类名取值)
const COL_MAG := Color(0.45, 0.65, 1.0)

var battle
var _worms: Array = []    # 单位字典数组(不当键, CLAUDE.md §4.2)
var stat := {"cast": 0, "emp_hit": 0}


func _init(b) -> void:
	battle = b


func add(w: Dictionary) -> void:
	w["maxEnergy"] = EquipSystem.WORM_EN_MAX   # 头顶龟能条
	w["energy"] = 0.0
	w["_worm_emp"] = false
	_worms.append(w)


func tick(delta: float) -> void:
	var keep: Array = []
	for w in _worms:
		## 换路时单位整批重建, 旧字典可能还标着 alive ⇒ 不在场上的一律丢掉
		if not (w is Dictionary) or not (w as Dictionary).get("alive", false) or not battle._arr_has_unit(battle._units, w):
			continue
		keep.append(w)
		if bool(w.get("_worm_emp", false)):
			continue
		w["energy"] = minf(EquipSystem.WORM_EN_MAX, float(w.get("energy", 0.0)) + SummonEnergy.gain(w, float(battle._t), delta))
		if float(w["energy"]) >= EquipSystem.WORM_EN_MAX:
			w["energy"] = 0.0
			w["_worm_emp"] = true
			stat["cast"] += 1
			if battle.get("_magic_syn") != null:
				battle._magic_syn.on_cast(w, EquipSystem.WORM_EN_MAX)   # 魔法书【飞弹】: 召唤物放技能也算(同 107 武士刀小将)
			battle._skill_ring(w["pos"], Color(0.55, 0.75, 1.0, 0.7), 46.0)
	_worms = keep


## 普攻钩(命中帧): 强化中 ⇒ 额外魔法伤害
func on_any_basic(u: Dictionary, tgt) -> void:
	if not bool(u.get("_worm_emp", false)) or not (tgt is Dictionary) or not (tgt as Dictionary).get("alive", false):
		return
	u["_worm_emp"] = false
	stat["emp_hit"] += 1
	var dm: int = battle._resolve_dmg(u, EquipSystem.WORM_EMP_COEF * float(u.get("atk", 0.0)), tgt, true)
	battle._damage._apply_damage_from(u, tgt, dm, COL_MAG, 0.0, false, true)
	battle._skill_ring(tgt["pos"], Color(0.55, 0.75, 1.0, 0.8), 34.0)


func clear_all() -> void:
	_worms.clear()
