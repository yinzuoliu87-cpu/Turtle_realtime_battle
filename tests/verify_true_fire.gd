extends Node
## verify_true_fire.gd — 022 燃烧瓶【真火】的门禁 (2026-09-12)
##
## ════════════════════════════════════════════════════════════════════════
##  ★由来 —— 用户原话钉在这里
## ════════════════════════════════════════════════════════════════════════
## 「**022只需要做一个真火的特效**」「**真火是个buff你明白吗**」「**去网上找燃烧例子**」
##
## ⇒ 真火是**挂在目标身上的状态**(EquipSystem.EMBER_TRUEFIRE_SEC = 5 秒),
##   不是命中那一下的爆点。在此之前画面上**完全没有表现** —— 只有灼烧飘字从蓝变白。
##   所以这套门禁量的是三件事: **挂上了没 / 是不是持续循环 / 到点撤没撤**,
##   外加素材本身长得像不像火。
##
## ── 参考 ────────────────────────────────────────────────────────────────
## `5db7V-YGslo`「Burning knight - Real time VFX (UE5)」, **上传 2026-02-20**。
## ★★先看上传日期: 上一件(021)我拿了 2013 年的视频当基准, 被用户当场抓。
##
## 实测(扣背景, 同一把尺子):
##   火高/角色高 1.5~1.7 · 火宽/角色高 1.6~2.1
##   填充率(火占包围盒) **0.44** · 亮度内/外(离边3px vs 0px) **1.26**(芯亮边暗)
##   单段宽(横扫描线游程, 按面积加权) 38.2px / 火高 149 = **0.256** ⇒ 80 格里 20.5 texel
##   连通块 38 个, **82% 是 ≤12px 的碎火星**
##
## ★★我在这一件上连烤废四版, 每一版的病都写进 tools/assetgen/blender_truefire.py 头注:
##   ①实心橙板 ②细树枝 ③**一丛橙色的草**(它真进了游戏, 实拍才看出来) ④光滑面条+水洼。
## ★★11-29 逐件审重做(第五版): 那张实心火团压在立绘上把人整个盖住 ⇒ 改成分层(TrueFireVfx):
##   脚下焦痕火圈(锚点) + 身体轮廓边 / 头顶一簇簇半透明火舌 + 淡暖光 + 火星 + 黑烟。
##   参考: docs/studies/20261129-布兰德炽热之焰-参考研究.md · 设计表: docs/studies/20261129-燃烧瓶真火-分层设计表.md
##   ⇒ ④~⑦ 换成量新做法的: 锚点贴地齐脚 / 人看得见(火舌不压躯干正中、半透明) / 一直在冒 / 到点熄 / 贴图逐帧不同。
const RB := preload("res://scripts/scenes/RealtimeBattle3DScene.gd")
const ES := preload("res://scripts/systems/equip/equip_system.gd")
const BV := preload("res://scripts/scenes/battle/battle_vfx.gd")
const TONGUE_TEX := "res://assets/sprites/vfx/truefirefx/tongue.png"

## 实测常数(染色法量的): 台子镜头下 1 屏幕像素 = 多少米
const M_PER_SCREEN_PX := 0.0426
## 龟高(TARGET_BODY_H)
const TURTLE_H := 2.0

var _s = null
var _n := 0
var _fail := 0


