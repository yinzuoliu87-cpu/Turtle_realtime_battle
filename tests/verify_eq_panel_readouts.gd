extends Node
## verify_eq_panel_readouts.gd — 装备逐件审 10~30 件(11-28)查出的面板读数问题, 一条一条焊住:
##   ① 属性图标: 每件装备每一档的属性名都登记了图标(图鉴 CodexDetail.STAT_ICON_KEY / 局内与商店 InspectCard.EQ_STAT_ICON)
##      由来: 117 学徒笔记「增伤 +3%」两张表都没登记 ⇒ 只有它写字不带图标
##   ② 装备格读数换叫法: 035「深海币 N」(原「层数 N」) · 法器「法力 N%」(原「充能 N%」) · 044 持续回复「回复 N%」且没在回复时不显示 ·
##      073 只留色条不写字 · 其余照旧「充能 N%」
##   ③ 「本局」状态行: 044 低血回复 待命 / 回复中还剩几秒 / 已用 · 073 攻速加成还剩几秒
##   ④ 054 瞄准镜「无视闪避 N 次」走真战斗: 打一个有闪避的敌人, 统计真的记上、面板真的写出来
##   ⑤ 096 小木斧: 装备卡(携带者属性)不把「自身 5% 最大生命值」(斧头自己的)按携带者算; 斧头面板(斧头属性)照算
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const EquipStatsT := preload("res://scripts/gamedata/equip_stats.gd")
const DT := 1.0 / 30.0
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
	_icons()
	var s = RB.new()
	add_child(s)
	for _j in range(6):
		await get_tree().process_frame
	s._deterministic = true
	s.set_process(false)
	_readouts(s)
	_live_lines()
	_axe_self()
	_scope(s)
	print("")
	print("  (共 %d 条断言)" % _n)
	if _fail == 0:
		print("ALL PASS — 装备面板读数")
	else:
		print("FAIL x%d" % _fail)
	get_tree().quit()


func _icons() -> void:
	print("── ① 属性图标 ──")
	var miss_c := {}
	var miss_i := {}
	var labels := 0
	for id in EquipStatsT.STATS:
		for star in [1, 2, 3]:
			for kv in EquipStatsT.stat_lines(str(id), star):
				labels += 1
				var nm := str(kv[0])
				if not CodexDetail.STAT_ICON_KEY.has(nm):
					miss_c[nm] = str(id)
				if not InspectCard.EQ_STAT_ICON.has(nm):
					miss_i[nm] = str(id)
	_ok("★分母: 扫了 %d 条属性行(全部装备 × 3 档)" % labels, labels > 300)
	_ok("★★图鉴属性名都有图标", miss_c.is_empty(), str(miss_c))
	_ok("★★局内 / 商店属性名都有图标", miss_i.is_empty(), str(miss_i))
	for k in CodexDetail.STAT_ICON_KEY:
		var p := "res://assets/sprites/stats/%s-icon.png" % str(CodexDetail.STAT_ICON_KEY[k])
		if not ResourceLoader.exists(p):
			_ok("图标文件存在: " + p, false)


func _unit(eid: String, st: Dictionary) -> Dictionary:
	return {"id": "basic", "side": "left", "maxHp": 8000.0, "hp": 8000.0, "equips": [{"id": eid, "star": 1}], "eq_state": {eid: st}}


