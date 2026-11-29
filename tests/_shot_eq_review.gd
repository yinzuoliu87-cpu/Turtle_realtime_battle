extends Node
## DEV 工具(不是门禁): 装备逐件审查台(用户 11-28「一百六十件装备一件件审一遍」)。
## 一件装备一跑, 出:
##   frames.png    —— 战场每 0.5 秒一格的联络图(看特效)
##   panel.png     —— 携带者信息面板 + 这件装备的小卡(含「本局」统计)
##   stats.png     —— 战中伤害统计浮层(造成伤害页)
##   summon_<k>.png —— 场上每个召唤物的信息面板(有召唤物才有)
##   并打印: 面板文字 / 装备小卡文字 / 各单位四项统计 / 召唤物清单
## 摆位: 我方携带者(近战小将, 只普攻)带这一件 + 一只友军假人(看给友军的效果); 敌方 3 个会打人的靶子(打不死)。
## 跑法(右屏、静音、单独存档目录):
##   APPDATA=<目录> XDG_DATA_HOME=<目录> SHIP=1 TURTLE_SUPABASE=" " TURTLE_BACKEND=" " EQ_ID=p2eq_001 EQ_STAR=1 \
##     SHOT_DIR=<目录> WINDOW=1 bash godot-quiet.sh --path . --resolution 1560x720 --position 1960,60 --fixed-fps 30 \
##     res://tests/_shot_eq_review.tscn
## 可选: HOLD=1(携带者原地不动) · FRAME_STEP=0.1(帧间隔) · SYN=盾:1(给我方羁绊档位) · REVIEW_SEC(默认 14) · EQ_EXTRA=p2eq_096:1,…(同时带别的件, 凑羁绊) · EQ_CARRIER=<龟 id>(默认近战小将)
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const C := Vector2(868, 474)

var _b = null
var _el := 0.0
var _started := false
var _done := false
var _max := 14.0
var _dir := ""
var _eid := ""
var _next_frame := 0.5
var _step := 0.5   # FRAME_STEP: 战场帧间隔(秒)
var _frame_k := 0


static func _u(id: String, side: String, d: Vector2, extra: Dictionary = {}) -> Dictionary:
	var u := {"id": id, "side": side, "px": C.x + d.x, "py": C.y + d.y, "hp": 6000.0, "killable": false, "equips": []}
	u.merge(extra, true)
	return u


var _team_shot := false
var _death_t := -1.0   # 携带者阵亡时刻(开打后秒数; -1 = 活到最后)


