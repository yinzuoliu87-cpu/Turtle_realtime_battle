class_name SwordStormVfx
extends RefCounted
## 006 千刃风暴 演出(11-29 重做)。用户 11-28:「这个装备特效比较生硬吧，可能特效需要重做。强度挺适合的，不需要动。」
## 分层设计表: docs/studies/20261129-千刃风暴-分层设计表.md · 参考研究: docs/studies/20261129-艾瑞莉娅先锋之刃-参考研究.md
## 十二层: ① 召唤线 ② 召唤缝 ③ 聚光点 ④ 出剑竖光 ⑤ 剑身 ⑥ 剑身寒光 ⑦ 剑光晕 ⑧ 发射闪
##         ⑨ 拖尾 + 残影 ⑩ 地面前沿带 ⑪ 命中斩光 + 钢屑 ⑫ 收势
## ★判定 / 数值 / 时机全在 EquipSystem._eq_sword_storm, 这里只画。判定协程在各个节点调 begin / rise / brace / turn / launch / front / hit / finish,
##   画面的每一段从「判定走到那一步」起算 ⇒ 剑升起 = 判定出剑那一步, 剑排前沿 = 判定前沿, 斩光 = 结算那一步。
## ★时钟: 每个 sim 步(sim_stepped)推进一次, 每段的钟 = 游戏钟 `_t` 的增量 + 时停里携带者那一份(TimestopSystem.carrier_credit) ——
##   和判定的 `_wait_sim(秒, 携带者)` 同一个口径, 所以时停里携带者放的剑照样升、照样飞。不挂 tween。
## ★只用 Sprite3D, 建好之后只改 变换 / modulate / region_rect / offset / 材质 albedo_color(都在 StreamRecorder.TRACKED 里) ⇒ 观战录流同步。
## ★剑是「沿剑身轴向的公告板」: 剑身方向随转锋走, 剑面始终尽量朝着镜头(任何飞行方向都不会侧成一条线)。
const TD := "res://assets/sprites/vfx/swordstormfx/"
const ICE := Color(0.50, 0.89, 1.0)        # 冷青
const HOT := Color(0.92, 0.97, 1.0)        # 青白
const DEEP := Color(0.23, 0.48, 0.84)      # 钢蓝(拖尾深处)
const SWORD_LEN := 1.9                     # 剑长(米), 龟立绘 2.0 米
const SWORD_PX := 256.0                    # 剑贴图高(像素), 柄头在最下一行
const GLOW_PAD := 16.0                     # sword_glow.png 四周留白(像素), 见 tools/assetgen/sword_storm_tex.py
const TIP_ROWS := 6.0                      # 出生只露剑尖这几行
const RISE_SEC := 0.30                     # 一把剑长出来要多久
const STAGGER := 0.03                      # 从中间往两边错峰
const HOVER := 0.25                        # 后撤时离地高度(米)
const LEAN := -0.244                       # 后撤时往后仰(弧度, 约 14°)
const BRACE_SEC := 0.16                    # 后撤用时(与判定里旧的那条位移同长)
const TRAIL_LEN := 3.2                     # 拖尾最长(米)
const SPEED := 650.0                       # 剑速(码/秒), 与判定一致; 只用于收势那 0.3 秒往前滑
const OUT_SEC := 0.30                      # 收势
const BAND_LEN := 2.2                      # 前沿带沿飞行方向多长(米)
const BAND_YAW := PI * 0.5                 # 前沿带贴图转到「长边横贯整排、v=0 朝前」

var battle
var _runs: Array = []
var _fx: Array = []
var _tex := {}


func _init(b) -> void:
	battle = b
	if b != null and b.has_signal("sim_stepped"):
		b.sim_stepped.connect(_on_step)


func _ok() -> bool:
	return battle != null and is_instance_valid(battle) and is_instance_valid(battle._world)


func _t(name: String) -> Texture2D:
	if not _tex.has(name):
		_tex[name] = load(TD + name)
	return _tex[name]


