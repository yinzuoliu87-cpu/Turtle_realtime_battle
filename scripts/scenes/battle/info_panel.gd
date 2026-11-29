class_name InfoPanel
extends RefCounted
## 点龟详情面板 + 左右队头像框栏(等级/属性/状态/技能/装备/宝箱)
## 类内名不变;外部名加 battle.

const SkillForms = preload("res://scripts/gamedata/skill_forms.gd")
const _AxeEvo = preload("res://scripts/gamedata/axe_evolution.gd")
var battle

## 装备区那几行【局内读数】的 Label 引用(每帧刷 —— 充能/层数一直在动)。
var _info_eq_readouts: Array = []
## 上一次接管过的装备容器实例 id。面板每次打开都会新建容器 ⇒ id 变了就说明是新面板,
## 要用本文件的 `_info_equip_section` 重铺一次(见 _refresh_info_panel 里的说明)。
var _info_eq_box_iid: int = 0
## 描述框里「装备本局统计」那一块(只在打开的是装备时非 null) + 它对应的携带者/装备 id
var _eq_stats_lbl: Label = null
var _eq_stats_unit = null
var _eq_stats_eid: String = ""

const _TUT_BUFF := preload("res://scripts/systems/onboarding/tutorial_buff.gd")

func _init(b) -> void:
	battle = b

func _make_team_column(side: String) -> VBoxContainer:
	var col = VBoxContainer.new()
	col.name = "TeamPanel_" + side
	col.add_theme_constant_override("separation", 6)
	# 屏幕边缘竖直居中: 左栏贴左、右栏贴右 (用 anchor preset + 偏移)
	if side == "left":
		col.set_anchors_preset(Control.PRESET_CENTER_LEFT)
		col.position = Vector2(10, 0)
		col.grow_horizontal = Control.GROW_DIRECTION_END
	else:
		col.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
		col.position = Vector2(-10, 0)
		col.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	## ★羁绊 chips 挂成这一列的【第一个子节点】(2026-08-12): 天然跟着列的锚点走
	##   (左栏贴左 / 右栏贴右 / 竖直居中), 一个坐标都不用写死。
	##   数据是战斗算好的 `_synergy._by_side[side]`, 建列时它已经有值(apply_all 在建列之前跑)。
	col.add_child(battle._hud.make_synergy_chip_row(side))
	for u in battle._units:
		# ★按【有效阵营】分栏 —— 被驯服归顺我方的龟要出现在【我方】头像栏里。
		#   改前用原 side, 于是归顺的龟逻辑上已经是我方(不打我方/打原队/算我方存活/血条我方色),
		#   头像框却还挂在敌方栏 —— 玩家看到的"阵营"是矛盾的。
		#   ★这一栏是 spawn 时建一次、整局不重建的, 所以还要在归顺那一刻主动重建
		#   (见 trainer_system._tame_try_revive 末尾的 _build_team_panels)。
		if battle._eff_side(u) != side:
			continue
		if u.get("is_summon", false):
			continue   # 召唤体不进框栏 (只主龟)
		if u.get("is_trainer", false):
			continue   # ★U2「移除掉训龟大师的信息栏」: 它没有血量, 头像栏里那一格只剩一条恒满的假血条
		if is_egg_unit(u):
			continue   # ★2026-10-05 用户:「龟蛋和训龟大师的信息栏都去掉了吗」—— 当时只去了大师。蛋血已在顶部 PK 条下的副条
			#   (`battle_hud._pk_egg_row`, 双方蛋血对比)和蛋自己头顶的血条上, 这一格是重复信息; 蛋没有技能/装备可看。
		var frame = battle._hud._make_team_frame(u)
		col.add_child(frame)
	# 居中: VBox 内容会从 anchor 点往下排; 让它真正竖直居中需把它整体上移半高 → 用 pivot 不便,
	#   改用一个外层 wrapper 也可, 但框少(1-3)时贴边竖直居中已够好 (CENTER_LEFT/RIGHT anchor=屏幕中线).
	return col

## 龟蛋的判据(唯一一处): 单位字典上的标记是 `_isEgg`(spawn 时写), **不是** `egg`(那是 spawn spec 的键,
##   单位上没有 —— battle_hud.gd 头注记过一次按 `egg` 排除而全部落空的事)。门禁 verify_replay_controls 读它。
static func is_egg_unit(u: Dictionary) -> bool:
	return bool(u.get("_isEgg", false))

# 单个头像框: 头像 + 名 + 等级牌 + 迷你血条; 整框可点 → 弹详情面板.
# ----------------------------------------------------------------------------
#  2) 每帧刷头像框 (HP 条宽 / 死亡变暗 / 选中高亮)
# ----------------------------------------------------------------------------
func _update_team_panels() -> void:
	for u in battle._units:
		var fr = u.get("panel_frame", null)
		if fr == null or not is_instance_valid(fr):
			continue
		## 072 礼盒形态进出 ⇒ 头像跟着换(读单位字段 _cake_box: 看直播的播放端不跑 sim 也一样)
		var pp = u.get("panel_portrait", null)
		if pp != null and is_instance_valid(pp) and bool(u.get("_cake_box", false)) != bool(u.get("_panel_portrait_box", false)):
			u["_panel_portrait_box"] = bool(u.get("_cake_box", false))
			(pp as TextureRect).texture = battle._hud.unit_portrait(u)
		var plb = u.get("panel_lv_badge", null)   # 面板等级框也随036临时等级跳
		if plb != null and is_instance_valid(plb) and plb.get_child_count() > 0:
			(plb.get_child(0) as Label).text = str(battle._effective_level(u))
		var fill = u.get("panel_hp_fill", null)
		if fill != null and is_instance_valid(fill):
			var maxhp: float = maxf(1.0, float(u.get("maxHp", 1.0)))
			var ratio: float = clampf(float(u.get("hp", 0.0)) / maxhp, 0.0, 1.0)
			## ★★满血也填不满(2026-08-19 实拍量出来的)。
			##   `_PANEL_HP_W`(80) 只是槽底 ColorRect 的 **custom_minimum_size**;
			##   槽在 VBox 里是 SIZE_FILL, 真实宽度由头像框宽度反推 —— 实测 **90px**
			##   (框 152 − 内边距 12 − 头像 44 − 间距 6)。拿常量 80 当分母去画填充,
			##   满血的龟画出来只有 80/90 = **88.9%**, 右端永远空 10px。
			##   ⇒ 分母必须是槽【当前的真实宽度】; 常量只当兜底(建框那一帧槽还没排版)。
			##   ★装备格数一变框就变宽(3 格 152 / 4 格 200), 所以这个数不能写死。
			## ★11-05 改写锚点比例(battle_hud 建框处): 宽度由排版跟着槽宽走, 槽在同一帧里变宽也不会画短(Issue #7)
			fill.anchor_right = ratio
			fill.offset_right = 0.0
			# 血色随比例 (绿→黄→红)
			if ratio > 0.5:
				fill.color = Color("#4ade80")
			elif ratio > 0.25:
				fill.color = Color("#ffce4d")
			else:
				fill.color = Color("#ff5a5a")
		var alive: bool = bool(u.get("alive", true))
		fr.modulate = Color(1, 1, 1, 1) if alive else Color(0.45, 0.45, 0.5, 0.75)
		# 选中高亮: 边框加粗 + 提亮 (改 stylebox border)
		var sb = u.get("panel_stylebox", null)
		if sb != null and sb is StyleBoxFlat:
			var selected: bool = (battle._selected_unit != null and is_same(u, battle._selected_unit))
			(sb as StyleBoxFlat).set_border_width_all(3 if selected else 2)
			# ★★用【有效阵营】—— 这一行是【每帧】跑的, 会把 _make_team_frame 建框时设对的
			#   颜色又刷回原阵营色。实拍抓到: 归顺的石头龟框已经挪进我方栏, 边框却还是敌方红,
			#   左栏里就它一个红框。
			#   ★这是同一形状的第三次(前两次: _dl_side_alive 手写阵营判断、_make_team_column 按原 side)
			#     —— "同一个语义在两处各写各的", 而【每帧重刷的那一处】总是赢。
			var base_accent = Color("#3fa9ff") if battle._eff_side(u) == ReplayRecorder.my_side(battle) else Color("#ff5a5a")   # 我方蓝 / 对方红(看的人是 B ⇒ 右是我方)
			(sb as StyleBoxFlat).border_color = (Color("#ffd93d") if selected else base_accent)
		for cb in u.get("panel_charge_bars", []):   # 装备格充能进度条
			var cf = cb.get("fill", null)
			if cf == null or not is_instance_valid(cf): continue
			if bool(cb.get("cd", false)):   # 周期件: 下一次还要多久(EqCountdown)
				SkillText.class_script("EqCountdown").paint(cb["bg"], cf, u, str(cb["iid"]), false)
				continue
			var cstt = u.get("eq_state", {}).get(str(cb["iid"]), {})
			var cfrac: float = clampf(float(cstt.get(str(cb["key"]), 0.0)) / float(cb["cap"]), 0.0, 1.0)
			cf.size = Vector2(44.0 * cfrac, 4)
			if str(cb.get("act", "")) != "":
				cf.color = Color(EquipReadouts.ACTIVE_COLOR) if bool(cstt.get(str(cb["act"]), false)) else cb["col"]
		for cl in u.get("panel_count_labels", []):   # 装备格右下角层数徽章
			var clb = cl.get("lbl", null)
			if clb == null or not is_instance_valid(clb): continue
			var lstt = u.get("eq_state", {}).get(str(cl["iid"]), {})
			clb.text = str(int(lstt.get(str(cl["key"]), 0)))
	# ★详情面板的动态部件也在这刷 —— 这里已经是每帧调用、且 battle._selected_unit 可用,
	#   不必另开 Timer(用户 2026-07-21:「面板里所有的数值需要实时变化」)。
	_refresh_info_panel()

# ----------------------------------------------------------------------------
#  3) 详情面板 (居中, detail_panel_frame 斜面边框) — 等级/属性/被动/技能/装备
# ----------------------------------------------------------------------------
## 详情面板动态部件每帧刷新(HP条/龟能条/属性行)。挂在 _update_team_panels 尾部。
## ★只改已存在节点的 text/value, 不重建 —— 重建会打断 ScrollContainer 滚动位置且每帧分配节点。
## ★属性行数会变(某属性从 0 变非 0 时会多出一行), 行数一变就整块重建面板, 否则引用会错位。
func _refresh_info_panel() -> void:
	if battle._info_panel == null or not is_instance_valid(battle._info_panel):
		return
	var u = battle._selected_unit
	if u == null or not (u is Dictionary):
		return
	var ud: Dictionary = u
	## 072 礼盒形态进出: 头像与技能格整块换, 直接重开面板
	if bool(ud.get("_cake_box", false)) != bool(battle.get_meta("_info_cake_box", false)):
		battle.set_meta("_info_cake_box", bool(ud.get("_cake_box", false)))
		battle._hud._show_unit_info_panel(ud)
		return
	# HP 条
	if battle._info_hp_bar != null and is_instance_valid(battle._info_hp_bar):
		var mx: float = maxf(1.0, float(ud.get("maxHp", 1.0)))
		battle._info_hp_bar.max_value = mx
		battle._info_hp_bar.value = clampf(float(ud.get("hp", 0.0)), 0.0, mx)
	if battle._info_hp_lbl != null and is_instance_valid(battle._info_hp_lbl):
		battle._info_hp_lbl.text = Lang.t("生命  %d / %d") % [int(ud.get("hp", 0)), int(ud.get("maxHp", 0))]
	## 资源条(龟能 + 专属) —— 每帧按下标对位改数, 不重建节点。
	## ★条目数会变(储能从 0 变非 0、宝箱开完第 5 箱就没有下一箱了) ⇒ 数量对不上就整块重建,
	##   否则引用错位会把"星能"的数写进"怒气"那条(属性行那边踩过同一个坑, 见下面几行)。
	var _rr: Array = battle._hud._info_res_rows
	var _rb: Array = _resource_bars(ud)
	if _rr.size() != _rb.size():
		battle._hud._show_unit_info_panel(ud)
		return
	for _i in range(_rb.size()):
		var _row: Dictionary = _rr[_i]
		var _d: Dictionary = _rb[_i]
		var _bar = _row.get("bar")
		if _bar != null and is_instance_valid(_bar):
			_bar.max_value = maxf(1.0, float(_d.get("cap", 1.0)))
			_bar.value = clampf(float(_d.get("cur", 0.0)), 0.0, _bar.max_value)
		var _vl = _row.get("val")
		if _vl != null and is_instance_valid(_vl):
			_vl.text = _res_value_text(_d)
		var _hl = _row.get("hint")
		if _hl != null and is_instance_valid(_hl):
			_hl.text = str(_d.get("hint", ""))
	# 属性行
	## ★只比【常驻的主要 8 项】—— 次要 11 项 2026-08-16 搬进了点开的浮层, 不在常驻 Label 里。
	##   拿 19 去比 8 会永远判"行数变了"⇒ 每帧整块重建 ⇒ 面板每帧从屏外重新滑入, 永远到不了位。
	##   实测症状: 面板 x 从 1252 越飘越远到 1304(每次重建都 offset += PW+40 再滑)。
	##   ⚠ 这个 bug 【门禁一条都没红】—— 因为门禁是直接调 _show_unit_info_panel 再同步断言,
	##     不跑"连续多帧刷新"那条路。是截图看不到面板才发现的。
	## ★2026-10-06: 19 格固定(4×5), 条数不会变 ⇒ 只按下标改字和颜色。
	var rows: Array = _info_stat_tiles(ud)
	for i in range(mini(rows.size(), battle._info_stat_labels.size())):
		var lb = battle._info_stat_labels[i]
		if lb == null or not is_instance_valid(lb):
			continue
		var txt = str((rows[i] as Array)[2])
		if lb.text != txt:
			lb.text = txt
			lb.add_theme_color_override("font_color", (rows[i] as Array)[3])
	## 属性小卡开着时, 卡上那个数也跟着走。
	if _card != null and _card.key.begins_with("st:"):
		var _si: int = int(_card.key.substr(3))
		var _sl: Array = _card.live.get("stat_lbls", [])
		if _si < rows.size() and not _sl.is_empty() and is_instance_valid(_sl[0]):
			(_sl[0] as Label).text = str((rows[_si] as Array)[2])
	# ★技能/被动描述里的伤害数值也要跟着属性变(用户 2026-07-21:「下面的技能伤害数值」)。
	#   模板里的 {N:0.7*ATK} 按【当前】ATK 重算 —— 吃了增伤/破防 buff 后数字会跟着动。
	#
	# ★★2026-09-28 查实: 这一段【原来整段是死的】。探针走真入口(`_damage._buff` 给 atk +100%)
	#   把 ATK 40→80, 屏幕上那句「造成 40 物理伤害」一个字都没动。两条互相独立的死因:
	#     ① `_info_skill_lbls` 全仓【唯一】的 append 写的是 `"lbl": null`(见 _info_skill_bar),
	#        于是下面这个循环【每一条都在第一行 continue】—— 赋值那行一次都没到过。
	#     ② 被动那块读的 `battle._info_passive_lbl` / `battle._info_passive_tpl`
	#        **全仓零写入点**(tools/write_orphan_audit.py 把它们判成孤儿字段)。
	#   ★被动【不需要单独一块】: `_skill_bar_entries` 产出的第一条就是被动(带它自己的 tpl/sk),
	#     所以它本来就在下面这个循环里。那两个字段是上一代"一行一条描述"布局的残留,
	#     已连 RealtimeBattle3DScene 里的声明一起删 —— 接一个没人用的东西和留死代码一样糟。
	#   ⇒ 修法: 描述框那个 RichTextLabel 由 `_show_detail` 登记回来(那里是全仓唯一知道
	#     "当前描述框是哪个节点"的地方); 这里照旧【只改文字、不重建节点】。
	for ent in battle._info_skill_lbls:
		var slb = (ent as Dictionary).get("lbl", null)
		if slb == null or not is_instance_valid(slb):
			continue
		## ★空串不写回 —— 小将那条分支没有模板(tpl 空 · sk 空), 它的描述是 MinionCodex 的
		##   静态文案, 拿现算的空串盖上去等于把描述框清空。
		var stxt := _skill_body_text(ud, (ent as Dictionary).get("sk", {}),
			str((ent as Dictionary).get("tpl", "")))
		if stxt != "" and str(slb.text) != stxt:
			slb.text = stxt
		## 底部公式行同一刻重算(见 _open_skill_card 里登记 tbl 的说明); 行数对不上(条目变了)就不动, 下次开卡重建。
		var tbl: Array = (ent as Dictionary).get("tbl", [])
		if not tbl.is_empty():
			var brows: Array = _skill_breakdown(ud, (ent as Dictionary).get("bsk", {}), str((ent as Dictionary).get("src", "")))
			if brows.size() == tbl.size():
				for ri in range(tbl.size()):
					var tl = tbl[ri]
					if is_instance_valid(tl) and str(tl.text) != str(brows[ri][0]):
						tl.text = str(brows[ri][0])
	# ★状态 chips: 签名变了才整块重建(条目数会变, 改不了单个 Label)
	if battle._info_status_box != null and is_instance_valid(battle._info_status_box):
		var sig = _status_sig_own(ud)
		if sig != battle._info_status_sig:
			battle._info_status_sig = sig
			## ★★必须 remove_child 之后再 queue_free —— queue_free 是【延迟到帧末】的,
			##   光 queue_free 的话旧 chips 这一帧还挂在树上, 于是新旧两组同时渲染
			##   (实测: 熔岩变身后"常态"和"火山形态"两个 chip 一起在, 而且旧的排在前面)。
			##   这和 battle_hud 重建头像栏时踩过的是同一个坑。
			for ch in battle._info_status_box.get_children():
				battle._info_status_box.remove_child(ch)
				ch.queue_free()
			_info_status_chips(battle._info_status_box, ud)
	# ★装备区: 星级/件数变了才重建(财神招财临时升星、宝箱龟开出新装备)
	## ★★2026-08-16: 首建与刷新【走同一个函数】(_info_equip_slots)。
	##   之前是两条路各建各的 —— 首建走 battle._fill_equip_section(只有名字+星级),
	##   刷新走本文件的 _info_equip_section(带充能), 于是开面板后一帧样式会跳一下。
	##   我这轮把首建改成新的三槽后, 刷新那条【还在调旧的】, 直接把新槽覆盖回旧列表 ——
	##   截图当场抓到。⇒ 两条路收成一个函数, 不留第二份。
	if battle._info_equip_box != null and is_instance_valid(battle._info_equip_box):
		var esig = battle._equip_signature(ud)
		var fresh: bool = battle._info_equip_box.get_instance_id() != _info_eq_box_iid
		if fresh or esig != battle._info_equip_sig:
			_info_eq_box_iid = battle._info_equip_box.get_instance_id()
			battle._info_equip_sig = esig
			for ch in battle._info_equip_box.get_children():
				battle._info_equip_box.remove_child(ch)
				ch.queue_free()
			_info_equip_slots(battle._info_equip_box, ud)
		else:
			## 充能/层数每帧都在动 —— 只改文字, 不重建节点。
			for ent2 in _info_eq_readouts:
				var ebar = (ent2 as Dictionary).get("bar", null)
				if ebar != null:
					if is_instance_valid(ebar):
						if bool((ent2 as Dictionary).get("chg", false)):
							paint_charge(ebar, ud, str((ent2 as Dictionary)["eid"]), str((ent2 as Dictionary).get("ck", "")))
						else:
							SkillText.class_script("EqCountdown").paint((ent2 as Dictionary)["bg"], ebar, ud, str((ent2 as Dictionary).get("ck", "")))
					continue
				var elb = (ent2 as Dictionary).get("lbl", null)
				if elb == null or not is_instance_valid(elb):
					continue
				var etx := _equip_readout_text(ud, str((ent2 as Dictionary).get("eid", "")), str((ent2 as Dictionary).get("ck", "")))
				if elb.text != etx:
					elb.text = etx
	_refresh_eq_stats()


