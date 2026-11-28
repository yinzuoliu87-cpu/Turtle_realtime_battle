class_name FrostFissureVfx
extends RefCounted
## 029 寒冰法杖冰道演出(第三版, 11-28 逐件审)。用户:「你没有作为设计师的角度去分层去设计」。
## 分层设计表: docs/studies/20261128-寒冰法杖冰道-分段表.md · 参考研究(只学分层与主次): docs/studies/20261128-布隆大招冰川裂隙-参考研究.md
## 十层: ① 落点压暗 ② 砸地星闪 ③ 落点冲击环 ④ 冰面(着色器: 冰纹 / 亮边 / 锋线 / 侵蚀融化) ⑤ 推进锋光团 + 锋下小冲击环
##       ⑥ 落点大冰簇(7 根 3D 冰柱) ⑦ 沿路冰柱(3D, 一大一小、左右错开、锋到才顶出) ⑧ 冰碎飞溅(Aseprite 逐像素图集)
##       ⑨ 冰雾 ⑩ 命中冰封(沿用 IceSystem 原有)
## ★全部按游戏钟(battle._t)由 tick() 推进, 不挂 tween; 着色器参数挂 stream_shader_params、网格挂 VfxTex.tag ⇒ 逐帧直播看得见。
## ★随机用本次冰道自己的种子(起点坐标), 不碰对局随机流。判定 / 数值不在这里, 一个都不动。
const SRC := "res://scripts/scenes/battle/frost_fissure_vfx.gd"
const CRYSTAL_SHADER: Shader = preload("res://assets/shaders/frost_crystal.gdshader")
const CRYSTAL_SP := ["dis", "flash"]
const BAND_SHADER: Shader = preload("res://assets/shaders/frost_band.gdshader")
const BAND_SP := ["prog", "melt", "fade", "t"]
const TD := "res://assets/sprites/vfx/frost/"
const SHARDS_TEX := "res://assets/sprites/vfx/frost-shards.png"

const HOLD := 2.0          # 冰面推完后留多久
const MELT := 0.6          # 冰面融化用多久
const CL_GROW := 0.18      # 冰柱顶出用多久(含冲过头回弹)
const CL_BREAK := 0.32     # 冰柱侵蚀碎掉用多久
const PATH_STEP := 45.0    # 沿路每多少码一组冰柱

var battle
var _fx: Array = []        # {kind, node, t0, ...}


func _init(b) -> void:
	battle = b


# ════════════════════════════ 网格(纯函数, 录流按出处键重建) ════════════════════════════

## 一根多面冰柱: 底部不规则六边形 → 肩部收窄 → 偏心的尖; 每个三角面各自法线(切面分明)。UV.y = 高度比例。
static func gen_crystal(seed: int, h: float, r: float) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var n := 6
	var base: Array = []
	var sh: Array = []
	var sh_h: float = h * rng.randf_range(0.62, 0.78)
	for i in range(n):
		var a: float = TAU * float(i) / float(n) + rng.randf_range(-0.25, 0.25)
		var rr: float = r * rng.randf_range(0.78, 1.15)
		base.append(Vector3(cos(a) * rr, 0.0, sin(a) * rr))
		var rs: float = rr * rng.randf_range(0.62, 0.82)
		sh.append(Vector3(cos(a) * rs, sh_h * rng.randf_range(0.92, 1.06), sin(a) * rs))
	var tip := Vector3(rng.randf_range(-0.18, 0.18) * r, h, rng.randf_range(-0.18, 0.18) * r)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tris: Array = []
	for i in range(n):
		var j := (i + 1) % n
		tris.append([base[i], sh[i], sh[j]])
		tris.append([base[i], sh[j], base[j]])
		tris.append([sh[i], tip, sh[j]])
	for tri in tris:
		var a3: Vector3 = tri[0]
		var b3: Vector3 = tri[1]
		var c3: Vector3 = tri[2]
		var nrm: Vector3 = (b3 - a3).cross(c3 - a3).normalized()
		if nrm.dot((a3 + b3 + c3) / 3.0 - Vector3(0.0, h * 0.4, 0.0)) < 0.0:
			nrm = -nrm
			var tmp := b3
			b3 = c3
			c3 = tmp
		for v in [a3, b3, c3]:
			st.set_normal(nrm)
			st.set_uv(Vector2(atan2((v as Vector3).z, (v as Vector3).x) / TAU + 0.5, (v as Vector3).y / h))
			st.add_vertex(v)
	return VfxTex.tag(st.commit(), "gen_crystal", [seed, h, r], SRC)


