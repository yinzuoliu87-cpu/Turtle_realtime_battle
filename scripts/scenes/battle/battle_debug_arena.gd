class_name BattleDebugArena
extends RefCounted
## 调试场(DEBUG_EDIT: 摆兵/配装/拖拽/满龟能/大师技·dev-only)
## 类内名不变;外部名加 battle.

var battle
## 调试场按下那一刻的屏幕坐标(判「点」还是「拖」用)。
var _edit_press_at: Vector2 = Vector2.ZERO

func _init(b) -> void:
	battle = b


## ── 调试场用哪张地图 ──
## 用户 11-15:「这个旧的调试场怎么还用的是旧地图啊？麻烦你换成新地图好吗？我们现在在新地图上，它这个特效在新地图上看不到啊。
##   你这个调试场落后了，请你把这个调试场优化一下。」
## 正式对局 10-04 起从四张新图(暗林 / 深礁 / 紫墟 / 赤林, `ArenaTheme.MATCH_POOL`)里随机, 旧图 V0_BASE 已退役;
## 调试场却一直沿用「进场前那张」= 旧图 ⇒ 特效在旧地面上调好, 到新地图的暗色地面上可能看不清。
## ⇒ 进调试场(设置页入口 `SettingsScene._open_debug_arena`)时先把地图设成存档里选的那张新图(默认 DEV_THEME 暗林);
##   编辑面板「地图」键在四张新图之间轮换, 记进 debug_setup.json 的 "theme", 并重开调试场(摆位照旧自动恢复)。
## ★选图规则本身不改(`ArenaTheme.choose_for_battle`: 开发工具场次沿用进场前那张): 门禁先设 `ArenaTheme.active` 再建调试场
##   看指定主题的那些(verify_arena_theme_pick ③ / verify_cam_extent …)照旧成立。
const DEV_THEME := ArenaTheme.V1_DUSK
## ── 召唤物笔刷(2026-11-24 用户「在小台上，你能摆放一个友方单位…可以是小龟，可以是任何召唤物…同样，我们有个敌方的靶子」) ──
## 摆下去的是一个【隐形携带者】(小将身板, 带这一件召唤装备): 开打时由这件装备照正式对局的登场钩召出召唤物 ⇒ 召唤物的行为与正式对局逐字相同;
##   携带者本身随即隐身、不动、不攻击、不可选中、打不死(只当召唤物的「主人」)。
const SUMMON_EQ := ["p2eq_077", "p2eq_079", "p2eq_080", "p2eq_096", "p2eq_105", "p2eq_106", "p2eq_107", "p2eq_115"]
var summon_eq := "p2eq_105"
const SETUP_PATH := "user://debug_setup.json"


## 存档里选的调试场地图(不在四张新图里 / 没存过 ⇒ 暗林)。
static func saved_theme() -> String:
	if FileAccess.file_exists(SETUP_PATH):
		var data = JSON.parse_string(FileAccess.get_file_as_string(SETUP_PATH))
		if data is Dictionary:
			var t: String = str((data as Dictionary).get("theme", ""))
			if ArenaTheme.MATCH_POOL.has(t):
				return t
	return DEV_THEME


## 进调试场之前调: 地图设成存档那张新图。★顺手清掉「上一场正式对局选的图」标记 ——
##   否则存档那张恰好等于上一场正式对局随机到的那张时, `choose_for_battle` 会当成「正式对局留下的」还原回进场前的旧图。
static func enter_with_saved_theme() -> void:
	ArenaTheme.active = saved_theme()
	ArenaTheme._picked = ""


func _edit_map_label() -> String:
	return "换地图：%s" % str(ArenaTheme.cfg_of(ArenaTheme.active).get("label", ArenaTheme.active))   # 不用 ▸: 打包字体里没有(verify_fonts 豆腐块)


## 「地图」键: 换到下一张新图, 存档, 重开调试场(地图是进场时搭的, 换图要重开; 摆位从存档自动恢复)。
func _edit_cycle_map() -> void:
	var pool: Array = ArenaTheme.MATCH_POOL
	var i: int = pool.find(ArenaTheme.active)
	var nxt: String = str(pool[(i + 1) % pool.size()]) if i >= 0 else DEV_THEME
	if battle._edit_mode and not battle._units.is_empty():
		_edit_snapshot_setup()             # 编辑中刚摆的也带上(战斗中就用开打那一刻的摆位)
	ArenaTheme.active = nxt
	ArenaTheme._picked = ""
	_edit_save_setup()
	Engine.time_scale = 1.0
	SceneNav.go(battle.get_tree(), "res://scenes/RealtimeBattle3D.tscn")

func _edit_handle_mouse_button(ev: InputEventMouseButton) -> void:
	var screen = ev.position
	if ev.button_index == MOUSE_BUTTON_RIGHT and ev.pressed:
		# 右键删除最近单位
		var hit = battle._edit_unit_at_screen(screen)
		if hit != null:
			_edit_delete_unit(hit)
			_edit_set_status("删除了 1 个单位 (剩 %d)" % battle._units.size())
		return
	if ev.button_index != MOUSE_BUTTON_LEFT:
		return
	if ev.pressed:
		# 按下: 若命中已有单位 → 准备拖拽; 否则记录, 松手时摆放.
		battle._edit_drag_moved = false
		_edit_press_at = screen
		battle._edit_drag_unit = battle._edit_unit_at_screen(screen)
	else:
		# 松手: 拖拽了 → 已实时挪好, 不再摆放; 否则点空地 → 摆放新单位.
		if battle._edit_drag_unit != null:
			if not battle._edit_drag_moved:
				_edit_select_unit(battle._edit_drag_unit)   # 单击已有单位(没拖动) → 选中配装(用户2026-07-12)
		else:
			var fp = battle._screen_to_field(screen)
			fp = ArenaShape.clamp_in(fp, battle.ARENA)
			_edit_place_unit(battle._edit_pick_id, battle._edit_pick_side, fp)
		battle._edit_drag_unit = null
		battle._edit_drag_moved = false

