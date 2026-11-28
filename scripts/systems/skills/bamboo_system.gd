class_name BambooSystem
extends RefCounted
## 竹龟技能系统
## 类内名不变;外部名加 battle.

## ★★2026-08-22 文案根除: 生长(被动)这一组原来全在**主场景**的 `_tick_unit` 里,
##   一行三元表达式写着两套数(选没选「竹击」)。文案又各手写一遍。
## 【生长·蓄力强化下一发普攻】基础值 / 选了「竹击」后的强化值, 一一对应
## 【一叶刃(普攻)】真值在主场景普攻表, 那里引用本常量。
const LEAF_ATK_COEF := 0.4       # 普攻 ×ATK 物理
const LEAF_MAXHP_PCT := 0.03     # + ×【自身】最大生命
const GROW_CD := 6.0             # 每几秒蓄力一次
const GROW_ATK_COEF := 0.75      # 追加魔法 = ×ATK + ×最大生命(下一行)
const GROW_HP_PCT := 0.08
const GROW_HEAL_PCT := 0.08      # 命中后生命球回复 = 最大生命 ×
const GROW_MAXHP_PER_ATK := 0.18 # 永久 + 最大生命 = 攻击力 ×(吸收那一刻的 u["atk"]; 11-19 用户「不应该是基础攻击力，就是攻击力的百分比…百分之十八」, 原 0.60×基础攻击力)
const GROW_SMACK_ATK_COEF := 1.0   # ↓ 选「竹击」后的四个强化值
const GROW_SMACK_HP_PCT := 0.13
const GROW_SMACK_HEAL_PCT := 0.12
const GROW_SMACK_MAXHP_PER_ATK := 0.25   # 11-19 用户「携带了足迹(竹击)…百分之二十五乘攻击力」, 原 1.05×基础攻击力

## ★★2026-08-24 文案根除: 【竹刺阵】原来这几个数散在函数体里(半径写了两遍)。
## 【自然恢复】治自己 + 给每名队友按【队友自己的】最大生命上盾; 无队友则改治自己更多。
const REGEN_SELF := 0.10         # 有队友时治自己 = 最大生命 ×
const REGEN_SOLO := 0.15         # 无队友时改治自己 ×
const REGEN_ALLY_SHIELD := 0.12  # 每名队友的盾 = 【该队友】最大生命 ×
const REGEN_SHIELD_SEC := 4.0    # 盾持续(秒)
## 【竹击】钩全场最远敌拉到身前 + 冰寒。
const SMACK_ATK_COEF := 1.0      # ×ATK 物理
const SMACK_STUN := 0.5          # 眩晕(秒)
const SMACK_CHILL_SEC := 4.0     # 冰寒持续(秒)
const SMACK_CHILL_DOWN := 0.20   # 冰寒(全游戏统一一套): 移动速度降低(11-28 冰寒统一: 原「攻击力与移速各降 20%」)
const SMACK_CHILL_MULT := 1.0 - SMACK_CHILL_DOWN   # 推导: 移速倍率
const SMACK_CHILL_ASPD := 0.25   # 冰寒(全游戏统一一套): 攻击速度降低
const SMACK_CHILL_ASPD_MULT := 1.0 - SMACK_CHILL_ASPD
const SPIKE_RADIUS := 300.0     # 预警圈半径(码)·同时是伤害判定半径, 现在只存一份
const SPIKE_WINDUP := 0.6       # 蓄力(秒)
const SPIKE_ATK_COEF := 0.9     # ×ATK 物理
const SPIKE_MAXHP_PCT := 0.15   # + 自身最大生命 ×
const SPIKE_KNOCK_SEC := 1.5    # 击飞滞空(秒)·真值由 _knockback(70, 2.75) 的抛物线给出

const _BE := preload("res://scripts/net/backend.gd")
var battle

func _init(b) -> void:
	battle = b


