extends Node
## DEV 工具(不是门禁·`_` 前缀所以 run-tests 不会自动收录): 给【战斗内信息面板】截图。
##
## 由来 2026-08-16: 面板素材迭代要求"生成 → 接上 → 实拍 → 自己看图 → 再改",
## 而战斗场的 SELFSHOT 拍的是整场战斗、面板默认没开 ⇒ 拍不到我要看的东西。
## 这个 harness 只做一件事: 开一只配好装备/技能的龟的面板, 定住, 存 PNG。
##
## 跑法:
##   SHOT_OUT=res://_panel.png SHOT_PET=basic \
##     <godot> --path . res://tests/_shot_info_panel.tscn --position 5000,5000 --resolution 1280x720
##
## ★不能用 --headless: 无头拿不到视口纹理(存出来是全黑)。
## ★不走 tween/演出: 面板搭完直接 `_refresh_info_panel()` 同步刷一次再拍(CLAUDE.md §3.5)。

const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")


func _ready() -> void:
	await get_tree().process_frame
	RB.DEBUG_EDIT = true
	var s = RB.new()
	add_child(s)
	await get_tree().process_frame
	await get_tree().process_frame

	var pet := "basic"
	if OS.has_environment("SHOT_PET"):
		pet = OS.get_environment("SHOT_PET")
	var c: Vector2 = s.ARENA.position + s.ARENA.size * 0.5
	## SHOT_SIDE=right: 敌方单位的面板 —— 血条与副标题取阵营色(绿/红), 标题写"敌方"。
	##   28 只的门禁循环**全是 left 生成的**, 这一支从没验过。
	var _side := OS.get_environment("SHOT_SIDE")
	## SHOT_PET=__minion__ (+SHOT_ROLE=back): 小将面板 —— 多一格「前排/后排」(2026-10-06)。
	var _spec: Dictionary = {"minion": true, "role": OS.get_environment("SHOT_ROLE") if OS.has_environment("SHOT_ROLE") else "front", "level": 3} if pet == "__minion__" else {}
	## SHOT_ROLE=elite(2026-11-04): 精英小将是「前排 + elite 旗」(与 backend 阵容 spec 同形), 不是第三种 role。
	if str(_spec.get("role", "")) == "elite":
		_spec["role"] = "front"
		_spec["elite"] = true
	## SHOT_LEVEL=6: 强制等级(走 GameState.debug_level, 与调试场同一个口) —— 和背包属性小卡对数时两边要同级。
	if OS.has_environment("SHOT_LEVEL"):
		get_node("/root/GameState").debug_level = int(OS.get_environment("SHOT_LEVEL"))
	var u: Dictionary = s._spawn._make_unit(pet, "right" if _side == "right" else "left", c, _spec)

	## 把这只龟喂饱, 让面板【每一行都有东西可画】——
	## 空面板拍出来看不出素材好坏(条是空的、槽是空的), 等于没拍。
	u["hp"] = float(u.get("maxHp", 1000)) * 0.62
	## ★龟能【不是 u["energy"]】—— 它由 `_energy_state` 从技能冷却进度推出来
	##   (rdy = cooldown_ready(剩余, 满冷却), 显示值 = rdy × 消耗)。
	##   我一开始写 u["energy"]=46, 拍出来一直是 0/80 —— 喂错字段, 图上看着像"条是空的"。
	for _t in (u.get("active_skills", []) as Array):
		var _full: float = s._skill_cd(u, str(_t))
		(u["skill_cd"] as Dictionary)[str(_t)] = _full * 0.45   # 剩 45% 冷却 ⇒ 龟能约 55%
	## ★按【这只龟自己的】专属资源喂 —— 一只龟最多只有一种。
	##   给所有龟都塞怒气会拍出"星际龟/赌神龟也有怒气条"的假象, 看图时会误判。
	if OS.has_environment("SHOT_RES"):
		match pet:
			"lava":    u["rage"] = 30.0
			"space":   u["star_energy"] = float(u.get("maxHp", 1000)) * 0.18
			## ⚠★2026-08-17: 原来写的是 `shell_storage` / `bubble_val` —— **全仓 0 次出现**,
			##   是凭空编的字段名(面板读 `store_energy` / `bubble_store`)。
			##   后果: 这两只龟截出来的图【少了一整行专属资源】, 而我拿这种图判"版式对不对"。
			##   同一个错在三个地方各写了一遍(门禁 / 高度探针 / 本工装) —— 抄的时候连错一起抄。
			"shell":   u["store_energy"] = float(u.get("maxHp", 1000)) * 0.25
			"bubble":  u["bubble_store"] = float(u.get("maxHp", 1000)) * 0.5
			"chest":   u["dmg_dealt"] = 800.0
			"fortune": u["gold"] = 37.0
	## SHOT_VOLCANO=1: 熔岩龟【变身后】的分支 —— 面板里唯一一处"资源行让位给形态签"
	##   (`_resource_bars` 里: `if rage > 0 and not volcano` ⇒ 火山形态下怒气条不画,
	##    因为那时 rage 被 _sim_step 复用成倒计时百分比, 挂"怒气"是骗人)。
	##   这个分支今晚一直没验过, 而它会同时改变**两处**版式(少一条资源条 + 多一个形态签)。
	if OS.has_environment("SHOT_VOLCANO"):
		u["volcano"] = true
		u["volcano_until"] = s._t + 4.7
	## ★装备的真格式是 [{id, star}] 的字典数组, 不是 id 字符串数组 ——
	##   喂错格式会让产品代码 `e as Dictionary` 每只龟报一次 cast 错误(实测 28 条),
	##   而断言照样全绿: 这是【测试数据错】伪装成产品报错, 门禁的致命正则才逮住它。
	## SHOT_NOEQ=1: **一件装备都不带** —— 开局就是这样, 也是玩家最常看到的那一屏,
	##   而今晚每一张截图都喂了三件 ⇒ **空槽长什么样我一次都没看过**。
	##   (产品代码里写着"空槽画灰框", 但"写着"不等于"画出来是对的"。)
	## SHOT_EQ=1: 换成带局内读数的三件(087 压载舱 / 083 连击层 / 093 香火石刻痕)
	## SHOT_EQIDS=p2eq_006:2,p2eq_011:1 —— 指定带哪几件、几星(2026-10-15 截千刃风暴的面板描述)
	if OS.has_environment("SHOT_EQIDS"):
		var _lst: Array = []
		for _p in OS.get_environment("SHOT_EQIDS").split(","):
			var _kv := _p.split(":")
			_lst.append({"id": _kv[0], "star": int(_kv[1]) if _kv.size() > 1 else 1})
		u["equips"] = _lst
	elif OS.has_environment("SHOT_NOEQ"):
		u["equips"] = []
	elif OS.has_environment("SHOT_EQN"):
		## SHOT_EQN=n: 只带 n 件 —— **混合场景**(装了几件、还空几格)才是"空槽要不要压暗"
		##   真正起作用的地方; 全空或全满都看不出差别。
		var _n := int(OS.get_environment("SHOT_EQN"))
		var _pool: Array = [{"id": "p2eq_087", "star": 2}, {"id": "p2eq_083", "star": 3},
			{"id": "p2eq_093", "star": 1}]
		u["equips"] = _pool.slice(0, clampi(_n, 0, 3))
	elif OS.has_environment("SHOT_EQ"):
		u["equips"] = [{"id": "p2eq_087", "star": 2}, {"id": "p2eq_083", "star": 3},
			{"id": "p2eq_093", "star": 1}]
		var _gs = s._equip_sys._gadget_sys
		for _q in range(4):
			_gs.tick_unit(u, 0.5)
		s._damage._apply_damage(u, 300, Color.WHITE)
		for _q2 in range(2):
			_gs.tick_unit(u, 0.5)
	else:
		u["equips"] = [{"id": "p2eq_004", "star": 2}, {"id": "p2eq_021", "star": 1},
			{"id": "p2eq_040", "star": 3}]
	if OS.has_environment("SHOT_STATUS"):
		u["slow_until"] = s._t + 99.0
		u["slow_mult"] = 0.6
		u["burn_stacks"] = 7.0
		u["shield"] = 240.0

	s._units.clear()
	s._units.append(u)
	## SHOT_LOOT=dagger,crown…(2026-10-22): 装备属性 + 宝箱战利品都【真加到单位上】再拍 ——
	##   走战斗开局同一组函数(EquipStatsApply._eq_apply_one_stats / ChestSystem._chest_apply_treasure),
	##   用来对照背包属性小卡与对局面板是不是同一个数。不带这个开关时装备只挂在格子上(老行为不变)。
	if OS.has_environment("SHOT_LOOT"):
		for _e in (u.get("equips", []) as Array):
			s._equip_sys._stats._eq_apply_one_stats(u, str((_e as Dictionary)["id"]), int((_e as Dictionary).get("star", 1)))
		## 宝箱账起点 = 存档(真实对局左方就是这样起账; 开发工具场默认空账) ⇒ 走登场同一条回装(spawn_loot → _chest_apply_treasure)
		##   ⇒ 面板上「财宝 已开 x/5」与「战利品 x/5」读的是同一本账
		var _lg: Dictionary = s._chest_sys._ledger_of(str(u["side"]))
		_lg["base_won"] = Array(OS.get_environment("SHOT_LOOT").split(",", false))
		_lg["base_value"] = float(OS.get_environment("SHOT_CHEST_VALUE")) if OS.get_environment("SHOT_CHEST_VALUE").is_valid_float() else 0.0
		for _tl in s._chest_sys.spawn_loot(u):
			s._chest_sys._chest_apply_treasure(u, str(_tl))
		s._recalc_stats(u)
		print("[SHOT_LOOT] 攻击 %.1f 护甲 %.1f 魔抗 %.1f 生命 %.1f 暴击 %.3f 暴伤 %.3f" % [float(u["atk"]), float(u["def"]),
			float(u["mr"]), float(u["maxHp"]), float(u["crit"]), float(u["crit_dmg"])])
	if OS.has_environment("SHOT_MELEE") and pet == "two_head":   # 变脸龟近战形态(2026-10-07)
		s._two_head_sys._two_head_after_cast(u, null)
	s._edit_mode = false
	s._over = false
	s.set_process(false)

	s._hud._show_unit_info_panel(u)
	s._info_sys._refresh_info_panel()
	for _i in range(6):
		await get_tree().process_frame

	## 临时探针: 描述浮层 Box 的【真实内容边距】—— 代码里兜底写 12/12/10/10,
	## 但九宫格接手后 StyleBoxTexture 的 content_margin 默认取纹理边距。量一下到底是多少。
	if OS.has_environment("SHOT_BOXPAD"):
		var _ovp = s._info_panel.get_node_or_null("DetailOverlay")
		var _bx = null if _ovp == null else _ovp.get_node_or_null("Box")
		if _bx != null:
			var _sbx = (_bx as Control).get_theme_stylebox("panel")
			print("[BOXPAD] 类型=%s  左%.0f 右%.0f 上%.0f 下%.0f" % [_sbx.get_class(),
				_sbx.get_margin(SIDE_LEFT), _sbx.get_margin(SIDE_RIGHT),
				_sbx.get_margin(SIDE_TOP), _sbx.get_margin(SIDE_BOTTOM)])
		else:
			print("[BOXPAD] 浮层没开")

	if OS.has_environment("SHOT_TEXT"):
		print("--- 面板里所有可见文本 ---")
		var q3: Array = [s._info_panel]
		var seen3: Array = []
		while not q3.is_empty():
			var n3: Node = q3.pop_back()
			if n3 is Label and (n3 as Control).is_visible_in_tree():
				var t3 := str((n3 as Label).text).strip_edges()
				if t3 != "" and not seen3.has(t3):
					seen3.append(t3)
			for c3 in n3.get_children():
				q3.append(c3)
		for t4 in seen3:
			print("   |%s|" % t4)

	if OS.has_environment("SHOT_FONTS"):
		print("--- 面板里所有 Label 的字号 ---")
		var fs: Dictionary = {}
		var q: Array = [s._info_panel]
		while not q.is_empty():
			var n: Node = q.pop_back()
			if n is Label and (n as Control).is_visible_in_tree():
				var sz: int = (n as Label).get_theme_font_size("font_size")
				var t := str((n as Label).text).replace("
", " ").substr(0, 14)
				if not fs.has(sz): fs[sz] = []
				(fs[sz] as Array).append(t)
			for ch2 in n.get_children():
				q.append(ch2)
		var keys: Array = fs.keys()
		keys.sort()
		keys.reverse()
		for k in keys:
			var arr: Array = fs[k]
			print("   %2dpx ×%-3d  %s" % [k, arr.size(), " | ".join(arr.slice(0, 5))])

	## ★量, 不要眯眼看图。把面板里每个可见 Control 的【矩形 + 文字】打出来 ——
	##   "属性区不见了"这种判断, 靠看截图会判反(我已栽过一次), 靠这份清单不会。
	if OS.has_environment("SHOT_TREE"):
		print("--- 面板节点树(rect / 文字) ---")
		var stack: Array = [[s._info_panel, 0]]
		while not stack.is_empty():
			var it: Array = stack.pop_back()
			var n: Node = it[0]
			var d: int = it[1]
			if n is Control:
				var cc := n as Control
				var r := cc.get_global_rect()
				var tx := ""
				if n is Label: tx = str((n as Label).text)
				elif n is RichTextLabel: tx = str((n as RichTextLabel).get_parsed_text())
				## ★宽度失控要看 combined_minimum_size, 不能看 rect ——
				##   rect 里所有 EXPAND_FILL 的孩子都会跟着撑成一样宽,
				##   看 rect 只能看到"大家都 380", 看不到【是谁要求 380 的】。
				var ms := cc.get_combined_minimum_size()
				print("%s%s [%.0f,%.0f %.0fx%.0f] min=%.0fx%.0f vis=%s  %s" % [
					"  ".repeat(d), n.get_class(), r.position.x, r.position.y,
					r.size.x, r.size.y, ms.x, ms.y,
					str(cc.is_visible_in_tree()), tx.replace("\n", "⏎")])
			var kids := n.get_children()
			for i in range(kids.size() - 1, -1, -1):
				stack.append([kids[i], d + 1])

	## SHOT_CARD=sk0|sk1|eq0|eq1|st3 …: 2026-10-06 新的左侧小卡 —— 走真点击(向槽发 gui_input), 不直接调建卡函数。
	if OS.has_environment("SHOT_CARD"):
		var want := OS.get_environment("SHOT_CARD")
		var row_name: String = str({"sk": "AbilityRow", "eq": "EquipRow", "st": "StatGrid", "lo": "LootRow"}.get(want.substr(0, 2), ""))   # lo = 宝箱龟战利品格(11-29)
		var row: Node = s._info_panel.find_child(row_name, true, false)
		var idx := int(want.substr(2))
		var tgt: Control = null
		if row != null and idx < row.get_child_count():
			tgt = row.get_child(idx) as Control
			if tgt.has_meta("slot"):
				tgt = tgt.get_meta("slot") as Control
		if tgt == null:
			print("[SHOT_CARD] 找不到 ", want)
		else:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = true
			tgt.gui_input.emit(ev)
			for _k in range(4):
				await get_tree().process_frame

	## SHOT_DETAIL=skill|equip|more: 顺带把【点开后的描述浮层】也打开再拍 ——
	## 我修好了"点得动"(见 _info_passthrough 的注释), 但点开长什么样一直没拍过。
	if OS.has_environment("SHOT_DETAIL"):
		var which := OS.get_environment("SHOT_DETAIL")
		var ents: Array = s._info_sys._skill_bar_entries(u)
		if which == "skill" and ents.size() > 0:
			var e0: Dictionary = ents[ents.size() - 1]
			s._info_sys._show_detail(s._info_panel, "skill_shot", str(e0.get("name", "")),
				str(e0.get("desc", "")), e0, u)
		elif which == "equip":
			## ★装备详情浮层 —— 注释里写了 `equip` 这一支, 但**一直没实现**(小号的"写了没人读")。
			##   它吃的是 `effectDesc1`, 也就是今晚断过行的那批文案 ⇒ 是核对断行效果的正路。
			##   口径与产品一致: 标题 = 名+星, 正文 = effectDesc1 原样(见 info_panel.gd:833)。
			var eid := OS.get_environment("SHOT_EQID")
			if eid == "":
				eid = "p2eq_017"
			var edef: Dictionary = {}
			for _e in DataRegistry.phase2_equipment:
				if str((_e as Dictionary).get("id", "")) == eid:
					edef = _e as Dictionary
					break
			## SHOT_EQSTATS=1: 给第一件填一份本局统计, 走【真点击】第一个装备槽, 拍「描述下方的统计块」(2026-10-04 ①)
			if OS.has_environment("SHOT_EQSTATS"):
				var e0id := str(((u.get("equips", []) as Array)[0] as Dictionary).get("id", ""))
				u["_st_eq"] = {e0id: {"phy": 1834.0, "mag": 0.0, "tru": 412.0, "heal": 0.0, "shield": 650.0}}
				var q5: Array = [s._info_equip_box]
				while not q5.is_empty():
					var n5: Node = q5.pop_front()
					if n5 is PanelContainer and not (n5 as Control).gui_input.get_connections().is_empty():
						var ev5 := InputEventMouseButton.new()
						ev5.button_index = MOUSE_BUTTON_LEFT; ev5.pressed = true
						(n5 as Control).gui_input.emit(ev5)
						break
					q5.append_array(n5.get_children())
			else:
				s._info_sys._show_detail(s._info_panel, "eq:" + eid,
					"%s %s" % [str(edef.get("name", eid)), "★★★"],
					str(edef.get("effectDesc1", "")), {}, u)
		elif which == "more":
			## ★走产品那一份(`_more_stats_text`, 带行首图标) —— 原来这里手抄了一份只拼字的, 拍不到图标。
			var mtxt: String = s._info_sys._more_stats_text(u)
			s._info_sys._show_detail(s._info_panel, "more_stats", "更多属性", mtxt, {}, u)
		elif which == "loot":
			## SHOT_LOOT=rum,stone,…: 宝箱龟「战利品」浮层(2026-10-22 改成每件图标 + 名字 + 说明)。走产品同一个取正文口。
			var owned: Dictionary = {}
			for _t in OS.get_environment("SHOT_LOOT").split(",", false):
				owned[str(_t)] = true
			s._info_sys._show_detail(s._info_panel, "chest_loot", "战利品 %d/5" % owned.size(),
				s._chest_sys.loot_detail_text(owned), {}, u)
		for _j in range(8):
			await get_tree().process_frame

	## SHOT_BOXPAD=1: 打印描述浮层 Box 的【真实内容边距】。
	##   由来: 建 Box 时兜底 StyleBoxFlat 上写着 content_margin 12/12/10/10, 但 `_nine_box`
	##   换成 StyleBoxTexture 之后**没人把它补回去** —— 而 StyleBoxTexture 的 content_margin
	##   默认取纹理边距(这里 20)。⇒ 代码写的和实际生效的可能不是一回事, 量了才知道。
	##   ★必须放在 SHOT_DETAIL **之后** —— 浮层是点开才建的, 放前面永远量到"没开"。
	##     (第一版就放前面了, 靠脚本里那句 `assert 锚点在 SHOT_DETAIL 之后` 当场拦住。)
	##   ★★【2026-08-17 已查明, 结论: 不是 bug, 别再查一遍】实测 20/20/20/20。
	##     我一度判成"死承诺"(代码写 12/10、实际 20), 再量一步就翻回来了 ——
	##     **面板框的框艺术本身约 14px 厚**(内沿亮线在 x=7~8、暗框延到 x≈13),
	##     内容边距 20 只留 6px 余量; 真按 12 走, **文字会压在框艺术上**。
	##     ⇒ 兜底那份 12/10 是给【2px 描边的 StyleBoxFlat 兜底支】用的, 在它自己那支里对;
	##       贴图支用 20 也对。**两支各自正确, 不是死代码。**
	if OS.has_environment("SHOT_BOXPAD"):
		var _ovp = s._info_panel.get_node_or_null("DetailOverlay")
		var _bx = null if _ovp == null else _ovp.get_node_or_null("Box")
		if _bx != null:
			var _sbx = (_bx as Control).get_theme_stylebox("panel")
			print("[BOXPAD] 类型=%s  左%.0f 右%.0f 上%.0f 下%.0f" % [_sbx.get_class(),
				_sbx.get_margin(SIDE_LEFT), _sbx.get_margin(SIDE_RIGHT),
				_sbx.get_margin(SIDE_TOP), _sbx.get_margin(SIDE_BOTTOM)])
		else:
			print("[BOXPAD] 浮层没开")

	var out := DevOut.path("panel.png")
	if OS.has_environment("SHOT_OUT"):
		out = DevOut.prep(OS.get_environment("SHOT_OUT"))
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(out)
	print("[SHOT] 面板 → %s (%dx%d)" % [out, img.get_width(), img.get_height()])
	get_tree().quit()
