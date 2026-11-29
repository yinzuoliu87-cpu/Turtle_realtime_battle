class_name ChestLoot
extends RefCounted
## 宝箱龟【藏宝图】的战利品表: 三个池子 / 名字 / 效果说明 / 开箱阈值 / 图标路径。
##
## ★为什么单独一个文件(2026-10-22 背包显示战利品): 原来这几张表写在战斗主场景里,
##   只有战斗读; 背包的宝箱龟卡要显示「已开的战利品 + 距下一箱」, 也得读同一张表。
##   背包去引用战斗主场景的私有常量不对, 抄一份更不对 ⇒ 按 CLAUDE.md §5「纯数据 / 常量表 → scripts/gamedata/」落在这里。
##   主场景的 `_CHEST_TREASURE_POOL` / `_CHEST_TREASURE_NAME` / `_CHEST_TREASURE_DESC` / `_CHEST_THRESH`
##   只是指向这里的别名(玩家文案 `{C:RealtimeBattle3DScene._CHEST_THRESH}` 照旧能取到)。
##
## ⚠ 本文件只放常量与取数, 不放逻辑。战利品的【效果】在 `ChestSystem._chest_apply_treasure`。

## 第 1~2 箱开基础池, 第 3~4 箱开进阶池, 第 5 箱开传说池(`ChestSystem` 按已开件数选池)。
const POOL := {
	"basic":  ["dagger", "wood_shield", "rum", "blood_dice", "chain", "stone"],
	"adv":    ["long_sword", "bloodblade", "flint", "gem_armor", "poison", "phoenix_statue"],
	"legend": ["crown", "thunder", "starlight"],
}
## 开第几箱从哪个池子抽(下标 = 已开件数)。`ChestSystem._chest_treasure_tick` 与图鉴战利品分组读同一张。
const OPEN_ORDER := ["basic", "basic", "adv", "adv", "legend"]
## 玩家看到的品级叫法(11-29 用户「该怎么样有商业味」: 原「基础池 / 进阶池 / 传说池」是程序里的说法 ⇒ 改成品级, 同云顶海克斯 / 斗魂竞技场强化的分级;
##   颜色同图鉴列表描边 CodexDetail.LOOT_COL 银 / 蓝 / 金)。pets.json 宝箱龟被动说明用同一套词。
const POOL_NAME := {"basic": "普通", "adv": "稀有", "legend": "传说"}
const COL := {"basic": "#c6ced8", "adv": "#58d3ff", "legend": "#ffd93d"}   # 普通银 / 稀有蓝 / 传说金(图鉴列表行描边 CodexDetail.LOOT_COL 与对局小卡同色)
## 名字 = 回合制版原名(`docs/design/回合制原始数值-对照表.md` 宝箱龟 pools 的 name)。
##   2026-07-09 移植实时版时被缩成两三个字(「星辉」「雷刃」…), 没经过拍板; 用户 2026-10-22「就叫星辉？不对啊」⇒ 全部恢复原名。
const NAME := {
	"dagger": "锋利短刃", "wood_shield": "坚固木盾", "rum": "海盗龟的小瓶朗姆酒", "blood_dice": "骰子龟的血筛子",
	"chain": "锁链", "stone": "神奇石头",
	"long_sword": "精钢长剑", "bloodblade": "嗜血之刃", "flint": "灼热火石", "gem_armor": "宝石铠甲",
	"poison": "淬毒箭矢", "phoenix_statue": "凤凰龟雕像",
	"crown": "王者之冠", "thunder": "闪电龟的雷刃", "starlight": "星际龟的星辉",
}

## 战利品说明 —— 照装备文案的规矩写(用户 2026-10-22「这里的描述也得符合规矩」):
##   云顶式不写龟名、「攻击」不写「普攻」、系数写百分比不写「×」、数字一律 `{C:}` 引用代码常量(展开走 `desc_plain` / `desc_bb`)。
##   句式出处是 LoL 中文原文(C:/tmp/lol/corpus.json), 不拿本仓自己的文案当出处(用户 2026-10-22「满N层时引爆，这是哪来的」):
##   叠层触发 =「在{{N}}层时，这个炸弹会立刻爆炸」· 范围 =「攻击范围都得到提高」· 获得属性 =「获得{{ totalad }}攻击力」·
##   「一部分伤害会转化为真实伤害」·「她的攻击和技能会造成额外伤害」。
##   体例门禁 `tools/copy_lol_style_lint.py` 扫这个文件。效果的实现在 `ChestSystem._chest_apply_treasure` 与 battle_damage 的命中钩子。
const DESC := {
	"dagger": "",
	"wood_shield": "",
	"rum": "每秒回复 {C:ChestSystem.RUM_HEAL_PCT%}% 最大生命值。",
	"blood_dice": "",
	"chain": "【宝箱砸击】的范围提高 {C:ChestSystem.CHAIN_AOE_UP%}%。",
	"stone": "【宝箱砸击】额外造成（{C:ChestSystem.STONE_RES_COEF%}% 护甲与魔抗之和）物理伤害。",
	"long_sword": "",
	"bloodblade": "",
	"flint": "攻击和技能命中时，施加（{C:ChestSystem.FLINT_BURN_COEF%}% 攻击力）层灼烧。",
	"gem_armor": "",
	"poison": "攻击和技能命中时，施加（{C:ChestSystem.POISON_STACK_COEF%}% 攻击力）层中毒与持续 {C:ChestSystem.POISON_SEC} 秒的 {C:ChestSystem.POISON_CUT%}% 治疗削减。",
	"phoenix_statue": "首次死亡时以自身 {C:AngelSystem.REVIVE_HP_PCT%}% 最大生命值复活一次。",
	"crown": "",
	"thunder": "攻击和技能命中时为目标叠加 1 层金色闪电。在 {C:ChestSystem.THUNDER_STACKS} 层时，金色闪电会引爆，造成（{C:ChestSystem.THUNDER_ATK_COEF%}% 攻击力）真实伤害。",
	"starlight": "攻击和技能伤害转化为真实伤害。",   # 用户 2026-10-22 原话「攻击和技能伤害转化为真实伤害」
}