# 面板内非按钮控件设 IGNORE → 触摸透传到 ScrollContainer(手机可竖滑·2026-07-18); 关闭按钮(Button)保留可点
#
# ★★2026-08-16 修一个【把交互全部打死】的 bug:
#   这个函数原来"除了 Button 一律 IGNORE"。而 2026-08-16 面板重做之后, 可点的东西
#   【一个 Button 都没有】—— 技能三槽 / 装备三槽 / 更多属性 / 战利品 全是
#   `PanelContainer + gui_input`(为了长得像槽而不是网页按钮)。
#   ⇒ 它们建好时设的 MOUSE_FILTER_STOP 在这里被【无差别抹成 IGNORE】,
#     用户点名要的「这些图标点击出现描述」「装备也是点击出现描述框」是死的:
#     点上去什么都不会发生, 而代码里 _show_detail 写得好好的。
#   ★探针数字: 面板里 266 个 PanelContainer, 可点的(filter=STOP)只有【最外层面板 1 个】。
#   ★这正是 memory fb-verify-must-run-the-real-path 那一条 —— 门禁断言过
#     "_show_detail 存在""点开会显示描述", 但【没有一条走真实点击分派】,
#     所以死路被门禁保护着。
#   ⇒ 判据改成:【自己接了 gui_input 的控件不动它】, 其余照旧透传。
func _info_passthrough(node: Node) -> void:
	for c in node.get_children():
		if c is Button:
			continue
		if c is Control and not (c as Control).gui_input.get_connections().is_empty():
			_info_passthrough(c)   # 它自己要吃点击, 但它的孩子还是要透传
			continue
		if c is Control:
			(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_info_passthrough(c)

## 第二行【资源区】—— 把 `_resource_bars()` 那张表画成一排条(2026-08-16)。
##
## 每条两层:
##   上层 = [名] ……… [当前/上限]   ← 名左对齐、数右对齐, 数值成列好比
##   下层 = 一条 8px 的细条 + 右边一句结论("攒满变火山" / "2.3秒后结算: 回血47·伤害47")
## ★结论那句是【条自己带的】, 不套统一模板 —— 泡泡是定时结算型, 永远不会"满了触发",
##   套"满了会…"就是在承诺一件不会发生的事(见 _resource_bars 的注释)。
## ★纯代码画: 深底 + 1px 边 + 填充。不做贴图 —— 条长随面板宽变, 九宫格反而僵,
##   而且用户 2026-08-16 明确"不要复用、不需要海底装饰"。
##
## 返回 [{bar, val_lbl, hint_lbl, name}] 供每帧刷新按下标对位改数, 不重建节点。
## 资源条那一行印什么字 —— 【建的时候和每帧刷新的时候都调这一个】。
##
## ★由来 2026-08-16(实拍抓到): 建条时写的是"无上限就只印数字", 刷新时写的是死的 `%d / %d`
##   ⇒ 面板一开是对的「37」, 下一帧就被刷成「37 / 0」。金币【本来就没有上限】,
##   硬编一个分母 0 出来是骗人(memory fb-hand-rolled-copies-drift: 手抄的副本必然落后)。
##   ⚠ 这是我第二次在同一个面板上踩"建一套/刷一套" —— 装备槽那次也是实拍才发现。
##   ⇒ 这次不是把两边改成一样, 是让两边【只剩一个出处】, 想漂也没得漂。
func _res_value_text(r: Dictionary) -> String:
	var cap: float = float(r.get("cap", 0.0))
	if cap <= 0.0:
		return "%d" % int(r.get("cur", 0.0))
	## ★2026-10-06(用户「上面这么多空隙你不管吗」): 有上限的条一律【字压在条里】(与血条同构),
	##   名字也压进去 ——「怒气 30 / 100」不再单独占一行标题。
	return "%s  %d / %d" % [str(r.get("name", "")), int(r.get("cur", 0.0)), int(cap)]


## 这一条资源要不要画成【字压条里】的单行(有上限 + 没有结论句)。建条与刷新共用这一个判据。
static func _res_inline(r: Dictionary) -> bool:
	return bool(r.get("inline", false)) or (float(r.get("cap", 0.0)) > 0.0 and str(r.get("hint", "")) == "")


## 条的【填充】统一做出液面分层: 主体压暗一档 + 顶部 3px 亮带 = 光打在液面上。
##
## ★为什么抽成函数: v0.19.203 我只给 `_info_bar`(生命/龟能)做了, **漏了资源条**
##   —— 于是同一块面板里, 上面两条有液面、下面泡泡条是纯色平填。
##   写第二遍就会漏第三处, 所以做成唯一出处(memory: 手抄的副本必然落后)。
## ⚠ `StyleBoxFlat` 只有一个 border_color, 做不了"上亮下暗"两色 ⇒ 只做上亮;
##   下方的暗由条框自己那道下沿给。
## ★亮暗从 `col` **算**出来不写死 —— 血条绿/龟能黄/怒气橙/星能紫/储能黄/泡泡蓝
##   六种颜色走同一条路径, 写死等于给其中一种调好、其余全错。
## ★★`static`(2026-09-28): 战中【战报】浮层的分段条也要这层液面, 而它是另一个类
##   (`DmgStatsPanel`)。改成静态就能 `InfoPanel._bar_fill_skin(...)` 直接借用 ——
##   而不是在那边照抄三行(memory `fb-hand-rolled-copies-drift`: 抄一次永远落后一次)。
##   本函数一个字没改, 只是把"谁能调它"放宽; 本文件里 4 处旧调用一字不动照样成立。
static func _bar_fill_skin(sb: StyleBoxFlat, col: Color) -> void:
	sb.bg_color = col.darkened(0.16)
	sb.border_width_top = 3
	sb.border_color = col.lightened(0.22)


func _info_resource_row(parent: Control, r: Dictionary) -> Dictionary:
	## ★inline 形态: 条上压一行字, 没有单独的名字标签也没有结论行 —— 与血条同构。
	if _res_inline(r):
		var hold = Control.new()
		hold.custom_minimum_size = Vector2(0, 22)
		hold.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		parent.add_child(hold)
		## ★框单独一层 NinePatchRect, 进度条【内缩 6px】画在框里面。
		##   第 2 轮实拍: 直接把框当 ProgressBar 的 background, 矩形填充会从胶囊框两端顶出来。
		##   框归框、填充归填充, 才不会打架。
		var ifr := _bar_frame(hold, "insp-bar.png")
		var ipb = ProgressBar.new()
		ipb.set_anchors_preset(Control.PRESET_FULL_RECT)
		ipb.offset_left = 6.0; ipb.offset_right = -6.0
		ipb.offset_top = 5.0; ipb.offset_bottom = -5.0
		ipb.min_value = 0.0; ipb.max_value = maxf(1.0, float(r.get("cap", 1.0)))
		ipb.value = clampf(float(r.get("cur", 0.0)), 0.0, ipb.max_value)
		ipb.show_percentage = false
		var ibg = StyleBoxFlat.new(); ibg.bg_color = Color("#0b1220")
		ibg.set_border_width_all(1); ibg.border_color = Color("#243247"); ibg.set_corner_radius_all(0)
		var ifl = StyleBoxFlat.new(); ifl.bg_color = r.get("color", Color.WHITE); ifl.set_corner_radius_all(0)
		_bar_fill_skin(ifl, r.get("color", Color.WHITE))
		ibg.bg_color = Color(0, 0, 0, 0.55) if ifr != null else ibg.bg_color
		ibg.set_border_width_all(0 if ifr != null else 1)
		ipb.add_theme_stylebox_override("background", ibg)
		ipb.add_theme_stylebox_override("fill", ifl)
		ipb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hold.add_child(ipb)
		var ivl = Label.new()
		ivl.text = _res_value_text(r)
		ivl.set_anchors_preset(Control.PRESET_FULL_RECT)
		ivl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ivl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		ivl.add_theme_font_size_override("font_size", UIPalette.F_SUB)
		ivl.add_theme_color_override("font_color", Color("#ffffff"))
		ivl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1)); ivl.add_theme_constant_override("outline_size", 4)
		ivl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hold.add_child(ivl)
		return {"bar": ipb, "val": ivl, "hint": null, "name": str(r.get("name", ""))}

	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(box)

	var top = HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	box.add_child(top)
	var nm = Label.new(); nm.text = str(r.get("name", ""))
	## ★12 不是 13: 同一条资源行里的【名】与【值】要和龟能条内那份(12)同号 ——
	##   实测面板里「30 / 100」是 13、隔 20 像素的「63 / 115」是 12, 同一类信息两个号。
	nm.add_theme_font_size_override("font_size", UIPalette.F_SUB)
	nm.add_theme_color_override("font_color", r.get("color", Color.WHITE))
	top.add_child(nm)
	var sp = Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	var no_cap: bool = float(r.get("cap", 0.0)) <= 0.0   # 没有上限的资源(金币)只显数字, 不画条
	var vl = Label.new()
	vl.text = _res_value_text(r)
	vl.add_theme_font_size_override("font_size", UIPalette.F_SUB)
	vl.add_theme_color_override("font_color", Color("#e8f2ff"))
	top.add_child(vl)

	var bhold = Control.new()
	## ⚠★14 → 20(2026-08-17): 这一行**调了 `_bar_frame`, 但框根本渲染不出来** ——
	##   条框九宫格上下边距 7+7 = 14, 正好等于这里的高度 ⇒ 中段一行不剩, 框被压没。
	##   实拍泡泡龟才看见: 生命/龟能有金属框, 而专属资源条是**裸的色块压黑底**,
	##   正是用户「血条龟能条都跟网页一样」那条抱怨, 只是发生在一行我一直没看见的地方
	##   (它一直没被渲染: 门禁/探针/截图工装三处都喂错了字段名, 这一行从没建出来过)。
	##   ★同一个坑今晚第二次: **九宫格源图的边距之和必须小于目标高度**(头像框那次是 32→56)。
	bhold.custom_minimum_size = Vector2(0, 0 if no_cap else 16)
	bhold.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bhold.visible = not no_cap
	box.add_child(bhold)
	var bfr := _bar_frame(bhold, "insp-bar.png")
	var pb = ProgressBar.new()
	pb.visible = not no_cap
	pb.set_anchors_preset(Control.PRESET_FULL_RECT)
	pb.offset_left = 5.0; pb.offset_right = -5.0
	pb.offset_top = 4.0; pb.offset_bottom = -4.0
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.min_value = 0.0; pb.max_value = maxf(1.0, float(r.get("cap", 1.0)))
	pb.value = clampf(float(r.get("cur", 0.0)), 0.0, pb.max_value)
	pb.show_percentage = false
	var bgsb = StyleBoxFlat.new(); bgsb.bg_color = Color("#0b1220")
	bgsb.set_border_width_all(1); bgsb.border_color = Color("#243247"); bgsb.set_corner_radius_all(0)
	var flsb = StyleBoxFlat.new(); flsb.bg_color = r.get("color", Color.WHITE); flsb.set_corner_radius_all(0)
	_bar_fill_skin(flsb, r.get("color", Color.WHITE))
	bgsb.bg_color = Color(0, 0, 0, 0.55) if bfr != null else bgsb.bg_color
	bgsb.set_border_width_all(0 if bfr != null else 1)
	pb.add_theme_stylebox_override("background", bgsb)
	pb.add_theme_stylebox_override("fill", flsb)
	pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bhold.add_child(pb)

	## hint 为空就不建 —— 建一个空 Label 会白占约 14px, 面板里最缺的就是高度。
	if str(r.get("hint", "")) == "":
		return {"bar": pb, "val": vl, "hint": null, "name": str(r.get("name", ""))}
	var hl = Label.new(); hl.text = str(r.get("hint", ""))
	## ★★给它一个固定节点名 `ResHint`(2026-09-28)。
	##   由来: `verify_info_panel_fits` 那条「结论句不许被挤成 1px」的判据原来是
	##   **抄这四句话的字面量**找它们(`find("释放:")` / `find("秒后结算")` / …) ——
	##   于是今天改文案时那条判据当场变成空检查(0 条命中也算绿, 它没有分母)。
	##   有了节点名, 判据改成"所有结论句都得有宽度", 既不随文案漂, 覆盖面还从 4 句变成全部。
	##   ⚠ 同父下不会重名(每条资源各有自己的 `top`), 所以 Godot 不会把它改成 `ResHint2`。
	hl.name = "ResHint"
	hl.add_theme_font_size_override("font_size", UIPalette.F_SUB)
	hl.add_theme_color_override("font_color", Color("#8fa2b5"))
	hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hl.autowrap_mode = TextServer.AUTOWRAP_OFF
	## ★★不许 clip_text —— 它会把 Label 的【最小宽度压成 1px】, 而这一行里有一个
	##   EXPAND_FILL 的弹簧, 于是结论那句被挤成 1px 宽:【字还在, 但一个像素都看不见】。
	##   实拍量到 `Label [1006,179 1x17] 攒满变火山形态` 才发现 —— 我以为我"把它并进了名字行",
	##   实际是把它挤没了(memory fb-write-without-reader-and-fake-gates: 写了没人读/看不见)。
	hl.clip_text = false
	hl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	## ★★结论那句【跟在名字后面】, 不再独占一行(2026-08-16)。
	##   原来一条资源占三行: 名+值 / 条 / 结论。结论行 17px × 每条资源, 而面板最缺的就是高度
	##   (宝箱龟 657px 塞 628px 的视口)。并进第一行之后一条资源省 17px, 读起来也少一次换行。
	##   ★不是删掉它 —— 「攒满变火山形态」这类是玩家推不出来的机制, 必须留(2026-08-16 的判断没变)。
	top.add_child(hl)
	top.move_child(hl, 1)
	return {"bar": pb, "val": vl, "hint": hl, "name": str(r.get("name", ""))}


# 面板内一条进度条(HP/龟能): 深底+彩色填充+居中文字覆盖
func _info_bar(parent: Control, cur: float, mx: float, fill_col: Color, label: String) -> Array:
	var holder = Control.new()
	holder.custom_minimum_size = Vector2(0, 22)
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(holder)
	var hfr := _bar_frame(holder, "insp-bar.png")
	var pb = ProgressBar.new()
	pb.set_anchors_preset(Control.PRESET_FULL_RECT)
	pb.offset_left = 6.0; pb.offset_right = -6.0
	pb.offset_top = 5.0; pb.offset_bottom = -5.0
	pb.min_value = 0.0; pb.max_value = maxf(1.0, mx); pb.value = clampf(cur, 0.0, mx)
	pb.show_percentage = false
	var bgsb = StyleBoxFlat.new(); bgsb.bg_color = Color("#0b1220"); bgsb.set_corner_radius_all(0)   # 直角(同上)
	bgsb.set_border_width_all(1); bgsb.border_color = Color("#243247")
	var flsb = StyleBoxFlat.new(); flsb.bg_color = fill_col; flsb.set_corner_radius_all(0)
	## ★★2026-08-17 给【填充本身】做出液面分层。
	##   由来: 框换成真凹槽之后再看, 剩下的网页味就在瓤上 —— 填充是**一整块纯色**,
	##   和 `<div style="background:#4caf50">` 一模一样。框对了、瓤没对, 整条还是像进度条。
	##   做法: 主体压暗一档 + 顶部 3px 亮带 = 光打在液面上的样子。
	##   ⚠ `StyleBoxFlat` **只有一个 border_color**, 做不了"上亮下暗"两色 ——
	##     所以只做上亮; 下方的暗是条框自己那道下沿给的(它本来就画在填充下面)。
	##   ★颜色从 `fill_col` 算出来, 不写死: 血条绿/龟能黄/各种资源色都走这一条路径,
	##     写死就等于给其中一种调好、其余全错。
	_bar_fill_skin(flsb, fill_col)
	## ★血条底也走九宫格像素框(用户:「血条，龟能条都跟网页一样」)。
	bgsb.bg_color = Color(0, 0, 0, 0.55) if hfr != null else bgsb.bg_color
	bgsb.set_border_width_all(0 if hfr != null else 1)
	pb.add_theme_stylebox_override("background", bgsb)
	pb.add_theme_stylebox_override("fill", flsb)
	pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(pb)
	var lb = Label.new(); lb.text = label; lb.set_anchors_preset(Control.PRESET_FULL_RECT)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", UIPalette.F_SUB); lb.add_theme_color_override("font_color", Color("#ffffff"))
	lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1)); lb.add_theme_constant_override("outline_size", 4)   # 字压在亮色填充上要描边(2026-10-06 实拍黄条上读不清)
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(lb)
	return [pb, lb]   # ★返回 [进度条, 文本] 供每帧刷新(见 _refresh_info_panel)

# 属性格 (图标+值), 放进 GridContainer; icon_tex 非空→用真图标(Phaser stats/*·2026-07-18), 否则留空占位
## ── 详情面板的动态部件引用(每帧刷新用; 面板重建时全部重置) ──
## ★用户 2026-07-21:「面板里所有的数值需要实时变化, 比如血条, 移速攻速, 下面的技能伤害数值」。
##   原实现是【一次性快照, 从不刷新】(源码里作者自己写了这句), 于是开着面板时
##   掉血/加buff/减速 全看不出来。现在把动态部件的节点引用存下来, 每帧改它们的文本/值,
##   而不是整块重建(重建会打断滚动位置 + 每帧分配节点)。
## 属性【主要 8 项】—— 输出 / 暴击 / 生存 / 机动 四对, 每行一对同族。
##
## ★为什么是这 8 项(用户 2026-08-16 定): 玩家心智里的"主要属性"就是输出·生存·机动,
##   不是我一开始按"战斗中会不会变"划的那套(那把增伤/减伤划进了主要, 用户当场否掉)。
## ★印证: assets/sprites/stats/ 里正好有这 8 张图标(atk/aspd/crit/crit-dmg/def/mr/move/range),
##   其中 crit-dmg 一直躺着没接线 —— 美术当初配的就是这一套核心属性。
func _info_stat_rows_main(u: Dictionary) -> Array:
	var sic := "res://assets/sprites/stats/"
	var W := Color("#d6e4f0")
	## ★石头龟叠出来的护甲标在护甲这一行后面 —— 它是【累计增量】不是"攒满触发"型资源。
	var def_now: int = _ti(u.get("def", 0))
	var def_gain: int = int(round(float(u.get("def", 0.0)) - float(u.get("stone_init_def", u.get("def", 0.0)))))
	var def_txt: String = Lang.t("护甲 %d") % def_now
	if def_gain > 0:
		def_txt += " (+%d)" % def_gain
	## ★增伤/减伤非 0 时标色 —— 不为 0 就说明此刻正被强化或削弱, 得能一眼扫到。
	var amp: float = float(u.get("damage_amp", 0.0))
	var dr: float = minf(float(u.get("damage_reduction", 0.0)), DamageMath.DR_CAP)   # 显示的是真实生效值(封顶 90%)
	return [
		[sic + "atk-icon.png",   Lang.t("攻击 %d") % int(u.get("atk", 0)),                 Color("#ff9d8a")],
		## ★★2026-09-28「次/秒」→「每秒 N 下」(用户点名的工程单位)。
		##   `X/Y` 是规格表里写单位的写法(m/s、次/秒), 玩家嘴里说的是"每秒打几下"。
		##   ★前缀「攻速」**不许动**: `verify_aspd_panel_live.gd:44` / `verify_info_panel_stats.gd:40`
		##     都靠 `begins_with("攻速")` 把这一行从属性表里挑出来(分母断言)。
		##   ★数字部分仍走 `_fmt_num(aspd_mult / atk_interval)` 一字未动 ——
		##     `verify_aspd_panel_live` ③ 那条「面板的次/秒 × 战斗真实冷却 = 1」验的是这个表达式。
		## ⚠★★登记在案的缺口: **图鉴那边还写着「次/秒」**
		##   (`scripts/scenes/codex/detail_views.gd:223` 的 `"unit": "次/秒"`)。
		##   那个文件不在本轮地盘, 而且它的文案进了 `tests/golden/gd_text_snapshot.txt` 快照
		##   (改词要连快照一起过) ⇒ 交主会话一并改, **别当成"已经统一了"**。
		##   两处印的**数和含义完全一致**(都是每秒攻击次数), 差的只是单位那几个字 ——
		##   与 2026-08-10 那次「面板印间隔 / 图鉴印速率」的语义分叉不是一回事, 但仍是
		##   "同一件事两种写法", 该收。
		[sic + "aspd-icon.png",  Lang.t("攻速 每秒 %s 次") % battle._fmt_num(battle.aspd_mult(u) / maxf(0.001, float(u.get("atk_interval", 1.0)))), W],
		[sic + "crit-icon.png",  "暴击 " + _pct(minf(float(u.get("crit", 0.0)), 1.0)), W],
		[sic + "dmg-amp-icon.png", "增伤 " + _pct(amp), Color("#ff7a7a") if amp > 0.0005 else Color("#7a8694")],
		[sic + "def-icon.png",   def_txt,                                          W],
		[sic + "mr-icon.png",    Lang.t("魔抗 %d") % int(u.get("mr", 0)),                  Color("#9bdcff")],
		[sic + "dmg-red-icon.png", "减伤 " + _pct(dr),  Color("#9bdcff") if dr > 0.0005 else Color("#7a8694")],
		[sic + "range-icon.png", Lang.t("射程 %d") % int(round(battle._eff_range(u))),     W],
	]

## 属性【次要 11 项】—— 基本是装备/羁绊给的固定值, 开局定了就不动。小字排。
## ★一项都不删(用户 2026-07-21「全都要显示啊」) —— 变的只是字号和分组, 不是可见性。
## ★增伤/减伤非 0 时标色: 不为 0 就说明此刻正被强化或削弱, 得能一眼扫到。
func _info_stat_rows_minor(u: Dictionary) -> Array:
	var sic := "res://assets/sprites/stats/"
	var ls: float = float(u.get("lifesteal", 0.0)) + float(u.get("ls_bonus", 0.0))
	## ★暴伤 = 基础暴伤 + 暴击率溢出 100% 的部分 ×1.5(与 DamageMath.crit_multiplier 同一公式)。
	var crit_over: float = maxf(0.0, float(u.get("crit", 0.0)) - 1.0) * 1.5
	return [
		[sic + "crit-dmg-icon.png", "暴伤 " + _pct_mult(float(u.get("crit_dmg", 1.5)) + crit_over), Color("#ffb37a")],
		[sic + "move-icon.png",     Lang.t("移速 %d") % int(round(_eff_move_spd(u))),      Color("#d6e4f0")],
		[sic + "lifesteal-icon.png", "生命偷取 " + _pct(ls),                           Color("#ff8fb0")],
		## ★2026-10-04 补图标: 下面 7 行原来图标路径全是空串 —— 而 `assets/sprites/stats/` 里
		##   这 7 张(10-01 重做的那套)一直都在, 浮层里只有字。韧性没有图标, 留空不硬配。
		## ⚠ 染色走 `SkillText.stat_icon_color_of`(那套已把同形的分开: shieldamp 走护盾色、
		##   armorpen 走穿透橙 —— 不跟 def 同色, 见 verify_stat_icon_color ⑦), 这里不另配色。
		[sic + "dodge-icon.png",     "闪避 " + _pct(float(u.get("dodge_bonus", 0.0))),             Color("#a0e8ff")],
		[sic + "healamp-icon.png",   "治疗强度 " + _pct_mult(BattleDamage.heal_strength(u, battle._t)), Color("#7fe39a")],
		[sic + "shieldamp-icon.png", "护盾强度 " + _pct_mult(BattleDamage.shield_strength(u, battle._t)), Color("#ffd93d")],
		## 11-28: echarge_perm 本身就是倍率(默认 1.0, 带 +10% 是 1.1; sim 直接乘它), 原写「1 + 它」⇒ 带一件就显示 210%
		[sic + "echarge-icon.png",   "龟能充能 " + _pct_mult(float(u.get("echarge_perm", 1.0))), Color("#ffce4d")],
		[sic + "armorpen-icon.png",  Lang.t("护甲穿透 %d") % int(u.get("armor_pen", 0.0)),                 Color("#ffc48a")],
		[sic + "magicpen-icon.png",  Lang.t("魔法穿透 %d") % int(u.get("magic_pen", 0.0)),                 Color("#c9a0ff")],
		[sic + "reflect-icon.png",   "反伤 " + _pct(StoneSystem.reflect_of(u)),                 Color("#ff9d8a")],
		## ★「韧性」这一格拿掉了(用户 2026-10-22「拿掉」): 全游戏没有任何装备 / 龟 / 羁绊给韧性, 这一格永远是 0%。
		##   控制时长公式(battle._cc_dur)照旧保留, 韧性恒为 0 ⇒ 结果不变。
	]

