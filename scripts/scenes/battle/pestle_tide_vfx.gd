class_name PestleTideVfx
extends RefCounted
## 090 镇海杵: 落点预警 / 起跳 / 腾空 / 俯冲 / 砸地 / 每个被砸的人 / 弹跳浪潮 —— 发射器级分层特效(11-29 第三版)。
## 用户 11-29:「完全就是程序制作的…特效师明明就是手画的」「人家只分这么点层吗？…作为特效设计师该怎么设计出来？」
## 设计表: docs/studies/20261129-镇海杵-分层设计表.md(约 40 个发射器, 编号 ①~㊵ 与本文件注释一致)
## 配方参考: docs/studies/20261129-俄洛伊R与扎克E-跃起砸地配方拆解.md(俄洛伊 R 34 个发射器 / 扎克 E 落地 7 个)
## 做法: 每个节拍 = 闪光族 / 冲击形体族 / 物质族 / 余韵族 / 压暗; 冲击主体是 3D 网格(水墙环 / 高水柱 / 碗形水冠)+ 手画浪带 UV 滚动;
##   粒子数量多、单个小、随机; 越亮越短、越暗越久; 同一闪光叠加 + 普通透明各一层。
## 贴图: 手画(Aseprite 逐帧, tools/assetgen/ase/pestle_tide.lua / pestle_tide2.lua → hd_*.png, 源文件 tools/assetgen/ase/pestle/*.aseprite):
##   浪带 / 水花柱 / 浪头段 / 白沫团 / 白沫碎 / 水块 / 水球 / 漩涡 / 水坑;
##   公式底层元素: 柔光 / 爆光 / 横闪 / 竖光柱(ftjfx)、水滴 / 湿痕(pestlefx)、烟团(owfx)。
## ★起跳 / 落地 / 浪潮都由结算那一步触发; 浪潮每跳到达 = wave_hop_delay(结算同一个数)。按游戏钟 battle._t 推进, 不挂 tween。
## ★看直播同步: Sprite3D 只改 transform / frame / modulate / 材质 albedo_color; 网格用本文件 gen_* 纯函数生成并挂出处键,
##   之后只改 transform / 材质 albedo_color / uv1_offset。
const SRC := "res://scripts/scenes/battle/pestle_tide_vfx.gd"
const TD := "res://assets/sprites/vfx/pestlefx/"
const BD := "res://assets/sprites/vfx/ftjfx/"
const OD := "res://assets/sprites/vfx/owfx/"
const FOAM := Color(0.949, 0.984, 1.0)     # #F2FBFF 白沫
const SEA := Color(0.247, 0.714, 1.0)      # #3FB6FF 海蓝
const DEEP := Color(0.078, 0.376, 0.722)   # #1460B8 深海
const DARK := Color(0.024, 0.07, 0.12)     # #06121F 压暗
const GRAV := 14.0          # 粒子重力(米/秒²)
const RING_CREST := 0.92    # (门禁读)
const RING_BITS := 32       # ② 落点潮圈白沫团数(11-29 直播体积: 48 → 32, 水墙环本身已是一整圈)
const CREST_N := 16         # ㉓ 砸地浪头段数(11-29 直播体积: 24 → 16)
const SLAM_DROPS := 20      # ㉗ 砸地水珠(11-29 直播体积: 40 → 20)
const SLAM_CHUNKS := 14     # ㉔ 砸地水块(11-29 直播体积: 25 → 14)
const SLAM_SHARDS := 16     # ㉕ 砸地白沫碎(11-29 直播体积: 30 → 16)
const STORM_N := 20         # ④b 预警圈里的雷云团数(圈半径 12 米, 每团宽 3~4 米)
const ARC := Color(0.424, 0.91, 1.0)   # #6CE8FF 电弧青

var battle
var _runs: Array = []       # 一次跃起 {u, t0, sec, dest, p0, nodes{}, drip_acc, stream_acc}
var _fx: Array = []         # 一次性发射物 {kind, node, t0, dl, life, ...}
var _waves: Array = []      # 一道浪潮 {t0, pts, arr[], heads[], trails[][], splashed, drip_acc}
var _last_u = null          # 最近一次起跳 / 落地的人(砸地时找圈内敌人做每人一套命中)
var _last_t := -1.0
var _rng := RandomNumberGenerator.new()


func _init(b) -> void:
	battle = b
	_rng.seed = 9090


func _ok() -> bool:
	return battle != null and battle.get("_world") != null and is_instance_valid(battle._world)


func _ws() -> float:
	return float(battle.WS)


func _wp(p2: Vector2, h: float) -> Vector3:
	return battle._world_pos(p2, h)


func _rr(a: float, b: float) -> float:
	return a + (b - a) * _rng.randf()


# ════════════════════════════ 网格生成(纯函数: 看直播端按参数现生成, 两端逐位相同) ════════════════════════════

