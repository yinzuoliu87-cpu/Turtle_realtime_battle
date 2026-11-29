class_name EqSpiritBatch
extends RefCounted
## eq_spirit_batch.gd — 【灵物 5 件】用户逐件重做后的效果本体 (2026-08-05)
##   060 水母伞 · 061 钻孔螺 · 062 螳螂虾钳 · 063 灵火 · 064 溺者符囊
##
## 规格事实源: docs/plans/20260805-装备逐件重做.md **§0.5 已定稿**
##   —— 那一节是用户逐件亲手写、当场拍板的**决定**, 不是提案。**一个数都不许改。**
##   本文件里每一处数值下面都标了它对应 §0.5 的哪一句。
##
## ⚠ 这五件**都不是新增**, 是把原来 AI 编的效果**整条替换掉**。旧效果与它们的门禁段
##   已一并删除(见交付报告), 具体是:
##     060 旧「闪避→对最近敌 20/35/60 魔法」· 061 旧「闪避→+移速」· 062 旧「雾隐叠闪避」
##     063 旧「致命伤留 1 血 + 不可选中」· 064 旧「友方阵亡召亡魂」
##
## ── 分派落点(全部是**已有**钩子, 没有新增分发口) ────────────────────────
##   060 → EquipSystem._eq_tick 的每帧段(自管两相计时器)  · 演出 SpiritEqVfx.parasol_open
##   061 → EquipSystem._eq_on_hit                          · 演出 SpiritEqVfx.breach_marks
##   062 → EquipSystem._eq_on_cast(蓄) + _eq_on_basic_attack(出手取) + _eq_on_hit(放) · 演出 SpiritEqVfx.mantis_ready / mantis_hit
##   063 → EquipSystem._eq_on_cast(攻速) + _eq_on_hit(环)  · 演出 SpiritEqVfx.bubble_ring
##   064 → EquipSystem._eq_tick 的每帧段(35% 线) + SpecialBalance 回调 · 演出 float_bladder
##
## ── 地雷对照 (CLAUDE.md / 实装契约 §5) ──────────────────────────────────
##   §3.1 装备 hp 数值已是最终值 —— 064 的护盾按 `u["maxHp"]` 算, 不乘 HP_MULT。
##   §3.2 不拿单位字典当 key; 比较一律 `is_same`。
##   §3.3 两条伤害路径 —— 本文件不改伤害流程, 额外伤害段全部 `from_equip = true`(§5.7 防自激)。
##   §3.4 `_t` 跨路累加永不重置 —— 060 的 7 秒/2.5 秒**自己累加 delta**, 一次都没读 `_t` 当起点。
##   §3.7 注释不插行中间。

var battle
var _vfx: SpiritEqVfx = null


func _init(b) -> void:
	battle = b
	_vfx = SpiritEqVfx.new(b)


## ★这里原有 `func _si(star)` (= clampi(star-1, 0, 2))。删了: 全仓零调用者 ——
##   本文件所有 `si` 都是分派参数直接传进来的, 没人需要现算。
##   (同名副本还在 eq_food_batch.gd:51, 那一份有调用者, 是活的。)


# ══════════════════════════════════════════════════════════════════════════
#  §每帧: 060 的两相计时器 + 064 的 35% 线 + 演出推进
#  ★挂在 EquipSystem._eq_tick 的【EQ_TICK 计时闸之前】(那闸是 2.5 秒一跳,
#    而 060 的相位切换与 064 的血线判定都要每帧精度)。
#  ★守卫是【常驻字段】而不是遍历 equips: 不带这两件的单位这里只多两次 dict.get。
#    常驻字段由 EquipStatsApply._eq_apply_flags 在每一路开战管线里写(换路自动重置)。
# ══════════════════════════════════════════════════════════════════════════
## 演出层推进 —— 由 EquipSystem.tick_global 每步 sim 调一次(时停里由主循环补调)。
## ★原来挂在下面的 tick_unit 里按【引擎帧号】去重: 30fps 一帧跑两步 sim 只推一步 ⇒
##   伞在屏 5.03 秒而效果 2.50 秒(探针 2026-09-15); 场上没有带装备的活单位时整层还会停摆。
## ★顿帧期间不推: 逐单位的效果计时(_tick_parasol)在顿帧里也不走, 两边保持同步。
func tick_global(delta: float) -> void:
	if float(battle._hitstop) > 0.0:
		return
	_vfx.tick(delta)


