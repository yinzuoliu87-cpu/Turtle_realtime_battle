class_name SkillText
extends RefCounted
# ══════════════════════════════════════════════════════════
# skill_text.gd — 技能/被动/装备 描述模板渲染器
#   1:1 PoC src/systems/skill-text.ts (renderSkillTemplate + buildSkillVars + evalSkillExpr)
#
# 模板语法 (来自 JS pets.js):
#   {N:expr} 物理橙 / {P:expr} 穿透白 / {S:expr} 护盾浅白 / {H:expr} 治疗绿
#   {B:expr} 增益浅绿 / {D:expr} 防御黄 / {M:expr} 法术蓝 / {T:expr} 真实白
#   {expr}   计算但不上色 (e.g. {cd}, {ATK})
# expr 里 ATK/DEF/MR/HP/atkScale… 等替换成真值, 算出后 round.
# 关键词 (物理伤害/攻击力/护甲/灼烧…) 自动上色.
# 输出 BBCode (RichTextLabel), 中间态走 PoC 同款 HTML 再转 BBCode 保证关键词 lookbehind 一致.
# ══════════════════════════════════════════════════════════

# ★用 preload 常量而不是靠 class_name 全局注册 —— 新建脚本在编辑器重扫之前
#   全局类名不存在, 无头跑测试会 "Identifier UIPalette not declared"。
const UIPalette = preload("res://scripts/util/ui_palette.gd")

# 颜色字母 → val-class
const COLOR_CLASS := {
	"N": "val-normal", "P": "val-pierce", "S": "val-shield",
	"H": "val-heal", "B": "val-buff", "D": "val-def",
	"M": "val-magic", "T": "val-true",
	## ★★E = 【算出来的中性数值】(2026-10-02 加)。原来一个**非伤害**的算术数值
	##   只能借 `{N:}`(= 物理伤害色 #ff4444) —— 赌徒龟「立刻以约 {N:1/MULTI_ASPD}
	##   **倍攻击速度**再打一次普攻」就是这么来的: 一个攻速倍率染成了物理伤害红。
	##   参考自己的规矩是「只有伤害数值上色, 别的不上」(ref/20260930-LoL文案体例.md §6.2),
	##   而我们连"不上色的算术数值"这一档都没有 ⇒ 补上。
	"E": "val-emph",
}

# val-class → hex。三色伤害等语义色【引用 UIPalette】, 不再写字面量
# (2026-07-22: 物理红原为 #ff6b6b, 与飘字/统计面板的 #ff4444 打架; 用户拍板统一到后者)
const VAL_HEX := {
	"val-normal": UIPalette.PHYS, "val-magic": UIPalette.MAGIC, "val-true": UIPalette.TRUE_DMG,
	"val-pierce": UIPalette.PIERCE, "val-shield": UIPalette.SHIELD_TEXT, "val-heal": UIPalette.HEAL,
	"val-buff": UIPalette.BUFF, "val-def": UIPalette.DEF, "val-extra": "#ffcc00",
	"val-burn": "#ff6600", "val-lifesteal": "#e85d75", "val-dot": "#9b59b6",
	"val-stun": "#fbbf24", "val-crit": UIPalette.PHYS, "val-crit-dmg": "#ffaa33",
	"val-reflect": "#94a3b8", "val-heal-reduce": "#a78bfa", "val-atk": UIPalette.PHYS,
	"val-aspd": UIPalette.ASPD, "val-move": UIPalette.MOVE,
	"val-keyword": UIPalette.KEYWORD,
	## 段标记(「主动：」「被动：」) —— LoL 的 spellActive/spellPassive, 它俩合计 164 次。
	## ★★**复用专名那一个色, 不新开一种**: 我刚量完战场噪声(我们是参考的 4 倍),
	##   不该转头自己往调色板里添乱。段标记与专名都是「这是个名字/标题」, 同一类待遇。
	"val-section": UIPalette.KEYWORD,
}

# 关键词自动上色 (照搬 PoC ui-skill-text.js:107-136, 顺序敏感 — 长词在前)
# [pattern, val-class, 可选 icon-key]; pattern 是 PCRE2 (支持 lookbehind/lookahead).
# ★第 3 项 = 属性图标 key(assets/sprites/stats/<key>-icon.png), 有则在该关键词【前面】内联一枚图标
#   (用户2026-07-24 需求·选 A: 只给【真属性】加图标, 伤害类型/DoT/控制词 保持彩色字不加图标)。
const ICON_PX := 16     # 内联属性图标默认像素高(没传字号时的兜底; 传了字号则按字号缩放, 见 render_bbcode)
const KEYWORD_RULES := [
	## ★★2026-10-02 加两族, 依据是实抓 LoL 16.19.1 的 860 条技能 / 688 条详细版 tooltip,
	##   把**渲染标签全统计了一遍**(上一轮我只数了 3 个伤害类型标签, 漏掉另外 27 种):
	##     keywordMajor(专名) 308 次 —— 非伤害类第一名, 而我们【X】标了 39 处却零上色
	##     status(控制/状态)  509 次 —— 而我们只给了「眩晕」一条色, 另外 109 处是裸字
	##
	## 【专名】放**最前面**: 它是整段里最该先被认出来的东西。
	## ⚠ 里层会嵌套: 【奶油护盾】里的「护盾」仍会被后面那条规则再包一层 span,
	##   BBCode 是内层优先 ⇒ 读作「专名色的【奶油 + 护盾色的护盾】」。这是有意保留的 ——
	##   护盾两个字本来就该读成护盾; 全库只有 3 个专名含关键词(奶油/幽灵/终极护盾)。
	["【[^】]{1,12}】", "val-keyword"],
	## 【段标记】「主动：」「被动：」——照 LoL 的 spellActive/spellPassive, **加粗不加色**。
	##   (加粗那一步在 html_to_bbcode 里按 class 判, 与专名共用同一条分支。)
	["(?<!\">)(?:主动|被动)：", "val-section"],
	## 【控制/状态】LoL 把这些**全归一个 status 色**(509 次)。我们照这个思路, 但**没照抄它的紫**
	##   —— 那个在我们这儿已经是 DoT(诅咒/中毒)的色。用户:「不需要一模一样抄, 要的是思路」。
	##   原来只有「眩晕」有色, 现在 击飞48/减速15/击退21/嘲讽9/定身7/束缚3/时停3/沉默2/缴械1 一起归位。
	["(?<!\">)击飞(?!<)", "val-stun"], ["(?<!\">)击退(?!<)", "val-stun"],
	["(?<!\">)减速(?!<)", "val-stun"], ["(?<!\">)嘲讽(?!<)", "val-stun"],
	["(?<!\">)定身(?!<)", "val-stun"], ["(?<!\">)(?<!泡泡)束缚(?!<)", "val-stun"],
	["(?<!\">)沉默(?!<)", "val-stun"], ["(?<!\">)缴械(?!<)", "val-stun"],
	["(?<!\">)恐惧(?!<)", "val-stun"],   # 无头龟·恐吓(2026-10-15: 原靠手写伤害红上色, 改回控制色)
	["(?<!\">)冰寒(?!<)", "val-stun"], ["(?<!\">)冰封(?!<)", "val-stun"], ["(?<!\">)倒戈(?!<)", "val-stun"],   # 2026-10-15 体检: 控制效果统一一色(冰寒原来手写魔法蓝)
	## ★★`(?!止)`(2026-10-10): 中文没有词边界, 052 左轮手枪「子弹为 0 时停止射击」里的「时停」
	##   是「时 + 停止」, 原来被染成控制色, 读着像这件装备会时停。守卫: tools/keyword_false_positive_audit.py
	["(?<!\">)时停(?!止|<)", "val-stun"],
	## 11-28 用户「整个物理护盾要染色…魔法护盾也要全部染色」: 整词一种颜色, 跟它挡的伤害类型(排在「物理 / 魔法 / 护盾」单字规则前)
	["(?<!\">)物理护盾(?!<)", "val-normal"], ["(?<!\">)魔法护盾(?!<)", "val-magic"],
	["物理伤害", "val-normal"], ["魔法伤害", "val-magic"], ["真实伤害", "val-true"],
	["(?<!\">)真实(?!伤害|<)", "val-true"], ["(?<!\">)物理(?!伤害|<)", "val-normal"],
	## ★★`(?!波|光线)`(2026-10-10): 「魔法波」(双头龟融合技, 实际打的是物理/真实伤害)、
	##   「魔法光线」(水晶球) 是技能里的称呼, 不是伤害类型 —— 染成魔法蓝会把魔法波读成魔法伤害。
	##   「魔法护盾」(海藻, 只吸收魔法伤害) 保留上色: 那里的「魔法」说的正是伤害类型。
	["(?<!\">)魔法(?!伤害|穿透|波|光线|飞弹|<)", "val-magic"], ["防御力加成", "val-def", "def"],
	["(?<!\">)攻击力(?!<)", "val-normal", "atk"], ## ★颜色走【穿透自己一族】(橙)不是 val-def(黄): `ICON_CLASS_EXTRA` 早就定了
	##   「armorpen → val-burn」, 理由是 armorpen(裂盾) 与 def(盾) 形状 IoU 0.70,
	##   同色就彻底分不出。这条规则第一版写 val-def, `verify_stat_icon_color ⑦` 当场红 —— 它是对的。
	["(?<!\">)护甲穿透(?!<)", "val-burn", "armorpen"],
	["(?<!\">)护甲(?!穿透|<)", "val-def", "def"], ["(?<!\">)(?:魔法穿透|魔抗穿透|法穿)(?!<)", "val-dot", "magicpen"], ["(?<!\">)魔抗(?!穿透|<)", "val-magic", "mr"],
	["(?<!\">)(?<=目标|敌人)最大生命值?(?!<)", "val-emph", ""], ["(?<!\">)(?<=其)最大生命值?(?!<)", "val-emph", ""], ["(?<!\">)最大生命值?(?!<)", "val-heal", "hp"], ["(?<!\">)最大HP(?!<)", "val-heal", "hp"],
	["(?<!\">)治疗削减(?!<)", "val-heal-reduce"], ["(?<!\">)灼烧(?!<)", "val-burn"],
	["(?<!\">)生命偷取(?!<)", "val-lifesteal", "lifesteal"], ["(?<!\">)眩晕(?!<)", "val-stun"],
	## 「圣光护盾」是一个名字: 连「圣光」一起认, 整个名字一种颜色。
	## ★11-28 护盾不再带行内图标(用户「英雄联盟对这种护盾值…压根也没有专门的图标啊，所以我为什么要图标呢？」):
	##   原来那张空心八边形嵌在字里读成「〇」, 很突兀; LoL 的护盾在文案里只是带色的字。
	["(?<!\">)诅咒(?!<)", "val-dot"], ["(?<!\">)(?:圣光)?护盾(?!<)", "val-shield"],
	["(?<!\">)中毒(?!<)", "val-dot"], ["(?<!\">)流血(?!<)", "val-lifesteal"],
	## ★11-29 用户「反伤带这种图标并不是很适合吧」(015 荆棘盾牌「每累计反伤 300 伤害」/ 082 护心甲「每反伤 15 次」):
	##   图标代表「反伤」这项属性; 正文里说的是反伤这件事(或 082 自己的魔法反击, 它根本不加反伤属性) ⇒ 只上色不带图标。
	##   只有写成属性加成「反伤 +X%」(龟技能 ShellSystem 觉醒) 才带图标, 同护盾 11-28 去图标的道理。
	["(?<!\">)反伤(?= ?\\+)(?!<)", "val-reflect", "reflect"],
	["(?<!\">)反伤(?!<)", "val-reflect"],
	["(?<!\">)暴击率(?!<)", "val-crit", "crit"], ["(?<!\">)暴击伤害(?!<)", "val-crit-dmg", "crit-dmg"],
	## 11-29: 「每成功闪避一次」是动词只上色; 「15% 闪避」是属性才带图标(同反伤)
	["(?<!\">)(?<=%)闪避(?!<)", "val-buff", "dodge"], ["(?<!\">)(?<=% )闪避(?!<)", "val-buff", "dodge"], ["(?<!\">)闪避(?!<)", "val-buff"], ["(?<!\">)移动速度(?!<)", "val-move", "move"],
	["(?<!\">)攻击速度(?!<)", "val-aspd", "aspd"], ["(?<!\">)射程(?!<)", "val-def", "range"],
	## ★★2026-10-02 补: 22 张属性图标 10-01 全重做完, 实测**只有 12 种会被内联出来**
	##   —— 另外 10 张【一次都没被用到】, 玩家一张看不到。
	##   怎么量的: 不是 grep(路径是 `"%s-icon.png" % key` 拼出来的, grep 文件名必然是 0;
	##   grep key 又会被本表里的转义引号切断正则) —— 是**把全库 420 段文案过一遍
	##   `render_bbcode`, 收集它真正吐出的图标路径**。问产品自己的账, 不做静态猜。
	##   下面 5 条 + 上面两条补 key, 覆盖 7 个。
	## ⚠ 剩下 2 个(`shieldamp` / `shieldheal`)**全库文案 0 次出现** ——
	##   没有文案可挂, 不为了让图标"有人用"去硬造词。登记在这里。
	["(?<!\">)(?:龟能充能|充能速度)(?!<)", "val-extra", "echarge"],
	## ★「龟能」本身也带图标(用户 2026-10-22「斧头的龟能…不加符号？」): 生命值、攻击力都有图标, 唯独龟能没有。
	##   用电池那张 `maxenergy`(原来全库 0 次出现)。`(?!充能)` 让「龟能充能」仍走上面那条闪电图标。
	["(?<!\">)龟能(?!充能)(?!<)", "val-extra", "maxenergy"],
	["(?<!\">)(?:治疗效果提升|受到的治疗)(?!<)", "val-heal", "healamp"],
	["(?<!\">)增伤(?!<)", "val-normal", "dmg-amp"],
	["(?<!\">)(?:伤害减免|减伤)(?!<)", "val-reflect", "dmg-red"],
	["(?<!\">)额外伤害(?!<)", "val-extra"],
]

