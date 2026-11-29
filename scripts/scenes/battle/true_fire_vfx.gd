class_name TrueFireVfx
extends RefCounted
## 022 燃烧瓶【真火】状态的分层演出(11-29 逐件审重做)。审时记下的问题: 原来是一张实心浅橙火团, 压在立绘上把敌人整个盖住。
## 分层设计表: docs/studies/20261129-燃烧瓶真火-分层设计表.md · 参考研究(只学分层 / 节奏): docs/studies/20261129-布兰德炽热之焰-参考研究.md
## 七层: ① 点燃闪 ② 脚下焦痕火圈(锚点, 走 _follow_vfx 循环到 true_fire_until) ③ 火舌(招牌: 身体边缘一簇簇冒、各自升起烧完, 前后两层)
##       ④ 身体烧灼光 ⑤ 火星 ⑥ 黑烟 ⑦ 熄灭烟; 再挨一瓶(true_fire_until 往后推)⇒ 再闪一次 ①。
## ★人要看得见: 火舌只在轮廓边上和头顶冒、半透明、短命; 身体正中只有一层很淡的叠加暖光。
## ★全部由渲染步按游戏钟 battle._t 推进(BattleVfx._juice_decay 里调 tick()), 不挂 tween; 随机用自己的种子, 不碰对局随机流。
## ★只用贴图 Sprite3D; 变的只有 transform / frame / modulate / 材质 albedo_color ⇒ 观战录流照样同步。结算 / 数值不在这里。
const TD := "res://assets/sprites/vfx/truefirefx/"
const BD := "res://assets/sprites/vfx/ftjfx/"     # 底层元素(柔光 / 爆光 / 星芒 / 火星 / 烟团)与 143 共用(§10.5)
const HOT := Color(1.0, 0.93, 0.70)
const GOLD := Color(1.0, 0.64, 0.22)
const EMBER := Color(1.0, 0.55, 0.16)
const SMOKE := Color(0.20, 0.14, 0.11)
const TONGUE_N := 8          # tongue.png 每行 8 帧(一条火舌的一生), 两行 = 两种卷向
const SCORCH_N := 6          # scorch.png 6 帧无缝循环
const SCORCH_FPS := 10.0
const SCORCH_D := 2.2        # 脚下火圈直径(米)
const IGNITE_SEC := 0.35     # 点燃那一下火舌加密的时长

var battle
var _burns: Array = []       # 正在烧的 {u, t0, until, anchor, glow, nt, ne, ns}
var _fx: Array = []          # 一次性的粒子 {kind, node, t0, life, ...}
var _rng := RandomNumberGenerator.new()
static var _box_cache := {}


func _init(b) -> void:
	battle = b
	_rng.seed = 2202


func _ok() -> bool:
	return battle != null and battle.get("_world") != null and is_instance_valid(battle._world)


func _tex(path: String) -> Texture2D:
	return load(path) if ResourceLoader.exists(path) else null


## 普通混合的公告板 / 贴地片(modulate 管颜色和透明); prio < 0 ⇒ 画在立绘后面
func _spr(path: String, h_m: float, col: Color, prio: int, hf: int = 1, vf: int = 1, flat: bool = false, bottom: bool = false) -> Sprite3D:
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
	if bottom:
		s.offset = Vector2(0.0, float(tx.get_height() / vf) * 0.5)   # 原点 = 底边(火舌从这一点往上长)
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


## 叠加发光的公告板(只给亮核 / 火星 / 暖光用; 透明度走 albedo_color.a)
func _glow(path: String, h_m: float, col: Color) -> Sprite3D:
	var tx := _tex(path)
	if tx == null:
		return null
	var s := Sprite3D.new()
	s.texture = tx
	s.shaded = false
	s.transparent = true
	s.pixel_size = h_m / float(tx.get_height())
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	var m := StandardMaterial3D.new()
	m.albedo_texture = tx
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.no_depth_test = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.render_priority = 10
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


