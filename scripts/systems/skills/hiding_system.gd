class_name HidingSystem
extends RefCounted
const SpriteArt := preload("res://scripts/util/sprite_art.gd")
## 缩头龟(含随从小将)技能系统
## 类内名不变;外部名加 battle.

## ★★2026-08-22 文案根除: 下面这些原来是函数体里的裸字面量。
## 【防御】护盾 + 护甲, 两者时长不同; 护盾到期把剩余部分按比例转生命。
## 【喊龟(被动)】开局随机召唤一只 A/B/C 稀有度的龟当随从, 属性按原龟打折。
## 【缩壳(普攻)】每击永久涨双抗 + 一小块盾, 真值在主场景普攻表与 rider。
const BASIC_COEF := 1.0          # ×ATK 物理
const HARDEN_RESIST := 1.0       # 每击 +护甲/+魔抗(永久累积)
const HARDEN_SHIELD := 0.1       # 每击护盾 = ×ATK
## 【缩头】给随从灌龟能 + 自身缩壳一段时间(高减伤但不能动)。
const SHRINK_MINION_ENERGY := 0.5  # 给随从灌 = 该技龟能消耗 ×
const SHRINK_SEC := 3.0            # 缩壳持续(秒)·期间定身且锁龟能
const SHRINK_DR := 0.80            # 缩壳期间的伤害减免
const MINION_HP_SCALE := 0.40    # 随从最大生命 = 原龟 ×
const MINION_ATK_SCALE := 0.80   # 随从攻击力 = 原龟 ×
const DEFEND_SHIELD_PCT := 0.20   # 护盾 = 自身最大生命 ×
const DEFEND_SHIELD_SEC := 4.0    # 护盾持续(秒)·持盾期锁龟能
const DEFEND_DEF_UP := 0.20       # 护甲提升
const DEFEND_DEF_SEC := 5.0       # 护甲加成持续(秒)
const DEFEND_CONVERT := 0.20      # 到期时把【剩余护盾】× 此值转成生命
## 【强化随从】给随从的一组增益(随从先死则本体永久继承, 可叠)。
const EMPOWER_SEC := 5.0          # 持续(秒)
const EMPOWER_STAT := 0.10        # 攻击力 / 护甲 / 魔抗 / 生命偷取 各 +
const EMPOWER_CRIT := 0.20        # 暴击率 +

var battle

func _init(b) -> void:
	battle = b

# 小将立绘字典 (静态单帧: minion.png 前排 / minion-back.png 后排 / minion-elite.png 精英)
func _minion_sprite_dict(is_elite: bool, is_back: bool) -> Dictionary:
	## 近战小将(11-11 珊瑚骑士)待机是一条帧表(呼吸 4 格), 与动作同一种 192 方帧 ⇒ 立绘 = 动作第 0 帧(verify_minion_idle_align)
	var idle_sheet: String = "pets/animations/elite/idle.png" if is_elite else ("pets/animations/ranged/idle.png" if is_back else MELEE_IDLE_SHEET)   # 11-11 三种小将都重做
	if ResourceLoader.exists(battle.SPRITE_DIR + idle_sheet):
		var it: Texture2D = load(battle.SPRITE_DIR + idle_sheet)
		var ih: int = it.get_height()
		var nf: int = maxi(1, it.get_width() / ih)
		return {"tex": it, "frames": nf, "fps": MELEE_IDLE_FPS, "frame_h": ih, "hframes": nf, "vframes": 1, "loop": true}
	var img: String = "pets/minion-elite.png" if is_elite else ("pets/minion-back.png" if is_back else "pets/minion.png")
	var path: String = battle.SPRITE_DIR + img
	var tex: Texture2D = load(path) if ResourceLoader.exists(path) else null
	var th: int = tex.get_height() if tex != null else 64
	return {"tex": tex, "frames": 1, "fps": 1.0, "frame_h": th, "hframes": 1, "vframes": 1, "loop": false}

# 龟蛋立绘字典 (pets/egg.png = 单蛋 3帧 idle 动画横排 79×80, 修: 原当 frames:1 显成"3蛋并排")
# ═════ 小将主动技(用户2026-07-18): 近战人体浪板 / 远程追踪火箭筒 (各120龟能·射程2000) ═════
## ★2026-11-04 进文案的数字从下面两个技能的字面量抽成常量(值一个不改, 规则指纹门禁证明对局结果不变)。
##   文案 scripts/gamedata/minion_codex.gd 用 {C:HidingSystem.X} / {N:HidingSystem.X*ATK} 引 —— 改数值只改这里,
##   面板 / 图鉴的数字跟着变(原来文案是手写的「400% 攻击力」, 与代码各写一份)。
## 火箭炮口离地(米): 11-11 海螺炮手瞄准时炮口在脚底上 51 像素(本体 100 像素 = 1.5 米) ≈ 0.77 米; 原来 0.95 是旧红色炮手的肩炮
const ROCKET_MUZZLE_H := 0.77
## 远程小将普攻弹体从炮口出(11-11): 站姿炮口在腰带扣前 50 像素 ≈ 0.75 米 ≈ 31 码、脚底上 74 像素 ≈ 1.1 米
const RANGED_MUZZLE_FWD := 31.0
const RANGED_MUZZLE_UP := 1.1
const ROCKET_CHARGE_SEC := 1.5          # 远程·追踪火箭筒: 蓄力(秒)。★动画 ACTION_RANGED 焊死等于它(verify_elite_anim 读这个常量)
const ROCKET_ATK_COEF := 4.0            # 核爆 ×ATK 物理
const ROCKET_HEALCUT_PCT := 0.5         # 核爆附带治疗削减
const ROCKET_HEALCUT_SEC := 4.0         # 治疗削减持续(秒)
const SURF_HEAL_COEF := 2.0             # 近战·人体浪板: 起跳回复 ×ATK
const SURF_STUN_SEC := 1.1              # 铁链眩晕(秒)·覆盖整个空中顿 + 俯冲
const SURF_CONTACT_MAXHP_PCT := 0.10    # 接触: 目标最大生命 × 物理
const SURF_RIDE_ATK_COEF := 2.0         # 踩滑全程合计 ×ATK 物理(按 0.1 秒一跳均摊到 slide_dur)
const SURF_PASS_ATK_COEF := 1.5         # 沿途撞到的敌人 ×ATK 物理 + 击退
## 被铁链拉向目标的飞行速度(码/秒)。用户 11-08「把自己拉向对面这个时间现在是固定的…改成就是以这个速度去飞行」:
##   原来不管多远都固定 0.3 秒(技能射程 2000, 远了等于瞬移)。速度参考 LoL 钩拉类约为移速 4 ~ 5 倍。
const SURF_PULL_SPD := 500.0
const SURF_PULL_MIN := 0.12            # 贴脸时的保底时长(秒), 免得动作一闪而过
## 近战小将待机帧表(11-11 珊瑚骑士: 一张图 + 腰带以上下沉 0/1/2/1 像素, 每格 0.2 秒)
const MELEE_IDLE_SHEET := "pets/animations/melee/idle.png"
const MELEE_IDLE_FPS := 5.0
## 俯冲帧条格数(tools/assetgen/build_melee_minion.py SLOTS["dive"]): 播放速度 = 格数 ÷ 拉人秒数
const MELEE_DIVE_SLOTS := 8.0
## 穿刺链(11-11 用户「链头应该是那种尖的穿刺…穿刺过敌人的身体」「当他把自己拽过去的时候，这个铁链的尖头在哪里？」):
##   链头 = 手上那个三刺头(vfx/melee-chain-head.png, build_melee_minion.py 从动作帧原样裁), 0.68 离开手腕、
##   按 SURF_CHAIN_SPD 飞到敌人胸口扎穿、拉人时钉住不动, 撞上前 SURF_CHAIN_RETRACT 秒拔出收回手腕。
const SURF_CHAIN_SPD := 2500.0   # 链头飞行速度(码/秒)·11-25 用户「肯定是有飞行速度的呀…可以全部改了」(原固定 0.1 秒扎中)
static func surf_chain_fly(from: Vector2, to: Vector2) -> float:
	return DetMath.dist(from, to) / SURF_CHAIN_SPD
