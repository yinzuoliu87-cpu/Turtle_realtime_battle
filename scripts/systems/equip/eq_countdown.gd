class_name EqCountdown
extends RefCounted
## 周期装备「下一次还有几秒」(2026-11-28 装备逐件审 5–9 件, 用户「信息面板那里…向玩家去展示, 比如说下个东西还有多少秒释放」)。
## 对局信息面板点开装备卡, 「本局」第一行写「N 秒后<动作>」(同 142 盾矛「N 秒后举盾」/ 146 圣枪「N 秒后引导」已有的写法)。
##
## ★只读、只供显示: 每帧把各件**已有的**计时器换算成剩余整秒, 写进单位字段 `_eq_cd[份号]`。
##   不改任何计时器 ⇒ 不改对局结果(对局指纹 ReplayRecorder.fingerprint 不含它; RULES_VER 不动)。
##   整数秒 ⇒ 一秒才变一次, 不把直播数据撑大(同 eq_spear_batch._live_put 的口径)。`_eq_cd` 在 StreamRecorder.UKEYS_INFO ⇒ 观战 / 回放一致。
## ★计时器各件存法不统一(历史原因: 主场景周期车 / 装备条目 / eq_state / 各批累加器), 这张表登记每件读哪个:
##   ["iv"]                 eq_state[份号].iv_t, 周期 = 主场景 _EQ_CUSTOM_IV / EquipSystem.EQ_IV_BATCH1(通用周期车 _tick_eq_intervals)
##   ["e", 键, 周期]        装备条目 e[键] 从 0 往上数(EquipTickSystem 那一族)
##   ["s", 键, 周期]        eq_state[份号][键] 往上数
##   ["acc", 字段, 前缀, 周期]  u[字段][前缀 + 份号] 往上数(各批 _acc)
##   ["fn", 名字]           特殊件, 见 _special
##   ["cnt", 字段, 前缀, 每几次]  按攻击次数触发的件: u[字段][前缀 + 份号] = 已攒几次 ⇒ 还差几次攻击(面板写「再攻击 N 次后…」, 不是秒)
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
}

## 「N 秒后」后面接的动作(取自各件文案「每 X 秒……」那一句的动词, 不另起风味词)。多段件写数组, 按段号取。
const VERB := {
	"p2eq_001": "甩出飞斩剑气", "p2eq_004": "射出剧毒獠牙", "p2eq_006": "召出一排剑", "p2eq_007": "挥出剑气墙",
	"p2eq_008": "发射珊瑚尖刺", "p2eq_012": "获得护盾", "p2eq_014": "汲取生命", "p2eq_016": "生成护盾",
	"p2eq_018": "回复生命", "p2eq_019": "回复生命", "p2eq_020": "获得 1 层锻炼", "p2eq_021": "连接友军",
	"p2eq_022": "抛出火瓶", "p2eq_025": "降下雷电", "p2eq_028": "抛出冰瓶", "p2eq_034": "派出小熊",
	"p2eq_035": "获得 1 枚深海币", "p2eq_041": ["进入涨潮", "退潮"], "p2eq_037": "切换阶段", "p2eq_040": "随机抽取状态", "p2eq_042": "为全队回复生命",
	"p2eq_048": "射出子弹", "p2eq_049": "连射弩箭", "p2eq_050": "打出子弹", "p2eq_051": "打出激光",
	"p2eq_052": "射出子弹", "p2eq_053": "打出弹珠", "p2eq_057": "锁定目标并蓄力", "p2eq_060": ["撑开伞", "收起伞"], "p2eq_067": "投掷药瓶",
	"p2eq_075": "降下箭雨", "p2eq_093": "强化普攻", "p2eq_095": "获得圣光护盾",
	"p2eq_098": "引爆爆竹", "p2eq_099": "投掷手雷", "p2eq_100": "放出烟雾", "p2eq_101": "丢出粘弹",
	"p2eq_104": "绑上定时炸弹", "p2eq_109": "射出柳叶飞刀", "p2eq_117": "射出魔法飞弹", "p2eq_110": "掷出苦无", "p2eq_121": "降下闪电",
	"p2eq_138": "射出鱼叉", "p2eq_139": "掷出标枪", "p2eq_144": "投出长矛",
}

