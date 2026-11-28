class_name RainbowSystem
extends RefCounted
## 彩虹龟技能系统
## 类内名不变;外部名加 battle.

## ★彩虹数值单一事实源(用户2026-07-28 第一轮加强·整只 14.1% 倒二)。文案在 data/pets.json，改这里要同步改那边。
## 【反射弹射】敌我之间交替弹射, 每段效果相同不递减。
const REFLECT_BOUNCES := 6       # 共几段
const REFLECT_COEF := 0.5        # 每段: 治友 ×ATK 生命 / 伤敌 ×ATK 魔法
## 【强化棱镜(打包被动)】每 N 秒抽一色
const PRISM_PROC_SEC := 5.0
const PRISM_LIFESTEAL := 0.10    # 橙: 全队 + 生命偷取
const PRISM_BUFF_SEC := 5.0      # 橙/青/紫 的持续(秒)
const PRISM_BURN_COEF := 0.67    # 黄: 随机敌灼烧层数 = ×ATK
const PRISM_CHILL_DOWN := 0.25   # 青: 冰寒(全游戏统一一套)降低攻速(11-28 冰寒统一: 原 30%, 不减移速)
const PRISM_CHILL_ASPD := 1.0 - PRISM_CHILL_DOWN   # 推导: 代码要的剩余倍率
const PRISM_CHILL_MOVE := 0.20   # 青: 冰寒(全游戏统一一套)降低移速
const PRISM_CHILL_MOVE_MULT := 1.0 - PRISM_CHILL_MOVE
const PRISM_SHIELD_SCALE := 1.0     # 棱镜护盾: 每人 ×ATK 护盾 (0.65→1.0)
## 【全色风暴】自身周围的持续区域, 每跳打伤害 + 削双抗 + 治友军。
const STORM_SEC := 4.0              # 风暴持续(秒)·期间锁龟能不被打断
const STORM_TICK_SEC := 0.5         # 每几秒一跳
const STORM_TICKS := int(STORM_SEC / STORM_TICK_SEC)   # 推导: 共几跳
const STORM_MAGIC_COEF := 0.1       # 每跳 ×ATK 魔法
const STORM_TRUE_COEF := 0.05       # 每跳 ×ATK 真实
const STORM_SHRED := 0.20           # 每跳把圈内敌的护甲与魔抗各 -(百分比)
const STORM_RADIUS := 300.0         # 全色风暴: 半径码 (140→300)
const STORM_ALLY_HEAL := 0.25       # 全色风暴: 每跳圈内友军回 ×ATK 生命 (新增)
## 【被动·棱镜】每 N 秒随机换一种颜色, 普攻附带对应效果。
const PRISM_COLOR_SEC := 6.0        # 每几秒换一次颜色
## 【七彩光束(普攻)】单段物理 + 按当前棱镜颜色附加效果。
const BEAM_COEF := 0.9              # 单段 ×ATK 物理(真值在主场景的普攻表, 那里引用本常量)
const BEAM_HITS := 1                # 段数
const PRISM_RED_TRUE := 0.25        # 红: 普攻额外 ×ATK 真实伤害
const PRISM_BLUE_SHIELD := 0.20     # 蓝: 每次普攻获得 ×ATK 护盾
const PRISM_BLUE_SEC := 4.0         # 蓝盾持续(秒)
const PRISM_GREEN_HEAL := 0.025     # 绿: 每次普攻回复【已损生命】×
const PRISM_ATK_FROM_HP := 0.02     # 棱镜转化: 获得 =2%最大生命 的攻击力
## ★2026-07-28 第二轮实测后回调 10%→2%(用户拍板): 10% 让 Lv5 无装备下 ATK 48→163.9(3.4倍),
##   而彩虹全部技能都是 ×ATK 系数 → 等于所有技能同时乘 3.4 → 三技能全冲进前三
##   (全色风暴 8.4%→98.8% / 棱镜护盾 9.6%→96.4% / 反射 24.1%→96.4%)。
##   教训: 探针当时只验了"转化数值算得对不对", 没验它对战斗强度的量级影响。
const PRISM_ASPD_PER_ATK := 0.003   # 棱镜转化: 获得 =(0.3×攻击力)% 的攻速 → 每1点攻击力 +0.3%

