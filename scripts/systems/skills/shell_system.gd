class_name ShellSystem
extends RefCounted
const SkillForms = preload("res://scripts/gamedata/skill_forms.gd")
const CopyRules = preload("res://scripts/gamedata/copy_rules.gd")
## 「复制」「暗影俯冲」的演出(2026-11-08 重做成像素帧表, 只管画面)。
const ShellVfxScript = preload("res://scripts/scenes/battle/shell_vfx.gd")
## 龟壳龟技能系统
## 类内名不变;外部名加 battle.

## ★龟壳数值单一事实源(用户2026-07-28 第一轮削弱·整只 85.5% 全表第三)。文案在 data/pets.json。
const AWAKEN_PCT := 0.06            # 气场觉醒: 每次六属性 +% (0.12→0.06)
const AWAKEN_CRIT := 0.125          # 气场觉醒: 每次暴击率 + (0.25→0.125·两次觉醒后暴击 0.25→0.50 而非 0.75)
## 觉醒时刻(开战后第几秒)。★放在这里而不是主文件: 主文件有架构预算(只改字面量净增 0 行);
##   而且这两个数是【龟壳的规格】, 归属本文件才对。主场景 `_shell_awaken_tick` 直接引用。
const AWAKEN_AT_1 := 10.0
const AWAKEN_AT_2 := 20.0
## 气场储能三件套(原来散在三个文件里的字面量, 文案又各抄一遍):
const STORE_CAP_PCT := 0.50         # 储能上限 = 最大生命 × 此值 (battle_damage.gd 里那条 minf)
## ★★2026-08-29 补偿系数 ×1.5 的来历(用户「要修」——「这三处都是削弱」)。
##   本轮把这一段从"不吃护甲的定额伤害"改成了**真物理**(走 `_phys_after_armor`)。
##   ★补偿倍率不是拍脑袋, 是量出来的: `tests/probes/_probe_armor_dist.gd` 挂在产品自己的
##     伤害管线上, 记下**一场真实对局里每一次挨打时目标此刻的护甲**(387 次):
##       护甲 p10=10 · p25=10 · 中位=14 · p75=34 · p90=52 · 最大=85
##       (建表值只有 9~21 —— 局内被装备/岩层/铁壁/护盾 buff 抬上去了, 所以必须量运行时)
##     对**每一次**挨打各算一次倍率再平均 = **0.6685** ⇒ 打回原平均强度需 ×1.496。
##     ★是"逐次算倍率再平均", 不是"拿中位护甲算一次倍率" —— 倍率对护甲是凸函数,
##       代入中位数会低估平均倍率(中位 14 给出 0.741, 真平均是 0.669, 差 7 个百分点)。
##   ⇒ 结果: **平均强度不变**, 但从此【护甲能挡它、幽灵虚化能躲它】——
##     低护甲目标挨得更多、高护甲目标挨得更少, 这正是"物理伤害"该有的样子。
const RELEASE_DMG_PCT := 0.60       # 释放: 冲击波对每名敌人 = 储能 × 此值 (真物理·吃护甲)
## ↑ 0.40 → 0.60: 0.40 / 0.6685 = 0.598 ≈ 0.60。修前 0/200/500 护甲**全扣 500**(探针实测)。
const RELEASE_SHIELD_PCT := 0.80    # 释放: 气场护盾 = 储能 × 此值
const STEALTH_BREAK_MAGIC := 0.5    # 暗影·破隐首发: 额外 ×ATK 魔法 (1.0→0.5)
const DIVE_MAGIC := 2.0             # 暗影俯冲: 落地 ×ATK 魔法 (2.5→2.0)
## ★★★2026-08-22 文案根除分歧: 下面这些原来是**散在代码里的字面量**, 而 pets.json 的文案
##   各写了一遍 —— 两边都能改, 谁也不知道对方 ⇒ 正是"分歧"的来源。
##   抽成常量后文案用 {C:ShellSystem.XXX} 直接引用, 改一处两边同时变, 结构上不可能漂。
const STEALTH_IDLE_SEC := 6.0       # 潜影: 多少秒未受伤进入隐身
const STEALTH_POISON_MULT := 0.5    # 破隐首发: 中毒层数 = ×ATK
const STEALTH_HEALCUT_SEC := 3.0    # 破隐首发: 治疗削减持续秒
const STEALTH_HEALCUT_PCT := 0.5    # 破隐首发: 治疗削减比例
## 【暗影俯冲】主动的龟能消耗(理由同 TwoHeadSystem.FUSION_WAVE_ENERGY)。
const SHADOW_ENERGY := 130.0
const DIVE_RANGE := 600.0           # 暗影俯冲: 飞行距离(码)
## ★★2026-11-08 用户:「它并不是瞬移，而是它是慢慢飞到另外一个地方，然后在它飞行之间的那个…过道，
##   留下一条…燃烧火道，持续造成灼烧伤害」(参考库奇 W「女武神」)。
##   原来: 0.22 秒滑到落点(看着就是瞬移), 路径伤害在出手那一帧全部结算, 燃烧区只在落点一个 150 码圆。
##   现在: 匀速飞过去; 飞过谁就在那一刻打谁; 身后留一条火道, 火道上每一处从龟壳飞过起烧 BURN_LIFE 秒(先落先灭)。
##   速度对标库奇: 官方技能演示起飞到落地约 0.8 秒(docs/studies/20261108-龟壳暗影俯冲参考-库奇W逐帧.md 第 10~18 帧;
##   LoL Wiki 写冲刺速度 650 + 100% 移速)。
const DIVE_SPEED := 750.0           # 暗影俯冲: 匀速飞行(码/秒) ⇒ 飞满 600 码 = 0.8 秒
const DIVE_HOVER := 0.5             # 飞行时离地多高(米; 只管画面: 两头贴地、中段最高)
## 火道宽(码): 撞击与燃烧共用这一个宽度 —— 龟壳飞过的路线两侧各一半(原来路径撞击「带宽 75 码」= 两侧各 75)。
const TRAIL_WIDTH := 150.0
const BURN_TICK_SEC := 0.5          # 暗影火道: 每几秒结算一次
const BURN_TICKS := 10              # 暗影火道: 火道上每一处结算几次 ⇒ 每一处持续 = TICKS × TICK_SEC(从龟壳飞过那一刻算)
const BURN_ATK_MULT := 0.1          # 暗影火道: 每次灼烧层数 = ×ATK
## ★存**语义值**(减速 20%)而不是实现值(移速 ×0.8) —— 文案要写的是前者。
##   存 0.8 的话 {C:...%} 渲染出来是 80, 文案就得手写 20 ⇒ 又是一个没人验的字面量。
const BURN_SLOW_PCT := 0.2          # 暗影火道: 减速比例
const BURN_SLOW_MULT := 1.0 - BURN_SLOW_PCT   # 移速乘数(由上面推导, 不另存一份)
const BURN_CHILL_ASPD := 0.25       # 暗影火道冰寒(全游戏统一一套): 攻击速度降低(11-28 冰寒统一: 原来只减移速)
const BURN_CHILL_ASPD_MULT := 1.0 - BURN_CHILL_ASPD
## 火道每一处的持续时长 = 次数 × 每次间隔。**推导出来**, 不手写第二份。
const BURN_LIFE := BURN_TICKS * BURN_TICK_SEC