## 英文版关键词上色(2026-11-23 · 方案书 20261118c): 与上表同一套颜色 / 图标, 按英文措辞写。
##   ★英文有大小写与词形; 且这一步跑在 HTML 上 —— class 名(val-shield)、图标路径(shield-icon.png)里也有这些词,
##     一律用 (?<![-/\w]) … (?![-\w"]) 挡住, 只认正文里的整词。顺序同上: 专名 → 段标记 → 控制 → 伤害类型 → 属性。
const _W0 := "(?<![-/\\w\">])"
const _W1 := "(?![-\\w\"<])"
const KEYWORD_RULES_EN := [
	["\\[[^\\[\\]<>]{1,28}\\]", "val-keyword"],
	["(?<!\">)(?:Active|Passive):", "val-section"],
	[_W0 + "(?i:knock(?:s|ed|ing)? (?:\\w+ ){0,2}?up|knock-ups?)" + _W1, "val-stun"],
	[_W0 + "(?i:knock(?:s|ed|ing)? (?:\\w+ ){0,2}?back)" + _W1, "val-stun"],
	[_W0 + "(?i:slow(?:s|ed|ing)?)" + _W1, "val-stun"],
	[_W0 + "(?i:taunt(?:s|ed|ing)?)" + _W1, "val-stun"],
	[_W0 + "(?i:stun(?:s|ned|ning)?)" + _W1, "val-stun"],
	[_W0 + "(?i:fear(?:ed)?)" + _W1, "val-stun"],
	[_W0 + "(?i:chill(?:ed)?)" + _W1, "val-stun"],
	[_W0 + "(?i:freez(?:e|es|ing)|frozen)" + _W1, "val-stun"],
	[_W0 + "Time Stop" + _W1, "val-stun"],
	[_W0 + "(?i:physical shield)" + _W1, "val-normal"], [_W0 + "(?i:magic shield)" + _W1, "val-magic"],   # 11-28 同中文: 整词跟伤害类型色
	[_W0 + "(?i:physical damage)" + _W1, "val-normal"],
	[_W0 + "(?i:magic damage)" + _W1, "val-magic"],
	[_W0 + "(?i:true damage)" + _W1, "val-true"],
	[_W0 + "Armor Pen" + _W1, "val-burn", "armorpen"],
	[_W0 + "Armor" + _W1, "val-def", "def"],
	[_W0 + "Magic Pen" + _W1, "val-dot", "magicpen"],
	[_W0 + "Magic Resist" + _W1, "val-magic", "mr"],
	["(?<=target's |enemy's |its )(?i:max health)" + _W1, "val-emph", ""],
	[_W0 + "(?i:max health)" + _W1, "val-heal", "hp"],
	[_W0 + "Grievous Wounds" + _W1, "val-heal-reduce"],
	[_W0 + "Burn" + _W1, "val-burn"],
	[_W0 + "Lifesteal" + _W1, "val-lifesteal", "lifesteal"],
	[_W0 + "(?i:curse[ds]?)" + _W1, "val-dot"],
	[_W0 + "(?:Holy )?(?i:shield)" + _W1, "val-shield"],   # 11-28 同中文: 护盾不带行内图标
	[_W0 + "Poison" + _W1, "val-dot"],
	[_W0 + "Bleed" + _W1, "val-lifesteal"],
	[_W0 + "Thorns" + _W1, "val-reflect", "reflect"],
	[_W0 + "Crit Chance" + _W1, "val-crit", "crit"],
	[_W0 + "Crit Damage" + _W1, "val-crit-dmg", "crit-dmg"],
	[_W0 + "Dodge" + _W1, "val-buff", "dodge"],
	[_W0 + "(?i:move speed)" + _W1, "val-move", "move"],
	[_W0 + "(?i:attack speed)" + _W1, "val-aspd", "aspd"],
	[_W0 + "(?i:attack damage)" + _W1, "val-normal", "atk"],
	[_W0 + "Attack(?! [Ss]peed)" + _W1, "val-normal", "atk"],
	[_W0 + "Energy Charge" + _W1, "val-extra", "echarge"],
	[_W0 + "Energy" + _W1, "val-extra", "maxenergy"],
	[_W0 + "Damage Amp" + _W1, "val-normal", "dmg-amp"],
	[_W0 + "Damage Reduction" + _W1, "val-reflect", "dmg-red"],
	[_W0 + "(?i:bonus damage)" + _W1, "val-extra"],
]


## 属性图标的「固定身份色」—— 2026-10-01 全套图标改成【纯白模板】后, 消费点必须染色,
## 否则 22 张图标在屏幕上是同一个白(重做方案书 docs/plans/20260930-属性图标重做.md)。
##
## ★为什么不是「染成这一行文字的颜色」: 实测同一个"攻击"在三个界面的文字色是
##   #ff9d8a(战斗信息面板) / #ff9f43(图鉴属性牌) / UIPalette.PHYS(备战席) —— 三个值。
##   跟着文字走 = 图标也跟着漂。图标要做成属性的**固定身份**: 全项目一个属性一个色。
##
## ★也不新建一张颜色表。两段来源都是现成的:
##   ① 先查 KEYWORD_RULES —— 它第 3 项本来就是图标 key, 第 2 项就是色类。12 个 key
##      这样就有了, 而且以后谁改了规则的颜色, 图标**自动跟着走**。
##   ② 剩下 10 个(KEYWORD_RULES 里没有内联图标的)落到 ICON_CLASS_EXTRA。它映到的是
##      **已有的 val 色类**, 不是新的十六进制 —— UIPalette 仍是颜色的唯一出处。
const ICON_CLASS_EXTRA := {
	## ★★这两个"穿透"原来跟着被穿的属性走(armorpen→val-def 黄 / magicpen→val-magic 蓝),
	##   理由是"与 KEYWORD_RULES 里那条文字规则同色类"。**量完发现那是错的**:
	##   `armorpen`(裂开的盾) 与 `def`(盾) 形状 IoU 0.70 且同色; `magicpen`(星爆) 与 `mr`(菱形) 0.71 且同色
	##   —— 而 v0.19.481 的路线图里我写的是「靠运行时染不同颜色区分」。**染色根本没把它们分开。**
	##   改成穿透自己一族: 护甲穿透=橙(攻击性)、法术穿透=紫。judge 见 verify_stat_icon_color ⑦。
	"armorpen": "val-burn",
	"magicpen": "val-dot",
	"maxenergy": "val-extra", "echarge": "val-extra",   # 龟能
	"healamp": "val-heal", "shieldheal": "val-heal",
	"shieldamp": "val-shield",
	"shield": "val-shield",   # 11-28 文案里护盾不再带图标(KEYWORD_RULES 那条去掉了第三项); 战报「护盾」页签仍用这张图, 颜色同护盾字
	"reflect": "val-reflect",                           # 与"反伤"同色类
	"dmg-amp": "val-normal", "dmg-red": "val-reflect",
	"tenacity": "val-stun",                             # 韧性 = 抗控制, 与控制词(眩晕/减速)同色类(2026-10-06 新图标)
}

static var _ICON_COL_CACHE := {}


## 传图标 key("atk") 或完整路径("res://assets/sprites/stats/atk-icon.png") 都可以。
static func stat_icon_color_of(key_or_path: String) -> Color:
	var k := key_or_path
	if k.ends_with(".png"):
		k = k.get_file().trim_suffix("-icon.png")
	if _ICON_COL_CACHE.has(k):
		return _ICON_COL_CACHE[k]
	var cls := ""
	for r in KEYWORD_RULES:
		if (r as Array).size() >= 3 and str(r[2]) == k:
			cls = str(r[1])
			break
	if cls == "":
		cls = str(ICON_CLASS_EXTRA.get(k, ""))
	## ★故意不兜底成白。兜底成白 = 以后加一个属性忘了登记就静默变白, 跟重做前一模一样,
	##   而那正是这次要治的毛病。洋红是刺眼的, 并且 verify_stat_icon_color 会在门禁里先拦下。
	var c: Color = Color("#ff00ff")
	if cls != "" and VAL_HEX.has(cls):
		c = Color(str(VAL_HEX[cls]))
	_ICON_COL_CACHE[k] = c
	return c


## 安全计算 expr: 用 Expression 把 ATK/atkScale… 替换成真值再算; 失败原样返回. PoC evalSkillExpr.
## 表达式里出现的 `类名.常量名` —— 求值前先换成数值(见 _sub_consts 的说明)。
static var _CONST_IN_EXPR := RegEx.create_from_string("[A-Z][A-Za-z0-9_]*\\.[A-Z][A-Z0-9_]{2,}")


## 把表达式里的 `类名.常量名` 替换成它的数值。
##
## ★为什么要有这个: `{N:0.9*ATK}` 里的 0.9 是**手写的**, 跟代码没有任何绑定 ——
##   代码系数改成 1.1, 文案照样显示 0.9。它和占位符外面那些裸数字是同一个毛病,
##   只是藏在公式里更不容易被发现(实测这类有 289 个, 占"没人验"的 60%)。
##   有了这个预处理, 文案可以写 `{N:StoneSystem.HIT_ATK_COEF*ATK}`, 真正跟着代码走。
##
## ★解析不出来时**故意不兜底**: 原样留着 → Expression.parse 失败 → eval_expr 返回原文
##   → 渲染门禁报"占位符没渲染出来"。宁可当场红, 也不要静默显示一个错数。
static func _sub_consts(expr: String) -> String:
	if not _CONST_IN_EXPR.search(expr):
		return expr
	var out := ""
	var last := 0
	for m in _CONST_IN_EXPR.search_all(expr):
		out += expr.substr(last, m.get_start() - last)
		var raw := m.get_string(0)
		var v := const_of(raw)
		## const_of 解析不了会回 "{C:...}" —— 那种原样放回去, 让上面那条规矩生效。
		out += (raw if v.begins_with("{C:") else v)
		last = m.get_end()
	return out + expr.substr(last)


static func eval_expr(expr: String, vars: Dictionary) -> Variant:
	expr = _sub_consts(expr)
	var names := PackedStringArray(vars.keys())
	var values: Array = []
	for k in names:
		values.append(vars[k])
	var e := Expression.new()
	if e.parse(expr, names) != OK:
		return expr.strip_edges()
	var r = e.execute(values, null, false)
	if e.has_execute_failed():
		return expr.strip_edges()
	if r is float or r is int:
		return roundi(r)
	return r


## 拼 vars 上下文 (PoC buildSkillVars). f = fighter dict, s = skill dict.
static func build_vars(f: Dictionary, s: Dictionary) -> Dictionary:
	var fn := func(k: String, fallback: float = 0.0) -> float:
		return float(s[k]) if (s.has(k) and (s[k] is float or s[k] is int)) else fallback
	var ob := func(k: String) -> Dictionary:
		return s[k] if (s.has(k) and s[k] is Dictionary) else {}
	var p: Dictionary = f.get("passive", {}) if f.get("passive", null) is Dictionary else {}
	var drones: Array = f.get("_drones", [])
	var drone_n: int = drones.size() if not drones.is_empty() else int(p.get("droneCount", 0))
	var armor_break: Dictionary = ob.call("armorBreak")
	var atk_down: Dictionary = ob.call("atkDown")
	var def_down: Dictionary = ob.call("defDown")
	var def_up: Dictionary = ob.call("defUp")
	var def_up_pct: Dictionary = ob.call("defUpPct")
	var hot: Dictionary = ob.call("hot")
	return {
		"ATK": int(f.get("atk", 0)), "DEF": int(f.get("def", 0)), "CRIT": float(f.get("crit", 0.0)),   # CRIT: 装备「N×暴击率」项(11-28)
		"MR": int(f.get("mr", 0)), "HP": int(f.get("maxHp", 0)),
		"LV": int(f.get("lv", f.get("level", f.get("_level", 1)))),   # ★对局单位的等级在 "level"(battle_spawn); 原来只读 lv/_level ⇒ 对局里永远按 1 级算
		"hits": fn.call("hits", 1.0), "power": fn.call("power"), "pierce": fn.call("pierce"), "cd": fn.call("cd"),
		"atkScale": fn.call("atkScale"), "defScale": fn.call("defScale"), "dmgScale": fn.call("dmgScale"),
		"hpPct": fn.call("hpPct"), "mrScale": fn.call("mrScale"), "arrowScale": fn.call("arrowScale"),
		"shieldScale": fn.call("shieldScale"), "trapScale": fn.call("trapScale"),
		"burstScale": fn.call("burstScale"), "counterScale": fn.call("counterScale"),
		"shieldHpPct": fn.call("shieldHpPct"), "shieldDuration": fn.call("shieldDuration"),
		"shieldHealPct": fn.call("shieldHealPct"), "shieldBreak": fn.call("shieldBreak"),
		"burnAtkScale": fn.call("burnAtkScale"), "burnHpPct": fn.call("burnHpPct"), "burnTurns": fn.call("burnTurns"),
		"execThresh": fn.call("execThresh"), "execCrit": fn.call("execCrit"), "execCritDmg": fn.call("execCritDmg"),
		"fearTurns": fn.call("fearTurns"), "fearReduction": fn.call("fearReduction"),
		"splashPct": fn.call("splashPct"), "duration": fn.call("duration"),
		"atkUpPct": fn.call("atkUpPct"), "atkUpTurns": fn.call("atkUpTurns"),
		"bindPct": fn.call("bindPct"), "dodgePct": fn.call("dodgePct"), "dodgeTurns": fn.call("dodgeTurns"),
		"minScale": fn.call("minScale"), "maxScale": fn.call("maxScale"),
		## ★熔岩龟变身(2026-08-22 文案根除): 这几个值就在**同一个 passive 对象**里
		##   (`transformHpScale: 2.5` …), 而文案里又手写了一遍 "250%"/"20%"/"15 秒"/"100" ——
		##   同一个对象内部自己跟自己分歧, 是最没道理的一类。补进变量表后文案直接引用。
		##   ⚠ 这张表是**固定白名单**, 天生会漏(memory [[fb-recursive-scan-not-structured-walk]]);
		##     新字段要用就得来这里加一行, 别指望它自动认。
		"transformHpScale": fn.call("transformHpScale"), "transformAtkScale": fn.call("transformAtkScale"),
		"transformDefScale": fn.call("transformDefScale"), "transformMrScale": fn.call("transformMrScale"),
		"transformDuration": fn.call("transformDuration"), "rageMax": fn.call("rageMax"),
		"healPct": fn.call("healPct"), "heal": fn.call("heal"), "shield": fn.call("shield"),
		"crit": f.get("crit", 0.25),
		"armorBreakPct": armor_break.get("pct", 0), "armorBreakTurns": armor_break.get("turns", 0),
		"atkDownPct": atk_down.get("pct", 0), "atkDownTurns": atk_down.get("turns", 0),
		"defDownPct": def_down.get("pct", 0), "defDownTurns": def_down.get("turns", 0),
		"defUpVal": def_up.get("val", 0), "defUpTurns": def_up.get("turns", 0),
		"defUpPctVal": def_up_pct.get("pct", 0), "defUpPctTurns": def_up_pct.get("turns", 0),
		"hotPerTurn": hot.get("hpPerTurn", 0), "hotTurns": hot.get("turns", 0),
		"shieldFlat": fn.call("shieldFlat"), "shieldHpPctVal": fn.call("shieldHpPct"),
		"totalScale": fn.call("totalScale"), "shieldTurns": fn.call("shieldTurns"),
		"defBoostTurns": fn.call("defBoostTurns"), "stunAfter": fn.call("stunAfter"),
		"transferPct": fn.call("transferPct"),
		"goldCoins": int(f.get("gold", f.get("_goldCoins", 0))),   # ★对局单位的金币在 "gold"(10-16): 原来只读没人写的 _goldCoins ⇒ 打击预览恒按 0 金币
		"droneCount": drone_n,
		"mechHp": drone_n * int(p.get("mechHpPer", 30)),
		"mechAtk": drone_n * int(p.get("mechAtkPer", 5)),
		"bambooGainedHp": int(f.get("_bambooGainedHp", 0)),
		"stoneDefGained": int(f.get("_stoneDefGained", 0)),
		"rockLayers": int(f.get("_rockLayers", 0)),
		"initDef": int(f.get("_initDef", f.get("baseDef", f.get("def", 0)))),
		"capTurns": int(p.get("capTurns", 0)),
		"maxDefInitPct": int(p.get("maxDefInitPct", 0)),
		"lavaTransformTurns": int(f.get("_lavaTransformTurns", 0)),
		"hunterKills": int(f.get("_hunterKills", 0)),
		"hunterStolenAtk": int(f.get("_hunterStolenAtk", 0)),
		"hunterStolenDef": int(f.get("_hunterStolenDef", 0)),
		"hunterStolenHp": int(f.get("_hunterStolenHp", 0)),
		"hunterStolenMr": int(f.get("_hunterStolenMr", 0)),
		"resilienceDef": int(f.get("_twoHeadResStacks", 0)),
		"resilienceMr": int(f.get("_twoHeadResStacks", 0)),
		"lifesteal": int(f.get("_lifestealPct", 0)),
		"stackMax": fn.call("stackMax") if fn.call("stackMax") > 0 else int(p.get("stackMax", 0)),
		"maxStacks": fn.call("maxStacks") if fn.call("maxStacks") > 0 else int(p.get("maxStacks", 0)),
		"pctPerStack": fn.call("pctPerStack") if fn.call("pctPerStack") > 0 else int(p.get("pctPerStack", 0)),
		"atkPct": fn.call("atkPct") if fn.call("atkPct") > 0 else int(p.get("atkPct", 0)),
		"defPct": fn.call("defPct") if fn.call("defPct") > 0 else int(p.get("defPct", 0)),
		"defBuffAmp": fn.call("defBuffAmp") if fn.call("defBuffAmp") > 0 else int(p.get("defBuffAmp", 0)),
		"perCoinPierce": fn.call("perCoinAtkPierce"),
		"perCoinNormal": fn.call("perCoinAtkNormal"),
	}