func _readouts(s) -> void:
	print("── ② 装备格读数 ──")
	var ip = s._info_sys
	_ok("035 写「深海币 N」", ip._equip_readout_text(_unit("p2eq_035", {"coins_made": 2}), "p2eq_035") == "深海币 2",
		ip._equip_readout_text(_unit("p2eq_035", {"coins_made": 2}), "p2eq_035"))
	_ok("088 法器写「法力 N%」", ip._equip_readout_text(_unit("p2eq_088", {"mana_pct": 30.0}), "p2eq_088") == "法力 30%",
		ip._equip_readout_text(_unit("p2eq_088", {"mana_pct": 30.0}), "p2eq_088"))
	_ok("044 没在回复 ⇒ 不写字", ip._equip_readout_text(_unit("p2eq_044", {"hot_pct": 0.0}), "p2eq_044") == "",
		ip._equip_readout_text(_unit("p2eq_044", {"hot_pct": 0.0}), "p2eq_044"))
	_ok("044 回复中 ⇒「回复 N%」", ip._equip_readout_text(_unit("p2eq_044", {"hot_pct": 50.0}), "p2eq_044") == "回复 50%",
		ip._equip_readout_text(_unit("p2eq_044", {"hot_pct": 50.0}), "p2eq_044"))
	_ok("073 只留色条不写字", ip._equip_readout_text(_unit("p2eq_073", {"vine_buff_pct": 60.0}), "p2eq_073") == "",
		ip._equip_readout_text(_unit("p2eq_073", {"vine_buff_pct": 60.0}), "p2eq_073"))
	_ok("对照: 081 照旧「充能 N%」", ip._equip_readout_text(_unit("p2eq_081", {"chg_pct": 29.0}), "p2eq_081") == "充能 29%",
		ip._equip_readout_text(_unit("p2eq_081", {"chg_pct": 29.0}), "p2eq_081"))
	## 信息面板装备格也画 CHARGE 那条(与头像下装备格同一份数据; 11-28 #16: 073 原来在这里什么都没有)
	for c in [["p2eq_073", "vine_buff_pct", 60.0, "#8ce860"], ["p2eq_081", "chg_pct", 29.0, "#7cf07c"], ["p2eq_088", "mana_pct", 45.0, "#a98bff"]]:
		var vb := VBoxContainer.new()
		add_child(vb)
		ip._info_equip_slots(vb, _unit(str(c[0]), {str(c[1]): float(c[2])}))
		var bar: Node = vb.find_child("CdBar", true, false)
		var fl: ColorRect = (bar as Control).get_child(0) as ColorRect if bar != null else null
		_ok("%s 信息面板装备格有条, 填 %d%%、条色同头像栏" % [str(c[0]), int(c[2])],
			fl != null and absf(fl.anchor_right - float(c[2]) / 100.0) < 0.001 and fl.color.is_equal_approx(Color(str(c[3]))),
			"bar=%s fill=%s" % [str(bar != null), str(fl.anchor_right) if fl != null else "-"])
		vb.free()
	## 081 举盾中 ⇒ 条换金色(EquipReadouts.ACTIVE_COLOR)
	var vg := VBoxContainer.new()
	add_child(vg)
	ip._info_equip_slots(vg, _unit("p2eq_081", {"chg_pct": 40.0, "guard_on": true}))
	var gb: Node = vg.find_child("CdBar", true, false)
	var gf: ColorRect = (gb as Control).get_child(0) as ColorRect if gb != null else null
	_ok("081 举盾中: 装备格不写「充能 N%」(条是举盾还剩多久)", ip._equip_readout_text(_unit("p2eq_081", {"chg_pct": 40.0, "guard_on": true}), "p2eq_081") == "",
		ip._equip_readout_text(_unit("p2eq_081", {"chg_pct": 40.0, "guard_on": true}), "p2eq_081"))
	_ok("081 举盾中: 信息面板装备格条换金色、填 40%", gf != null and gf.color.is_equal_approx(Color(EquipReadouts.ACTIVE_COLOR)) and absf(gf.anchor_right - 0.4) < 0.001,
		str(gf.color) if gf != null else "无条")
	vg.free()


func _live_lines() -> void:
	print("── ③ 「本局」状态行 ──")
	var a: Array = InfoPanel.eq_live_lines(_unit("p2eq_044", {}), "p2eq_044")
	_ok("044 没触发 ⇒「回复：待命」", a == ["回复：待命"], str(a))
	var b: Array = InfoPanel.eq_live_lines(_unit("p2eq_044", {"hot_pct": 50.0, "hot_span": 16.0}), "p2eq_044")
	_ok("044 回复中 ⇒「回复中：还剩 8 秒」", b == ["回复中：还剩 8 秒"], str(b))
	var u3 := _unit("p2eq_044", {"hot_pct": 0.0, "hot_span": 16.0})
	u3["hp50_fired"] = true
	var c: Array = InfoPanel.eq_live_lines(u3, "p2eq_044")
	_ok("044 回完 ⇒「回复：已用」", c == ["回复：已用"], str(c))
	var d: Array = InfoPanel.eq_live_lines(_unit("p2eq_073", {"vine_aspd_given": 0.35, "vine_buff_pct": 50.0}), "p2eq_073")
	_ok("073 ⇒「获得 35% 攻击速度，还剩 2 秒」", d == ["获得 35% 攻击速度，还剩 2 秒"], str(d))
	_ok("hp50_fired 随直播下发(观战也看得到「已用」)", StreamRecorder.UKEYS_INFO.has("hp50_fired"))


