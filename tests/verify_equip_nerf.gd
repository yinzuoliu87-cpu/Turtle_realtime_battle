extends Node

## verify_equip_nerf.gd — 龙蛋 / 暴君之牙 削弱 (用户 2026-07-23)
## 龙蛋: 灼烧层数 0.67×ATK → 固定 30/45/70
## 暴君之牙: 毒牙 2/3/7×ATK → 1/1.8/4×ATK; 斩杀线 5/7/10%+10/15/40%×暴击 → 4/6/12%×(1+暴击)
## ★源码级: 断言实时脚本里是新值、旧值已消失。数值改错 → 红。

var _fail := 0
func _ok(n: String, c: bool, d: String = "") -> void:
	if c: print("  [PASS] ", n, ("  " + d) if d != "" else "")
	else: _fail += 1; print("  [FAIL] ", n, "  ", d)

func _ready() -> void:
	var src := FileAccess.get_file_as_string("res://scripts/scenes/RealtimeBattle3DScene.gd")
	# 2026-07-25: 主文件拆分后, 效果代码可能搬到 scripts/systems/(如龙蛋灼烧→dragon_system.gd)。
	#   把 systems/ 一并读进来对账, 否则拆一个效果出去就误报。
	#   2026-07-25b: systems/ 下再分 skills/ 与 equip/ 子目录(角色技能↔装备分开管理)→ 递归一层。
	for _dir in ["res://scripts/systems", "res://scripts/systems/skills", "res://scripts/systems/equip"]:
		var _sysd := DirAccess.open(_dir)
		if _sysd:
			for _f in _sysd.get_files():
				if _f.ends_with(".gd"):
					src += "\n" + FileAccess.get_file_as_string(_dir + "/" + _f)
	_ok("源码读到(分母)", src.length() > 100000, "%d 字符" % src.length())

	# ── 龙蛋 削弱二(用户 2026-07-29): 属性 / 伤害 / 治疗 / 灼烧 四处一起削 ──
	#    ★这里写的是【用户口述的需求值】, 不是从代码常量读回来的 —— 拿代码跟自己比等于没查
	#    (verify_trainer_magicstone 曾经就是恒真式, 把常量改坏照样 ALL PASS)。
	_ok("★龙蛋灼烧 = [10, 18, 28](11-28 逐件审)", src.contains('_apply_dot_stacks(o, "burn", [10, 18, 28][si], u)'))
	_ok("★龙蛋灼烧旧值 30/45/70 已消失", not src.contains('"burn", [30, 45, 70][si]'))
	_ok("★龙蛋魔法伤害 = DRAGON_FLAT + DRAGON_ATK×ATK(11-28 逐件审 30/55/85 + 40/55/70%)", src.contains('u["atk"] * float(DRAGON_ATK[si]) + float(DRAGON_FLAT[si])') and src.contains("const DRAGON_FLAT := [30.0, 55.0, 85.0]") and src.contains("const DRAGON_ATK := [0.40, 0.55, 0.70]"))
	_ok("★龙蛋治疗 与伤害同口径", src.contains('_heal(o, u["atk"] * float(DRAGON_ATK[si]) + float(DRAGON_FLAT[si]))'))
	_ok("★龙蛋旧的 0.7/1.0/2.0×ATK 系数已消失", not src.contains("[0.7, 1.0, 2.0][si]"))
	_ok("★龙蛋旧的 1500 伤害 / 1000 治疗已消失",
		not src.contains("[50, 120, 1500][si]") and not src.contains("[70, 150, 1000][si]"))
	# 属性表(EquipStats 是装备属性的真事实源, 见 CLAUDE.md §1)
	var st := FileAccess.get_file_as_string("res://scripts/gamedata/equip_stats.gd")
	_ok("★龙蛋属性 = 攻20/45/70 · 魔穿8/15/27", st.contains(
		'"p2eq_024": [{"atk": 20, "magicPen": 8, "_maxEnergy": 20}, {"atk": 45, "magicPen": 15, "_maxEnergy": 20}, {"atk": 70, "magicPen": 27, "_maxEnergy": 20}]'))
	_ok("★龙蛋旧属性 300 攻已消失", not st.contains('"atk": 300, "magicPen": 50'))

	# ── 暴君之牙 毒牙 1/1.8/4 ──
	_ok("★暴君毒牙 = 80/150/250 + 1/1.5/2.5×ATK(11-29)", src.contains('const FANG_FLAT := [80.0, 150.0, 250.0]') and src.contains('const FANG_ATK := [1.0, 1.5, 2.5]') and src.contains('float(FANG_FLAT[si]) + float(FANG_ATK[si]) * float(u.get("atk", 0.0))'))
	_ok("★暴君毒牙旧值 2/3/7 已消失", not src.contains("[2.0, 3.0, 7.0][si] * float(u.get"))

	# ── 暴君之牙 斩杀线 4/6/12% × (1+暴击) ──
	_ok("★暴君斩杀线 = [0.04, 0.06, 0.12]×(1+暴击)", src.contains('[0.04, 0.06, 0.12][si] * (1.0 + float(src["crit"]))'))
	_ok("★暴君斩杀线旧值已消失", not src.contains('[0.05, 0.07, 0.10][si] + [0.10, 0.15, 0.40][si] * src["crit"]'))

	# ── tooltip 同步(effectDesc1 里出现新数字) ──
	var eq := FileAccess.get_file_as_string("res://data/phase2-equipment.json")
	_ok("★龙蛋文案含 10/18/28 层灼烧", _has_txt(eq, "10/18/28层灼烧"))
	## 11-28 起公式里的加号两边带空格(全装备统一)
	_ok("★龙蛋文案含 30/55/85 + 40/55/70% 攻击力", eq.contains("（30/55/85 + 40/55/70% 攻击力）魔法伤害"))
	_ok("★龙蛋 baseStats1 镜像已同步", eq.contains("+攻20/45/70·魔穿8/15/27·+20初始龟能"))   # 10-16: 这 20 是开局龟能, 不是上限
	_ok("★暴君文案含（80/150/250 + 100/150/250% 攻击力）", eq.contains("（80/150/250 + 100/150/250% 攻击力）魔法伤害"))   # 2026-10-08 技能/装备文案按 LoL 体例整体改写(copy_lol_style_lint)后, 句式变了、数值与归属没变
	## ★2026-10-01 改: 原来钉的是「4/6/12%最大生命值×（1+暴击率）」。那句话**没说是谁的生命值**,
	##   而代码是 `tgt["hp"] < tgt["maxHp"] * line`(equip_system.gd:1560) —— 读起来像自己的血量, 是反的。
	##   文案已改成「目标最大生命值 4/6/12%×（1+暴击率）」, 这条跟着钉**新**契约, 而且比原来严:
	##   连「目标」两个字一起钉住(去掉它 ⇒ 这条红, 而不是只有 copy_style_audit 红)。
	_ok("★暴君文案含 4/6/12% 斩杀线, 且写明是【目标】的生命值",
		eq.contains("目标最大生命值的 4/6/12%×（1+暴击率）"))   # 2026-10-08 技能/装备文案按 LoL 体例整体改写(copy_lol_style_lint)后, 句式变了、数值与归属没变; 「目标」仍钉着

	print("ALL PASS — 装备削弱(龙蛋/暴君之牙)" if _fail == 0 else "FAILED: %d" % _fail)
	get_tree().quit(0 if _fail == 0 else 1)


## 文案子串比对: 先把**空格全去掉**再比。
## ★2026-08-19 排版统一(数字与汉字之间补空格)一次打断了三条这样的断言。
##   它们真正要守的是"这个数值有没有出现在文案里", **不是"空格打在哪"** ——
##   拿排版当判据, 每次改一次文案排版就要改一遍测试, 而且红了还看不出是真是假。
func _has_txt(hay: String, needle: String) -> bool:
	return hay.replace(" ", "").replace("　", "").contains(needle.replace(" ", ""))