func _ok(t: String, c: bool, d: String = "") -> void:
	_n += 1
	if not c:
		_fail += 1
	print("  [%s] %s%s" % ["PASS" if c else "FAIL", t, ("  " + d) if d != "" else ""])


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	var gs = get_node_or_null("/root/GameState")
	if gs == null:
		print("  [FAIL] 缺 autoload"); get_tree().quit(1); return
	gs.test_mode = true
	print("=== 022 真火: 挂在目标身上的持续燃烧状态 ===")
	RB.DEBUG_EDIT = true
	_s = RB.new()
	add_child(_s)
	for _i in range(10):
		await get_tree().process_frame
	_s.process_mode = Node.PROCESS_MODE_DISABLED

	var u: Dictionary = {
		"pos": Vector2(600.0, 400.0), "alive": true, "hp": 500.0, "maxHp": 1000.0,
		"height": 0.0, "eq_state": {}, "equips": [],
	}
	## 产品里怎么设的, 这里就怎么设(_fuel_bottle_hit 紧挨着这一行调 true_fire_aura)
	u["true_fire_until"] = _s._t + ES.EMBER_TRUEFIRE_SEC
	var n0: int = _s._follow_vfx.size()
	_s._vfx.true_fire_aura(u)

	# ── ① ★分母: 真的挂上了 ──────────────────────────────────────────
	var spr = u.get("_truefire_spr", null)
	_ok("① ★分母: true_fire_aura 在目标身上建出 Sprite3D", spr is Sprite3D and is_instance_valid(spr))
	_ok("① ★分母: 它进了 _follow_vfx(会跟着单位走)", _s._follow_vfx.size() == n0 + 1,
		"实得 %d → %d" % [n0, _s._follow_vfx.size()])
	if not (spr is Sprite3D) or _s._follow_vfx.size() != n0 + 1:
		_done(); return
	var f: Dictionary = _s._follow_vfx[_s._follow_vfx.size() - 1]

	# ── ② ★★是【持续循环】不是放一遍就完 ──────────────────────────
	## 被否的形状是「命中那一下闪一个爆点」。真火是 buff, 必须一直烧到状态结束。
	_ok("② ★★循环播放(loop_fps), 不是 anim_fps 的一次性动画",
		f.has("loop_fps") and not f.has("anim_fps"))
	_ok("② 循环帧数 = 贴图帧数 %d" % int(f.get("loop_n", 0)),
		int(f.get("loop_n", 0)) == int(spr.hframes) and int(spr.hframes) >= 4,
		"loop_n %d / hframes %d" % [int(f.get("loop_n", 0)), int(spr.hframes)])
	## ★到期判据必须读**单位身上那个时间字段**, 不许另起第二条计时
	##   (memory [[fb-second-clock-drops-events]]: 两条钟必然丢事件)
	_ok("② ★到期读的是单位的 true_fire_until, 不是自己另起的钟",
		str(f.get("until_key", "")) == "true_fire_until")

	# ── ③ ★★到点自己撤 ────────────────────────────────────────────
	## 直接推进游戏钟再喂一次跟随 tick —— 不等 tween(CLAUDE.md §3.5)
	_s._render._tick_follow_vfx()
	_ok("③ ★分母: 没到期时【还在】(推了一次 tick 也不许消失)",
		is_instance_valid(u.get("_truefire_spr", null)) and _s._follow_vfx.size() == n0 + 1)
	_s._t = float(u["true_fire_until"]) + 0.01
	_s._render._tick_follow_vfx()
	_ok("③ ★★过了 %.0f 秒就撤(Sprite 销毁 + 字段清掉)" % ES.EMBER_TRUEFIRE_SEC,
		_s._follow_vfx.size() == n0 and not u.has("_truefire_spr"),
		"follow_vfx %d(应 %d) / 还留着 _truefire_spr: %s" % [
			_s._follow_vfx.size(), n0, str(u.has("_truefire_spr"))])

	# ── ④ ★锚点(脚下焦痕火圈)贴地齐脚 ───────────────────────────────
	## 11-29 重做: 锚点从「一整团立着的火」换成贴地火圈(其余层由 TrueFireVfx 推进)。
	##   旧版的病: 火团中心高度拍错就埋进地里 / 飘在空中 —— 现在锚点是贴地片, 量它离脚多高、是不是平躺。
	var _foot: float = _s._world_pos(u["pos"] as Vector2, 0.0).y
	_ok("④ ★锚点是贴地片(axis Y, 不是公告板)", spr.axis == Vector3.AXIS_Y and spr.billboard == BaseMaterial3D.BILLBOARD_DISABLED)
	_ok("④ 锚点离地 %.3f m(应 ≈ %.2f)" % [spr.position.y - _foot, BV.TRUEFIRE_H], absf(spr.position.y - _foot - BV.TRUEFIRE_H) <= 0.02)
	_ok("④ 跟随表里标了 ground(被击飞时火圈留在地上)", bool(f.get("ground", false)))

	# ── ⑤ ★★看得见被烧的人: 火舌只在轮廓边 / 头顶冒、半透明 ─────────────
	## 审时记下的问题原话: 「一张实心浅橙火团，压在立绘上把敌人整个盖住」。
	## ⇒ 判据: 推 1.2 秒游戏钟后, (a) 真的冒出了一批火舌(分母) (b) 没有一条火舌的身子落在躯干正中
	##   (c) 每条都半透明 (d) 身上那层暖光很淡。
	var fx = _s._vfx.fire22
	var u_live: Dictionary = {
		"pos": Vector2(500.0, 300.0), "alive": true, "hp": 500.0, "maxHp": 1000.0,
		"height": 0.0, "eq_state": {}, "equips": [],
	}
	u_live["true_fire_until"] = _s._t + ES.EMBER_TRUEFIRE_SEC
	_s._vfx.true_fire_aura(u_live)
	var bx: Dictionary = fx.body_box(u_live)
	var seen := 0
	var center_hits := 0
	var max_a := 0.0
	var frames_seen: Dictionary = {}
	var t_start: float = _s._t
	for _k in range(36):                       # 36 × 1/30 秒 = 1.2 秒
		_s._t += 1.0 / 30.0
		fx.tick()
		for e in fx._fx:
			if str(e["kind"]) != "tongue" or not is_instance_valid(e["node"]):
				continue
			if not is_same(e["u"], u_live):
				continue
			seen += 1
			var xo: float = absf(float(e["xo"]))
			var yo: float = float(e["yo"]) - float(bx["foot"])
			## 躯干正中 = 横向离中线 < 28% 身宽、且离脚 8%~60% 身高(脚前那排小火贴地, 不算)
			if xo < float(bx["w"]) * 0.28 and yo > float(bx["h"]) * 0.08 and yo < float(bx["h"]) * 0.6:
				center_hits += 1
			max_a = maxf(max_a, (e["node"] as Sprite3D).modulate.a)
			frames_seen[(e["node"] as Sprite3D).frame] = true
	_ok("⑤ ★分母: 1.2 秒里火舌样本 %d 个(≥ 60)" % seen, seen >= 60)
	_ok("⑤ ★★没有一条火舌的身子压在躯干正中(实得 %d)" % center_hits, seen > 0 and center_hits == 0)
	_ok("⑤ ★★火舌半透明: 最大不透明度 %.2f ≤ 0.9" % max_a, max_a > 0.3 and max_a <= 0.9)
	var gl_a := 1.0
	for bn in fx._burns:
		if is_same(bn["u"], u_live) and is_instance_valid(bn["glow"]):
			gl_a = ((bn["glow"] as Sprite3D).material_override as StandardMaterial3D).albedo_color.a
	_ok("⑤ 身上暖光很淡(叠加, 不透明度 %.2f ≤ 0.3)" % gl_a, gl_a <= 0.3)

	# ── ⑥ ★★会动、而且一直在烧(不是放一遍就完) ─────────────────────
	_ok("⑥ ★火舌在逐帧换(1.2 秒里见到 %d 种帧号, ≥ 6)" % frames_seen.size(), frames_seen.size() >= 6)
	_ok("⑥ 火星在飘(%d 颗)" % fx.live_count("ember"), fx.live_count("ember") >= 3)
	_ok("⑥ 头顶在冒黑烟(%d 团)" % fx.live_count("smoke"), fx.live_count("smoke") >= 2)
	## 推到第 4 秒: 还在冒新的火舌(持续状态) —— 统计 3.5~4.0 秒之间新出生的
	var born_late := 0
	while _s._t < t_start + 4.0:
		_s._t += 1.0 / 30.0
		fx.tick()
		for e in fx._fx:
			if str(e["kind"]) == "tongue" and is_same(e["u"], u_live) and float(e["t0"]) > t_start + 3.5:
				born_late += 1
	_ok("⑥ ★★第 3.5~4 秒还在冒新火舌(样本 %d)" % born_late, born_late > 0)
	## 到期: 推过 true_fire_until ⇒ 这一只不再冒新火舌, 并冒收尾烟
	_s._t = float(u_live["true_fire_until"]) + 0.01
	_s._render._tick_follow_vfx()
	fx.tick()
	_ok("⑥ ★到点熄火(TrueFireVfx 里不再有这一只)", not fx.burning(u_live))
	var born_after := 0
	for _k in range(10):
		_s._t += 1.0 / 30.0
		fx.tick()
		for e in fx._fx:
			if str(e["kind"]) == "tongue" and is_same(e["u"], u_live) and float(e["t0"]) > float(u_live["true_fire_until"]):
				born_after += 1
	_ok("⑥ 熄火后不再出生新火舌(实得 %d)" % born_after, born_after == 0)

	# ── ⑦ 贴图本身: 火舌 8 帧 × 2 种, 逐帧不同; 半透明柔边; 主色不洗白 ──────
	var tt: Texture2D = load(TONGUE_TEX)
	_ok("⑦ ★分母: 火舌贴图载得到", tt != null)
	if tt == null:
		_done(); return
	var img: Image = tt.get_image()
	if img.is_compressed():
		img.decompress()
	var cw: int = img.get_width() / TrueFireVfx.TONGUE_N
	var ch: int = img.get_height() / 2
	_ok("⑦ 火舌贴图 %d×%d = 8 帧 × 2 行" % [img.get_width(), img.get_height()], cw * TrueFireVfx.TONGUE_N == img.get_width() and ch * 2 == img.get_height())
	var dmin: int = 1 << 30
	for row in range(2):
		for fi in range(TrueFireVfx.TONGUE_N - 1):
			var d := 0
			for y in range(0, ch, 2):
				for x in range(0, cw, 2):
					var a1: bool = img.get_pixel(fi * cw + x, row * ch + y).a >= 0.3
					var a2: bool = img.get_pixel((fi + 1) * cw + x, row * ch + y).a >= 0.3
					if a1 != a2:
						d += 1
			dmin = mini(dmin, d)
	_ok("⑦ ★每一帧都和下一帧不同(最小帧间差 %d 个采样点)" % dmin, dmin > 10)
	var semi := 0
	var opaque := 0
	var lum_sum := 0.0
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c: Color = img.get_pixel(x, y)
			if c.a > 0.05 and c.a < 0.95:
				semi += 1
			if c.a >= 0.5:
				opaque += 1
				lum_sum += 0.299 * c.r8 + 0.587 * c.g8 + 0.114 * c.b8
	_ok("⑦ ★柔边半透明像素 %d(> 不透明像素的 20%%: %d)" % [semi, opaque], semi > opaque / 5)
	var lum: float = lum_sum / float(maxi(1, opaque))
	_ok("⑦ ★主体平均亮度 %.0f ≤ 190(再亮就被明亮地图洗成奶白)" % lum, lum <= 190.0 and lum >= 90.0)

	# ── ⑧ 已经在烧就不重复挂(续时间由 true_fire_until 自己管) ──────
	var u2: Dictionary = {
		"pos": Vector2(700.0, 400.0), "alive": true, "hp": 500.0, "maxHp": 1000.0,
		"height": 0.0, "eq_state": {}, "equips": [],
	}
	u2["true_fire_until"] = _s._t + ES.EMBER_TRUEFIRE_SEC
	var m0: int = _s._follow_vfx.size()
	_s._vfx.true_fire_aura(u2)
	_s._vfx.true_fire_aura(u2)
	_ok("⑧ 同一只龟连调两次只挂一个(否则 5 秒里会叠出几十层)",
		_s._follow_vfx.size() == m0 + 1, "实得 +%d" % (_s._follow_vfx.size() - m0))


	# ── ⑨ ★★真入口: 产品里没人直接调 true_fire_aura ────────────────
	## 接线在 `battle_render._tick_true_fire()`: 它逐帧扫 `_units`, 谁身上
	## `true_fire_until` 还没过就给谁点上。**只断言 true_fire_aura 建得出 Sprite**
	## 守不住「还有没有人调它」(memory [[fb-verify-must-run-the-real-path]]:
	## 我曾对着一个零调用者的死函数报「目视确认新实现」)。
	## ⇒ 这里只写状态, 然后走**产品自己的那条 tick**, 看火起不起来。
	var u3: Dictionary = {
		"pos": Vector2(800.0, 400.0), "alive": true, "hp": 500.0, "maxHp": 1000.0,
		"height": 0.0, "eq_state": {}, "equips": [],
	}
	_s._units.append(u3)
	var k0: int = _s._follow_vfx.size()
	_s._render._tick_true_fire()
	_ok("⑨ ★分母: 没写 true_fire_until 时, 真入口**不**点火",
		_s._follow_vfx.size() == k0 and not u3.has("_truefire_spr"))
	u3["true_fire_until"] = _s._t + ES.EMBER_TRUEFIRE_SEC
	_s._render._tick_true_fire()
	_ok("⑨ ★★只写状态 + 走产品自己的 tick ⇒ 火自己起来了",
		is_instance_valid(u3.get("_truefire_spr", null)) and _s._follow_vfx.size() == k0 + 1,
		"follow_vfx %d → %d" % [k0, _s._follow_vfx.size()])
	_s._render._tick_true_fire()
	_ok("⑨ 再扫一遍不重复点(否则每帧叠一层)", _s._follow_vfx.size() == k0 + 1)

	_done()


func _done() -> void:
	if is_instance_valid(_s):
		_s.queue_free()
	await get_tree().process_frame
	print("")
	print("  分母: 共 %d 条断言" % _n)
	if _n < 29:
		print("  [FAIL] ★断言只有 %d 条(<29) —— 有用例中途中止了" % _n)
		_fail += 1
	print("ALL PASS — 022 真火" if _fail == 0 else "FAIL x%d" % _fail)
	get_tree().quit(1 if _fail > 0 else 0)
