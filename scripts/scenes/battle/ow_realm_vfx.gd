class_name OwRealmVfx
extends RefCounted
## 136 千面: 拉进千变世界 / 偷属性 / 携带者身上 / 出来 的分层特效(11-29 逐件审重做)。
## 用户 11-29:「被抓进你世界的时候…特效也不是很好，从里面蹦出来的特效也并不是很好」「偷完…出来，身上应该包裹着很明显的那种特效」
##   「你得站在设计师的角度去做」。
## 分层设计表: docs/studies/20261129-千面进出与偷属性-分层设计表.md · 参考研究(只学分拍 / 节奏 / 亮度): docs/studies/20261129-莫德凯撒R进出与偷属性-参考研究.md
## 二十层(编号同设计表): 拉进去 ①锁定圈 ②面具印记 ③魂索 ④魂火裹身 ⑤吞没碎浆 ⑥收口 ⑦黑紫烟柱(⑧裂隙 + 倒计时在 MaskEqVfx)
##   偷属性 ⑨落地 ⑩抽魂(三色光点) ⑪吸收 · 携带者身上 ⑫胸前魂旋 ⑬三色魂珠 ⑭升腾鬼影(⑮脚下暗环在 MaskEqVfx)
##   出来 ⑯面具门 ⑰面具碎裂 ⑱砸落光柱 ⑲着地碎浆 + 冲击环 ⑳强闪
## ★全部由结算那一步触发(抓 / 进 / 偷 / 关), 之后按游戏钟 battle._t 由 tick() 推进, 不挂 tween; 随机用本次自己的种子, 不碰对局随机流。
## ★观战: 只用贴图 Sprite3D; 变的只有 transform / frame / 材质 albedo_color(都在录流名单里) ⇒ 播放端与本机一样。
const TD := "res://assets/sprites/vfx/owfx/"
const BD := "res://assets/sprites/vfx/ftjfx/"     # 底层元素(柔光 / 爆光 / 星芒 / 竖光柱 / 火星)与 143 共用(§10.5)
const SIGIL := "res://assets/sprites/vfx/ow-sigil.png"
const HOT := Color(0.965, 0.91, 1.0)      # #F6E8FF 高光
const MAIN := Color(0.706, 0.424, 1.0)    # #B46CFF 主色
const DEEP := Color(0.416, 0.169, 0.851)  # #6A2BD9 暗部
const MAG := Color(1.0, 0.373, 0.824)     # #FF5FD2 点缀
const SMOKE := Color(0.165, 0.067, 0.25)  # #2A1140 烟(普通混合)
## 偷的三样: 攻击力 / 护甲 / 魔抗(与属性图标同色)
const STAT_COL := [Color(1.0, 0.416, 0.353), Color(1.0, 0.776, 0.29), Color(0.416, 0.722, 1.0)]
const ORB_SPD := 7.0          # ⑩ 抽魂光点飞行速度(米 / 秒; 飞行物按速度, 不按固定秒数)
const MASK_H := 2.6           # ⑯ 出来时面具离地高(米)

var battle
var _fx: Array = []       # 一次性的层 {kind, node, t0, ...}
var _grabs: Array = []    # 抓取中 {cu, v, t0, sec, nodes{}}
var _orbs: Array = []     # ⑩ {node, trail[], from_u, to_u, t0, dur, i, th}
var _auras: Array = []    # ⑫⑬⑭ {u, t0, swirl, orbs[], wisps[]}
var _rng := RandomNumberGenerator.new()


func _init(b) -> void:
	battle = b
	_rng.seed = 13601


func _ok() -> bool:
	return battle != null and battle.get("_world") != null and is_instance_valid(battle._world)


static func _bh(u) -> float:
	return BombEqVfx.body_h(u)