## 建一个 Sprite3D。mode: "axis" 沿轴公告板(手动摆朝向) / "flat" 贴地 / "bb" 正对镜头。add = 叠加发光(颜色走材质)。
func _spr(name: String, h_m: float, mode: String, add: bool, col: Color, prio: int = 10) -> Sprite3D:
	if not _ok():
		return null
	var tx: Texture2D = _t(name)
	if tx == null:
		return null
	var s := Sprite3D.new()
	s.texture = tx
	s.shaded = false
	s.transparent = true
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	s.pixel_size = h_m / float(tx.get_height())
	if mode == "flat":
		s.axis = Vector3.AXIS_Y
		s.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	elif mode == "bb":
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	else:
		s.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	if add:
		var m := StandardMaterial3D.new()
		m.albedo_texture = tx
		m.albedo_color = Color(col.r, col.g, col.b, 0.0)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
		m.no_depth_test = mode == "flat"
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED if mode == "bb" else BaseMaterial3D.BILLBOARD_DISABLED
		m.billboard_keep_scale = true
		m.render_priority = prio
		s.material_override = m
	else:
		s.modulate = Color(col.r, col.g, col.b, 0.0)
		if mode == "flat":
			s.no_depth_test = true
		s.render_priority = prio
	battle._world.add_child(s)
	return s


func _a(s, a: float) -> void:
	if s == null or not is_instance_valid(s):
		return
	var sp: Sprite3D = s
	if sp.material_override is StandardMaterial3D:
		var m: StandardMaterial3D = sp.material_override
		m.albedo_color = Color(m.albedo_color.r, m.albedo_color.g, m.albedo_color.b, clampf(a, 0.0, 1.0))
	else:
		sp.modulate = Color(sp.modulate.r, sp.modulate.g, sp.modulate.b, clampf(a, 0.0, 1.0))


func _ca(s, c: Color, a: float) -> void:
	if s == null or not is_instance_valid(s):
		return
	var sp: Sprite3D = s
	if sp.material_override is StandardMaterial3D:
		(sp.material_override as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))
	else:
		sp.modulate = Color(c.r, c.g, c.b, clampf(a, 0.0, 1.0))


## 沿轴公告板: 贴图的 +Y(剑尖 / 拖尾头)指向 ax, 贴图面尽量朝着镜头。sx / sy = 横 / 纵拉伸。
func _axis(s, pos: Vector3, ax: Vector3, sx: float = 1.0, sy: float = 1.0) -> void:
	if s == null or not is_instance_valid(s):
		return
	var y: Vector3 = ax.normalized()
	var f: Vector3 = BattleCam.FORWARD
	var x: Vector3 = y.cross(f)
	if x.length() < 0.001:
		x = Vector3.RIGHT
	x = x.normalized()
	var z: Vector3 = x.cross(y)
	if z.dot(f) > 0.0:   # 正面朝镜头(-f)
		x = -x
		z = -z
	(s as Node3D).transform = Transform3D(Basis(x * sx, y * sy, z), pos)


func _place_flat(s, pos: Vector3, yaw: float, sx: float = 1.0, sz: float = 1.0) -> void:
	if s == null or not is_instance_valid(s):
		return
	(s as Node3D).position = pos
	(s as Node3D).rotation = Vector3(0.0, yaw, 0.0)
	(s as Node3D).scale = Vector3(sx, 1.0, sz)


func _free(s) -> void:
	if s != null and is_instance_valid(s):
		(s as Node).queue_free()


static func _eo(k: float) -> float:   # ease out cubic
	var q: float = 1.0 - clampf(k, 0.0, 1.0)
	return 1.0 - q * q * q


static func _ss(k: float) -> float:   # smoothstep
	var q: float = clampf(k, 0.0, 1.0)
	return q * q * (3.0 - 2.0 * q)


# ════════════════════════════ 判定协程调的入口 ════════════════════════════

