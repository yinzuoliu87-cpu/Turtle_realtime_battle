class_name HalberdVfx
extends RefCounted
## 141 长戟横扫特效(11-29 逐件审重做)。用户 11-28 看了现状录像:「特效到时候安排重做吧」。
## 分层设计表: docs/studies/20261129-长戟-分层设计表.md · 参考研究(只学分层与节奏): docs/studies/20261129-赵信横扫-参考研究.md
## 八层: ① 地面扫痕(贴地扇形, 着色器) ② 撕裂带主体(扇形网格 + 撕裂贴图, 从内缘往外溶解) ③ 前缘亮线(同网格外缘, 先灭)
##       ④ 戟尖轨迹细弧(窄环网格, 多留一会儿, 从起手那头断) ⑤ 戟尖光点(沿外缘跑) ⑥ 命中星形碎片闪(每个挨打的单位一个)
##       ⑦ 命中放射短线 ⑧ 飞散小光点(顺扫的方向甩出去)
## ★扇形的角度 / 半径 = 判定(120°、半径 = 攻击射程, 近战再加): 由 EqSpearBatch._halberd 原样传进来, 这里只画。
## ★全部按游戏钟(battle._t)由渲染步 tick() 推进, 不挂 tween; 随机用本次横扫自己的种子, 不碰对局随机流。
const TD := "res://assets/sprites/vfx/halbfx/"
const SWEEP_SHADER: Shader = preload("res://assets/shaders/halb_sweep.gdshader")
const SWEEP_SP := ["prog", "flip", "dis", "rim", "fade"]
const ARC_SHADER: Shader = preload("res://assets/shaders/halb_arc.gdshader")
const ARC_SP := ["prog", "tail", "flip", "fade"]
const SCUFF_SHADER: Shader = preload("res://assets/shaders/halb_scuff.gdshader")
const SCUFF_SP := ["prog", "flip", "fade"]

const ARC := TAU / 3.0      # 120°, 与 EqSpearBatch.HALB_ARC(cos 60°)一致
const SW := 0.09            # 锋扫过整段弧用多久(判定是同一帧结算的, 扫得快才对得上命中)
const H_BODY := 0.62        # 撕裂带离地高度(米), 约在兵器高度
const LIFE_BODY := 0.34
const LIFE_ARC := 0.46
const LIFE_SCUFF := 0.6
const STEEL := Color(0.50, 0.62, 0.82)   # 主体普通混合半透明钢蓝; 亮只留给外缘和锋头(第一版加法混合在浅地面上像一整张白纸)
const HOT := Color(1.0, 0.98, 0.92)

var battle
var _fx: Array = []
var _sides: Array = []      # {id, n} 每个携带者扫了几次 ⇒ 左右交替


func _init(b) -> void:
	battle = b


func _ok() -> bool:
	return battle != null and is_instance_valid(battle._world)


func _spr(name: String, pos3: Vector3, h_m: float, flat: bool, col: Color, yaw: float = 0.0) -> Sprite3D:
	var path := TD + name
	if not ResourceLoader.exists(path):
		return null
	var t: Texture2D = load(path)
	var s := Sprite3D.new()
	s.texture = t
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
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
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
	battle._world.add_child(s)
	return s


func _alpha(s: Sprite3D, a: float) -> void:
	var m: StandardMaterial3D = s.material_override
	m.albedo_color = Color(m.albedo_color.r, m.albedo_color.g, m.albedo_color.b, clampf(a, 0.0, 1.0))


func _add(kind: String, node: Node, extra: Dictionary) -> void:
	if node == null:
		return
	var f := {"kind": kind, "node": node, "t0": battle._t}
	f.merge(extra)
	_fx.append(f)


## 2D 方向 dir 转 a 弧度(与 gen_fan 本地角同向: 网格绕 Y 转 yaw_of(dir) 后, 本地角 a 落在 2D 的 dir 转 +a)
static func _rot(dir: Vector2, a: float) -> Vector2:
	return Vector2(dir.x * cos(a) - dir.y * sin(a), dir.x * sin(a) + dir.y * cos(a))


## 这个携带者这次往哪边扫(左右交替, 像来回抡)
func _next_flip(u: Dictionary) -> bool:
	var id := str(u.get("id", ""))
	for e in _sides:
		if e["id"] == id:
			e["n"] = int(e["n"]) + 1
			return int(e["n"]) % 2 == 1
	if _sides.size() > 64:
		_sides.clear()
	_sides.append({"id": id, "n": 0})
	return false


## 沿扫的方向 0→1 的位置 k 对应的本地角
static func _ang_at(k: float, flip: bool) -> float:
	var x: float = (1.0 - k) if flip else k
	return lerpf(-ARC * 0.5, ARC * 0.5, x)


