class_name EqCountdown
extends RefCounted
## 周期装备「下一次还要多久」(2026-11-28 装备逐件审 5–9 件, 用户「信息面板那里…向玩家去展示, 比如说下个东西还有多少秒释放」)。
## 显示成装备格上的**充能条**(用户 11-28 #13「不需要加倒计时…以这个进度条的形式…充能条形式」, 取代同日先做的「本局」第一行「N 秒后<动作>」):
##   头像下装备格(与 CHARGE 表那些件同一种条) + 信息面板装备格底边一条。攒满 = 这一下要放了。
##   多段件(041 涨潮中 / 060 撑伞中)第二段换条色、从满往下走(效果还剩多久)。
##
## ★只读、只供显示: 每帧把各件**已有的**计时器换算成进度(0~FILL_Q), 写进单位字段 `_eq_cd[份号]`。
##   不改任何计时器 ⇒ 不改对局结果(对局指纹 ReplayRecorder.fingerprint 不含它; RULES_VER 不动)。
##   量化成 FILL_Q 级、只在变了时写 ⇒ 不把直播数据撑大。`_eq_cd` 在 StreamRecorder.UKEYS_INFO ⇒ 观战 / 回放一致。
## ★计时器各件存法不统一(历史原因: 主场景周期车 / 装备条目 / eq_state / 各批累加器), 这张表登记每件读哪个:
##   ["iv"]                 eq_state[份号].iv_t, 周期 = 主场景 _EQ_CUSTOM_IV / EquipSystem.EQ_IV_BATCH1(通用周期车 _tick_eq_intervals)
##   ["e", 键, 周期]        装备条目 e[键] 从 0 往上数(EquipTickSystem 那一族)
##   ["s", 键, 周期]        eq_state[份号][键] 往上数
##   ["acc", 字段, 前缀, 周期]  u[字段][前缀 + 份号] 往上数(各批 _acc)
##   ["fn", 名字]           特殊件, 见 _special
##   ["cnt", 字段, 前缀, 每几次]  按攻击次数触发的件: u[字段][前缀 + 份号] = 已攒几次 ⇒ 条按次数一格一格涨
## 周期可以是数, 也可以是按星级的数组。
## ★一件周期件不在这张表里 ⇒ 必须在 LEDGER 里写明为什么(verify_eq_countdown 逐件对账, 新加的周期件漏登记就红)。
const SRC := {
	"p2eq_001": ["e", "rust_t", EquipTickSystem.RUST_IV],
	"p2eq_004": ["iv"],
	"p2eq_006": ["e", "storm_t", EquipTickSystem.SWORD_STORM_IV],
	"p2eq_007": ["e", "bsw_t", EquipTickSystem.BROADSWORD_IV],
	"p2eq_008": ["e", "coral_t", EquipTickSystem.CORAL_IV],
	"p2eq_012": ["e", "jelly_t", EquipTickSystem.JELLY_IV],
	"p2eq_014": ["fn", "fortress"],
	"p2eq_016": ["e", "ironwall_t", EquipTickSystem.IRONWALL_IV],
	"p2eq_018": ["e", "shell_t", EquipTickSystem.SHELL_IV],
	"p2eq_019": ["e", "anemone_t", EquipTickSystem.ANEMONE_IV],
	"p2eq_020": ["e", "dumbbell_t", EquipTickSystem.DUMBBELL_IV],
	"p2eq_021": ["e", "barnacle_t", EquipTickSystem.BARNACLE_IV],
	"p2eq_022": ["iv"],
	"p2eq_025": ["e", "thunder_t", EquipTickSystem.THUNDER_IV],
	"p2eq_028": ["iv"],
	"p2eq_034": ["s", "doll_t", EquipTickSystem.DOLL_IV],
	"p2eq_035": ["fn", "gear"],
	"p2eq_037": ["iv"],
	"p2eq_041": ["fn", "tide"],
	"p2eq_040": ["iv"],
	"p2eq_042": ["iv"],
	"p2eq_048": ["iv"],
	"p2eq_049": ["iv"],
	"p2eq_050": ["iv"],
	"p2eq_051": ["iv"],
	"p2eq_052": ["iv"],
	"p2eq_053": ["iv"],
	"p2eq_057": ["iv"],
	"p2eq_060": ["fn", "parasol"],
	"p2eq_067": ["iv"],
	"p2eq_075": ["iv"],
	"p2eq_093": ["s", "emp_t", IncenseStoneSystem.EMP_IV],
	"p2eq_095": ["fn", "holy"],
	"p2eq_098": ["acc", "_bomb_acc", "", EqBombBatch.TUBE_IV],
	"p2eq_099": ["acc", "_bomb_acc", "", EqBombBatch.GRENADE_IV],
	"p2eq_100": ["acc", "_bomb_acc", "", EqBombBatch.SMOKE_IV],
	"p2eq_101": ["acc", "_bomb_acc", "", EqBombBatch.STICKY_IV],
	"p2eq_104": ["acc", "_bomb_acc", "", EqBombBatch.TIMER_IV],
	"p2eq_109": ["acc", "_dagger_acc", "", EqDaggerBatch.KNIFE_IV],
	"p2eq_117": ["cnt", "_magic_acc", "note:", EqMagicBatch.NOTE_EVERY],
	"p2eq_110": ["acc", "_dagger_acc", "", EqDaggerBatch.KUNAI_IV],
	"p2eq_121": ["acc", "_magic_acc", "storm:", EqMagicBatch.STORM_IV],
	"p2eq_138": ["acc", "_spear_acc", "harp:", EqSpearBatch.HARPOON_IV],
	"p2eq_139": ["acc", "_spear_acc", "jav:", EqSpearBatch.JAV_IV],
	"p2eq_144": ["acc", "_spear_acc", "atl:", EqSpearBatch.ATL_IV],
	## 11-28 逐件审 #30 起补接(原台账「待逐件审到时接」)
	"p2eq_027": ["fn", "baton"],
	"p2eq_078": ["fn", "eel"],
	"p2eq_126": ["fn", "pages"],
}