## 全部属性行 = 主要 + 次要, 【顺序必须与建面板时创建 Label 的顺序一致】——
## 每帧刷新是按 `_info_stat_labels` 的下标一一对位改文字的, 顺序错位就会张冠李戴。
func _info_stat_rows(u: Dictionary) -> Array:
	var out: Array = _info_stat_rows_main(u)
	out.append_array(_info_stat_rows_minor(u))
	return out


func _eff_move_spd(u: Dictionary) -> float:
	var spd: float = float(u.get("move_spd", 0.0)) * float(u.get("move_perm", 1.0))
	if battle._t < float(u.get("slow_until", 0.0)):
		spd *= float(u.get("slow_mag", 0.6))
	if battle._t < float(u.get("spd_dbf_until", 0.0)):
		spd *= float(u.get("spd_move_mult", 1.0))
	if battle._t < float(u.get("move_buff_until", 0.0)):
		spd *= float(u.get("move_buff_mult", 1.0))
	return spd


## 百分比显示 —— 小数值保留一位。
## ★★用户 2026-08-14 实测:「增伤减伤显示那里不是 0 吗」。
##   这四行原来一律 `%d` + `int(round())` ⇒ **不足 0.5% 的一律显示 0%**。
##   香火石每道刻痕只给携带者 0.3% / 队友 0.1%(减伤更小, 0.15% / 0.05%),
##   ⇒ 攒到 5 道刻痕之前面板全是 0, 玩家以为没生效。
##   **加成是真的在吃的**(`battle_damage._atk_dmg` 里 `base *= 1 + damage_amp`),
##   坏的只是这一行显示。这正是"数值对了但玩家看不见" —— 与没生效在体感上没区别。
## ★为什么不无脑一位小数: 大数值(决胜增伤 60%)写成 "60.0%" 反而啰嗦。
##   分界放在 10%: 小于它保留一位, 大于等于它取整。
## 显示前先对齐到千分位(2026-11-20 全量直播排查): 直播流里的数是单精度, 与本机的双精度差 1e-7 级,
##   正好落在 .5 边界上的(减伤 0.75% / 移速 73.5 / 增伤 31.5%)四舍五入就差 1 ⇒ 播流面板「0.7%」本机「0.8%」。
static func _sn(x) -> float:
	return snappedf(float(x), 0.001)


## 截断取整(攻击 / 护甲 / 穿透这类原来就是 int() 截断的), 只是先对齐 ⇒ 73.99999 不会被截成 73。
static func _ti(x) -> int:
	return int(_sn(x))


func _pct(v: float) -> String:
	var p: float = _sn(v * 100.0)
	if absf(p) < 10.0 and absf(p) > 0.0:
		return _one_dec(p) + "%"
	return "%d%%" % int(round(p))


## 乘算类百分比(治疗强度/护盾强度/暴伤/龟能充能)——【基准是 100%】而不是 0。
## ★★不能直接套 `_pct`: 它按【显示出来的数】判要不要留小数, 于是 1.004 → 100.4 → ≥10 → 取整 →
##   "100%", 加成又被抹没了。乘算类要看的是【离基准差多少】, 所以分界落在 (v−1)。
##   (这正是用户 2026-08-14 骂的那个 bug 的第三种长相: 前两次是加算类的 `%d`。)
func _pct_mult(v: float) -> String:
	var d: float = _sn(absf(v - 1.0) * 100.0)
	if d < 10.0 and d > 0.0:
		return _one_dec(_sn(v * 100.0)) + "%"
	return "%d%%" % int(round(_sn(v * 100.0)))


## 一位小数, 但整数不带「.0」(11-28 装备逐件审 #6: 守护贝壳治疗增幅显示「105.0%」, 同排其它格都是「100%」)。
static func _one_dec(x: float) -> String:
	var s := "%.1f" % x
	return s.trim_suffix(".0")


# ============================================================================
#  龟能 / 形态 / 装备读数 —— 2026-08-15「战斗内看不到数值」那一轮补的
# ============================================================================
## ★由来(用户原话):「这些信息我在战斗内完全看不到」「数值什么一点都看不到」。
##   逐个查过熔岩/星际/宝箱之后, 实拍确认的缺口是【三样都有内部数、局内一个都不露】:
##     · 龟能: 条上只写 "龟能 46%", 而技能文案里写的是「(80 龟能)」「(120 龟能)」
##       ⇒ 同一件事两个口径, 46% 和 80 对不上, 玩家没法判断"还差多少能放".
##     · 形态: 实拍熔岩龟【射程 70 / 移速 120】= 已经在火山形态了, 面板零提示;
##       更坑的是火山形态下 `rage` 被复用成倒计时(`rage = 100 × 剩余/总时长`),
##       chip 却仍旧写着「怒气 36」—— 那个 36 的真实含义是"火山还剩 5.4 秒".
##     · 装备充能: 详情面板的装备区只有名字+星级, 充能/层数只在头像下的小格子里,
##       而那里只有一根 4px 的条和一个小数字。


## 某技能的龟能读数 → [当前点数, 满点数, 还差几秒, 就绪比例 0~1]。
## ★点数口径与战斗完全同源: `battle._skill_cost` 是花费、`battle._skill_cd` 是"充满要几秒"
##   (= 花费 × 0.075), 冷却剩余秒按同一个比例折回点数。不另立公式。
## ══════════════════════════════════════════════════════════════════════
##  资源条 —— 单一事实源 (2026-08-16)
##
##  ★为什么要收成一处: 这些资源现在【同一个东西两套画法】——
##    ①头顶血条上有一套资源条(battle_render.gd:461 那几行镜像字段 _auraEnergy/_lavaRage/
##      _starEnergy/bubbleStore) ②信息面板里另有一套文字 chip。
##    而面板那套还漏了分母: 金币/财宝/储能只印当前值, "财宝 470" 玩家不知道 470 算多还是少。
##
##  ★两类资源不能用同一句模板(踩过的坑):
##    · 阈值型(怒气/星能/储能/财宝) —— "攒满会怎样"
##    · 定时结算型(泡泡) —— 它【永远不会"满了触发"】, 每 5 秒按当前量结算一次。
##      套"满了会…"就是在承诺一件永远不会发生的事。
##
##  返回 [{name, cur, cap, hint, color}]；龟能永远第一条, 专属条有才出现。
##  上限一律取【代码事实】, 不手抄:
##    储能 maxHp×50%(battle_damage:290) · 泡泡 maxHp(battle_damage:242)
##    星能 maxHp×40%(star_system 判定线) · 怒气 battle.RAGE_MAX · 财宝 _CHEST_THRESH[已开数]
func _resource_bars(u: Dictionary) -> Array:
	var out: Array = []
	var mhp: float = maxf(1.0, float(u.get("maxHp", 1.0)))

	# ① 龟能 —— 恒在(有主动技就有), 永远第一条
	var acts: Array = u.get("active_skills", [])
	if not battle._is_passive_pick(u) and acts.size() > 0:
		var es: Array = _energy_state(u, str(acts[0]))
		## ★龟能这条【不带结论文字】(用户 2026-08-16:「龟能那里不需要文字不需要几秒后释放」)。
		##   条本身 + `当前/上限` 已经说完了; 再加一句"6.0 秒后可放"是同一件事说第三遍。
		##   ⚠ 专属资源(怒气/星能/储能/泡泡/财宝)仍然要那句 —— 它们的"满了会怎样"是
		##     玩家推不出来的机制(变身/放强化版/冲击波+护盾), 不是把条再念一遍。
		out.append({
			"name": "龟能", "cur": float(es[0]), "cap": float(es[1]),
			"hint": "", "color": Color("#ffce4d"),
			## ★inline: 数字【压在条里】, 不要名字标签、不要结论那行(用户 2026-08-16)。
			##   和血条同一种长相 —— 血条本来就是"条上压一行 HP 861/1005"。
			##   龟能是最常看的一条, 长得和血条一样才不用二次识别。
			"inline": true,
		})

	# ①b 斧头(小木斧召唤物)的龟能 —— 它没有技能冷却表, 龟能是自己身上那一条 energy / maxEnergy(axe_system.summon 建的)。
	#    原来上面只认 active_skills ⇒ 斧头面板上没有龟能条(用户 2026-10-22「斧头为什么没有龟能条」)。
	if u.get("_eq_axe", false):
		out.append({
			"name": "龟能", "cur": float(u.get("energy", 0.0)),
			"cap": maxf(1.0, float(u.get("maxEnergy", _AxeEvo.ACTIVE_ENERGY))),
			"hint": "", "color": Color("#ffce4d"), "inline": true,
		})

	# ② 怒气(熔岩) —— 阈值型。★火山形态下 rage 被 _sim_step 复用成倒计时百分比,
	#    那时挂"怒气"是骗人 —— 形态那一行已经说了还剩几秒, 这里让路。
	if float(u.get("rage", 0.0)) > 0.0 and not bool(u.get("volcano", false)):
		out.append({
			"name": "怒气", "cur": float(u.get("rage", 0.0)), "cap": float(battle.RAGE_MAX),
			## ★用户 2026-08-17:「攒满变火山形态这种 ai 味的废话给我去掉啊」。
			##   条上已经写着 30 / 100, 这句一个数都没给 —— 只是把"满了会发生事"再说一遍。
			##   留空 ⇒ `_info_resource_row` 里 `if hint == ""` 直接不建那个 Label(也省 14px 高)。
			"hint": "", "color": Color("#ff9d5c"),
		})

	# ③ 星能(星际) —— 阈值型
	if float(u.get("star_energy", 0.0)) > 0.0:
		out.append({
			"name": "星能", "cur": float(u.get("star_energy", 0.0)), "cap": maxf(1.0, mhp * STAR_FULL_PCT),
			## 同上 —— 而且"强化版"是什么都没说, 比怒气那条更糊。
			"hint": "", "color": Color("#b28bff"),
		})

	# ④ 储能(龟壳) —— 阈值型。释放时清零: 冲击波(储能×40% 物理) + 储能×80% 护盾(5秒流失)
	if float(u.get("store_energy", 0.0)) > 0.0:
		var se: float = float(u.get("store_energy", 0.0))
		out.append({
			"name": "储能", "cur": se, "cap": mhp * 0.50,
			## ★半角冒号换 `·` —— 同一块面板里两条资源的结论句必须一个写法(泡泡那条同日改),
			##   一条带冒号一条不带, 就是"同一件事两种写法"那类不一致。
			"hint": Lang.t("释放：冲击波 %d，护盾 %d") % [int(se * ShellSystem.RELEASE_DMG_PCT), int(se * ShellSystem.RELEASE_SHIELD_PCT)],   # ★10-11: 读常量(原写死 0.40, 常量 8-29 已改 0.60)
			"color": Color("#ffd93d"),
		})

	# ⑤ 泡泡储量 —— ★定时结算型, 不是阈值型。每 5 秒: 回血 10%×储量 + 对最近敌 10%×储量 魔法
	if float(u.get("bubble_store", 0.0)) > 0.0:
		var bs: float = float(u.get("bubble_store", 0.0))
		var nxt: float = maxf(0.0, 5.0 - float(u.get("_bbtimer", 0.0)))
		out.append({
			"name": "泡泡", "cur": bs, "cap": mhp,
			## ★★2026-09-28「秒后结算:」→「秒后炸开 ·」。两处毛病:
			##   ①「结算」是后台词(它在这个项目里还专指战斗结束那一屏 ⇒ 一个词两个意思);
			##     泡泡到点做的事就是**炸开**(回血 + 溅最近的敌人), 说它在干什么比说"结算"准。
			##   ② 半角冒号换 `·`, 与上面储能那条同一个写法。
			"hint": Lang.t("%.1f 秒后爆炸：治疗 %d，伤害 %d") % [nxt, int(bs * 0.10), int(bs * 0.10)],
			"color": Color("#aef1ff"),
		})

	# ⑥ 金币(财富) —— ★没有上限, 所以 cap = 0 表示【只显数字、不画条】。
	#    硬给它编一个分母就是骗人; 但它必须看得见 —— 用户 2026-08-14「这个金币哪里有显示吗」,
	#    查证当时 info_panel / battle_hud / hp_bar 一处都没显示, 而财富龟普攻带 "gold": 0.02
	#    (每点金币 +2% 攻击加成)、fortuneAllIn 还要判金币数 ⇒ 看不到就没法决策何时梭哈。
	if float(u.get("gold", 0.0)) > 0.0:
		out.append({
			"name": "金币", "cur": float(u.get("gold", 0.0)), "cap": 0.0,
			"hint": "每点 +2% 攻击", "color": Color("#ffd24d"),
		})

	# ⑦ 财宝(宝箱) —— 阈值型。分母 = 下一箱阈值; 开满 5 件就没有下一箱了
	#   ★当前值 = 累计财宝值(我方 = 存档那本 + 本场, 敌方 = 对手快照 + 本场), 与开箱判据同一个取数口(C, 2026-10-22)。
	#     原来读的是本路 dmg_dealt / u.chest_opened(我方从来不设) ⇒ 我方已开过箱时分母永远是第 1 箱,
	#     而且本路还没出手(0 伤害)就整条不显示 —— 累计值从开局就在, 应当一直看得见。
	#   ⚠ 逐帧直播的播放端(ReplayRecorder.mode == "stream")一步 sim 都不跑, 这本账是空的、流里也不带财宝值
	#     ⇒ 那里不画这条(与改之前一样: 原来读的 dmg_dealt 也不在流里), 免得把开局起点当成实时数。
	## ★2026-11-20 播流也画(用户「我在玩的时候没看到进度条啊」): 积分赛 / 周末都是看直播, 原来这条在直播里从不出现。
	##   服务器算的那一端每步把账镜像到单位上(chest_system `_chest_value` / `_chest_open_n`, 随流发); 旧裁判机不发 ⇒ 照旧不画。
	## ★结论句改成「攒满会怎样」(与储能「释放：…」同一体例; 原来「已开 0/5，下一箱：第 1 箱」两半句说的是同一件事)。
	var tp: Dictionary = chest_progress(u)
	if not tp.is_empty():
		var opened: int = int(tp["opened"])
		var th: Array = battle._CHEST_THRESH
		if opened < th.size():
			out.append({
				"name": "财宝", "cur": float(tp["value"]), "cap": float(th[opened]),
				"hint": Lang.t("攒满开第 %d 箱，共 %d 箱") % [opened + 1, th.size()], "color": Color("#ffcf6b"),
			})
	return out


## 这只单位选中的那一招(类型数组)。出生时记在单位上的 `_picked`(随直播流发)优先;
##   2026-11-20 全量直播排查(用户「直播的时候什么东西没显示，你再看一遍」): 原来开面板时现读 GameState.loadouts / foe_loadouts,
##   看直播的一端没有对手的选择 ⇒ 对面海盗龟选「霰弹」却显示默认的「海盗船·冲锋」。
##   老流 / 没记的单位才退回现读存档的选择(看直播时读不到对手的选择 ⇒ 会退回默认那一招)。
func picked_types(u: Dictionary) -> Array:
	var p = u.get("_picked")
	if p is Array:
		return p
	return battle._chosen_skill_types(str(u.get("id", "")), str(u.get("side", "")) == "left")


## 面板上宝箱龟的财宝进度 {value, opened}; 不是宝箱龟 / 播流但流里没带(旧裁判机)⇒ {}。
##   本机跑(含裁判、回放重算)读本场宝箱账; 播状态流时读服务器镜像到单位上的那两个字段。
func chest_progress(u: Dictionary) -> Dictionary:
	if str(u.get("id", "")) != "chest":
		return {}
	if battle._replay != null and str(battle._replay.mode) == "stream":
		if not u.has("_chest_value"):
			return {}
		return {"value": float(u.get("_chest_value", 0.0)), "opened": int(u.get("_chest_open_n", 0))}
	return battle._chest_sys.treasure_progress(u)


func _energy_state(u: Dictionary, stype: String) -> Array:
	var cost: float = battle._skill_cost(u, stype)
	var full: float = battle._skill_cd(u, stype)
	var left: float = float((u.get("skill_cd", {}) as Dictionary).get(stype, full))
	var rdy: float = CombatMath.cooldown_ready(left, full)
	return [rdy * cost, cost, maxf(0.0, left), rdy]


## 技能条目最上面那一行状态字(每帧重算, 见 _refresh_info_panel)。
## ★只给【真的进主动轮转的技】(u.active_skills 里有的)加 —— 被动型技与普攻没有龟能花费,
##   给它们编一个"龟能 0"是假信息。判据取自单位字典里的真实字段, 不是我自己插的标记。
func _skill_status_line(u: Dictionary, sk) -> String:
	if not (sk is Dictionary):
		return ""
	var stype := str((sk as Dictionary).get("type", ""))
	if stype == "":
		return ""
	var acts: Array = u.get("active_skills", [])
	var hit := false
	for a in acts:
		if str(a) == stype:
			hit = true
			break
	if not hit:
		return ""
	var es: Array = _energy_state(u, stype)
	var head := Lang.t("龟能 %d / %d") % [int(es[0]), int(es[1])]
	if battle._t < float(u.get("energy_lock_until", 0.0)):
		return head + Lang.t("，锁定 %.1f 秒\n") % (float(u.get("energy_lock_until", 0.0)) - battle._t)
	if float(es[2]) <= 0.001:
		return head + "，已就绪\n"
	return head + Lang.t("，剩余 %.1f 秒\n") % float(es[2])


## 技能描述框里印的那一段字 —— 【建面板 / 点开 / 每帧刷新】三处同源(2026-09-28)。
##
## ★模板【现取】, 不用建面板那一刻存下的那份: 「详细 / 收起」切的是
##   `GameState.skill_text_detail`, 拿旧 tpl 去刷会把玩家刚切到的那一级在下一帧冲回去
##   (登记 lbl 之前摸不到这个 bug —— 那个循环本来一次都不走)。
## ★这里【不加】`_skill_status_line` 那行龟能/还差几秒: 用户 2026-08-16 对龟能条明确说过
##   「不需要文字不需要几秒后释放」, 印进描述框就是把否掉的东西换个地方加回来。
## ★tpl 空且 sk 空 ⇒ 返回空串(小将走 MinionCodex 静态文案, 没有模板可算), 由调用方兜底。
func _skill_body_text(u: Dictionary, sk, tpl: String) -> String:
	var skd: Dictionary = sk if sk is Dictionary else {}
	var t := tpl
	if not skd.is_empty():
		var t2 := str(battle.SkillText.text_of(skd, battle._skill_detail()))
		if t2 != "":
			t = t2
	return battle._render._render_skill_text(t, u, skd)


## 当前形态 chip → ["文字", "#色"]; 没有形态的龟返回空数组。
## ★只列【真的有两套形态数值】的三只 —— 判据是单位字典里那个驱动战斗的字段本身
##   (lava 的 volcano / two_head 的 two_form / shell 的 shell_stealth), 不是我另存一个标记。
func _form_chip(u: Dictionary) -> Array:
	match str(u.get("id", "")):
		"lava":
			if bool(u.get("volcano", false)):
				var left: float = maxf(0.0, float(u.get("volcano_until", 0.0)) - battle._t)
				return [Lang.t("火山形态：剩余 %.1f 秒") % left, "#ff7a3d"]
			## ★这里【不再写"攒满怒气变火山"】(2026-08-17 实拍): 怒气条自己带着这句
			##   「攒满变火山形态」, 而怒气条【恰好只在非火山形态时出现】—— 也就是说
			##   这个 chip 和那句提示【永远同屏】, 同一件事在一屏上说了两遍。
			##   chip 的职责是"我现在是什么形态", 条的职责是"攒满会怎样", 各说各的。
			return ["熔岩形态", "#9bb0c4"]
		"two_head":
			return ["近战形态：锤击", "#ffb37a"] if str(u.get("two_form", "ranged")) == "melee" else ["远程形态：灵能弹", "#b28bff"]
		"shell":
			if bool(u.get("shell_stealth", false)):
				return ["潜伏中：无法被选为目标", "#8be0c0"]
	return []


