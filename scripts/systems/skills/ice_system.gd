class_name IceSystem
extends RefCounted
## 冰龟技能系统
## 类内名不变;外部名加 battle.

var battle

func _init(b) -> void:
	battle = b

func _ice_fissure_go(u: Dictionary, si: int, start: Vector2, dir: Vector2) -> void:
	battle._shake(0.14)
	_ice_burst(start)                              # 砸地冰爆
	var reach: float = FISSURE_REACH
	var width: float = FISSURE_HALF_W
	var fdur: float = FISSURE_SWEEP_SEC
	_ice_fissure_vfx(start, dir, reach, fdur)      # 冰道: 一排冰刺racing forward
	## ★「冰道推进到谁才结算谁」: 2026-09-13 从 tween 挪到游戏钟; ★11-15 再改成**每步碰各人当前位置**
	##   (EquipTickSystem._tick_sweeps): 原来出手那一刻按位置排好谁、几秒后被冻 ⇒ 之后走进冰道的冻不到、走出去的照样被冻
	##   (用户 11-15「修」, 同 11-14 石头龟岩脊)。冰道长 / 半宽 / 推进时长、只算前方到冰道末端都不变。
	battle._equip_tick_sys.sweep_start({"src": u, "start": start, "dir": dir, "reach": reach, "dur": fdur,
		"half_w": width, "cap": true,
		"on_enemy": func(o: Dictionary) -> void: _ice_fissure_hit(u, o, si)})

func _ice_fissure_hit(u: Dictionary, o: Dictionary, si: int) -> void:
	if not o.get("alive", false):
		return
	battle._damage._apply_damage_from(u, o, battle._resolve_dmg(u, float([25, 40, 60][si]), o, true), Color("#bfe9ff"), 0.0, false, true)   # 魔法伤
	if not o.get("airborne", false) and not o.get("_knock_immune", false) and not battle._damage._is_cc_immune(o):   # 免击飞(017不沉之锚) / 免控(10-16): 直接设airborne会绕过_knockback的守卫(用户2026-07-19"修吧")
		o["airborne"] = true; o["vy"] = 6.6; o["vx"] = 0.0; o["vz"] = 0.0   # 竖直击飞~0.6s(2*6.6/22)
	var fz: float = [1.0, 1.8, 2.5][si]   # freeze dur per star (user 2026-07-03)
	battle._freeze(o, fz)
	battle._frozen_encase(o, fz)                         # 冰封特效持续fzs
	_ice_burst(o["pos"])

func _ice_fissure_vfx(start: Vector2, dir: Vector2, reach: float, fdur: float) -> void:
	# 布隆式: 地面裂开→冰脊/冰墙密排erupt(中脊高两侧矮)+平铺冰原+寒雾; 留存~2.8s后按生成序从头到尾消退
	var perp: Vector2 = dir.orthogonal()
	var field_life: float = 2.8
	var field = load("res://assets/sprites/vfx/ice-field.png")
	## ★冰刺数跟着判定带宽走: 原来 26 根铺 ±46 码, 拉到 ±90 码后同样的根数密度腰斩,
	##   冰墙会读成"稀疏一排"。26 × (90/46) ≈ 51。
	var n: int = 51                                          # 密排冰刺=连成冰墙(非稀疏一排)
	for i in range(1, n + 1):
		var f: float = float(i) / float(n)
		## ★★横向散布必须**读判定自己那个常量** —— 原来写死 ±46, 而文案与判定都是 ±90 码,
		##   演出只盖住判定的 51%: 站在 ±46~±90 之间的敌人照样挨打, 画面上却什么都没有。
		##   (2026-09-14 扫"文案写明判定半宽"那一类时抓到, 029/030/051 三件同病)
		## ★★横向**确定性铺满**整条判定带, 只叠一点抖动 —— 不用纯随机。
		##   纯 `randf_range(-90, 90)` 有两个毛病: ①边缘靠运气, 51 根全落在 ±81 内的
		##   概率约 0.5% ⇒ 门禁会偶发红(memory [[fb-make-assertions-rng-insensitive]]);
		##   ②画面上冰墙的边界每次都不一样宽。11 个档位循环铺过去, 每 11 根必定
		##   踩满 ±FISSURE_HALF_W 两端, 而沿线位置在推进 ⇒ 看上去仍是散的。
		var slot: float = float(i % 11) / 10.0
		var lat: float = clampf(DetMath.flerp(-FISSURE_HALF_W, FISSURE_HALF_W, slot)
								+ randf_range(-6.0, 6.0), -FISSURE_HALF_W, FISSURE_HALF_W)
		var hs: float = DetMath.flerp(1.4, 0.68, absf(lat) / FISSURE_HALF_W) * randf_range(0.82, 1.15)   # 中脊高两侧矮
		var pos: Vector2 = start + dir * (reach * f) + perp * lat
		## ★★错峰窜起改走**游戏钟**(`_equip_tick_sys.schedule`), 不再挂 tween。
		##   同一个函数里的**伤害**早在 2026-09-13 就搬过来了(tween 走未钳制 delta,
		##   无头下推不动), 演出这半边当时漏了 ⇒ 无头下**一根冰刺都不会生成**,
		##   于是"演出有没有盖住判定带"这条根本无法被门禁量到。
		##   (CLAUDE.md §3.5 / memory [[fb-second-clock-drops-events]])
		battle._equip_tick_sys.schedule(f * fdur, battle._spawn_ice_spike.bind(pos, hs, field_life))
	var m: int = 13
	for i in range(1, m + 1):
		var f: float = float(i) / float(m)
		var pos: Vector2 = start + dir * (reach * f)
		battle._equip_tick_sys.schedule(f * fdur, _ice_field_patch.bind(field, pos, dir, field_life))
		battle._equip_tick_sys.schedule(f * fdur, _frost_mist.bind(pos + perp * randf_range(-42.0, 42.0)))

