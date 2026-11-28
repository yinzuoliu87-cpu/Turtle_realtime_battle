extends Control
## 探针: 标签行「[深海币图标]N · 羁绊」几种写法并排出图, 比图标与数字的大小 / 竖直位置(11-28 用户「图标、文字大小、位置…看不出问题」)
const ICON := "res://assets/sprites/menu/ic-deepsea.png"


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#14110e")
	bg.size = Vector2(900, 700)
	add_child(bg)
	var vs := [
		"A 现在居中 [font_size=%d]1[/font_size] [img width=%d height=%d]res://assets/sprites/menu/ic-deepsea.png[/img]  ·  炸弹",
		"B bottom [font_size=%d]1[/font_size] [img=bottom]res://assets/sprites/menu/ic-deepsea-%d.png[/img]  ·  炸弹",
		"C bottom,baseline [font_size=%d]1[/font_size] [img=bottom,baseline]res://assets/sprites/menu/ic-deepsea-%d.png[/img]  ·  炸弹",
		"D bottom,bottom [font_size=%d]1[/font_size] [img=bottom,bottom]res://assets/sprites/menu/ic-deepsea-%d.png[/img]  ·  炸弹",
	]
	var y := 10.0
	for fs in [13, 17, 20]:
		for v in vs:
			var r := RichTextLabel.new()
			r.bbcode_enabled = true
			r.fit_content = true
			r.scroll_active = false
			r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			r.add_theme_font_size_override("normal_font_size", fs)
			r.add_theme_color_override("default_color", Color("#e8dcc4"))
			r.position = Vector2(10, y)
			r.size = Vector2(880, fs * 2.0)
			var s: String = str(v)
			s = (s % [fs + 2, fs + 1, fs + 1]) if s.begins_with("A") else (s % [fs + 2, fs + 1])
			r.text = s
			add_child(r)
			y += fs * 2.2
		y += 20
	for _i in range(6):
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("res://.out/shots")
	img.save_png("res://.out/shots/costtag.png")
	get_tree().quit()