## 星能的上限 —— 星际龟满星能(最大生命 40%)才放强化版, 只显数字看不出离满还有多远。
## ★40% 这个系数取自 star_system 里那两处 `star_energy >= u["maxHp"] * 0.40` 判定,
##   verify_info_panel_live 会回读源码对账, 那边改了这里不跟就红。
const STAR_FULL_PCT := 0.40


## 一件装备的局内读数(充能 / 层数)。★数据源就是装备图标格用的那两张表
##   (`EquipReadouts.CHARGE` / `.COUNT`) —— 不新开一张表, 也不在别处自造读数条。
## 第五行【装备三槽】—— 72×72 图标横排, 星级角标压右上, 局内读数压图标下沿(2026-08-16)。
##
## ★点整槽 → 在槽下面撑开【有边框的描述框】(与技能栏同一套手风琴, 一次只开一个, 内联不弹层)。
## ★读数走 EquipReadouts.CHARGE / COUNT 那两张表 —— 与装备图标框同一个数据源,
##   不自造条、不放头顶(用户 2026-08-08 的铁律)。
## ★空槽画灰框: 一眼看出"还能装几件", 而不是让人数图标。
## ★槽做 72 是为了触摸: 这个项目实测 44pt = 81 视口像素, 72 仍不达标 ——
##   显式登记为缺口(低频操作, 误触代价只是开错一条描述)。
func _info_equip_slots(vb: VBoxContainer, u: Dictionary) -> void:
	## ★读数 Label 必须登记进 _info_eq_readouts —— 每帧刷新是按这张表【只改文字不重建】的。
	##   不登记的话充能/层数永远停在开面板那一刻(签名只认 id+星级, 充能变了签名不变 ⇒ 不重建)。
	##   这正是"写进去了没人读"的反面: 建了节点却没接上消费者。
	_info_eq_readouts.clear()
	## ★召唤物带不了装备(2026-10-22): 原来照龟的样子画三个空装备格, 点斧头看到的就是三个黑框。
	## 11-29: 例外是真带着装备的召唤物(033 海螺虫诞生时带 3 件) —— 用户「点它的面板…右边是正常显示它带的装备」
	if u.get("is_summon", false) and (u.get("equips", []) as Array).is_empty():
		return
	var equips: Array = (u.get("equips", []) as Array).duplicate()
	## ★古灵精怪枪(敌方 FPGA板 扔来的)不在 equips 里: 补一格虚拟的, 点开看枪的说明(用户 11-29)
	if int(u.get("gremlin_guns", 0)) > 0:
		equips.append({"id": SkillText.class_script("GremlinGun").ITEM_ID, "star": 1})
	var cap: int = maxi(3, equips.size())
	## 一排放不下 cap 格就同一行缩格(见 EQ_GAP_TIGHT): 总宽始终 = 3 格 + 2 个格距 = 面板内容宽。
	var eq_gap: float = SLOT_GAP if cap <= 3 else EQ_GAP_TIGHT
	var eq_cell: float = SLOT if cap <= 3 else floorf((SLOT * 3.0 + SLOT_GAP * 2.0 - eq_gap * float(cap - 1)) / float(cap))
	var wrap = VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 4)
	vb.add_child(wrap)
	## ★一行小标签「装备：」(用户 2026-08-16:「装备区也没有文字提示？…你写装备：行吗」)。
	##   ⚠ 是【小灰标签】不是金色段标题 —— 段标题正是被删掉的那个网页式 h3。
	## ★2026-10-06 照云顶检视面板去掉「装备：」小标签 —— 装备槽一眼就认得出, 标签只吃高度。
	var rowc = HBoxContainer.new()
	rowc.name = "EquipRow"
	rowc.add_theme_constant_override("separation", int(eq_gap))
	wrap.add_child(rowc)
	for i in range(cap):
		var it = equips[i] if i < equips.size() else null
		var slot = PanelContainer.new()
		var ssb = StyleBoxFlat.new()
		var filled: bool = it is Dictionary
		ssb.bg_color = Color("#121b28") if filled else Color("#0d141d")
		ssb.set_border_width_all(1)
		ssb.border_color = Color("#3a4c60") if filled else Color("#222c38")
		ssb.set_corner_radius_all(0)
		## ⚠★2026-08-17 实拍抓到: 上面 `ssb` 里写的【空/满两种底色+边色】**是死代码** ——
		##   `_nine_box` 只在**贴图不存在时**才回退到 `ssb`, 而 `slot-frame.png` 一直在,
		##   所以那两行 `if filled` 永远没生效。头上注释写着「空槽画灰框, 一眼看出还能装几件」,
		##   实拍出来**空槽和满槽一模一样**。典型的"写进去了没人读", 而且注释还在替它背书。
		##   ⇒ 让它真生效: 九宫格贴图挂上之后, 空槽把整块压暗一档(modulate)。
		## ★2026-10-06 换新槽框(用户「里面每个框都丑死了」): 素色暗底 insp-slot.png; 空槽再压暗一档。
		var _slot_sb := _insp_slot_box()
		if not filled and _slot_sb is StyleBoxTexture:
			(_slot_sb as StyleBoxTexture).modulate_color = Color(0.6, 0.6, 0.6, 1.0)
		## ★用户 2026-10-06「装备框需要有不同费用的变色」: 有装备的槽边框按费用上色
		##   (色表 = 局内统一的 battle._equip_cost_color: 1灰 2绿 3蓝 4紫 5金, 与出战/背包同一套)。
		if filled:
			_slot_sb = _cost_slot_box(int((DataRegistry.phase2_equipment_by_id.get(
				str((it as Dictionary).get("id", "")), {}) as Dictionary).get("cost", 1)))
		slot.add_theme_stylebox_override("panel", _slot_sb)
		## ★与技能槽同一口径(SLOT), 面板宽度跟着槽走; 带满 4 件时整排一起缩(eq_cell)。
		slot.custom_minimum_size = Vector2(eq_cell, eq_cell)
		slot.mouse_filter = Control.MOUSE_FILTER_STOP if filled else Control.MOUSE_FILTER_IGNORE
		if filled:
			slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		rowc.add_child(slot)
		if not filled:
			continue
		var eid := str((it as Dictionary).get("id", ""))
		## 份号(11-13 用户「两个相同装备…统计那肯定是分开」): 同名第 2 件起读数 / 本局统计取「id#2」那一槽
		var ck := EquipCk.ck_of(u, it)
		if ck == "":
			ck = eid
		var edef: Dictionary = DataRegistry.phase2_equipment_by_id.get(eid, {})
		var inner = Control.new()
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(inner)
		var img := str(edef.get("img", ""))
		var ipath := "res://assets/sprites/%s" % img if img.ends_with(".png") else ""
		if ipath != "" and ResourceLoader.exists(ipath):
			var ir = TextureRect.new()
			ir.texture = load(ipath)
			ir.set_anchors_preset(Control.PRESET_FULL_RECT)
			ir.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ir.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ir.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			ir.mouse_filter = Control.MOUSE_FILTER_IGNORE
			inner.add_child(ir)
		# 星级角标(右上)
		var st = Label.new()
		st.text = "★".repeat(maxi(1, int((it as Dictionary).get("star", 1))))
		st.add_theme_font_size_override("font_size", UIPalette.F_MICRO)
		st.add_theme_color_override("font_color", Color("#ffd93d"))
		st.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		st.offset_left = -34.0; st.offset_top = 1.0; st.offset_right = -2.0; st.offset_bottom = 13.0
		st.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		st.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(st)
		## 底边一条充能条, 与头像下装备格同一条(用户 11-28「以充能条形式去展示倒计时」):
		##   周期件 = 下一次还要多久(EqCountdown); CHARGE 表里的件 = 它自己的充能 / 法力 / 持续时间(原来这里只写字, 073 连字都没有)
		var is_chg: bool = EquipReadouts.CHARGE.has(eid)
		var has_cd: bool = SkillText.class_script("EqCountdown").SRC.has(eid) or is_chg
		if has_cd:
			var cbg := ColorRect.new()
			cbg.name = "CdBar"
			cbg.color = Color(0, 0, 0, 0.6)
			cbg.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
			cbg.offset_left = 4.0; cbg.offset_right = -4.0; cbg.offset_top = -7.0; cbg.offset_bottom = -3.0
			cbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			inner.add_child(cbg)
			var cfl := ColorRect.new()
			cfl.anchor_left = 0.0; cfl.anchor_top = 0.0; cfl.anchor_bottom = 1.0; cfl.anchor_right = 0.0
			cfl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cbg.add_child(cfl)
			if is_chg:
				paint_charge(cfl, u, eid, ck)
			else:
				SkillText.class_script("EqCountdown").paint(cbg, cfl, u, ck)
			_info_eq_readouts.append({"bar": cfl, "bg": cbg, "eid": eid, "ck": ck, "chg": is_chg})
		# 局内读数(压图标下沿) —— 与装备图标框同一个数据源
		var ro := _equip_readout_text(u, eid, ck)
		if ro != "":
			var rl = Label.new(); rl.text = ro
			rl.add_theme_font_size_override("font_size", UIPalette.F_MICRO)
			rl.add_theme_color_override("font_color", Color("#ffe9a8"))
			rl.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
			rl.offset_top = -13.0 - (7.0 if has_cd else 0.0); rl.offset_bottom = -1.0 - (7.0 if has_cd else 0.0)
			rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			rl.clip_text = true
			rl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			inner.add_child(rl)
			_info_eq_readouts.append({"lbl": rl, "eid": eid, "ck": ck})
		## ★2026-10-06: 点装备 → 面板左侧弹独立小卡(照云顶装备卡), 不再在面板里盖浮层。
		var _star: int = maxi(1, int((it as Dictionary).get("star", 1)))
		slot.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_open_equip_card(u, eid, _star, slot, ck))


## 宝箱龟「战利品」一排 5 格(用户 2026-10-22「换」: 原来是一条「战利品 x/5 ▸」入口, 不点开看不到开了哪几件)。
##   槽框与装备格同一种(insp-slot), 没开的格压暗一档(同装备空槽); 点任意一格已开的 ⇒ 打开原来那个浮层。
##   ★高度固定(一格边长), 不随开箱件数增长 —— 08-16 把清单改成入口条就是为了不让这一段无界变高。
##   ★件数上限 = 阈值表长度(ChestLoot.THRESH), 不写死 5。
const LOOT_SLOT := 54.0                # 5×54 + 4×7 = 298 ≤ 面板内容宽 300; 可点条目下限 32px(verify_info_panel_fits ③)
const LOOT_SLOT_GAP := 7
func _info_loot_slots(vb: VBoxContainer, u: Dictionary) -> void:
	var owned: Dictionary = u.get("chest_treasures", {})
	var ids: Array = owned.keys()
	var n: int = ChestLoot.THRESH.size()
	var row := HBoxContainer.new()
	row.name = "LootRow"
	row.add_theme_constant_override("separation", LOOT_SLOT_GAP)
	vb.add_child(row)
	for i in range(n):
		var filled: bool = i < ids.size()
		var slot := PanelContainer.new()
		slot.name = "LootSlot_%d" % i
		var sb := _insp_slot_box()
		if not filled and sb is StyleBoxTexture:
			(sb as StyleBoxTexture).modulate_color = Color(0.6, 0.6, 0.6, 1.0)
		slot.add_theme_stylebox_override("panel", sb)
		slot.custom_minimum_size = Vector2(LOOT_SLOT, LOOT_SLOT)
		slot.mouse_filter = Control.MOUSE_FILTER_STOP if filled else Control.MOUSE_FILTER_IGNORE
		row.add_child(slot)
		if not filled:
			continue
		var tid := str(ids[i])
		var ip := ChestLoot.icon_path(tid)
		if ResourceLoader.exists(ip):
			var ir := TextureRect.new()
			ir.texture = load(ip)
			ir.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ir.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ir.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			ir.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.add_child(ir)
		slot.tooltip_text = str(ChestLoot.NAME.get(tid, tid))
		slot.set_meta("loot_tid", tid)
		slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		slot.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_open_loot_card(u, tid, slot))


## 宝箱龟战利品小卡: 与装备小卡(_open_equip_card)同一张 —— 图标 / 名字 / 品级标签 / 属性行 / 效果(按结果写, 拆解行在下)。
##   11-29 用户「点开了个装备，怎么跟其他装备的对局内界面完全不一样？提供了基础属性也没有」(原来是一张文字浮层)。
func _open_loot_card(u: Dictionary, tid: String, anchor: Control) -> void:
	var g: String = ChestLoot.pool_of(tid)
	var col := Color(str(ChestLoot.COL.get(g, "#ffd93d")))
	var stats: Array = []
	for kv in ChestLoot.stat_lines(tid):
		stats.append(InspectCard.eq_stat_row(kv, Color("#f4ead8")))
	var body := ""
	var rows: Array = []
	if ChestLoot.desc_plain(tid).strip_edges() != "":
		var live: Dictionary = SkillText.live_formula_bb(ChestLoot.desc_plain(tid), SkillText.build_vars(u, {}), 14, true)
		body = str(live["body"])
		rows = live["rows"]
	card().open("loot:" + tid, anchor, {
		"icon": ChestLoot.icon_path(tid),
		"title": str(ChestLoot.NAME.get(tid, tid)),
		"icon_border": col, "frame_col": col, "title_col": col,
		"tag_bb": "[color=#%s]%s[/color]" % [col.to_html(false), ChestLoot.tier_tag(tid)], "tag_col": Color("#e8dcc4"),
		"stats": stats,
		"body": body,
		"table": rows,
	})


## 装备本局统计文字(数据源 `u["_st_eq"][eid]`, 由 EquipTally 记账)。口径与结算页同一套词:
## 「造成伤害 N」(两种以上伤害类型非零时括号里拆开) /「治疗 N」/「护盾 N」, 每行一项、只列非零;
## 全零返回 ""(调用方据此整块隐藏)。
## 小卡标题写「本局」⇒ 本局 = 已打完的路(`battle._st_lane_hist`, 结算页「合计」同源) + 当前这一路(`_st_eq`)。
## ★2026-10-11 全项目通读第十条: 原来三个调用点都直接调下面那个只读当前单位的版本 ⇒ 下路/终极战场里看到的只是这一路。
##   同一只龟按 id + 阵营认(单位字典每路重建, 不能按引用认; 召唤物/小将同 id 多只时会合在一起, 那几类基本不带装备)。
func eq_stats_text_live(u: Dictionary, eid: String) -> String:
	var merged: Dictionary = {}
	var cur = u.get("_st_eq", {})
	if cur is Dictionary and (cur as Dictionary).get(eid, null) is Dictionary:
		merged = ((cur as Dictionary)[eid] as Dictionary).duplicate()
	var side: String = str(u.get("side", "left"))
	var uid: String = str(u.get("id", ""))
	if battle != null:
		for snap in battle._st_lane_hist:
			for r in (snap as Dictionary).get(side, []):
				if not (r is Dictionary) or str((r as Dictionary).get("id", "")) != uid:
					continue
				var prev: Dictionary = EquipTally.from_row(r).get(eid, {})
				for k in prev:
					merged[k] = float(merged.get(k, 0.0)) + float(prev[k])
	var tx: String = eq_stats_text({"_st_eq": {eid: merged}}, eid)
	var live: Array = eq_live_lines(u, eid)
	## (周期件下一次还要多久画在装备格的充能条上, 不在这里写字: 用户 11-28 #13「不需要加倒计时…以充能条形式」)
	var parts: Array = ([tx] if tx != "" else []) + live
	return "\n".join(parts)


## 属性型装备此刻提供了多少(用户 11-15「047 战锤，你想想看，lol里有个装备叫血手，人家怎么描述的」:
##   血手把「按基础攻击力换算的额外攻击力」当成装备效果本身写 ⇒ 这类装备的「本局」该写它现在给了多少, 不是「暂无记录」)。
## 读单位当前状态(`eq_state` 随直播下发 ⇒ 观战 / 回放与本机一致), 不是累计账; ck = 份号, 同名多件各报各的。
static func eq_live_lines(u: Dictionary, ck: String) -> Array:
	var out: Array = []
	var st = (u.get("eq_state", {}) as Dictionary).get(ck, null)
	if not (st is Dictionary):
		return out
	match str(EqStatLabels.LIVE.get(EquipCk.base_id(ck), "")):
		## 上一行写结果、下一行写公式(用户 11-15「你上面就写获得多少多少额外攻击力，然后下面是公式」;
		##   句式取 LoL 霸王血铠「获得相当于你3%额外生命值的【N】攻击力」, 公式照本项目技能详情「系数×属性(当前值) = 结果」)
		"hp_to_atk":
			var pc: float = float(st.get("hammer_pct", 0.0))
			var mhp: float = float(u.get("maxHp", 0.0))
			var add: int = int(round(mhp * pc))
			if add > 0:
				out.append(Lang.t("获得 %d 额外攻击力") % add)
				out.append(Lang.t("%s%%×最大生命值(%d) = %d") % [_num(pc * 100.0), int(round(mhp)), add])
		"rapier":
			var sp: int = int(round(float(st.get("aspd_given", 0.0)) * 100.0))
			if sp > 0:
				out.append(Lang.t("获得 %d%% 攻击速度") % sp)
				out.append(Lang.t("%s×已损失生命值百分比(%d) = %d%%") % [_num(float(st.get("aspd_coef", 0.0))), int(round(float(st.get("aspd_lost", 0.0)))), sp])
			var n: int = int(st.get("stacks", 0))
			var amp: int = int(round(float(st.get("amp_given", 0.0)) * 100.0))
			if n > 0 and amp > 0:
				out.append(Lang.t("获得 %d%% 增伤") % amp)
				out.append(Lang.t("%s%%×连击层数(%d) = %d%%") % [_num(float(st.get("amp_coef", 0.0)) * 100.0), n, amp])
		"dive":
			var ab: int = int(round(float(st.get("absorbed", 0.0))))
			if ab > 0:
				out.append(Lang.t("吸收伤害 %d") % ab)
		"otherworld":
			var a: int = int(round(float(st.get("ow_base_atk", 0.0))))
			var d: int = int(round(float(st.get("ow_base_def", 0.0))))
			var m: int = int(round(float(st.get("ow_base_mr", 0.0))))
			if a + d + m > 0:
				out.append(Lang.t("千变世界偷取：+%d 攻击力、+%d 护甲、+%d 魔抗") % [a, d, m])
		"paper":
			if int(st.get("phys", 0)) > 0:
				out.append(Lang.t("物理护盾剩余 %d") % int(st.get("phys", 0)))
		"opera_face":
			var fn: Array = [Lang.t("红脸"), Lang.t("黑脸"), Lang.t("白脸")]
			out.append(Lang.t("当前：%s，%d 秒后换脸") % [str(fn[clampi(int(st.get("face", 0)), 0, 2)]), maxi(0, int(st.get("next", 0)))])
		"ghost_face":
			if bool(st.get("hidden", false)):
				out.append(Lang.t("潜行中"))
			else:
				out.append(Lang.t("潜行：已用") if bool(st.get("used", false)) else Lang.t("潜行：待命"))
		"gas_mask":
			if int(st.get("move", 0)) > 0:
				out.append(Lang.t("获得 %d%% 移动速度") % int(st.get("move", 0)))
		"brew":
			out.append(Lang.t("药水：已饮用") if bool(st.get("brew_done", false)) else Lang.t("药水：待命"))
		"mirror":
			if int(st.get("mirror_echo_n", 0)) > 0:
				out.append(Lang.t("再释放 %d 次") % int(st.get("mirror_echo_n", 0)))
		"fox":
			if int(st.get("fox_hits", 0)) > 0:
				out.append(Lang.t("增伤生效 %d 次，多造成 %d 伤害") % [int(st.get("fox_hits", 0)), int(round(float(st.get("fox_extra", 0.0))))])   # 用户 11-28: 只要多造成多少伤害, 不写最近一次增伤
		"venice":
			out.append(Lang.t("复活：待命") if bool(st.get("ready", false)) else Lang.t("复活：已用"))
		"vine":
			## 073 藤弓: 藤蔓箭暴击给的攻速加成(持续 VINE_ASPD_SEC 秒, 再暴击刷新)
			var vg: int = int(round(float(st.get("vine_aspd_given", 0.0)) * 100.0))
			if vg > 0:
				out.append(Lang.t("获得 %d%% 攻击速度，剩余 %d 秒") % [vg, int(ceil(float(st.get("vine_buff_pct", 0.0)) / 100.0 * SkillText.class_script("EqBowBatch").VINE_ASPD_SEC))])
		"low_hot":
			## 044 / 045: 生命值首次低于一半触发持续回复(每个战场一次; hp50_fired 是这只龟这一战场的标记)
			var hp_: float = float(st.get("hot_pct", 0.0))
			if hp_ > 0.0:
				out.append(Lang.t("回复中：剩余 %d 秒") % int(ceil(hp_ / 100.0 * float(st.get("hot_span", 0.0)))))
			elif bool(u.get("hp50_fired", false)):
				out.append(Lang.t("回复：已用"))
			else:
				out.append(Lang.t("回复：待命"))
		"gold_mask":
			var gs: int = int(st.get("stk", 0))
			if gs > 0:
				out.append(Lang.t("累计获得 %d 最大生命值、%d 攻击力") % [gs * int(EqMaskBatch.GOLD_STK_HP), gs * int(EqMaskBatch.GOLD_STK_ATK)])   # 11-29 不写没名字的「层」
		"gun":
			out.append(Lang.t("受到伤害 %d") % int(round(float(st.get("lost", 0.0)))))   # 「本局」统一「动作 + 名词 + 数」(同「造成伤害 N」); 把数在装备格右下角
		"ritual":
			var rn: int = int(st.get("marks", 0))
			var rsi: int = clampi(int(st.get("si", 0)), 0, 2)
			if rn > 0:
				out.append(Lang.t("血契 %d 道：攻击力 +%s、护甲穿透 +%s") % [rn, _num(float(rn) * float(EqDaggerBatch.RITUAL_ATK[rsi])), _num(float(rn) * float(EqDaggerBatch.RITUAL_PEN[rsi]))])
		"timer":
			if int(st.get("timer_n", 0)) > 0:
				out.append(Lang.t("伤害提高 %d%%") % int(round(float(st.get("timer_n", 0)) * EqBombBatch.TIMER_STACK * 100.0)))
		"pierce":
			out.append(Lang.t("无视目标 %d%% 护甲") % int(round(float(st.get("pierce", 0.0)) * 100.0)))
		"cake":
			out.append(Lang.t("已吃 %d / %d 块") % [int(st.get("eaten", 0)), int(SkillText.class_script("EqFoodBatch").CAKE_COUNT)])
		"oil":
			var oa: int = int(round(float(st.get("oil_aspd", 0.0)) * 100.0))
			if oa > 0:
				out.append(Lang.t("获得 %d%% 攻击速度") % oa)
				out.append(Lang.t("%d%%×攻击次数(%d) = %d%%") % [int(round(float(st.get("oil_per", 0.0)) * 100.0)), int(st.get("oil_stacks", 0)), oa])
		"lance":
			var ln: int = int(st.get("lance", 0))
			var nd: int = maxi(1, int(st.get("need", 1)))
			out.append(Lang.t("冲势已满，下一次攻击冲阵") if ln >= nd else Lang.t("冲势 %d%%") % int(100.0 * float(ln) / float(nd)))
		"shield_spear":
			if bool(st.get("raise", false)):
				out.append(Lang.t("举盾中：已存下 %d 伤害，%d 秒后放盾") % [int(st.get("store", 0)), maxi(0, int(st.get("left", 0)))])
			else:
				out.append(Lang.t("%d 秒后举盾") % maxi(0, int(st.get("next", 0))))
		"halberd_ftj":
			if int(st.get("buff", 0)) > 0:
				out.append(Lang.t("横扫状态：%d 秒") % int(st.get("buff", 0)))
			else:
				out.append(Lang.t("充能 %d%%") % mini(100, int(st.get("pct", 0))))   # 11-29 与装备格充能条同一个叫法
		"eternal_spear":
			out.append(Lang.t("枪势 %d / 100") % mini(100, int(st.get("pct", 0))))   # 11-29 文案改叫【枪势】
		"holy_spear":
			out.append(Lang.t("储能 %d / %d") % [int(st.get("store", 0)), int(st.get("cap", 0))])
			out.append(Lang.t("引导中") if bool(st.get("channel", false)) else Lang.t("%d 秒后引导") % maxi(0, int(st.get("next", 0))))
		"chip_gold":
			out.append(Lang.t("金色护罩：已触发") if bool(st.get("done", false)) else Lang.t("金色护罩：每个战场开始 %d 秒后触发") % int(EqChipBatch.GOLD_AT))
		"chip_cci":
			if bool(st.get("cci", false)):
				out.append(Lang.t("本战场免疫控制"))
		"chip_grey":
			var gn: int = int(st.get("stk", 0))
			if gn > 0:
				out.append(Lang.t("累计获得 %d 攻击力、%d 护甲和魔抗、%d 最大生命值") % [gn * int(EqChipBatch.GREY_ATK), gn * int(EqChipBatch.GREY_RES), gn * int(EqChipBatch.GREY_HP)])   # 11-29 不写没名字的「层」
				if gn >= int(EqChipBatch.GREY_CAP):
					out.append(Lang.t("获得满 %d 次：额外获得 %d%% 增伤与 %d%% 减伤") % [int(EqChipBatch.GREY_CAP), roundi(EqChipBatch.GREY_FULL_AMP * 100.0), roundi(EqChipBatch.GREY_FULL_DR * 100.0)])
		"tide":
			if bool(st.get("tide_on", false)):
				out.append(Lang.t("涨潮中：获得 %d 最大生命值、%d 攻击力") % [int(round(float(st.get("tide_hp", 0.0)))), int(round(float(st.get("tide_atk", 0.0))))])
	return out


