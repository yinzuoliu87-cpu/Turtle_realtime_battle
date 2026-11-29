extends Node
## verify_cake_box_panel.gd —— 072 蛋糕盒: 携带者化为礼盒期间, 头像与技能格换成礼盒的(11-29)
## 用户 11-29「他整个人不是被幻化成这个蛋糕礼盒吗？那他这个头像…和这个技能面板都应该是礼盒的那个技能啊？」
## 判据:
##   ① 礼盒形态: 头像 = 礼盒贴图; 技能格三格 = 被动(甜蜜诱惑 · 蛋糕法阵) / 攻击(礼盒撞击) / 技能「无」
##   ② 出盒后: 头像与技能格回到本体(不再是礼盒)
##   ③ 录流字段带 _cake_box(看直播的播放端也能换)

const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const REC := preload("res://scripts/systems/stream/stream_recorder.gd")

var _n := 0
var _fail := 0


func _ok(name: String, cond: bool, detail: String = "") -> void:
	_n += 1
	if not cond:
		_fail += 1
	print("  [%s] %s%s" % ["PASS" if cond else "FAIL", name, ("" if cond or detail == "" else "  " + detail)])


func _ready() -> void:
	print("=== verify_cake_box_panel ===")
	await get_tree().process_frame
	RB.DEBUG_EDIT = true
	var s = RB.new()
	add_child(s)
	await get_tree().process_frame
	await get_tree().process_frame
	var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
	var u: Dictionary = s._spawn._make_unit("basic", "left", c, {})
	s._units.clear()
	s._units.append(u)
	u["_cake_box"] = true
	u["_cake_si"] = 0
	u["eq_state"] = {"p2eq_072": {"box_en": 0.0}}
	var tex: Texture2D = s._hud.unit_portrait(u)
	_ok("① 礼盒形态头像 = 礼盒贴图", tex != null and str(tex.resource_path) == EqFoodBatch.BOX_FORM_TEX, str(tex.resource_path) if tex != null else "null")
	var es: Array = s._info_sys._skill_bar_entries(u)
	var names: Array = []
	for e in es:
		names.append(str(e.get("name", "")))
	_ok("① 技能格 = 嘲讽 / 礼盒攻击 / 蛋糕法阵(80 龟能)", es.size() == 3 and names[0].contains("嘲讽") and names[1].contains("礼盒攻击") and names[2] == "蛋糕法阵" and int(es[2].get("cost", 0)) == 80, str(names))
	_ok("① 说明里没有没展开的占位符", not str(es[0].get("desc", "")).contains("{") and not str(es[1].get("desc", "")).contains("{"), str(es[1].get("desc", "")).substr(0, 60))
	u["_cake_box"] = false
	var tex2: Texture2D = s._hud.unit_portrait(u)
	var es2: Array = s._info_sys._skill_bar_entries(u)
	_ok("② 出盒后头像不再是礼盒", tex2 == null or str(tex2.resource_path) != EqFoodBatch.BOX_FORM_TEX)
	_ok("② 出盒后技能格回到本体", es2.size() > 0 and not str(es2[1].get("name", "")).contains("礼盒"), str(es2.size()))
	var src: String = (REC as Script).source_code
	_ok("③ 录流字段里有 _cake_box", src.contains("\"_cake_box\""))
	print("")
	print("  (共 %d 条断言)" % _n)
	print("ALL PASS — 礼盒形态头像 / 技能格" if _fail == 0 else "FAIL x%d" % _fail)
	get_tree().quit(0 if _fail == 0 else 1)