func _spr(path: String, pos3: Vector3, h_m: float, flat: bool, add: bool, col: Color, hf: int = 1, bottom: bool = false) -> Sprite3D:
	if not ResourceLoader.exists(path):
		return null
	var tx: Texture2D = load(path)
	var s := Sprite3D.new()
	s.texture = tx
	s.hframes = hf
	s.shaded = false
	s.transparent = true
	s.pixel_size = h_m / float(tx.get_height())
	s.position = pos3
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	if bottom:
		s.offset = Vector2(0.0, float(tx.get_height()) * 0.5)   # 原点 = 底边(从地面往上长)
	if flat:
		s.axis = Vector3.AXIS_Y
		s.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	else:
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	if add:
		var m := StandardMaterial3D.new()
		m.albedo_texture = tx
		m.albedo_color = col
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.no_depth_test = true
		m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED if flat else BaseMaterial3D.BILLBOARD_ENABLED
		m.billboard_keep_scale = true
		m.render_priority = 10
		s.material_override = m
	else:
		s.modulate = col
		s.no_depth_test = true
		s.render_priority = 9
	battle._world.add_child(s)
	return s


func _col(s, c: Color, a: float) -> void:
	if s == null or not is_instance_valid(s):
		return
	var sp: Sprite3D = s
	if sp.material_override is StandardMaterial3D:
		(sp.material_override as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))
	else:
		sp.modulate = Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


func _free(n) -> void:
	if n != null and is_instance_valid(n):
		(n as Node).queue_free()


func _add(kind: String, node, extra: Dictionary = {}) -> void:
	if node == null:
		return
	var f := {"kind": kind, "node": node, "t0": float(battle._t)}
	f.merge(extra)
	_fx.append(f)


func _wp(p2: Vector2, h: float) -> Vector3:
	return battle._world_pos(p2, h)


# ════════════════════════════ 一、拉进去 ════════════════════════════

## 抓取开始(OtherworldSystem 发 ow_grab): ①②③④, 抓取 sec 秒(OW_GRAB)后结算那一步进 pull()
func grab(cu: Dictionary, v: Dictionary, sec: float) -> void:
	if not _ok():
		return
	var nd := {}
	nd["ring"] = _spr(TD + "lockring.png", _wp(Vector2(v["pos"]), 0.04), 2.2, true, false, MAIN)
	nd["sigil"] = _spr(SIGIL, _wp(Vector2(v["pos"]), _bh(v) * 2.0 + 0.6), 1.5, false, true, HOT, 4)
	nd["tether"] = _spr(TD + "tether.png", _wp(Vector2(cu["pos"]), _bh(cu)), 1.3, false, false, MAIN, 4)
	if nd["tether"] != null:
		(nd["tether"] as Sprite3D).billboard = BaseMaterial3D.BILLBOARD_DISABLED
	nd["flame"] = _spr(TD + "flame.png", _wp(Vector2(v["pos"]), 0.0), _bh(v) * 2.0 + 0.5, false, false, MAIN, 6, true)
	_grabs.append({"cu": cu, "v": v, "t0": float(battle._t), "sec": maxf(0.1, sec), "nd": nd})
	_tick_grabs()


## 进入那一步(两人已挪进千变世界; p0c / p0v = 他们在主世界站的地方): 收掉抓取层, 原位 ⑤⑥⑦, 千变世界落点 ⑨
func pull(cu: Dictionary, v: Dictionary, p0c: Vector2, p0v: Vector2) -> void:
	if not _ok():
		return
	var keep: Array = []
	for g in _grabs:
		if is_same(g["v"], v) or is_same(g["cu"], cu):
			for k in g["nd"]:
				_free(g["nd"][k])
		else:
			keep.append(g)
	_grabs = keep
	for p in [p0v, p0c]:
		var big: bool = p == p0v           # 被拽的那个是主角: 碎浆大一号
		var d_m: float = 3.6 if big else 2.6
		_add("splash", _spr(TD + "splash.png", _wp(p, 0.05), d_m, true, false, MAIN), {"d": d_m, "yaw": _rng.randf() * TAU})
		_add("core", _spr(BD + "glow.png", _wp(p, 0.7), 2.4, false, true, HOT))
		_add("core2", _spr(BD + "star.png", _wp(p, 0.7), 2.0, false, true, HOT))
		_add("spark", _spr(BD + "glow.png", _wp(p, 0.8), 0.45, false, true, HOT), {"p": p})
		for i in range(6):
			var a: float = TAU * float(i) / 6.0 + _rng.randf() * 0.5
			var off := Vector2(cos(a), sin(a) * 0.6) * (18.0 + _rng.randf() * 14.0)
			_add("smoke", _spr(TD + "smoke.png", _wp(p + off, 0.3), 1.0 + _rng.randf() * 0.4, false, false, SMOKE),
				{"p": p + off, "vy": 1.6 + _rng.randf() * 0.8, "dl": 0.04 * float(i)})
	## ⑨ 千变世界里两人落点
	for u in [cu, v]:
		var pr := Vector2(u["pos"])
		_add("land_flash", _spr(BD + "glow.png", _wp(pr, 0.6), 2.6, false, true, HOT))
		_add("land_ring", _spr(TD + "lockring.png", _wp(pr, 0.05), 1.0, true, false, MAIN))


