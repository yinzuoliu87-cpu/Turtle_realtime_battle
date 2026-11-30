class_name BattleBallistics
extends RefCounted
## 弹道: 发射(_fire_*各弹种)+逐帧推进(_step_projectiles/_step_pending_shots/_step_homing_arrow)+霰弹弹珠·几何确定性无RNG
## 类内名不变;外部名加 battle.

var battle
## 延时结算队列的两个【静默丢弃点】记账(探针2026-08-22)
var _ps_drop_invalid := 0    # 回调失效
var _ps_cc_cancel := 0       # 蓄力被打断(条目带 cc): 施法者死亡 / 眩晕 / 击飞 ⇒ 整组取消
var _ps_drop_cleared := 0    # 换路清空队列
## 通用飞行物(11-25 用户「肯定不是固定飞多少多少秒啊，肯定是有飞行速度的呀…可以全部改了」):
##   药瓶 / 哑铃 / 回流光球 / 牌 / 火球 / 炸弹… 一律按速度飞, 到了才结算。见 launch_flight。
var _flights: Array = []
## 暴击对账(仅 DMGSENTINEL): drift=病的频率(分母) / applied_wrong=修完必须恒 0
var _crit_drift := 0
var _crit_applied_wrong := 0

func _init(b) -> void:
	battle = b


## ★★所有弹道【必须】经这里登记 —— 它给每发弹盖上"发射那一刻的伤害类型"。
##
## 由来(2026-08-22 用户实拍):「有的时候物理伤害被跳成了蓝色数字/紫色的」。
## 飘字颜色只看全局 `battle._last_dmg_type`, 而弹在【飞行途中】那个全局会被
## 场上任何一发别的伤害覆写 ⇒ 命中时捡到别人的类型。物理暴击捡到 magic
## 就是 `crit-magic` = 紫字, 与用户描述逐字吻合。
##
## 命中处(`_step_projectiles` frac>=1.0)本来就有一行"用 pr.dtype 还原",
## 但**15 个创建点里只有 3 个真的写了 dtype**, 其余全部落空 ⇒ 那行等于没有。
## ⇒ 不去补 15 处(手抄的副本必然漏一个), 改成【唯一入口】在这里兜底。
## 哨兵 `DMGSENTINEL=1` 量的就是这条路: 修前一场对局 30 发捡类型, 全部出自弹道。
const SPIN_FPS := 20.0   # 翻转帧轮播速度(8 帧 = 0.4 秒转半圈)


func _push_proj(d: Dictionary) -> void:
	if d.has("spin_frames") and d.get("node") is Sprite3D:   # 横排翻转帧(梭哈金币 11-27): 飞行中按时间轮播, 见下方 SPIN_FPS
		(d["node"] as Sprite3D).hframes = int(d["spin_frames"])
	if not d.has("dtype"):
		d["dtype"] = battle._last_dmg_type
	## ★与 dtype 同一个道理: 弹道的伤害是【发射时】算好的, 命中时才落地。
	##   "这一发算没算过护甲"也必须在发射那一刻捕获, 否则命中时问的是"最近一次别人的伤害"。
	if not d.has("dtype_resolved"):
		d["dtype_resolved"] = battle._damage._dt_resolved
	## 暴击态同理(见 battle_damage.set_dtype 的长注释)。`is_crit` 这个键手里剑早就在用,
	## 所以只在【没人写过】时才盖 —— 显式指定的优先。
	if not d.has("is_crit"):
		d["is_crit"] = battle._last_atk_crit
	d["_crit_rolled"] = d["is_crit"]   # 独立副本, 只给门禁对账用(还原用 is_crit)
	if not d.has("_tl"):
		d["_tl"] = battle._equip_sys.tally.capture()   # ④ 装备统计: 发射那一刻是哪件装备的上下文, 落地时切回去
	if not d.has("_sk"):
		d["_sk"] = battle._audio_sys.skill_ctx         # 技能章(只管声音): 技能射出的弹道落地时播这个技能的命中声
	if battle._copy_fx_mult != 1.0 and not d.has("_copy"):
		var _ct = battle._shell_sys.ctx_capture()
		if _ct != null:
			d["_copy"] = _ct                           # 龟壳复制期射出的弹道: 命中时照样按 60%(冰封冰锥等)
	## ★飞行物一律按速度(11-25 用户「肯定不是固定飞多少多少秒啊，肯定是有飞行速度的呀」): 结算用的 2D 位置从携带者脚下出发
	if d.has("spd") and not d.has("p2"):
		d["p2"] = Vector2(d["src"]["pos"]) if d.get("src") is Dictionary else Vector2(d["tgt"]["pos"])
	battle._projectiles.append(d)


## 发一个按速度飞的东西(不是弹道队列那种「弹体 + 命中伤害」, 而是落地时调回调的通用件):
##   tgt = 单位(追着它当前位置飞, 碰到身体 col_r 算到) 或 Vector2(飞向固定落点);
##   on_arrive(hit: bool): 到了调一次, hit = 目标还活着(落点型恒 true; 目标半路死了 ⇒ 飞到它最后的位置、hit = false);
##   on_step(k: float, p2: Vector2, to2: Vector2): 每步调, k = 已飞 / 总路程(0..1), 演出按它摆位置 —— 演出别再自己按固定秒数补间。
##   src = 谁发的(时停里只有时停携带者的会动, 同弹道)。装备统计 / 技能音效上下文在发射时捕获、到达时切回(同弹道)。
func launch_flight(src, from2: Vector2, tgt, spd: float, on_arrive: Callable, on_step: Callable = Callable()) -> void:
	var last: Vector2 = Vector2(tgt["pos"]) if tgt is Dictionary else Vector2(tgt)
	var f := {"src": src, "p2": from2, "tgt": tgt, "last": last, "spd": spd, "flown": 0.0,
		"arrive": on_arrive, "step": on_step, "_tl": battle._equip_sys.tally.capture(), "_sk": battle._audio_sys.skill_ctx}
	## 龟壳复制期发出的: 到达时照样按 60% 结算(同弹道 `_push_proj` 的 _copy; CI verify_copy_effect 画线龟墨水炸弹抓到)
	if battle._copy_fx_mult != 1.0:
		var _ct = battle._shell_sys.ctx_capture()
		if _ct != null:
			f["_copy"] = _ct
	_flights.append(f)


func _step_flights(delta: float) -> void:
	if _flights.is_empty():
		return
	var ts_on: bool = not battle._timestop._ts_active.is_empty()
	var _tl0: Array = battle._equip_sys.tally.capture()
	var keep: Array = []
	var cur: Array = _flights
	_flights = []   # 到达回调里可能再发新的(弹跳 / 连锁), 先换掉再遍历
	for f in cur:
		if ts_on and not battle._arr_has_unit(battle._timestop._ts_active, f.get("src")):
			keep.append(f)
			continue
		var tg = f["tgt"]
		var alive: bool = tg is Dictionary and tg.get("alive", false)
		if alive:
			f["last"] = Vector2(tg["pos"])
		var to2: Vector2 = f["last"]
		var p: Vector2 = f["p2"]
		var d: float = DetMath.dist(p, to2)
		var step: float = float(f["spd"]) * delta
		var reach: float = float(tg.get("col_r", 20.0)) if alive else 0.0
		var arrived: bool = d - reach <= step
		var k: float = 1.0
		if not arrived:
			p = p + (to2 - p) * (step / d)
			f["p2"] = p
			f["flown"] = float(f["flown"]) + step
			k = clampf(float(f["flown"]) / (float(f["flown"]) + d - step - reach), 0.0, 0.999)
		var sc: Callable = f["step"]
		if sc.is_valid():
			sc.call(k, p, to2)
		if not arrived:
			keep.append(f)
			continue
		battle._equip_sys.tally.use(f.get("_tl", null))
		battle._audio_sys.skill_ctx = str(f.get("_sk", "")); battle._audio_sys.skill_ctx_src = f.get("src")
		var ac: Callable = f["arrive"]
		if ac.is_valid():
			var _cp: Array = battle._shell_sys.ctx_enter(f["_copy"]) if f.get("_copy") is Array else []
			ac.call(alive or not (tg is Dictionary))
			if not _cp.is_empty():
				battle._shell_sys.ctx_exit(f["_copy"], _cp)
	battle._equip_sys.tally.pop(_tl0)
	battle._audio_sys.skill_ctx = ""; battle._audio_sys.skill_ctx_src = null
	_flights = keep + _flights


## 换路 / 编辑重开: 在途的全部作废(演出节点由各自 on_step 的主人收)
func clear_flights() -> void:
	_flights.clear()


## 弹道按速度推进一步: pr["p2"] = 结算用的 2D 位置, 每步按 pr["spd"] 往目标【当前】位置走, 碰到身体(col_r) = 到达。
##   返回进度 0..1 = 已飞 / (已飞 + 剩余); 画面按它从出手点插到目标, 1 = 到了(命中结算)。
##   原来是 dur = clampf(距离 / 速度, 下限, 上限) 固定时长、出手时就算死 ⇒ 远处一律同一时间到、目标跑开也到点就中。
func proj_seek(pr: Dictionary, tgt: Dictionary, delta: float) -> float:
	var p: Vector2 = pr["p2"]
	var to2: Vector2 = tgt["pos"]
	var d: float = DetMath.dist(p, to2)
	var step: float = float(pr["spd"]) * delta
	var reach: float = float(tgt.get("col_r", 20.0))
	if d - reach <= step:
		return 1.0
	pr["p2"] = p + (to2 - p) * (step / d)
	var flown: float = float(pr.get("_flown", 0.0)) + step
	pr["_flown"] = flown
	return clampf(flown / (flown + d - step - reach), 0.0, 0.999)