## ★★2026-08-25 文案根除: 龟壳普攻的两个数原来一个在主场景(半径), 一个在本文件(溅射比例)。
const BASIC_COEF := 1.0        # 主段 ×ATK(类型物理/真实逐发交替)
## 【复制】抄两个敌方技能轮流放, 各打折。
const COPY_EFFECT := 0.6       # 复制出来的技能只发挥这么多效果(伤害/护盾/治疗/DoT 共用)
const COPY_SECOND_DELAY := 0.6 # 第二个复制技能隔几秒放(错峰, 不同帧糊在一起)
## 「抄袭图标」的尺寸与高度(用户 2026-08-27 要的头顶图标演出)。
## ★放这里不放主文件 —— 主文件行数是冻结的(arch_budget 8958/8958 零余量),
##   而且 CLAUDE.md §5:「不在 _sim_step 调用链上的, 不进主文件」。
const COPY_ICON_H := 46.0          # 图标的世界高(码)。按图高归一, 因为这些图 186~923px 不等
## 浮在头顶多高(米, 图标中心)。★11-09 2.35 → 3.45: 11-08 加了像素底框(高 = 图标 × 32/22 ≈ 1.6 米)后框底落到 1.55 米,
##   实录里下半截压在龟壳血条 + 能量条(约 2.1 ~ 2.4 米)上; 3.45 ⇒ 框底约 2.65 米, 实录与血条上沿留一点缝(3.3 时还贴着)。
const COPY_ICON_HEIGHT := 3.45
const COPY_ICON_HOLD := 0.6        # 满亮保持多久(弹入 / 淡出另算; 11-08 方向稿「停 0.6 秒」)。两发时第一个缩短, 让它收了第二个才出
const COPY_ICON_POP := 0.16        # 图标弹入秒数(battle_vfx.copy_steal_icon 与 ShellVfx 头顶底框共用这一份)
const COPY_ICON_FADE := 0.22       # 图标淡出秒数(同上)
## 【吸收】偷目标最大生命并转给自己(双方 maxHp 与当前值同步变)。
const ABSORB_PCT := 0.10       # 偷取 = 目标最大生命 ×
const SPLASH_PCT := 0.5        # 溅射给周围其他敌人的比例(类型跟随主段)

var battle
var _fx = null           # ShellVfx: 复制 / 暗影俯冲的演出
var copy_src = null      # 复制期上下文里的龟壳(只在复制窗口里非空; 见 ctx_capture)

func _init(b) -> void:
	battle = b
	_fx = ShellVfxScript.new(b)

func _shell_guard_fx(u: Dictionary) -> void:   # 守护贝壳018: 双半壳张开→咬合(壳体金闪)→再张开消散 + 脚下治疗圈(用户2026-07-19"做个特效")
	if battle._shellhalf_tex == null: battle._shellhalf_tex = VfxTex._make_shellhalf_texture()
	var base: Vector3 = battle._world_pos(u["pos"], 0.80)   # 罩住龟身(0.50时只罩到腿)
	var open_d = 0.34      # 张开时上下半壳各自的偏移(米)
	var shut_d = 0.03      # 合拢=壳缘贴合
	for k in [1.0, -1.0]:   # +1=上半壳(穹顶朝上), -1=下半壳(翻转·穹顶朝下)
		var sh = Sprite3D.new()
		sh.texture = battle._shellhalf_tex
		sh.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST   # ★像素贴图: LINEAR 会把它糊成渐变(spec 阶段 4 第一条)
		sh.billboard = BaseMaterial3D.BILLBOARD_ENABLED   # 自身护罩=非方向性, billboard即可(不是弹道)
		sh.shaded = false; sh.transparent = true
		sh.no_depth_test = true; sh.render_priority = 6   # 防被地板/身体盖住
		sh.pixel_size = 0.0145                            # ≈1.1m 宽, 与龟体量相称
		sh.flip_v = (k < 0.0)
		sh.modulate = Color(1, 1, 1, 0)
		sh.position = base + Vector3(0, open_d * k, 0)
		battle._world.add_child(sh)
		var tp = battle._reg_tween().bind_node(sh)
		tp.tween_property(sh, "position", base + Vector3(0, shut_d * k, 0), 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)   # 咬合(带蓄势)
		tp.tween_interval(0.30)                                                                                                         # 含住=治疗生效
		tp.tween_property(sh, "position", base + Vector3(0, (open_d + 0.22) * k, 0), 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)   # 张开散去
		# modulate 全交给一条链(别开第二条 tween 抢同一属性)
		var tf = battle._reg_tween().bind_node(sh)
		tf.tween_property(sh, "modulate", Color(1, 1, 1, 1), 0.12)                    # 淡入
		tf.tween_interval(0.06)
		tf.tween_property(sh, "modulate", Color(1.9, 1.8, 1.35, 1.0), 0.05)           # 咬合瞬间: 壳体过曝金光(取代原环纹理金闪·细扁环只剩左右两段弧=橘色碎屑)
		tf.tween_property(sh, "modulate", Color(1, 1, 1, 1), 0.24)
		tf.tween_interval(0.20)
		tf.tween_property(sh, "modulate", Color(1, 1, 1, 0), 0.32)                    # 散去
		tf.tween_callback(sh.queue_free)
	battle._heal_circle_vfx(u["pos"], 46.0, 0.95)        # 脚下治疗圈

func _shell_basic(u: Dictionary, tgt: Dictionary) -> void:
	_shell_break_stealth(u)                                     # 自己普攻→破隐(设shell_stealth_broke)
	if u.get("shell_stealth_broke", false):                    # 破隐后第一发普攻: +0.5A魔法 + 0.5A毒层 + 3秒50%治疗削减(用户2026-07-28 1.0→0.5)
		u["shell_stealth_broke"] = false
		battle._damage._apply_damage_from(u, tgt, battle._damage._magic_after_mr(u, float(u["atk"]) * STEALTH_BREAK_MAGIC, tgt), Color("#9b3bff"))
		battle._damage._apply_dot_stacks(tgt, "poison", maxi(1, int(round(u["atk"] * STEALTH_POISON_MULT))), u)
		tgt["heal_reduce_until"] = battle._t + STEALTH_HEALCUT_SEC
		tgt["heal_reduce_pct"] = maxf(float(tgt.get("heal_reduce_pct", 0.0)), STEALTH_HEALCUT_PCT)
		battle._vfx._float_text(u["pos"] + Vector2(0, -58), "破隐", Color("#9b3bff"))
	var is_true: bool = bool(u.get("basic_alt", false))         # 物理 → 真实 → 物理…(10-16: 原来先翻转再取, 第一发就是真实伤害)
	u["basic_alt"] = not is_true
	# 主目标命中
	if is_true:
		battle._damage._apply_basic_hit_from(u, tgt, int(u["atk"] * BASIC_COEF), Color("#ffffff"), 0.0, true)   # 真实(穿减伤)
	else:
		battle._damage._apply_basic_hit_from(u, tgt, battle._resolve_dmg(u, u["atk"] * BASIC_COEF, tgt, false), Color("#ff4444"))
	# 近战打击感: 闪白 + 前冲 (同 _emit_basic 近战分支)
	battle._vfx._flash(tgt); battle._melee_lunge(u, tgt)
	# 范围溅射: 主目标120px内其他敌 50%(同类型)
	for e in battle._targeting._enemies_of(u):
		if is_same(e, tgt) or not e.get("alive", false):
			continue
		if DetMath.vlen((e["pos"] - tgt["pos"])) <= battle.SHELL_SPLASH_RADIUS:
			if is_true:
				battle._damage._apply_basic_hit_from(u, e, int(u["atk"] * SPLASH_PCT), Color("#ffffff"), 0.0, true)
			else:
				battle._damage._apply_basic_hit_from(u, e, battle._resolve_dmg(u, u["atk"] * SPLASH_PCT, e, false), Color("#ff4444"))