func tick_unit(u: Dictionary, delta: float) -> void:
	battle._equip_sys.tally.use_first_of(u, EquipTally.SPIRIT_IDS)   # ④ 装备统计: 本系统的每单位 tick 不分件 ⇒ 记给这只龟身上属于本系统的那件(主场景 tick 块末尾还原)
	if not u.get("alive", false):
		return
	## ★11-12 逐件切统计上下文: 原来整段记给「这只身上第一件灵物」, 同一只带 064 + 060 时伞的回血全记给 064
	##   (用户「水母伞一直都是暂无效果」, 真实两号切磋查实: 两个号都是 064 排在 060 前面)。
	## ★11-13 每一件各推一次(用户「两件相同装备…各自生效」): 各自 7 秒开伞 / 各自跌破 35% 起幽灵护盾。
	##   each_copy 切好份号 / 统计 / 龟身字段(`_parasol_si` `_bladder_si` 按份换装, EquipSystem.UF); 单件逐字不变。
	var es = battle._equip_sys
	if int(u.get("_parasol_si", -1)) >= 0:
		es.each_copy(u, "p2eq_060", func(_si: int) -> void:
			if int(u.get("_parasol_si", -1)) >= 0: _tick_parasol(u, delta))
	if int(u.get("_bladder_si", -1)) >= 0:
		es.each_copy(u, "p2eq_064", func(_si: int) -> void:
			if int(u.get("_bladder_si", -1)) >= 0: _tick_bladder(u, delta))


# ══════════════════════════════════════════════════════════════════════════
#  §060 水母伞 (灵物 · 1 费) —— 用户 §0.5 定稿
#
#  「每 7 秒触发一次: 打开伞, 自身 + 200 码内的队友获得 11/22/35% 伤害减免
#    与 15% 闪避率(固定值, 不随星级变), 持续 2.5 秒; 效果**结束时**携带者回复
#    50/80/130 生命; **然后才**重新开始那 7 秒计时。」
#
#  ⇒ 完整循环 = 2.5 + 7 = 9.5 秒, 减伤覆盖率 26.3%(**不是** 2.5/7)。
#  ★计时是【自管的】: 效果结束才起算下一轮 —— 不能挂现成的 2.5 秒统一节拍。
#  ★减伤是【加法】叠加(用户 §0.5 通用口径), 不是取较大值。
# ══════════════════════════════════════════════════════════════════════════

## 收拢期(秒) —— 效果结束之后才开始数
const PARASOL_IDLE := 7.0
## 张开期(秒)
const PARASOL_OPEN := 2.5
## 庇护半径(码)
const PARASOL_RADIUS := 200.0
## 闪避率 **固定 15%**, 不随星级变(用户明确)
const PARASOL_DODGE := 0.15
## 加在 buffs 上的那条闪避带这个标记, 收伞时按标记精确摘掉。
## ★为什么不用 `_buff(..., 2.5)` 让引擎自己过期: 那条到期时刻走 `battle._t`,
##   而本件的相位走自累加的 delta —— 两把尺子会错开, 出现"伞收了闪避还在"。
##   写进同一个 `u["buffs"]` 通道(= `_recalc_stats` 唯一读的地方), 只是多带一个来源标记。
const PARASOL_BUFF_SRC := "p2eq_060"


func _tick_parasol(u: Dictionary, delta: float) -> void:
	var si: int = int(u["_parasol_si"])
	var stt: Dictionary = u["eq_state"].get(battle._equip_sys.key_of(u, "p2eq_060"), {})
	var t: float = float(stt.get("pa_t", 0.0)) + delta
	var open: bool = bool(stt.get("pa_open", false))
	if not open:
		if t >= PARASOL_IDLE:
			t = 0.0
			open = true
			_parasol_open(u, si, stt)
	else:
		if t >= PARASOL_OPEN:
			t = 0.0
			open = false
			_parasol_close(u, si, stt)
	stt["pa_t"] = t
	stt["pa_open"] = open
	u["eq_state"][battle._equip_sys.key_of(u, "p2eq_060")] = stt


## 伞打开: 自身 + 200 码内队友拿 11/22/35% 减伤 + 15% 闪避
func _parasol_open(u: Dictionary, si: int, stt: Dictionary) -> void:
	battle._audio_sys.sfx_equip("p2eq_060")   # 装备触发声(11-05 音效 v2; 只管声音)
	var dr: float = [0.11, 0.22, 0.35][si]
	var got: Array = []
	for o in battle._targeting._allies_of(u, true):
		if not (o is Dictionary) or not o.get("alive", false):
			continue
		if float(DetMath.dist((o["pos"] as Vector2), u["pos"])) > PARASOL_RADIUS:
			continue
		o["damage_reduction"] = float(o.get("damage_reduction", 0.0)) + dr
		o["_pa_dr"] = float(o.get("_pa_dr", 0.0)) + dr   # 「本局」减伤挡下: 伞那份减伤 + 撑伞的是谁(battle_damage._credit_parasol_block 读; 只动统计)
		o["_pa_by"] = u
		## 来源表 [撑伞者, 份号, 这把伞的减伤](11-13): 同时罩着好几把伞时按各自减伤占比分「减免伤害」账
		var _src: Array = o.get("_pa_src", [])
		_src.append([u, battle._equip_sys.key_of(u, "p2eq_060"), dr])
		o["_pa_src"] = _src
		(o["buffs"] as Array).append({
			"stat": "dodge", "amount": PARASOL_DODGE, "pct": false,
			"until": battle._t + 1.0e9, "src_eq": PARASOL_BUFF_SRC,
		})
		battle._recalc_stats(o)
		got.append(o)
	## ★存的是【单位数组】不是 Dictionary 的键(CLAUDE.md §3.2), 收伞时按 is_same 找回来。
	stt["pa_units"] = got
	stt["pa_dr"] = dr
	## covered 传给演出: 被罩队友每人头顶一簇环绕磷光点(谁在伞下一眼可读)。
	## ★携带者自己不传 —— 它头顶已经有整把伞了, 再加光点是重复读数。
	var others: Array = []
	for o in got:
		if not is_same(o, u):
			others.append(o)
	_vfx.parasol_open(u["pos"], Color(0.55, 0.95, 1.0, 0.9), PARASOL_RADIUS, PARASOL_OPEN, others)