func _fire_trainer_rock(u: Dictionary, tgt: Dictionary, ms_onhit: bool = false) -> void:
	var p = Sprite3D.new()
	var rp = "res://assets/sprites/vfx/lava-rock.png"
	if ResourceLoader.exists(rp):
		p.texture = load(rp)
		p.pixel_size = (26.0 * battle.WS) / float(maxi(1, p.texture.get_height()))
	else:
		p.texture = VfxTex._make_bolt_texture(Color("#b9b3a6"))
		p.pixel_size = 0.02
	p.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	p.shaded = false
	p.transparent = true
	p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var start2d: Vector2 = u["pos"]
	var world_from = battle._world_pos(start2d, 1.1)   # 从胸口高度出手
	p.position = world_from
	battle._world.add_child(p)
	var dist: float = DetMath.dist(start2d, tgt["pos"])
	_push_proj({
		"node": p, "from": world_from, "tgt": tgt, "dmg": 1, "col": Color("#d9d2c4"),   # ★伤害写死 1(象征性): 不走 _resolve_dmg 是有意的 —— 吃了护甲也还是 1(maxi(1,…) 兜底)
		"src": u, "t": 0.0, "spd": 650.0, "basic_onhit": false,
		"arc": clampf(dist * 0.010, 0.8, 3.2),    # ★抛物线拱高(用户2026-07-23:「弹道是抛物线的」): 远则拱高
		"dtype": "physical", "spin": true, "ms_onhit": ms_onhit,
	})


## ★魔法石(被动·用户2026-07-23): 大师普攻命中→附带 2% 目标最大生命 魔法伤害 + 自己 +5% 攻速(可叠·本场结束重置)。
## ★可测纯函数(不依赖演出): 石头是归巢弹→火时即视作命中, 直接结算(数值稳)。攻速叠层是【计数】(_ms_stacks), 换场清零。
## 008 珊瑚刺的弹体。
## ★★2026-09-08 重做: 改前是 `VfxTex._make_coralspike_texture()` **程序生成** +
##   `TEXTURE_FILTER_LINEAR` + `wisp_dir` 手动 basis 自由旋转 —— 实拍是**一团模糊的粉红雾**
##   飞过去, 完全读不出是"刺"(与 001/003/004/007 完全同族的三件病)。
##   ⇒ 换 Blender 烤的 8 向真素材 + NEAREST + **接现成的 `dirsel` 通道**
##     (按飞行角度选方向帧、贴图永不旋转), 不再手抄一份朝向逻辑。
const CORAL_SPIKE_TEX := "res://assets/sprites/vfx/eq008-coralspike.png"
const CORAL_SPIKE_DIRS := 8
const CORAL_SPIKE_PX := 0.040     # 40px 长的刺 x 0.040 = 1.6 米(龟 2.0 米), 是"一根刺"不是"一根柱子"

func _fire_coral_spike(src: Dictionary, tgt: Dictionary, si: int) -> void:   # 珊瑚尖刺弹→最远敌(dirsel 选帧不旋转)·命中(arrival)物理+%maxHP魔法+珊瑚碎裂
	if tgt == null: return
	if battle._coralspike_tex == null: battle._coralspike_tex = load(CORAL_SPIKE_TEX)
	var start2d: Vector2 = src["pos"]
	var p = Sprite3D.new()
	p.texture = battle._coralspike_tex
	p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	p.billboard = BaseMaterial3D.BILLBOARD_ENABLED    # 正对相机, 方向靠选帧
	p.shaded = false; p.transparent = true
	p.pixel_size = CORAL_SPIKE_PX
	p.frame = 0
	p.hframes = CORAL_SPIKE_DIRS; p.vframes = 1       # ★改 hframes 前先归零(setter 会校验当前 frame)
	p.position = battle._world_pos(start2d, 1.0)
	battle._world.add_child(p)
	_push_proj({
		"node": p, "from": battle._world_pos(start2d, 1.0), "tgt": tgt, "dmg": 0, "col": Color(1.0, 0.5, 0.36),
		"src": src, "t": 0.0, "spd": 900.0,
		"coral_spike": true, "dirsel": true, "co_si": si,
	})

## 赌神普攻: 飞牌从手上那张牌的位置出手(用户 11-10「它什么动作到哪一帧的时候，它手上的牌才发出去」)。
## 普攻帧条第 4 帧 = 命中帧(伤害结算 = 飞牌生成那一刻)手臂甩直; 原来飞牌从胸口中心出、手上的牌第 7 帧才消失
##   ⇒ 0.3 秒里一张在手上一张在飞。帧条第 4~6 帧已去掉手上的牌(tools/oneoff/gambler_1110), 这里把起点挪到那张牌原来的中心:
##   art 坐标 (38.5, 88.5), 本体中心 art x 73、脚底线 art y 124(build_turtle_seq.py 布局; 精灵原点 = 脚底线、水平中心),
##   1 art 像素 = 精灵 pixel_size; 精灵是竖直公告板(局部 x/y = 镜头右/上)。
##   多重打击连上的那一发播「反手补牌」段(AttackRhythm.own_rows_of), 第 5 帧反手甩出, 张开的手掌在 art (36, 81)。
## 只改画面: 伤害在飞行时长(按 sim 坐标算)走完时结算, 起点只决定弹体从哪儿插值过去(RULES_VER 不动)。
const GAMBLER_CARD_ART := {   # 帧条文件名 → 出手点(art 坐标)
	"attack.png": Vector2(38.5, 88.5),
	"multi.png": Vector2(36.0, 81.0),
}
const GAMBLER_ART_CX := 73.0
const GAMBLER_ART_FEET := 124.0
const GAMBLER_CARD_HAND_SCALE := 0.3   # 出手时的大小(手上那张约 0.2 米, 飞牌 0.9 米)
const GAMBLER_CARD_GROW_SEC := 0.12    # 这么久展开到正常大小

func _gambler_card_from(u: Dictionary, fallback: Vector3) -> Vector3:
	var spr = u.get("sprite", null)
	if not is_instance_valid(spr) or not (spr is Sprite3D) or battle._cam == null or str(u.get("anim_action", "")) != "attack":
		return fallback
	var sd: Dictionary = u.get("anim_sd", {})
	var tex = sd.get("tex", null)
	var art = GAMBLER_CARD_ART.get(tex.resource_path.get_file() if tex is Texture2D else "", null)
	if art == null:
		return fallback
	if AttackHits.frame_of(sd, float(u.get("anim_t", 0.0))) < int(u.get("_atk_hit_frame", 1)) - 1:
		return fallback   # 追打等没有前摇的出手: 动作刚从第 0 帧开播, 手还没甩出去
	var s: Sprite3D = spr
	var cb: Basis = battle._vfx.cam_basis()
	var lx: float = ((art as Vector2).x - GAMBLER_ART_CX) * (-1.0 if s.flip_h else 1.0) * s.pixel_size * s.scale.x
	var ly: float = (GAMBLER_ART_FEET - (art as Vector2).y) * s.pixel_size * s.scale.y
	return s.global_position + cb.x.normalized() * lx + cb.y.normalized() * ly

func _fire_bolt_from(src, tgt: Dictionary, dmg: int, col: Color, from = null, basic_onhit: bool = false) -> void:
	var start2d: Vector2 = from if from != null else (src["pos"] if src != null else tgt["pos"])
	var p = Sprite3D.new()
	var oriented = false
	var card_spin = false
	var th_bolt := false
	var rs_bolt := false
	if src is Dictionary and str(src.get("id", "")) == "two_head" and not bool(src.get("melee", false)):   # 变脸龟远程: 灵能弹(弹头朝前·2026-10-20)
		var _ths: Sprite3D = battle._two_head_sys.vfx.sprite(TwoHeadVfx.BOLT, false)
		if _ths != null:
			p.free()
			p = _ths
			oriented = true
			th_bolt = true
	if not th_bolt and src is Dictionary and str(src.get("minion_role", "")) == "reserve":   # 援军小将: 专属普攻气弹(弹头朝前·2026-10-29)
		var _rss: Sprite3D = battle._reserve_sys.shot_sprite()
		if _rss != null:
			p.free()
			p = _rss
			oriented = true
			rs_bolt = true
	if th_bolt or rs_bolt:
		pass
	elif src is Dictionary and (str(src.get("id", "")) == "_summon_skel_mage" or str(src.get("id", "")) == "_summon_skel_priest"):
		## 123 亡者之书骷髅的远程普攻(11-25): 法师 = 紫色暗影弹带小骷髅头, 祭司 = 青色鬼火光(各自一张循环表取第 0 帧; pack_magic_art.py)
		var _sk: bool = str(src["id"]) == "_summon_skel_mage"
		p.texture = load("res://assets/sprites/vfx/magic-skelm-bolt.png" if _sk else "res://assets/sprites/vfx/magic-skelp-bolt.png")
		p.hframes = 8
		p.frame = 0
		p.pixel_size = ((34.0 if _sk else 30.0) * battle.WS) / (30.0 if _sk else 26.0)
		p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	elif src is Dictionary and str(src.get("id", "")) == "gambler":   # 赌神: 甩旋转扑克牌(黑桃A)
		p.texture = load("res://assets/sprites/vfx/gambler-card.png")
		p.pixel_size = 0.9 / 54.0   # ~0.9m 高扑克牌
		p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		card_spin = true
	elif src is Dictionary and str(src.get("id", "")) == "space":   # 星际: 星形星光弹(紫白星星·2026-07-15)
		p.texture = VfxTex._make_star_texture()
		p.pixel_size = 0.016
		p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST   # ★像素贴图: LINEAR 会把它糊成渐变(spec 阶段 4 第一条)
		p.modulate = Color(0.9, 0.8, 1.0)
	elif src is Dictionary and str(src.get("id", "")) == "crystal":   # 水晶: 射冰蓝碎晶(尖端朝前·2026-07-15)
		p.texture = load("res://assets/sprites/vfx/crystal-shard.png")
		p.pixel_size = (30.0 * battle.WS) / float(maxi(1, p.texture.get_height()))
		p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		oriented = true
	elif src is Dictionary and str(src.get("id", "")) == "hunter":   # 猎人: 射箭矢(4帧·点先行贴XZ转向行进方向·接现有hunter-arrow素材)
		p.texture = load("res://assets/sprites/vfx/hunter-arrow.png")
		p.hframes = 4; p.frame = 0
		p.pixel_size = (72.0 * battle.WS) / 128.0   # 箭512×128 4帧·每帧128 → ~1.7m箭
		p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		oriented = true
	elif src is Dictionary and battle._PROJ_WAVE.get(str(src.get("id", "")), false):
		p.texture = VfxTex._make_wave_texture(col)
		p.pixel_size = 0.045   # 尖尖波 52×20 → ~2.3×0.9m
		p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST   # ★像素贴图: LINEAR 会把它糊成渐变(spec 阶段 4 第一条)
		oriented = true        # 尖尖波有朝向→贴XZ绕Y转向行进方向(否则billboard永远面镜头指右, 斜射/上下射方向错)
	else:
		p.texture = VfxTex._make_bolt_texture(col)
		p.pixel_size = 0.014
	if oriented:
		p.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		p.axis = Vector3.AXIS_Y
	elif card_spin:
		p.billboard = BaseMaterial3D.BILLBOARD_DISABLED   # 手动: 面向相机+滚转(旋转扑克牌)
	else:
		p.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	p.shaded = false
	p.transparent = true
	var world_from = battle._world_pos(start2d, 1.0)   # 从胸口高度出
	if from == null and src is Dictionary and str(src.get("minion_role", "")) == "back" and not bool(src.get("is_elite", false)):   # 11-11 海螺炮手: 从炮口出
		var _md: Vector2 = DetMath.norm((tgt["pos"] as Vector2) - (src["pos"] as Vector2)) if DetMath.vlen((tgt["pos"] as Vector2) - (src["pos"] as Vector2)) > 1.0 else Vector2.LEFT
		world_from = battle._world_pos((src["pos"] as Vector2) + _md * HidingSystem.RANGED_MUZZLE_FWD, HidingSystem.RANGED_MUZZLE_UP)
	var card_hand := false
	if card_spin and from == null:
		var hand: Vector3 = _gambler_card_from(src, world_from)
		card_hand = hand != world_from
		world_from = hand
		if card_hand:
			p.scale = Vector3.ONE * GAMBLER_CARD_HAND_SCALE
	p.position = world_from
	battle._world.add_child(p)
	var pspd: float = 430.0 if card_spin else 700.0   # 扑克牌弹道放慢看清(用户2026-07-14)
	var _stt: int = 0
	if basic_onhit and src is Dictionary and str(src.get("id", "")) == "space" and float(src.get("star_energy", 0.0)) > 0.0:
		_stt = int(float(src["star_energy"]) * StarSystem.ENERGY_TRUE_PCT)   # 星能追加真伤=12%当前星能(用户2026-07-16: 30%→12%)·打包进普攻弹道命中才结算
	_push_proj({
		"node": p, "from": world_from, "tgt": tgt, "dmg": dmg, "col": col,
		"src": src, "t": 0.0, "spd": pspd, "basic_onhit": basic_onhit, "star_true": _stt,
		"ls": DaggerSynergySystem.extra_ls(src) if basic_onhit else 0.0,   # 匕首【刺杀】强化击的额外吸血随弹道带到命中
		## 多重打击连出来的那一发(出手这一刻 _chained_atk 指的就是这一发; 命中时它早被下一发的掷骰改写)⇒ 记在弹道上, 命中时装备效果按 50%
		"multi_fx": GamblerSystem.MULTI_FX if (basic_onhit and src is Dictionary and bool(src.get("_chained_atk", false))) else 1.0,
		"oriented": oriented, "card_spin": card_spin, "card_hand": card_hand, "dtype": battle._last_dmg_type,
	})
	if th_bolt:
		battle._projectiles[battle._projectiles.size() - 1]["th_bolt"] = true   # 命中时播变脸龟灵能弹的命中特效