# 缓存编译的 RegEx (静态构造一次)
static var _token_re: RegEx
static var _span_re: RegEx
static var _keyword_re: Array = []
static var _keyword_lang := ""


## 关键词规则按当前语言编一次; 换了语言再编(设置里来回切)。
static func _ensure_kw() -> void:
	if _keyword_lang == Lang.code and not _keyword_re.is_empty():
		return
	_keyword_lang = Lang.code
	_keyword_re.clear()
	for rule in (KEYWORD_RULES_EN if Lang.is_en() else KEYWORD_RULES):
		_keyword_re.append([RegEx.create_from_string(rule[0]), rule[1], (rule[2] if rule.size() > 2 else "")])


static func _ensure_re() -> void:
	if _token_re == null:
		## ★★字母表【从 COLOR_CLASS 生成】, 不手写第二份 (2026-10-02)。
		## 原来这里写死 `[NPHSBDMTC]` —— 我往 COLOR_CLASS 加了 `"E"` 之后, 颜色那一份认它、
		## **求值这一份不认**, 于是 `{E:1/X}` 落进后半个分支当成整个表达式求值, 印出字面量
		## `E:1/0.1667`。门禁 `verify_codex_text` 的「占位符全部能求出数字」当场抓到。
		## ⇒ 同一个概念出现两份白名单, 必有一份会落后(memory `fb-new-table-doesnt-inherit-old-rules`)。
		var _letters := ""
		for k in COLOR_CLASS:
			_letters += str(k)
		_letters += "C"   # C = 直接读代码常量, 不走 COLOR_CLASS
		_token_re = RegEx.create_from_string("\\{([%s]):([^}]+)\\}|\\{([^}]+)\\}" % _letters)
		_span_re = RegEx.create_from_string("<span\\s+(?:class=\"([^\"]+)\"|style=\"color:\\s*(#[0-9a-fA-F]+)[^\"]*\")[^>]*>([^<]*)</span>|([^<]+)")


## 占位符 `{X:expr}` 的**唯一**解析口径。
##
## ★★2026-10-02 开这个口子的理由: 这张字母表在仓里有过**三份**——
##   `COLOR_CLASS`(颜色) / `_token_re`(求值) / `tests/verify_codex_text.gd` 自己又抄了一份。
##   我往 COLOR_CLASS 加了 `"E"` 之后前两份对上了、第三份没有, 于是门禁红在
##   「`{E:1/X}` 印出字面量 `E:1/0.1667`」。那个测试文件自己的注释里早就写着
##   「这是同一晚第三次踩**消费方各写各的求值器**」—— 这回是第四次。
## ⇒ 谁要扫占位符就调这个函数, 不许再抄正则(memory `fb-hand-rolled-copies-drift`)。
static func token_regex() -> RegEx:
	_ensure_re()
	return _token_re


## ★推导式默认收起(2026-10-14 · docs/plans/20261014-龟技能文案默认给结论.md)。
##   「（50%×攻击力(40) = 20）生命值」→「20（🗡）生命值」: 默认给结论, 系数来源只留属性小图标 ——
##   照 LoL 默认态「74 (🔮) 魔法伤害」, 按 Shift 才是「74 = (60 + 80%🔮)」(ref/20260930-LoL文案体例.md §6.1)。
##   只收「括号里有 `= {X:…}`」这一种形状(全库 159 处); 数据一个字不改, 打开 show_formula 原样恢复。
##   图鉴详情页永远显示推导式(资料页没有具体单位, 结论只是示例数 —— 用户 10-14「图鉴里全部放显示公式的」);
##   战斗信息面板 / 选龟页给结论(对局里有具体单位, 照 LoL 对局悬浮提示)。守卫: tests/verify_skill_formula_collapse.gd
static var show_formula := false
## 推导式里「攻击力({ATK})」这类当前属性值: 结论在前之后不再需要(云顶技能卡「365 = 450% 🗡 + 50% 🔮」没有当前值)。
static var _cur_stat_re: RegEx = null
const _FORMULA_ICONS := [["攻击力", "atk"], ["最大生命值", "hp"], ["已损失生命值", "hp"], ["护甲", "def"], ["魔抗", "mr"]]
static var _formula_re: RegEx = null


static func collapse_formulas(template: String) -> String:
	if not template.contains("="):
		return template
	if _formula_re == null:
		_formula_re = RegEx.create_from_string("[（(]((?:[^（）()]|\\([^()]*\\))*?)=\\s*(\\{[A-Z]:[^}]+\\}%?)\\s*[）)]")
	var out := ""
	var last := 0
	for m in _formula_re.search_all(template):
		var lhs := m.get_string(1)
		var icons := ""
		var seen := {}
		var lhs_own := lhs.replace("目标最大生命值", "").replace("目标已损失生命值", "")   # 11-29: 目标的生命值不挂自己的生命图标
		for pair in _FORMULA_ICONS:
			if lhs_own.contains(str(pair[0])) and not seen.has(pair[1]):
				seen[pair[1]] = true
				icons += "<img src=\"res://assets/sprites/stats/%s-icon.png\"/>" % str(pair[1])
		var before := template.substr(last, m.get_start() - last)
		var val := m.get_string(2)
		if before != "" and not before.ends_with(" ") and not before.ends_with("\n"):
			val = " " + val
		if show_formula:
			## ★图鉴 / 选龟页: 结论在前、系数在括号里(2026-10-14 用户「改啊」: 照云顶技能卡与 LoL 的顺序,
			##   「20（50% 攻击力）」而不是旧的「（50%×攻击力(40) = 20）」—— 先算式后结果是反的, 当前值 (40) 也不该在里面)。
			if _cur_stat_re == null:
				_cur_stat_re = RegEx.create_from_string("\\(\\{[A-Za-z_]+\\}\\)")
			var ratio := _cur_stat_re.sub(lhs, "", true).replace("%×", "% ").strip_edges()
			## ★2026-10-15 照腕豪 R 的 Shift 说明「206 = (200 +120% bonus AD)」: 结果后面带「=」(用户「为什么不学他们的呢」)
			val += " =（" + ratio + "）"
		elif icons != "":
			val += "（" + icons + "）"
		else:
			var nxt := template.substr(m.get_end(), 1)
			if nxt != "" and not " \n，。、；：,.".contains(nxt):
				val += " "
		out += before + val
		last = m.get_end()
	return out + template.substr(last)


## ★伤害整段一个颜色(2026-10-15 照腕豪 R 实截: 从「206」到「physical damage」整段橙色, 中间的系数和
##   「40% of the grabbed enemy's bonus Health」也在里面 —— 用户「豪是整段伤害一个颜？是吗」)。
##   做法: 伤害数值 {N:}/{M:}/{T:}/{P:} 起, 到同一分句里的「物理伤害 / 魔法伤害 / 真实伤害」止, 外面包一层该伤害色的 span。
##   html_to_bbcode 是「最外层 span 颜色胜出」⇒ 里面的系数、图标、属性词都跟着变成伤害色; 图标照样显示。
##   颜色按【伤害词】定(物理/魔法/真实), 不按数值标签 —— 两者不一致时以玩家读到的伤害类型为准。
##   同句里找不到伤害词 ⇒ 不包(不是伤害的数值不该被染成伤害色)。
static var _dmg_tok_re: RegEx = null
static var _dmg_word_re: RegEx = null
const _DMG_WORD_CLASS := {"物理伤害": "val-normal", "魔法伤害": "val-magic", "真实伤害": "val-true"}

## ★2026-10-15 扩成三类(用户「被动没有吗」「弯刀又是什么情况」):
##   ① 伤害: 另认「{C:X%}% … 最大生命值 … X伤害」开头的百分比(海盗龟被动「造成其 25% 最大生命值的真实伤害」,
##      LoL 科加斯 E「2.5% of the target's max Health magic damage」整段魔法蓝)
##   ② 回复: 「回复」后面紧跟的数值 / 公式组起, 到同一分句的「生命值」止, 整段回复色(LoL 索拉卡 W「95 = (90 +50%) Health」整段绿)
##   ③ 护盾: 「获得」后面紧跟的数值 / 公式组 /「相当于…」起, 到同一分句的「护盾」止, 整段护盾色(LoL「# Shield」shield 标签 85 处)
static var _heal_re: RegEx = null
static var _shield_re: RegEx = null

static func wrap_damage_phrases(t: String) -> String:
	if _dmg_tok_re == null:
		_dmg_tok_re = RegEx.create_from_string("\\{[NMTP]:[^}]+\\}|\\{C:[^}]+%\\}%")
		_dmg_word_re = RegEx.create_from_string("(物理伤害|魔法伤害|真实伤害)|[，。；\\n]")
		## 数值: 占位符(可带收起后的「 =（系数）」) 或 未收起的整个公式组「（…）」
		var val := "(?:\\{[A-Z]:[^}]+\\}%?(?:\\s*=\\s*（[^（）]*）)?|（[^（）]*）)"
		## 「相当于…的生命值」与「X 外加 Y% 自身已损失生命值」也算(寒冰冰封 / 幽冥突袭 / 双头吸收实拍漏了)
		_heal_re = RegEx.create_from_string("(?<=回复)(\\s*)((?:相当于[^，。；\\n]{0,60}?的|" + val + "(?:\\s*外加[^，。；\\n]{0,50}?)?)[^，。；\\n（]{0,4}?生命值)")
		_shield_re = RegEx.create_from_string("(?<=获得)(\\s*)((?:相当于[^，。；\\n]{0,60}?的|" + val + ")\\s*(?:的)?护盾)")
	var out := ""
	var last := 0
	var pos := 0
	while true:
		var m := _dmg_tok_re.search(t, pos)
		if m == null:
			break
		var w := _dmg_word_re.search(t, m.get_end())
		if w == null or w.get_string(1) == "":
			pos = m.get_end()
			continue
		## 百分比常量开头的只认「…最大生命值…伤害」—— 「降低 30%…造成伤害」这类比例不是伤害量
		if m.get_string(0).begins_with("{C:") and not t.substr(m.get_end(), w.get_start() - m.get_end()).contains("生命值"):
			pos = m.get_end()
			continue
		var cls: String = _DMG_WORD_CLASS[w.get_string(1)]
		out += t.substr(last, m.get_start() - last) + "<span class=\"%s\">" % cls + t.substr(m.get_start(), w.get_end() - m.get_start()) + "</span>"
		last = w.get_end()
		pos = last
	out += t.substr(last)
	out = _heal_re.sub(out, "$1<span class=\"val-heal\">$2</span>", true)
	out = _shield_re.sub(out, "$1<span class=\"val-shield\">$2</span>", true)
	return out