func _ice_field_patch(tex: Texture2D, pos2d: Vector2, dir: Vector2, life: float) -> void:
	if tex == null:
		return
	var spr = Sprite3D.new()
	spr.texture = tex
	spr.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	spr.axis = Vector3.AXIS_Y                                # 躺平贴地=冰原
	spr.shaded = false
	spr.transparent = true
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.modulate = Color(0.72, 0.88, 1.0, 0.0)
	spr.rotation.y = -DetMath.datan2(dir.y, dir.x)
	spr.pixel_size = (155.0 * battle.WS) / float(maxi(1, int(tex.get_width())))
	spr.position = battle._world_pos(pos2d, 0.04)
	battle._world.add_child(spr)
	var tw = battle._reg_tween()
	tw.tween_property(spr, "modulate:a", 0.55, 0.12)
	tw.tween_interval(life)
	tw.tween_property(spr, "modulate:a", 0.0, 0.4)
	tw.tween_callback(spr.queue_free)

func _frost_mist(pos2d: Vector2) -> void:
	var tex = VfxTex._make_fire_glow_tex()
	var spr = Sprite3D.new()
	spr.texture = tex
	spr.modulate = Color(0.72, 0.9, 1.0, 0.5)
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = false
	spr.transparent = true
	spr.pixel_size = (randf_range(55.0, 92.0) * battle.WS) / float(maxi(1, int(tex.get_width())))
	spr.position = battle._world_pos(pos2d, 0.5)
	battle._world.add_child(spr)
	var tw = battle._reg_tween()
	tw.set_parallel(true)
	tw.tween_property(spr, "position", battle._world_pos(pos2d, 1.15), 0.7)
	tw.tween_property(spr, "modulate:a", 0.0, 0.7)
	tw.chain().tween_callback(spr.queue_free)


# ============================================================================
#  迷你水晶球 030/031 (可视叠层+引爆) + 亡灵骷髅 032 + 魔法海螺变形 033
# ============================================================================

func _ice_throw_go(u: Dictionary, si: int) -> void:
	if not u.get("alive", false): return
	var t = battle._targeting._nearest_enemy(u)
	if t == null: return
	var tex: Texture2D = load("res://assets/sprites/vfx/ice-bottle.png")
	var spr = Sprite3D.new()
	if tex != null:
		spr.texture = tex
		spr.pixel_size = (46.0 * battle.WS) / float(maxi(1, int(tex.get_width())))
	else:
		spr.texture = VfxTex._make_fire_glow_tex()
		spr.modulate = Color(0.6, 0.85, 1.0)
		spr.pixel_size = 0.02
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = false
	spr.transparent = true
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var from2d: Vector2 = u["pos"]
	spr.position = battle._world_pos(from2d, 1.1)
	battle._world.add_child(spr)
	## 瓶子按飞行速度追着目标**当前**位置飞, 砸到身上才结算(通用飞行物, 游戏钟; 不挂 tween §3.5)
	##   11-25 用户「肯定是有飞行速度的呀」: 原来固定 0.6 秒, 远近一样快
	battle._ballistics.launch_flight(u, from2d, t, VIAL_SPD, func(_hit: bool) -> void: _ice_bottle_hit(spr, u, t, si),
		func(k: float, _p2: Vector2, to2: Vector2) -> void: _ice_bottle_arc(k, spr, from2d, to2))

func _ice_bottle_arc(pf: float, spr: Sprite3D, from2d: Vector2, to2d: Vector2) -> void:
	if is_instance_valid(spr):
		spr.position = battle._world_pos(from2d.lerp(to2d, pf), 1.0 + DetMath.dsin(pf * PI) * 2.4)

func _ice_bottle_hit(spr: Sprite3D, u: Dictionary, t: Dictionary, si: int) -> void:
	if is_instance_valid(spr): spr.queue_free()
	if not t.get("alive", false): return
	battle._damage._apply_damage_from(u, t, battle._resolve_dmg(u, vial_raw_dmg(u, t, si), t, true), Color("#bfe9ff"), 0.0, false, true)   # magic=true ⇒ 吃魔抗
	battle._damage.apply_chill(t, VIAL_MOVE_MULT, VIAL_ASPD_MULT, VIAL_CHILL_SEC)
	_ice_burst(t["pos"])
	_frost_puff(t["pos"])
	battle._shake(0.06)
	battle._damage._knockback(u, t, 16.0)
	battle._skill_ring(t["pos"], Color(0.7, 0.9, 1.0, 0.55), 62.0)

## 028 减抗前的原始伤害 = 固定值 + 攻击力 × 系数 + 目标最大生命 × 比例
static func vial_raw_dmg(u: Dictionary, t: Dictionary, si: int) -> float:
	return VIAL_DMG_BASE[si] + float(u.get("atk", 0.0)) * VIAL_DMG_ATK[si] + float(t.get("maxHp", 0.0)) * VIAL_DMG_MAXHP[si]

