extends Node
## verify_eq_live_formula.gd — 对局装备小卡「上面写结果、下一行写公式」(用户 11-28「对局内部不是上面写多少层，然后下面写公式等于…吗」)。
## 由来: 原换算只认「（…% 攻击力）X伤害」⇒ 156 件里 40 件对局小卡还原样留着公式(探针 tests/probes/_probe_eq_live)。
## 判据走产品同一个入口 SkillText.equip_live_bb(★1, 一只固定属性的假携带者), 每种句式各一件, 量正文里的结果数 + 拆解行:
##   ① 「×暴击率」项   ② 「相当于 X% 攻击力的流血层数」 ③ 不带括号「X% 攻击力物理伤害」 ④ 「回复携带者 X% 最大生命值」
##   ⑤ 括号后接「层灼烧」 ⑥ 「护甲与魔抗之和」 ⑦ 原换算认得的那种拆解行逐字不变
##   ⑧ 别人的属性(目标最大生命值)整段不算 ⑨ 「获得 X% 攻击速度」不是公式, 不碰
var _n := 0
var _fail := 0
const V := {"ATK": 58.0, "DEF": 13.0, "MR": 13.0, "HP": 8000.0, "CRIT": 0.1}


func _ok(name: String, cond: bool, detail: String = "") -> void:
	_n += 1
	if cond:
		print("  [PASS] ", name)
	else:
		_fail += 1
		print("  [FAIL] ", name, "  ", detail)


static func _plain(s: String) -> String:
	return RegEx.create_from_string("\\[[^\\]]*\\]").sub(s, "", true)


func _live(eid: String) -> Dictionary:
	var e: Dictionary = DataRegistry.phase2_equipment_by_id.get(eid, {})
	var r: Dictionary = SkillText.equip_live_bb(e, 1, V, 14)
	var rows: PackedStringArray = []
	for x in (r["rows"] as Array):
		rows.append(_plain(str(x[0])))
	return {"body": _plain(str(r["body"])), "rows": rows}


## ⑩ 全量: 156 件逐件过对局小卡, 正文里还留着「N% 自身属性(攻击力 / 最大生命值 / 护甲 / 魔抗)」= 没按结果写。
##   ★为什么要全量(用户 11-28「我们不是有统一的规矩吗？为什么你没发现呢？」): 10-15 立规矩时换算只照当时的句式写了一种,
##   守它的门禁只查龟技能 ⇒ 之后几批装备换了说法, 40 件悄悄漏掉, 没有任何东西报红。
##   LEFT_LEDGER = 11-28 当时还没改的件(装备逐件审到哪件改哪件), **只许减不许增**: 名单外的件漏一处就红; 名单里的件改好了也红(提醒删名单)。
##   公式里混着别人的属性(017 / 028 / 062 / 063 的目标最大生命值)按 ⑧ 部分换算, 不进名单。
const LEFT_LEDGER := ["p2eq_031", "p2eq_092", "p2eq_112",
	"p2eq_136", "p2eq_145"]   # 11-29 126 门槛「不低于携带者 6% 最大生命值」换算后划掉;   # 11-29 自审: 134 / 146 / 154 改成「（N% 最大生命值）生命值 / 护盾」句式后划掉


func _full_sweep() -> void:
	var re := RegEx.create_from_string("\\d+(?:\\.\\d+)?\\s*%\\s*(?:\\[img[^\\]]*\\]res://assets/sprites/stats/(?:atk|hp|def|mr)-icon\\.png\\[/img\\]|(?:\\[[^\\]]*\\])*(?:攻击力|最大生命值|护甲|魔抗))")
	var n := 0
	var leak: Array = []
	var cleaned: Array = []
	for e in DataRegistry.phase2_equipment:
		n += 1
		var eid := str(e["id"])
		var body: String = str(SkillText.equip_live_bb(e, 1, V, 14)["body"])
		var left: bool = re.search(body) != null
		if left and not LEFT_LEDGER.has(eid):
			leak.append("%s %s" % [eid, str(e["name"])])
		elif not left and LEFT_LEDGER.has(eid):
			cleaned.append(eid)
	_ok("★⑩ 分母: 逐件过了 %d 件对局小卡" % n, n == DataRegistry.phase2_equipment.size() and n >= 150)
	_ok("★★⑩ 名单外没有一件还留着「N% 自身属性」公式(对局要按结果写)", leak.is_empty(), str(leak))
	_ok("⑩ 名单里改好了的件要从 LEFT_LEDGER 删掉(只许减)", cleaned.is_empty(), "已改好: %s" % str(cleaned))