## ★2026-10-11 全项目通读第八条: 伞开着时携带者阵亡 ⇒ 收伞(撤队友减伤/闪避)。原来只在伞自己的计时里收,
##   人死了计时就不跑 ⇒ 伞下队友一直带着 11~35% 减伤 +15% 闪避到本路结束(门禁 verify_item8_batch ④)。
##   由 EquipSystem._eq_on_death 的 060 分支调。
func on_owner_death(u: Dictionary, si: int, stt: Dictionary) -> void:
	if not bool(stt.get("pa_open", false)):
		return
	_parasol_close(u, si, stt)
	stt["pa_open"] = false
	u["eq_state"][battle._equip_sys.key_of(u, "p2eq_060")] = stt


## 伞收拢: 摘掉减伤/闪避, 携带者回复 50/80/130 生命
func _parasol_close(u: Dictionary, si: int, stt: Dictionary) -> void:
	var dr: float = float(stt.get("pa_dr", 0.0))
	for o in stt.get("pa_units", []):
		if not (o is Dictionary):
			continue
		o["damage_reduction"] = maxf(0.0, float(o.get("damage_reduction", 0.0)) - dr)
		var _pdr: float = float(o.get("_pa_dr", 0.0)) - dr
		var _src: Array = o.get("_pa_src", [])
		var _ck60: String = battle._equip_sys.key_of(u, "p2eq_060")
		for j in range(_src.size()):
			if is_same(_src[j][0], u) and str(_src[j][1]) == _ck60:
				_src.remove_at(j)
				break
		if _pdr <= 1e-6:
			o.erase("_pa_dr")
			o.erase("_pa_by")
			o.erase("_pa_src")
		else:
			o["_pa_dr"] = _pdr
			if not _src.is_empty():
				o["_pa_by"] = _src[0][0]
		var bl: Array = o.get("buffs", [])
		for i in range(bl.size() - 1, -1, -1):
			var b = bl[i]
			if b is Dictionary and str((b as Dictionary).get("src_eq", "")) == PARASOL_BUFF_SRC:
				bl.remove_at(i)
				break
		battle._recalc_stats(o)
	stt["pa_units"] = []
	stt["pa_dr"] = 0.0
	if u.get("alive", false):
		## 回血的演出因果: 伞的磷光收束成光流回到身体, 然后数字才落(不是凭空飘个数)。
		_vfx.parasol_heal(u)
		battle._damage._heal(u, [50.0, 80.0, 130.0][si])


## 【闪避触发】伞的 15% 闪避真的挡下一击时: 被攻击者身上闪一记迷你伞快速开合的残影 ——
## 「伞替你挡了一下」。闪避从纯数值变成看得见的时刻(丙层, 用户 2026-08-11 拍板)。
## ★挂在 EquipSystem._eq_on_dodge(每次闪避都走的唯一入口), 只对带伞 buff 的单位生效。
## ★0.25s 每单位节流: 高攻速敌人连闪会刷屏。
func on_parasol_dodge(u: Dictionary) -> void:
	var has_buff := false
	for b in u.get("buffs", []):
		if b is Dictionary and str((b as Dictionary).get("src_eq", "")) == PARASOL_BUFF_SRC:
			has_buff = true
			break
	if not has_buff:
		return
	var _src: Array = u.get("_pa_src", [])
	if not _src.is_empty() and _src[0][0] is Dictionary:
		battle._equip_sys.tally.credit(_src[0][0], str(_src[0][1]), "dodge", 1.0)   # 「本局」伞下闪避次数(每次都记, 不吃下面的演出节流; 几把伞同罩记给最早撑开的那一把)
	elif u.get("_pa_by", null) is Dictionary:
		battle._equip_sys.tally.credit(u["_pa_by"], "p2eq_060", "dodge", 1.0)
	if battle._t - float(u.get("_pflash_t", -10.0)) < 0.25:
		return
	u["_pflash_t"] = battle._t
	_vfx.parasol_dodge_flash(u)


# ══════════════════════════════════════════════════════════════════════════
#  §061 钻孔螺 (灵物 · 2 费) —— 用户 §0.5 定稿(= 用户范例「装备3」)
#
#  「每次普攻命中触发 on-hit: 额外造成**目标最大生命 2/2.5/3%** 的魔法伤害,
#    并叠 **1/1/2 层【破损】**(单目标上限 20 层)。
#    目标**已有 20 层破损**时, 这个 on-hit **转为真实伤害**。」
#
#  ✅ 用户拍板「不要调, 就名字给一个吧」⇒ 以下全部维持:
#     · 破损在 1~19 层**没有任何作用**(纯计数器) —— 已告知用户, 用户不改
#     · **不衰减** / 多携带者**共享层数**(同【腐蚀】) / 转真伤**只作用于本件的 on-hit**
# ══════════════════════════════════════════════════════════════════════════

