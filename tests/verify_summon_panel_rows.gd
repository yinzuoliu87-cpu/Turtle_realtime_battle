extends Node
## verify_summon_panel_rows.gd — 对局里点召唤物: 面板三格「被动 / 攻击 / 技能」(用户 11-28「点击场上的召唤物，右边会显示它的信息面板…
##   有没有按规则来展示？被动、普通攻击和技能这三个东西」)。
## 由来: 面板技能栏只认 龟 / 小将 / 斧头, 其余 20 多种召唤物一栏都不出(装备逐件审 #9 骨哨实拍)。现读图鉴召唤物页那一份(summon_panel_entries)。
## 判据走产品入口: 真战斗场 + 真 _spawn_summon 生出每一种召唤物 → InfoPanel._skill_bar_entries(同面板建格用的那一个)。
##   ① 每种都恰好 3 格, 角色依次 被动 / 攻击 / 技能(面板一排只放得下 3 格)
##   ② 说明里不剩图鉴的「未知」(对局里主人在场, 要写真数) ③ 不剩没展开的 {…} 占位符
##   ④ 骨哨骷髅: 被动格合了两条(不朽之骨、尸爆), 技能格「无」压暗
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
var _n := 0
var _fail := 0


func _ok(name: String, cond: bool, detail: String = "") -> void:
	_n += 1
	if cond:
		print("  [PASS] ", name)
	else:
		_fail += 1
		print("  [FAIL] ", name, "  ", detail)


func _ready() -> void:
	await get_tree().process_frame
	RB.DEBUG_EDIT = true
	var s = RB.new()
	add_child(s)
	await get_tree().process_frame
	await get_tree().process_frame
	var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
	var owner: Dictionary = s._spawn._make_unit("basic", "left", c, {})
	owner["equips"] = [{"id": "p2eq_032", "star": 1}]
	s._units.clear()
	s._units.append(owner)
	var sc = load("res://scripts/gamedata/summon_codex.gd")
	var kinds: Array = []
	for id in sc.all_ids():
		for k in (sc.info(id, 0).get("kinds", []) as Array):
			if not kinds.has(k):
				kinds.append(k)
	_ok("★分母: 图鉴登记了 ≥ 20 种战斗召唤物", kinds.size() >= 20, str(kinds.size()))
	var bad3: Array = []
	var badu: Array = []
	var badb: Array = []
	var tried := 0
	for k in kinds:
		var sm = s._spawn._spawn_summon(owner, str(k), 100.0, 20.0, {"label": str(k)})
		if not (sm is Dictionary):
			continue
		tried += 1
		var es: Array = s._info_sys._skill_bar_entries(sm)
		var roles: PackedStringArray = []
		for e in es:
			var nm := str(e.get("name", ""))
			roles.append(str(e.get("role", "被动" if nm.begins_with("被动 · ") else ("攻击" if nm.contains("(普攻)") else "技能"))))
			var dsc := str(e.get("desc", ""))
			if dsc.contains("未知"):
				badu.append("%s: %s" % [k, dsc.substr(0, 40)])
			if dsc.contains("{"):
				badb.append("%s: %s" % [k, dsc.substr(0, 40)])
		if es.size() != 3 or roles != PackedStringArray(["被动", "攻击", "技能"]):
			bad3.append("%s → %s" % [k, " / ".join(roles)])
		if str(k) == "skeleton":
			_ok("④ 骷髅被动格合了两条(不朽之骨、尸爆)", es.size() == 3 and str(es[0].get("name", "")).contains("不朽之骨") and str(es[0].get("name", "")).contains("尸爆"), str(es[0].get("name", "")) if not es.is_empty() else "")
			_ok("④ 骷髅技能格「无」(压暗)", es.size() == 3 and bool(es[2].get("none", false)), str(es[2] if es.size() == 3 else ""))
	## ⑤ 11-29: 小卡按召它那件装备的星级取图鉴那一列(原来面板在装备上下文外调 copy_si 一律 -1 ⇒ 全按 ★1)
	##   106 遥控炸弹 ★1 每秒掉 4%、引爆 150 物理; ★2 掉 2%、引爆 280。装备之后被销毁(034 那种)也照样按召出时的星级
	for st in [1, 2]:
		var bo: Dictionary = s._spawn._make_unit("basic", "left", c, {})
		bo["equips"] = [{"id": "p2eq_106", "star": st}]
		s._units.append(bo)
		var tp: Array = s._equip_sys.tally.push(bo, "p2eq_106")
		var rb = s._spawn._spawn_summon(bo, "remote_bomb", 100.0, 0.0, {"label": "遥控炸弹"})
		s._equip_sys.tally.pop(tp)
		bo["equips"] = []
		var txt := ""
		for e in s._info_sys._skill_bar_entries(rb):
			txt += str(e.get("desc", ""))
		var want_decay := "每秒损失 4%" if st == 1 else "每秒损失 2%"
		var want_flat := "150 " if st == 1 else "280 "
		_ok("⑤ ★%d 遥控炸弹小卡按 ★%d 取数(%s / 引爆 %s物理), 装备销毁后不变" % [st, st, want_decay, want_flat],
			txt.contains(want_decay) and txt.contains(want_flat), txt.substr(0, 160))
	_ok("★分母: 真生出了 %d 种召唤物" % tried, tried >= 20)
	_ok("★★① 每种召唤物都恰好三格 被动 / 攻击 / 技能", bad3.is_empty(), str(bad3))
	_ok("★★② 说明里不剩「未知」(对局写真数)", badu.is_empty(), str(badu))
	_ok("★③ 说明里不剩没展开的占位符", badb.is_empty(), str(badb))
	print("")
	print("  (共 %d 条断言)" % _n)
	if _fail == 0:
		print("ALL PASS — 召唤物面板三格")
	else:
		print("FAIL x%d" % _fail)
	get_tree().quit()
