class_name BattleDamage
extends RefCounted
## 战斗结算: 两伤害路(_apply_damage DoT/真伤 + _apply_damage_from 普攻/技能·§3.3)+治疗/护盾/buff/眩晕/击退/DoT机制(含crit/dodge RNG·确定性核心)
## 类内名不变;外部名加 battle.

var battle

func _init(b) -> void:
	battle = b

## ★★★2026-08-22【伤害类型哨兵】—— 用户:「物理伤害被跳成了蓝色数字, 这是很严重的 bug, 得彻查」
##
## 【架构上的病】飘字颜色只看全局 `battle._last_dmg_type`(物红/魔蓝/真白),
##   而**只有 `_resolve_dmg` 会写它**; `_apply_damage` / `_apply_damage_from` 只读不写。
##   ⇒ 任何不先调 `_resolve_dmg` 的伤害, 颜色就**继承上一次别人的**。
##   全仓实测: 230 个伤害调用点里, 上游 30 行内没有任何东西设过类型的有 **158 处(69%)**。
##
## 【为什么要哨兵而不是直接改 158 处】那 158 处里很多**碰巧是对的**
##   (上一次刚好也是同类型)。不先筛就动手, 等于在正确的地方白干、还可能改错。
##   ⇒ 哨兵: `_resolve_dmg` 置 fresh=true, 伤害落地时取用并清掉。
##     落地时发现 fresh 已经是 false ⇒ 这一发的类型是**捡来的**, 记一笔。
## ★只在 `DMGSENTINEL=1` 时记账 —— 正式对局零开销。
var _dt_fresh := false
var _dt_stale: Dictionary = {}          # "来源标签" → 捡类型的次数
var _dt_total := 0                      # 分母: 一共取用了几次类型(N=0 是空检查, 不是通过)
## ★哨兵的第二只眼: `_dt_fresh` 只能发现"没人设过类型", 发现不了
##   "**别人刚设了、被我捡走**"(同一帧里另一发伤害先 _resolve_dmg 了)。
##   ⇒ `_resolve_dmg` 顺手记下"这份类型是算给谁的"; 取用时目标对不上 = 捡了别人的。
var _dt_owner = null
var _dt_wrongowner: Dictionary = {}     # 归属不符(比 fresh 更严)的记账
## ★哨兵的第三只眼(2026-08-29): 前两只都只管【飘字颜色对不对】,
##   管不了**这一发到底吃没吃护甲/魔抗**。
##   `_resolve_dmg` 才是算护甲的地方(effective_resist / resist_multiplier);
##   `_mitigate_incoming` 只算【受害者侧修正】(flat_dr / 钻石 / 岩层 / 易伤 …; 减伤属性 damage_reduction 不在这里),
##   **它没有护甲公式** —— 所以 `raw=false` 只保证"吃减伤", 不保证"吃护甲"。
##   ⇒ 一发伤害只要没经过 `_resolve_dmg`, 它就是【无视护甲与魔抗】的定额伤害,
##     而文案很可能写着"物理伤害"。用户 2026-08-27:「物理伤害为啥不吃护甲啊」。
##   ⇒ 记账点仍在产品自己取用类型的那一行, 不是我插的标记: 新写的伤害代码
##     只要绕开 `_resolve_dmg` 就会被记上, 我不需要预先知道它存在。
## 灵物触手 = 独立出手方(用户 11-11「所有触手打的伤害不都是归触手的吗？跟龟有什么关系」→「出手要改成独立出手，对，没错」):
##   拍击走无出手者的 _apply_damage(不吃任何龟的暴击 / 穿甲 / 增伤, 不触发吸血 / 反伤 / 装备, 不进任何龟的 _st_dealt ⇒
##   钩爆 / 香炉石 / 猎龟令都不再算它)。spirit_src = 本方挂账的那只单位(只用来把这一下记进 _st_spirit_dealt, 战报 / 结算表单列「灵物触手」)。
var spirit_src = null
var _dt_resolved := false               # 这份类型是 _resolve_dmg 算出来的(吃护甲), 还是 set_dtype 声明的(不吃)
var _dt_unmitigated: Dictionary = {}     # "来源标签" → 没走 _resolve_dmg 的次数


## 取用伤害类型。★返回值就是飘字要用的类型; 顺带把 fresh 消费掉。
## 哨兵报告 —— 由 tests/verify_dmg_type_sentinel 调。
func sentinel_report() -> Dictionary:
	return _dt_stale.duplicate()

## 分母。★memory [[fb-verify-check-can-fail]]: 报"0 分歧"前必须打印分母。
func sentinel_total() -> int:
	return _dt_total


## 归属不符的记账(比 `_dt_stale` 更严: 连"捡了同帧别人刚算的类型"也算)。
func sentinel_wrongowner() -> Dictionary:
	return _dt_wrongowner.duplicate()


## 【没走 `_resolve_dmg`】的记账 —— 这些伤害**不吃护甲也不吃魔抗**, 哪怕文案写着物理。
func sentinel_unmitigated() -> Dictionary:
	return _dt_unmitigated.duplicate()


## ★★不走 `_resolve_dmg` 但类型是确定的那些伤害, **一律用这个**声明类型, 别手写
##   `battle._last_dmg_type = ...`。手写会漏掉 fresh / owner 两个记账位, 于是
##   哨兵既看不出问题、也统计不准(2026-08-22 实测: 我自己修的几处就是这样进的"归属不符"名单)。
##   典型场景: 弹道命中还原发射时的类型、冲击波扩张到才命中、%maxHp 的定额伤害。
## `crit`: 传 null = 不动暴击态(DoT/定额伤害这类本来就无暴击的场合);
##   传 bool = 一起还原。★暴击态 `_last_atk_crit` 与类型是**同一个生产者**(_resolve_dmg)
##   在同一行写的, 病也一样: 弹道飞行途中被别人的伤害改掉, 命中时捡到别人的暴击。
##   实测(2026-08-22 探针): 51 发弹道命中里 12 发(24%)的暴击标记是捡来的。
##   后果不止显示 —— 忍者斩击的流血层数就读它(暴击 3 层/否则 2 层), 是玩法。
## `resolved`: 这一发【已经算过护甲/魔抗】了吗。默认 false ——
##   "声明类型" ≠ "算过护甲"。但有两类场合它确实算过, 必须显式传 true, 否则第三只眼误报:
##   ① `_phys_after_armor()` 算的段(手里剑物理段 / 幽魂触碰物理段) —— 它就是护甲公式本身
##   ② 弹道: 伤害在【发射时】用 `_atk_dmg` 算好, 命中时只是还原类型
##      (`_push_proj` 顺手把发射那一刻的 `_dt_resolved` 一起存进 `dtype_resolved`)
func set_dtype(t: String, victim, crit = null, resolved: bool = false) -> void:
	battle._last_dmg_type = t
	if crit != null:
		battle._last_atk_crit = bool(crit)
	_dt_fresh = true
	_dt_owner = victim
	_dt_resolved = resolved         # ★声明类型 ≠ 算过护甲 —— 见 `_dt_resolved` 头注

## `is_raw` 的那些**不算**捡类型: 真伤飘字恒为白, 与 `_last_dmg_type` 无关(下面 `_dt` 里
## 直接写死 "true")。不排掉的话哨兵会把海盗钩索/训龟大师这类纯真伤记成问题, 淹掉真的。
func _take_dtype(who: String, is_raw: bool = false, victim = null) -> String:
	if OS.has_environment("DMGSENTINEL"):
		_dt_total += 1
		if not is_raw and victim != null and not is_same(_dt_owner, victim):
			_dt_wrongowner[who] = int(_dt_wrongowner.get(who, 0)) + 1
		## ★第三只眼: 这一发没走 `_resolve_dmg` ⇒ 不吃护甲/魔抗。标签取法与 `_dt_stale` 同款
		##   (get_stack 拿 文件:行号, 一轮就定位到那一行, 不靠反复跑去凑随机阵容)。
		if not is_raw and not _dt_resolved:
			var _su: Array = get_stack()
			var _utag: String = who
			if _su.size() >= 3:
				var _up := PackedStringArray()
				for _j in range(2, mini(4, _su.size())):
					var _uf: Dictionary = _su[_j]
					_up.append("%s:%d" % [str(_uf.get("source", "?")).get_file(), int(_uf.get("line", 0))])
				_utag = "%s  (%s)" % [" ← ".join(_up), who]
			_dt_unmitigated[_utag] = int(_dt_unmitigated.get(_utag, 0)) + 1
	if not _dt_fresh and not is_raw and OS.has_environment("DMGSENTINEL"):
		## ★标签要能【直接定位到那一行】。原来只记 "来源龟→目标龟", 结果每跑一轮
		##   随机出来的阵容不同 ⇒ 名单每轮都变, 靠反复跑去凑齐是在赌。
		##   `get_stack()` 在带调试器的运行里给出真实调用栈 ⇒ 一轮就拿到 文件:行号。
		##   (导出版拿不到栈, 退回龟名标签; 哨兵本来就只在 DMGSENTINEL 下开。)
		## 栈: [0]=_take_dtype [1]=_apply_damage_from 本身 [2]=真正的调用者。
		## 再带上 [3] —— 因为有 `_apply_basic_hit_from` 这类薄包装, [2] 会停在包装上。
		var _st: Array = get_stack()
		var _tag: String = who
		if _st.size() >= 3:
			var _parts := PackedStringArray()
			for _i in range(2, mini(4, _st.size())):
				var _fr: Dictionary = _st[_i]
				_parts.append("%s:%d" % [str(_fr.get("source", "?")).get_file(), int(_fr.get("line", 0))])
			_tag = "%s  (%s)" % [" ← ".join(_parts), who]
		_dt_stale[_tag] = int(_dt_stale.get(_tag, 0)) + 1
	## ★★结构性保险(2026-08-22): 没人给这一发定类型时, **不许继承上一发别人的**。
	##   继承 = 同一件效果这次跳红、下次跳蓝、暴击时跳紫, 玩家看到的是随机色
	##   (用户原话:「有的时候物理伤害被跳成了蓝色数字」)。
	##   回落到 `physical` 至少是**确定**的, 而且与 `VisualConstants.cls_for` 对未知类型
	##   的既有回落一致(红)。真正该是魔法/真伤的那几处仍会被上面的哨兵点名, 逐个修到 0;
	##   但在修完之前, 玩家不会再看到"看运气的颜色"。
	##   ⚠ 这道保险**不能替代**哨兵 —— 它只保证确定性, 不保证正确性。
	var _stale_now: bool = not _dt_fresh and not is_raw
	_dt_fresh = false
	_dt_resolved = false
	return "physical" if _stale_now else battle._last_dmg_type

## 伤害统计的分桶归属: 输出归攻击者、承受归目标, 按【真实伤害类型】分桶(不是按 col ——
## col 是主题色, 大量物理攻击传偏蓝色, 按颜色判会把它们全算成法术)。
## ★抽成独立函数: 它是纯记账, 与伤害结算零耦合(CLAUDE.md §5「不在 _sim_step 调用链上的
##   不进主体」的同一条判据), 顺带让 _apply_damage_from 回到 250 行架构预算内。
func _record_buckets(src, u: Dictionary, dmg: int, bkt: String, was_crit: bool) -> void:
	if src is Dictionary and src.has("side") and not is_same(src, u):
		src["_st_dealt"] = int(src.get("_st_dealt", 0)) + dmg
		battle._st_add_type(src, "_st_dealt_by_type", bkt, dmg)
		if was_crit:
			src["_st_crit"] = int(src.get("_st_crit", 0)) + 1
	if src == null and spirit_src is Dictionary and not is_same(spirit_src, u):   # 灵物触手(无出手者)这一下记进本方挂账单位的灵物份额
		spirit_src["_st_spirit_dealt"] = int(spirit_src.get("_st_spirit_dealt", 0)) + dmg
		battle._st_add_type(spirit_src, "_st_spirit_by_type", bkt, dmg)
	u["_st_taken"] = int(u.get("_st_taken", 0)) + dmg
	battle._st_add_type(u, "_st_taken_by_type", bkt, dmg)
	battle._equip_sys.tally.on_damage(src, u, dmg, bkt)   # ④ 装备统计: 两条伤害路都经过这里(CLAUDE.md §3.3), 记一处=两条都记


## 【额外真伤】记账: 墨迹 / 金弹·火控 / 腐蚀这类「在名义伤害之外另加进扣血」的真伤, 统一走这里。
## ★由来(2026-09-15 第九批 D3): 墨迹早就这么记了(单独进账 + 真伤分桶), 金弹与腐蚀却只加进扣血、不进账 ⇒
##   一段 100 带 60% 金弹, 目标掉血 160 而 `_st_taken`/`_st_dealt` 只 +100; 085 压电按账差分, 该转 30 实转 15。
##   三处各抄一份记账就是第三次手抄(memory fb-hand-rolled-copies-drift) ⇒ 抽成这一个。
## 灵物触手的物理减免: 只看目标护甲(含削甲通道)/ 减伤属性 / 虚化 —— 与 _resolve_dmg 同一套公式, 去掉出手者的暴击 / 穿甲 / 增伤
##   (受害者侧 _mitigate_incoming 由 _apply_damage 自己再过一次, 与另一条路同口径)。
func spirit_phys(raw: float, tgt: Dictionary) -> float:
	var tdef: float = float(tgt["def"]) * (battle.WHISTLE_SHRED_MULT if battle._t < float(tgt.get("def_shred_until", 0.0)) else 1.0)
	var d: float = raw * DamageMath.resist_multiplier(DamageMath.effective_resist(tdef, 0.0, 0.0))
	d *= DamageMath.dr_mult(float(tgt.get("damage_reduction", 0.0)))
	if battle._t < float(tgt.get("phase_until", 0.0)):
		d *= GhostSystem.PHASE_MULT
	set_dtype("physical", tgt, false, true)   # 物理(飘字红)、不暴击、算过护甲 —— 原来 _resolve_dmg 顺手设, 独立后要自己声明(verify_spirit_dmg_color)
	return d


## 060 水母伞「本局」的「减伤挡下」(用户 11-12「补个回血…补个格挡，以减免伤害」):
##   伞下单位身上记着伞那份减伤 `_pa_dr` 和撑伞的 `_pa_by`(eq_spirit_batch 开伞写、收伞撤)。
##   这一段落地时的伤害已经乘过总减伤 ⇒ 没有伞那份时本该是 dmg × dr_mult(总 − 伞) / dr_mult(总), 差值就是伞挡掉的。
##   真实伤害不吃减伤 ⇒ 不算。★只写统计(_st_eq), 不碰结算。
##   已知近似: 极少数不经五个减伤函数(_resolve_dmg / _phys_after_armor / _magic_after_mr / _dot_after_resist / spirit_phys)直接传进来的固定伤害也按这个比例折算。
## 011 溢出转盾的「本局」账: 同名多件各一份上限(相加) ⇒ 按各件上限占比分(11-13 统计分开); 单件 = 全记给它。
func _credit_o2s(u: Dictionary, cap_total: float, got: float) -> void:
	var cps: Array = EquipCk.copies(u, "p2eq_011")
	if cps.size() <= 1 or cap_total <= 0.0:
		battle._equip_sys.tally.credit(u, battle._equip_sys.key_of(u, "p2eq_011"), "shield", got)
		return
	for c in cps:
		var cap_i: float = float(((u.get("eq_state", {}) as Dictionary).get(str(c[0]), {}) as Dictionary).get("o2s_cap", 0.0))
		battle._equip_sys.tally.credit(u, str(c[0]), "shield", got * cap_i / cap_total)


func _credit_parasol_block(u: Dictionary, dmg: int, true_dmg: bool) -> void:
	if true_dmg or dmg <= 0:
		return
	var pdr: float = float(u.get("_pa_dr", 0.0))
	if pdr <= 0.0:
		return
	var by = u.get("_pa_by", null)
	if not (by is Dictionary):
		return
	var tot: float = float(u.get("damage_reduction", 0.0))
	var m_with: float = DamageMath.dr_mult(tot)
	if m_with <= 0.0:
		return
	var blocked: float = float(dmg) * (DamageMath.dr_mult(maxf(0.0, tot - pdr)) / m_with - 1.0)
	if blocked <= 0.0:
		return
	## 同时罩着几把伞(同一携带者带两件 / 两个携带者) ⇒ 按各把伞的减伤占比分账(11-13 用户「统计那肯定是分开」)
	var src: Array = u.get("_pa_src", [])
	if src.is_empty():
		battle._equip_sys.tally.credit(by, "p2eq_060", "blocked", blocked)
		return
	for ent in src:
		if (ent as Array)[0] is Dictionary:
			battle._equip_sys.tally.credit((ent as Array)[0], str((ent as Array)[1]), "blocked", blocked * float((ent as Array)[2]) / pdr)