## 单目标破损上限(用户定稿 20 层)
const BREACH_CAP := 20
## 每次施加的破损层数(11-28 逐件审用户: 1/1/2 → 2/2/3)
const BREACH_ADD := [2, 2, 3]


## 当前破损层数(门禁与演出共用这一个读法)
func breach_of(tgt: Dictionary) -> int:
	return int(tgt.get("breach_stacks", 0))


func _eq_drill_snail(src: Dictionary, tgt: Dictionary, si: int, basic: bool = false) -> void:
	## ★规格「每次普攻命中」(§0.5) —— 技能/浮游炮/演出伤害不触发(2026-08-11 用户报修)。
	if not basic:
		return
	if not tgt.get("alive", false) or float(tgt.get("maxHp", 0.0)) <= 0.0:
		return
	## ★先判"这一击之前"是不是已经 20 层 —— 本次施加的层数不算进这一发的转真伤判定。
	##   写反了的话第 19 层那一发就会提前变真伤(1/1/2 的 2 层刚好跨过去)。
	var was_full: bool = breach_of(tgt) >= BREACH_CAP
	var amount: float = float(tgt["maxHp"]) * [0.02, 0.025, 0.03][si]
	if was_full:
		## 满层 ⇒ 转真实伤害(raw = true), 不吃魔抗
		battle._damage._apply_damage_from(src, tgt, maxi(1, int(round(amount))),
			Color("#ffffff"), 0.0, true, true)
	else:
		battle._damage._apply_damage_from(src, tgt,
			battle._resolve_dmg(src, amount, tgt, true), Color("#8fe3ff"), 0.0, false, true)
	tgt["breach_stacks"] = mini(BREACH_CAP, breach_of(tgt) + int(BREACH_ADD[si]))
	# 演出: 持久裂纹覆盖层(层数读数, Paris 律驱动, 满 20 白热) + 每击钻入闪/壳屑
	_vfx.breach_overlay(tgt, breach_of(tgt))
	_vfx.drill_flash(tgt["pos"])


# ══════════════════════════════════════════════════════════════════════════
#  §062 螳螂虾钳 (灵物 · 2 费) —— 2026-11-11 用户大重做(取代 08-05 的「闪避后强化下一次普攻、2 秒冷却」)
#
#  「改为释放技能后下一次攻击造成额外的物理伤害…这一部分的物理伤害与技能释放消耗的龟能数有关。每消耗一点龟能，
#    都会使该伤害提升百分之一，并且携带者会回复此次伤害造成的伤害值的百分之四十…一星是百分之六十攻击力加百分之三
#    目标最大生命值，二星是百分之九十攻击力加上目标百分之五最大生命值，三星是百分之一百四十攻击力加上目标百分之九最大生命值」
#
#  ✅ 用户确认的口径(11-11):
#     ① 回血只算这段额外伤害的 40%(不含普攻本体)。
#     ② 放了两个技能才普攻, 只强化一次; 龟能按最近那次技能算(不叠)。
#     ③ 这段伤害可以暴击(走 _resolve_dmg: 吃护甲 + 掷暴击)。
#     ④ 被闪避掉算用掉: 普攻【出手】时就取出这一发(_eq_on_basic_attack), 命中才结算; 没打中下一次出手时清掉。
#     ⑤ 没有冷却(放一次技能最多强化一次普攻)。
#     ⑥ 额外这段不再触发 on-hit(from_equip = true), 防与 061 破损 / 剑士追打自激(沿用 08-05 口径③)。
# ══════════════════════════════════════════════════════════════════════════

## 额外物理伤害: 攻击力系数 / 目标最大生命值比例(按星级)
const MANTIS_ATK := [0.60, 0.90, 1.40]
const MANTIS_HP := [0.03, 0.05, 0.09]
## 这次技能每消耗 1 点龟能, 额外伤害提高的比例
const MANTIS_PER_ENERGY := 0.01
## 回血占【这段额外伤害】的比例
const MANTIS_LEECH := 0.40


## 放技能 → 蓄一发; 龟能记这次技能的消耗(再放技能就覆盖成最近那次, 不叠 —— 口径②)。
func _eq_mantis_ready(u: Dictionary, _si: int) -> void:
	var stt: Dictionary = u["eq_state"].get(battle._equip_sys.key_of(u, "p2eq_062"), {})
	var stype: String = cast_stype(u)
	stt["emp_ready"] = true
	stt["emp_energy"] = float(battle._skill_cost(u, stype)) if stype != "" else 0.0
	u["eq_state"][battle._equip_sys.key_of(u, "p2eq_062")] = stt
	_vfx.mantis_ready(u)   # 待命: 两侧举起锤状掌节 + 脚边虹彩光晕(玩家看得出下一击有强化)


