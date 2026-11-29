class_name CodexList
extends RefCounted
## 图鉴·左栏列表行构建(龟/装备/状态/分组头/简单行·back_button和共享_add_text/image/portrait/rect留主场景)
## 类内名不变;外部名加 battle.

var host

## ★★图标贴图缓存(2026-08-01 修「点装备那里会卡一下」, 用户报)。
## 实测: 切到"装备"页签一次阻塞 179~208 ms(其余页签只要 6~38 ms) —— 60fps 下卡住十几帧。
## 根因: 装备页 67 行每行 load() 一张 PNG 图标; 而【行被 free 后贴图引用归零 → 被逐出 Godot 的
##   资源缓存 → 下次切回来 67 张全部重新从盘上读】, 所以第二次切也照样慢(实测第2轮 179ms)。
## ★用 static 常驻持有引用, 贴图就不会被逐出。67 张 UI 小图, 内存代价可忽略。
static var _tex_cache: Dictionary = {}

static func _icon(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path)
	_tex_cache[path] = t      # ★不存在也记下来 —— 否则每次都要再问一次文件系统
	return t


## 预热图标缓存: 把"首次进装备页要读 67 张 PNG"那 200ms 摊到开图鉴之后的若干帧里。
## ★缓存解决的是【第二次以后】(206→13ms), 第一次该读的盘还是要读 —— 只能提前、分帧读, 不能省。
## ★每帧只读 PER_FRAME 张: 读满一帧就让出去, 保证任何一帧都不会明显变长。
## ★每帧读几张: 实测每张 PNG 约 3ms。6 张/帧时预热期最大单帧 47ms(60fps 一帧只有 16.7ms)——
##   那只是把卡顿从"点装备那一下"挪到了"刚进图鉴那几帧", 没解决问题。2 张/帧才压得住。
const WARM_PER_FRAME := 2

func warm_icons(tree: SceneTree) -> void:
	var paths: Array = []
	for eq in DataRegistry.phase2_equipment:
		if not (eq is Dictionary):
			continue
		var img: String = str(eq.get("img", ""))
		if img.ends_with(".png"):
			paths.append("res://assets/sprites/%s" % img)
	for eq in DataRegistry.all_equipment:
		if eq is Dictionary and str(eq.get("icon", "")).ends_with(".png"):
			paths.append("res://assets/sprites/%s" % str(eq["icon"]))
	for pet in DataRegistry.all_pets:
		if pet is Dictionary:
			paths.append("res://assets/sprites/avatars/%s.png" % str(pet.get("id", "")))
	var n := 0
	for pp in paths:
		if _tex_cache.has(pp):
			continue
		_icon(pp)
		n += 1
		if n % WARM_PER_FRAME == 0:
			await tree.process_frame


func _init(b) -> void:
	host = b

func _add_pet_row(pet: Dictionary) -> void:
	var idx = host._items.size() - 1
	var rarity: String = pet.get("rarity", "C")
	var col = Color(host.RARITY_COLOR.get(rarity, "#ffffff")); col.a = 0.7
	var p = host._make_row(52, 0.85, col)
	var idx_path = "res://assets/sprites/avatars/%s.png" % pet.get("id", "")
	# 圆头像 (40 直径), PoC addCircularAvatar — 这里用 TextureRect 方框近似 (Godot 无内置圆裁, 1:1 数据正确)
	var av = TextureRect.new()
	## 头像 40→36 且内缩到 8: 行框(slot-frame)的金属边带 6px, 40px 头像贴着 6 摆
	## 正好压在上下边带外沿(门禁量到超 3px)。36 + 上下各 8 = 52, 严丝合缝。
	av.position = Vector2(9, 8)
	av.custom_minimum_size = Vector2(36, 36); av.size = Vector2(36, 36)
	av.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	av.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	av.texture = _icon(idx_path)      # 走缓存(同上: 行被 free 会把贴图逐出缓存 → 每次切页签重读盘)
	p.add_child(av)
	# 名字 15px (PoC #fff bold)
	var name_lbl = Label.new()
	name_lbl.text = pet.get("name", "?")
	name_lbl.position = Vector2(56, 0)
	name_lbl.size = Vector2(host.LIST_W - 16 - 56 - 26, 52)
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 15)
	p.add_child(name_lbl)
	# 稀有度文字右对齐 14px 彩
	var rar = Label.new()
	rar.text = rarity
	rar.position = Vector2(host.LIST_W - 16 - 38, 0)
	rar.size = Vector2(24, 52)
	rar.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rar.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rar.add_theme_font_size_override("font_size", 14)
	rar.add_theme_font_override("font", host._mono_font())   # PoC CodexScene.ts:199 fontFamily:'monospace'
	rar.add_theme_color_override("font_color", Color(host.RARITY_COLOR.get(rarity, "#ffffff")))
	p.add_child(rar)
	host._connect_row(p, idx, col)