func _edit_handle_mouse_motion(ev: InputEventMouseMotion) -> void:
	if battle._edit_drag_unit == null:
		return
	if not (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
		battle._edit_drag_unit = null
		return
	## ★手机上点不中单位(用户 2026-10-05「手机上调试场点不了装备」): 原来**任何**一次移动都算拖 ⇒
	##   手指点一下几乎必带几像素抖动(模拟鼠标照发 MouseMotion) ⇒ 松手判成「拖过了」⇒ 不选中 ⇒
	##   「➕ 加装备」那一行根本不出现。鼠标点击零位移, 所以桌面永远好的。
	##   ⇒ 与镜头平移同一个阈值 `PAN_THRESHOLD`: 离按下点超过它才算拖。
	if not battle._edit_drag_moved and ev.position.distance_to(_edit_press_at) <= battle.PAN_THRESHOLD:
		return
	battle._edit_drag_moved = true
	var fp = battle._screen_to_field(ev.position)
	fp = ArenaShape.clamp_in(fp, battle.ARENA)
	battle._edit_drag_unit["pos"] = fp   # transforms/overlay 下一帧自动跟到新位置

# 摆放一个单位: 复用 battle._spawn._make_unit, 右队按调试场设置改成假人 (不动/不打/可设血/可不死).
# 摆放一个单位: 复用 battle._spawn._make_unit, 右队按调试场设置改成假人 (不动/不打/可设血/可不死).
func _edit_place_unit(id: String, side: String, pos: Vector2) -> Dictionary:
	var u: Dictionary
	# ★训龟大师(用户2026-07-24): 调试场【自由摆位】, 不走正式对局"蛋后上方"那套站位(调试场没蛋)。
	if id == battle.TRAINER_ID:
		u = battle._spawn._make_unit(battle.TRAINER_ID, side, pos, {"trainer": true})
		u["_tr_active"] = battle._valid_active(battle._edit_trainer_active)
		u["_tr_passive"] = ""
		battle._units.append(u)
		if str(side) == "left":
			battle._hud._build_spell_disc()   # 我方大师 → 建法术圆盘(按 Q / 点盘 放主动)
		_edit_set_status("摆放 训龟大师·%s (%s) · 双方自动放(U2) · 共 %d 单位" % [
			str(battle.TRAINER_SKILLS.get(battle._edit_trainer_active, {}).get("name", battle._edit_trainer_active)),
			("友军" if side == "left" else "敌方"), battle._units.size()])
		return u
	if id == "__summon__":
		u = _edit_make_ghost(side, pos, summon_eq, battle._edit_pick_star)
		battle._units.append(u)
		_edit_set_status("摆放 %s (%s) · 共 %d 单位" % [_edit_brush_name("__summon__"), ("友军" if side == "left" else "敌方"), battle._units.size()])
		return u
	if id == "__minion__":   # 调试场摆小将: front=近战浪板 / back=远程火箭 / elite=精英(用户2026-07-24 补精英)
		var _mlvl = maxi(1, int(battle._edit_dummy_hp / 300.0))
		var _elite: bool = (battle._edit_minion_role == "elite")
		var _spec: Dictionary = {"minion": true, "elite": _elite, "level": _mlvl}
		if not _elite: _spec["role"] = battle._edit_minion_role   # 精英不分前后排(独立造型)
		if battle._edit_minion_role == "reserve": _spec["battles"] = _edit_reserve_battles()   # 援军小将按本周场数成长, 不按等级
		u = battle._spawn._make_unit("__minion__", side, pos, _spec)
		u["_edit_minion_role"] = battle._edit_minion_role   # 存角色/等级→⏸编辑重生/存盘时按此重建(否则小将退化成默认龟)
		u["_edit_minion_lvl"] = _mlvl
	else:
		u = battle._spawn._make_unit(id, side, pos)
	if side == "right":
		u["no_basic"] = true
		u["no_move"] = true
		u["active_skills"] = []
		u["maxHp"] = battle._edit_dummy_hp
		u["hp"] = u["maxHp"]
		if not battle._edit_dummy_killable:
			u["_review_dummy"] = true   # 不死沙包(受击回满)
	elif battle._edit_full_energy:
		_edit_apply_full_energy(u)      # 友军: 满龟能开→技能即就绪+快速回充
	battle._units.append(u)
	var _pn: String = str(battle._data_by_id.get(id, {}).get("name", id))
	if id == "__minion__":
		_pn = _edit_minion_name(battle._edit_minion_role)
	_edit_set_status("摆放 %s (%s) · 共 %d 单位" % [_pn, ("友军" if side == "left" else "假人"), battle._units.size()])
	return u

# 释放一个单位的全部 3D 节点 + 血条 overlay, 并从 battle._units 移除.
# 释放一个单位的全部 3D 节点 + 血条 overlay, 并从 battle._units 移除.
func _edit_free_unit_nodes(u: Dictionary) -> void:
	for k in ["sprite", "shadow", "ring", "contact"]:
		var n = u.get(k, null)
		if is_instance_valid(n):
			n.queue_free()
	var br = u.get("bar_root", null)
	if is_instance_valid(br):
		br.queue_free()
	# 召唤体/投射物 这里不处理 (编辑态不会产生)

func _edit_delete_unit(u: Dictionary) -> void:
	_edit_free_unit_nodes(u)
	battle._arr_erase_unit(battle._units, u)

func _edit_clear() -> void:
	for u in battle._units.duplicate():
		_edit_free_unit_nodes(u)
	battle._units.clear()
	battle._projectiles.clear()
	battle._ballistics.clear_flights()
	for z in battle._lava_sys._lava_zones:                       # 清岩浆池(避免编辑重开残留)
		var d = z.get("disc", null)
		if d != null and is_instance_valid(d):
			d.queue_free()
	battle._lava_sys._lava_zones.clear()
	_edit_set_status("已清空")

# ▶开始: 把当前摆位生效为战斗. 为干净起见 (避免重复 _inject/_apply 叠加), 先快照摆位, 再做开战准备.
#   注: 编辑态摆放时已逐个 battle._spawn._make_unit, 但还没跑过 battle._inject_equipment/battle._spawn._apply_spawn_passives/battle._equip_sys._stats._eq_apply_all_stats,
#   所以这里补跑一次即可 (开战准备), 之后退出编辑态 → 模拟开始推进.
# ▶开始: 把当前摆位生效为战斗. 为干净起见 (避免重复 _inject/_apply 叠加), 先快照摆位, 再做开战准备.
#   注: 编辑态摆放时已逐个 battle._spawn._make_unit, 但还没跑过 battle._inject_equipment/battle._spawn._apply_spawn_passives/battle._equip_sys._stats._eq_apply_all_stats,
#   所以这里补跑一次即可 (开战准备), 之后退出编辑态 → 模拟开始推进.
func _edit_start_battle() -> void:
	if battle._units.is_empty():
		_edit_set_status("场上没有单位, 先摆几个再开始")
		return
	# 快照当前摆位 (⏸编辑 用它重新生成一份干净的)
	_edit_snapshot_setup()
	_edit_save_setup()   # 存盘: 重开调试场自动恢复上次摆位
	battle._chest_sys.reset_ledger()   # 宝箱账从头记: 每次「▶开始」是一场新的试打(调试场的账起点恒为空, 不读不写真存档)
	battle._inject_equipment()
	battle._spawn._apply_spawn_passives()
	battle._equip_sys._stats._eq_apply_all_stats()
	battle._synergy.apply_all()   # ★类型羁绊(批4-1): 必须在单件属性【之后】—— 羁绊是加在单件属性上面的
	battle._gun_syn.apply_all()   # 枪【火控】(第三座炮台): 给带枪者标 _fire_ctrl
	battle._food_syn.apply_all()  # 食物【学院】: 队伍全体额外 +100/220 最大生命(只加一次)
	battle._food_syn.restore()    # 食物【成长】: 上一路攒的最大生命重放回来(以场重置, 不是以路)
	battle._potion_syn.restore()  # 药水【战利品】: 上一路攒的攻击力重放回来(同上)
	battle._relic_syn.restore()   # 遗物【远古之力】: 上一路攒的增伤重放回来(同上)
	battle._relic_syn.apply_all() # 遗物【生死界】系数 + 龟蛋加固(+500/900/1500)
	if battle._edit_full_energy:   # 装备/被动结算后再补满龟能→技能即就绪(不被_eq_apply_all_stats重置回充率覆盖)
		for u in battle._units:
			if u.get("side", "") == "left": _edit_apply_full_energy(u)
	_edit_ghostify()   # 召唤物笔刷的隐形携带者: 召唤物已经召出来了, 它本身藏起来
	battle._edit_mode = false
	battle._over = false
	if battle._edit_btn_start != null: battle._edit_btn_start.disabled = true
	if battle._edit_btn_edit != null: battle._edit_btn_edit.disabled = false
	_edit_set_status("战斗中 ... (点 ⏸编辑 暂停回摆位)")

# 从一条摆位快照重建单位: 小将按 role/level 走 minion spec(否则退化成默认龟), 右队假人锁血/不动, 友军按满龟能开关补能.
# 从一条摆位快照重建单位: 小将按 role/level 走 minion spec(否则退化成默认龟), 右队假人锁血/不动, 友军按满龟能开关补能.
func _edit_unit_from_setup(s: Dictionary) -> Dictionary:
	var side = str(s.get("side", "left"))
	var u: Dictionary
	# 训龟大师(用户2026-07-24): 自由摆位·带装配的主动
	if bool(s.get("trainer", false)) or str(s.get("id", "")) == battle.TRAINER_ID:
		u = battle._spawn._make_unit(battle.TRAINER_ID, side, s.get("pos", Vector2()), {"trainer": true})
		u["_tr_active"] = battle._valid_active(str(s.get("tr_active", "hook")))
		u["_tr_passive"] = ""
		return u
	if str(s.get("ghost_eq", "")) != "":
		var _ge: Array = s.get("equips", [])
		var _gst: int = int((_ge[0] as Dictionary).get("star", 1)) if not _ge.is_empty() and _ge[0] is Dictionary else 1
		u = _edit_make_ghost(side, s.get("pos", Vector2()), str(s["ghost_eq"]), _gst)
		if bool(s.get("fe", false)):
			u["_edit_fe"] = true   # 调试场「满龟能」: 炮筒 / 武士刀小将一出场龟能就满(EqBombBatch 读)
		if side == "right" and not bool(s.get("ai", false)):
			u["no_basic"] = true; u["no_move"] = true; u["active_skills"] = []
		return u
	if bool(s.get("minion", false)) or str(s.get("id", "")) == "__minion__":
		var role = str(s.get("role", "front"))
		var lvl = int(s.get("level", 1))
		var _el: bool = (role == "elite")   # 精英小将(用户2026-07-24)
		var _sp: Dictionary = {"minion": true, "elite": _el, "level": lvl}
		if not _el: _sp["role"] = role
		if role == "reserve": _sp["battles"] = _edit_reserve_battles()
		u = battle._spawn._make_unit("__minion__", side, s.get("pos", Vector2()), _sp)
		u["_edit_minion_role"] = role
		u["_edit_minion_lvl"] = lvl
	else:
		u = battle._spawn._make_unit(str(s.get("id", "basic")), side, s.get("pos", Vector2()))
	u["_edit_equips"] = s.get("equips", [])
	if side == "right":
		_edit_set_ai(u, bool(s.get("ai", false)))
	if float(s.get("atk", 0.0)) > 0.0:
		u["atk"] = float(s["atk"]); u["base_atk"] = float(s["atk"]); u["_edit_atk"] = float(s["atk"])   # 演示台: 攻击力覆盖(靶子打得动人)
	if s.has("res") and float(s["res"]) >= 0.0:   # 演示台: 护甲与魔抗一起覆盖(量肉装按实战体量, 11-28 逐件审)
		for _k in ["def", "base_def", "mr", "base_mr"]:
			u[_k] = float(s["res"])
		u["_edit_res"] = float(s["res"])
	if bool(s.get("plain", false)):
		u["active_skills"] = []; u["_edit_plain"] = true   # 只会普攻(用户 11-24「只能攻击, 不应该有任何除了攻击以外的东西」)
	if bool(s.get("idle", false)):
		u["no_move"] = true; u["no_basic"] = true; u["active_skills"] = []; u["_edit_idle"] = true   # 不动不打(只当装备/羁绊的「持有人」)
	if bool(s.get("revive", false)):
		u["_angel_revive"] = true; u["_edit_revive"] = true   # 演示台: 天使开局就带首死复活(正常要选「祝福」; 11-27 录复活分段回血)
	if bool(s.get("hold", false)):
		u["no_move"] = true; u["_edit_hold"] = true   # 原地不动(仍会打、会放技能): 演示台用(例: 地雷携带者站住等敌人踩雷)
	u["maxHp"] = float(s.get("hp", u.get("maxHp", battle._edit_dummy_hp)))   # 血量: 左右都按 per-unit 存的(用户2026-07-24)
	u["hp"] = u["maxHp"] * clampf(float(s.get("hp_pct", 1.0)), 0.01, 1.0)   # 演示台: 开局半血(看治疗类挂在谁身上; 11-25 魔法书)
	if s.has("hp_pct"): u["_edit_hp_pct"] = float(s["hp_pct"])   # 存回摆位快照用(开打时按快照重建单位)
	if not bool(s.get("killable", true)):
		u["_review_dummy"] = true   # 无敌沙包(per-unit·左右都可)
	if side == "left" and bool(s.get("fe", false)):   # 满龟能(per-unit)
		var cds: Dictionary = u.get("skill_cd", {})
		for _sk in u.get("active_skills", []): cds[str(_sk)] = 0.0
		u["skill_cd"] = cds
		u["echarge_perm"] = maxf(float(u.get("echarge_perm", 1.0)), 4.0)
		u["_edit_fe"] = true
	elif side == "left" and battle._edit_full_energy:
		_edit_apply_full_energy(u)
	return u

# ⏸编辑: 暂停回编辑态. 按开战前的摆位快照重新生成一份干净单位 (避免战斗中状态/护盾/DoT 残留).
# ⏸编辑: 暂停回编辑态. 按开战前的摆位快照重新生成一份干净单位 (避免战斗中状态/护盾/DoT 残留).
func _edit_back_to_edit() -> void:
	_edit_clear()
	for s in battle._edit_paused_setup:
		battle._units.append(_edit_unit_from_setup(s))
	battle._edit_mode = true
	battle._over = false
	if battle._edit_btn_start != null: battle._edit_btn_start.disabled = false
	if battle._edit_btn_edit != null: battle._edit_btn_edit.disabled = true
	_edit_set_status("已回编辑模式 (按摆位重新生成)")

func _edit_snapshot_setup() -> void:
	battle._edit_paused_setup.clear()
	for u in battle._units:
		battle._edit_paused_setup.append({
			"id": str(u["id"]),
			"side": str(u["side"]),
			"pos": Vector2(u["pos"]),
			"hp": float(u.get("maxHp", 500.0)),
			"killable": not bool(u.get("_review_dummy", false)),   # 无敌态: 左右都存(用户2026-07-24 per-unit)
			"fe": bool(u.get("_edit_fe", false)),                  # 满龟能态(per-unit)
			"equips": u.get("_edit_equips", []),
			"minion": str(u.get("id", "")) == "__minion__",   # 小将靠id判定(单位字典不存is_minion·只有is_elite)→存盘/JSON正确; 重建另有id兜底
			"role": str(u.get("_edit_minion_role", "front")),   # role=="elite" 即精英小将(用户2026-07-24)
			"level": int(u.get("_edit_minion_lvl", 1)),
			"trainer": bool(u.get("is_trainer", false)),        # 训龟大师(用户2026-07-24)
			"tr_active": str(u.get("_tr_active", "hook")),
			"ghost_eq": str(u.get("_edit_ghost_eq", "")),
			"ai": bool(u.get("_edit_ai", false)),
			"hold": bool(u.get("_edit_hold", false)),
			"atk": float(u.get("_edit_atk", 0.0)),
			"plain": bool(u.get("_edit_plain", false)),
			"idle": bool(u.get("_edit_idle", false)),
			"revive": bool(u.get("_edit_revive", false)),
			"hp_pct": float(u.get("_edit_hp_pct", 1.0)),
			"res": float(u.get("_edit_res", -1.0)),
		})

# ----------------------------------------------------------------------------
#  编辑面板 (代码构建, 无 .tscn). 子控件 mouse_filter=STOP → GUI 层吃掉点击, 不误摆到 UI 上.
# ----------------------------------------------------------------------------
# ----------------------------------------------------------------------------
#  编辑面板 (代码构建, 无 .tscn). 子控件 mouse_filter=STOP → GUI 层吃掉点击, 不误摆到 UI 上.
# ----------------------------------------------------------------------------
func _edit_mk_btn(label: String, cb: Callable, min_w: float = 0.0) -> Button:
	var b = Button.new()
	b.text = label
	b.add_theme_font_size_override("font_size", 19)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(min_w, 46)   # 触摸友好高度
	if cb.is_valid():
		b.pressed.connect(cb)
	return b

func _edit_lbl(t: String) -> Label:
	var l = Label.new(); l.text = t
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color("#9fb6c8"))
	return l