## 普攻出手 → 取出这一发(口径④: 被闪避也算用掉 —— 这里就把 ready 清了, 没蓄的出手顺手清掉上一次没打中的)。
func _eq_mantis_arm(u: Dictionary) -> void:
	var stt: Dictionary = u["eq_state"].get(battle._equip_sys.key_of(u, "p2eq_062"), {})
	var go: bool = bool(stt.get("emp_ready", false))
	stt["emp_armed"] = go
	if go:
		stt["emp_ready"] = false
		stt["emp_armed_energy"] = float(stt.get("emp_energy", 0.0))
		_vfx.mantis_consume(u)   # 收待发指示(出手即用掉)
	u["eq_state"][battle._equip_sys.key_of(u, "p2eq_062")] = stt


## 普攻命中 → 这一发出手时取出了, 就打出额外段并回血。
## ★消费点在 on-hit: 远程弹道命中时刻才拿得到目标; basic 由分派传入, 只认普攻(【普攻】规格·2026-08-11)。
func _eq_mantis_strike(src: Dictionary, tgt: Dictionary, _dmg: int, si: int, basic: bool = false) -> void:
	if not basic:
		return
	var stt: Dictionary = src["eq_state"].get(battle._equip_sys.key_of(src, "p2eq_062"), {})
	if not bool(stt.get("emp_armed", false)) or not tgt.get("alive", false):
		src["eq_state"][battle._equip_sys.key_of(src, "p2eq_062")] = stt
		return
	stt["emp_armed"] = false
	src["eq_state"][battle._equip_sys.key_of(src, "p2eq_062")] = stt
	var mult: float = 1.0 + MANTIS_PER_ENERGY * float(stt.get("emp_armed_energy", 0.0))
	var base: float = (float(src.get("atk", 0.0)) * MANTIS_ATK[si] + float(tgt.get("maxHp", 0.0)) * MANTIS_HP[si]) * mult
	## 物理伤害 ⇒ 吃护甲、可暴击(口径③); from_equip 防自激(口径⑥)
	var extra: int = battle._resolve_dmg(src, base, tgt, false)
	battle._damage._apply_damage_from(src, tgt, extra, Color("#ffd27a"), 0.0, false, true)
	## 口径①: 只回这段额外伤害的 40%
	battle._damage._heal(src, float(extra) * MANTIS_LEECH)
	src["_mantis_n"] = int(src.get("_mantis_n", 0)) + 1
	_vfx.mantis_hit(tgt["pos"], src["pos"])   # 掌节冲入 → 星芒 → 冲击环 + 空化气泡 → 溃灭二次闪 → 壳屑
	_vfx.mantis_heal(src, tgt["pos"])         # 40% 吸血: 携带者身上升起绿色光柱(11-28 逐件审, 原借 060 的通用绿点)


# ══════════════════════════════════════════════════════════════════════════
#  §063 灵火 (灵物 · 3 费) —— 用户 §0.5 定稿
#
#  「① 释放技能后获得 **30/60/100% 攻速**, 持续 **本次技能消耗的龟能 × 0.03** 秒。
#    ② 携带者的普攻会对敌人施加一个【环】; 敌人身上有 **3 个环**时环被引爆,
#       该敌人受到 **25/40/70 真实伤害**。」
#    ★数值已被用户两次改写(见下方 RING_FLAT 注释): 现为
#      **15/30/50 + 0.8×ATK + 目标 2.5/4/6% 最大生命值** 真实伤害。
#
#  ★覆盖率恒定 40%, 与龟无关 —— 不是调出来的, 是 0.03 这个系数自带的性质:
#    充满龟能要 `消耗 × 0.075` 秒(RealtimeBattle3DScene._skill_cd),
#    而加成持续 `消耗 × 0.03` ⇒ 0.03 ÷ 0.075 = **40%**。贵技能挂得久、也更久才能再放。
#  ✅ 三条默认口径(用户「锁好」时未反对): 【环】不衰减 / 多携带者共享同一目标身上的环 /
#     引爆的真实伤害不再触发 on-hit。
# ══════════════════════════════════════════════════════════════════════════

## 持续时间 = 本次技能消耗龟能 × 这个系数(用户原话)
const RING_SEC_PER_ENERGY := 0.05   # 11-28 逐件审用户「持续时间需要加强」: 0.03 → 0.05(覆盖率 40% → 67%)
## 推导: 覆盖率 = 加成持续 ÷ 充满龟能所需 = RING_SEC_PER_ENERGY ÷ CD_FACTOR。
## ★与龟无关(消耗在分子分母里约掉了) —— 文案里那个"恒定 40%"说的就是它。
const _SE := preload("res://scripts/systems/skill_energy.gd")
const RING_COVERAGE := RING_SEC_PER_ENERGY / _SE.CD_FACTOR
## 引爆需要的环数
const RING_TRIGGER := 3
## 引爆伤害 = 定额 + 携带者ATK× + 百分比×【目标】最大生命。
##   · 用户 2026-08-31: 「三环伤害改为 25/40/70+目标 2/3/5%最大生命值真实伤害」(原为纯定额)
##   · 用户 2026-09-30: 「灵火的引爆伤害变为 15/30/50+0.8ATK+目标 2.5/4/6%最大生命值真实伤害」
##     ⇒ 定额下调 25/40/70 → 15/30/50, 新增 0.8×ATK 一段, 目标生命 2/3/5% → 2.5/4/6%。
## ★三个常量放【一处】—— 036 温泉蛋刚踩过"同一个数存两份必漂"的坑(它有两个写入点)。
##   这里只有一个写入点, 但门禁会拿这三个表当分母, 所以仍然只许存在这一份。
## ★百分比读的是【目标】的 maxHp 不是携带者的 —— 需求原话是"目标 2.5/4/6%最大生命值"。
## ★ATK 段读的是【携带者】的 atk, 且**不过 `_resolve_dmg`** —— 整段是**真实伤害**
##   (`_apply_damage_from(..., raw = true)`), 真伤两抗都不吃。
##   memory [[fb-damage-type-is-wiring-not-color]]: 类型是接线不是颜色 —— 这一段既然是真伤,
##   ATK 部分也不许悄悄去吃魔抗/护甲。
const RING_FLAT := [15.0, 30.0, 50.0]
const RING_ATK_COEF := 0.8
const RING_MAXHP_PCT := [0.025, 0.04, 0.06]