func _record_extra_true(src, u: Dictionary, amt: int) -> void:
	if amt <= 0:
		return
	u["_st_taken"] = int(u.get("_st_taken", 0)) + amt
	battle._st_add_type(u, "_st_taken_by_type", "tru", amt)
	if src is Dictionary and src.has("side") and not is_same(src, u):
		src["_st_dealt"] = int(src.get("_st_dealt", 0)) + amt
		battle._st_add_type(src, "_st_dealt_by_type", "tru", amt)
	elif src == null and spirit_src is Dictionary and not is_same(spirit_src, u):
		spirit_src["_st_spirit_dealt"] = int(spirit_src.get("_st_spirit_dealt", 0)) + amt
		battle._st_add_type(spirit_src, "_st_spirit_by_type", "tru", amt)
	battle._equip_sys.tally.on_damage(src, u, amt, "tru")   # ④ 装备统计: 额外真伤(金弹/腐蚀/墨迹)同口径进账


## ★`_col` 的下划线 = **它不生效**，2026-09-05 起。
##   飘字颜色只由 `bucket` 决定（见下方 `_fcol` 那段长注释）；这个参数留着只是为了
##   不动 27 个调用点。**同 `_apply_damage_from` 的 `_col`（227 处白传，v0.19.328）**——
##   那次的教训是「参数没删、注释解释着为什么不用它，于是白传了三年没人知道」，
##   所以这次一改完就加下划线，让 `verify_dead_params` 棘轮不再把它当新增欠债。
##   （那条棘轮当场就抓到了这次新增，本注释是照它的规矩处置的。）
## 处决(血线以下直接抹杀)不走扣血路径 ⇒ 免死要在这里判。返回 true = 这次处决不成立, 调用方什么都别做(处决演出也不放)。
##   规则与两条伤害路径相同: 无头龟首次致命 ⇒ 进亡灵锁 1 血; 免死期间 ⇒ 不死。文案写的是「5 秒内生命值不会低于 1」, 没有写处决例外。
##   ★玩家反馈 2026-11-06「无头龟被动为什么被处决」: 弓箭 / 药水 / 暴君之牙 / 精英吞噬四条路都没看免死, 猎人只看了已经进亡灵的情况。
##   ★新加处决路径必须先问这里(门禁 verify_execute_respects_floor 静态扫 `["hp"] = 0.0`)。
func execute_saved(u: Dictionary) -> bool:
	if str(u.get("id", "")) == "headless" and not u.get("undead_used", false):
		u["undead_used"] = true
		u["deathfloor_until"] = battle._t + HeadlessSystem.UNDEAD_DEATHFLOOR
		battle._headless_sys._headless_undead_vfx(u)
		u["hp"] = 1.0
		return true
	if battle._t < float(u.get("deathfloor_until", 0.0)):
		u["hp"] = maxf(1.0, float(u.get("hp", 1.0)))
		return true
	return false