## 身体框(米): {h = 画到的高度, w = 画到的宽度, foot = 画到的最低点离脚底}。量立绘第一帧有画的部分(按贴图缓存), 量不到用龟的常见尺寸。
func body_box(u: Dictionary) -> Dictionary:
	var sp = u.get("sprite", null)
	if not is_instance_valid(sp) or not (sp is Sprite3D) or (sp as Sprite3D).texture == null:
		return {"h": 1.7, "w": 1.5, "foot": 0.0}
	var s3: Sprite3D = sp
	var tex: Texture2D = s3.texture
	var fw: int = tex.get_width() / maxi(1, s3.hframes)
	var fh: int = tex.get_height() / maxi(1, s3.vframes)
	var key := "%s|%d|%d" % [str(tex.get_rid().get_id()), fw, fh]
	if not _box_cache.has(key):
		var used := Rect2i(0, int(fh * 0.25), fw, int(fh * 0.75))
		var img: Image = tex.get_image()
		if img != null:
			if img.is_compressed():
				img.decompress()
			var r: Rect2i = img.get_region(Rect2i(0, 0, fw, fh)).get_used_rect()
			if r.size.y > 0:
				used = r
		_box_cache[key] = used
	var ur: Rect2i = _box_cache[key]
	var px: float = s3.pixel_size * s3.scale.y
	var foot_y: float = battle._world_pos(Vector2(u["pos"]), float(u.get("height", 0.0))).y
	## 居中的 Sprite3D: 第 row 行(从顶数)的世界高度 = 中心 + (帧高/2 − row + offset.y) × 像素尺寸
	var bot: float = s3.global_position.y + (float(fh) * 0.5 - float(ur.end.y) + s3.offset.y) * px
	return {"h": maxf(0.6, float(ur.size.y) * px), "w": maxf(0.5, float(ur.size.x) * s3.pixel_size * s3.scale.x), "foot": bot - foot_y}


func _right() -> Vector3:
	var b: Basis = battle._vfx.cam_basis()
	var r := Vector3(b.x.x, 0.0, b.x.z)
	return r.normalized() if r.length() > 0.01 else Vector3.RIGHT


func _foot(u: Dictionary) -> Vector3:
	return battle._world_pos(Vector2(u["pos"]), float(u.get("height", 0.0)))


# ════════════════════════════ 入口 ════════════════════════════

## BattleVfx.true_fire_aura 建好锚点(② 脚下焦痕火圈, 它管 true_fire_until 到期)之后调这里, 起其余各层
func attach(u: Dictionary, anchor: Sprite3D) -> void:
	if not _ok():
		return
	for bn in _burns:
		if is_same(bn["u"], u):
			bn["anchor"] = anchor
			bn["until"] = float(u.get("true_fire_until", 0.0))
			_ignite(bn)
			return
	var bn := {"u": u, "t0": float(battle._t), "until": float(u.get("true_fire_until", 0.0)), "anchor": anchor,
		"glow": _glow(BD + "glow.png", 1.0, GOLD), "nt": float(battle._t), "ne": float(battle._t), "ns": float(battle._t) + 0.2, "ig": float(battle._t)}
	## ↑ 排期从点燃这一刻起(原来写 0.0 = 「马上来一条」; 改成按排期补齐后 0.0 会从开局补起, 每次渲染步补 12 条 ⇒
	##   补到现在要几轮取决于渲染步多密, 服务器与观战端场上粒子数就对不上 —— 11-29 verify_stream_parity 全量普查)
	_burns.append(bn)
	if bn["glow"] != null:
		(bn["glow"] as Sprite3D).position = _foot(u) + Vector3.UP * 0.8
		_set_a(bn["glow"], 0.0)              # 下一次 tick 才摆到身上 ⇒ 这之前不露
	_ignite(bn)


## 锚点贴图(给 BattleVfx 建; 循环帧数 / 帧率读本类常量)
func make_anchor() -> Sprite3D:
	if not _ok():
		return null
	var s := _spr(TD + "scorch.png", SCORCH_D, Color(1, 1, 1, 0.9), -2, SCORCH_N, 1, true)
	return s


