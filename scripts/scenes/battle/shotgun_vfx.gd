class_name ShotgunVfx
extends RefCounted
## 053 喇叭枪特效(11-28 逐件审重做)。用户看了现状录像:「做」。
## 分层设计表: docs/studies/20261128-喇叭枪-分层设计表.md · 参考研究(只学分层与节奏): docs/studies/20261128-格雷福斯霰弹普攻-参考研究.md
## 九层: ① 枪口核心星闪 ② V 字枪口焰(2 格交替) ③ 枪口硝烟 ④ 弹壳(Aseprite 逐像素 6 格翻滚)
##       ⑤ 弹道线(每颗 = 亮头 + 渐隐尾, 头节点由弹道系统按步移动 ⇒ 判定不变) ⑥ 烟迹 ⑦ 命中火花 ⑧ 满梭重击 ⑨ 眩晕(沿用)
## ★全部按游戏钟(battle._t)由渲染步 tick() 推进, 不挂 tween; 随机用本次齐射自己的种子, 不碰对局随机流。
const TD := "res://assets/sprites/vfx/gunfx/"
const SHELL_TEX := "res://assets/sprites/vfx/gun-shell.png"
const H := 1.0               # 枪口 / 弹道离地高度(米), 与弹道系统的弹体高度一致
const TRACER_MAX_M := 1.3    # 弹道尾最长
const WARM := Color(1.0, 0.82, 0.42)
const HOT := Color(1.0, 0.96, 0.82)

var battle
var _fx: Array = []
var _pel: Array = []         # {head, start3, last3, yaw, tracer, hj, len, trail}
var _pn := 0                 # 弹珠流水号(每颗的打散种子)


func _init(b) -> void:
	battle = b


func _ok() -> bool:
	return battle != null and is_instance_valid(battle._world)


static func _yaw(dir: Vector2) -> float:
	return -atan2(dir.y, dir.x)


func _spr(name: String, nf: int, pos3: Vector3, h_m: float, flat: bool, add: bool, col: Color, yaw: float = 0.0) -> Sprite3D:
	var path := name if name.begins_with("res://") else TD + name
	if not ResourceLoader.exists(path):
		return null
	var t: Texture2D = load(path)
	var s := Sprite3D.new()
	s.texture = t
	s.hframes = nf
	s.shaded = false
	s.transparent = true
	s.pixel_size = h_m / float(t.get_height())
	s.position = pos3
	if flat:
		s.axis = Vector3.AXIS_Y
		s.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		s.rotation.y = yaw
	else:
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if path == SHELL_TEX else BaseMaterial3D.TEXTURE_FILTER_LINEAR
	if add:
		var m := StandardMaterial3D.new()
		m.albedo_texture = t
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
	battle._world.add_child(s)
	return s


func _alpha(s: Sprite3D, a: float) -> void:
	if s.material_override is StandardMaterial3D:
		var m: StandardMaterial3D = s.material_override
		m.albedo_color = Color(m.albedo_color.r, m.albedo_color.g, m.albedo_color.b, clampf(a, 0.0, 1.0))
	else:
		s.modulate.a = clampf(a, 0.0, 1.0)


func _add(kind: String, node: Node, extra: Dictionary) -> void:
	if node == null:
		return
	var f := {"kind": kind, "node": node, "t0": battle._t}
	f.merge(extra)
	_fx.append(f)


# ════════════════════════════ 入口 ════════════════════════════

## 开枪: ① 星闪 ② 枪口焰 ③ 硝烟 ④ 弹壳 + 枪口地面一圈尘
func blast(u: Dictionary, dir: Vector2) -> void:
	if not _ok():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(u["pos"].x * 37.0) ^ int(u["pos"].y * 101.0) ^ int(battle._t * 1000.0)
	var mz: Vector2 = Vector2(u["pos"]) + dir * 26.0
	var yaw: float = _yaw(dir)
	_add("star", _spr("star.png", 1, battle._world_pos(mz, H), 1.0, false, true, HOT), {"sz": 1.7, "life": 0.11})
	var cone := _spr("cone.png", 2, battle._world_pos(mz, H), 1.0, true, true, WARM, yaw)
	if cone != null:
		cone.offset = Vector2(32.0, 0.0)   # 枪口在贴图左边缘
		_add("cone", cone, {"life": 0.13})
	_add("dust", _spr("ring.png", 1, battle._world_pos(mz, 0.06), 1.0, true, true, Color(0.95, 0.8, 0.55), yaw), {"life": 0.3})
	for i in range(4):
		var p := _spr("puff.png", 1, battle._world_pos(mz, H), 1.0, false, false, Color(0.62, 0.58, 0.52, 0.0))
		var drift := Vector3(dir.x, 0.0, dir.y) * rng.randf_range(0.5, 1.1) + Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.15, 0.4), rng.randf_range(-0.2, 0.2))
		_add("puff", p, {"p0": battle._world_pos(mz, H), "v": drift, "delay": 0.03 + 0.04 * float(i), "life": 0.75, "sz": rng.randf_range(0.6, 0.9)})
	var perp := Vector2(-dir.y, dir.x) * (1.0 if rng.randf() < 0.5 else -1.0)
	var sh := _spr(SHELL_TEX, 6, battle._world_pos(Vector2(u["pos"]), H * 0.9), 0.26, false, false, Color.WHITE)
	_add("shell", sh, {"p0": battle._world_pos(Vector2(u["pos"]), H * 0.9), "v": Vector3(perp.x - dir.x * 0.4, 3.0, perp.y - dir.y * 0.4) * Vector3(1.4, 1.0, 1.4), "life": 0.7})