func _edit_val_lbl(w: float) -> Label:
	var l = Label.new()
	l.custom_minimum_size = Vector2(w, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color("#cfe6ff"))
	return l

func _edit_toggle_collapse() -> void:
	battle._edit_collapsed = not battle._edit_collapsed
	_edit_apply_collapse()

func _edit_apply_collapse() -> void:
	var body = battle._edit_body_sc if (battle._edit_body_sc != null and is_instance_valid(battle._edit_body_sc)) else battle._edit_body   # 折叠隐外层滚动容器(否则空滚动区仍占高)
	if body != null and is_instance_valid(body):
		body.visible = not battle._edit_collapsed
	if battle._edit_btn_collapse != null and is_instance_valid(battle._edit_btn_collapse):
		battle._edit_btn_collapse.text = "▶ 展开" if battle._edit_collapsed else "▼ 折叠"

# ════════════════════════════════════════════════════════════════════
#  底部常驻笔刷栏 (用户2026-07-24: 取代模态选龟弹窗, 点选笔刷→连点连摆·不挡战场)
# ════════════════════════════════════════════════════════════════════
func _edit_brush_cell(key: String, icon_path: String, label: String) -> Button:
	var b = Button.new()
	b.custom_minimum_size = Vector2(54, 54)
	b.tooltip_text = label
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if icon_path != "" and ResourceLoader.exists(icon_path):
		b.icon = load(icon_path); b.expand_icon = true
		b.add_theme_constant_override("icon_max_width", 46)
	else:
		b.text = label; b.add_theme_font_size_override("font_size", 15)
	b.pressed.connect(func(): _edit_set_brush(key))
	battle._edit_brush_cells.append([b, key])
	return b