# ════════════════════════════ 入口 ════════════════════════════

## u = 携带者, fdir = 朝向(判定用的同一个), rng = 判定半径(码), hits = 挨打单位的位置(只读拷贝)
func play(u: Dictionary, fdir: Vector2, rng: float, hits: Array) -> void:
	if not _ok():
		return
	var org: Vector2 = Vector2(u["pos"])
	var r_m: float = rng * float(battle.WS)
	var flip: bool = _next_flip(u)
	var fl: float = 1.0 if flip else 0.0
	var yaw: float = Cent3dVfx.yaw_of(fdir)
	var rs := RandomNumberGenerator.new()
	rs.seed = int(org.x * 37.0) ^ int(org.y * 101.0) ^ int(battle._t * 1000.0)
	## ① 地面扫痕
	var sc := Cent3dVfx.node(battle._world, Cent3dVfx.gen_fan(r_m * 0.18, r_m, ARC, 0.0, 40, 6), SCUFF_SHADER, SCUFF_SP,
		{"prog": 0.0, "flip": fl, "fade": 1.0, "tex_scuff": load(TD + "scuff.png")}, 0)
	sc.position = battle._world_pos(org, 0.04)
	sc.rotation.y = yaw
	_add("scuff", sc, {})
	## ②③ 撕裂带主体 + 前缘亮线
	var body := Cent3dVfx.node(battle._world, Cent3dVfx.gen_fan(r_m * 0.12, r_m, ARC, 0.0, 48, 10), SWEEP_SHADER, SWEEP_SP,
		{"prog": 0.0, "flip": fl, "dis": 0.0, "rim": 1.0, "fade": 1.0, "col_body": Vector3(STEEL.r, STEEL.g, STEEL.b),
		 "tex_ribbon": load(TD + "ribbon.png"), "tex_noise": load(TD + "noise.png")}, 11)
	body.position = battle._world_pos(org, H_BODY)
	body.rotation.y = yaw
	_add("body", body, {})
	## ④ 戟尖轨迹细弧(外缘稍外一点、稍高一点)
	var arc := Cent3dVfx.node(battle._world, Cent3dVfx.gen_fan(r_m * 0.995, r_m * 1.012, ARC * 1.04, 0.0, 64, 1), ARC_SHADER, ARC_SP,
		{"prog": 0.0, "tail": 0.0, "flip": fl, "fade": 1.0}, 12)
	arc.position = battle._world_pos(org, H_BODY + 0.08)
	arc.rotation.y = yaw
	_add("arc", arc, {})
	## ⑤ 戟尖光点(沿外缘跑)
	_add("tip", _spr("mote.png", battle._world_pos(org + _rot(fdir, _ang_at(0.0, flip)) * rng, H_BODY), 1.0, false, HOT), {"org": org, "dir": fdir, "r": rng, "flip": flip})
	## ⑧ 飞散小光点: 锋扫到哪甩到哪, 顺扫的方向(切向) + 往外
	for i in range(9):
		var k: float = (float(i) + rs.randf_range(0.1, 0.9)) / 9.0
		var a: float = _ang_at(k, flip)
		var rad: Vector2 = _rot(fdir, a)
		var tang: Vector2 = Vector2(-rad.y, rad.x) * (-1.0 if flip else 1.0)
		var p0: Vector2 = org + rad * rng * rs.randf_range(0.75, 1.0)
		var v: Vector2 = (tang * rs.randf_range(1.6, 3.2) + rad * rs.randf_range(0.4, 1.2))
		var m := _spr("mote.png", battle._world_pos(p0, H_BODY), 1.0, false, Color(0.78, 0.88, 1.0, 0.0))
		_add("mote", m, {"p0": battle._world_pos(p0, H_BODY + rs.randf_range(-0.15, 0.25)), "v": Vector3(v.x, rs.randf_range(0.3, 1.1), v.y),
			"delay": k * SW, "life": rs.randf_range(0.26, 0.4), "sz": rs.randf_range(0.14, 0.24)})
	## ⑥⑦ 命中: 锋扫到那个单位的角度时才闪(整段 ≤ SW 秒)
	for hp in hits:
		var rel: Vector2 = Vector2(hp) - org
		var k2: float = 0.0
		if rel.length() > 1.0:
			var ang: float = atan2(fdir.x * rel.y - fdir.y * rel.x, fdir.dot(rel))
			var x: float = clampf((ang + ARC * 0.5) / ARC, 0.0, 1.0)
			k2 = (1.0 - x) if flip else x
		_hit(Vector2(hp), rel.normalized() if rel.length() > 1.0 else fdir, k2 * SW, rs)


