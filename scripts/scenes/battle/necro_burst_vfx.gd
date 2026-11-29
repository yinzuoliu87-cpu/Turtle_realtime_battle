class_name NecroBurstVfx
extends RefCounted
## 032 骨哨【尸爆】的分层演出(11-29 逐件审重做)。审时记下的问题: 原来只有程序画的绿圈 + 几粒骨渣, 招牌爆炸太单薄。
## 分层设计表: docs/studies/20261129-骨哨尸爆-分层设计表.md · 参考研究(只学节拍 / 分层): docs/studies/20261129-暗黑尸爆-参考研究.md
## 七层(编号同设计表): ① 亮核闪光 ② 爆团(序列帧) ③ 骨片外溅 ④ 尸气环(外沿 = 判定半径) ⑤ 腐气团外推 ⑥ 魂骷髅升起 ⑦ 地面残迹
## ★由死亡结算那一步调 burst()(同一帧对半径内敌人结算真伤) ⇒ 画面炸 = 结算炸; 半径读结算传进来的那个数, 不另存一份。
## ★全部按游戏钟 battle._t 由渲染步推进(BattleVfx._juice_decay 里调 tick()), 不挂 tween; 随机用自己的种子, 不碰对局随机流。
## ★只用贴图 Sprite3D; 变的只有 transform / frame / modulate / 材质 albedo_color ⇒ 观战录流照样同步。
const TD := "res://assets/sprites/vfx/necrofx/"
const BD := "res://assets/sprites/vfx/ftjfx/"     # 底层元素(爆光 / 星芒 / 烟团 / 火星)与 143 共用(§10.5)
const HOT := Color(0.90, 1.0, 0.84)       # 亮核 淡绿白
const MAIN := Color(0.49, 1.0, 0.54)      # 主色
const GAS := Color(0.17, 0.33, 0.18)      # 腐气(普通混合)
const BURST_N := 10
const BURST_PLAY := 9                     # 最后一帧几乎全空, 只放前 9 帧
const BURST_LIFE := 0.56
const WAVE_RIM := 0.95                    # wave.png 外沿亮边在贴图半径的 95% 处 ⇒ 这一圈 = 判定半径
const GRAV := 15.0

var battle
var _fx: Array = []
var _rng := RandomNumberGenerator.new()


func _init(b) -> void:
	battle = b
	_rng.seed = 3203


func _ok() -> bool:
	return battle != null and battle.get("_world") != null and is_instance_valid(battle._world)


func _tex(path: String) -> Texture2D:
	return load(path) if ResourceLoader.exists(path) else null


func _spr(path: String, h_m: float, col: Color, prio: int, hf: int = 1, vf: int = 1, flat: bool = false) -> Sprite3D:
	var tx := _tex(path)
	if tx == null:
		return null
	var s := Sprite3D.new()
	s.texture = tx
	s.hframes = hf
	s.vframes = vf
	s.shaded = false
	s.transparent = true
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	s.pixel_size = h_m / float(tx.get_height() / vf)
	if flat:
		s.axis = Vector3.AXIS_Y
		s.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	else:
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.no_depth_test = true
	s.render_priority = prio
	s.modulate = col
	battle._world.add_child(s)
	return s


func _glow(path: String, h_m: float, col: Color, flat: bool = false) -> Sprite3D:
	var tx := _tex(path)
	if tx == null:
		return null
	var s := Sprite3D.new()
	s.texture = tx
	s.shaded = false
	s.transparent = true
	s.pixel_size = h_m / float(tx.get_height())
	var m := StandardMaterial3D.new()
	m.albedo_texture = tx
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.no_depth_test = true
	if flat:
		s.axis = Vector3.AXIS_Y
		s.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	else:
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.billboard_keep_scale = true
	m.render_priority = 12
	s.material_override = m
	battle._world.add_child(s)
	return s


static func _set_a(s: Sprite3D, a: float) -> void:
	a = clampf(a, 0.0, 1.0)
	if s.material_override is StandardMaterial3D:
		var m: StandardMaterial3D = s.material_override
		m.albedo_color = Color(m.albedo_color.r, m.albedo_color.g, m.albedo_color.b, a)
	else:
		s.modulate.a = a