func _edit_current_brush_key() -> String:
	if battle._edit_pick_id == "__minion__":
		return "__minion__:" + battle._edit_minion_role
	return battle._edit_pick_id

func _edit_set_brush(key: String) -> void:
	if key == "__summon__":
		battle._edit_pick_id = "__summon__"
		_edit_open_summon_grid()
		_edit_refresh_brush_highlight()
		return
	if key.begins_with("__minion__:"):
		battle._edit_pick_id = "__minion__"
		battle._edit_minion_role = key.substr(11)   # front/back/elite/reserve
	else:
		battle._edit_pick_id = key
	_edit_refresh_brush_highlight()
	_edit_refresh_labels()
	_edit_set_status("笔刷: %s · 点空地摆放(可连点)" % _edit_brush_name(key))

func _edit_brush_name(key: String) -> String:
	if key == battle.TRAINER_ID: return "训龟大师"
	if key == "__summon__": return "召唤物·" + str(DataRegistry.phase2_equipment_by_id.get(summon_eq, {}).get("name", summon_eq))
	if key.begins_with("__minion__:"):
		return _edit_minion_name(key.substr(11))
	return str(battle._data_by_id.get(key, {}).get("name", key))

## 小将笔刷的名字(摆放提示与笔刷提示共用一张表)。
func _edit_minion_name(role: String) -> String:
	return {"front": "近战小将·浪板", "back": "远程小将·火箭", "elite": "精英小将",
		"reserve": ReserveConsts.NAME + "·" + ReserveConsts.SKILL_NAME}.get(role, "小将")

## 调试场摆援军小将用玩家本周已打场数(正式对局里左方就按这个数成长, 摆出来的属性与真对局一致)。
func _edit_reserve_battles() -> int:
	return maxi(0, int(GameState.season_total_battles)) if GameState != null else 0

func _edit_refresh_brush_highlight() -> void:
	var cur = _edit_current_brush_key()
	for pair in battle._edit_brush_cells:
		var b: Button = pair[0]
		if not is_instance_valid(b): continue
		var on: bool = (str(pair[1]) == cur)
		var s = StyleBoxFlat.new()
		s.bg_color = Color(0.16, 0.22, 0.14, 1.0) if on else Color(0.09, 0.13, 0.19, 1.0)
		s.border_color = Color("#ffd93d") if on else Color(0.24, 0.30, 0.38, 1.0)
		s.set_border_width_all(3 if on else 1); s.set_corner_radius_all(6)
		b.add_theme_stylebox_override("normal", s)
		b.add_theme_stylebox_override("hover", s)
		b.add_theme_stylebox_override("pressed", s)
		b.modulate = Color(1, 1, 1, 1) if on else Color(0.7, 0.74, 0.8, 1)

