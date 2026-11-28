extends Node
## verify_dragon_breath.gd — 024 龙蛋【喷火龙】的门禁 (2026-09-13)
##
## ════════════════════════════════════════════════════════════════════════
##  ★文案就是规格
## ════════════════════════════════════════════════════════════════════════
## 「每 DRAGON_IV(8) 秒召唤喷火龙(11-28 取消吐息层数):
##   龙从携带者位置朝最靠近敌方质心的那名敌人拉出一条直线, 一直飞到最远敌人身后,
##   对这条直线两侧各 DragonSystem.BREATH_HALF_W 码内的单位**按火柱扫到的先后依次结算** ——
##   敌人受到(30/55/85+40/55/70%×攻击力)魔法伤害并被施加 10/18/28 层灼烧(11-28); 友军回复同额生命。」
##
## ⇒ 这套门禁量四件事:
##   ① 几何: 线两侧 ±88 码内算命中, 外面不算(**挡多了也是错**)
##   ② 数值: 伤害与治疗同口径 (30/55/85 + 40/55/70%×ATK), 灼烧 10/18/28, 且**吃星级**
##   ③ 友军回血那半条(很容易只做敌人那半条)
##   ④ ★★**走真入口**: 让产品自己那条路放一次龙, 看伤害到底落不落地
##
## ★★④ 是关键。伤害是靠 `tween_interval` + `tween_callback` 延时投递的 ——
##   **tween 走未钳制的真实 delta, 无头下推不动**(CLAUDE.md §3.5 / verify_pirate_hook 那次
##   连红三次的根因)。只断言「直调结算函数算得对」守不住「它到底有没有被调到」。
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const DS := preload("res://scripts/systems/equip/dragon_system.gd")

var _s = null
var _n := 0
var _fail := 0


func _ok(t: String, c: bool, d: String = "") -> void:
	_n += 1
	if not c:
		_fail += 1
	print("  [%s] %s%s" % ["PASS" if c else "FAIL", t, ("  " + d) if d != "" else ""])