## 文案写着「每 X 秒」却不进上表的, 逐件写原因(只许变短: 接上了就删)。
const LEDGER := {
	"p2eq_017": "节拍 0.25 秒(持续回血), 倒计时没有意义",
	"p2eq_024": "跟全局 2.5 秒装备节拍(EQ_TICK)叠层, 是持续成长不是一次释放",
	"p2eq_036": "跟全局节拍每秒回血, 持续效果不是一次释放",
	"p2eq_056": "跟全局 2.5 秒装备节拍, 且只在有靶子时出手",
	"p2eq_055": "计时挂在被钩住的敌人身上, 不是携带者的周期",
	"p2eq_068": "装备格已有自己的充能条(can_pct: 受伤存进的充能), 不再叠一条周期条",
	"p2eq_076": "技能后 0.15 秒一支的连射, 不是周期件",
	"p2eq_080": "计时在旋翼机召唤物身上(看召唤物面板)",
	"p2eq_086": "装备格已有自己的充能条(shots_pct: 离终极射线还差几发), 不再叠一条周期条",
	"p2eq_087": "装备格已有自己的充能条(ballast_pct: 压载舱), 不再叠一条周期条",
	"p2eq_091": "节拍 0.25 秒(持续回血), 倒计时没有意义",
	"p2eq_092": "节拍 0.25 秒(毒雾), 倒计时没有意义",
	"p2eq_094": "阵亡后墓碑的计时, 携带者已不在场",
	"p2eq_129": "已有自己的「N 秒后换脸」",
	"p2eq_142": "已有自己的「N 秒后举盾」",
	"p2eq_146": "已有自己的「N 秒后引导」",
}


static func _iv_of(v, si: int) -> float:
	if v is Array:
		return float((v as Array)[clampi(si, 0, (v as Array).size() - 1)])
	return float(v)


## 这一份装备离下一次还有多久 + 第几段 + 这一段多长(多段件: 060 收伞 / 撑伞, 041 涨潮前 / 涨潮中)。
## x = 剩余(秒; cnt 件是次数); HIDE = 这一刻不该显示(未开始 / 已停); ≤ 0 = 到点了还没放(被控 / 等目标进范围)⇒ 条满着。
## y = 段号(单段件恒 0); z = 这一段的总长(同 x 的单位)。
const HIDE := -1.0e9
## _eq_cd 里一件只存一个整数: 段号 × PHASE_STRIDE + 进度(0~FILL_Q; -1 = 不显示)
const PHASE_STRIDE := 10000
const FILL_Q := 100
## 条色: 第 0 段 = 攒着(同 CHARGE 表默认充能蓝); 第 1 段 = 效果进行中(还剩多久, 从满往下走)
const BAR_COLORS := ["#5ad2ff", "#ffd93d"]


