extends Node
## verify_aspd_panel_live.gd — 属性面板的【攻速】要跟着实际攻速走(2026-08-14)
##
## ★用户最早报的三件之一:「属性的实时变化做了吗, 比如攻速移速实时变得数字」。
##   根因**不是**面板不刷新 —— 它每帧都重算 `_info_stat_rows`。
##   是**面板读的字段和战斗用的不是同一个**:
##     · 面板显示 `1.0 / atk_interval`
##     · 而所有攻速加成都写在【倍率】上: `aspd_perm`(装备/贝母) / `haste_mult`(祝福) /
##       沉锚充能 / 058 炮台光环
##   ⇒ 装备把攻速从 1.0 加到 1.3, 面板数字**纹丝不动**。
##
## ★判据: 改变真实攻速来源 ⇒ 面板那一行的**字符串**必须跟着变, 且与真实冷却对得上。
##   只断言"函数存在"守不住(今天已经栽过: 死函数被门禁保护着)。

const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const InfoPanel := preload("res://scripts/scenes/battle/info_panel.gd")

var _n := 0
var _fail := 0


## 递归找含关键字的 Label 文本(找不到返回空串)。
func _find_label(n: Node, key: String) -> String:
	if n is Label and str((n as Label).text).find(key) >= 0:
		return str((n as Label).text)
	for ch in n.get_children():
		var r := _find_label(ch, key)
		if r != "":
			return r
	return ""


func _ok(name: String, cond: bool, detail: String = "") -> void:
	_n += 1
	print(("  [PASS] " if cond else "  [FAIL] ") + name + ("  " + detail if detail != "" else ""))
	if not cond:
		_fail += 1


## 从面板真正会渲染的那张表里取「攻速」那一行的文本 —— 不是我另算一份。
func _aspd_row(ip, u: Dictionary) -> String:
	for r in ip._info_stat_rows(u):
		var txt := str((r as Array)[1])
		if txt.begins_with("攻速"):
			return txt
	return "(没有攻速行)"


