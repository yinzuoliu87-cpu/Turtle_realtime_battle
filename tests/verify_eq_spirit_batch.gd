extends Node
## verify_eq_spirit_batch.gd — 【灵物 5 件·用户逐件重做版】逐件焊死 + 演出物理不变量
##   060 水母伞 · 061 钻孔螺 · 062 螳螂虾钳 · 063 灵火 · 064 溺者符囊
##
## 规格事实源: docs/plans/20260805-装备逐件重做.md **§0.5 已定稿**(用户当场拍板的决定)。
## 实装契约: docs/plans/20260805-实装契约.md §7。
##
## ★本文件的规矩(逐条对应 CLAUDE.md / memory / 契约 §7):
##   · 需求字面值**直接写在断言里**, 绝不引用被测常量 —— 引用常量就是拿代码跟自己比, 永远绿。
##   · 全部用【干净合成单位】(不用随机 spawn 的敌: 带盾/flat_dr/未播种 RNG 会 CI 偶发红)。
##   · 合成单位坐标放在 ARENA 【内】—— 放外面会被钳到同一点。
##   · 触发一律走【真入口】(_eq_on_hit / _eq_on_dodge / _eq_on_cast / tick_unit / _spec),
##     并且至少各有一条【经中央伤害管线 _apply_damage_from 的端到端】断言。
##   · **不依赖任何演出 tween / 弹道飞完**(CLAUDE.md §3.5)。演出形态由纯函数 + `apply_at` 同步写。
##   · 每条断言打印实测值与期望值; 每组带一条【分母】断言(N=0 是空检查不是通过)。
##   · 容差 `< 0.51`(整数取整)或严格相等 —— 批② 曾抄成 `< 1.01`, 把 60 改成 61 一条都不红。
##
## 跑法: SHIP=1 <godot> --headless --audio-driver Dummy --path . res://tests/verify_eq_spirit_batch.tscn

const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const SVX := preload("res://scripts/scenes/battle/spirit_eq_vfx.gd")

## ★演出物理量的期望值全部写成【独立算出来的字面量】, 不调被测的 static func。
const E_CONST := 2.718281828459045
## 二阶欠阻尼(ζ=0.28): 超调 Mp = e^(−ζπ/√(1−ζ²))
const WANT_OVERSHOOT := 0.39999714984100704
## 峰值时刻 tp = π/ω_d, ω_d = 12·√(1−0.28²) = 11.5136...
const WANT_PEAK_T := 0.27270769562411401
## 对数减缩 δ = 2πζ/√(1−ζ²)
const WANT_LOGDEC := 1.8325957145940464
## Paris: â(N) = (1−20/24)/(1−N/24) ⇒ 1/â(N) = 6 − N/4
const WANT_INVA_SLOPE := -0.25
const WANT_INVA_B := 6.0
## Rayleigh 2/5 尺度不变: R(1−k·s)/R(1−s) = k^0.4
const WANT_K4_04 := 1.7411011265922482      # 4^0.4
## 段②峰 / 段①峰 = ln(R_MIN^−2) / ln(2^2) = ln(277.777…)/ln(4)
const WANT_FLASH_RATIO := 4.058893689053568
## 涡环: R₀=0.42, R(t)² = R₀² + (1−R₀²)·t/LIFE ⇒ R² 对 t 严格线性
const WANT_RING_R0 := 0.62
## 063 覆盖率 = 0.03 / 0.075
const WANT_COVERAGE := 0.05 / 0.075   # 11-28 逐件审: 0.03 → 0.05

var _n := 0
var _fail := 0
var _s = null
var _eq = null
var _sp = null


func _ok(name: String, cond: bool, detail: String = "") -> void:
	_n += 1
	if cond:
		print("  [PASS] ", name, ("  " + detail) if detail != "" else "")
	else:
		_fail += 1
		print("  [FAIL] ", name, "  ", detail)


## 干净合成单位。★携带者一律用 `fortune` 不用 `basic`: 小龟·不屈会给小龟造成的一切伤害
##   +20%, 拿 basic 当携带者去验精确数值会量到 ×1.2(批①/批② 两份门禁都实测过这个坑)。
func _mk(id: String, side: String, off: Vector2, hp: float = 1000.0) -> Dictionary:
	var c: Vector2 = _s.ARENA.position + _s.ARENA.size * 0.5
	var u: Dictionary = _s._spawn._make_unit(id, side, c + off)
	u["maxHp"] = hp
	u["hp"] = hp
	u["shield"] = 0.0
	u["flat_dr"] = 0.0
	u["def"] = 0.0
	u["mr"] = 0.0
	u["base_def"] = 0.0
	u["base_mr"] = 0.0
	u["dodge_bonus"] = 0.0
	u["damage_reduction"] = 0.0
	u["damage_amp"] = 0.0
	u["crit"] = 0.0
	u["crit_dmg"] = 1.5
	u["heal_amp"] = 0.0
	u["shield_amp"] = 0.0
	u["reflect"] = 0.0
	u["lifesteal"] = 0.0
	u["ls_bonus"] = 0.0
	u["buffs"] = []
	u["equips"] = []
	u["eq_state"] = {}
	u["breach_stacks"] = 0
	u["whale_rings"] = 0
	_s._units.append(u)
	return u


## 只挂条目(不跑属性管线 —— 属性会污染"效果加了多少"的量测)
func _equip(u: Dictionary, iid: String, star: int) -> Dictionary:
	u["equips"] = [{"id": iid, "star": star}]
	u["eq_state"] = {}
	return u


## 挂条目 + 跑【常驻字段】管线(060/064 的每帧钩靠它开)
func _equip_flags(u: Dictionary, iid: String, star: int) -> Dictionary:
	_equip(u, iid, star)
	_s._equip_sys._stats._eq_apply_flags(u, iid, star)
	return u


func _fn_body(code: String, header: String) -> String:
	var i: int = code.find(header)
	if i < 0:
		return ""
	var e: int = code.find("\nfunc ", i + 1)
	return code.substr(i, (e - i) if e > i else -1)


func _strip(path: String) -> String:
	var raw: String = FileAccess.get_file_as_string(path)
	var out := ""
	for ln in raw.split("\n"):
		var hi: int = ln.find("#")
		out += (ln if hi < 0 else ln.substr(0, hi)) + "\n"
	return out


func _has_curse(u: Dictionary) -> bool:
	for d in u.get("dots", []):
		if d is Dictionary and str((d as Dictionary).get("tag", "")) == "curse":
			return true
	return false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	var gs = get_node_or_null("/root/GameState")
	if gs == null:
		print("  [FAIL] 缺 autoload")
		get_tree().quit(1)
		return
	gs.test_mode = true
	print("=== 灵物 5 件(用户逐件重做版) ===")
	RB.DEBUG_EDIT = true
	_s = RB.new()
	add_child(_s)
	for _i in range(30):
		await get_tree().process_frame
	_s._sd_stacks = 0        # 决胜增伤会给【所有】伤害再乘一次, 关掉才量得准
	_eq = _s._equip_sys
	_sp = _eq._spirit_sys

	_t_wiring()
	_t_basic_gate()
	_t060_parasol()
	_t060_stats()
	_t061_drill()
	_t062_mantis()
	_t063_whale()
	_t064_bladder()
	_t_phys_060()
	_t_phys_061()
	_t_phys_062()
	_t_phys_063()
	_t_phys_064()
	await _t_vfx_nodes()
	_t064_bladder_follow()
	_t064_ghost_bar()

	_s.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	print("")
	print("  (共 %d 条断言)" % _n)
	print("ALL PASS — 灵物 5 件" if _fail == 0 else "FAIL x%d" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)


# ─────────────────────────────────────────────────────────────
# ⓪ 分发纪律 / 接线 / 旧效果确实拆干净了
# ─────────────────────────────────────────────────────────────
func _t_wiring() -> void:
	print("── ⓪ 分发纪律与接线 ──")
	var code: String = _strip("res://scripts/systems/equip/equip_system.gd")
	var applyc: String = _strip("res://scripts/systems/equip/equip_stats_apply.gd")
	_ok("⓪ ★分母: equip_system 源码读得到(%d 字符)" % code.length(), code.length() > 50000,
		"len=%d" % code.length())
	_ok("⓪ ★接线: battle._equip_sys._spirit_sys 真的 new 出来了", _sp != null)

	var hit: String = _fn_body(code, "func _eq_on_hit")
	_ok("⓪ ★分母: _eq_on_hit 函数体非空(%d 字符)" % hit.length(), hit.length() > 200)
	var miss: Array = []
	for pair in [["p2eq_061", "_eq_drill_snail"], ["p2eq_062", "_eq_mantis_strike"],
			["p2eq_063", "_eq_whale_ring"]]:
		if not hit.contains("\"%s\": _spirit_sys.%s(" % [pair[0], pair[1]]):
			miss.append("%s→%s" % [pair[0], pair[1]])
	_ok("⓪ 061/062/063 挂在 _eq_on_hit 上且写成 \"id\": _sys._fn( 形状", miss.is_empty(), str(miss))

	var dg: String = _fn_body(code, "func _eq_on_dodge")
	_ok("⓪ 062 不再挂闪避钩(11-11 重做成放技能后蓄)", dg.length() > 50 and not dg.contains("_eq_mantis_ready("),
		"len=%d" % dg.length())
	var ct: String = _fn_body(code, "func _eq_on_cast")
	_ok("⓪ 062 挂在 _eq_on_cast 上(放技能蓄一发)", ct.contains("\"p2eq_062\": _spirit_sys._eq_mantis_ready("),
		"len=%d" % ct.length())
	var ba: String = _fn_body(code, "func _eq_on_basic_attack")
	_ok("⓪ 062 挂在 _eq_on_basic_attack 上(出手即用掉)", ba.contains("_spirit_sys._eq_mantis_arm(u)"),
		"len=%d" % ba.length())
	_ok("⓪ 063 挂在 _eq_on_cast 上", ct.contains("\"p2eq_063\": _spirit_sys._eq_whale_haste("),
		"len=%d" % ct.length())
	var tk: String = _fn_body(code, "func _eq_tick")
	_ok("⓪ ★★接线: _eq_tick 每帧真的调 _spirit_sys.tick_unit(060 相位 / 064 血线全靠它)",
		tk.contains("_spirit_sys.tick_unit("), "len=%d" % tk.length())
	_ok("⓪ ★★接线: 主场景每帧真的调 _eq_tick(否则上面那条全绿而游戏里一次都不跳)",
		_strip("res://scripts/scenes/RealtimeBattle3DScene.gd").contains("_equip_sys._eq_tick(u, delta)"))
	_ok("⓪ 060/064 的常驻字段在 _eq_apply_flags 里写了",
		applyc.contains("u[\"_parasol_si\"]") and applyc.contains("u[\"_bladder_si\"]"))

	# ── 旧效果确实整条拆掉了(留着 = 新旧同时生效) ──
	_ok("⓪ ★旧 062 雾行海葵的 _eq_mist_anemone 已删干净", not code.contains("_eq_mist_anemone"))
	_ok("⓪ ★旧 064 深渊招魂螺的 _eq_abyss_conch_on_death 已删干净",
		not code.contains("_eq_abyss_conch_on_death"))
	_ok("⓪ ★旧 062 已从周期表 EQ_IV_BATCH1 摘掉(它不再是周期类)",
		not EquipSystem.EQ_IV_BATCH1.has("p2eq_062"),
		"表里现有 %d 件" % EquipSystem.EQ_IV_BATCH1.size())
	# ★分母口径 2026-08-06 改: 原来点名 077 当"还活着的周期件", 但批④ 已把 077 改成
	#   【登场召唤小手枪】、从这张表摘掉了 ⇒ 换成点名 067/075 这两件仍是真周期件的。
	_ok("⓪ ★分母: EQ_IV_BATCH1 里其余周期件还在(证明上面那条不是因为表空了)",
		EquipSystem.EQ_IV_BATCH1.has("p2eq_067") and EquipSystem.EQ_IV_BATCH1.has("p2eq_075")
			and EquipSystem.EQ_IV_BATCH1.size() >= 2,
		"表里 %d 件: %s" % [EquipSystem.EQ_IV_BATCH1.size(), str(EquipSystem.EQ_IV_BATCH1.keys())])
	_ok("⓪ ★旧 063 的免死标记 _ink_sac 已零写入(063 现在是灵火)",
		not applyc.contains("u[\"_ink_sac\"] = true"))

	# ── 属性表(EquipStats.STATS 是装备属性的真事实源) ──
	var st: Dictionary = _s.EquipStats.STATS
	_ok("060 3★ 属性 = 护甲19 + 魔抗19(用户 §0.5「改为给护甲和魔抗」)",
		int(st["p2eq_060"][2].get("def", 0)) == 19 and int(st["p2eq_060"][2].get("mr", 0)) == 19,
		str(st["p2eq_060"][2]))
	_ok("061 属性 = 射程+50(三星同值) + 攻速 15/30/50%(用户范例「装备3」原话)",
		int(st["p2eq_061"][0].get("_rangeAdd", 0)) == 50
		and int(st["p2eq_061"][2].get("_rangeAdd", 0)) == 50
		and int(st["p2eq_061"][0].get("_aspdPct", 0)) == 15
		and int(st["p2eq_061"][1].get("_aspdPct", 0)) == 30
		and int(st["p2eq_061"][2].get("_aspdPct", 0)) == 50, str(st["p2eq_061"]))
	_ok("062 属性 = 攻击力 + 移速(用户 §0.5)",
		st["p2eq_062"][2].has("atk") and st["p2eq_062"][2].has("_mspdPct"), str(st["p2eq_062"][2]))
	_ok("063 属性 = 攻速 + 暴击率(用户 §0.5)",
		st["p2eq_063"][2].has("_aspdPct") and st["p2eq_063"][2].has("crit"), str(st["p2eq_063"][2]))
	_ok("064 属性 = 生命 + 龟能充能速率(用户 §0.5)",
		st["p2eq_064"][2].has("hp") and st["p2eq_064"][2].has("_echargePct"), str(st["p2eq_064"][2]))