## 公式里的系数: 去掉多余的 0(3.0 → 3, 1.50 → 1.5)
static func _num(v: float) -> String:
	return String.num(v, 2).trim_suffix("0").trim_suffix("0").trim_suffix(".") if String.num(v, 2).contains(".") else String.num(v, 2)


## 「本局」全零时那一句。★11-12 原来写「暂无效果」⇒ 玩家读成「装备没生效」(水母伞那次: 其实是统计口径没覆盖 + 记到了别的件上)。
const EQ_STATS_EMPTY := "暂无记录"


static func eq_stats_text(u: Dictionary, eid: String) -> String:
	var all = u.get("_st_eq", {})
	var st = (all as Dictionary).get(eid, {}) if all is Dictionary else {}
	if not (st is Dictionary):
		return ""
	var dmg := {"物理": int(round(float(st.get("phy", 0.0)))),
		"魔法": int(round(float(st.get("mag", 0.0)))), "真实": int(round(float(st.get("tru", 0.0))))}
	var lines: Array = []
	var total: int = 0
	var split: Array = []
	for k in dmg:
		total += int(dmg[k])
		if int(dmg[k]) > 0:
			split.append("%s %d" % [k, int(dmg[k])])
	if total > 0:
		lines.append(Lang.t("造成伤害 %d") % total + ("（%s）" % " · ".join(split) if split.size() >= 2 else ""))
	var heal: int = int(round(float(st.get("heal", 0.0))))
	if heal > 0:
		lines.append(Lang.t("治疗 %d") % heal)
	var shield: int = int(round(float(st.get("shield", 0.0))))
	if shield > 0:
		lines.append(Lang.t("护盾 %d") % shield)
	## 060 水母伞(11-12 用户「补个回血…补个格挡，以减免伤害」): 伞那份减伤挡掉的量 / 伞下闪避次数
	var blocked: int = int(round(float(st.get("blocked", 0.0))))
	if blocked > 0:
		lines.append(Lang.t("减免伤害 %d") % blocked)
	var dodge: int = int(round(float(st.get("dodge", 0.0))))
	if dodge > 0:
		lines.append(Lang.t("闪避 %d 次") % dodge)
	## 11-15 补齐(用户「蓄电池…已获得龟能」「辣椒…施加流血层数是多少多少层」): 结果数 + 次数 / 层数, 只列非零
	for row in EQ_STAT_LINES:
		var v: int = int(round(float(st.get(str(row[0]), 0.0))))
		if v > 0:
			var fmt: String = str(row[1])
			var ov = (EqStatLabels.LINE_FMT.get(EquipCk.base_id(eid), {}) as Dictionary).get(str(row[0]), null)   # 逐件特例(表在 gamedata, 面板不抄装备 id)
			if ov is String:
				if ov == "":
					continue
				fmt = ov
			lines.append(fmt % v)
	return "\n".join(lines)


## 「本局」里伤害 / 治疗 / 护盾 / 减免 / 闪避之后的各行(键见 EquipTally.KEYS): [键, 文字]
const EQ_STAT_LINES := [["energy", "获得龟能 %d"], ["coins", "获得深海币 %d 枚"],
	["dot_bleed", "施加流血 %d 层"], ["dot_burn", "施加灼烧 %d 层"], ["dot_poison", "施加中毒 %d 层"],
	["stun", "眩晕 %d 次"], ["knock", "击飞 %d 次"], ["cc_block", "免疫控制 %d 次"], ["ts_sec", "时停 %d 秒"], ["surge", "涨潮 %d 次"], ["dodge_ign", "无视闪避 %d 次"], ["raise", "举盾 %d 次"]]


## 描述框开着且是装备时, 每帧把统计改成最新(只改文字不重建); 由显隐变化时重算框高。
func _refresh_eq_stats() -> void:
	if _eq_stats_lbl == null or not is_instance_valid(_eq_stats_lbl) or not (_eq_stats_unit is Dictionary):
		return
	var tx := eq_stats_text_live(_eq_stats_unit, _eq_stats_eid)
	## ★2026-10-06 统计搬进左侧小卡的「本局」段: 全零时写一句而不是整块藏掉(段标题还在, 空着像坏了)。
	if tx == "":
		tx = EQ_STATS_EMPTY
	if _eq_stats_lbl.text != tx:
		_eq_stats_lbl.text = tx


## CHARGE 表那几件的条(与头像下装备格同一份数据: eq_state[份号][字段] / 满值, 条色取表里第 3 项)
static func paint_charge(fill: ColorRect, u: Dictionary, eid: String, ck: String) -> void:
	var spec: Array = EquipReadouts.CHARGE[eid]
	var stt = (u.get("eq_state", {}) as Dictionary).get(ck if ck != "" else eid, {})
	var cur: float = float((stt as Dictionary).get(str(spec[0]), 0.0)) if stt is Dictionary else 0.0
	fill.anchor_right = clampf(cur / maxf(0.0001, float(spec[1])), 0.0, 1.0)
	fill.color = Color(str(spec[2])) if spec.size() > 2 else Color("#5ad2ff")
	if spec.size() > 3 and stt is Dictionary and bool((stt as Dictionary).get(str(spec[3]), false)):
		fill.color = Color(EquipReadouts.ACTIVE_COLOR)


## ck = 份号(同名第 2 件起「id#2」; 空 = 原 id): 状态按这一件取, 读数表仍按装备 id 查。
func _equip_readout_text(u: Dictionary, eid: String, ck: String = "") -> String:
	var stt: Dictionary = (u.get("eq_state", {}) as Dictionary).get(ck if ck != "" else eid, {})
	var parts: Array = []
	if EquipReadouts.CHARGE.has(eid):
		var c: Array = EquipReadouts.CHARGE[eid]
		var cap: float = float(c[1])
		var cur: float = clampf(float(stt.get(str(c[0]), 0.0)), 0.0, cap)
		if c.size() > 3 and bool(stt.get(str(c[3]), false)):
			pass   # 效果进行中(081 举盾): 条是「还剩多久」, 不写「充能 N%」(11-28 #19)
		elif EquipReadouts.CHARGE_FMT.has(eid):
			if cur > 0.0 and str(EquipReadouts.CHARGE_FMT[eid]) != "":
				parts.append(Lang.t(str(EquipReadouts.CHARGE_FMT[eid])) % int(ceil(cur)))
		elif str(c[0]) == "mana_pct":
			## 法器的条是【法力】(文案「【法力】充满时…」), 不叫充能(11-28 逐件审 #19 潮汐图腾)
			parts.append(Lang.t("法力 %d%%") % int(round(cur)))
		elif absf(cap - 100.0) < 0.001:
			parts.append(Lang.t("充能 %d%%") % int(round(cur)))
		else:
			parts.append(Lang.t("充能 %s / %s") % [battle._fmt_num(cur), battle._fmt_num(cap)])
	if EquipReadouts.COUNT.has(eid):
		parts.append(Lang.t(str(EquipReadouts.COUNT_FMT.get(eid, "层数 %d"))) % int(stt.get(str(EquipReadouts.COUNT[eid]), 0)))
	if parts.is_empty():
		return ""
	## ★★两种读数【都有】的那 5 件要走紧凑式(2026-08-17 实拍抓到)。
	##   由来: 093 香火石两张表里都有 ⇒ 拼出「充能 0 / 4000  层数 0」共 17 个字,
	##   而槽只有 88px 宽 ⇒ 被 clip_text 从中间截断, 屏幕上印的是「能 0 / 4000  层数」——
	##   **看着像个 bug, 实际是两条正确的读数挤在一起**。
	##   紧凑式去掉"充能/层数"四个字, 分母大的转成百分比: 「0层 · 0%」最长 8 个字。
	##   (分母 ≤ 20 的保留分数形式 —— 「0层 · 0/3」比「0层 · 0%」告诉你的多。)
	if parts.size() >= 2:
		var cnt: int = int(stt.get(str(EquipReadouts.COUNT[eid]), 0))
		var cc: Array = EquipReadouts.CHARGE[eid]
		var ccap: float = float(cc[1])
		var ccur: float = clampf(float(stt.get(str(cc[0]), 0.0)), 0.0, ccap)
		if ccap <= 20.0:
			return Lang.t("%d层 · %s/%s") % [cnt, battle._fmt_num(ccur), battle._fmt_num(ccap)]
		return Lang.t("%d层 · %d%%") % [cnt, int(round(ccur / maxf(1.0, ccap) * 100.0))]
	return "  ".join(parts)


# 当前生效的状态 → chips (只显生效的); 无则"无异常状态"
# 当前生效的状态 → chips (只显生效的); 无则"无异常状态"
## 状态 chips —— ★用真图标, 不用 emoji(2026-08-16)。
##
## ★项目早已定「全去 emoji(根治绿块 + 跨平台一致)」, 而 assets/sprites/status/ 里
##   13 张状态图标【一直躺着没人用】, 和 data/status.json 的 13 条一一对得上。
##   这里是漏网的一处。
## ★资源(怒气/星能/储能/泡泡/财宝/金币)【从状态里摘出去】了 —— 它们归第二行的资源条。
##   资源是"我攒到哪了", 状态是"我正在被怎样", 两回事, 不该在同一排 chip 里平级排列。
## ★带剩余秒数: 有 *_until 的一律显示"还剩几秒", 光写"眩晕"看不出还要晕多久。
func _info_status_chips(vb: VBoxContainer, u: Dictionary) -> void:
	var sic := "res://assets/sprites/status/"
	var chips: Array = []   # [文字, 颜色, 图标路径]
	## ★形态排在最前 —— 它决定这只龟此刻的射程/移速/技能组, 是"当前状态"里最该先看到的一条。
	##   实拍证据: 熔岩龟在火山形态下面板只有射程 70/移速 120 两个数, 没有一个字说它变身了。
	## 新手教程那一把: 我方单位的「教程加成」(明示的教程模式机制, 见 tutorial_buff.gd)
	if bool(u.get(_TUT_BUFF.MARK, false)):
		chips.append([_TUT_BUFF.text(), "#ffd27a", ""])
	var _fc: Array = _form_chip(u)
	if not _fc.is_empty():
		chips.append([str(_fc[0]), str(_fc[1]), ""])
	## 计时类: 统一带"还剩 N.N 秒"
	var _timed: Array = [
		["stun_until", "眩晕", "#ff8a3d", "stun-icon.png"],
		["fear_until", "恐惧", "#b07cff", "fear-icon.png"],
		["slow_until", "减速", "#7fd0ff", "slow-icon.png"],
		["spd_dbf_until", "冰寒", "#9fe3ff", "chilled-icon.png"],
		["taunt_until", "嘲讽", "#ff5c8a", "taunt-icon.png"],
		["untargetable_until", "不可选中", "#b28bff", "stealth-icon.png"],
		["heal_reduce_until", "治疗削减", "#ff6b6b", "heal-reduce-icon.png"],
		## ★龟能锁没有专属图标 —— 用 curse-debuff(它就是个 debuff)。缺图标登记在案, 不是漏了。
		["energy_lock_until", "龟能锁", "#ffcf5a", "curse-debuff-icon.png"],
		## ★真火同样没有专属图标 —— 用 burn(它就是火)。
		["true_fire_until", "真火", "#ffffff", "burn-icon.png"],
	]
	## 恐惧就是一段眩晕: 两者同时在时只写「恐惧」; 之后另有更长的眩晕才把「眩晕」也列出来。
	var _fear_end: float = minf(float(u.get("fear_until", 0.0)), float(u.get("stun_until", 0.0)))
	for t in _timed:
		var left: float = float(u.get(str(t[0]), 0.0)) - battle._t
		if str(t[0]) == "fear_until":
			left = _fear_end - battle._t
		elif str(t[0]) == "stun_until" and _fear_end > battle._t and float(u.get("stun_until", 0.0)) <= _fear_end + 0.05:
			left = 0.0
		if left > 0.0:
			chips.append(["%s %.1fs" % [str(t[1]), left], str(t[2]), sic + str(t[3])])
	## DoT 层数: 真实层数在 dot_stacks —— 2026-07-22 查过, burn_until 是零处写入的死字段,
	## 所以旧版「灼烧」chip 从来没出现过, 哪怕身上叠了 200 层。
	var _ds: Dictionary = u.get("dot_stacks", {})
	for d in [["burn", "灼烧", "#ff6b3d", "burn-icon.png"],
			["poison", "中毒", "#7ee87e", "poison-icon.png"],
			["bleed", "流血", "#ff6b6b", "bleed-icon.png"]]:
		var n: int = int(_ds.get(str(d[0]), 0))
		if n > 0:
			chips.append([Lang.t("%s %d 层") % [str(d[1]), n], str(d[2]), sic + str(d[3])])
	if float(u.get("shield", 0.0)) > 0.0:
		chips.append([Lang.t("护盾 %d") % int(u.get("shield", 0.0)), "#7fe0ff", sic + "shield-icon.png"])
	if float(u.get("_spearShieldVal", 0.0)) >= 1.0:
		chips.append([Lang.t("圣枪护盾 %d") % int(u.get("_spearShieldVal", 0.0)), "#ffc43a", sic + "shield-icon.png"])
	if float(u.get("phys_shield", 0.0)) >= 1.0:
		chips.append([Lang.t("物理护盾 %d") % int(u.get("phys_shield", 0.0)), "#f2c86a", sic + "shield-icon.png"])
	if float(u.get("magic_shield", 0.0)) >= 1.0:
		chips.append([Lang.t("魔法护盾 %d") % int(u.get("magic_shield", 0.0)), "#9a8cff", sic + "magic-shield-icon.png"])
	var flow = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6); flow.add_theme_constant_override("v_separation", 4)
	vb.add_child(flow)
	if chips.is_empty():
		## ★没有状态就【整块不占位】—— 印一行灰字"无异常状态"是在用一行高度说"这里没东西",
		##   而面板里最缺的就是高度。没状态本身就是最清楚的表达。
		flow.visible = false
		vb.visible = false
		return
	vb.visible = true
	flow.visible = true
	for ch in chips:
		var p = PanelContainer.new()
		var sb = StyleBoxFlat.new(); sb.bg_color = Color(str(ch[1])); sb.bg_color.a = 0.20
		## ★直角, 不要圆角(2026-08-17)。这条规矩我在 log 面板上写过 ——「圆角矩形是 CSS 的长相,
		##   用户说的"网页味"里就有这一条」—— 但**漏了状态签**: 面板里别处全换成硬边像素框之后,
		##   只剩这一排小签还是平滑抗锯齿的圆角胶囊, 放大一看和上下格格不入。
		sb.border_color = Color(str(ch[1])); sb.set_border_width_all(1); sb.set_corner_radius_all(0)
		sb.content_margin_left = 6; sb.content_margin_right = 8; sb.content_margin_top = 2; sb.content_margin_bottom = 2
		## ★★2026-08-17 换成九宫格签牌。上面那条注释只解决了"圆角" —— 直角之后它仍然是
		##   【1px 描边的矩形】, 也就是 CSS `border: 1px solid` 的长相。面板里别处都换成
		##   有铆钉/倒角的像素框之后, 只剩这一排签还在用描边, 放大一看还是网页味。
		## ★为什么用 `modulate_color` 而不是各做一张图: 签是**按状态染色**的
		##   (减速蓝 / 护盾青 / 形态灰…), 直接铺一张蓝色贴图会把这套配色信息吃掉。
		##   所以贴图画成【中性灰】(实测平均饱和度 0.206), 再按 ch[1] 整体染色 ——
		##   亮的倒角沿染成该状态的亮色, 暗的中心染成同色的暗底, 一张图管所有状态。
		var _csb := _nine_box(HUD_TEX + "insp-chip.png", 4, sb)
		if _csb is StyleBoxTexture:
			var _ct := _csb as StyleBoxTexture
			_ct.modulate_color = Color(str(ch[1]))
			## 内容边距要大于沿厚(实测沿含铆钉约 4~6px), 否则字压在倒角上 ——
			## 「更多属性」那一行刚栽过一次, 同一个坑不踩第二遍。
			_ct.content_margin_left = 9; _ct.content_margin_right = 9
			_ct.content_margin_top = 3; _ct.content_margin_bottom = 3
		p.add_theme_stylebox_override("panel", _csb)
		## 图标 + 文字并排(形态那条没有图标, 只有文字)
		var hb2 = HBoxContainer.new(); hb2.add_theme_constant_override("separation", 4)
		var _ip: String = str(ch[2]) if ch.size() > 2 else ""
		if _ip != "" and ResourceLoader.exists(_ip):
			var ir = TextureRect.new()
			ir.texture = load(_ip)
			ir.modulate = SkillText.stat_icon_color_of(_ip)   # 同上: 按属性固定色, 不跟文字
			ir.custom_minimum_size = Vector2(16, 16)
			ir.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ir.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ir.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			hb2.add_child(ir)
		var l = Label.new(); l.text = str(ch[0]); l.add_theme_font_size_override("font_size", UIPalette.F_SUB)
		l.add_theme_color_override("font_color", Color(str(ch[1])))
		hb2.add_child(l)
		p.add_child(hb2); flow.add_child(p)

