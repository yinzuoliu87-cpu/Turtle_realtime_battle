class_name UndeadWaveVfx
extends RefCounted
## 123 亡者之书 · 骷髅祭司【亡灵浪潮】特效(11-29 逐件审重做)。用户:「应该是相当于两百码宽的这个亡灵浪潮，然后朝敌人推进」
##   「你要作为设计师的角度，作为策划师的角度去做」。
## 分层设计表: docs/studies/20261129-亡灵浪潮-分层设计表.md · 参考研究(只学分层与节奏): docs/studies/20261129-赫卡里姆暗影冲锋-参考研究.md
## 八层: ① 起手法阵 ② 浪墙主体(3D 弧形面片 + 着色器) ③ 前缘鬼火带(贴地, 横跨判定宽) ④ 骷髅鬼影(Aseprite 逐像素 6 格)
##       ⑤ 地面鬼雾(每推一段撒一排) ⑥ 命中星芒 ⑦ 友军回血(沿用原有) ⑧ 收尾惯性前飘 + 从顶侵蚀
## ★宽度 = EqMagicBatch.WAVE_W(判定宽); 位置由 EqMagicBatch._tick_waves 每个 sim 步经 wave_step 给(画在哪 = 打在哪)。
## ★动画全部按游戏钟(battle._t)由渲染步 tick() 推进, 不挂 tween; 随机用本次浪潮自己的种子, 不碰对局随机流。判定 / 数值不在这里。
const SRC := "res://scripts/scenes/battle/undead_wave_vfx.gd"
const TD := "res://assets/sprites/vfx/uwave/"
const WALL_SHADER: Shader = preload("res://assets/shaders/uwave_wall.gdshader")
const WALL_SP := ["t", "grow", "dis", "fade"]
const FRONT_SHADER: Shader = preload("res://assets/shaders/uwave_front.gdshader")
const FRONT_SP := ["t", "grow", "fade"]

const WALL_H := 1.5          # 浪墙高(米)
const WALL_D := 1.6          # 浪身纵深(米): 底在后、浪尖往前卷 —— 斜俯视镜头下竖直的墙会压成一条线(第一版录像)
const ARC_M := 0.45          # 中间往前鼓多少(米)
const GROW := 0.15           # 浪墙从中间往两边长出的时长
const END_SEC := 0.6         # 收尾
const DRIFT_YD := 60.0       # 收尾惯性再往前飘多少码
const MIST_EVERY := 40.0     # 每推多少码撒一排鬼雾
const SKULLS := 5
const SKULL_H := 1.15        # 骷髅鬼影高(米; 第一版 0.8 看不清)
const TEAL := Color(0.45, 1.0, 0.92)

var battle
var _waves: Array = []       # 句柄(Dictionary)
var _fx: Array = []          # 一次性小件 {kind, node, t0, ...}


func _init(b) -> void:
	battle = b


func _ok() -> bool:
	return battle != null and is_instance_valid(battle._world)


# ════════════════════════════ 网格(纯函数, 录流按出处键重建) ════════════════════════════