## ① 点燃: 身上一下金白爆闪 + 星芒, 接下来 IGNITE_SEC 秒火舌加密加大
func _ignite(bn: Dictionary) -> void:
	var u: Dictionary = bn["u"]
	var bx := body_box(u)
	var c: Vector3 = _foot(u) + Vector3.UP * (float(bx["foot"]) + float(bx["h"]) * 0.5)
	var fl := _glow(BD + "flash.png", float(bx["h"]) * 1.5, HOT)
	if fl != null:
		fl.position = c
		_fx.append({"kind": "flash", "node": fl, "t0": float(battle._t), "life": 0.22, "u": u, "dy": float(bx["foot"]) + float(bx["h"]) * 0.5})
	var st := _glow(BD + "star.png", float(bx["h"]) * 1.1, GOLD)
	if st != null:
		st.position = c
		_fx.append({"kind": "flash", "node": st, "t0": float(battle._t), "life": 0.16, "u": u, "dy": float(bx["foot"]) + float(bx["h"]) * 0.5})
	bn["ig"] = float(battle._t)


# ════════════════════════════ 推进 ════════════════════════════

func tick() -> void:
	if _burns.is_empty() and _fx.is_empty():
		return
	if not _ok():
		clear_all()
		return
	var now := float(battle._t)
	var keep_b: Array = []
	for bn in _burns:
		if _tick_burn(bn, now):
			keep_b.append(bn)
		else:
			_end_burn(bn)
	_burns = keep_b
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


func _tick_burn(bn: Dictionary, now: float) -> bool:
	var u: Dictionary = bn["u"]
	if not u.get("alive", false) or not is_instance_valid(bn["anchor"]) or now >= float(u.get("true_fire_until", 0.0)):
		return false
	## 又挨一瓶(到期时刻往后推了)⇒ 再点一次
	var un: float = float(u.get("true_fire_until", 0.0))
	if un > float(bn["until"]) + 0.05:
		bn["until"] = un
		_ignite(bn)
	var bx := body_box(u)
	var H: float = bx["h"]
	var c: Vector3 = _foot(u) + Vector3.UP * (float(bx["foot"]) + H * 0.48)
	## ④ 身体烧灼光: 很淡的叠加暖光, 不规则地跳(两个不成倍数的正弦叠)
	var gl = bn["glow"]
	if gl != null and is_instance_valid(gl):
		(gl as Sprite3D).position = c
		(gl as Sprite3D).pixel_size = (H * 1.35) / 64.0
		var fl: float = 0.5 + 0.3 * sin(now * 13.0) + 0.2 * sin(now * 23.7 + 1.3)
		_set_a(gl, 0.14 + 0.10 * fl)
	var ign: bool = now - float(bn["ig"]) < IGNITE_SEC
	## ③⑤⑥ 按游戏钟排期: 下一条的时刻 = 上一条的排期 + 间隔(不是「现在 + 间隔」), 错过的补上, 粒子的 t0 记排期时刻
	##   ⇒ 服务器(每 2 个 sim 步一次渲染步)与观战端(每帧一次)在同一时刻场上粒子一样多(11-29 verify_stream_parity 全量普查抓到 8 / 6)
	var guard := 0
	while now >= float(bn["nt"]) and guard < 12:
		var tt: float = float(bn["nt"])
		var ig2: bool = tt - float(bn["ig"]) < IGNITE_SEC
		bn["nt"] = tt + (0.03 if ig2 else 0.055)
		_spawn_tongue(u, bx, ig2, tt)
		guard += 1
	guard = 0
	while now >= float(bn["ne"]) and guard < 12:
		var te: float = float(bn["ne"])
		bn["ne"] = te + 0.11
		_spawn_ember(u, bx, te)
		guard += 1
	guard = 0
	while now >= float(bn["ns"]) and guard < 6:
		var ts: float = float(bn["ns"])
		bn["ns"] = ts + 0.32
		_spawn_smoke(u, bx, 1.0, ts)
		guard += 1
	return true