## ══ 【生长】永久最大生命: 一大轮内跨场累积、切轮清零(用户 11-19「希望改为随一大轮保留，呃，新的一大轮会重置…玩家在一直打下去的时候，
##    这个竹叶龟获得永久生命值会越来越多」· 方案书 docs/plans/20261119-竹叶龟生长随大轮保留.md) ══
##   照赌神命运之轮那条链(GamblerSystem.drawn / _gambler_apply_wheel_stacks):
##   · 这一局每一方长了多少记在 `grown`(裁判写进结果单 bamboo_new / bamboo_new_b, 客户端 RefereeWatch.apply_bamboo 累积进存档);
##   · 登场 `apply_season_growth`: 左方读存档 GameState.bamboo_growth_hp, 右方读对手快照 bamboo_hp, 再加上**这一局已经长的**
##     (用户 11-19「一直的上路成长，那肯定是在对」: 上路 / 下路长的进终极战场还在 —— 终极战场按幸存名单重建单位, 不接就丢);
##   · 不设上限(用户「没有上限啊，不用上限」)。039 竹弓的绿球不进这里(用户「竹弓…不要动啊」)。
var grown := {"left": 0.0, "right": 0.0}


## 这只竹叶龟算哪一方的: 驯服进终极战场的按原主人 lv_side; 缩头随从 / 召唤物不算(它们不是玩家那只竹叶龟) ⇒ ""。
static func owner_side(u: Dictionary) -> String:
	if u.get("minion_kind", null) != null or bool(u.get("is_summon", false)):
		return ""
	return str(u.get("lv_side", u.get("side", "")))


func grow_coef(u: Dictionary) -> float:
	return GROW_SMACK_MAXHP_PER_ATK if "bambooSmack" in battle._chosen_skill_types(u["id"], u["side"] == "left") else GROW_MAXHP_PER_ATK


## 绿球落到竹叶龟身上那一刻: 永久 + 最大生命 = 系数 × **当时的攻击力**; 记进这一局的 grown。
func grow_absorb(u: Dictionary) -> void:
	var g: float = float(u["atk"]) * grow_coef(u)
	if g <= 0.0:
		return
	u["maxHp"] += g
	u["hp"] += g
	battle._recalc_stats(u)
	var sd := owner_side(u)
	if grown.has(sd):
		grown[sd] = float(grown[sd]) + g


## 本大轮已累积(这一局开打前): 左方 = 存档, 右方 = 对手快照(同命运之轮口径)。
static func season_hp(side: String) -> float:
	if side == "left":
		return maxf(0.0, float(GameState.bamboo_growth_hp))
	if side == "right":
		return _BE.ghost_bamboo_hp(GameState.dual_ghost)
	return 0.0


## 登场: + 本大轮累积 + 这一局已长的; 血量按原比例(带血进终极战场的幸存者不被回满)。
func apply_season_growth(u: Dictionary) -> void:
	var sd := owner_side(u)
	if sd == "":
		return
	## 说明里「本大轮已累积」那个数记在单位上(只给详情面板读, 随直播流发; sim 不读) —— 看直播的一端没有对手快照,
	##   自己当乙方时本机存档也不是左边那只的(2026-11-20 全量直播排查)。
	u["_bamboo_season"] = season_hp(sd)
	var g: float = season_hp(sd) + float(grown.get(sd, 0.0))
	if g <= 0.0:
		return
	var mx: float = float(u["maxHp"])
	var frac: float = clampf(float(u["hp"]) / mx, 0.0, 1.0) if mx > 0.0 else 1.0
	u["maxHp"] = mx + g
	u["hp"] = maxf(1.0, (mx + g) * frac)
	battle._recalc_stats(u)


## 说明里那一行(选龟页 / 图鉴 / 对局信息面板; 用户 11-19「说明你要显示」): 本大轮已累积多少。没有就空串。
static func season_note(v: float) -> String:
	if v < 0.5:
		return ""
	return Lang.t("\n<span style=\"color:#7fd88a\">本大轮已累积：最大生命值 +%d</span>") % int(round(v))

# 竹叶强化命中: 敌人身上爆一下大淡绿命中特效(≈上半身大小·一下即散·用户2026-07-11).
func _bamboo_hit_splash(tgt: Dictionary) -> void:
	var tex = VfxTex._make_glow_texture()
	var tw = float(maxi(1, int(tex.get_width())))
	var big: float = (170.0 * battle.WS) / tw          # "很大"≈上半身大小(可调)
	var sp = Sprite3D.new()
	sp.texture = tex
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sp.shaded = false; sp.transparent = true
	sp.modulate = Color(0.6, 1.0, 0.62, 0.0)    # 淡绿
	sp.pixel_size = big * 0.55
	sp.position = battle._world_pos(tgt["pos"], float(tgt.get("height", 0.0)) + 0.5)
	battle._world.add_child(sp)
	var t = battle._reg_tween(); t.set_parallel(true)
	t.tween_property(sp, "pixel_size", big, 0.09).set_ease(Tween.EASE_OUT)   # 爆开
	t.tween_property(sp, "modulate:a", 0.9, 0.05)
	t.chain().tween_property(sp, "modulate:a", 0.0, 0.2)                     # 即散
	t.chain().tween_callback(sp.queue_free)