# ---- 网格弹层 (选装备; 选龟已改成底部笔刷栏) ----
# ---- 网格弹层 (选装备; 选龟已改成底部笔刷栏) ----
func _edit_make_popup(title_text: String) -> GridContainer:
	_edit_close_popup()
	var back = ColorRect.new()
	back.color = Color(0, 0, 0, 0.55)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_STOP
	back.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed: _edit_close_popup())
	battle._ui_layer.add_child(back)
	battle._edit_grid_popup = back
	var center = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.add_child(center)
	var panel = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.09, 0.14, 0.99)
	sb.border_color = Color("#ffd93d"); sb.set_border_width_all(2); sb.set_corner_radius_all(12)
	sb.content_margin_left = 16; sb.content_margin_right = 16; sb.content_margin_top = 14; sb.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	var vb = VBoxContainer.new(); vb.add_theme_constant_override("separation", 10); panel.add_child(vb)
	var hdr = HBoxContainer.new(); hdr.add_theme_constant_override("separation", 8); vb.add_child(hdr)
	var t = Label.new(); t.text = title_text; t.add_theme_font_size_override("font_size", 21); t.add_theme_color_override("font_color", Color("#ffd93d"))
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(t)
	hdr.add_child(_edit_mk_btn("× 关闭", func(): _edit_close_popup(), 96))
	var sc = ScrollContainer.new()
	# ★"加装备够不到"修(用户2026-07-26): 原写死 700×460 放在 CenterContainer 里 → 小屏/横屏手机上面板比安全区还高,
	#   居中后顶(×关闭)和底部卡片溢出到屏幕外够不到。改成【跟随可视区安全区自适应】: 面板永远在屏内, 59件全靠内部滚动够得到。
	var _vp: Vector2 = Vector2(battle.get_viewport().get_visible_rect().size)
	var _m: Vector4 = SafeArea.margins(_vp, 18.0)
	var _availw: float = _vp.x - _m.x - _m.z
	var _availh: float = _vp.y - _m.y - _m.w
	var _sw: float = clampf(_availw - 40.0, 300.0, 760.0)   # 滚动区宽(留 panel 内边距·上限760)
	var _sh: float = clampf(_availh - 96.0, 200.0, 560.0)   # 滚动区高 = 可用高 − 标题栏/边距 → 随屏, 保证面板不超屏
	sc.custom_minimum_size = Vector2(_sw, _sh)
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(sc)
	var grid = GridContainer.new()
	grid.columns = clampi(int(_sw / 120.0), 3, 6)   # 列数随宽自适应(每卡~120px)·窄屏少列不挤
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	sc.add_child(grid)
	return grid

func _edit_close_popup() -> void:
	if battle._edit_grid_popup != null and is_instance_valid(battle._edit_grid_popup):
		battle._edit_grid_popup.queue_free()
	battle._edit_grid_popup = null

func _edit_grid_card(nm: String, icon_path: String, border: Color, cb: Callable) -> Button:
	var b = Button.new()
	b.custom_minimum_size = Vector2(128, 112)
	b.add_theme_font_size_override("font_size", 14)
	# ★手机端滑动(用户2026-07-22「调试场选装备选龟需要适配手机端的滑动」):
	#   GUI 事件遇 MOUSE_FILTER_STOP 就停止冒泡 → 永远到不了外层 ScrollContainer,
	#   于是 28 龟 / 59 装备的网格在触屏上【完全滑不动】。
	#   项目里已有同款教训与解法: CodexScene.gd:651「子控件吞掉拖动=手机滑不动·2026-07-18」。
	#   PASS: 触屏拖动透传给 ScrollContainer, 而 BaseButton 只处理 InputEventMouseButton,
	#   模拟鼠标点击照常生效 → 既能滑又能点。
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	b.text = nm
	b.clip_text = true
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	if icon_path != "" and ResourceLoader.exists(icon_path):
		b.icon = load(icon_path)
		b.expand_icon = true
	var sbn = StyleBoxFlat.new(); sbn.bg_color = Color(0.1, 0.13, 0.18, 0.95); sbn.border_color = border; sbn.set_border_width_all(2); sbn.set_corner_radius_all(6)
	b.add_theme_stylebox_override("normal", sbn)
	if cb.is_valid(): b.pressed.connect(cb)
	return b

func _edit_open_turtle_grid() -> void:
	var grid = _edit_make_popup("选龟 · 点选要摆的龟")
	for id in battle.STATS.keys():
		var iid = str(id)
		var nm = str(battle._data_by_id.get(iid, {}).get("name", iid))
		var av = battle.AVATAR_DIR + iid + ".png"
		grid.add_child(_edit_grid_card(nm, av, Color("#8aa0b4"), func(): _edit_pick_turtle(iid)))

func _edit_open_summon_grid() -> void:
	var grid = _edit_make_popup("摆召唤物 · 选哪一件装备召出来的")
	for id in SUMMON_EQ:
		var iid = str(id)
		var eq: Dictionary = DataRegistry.phase2_equipment_by_id.get(iid, {})
		var img = str(eq.get("img", ""))
		var ip = ("res://assets/sprites/" + img) if (img != "" and not img.begins_with("res://")) else img
		grid.add_child(_edit_grid_card(str(eq.get("name", iid)), ip, _edit_rarity_color(eq), func(): _edit_pick_summon(iid)))


func _edit_pick_summon(iid: String) -> void:
	summon_eq = iid
	battle._edit_pick_id = "__summon__"
	_edit_close_popup()
	_edit_refresh_labels()
	_edit_set_status("笔刷: %s · 点空地摆放(开打时召出来)" % _edit_brush_name("__summon__"))


## 隐形携带者: 小将身板 + 这一件召唤装备。编辑态半透明(看得见摆在哪), 开打后 `_edit_ghostify` 藏起来。
func _edit_make_ghost(side: String, pos: Vector2, iid: String, star: int) -> Dictionary:
	var u: Dictionary = battle._spawn._make_unit("__minion__", side, pos, {"minion": true, "role": "front", "level": 1})
	u["_edit_minion_role"] = "front"
	u["_edit_minion_lvl"] = 1
	u["_edit_ghost_eq"] = iid
	u["_edit_equips"] = [{"id": iid, "star": star}]
	var sp = u.get("sprite", null)
	if is_instance_valid(sp):
		(sp as GeometryInstance3D).transparency = 0.6
	return u


## 开打后: 隐形携带者只当召唤物的主人 —— 藏起来、不动、不打、不可选中、打不死、不放技能
func _edit_ghostify() -> void:
	for u in battle._units:
		if not (u is Dictionary) or str(u.get("_edit_ghost_eq", "")) == "":
			continue
		battle._hide_summon_nodes(u)
		## 血条每帧会被 BattleRender._update_overlay 按存活重设回可见 ⇒ 直接把血条节点摘掉(调试场单位, 不影响正式对局)
		var br = u.get("bar_root", null)
		if is_instance_valid(br):
			br.queue_free()
		u.erase("bar_root"); u.erase("hp_bar"); u.erase("en_fill")
		u["no_move"] = true
		u["no_basic"] = true
		u["move_spd"] = 0.0
		u["active_skills"] = []
		u["untargetable_until"] = 1.0e9
		u["_review_dummy"] = true