## 列表内分组分隔条: 左右细线夹一个小标题, 不可点(纯视觉分段).
func _add_group_header(title: String) -> void:
	var h = Control.new()
	h.custom_minimum_size = Vector2(host.LIST_W - 16, 30)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.list_vbox.add_child(h)
	var lbl = Label.new()
	lbl.text = title
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color("#7a8a96"))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(lbl)
	var tw: float = float(title.length()) * 13.0
	for side in [0, 1]:
		var ln = ColorRect.new()
		ln.color = Color("#3a4a5c")
		ln.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var seg: float = ((host.LIST_W - 16.0) - tw) / 2.0 - 14.0
		ln.size = Vector2(maxf(8.0, seg), 1)
		ln.position = Vector2(10.0 if side == 0 else (host.LIST_W - 16.0 - 10.0 - maxf(8.0, seg)), 15)
		h.add_child(ln)


## `icon_native` = 图标按**原尺寸 1x 居中**画, 一点不缩(2026-09-28)。
## ★类型标签图 `assets/sprites/tags/*.png` 是 32×32 的**硬边像素画**(半透明像素 0 个),
##   塞进 36×36 的图标格再 KEEP_ASPECT 就是 1.125 倍 ⇒ 像素网格被打烂
##   (同一条教训的门禁是 `tools/vfx_discipline_audit.py` 判据 A)。32 < 36, 原尺寸放得下。
## ★其余调用点(深海小将 / 规则)的图尺寸不统一(几十到上千), 仍走等比内缩 —— 默认 false。
## `off_week` = 本周商店不出(11-27): 整行压暗 + 名字后注「本周未上架」(11-27 用户问「本周不出」有没有 AI 味: 「不出」是口语缩写, 改商店通行说法); 仍然点得开看说明。
func _add_simple_row(label: String, label_color: String, stroke: Color, icon_path: String,
		idx: int, icon_native: bool = false, off_week: bool = false) -> void:
	var col = stroke; col.a = 0.7
	var p = host._make_row(52, 0.85, col)
	var _ictex: Texture2D = _icon(icon_path)
	if _ictex != null:
		var ic = TextureRect.new()
		ic.position = Vector2(6, 8)
		ic.custom_minimum_size = Vector2(36, 36); ic.size = Vector2(36, 36)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		if icon_native:
			ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
			ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		else:
			ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.texture = _ictex
		p.add_child(ic)
	var lbl = Label.new()
	lbl.text = label
	lbl.position = Vector2(48, 0)
	lbl.size = Vector2(host.LIST_W - 16 - 56, 52)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", Color(label_color))
	p.add_child(lbl)
	if off_week:
		## 「本周未上架」单独一个右对齐小标签(11-27 verify_ui_copy: 不拿「·」把名字和状态拼成一行)
		var tag := Label.new()
		tag.text = Lang.t("本周未上架")
		tag.position = Vector2(48, 0)
		tag.size = Vector2(host.LIST_W - 16 - 56 - 10, 52)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tag.add_theme_font_size_override("font_size", 13)
		tag.add_theme_color_override("font_color", Color("#9fb0c2"))
		p.add_child(tag)
		p.modulate = Color(1.0, 1.0, 1.0, 0.42)
	host._connect_row(p, idx, col)


## 这一件这周商店出不出(与掷货同一个判据; 没有周 / 演示 ⇒ 都出)。羁绊赠送(费用 0)不上商店, 不标。
static func off_week_eq(eq: Dictionary) -> bool:
	if int(eq.get("cost", 0)) <= 0 or GameState == null:
		return false
	return not WeeklySynergy.pool_ok(str(eq.get("id", "")), int(GameState.week_anchor_ts), WeeklySynergy.BATTLE_PV)   # BATTLE_PV == EconLedger.POOL_VER(verify_weekly_synergy F 核)