# 全局: 被减速单位行走留短暂泥印(棕色泥渍, 贴地)
func _bamboo_orb_step(t: float, orb: Sprite3D, from_pos: Vector2, to_pos: Vector2, nframes: int, trail: Array) -> void:
	if not is_instance_valid(orb):
		return
	var base: Vector2 = DetMath.vlerp(from_pos, to_pos, t)
	var h: float = 1.0 + 1.5 * 4.0 * t * (1.0 - t)   # 抛物高度弧 (峰+1.5m)
	orb.position = battle._world_pos(base, h)
	if nframes > 1:
		orb.frame = int(t * float(nframes) * 2.0) % nframes
	if t > 0.05 and t < 0.93:
		var seg: int = int(t / 0.046)
		if seg > int(trail[0]):
			trail[0] = seg
			_bamboo_trail_dot(base, h)

func _bamboo_trail_dot(pos2d: Vector2, h: float) -> void:
	var dot = Sprite3D.new()
	dot.texture = VfxTex._make_glow_texture()
	dot.modulate = Color(0.49, 1.0, 0.7, 0.7)   # #7dffb3 绿
	dot.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	dot.shaded = false
	dot.transparent = true
	dot.pixel_size = 0.006
	dot.position = battle._world_pos(pos2d, h)
	battle._world.add_child(dot)
	var tw = battle._reg_tween()
	tw.set_parallel(true)
	tw.tween_property(dot, "modulate:a", 0.0, 0.42)
	tw.tween_property(dot, "scale", Vector3.ONE * 0.3, 0.42)
	tw.chain().tween_callback(dot.queue_free)

func _bamboo_burst_step(t: float, b: Sprite3D, nframes: int) -> void:
	if not is_instance_valid(b):
		return
	if nframes > 1:
		b.frame = mini(nframes - 1, int(t * float(nframes)))
	b.modulate.a = 1.0 - maxf(0.0, (t - 0.6) / 0.4)

# 治疗绿光 (港回合制 _play_heal_glow): 绿光球从身体升起淡出 + 绿脉冲贴地环

func _sk_bamboo_smack(u: Dictionary, tgt) -> void:              # 竹叶龟·竹击(用户封板·120龟能): 钩全场最远敌·1.0A物理·眩晕0.5s·拉贴身·冰寒4秒(-20%攻/-20%移速); 蛋免控只吃伤
	var far = null
	var far_d = -1.0
	for o in battle._targeting._pick_enemies_of(u):   # ★单体定向(钩最远一个)走 battle._targeting._pick_enemies_of: 不锁训龟大师(场外·永远最远)+不可选中; 见 §PICK-TARGET(与珊瑚刺同类·用户2026-07-24)
		if not o.get("alive", false): continue
		var d: float = DetMath.dist(o["pos"], u["pos"])
		if d > far_d:
			far_d = d; far = o
	if far == null: return
	var far_pos0: Vector2 = far["pos"]                          # 拉近前的原位(画竹藤用)
	battle._bolt_line(u["pos"], far_pos0, Color(0.22, 0.83, 0.33))     # 伸出竹藤(用户2026-07-06"伸出一条竹藤·打最远的敌人")
	battle._burst_vfx("res://assets/sprites/vfx/bamboo-vine.png", far_pos0, 120.0, 1.0)   # 藤钩勾住
	battle._damage._apply_damage_from(u, far, battle._atk_dmg(u, SMACK_ATK_COEF, far), Color("#39d353"))
	if not far.get("_eggImmune", false):                        # 蛋/免控只吃伤
		battle._damage._stun(far, SMACK_STUN, "_sk_bamboo_smack")
		battle._damage.apply_chill(far, SMACK_CHILL_MULT, SMACK_CHILL_ASPD_MULT, SMACK_CHILL_SEC)   # 冰寒 -20%移速 -25%攻速 4秒(统一一套, 不再降攻击力)
		battle._hitstop_force(0.05)                                            # 抓住瞬间小顿(用户2026-07-11: 拽住得顿一下) —— 11-04 战斗顿帧全删, 唯独这处是用户点名要的
		var ff = far
		var uu = u
		var pull_fn = func() -> void:                           # 顿0.2s后再拽贴身
			if not ff.get("alive", false): return
			var pd: Vector2 = ff["pos"] - uu["pos"]
			if DetMath.vlen(pd) > 1.0:
				ff["pos"] = uu["pos"] + DetMath.norm(pd) * 60.0     # 竹藤拽到贴身
			battle._bolt_line(uu["pos"], ff["pos"], Color(0.22, 0.83, 0.33))   # 收藤(收线感)
			battle._vfx._impact_particles(ff["pos"], float(ff.get("height", 0.0)))
			battle._skill_ring(uu["pos"], Color(0.22, 0.83, 0.33, 0.4), 54.0)   # 拉到脸上落点环
		battle._pending_shots.append({"delay": 0.2, "src": u, "fn": pull_fn, "cc": {}})   # 拽之前被控 / 阵亡就不拽了(10-16)