## 从 `u["pending"]` 取本次施放的技能类型。
## ★状态机在前摇结束时把 `pending` 置成 `"K:<stype>"`(RealtimeBattle3DScene:2403/2409),
##   然后才调 `_eq_on_cast` —— 这一段之间没有任何地方改写 pending, 所以它就是"本次这一技"。
##   ⚠ 诚实记录: 钩子签名 `_eq_on_cast(u, tgt)` **不带 stype**, 而给它加一个参数要动
##     RealtimeBattle3DScene(本批不许碰)。读 pending 是当前唯一不改主场景的取法。
func cast_stype(u: Dictionary) -> String:
	var p: String = str(u.get("pending", ""))
	return p.substr(2) if p.begins_with("K:") else ""


func _eq_whale_haste(u: Dictionary, si: int) -> void:
	var stype: String = cast_stype(u)
	if stype == "":
		return
	var cost: float = float(battle._skill_cost(u, stype))
	var sec: float = cost * RING_SEC_PER_ENERGY
	if sec <= 0.0:
		return
	var want: float = 1.0 + [0.30, 0.60, 1.00][si]
	## ★`haste_mult`/`haste_until` 是【单槽·限时】攻速通道(祝福等也写它) ⇒ 直接赋值会互相盖。
	##   取"倍率更大的那个 + 到期更晚的那个", 既不吞别人的强 buff, 也不被别人吞掉。
	var live: bool = battle._t < float(u.get("haste_until", 0.0))
	if not live or want >= float(u.get("haste_mult", 1.0)):
		u["haste_mult"] = want
	u["haste_until"] = maxf(float(u.get("haste_until", 0.0)), battle._t + sec)
	u["_whale_cast_n"] = int(u.get("_whale_cast_n", 0)) + 1
	_vfx.whale_haste(u, sec)   # 攻速期读数: 升泡流冒够 buff 全程


## 三环引爆的伤害 = 定额 + 携带者ATK× + 百分比×【目标】最大生命 (纯函数, 门禁直接调它验数)。
## ★★抽成独立函数而不是写在调用处, 是因为 CLAUDE.md §3.5 的教训:
##   要验的数值不许只存在于"演出/结算链的中间某一行" —— 那样门禁只能靠打一场真战斗去撞它。
## ★签名 2026-09-30 加了 `src` —— ATK 段要读【携带者】的攻击力。
##   ⚠ 加参数那次特意回头核了唯一调用点也传了 src(memory: 改了签名而函数体还在读旧来源 ⇒ 全绿)。
func _ring_boom_dmg(src: Dictionary, tgt: Dictionary, si: int) -> float:
	return (RING_FLAT[si]
		+ float(src.get("atk", 0.0)) * RING_ATK_COEF
		+ float(tgt.get("maxHp", 0.0)) * RING_MAXHP_PCT[si])


## 普攻命中 → 挂一个环; 满 3 个引爆【定额 + %目标最大生命】真伤并清零。
## ★(2026-08-11 已根治)旧注释「技能伤害也会挂环」—— v0.19.100 的 basic 管线标已闸住。
##   原因同上(管线没有"这一段是普攻"的标记), 且与 061 破损、083 细剑同口径。
func _eq_whale_ring(src: Dictionary, tgt: Dictionary, si: int, basic: bool = false) -> void:
	## ★规格「携带者的普攻施加环」(§0.5) —— 技能不施环(2026-08-11 用户报修)。
	if not basic:
		return
	if not tgt.get("alive", false):
		return
	var n: int = int(tgt.get("whale_rings", 0)) + 1
	if n >= RING_TRIGGER:
		tgt["whale_rings"] = 0
		battle._damage._apply_damage_from(src, tgt, maxi(1, int(round(_ring_boom_dmg(src, tgt, si)))),
			Color("#ffffff"), 0.0, true, true)
		tgt["_ring_boom_n"] = int(tgt.get("_ring_boom_n", 0)) + 1
		_vfx.whale_detonate(tgt)   # 叠环归心收缩 + 星形爆闪(旧通用 skill_ring 圆已废)
	else:
		tgt["whale_rings"] = n
		## 加环 = 大环贴地收拢落位(用户三改; 上升涡环演出废弃, 物理纯函数留给门禁) + 持久叠环
		_vfx.whale_ring_apply(tgt, n)
		_vfx.whale_stack(tgt, n)