# 闪电龟·改造普攻(用户2026-06-28逐字"得改造，是一次攻击一道，并有连锁闪电和叠被动"):
#   一道闪电(魔法 0.6×ATK)命中主目标 → 依次接力连锁2跳(每跳260码内最近敌, 伤害×0.6递减 → 0.36A/0.216A)。
#   ★注意: 回合制「闪电打击」的 atkScale=1.15 是【5段总和】, 不是实时单道系数。旧注释写 1.15×ATK 与实装(0.6)不符, 2026-07-10 已订正。
#   0.6 / ×0.6 / 260码 均为实装默认值(用户未指定) → 见权威文档 附录A 调参表。
#   叠层在 _basic_attack 里走 _on_basic_hit(每攻击+1电击层, 满8引爆雷暴). 原始设计=魔法+跳敌+8层雷暴.
func _sk_shell_absorb(u: Dictionary, tgt) -> void:              # 龟壳·吸收(封板): 偷目标10%最大生命→转移(目标maxHp&当前同步减·龟壳maxHp&当前同步增)
	if tgt == null: tgt = battle._targeting._nearest_enemy(u)
	if tgt == null: return
	var steal: float = tgt["maxHp"] * ABSORB_PCT
	var _hp_before: float = float(tgt["hp"])
	tgt["maxHp"] = maxf(1.0, float(tgt["maxHp"]) - steal)
	tgt["hp"] = minf(float(tgt["hp"]), float(tgt["maxHp"]))     # 目标maxHp+当前同步减
	# ★2026-07-22 用户「像这种偷取最大生命值的…都要统计」: 吸收让目标真的掉了血, 却既不跳伤害字
	#   也不进统计。这里补上 —— 记的是【实际掉的那部分】而不是 steal 全额:
	#   目标满血时二者相等; 目标残血时当前血低于新上限、一滴不掉, 记全额就是凭空多算。
	#   零平衡改动: 血是上面夹出来的, 这里只补记账与飘字。
	# ★用户2026-07-22「龟壳按理说和糖果吸取是同一逻辑的」+「吸取不可以被闪避或暴击」:
	#   把【夹出来的那部分掉血】改走正规真伤路径 → 进统计/跳飘字/走护盾与免死等全套钩子。
	#   ★注意不是"在夹之外再打一次" —— 那会让满血目标掉 2×steal, 是实打实的加强。
	#     做法: 先把 hp 还原, 再由伤害管线扣掉同样的量。数值完全不变, 只是记账口径对了。
	var _hp_lost: int = int(round(_hp_before - float(tgt["hp"])))
	if _hp_lost > 0:
		tgt["hp"] = _hp_before
		battle._damage._apply_damage_from(u, tgt, _hp_lost, Color("#ffffff"), 0.0, true, false, true, true)   # 真伤·必中·不暴击
	u["maxHp"] = float(u["maxHp"]) + steal
	u["hp"] = float(u["hp"]) + steal                            # 龟壳maxHp+当前同步增
	battle._vfx._float_text(u["pos"] + Vector2(0, -52), "+%d" % int(steal), Color("#7fe3a0"))
	var tp: Vector2 = tgt["pos"]                                # 2026-07-17: 4颗红色生命珠鱼贯从目标流向龟壳(删"吸收"技能名飘字=UI规矩)
	## ★11-05 审核片: 只有 4 颗小红点和一个 +N, 看不出「从目标身上夺走了生命」⇒ 目标 → 龟壳一道暗红吸取光束,
	##   目标身上一撮暗红火星(被夺走) + 龟壳身上一撮绿色火星(拿到了)
	battle._beam_vfx("res://assets/sprites/vfx/fx-trail.png", tp, u["pos"], 34.0, Color(0.85, 0.12, 0.22, 0.85), 0.35)
	BuffVfx.burst(battle, tp, Color(0.85, 0.15, 0.25), 6)
	BuffVfx.activate(battle, u, Color(0.5, 1.0, 0.6), 0.0, 0.0)
	var uref: Dictionary = u
	for i in range(4):
		battle._pending_shots.append({"delay": 0.08 * float(i), "fn": func(): battle._headless_sys._headless_drain_dot(tp, uref), "src": u})

## 潜影: 进入隐身(不可被选); 只有龟壳自己放技能 / 普攻破隐(范围伤害不破)。
## ★画面(11-08 晚重做, 见 ShellVfx「潜影」节): 原来这里把立绘 modulate.a 补到 0.4, 可渲染步每帧按 _body_tint 重写 modulate,
##   第一帧就盖回不透明 —— 潜影期间画面上什么都没有。现在立绘颜色由 battle_render 按 shell_stealth 每帧写,
##   这里只放进入那一下; 脚下暗影池 / 身上暗火由渲染步挂、跟随通道收。
func _shell_enter_stealth(u: Dictionary) -> void:
	if u.get("shell_stealth", false): return
	u["shell_stealth"] = true
	u["untargetable_until"] = battle._t + 999.0
	_fx.stealth_enter(u)

func _shell_break_stealth(u: Dictionary) -> void:              # 破隐(自己放技能/普攻触发): 清隐身 + 标记破隐首发普攻bonus; 画面 = 亮紫一闪 + 暗烟外散
	if not u.get("shell_stealth", false): return
	u["shell_stealth"] = false
	u["untargetable_until"] = 0.0
	u["shell_stealth_broke"] = true                            # 破隐后第一发普攻附加(在_shell_basic消费)
	_fx.stealth_break(u)