# 幽灵普攻·幽魂弹道(专属ghost-wisp): 携物理+真实, 命中同发红白两数字(修不同时跳)+灵体怨气
func _fire_ghost_wisp(u: Dictionary, tgt: Dictionary) -> void:
	var atk: float = u["atk"]
	var start2d: Vector2 = u["pos"]
	var p = Sprite3D.new()
	p.texture = load("res://assets/sprites/vfx/ghost-wisp.png")
	p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	p.billboard = BaseMaterial3D.BILLBOARD_DISABLED   # 定向弹道(不billboard·锥尖领着飞·用户2026-07-11「方向不对」)
	p.shaded = false; p.transparent = true
	p.modulate = Color(0.75, 1.0, 0.88, 0.95)
	p.pixel_size = (52.0 * battle.WS) / 64.0
	var world_from = battle._world_pos(start2d, 1.0)
	p.position = world_from
	battle._world.add_child(p)
	_push_proj({
		"node": p, "from": world_from, "tgt": tgt, "src": u, "t": 0.0,
		"spd": 620.0,
		"ghost_touch": true, "gt_phys": GhostSystem.BASIC_PHYS * atk, "gt_true": GhostSystem.BASIC_TRUE * atk,   # ★读常量(10-16): 原写死 0.4 / 0.9, 文案引用的常量只被一张不生效的表读
		 "basic_onhit": true, "wisp_dir": true,
	})

## 战斗场还在不在树上。
##
## ★由来(2026-08-22): smoke 间歇刷 `Condition "!is_inside_tree()" is true. Returning: Transform3D()`。
##   根因不是触手 —— 是**弹道每帧读相机朝向**(旋转扑克牌/手里剑要 `battle._vfx.cam_basis()`)。
##   战斗场被硬释放时相机先离树, 而 `_step_projectiles` 还会再跑一帧 ⇒ 引擎报错。
##   ⚠ 我第一版猜是触手, 给 `tentacle_vfx.tick` 加了守卫, 那一轮门禁碰巧全绿 ——
##     **那是运气不是修好了**(下一轮又红)。真正的读点靠 `grep global_transform` 数出来:
##     ballistics 9 处、主场景 7 处, 全是 `battle._cam.` 那一族。
func _scene_live() -> bool:
	return battle._world != null and is_instance_valid(battle._world) and battle._world.is_inside_tree() 		and battle._cam != null and is_instance_valid(battle._cam) and battle._cam.is_inside_tree()