# ══════════════════════════════════════════════════════════════════════════
#  §064 溺者符囊 (灵物 · 4 费) —— 用户 §0.5 定稿
#
#  「携带者**首次**生命值降低到 **35%** 以下时, 获得 **50/80/160% 最大生命值**的
#    【幽灵护盾】。这个特殊护盾会在 **20 秒**内慢慢衰减。持有该特殊护盾时会获得
#    **15% 闪避率**和 **30/60/120 双抗**(护甲 + 魔抗)。
#    该特殊护盾**被打破时会爆炸**, 使 **300 码内**的敌人被施加 **4 秒的诅咒效果**。」
#
#  ✅ 用户拍板的四条口径(2026-08-05「衰减也算, 线性, 每路, 行」):
#     ① **自然衰减到 0 也算"被打破"** ⇒ 只要护盾触发过, 爆炸**必定发生**。
#     ② **线性衰减** —— 每秒掉总量的 1/20。
#     ③ **「首次」= 每路一次**(换路重置)。
#     ④ 名字 **溺者符囊**; 原名「深渊招魂螺」作废, 新设计里没有亡魂。
#
#  ★衰减与吸收**不自己实现**: 走共用基建 SpecialBalance(battle._spec), 契约 §2。
#    `on_break` 的 reason 是 "damage"(被打光) 还是 "decay"(自然衰减完) **都要炸** ⇒ 不判 reason。
#  ★【诅咒】是**已有机制**, 走 battle._damage._add_curse(按秒不按层, 每秒 5% 最大生命真伤)。
# ══════════════════════════════════════════════════════════════════════════

## SpecialBalance 里这条余额的 key
const GHOST_KEY := "p2eq_064_ghost"
## 触发血线(用户: 首次降到 35% 以下)
const GHOST_HP_LINE := 0.35
## 线性衰减总时长(秒)
const GHOST_DECAY := 20.0
## 持有期间的闪避率(固定值)
const GHOST_DODGE := 0.15
## 爆炸半径(码)
const GHOST_BURST_R := 300.0
## 诅咒时长(秒) —— 4 秒 × 每秒 5% 最大生命 = 目标最大生命的 20% 真伤
const GHOST_CURSE_SEC := 4.0
## 幽灵护盾的闪避 buff 来源标记(同 060 的做法, 破盾时按标记精确摘掉)
const GHOST_BUFF_SRC := "p2eq_064"


## 每帧: 只做"首次跌破 35%"这一件事。★每路一次靠 `eq_state`(换路整体重建)。
## ⚠ 诚实记录: 契约 §3 说主会话会提供 `battle._equip_sys.hp_line(...)` 通用阈值线,
##   但我实现到这里时它**还不存在**; 而本件本来就要一个每帧钩(与 060 共用),
##   所以就地判了。若将来统一到 hp_line, 把这四行换成一次注册即可, 行为完全相同。
func _tick_bladder(u: Dictionary, _delta: float) -> void:
	var stt: Dictionary = u["eq_state"].get(battle._equip_sys.key_of(u, "p2eq_064"), {})
	if not bool(stt.get("ghost_fired", false)):
		if float(u.get("maxHp", 0.0)) > 0.0 and float(u["hp"]) < float(u["maxHp"]) * GHOST_HP_LINE:
			stt["ghost_fired"] = true
			u["eq_state"][battle._equip_sys.key_of(u, "p2eq_064")] = stt
			_ghost_grant(u, int(u["_bladder_si"]))
			stt = u["eq_state"].get(battle._equip_sys.key_of(u, "p2eq_064"), {})
	u["eq_state"][battle._equip_sys.key_of(u, "p2eq_064")] = stt
	## ★血条浮囊珊瑚段: 余额每帧镜像进单位字段(HpBar 只认 f 的字段, 拿不到 battle._spec)。
	##   吸收 / 衰减 / 破盾全走 SpecialBalance, 这里只抄读数; 开盾那一步就有值(上面不 return)。
	## 血条上的幽灵护盾段 = 各件之和(11-13: 每件一份余额, 键见 _ghost_key_of)
	var _gsum: float = 0.0
	for _c in EquipCk.copies(u, "p2eq_064"):
		_gsum += battle._spec.val(u, _ghost_key_of(str(_c[0])))
	u["_ghostShieldVal"] = _gsum if _gsum > 0.0 else battle._spec.val(u, GHOST_KEY)
	## 浮囊演出跟着真实余额瘪下去 —— 演出不自己算衰减(两套真相会打架)
	var h = stt.get("ghost_vfx", null)
	if h is Dictionary and not (h as Dictionary).is_empty():
		var v: float = battle._spec.val(u, _ghost_key_of(battle._equip_sys.key_of(u, "p2eq_064")))
		var m: float = maxf(float(stt.get("ghost_max", 1.0)), 0.001)
		_vfx.set_bladder_frac(h, v / m)