## 浪身: 卷起的弧形面片, 本地 +X = 前进方向、Z = 横向; 底边在后(−d), 往上往前卷到浪尖(0); 中间往前鼓 arc。UV.x 横向, UV.y 底 0 → 浪尖 1
static func gen_wall(w_m: float, h_m: float, arc: float, d: float, nu: int, nv: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in range(nv + 1):
		var v := float(j) / float(nv)
		for i in range(nu + 1):
			var u := float(i) / float(nu)
			var z := (u - 0.5) * w_m
			var s := 2.0 * z / w_m
			st.set_uv(Vector2(u, v))
			var ang := v * PI * 0.5   # 四分之一圆弧: 底边水平贴地往前, 浪尖竖起来
			st.add_vertex(Vector3(arc * (1.0 - s * s) - d * cos(ang), h_m * sin(ang), z))
	for j in range(nv):
		for i in range(nu):
			var a := j * (nu + 1) + i
			for k in [a, a + nu + 1, a + 1, a + 1, a + nu + 1, a + nu + 2]:
				st.add_index(k)
	return VfxTex.tag(st.commit(), "gen_wall", [w_m, h_m, arc, d, nu, nv], SRC)


## 前缘鬼火带: 贴地长条, 跟浪墙同一条弧; UV.x 横向, UV.y 后 0 → 前 1
static func gen_front(w_m: float, d_m: float, arc: float, nu: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in range(2):
		for i in range(nu + 1):
			var u := float(i) / float(nu)
			var z := (u - 0.5) * w_m
			var s := 2.0 * z / w_m
			st.set_uv(Vector2(u, float(j)))
			st.add_vertex(Vector3(arc * (1.0 - s * s) + (float(j) - 0.75) * d_m, 0.0, z))
	for i in range(nu):
		for k in [i, nu + 1 + i, i + 1, i + 1, nu + 1 + i, nu + 2 + i]:
			st.add_index(k)
	return VfxTex.tag(st.commit(), "gen_front", [w_m, d_m, arc, nu], SRC)


# ════════════════════════════ 工具 ════════════════════════════

func _spr(name: String, nf: int, pos3: Vector3, h_m: float, flat: bool, add: bool, col: Color, yaw: float = 0.0) -> Sprite3D:
	var path := TD + name
	if not ResourceLoader.exists(path):
		return null
	var tx: Texture2D = load(path)
	var s := Sprite3D.new()
	s.texture = tx
	s.hframes = nf
	s.shaded = false
	s.transparent = true
	s.pixel_size = h_m / float(tx.get_height())
	s.position = pos3
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if name == "skull.png" else BaseMaterial3D.TEXTURE_FILTER_LINEAR
	if flat:
		s.axis = Vector3.AXIS_Y
		s.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		s.rotation.y = yaw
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
		s.render_priority = 11
	battle._world.add_child(s)
	return s


func _alpha(s: Sprite3D, a: float) -> void:
	if s.material_override is StandardMaterial3D:
		var m: StandardMaterial3D = s.material_override
		m.albedo_color = Color(m.albedo_color.r, m.albedo_color.g, m.albedo_color.b, clampf(a, 0.0, 1.0))
	else:
		s.modulate.a = clampf(a, 0.0, 1.0)


func _w_m() -> float:
	return EqMagicBatch.WAVE_W * float(battle.WS)


## 浪头上横向 s(−1..1)那一点的世界坐标(跟网格同一条弧)
func _on_arc(h: Dictionary, s: float, fwd: float, hy: float) -> Vector3:
	var d: Vector2 = h["dir"]
	var lat := Vector2(-d.y, d.x)
	var p2: Vector2 = Vector2(h["pos"]) + d * ((ARC_M * (1.0 - s * s) + fwd) / float(battle.WS)) + lat * (s * EqMagicBatch.WAVE_W * 0.5)
	return battle._world_pos(p2, hy)


# ════════════════════════════ 入口(EqMagicBatch 经 MagicEqVfx 转来) ════════════════════════════

## 起手: ① 法阵 + ②③ 浪墙 / 前缘带 + ④ 骷髅; 返回句柄(sim 那边原样存着, 每步交回来)
func launch(p: Dictionary, dir: Vector2):
	if not _ok():
		return null
	var org: Vector2 = Vector2(p["pos"])
	var yaw: float = Cent3dVfx.yaw_of(dir)
	var w_m := _w_m()
	var h := {"pos": org, "dir": dir, "t0": float(battle._t), "end_t": -1.0, "mist_from": org, "skulls": []}
	_add("ring", _spr("ring.png", 1, battle._world_pos(org, 0.04), 1.0, true, true, TEAL, yaw), {"life": 0.4})
	var wall := Cent3dVfx.node(battle._world, gen_wall(w_m, WALL_H, ARC_M, WALL_D, 48, 12), WALL_SHADER, WALL_SP,
		{"t": 0.0, "grow": 0.0, "dis": 0.0, "fade": 1.0, "tex_noise": load(TD + "noise.png")}, 11)
	wall.position = battle._world_pos(org, 0.02)
	wall.rotation.y = yaw
	h["wall"] = wall
	var front := Cent3dVfx.node(battle._world, gen_front(w_m, 0.7, ARC_M, 48), FRONT_SHADER, FRONT_SP,
		{"t": 0.0, "grow": 0.0, "fade": 1.0, "tex_noise": load(TD + "noise.png")}, 10)
	front.position = battle._world_pos(org, 0.03)
	front.rotation.y = yaw
	h["front"] = front
	var rs := RandomNumberGenerator.new()
	rs.seed = int(org.x * 31.0) ^ int(org.y * 97.0) ^ int(float(battle._t) * 1000.0)
	for i in range(SKULLS):
		var s := (float(i) / float(SKULLS - 1)) * 1.6 - 0.8 + rs.randf_range(-0.06, 0.06)
		var sk := _spr("skull.png", 6, _on_arc(h, s, 0.1, WALL_H * 0.75), SKULL_H, false, false, Color(1, 1, 1, 0.0))
		if sk != null:
			sk.flip_h = dir.x < 0.0
			(h["skulls"] as Array).append({"node": sk, "s": s, "ph": rs.randf_range(0.0, TAU), "f0": rs.randi_range(0, 5)})
	_waves.append(h)
	return h


## 每个 sim 步: 浪头到了 b(就是判定那一步的终点)
func step(h, b: Vector2) -> void:
	if not (h is Dictionary):
		return
	h["pos"] = b
	## ⑤ 每推 MIST_EVERY 码, 在身后撒一排贴地鬼雾
	if DetMath.dist(Vector2(h["mist_from"]), b) >= MIST_EVERY:
		h["mist_from"] = b
		var rs := RandomNumberGenerator.new()
		rs.seed = int(b.x * 13.0) ^ int(b.y * 71.0)
		for k in range(3):
			var s := DetMath.rrange(rs, -0.85, 0.85)
			var m := _spr("mist.png", 1, _on_arc(h, s, -WALL_D * DetMath.rrange(rs, 0.6, 1.3), 0.05), 1.0, true, true, Color(0.35, 0.8, 0.8, 0.0), DetMath.rrange(rs, 0.0, TAU))
			_add("mist", m, {"life": DetMath.rrange(rs, 0.7, 1.1), "sz": DetMath.rrange(rs, 1.1, 2.2), "a": DetMath.rrange(rs, 0.3, 0.55)})


## 推完: 进入收尾(⑧)
func finish(h) -> void:
	if h is Dictionary and float(h["end_t"]) < 0.0:
		h["end_t"] = float(battle._t)


## ⑥ 命中星芒
func hit(o: Dictionary) -> void:
	if not _ok():
		return
	_add("star", _spr("star.png", 1, battle._world_pos(Vector2(o["pos"]), 0.8), 1.0, false, true, TEAL), {"life": 0.3})


func _add(kind: String, node: Node, extra: Dictionary) -> void:
	if node == null:
		return
	var f := {"kind": kind, "node": node, "t0": float(battle._t)}
	f.merge(extra)
	_fx.append(f)


# ════════════════════════════ 推进 ════════════════════════════

func tick() -> void:
	if _waves.is_empty() and _fx.is_empty():
		return
	if not _ok():
		_waves.clear()
		_fx.clear()
		return
	var now := float(battle._t)
	var keep: Array = []
	for h in _waves:
		var el: float = now - float(h["t0"])
		var dis := 0.0
		var fade := 1.0
		var drift := 0.0
		if float(h["end_t"]) >= 0.0:
			var q: float = clampf((now - float(h["end_t"])) / END_SEC, 0.0, 1.0)
			dis = q
			fade = 1.0 - q * q
			drift = DRIFT_YD * (1.0 - (1.0 - q) * (1.0 - q))
			if q >= 1.0:
				_free_wave(h)
				continue
		var d: Vector2 = h["dir"]
		var at: Vector2 = Vector2(h["pos"]) + d * drift
		var grow: float = clampf(el / GROW, 0.0, 1.0)
		for key in ["wall", "front"]:
			var n = h.get(key)
			if n != null and is_instance_valid(n):
				(n as Node3D).position = battle._world_pos(at, 0.02 if key == "wall" else 0.03)
				var mt: ShaderMaterial = (n as MeshInstance3D).material_override
				mt.set_shader_parameter("t", now)
				mt.set_shader_parameter("grow", grow)
				mt.set_shader_parameter("fade", fade)
				if key == "wall":
					mt.set_shader_parameter("dis", dis)
		var hh := {"pos": at, "dir": d}
		for sk in h["skulls"]:
			var node = sk["node"]
			if node == null or not is_instance_valid(node):
				continue
			var s: float = sk["s"]
			var bob: float = sin(now * 5.0 + float(sk["ph"])) * 0.08
			(node as Sprite3D).position = _on_arc(hh, s, 0.1, WALL_H * 0.75 + bob)
			(node as Sprite3D).frame = (int(now * 10.0) + int(sk["f0"])) % 6
			var appear: float = clampf((grow - absf(s)) * 4.0, 0.0, 1.0)
			_alpha(node, 0.88 * appear * fade)
		keep.append(h)
	_waves = keep
	var kf: Array = []
	for f in _fx:
		var n = f["node"]
		if n == null or not is_instance_valid(n):
			continue
		var q: float = (now - float(f["t0"])) / float(f["life"])
		if q >= 1.0:
			(n as Node).queue_free()
			continue
		match str(f["kind"]):
			"ring":
				(n as Sprite3D).scale = Vector3.ONE * lerpf(0.6, 1.8, 1.0 - (1.0 - q) * (1.0 - q))
				_alpha(n, (1.0 - q) * 0.9)
			"mist":
				(n as Sprite3D).scale = Vector3.ONE * float(f["sz"]) * (0.8 + 0.5 * q)
				_alpha(n, sin(q * PI) * float(f.get("a", 0.45)))
			"star":
				(n as Sprite3D).scale = Vector3.ONE * lerpf(0.6, 1.3, minf(q * 3.0, 1.0))
				_alpha(n, 1.0 - q)
		kf.append(f)
	_fx = kf


func _free_wave(h: Dictionary) -> void:
	for key in ["wall", "front"]:
		var n = h.get(key)
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	for sk in h["skulls"]:
		var n = sk["node"]
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()


func clear_all() -> void:
	for h in _waves:
		_free_wave(h)
	_waves.clear()
	for f in _fx:
		var n = f["node"]
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	_fx.clear()
