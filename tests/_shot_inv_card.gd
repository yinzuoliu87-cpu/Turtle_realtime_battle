extends Node
## DEV 工具(不是门禁): 背包里某件装备的说明卡(装备逐件审 11-28 用)。
## 跑法(右屏, 不能 --headless):
##   SHOT_DIR=<目录> EQ_ID=p2eq_001 EQ_STAR=1 TURTLE_SUPABASE=" " TURTLE_BACKEND=" " APPDATA=<单独目录> \
##   WINDOW=1 bash godot-quiet.sh --position 1960,60 --resolution 1560x720 res://tests/_shot_inv_card.tscn
## 出 inv.png(备战区点开这件的说明卡)。


func _frames(k: int) -> void:
	for _i in range(k):
		await get_tree().process_frame


func _ready() -> void:
	await _frames(2)
	var gs = get_node("/root/GameState")
	gs.test_mode = true
	gs.tutorial_active = false
	gs.season_leaders = ["basic", "stone", "ninja"]
	gs.season_level = 6
	gs.candy_jar_count = 0
	gs.persistent_equipped = {"basic": [], "stone": [], "ninja": []}
	var star := int(OS.get_environment("EQ_STAR")) if OS.get_environment("EQ_STAR").is_valid_int() else 1
	gs.dual_lineup = {}
	## EQ_IDS=a,b,c: 一个进程逐件拍 inv_<id>.png(逐件审批量出图, 免得起 100 多个进程)
	if OS.get_environment("EQ_IDS") != "":
		for eid in OS.get_environment("EQ_IDS").split(",", false):
			gs.persistent_bench = [{"id": eid, "star": star}]
			var inv_l = load("res://scenes/Inventory.tscn").instantiate()
			add_child(inv_l)
			await _frames(20)
			inv_l._on_bench_click(0)
			await _frames(12)
			await RenderingServer.frame_post_draw
			var p_l := "%s/inv_%s.png" % [OS.get_environment("SHOT_DIR"), eid]
			get_viewport().get_texture().get_image().save_png(p_l)
			print("[SHOT] ", p_l)
			inv_l.queue_free()
			await _frames(4)
		get_tree().quit()
		return
	gs.persistent_bench = [{"id": OS.get_environment("EQ_ID"), "star": star}]
	var inv = load("res://scenes/Inventory.tscn").instantiate()
	add_child(inv)
	await _frames(20)
	## INV_PAGE=1: 不点备战区, 直接拍整页(配 INV_DEMO=1 INV_DEMO_HOLY=1 看圣光护盾挂在龟卡上的样子)
	if OS.get_environment("INV_PAGE") == "1":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/inv_page.png" % OS.get_environment("SHOT_DIR"))
		get_tree().quit()
		return
	## INV_WORN=lane,idx,cell: 点单位卡上已装的那一件(配 INV_DEMO_HOLY 点圣光护盾徽章: top,0,3)
	if OS.get_environment("INV_WORN") != "":
		var w := OS.get_environment("INV_WORN").split(",")
		inv._on_worn_click(w[0], int(w[1]), int(w[2]))
	else:
		inv._on_bench_click(0)
	await _frames(12)
	await RenderingServer.frame_post_draw
	var path := "%s/inv.png" % OS.get_environment("SHOT_DIR")
	get_viewport().get_texture().get_image().save_png(path)
	print("[SHOT] ", path)
	get_tree().quit()