## 状态区的重建签名 = 战斗那份(battle._status_signature) + 本文件新加的那几项。
## ★为什么要拼而不是另写一份: chips 是【签名变了才重建】的, 新加的 chip 只要没进签名,
##   它就永远停在开面板那一刻的值 —— "写进去了没人读"的反面, 一样是假功能。
##   拼上去而不是替换, 是为了让 battle._status_signature 继续留在真实调用链上
##   (它有自己的门禁 verify_dot_mitigation; 把它踢出调用链就变成"被门禁保护着的死代码")。
## ★口径: 每一项都取【chip 文字里真的会印出来的那个数】, 不是布尔位 ——
##   怒气 36→37 时 chip 文字会变, 签名也必须跟着变。
func _status_sig_own(u: Dictionary) -> String:
	var vol := 1 if bool(u.get("volcano", false)) else 0
	var vleft := int(maxf(0.0, float(u.get("volcano_until", 0.0)) - battle._t) * 10.0)   # 0.1 秒一档(chip 印一位小数)
	return "%s|%d|%d|%d|%s|%d|%d|%d" % [
		battle._status_signature(u),
		int(float(u.get("magic_shield", 0.0))) * 100000 + int(float(u.get("phys_shield", 0.0))),   # 「魔法护盾 N」「物理护盾 N」chip 印的数
		vol, vleft,
		str(u.get("two_form", "")),
		1 if bool(u.get("shell_stealth", false)) else 0,
		int(float(u.get("gold", 0.0))),
		int(float(chest_progress(u).get("value", 0.0))),   # 财宝条印的那个数(累计财宝值)
	]


func _info_chest_section(vb: VBoxContainer, u: Dictionary) -> void:
	# 财宝值随时在变(开箱随时发生), 冻在开面板那一刻的数字没意义, 所以本块自挂 0.5s 定时重建。
	# 注: 2026-07-21 起面板的 HP条/龟能条/属性行已改为每帧刷新(见 _refresh_info_panel),
	#     本块因为要【整块重建】(条目数会变)才单独用定时器, 不并进那条每帧路径。
	var sec = VBoxContainer.new()
	sec.add_theme_constant_override("separation", 6)
	sec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(sec)
	battle._fill_chest_section(sec, u)
	var t = Timer.new()
	t.wait_time = 0.5
	t.autostart = true
	t.process_mode = Node.PROCESS_MODE_ALWAYS   # 暂停时也刷(面板本来就能在暂停下看)
	## ★★2026-08-21 修冒烟间歇红 `Lambda capture at index 0 was freed`:
	##   原来这个闭包**直接捕获了 `sec` 这个 Node**。冒烟用 `inst.free()`(立即释放·最恶劣时序),
	##   而本 Timer 还是 `PROCESS_MODE_ALWAYS`(暂停也跑) ⇒ 同一帧里 sec 已没、timer 还响。
	## ★关键: 报错发生在【绑定捕获】那一刻, **函数体根本没执行** ——
	##   所以写在里面的 `is_instance_valid(sec)` 一点用都没有, 必须改成【不捕获 Node】。
	## ⇒ 节点引用挂到单位字典上(与 `u["panel_frame"]` 同一手法), 闭包只捕获
	##   Dictionary(值类型) 与 self(RefCounted, 被 Callable 引用着不会没)。
	u["_chest_sec"] = sec
	t.timeout.connect(func() -> void:
		var s2 = u.get("_chest_sec", null)
		if s2 != null and is_instance_valid(s2):
			battle._fill_chest_section(s2, u))
	sec.add_child(t)

## 第四行【技能栏】—— 被动 / 普攻 / 携带的那一个主动技, 一行一条(2026-08-16)。
##
## 每行三段: [图标 32] [技能名] [龟能消耗]。
## ★行上【不许有充能条、不许有"就绪"标记】(用户原话:「不需要什么就绪，进度条」)——
##   龟能进度已经在第二行的资源条上了, 技能行再放一遍是同一个数在同一屏说两遍。
## ★点整行 → 在这一行下面撑开一个【有边框的描述框】(用户两次说的都是"描述框");
##   一次只开一个(手风琴), 且【内联撑开不弹浮层】—— 弹层会遮战场, 违反 2026-07-18
##   定的「侧边不遮战场」。
##
## 返回 [{name, cost, icon, desc, tpl, sk}]，顺序固定: 被动 → 普攻 → 主动。
## ★斧头(小木斧召唤物)的技能格(2026-10-22 用户「可以」): 原来斧头不在龟资料表里 ⇒ 一格都没有。
##   被动 / 攻击 / 技能 三格, 与龟同一个样子。被动与主动的文字取小木斧定稿全文里的那几行
##   (SkillText.axe_panel_lines), 不另写一份。
## ★被动只占一格: 窃取护盾 + 已解锁各档的被动合在一格里(进化了就以斧头名字为题, 第一行是窃取护盾那句, 下面「【石斧】：…」逐档)。
##   (窃取那句不加「【窃取护盾】」小标题: 关键词上色会在「护盾」前插图标, 标题变成「【窃取〇护盾】」。)
##   面板内容宽 300 = 3 格(SLOT 88 × 3 + 间隙 18 × 2); 补了攻击格之后若窃取护盾 / 形态仍各占一格就是 4 格,
##   面板被撑出屏幕右边(2026-10-23 实拍铁斧: 第 4 格与最右一列属性被裁掉)。
## ★2026-10-23 补「攻击」格(用户「这里为什么没有写攻击」): 龟的攻击格取自资料表技能池第 0 条, 斧头没有资料表 ⇒ 漏了。
##   普攻按用户原话(docs/plans/20260831-用户原话-小木斧.txt 第 8 行「近战，普攻造成1ATK」)= 通用普攻
##   (RealtimeBattle3DScene.DEFAULT_BASIC, 系数 BasicConsts.DEFAULT_BASIC_COEF), 数从常量取, 不写死。
##   形态按【斧头身上钉的】_axe_pv / _axe_final 取 —— 对手的斧头显示对手自己的形态, 不读本机存档。
func _axe_entries(u: Dictionary) -> Array:
	var edef: Dictionary = DataRegistry.phase2_equipment_by_id.get(AxePanel.EID, {})
	var pv: int = int(u.get("_axe_pv", 0))
	var fin: String = str(u.get("_axe_final", ""))
	var lines: Dictionary = battle.SkillText.axe_panel_lines(edef, pv, fin)
	var icon := "res://assets/sprites/" + _AxeEvo.icon_path(pv, fin)
	## ★按结果写(用户 10-15「对局内就是按结果的写法」, 与装备卡 _open_equip_card 同一份换算):
	##   「（50% 攻击力）物理伤害」用斧头自己的攻击力算成「50 物理伤害」, 公式进卡底拆解行。
	var vars: Dictionary = battle.SkillText.build_vars(u, {})
	var out: Array = []
	var nm := str(_AxeEvo.display(pv, fin)["name"])
	var has_form: bool = str(lines["form"]) != ""
	var psrc: String = str(lines["passive"])
	if has_form:
		psrc = psrc + "\n" + str(lines["form"])
	var b: Dictionary = battle.SkillText.live_formula_bb(psrc, vars, 14)
	out.append({"name": "被动 · " + (nm if has_form else "窃取护盾"), "cost": -1.0, "icon": icon,
		"desc": str(b["body"]), "rows": b["rows"], "tpl": "", "sk": {}})
	## 模板用半角括号: 换算正则(SkillText.equip_formula_re)全角半角都认, 换算后括号整个换成结果数字;
	##   战斗界面源码字面量不许有全角括号(verify_hud_gamefeel ②)。
	var k: Dictionary = battle.SkillText.live_formula_bb(Lang.t("%s攻击当前目标，造成 (%d%% 攻击力) 物理伤害。") % [
		nm, roundi(BasicConsts.DEFAULT_BASIC_COEF * 100.0)], vars, 14)
	out.append({"name": "攻击 (普攻)", "cost": -1.0, "icon": icon,
		"desc": str(k["body"]), "rows": k["rows"], "tpl": "", "sk": {}})
	var a: Dictionary = battle.SkillText.live_formula_bb(str(lines["active"]), vars, 14)
	out.append({"name": "主动", "cost": float(_AxeEvo.ACTIVE_ENERGY), "icon": icon,
		"desc": str(a["body"]), "rows": a["rows"], "tpl": "", "sk": {}})
	return out


func _skill_bar_entries(u: Dictionary) -> Array:
	if u.get("_eq_axe", false):
		return _axe_entries(u)
	if bool(u.get("_cake_box", false)):
		return _cake_box_entries(u)
	## 11-28 其余召唤物: 读图鉴召唤物页那一份(被动 / 攻击 / 技能), 按这只的真属性算(原来一栏都不出, 装备逐件审 #9 骨哨)
	if u.get("is_summon", false):
		var _se: Array = _SummonEntries.entries(battle, u)
		if not _se.is_empty():
			return _se
	if u.has("minion_role") and not u.get("is_summon", false):
		return _minion_entries(u)
	var out: Array = []
	var id := str(u.get("id", ""))
	var pet: Dictionary = DataRegistry.pet_by_id.get(id, {})
	var pool: Array = pet.get("skillPool", [])

	# ① 被动
	var passive: Dictionary = u.get("passive", {})
	if passive is Dictionary and not (passive as Dictionary).is_empty():
		var ptpl = battle.SkillText.text_of(passive, battle._skill_detail())
		if str(u.get("id", "")) == "bamboo":
			ptpl += BambooSystem.season_note(float(u["_bamboo_season"]) if u.has("_bamboo_season") else BambooSystem.season_hp(BambooSystem.owner_side(u)))   # 本大轮已累积(11-19「说明你要显示」)
		var pic := ""
		var praw := str(DataRegistry.passive_icons.get(str(passive.get("type", "")), ""))
		if praw.ends_with(".png"):
			pic = "res://assets/sprites/" + praw
		out.append({"name": "被动 · " + str(passive.get("name", "")), "cost": -1.0, "icon": pic,
			"desc": battle._render._render_skill_text(ptpl, u, passive), "tpl": ptpl, "sk": passive,
			"two_level": _has_two_levels(passive)})

	# ② 普攻 = skillPool[0]。★【无条件】取, 不看 type。
	#
	# ★★2026-08-16 修一个"有条件隐藏"的 bug: 原来的判据是
	#     `if t0 == "physical" or t0 == "magic":` —— 只有普攻的 type 恰好是这两个字符串
	#     才建这一槽。而实测【28 只龟里有 17 只不是】(熔岩弹 lavaBolt / 一叶刃 bambooLeaf /
	#     冰锥 iceSpike / 星光弹 starBeam …), 于是六成的龟面板上【普攻那一格直接消失】,
	#     三槽变两槽、右边空一格, 而且不报任何错。实拍熔岩龟才看见。
	#   ⇒ pool[0] 按约定【就是】普攻(28 只无一例外), type 是它的实现细节, 不该拿来当过滤器。
	#     这正是用户 2026-07-21 骂过的那种病: "某些龟身上根本不出现那一行, 你无从知道它存在"。
	if not pool.is_empty() and pool[0] is Dictionary:
		var s0: Dictionary = pool[0]
		var btpl = battle.SkillText.text_of(s0, battle._skill_detail())
		out.append({"name": str(s0.get("name", "普攻")) + " (普攻)", "cost": -1.0,
			"icon": _skill_icon_path(s0),
			"desc": battle._render._render_skill_text(btpl, u, s0), "tpl": btpl, "sk": s0,
			"two_level": _has_two_levels(s0)})

	# ③ 携带的主动技(3选1 选中的那一个; 小将走独立文案表)
	if pool.is_empty():
		out.append_array(_minion_skill_entries(u))
	else:
		for t in picked_types(u):
			for sk in pool:
				if sk is Dictionary and str(sk.get("type", "")) == str(t):
					var stpl = battle.SkillText.text_of(sk, battle._skill_detail())
					out.append({"name": str(sk.get("name", t)), "cost": battle._skill_cost(u, str(t)),
						"icon": _skill_icon_path(sk),
						"desc": battle._render._render_skill_text(stpl, u, sk), "tpl": stpl, "sk": sk,
						"two_level": _has_two_levels(sk)})
					break
	## ★【多形态技能】按当前形态改写名字与图标 —— 见 SkillForms 头注。
	##   放在最后统一套一次: 上面两条分支(龟走 pool / 小将走 MinionCodex)都要覆盖,
	##   分头改就变成"同一件事记在两处"(用户 2026-08-28:「我需要根除任何分歧」)。
	_apply_forms(u, out)
	return out


## ★2026-11-04 小将的能力排按龟的规矩: 被动 | 攻击 | 技能 三格(用户「能力排被动，攻击，技能呢」)。
##   原来只有「技能 + 站位」两格(站位挪进副标题, 见 battle_hud 建副标题处)。三格的文字全取 MinionCodex 那张表,
##   图鉴小将页读的是同一张(不另写一份):
##   · 被动 = passives 里 slot=passive 的(精英「旋刃 / 铁锁 / 吞噬」三条(2026-11-05 用户「他的被动应该是有三个啊」)/ 援军「援军」);
##     多条合进被动那一格、第二条起带「【名字】：」小标题 —— 照小木斧「被动只占一格」的先例, 面板宽 300 只放得下三格。
##     近战 / 远程小将没有被动 ⇒ 被动格照样占位、写「无」、不能点(格子位置与龟一致, 不留空洞)。
##   · 攻击 = slot=basic 的(精英「长手刃」; 其余三种是通用普攻, 见 MinionCodex 表里那条的注释)。
##   · 技能 = 原来那条(_minion_skill_entries)。
##   被动 / 攻击两格没有真技能字典 ⇒ 与技能格同样带 stype(不是任何技能 type 的占位名), 小卡才算得出底部公式行。
func _minion_entries(u: Dictionary) -> Array:
	var mi: Dictionary = MinionCodex.MINION_INFO.get(MinionCodex.kind_of(u), {})
	var out: Array = []
	var pas_names: PackedStringArray = []
	var pas_descs: PackedStringArray = []
	var pas_icon := ""
	for want_slot in ["passive", "skill"]:
		for pv in mi.get("passives", []):
			var pd: Dictionary = pv
			if str(pd.get("slot", "passive")) != want_slot:
				continue
			if pas_names.is_empty():
				pas_icon = str(pd.get("icon", ""))
			pas_names.append(str(pd.get("name", "")))
			pas_descs.append(str(pd.get("desc", "")))
	## ★2026-11-05 多条被动(精英小将 3 条): 每条都带「【名字】：」小标题, 三条同一个格式(用户「把这个被动写上…按格式来」);
	##   格子图标用表里的合成图(passive_icon: 两道斜杠切三段), 只有一条时照旧用那条自己的图标。
	var pas_tpl := ""
	if pas_names.size() == 1:
		pas_tpl = pas_descs[0]
	else:
		for k in range(pas_names.size()):
			pas_tpl += ("\n" if k > 0 else "") + "【%s】：%s" % [pas_names[k], pas_descs[k]]
	if pas_names.size() > 1 and str(mi.get("passive_icon", "")) != "":
		pas_icon = str(mi["passive_icon"])
	if pas_names.is_empty():
		## role 写明是被动格(名字里不拼「被动 · 」前缀: 那是两件事拼一行, 文案规矩 verify_ui_copy ③)
		out.append({"name": "无", "role": "被动", "cost": -1.0, "icon": "", "none": true, "desc": "", "tpl": "", "sk": {}})
	else:
		out.append({"name": "被动 · " + " · ".join(pas_names), "cost": -1.0,
			"icon": ("res://assets/sprites/" + pas_icon) if pas_icon != "" else "",
			"desc": battle._render._render_skill_text(pas_tpl, u, {"type": "_minion_passive"}), "tpl": pas_tpl, "sk": {},
			"stype": "_minion_passive"})
	for pv in mi.get("passives", []):
		var bd: Dictionary = pv
		if str(bd.get("slot", "")) != "basic":
			continue
		var btpl := str(bd.get("desc", ""))
		var bic := str(bd.get("icon", ""))
		out.append({"name": str(bd.get("name", "普通攻击")) + " (普攻)", "cost": -1.0,
			"icon": ("res://assets/sprites/" + bic) if bic != "" else "",
			"desc": battle._render._render_skill_text(btpl, u, {"type": "_minion_basic"}), "tpl": btpl, "sk": {},
			"stype": "_minion_basic"})
		break
	out.append_array(_minion_skill_entries(u))
	_apply_forms(u, out)
	return out


## 小将的主动技条目(走 MinionCodex 独立文案表)。龟资料表里没有技能池的单位也走这里(找不到条目就什么都不出)。
func _minion_skill_entries(u: Dictionary) -> Array:
	var out: Array = []
	for t in u.get("active_skills", []):
		var md = MinionCodex.skill_desc(str(t))
		if md != null:
			## ★带上 stype: 小将这条分支 sk 是空字典, 而 _apply_forms 要靠 type 认多形态技
			##   (精英铁锤就走这条路 —— 它没有 pets.json 技能池)。
			var _mip := str(md.get("icon", ""))
			## ★2026-11-04 走与龟同一条渲染(用户「点到它技能里面都没按的规律走」): 原来直接贴 desc 纯文本 ⇒
			##   「400% 攻击力」不换算、伤害不上色、没有底部公式行。tpl 交给小卡算公式行(sk 为空时用 tpl)。
			var _mtpl := str(md.get("tpl", ""))
			out.append({"name": str(md["name"]), "cost": battle._skill_cost(u, str(t)),
				"icon": ("res://assets/sprites/" + _mip) if _mip != "" else "",
				"desc": battle._render._render_skill_text(_mtpl, u, {"type": str(t)}) if _mtpl != "" else str(md["desc"]),
				"tpl": _mtpl, "sk": {}, "stype": str(t)})
	return out


## 把 entries 里【多形态技能】那几条换成"当前形态"的名字/图标/简述。
##
## ★为什么改的是 entries 而不是各分支内部: 两条分支产出的字段一模一样,
##   在这里统一套 = 只有一处认识形态这件事。以后再加多形态技能, 只改 SkillForms 表。
func _apply_forms(u: Dictionary, entries: Array) -> void:
	for e in entries:
		if not (e is Dictionary):
			continue
		var ed: Dictionary = e
		var sk = ed.get("sk", {})
		## type 优先从技能字典取; 小将那条分支 sk 是空的, 回落到用名字反查行不通,
		## 所以小将分支自己把 type 塞进 "stype"(下面那处改动)。
		var stype := str((sk as Dictionary).get("type", "")) if sk is Dictionary else ""
		if stype == "":
			stype = str(ed.get("stype", ""))
		if stype == "" or not SkillForms.is_multi(stype):
			continue
		var f: Dictionary = SkillForms.current_form(u, stype)
		if f.is_empty():
			continue
		ed["name"] = str(f.get("name", ed.get("name", "")))
		var ip := "res://assets/sprites/" + str(f.get("icon", ""))
		## ★贴图没导入时 ResourceLoader.exists 是 false —— 保留原图标别换成空白
		##   (新 PNG 没 .import 文件读不到, 而且一句报错都没有; 同一坑见 _skill_icon_path 头注)。
		if ResourceLoader.exists(ip):
			ed["icon"] = ip
		ed["form_brief"] = str(f.get("brief", ""))


## 技能字典 → 图标绝对路径; 没配图标返回 ""。
## ★实测 112 条技能里 110 条有真图标(98%), 缺的两条: 凤凰「强化涅槃」、熔岩「熔岩爆发」。
## 九宫格像素框 —— 有贴图就用, 没有退回给定的 StyleBoxFlat。
##
## ★这三张是【新生成的】(PixelLab, 2026-08-16), 不复用商店那套, 也不带海底母题:
##   深蓝金属 + 青色内沿 + 四角铜铆钉。用户逐条要求过「不要复用」「不需要海底」
##   「没任何游戏味道」「血条龟能条都跟网页一样」。
## ★退回分支不是摆设: 贴图没导入时 ResourceLoader.exists 是 false(踩过 —— 新 PNG 没
##   .import 文件, 运行时读不到, 框就是没换上, 而且一句报错都没有)。
## 次要 11 项属性的整段文字。★单一出处 —— 点开、以及浮层开着时每帧刷新
##   三处都调它, 不许任何一处自己再拼一遍(手抄的副本必然落后)。
func _more_stats_text(u: Dictionary) -> String:
	var out := ""
	for r in _info_stat_rows_minor(u):
		## ★行首内联图标(2026-10-04): 原来这里只拼字, 行表里的图标路径**没人读** ——
		##   浮层是 bbcode RichTextLabel, 用与技能文案同一个长式 `[img width color]`
		##   (短式 `[img=W]` 没有 color 参数, 白模板图标会是一枚白方块)。
		var ip := str((r as Array)[0])
		if ip != "" and ResourceLoader.exists(ip):
			out += "[img width=%d color=#%s]%s[/img] " % [SkillText.ICON_PX,
				SkillText.stat_icon_color_of(ip).to_html(false), ip]
		out += str((r as Array)[1]) + char(10)
	return out


## ★2026-08-17 改成**委托**给 `UISkin.nine` —— 别的屏也要用这套九宫格,
##   两份实现迟早漂(memory: 手抄的副本必然落后)。这里只留一层薄包装,
##   调用方(本文件里 5 处)一个字不用改。
func _nine_box(tex_path: String, margin: int, fallback: StyleBox) -> StyleBox:
	return UISkin.nine(tex_path.get_file(), margin, fallback)


const HUD_TEX := "res://assets/sprites/battlehud/"