## ⑤ 一颗弹珠的头节点(交给弹道系统按步移动 ⇒ 判定不变), 同时登记它的尾巴
func pellet(u: Dictionary, dir: Vector2) -> Sprite3D:
	if not _ok():
		return null
	var mz: Vector2 = Vector2(u["pos"]) + dir * 26.0
	_pn += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = int(battle._t * 1000.0) * 131 + _pn * 7919
	## 每颗各自的离地高度 / 尾长 / 亮度: 18 颗同速同距, 不打散就叠成一道整齐的白弧(第一版录像就是这样, 像梳子)
	var hj: float = rng.randf_range(-0.22, 0.22)
	var head := _spr("glow.png", 1, battle._world_pos(Vector2(u["pos"]), H), 0.1, false, true, Color(1.0, 0.9, 0.6, 0.5))
	var tr := _spr("tracer.png", 1, battle._world_pos(mz, H + hj), 0.2, true, true, Color(1.0, 0.72, 0.3, rng.randf_range(0.55, 1.0)), _yaw(dir))
	if tr != null:
		tr.scale = Vector3(0.001, 1.0, 1.0)
	_pel.append({"head": head.get_instance_id() if head != null else 0, "start3": battle._world_pos(mz, H + hj), "last3": battle._world_pos(mz, H + hj),
		"yaw": _yaw(dir), "tracer": tr, "dir": dir, "hj": hj, "len": rng.randf_range(0.6, TRACER_MAX_M), "trail": _pn % 3 == 0})
	return head


## ⑦ 一颗打中: 小白闪 + 三根火花顺弹道溅
func hit(pos2d: Vector2, dir: Vector2) -> void:
	if not _ok():
		return
	var c3: Vector3 = battle._world_pos(pos2d - dir * 14.0, H)
	_add("star", _spr("star.png", 1, c3, 1.0, false, true, HOT), {"sz": 0.7, "life": 0.1})
	var base_yaw: float = _yaw(dir)
	for k in range(3):
		var off: float = [-0.55, 0.0, 0.6][k]
		var back: float = 1.0 if k != 1 else -1.0   # 两根往前溅, 一根往回弹
		var sp := _spr("spark.png", 1, c3, 0.09, true, true, Color(1.0, 0.7, 0.3, 1.0), base_yaw + off)
		var d := Vector2(dir.x, dir.y).rotated(-off) * back
		_add("spark", sp, {"p0": c3, "v": Vector3(d.x, 0.15, d.y) * 3.0, "life": 0.22})


## ⑧ 满梭重击: 吃到第 SHOTGUN_STUN_HITS 颗那一下
func slam(o: Dictionary) -> void:
	if not _ok():
		return
	var c3: Vector3 = battle._world_pos(Vector2(o["pos"]), H)
	_add("star", _spr("star.png", 1, c3, 1.0, false, true, HOT), {"sz": 2.8, "life": 0.2})
	_add("slam_ring", _spr("ring.png", 1, battle._world_pos(Vector2(o["pos"]), 0.06), 1.0, true, true, WARM), {"life": 0.35})
	battle._shake(0.08)


# ════════════════════════════ 每帧(渲染步) ════════════════════════════

func tick() -> void:
	if _fx.is_empty() and _pel.is_empty():
		return
	if not _ok():
		_fx.clear()
		_pel.clear()
		return
	_tick_pellets()
	var keep: Array = []
	for f in _fx:
		var n = f["node"]
		if n == null or not is_instance_valid(n):
			continue
		var el: float = battle._t - float(f["t0"])
		if _step(f, n, el):
			keep.append(f)
		else:
			(n as Node).queue_free()
	_fx = keep