## 敌方「会动会打」开关(默认是站桩靶子): 开 = 照常移动 / 普攻 / 放技能
func _edit_sel_toggle_ai() -> void:
	if battle._edit_sel_unit == null: return
	var u: Dictionary = battle._edit_sel_unit
	_edit_set_ai(u, not bool(u.get("_edit_ai", false)))
	_edit_refresh_equip_panel()


func _edit_set_ai(u: Dictionary, on: bool) -> void:
	if on:
		u["_edit_ai"] = true
		u.erase("no_basic")
		u.erase("no_move")
		if str(u.get("id", "")) != "__minion__":
			u["active_skills"] = battle._resolve_active_skills(str(u.get("id", "")), false)
	else:
		u.erase("_edit_ai")
		u["no_basic"] = true
		u["no_move"] = true
		u["active_skills"] = []


func _edit_pick_turtle(id: String) -> void:
	battle._edit_pick_id = id
	_edit_close_popup()
	_edit_refresh_labels()
	_edit_set_status("选龟: %s · 点空地摆放" % str(battle._data_by_id.get(id, {}).get("name", id)))

func _edit_rarity_color(eq: Dictionary) -> Color:   # 调试场装备色: 按费用(稀有度字段已废弃·用户2026-07-19)
	match int(eq.get("cost", 1)):
		5: return Color("#ffcf6b")
		4: return Color("#c77dff")
		3: return Color("#5aa9ff")
		2: return Color("#5fd08a")
		_: return Color("#9aa4ad")

func _edit_open_equip_grid() -> void:
	if battle._edit_sel_unit == null:
		_edit_set_status("先点一个单位选中, 再加装备")
		return
	var nm = str(battle._data_by_id.get(battle._edit_sel_unit.get("id", ""), {}).get("name", ""))
	var grid = _edit_make_popup("加装备到 %s · 点选(可连点多件)" % nm)
	for id in battle._review_console._dbg_equip_ids():
		var iid = str(id)
		var eq: Dictionary = DataRegistry.phase2_equipment_by_id.get(iid, {})
		var enm = str(eq.get("name", iid))
		var img = str(eq.get("img", ""))
		var ip = ("res://assets/sprites/" + img) if (img != "" and not img.begins_with("res://")) else img
		grid.add_child(_edit_grid_card(enm, ip, _edit_rarity_color(eq), func(): _edit_add_equip(iid)))

func _edit_select_unit(u) -> void:
	battle._edit_sel_unit = u
	_edit_refresh_equip_panel()
	## ★2026-10-04「调试场现在根本选不到装备」: 选中单位后配装行加在左面板滚动区最底下, 屏幕上看不到它在哪 ⇒
	##   选中那一刻把滚动区滚到配装区, 「➕ 加装备」直接露出来。
	if u != null:
		_scroll_to_equip_row()
	if u != null:
		_edit_set_status("选中 %s · 加装备/删除" % str(battle._data_by_id.get(u.get("id", ""), {}).get("name", "")))

## 把左面板滚到配装区最底(「➕ 加装备」那一行)。等两帧: 容器重排本身是延迟的, 当帧滚会滚到旧高度。
func _scroll_to_equip_row() -> void:
	var sc = battle._edit_body_sc
	if sc == null or not is_instance_valid(sc):
		return
	await battle.get_tree().process_frame
	if not is_instance_valid(battle): return
	await battle.get_tree().process_frame
	if not is_instance_valid(battle): return
	if not is_instance_valid(sc) or battle._edit_equip_box == null or not is_instance_valid(battle._edit_equip_box):
		return
	var kids: Array = battle._edit_equip_box.get_children()
	if not kids.is_empty():
		sc.ensure_control_visible(kids[kids.size() - 1])


func _edit_refresh_equip_panel() -> void:
	if battle._edit_equip_box == null: return
	for c in battle._edit_equip_box.get_children(): c.queue_free()
	if battle._edit_sel_unit == null: return
	var nm = str(battle._data_by_id.get(battle._edit_sel_unit.get("id", ""), {}).get("name", ""))
	var side_t = "友军" if str(battle._edit_sel_unit.get("side", "")) == "left" else "假人"
	var hdr = HBoxContainer.new(); hdr.add_theme_constant_override("separation", 8); battle._edit_equip_box.add_child(hdr)
	var l = Label.new(); l.text = "选中: %s(%s)" % [nm, side_t]
	l.add_theme_font_size_override("font_size", 16); l.add_theme_color_override("font_color", Color("#9ae6b0"))
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(l)
	hdr.add_child(_edit_mk_btn("🗑 删除", func(): _edit_delete_sel(), 96))
	hdr.add_child(_edit_mk_btn("取消", func(): _edit_select_unit(null), 80))
	var _sd: Dictionary = battle._data_by_id.get(str(battle._edit_sel_unit.get("id", "")), {})
	var _spool: Array = _sd.get("skillPool", [])
	if _spool.size() > 2:   # 有主动候选(3选1)
		var _curi = battle._resolve_chosen_index(str(battle._edit_sel_unit.get("id", "")), str(battle._edit_sel_unit.get("side", "")) == "left")
		var srow = HFlowContainer.new(); srow.add_theme_constant_override("h_separation", 6); srow.add_theme_constant_override("v_separation", 6); battle._edit_equip_box.add_child(srow)
		srow.add_child(_edit_lbl("技能"))
		for _si in range(1, _spool.size()):
			var _sidx: int = _si
			var _snm = str((_spool[_si] as Dictionary).get("name", "技%d" % _si))
			var _sb = _edit_mk_btn(_snm, func(): _edit_set_unit_skill(_sidx), 0)
			_sb.modulate = Color(1, 0.9, 0.4, 1) if _si == _curi else Color(0.58, 0.62, 0.68, 1)
			srow.add_child(_sb)
	# ── 单龟配置(用户2026-07-24: 血量/无敌/满龟能 逐只设·不再全局; 大师=主动技选择器) ──
	var _u: Dictionary = battle._edit_sel_unit
	if _u.get("is_trainer", false):
		var trow = HFlowContainer.new(); trow.add_theme_constant_override("h_separation", 6); trow.add_theme_constant_override("v_separation", 6); battle._edit_equip_box.add_child(trow)
		trow.add_child(_edit_lbl("主动技"))
		for _tk in ["hook", "fury_potion", "whistle", "glacier"]:
			var _tkk: String = _tk
			var _tb = _edit_mk_btn(str(battle.TRAINER_SKILLS[_tk]["name"]), func(): _edit_set_trainer_skill(_tkk), 0)
			_tb.modulate = Color(1, 0.9, 0.4, 1) if str(_u.get("_tr_active", "")) == _tk else Color(0.58, 0.62, 0.68, 1)
			trow.add_child(_tb)
	else:
		var hrow = HBoxContainer.new(); hrow.add_theme_constant_override("separation", 6); battle._edit_equip_box.add_child(hrow)
		hrow.add_child(_edit_lbl("血量"))
		hrow.add_child(_edit_mk_btn("−", func(): _edit_sel_adjust_hp(-500.0), 44))
		var _hl = Label.new(); _hl.text = "%d" % int(_u.get("maxHp", 0)); _hl.add_theme_font_size_override("font_size", 15); _hl.add_theme_color_override("font_color", Color("#ffe9a8")); _hl.custom_minimum_size = Vector2(80, 0); _hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; hrow.add_child(_hl)
		hrow.add_child(_edit_mk_btn("+", func(): _edit_sel_adjust_hp(500.0), 44))
		var _inv: bool = _u.get("_review_dummy", false)
		hrow.add_child(_edit_mk_btn("无敌:%s" % ("开" if _inv else "关"), func(): _edit_sel_toggle_invincible(), 92))
		var _fe: bool = _u.get("_edit_fe", false)
		hrow.add_child(_edit_mk_btn("满龟能:%s" % ("开" if _fe else "关"), func(): _edit_sel_toggle_energy(), 110))
		if str(_u.get("side", "")) == "right":
			hrow.add_child(_edit_mk_btn("会动会打:%s" % ("开" if bool(_u.get("_edit_ai", false)) else "关"), func(): _edit_sel_toggle_ai(), 130))
	var wrap = HFlowContainer.new(); wrap.add_theme_constant_override("h_separation", 6); wrap.add_theme_constant_override("v_separation", 6); battle._edit_equip_box.add_child(wrap)
	var eqs: Array = battle._edit_sel_unit.get("_edit_equips", [])
	for e in eqs:
		var eid = str(e.get("id", ""))
		var enm = str(DataRegistry.phase2_equipment_by_id.get(eid, {}).get("name", eid))
		var stv = int(e.get("star", 1))
		wrap.add_child(_edit_mk_btn("%s★%d ×" % [enm, stv], func(): _edit_remove_equip(eid), 0))
	wrap.add_child(_edit_mk_btn("➕ 加装备", func(): _edit_open_equip_grid(), 120))