const SURF_CHAIN_RETRACT := 0.1
const SURF_CHAIN_PX := 1.5 / 99.0      # 链环 / 链头每像素米数 = 人物图(本体 99 像素 = 1.5 米), 不出现粗细两种像素
const SURF_PIERCE_OUT := 0.6          # 尖端越过目标胸口多少米(从背后透出)
const SURF_WRIST_FWD := 24.0          # 手腕在身体前方多少码(出链帧: 护手端在腰带扣前 38 像素 ≈ 0.58 米)
const SURF_WRIST_UP := 0.74           # 手腕离脚底多高(米; 出链帧护手中线在脚底上 49 像素)
const SURF_CHEST_UP := 0.9            # 目标胸口离脚底多高(米)
## ★11-11 链子手端改按人物图像素(用户「射出这个锁链的时候…有从手上射出来吗？」): 手腕(三刺头射出后空着的护手口)帧内坐标。
##   throw.png 6 格同一张图; dive.png 8 格手腕随身体前倾往下 2 ~ 5 像素。上面 SURF_WRIST_* 只在拿不到人物图时兜底。
const SURF_WRIST_ART_THROW := Vector2(62, 123.6)
const SURF_WRIST_ART_DIVE := [Vector2(62, 125.6), Vector2(62, 128.2), Vector2(62, 129.1), Vector2(62, 129.1),
	Vector2(62, 129.1), Vector2(62, 129.1), Vector2(62, 129.1), Vector2(62, 129.1)]
## 踩人高度(用户 11-11「应该踩在他身上…在他体型的上方」): 目标当前这一格本体顶部(SpriteArt.top_m); 拿不到人物图 ⇒ 这个兜底
const SURF_RIDE_H_FALLBACK := 1.2

## 拉向目标要飞多久: 距离 ÷ 速度。
static func surf_pull_sec(from: Vector2, to: Vector2) -> float:
	return maxf(SURF_PULL_MIN, DetMath.dist(from, to) / SURF_PULL_SPD)


func _sk_minion_rocket(u: Dictionary, tgt) -> void:   # 远程小将·追踪火箭筒: 蓄力1.5s(枪口聚能)→枪口喷火发射→定向慢速追踪导弹(尾焰)→命中核爆(400码4A物理+4s50%治疗削减)
	if tgt == null or not tgt.get("alive", false): return
	var uu = u
	var tref: Dictionary = tgt
	uu["_slam"] = true                                  # 蓄力期定身(举火箭筒瞄准)
	## ★2026-08-21 补上动画调用: 这个技能此前**一次动画调用都没有**, 只有 VFX ——
	##   远程小将从头到尾没有任何动作图, 蓄力 1.5 秒里它是站着不动的。
	##   动画时长(6 帧 ÷ 4fps = 1.5 秒)与这里的蓄力节拍**焊死相等**,
	##   由 verify_elite_anim 的 RANGED_BEATS 守着 —— 不等的话动画先播完、角色站着发呆。
	battle._melee_anim(uu, "skill")
	var aim: Vector2 = (tref["pos"] as Vector2) - (uu["pos"] as Vector2)
	aim = DetMath.norm(aim) if DetMath.vlen(aim) > 1.0 else (Vector2.RIGHT if uu.get("face_right", true) else Vector2.LEFT)
	uu["face_right"] = aim.x >= 0.0
	battle._rocket_sys._rocket_charge_vfx(uu, aim)                         # 蓄力表现(用户2026-07-18): 枪口聚能球渐大转白热+火星汇入+脚下能量环脉冲
	battle._pending_shots.append({"delay": ROCKET_CHARGE_SEC, "fn": func() -> void:   # 蓄力1.5s→发射
		uu["_slam"] = false
		if not uu.get("alive", false): return
		var aim2: Vector2 = (tref["pos"] as Vector2) - (uu["pos"] as Vector2)
		aim2 = DetMath.norm(aim2) if DetMath.vlen(aim2) > 1.0 else aim
		uu["face_right"] = aim2.x >= 0.0
		var muzzle: Vector2 = (uu["pos"] as Vector2) + aim2 * 34.0
		battle._rocket_sys._rocket_muzzle_flash(uu, muzzle, aim2)          # 枪口特效动画(用户2026-07-18): 白热闪+锥形喷火+火星前喷+后坐
		battle._melee_anim(uu, "fire")                                    # 11-11 海螺炮手: 火箭射出那一刻后坐
		_minion_rocket_fly(uu, tref, muzzle)
	, "src": u})

func _minion_rocket_fly(u: Dictionary, tref: Dictionary, from: Vector2) -> void:   # 定向慢速追踪导弹(真导弹立绘·机头领飞+尾焰·−30%速)→命中/超时核爆
	var _ct = battle._shell_sys.ctx_capture()   # 龟壳复制期放的: await 之后的结算照样按 60%
	var mtex: Texture2D = load("res://assets/sprites/vfx/rocket-missile.png")   # 真导弹立绘(机头朝+X·用户2026-07-18"不是直的导弹"→换真弹身)
	var miss = Sprite3D.new()
	miss.texture = mtex if mtex != null else VfxTex._make_fire_glow_tex()
	miss.billboard = BaseMaterial3D.BILLBOARD_DISABLED   # ★不billboard→机头朝行进方向(用户2026-07-18"弹道没有方向")·由_orient_billboard_dir逐帧转
	miss.shaded = false; miss.transparent = true
	miss.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	miss.pixel_size = (74.0 * battle.WS) / float(maxi(1, (miss.texture as Texture2D).get_width()))   # 按弹长~74码(横向立绘按宽定)
	miss.modulate = Color(1.0, 1.0, 1.0, 1.0)
	var pos: Vector2 = from
	var mh: float = ROCKET_MUZZLE_H
	miss.position = battle._world_pos(pos, mh)
	battle._world.add_child(miss)
	var halo: MeshInstance3D = battle._glow_bb(pos, mh, 42.0, Color(1.0, 0.58, 0.26, 0.7))   # 弹头发光晕(加性·跟随脉动)
	var flew: float = 0.0
	var lastdir: Vector2 = (tref["pos"] as Vector2) - pos
	lastdir = DetMath.norm(lastdir) if DetMath.vlen(lastdir) > 1.0 else Vector2.RIGHT
	var trailc: float = 0.0
	var puls: float = 0.0
	while is_instance_valid(battle) and flew < 2400.0 and is_instance_valid(miss) and battle.is_inside_tree():
		await battle._dl_sys.lane_step()
		if not is_instance_valid(battle): return   ## ★await 期间战斗可能已结束(场景 queue_free), 回来必须重新确认
		if battle._over: break
		if battle._hitstop > 0.0 or (not battle._timestop._ts_active.is_empty() and not battle._arr_has_unit(battle._timestop._ts_active, u)): continue   # 时停: 只冻非active单位; 携带沙漏的自己要照常落地(否则_slam永不解锁=卡空中·用户2026-07-19)   # 顿帧/时停期悬停
		var dt: float = battle._frame_sim_dt
		var target_pos: Vector2 = (tref["pos"] as Vector2) if tref.get("alive", false) else pos
		var to: Vector2 = target_pos - pos
		var dir: Vector2 = DetMath.norm(to) if DetMath.vlen(to) > 1.0 else lastdir
		lastdir = dir
		var step: float = 266.0 * dt                    # 慢速追踪(−30%·用户2026-07-18: 380→266码/s)
		flew += step
		if DetMath.vlen(to) <= step + 26.0:
			pos = target_pos; break                     # 命中
		pos += dir * step
		miss.position = battle._world_pos(pos, mh)
		var travel_world: Vector3 = battle._world_pos(pos + dir, mh) - battle._world_pos(pos, mh)
		battle._orient_billboard_dir(miss, travel_world)       # 尖头领着飞(朝屏幕行进方向)
		puls += dt                                       # 引擎燃烧脉动(弹身微暖闪·保留金属本色+光晕呼吸)
		var glow: float = 0.5 + 0.5 * DetMath.dsin(puls * 32.0)
		miss.modulate = Color(1.0, 0.98, 0.95).lerp(Color(1.0, 0.9, 0.78), glow)
		if is_instance_valid(halo):
			halo.position = battle._world_pos(pos, mh)
			halo.scale = Vector3.ONE * (0.9 + 0.18 * DetMath.dsin(puls * 32.0))
		trailc += dt
		if trailc >= 0.022:                             # 尾焰(推进尾迹)
			trailc = 0.0
			battle._rocket_sys._rocket_exhaust_puff(pos - dir * 14.0, mh, dir)
	if is_instance_valid(miss): miss.queue_free()
	if is_instance_valid(halo): halo.queue_free()
	var boom: Vector2 = (tref["pos"] as Vector2) if tref.get("alive", false) else pos
	var _cp: Array = battle._shell_sys.ctx_enter_opt(_ct)
	_minion_rocket_nuke(u, boom)
	battle._shell_sys.ctx_exit_opt(_ct, _cp)