## 施法那一刻: ① 召唤线 ② 召唤缝 ③ 聚光点(剑数 / 位置 = 判定的剑排)
func begin(u: Dictionary, anchor: Vector2, dir: Vector2, n: int, gap: float, back0: float, back1: float, fly_h: float) -> Dictionary:
	var run := {"u": u, "anchor": anchor, "dir": dir, "perp": Vector2(-dir.y, dir.x), "n": n, "gap": gap,
		"back0": back0, "back1": back1, "fly_h": fly_h, "c": 0.0, "last_t": float(battle._t) if battle != null else 0.0,
		"rise_c": -1.0, "brace_c": -1.0, "turn_c": -1.0, "turn_dur": 0.15, "launch_c": -1.0, "end_c": -1.0,
		"front": -back1, "front_c": 0.0, "dead": false, "swords": [], "line": null, "band": null}
	if not _ok():
		return run
	var d3 := Vector3(dir.x, 0.0, dir.y)
	var yaw: float = -atan2(dir.y, dir.x)
	run["d3"] = d3
	run["yaw"] = yaw
	var line := _spr("line.png", 0.5, "flat", true, ICE, 8)
	run["line"] = line
	var width_m: float = float(n - 1) * gap * float(battle.WS) + 2.4
	run["width_m"] = width_m
	_place_flat(line, battle._world_pos(anchor - dir * back0, 0.05), yaw + PI * 0.5, 0.0, 1.0)
	var mid: float = float(n - 1) / 2.0
	for k in range(n):
		var off: float = (float(k) - mid) * gap
		var stg: float = absf(float(k) - mid) * STAGGER
		var g2: Vector2 = anchor - dir * back0 + run["perp"] * off
		var sd := {"off": off, "stg": stg, "g2": g2}
		sd["slot"] = _spr("slot.png", 0.42, "flat", true, HOT, 9)
		_place_flat(sd["slot"], battle._world_pos(g2, 0.06), yaw, 0.4, 0.0)
		var motes: Array = []
		for _j in range(2):
			motes.append(_spr("mote.png", 0.32, "bb", true, ICE, 11))
		sd["motes"] = motes
		_runs_sword_init(sd)
		run["swords"].append(sd)
	_runs.append(run)
	_step_run(run)
	return run


func _runs_sword_init(sd: Dictionary) -> void:
	for key in ["sword", "glow", "pillar", "glint", "trail", "echo1", "echo2", "flash"]:
		sd[key] = null


## 判定出剑(施法后 0.45 秒那一步): ④ 出剑竖光 ⑤ 剑从缝里升起
func rise(run: Dictionary) -> void:
	if run.is_empty() or not _ok():
		return
	run["rise_c"] = float(run["c"])
	for sd in run["swords"]:
		var sw := _spr("sword.png", SWORD_LEN, "axis", false, Color.WHITE, 6)
		if sw != null:
			sw.region_enabled = true
			sw.region_rect = Rect2(0.0, 0.0, 64.0, TIP_ROWS)
			sw.offset = Vector2(0.0, TIP_ROWS * 0.5)
		sd["sword"] = sw
		sd["glow"] = _spr("sword_glow.png", SWORD_LEN * (SWORD_PX + GLOW_PAD * 2.0) / SWORD_PX, "axis", true, ICE, 5)
		if sd["glow"] != null:
			(sd["glow"] as Sprite3D).offset = Vector2(0.0, SWORD_PX * 0.5)   # 柄头行对齐节点原点(与剑同一个支点)
		sd["pillar"] = _spr("pillar.png", 2.2, "axis", true, HOT, 7)
		sd["glint"] = _spr("star.png", 0.55, "bb", true, HOT, 12)
	_step_run(run)


## 判定后撤(施法后 0.87 秒那一步)
func brace(run: Dictionary) -> void:
	if run.is_empty():
		return
	run["brace_c"] = float(run["c"])