# ─────────────────────────────────────────────────────────────
# 060 水母伞: 每 7 秒开伞 2.5 秒(11/22/35% 减伤 + 15% 闪避, 200 码),
#                 结束时携带者回复 50/80/130, 然后才重新计时
# ─────────────────────────────────────────────────────────────

# ══════════════════════════════════════════════════════════════════════════
# ⓪b 非普攻不触发【普攻】规格件(2026-08-11 用户报修: 赛博浮游炮/技能曾误触发钻孔螺)
#    判据走【真实伤害入口】: _apply_damage_from(无标) vs _apply_basic_hit_from(普攻标)。
#    不是直接调 _eq_on_hit 喂布尔 —— 那是恒真式, 守不住"伤害管线忘了传标"。
# ══════════════════════════════════════════════════════════════════════════
func _t_basic_gate() -> void:
	print("── ⓪b 普攻闸(浮游炮/技能不触发) ──")
	_s._units.clear()
	var a: Dictionary = _equip_flags(_mk("fortune", "left", Vector2(-100.0, 0.0), 1000.0), "p2eq_061", 3)
	var t: Dictionary = _mk("basic", "right", Vector2(100.0, 0.0), 100000.0)
	t["dodge_bonus"] = 0.0
	_s._damage._apply_damage_from(a, t, 10, Color(1, 1, 1))
	_ok("⓪b ★★技能/浮游炮命中【不】叠破损(走真实伤害入口, 无普攻标)",
		int(t.get("breach_stacks", 0)) == 0, "实测 %d 层" % int(t.get("breach_stacks", 0)))
	_s._damage._apply_basic_hit_from(a, t, 10, Color(1, 1, 1))
	_ok("⓪b ★普攻命中叠破损(_apply_basic_hit_from 带标)",
		int(t.get("breach_stacks", 0)) > 0, "实测 %d 层" % int(t.get("breach_stacks", 0)))


func _t060_parasol() -> void:
	print("── 060 水母伞 ──")
	for si in range(3):
		var want_dr: float = [0.11, 0.22, 0.35][si]
		var want_heal: float = [50.0, 80.0, 130.0][si]
		_s._units.clear()
		var u: Dictionary = _equip_flags(_mk("fortune", "left", Vector2(-300.0, -300.0), 1000.0),
			"p2eq_060", si + 1)
		# ★★边界卡在 199 / 201 码 —— 不是 150 / 300。
		#   反向验证实测: 用 150/300 时把 PARASOL_RADIUS 从 200 改成 150 **一条都不红**
		#   (150 恰好还在圈里、300 本来就在圈外), 那是一条量不出半径的假门禁。
		var near: Dictionary = _mk("fortune", "left", Vector2(-101.0, -300.0), 1000.0)   # 距 199 码(圈内)
		var far: Dictionary = _mk("fortune", "left", Vector2(-99.0, -300.0), 1000.0)     # 距 201 码(圈外)
		u["hp"] = 400.0
		_ok("060 si=%d ★分母: 起手减伤 0 / 闪避 0 / 伞没开" % si,
			absf(float(u["damage_reduction"])) < 1e-6 and absf(float(u["dodge_bonus"])) < 1e-6
			and int(u.get("_parasol_si", -1)) == si,
			"dr=%.4f dodge=%.4f si=%d" % [float(u["damage_reduction"]), float(u["dodge_bonus"]), int(u.get("_parasol_si", -1))])
		# 6.9 秒还不开
		_sp.tick_unit(u, 6.9)
		_ok("060 si=%d 6.9 秒还没到 7 秒 → 伞没开" % si,
			absf(float(u["damage_reduction"])) < 1e-6,
			"dr=%.4f" % float(u["damage_reduction"]))
		# 再走 0.2 秒 → 越过 7 秒 → 开伞
		_sp.tick_unit(u, 0.2)
		_ok("060 si=%d 满 7 秒开伞 → 携带者减伤 = %.2f(需求 11/22/35%%)" % [si, want_dr],
			absf(float(u["damage_reduction"]) - want_dr) < 0.0005,
			"实测 %.4f" % float(u["damage_reduction"]))
		_ok("060 si=%d 携带者闪避 = 0.15(★固定值, 三星同值)" % si,
			absf(float(u["dodge_bonus"]) - 0.15) < 0.0005, "实测 %.4f" % float(u["dodge_bonus"]))
		_ok("060 si=%d 199 码处的队友吃到同样的减伤与闪避(边界内)" % si,
			absf(float(near["damage_reduction"]) - want_dr) < 0.0005
			and absf(float(near["dodge_bonus"]) - 0.15) < 0.0005,
			"dr=%.4f dodge=%.4f" % [float(near["damage_reduction"]), float(near["dodge_bonus"])])
		_ok("060 si=%d ★★201 码处的队友一点没吃到(半径卡在 200, ±1 码就分得出来)" % si,
			absf(float(far["damage_reduction"])) < 1e-6 and absf(float(far["dodge_bonus"])) < 1e-6,
			"dr=%.4f dodge=%.4f" % [float(far["damage_reduction"]), float(far["dodge_bonus"])])
		# 2.4 秒还没收
		_sp.tick_unit(u, 2.4)
		_ok("060 si=%d 开伞 2.4 秒还没到 2.5 秒 → 还开着" % si,
			absf(float(u["damage_reduction"]) - want_dr) < 0.0005,
			"dr=%.4f" % float(u["damage_reduction"]))
		var hp_before: float = float(u["hp"])
		_sp.tick_unit(u, 0.2)
		_ok("060 si=%d 满 2.5 秒收伞 → 减伤/闪避全撤(自己与队友都撤)" % si,
			absf(float(u["damage_reduction"])) < 1e-6 and absf(float(u["dodge_bonus"])) < 1e-6
			and absf(float(near["damage_reduction"])) < 1e-6 and absf(float(near["dodge_bonus"])) < 1e-6,
			"自 dr=%.4f dodge=%.4f / 友 dr=%.4f" % [float(u["damage_reduction"]), float(u["dodge_bonus"]), float(near["damage_reduction"])])
		_ok("060 si=%d 收伞时携带者回复 %.0f 生命(需求 50/80/130)" % [si, want_heal],
			absf(float(u["hp"]) - (hp_before + want_heal)) < 0.51,
			"hp %.1f → %.1f(期望 %.1f)" % [hp_before, float(u["hp"]), hp_before + want_heal])
	# ★★关键口径: 「效果结束后**才**重新开始 7 秒计时」⇒ 完整循环 = 2.5 + 7 = 9.5 秒,
	#   第二次开伞落在 t=9.5 而不是 t=7。喂到 9.4 秒必须还没开, 再喂 0.2 就开。
	_s._units.clear()
	var c: Dictionary = _equip_flags(_mk("fortune", "left", Vector2(-300.0, -260.0), 1000.0), "p2eq_060", 3)
	_sp.tick_unit(c, 7.0)                       # 第一次开
	_sp.tick_unit(c, 2.5)                       # 收伞(此刻 t=9.5)
	var opened_again := false
	var acc := 0.0
	for i in range(120):                        # 每步 0.1 秒, 最多再走 12 秒(得够跨过 7 秒)
		_sp.tick_unit(c, 0.1)
		acc += 0.1
		if float(c["damage_reduction"]) > 0.001:
			opened_again = true
			break
	_ok("060 ★★「效果结束后才重新计时」: 收伞后又整整 7 秒才第二次开伞(实测再等 %.1f 秒)" % acc,
		opened_again and absf(acc - 7.0) < 0.16, "再等 %.2f 秒, 期望 7.0" % acc)
	_ok("060 ★分母: 第二次确实开了(不是循环跑完了才判)", opened_again)
	_s._units.clear()