func _ice_burst(pos2d: Vector2) -> void:
	var tex: Texture2D = load("res://assets/sprites/vfx/ice-shatter.png")
	if tex == null: return
	var spr = Sprite3D.new()
	spr.texture = tex
	spr.hframes = 5
	spr.frame = 0
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = false
	spr.transparent = true
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.no_depth_test = true
	var fw: float = float(maxi(1, int(tex.get_width()))) / 5.0
	spr.pixel_size = (115.0 * battle.WS) / fw
	spr.position = battle._world_pos(pos2d, 0.95)
	battle._world.add_child(spr)
	var t = battle._reg_tween()
	t.tween_method(battle._zap_frame.bind(spr), 0.0, 5.0, 0.34)
	t.tween_callback(spr.queue_free)

## 028 冰瓶砸中那一下炸开的霜雾。
## ★★2026-09-13 重做。原来这里是 `VfxTex._make_fire_glow_tex()` —— **程序生成的光球**,
##   实拍(7.40 秒那帧)量出来是一团 **144×100 屏幕像素、亮度中位 41** 的暗斑,
##   而龟只有 45 像素高 ⇒ **3.2 个龟宽的一坨暗色油污糊在地上**, 读不出"霜"。
##   CLAUDE.md 明令不许拿程序生成的圆环白球敷衍(memory [[fb-vfx-defect-families]])。
## ★换成真像素冰晶表 `frost-mist.png`(tools/assetgen/bake_frost.py), 帧推进挂 `_anim_fx` 走**游戏钟**
##   —— 不用 tween(tween 走未钳制 delta = 第二条钟)。
const FROST_MIST_TEX := "res://assets/sprites/vfx/frost-mist.png"
const FROST_MIST_FRAMES := 6
const FROST_MIST_FPS := 14.0
const FROST_MIST_YARDS := 56.8    # 32 texel × 0.0426 m ÷ WS = 1.36 m ≈ 0.68 个龟高

func _frost_puff(pos2d: Vector2) -> void:
	var tex: Texture2D = load(FROST_MIST_TEX)
	if tex == null:
		return
	var cell: int = maxi(1, int(tex.get_width()) / FROST_MIST_FRAMES)
	var spr = Sprite3D.new()
	spr.texture = tex
	spr.hframes = FROST_MIST_FRAMES
	spr.frame = 0
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = false
	spr.transparent = true
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.no_depth_test = true
	spr.pixel_size = (FROST_MIST_YARDS * battle.WS) / float(cell)
	spr.position = battle._world_pos(pos2d, 0.72)
	battle._world.add_child(spr)
	battle._anim_fx.append({
		"spr": spr, "t0": battle._t, "fps": FROST_MIST_FPS, "n": FROST_MIST_FRAMES,
	})

