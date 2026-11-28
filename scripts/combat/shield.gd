class_name ShieldMath
extends RefCounted
## 护盾吸收 (SIM · 无节点 · 可 headless 单测) —— combat/ 模块之一。
## 两条伤害路径(_apply_damage / _apply_damage_from)共用同一份 —— 原本各写一份(§3.3 地雷:
## "改伤害逻辑必须两条都改", 漏一处就只在某类伤害下出诡异行为)。收口到这里 → 改盾逻辑只改一处。
##
## 用 class_name(不是主场景的 static 方法): static 挂在场景脚本上、测试经 preload 常量调用时,
## CI 全新签出会在【解析期】报 "Static function not found"(本地因 .godot 缓存已编译而侥幸通过)。
## class_name 全局类在 import 扫描期注册 → CI 可靠解析(与 DamageMath 同族)。

## 普通盾 + aura 储能盾 都吸【全类型】伤害。扣减 u 的盾值(字典按引用), 返回穿盾后剩余伤害。
## 墨迹真伤(_ink_true)由调用方在盾前加进 d, 与其他真伤一样被吸收(2026-10-15 起不再穿盾)。
static func absorb(u: Dictionary, d: float) -> float:
	if u["shield"] > 0.0:
		var ab := minf(u["shield"], d)
		u["shield"] -= ab; d -= ab
		## ★限时盾先被吃掉(它本来就要过期, 先花它对玩家有利), 一份一份按到期先后吃(先到期的先吃)。
		##   `shield_timed` 与 `shield` 是**包含**关系(timed ⊆ shield), 不是另一个盘子;
		##   它存在的唯一目的是让到期时能只清这一份、不把永久盾一起抹掉。
		if float(u.get("shield_timed", 0.0)) > 0.0:
			_eat_parts(u, ab)
		## 013 海胆盾(10 秒线性衰减)也先吃: 原来被打掉的部分不记, 之后的衰减就去扣别人给的护盾(10-16)
		if float(u.get("urchin_sh_left", 0.0)) > 0.0:
			u["urchin_sh_left"] = maxf(0.0, float(u["urchin_sh_left"]) - ab)
	if d > 0.0 and float(u.get("_auraShieldVal", 0.0)) > 0.0:
		var ab2 := minf(float(u["_auraShieldVal"]), d)
		u["_auraShieldVal"] = float(u["_auraShieldVal"]) - ab2
		d -= ab2
	return d


## ══ 限时护盾: 一份一份记、各自到期 ══
## `shield_parts` = [[量, 到期时刻], ...]。每份盾按自己的时长到期(用户 11-28 装备逐件审 #17「通用护盾…持续四秒」)。
## ★原来所有限时盾共用一个 `shield_until`, 新给的盾把它往后推 ⇒ 4 秒内不断拿盾(074 魔法胸甲每次攻击给盾)整池永远不过期 = 实际上无限叠加。
## `shield_timed` = 各份之和(⊆ shield); `shield_until` = 最晚那份的到期(只供显示 / 时停顺延兜底)。
static func add_timed(u: Dictionary, amt: float, until: float) -> void:
	var parts: Array = u.get("shield_parts", []) if u.get("shield_parts") is Array else []
	parts.append([amt, until])
	u["shield_parts"] = parts
	_sync(u)


## 被打掉 ab 点: 从最先到期的那份开始扣
static func _eat_parts(u: Dictionary, ab: float) -> void:
	var parts: Array = u.get("shield_parts", []) if u.get("shield_parts") is Array else []
	if parts.is_empty():
		## 兼容: 没有分份记录的旧路径(只记了总量)
		u["shield_timed"] = maxf(0.0, float(u.get("shield_timed", 0.0)) - ab)
		return
	parts.sort_custom(func(a, b): return float(a[1]) < float(b[1]))
	var left := ab
	var keep: Array = []
	for p in parts:
		var take: float = minf(float(p[0]), left)
		left -= take
		if float(p[0]) - take > 0.0001:
			keep.append([float(p[0]) - take, float(p[1])])
	u["shield_parts"] = keep
	_sync(u)


## 每帧: 到期的那几份从护盾里扣掉(别的路径直接改过 shield 的, 用 minf 兑齐不扣超)
static func expire(u: Dictionary, t: float) -> void:
	var parts = u.get("shield_parts")
	if not (parts is Array) or (parts as Array).is_empty():
		## 兼容: 只有总到期时刻的旧记录
		var shu: float = float(u.get("shield_until", 0.0))
		if shu > 0.0 and t >= shu:
			var std: float = minf(float(u.get("shield_timed", 0.0)), float(u.get("shield", 0.0)))
			if std > 0.0:
				u["shield"] = maxf(0.0, float(u["shield"]) - std)
			u["shield_timed"] = 0.0
			u["shield_until"] = 0.0
		return
	var keep: Array = []
	var gone := 0.0
	for p in parts:
		if t >= float(p[1]):
			gone += float(p[0])
		else:
			keep.append(p)
	if keep.size() == (parts as Array).size():
		return
	u["shield"] = maxf(0.0, float(u.get("shield", 0.0)) - minf(gone, float(u.get("shield", 0.0))))
	u["shield_parts"] = keep
	_sync(u)


## 盾被打空: 限时记录一并清掉
static func clear_timed(u: Dictionary) -> void:
	u["shield_parts"] = []
	u["shield_timed"] = 0.0
	u["shield_until"] = 0.0


static func _sync(u: Dictionary) -> void:
	var tot := 0.0
	var last := 0.0
	for p in u.get("shield_parts", []):
		tot += float(p[0])
		last = maxf(last, float(p[1]))
	u["shield_timed"] = minf(tot, float(u.get("shield", 0.0)))
	u["shield_until"] = last