## 判定开始转锋(等 dur 秒后发射)
func turn(run: Dictionary, dur: float) -> void:
	if run.is_empty():
		return
	run["turn_c"] = float(run["c"])
	run["turn_dur"] = maxf(0.05, dur)


## 判定发射(前沿开始推): ⑧ 发射闪 ⑨ 拖尾 + 残影 ⑩ 前沿带
func launch(run: Dictionary) -> void:
	if run.is_empty() or not _ok():
		return
	run["launch_c"] = float(run["c"])
	run["front_c"] = float(run["c"])
	for sd in run["swords"]:
		sd["trail"] = _spr("trail.png", 2.0, "axis", true, ICE, 4)
		if sd["trail"] != null:
			(sd["trail"] as Sprite3D).pixel_size = 0.5 / 32.0   # 拖尾宽 0.5 米, 长度靠纵向拉伸
		sd["echo1"] = _spr("sword.png", SWORD_LEN, "axis", true, ICE, 3)
		sd["echo2"] = _spr("sword.png", SWORD_LEN, "axis", true, DEEP, 2)
		for ek in ["echo1", "echo2"]:
			if sd[ek] != null:
				(sd[ek] as Sprite3D).offset = Vector2(0.0, SWORD_PX * 0.5)
		sd["flash"] = _spr("star.png", 1.4, "bb", true, HOT, 13)
	run["band"] = _spr("band.png", BAND_LEN, "flat", true, ICE.lerp(DEEP, 0.4), 7)
	_step_run(run)


## 判定前沿(每步)
func front(run: Dictionary, along: float) -> void:
	if run.is_empty():
		return
	run["front"] = along
	run["front_c"] = float(run["c"])
	_step_run(run)


## 结算那一步: ⑪ 斩光 + 亮核 + 钢屑(顺着剑势往前甩)
func hit(run: Dictionary, o: Dictionary) -> void:
	if run.is_empty() or not _ok():
		return
	var d3: Vector3 = run.get("d3", Vector3.RIGHT)
	var p2: Vector2 = o.get("pos", Vector2.ZERO)
	var body: Vector3 = battle._world_pos(p2, float(o.get("height", 0.0)) + float(run["fly_h"]))
	var u = run["u"]
	## 斩光斜着划过身体(顺剑势往前上方挑): 和水平的拖尾区分开, 一眼读成「这个人被砍了一刀」
	var cut: Vector3 = (d3 + Vector3.UP * 0.75).normalized()
	var sl := _spr("slash.png", 2.4, "axis", true, HOT, 14)
	_axis(sl, body, cut, 0.3, 1.0)
	_fx.append({"kind": "slash", "node": sl, "el": 0.0, "life": 0.32, "c": body, "ax": cut, "u": u, "last_t": float(battle._t)})
	var sg := _spr("slash.png", 2.8, "axis", true, ICE, 13)   # 斩光外面一层冷青宽光(核是青白细线)
	_axis(sg, body, cut, 0.3, 1.0)
	_fx.append({"kind": "slash_glow", "node": sg, "el": 0.0, "life": 0.4, "c": body, "ax": cut, "u": u, "last_t": float(battle._t)})
	var core := _spr("star.png", 1.3, "bb", true, HOT, 15)
	if core != null:
		core.position = body
	_fx.append({"kind": "core", "node": core, "el": 0.0, "life": 0.20, "u": u, "last_t": float(battle._t)})
	var rs := RandomNumberGenerator.new()
	rs.seed = int(p2.x * 31.0) ^ int(p2.y * 97.0) ^ int(float(battle._t) * 1000.0)
	var side := Vector3(-d3.z, 0.0, d3.x)
	for i in range(6):
		var sh := _spr("shard.png", 0.36, "axis", true, HOT.lerp(ICE, rs.randf() * 0.5), 14)
		var v: Vector3 = d3 * rs.randf_range(5.0, 8.5) + side * rs.randf_range(-3.0, 3.0) + Vector3.UP * rs.randf_range(1.5, 4.0)
		_fx.append({"kind": "shard", "node": sh, "el": 0.0, "life": rs.randf_range(0.35, 0.5), "c": body, "v": v, "u": u, "last_t": float(battle._t)})
		_axis(sh, body, v)