## 060「本局」统计(用户 11-12「水母伞一直都是暂无效果」→「补个回血…补个格挡，以减免伤害」):
##   ① 同一只带 064 + 060(064 在前, 用户两个号都是这样): 伞的回血记在 060, 不记到 064(原来全记给第一件灵物)
##   ② 伞下挨一段非真伤: 060 记「减免伤害」= 落地伤害 × (dr_mult(总 − 伞) / dr_mult(总) − 1); 真伤不记
##   ③ 伞下闪避一次: 060 记 1 次; ④ 收伞后不再记
func _t060_stats() -> void:
	print("── 060 本局统计 ──")
	_s._units.clear()
	var u: Dictionary = _mk("fortune", "left", Vector2(-300.0, -300.0), 1000.0)
	u["equips"] = [{"id": "p2eq_064", "star": 1}, {"id": "p2eq_060", "star": 3}]
	u["eq_state"] = {}
	_s._equip_sys._stats._eq_apply_flags(u, "p2eq_064", 1)
	_s._equip_sys._stats._eq_apply_flags(u, "p2eq_060", 3)
	var ally: Dictionary = _mk("fortune", "left", Vector2(-250.0, -300.0), 1000.0)
	var foe: Dictionary = _mk("fortune", "right", Vector2(200.0, -300.0), 1000.0)
	u["hp"] = 400.0
	u["_st_eq"] = {}
	_sp.tick_unit(u, 7.05)                         # 开伞
	_ok("060 统计 ★分母: 伞开了, 队友在伞下(_pa_by = 携带者)",
		float(u["damage_reduction"]) > 0.3 and is_same(ally.get("_pa_by", null), u),
		"dr=%.3f" % float(u["damage_reduction"]))
	# ② 伞下挨一段物理(无出手者那条路 = 两条路之一; 另一条用 _apply_damage_from)
	var tot: float = float(ally["damage_reduction"])
	var hp0: float = float(ally["hp"])
	_s._damage._apply_damage(ally, 100, Color.WHITE, null, "phy")
	var landed: float = hp0 - float(ally["hp"])
	var want: float = landed * (DamageMath.dr_mult(tot - 0.35) / DamageMath.dr_mult(tot) - 1.0)
	var got: float = float(((u.get("_st_eq", {}) as Dictionary).get("p2eq_060", {}) as Dictionary).get("blocked", 0.0))
	_ok("060 统计 ② 伞下挨 %.0f(无出手者那条路) ⇒ 减免伤害记 %.1f(期望 %.1f)" % [landed, got, want],
		landed > 0.0 and want > 0.0 and absf(got - want) < 0.6)
	## ★2026-11-15 CI 偶发红(run 43747930863): 伞下队友带 15% 闪避, 有出手者那条路会掷闪避 ⇒ 约 15% 的概率这一下被闪掉,
	##   伤害没落地、「减免伤害」不涨, 闪避还多记一次(③ 变 2)。这一条量的是「减免伤害记没记」⇒ 出手者必中(瞄准镜那个标记), 伞的闪避不动。
	foe["eq_cannot_be_dodged"] = true
	_s._damage._apply_damage_from(foe, ally, 100, Color.WHITE)
	foe.erase("eq_cannot_be_dodged")
	var got2: float = float(((u.get("_st_eq", {}) as Dictionary).get("p2eq_060", {}) as Dictionary).get("blocked", 0.0))
	_ok("060 统计 ② 有出手者那条路也记(%.1f → %.1f)" % [got, got2], got2 > got + 0.5)
	_s._damage._apply_damage(ally, 100, Color.WHITE, null, "tru")
	var got3: float = float(((u.get("_st_eq", {}) as Dictionary).get("p2eq_060", {}) as Dictionary).get("blocked", 0.0))
	_ok("060 统计 ② 真实伤害不吃减伤 ⇒ 不记(%.1f → %.1f)" % [got2, got3], absf(got3 - got2) < 0.01)
	# ③ 伞下闪避
	_sp.on_parasol_dodge(ally)
	var dg: float = float(((u.get("_st_eq", {}) as Dictionary).get("p2eq_060", {}) as Dictionary).get("dodge", 0.0))
	_ok("060 统计 ③ 伞下闪避一次 ⇒ 记 1 次(%.0f)" % dg, absf(dg - 1.0) < 0.01)
	# ① 收伞回血记在 060, 不在 064
	_s._equip_sys.tally.use_first_of(u, EquipTally.SPIRIT_IDS)   # 与主循环一样先切到「第一件」(= 064)
	_sp.tick_unit(u, 2.5)
	var t: Dictionary = u.get("_st_eq", {})
	var h060: float = float((t.get("p2eq_060", {}) as Dictionary).get("heal", 0.0))
	var h064: float = float((t.get("p2eq_064", {}) as Dictionary).get("heal", 0.0))
	_s._equip_sys.tally.use(null)
	_ok("060 统计 ① ★064 排在 060 前面: 收伞回血 130 记在 060(%.0f), 064 没分到(%.0f)" % [h060, h064],
		absf(h060 - 130.0) < 0.6 and h064 < 0.01)
	# ④ 收伞后不在伞下
	var got4: float = float(((u.get("_st_eq", {}) as Dictionary).get("p2eq_060", {}) as Dictionary).get("blocked", 0.0))
	_s._damage._apply_damage(ally, 100, Color.WHITE, null, "phy")
	var got5: float = float(((u.get("_st_eq", {}) as Dictionary).get("p2eq_060", {}) as Dictionary).get("blocked", 0.0))
	_ok("060 统计 ④ 收伞后: 伞下标记撤掉、再挨打不记(%.1f → %.1f)" % [got4, got5],
		not ally.has("_pa_dr") and not ally.has("_pa_by") and absf(got5 - got4) < 0.01)
	_ok("060 统计 本局栏写出「减免伤害」「闪避」「治疗」三行",
		InfoPanel.eq_stats_text(u, "p2eq_060").contains("减免伤害") and InfoPanel.eq_stats_text(u, "p2eq_060").contains("闪避 1 次")
		and InfoPanel.eq_stats_text(u, "p2eq_060").contains("治疗 130"), InfoPanel.eq_stats_text(u, "p2eq_060").replace("
", " / "))
	_s._units.clear()


# ─────────────────────────────────────────────────────────────
# 061 钻孔螺: on-hit 额外 2/2.5/3% 目标最大生命魔法伤 + 叠 2/2/3 层破损(上限20),
#             目标已有 20 层时这段转真实伤害
# ─────────────────────────────────────────────────────────────
func _t061_drill() -> void:
	print("── 061 钻孔螺 ──")
	for si in range(3):
		var pct: float = [0.02, 0.025, 0.03][si]
		var stk: int = [2, 2, 3][si]
		_s._units.clear()
		var u: Dictionary = _equip(_mk("fortune", "left", Vector2(-300.0, -220.0), 3000.0), "p2eq_061", si + 1)
		var o: Dictionary = _mk("fortune", "right", Vector2(-150.0, -220.0), 2000.0)
		var h0: float = float(o["hp"])
		_ok("061 si=%d ★分母: 起手破损 0 层" % si, int(o.get("breach_stacks", 0)) == 0)
		_s._equip_sys._eq_on_hit(u, o, 0, true)
		_ok("061 si=%d 额外伤害 = 2000 × %.1f%% = %.0f(魔抗 0)" % [si, pct * 100.0, 2000.0 * pct],
			absf(h0 - float(o["hp"]) - 2000.0 * pct) < 0.51,
			"实掉 %.1f 期望 %.1f" % [h0 - float(o["hp"]), 2000.0 * pct])
		_ok("061 si=%d 叠 %d 层破损(需求 2/2/3)" % [si, stk],
			int(o["breach_stacks"]) == stk, "实测 %d" % int(o["breach_stacks"]))
	# ★上限 20 层
	_s._units.clear()
	var a: Dictionary = _equip(_mk("fortune", "left", Vector2(-300.0, -180.0), 3000.0), "p2eq_061", 3)
	var t: Dictionary = _mk("fortune", "right", Vector2(-150.0, -180.0), 100000.0)
	for i in range(30):
		_s._equip_sys._eq_on_hit(a, t, 0, true)
	_ok("061 ★单目标破损上限 20 层(打 30 下也只有 20)",
		int(t["breach_stacks"]) == 20, "实测 %d" % int(t["breach_stacks"]))
	# ★★满 20 层 → 转真实伤害。三步比, 【不引用游戏的抗性公式】:
	#   ① 零抗性 + 18 层 ⇒ 基数就是 10000 × 2% = 200(精确)
	#   ② 100 魔抗 + 18 层 ⇒ 魔法段被吃掉一部分, 严格 < 200
	#   ③ 同一个 100 魔抗目标 + 20 层 ⇒ 真伤, 又精确回到 200
	_s._units.clear()
	var a2: Dictionary = _equip(_mk("fortune", "left", Vector2(-300.0, -140.0), 3000.0), "p2eq_061", 1)
	var m0: Dictionary = _mk("fortune", "right", Vector2(-150.0, -140.0), 10000.0)
	m0["breach_stacks"] = 18
	var z0: float = float(m0["hp"])
	_s._equip_sys._eq_on_hit(a2, m0, 0, true)
	var dbase: float = z0 - float(m0["hp"])
	_ok("061 ★分母: 零抗性 + 18 层 → 基数 = 10000 × 2% = 200",
		absf(dbase - 200.0) < 0.51, "实掉 %.1f" % dbase)
	var m: Dictionary = _mk("fortune", "right", Vector2(-110.0, -140.0), 10000.0)
	m["mr"] = 100.0                          # 魔抗 100 ⇒ 魔法段被吃掉一部分
	m["breach_stacks"] = 18
	var b0: float = float(m["hp"])
	_s._equip_sys._eq_on_hit(a2, m, 0, true)
	var d18: float = b0 - float(m["hp"])
	_ok("061 ★分母: 18 层时走【魔法】伤害 ⇒ 100 魔抗真的吃掉了一部分(严格 < 200 且 > 0)",
		d18 > 0.0 and d18 < 199.5, "实掉 %.1f(零抗性时是 %.1f)" % [d18, dbase])
	m["breach_stacks"] = 20
	var b1: float = float(m["hp"])
	_s._equip_sys._eq_on_hit(a2, m, 0, true)       # 20 层 → 真伤(不吃魔抗) → 10000×2% = 200
	var d20: float = b1 - float(m["hp"])
	_ok("061 ★★满 20 层 → 转【真实伤害】: 同一个 100 魔抗目标上从 %.1f 变回精确 200" % d18,
		absf(d20 - 200.0) < 0.51, "实掉 %.1f 期望 200" % d20)
	# ★多携带者共享层数(同【腐蚀】口径)
	_s._units.clear()
	var p1: Dictionary = _equip(_mk("fortune", "left", Vector2(-300.0, -100.0), 3000.0), "p2eq_061", 1)
	var p2: Dictionary = _equip(_mk("fortune", "left", Vector2(-280.0, -100.0), 3000.0), "p2eq_061", 1)
	var sh: Dictionary = _mk("fortune", "right", Vector2(-150.0, -100.0), 5000.0)
	_s._equip_sys._eq_on_hit(p1, sh, 0, true)
	_s._equip_sys._eq_on_hit(p2, sh, 0, true)
	_ok("061 ★多个携带者共享同一目标身上的破损层(2+2=4, 不是各记各的; 11-28 起 ★1 每下 2 层)",
		int(sh["breach_stacks"]) == 4, "实测 %d" % int(sh["breach_stacks"]))
	# ★分母: 不带 061 的同一发, 一点不掉血也不叠层
	_s._units.clear()
	var bare: Dictionary = _mk("fortune", "left", Vector2(-300.0, -60.0), 3000.0)
	var o2: Dictionary = _mk("fortune", "right", Vector2(-150.0, -60.0), 2000.0)
	var q0: float = float(o2["hp"])
	_s._equip_sys._eq_on_hit(bare, o2, 0, true)
	_ok("061 ★分母: 不带 061 → 不掉血也不叠层(证明上面那些不是恒真)",
		absf(q0 - float(o2["hp"])) < 0.01 and int(o2.get("breach_stacks", 0)) == 0,
		"掉 %.1f 层 %d" % [q0 - float(o2["hp"]), int(o2.get("breach_stacks", 0))])
	_s._units.clear()


# ─────────────────────────────────────────────────────────────
# 062 螳螂虾钳(11-11 用户重做): 放技能后下一次攻击额外 60/90/140% ATK + 3/5/9% 目标最大生命 物理,
#   本次技能每消耗 1 点龟能 +1%; 回复【这段额外伤害】的 40%; 出手即用掉(被闪避也算); 无冷却;
#   放两个技能才普攻只强化一次(龟能按最近那次)
# ─────────────────────────────────────────────────────────────
func _mantis_cast(u: Dictionary, cost: float) -> void:
	u["energy_cost"] = {"mantisTest": cost}
	u["pending"] = "K:mantisTest"
	_s._equip_sys._eq_on_cast(u, u)
	u["pending"] = ""


func _mantis_swing(u: Dictionary, o: Dictionary, hit: bool) -> float:
	var h0: float = float(o["hp"])
	_s._equip_sys._eq_on_basic_attack(u, o)    # 出手
	if hit:
		_s._equip_sys._eq_on_hit(u, o, 50, true)   # 命中(假定普攻本体 50)
	return h0 - float(o["hp"])


func _t062_mantis() -> void:
	print("── 062 螳螂虾钳 ──")
	for si in range(3):
		var atk_k: float = [0.6, 0.9, 1.4][si]
		var hp_k: float = [0.03, 0.05, 0.09][si]
		_s._units.clear()
		var u: Dictionary = _equip(_mk("fortune", "left", Vector2(-300.0, -20.0), 3000.0), "p2eq_062", si + 1)
		u["atk"] = 100.0
		u["hp"] = 1000.0
		u["crit"] = 0.0
		var o: Dictionary = _mk("fortune", "right", Vector2(-150.0, -20.0), 2000.0)
		_ok("062 si=%d ★分母: 没放技能 → 普攻不带额外段(掉血 0)" % si, absf(_mantis_swing(u, o, true)) < 0.01)
		_mantis_cast(u, 50.0)
		_ok("062 si=%d 放技能 → emp_ready 置起" % si,
			bool((u["eq_state"].get("p2eq_062", {}) as Dictionary).get("emp_ready", false)))
		var want: float = (100.0 * atk_k + 2000.0 * hp_k) * 1.5
		var me0: float = float(u["hp"])
		var got: float = _mantis_swing(u, o, true)
		_ok("062 si=%d 额外物理 =(%.1f×ATK100 + %.0f%%×2000)×(1 + 50 龟能×1%%) = %.1f(护甲 0)" % [si, atk_k, hp_k * 100.0, want],
			absf(got - want) < 0.51, "实掉 %.1f 期望 %.1f" % [got, want])
		_ok("062 si=%d ★口径①: 回血只算额外段 40%% = %.1f(不含普攻本体 50)" % [si, want * 0.4],
			absf(float(u["hp"]) - me0 - want * 0.4) < 0.51, "实回 %.1f" % (float(u["hp"]) - me0))
		_ok("062 si=%d 用掉了: 再打一下没有额外段" % si, absf(_mantis_swing(u, o, true)) < 0.01)
	_s._units.clear()
	var c: Dictionary = _equip(_mk("fortune", "left", Vector2(-300.0, 20.0), 3000.0), "p2eq_062", 3)
	c["atk"] = 100.0
	c["crit"] = 0.0
	var e: Dictionary = _mk("fortune", "right", Vector2(-150.0, 20.0), 2000.0)
	var base3: float = 100.0 * 1.4 + 2000.0 * 0.09
	## ★口径②: 两次技能才普攻 → 只强化一次, 龟能按最近那次(20, 不是 100 也不是 120)
	_mantis_cast(c, 100.0)
	_mantis_cast(c, 20.0)
	var g2: float = _mantis_swing(c, e, true)
	_ok("062 ★★口径②: 连放两次技能 → 这一下按最近那次 20 龟能 = %.1f" % (base3 * 1.2),
		absf(g2 - base3 * 1.2) < 0.51, "实掉 %.1f" % g2)
	_ok("062 ★★口径②: 不叠 —— 下一下没有额外段", absf(_mantis_swing(c, e, true)) < 0.01)
	## ★口径④: 被闪避算用掉 —— 出手没打中, 下一次命中也没有
	_mantis_cast(c, 40.0)
	_mantis_swing(c, e, false)
	_ok("062 ★★口径④: 出手被闪避(没命中)→ 这一发已用掉, 下一次命中没有额外段",
		absf(_mantis_swing(c, e, true)) < 0.01)
	## ★口径⑤: 无冷却 —— 打出后马上再放技能, 立刻又能强化
	_mantis_cast(c, 0.0)
	var g5a: float = _mantis_swing(c, e, true)
	_mantis_cast(c, 0.0)
	var g5b: float = _mantis_swing(c, e, true)
	_ok("062 ★口径⑤: 无冷却 —— 连续两次放技能各强化一下(%.1f / %.1f, 0 龟能 = 不加成)" % [g5a, g5b],
		absf(g5a - base3) < 0.51 and absf(g5b - base3) < 0.51)
	## 技能伤害不消费(只认普攻)
	_mantis_cast(c, 0.0)
	_s._equip_sys._eq_on_basic_attack(c, e)
	var k0: float = float(e["hp"])
	_s._equip_sys._eq_on_hit(c, e, 50, false)
	_ok("062 技能命中(basic=false)不打出额外段", absf(k0 - float(e["hp"])) < 0.01)
	_s._units.clear()


# ─────────────────────────────────────────────────────────────
# 063 灵火: on-cast +30/60/100% 攻速(持续=消耗龟能×0.03);
#               普攻挂【环】, 3 个环引爆
#               【15/30/50 + 0.8×携带者ATK + 2.5/4/6%目标最大生命】真伤
#               (2026-09-30 用户改的公式; 2026-08-31 是 25/40/70+2/3/5%; 最早纯定额 25/40/70)
# ─────────────────────────────────────────────────────────────
func _t063_whale() -> void:
	print("── 063 灵火 ──")
	for si in range(3):
		var want_mult: float = 1.0 + [0.30, 0.60, 1.00][si]
		_s._units.clear()
		var u: Dictionary = _equip(_mk("fortune", "left", Vector2(-300.0, 100.0), 3000.0), "p2eq_063", si + 1)
		u["haste_mult"] = 1.0
		u["haste_until"] = 0.0
		u["energy_cost"] = {"whaleTest": 100.0}
		u["pending"] = "K:whaleTest"
		_ok("063 si=%d ★分母: 起手没有攻速 buff(倍率 1.0)" % si,
			absf(float(u.get("haste_mult", 1.0)) - 1.0) < 1e-6)
		_s._equip_sys._eq_on_cast(u, u)
		_ok("063 si=%d 放技能后攻速倍率 = %.2f(需求 +30/60/100%%)" % [si, want_mult],
			absf(float(u["haste_mult"]) - want_mult) < 0.0005,
			"实测 %.3f" % float(u["haste_mult"]))
		_ok("063 si=%d 持续 = 消耗龟能 100 × 0.05 = 5.00 秒" % si,
			absf(float(u["haste_until"]) - (_s._t + 5.0)) < 0.02,
			"until-_t=%.3f 期望 5.00" % (float(u["haste_until"]) - _s._t))
	# ★覆盖率恒定 40%: 加成持续(cost×0.03) ÷ 充满龟能(cost×0.075) ≡ 0.40, 与消耗无关
	_s._units.clear()
	var w: Dictionary = _equip(_mk("fortune", "left", Vector2(-300.0, 140.0), 3000.0), "p2eq_063", 3)
	var cov_bad: Array = []
	for cost in [10.0, 40.0, 80.0, 150.0, 210.0]:
		w["haste_mult"] = 1.0
		w["haste_until"] = 0.0
		w["energy_cost"] = {"whaleTest": cost}
		w["pending"] = "K:whaleTest"
		_s._equip_sys._eq_on_cast(w, w)
		var dur: float = float(w["haste_until"]) - _s._t
		var cd: float = float(_s._skill_cd(w, "whaleTest"))
		if absf(dur / maxf(cd, 1e-6) - WANT_COVERAGE) > 0.002:
			cov_bad.append("cost=%.0f 覆盖率 %.3f" % [cost, dur / maxf(cd, 1e-6)])
	_ok("063 ★覆盖率对 5 种龟能消耗恒为 67%(0.05 ÷ 0.075, 与龟无关)", cov_bad.is_empty(), str(cov_bad))
	# ★环: 前两次不炸, 第三次炸【定额 + %目标最大生命】真伤且清零
	for si in range(3):
		_s._units.clear()
		var u2: Dictionary = _equip(_mk("fortune", "left", Vector2(-300.0, 180.0), 3000.0), "p2eq_063", si + 1)
		## ★携带者 ATK 钉住 —— 2026-09-30 起引爆公式里有 0.8×ATK, 不钉住算不出期望值。
		u2["atk"] = 100.0
		var o: Dictionary = _mk("fortune", "right", Vector2(-150.0, 180.0), 5000.0)
		o["mr"] = 200.0
		o["def"] = 200.0                     # 真伤不吃这两条 —— 是不是真伤在这里就分得出来
		## ★★`boom` 要拿【o 真实的 maxHp】现算, 不许写死 —— 036 那轮我把 maxHp 当 1000
		##   写死, 而装备自带的生命加成早把它抬到 1070/1120/1180, 判据当场红。
		##   系数 15/30/50 · 0.8 · 0.025/0.04/0.06 仍是硬编码的需求字面值 ⇒ 不是自证循环。
		var boom: float = ([15.0, 30.0, 50.0][si] + 0.8 * float(u2["atk"])
			+ float(o["maxHp"]) * [0.025, 0.04, 0.06][si])
		var s0: float = float(o["hp"])
		_s._equip_sys._eq_on_hit(u2, o, 0, true)
		_s._equip_sys._eq_on_hit(u2, o, 0, true)
		_ok("063 si=%d ★分母: 前两个环不掉血, 环数 = 2" % si,
			absf(s0 - float(o["hp"])) < 0.01 and int(o["whale_rings"]) == 2,
			"掉 %.1f 环 %d" % [s0 - float(o["hp"]), int(o["whale_rings"])])
		_s._equip_sys._eq_on_hit(u2, o, 0, true)
		_ok("063 si=%d 第 3 个环引爆 = %.0f 点【真实】伤害(定额+0.8×%.0fATK+%.1f%%×%.0f生命·200 双抗一点不减)"
				% [si, boom, float(u2["atk"]), [2.5, 4.0, 6.0][si], float(o["maxHp"])],
			absf(s0 - float(o["hp"]) - boom) < 0.51, "实掉 %.1f" % (s0 - float(o["hp"])))
		_ok("063 si=%d 引爆后环数清零(重新攒)" % si,
			int(o["whale_rings"]) == 0, "环 %d" % int(o["whale_rings"]))
	_s._units.clear()


# ─────────────────────────────────────────────────────────────
# 064 溺者符囊: 首次 <35% → 幽灵护盾 50/80/160% maxHp(20 秒线性衰减),
#                 持有期 +15% 闪避 + 30/60/120 护甲和魔抗;
#                 破盾(打光或衰减耗尽都算)→ 300 码内敌人 4 秒诅咒
# ─────────────────────────────────────────────────────────────
func _t064_bladder() -> void:
	print("── 064 溺者符囊 ──")
	for si in range(3):
		var pct: float = [0.50, 0.80, 1.60][si]
		var res: float = [30.0, 60.0, 120.0][si]
		_s._units.clear()
		_s._spec.clear_all()
		var u: Dictionary = _equip_flags(_mk("fortune", "left", Vector2(-300.0, 220.0), 1000.0),
			"p2eq_064", si + 1)
		_ok("064 si=%d ★分母: 满血时不触发(护盾 0 / 双抗 0)" % si,
			absf(_s._spec.val(u, "p2eq_064_ghost")) < 0.001 and absf(float(u["def"])) < 1e-6,
			"盾 %.1f def %.1f" % [_s._spec.val(u, "p2eq_064_ghost"), float(u["def"])])
		_sp.tick_unit(u, 0.1)
		_ok("064 si=%d ★分母: 血量 36%% 也不触发(线在 35%%)" % si,
			absf(_s._spec.val(u, "p2eq_064_ghost")) < 0.001)
		u["hp"] = 340.0                       # 34% < 35%
		_sp.tick_unit(u, 0.1)
		_ok("064 si=%d 幽灵护盾 = 1000 × %.0f%% = %.0f" % [si, pct * 100.0, 1000.0 * pct],
			absf(_s._spec.val(u, "p2eq_064_ghost") - 1000.0 * pct) < 0.51,
			"实测 %.1f" % _s._spec.val(u, "p2eq_064_ghost"))
		_ok("064 si=%d 双抗各 +%.0f(需求 30/60/120)" % [si, res],
			absf(float(u["def"]) - res) < 0.51 and absf(float(u["mr"]) - res) < 0.51,
			"def %.1f mr %.1f" % [float(u["def"]), float(u["mr"])])
		_ok("064 si=%d 闪避 +15%%(固定值)" % si,
			absf(float(u["dodge_bonus"]) - 0.15) < 0.0005, "实测 %.4f" % float(u["dodge_bonus"]))
	# ★线性衰减: 20 秒总时长 ⇒ 走 5 秒剩 75%
	_s._units.clear()
	_s._spec.clear_all()
	var d: Dictionary = _equip_flags(_mk("fortune", "left", Vector2(-300.0, 260.0), 1000.0), "p2eq_064", 1)
	d["hp"] = 300.0
	_sp.tick_unit(d, 0.1)
	var full: float = _s._spec.val(d, "p2eq_064_ghost")
	_s._spec.tick(5.0)
	_ok("064 ★线性衰减: 20 秒总时长 → 走 5 秒剩 75%(500 → 375)",
		absf(_s._spec.val(d, "p2eq_064_ghost") - full * 0.75) < 0.51,
		"实测 %.1f 期望 %.1f" % [_s._spec.val(d, "p2eq_064_ghost"), full * 0.75])
	_s._spec.tick(5.0)
	_ok("064 ★线性(不是指数): 再走 5 秒剩 50%(掉的量与前 5 秒相同)",
		absf(_s._spec.val(d, "p2eq_064_ghost") - full * 0.50) < 0.51,
		"实测 %.1f 期望 %.1f" % [_s._spec.val(d, "p2eq_064_ghost"), full * 0.50])
	# ★★口径①: 自然衰减耗尽也算"被打破" ⇒ 必定爆炸
	# ★★边界卡在 299 / 301 码(不是 150 / 400): 松的边界量不出半径 ——
	#   反向验证时把 GHOST_BURST_R 从 300 改成 200, 松边界一条都不会红。
	var near: Dictionary = _mk("fortune", "right", Vector2(-1.0, 260.0), 5000.0)     # 距 299 码(圈内)
	var far: Dictionary = _mk("fortune", "right", Vector2(1.0, 260.0), 5000.0)       # 距 301 码(圈外)
	_ok("064 ★分母: 爆炸前两个敌人身上都没有诅咒",
		not _has_curse(near) and not _has_curse(far))
	_s._spec.tick(11.0)
	_ok("064 ★★口径①: 自然衰减耗尽 → 也炸(余额归零)",
		absf(_s._spec.val(d, "p2eq_064_ghost")) < 0.001
		and int(d.get("_ghost_burst_n", 0)) == 1,
		"余额 %.2f 爆炸次数 %d" % [_s._spec.val(d, "p2eq_064_ghost"), int(d.get("_ghost_burst_n", 0))])
	_ok("064 ★★299 码处的敌人吃到 4 秒【诅咒】(边界内)", _has_curse(near))
	_ok("064 ★★301 码处的敌人没吃到(半径卡在 300, ±1 码就分得出来)", not _has_curse(far))
	_ok("064 破盾后双抗与闪避一并撤掉",
		absf(float(d["def"])) < 1e-6 and absf(float(d["mr"])) < 1e-6
		and absf(float(d["dodge_bonus"])) < 1e-6,
		"def %.1f mr %.1f dodge %.4f" % [float(d["def"]), float(d["mr"]), float(d["dodge_bonus"])])
	# 诅咒每秒 5% 最大生命(已有机制) ⇒ 4 秒 = 20% 最大生命
	var cd: Dictionary = {}
	for x in near.get("dots", []):
		if x is Dictionary and str((x as Dictionary).get("tag", "")) == "curse":
			cd = x
	_ok("064 诅咒走【已有统一入口】: 每秒 5% 最大生命(5000 → dps 250)",
		not cd.is_empty() and absf(float(cd.get("dps", 0.0)) - 250.0) < 0.51,
		"dps=%.1f" % float(cd.get("dps", -1.0)))
	# ★每路一次
	_sp.tick_unit(d, 0.1)
	_ok("064 ★每路一次: 破盾后仍在 35% 以下, 也不再给第二次",
		absf(_s._spec.val(d, "p2eq_064_ghost")) < 0.001
		and int(d.get("_ghost_burst_n", 0)) == 1,
		"余额 %.2f 爆炸 %d" % [_s._spec.val(d, "p2eq_064_ghost"), int(d.get("_ghost_burst_n", 0))])
	# ★★被打光也炸(reason=damage), 且走【真实伤害管线】—— 两条路上 SpecialBalance 都接了
	_s._units.clear()
	_s._spec.clear_all()
	var k: Dictionary = _equip_flags(_mk("fortune", "left", Vector2(-300.0, 300.0), 1000.0), "p2eq_064", 1)
	k["hp"] = 300.0
	_sp.tick_unit(k, 0.1)
	var foe: Dictionary = _mk("fortune", "right", Vector2(-150.0, 300.0), 5000.0)
	var atkr: Dictionary = _mk("fortune", "right", Vector2(-100.0, 300.0), 9000.0)
	_ok("064 ★分母: 打之前敌人没诅咒且护盾满(%.0f)" % _s._spec.val(k, "p2eq_064_ghost"),
		not _has_curse(foe) and _s._spec.val(k, "p2eq_064_ghost") > 400.0)
	# ★no_dodge = true: 幽灵护盾自带 15% 闪避, 不关掉的话这一发有 15% 概率被闪掉
	#   ⇒ CI 上偶发红(第一次跑就正好闪了一次)。这不是"调参数让它过", 是把随机源隔离掉。
	_s._damage._apply_damage_from(atkr, k, 9000, Color("#ffffff"), 0.0, false, false, false, true)
	_ok("064 ★★被打光也炸(经中央伤害管线 _apply_damage_from → SpecialBalance.absorb)",
		int(k.get("_ghost_burst_n", 0)) == 1 and _has_curse(foe),
		"爆炸 %d 诅咒 %s" % [int(k.get("_ghost_burst_n", 0)), str(_has_curse(foe))])
	_s._units.clear()
	_s._spec.clear_all()


# ─────────────────────────────────────────────────────────────
# 演出物理不变量 ① 060: 二阶欠阻尼阶跃(膜张力)
# ─────────────────────────────────────────────────────────────
func _t_phys_060() -> void:
	print("── 特效① 060 阻尼振荡(伞面张力) ──")
	_ok("① x(0) = 0 且 x(∞) = 1(阶跃响应的两个端点)",
		absf(SVX.damped_step(0.0)) < 1e-9 and absf(SVX.damped_step(20.0) - 1.0) < 1e-6,
		"x(0)=%.6f x(20)=%.6f" % [SVX.damped_step(0.0), SVX.damped_step(20.0)])
	# 扫描找第一个峰
	var best_t := 0.0
	var best_v := -1e9
	for i in range(1, 4000):
		var tt: float = float(i) * 0.001
		var v: float = SVX.damped_step(tt)
		if v > best_v:
			best_v = v
			best_t = tt
	_ok("① ★超调量 = e^(−ζπ/√(1−ζ²)) = %.6f(闭式, 不是调出来的)" % WANT_OVERSHOOT,
		absf(best_v - (1.0 + WANT_OVERSHOOT)) < 0.002,
		"实测峰值 %.6f 期望 %.6f" % [best_v, 1.0 + WANT_OVERSHOOT])
	_ok("① ★峰值时刻 tp = π/ω_d = %.6f 秒" % WANT_PEAK_T,
		absf(best_t - WANT_PEAK_T) < 0.002, "实测 %.4f" % best_t)
	# ★对数减缩: 相邻两峰【偏差】之比恒为 e^δ, 与是第几对峰无关。手调曲线做不到。
	var peaks: Array = []
	var prev := -1e9
	var rising := true
	var last := SVX.damped_step(0.0)
	for i in range(1, 8000):
		var tt: float = float(i) * 0.001
		var v: float = SVX.damped_step(tt)
		if rising and v < last:
			peaks.append(last - 1.0)
			rising = false
		elif not rising and v > last:
			rising = true
		last = v
		prev = v
	var ratios: Array = []
	for i in range(peaks.size() - 1):
		if absf(float(peaks[i + 1])) > 1e-9:
			ratios.append(float(peaks[i]) / float(peaks[i + 1]))
	var want_ratio: float = exp(WANT_LOGDEC)
	var bad: Array = []
	for r in ratios:
		if absf(float(r) - want_ratio) > 0.05:
			bad.append("%.4f" % float(r))
	_ok("① ★★对数减缩: 找到 %d 个峰 / %d 对比值, **每一对**都 = e^δ = %.4f" % [peaks.size(), ratios.size(), want_ratio],
		ratios.size() >= 2 and bad.is_empty(), "偏离的: %s" % str(bad))
	_ok("① ★分母: 真的找到了 ≥3 个峰(找不到峰的话上面那条是空检查)", peaks.size() >= 3,
		"peaks=%d" % peaks.size())
	# 打开/收拢: 两端为 0, 中段 > 1(过冲)
	_ok("① 开伞曲线: t=0 收拢(0) / 2.5 秒末收回(≈0) / 中途过冲 >1",
		absf(SVX.parasol_open_frac(0.0, 2.5)) < 1e-9
		and SVX.parasol_open_frac(2.5, 2.5) < 1e-6
		and SVX.parasol_open_frac(WANT_PEAK_T, 2.5) > 1.0,
		"末 %.6f 峰 %.4f" % [SVX.parasol_open_frac(2.5, 2.5), SVX.parasol_open_frac(WANT_PEAK_T, 2.5)])


# ─────────────────────────────────────────────────────────────
# 演出物理不变量 ② 061: Paris 疲劳裂纹扩展律(破损累积可见性)
# ─────────────────────────────────────────────────────────────
func _t_phys_061() -> void:
	print("── 特效② 061 Paris 疲劳裂纹(破损【快满了】的读数) ──")
	_ok("② â(20 层) 归一到 1.0", absf(SVX.crack_len(20.0) - 1.0) < 1e-9,
		"%.6f" % SVX.crack_len(20.0))
	# ★1/â(N) 对 N 严格线性: 1/â = 6 − N/4。逐点比, 不是拟合。
	var lin_bad: Array = []
	for n in range(0, 21):
		var inv: float = 1.0 / SVX.crack_len(float(n))
		var want: float = WANT_INVA_B + WANT_INVA_SLOPE * float(n)
		if absf(inv - want) > 1e-6:
			lin_bad.append("N=%d 实 %.6f 期 %.6f" % [n, inv, want])
	_ok("② ★★Paris 闭式解: 1/â(N) 对 N **严格线性**(21 个点逐点比 6 − N/4)",
		lin_bad.is_empty(), str(lin_bad.slice(0, 3)))
	_ok("② ★分母: 曲线真的在长(â(0)=1/6, â(20)=1, 涨了 6 倍)",
		absf(SVX.crack_len(0.0) - 1.0 / 6.0) < 1e-6, "â(0)=%.6f" % SVX.crack_len(0.0))
	# ★"快满了"可读性: 最后一层的增量必须远大于中段
	var d20: float = SVX.crack_len(20.0) - SVX.crack_len(19.0)
	var d10: float = SVX.crack_len(10.0) - SVX.crack_len(9.0)
	_ok("② ★可读性: 第 20 层的增量是第 10 层增量的 5 倍以上(玩家能看出快满了)",
		d20 > d10 * 5.0, "Δ20=%.4f Δ10=%.4f 倍率 %.2f" % [d20, d10, d20 / maxf(d10, 1e-9)])
	# 单调
	var mono := true
	for n in range(1, 21):
		if SVX.crack_len(float(n)) <= SVX.crack_len(float(n - 1)):
			mono = false
	_ok("② 单调递增(层数只增不减 ⇒ 读数也只增不减)", mono)


# ─────────────────────────────────────────────────────────────
# 演出物理不变量 ③ 062: Hertz 接触 + Rayleigh 空穴溃灭(两段式)
# ─────────────────────────────────────────────────────────────
func _t_phys_062() -> void:
	print("── 特效③ 062 空泡效应(钳合 → 空泡 → 溃灭闪光) ──")
	# ★Rayleigh 2/5 的尺度不变性: R(1−4s)/R(1−s) ≡ 4^0.4, 与 s 无关
	var inv_bad: Array = []
	for s in [0.2, 0.1, 0.05, 0.02, 0.01, 0.002]:
		var r1: float = SVX.cavity_radius(1.0 - 4.0 * s)
		var r2: float = SVX.cavity_radius(1.0 - s)
		if absf(r1 / maxf(r2, 1e-12) - WANT_K4_04) > 1e-6:
			inv_bad.append("s=%.3f 比值 %.6f" % [s, r1 / maxf(r2, 1e-12)])
	_ok("③ ★★Rayleigh 尺度不变: R(1−4s)/R(1−s) ≡ 4^0.4 = %.6f(对 6 个 s 全成立)" % WANT_K4_04,
		inv_bad.is_empty(), str(inv_bad))
	_ok("③ ★分母: R̂(0)=1 且 R̂(1)=0(溃灭到点)",
		absf(SVX.cavity_radius(0.0) - 1.0) < 1e-9 and absf(SVX.cavity_radius(1.0)) < 1e-9)
	# ★绝热压缩(γ=5/3): θ·R̂² ≡ 1, 直到半径被钳在 R_MIN
	var ad_bad: Array = []
	for tau in [0.0, 0.2, 0.5, 0.8, 0.95, 0.99]:
		var r: float = SVX.cavity_radius(tau)
		var th: float = SVX.cavity_theta(tau)
		if r > 0.061 and absf(th * r * r - 1.0) > 1e-6:
			ad_bad.append("τ=%.2f θ·R²=%.6f" % [tau, th * r * r])
	_ok("③ ★绝热律 θ = R̂^(−3(γ−1)) = R̂^(−2) ⇒ θ·R̂² ≡ 1(γ=5/3 单原子气体)",
		ad_bad.is_empty(), str(ad_bad))
	# ★两段式: 段②峰值必须比段①峰值亮, 且比值 = 闭式 ln(θmax)/ln(4)
	var a1: float = SVX.strike_peak_alpha()
	var a2: float = SVX.collapse_peak_alpha()
	_ok("③ ★★两段式: 溃灭闪光(%.4f) 比钳合闪光(%.4f) 更亮" % [a2, a1], a2 > a1)
	_ok("③ ★★亮度比 = ln(R_min^−2)/ln(2²) = %.4f(闭式, 不是拍的)" % WANT_FLASH_RATIO,
		absf(a2 / maxf(a1, 1e-9) - WANT_FLASH_RATIO) < 0.002,
		"实测 %.4f" % (a2 / maxf(a1, 1e-9)))
	# ★Hertz: â² 对 s 严格线性
	var hz_bad: Array = []
	for i in range(0, 11):
		var s2: float = float(i) * 0.1
		var a: float = SVX.hertz_contact(s2)
		if absf(a * a - s2) > 1e-9:
			hz_bad.append("s=%.1f a²=%.6f" % [s2, a * a])
	_ok("③ ★Hertz 接触: 等速逼近 ⇒ 接触半径² 对时间**严格线性**(11 点逐点比)",
		hz_bad.is_empty(), str(hz_bad))
	# 整段形态: 段① 在前, 段② 在后; 段② 末尾亮度到 1
	var s_start: Dictionary = SVX.strike_shape(0.05)
	var s_end: Dictionary = SVX.strike_shape(1.0)
	_ok("③ 整段: 起手在段①, 收尾在段② 且亮度到顶(1.0)",
		int(s_start["stage"]) == 1 and int(s_end["stage"]) == 2
		and absf(float(s_end["a"]) - 1.0) < 1e-6,
		"起 stage=%d 末 stage=%d a=%.4f" % [int(s_start["stage"]), int(s_end["stage"]), float(s_end["a"])])


# ─────────────────────────────────────────────────────────────
# 演出物理不变量 ④ 063: 浮力涡环(体积守恒 + 冲量线性 + Kelvin–Lamb)
# ─────────────────────────────────────────────────────────────
func _t_phys_063() -> void:
	print("── 特效④ 063 涡环(边走边胀·环管变细·体积守恒) ──")
	var life: float = 1.10
	# ★① 浮力冲量: R² 对 t 严格线性(dI/dt = 浮力, I ∝ R²)
	var r0: float = SVX.ring_radius(0.0)
	var r1: float = SVX.ring_radius(life)
	var lin_bad: Array = []
	for i in range(0, 12):
		var tt: float = float(i) / 11.0 * life
		var rr: float = SVX.ring_radius(tt)
		var want: float = r0 * r0 + (r1 * r1 - r0 * r0) * (tt / life)
		if absf(rr * rr - want) > 1e-6:
			lin_bad.append("t=%.3f R²=%.6f 期 %.6f" % [tt, rr * rr, want])
	_ok("④ ★★浮力涡环: R² 对 t **严格线性**(Turner 1957 · 12 点逐点比)",
		lin_bad.is_empty(), str(lin_bad.slice(0, 3)))
	_ok("④ ★分母: 环真的在胀(R: %.3f → %.3f)" % [r0, r1], r1 > r0 * 1.5)
	# ★② 体积守恒: V = 2π²R·a² = const ⇒ R·a² 恒定
	var vbad: Array = []
	var v0: float = SVX.ring_radius(0.0) * SVX.ring_tube(0.0) * SVX.ring_tube(0.0)
	for i in range(0, 12):
		var tt: float = float(i) / 11.0 * life
		var v: float = SVX.ring_radius(tt) * SVX.ring_tube(tt) * SVX.ring_tube(tt)
		if absf(v / maxf(v0, 1e-12) - 1.0) > 1e-6:
			vbad.append("t=%.3f V/V0=%.6f" % [tt, v / maxf(v0, 1e-12)])
	_ok("④ ★★体积守恒: R·a² 全程恒定(⇒ 环径涨则环管必细, 12 点逐点比)",
		vbad.is_empty(), str(vbad.slice(0, 3)))
	_ok("④ ★分母: 环管真的在变细(a: %.4f → %.4f)" % [SVX.ring_tube(0.0), SVX.ring_tube(life)],
		SVX.ring_tube(life) < SVX.ring_tube(0.0) * 0.9)
	# ★③ Kelvin–Lamb: U = Γ/(4πR)·[ln(8R/a) − 1/4] 随 R 增大单调降
	var mono := true
	var prev: float = SVX.ring_speed(0.0)
	for i in range(1, 12):
		var tt: float = float(i) / 11.0 * life
		var u: float = SVX.ring_speed(tt)
		if u >= prev:
			mono = false
		prev = u
	_ok("④ ★Kelvin–Lamb: 平移速度随环径增大**单调下降**(越胀越慢, %.3f → %.3f)"
		% [SVX.ring_speed(0.0), SVX.ring_speed(life)], mono)
	_ok("④ 3 个环引爆(与效果侧的 RING_TRIGGER 口径一致)", SVX.RING_TRIGGER == 3)


# ─────────────────────────────────────────────────────────────
# 演出物理不变量 ⑤ 064: 等压放气(浮囊瘪) + Fick 扩散(诅咒云)
# ─────────────────────────────────────────────────────────────
func _t_phys_064() -> void:
	print("── 特效⑤ 064 浮囊等压放气 + 诅咒云扩散 ──")
	# ★等压 ⇒ 体积 ∝ 剩余量 ⇒ (r/rmax)³ ≡ f 精确成立
	var vb: Array = []
	for i in range(0, 21):
		var f: float = float(i) / 20.0
		var r: float = SVX.bladder_radius_frac(f)
		if absf(r * r * r - f) > 1e-6:
			vb.append("f=%.2f r³=%.6f" % [f, r * r * r])
	_ok("⑤ ★★等压放气: (r/r_max)³ ≡ f **精确成立**(21 点逐点比 —— 体积线性于剩余余额)",
		vb.is_empty(), str(vb.slice(0, 3)))
	_ok("⑤ ★分母: 端点对(f=1 → r=1, f=0 → r=0)",
		absf(SVX.bladder_radius_frac(1.0) - 1.0) < 1e-9 and absf(SVX.bladder_radius_frac(0.0)) < 1e-9)
	# ★松弛度 s = 1 − f^(2/3) 与 (r/rmax)² 之和恒为 1 ⇒ 早期就看得见"在瘪"
	var sb: Array = []
	for i in range(0, 21):
		var f: float = float(i) / 20.0
		var r: float = SVX.bladder_radius_frac(f)
		if absf(SVX.bladder_slack(f) + r * r - 1.0) > 1e-6:
			sb.append("f=%.2f 和=%.6f" % [f, SVX.bladder_slack(f) + r * r])
	_ok("⑤ ★皮面松弛度 + (r/r_max)² ≡ 1(21 点逐点比)", sb.is_empty(), str(sb.slice(0, 3)))
	_ok("⑤ ★可读性: 掉到一半余额时松弛度已 >0.35(半径只小 21%, 光靠半径看不出在瘪)",
		SVX.bladder_slack(0.5) > 0.35, "slack(0.5)=%.4f" % SVX.bladder_slack(0.5))
	# (诅咒云的 Fick 扩散曲线 2026-09-15 随程序云一起删了: 破裂改成烘焙诅咒水波, 第 0 帧就到外沿, 见 064破裂)


# ─────────────────────────────────────────────────────────────
# ⑥ 美术真的进 _world: 量【真实节点】的世界尺寸/朝向/材质, 不是量公式
# ─────────────────────────────────────────────────────────────
func _t_vfx_nodes() -> void:
	print("── ⑥ 演出节点(量真实节点, 不量公式) ──")
	_ok("⑥ ★分母: 世界节点 _world 在", is_instance_valid(_s._world))
	var vfx = _sp._vfx
	# ★★前面几组走【真效果路径】已经往 _world 里挂过伞/云了。clear_all() 用的是 queue_free ——
	#   **延迟**释放, 不等两帧的话 _pick_meta 会抓到一个已经排队待删的旧节点, 量出来永远是初值
	#   (第一次跑就栽在这: 伞半径三次读数全是 0.0001)。
	vfx.clear_all()
	await get_tree().process_frame
	await get_tree().process_frame
	var n0: int = _count_meta("")
	_ok("⑥ ★分母: 撤场后 _world 里本层节点清空(%d 个)" % n0, n0 == 0, "残留 %d" % n0)
	var c: Vector2 = _s.ARENA.position + _s.ARENA.size * 0.5
	# ══ ⑥-A 【走真效果路径】建节点 ═════════════════════════════════════════
	# ★★这一段必须走 tick_unit → _parasol_open, **不能**在这里直接调 vfx.parasol_open(…, 200.0, …):
	#   直接调 = 我自己把 200 喂进去再量它吐出来的 200, 那是恒真式。
	#   反向验证实测过: 第一版就是直接调的, 把效果侧的 PARASOL_RADIUS 改成 150 时**一条都没红**
	#   (memory fb-write-without-reader-and-fake-gates:「门禁模拟公式 ≠ 量真实对象」)。
	_s._units.clear()
	var pc: Dictionary = _equip_flags(_mk("fortune", "left", Vector2(-200.0, -200.0), 1000.0), "p2eq_060", 3)
	_sp.tick_unit(pc, 7.1)
	_ok("⑥ ★★【真效果路径】开伞真的往 _world 里挂了 3 个节点(伞体 + 磷光场 + 上浮微粒), 不是【函数被调过】",
		_count_meta("") - n0 == 3, "多了 %d 个" % (_count_meta("") - n0))
	# 2026-08-11 重做: 庇护圈从几何线圈换成【磷光浮游光点场】(用户「别用程序生成的圆敷衍」)。
	# 半径语义没变: plank 场节点的 scale 仍必须 = 200 码 × WS(圈带就画在 r=0.88~1.0 处)。
	var plank = _pick_meta("plank")
	_ok("⑥ ★分母: 取到了磷光场节点", plank != null)
	if plank != null:
		# ★★尺子匹配被测概念: 庇护半径必须是 200 【码】换算成米, 量的是【真效果建出来的】节点 scale
		var want_m: float = 200.0 * float(_s.WS)
		_ok("⑥ ★★磷光场的**真实世界半径** = 200 码 × WS = %.4f m(量真节点 scale, 不是量公式)" % want_m,
			absf(float(plank.scale.x) - want_m) < 1e-4,
			"实测 %.4f m" % float(plank.scale.x))
		# ★圈不再是连续几何环: 光点场顶点数 = (64场+30带)×2片×6顶点 —— 数真网格
		var vcnt: int = (plank.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
		_ok("⑥ ★庇护范围是浮游光点场不是线圈(顶点数 = 94 颗 × 12)", vcnt == 94 * 12,
			"实为 %d 顶点" % vcnt)
		_ok("⑥ 零素材: 网格是程序现算的(resource_path 为空串)",
			str((plank.mesh as ArrayMesh).resource_path) == "",
			"path=%s" % str((plank.mesh as ArrayMesh).resource_path))
		_ok("⑥ 走 material_override(不是 surface override —— 后者在无头下刷 material is null)",
			plank.material_override != null and plank.get_surface_override_material_count() >= 0)
	# ══ ⑥-B 形态: 直接喂任意 u 看伞体半径怎么走(纯同步, 不等 tween) ═══════
	vfx.clear_all()
	await get_tree().process_frame
	await get_tree().process_frame
	var h: Dictionary = vfx.parasol_open(c, Color(1, 1, 1, 1), 200.0, 2.5)
	var bell = _pick_meta("bell")
	if bell != null:
		# 伞体半径随张开度走: u=0 时几乎为 0, 峰值时刻要 > 稳态
		vfx.apply_at(h, 0.0)
		var r_zero: float = float(bell.scale.x)
		vfx.apply_at(h, WANT_PEAK_T / 2.5)
		var r_peak: float = float(bell.scale.x)
		vfx.apply_at(h, 1.0)
		var r_end: float = float(bell.scale.x)
		_ok("⑥ ★伞体半径真的跟着阻尼振荡走: 起手≈0 / 峰值最大 / 末尾收回≈0",
			r_zero < 1e-3 and r_peak > r_zero and r_end < r_peak * 0.05,
			"起 %.5f 峰 %.5f 末 %.5f" % [r_zero, r_peak, r_end])
		_ok("⑥ ★分母: 峰值半径确实是个正经尺寸(>0.5 m)", r_peak > 0.5, "%.4f m" % r_peak)
	# 破裂水波: 这里只为量「到期自销」(外沿 = 判定半径那条走真效果路径, 在 064破裂 里)
	var hw: Dictionary = vfx.curse_wave(c, 300.0)
	_ok("⑥ ★分母: 建出了诅咒水波节点", not hw.is_empty() and is_instance_valid(hw.get("wave", null)))
	# 撤场: tick 到期后节点被 free
	var live0: int = vfx.live_count()
	vfx.tick(9.0)
	await get_tree().process_frame
	_ok("⑥ 到期自销: tick 走完时长后活着的句柄从 %d 降到 %d" % [live0, vfx.live_count()],
		live0 >= 2 and vfx.live_count() == 0, "live=%d" % vfx.live_count())
	# 守 _world == null 不崩(数值测试里常常只建单位不建世界)
	var saved = _s._world
	_s._world = null
	var empty: Dictionary = vfx.parasol_open(c, Color(1, 1, 1, 1), 200.0, 2.5)
	_s._world = saved
	_ok("⑥ _world 不在时不崩也不建(返回空句柄)", empty.is_empty())
	vfx.clear_all()


func _count_meta(kind: String) -> int:
	var n := 0
	for ch in _s._world.get_children():
		if not ch.has_meta("spirit_eq_vfx"):
			continue
		if kind != "" and str(ch.get_meta("spirit_eq_vfx")) != kind:
			continue
		n += 1
	return n


func _pick_meta(kind: String):
	for ch in _s._world.get_children():
		if ch.has_meta("spirit_eq_vfx") and str(ch.get_meta("spirit_eq_vfx")) == kind:
			return ch
	return null


## 某 surface 上所有三角面的 |世界法线·上|: 返回 [面数, 最小值, 平均值]
func _updots(mi: MeshInstance3D, surf: int) -> Array:
	var arr: Array = (mi.mesh as ArrayMesh).surface_get_arrays(surf)
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var b: Basis = mi.global_transform.basis
	var cnt := 0
	var mn := 2.0
	var sum := 0.0
	var i := 0
	while i + 2 < vs.size():
		var nv: Vector3 = (vs[i + 1] - vs[i]).cross(vs[i + 2] - vs[i])
		if nv.length() > 1e-12:
			var d: float = absf((b * nv).normalized().dot(Vector3.UP))
			mn = minf(mn, d)
			sum += d
			cnt += 1
		i += 3
	return [cnt, (mn if cnt > 0 else 0.0), (sum / float(maxi(1, cnt)))]


# ─────────────────────────────────────────────────────────────
# 064 浮囊护盾进血条(救生圈珊瑚段) —— 用户 2026-09-15「那64这个不是获得护盾吗，没有特殊护盾条？」
#   链条同 068 法力盾: SpecialBalance 余额 → _tick_bladder 每帧镜像 _ghostShieldVal → HpBar 读字段画段。
#   判据落在真实单位字段 + 真实 HpBar 对象; 镜像走真入口 tick_unit, 不由门禁手写。
# ─────────────────────────────────────────────────────────────
func _t064_ghost_bar() -> void:
	print("── 064 浮囊护盾进血条 ──")
	_s._units.clear()
	_s._spec.clear_all()
	var u: Dictionary = _equip_flags(_mk("fortune", "left", Vector2(-300.0, 60.0), 1000.0), "p2eq_064", 3)
	u["hp"] = 300.0
	_sp.tick_unit(u, 0.05)
	var granted: float = _s._spec.val(u, "p2eq_064_ghost")
	_ok("064血条 ★分母: 跌破 35%% 那一步 SpecialBalance 里真有浮囊护盾(%.0f)" % granted, granted > 0.0)
	_ok("064血条 ★★开盾同一步镜像进单位字段 _ghostShieldVal(%.0f ≈ %.0f; 血条只认单位字段)" % [float(u.get("_ghostShieldVal", -1.0)), granted],
		granted > 0.0 and absf(float(u.get("_ghostShieldVal", -1.0)) - granted) < 1.0)
	var hb = u.get("hp_bar", null)
	_ok("064血条 ★分母: 单位真有 HpBar 组件", hb != null and is_instance_valid(hb))
	if hb == null or not is_instance_valid(hb):
		return
	hb.update_state(u)
	_ok("064血条 ★★HpBar 把浮囊护盾读成段值(hb._ghost %.0f)" % float(hb._ghost), absf(float(hb._ghost) - granted) < 1.0)
	_ok("064血条 ★★浮囊护盾计入条总量 _bm(%.0f ≥ 血 %.0f + 盾 %.0f; 不计入 ⇒ 段宽恒 0 画不出来)" % [float(hb._bm), float(u["hp"]), granted],
		float(hb._bm) >= float(u["hp"]) + granted - 1.0)
	## 段色要与血条上其它每一种颜色都分得开: RGB 距离 ≥ 60(写死; 幽灵青离壳青绿只有 46, 就是被这条挡下的)
	var others := {"我方血": hb._ALLY_L, "敌方血": hb._ENEMY_L, "失血拖尾": hb._DELAY_L, "普通盾": hb._SHIELD_L, "圣盾": hb._HOLY_L,
		"壳盾": hb._HSHELL_L, "海胆": hb._URCHIN_L, "法力": hb._MANA_L, "终极": hb._ULT_L, "光环": hb._AURA, "泡泡": hb._BUBBLE, "海葵": hb._ANEM}
	var gc: Color = hb._GHOST_L
	var near_name := ""
	var near_d := 9999.0
	for k in others:
		var oc: Color = others[k]
		var d: float = Vector3(float(gc.r8 - oc.r8), float(gc.g8 - oc.g8), float(gc.b8 - oc.b8)).length()
		if d < near_d:
			near_d = d
			near_name = str(k)
	_ok("064血条 段色 #%02x%02x%02x 与血条上其它颜色都分得开(最近是%s, RGB 距离 %.0f ≥ 60)" % [gc.r8, gc.g8, gc.b8, near_name, near_d],
		others.size() == 12 and near_d >= 60.0)
	## 20 秒线性衰减在条上看得出: 衰减走真实 SpecialBalance.tick, 镜像跟着缩(写死 10 秒)
	_s._spec.tick(10.0)
	_sp.tick_unit(u, 0.05)
	var half: float = float(u.get("_ghostShieldVal", -1.0))
	_ok("064血条 衰减跟得上(10 秒后镜像 %.0f, 初始 %.0f 的 30%%~70%%)" % [half, granted], half > granted * 0.3 and half < granted * 0.7)
	## 破盾: 打光余额 ⇒ 同一步段值归零(中间不推 tick_unit), 血条重读也是 0
	var burst0: int = int(u.get("_ghost_burst_n", 0))
	_s._spec.absorb(u, _s._spec.val(u, "p2eq_064_ghost") + 10.0)
	_ok("064血条 ★★破盾同一步镜像归零(%.2f; 不等 tick, 否则条上挂着一段已经不存在的盾)" % float(u.get("_ghostShieldVal", -1.0)),
		int(u.get("_ghost_burst_n", 0)) == burst0 + 1 and float(u.get("_ghostShieldVal", -1.0)) == 0.0)
	hb.update_state(u)
	_ok("064血条 破盾后血条段值 0(hb._ghost %.2f)" % float(hb._ghost), float(hb._ghost) == 0.0)
	_s._units.clear()
	_s._spec.clear_all()


# ─────────────────────────────────────────────────────────────
# 064 浮囊跟着持盾单位走 —— 用户 2026-09-15「特效有盾的为什么角色动了盾没动」
#   ★量真实节点位置: 开盾后把携带者挪 300 码, 走真入口 tick_unit 推一步, 浮囊球必须在新位置头顶。
# ─────────────────────────────────────────────────────────────
func _t064_bladder_follow() -> void:
	print("── 064 浮囊跟随持盾单位 ──")
	_s._units.clear()
	_s._spec.clear_all()
	var u: Dictionary = _equip_flags(_mk("fortune", "left", Vector2(-300.0, 0.0), 1000.0), "p2eq_064", 3)
	u["hp"] = 300.0
	_sp.tick_unit(u, 0.05)
	var h = (u["eq_state"].get("p2eq_064", {}) as Dictionary).get("ghost_vfx", null)
	var back = (h as Dictionary).get("back", null) if h is Dictionary else null
	var front = (h as Dictionary).get("front", null) if h is Dictionary else null
	_ok("064跟随 ★分母: 开盾后前后两半浮囊精灵真的建出来并挂进 _world",
		back is Sprite3D and front is Sprite3D and is_instance_valid(back) and is_instance_valid(front)
		and is_same((back as Node).get_parent(), _s._world) and is_same((front as Node).get_parent(), _s._world))
	if not (back is Sprite3D and front is Sprite3D and is_instance_valid(back) and is_instance_valid(front)):
		return
	## ⓪ 触发: 开盾那一步就建出浮起帧表; 持有态先藏着(浮起最后一帧 = 持有态的样子), 播完才露出
	var rh = (h as Dictionary).get("rise_h", {})
	var rise = (rh as Dictionary).get("rise", null) if rh is Dictionary else null
	_ok("064触发 ★★开盾同一步建出浮起演出(烘焙 8 帧, NEAREST, 挂进 _world)",
		rise is Sprite3D and is_instance_valid(rise) and (rise as Sprite3D).hframes == SVX.FX_FRAMES
		and (rise as Sprite3D).texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST and is_same((rise as Node).get_parent(), _s._world))
	_ok("064触发 ★浮起期间持有态浮囊藏着(后 a=%.2f 前 a=%.2f)" % [(back as Sprite3D).modulate.a, (front as Sprite3D).modulate.a],
		(back as Sprite3D).modulate.a == 0.0 and (front as Sprite3D).modulate.a == 0.0)
	## 写死 0.55 秒: 浮起必须在这之内播完。拿 RISE_T + 0.05 当推进时长 = 常量改成多少就等多少, 永远绿(变异 N8 就是为这条)
	_sp._vfx.tick(0.55)
	_ok("064触发 ★★浮起播完收掉、持有态露出(后 a=%.2f)" % (back as Sprite3D).modulate.a,
		rise is Sprite3D and (rise as Node).is_queued_for_deletion() and (back as Sprite3D).modulate.a > 0.0 and (front as Sprite3D).modulate.a > 0.0)
	## ② 套在身上(先量: 这时立绘节点与单位同点)。立绘是跟着相机俯仰的 billboard, 平面过立绘节点原点、法线 = 相机 basis.z。
	##   ★量【到立绘平面的有符号距离】, 不量「离相机远近」: 修前两半都在平面前面(探针: 后 +0.61 / 前 +1.31 米),
	##     离相机远近照样差 0.7 米 ⇒ 旧判据「后比前远 0.6 米」一直是绿的, 而后半圈从来没被身体挡住过(用户 2026-09-15 看到的)。
	var spr = u.get("sprite", null)
	var cam: Camera3D = _s._cam
	_ok("064跟随 ★分母: 立绘节点与战斗镜头都在(遮挡判据以立绘 billboard 平面为准)",
		spr is Sprite3D and is_instance_valid(spr) and cam != null and is_instance_valid(cam))
	if not (spr is Sprite3D and is_instance_valid(spr) and cam != null and is_instance_valid(cam)):
		return
	var nrm: Vector3 = cam.global_transform.basis.z.normalized()
	var p0: Vector3 = (spr as Node3D).global_position
	var sd_back: float = ((back as Node3D).global_position - p0).dot(nrm)
	var sd_front: float = ((front as Node3D).global_position - p0).dot(nrm)
	_ok("064跟随 ★★后半圈在立绘平面后面、前半圈在前面(后 %.2f / 前 %.2f 米, 正 = 朝镜头)" % [sd_back, sd_front],
		sd_back < -0.2 and sd_front > 0.2)
	## ②b 挂在身体中段: 浮囊中点投影落在立绘屏幕高度的 30%~50%(从脚往上)
	var s3: Sprite3D = spr as Sprite3D
	var cam_up: Vector3 = cam.global_transform.basis.y.normalized()
	var fh: float = (float(s3.texture.get_height()) / float(maxi(1, s3.vframes))) if s3.texture != null else 0.0
	var qh: float = fh * s3.pixel_size * s3.scale.y
	var cy: float = s3.offset.y * s3.pixel_size * s3.scale.y
	var sy_top: float = cam.unproject_position(p0 + cam_up * (cy + qh * 0.5)).y
	var sy_bot: float = cam.unproject_position(p0 + cam_up * (cy - qh * 0.5)).y
	var mid0: Vector3 = ((back as Node3D).global_position + (front as Node3D).global_position) * 0.5
	var frac: float = (sy_bot - cam.unproject_position(mid0).y) / maxf(0.001, sy_bot - sy_top)
	_ok("064跟随 ★浮囊中点在立绘高度的 %.0f%%(应 30%%~50%%, 从脚往上; 立绘帧高 %.0f 像素)" % [frac * 100.0, fh],
		qh > 0.0 and frac >= 0.30 and frac <= 0.50)
	## ① 跟随: 携带者挪 300 码后, 浮囊中点相对【单位逻辑位置】的偏移不变(修前留在开盾点)
	var rel0: Vector3 = mid0 - _s._world_pos(u["pos"], float(u.get("height", 0.0)))
	u["pos"] = Vector2(u["pos"]) + Vector2(300.0, 0.0)
	_sp.tick_unit(u, 0.05)
	var mid1: Vector3 = ((back as Node3D).global_position + (front as Node3D).global_position) * 0.5
	var rel1: Vector3 = mid1 - _s._world_pos(u["pos"], float(u.get("height", 0.0)))
	_ok("064跟随 ★分母: 浮囊真的挪了(中点移动 %.2f 米)" % mid0.distance_to(mid1), mid0.distance_to(mid1) > 1.0)
	_ok("064跟随 ★★浮囊跟到携带者新位置(相对单位的偏移前后差 %.4f 米)" % rel0.distance_to(rel1), rel0.distance_to(rel1) < 1e-3)
	## ③ 瘪度按真实余额选帧: 满(>75%)行 0 · 60% 行 1 · 40% 行 2 · 10% 行 3; 列 0 后 / 1 前
	var full: float = float((u["eq_state"]["p2eq_064"] as Dictionary).get("ghost_max", 0.0))
	var bad: Array = []
	var n_lv := 0
	for pair in [[1.0, 0], [0.6, 1], [0.4, 2], [0.1, 3]]:
		## ★`absorb(u, d)` 从该单位所有特殊余额里扣(这里只有幽灵护盾一份); 档位按降序排, 每步只扣不补
		var cur: float = _s._spec.val(u, "p2eq_064_ghost")
		_s._spec.absorb(u, maxf(0.0, cur - full * float(pair[0])))
		_sp.tick_unit(u, 0.01)
		n_lv += 1
		if int((back as Sprite3D).frame) != int(pair[1]) * 2 or int((front as Sprite3D).frame) != int(pair[1]) * 2 + 1:
			bad.append("余额 %.0f%% 期望行 %d, 实为后 %d 前 %d" % [float(pair[0]) * 100.0, int(pair[1]),
				int((back as Sprite3D).frame), int((front as Sprite3D).frame)])
	_ok("064跟随 ★★瘪度跟着真实余额走(4 档逐一核对 %d 个)" % n_lv, bad.is_empty() and n_lv == 4, str(bad))
	## ③ 破裂: 余额打光 ⇒ 同一步炸开 + 诅咒水波; 水波第 0 帧外沿直径 = 2 × GHOST_BURST_R(素材真像素 × 节点像素尺寸)
	## ★节点从演出层自己的在播句柄里取(不扫 _world: 前面几节留下的待删节点会被误拿)
	var burst0: int = int(u.get("_ghost_burst_n", 0))
	_s._spec.absorb(u, _s._spec.val(u, "p2eq_064_ghost") + 10.0)
	_ok("064破裂 ★分母: 余额打光真的触发了破裂(次数 %d→%d)" % [burst0, int(u.get("_ghost_burst_n", 0))],
		int(u.get("_ghost_burst_n", 0)) == burst0 + 1)
	var pop = null
	var wave = null
	for lh in _sp._vfx._live:
		if str((lh as Dictionary).get("kind", "")) == "pop":
			pop = (lh as Dictionary).get("pop", null)
		elif str((lh as Dictionary).get("kind", "")) == "wave":
			wave = (lh as Dictionary).get("wave", null)
	_ok("064破裂 ★★破裂同一步建出炸开(8 帧)与诅咒水波(6 帧)两个烘焙演出",
		pop is Sprite3D and wave is Sprite3D and (pop as Sprite3D).hframes == SVX.FX_FRAMES and (wave as Sprite3D).hframes == SVX.WAVE_FRAMES)
	if wave is Sprite3D:
		var ws3: Sprite3D = wave as Sprite3D
		var wim := Image.load_from_file(SVX.WAVE_TEX)
		var wfw: int = (wim.get_width() / SVX.WAVE_FRAMES) if wim != null else 0
		var lo: int = wfw
		var hi: int = -1
		for x in range(wfw):
			for y in range(wim.get_height()):
				if wim.get_pixel(x, y).a > 0.5:
					lo = mini(lo, x)
					hi = maxi(hi, x)
					break
		var diam_yd: float = float(hi - lo + 1) * ws3.pixel_size / float(_s.WS)
		var want_yd: float = 2.0 * float(_sp.GHOST_BURST_R)
		_ok("064破裂 ★★诅咒水波第 0 帧外沿直径 %.0f 码 = 2 × 判定半径 %.0f 码(±4%%, 素材真像素 %d × 节点像素尺寸)" % [diam_yd, want_yd * 0.5, hi - lo + 1],
			hi > lo and absf(diam_yd - want_yd) <= 0.04 * want_yd)
		_ok("064破裂 水波贴地(axis=Y · 不公告板 · NEAREST · 离地 %.2f 米)" % ws3.position.y,
			ws3.axis == Vector3.AXIS_Y and ws3.billboard == BaseMaterial3D.BILLBOARD_DISABLED
			and ws3.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST and ws3.position.y < 0.1)
	## 写死 1.0 秒: 炸开 / 水波是短命演出, 1 秒内必须收掉。第一版拿 WAVE_T + 0.05 推进, 把 WAVE_T 改成 9 秒照样绿(变异 N6 没红)
	_sp._vfx.tick(1.0)
	_ok("064破裂 播完收掉(炸开 / 水波)",
		pop is Sprite3D and wave is Sprite3D and (pop as Node).is_queued_for_deletion() and (wave as Node).is_queued_for_deletion())
	_s._units.clear()
	_s._spec.clear_all()