## 渲染模板 → HTML (1:1 PoC renderSkillTemplate: token 展开 + 关键词上色).
static func render_html(template: String, f: Dictionary, s: Dictionary) -> String:
	_ensure_re()
	## ★先换语言(2026-11-23): 译文表里的模板保留 {N:expr} 等占位, 换完再展开 / 上色。中文时原样。
	template = Lang.t(template)
	template = wrap_damage_phrases(collapse_formulas(template))
	var vars := build_vars(f, s)
	# 1) token 展开
	var result := ""
	var last := 0
	for m in _token_re.search_all(template):
		result += template.substr(last, m.get_start() - last)
		var color := m.get_string(1)
		var expr := m.get_string(2)
		if expr == "":
			expr = m.get_string(3)
		## ★{C:类名.常量名} —— 直接读**代码里的常量**, 中间不经任何副本。
		##   写 {C:VenomDroneSystem.FOG_LIFE} 的文案, 改代码常量它自己就跟着变, 不存在"忘了同步"。
		var val = (const_of(expr) if color == "C" else eval_expr(expr, vars))
		if color != "" and color != "C" and COLOR_CLASS.has(color):
			result += "<span class=\"%s\">%s</span>" % [COLOR_CLASS[color], str(val)]
		else:
			result += str(val)
		last = m.get_end()
	result += template.substr(last)
	# 2) 关键词自动上色 (+ 属性词前内联图标·用户2026-07-24)
	return colorize_keywords(result)


## 关键词自动上色 + 真属性词前内联图标。输出是 HTML(span/img), 还要再过 html_to_bbcode。
##
## ★2026-10-01 从 render_html 里抽出来, 为的是**装备文案也能用同一份**。
##   抽出来而不是在装备那边另写一遍 —— memory `fb-hand-rolled-copies-drift`:
##   手抄的副本抄一次就永远落后一次(这张规则表 29 条, 而且还在长)。
## ★别人的「最大生命值」不配图标(2026-10-15 用户「你看看lol里面怎么写是目标最大生命值还是有自己最大生命值加成」):
##   LoL 实截 —— 目标的写字「2.5% of the target's max Health」(科加斯 E), 自己的才在公式里放♥(塞恩 W「+8%♥」)。
##   紧挨着的「目标最大生命值」靠 _KEYWORDS 里的回看规则; 这里补「其 25% 最大生命值」这种中间隔着数字 / 标签的。
##   中间只许出现空白、标签、占位符、数字、%、「的」—— 隔着别的字就不认(防止把同句里自己的属性也算成别人的)。
##   也不上回复色(val-emph = 普通字): 它是伤害短语的一部分, 颜色跟整段伤害走(LoL 科加斯 E 整段魔法蓝)。
static var _target_hp_re: RegEx = null

static func _mark_target_hp(t: String) -> String:
	if not t.contains("最大生命"):
		return t
	if _target_hp_re == null:
		## 11-29: 数字里带「/」(图鉴三档合写「3/4/6%」)原来认不出 ⇒ 145 图鉴「3/4/6% 最大生命值」挂上了自己的生命图标
		_target_hp_re = RegEx.create_from_string("(其|目标|敌人|该单位|对方)((?:\\s|<[^<>]*>|\\{[^{}]*\\}|[\\d.%/]|的)+)(最大生命值?)(?!<)")
	return _target_hp_re.sub(t, "$1$2<span class=\"val-emph\">$3</span>", true)


static func colorize_keywords(result: String) -> String:
	_ensure_re()
	_ensure_kw()
	result = _mark_target_hp(result)
	for kr in _keyword_re:
		var re: RegEx = kr[0]
		var cls: String = kr[1]
		var ico: String = kr[2]
		# 提取关键词文本: 用 sub 把每个匹配替换成 span; 匹配文本本身用 $0 (PCRE2 \0)
		var repl := "<span class=\"%s\">$0</span>" % cls
		if ico != "":   # 真属性 → 关键词【前】插一枚图标(html_to_bbcode 转 [img]); 伤害类型/DoT/控制词 ico="" 不插
			repl = "<img src=\"res://assets/sprites/stats/%s-icon.png\"/>" % ico + repl
		result = re.sub(result, repl, true)
	return result


## HTML → BBCode (span → [color]; PoC parseRichText 的 Godot 等价).
##
## ★栈式解析, 正确处理【嵌套 span】(2026-07-23 重写)。旧实现是一条正则
##   `<span..>([^<]*)</span>` —— 内层 `[^<]*` 一碰到嵌套的 `<` 就断裂, 外层 span
##   整个匹配失败 → 掉进「纯文本」分支 → `span class="val-true">` 这种【原始标签字面量
##   直接漏给玩家】。嵌套从两处天然产生: ①灰字注释里写了自动上色关键词(护甲/最大生命值/
##   真实伤害…)会被关键词规则包一层 span; ②手写 span 里放了 {token}(token 自展开成 span)。
##   实测 pets.json 有 58 处这样的泄漏, 且「别在灰字里写关键词」这条脆弱人肉约定谁都守不住。
##
## ★语义采【最外层 span 颜色胜出】: 灰字注释整段保持灰(去强调本意), 内层关键词不再抢色;
##   手写色块整段保持该色。对【无嵌套】输入与旧实现逐字节等价(仅多解码 &lt; 等实体), 只消泄漏不造泄漏。
static func html_to_bbcode(html: String, icon_px: int = ICON_PX) -> String:
	var _bold_open := false   # 专名 span 另加粗(见下方 val-keyword 分支)
	var _color_open := false  # 这一层 span 到底开没开 [color] —— val-emph 不开
	var s := html
	var out := ""
	var depth := 0   # span 嵌套深度; 只在最外层 span 开/合处发 [color]/[/color]
	var i := 0
	var n := s.length()
	while i < n:
		if s[i] == "<":
			var gt := s.find(">", i)
			if gt < 0:
				out += "<"   # 孤立的 < 当普通字符
				i += 1
				continue
			var tag := s.substr(i, gt - i + 1)
			i = gt + 1
			var low := tag.to_lower()
			if low.begins_with("<br"):
				out += "\n"
			elif low == "<b>": out += "[b]"
			elif low == "</b>": out += "[/b]"
			elif low == "<i>": out += "[i]"
			elif low == "</i>": out += "[/i]"
			elif low.begins_with("</span"):
				if depth > 0:
					depth -= 1
					if depth == 0:
						## ★只有真开过 [color] 才闭合 —— val-emph 是【只加粗不上色】的,
						##   无条件吐 [/color] 会让 BBCode 配对错位。
						if _color_open:
							out += "[/color]"
							_color_open = false
						if _bold_open:
							out += "[/b]"
							_bold_open = false
			elif low.begins_with("<span"):
				if depth == 0:
					## ★★专名另加粗(2026-10-02)。实拍量出来的问题: 专名色 #e6ddc9 与正文 #e8f2ff
					##   **亮度只差 19** —— 颜色是上去了(实测到 #bbb6a5 这类混色), 但肉眼分不出来。
					##   根因是**我抄了色值没抄对比关系**: LoL 的专名能跳出来, 是因为他们正文是
					##   暗褐 #a09b8c; 我们正文接近纯白, 奶白压根压不住。
					##   ⇒ 不另发明一个会跟现有色撞的色(黄已是 DEF、绿是 BUFF、紫是 DoT…),
					##     改成**加粗**: 字重是与颜色正交的一维, 不占色盘。
					if tag.contains("val-keyword") or tag.contains("val-section"):
						out += "[b]"
						_bold_open = true
					## ★★val-emph = 【强调, 但它不是伤害也不是属性】(2026-10-02)。
					## 【由来】实测本仓 `val-normal` 一个类在干三件事, 而它的色是
					##   `UIPalette.PHYS = #ff4444`(物理伤害色):
					##     ① 物理伤害(`物理伤害` 与 `{N:}` 数值) ② 攻击力属性(图标+文字)
					##     ③ **通用强调** —— 数据里手写了 111 处, 像「全场最远的敌人」
					##        「所有伤害」「射程」「选择本技能时」, 全渲染成物理伤害红。
					## ★判据不是我拍的, 是参考自己的规矩(`ref/20260930-LoL文案体例.md` §6.2,
					##   从那张干净 PNG 实测):「**只有伤害数值上色, 别的不上**
					##   —— `takes 55% reduced damage for 7 seconds` 里 55% 和 7 都是白的」。
					## ⇒ 强调改成**只加粗不上色**: 与 2026-10-02 段标记那次同一个理由 ——
					##   字重与颜色正交, 不往已经饱和的调色板里再添一种。
					## ★★2026-10-15 再改: 加粗也不要 —— 粗体走另一套像素字, 选龟页实拍「1 层墨迹」「23%」比旁边大一号
					##   (线条龟截图)。LoL 中性数字与普通字一样; 数据里手写的 103 处强调同日删掉。
					elif tag.contains("val-emph"):
						depth += 1
						continue
					out += "[color=%s]" % _span_color(tag)
					_color_open = true
				depth += 1
			elif low.begins_with("<img"):
				# 内联属性图标: <img src="res://..."/> → [img width=W color=C]path[/img](等比·高≈字高)。
				# ★放在 depth 判断【之外】: 图标插在关键词 span【前】, 此刻可能在灰字 span 内(depth>0),
				#   而 [img] 不受外面的 [color] 影响 —— 所以**它必须自己带 color=**。
				# ★★2026-10-01 改: 原来这里是 `[img=%d]`, 注释写的理由是"图标本身有色"。
				#   那句话从今天起是假的 —— 全套属性图标改成了【纯白模板】(见 stat_icon_color_of),
				#   不带 color= 就是一行文字里嵌一枚白方块。短式 `[img=W]` 没有 color 参数,
				#   必须换成长式 `[img width=W color=#rrggbb]`。
				var isrc := _img_src(tag)
				if isrc != "":
					out += "[img width=%d color=#%s]%s[/img]" % [icon_px, stat_icon_color_of(isrc).to_html(false), isrc]
			# 其它未知标签: 丢弃
		else:
			var lt := s.find("<", i)
			if lt < 0:
				lt = n
			out += _decode_entities(s.substr(i, lt - i))
			i = lt
	if depth > 0:
		out += "[/color]"   # 兜底: 未闭合 span
	return out

## 从 <span ...> 起始标签抽颜色: class="val-x" → VAL_HEX; style="color:#hex" → 原色。
static func _span_color(tag: String) -> String:
	var cq := tag.find("class=\"")
	if cq >= 0:
		var e := tag.find("\"", cq + 7)
		if e > cq:
			return VAL_HEX.get(tag.substr(cq + 7, e - cq - 7), "#ffffff")
	var sp := tag.find("color:")
	if sp >= 0:
		var h := ""
		var k := sp + 6
		while k < tag.length() and tag[k] == " ":
			k += 1
		while k < tag.length() and "#0123456789abcdefABCDEF".contains(tag[k]):
			h += tag[k]; k += 1
		if h != "":
			return h
	return "#ffffff"

## 属性图标的内联 HTML 标签(纯白模板; html_to_bbcode 转换时按 stat_icon_color_of 上色)。
## 别的脚本要往文案里插属性图标就调它, 别自己拼 sprites/stats 路径(verify_stat_icon_color ⑥ 守「拼了路径就得自己染」)。
static func stat_img_html(key: String) -> String:
	return "<img src=\"res://assets/sprites/stats/%s-icon.png\"/>" % key


## 从 <img src="..."/> 抽 src 路径。
static func _img_src(tag: String) -> String:
	var q := tag.find("src=\"")
	if q < 0:
		return ""
	var e := tag.find("\"", q + 5)
	if e < 0:
		return ""
	return tag.substr(q + 5, e - q - 5)

## 解码 HTML 实体 → 真字符。RichTextLabel 不解实体, 数据里写的 &lt;120码 不解会原样显示成 "&lt;120码"。
## &amp; 最后解, 免得把 &amp;lt; 二次解码成 <。
static func _decode_entities(t: String) -> String:
	if not t.contains("&"):
		return t
	return t.replace("&lt;", "<").replace("&gt;", ">").replace("&#39;", "'").replace("&quot;", "\"").replace("&amp;", "&")


## 便捷: 模板 → BBCode (RichTextLabel 直用).
## font_px = 该描述所在 RichTextLabel 的字号 → 内联属性图标按字号缩放, 每个场合都与文字同高(用户2026-07-24 选C)。
## 传 0 = 用默认 ICON_PX。图标高 ≈ 字号×1.15(实测比字号略大一点点最贴, 见 20260724 方案书)。
static func render_bbcode(template: String, f: Dictionary, s: Dictionary, font_px: int = 0) -> String:
	var ipx := ICON_PX if font_px <= 0 else maxi(12, roundi(float(font_px) * 1.15))
	return html_to_bbcode(render_html(template, f, s), ipx)


## 同 render_bbcode, 但推导式照原样显示 —— 图鉴 / 选龟页用(资料页没有具体单位, 结论只是示例数;
##   用户 10-14「图鉴里全部放显示公式的」「(选龟页)改」)。战斗信息面板仍走 render_bbcode 给结论。
## ★开关只在这一次渲染里打开、渲染完关回: show_formula 是全局静态, 漏关会漏到战斗面板。
static func render_bbcode_formula(template: String, f: Dictionary, s: Dictionary, font_px: int = 0) -> String:
	show_formula = true
	var t := render_bbcode(template, f, s, font_px)
	show_formula = false
	return t


## 便捷: 模板 → 纯文本 (无色, 仅展开数字; Label 用). 去掉所有 <…> 标签.
## 【装备文案的唯一取值口】—— 简述 / 全文。
##
## ★由来(2026-08-19): 95 件装备原来只有 `effectDesc1` 一个字段, 它同时干着
##   "一句话简述"和"完整机制说明"两件事 —— 实测中位 129 字、最长 329 字,
##   而同类游戏(实抓 489 条 / 14 款)是 12~85 字。挤在背包格子、战斗信息面板里根本读不完。
##   现在每件装备补了 `effectBrief`(一句话, 中位 36 字), 原文留作全文。
## ★为什么做成函数而不是让七个消费点各自 `get("effectBrief")`:
##   memory `fb-hand-rolled-copies-drift`「手抄的副本必然落后 —— 抄一次永远落后一次」。
##   没有简述的装备(理论上不该有, 门禁守着)自动退回全文, 不会显示空白。
static func equip_brief(edef: Dictionary) -> String:
	return strip_markup(equip_brief_src(edef))