# 029 寒冰法杖: 冰封目标 + 护盾泡
## ═══ 冰柱层 (用户 2026-07-28 加强) ═══
## 每段普攻 +1 层, 上限 ICICLE_MAX。每层给【自身】+5% 攻速 / +1% 护甲 / +1% 魔抗,
## 并让【冰霜】范围 +20%、持续 +0.5 秒。
## ★"每路战斗结束刷新"是白送的: 换路时 dual_lane_flow._dl_clear_units() 会清场再重 spawn,
##   单位字典整个重建 → icicle 字段天然归零, 不用另写重置(同 blood 天然每场重置的道理)。
## 【冰锥(普攻)】单段, 物理/魔法逐次交替(两边同值)。真值在主场景普攻表, 那里引用本常量。
const CONE_ATK_COEF := 1.0
const ICICLE_MAX := 20
## ★冰柱不再给攻速(用户 2026-10-16「冰锥不再提供功速」; 原 ICICLE_ASPD 每层 +5%)。
const ICICLE_DEFMR := 0.01     # 每层 +1% 护甲 & 魔抗
const ICICLE_FROST_RADIUS := 0.20   # 每层 冰霜半径 +20%
const ICICLE_FROST_SEC := 0.5       # 每层 冰霜持续 +0.5 秒
const FREEZE_DMG := 2.5             # 冰封: ×ATK 魔法(常驻·用户2026-07-28: 原0.6常态/2.5满层→统一2.5)
const FREEZE_STUN_SEC := 2.5        # 冰封: 满 ICICLE_MAX 层冰柱时额外眩晕秒数
## ★★2026-08-22 文案根除: 冰霜领域这一组原来是 `_sk_ice_frost` 里的裸字面量。
## 【寒域(登场被动)】全场敌方三项减速 + 对火系增伤 + 自身免疫灼烧。
## ★三个 0.7 原来是三行裸字面量(减速后的【倍率】), 文案说的却是"降低 30%" ——
##   存语义值(降幅), 倍率现推, 免得两边各说各的。
const AURA_SLOW := 0.30         # 龟能充能速度降低(11-28 冰寒统一: 攻速 / 移速改走统一冰寒, 原来三项都 30%)
const AURA_MULT := 1.0 - AURA_SLOW   # 推导: 代码要的倍率
const AURA_CHILL_MOVE := 0.20    # 冰寒(全游戏统一一套): 移动速度降低
const AURA_CHILL_ASPD := 0.25    # 冰寒(全游戏统一一套): 攻击速度降低
const AURA_CHILL_MOVE_MULT := 1.0 - AURA_CHILL_MOVE
const AURA_CHILL_ASPD_MULT := 1.0 - AURA_CHILL_ASPD
const AURA_SEC := 12.0          # 减速持续(秒)·用户 2026-07-11 从永久改成 12 秒
const AURA_VS_FIRE := 0.20      # 对熔岩/凤凰的额外增伤
## 【028 冰冻药剂】(原名冰霜冻露瓶, 用户 2026-10-08 改名) 抛冰瓶砸最近敌: 魔法伤 + 击退 + 冰寒减速减攻速。
## ★伤害(用户 2026-10-08): 20/35/60 + 0.8/1/1.2×攻击力 + 目标最大生命值 3/5/9%, 魔法(吃魔抗)。原为固定 40/60/100。
const VIAL_DMG_BASE := [20.0, 35.0, 60.0]
const VIAL_DMG_ATK := [0.8, 1.0, 1.2]
const VIAL_DMG_MAXHP := [0.03, 0.05, 0.09]
## ★"冰寒"这三个数原来是一行三连赋值里的裸字面量, 且移速/攻速存的是**倍率**,
##   文案说的是"-20% / -10%" ⇒ 存语义值(降幅), 倍率现推。
const VIAL_CHILL_SEC := 5.0     # 冰寒持续(秒)
const VIAL_MOVE_DOWN := 0.20    # 移动速度 −
const VIAL_ASPD_DOWN := 0.25    # 攻击速度 −(11-28 逐件审用户: 装备的冰寒统一减 25% 攻速, 原 10%; 同 120 霜语魔典)
const VIAL_MOVE_MULT := 1.0 - VIAL_MOVE_DOWN   # 推导
const VIAL_ASPD_MULT := 1.0 - VIAL_ASPD_DOWN   # 推导
const VIAL_IV := 6.0            # 每几秒抛一次(主场景 _EQ_CUSTOM_IV 引用本常量)
## ★下面两个节拍原来写死在函数里(0.32 / 0.6)。抽成常量不是"为了文案" ——
##   是**门禁要拿它推 sim**(推少了量到 0 会被误判成"效果没落"), 两边必须读同一个数。
const VIAL_WINDUP := 0.32      # 蓄力(秒) —— 抛出前的前摇
const VIAL_SPD := 600.0        # 瓶子飞行速度(码/秒)·11-25 起按速度(原固定 0.6 秒)
## 【029 寒冰法杖】法力满 → 自身上盾 + 朝最近敌推一条冰道, 推到谁才结算谁。
const FISSURE_REACH := 500.0    # 冰道长度(码)
const FISSURE_HALF_W := 90.0    # 冰道中线两侧各多宽(码)
const FISSURE_KNOCK_SEC := 0.6  # 竖直击飞滞空(秒)·抛物线输出, 代码里没有这个量
const FISSURE_WINDUP := 0.3     # 砸地前摇(秒)
const FISSURE_SWEEP_SEC := 0.9  # 冰道从起点推到最远端要多久(秒) —— 决定每个敌人几时结算
const FROST_BASE_RADIUS := 150.0    # 基础半径(码)·每层冰柱再 +ICICLE_FROST_RADIUS
const FROST_BASE_SEC := 5.0         # 基础持续(秒)·每层冰柱再 +ICICLE_FROST_SEC
const FROST_TICK_SEC := 0.5         # 每几秒一跳(跳数 = 持续 ÷ 它)
## 满层时的最终值 —— **推导, 不手写**(文案原来写死 750 码 / 15 秒 / 10 跳 / 30 跳)。
## ★这四个数看上去都像正常的技能数值, 没人会想到它们是算出来的 ——
##   上游改一下 ICICLE_FROST_RADIUS, 它们会静默地继续说谎, 而且说得很像真的。
const FROST_FULL_RADIUS := FROST_BASE_RADIUS * (1.0 + ICICLE_FROST_RADIUS * ICICLE_MAX)
const FROST_FULL_SEC := FROST_BASE_SEC + ICICLE_FROST_SEC * ICICLE_MAX
const FROST_BASE_TICKS := int(FROST_BASE_SEC / FROST_TICK_SEC)
const FROST_FULL_TICKS := int(FROST_FULL_SEC / FROST_TICK_SEC)
const FROST_MR_DOWN := 0.25         # 圈内敌方魔抗 −
const FROST_ATK_COEF := 0.25        # 每跳 ×ATK 魔法
## 【团队护盾】全体友军(含自己)一层冰霜盾; 到期/被打破/持盾者阵亡都会爆裂。
const TEAM_SHIELD_PCT := 0.05      # 护盾 = 施法者最大生命 ×
const TEAM_SHIELD_SEC := 4.0       # 护盾持续(秒)
const TEAM_SHIELD_SOLO_PCT := 0.20 # 独狼(场上无其他友军)时护盾 ×
## 推导: 独狼是常态的几倍(文案里那个 "×4")。★不另写一个 4 —— 改任一端它自动跟。
const TEAM_SHIELD_SOLO_MULT := TEAM_SHIELD_SOLO_PCT / TEAM_SHIELD_PCT
const TEAM_BURST_RADIUS := 250.0   # 爆裂半径(码)
const TEAM_BURST_COEF := 1.0       # 爆裂 ×ATK 魔法
const TEAM_BURST_SOLO_COEF := 5.0  # 独狼时的爆裂系数