func _step_projectiles(delta: float) -> void:
	if not _scene_live():
		return
	var ts_on: bool = not battle._timestop._ts_active.is_empty()
	var keep: Array = []
	var _tl0: Array = battle._equip_sys.tally.capture()   # ④ 每发弹切到它发射时的装备上下文, 循环完还原
	for pr in battle._projectiles:
		battle._equip_sys.tally.use(pr.get("_tl", null))
		battle._audio_sys.skill_ctx = str(pr.get("_sk", "")); battle._audio_sys.skill_ctx_src = pr.get("src")   # 技能章切到这发弹道发射时的
		## ★2026-09-06 从 `Sprite3D` 放宽到 `Node3D`：001 飞斩剑气改成 LoL 式束身后
		##   是 `MeshInstance3D`(quad + 滚动 shader)，不再是 Sprite3D。
		##   本循环里用到的全是 `Node3D` 的东西(position / global_transform / queue_free)，
		##   只有少数分支要 Sprite3D 的属性(frame/flip_h)，那几处各自就地转型。
		var node: Node3D = pr["node"]
		if not is_instance_valid(node):
			continue
		if ts_on and not battle._arr_has_unit(battle._timestop._ts_active, pr.get("src")):   # 同7595: Array.has对单位字典是深比较, 改引用比较
			keep.append(pr); continue   # 时停: 非active携带者的弹道悬空定格(不推进)
		pr["t"] += delta
		if pr.get("homing_arc", false):   # 猎人狩猎弹幕: 慢速抛物线追踪箭(自处理移动/命中/朝向)
			## 龟壳复制期射出的追踪箭(猎人弹幕): 命中在这条分支里结算, 不走下面 frac >= 1 那段 ⇒ 这里单独还原
			var _hcp: Array = battle._shell_sys.ctx_enter(pr["_copy"]) if pr.get("_copy") is Array else []
			var _hkeep: bool = _step_homing_arrow(pr, node, delta)
			if not _hcp.is_empty():
				battle._shell_sys.ctx_exit(pr["_copy"], _hcp)
			if _hkeep:
				keep.append(pr)
			continue
		var tgt: Dictionary = pr["tgt"]
		if battle._equip_sys._mask_sys.ow.block(pr.get("src"), tgt, "projectile"):
			node.queue_free()
			continue   # 136 千面: 飞行中目标(或射手)被拽到另一个世界 ⇒ 这一发作废, 不追过去
		var to = battle._world_pos(tgt["pos"], 1.0)
		var frac: float = proj_seek(pr, tgt, delta) if pr.has("spd") else clampf(pr["t"] / pr["dur"], 0.0, 1.0)
		node.position = pr["from"].lerp(to, frac)
		if pr.has("spin_frames") and node is Sprite3D:
			(node as Sprite3D).frame = int(float(pr["t"]) * SPIN_FPS) % int(pr["spin_frames"])

		## ══════════════════════════════════════════════════════════════
		##  ★★★像素风弹体的两件事(2026-09-06, 001 飞斩剑气重做时加的通用件)
		## ══════════════════════════════════════════════════════════════
		## 用户「我要完全对齐 lol 的」「不要考虑成本，不可以省事」。
		## LoL 的**意图**要搬(弹体一直在动 / 拖尾跟速度走 / 五段分离)，
		## 它的**手段**不能搬(3D mesh + 滚动 UV) —— 像素风里那样会把像素拉成长方形。
		##
		## ① `dirsel`: **按飞行角度选方向帧，贴图永不旋转**。
		##    旋转会让像素落在非网格位置 ⇒ 边缘锯齿、飞行中抖动。
		##    全仓此前所有弹体都靠 `wisp_dir` 旋转贴图，这是第一个不旋转的。
		## ★格数由贴图自己的 `hframes` 决定, 不写死 —— 001 一开始做成 8 方向, 实测发现
		##   【8 格里只有 1 格被用过】(探针量飞行全程 di 恒 0), 而另外 7 格贡献了全部素材缺陷,
		##   改成 4 方向(见 tools/assetgen/build_dir_sheet.py 头注)。写死格数的话这里就得跟着改两处。
		if pr.get("dirsel", false) and node is Sprite3D and battle._cam != null:
			var spd: Sprite3D = node as Sprite3D
			var nd: int = maxi(1, int(spd.hframes))
			## ★方向由【整条航线】(from→to)算, 不由"当前位置→目标"算: 后者在快命中时
			##   delta 缩到几个像素, 2.5D 相机的俯角会让 y 分量占主导, 下标有末段翻格的风险。
			##   航线是常量, 全程只有一个下标。
			## ★★这是**防御性**改动, 不是修了一个已复现的 bug —— 说清楚免得下一个人误会:
			##   我看实拍觉得"t=3.10 竖的、t=3.30 变横的", 量下来两帧轴向 179.3 vs 179.6(差 0.3°),
			##   **根本没翻**; 3.30 那个横着的东西是【拖尾残影】不是弹体。
			##   (同一天第三次"目视报了个不存在的 bug"。判断朝向一律先量再说。)
			var a2: Vector2 = battle._cam.unproject_position(to) 				- battle._cam.unproject_position(pr["from"] if pr.has("from") else node.global_position)
			if DetMath.vlen(a2) > 0.5:
				## 屏幕空间角度 → 方向下标。-a2.y 是因为屏幕 Y 向下。
				var ang: float = DetMath.datan2(-a2.y, a2.x)
				var di: int = int(round(ang / (TAU / float(nd)))) % nd
				if di < 0: di += nd
				spd.frame = int(float(pr["t"]) * 14.0) % int(spd.vframes) * nd + di
		## ② `afterimage`: 每隔 N 秒留一个当前帧的半透明副本, **原地淡出**。
		##    这就是"拖尾"—— 数量跟飞行速度走(飞得快 ⇒ 同样时间跨的距离长 ⇒ 残影铺得开),
		##    所以**绝不能把拖尾画进贴图**(画死了就是"飞快飞慢都那么长")。
		if pr.has("afterimage") and node is Sprite3D:
			pr["_ai_t"] = float(pr.get("_ai_t", 0.0)) + delta
			if float(pr["_ai_t"]) >= float(pr["afterimage"]) and frac < 0.94:
				pr["_ai_t"] = 0.0
				_spawn_afterimage(node as Sprite3D, float(pr.get("ai_life", 0.20)))
		if pr.has("arc"):
			node.position.y += float(pr["arc"]) * DetMath.dsin(PI * frac)   # 抛物线拱起(火球等)
		if pr.get("oriented", false):                              # 尖尖波: 绕Y转向行进方向(尖端领着飞)
			var d3: Vector3 = to - node.position
			if d3.length() > 0.05:
				node.rotation.y = -DetMath.datan2(d3.z, d3.x)
		if pr.get("wisp_dir", false) and battle._cam != null:            # 幽魂弹: 正对镜头+屏幕roll→火苗尖指向目标屏幕方向(用户2026-07-11)
			var ss2: Vector2 = battle._cam.unproject_position(node.global_position)
			var st2: Vector2 = battle._cam.unproject_position(to)
			var sd2: Vector2 = st2 - ss2
			if DetMath.vlen(sd2) > 1.0:
				var roll2: float = DetMath.datan2(-sd2.y, sd2.x) - PI / 2.0 + float(pr.get("wisp_off", 0.0))   # wisp_off: 纹理朝前方向修正(默认+Y; 横向贴图=+X 传 PI/2)
				var wtf2: Transform3D = node.global_transform
				wtf2.basis = battle._vfx.cam_basis() * Basis(Vector3(0, 0, 1), roll2)
				node.global_transform = wtf2
		if pr.get("card_spin", false) and battle._cam != null:            # 赌神: 面向相机+滚转(旋转扑克牌·复用wisp_dir的相机basis法)
			var ctf: Transform3D = node.global_transform
			ctf.basis = battle._vfx.cam_basis() * Basis(Vector3(0, 0, 1), pr["t"] * 13.0)
			if pr.get("card_hand", false):   # 从手上出手: 先是手上那么大, GROW_SEC 内展开(先快后慢)
				var gk: float = clampf(float(pr["t"]) / GAMBLER_CARD_GROW_SEC, 0.0, 1.0)
				var gs: float = GAMBLER_CARD_HAND_SCALE + (1.0 - GAMBLER_CARD_HAND_SCALE) * (1.0 - (1.0 - gk) * (1.0 - gk))
				ctf.basis = ctf.basis.scaled(Vector3(gs, gs, gs))
			node.global_transform = ctf
		## ★★2026-08-29 改成通用: **只要弹体是多帧贴图就逐帧播**。
		##   原来这个闸只对手里剑开(`shuriken_anim`), 所以猎人的 4 帧箭矢
		##   (`p.hframes = 4` 在 :112)其实**一帧都没动过** —— 挂了帧数却没人推。
		##   用户 2026-08-29:「不要拿图片贴图敷衍我, **我要动画像素特效**」⇒ 这条得是通用的,
		##   否则每加一个动画弹体都要回来开一次闸, 而漏开是静默的(看着就是"贴图不动")。
		##   ★2026-09-06 补 `is Sprite3D` 守卫: 001 改成 LoL 式束身后弹体是 `MeshInstance3D`,
		##     它没有 `hframes` ⇒ 无条件读会每帧刷 `Invalid access to property or key 'hframes'`
		##     (实测一次台子跑出 379 条)。逐帧播只对 Sprite3D 有意义。
		## ★★`dirsel` 的弹体**必须跳过这段**。
		##   这段是给普通弹体做逐帧动画的: 拿 `hframes` 当"动画帧数"取模。
		##   而方向表里 **`hframes` 是"方向数"不是"帧数"** ⇒ 它每秒 18 次在
		##   东→北→西→南 之间循环, **看上去就是剑气在自转**;
		##   而且它在这一行(晚于上面 dirsel 的赋值), 每帧把算好的方向覆盖掉。
		##   用户连问四次「为什么弹道在旋转」, 根因就是这里。
		##   ⇒ 我的探针打在 dirsel 那行, 打出来 di 恒为 0 —— **打的是被覆盖之前的值**,
		##     所以查了很久没查到。逐帧截 400 张图才看见它在横竖之间跳。
		if node is Sprite3D and int((node as Sprite3D).hframes) > 1 and not pr.get("dirsel", false):
			var sp3: Sprite3D = node as Sprite3D
			sp3.frame = int(float(pr["t"]) * float(pr.get("anim_fps", 18.0))) % int(sp3.hframes)
		if frac >= 1.0:
			node.queue_free()
			var _cp: Array = battle._shell_sys.ctx_enter(pr["_copy"]) if pr.get("_copy") is Array else []
			if tgt["alive"]:
				if pr.has("dtype"):
					## ★对账(DMGSENTINEL 才记): drift = 还原【之前】全局的暴击与本弹发射时
					##   掷的不一致 —— 这是病本身的频率, 也是本条门禁的**分母**(它为 0 说明
					##   这一场根本没有跨帧弹道, 断言就是空的)。
					##   applied = 还原【之后】仍不一致 —— 必须恒为 0; 谁把还原删了它就非 0。
					if OS.has_environment("DMGSENTINEL"):
						if bool(pr.get("_crit_rolled", false)) != bool(battle._last_atk_crit):
							_crit_drift += 1
					battle._damage.set_dtype(str(pr["dtype"]), tgt, bool(pr.get("is_crit", false)), bool(pr.get("dtype_resolved", false)))
					if OS.has_environment("DMGSENTINEL"):
						if bool(pr.get("_crit_rolled", false)) != bool(battle._last_atk_crit):
							_crit_applied_wrong += 1   # ★弹道命中: 还原发射时捕获的类型(飞行期全局会被别的伤害覆写→飘字色错·用户2026-07-11)
				if pr.get("fireball", false):   # 抛物线火球045: 落点火爆+魔法伤(蓝字)+灼烧
					battle._damage._apply_damage_from(pr["src"], tgt, battle._resolve_dmg(pr["src"], float(pr["dmg"]), tgt, true), pr["col"], 0.0, false, true)
					if pr.get("fire_burst", 0) > 0:
						battle._damage._apply_dot_stacks(tgt, "burn", int(pr["fire_burst"]), pr["src"])
					_fire_explosion(tgt["pos"])
				elif pr.get("bamboo", false):   # 竹枝箭039: 命中演出照抄竹叶龟强化普攻(用户2026-07-19"特效用竹叶龟同款")
					battle._damage._apply_damage_from(pr["src"], tgt, battle._resolve_dmg(pr["src"], float(pr["dmg"]), tgt, true), pr["col"], 0.0, false, true)
					battle._shake(0.06)
					battle._vfx._impact_particles(tgt["pos"], float(tgt.get("height", 0.0)))   # 命中碎屑迸发
					battle._vfx._flash(tgt, Color(0.5, 1.7, 0.65))                             # 敌绿闪(生长主题)
					battle._bamboo_sys._bamboo_hit_splash(tgt)                                        # 大淡绿命中爆(≈上半身大小)
					var _bsrc: Dictionary = pr["src"]
					var _bgrow: float = float(pr.get("bamboo_grow", 0.0))   # ★不乘HP_MULT: 装备hp已是最终值(见L45规则), 原来乘了→永久成长实发150/210/270=文案50/70/90的3倍
					battle._spawn_bamboo_orb(tgt["pos"], _bsrc, func() -> void:    # 绿球飞回携带者, 落到身上才吸收
						if not _bsrc.get("alive", false):
							return
						## ★读常量不写死: 文案用的是 {C:EquipSystem.BAMBOO_ARROW_MAXHP_PCT%}, 写死 0.06 就是两份
						battle._damage._heal(_bsrc, _bsrc["maxHp"] * EquipSystem.BAMBOO_ARROW_MAXHP_PCT)
						if _bgrow > 0.0:
							_bsrc["maxHp"] += _bgrow; _bsrc["hp"] += _bgrow
							battle._recalc_stats(_bsrc)
						battle._vfx._flash(_bsrc, Color(0.5, 1.7, 0.65)))                      # 吸收瞬间携带者绿闪
				elif pr.get("shuriken_hit", false):   # 手里剑: 物理段(红·减甲)+暴击时真伤段(白·穿甲)→同发跳两数字(飘字系统按类型自动错开行·不合并)
					battle._vfx._cut_x(tgt["pos"], Color(1.0, 0.86, 0.4) if bool(pr.get("is_crit", false)) else Color(0.82, 0.9, 1.0), 120.0)   # 11-05 命中 X 形斩痕(原来伤害走普攻档, 看着和普攻一样)
					battle._last_atk_crit = bool(pr.get("is_crit", false))   # 两段都按暴击显示(大字+暴击图标)
					battle._damage.set_dtype("physical", tgt, null, true)   # ★下一行走 _phys_after_armor = 真算护甲
					battle._damage._apply_damage_from(pr["src"], tgt, battle._phys_after_armor(pr["src"], float(pr["nj_phys"]), tgt), Color("#ff4444"), 0.0, false, false, false, false, false, true)   # 物理段(红·basic=普攻)
					if float(pr.get("nj_true", 0.0)) >= 1.0 and tgt.get("alive", false):
						battle._last_atk_crit = bool(pr.get("is_crit", false))   # 物理段hook可能改写→真伤段前重置
						battle._damage._apply_damage_from(pr["src"], tgt, int(round(float(pr["nj_true"]))), Color("#ffffff"), 0.0, true, false, true, false, false, true)   # 真伤段(白·pre_crit=已含暴击不再二次掷·basic=普攻)
				elif pr.get("ghost_touch", false):   # 幽魂触碰: 物理(红·减甲)+真实(白·穿甲) 命中同发跳两数字
					battle._damage.set_dtype("physical", tgt, null, true)   # ★下一行走 _phys_after_armor = 真算护甲
					battle._damage._apply_damage_from(pr["src"], tgt, battle._phys_after_armor(pr["src"], float(pr["gt_phys"]), tgt), Color("#ff4444"), 0.0, false, false, false, false, false, true)
					if tgt.get("alive", false):
						battle._damage._apply_damage_from(pr["src"], tgt, int(round(float(pr["gt_true"]))), Color("#ffffff"), 0.0, true, false, false, false, false, true)
					battle._ghost_sys._ghost_touch_hit(tgt["pos"])
				elif pr.get("eq_bolt", false):   # 装备弹道(弩矢/飞镖等): 记为装备物理伤, 命中溅火花
					battle._damage._apply_damage_from(pr["src"], tgt, pr["dmg"], pr["col"], float(pr.get("eq_ls", 0.0)), false, true)
					if pr.get("eq_bleed", 0) > 0:
						battle._damage._apply_dot_stacks(tgt, "bleed", int(pr["eq_bleed"]), pr["src"])
					battle._vfx._hit_spark(tgt)
				elif pr.get("flyslash", false):   # 木制长剑001飞斩: 命中才结算装备物理伤(红字)
					battle._damage._apply_damage_from(pr["src"], tgt, pr["dmg"], Color("#ff4444"), 0.0, false, true)
					## ★2026-09-06: 命中原来【只有伤害数字 + 一条程序生成的斩弧】。
					##   LoL 式五段结构里 ⑤impact 是独立的一次性特效，锚在命中点 ——
					##   现在接上真素材(`eq001-flyslash-impact.png` 8 帧)。
					battle._vfx.flyslash_impact(tgt["pos"], pr["col"])
				elif pr.get("venom_fang", false):   # 暴君之牙004毒牙: 命中魔法伤(紫)+毒液飞溅+回复携带者100%造成伤害
					var vd: int = battle._resolve_dmg(pr["src"], float(pr.get("fang_base", 0.0)), tgt, true)
					battle._damage._apply_damage_from(pr["src"], tgt, vd, Color("#c96bff"), 0.0, false, true)
					battle._venom_splat(tgt["pos"])
					if pr["src"].get("alive", false):
						battle._damage._heal(pr["src"], float(vd) * EquipSystem.FANG_LIFESTEAL)   # 回复100%造成的伤害值
				elif pr.get("coral_spike", false):   # 珊瑚刺008: 命中→物理(红)+ %maxHP魔法(蓝·走魔抗·修原raw白字真伤)+珊瑚碎裂
					var cs: int = int(pr.get("co_si", 2))
					battle._damage._apply_damage_from(pr["src"], tgt, battle._atk_dmg(pr["src"], [1.0, 1.2, 1.5][cs], tgt), Color("#ff4444"), 0.0, false, true)
					battle._damage._apply_damage_from(pr["src"], tgt, battle._resolve_dmg(pr["src"], float(tgt["maxHp"]) * [0.08, 0.12, 0.18][cs], tgt, true), Color("#bfe9ff"), 0.0, false, true)
					battle._vfx.coral_burst(tgt["pos"])
				elif pr.get("drone_shot", false):   # 赛博浮游炮弹: 命中→本弹触发的装备充能/叠层减半(只减浮游炮触发·本体不减·用户2026-07-19)
					battle._equip_sys._eq_drone_halve = true
					battle._damage._apply_damage_from(pr["src"], tgt, pr["dmg"], pr["col"], 0.0, false)
					battle._equip_sys._eq_drone_halve = false
				elif pr["src"] != null:
					## 多重打击那一发: 伤害照满, 命中时的装备钩子按 50%(battle_damage._post_hit_hooks 读)。★只在那一发写、用完删键 ——
					##   平常的弹道一个字段都不碰(训龟大师哨兵 verify_trainer_untouchable 盯着它的每个字段; 11-11 CI 第 7 片抓到)
					var _mfh: float = float(pr.get("multi_fx", 1.0))
					if _mfh < 1.0: pr["src"]["_multi_fx_hit"] = _mfh
					battle._damage._apply_damage_from(pr["src"], tgt, pr["dmg"], pr["col"], float(pr.get("ls", 0.0)), pr.get("raw", false), false, false, false, false, pr.get("basic_onhit", false))   # raw=手里剑暴击转真伤等; basic 随弹道标
					if _mfh < 1.0: (pr["src"] as Dictionary).erase("_multi_fx_hit")
				else:
					battle._damage._apply_damage(tgt, pr["dmg"], pr["col"])
				battle._vfx._flash(tgt)
				if pr.get("th_bolt", false):
					battle._two_head_sys.vfx.bolt_hit(tgt)
				if pr.get("basic_onhit", false) and pr["src"] != null:
					battle._on_basic_hit(pr["src"], tgt)   # 远程普攻附带(审判等)弹道命中时触发→与裁决同帧跳数字
				if pr.get("freeze_on_hit", 0.0) > 0.0:
					battle._freeze(tgt, pr["freeze_on_hit"])   # 冰封: 弹道命中→冻结
				if pr.get("coin_true", 0) > 0 and tgt.get("alive", false):   # ★10-11: 物理段打死目标后不再打尸体(同处 ms_onhit/star_true 都有这道闸)
					battle._damage._apply_damage_from(pr["src"], tgt, int(pr["coin_true"]), Color("#fff0a0"), 0.0, true)   # 金币真实那半
				if pr.get("ms_onhit", false) and pr["src"] != null and tgt.get("alive", false):
					battle._trainer_sys._trainer_magicstone_onhit(pr["src"], tgt)   # 魔法石那段: 与物理【同帧】跳字
				if pr.get("star_true", 0) > 0 and tgt.get("alive", false):
					battle._damage._apply_damage_from(pr["src"], tgt, int(pr["star_true"]), Color("#ffffff"), 0.0, true)   # 星能追加真伤(白字·附普攻命中同帧·用户2026-07-16)
			if not _cp.is_empty():
				battle._shell_sys.ctx_exit(pr["_copy"], _cp)
			continue
		keep.append(pr)
	battle._equip_sys.tally.pop(_tl0)
	battle._audio_sys.skill_ctx = ""; battle._audio_sys.skill_ctx_src = null
	battle._projectiles = keep
	_step_flights(delta)