## ★★纯文本 vs 源文本(2026-10-14 全量门禁 verify_equip_text_bb 抓到):
##   法器文案 10-13 起在正文里带灰字 `<span style="color:#8a93a0">…</span>`(照 LoL / 云顶「规则补充写最后一行灰字」)。
##   而 equip_full / equip_brief 的契约是【纯文本】—— 图鉴分星拆句(tier_breakdown_lines)直接把句子包进 [color],
##   不转 HTML ⇒ 带分档数字的灰字句会把 `<span style=…>` 原样印给玩家。
##   ⇒ 纯文本两口剥掉标记; 要上色的(BBCode 两口 / 图鉴正文)走 *_src, 灰字照样是灰字。
static func equip_brief_src(edef: Dictionary) -> String:
	## ★这两个是**共享入口** —— {C:...} 在这里展开, 所有消费方(图鉴/商店/战斗)一次全好,
	##   不用每个调用点各记一次。(2026-08-20: 我先只补了商店和战斗, 图鉴走的是这里, 差点漏。)
	var b := render_consts(str(edef.get("effectBrief", "")).strip_edges())
	return b if b != "" else equip_full_src(edef)


static var _markup_re: RegEx = null


## 剥掉 HTML 标记(只剥 `<…>`, 字一个不动)。
static func strip_markup(t: String) -> String:
	if not t.contains("<"):
		return t
	if _markup_re == null:
		_markup_re = RegEx.create_from_string("<[^<>]+>")
	return _markup_re.sub(t, "", true)


## 完整机制说明(图鉴详情 / 点开看全部 用)。
##
## ★★096 小木斧是全库唯一【九种形态】的装备, 它的说明按档位增长 —— 2026-09-01 补。
##   由来: 我一次把四条被动 + 四个最终造物全塞进 effectDesc1, 排版门禁当场红:
##   商店的说明框只有 246 px, 而这段要 520 px ⇒ **又一次静默截断**(而且
##   已经有 3 件在超, 门禁的额度就是 3 —— 我不去放宽它)。
##   ⇒ 改成"只讲你现在这把斧头已经解锁的": `effectDesc2` 一行一档, 按已解锁条数取前 N 行。
##   ★**按行切, 不解析文字** —— 认关键词那种写法一改文案就散。
##   ★四个最终造物留在 `effectDesc3`(图鉴那一段), 那里的框放得下。
static func equip_full(edef: Dictionary) -> String:
	return strip_markup(equip_full_src(edef))


static func equip_full_src(edef: Dictionary) -> String:
	var base := render_consts(str(edef.get("effectDesc1", "")))
	if str(edef.get("id", "")) != "p2eq_096":
		return base
	return _axe_full_src(edef, base)


## ★★096 小木斧的完整说明: 正文 → 每次进化的属性(effectDesc2 第 0 行) → 灰字规则。
##   11-28 起各形态 / 最终造物的效果不再列(用户: 图鉴斧头页已有), 取代 10-22「四个形态 + 四个造物全部列出」。
##   灰字那一截写在 effectDesc1 里(第一个灰字 span 起到结尾), 这里把它挪到最后。
## ★图鉴不再另拼 effectDesc3(detail_views 对 096 跳过), 否则造物出现两遍。
const AXE_GREY_OPEN := "<span style=\"color:#8a93a0\">"
const AXE_DIM := "#7d8ea0"   # 与图鉴星级「非当前档」同一个暗色(CodexDetail.TIER_DIM)


static func _axe_full_src(edef: Dictionary, base: String) -> String:
	var cut := base.find(AXE_GREY_OPEN)
	var parts: PackedStringArray = [base if cut < 0 else base.substr(0, cut).strip_edges()]
	## 形态: 只留第 0 行「每次进化额外获得…」总述。各形态 / 最终造物的效果不在装备文案里列(图鉴斧头召唤物页每种一页;
	##   用户 11-28 装备逐件审 #24「这边就不要写获得以下效果…图鉴里面已经有提示了」)。
	##   effectDesc2 第 1 行起 / effectDesc3 仍是局内斧头面板「当前形态」那格的来源(axe_panel_lines), 数据不删。
	var stage_lines := render_consts(str(edef.get("effectDesc2", ""))).split("\n", false)
	if stage_lines.size() > 0:
		parts.append(str(stage_lines[0]))
	if cut >= 0:
		parts.append(base.substr(cut))
	return "\n".join(parts)


## 局内点斧头那张面板的三格文字(2026-10-22 用户「可以」)。
##   active = 回复 + 护盾那一句 + 钻石斧那一行(蓄力猛砸是主动触发的)
##   passive = 窃取护盾那一句
##   ★11-28 装备逐件审 #24: 装备文案不再写斧头的主动 / 被动(召唤物细节只放召唤物自己的面板, 同 077) ⇒
##     这两句改取图鉴斧头召唤物页同一份(summon_codex_equip 里同样的 Lang.t 原文), 不再从装备全文按「主动：」「被动：」拆。
##   form = 已解锁的石斧 / 铁斧 / 金斧那几行 + 选中的最终造物那一行(没有就是空串)
## ★pv / fin 由调用方给(斧头身上钉的那一份), 这里不读存档 —— 对手的斧头要显示对手自己的形态。
static func axe_panel_lines(edef: Dictionary, pv: int, fin: String) -> Dictionary:
	var active := render_consts(Lang.t("回复自身 {C:AxeEvolution.ACTIVE_HEAL_PCT%}% 最大生命值，并获得自身 {C:AxeEvolution.ACTIVE_SHIELD_PCT%}% 最大生命值的护盾。"))
	var passive := render_consts(Lang.t("每次攻击窃取目标 {C:AxeEvolution.SHIELD_STEAL_PCT%}% 的护盾，转为自身的护盾。"))
	var stages := render_consts(str(edef.get("effectDesc2", ""))).split("\n", false)
	var form: PackedStringArray = []
	var last := mini(pv, stages.size() - 1)
	for i in range(1, last + 1):
		if i == stages.size() - 1:
			active += "\n" + str(stages[i])     # 钻石斧: 蓄力猛砸跟着主动走
		else:
			form.append(str(stages[i]))
	if fin != "":
		var AE = load("res://scripts/gamedata/axe_evolution.gd")
		for f in AE.FINALS:
			if str((f as Dictionary)["key"]) != fin:
				continue
			var fnm := str((f as Dictionary)["name"])
			for ln2 in render_consts(str(edef.get("effectDesc3", ""))).split("\n", false):
				if not str(ln2).begins_with("【%s】" % fnm):
					continue
				## 造物替换了蓄力猛砸(炽天使 / 全息斧 / 余烬)⇒「【蓄力猛砸】替换为…」那一截跟着主动走,
				##   否则主动那格写着蓄力猛砸、而它其实已经不放了(2026-10-22 实拍余烬那张自查出来的)。
				var cut2 := str(ln2).find("【蓄力猛砸】替换为")
				if cut2 > 0:
					form.append(str(ln2).substr(0, cut2).strip_edges())
					active += "\n【%s】：%s" % [fnm, str(ln2).substr(cut2)]
				else:
					form.append(str(ln2))
	return {"active": active, "passive": passive, "form": "\n".join(form)}


## 装备文案的【BBCode 版】—— 与龟技能走同一条上色 / 内联图标管线 (2026-10-01·两层渲染 P2)。
##
## ★由来: 用户 2026-09-30「要统一吧, 按新的学习的语术来, 包括装备和技能」。
##   在这之前**只有龟技能**走 render_bbcode(颜色 + 词前内联属性图标), 装备侧只展开 {C:} 占位符
##   ⇒ 同一个「魔法伤害」, 龟技能里是青蓝带图标、装备里是一片白字。
##
## ★只加颜色与图标, **一个字都不改** —— 文字由 equip_brief/equip_full 给,
##   `text_prose_guard` 守着"文案的文字部分逐字未动"。
##
## ★为什么敢直接上 BBCode 而不怕 `[` `]` 被当标记吃掉: 2026-10-01 全量扫过两份 json ——
##   装备 0 条、龟技能 0 条含方括号(方案书 §5.9 担心的那件事**不成立**, 分母是全库 369 段)。
##   将来真有人写了方括号, `verify_equip_text_bb` 里那条断言会红。
static func equip_brief_bb(edef: Dictionary, font_px: int = 0) -> String:
	return plain_to_bb(equip_brief_src(edef), font_px)


static func equip_full_bb(edef: Dictionary, font_px: int = 0) -> String:
	return plain_to_bb(equip_full_src(edef), font_px)


## ── 装备公式括号(图鉴与对局共用·2026-10-15) ──────────────────────────
## 用户 10-15: 装备照云顶约里克说明框; 「图鉴里不写 X，只写公式「70 + 80% ⚔」。，但是记得随星级」
##   「对局内就是按结果的写法」「伤害怎么上色，按lol的来」。
## 认的形状:「（A+B% 攻击力 …）物理伤害」, 括号里每一项都得是「数」或「数% 属性」, 认不出的括号原样留着。
## 数字两边允许带图鉴的星级高亮记号(私用区 E000/E001)。
const EQ_SELF_STAT := {"攻击力": ["atk", "ATK"], "护甲": ["def", "DEF"], "魔抗": ["mr", "MR"], "最大生命值": ["hp", "HP"]}
const EQ_DMG_CLASS := {"物理伤害": "val-normal", "魔法伤害": "val-magic", "真实伤害": "val-true"}
## 当前星级那一档(与图鉴 CodexDetail.TIER_PAT 同一个形状)
const TIER_PAT := "(?<![\\d./])(\\d+(?:\\.\\d+)?)/(\\d+(?:\\.\\d+)?)/(\\d+(?:\\.\\d+)?)(?![\\d/]|\\.\\d)"
static var _eq_fml_re: RegEx = null
static var _eq_term_re: RegEx = null
static var _tier_pick_re: RegEx = null


static func equip_formula_re() -> RegEx:
	if _eq_fml_re == null:
		_eq_fml_re = RegEx.create_from_string("[（(]([^（）()]*%[^（）()]*)[）)]\\s*(物理伤害|魔法伤害|真实伤害)?")
	return _eq_fml_re


## 括号里面 → [[数字原文, 属性词或""], …]; 不是公式(或一项系数都没有)⇒ 空数组。
static func equip_formula_terms(inner: String) -> Array:
	if _eq_term_re == null:
		var num := "%s?\\d+(?:\\.\\d+)?%s?" % [char(0xE000), char(0xE001)]
		_eq_term_re = RegEx.create_from_string("^(%s)(?:(%%)\\s*(攻击力|护甲|魔抗|最大生命值|目标最大生命值|该敌人最大生命值))?$" % num)
	var terms: Array = []
	var has_ratio := false
	for raw in inner.split("+"):
		var tm := _eq_term_re.search(raw.strip_edges())
		if tm == null:
			return []
		terms.append([tm.get_string(1), tm.get_string(3)])
		if tm.get_string(3) != "":
			has_ratio = true
	return terms if has_ratio else []


## 公式项 → 「100 + 130% [图标]」(自身属性只留图标, 别人的属性照写字)。
static func equip_formula_text(terms: Array) -> String:
	var ps: PackedStringArray = []
	for t in terms:
		var stat := str(t[1])
		if stat == "":
			ps.append(str(t[0]))
		elif EQ_SELF_STAT.has(stat):
			ps.append("%s%% <img src=\"res://assets/sprites/stats/%s-icon.png\"/>" % [str(t[0]), str(EQ_SELF_STAT[stat][0])])
		else:
			ps.append("%s%% %s" % [str(t[0]), stat])
	return " + ".join(ps)


## 公式接伤害名词的连接: 最后一项是别人的属性(目标最大生命值) ⇒「的」(「66 + 3% 目标最大生命值的魔法伤害」, LoL 同写法), 否则空格。
##   11-29 逐件审 135: 只有「固定数 + 目标属性」的公式走这条旧换算, 原来一律空格 ⇒「…目标最大生命值 真实伤害」读着断。
static func equip_formula_join(terms: Array) -> String:
	if terms.is_empty():
		return " "
	var st := str(terms[terms.size() - 1][1])
	return "的" if st != "" and not EQ_SELF_STAT.has(st) else " "


## 三档「a/b/c」只留第 star 档(star 越界 ⇒ 原样)。
static func pick_star(t: String, star: int) -> String:
	if star < 1 or star > 3:
		return t
	if _tier_pick_re == null:
		_tier_pick_re = RegEx.create_from_string(TIER_PAT)
	var out := ""
	var pos := 0
	for m in _tier_pick_re.search_all(t):
		out += t.substr(pos, m.get_start() - pos) + m.get_string(star)
		pos = m.get_end()
	return out + t.substr(pos)


## 对局信息面板的装备正文(按结果写): 只留当前星级, 公式括号换成算出来的结果并整段上伤害色;
##   公式本身进拆解行「物理伤害: 152 = 100 + 130% [图标]」(与龟技能卡底部那几行同一个样子)。
##   vars 用 build_vars(穿戴者): ATK / DEF / MR / HP。目标的属性算不出 ⇒ 整个括号照旧写公式、不进拆解行。
## 返回 {"body": BBCode 正文, "rows": [[行 BBCode, ""], …]}。
static func equip_live_bb(edef: Dictionary, star: int, vars: Dictionary, font_px: int = 0) -> Dictionary:
	var src := pick_star(equip_full_src(edef), star)
	if EQ_SUMMON_SUBJECT.has(str(edef.get("id", ""))):
		## 效果的主语是召唤物(096【斧头】的回复 / 护盾 / 各进化形态的攻击): 携带者的属性算不了 ⇒ 只整理成公式(同图鉴), 结果看召唤物自己的面板
		return {"body": plain_to_bb(formula_shape_more(src), font_px), "rows": []}
	return live_formula_bb(src, vars, font_px, true)


## 效果主语是召唤物的装备(11-28 逐件审 #24 小木斧: 装备卡按携带者 8020 生命 / 58 攻击把斧头的护盾、石斧 / 铁斧的伤害全算错了)
const EQ_SUMMON_SUBJECT := ["p2eq_096"]