## 这个大羁绊在不在本周 10 个里(小木斧 / 香火这类不轮换的类型 ⇒ 不标)。
static func off_week_syn(t: String) -> bool:
	if GameState == null or not WeeklySynergy.ALL.has(t):
		return false
	return not WeeklySynergy.of_week(int(GameState.week_anchor_ts)).has(t)


# 装备 Tab 总件数 = p2eq(59) + 消耗品件数 (Tab 计数 / 状态栏共用)
# ── 装备 Tab 列表: 59 件 p2eq 按费用 1→5 分组 + 末尾 8 件消耗品 (1:1 上线野生=duallane 实际装备池) ──
#   数据源: DataRegistry.phase2_equipment (data/phase2-equipment.json); 消耗品 = all_equipment 中 category=consumable。
#   行描边 + 标题 都用费用色(host.COST_COLOR·装备无 rarity 字段); p2eq 有 PNG 图标(img·2026-07-18)→图标格+纯名, 无 img 才 emoji 前缀兜底。
func _add_equip_rows() -> void:
	## ★★分组的费用档【从数据里取】, 不写死 [1,2,3,4,5]。
	##   2026-08-10 实拍发现: 页签计数说「装备 (103)」而列表只列得出 102 件 ——
	##   圣光护盾 `p2eq_095` 的 `cost` 是 **0**(它是盾羁绊赠送的, 不上商店也就没有费用),
	##   而这里写死只遍历 1~5 ⇒ **它被静默丢掉**: 不报错、不留痕, 只有把计数和行数
	##   对起来数才发现。计数走 `phase2_equipment.size()`、列表走写死档位, 两条路不同源。
	##   ⚠ 同族的坑在背包羁绊弹框上刚踩过(档数写死 3 档 ⇒ 四档制的顶档不画)。
	##   **凡是"档位/分组"都从数据里取** —— 写死一个就等于把不在名单里的那类藏起来。
	var costs: Array = []
	for eq in DataRegistry.phase2_equipment:
		if not (eq is Dictionary):
			continue
		var c: int = int(eq.get("cost", 0))
		if not costs.has(c):
			costs.append(c)
	costs.sort()
	for cost in costs:
		var items = []
		for eq in DataRegistry.phase2_equipment:
			if not (eq is Dictionary):
				continue
			if int(eq.get("cost", 0)) == cost:
				items.append(eq)
		if items.is_empty():
			continue
		var ccol: String = host.COST_COLOR.get(cost, "#4cc9f0")
		## 费用 0 = 羁绊赠送(不上商店, 所以没有费用) —— 标题不写"费用 0", 那读起来像"免费"
		if cost <= 0:
			## ★★2026-09-27 去掉折叠箭头与括号计数 —— `▸` 是网页折叠组的箭头,
			##   `(12)` 那种括号计数是列表页的写法; 游戏里分组只写组名。
			##   ★字面跟详情页对齐(detail_views 副标写的就是「羁绊赠送」)。
			_add_header("特殊获得", "#ffd93d")   # 不上商店的件: 095 圣光护盾(盾羁绊获得) / 157 古灵精怪枪(敌方 FPGA板给的); 11-28「赠送」是商城用语, 11-29 枪进来后「羁绊获得」不再全对
		else:
			_add_header(Lang.t("%d 费") % cost, ccol)
		for eq in items:
			host._items.append(eq)
			var stroke: String = ccol
			var img: String = str(eq.get("img", ""))
			var ipath: String = "res://assets/sprites/%s" % img if img.ends_with(".png") else ""
			## ★★2026-09-28 兜底从「emoji 前缀」改成「只写名字」。
			##   ① 这一支实际上**走不到**: 96 件装备逐件查过, `img` 全部指向盘上真实存在的 PNG。
			##   ② 但它是**下一个 emoji 的种子**: 哪天新装备忘了配图, 屏幕上就凭空长出
			##     一个 NotoEmoji 的彩色字符 —— 而行里本来就有名字, 不写 emoji 不会开天窗。
			var rname: String = str(eq.get("name", "?"))
			_add_simple_row(rname, "#ffffff", Color(stroke), ipath, host._items.size() - 1, false, off_week_eq(eq))
	## ★2026-11-20 宝箱龟【藏宝图】的战利品(用户「十几件装备其实可以放在装备那一栏不用塞到龟里面吧」):
	##   不在商店卖、只能宝箱龟开箱开出 ⇒ 单独一组放在末尾; 行描边按池子上色(基础银 / 进阶蓝 / 传说金), 点开 CodexDetail._show_loot。
	##   件数 / 顺序读 ChestLoot.POOL(基础 → 进阶 → 传说), 不写死。图标 32 像素原尺寸画(icon_native)。
	_add_header("宝箱龟战利品", "#ffd93d")
	for g in ChestLoot.POOL.keys():
		for tid in ChestLoot.POOL[g]:
			host._items.append({"_loot": str(tid)})
			_add_simple_row(str(ChestLoot.NAME.get(tid, tid)), "#ffffff", Color(str(CodexDetail.LOOT_COL.get(g, "#ffd93d"))),
				ChestLoot.icon_path(str(tid)), host._items.size() - 1, true)
	## ★★2026-10-02 删掉【消耗品分组】—— 它在教一个玩家永远遇不到的机制。
	##
	## 【证据】`grep -rn consumable scripts/ --include=*.gd` 去掉图鉴三处之后 **命中 0**:
	##   没有使用入口、没有背包格、没有战斗侧实现。整个机制在实时版里**一行都没有**。
	## 【而且文案还是回合制的】`data/equipment.json` 里 3 条 `desc` 写着
	##   「剩余冷却时间 -1 **回合**」「持续 3 **回合**」「标记 2 **回合**」——
	##   这是一款实时游戏, 全仓零个回合计数器。
	## 【按用户成例处理】用户 2026-09-29「**假规则要删掉**」—— 当时按这句话删了
	##   battle-rules.json 里「装备之日/下雨天」两条(机制玩家永远遇不到), 并焊了判据⑥。
	##   消耗品是同一个形状, 而且更彻底(那两条规则至少还在同一个 Tab 里有同伴)。
	## (当时规则之日因用户 2026-07-11「改制后加入, 现在待做」保留; 2026-10-07 用户「规则页直接删掉，
	##   我们没有这东西」⇒ 规则页签连同 battle-rules.json 一起删了。)
	## ★数据文件 `data/equipment.json` **不删** —— 真要做消耗品时它是起点;
	##   判据 `verify_codex_text ⑥b` 卡的是**分组不许重建**(`list_builder.gd` 里不许出现
	##   `consumable`) —— 不是去扫那份死数据里还有没有「回合」, 那是卡错形状。
	## ⚠ 删这一段时我**按可见的开头匹配、没看清结尾**, 把 `for` 头删了却留下 3 行循环体,
	##   当场 14 个测试致命报错(memory `fb-block-delete-eats-functions`: 删块按函数/块的
	##   **真实边界**定位, 不按注释切范围)。