func _tick_pellets() -> void:
	var keep: Array = []
	for p in _pel:
		var tr = p["tracer"]
		var head = instance_from_id(int(p["head"])) if int(p["head"]) != 0 else null
		if head != null and is_instance_valid(head):
			p["last3"] = (head as Node3D).position + Vector3(0.0, float(p["hj"]), 0.0)
		var s3: Vector3 = p["start3"]
		var e3: Vector3 = p["last3"]
		var flight: float = Vector2(e3.x - s3.x, e3.z - s3.z).length()
		var alive: bool = head != null and is_instance_valid(head)
		if tr != null and is_instance_valid(tr):
			if alive:
				var ln: float = minf(flight, float(p["len"]))
				var dir3 := Vector3(e3.x - s3.x, 0.0, e3.z - s3.z).normalized() if flight > 0.001 else Vector3.ZERO
				(tr as Sprite3D).position = e3 - dir3 * (ln * 0.5)
				var tw_m: float = float((tr as Sprite3D).texture.get_width()) * (tr as Sprite3D).pixel_size
				(tr as Sprite3D).scale = Vector3(maxf(0.001, ln / tw_m), 1.0, 1.0)
				keep.append(p)
				continue
			(tr as Node).queue_free()
		## ⑥ 弹珠没了(打中 / 飞满) ⇒ 从枪口到最后位置留一条烟迹
		if flight > 0.2 and bool(p["trail"]):   # 只留三分之一的烟迹(全留就是一把白线)
			var mid: Vector3 = (s3 + e3) * 0.5
			var st := _spr("smoke-trail.png", 1, mid, 0.22, true, false, Color(0.72, 0.68, 0.62, 0.0), float(p["yaw"]))
			if st != null:
				var tw2: float = float(st.texture.get_width()) * st.pixel_size
				st.scale = Vector3(flight / tw2, 1.0, 1.0)
				_add("trail", st, {"life": 0.4})
	_pel = keep


func _step(f: Dictionary, n, el: float) -> bool:
	var life: float = float(f.get("life", 1.0))
	var q: float = el / life
	match String(f["kind"]):
		"star":
			(n as Sprite3D).scale = Vector3.ONE * float(f["sz"]) * lerpf(0.6, 1.15, clampf(q * 3.0, 0.0, 1.0))
			_alpha(n, 1.0 if q < 0.3 else 1.0 - (q - 0.3) / 0.7)
			return q < 1.0
		"cone":
			(n as Sprite3D).frame = int(el * 40.0) % 2
			(n as Sprite3D).scale = Vector3.ONE * lerpf(1.2, 2.2, clampf(q * 2.5, 0.0, 1.0))
			_alpha(n, 1.0 if q < 0.35 else 1.0 - (q - 0.35) / 0.65)
			return q < 1.0
		"dust":
			(n as Sprite3D).scale = Vector3.ONE * lerpf(0.4, 1.6, 1.0 - pow(1.0 - clampf(q, 0.0, 1.0), 3.0))
			_alpha(n, 0.55 * (1.0 - q))
			return q < 1.0
		"puff":
			var d: float = float(f["delay"])
			if el < d:
				return true
			var qq: float = (el - d) / life
			var v: Vector3 = f["v"]
			(n as Sprite3D).position = Vector3(f["p0"]) + v * (1.0 - pow(1.0 - clampf(qq, 0.0, 1.0), 2.0))
			(n as Sprite3D).scale = Vector3.ONE * float(f["sz"]) * lerpf(0.6, 1.6, qq)
			_alpha(n, 0.5 * sin(PI * clampf(qq, 0.0, 1.0)))
			return qq < 1.0
		"shell":
			var v2: Vector3 = f["v"]
			var p0: Vector3 = f["p0"]
			var y: float = maxf(0.05, p0.y + v2.y * el - 9.0 * el * el)
			(n as Sprite3D).position = Vector3(p0.x + v2.x * el * 0.35, y, p0.z + v2.z * el * 0.35)
			(n as Sprite3D).frame = int(el * 24.0) % 6
			_alpha(n, 1.0 if q < 0.7 else 1.0 - (q - 0.7) / 0.3)
			return q < 1.0
		"spark":
			var v3: Vector3 = f["v"]
			(n as Sprite3D).position = Vector3(f["p0"]) + v3 * el
			(n as Sprite3D).scale = Vector3(lerpf(1.6, 0.6, q), 1.0, 1.0)
			_alpha(n, 1.0 - q)
			return q < 1.0
		"trail":
			(n as Sprite3D).scale.z = lerpf(1.0, 2.2, q)
			_alpha(n, 0.32 * (1.0 - q))
			return q < 1.0
		"slam_ring":
			(n as Sprite3D).scale = Vector3.ONE * lerpf(0.6, 2.8, 1.0 - pow(1.0 - clampf(q, 0.0, 1.0), 3.0))
			_alpha(n, 0.9 * (1.0 - q))
			return q < 1.0
	return false
