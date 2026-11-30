class_name OtherworldSystem
extends RefCounted
## otherworld_system.gd —— 136 千面【里世界】(2026-11-26 · 方案书 docs/plans/20261125c-面具羁绊.md §3)
##
## 用户 11-25 夜 / 11-26:「开打第 8 秒随机拽取对面一个人进入一个新里世界…偷取属性」「决斗改为十二秒…从场上消失到另外一个里世界…
##   地图上需要有个按钮，可以调整观众的视角，从主地图切换到里世界」「同时拥有多个千面要拽人的时候，我们只开一个里世界…所有被牵连到的人都会到里世界来」
##   「里世界里面…只存在一方的队伍，另一方被打死完了之后，他们就会回到这个主世界」「偷的属性…在你进入里世界的时候开偷，然后一直持续到这个战场结束」
##
## ── 做法 ──────────────────────────────────────────────────────
## 里世界是一个「相位」, 不是另一块地: 被拽进去的单位原地挂 `_ow = true`, 位置不动。
##   · 敌我原语 `battle._is_hostile` 先过 `separated(a, b)` ⇒ 主世界与里世界互相不当敌人:
##     选目标、范围伤害(_enemies_of)、嘲讽全都自动隔开(全工程敌我判断只有这一个入口, 见 battle_targeting §HOSTILE)。
##   · 画面: 主世界视角下里世界的人隐去; 切到里世界视角只看得见里世界的人(battle_render 读 `battle._ow_view`)。
##   · 结束(12 秒到 / 一方在里世界里全灭): 所有人原地回到主世界, `_ow` 清掉。
## 偷属性: 每个千面携带者从它拽进来的那一个身上, 拽进去那一刻一次偷 20/40/95% 攻击力、护甲、魔抗(按对方当前底数), 直接改两边的
##   base_atk / base_def / base_mr ⇒ 一直留到这个战场结束(换路整体重建单位字典, 自然清零)。
##   11-29 逐件审 用户「不是每秒持续的偷啊…被拉进去的时候直接偷」(原每秒 3/5/10%); 改名【千变世界】(玩家看得到的字; 代码里仍叫 ow)。
const OW_AT := 8.0
## 抓取演出: 第 8 秒被拽的人头上先出面具印记、鬼手抓过去, 0.6 秒后才真的进里世界(参考莫德凯撒 R 先印记后抓, 研究 docs/studies/20261126-参考-莫德凯撒R死亡之境.md)
const OW_GRAB := 0.6
const OW_SEC := 12.0
const OW_STEAL := [0.20, 0.40, 0.95]   # 拽进去那一刻一次偷(11-29 用户「百分之二十、百分之四十…三星要非常强…百分之九十五」)
## 里世界那块地: 跟主岛一样大(技能射程 / 走位空间都不变), 往远处挪 OW_SHIFT 像素(镜头切过去才看得见)
const OW_SHIFT := Vector2(0.0, 2600.0)

var battle
var _carriers: Array = []     # {u, si, used}
var active := false
var t0 := 0.0
var members: Array = []       # 单位字典(is_same 比较, 不当键)
var pairs: Array = []         # {thief, victim, si, acc, ck}
var _grabs: Array = []        # 抓取中: {thief, victim, si, ck, t_end}
## 里世界开着期间, 主世界里出现过能打的单位的阵营(main_over 只认「出现过、后来打没了」, 不认「被拉空」)
var _main_seen := {}
## 门禁量(block_* = 两个世界之间被挡掉的作用, 按落地点分; snap = 站错世界被放回的次数)
var stat := {"pull": 0, "open": 0, "close": 0, "steals": 0, "snap": 0}
## 这一路开过里世界 ⇒ 每步归位(关了之后也要跑: 回到主世界的人身上可能还挂着按里世界坐标写位置的技能)
var _snap_live := false
var last_close_reason := ""


func _init(b) -> void:
	battle = b


## a 与 b 一个在里世界、一个在主世界 ⇒ 互相看不见
static func separated(a, b) -> bool:
	if not (a is Dictionary) or not (b is Dictionary):
		return false
	return bool((a as Dictionary).get("_ow", false)) != bool((b as Dictionary).get("_ow", false))


## ★11-30 用户「如果你是精英小将或者近战小将, 放那个技能…这个时候你被拉进去是什么情况呢？」
##   技能放到一半被拽(或目标被拽): 技能闭包 / tween / 协程里抓着的目标与坐标还在另一个世界 ⇒
##   探针 tests/probes/_probe_ow_midcast 量到 87 个技能里约 35 个跨世界掉血 / 被晕 / 被推, 人站到另一块地上, 人体浪板 / 熔岩龟悬在半空。
##   落地层在这里统一挡(两个世界互不影响, 用户 11-26「两个世界互不敌对」), 照训龟大师 _untouch_block 的写法: 挡掉 + 按落地点计数。
func block(src, tgt, where: String) -> bool:
	if not separated(src, tgt):
		return false
	var k := "block_" + where
	stat[k] = int(stat.get(k, 0)) + 1
	return true