func _minion_rocket_nuke(u: Dictionary, center: Vector2) -> void:   # 核爆(用户2026-07-18"命中不够惊艳·再设计"): 全屏白闪+重震顿帧+白热核+膨胀火球+3冲击环+放射火焰+火花碎石+烟柱焦痕; 400码4A物理+4s50%治疗削减
	if not battle.is_inside_tree(): return
	# ① 撞击拍: 全屏白闪 + 重震 + 顿帧
	battle._screen_flash_light()
	battle._shake(0.4); battle._add_hitstop(0.09)
	# ② 白热核心闪(瞬爆特大→收·引爆过曝)
	var core = Sprite3D.new()
	core.texture = VfxTex._make_fire_glow_tex()
	core.billboard = BaseMaterial3D.BILLBOARD_ENABLED; core.shaded = false; core.transparent = true
	core.pixel_size = (128.0 * battle.WS) / 128.0
	core.modulate = Color(1.0, 1.0, 0.98, 0.0)
	core.position = battle._world_pos(center, 1.0); core.scale = Vector3.ONE * 0.5
	battle._world.add_child(core)
	var ct = battle._reg_tween(); ct.set_parallel(true)
	ct.tween_property(core, "scale", Vector3.ONE * 2.2, 0.07).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	ct.tween_property(core, "modulate:a", 1.0, 0.05)
	ct.chain().tween_property(core, "modulate:a", 0.0, 0.18)
	ct.chain().tween_callback(core.queue_free)
	# ③ 主火球膨胀至~400码(白热→橙→红→透)
	var ball = Sprite3D.new()
	ball.texture = VfxTex._make_fire_glow_tex()
	ball.billboard = BaseMaterial3D.BILLBOARD_ENABLED; ball.shaded = false; ball.transparent = true
	ball.pixel_size = (128.0 * battle.WS) / 128.0
	ball.modulate = Color(1.0, 0.9, 0.55, 0.0)
	ball.position = battle._world_pos(center, 0.9); ball.scale = Vector3.ONE * 0.4
	battle._world.add_child(ball)
	var bt = battle._reg_tween()
	bt.tween_property(ball, "modulate", Color(1.0, 0.95, 0.7, 0.95), 0.06)
	bt.parallel().tween_property(ball, "scale", Vector3.ONE * (400.0 / 128.0), 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	bt.tween_property(ball, "modulate", Color(1.0, 0.45, 0.18, 0.85), 0.16)   # 转橙红
	bt.tween_property(ball, "modulate:a", 0.0, 0.28)
	bt.tween_callback(ball.queue_free)
	# ④ 冲击波环×3(白快·橙中·焦痕慢)
	battle._rocket_sys._rocket_shock_ring(center, Color(1.0, 0.97, 0.9, 0.9), 430.0, 0.3)
	battle._rocket_sys._rocket_shock_ring(center, Color(1.0, 0.7, 0.32, 0.7), 400.0, 0.42)
	battle._pending_shots.append({"delay": 0.05, "src": u, "fn": func() -> void: battle._rocket_sys._rocket_shock_ring(center, Color(0.9, 0.55, 0.25, 0.45), 300.0, 0.5)})
	# ⑤ 放射火焰streak×12(向外快闪)
	for k in range(12):
		var ang: float = TAU * float(k) / 12.0 + 0.26
		var d2: Vector2 = Vector2(DetMath.dcos(ang), DetMath.dsin(ang))
		battle._bolt_line(center + d2 * 30.0, center + d2 * randf_range(150.0, 240.0), Color(1.0, 0.75, 0.4, 0.8))
	# ⑥ 火花四溅 + 碎石 + 烟柱 + 焦痕
	battle._vfx._impact_particles(center, 0.4)
	battle._vfx._impact_particles(center, 1.6)
	battle._slam_debris(center)
	battle._rocket_sys._rocket_smoke_plume(center)
	battle._rocket_sys._rocket_scorch(center)
	# ⑦ 结算伤害(数值/机制封板不动)
	battle._skill_ring(center, Color(1.0, 0.7, 0.3, 0.75), 400.0, str(u.get("side", "")))
	for o in battle._targeting._enemies_of(u):
		if not o.get("alive", false): continue
		if DetMath.dist((o["pos"] as Vector2), center) > 400.0: continue
		battle._vfx._hit_spark(o)
		battle._damage._apply_damage_from(u, o, battle._atk_dmg(u, ROCKET_ATK_COEF, o, false), Color("#ff4444"))   # 4A物理
		o["heal_reduce_until"] = maxf(float(o.get("heal_reduce_until", 0.0)), battle._t + ROCKET_HEALCUT_SEC)   # 4秒50%治疗削减
		o["heal_reduce_pct"] = maxf(float(o.get("heal_reduce_pct", 0.0)), ROCKET_HEALCUT_PCT)

## 夭折落地时长(秒)。文案不引用它, 但门禁要按它等 —— 具名常量便于两边同源。
const FALL_T := 0.22

## 【不可阻挡】施法期间的免控窗口(每个续期点往后延这么久)。
##
## ★★2026-08-21 从 0.3 改成 1.2 —— 验收场景当场抓到的洞:
##   续期点只有 0.00 / 0.68 / 1.28 / 踩滑每帧, 而 **0.00→0.68 之间隔了 0.68 秒**,
##   0.3 秒的窗口中途就到期了 ⇒ 起跳途中丢一发眩晕**照样能生效**(实测抓到)。
##   ⇒ 窗口必须**大于最大续期间隔**。1.2 覆盖 0.68 还留余量。
## ★为什么敢用长窗口: 每一条退出路径(正常收尾/中途夭折/阵亡)都**显式**调 `_unstoppable_clear`,
##   不靠"自然到期"兜底 —— 所以不会留悬空免控。
const UNSTOPPABLE_TICK := 1.2
## 【目标免控分支】原地结算的伤害: 目标最大生命 × 这个 + 1.5×ATK 物理(用户 2026-08-20 拍板)
const IMMUNE_BRANCH_MAXHP_PCT := 0.10
const IMMUNE_BRANCH_ATK_COEF := 1.5

## 【不可阻挡】开启/续期。按 LoL 奥拉夫 R 那一档: 清掉已有控制 + 免疫一切(含减速、含位移)。
##
## ★为什么要反复调而不是开一次: 减速有**两条并行通道**(slow_until 与 spd_move_mult/spd_aspd_mult),
##   免控窗口只挡得住"新的眩晕", 挡不住"已经挂上的减速" ⇒ 要在技能的几个节点各清一次。
##   (066 狂暴药水的注释写过: 施加点散在几十处, 别在每个施加点判免疫, 改成周期清。)
func _unstoppable_apply(u: Dictionary) -> void:
	if not u.get("_unstoppable", false):
		return
	u["cc_immune_until"] = battle._t + UNSTOPPABLE_TICK
	u["_knock_immune"] = true
	u["stun_until"] = 0.0
	u["taunt_until"] = 0.0
	u["slow_until"] = 0.0
	u["spd_dbf_until"] = 0.0
	u["spd_move_mult"] = maxf(1.0, float(u.get("spd_move_mult", 1.0)))
	u["spd_aspd_mult"] = maxf(1.0, float(u.get("spd_aspd_mult", 1.0)))


## 【不可阻挡】解除。★每一条退出路径都要调 —— 正常收尾 / 中途夭折 / 自己阵亡,
##   漏一条就会留一个"永久免控"的单位(memory: 写进去了没人读 / 悬空状态)。
func _unstoppable_clear(u: Dictionary) -> void:
	u["_unstoppable"] = false
	u["cc_immune_until"] = 0.0
	u.erase("_knock_immune")


## 人体浪板中途夭折(目标先死/自己先死)时把小将放回地面。
##
## ★为什么不直接 `height = 0`: 那是瞬移, 会看到小将从半空"闪"到地上。
##   给一段短下落(0.22s, 二次加速=重力感), 和正常落地读起来一致。
## ★为什么不复用击飞的物理: 那条路要设 airborne/vy, 会把单位交给击飞状态机,
##   而这里只是收尾, 不该产生"被击飞"的语义(免控/受击判定都会跟着变)。
func _minion_abort_fall(u: Dictionary) -> void:
	u["_slam"] = false
	_unstoppable_clear(u)   # 夭折也要解除不可阻挡, 否则留一个永久免控的单位
	var h0: float = float(u.get("height", 0.0))
	if h0 <= 0.01:
		u["height"] = 0.0
		return
	var tw = battle._reg_tween()
	tw.tween_method(func(q: float) -> void:
		if u.get("alive", false):
			u["height"] = h0 * (1.0 - q * q)          # 二次加速下落
	, 0.0, 1.0, FALL_T)
	## ★★归零【不能只挂在 tween 末尾】: 无头 CI 下 tween 推进不稳(CLAUDE.md §3.5,
	##   海盗钩索为此连红三次)。⇒ tween 只负责"看着顺滑", **真正的归零走 sim 驱动的
	##   `_pending_shots`**(每帧按游戏时钟处理, 无头照样跑)。两条都到位 = 演出好看且结果确定。
	battle._pending_shots.append({"delay": FALL_T, "src": u, "fn": func() -> void:
		if u.get("alive", false):
			u["height"] = 0.0
			battle._melee_anim(u, "land")
	})


func _sk_minion_bodysurf(u: Dictionary, tgt) -> void:   # 近战小将·人体浪板: 高跳回2A血→(太近后跳)→射铁链晕→拉己向目标→接触10%目标maxHP物理→踩滑(对被踩逐渐2A物理·沿途1.5A+击退)→跳下
	if tgt == null or not tgt.get("alive", false): return
	var uu = u
	var tref: Dictionary = tgt
	uu["_slam"] = true
	## ★★【不可阻挡】(用户 2026-08-20:「在释放技能时会给自己不可阻挡的状态，就是免疫控制，
	##   跳起来放完技能完成最后的跳出动作后解除不可阻挡」)。
	##   按 LoL 的**奥拉夫 R 那一档**(用户:「按LOL 的」+「免推开，推开不就是控制技能吗」):
	##   先清掉身上已有的控制 + 免疫一切控制(含减速、含位移), 免控 ≠ 无敌(照样能被打死)。
	##   ⚠ 减速有**两条并行通道**(slow_* 与 spd_*), 只挡一条 = 半个免疫
	##   (这条坑写在 eq_potion_batch.gd:165-172, 066 狂暴药水踩过)。
	uu["_unstoppable"] = true
	_unstoppable_apply(uu)
	battle._melee_anim(uu, "leap")                              # 0.00-0.64 蓄力+蹬地起跳
	battle._damage._heal(uu, float(uu.get("atk", 30.0)) * SURF_HEAL_COEF)          # 高跳: 回复2ATK生命
	battle._skill_ring(uu["pos"], Color(0.7, 0.85, 1.0, 0.5), 40.0)
	# ★蓄力→往后上方自然起跳(用户2026-07-18"正常蓄力往高处/后高处跳·别直上直下"): 位移往后+升到峰→悬停(不落)·等拉向目标才俯冲
	var jstart: Vector2 = uu["pos"]
	var back_dir: Vector2 = (jstart - (tref["pos"] as Vector2))
	back_dir = DetMath.norm(back_dir) if DetMath.vlen(back_dir) > 1.0 else Vector2.LEFT
	var apex: Vector2 = jstart + back_dir * 120.0        # 往后上方跳~120码(后撤+20%·用户2026-07-18)
	apex = ArenaShape.clamp_in(apex, battle.ARENA, 30, 20)
	var rope: Array = []                                 # 铁索链节(只管画面; 射链 / 拉人两步与俯冲共用, 不进单位字典)
	var jt = battle._reg_tween()
	jt.tween_interval(0.3)                               # 蓄力更久(蹬地聚力·用户2026-07-18"蓄力久点·用力一跳·符合现实")
	jt.tween_method(func(q: float) -> void:              # 用力爆发式起跳: 高度sin(离地瞬间最快→到顶减速=真实抛物上升)·水平匀速往后上→到顶悬停
		if uu.get("alive", false):
			uu["pos"] = DetMath.vlerp(jstart, apex, q)
			uu["height"] = 5.76 * DetMath.dsin(q * PI * 0.5)
	, 0.0, 1.0, 0.34)
	battle._pending_shots.append({"delay": 0.68, "fn": func() -> void:   # 到顶后→从小将射铁链向目标+晕住顿一下(蓄力变久后挪·2026-07-18)
		if not (uu.get("alive", false) and tref.get("alive", false)) or OtherworldSystem.separated(uu, tref):   # 136 千面把其中一个拽走 = 照目标没了收招(用户 11-30)
			## ★2026-08-21 用户报「小将跳起时敌人死亡会飞到天上」—— 根因就在这里:
			##   起跳 tween 把 height 抬到 5.76 后【故意悬停不落】(等 _minion_bodysurf_ride 拉下来),
			##   而这两个提前返回只解锁了 _slam, **height 一个字没碰** ⇒ 永远挂在天上。
			##   全局那个 height<=0 归零只在【击飞路径】(airborne)里跑, 本技能不走击飞 ⇒ 没人管它。
			_minion_abort_fall(uu)
			return
		_unstoppable_apply(uu)                                   # 续免控(减速要周期清)
		battle._melee_anim(uu, "throw")                          # 0.68 滞空甩索(与射链同帧)
		## ★★【目标免控分支】(用户 2026-08-20:「如果这个技能的目标免疫控制则在绳索拉到对方后
		##   直接造成10%最大生命值加1.5ATK物理伤害而不会把自己拉向对方」)。
		##   在这里判是因为「绳索拉到对方」就是这一刻(射链命中)。
		##   10% 是**目标的**最大生命(用户确认), 走物理结算。
		##   ⚠ 判定必须走 `_is_cc_immune` —— `_stun()` 被免疫时静默 return, 拿不到信息。
		## 11-11: 伤害 / 晕都在链头到达那一刻(11-25 起按 SURF_CHAIN_SPD 飞)结算, 不再是射出那一刻(画面上链头还在半空敌人就已经晕了)
		var cfly: float = surf_chain_fly(uu["pos"], tref["pos"])   # 链头按速度飞到才结算
		var chain := _fire_surf_chain(uu, tref, 0.6 + surf_pull_sec(uu["pos"], tref["pos"]) + 0.5, cfly)
		rope.append(chain)
		if battle._damage._is_cc_immune(tref):
			battle._pending_shots.append({"delay": cfly, "fn": func() -> void:
				chain.release()
				if uu.get("alive", false) and tref.get("alive", false) and not OtherworldSystem.separated(uu, tref):
					var _ib: float = float(tref.get("maxHp", 0.0)) * IMMUNE_BRANCH_MAXHP_PCT + float(uu.get("atk", 0.0)) * IMMUNE_BRANCH_ATK_COEF
					battle._damage._apply_damage_from(uu, tref,
						maxi(1, int(battle._resolve_dmg(uu, _ib, tref, false))), Color("#ff4444"))
					battle._vfx._hit_spark(tref)
				_minion_abort_fall(uu)                               # 不拉自己过去, 原地掉回地面
			, "src": uu})
			return
		battle._pending_shots.append({"delay": cfly, "fn": func() -> void:   # 链头扎进胸口那一刻
			if uu.get("alive", false) and tref.get("alive", false) and not OtherworldSystem.separated(uu, tref):
				battle._damage._stun(tref, SURF_STUN_SEC, "_sk_minion_bodysurf", true)   # 晕住覆盖整个空中顿+俯冲
				battle._vfx._hit_spark(tref)
		, "src": uu})
	, "src": u})
	battle._pending_shots.append({"delay": 1.28, "fn": func() -> void:   # 空中顿~0.6s(0.68射链→1.28拉)→拉己俯冲向目标→接触→踩滑(coroutine·用户2026-07-18)
		if not (uu.get("alive", false) and tref.get("alive", false)) or OtherworldSystem.separated(uu, tref):   # 136 千面把其中一个拽走 = 照目标没了收招(用户 11-30)
			## ★2026-08-21 用户报「小将跳起时敌人死亡会飞到天上」—— 根因就在这里:
			##   起跳 tween 把 height 抬到 5.76 后【故意悬停不落】(等 _minion_bodysurf_ride 拉下来),
			##   而这两个提前返回只解锁了 _slam, **height 一个字没碰** ⇒ 永远挂在天上。
			##   全局那个 height<=0 归零只在【击飞路径】(airborne)里跑, 本技能不走击飞 ⇒ 没人管它。
			_chain_release(rope)
			_minion_abort_fall(uu)
			return
		_unstoppable_apply(uu)
		## 途中目标才变免控 ⇒ 中断伤害并跳回地面(用户 2026-08-20 原话)
		if battle._damage._is_cc_immune(tref):
			_chain_release(rope)
			_minion_abort_fall(uu)
			return
		_minion_bodysurf_ride(uu, tref, rope)                    # 1.28 起被绳拉着俯冲(动作在里面按飞行时长播; 经过的绳段逐段收)
	, "src": u})

## 射穿刺链(画面): 手腕 → 目标胸口, 两端每帧从单位的 pos / height 推(sim 不读)
func _fire_surf_chain(uu: Dictionary, tref: Dictionary, life: float, fly: float) -> PierceChainVfx:
	var wrist := func() -> Vector3:
		var dv: Vector2 = (tref["pos"] as Vector2) - (uu["pos"] as Vector2)
		var dn: Vector2 = DetMath.norm(dv) if DetMath.vlen(dv) > 1.0 else Vector2.LEFT
		var fb: Vector3 = battle._world_pos((uu["pos"] as Vector2) + dn * SURF_WRIST_FWD, float(uu.get("height", 0.0)) + SURF_WRIST_UP)
		var act := str(uu.get("anim_action", ""))
		var s = uu.get("sprite", null)
		if act == "throw":
			return SpriteArt.point(battle, uu, SURF_WRIST_ART_THROW, fb)
		if act == "dive" and is_instance_valid(s) and s is Sprite3D:
			return SpriteArt.point(battle, uu, SURF_WRIST_ART_DIVE[clampi((s as Sprite3D).frame, 0, SURF_WRIST_ART_DIVE.size() - 1)], fb)
		return fb
	var chest := func() -> Vector3:
		return battle._world_pos(tref["pos"], float(tref.get("height", 0.0)) + SURF_CHEST_UP)
	return PierceChainVfx.fire(battle, "melee-chain", SURF_CHAIN_PX, true, wrist, chest, fly, SURF_PIERCE_OUT, life)


func _chain_release(rope: Array) -> void:
	for c in rope:
		if c is PierceChainVfx:
			(c as PierceChainVfx).release()
	rope.clear()


func _minion_bodysurf_ride(u: Dictionary, tref: Dictionary, rope: Array = []) -> void:   # 拉己向目标→接触10%maxHP→踩着目标滑行(coroutine)
	var _ct = battle._shell_sys.ctx_capture()   # 龟壳复制期放的: await 之后的结算照样按 60%
	var from: Vector2 = u["pos"]
	var h0: float = float(u.get("height", 0.0))           # 从空中悬停高度俯冲下来
	var ride_h: float = SpriteArt.top_m_idle(tref, SURF_RIDE_H_FALLBACK)   # ★按待机图量(sim 不读渲染推进的当前帧, 见 SpriteArt.top_m_idle)   # 落到目标背上(本体顶部), 不是和目标叠在一起
	var dive_sec: float = surf_pull_sec(from, tref["pos"])   # 按速度飞(用户 11-08), 原固定 0.3 秒
	battle._melee_anim(u, "dive", MELEE_DIVE_SLOTS / dive_sec)   # dive.png 8 格拉长到整段飞行, 播完才不会半空回站姿
	var d = 0.0
	while is_instance_valid(battle) and d < dive_sec and u.get("alive", false):        # 从空中俯冲扑到目标身上(边冲边下落)
		await battle._dl_sys.lane_step()
		if not is_instance_valid(battle): return   ## ★await 期间战斗可能已结束(场景 queue_free), 回来必须重新确认
		if battle._over: break
		if OtherworldSystem.separated(u, tref):   # 136 千面把其中一个拽进里世界: 收链落地, 不追到另一个世界、不悬空卡住(用户 11-30)
			_chain_release(rope)
			_minion_abort_fall(u)
			return
		if battle._hitstop > 0.0 or (not battle._timestop._ts_active.is_empty() and not battle._arr_has_unit(battle._timestop._ts_active, u)): continue   # 时停: 只冻非active单位; 携带沙漏的自己要照常落地(否则_slam永不解锁=卡空中·用户2026-07-19)
		d += battle._frame_sim_dt
		var kk: float = clampf(d / dive_sec, 0.0, 1.0)
		if u.get("alive", false):
			## 用户 11-11:「并不是直直的这样子落下来…应该有一个横的这个加速度…肯定是要向上面走一点点」: 水平先快后中速, 高度起步先往上带一点再弧线落到目标身上
			u["pos"] = DetMath.vlerp(from, (tref["pos"] as Vector2), PullCurve.frac(kk))
			u["height"] = PullCurve.dive_height(kk, h0, ride_h)
		if dive_sec - d <= SURF_CHAIN_RETRACT:                           # 撞上前拔出刺头收回手腕(画面; 链子随人往前飞自己变短)
			for c in rope:
				c.retract(SURF_CHAIN_RETRACT)
	_chain_release(rope)                                 # 到了 / 作废: 剩下的淡出
	if not (u.get("alive", false) and tref.get("alive", false)):
		u["_slam"] = false; return
	var _cp0: Array = battle._shell_sys.ctx_enter_opt(_ct)
	battle._damage.set_dtype("physical", tref, false, true)   # 声明物理(11-27 哨兵: 原来捡上一发的类型); 抗性在下一行同一行里算(verify_skill_dmg_takes_resist 按行扫)
	battle._damage._apply_damage_from(u, tref, battle._phys_after_armor(u, float(tref["maxHp"]) * SURF_CONTACT_MAXHP_PCT, tref), Color("#ff4444"))   # 接触: 10%目标最大生命(物理)
	battle._shell_sys.ctx_exit_opt(_ct, _cp0)
	battle._melee_anim(u, "surf")                                # 1.58-2.41 踩在目标身上滑行
	battle._vfx._hit_spark(tref); battle._shake(0.14)
	var sdir: Vector2 = ((tref["pos"] as Vector2) - from)
	sdir = DetMath.norm(sdir) if DetMath.vlen(sdir) > 1.0 else Vector2.RIGHT
	var slide_from: Vector2 = tref["pos"]
	var slide_to: Vector2 = slide_from + sdir * 200.0
	slide_to = ArenaShape.clamp_in(slide_to, battle.ARENA, 30, 20)
	var hit_others: Array = []                           # 已蹭到的敌(Array身份去重·不用dict-key防recursive_hash)
	var dot_t = 0.0
	var sd = 0.0
	var slide_dur = 0.833   # 滑行减速40%(0.5→0.833s·同距离更慢·用户2026-07-18)
	while is_instance_valid(battle) and sd < slide_dur and u.get("alive", false) and tref.get("alive", false):
		await battle._dl_sys.lane_step()
		if not is_instance_valid(battle): return   ## ★await 期间战斗可能已结束(场景 queue_free), 回来必须重新确认
		if battle._over: break
		if OtherworldSystem.separated(u, tref):   # 136 千面把其中一个拽进里世界: 收链落地, 不追到另一个世界、不悬空卡住(用户 11-30)
			_chain_release(rope)
			_minion_abort_fall(u)
			return
		if battle._hitstop > 0.0 or (not battle._timestop._ts_active.is_empty() and not battle._arr_has_unit(battle._timestop._ts_active, u)): continue   # 时停: 只冻非active单位; 携带沙漏的自己要照常落地(否则_slam永不解锁=卡空中·用户2026-07-19)
		## 每帧续免控(减速要周期清), 并检查目标是否中途变成免控
		_unstoppable_apply(u)
		if battle._damage._is_cc_immune(tref):
			## 用户 2026-08-20:「途中目标免疫则中断伤害并跳回地面」
			_minion_abort_fall(u)
			return
		var dt = battle._frame_sim_dt
		sd += dt
		var _sq: float = clampf(sd / slide_dur, 0.0, 1.0)
		_sq = 1.0 - (1.0 - _sq) * (1.0 - _sq)             # ease-out减速: 俯冲惯性大→摩擦逐渐减速停下(非匀速·用户2026-07-18)
		var mypos: Vector2 = DetMath.vlerp(slide_from, slide_to, _sq)
		u["pos"] = mypos
		u["height"] = ride_h                               # 踩在目标背上(用户 11-11「在他体型的上方」; 原 0.3 米 = 和目标叠在一起)
		if tref.get("alive", false): tref["pos"] = mypos   # 踩着目标一起滑(目标=冲浪板)
		dot_t += dt
		if dot_t >= 0.1 and tref.get("alive", false):      # 对被踩目标逐渐2A物理(分摊·敌死则循环退出=自动结束·参考"血见底自动结束")
			dot_t -= 0.1
			var _cp1: Array = battle._shell_sys.ctx_enter_opt(_ct)
			battle._damage._apply_damage_from(u, tref, battle._atk_dmg(u, SURF_RIDE_ATK_COEF * 0.1 / slide_dur, tref, false), Color("#ff4444"))
			battle._shell_sys.ctx_exit_opt(_ct, _cp1)
		for o in battle._targeting._enemies_of(u):                           # 沿途撞到的其他敌: 1.5A物理+撞飞(参考"撞飞其他敌")
			if is_same(o, tref) or not o.get("alive", false) or battle._arr_has_unit(hit_others, o): continue
			if DetMath.dist((o["pos"] as Vector2), mypos) <= 70.0:
				hit_others.append(o)
				var _cp2: Array = battle._shell_sys.ctx_enter_opt(_ct)
				battle._damage._apply_damage_from(u, o, battle._atk_dmg(u, SURF_PASS_ATK_COEF, o, false), Color("#ff4444"))
				battle._shell_sys.ctx_exit_opt(_ct, _cp2)
				## ★2026-08-21: 免控的第三方**不被撞飞** —— 用户已定「推开就是控制技能」,
				##   那免控就该免它。(伤害照吃, 免控 ≠ 免伤。)
				if not battle._damage._is_cc_immune(o):
					battle._damage._knockback(u, o, 150.0, 1.5, 1.1)      # 撞飞(vy×1.5腾空)
	battle._melee_anim(u, "land")                                # 2.41 侧跳→单膝落地
	# 完美收尾: 从目标身上跳到【目标周围】(不重叠·用户2026-07-18)→龟能随后正常回充
	var land_from: Vector2 = u["pos"]
	var perp: Vector2 = Vector2(-sdir.y, sdir.x)         # 滑向的垂直方向=往侧边跳
	if DetMath.vlen(perp) < 0.5: perp = Vector2.UP
	var base: Vector2 = (tref["pos"] as Vector2) if tref.get("alive", false) else land_from
	var land_to: Vector2 = base + perp * 72.0            # 跳到目标侧边72码(不与目标重叠)
	land_to = ArenaShape.clamp_in(land_to, battle.ARENA, 30, 20)
	var ho = battle._reg_tween()
	ho.tween_method(func(q: float) -> void:
		if u.get("alive", false):
			u["pos"] = DetMath.vlerp(land_from, land_to, q)       # 跳到目标周围
			u["height"] = ride_h * (1.0 - q) + 1.5 * 4.0 * q * (1.0 - q)   # 从目标背上跳下来的弧
	, 0.0, 1.0, 0.3)
	ho.tween_callback(func() -> void:
		if u.get("alive", false): u["height"] = 0.0)
	u["_slam"] = false
	## ★「完成最后的跳出动作后解除不可阻挡」——用户原话就在这一步
	_unstoppable_clear(u)

func _hiding_dome(u: Dictionary, col: Color, dur: float) -> void:   # 缩头·壳护罩: hex-bubble罩身呼吸dur秒→碎裂放大淡出(跟随单位·2026-07-17 Q4草案)
	var dm = Sprite3D.new()
	dm.texture = load("res://assets/sprites/vfx/fx-hex-bubble.png")
	dm.billboard = BaseMaterial3D.BILLBOARD_ENABLED; dm.shaded = false; dm.transparent = true
	dm.pixel_size = (128.0 * battle.WS) / float(maxi(1, dm.texture.get_height()))   # 110→128+alpha0.75→0.85(2026-07-17自查: 挤团时罩偏淡)
	dm.modulate = Color(col.r, col.g, col.b, 0.0)
	dm.position = battle._world_pos(u["pos"], 0.75)
	battle._world.add_child(dm)
	battle._follow_vfx.append({"spr": dm, "unit": u, "h": 0.75})
	var cycles: int = maxi(1, int(round((dur - 0.6) / 0.6)))
	var t = battle._reg_tween()
	t.tween_property(dm, "modulate:a", 0.85, 0.18)
	for i in range(cycles):                                     # 呼吸脉动(护罩活着的感觉)
		t.tween_property(dm, "scale", Vector3.ONE * 1.08, 0.3)
		t.tween_property(dm, "scale", Vector3.ONE, 0.3)
	t.tween_interval(maxf(0.05, dur - 0.18 - float(cycles) * 0.6 - 0.28))
	t.tween_property(dm, "scale", Vector3.ONE * 1.35, 0.28)     # 到期碎裂: 放大+淡出(不瞬删)
	t.parallel().tween_property(dm, "modulate:a", 0.0, 0.28)
	t.chain().tween_callback(dm.queue_free)

func _hiding_summon_vfx(pos: Vector2) -> void:                 # 喊龟·召唤法阵(2026-07-17 Q4草案): 细线环扩开+内环倒收+土金光柱+星粒上腾+落地尘
	var glow = VfxTex._make_fire_glow_tex()
	var stex = VfxTex._make_star_texture()
	var ring = Sprite3D.new()                                  # 外法阵环扩开
	ring.texture = VfxTex._make_thin_ring_tex()
	ring.billboard = BaseMaterial3D.BILLBOARD_DISABLED; ring.axis = Vector3.AXIS_Y
	ring.shaded = false; ring.transparent = true
	ring.modulate = Color(0.95, 0.8, 0.45, 0.9)
	ring.pixel_size = (20.0 * battle.WS) / 256.0
	ring.position = battle._world_pos(pos, 0.065)
	battle._world.add_child(ring)
	var rt = battle._reg_tween()
	rt.bind_node(ring)
	rt.tween_method(func(q: float) -> void:
		if is_instance_valid(ring): ring.pixel_size = (maxf(20.0, 300.0 * q) * battle.WS) / 256.0
	, 0.0, 1.0, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	rt.tween_interval(0.45)
	rt.tween_property(ring, "modulate:a", 0.0, 0.3)
	rt.tween_callback(ring.queue_free)
	var inner = battle._px_ground_sprite(VfxTex.pixel_ring_for(260.0), pos, 260.0, Color(0.85, 0.7, 0.4, 0.7), 0.06)   # 内环倒收(聚拢感)
	var it = battle._reg_tween()
	it.bind_node(inner)
	it.tween_method(func(q: float) -> void:
		if is_instance_valid(inner): inner.pixel_size = (maxf(50.0, 260.0 * (1.0 - q)) * battle.WS) / float(inner.texture.get_height())
	, 0.0, 1.0, 0.45)
	it.tween_property(inner, "modulate:a", 0.0, 0.2)
	it.tween_callback(inner.queue_free)
	for gi in range(3):                                         # 土金光柱(三段叠高·从地亮起)
		var gp = Sprite3D.new()
		gp.texture = glow
		gp.billboard = BaseMaterial3D.BILLBOARD_ENABLED; gp.shaded = false; gp.transparent = true
		gp.pixel_size = (float(90 - gi * 20) * battle.WS) / 128.0
		gp.modulate = Color(1.0, 0.85, 0.5, 0.0)
		gp.position = battle._world_pos(pos, 0.3 + 0.55 * float(gi))
		battle._world.add_child(gp)
		var gt = battle._reg_tween()
		gt.tween_property(gp, "modulate:a", 0.7, 0.15).set_delay(0.08 * float(gi))
		gt.tween_interval(0.3)
		gt.tween_property(gp, "modulate:a", 0.0, 0.3)
		gt.tween_callback(gp.queue_free)
	for si in range(6):                                         # 星粒上腾
		var sp = Sprite3D.new()
		sp.texture = stex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED; sp.shaded = false; sp.transparent = true
		sp.pixel_size = 0.006
		sp.modulate = Color(1.0, 0.9, 0.6, 0.95)
		var sa: float = TAU * float(si) / 6.0
		sp.position = battle._world_pos(pos + Vector2(DetMath.dcos(sa), DetMath.dsin(sa)) * randf_range(30.0, 70.0), 0.1)
		battle._world.add_child(sp)
		var spt = battle._reg_tween(); spt.set_parallel(true)
		spt.tween_property(sp, "position", battle._world_pos(pos + Vector2(DetMath.dcos(sa), DetMath.dsin(sa)) * randf_range(20.0, 50.0), randf_range(1.2, 1.8)), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		spt.tween_property(sp, "modulate:a", 0.0, 0.7)
		spt.chain().tween_callback(sp.queue_free)
	battle._burst_vfx("res://assets/sprites/vfx/dust-impact.png", pos, 130.0, 0.12)

func _hiding_legacy_vfx(from_pos: Vector2, owner: Dictionary) -> void:   # 遗志继承: 金光点从随从尸位飞回主人入体+金环闪(2026-07-17 Q4草案)
	var glow = VfxTex._make_fire_glow_tex()
	var oref: Dictionary = owner
	for i in range(5):
		var dot = Sprite3D.new()
		dot.texture = glow
		dot.billboard = BaseMaterial3D.BILLBOARD_ENABLED; dot.shaded = false; dot.transparent = true
		dot.pixel_size = 0.005
		dot.modulate = Color(1.0, 0.85, 0.45, 0.95)
		var start: Vector2 = from_pos + Vector2(randf_range(-30.0, 30.0), randf_range(-30.0, 30.0))
		dot.position = battle._world_pos(start, randf_range(0.3, 0.9))
		battle._world.add_child(dot)
		var dt = battle._reg_tween()
		dt.bind_node(dot)
		dt.tween_interval(0.06 * float(i))
		dt.tween_method(func(q: float) -> void:                 # 活追踪主人(主人在走也能飞进身体)
			if is_instance_valid(dot) and oref.get("alive", false):
				dot.position = battle._world_pos(start.lerp(oref["pos"], q), DetMath.flerp(0.6, 0.8, q))
		, 0.0, 1.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		dt.tween_property(dot, "modulate:a", 0.0, 0.12)
		dt.tween_callback(dot.queue_free)
	var ft = battle._reg_tween()                                      # 入体金环闪
	ft.tween_interval(0.55)
	ft.tween_callback(func() -> void:
		if oref.get("alive", false):
			battle._skill_ring(oref["pos"], Color(1.0, 0.85, 0.4, 0.7), 70.0))

func _sk_hiding_defend(u: Dictionary) -> void:                   # 缩头乌龟·防御(封板·100龟能): 缩壳20%maxHp盾(4秒)+护甲+20%(5秒)·到期剩余盾20%转生命; 2026-07-17用户: 持盾锁龟能+盾段壳青绿特殊色
	u["_hiding_floor"] = float(u.get("shield", 0.0))   # 施放前已有的盾(护盾是一个总池): 「剩余护盾」「持盾锁龟能」只看本技这一份(10-16: 原来看总盾)
	battle._damage._grant_shield(u, u["maxHp"] * DEFEND_SHIELD_PCT, DEFEND_SHIELD_SEC)
	u["_hidingShellVal"] = u["maxHp"] * DEFEND_SHIELD_PCT                     # 血条壳青绿特殊盾段(hp_bar照圣盾段收敛)
	u["hiding_shield_until"] = battle._t + DEFEND_SHIELD_SEC                          # 持盾锁龟能(石头rock_shield四连判据同款·盾破/到期恢复)
	battle._damage._buff(u, "def", DEFEND_DEF_UP, true, DEFEND_DEF_SEC)
	var uu: Dictionary = u
	var cap: float = u["maxHp"] * DEFEND_SHIELD_PCT
	## ★"_copy": null = 这一段不套龟壳复制的 60%(2026-11-09 探针 _probe_copy_support: 复制放时治疗 0.36 = 0.6 × 0.6):
	##   它转的是【剩余护盾】—— 那份盾施放时已经按 60% 给了(_grant_shield 吃 _copy_fx_mult), 再套一次就是两次六折。
	##   ShellSystem.ctx_exit 只给没有 "_copy" 键的延后条目打标, 显式写 null 就跳过。
	battle._pending_shots.append({"delay": DEFEND_SHIELD_SEC - 0.05, "fn": func(): battle._damage._heal(uu, clampf(float(uu.get("shield", 0.0)) - float(uu.get("_hiding_floor", 0.0)), 0.0, cap) * DEFEND_CONVERT), "src": u, "_copy": null})   # 到期前读【本技那份】剩余盾×20%转生命
	battle._pending_shots.append({"delay": DEFEND_SHIELD_SEC, "fn": func(): uu["_hidingShellVal"] = 0.0, "src": u})   # 到期清特殊段标记
	_hiding_dome(u, Color(0.55, 0.85, 0.6, 1.0), DEFEND_SHIELD_SEC)          # 壳青绿护罩4秒呼吸→碎裂(2026-07-17: 原零画面)
	battle._pending_shots.append({"delay": DEFEND_SHIELD_SEC, "fn": func(): _hiding_legacy_heal_vfx(uu), "src": u})   # 碎裂后: 绿光点流入(剩盾转血可视)

func _hiding_legacy_heal_vfx(u: Dictionary) -> void:            # 防御盾到期转血: 绿光点绕身流入
	if not u.get("alive", false): return
	var glow = VfxTex._make_fire_glow_tex()
	var oref: Dictionary = u
	for i in range(3):
		var dot = Sprite3D.new()
		dot.texture = glow
		dot.billboard = BaseMaterial3D.BILLBOARD_ENABLED; dot.shaded = false; dot.transparent = true
		dot.pixel_size = 0.005
		dot.modulate = Color(0.5, 0.95, 0.6, 0.9)
		var sa: float = TAU * float(i) / 3.0
		var start: Vector2 = (oref["pos"] as Vector2) + Vector2(DetMath.dcos(sa), DetMath.dsin(sa)) * 60.0
		dot.position = battle._world_pos(start, 0.4)
		battle._world.add_child(dot)
		var dt = battle._reg_tween()
		dt.bind_node(dot)
		dt.tween_method(func(q: float) -> void:
			if is_instance_valid(dot) and oref.get("alive", false):
				dot.position = battle._world_pos(start.lerp(oref["pos"], q), DetMath.flerp(0.4, 0.8, q))
		, 0.0, 1.0, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		dt.tween_property(dot, "modulate:a", 0.0, 0.1)
		dt.tween_callback(dot.queue_free)

func _hiding_minion_of(u: Dictionary):                          # 取该缩头龟的存活随从(A方案完整龟)
	var result = null
	for o in battle._units:
		if o.get("is_summon", false) and is_same(o.get("summon_owner", null), u) and o.get("minion_kind", null) != null and o.get("alive", false):
			result = o
			break
	return result

func _hiding_apply_buff(o: Dictionary, dur: float) -> void:     # 强化随从增益(dur秒·dur<=0=永久·供随从死亡继承给主人): 攻/甲/抗+10%·吸血+10%·暴击+20%
	var d: float = dur if dur > 0.0 else 9999.0
	battle._damage._buff(o, "atk", EMPOWER_STAT, true, d)
	battle._damage._buff(o, "def", EMPOWER_STAT, true, d)
	battle._damage._buff(o, "mr", EMPOWER_STAT, true, d)
	battle._damage._buff(o, "lifesteal", EMPOWER_STAT, false, d)
	o["crit"] = float(o.get("crit", 0.0)) + EMPOWER_CRIT
	if dur > 0.0:
		var oo: Dictionary = o
		battle._pending_shots.append({"delay": dur, "fn": func(): oo["crit"] = float(oo.get("crit", 0.0)) - EMPOWER_CRIT, "src": o})
		var gl = Sprite3D.new()                                 # 用户2026-07-17: 被强化对象冒红光持续到效果结束·渐入渐出不瞬变(跟随单位)
		gl.texture = VfxTex._make_fire_glow_tex()
		gl.billboard = BaseMaterial3D.BILLBOARD_ENABLED; gl.shaded = false; gl.transparent = true
		gl.pixel_size = (72.0 * battle.WS) / 128.0
		gl.modulate = Color(1.0, 0.32, 0.25, 0.0)
		gl.position = battle._world_pos(o["pos"], 0.55)
		battle._world.add_child(gl)
		battle._follow_vfx.append({"spr": gl, "unit": o, "h": 0.55})
		var glt = battle._reg_tween()
		glt.tween_property(gl, "modulate:a", 0.55, 0.4)          # 渐入0.4s
		for pi in range(maxi(1, int((dur - 0.8) / 0.8))):        # 中段呼吸(力量涌动)
			glt.tween_property(gl, "modulate:a", 0.38, 0.4)
			glt.tween_property(gl, "modulate:a", 0.55, 0.4)
		glt.tween_property(gl, "modulate:a", 0.0, 0.4)           # 渐出0.4s(到效果结束)
		glt.tween_callback(gl.queue_free)
	battle._skill_ring(o["pos"], Color(0.9, 0.7, 0.3, 0.5), 44.0)

func _sk_hiding_shrink(u: Dictionary) -> void:                  # 缩头(封板·100龟能): 立即给随从+50%技能龟能 + 自身缩头3秒(80%减伤·不能攻击/移动·★龟能条锁定=设stun_until→_tick_skill_cd遇stun直接return不充能·对用户#1"且锁龟能条")
	var m = _hiding_minion_of(u)
	if m != null:
		var cost: float = 95.0
		var acts: Array = m.get("active_skills", [])
		if not acts.is_empty(): cost = battle.SkillEnergy.cost_of(str(acts[0]))
		## ★★这里原来写的是 `m["energy"] += cost * 0.5` —— **随从的 `energy` 字段全引擎零读者**,
		##   随从跟真龟一样走技能冷却(`skill_cd`), 龟能的唯一入口是 `_eq_grant_energy`(龟能银行)。
		##   探针实测(2026-09-01): 随从 bamboo/bambooHeal 冷却剩 8.050 秒, 放完缩头**仍是 8.050** ——
		##   这个 100 龟能大招「立即给随从 +50% 技能龟能」那一半**完全是空的**。
		##   (与同日抓到的斧头 `ax["energy"]` 是同一个形状: 读/写了一个没人配对的字段)
		battle._equip_sys._eq_grant_energy(m, cost * SHRINK_MINION_ENERGY)   # 给随从+50%技能龟能(加速放技)
		battle._beam_vfx("res://assets/sprites/vfx/fx-trail.png", u["pos"], m["pos"], 20.0, Color(0.5, 0.85, 1.0, 0.6), 0.4)   # 能量束射向随从(2026-07-17)
		var mref: Dictionary = m
		var mb = battle._reg_tween()
		mb.tween_interval(0.35)
		mb.tween_callback(func() -> void:
			if mref.get("alive", false): battle._skill_ring(mref["pos"], Color(0.6, 0.9, 1.0, 0.6), 50.0))
	battle._damage.channel(u, SHRINK_SEC)   # 缩头3秒: 不能攻击/移动(定身)
	## ★2026-10-11 全项目通读第五条: 原来是 `= SHRINK_DR` / 3 秒后 `= 0.0` ⇒ 盖掉并永久清掉别的来源的减伤
	##   (011 / 香火石 / 060 水母伞 / 精英都是 += / -=)。改成同一口径(门禁 verify_shrink_dr_additive)。
	u["damage_reduction"] = float(u.get("damage_reduction", 0.0)) + SHRINK_DR   # 80%减伤
	var uu: Dictionary = u
	battle._pending_shots.append({"delay": 3.0, "fn": func(): uu["damage_reduction"] = maxf(0.0, float(uu.get("damage_reduction", 0.0)) - SHRINK_DR), "src": u})
	_hiding_dome(u, Color(0.78, 0.64, 0.4, 1.0), 3.0)          # 土棕硬壳护罩3秒(80%减伤可视·与技2壳绿区分)
	battle._burst_vfx("res://assets/sprites/vfx/dust-impact.png", u["pos"], 90.0, 0.1)   # 缩进壳的尘土

func _sk_hiding_buff(u: Dictionary) -> void:                    # 强化随从(封板·80龟能): 随从注入力量5秒(攻/甲/抗+10%·吸血+10%·暴击+20%)
	var m = _hiding_minion_of(u)
	if m == null: return
	_hiding_apply_buff(m, EMPOWER_SEC)
	## ★11-05 增益演出(BuffVfx: 放出一把主题色火星 + 持续期火星往上飘; 审核片里这个技能放出后身上看不出任何东西)
	BuffVfx.activate(battle, m, Color(1.0, 0.82, 0.35), EMPOWER_SEC, 56.0)
	battle._beam_vfx("res://assets/sprites/vfx/fx-trail.png", u["pos"], m["pos"], 24.0, Color(1.0, 0.85, 0.4, 0.65), 0.45)   # 金色注入光束(2026-07-17)
	var stex = VfxTex._make_star_texture()
	var mref: Dictionary = m
	for si in range(3):                                         # 3颗金星绕随从升腾
		var sp = Sprite3D.new()
		sp.texture = stex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED; sp.shaded = false; sp.transparent = true
		sp.pixel_size = 0.007
		sp.modulate = Color(1.0, 0.88, 0.45, 0.0)
		sp.position = battle._world_pos(m["pos"], 0.3)
		battle._world.add_child(sp)
		var a0: float = TAU * float(si) / 3.0
		var st = battle._reg_tween()
		st.bind_node(sp)
		st.tween_interval(0.3)
		st.tween_method(func(q: float) -> void:
			if not is_instance_valid(sp): return
			if mref.get("alive", false):
				var aa: float = a0 + q * TAU * 1.5
				sp.position = battle._world_pos((mref["pos"] as Vector2) + Vector2(DetMath.dcos(aa), DetMath.dsin(aa)) * 34.0, 0.3 + q * 1.3)
			sp.modulate.a = 0.95 * clampf(q / 0.15, 0.0, 1.0) * clampf((1.0 - q) / 0.25, 0.0, 1.0)
		, 0.0, 1.0, 0.9)
		st.tween_callback(sp.queue_free)

func _hiding_shell_harden(u: Dictionary) -> void:              # 缩壳(普攻rider): 每次普攻+1护甲+1魔抗(永久累积)+0.1A护盾
	u["base_def"] = float(u["base_def"]) + HARDEN_RESIST
	u["base_mr"] = float(u["base_mr"]) + 1.0
	battle._recalc_stats(u)
	battle._damage._grant_shield(u, u["atk"] * HARDEN_SHIELD)
	u["_harden_n"] = int(u.get("_harden_n", 0)) + 1             # 硬化反馈(2026-07-17·Q12轻量): 每击微光, 每5层一次甲片环
	var gp = Sprite3D.new()
	gp.texture = VfxTex._make_fire_glow_tex()
	gp.billboard = BaseMaterial3D.BILLBOARD_ENABLED; gp.shaded = false; gp.transparent = true
	gp.pixel_size = (26.0 * battle.WS) / 128.0
	gp.modulate = Color(0.9, 0.78, 0.5, 0.8)
	gp.position = battle._world_pos(u["pos"], 0.7)
	battle._world.add_child(gp)
	var gt = battle._reg_tween()
	gt.tween_property(gp, "modulate:a", 0.0, 0.2)
	gt.tween_callback(gp.queue_free)
	if int(u["_harden_n"]) % 5 == 0:
		battle._skill_ring(u["pos"], Color(0.85, 0.72, 0.45, 0.55), 56.0)

# 返回当前所有 A/B/C 稀有度的龟 id (缩头召唤池)。数据缺失时退回 battle.HIDING_POOL 兜底。
func _hiding_pool() -> Array:
	var out: Array = []
	for id in battle._data_by_id:
		var r = str((battle._data_by_id[id] as Dictionary).get("rarity", ""))
		if r == "A" or r == "B" or r == "C":
			out.append(str(id))
	return out if not out.is_empty() else battle.HIDING_POOL