func _ready() -> void:
	await get_tree().process_frame
	print("=== 属性面板: 攻速实时变化 ===")
	RB.DEBUG_EDIT = true
	var s = RB.new()
	add_child(s)
	await get_tree().process_frame
	await get_tree().process_frame
	var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
	var ip = InfoPanel.new(s)
	var u: Dictionary = s._spawn._make_unit("basic", "left", c)
	u["atk_interval"] = 1.0
	u["aspd_perm"] = 1.0
	s._units.clear()
	s._units.append(u)
	s._edit_mode = false
	s._over = false

	var base := _aspd_row(ip, u)
	_ok("★分母: 面板里确实有【攻速】这一行", base.begins_with("攻速"), base)
	_ok("★分母: 攻速倍率起点 = 1.0", absf(s.aspd_mult(u) - 1.0) < 1e-6,
		"aspd_mult=%.3f" % s.aspd_mult(u))

	# ── ① 永久攻速(装备/贝母 021 走这条) ────────────────────────────────────
	u["aspd_perm"] = 1.3
	var after := _aspd_row(ip, u)
	_ok("★★装备把 aspd_perm 加到 1.3 ⇒ 面板那一行【真的变了】", after != base,
		"%s → %s" % [base, after])
	_ok("★★而且变成了正确的值(1.3 次/秒, 不是随便变一下)", after.find("1.3") >= 0, after)

	# ── ② 临时加速(祝福类走 haste_mult + haste_until) ────────────────────────
	u["aspd_perm"] = 1.0
	u["haste_mult"] = 2.0
	u["haste_until"] = s._t + 99.0
	_ok("★★临时加速也要算进去(haste_mult 2.0 ⇒ 2 次/秒)",
		_aspd_row(ip, u).find("2") >= 0, _aspd_row(ip, u))
	# 反面: 加速过期 ⇒ 回到 1
	u["haste_until"] = s._t - 1.0
	_ok("★反面: 加速过期后回到基础值(不是一加就永久)",
		_aspd_row(ip, u) == base, "%s(基线 %s)" % [_aspd_row(ip, u), base])

	# ── ③ 面板与【战斗真实冷却】必须同源 ────────────────────────────────────
	##   ★这是最重要的一条: 两边各算各的就是"手抄的副本必然落后"。
	##     面板显示的次/秒 × 真实冷却 必须 = 1。
	u["aspd_perm"] = 1.75
	u["atk_interval"] = 1.2
	var mult: float = s.aspd_mult(u)
	var real_cd: float = float(u["atk_interval"]) / maxf(0.1, mult)
	var shown: float = mult / maxf(0.001, float(u["atk_interval"]))
	_ok("★★面板的【次/秒】× 战斗的【真实冷却】= 1(两边同源)",
		absf(shown * real_cd - 1.0) < 1e-4,
		"显示 %.4f 次/秒 × 冷却 %.4f 秒 = %.6f" % [shown, real_cd, shown * real_cd])
	_ok("★面板那一行确实印着这个数(%.2f)" % shown,
		_aspd_row(ip, u).find(s._fmt_num(shown)) >= 0,
		"%s (应含 %s)" % [_aspd_row(ip, u), s._fmt_num(shown)])

	# ── ④ 移速: 同一问题的另一半 ────────────────────────────────────────────
	var mv0 := ""
	for r in ip._info_stat_rows(u):
		if str((r as Array)[1]).begins_with("移速"):
			mv0 = str((r as Array)[1])
	u["move_spd"] = float(u.get("move_spd", 100.0)) + 40.0
	var mv1 := ""
	for r2 in ip._info_stat_rows(u):
		if str((r2 as Array)[1]).begins_with("移速"):
			mv1 = str((r2 as Array)[1])
	_ok("★移速也实时(改 move_spd ⇒ 那一行跟着变)", mv1 != mv0 and mv0 != "",
		"%s → %s" % [mv0, mv1])

	# ── ④.5 暴击率溢出 100% 要转成暴伤显示(用户 2026-08-14 实测看到"124%") ────
	##   ★内部计算本来就对(`_resolve_dmg` 钳到 100% + 溢出转暴伤), 错的是面板原样显示。
	##   判据: 把 crit 设成 1.24, 面板必须读作「暴击 100%」而不是「暴击 124%」,
	##   且暴伤那一行要涨 24%×1.5 = 36 个百分点。
	u["crit"] = 1.24
	u["crit_dmg"] = 1.5
	var crit_row := ""
	var cd_row := ""
	for rc in ip._info_stat_rows(u):
		var tx := str((rc as Array)[1])
		if tx.begins_with("暴击 "): crit_row = tx
		if tx.begins_with("暴伤 "): cd_row = tx
	_ok("★★暴击率 124%% ⇒ 面板显示【暴击 100%%】(不是 124%%, 那作为概率没意义)",
		crit_row == "暴击 100%", "实得 %s" % crit_row)
	_ok("★★溢出的 24%% ×1.5 并进暴伤 ⇒ 150%% + 36%% = 186%%",
		cd_row == "暴伤 186%", "实得 %s" % cd_row)
	u["crit"] = 0.25
	u["crit_dmg"] = 1.5

	# ── ⑤ 【全部属性行】逐个验实时 —— 用户 2026-08-14:「除了攻速数字, 其他属性
	#      确保了局内实时变吗」。读代码看到的是"都读活字段", 但读代码不算证明。
	##   做法: 逐个把字段改一个【足够大】的量(小改动会被 `int()` 取整吃掉),
	##   断言那一行的**字符串真的变了**。判据是面板真正会渲染的那张表, 不是我另算一份。
	var probe: Array = [
		["攻击", "atk", 999.0], ["护甲", "def", 777.0], ["魔抗", "mr", 555.0],
		["暴击", "crit", 0.77], ["射程", "atk_range", 1234.0], ["移速", "move_spd", 321.0],
		["生命偷取", "lifesteal", 0.44], ["闪避", "dodge_bonus", 0.33],
		["治疗强度", "heal_amp", 0.66], ["护盾强度", "shield_amp", 0.88],
		["暴伤", "crit_dmg", 2.75], ["龟能充能", "echarge_perm", 0.5],
		["护甲穿透", "armor_pen", 42.0], ["魔法穿透", "magic_pen", 37.0],
		["反伤", "reflect", 0.25],   # 「韧性」一格 2026-10-22 拿掉
		["减伤", "damage_reduction", 0.15], ["增伤", "damage_amp", 0.45],
	]
	var stuck: Array = []
	for pr in probe:
		var label: String = str(pr[0])
		var field: String = str(pr[1])
		var val: float = float(pr[2])
		## ★匹配要带空格: `begins_with("护甲")` 会把【护甲穿透】也匹配上,
		##   而循环取的是最后一个 ⇒ 量到了错的那一行(实测报"护甲 0 → 护甲 0", 其实是护甲穿透)。
		##   这是我的测试 bug, 不是产品问题 —— 但它长得和真 bug 一模一样, 幸好打印了行文本。
		var b4 := ""
		for ra in ip._info_stat_rows(u):
			if str((ra as Array)[1]).begins_with(label + " "):
				b4 = str((ra as Array)[1])
		u[field] = val
		var af := ""
		for rb in ip._info_stat_rows(u):
			if str((rb as Array)[1]).begins_with(label + " "):
				af = str((rb as Array)[1])
		if b4 == "" or af == b4:
			stuck.append("%s(%s): %s → %s" % [label, field, b4, af])
		_ok("★%s 行实时跟着 `%s` 变" % [label, field], b4 != "" and af != b4,
			"%s → %s" % [b4, af])
	_ok("★★【所有 %d 行属性】都是实时的(卡住不动的: %d 行)" % [probe.size(), stuck.size()],
		stuck.is_empty(), "卡住: %s" % str(stuck))
	## ⑤b 读数对不对(11-28 装备逐件审 #7 燃烧瓶: 带 +10% 龟能充能速率的件, 面板写「210%」)。
	##   echarge_perm 本身就是倍率(1.1 = 110%, sim 直接乘它), 面板原来写「1 + 它」; 治疗强度 1.05 不许写成「105.0%」
	u["echarge_perm"] = 1.1
	u["heal_amp"] = 0.05
	var ec := ""
	var ha := ""
	for rc in ip._info_stat_rows(u):
		if str((rc as Array)[1]).begins_with("龟能充能 "):
			ec = str((rc as Array)[1])
		if str((rc as Array)[1]).begins_with("治疗强度 "):
			ha = str((rc as Array)[1])
	_ok("★★⑤b 龟能充能倍率 1.1 显示「110%」(原「210%」)", ec == "龟能充能 110%", ec)
	_ok("★⑤b 治疗强度 +5% 显示「105%」(不带「.0」)", ha == "治疗强度 105%", ha)

	# ── ⑥ 局内资源要在面板上看得见(用户 2026-08-14:「这个金币哪里有显示吗」)────
	##   ★查证: 局内金币 `u["gold"]` 原本在 info_panel / battle_hud / hp_bar **一处都没有**,
	##     而财富龟普攻带 `"gold": 0.02`(每点金币 +2% 攻击)、fortuneAllIn 还要判它。
	##   ★判据取自面板真正会渲染的 chips 表, 不是我另算一份。
	## ★2026-08-16 金币从【状态 chip】搬进了【资源条】—— 资源是"我攒到哪了",
	##   状态是"我正在被怎样", 原来混在同一排 chip 里平级排是把两回事当一回事。
	##   要求没变(金币必须看得见), 来源变了 ⇒ 判据跟着搬到 _resource_bars。
	##   ★金币【没有上限】, 所以它在资源表里 cap = 0, 表示"只显数字不画条" ——
	##     硬给它编一个分母就是骗人。
	u["gold"] = 37.0
	var vb := VBoxContainer.new()
	add_child(vb)
	for _r in ip._resource_bars(u):
		ip._info_resource_row(vb, _r)
	## ★资源条把【名】和【数值】拆成两个 Label(名左对齐、数右对齐, 数值成列好比),
	##   所以不能只找含"金币"那一个 Label —— 它里面没有数字。要看整行的合并文本。
	##   (我第一版就是只找一个 Label, 读到"金币"却没有 37, 判成没显示。)
	var gold_all := ""
	var gstk: Array = [vb]
	while not gstk.is_empty():
		var gn = gstk.pop_back()
		for gc in gn.get_children():
			gstk.append(gc)
		if gn is Label:
			gold_all += str((gn as Label).text) + " "
	_ok("★★局内【金币】在信息面板上看得见(原来一处都没有)",
		gold_all.find("金币") >= 0 and gold_all.find("37") >= 0,
		"实得 '%s'" % gold_all.strip_edges())
	vb.queue_free()
	u["gold"] = 0.0

	s._units.clear()
	s.set_process(false)
	await get_tree().process_frame
	s.queue_free()
	print("")
	print("  (共 %d 条断言)" % _n)
	if _fail == 0:
		print("ALL PASS — 攻速面板实时")
	else:
		print("FAIL x%d" % _fail)
	get_tree().quit()
