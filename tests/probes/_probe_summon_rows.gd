extends Node
## 探针(11-28): 每种召唤物在对局面板会出几栏(被动 + 攻击 + 技能), 超过 3 栏会撑出面板。不进门禁。
func _ready() -> void:
	var sc = load("res://scripts/gamedata/summon_codex.gd")
	for id in sc.all_ids():
		var si: Dictionary = sc.info(id, 0)
		var n: int = (si.get("passives", []) as Array).size() + (0 if (si.get("basic", {}) as Dictionary).is_empty() else 1) + (0 if (si.get("skill", {}) as Dictionary).is_empty() else 1)
		print("%s %s 栏=%d kinds=%s" % ["!!" if n > 3 else "  ", id, n, str(si.get("kinds", []))])
	get_tree().quit()