## 判定推完: ⑫ 收势
func finish(run: Dictionary) -> void:
	if run.is_empty():
		return
	if float(run["end_c"]) < 0.0:
		run["end_c"] = float(run["c"])


# ════════════════════════════ 推进(每个 sim 步) ════════════════════════════

func _on_step() -> void:
	if _runs.is_empty() and _fx.is_empty():
		return
	if not _ok():
		_runs.clear()
		_fx.clear()
		return
	var now: float = float(battle._t)
	var n_step: int = int(battle._sim_step_n)
	var keep_r: Array = []
	for run in _runs:
		var d: float = maxf(0.0, now - float(run["last_t"])) + float(battle._timestop.carrier_credit(run["u"], n_step))
		run["last_t"] = now
		run["c"] = float(run["c"]) + d
		if _step_run(run):
			keep_r.append(run)
		else:
			_free_run(run)
	_runs = keep_r
	var keep: Array = []
	for f in _fx:
		var nd = f["node"]
		if nd == null or not is_instance_valid(nd):
			continue
		var d2: float = maxf(0.0, now - float(f["last_t"])) + float(battle._timestop.carrier_credit(f["u"], n_step))
		f["last_t"] = now
		f["el"] = float(f["el"]) + d2
		if _step_fx(f, nd):
			keep.append(f)
		else:
			(nd as Node).queue_free()
	_fx = keep


## 一次剑排, 返回 false = 收掉
func _step_run(run: Dictionary) -> bool:
	if not _ok():
		return false
	var c: float = float(run["c"])
	var u: Dictionary = run["u"]
	var dir: Vector2 = run["dir"]
	var anchor: Vector2 = run["anchor"]
	var yaw: float = float(run.get("yaw", 0.0))
	var brace_c: float = float(run["brace_c"])
	var launch_c: float = float(run["launch_c"])
	var end_c: float = float(run["end_c"])
	## 判定协程停了(携带者没出手就死了 / 换路)⇒ 整排淡掉; 节点被换路扫掉 ⇒ 直接丢
	if launch_c < 0.0 and not u.get("alive", false) and not bool(run["dead"]):
		run["dead"] = true
		run["end_c"] = c
		end_c = c
	if launch_c >= 0.0 and end_c < 0.0 and c - float(run["front_c"]) > 1.0:
		run["end_c"] = c   # 前沿一秒没动(协程被换路停住)⇒ 收势
		end_c = c
	if launch_c < 0.0 and end_c < 0.0 and c > 4.0:
		run["end_c"] = c
		end_c = c
	for sd in run["swords"]:
		if sd["sword"] != null and not is_instance_valid(sd["sword"]):
			return false
	var out_k: float = 0.0
	if end_c >= 0.0:
		out_k = clampf((c - end_c) / OUT_SEC, 0.0, 1.0)
		if c - end_c > OUT_SEC + 0.05:
			return false
	var fade: float = 1.0 - out_k
	## ① 召唤线: 0.25 秒从中间划开, 后撤时淡掉
	var line = run["line"]
	if line != null and is_instance_valid(line):
		var grow: float = _eo(c / 0.25)
		var la: float = 0.2 * clampf(c / 0.08, 0.0, 1.0)
		if brace_c >= 0.0:
			la *= 1.0 - clampf((c - brace_c) / 0.3, 0.0, 1.0)
		_place_flat(line, battle._world_pos(anchor - dir * float(run["back0"]), 0.05), yaw + PI * 0.5,
			grow * float(run["width_m"]) / (256.0 * (line as Sprite3D).pixel_size), 1.0)
		_a(line, la * fade)
	## ⑩ 前沿带: 跟着判定前沿
	var band = run["band"]
	if band != null and is_instance_valid(band):
		var fr: float = float(run["front"])
		if end_c >= 0.0 and not bool(run["dead"]):
			fr += SPEED * (c - end_c)
		## 贴图 v=0 那一侧是前沿亮边(在 8% 处), 往后拖尾流 ⇒ 中心放在前沿身后 0.42 个带长
		_place_flat(band, battle._world_pos(anchor + dir * fr, 0.04) - Vector3(dir.x, 0.0, dir.y) * (BAND_LEN * 0.42), yaw + BAND_YAW,
			(float(run["width_m"]) + 2.0) / (256.0 * (band as Sprite3D).pixel_size), 1.0)
		_a(band, 0.22 * _eo((c - launch_c) / 0.1) * fade)
	for sd in run["swords"]:
		_step_sword(run, sd, c, fade)
	return true


