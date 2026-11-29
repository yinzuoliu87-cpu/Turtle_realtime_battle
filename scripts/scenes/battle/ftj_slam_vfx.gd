class_name FtjSlamVfx
extends RefCounted
## 143 方天画戟 跃起砸地特效(11-29 逐件审重做)。用户:「这跳起来和落下没有任何特效，是不是太敷衍了」「我们这是金红」「肯定不用翅膀」
##   「你要以设计师的角度一层层的去做」。
## 分层设计表: docs/studies/20261129-方天画戟跃起砸地-分层设计表.md · 参考研究(只学分层 / 节奏 / 亮度分配): docs/studies/20261129-亚恒大赦-参考研究.md
## 十一层: ① 范围圈 ② 蓄力气旋 + 火星 ③ 蓄力核 ④ 起跳爆闪 + 尘环 ⑤ 腾空戟光 ⑥ 顶点横闪 + 落点锁定 ⑦ 俯冲光柱
##         ⑧ 砸地爆光 ⑨ 放射裂纹 ⑩ 烟浪 + 火星 ⑪ 余韵(原有地裂贴图, SpearEqVfx 里放)
## ★半径读 EqSpearBatch.FTJ_SLAM_R(判定), 时长读 FTJ_WIND / FTJ_AIR; 砸地那几层由结算那一步的 slam() 触发 ⇒ 画面落地 = 结算落地。
## ★全部按游戏钟(battle._t)由渲染步 tick() 推进, 不挂 tween; 随机用本次自己的种子, 不碰对局随机流。判定 / 数值不在这里。
const TD := "res://assets/sprites/vfx/ftjfx/"
const HOT := Color(1.0, 0.95, 0.78)       # 金白
const GOLD := Color(1.0, 0.69, 0.25)      # 赤金
const VERM := Color(0.88, 0.25, 0.16)     # 朱红
const SMOKE := Color(0.45, 0.16, 0.10)    # 暗赭红烟(普通混合; 第一版太暗被地裂盖住)
const APEX_H := 4.5                       # 与 SpearEqVfx._tick_leaps 顶点同一个数(米)

var battle
var _fx: Array = []       # {kind, node, t0, ...}
var _runs: Array = []     # 一次跃起 {u, t0, wind, air, pos, nodes{...}, slammed}


func _init(b) -> void:
	battle = b


func _ok() -> bool:
	return battle != null and is_instance_valid(battle._world)


func _spr(name: String, pos3: Vector3, h_m: float, flat: bool, add: bool, col: Color, yaw: float = 0.0) -> Sprite3D:
	var path := TD + name
	if not ResourceLoader.exists(path):
		return null
	var tx: Texture2D = load(path)
	var s := Sprite3D.new()
	s.texture = tx
	s.shaded = false
	s.transparent = true
	s.pixel_size = h_m / float(tx.get_height())
	s.position = pos3
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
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
		s.render_priority = 9
	battle._world.add_child(s)
	return s


func _alpha(s: Sprite3D, a: float) -> void:
	if s.material_override is StandardMaterial3D:
		var m: StandardMaterial3D = s.material_override
		m.albedo_color = Color(m.albedo_color.r, m.albedo_color.g, m.albedo_color.b, clampf(a, 0.0, 1.0))
	else:
		s.modulate.a = clampf(a, 0.0, 1.0)


