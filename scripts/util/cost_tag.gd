class_name CostTag
extends RefCounted
## 卡片 / 说明框标签行里的「费用」= 深海币图标 + 数字(照云顶: 界面上是金币图标加数字, 不写「1 费」两个字)。
## 用户 11-28 装备逐件审「整个项目用这种一费、两费…符合商业游戏的描述吗」⇒「做嘛, 现在就改」。
## 图鉴、商店、背包、对局装备卡四处标签共用这一份(原来商店写「1 深海币」、其余写「1 费」, 两种写法)。
## 「1 费」「2 费」这种叫法只留在分组标题(图鉴左栏)与商店概率条 —— 那是玩家与公告的通用说法。

const ICON := "res://assets/sprites/menu/ic-deepsea.png"


## BBCode: [img]深海币[/img]N。px = 图标边长(跟所在那行字号走)
static func bb(cost: int, px: int = 16) -> String:
	return "[img width=%d height=%d]%s[/img]%d" % [px, px, ICON, cost]