func _sk_bamboo_spikes(u: Dictionary, tgt) -> void:            # 竹叶龟·竹刺阵(用户封板·130龟能·科加斯Q式): 当前目标为心300码·蓄力0.6s→竹刺·90%A+15%maxHp物理·击飞1.5s
	if tgt == null: return
	var c: Vector2 = tgt["pos"]
	var uu = u
	var spikes = func() -> void:
		if not uu.get("alive", false): return
		var hit_pos: Array = []   # 被打中的人脚下各一根粗竹桩(演出用, 取挨打那一刻的位置)
		for o in battle._targeting._enemies_of(uu):
			if o.get("alive", false) and DetMath.dist(o["pos"], c) <= SPIKE_RADIUS:
				hit_pos.append(o["pos"])
				battle._damage._apply_damage_from(uu, o, battle._atk_dmg(uu, SPIKE_ATK_COEF, o) + battle._phys_after_armor(uu, float(uu["maxHp"]) * SPIKE_MAXHP_PCT, o), Color("#39d353"))   # 10-16: 生命值那段原来裸加, 不过护甲
				if not o.get("_eggImmune", false):
					battle._damage._knockback(uu, o, 70.0, 2.75)                # 击飞【1.5秒】(用户#12"击飞1.5秒"·滞空=2×(6.0×2.75)/22=1.5s·原vy_mult=1.5只给0.82s)
		BambooSpikesVfx.erupt(battle, c, SPIKE_RADIUS, hit_pos)   # 11-05 照科加斯 Q 重做: 黄白闪光 → 竹绿光罩 → 圆周一圈向外倾的竹桩 + 圈内几根 + 裂地 + 碎土崩飞
		battle._shake(0.08)
	BambooSpikesVfx.telegraph(battle, c, SPIKE_RADIUS, SPIKE_WINDUP)   # 预警: 环亮起后保持到爆点 + 裂纹淡透 + 尘土向心聚(科加斯 Q 预警段)
	battle._pending_shots.append({"delay": SPIKE_WINDUP, "fn": spikes, "src": u, "cc": {}})   # 蓄力期被控 / 阵亡即取消(10-16)

func _sk_bamboo_heal(u: Dictionary) -> void:                     # 竹叶龟·自然恢复 ✅
	## 队友 = 场上的龟(不含训龟大师、龟蛋、召唤物): 原来它们都算 ⇒ 大师永远在场, 「无队友」那一档从来触发不了(10-16)。
	var allies: Array = []
	for o in battle._targeting._allies_of(u, false):
		if not battle._is_untouchable(o) and not o.get("_isEgg", false) and not o.get("is_summon", false):
			allies.append(o)
	battle._vfx._play_heal_glow(u["pos"])
	if allies.is_empty():
		battle._damage._heal(u, u["maxHp"] * REGEN_SOLO)
	else:
		battle._damage._heal(u, u["maxHp"] * REGEN_SELF)
		for o in allies:
			battle._damage._grant_shield(o, o["maxHp"] * REGEN_ALLY_SHIELD, REGEN_SHIELD_SEC)   # 竹叶自然恢复·友军护盾(通用护盾4秒·封板L74)·[原注释误标"寒冰团队护盾"→那是ice commonTeamShield另有其函]
			battle._vfx._play_heal_glow(o["pos"])

