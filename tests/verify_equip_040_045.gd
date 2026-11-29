extends Node
## verify_equip_040_045.gd — 040 FPGA板 / 041 潮汐药水 / 042 活力药水 /
##                            043 海浪护符 / 044 珍珠项链 / 045 地狱护盾 (2026-09-13)
##
## ════════════════════════════════════════════════════════════════════════
##  ★文案就是规格
## ════════════════════════════════════════════════════════════════════════
## 【040】每 `FPGA_IV`(5, 11-29 起; 原 6) 秒随机抽 `FPGA_PICKS`(1/2/4) 个 2-bit 状态(可重复):
##   00 = 回复 5% 最大生命 + 累计 +12 双抗; 01 = 累计 +15 攻击力与 +7% 生命偷取;
##   10 = `FPGA_BUFF_SEC`(3.5) 秒内增伤 +15%; 11 = 3.5 秒内受伤减免 25%。
##   登场还给【对方】随机 1/2/3 个敌人各一把古灵精怪枪。
## 【041】登场 `TIDE_DELAY`(5) 秒后涨潮: +250/400/650 最大生命、+10/16/25 攻击力、
##   体积 +`TIDE_SIZE_UP`(30)%、射程 +`TIDE_RANGE_UP`(50) 码, 持续 8/11/15 秒;
##   到期**全部还原**(退潮**不致死**, 只把生命削到新上限)。
## 【042】每 `RIPPLE_IV`(6, 11-28 起; 原 8) 秒为全队(含自己)各回复其**已损失生命**的 3/6/10%;
##   ★3 时**生命百分比最低**的友军获得**双倍**回复。
## 【043】法力满时从身后 `WAVE_BACK`(1200) 码涌起浪墙横扫全场, **敌我双方都会被扫到**:
##   ★2026-09-14 用户拍板从 400 挪到 1200(「动演出不动原结算代码」): 原来站在携带者身后
##   670 码以外的单位会被一道**从未碰到它的浪**打到。结算代码一行没动, 只是起浪点后移。
##   友军 +65/150/400 护盾(通用护盾 4 秒)并 +2/3/5 双抗; 敌人受 190/350/800 魔法伤害并 -2/3/5 双抗。
##   ★11-14 用户改: 护盾 40/95/120 → 70/160/400 且改成 4 秒通用护盾(原「直到被打破」), 魔伤 60/110/200 → 200/400/800; ★11-19 用户略削: 护盾 → 65/150/400, 魔伤 → 190/350/800;
##     双抗增减改成【一局内跨战场保留】—— 跨路那条由 verify_wave_amulet_carry 走真换路入口验, 本文件只验单路结算。
##   负面被动: 该法器的法力条上限提升 50/25/0%。
## 【044】生命首次降至 `LOWHP_GATE`(50)% 以下时, 在 `NECKLACE_HOT_SEC`(6) 秒内
##   逐渐回复 40/85/130% 最大生命(每场一次)。★用户 2026-09-14 两次上调: 6秒/20-40-80 → 8秒/25-50-85 → 16秒/40-85-130。
## 【045】同样的触发线, `EARRING_HOT_SEC`(8) 秒内逐渐回复 30/60/100% 最大生命,
##   并向 1/1/2 名随机敌人发火球: 8/17/30% 目标最大生命的魔法伤害 + 30/70/100 层灼烧(每场一次; 11-14 三星 150 → 100)。
##
## ★这六件**结算层全都健康** —— 延时一律走 `_pending_shots`(sim 时钟), 没有一处埋在 tween 上。
##   它们的缺口是**六件里五件没有台子、全部没有属于自己的门禁**。
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const ES := preload("res://scripts/systems/equip/equip_system.gd")