# ════════════════════════════ 二、偷属性 ════════════════════════════

## 进入那一步同时偷(OtherworldSystem._steal 发 ow_steal): ⑩ 三颗光点从被偷的人飞进携带者, 到了 ⑪ 并挂上 ⑫⑬⑭
func steal(th: Dictionary, vi: Dictionary) -> void:
	if not _ok():
		return
	var a := _wp(Vector2(vi["pos"]), _bh(vi))
	var b := _wp(Vector2(th["pos"]), _bh(th))
	var dur: float = clampf(a.distance_to(b) / ORB_SPD, 0.25, 1.2)
	for i in range(3):
		var n := _spr(BD + "glow.png", a, 0.55, false, true, STAT_COL[i])
		var core := _spr(BD + "star.png", a, 0.5, false, true, HOT)
		var trail: Array = []
		for j in range(4):
			trail.append(_spr(BD + "glow.png", a, 0.42 - 0.07 * float(j), false, true, STAT_COL[i]))
		_orbs.append({"node": n, "core": core, "trail": trail, "from_u": vi, "to_u": th, "t0": float(battle._t) + 0.15 + 0.12 * float(i),
			"dur": dur, "i": i, "th": th})
	## 抽魂起点: 被偷的人身上一下暗紫闪
	_add("drain", _spr(BD + "glow.png", a, 1.8, false, true, MAG))


func _absorb(th: Dictionary) -> void:
	var c := _wp(Vector2(th["pos"]), _bh(th))
	_add("absorb_flash", _spr(BD + "flash.png", c, 2.2, false, true, HOT))
	_add("absorb_ring", _spr(TD + "lockring.png", _wp(Vector2(th["pos"]), 0.05), 1.0, true, false, MAG))
	_aura_on(th)


# ════════════════════════════ 三、携带者身上 ════════════════════════════

func _aura_on(u: Dictionary) -> void:
	for a in _auras:
		if is_same(a["u"], u):
			return
	var h := _bh(u)
	## ⑭' 魂焰外壳(11-29 自查: 只有魂旋 + 烟丝时读不出「裹着」): 紫色魂火序列帧循环, 半透明盖住全身
	var shell := _spr(TD + "flame.png", _wp(Vector2(u["pos"]), 0.0), h * 2.0 + 0.7, false, false, MAIN, 6, true)
	var core := _spr(BD + "glow.png", _wp(Vector2(u["pos"]), h), 1.3, false, true, MAG)
	var swirl := _spr(TD + "swirl.png", _wp(Vector2(u["pos"]), h), 1.5, false, false, MAIN, 6)
	var orbs: Array = []
	for i in range(3):
		orbs.append(_spr(BD + "glow.png", _wp(Vector2(u["pos"]), h), 0.62, false, true, STAT_COL[i]))
		orbs.append(_spr(BD + "star.png", _wp(Vector2(u["pos"]), h), 0.36, false, true, HOT))
	var wisps: Array = []
	for i in range(3):
		wisps.append(_spr(TD + "wisp.png", _wp(Vector2(u["pos"]), 0.0), 1.9, false, false, MAIN, 4, true))
	_auras.append({"u": u, "t0": float(battle._t), "swirl": swirl, "orbs": orbs, "wisps": wisps, "shell": shell, "core": core})


# ════════════════════════════ 四、出来 ════════════════════════════

