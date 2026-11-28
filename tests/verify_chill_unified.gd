extends Node
## verify_chill_unified.gd — 冰寒全游戏统一一套(移动速度 −20% · 攻击速度 −25%)
##
## 由来(用户 2026-11-28 逐件审 120 霜语魔典):「把整个冰寒效果…减攻速的比例加强到减百分之二十五」
##   「龟技能里面涉及到冰寒的，改成统一一套」。
## 冰寒的来源各自在本类里存两个数(审计器只认本类常量, 文案 {C:} 也引用本类), 这里焊住它们**全部相等**,
## 任何一处单改就红 —— 不然下一次「只改了寒冰龟」就又回到七个来源七套数。
## 持续时间不在统一范围内(各来源自己定)。寒冰龟寒域的「龟能充能 −30%」是冰寒之外的另一项, 不在此列。

const MOVE := 0.20
const ASPD := 0.25

var _n := 0
var _fail := 0


func _ok(t: String, c: bool, ex: String = "") -> void:
	_n += 1
	if not c:
		_fail += 1
	print("  [%s] %s  %s" % ["PASS" if c else "FAIL", t, ex])


func _ready() -> void:
	print("=== 冰寒统一一套 ===")
	## [来源, 移速降低, 攻速降低]
	var rows := [
		["028 冰冻药剂", IceSystem.VIAL_MOVE_DOWN, IceSystem.VIAL_ASPD_DOWN],
		["120 霜语魔典", EqMagicBatch.FROST_MOVE_DOWN, EqMagicBatch.FROST_ASPD_DOWN],
		["寒冰龟·寒域", IceSystem.AURA_CHILL_MOVE, IceSystem.AURA_CHILL_ASPD],
		["竹叶龟·竹击", BambooSystem.SMACK_CHILL_DOWN, BambooSystem.SMACK_CHILL_ASPD],
		["水晶龟·水晶刺", CrystalSystem.SPIKE_SLOW_PCT, CrystalSystem.SPIKE_CHILL_ASPD],
		["彩虹龟·青色棱镜", RainbowSystem.PRISM_CHILL_MOVE, RainbowSystem.PRISM_CHILL_DOWN],
		["龟壳·暗影火道", ShellSystem.BURN_SLOW_PCT, ShellSystem.BURN_CHILL_ASPD],
	]
	_ok("★分母: 冰寒来源 %d 个" % rows.size(), rows.size() == 7)
	for r in rows:
		_ok("%s 移速 −%.0f%% / 攻速 −%.0f%%" % [r[0], float(r[1]) * 100.0, float(r[2]) * 100.0],
			absf(float(r[1]) - MOVE) < 0.0001 and absf(float(r[2]) - ASPD) < 0.0001)
	## 倍率常量跟着语义值推导(代码真正喂给 apply_chill 的是这些)
	var mults := [
		["寒冰龟·寒域", IceSystem.AURA_CHILL_MOVE_MULT, IceSystem.AURA_CHILL_ASPD_MULT],
		["竹叶龟·竹击", BambooSystem.SMACK_CHILL_MULT, BambooSystem.SMACK_CHILL_ASPD_MULT],
		["水晶龟·水晶刺", CrystalSystem.SPIKE_SLOW_MULT, CrystalSystem.SPIKE_CHILL_ASPD_MULT],
		["彩虹龟·青色棱镜", RainbowSystem.PRISM_CHILL_MOVE_MULT, RainbowSystem.PRISM_CHILL_ASPD],
		["龟壳·暗影火道", ShellSystem.BURN_SLOW_MULT, ShellSystem.BURN_CHILL_ASPD_MULT],
	]
	for r in mults:
		_ok("%s 倍率 ×%.2f / ×%.2f" % [r[0], float(r[1]), float(r[2])],
			absf(float(r[1]) - (1.0 - MOVE)) < 0.0001 and absf(float(r[2]) - (1.0 - ASPD)) < 0.0001)
	## 反向: 判据本身会红(故意喂一个旧值)
	_ok("反向: 旧值 0.30 会被判成不一致", absf(0.30 - ASPD) >= 0.0001)

	print("%d passed, %d failed" % [_n - _fail, _fail])
	print("ALL PASS — 冰寒统一一套" if _fail == 0 else "FAIL")
	get_tree().quit(0 if _fail == 0 else 1)