## 龟壳·暗影俯冲(130 龟能·库奇 W 式, 用户 2026-11-08 重做): 朝目标匀速飞 DIVE_RANGE 码(DIVE_SPEED ⇒ 0.8 秒)
##   → 飞过谁就在那一刻打谁 DIVE_MAGIC×ATK 魔法 + 击退(用户 2026-07-28 2.5→2.0)
##   → 身后留一条宽 TRAIL_WIDTH 的暗影火道: 火道上每一处从龟壳飞过起烧 BURN_LIFE 秒(先落先灭),
##     每 BURN_TICK_SEC 秒对火道里的敌人 BURN_ATK_MULT×ATK 层灼烧 + 减速 BURN_SLOW_PCT → 落地进入隐身。
## ★全部结算都跟 sim 钟走: 飞行与撞击在 _reg_tween 的逐步回调里(每一步扫上一步 → 这一步扫过的那一段),
##   燃烧是 _pending_shots 定时段(按自己排定的时刻 T 算火道哪一段还在烧, 不读 _t)。
##   龟壳中途死了: 位置停住、火道只铺到它死的地方(st.reach 不再涨), 已经铺下的照烧完。
func _sk_shell_shadow_dive(u: Dictionary, tgt) -> void:
	if tgt == null: tgt = battle._targeting._nearest_enemy(u)
	if tgt == null: return
	var start: Vector2 = u["pos"]
	var dir: Vector2 = tgt["pos"] - start
	if DetMath.vlen(dir) < 1.0: dir = Vector2.RIGHT
	dir = DetMath.norm(dir)
	var dest: Vector2 = ArenaShape.clamp_in(start + dir * DIVE_RANGE, battle.ARENA)
	var L: float = DetMath.dist(start, dest)
	if L >= 1.0: dir = DetMath.norm(dest - start)               # 落点被场地边界夹过 ⇒ 按真实路线走
	var fly: float = maxf(0.05, L / DIVE_SPEED)
	var half_w: float = TRAIL_WIDTH * 0.5
	var n_patch: int = ShellVfxScript.patch_count(L)
	## 这一次俯冲的共享状态(只放数和单位引用, 不放节点): reach = 龟壳已经飞过的路程(码); hit = 已经撞过的敌人
	var st := {"reach": 0.0, "prev": start, "hit": [], "patch": 0}
	_fx.launch(start, dir)                                      # 起飞喷焰(像素帧表, 只管画面)
	battle._burst_vfx("res://assets/sprites/vfx/dust-impact.png", start, 90.0, 0.1)
	var uu: Dictionary = u
	u["_slam"] = true                                           # 飞行期间锁住 AI / 普攻 / 移动(位置由下面的补间逐步写)
	var dv = battle._reg_tween()
	dv.tween_method(func(q: float) -> void:
		if not uu.get("alive", false): return
		var p: Vector2 = DetMath.vlerp(start, dest, q)
		uu["pos"] = p
		if not uu.get("airborne", false): uu["height"] = DIVE_HOVER * DetMath.dsin(PI * q)
		st["reach"] = L * q
		var a: Vector2 = st["prev"]
		st["prev"] = p
		## 撞击: 这一步扫过的那一段(上一步 → 这一步)两侧 half_w 内、在起点前方、还没撞过的敌人
		for o in battle._targeting._enemies_of(uu):
			if not o.get("alive", false) or battle._arr_has_unit(st["hit"], o): continue
			if DetMath.dot((o["pos"] as Vector2) - start, dir) < 0.0: continue
			if DetMath.dist(o["pos"], DetMath.seg_closest(o["pos"], a, p)) > half_w: continue
			(st["hit"] as Array).append(o)
			battle._audio_sys.skill_ctx = "shellShadow"; battle._audio_sys.skill_ctx_src = uu   # 技能章(只管声音): 这一下 = 这个技能的命中
			battle._damage._apply_damage_from(uu, o, battle._atk_dmg(uu, DIVE_MAGIC, o, true), Color("#9b3bff"))
			battle._damage._knockback(uu, o, 60.0, 1.0, 1.4)
			battle._audio_sys.skill_ctx = ""; battle._audio_sys.skill_ctx_src = null
			_fx.hit(o)
		## 火团(只管画面): 路线切 n_patch 等分, 起点到落点共 n_patch + 1 块, 龟壳飞过那一点才落, 与那一处的燃烧同寿
		while int(st["patch"]) <= n_patch and L * float(st["patch"]) / float(n_patch) <= float(st["reach"]) + 0.01:
			var k: int = int(st["patch"])
			_fx.trail_patch(DetMath.vlerp(start, dest, float(k) / float(n_patch)), k, BURN_LIFE, TRAIL_WIDTH)
			st["patch"] = k + 1
	, 0.0, 1.0, fly)
	dv.tween_callback(func() -> void:
		uu["_slam"] = false
		if not uu.get("airborne", false): uu["height"] = 0.0
		if not uu.get("alive", false): return
		## 落地不另放大爆炸(库奇 W 落地那块和沿途一样大), 只留冲击环; 落点那块火团由上面最后一步铺
		battle._burst_vfx("res://assets/sprites/vfx/fx-shock-ring.png", dest, 200.0, 0.1)
		battle._shake(0.1)
		_shell_enter_stealth(uu))                               # 落地才羽化入隐
	## 暗影火道(宽 / 时长 / 节拍全在常量里, 文案 {C:} 引用同一份)。第 i 跳排在出手后 T = i × 间隔:
	##   这时还在烧的 = 龟壳在 (T − BURN_LIFE, T] 之间飞过的那一段, 再截到龟壳真飞到的地方(st.reach)。
	##   敌人投影到路线上的位置 s 落在这一段里、且离路线不超过 half_w ⇒ 在火里。每一处恰好烧 BURN_TICKS 跳。
	var n_ticks: int = int(ceil((fly + BURN_LIFE) / BURN_TICK_SEC))
	for i in range(n_ticks):
		var T: float = float(i) * BURN_TICK_SEC
		var fn = func():
			var s_hi: float = minf(float(st["reach"]), DIVE_SPEED * T)
			var s_lo: float = DIVE_SPEED * (T - BURN_LIFE)
			for o in battle._targeting._enemies_of(u):
				if not o.get("alive", false): continue
				var s: float = clampf(DetMath.dot((o["pos"] as Vector2) - start, dir), 0.0, L)
				if s > s_hi or s <= s_lo: continue
				if DetMath.dist(o["pos"], start + dir * s) > half_w: continue
				battle._damage._apply_dot_stacks(o, "burn", maxi(1, int(round(u["atk"] * BURN_ATK_MULT))), u)
				battle._damage.apply_chill(o, BURN_SLOW_MULT, BURN_CHILL_ASPD_MULT, BURN_TICK_SEC)
		battle._pending_shots.append({"delay": T, "fn": fn, "src": u})


