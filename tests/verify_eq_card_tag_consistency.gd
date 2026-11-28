extends Node
## verify_eq_card_tag_consistency.gd — 装备说明的「标签行」四处一致(11-28 装备逐件审答应补的门禁)
##
## 用户 11-28 逐件审时要求四处(图鉴 / 商店 / 背包 / 对局)标签行与正文是同一份。
## 我先前只对「四处一致」逐件看图, 结果 093 香火石 / 114 仪式匕首(各属两条羁绊)图鉴写两条、
## 另外三处只写首要那条 —— 看图时没挑出来, 门禁也没有。
##
## 判据(量产品真开出来的卡, 不读我插的标记):
##   ① 156 件逐件: 真开图鉴装备页 / 商店说明卡 / 背包说明卡, 取「费用数字 + 羁绊名(按出现顺序)」三处相同,
##      且等于 Phase2Types.types_of 与 cost(数据)
##   ② 商店卡与背包卡正文逐字相同(同星级; 去空白后比; 背包末尾多一行进度的件只比前面那段)
##   ③ 对局装备小卡(info_panel._open_equip_card)要开真战斗, 这里静态核它的标签行走同一个 CostTag.mark + types_label
##   ④ ★分母: 真比了多少件、两条羁绊的件确实读出两条

const Phase2TypesT := preload("res://scripts/gamedata/phase2_types.gd")

var _n := 0
var _fail := 0


func _ok(name: String, cond: bool, detail: String = "") -> void:
	_n += 1
	print(("  [PASS] " if cond else "  [FAIL] ") + name + ("  " + detail if detail != "" else ""))
	if not cond:
		_fail += 1


func _frames(k: int) -> void:
	for _i in range(k):
		await get_tree().process_frame


## 标签文本 → [费用数字(没有 = -1), 羁绊名按出现顺序]
func _parse_tag(txt: String) -> Array:
	var cost := -1
	var m := RegEx.create_from_string("(\\d+)").search(txt)
	if m != null:
		cost = int(m.get_string(1))
	var names: Array = []
	var hits: Array = []
	## 羁绊名 = 正式羁绊(TYPES) + 只当标签的(TAG_ONLY: 筹码)
	for tp in Phase2TypesT.TYPES.keys() + Phase2TypesT.TAG_ONLY:
		var at := txt.find(str(tp))
		if at >= 0:
			hits.append([at, str(tp)])
	hits.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	for h in hits:
		names.append(h[1])
	return [cost, names]


func _card_texts(insp) -> Array:
	var card = insp.card
	if card == null or not is_instance_valid(card):
		return ["", ""]
	var tag = (card as Node).find_child("Tag", true, false)
	var body = (insp.live as Dictionary).get("body", null)
	return [(tag as RichTextLabel).get_parsed_text() if tag is RichTextLabel else "",
		(body as RichTextLabel).get_parsed_text() if body is RichTextLabel else ""]


func _squash(s: String) -> String:
	return s.replace(" ", "").replace("\n", "").replace("\t", "")


