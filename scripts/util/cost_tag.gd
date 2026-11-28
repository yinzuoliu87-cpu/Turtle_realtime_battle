class_name CostTag
extends RefCounted
## 卡片 / 说明框标签行里的「费用」= 数字 + 深海币图标(照云顶: 界面上是金币图标加数字, 不写「1 费」两个字)。
## 用户 11-28 装备逐件审「整个项目用这种一费、两费…符合商业游戏的描述吗」⇒「做嘛, 现在就改」。
## 图鉴、商店、背包、对局装备卡四处标签共用这一份(原来商店写「1 深海币」、其余写「1 费」, 两种写法)。
## 「1 费」「2 费」这种叫法只留在分组标题(图鉴左栏)与商店概率条 —— 那是玩家与公告的通用说法。
##
## ★排版(11-28 用户「图标、文字大小、位置, 你自己看不出问题」; 探针 tests/probes/_probe_cost_tag 并排出图量的):
##   ① 数字字形(像素数字字体)在同字号下比汉字矮一截 ⇒ 数字单独 +2 号, 与同行汉字等高
##   ② 图标与数字之间留一个空格(原来贴死, 而后面「  ·  」又空得很开, 一松一紧)
##   ③ 图标边长 = 行字号 + 1(与同行汉字同高)
##   ④ 图标底边压在【汉字】底边上(用户「图标底…最底线去放」「我让你对的是汉字的底线吧」):
##      汉字底边在基线下 2 像素(四处实量), 按基线对齐的图片下不去 ⇒ 按行底对齐(img=bottom,bottom),
##      图下面垫 (行下沉量 − HANZI_BELOW) 行透明, 可见的图标底就落在汉字底上(HANZI_BELOW 按辅助线实量定为 3:
##      垫在图下面的行越多图标越高; 减 2 时四处图标底都比汉字底高 1 像素)。辅助线核对: tools/oneoff/cost_tag_guides.py
##   ⚠ 字号必须是这一行【实际】字号: 说明小卡(InspectCard)会把字号抬到各宿主的下限 _min_px(商店卡实际 20 号)
##     ⇒ 小卡里先写占位 mark(), 由 InspectCard 按实际字号 expand()
##   ⚠ `[img=center width=…]` 这种写法 Godot 会把宽高整个忽略(探针: 图标按原图 64 像素画出来) ⇒ 用预先缩好、垫好的图
##     (tools/assetgen/coin_tag_sizes.py → assets/sprites/menu/coin_tag/ic-deepsea-<边长>-p<垫行>.png)

const ICON := "res://assets/sprites/menu/ic-deepsea.png"
const _OPEN := "{cost:"
const SIZE_MIN := 12
const SIZE_MAX := 24
const PAD_MAX := 8
## 垫行 = 行下沉量 − 这个数(11-28 四处真卡片按辅助线实量: 13 / 17 / 20 号行都是 3 时图标底 = 汉字底)
const HANZI_BELOW := 3


## BBCode: N [img]深海币[/img](数字在前、图标在后 —— 同「购买 1 [币]」按钮与云顶价签)。font_px = 这一行的实际正文字号
static func bb(cost: int, font_px: int) -> String:
	var ipx: int = clampi(font_px + 1, SIZE_MIN, SIZE_MAX)
	return "[font_size=%d]%d[/font_size] [img=bottom,bottom]%s[/img]" % [font_px + 2, cost, sized_icon(ipx, pad_rows(font_px))]


## 图下面垫几行透明: 行底比基线低多少(这一行里最大的字号 = 数字那号)减掉汉字下沉量
static func pad_rows(font_px: int) -> int:
	var f: Font = _font()
	if f == null:
		return 0
	var desc: float = maxf(f.get_descent(font_px), f.get_descent(font_px + 2))
	return clampi(roundi(desc) - HANZI_BELOW, 0, PAD_MAX)


static func _font() -> Font:
	var th: Theme = ThemeDB.get_project_theme()
	if th != null and th.has_default_font():
		return th.default_font
	return ThemeDB.fallback_font


static func sized_icon(px: int, pad: int) -> String:
	return "res://assets/sprites/menu/coin_tag/ic-deepsea-%d-p%d.png" % [clampi(px, SIZE_MIN, SIZE_MAX), clampi(pad, 0, PAD_MAX)]


## 字号要等宿主定下来时用的占位(InspectCard 标签行): 「{cost:N}」
static func mark(cost: int) -> String:
	return "%s%d}" % [_OPEN, cost]


## 把占位换成按实际字号排好的 BBCode
static func expand(s: String, font_px: int) -> String:
	var i := s.find(_OPEN)
	while i >= 0:
		var j := s.find("}", i)
		if j < 0:
			break
		var n := int(s.substr(i + _OPEN.length(), j - i - _OPEN.length()))
		s = s.substr(0, i) + bb(n, font_px) + s.substr(j + 1)
		i = s.find(_OPEN)
	return s