## 一段已展开占位符的纯文本: 「（A+B% 攻击力）物理伤害」换成用 vars 算出的结果, 公式进拆解行。
## ★装备卡(equip_live_bb)与局内斧头的技能格(info_panel._axe_entries, 2026-10-22)共用这一份换算 ——
##   斧头那几格原来直接写「50% 攻击力的物理伤害」, 没按「对局内就是按结果的写法」(用户 10-15)。
## carrier_ctx = vars 是携带者(装备卡): 「自身 N%…」指召唤物自己(096 斧头), 携带者的属性算不了它 ⇒ 照留公式。
##   召唤物面板(斧头 _axe_entries)传的是召唤物自己的 vars ⇒ 照算。
static func live_formula_bb(t: String, vars: Dictionary, font_px: int = 0, carrier_ctx: bool = false) -> Dictionary:
	var ipx := ICON_PX if font_px <= 0 else maxi(12, roundi(float(font_px) * 1.15))
	var rows: Array = []
	var en_rows: Array = []   # 龟能换算的拆解行排在伤害行后面(与正文先伤害后灼烧的顺序一致, 11-28 119)
	t = _live_energy_mult(t, vars, en_rows, ipx)   # 11-28 118 羊皮咒卷「消耗龟能 X 倍」 / 119 烈焰法典「龟能的 X% 层灼烧」
	t = _live_atk_range(t, vars, rows, ipx)    # 11-28 049 手弩「A~B% 攻击力的物理伤害」
	t = _live_cap(t, vars, rows, ipx)          # 11-29 068「上限为（E）」/ 087「吸收（E）的伤害」「相当于 E 的水」
	t = _live_formula_more(t, vars, rows, ipx, false, carrier_ctx)   # 11-28: 先换掉原换算不认的几种句式(见函数头), 剩下的照原来那条走
	var out := ""
	var last := 0
	for m in equip_formula_re().search_all(t):
		var terms := equip_formula_terms(m.get_string(1))
		var dmg := m.get_string(2)
		if terms.is_empty() or dmg == "":
			continue
		var x := 0.0
		var ok := true
		for term in terms:
			var stat := str(term[1])
			if stat == "":
				x += float(str(term[0]))
			elif EQ_SELF_STAT.has(stat):
				x += float(str(term[0])) / 100.0 * float(vars.get(str(EQ_SELF_STAT[stat][1]), 0))
			else:
				ok = false
		var before := t.substr(last, m.get_start() - last)
		var sp := " " if before != "" and not " \n".contains(before.right(1)) else ""
		var cls := str(EQ_DMG_CLASS[dmg])
		var fml := equip_formula_text(terms)
		if ok:
			var xs := str(roundi(x))
			out += before + sp + "<span class=\"%s\">%s %s</span>" % [cls, xs, dmg]
			rows.append([html_to_bbcode("%s: <span class=\"%s\">%s</span> = %s" % [dmg, cls, xs, fml], ipx), ""])
		else:
			out += before + sp + "<span class=\"%s\">%s%s%s</span>" % [cls, fml, equip_formula_join(terms), dmg]
		last = m.get_end()
	out += t.substr(last)
	return {"body": plain_to_bb(out, font_px), "rows": rows + en_rows}


## ★11-28 对局装备小卡「上面写结果、下一行写公式」扩到原换算不认的句式(用户「对局内部不是上面写多少层，然后下面写公式…吗」;
##   探针 tests/probes/_probe_eq_live 量过: 156 件里 75 件对局小卡还留着公式, 真要算的 40 件)。
##   认三种上下文, 公式 E = 若干项相加, 项 = 数 / 数% 属性 / 数×暴击率(属性 = 攻击力 / 最大生命值 / 护甲 / 魔抗 / 护甲与魔抗之和, 全是携带者自己的):
##   ① 「（E）名词」名词 = 层灼烧 / 层流血 / 层中毒 / 生命值 / 护盾(伤害名词仍走原换算; E 里有暴击率 / 之和时这里接手)
##   ② 「[相当于] E 的名词」名词 = X伤害 / 伤害 / X层数 / 护盾 / 生命值
##   ③ 「回复[携带者] N% 最大生命值」(后面不接「的」)
##   E 里至少一项带属性才算(纯数字不用算); 有「目标 / 敌人 / 其」的属性(别人的)整段不动。
##   rows 追加「名词: 结果 = 公式」, 正文换成结果。
const _LIVE_STAT := {"攻击力": ["ATK", "atk"], "最大生命值": ["HP", "hp"], "护甲与魔抗之和": ["DEFMR", ""], "护甲": ["DEF", "def"], "魔抗": ["MR", "mr"]}
const _LIVE_DMG := ["物理伤害", "魔法伤害", "真实伤害"]
static var _live_more_re: RegEx = null
static var _live_term_re: RegEx = null
static var _en_mult_re: RegEx = null
static var _en_pct_re: RegEx = null
static var _en_sec_re: RegEx = null


## 「上限为（E）」(068 氧气瓶) / 「吸收（E）的伤害」「相当于 E 的水」(087 潜水钟): 括号后面没有原换算认的名词 ⇒ 对局小卡还写着「30% 最大生命值」。
##   → 「上限为 360」/「吸收 720 伤害」/「120 水」+ 拆解行「上限: 360 = 30% [图标]」(11-29 verify_eq_live_formula ⑩ 全量扫出)。E 必须全是携带者自己的属性。
static var _cap_re: RegEx = null
static func _live_cap(t: String, vars: Dictionary, rows: Array, ipx: int) -> String:
	if _cap_re == null:
		var num := "%s?\\d+(?:\\.\\d+)?%s?" % [char(0xE000), char(0xE001)]
		var e := "%s\\s*%%\\s*最大生命值" % num
		_cap_re = RegEx.create_from_string("(?<v>上限为|吸收)\\s*[（(]\\s*(?<e>%s)\\s*[）)](?<dn>的伤害)?|相当于\\s*(?<w>%s)\\s*的水|不低于(?:携带者)?\\s*(?<g>%s)" % [e, e, e])
	var out := ""
	var last := 0
	for m in _cap_re.search_all(t):
		var water: bool = m.get_string("w") != ""
		var gate: bool = m.get_string("g") != ""   # 126 远程书页「受到不低于携带者 6% 最大生命值的单次…伤害」
		var calc := _live_eval(m.get_string("w") if water else (m.get_string("g") if gate else m.get_string("e")), vars)
		if calc.is_empty() or str(calc[2]) != "":
			continue
		var v: String = "水" if water else ("门槛" if gate else m.get_string("v"))
		var n := str(roundi(float(calc[0])))
		var shown: String = ("%s 水" % n) if water else (("不低于 %s" % n) if gate else ("%s %s%s" % [v, n, " 伤害" if m.get_string("dn") != "" else ""]))
		out += t.substr(last, m.get_start() - last) + shown
		rows.append([html_to_bbcode("%s: %s = %s" % ["上限" if v == "上限为" else v, n, str(calc[1])], ipx), ""])
		last = m.get_end()
	return out + t.substr(last)

## 「A~B% 攻击力的X伤害」(049 手弩, 按目标已损生命在区间里取) → 「a~b X伤害」+ 公式行「X伤害: a~b = A~B% [攻击力图标]」。
##   原来只有后半「B% 攻击力」被通用换算认走 ⇒ 卡上写成「80~ 72 物理伤害」(11-28 逐件审查出)。
static var _atk_range_re: RegEx = null
static func _live_atk_range(t: String, vars: Dictionary, rows: Array, ipx: int) -> String:
	if not vars.has("ATK"):
		return t
	if _atk_range_re == null:
		var num := "%s?(\\d+(?:\\.\\d+)?)%s?" % [char(0xE000), char(0xE001)]
		_atk_range_re = RegEx.create_from_string(num + "\\s*[~～]\\s*" + num + "\\s*%\\s*攻击力的?\\s*(物理伤害|魔法伤害|真实伤害)")
	var atk: float = float(vars["ATK"])
	var out := ""
	var last := 0
	for m in _atk_range_re.search_all(t):
		var a: float = float(m.get_string(1))
		var c: float = float(m.get_string(2))
		var noun: String = m.get_string(3)
		var lo: int = roundi(a / 100.0 * atk)
		var hi: int = roundi(c / 100.0 * atk)
		var before: String = t.substr(last, m.get_start() - last)
		var sp := " " if before != "" and not " \n（(".contains(before.right(1)) else ""
		out += before + sp + "<span class=\"%s\">%d~%d %s</span>" % [str(EQ_DMG_CLASS[noun]), lo, hi, noun]
		rows.append([html_to_bbcode("%s: %d~%d = %s~%s%% <img src=\"res://assets/sprites/stats/atk-icon.png\"/>" % [noun, lo, hi, _num_s(a), _num_s(c)], ipx), ""])
		last = m.get_end()
	return out + t.substr(last)


static func _num_s(x: float) -> String:
	return str(int(x)) if absf(x - roundf(x)) < 0.001 else str(x)


## 「相当于这次消耗龟能 X 倍的护盾」(118 羊皮咒卷) → 「N 护盾」+ 拆解行「护盾: X×龟能消耗(C) = N」。
##   C = vars.EN_COST: 携带者当前这一招的龟能花费(info_panel 开装备小卡时按面板龟能条同一个数填); 没填(无主动技) ⇒ 照留公式。
##   用户 11-28「龟能消耗有的时候会变化…要补上的」: 换招 / 禁咒全书减消耗都跟着面板龟能条的上限走。
static func _live_energy_mult(t: String, vars: Dictionary, rows: Array, ipx: int) -> String:
	if not vars.has("EN_COST") or float(vars["EN_COST"]) <= 0.0:
		return t
	if _en_mult_re == null:
		_en_mult_re = RegEx.create_from_string("相当于这次消耗的?龟能\\s*(?<x>%s?\\d+(?:\\.\\d+)?%s?)\\s*倍的(?<n>护盾)" % [char(0xE000), char(0xE001)])
	var cost: float = float(vars["EN_COST"])
	var out := ""
	var last := 0
	for m in _en_mult_re.search_all(t):
		var xs: String = m.get_string("x").replace(char(0xE000), "").replace(char(0xE001), "")
		var val: int = roundi(float(xs) * cost)
		var before: String = t.substr(last, m.get_start() - last)
		var sp := " " if before != "" and not " \n（(".contains(before.right(1)) else ""   # 「获得 128 护盾」数字两边留空格(同全项目)
		out += before + sp + "%d %s" % [val, m.get_string("n")]
		rows.append([html_to_bbcode("%s: %s×龟能消耗(%d) = %d" % [m.get_string("n"), xs, roundi(cost), val], ipx), ""])
		last = m.get_end()
	t = out + t.substr(last)
	## 「并施加灼烧，层数等于这次技能消耗龟能的 X%」(119 烈焰法典) → 「并施加 N 层灼烧」+ 拆解行「灼烧层数: X%×龟能消耗(C) = N」
	##   N 向下取整, 与 EqMagicBatch 结算同口径(floor)。用户 11-28「这里应该也用公式吧」。
	if _en_pct_re == null:
		_en_pct_re = RegEx.create_from_string("并施加(?<n>灼烧|流血|中毒)，层数等于这次技能消耗的?龟能的\\s*(?<x>%s?\\d+(?:\\.\\d+)?%s?)\\s*%%" % [char(0xE000), char(0xE001)])
	out = ""
	last = 0
	for m in _en_pct_re.search_all(t):
		var ps: String = m.get_string("x").replace(char(0xE000), "").replace(char(0xE001), "")
		var n: int = int(floor(cost * float(ps) / 100.0 + 0.0001))
		out += t.substr(last, m.get_start() - last) + "并施加 %d 层%s" % [n, m.get_string("n")]
		rows.append([html_to_bbcode("%s层数: %s%%×龟能消耗(%d) = %d" % [m.get_string("n"), ps, roundi(cost), n], ipx), ""])
		last = m.get_end()
	t = out + t.substr(last)
	## 「持续（X × 龟能消耗）秒」/「存在（…）秒」(120 霜语魔典等五件) → 「持续 N 秒」+ 拆解行「持续时间: 龟能消耗(C)×X = N 秒」(11-28 同 119;
	##   11-29 用户「这消耗的龟能不用公式吗？」原句「持续时间等于这次技能消耗的龟能 × X 秒」改成公式写法)
	if _en_sec_re == null:
		_en_sec_re = RegEx.create_from_string("(?<v>持续|存在)（\\s*(?<x>%s?\\d+(?:\\.\\d+)?%s?)\\s*×\\s*龟能消耗\\s*）秒" % [char(0xE000), char(0xE001)])
	out = ""
	last = 0
	for m in _en_sec_re.search_all(t):
		var xs2: String = m.get_string("x").replace(char(0xE000), "").replace(char(0xE001), "")
		var sec: float = snappedf(cost * float(xs2), 0.1)
		var vb: String = m.get_string("v")
		out += t.substr(last, m.get_start() - last) + "%s %s 秒" % [vb, _num_s(sec)]
		rows.append([html_to_bbcode("%s时间: 龟能消耗(%d)×%s = %s 秒" % [vb, roundi(cost), xs2, _num_s(sec)], ipx), ""])
		last = m.get_end()
	return out + t.substr(last)