## 攒一层冰柱并把属性差量结算上去(只加增量, 不重复叠)
func _ice_gain_icicle(u: Dictionary) -> void:
	var n: int = int(u.get("icicle", 0))
	if n >= ICICLE_MAX:
		return
	u["icicle"] = n + 1
	# 双抗: 按层数加百分比 —— ★2026-10-11 改由 `_recalc_stats`(唯一写入点)读 `icicle` 层数算,
	#   原来在这里直接写 def/mr, 任何 buff 触发重算就被抹掉(门禁 verify_icicle_resist_survives_recalc)。
	battle._recalc_stats(u)


func _sk_ice_frost(u: Dictionary, tgt: Dictionary) -> void:      # 寒冰龟·冰霜 ✅ (圆形冰霜场: 5秒/每0.5秒一跳/圈内-25%魔抗)
	var center: Vector2 = u["pos"]
	if tgt != null and tgt.get("alive", false):
		center = tgt["pos"]
	else:
		var es = battle._targeting._pick_enemies_of(u)
		if not es.is_empty(): center = es[0]["pos"]
	# 冰柱层加强(用户2026-07-28): 每层 半径+20% / 持续+0.5秒 → 跳数随持续一起涨(恒每0.5秒一跳)
	var ic: int = int(u.get("icicle", 0))
	var radius: float = FROST_BASE_RADIUS * (1.0 + ICICLE_FROST_RADIUS * float(ic))
	var secs: float = FROST_BASE_SEC + ICICLE_FROST_SEC * float(ic)
	var ticks: int = maxi(1, roundi(secs / FROST_TICK_SEC))
	_ice_frost_field(center, radius, secs)   # ★领域底层只建【一次】(旧版每跳重画范围环 → 闪烁)
	var tw = battle._reg_tween()
	for i in range(ticks):
		tw.tween_callback(_ice_frost_tick.bind(u, center, radius))
		tw.tween_interval(0.5)

func _ice_frost_tick(u: Dictionary, center: Vector2, radius: float) -> void:
	_ice_frost_rain(center, radius)   # 落冰(范围环已由 _ice_frost_field 常驻, 这里不再每跳重画)
	for o in battle._targeting._enemies_of(u):
		if not o.get("alive", false):
			continue
		if DetMath.dist(o["pos"], center) <= radius:
			battle._damage._buff(o, "mr", -FROST_MR_DOWN, true, 0.65)   # 圈内 -25%魔抗(刷新, 略>0.5s跳间隔)
			battle._damage._apply_damage_from(u, o, battle._atk_dmg(u, FROST_ATK_COEF, o, true), Color("#bfe9ff"))   # 每跳 0.18→0.25A(用户2026-07-30 第六轮·寒冰整只 10.8% 垫底)

## ══ 冰霜领域视觉 (2026-07-29 重做·用户「那种冰霜砸下来怎么做」) ══
##
## 旧版的问题(五条, 逐条对着改的):
##   ① 不是"砸"是"平移" —— tween 没设 EASE_IN, 匀速下滑, 没有重力感
##   ② 冰锥尖朝上 —— 用的 skills/ice-spike.png 是向上的水晶, 掉下来屁股朝地
##   ③ 落地什么都没有 —— 只是淡出, 没有碎裂/霜痕/震动
##   ④ 固定 5 片 —— 满 20 层冰柱半径 750 码时, 5 片撒在 5 倍大的圈里基本看不见
##   ⑤ 范围环每 0.5 秒重画 —— 闪烁, 不像一个稳定存在的"领域"
##
## 新版分五层(素材全新生成·未复用):
##   ① 领域底层 frost-field-ground.png —— 只在【首跳】建一次, 缓慢自转+呼吸, 跟着持续时长活
##   ② 预警      落点先出现小霜圈, 0.15 秒后冰锥才到
##   ③ 下落      frost-icicle-fall.png (尖朝下) 从 3.5 高加速坠落 (TRANS_QUAD/EASE_IN)
##   ④ 命中      GPU 冰屑粒子爆散 + 白蓝闪光 + 地面冲击环 + 极轻震屏
##   ⑤ 残留      地面霜痕渐隐
const FROST_ICICLE := "res://assets/sprites/vfx/frost-icicle-fall.png"
## ★2026-11-05 霜盘换成新画的地面冰层(旧 frost-field-ground.png 是立体白冰饼 = 一团白雾, 见 _ice_frost_field 头注)
const FROST_FLOOR := "res://assets/sprites/vfx/frost-floor.png"
const FROST_CHIP := "res://assets/sprites/vfx/frost-chip.png"

## 一跳的视觉: 按半径决定落几根, 每根独立预警→坠落→命中→残留.
func _ice_frost_rain(center: Vector2, radius: float) -> void:
	# ④ 片数跟半径走。★2026-11-05 v2: 少而大而亮(原 5~16 根细淡冰锥像下雨): 150码→3 根, 满层 750码→6 根
	var n: int = clampi(2 + int(radius / 150.0), 2, 6)
	for i in range(n):
		# 极坐标均匀采样(旧版是方形取样再 continue 掉圈外的, 实际根数经常不足)
		var a: float = battle._juice_rng.randf() * TAU
		var r: float = sqrt(battle._juice_rng.randf()) * radius
		var at: Vector2 = center + Vector2(DetMath.dcos(a), DetMath.dsin(a)) * r
		var delay: float = battle._juice_rng.randf() * 0.30      # 错峰, 不要齐刷刷一起落
		battle._pending_shots.append({"delay": delay, "fn": _frost_icicle_drop.bind(at)})