func _add(kind: String, node: Sprite3D, extra: Dictionary) -> void:
	if node == null:
		return
	var f := {"kind": kind, "node": node, "t0": float(battle._t)}
	f.merge(extra)
	_fx.append(f)
	_step(f, node, 0.0)          # 出生这一帧就摆好位置 / 透明度(否则渲染前那一帧会在世界原点闪一下)


# ════════════════════════════ 入口 ════════════════════════════

## 骷髅死亡那一步(结算同一帧)调: pos2d = 尸体位置, radius = 判定半径(码)
func burst(pos2d: Vector2, radius: float) -> void:
	if not _ok():
		return
	var R: float = radius * float(battle.WS)                 # 判定半径(米)
	var g0: Vector3 = battle._world_pos(pos2d, 0.0)
	var up := Vector3.UP
	_rng.seed = int(pos2d.x * 31.0) ^ int(pos2d.y * 97.0) ^ int(float(battle._t) * 1000.0)
	## ① 亮核闪光: 尸体位置一下淡绿白爆光 + 星芒, 0.2 秒; 地上同时一片淡绿光(半个范围)
	_add("flash", _glow(BD + "flash.png", 3.0, HOT), {"p": g0 + up * 0.9, "life": 0.20, "s0": 0.5, "s1": 1.5})
	_add("flash", _glow(BD + "star.png", 3.4, HOT), {"p": g0 + up * 0.9, "life": 0.14, "s0": 0.6, "s1": 1.3})
	_add("flash", _glow(BD + "flash.png", R * 1.1, MAIN, true), {"p": g0 + up * 0.05, "life": 0.28, "s0": 0.6, "s1": 1.0})
	## ② 爆团: 9 帧序列, 0.56 秒 —— 亮核 → 鼓成一团腐气 → 中心掏空成环 → 碎成烟丝
	_add("burst", _spr(TD + "burst.png", 4.2, Color(1, 1, 1, 0.95), 11, BURST_N), {"p": g0 + up * 1.0, "life": BURST_LIFE})
	## ④ 尸气环: 0.22 秒从中心冲到判定半径(外沿亮边 = 半径), 停住翻滚, 0.65 秒起淡出
	var wv := _spr(TD + "wave.png", 2.0 * R / WAVE_RIM, Color(1, 1, 1, 0.0), -2, 1, 1, true)
	_add("wave", wv, {"p": g0 + up * 0.04, "life": 1.35, "yaw": _rng.randf_range(0.0, TAU)})
	## ⑦ 地面残迹: 0.1 秒后出现, 2.4 秒淡掉
	var st := _spr(TD + "stain.png", R * 1.0, Color(1, 1, 1, 0.0), -3, 1, 1, true)
	if st != null:
		st.rotation.y = _rng.randf_range(0.0, TAU)
	_add("stain", st, {"p": g0 + up * 0.03, "life": 2.4, "delay": 0.08})
	## ③ 骨片: 14 片朝四面八方抛出, 落在 0.35~0.95 个半径上, 翻滚, 落地后躺 0.3 秒淡掉
	for i in range(14):
		var a: float = float(i) / 14.0 * TAU + _rng.randf_range(-0.2, 0.2)
		var dist: float = R * _rng.randf_range(0.35, 0.95)
		var vy: float = _rng.randf_range(4.5, 7.0)
		var h0 := 1.0
		var tf: float = (vy + sqrt(vy * vy + 2.0 * GRAV * h0)) / GRAV    # 落地时刻
		var bn := _spr(TD + "bones.png", _rng.randf_range(0.42, 0.62), Color(1, 1, 1, 1), 12, 4, 4)
		if bn == null:
			continue
		bn.flip_h = _rng.randf() < 0.5
		_add("bone", bn, {"p": g0 + up * h0, "d": Vector3(cos(a), 0.0, sin(a)), "vh": dist / tf, "vy": vy, "tf": tf,
			"gy": g0.y, "life": tf + 0.45, "row": _rng.randi_range(0, 3), "spin": _rng.randf_range(10.0, 18.0), "ph": _rng.randi_range(0, 3)})
	## ⑤ 腐气团: 10 团从中心推到 0.75 个半径, 越推越大越淡
	for i in range(10):
		var a2: float = (float(i) + 0.5) / 10.0 * TAU + _rng.randf_range(-0.25, 0.25)
		var pu := _spr(BD + "puff.png", 1.0, Color(GAS.r, GAS.g, GAS.b, 0.0), 10)
		_add("gas", pu, {"p": g0 + up * 0.5, "d": Vector3(cos(a2), 0.0, sin(a2)), "r1": R * _rng.randf_range(0.6, 0.85),
			"life": _rng.randf_range(0.9, 1.15), "sz": _rng.randf_range(1.6, 2.3), "delay": 0.04})
	## ⑥ 魂骷髅: 0.1 秒后从尸体上冒出, 张嘴往上飘 1.6 米、从下往上散掉
	_add("skull", _spr(TD + "skull.png", 1.7, Color(1, 1, 1, 0.0), 13, 6), {"p": g0 + up * 1.2, "life": 0.95, "delay": 0.1})