func _apply_damage(u: Dictionary, dmg: int, _col: Color, src = null, bucket: String = "dot", is_self: bool = false, dot_accum: bool = false, mute_sfx: bool = false) -> void:
	if battle._untouch_block(u, "apply_damage"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	if battle._equip_sys._mask_sys.ow.block(src, u, "apply_damage"):
		return   # 136 千面: 来源与目标不在一个世界(技能放到一半被拽, 见 OtherworldSystem.block)
	if u.get("_assembling", false):
		return   # 机甲组装期免疫一切伤害。★这条路径(DoT/真伤)原先没有这个闸, 只有 _apply_damage_from 有 → DoT 能打穿组装免疫(2026-07-19)
	if battle._sd_stacks > 0:
		dmg = maxi(1, int(round(float(dmg) * (1.0 + battle._sd_amp()))))   # §SUDDEN 决胜增伤(这条路走 DoT/真伤等)
	## ★★小龟·不屈 (2026-10-02 补)。文案(`pets.json` basic.passive.desc)写的是
	##   「对敌人造成的**任何**伤害都按目标稀有度增伤(普攻、技能、真实伤害、固定伤害**全覆盖**,
	##     每次只算一次)」, 而实现**只在 `_apply_damage_from` 那一条路上** ——
	##   `_BASIC_RARITY_BONUS` 全仓只有一个消费点。
	##   ⇒ 小龟带 DoT 装备(灼烧/流血/中毒…)时, **那部分伤害一直吃不到不屈**。
	##   这正是 CLAUDE.md §3.3 点名的形状: 两条伤害路, 只改了一条。
	## ★抓到它的不是读代码, 是新加的判据 `verify_dmg_paths_agree ④`:
	##   给两条路喂同一发名义伤害, 实测 1000 → 1500 / 1800, 差的正好是这个 ×1.2。
	## ★「每次只算一次」仍然成立: 一发伤害只会走两条路中的一条。
	if src != null and src is Dictionary and str((src as Dictionary).get("id", "")) == "basic" \
			and not is_self and not is_same(src, u):
		dmg = int(round(float(dmg) * (1.0 + battle._BASIC_RARITY_BONUS.get(str(u.get("rarity", "C")), 0.20))))
	## 龟壳复制 60%(同 _apply_damage_from 那一段, 同样排在小龟增伤之后、减伤之前; CLAUDE.md §4.3 两条路都要加)。
	##   2026-11-09 探针: 原来这条路不乘 ⇒ 复制来的真伤 / %生命值伤害照样 100%。DoT 跳伤不受影响: 层数在施加那一刻
	##   已按 _copy_fx_mult 缩(_apply_dot_stacks), 之后每跳在复制窗口之外结算、龟壳 dmg_out_mult = 1。扣自己的血(is_self)不缩。
	if src is Dictionary and not is_self and float((src as Dictionary).get("dmg_out_mult", 1.0)) != 1.0:
		dmg = int(round(float(dmg) * float((src as Dictionary).get("dmg_out_mult", 1.0))))
	# ★2026-07-22 全量对齐: 过与 _apply_damage_from 同一套受害者减伤(见 §MITIGATE)。
	#   bucket=="tru" 视为真伤 → 与另一条路的 raw 语义一致(真伤只无视护甲/减伤, 护盾照吸)。
	var _raw: bool = (bucket == "tru")
	var d = battle._mitigate_incoming(u, float(dmg), _raw, is_self)
	# ★这里原来是 082 砗磲护心甲的「护盾存在时额外减伤 8/14/22%」(`_clam_dr`)。
	#   2026-08-06 用户把 082 整条重做成【护心反伤】(每受一段攻击反伤魔法伤害 + 攒充能
	#   + 普攻消耗一层回血) —— 新设计里**没有减伤这一半** ⇒ 两条路的消费点一并撤掉。
	#   ⚠ 撤要两条路一起撤(CLAUDE.md §3.3), 另一半在 _apply_damage_from 的同一位置。
	dmg = maxi(1, int(round(d)))                     # 统计/飘字用减伤【后】的值, 否则面板数字与实际掉血对不上
	if not is_self:
		_credit_parasol_block(u, dmg, _raw)          # 060 伞下挡掉的量(只动统计; §3.3 另一半在 _apply_damage_from 同一位置)
	var shield_before: float = u["shield"]
	d = _typed_shields(u, d, bucket == "mag", bucket == "phy")   # 只挡单一类型的护盾(012 魔法盾 / 127 物理盾), 先于普通盾; §3.3 两路共用
	d = ShieldMath.absorb(u, d)   # 普通盾+aura盾 吸全类型(§3.3 收口·两路共用)
	d = battle._spec.absorb(u, d)  # ★特殊余额(幽灵/法力/灰条/奶油/终极盾)在普通盾之后扛; §3.3 两路都接
	# 弓箭顶档【腐蚀满 5 层】: 受到伤害的 25% 转成真实伤害(无视护甲与护盾)。
	# ⚠ 两条伤害路径【都要加】—— _apply_damage(DoT/真伤) 与 _apply_damage_from(普攻/技能)
	#   各自独立扣血(CLAUDE.md §3.3), 只改一条会产生"只在某类伤害下才转真伤"的诡异行为。
	var _cor: float = BowSynergySystem.true_share(u)
	var _cor_true_dot: float = 0.0
	if _cor > 0.0 and bucket != "tru":   # ★这条路(_apply_damage)没有 raw 参数, 用 bucket 判真伤
		d += float(dmg) * _cor                       # 名义伤害的 25% 直接加进扣血(不经护甲/护盾)
		_cor_true_dot = float(dmg) * _cor
	# ★新钩子【受到致命伤害时】(装备 063 幽影墨囊 · 用户拍板 U6-A): 减伤之后、扣血之前判。
	# ⚠ 两条伤害路径【都要挂】(CLAUDE.md §3.3) —— 只挂一条 = "只有被普攻打死才救得回来"。
	d = _lethal_hooks(u, _hp_cap(u, d))   # 先封顶落到生命值上的部分(077), 再判受到致命伤害: 063 墨囊 / 134 威尼斯面具 / 154 棕色筹码(§3.3 两路共用)
	u["hp"] = maxf(0.0, u["hp"] - d)
	if u.get("_nonlethal_hit", false):   # 调用方临时置位的「这一下不致死」(甜蜜掠夺·10-16: 增伤乘区原来能把「留 1 点」打穿)
		u["hp"] = maxf(1.0, u["hp"])
	battle._blood_rite_refresh(u)   # 剑【血祭】: 血量百分比整数位变了才重算攻击力(无血祭的单位零开销)
	battle._staff_syn.add_mana(u, float(dmg) * StaffSynergySystem.MANA_FROM_TAKEN)   # 法器: 受伤 ×0.1 涨法力
	## 龟壳储能 / 潜影「6 秒未受伤」: 原来只在 _apply_damage_from 里记 ⇒ 持续伤害既不储能、也不打断入隐计时(10-16)
	if u["id"] == "shell" and not is_self and float(dmg) > 0.0:
		if u.get("shell_phase", "store") == "store":
			u["store_energy"] = minf(u["maxHp"] * ShellSystem.STORE_CAP_PCT, float(u.get("store_energy", 0.0)) + float(dmg))
			u["_auraEnergy"] = u["store_energy"]
		u["shell_last_dmg_t"] = battle._t
	## 熔岩怒气: 文案「造成伤害与承受伤害」不分来源, 原来只在 _apply_damage_from 里攒 ⇒ 灼烧 / 中毒 / 真伤都不算(10-16 第二批核查)。
	if u["id"] == "lava" and not u.get("volcano", false) and not is_self:
		u["rage"] = minf(battle.RAGE_MAX, float(u.get("rage", 0.0)) + float(dmg) * LavaSystem.RAGE_GAIN_PCT)
	if src is Dictionary and str(src.get("id", "")) == "lava" and not src.get("volcano", false) and not is_same(src, u):
		src["rage"] = minf(battle.RAGE_MAX, float(src.get("rage", 0.0)) + float(dmg) * LavaSystem.RAGE_GAIN_PCT)
	# 无头龟·亡灵免死锁血: 另一条路有(deathfloor_until), 这条路没有 → 免死光环亮着人被 DOT 烧死
	## ★2026-10-11 全项目通读第六条: 亡灵的【首次触发】原来只写在 _apply_damage_from ⇒ 第一下致命伤来自 DoT/真伤
	##   就直接死(下面的锁血只管已经触发过的)。两条路同一写法(CLAUDE.md §3.3, 门禁 verify_headless_rage_once)。
	if u["id"] == "headless" and u["hp"] <= 0.0 and not u.get("undead_used", false):
		u["undead_used"] = true; u["deathfloor_until"] = battle._t + HeadlessSystem.UNDEAD_DEATHFLOOR; battle._audio_sys.sfx_passive(u, "headless")
		battle._vfx._float_text(u["pos"] + Vector2(0, -64), "亡灵", Color("#9b6bff"))
		battle._headless_sys._headless_undead_vfx(u)
	if u["hp"] <= 0.0 and battle._t < float(u.get("deathfloor_until", 0.0)):
		u["hp"] = 1.0
	if u.get("_review_dummy", false): u["hp"] = u["maxHp"]   # 训练靶: 受击即回满, 打不死不结算(看完整)
	## ★★致命判定在这里定死(2026-10-08 用户「天使龟有不死bug」, 重放用户那局实测):
	##   扣到 0 之后、下面那句 `_kill` 之前还要跑一串受击钩子 —— 护心甲 082 的反伤会以【被打的这只】为来源
	##   再结算一次伤害, 它的生命偷取当场给自己回 0.04 血 ⇒ 轮到 `hp <= 0` 时已经不成立 ⇒ 不死。
	##   每次挨打都重演一遍: 血条空着、人照样动(重放里从第 27 秒挂到第 60 秒)。
	##   正规的免死(无头亡灵锁血 / 训练靶回满)都在这一行【之前】处理完, 所以此刻 hp ≤ 0 就是真的致命;
	##   之后钩子里回的那点血救不了命。两条伤害路径同一写法(CLAUDE.md §3.3)。
	var _lethal: bool = u["hp"] <= 0.0
	var _kill_n0: int = int(u.get("_kill_n", 0))   # 见 RealtimeBattle3DScene._kill 开头
	if battle._audit and dmg > 100000:
		battle._audit_flag("huge_hit", Lang.t("%s 单次承伤 %d (%s)") % [str(u.get("name", "?")), dmg, bucket])
	# §STATS 修(用户2026-07-19"统计面板感觉很多伤害没统计"): DoT(灼烧/中毒/流血)此前【只计承受方】,
	#   施加者的"造成"完全没算 —— 而 dot_src 一直有记来源, 只是结算时没用。
	## ★★★2026-09-04: 这里原来是**自己抄了一遍**记账(而不是调 `_record_buckets`),
	##   条件还写成 `src.get("alive")` —— 而共用函数用的是 `src.has("side")`。
	##   ⇒ **施加者阵亡后**, DoT 继续跳的那些伤害走这条路就**不算给他**,
	##     而走 `_apply_damage_from` 的同类伤害照算。同一份伤害算不算数, 取决于走哪条路。
	##   2026-07-19 那次修只修了一半(补了 `_st_dealt`, 但条件用了 alive)。
	##   ⇒ 改调共用函数, 与另一条路同源。was_crit 恒 false: 这条路是 DoT/真伤, 本就不暴击。
	##   门禁 `verify_dmg_paths_agree` ① 守这条(修之前它是红的)。
	battle._equip_sys.tally.dot_mode = dot_accum   # ④ DoT 一跳: 按层数份额分给施加它的装备(见 equip_tally.gd ③)
	_record_buckets(src, u, dmg, bucket, false)
	_record_extra_true(src, u, int(round(_cor_true_dot)))   # 腐蚀转的真伤也进账(D3)
	battle._equip_sys.tally.dot_mode = false
	var _tl_re: Array = battle._equip_sys.tally.push(null, "")   # ④ 记完账之后的反应(钩子/击杀)不算这一段的装备, 同 _apply_damage_from(§3.3), 函数末尾还原
	## 宝箱龟财宝值: 持续伤害也算(用户 2026-10-22「算」)。另一半在 _apply_damage_from 的 dmg_dealt 那一行旁边(§3.3)。
	if src is Dictionary and str((src as Dictionary).get("id", "")) == "chest" and not is_self and not is_same(src, u):
		battle._chest_sys.note_damage(src, dmg)
	# ★DOT 累积模式(点1): 不跳小飘字, 累加进头顶【按伤害类型桶】的常驻数字(灼烧+中毒同 mag 桶)。
	if dot_accum:
		_dot_accumulate(u, bucket, dmg)
	else:
		## ★★跳法必须是【伤害】那一套 —— 用户 2026-09-03:「跳出方法不应该是向上淡出, 必须按规矩」。
		##   规矩(本文件 `_float_text` 头注, 1:1 回合制 `_spawn_float_text`):
		##     kind="damage" → 爆大 pop(1.6~2.5) + **抛物弹射**(重力 200, 朝屏边跳)
		##     其它(label/heal/shield) → pop 1.2 + 缓升 50px + 淡出
		##   这一行原来**一个 kind 都没传** ⇒ 吃默认值 "label" ⇒ 走的是缓升淡出那条,
		##   而隔壁 `_apply_damage_from` 传的是 "damage"。
		##   ⇒ **两条伤害路的飘字跳法不一样**(CLAUDE.md §3.3: 改伤害必须两条都改, 这里就漏了一条)。
		## ★同时补 `dmg_type` —— `_float_row_offset` 靠它排行(红0/蓝1/白2, 真伤跳最上面),
		##   不传就全挤在第 0 行。
		var _fdt: String = {"tru": "true", "mag": "magic", "phy": "physical"}.get(bucket, "true")
		## ══════════════════════════════════════════════════════════════
		##  ★★【伤害飘字的颜色只由伤害类型决定】—— 收口完成 2026-09-05
		## ══════════════════════════════════════════════════════════════
		## 2026-09-03 用户只点了真伤（「我现在告诉你真实伤害统一白色」），物理/魔法
		## 他当时说「别，记录好到下一个方案里去做」⇒ 记在方案书 §5 未决①。
		## 2026-09-05 拿探针把飘字颜色**读回来**给他看之后拍板「修吧」：
		##
		##   bucket=tru  传紫 #a06cd5 → 实读 #ffffff  ✅ 早已强制
		##   bucket=mag  传橙 #ffb347 → 实读 #ffb347  ❌ 原样跳出来
		##   bucket=phy  传绿 #7ee87e → 实读 #7ee87e  ❌ 原样跳出来
		##
		## 最能说明问题的例子：`axe_final_forms.gd:161` 炽天使回旋镖 ——
		## 它**已经吃了魔抗**（上一行 `_dot_after_resist(..., true, ...)`，注释写着
		## 「魔法伤害必须吃魔抗，没有例外」），跳出来的数字却是**橙色**。
		## 同一发魔法伤害走 `_apply_damage_from` 是蓝的 ⇒ **走哪条路决定它什么颜色**。
		##
		## ⇒ 与另一条路共用同一张表 `_dot_bucket_col`（物红 / 魔蓝 / 真白）。
		##   调用点传的 `col` 从此对飘字**完全不生效**（`_col` 那 227 处的同族问题，
		##   见 v0.19.328），主题色不逐处商量豁免 —— 这正是「按规矩」。
		##
		## ★顺带修掉一处**自相矛盾**：上面 `_fdt` 对**没写 bucket** 的调用点返回 `"true"`
		##   （排行按真伤跳最上面一行），而颜色却是调用点传的任意色。现在两者都走
		##   `bucket` ⇒ 排行与颜色永远一致。
		## 门禁 `verify_true_dmg_white`（②③④ + 三色互不相同的分母）焊住这条。
		var _fcol: Color = _dot_bucket_col(bucket)
		battle._vfx._float_text(u["pos"] + Vector2(randf_range(-26.0, 26.0), -40.0 + randf_range(-10.0, 6.0)), str(dmg), _fcol, false, "damage", _fdt)   # 抖开: 多段/AOE 出伤飘字不重叠成糊团
	# §AUDIO: 护盾破→shield-break。mute_sfx=诅咒 tick 静音(用户2026-07-23)
	# ★2026-11-04: 这条路(持续伤害每一跳 / 无来源伤害)不再出命中音 —— 探针量到一局通用命中声 993 次, 灼烧 / 中毒每 tick 一下
	#   刷成一层底; 云顶持续伤害 tick 不出声。护盾被打破那一下照旧出声。
	if not mute_sfx:
		if shield_before > 0.0 and u["shield"] <= 0.0:
			battle._audio_sys._sfx_shield_break()
	# ★2026-08-06 窄口: 068 氧气瓶的充能条要吃【所有】伤害(用户原文"将收到的...伤害储存"),
	#   而 `_eq_on_target` 只挂在另一条路上。不给那个钩子补全路是因为它还挂着硬化层/冰封反制,
	#   让它们从每一跳灼烧触发是行为变更。详见 eq_potion_batch.store_from_any_damage 的头注。
	if u.get("_potion_tick", false):
		battle._equip_sys._potion_sys.store_from_any_damage(u, dmg)
	# ★★2026-08-06 批④ 同款窄口(§3.3 的另一半): 081 的举盾充能条 / 085 的受伤转龟能 /
	#   087 的压载舱, 按 §0.5 规格都要吃【所有】伤害, 而 `_eq_on_target` 只挂在
	#   `_apply_damage_from`(普攻/技能)那一条路上。理由与做法见 EquipSystem._b4_on_damaged_any 的头注 ——
	#   不给 `_eq_on_target` 补全路, 是因为它还挂着 013/014 硬化层与 015 荆棘反伤等已上线装备,
	#   让它们从每一跳灼烧触发是【行为变更】。
	if u.get("_b4_eq", false):
		var _tl0: Array = battle._equip_sys.tally.capture()   # ④ 装备统计: 分发函数里逐件切上下文, 这里还原
		battle._equip_sys._b4_on_damaged_any(u, src, dmg)
		battle._equip_sys.tally.pop(_tl0)
	# ★★2026-08-06 补: 这条路(DoT/真伤)原先【完全没有 HP 阈值检查】——
	#   `_eq_check_hp_threshold` 与血线只挂在 _apply_damage_from(普攻/技能)上。
	#   后果: 044 珍珠项链 / 045 珍珠耳环 的"首次<50%保命"在被**灼烧/中毒/流血/诅咒/真伤**
	#   打到半血时【不触发】, 要等再挨一次普攻才补上。这是 CLAUDE.md §3.3 那一类的既有 bug。
	#   (我加多条血线时先只接了一条路, 自己又踩了一次同样的坑, 所以两条一起补。)
	if u["alive"]:
		var _tl1: Array = battle._equip_sys.tally.capture()   # ④ 装备统计: 分发函数里逐件切上下文, 这里还原
		battle._equip_sys._eq_check_hp_threshold(u)
		battle._equip_sys.tally.pop(_tl1)
		battle._hpl.check(u)
	if ((_lethal and int(u.get("_kill_n", 0)) == _kill_n0) or u["hp"] <= 0.0) and u["alive"]:
		u["hp"] = 0.0
		# ★带上 src: 原为 battle._kill(u) 无凶手 → DOT 击杀【不算击杀数】, 且暴君之牙处决回血这类
		#   on-kill 装备钩子全不触发(对比另一条路 battle._kill(u, src))。2026-07-22 修。
		battle._kill(u, src if src is Dictionary else null)
	battle._equip_sys.tally.pop(_tl_re)

# 来源已知的伤害: 闪避 / 吸血 / 伤害统计 / 累积条(怒气/星能/储能) / 受伤被动. extra_ls=技能额外吸血%; raw=真伤穿盾
# 来源已知的伤害: 闪避 / 吸血 / 伤害统计 / 累积条(怒气/星能/储能) / 受伤被动. extra_ls=技能额外吸血%; raw=真伤穿盾
## ★no_popup: 不跳通用伤害飘字。给【自己维护一个常驻数字】的效果用 ——
##   靶向器钩索炸弹的 DoT 是"宿主头上一个累加滚动数字"(用户 2026-08-01 指定),
##   再叠一串通用红字就是两个数字打架。伤害/统计/护盾一切照旧, 只是不弹那个字。
## ★`basic=true` 只给【普攻链】打(近战直伤/普攻弹道落点/各龟的普攻分支/普攻溅射):
##   2026-08-11 用户报「浮游炮(非普攻)能触发钻孔螺」—— _eq_on_hit 原来对一切
##   _apply_damage_from 无差别开火, 而 015/038/056/061/062/063 的规格都写的是【普攻】。
##   技能/演出伤害一律不打这个标 ⇒ 那六件不再被技能触发。
func _apply_basic_hit_from(src: Dictionary, u: Dictionary, dmg: int, col: Color, extra_ls: float = 0.0, raw: bool = false) -> void:
	_apply_damage_from(src, u, dmg, col, extra_ls, raw, false, false, false, false, true)


## 054 本局「无视闪避 N 次」(11-28 逐件审: 原来永远「暂无记录」): 目标有闪避、这一下被瞄准镜跳过判定 ⇒ 记这一下【本该被闪掉的概率】。
##   不掷骰(不碰随机流 ⇒ 不改对局结果), 所以记期望: 打 12 下 50% 闪避的敌人 = 6 次, 不是 12 次(原来每下记 1, 把没闪的也算进去, 11-28 #14 自查)
##   (从 _apply_damage_from 挪出来: 那个函数行数上限 250, arch_budget)
func _tally_dodge_ign(src: Dictionary, u: Dictionary, no_dodge: bool) -> void:
	if not no_dodge and float(u.get("dodge_bonus", 0.0)) > 0.0 and bool(src.get("eq_cannot_be_dodged", false)):
		battle._equip_sys.tally.credit(src, battle._equip_sys.key_of(src, "p2eq_054"), "dodge_ign", minf(1.0, float(u["dodge_bonus"])))


## ★★伤害类型在【函数第一行】就取走(`_dtv`) —— 本函数后面会跑 `_ink_link_transfer`
##   (连笔: 受伤 30% 传导给连接对象)、`_staff_syn.add_mana`(法器涨法力可触发技能) 等
##   **会自己打伤害**的逻辑; 那些嵌套伤害各自走一遍 `_resolve_dmg`, 等回到这里时
##   全局 `_last_dmg_type` 早被改了 ⇒ 这一发的飘字捡到别人的颜色。
##   2026-08-22 哨兵实测: 弹道那批修掉后剩的最后几发就是这个形状(连笔龟 line 在名单里)。
##   取在第一行 = 拿到的就是【产生 dmg 那次 _resolve_dmg 写的类型】, 嵌套再多也偷不走。
## ★★★`_col` 前缀 = **这个参数不生效**，别再传主题色进来（2026-09-04 改名）。
##   颜色由 `_ncol` 按【伤害类型】统一取（物红 `#ff4444` / 法蓝 `#4dabf7` / 真白 `#ffffff`），
##   调用点传什么都会被覆盖 —— **227 个调用点一直在白传**，而没人知道，
##   直到用户 2026-09-04 发现真伤颜色乱才查出来。
##   历史: 早先真的按 col 判类型，2026-07-11 用户抓出「大量物理攻击传偏蓝色
##   (忍者冲击 #9fe8ff) → 按 col.b>col.r 误判成法术 = 统计条+飘字全蓝」后改成按类型判，
##   **参数却没跟着删**。删它要改 227 处调用点，风险大于收益 ⇒ 加 `_` 前缀显式声明不用。
func _apply_damage_from(src: Dictionary, u: Dictionary, dmg: int, _col: Color, extra_ls: float = 0.0, raw: bool = false, from_equip: bool = false, pre_crit: bool = false, no_dodge: bool = false, no_popup: bool = false, basic: bool = false) -> void:
	var _dtv: String = _take_dtype(("%s→%s" % [str(src.get("id", "?")) if src is Dictionary else "-", str(u.get("id", "?"))]), raw, u)
	battle._adf_ct += 1
	if battle._adf_ct > 20000:                        # 防御: 一帧伤害调用爆炸(死亡链无限级联)→本帧后续伤害丢弃防卡死(用户2026-07-19卡死猎手)
		if not battle._adf_warned:
			battle._adf_warned = true
			printerr("[GUARD] _apply_damage_from 一帧调用超2万→截断防卡死 (last=%s src=%s)" % [str(u.get("id", "?")), str(src.get("id", "?"))])
		return
	if battle._stress or battle._wd_on: battle._dbg_op2 = str(u.get("id", "?"))   # 卡死猎手诊断: 最后经手的受伤单位
	if battle._untouch_block(u, "apply_damage_from"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	if battle._equip_sys._mask_sys.ow.block(src, u, "apply_damage_from"):
		return   # 136 千面: 来源与目标不在一个世界(技能放到一半被拽, 见 OtherworldSystem.block)
	# pre_crit=true: 该 raw 段的暴击已在上游算进 dmg(如手里剑真伤段=暴击总伤的一部分)→ 此处不再掷真伤暴击(防二次暴击)
	if u.get("_assembling", false):   # 机甲组装期免疫一切攻击(用户2026-07-16)
		return
	# 闪避 (目标 dodge_bonus); 瞄准镜054: 攻击者伤害无视闪避 (必中); no_dodge: 吸取类必中(用户2026-07-22「吸取不可以被闪避或暴击」)
	_tally_dodge_ign(src, u, no_dodge)   # 054 本局「无视闪避 N 次」(见函数头注)
	if not no_dodge and u.get("dodge_bonus", 0.0) > 0.0 and not src.get("eq_cannot_be_dodged", false) and battle._battle_rng.randf() < u["dodge_bonus"]:
		battle._vfx._float_text(u["pos"] + Vector2(0, -40), "闪避", battle._VC.color_of("dodge-num"))   # 走飘字色表, 不再手抄 #a0e8ff
		AttackRhythm.play_passive(battle, u, "dodge")   # 有闪避动作的龟(猎人)闪一下
		var _tl0: Array = battle._equip_sys.tally.capture()   # ④ 装备统计: 分发函数里逐件切上下文, 这里还原
		battle._equip_sys.tally.use_first_of(u, ["p2eq_046"])   # 闪避钩里出东西的只有 046 的护盾
		battle._equip_sys._eq_on_dodge(u)          # on-dodge 钩子 (幽灵墨鱼046: 闪避→护盾, 通用 4 秒)
		battle._equip_sys.tally.pop(_tl0)
		battle._spirit_syn.on_dodge(u)             # 灵物【闪避追击】: 触手立即追击 1 次(25% 伤害, 每周期上限队伍共用)
		return
	# 小龟·不屈: 造成的任何伤害按目标稀有度增伤 (总闸→普攻/技能/真伤/固定伤全覆盖, 只算一次)
	# ★2026-10-02: `_apply_damage`(DoT/真伤那条路)**也有**同一段 —— 原先只有这里,
	#   于是「全覆盖」这句话在 DoT 上是假的。判据 `verify_dmg_paths_agree ④` 守着两条一致。
	if src.get("id", "") == "basic" and not is_same(src, u):
		dmg = int(round(float(dmg) * (1.0 + battle._BASIC_RARITY_BONUS.get(str(u.get("rarity", "C")), 0.20))))
	# 伤害输出乘数 (龟壳复制60%等; 默认1.0=不变): 缩放src本次造成的即时伤害
	if src.get("dmg_out_mult", 1.0) != 1.0:
		dmg = int(round(float(dmg) * float(src.get("dmg_out_mult", 1.0))))
	if battle._sd_stacks > 0:
		dmg = maxi(1, int(round(float(dmg) * (1.0 + battle._sd_amp()))))   # §SUDDEN 决胜增伤(这条路走普攻/技能主线)
	## 星辉战利品(宝箱传说): 转真实 = 跳过减伤(钻石18%/岩层/铁壁flat)。
	## ★用户 2026-08-14 收窄: **只有普攻与技能**转真实 —— 原来是"所有伤害",
	##   连装备触发的段(`from_equip`)也白嫖穿甲。现在装备段照常吃减伤。
	## ⚠ 已知局限(文案里也写了): 它走的是 raw 通道, **护盾与 flat 减伤仍会吃**,
	##   不是完全绕护甲(伤害多已由 `_atk_dmg` 预减)。
	if src.get("chest_starlight", false) and not from_equip:
		raw = true
	# ★靶向器055(+20%) 与 终极暴露蛋(×5) 已并入 §MITIGATE, 与 _apply_damage 共用同一份实现。
	#   拆成两半是因为下面的暴击/墨迹要插在中间(它们是攻击者侧, 只有这条路有)。
	# 真伤暴击 (全局: "暴击全龟通用"; 真伤照旧无视护甲/减伤, 只加暴击判定) (用户)
	if raw and not pre_crit and src is Dictionary and src.has("crit") and not is_same(src, u):
		var _trc: float = minf(float(src.get("crit", 0.0)), 1.0)
		battle._last_atk_crit = battle._battle_rng.randf() < _trc
		if battle._last_atk_crit:
			dmg = int(round(float(dmg) * DamageMath.crit_multiplier(float(src.get("crit", 0.0)), float(src.get("crit_dmg", 1.5)))))
	var was_crit = battle._last_atk_crit          # §AUDIO: 先抓暴击态 (下方 hook 里嵌套 battle._atk_dmg 会改写它)
	# 受伤被动(结算前改 dmg): 线条·墨迹(每层额外5%真实伤害·无视减伤, 护盾照吸) / 钻石·结构(受伤减免)
	var _ink = int((u.get("stacks", {}) as Dictionary).get("ink", 0))
	var _ink_true: float = 0.0
	if _ink > 0:
		_ink_true = float(dmg) * LineSystem.INK_TRUE_PER_STACK * float(_ink)   # 墨迹: 原伤害之外·每层额外承受5%【真实伤害】(无视减伤·护盾照吸·满10层=50%·用户2026-07-10纠正: 非×1.05增伤)
	# ★受害者侧减伤(靶向器/暴露蛋/钻石/岩层/嘲讽/铁壁盾)全部收口到 §MITIGATE,
	#   与 _apply_damage 共用 —— 原先这段只在本函数里, 导致 DOT 完全不吃任何减伤。
	# 药水羁绊【猎物】: 全队对猎物造成的伤害 +15/25/40%。
	# ★攻击者侧(要 src) ⇒ 只在这条路加; DoT 那条 `_apply_damage` 根本没有 src。
	var _prey_amp: float = battle._potion_syn.amp_for(src, u)
	if _prey_amp != 1.0:
		dmg = maxi(1, int(round(float(dmg) * _prey_amp)))
	var d = battle._mitigate_incoming(u, float(dmg), raw)
	if u.has("_shsp_act") and not raw: d = EqSpearBatch.shield_block(u, d, float(battle._t))   # 142 盾矛举盾: 攻击 / 技能每段减固定值并存进能量条(持续伤害走另一条路, 不算)
	# ★082 的旧减伤消费点已撤 —— 与 _apply_damage 同一位置的另一半(§3.3), 理由见那边。
	dmg = maxi(1, int(round(d))); _credit_parasol_block(u, dmg, raw)   # 后半: 060 伞下这一段被伞那份减伤挡掉的量 → 记给撑伞的(只动统计; §3.3 两路都接; 并一行 = 函数行数预算 250)
	# 蚌壳021: 该单位被指向为"伤害转移", 把一部分入伤转给携带者承担 (护盾前分流, 剩余部分仍走本体护盾/血)
	var _rd = u.get("dmg_redirect_to", null)
	if _rd is Dictionary and battle._t < float(_rd.get("until", 0.0)):
		var carrier = _rd.get("carrier", null)
		if carrier is Dictionary and carrier.get("alive", false) and not is_same(carrier, u) and d > 0.0:   # is_same: 这里在【中央伤害管线】上, 每次伤害结算都跑 → 深比较风险最高
			var moved: float = d * float(_rd.get("pct", 0.0))
			if moved >= 1.0:
				d -= moved
				battle._redirect_damage(carrier, moved, ("true" if raw else battle._last_dmg_type))   # 按友军所受的同一类型落到携带者+跳数字(用户2026-07-19)
	# 枪羁绊【金弹】: 这一发是金弹时, 额外补一段真实伤害(60/80/100% × 本段伤害)。
	# ★真伤直接进扣血, 不走护甲/魔抗 —— 与原规格"额外造成 N% 的真实伤害"一致。
	# ⚠ 只在 _apply_damage_from(普攻/技能路)加 —— 金弹是枪打出去的子弹, 不走 DoT 那条路。
	var _gold: float = float(src.get("_golden_pct", 0.0)) if src is Dictionary else 0.0
	# 枪羁绊【火控】(第三座炮台): 带枪者额外造成 (10 + 身上枪件数×10)% 真实伤害。
	# ★与金弹【叠加】—— 一发金弹 + 火控 = 两段额外真伤, 这是原设计的意思(两条来源不同)。
	if src is Dictionary:
		_gold += float(src.get("_fire_ctrl", 0.0))
	var _gold_true: float = 0.0
	if _gold > 0.0 and not raw:
		d += float(dmg) * _gold
		_gold_true = float(dmg) * _gold
	## ★墨迹真伤与其他真实伤害一样被护盾吸收(2026-10-15 用户「改代码，这个明显bug啊」):
	##   原来在护盾之后才加, 是全游戏唯一穿盾的真伤 —— 文案得专门写「穿透护盾」, 而玩家读到的是「真实伤害」。
	if _ink_true > 0.0: d += _ink_true
	var shield_before: float = u["shield"]; d = battle._equip_sys._magic_sys.page_block(u, d) if u.get("_mb_pages", false) else d   # 后半: 126 浮空魔典远程书页格挡(只挡攻击和技能, 持续伤害那条路不接; 在一切护盾之前; 并一行 = 函数行数预算 250)
	# 护盾吸收【全类型】伤害(物理/法术/真实): 1:1 回合制 damage.gd「真伤(true)也走护盾」+ 用户2026-07-11「真伤/反伤真伤要被盾档」。
	#   真伤只无视护甲/魔抗/减伤(见上方 not raw 分支), 但护盾照吸, 墨迹真伤也一样(10-15 起)。
	d = _typed_shields(u, d, _dtv == "magic" and not raw, _dtv == "physical" and not raw)   # 只挡单一类型的护盾(012 / 127); §3.3 两路共用
	d = ShieldMath.absorb(u, d)   # 普通盾+aura盾 吸全类型(§3.3 收口·两路共用)
	d = battle._spec.absorb(u, d)  # ★特殊余额(幽灵/法力/灰条/奶油/终极盾)在普通盾之后扛; §3.3 两路都接
	# 弓箭顶档【腐蚀满 5 层】: 受到伤害的 25% 转成真实伤害(无视护甲与护盾)。
	# ⚠ 两条伤害路径【都要加】—— _apply_damage(DoT/真伤) 与 _apply_damage_from(普攻/技能)
	#   各自独立扣血(CLAUDE.md §3.3), 只改一条会产生"只在某类伤害下才转真伤"的诡异行为。
	var _cor: float = BowSynergySystem.true_share(u)
	var _cor_true: float = 0.0
	if _cor > 0.0 and not raw:
		d += float(dmg) * _cor                       # 名义伤害的 25% 直接加进扣血(不经护甲/护盾)
		_cor_true = float(dmg) * _cor
	# ★新钩子【受到致命伤害时】(装备 063 幽影墨囊 · 用户拍板 U6-A) —— 与 _apply_damage 同一位置的另一半(§3.3)
	d = _lethal_hooks(u, _hp_cap(u, d))   # 先封顶落到生命值上的部分(077), 再判受到致命伤害: 063 墨囊 / 134 威尼斯面具 / 154 棕色筹码(§3.3 两路共用)
	u["hp"] = maxf(0.0, u["hp"] - d)
	if u.get("_nonlethal_hit", false):   # 同上一处(两条伤害路径都要有·§3.3)
		u["hp"] = maxf(1.0, u["hp"])
	battle._blood_rite_refresh(u)   # 剑【血祭】: 血量百分比整数位变了才重算攻击力(无血祭的单位零开销)
	battle._staff_syn.add_mana(u, float(dmg) * StaffSynergySystem.MANA_FROM_TAKEN)   # 法器: 受伤 ×0.1 涨法力
	if u.get("_review_dummy", false): u["hp"] = u["maxHp"]   # 训练靶: 受击即回满, 打不死不结算(看完整)
	if not from_equip and d > 0.0: battle._line_sys._ink_link_transfer(u, d)   # 连笔: 受伤30%以真实伤害传导给连接对象(附录B-05)
	# §STATS: 战斗统计 — 输出归攻击者/承受归目标 (用显示数 dmg); 按伤害类型分桶(战中分段条用) + 暴击计数
	## ★哨兵在这里取用类型: 谁在没设类型的情况下打伤害, 这里会记一笔(见 _take_dtype)。
	##   标签用【来源单位 id + 目标 id】—— 足够把调用点定位到具体的龟/装备。
	var _bkt: String = ("tru" if raw else ("mag" if _dtv == "magic" else "phy"))   # 伤害分桶=真实类型(battle._last_dmg_type/raw), 非col: col是主题色·大量物理攻击传偏蓝色(忍者冲击#9fe8ff/#cfd8e8等)→原按col.b>col.r误判成法术=统计条+飘字全蓝(用户2026-07-11抓出)
	_record_buckets(src, u, dmg, _bkt, was_crit)
	# headless 亡灵: 首次濒死→5秒内HP不降到1以下(免死), 5秒后正常死
	if u["id"] == "headless" and u["hp"] <= 0.0 and not u.get("undead_used", false):
		u["undead_used"] = true; u["deathfloor_until"] = battle._t + HeadlessSystem.UNDEAD_DEATHFLOOR; battle._audio_sys.sfx_passive(u, "headless")
		battle._vfx._float_text(u["pos"] + Vector2(0, -64), "亡灵", Color("#9b6bff"))
		battle._headless_sys._headless_undead_vfx(u)                                    # 免死金骨光环5秒(2026-07-17)
	if battle._t < float(u.get("deathfloor_until", 0.0)):
		u["hp"] = maxf(1.0, u["hp"])
	## ★★致命判定在这里定死(2026-10-08 用户「天使龟有不死bug」, 重放用户那局实测):
	##   扣到 0 之后、下面那句 `_kill` 之前还要跑一串受击钩子 —— 护心甲 082 的反伤会以【被打的这只】为来源
	##   再结算一次伤害, 它的生命偷取当场给自己回 0.04 血 ⇒ 轮到 `hp <= 0` 时已经不成立 ⇒ 不死。
	##   每次挨打都重演一遍: 血条空着、人照样动(重放里从第 27 秒挂到第 60 秒)。
	##   正规的免死(无头亡灵锁血 / 训练靶回满)都在这一行【之前】处理完, 所以此刻 hp ≤ 0 就是真的致命;
	##   之后钩子里回的那点血救不了命。两条伤害路径同一写法(CLAUDE.md §3.3)。
	var _lethal: bool = u["hp"] <= 0.0
	var _kill_n0: int = int(u.get("_kill_n", 0))   # 见 RealtimeBattle3DScene._kill 开头
	var _dt: String = "true" if raw else _dtv   # 飘字类型=真实伤害类型(_resolve_dmg设的_last_dmg_type·即时伤害对); 远程弹道在飞时会被别的伤害覆写→弹道在_step_projectiles命中前用捕获的pr.dtype还原(见那里)
	var _ncol: Color = battle._VC.color_of(battle._VC.cls_for("damage", _dt, was_crit))   # 飘字按伤害类型统一取色 (物红/魔蓝/真白, 1:1 回合制)
	var _jdir: float = 0.0
	if src is Dictionary and not is_same(src, u) and src.has("pos"):
		_jdir = 1.0 if float(src["pos"].x) < float(u["pos"].x) else -1.0   # 来源在左→数字往右跳, 反之往左(用户规则)
	if not no_popup:
		battle._vfx._float_text(u["pos"], str(dmg), _ncol, was_crit, "damage", _dt, _jdir)   # 伤害: 朝远离来源方向弹射
	if _ink_true >= 0.5:   # ★墨迹(线条被动)真伤单独跳白字+计真伤桶(用户2026-07-18"墨迹真伤没生效"): 原折进d扣血但不跳字不计统计→看着像没生效; 现显式可见=真的在打
		var _iv = int(round(_ink_true))
		battle._vfx._float_text(u["pos"] + Vector2(0.0, -34.0), str(_iv), battle._VC.color_of(battle._VC.cls_for("damage", "true", false)), false, "damage", "true", -_jdir)
		_record_extra_true(src, u, _iv)
	## ★金弹·火控与腐蚀的额外真伤进账(D3): 同 `dmg` 记名义值(金弹那份在盾前加、腐蚀在盾后加), 只补账不跳字。
	_record_extra_true(src, u, int(round(_gold_true + _cor_true)))
	## ④ 这一段到此记完账; 下面是它引出的反应(吸血/受击钩子/羁绊/击杀), 不算打出它的那件装备(装备钩子各自切自己的件), 函数末尾还原。
	var _tl_re: Array = battle._equip_sys.tally.push(null, "")
	# 泡泡束缚(bubbleBind): 束缚期间每受一段伤害 → 永久 -X 护甲/魔抗 (单次累计上限各30)
	if battle._t < u.get("bind_until", 0.0):
		var _sx: float = float(u.get("bind_shred", 0.0))
		var _bacc: float = float(u.get("bind_acc", 0.0))
		if _sx > 0.0 and _bacc < BubbleSystem.BIND_SHRED_CAP:
			var _dec: float = minf(_sx, BubbleSystem.BIND_SHRED_CAP - _bacc)
			u["base_def"] = maxf(0.0, u["base_def"] - _dec)
			u["base_mr"] = maxf(0.0, u["base_mr"] - _dec)
			u["bind_acc"] = _bacc + _dec
			battle._recalc_stats(u)
	# 泡泡·泡沫: 受伤的100%存为泡泡值(上限maxHp) → 周期消耗(见 _tick_periodic_passive)
	if u["id"] == "bubble":
		u["bubble_store"] = minf(u["maxHp"], float(u.get("bubble_store", 0.0)) + d * BubbleSystem.FOAM_STORE_PCT)
	# 反伤(通用): 受击反弹 reflect% × 受到伤害 给攻击者(真实伤害); from_equip守卫防循环; stone坚壁随防御涨(被动)
	var _refl_pct: float = StoneSystem.reflect_generic(u)   # 通用反伤(含石头龟坚壁); 015 由它的专属分支自己发, 不在这里
	if u["id"] == "stone" and u.get("stone_rockbody", false) and not from_equip and dmg > 0 and int(u.get("rock_layers", 0)) < StoneSystem.ROCK_LAYER_CAP:
		u["rock_layers"] = int(u.get("rock_layers", 0)) + 1   # 岩层(岩石之躯被动·选此才有): 每受伤+1层上限30
		u["damage_reduction"] = float(u.get("damage_reduction", 0.0)) + StoneSystem.ROCK_DR_PER_LAYER   # 每层 1% 并入【减伤】属性(2026-10-15, 同嘲讽)
		u["size_mult"] = 1.0 + StoneSystem.ROCK_SIZE_PER_LAYER * float(u["rock_layers"])   # +2%体型/层(回合制 rockShockwave.rockSizePctPerLayer=2·满30层=+60%)
	## ★§UNTOUCHABLE: 下面三种「打回攻击者」(通用反伤 / 凤凰熔岩盾 / 闪电雷盾)在攻击者是训龟大师时一律不发 ——
	##   它扔石头 / 放技能打到人, 反伤会选它当目标(2026-10-31 哨兵 verify_trainer_untouchable 实测抓到)。
	var _src_hittable: bool = not battle._is_untouchable(src)
	if _refl_pct > 0.0 and _src_hittable and not is_same(src, u) and src.get("alive", false) and not from_equip and dmg > 0:
		var _refl = int(dmg * _refl_pct)
		if _refl > 0:
			_apply_damage_from(u, src, _refl, Color("#c9a36b"), 0.0, true, true, true)   # pre_crit=true: 反伤不暴击(用户 2026-10-07「改为不能吧」)
			ThornCut.on_reflect(u, src, battle._t)   # 带 015 的单位: 任何来源的反伤都削目标 3 秒治疗强度/护盾强度(没带=空操作)
	# 凤凰熔岩盾: 持盾窗口内对每段攻击反击 LAVA_RETALIATE×ATK 魔法 (from_equip守卫防循环)
	# ★注释原写"5秒"是过期的 —— 真值是 PhoenixSystem.LAVA_SHIELD_SEC(4 秒·与护盾同步)。
	if u["id"] == "phoenix" and _src_hittable and battle._t < float(u.get("lava_shield_until", 0.0)) and float(u.get("shield", 0.0)) > 0.0 and not is_same(src, u) and src.get("alive", false) and not from_equip and dmg > 0:
		_apply_damage_from(u, src, battle._atk_dmg(u, PhoenixSystem.LAVA_RETALIATE, src, true), Color("#ff7a3c"), 0.0, false, true)
	# 闪电雷盾: 盾在时对每段攻击反击 0.3×ATK 魔法(用户2026-07-29 平衡四轮: 0.1→0.3) + 给攻击者叠1层电击
	if u["id"] == "lightning" and _src_hittable and battle._t < float(u.get("thunder_shield_until", 0.0)) and float(u.get("shield", 0.0)) > 0.0 and not is_same(src, u) and src.get("alive", false) and not from_equip and dmg > 0:
		_apply_damage_from(u, src, battle._atk_dmg(u, LightningSystem.SHIELD_RETALIATE, src, true), Color("#4dabf7"), 0.0, false, true)
		if src.get("alive", false):
			battle._lightning_sys._lightning_electric(u, src)   # ★走 _lightning_electric(满层即引爆)·10-16: 原来直接 _add_stack 只截断不引爆, 叠满 8 层后多出的层作废
	# §AUDIO: 命中音 (暴击→hit-crit / 否则→hit-physical, 节流防多段刷屏); 护盾刚被打没→shield-break (真伤现在也能打盾→去掉 not raw).
	if shield_before > 0.0 and u["shield"] <= 0.0:
		ShieldMath.clear_timed(u)   # 盾被打空→清限时记录(防陈旧到期误清后续永久盾)
		battle._audio_sys._sfx_shield_break()
	else:
		battle._audio_sys._sfx_hit(was_crit, src, basic, str(_tl_re[1]))   # 普攻按来源出声 / 技能按技能 / 装备按装备(_tl_re[1] = 记账前的装备上下文; audio_system._sfx_hit 头注)
	# Phase4 打击感: 受击闪白+轻压扁(每段直接命中); 顿帧/震屏/火花按伤害分级(auto: ≥gate=重击).
	battle._vfx._flash(u)
	battle._vfx._impact(u, dmg, "auto", null, VfxTiers.BASIC if basic else VfxTiers.NORMAL, not (battle._vfx.own_hit_vfx or (basic and str(src.get("id", "")) in ["ninja", "candy", "_summon_katana", "_summon_shadow_ninja", "_summon_shadow_clone"])))   # 火花大小按重要度档位(普攻小一号); 有专属命中特效的(忍者普攻刀痕 / 冲击亮线 / 糖果横扫大锤)不叠通用星芒火花(11-11 用户「不要有通用命中特效」), 顿帧震屏照旧
	# 来源累积 ----
	src["dmg_dealt"] = float(src.get("dmg_dealt", 0.0)) + float(dmg)   # ★.get 不是 +=: 合成来源(触手ghost等)没这个键, += 缺键=运行时错误⇒本函数当场中止(后面吸血/统计/死亡全不跑)而测试照样 ALL PASS
	## 宝箱龟财宝值在伤害落地这一刻进账(本场宝箱账, 阵亡后风暴余下几跳照记 —— G)。另一半在 _apply_damage(§3.3)。
	if str(src.get("id", "")) == "chest" and not is_same(src, u): battle._chest_sys.note_damage(src, dmg)
	# 吸血 (lifesteal 基础 + buff + 技能 extra) — silent: 高频回血不刷治疗音
	var ls: float = src.get("lifesteal", 0.0) + src.get("ls_bonus", 0.0) + extra_ls
	if ls > 0.0 and src["alive"]:
		_heal(src, float(dmg) * ls, true)
	# 猎人猎杀(重做·用户2026-07-14): 处决不再在此中央路径逐次判; 改由 _update_hunter_passive 每帧扫场→任一敌<斩杀线→自动射强化箭→命中处决. 窃取仍走 battle._kill→_on_unit_death 钩子.
	# 怒气 (熔岩造伤25% / 受伤20%)
	if src["id"] == "lava" and not src.get("volcano", false):     # 火山形态不获怒气(条=形态倒计时·用户2026-07-15)
		src["rage"] = minf(battle.RAGE_MAX, src["rage"] + float(dmg) * LavaSystem.RAGE_GAIN_PCT)
	if u["id"] == "lava" and not u.get("volcano", false):
		u["rage"] = minf(battle.RAGE_MAX, u["rage"] + float(dmg) * LavaSystem.RAGE_GAIN_PCT)
	if src is Dictionary and src.get("has_egg", false) and src.get("alive", false):   # 温泉蛋(036): 造成伤害×0.1进度
		battle._equip_tick_sys._egg_add_progress(src, float(dmg) * EquipTickSystem.EGG_DMG_RATIO)
	if u.get("has_egg", false):   # 温泉蛋(036): 承受伤害×0.1进度
		battle._equip_tick_sys._egg_add_progress(u, float(dmg) * EquipTickSystem.EGG_DMG_RATIO)
	# 星能 (星际造伤35%·用户2026-07-16: 62→35; 星波施法期锁定不涨)
	if src["id"] == "space" and battle._t >= float(src.get("star_lock_until", 0.0)):
		src["star_energy"] = minf(src["maxHp"] * StarSystem.ENERGY_CAP_PCT, src["star_energy"] + float(dmg) * StarSystem.ENERGY_GAIN)
	# 储能 (龟壳受伤转储能, 上限50%最大HP) — 仅"store"相位累积 ("cd"相位不储)
	if u["id"] == "shell" and u.get("shell_phase", "store") == "store":
		u["store_energy"] = minf(u["maxHp"] * ShellSystem.STORE_CAP_PCT, u["store_energy"] + float(dmg))
		u["_auraEnergy"] = u["store_energy"]   # 镜像给Hp条储能条显示(1:1回合制字段)
	if u["id"] == "shell" and float(dmg) > 0.0:
		u["shell_last_dmg_t"] = battle._t                 # 潜影(暗影被动): 记最后受伤时间(6秒无伤→隐身). AOE命中也计→不误进隐身(设计: AOE吃伤但不破隐, 未说进隐身; 计伤保守=受伤即重置)
	# 双头坚韧 (融合打包被动·选中融合才有): 每受一段攻击 +1护甲+1魔抗 (各上限20)
	if u["id"] == "two_head" and u.get("two_fused", false):
		var th: int = int(u.get("two_tough", 0))
		if th < TwoHeadSystem.FUSION_TOUGH_CAP:
			th += 1; u["two_tough"] = th
			u["base_def"] += 1.0; u["base_mr"] += 1.0; battle._recalc_stats(u)
			if battle._t - float(u.get("_tough_glint_t", -1.0)) > 0.35:   # 坚韧变硬微光(节流·用户2026-07-11)
				u["_tough_glint_t"] = battle._t
				battle._skill_ring(u["pos"], Color(0.55, 0.75, 1.0, 0.5), 46.0)
	# (反伤已合并到上方通用块, 删除重复的第二处石头反伤)
	_post_hit_hooks(src, u, dmg, basic, was_crit, _bkt, from_equip)   # 装备事件钩子: on-hit / on-target / 宝箱战利品 / U3 装备伤害(见函数头注)
	if u["alive"]:
		var _tl1: Array = battle._equip_sys.tally.capture()   # ④ 装备统计: 分发函数里逐件切上下文, 这里还原
		battle._equip_sys._eq_check_hp_threshold(u)          # HP阈值: 首次<50% (珍珠项链/珍珠耳环)
		battle._equip_sys.tally.pop(_tl1)
		battle._hpl.check(u)                                 # ★多条血线(069 三块糕 80/55/30% · 064 <35%); 与上面那条 50% 线并存
		if str(u.get("id", "")) == "fortune" and not u.get("_lowhp_fired", false) and u["hp"] <= u["maxHp"] * FortuneSystem.LOWHP_PCT:
			battle._fortune_sys._fortune_lowhp_burst(u)       # 财神【通用被动】(用户2026-07-28): 首次跌破20%血 → 立得70龟能(不论带哪个技能)
	if ((_lethal and int(u.get("_kill_n", 0)) == _kill_n0) or u["hp"] <= 0.0) and u["alive"]:
		u["hp"] = 0.0
		battle._kill(u, src)
	battle._equip_sys.tally.pop(_tl_re)


## 【一段伤害落地之后的装备事件钩子】(2026-09-15 从 `_apply_damage_from` 原样抽出, 调用顺序不变)。
## ★抽出来的直接原因: `_apply_damage_from` 顶到架构预算 250 行, 而 U3 要在这里加一个分支 ——
##   往上帝函数里硬塞一行不对, 删别人的注释凑行数也不对(CLAUDE.md §5)。
## ★U3(用户 2026-09-15「被装备打到应该算吧」): 敌方【装备】打出的一段伤害也算「受到攻击」,
##   走 `EquipSystem._b4_on_damaged_equip` —— 只喂 081 充能 / 082 反伤, 不连带老装备的 on-target 钩子。
func _post_hit_hooks(src: Dictionary, u: Dictionary, dmg: int, basic: bool, was_crit, _bkt, from_equip: bool) -> void:
	if src.get("_hit_as_basic", false):
		basic = true   # 赌神赌注的牌算作攻击(11-11): 只对下面的装备钩子按普攻判; 音效 / 火花 / 统计在上游照旧(GamblerSystem.bet_card_land)
	# 装备事件钩子 (on-hit 攻击方 / on-target 防守方 / HP阈值) — 装备自身造的段不再回钩
	if not from_equip:
		if src["alive"] and u["alive"]:
			var _tl0: Array = battle._equip_sys.tally.capture()   # ④ _eq_on_hit 循环里有中途 return(002/023/026 非普攻闸), 在调用方还原归因上下文
			var _mfx: Array = battle._gambler_sys.fx_enter(src, float(src.get("_multi_fx_hit", 1.0)) < 1.0)   # 多重打击那一发 / 赌注追加的牌: 命中时的装备效果按 50%(11-11)
			battle._equip_sys._eq_on_hit(src, u, dmg, basic, was_crit) # on-hit: 攻击者装备(★was_crit 是掷骰当时的快照, 别让它自己读全局: 中间的反伤/熔岩盾/雷盾会改写) (流血/灼烧/连锁/追击/穿透/标记 等; basic 闸【普攻】类)
			battle._gambler_sys.fx_exit(_mfx)
			battle._equip_sys.tally.pop(_tl0)
			battle._bow_syn.on_hit(src, u)                   # 弓箭【处决】: 全队(用户2026-08-03改), 斩杀线按各自暴击率
			battle._gadget_syn.on_hit(src, u)                # 奇械【冰封】掷骰冻结
			battle._staff_syn.add_mana(src, float(dmg) * StaffSynergySystem.MANA_FROM_DMG)   # 法器: 造成伤害 ×0.1 涨法力
			battle._equip_sys._gremlin.on_hit(src, basic)                # 古灵精怪枪: 携带者每次【普攻】自伤 1%最大生命(真实·能打死自己)
			battle._equip_sys._axe.on_hit(src, u, basic)      # 096 小木斧·被动2: 斧头普攻窃取目标 10% 护盾转普通护盾给自己
		if u["alive"]:
			var _tl0: Array = battle._equip_sys.tally.capture()   # ④ 装备统计: 分发函数里逐件切上下文, 这里还原
			battle._equip_sys._eq_on_target(u, src, dmg)     # on-target: 防守者装备 (硬化层/冰封反制 等)
			battle._equip_sys.tally.pop(_tl0)
			# 批④(2026-08-06) 后 17 件里吃【法术伤害】的那几件走这条钩。
			# ★守卫从 `_b3_gadget`(085/086 旧效果专用)换成批④统一的 `_b4_eq` ——
			#   085/086 已整条重做, 旧标记随之作废(见 EquipStatsApply._b4_on_spawn_all)。
			# ★传算好的伤害桶 _bkt 而不是让它自己读 battle._last_dmg_type —— 那个全局在
			#   上一行的 on-hit 链里会被嵌套的 _atk_dmg 覆写(见本函数 was_crit 那段注释)。
			if u.get("_b4_eq", false):
				battle._equip_sys._eq_on_magic_hurt(u, src, dmg, _bkt)
			battle._shield_syn.on_damaged(u, src, dmg)       # 盾羁绊: 怒气累计(全队·满400放冲击波) + 顶档反击
		# 宝箱藏宝图 on-hit 战利品 (火石灼烧/毒箭治疗削减/雷刃金闪电引爆·此块已在not from_equip内→天然防循环)
		var _cht = src.get("chest_treasures", null)
		if _cht is Dictionary and not is_same(src, u) and u.get("alive", false):
			if _cht.has("flint"):    # 火石: 命中→灼烧层(用户2026-08-14: 0.1→0.05, 走 ChestSystem 常量)
				_apply_dot_stacks(u, "burn", maxi(1, roundi(float(src["atk"]) * ChestSystem.FLINT_BURN_COEF)), src)
			if _cht.has("poison"):   # 毒箭: 命中→中毒层(0.1×攻击力, 11-29) + 治疗削减-50%·5秒
				_apply_dot_stacks(u, "poison", maxi(1, roundi(float(src["atk"]) * ChestSystem.POISON_STACK_COEF)), src)
				u["heal_reduce_until"] = maxf(float(u.get("heal_reduce_until", 0.0)), battle._t + ChestSystem.POISON_SEC)
				u["heal_reduce_pct"] = maxf(float(u.get("heal_reduce_pct", 0.0)), ChestSystem.POISON_CUT)
			## 雷刃: 命中叠金闪电·满5→引爆1.0A真伤(引爆那下 from_equip=true 防循环)
			## ★用户 2026-08-14 收窄: 只有【普攻与技能】命中才叠层 —— 装备触发的段不再叠。
			if _cht.has("thunder") and not from_equip:
				var _tl = battle._add_stack(u, "chest_thunder", 1, ChestSystem.THUNDER_STACKS)
				if _tl >= ChestSystem.THUNDER_STACKS:
					battle._consume_stacks(u, "chest_thunder")
					_apply_damage_from(src, u, maxi(1, int(float(src["atk"]) * ChestSystem.THUNDER_ATK_COEF)), Color("#ffe94d"), 0.0, true, true)
					battle._skill_ring(u["pos"], Color(1.0, 0.92, 0.3, 0.6), 40.0)
	elif u["alive"]:
		var _tl2: Array = battle._equip_sys.tally.capture()   # ④ 装备统计: 分发函数里逐件切上下文, 这里还原
		battle._equip_sys._b4_on_damaged_equip(u, src, dmg)
		battle._equip_sys.tally.pop(_tl2)

# DoT 落血 (穿护盾, 不弹字防刷屏; 血条体现)
## ⚠★第三个参数**从来不被读**(2026-08-20 核实)。击飞位移实际来自 `battle.KNOCK_PUSH * push_mult`,
##   想调距离请改 `push_mult`。25 处调用点都在传一个被忽略的数 —— 谁去"调"它都不会有任何反应,
##   这比没有参数更坑。保留形参是为了不动那 25 处(GDScript 参数个数不匹配是**运行时**才炸, 批量改风险大),
##   但名字改成自说明的, 并且删掉了那个假装能调距离的 `DART_KNOCKUP_DIST` 常量。
## ★★击退 / 击飞统一成**匀速抛物线**(2026-11-14, 用户「你这击飞是抛物线吗」「怎么击飞击退，正常人家会这么设计」「做吧」)。
##   原来所有击退 / 击飞的横向速度每步 ×0.9 衰减 ⇒ 0.35 秒冲完九成距离、剩下大半段竖着掉, 不是抛物线。
##   LoL wiki: 击退 = 沿方向、固定距离 + 固定时长的强制位移(李青 R 800 码 / 0.8 秒)。
##   做法(每个空中单位每步先调一次): 横向速度一旦被(重新)设定, 按**原衰减模型**算出它本来会走的总距离
##   (截到落地那一步), 改成在剩余滞空里匀速走完 ⇒ 34 处调用点的落点距离与滞空时长都不变, 只换轨迹形状,
##   不用逐处改数。调用方自己给了 knock_damp = 1.0 的(043 海浪击退)本来就是匀速, 不动。
func knock_to_parabola(u: Dictionary, delta: float) -> void:
	var vx: float = float(u.get("vx", 0.0))
	var vz: float = float(u.get("vz", 0.0))
	if vx == 0.0 and vz == 0.0:
		return
	var conv: bool = bool(u.get("_kconv", false))
	if not conv and float(u.get("knock_damp", 0.9)) >= 1.0:
		return                                   # 调用方自己要匀速(043)
	if conv and vx == float(u.get("_kvx", 0.0)) and vz == float(u.get("_kvz", 0.0)):
		return                                   # 换算过、之后没人重新设定
	var g: float = float(u.get("knock_g", battle.GRAVITY))
	var h: float = float(u.get("height", 0.0))
	var vy: float = float(u.get("vy", 0.0))
	var disc: float = vy * vy - 2.0 * g * h
	if g >= 0.0 or disc < 0.0 or delta <= 0.0:
		return
	var t_rem: float = (-vy - sqrt(disc)) / g                    # 剩余滞空(h + vy·t + ½g·t² = 0 的正根)
	var n: int = maxi(1, int(ceil(t_rem / delta)))
	var r: float = DetMath.dpow(0.9, delta * 60.0)               # 原模型每步衰减(与主场景积分同一个式子)
	var k: float = (1.0 - DetMath.dpow(r, float(n))) / ((1.0 - r) * float(n))   # 原模型 n 步总位移 ÷ 匀速 n 步总位移
	u["vx"] = vx * k
	u["vz"] = vz * k
	u["knock_damp"] = 1.0
	u["_kconv"] = true
	u["_kvx"] = u["vx"]
	u["_kvz"] = u["vz"]


## 击飞被免掉了吗(免控 或 017 免击飞) —— `_knockback` 与主场景 `_knock_up` 两条击飞路共用这一个判据; 免掉时记一笔装备统计(066 / 017)。
func knock_blocked(o: Dictionary) -> bool:
	if _is_cc_immune(o) or o.get("_knock_immune", false):
		battle._equip_sys.tally.on_cc_block(o, "knock")
		return true
	return false


func _knockback(by: Dictionary, tgt: Dictionary, _ignored_dist: float, vy_mult: float = 1.0, push_mult: float = 1.0) -> void:
	if battle._equip_sys._mask_sys.ow.block(by, tgt, "knockback"):
		return   # 136 千面: 推人的与被推的不在一个世界
	if battle._untouch_block(tgt, "knockback"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	## ★★三道守卫必须与 `_knock_up` 完全一致 —— 它们是同一件事(让单位飞起来)的两条路。
	##   2026-09-04 彻查发现这里**少了 `alive`**: 调用点普遍是「先 `_apply_damage_from`
	##   再 `_knockback`」, 那一发要是打死了目标, 就会作用在**尸体**上(尸体飞天)。
	##   `_knock_up` 一直查着 alive, 这条路没查 ⇒ 同一件事两套标准。
	##   门禁 `verify_knock_paths_agree` ② 守这条(修之前它是红的)。
	if not tgt.get("alive", false):
		return
	if tgt["airborne"]:
		return
	if knock_blocked(tgt):   # ★免控也免击飞(用户 10-16 十只龟核查: 财神梭哈写「免疫控制」) + 不沉之锚017免击飞(用户2026-07-19"说好的免疫呢"补)
		return
	var dir: Vector2 = (tgt["pos"] - by["pos"])
	if DetMath.vlen(dir) < 0.1:
		dir = Vector2.RIGHT
	dir = DetMath.norm(dir)
	tgt["airborne"] = true
	battle._equip_sys.tally.on_cc(tgt, "knock")   # ④ 装备统计:「击飞 N 次」
	tgt["vy"] = battle.KNOCK_VY * vy_mult
	tgt["vx"] = dir.x * battle.KNOCK_PUSH * push_mult
	tgt["vz"] = dir.y * battle.KNOCK_PUSH * push_mult
	# Phase4: 击飞 = 大事件 → 大震屏 + 顿帧 + 起跳火花 (起跳拉长由 battle._vfx._juice_scale_for 读 airborne/vy 自动)
	battle._shake(battle.JUICE_SHAKE_BIG)
	battle._add_hitstop(battle.JUICE_HITSTOP_KNOCK)
	if not battle._vfx.own_hit_vfx:   # 有专属命中特效的(忍者冲击)不叠通用起跳火花(11-11); 震屏顿帧照旧
		battle._vfx._impact_particles(tgt["pos"], tgt.get("height", 0.0))
	# 飞镖056: 任意敌被己方击飞 → 标"靶子", 携带者周期 tick 射镖
	if battle._is_hostile(by, tgt) and battle._side_has_equip(by["side"], "p2eq_056"):
		tgt["eq_target_until"] = battle._t + 99999.0
		battle._mark_vfx(tgt, 99999.0, Color("#ffa040"))

# ══════════════════════════════════════════════════════════════
# §DOT-FLOAT 累积伤害数字 (用户2026-07-23 点1)
# DOT(灼烧/中毒/流血/诅咒)不再每 tick 跳一个小数字, 而是【按伤害类型桶】各维持一个常驻头顶数字,
# 每 tick 累加(总数越变越大、字号随量·1→2→3→4), 该桶所有 DOT 结束才触发弹射跳走(复用伤害飘字动画)。
# 分桶=伤害类型: mag(灼烧+中毒同桶·蓝) / phy(流血·红) / tru(诅咒+真火·紫)。多桶并存左右错开。
# ══════════════════════════════════════════════════════════════
## DOT 数字的三个桶(顺序 = 状态流单位字段 `@dot` 的顺序, 见 stream_recorder)。
const DOT_BUCKETS := ["phy", "mag", "tru"]

func _dot_bucket_col(bucket: String) -> Color:
	# ★语义色走 UIPalette 单一色表(用户2026-07-22「全统一」): 物理红#ff4444 / 法术蓝#4dabf7 / 真实白#ffffff。
	#   原来这里没跟调色板走, 硬编码 phy#ff6b6b / tru 紫#b48cff —— 与结算面板+调色板「真实=白」不一致
	#   (用户2026-07-24:「自损和诅咒为什么用紫色」)。诅咒/真火/自损都是 tru 桶 → 现统一为白。
	match bucket:
		"mag": return Color(UIPalette.MAGIC)
		"phy": return Color(UIPalette.PHYS)
		"tru": return Color(UIPalette.TRUE_DMG)
	return Color(UIPalette.TRUE_DMG)

## 该桶是否还有活着的 DOT 在供养(结束检测)。mag=灼烧(非真火)或中毒; phy=流血; tru=真火灼烧或任一 flat DoT(诅咒)。
func _dot_bucket_active(u: Dictionary, bucket: String) -> bool:
	if u.has("@dot"):   # 手机播状态流(逐帧直播 S2)的单位代理: 没有 dot_stacks / dots, 服务器按本函数算好的结果放在 @dot 里
		return bool((u["@dot"] as Array)[DOT_BUCKETS.find(bucket)]) if DOT_BUCKETS.has(bucket) else false
	var ds: Dictionary = u.get("dot_stacks", {})
	var true_fire: bool = battle._t < float(u.get("true_fire_until", 0.0))
	match bucket:
		"phy":
			return int(ds.get("bleed", 0)) > 0
		"mag":
			return (int(ds.get("burn", 0)) > 0 and not true_fire) or int(ds.get("poison", 0)) > 0
		"tru":
			if int(ds.get("burn", 0)) > 0 and true_fire:
				return true
			for dot in u.get("dots", []):
				if battle._t < float(dot.get("until", 0.0)):
					return true
	return false

## 累加一次 DOT 伤害进对应桶的常驻数字。首次建 Label(挂 battle._ui_layer), 之后每帧由 _render._update_dot_floats 跟头顶。
func _dot_accumulate(u: Dictionary, bucket: String, dmg: int) -> void:
	if StreamRecorder.cur != null: StreamRecorder.cur.ev_unit("dotacc", u, [bucket, dmg])   # 逐帧直播事件层(S2): 常驻 DOT 数字是 sim 里直接建的 UI
	if not (u.get("_dot_float") is Dictionary):
		u["_dot_float"] = {}
	var df: Dictionary = u["_dot_float"]
	var col: Color = _dot_bucket_col(bucket)
	var st: Dictionary = df.get(bucket, {})
	if st.is_empty() or not is_instance_valid(st.get("node", null)) or (st["node"] as Node).is_queued_for_deletion():   # 排队释放中的不再累加(同 _float_text 合并那条)
		var lbl = battle._make_num_label("0", col, 20)
		if battle._ui_layer != null:
			battle._ui_layer.add_child(lbl)
		var used = {}   # 左右错开: 避开其它桶已占的槽
		for b in df:
			if b != bucket and is_instance_valid((df[b] as Dictionary).get("node", null)):
				used[int((df[b] as Dictionary).get("slot", 0))] = true
		var slot = 0
		while used.has(slot):
			slot += 1
		st = {"node": lbl, "total": 0, "slot": slot}
	st["total"] = int(st.get("total", 0)) + dmg
	var lbl2: Label = st["node"]
	lbl2.text = str(int(st["total"]))
	lbl2.add_theme_font_size_override("font_size", battle._vfx._float_size(int(st["total"]), false))
	lbl2.add_theme_color_override("font_color", col)
	df[bucket] = st

## 该桶所有 DOT 结束 → 常驻数字弹射跳走(复用伤害飘字 kind=damage), 释放常驻节点。
func _dot_float_flyaway(u: Dictionary, bucket: String, st: Dictionary) -> void:
	if is_instance_valid(st.get("node", null)):
		(st["node"] as Node).queue_free()
	var total: int = int(st.get("total", 0))
	if total > 0:
		var dt: String = {"mag": "magic", "phy": "physical", "tru": "true"}.get(bucket, "true")
		battle._vfx._float_text(u["pos"], str(total), _dot_bucket_col(bucket), false, "damage", dt)

## 每帧: 常驻 DOT 数字跟随头顶 + 左右错开; 桶结束(或单位死)→弹射跳走。在 _process 里 _render._update_overlay 之后调。
## ★通用护盾时长(封板 2026-07-06 · docs/design/技能改制设计决策.md 石龟封板补全):
##   「所有"通用护盾"持续=4秒」。特殊护盾要在装备/技能的**文案里写明**自己的时长
##   (013 烤海胆写了「10 秒内逐渐衰减」、嘲讽写了「永久」), 文案没写时长的一律吃这个默认值。
## ★为什么是一个共用常量而不是各处再写一个 4.0: 这个数原本在 bamboo/bubble/diamond
##   三个技能系统里各存了一份 `*_SHIELD_SEC := 4.0`, 而装备层**一处都没有** ——
##   2026-08 那轮只扫了技能, 装备的 `_grant_shield` 全部吾着 dur=0(永久)。
const COMMON_SHIELD_SEC := 4.0

## 【治疗强度 / 护盾强度】的此刻实际倍率 —— 结算(_heal / _grant_shield)与信息面板两行共用这一份。
##   = (1 + heal_amp / shield_amp) × (1 − 015 荆棘盾牌反伤削弱, 3 秒, 见 ThornCut)。
##   ★面板原来自己写 `1 + heal_amp`: 削弱生效时面板会照旧显示 100%, 与实际结算对不上。
static func heal_strength(u: Dictionary, t: float) -> float:
	return (1.0 + float(u.get("heal_amp", 0.0))) * (1.0 - ThornCut.cut_of(u, "heal_amp_cut", t))

static func shield_strength(u: Dictionary, t: float) -> float:
	return (1.0 + float(u.get("shield_amp", 0.0))) * (1.0 - ThornCut.cut_of(u, "shield_amp_cut", t))

func _grant_shield(u: Dictionary, amt: float, dur: float = 0.0) -> void:
	if amt <= 0.0: return
	if battle._untouch_block(u, "grant_shield"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	_holy_convert(u, amt, dur)      # 盾羁绊9档: 盾类装备给的护盾, 额外 20% 转成圣光护盾(★时长跟随母次)
	amt *= _fx_of(u)                                     # 龟壳复制期: 护盾也按60%(封板"以60%效果释放"); 多重打击窗口只打折攻击者自己得到的(_fx_of)
	amt *= shield_strength(u, battle._t)   # 护盾强度(受到方,所有来源) = (1 + shield_amp) × (1 − 015 反伤削弱)
	var sb: float = u["shield"]
	# ★★2026-08-05 用户拍板【删掉护盾上限】。
	#   原来这里是 `minf(u["shield"] + amt, u["maxHp"] * SHIELD_CAP_MULT)`, 封顶在最大生命的 150%。
	#   那个常量是 2026-06-27「阶段2/3雏形」那次提交里**随手写下的一行, 没有任何注释说明理由**,
	#   一年多没人回头看过, 却静默地封着全游戏 44 个给盾点。
	#   用户看到时的原话:「哪来的上限啊, 不应该有啊」——> 确认不是设计决定, 是遗留值。
	#   ⚠ 删掉之后 068 氧气瓶(3★ 法力护盾 = 300% 充能值)、072 蛋糕盒(3★ 终极护盾
	#     = 120% 最大生命) 这类新设计才拿得到设计值; 原来会被静默砍掉一半。
	u["shield"] = u["shield"] + amt
	if dur > 0.0:
		u["shield_until"] = maxf(float(u.get("shield_until", 0.0)), battle._t + dur)   # 限时盾原语(封板通用护盾=4秒): 记到期(多源取更晚); dur=0=永久(不设→_tick不过期·shell/嘲讽/既有盾全默认永久不变)
		## ★记下【这一份】是限时的。原来没这一行 ⇒ 到期时 `u["shield"] = 0.0` 把整池抹平,
		##   连别人给的**永久盾**一起杀(石龟嘲讽的 1A 永久盾 与 队友 016 铁壁盾的 4 秒团队盾
		##   同时在身, 4 秒一到两份都没)。这个坑原本就在, 四件装备改成限时后变得常见。
		## ⚠ 已知近似: 破盾%(双头龟)/偷盾(斧头)/海胆衰减 这类**直接改 shield** 的路径
		##   不走 ShieldMath.absorb, 不会同步减 timed ⇒ 那几条下的损失会记在永久那份头上。
		##   到期处用 minf(timed, shield) 兑齐, 不会扣超; 没把每个写点都钩上是故意的(改动面不值)。
		## ★11-28: 每份限时盾各自到期(ShieldMath.add_timed), 不再共用一个到期时刻
		ShieldMath.add_timed(u, amt, battle._t + dur)
	var got = int(u["shield"] - sb)
	u["_st_shield"] = float(u.get("_st_shield", 0)) + got   # §STATS: 实际获盾(同 _st_heal: 累计用 float, 否则每次调用丢掉小数)
	EqSpearBatch.holy_store(u, float(got))   # 146 圣枪: 获得的任何护盾存进储能条
	if not _holy_busy:
		battle._equip_sys.tally.on_shield(u, float(got))   # ④ 装备统计: 同 _st_shield 口径; 盾羁绊 9 档圣光转化那份是羁绊给的, 不记
	if got >= 8 and not bool(u.get("_own_grant_txt", false)):   # #1 护盾飘字 "+N 盾" (浅蓝); 门槛过滤每帧微盾被动防刷屏; _own_grant_txt = 给盾方自己跳字(146 圣枪护盾跳金色「+N 圣枪护盾」)
		battle._vfx._float_text(u["pos"] + Vector2(0, -52), Lang.t("+%d 盾") % got, battle._VC.color_of("shield-num"), false, "shield")   # 走飘字色表, 不再手抄 #ffffff
	## ★★两轮用户意见否的是同一个东西:
	##   2026-08-09 看 095:「又是程序生成的环？哪个商业游戏是你这么做啊」
	##   2026-09-11 看 012:「我不明白 lol 里获得护盾都是你这样在地上搞一下的吗」
	##   原写法 `_skill_ring(u["pos"], 金色, 44.0)` 是在**地上**画个圈, 而它封着全游戏 44 个
	##   给盾点 ⇒ 任何来源给盾都是"脚底下闪一下"。现换成 `_vfx.shield_shell`:
	##   罩在**单位身上**的六棱护罩(专用新素材 shield-shell.png · 8 帧像素动画 ·
	##   格子是镂空的所以看得见里面的龟)。改这一处 = 44 处全换了。
	## ★`_own_grant_vfx`: 某件装备自己画了护盾演出时置 true ⇒ 跳过通用罩(不叠两层);
	##   由自绘方在调 _grant_shield 前置, 本函数用完即清。
	if not bool(u.get("_own_grant_vfx", false)):
		battle._vfx.shield_shell(u, Color(1.0, 0.93, 0.62))   # ★淡金不是深金: 深金蓝通道只有 0.2, 低 alpha 叠在近黑背景上会发浑褐(1:1 实拍量出来的)   # ★罩在**单位身上**的六棱护罩(原先是地上一个金圈·用户2026-09-11 否)
	u.erase("_own_grant_vfx")
	u.erase("_own_grant_txt")
	battle._audio_sys._sfx_shield_gain()                       # §AUDIO: 得盾音 (节流; 群体上盾不刷屏)


# silent=true: 吸血等高频被动回血不出治疗音 (防刷屏), 主动治疗/技能回血出音
## 盾羁绊【圣光·强化】(9 档): 盾类装备为携带者提供护盾或治疗时, 额外给其 20% 的圣光护盾值。
## ★为什么要 reentrancy 守卫: 这里自己也调 _grant_shield, 不拦就是无限递归。
##   ★为什么用 _cur_eq_item 而不是给管线加"来源"参数: 护盾/治疗的调用点有几十处,
##     加参数要全改一遍; 而装备效果的分发本来就在几个 for 循环里, 在那里标一下最省。
var _holy_busy := false
func _holy_convert(u: Dictionary, amt: float, dur: float = 0.0) -> void:
	if _holy_busy or amt <= 0.0:
		return
	if battle._untouch_block(u, "holy_convert"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	var iid: String = str(battle._cur_eq_item)
	if iid == "" or battle.Phase2Types.type_of(iid) != "盾":
		return                                  # 只认【盾类装备】给的
	if int(battle._synergy.tier_for(u, "盾")) < 3:
		return                                  # 9 档才有
	_holy_busy = true
	var conv: float = amt * battle._shield_syn.T3_CONVERT
	## ★★dur 必须跟随母次护盾: 015/016/021 三件都是**盾类**装备, 9 档时它们每次给盾
	##   都会额外走这里一跃。不传 dur = 主盾 4 秒过期而转出来的 20% 圣光盾**永久留着**,
	##   等于把刚修掉的那个漏又开回来(只是从"全漏"变成"每次漏 20%")。
	_grant_shield(u, conv, dur)
	## ★这份也记进圣盾账(2026-08-12 用户:「9 档时自己获得普通护盾也会获得罩子」)——
	##   血条白黄段与持有球罩读的都是 `_holyShieldVal`, 不记这里就只有 095 那条路算数。
	u["_holyShieldVal"] = minf(float(u.get("_holyShieldVal", 0.0)) + conv,
		float(u.get("shield", 0.0)))
	_holy_busy = false


func _heal(u: Dictionary, amt: float, silent: bool = false) -> float:   # 返回【实际】回血(满血=0·溢出转盾不计·用户2026-07-19"按实际治疗算")
	if amt <= 0.0: return 0.0
	if battle._untouch_block(u, "heal"):
		return 0.0   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	amt *= _fx_of(u)                                   # 龟壳复制期: 治疗也按60%; 多重打击窗口只打折攻击者自己得到的(_fx_of)
	amt *= heal_strength(u, battle._t)   # 治疗强度(受到方,所有来源) = (1 + heal_amp) × (1 − 015 反伤削弱)
	amt *= battle._sd_heal_mult()                       # §SUDDEN 决胜期治疗 ×50%
	if battle._t < float(u.get("heal_reduce_until", 0.0)):
		amt *= maxf(0.0, 1.0 - float(u.get("heal_reduce_pct", 0.0)))   # 治疗削减(凤凰涅槃/烫伤等)
	## ★★【治疗封顶】(用户 2026-08-12:「小手枪增加限制: 受到的所有治疗都将为1点」)。
	##   位置有讲究, 两点:
	##   ① 放在 `_heal()` 里 = **所有治疗源的共用收口**(079 医疗炮台 / 法器灵泉 / 食物盛宴 /
	##      090 治疗浪潮 各有各的入口), 在别处拦只拦得住一条 —— 同伤害封顶 `_dmg_cap_val`。
	##   ② 放在**所有乘算之后**: 「受到的治疗都将为 1 点」说的是最终到手。
	##      第一版写在函数最前面, 结果 `heal_amp +200%` 把封顶后的 1 又放大成 3 ——
	##      门禁当场抓到(「封顶在加成之前」那条断言)。
	var _hcap: float = float(u.get("_heal_cap_val", 0.0))
	if _hcap > 0.0:
		amt = minf(amt, _hcap)
	return _heal_apply(u, amt, silent)


## 回血的后半段(加血 + 统计 + 溢出转盾 + 受治疗钩子 + 绿字累加): `_heal` 乘完各种治疗系数后走这里;
##   复活分段回血(revive_tick)不吃治疗系数(复活回多少是写死的比例), 直接走这里 —— 绿字 / 统计 / 钩子与普通回血同一套。
func _heal_apply(u: Dictionary, amt: float, silent: bool = false) -> float:
	if amt <= 0.0:
		return 0.0
	var hb: float = u["hp"]
	u["hp"] = minf(u["maxHp"], u["hp"] + amt)
	## ★★**累计要用 float**。原来是 `int(...) + int(hp - hb)` —— 把**每一次的增量**截成整数,
	##   而持续回复(044 珍珠项链 / 045 珍珠耳环 / 037 蜡烛, 以及任何按帧摊付的治疗)
	##   每帧只回 1.77 点 ⇒ `int(1.77) = 1` ⇒ **结算面板的「治疗」列少算 43.5%**。
	##   2026-09-14 实测: 8 秒真实回复 850 点, 账上记成 480。
	##   读取侧(battle_hud / dmg_stats_panel / 主场景快照)本来就全都套了 `int()`, 所以只改累计。
	u["_st_heal"] = float(u.get("_st_heal", 0)) + (u["hp"] - hb)   # §STATS: 实际回复(超过满血不计)
	battle._equip_sys.tally.on_heal(u, float(u["hp"] - hb))   # ④ 装备统计: 同 _st_heal 口径(实际回血)
	var _osc: float = float(u.get("overheal2shield_cap", 0.0))   # 血滴护符(011): 溢出治疗(超过满血部分)转血护盾, 累积上限
	if _osc > 0.0:
		var _ovf: float = amt - float(u["hp"] - hb)   # 请求治疗量 - 实际回复 = 溢出
		if _ovf > 0.0 and u["shield"] < _osc:
			var _osb: float = float(u["shield"])
			u["shield"] = minf(_osc, u["shield"] + _ovf)   # 静默累积(吸血高频不刷飘字), 由携带者护盾条显示
			## ④ 只补账(结算不变): 这份盾不走 _grant_shield, 原来「获得护盾」与 011 的装备统计都漏记它
			u["_st_shield"] = float(u.get("_st_shield", 0)) + (float(u["shield"]) - _osb)
			EqSpearBatch.holy_store(u, float(u["shield"]) - _osb)   # 146 圣枪储能(溢出治疗转的盾也算获得护盾)
			_credit_o2s(u, _osc, float(u["shield"]) - _osb)
	_holy_convert(u, float(u["hp"] - hb))   # 盾羁绊9档: 盾类装备给的治疗, 额外 20% 转圣光护盾
	battle._blood_rite_refresh(u)   # 剑【血祭】: 回血也要刷(血量涨回去攻击力要跌回去)
	var _act: float = float(u["hp"] - hb)   # 实际回血(满血=0, 超出满血/转盾部分不计入绿字)
	# ★【受到治疗时】这个钩子位置保留(它是批③为旧 071 建的中央钩), 但 2026-08-06 起
	#   **没有任何装备挂在上面** —— 071 已被用户整条重做成【炼乳罐】(全队奶油护盾 + 破盾 AOE),
	#   不再需要"把回血分给友军"。原来的 `_kelp_share` 守卫恒不成立、`_eq_kelp_share` 零调用者,
	#   两边一起删掉(实装那路如实报了这条死码, 并指出调用点在本文件、要主会话连着收)。
	#   ⚠ 留着这段注释是因为**钩子位置本身有价值**: 以后再有"受到治疗时"的装备, 挂这里。
	var _tl_syn: Array = battle._equip_sys.tally.push(null, "")   # ④ 余韵的盾是羁绊给的, 不记到这次治疗的装备头上
	battle._staff_syn.on_healed(u, _act)   # 法器【余韵】: 受到治疗时额外获得治疗量 N% 的护盾
	battle._equip_sys.tally.pop(_tl_syn)
	if _act > 0.0:                          # LoL式治疗累加器: 高频/多段/多源回血攒进累加, 短窗后合并成一个绿字(见_heal_flush)
		u["_heal_acc"] = float(u.get("_heal_acc", 0.0)) + _act
		u["_heal_acc_t"] = battle._t
		if float(u.get("_heal_acc_start", 0.0)) <= 0.0:
			u["_heal_acc_start"] = battle._t
	if not silent and _act > 0.0:          # ★11-04: 满血回 0 不出声(原来照响)
		battle._audio_sys._sfx_heal()                          # §AUDIO: 治疗音 (节流 HEAL_SFX_GAP)
	return _act

## ════ 复活: 2.5 秒内分 5 段回血到目标值(用户 11-27, 全项目统一; 样板 = 134 威尼斯面具) ════
##   每 0.5 秒一段, 每段把血补到「目标 × 段数 / 5」(这期间被打掉的也补回来), 走 _heal_apply ⇒ 头上弹绿色回血数字、记进治疗统计。
##   不吃治疗系数(决胜期减半 / 重伤 / 077 封顶): 复活回多少是这个复活写死的比例。
##   protect = true ⇒ 这 2.5 秒倒地: 不可选中 + 血量不会掉到 1 以下 + 不行动(天使 / 宝箱雕像; 凤凰 / 威尼斯 / 驯服各自已有保护)。
##   from_dead = true ⇒ 单位还没站起来(斧头亡灵形态倒地期间就开始回), 照样推进。
const REVIVE_SEC := 2.5
const REVIVE_STEPS := 5
var _revq: Array = []


func revive_begin(u: Dictionary, to_hp: float, protect: bool = true, from_dead: bool = false) -> void:
	var t: float = battle._t
	for R in _revq:
		if is_same(R["u"], u):
			_revq.erase(R)
			break
	if protect:
		u["deathfloor_until"] = maxf(float(u.get("deathfloor_until", 0.0)), t + REVIVE_SEC)
		u["untargetable_until"] = maxf(float(u.get("untargetable_until", 0.0)), t + REVIVE_SEC)
	channel(u, REVIVE_SEC)   # 复活期间不移动不行动: 所有复活都上(11-27 用户「复活角色不是不移动了吗」; 原来只在 protect 里 ⇒ 驯服重生漏了)
	u["_revive_until"] = t + REVIVE_SEC
	_revq.append({"u": u, "t0": t, "to": maxf(1.0, to_hp), "n": 0, "dead": from_dead})


func revive_tick() -> void:
	if _revq.is_empty():
		return
	var t: float = battle._t
	var keep: Array = []
	for R in _revq:
		var u: Dictionary = R["u"]
		if not u.get("alive", false) and not bool(R["dead"]):
			continue
		if bool(R["dead"]) and u.get("alive", false):
			R["dead"] = false
		var due: int = mini(REVIVE_STEPS, int(floor((t - float(R["t0"])) / (REVIVE_SEC / float(REVIVE_STEPS)) + 0.0001)))
		while int(R["n"]) < due:
			R["n"] = int(R["n"]) + 1
			var want: float = float(R["to"]) * float(R["n"]) / float(REVIVE_STEPS)
			var add: float = minf(want, float(u["maxHp"])) - float(u["hp"])
			if add > 0.0:
				_heal_apply(u, add)
				u["_heal_acc_t"] = t - 1.0   # 每段单独弹一个数字(不和下一段合并)
				_heal_flush(u)
		if int(R["n"]) < REVIVE_STEPS:
			keep.append(R)
	_revq = keep


func revive_clear() -> void:
	_revq.clear()


func _heal_flush(u: Dictionary) -> void:   # LoL式: 治疗累加器→静默0.15s(一波打完)或攒够0.6s→合并弹一个绿字(=实际回血)
	var acc: float = float(u.get("_heal_acc", 0.0))
	if acc <= 0.0:
		return
	if battle._t - float(u.get("_heal_acc_t", 0.0)) >= 0.15 or battle._t - float(u.get("_heal_acc_start", 0.0)) >= 0.6:
		if int(round(acc)) >= 1:
			battle._vfx._float_text(u["pos"] + Vector2(0, -40), "+" + str(int(round(acc))), battle._VC.color_of("heal-num"), false, "heal")   # 走飘字色表(→UIPalette.HEAL), 不再手抄 #06d6a0
			## ★★这里【不】挂绿光绿粒子。2026-09-12 我一度把 `heal_burst` 挂在这一行下面,
			##   那等于**全游戏 80 个治疗调用点一起换演出**。用户当场否:
			##   「我只让你对019做这次的绿光和绿粒子，你不对把其他的也全用了吧」
			##   ⇒ 绿光绿粒子只接在 `equip_tick_system._tick_anemone`(019 自己)里。
			##   **范围由需求定, 不由我推广。**
		u["_heal_acc"] = 0.0
		u["_heal_acc_start"] = 0.0

# 韧性: CC实际时长 = 基础 ×(1-韧性), 最多减90%
## 眩晕唯一入口(收口自原先分散的 17 处 `X["stun_until"] = maxf(...)`).
##
## 为什么收口: 巡检 171 局抓到 2 例单位被连续眩晕 11 秒(彩虹龟/忍者龟), 且每次采样"剩余"都只有 1.7~1.8s
## —— 不是一次长控, 是 ~2 秒的眩晕被反复续上。原先 17 个施加点各写各的, 既查不出是谁在续,
## 以后想加递减(DR)也得改 17 处。现在: 韧性(battle._cc_dur)、来源记录、将来的 DR 规则都只在这里。
##
## tenacity=false 用于【自身施法定身】(缩头/亡灵拉全场等), 那是自己给自己上的动作锁, 不该吃自己的韧性。
## 这只单位现在免控吗。
##
## ★2026-08-21 新增。由来: `_stun()` 被免疫时是**静默 return**, 不返回任何东西 ⇒
##   调用方**拿不到"它被免疫了"这件事**。而近战小将的新机制需要"目标免控就改成
##   直接结算伤害、不把自己拉过去"(用户 2026-08-20 拍板), 没有这个查询就写不出来。
## ★读的是 `_stun` 用的**同一个字段**, 不另起一套 —— 手抄的副本必然落后。
## ★被控 = 眩晕 / 施法定身 / 击飞(与主循环 _tick_unit 里 stunned + airborne 同一口径)。
##   用户 2026-10-16: 被控时自动触发的被动、延迟出手的技能都不该出手(忍者冲刺那次起, 十只龟核查扫出同类 10+ 处)。
##   所有「自动出手 / 延迟结算」的入口统一问这里, 不各自抄一份 stun_until。
func is_controlled(u) -> bool:
	if not (u is Dictionary):
		return false
	return battle._t < float(u.get("stun_until", 0.0)) or battle._t < float(u.get("channel_until", 0.0)) or bool(u.get("airborne", false)) or bool(u.get("_assembling", false))


func _is_cc_immune(u) -> bool:
	if not (u is Dictionary):
		return false
	return battle._t < float((u as Dictionary).get("cc_immune_until", 0.0))


## ★施法定身(2026-10-15): 施法期间不能移动、攻击、充龟能 —— 但【不是眩晕】:
##   不受免控 / 韧性影响, 不显示眩晕, 不吃「被眩晕的敌人受到伤害提高」(奇械易碎)这类加成。
##   原来打击 / 龟派气波 / 万千触须 / 缩头四处都拿 _stun(自己) 当定身 ⇒ 带免控时定不住,
##   施法期间又被当成「被眩晕」多挨 25%(用户 2026-10-15「打击这个技能的实现应该有问题吧」)。
##   读它的只有两处: _tick_unit 的 stunned(不移动不出手) 与龟能充能门槛。
func channel(u: Dictionary, sec: float) -> void:
	u["channel_until"] = maxf(float(u.get("channel_until", 0.0)), battle._t + sec)


func _stun(u: Dictionary, sec: float, src_tag: String, no_tenacity: bool = false) -> void:
	if battle._untouch_block(u, "stun"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	# ★免控窗口(2026-07-28): 单位在 cc_immune_until 之前免疫一切眩晕/冻结。
	#   加在【唯一入口】而不是各技能自己判 —— 财神梭哈投币期免控是第一个用例, 但这是通用能力,
	#   写进技能里就等于下一个要用的人再写一遍(眩晕收口前正是 17 处各写各的)。
	if battle._t < float(u.get("cc_immune_until", 0.0)):
		battle._equip_sys.tally.on_cc_block(u, "stun")   # ④ 装备统计: 066「免疫控制 N 次」
		return
	var d: float = sec if no_tenacity else battle._cc_dur(u, sec)
	if battle._audit:
		# ★无条件记账. 第一版只在"已晕着又被续"时记, 结果明细恒为空 —— 因为控制是在采样缝隙里
		# 断开再重上的(每次都是"当前没晕"→不记), 而 1 秒一次的采样看不见那个缝, 于是把
		# "断续被控 11 秒"误报成"连续眩晕 11 秒"。指标要数【施加次数】, 不是数采样。
		var ch: Dictionary = u.get("_stun_chain", {})
		ch[src_tag] = int(ch.get(src_tag, 0)) + 1
		u["_stun_chain"] = ch
		u["_stun_n"] = int(u.get("_stun_n", 0)) + 1
	var _was_stun: bool = float(u.get("stun_until", 0.0)) > battle._t
	u["_stun_src"] = src_tag
	u["stun_until"] = maxf(float(u.get("stun_until", 0.0)), battle._t + d)
	if not _was_stun and u.get("alive", false):   # ④ 装备统计:「眩晕 / 冰封 N 次」—— 数「从没晕到晕上」的次数, 续时长不算(有的效果每步重施); 已经被这一下打死的不算(不沉之锚 3★ 一击常直接打死)
		battle._equip_sys.tally.on_cc(u, "stun")   # `_freeze` 也是眩晕(电击器 / 霰弹 / 不沉之锚都走它) ⇒ 同一个键, 寒冰法杖在面板上改叫「冰封」

func _buff(u: Dictionary, stat: String, amount: float, pct: bool, sec: float = battle.BUFF_SEC) -> void:
	if battle._untouch_block(u, "buff"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	u["buffs"].append({"stat": stat, "amount": amount, "pct": pct, "until": battle._t + sec})
	battle._recalc_stats(u)

## 同一来源(tag)只留一条、再次施加只刷新时长(2026-10-16 十只龟核查: 糖果拳减攻原来每拳 append 一条, 5 秒内叠 3~4 层到 -45%~-60%)。
func _buff_refresh(u: Dictionary, stat: String, amount: float, pct: bool, tag: String, sec: float = battle.BUFF_SEC) -> void:
	if battle._untouch_block(u, "buff_refresh"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	for b in u["buffs"]:
		if str((b as Dictionary).get("tag", "")) == tag:
			b["until"] = battle._t + sec
			return
	u["buffs"].append({"stat": stat, "amount": amount, "pct": pct, "until": battle._t + sec, "tag": tag})
	battle._recalc_stats(u)


## 冰寒(spd_move_mult / spd_aspd_mult / spd_dbf_until)的唯一写入口。
## 2026-10-16 第二批龟核查: 竹子 / 水晶刺 / 龟壳燃烧区 / 寒冰药瓶各自直接覆盖这三个字段 ⇒
##   后来的弱冰寒把先前的强冰寒冲掉, 只写移速的那条还会把别人留下的攻速减益续上整段时长。
##   ⇒ 冰寒仍生效时各项取更强(更小)的那个, 时长取更晚的那个; 已过期就从头写。
## 只管减益: 增益(凤凰迅捷 / 熔岩暴走)走 move_buff_mult 与 haste_mult, 不进这里。
func apply_chill(o: Dictionary, move_mult: float, aspd_mult: float, sec: float) -> void:
	if battle._untouch_block(o, "chill"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	if battle._t < float(o.get("spd_dbf_until", 0.0)):
		o["spd_move_mult"] = minf(float(o.get("spd_move_mult", 1.0)), move_mult)
		o["spd_aspd_mult"] = minf(float(o.get("spd_aspd_mult", 1.0)), aspd_mult)
		o["spd_dbf_until"] = maxf(float(o.get("spd_dbf_until", 0.0)), battle._t + sec)
	else:
		o["spd_move_mult"] = move_mult
		o["spd_aspd_mult"] = aspd_mult
		o["spd_dbf_until"] = battle._t + sec

# 层数式 DoT 施加 (1:1 dot.gd apply_stacks). type∈[burn,poison,bleed]; 多次施加→累加层数. burn 检免疫.
## 诅咒每秒伤害 = 目标最大生命 × 这个比例(所有诅咒源统一: 幽灵/无头触须/彩虹)
const CURSE_HP_PCT := 0.05

## ★诅咒统一入口(2026-07-28 用户:「不要层数, 以秒数来, 每秒5%; 重复叠加可以叠加时长, 无限叠加」)
##
## 与 battle._add_dot 的区别: 那个是 append —— 重复施加会【并存多条】、伤害成倍
## (原来 登场诅咒 + 灵魂风暴 + 死亡诅咒 三条同时跑 = 15%/秒)。
## 诅咒改为: 同一目标【只保留一条】, 每秒固定 5% 最大生命真伤, 重复施加把【时长累加】上去(无上限)。
## → 总量相近但爆发被拉平成持续, 不会再出现"开局叠三层瞬间蒸发"。
##
## ★只对 curse 生效: 灼烧/中毒/流血/装备 DoT 全部照走 battle._add_dot, 行为不变。
##   (_add_dot 是全局函数, 直接改它会波及所有 DoT, 所以在这一层拦。)
## ★放在本类: 诅咒是【跨龟的全局状态效果】(幽灵/无头/彩虹共用), 不属于任何单只龟的系统;
##   本文件头自陈"DoT机制", _apply_dot_stacks 也在这里 —— 同层同家。
func _add_curse(tgt: Dictionary, sec: float, src = null) -> void:
	if battle._untouch_block(tgt, "curse"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	## 龟壳复制期施加的诅咒也按 60%(2026-11-09 探针: 复制灵魂风暴原来 100%)。缩【时长】不缩 dps ——
	##   一个目标只留一条诅咒、dps 统一 5%, 缩 dps 会连同一条上别人施加的那段一起缩。
	if battle._copy_fx_mult != 1.0:
		sec *= battle._copy_fx_mult
	var dps: float = float(tgt.get("maxHp", 0.0)) * CURSE_HP_PCT
	for d in tgt.get("dots", []):
		if str(d.get("tag", "")) == "curse":
			# 已过期的那条从【现在】起算, 否则会把过去的时间也累进去
			d["until"] = maxf(float(d.get("until", 0.0)), battle._t) + sec
			d["dps"] = dps                      # 最大生命可能中途变过 → 用当前值
			if src != null:
				d["src"] = src
			return
	battle._add_dot(tgt, "curse", dps, sec, src)


## 回血 / 护盾 / DoT 层的效果系数(2026-11-11)。
##   · 龟壳复制窗口(窗口主人 = 龟壳): 照旧, 窗口里谁得到的都按系数(复制的治疗技能给队友也是 60%)。
##   · 多重打击窗口(窗口主人 = 赌神, GamblerSystem.fx_enter): 只打折**窗口主人**自己得到的回血 / 护盾、和它施加的 DoT 层;
##     被打方在这一瞬间的反应(受击回血、受击护盾、反打的流血…)照满额(用户 11-11「可以照你说的这个方案来」)。
##     被打方反打的伤害本来就按它自己的 dmg_out_mult(= 1), 不受影响。`who` = 回血 / 护盾的得主, 或 DoT 的施加者。
func _fx_of(who) -> float:
	var m: float = battle._copy_fx_mult
	if m == 1.0:
		return 1.0
	var cs = battle._shell_sys.copy_src
	if cs is Dictionary and str((cs as Dictionary).get("id", "")) != "shell" and not (who is Dictionary and is_same(who, cs)):
		return 1.0
	return m


## 只挡单一类型的护盾: 012 海藻魔法盾(只挡魔法) → 127 纸面具物理盾(只挡物理)。两条伤害路径共用(CLAUDE.md §4.3)。
func _typed_shields(u: Dictionary, d: float, is_mag: bool, is_phy: bool) -> float:
	d = MagicShield.absorb(u, d, is_mag)
	return EqMaskBatch.phys_absorb(u, d, is_phy)


## 077 小手枪的带值封顶: 护盾先全额吸收, 落到生命值上的部分至多 `_dmg_cap_val`(用户 11-27「把盾打没之后再扣两点血」)。
## ★放在一切护盾与护盾之后才加的真伤(金弹 / 火控 / 腐蚀)之后: 原来只在 _mitigate_incoming 里封、有盾就跳过,
##   30 血 30 盾吃 100 点 ⇒ 盾吸 30、剩 70 全扣血直接死; 金弹那段真伤也绕过了封顶。两条伤害路径共用(§4.3)。
func _hp_cap(u: Dictionary, d: float) -> float:
	if u.get("_dmg_cap_one", false):   # 032 亡灵骷髅「任何一击恒为 1」: 同一个漏洞(金弹 / 腐蚀真伤在减伤之后才加), 同一处堵
		return minf(d, 1.0)
	var capv: float = float(u.get("_dmg_cap_val", 0.0))
	return minf(d, capv) if capv > 0.0 else d


## 受到致命伤害时的钩子(这一下会把血打空才进): 063 幽影墨囊(U6-A) / 134 威尼斯面具与 154 棕色筹码倒地复活。两条伤害路径共用(§4.3)。
func _lethal_hooks(u: Dictionary, d: float) -> float:
	if d <= 0.0 or float(u["hp"]) - d > 0.0:
		return d
	if u.get("_ink_sac", false):
		d = battle._equip_sys._eq_ink_sac(u, d)
	if (u.get("_ven_ready", false) or u.get("_chip_revive_ready", false)) and d > 0.0 and float(u["hp"]) - d <= 0.0:
		d = battle._equip_sys._mask_sys.revive(u, d)
	return d


func _apply_dot_stacks(u: Dictionary, type: String, stacks: int, src = null) -> void:
	if battle._untouch_block(u, "dot_stacks"):
		return   # §UNTOUCHABLE 训龟大师(见 RealtimeBattle3DScene._is_untouchable)
	if u is Dictionary and u.get("_gas_mask", false) and battle._equip_sys._mask_sys.dot_immune(u, type):
		return   # 133 防毒面具: 免疫灼烧 / 中毒 / 流血
	if u is Dictionary and battle._t < float(u.get("_gold_guard_until", 0.0)):
		return   # 155 金色筹码: 护罩期间免疫负面效果(持续伤害不上层)
	if u == null or not u.get("alive", false) or stacks <= 0:
		return
	var _dm: float = _fx_of(src)
	if _dm != 1.0:
		stacks = maxi(1, roundi(float(stacks) * _dm))   # 龟壳复制期: DoT层数也按60%; 多重打击窗口只打折攻击者施加的(_fx_of)
	if type == "burn":
		if u.get("_burnImmune", false):
			return
		var passive = u.get("passive", null)
		if passive is Dictionary and passive.get("burnImmune", false):
			return
	var ds: Dictionary = u["dot_stacks"]
	battle._equip_sys.tally.on_dot_add(u, type, stacks, int(ds.get(type, 0)), src)   # ④ 记下这几层是谁(哪件装备)加的
	ds[type] = int(ds.get(type, 0)) + stacks
	if src != null:
		u["dot_src"][type] = src

# 灼烧默认层数 = max(1, round(attacker.atk × 0.67))  (1:1 dot.gd default_burn_stacks)
# DoT 抗性减免(用户2026-07-19: 灼烧/中毒=魔法吃魔抗, 流血=物理吃护甲)。
# ★2026-07-22 用户拍板「DOT 要享受穿甲增伤等」→ 加入施加者的 护穿/法穿 与 damage_amp,
#   与 _resolve_dmg(7926-7945) 的口径一致。取值方式 = 【每跳实时查施加者】(用户选定,
#   而非施加时快照)。施加者死后单位字典【不销毁】, 属性仍在 → 继续按它死时的数值算, 不会归零。
#   ★已知限制(方案书 H19′): dot_src 只存最后一个施加者, 两人叠同种毒时前者的穿甲不生效。
func _dot_after_resist(u: Dictionary, dmg: float, magic: bool, src = null) -> int:
	var resist: float = float(u["mr"]) if magic else float(u["def"])
	if src is Dictionary:
		if magic:
			resist = resist * (1.0 - float(src.get("magic_pen_pct", 0.0))) - float(src.get("magic_pen", 0.0))
		else:
			resist = resist * (1.0 - float(src.get("armor_pen_pct", 0.0))) - float(src.get("armor_pen", 0.0))
	var mult: float = DamageMath.resist_multiplier(resist)
	var out = dmg * mult
	if src is Dictionary:
		out *= (1.0 + float(src.get("damage_amp", 0.0)))   # 攻击者增伤(信号放大器038 等)
	## ★受害者【减伤】属性(用户 2026-10-15「不影响持续伤害（如流血、灼烧）？」): 原来流血/灼烧/中毒一概不吃减伤
	##   (探针实测 50% 减伤与 0% 减伤掉血一样), 只有直接伤害在 _resolve_dmg 里吃。与直接伤害同一个封顶(DR_CAP 90%)。
	##   ⚠ 别挪到 _mitigate_incoming: 直接伤害在 _resolve_dmg 已乘过一次, 放那里会重复扣。
	out *= DamageMath.dr_mult(float(u.get("damage_reduction", 0.0)))
	if magic and str(u.get("id", "")) == "crystal":
		out *= CrystalSystem.MAGIC_DR_MULT   # 结晶共鸣「受到的魔法伤害」不分直接 / 持续(10-16: 原来只在 _resolve_dmg 里减)
	_dt_resolved = true                                    # 哨兵第三只眼: 这一段真算过抗性
	return maxi(1, int(round(out)))

# 层数 DoT 每秒结算 (1:1 dot.gd tick). 固定顺序 burn→poison→bleed; 出伤后层数衰减, ≤0 移除.


## 【攻速总倍率·单一事实源】真实冷却 = atk_interval / aspd_mult(u); 面板显示 = aspd_mult(u) / atk_interval。
## 由来与反向验证见 tests/verify_aspd_panel_live.gd(面板曾只读 atk_interval ⇒ 加成全看不见)。
func aspd_mult(u: Dictionary) -> float:
	var hf: float = maxf(1.0, float(u.get("haste_mult", 1.0))) if battle._t < float(u.get("haste_until", 0.0)) else 1.0
	var dbf: float = float(u.get("spd_aspd_mult", 1.0)) if battle._t < float(u.get("spd_dbf_until", 0.0)) else 1.0
	## ★096 效率层: 每层 +4% 攻速, 到期整条失效(第十批 E4 —— 原来 `eff_aspd_mult` 只有门禁在调, 这里不读 ⇒ 攻速一直没生效)。
	var eff: float = AxeEvolution.eff_aspd_mult(int(u.get("_axe_eff_n", 0))) if battle._t < float(u.get("_axe_eff_until", -1.0)) else 1.0
	return maxf(0.1, hf * dbf * eff * float(u.get("aspd_perm", 1.0)) * anchor_aspd(u) * float(u.get("_turret_aspd_mult", 1.0)))


func anchor_aspd(u: Dictionary) -> float:   # 不沉之锚017: 持有沉锚充能期间普攻+100%攻速(用户2026-07-19)
	var ast: Dictionary = u.get("eq_state", {}).get(battle._equip_sys.key_of(u, "p2eq_017"), {})
	if ast.is_empty():
		return 1.0
	if int(ast.get("anchor_charges", 0)) > 0:
		return 1.0 + EquipTickSystem.ANCHOR_ASPD
	# 刚用掉最后一点充能的这一发也算"持有充能"(避免末发掉速)
	return 2.0 if absf(battle._t - float(u.get("anchor_swing_t", -99.0))) < 0.001 else 1.0


## 魔法版的 `_phys_after_armor`: 只做魔抗减免(法穿/增伤/减伤/水晶共鸣), 不掷暴击。
## ★2026-10-11 全项目通读第四条: 原来没有这一个 ⇒ 「+N% 目标最大生命 魔法」这类定额段只能裸值传进
##   `_apply_damage_from`(那条路没有抗性公式), 或者各装备批次自己抄一份(074 那份就漏了水晶 ×0.8)。
func _magic_after_mr(u: Dictionary, raw: float, tgt: Dictionary) -> int:
	battle._last_dmg_type = "magic"; _dt_fresh = true; _dt_owner = tgt
	var resist: float = DamageMath.effective_resist(float(tgt["mr"]), float(u.get("magic_pen_pct", 0.0)), float(u.get("magic_pen", 0.0)))
	var d: float = raw * DamageMath.resist_multiplier(resist)
	d *= 1.0 + float(u.get("damage_amp", 0.0))
	_dt_resolved = true
	d *= DamageMath.dr_mult(float(tgt.get("damage_reduction", 0.0)))
	if str(tgt.get("id", "")) == "crystal":
		d *= CrystalSystem.MAGIC_DR_MULT
	return maxi(1, int(round(d)))