## 关的那一步(人已回主世界原位): 每个活着回来的人 ⑯~⑳
func exit(returned: Array) -> void:
	if not _ok():
		return
	for u in returned:
		if not (u is Dictionary) or not (u as Dictionary).get("alive", false):
			continue
		var p := Vector2((u as Dictionary)["pos"])
		_add("mask", _spr(TD + "mask.png", _wp(p, MASK_H), 2.3, false, false, MAIN), {"p": p, "shattered": false})
		_add("mask_crack", _spr(TD + "crack.png", _wp(p, MASK_H), 2.3, false, true, HOT), {"p": p})
		_add("beam", _spr(BD + "beam.png", _wp(p, 0.0), MASK_H + 0.4, false, true, HOT, 1, true), {"p": p, "dl": 0.1})
		_add("flash", _spr(BD + "flash.png", _wp(p, 0.9), 3.2, false, true, HOT), {"dl": 0.1})
		_add("splash", _spr(TD + "splash.png", _wp(p, 0.05), 3.0, true, false, MAIN), {"d": 3.0, "yaw": _rng.randf() * TAU, "dl": 0.1})
		_add("land_ring", _spr(TD + "lockring.png", _wp(p, 0.05), 1.0, true, false, MAG), {"dl": 0.1, "big": true})


func _shatter(p: Vector2) -> void:
	var c := _wp(p, MASK_H)
	for i in range(8):
		var a: float = TAU * float(i) / 8.0 + _rng.randf() * 0.4
		var dir := Vector3(cos(a), 0.0, sin(a) * 0.6)
		var vel: Vector3 = dir * (3.0 + _rng.randf() * 2.0) + Vector3(0.0, 1.5 + _rng.randf() * 2.0, 0.0)
		var s := _spr(TD + "shard.png", c + dir * 0.35, 0.45 + _rng.randf() * 0.25, false, false, MAIN, 3)
		if s != null:
			s.frame = i % 3
			s.flip_h = (i % 2) == 1
		_add("shard", s, {"p0": c + dir * 0.35, "vel": vel})


# ════════════════════════════ 推进 ════════════════════════════

func _tick_grabs() -> void:
	var t := float(battle._t)
	var cam: Camera3D = battle._cam if battle.get("_cam") != null and is_instance_valid(battle._cam) else null
	## 抓取到点却没进(抓的过程中有一方死了; 11-30): pull 不会来收 ⇒ 过了时长自己收掉, 不留锁定圈 / 魂索在原地
	var live: Array = []
	for g in _grabs:
		if t - float(g["t0"]) > float(g["sec"]) + 0.15:
			for k in g["nd"]:
				_free(g["nd"][k])
		else:
			live.append(g)
	_grabs = live
	for g in _grabs:
		var el: float = t - float(g["t0"])
		var k: float = clampf(el / float(g["sec"]), 0.0, 1.0)
		var cu: Dictionary = g["cu"]
		var v: Dictionary = g["v"]
		var nd: Dictionary = g["nd"]
		var pv := Vector2(v["pos"])
		## ① 锁定圈: 1.6 → 1 倍, 越收越亮
		var r = nd.get("ring")
		if r != null and is_instance_valid(r):
			(r as Sprite3D).position = _wp(pv, 0.04)
			var sc: float = lerpf(1.6, 1.0, 1.0 - pow(1.0 - k, 2.0))
			(r as Sprite3D).scale = Vector3.ONE * sc
			_col(r, DEEP.lerp(MAIN, k), 0.45 + 0.55 * k)
		## ② 面具印记: 一闪浮现、轻抖
		var sg = nd.get("sigil")
		if sg != null and is_instance_valid(sg):
			(sg as Sprite3D).position = _wp(pv, _bh(v) * 2.0 + 0.6) + Vector3(sin(el * 47.0) * 0.03, 0.0, 0.0)
			(sg as Sprite3D).frame = int(el * 8.0) % 4
			_col(sg, HOT, minf(1.0, el / 0.08))
		## ③ 魂索: 携带者胸口 → 被抓的人胸口; 0.12 秒内从携带者那头伸过去
		var te = nd.get("tether")
		if te != null and is_instance_valid(te):
			var a := _wp(Vector2(cu["pos"]), _bh(cu))
			var b := _wp(pv, _bh(v))
			var reach: float = clampf((el - 0.05) / 0.12, 0.0, 1.0)
			var bb: Vector3 = a.lerp(b, reach)
			var dv: Vector3 = bb - a
			var ln: float = dv.length()
			if ln < 0.05 or cam == null:
				(te as Sprite3D).visible = false
			else:
				(te as Sprite3D).visible = true
				var x: Vector3 = dv / ln
				var to_cam: Vector3 = -cam.global_transform.basis.z
				var z: Vector3 = (-to_cam - x * x.dot(-to_cam)).normalized()
				if z.length() < 0.5:
					z = Vector3.UP
				var y: Vector3 = z.cross(x).normalized()
				var tex_w: float = float((te as Sprite3D).texture.get_width()) / 4.0 * (te as Sprite3D).pixel_size
				(te as Sprite3D).global_transform = Transform3D(Basis(x * (ln / tex_w), y, z), (a + bb) * 0.5)
				(te as Sprite3D).frame = int(el * 16.0) % 4
				_col(te, MAIN.lerp(MAG, k * 0.5), 0.8 + 0.2 * k)
		## ④ 魂火裹身: 0.2 秒起从脚下往上裹
		var fl = nd.get("flame")
		if fl != null and is_instance_valid(fl):
			var kf: float = clampf((el - 0.2) / maxf(0.1, float(g["sec"]) - 0.2), 0.0, 1.0)
			(fl as Sprite3D).position = _wp(pv, 0.0)
			(fl as Sprite3D).scale = Vector3(0.8 + 0.2 * kf, maxf(0.02, kf), 1.0)
			(fl as Sprite3D).frame = int(el * 14.0) % 6
			_col(fl, DEEP.lerp(MAIN, kf), 0.9 * kf)