## 每个 sim 步结尾: 站错世界的人放回自己那块地上的同一相对位置(两块地一样大, 只差 OW_SHIFT)。
##   技能 tween / 冲刺 / 跳跃按拽之前那个世界的坐标往下写 ⇒ 这里换算过去, 动作在自己的世界里播完, 不会跑到另一块地上。
func snap_worlds() -> void:
	if not _snap_live:
		return
	var rc: Vector2 = battle.ARENA.position + battle.ARENA.size * 0.5
	var oc: Vector2 = rc + OW_SHIFT
	for u in battle._units:
		if not (u is Dictionary) or not u.get("alive", false) or battle._is_untouchable(u):
			continue
		var p := Vector2(u["pos"])
		var in_ow: bool = DetMath.dist2(p, oc) < DetMath.dist2(p, rc)
		var want: bool = bool(u.get("_ow", false))
		if in_ow == want:
			continue
		u["pos"] = ArenaShape.clamp_in(p + (OW_SHIFT if want else -OW_SHIFT), battle.ARENA)
		u["_nav_path"] = PackedVector2Array()
		stat["snap"] = int(stat.get("snap", 0)) + 1


func add_carrier(u: Dictionary, si: int, ck: String = "p2eq_136") -> void:
	_carriers.append({"u": u, "si": si, "used": false, "ck": ck})


func _in(u: Dictionary) -> bool:
	for m in members:
		if is_same(m, u):
			return true
	return false


func _enter(u: Dictionary) -> void:
	if _in(u):
		return
	u["_ow"] = true
	u["_ow_pos0"] = Vector2(u["pos"])
	u["pos"] = Vector2(u["pos"]) + OW_SHIFT   # 整体平移到里世界那块地(相对站位不变)
	u["_nav_path"] = PackedVector2Array()
	members.append(u)


func _leave(u: Dictionary) -> void:
	u["_ow"] = false
	if u.has("_ow_pos0"):
		u["pos"] = ArenaShape.clamp_in(Vector2(u["_ow_pos0"]), battle.ARENA)   # 回到进去之前的位置
		u.erase("_ow_pos0")
	u["_nav_path"] = PackedVector2Array()


static func ow_rect_of(arena: Rect2) -> Rect2:
	return Rect2(arena.position + OW_SHIFT, arena.size)


func _victim_for(c: Dictionary):
	var pool: Array = []
	for o in battle._units:
		if not (o is Dictionary) or not o.get("alive", false) or bool(o.get("_ow", false)):
			continue
		## 按阵营挑, 不走 _is_hostile: 携带者自己可能已被对面的千面拽进里世界, 那时 _is_hostile 会把主世界的人全隔开
		if str(battle._tamed_side(o)) == str(battle._tamed_side(c)) or bool(o.get("hijacked", false)) 				or bool(o.get("_isEgg", false)) or battle._is_untouchable(o) or o.get("_egg_fence", false):
			continue
		pool.append(o)
	if pool.is_empty():
		return null
	return pool[battle._battle_rng.randi() % pool.size()]


## 切换世界后, 指着另一个世界的目标一律放掉(下一帧重新索敌)
func _drop_cross_targets() -> void:
	for u in battle._units:
		if not (u is Dictionary):
			continue
		var t = u.get("target", null)
		if t is Dictionary and separated(u, t):
			u["target"] = null
		var tb = u.get("taunt_by", null)
		if tb is Dictionary and separated(u, tb):
			u["taunt_by"] = null
			u["taunt_until"] = 0.0


func tick(_delta: float) -> void:
	var t := float(battle._t)
	var el: float = t - float(battle._sd_t0)
	for c in _carriers:
		var cu: Dictionary = c["u"]
		if bool(c["used"]) or not cu.get("alive", false) or el < OW_AT:
			continue
		c["used"] = true
		var v = _victim_for(cu)
		if not (v is Dictionary):
			continue
		_grabs.append({"thief": cu, "victim": v, "si": int(c["si"]), "ck": str(c.get("ck", "p2eq_136")), "t_end": t + OW_GRAB})
		battle._equip_sys._mask_sys._fx("ow_grab", [cu, v, OW_GRAB])
	var still: Array = []
	for g in _grabs:
		if t < float(g["t_end"]):
			still.append(g)
			continue
		var cu: Dictionary = g["thief"]
		var v: Dictionary = g["victim"]
		if not cu.get("alive", false):
			continue   # 抓的过程中携带者死了: 不进
		if not v.get("alive", false):
			## 被抓的人在这 0.6 秒里死了 ⇒ 当场换一个敌人重抓(11-30 用户「有概率拉不进人」: 原来直接作废, 玩家看到抓了个空)
			var v2 = _victim_for(cu)
			if v2 is Dictionary:
				still.append({"thief": cu, "victim": v2, "si": int(g["si"]), "ck": str(g["ck"]), "t_end": t + OW_GRAB})
				battle._equip_sys._mask_sys._fx("ow_grab", [cu, v2, OW_GRAB])
			continue
		if not active:
			active = true
			t0 = t
			ArenaShape.ow_rect = ow_rect_of(battle.ARENA)
			_snap_live = true
			stat["open"] += 1
			if battle.get("_equip_sys") != null:
				battle._equip_sys._mask_sys._fx("ow_open", [])
		var p0c := Vector2(cu["pos"])
		var p0v := Vector2(v["pos"])
		_enter(cu)
		_enter(v)
		_main_seen = {}   # 每拽一次重新数: 「出现过」从这一步之后算起(第二件千面把对面拉空也不会当场关)
		pairs.append({"thief": cu, "victim": v, "si": int(g["si"]), "ck": str(g["ck"])})
		stat["pull"] += 1
		_drop_cross_targets()
		battle._equip_sys._mask_sys._fx("ow_pull", [cu, v, p0c, p0v])
		_steal(cu, v, float(OW_STEAL[int(g["si"])]), str(g["ck"]))   # 拽进去那一刻一次偷完
	_grabs = still
	if not active:
		return
	## 结束: 12 秒到 / 里世界里只剩一方
	var sides := {}
	for m in members:
		if m.get("alive", false):
			sides[str(battle._tamed_side(m))] = true
	if t - t0 >= OW_SEC:
		close("time")
	elif sides.size() < 2:
		close("wipe")
	elif _main_side_out():
		close("main_over")   # 用户 11-26「(主世界)人结束了之后，那里世界就消失了嘛，人就全部出来了」