# ════════════════════════════ 推进 ════════════════════════════

func tick() -> void:
	if _fx.is_empty():
		return
	if not _ok():
		clear_all()
		return
	var now := float(battle._t)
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


func _step(f: Dictionary, n, el: float) -> bool:
	var s: Sprite3D = n
	var e2: float = el - float(f.get("delay", 0.0))
	var p0: Vector3 = f["p"]
	if e2 < 0.0:
		s.position = p0
		_set_a(s, 0.0)
		return true
	var q: float = e2 / float(f["life"])
	if q >= 1.0:
		return false
	match str(f["kind"]):
		"flash":
			s.position = p0
			s.scale = Vector3.ONE * lerpf(float(f["s0"]), float(f["s1"]), 1.0 - pow(1.0 - q, 2.0))
			_set_a(s, 1.0 - q)
		"burst":
			s.position = p0
			s.frame = mini(BURST_PLAY - 1, int(q * float(BURST_PLAY)))
			_set_a(s, 0.95)
		"wave":
			s.position = p0
			var k: float = clampf(e2 / 0.22, 0.0, 1.0)
			s.scale = Vector3.ONE * lerpf(0.22, 1.0, 1.0 - pow(1.0 - k, 3.0))
			s.rotation.y = float(f["yaw"]) + e2 * 0.6          # 烟带慢慢翻滚(转)
			_set_a(s, 0.92 * minf(1.0, e2 / 0.06) * (1.0 - smoothstep(0.48, 1.0, q)))
		"stain":
			s.position = p0
			s.scale = Vector3.ONE * lerpf(0.55, 1.0, minf(1.0, e2 / 0.18))
			_set_a(s, 0.85 * minf(1.0, e2 / 0.1) * (1.0 - smoothstep(0.6, 1.0, q)))
		"bone":
			## 抛物线(按游戏钟算): 落地后躺着、0.45 秒内淡掉
			var tf: float = f["tf"]
			var tt: float = minf(e2, tf)
			var y: float = maxf(float(f["gy"]) + 0.06, p0.y + float(f["vy"]) * tt - 0.5 * GRAV * tt * tt)
			s.position = Vector3(p0.x, y, p0.z) + Vector3(f["d"]) * float(f["vh"]) * tt
			if e2 < tf:
				s.frame = int(f["row"]) * 4 + (int(f["ph"]) + int(e2 * float(f["spin"]))) % 4
			_set_a(s, 1.0 if e2 < tf else 1.0 - (e2 - tf) / maxf(0.01, float(f["life"]) - tf))
		"gas":
			var kk: float = 1.0 - pow(1.0 - q, 2.4)
			s.position = p0 + Vector3(f["d"]) * float(f["r1"]) * kk + Vector3.UP * (0.25 * q)
			s.scale = Vector3.ONE * float(f["sz"]) * (0.55 + 0.75 * q)
			_set_a(s, 0.78 * sin(minf(q * 2.5, 1.0) * PI * 0.5) * (1.0 - q))
		"skull":
			s.position = p0 + Vector3.UP * (1.6 * (1.0 - pow(1.0 - q, 1.6)))
			s.frame = mini(5, int(q * 6.0))
			s.scale = Vector3.ONE * lerpf(0.75, 1.15, minf(1.0, q * 3.0))
			_set_a(s, 0.95 * minf(1.0, q / 0.12))
	return true


func live_count(kind: String = "") -> int:
	var n := 0
	for f in _fx:
		if (kind == "" or str(f["kind"]) == kind) and is_instance_valid(f["node"]):
			n += 1
	return n


func clear_all() -> void:
	for f in _fx:
		var n = f["node"]
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	_fx.clear()