func _edit_set_unit_skill(idx: int) -> void:
	if battle._edit_sel_unit == null: return
	var id = str(battle._edit_sel_unit.get("id", ""))
	if GameState != null:
		GameState.loadouts[id] = idx
	for u in battle._units:                                       # 重解析该id所有已摆友方单位的主动技
		if str(u.get("id", "")) == id and str(u.get("side", "")) == "left":
			u["active_skills"] = battle._resolve_active_skills(id, true)
			u["skill_idx"] = 0
	var pool: Array = battle._data_by_id.get(id, {}).get("skillPool", [])
	var snm = str((pool[idx] as Dictionary).get("name", "")) if idx < pool.size() else ""
	_edit_set_status("技能 → %s" % snm)
	_edit_refresh_equip_panel()

## ── 单龟配置助手(用户2026-07-24: 血量/无敌/满龟能/大师主动 逐只设) ──
func _edit_set_trainer_skill(tk: String) -> void:
	if battle._edit_sel_unit == null: return
	battle._edit_sel_unit["_tr_active"] = battle._valid_active(tk)
	battle._edit_trainer_active = tk   # 记住 → 下次摆大师也用这个
	_edit_set_status("大师主动 → %s" % str(battle.TRAINER_SKILLS.get(tk, {}).get("name", tk)))
	_edit_refresh_equip_panel()

func _edit_sel_adjust_hp(d: float) -> void:
	if battle._edit_sel_unit == null: return
	battle._edit_sel_unit["maxHp"] = maxf(100.0, float(battle._edit_sel_unit.get("maxHp", 500.0)) + d)
	battle._edit_sel_unit["hp"] = battle._edit_sel_unit["maxHp"]
	_edit_refresh_equip_panel()

func _edit_sel_toggle_invincible() -> void:
	if battle._edit_sel_unit == null: return
	if battle._edit_sel_unit.get("_review_dummy", false): battle._edit_sel_unit.erase("_review_dummy")
	else: battle._edit_sel_unit["_review_dummy"] = true   # 无敌沙包(受击回满)
	_edit_refresh_equip_panel()

func _edit_sel_toggle_energy() -> void:
	if battle._edit_sel_unit == null: return
	var u: Dictionary = battle._edit_sel_unit
	if u.get("_edit_fe", false):
		u["echarge_perm"] = 1.0; u.erase("_edit_fe")
	else:
		var cds: Dictionary = u.get("skill_cd", {})
		for s in u.get("active_skills", []): cds[str(s)] = 0.0   # 技能即就绪
		u["skill_cd"] = cds
		u["echarge_perm"] = maxf(float(u.get("echarge_perm", 1.0)), 4.0); u["_edit_fe"] = true
	_edit_refresh_equip_panel()

func _edit_add_equip(iid: String) -> void:
	if battle._edit_sel_unit == null: return
	if not (battle._edit_sel_unit.get("_edit_equips") is Array): battle._edit_sel_unit["_edit_equips"] = []
	(battle._edit_sel_unit["_edit_equips"] as Array).append({"id": iid, "star": battle._edit_pick_star})
	var enm = str(DataRegistry.phase2_equipment_by_id.get(iid, {}).get("name", iid))
	_edit_set_status("+ %s ★%d" % [enm, battle._edit_pick_star])
	_edit_refresh_equip_panel()

func _edit_remove_equip(iid: String) -> void:
	if battle._edit_sel_unit == null: return
	var eqs: Array = battle._edit_sel_unit.get("_edit_equips", [])
	for i in range(eqs.size()):
		if str((eqs[i] as Dictionary).get("id", "")) == iid:
			eqs.remove_at(i); break
	_edit_refresh_equip_panel()

func _edit_delete_sel() -> void:
	if battle._edit_sel_unit == null: return
	var u = battle._edit_sel_unit
	_edit_select_unit(null)
	_edit_delete_unit(u)
	_edit_set_status("删除单位 (剩 %d)" % battle._units.size())

func _edit_toggle_side() -> void:
	battle._edit_pick_side = "right" if battle._edit_pick_side == "left" else "left"
	_edit_refresh_labels()

func _edit_adjust_hp(d: float) -> void:
	battle._edit_dummy_hp = maxf(100.0, battle._edit_dummy_hp + d)
	_edit_refresh_labels()

func _edit_toggle_killable() -> void:
	battle._edit_dummy_killable = not battle._edit_dummy_killable
	_edit_refresh_labels()

func _edit_toggle_full_energy() -> void:   # 满龟能开关(用户2026-07-18: 不用死磕攒龟能就能看放技): 对已摆的友军立即生效+新摆的也带
	battle._edit_full_energy = not battle._edit_full_energy
	for u in battle._units:
		if u.get("side", "") == "left":
			_edit_apply_full_energy(u)
	_edit_refresh_labels()
	_edit_set_status("满龟能 %s · 友军技能开局即就绪+快速回充" % ("开(可反复看放技)" if battle._edit_full_energy else "关(正常攒龟能)"))