## 在给定容器里铺一层条框(九宫格)。没贴图返回 null, 调用方退回纯色底。
##
## ★★`static`(2026-09-28): 同 `_bar_fill_skin` —— 战中战报浮层的分段条要用同一道凹槽,
##   那边是 `DmgStatsPanel`。它本来就没碰过 `battle`, 静态化是零行为改动。
## ★2026-10-06: 信息面板传 insp-bar.png(新画·黑槽 + 暗棕边); 战报浮层仍用默认的 bar-frame。
static func _bar_frame(holder: Control, tex: String = "bar-frame.png") -> NinePatchRect:
	var p := HUD_TEX + tex
	if not ResourceLoader.exists(p):
		return null
	var np := NinePatchRect.new()
	np.texture = load(p)
	## ★2026-08-17 换图后重量的边距。旧图 281x29 是个**圆角胶囊**(用户原话:
	##   「血条，龟能条都跟网页一样」—— 说的就是它: CSS border-radius 进度条的长相)。
	##   新图 96x32: 四角 45° 斜切(金属倒角, 不是网页圆角) + 真黑深槽 + 上沿高光。
	##   边距是**量出来的**不是拍的: 黑槽范围 x 8..87 / y 8..22 ⇒ 框厚 左右8 上8 下9,
	##   各留 2~3px 余量把斜切角整个盖进四角块, 否则拉伸时角会被拉花。
	np.patch_margin_left = 11; np.patch_margin_right = 11
	## ★★上下 6 不是 7(2026-08-17): 条框上下沿**实测只有 5px 厚**, 7 是多给的,
	##   而边距每多 1px, 资源条就要多长 2px 才画得出框 —— 宝箱龟的余量只剩 4px,
	##   而 CI 在 Linux 上字体度量不同, 4px 足以让门禁**只在 CI 上红**。
	##   6 = 5 + 1px 保险, 既盖得住沿又不白吃高度。
	np.patch_margin_top = 6; np.patch_margin_bottom = 6
	if tex == "insp-bar.png":
		np.patch_margin_left = 4; np.patch_margin_right = 4
		np.patch_margin_top = 4; np.patch_margin_bottom = 4
		np.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	np.set_anchors_preset(Control.PRESET_FULL_RECT)
	np.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(np)
	return np


## 详情浮层 —— 点图标/点槽后【浮在信息面板自己身上】显示描述(2026-08-16)。
##
## ★为什么不是内联撑开: 撑开必然把后面的内容往下顶 ⇒ 面板超高 ⇒ 要上下滑动。
##   用户 2026-08-16:「不要向下撑开, 不希望有要上下滑动的」。
##   而且他 #21 的原话本来就是「点击图片【出现面板】后可以有按钮切换」—— 是"出现面板"。
## ★浮层只盖【信息面板自己】, 不盖战场 —— 守 2026-07-18「侧边不遮战场」。
## ★字号自适应: 放不下就 13→12→11 缩一档, 而不是开滚动条(同上, 不许滑)。
##
## 每个面板只有一个浮层, 内容按需替换 —— 天然就是"一次只开一个"。
## 给按钮套上面板自己的金属皮(2026-08-17)。
##
## ★由来: 描述浮层里的「×」和「详细 ▾」是 **Godot 默认主题的按钮** —— 圆角 3、纯色、无框,
##   是整个面板里最"没游戏味"的两个元素。实拍 3 倍放大才看清。
## ★★它们**逃过了那条网页盒门禁**: 判据先查 `has_theme_stylebox_override`,
##   而默认主题不是 override ⇒ 根本没被扫到。**判据看不见的地方就是它的盲区** ——
##   今晚第四次栽在"判据没错、被测对象不在场"上, 这次是"被测对象在判据的视野外"。
## ★用签牌贴图而不是新做一张: 签牌本来就是"凸起的金属牌", 正是按钮该有的样子;
##   而且它是今晚为这个面板做的, 不是跨屏拿别处的素材来顶。
##   三个状态靠 modulate 区分(常态/悬停亮一档/按下暗一档), 一张图管三态。
func _btn_skin(b: Button, tint: Color) -> void:
	var tex := HUD_TEX + "chip-frame.png"
	if not ResourceLoader.exists(tex):
		return
	var t: Texture2D = load(tex)
	for st in [["normal", 1.0], ["hover", 1.25], ["pressed", 0.72], ["focus", 1.0], ["disabled", 0.55]]:
		var sb := StyleBoxTexture.new()
		sb.texture = t
		sb.set_texture_margin_all(7)
		sb.modulate_color = Color(tint.r * float(st[1]), tint.g * float(st[1]), tint.b * float(st[1]), 1.0)
		sb.content_margin_left = 10; sb.content_margin_right = 10
		sb.content_margin_top = 3; sb.content_margin_bottom = 3
		b.add_theme_stylebox_override(str(st[0]), sb)


func _detail_overlay(host_panel: Control) -> Control:
	var ov = host_panel.get_node_or_null("DetailOverlay")
	if ov != null:
		return ov
	## ★★两层结构, 不是一层(2026-08-17 实拍才发现)。
	##   ⚠ 宿主是 `PanelContainer` —— **容器会强行把子节点拉满自己的内容区**,
	##     anchors / offsets 【全部失效】。原来这里写的 `offset_top = -300`(想要 300px 高)
	##     一个像素都没生效: 实拍浮层从面板顶铺到面板底(约 640px), 而内容只占顶部 20%,
	##     下面是一大片带边框的空白, 看着像没做完。
	##   ⇒ 外层 `ov` 做成【透明的普通 Control】(它被容器拉满, 无所谓, 反正看不见),
	##     真正带框的 `Box` 挂在外层里 —— 外层不是容器, 于是 anchors/offsets 才说了算,
	##     高度在 _show_detail 里按【内容实际最小高】现算(见那边)。
	ov = Control.new()
	ov.name = "DetailOverlay"
	ov.set_anchors_preset(Control.PRESET_FULL_RECT)
	ov.mouse_filter = Control.MOUSE_FILTER_STOP    # 吃掉点击, 不穿到下面的图标
	ov.visible = false
	host_panel.add_child(ov)
	var box = PanelContainer.new()
	box.name = "Box"
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color("#0b1220")
	sb.set_border_width_all(2); sb.border_color = Color("#3a5470"); sb.set_corner_radius_all(0)
	sb.content_margin_left = 12; sb.content_margin_right = 12
	sb.content_margin_top = 10; sb.content_margin_bottom = 10
	## ★上面 `sb` 的 `content_margin 12/12/10/10` **只在兜底支生效**(贴图缺失时,
	##   那时边框只有 2px, 12/10 正合适)。挂上九宫格后实际生效的是纹理边距 **20/20/20/20**
	##   —— 而这是**对的**: 面板框的框艺术本身约 14px 厚, 20 只留 6px 余量;
	##   真按 12 走文字会压在框上。(2026-08-17 实测确认, 别当成"没同步"去改。)
	box.add_theme_stylebox_override("panel", _nine_box(HUD_TEX + "panel-frame.png", 20, sb))
	box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	box.offset_left = 0.0; box.offset_right = 0.0
	box.offset_top = -300.0; box.offset_bottom = 0.0
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	ov.add_child(box)
	var vb = VBoxContainer.new()
	vb.name = "Body"
	vb.add_theme_constant_override("separation", 6)
	box.add_child(vb)
	return ov


## 把浮层内容换成这一条, 并显示出来。再点同一个图标就收起(toggle)。
func _show_detail(host_panel: Control, key: String, title: String, body: String,
		sk: Dictionary, unit: Dictionary) -> void:
	var ov := _detail_overlay(host_panel)
	if ov.visible and str(ov.get_meta("key", "")) == key:
		ov.visible = false                          # 再点一次 = 收起
		return
	ov.set_meta("key", key)
	var vb: VBoxContainer = ov.get_node("Box/Body")
	for ch in vb.get_children():
		vb.remove_child(ch); ch.queue_free()
	var hb = HBoxContainer.new(); vb.add_child(hb)
	var ttl = Label.new(); ttl.text = title
	ttl.add_theme_font_size_override("font_size", 15)
	ttl.add_theme_color_override("font_color", Color("#ffd93d"))
	ttl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(ttl)
	var cb = Button.new(); cb.text = "×"
	cb.add_theme_font_size_override("font_size", UIPalette.F_BODY)
	_btn_skin(cb, Color("#8fa4bb"))
	cb.focus_mode = Control.FOCUS_NONE
	cb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	cb.pressed.connect(func() -> void: ov.visible = false)
	hb.add_child(cb)
	var dt = RichTextLabel.new()
	dt.bbcode_enabled = true; dt.fit_content = true; dt.scroll_active = false
	## ★粗体 / 斜体字号也要设(2026-10-22): 【专名】走 [b], 只设 normal 时它回落到默认字号, 比正文大一号
	for fs in ["normal_font_size", "bold_font_size", "italics_font_size"]:
		dt.add_theme_font_size_override(fs, 13)
	dt.add_theme_color_override("default_color", Color("#c3d3e3"))
	dt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dt.text = body
	vb.add_child(dt)
	## ★装备本局统计(用户 2026-10-04「点击装备图标展示装备效果时贴在描述的下面，你可以学学lol」):
	##   紧贴描述下方一块小字, 只列非零行; 全零整块隐藏(不印「0」)。之后由 _refresh_eq_stats 每帧改字。
	_eq_stats_lbl = null
	if key.begins_with("eq:"):
		var sl = Label.new()
		sl.name = "EqStats"
		sl.add_theme_font_size_override("font_size", UIPalette.F_SUB)
		sl.add_theme_color_override("font_color", Color("#8fa4bb"))
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(sl)
		_eq_stats_lbl = sl
		_eq_stats_eid = key.substr(3)
		_eq_stats_unit = unit
		sl.text = eq_stats_text_live(unit, _eq_stats_eid)
		sl.visible = sl.text != ""
	## ★★把【屏上这个描述框】登记回 `_info_skill_lbls` —— 这里是全仓唯一知道
	##   "当前描述框是哪个节点"的地方, 所以登记只能发生在这里。
	##   · key 对上的那一条拿到 dt ⇒ 每帧刷新写它 ⇒ 屏幕上的伤害数字跟着属性变;
	##   · 其余全部置 null ⇒ 「更多属性」/「战利品」那两种 key 打开时, 技能刷新不会去碰它们
	##     (那两块有自己的刷新路径: more_stats 在 _refresh_info_panel 里单独一段)。
	for reg in battle._info_skill_lbls:
		(reg as Dictionary)["lbl"] = (dt if str((reg as Dictionary).get("key", "")) == key else null)
	## 两级切换: 只在【真有两级】的条目上出现(140 条里只有 28 条)
	if not sk.is_empty() and _has_two_levels(sk):
		var brow = HBoxContainer.new()
		brow.alignment = BoxContainer.ALIGNMENT_END
		vb.add_child(brow)
		var tb = Button.new()
		## ★★2026-09-27 去掉网页折叠控件的箭头写法。
		tb.text = "收起" if battle._skill_detail() else "详细"
		## ★★2026-09-28 这里原来挂一句 tooltip:「简明只给算好的数值; 详细展开公式与比率」。
		##   **整句删掉**, 不是改口气:
		##     ① "公式与比率"是开发者说的话, 玩家心里问的是"这数字怎么来的";
		##     ② 更根本的是 —— 它在**教玩家怎么用这个按钮**。一个按钮需要说明书
		##        就说明按钮本身没说清; 而「收起 / 详细」这两个字已经说清了。
		##        (说明性 tooltip 是网页的习惯: 桌面才有悬停, 手机上这句话谁都看不到,
		##         等于给一半用户写的说明。)
		##   ★门禁核实过: `verify_two_level_desc.gd:123` 查的是 **`tb.text`**
		##     (`begins_with("简明")/("详细")`)、而且那个 `found` 算完没人断言 —— 与 tooltip 无关。
		tb.add_theme_font_size_override("font_size", UIPalette.F_SUB)
		tb.focus_mode = Control.FOCUS_NONE
		tb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_btn_skin(tb, Color("#c2a35e"))   # 金调: 它是"看更多"的正向操作, 与灰调的关闭区分
		brow.add_child(tb)
		tb.pressed.connect(func() -> void:
			if GameState != null:
				GameState.skill_text_detail = not battle._skill_detail()
			var ntpl = battle.SkillText.text_of(sk, battle._skill_detail())
			dt.text = _skill_body_text(unit, sk, ntpl)
			## ★★2026-09-27 去掉网页折叠控件的箭头写法。
			tb.text = "收起" if battle._skill_detail() else "详细"
			_fit_detail_box(ov))
	ov.visible = true
	_fit_detail_box(ov)


## 把描述框的高度收到【内容实际需要的那么高】, 不许铺满整个面板。
##
## ★由来 2026-08-17(实拍): 描述框原来是 PanelContainer 的直接子节点, 而
##   **容器会强行把子节点拉满** ⇒ 写好的 `offset_top = -300` 一个像素都没生效,
##   浮层从面板顶铺到底(约 640px), 内容只占顶部 20%, 下面一大片带边框的空白。
## ★高度要【等一帧再量】—— RichTextLabel 的 fit_content 高度要排版完才算得出来,
##   建完当帧量到的是 0。所以这里 await 一帧再收。
func _fit_detail_box(ov: Control) -> void:
	var box: Control = ov.get_node_or_null("Box")
	if box == null:
		return
	await ov.get_tree().process_frame
	if not is_instance_valid(box) or not is_instance_valid(ov):
		return
	var want: float = box.get_combined_minimum_size().y
	## 内容太长时封顶(不许超过宿主面板的 70%), 太短时给个下限免得框比标题还矮。
	var cap: float = maxf(120.0, ov.size.y * 0.7)
	box.offset_top = -clampf(want, 90.0, cap)


## 这条技能/被动【真的有两级文案】吗?
##
## ★实测: 技能+被动共 140 条, 只有 **28 条**配了第二级(全是被动: 不屈/坚壁/生长/审判…),
##   其余 112 条 desc 是空的 —— 对它们点"详细"什么都不会变。
##   ⇒ 切换按钮【只在真有两级的条目上出现】。一个点了没反应的按钮比没有按钮更糟:
##     玩家会以为是卡了, 或者以为自己没看懂。
func _has_two_levels(sk: Dictionary) -> bool:
	var b := str(sk.get("brief", "")).strip_edges()
	var d := str(sk.get("desc", "")).strip_edges()
	return d != "" and d != b


func _skill_icon_path(sk: Dictionary) -> String:
	var ic := str(sk.get("icon", ""))
	if ic.ends_with(".png"):
		var p := "res://assets/sprites/" + ic
		if ResourceLoader.exists(p):
			return p
	return ""


func _panel_skill_entries(u: Dictionary) -> Array:
	var id = str(u.get("id", ""))
	var pet: Dictionary = DataRegistry.pet_by_id.get(id, {})
	var pool: Array = pet.get("skillPool", [])
	var out: Array = []
	# ★小将走独立文案表(pets.json 里没有 __minion__)
	if pool.is_empty():
		for t in u.get("active_skills", []):
			var md = MinionCodex.skill_desc(str(t))
			if md != null:
				var _mt := str(md.get("tpl", ""))
				out.append({"name": str(md["name"]), "tpl": _mt, "sk": {},
					"desc": battle._render._render_skill_text(_mt, u, {"type": str(t)}) if _mt != "" else str(md["desc"])})
		if not out.is_empty():
			return out
	var chosen: Array = picked_types(u)
	# 已选主动技 (按 type 在 pool 里找名/描述)
	for t in chosen:
		for sk in pool:
			if sk is Dictionary and str(sk.get("type", "")) == str(t):
				var _stpl = battle.SkillText.text_of(sk, battle._skill_detail())
				## ★首行补【龟能花费 + 还差几秒】—— 与每帧刷新走同一个 _skill_status_line,
				##   建面板那一刻与刷新之后不会是两套文字。
				out.append({"name": str(sk.get("name", t)),
							"desc": _skill_status_line(u, sk) + battle._render._render_skill_text(_stpl, u, sk),
							"tpl": _stpl, "sk": sk})
				break
	# 普攻 (skillPool[0] 一般是 physical/magic) — 补一条让面板不空
	if not pool.is_empty() and pool[0] is Dictionary:
		var s0: Dictionary = pool[0]
		var t0 = str(s0.get("type", ""))
		if t0 == "physical" or t0 == "magic":
			var _btpl = battle.SkillText.text_of(s0, battle._skill_detail())
			out.append({"name": str(s0.get("name", "普攻")) + " (普攻)",
						"desc": battle._render._render_skill_text(_btpl, u, s0),
						"tpl": _btpl, "sk": s0})
	return out

## 当前是否看详细。存 GameState → 跨场景记住(用户拍板"面板级开关, 选择记住")。


# ============================================================================
#  2026-10-06 检视面板重做: 天生+技能一行 / 19 项属性 4×5 / 点图标 → 面板左侧弹小卡
#  方案书 docs/plans/20261006-对局信息面板重做.md · 参考 docs/plans/ref/20261006-云顶装备弹窗/
# ============================================================================

const InspectCardScript = preload("res://scripts/scenes/battle/inspect_card.gd")
const _EquipStatsT = preload("res://scripts/gamedata/equip_stats.gd")
const _P2TypesT = preload("res://scripts/gamedata/phase2_types.gd")
const _SummonEntries = preload("res://scripts/scenes/battle/summon_panel_entries.gd")   # 召唤物面板三栏(11-28)   # 装备小卡标签「★  1 费  ·  羁绊」(11-28)
const STAT_COLS := 6                  # 用户 2026-10-06「改为每行显示6个属性吧」(19 项 = 6/6/6/1)
const SLOT := 88.0                    # 技能/装备槽边长(用户 10-06「稍微小一点」104→88; 触控下限 44pt = 81 视口像素)
const SLOT_GAP := 18.0                # 3×88 + 2×18 = 300 = 面板内容宽
## 装备排带满 4 件(3 件 + 盾羁绊送的圣光护盾, 它不占 UNIT_EQUIP_CAP)时的格距。
## 用户 11-20 截图「第四件呢」: 原来一排固定 88 宽 ⇒ 4×88 + 3×18 = 406 > 300, 第 4 件被面板截掉。
##   面板要求不用上下滑(verify_info_panel_fits「用户明令」)⇒ 不换行, 改成同一行缩格: 4×69 + 3×8 = 284 ≤ 300。
##   69 仍高于可点下限 32(⑤), 低于理想 81(与战利品格 54 同一档妥协)。
const EQ_GAP_TIGHT := 8.0

var _card = null                      # InspectCard, 懒建


func card():
	if _card == null:
		_card = InspectCardScript.new(battle)
	return _card


## 19 项属性, 【顺序 = 屏幕上 4×5 的顺序】(每帧刷新按下标对位改字, 别打乱)。
## 每项 [图标, 名字, 显示值, 文字色, 一句解释]。
## ★用户 2026-10-06「我们全部要放上去啊」「不要再弄更多属性这样了」: 19 项全铺, 不留「更多属性」入口。
## ★格子里只有图标 + 数字(照云顶检视面板, 不写文字标签); 名字和解释在点开的小卡里。
func _info_stat_tiles(u: Dictionary) -> Array:
	var sic := "res://assets/sprites/stats/"
	var W := Color("#e6dccb")
	var amp: float = float(u.get("damage_amp", 0.0))
	var dr: float = minf(float(u.get("damage_reduction", 0.0)), DamageMath.DR_CAP)   # 显示真实生效值(封顶 90%)
	var ls: float = float(u.get("lifesteal", 0.0)) + float(u.get("ls_bonus", 0.0))
	var crit_over: float = maxf(0.0, float(u.get("crit", 0.0)) - 1.0) * 1.5
	var def_now: int = _ti(u.get("def", 0))
	var def_gain: int = int(round(float(u.get("def", 0.0)) - float(u.get("stone_init_def", u.get("def", 0.0)))))
	var aspd: float = battle.aspd_mult(u) / maxf(0.001, float(u.get("atk_interval", 1.0)))
	var dim := Color("#7d7264")
	return [
		[sic + "atk-icon.png", "攻击", "%d" % _ti(u.get("atk", 0)), W, "攻击和大多数技能伤害的基础。"],
		[sic + "aspd-icon.png", "攻速", "%.2f" % aspd, W, "每秒攻击次数。"],
		[sic + "crit-icon.png", "暴击", _pct(minf(float(u.get("crit", 0.0)), 1.0)), W, "攻击打出暴击的几率。"],
		[sic + "crit-dmg-icon.png", "暴伤", _pct_mult(float(u.get("crit_dmg", 1.5)) + crit_over), W, "暴击时造成的伤害倍率。暴击率超过 100% 的部分会折算进来。"],
		[sic + "def-icon.png", "护甲", ("%d" % def_now) + ("+%d" % def_gain if def_gain > 0 else ""), W, "降低受到的物理伤害。"],
		[sic + "mr-icon.png", "魔抗", "%d" % _ti(u.get("mr", 0)), W, "降低受到的魔法伤害。"],
		[sic + "dmg-red-icon.png", "减伤", _pct(dr), W if dr > 0.0005 else dim, "受到的所有伤害按比例降低。"],
		[sic + "dmg-amp-icon.png", "增伤", _pct(amp), W if amp > 0.0005 else dim, "造成的所有伤害按比例提高。"],
		[sic + "range-icon.png", "射程", "%d" % int(round(_sn(battle._eff_range(u)))), W, "攻击距离。"],
		[sic + "move-icon.png", "移速", "%d" % int(round(_sn(_eff_move_spd(u)))), W, "移动速度，受减速、加速效果影响。"],
		[sic + "lifesteal-icon.png", "生命偷取", _pct(ls), W if ls > 0.0005 else dim, "造成伤害时，按比例回复自身生命。"],
		[sic + "dodge-icon.png", "闪避", _pct(float(u.get("dodge_bonus", 0.0))), W if float(u.get("dodge_bonus", 0.0)) > 0.0005 else dim, "闪避攻击的几率。"],
		[sic + "armorpen-icon.png", "护甲穿透", "%d" % _ti(u.get("armor_pen", 0.0)), W if int(u.get("armor_pen", 0.0)) > 0 else dim, "造成物理伤害时无视目标的护甲值。"],
		[sic + "magicpen-icon.png", "魔法穿透", "%d" % _ti(u.get("magic_pen", 0.0)), W if int(u.get("magic_pen", 0.0)) > 0 else dim, "造成魔法伤害时无视目标的魔抗值。"],
		[sic + "healamp-icon.png", "治疗强度", _pct_mult(BattleDamage.heal_strength(u, battle._t)), W, "治疗效果的倍率。"],
		[sic + "shieldamp-icon.png", "护盾强度", _pct_mult(BattleDamage.shield_strength(u, battle._t)), W, "护盾效果的倍率。"],
		[sic + "echarge-icon.png", "龟能充能", _pct_mult(float(u.get("echarge_perm", 1.0))), W, "龟能积攒速度倍率。龟能满时释放技能。"],
		[sic + "reflect-icon.png", "反伤", _pct(StoneSystem.reflect_of(u)), W if StoneSystem.reflect_of(u) > 0.0005 else dim, "受到伤害时，按比例反弹给攻击者。"],
		## ★「韧性」这一格拿掉了(用户 2026-10-22「拿掉」): 全游戏没有任何装备 / 龟 / 羁绊给韧性, 这一格永远是 0%。
		##   控制时长公式(battle._cc_dur)照旧保留, 韧性恒为 0 ⇒ 结果不变。
	]