func _add_status_rows() -> void:
	var cat_label = {
		## ★★2026-09-27 原文是「DoT (持续伤害)」「CC (控制)」—— 前半是开发者黑话,
		##   括号里才是玩家看得懂的话。既然括号里那叠就够了, 前半就是多余的。
		"dot": ["持续伤害", "#ef4444"], "cc": ["控制", "#c77dff"],
		"buff": ["增益", "#06d6a0"], "debuff": ["减益", "#fbbf24"],
	}
	for cat in ["dot", "cc", "buff", "debuff"]:
		var items = []
		for st in DataRegistry.status_defs:
			if st.get("category", "") == cat:
				items.append(st)
		if items.is_empty():
			continue
		_add_header(cat_label[cat][0], cat_label[cat][1])
		for st in items:
			host._items.append(st)
			var icon_key: String = st.get("iconKey", "")
			var ipath = "res://assets/sprites/status/%s-icon.png" % icon_key.replace("status-", "")
			_add_simple_row(st.get("name", "?"), "#ffd93d", Color(cat_label[cat][1]), ipath, host._items.size() - 1)


func _add_header(text: String, color: String) -> void:
	var h = Label.new()
	h.text = text
	h.add_theme_font_size_override("font_size", 14)
	h.add_theme_color_override("font_color", Color(color))
	var wrap = MarginContainer.new()
	wrap.add_theme_constant_override("margin_left", 14)
	wrap.add_theme_constant_override("margin_top", 4)
	wrap.add_child(h)
	host.list_vbox.add_child(wrap)