func _hit(pos: Vector2, _out: Vector2, delay: float, rs: RandomNumberGenerator) -> void:
	var c3: Vector3 = battle._world_pos(pos, 0.75)
	var sh := _spr("shard.png", c3, 1.0, false, Color(1.0, 0.97, 0.9, 0.0))
	if sh != null:
		sh.flip_h = rs.randf() < 0.5
		sh.flip_v = rs.randf() < 0.5
		_add("shard", sh, {"delay": delay, "life": 0.2})
	var base: float = rs.randf_range(0.0, TAU)
	for j in range(6):
		var a: float = base + float(j) / 6.0 * TAU + rs.randf_range(-0.25, 0.25)
		var d := Vector2(cos(a), sin(a))
		var s := _spr("streak.png", c3, 0.12, true, Color(1.0, 0.95, 0.82, 0.0), Cent3dVfx.yaw_of(d))
		_add("ray", s, {"c3": c3, "d": Vector3(d.x, 0.0, d.y), "delay": delay, "life": rs.randf_range(0.14, 0.2), "len": rs.randf_range(0.6, 1.0)})


# ════════════════════════════ 推进 ════════════════════════════

func tick() -> void:
	if _fx.is_empty():
		return
	if not _ok():
		_fx.clear()
		return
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


## 返回 false = 这一层演完了, 收掉
func _step(f: Dictionary, n, el: float) -> bool:
	match String(f["kind"]):
		"scuff":
			var mt: ShaderMaterial = (n as MeshInstance3D).material_override
			mt.set_shader_parameter("prog", clampf(el / SW, 0.0, 1.0))
			mt.set_shader_parameter("fade", 1.0 - clampf((el - 0.22) / (LIFE_SCUFF - 0.22), 0.0, 1.0))
			return el < LIFE_SCUFF
		"body":
			var mt: ShaderMaterial = (n as MeshInstance3D).material_override
			mt.set_shader_parameter("prog", el / SW)                                   # 扫完继续涨 ⇒ 拖尾整体变暗
			mt.set_shader_parameter("rim", 1.0 - clampf((el - 0.05) / 0.12, 0.0, 1.0))
			mt.set_shader_parameter("dis", clampf((el - 0.1) / (LIFE_BODY - 0.1), 0.0, 1.0))
			return el < LIFE_BODY
		"arc":
			var mt: ShaderMaterial = (n as MeshInstance3D).material_override
			mt.set_shader_parameter("prog", clampf(el / SW, 0.0, 1.0))
			mt.set_shader_parameter("tail", clampf((el - 0.12) / (LIFE_ARC - 0.12), 0.0, 1.0) * 1.2)
			return el < LIFE_ARC
		"tip":
			var k: float = clampf(el / SW, 0.0, 1.0)
			var d2: Vector2 = _rot(Vector2(f["dir"]), _ang_at(k, bool(f["flip"])))
			n.position = battle._world_pos(Vector2(f["org"]) + d2 * float(f["r"]), H_BODY)
			var a: float = 1.0 if el < SW else 1.0 - clampf((el - SW) / 0.08, 0.0, 1.0)
			n.scale = Vector3.ONE * (0.9 + 0.3 * sin(el * 90.0))
			_alpha(n, a)
			return el < SW + 0.08
		"mote":
			var e2: float = el - float(f["delay"])
			if e2 < 0.0:
				return true
			var life: float = float(f["life"])
			var q: float = e2 / life
			var trav: float = (1.0 - exp(-e2 * 6.0)) / 6.0                                   # 带阻力
			var v3: Vector3 = f["v"]
			n.position = Vector3(f["p0"]) + Vector3(v3.x, 0.0, v3.z) * trav + Vector3.UP * (v3.y * trav - 1.2 * e2 * e2)
			n.scale = Vector3.ONE * float(f["sz"]) * (1.0 - q * 0.5)
			_alpha(n, (1.0 - q) * 0.95)
			return e2 < life
		"shard":
			var e2: float = el - float(f["delay"])
			if e2 < 0.0:
				return true
			var q: float = e2 / float(f["life"])
			n.scale = Vector3.ONE * lerpf(0.55, 1.25, 1.0 - pow(1.0 - minf(q * 2.5, 1.0), 2.0))
			_alpha(n, 1.0 if q < 0.35 else 1.0 - (q - 0.35) / 0.65)
			return q < 1.0
		"ray":
			var e2: float = el - float(f["delay"])
			if e2 < 0.0:
				return true
			var q: float = e2 / float(f["life"])
			var d3: Vector3 = f["d"]
			n.position = Vector3(f["c3"]) + d3 * (0.25 + 0.55 * q) * float(f["len"])
			n.scale = Vector3(float(f["len"]) * (1.0 - q * 0.6), 1.0, 1.0)
			_alpha(n, 1.0 - q)
			return q < 1.0
	return false


func clear_all() -> void:
	for f in _fx:
		var n = f["node"]
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	_fx.clear()
