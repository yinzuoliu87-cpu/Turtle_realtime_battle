extends Control
## 探针: 标签行「N [深海币]」排版(11-28 用户「图标、文字大小、位置」「图标底…最底线」「做两个辅助线给我看」)。
## 扫: 行字号 fs × 数字字号 dz, 图标按 bottom,baseline 对齐; 出图后由脚本量「图标底 − 数字底」。
## 由来: 像素字体 m6x11 非整数倍缩放, 数字字形底边在不同字号下落在基线上或基线下 1 像素 —— 只能实量挑字号。
const ROW_H := 44.0


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#14110e")
	bg.size = Vector2(900, 1400)
	add_child(bg)
	var y := 6.0
	for fs in [13, 17, 20]:
		for dz in [fs, fs + 1, fs + 2, fs + 3, fs + 4]:
			var r := RichTextLabel.new()
			r.bbcode_enabled = true
			r.fit_content = true
			r.scroll_active = false
			r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			r.add_theme_font_size_override("normal_font_size", fs)
			r.add_theme_color_override("default_color", Color("#e8dcc4"))
			r.position = Vector2(10, y)
			r.size = Vector2(500, ROW_H)
			r.text = "[font_size=%d]1[/font_size] [img=bottom,baseline]res://assets/sprites/menu/ic-deepsea-%d.png[/img]  ·  炸弹" % [dz, mini(fs + 1, 24)]
			add_child(r)
			print("ROW fs=%d dz=%d y=%d" % [fs, dz, int(y)])
			y += ROW_H + 8.0
	for _i in range(6):
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("res://.out/shots")
	img.save_png("res://.out/shots/costtag.png")
	get_tree().quit()