## 冰面: 贴地长条, 本地 +X 沿推进(0 → len), Z 横向(±w)。UV.x 沿推进, UV.y 横向。
static func gen_band(len_m: float, w_m: float, nu: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(nu + 1):
		var u := float(i) / float(nu)
		for j in range(2):
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(u, float(j)))
			st.add_vertex(Vector3(u * len_m, 0.0, -w_m + 2.0 * w_m * float(j)))
	for i in range(nu):
		var a := i * 2
		for k in [a, a + 2, a + 1, a + 1, a + 2, a + 3]:
			st.add_index(k)
	return VfxTex.tag(st.commit(), "gen_band", [len_m, w_m, nu], SRC)


# ════════════════════════════ 工具 ════════════════════════════

func _ok() -> bool:
	return battle != null and is_instance_valid(battle._world)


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
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if nf > 1 else BaseMaterial3D.TEXTURE_FILTER_LINEAR
	if add:
		var m := StandardMaterial3D.new()
		m.albedo_texture = t
		m.albedo_color = col
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED if flat else BaseMaterial3D.BILLBOARD_ENABLED
		m.billboard_keep_scale = true
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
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


static func _back(x: float) -> float:   # 冲过头再回弹(easeOutBack)
	var c := 1.9
	var q := clampf(x, 0.0, 1.0) - 1.0
	return 1.0 + (c + 1.0) * q * q * q + c * q * q


func _add(kind: String, node: Node, extra: Dictionary) -> void:
	if node == null:
		return
	var f := {"kind": kind, "node": node, "t0": battle._t}
	f.merge(extra)
	_fx.append(f)


# ════════════════════════════ 入口 ════════════════════════════

func play(start: Vector2, dir: Vector2, reach: float, fdur: float, half_w: float) -> void:
	if not _ok():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(start.x * 131.0) ^ int(start.y * 977.0) ^ int(battle._t * 1000.0)
	var yaw: float = Cent3dVfx.yaw_of(dir)
	var perp: Vector2 = dir.orthogonal()
	var end_t: float = fdur + HOLD
	## ① 落点压暗
	_add("decal", _spr("scorch.png", 1, battle._world_pos(start, 0.035), 3.0, true, false, Color(0.04, 0.07, 0.14, 0.0), yaw),
		{"a": 0.65, "in": 0.08, "out0": end_t, "out1": end_t + MELT})
	## ② 砸地星闪
	_add("flash", _spr("flare.png", 1, battle._world_pos(start + dir * 30.0, 1.0), 1.0, false, true, Color(0.92, 0.98, 1.0, 1.0)), {})
	## ③ 落点冲击环
	_add("nova", _spr("nova.png", 1, battle._world_pos(start, 0.07), 1.0, true, true, Color(0.55, 0.85, 1.0, 1.0), yaw),
		{"r0": 0.5, "r1": 3.6, "life": 0.42})
	## ④ 冰面
	var len_m: float = reach * battle.WS
	var w_m: float = half_w * battle.WS
	var band := Cent3dVfx.node(battle._world, gen_band(len_m, w_m, 48), BAND_SHADER, BAND_SP,
		{"prog": 0.0, "melt": 0.0, "fade": 1.0, "t": 0.0, "len_m": len_m, "w_m": w_m,
		 "tex_ice": load(TD + "ice-crack.png"), "tex_noise": load(TD + "noise.png")}, 0)
	band.position = battle._world_pos(start, 0.05)
	band.rotation.y = yaw
	_add("band", band, {"fdur": fdur, "end": end_t})
	## ⑤ 推进锋光团 + 锋下小冲击环
	_add("front", _spr("glow.png", 1, battle._world_pos(start, 0.45), 1.0, false, true, Color(0.62, 0.9, 1.0, 0.95)),
		{"start": start, "dir": dir, "reach": reach, "fdur": fdur, "sz": 2.2})
	_add("front_ring", _spr("nova.png", 1, battle._world_pos(start, 0.08), 1.0, true, true, Color(0.5, 0.85, 1.0, 0.7), yaw),
		{"start": start, "dir": dir, "reach": reach, "fdur": fdur})
	## ⑥ 落点大冰簇: 7 根绕落点前方扇开, 向外斜
	var org: Vector2 = start + dir * 70.0
	for i in range(7):
		var a: float = (float(i) / 7.0) * TAU + rng.randf_range(-0.3, 0.3)
		var off: Vector2 = Vector2(cos(a), sin(a)) * rng.randf_range(10.0, 26.0)
		var h: float = rng.randf_range(1.7, 2.8) * (1.25 if i == 0 else 1.0)
		_crystal(org + off, off.normalized() if off.length() > 0.1 else dir, h, h * rng.randf_range(0.24, 0.3),
			0.0 + float(i) * 0.012, 1.0 + rng.randf_range(0.0, 0.15), rng.randf_range(0.25, 0.5), rng)
	## ⑦ 沿路冰柱: 每 PATH_STEP 码一组(一大一小、左右交替), 锋到才顶出
	var n_grp: int = int(reach / PATH_STEP)
	for g in range(1, n_grp + 1):
		var f: float = (float(g) * PATH_STEP) / reach
		var sgn: float = 1.0 if g % 2 == 0 else -1.0
		var t_in: float = f * fdur
		var lat1: float = sgn * half_w * rng.randf_range(0.05, 0.4)
		var p1: Vector2 = start + dir * (reach * f) + perp * lat1
		var h1: float = rng.randf_range(1.3, 1.9) * lerpf(1.0, 0.8, f)
		_crystal(p1, (perp * sgn + dir * 0.4).normalized(), h1, h1 * rng.randf_range(0.25, 0.3), t_in, t_in + 0.85, rng.randf_range(0.15, 0.35), rng)
		var p2: Vector2 = p1 + perp * (-sgn * rng.randf_range(28.0, 46.0)) + dir * rng.randf_range(-12.0, 12.0)
		var h2: float = h1 * rng.randf_range(0.45, 0.65)
		_crystal(p2, (perp * -sgn + dir * 0.3).normalized(), h2, h2 * 0.32, t_in + 0.03, t_in + 0.8, rng.randf_range(0.2, 0.4), rng)
		## ⑨ 冰雾: 锋经过处冒两团
		for k in range(2):
			var mp: Vector2 = start + dir * (reach * f) + perp * rng.randf_range(-half_w * 0.8, half_w * 0.8)
			_add("mist", _spr("smoke.png", 1, battle._world_pos(mp, 0.35), 1.0, false, false, Color(0.82, 0.93, 1.0, 0.0)),
				{"delay": t_in + rng.randf_range(0.0, 0.1), "sz": rng.randf_range(1.2, 1.8), "life": 0.9, "p": mp})