## 截锥面(不封顶): 底半径 r0、顶半径 r1、高 h, segs 段, 浪带横向重复 rep 次。
## r0 == r1 = 水墙环; r0 > r1 = 高水柱; r0 < r1 = 碗形水冠。UV: u 绕一圈 0→rep, v 顶 0 → 底 1。
static func gen_frustum(r0: float, r1: float, h: float, segs: int, rep: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var a0: float = TAU * float(i) / float(segs)
		var a1: float = TAU * float(i + 1) / float(segs)
		var u0: float = rep * float(i) / float(segs)
		var u1: float = rep * float(i + 1) / float(segs)
		var b0 := Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
		var b1 := Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
		var t0 := Vector3(cos(a0) * r1, h, sin(a0) * r1)
		var t1 := Vector3(cos(a1) * r1, h, sin(a1) * r1)
		var quad: Array = [[b0, Vector2(u0, 1.0)], [t0, Vector2(u0, 0.0)], [t1, Vector2(u1, 0.0)],
			[b0, Vector2(u0, 1.0)], [t1, Vector2(u1, 0.0)], [b1, Vector2(u1, 1.0)]]
		for q in quad:
			st.set_uv(q[1])
			st.add_vertex(q[0])
	return VfxTex.tag(st.commit(), "gen_frustum", [r0, r1, h, segs, rep], SRC)


## 手画浪带贴在截锥网格上(普通透明 / 叠加两种)
func _mesh(r0: float, r1: float, h: float, rep: float, pos3: Vector3, add: bool, col: Color) -> MeshInstance3D:
	if not ResourceLoader.exists(TD + "hd_band.png"):
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = gen_frustum(r0, r1, h, 48, rep)
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(TD + "hd_band.png")
	m.albedo_color = col
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.texture_repeat = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if add:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.render_priority = 10
	else:
		m.render_priority = 8
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos3
	battle._world.add_child(mi)
	return mi


func _is_add(n) -> bool:
	var g := n as GeometryInstance3D
	return g != null and g.material_override is StandardMaterial3D and (g.material_override as StandardMaterial3D).blend_mode == BaseMaterial3D.BLEND_MODE_ADD


# ════════════════════════════ 贴片 / 粒子 ════════════════════════════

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
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if path.contains("/hd_") else BaseMaterial3D.TEXTURE_FILTER_LINEAR
	if bottom:
		s.offset = Vector2(0.0, float(tx.get_height()) * 0.5)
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


func _col(n, c: Color, a: float) -> void:
	if n == null or not is_instance_valid(n):
		return
	var g := n as GeometryInstance3D
	if g.material_override is StandardMaterial3D:
		(g.material_override as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, _qa(a))
	elif n is Sprite3D:
		(n as Sprite3D).modulate = Color(c.r, c.g, c.b, _qa(a))


## 透明度按 1/16 台阶(直播: 录流器颜色变了就发一次, 连续渐变 = 每 2 步每个节点发一次; 台阶肉眼看不出)
static func _qa(a: float) -> float:
	return roundf(clampf(a, 0.0, 1.0) * 16.0) / 16.0


func _free(n) -> void:
	if n is Array:
		for x in n:
			_free(x)
		return
	if n != null and is_instance_valid(n):
		(n as Node).queue_free()


## 一个发射物(贴片或网格)登记进推进表
func _add(kind: String, node, o: Dictionary = {}) -> void:
	if node == null:
		return
	var f := {"kind": kind, "node": node, "t0": float(battle._t)}
	f.merge(o)
	if float(f.get("dl", 0.0)) > 0.0:
		(node as Node3D).visible = false
	_fx.append(f)


## 物质族: 从 p3 往四周抛 n 颗(水平速度 hs、竖直速度 vs、重力、寿命随机), 落地消失
func _burst(kind: String, path: String, hf: int, p3: Vector3, n: int, size: Vector2, hs: Vector2, vs: Vector2, life: Vector2, col: Color, dl: float = 0.0) -> void:
	for i in range(n):
		var a: float = _rng.randf() * TAU
		var s := _spr(path, p3, _rr(size.x, size.y), false, false, col, hf)
		if s != null and hf > 1:
			s.frame = _rng.randi() % hf
		_add(kind, s, {"p0": p3, "vel": Vector3(cos(a), 0.0, sin(a)) * _rr(hs.x, hs.y) + Vector3(0.0, _rr(vs.x, vs.y), 0.0),
			"life": _rr(life.x, life.y), "c": col, "dl": dl})


## 闪光族: 叠加层 + 普通透明垫底层(同一闪光两层, 照配方)
func _flash(p3: Vector3, size: float, life: float, dl: float = 0.0) -> void:
	_add("pulse", _spr(BD + "flash.png", p3, size, false, true, FOAM), {"life": life, "c": FOAM, "s0": 0.7, "s1": 1.25, "dl": dl})
	_add("pulse", _spr(BD + "glow.png", p3, size * 1.4, false, false, SEA), {"life": life * 1.6, "c": SEA, "s0": 0.8, "s1": 1.1, "a": 0.55, "dl": dl})


# ════════════════════════════ A 落点预警 / B 起跳 / C 腾空 / D 俯冲 ════════════════════════════

func leap(u: Dictionary, sec: float, dest: Vector2) -> void:
	if not _ok():
		return
	_last_u = u
	var p0 := Vector2(u["pos"])
	var r_px: float = EqArcaneBatch.PESTLE_RADIUS
	var r_m: float = r_px * _ws()
	var nd := {}
	## ① 潮圈水墙: 3D 矮环(半径 = 判定), 普通 + 叠加两层, 浪带横向滚
	nd["wall"] = _mesh(r_m, r_m, 1.0, 24.0, _wp(dest, 0.0), false, SEA)
	nd["wall_add"] = _mesh(r_m, r_m, 1.0, 24.0, _wp(dest, 0.0), true, FOAM)
	## ② 白沫团绕圈
	var bits: Array = []
	for i in range(RING_BITS):
		var a: float = TAU * float(i) / float(RING_BITS)
		var bs := _spr(TD + "hd_foam.png", _wp(dest + Vector2(cos(a), sin(a)) * r_px, 0.05), 1.05, true, false, FOAM, 4)
		if bs != null:
			bs.frame = i % 4
			bs.rotation.y = -a + PI * 0.5
		bits.append(bs)
	nd["ring_bits"] = bits
	## ③ 中心漩涡 · 压暗底(③b, 让潮圈里面比外面暗一点, 亮的才显亮)
	nd["dim"] = _spr(BD + "glow.png", _wp(dest, 0.02), r_m * 2.2, true, false, DARK)
	nd["whirl"] = _spr(TD + "hd_whirl.png", _wp(dest, 0.06), 2.6, true, false, Color.WHITE, 4)
	## ④b 雷雾: 手画雷云团铺满圈内(面积均匀: 半径取 sqrt(随机)), 每团记 [半径比, 角度, 相位, 高度]
	var fog: Array = []
	var fog_par: Array = []
	for i in range(STORM_N):
		var ra: float = sqrt(_rng.randf()) * 0.88
		var aa: float = _rng.randf() * TAU
		var fh: float = _rr(0.35, 1.0)
		var fs := _spr(TD + "hd_storm.png", _wp(dest + Vector2(cos(aa), sin(aa)) * r_px * ra, fh), _rr(1.5, 3.0), false, false, Color(1, 1, 1, 0.0), 4)
		if fs != null:
			fs.frame = i % 4
			fs.no_depth_test = false   # 雾在 3D 里: 站在雾前面的人挡住雾, 不是雾盖在人身上
			fs.render_priority = 0
			fs.flip_h = (i % 2) == 1
		fog.append(fs)
		fog_par.append([ra, aa, _rng.randf() * TAU, fh])
	nd["fog"] = fog
	## ⑫ 身上水光(叠加光晕 + 手画水球普通层) · ⑬ 影子(压暗) · ⑭ 俯冲竖水柱 · ⑮ 前锋白光
	nd["glow"] = _spr(BD + "glow.png", _wp(p0, 1.0), 2.4, false, true, SEA)
	nd["glow2"] = _spr(TD + "hd_orb.png", _wp(p0, 1.0), 1.1, false, false, Color(1, 1, 1, 0.45), 4)
	nd["shadow"] = _spr(BD + "glow.png", _wp(p0, 0.04), 1.8, true, false, DARK)
	nd["beam"] = _spr(BD + "beam.png", _wp(dest, 0.0), 1.0, false, true, FOAM, 1, true)
	nd["front"] = _spr(BD + "flash.png", _wp(dest, 1.0), 1.8, false, true, FOAM)
	for k in ["beam", "front"]:
		if nd[k] != null:
			(nd[k] as Sprite3D).visible = false
	_runs.append({"u": u, "t0": float(battle._t), "sec": maxf(0.2, sec), "dest": dest, "p0": p0, "nodes": nd,
		"drip_acc": 0.0, "stream_acc": 0.0, "fog_par": fog_par, "flash_acc": 0.0, "bolt_acc": 0.0, "strike_acc": 0.0})
	## B 起跳: ⑤⑥ 白闪两层 · ⑦ 3D 高水柱窜起再塌 · ⑧ 竖水花柱 · ⑨ 白沫外扩 8 · ⑩ 水珠 16
	var b3: Vector3 = _wp(p0, 0.0)
	_flash(_wp(p0, 0.6), 2.6, 0.12)
	_add("column", _mesh(0.9, 0.3, 1.0, 6.0, b3, false, FOAM), {"life": 0.32, "hmax": 3.6})
	_add("splash", _spr(TD + "hd_splash.png", b3, 3.6, false, false, Color.WHITE, 6, true), {"life": 0.45})
	_foam_burst(p0, 8, 0.4, 1.8, 0.5)
	_burst("drop", TD + "drop.png", 1, _wp(p0, 0.5), 16, Vector2(0.2, 0.35), Vector2(1.5, 4.0), Vector2(3.0, 7.0), Vector2(0.5, 0.8), FOAM)


func land(u) -> void:
	_last_u = u
	for i in range(_runs.size() - 1, -1, -1):
		if is_same(_runs[i]["u"], u):
			## ⑲c 雷云被冲开: 每团从落点往外推 + 淡出(交给推进表, 不当场删)
			var d3: Vector3 = _wp(Vector2(_runs[i]["dest"]), 0.0)
			for fs in _runs[i]["nodes"].get("fog", []):
				if fs != null and is_instance_valid(fs):
					var fp: Vector3 = (fs as Sprite3D).position
					var dv := Vector3(fp.x - d3.x, 0.0, fp.z - d3.z)
					_add("fog_out", fs, {"life": 0.6, "p0": fp, "dir": dv.normalized() if dv.length() > 0.01 else Vector3.RIGHT, "a0": (fs as Sprite3D).modulate.a})
			_runs[i]["nodes"].erase("fog")
			for k in _runs[i]["nodes"]:
				_free(_runs[i]["nodes"][k])
			_runs.remove_at(i)


func orphan(u) -> void:
	land(u)


# ════════════════════════════ E 砸地 / F 每个被砸的人 ════════════════════════════

func slam(c: Vector2, r_px: float) -> void:
	if not _ok():
		return
	var r_m: float = r_px * _ws()
	var c0: Vector3 = _wp(c, 0.0)
	## 闪光族 ⑯ 大白闪(两层) · ⑰ 横向光条 · ⑱ 贴地扁光(宽 = 判定直径) · ⑲ 压暗
	_flash(_wp(c, 1.0), 4.6, 0.25)
	_add("pulse", _spr(BD + "lens.png", _wp(c, 1.2), 2.2, false, true, FOAM), {"life": 0.22, "c": FOAM, "s0": 1.6, "s1": 2.6, "sx": true})
	_add("pulse", _spr(BD + "glow.png", _wp(c, 0.05), r_m * 1.9, true, true, SEA), {"life": 0.33, "c": SEA, "s0": 0.5, "s1": 1.0})
	_add("pulse", _spr(BD + "glow.png", _wp(c, 0.03), r_m * 2.3, true, false, DARK), {"life": 0.6, "c": DARK, "s0": 0.9, "s1": 1.0, "a": 0.5})
	## ⑲b 雷暴收尾: 8 道手画闪电贴地从中心往外劈
	for i in range(8):
		var ab: float = TAU * float(i) / 8.0 + _rr(-0.2, 0.2)
		var ln: float = r_m * _rr(0.45, 0.7)
		var v: int = _rng.randi() % 4
		var bs := _spr(TD + "hd_bolth.png", c0 + Vector3(cos(ab), 0.0, sin(ab)) * ln * 0.5 + Vector3(0.0, 0.08, 0.0), ln * 24.0 / 64.0, true, false, Color.WHITE, 12)
		if bs != null:
			bs.rotation.y = -ab
			bs.frame = v * 3
		_add("bolt", bs, {"life": 0.25, "base": v * 3})
	## 冲击形体族 ⑳ 3D 水墙环冲到判定边(两层) · ㉑ 3D 高水柱 · ㉒ 3D 碗形水冠 · ㉓ 手画浪头跟着墙走
	_add("wall_out", _mesh(1.0, 1.0, 1.0, 20.0, c0, false, Color.WHITE), {"life": 0.55, "r": r_m})
	_add("wall_out", _mesh(1.0, 1.0, 1.0, 20.0, c0, true, SEA), {"life": 0.45, "r": r_m * 0.96})
	_add("column", _mesh(1.1, 0.35, 1.0, 6.0, c0, false, FOAM), {"life": 0.28, "hmax": 6.0})
	_add("bowl", _mesh(0.6, 2.4, 1.0, 10.0, c0, false, FOAM), {"life": 0.24, "hmax": 1.5})
	for i in range(CREST_N):
		var ac: float = TAU * float(i) / float(CREST_N)
		var cs := _spr(TD + "hd_crest.png", c0, _rr(0.8, 1.25), false, false, Color.WHITE, 6, true)
		if cs != null:
			cs.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		_add("crest", cs, {"life": _rr(0.5, 0.65), "c": c, "dir": Vector2(cos(ac), sin(ac)), "r": r_px})
	## 物质族 ㉔ 水块 25 · ㉕ 白沫碎 30 · ㉖ 一圈水花柱 12 + 中心 1 · ㉗ 水珠 40
	_burst("chunk", TD + "hd_chunk.png", 4, _wp(c, 0.6), SLAM_CHUNKS, Vector2(0.35, 0.6), Vector2(4.0, 10.0), Vector2(4.0, 9.0), Vector2(0.7, 1.1), Color.WHITE)
	_burst("shard", TD + "hd_shard.png", 4, _wp(c, 0.8), SLAM_SHARDS, Vector2(0.18, 0.32), Vector2(3.0, 8.0), Vector2(5.0, 11.0), Vector2(0.6, 1.0), Color.WHITE)
	for i in range(8):
		var a: float = TAU * float(i) / 8.0 + _rr(-0.3, 0.3)
		var p: Vector2 = c + Vector2(cos(a), sin(a)) * r_px * _rr(0.2, 0.45)
		_add("splash", _spr(TD + "hd_splash.png", _wp(p, 0.0), _rr(1.6, 2.6), false, false, Color.WHITE, 6, true),
			{"life": _rr(0.4, 0.55), "dl": _rr(0.03, 0.14)})
	_add("splash", _spr(TD + "hd_splash.png", c0, 5.4, false, false, Color.WHITE, 6, true), {"life": 0.55})
	_burst("drop", TD + "drop.png", 1, _wp(c, 0.7), SLAM_DROPS, Vector2(0.18, 0.32), Vector2(5.0, 12.0), Vector2(3.0, 10.0), Vector2(0.5, 0.9), FOAM)
	## 余韵族 ㉘ 水坑 1.8 秒 · ㉙ 湿痕 1.8 秒 · ㉚ 水雾往上慢飘 3~4 秒 · ㉛ 气泡 20
	_add("linger", _spr(TD + "hd_puddle.png", _wp(c, 0.02), r_m * 0.32, true, false, Color(1, 1, 1, 0.5)), {"life": 1.6, "a": 0.5, "c": Color.WHITE})
	_add("linger", _spr(TD + "stain.png", _wp(c, 0.03), r_m * 1.1, true, false, DEEP), {"life": 1.8, "a": 0.5, "c": DEEP})
	for i in range(6):
		var a2: float = _rng.randf() * TAU
		var pm: Vector2 = c + Vector2(cos(a2), sin(a2)) * r_px * _rr(0.1, 0.6)
		_add("mist", _spr(OD + "smoke.png", _wp(pm, 0.4), _rr(1.6, 2.6), false, false, FOAM),
			{"life": _rr(3.0, 4.0), "p0": _wp(pm, 0.4), "vy": _rr(0.3, 0.6), "dl": 0.15})
	for i in range(6):
		var a3: float = _rng.randf() * TAU
		var pb: Vector2 = c + Vector2(cos(a3), sin(a3)) * r_px * _rr(0.05, 0.5)
		_add("bubble", _spr(TD + "drop.png", _wp(pb, 0.1), _rr(0.12, 0.24), false, false, FOAM),
			{"life": _rr(0.6, 1.0), "p0": _wp(pb, 0.1), "vy": _rr(1.0, 2.0), "ph": _rng.randf() * TAU, "dl": _rr(0.1, 0.4)})
	## F 每个被砸的人: ㉜ 闪 · ㉝ 小水花柱 · ㉞ 水珠 12 · ㉟ 白沫环
	if _last_u is Dictionary and battle.get("_targeting") != null:
		for o in battle._targeting._enemies_of(_last_u):
			if not (o is Dictionary) or not bool((o as Dictionary).get("alive", false)):
				continue
			var op := Vector2((o as Dictionary)["pos"])
			if op.distance_to(c) > r_px:
				continue
			_hit_set(op, 1.0)
	battle._shake(0.4)


func _hit_set(p: Vector2, k: float) -> void:
	_flash(_wp(p, 1.0), 1.6 * k, 0.15)
	_add("splash", _spr(TD + "hd_splash.png", _wp(p, 0.0), 2.4 * k, false, false, Color.WHITE, 6, true), {"life": 0.4, "hit": true})
	_burst("hitdrop", TD + "drop.png", 1, _wp(p, 0.9), int(round(4.0 * k)), Vector2(0.14, 0.24), Vector2(1.5, 4.0), Vector2(2.0, 5.0), Vector2(0.4, 0.7), FOAM)
	_foam_burst(p, 6, 0.3, 1.2 * k, 0.4)


func _foam_burst(p: Vector2, n: int, r0_m: float, r1_m: float, life: float) -> void:
	for i in range(n):
		var a: float = TAU * float(i) / float(n)
		var s := _spr(TD + "hd_foam.png", _wp(p, 0.05), 0.55, true, false, Color.WHITE, 4)
		if s != null:
			s.frame = i % 4
			s.rotation.y = -a + PI * 0.5
		_add("foam_out", s, {"life": life, "c": p, "dir": Vector2(cos(a), sin(a)), "r0": r0_m, "r1": r1_m})


# ════════════════════════════ G 弹跳浪潮 ════════════════════════════

func wave(pts: Array) -> void:
	if not _ok() or pts.size() < 2:
		return
	var arr: Array = []
	for i in range(pts.size() - 1):
		arr.append(EqArcaneBatch.wave_hop_delay(pts, i))
	var heads: Array = []
	var trails: Array = []
	for i in range(pts.size() - 1):
		## ㊱ 水球头(手画) · ㊲ 头部光晕(叠加) · ㊴ 地面水影(压暗)
		var core := _spr(TD + "hd_orb.png", _wp(pts[0], 1.0), 0.95, false, false, Color.WHITE, 4)
		var glow := _spr(BD + "glow.png", _wp(pts[0], 1.0), 1.6, false, true, SEA)
		var shd := _spr(BD + "glow.png", _wp(pts[0], 0.03), 0.9, true, false, DARK)
		var hd: Array = [core, glow, shd]
		for x in hd:
			if x != null:
				(x as Sprite3D).visible = false
		heads.append(hd)
		var tr: Array = []
		for j in range(6):
			var tj := _spr(TD + "drop.png", _wp(pts[0], 1.0), 0.55 - 0.06 * float(j), false, false, SEA)
			if tj != null:
				tj.visible = false
			tr.append(tj)
		trails.append(tr)
	_waves.append({"t0": float(battle._t), "pts": pts, "arr": arr, "heads": heads, "trails": trails, "splashed": [], "drip_acc": 0.0})


func _wave_pos(a: Vector2, b: Vector2, k: float) -> Vector3:
	var p: Vector2 = a.lerp(b, k)
	var bulge: float = sin(PI * k) * clampf(a.distance_to(b) * _ws() * 0.25, 0.6, 2.2)
	return _wp(p, 1.0 + bulge)


# ════════════════════════════ 推进 ════════════════════════════

func tick() -> void:
	if not _ok():
		return
	var t := float(battle._t)
	var dt: float = 0.0 if _last_t < 0.0 else clampf(t - _last_t, 0.0, 0.1)
	_last_t = t
	_tick_runs(t, dt)
	_tick_waves(t, dt)
	_tick_fx(t)


func _tick_runs(t: float, dt: float = 0.0) -> void:
	for run in _runs:
		var u = run["u"]
		var el: float = t - float(run["t0"])
		var q: float = clampf(el / float(run["sec"]), 0.0, 1.0)
		var nd: Dictionary = run["nodes"]
		var up := Vector2(run["dest"])
		var hm: float = float((u as Dictionary).get("height", 0.0)) if u is Dictionary else 0.0
		var pu: Vector2 = Vector2((u as Dictionary)["pos"]) if u is Dictionary else up
		var k0: float = clampf(el / 0.2, 0.0, 1.0)
		var ke: float = 1.0 - pow(1.0 - k0, 3.0)
		## ① 潮圈水墙: 0.2 秒升起, 越近落地越高越亮, 浪带横向滚(越近越快)
		for key in ["wall", "wall_add"]:
			var w = nd.get(key)
			if w != null and is_instance_valid(w):
				var hh: float = (0.35 + 0.75 * q) * ke
				(w as MeshInstance3D).scale = Vector3(1.0, maxf(0.02, hh), 1.0)
				((w as MeshInstance3D).material_override as StandardMaterial3D).uv1_offset = Vector3(-el * (0.15 + 0.5 * q), 0.0, 0.0)
				if key == "wall":
					_col(w, SEA, 0.75 * k0)
				else:
					_col(w, FOAM, (0.2 + 0.4 * q) * k0)
		## ② 白沫团: 0.2 秒从里铺到判定边, 之后停在圈上只翻帧(11-29 直播体积: 原来一直绕圈转, 48 团每步都在发变换)
		var rr: float = EqArcaneBatch.PESTLE_RADIUS * (0.5 + 0.5 * ke)
		var spin: float = 0.0
		var bits: Array = nd.get("ring_bits", [])
		for bi in range(bits.size()):
			var bs = bits[bi]
			if bs == null or not is_instance_valid(bs):
				continue
			var ab: float = TAU * float(bi) / float(bits.size()) + spin
			(bs as Sprite3D).position = _wp(up + Vector2(cos(ab), sin(ab)) * rr, 0.05)
			(bs as Sprite3D).rotation.y = -ab + PI * 0.5
			(bs as Sprite3D).frame = (int(el * (4.0 + 4.0 * q)) + bi) % 4
			_col(bs, Color.WHITE, _qa((0.5 + 0.5 * q) * k0))
		## ③ 漩涡 · 压暗底
		var w2 = nd.get("whirl")
		if w2 != null and is_instance_valid(w2):
			(w2 as Sprite3D).frame = int(el * (8.0 + 10.0 * q)) % 4
			(w2 as Sprite3D).scale = Vector3.ONE * (0.5 + 0.7 * q)
			_col(w2, Color.WHITE, 0.3 + 0.35 * q)
		var dm = nd.get("dim")
		if dm != null and is_instance_valid(dm):
			_col(dm, DARK, (0.18 + 0.22 * q) * k0)
		## ④b 雷雾: 绕圈慢转 + 上下浮 + 翻滚, 越近落地越浓
		var fogs: Array = nd.get("fog", [])
		var fpar: Array = run.get("fog_par", [])
		for fi in range(fogs.size()):
			var fs = fogs[fi]
			if fs == null or not is_instance_valid(fs):
				continue
			var pr: Array = fpar[fi]
			## 11-29 直播体积: 原来绕圈慢转 + 上下浮(28 团每步发变换) ⇒ 原地翻帧 + 透明度台阶; 翻滚感靠手画 4 帧
			(fs as Sprite3D).frame = (int(el * 3.0) + fi) % 4
			_col(fs, Color.WHITE, _qa((0.2 + 0.3 * q) * k0))
		if not fogs.is_empty():
			## ④c 云内闪: 随机一团云被照亮(叠加柔光盖上去)
			run["flash_acc"] = float(run["flash_acc"]) + dt * (1.5 + 3.5 * q)
			while float(run["flash_acc"]) >= 1.0:
				run["flash_acc"] = float(run["flash_acc"]) - 1.0
				var ff = fogs[_rng.randi() % fogs.size()]
				if ff != null and is_instance_valid(ff):
					_add("pulse", _spr(BD + "glow.png", (ff as Sprite3D).position, 3.2, false, true, ARC), {"life": 0.12, "c": ARC, "s0": 0.8, "s1": 1.1, "a": 0.8})
			## ④d 云间雷弧(手画横向闪电 4 种 × 3 帧) + 背后叠加柔光
			run["bolt_acc"] = float(run["bolt_acc"]) + dt * (1.5 + 3.5 * q)
			while float(run["bolt_acc"]) >= 1.0:
				run["bolt_acc"] = float(run["bolt_acc"]) - 1.0
				var ar: float = sqrt(_rng.randf()) * 0.85
				var aa2: float = _rng.randf() * TAU
				var bp: Vector3 = _wp(up + Vector2(cos(aa2), sin(aa2)) * EqArcaneBatch.PESTLE_RADIUS * ar, _rr(0.6, 1.5))
				var v: int = _rng.randi() % 4
				var bs := _spr(TD + "hd_bolth.png", bp, _rr(0.9, 1.3), false, false, Color.WHITE, 12)
				if bs != null:
					bs.frame = v * 3
					bs.flip_h = _rng.randf() < 0.5
				_add("bolt", bs, {"life": 0.18, "base": v * 3})
				_add("pulse", _spr(BD + "glow.png", bp, 2.4, false, true, ARC), {"life": 0.15, "c": ARC, "s0": 0.9, "s1": 1.2, "a": 0.6})
			## ④e 落雷(手画竖向闪电 3 种 × 3 帧)劈到地上 + 贴地闪 + 电火花
			run["strike_acc"] = float(run["strike_acc"]) + dt * (0.4 + 1.0 * q)
			while float(run["strike_acc"]) >= 1.0:
				run["strike_acc"] = float(run["strike_acc"]) - 1.0
				var sr: float = sqrt(_rng.randf()) * 0.8
				var sa: float = _rng.randf() * TAU
				var sp2: Vector2 = up + Vector2(cos(sa), sin(sa)) * EqArcaneBatch.PESTLE_RADIUS * sr
				var v2: int = _rng.randi() % 3
				var vs := _spr(TD + "hd_boltv.png", _wp(sp2, 0.0), 3.6, false, false, Color.WHITE, 9, true)
				if vs != null:
					vs.frame = v2 * 3
					vs.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
				_add("bolt", vs, {"life": 0.22, "base": v2 * 3})
				_add("pulse", _spr(BD + "glow.png", _wp(sp2, 0.05), 2.0, true, true, ARC), {"life": 0.2, "c": ARC, "s0": 0.6, "s1": 1.1, "a": 0.9})
				_burst("spark", TD + "drop.png", 1, _wp(sp2, 0.2), 6, Vector2(0.08, 0.14), Vector2(1.5, 3.5), Vector2(1.5, 4.0), Vector2(0.25, 0.4), ARC)
		## ④ 向心水丝: 每秒 30 条从圈边流向中心
		run["stream_acc"] = float(run["stream_acc"]) + dt * 6.0
		while float(run["stream_acc"]) >= 1.0:
			run["stream_acc"] = float(run["stream_acc"]) - 1.0
			var a4: float = _rng.randf() * TAU
			var s4 := _spr(TD + "hd_shard.png", _wp(up + Vector2(cos(a4), sin(a4)) * EqArcaneBatch.PESTLE_RADIUS, 0.15), 0.3, false, false, Color(0.75, 0.9, 1.0), 4)
			if s4 != null:
				s4.frame = _rng.randi() % 4
			_add("inflow", s4, {"life": 0.6, "c": up, "a": a4})
		## ⑫ 身上水光 · ⑬ 影子
		for key2 in ["glow", "glow2"]:
			var g = nd.get(key2)
			if g != null and is_instance_valid(g):
				(g as Sprite3D).position = _wp(pu, hm + 1.0)
				if key2 == "glow2":
					(g as Sprite3D).frame = int(el * 12.0) % 4
					_col(g, Color.WHITE, 0.28)
				else:
					_col(g, SEA, _qa(0.35 + 0.15 * sin(el * 12.0)))
		var sh = nd.get("shadow")
		if sh != null and is_instance_valid(sh):
			(sh as Sprite3D).position = _wp(pu, 0.04)
			(sh as Sprite3D).scale = Vector3.ONE * clampf(1.0 - hm / 9.0, 0.3, 1.0)
			_col(sh, DARK, 0.45 * clampf(1.0 - hm / 10.0, 0.2, 1.0))
		## ⑪ 水滴拖尾: 每秒 60 颗
		if hm > 0.4:
			run["drip_acc"] = float(run["drip_acc"]) + dt * 10.0
			while float(run["drip_acc"]) >= 1.0:
				run["drip_acc"] = float(run["drip_acc"]) - 1.0
				var p3: Vector3 = _wp(pu, hm + _rr(0.3, 1.1)) + Vector3(_rr(-0.4, 0.4), 0.0, _rr(-0.4, 0.4))
				_add("drip", _spr(TD + "drop.png", p3, _rr(0.16, 0.3), false, false, SEA),
					{"p0": p3, "vel": Vector3(_rr(-1.0, 1.0), _rr(-0.5, 0.8), _rr(-1.0, 1.0)), "life": 0.5, "c": SEA})
		## ⑭ 俯冲竖水柱 · ⑮ 前锋白光: 最后 0.25 秒
		var left: float = float(run["sec"]) - el
		var dive: bool = left <= 0.25 and hm > 0.2
		var bm = nd.get("beam")
		if bm != null and is_instance_valid(bm):
			(bm as Sprite3D).visible = dive
			if dive:
				(bm as Sprite3D).position = _wp(pu, 0.0)
				var tex_h: float = float((bm as Sprite3D).texture.get_height()) * (bm as Sprite3D).pixel_size
				(bm as Sprite3D).scale = Vector3(1.6, maxf(0.05, (hm + 1.0) / tex_h), 1.0)
				_col(bm, FOAM.lerp(SEA, 0.3), 0.9)
		var fr = nd.get("front")
		if fr != null and is_instance_valid(fr):
			(fr as Sprite3D).visible = dive
			if dive:
				(fr as Sprite3D).position = _wp(pu, hm + 0.4)
				_col(fr, FOAM, 0.9)


func _tick_waves(t: float, dt: float = 0.0) -> void:
	var keep: Array = []
	for wv in _waves:
		var el: float = t - float(wv["t0"])
		var pts: Array = wv["pts"]
		var arr: Array = wv["arr"]
		var heads: Array = wv["heads"]
		var trails: Array = wv["trails"]
		var done := true
		for i in range(arr.size()):
			var s0: float = 0.0 if i == 0 else float(arr[i - 1])
			var s1: float = maxf(s0 + 0.01, float(arr[i]))
			var k: float = (el - s0) / (s1 - s0)
			var hd: Array = heads[i]
			var tr: Array = trails[i]
			if k < 0.0 or k > 1.0:
				for x in hd + tr:
					if x != null and is_instance_valid(x):
						(x as Sprite3D).visible = false
				if k > 1.0 and not (wv["splashed"] as Array).has(i):
					(wv["splashed"] as Array).append(i)
					_hit_set(pts[i + 1], 0.7)   # ㊵ 命中 = 每人一套的缩小版
				if k <= 1.0:
					done = false
				continue
			done = false
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var pos: Vector3 = _wave_pos(a, b, k)
			for hi in range(hd.size()):
				var x = hd[hi]
				if x == null or not is_instance_valid(x):
					continue
				(x as Sprite3D).visible = true
				if hi == 2:
					(x as Sprite3D).position = _wp(a.lerp(b, k), 0.03)
					_col(x, DARK, 0.35)
				else:
					(x as Sprite3D).position = pos
					if (x as Sprite3D).hframes == 4:
						(x as Sprite3D).frame = int(el * 12.0) % 4
			for j in range(tr.size()):
				var x2 = tr[j]
				if x2 == null or not is_instance_valid(x2):
					continue
				var kj: float = k - 0.045 * float(j + 1)
				(x2 as Sprite3D).visible = kj > 0.0
				if kj > 0.0:
					(x2 as Sprite3D).position = _wave_pos(a, b, kj)
					_col(x2, SEA.lerp(FOAM, 0.2), 0.85 - 0.12 * float(j))
			## ㊳ 水滴拖尾每秒 100
			wv["drip_acc"] = float(wv["drip_acc"]) + dt * 12.0
			while float(wv["drip_acc"]) >= 1.0:
				wv["drip_acc"] = float(wv["drip_acc"]) - 1.0
				_add("drip", _spr(TD + "drop.png", pos, _rr(0.1, 0.2), false, false, SEA),
					{"p0": pos, "vel": Vector3(_rr(-0.8, 0.8), _rr(0.0, 1.0), _rr(-0.8, 0.8)), "life": 0.4, "c": SEA})
		if done and (wv["splashed"] as Array).size() >= arr.size():
			_free(heads)
			_free(trails)
			continue
		keep.append(wv)
	_waves = keep


func _tick_fx(t: float) -> void:
	var keep: Array = []
	for f in _fx:
		var n = f["node"]
		if n == null or not is_instance_valid(n):
			continue
		var el: float = t - float(f["t0"]) - float(f.get("dl", 0.0))
		var life: float = float(f.get("life", 0.5))
		if el < 0.0:
			(n as Node3D).visible = false
			keep.append(f)
			continue
		(n as Node3D).visible = true
		var k: float = clampf(el / life, 0.0, 1.0)
		match str(f["kind"]):
			"splash":
				(n as Sprite3D).frame = mini(5, int(k * 6.0))
				_col(n, Color.WHITE, 1.0 - maxf(0.0, (k - 0.75) / 0.25))
			"pulse":
				var sc: float = lerpf(float(f.get("s0", 0.8)), float(f.get("s1", 1.2)), k)
				if bool(f.get("sx", false)):
					(n as Node3D).scale = Vector3(sc, 1.0, 1.0)
				else:
					(n as Node3D).scale = Vector3.ONE * sc
				_col(n, Color(f.get("c", FOAM)), float(f.get("a", 1.0)) * (1.0 - k * k))
			"bolt":
				(n as Sprite3D).frame = int(f["base"]) + mini(2, int(k * 3.0))
				_col(n, Color.WHITE, 1.0)
			"fog_out":
				var ko: float = 1.0 - pow(1.0 - k, 2.0)
				(n as Node3D).position = (f["p0"] as Vector3) + (f["dir"] as Vector3) * 2.2 * ko
				_col(n, Color.WHITE, float(f["a0"]) * (1.0 - k))
			"drop", "chunk", "shard", "hitdrop", "drip", "spark":
				var vel: Vector3 = f["vel"]
				var p: Vector3 = (f["p0"] as Vector3) + vel * el + Vector3(0.0, -0.5 * GRAV * el * el, 0.0)
				(n as Node3D).position = p
				if str(f["kind"]) == "chunk" or str(f["kind"]) == "shard":
					(n as Sprite3D).frame = (int(el * 10.0) + int(f.get("ph", 0))) % 4
				_col(n, Color(f.get("c", FOAM)), 1.0 - maxf(0.0, (k - 0.6) / 0.4))
				if p.y < 0.0:
					k = 1.0
			"column":
				var hmax: float = float(f["hmax"])
				var h: float = hmax * sin(PI * minf(1.0, k * 1.15))
				(n as Node3D).scale = Vector3(1.0 - 0.3 * k, maxf(0.02, h), 1.0 - 0.3 * k)
				((n as MeshInstance3D).material_override as StandardMaterial3D).uv1_offset = Vector3(el * 1.5, -el * 2.0, 0.0)
				_col(n, FOAM.lerp(SEA, k), 1.0 - k * k)
			"bowl":
				var kb: float = 1.0 - pow(1.0 - k, 2.0)
				(n as Node3D).scale = Vector3(0.5 + 0.8 * kb, maxf(0.02, float(f["hmax"]) * sin(PI * k)), 0.5 + 0.8 * kb)
				((n as MeshInstance3D).material_override as StandardMaterial3D).uv1_offset = Vector3(el * 2.0, 0.0, 0.0)
				_col(n, FOAM, 1.0 - k)
			"wall_out":
				var kw: float = 1.0 - pow(1.0 - minf(1.0, el / (life * 0.8)), 2.5)
				var rm: float = maxf(0.2, float(f["r"]) * (0.1 + 0.9 * kw))
				(n as Node3D).scale = Vector3(rm, maxf(0.02, 1.8 - 1.5 * kw), rm)
				((n as MeshInstance3D).material_override as StandardMaterial3D).uv1_offset = Vector3(-el * 1.2, 0.0, 0.0)
				var add: bool = _is_add(n)
				_col(n, SEA if add else Color.WHITE, (0.5 if add else 0.9) * (1.0 - maxf(0.0, (k - 0.55) / 0.45)))
			"crest":
				var kk: float = clampf(el / (life * 0.75), 0.0, 1.0)
				var rc: float = float(f["r"]) * (0.12 + 0.88 * (1.0 - pow(1.0 - kk, 2.5)))
				(n as Node3D).position = _wp(Vector2(f["c"]) + Vector2(f["dir"]) * rc, 0.0)
				(n as Sprite3D).frame = mini(5, int(k * 6.0))
				_col(n, Color.WHITE, 1.0 - maxf(0.0, (k - 0.7) / 0.3))
			"foam_out":
				var kf: float = 1.0 - pow(1.0 - k, 2.0)
				var rm2: float = lerpf(float(f["r0"]), float(f["r1"]), kf) / _ws()
				(n as Node3D).position = _wp(Vector2(f["c"]) + Vector2(f["dir"]) * rm2, 0.05)
				(n as Sprite3D).frame = int(el * 10.0) % 4
				_col(n, Color.WHITE, 1.0 - k)
			"inflow":
				var ki: float = k * k
				var rp: float = EqArcaneBatch.PESTLE_RADIUS * (1.0 - ki)
				var ai: float = float(f["a"]) + ki * 1.2
				(n as Node3D).position = _wp(Vector2(f["c"]) + Vector2(cos(ai), sin(ai)) * rp, 0.15)
				_col(n, Color(0.75, 0.9, 1.0), sin(PI * k) * 0.9)
			"linger":
				(n as Node3D).scale = Vector3.ONE * (0.7 + 0.3 * clampf(el / 0.15, 0.0, 1.0))
				_col(n, Color(f.get("c", Color.WHITE)), float(f.get("a", 0.8)) * (1.0 - maxf(0.0, (k - 0.45) / 0.55)))
			"mist":
				(n as Node3D).position = (f["p0"] as Vector3) + Vector3(0.0, float(f["vy"]) * el, 0.0)
				(n as Node3D).scale = Vector3.ONE * (0.8 + 0.6 * k)
				_col(n, FOAM, 0.2 * sin(PI * k))
			"bubble":
				(n as Node3D).position = (f["p0"] as Vector3) + Vector3(0.15 * sin(el * 9.0 + float(f["ph"])), float(f["vy"]) * el, 0.0)
				_col(n, FOAM, 0.8 * (1.0 - k))
		if k >= 1.0:
			(n as Node).queue_free()
			continue
		keep.append(f)
	_fx = keep


func clear_all() -> void:
	for run in _runs:
		for k in run["nodes"]:
			_free(run["nodes"][k])
	_runs.clear()
	for wv in _waves:
		_free(wv["heads"])
		_free(wv["trails"])
	_waves.clear()
	for f in _fx:
		_free(f["node"])
	_fx.clear()
	_last_t = -1.0
	_last_u = null   # 换路清场: 不留上一路的单位(verify_lane_carryover)