# ── 选3 多技能: 数据驱动伤害技 + 通用盾/治 (系数取自 pets.json detail 公式) ──
# opts: {phys,magic,true: ×casterATK 的 物理/魔法/真实系数; hp,mr: ×caster maxHp/MR 附加;
#        hits: 视觉段数(伤害总量不变); aoe: 全体敌; rider: 附带(burn/stun/slow/curse/atkdn/mrdn); name,color}
# 忍者·炸弹 (1:1 回合制 _ninja_bomb_throw / PoC ninja.js:523-619 编排 + 用户2026-07-11指定改动):
#   ninja-bomb.png 12帧【全程1.2s播一次】(球→引信→爆闪→火球→蘑菇云·repeat:0不循环); 炸弹【3段弹跳抛物线】0.4s 弹向【当前目标】→
#   引信到 0.8s 引爆(震屏+伤害·此刻帧正好走到爆炸帧8)→蘑菇云再0.4s播完销毁(1.2s)。
#   ★爆炸 = 落点 NINJA_BOMB_RADIUS(400码) 半径内敌人 1.1×ATK 物理 + -25%护甲(5秒·BUFF_SEC)。
#     半径=用户指定(回合制原"对全体敌方"无半径·用户2026-07-11「400码半径」)。放技射程2000码(远程扔·见 _SKILL_CAST_RANGE)。
## 复制出来的技能里【延后结算】的那几段(蓄力 / 错峰 / 落点…)原来出了 _do_skill 就按 100% 结算 ——
## 60% 只管住了立即那一段(10-16 第二批核查)。⇒ 施放期间新入队的延后条目打上 _copy, 到点结算时再套 60%。
## ★2026-11-09 扩成「复制期上下文」, 跟着所有延后结算走(探针 tests/probes/_probe_copy_ratio.gd:
##   81 个可抄技能里有伤害的 57 个, 36 个复制后照样 100% —— 冰封冰锥是弹道、墨水炸弹在 sim 补间回调里落地、
##   不少延后子弹不带 src(原来这条只认带 src 的), 结算那一刻龟壳的 dmg_out_mult 早已复位)。
##   做法同装备统计 tally: 建的那一刻 ctx_capture(弹道 / sim 补间 / 延后子弹), 结算那一刻 ctx_enter / ctx_exit。
##   tag = [倍率, 龟壳单位] —— 单位只存引用、从不当键(CLAUDE.md §4.2)。可嵌套: exit 还原成 enter 之前的值。
func ctx_capture():
	if battle._copy_fx_mult == 1.0 or not (copy_src is Dictionary):
		return null
	return [battle._copy_fx_mult, copy_src]


func ctx_enter(tag: Array) -> Array:
	var src: Dictionary = tag[1]
	var prev: Array = [battle._copy_fx_mult, copy_src, float(src.get("dmg_out_mult", 1.0)), battle._pending_shots.size()]
	battle._copy_fx_mult = float(tag[0])
	copy_src = src
	src["dmg_out_mult"] = float(tag[0])
	return prev


func ctx_exit(tag: Array, prev: Array) -> void:
	## 这段结算期间新排进去的延后子弹也带上(延后段里再排延后段: 蓄力 → 落点 → 余波)
	for i in range(int(prev[3]), battle._pending_shots.size()):
		if not battle._pending_shots[i].has("_copy"):
			battle._pending_shots[i]["_copy"] = tag
	battle._copy_fx_mult = float(prev[0])
	copy_src = prev[1]
	(tag[1] as Dictionary)["dmg_out_mult"] = float(prev[2])


## sim 补间(主文件 _reg_tween 建 / _step_sim_tweens 推)跟着复制上下文走: 建在复制窗口里 ⇒ 记下, 推的时候还原。
##   收在这里而不在主文件: 主文件是上帝文件, arch_budget 冻结行数(11-09 第一版在主文件里写了 11 行 ⇒ 超预算)。
func tag_tween(t: Tween) -> void:
	if battle._copy_fx_mult != 1.0:
		var ct = ctx_capture()
		if ct != null:
			t.set_meta("_copy", ct)


func step_tween(t: Tween, dt: float) -> void:
	if t.has_meta("_copy"):
		var ct: Array = t.get_meta("_copy")
		var cp: Array = ctx_enter(ct)
		t.custom_step(dt)
		ctx_exit(ct, cp)
	else:
		t.custom_step(dt)


## 技能自己的状态 / 区域 / 协程用: tag 可以是 null(不在复制期建的 ⇒ 什么都不做)。
func ctx_enter_opt(tag) -> Array:
	return ctx_enter(tag) if tag is Array else []


func ctx_exit_opt(tag, prev: Array) -> void:
	if tag is Array and not prev.is_empty():
		ctx_exit(tag, prev)