# 依次射出的子弹: 每帧减 delay, 到点 call 回调(回调内部再选目标+射线+伤害, 死亡守卫在回调里判)
# 依次射出的子弹: 每帧减 delay, 到点 call 回调(回调内部再选目标+射线+伤害, 死亡守卫在回调里判)
func _step_pending_shots(delta: float) -> void:
	if not _scene_live():
		return
	var ts_on: bool = not battle._timestop._ts_active.is_empty()
	var _tl0: Array = battle._equip_sys.tally.capture()   # ④ 到点的条目切回它入队时的装备上下文(盖章见 EquipTally._flush), 循环完还原
	for i in range(battle._pending_shots.size() - 1, -1, -1):
		var s: Dictionary = battle._pending_shots[i]
		if ts_on and not battle._arr_has_unit(battle._timestop._ts_active, s.get("src")):   # is_same引用比较(Array.has对字典是深比较=053卡死同族; 上轮扫雷因它不是裸标识符而漏网)
			continue   # 时停: 非active携带者的依次射击冻结
		## ★蓄力打断(2026-10-16 第二批龟核查): 技能的「蓄力 X 秒后出手」原来到点无条件结算 ⇒ 被晕住、被击飞、甚至死了照样开炮。
		##   条目带 "cc"(一个共享 Dictionary 当组标记)= 这是施法者自己的后续动作; 等待期间施法者被打断就取消,
		##   同组后续段一并取消。只认敌方施加的控制(眩晕 / 击飞)与死亡 —— 不认 channel_until(那是施法者给自己上的定身)。
		if s.has("cc"):
			var cg: Dictionary = s["cc"]
			var cs = s.get("src")
			if bool(cg.get("cancelled", false)) or not (cs is Dictionary) or not cs.get("alive", false) or battle._t < float(cs.get("stun_until", 0.0)) or cs.get("airborne", false):
				cg["cancelled"] = true
				battle._pending_shots.remove_at(i)
				_ps_cc_cancel += 1
				continue
		s["delay"] = float(s["delay"]) - delta
		if float(s["delay"]) <= 0.0:
			battle._pending_shots.remove_at(i)
			var fn = s["fn"]
			if fn is Callable and fn.is_valid():
				battle._equip_sys.tally.use(s.get("_tl", null))
				battle._audio_sys.skill_ctx = str(s.get("_sk", "")); battle._audio_sys.skill_ctx_src = s.get("src")   # 技能章切到这一段入队时的
				if s.get("_copy") is Array:   # 龟壳复制出来的技能的延后段: 照样按 60% 结算(ShellSystem.ctx_*; 不带 src 的也算)
					var _cp: Array = battle._shell_sys.ctx_enter(s["_copy"])
					fn.call()
					battle._shell_sys.ctx_exit(s["_copy"], _cp)
				else:
					fn.call()
				battle._equip_sys.tally.use(_tl0)
				battle._audio_sys.skill_ctx = ""; battle._audio_sys.skill_ctx_src = null
			else:
				## 静默丢弃点(探针·2026-08-22): 回调失效 ⇒ 演出照演、结算永不发生。
				_ps_drop_invalid += 1
	battle._equip_sys.tally.pop(_tl0)