## 领域底层(只在首跳建一次)。
## ★2026-11-05 v2(用户「寒冰龟这个特效其实是不合格的」; 参考 LoL 艾尼维亚大招逐帧 docs/studies/20261105-冰霜参考-艾尼维亚大招逐帧.md):
##   旧版问题: 霜盘 frost-field-ground.png 画的是一块立起来的白冰饼(物体), 拉到 150~750 码再半透明 = 一团白雾, 把单位洗淡;
##   没有边(看不清范围); 0.35 秒慢慢淡入, 没有峰值; 每根冰锥落地再铺一个小霜盘 = 满地白圈(像水泡)。
##   v2(只为「看清楚」, 伤害 / 范围 / 跳数一个字没动):
##     ① 峰值前置: 放出那一下中心白芯一闪, 0.1 秒内到最亮(Riot: 最亮的一下只给峰值)
##     ② 底层换成新画的地面冰层 frost-floor.png(400×400; 暗灰紫底 + 细淡青裂纹 + 浅蓝亮边, 边 = 判定范围), 0.08 秒铺满; 比地面暗 ⇒ 单位站在上面更突出
##     ③ 外面一圈施法方阵营色描边常驻(左蓝右红, 与地面环敌我描边同色)
##     ④ 缓慢自转 25 度(有「活」的感觉但不抢眼)  ⑤ 结束 0.25 秒收掉
## 地面冰层本身就是暗灰紫(持续层压暗 —— 艾尼维亚大招长满后也是暗紫), 不再染色, 只留 72% 不透明让地面透出一点
const FROST_FLOOR_TINT := Color(1.0, 1.0, 1.0, 0.72)
const FROST_RIM_FRAME := 7          # skill-ring-10f.png 第 7 帧: 环宽 / 外径 0.11(第 5 帧 0.15 太粗); 自带 alpha 150
const FROST_RIM_OUTER_PX := 26.3    # 第 7 帧外径(texel, 实量)
func _ice_frost_field(center: Vector2, radius: float, secs: float) -> void:
	var tex: Texture2D = load(FROST_FLOOR)
	if tex == null or battle._world == null:
		return
	var spr := Sprite3D.new()
	spr.texture = tex
	spr.billboard = BaseMaterial3D.BILLBOARD_DISABLED           # ★贴地不朝相机 —— 它是"地面上的一层冰"
	spr.shaded = false
	spr.transparent = true
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.pixel_size = (radius * 2.0 * battle.WS) / float(maxi(1, tex.get_width()))
	spr.position = battle._world_pos(center, 0.02)
	spr.rotation_degrees = Vector3(-90.0, 0.0, 0.0)             # 平铺到地面
	spr.modulate = Color(FROST_FLOOR_TINT.r, FROST_FLOOR_TINT.g, FROST_FLOOR_TINT.b, 0.0)
	battle._world.add_child(spr)
	var tin = battle._reg_tween()
	tin.tween_property(spr, "modulate:a", FROST_FLOOR_TINT.a, 0.08)
	var trot = battle._reg_tween()
	trot.tween_property(spr, "rotation_degrees:y", 25.0, secs)
	var tout = battle._reg_tween()
	tout.tween_interval(maxf(0.1, secs - 0.25))
	tout.tween_property(spr, "modulate:a", 0.0, 0.25)
	tout.tween_callback(spr.queue_free)
	# ① 峰值前置: 中心白芯一闪(加粗冲击环试过 —— 64 像素环贴图拉到判定半径是一圈圈锯齿台阶, 实拍粗糙, 去掉)
	var g = battle._glow_bb(center, 0.3, minf(radius * 0.5, 120.0), Color(0.92, 0.98, 1.0, 0.9))
	if g != null:
		var tg = battle._reg_tween()
		tg.set_parallel(true)
		tg.tween_property(g, "scale", Vector3.ONE * 1.6, 0.10)
		tg.tween_property(g.material_override, "albedo_color", Color(0.92, 0.98, 1.0, 0.0), 0.20)
		tg.chain().tween_callback(g.queue_free)
	_frost_team_rim(center, radius, secs)


## ③ 施法方阵营色描边常驻(放技能时 _cast_skill 记下的 battle._ring_side; 拿不到就不描)。
func _frost_team_rim(center: Vector2, radius: float, secs: float) -> void:
	var side: String = str(battle._ring_side)
	if side != "left" and side != "right":
		return
	var sheet: Texture2D = load("res://assets/sprites/vfx/skill-ring-10f.png")
	if sheet == null or battle._world == null:
		return
	var tc: Color = battle.RING_RIM_LEFT if side == "left" else battle.RING_RIM_RIGHT
	var rim := Sprite3D.new()
	rim.texture = sheet
	rim.hframes = battle.RING_ANIM_FRAMES
	rim.frame = FROST_RIM_FRAME
	rim.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	rim.axis = Vector3.AXIS_Y
	rim.shaded = false
	rim.transparent = true
	rim.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	rim.pixel_size = (radius * battle.WS) / FROST_RIM_OUTER_PX * battle.RING_RIM_SCALE   # 恒定只放一次, 不连续缩放
	rim.modulate = Color(tc.r, tc.g, tc.b, 0.0)
	rim.position = battle._world_pos(center, 0.025)
	rim.set_meta("frost_rim_side", side)
	battle._world.add_child(rim)
	var tw = battle._reg_tween()
	tw.tween_property(rim, "modulate:a", battle.RING_RIM_A, 0.08)
	tw.tween_interval(maxf(0.1, secs - 0.33))
	tw.tween_property(rim, "modulate:a", 0.0, 0.25)
	tw.tween_callback(rim.queue_free)