# 让单位技能立刻就绪(skill_cd清零)并快速回充(echarge_perm提速)→ 反复看放技; 关则还原
# 让单位技能立刻就绪(skill_cd清零)并快速回充(echarge_perm提速)→ 反复看放技; 关则还原
func _edit_apply_full_energy(u: Dictionary) -> void:
	if u.get("active_skills", []).is_empty():
		return
	if battle._edit_full_energy:
		var cds: Dictionary = u.get("skill_cd", {})
		for s in u.get("active_skills", []):
			cds[str(s)] = 0.0            # 即就绪(免等满龟能)
		u["skill_cd"] = cds
		u["echarge_perm"] = maxf(float(u.get("echarge_perm", 1.0)), 4.0)   # 回充×4→放完约2-3秒又能放(反复观察)
		u["_edit_fe"] = true
	elif u.get("_edit_fe", false):
		u["echarge_perm"] = 1.0
		u.erase("_edit_fe")

func _edit_set_star(st: int) -> void:
	battle._edit_pick_star = clampi(st, 1, 3)
	_edit_refresh_labels()

func _edit_set_speed(idx: int) -> void:
	battle._edit_speed_idx = clampi(idx, 0, battle.EDIT_SPEEDS.size() - 1)
	Engine.time_scale = float(battle.EDIT_SPEEDS[battle._edit_speed_idx])
	_edit_refresh_labels()

func _edit_replay() -> void:
	if battle._edit_paused_setup.is_empty():
		_edit_set_status("还没开始过 · 先摆几个点▶开始")
		return
	_edit_back_to_edit()
	_edit_start_battle()

func _edit_refresh_labels() -> void:
	if battle._edit_btn_side != null:
		battle._edit_btn_side.text = "左队(友军)" if battle._edit_pick_side == "left" else "右队(假人)"
	if battle._edit_btn_energy != null:
		battle._edit_btn_energy.text = "满龟能:开" if battle._edit_full_energy else "满龟能:关"
		battle._edit_btn_energy.modulate = Color(1, 0.9, 0.4, 1) if battle._edit_full_energy else Color(0.55, 0.6, 0.66, 1)
	if battle._edit_lbl_hp != null:
		var kt = "会死" if battle._edit_dummy_killable else "不死"
		battle._edit_lbl_hp.text = "%d(%s)" % [int(battle._edit_dummy_hp), kt]
	for i in range(battle._edit_star_btns.size()):
		(battle._edit_star_btns[i] as Button).modulate = Color(1, 0.9, 0.4, 1) if (i + 1) == battle._edit_pick_star else Color(0.55, 0.6, 0.66, 1)
	for i in range(battle._edit_speed_btns.size()):
		(battle._edit_speed_btns[i] as Button).modulate = Color(1, 0.9, 0.4, 1) if i == battle._edit_speed_idx else Color(0.55, 0.6, 0.66, 1)

func _edit_set_status(s: String) -> void:
	if battle._edit_lbl_status != null:
		battle._edit_lbl_status.text = s

func _edit_save_setup() -> void:
	var arr: Array = []
	var lds = {}
	for s in battle._edit_paused_setup:
		var pos: Vector2 = s.get("pos", Vector2())
		arr.append({"id": str(s.get("id", "")), "side": str(s.get("side", "")), "px": pos.x, "py": pos.y, "hp": float(s.get("hp", 500.0)), "killable": bool(s.get("killable", true)), "equips": s.get("equips", []), "minion": bool(s.get("minion", false)), "role": str(s.get("role", "front")), "level": int(s.get("level", 1)), "ghost_eq": str(s.get("ghost_eq", "")), "ai": bool(s.get("ai", false)), "fe": bool(s.get("fe", false)), "hold": bool(s.get("hold", false)), "atk": float(s.get("atk", 0.0)), "plain": bool(s.get("plain", false)), "idle": bool(s.get("idle", false)), "hp_pct": float(s.get("hp_pct", 1.0)), "revive": bool(s.get("revive", false)), "res": float(s.get("res", -1.0))})
		var _id = str(s.get("id", ""))
		if GameState != null and GameState.loadouts.has(_id): lds[_id] = GameState.loadouts[_id]
	var f = FileAccess.open(SETUP_PATH, FileAccess.WRITE)
	if f != null:
		var th: String = ArenaTheme.active if ArenaTheme.MATCH_POOL.has(ArenaTheme.active) else saved_theme()
		f.store_string(JSON.stringify({"units": arr, "loadouts": lds, "theme": th})); f.close()

func _edit_load_setup() -> void:
	if not FileAccess.file_exists("user://debug_setup.json"): return
	var f = FileAccess.open("user://debug_setup.json", FileAccess.READ)
	if f == null: return
	var txt = f.get_as_text(); f.close()
	var data = JSON.parse_string(txt)
	var arr: Array = []
	if data is Array:
		arr = data
	elif data is Dictionary:
		arr = (data as Dictionary).get("units", [])
		var _lds = (data as Dictionary).get("loadouts", {})
		if _lds is Dictionary and GameState != null:
			for _k in (_lds as Dictionary).keys():
				GameState.loadouts[str(_k)] = int(_lds[_k])
	if arr.is_empty(): return
	_edit_clear()
	for s in arr:
		if not (s is Dictionary): continue
		var sd = s as Dictionary
		var el: Array = []
		var eqs = sd.get("equips", [])
		if eqs is Array:
			for e in eqs:
				if e is Dictionary: el.append(EqBombBatch.eq_entry(e, 0))   # 带上 102 地雷摆位
		battle._units.append(_edit_unit_from_setup({
			"id": str(sd.get("id", "basic")),
			"side": str(sd.get("side", "left")),
			"pos": Vector2(float(sd.get("px", 400.0)), float(sd.get("py", 400.0))),
			"hp": float(sd.get("hp", 500.0)),
			"killable": bool(sd.get("killable", false)),
			"equips": el,
			"minion": bool(sd.get("minion", false)),
			"role": str(sd.get("role", "front")),
			"level": int(sd.get("level", 1)),
			"ghost_eq": str(sd.get("ghost_eq", "")),
			"ai": bool(sd.get("ai", false)),
			"fe": bool(sd.get("fe", false)),
			"hold": bool(sd.get("hold", false)),
			"atk": float(sd.get("atk", 0.0)),
			"plain": bool(sd.get("plain", false)),
			"idle": bool(sd.get("idle", false)),
			"hp_pct": float(sd.get("hp_pct", 1.0)),   # 演示台: 开局血量比例(11-25)
		}))
	_edit_set_status("已恢复上次摆位 (%d 单位)" % battle._units.size())

func _edit_exit_to_menu() -> void:
	Engine.time_scale = 1.0
	battle.DEBUG_EDIT = false
	SceneNav.go(battle.get_tree(), "res://scenes/MainMenu.tscn")

# ============================================================================
#  DEV 自截图 (SELFSHOT=<秒>): 等战斗跑起来 + frame_post_draw 保证入帧缓冲
# ============================================================================
#  Smolder ULT fire-wave: mother dragon looms + sweeping dragonfire wave (center hottest). VFXPREVIEW=smolder.
# ============================================================================