func tick() -> void:
	if not _ok():
		return
	var t := float(battle._t)
	_tick_grabs()
	## ⑩ 抽魂光点(按速度飞, 到了才 ⑪)
	var keep_o: Array = []
	for o in _orbs:
		var el: float = t - float(o["t0"])
		var n = o["node"]
		var fu: Dictionary = o["from_u"]
		var tu: Dictionary = o["to_u"]
		var a := _wp(Vector2(fu["pos"]), _bh(fu))
		var b := _wp(Vector2(tu["pos"]), _bh(tu))
		var mid: Vector3 = (a + b) * 0.5 + Vector3(0.0, 1.2 + 0.35 * float(o["i"]), 0.0)
		var nodes: Array = [n, o["core"]] + (o["trail"] as Array)
		if el < 0.0:
			for x in nodes:
				if x != null and is_instance_valid(x):
					(x as Sprite3D).visible = false
			keep_o.append(o)
			continue
		var k: float = clampf(el / float(o["dur"]), 0.0, 1.0)
		var kk: float = k * k * (3.0 - 2.0 * k)
		for j in range(nodes.size()):
			var x = nodes[j]
			if x == null or not is_instance_valid(x):
				continue
			var kj: float = clampf(kk - (0.07 * float(j - 1) if j >= 2 else 0.0), 0.0, 1.0)
			(x as Sprite3D).visible = true
			(x as Sprite3D).position = a.lerp(mid, kj).lerp(mid.lerp(b, kj), kj)
			if j >= 2:
				_col(x, STAT_COL[int(o["i"])], 0.55 - 0.1 * float(j - 2))
		if k >= 1.0:
			for x in nodes:
				_free(x)
			_absorb(o["th"])
			continue
		keep_o.append(o)
	_orbs = keep_o
	## ⑫⑬⑭ 携带者身上
	var keep_a: Array = []
	for au in _auras:
		var u: Dictionary = au["u"]
		var nodes2: Array = [au["swirl"], au["shell"], au["core"]] + (au["orbs"] as Array) + (au["wisps"] as Array)
		if not u.get("alive", false):
			for x in nodes2:
				_free(x)
			continue
		var el2: float = t - float(au["t0"])
		var p := Vector2(u["pos"])
		var h := _bh(u)
		var sh = au["shell"]
		if sh != null and is_instance_valid(sh):
			(sh as Sprite3D).position = _wp(p, 0.0)
			(sh as Sprite3D).frame = int(el2 * 12.0) % 6
			(sh as Sprite3D).scale = Vector3(1.0, minf(1.0, el2 / 0.3), 1.0)
			_col(sh, MAIN, 0.3 + 0.06 * sin(el2 * 4.0))   # 11-29 自查: 0.42 把单位整个盖成一团紫, 看不出是谁
		var co = au["core"]
		if co != null and is_instance_valid(co):
			(co as Sprite3D).position = _wp(p, h * 1.05)
			_col(co, MAG, 0.55 + 0.25 * sin(el2 * 3.4))
		var sw = au["swirl"]
		if sw != null and is_instance_valid(sw):
			(sw as Sprite3D).position = _wp(p, h * 1.05)
			(sw as Sprite3D).frame = int(el2 * 12.0) % 6
			var br: float = 0.8 + 0.15 * sin(el2 * 3.4)
			(sw as Sprite3D).scale = Vector3.ONE * (minf(1.0, el2 / 0.25) * (0.95 + 0.08 * sin(el2 * 3.4)))
			_col(sw, MAIN, minf(1.0, br + 0.1))
		var orbs: Array = au["orbs"]
		for j in range(orbs.size()):
			var ob = orbs[j]
			if ob == null or not is_instance_valid(ob):
				continue
			var i: int = j / 2          # 每颗 = 彩色光 + 白芯两个节点
			var ang: float = el2 * TAU / 2.4 + TAU * float(i) / 3.0
			var r_m := 0.75
			(ob as Sprite3D).position = _wp(p, h * (0.55 + 0.35 * float(i))) + Vector3(cos(ang) * r_m, 0.0, sin(ang) * r_m * 0.6)
			if j % 2 == 0:
				_col(ob, STAT_COL[i], 0.9 + 0.1 * sin(el2 * 5.0 + float(i)))
			else:
				_col(ob, HOT, 0.8)
		var wisps: Array = au["wisps"]
		for i in range(wisps.size()):
			var w = wisps[i]
			if w == null or not is_instance_valid(w):
				continue
			var ph: float = fposmod(el2 / 1.6 + float(i) / 3.0, 1.0)
			var side: float = -1.0 if i % 2 == 0 else 1.0
			(w as Sprite3D).position = _wp(p, ph * 1.0) + Vector3(side * (0.42 + 0.1 * float(i)), 0.0, 0.0)
			(w as Sprite3D).frame = int(el2 * 10.0 + float(i)) % 4
			_col(w, MAIN, 0.95 * sin(PI * ph))
		keep_a.append(au)
	_auras = keep_a
	## 一次性的层
	var keep: Array = []
	for f in _fx:
		var n2 = f["node"]
		if n2 == null or not is_instance_valid(n2):
			continue
		var s: Sprite3D = n2
		var el3: float = t - float(f["t0"]) - float(f.get("dl", 0.0))
		if el3 < 0.0:
			s.visible = false
			keep.append(f)
			continue
		s.visible = true
		var done := false
		match str(f["kind"]):
			"splash":   # ⑤⑲ 0.1 秒铺满, 0.15 起溶掉, 0.6 秒没
				var k2: float = clampf(el3 / 0.1, 0.0, 1.0)
				s.scale = Vector3.ONE * (0.4 + 0.6 * (1.0 - pow(1.0 - k2, 3.0)))
				s.rotation.y = float(f.get("yaw", 0.0))
				var fa: float = 1.0 - clampf((el3 - 0.15) / 0.45, 0.0, 1.0)
				_col(s, MAIN.lerp(DEEP, clampf((el3 - 0.1) / 0.4, 0.0, 1.0)), fa * 0.9)
				done = el3 >= 0.6
			"core":     # ⑥ 收口: 大 → 小
				var k3: float = clampf(el3 / 0.3, 0.0, 1.0)
				s.scale = Vector3.ONE * maxf(0.05, 1.0 - k3)
				_col(s, HOT, 1.0 - k3 * 0.3)
				done = el3 >= 0.3
			"core2":
				var k4: float = clampf(el3 / 0.22, 0.0, 1.0)
				s.scale = Vector3.ONE * (1.0 - k4 * 0.9)
				_col(s, HOT, 1.0 - k4)
				done = el3 >= 0.22
			"spark":    # ⑥ 小光点往上飞走
				var k5: float = clampf((el3 - 0.08) / 0.45, 0.0, 1.0)
				s.position = _wp(Vector2(f["p"]), 0.8 + 4.5 * k5 * k5)
				_col(s, HOT, 1.0 - k5)
				done = el3 >= 0.53
			"smoke":    # ⑦ 暗紫烟往上升、变大、变淡
				var k6: float = clampf(el3 / 0.8, 0.0, 1.0)
				s.position = _wp(Vector2(f["p"]), 0.3 + float(f["vy"]) * el3)
				s.scale = Vector3.ONE * (0.7 + 0.9 * k6)
				_col(s, SMOKE, 0.85 * (1.0 - k6) * minf(1.0, el3 / 0.06))
				done = el3 >= 0.8
			"land_flash", "drain":   # ⑨ / 抽魂起点闪
				var k7: float = clampf(el3 / 0.35, 0.0, 1.0)
				_col(s, HOT if str(f["kind"]) == "land_flash" else MAG, 1.0 - k7)
				done = el3 >= 0.35
			"land_ring", "absorb_ring":   # ⑨⑪⑲ 细环外扩
				var big: bool = bool(f.get("big", false))
				var k8: float = clampf(el3 / (0.5 if big else 0.4), 0.0, 1.0)
				s.scale = Vector3.ONE * (0.6 + (3.4 if big else 2.2) * (1.0 - pow(1.0 - k8, 2.0)))
				_col(s, MAIN.lerp(DEEP, k8), 1.0 - k8)
				done = k8 >= 1.0
			"absorb_flash", "flash":   # ⑪⑳ 强闪
				var k9: float = clampf(el3 / 0.25, 0.0, 1.0)
				s.scale = Vector3.ONE * (0.7 + 0.5 * k9)
				_col(s, HOT, 1.0 - k9 * k9)
				done = el3 >= 0.25
			"mask":     # ⑯ 面具门: 0.05 秒闪出, 0.1 秒碎(⑰)
				var k10: float = clampf(el3 / 0.05, 0.0, 1.0)
				s.scale = Vector3.ONE * (1.25 - 0.25 * k10)
				s.position = _wp(Vector2(f["p"]), MASK_H) + Vector3(sin(el3 * 90.0) * 0.04, 0.0, 0.0)
				_col(s, MAIN.lerp(HOT, 0.3), k10)
				if el3 >= 0.1 and not bool(f["shattered"]):
					f["shattered"] = true
					_shatter(Vector2(f["p"]))
				done = el3 >= 0.1
			"mask_crack":
				_col(s, HOT, clampf(el3 / 0.08, 0.0, 1.0))
				s.position = _wp(Vector2(f["p"]), MASK_H) + Vector3(sin(el3 * 90.0) * 0.04, 0.0, 0.01)
				done = el3 >= 0.1
			"shard":    # ⑰ 碎片按速度 + 重力飞, 边飞边淡
				var vel: Vector3 = f["vel"]
				s.position = (f["p0"] as Vector3) + vel * el3 + Vector3(0.0, -4.9 * el3 * el3, 0.0)
				s.flip_v = int(el3 * 12.0) % 2 == 1
				_col(s, HOT.lerp(MAIN, clampf(el3 / 0.3, 0.0, 1.0)), 1.0 - clampf((el3 - 0.45) / 0.45, 0.0, 1.0))
				done = el3 >= 0.9 or s.position.y < 0.0
			"beam":     # ⑱ 砸落光柱: 先亮后收细
				var k11: float = clampf(el3 / 0.4, 0.0, 1.0)
				s.position = _wp(Vector2(f["p"]), 0.0)
				s.scale = Vector3(maxf(0.05, 1.6 * (1.0 - k11)), 1.0, 1.0)
				_col(s, HOT.lerp(MAIN, k11), 1.0 - k11 * 0.4)
				done = el3 >= 0.4
		if done:
			s.queue_free()
			continue
		keep.append(f)
	_fx = keep


func clear_all() -> void:
	for g in _grabs:
		for k in g["nd"]:
			_free(g["nd"][k])
	_grabs.clear()
	for o in _orbs:
		for x in [o["node"], o["core"]] + (o["trail"] as Array):
			_free(x)
	_orbs.clear()
	for au in _auras:
		for x in [au["swirl"], au["shell"], au["core"]] + (au["orbs"] as Array) + (au["wisps"] as Array):
			_free(x)
	_auras.clear()
	for f in _fx:
		_free(f["node"])
	_fx.clear()