# 排队 count 发子弹, 每发间隔 interval 秒, 逐发 call fn (fn 内部自选目标, 支持死亡守卫)
## 弹丸(霰弹类)直线弹(11-25): 与 fire_skillshot 同一套每步碰撞 —— 按 speed 沿 dir 飞, 碰到第一个敌人才结算并消失, 飞满 rng 就没了。
##   原来是出手那一刻就定好每颗打谁、伤害当场落(海盗霰弹)或按固定时长落(053), 画面上弹丸还在飞(用户「肯定是有飞行速度的呀」)。
##   弹体是程序生成的弹珠贴图(没有贴图路径) ⇒ 自己建好节点交给 fire_skillshot。
func fire_pellet(src: Dictionary, dir: Vector2, rng: float, speed: float, half_w: float, col: Color, on_hit: Callable) -> void:
	var sp: Sprite3D = null
	if battle._world != null:
		if battle._pellet_tex == null: battle._pellet_tex = VfxTex._make_pellet_texture()
		sp = Sprite3D.new()
		sp.texture = battle._pellet_tex
		sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sp.modulate = col
		sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		sp.shaded = false; sp.transparent = true
		sp.pixel_size = 0.02
		sp.position = battle._world_pos(src["pos"], 1.0)
		battle._world.add_child(sp)
		var tw: Tween = battle._reg_tween()   # 兜底(同 _skillshot_sprite): 满程时长后无论如何收掉
		tw.bind_node(sp)
		tw.tween_interval(rng / maxf(1.0, speed) + 0.3)
		tw.tween_callback(sp.queue_free)
	fire_skillshot(src, dir, rng, speed, half_w, "", 0.0, on_hit, null, 0.0, sp)


# 装备弹道(弩矢/飞镖等真实贴图投射物): 朝向随飞行方向(2.5D近似 z-roll), 命中记装备物理伤. eq_bleed=命中附加流血层
func _fire_venom_fang(src: Dictionary, tgt: Dictionary, base: float) -> void:
	## 毒牙弹(004 暴君之牙): 飞向目标, 命中(arrival)结算魔法伤 + 毒液飞溅 + 回复。
	## ★2026-09-07 重做 —— 改造前三个毛病与 001 改造前一模一样(实拍确认):
	##   ① 贴图是 `VfxTex._make_venomfang_texture()` 程序生成的软条
	##   ② `TEXTURE_FILTER_LINEAR` ⇒ 糊成一条紫光带, 读起来像激光不像獠牙
	##   ③ `wisp_dir` 旋转贴图 ⇒ 像素落在非网格位置(像素风不许自由旋转)
	## ⇒ 换真素材 + NEAREST + **按飞行角度选方向帧**(4 格, 牙尖朝向已逐格自证)。
	if tgt == null: return
	if _venomfang_sheet == null:
		_venomfang_sheet = load("res://assets/sprites/vfx/eq004-venomfang-dir4.png")
	if _venomfang_sheet == null: return
	var start2d: Vector2 = src["pos"]
	var p := Sprite3D.new()
	p.texture = _venomfang_sheet
	p.hframes = 4          # 4 个方向(东/北/西/南) —— 不是 4 帧动画
	p.vframes = 1
	p.frame = 0
	p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	p.billboard = BaseMaterial3D.BILLBOARD_ENABLED   # 正对相机, **不旋转** —— 方向靠选帧
	p.shaded = false; p.transparent = true
	p.pixel_size = TARGET_BODY_H_FANG / 32.0         # 与龟同口径
	## ★整体染成旧那版的毒紫 #c96bff —— 硬边与内部明暗层级由素材保留, modulate 只换色相。
	##   用户实拍对比后指出新版"不如之前": 旧的强在**饱和亮紫 + 拖得长**, 素材换硬边不该丢掉这两点。
	p.modulate = Color("#c96bff")
	p.position = battle._world_pos(start2d, 1.0)
	battle._world.add_child(p)
	_push_proj({
		"node": p, "from": battle._world_pos(start2d, 1.0), "tgt": tgt, "dmg": 0, "col": Color("#c96bff"),
		"src": src, "t": 0.0, "spd": 700.0,
		"venom_fang": true, "fang_base": base,
		"afterimage": 0.016,     # 拖尾很密(毒牙飞得快, 要拉出旧版那种"一条带"的速度感)
		"ai_life": 0.34,         # 残影活久一点 ⇒ 尾更长(实测 0.20 只有约 2 个龟身, 旧版跨 3 个)
		"_ai_t": 0.0,
		"dirsel": true,          # 按飞行角度选方向帧(不旋转) —— 见本文件 _step_projectiles
	})

func _fire_ice_shard(src: Dictionary, tgt: Dictionary, dmg: int, freeze_sec: float = 1.5) -> void:   # 冰锥弹道(命中魔伤+冻结; 时长传参·2026-07-28 寒冰改2.5s, 默认值保持旧行为)
	var start2d: Vector2 = src["pos"]
	var p = Sprite3D.new()
	p.texture = VfxTex._make_ice_cone_texture()
	p.pixel_size = 0.04
	p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	p.billboard = BaseMaterial3D.BILLBOARD_DISABLED           # 冰锥有朝向→贴XZ绕Y转向目标(不再永远水平指右/左·斜射方向对·用户2026-07-11)
	p.axis = Vector3.AXIS_Y
	p.shaded = false
	p.transparent = true
	var world_from = battle._world_pos(start2d, 1.0)
	p.position = world_from
	battle._world.add_child(p)
	_push_proj({
		"node": p, "from": world_from, "tgt": tgt, "dmg": dmg, "col": Color("#4dabf7"),
		"src": src, "t": 0.0, "spd": 600.0, "basic_onhit": false, "freeze_on_hit": freeze_sec, "oriented": true, "dtype": battle._last_dmg_type,
	})

func _fire_shuriken(src: Dictionary, tgt: Dictionary, phys_raw: float, true_raw: float, is_crit: bool) -> void:   # 旋转飞镖弹道(4帧自旋): 命中→物理段(红·减甲)+可选真伤段(白·穿甲)·暴击金染
	var start2d: Vector2 = src["pos"]
	var p = Sprite3D.new()
	p.texture = load("res://assets/sprites/vfx/ninja-shuriken.png")
	p.hframes = 4                                              # 512×128 = 4帧忍者飞镖(旋转)
	p.frame = 0
	p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	p.billboard = BaseMaterial3D.BILLBOARD_ENABLED             # 面镜头·靠帧旋转不靠转node
	p.shaded = false; p.transparent = true
	p.modulate = (Color(1.0, 0.86, 0.4, 1.0) if is_crit else Color(1, 1, 1, 1))   # 暴击金染 / 普通原色
	p.pixel_size = (74.0 * battle.WS) / 128.0   # 11-05 58→74(审核片: 贴脸放时飞 0.12 秒, 小飞镖几乎看不见)
	var world_from = battle._world_pos(start2d, 1.0)
	p.position = world_from
	battle._world.add_child(p)
	_push_proj({
		"node": p, "from": world_from, "tgt": tgt, "src": src, "t": 0.0, "spd": 850.0,   # 快镖
		"afterimage": 0.02, "ai_life": 0.16,   # 11-05 残影拖尾(快镖拉出一条速度带)
		"shuriken_hit": true, "shuriken_anim": true,
		"nj_phys": phys_raw, "nj_true": true_raw, "is_crit": is_crit,
	})

func _fire_hunter_arrow(u: Dictionary, tgt: Dictionary, dmg: int) -> void:   # 慢速抛物线追踪箭(箭头随行进角度转·命中才跳白色真伤·处决由中央路径判egg免疫)
	var tex: Texture2D = load("res://assets/sprites/vfx/hunter-arrow.png")
	if tex == null: return
	var fh: int = maxi(1, tex.get_height())
	var p = Sprite3D.new()
	p.texture = tex
	p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	p.hframes = maxi(1, int(tex.get_width() / fh))
	p.frame = 0
	p.billboard = BaseMaterial3D.BILLBOARD_DISABLED   # 手动in-plane roll朝向(箭头随角度)
	p.shaded = false; p.transparent = true
	p.pixel_size = (84.0 * battle.WS) / float(fh)   # 11-05 66→84
	var from2d: Vector2 = u["pos"]
	p.position = battle._world_pos(from2d, 1.2)
	battle._world.add_child(p)
	_push_proj({
		"node": p, "tgt": tgt, "src": u, "dmg": dmg, "col": Color("#ffffff"),
		"t": 0.0, "homing_arc": true, "pos2d": from2d, "h0": 1.2,
		"init_dist": maxf(120.0, DetMath.dist(from2d, tgt["pos"])),
		"arc": 4.6, "raw": true,
	})

## 弹体残影(afterimage) —— 复制当前这一帧，**原地不动**地淡出。
## ★这是像素风做拖尾的正确手段：拖尾长度由「残影间隔 × 飞行速度」自然给出，
##   不是画在贴图里的一条固定长度的尾巴(那样飞快飞慢都一样长 = 穿帮)。
## ★残影不参与任何结算，纯视觉；`_reg_tween` 保证场景释放时一起收掉。
func _spawn_afterimage(src: Sprite3D, life: float = 0.20) -> void:
	## ★`life` 决定拖尾有多长: 残影存活越久, 同一时刻在场的副本越多 ⇒ 尾越长。
	##   默认 0.20(001 剑气用); 毒牙给 0.34 —— 用户实拍指出新版拖尾不如旧版长。
	## ★`_scene_live()` 在**本类**身上, 不在 battle 上 —— 写 `battle._scene_live()` 会每帧刷
	##   "Nonexistent function ... in base Node3D"(实测一次跑 35 条), 而残影静默不出。
	if not _scene_live() or battle._world == null:
		return
	var g := Sprite3D.new()
	g.texture = src.texture
	g.hframes = src.hframes
	g.vframes = src.vframes
	g.frame = src.frame
	g.billboard = src.billboard
	g.axis = src.axis   # 平躺飞行的弹体(115 手里剑, axis = Y)残影也要平躺; 其余弹体默认 Z, 不变
	g.shaded = false
	g.transparent = true
	g.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	g.pixel_size = src.pixel_size
	g.global_transform = src.global_transform
	var c: Color = src.modulate
	g.modulate = Color(c.r, c.g, c.b, 0.42)
	battle._world.add_child(g)
	## ★不能写 `var tw := battle._reg_tween()` —— `battle` 无类型, `:=` 推不出返回类型,
	##   GDScript 会报 Parse Error 让【整个脚本编译失败】⇒ 所有子系统变 Nil,
	##   表现是每帧刷 "Nonexistent function ... in base 'Nil'"(实测一次跑出 8.7 万条),
	##   而真正的 Parse Error 只在日志最上面出现一次, 极易被淹掉。
	var tw: Tween = battle._reg_tween()
	tw.set_parallel(true)
	## ★残影随寿命【收细】—— 不收的话尾巴是一串等大的块, 读成"一坨"而不是"一条带"。
	##   旧版毒牙那条紫光带强在**细而长**, 换硬边素材后要靠这个把"细"补回来。
	tw.tween_property(g, "scale", g.scale * 0.35, life)
	tw.tween_property(g, "modulate:a", 0.0, life)
	tw.chain().tween_callback(g.queue_free)


