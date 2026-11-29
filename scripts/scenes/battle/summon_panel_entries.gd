extends RefCounted
## 对局信息面板 · 召唤物的「被动 / 攻击 / 技能」三栏(2026-11-28 装备逐件审 #9 骨哨查出)。
## 用户 11-28「点击场上的召唤物，右边会显示它的信息面板…有没有按规则来展示？被动、普通攻击和技能这三个东西」。
## 实拍: 面板技能栏只认 龟(pets.json 技能池)/ 小将(MinionCodex)/ 斧头(_axe_entries), 其余 20 多种召唤物一栏都不出。
## ⇒ 文案只有一份: 图鉴角色栏的 SummonCodex(11-27 逐页过审)。这里取同一页, 按场上这只的真属性渲染(对局给结果, 同龟技能卡):
##   · {ATK} / {N:…*ATK} 等走 SkillText.render_bbcode(f = 这只召唤物) ⇒ 公式收成「结果（图标）」
##   · 图鉴里按主人算、写成「(未知) = 未知」的那几处, 对局里主人在场 ⇒ 换成真数:
##     「X%×攻击力(未知) = 未知」读这只的攻击力; 「X%×携带者最大生命值(未知) = 未知」读主人的最大生命值。
## 列(★星级 / 羁绊档)按召唤它的那件装备的星级取(_spawn_summon 记下的 _src_ck); 认不出 ⇒ 第 0 列。
## 登记表按需载入(不 preload): 进战斗不为它多编一串装备批脚本(同 ShopScene 11-27 的做法)
const _SC_PATH := "res://scripts/gamedata/summon_codex.gd"
static var _sc: GDScript = null


static func _codex() -> GDScript:
	if _sc == null:
		_sc = load(_SC_PATH) as GDScript
	return _sc
const _ICON := {"攻击力": "atk", "最大生命值": "hp", "携带者最大生命值": "hp"}
static var _unk_re: RegEx = null


## 这只召唤物在图鉴里是哪一页; 不在图鉴里(随从 = 一只真龟)⇒ ""。
static func codex_id(u: Dictionary) -> String:
	return _codex().id_of_kind(str(u.get("summon_kind", "")))


## [{name, cost, icon, desc, tpl, sk}] —— 与 InfoPanel._skill_bar_entries 同形。
## ★永远三格「被动 / 攻击 / 技能」(面板一排只放得下 3 格, 第 4 格撑出屏幕; 同龟 / 小将):
##   几个被动合进一格(点开逐条「【名字】说明」), 没有的那格压暗写「无」(同小将没有被动时)。
static func entries(battle, u: Dictionary) -> Array:
	var id := codex_id(u)
	if id == "":
		return []
	var si: Dictionary = _codex().info(id, col_of(battle, u))
	var out: Array = []
	var ps: Array = si.get("passives", [])
	if ps.is_empty():
		out.append(_none("被动"))
	elif ps.size() == 1:
		## 名字不拼「被动」前缀(两件事拼一行, 文案规矩 verify_ui_copy ③), 用 role 写明是被动格(同 InfoPanel 小将「无」那格)
		var r1: Dictionary = _row(battle, u, str(ps[0].get("name", "")), -1.0, ps[0])
		r1["role"] = "被动"
		out.append(r1)
	else:
		var names: PackedStringArray = []
		var tpls: PackedStringArray = []
		for p in ps:
			names.append(str(p.get("name", "")))
			tpls.append("【%s】%s" % [str(p.get("name", "")), str(p.get("desc", ""))])
		var r2: Dictionary = _row(battle, u, "、".join(names), -1.0, {"icon": ps[0].get("icon", ""), "desc": "\n".join(tpls)})
		r2["role"] = "被动"
		out.append(r2)
	var b: Dictionary = si.get("basic", {})
	out.append(_none("攻击") if b.is_empty() else _row(battle, u, str(b.get("name", "攻击")) + " (普攻)", -1.0, b))
	var s: Dictionary = si.get("skill", {})
	out.append(_none("技能") if s.is_empty() else _row(battle, u, str(s.get("name", "")), float(s.get("energy", 0)), s))
	return out


static func _none(role: String) -> Dictionary:
	return {"name": "无", "role": role, "cost": -1.0, "icon": "", "none": true, "desc": "", "tpl": "", "sk": {}}


## 图鉴列号: 召唤它的那件装备(份号)的星级 - 1; 不是装备召唤的 ⇒ 0。
## 11-29 修: 原来调 copy_si, 它只在装备结算上下文里有效, 面板在上下文外调一律 -1 ⇒ 对局里所有装备召唤物小卡都按 ★1 取数。
## 现在读召出时记下的 `_src_si`; 老数据没有就按份号现查这只龟身上那一件。
static func col_of(_battle, u: Dictionary) -> int:
	var si: int = int(u.get("_src_si", -1))
	if si < 0:
		si = EquipCopies.star_si_of(u.get("summon_owner", null), str(u.get("_src_ck", "")))
	return clampi(si, 0, 2)


static func _row(battle, u: Dictionary, nm: String, cost: float, d: Dictionary) -> Dictionary:
	var tpl: String = _fill_unknown(str(d.get("desc", "")), u)
	var ic: String = str(d.get("icon", ""))
	return {"name": nm, "cost": cost, "icon": ("res://assets/sprites/" + ic) if ic != "" else "",
		"desc": battle._render._render_skill_text(tpl, u, {}), "tpl": tpl, "sk": {},
		"stype": "summon"}   # stype 非空 ⇒ 小卡按模板算底部「= 公式」行(同小将那条, InfoPanel._open_skill_card)


## 「（X%×攻击力(未知) = 未知）」→「结果（图标）」(对局给结果, 同 SkillText.collapse_formulas 收起后的样子)。
static func _fill_unknown(t: String, u: Dictionary) -> String:
	if not t.contains("未知"):
		return t
	if _unk_re == null:
		## 第 2 组 = 主人前缀(携带者 / 海盗龟 这类「某某龟」): 有前缀读主人的属性, 没有读这只召唤物自己的
		_unk_re = RegEx.create_from_string("[（(]\\s*(\\{C:[^}]+\\}|\\d+(?:\\.\\d+)?)%\\s*×\\s*(携带者|[^\\s（()×]{1,4}龟)?(最大生命值|攻击力)\\(未知\\)\\s*=\\s*未知\\s*[）)]")
	var owner = u.get("summon_owner", null)
	var out := ""
	var last := 0
	for m in _unk_re.search_all(t):
		var coef_s: String = m.get_string(1)
		var coef: float = float(SkillText.render_consts(coef_s)) if coef_s.begins_with("{") else float(coef_s)
		var who: Dictionary = (owner as Dictionary) if (m.get_string(2) != "" and owner is Dictionary) else u
		var stat: String = m.get_string(3)
		var base: float = float(who.get("atk", 0.0)) if stat == "攻击力" else float(who.get("maxHp", 0.0))
		var v: int = roundi(coef / 100.0 * base)
		out += t.substr(last, m.get_start() - last) + "%d（%s）" % [v, SkillText.stat_img_html(str(_ICON[stat]))]
		last = m.get_end()
	return out + t.substr(last)