## 主世界里有一方已经一个能打的都没有了(里世界里的不算)
## ★11-30 用户「千面有 bug，有概率拉不进人」: 原来只看「现在有没有」⇒ 千面把某一方主世界里最后一个人拽进来的那一步,
##   主世界那一方就是 0 ⇒ 同一步判 main_over 当场关, 拽进去 0.02 秒又放出来(探针 tests/probes/_probe_ow_pull)。
##   用户 11-26 的原意是「(主世界)人结束了之后」—— 主世界的仗打完了, 不是被千面拉空。
##   ⇒ 只认「里世界开着期间主世界里有过这一方的人, 现在一个都没了」; 拉空的那一方从没出现过 ⇒ 不关, 等 12 秒或里世界里分出胜负。
func _main_side_out() -> bool:
	var alive := {"left": 0, "right": 0}
	var inert: Dictionary = battle.get("_DL_INERT_SUMMON") if battle.get("_DL_INERT_SUMMON") is Dictionary else {}
	for u in battle._units:
		if not (u is Dictionary) or not u.get("alive", false) or bool(u.get("_ow", false)):
			continue
		if bool(u.get("_isEgg", false)) or battle._is_untouchable(u):
			continue
		if bool(u.get("is_summon", false)) and inert.has(str(u.get("summon_kind", ""))):
			continue
		var sd := str(battle._tamed_side(u))
		alive[sd] = int(alive.get(sd, 0)) + 1
		_main_seen[sd] = true
	for sd in ["left", "right"]:
		if bool(_main_seen.get(sd, false)) and int(alive[sd]) == 0:
			return true
	return false


func _steal(th: Dictionary, vi: Dictionary, pct: float, ck: String = "p2eq_136") -> void:
	stat["steals"] += 1
	## 偷到的量记进这一件千面的装备状态(属性面板「偷取 +X」读它) + 携带者身上的总量(光环大小读它)
	var es: Dictionary = th.get("eq_state", {})
	var st: Dictionary = es.get(ck, {}) if es.get(ck, null) is Dictionary else {}
	var got := {}
	for f in ["base_atk", "base_def", "base_mr"]:
		var amt: float = maxf(0.0, float(vi.get(f, 0.0))) * pct
		vi[f] = float(vi.get(f, 0.0)) - amt
		th[f] = float(th.get(f, 0.0)) + amt
		got[f] = amt
		st["ow_" + f] = float(st.get("ow_" + f, 0.0)) + amt
	es[ck] = st
	th["eq_state"] = es
	th["_ow_stolen"] = float(th.get("_ow_stolen", 0.0)) + float(got["base_atk"]) + float(got["base_def"]) + float(got["base_mr"])
	vi["_ow_drained"] = int(vi.get("_ow_drained", 0)) + 1
	battle._recalc_stats(vi)
	battle._recalc_stats(th)
	battle._equip_sys._mask_sys._fx("ow_steal", [th, vi, got])


func close(reason: String) -> void:
	if not active:
		return
	active = false
	_main_seen = {}
	last_close_reason = reason
	stat["close"] += 1
	var returned: Array = members.duplicate()
	for m in members:
		if m is Dictionary:
			_leave(m)
	members.clear()
	pairs.clear()
	ArenaShape.ow_rect = Rect2()
	_drop_cross_targets()
	battle._equip_sys._mask_sys._fx("ow_close", [reason, returned])


func clear_all() -> void:
	for m in members:
		if m is Dictionary:
			_leave(m)
	members.clear()
	pairs.clear()
	_carriers.clear()
	_grabs.clear()
	_main_seen = {}
	_snap_live = false
	active = false
	ArenaShape.ow_rect = Rect2()