func _step_homing_arrow(pr: Dictionary, node: Sprite3D, delta: float) -> bool:   # 追踪抛物箭逐帧: 追踪移动+抛物高度+箭头随角度; 命中/目标消失→自销返false, 否则返true续飞
	var tgt = pr.get("tgt", null)
	if tgt == null or not tgt.get("alive", false) or float(pr["t"]) > 3.5:   # 目标没了/超时→箭消失(不乱跳伤害)
		node.queue_free(); return false
	if int(node.hframes) > 1:
		node.frame = int(float(pr["t"]) * 16.0) % int(node.hframes)   # 箭身帧动画
	## 11-05 残影拖尾(审核片: 狩猎弹幕的箭又细又小, 看不出追踪轨迹)。这条弹道自己推进、不走通用的 afterimage 段, 在这里补
	pr["_ai_t"] = float(pr.get("_ai_t", 0.0)) + delta
	if float(pr["_ai_t"]) >= 0.03:
		pr["_ai_t"] = 0.0
		_spawn_afterimage(node, 0.22)
	var cur2d: Vector2 = pr["pos2d"]
	var tp: Vector2 = tgt["pos"]
	var dist: float = DetMath.dist(cur2d, tp)
	if dist <= 30.0:   # 命中
		node.queue_free()
		if pr.get("hunt_exec", false):                            # 被动强化箭: 命中处决(<斩杀线)
			battle._hunter_sys._hunter_exec_arrow_hit(pr["src"], tgt)
		else:
			battle._damage._apply_damage_from(pr["src"], tgt, int(pr["dmg"]), pr["col"], 0.0, true)   # 弹幕: 白色真伤
			battle._vfx._flash(tgt); battle._vfx._hit_spark(tgt)
		return false
	cur2d = DetMath.vmove_toward(cur2d, tp, float(pr.get("spd", battle.HUNTER_ARROW_SPD)) * delta)   # 追踪(向当前目标位置移动·spd可覆写)
	pr["pos2d"] = cur2d
	var progress: float = clampf(1.0 - dist / float(pr["init_dist"]), 0.0, 1.0)
	var h: float = float(pr["h0"]) + float(pr["arc"]) * DetMath.dsin(PI * progress)   # 抛物线高度(升→降)
	var prev_world: Vector3 = node.global_position
	node.position = battle._world_pos(cur2d, h)
	if battle._cam != null:   # 箭头随角度: 屏幕空间速度方向(含上下弧)→in-plane roll(箭尖上扬/下俯)
		var sv: Vector2 = battle._cam.unproject_position(node.global_position) - battle._cam.unproject_position(prev_world)
		if DetMath.vlen(sv) > 0.4:
			var roll: float = DetMath.datan2(-sv.y, sv.x) + float(pr.get("roll_off", 0.0))
			var tf: Transform3D = node.global_transform
			tf.basis = battle._vfx.cam_basis() * Basis(Vector3(0, 0, 1), roll)
			node.global_transform = tf
	return true

func _fire_hunter_exec_arrow(u: Dictionary, tgt: Dictionary) -> void:   # 强化箭(金色·更大·更快·小抛物)→命中处决; 复用homing_arc弹道
	var tex: Texture2D = load("res://assets/sprites/vfx/hunter-arrow.png")
	if tex == null:
		battle._hunter_sys._hunter_exec_arrow_hit(u, tgt); return   # 无素材兜底: 直接处决
	var fh: int = maxi(1, tex.get_height())
	var p = Sprite3D.new()
	p.texture = tex
	p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	p.hframes = maxi(1, int(tex.get_width() / fh))
	p.frame = 0
	p.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	p.shaded = false; p.transparent = true
	p.modulate = Color(1.0, 0.85, 0.32)   # 金色强化箭
	p.pixel_size = (88.0 * battle.WS) / float(fh)   # 更大(强化)
	var from2d: Vector2 = u["pos"]
	p.position = battle._world_pos(from2d, 1.3)
	battle._world.add_child(p)
	battle._gambler_sys._gambler_pop(from2d, float(u.get("height", 0.0)) + 0.6, Color(1.0, 0.86, 0.3, 0.8))   # 金色蓄力枪口光
	_push_proj({
		"node": p, "tgt": tgt, "src": u, "dmg": 0, "col": Color("#ffd700"),
		"t": 0.0, "homing_arc": true, "hunt_exec": true, "pos2d": from2d, "h0": 1.3,
		"init_dist": maxf(120.0, DetMath.dist(from2d, tgt["pos"])),
		"arc": 2.0, "spd": 720.0, "raw": true,   # 更快更直(决绝处决箭)
	})

# 火爆: 落点火色环 + 膨胀火球辉光(火球落地/灼烧爆点)
func _fire_explosion(pos2d: Vector2) -> void:
	battle._skill_ring(pos2d, Color(1.0, 0.5, 0.15, 0.7), 55.0)
	var g = VfxTex._make_fire_glow_tex()
	var sp = Sprite3D.new()
	sp.texture = g
	sp.modulate = Color(1.0, 0.72, 0.32, 0.95)
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sp.shaded = false; sp.transparent = true
	sp.pixel_size = (28.0 * battle.WS) / float(maxi(1, g.get_width()))
	sp.position = battle._world_pos(pos2d, 0.6)
	battle._world.add_child(sp)
	var tw = battle._reg_tween(); tw.set_parallel(true)
	tw.tween_property(sp, "pixel_size", sp.pixel_size * 2.2, 0.3).set_ease(Tween.EASE_OUT)
	tw.tween_property(sp, "modulate:a", 0.0, 0.3)
	tw.chain().tween_callback(sp.queue_free)

# 抛物线火球(珍珠耳环045): 火辉光从 src 抛向 tgt, 落点火爆+灼烧+真伤(橙). burn=灼烧层


## ══════════════════════════════════════════════════════════════════
##  001 木制长剑·飞斩 —— ③ 弹体(travel)
## ══════════════════════════════════════════════════════════════════
## ★2026-09-06 从上帝文件搬过来。判据(CLAUDE.md §5)是【不在 _sim_step 调用链上的不进主文件】,
##   而"发一发弹体"本来就是弹道自己的事: `_push_proj` / 方向选帧 / afterimage 都在本文件。
##   ⇒ 001 的五段现在分居两处: ②发射 ⑤命中在 battle_vfx.gd, ③弹体在这里。
## ── 001 飞斩剑气·五段结构的素材与规格(2026-09-06 重做) ──
## 表布局: 横 4 格 = 方向(E/N/W/S), 纵 4 格 = 4 帧循环。
## ★四格由 1 张基准帧经 **水平镜像 + 90° 旋转** 推出 —— 只有这两种变换对像素无损。
## ★4 不是 8。改的理由与三条实测证据见 tools/assetgen/build_dir_sheet.py 头注
## (8 格里只有 1 格被用过 / 45° 旋转对像素有损 / 第二张基准帧两条路都拿不到)。
const TARGET_BODY_H_FANG := 1.55   # ★2.35 太大: 残影是等大复制, 叠起来是一坨粗块不是一条细带
## ★★不能只换素材不管可读性(2026-09-07 用户实拍:「这个感觉不如之前的射一颗毒牙」)。
##   并排比才看清: 旧的是**一条扫过半个屏幕的亮紫光带**, 新的是贴在龟身上一个几乎看不见的小白点。
##   三因: ①牙本体太小(1.15m) ②**没有拖尾**——旧那条"带"其实就是速度感 ③骨白在深背景上不如亮紫醒目。
##   ⇒ 放大到 2.35m + 密集拖尾(每 25ms 一个残影, 比 001 的 45ms 密, 毒牙飞得快) + 残影染毒紫。
## ★教训: 把糊的软条换成硬边像素素材是对的, 但**"可读性"是另一件事, 不会自己跟过来**。
var _venomfang_sheet: Texture2D = null
const FLYSLASH_DIRS := 4
## ★3 帧不是 5 —— animate_image 返回 5 帧, 后两帧白边散掉(LoL 剖面的 white_ratio 当场不合格),
## 第 5 帧还长出了黑描边。弹体是**循环**播放的, 循环里混一帧不合格的 = 每圈闪一下。
const FLYSLASH_FRAMES := 3
## 本体的像素高度(不是格子高度)。龟立绘按帧高归一到 TARGET_BODY_H, 32 就是"一个贴图像素 = 龟的一个像素"。
const FLYSLASH_ART_PX := 32.0
## ★出生点要偏出携带者身体, 别盖在它脸上。
##   实拍(vfxlab p2eq_001)改造前: 剑气与发射闪光都生在 src["pos"] 正中心, 把龟整个糊住 ——
##   LoL 的剑气是从手上【扫出去】、从角色身侧掠过的, 不是贴在角色脸上。
##   56 = 半个龟身(33) + 一点余量。龟宽实测 66 场地单位
##   (标定法: 两个假人场地间距 140 ↔ 屏幕 93px ⇒ 1px=1.51 单位; 龟 44px = 66 单位)。
const FLYSLASH_SPAWN_OFF := 56.0
var _flyslash_sheet: Texture2D = null          # ③ 弹体: 8 方向 × 4 帧