## 纯属性件(7 件)只有「属性」行、效果句为空(11-29 用户「提供了基础属性也没有」: 装备体例 = 属性进属性行, 不写进效果句)。

## 属性行 [[属性名, 显示值], …](与装备 EquipStats.stat_lines 同形状, 属性名同一套 ⇒ 图标 / 着色走同一张表)。
##   战利品是按自身属性的百分比加成 ⇒ 值写「+25%」; 宝石铠甲的生命值是固定数。数全取 ChestSystem 常量。
static func stat_lines(tid: String) -> Array:
	## ★常量一律走 SkillText.render_consts 的 {C:} 现取, 不在这里直接写 ChestSystem.X:
	##   本文件在商店 / 背包就会被编译, 直接引用会把 ChestSystem → 整条战斗脚本链同步编进来, 进店卡顿 + 后台预加载排空(11-29 verify_shop_no_rebuild)
	match tid:
		"dagger":
			return [["攻击力", _pct("DAGGER_ATK")]]
		"wood_shield":
			return [["护甲", _pct("WOOD_RES")], ["魔抗", _pct("WOOD_RES")]]
		"blood_dice":
			return [["暴击率", _pct("DICE_CRIT")]]
		"long_sword":
			return [["攻击力", _pct("SWORD_ATK")]]
		"bloodblade":
			return [["生命偷取", _pct("BLADE_LS")]]
		"gem_armor":
			return [["最大生命值", "+" + SkillText.render_consts("{C:ChestSystem.GEM_HP}")], ["护甲", _pct("GEM_RES")], ["魔抗", _pct("GEM_RES")]]
		"crown":
			return [["攻击力", _pct("CROWN_ATK")], ["暴击率", _pct("CROWN_CRIT")],
				["暴击伤害", _pct("CROWN_CRIT_DMG")], ["生命偷取", _pct("CROWN_LS")]]
	return []


static func _pct(const_name: String) -> String:
	return "+" + SkillText.render_consts("{C:ChestSystem.%s%%}" % const_name) + "%"


## 品级标签「宝箱龟战利品 · 稀有」(图鉴副标 / 对局小卡标签同一句)。
static func tier_tag(tid: String) -> String:
	var g := pool_of(tid)
	return Lang.t("宝箱龟战利品 · %s") % Lang.t(str(POOL_NAME.get(g, g)))


## 大轮制开箱阈值(用户 2026-08-14 上调: 原 1000/2500/4500/7000/12000)。件数上限 = 本表长度。
const THRESH := [3000.0, 6000.0, 10000.0, 18000.0, 30000.0]


## 说明的纯文本(`{C:}` 已展开)。
static func desc_plain(tid: String) -> String:
	return SkillText.render_consts(str(DESC.get(tid, "")))


## 说明的 BBCode 版: 与装备说明同一条上色 / 内联属性图标管线(`SkillText.plain_to_bb`)。
static func desc_bb(tid: String, font_px: int = 0) -> String:
	return SkillText.plain_to_bb(desc_plain(tid), font_px)


## 某个品级在第几个宝箱开出:「第 1、2 个宝箱」/「第 5 个宝箱」(从 OPEN_ORDER 推, 不写死)。不在表里 ⇒ ""。
static func box_text(group: String) -> String:
	var idx: PackedStringArray = []
	for i in range(OPEN_ORDER.size()):
		if str(OPEN_ORDER[i]) == group:
			idx.append(str(i + 1))
	if idx.is_empty():
		return ""
	return Lang.t("第 %s 个宝箱") % "、".join(idx)


## 这件战利品在哪个池子("basic" / "adv" / "legend"); 不是战利品 ⇒ ""。
static func pool_of(tid: String) -> String:
	for g in POOL.keys():
		if (POOL[g] as Array).has(tid):
			return str(g)
	return ""


## 图鉴「获得方式」一句: 只写来源(11-29 用户「就说获得方式来自宝箱龟的藏宝图…同一大轮内不重复…这种东西没必要一直重复去说」;
##   第几个宝箱 / 一大轮常驻这些规则写在宝箱龟被动【藏宝图】里, 品级在名字下面的标签里)。参数留着(调用方不改)。
static func source_text(_group: String) -> String:
	return Lang.t("来自宝箱龟的【藏宝图】。")


static func icon_path(tid: String) -> String:
	return "res://assets/sprites/equip/chest-t-%s.png" % tid


## 已开 `opened` 件时, 下一箱的阈值; 已开满 ⇒ -1。
static func next_threshold(opened: int) -> float:
	return float(THRESH[opened]) if opened >= 0 and opened < THRESH.size() else -1.0