const EXP_PICKS := [1, 2, 4]      # ★写死: 判据不许拿被测常量当期望值(那是恒真式)
const EXP_NECK_SEC := 16.0
const EXP_EAR_SEC := 8.0
const TIDE_HP := [250.0, 400.0, 650.0]
const TIDE_ATK := [10.0, 16.0, 25.0]
const TIDE_DUR := [8.0, 11.0, 15.0]
const RIPPLE_PCT := [0.03, 0.06, 0.10]
const WAVE_SHIELD := [65.0, 150.0, 400.0]
const WAVE_DMG := [190.0, 350.0, 800.0]
const WAVE_SHIELD_SEC := 4.0
const WAVE_RESIST := [2, 3, 5]
const NECK_PCT := [0.40, 0.85, 1.30]
const EAR_PCT := [0.30, 0.60, 1.00]

var _s = null
var _n := 0
var _fail := 0


func _ok(t: String, c: bool, d: String = "") -> void:
	_n += 1
	if not c:
		_fail += 1
	print("  [%s] %s%s" % ["PASS" if c else "FAIL", t, ("  " + d) if d != "" else ""])


func _mk(px: float, py: float, side: String) -> Dictionary:
	var u: Dictionary = _s._spawn._make_unit("basic", side, Vector2(px, py))
	u["hp"] = 10000.0
	u["maxHp"] = 10000.0
	u["atk"] = 100.0
	u["alive"] = true
	u["crit"] = 0.0
	u["critDmg"] = 1.0
	u["atk_interval"] = 9999.0
	u["atk_cd"] = 9999.0
	u["def"] = 0.0
	u["mr"] = 0.0
	u["base_def"] = 0.0
	u["base_mr"] = 0.0
	u["shield"] = 0.0
	return u