func fire_flyslash(src: Dictionary, tgt: Dictionary, dmg: int, col: Color) -> void:   # 木制长剑p2eq_001(射程2000): 朝目标飞的剑气(8方向预渲染帧·不旋转)·命中(frac>=1)才结算伤
	if tgt == null: return
	## ★做法与三条像素风硬约束(整数倍缩放 / 不许自由旋转 / NEAREST 不 blend_add)
	##   见 docs/specs/装备特效制作流程.md —— 那份是 96 件逐件重做的样板, 别在这里复述。
	if _flyslash_sheet == null:
		_flyslash_sheet = load("res://assets/sprites/vfx/eq001-flyslash-dir4.png")
	var aim: Vector2 = (tgt["pos"] - src["pos"])
	var start2d: Vector2 = src["pos"] + (DetMath.norm(aim) * FLYSLASH_SPAWN_OFF if DetMath.vlen(aim) > 1.0 else Vector2.ZERO)
	battle._vfx.flyslash_muzzle(start2d, col)                    # ② 发射: 一次性，锚在出手点(已偏出身体)，不跟飞
	var p := Sprite3D.new()
	p.texture = _flyslash_sheet
	## 表布局: 横 4 格 = 方向(E, N, W, S), 纵 4 格 = 4 帧循环
	p.hframes = FLYSLASH_DIRS
	p.vframes = FLYSLASH_FRAMES
	p.frame = 0
	p.billboard = BaseMaterial3D.BILLBOARD_ENABLED    # ★正对相机, **不旋转** —— 方向靠选帧
	p.shaded = false; p.transparent = true
	p.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	p.modulate = col
	## ★★像素口径**只能由 ART_PX 定, 不能由格子高度定**。
	##   通用规则 `pixel_size = TARGET_BODY_H / 帧高` 的前提是【本体填满整帧】(见主文件 2018 行注)。
	##   剑气不填满: 它是一道又长又扁的弧, 要放进【方形格】才能做 90° 旋转推方向,
	##   格子一撑大(64) 而本体还是 32 高 ⇒ 用格高算的话像素当场缩一半, 和龟脱钩。
	##   2026-09-06 实测 LoL 参考: 剑气长宽比 2.37, 而 32×32 方格里画不出来(实测最好 1.55),
	##   所以素材改成 64×24 的宽画布、再垫进 64 方格 —— 那一垫正好会踩上面这个坑。
	p.pixel_size = battle.TARGET_BODY_H / FLYSLASH_ART_PX
	p.position = battle._world_pos(start2d, 1.0)
	battle._world.add_child(p)
	_push_proj({
		"node": p, "from": battle._world_pos(start2d, 1.0), "tgt": tgt, "dmg": dmg, "col": col,
		"src": src, "t": 0.0, "spd": 520.0,   # 飞行速度: 降60%后再减半(用户2026-07-19: /2600→/1040→/520)
		"flyslash": true, "o2d": start2d,
		"dirsel": true,                # ③ 按飞行角度选方向帧(不旋转) —— 见本文件 _step_projectiles
		"afterimage": 0.045,           # ④ 拖尾: 每 45ms 留一个半透明残影, 原地淡出(不画进贴图)
		"_ai_t": 0.0,
	})

## ══════════════════════════════════════════════════════════════
##  ★直线技能弹(skillshot · 2026-10-15)
## ══════════════════════════════════════════════════════════════
## 沿 dir 匀速飞 rng 码, 每 SKILLSHOT_STEP 秒往前推一截, 这一截上【第一个】敌人/龟蛋才结算并消失;
## 一路没碰到就飞满消失。走 _pending_shots ⇒ sim 时间推进、时停按 src 冻结、换路随队列一起清。
## 由来: 小龟·打击原来在【发射瞬间】用 _basic_first_blocker 定好打谁, 而它不看距离 ⇒
##   全场射程 + 飞行中走开照样中 + 远处目标的画面被压进 1.2 秒(用户 2026-10-15「诸多不合理」)。
const SKILLSHOT_STEP := 0.05

func fire_skillshot(src: Dictionary, dir: Vector2, rng: float, speed: float, half_w: float,
		tex_path: String, size_px: float, on_hit: Callable, from = null, catchup: float = 0.0, spr_in: Sprite3D = null) -> void:
	## `from`: 弹体起点(援军小将·四面合围的气波出现在目标四周, 不在施法者身上)。缺省 = 施法者脚下。
	var p_start: Vector2 = from if from is Vector2 else src["pos"]
	var spr: Sprite3D = spr_in if spr_in != null else _skillshot_sprite(tex_path, size_px, p_start, rng / maxf(1.0, speed))   # spr_in: 调用方自己建的弹体(fire_pellet)
	## ★弹体节点只存 instance_id, 不让 lambda 捕获节点本身 —— 节点先被收掉、回调后跑时
	##   Godot 报「Lambda capture was freed」(门禁 tween_capture 守着这一类)。
	var st := {"pos": p_start, "left": rng, "spr_id": spr.get_instance_id() if spr != null else 0}
	st["step"] = func() -> void:
		var node: Sprite3D = instance_from_id(int(st["spr_id"])) as Sprite3D if int(st["spr_id"]) != 0 else null
		var adv: float = minf(speed * SKILLSHOT_STEP, float(st["left"]))
		var p0: Vector2 = st["pos"]
		var p1: Vector2 = p0 + dir * adv
		var hit = _first_on_segment(src, p0, dir, adv, half_w, catchup)
		if hit != null:
			_skillshot_move(node, p0, (hit as Dictionary)["pos"], SKILLSHOT_STEP)
			_skillshot_free(node, SKILLSHOT_STEP)
			on_hit.call(hit)
			return
		_skillshot_move(node, p0, p1, SKILLSHOT_STEP)
		st["pos"] = p1
		st["left"] = float(st["left"]) - adv
		if float(st["left"]) <= 0.001:
			_skillshot_free(node, SKILLSHOT_STEP)
			return
		battle._pending_shots.append({"delay": SKILLSHOT_STEP, "fn": st["step"], "src": src})
	battle._pending_shots.append({"delay": 0.0, "fn": st["step"], "src": src})


## 线段 p0 → p0+dir*adv 上离 p0 最近的存活敌人/龟蛋(_enemies_of 天然含蛋不含友 ⇒ 我方不挡)
## `catchup`: 往回补查的距离。每步只查「本步起点往前 adv」这一段, 敌人迎面走来时一步内的相对位移会超过 adv,
##   恰好落在缝里的就被跨过去(2026-10-29 录援军小将时实测: 气波正面穿过竹叶龟没算命中)。
##   缺省 0 = 原判定逐字不变(别的技能的现有对局结果不动); 援军小将的气波传 ReserveConsts.WAVE_CATCHUP。
func _first_on_segment(src: Dictionary, p0: Vector2, dir: Vector2, adv: float, half_w: float, catchup: float = 0.0):
	var best = null
	var bestd: float = INF
	for o in battle._targeting._enemies_of(src):
		if not o.get("alive", false):
			continue
		var rel: Vector2 = o["pos"] - p0
		var along: float = DetMath.dot(rel, dir)
		if along < -catchup or along > adv:
			continue
		if DetMath.vlen(rel - dir * along) > half_w:
			continue
		if along < bestd:
			bestd = along
			best = o
	return best


func _skillshot_sprite(tex_path: String, size_px: float, at: Vector2, life: float) -> Sprite3D:
	var t: Texture2D = load(tex_path)
	if t == null or battle._world == null:
		return null
	var fh: int = maxi(1, t.get_height())
	var s := Sprite3D.new()
	s.texture = t
	s.hframes = maxi(1, int(t.get_width() / fh))
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.shaded = false
	s.transparent = true
	s.pixel_size = (size_px * battle.WS) / float(fh)
	s.position = battle._world_pos(at, 1.0)
	battle._world.add_child(s)
	if s.hframes > 1:
		var ftw: Tween = battle._reg_tween()
		ftw.bind_node(s)
		ftw.tween_property(s, "frame", s.hframes - 1, life)
	## 兜底: 换路会清 _pending_shots, 弹体节点不在任何列表里 ⇒ 满程时长后无论如何收掉。
	##   bind_node: 节点先没了 tween 自动作废, 不会再回调到已释放的节点上。
	var tw: Tween = battle._reg_tween()
	tw.bind_node(s)
	tw.tween_interval(life + 0.3)
	tw.tween_callback(s.queue_free)
	return s


func _skillshot_move(spr: Sprite3D, a: Vector2, b: Vector2, dur: float) -> void:
	if spr == null or not is_instance_valid(spr):
		return
	spr.position = battle._world_pos(a, 1.0)
	var tw: Tween = battle._reg_tween()
	tw.bind_node(spr)
	tw.tween_property(spr, "position", battle._world_pos(b, 1.0), dur)


func _skillshot_free(spr: Sprite3D, after: float) -> void:
	if spr == null or not is_instance_valid(spr):
		return
	var tw: Tween = battle._reg_tween()
	tw.bind_node(spr)
	tw.tween_interval(after)
	tw.tween_callback(spr.queue_free)


## 小龟·打击: 施法定身, 每 STRIKE_GAP 秒朝【随机】一名可锁定敌人方向发一道直线气波。
##   ★随机走 _battle_rng(受控 PRNG, 回放可复现)。原来是 es[i % size] 按列表轮流, 文案却写「随机」。
##   ★小龟中途阵亡就不再发后面的波。
func basic_strike(u: Dictionary) -> void:
	battle._damage.channel(u, BasicConsts.STRIKE_ROOT_SEC)
	for i in range(BasicConsts.STRIKE_WAVES):
		battle._pending_shots.append({"delay": float(i) * BasicConsts.STRIKE_GAP, "src": u, "fn": func() -> void:
			if not u.get("alive", false):
				return
			var es: Array = battle._targeting._targetable_enemies(u)
			if es.is_empty():
				return
			var dt: Dictionary = es[battle._battle_rng.randi_range(0, es.size() - 1)]
			var dd: Vector2 = dt["pos"] - u["pos"]
			var dir: Vector2 = DetMath.norm(dd) if DetMath.vlen(dd) > 1.0 else Vector2.RIGHT
			fire_skillshot(u, dir, BasicConsts.STRIKE_RANGE, BasicConsts.STRIKE_SPEED, BasicConsts.STRIKE_HALF_W,
				"res://assets/sprites/vfx/qibo-ball.png", 52.0, func(o: Dictionary) -> void:
					if o.get("alive", false):
						battle._damage._apply_damage_from(u, o, battle._atk_dmg(u, BasicConsts.STRIKE_COEF, o), Color("#ff4444")))})