static func left(battle, u: Dictionary, e: Dictionary, ck: String) -> Vector3:
	var iid := str(e.get("id", ""))
	var src = SRC.get(iid, null)
	if not (src is Array):
		return Vector3(HIDE, 0, 1)
	var si := clampi(int(e.get("star", 1)), 1, 3) - 1
	var stt = (u.get("eq_state", {}) as Dictionary).get(ck, {})
	if not (stt is Dictionary):
		stt = {}
	var a: Array = src
	match str(a[0]):
		"iv":
			var iv: float = float(battle._EQ_CUSTOM_IV.get(iid, 0.0))
			if iv <= 0.0:
				iv = float(EquipSystem.EQ_IV_BATCH1.get(iid, 0.0))
			return Vector3(iv - float(stt.get("iv_t", 0.0)), 0, iv)
		"e":
			return Vector3(_iv_of(a[2], si) - float(e.get(str(a[1]), 0.0)), 0, _iv_of(a[2], si))
		"s":
			return Vector3(_iv_of(a[2], si) - float(stt.get(str(a[1]), 0.0)), 0, _iv_of(a[2], si))
		"acc", "cnt":
			var d = u.get(str(a[1]), {})
			var t: float = float((d as Dictionary).get(str(a[2]) + ck, 0.0)) if d is Dictionary else 0.0
			return Vector3(_iv_of(a[3], si) - t, 0, _iv_of(a[3], si))
		"fn":
			return _special(battle, u, e, ck, stt, si, str(a[1]))
	return Vector3(HIDE, 0, 1)


static func _special(battle, u: Dictionary, e: Dictionary, ck: String, stt: Dictionary, si: int, nm: String) -> Vector3:
	match nm:
		"fortress":
			## 硬化没叠满之前不汲取(计时预置满格等着) ⇒ 不显示倒计时, 叠满后才开始
			if int(stt.get("harden_stacks", 0)) < int(stt.get("harden_cap", EquipTickSystem.FORTRESS_CAP)):
				return Vector3(HIDE, 0, 1)
			return Vector3(EquipTickSystem.FORTRESS_IV - float(e.get("fortress_t", 0.0)), 0, EquipTickSystem.FORTRESS_IV)
		"gear":
			## 本场已经给满 GEAR_CAP 枚 ⇒ 不再给, 不显示
			var gkey := "%s|%s|%d" % [str(u.get("side", "")), str(u.get("id", "")), (u.get("equips", []) as Array).find(e)]
			if int(battle._equip_tick_sys._gear_made.get(gkey, 0)) >= int(EquipTickSystem.GEAR_CAP[si]):
				return Vector3(HIDE, 0, 1)
			return Vector3(float(EquipTickSystem.GEAR_IV[si]) - float(stt.get("gear_t", 0.0)), 0, float(EquipTickSystem.GEAR_IV[si]))
		"holy":
			## 圣光护盾是全场一个钟(ShieldSynergySystem._t_holy), 所有携带者同一刻拿盾
			return Vector3(ShieldSynergySystem.HOLY_PERIOD - float(battle._shield_syn._t_holy), 0, ShieldSynergySystem.HOLY_PERIOD)
		"parasol":
			## 060 水母伞: 收着 PARASOL_IDLE 秒 → 撑开 PARASOL_OPEN 秒 → 收起…(计时 eq_state.pa_t, 每段从 0 数)
			if bool(stt.get("pa_open", false)):
				return Vector3(EqSpiritBatch.PARASOL_OPEN - float(stt.get("pa_t", 0.0)), 1, EqSpiritBatch.PARASOL_OPEN)
			return Vector3(EqSpiritBatch.PARASOL_IDLE - float(stt.get("pa_t", 0.0)), 0, EqSpiritBatch.PARASOL_IDLE)
		"baton":
			## 027 电击器: 没在就绪时冷却 3 秒往上攒; 就绪了就满格等下一次攻击; 电击层数用完 ⇒ 不显示
			if int(stt.get("baton_charges", 0)) <= 0:
				return Vector3(HIDE, 0, 1)
			if bool(stt.get("baton_ready", false)):
				return Vector3(0.0, 0, 3.0)
			return Vector3(3.0 - float(stt.get("baton_cd", 0.0)), 0, 3.0)
		"eel":
			## 078 双管枪: 单位上的累加器 _g078_t 往 EEL_IV 攒(满格后等敌人进射程)
			return Vector3(EqGunBatch.EEL_IV - float(u.get("_g078_t", 0.0)), 0, EqGunBatch.EEL_IV)
		"pages":
			## 126 浮空魔典: 只有远程携带(pmode 2)才补书页; 书页满了不补 ⇒ 不显示
			var mk: String = "pmode:" + ck
			var macc = u.get("_magic_acc", {})
			if not (macc is Dictionary) or int(float((macc as Dictionary).get(mk, 0.0))) != 2:
				return Vector3(HIDE, 0, 1)
			if float((macc as Dictionary).get("pages:" + ck, 0.0)) >= float(EqMagicBatch.PAGE_N[si]):
				return Vector3(HIDE, 0, 1)
			var rg: float = float(EqMagicBatch.PAGE_REGEN[si])
			return Vector3(rg - float((macc as Dictionary).get("pregen:" + ck, 0.0)), 0, rg)
		"tide":
			## 041 潮汐药水: 登场 TIDE_DELAY 秒后涨潮(到点时刻 tide_due, 登场时记) → 涨潮中(tide_end, 涨潮时记) → 退潮后不再显示。
			##   两个时刻只供显示(EquipStatsApply 记下, 结算走 _pending_shots, 不读它们)
			if bool(stt.get("tide_on", false)):
				return Vector3(float(stt.get("tide_end", 0.0)) - float(battle._t), 1, maxf(0.01, float(stt.get("tide_dur", 1.0))))
			if stt.has("tide_due") and float(battle._t) < float(stt["tide_due"]) + 0.5:
				return Vector3(float(stt["tide_due"]) - float(battle._t), 0, EquipSystem.TIDE_DELAY)
			return Vector3(HIDE, 0, 1)
	return Vector3(HIDE, 0, 1)