## 文案写着「每 X 秒」却不进上表的, 逐件写原因(只许变短: 接上了就删)。
const LEDGER := {
	"p2eq_017": "节拍 0.25 秒(持续回血), 倒计时没有意义",
	"p2eq_024": "跟全局 2.5 秒装备节拍(EQ_TICK)叠层, 是持续成长不是一次释放",
	"p2eq_036": "跟全局节拍每秒回血, 持续效果不是一次释放",
	"p2eq_056": "跟全局 2.5 秒装备节拍, 且只在有靶子时出手",
	"p2eq_027": "「每 3 秒充能就绪」是攻击触发件的冷却, 待逐件审到时接",
	"p2eq_055": "计时挂在被钩住的敌人身上, 不是携带者的周期",
	"p2eq_068": "按 battle._t 排程(can_t0), 待逐件审到时接",
	"p2eq_076": "技能后 0.15 秒一支的连射, 不是周期件",
	"p2eq_078": "节拍 2 秒且满格后等敌人进射程, 待逐件审到时接",
	"p2eq_080": "计时在旋翼机召唤物身上(看召唤物面板)",
	"p2eq_086": "生成计时只在不满 6 门时走, 待逐件审到时接",
	"p2eq_087": "偷技能计时按星级且偷完即停, 待逐件审到时接",
	"p2eq_091": "节拍 0.25 秒(持续回血), 倒计时没有意义",
	"p2eq_092": "节拍 0.25 秒(毒雾), 倒计时没有意义",
	"p2eq_094": "阵亡后墓碑的计时, 携带者已不在场",
	"p2eq_126": "书页只在没满时补, 待逐件审到时接",
	"p2eq_129": "已有自己的「N 秒后换脸」",
	"p2eq_142": "已有自己的「N 秒后举盾」",
	"p2eq_146": "已有自己的「N 秒后引导」",
}


static func _iv_of(v, si: int) -> float:
	if v is Array:
		return float((v as Array)[clampi(si, 0, (v as Array).size() - 1)])
	return float(v)


## 这一份装备离下一次还有几秒 + 第几段(多段件: 060 收伞 / 撑伞, 041 涨潮前 / 涨潮中; 动作词按段取 VERB 数组)。
## x = 剩余秒数; HIDE = 这一刻不该显示(未开始 / 已停); ≤ 0 = 到点了还没放(被控 / 等目标进范围)⇒ 面板写「即将…」。
## y = 段号(单段件恒 0)。
const HIDE := -1.0e9
## _eq_cd 里一件只存一个整数: 段号 × PHASE_STRIDE + 整秒(-1 = 不显示)
const PHASE_STRIDE := 10000


static func left(battle, u: Dictionary, e: Dictionary, ck: String) -> Vector2:
	var iid := str(e.get("id", ""))
	var src = SRC.get(iid, null)
	if not (src is Array):
		return Vector2(HIDE, 0)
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
			return Vector2(iv - float(stt.get("iv_t", 0.0)), 0)
		"e":
			return Vector2(_iv_of(a[2], si) - float(e.get(str(a[1]), 0.0)), 0)
		"s":
			return Vector2(_iv_of(a[2], si) - float(stt.get(str(a[1]), 0.0)), 0)
		"acc", "cnt":
			var d = u.get(str(a[1]), {})
			var t: float = float((d as Dictionary).get(str(a[2]) + ck, 0.0)) if d is Dictionary else 0.0
			return Vector2(_iv_of(a[3], si) - t, 0)
		"fn":
			return _special(battle, u, e, ck, stt, si, str(a[1]))
	return Vector2(HIDE, 0)