## 读某一件的摊付槽(新结构: 每件一条独立的 eq_hots[id])。
func _hot(u: Dictionary, iid: String, key: String) -> float:
	if not (u.get("eq_hots", null) is Dictionary):
		return 0.0
	return float((u["eq_hots"] as Dictionary).get(iid, {}).get(key, 0.0))

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	var gs = get_node_or_null("/root/GameState")
	if gs == null:
		print("  [FAIL] 缺 autoload"); get_tree().quit(1); return
	gs.test_mode = true
	print("=== 040 FPGA板 / 041 潮汐药水 / 042 活力药水 / 043 海浪护符 / 044 珍珠项链 / 045 地狱护盾 ===")
	RB.DEBUG_EDIT = true
	_s = RB.new()
	add_child(_s)
	for _i in range(10):
		await get_tree().process_frame
	_s.process_mode = Node.PROCESS_MODE_DISABLED
	_s._edit_mode = false

	# ══════════════ 040 FPGA板 ══════════════
	_ok("① ★分母: 每 %.0f 秒抽 %s 个状态 / 00 回血 %.0f%%+%d 双抗 / 01 +%d 攻 / buff %.1f 秒"
		% [ES.FPGA_IV, str(ES.FPGA_PICKS), ES.FPGA_00_HEAL_PCT * 100.0, ES.FPGA_00_RESIST,
		   ES.FPGA_01_ATK, ES.FPGA_BUFF_SEC],
		absf(ES.FPGA_IV - 5.0) < 0.01 and ES.FPGA_PICKS == [1, 2, 4]
			and ES.FPGA_00_RESIST == 12 and ES.FPGA_01_ATK == 15
			and absf(ES.FPGA_BUFF_SEC - 3.5) < 0.01 and absf(ES.FPGA_00_HEAL_PCT - 0.05) < 0.001)
	## ★★抽几个状态吃星级 —— 判据落在「一次 tick 之后四项累计量一共动了多少次」。
	##   四种状态各自改不同的字段, 所以把四项变化量加起来数"动了几次"是对随机不敏感的。
	for si in [0, 2]:
		_s._units.clear()
		var c: Dictionary = _mk(500.0, 400.0, "left")
		c["hp"] = 5000.0        # 留出回血空间, 免得 00 的回血被血满吃掉
		_s._units.append(c)
		_s._units.append(_mk(700.0, 400.0, "right"))
		var d0: float = float(c["base_def"])
		var a0: float = float(c["base_atk"])
		var amp0: float = float(c.get("damage_amp", 0.0))
		var dr0: float = float(c.get("damage_reduction", 0.0))
		_s._equip_sys._eq_fpga_tick(c, si)
		var picks := 0
		picks += int(round((float(c["base_def"]) - d0) / float(ES.FPGA_00_RESIST)))
		picks += int(round((float(c["base_atk"]) - a0) / float(ES.FPGA_01_ATK)))
		picks += int(round((float(c.get("damage_amp", 0.0)) - amp0) / ES.FPGA_10_AMP))
		picks += int(round((float(c.get("damage_reduction", 0.0)) - dr0) / ES.FPGA_11_DR))
		_ok("① ★★★%d 星一次抽了 %d 个状态(应 %d 个)" % [si + 1, picks, EXP_PICKS[si]],
			picks == EXP_PICKS[si],
			"四种状态各改不同字段 ⇒ 把四项变化量加起来数【动了几次】, 对随机不敏感")

	## ★★00 档的「回血」与「+12 双抗」是同一档的两件事 —— 一直抽到抽出 00 为止,
	##   判据落在**那一抽**的回血量, 对随机不敏感(不是"看这次运气好不好")。
	_s._units.clear()
	var c0: Dictionary = _mk(500.0, 400.0, "left")
	_s._units.append(c0)
	_s._units.append(_mk(700.0, 400.0, "right"))
	var got00 := false
	var heal00 := 0.0
	for _r in range(80):
		c0["hp"] = 5000.0                        # 每抽前压回半血, 免得回血被血满吃掉
		var dd0: float = float(c0["base_def"])
		_s._equip_sys._eq_fpga_tick(c0, 0)
		if float(c0["base_def"]) > dd0:
			got00 = true
			heal00 = float(c0["hp"]) - 5000.0
			break
	_ok("① ★★00 档同时回了 %.0f 血(应 %.0f = %.0f%% 最大生命)"
		% [heal00, float(c0["maxHp"]) * ES.FPGA_00_HEAL_PCT, ES.FPGA_00_HEAL_PCT * 100.0],
		got00 and absf(heal00 - float(c0["maxHp"]) * ES.FPGA_00_HEAL_PCT) < 1.0,
		"文案: 00 = 回复 5% 最大生命 **并** 累计 +12 双抗 —— 两件事都要发生")

	## ★★10/11 是**限时** buff(文案写的 3.5 秒), 不是永久 —— 抽到为止, 然后推过期
	_s._units.clear()
	_s._pending_shots.clear()
	var c1: Dictionary = _mk(500.0, 400.0, "left")
	_s._units.append(c1)
	_s._units.append(_mk(700.0, 400.0, "right"))
	var got_tmp := false
	for _r2 in range(80):
		_s._equip_sys._eq_fpga_tick(c1, 0)
		if float(c1.get("damage_amp", 0.0)) > 0.0 or float(c1.get("damage_reduction", 0.0)) > 0.0:
			got_tmp = true
			break
	var amp_on: float = float(c1.get("damage_amp", 0.0)) + float(c1.get("damage_reduction", 0.0))
	_ok("① ★分母: 抽到了一个限时档(增伤 %.2f + 减伤 %.2f)" % [
		float(c1.get("damage_amp", 0.0)), float(c1.get("damage_reduction", 0.0))],
		got_tmp and amp_on > 0.0)
	for _k1 in range(int(ceil((ES.FPGA_BUFF_SEC + 0.3) / _s.SIM_DT))):
		_s._sim_step(_s.SIM_DT, false, false)
	_ok("① ★★★%.1f 秒后限时档自己退了(增伤 %.2f / 减伤 %.2f, 都应 0)"
		% [ES.FPGA_BUFF_SEC, float(c1.get("damage_amp", 0.0)),
		   float(c1.get("damage_reduction", 0.0))],
		float(c1.get("damage_amp", 0.0)) < 0.001 and float(c1.get("damage_reduction", 0.0)) < 0.001,
		"文案写的是「3.5 秒内」, 不是永久")

	# ══════════════ 041 潮汐药水 ══════════════
	_ok("② ★分母: 登场 %.0f 秒后涨潮 / 体积 +%.0f%% / 射程 +%.0f 码"
		% [ES.TIDE_DELAY, ES.TIDE_SIZE_UP * 100.0, ES.TIDE_RANGE_UP],
		absf(ES.TIDE_DELAY - 5.0) < 0.01 and absf(ES.TIDE_SIZE_UP - 0.30) < 0.001
			and absf(ES.TIDE_RANGE_UP - 50.0) < 0.01)
	for si in [0, 2]:
		_s._units.clear()
		var t1: Dictionary = _mk(500.0, 400.0, "left")
		_s._units.append(t1)
		_s._units.append(_mk(700.0, 400.0, "right"))
		var hp0: float = float(t1["maxHp"])
		var atk0: float = float(t1["base_atk"])
		var rng0: float = float(t1.get("atk_range", 70.0))
		var siz0: float = float(t1.get("size_mult", 1.0))
		_s._equip_sys._eq_ebb_surge(t1, TIDE_HP[si], TIDE_ATK[si], TIDE_DUR[si])
		_ok("② ★★★%d 星涨潮: 最大生命 +%.0f / 攻击 +%.0f / 射程 +%.0f / 体积 ×%.2f"
			% [si + 1, float(t1["maxHp"]) - hp0, float(t1["base_atk"]) - atk0,
			   float(t1["atk_range"]) - rng0, float(t1["size_mult"]) / siz0],
			absf(float(t1["maxHp"]) - hp0 - TIDE_HP[si]) < 0.5
				and absf(float(t1["base_atk"]) - atk0 - TIDE_ATK[si]) < 0.5
				and absf(float(t1["atk_range"]) - rng0 - ES.TIDE_RANGE_UP) < 0.5
				and absf(float(t1["size_mult"]) / siz0 - (1.0 + ES.TIDE_SIZE_UP)) < 0.01)
		## ★★★退潮**不致死**: 先把血压到只剩一点, 再退潮 —— 生命只该被削到新上限, 不该死
		t1["hp"] = 30.0
		_s._equip_sys._eq_ebb_recede(t1, TIDE_HP[si], TIDE_ATK[si])
		_ok("② ★★★%d 星退潮后全部还原(最大生命 %.0f / 攻击 %.0f / 射程 %.0f / 体积 ×%.2f)"
			% [si + 1, float(t1["maxHp"]), float(t1["base_atk"]), float(t1["atk_range"]),
			   float(t1["size_mult"])],
			absf(float(t1["maxHp"]) - hp0) < 0.5 and absf(float(t1["base_atk"]) - atk0) < 0.5
				and absf(float(t1["atk_range"]) - rng0) < 0.5
				and absf(float(t1["size_mult"]) - siz0) < 0.01)
		_ok("② ★★★%d 星退潮**不致死**(血 30 → %.0f, 仍活着 = %s)"
			% [si + 1, float(t1["hp"]), str(t1.get("alive", false))],
			t1.get("alive", false) and float(t1["hp"]) > 0.0,
			"文案明写「退潮不会致死, 只把生命削到新上限」")

	# ══════════════ 042 活力药水 ══════════════
	_ok("③ ★分母: 每 %.0f 秒回一次" % ES.RIPPLE_IV, absf(ES.RIPPLE_IV - 6.0) < 0.01)   # 11-28 逐件审 8 → 6
	_s._units.clear()
	var c3: Dictionary = _mk(500.0, 400.0, "left")
	c3["hp"] = 4000.0                      # 已损 6000
	var mate3: Dictionary = _mk(560.0, 400.0, "left")
	mate3["hp"] = 9000.0                   # 已损 1000(血量百分比更高)
	var low3: Dictionary = _mk(620.0, 400.0, "left")
	low3["hp"] = 1000.0                    # 已损 9000(血量百分比**最低**)
	var foe3: Dictionary = _mk(900.0, 400.0, "right")
	foe3["hp"] = 4000.0
	for x in [c3, mate3, low3, foe3]:
		_s._units.append(x)
	var b_c: float = float(c3["hp"])
	var b_m: float = float(mate3["hp"])
	var b_l: float = float(low3["hp"])
	var b_f: float = float(foe3["hp"])
	_s._equip_sys._eq_ripple_tick(c3, 2)
	var heal_m: float = float(mate3["hp"]) - b_m
	var heal_l: float = float(low3["hp"]) - b_l
	_ok("③ ★分母: 全队(含自己)都回了血(自己 +%.0f / 队友 +%.0f / 残血友军 +%.0f)"
		% [float(c3["hp"]) - b_c, heal_m, heal_l],
		float(c3["hp"]) > b_c and heal_m > 0.0 and heal_l > 0.0)
	_ok("③ ★★回的是【已损失生命】的 %.0f%%(队友已损 1000 ⇒ 应回 %.0f, 实回 %.0f)"
		% [RIPPLE_PCT[2] * 100.0, 1000.0 * RIPPLE_PCT[2], heal_m],
		absf(heal_m - 1000.0 * RIPPLE_PCT[2]) < 1.0,
		"不是按最大生命算 —— 血越残回得越多")
	_ok("③ ★★★3 星: **血量百分比最低**的那个拿双倍(已损 9000 ⇒ 应回 %.0f, 实回 %.0f)"
		% [9000.0 * RIPPLE_PCT[2] * 2.0, heal_l],
		absf(heal_l - 9000.0 * RIPPLE_PCT[2] * 2.0) < 1.0)
	_ok("③ ★★敌人不回血(%.0f 应 0)" % (float(foe3["hp"]) - b_f),
		absf(float(foe3["hp"]) - b_f) < 0.01)

	# ══════════════ 043 海浪护符 ══════════════
	_ok("④ ★分母: 从身后 %.0f 码涌起 / 法力条上限提升 %s%%"
		% [ES.WAVE_BACK, str(_s._staff_syn.MANA_FULL_PCT.get("p2eq_043", []))],
		absf(ES.WAVE_BACK - 1200.0) < 0.01)
	for si in [0, 2]:
		_s._units.clear()
		_s._pending_shots.clear()
		_s._equip_tick_sys._tide_hits.clear()
		var c4: Dictionary = _mk(500.0, 400.0, "left")
		var ally4: Dictionary = _mk(560.0, 400.0, "left")
		var foe4: Dictionary = _mk(900.0, 400.0, "right")
		## ★★敌人得先有双抗底子: 产品那一行是 `maxf(0.0, base_def - N)`,
		##   底子本来就是 0 的话扣完还是 0 —— 那是**门禁自己**没给它底子, 不是产品没扣。
		foe4["base_def"] = 50.0
		foe4["base_mr"] = 50.0
		for x in [c4, ally4, foe4]:
			_s._units.append(x)
		var ad0: float = float(ally4["base_def"])
		var fd0: float = float(foe4["base_def"])
		var fh0: float = float(foe4["hp"])
		_s._equip_sys._eq_water_wave(c4, si)
		var th: Array = _s._equip_tick_sys._tide_hits
		## 11-18 起名单每步现读(结算表不再带名单) ⇒ 分母按此刻的友军 + 可选中敌人数
		var n_in: int = 0 if th.is_empty() else _s._targeting._allies_of(th[0]["src"]).size() + _s._targeting._pick_enemies_of(th[0]["src"]).size()
		_ok("④ ★分母(%d 星): 浪墙结算表登记了 1 道浪、敌我共 %d 人(判定是逐步碰撞, 11-14 起不再排 _pending_shots)" % [si + 1, n_in],
			th.size() == 1 and n_in >= 3,
			"文案明写「敌我双方都会被扫到」")
		## 推够 前摇 + 横扫全场; 顺手量敌人挨打的那一步与最高飞多高(11-14 用户「海浪速度太快了，击飞不够高」)
		var hit_step := -1
		var hmax := 0.0
		var fx0 := 0.0             # 挨打那一刻的位置(敌人开打后会自己走, 不能拿开局位置量)
		var fx_prev: float = float((foe4["pos"] as Vector2).x)
		var apex_dx := -1.0        # 到最高点那一刻水平走了多远(真抛物线 = 一半)
		var h_prev := 0.0
		var land_dx := -1.0        # 落地那一刻的击退距离(落地后它会自己走, 不能等循环结束再量)
		var was_air := false
		for _k in range(300):     # 挨打在第 ~191 步, 滞空 1 秒 ⇒ 第 ~251 步落地; 推到 300 步量完整个击退
			_s._sim_step(_s.SIM_DT, false, false)
			if hit_step < 0 and float(foe4["hp"]) < fh0:
				hit_step = _k + 1
				fx0 = fx_prev       # 这一步里挨打 + 击退开始滑 ⇒ 取上一步末的位置当起点
			fx_prev = float((foe4["pos"] as Vector2).x)
			var hh: float = float(foe4.get("height", 0.0))
			if hit_step > 0 and apex_dx < 0.0 and hh < h_prev and h_prev > 1.0:
				apex_dx = fx_prev - fx0
			h_prev = hh
			var air_now: bool = bool(foe4.get("airborne", false))
			if hit_step > 0 and was_air and not air_now and land_dx < 0.0:
				land_dx = float((foe4["pos"] as Vector2).x) - fx0
			was_air = air_now
			hmax = maxf(hmax, hh)
		## ★★判定 = 浪的推进点碰到它**挨打那一刻的位置**(11-14 用户「3个敌人被同时击飞？怎么可能，怎么判定的」):
		##   敌人开打后会自己走, 所以挨打时刻不能按开局位置推算; 要量的是「挨打那一步, 推进量 ≈ 它当时离起浪点多远」。
		##   起浪点 = 500 − 1200 = −700; 推进量 = (挨打秒数 − 前摇 0.5) × 浪速; 一步最多走 600/60 = 10 码。
		var trav_at_hit: float = (float(hit_step) * _s.SIM_DT - 0.5) * ES.WAVE_SPEED
		var fwd_at_hit: float = fx0 - (-700.0)
		_ok("④ ★★%d 星判定 = 浪碰到它当时的位置: 第 %d 步挨打, 那一刻推进 %.0f 码 / 它离起浪点 %.0f 码(差 %.1f, 应 0~11); 浪速 %.0f 码/秒" % [si + 1, hit_step, trav_at_hit, fwd_at_hit, trav_at_hit - fwd_at_hit, ES.WAVE_SPEED],
			absf(ES.WAVE_SPEED - 600.0) < 0.01 and trav_at_hit - fwd_at_hit >= -1.0 and trav_at_hit - fwd_at_hit <= 11.0)
		_ok("④ ★★%d 星击飞最高 %.2f 米(应 2.5~3.0: 初速 11、重力 22 ⇒ 约 2.75 米、滞空 1 秒)" % [si + 1, hmax],
			hmax >= 2.5 and hmax <= 3.0)
		## 击退: 浪往右推(敌在右) ⇒ 敌人顺浪往右滑 WAVE_KNOCK_BACK 码(用户 11-14「应该是击飞击退吧」; 原来只滑约 27 码)
		var kb: float = land_dx
		_ok("④ ★★%d 星击退 %.0f 码(应约 %.0f, 顺浪方向)" % [si + 1, kb, ES.WAVE_KNOCK_BACK],
			absf(kb - ES.WAVE_KNOCK_BACK) <= 15.0)
		## 真抛物线(11-14 用户「你这击飞是抛物线吗」): 水平匀速 ⇒ 到最高点时正好走了一半; 原来每帧衰减一成 ⇒ 最高点前已走完九成
		_ok("④ ★★%d 星轨迹是抛物线: 到最高点时水平走了 %.0f 码(应约 %.0f = 总距离一半)" % [si + 1, apex_dx, ES.WAVE_KNOCK_BACK * 0.5],
			absf(apex_dx - ES.WAVE_KNOCK_BACK * 0.5) <= 12.0)
		_ok("④ ★★★%d 星友军: 护盾 +%.0f(应 %.0f) 且 +%.0f 双抗(应 %d)"
			% [si + 1, float(ally4["shield"]), WAVE_SHIELD[si],
			   float(ally4["base_def"]) - ad0, WAVE_RESIST[si]],
			absf(float(ally4["shield"]) - WAVE_SHIELD[si]) < 0.5
				and absf(float(ally4["base_def"]) - ad0 - float(WAVE_RESIST[si])) < 0.01)
		## 期望掉血 = 一只同样的敌人(浪打到那一刻: 50 双抗底子, 还没减)走【产品同一条魔伤管线】挨一下文案上的数。
		##   ★不拿手算的 200/800 直接比: 携带者是小龟, 被动「不屈」按目标稀有度增伤(C 档 +20%), 那是管线里的事, 对照组同样会吃到。
		var ctl: Dictionary = _mk(900.0, 460.0, "right")
		ctl["base_def"] = 50.0
		ctl["base_mr"] = 50.0
		var ch0: float = float(ctl["hp"])
		_s._damage._apply_damage_from(c4, ctl, _s._resolve_dmg(c4, WAVE_DMG[si], ctl, true), Color("#9be7ff"), 0.0, false, true)
		var want_dmg: float = ch0 - float(ctl["hp"])
		_ok("④ ★★★%d 星敌人: 掉血 %.0f(文案 %.0f 魔伤走同一条管线应掉 %.0f) 且 -%.0f 双抗(应 -%d)"
			% [si + 1, fh0 - float(foe4["hp"]), WAVE_DMG[si], want_dmg, fd0 - float(foe4["base_def"]), WAVE_RESIST[si]],
			want_dmg >= WAVE_DMG[si] * 0.99 and absf(fh0 - float(foe4["hp"]) - want_dmg) < 0.5
				and absf(fd0 - float(foe4["base_def"]) - float(WAVE_RESIST[si])) < 0.01)
		## 护盾是通用护盾: 打到后 4 秒消失(原来是「直到被打破」)。再推 4 秒(本局单位离起浪点最远 1600 码 ⇒ 0.5 + 1600/600 ≈ 3.2 秒内打到, 到期 ≈ 7.2 秒 < 8 秒 ⇒ 此时一定过期)。
		var su: float = float(ally4.get("shield_until", 0.0))
		for _k2 in range(240):
			_s._sim_step(_s.SIM_DT, false, false)
		_ok("④ ★★★%d 星友军护盾是 %.0f 秒通用护盾: 记了到期时刻(%.2f), 再过 4 秒归零(剩 %.0f); 双抗仍在(+%.0f)"
			% [si + 1, WAVE_SHIELD_SEC, su, float(ally4["shield"]), float(ally4["base_def"]) - ad0],
			su > 0.0 and float(ally4["shield"]) < 0.5
				and absf(float(ally4["base_def"]) - ad0 - float(WAVE_RESIST[si])) < 0.01)
		_ok("④ %d 星浪墙结算表已清(推完自动移除; 蓄浪 0.5 + 推进 5 秒后查)" % [si + 1], _s._equip_tick_sys._tide_hits.is_empty(),
			"剩 %d 道" % _s._equip_tick_sys._tide_hits.size())

	# ══════════════ 044 / 045 残血触发 ══════════════
	_ok("⑤ ★分母: 触发线 %.0f%% / 044 摊 %.0f 秒 / 045 摊 %.0f 秒"
		% [ES.LOWHP_GATE * 100.0, ES.NECKLACE_HOT_SEC, ES.EARRING_HOT_SEC],
		absf(ES.LOWHP_GATE - 0.5) < 0.001 and absf(ES.NECKLACE_HOT_SEC - EXP_NECK_SEC) < 0.01
			and absf(ES.EARRING_HOT_SEC - 8.0) < 0.01)
	for item in ["p2eq_044", "p2eq_045"]:
		var pct: Array = NECK_PCT if item == "p2eq_044" else EAR_PCT
		var secs: float = EXP_NECK_SEC if item == "p2eq_044" else EXP_EAR_SEC
		_s._units.clear()
		_s._pending_shots.clear()
		var c5: Dictionary = _mk(500.0, 400.0, "left")
		c5["equips"] = [{"id": item, "star": 3}]
		c5["eq_state"] = {}
		_s._units.append(c5)
		var foe5: Dictionary = _mk(900.0, 400.0, "right")
		_s._units.append(foe5)
		## ★血还在线上时不该触发 —— 卡住 LOWHP_GATE 那个数
		c5["hp"] = float(c5["maxHp"]) * (ES.LOWHP_GATE + 0.02)
		_s._equip_sys._eq_check_hp_threshold(c5)
		_ok("⑤ ★★%s 血在 %.0f%% 时**不**触发" % [item, (ES.LOWHP_GATE + 0.02) * 100.0],
			not bool(c5.get("hp50_fired", false)) and _hot(c5, item, "rate") == 0.0,
			"卡住 LOWHP_GATE = %.0f%% 这条线" % (ES.LOWHP_GATE * 100.0))
		## 掉到线下 ⇒ 触发, 且是【摊在 N 秒里】不是瞬回
		c5["hp"] = float(c5["maxHp"]) * (ES.LOWHP_GATE - 0.02)
		var before: float = float(c5["hp"])
		_s._equip_sys._eq_check_hp_threshold(c5)
		_ok("⑤ ★★★%s 掉到线下触发了" % item, bool(c5.get("hp50_fired", false)))
		_ok("⑤ ★★★%s 是【摊在 %.0f 秒里】不是瞬回(当场只回了 %.0f, 速率 %.1f/秒)"
			% [item, secs, float(c5["hp"]) - before, _hot(c5, item, "rate")],
			absf(float(c5["hp"]) - before) < 1.0
				and absf(_hot(c5, item, "rate") - float(c5["maxHp"]) * pct[2] / secs) < 1.0,
			"文案明写「在 N 秒内**逐渐**回复」")
		## ★★每场只一次
		c5["hp"] = float(c5["maxHp"]) * 0.1
		c5["eq_hots"] = {}
		_s._equip_sys._eq_check_hp_threshold(c5)
		_ok("⑤ ★★★%s **每个战场只触发一次**(再掉到 10%% 也不再起)" % item,
			_hot(c5, item, "rate") == 0.0,
			"靠 hp50_fired 拦着")
		if item == "p2eq_045":
			_ok("⑤ ★★★045 同时发了火球(在途投射物 %d 个, ★3 应 2 个)"
				% _s._projectiles.size(),
				_s._projectiles.size() == 2,
				"文案: 向 1/1/2 名随机敌人发射火球; ★3 是 2 个")

	## ★★045 火球灼烧层数逐星(用户 11-14「三星时施加的灼烧层数现在是一百五十，需要削弱至一百层」⇒ 30/70/100)。
	##   读的是火球投射物身上带的层数(`_spawn_fireball` 的 fire_burst, 命中时按它上灼烧), 不是文案。
	var got_burn: Array = []
	for si in range(3):
		_s._units.clear()
		_s._pending_shots.clear()
		_s._projectiles.clear()
		var c6: Dictionary = _mk(500.0, 400.0, "left")
		c6["equips"] = [{"id": "p2eq_045", "star": si + 1}]
		c6["eq_state"] = {}
		_s._units.append(c6)
		_s._units.append(_mk(900.0, 400.0, "right"))
		c6["hp"] = float(c6["maxHp"]) * (ES.LOWHP_GATE - 0.02)
		_s._equip_sys._eq_check_hp_threshold(c6)
		var bs: Array = []
		for pj in _s._projectiles:
			if pj is Dictionary and bool(pj.get("fireball", false)):
				bs.append(int(pj.get("fire_burst", -1)))
		got_burn.append(bs)
	_ok("⑤ ★★★045 火球灼烧 20/40/60 层(★3 两个火球各 60; 11-28 逐件审)", got_burn == [[20], [40], [60, 60]], str(got_burn))

	_done()


func _done() -> void:
	if is_instance_valid(_s):
		_s.queue_free()
	await get_tree().process_frame
	print("")
	print("  分母: 共 %d 条断言" % _n)
	if _n < 28:
		print("  [FAIL] ★断言只有 %d 条(<28) —— 有用例中途中止了" % _n)
		_fail += 1
	print("ALL PASS — 040~045" if _fail == 0 else "FAIL x%d" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)