func _ready() -> void:
	await _frames(2)
	print("=== 装备标签行四处一致 ===")
	var gs = get_node("/root/GameState")
	gs.test_mode = true
	gs.tutorial_active = false
	gs.meta_deepsea_coins = 99
	var ids: Array = DataRegistry.phase2_equipment_by_id.keys()
	ids.sort()
	_ok("★分母: 装备表 ≥ 150 件", ids.size() >= 150, "%d 件" % ids.size())

	# ── 图鉴: 一个页面逐件选 ───────────────────────────────────────────
	var codex = load("res://scenes/Codex.tscn").instantiate()
	add_child(codex)
	await _frames(30)
	codex._switch_tab("equips")
	await _frames(4)
	var codex_tag := {}
	for eid in ids:
		for i in range(codex._items.size()):
			var it = codex._items[i]
			if it is Dictionary and str(it.get("id", "")) == eid:
				codex._select(i)
				break
		await _frames(2)
		## 副标那一行(费用 + 羁绊名)挂着 codex_eq_synergy
		var sub := ""
		for rt in codex.find_children("*", "RichTextLabel", true, false):
			if (rt as Node).has_meta("codex_eq_synergy"):
				sub = (rt as RichTextLabel).get_parsed_text()
		codex_tag[eid] = sub
	codex.queue_free()
	await _frames(2)

	# ── 商店: 一个商店场景逐件换货架第一格 ───────────────────────────────
	var shop_tag := {}
	var shop_body := {}
	var sc = load("res://scenes/Shop.tscn").instantiate()
	add_child(sc)
	var _w := 0
	while (sc._offer as Array).is_empty() and _w < 180:
		await get_tree().process_frame
		_w += 1
	await _frames(4)
	for eid in ids:
		var edef: Dictionary = DataRegistry.phase2_equipment_by_id.get(eid, {})
		if int(edef.get("cost", 0)) <= 0:
			continue   # 095 圣光护盾不上商店
		if (sc._offer as Array).is_empty():
			sc._offer.append(edef)
		else:
			sc._offer[0] = edef
		sc._sel = 0
		sc._insp.card = null
		sc._insp.key = ""
		sc._rebuild()
		await _frames(2)
		var tb: Array = _card_texts(sc._insp)
		shop_tag[eid] = tb[0]
		shop_body[eid] = tb[1]
	sc.queue_free()
	await _frames(2)

	# ── 背包: 每件建一次(备战区第 0 格点开) ─────────────────────────────
	var inv_tag := {}
	var inv_body := {}
	gs.season_leaders = ["basic", "stone", "ninja"]
	gs.season_level = 6
	gs.candy_jar_count = 0
	gs.persistent_equipped = {"basic": [], "stone": [], "ninja": []}
	gs.dual_lineup = {}
	for eid in ids:
		var edef2: Dictionary = DataRegistry.phase2_equipment_by_id.get(eid, {})
		if int(edef2.get("cost", 0)) <= 0:
			continue
		gs.persistent_bench = [{"id": eid, "star": 1}]
		var inv = load("res://scenes/Inventory.tscn").instantiate()
		add_child(inv)
		await _frames(3)
		inv._on_bench_click(0)
		await _frames(1)
		var tb2: Array = _card_texts(inv._insp)
		inv_tag[eid] = tb2[0]
		inv_body[eid] = tb2[1]
		inv.queue_free()
		await _frames(1)

	# ── ① / ② 逐件比 ──────────────────────────────────────────────────
	var cmp := 0
	var bad_tag: Array = []
	var bad_body: Array = []
	var two_syn_seen := 0
	for eid in ids:
		var edef3: Dictionary = DataRegistry.phase2_equipment_by_id.get(eid, {})
		var cost := int(edef3.get("cost", 0))
		if cost <= 0:
			continue
		var want_names: Array = Phase2TypesT.types_of(eid)
		var pc: Array = _parse_tag(str(codex_tag.get(eid, "")))
		var ps: Array = _parse_tag(str(shop_tag.get(eid, "")))
		var pi: Array = _parse_tag(str(inv_tag.get(eid, "")))
		cmp += 1
		if want_names.size() >= 2 and pc[1] == want_names and ps[1] == want_names and pi[1] == want_names:
			two_syn_seen += 1
		var ok_t: bool = pc[0] == cost and ps[0] == cost and pi[0] == cost \
			and pc[1] == want_names and ps[1] == want_names and pi[1] == want_names
		if not ok_t:
			bad_tag.append("%s 图鉴「%s」商店「%s」背包「%s」应 %d 费 %s" % [eid, codex_tag.get(eid, ""), shop_tag.get(eid, ""), inv_tag.get(eid, ""), cost, str(want_names)])
		## 背包卡在正文后面多一行自己的进度(093 刻痕 / 114 血契 / 135 金光层数), 所以比「背包正文以商店正文开头」
		if not _squash(str(inv_body.get(eid, ""))).begins_with(_squash(str(shop_body.get(eid, "")))) or _squash(str(shop_body.get(eid, ""))) == "":
			bad_body.append(eid)
			var a := _squash(str(shop_body.get(eid, "")))
			var b := _squash(str(inv_body.get(eid, "")))
			var k := 0
			while k < mini(a.length(), b.length()) and a[k] == b[k]:
				k += 1
			print("     [正文不同] %s 长度 %d / %d, 第 %d 字起: 商店「%s」背包「%s」" % [eid, a.length(), b.length(), k, a.substr(maxi(0, k - 8), 30), b.substr(maxi(0, k - 8), 30)])
	_ok("★分母: 三处都真开出来比了 %d 件" % cmp, cmp >= 150)
	_ok("★分母: 两条羁绊的件(093 / 114)三处都读出两条", two_syn_seen >= 2, "读出 %d 件" % two_syn_seen)
	_ok("★★① 费用 + 羁绊名 图鉴 / 商店 / 背包 三处逐件相同且等于数据", bad_tag.is_empty(),
		"不一致 %d 件: %s" % [bad_tag.size(), "\n      ".join(PackedStringArray(bad_tag.slice(0, 6)))])
	_ok("★★② 商店卡与背包卡正文逐字相同(背包末尾的进度行除外)", bad_body.is_empty(), "不同 %d 件: %s" % [bad_body.size(), str(bad_body.slice(0, 10))])

	# ── ③ 对局装备小卡: 静态核同一套取法 ───────────────────────────────
	var ip := FileAccess.get_file_as_string("res://scripts/scenes/battle/info_panel.gd")
	var at := ip.find("func _open_equip_card(")
	var seg := ip.substr(at, 4000) if at >= 0 else ""
	_ok("★分母: 读得到对局装备小卡函数", seg.length() > 500)
	_ok("③ 对局小卡标签行费用走 CostTag.mark", seg.contains("CostTag.mark(int(edef.get(\"cost\", 1)))"))
	_ok("③ 对局小卡标签行羁绊走 types_label(全部羁绊)", seg.contains("_P2TypesT.types_label(eid)") and not seg.contains("_P2TypesT.type_of(eid)"))

	print("ALL PASS — 装备标签行四处一致 (%d 项)" % _n if _fail == 0 else "FAIL x%d" % _fail)
	get_tree().quit()