## 一根 3D 冰柱(⑥ / ⑦ 共用): lean_dir = 往哪边斜(地面方向), t_in = 几秒后顶出, t_out = 几秒后开始碎
func _crystal(p: Vector2, lean_dir: Vector2, h: float, r: float, t_in: float, t_out: float, tilt: float, rng: RandomNumberGenerator) -> void:
	var mi := Cent3dVfx.node(battle._world, gen_crystal(rng.randi_range(1, 99999), h, r), CRYSTAL_SHADER, CRYSTAL_SP,
		{"dis": 0.0, "flash": 0.0, "tex_noise": load(TD + "noise.png")}, 0)
	mi.position = battle._world_pos(p, -0.02)
	var axis := Vector3(lean_dir.y, 0.0, -lean_dir.x).normalized()   # 地面方向 → 绕水平轴倾倒
	if axis.length() < 0.5:
		axis = Vector3.RIGHT
	var spin := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
	mi.basis = Basis(axis, tilt) * spin
	mi.scale = Vector3(1.0, 0.001, 1.0)
	mi.visible = false
	_add("crystal", mi, {"tin": t_in, "tout": t_out, "p": p, "h": h, "base_basis": mi.basis, "broke": false, "seed": rng.randi()})


func _shards(p: Vector2, h0: float, n: int, seed: int, spd: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for k in range(n):
		var s := _spr(SHARDS_TEX, 8, battle._world_pos(p, h0), 0.42 * rng.randf_range(0.7, 1.2), false, false, Color.WHITE)
		if s == null:
			continue
		var a: float = rng.randf_range(0.0, TAU)
		var v := Vector3(cos(a) * rng.randf_range(1.0, 2.6), rng.randf_range(2.5, 4.5), sin(a) * rng.randf_range(1.0, 2.6)) * spd
		_add("shard", s, {"p0": s.position, "v": v, "fr0": rng.randi_range(0, 7), "life": rng.randf_range(0.5, 0.75)})


# ════════════════════════════ 每帧(渲染步) ════════════════════════════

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
		"decal":
			var a: float = float(f["a"])
			var k: float = clampf(el / float(f["in"]), 0.0, 1.0)
			if el > float(f["out0"]):
				k = 1.0 - clampf((el - float(f["out0"])) / (float(f["out1"]) - float(f["out0"])), 0.0, 1.0)
			_alpha(n, a * k)
			return el < float(f["out1"])
		"flash":
			var q: float = el / 0.26
			(n as Sprite3D).scale = Vector3.ONE * lerpf(2.0, 4.2, clampf(q * 3.0, 0.0, 1.0))
			_alpha(n, 1.0 if q < 0.25 else 1.0 - (q - 0.25) / 0.75)
			return q < 1.0
		"nova":
			var q2: float = el / float(f["life"])
			var e := 1.0 - pow(1.0 - clampf(q2, 0.0, 1.0), 3.0)
			(n as Sprite3D).scale = Vector3.ONE * lerpf(float(f["r0"]), float(f["r1"]), e)
			_alpha(n, 1.0 - q2)
			return q2 < 1.0
		"band":
			var mat: ShaderMaterial = (n as MeshInstance3D).material_override
			var fd: float = float(f["fdur"])
			mat.set_shader_parameter("prog", clampf(el / fd, 0.0, 1.0) * 1.02)
			mat.set_shader_parameter("t", el)
			var mq: float = clampf((el - float(f["end"])) / MELT, 0.0, 1.0)
			mat.set_shader_parameter("melt", mq * 1.05)
			return mq < 1.0
		"front":
			var fd2: float = float(f["fdur"])
			var q3: float = clampf(el / fd2, 0.0, 1.0)
			var pos: Vector2 = Vector2(f["start"]) + Vector2(f["dir"]) * (float(f["reach"]) * q3)
			(n as Sprite3D).position = battle._world_pos(pos, 0.45)
			(n as Sprite3D).scale = Vector3.ONE * float(f["sz"]) * (0.9 + 0.15 * sin(el * 40.0))
			_alpha(n, 0.95 if el < fd2 else 0.95 * (1.0 - (el - fd2) / 0.2))
			return el < fd2 + 0.2
		"front_ring":
			var fd3: float = float(f["fdur"])
			var q4: float = clampf(el / fd3, 0.0, 1.0)
			var pos2: Vector2 = Vector2(f["start"]) + Vector2(f["dir"]) * (float(f["reach"]) * q4)
			(n as Sprite3D).position = battle._world_pos(pos2, 0.08)
			(n as Sprite3D).scale = Vector3.ONE * (1.6 + 0.4 * fmod(el * 6.0, 1.0))
			_alpha(n, 0.7 if el < fd3 else 0.0)
			return el < fd3 + 0.02
		"crystal":
			var mi: MeshInstance3D = n
			var tin: float = float(f["tin"])
			var tout: float = float(f["tout"])
			if el < tin:
				return true
			mi.visible = true
			var g: float = _back((el - tin) / CL_GROW)
			var mat2: ShaderMaterial = mi.material_override
			mat2.set_shader_parameter("flash", clampf(1.0 - (el - tin) / 0.12, 0.0, 1.0) * 0.6)
			if not bool(f.get("popped", false)):
				f["popped"] = true
				_shards(Vector2(f["p"]), float(f["h"]) * 0.3, 2, int(f["seed"]), 0.8)
			var sy: float = maxf(0.001, g)
			if el >= tout:
				var bq: float = clampf((el - tout) / CL_BREAK, 0.0, 1.0)
				if not bool(f["broke"]):
					f["broke"] = true
					_shards(Vector2(f["p"]), float(f["h"]) * 0.55, 4, int(f["seed"]) + 1, 1.0)
				mat2.set_shader_parameter("dis", bq * 1.05)
				mi.position = battle._world_pos(Vector2(f["p"]), -0.02 - 0.35 * bq)
				if bq >= 1.0:
					return false
			mi.scale = Vector3(lerpf(0.6, 1.0, minf(sy, 1.0)), sy, lerpf(0.6, 1.0, minf(sy, 1.0)))
			return true
		"shard":
			var life: float = float(f["life"])
			var v: Vector3 = f["v"]
			(n as Sprite3D).position = Vector3(f["p0"]) + v * el + Vector3(0.0, -11.0 * el * el, 0.0)
			(n as Sprite3D).frame = (int(f["fr0"]) + int(el * 16.0)) % 8
			_alpha(n, 1.0 if el < life * 0.65 else 1.0 - (el - life * 0.65) / (life * 0.35))
			return el < life
		"mist":
			var d: float = float(f["delay"])
			if el < d:
				return true
			var q5: float = (el - d) / float(f["life"])
			(n as Sprite3D).scale = Vector3.ONE * float(f["sz"]) * lerpf(0.7, 1.4, q5)
			(n as Sprite3D).position = battle._world_pos(Vector2(f["p"]), 0.35 + 0.5 * q5)
			_alpha(n, 0.5 * sin(PI * clampf(q5, 0.0, 1.0)))
			return q5 < 1.0
	return false


func clear_all() -> void:
	for f in _fx:
		if f["node"] != null and is_instance_valid(f["node"]):
			(f["node"] as Node).queue_free()
	_fx.clear()