## formula_only = 图鉴用: 不算结果, 只把公式整理成「数 + 数% [图标]」(图鉴规矩 10-15), 不出拆解行。
## 两条共用正则的初始化(11-29 拆出: _live_cap 比 _live_formula_more 先跑, 新开一局第一张卡 _live_eval 拿到 null 报错)
static func _live_re_init() -> void:
	if _live_more_re != null and _live_term_re != null:
		return
	var num := "%s?\\d+(?:\\.\\d+)?%s?" % [char(0xE000), char(0xE001)]
	var stat := "(?:攻击力|最大生命值|护甲与魔抗之和|护甲|魔抗)"
	## 别人的属性项(目标 / 该敌人最大生命值)也认进公式, 但不算: 能算的先算掉, 它照写在结果后面(「66 + 3% 目标最大生命值」, LoL 同写法)
	var term := "%s(?:\\s*%%\\s*%s|\\s*×\\s*暴击率|\\s*%%\\s*(?:目标|该敌人)最大生命值)?" % [num, stat]
	var e := "(?:携带者\\s*)?%s(?:\\s*\\+\\s*%s)*" % [term, term]
	_live_more_re = RegEx.create_from_string(
		"[（(]\\s*(?<p>%s)\\s*[）)]\\s*(?<pn>物理伤害|魔法伤害|真实伤害|层灼烧|层流血|层中毒|生命值|护盾|【[^】]{1,6}护盾】)" % e
		+ "|(?<eq>相当于\\s*)?(?<d>%s)\\s*的?\\s*(?<dn>物理伤害|魔法伤害|真实伤害|伤害|流血层数|灼烧层数|中毒层数|魔法护盾|物理护盾|护盾|生命值|攻击力)" % e   # 「的」可省: 051「150% 攻击力物理伤害」
		+ "|回复\\s*(?<h>(?:携带者\\s*|自身\\s*)?%s\\s*%%\\s*最大生命值)(?![的\\d])" % num)
	_live_term_re = RegEx.create_from_string("^(%s)(?:\\s*(%%)\\s*(%s)|\\s*(×)\\s*暴击率|\\s*%%\\s*((?:目标|该敌人)最大生命值))?$" % [num, stat])


static func _live_formula_more(t: String, vars: Dictionary, rows: Array, ipx: int, formula_only: bool = false, carrier_ctx: bool = false) -> String:
	_live_re_init()
	var out := ""
	var last := 0
	for m in _live_more_re.search_all(t):
		var kind := "p" if m.get_string("p") != "" else ("d" if m.get_string("d") != "" else "h")
		var expr := m.get_string(kind)
		var noun := m.get_string("pn") if kind == "p" else (m.get_string("dn") if kind == "d" else "生命值")
		## 「相当于 …的攻击力」(047 战锤, 11-28): 只认带「相当于」的, 别的「X% 最大生命值攻击力」类句式不碰
		if kind == "d" and noun == "攻击力" and m.get_string("eq") == "":
			continue
		## 原换算认得的那种(括号 + 伤害名词, 项里没有暴击率 / 之和)留给它, 这里不碰 ⇒ 拆解行格式与原来逐字一样
		if kind == "p" and _LIVE_DMG.has(noun) and not expr.contains("暴击率") and not expr.contains("之和") and not expr.contains("最大生命值"):
			continue
		## 「自身 N% 最大生命值」= 召唤物自己的属性(全装备只有 096 小木斧「【斧头】…回复自身 5%」), 不是携带者的 ⇒ 装备卡上不按携带者算, 照留公式
		##   (11-28 逐件审 #24: 原来把斧头的护盾按携带者 8020 生命算成 401; 斧头的真数在点斧头的召唤物面板里, 那边 vars 就是斧头 ⇒ 照算)
		var lead: String = t.substr(0, m.get_start()).strip_edges()
		var selfy: bool = expr.begins_with("自身") or lead.ends_with("自身")
		## 图鉴(formula_only)只认原来那几种: 新加的「回复自身 N%」不动图鉴(图鉴照原样写「回复自身 5% 最大生命值」)
		if (carrier_ctx and selfy) or (formula_only and expr.begins_with("自身")):
			continue
		## 「目标 / 敌人 5% 最大生命值的…」是别人的属性(096 铁斧「额外造成目标 5% 最大生命值的真实伤害」原来按携带者生命算成 401)。
		##   「其」不算在内: 082「回复其最大生命值的 5%…附带其 100% 魔抗」的「其」是携带者自己
		if not formula_only and (lead.ends_with("目标") or lead.ends_with("敌人")):
			continue
		var calc := _live_eval(expr.trim_prefix("携带者").trim_prefix("自身").strip_edges(), vars, formula_only)
		if calc.is_empty():
			continue
		var before := t.substr(last, m.get_start() - last)
		var n := str(roundi(float(calc[0]))) + ((" + " + str(calc[2])) if str(calc[2]) != "" else "")   # 别人的属性项照写在后面
		if formula_only:
			n = str(calc[1])
		var shown := ""
		var label := noun
		if noun.begins_with("层"):            # 「（E）层灼烧」→「26 层灼烧」
			shown = "%s %s" % [n, noun]
			label = noun.substr(1) + "层数"
		elif noun.ends_with("层数"):          # 「相当于 E 的流血层数」→「4 层流血」
			shown = "%s 层%s" % [n, noun.trim_suffix("层数")]
		elif _LIVE_DMG.has(noun):
			## 伤害整段上伤害色: 段内的当前档高亮记号让位(同 CodexDetail.equip_formula_shape)
			## 结果后面还挂着别人的属性项(「120 + 10% 目标最大生命值」)⇒ 中间用「的」接名词(11-28 逐件审 055: 原来「…最大生命值 物理伤害」读着断)
			var jn := "的" if str(calc[2]) != "" else " "
			shown = "<span class=\"%s\">%s%s%s</span>" % [str(EQ_DMG_CLASS[noun]), n.replace(char(0xE000), "").replace(char(0xE001), ""), jn, noun]
		else:
			shown = "%s %s" % [n, noun]
		var sp := " " if kind != "h" and before != "" and not " \n（(".contains(before.right(1)) else ""   # 「每秒回复…」: 「回复」原本紧贴前文
		out += before + sp + (("回复 " + shown) if kind == "h" else shown)
		if not formula_only:
			rows.append([html_to_bbcode("%s: %s = %s" % [label, n, str(calc[1])], ipx), ""])
		last = m.get_end()
	return out + t.substr(last)


## 公式 E → [结果, 公式字(自身属性只留图标), 别人的属性项原文(没有 = "")]; 有一项认不出 / 一项自身属性都没有 ⇒ []。
## keep_marks: 公式字里的数保留当前档高亮记号(图鉴用)。
static func _live_eval(expr: String, vars: Dictionary, keep_marks: bool = false) -> Array:
	_live_re_init()
	var x := 0.0
	var parts: PackedStringArray = []
	var other: PackedStringArray = []
	var has_stat := false
	for raw in expr.split("+"):
		var tm := _live_term_re.search(raw.strip_edges())
		if tm == null:
			return []
		var v := float(tm.get_string(1).replace(char(0xE000), "").replace(char(0xE001), ""))
		var vs := tm.get_string(1) if keep_marks else tm.get_string(1).replace(char(0xE000), "").replace(char(0xE001), "")
		if tm.get_string(5) != "":                  # 目标 / 该敌人最大生命值: 对局里还不知道打谁, 不算, 照写
			other.append("%s%% %s" % [vs, tm.get_string(5)])
			parts.append("%s%% %s" % [vs, tm.get_string(5)])
		elif tm.get_string(4) == "×":                 # 数×暴击率(暴击率按小数: 10% = 0.1)
			has_stat = true
			x += v * float(vars.get("CRIT", 0.0))
			parts.append("%s × <img src=\"res://assets/sprites/stats/crit-icon.png\"/>" % vs)
		elif tm.get_string(2) == "%":
			has_stat = true
			var st := tm.get_string(3)
			if st == "护甲与魔抗之和":
				x += v / 100.0 * (float(vars.get("DEF", 0)) + float(vars.get("MR", 0)))
				parts.append("%s%% (<img src=\"res://assets/sprites/stats/def-icon.png\"/> + <img src=\"res://assets/sprites/stats/mr-icon.png\"/>)" % vs)
			else:
				x += v / 100.0 * float(vars.get(str(_LIVE_STAT[st][0]), 0))
				parts.append("%s%% <img src=\"res://assets/sprites/stats/%s-icon.png\"/>" % [vs, str(_LIVE_STAT[st][1])])
		else:
			x += v
			parts.append(vs)
	if not has_stat:
		return []
	return [x, " + ".join(parts), " + ".join(other)]

## 图鉴正文用: 共用句式识别, 只整理公式不算结果(11-28; CodexDetail.equip_formula_shape 先调它)。
static func formula_shape_more(t: String) -> String:
	return _live_formula_more(t, {}, [], ICON_PX, true)


## 已展开占位符的纯文本 → 上色 + 内联图标的 BBCode。
## ★font_px 传了就按字号缩图标(与 render_bbcode 同一口径), 不传用 ICON_PX。
static func plain_to_bb(plain: String, font_px: int = 0) -> String:
	if plain == "":
		return ""
	var ipx := ICON_PX if font_px <= 0 else maxi(12, roundi(float(font_px) * 1.15))
	return html_to_bbcode(colorize_keywords(plain), ipx)




## 这件装备的【简述】值不值得单独显示一遍。
##
## ★由来(2026-08-31): 用户在图鉴里看到「同一件事写了两遍」—— 简述一行 + 全文一段,
##   而两者几乎是同一句话。渲染层本来就有防重(`_eb != _ef`), 但它只挡【一字不差】,
##   而这些是"差几个字"的, 全都漏过去了。
##
## ★判据用两个【有人话含义】的条件, 不用相似度分数(那个没有干净的分界线):
##     ① 简述**没更短** —— 长度 ≥ 全文的 75%
##     ② 简述**没说新东西** —— 它的内容被全文覆盖 ≥ 90%
##   两个都成立 ⇒ 它不是简述, 是重复。
##   实测(95 件装备的全量剖面): 命中 4 件 —— 黄铜齿轮(15字 vs 15字·完全一样)、
##   幽灵墨鱼、珊瑚刺、辣椒。其余 91 件的简述是真·简述
##   (如喇叭枪 32 字 vs 108 字), 照常显示两段。
## ★不改数据只改判据: 以后再加装备自动纳入, 不用有人记得去改文案。
static func brief_is_redundant(brief: String, full: String) -> bool:
	var b := _strip_for_cmp(brief)
	var f := _strip_for_cmp(full)
	if b == "" or f == "":
		return true
	if b == f:
		return true
	if float(b.length()) < float(f.length()) * 0.75:
		return false                      # 真的更短 ⇒ 是个有用的简述
	return _covered_frac(b, f) >= 0.90    # 没更短, 那就看它有没有说新东西


## 比较用的规范化: 去掉标记/占位符/空白, 只留可读内容。
static func _strip_for_cmp(t: String) -> String:
	var out := ""
	var skip := 0
	for ch in t:
		if ch == "<" or ch == "{" or ch == "[":
			skip += 1
		elif ch == ">" or ch == "}" or ch == "]":
			skip = maxi(0, skip - 1)
		elif skip == 0 and ch != " " and ch != "
" and ch != "	":
			out += ch
	return out


## b 里有多少内容能在 f 里按顺序找到(最长公共子序列 / b 的长度)。
## ★用子序列而不是子串: 全文常在简述中间插字("普攻" → "携带者的普攻"),
##   子串匹配会因为插了几个字就判成"完全不同"。
static func _covered_frac(b: String, f: String) -> float:
	if b.length() == 0:
		return 1.0
	var prev: PackedInt32Array = PackedInt32Array()
	prev.resize(f.length() + 1)
	var cur: PackedInt32Array = PackedInt32Array()
	cur.resize(f.length() + 1)
	for i in range(b.length()):
		cur[0] = 0
		for j in range(f.length()):
			if b[i] == f[j]:
				cur[j + 1] = prev[j] + 1
			else:
				cur[j + 1] = maxi(prev[j + 1], cur[j])
		var tmp := prev
		prev = cur
		cur = tmp
	return float(prev[f.length()]) / float(b.length())


static func render_plain(template: String, f: Dictionary, s: Dictionary) -> String:
	_ensure_re()
	var html := render_html(template, f, s)
	var strip := RegEx.create_from_string("<[^>]+>")
	return strip.sub(html, "", true)


## 装备文案按【当前星级】高亮: a/b/c 三元组里, 玩家这一档加粗上色, 另两档变暗。
##
## ★只在【渲染时】变换, 绝不碰 data/phase2-equipment.json 的格式 ——
##   tools/tooltip_number_audit.py 靠 `\d+/\d+/\d+` 这个正则从 effectDesc1 抠三元组去和代码对账,
##   格式一变它就抠不出来 → total 归零 → 打印 ALL OK 但什么都没查(方案书 R1 记过这个静默失效)。
##
## star 取 1/2/3; 传 0 或越界 = 不高亮(图鉴那种没有玩家星级的场合)。
## 三档数值【按星级上色】——★1 白 / ★2 青 / ★3 金, 三档**同样亮**。
##
## ★与 `highlight_star` 的分工: 商店/背包玩家有确定的星级 ⇒ 高亮那一档、压暗另两档;
##   图鉴是**资料页**, 没有"我的星级"这回事 ⇒ 压暗任何一档都是在暗示错误信息。
##   但三档同色平铺又读不出边界(实拍 `20/35/60+0.5/0.8/1.1×攻击力` 像一串乱码),
##   所以改成三色等亮 + 页面上给一行图例。
const STAR_COLORS := ["#ffffff", "#7fe3ff", "#ffd93d"]

static func color_all_stars(desc: String) -> String:
	if desc == "":
		return ""
	var re := RegEx.create_from_string("(\\d+(?:\\.\\d+)?)/(\\d+(?:\\.\\d+)?)/(\\d+(?:\\.\\d+)?)")
	var out := ""
	var pos := 0
	for m in re.search_all(desc):
		out += desc.substr(pos, m.get_start() - pos)
		for i in 3:
			if i > 0:
				out += "[color=#5f7186]/[/color]"
			out += "[color=%s]%s[/color]" % [STAR_COLORS[i], m.get_string(i + 1)]
		pos = m.get_end()
	out += desc.substr(pos)
	return out


## 图例行(与 `color_all_stars` 同一套色), 放在用到三档数值的页面上。
static func star_legend_bbcode() -> String:
	return "[color=%s]★1[/color] [color=#5f7186]/[/color] [color=%s]★2[/color] [color=#5f7186]/[/color] [color=%s]★3[/color]" % [
		STAR_COLORS[0], STAR_COLORS[1], STAR_COLORS[2]]