func _axe_self() -> void:
	print("── ⑤ 096「自身」= 斧头 ──")
	var e096: Dictionary = {}
	for e in DataRegistry.phase2_equipment:
		if str(e.get("id", "")) == "p2eq_096":
			e096 = e
	var carrier := {"ATK": 58.0, "atk": 58.0, "DEF": 13.0, "MR": 13.0, "HP": 8020.0, "CRIT": 0.1}
	var lb: Dictionary = SkillText.equip_live_bb(e096, 1, carrier, 14)
	var body: String = str(lb["body"])
	_ok("★分母: 找到 096", not e096.is_empty())
	_ok("★★装备卡不按携带者算斧头的护盾(8020 × 5% = 401 不许出现)", not body.contains("401"), body.substr(0, 120))
	## 斧头的回复 / 护盾 / 各进化形态的攻击全是斧头自己的属性 ⇒ 装备卡一条「= 公式」换算行都不该有(石斧「29 物理伤害」= 携带者 58 攻击 × 50% 也是错的)
	_ok("★★096 装备卡没有任何按携带者算的换算行", (lb["rows"] as Array).is_empty(), str(lb["rows"]))
	var axe := {"ATK": 30.0, "atk": 30.0, "DEF": 12.0, "MR": 12.0, "HP": 500.0, "CRIT": 0.0}
	var ab: String = str(SkillText.live_formula_bb("回复自身 5% 最大生命值，并获得自身 5% 最大生命值的护盾。", axe, 14)["body"])
	_ok("★斧头面板按斧头算: 回复与护盾都是 25", ab.count("25") >= 2, ab)


func _scope(s) -> void:
	print("── ④ 054 无视闪避 ──")
	s._battle_rng.seed = 20261128
	s._dl_sys._dl_clear_units()
	var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
	var u: Dictionary = s._spawn._make_unit("basic", "left", c + Vector2(-40, 0))
	u["maxHp"] = 1.0e6; u["hp"] = 1.0e6; u["no_move"] = true
	var e: Dictionary = s._spawn._make_unit("basic", "right", c + Vector2(40, 0))
	e["maxHp"] = 1.0e7; e["hp"] = 1.0e7; e["atk"] = 1.0; e["no_move"] = true
	var e2: Dictionary = s._spawn._make_unit("basic", "right", c + Vector2(400, 300))
	e2["maxHp"] = 1.0e7; e2["hp"] = 1.0e7; e2["atk"] = 1.0; e2["no_move"] = true; e2["no_basic"] = true
	s._units.clear()
	s._units.append(u); s._units.append(e); s._units.append(e2)
	s._edit_mode = false
	s._over = false
	u["equips"] = [{"id": "p2eq_054", "star": 1}]
	u["eq_state"] = {"p2eq_054": {}}
	s._equip_sys._stats._eq_apply_all_stats()
	u["energy_lock_until"] = 1.0e9
	e["dodge_bonus"] = 0.6
	var hits := 0
	var hp0: float = float(e["hp"])
	for k in range(int(6.0 / DT)):
		var hb: float = float(e["hp"])
		s._sim_step(DT, false, false)
		if float(e["hp"]) < hb:
			hits += 1
	var raw: float = float(((u.get("_st_eq", {}) as Dictionary).get("p2eq_054", {}) as Dictionary).get("dodge_ign", 0.0))
	var n: int = int(round(raw))
	## 记的是「本该被闪掉的」期望 = 命中数 × 闪避率(0.6), 不是命中数
	_ok("★★打 60%% 闪避的敌人 6 秒: 无视闪避 = 命中 %d 下 × 60%%(记 %.2f)" % [hits, raw], hits >= 4 and absf(raw - float(hits) * 0.6) < 0.01, "hp0=%.0f" % hp0)
	var tx: String = s._info_sys.eq_stats_text_live(u, "p2eq_054")
	_ok("★面板「本局」写「无视闪避 %d 次」" % n, tx.contains("无视闪避 %d 次" % n), tx)