## 一根冰锥的完整生命: 预警圈 → 加速坠落 → 命中(粒子+闪光+环+震) → 霜痕残留.
func _frost_icicle_drop(at: Vector2) -> void:
	if battle._world == null:
		return
	# ② 预警: ★2026-11-04 每根冰锥的小霜圈去掉 —— 探针量到一局两分钟 1115 个(加上落地环共 2230 个, 占全场地面环 97%),
	#   霜盘(_ice_frost_field)已经标出整个危险范围; 再给每根配环 = Riot「什么都重要就什么都不重要」(方案书 20261104b P5)
	var tex: Texture2D = load(FROST_ICICLE)
	if tex == null:
		return
	var spr := Sprite3D.new()
	spr.texture = tex
	spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	spr.shaded = false
	spr.transparent = true
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.pixel_size = (78.0 * battle.WS) / float(maxi(1, tex.get_height()))   # v2: 54 → 78 码(大一半)
	spr.modulate = Color(1.15, 1.30, 1.50, 1.0)                                 # v2: 过曝提亮(无光照下 >1 生效), 尖端亮读出「砸」
	var ground: Vector3 = battle._world_pos(at, 0.06)
	spr.position = ground + Vector3(0.0, 3.5, 0.0)              # ③ 起点抬高(旧版 2.2)
	battle._world.add_child(spr)
	var tw = battle._reg_tween()
	tw.bind_node(spr)
	tw.tween_interval(0.06)                                     # v2: 预警圈去掉了, 不用再等
	# ★重力感: TRANS_QUAD + EASE_IN, 0.22 秒(旧版线性 0.35 秒)
	tw.tween_property(spr, "position", ground, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		if is_instance_valid(spr):
			spr.queue_free()
		_frost_impact(at))

## ④ 命中: GPU 冰屑粒子 + 白蓝闪光(11-04 / 11-05 去掉了冲击环、震屏、霜痕, 见函数里)
func _frost_impact(at: Vector2) -> void:
	if battle._world == null:
		return
	_frost_chips(at)                                            # 粒子
	var g = battle._glow_bb(at, 0.35, 46.0, Color(0.80, 0.95, 1.0, 0.85))   # 闪光
	if g != null:
		var tg = battle._reg_tween()
		tg.set_parallel(true)
		tg.tween_property(g, "scale", Vector3.ONE * 2.1, 0.14)
		tg.tween_property(g.material_override, "albedo_color", Color(0.80, 0.95, 1.0, 0.0), 0.16)
		tg.chain().tween_callback(g.queue_free)
	## 地面冲击环 ★2026-11-04 去掉; 震屏 ★11-04 战斗中不震; 霜痕 ★11-05 去掉(每根一个小霜盘 = 满地白圈像水泡) —— 落地反馈 = 闪光 + 冰屑

## GPU 冰屑粒子: 向上+外扩, 重力回落. 照 battle_vfx._impact_particles 的结构改配色/形状.
func _frost_chips(at: Vector2) -> void:
	var ps := GPUParticles3D.new()
	ps.amount = 9
	ps.lifetime = 0.42
	ps.one_shot = true
	ps.explosiveness = 1.0
	ps.local_coords = false
	var mat := ParticleProcessMaterial.new()
	mat.direction = Vector3(0, 1, 0)
	mat.spread = 78.0
	mat.initial_velocity_min = 1.8
	mat.initial_velocity_max = 4.2
	mat.gravity = Vector3(0, -11.0, 0)
	mat.scale_min = 0.5
	mat.scale_max = 1.25
	mat.angular_velocity_min = -220.0
	mat.angular_velocity_max = 220.0
	mat.color = Color(0.82, 0.95, 1.0, 1.0)
	ps.process_material = mat
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	dm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var chip: Texture2D = load(FROST_CHIP)
	if chip != null:
		dm.albedo_texture = chip
	dm.albedo_color = Color(0.88, 0.97, 1.0, 1.0)
	var qm := QuadMesh.new()
	qm.size = Vector2(0.13, 0.13)
	qm.material = dm
	ps.draw_pass_1 = qm
	ps.position = battle._world_pos(at, 0.35)
	battle._world.add_child(ps)
	ps.emitting = true
	var tw = battle._reg_tween()
	tw.tween_interval(ps.lifetime + 0.15)
	tw.tween_callback(ps.queue_free)

## ⑤ 残留: 落点一小片霜痕, 0.9 秒渐隐(复用领域那张图缩小).
func _sk_ice_freeze(u: Dictionary, tgt: Dictionary) -> void:
	if tgt == null or not tgt.get("alive", false):
		return
	var stun: float = FREEZE_STUN_SEC if int(u.get("icicle", 0)) >= ICICLE_MAX else 0.0
	battle._ballistics._fire_ice_shard(u, tgt, battle._atk_dmg(u, FREEZE_DMG, tgt, true), stun)
	battle._damage._heal(u, float(u.get("def", 0.0)) + float(u.get("mr", 0.0)))