func _sk_shell_copy(u: Dictionary, tgt) -> void:
	print("[CP] CAST copy")               # 龟壳·复制(封板·130龟能): 复制2敌方可用技(_COPYABLE白名单)·轮流依次释放(不同帧糊); 60%效果=伤害(dmg_out_mult)+护盾/治疗/DoT(battle._copy_fx_mult)
	var pool: Array = []
	## ★同时记下【这个技能是从谁身上偷的】—— 多形态技能(海盗船/精英铁锤)要按
	##   **被偷者当时的形态**释放, 而不是按龟壳自己的状态(用户 2026-08-28:
	##   「龟壳在偷技能就可以看海盗龟当前携带的是第一技能还是第二技能从而释放哪个」)。
	##   ★存的是【形态下标】不是单位引用 —— 单位字典互相引用成环, 存进别的字典会递归哈希卡死
	##     (CLAUDE.md §3.2); 而且被偷者可能在 0.6 秒错峰之前就死了。
	var forms: Dictionary = {}
	## ★★2026-11-19 用户「龟壳偷进来不是偷两个吗？为什么我只看到一个？然后偷的图标也只有一个…不是偷两次吗？」:
	##   原来只从**活着的**敌人身上取(_enemies_of), 而每只龟只带 1 个主动 ⇒ 对面只剩 1 只就只偷到 1 个、放 1 次、出 1 个图标
	##   (探针 tests/probes/_probe_shell_copy_count.gd: 3 / 2 只活 ⇒ 2 发, 1 只活 ⇒ 1 发; 复制 130 龟能, 常在后半段才放)。
	##   ⇒ 改成这一路上过场的**全部**敌方单位(活着或已阵亡, 训龟大师照旧不算 —— _is_hostile 不看死活、不认大师),
	##     仍不够 2 个就同一个放两次(见洗牌之后)。门禁 verify_shell_copy_two。
	for o in battle._units:
		if not battle._is_hostile(u, o):
			continue
		for st in o.get("active_skills", []):
			var s = str(st)
			## ★2026-08-29 白名单 → 黑名单(用户:「那个规则是有问题的啊」)。
			##   `can_copy` 同时管两件事: 不在黑名单 + **真的能被 `_do_skill` 执行**。
			##   后半必须有 —— 抄一个分派不到的 type = 130 龟能白花、屏幕上什么都不发生,
			##   而且不报错(原白名单里就躺过 13 个普攻位技能, 全是这个下场)。
			if CopyRules.can_copy(s, battle._IMPL_SKILLS) and not pool.has(s):
				pool.append(s)
				if SkillForms.is_multi(s):
					forms[s] = SkillForms.current_index(o, s)
	## ★★2026-10-02: 这里原来是 `pool.shuffle()` —— `Array.shuffle()` 走的是
	##   **引擎全局 RNG**, 而这一步决定龟壳从 76 个可抄技能里抄哪两个 = **直接改结果**。
	##   三道防线全看不见它: `tools/rng_discipline.py` 的正则**不认 `.shuffle(`**、
	##   tween 台账与它无关、而 `shell` **在任何确定性门禁里都不在场**。
	##   与 2026-08-06 已修的召唤物落点同形状(那次实测 3v3 敌血差 262 点)。
	## ⇒ 改成自己用 `_battle_rng` 洗(Fisher-Yates), 与其它改结果的随机同一条流。
	for _i in range(pool.size() - 1, 0, -1):
		var _j: int = battle._battle_rng.randi_range(0, _i)
		var _tmp = pool[_i]
		pool[_i] = pool[_j]
		pool[_j] = _tmp
	if pool.size() == 1:
		pool.append(pool[0])   # ★11-19: 能抄的只有一个 ⇒ 同一个放两次(形态下标按技能名存在 forms 里, 两发同一份)
	if pool.size() >= 1:
		## ★2026-11-08 塞拉斯 R 式偷招演出(甩链 → 分节锁链 → 抓住 + 已被偷小圈 → 抽紫流 → 持有态电弧), 与第一发同时开始、不推迟它。
		##   原来是两团紫白柔光残影 + 一圈紫白环。只管画面(ShellVfx), 原主只读。
		var two: bool = pool.size() >= 2
		_fx.copy_begin(u, pool.slice(0, 2), (COPY_SECOND_DELAY + 0.3) if two else 0.8)
		## 60%效果(封板): 即时伤害(龟壳 dmg_out_mult, 两条伤害路都乘)+ 护盾/治疗/DoT(battle._copy_fx_mult); 延后段见 ctx_capture
		var tag0: Array = [COPY_EFFECT, u]
		var prev0: Array = ctx_enter(tag0)
		var s0: String = str(pool[0])
		## ★同一个坑的第一发: `_sk_shell_copy(u, tgt)` 的 tgt 无类型标注, 上游可能给 null。
		var t0 = tgt if (tgt is Dictionary and (tgt as Dictionary).get("alive", false)) else battle._targeting._nearest_enemy(u)
		if t0 == null:
			ctx_exit(tag0, prev0)
			return
		if forms.has(s0):
			SkillForms.pin_form(u, s0, int(forms[s0]))            # 按被偷者当时的形态放
		## ★★头顶浮出【这一发要放的技能的图标】(用户 2026-08-27 的演出设计)。
		##   在 `_do_skill` 之前调 —— 玩家先看见"抄到了什么", 再看见技能打出来。
		##   ★形态钉已经打好了, 所以多形态技能这里取到的就是【被偷者当时那一态】的图标。
		##   ★两发时第一个图标保持段缩短: 它收掉了第二个才出(用户 08-27「图标1 收 → 头顶浮出图标2」; 原来两个叠在头顶 0.3 秒)。
		_fx.copy_icon(u, s0, maxf(0.05, COPY_SECOND_DELAY - COPY_ICON_POP - COPY_ICON_FADE - 0.04) if two else COPY_ICON_HOLD)
		_fx.copy_release(u)                                           # 放出那一刻龟壳闪白 1 帧(之后原技能特效原样播)
		battle._do_skill(u, t0, s0)                                   # 第1个立即
		SkillForms.unpin_form(u, s0)                                  # ★成对解钉, 否则形态卡住
		ctx_exit(tag0, prev0)                                         # 施放期间排进去的延后子弹带上 tag0
	if pool.size() >= 2:                                       # 第2个错峰0.6s(轮流依次·不同时糊帧)
		var p1: String = str(pool[1])
		var uu: Dictionary = u
		## ★形态下标在【偷的那一刻】就取好了带进闭包 —— 0.6 秒后被偷者可能已经死了
		##   或者自己又放过一次改了形态; 用户要的是"偷的时候是哪个"。
		var f1: int = int(forms.get(p1, -1))
		var fn = func():
			var tag1: Array = [COPY_EFFECT, uu]
			var prev1: Array = ctx_enter(tag1)
			## ★★2026-08-28 修一个【一直存在的运行时错】: 这里原本把
			##   `_nearest_enemy(uu)` 直接塞进 `_do_skill(u, tgt: Dictionary, ...)`,
			##   而 `_nearest_enemy` **会返回 null**(全场敌人都死了 / 本路已结束)。
			##   0.6 秒错峰恰好是"第一发刚把最后一个敌人打死"的高发窗口 ⇒
			##   `Cannot convert argument 2 from Nil to Dictionary`, 第二发静默不放,
			##   而且 130 龟能已经扣了。表现是"复制有时候只放一个技能", 不报玩家可见的错。
			var t2 = battle._targeting._nearest_enemy(uu)
			if t2 == null:
				ctx_exit(tag1, prev1)
				return
			if f1 >= 0:
				SkillForms.pin_form(uu, p1, f1)
			## ★第二发同样先出图标 —— 它隔了 0.6 秒才发, 原来是**凭空出现**的,
			##   玩家看不出这一段是哪来的(①-E 记的三个硬伤之一)。
			_fx.copy_icon(uu, p1, COPY_ICON_HOLD)
			_fx.copy_release(uu)
			battle._do_skill(uu, t2, p1)
			SkillForms.unpin_form(uu, p1)
			ctx_exit(tag1, prev1)
		battle._pending_shots.append({"delay": COPY_SECOND_DELAY, "fn": fn, "src": u, "cc": {}})   # 等待期被控 / 阵亡即取消(10-16)

# ============================================================================
#  效果积木 (可复用) — 治疗/护盾/控制/buff/DoT/吸血/累积/净化/叠层 (1:1 搬自 2D 版).
#  注: 3D 版血条 overlay 每帧统一刷新, 故去掉 2D 版各处的 _update_bars(u) 调用.
# ============================================================================
func _shell_apply_awaken(u: Dictionary) -> void:   # 气场觉醒一次(六属性+6%/暴击+12.5%·用户2026-07-28 12%→6%、25%→12.5%) + 金光爆发特效
	AttackRhythm.play_form(battle, u, "shell", "awaken")   # 觉醒那一下的身体动作(一缩一鼓一抖; 11-05)
	battle._damage._buff(u, "atk", AWAKEN_PCT, true, 9999.0); battle._damage._buff(u, "def", AWAKEN_PCT, true, 9999.0); battle._damage._buff(u, "mr", AWAKEN_PCT, true, 9999.0)
	battle._damage._buff(u, "lifesteal", AWAKEN_PCT, true, 9999.0)   # +6%吸血
	var ah: float = u["maxHp"] * AWAKEN_PCT; u["maxHp"] += ah; u["hp"] += ah   # +6%最大生命
	u["reflect"] = float(u.get("reflect", 0.0)) + AWAKEN_PCT   # 反伤+6% (回合制 auraAwaken.reflectPct=12; reflect是通用字段·受伤端_apply_damage_from已有反弹钩)
	u["crit"] += AWAKEN_CRIT; battle._recalc_stats(u)
	_shell_awaken_vfx(u)