## ★★★用**产品自己的造单位函数** `battle_spawn._make_unit()`, 不手抄字段表。
##   手抄过两版, 两版都漏: 第一版漏 `dot_src` ⇒ `_apply_dot_stacks` 抛错**当场中止**;
##   第二版补齐了 crit/shield 又漏 `airborne` ⇒ 推 sim 时 `_tick_unit` 每步都抛,
##   一轮刷出 **2941 条**致命报错(门禁 rc=0 但致命正则判红)。
##   memory [[fb-hand-rolled-copies-drift]]: 手抄的副本必然落后 —— 调标准函数。
func _mk(px: float, py: float, side: String) -> Dictionary:
	var u: Dictionary = _s._spawn._make_unit("basic", side, Vector2(px, py))
	u["hp"] = 90000.0
	u["maxHp"] = 90000.0
	u["atk"] = 100.0
	u["alive"] = true
	return u

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	var gs = get_node_or_null("/root/GameState")
	if gs == null:
		print("  [FAIL] 缺 autoload"); get_tree().quit(1); return
	gs.test_mode = true
	print("=== 024 龙蛋: 喷火龙直线贯穿 ===")
	RB.DEBUG_EDIT = true
	_s = RB.new()
	add_child(_s)
	for _i in range(10):
		await get_tree().process_frame
	_s.process_mode = Node.PROCESS_MODE_DISABLED
	var dr = _s._dragon_sys

	# ── ① ★分母 + 几何: ±88 码那条带 ─────────────────────────────
	_ok("① ★分母: DragonSystem 在场且半宽是 %.0f 码" % DS.BREATH_HALF_W,
		dr != null and absf(DS.BREATH_HALF_W - 88.0) < 0.01)
	var org := Vector2(500.0, 400.0)
	var dir := Vector2.RIGHT
	## ★★取样点用**绝对码数**, 不用 BREATH_HALF_W 自己算 —— 拿被测常量去算阈值是**恒真式**:
	##   把带宽改成 300 码, 用常量算的样本会跟着挪出去, 这两条照样绿(反向验证 M5 当场抓到)。
	##   文案写的是 88 码, 那就拿 44 / 87 / 128 这三个**写死的**点去卡它。
	var inside: Dictionary = _mk(800.0, 400.0 + 44.0, "right")     # 带内
	var edge_in: Dictionary = _mk(800.0, 400.0 + 87.0, "right")    # 刚好在边界内
	var outside: Dictionary = _mk(800.0, 400.0 + 128.0, "right")   # 带外(88 < 128)
	_ok("① 带内算命中", _s._on_line(org, dir, inside["pos"], DS.BREATH_HALF_W))
	_ok("① ★边界含在内(±%.0f 码刚好还算)" % DS.BREATH_HALF_W,
		_s._on_line(org, dir, edge_in["pos"], DS.BREATH_HALF_W))
	_ok("① ★★带外不算(挡多了也是错)",
		not _s._on_line(org, dir, outside["pos"], DS.BREATH_HALF_W))

	# ── ② 数值: 直调结算函数(不等演出, CLAUDE.md §3.5) ────────────
	var carrier: Dictionary = _mk(500.0, 400.0, "left")
	var foe: Dictionary = _mk(800.0, 400.0, "right")
	_s._units.append(carrier)
	_s._units.append(foe)
	var hp0: float = float(foe["hp"])
	dr._dragon_hit_enemy(carrier, foe, 2, null, null)
	var dealt: float = hp0 - float(foe["hp"])
	_ok("② ★分母: 敌人真的掉血了(实得 %.0f)" % dealt, dealt > 0.0)
	_ok("② ★★灼烧 %d 层(★3)" % 28, int(foe["dot_stacks"].get("burn", 0)) == 28,
		"实得 %d 层" % int(foe["dot_stacks"].get("burn", 0)))
	var foe1: Dictionary = _mk(800.0, 400.0, "right")
	_s._units.append(foe1)
	dr._dragon_hit_enemy(carrier, foe1, 0, null, null)
	_ok("② ★1 星是 10 层不是 28 层(层数吃星级)",
		int(foe1["dot_stacks"].get("burn", 0)) == 10,
		"实得 %d 层" % int(foe1["dot_stacks"].get("burn", 0)))

	# ── ③ 友军那半条: 回血, 且与伤害同口径 ───────────────────────
	var ally: Dictionary = _mk(700.0, 400.0, "left")
	ally["hp"] = 1000.0
	_s._units.append(ally)
	var ah0: float = float(ally["hp"])
	dr._dragon_heal_ally(carrier, ally, 2)
	var healed: float = float(ally["hp"]) - ah0
	_ok("③ ★★友军回血(很容易只做敌人那半条) —— 实得 %.0f" % healed, healed > 0.0)
	## 文案: 伤害与治疗**同口径** (30/55/85 + 40/55/70%×ATK, 11-28 逐件审); ★3 = 85 + 0.7×100 = 155
	_ok("③ 回血 = 85 + 70%×攻击力 = 155(与伤害同口径)", absf(healed - 155.0) < 1.0,
		"实得 %.1f" % healed)

	# ── ④ ★★★走真入口: 产品自己那条路放一次龙, 伤害落不落地 ──────
	## 伤害是 `tween_interval` + `tween_callback` 延时投递的; tween 走**未钳制的真实 delta**,
	## 无头下推不动(CLAUDE.md §3.5)。这一条就是要把「到底有没有被调到」量出来。
	var c2: Dictionary = _mk(500.0, 400.0, "left")
	var e2: Dictionary = _mk(760.0, 400.0, "right")
	var a2: Dictionary = _mk(640.0, 400.0, "left")
	a2["hp"] = 500.0
	_s._units.append(c2)
	_s._units.append(e2)
	_s._units.append(a2)
	var ah2: float = float(a2["hp"])
	var h0: float = float(e2["hp"])
	## ★★这一组必须**让 sim 真的跑起来** —— 前面为了做确定性直调把 process 关了,
	##   关着的话 `_dragon_sys.tick(dt)` 根本不会被调, 测出来的 0 是**我的测试**的 0,
	##   不是产品的 0(第一版就栽在这里, 差点把已经修好的东西再判一次红)。
	_s.process_mode = Node.PROCESS_MODE_ALWAYS
	## ★★还得关掉编辑态: `DEBUG_EDIT=true` ⇒ `battle_spawn` 把 `_edit_mode` 置真 ⇒
	##   `_sim_step` 里的 `_fight_on` 把**整组 tick**(含 _dragon_sys.tick)全门住。
	##   不关的话这一条测的是「编辑态下不结算」, 不是「产品路径通不通」。
	_s._edit_mode = false
	_s._equip_sys._eq_dragon_breath(c2, 2)
	## ★★不靠墙钟, **确定性地推 sim** —— `_dragon_sys.tick` 就在 `_sim_step` 的 `_fight_on` 块里,
	##   直接推它 N 步, 既走真路径又不看帧率脸色(墙钟版实测 4 秒只推进了 0.35 游戏秒)。
	for _k in range(420):        # 420 × 1/60 = 7 游戏秒 > 前摇 0.55 + 飞行 ≤2.6
		_s._sim_step(_s.SIM_DT, false, false)
	var real_dealt: float = h0 - float(e2["hp"])
	_ok("④ ★★★走真入口(_eq_dragon_breath)后, 敌人**确实掉血了**(实得 %.0f)" % real_dealt,
		real_dealt > 0.0,
		"若为 0: 伤害埋在 tween 里而 tween 在无头下推不动 —— 就是 §3.5 那条老病")
	## ★这条原来写成 `_ok(..., true, ...)` —— **恒真式, 等于没测**。换成量真入口上友军的血。
	_ok("④ ★★★同一条路上友军**确实回血了**(实得 %.0f)" % (float(a2["hp"]) - ah2),
		float(a2["hp"]) > ah2,
		"友军那半条最容易漏 —— 它和伤害走同一条队列, 断了就一起断")
	_ok("④ 共享延时队列已排空(没有漏结算的项)", _s._equip_tick_sys._bolt_q.is_empty(),
		"剩 %d 项" % _s._equip_tick_sys._bolt_q.size())

	# ── ⑤ ★★11-15 火柱每步碰各人当前位置(用户 11-15「修」, 同 11-14 石头龟岩脊) ──────────
	##   walk_out 出手时在线上、最靠近敌方质心(决定火柱朝向), 火柱扫到之前走出线外 ⇒ 不该挨打(旧写法照样挨打)
	##   walk_in  出手时在线外, 火柱扫到之前走进线内 ⇒ 该挨打(旧写法出手时没选它 ⇒ 打不到)
	_s._units.clear()
	_s._equip_tick_sys._bolt_q.clear()
	var c5: Dictionary = _mk(500.0, 400.0, "left")
	var e5: Dictionary = _mk(800.0, 400.0, "right")
	var walk_out: Dictionary = _mk(650.0, 400.0, "right")
	var walk_in: Dictionary = _mk(700.0, 650.0, "right")
	for _u5 in [c5, e5, walk_out, walk_in]:
		_u5["no_move"] = true
		_u5["no_basic"] = true   # 携带者会平 A 最近的敌人(走出去的那个), 那份伤害不是火柱的
		_u5["active_skills"] = []   # 同理: 7 秒里携带者攒满龟能会放技能打到它
		_s._units.append(_u5)
	## ★判据只看火柱特有的: 魔法伤害 + 灼烧(场上还有别的物理伤害来源, 与这条无关; 11-15 诊断: 第 39 步那 36 点物理不是火柱)
	var burn_max := {"in": 0, "out": 0}
	_s._equip_sys._eq_dragon_breath(c5, 2)
	for _k in range(420):
		_s._sim_step(_s.SIM_DT, false, false)
		## ★第 40 步才挪: 前摇约 0.55 秒(33 步)结束、火柱已经放出来(旧写法这一刻已按位置排好谁挨打)之后,
		##   火柱扫到 walk_out(沿线 150 / 全长 560 × 1.6 秒 ≈ 第 59 步)之前。在前摇里挪的话新旧一样, 测不出来(11-15 反向验证当场发现)。
		if _k == 40:
			walk_out["pos"] = Vector2(650.0, 650.0)   # 走出火柱
			walk_in["pos"] = Vector2(700.0, 400.0)    # 走进火柱
		burn_max["in"] = maxi(int(burn_max["in"]), int(walk_in["dot_stacks"].get("burn", 0)))
		burn_max["out"] = maxi(int(burn_max["out"]), int(walk_out["dot_stacks"].get("burn", 0)))
	_ok("⑤ ★分母: 线上那个敌人挨打了(%.0f)" % (90000.0 - float(e5["hp"])), float(e5["hp"]) < 90000.0)
	var wi_mag: float = float((walk_in.get("_st_taken_by_type", {}) as Dictionary).get("mag", 0.0))
	var wo_mag: float = float((walk_out.get("_st_taken_by_type", {}) as Dictionary).get("mag", 0.0))
	_ok("⑤ ★★出手后走进火柱的敌人挨了火柱(魔法 %.0f · 灼烧最多 %d 层)" % [wi_mag, int(burn_max["in"])], wi_mag > 0.0 and int(burn_max["in"]) > 0)
	_ok("⑤ ★★出手后走出火柱的敌人没挨火柱(魔法 %.0f · 灼烧最多 %d 层)" % [wo_mag, int(burn_max["out"])], wo_mag <= 0.0 and int(burn_max["out"]) == 0)
	_ok("⑤ 扫荡表推完收干净", _s._equip_tick_sys._sweeps.is_empty(), "剩 %d 项" % _s._equip_tick_sys._sweeps.size())

	_done()


func _done() -> void:
	if is_instance_valid(_s):
		_s.queue_free()
	await get_tree().process_frame
	print("")
	print("  分母: 共 %d 条断言" % _n)
	if _n < 12:
		print("  [FAIL] ★断言只有 %d 条(<12) —— 有用例中途中止了" % _n)
		_fail += 1
	print("ALL PASS — 024 喷火龙" if _fail == 0 else "FAIL x%d" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)