func _sk_ice_team_shield(u: Dictionary) -> void:               # 寒冰龟·团队护盾(用户2026-07-11重设计·120龟能): 全体友军5%施法者maxHp冰霜盾4秒·盾破/到期爆炸250码1×ATK魔法; 独狼(无其他友军)盾×4·爆炸5×ATK
	var others = battle._targeting._allies_of(u, false)                         # 不含自己
	var solo: bool = others.is_empty()
	var shield_amt: float = u["maxHp"] * (TEAM_SHIELD_SOLO_PCT if solo else TEAM_SHIELD_PCT)   # 5%施法者maxHp; 独狼×4=20%
	var boom_mult: float = TEAM_BURST_SOLO_COEF if solo else TEAM_BURST_COEF                     # 爆炸1×ATK; 独狼5×ATK
	for o in battle._targeting._allies_of(u):                                    # 含自己=全体友军
		_frost_shield_burst(o)                                 # 若已挂上一发未爆→先结算(防覆盖丢爆裂)
		battle._damage._grant_shield(o, shield_amt, TEAM_SHIELD_SEC)                      # 冰霜盾·4秒
		o["frost_shield_until"] = battle._t + TEAM_SHIELD_SEC                     # 爆裂追踪(独立通用shield_until): 到期/盾清零/持盾者死 任一→爆
		o["frost_shield_src"] = u
		o["frost_shield_boom"] = boom_mult
		battle._aura_vfx("res://assets/sprites/vfx/fx-hex-bubble.png", o, 62.0, Color(0.68, 0.9, 1.0, 0.62), 4.0, 0.9)   # 六棱冰晶护盾泡(4秒·罩住友军)

# 冰霜护盾爆裂: 到期/被打破(盾清零)/持盾者死 触发 → 持盾者250码内敌 boom×ATK 魔法 + 冰爆冲击环
# 冰霜护盾爆裂: 到期/被打破(盾清零)/持盾者死 触发 → 持盾者250码内敌 boom×ATK 魔法 + 冰爆冲击环
func _frost_shield_burst(ally: Dictionary) -> void:
	if float(ally.get("frost_shield_until", 0.0)) <= 0.0:
		return
	ally["frost_shield_until"] = 0.0
	if battle._burst_depth >= 32:                    # 与泡泡盾共用级联深度上限(死亡链互爆防卡死·用户2026-07-19)
		if not battle._burst_cap_warned:
			battle._burst_cap_warned = true
			printerr("[GUARD] 泡泡/冰霜盾爆裂级联深度超32→截断(防卡死)")
		return
	battle._burst_depth += 1
	var src = ally.get("frost_shield_src", null)
	var boom: float = float(ally.get("frost_shield_boom", 1.0))
	ally.erase("frost_shield_src")
	if src is Dictionary:
		var c: Vector2 = ally["pos"]
		for o in battle._targeting._enemies_of(src):
			if o.get("alive", false) and DetMath.dist(o["pos"], c) <= TEAM_BURST_RADIUS:
				battle._damage._apply_damage_from(src, o, battle._atk_dmg(src, boom, o, true), Color("#bfe9ff"))   # boom×ATK 魔法(1或5)
		battle._burst_vfx("res://assets/sprites/vfx/fx-shock-ring.png", c, 520.0, 0.14)   # 冰爆冲击环(≈250码半径)
		battle._skill_ring(c, Color(0.68, 0.9, 1.0, 0.6), TEAM_BURST_RADIUS)
		battle._vfx._impact_particles(c, 0.0); battle._shake(0.05)
	battle._burst_depth -= 1


# 寒冰登场寒气特效: 蓝霜地环×2 + 上升冰晶 (敌人小, 寒冰自身big)
func _ice_chill_vfx(pos2d: Vector2, big: bool = false, side: String = "") -> void:
	var r: float = 84.0 if big else 52.0
	battle._skill_ring(pos2d, Color(0.55, 0.85, 1.0, 0.95), r, side)         # 外层寒环(side = 寒冰龟那一方, 敌我描边)
	battle._skill_ring(pos2d, Color(0.85, 0.96, 1.0, 0.55), r * 0.5, side)  # 内层亮霜
	var n: int = 8 if big else 5
	var tex = "res://assets/sprites/skills/ice-spike.png"
	var has_tex = ResourceLoader.exists(tex)
	for i in range(n):
		var sh = Sprite3D.new()
		if has_tex:
			sh.texture = load(tex)
			sh.pixel_size = 0.02 if big else 0.013
			sh.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		else:
			sh.texture = VfxTex._make_bolt_texture(Color(0.6, 0.85, 1.0))
			sh.pixel_size = 0.01
		sh.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sh.shaded = false
		sh.transparent = true
		sh.modulate = Color(0.62, 0.86, 1.0, 0.95)
		var ang = TAU * float(i) / float(n)
		var off = Vector2(DetMath.dcos(ang), DetMath.dsin(ang)) * (r * 0.45)
		sh.position = battle._world_pos(pos2d + off, 0.35)
		battle._world.add_child(sh)
		var tw = battle._reg_tween()
		tw.set_parallel(true)
		tw.tween_property(sh, "position:y", sh.position.y + (0.9 if big else 0.6), 0.55)
		tw.tween_property(sh, "modulate:a", 0.0, 0.55)
		tw.chain().tween_callback(sh.queue_free)