func _step_sword(run: Dictionary, sd: Dictionary, c: float, fade: float) -> void:
	var dir: Vector2 = run["dir"]
	var perp: Vector2 = run["perp"]
	var anchor: Vector2 = run["anchor"]
	var d3: Vector3 = run.get("d3", Vector3.RIGHT)
	var yaw: float = float(run.get("yaw", 0.0))
	var stg: float = float(sd["stg"])
	var off: float = float(sd["off"])
	var rise_c: float = float(run["rise_c"])
	var brace_c: float = float(run["brace_c"])
	var turn_c: float = float(run["turn_c"])
	var launch_c: float = float(run["launch_c"])
	var end_c: float = float(run["end_c"])
	var g0: Vector3 = battle._world_pos(sd["g2"], 0.0)
	## ② 召唤缝: 错峰裂开 → 剑出来那一下最亮 → 剑长完收窄合上
	var slot = sd["slot"]
	if slot != null and is_instance_valid(slot):
		var op: float = _eo((c - 0.05 - stg) / 0.25)
		var sa: float = 0.7 * op
		var close_k: float = 0.0
		if rise_c >= 0.0:
			var ec: float = c - rise_c - stg
			if ec >= 0.0:
				sa = lerpf(1.0, 0.7, clampf(ec / 0.2, 0.0, 1.0))
			close_k = clampf((ec - RISE_SEC) / 0.25, 0.0, 1.0)
		if close_k >= 1.0:
			_free(slot)
			sd["slot"] = null
		else:
			_place_flat(slot, battle._world_pos(sd["g2"], 0.06), yaw, lerpf(0.4, 1.0, op) * (1.0 - 0.3 * close_k), maxf(0.001, op * (1.0 - close_k)))
			_a(slot, sa * (1.0 - close_k) * fade)
	## ③ 聚光点: 往缝里吸
	var motes: Array = sd["motes"]
	if not motes.is_empty():
		var kk: float = clampf((c - 0.10 - stg * 0.5) / 0.35, 0.0, 1.0)
		if kk >= 1.0 or rise_c >= 0.0:
			for m in motes:
				_free(m)
			sd["motes"] = []
		else:
			for j in range(motes.size()):
				var m = motes[j]
				if m == null or not is_instance_valid(m):
					continue
				var a: float = float(j) * PI + off * 0.013 + 0.6
				var r: float = 0.9 * pow(1.0 - kk, 1.5)
				(m as Node3D).position = g0 + Vector3(cos(a) * r, 0.15 + 0.5 * sin(kk * PI) , sin(a) * r)
				_a(m, sin(kk * PI) * 0.9 * fade)
	if rise_c < 0.0:
		return
	var er: float = c - rise_c - stg            # 这把剑出生起
	## ④ 出剑竖光
	var pil = sd["pillar"]
	if pil != null and is_instance_valid(pil):
		var q: float = er / 0.22
		if q >= 1.0:
			_free(pil)
			sd["pillar"] = null
		elif q >= 0.0:
			_axis(pil, g0 + Vector3.UP * (1.1 * lerpf(0.4, 1.0, _eo(q))), Vector3.UP, lerpf(1.4, 0.4, q), lerpf(0.4, 1.0, _eo(q)))
			_a(pil, (1.0 - q * q) * fade)
	## ⑤ 剑身姿态: 支点 = 柄头(下沿)
	var theta: float = 0.0
	var pivot: Vector3 = g0
	var along: float = -float(run["back0"])
	var hov: float = 0.0
	if brace_c >= 0.0:
		var kb: float = _eo((c - brace_c) / BRACE_SEC)
		along = lerpf(-float(run["back0"]), -float(run["back1"]), kb)
		hov = HOVER * _eo((c - brace_c) / 0.3) + 0.03 * sin((c - brace_c) * 9.0 + off * 0.02)
		theta = LEAN * kb
	var up_tip: Vector3 = Vector3.UP * cos(theta) + d3 * sin(theta)
	var center: Vector3 = battle._world_pos(anchor + dir * along + perp * off, hov) + up_tip * (SWORD_LEN * 0.5)
	if turn_c >= 0.0:
		var s: float = _ss((c - turn_c) / float(run["turn_dur"]))
		var c0: Vector3 = battle._world_pos(anchor + dir * (-float(run["back1"])) + perp * off, HOVER) + (Vector3.UP * cos(LEAN) + d3 * sin(LEAN)) * (SWORD_LEN * 0.5)
		var c1: Vector3 = battle._world_pos(anchor + dir * (-float(run["back1"])) + perp * off, float(run["fly_h"]))
		center = c0.lerp(c1, s)
		theta = lerpf(LEAN, PI * 0.5, s)
	if launch_c >= 0.0:
		var fr: float = float(run["front"])
		if end_c >= 0.0 and not bool(run["dead"]):
			fr += SPEED * (c - end_c)
		center = battle._world_pos(anchor + dir * fr + perp * off, float(run["fly_h"]))
		theta = PI * 0.5
	var tip: Vector3 = Vector3.UP * cos(theta) + d3 * sin(theta)
	pivot = center - tip * (SWORD_LEN * 0.5)
	var sw = sd["sword"]
	var rows: float = lerpf(TIP_ROWS, SWORD_PX, _eo(er / RISE_SEC)) if er >= 0.0 else TIP_ROWS
	if sw != null and is_instance_valid(sw):
		var sp: Sprite3D = sw
		var rr: float = float(int(round(rows)))
		if sp.region_rect.size.y != rr:
			sp.region_rect = Rect2(0.0, 0.0, 64.0, rr)
			sp.offset = Vector2(0.0, rr * 0.5)   # 下沿钉在支点: 剑从缝里长出来, 不钻地
		## 长出来的过程里支点钉在地面(柄头还在地下), 长完才用后撤 / 转锋 / 飞行的支点
		var pv: Vector3 = g0 if er < RISE_SEC else pivot
		_axis(sp, pv, tip)
		_ca(sp, Color(0.92, 0.96, 1.0), (1.0 if er >= 0.0 else 0.0) * fade)
	## ⑦ 剑光晕
	var gl = sd["glow"]
	if gl != null and is_instance_valid(gl):
		var ga: float = 0.0
		if er >= RISE_SEC:
			ga = 0.35 * clampf((er - RISE_SEC) / 0.1, 0.0, 1.0)
		if brace_c >= 0.0:
			ga = lerpf(0.35, 0.8, clampf((c - brace_c) / 0.25, 0.0, 1.0)) * (0.85 + 0.15 * sin((c - brace_c) * 14.0))
		if launch_c >= 0.0:
			ga = 0.6
		_axis(gl, pivot if er >= RISE_SEC else g0, tip)
		_a(gl, ga * fade)
	## ⑥ 剑身寒光: 长完那一刻从护手滑到剑尖
	var gt = sd["glint"]
	if gt != null and is_instance_valid(gt):
		var qg: float = (er - RISE_SEC) / 0.16
		if qg >= 1.0:
			_free(gt)
			sd["glint"] = null
		elif qg >= 0.0:
			var along_m: float = lerpf(0.29, 0.96, _ss(qg)) * SWORD_LEN
			(gt as Node3D).position = pivot + tip * along_m
			(gt as Node3D).scale = Vector3.ONE * (0.6 + 0.6 * sin(qg * PI))
			_a(gt, sin(qg * PI) * fade)
	if launch_c < 0.0:
		return
	var el: float = c - launch_c
	## ⑧ 发射闪
	var fl = sd["flash"]
	if fl != null and is_instance_valid(fl):
		var qf: float = el / 0.14
		if qf >= 1.0:
			_free(fl)
			sd["flash"] = null
		else:
			(fl as Node3D).position = pivot + tip * (SWORD_LEN * 0.3)
			(fl as Node3D).scale = Vector3.ONE * lerpf(0.5, 1.3, _eo(qf * 2.0))
			_a(fl, (1.0 - qf) * 1.0)
	## ⑨ 拖尾 + 残影
	var tr = sd["trail"]
	if tr != null and is_instance_valid(tr):
		var ln: float = TRAIL_LEN * _eo(el / 0.12) * (1.0 - 0.6 * (1.0 - fade))
		var nat: float = 256.0 * (tr as Sprite3D).pixel_size
		_axis(tr, center - d3 * (ln * 0.5 - 0.15), d3, 1.0, maxf(0.01, ln / nat))
		_a(tr, 0.8 * fade)
	var e1 = sd["echo1"]
	var e2 = sd["echo2"]
	var ek: float = _eo(el / 0.1)
	if e1 != null and is_instance_valid(e1):
		_axis(e1, pivot - d3 * (0.55 * ek), tip)
		_a(e1, 0.45 * ek * fade)
	if e2 != null and is_instance_valid(e2):
		_axis(e2, pivot - d3 * (1.1 * ek), tip)
		_a(e2, 0.3 * ek * fade)