## 条上该填多少(0~1): 第 0 段攒着 ⇒ 1 - 剩余 / 总长(到点 = 满); 第 1 段效果进行中 ⇒ 剩余 / 总长(从满往下走)。
static func fill_of(lp: Vector3) -> float:
	var r: float = clampf(lp.x / maxf(0.0001, lp.z), 0.0, 1.0)
	return r if int(lp.y) >= 1 else 1.0 - r


## 每帧(通用周期车之后)把进度写进 u._eq_cd[份号]; 只在变了的时候写。
static func mirror(battle, u: Dictionary) -> void:
	var eqs: Array = u.get("equips", [])
	if eqs.is_empty():
		return
	var es = battle._equip_sys
	var ckp: Array = es.ck_save()
	var cur = u.get("_eq_cd", {})
	var out: Dictionary = (cur as Dictionary).duplicate() if cur is Dictionary else {}
	var changed := false
	for e in eqs:
		if not (e is Dictionary) or not SRC.has(str(e.get("id", ""))):
			continue
		es.ck_set(u, e)
		var ck: String = es.key_of(u, str(e["id"]))
		var lp: Vector3 = left(battle, u, e, ck)
		var v: int = -1 if lp.x <= HIDE * 0.5 else roundi(fill_of(lp) * FILL_Q) + int(lp.y) * PHASE_STRIDE
		if int(out.get(ck, -2)) != v:
			out[ck] = v
			changed = true
	es.ck_restore(ckp)
	if changed:
		u["_eq_cd"] = out


## 解出 [进度 0~1, 段号]; 不显示 ⇒ [-1.0, 0]
static func decode(u: Dictionary, ck: String) -> Array:
	var d = u.get("_eq_cd", {})
	if not (d is Dictionary) or not (d as Dictionary).has(ck):
		return [-1.0, 0]
	var raw: int = int(d[ck])
	if raw < 0:
		return [-1.0, 0]
	return [float(raw % PHASE_STRIDE) / float(FILL_Q), raw / PHASE_STRIDE]


## 把一条充能条(填充 ColorRect, 锚在底条里)刷成这一份的进度: 宽度按锚点比例、颜色按段; 不显示 ⇒ 整条藏起来。
## hide_off = false(头像下装备格): 不显示时只清空填充、底条留着(藏起来会让那一格高度跳)。
static func paint(bar_bg: Control, fill: ColorRect, u: Dictionary, ck: String, hide_off: bool = true) -> void:
	var vp: Array = decode(u, ck)
	var f: float = float(vp[0])
	bar_bg.visible = f >= 0.0 or not hide_off
	if f < 0.0:
		fill.anchor_right = 0.0
		return
	fill.anchor_right = clampf(f, 0.0, 1.0)
	fill.color = Color(str(BAR_COLORS[clampi(int(vp[1]), 0, BAR_COLORS.size() - 1)]))