## 属性 4×5 网格: 每格 = 图标(上) + 数字(下), 没有文字标签。点一格 → 左侧小卡写名字+解释。
## 返回数字 Label 数组(顺序 = _info_stat_tiles), 供每帧刷新对位改字。
func _info_stat_grid4(vb: VBoxContainer, u: Dictionary) -> Array:
	var grid := GridContainer.new()
	grid.name = "StatGrid"
	grid.columns = STAT_COLS
	grid.add_theme_constant_override("h_separation", 0)
	grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(grid)
	var out: Array = []
	var tiles: Array = _info_stat_tiles(u)
	for i in range(tiles.size()):
		var t: Array = tiles[i]
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 0)
		cell.custom_minimum_size = Vector2(50, 44)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_STOP
		cell.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		grid.add_child(cell)
		var ir := TextureRect.new()
		ir.texture = load(str(t[0])) if ResourceLoader.exists(str(t[0])) else null
		ir.modulate = SkillText.stat_icon_color_of(str(t[0]))
		ir.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ir.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ir.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ir.custom_minimum_size = Vector2(0, 22)
		ir.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(ir)
		var v := Label.new()
		v.text = str(t[2])
		v.add_theme_font_size_override("font_size", UIPalette.F_BODY)
		v.add_theme_color_override("font_color", t[3])
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(v)
		out.append(v)
		var idx := i
		cell.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_open_stat_card(u, idx, cell))
	return out


func _open_stat_card(u: Dictionary, idx: int, anchor: Control) -> void:
	var t: Array = _info_stat_tiles(u)[idx]
	var lv: Dictionary = card().open("st:%d" % idx, anchor, {
		"icon": str(t[0]), "icon_tint": SkillText.stat_icon_color_of(str(t[0])),
		"title": str(t[1]),
		"stats": [["", str(t[2]), Color("#f4ead8")]],
		"body": str(t[4]),
	})
	lv["stat_idx"] = idx


## 被动 / 普攻 / 技能 三格一行(小将同一套, 2026-11-04 起; 前排 / 后排写在副标题)。
## ★用户 2026-10-06「天生是什么鬼啊，是被动，普通攻击，和技能啊」⇒ 三格都在, 角色字就叫这三个词。
func _info_ability_row(vb: VBoxContainer, u: Dictionary) -> void:
	var entries: Array = _skill_bar_entries(u)
	var rowc := HBoxContainer.new()
	rowc.name = "AbilityRow"
	rowc.add_theme_constant_override("separation", int(SLOT_GAP))
	vb.add_child(rowc)
	battle._info_skill_lbls.clear()
	for e in entries:
		var ent: Dictionary = e
		var innate: bool = str(ent.get("name", "")).begins_with("被动 · ")
		var basic: bool = str(ent.get("name", "")).find("(普攻)") >= 0
		var role := "被动" if innate else ("攻击" if basic else "技能")
		if ent.has("role"):
			role = str(ent["role"])   # 条目自己写明是哪一格(小将没有被动时那一格「无」)
		var cell := _slot_cell(rowc, str(ent.get("icon", "")), role, _ROLE_COL[role])
		var cost: float = float(ent.get("cost", -1.0))
		if cost >= 0.0:
			_corner_text(cell.get_meta("slot"), "%d" % int(cost), Color("#ffce4d"))
		var nm := str(ent.get("name", "")).replace("被动 · ", "").replace(" (普攻)", "")
		## ★2026-11-04 没有被动的小将(近战 / 远程): 被动格照样占位、压暗、写「无」、不能点 —— 三格位置与龟一致。
		##   没配图标的格(小将的攻击 / 被动图标待出图)在格里写能力名, 不留一个只有角标的空格。
		var icon_ok: bool = str(ent.get("icon", "")) != "" and ResourceLoader.exists(str(ent.get("icon", "")))
		if not icon_ok:
			_slot_name_text(cell.get_meta("slot"), "无" if bool(ent.get("none", false)) else nm)
		if bool(ent.get("none", false)):
			var ns: Control = cell.get_meta("slot")
			ns.modulate = Color(1, 1, 1, 0.5)
			ns.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ns.mouse_default_cursor_shape = Control.CURSOR_ARROW
			continue
		var sk: Dictionary = ent.get("sk", {})
		var tpl := str(ent.get("tpl", ""))
		var k := "sk:" + nm
		battle._info_skill_lbls.append({"lbl": null, "key": k, "tpl": tpl, "sk": sk})
		var slot: Control = cell.get_meta("slot")
		slot.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
				_open_skill_card(u, k, nm, role, cost, ent, slot))
	## (原「站位」第四格 2026-11-04 起挪进副标题「友军 · 后排 · Lv N」—— 用户 10-06「小弟有前排后排」那件事仍在, 只是换了位置。)


## 格里没有图标时写能力名(居中, 两行以内; 槽左上角的角色字不动)。
func _slot_name_text(slot: Control, txt: String) -> void:
	var pl := Label.new()
	pl.text = txt
	pl.add_theme_font_size_override("font_size", UIPalette.F_SUB)
	pl.add_theme_color_override("font_color", Color("#f4ead8"))
	pl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	pl.add_theme_constant_override("outline_size", 4)
	pl.set_anchors_preset(Control.PRESET_FULL_RECT)
	pl.offset_top = 16.0
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(pl)


## ★用户 2026-10-06「普通攻击，不要叫普攻呢」⇒ 角色字写全称。
const _ROLE_COL := {"被动": Color("#c9a8ff"), "攻击": Color("#b9c4cf"), "技能": Color("#ffce4d")}


func _open_skill_card(u: Dictionary, k: String, nm: String, role: String, cost: float,
		ent: Dictionary, anchor: Control) -> void:
	var sk: Dictionary = ent.get("sk", {})
	var tpl := str(ent.get("tpl", ""))
	var body := (_skill_body_text(u, sk, tpl) if tpl != "" else str(ent.get("desc", "")))
	var tag := role
	if role == "技能" and cost >= 0.0:
		tag = Lang.t("技能 · %d 龟能") % int(cost)
	var src := str(battle.SkillText.text_of(sk, battle._skill_detail())) if not sk.is_empty() else tpl
	## 小将那条分支 sk 是空的(没有 pets.json 技能字典) ⇒ 用 stype 补一个, 否则 _skill_breakdown 见空就返回 ——
	##   2026-11-04 用户「点到它技能里面都没按的规律走」: 原来小将技能卡永远没有底部公式行。
	var bsk: Dictionary = sk if not sk.is_empty() or str(ent.get("stype", "")) == "" else {"type": str(ent["stype"])}
	var lv: Dictionary = card().open(k, anchor, {
		"icon": str(ent.get("icon", "")), "title": nm,
		"tag": tag, "tag_col": _ROLE_COL.get(role, Color("#ffce4d")),
		"body": body,
		"table": ent.get("rows", []) if ent.has("rows") else _skill_breakdown(u, bsk, src),   # 斧头那几格自带拆解行
	})
	if lv.has("body"):
		## ★2026-11-04 底部公式行也登记进来, 与正文一起每帧按当前属性重算(用户「为什么上面52，下面57」:
		##   原来只登记正文 ⇒ 开卡后加攻 / 掉攻, 正文跟着变、公式行停在开卡那一刻, 同一张卡上两个数)。
		##   斧头那几格自带拆解行(ent.rows, 不是从模板算的) ⇒ 不登记, 维持原样。
		var live_rows: bool = not ent.has("rows")
		for reg in battle._info_skill_lbls:
			var hit: bool = str((reg as Dictionary).get("key", "")) == k
			(reg as Dictionary)["lbl"] = (lv["body"] if hit else null)
			(reg as Dictionary)["tbl"] = (lv.get("table", []) if hit and live_rows else [])
			(reg as Dictionary)["bsk"] = bsk
			(reg as Dictionary)["src"] = src


## 技能数值拆解表(照云顶技能卡底部那几行:「Slash Damage: 365 = 450% ⚔ + 50% ✦」)。
## ★系数不手抄: 对模板里每个占位符的表达式, 把一项属性置 1、其余属性置 0 去求值 ⇒ 那一项的系数。
##   模板是线性的(N×ATK + M×HP …), 这样拆是精确的; 一个属性都不含的占位符(秒数/层数)不进表。
const _BREAK_STATS := [["ATK", "atk", "攻击"], ["DEF", "def", "护甲"], ["MR", "mr", "魔抗"], ["HP", "hp", "最大生命值"]]
## ★{P:} 全库只有寒冰冰锥在用(物理 / 魔法逐次交替), 拆解行原来标成「穿透伤害」是错的(2026-10-16 实拍)
const _BREAK_KIND := {"N": ["物理伤害", "val-normal"], "M": ["魔法伤害", "val-magic"],
	"T": ["真实伤害", "val-true"], "P": ["物理 / 魔法伤害", "val-pierce"], "H": ["治疗", "val-heal"],
	"S": ["护盾", "val-shield"]}


func _skill_breakdown(u: Dictionary, sk: Dictionary, tpl: String) -> Array:
	if tpl == "" or sk.is_empty():
		return []
	var re: RegEx = SkillText.token_regex()
	var base_vars: Dictionary = SkillText.build_vars(u, sk)
	var rows: Array = []
	var seen := {}
	for m in re.search_all(tpl):
		var letter := m.get_string(1)
		var expr := m.get_string(2) if letter != "" else m.get_string(3)
		## ★中性数值 {E:} 按上下文认回复 / 护盾(2026-10-15 用户「弯刀又是什么情况」: 弯刀「回复 8 生命值」拆解行里没有)。
		##   回复与护盾的数值早先统一改成了 {E:}, 只看字母就永远进不了表。
		if letter == "E":
			var before := tpl.substr(maxi(0, m.get_start() - 6), mini(6, m.get_start()))
			var after := tpl.substr(m.get_end(), 24)
			for stop in ["，", "。", "；", "\n"]:
				var k := after.find(stop)
				if k >= 0:
					after = after.substr(0, k)
			if before.contains("回复") and after.contains("生命值"):
				letter = "H"
			elif after.contains("护盾"):
				letter = "S"
		if letter == "C" or not _BREAK_KIND.has(letter):
			continue
		var terms: Array = []
		for st in _BREAK_STATS:
			if expr.find(str(st[0])) < 0:
				continue
			var c: float = _coef_of(expr, base_vars, str(st[0]))
			if absf(c) > 0.00001:
				var ip := "res://assets/sprites/stats/%s-icon.png" % str(st[1])
				terms.append("%s%% [img width=14 color=#%s]%s[/img]" % [battle._fmt_num(c * 100.0),
					SkillText.stat_icon_color_of(ip).to_html(false), ip])
		if terms.is_empty():
			continue
		var val = SkillText.eval_expr(expr, base_vars)
		var kind: Array = _BREAK_KIND[letter]
		var line := "%s: [color=%s]%s[/color] = %s" % [str(kind[0]),
			str(SkillText.VAL_HEX.get(str(kind[1]), "#ffffff")), str(val), " + ".join(terms)]
		if seen.has(line):
			continue
		seen[line] = true
		rows.append([line, ""])
	return rows


func _coef_of(expr: String, vars: Dictionary, stat: String) -> float:
	expr = SkillText._sub_consts(expr)   # {N:StoneSystem.X*ATK} 这类先把代码常量换成数
	var v1 := vars.duplicate()
	var v0 := vars.duplicate()
	for st in _BREAK_STATS:
		v1[str(st[0])] = 0
		v0[str(st[0])] = 0
	v1[stat] = 1
	return _eval_raw(expr, v1) - _eval_raw(expr, v0)


func _eval_raw(expr: String, vars: Dictionary) -> float:
	var e := Expression.new()
	var names := PackedStringArray(vars.keys())
	if e.parse(expr, names) != OK:
		return 0.0
	var r = e.execute(vars.values(), null, false)
	if e.has_execute_failed() or not (r is float or r is int):
		return 0.0
	return float(r)


## 一个正方槽 + 槽下一行小字(角色)。返回外层 cell, 槽本身挂在 meta "slot"。
func _slot_cell(row: HBoxContainer, icon: String, role: String, role_col: Color) -> VBoxContainer:
	var cell := VBoxContainer.new()
	cell.add_theme_constant_override("separation", 2)
	row.add_child(cell)
	var slot := PanelContainer.new()
	slot.add_theme_stylebox_override("panel", _insp_slot_box())
	slot.custom_minimum_size = Vector2(SLOT, SLOT)
	slot.mouse_filter = Control.MOUSE_FILTER_STOP
	slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	cell.add_child(slot)
	cell.set_meta("slot", slot)
	if icon != "" and ResourceLoader.exists(icon):
		var ir := TextureRect.new()
		ir.texture = load(icon)
		ir.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ir.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ir.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ir.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(ir)
	## 角色字(天生/技能/站位)压在槽左上角, 不另占一行(面板高度要留给 19 格属性)。
	var rl := _corner_text(slot, role, role_col, true)
	rl.set_anchors_preset(Control.PRESET_TOP_LEFT)
	rl.offset_left = 3.0; rl.offset_right = 60.0
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return cell


## 槽右下角的小字(龟能消耗 / 装备星级)。
func _corner_text(slot: Control, txt: String, col: Color, top: bool = false) -> Label:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(holder)
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", UIPalette.F_SUB)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
	l.add_theme_constant_override("outline_size", 4)
	l.set_anchors_preset(Control.PRESET_TOP_RIGHT if top else Control.PRESET_BOTTOM_RIGHT)
	l.offset_left = -60.0; l.offset_right = -3.0
	if top:
		l.offset_top = 1.0; l.offset_bottom = 17.0
	else:
		l.offset_top = -18.0; l.offset_bottom = -1.0
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(l)
	return l


## 按费用上色的装备槽框: 暗底 + 2px 费用色边(直角·像素硬边) + 外圈 1px 黑。
func _cost_slot_box(cost: int) -> StyleBox:
	var f := StyleBoxFlat.new()
	f.bg_color = Color("#0c0907")
	f.set_border_width_all(2)
	f.border_color = battle._equip_cost_color(cost)
	f.set_corner_radius_all(0)
	f.shadow_color = Color(0, 0, 0, 1); f.shadow_size = 1
	f.set_content_margin_all(6)
	return f


## 新槽框(insp-slot.png · 新画: 素色暗底 + 一道暗棕边)。缺图退回纯色。
func _insp_slot_box() -> StyleBox:
	var p := HUD_TEX + "insp-slot.png"
	if ResourceLoader.exists(p):
		var t := StyleBoxTexture.new()
		t.texture = load(p)
		t.set_texture_margin_all(6)
		t.set_content_margin_all(6)
		return t
	var f := StyleBoxFlat.new()
	f.bg_color = Color("#0c0907")
	f.set_border_width_all(2); f.border_color = Color("#2a2018")
	return f


## 装备小卡(照用户屏幕上那张云顶装备卡: 图标+名字 → 属性行 → 细线 → 效果 → 灰斜体脚注), 再加「本局」统计。
## 属性名 → 图标: 搬到 InspectCard.EQ_STAT_ICON(商店的装备小卡也读它, 2026-10-18)。
const _EQ_STAT_ICON := InspectCard.EQ_STAT_ICON


func _open_equip_card(u: Dictionary, eid: String, star: int, anchor: Control, ck: String = "") -> void:
	if ck == "":
		ck = eid
	var edef: Dictionary = DataRegistry.phase2_equipment_by_id.get(eid, {})
	var img := str(edef.get("img", ""))
	var stats: Array = []
	for kv in _EquipStatsT.stat_lines(eid, star):
		var ik := str(_EQ_STAT_ICON.get(str(kv[0]), ""))
		var ip := ("res://assets/sprites/stats/%s-icon.png" % ik) if ik != "" else ""
		stats.append([ip, str(kv[1]) if ip != "" else "%s %s" % [Lang.t(str(kv[0])), kv[1]], Color("#f4ead8")])
	var st_txt := eq_stats_text_live(u, ck)   # 本局统计按这一件(份号)取
	## ★对局里按结果写(用户 10-15「对局内就是按结果的写法」): 正文只留这一星的数、公式换成穿戴者算出来的结果,
	##   公式进拆解行(与龟技能卡底部同一个样子)。图鉴那边没有穿戴者, 写公式不写结果。
	var lvars: Dictionary = SkillText.build_vars(u, {})
	## 「消耗龟能 X 倍」类(118 羊皮咒卷): 龟能消耗 = 面板龟能条的上限(当前这一招, 含禁咒全书减的量)
	var _acts: Array = u.get("active_skills", [])
	if not battle._is_passive_pick(u) and _acts.size() > 0:
		lvars["EN_COST"] = float(_energy_state(u, str(_acts[0]))[1])
	var live: Dictionary = SkillText.equip_live_bb(edef, star, lvars, 14)
	var lv: Dictionary = card().open("eq:" + eid, anchor, {
		"icon": ("res://assets/sprites/" + img) if img.ends_with(".png") else "",
		"title": str(edef.get("name", eid)),
		"icon_border": battle._equip_cost_color(int(edef.get("cost", 1))),
		"frame_col": battle._equip_cost_color(int(edef.get("cost", 1))),
		"title_col": battle._equip_cost_color(int(edef.get("cost", 1))),
		## 11-28 标签与背包 / 商店卡同一种写法「★  1 费  ·  羁绊」(原来只写星)
		"tag_bb": "[color=#ffd93d]%s[/color]  %s%s" % ["★".repeat(clampi(star, 1, 3)), CostTag.mark(int(edef.get("cost", 1))),
			("  ·  " + _P2TypesT.types_label(eid)) if _P2TypesT.types_label(eid) != "" else ""], "tag_col": Color("#e8dcc4"),
		"stats": stats,
		"body": str(live["body"]),
		"table": live["rows"],
		"extra_title": "本局",
		"extra": st_txt if st_txt != "" else EQ_STATS_EMPTY,
	})
	if lv.has("extra"):
		_eq_stats_lbl = lv["extra"]
		_eq_stats_eid = ck
		_eq_stats_unit = u


## 072 蛋糕盒: 携带者化为礼盒期间, 技能格换成礼盒的(11-29 用户「头像和…技能面板都应该是礼盒的」)。
##   被动 = 嘲讽(每个锁定者 +护甲魔抗); 攻击 = 礼盒攻击; 技能 = 蛋糕法阵(固定 EqFoodBatch.BOX_FIELD_EN 龟能, 与分裂出的蛋糕礼盒相同)。
func _cake_box_entries(u: Dictionary) -> Array:
	var si: int = clampi(int(u.get("_cake_si", 0)), 0, 2)
	var lure := Lang.t("嘲讽附近所有敌人。每有一个敌人以礼盒为目标，获得 {C:EqFoodBatch.BOX_RES_PER_LOCKER[%d]} 护甲和魔抗。") % si
	var field := Lang.t("在身边展开蛋糕法阵，法阵跟随蛋糕礼盒，持续 {C:EqFoodBatch.BOX_FIELD_SEC} 秒，每秒为其中的友军回复 {C:EqFoodBatch.BOX_FIELD_HEAL[%d]} 生命值和 {C:EqFoodBatch.BOX_FIELD_ENERGY[%d]} 龟能。") % [si, si]
	var btpl := Lang.t("礼盒的攻击造成 {N:EqFoodBatch.BOX_HIT_COEF*ATK} 物理伤害。")
	var out: Array = []
	out.append({"name": "嘲讽", "role": "被动", "cost": -1.0, "icon": "res://assets/sprites/passive/summon-cake-lure-icon.png",
		"desc": battle._render._render_skill_text(lure, u, {}), "tpl": lure, "sk": {}, "stype": "summon"})
	out.append({"name": "礼盒攻击 (普攻)", "role": "攻击", "cost": -1.0, "icon": "res://assets/sprites/skills/summon-cake-bump.png",
		"desc": battle._render._render_skill_text(btpl, u, {}), "tpl": btpl, "sk": {}, "stype": "summon"})
	out.append({"name": "蛋糕法阵", "role": "技能", "cost": SkillText.class_script("EqFoodBatch").BOX_FIELD_EN, "icon": "res://assets/sprites/passive/summon-cake-field-icon.png",
		"desc": battle._render._render_skill_text(field, u, {}), "tpl": field, "sk": {}, "stype": "summon"})
	return out