func _ready() -> void:
	print("=== 对局装备小卡按结果写 ===")
	## ⓪ 新开进程第一张卡就是 068(11-29: _live_cap 比共用正则初始化先跑 ⇒ 对局里第一次开卡 _live_eval 拿到 null 报错, 门禁因为前面别的件先初始化过而没抓到)
	var r0 := _live("p2eq_068")
	_ok("⓪ 第一张卡就换算 068「上限为 N」(不依赖前面先跑过别的件)", " | ".join(r0["rows"]).contains("上限: ") and not r0["body"].contains("% 最大生命值"), r0["body"])
	var r0b := _live("p2eq_087")
	_ok("⓪ 087「吸收 N 伤害」「N 水」都换算", " | ".join(r0b["rows"]).contains("吸收: ") and " | ".join(r0b["rows"]).contains("水: "), " | ".join(r0b["rows"]))
	_ok("★分母: 装备数据已载入", DataRegistry.phase2_equipment.size() >= 150, str(DataRegistry.phase2_equipment.size()))
	## ① 001 木制长剑 60% 攻击力 + 40×暴击率 = 34.8 + 4 = 39
	var a := _live("p2eq_001")
	_ok("① 001 正文写结果「造成 39 物理伤害」", a["body"].contains("造成 39 物理伤害"), a["body"])
	_ok("① 001 拆解行「物理伤害: 39 = 60% … + 40 × …」", " | ".join(a["rows"]).contains("物理伤害: 39 = 60%") and " | ".join(a["rows"]).contains("+ 40 ×"), " | ".join(a["rows"]))
	## ② 002 辣椒 7.5% × 58 = 4.35 → 4 层
	var b := _live("p2eq_002")
	_ok("② 002 正文「施加 4 层流血」, 不再写「7.5%」", b["body"].contains("施加 4 层流血") and not b["body"].contains("7.5%"), b["body"])
	_ok("② 002 拆解行「流血层数: 4 = 7.5%」", " | ".join(b["rows"]).contains("流血层数: 4 = 7.5%"), " | ".join(b["rows"]))
	## ③ 051 激光手枪「150% 攻击力物理伤害」(没有「的」) = 87
	var c := _live("p2eq_051")
	_ok("③ 051 正文「受到 87 物理伤害」", c["body"].contains("受到 87 物理伤害"), c["body"])
	## ④ 069 草莓蛋糕「每秒回复携带者 0.6% 最大生命值」= 48
	var d := _live("p2eq_069")
	_ok("④ 069 正文「每秒回复 48 生命值」(「回复」紧贴前文)", d["body"].contains("每秒回复 48 生命值"), d["body"])
	## ⑤ 022 燃烧瓶「（20 + 10% 攻击力）层灼烧」= 25.8 → 26
	var e := _live("p2eq_022")
	_ok("⑤ 022 正文「施加 26 层灼烧」", e["body"].contains("施加 26 层灼烧"), e["body"])
	## ⑥ 014 深海堡垒甲「相当于 80% 护甲与魔抗之和的魔法伤害」= 0.8 × 26 = 20.8 → 21
	var f := _live("p2eq_014")
	_ok("⑥ 014 正文「受到 21 魔法伤害」", f["body"].contains("受到 21 魔法伤害"), f["body"])
	## ⑦ 原换算那种(括号 + 伤害, 只有攻击力项): 007 锈蚀阔剑「（20 + 50% 攻击力）物理伤害」= 49, 拆解行格式不变
	var g := _live("p2eq_007")
	_ok("⑦ 007 正文「49 物理伤害」+ 拆解行「物理伤害: 49 = 20 + 50%」", g["body"].contains("49 物理伤害") and " | ".join(g["rows"]).contains("物理伤害: 49 = 20 + 50%"), g["body"] + " || " + " | ".join(g["rows"]))
	## ⑧ 公式里混着别人的属性(目标最大生命值): 自己那部分先算掉, 别人那项照写在后面(LoL「66 + 3% 目标最大生命值」)
	##   017 不沉之锚「（40% 护甲与魔抗之和 + 6% 目标最大生命值）物理伤害」= 10 + 6% 目标最大生命值
	##   028 冰冻药剂「（20 + 80% 攻击力 + 3% 目标最大生命值）魔法伤害」= 66 + 3% 目标最大生命值
	var h := _live("p2eq_017")
	_ok("⑧ 017 正文「10 + 6% 目标最大生命值的物理伤害」", h["body"].contains("10 + 6% 目标最大生命值的物理伤害"), h["body"])
	var h2 := _live("p2eq_028")
	_ok("⑧ 028 正文「66 + 3% 目标最大生命值的魔法伤害」+ 拆解行带全公式", h2["body"].contains("66 + 3% 目标最大生命值的魔法伤害")
		and " | ".join(h2["rows"]).contains("= 20 + 80%"), h2["body"] + " || " + " | ".join(h2["rows"]))
	## ⑨ 「获得 X% 攻击速度」是结果本身 ⇒ 不碰(021 蚌壳)
	var i := _live("p2eq_021")
	_ok("⑨ 021 攻击速度百分比原样保留, 没有拆解行", i["body"].contains("10%") and (i["rows"] as PackedStringArray).is_empty(), i["body"])
	## ⑪ 118 羊皮咒卷「相当于这次消耗龟能 1.6 倍的护盾」: 有当前招的龟能花费(80) ⇒ 写「128 护盾」+ 拆解行; 没有主动技 ⇒ 照留公式(11-28 用户「公式可以补上…要补上的」)
	var e118: Dictionary = DataRegistry.phase2_equipment_by_id.get("p2eq_118", {})
	var v80: Dictionary = V.duplicate()
	v80["EN_COST"] = 80.0
	var r118: Dictionary = SkillText.equip_live_bb(e118, 1, v80, 14)
	var b118: String = _plain(str(r118["body"]))
	var rw118: PackedStringArray = []
	for x in (r118["rows"] as Array):
		rw118.append(_plain(str(x[0])))
	_ok("★⑪ 118 对局小卡写结果「获得 128 护盾」(1.6 × 80)", b118.contains("获得 128 护盾") and not b118.contains("倍的护盾"), b118)
	_ok("★⑪ 118 拆解行「护盾: 1.6×龟能消耗(80) = 128」", " | ".join(rw118).contains("护盾: 1.6×龟能消耗(80) = 128"), " | ".join(rw118))
	var r118n: Dictionary = SkillText.equip_live_bb(e118, 1, V, 14)
	_ok("⑪ 118 携带者没有主动技(无龟能消耗) ⇒ 照留公式", _plain(str(r118n["body"])).contains("倍的护盾"), _plain(str(r118n["body"])))
	## ⑫ 049 手弩「80~130% 攻击力的物理伤害」: 整段换成区间结果(ATK 58 ⇒ 46~75), 原来只换后半写成「80~ 75 物理伤害」(11-28)
	var r49: Dictionary = _live("p2eq_049")
	_ok("★⑫ 049 对局小卡写区间结果「46~75 物理伤害」", r49["body"].contains("46~75 物理伤害") and not r49["body"].contains("~ "), r49["body"])
	_ok("★⑫ 049 拆解行「物理伤害: 46~75 = 80~130%」", " | ".join(r49["rows"]).contains("物理伤害: 46~75 = 80~130%"), " | ".join(r49["rows"]))
	## ⑬ 「持续（X × 龟能消耗）秒」(11-29 用户「这消耗的龟能不用公式吗？」: 五件魔法书 / 指环原写「持续时间等于这次技能消耗的龟能 × X 秒」)
	##   有当前招的龟能花费(100) ⇒ 对局小卡写「持续 6 秒」+ 拆解行; 没有主动技 ⇒ 照留公式
	var e126: Dictionary = DataRegistry.phase2_equipment_by_id.get("p2eq_126", {})
	_ok("⑬ 126 图鉴文案是公式写法「持续（0.06 × 龟能消耗）秒」", str(e126.get("effectDesc1", "")).contains("持续（{C:EqMagicBatch.TOME_SEC_PER_EN} × 龟能消耗）秒"), str(e126.get("effectDesc1", "")))
	var v100: Dictionary = V.duplicate()
	v100["EN_COST"] = 100.0
	var r126: Dictionary = SkillText.equip_live_bb(e126, 1, v100, 14)
	var b126: String = _plain(str(r126["body"]))
	var rw126: Array = []
	for x in (r126["rows"] as Array):
		rw126.append(_plain(str(x[0])))
	var sec126: float = snappedf(100.0 * EqMagicBatch.TOME_SEC_PER_EN, 0.1)
	var s126: String = str(int(sec126)) if absf(sec126 - roundf(sec126)) < 0.001 else str(sec126)
	_ok("★⑬ 126 对局小卡写结果「持续 %s 秒」" % s126, b126.contains("持续 %s 秒" % s126) and not b126.contains("龟能消耗）"), b126)
	_ok("★⑬ 126 拆解行「持续时间: 龟能消耗(100)×…」", " | ".join(rw126).contains("持续时间: 龟能消耗(100)×"), " | ".join(rw126))
	var e123: Dictionary = DataRegistry.phase2_equipment_by_id.get("p2eq_123", {})
	var b123: String = _plain(str(SkillText.equip_live_bb(e123, 1, v100, 14)["body"]))
	_ok("★⑬ 123 骷髅「存在 N 秒」也换算", b123.contains("存在 ") and not b123.contains("龟能消耗）"), b123)
	_ok("⑬ 126 没有主动技 ⇒ 照留公式", _plain(str(SkillText.equip_live_bb(e126, 1, V, 14)["body"])).contains("龟能消耗）秒"), "")
	_full_sweep()
	print("")
	print("  (共 %d 条断言)" % _n)
	if _fail == 0:
		print("ALL PASS — 对局装备小卡按结果写")
	else:
		print("FAIL x%d" % _fail)
	get_tree().quit()
