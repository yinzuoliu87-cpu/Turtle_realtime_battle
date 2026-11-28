extends Node
## 探针(11-28): 096 装备卡正文里 401 从哪来
func _ready() -> void:
	for e in DataRegistry.phase2_equipment:
		if str(e.get("id", "")) == "p2eq_096":
			var v := {"ATK": 58.0, "atk": 58.0, "DEF": 13.0, "MR": 13.0, "HP": 8020.0, "CRIT": 0.1}
			var b: String = str(SkillText.equip_live_bb(e, 1, v, 14)["body"])
			var i := b.find("401")
			print("AT ", i, " | ", b.substr(maxi(0, i - 160), 260).replace("
", " ⏎ "))
			print("SRC | ", SkillText.pick_star(SkillText.equip_full_src(e), 1).substr(0, 400))
	get_tree().quit()
