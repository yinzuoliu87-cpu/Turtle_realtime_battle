extends Control
## 探针 2: 用字体自己的字形度量算「1」底边比基线低多少 / 行底比基线低多少, 量与实拍是否对得上(11-28 用户要辅助线, 量出差 1 像素)
func _ready() -> void:
	var r := RichTextLabel.new()
	add_child(r)
	var font: Font = r.get_theme_font("normal_font")
	var ts := TextServerManager.get_primary_interface()
	for fs in [13, 15, 17, 20, 22]:
		var dsz: int = fs + 2
		var desc_line: float = maxf(font.get_descent(fs), font.get_descent(dsz))
		var gb := -999.0
		for rid in font.get_rids():
			if ts.font_has_char(rid, 0x31):
				var sz := Vector2i(dsz, 0)
				var gi: int = ts.font_get_glyph_index(rid, dsz, 0x31, 0)
				ts.font_render_glyph(rid, sz, gi)
				var off: Vector2 = ts.font_get_glyph_offset(rid, sz, gi)
				var gsz: Vector2 = ts.font_get_glyph_size(rid, sz, gi)
				gb = off.y + gsz.y
				print("fs=%d rid font=%s off=%s size=%s fixed=%s" % [fs, ts.font_get_name(rid), str(off), str(gsz), str(ts.font_get_fixed_size(rid))])
				break
		print("fs=%d  descent(line)=%.2f  digit_bottom_below_baseline=%.2f  ascent=%.2f" % [fs, desc_line, gb, font.get_ascent(fs)])
	get_tree().quit()