func _shell_awaken_vfx(u: Dictionary) -> void:   # 觉醒金光爆发: 震屏+微顿帧 + 强金闪 + 双金环 + 金光柱 + 金光上腾 + "觉醒"飘字
	battle._shake(battle.JUICE_SHAKE_HEAVY)
	battle._vfx._flash(u, Color(1.0, 0.92, 0.55))
	battle._skill_ring(u["pos"], Color(1.0, 0.84, 0.28, 0.9), 132.0)   # 外金环
	battle._skill_ring(u["pos"], Color(1.0, 0.95, 0.6, 0.9), 76.0)     # 内亮环
	battle._vfx._float_text(u["pos"] + Vector2(0, -88), "觉醒", Color(1.0, 0.86, 0.25))
	# 金光柱: 竖直上冲一束 (醒目, 不怕被伤害数字盖)
	var pil = Sprite3D.new()
	pil.texture = VfxTex._make_fire_glow_tex()
	pil.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pil.shaded = false; pil.transparent = true
	pil.pixel_size = 0.013
	pil.modulate = Color(1.0, 0.9, 0.45, 0.0)
	pil.scale = Vector3(0.55, 2.6, 1.0)
	pil.position = battle._world_pos(u["pos"], 0.7)
	battle._world.add_child(pil)
	var tp = battle._reg_tween(); tp.set_parallel(true)
	tp.tween_property(pil, "modulate:a", 0.9, 0.1)
	tp.tween_property(pil, "position", battle._world_pos(u["pos"], 1.6), 0.55)
	tp.chain().tween_property(pil, "modulate:a", 0.0, 0.28)
	tp.chain().tween_callback(pil.queue_free)
	# 金光上腾粒子 (更多更大)
	for i in range(14):
		var ang: float = TAU * float(i) / 14.0 + DetMath.rrange(battle._juice_rng, -0.2, 0.2)
		var dd: float = DetMath.rrange(battle._juice_rng, 10.0, 50.0)
		var p: Vector2 = u["pos"] + Vector2(DetMath.dcos(ang), DetMath.dsin(ang)) * dd
		var spr = Sprite3D.new()
		spr.texture = VfxTex._make_fire_glow_tex()
		spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		spr.shaded = false
		spr.transparent = true
		spr.pixel_size = 0.008
		spr.modulate = Color(1.0, 0.9, 0.45, 0.95)
		spr.scale = Vector3(0.6, 0.6, 0.6)
		spr.position = battle._world_pos(p, 0.5)
		battle._world.add_child(spr)
		var tw = battle._reg_tween()
		tw.set_parallel(true)
		tw.tween_property(spr, "position", battle._world_pos(p, 1.95 + DetMath.rrange(battle._juice_rng, 0.0, 0.6)), 0.6)
		tw.tween_property(spr, "scale", Vector3(1.3, 1.3, 1.3), 0.6)
		tw.tween_property(spr, "modulate", Color(1.0, 0.72, 0.2, 0.0), 0.6)
		tw.chain().tween_callback(spr.queue_free)

func _shell_phase_tick(u: Dictionary, delta: float) -> void:
	# 护盾线性流失 (每帧扣, 不低于0) — 与相位独立, 始终推进
	if float(u.get("shell_shield_decay_rate", 0.0)) > 0.0 and float(u.get("_auraShieldVal", 0.0)) > 0.0:
		u["_auraShieldVal"] = maxf(0.0, float(u["_auraShieldVal"]) - float(u["shell_shield_decay_rate"]) * delta)
		if u["_auraShieldVal"] <= 0.0:
			u["shell_shield_decay_rate"] = 0.0
	# 冲击波扩张 + 逐敌一次性命中 (始终推进, 与相位独立)
	if u.get("shell_sw", null) != null:
		_shell_shockwave_tick(u, delta)
	# 相位推进
	var phase: String = u.get("shell_phase", "store")
	u["shell_timer"] = float(u.get("shell_timer", 0.0)) + delta
	if phase == "store":
		if u["shell_timer"] >= battle.SHELL_STORE_SEC and not battle._damage.is_controlled(u):   # 被控时先攒着, 解控后立即释放(10-16)
			u["shell_timer"] = 0.0
			u["shell_phase"] = "cd"
			_shell_release(u)
	else:  # "cd"
		if u["shell_timer"] >= battle.SHELL_CD_SEC:
			u["shell_timer"] = 0.0
			u["shell_phase"] = "store"

# 释放: 捕获储能→清零→发缓慢冲击波(逐敌×40%物理)+ 获80%储能护盾(5秒流失)
# 释放: 捕获储能→清零→发缓慢冲击波(逐敌×40%物理)+ 获80%储能护盾(5秒流失)
func _shell_release(u: Dictionary) -> void:
	var se: float = float(u.get("store_energy", 0.0))
	u["store_energy"] = 0.0
	u["_auraEnergy"] = 0.0
	if se < 1.0:
		return
	# 1) 缓慢移动冲击波 (Image环贴图, 半径0→520px / 1.8s; 每敌只命中一次)
	_shell_haze(u)                                   # 起手空气扭曲(用户2026-07-17 Q3"开始阶段扭曲角色周围视角和空气")
	_shell_spawn_shockwave(u, int(se * RELEASE_DMG_PCT))
	# 2) 衰减护盾 = 80%储能, 5秒线性流失到0
	var amt: float = se * RELEASE_SHIELD_PCT
	u["_auraShieldVal"] = float(u.get("_auraShieldVal", 0.0)) + amt   # 金色储能护盾(特殊色, 1:1回合制aura盾)
	u["shell_shield_decay_rate"] = amt / battle.SHELL_SHIELD_SEC   # 每秒扣量 (按授予值算, 5秒清)