func _end_burn(bn: Dictionary) -> void:
	var gl = bn["glow"]
	if gl != null and is_instance_valid(gl):
		(gl as Node).queue_free()
	var u: Dictionary = bn["u"]
	## ⑦ 熄灭: 活着烧完的 ⇒ 身上冒一股烟收尾(死了的不冒, 阵亡演出自己管)
	if u.get("alive", false) and _ok():
		var bx := body_box(u)
		for i in range(3):
			_spawn_smoke(u, bx, 0.55 + 0.25 * float(i))


## 每颗粒子按它的排期时刻定种子(寿命 / 位置): 服务器与观战端同一时刻出的那颗一模一样, 场上同一时刻一样多。
##   原来共用一个没定种子的 _rng ⇒ 两边寿命各抽各的, 谁先灭不一样(11-29 verify_stream_parity)。
func _seed_at(t0: float, kind: int) -> void:
	_rng.seed = int(roundf(maxf(t0, 0.0) * 1000.0)) * 8 + kind


func _spawn_tongue(u: Dictionary, bx: Dictionary, big: bool, t0: float = -1.0) -> void:
	_seed_at(t0 if t0 >= 0.0 else float(battle._t), 1)
	var H: float = bx["h"]
	var W: float = bx["w"]
	var roll := _rng.randf()
	var xo: float
	var yo: float
	var prio: int = 8
	## 分布照参考(布兰德被动烧在敌人身上: 火集中在脚下和下半身、往外往上炸开, 上半身基本不盖)
	if roll < 0.52:          # 左右轮廓边上、偏下半身(一半画在立绘后面 ⇒ 从身后探出来)
		xo = (1.0 if _rng.randf() < 0.5 else -1.0) * W * _rng.randf_range(0.30, 0.52)
		yo = H * _rng.randf_range(0.0, 0.45)
		if _rng.randf() < 0.5:
			prio = -1
	elif roll < 0.60:        # 偶尔头顶窜一小簇(在身后)
		xo = W * _rng.randf_range(-0.25, 0.25)
		yo = H * _rng.randf_range(0.66, 0.80)
		prio = -1
	else:                    # 脚下一圈(贴地, 前后各一半)
		xo = W * _rng.randf_range(-0.50, 0.50)
		yo = 0.0
		if _rng.randf() < 0.4:
			prio = -1
	var th: float = H * _rng.randf_range(0.30, 0.50) * (1.25 if big else 1.0)
	var row: int = _rng.randi_range(0, 1)
	var s := _spr(TD + "tongue.png", th, Color(1, 1, 1, 0.0), prio, TONGUE_N, 2, false, true)
	if s == null:
		return
	s.flip_h = _rng.randf() < 0.5
	s.frame = row * TONGUE_N
	## 横向拉宽: 贴图里火舌偏细, 第一版实拍读成一根根细针(11-29 自查录像)
	var sx: float = _rng.randf_range(1.7, 2.2)
	s.scale = Vector3(sx, 1.0, 1.0)
	_fx.append({"kind": "tongue", "node": s, "t0": t0 if t0 >= 0.0 else float(battle._t), "life": _rng.randf_range(0.50, 0.72),
		"u": u, "xo": xo, "yo": float(bx["foot"]) + yo, "rise": H * _rng.randf_range(0.22, 0.38), "row": row,
		"a": _rng.randf_range(0.72, 0.88)})


func _spawn_ember(u: Dictionary, bx: Dictionary, t0: float = -1.0) -> void:
	_seed_at(t0 if t0 >= 0.0 else float(battle._t), 2)
	var H: float = bx["h"]
	var W: float = bx["w"]
	var s := _glow(BD + "ember.png", _rng.randf_range(0.10, 0.17), EMBER)
	if s == null:
		return
	_fx.append({"kind": "ember", "node": s, "t0": t0 if t0 >= 0.0 else float(battle._t), "life": _rng.randf_range(0.7, 1.0), "u": u,
		"xo": W * _rng.randf_range(-0.45, 0.45), "yo": float(bx["foot"]) + H * _rng.randf_range(0.2, 0.9),
		"vx": _rng.randf_range(-0.5, 0.5), "vy": _rng.randf_range(1.3, 2.1)})