func _ready() -> void:
	await get_tree().process_frame
	var ct := get_node_or_null("/root/CursorTheme")
	if ct != null and ct.get("_layer") is CanvasLayer:
		(ct.get("_layer") as CanvasLayer).visible = false
	_eid = OS.get_environment("EQ_ID")
	_dir = OS.get_environment("SHOT_DIR")
	if OS.has_environment("FRAME_STEP"):
		_step = float(OS.get_environment("FRAME_STEP"))
	if OS.has_environment("REVIEW_SEC"):
		_max = float(OS.get_environment("REVIEW_SEC"))
	DirAccess.make_dir_recursive_absolute(_dir)
	var star := int(OS.get_environment("EQ_STAR")) if OS.has_environment("EQ_STAR") else 1
	var eqs: Array = [{"id": _eid, "star": star}]
	for p in OS.get_environment("EQ_EXTRA").split(",", false):
		var kv := p.split(":")
		eqs.append({"id": kv[0], "star": int(kv[1]) if kv.size() > 1 else 1})
	var carrier := OS.get_environment("EQ_CARRIER") if OS.has_environment("EQ_CARRIER") else "__minion__"
	## HOLD=1: 携带者站在原地(远程类装备看弹道飞行); 默认走过去近战
	## CARRIER_HP / CARRIER_RES: 携带者血量与双抗(默认 8000 血是看特效用的; 量肉装强度用实战体量 1200 血 / 双抗 15, 用户 11-28)
	## CARRIER_DX: 携带者往左挪多少码(11-28 102 地雷: 默认埋在「队形中心往前 220 码」= 场地中心 -200, 携带者站 -160 时雷在他身后, 敌人踩不到)
	var cdx := float(OS.get_environment("CARRIER_DX")) if OS.has_environment("CARRIER_DX") else 0.0
	var me := _u(carrier, "left", Vector2(-160 + cdx, 0), {"equips": eqs, "hp": float(OS.get_environment("CARRIER_HP")) if OS.has_environment("CARRIER_HP") else 8000.0, "level": 3, "hold": OS.get_environment("HOLD") == "1", "killable": true})
	if OS.has_environment("CARRIER_RES"):
		me["res"] = float(OS.get_environment("CARRIER_RES"))   # killable: 调试场「打不死」是锁满血 ⇒ 回血类装备记不到治疗(11-28 守护贝壳)
	if carrier == "__minion__":
		me.merge({"minion": true, "role": "front", "plain": true}, true)
	var units: Array = [me,
		_u("__minion__", "left", Vector2(-260, 90), {"minion": true, "role": "back", "level": 3, "plain": true, "hp": 6000.0, "hp_pct": 0.6, "idle": true})]
	## ENEMY_DX: 敌人整体往右挪多少码(11-28 140 骑枪: 默认摆位携带者只走 200 码就贴上, 攒不满 400 码冲势)
	var edx := float(OS.get_environment("ENEMY_DX")) if OS.has_environment("ENEMY_DX") else 0.0
	var spots := [Vector2(40 + edx, 0), Vector2(110 + edx, -80), Vector2(110 + edx, 80)]
	## ENEMY_LINE=1: 三个敌人排成一条直线(正对携带者), 量「直线上各打一次」类装备的上限(11-29 057 狙击枪)
	if OS.get_environment("ENEMY_LINE") == "1":
		spots = [Vector2(40 + edx, 0), Vector2(110 + edx, 0), Vector2(180 + edx, 0)]
	## ENEMY_KILLABLE=1: 敌人打得死(默认挨打回满; 量「击杀后」类装备, 11-29 113 弯匕)
	var line_idle: bool = OS.get_environment("ENEMY_LINE") == "1"   # 直线模式敌人原地不动(不然开打就围上来, 直线散掉)
	for sp in spots:
		units.append(_u("__minion__", "right", sp, {"minion": true, "role": "front", "level": 3, "plain": true, "idle": line_idle, "killable": OS.get_environment("ENEMY_KILLABLE") == "1", "hp": float(OS.get_environment("ENEMY_HP")) if OS.has_environment("ENEMY_HP") else 20000.0, "ai": true, "atk": float(OS.get_environment("ENEMY_ATK")) if OS.has_environment("ENEMY_ATK") else 40.0}))
	GameState.test_mode = true
	var f := FileAccess.open("user://debug_setup.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"units": units, "loadouts": {}, "theme": BattleDebugArena.DEV_THEME}))
	f.close()
	BattleDebugArena.enter_with_saved_theme()
	RB.DEBUG_EDIT = true
	RB._edit_collapsed = true
	_b = load("res://scenes/RealtimeBattle3D.tscn").instantiate()
	add_child(_b)
	print("[REVIEW] ", _eid, " ★", star, " 携带者 ", carrier)


func _process(d: float) -> void:
	if _done:
		return
	_el += d
	if _b == null or not is_instance_valid(_b):
		return
	if not _started and _el > 0.6:
		_started = true
		_b._debug._edit_start_battle()
		for nd in [_b.get("_edit_brush_bar"), _b.get("_edit_palette")]:
			if nd is CanvasItem and is_instance_valid(nd):
				(nd as CanvasItem).visible = false
		for uu in _b._units:
			if uu is Dictionary and float(uu.get("_edit_hp_pct", 1.0)) < 1.0:
				uu["hp"] = float(uu["maxHp"]) * float(uu["_edit_hp_pct"])
		_el = 0.0
		## 左右两栏头像框(装备格 + 充能条): 调试场不建, 这里补建一次, 3.5 秒时拍 teamcol.png(11-28 用户「左右两边信息栏上充能条呢」)
		_b._hud._build_team_panels()
		## ENEMY_DODGE=0.5: 敌方带闪避(看 054 瞄准镜「无视闪避 N 次」这类要对手有闪避才记得上的统计)
		if OS.has_environment("ENEMY_DODGE"):
			for ue in _b._units:
				if ue is Dictionary and str(ue.get("side", "")) == "right":
					ue["dodge_bonus"] = float(OS.get_environment("ENEMY_DODGE"))
		return
	if not _started:
		return
	if _death_t < 0.0:
		var cu: Dictionary = _carrier()
		if not cu.is_empty() and (not bool(cu.get("alive", true)) or float(cu.get("hp", 1.0)) <= 0.0):
			_death_t = _el
	if not _team_shot and _el >= (float(OS.get_environment("TEAM_SHOT_AT")) if OS.has_environment("TEAM_SHOT_AT") else 3.5):
		_team_shot = true
		get_viewport().get_texture().get_image().save_png("%s/teamcol.png" % _dir)
	## SYN=盾:1,剑:2 —— 直接给我方羁绊档位(实战里这件只在某个羁绊下出现 / 效果挂在羁绊档位上时用; 同 _rec_eq_stage 的 REC_SPEAR_TIER)
	for p in OS.get_environment("SYN").split(",", false):
		var kv := p.split(":")
		_b._synergy._by_side["left"][kv[0]] = int(kv[1])
	if _el >= _next_frame and _el < _max:
		_next_frame += _step
		_frame_k += 1
		get_viewport().get_texture().get_image().save_png("%s/f_%03d.png" % [_dir, _frame_k])
	if _el >= _max:
		_done = true
		_finish()


func _carrier() -> Dictionary:
	for u in _b._units:
		if u is Dictionary and str(u.get("side", "")) == "left":
			for e in (u.get("equips", []) as Array):
				if e is Dictionary and str(e.get("id", "")) == _eid:
					return u
	return {}


func _panel_text(root: Node) -> PackedStringArray:
	var out: PackedStringArray = []
	if root == null:
		return out
	var q: Array = [root]
	while not q.is_empty():
		var n: Node = q.pop_front()
		if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
			continue
		if n is Label:
			var t := str((n as Label).text).strip_edges()
			if t != "":
				out.append(t.replace("\n", " / "))
		elif n is RichTextLabel:
			var t2 := str((n as RichTextLabel).get_parsed_text()).strip_edges()
			if t2 != "":
				out.append(t2.replace("\n", " / "))
		for c in n.get_children():
			q.append(c)
	return out


func _shot(name: String) -> void:
	for _i in range(4):
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, name])