func _shell_haze(u: Dictionary) -> void:            # 释放起手·空气扭曲拟真(2026-07-17 Q3自设): 双层低alpha金glow反相脉动0.7s+2道气浪环升起
	var glow = VfxTex._make_fire_glow_tex()
	for i in range(2):
		var h = Sprite3D.new()
		h.texture = glow
		h.billboard = BaseMaterial3D.BILLBOARD_ENABLED; h.shaded = false; h.transparent = true
		h.pixel_size = (float(130 + i * 50) * battle.WS) / 128.0
		h.modulate = Color(1.0, 0.9, 0.55, 0.16)
		h.position = battle._world_pos(u["pos"], 0.7)
		h.scale = Vector3.ONE * (1.0 if i == 0 else 0.8)
		battle._world.add_child(h)
		var t = battle._reg_tween()
		for k in range(3):                          # 反相脉动=热浪抖动感
			t.tween_property(h, "scale", Vector3.ONE * (1.18 if i == 0 else 0.66), 0.12)
			t.tween_property(h, "scale", Vector3.ONE * (1.0 if i == 0 else 0.8), 0.12)
		t.tween_property(h, "modulate:a", 0.0, 0.15)
		t.tween_callback(h.queue_free)
	for i in range(2):                              # 气浪环从脚边升起(空气被顶开)
		var r = Sprite3D.new()
		r.texture = VfxTex._make_ring_texture(Color(1, 1, 1, 1))
		r.billboard = BaseMaterial3D.BILLBOARD_ENABLED; r.shaded = false; r.transparent = true
		r.pixel_size = (90.0 * battle.WS) / 96.0
		r.modulate = Color(1.0, 0.92, 0.6, 0.5)
		r.position = battle._world_pos(u["pos"], 0.3)
		battle._world.add_child(r)
		var rt = battle._reg_tween()
		rt.tween_interval(0.18 * float(i))
		rt.tween_property(r, "position", battle._world_pos(u["pos"], 1.6), 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		rt.parallel().tween_property(r, "modulate:a", 0.0, 0.5)
		rt.chain().tween_callback(r.queue_free)

# 冲击波节点 (Image环贴图躺平贴地; 绝不用 GradientTexture2D FILL_RADIAL → 会画方角)
# 2026-07-17 Q3"黄色远古冲击波": 双层波带(宽晕带+锐利细线波前)+6颗金星随波带转(远古符文感)
# 冲击波节点 (Image环贴图躺平贴地; 绝不用 GradientTexture2D FILL_RADIAL → 会画方角)
# 2026-07-17 Q3"黄色远古冲击波": 双层波带(宽晕带+锐利细线波前)+6颗金星随波带转(远古符文感)
func _shell_spawn_shockwave(u: Dictionary, dmg: int) -> void:
	var spr = Sprite3D.new()
	spr.texture = VfxTex._make_ring_texture(Color(1.0, 0.84, 0.22, 1.0))
	spr.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	spr.axis = Vector3.AXIS_Y                       # 躺平贴地
	spr.shaded = false
	spr.transparent = true
	spr.modulate = Color(1.0, 0.84, 0.22, 1.0)       # 黄色能量波(用户); alpha 起始满, 扩张中淡出
	spr.pixel_size = 0.0001                          # 起始 ~0 (扩张到 520px 直径)
	spr.position = battle._world_pos(u["pos"], 0.06)   # h≥0.06防掉地下(用户2026-07-17"不要特效大部分到地下")
	battle._world.add_child(spr)
	var front = Sprite3D.new()                      # 锐利波前(细线环·晕带+锐前沿=厚重远古)
	front.texture = VfxTex._make_thin_ring_tex()
	front.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	front.axis = Vector3.AXIS_Y
	front.shaded = false; front.transparent = true
	front.modulate = Color(1.0, 0.95, 0.55, 1.0)
	front.pixel_size = 0.0001
	front.position = battle._world_pos(u["pos"], 0.07)
	battle._world.add_child(front)
	var stars: Array = []
	var stex = VfxTex._make_star_texture()
	for i in range(6):                               # 6颗金星嵌波带随波转
		var sp = Sprite3D.new()
		sp.texture = stex
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED; sp.shaded = false; sp.transparent = true
		sp.pixel_size = 0.008
		sp.modulate = Color(1.0, 0.88, 0.4, 0.95)
		sp.position = battle._world_pos(u["pos"], 0.25)
		battle._world.add_child(sp)
		stars.append(sp)
	# 状态: 中心/当前半径/已命中集合(逐敌一次)/伤害/节点
	u["shell_sw"] = {
		"node": spr,
		"node2": front,
		"stars": stars,
		"center": u["pos"],
		"t": 0.0,
		"radius": 0.0,
		"hit": {},          # 用 get_instance_id() 当键, 每敌只算一次
		"dmg": dmg,
		## ★★2026-08-29 这里【原来存的是 `battle._last_dmg_type`】—— 也就是
		##   "场上最后一次伤害是什么类型", 不是"这一发是什么类型"。
		##   前一发恰好是魔法 ⇒ 冲击波飘蓝字。(2026-08-22 那次"修复"只解决了
		##   飞行途中被覆写, **起点本身还是捡来的**, 同一个病只挪了位置。)
		##   现在命中时走 `_phys_after_armor` = 物理公式本身, 类型由构造保证是 physical,
		##   这个字段不再需要"捕获再还原"。留一个死值只为兼容旧存档里的进行中冲击波。
		"dtype": "physical",
	}

# 冲击波每帧推进: 半径 0→520 / 1.8s; ring 直径=2×radius; 距中心被环刚扫过的敌人吃一次伤害
# 冲击波每帧推进: 半径 0→520 / 1.8s; ring 直径=2×radius; 距中心被环刚扫过的敌人吃一次伤害
func _shell_shockwave_tick(u: Dictionary, delta: float) -> void:
	var sw: Dictionary = u["shell_sw"]
	var spr = sw.get("node", null)
	sw["t"] = float(sw["t"]) + delta
	var frac: float = clampf(float(sw["t"]) / battle.SHELL_SW_SEC, 0.0, 1.0)
	var r: float = battle.SHELL_SW_RADIUS * frac
	sw["radius"] = r
	# 视觉: ring 贴图 96px 宽 → pixel_size 让直径 = 2r(px)×battle.WS(米/px)
	if spr != null and is_instance_valid(spr):
		spr.pixel_size = maxf(0.0001, (r * 2.0 * battle.WS) / 96.0)
		spr.modulate.a = 1.0 - frac * 0.55           # 边扩边淡 (终态 ~0.45, 保持可见到末尾)
	var front = sw.get("node2", null)                # 锐利波前同步扩(2026-07-17双层波带)
	if front != null and is_instance_valid(front):
		front.pixel_size = maxf(0.0001, (r * 2.0 * battle.WS) / 256.0)
		front.modulate.a = 1.0 - frac * 0.35
	var stars: Array = sw.get("stars", [])           # 金星嵌波带随波转
	for si in range(stars.size()):
		var sp = stars[si]
		if sp != null and is_instance_valid(sp):
			var sa: float = TAU * float(si) / 6.0 + frac * 2.0
			sp.position = battle._world_pos((sw["center"] as Vector2) + Vector2(DetMath.dcos(sa), DetMath.dsin(sa)) * r, 0.25)
	# 命中: 距中心 <= 当前半径 且未命中过的敌人 (环刚扫过) 各吃一次
	var center: Vector2 = sw["center"]
	var hit: Dictionary = sw["hit"]
	var dmg: int = int(sw["dmg"])
	if dmg > 0:
		for e in battle._targeting._enemies_of(u):
			var spr_e = e.get("sprite", null)        # 用立绘节点实例id当唯一键(每单位唯一; dict不能取instance_id)
			if spr_e == null or not is_instance_valid(spr_e):
				continue
			var eid: int = spr_e.get_instance_id()
			if hit.has(eid):
				continue
			if DetMath.vlen((e["pos"] - center)) <= r:
				hit[eid] = true
				## ★★2026-08-29 真物理(用户 2026-08-27 拍板:「肯定是要真物理啊,
				##   物理伤害为啥不吃护甲啊」)。
				##   原来是"算好一个定额 → 直接进 `_apply_damage_from`" ⇒ 吃减伤但
				##   **不吃护甲/魔抗**(护甲只在 `_resolve_dmg` / `_phys_after_armor` 里算,
				##   `_mitigate_incoming` 没有护甲公式)。文案写着"物理伤害", 实际是
				##   一发画成红色的真实伤害 —— 堆护甲的坦克与幽灵虚化对它都毫无收益。
				##   ⇒ 走 `_phys_after_armor`: 减甲 / 增伤 / 减伤 / 虚化全吃, **不掷暴击**
				##     (冲击波本来就没有暴击, 用 `_resolve_dmg` 会平白多出一层随机)。
				##   ⇒ 类型由构造保证是 physical, 不再需要"捕获创建那一刻的类型"那套 hack。
				battle._damage.set_dtype("physical", e, null, true)
				battle._damage._apply_damage_from(u, e, battle._phys_after_armor(u, float(dmg), e), Color("#b0ffe0"))
	# 结束: 清理节点+状态(node2/stars一并清·不瞬删=波前已淡到0.65alpha自然收)
	if frac >= 1.0:
		if spr != null and is_instance_valid(spr):
			spr.queue_free()
		if front != null and is_instance_valid(front):
			front.queue_free()
		for sp2 in stars:
			if sp2 != null and is_instance_valid(sp2):
				sp2.queue_free()
		u["shell_sw"] = null

# ============================================================================
#  死亡钩子 (1:1 搬自 2D 版 _on_unit_death; 装备 on-kill/on-death Phase 3b 不调)
# ============================================================================