func _free_run(run: Dictionary) -> void:
	_free(run.get("line"))
	_free(run.get("band"))
	for sd in run["swords"]:
		for key in ["slot", "sword", "glow", "pillar", "glint", "trail", "echo1", "echo2", "flash"]:
			_free(sd.get(key))
		for m in sd.get("motes", []):
			_free(m)


## 一次性小件(命中层), 返回 false = 收掉
func _step_fx(f: Dictionary, nd) -> bool:
	var el: float = float(f["el"])
	var q: float = el / float(f["life"])
	if q >= 1.0:
		return false
	match str(f["kind"]):
		"slash":
			## 0.06 秒拉开, 之后变细消失
			var open: float = _eo(el / 0.06)
			_axis(nd, f["c"], f["ax"], lerpf(1.0, 0.25, q), lerpf(0.35, 1.0, open))
			_a(nd, (1.0 - q * q))
		"slash_glow":
			var open2: float = _eo(el / 0.08)
			_axis(nd, f["c"], f["ax"], lerpf(3.0, 1.2, q), lerpf(0.35, 1.05, open2))
			_a(nd, 0.55 * (1.0 - q))
		"core":
			(nd as Node3D).scale = Vector3.ONE * lerpf(0.6, 1.2, _eo(q * 2.0))
			_a(nd, 1.0 - q)
		"shard":
			var v: Vector3 = f["v"]
			var p: Vector3 = Vector3(f["c"]) + Vector3(v.x, 0.0, v.z) * el + Vector3.UP * (v.y * el - 9.0 * el * el)
			if p.y < 0.03:
				p.y = 0.03
			_axis(nd, p, Vector3(v.x, v.y - 18.0 * el, v.z))
			_a(nd, 1.0 - q)
	return true


func clear_all() -> void:
	for run in _runs:
		_free_run(run)
	_runs.clear()
	for f in _fx:
		_free(f["node"])
	_fx.clear()
