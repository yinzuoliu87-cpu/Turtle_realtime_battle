extends Control
## 探针: 标签行「[深海币图标]N · 羁绊」几种写法并排出图, 比图标与数字的大小 / 竖直位置(11-28 用户「图标、文字大小、位置…看不出问题」)
const ICON := "res://assets/sprites/menu/ic-deepsea.png"


func _ready() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#14110e")
	bg.size = Vector2(900, 700)
	add_child(bg)
	var vs := [
		"A 现状   [img width=15 height=15]%s[/img]1  ·  炸弹",
		"B center [img=center width=15 height=15]%s[/img]1  ·  炸弹",
		"C 空格   [img width=15 height=15]%s[/img] 1 · 炸弹",
		"D 正文字号数字 [img width=17 height=17]%s[/img] [font_size=%d]1[/font_size] · 炸弹",
		"E 带星   [color=#ffd93d]★[/color] [img width=17 height=17]%s[/img] 1 · 炸弹",
		"F 对照旧 [color=#ffd93d]★[/color]  1 费  ·  炸弹",
	]
	var y := 10.0
	for fs in [13, 17]:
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
			if s.contains("%d"):
				s = s % [ICON, fs + 2]
			elif s.contains("%s"):
				s = s % ICON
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
