class_name CostTag
extends RefCounted
## 卡片 / 说明框标签行里的「费用」= 数字 + 深海币图标(照云顶: 界面上是金币图标加数字, 不写「1 费」两个字)。
## 用户 11-28 装备逐件审「整个项目用这种一费、两费…符合商业游戏的描述吗」⇒「做嘛, 现在就改」。
## 图鉴、商店、背包、对局装备卡四处标签共用这一份(原来商店写「1 深海币」、其余写「1 费」, 两种写法)。
## 「1 费」「2 费」这种叫法只留在分组标题(图鉴左栏)与商店概率条 —— 那是玩家与公告的通用说法。
##
## ★排版(11-28 用户「图标、文字大小、位置, 你自己看不出问题」; 探针 tests/probes/_probe_cost_tag 并排出图量的):
##   ① 数字字形(像素数字字体)在同字号下比汉字矮一截 ⇒ 数字单独 +2 号, 与同行汉字等高, 也不再显得比图标「低半格」
##   ② 图标与数字之间留一个空格(原来贴死, 而后面「  ·  」又空得很开, 一松一紧)
##   ③ 图标边长 = 行字号 + 1(与同行汉字同高)
##   ⚠ 字号必须是这一行【实际】字号: 说明小卡(InspectCard)会把字号抬到各宿主的下限 _min_px(商店卡实际 20 号),
##     按 13 写死的话数字反而比汉字小(11-28 实拍: 商店 / 背包的「1」缩成一小点) ⇒ 小卡里先写占位 mark(), 由 InspectCard 按实际字号 expand()
##   ⚠ `[img=center width=…]` 这种写法 Godot 会把宽高整个忽略(探针: 图标按原图 64 像素画出来) ⇒ 对齐要靠预先缩好的图

const ICON := "res://assets/sprites/menu/ic-deepsea.png"
const _OPEN := "{cost:"


## BBCode: N [img]深海币[/img](数字在前、图标在后 —— 同「购买 1 [币]」按钮与云顶价签; 用户 11-28「一般不应该是一深海币…一加图标吗」)。
## font_px = 这一行的实际正文字号
## ★图标底边压在数字底线上(img=bottom,baseline; 用户 11-28「图标底…最底线去放, 会不会好点」)。
##   Godot 一写对齐就忽略 width / height ⇒ 用预先缩好的那一张(tools/assetgen/coin_tag_sizes.py, 12..24 像素)。
static func bb(cost: int, font_px: int) -> String:
	var ipx: int = clampi(font_px + 1, SIZE_MIN, SIZE_MAX)
	return "[font_size=%d]%d[/font_size] [img=bottom,baseline]%s[/img]" % [font_px + 2, cost, sized_icon(ipx)]


const SIZE_MIN := 12
const SIZE_MAX := 24


static func sized_icon(px: int) -> String:
	return "res://assets/sprites/menu/ic-deepsea-%d.png" % clampi(px, SIZE_MIN, SIZE_MAX)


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