func _ghost_grant(u: Dictionary, si: int) -> void:
	var amt: float = float(u["maxHp"]) * [0.50, 0.80, 1.60][si]
	var res: float = [30.0, 60.0, 120.0][si]
	var stt: Dictionary = u["eq_state"].get(battle._equip_sys.key_of(u, "p2eq_064"), {})
	stt["ghost_max"] = amt
	stt["ghost_res"] = res
	u["eq_state"][battle._equip_sys.key_of(u, "p2eq_064")] = stt
	## 双抗走 base_def/base_mr(= _recalc_stats 的唯一入料口), 闪避走 buffs 通道
	u["base_def"] = float(u.get("base_def", 0.0)) + res
	u["base_mr"] = float(u.get("base_mr", 0.0)) + res
	(u["buffs"] as Array).append({
		"stat": "dodge", "amount": GHOST_DODGE, "pct": false,
		"until": battle._t + 1.0e9, "src_eq": GHOST_BUFF_SRC,
	})
	battle._recalc_stats(u)
	var _gck: String = battle._equip_sys.key_of(u, "p2eq_064")   # 份号: 每件一份余额, 破盾只撤这一件给的(11-13)
	battle._spec.grant(u, _ghost_key_of(_gck), amt, {
		"decay_sec": GHOST_DECAY,
		"on_break": func(uu, _k, _reason): _ghost_break(uu, si, _gck),
	})
	battle._equip_sys.tally.credit(u, battle._equip_sys.key_of(u, "p2eq_064"), "shield", amt)   # ④ 装备统计: 幽灵护盾是 SpecialBalance 余额、不走 `_grant_shield` ⇒ 按发放量直接记
	stt = u["eq_state"].get(battle._equip_sys.key_of(u, "p2eq_064"), {})
	## ★★颜色从 (0.72, 0.86, 1.00) 推深到 (0.30, 0.62, 1.00)。
	##   原色饱和度只有 0.28 —— **对黑底来说就是白**。A/B 实测(2026-08-11):
	##   即使改成只画正面, 它自己画的像素里仍有 **42% 低饱和**。
	##   095 那一轮的结论: **亮度要靠 alpha 给, 不能靠把颜色推淡** ——
	##   半透明的近白在黑底上合成出来就是灰/白。
	stt["ghost_vfx"] = _vfx.float_bladder(u["pos"], Color(0.30, 0.62, 1.00, 0.85), u)   # ★颜色推深: 见下
	u["eq_state"][battle._equip_sys.key_of(u, "p2eq_064")] = stt


## 份号 → 这一件的幽灵护盾余额键(第 1 件 = 原键, 逐字不变)。
func _ghost_key_of(ck: String) -> String:
	var i: int = ck.find(EquipCk.CK_SEP)
	return GHOST_KEY if i < 0 else GHOST_KEY + ck.substr(i)


## 破盾(被打光 **或** 自然衰减完 —— 两种都炸)
func _ghost_break(u: Dictionary, _star_i: int, ck: String = "") -> void:
	if ck == "":
		ck = battle._equip_sys.key_of(u, "p2eq_064")
	var stt: Dictionary = u["eq_state"].get(ck, {})
	var res: float = float(stt.get("ghost_res", 0.0))
	u["base_def"] = maxf(0.0, float(u.get("base_def", 0.0)) - res)
	u["base_mr"] = maxf(0.0, float(u.get("base_mr", 0.0)) - res)
	var bl: Array = u.get("buffs", [])
	for i in range(bl.size() - 1, -1, -1):
		var b = bl[i]
		if b is Dictionary and str((b as Dictionary).get("src_eq", "")) == GHOST_BUFF_SRC:
			bl.remove_at(i)
			break
	battle._recalc_stats(u)
	var h = stt.get("ghost_vfx", null)
	if h is Dictionary:
		_vfx.drop(h)
	stt["ghost_vfx"] = null
	stt["ghost_res"] = 0.0
	u["_ghostShieldVal"] = 0.0   # 破盾同一步血条段归零(不等下一帧镜像)
	u["eq_state"][ck] = stt
	var n := 0
	for o in battle._targeting._enemies_of(u):
		if not (o is Dictionary) or not o.get("alive", false):
			continue
		if float(DetMath.dist((o["pos"] as Vector2), u["pos"])) > GHOST_BURST_R:
			continue
		var _tp: Array = battle._equip_sys.tally.push(u, ck)   # ④ 装备统计: 破盾可能发生在对方的伤害结算里 ⇒ 诅咒 DoT 条目打「携带者 · 064」的标
		battle._damage._add_curse(o, GHOST_CURSE_SEC, u)
		battle._equip_sys.tally.pop(_tp)
		n += 1
	u["_ghost_burst_n"] = int(u.get("_ghost_burst_n", 0)) + 1
	u["_ghost_cursed_n"] = int(u.get("_ghost_cursed_n", 0)) + n
	## 演出与诅咒同一步: 浮囊炸开 + 诅咒水波第 0 帧泡沫外沿就在 GHOST_BURST_R(tools/assetgen/blender_bladder_fx.py)
	_vfx.bladder_pop(u["pos"], u)
	_vfx.curse_wave(u["pos"], GHOST_BURST_R)