var battle

func _init(b) -> void:
	battle = b

## 棱镜转化(用户2026-07-28「这两条被动我要实时的」「实时变化」): 每帧跟当前最大生命/攻击力走,
## 中途吃到加血量/加攻的装备或buff立刻反映, 不是登场算死一次。
## ★写法要点(与冰柱同一套, 别改成累乘):
##   · 攻击力记【已加量】只补差额 → 别的攻击buff照常叠在上面, 反复调用不翻倍
##   · 攻速从【无棱镜的基准间隔】整体重算 → 绝不在现值上累除, 累除会随帧数漂移
func _rainbow_prism_convert(u: Dictionary) -> void:
	var want: float = float(u["maxHp"]) * PRISM_ATK_FROM_HP
	var had: float = float(u.get("_prism_atk_add", 0.0))
	if absf(want - had) > 0.01:
		u["atk"] = float(u["atk"]) + (want - had)
		u["base_atk"] = float(u.get("base_atk", 0.0)) + (want - had)
		u["_prism_atk_add"] = want
	var iv0: float = float(u.get("_prism_base_iv", 0.0))
	if iv0 <= 0.0:
		iv0 = float(u["atk_interval"]); u["_prism_base_iv"] = iv0
	u["atk_interval"] = iv0 / (1.0 + PRISM_ASPD_PER_ATK * float(u["atk"]))

func _rainbow_enh_prism_proc(u: Dictionary) -> void:          # 强化棱镜4色(用户设计·每5秒抽1): 橙全体友军+10%吸血5s / 黄随机敌灼烧0.67A / 青随机敌冰寒5s / 紫随机敌诅咒5s
	var c: int = battle._battle_rng.randi() % 4
	var es: Array = battle._targeting._pick_enemies_of(u)
	match c:
		0:
			for o in battle._targeting._allies_of(u):
				battle._damage._buff(o, "lifesteal", PRISM_LIFESTEAL, false, PRISM_BUFF_SEC)
			battle._vfx._float_text(u["pos"] + Vector2(0, -60), "橙·全体生命偷取", Color("#ff9d3c"))
		1:
			if not es.is_empty():
				var t = es[battle._battle_rng.randi() % es.size()]
				battle._damage._apply_dot_stacks(t, "burn", maxi(1, int(round(float(u["atk"]) * PRISM_BURN_COEF))), u)
		2:
			if not es.is_empty():
				var t2 = es[battle._battle_rng.randi() % es.size()]
				battle._damage.apply_chill(t2, PRISM_CHILL_MOVE_MULT, PRISM_CHILL_ASPD, PRISM_BUFF_SEC)   # 冰寒-30%攻速5秒(走统一入口: 原来直接覆盖, 会把别人给的移速冰寒续上 5 秒)
		3:
			if not es.is_empty():
				var t3 = es[battle._battle_rng.randi() % es.size()]
				battle._damage._add_curse(t3, PRISM_BUFF_SEC, u)             # 诅咒每秒5%maxHp真伤5秒
	battle._skill_ring(u["pos"], Color(0.8, 0.6, 1.0, 0.4), 48.0)

