extends Node
## 探针(11-28 装备逐件审): 每件装备在对局小卡里(equip_live_bb, ★1, 一只假携带者)还剩没算出来的系数 ——
##   正文里还留着「N% [属性图标/属性字]」或「N×属性」⇒ 打出来。不进门禁。
func _ready() -> void:
	var vars := {"ATK": 58.0, "atk": 58.0, "DEF": 13.0, "MR": 13.0, "HP": 8000.0, "CRIT": 0.1}
	var re := RegEx.create_from_string("\\d+(?:\\.\\d+)?\\s*(?:%|×)\\s*(?:\\[img[^\\]]*\\][^\\[]*\\[/img\\])?\\s*(?:\\[[^\\]]*\\])*\\s*(攻击力|最大生命值|已损失生命值|护甲|魔抗|暴击率|攻击速度|移动速度|法术强度)")
	var n := 0
	var hit := 0
	for e in DataRegistry.phase2_equipment:
		n += 1
		var live: Dictionary = SkillText.equip_live_bb(e, 1, vars, 14)
		var body: String = str(live["body"])
		if OS.get_environment("PROBE_IDS").split(",").has(str(e["id"])):   # PROBE_IDS=p2eq_001,…: 打这几件的正文 + 拆解行(去掉标签)
			var strip := RegEx.create_from_string("\\[[^\\]]*\\]")
			print("BODY %s %s\n     %s" % [str(e["id"]), str(e["name"]), strip.sub(body, "", true).replace("\n", " / ")])
			for r in (live["rows"] as Array):
				print("     ROW ", strip.sub(str(r[0]), "", true))
		var ms := re.search_all(body)
		if not ms.is_empty():
			hit += 1
			var segs: PackedStringArray = []
			for m in ms:
				segs.append(m.get_string(0).replace("\n", " ").substr(0, 70))
			print("LEFT %s %s | rows=%d | %s" % [str(e["id"]), str(e["name"]), (live["rows"] as Array).size(), " ; ".join(segs)])
		elif not (live["rows"] as Array).is_empty():
			print("OK   %s %s rows=%d" % [str(e["id"]), str(e["name"]), (live["rows"] as Array).size()])
	print("分母 %d 件, 还剩公式没算 %d 件" % [n, hit])
	get_tree().quit()