func _finish() -> void:
	_b.set_process(false)
	_b.set_physics_process(false)
	_b._over = true
	var u: Dictionary = _carrier()
	print("[REVIEW] 场上单位:")
	for x in _b._units:
		if x is Dictionary:
			print("   %s side=%s minion=%s summon_of=%s eq_src=%s hp=%d/%d  造成=%d 承受=%d 治疗=%d 护盾=%d" % [str(x.get("id", "")), str(x.get("side", "")),
				str(x.get("minion", false)), str(x.get("_summon_kind", x.get("summon_kind", ""))), str(x.get("_eq_src", "")), int(x.get("hp", 0)), int(x.get("maxHp", 0)),
				DmgStatsPanel.val(x, "dealt"), DmgStatsPanel.val(x, "taken"), DmgStatsPanel.val(x, "heal"), DmgStatsPanel.val(x, "shield")])
	if u.is_empty():
		print("[REVIEW] 找不到携带者")
		get_tree().quit(1)
		return
	print("[REVIEW] 携带者 _st_eq: ", JSON.stringify(u.get("_st_eq", {}).get(_eid, {})))
	print("[REVIEW] 携带者阵亡: ", ("%.1f 秒" % _death_t) if _death_t >= 0.0 else "活到最后")
	print("[REVIEW] eq_state: ", JSON.stringify(u.get("eq_state", {}).get(_eid, {}) if u.get("eq_state", {}) is Dictionary else {}))
	# ① 携带者面板 + 装备小卡
	_b._hud._show_unit_info_panel(u)
	_b._info_sys._refresh_info_panel()
	await _shot("panel_only")
	print("[REVIEW] 面板文字:\n   " + "\n   ".join(_panel_text(_b._info_panel)))
	var star := 1
	for e in (u.get("equips", []) as Array):
		if e is Dictionary and str(e.get("id", "")) == _eid:
			star = maxi(1, int(e.get("star", 1)))
	_b._info_sys._open_equip_card(u, _eid, star, _b._info_panel, _eid)
	await _shot("panel")
	print("[REVIEW] 本局统计: ", _b._info_sys.eq_stats_text_live(u, _eid))
	## 040 FPGA板: 对面持枪单位的面板 + 点开「枪」那一格的小卡(11-29 用户「对面的显示面板里面点这个装备会去显示」)
	for x in _b._units:
		if x is Dictionary and x.get("alive", false) and int(x.get("gremlin_guns", 0)) > 0:
			_b._hud._show_unit_info_panel(x)
			_b._info_sys._refresh_info_panel()
			_b._info_sys._open_equip_card(x, GremlinGun.ITEM_ID, 1, _b._info_panel, GremlinGun.ITEM_ID)
			await _shot("gun_panel")
			print("[REVIEW] 持枪单位本局: ", _b._info_sys.eq_stats_text_live(x, GremlinGun.ITEM_ID))
			break
	# ② 伤害统计
	_b._on_dmg_stats_toggle()
	await _shot("stats")
	_b._on_dmg_stats_toggle()
	# ③ 召唤物面板: 我方除携带者 / 友军假人之外的单位
	var k := 0
	for x in _b._units:
		if not (x is Dictionary) or str(x.get("side", "")) != "left" or is_same(x, u):
			continue
		if bool(x.get("_edit_plain", false)):
			continue
		k += 1
		_b._hud._show_unit_info_panel(x)
		_b._info_sys._refresh_info_panel()
		await _shot("summon_%d" % k)
		print("[REVIEW] 召唤物 %d (%s) 面板文字:\n   %s" % [k, str(x.get("id", "")), "\n   ".join(_panel_text(_b._info_panel))])
		## 逐格点开(被动 / 攻击 / 技能)的说明小卡: 走真点击(格子的 gui_input), 拍图 + 打小卡文字
		var row: Node = _b._info_panel.find_child("AbilityRow", true, false)
		if row != null:
			var ci := 0
			for cell in row.get_children():
				if not cell.has_meta("slot"):
					continue
				ci += 1
				var ev := InputEventMouseButton.new()
				ev.button_index = MOUSE_BUTTON_LEFT
				ev.pressed = true
				(cell.get_meta("slot") as Control).gui_input.emit(ev)
				await _shot("summon_%d_cell%d" % [k, ci])
				var cards: PackedStringArray = []
				for c in get_tree().root.find_children("*", "RichTextLabel", true, false):
					if (c as CanvasItem).is_visible_in_tree() and not _b._info_panel.is_ancestor_of(c):
						cards.append(str((c as RichTextLabel).get_parsed_text()).replace("\n", " / "))
				print("[REVIEW]   第 %d 格小卡: %s" % [ci, " || ".join(cards)])
	print("[REVIEW] 收工 帧 %d 张" % _frame_k)
	get_tree().quit(0)