# 棱镜护盾施法特效: 七彩爆发从彩虹龟扩散 + 每友军护盾罩+棱镜色pop (用户2026-07-13补·"棱镜"主题)
func _rainbow_prism_shield_vfx(u: Dictionary) -> void:
	# 施法者: 6色空心环错峰扩散 → 彩虹涟漪(空心+alpha混合→色分明不糊白)
	for i in range(battle._PRISM_RAINBOW.size()):
		var col: Color = battle._PRISM_RAINBOW[i]
		var tw = battle._reg_tween()
		tw.tween_interval(i * 0.07)
		tw.tween_callback(func() -> void:
			if not u.get("alive", false): return
			var r = Sprite3D.new()
			r.texture = VfxTex._make_ring_texture(col)
			r.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			r.shaded = false; r.transparent = true
			r.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST   # ★像素贴图: LINEAR 会把它糊成渐变(spec 阶段 4 第一条)
			r.modulate = Color(col.r, col.g, col.b, 0.95)
			r.pixel_size = (66.0 * battle.WS) / 96.0
			r.position = battle._world_pos(u["pos"], 0.9)
			battle._world.add_child(r)
			var rt = battle._reg_tween(); rt.set_parallel(true)
			rt.tween_property(r, "scale", Vector3.ONE * 4.2, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			rt.tween_property(r, "modulate:a", 0.0, 0.55)
			rt.chain().tween_callback(r.queue_free))
	battle._shake(battle.JUICE_SHAKE_HEAVY)
	# 每友军: 护盾罩(复用现成)
	for o in battle._targeting._allies_of(u):
		battle._shield_dome(o)

func _rainbow_storm_tick(u: Dictionary, center: Vector2, radius: float, ti: int) -> void:
	if not u.get("alive", false):
		return
	var col: Color = battle._PRISM_RAINBOW[ti % battle._PRISM_RAINBOW.size()]
	# 每跳: 中心冲击波脉冲(贴地扩散环·当跳色→节拍可感)
	var pulse = Sprite3D.new()
	pulse.texture = VfxTex._make_ring_texture(Color(1, 1, 1))
	pulse.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	pulse.axis = Vector3.AXIS_Y
	pulse.shaded = false; pulse.transparent = true
	pulse.modulate = Color(col.r, col.g, col.b, 0.9)
	pulse.position = battle._world_pos(center, 0.08)
	pulse.pixel_size = (60.0 * battle.WS) / 96.0
	battle._world.add_child(pulse)
	var ptw = battle._reg_tween(); ptw.set_parallel(true)
	ptw.tween_property(pulse, "scale", Vector3.ONE * (radius * 2.0 / 60.0), 0.5)
	ptw.tween_property(pulse, "modulate:a", 0.0, 0.5)
	ptw.chain().tween_callback(pulse.queue_free)
	# 圈内敌: 削护甲魔抗 + 伤害 + 碎甲可视化
	for o in battle._targeting._enemies_of(u):
		if not o.get("alive", false):
			continue
		if DetMath.dist(o["pos"], center) <= radius:
			battle._damage._buff_refresh(o, "def", -STORM_SHRED, true, "rainbow_storm_def", STORM_TICK_SEC + 0.15)   # 圈内-20%护甲(同源只留一条·10-16: 原来每跳追加一条, 0.65 秒窗口里叠到 -40%)
			battle._damage._buff_refresh(o, "mr", -STORM_SHRED, true, "rainbow_storm_mr", STORM_TICK_SEC + 0.15)    # 圈内-20%魔抗
			battle._damage._apply_damage_from(u, o, battle._atk_dmg(u, STORM_MAGIC_COEF, o, true), Color("#ff8ad8"))
			battle._damage._apply_damage_from(u, o, int(u["atk"] * STORM_TRUE_COEF), Color("#fff0a0"), 0.0, true)   # 8跳共0.8魔+0.4真=原值
			battle._storm_shred(o)   # ★碎甲: 把"削护甲魔抗"可视化
	# 圈内友军: 每跳回0.25ATK (用户2026-07-28加强: 风暴从纯AOE→攻防一体的团队站场区)
	for a in battle._targeting._allies_of(u):
		if a.get("alive", false) and DetMath.dist(a["pos"], center) <= radius:
			battle._damage._heal(a, u["atk"] * STORM_ALLY_HEAL)

# 碎甲: 削防御的可视化(AI棱镜碎片爆在敌人身上)
func _rainbow_storm_end(u: Dictionary) -> void:
	for n in u.get("storm_nodes", []):
		if n == null or not is_instance_valid(n):
			continue
		if n is GPUParticles3D:
			n.emitting = false                       # 停发, 剩余粒子自然消散再销
			var dt = battle._reg_tween(); dt.tween_interval(1.4); dt.tween_callback(n.queue_free)
		else:
			var ft = battle._reg_tween(); ft.tween_interval(0.25); ft.tween_callback(n.queue_free)
	u["storm_nodes"] = []
	var disc = u.get("storm_disc", null)   # 兼容旧字段(防遗留)
	if disc != null and is_instance_valid(disc):
		disc.queue_free()
	u["storm_disc"] = null

func _sk_rainbow_shield(u: Dictionary) -> void:                  # 彩虹龟·棱镜护盾 ✅
	_rainbow_prism_shield_vfx(u)   # 七彩棱镜爆发+每友军护盾罩(用户2026-07-13补施法特效)
	for o in battle._targeting._allies_of(u):
		battle._damage._grant_shield(o, u["atk"] * PRISM_SHIELD_SCALE, PRISM_BLUE_SEC)   # 彩虹棱镜护盾(通用护盾4秒·用户2026-07-28: 0.65→1.0ATK)

const STORM_VORTEX_PEAK_A := 0.92   # 放出那一下(峰值)
const STORM_VORTEX_HOLD_A := 0.24   # 持续 4 秒期间(加性混合; 0.34 实拍仍偏亮, 0.24 看得出七彩在转, 单位不被洗白)
const STORM_PARTICLES := 100

func _sk_rainbow_storm(u: Dictionary) -> void:                  # 彩虹龟·全色风暴 (重做2026-07-13: AI棱镜漩涡+GPU彩虹粒子+碎甲可视化-20%护甲魔抗+亮边AOE·期间锁龟能)
	u["storm_until"] = battle._t + STORM_SEC                 # 风暴4秒期间龟能锁定(用户)
	var center: Vector2 = u["pos"]              # 固定施法点
	var radius = STORM_RADIUS
	var nodes: Array = []
	# ① 旋转棱镜漩涡(AI素材·贴地·加性发光·4s转3圈)
	var vtex: Texture2D = load("res://assets/sprites/vfx/rainbow-vortex.png")
	if vtex != null:
		var pivot = Node3D.new()
		pivot.position = battle._world_pos(center, 0.06)
		battle._world.add_child(pivot)
		var mi = MeshInstance3D.new()
		var q = QuadMesh.new(); q.size = Vector2(radius * 2.3 * battle.WS, radius * 2.3 * battle.WS)
		mi.mesh = q
		var m = StandardMaterial3D.new()
		m.albedo_texture = vtex
		m.albedo_color = Color(1, 1, 1, 0)
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD          # 加性发光(黑底自然透明)
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST   # ★像素贴图: LINEAR 会把它糊成渐变(spec 阶段 4 第一条)
		mi.material_override = m
		mi.rotation_degrees = Vector3(-90, 0, 0)              # 躺平贴地
		pivot.add_child(mi)
		## ★2026-11-05 持续层压暗(审核片: 高饱和彩虹盘整整 4 秒满亮、盖住半个画面, 单位看不清;
		##   Riot 风格指南「持续层要暗, 最亮只给峰值」, 方案书 20261104b R3): 放出 0.25 秒满亮(峰值) → 0.45 秒压到 0.34 维持
		var fin = battle._reg_tween()
		fin.tween_property(mi, "material_override:albedo_color", Color(1, 1, 1, STORM_VORTEX_PEAK_A), 0.25)
		fin.tween_property(mi, "material_override:albedo_color", Color(1, 1, 1, STORM_VORTEX_HOLD_A), 0.45)
		var spin = battle._reg_tween(); spin.tween_property(pivot, "rotation:y", -TAU * 3.0, 4.0)   # 4s转3圈
		nodes.append(pivot)
	# ② 亮边圈(AOE边界·贴地)
	var rim = Sprite3D.new()
	rim.texture = VfxTex._make_ring_texture(Color(1, 1, 1))
	rim.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	rim.axis = Vector3.AXIS_Y
	rim.shaded = false; rim.transparent = true
	rim.modulate = Color(0.78, 0.9, 1.0, 0.6)    # 11-05 0.85→0.6(边界仍清楚, 不再是一圈刺眼白边)
	rim.position = battle._world_pos(center, 0.05)
	rim.pixel_size = (radius * 2.0 * battle.WS) / 96.0
	battle._world.add_child(rim)
	nodes.append(rim)
	# ③ GPU彩虹粒子(圆盘内上升·全光谱ramp·240颗=暴风能量/体积)
	var ps = battle._storm_particles(center, radius)
	if ps != null:
		ps.amount = STORM_PARTICLES   # 11-05 240→100: 加性彩虹粒子满盘飘, 和漩涡一起把单位洗白
		nodes.append(ps)
	u["storm_nodes"] = nodes
	var tw = battle._reg_tween()
	for i in range(STORM_TICKS):   # 4秒 / 每0.5秒 = 8跳
		tw.tween_callback(_rainbow_storm_tick.bind(u, center, radius, i))
		tw.tween_interval(STORM_TICK_SEC)
	tw.tween_callback(_rainbow_storm_end.bind(u))

# 全色风暴 GPU 粒子: 圆盘内发射, 上升, 全光谱彩虹ramp (240颗=暴风能量体积)
func _sk_rainbow_reflect(u: Dictionary) -> void:               # 彩虹龟·反射弹射 (重做2026-07-13: 棱镜光束敌我间反射弹跳·治友绿/伤敌全色魔法)
	var allies = battle._targeting._allies_of(u)
	var enemies = battle._targeting._pick_enemies_of(u)   # ★10-11 A3: 按下标挑弹射目标走 _pick_enemies_of(排除站在岛外的大师, §PICK-TARGET); 结算仍按范围扫到谁算谁 (原来会挑到大师, 白打一段)
	var prev: Vector2 = u["pos"]                # 弹射起点=彩虹龟
	for i in range(REFLECT_BOUNCES):
		var _ally: bool = (i % 2 == 0)
		var target = null
		if _ally:
			if not allies.is_empty(): target = allies[(i / 2) % allies.size()]
		else:
			if not enemies.is_empty(): target = enemies[(i / 2) % enemies.size()]
		if target == null: continue
		var from_p: Vector2 = prev
		var tp: Vector2 = target["pos"]
		prev = tp                               # 下一段从这里继续弹(链式反射)
		var tref: Dictionary = target
		var _col: Color = battle._PRISM_RAINBOW[i]
		var tw = battle._reg_tween()
		tw.tween_interval(float(i) * 0.22)      # 逐段错峰=看得见弹射依次跳(0.09→0.22减慢·用户2026-07-14)
		tw.tween_callback(func() -> void:
			if not u.get("alive", false) or battle._damage.is_controlled(u): return   # 弹射途中彩虹龟阵亡 / 被控: 剩下几段不再发(10-16)
			battle._beam_vfx("res://assets/sprites/vfx/fx-energy-beam.png", from_p, tp, 30.0, Color(_col.r, _col.g, _col.b, 0.9), 0.55, 0.9)   # 棱镜反射光束(当跳色·时长0.3→0.55更慢更看得清)
			if _ally:
				if tref.get("alive", false): battle._damage._heal(tref, u["atk"] * REFLECT_COEF)
				battle._reflect_pop(tp, float(tref.get("height", 0.0)), Color(0.3, 1.0, 0.5, 0.9))    # 治友=绿pop
			else:
				if tref.get("alive", false): battle._damage._apply_damage_from(u, tref, battle._atk_dmg(u, REFLECT_COEF, tref, true), Color("#ff8ad8"))
				battle._reflect_pop(tp, float(tref.get("height", 0.0)), Color(_col.r, _col.g, _col.b, 0.95)))   # 伤敌=当跳色pop

# 反射弹射命中pop(加性glow缩放淡出)