func _spawn_smoke(u: Dictionary, bx: Dictionary, k: float, t0: float = -1.0) -> void:
	_seed_at(t0 if t0 >= 0.0 else float(battle._t), 3)
	var H: float = bx["h"]
	var s := _spr(BD + "puff.png", H * 0.65 * k, Color(SMOKE.r, SMOKE.g, SMOKE.b, 0.0), -1)
	if s == null:
		return
	_fx.append({"kind": "smoke", "node": s, "t0": t0 if t0 >= 0.0 else float(battle._t), "life": _rng.randf_range(1.0, 1.3), "u": u,
		"xo": float(bx["w"]) * _rng.randf_range(-0.2, 0.2), "yo": float(bx["foot"]) + H * _rng.randf_range(0.85, 1.0),
		"vx": _rng.randf_range(-0.25, 0.25), "vy": _rng.randf_range(0.7, 1.0), "k": k})


## 一次性粒子, 返回 false = 收掉。跟着单位走(相对脚底的偏移), 单位没了就停在原地烧完
func _step(f: Dictionary, n, el: float) -> bool:
	var q: float = el / float(f["life"])
	if q >= 1.0:
		return false
	var s: Sprite3D = n
	var u: Dictionary = f["u"]
	var base: Vector3 = f["last"] if f.has("last") else _foot(u)
	if u.get("alive", false) or not f.has("last"):
		base = _foot(u)
		f["last"] = base
	match str(f["kind"]):
		"flash":
			s.position = base + Vector3.UP * float(f["dy"])
			s.scale = Vector3.ONE * lerpf(0.6, 1.3, minf(q * 2.5, 1.0))
			_set_a(s, 1.0 - q * q)
		"tongue":
			## 8 帧 = 一条火舌的一生; 边升边烧, 头尾 15% 淡入淡出
			s.frame = int(f["row"]) * TONGUE_N + mini(TONGUE_N - 1, int(q * float(TONGUE_N)))
			s.position = base + _right() * float(f["xo"]) + Vector3.UP * (float(f["yo"]) + float(f["rise"]) * q)
			_set_a(s, float(f["a"]) * minf(1.0, q / 0.15) * minf(1.0, (1.0 - q) / 0.2))
		"ember":
			s.position = base + _right() * (float(f["xo"]) + float(f["vx"]) * el + 0.08 * sin(el * 9.0)) + Vector3.UP * (float(f["yo"]) + float(f["vy"]) * el)
			_set_a(s, (1.0 - q) * minf(1.0, q / 0.1))
		"smoke":
			s.position = base + _right() * (float(f["xo"]) + float(f["vx"]) * el) + Vector3.UP * (float(f["yo"]) + float(f["vy"]) * el)
			s.scale = Vector3.ONE * (0.7 + 0.9 * q)
			_set_a(s, 0.55 * sin(q * PI) * minf(1.0, float(f.get("k", 1.0))))
	return true


## 正在烧的层数(测试用: 量「真的有在冒」)
func live_count(kind: String) -> int:
	var n := 0
	for f in _fx:
		if str(f["kind"]) == kind and is_instance_valid(f["node"]):
			n += 1
	return n


func burning(u: Dictionary) -> bool:
	for bn in _burns:
		if is_same(bn["u"], u):
			return true
	return false


func clear_all() -> void:
	for bn in _burns:
		var gl = bn["glow"]
		if gl != null and is_instance_valid(gl):
			(gl as Node).queue_free()
	_burns.clear()
	for f in _fx:
		var n = f["node"]
		if n != null and is_instance_valid(n):
			(n as Node).queue_free()
	_fx.clear()