static func _special(battle, u: Dictionary, e: Dictionary, _ck: String, stt: Dictionary, si: int, nm: String) -> Vector2:
	match nm:
		"fortress":
			## 硬化没叠满之前不汲取(计时预置满格等着) ⇒ 不显示倒计时, 叠满后才开始
			if int(stt.get("harden_stacks", 0)) < int(stt.get("harden_cap", EquipTickSystem.FORTRESS_CAP)):
				return Vector2(HIDE, 0)
			return Vector2(EquipTickSystem.FORTRESS_IV - float(e.get("fortress_t", 0.0)), 0)
		"gear":
			## 本场已经给满 GEAR_CAP 枚 ⇒ 不再给, 不显示
			var gkey := "%s|%s|%d" % [str(u.get("side", "")), str(u.get("id", "")), (u.get("equips", []) as Array).find(e)]
			if int(battle._equip_tick_sys._gear_made.get(gkey, 0)) >= int(EquipTickSystem.GEAR_CAP[si]):
				return Vector2(HIDE, 0)
			return Vector2(float(EquipTickSystem.GEAR_IV[si]) - float(stt.get("gear_t", 0.0)), 0)
		"holy":
			## 圣光护盾是全场一个钟(ShieldSynergySystem._t_holy), 所有携带者同一刻拿盾
			return Vector2(ShieldSynergySystem.HOLY_PERIOD - float(battle._shield_syn._t_holy), 0)
		"parasol":
			## 060 水母伞: 收着 PARASOL_IDLE 秒 → 撑开 PARASOL_OPEN 秒 → 收起…(计时 eq_state.pa_t, 每段从 0 数)
			if bool(stt.get("pa_open", false)):
				return Vector2(EqSpiritBatch.PARASOL_OPEN - float(stt.get("pa_t", 0.0)), 1)
			return Vector2(EqSpiritBatch.PARASOL_IDLE - float(stt.get("pa_t", 0.0)), 0)
		"tide":
			## 041 潮汐药水: 登场 TIDE_DELAY 秒后涨潮(到点时刻 tide_due, 登场时记) → 涨潮中(tide_end, 涨潮时记) → 退潮后不再显示。
			##   两个时刻只供显示(EquipStatsApply 记下, 结算走 _pending_shots, 不读它们)
			if bool(stt.get("tide_on", false)):
				return Vector2(float(stt.get("tide_end", 0.0)) - float(battle._t), 1)
			if stt.has("tide_due") and float(battle._t) < float(stt["tide_due"]) + 0.5:
				return Vector2(float(stt["tide_due"]) - float(battle._t), 0)
			return Vector2(HIDE, 0)
	return Vector2(HIDE, 0)


## 每帧(通用周期车之后)把剩余整秒写进 u._eq_cd[份号]; 只在变了的时候写。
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
		var lp: Vector2 = left(battle, u, e, ck)
		var v: int = -1 if lp.x <= HIDE * 0.5 else maxi(0, ceili(lp.x - 0.0001)) + int(lp.y) * PHASE_STRIDE
		if int(out.get(ck, -2)) != v:
			out[ck] = v
			changed = true
	es.ck_restore(ckp)
	if changed:
		u["_eq_cd"] = out


## 解出 [整秒, 段号]; 不显示 ⇒ [-1, 0]
static func decode(u: Dictionary, ck: String) -> Array:
	var d = u.get("_eq_cd", {})
	if not (d is Dictionary) or not (d as Dictionary).has(ck):
		return [-1, 0]
	var raw: int = int(d[ck])
	if raw < 0:
		return [-1, 0]
	return [raw % PHASE_STRIDE, raw / PHASE_STRIDE]


## 面板一行: 「3 秒后获得护盾」; 到点了还没放(被控 / 等目标)⇒「即将获得护盾」; 不显示 ⇒ ""。
static func line(u: Dictionary, ck: String) -> String:
	var vp: Array = decode(u, ck)
	var v: int = int(vp[0])
	if v < 0:
		return ""
	var vb = VERB.get(EquipCk.base_id(ck), "触发")
	if vb is Array:
		vb = (vb as Array)[clampi(int(vp[1]), 0, (vb as Array).size() - 1)]
	var verb: String = Lang.t(str(vb))
	if str((SRC.get(EquipCk.base_id(ck), [""]) as Array)[0]) == "cnt":
		## 按攻击次数: 还差 1 次 =「下次攻击…」(11-28 逐件审 #30 学徒笔记)
		return Lang.t("下次攻击%s") % verb if v <= 1 else Lang.t("再攻击 %d 次后%s") % [v, verb]
	return Lang.t("即将%s") % verb if v == 0 else Lang.t("%d 秒后%s") % [v, verb]