func _tint(s: Sprite3D, c: Color, a: float) -> void:
	if s.material_override is StandardMaterial3D:
		(s.material_override as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


func _add(kind: String, node: Node, extra: Dictionary) -> void:
	if node == null:
		return
	var f := {"kind": kind, "node": node, "t0": float(battle._t)}
	f.merge(extra)
	_fx.append(f)


func _r_m() -> float:
	return EqSpearBatch.FTJ_SLAM_R * float(battle.WS)


# ════════════════════════════ 入口 ════════════════════════════

## 蓄力开始(EqSpearBatch 发 ftj_wind): 起 ①②③, 并登记这一跳, 之后 ④~⑦ 按时间自己出
func start(u: Dictionary, wind: float, air: float) -> void:
	if not _ok():
		return
	var p2: Vector2 = Vector2(u["pos"])
	var d_m := _r_m() * 2.0
	var run := {"u": u, "t0": float(battle._t), "wind": wind, "air": air, "pos": p2, "nodes": {}, "jumped": false, "apex": false, "dive": false, "slammed": false}
	var nd: Dictionary = run["nodes"]
	nd["ring"] = _spr("ring.png", battle._world_pos(p2, 0.04), d_m * 1.0 / 0.93, true, true, GOLD)
	nd["swirl"] = _spr("swirl.png", battle._world_pos(p2, 0.05), 3.6, true, true, GOLD)   # 第一版 2.2 米读不出在攒劲
	nd["core"] = _spr("glow.png", battle._world_pos(p2, 0.9), 1.0, false, true, SMOKE)
	_runs.append(run)


## 砸地(结算那一步): ⑧⑨⑩
func slam(u: Dictionary) -> void:
	if not _ok():
		return
	var p2: Vector2 = Vector2(u["pos"])
	for run in _runs:
		if is_same(run["u"], u):
			run["slammed"] = true
			p2 = run["pos"]
	var d_m := _r_m() * 2.0
	_add("blast", _spr("flash.png", battle._world_pos(p2, 0.06), d_m * 1.05, true, true, HOT), {"life": 0.55})
	## 爆红: 比范围再大一圈的朱红晕光, 比白核晚一点亮、久一点散(第一版整体偏土黄, 用户要「爆红…我们是金红」)
	_add("bloom", _spr("flash.png", battle._world_pos(p2, 0.05), d_m * 1.35, true, true, VERM), {"life": 0.9})
	_add("blast_up", _spr("flash.png", battle._world_pos(p2, 0.9), d_m * 0.55, false, true, HOT), {"life": 0.25})
	var rs := RandomNumberGenerator.new()
	rs.seed = int(p2.x * 29.0) ^ int(p2.y * 83.0) ^ int(float(battle._t) * 1000.0)
	_add("cracks", _spr("cracks.png", battle._world_pos(p2, 0.07), d_m * 1.02, true, true, GOLD, rs.randf_range(0.0, TAU)), {"life": 1.6})
	for i in range(14):
		var a: float = float(i) / 14.0 * TAU + rs.randf_range(-0.15, 0.15)
		var d := Vector3(cos(a), 0.0, sin(a))
		var pu := _spr("puff.png", battle._world_pos(p2, 0.3), 1.0, false, false, Color(SMOKE.r, SMOKE.g, SMOKE.b, 0.0))
		_add("smoke", pu, {"c": battle._world_pos(p2, 0.3), "d": d, "r0": _r_m() * 0.35, "r1": _r_m() * rs.randf_range(1.05, 1.3),
			"delay": 0.05, "life": rs.randf_range(0.9, 1.2), "sz": rs.randf_range(1.8, 2.6), "a": 0.85})
	for i in range(16):
		var a2: float = rs.randf_range(0.0, TAU)
		var em := _spr("ember.png", battle._world_pos(p2, 0.3), 0.22, false, true, GOLD)
		_add("ember", em, {"c": battle._world_pos(p2, 0.3), "v": Vector3(cos(a2) * rs.randf_range(3.0, 7.0), rs.randf_range(3.0, 6.0), sin(a2) * rs.randf_range(3.0, 7.0)),
			"life": rs.randf_range(0.5, 0.9)})


# ════════════════════════════ 推进 ════════════════════════════

func tick() -> void:
	if _fx.is_empty() and _runs.is_empty():
		return
	if not _ok():
		_fx.clear()
		_runs.clear()
		return
	var now := float(battle._t)
	var keep_r: Array = []
	for run in _runs:
		if _tick_run(run, now):
			keep_r.append(run)
		else:
			_free_run(run)
	_runs = keep_r
	var keep: Array = []
	for f in _fx:
		var n = f["node"]
		if n == null or not is_instance_valid(n):
			continue
		if _step(f, n, now - float(f["t0"])):
			keep.append(f)
		else:
			(n as Node).queue_free()
	_fx = keep


## 一次跃起的持续层(①②③⑤⑥⑦), 返回 false = 收掉
func _tick_run(run: Dictionary, now: float) -> bool:
	var u: Dictionary = run["u"]
	var el: float = now - float(run["t0"])
	var wind: float = run["wind"]
	var air: float = run["air"]
	var p2: Vector2 = run["pos"]
	var nd: Dictionary = run["nodes"]
	if bool(run["slammed"]) or not u.get("alive", false) or el > wind + air + 0.5:
		return false
	var kw: float = clampf(el / wind, 0.0, 1.0)
	## ① 范围圈: 0.2 秒铺开, 越蓄越亮, 轻微呼吸
	var ring = nd.get("ring")
	if ring != null and is_instance_valid(ring):
		var grow: float = 1.0 - pow(1.0 - clampf(el / 0.2, 0.0, 1.0), 3.0)
		(ring as Sprite3D).scale = Vector3.ONE * lerpf(0.7, 1.0, grow)
		var breath: float = 0.85 + 0.15 * sin(now * 9.0)
		var lit: float = lerpf(0.35, 0.8, clampf(el / (wind + air), 0.0, 1.0))
		_tint(ring, GOLD.lerp(VERM, clampf(el / (wind + air), 0.0, 1.0) * 0.5), lit * breath * grow)
	## ② 蓄力气旋: 越转越快越亮, 起跳那一刻收掉
	var sw = nd.get("swirl")
	if sw != null and is_instance_valid(sw):
		if el < wind:
			(sw as Sprite3D).rotation.y -= 0.02 + 0.22 * kw * kw
			(sw as Sprite3D).scale = Vector3.ONE * lerpf(1.2, 0.85, kw)
			_alpha(sw, lerpf(0.25, 0.95, kw))
		else:
			_alpha(sw, 0.0)
	## 蓄力期每 1/14 秒一颗火星: 按格子号补齐(渲染步频率不同也一样多), 种子与 t0 都按格子号(11-29 直播一致)。
	##   补齐放在「还在蓄力」判断外面、格子号封顶到起跳前最后一格 ⇒ 某一帧从蓄力直接跨进腾空, 跨过去的那几颗照样补上
	##   (原来只在 el < wind 那几帧补, 服务器与观战端谁先跨过起跳就差一颗 —— verify_stream_parity 全量普查 8 / 7)
	var bi: int = mini(int(el * 14.0), int(ceil(wind * 14.0)) - 1)
	var lb: int = int(nd.get("ember_bi", 0))
	while lb < bi:
		lb += 1
		var rs := RandomNumberGenerator.new()
		rs.seed = lb * 7919 ^ int(p2.x)
		var a: float = rs.randf_range(0.0, TAU)
		var off := Vector2(cos(a), sin(a)) * rs.randf_range(20.0, 46.0)
		var em := _spr("ember.png", battle._world_pos(p2 + off, 0.1), 0.18, false, true, GOLD)
		_add("rise", em, {"c": battle._world_pos(p2 + off, 0.1), "life": 0.6, "t0": float(run["t0"]) + float(lb) / 14.0})
	nd["ember_bi"] = lb
	## ③ 蓄力核: 暗赭 → 赤金 → 最后 0.15 秒金白最亮; 跟着身体
	var core = nd.get("core")
	if core != null and is_instance_valid(core):
		var body: Vector3 = battle._world_pos(Vector2(u["pos"]), 0.9) + (u.get("_slam_voff", Vector3.ZERO) as Vector3)
		(core as Sprite3D).position = body
		if el < wind:
			var c: Color = SMOKE.lerp(GOLD, clampf(kw / 0.83, 0.0, 1.0))
			if kw > 0.83:
				c = GOLD.lerp(HOT, (kw - 0.83) / 0.17)
			(core as Sprite3D).scale = Vector3.ONE * lerpf(1.2, 3.2, kw)
			_tint(core, c, lerpf(0.3, 1.0, kw))
		else:
			## ⑤ 腾空: 变成跟身体走的金色光晕, 比蓄力暗一档(亮度留给起跳和砸地)
			(core as Sprite3D).scale = Vector3.ONE * 1.6
			_tint(core, GOLD, 0.55)
	## ④ 起跳爆闪 + 尘环(一次)
	if el >= wind and not bool(run["jumped"]):
		run["jumped"] = true
		_add("pop", _spr("star.png", battle._world_pos(p2, 0.4), 2.6, false, true, HOT), {"life": 0.25})
		_add("pop", _spr("flash.png", battle._world_pos(p2, 0.06), 2.4, true, true, HOT), {"life": 0.22})
		for i in range(8):
			var a3: float = float(i) / 8.0 * TAU
			var pu := _spr("puff.png", battle._world_pos(p2, 0.2), 1.0, false, false, Color(0.55, 0.45, 0.36, 0.0))
			_add("smoke", pu, {"c": battle._world_pos(p2, 0.2), "d": Vector3(cos(a3), 0.0, sin(a3)), "r0": 0.3, "r1": 1.6,
				"delay": 0.0, "life": 0.55, "sz": 0.9, "a": 0.55})
		nd["trail"] = _spr("beam.png", battle._world_pos(p2, 0.0), 1.0, false, true, GOLD)
	## ⑤ 腾空戟光: 地面到身体一道竖向金色拖光, 随高度拉长、渐淡
	var tr = nd.get("trail")
	if tr != null and is_instance_valid(tr):
		var hy: float = float((u.get("_slam_voff", Vector3.ZERO) as Vector3).y)
		var ka: float = clampf((el - wind) / air, 0.0, 1.0)
		if ka < 0.6 and hy > 0.05:
			(tr as Sprite3D).flip_v = true   # 亮端在上(跟着身体), 往地面渐隐
			(tr as Sprite3D).scale = Vector3(2.2, 1.0, 1.0)   # 第一版太细
			(tr as Sprite3D).pixel_size = maxf(0.05, hy + 0.6) / 256.0
			(tr as Sprite3D).position = battle._world_pos(p2, (hy + 0.6) * 0.5)
			_alpha(tr, 0.75 * (1.0 - ka / 0.6))
		else:
			_alpha(tr, 0.0)
	## ⑥ 顶点横闪 + 落点锁定(悬停开始那一刻)
	if el >= wind + air * 0.45 and not bool(run["apex"]):
		run["apex"] = true
		_add("lens", _spr("lens.png", battle._world_pos(p2, 0.9 + APEX_H), 0.9, false, true, HOT), {"life": 0.3})
		nd["mark"] = _spr("glow.png", battle._world_pos(p2, 0.08), 0.9, true, true, VERM)
		nd["mark_ring"] = _spr("ring.png", battle._world_pos(p2, 0.07), 1.3, true, true, VERM)
	for key in ["mark", "mark_ring"]:
		var mk = nd.get(key)
		if mk != null and is_instance_valid(mk):
			var pulse: float = 0.75 + 0.25 * sin(now * 22.0)
			_alpha(mk, pulse)
	## ⑦ 俯冲光柱: 下落最后 0.2 秒, 从天到地, 底端最亮, 随人往下收短
	if el >= wind + air - 0.2 and not bool(run["dive"]):
		run["dive"] = true
		nd["pillar"] = _spr("beam.png", battle._world_pos(p2, 0.0), 1.0, false, true, GOLD.lerp(HOT, 0.4))
	var pl = nd.get("pillar")
	if pl != null and is_instance_valid(pl):
		var hy2: float = float((u.get("_slam_voff", Vector3.ZERO) as Vector3).y)
		var top: float = maxf(hy2 + 2.5, 0.5)
		(pl as Sprite3D).pixel_size = top / 256.0
		(pl as Sprite3D).position = battle._world_pos(p2, top * 0.5)
		(pl as Sprite3D).scale = Vector3(4.5, 1.0, 1.0)   # 第一版 2.2 太细
		_alpha(pl, 1.0)
	return true


func _free_run(run: Dictionary) -> void:
	for k in run["nodes"]:
		var n = run["nodes"][k]
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()


## 一次性小件, 返回 false = 收掉
func _step(f: Dictionary, n, el: float) -> bool:
	var e2: float = el - float(f.get("delay", 0.0))
	if e2 < 0.0:
		return true
	var q: float = e2 / float(f["life"])
	if q >= 1.0:
		return false
	match str(f["kind"]):
		"pop":
			(n as Sprite3D).scale = Vector3.ONE * lerpf(0.6, 1.3, minf(q * 3.0, 1.0))
			_alpha(n, 1.0 - q * q)
		"lens":
			(n as Sprite3D).scale = Vector3(lerpf(0.4, 1.6, minf(q * 4.0, 1.0)), 1.0, 1.0)
			_alpha(n, 1.0 - q)
		"rise":
			(n as Sprite3D).position = Vector3(f["c"]) + Vector3.UP * (q * 1.4)
			_alpha(n, sin(q * PI))
		"blast":
			## 砸地爆光: 金白 → 赤金 → 朱红, 先猛后收
			var c: Color = HOT.lerp(GOLD, minf(q * 4.0, 1.0)).lerp(VERM, clampf(q * 2.5 - 0.4, 0.0, 1.0))
			(n as Sprite3D).scale = Vector3.ONE * lerpf(0.55, 1.0, 1.0 - pow(1.0 - minf(q * 3.0, 1.0), 3.0))
			_tint(n, c, (1.0 - q) * 0.95)
		"bloom":
			(n as Sprite3D).scale = Vector3.ONE * lerpf(0.7, 1.05, 1.0 - pow(1.0 - minf(q * 2.0, 1.0), 2.0))
			_alpha(n, sin(minf(q * 3.0, 1.0) * PI * 0.5) * (1.0 - q) * 0.95)
		"blast_up":
			(n as Sprite3D).scale = Vector3.ONE * lerpf(0.6, 1.4, q)
			_alpha(n, (1.0 - q) * 0.9)
		"cracks":
			## 0.15 秒从中心冲到边(缩放), 之后金 → 朱红慢慢暗
			(n as Sprite3D).scale = Vector3.ONE * minf(1.0, 0.25 + e2 / 0.15 * 0.75)
			_tint(n, GOLD.lerp(VERM, minf(q * 1.6, 1.0)), (1.0 - q * q) * 0.95)
		"smoke":
			var k: float = 1.0 - pow(1.0 - q, 2.2)
			var r: float = lerpf(float(f["r0"]), float(f["r1"]), k)
			(n as Sprite3D).position = Vector3(f["c"]) + Vector3(f["d"]) * r + Vector3.UP * (0.15 * q)
			(n as Sprite3D).scale = Vector3.ONE * float(f["sz"]) * (0.7 + 0.6 * q)
			_alpha(n, sin(minf(q * 2.2, 1.0) * PI * 0.5) * (1.0 - q) * float(f.get("a", 0.8)) * 1.4)
		"ember":
			var v: Vector3 = f["v"]
			(n as Sprite3D).position = Vector3(f["c"]) + Vector3(v.x, 0.0, v.z) * e2 + Vector3.UP * (v.y * e2 - 9.0 * e2 * e2)
			_alpha(n, 1.0 - q)
	return true


func clear_all() -> void:
	for run in _runs:
		_free_run(run)
	_runs.clear()
	for f in _fx:
		var n = f["node"]
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	_fx.clear()