## ★压暗色 #5a6472 → #7d8ea0(2026-08-14)。
##   由来: 用户「描述那里有一堆乱七八糟的东西」。实拍放大后 `/30/45` 几乎只剩噪点 ——
##   #5a6472 压在商店面板底色 #10202e 上对比度只有 **2.76:1**(WCAG 正文要 4.5:1)。
##   #7d8ea0 是 **4.9:1**, 读得出来又仍然明显暗于高亮档(高亮还额外有 [b] 加粗 + UIPalette.DEF 色)。
static func highlight_star(desc: String, star: int) -> String:
	if desc == "":
		return ""
	if star < 1 or star > 3:
		return desc
	var re := RegEx.create_from_string("(\\d+(?:\\.\\d+)?)/(\\d+(?:\\.\\d+)?)/(\\d+(?:\\.\\d+)?)")
	var out := ""
	var pos := 0
	for m in re.search_all(desc):
		out += desc.substr(pos, m.get_start() - pos)
		var parts := [m.get_string(1), m.get_string(2), m.get_string(3)]
		var seg := ""
		for i in 3:
			if i > 0:
				seg += "[color=#7d8ea0]/[/color]"
			if i == star - 1:
				seg += "[b][color=%s]%s[/color][/b]" % [UIPalette.DEF, parts[i]]
			else:
				seg += "[color=#7d8ea0]%s[/color]" % parts[i]
		out += seg
		pos = m.get_end()
	out += desc.substr(pos)
	return out


## ── 两级描述的统一取值口径 (用户需求1: 缩略 / 详细) ──────────────────────
##
## ★为什么要收口: 2026-07-22 实测同一个信息面板里【被动段给详细、技能段给缩略】,
##   而选龟界面的 tooltip 与点开的弹窗是【同一串】(等于只有一级), 图鉴才是真两级。
##   6 处散落的 fallback 链各写各的, 口径必然漂。
##
## ★字段名不统一是历史包袱, 别在这里"顺手统一": 技能是 brief/detail, 被动是 brief/【desc】。
##   passive.desc 这个名字被 3 个工具硬编码(tri_audit / brief_detail_audit / data_integrity),
##   重命名的收益低于成本 —— 所以差异吸收在本函数里, 不外溢。

## 缩略: 给算好的实时值(照 Riot 2020 改版口径 —— 基础提示给结论, 比率藏进扩展提示)
static func brief_of(d: Dictionary) -> String:
	var b := str(d.get("brief", ""))
	if b != "":
		return b
	return str(d.get("detail", d.get("desc", "")))


## 详细: 展开比率与公式。技能取 detail, 被动取 desc, 都没有才退回 brief
static func detail_of(d: Dictionary) -> String:
	var t := str(d.get("detail", ""))
	if t != "":
		return t
	t = str(d.get("desc", ""))
	if t != "":
		return t
	return str(d.get("brief", ""))


## 按模式取: want_detail=true 要详细。详细缺失时【自动退回缩略】而不是显示空白
static func text_of(d: Dictionary, want_detail: bool) -> String:
	if not want_detail:
		return brief_of(d)
	var t := detail_of(d)
	return t if t != "" else brief_of(d)

## class_name → 它的脚本常量表(缓存)。
static var _const_cache: Dictionary = {}
static var _script_cache := {}   # class_script 取过的脚本
## 后台线程正在加载的脚本(path → true), 见 prewarm_consts。
static var _warm_pending: Dictionary = {}
## 无头(门禁 / 陪练号 / 裁判)没人点说明卡 ⇒ 默认不排后台预加载; 要量预加载本身的门禁打开它(static, 用完还原)。
static var prewarm_in_headless := false


## ★文案常量预热(2026-11-05 用户「我任意点击屏幕上一个地方，都会使这个商店重置一下，于是所有图片都卡一下」):
##   探针实测进店后【第一次】点开装备说明卡 948 毫秒, 之后每次 9 毫秒 —— 说明里的 {C:类.常量} 第一次取值要在主线程现场
##   load 那个类的脚本: EquipSystem 930 毫秒(71 处文案引用)、RealtimeBattle3DScene 1603 毫秒(tests/probes/_probe_class_load_time)。
##   商业游戏的通行做法 = 后台预加载: 进页面时把数据文案里引用到的类交给后台线程加载(ResourceLoader.load_threaded_request),
##   玩家点开时已在缓存里; 还没加载完就在 const_of 里接着等它完成(不会比原来直接 load 慢)。
##   主菜单 / 商店 / 背包进页时调; 已经在加载或已经取过的类直接跳过。返回本次新排进后台的个数。
static func prewarm_consts(texts: Array = []) -> int:
	if DisplayServer.get_name() == "headless" and not prewarm_in_headless:
		return 0
	if texts.is_empty():
		for f in DirAccess.get_files_at("res://data"):
			if str(f).ends_with(".json"):
				texts.append(FileAccess.get_file_as_string("res://data/" + str(f)))
	var want := {}
	var re := RegEx.create_from_string("[{]C:([A-Za-z0-9_]+)[.]")
	for t in texts:
		for m in re.search_all(str(t)):
			want[m.get_string(1)] = true
	var n := 0
	for c in ProjectSettings.get_global_class_list():
		var cls := str(c.get("class", ""))
		if not want.has(cls) or _const_cache.has(cls):
			continue
		var path := str(c.get("path", ""))
		if path == "" or _warm_pending.has(path) or ResourceLoader.has_cached(path):
			continue
		if ResourceLoader.load_threaded_request(path, "", false) == OK:
			_warm_pending[path] = true
			n += 1
	return n


## 再排一个指定脚本进后台预加载(不是从文案 {C:类.} 扫出来的那种, 例: 商店的召唤物登记表)。规则同 prewarm_consts。
static func prewarm_path(path: String) -> void:
	if DisplayServer.get_name() == "headless" and not prewarm_in_headless:
		return
	if _warm_pending.has(path) or ResourceLoader.has_cached(path):
		return
	if ResourceLoader.load_threaded_request(path, "", false) == OK:
		_warm_pending[path] = true


## 取 prewarm_path 排过的脚本: 后台还在编就等它编完, 没排过就当场 load。
static func take_prewarmed(path: String) -> Resource:
	if _warm_pending.has(path):
		_warm_pending.erase(path)
		return ResourceLoader.load_threaded_get(path)
	return load(path)


## 退出前把还在后台加载的取完(PreloadCache._exit_tree 调)。进程退出时后台线程编译到一半被掐断, 会打一串
##   「Could not preload resource file / Failed to compile depended scripts」(实测: 商店门禁打完 ALL PASS 就退出时出现, 门禁判红)。
static func flush_prewarm() -> void:
	for path in _warm_pending.keys():
		ResourceLoader.load_threaded_get(path)   # 没加载完就等完
	_warm_pending.clear()


## 后台预加载还有没编完的脚本。
## ★换场 / 主线程现场 load 之前必须等它变假(2026-11-11 查清的根因): 预加载排的是战斗那一整批脚本(EquipSystem、主场景……),
##   两边同时编同一批互相引用的脚本, 引擎会把编到一半的半成品交给另一边(类名 .new() 报「Nonexistent function 'new'」),
##   之后整局都坏。实测(tests/probes/_probe_prewarm_then_battle): 预加载没编完就进战斗 ——
##   走 SceneFader 后台加载 306 条 SCRIPT ERROR、场上 0 个单位; 主线程直接 load 746 条、战斗时钟停在 0。
##   守门的地方: SceneFader.go(逐帧等) · SceneNav.go 无头分支 / AbandonedMatch.resume_if_any(换场前 flush_prewarm) · const_of(现场 load 前 flush)。
##   门禁 tests/verify_prewarm_scene_race.gd。
static func prewarm_busy() -> bool:
	for path in _warm_pending:
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return true
	return false


## 读一个代码常量: "VenomDroneSystem.FOG_LIFE" → 6。
##
## ★为什么要有这个(2026-08-20): 玩家文案里 2487 个数字是**手抄代码的**, 只有 220 个是占位符。
##   手抄的每一个在写下那天都是对的, 原件一改就烂, 而且烂了没人知道。
##   已有的 {N:1.5*ATK} 只能算**单位属性**和**本条技能自己的 json 字段**,
##   而 json 字段本身又是代码常量的手抄(实测已有 10 条对不上) ⇒ 差的就是"直接引用代码常量"这一环。
## ★数组按本项目惯例渲染成三档: [3, 5, 8] → "3/5/8"。
## ★取不到时**原样吐回 {C:...}**, 不静默变成 0 —— 静默归零是最难查的一类错。
## 按 class_name 取脚本, 用到时才加载。商店 / 启动就会编译的界面脚本(信息面板、HUD)要用战斗侧的类时走这里:
##   直接写类名 ⇒ 本文件一加载就把 EquipSystem 整条战斗脚本链同步编进来, 启动卡顿 + 文案常量后台预加载排空
##   (11-29 verify_shop_no_rebuild / verify_prewarm_scene_race)。取法同 const_of: 后台在编就取它的结果。
static func class_script(cls: String) -> Script:
	if _script_cache.has(cls):
		return _script_cache[cls]
	var path := ""
	for c in ProjectSettings.get_global_class_list():
		if str(c.get("class", "")) == cls:
			path = str(c.get("path", ""))
			break
	var scr: Script = null
	if _warm_pending.has(path):
		_warm_pending.erase(path)
		scr = ResourceLoader.load_threaded_get(path) as Script
	if scr == null and path != "" and ResourceLoader.exists(path):
		if not _warm_pending.is_empty() and not ResourceLoader.has_cached(path):
			flush_prewarm()
		scr = load(path) as Script
	_script_cache[cls] = scr
	return scr


static func const_of(ref: String) -> String:
	## ★结尾带 % ⇒ 把常量×100 再渲染。代码里大量比例存的是**小数**(0.22), 而文案写**百分比**(22%),
	##   没有这一档的话这些常量全都引用不了 —— 转第一条真文案时就撞上了。
	##   写法: {C:CrystalSystem.BURST_MAXHP_PCT%} → 22
	var as_pct := ref.ends_with("%")
	if as_pct:
		ref = ref.substr(0, ref.length() - 1)
	var dot := ref.rfind(".")
	if dot <= 0:
		return "{C:%s}" % ref
	var cls := ref.substr(0, dot).strip_edges()
	var key := ref.substr(dot + 1).strip_edges()
	## ★下标 `{C:类.常量[i]}` 取数组第 i 项(2026-10-19 羁绊逐档文案: 每档一行只写这一档的数,
	##   整个数组渲染成 a/b/c 放不进「第 2 档」那一行)。下标越界 / 不是数组 ⇒ 原样吐回。
	var idx := -1
	if key.ends_with("]") and key.contains("["):
		var lb := key.find("[")
		var idx_s := key.substr(lb + 1, key.length() - lb - 2)
		if not idx_s.is_valid_int():
			return "{C:%s}" % (ref + ("%" if as_pct else ""))
		idx = int(idx_s)
		key = key.substr(0, lb)
	if not _const_cache.has(cls):
		var path := ""
		for c in ProjectSettings.get_global_class_list():
			if str(c.get("class", "")) == cls:
				path = str(c.get("path", ""))
				break
		var scr: Script = null
		if _warm_pending.has(path):   # 后台在加载(prewarm_consts): 取它的结果, 没加载完就在这里等完
			_warm_pending.erase(path)
			scr = ResourceLoader.load_threaded_get(path) as Script
		if scr == null:
			if not _warm_pending.is_empty() and path != "" and not ResourceLoader.has_cached(path):
				flush_prewarm()   # 主线程现场编之前先让后台收完(两边同时编同一批脚本会拿到半成品, 见 prewarm_busy)
			scr = (load(path) as Script) if path != "" and ResourceLoader.exists(path) else null
		_const_cache[cls] = scr.get_script_constant_map() if scr != null else {}
	var m: Dictionary = _const_cache[cls]
	if not m.has(key):
		return "{C:%s}" % ref
	var v = m[key]
	if idx >= 0:
		if not (v is Array) or idx >= (v as Array).size():
			return "{C:%s}" % ref
		v = (v as Array)[idx]
	if as_pct and (v is float or v is int):
		return _fmt_num(float(v) * 100.0)
	if v is Array:
		## ★结尾带 % 的数组也要逐项 ×100。原来只对标量乘、数组原样输出 ⇒
		##   084 手半剑文案显示「0.03/0.06/0.1% 增伤」, 实际是 3/6/10%(宝箱龟治疗同病)。
		##   2026-09-15 全仓扫过: 418 个带 % 的占位符里数组只有 3 个, 全部存的是小数比例,
		##   没有「存整数百分比的数组」会被错乘。
		var parts: PackedStringArray = []
		for x in (v as Array):
			if as_pct and (x is float or x is int):
				parts.append(_fmt_num(float(x) * 100.0))
			else:
				parts.append(_fmt_num(x))
		return "/".join(parts)
	return _fmt_num(v)


## 6.0 → "6"; 0.25 → "0.25" (整数不拖 .0)
static func _fmt_num(v) -> String:
	if v is float and is_equal_approx(v, roundf(float(v))):
		return str(int(roundf(float(v))))
	return str(v)

## 只展开 {C:类名.常量名}, 其它 token 原样留着。
##
## ★为什么要单独有这个(2026-08-20): 一大批消费方拿的是**原始文本**, 不走 render_* ——
##   商店的 `_equip_full_desc` 注释白纸黑字写着"95 件装备的 effectDesc1 全是纯文本"。
##   我一把 092 的文案改成 {C:...}, 商店就会把 `{C:VenomDroneSystem.POISON_STACKS}` 原样显示给玩家
##   (是 verify_shop_layout 的"文字变长要滚动"抓到的)。
## ★{C:...} 不需要单位/技能上下文, 所以可以在任何地方安全展开 —— {N:1.5*ATK} 不行, 那才是
##   那些消费方不敢渲染的原因。⇒ 给它们一条只做常量替换的轻量入口。
static func render_consts(t: String) -> String:
	## ★先换语言(2026-11-23 · 方案书 20261118c): 译文表里的模板保留 {C:…}, 换完再展开常量。中文时原样。
	t = Lang.t(t)
	if not t.contains("{C:"):
		return t
	## 用字符类 [{] [}] 而不是转义 —— GDScript 字符串里 \{ 是**非法转义**, 直接 Parse Error。
	var re := RegEx.create_from_string("[{]C:([^}]+)[}]")
	var out := ""
	var last := 0
	for m in re.search_all(t):
		out += t.substr(last, m.get_start() - last)
		out += const_of(m.get_string(1))
		last = m.get_end()
	return out + t.substr(last)
