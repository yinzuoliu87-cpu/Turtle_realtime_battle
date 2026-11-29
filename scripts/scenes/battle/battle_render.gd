class_name BattleRender
extends RefCounted
## 战斗渲染/动画显示层(每帧插值/世界变换/跑动画/覆盖/dot飘字/相机抖/技能文案·纯视觉不改战斗态)
## 类内名不变;外部名加 battle.

## 战斗信息面板描述正文的字号 —— `_render_skill_text` 拿它给 `render_bbcode` 缩内联属性图标。
## ★和 `info_panel._show_detail` 里那个 RichTextLabel 的 `normal_font_size` 是同一个数;
##   `verify_battle_skill_text_bb` 会回读源码对账, 那边改了这里不跟就红。
const SKILL_TEXT_FS := 13
## 血条锚点: 离脚底多高(米; 单位可用 bar_head_h 覆写, 海盗船 4.6)。用户 11-20「所有角色的这个血条…高度好像低了点…全部要调高一点」⇒ 2.4 → 2.8。
##   11-20 逐只量待机图头顶(公告板米, 40° 镜头下世界高度 × cos40): 2.4 时锚点 1.84, 双头 1.98 / 幽灵 1.94 / 凤凰 1.90 / 竹叶·忍者 1.88 / 熔岩 1.84 六只头顶高过血条;
##   2.8 ⇒ 锚点 2.14, 最高的双头头顶上也空出一截。读这个点的: 血条(_update_overlays)、头顶状态层(主场景 _update_status_icons 一带)、持续伤害数字(DOT_FLOAT_H)。
const BAR_HEAD_H := 2.8
## 持续伤害数字离脚底多高: 比血条高一截(原 2.7 配血条 2.4; 血条抬 0.4 它跟着抬)
const DOT_FLOAT_H := BAR_HEAD_H + 0.3
## 等级牌挂在血条左边(宽 13 + 间距 3, 见主场景 _make_status_bar)⇒ 牌 + 血条整体居中要往右挪一半
const BADGE_SHIFT := 8.0


## 血条锚点(世界坐标): 脚底沿【镜头上方】抬起, 不沿世界竖直。
## ★用户 11-20「这个血条中心和人物中心不一样吗」: 探针 tests/probes/_probe_bar_center 量出原来血条偏人物 10 ~ 20 像素 ——
##   镜头带透视且往下俯 40°, 脚底正上方 2.8 米的点离屏幕中线越远被往外甩得越多(左边的往左、右边的往右, 约离中线距离的 5%),
##   而立绘是正对镜头的公告板、它的竖直方向就是镜头上方 ⇒ 沿镜头上方抬, 画面上正好落在人物正上方。
##   抬多少 = 世界高度 × cos(俯角)(画面上与原来同高)。腾空 / 演出抬高(height / _slam_voff)照旧加在脚底(立绘也这么动)。
## 血条、头顶状态层(主场景)、持续伤害数字都读这一个点。h_world < 0 = 用单位的 bar_head_h(默认 BAR_HEAD_H)。
static func bar_anchor(battle, u: Dictionary, h_world: float = -1.0) -> Vector3:
	var hw: float = float(u.get("bar_head_h", BAR_HEAD_H)) if h_world < 0.0 else h_world
	var feet: Vector3 = battle._world_pos(u["pos"], float(u.get("height", 0.0))) + (u.get("_slam_voff", Vector3.ZERO) as Vector3)
	var up := Vector3.UP
	if battle._cam != null and is_instance_valid(battle._cam) and battle._cam.is_inside_tree():
		up = battle._cam.global_transform.basis.y.normalized()
	return feet + up * (hw * BattleCam.COS_P)

## ★渲染这一层【允许写】的单位字典键(2026-10-04 立, 门禁 `verify_render_writeback`)。
## 渲染按真实帧跑、sim 按固定步长跑 ⇒ 渲染写、sim 读的字段会让对局结果随帧率/渲染节奏变
## (回放跨设备分叉的一整类; 第一例是 face_right, 见方案书 20261003-跨设备回放 §9.6)。
## 规矩: 渲染(`_render_step` 及它调到的一切)往单位字典写的键, 必须在这张表里;
##   表里的键 sim 不许拿来改结果 —— 门禁三道: ①量渲染实际写了哪些键 ⊆ 本表 ②换渲染节奏 sim 状态逐步一致
##   ③这些键在 sim 步之前全换成垃圾值, sim 状态仍逐步一致。
## 分组: 动画帧/动作(anim_*) · 形变计时(juice: flash/hitsq/land/swing/windup/lunge/atk_voff) ·
##   跑步动画累计(_run_*) · 血条资源镜像(_auraEnergy/_lavaRage/_starEnergy/bubbleStore/_stoneDefGained/_initDef, 读者只有 hp_bar/skill_text) ·
##   大熊动画状态机(bear_anim/bear_anim_t/_bear_sheet/_bear_pp, `_tick_bear_anim` 在渲染里跑) ·
##   训龟大师 4 方向走路动画(_tr_*) · 斧头跑步表(run_sd) · 演出精灵登记(_hhot_owner/_mark_spr/_phase_ai_t:
##   sim 侧只用来判「精灵已经有了就不再建」, 不进结果)。
const RENDER_OWNED_KEYS := [
	"anim_action", "anim_t", "anim_sd",
	"flash_t", "hitsq_t", "land_t", "swing_t", "windup_t", "_lunge_t", "_lunge_amp", "_atk_voff",
	"_windup_total", "_atk_wind", "_atk_hit_frame", "_cast_wind", "_cast_cancel", "_state_on", "_run_key",   # 普攻三段(11-05): 前摇总秒数(形变蓄力用) / 本次前摇已开播 / 命中帧
	"_run_acc", "_run_acc_t", "_run_last_pos", "run_sd",
	"_tr_move_dir", "_tr_move_acc", "_tr_last_pos", "_tr_move_t", "_tr_speed", "_tr_face", "_tr_anim_t",
	"_hhot_owner", "_mark_spr", "_phase_ai_t", "_kris_ai_t",   # _kris_ai_t: 113 弯匕金色残影的出残影节拍(11-25)
	"_auraEnergy", "_lavaRage", "_starEnergy", "bubbleStore", "_stoneDefGained", "_initDef",
	"bear_anim", "bear_anim_t", "_bear_sheet", "_bear_pp",
	## 变脸龟动作驱动(TwoHeadArt, 2026-10-20): 当前动作 / 排队动作 / 认过的前摇 / 认过的形态 / 走路判据
	"_tha_clip", "_tha_t0", "_tha_tk", "_tha_q", "_tha_ws", "_tha_pend", "_tha_form",
	"_tha_lp", "_tha_lt", "_tha_walk", "_tha_loop_t0", "_tha_cut", "_tha_fps",
	"_ow_bar_hid", "_downed_pose",   # 136 千面里世界藏血条 / 倒地复活姿势(AttackRhythm.downed_pose, 11-27)
]

var battle

func _init(b) -> void:
	battle = b

func _update_spell_disc() -> void:
	if battle._spell_disc == null or not is_instance_valid(battle._spell_disc):
		return
	var tr = battle._my_trainer()
	var show = tr != null and battle._trainer_sys._trainer_ticks_active()
	battle._spell_disc.visible = show
	if not show:
		return
	var u: Dictionary = tr
	var sid: String = str(u.get("_tr_active", "hook"))
	var cd_max: float = float(battle.TRAINER_SKILLS.get(sid, {}).get("cd", battle.HOOK_CD))
	var cd: float = float(u.get("_active_cd", 0.0))
	battle._spell_disc.set_cd(cd / maxf(0.01, cd_max), cd)
	# 叠层角标(用户 2026-07-30:「魔法石，我希望图标上有层数显示」)。
	# ★只有装了魔法石【被动】才有层 —— _ms_stacks 只在 _trainer_magicstone_onhit 里累加。
	#   GameState.trainer_skill 是【七选一】(选被动就没有主动Q), 所以装了魔法石时
	#   圆盘画的一定是被动图标 + 那圈紫色"被动生效中"符环 —— 角标用同一个紫(#c86bff)
	#   就能让人一眼归因到"这是被动在攒的层"。
	# ★不满足就喂 0 而不是"不喂" —— 换路清零/换装后必须把角标撤掉, 否则会留个旧数字在那。
	var stacks: int = int(u.get("_ms_stacks", 0)) if str(u.get("_tr_passive", "")) == "magic_stone" else 0
	battle._spell_disc.set_stacks(stacks)
	battle._spell_disc.set_tier(battle._trainer_sys._ms_tier(stacks))   # 角标环色随阈值档位(紫→亮紫→金)

## 移动端【按住圆盘拖动瞄准】回调(Wild Rift 式·用户2026-07-24)。phase: update=拖动中 / cast=松手施法 / cancel=取消。
## screen_dir=圆盘上拖动的屏幕方向; 2.5D 俯视下近似当作战场方向。
# ----------------------------------------------------------------------------
#  立绘动画驱动: 每帧推进 idle 循环 / 动作一次. 设 Sprite3D.frame 切帧 (原生裁帧).
#  idle: frame = int(t*fps) % frames (循环). 动作: 播到末帧后回 idle (清 anim_action).
# ----------------------------------------------------------------------------
# 移动时播 run 走路动画(循环), 停下回 idle. 攻击/受击/死亡/冲刺手动动画期间不切.
func _update_run_anim(u: Dictionary, delta: float) -> void:
	var _rk = battle._anim_key(u)
	if not u.has("run_sd") or str(u.get("_run_key", _rk)) != str(_rk):   # 动画键变了(熔岩变火山)⇒ 重取; 火山形态没有走路帧 = 不播
		var e = battle.ACTION_RUN.get(_rk, TurtleActions.RUN.get(_rk, null))   # ★同 battle._vfx._play_action: 三种小将共用 id, 要走动画键; 外包 11 只的在生成表
		u["run_sd"] = (battle._resolve_action(str(e[0]), float(e[1])) if e != null else {})
		u["_run_key"] = _rk
	var rsd: Dictionary = u["run_sd"]
	if rsd.is_empty():
		return
	if (str(u.get("anim_action", "")) != "" and not AttackRhythm.cast_cancelable(u)) or u.get("_manual_anim", false) or str(u.get("_state_on", "")) != "" or bool(u.get("_no_run_switch", false)):   # _no_run_switch: 演出自己管帧条的整段动作(舞狮蓄力 + 冲撞; 11-27 探针: 刚停步就蓄力, 被按速度切回走路再切待机, 蓄力帧被顶掉)   # 持续状态(虚化…)期间不切走路, 否则与状态循环每帧互抢
		return
	# ★定步长下 pos 只在 sim step 跳, 逐 render 帧测 moved 会在 step 边界狂切 run↔idle(每切复位 frame=0)
	#   → 高帧率"不动且一直闪"(2026-07-25·4070)。改按 0.1s 时间窗累计位移测速(跨多 step 稳), 窗内不切帧表。
	u["_run_acc"] = float(u.get("_run_acc", 0.0)) + u["pos"].distance_to(u.get("_run_last_pos", u["pos"]))
	u["_run_acc_t"] = float(u.get("_run_acc_t", 0.0)) + delta
	u["_run_last_pos"] = u["pos"]
	if float(u["_run_acc_t"]) < 0.1:
		return   # 窗未满: 保持当前帧表(不切=不复位帧), 让 _advance_anim 继续推帧
	var speed: float = float(u["_run_acc"]) / maxf(0.0001, float(u["_run_acc_t"]))
	u["_run_acc"] = 0.0
	u["_run_acc_t"] = 0.0
	var is_run_now: bool = (u.get("anim_sd", {}) == rsd)
	if speed > 48.0 and not is_run_now:   # 速度阈值(帧率/步长无关): >48px/s → 播走路
		battle._set_anim_sheet(u, rsd, "", true)
		# ★走动走的是 is_idle=true 分支(直接套 idle_px/idle_offy), 同样绕不过归一问题:
		#   idle_px 是按 80px 帧算的, 套到 96px 帧上 → 本体只有 1.17m 且悬空 0.43m。
		if battle.ANIM_NORM.has(battle._anim_key(u)) or TurtleActions.NORM.has(battle._anim_key(u)):
			battle._elite_sys._elite_fix_norm(u, rsd)
	elif speed <= 48.0 and is_run_now:   # 停下 → 回 idle
		battle._set_anim_sheet(u, u.get("idle_sd", {}), "", true)   # 回 idle: 该分支会自己还原 idle_px/idle_offy

## 分小段推立绘帧(见 _render_step 的 anim_sub)。小段数 ≤ 1 ⇒ 与 _advance_anim 完全相同。
func _advance_anim_sub(u: Dictionary, delta: float, n: int) -> void:
	if n <= 1:
		_advance_anim(u, delta)
		return
	var spr = u.get("sprite", null)
	var ok: bool = is_instance_valid(spr) and spr is Sprite3D
	var f0: int = (spr as Sprite3D).frame if ok else -1
	var at := -1
	for i in range(n):
		_advance_anim(u, delta / float(n))
		if ok and is_instance_valid(spr) and (spr as Sprite3D).frame != f0:
			f0 = (spr as Sprite3D).frame
			at = i
	if ok and is_instance_valid(spr):
		if at >= 0:
			(spr as Sprite3D).set_meta(&"_fat", at)
		elif (spr as Sprite3D).has_meta(&"_fat"):
			(spr as Sprite3D).remove_meta(&"_fat")


func _advance_anim(u: Dictionary, delta: float) -> void:
	if u.get("_manual_anim", false):
		return   # 手动逐帧动画期(忍者冲刺分段)不自动推进帧
	var spr = u.get("sprite", null)
	if not is_instance_valid(spr):
		return
	AttackRhythm.apply_state_idle(battle, u)   # 持续状态(虚化 / 火山…)期间待机换成状态循环, 结束换回(11-05)
	var sd: Dictionary = u.get("anim_sd", {})
	var frames: int = int(sd.get("frames", 1))
	var fps: float = float(sd.get("fps", 8.0))
	if frames <= 1 or fps <= 0.0:
		spr.frame = 0
		return
	u["anim_t"] = float(u.get("anim_t", 0.0)) + delta
	var idx = AttackHits.frame_of(sd, float(u["anim_t"]))   # 匀速 = int(anim_t × fps); 登记了每帧拍数的按拍数走(AttackHits.FRAME_W)
	if u.get("anim_action", "") != "":
		# 动作播一次: 到末帧 → 回 idle
		if idx >= frames:
			if str(u.get("anim_action", "")) == "death" and not u.get("alive", false):
				spr.frame = clampi(frames - 1, 0, maxi(1, int(spr.hframes) * int(spr.vframes)) - 1)   # 阵亡: 停在倒地末帧等淡出(11-27: 原来播完切回待机, 淡出晚于帧条的单位会「倒下又站起来」); 活过来的(斧头亡灵)照常回待机
				return
			battle._set_anim_sheet(u, u.get("idle_sd", {}), "", true)
			return
	else:
		idx = idx % frames   # idle 循环
	# ★★2026-08-07: 钳位要按【贴图真实帧数】, 不能只按精灵字典说的 `frames`。
	#   由来: 冒烟随机报 `Index p_frame = 17 is out of bounds (vframes*hframes = 7)` ——
	#   字典说 16 帧、贴图只有 7 帧, 于是 `clampi(idx, 0, frames-1)` **把 idx 钳到 15 也照样越界**。
	#   这正是 v0.19.37 修过的三处(忍者冲刺/玩偶熊/雷击换表)的**同一个根**:
	#   「表换过、帧数没跟」。那三处是逐个补丁, 这里是**总源头** —— 所有走 `_set_anim_sheet`
	#   的单位都经过这一行。⚠ 引擎校验的是 `hframes × vframes`, 不是 `hframes`(第二处旧坑)。
	var _real: int = maxi(1, int(spr.hframes) * int(spr.vframes))
	spr.frame = clampi(idx, 0, mini(frames, _real) - 1)

# ═══ 训龟大师 4方向 directional 立绘更新器 (R6-B·2026-07-26·用户「真4方向渲染·非billboard翻转」) ═══
#   与 28 龟(billboard + flip_h 两向)隔离: 大师用真4方向(S/E/N/W 各一套帧)。
#   帧表 trainer-<形象>-{idle(4x1),walk(4x6),throw(4x7)}.png: 行=方向(S0/E1/N2/W3)·列=帧。
#   方向: 扔石头→朝目标 / 走路→朝移动 / 待机→保持(默认朝敌)。 状态优先级: 扔(一次)>走(循环)>待机(定态)。
## 海盗朗姆酒·暖色酒气护光(见文件末尾 `_rum_glow`)。
## RUM_GLOW_SEC 必须与 `PirateSystem.RUM_SEC` 一致 —— 门禁 verify_rum_glow 逐条对账。
const RUM_GLOW_SEC := 6.0        # 护光时长(秒)
const RUM_GLOW_COLOR := Color(1.0, 0.72, 0.38)   # 琥珀暖色(与饮酒爆点/环同色系)
const RUM_GLOW_AMT := 0.55       # 最亮时往暖色靠多少(1.0 = 完全变成暖色, 那样就看不清龟了)
const RUM_GLOW_FADE := 0.30      # 最后这一段比例才开始收(前 70% 满亮·防淡出病)
const RUM_GLOW_PULSE := 0.08     # 脉动幅度

const _TRAINER_ROW := {"south": 0, "east": 1, "north": 2, "west": 3}
const _TRAINER_ANIM_DIR := "res://assets/sprites/trainer/anim/"
var _trainer_sheet_cache: Dictionary = {}

func _trainer_sheets(app: String) -> Dictionary:
	if _trainer_sheet_cache.has(app):
		return _trainer_sheet_cache[app]
	var out: Dictionary = {}
	var walk_p := _TRAINER_ANIM_DIR + "trainer-" + app + "-walk.png"
	if app != "" and app != "default" and ResourceLoader.exists(walk_p):
		out = {
			"idle": load(_TRAINER_ANIM_DIR + "trainer-" + app + "-idle.png"),
			"walk": load(walk_p),
			"throw": load(_TRAINER_ANIM_DIR + "trainer-" + app + "-throw.png"),
		}
	_trainer_sheet_cache[app] = out
	return out

func _dir_to_cardinal(v: Vector2) -> String:
	# field +Y=南(朝镜头) / -Y=北 / +X=东 / -X=西 (见 _world_pos: field.y→world.z)
	if absf(v.x) >= absf(v.y):
		return "east" if v.x >= 0.0 else "west"
	return "south" if v.y >= 0.0 else "north"

func _update_trainer_anim(u: Dictionary, delta: float) -> void:
	## ★看直播时(镜像单位 _manual_anim)帧表 / 帧号由流照抄, 这里不再自己算(同 _advance_anim 开头那一条)。
	##   原来漏了这一条 ⇒ 播放端用自己的时间再算一遍盖掉流里的帧号; 时停把时间冻在列边界附近时一直差一帧
	##   (2026-11-25 verify_stream_parity 最重真实快照局: 右方大师扔到一半进时停, 本机 24 / 播放 25;
	##   探针: 流在第 5622 步把它设成 24 之后播放端再没换过, 读到的却是 25)。
	if u.get("_manual_anim", false):
		return
	var spr = u.get("sprite", null)
	if not is_instance_valid(spr):
		return
	var sheets: Dictionary = _trainer_sheets(str(u.get("_appearance", "")))
	if sheets.is_empty():
		return   # 该形象无4方向帧表(敌方/未量产)→ 保持单帧兜底立绘
	if spr.material_override != null:
		spr.material_override = null                       # 关接地shader → 用 Sprite3D 原生裁帧(vframes行=方向)
		spr.transparent = true
		spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		spr.offset = Vector2(0.0, 48.0 * 0.5 - 6.0)        # 脚底贴地: 48格里角色脚在格底上方~6px, 少抬6px让【脚】而非格底落地(否则悬空~0.29m·实测三形象5~8px padding)
	# ① 测速: 0.1s 窗累计位移(跨定步长稳·仿 _update_run_anim), 存最近非零移动方向
	var lp: Vector2 = u.get("_tr_last_pos", u["pos"])
	var step: float = u["pos"].distance_to(lp)
	if step > 0.01:
		u["_tr_move_dir"] = u["pos"] - lp
	u["_tr_move_acc"] = float(u.get("_tr_move_acc", 0.0)) + step
	u["_tr_last_pos"] = u["pos"]
	u["_tr_move_t"] = float(u.get("_tr_move_t", 0.0)) + delta
	if float(u["_tr_move_t"]) >= 0.1:
		u["_tr_speed"] = float(u["_tr_move_acc"]) / float(u["_tr_move_t"])
		u["_tr_move_acc"] = 0.0
		u["_tr_move_t"] = 0.0
	var speed: float = float(u.get("_tr_speed", 0.0))
	# ② 状态 + 方向 (扔 > 走 > 待机)
	var anim := "idle"; var cols := 1; var fps := 1.0
	var face: String = str(u.get("_tr_face", "east" if str(u.get("side", "")) == "left" else "west"))
	var _tu: float = float(u.get("_tr_throw_until", 0.0))
	if battle._t < _tu:
		anim = "throw"; cols = 7; fps = 11.0
		face = _dir_to_cardinal(u.get("_tr_throw_vec", Vector2.RIGHT))
	elif speed > 20.0:
		anim = "walk"; cols = 6; fps = 9.0
		face = _dir_to_cardinal(u.get("_tr_move_dir", Vector2.RIGHT))
	u["_tr_face"] = face
	# ③ 帧列
	var col := 0
	if anim == "throw":
		## 按扔这一下的整段时长平均分 7 帧(2026-11-20): 原来按 11 帧/秒走, 7 帧要 0.64 秒, 而扔一下比这短 ⇒
		##   最后一帧只露几毫秒下一扔就开始(连扔时每 0.3 秒一抽, 本机打也一样)。没有时长(老流)才退回按帧率。
		var _t0: float = float(u.get("_tr_throw_t0", battle._t))
		var _dur: float = _tu - _t0
		if _dur > 0.05:
			col = clampi(int((battle._t - _t0) / _dur * float(cols)), 0, cols - 1)
		else:
			col = clampi(int((battle._t - _t0) * fps), 0, cols - 1)
	elif anim == "walk":
		u["_tr_anim_t"] = float(u.get("_tr_anim_t", 0.0)) + delta
		col = int(float(u["_tr_anim_t"]) * fps) % cols
	else:
		u["_tr_anim_t"] = 0.0
	# ④ 应用: 换表 + 行(方向)×列(帧)
	# ★同一条: 改 hframes/vframes 前先把 frame 归零 —— setter 会立即用新乘积校验当前 frame,
	#   从单行表切到 4 行表(或反过来)时, 中间那一瞬旧帧号必然越界。见 _set_anim_sheet 的长注释。
	spr.frame = 0
	spr.texture = sheets[anim]
	spr.hframes = cols
	spr.vframes = 4
	# ★2026-08-07: 同族钳制 —— 换表那一瞬 texture 与 hframes/vframes 可能错开一帧
	spr.frame = clampi(int(_TRAINER_ROW.get(face, 0)) * cols + col,
		0, maxi(0, int(spr.hframes) * int(spr.vframes) - 1))

# 切换当前播放的帧表 (idle 或动作): 换 texture + Sprite3D.hframes/vframes/frame + 复位计时/pixel_size/offset.
#   is_idle=true 时复原 idle 的 px/offy; 动作图帧高可能不同, 按其帧高重算归一.
## anim_sub > 1(只有录流器传): 立绘帧推进按 rd / anim_sub 分小段推, 记下这一段里最后一次换帧落在第几小段(Sprite3D 元数据 `_fat`),
##   录流器随帧号一起发 `@fat` ⇒ 播放端在采样区间里那个时刻换帧(StreamMirror.lerp_to), 不再全挤在 33ms 的采样点上。
##   2026-11-20 用户「人物角色的那个动画…感觉有时候一抽一抽的」: 实测看直播时立绘帧停留挤在 67 / 100 / 133ms(本机打连续铺开)。
##   本机打 / 手机播放端的渲染步都是 1(不变)。
func _render_step(rd: float, frozen: bool, in_ts: bool, anim_sub: int = 1) -> void:
	if frozen:
		pass   # 顿帧: 冻结演出(juice/立绘定格保持冲击姿势), 只下方震屏照常
	elif in_ts:
		battle._vfx._juice_decay(rd)                    # 内部gate: 只衰减active的juice(非active冲击姿势定格)
		for u in battle._timestop._ts_active:                # 只推进active立绘帧动画(非active定格)
			if u.get("alive", false):
				if u.get("is_big_bear", false):
					battle._equip_tick_sys._tick_bear_anim(u, rd)
				elif str(u.get("id", "")) == "two_head" and battle._two_head_sys.art.tick(u):
					pass                                            # 变脸龟: 动作按游戏钟对齐结算时刻(TwoHeadArt)
				else:
					_advance_anim_sub(u, rd, anim_sub)
		battle._timestop._ts_tick_visual(rd)                 # 时停视觉维持(钟表脉动/暗角等)
	else:
		battle._vfx._juice_decay(rd)        # squash/闪白/挥击 等计时衰减
		for u in battle._units:           # 立绘帧动画推进 (idle 循环 / 动作一次)
			if u["alive"] or u.get("anim_action", "") == "death":
				if u.get("is_big_bear", false):
					battle._equip_tick_sys._tick_bear_anim(u, rd)   # 大熊: 状态机(走路/停顿/熊爪拍/砸地)
				elif u.get("is_trainer", false):
					_update_trainer_anim(u, rd)                     # 训龟大师: 真4方向(走路/扔石头/待机)·R6-B
				elif str(u.get("id", "")) == "two_head" and battle._two_head_sys.art.tick(u):
					pass                                            # 变脸龟: 两套形态的站/走/攻击/技能/变脸(TwoHeadArt)
				else:
					_update_run_anim(u, rd)
					_advance_anim_sub(u, rd, anim_sub)
	_update_camera_shake(rd)    # 震屏始终推进 (含冻结期)
	_update_world_transforms()
	_tick_true_fire()              # 022 真火: 谁把 true_fire_until 写上去, 身上就自动烧起来
	_tick_chill_mark()             # 冰寒标记: 谁的 spd_dbf_until 还没过就挂霜(状态的函数)
	_tick_shell_shade()            # 龟壳潜影: shell_stealth 为真就挂脚下暗影池 + 身上暗火(跟随通道按同一个字段收)
	_tick_baton_zap_mark()         # 027 电击眩晕: 谁的 baton_zap_until 还没过就一直冒电弧
	_tick_ebb_coat()               # 041 涨潮期: 谁的 _ebb_until 还没过, 整只龟就泡在浊液里
	_tick_heal_hot()               # 持续回复期: 逐件扫 eq_hots, 每件各演各的
	_tick_follow_vfx()             # 跟随特效(冰块等)贴目标最新世界坐标(含击飞height)
	_tick_anim_fx()                # 位置固定的帧动画(技能环)按游戏时钟切帧·放完自销
	battle._vfx.shot53.tick()   # 053 喇叭枪: 弹道尾 / 烟迹 / 枪口焰 / 弹壳按游戏钟推进(shotgun_vfx.gd, 11-28)
	battle._ice_sys.fissure_fx.tick()   # 029 寒冰法杖冰道: 十层演出按游戏钟推进(frost_fissure_vfx.gd, 11-28)
	battle._fortune_sys.fx.tick()  # 财神龟金盾罩: 跟人 / 撑开 / 挨打亮 / 盾没了碎成铜钱(fortune_vfx.gd, 11-27)
	battle._equip_sys.laser_fx_tick()  # 010 激光长刃: 扇形斩 / 熔痕 / 直线光带的着色器参数按游戏钟推进(laser_blade_vfx.gd, 11-27)
	_tick_coin_fx()                # 035 深海币: 头顶旋转金币(跟人 + 边转边上飘)
	_update_ninja_marks()          # 忍者冲击标记(纯视觉·用户2026-07-12)
	_tick_ink_links()              # 线条·连笔连接线跟随双方脚底(到期/死亡断链)
	_update_overlay()
	battle._hud._pk_tick(rd)       # 顶部双方总血量 PK 条(用户2026-07-30): 逐帧平滑接缝 + 每0.1s重扫_units
	_update_dot_floats()           # DOT累积数字(点1): 跟随头顶+左右错开; 桶结束→弹射跳走
	_update_spell_disc()           # 法术圆盘(点3): 刷钩锁冷却指示 + 非战斗期隐藏

# ═══════════════════════════════════════════════════════════════════
#  沙漏059 JoJo时停 — 触发/蓄力/冻结/恢复/视觉 (登场10s → 蓄力1s → 时停 5/10/30s, 一场一次)
#  ★"4/10/30" 是旧数: timestop_system.gd:84 现在是 [5.0, 10.0, 30.0](用户 2026-07-19 把 1★ 4→5)
# ═══════════════════════════════════════════════════════════════════
## 位置固定的帧动画(不跟单位走) —— 共享技能环 `_skill_ring` 在用。
## ★为什么不走 tween: tween 走**未钳制** delta, 而开场/卡顿时游戏钟是钳制的 ⇒ 两条钟
##   (memory [[fb-second-clock-drops-events]])。这里只用游戏钟 `battle._t`。
## ★为什么不合进 `_follow_vfx`: 那张表每一条都必须有 `unit`(要贴单位坐标),
##   而环是打在**场地坐标**上的, 没有宿主单位。
func _tick_anim_fx() -> void:
	for i in range(battle._anim_fx.size() - 1, -1, -1):
		var f: Dictionary = battle._anim_fx[i]
		var spr = f["spr"]
		if not is_instance_valid(spr):
			battle._anim_fx.remove_at(i)
			continue
		var n: int = int(f.get("n", 1))
		var el: float = battle._t - float(f.get("t0", 0.0))
		var fr: int = int(el * float(f.get("fps", 20.0)))
		## `life`(秒): 粒子按寿命收, 帧放完停在最后一帧(043 海浪水滴 / 闪光, 2026-11-14)。没有 `life` 的照旧放完 n 帧就收。
		var life: float = float(f.get("life", -1.0))
		if (life > 0.0 and el >= life) or (life <= 0.0 and fr >= n):
			if not bool(f.get("keep", false)):
				spr.queue_free()
			battle._anim_fx.remove_at(i)     # keep(直播手机端按 `@afx` 登记的粒子): 节点归流里的删除管, 这里只停止驱动
			continue
		## `base`: 同一张精灵表里放了不止一段动画时, 这一段从第几帧起(默认 0)。
		## 041 的 `tide-swell.png` 就是 0~5 涨 / 6~11 退 —— 两段是同一件效果的两个方向。
		spr.frame = int(f.get("base", 0)) + clampi(fr, 0, n - 1)
		## 粒子运动(全按游戏钟算, 是时间的函数 ⇒ 直播录得到、重放一致): 抛物线 + 寿命内缩放 / 变淡
		if f.has("vel") and el >= 0.0:
			var p0: Vector3 = f["p0"]
			var v: Vector3 = f["vel"]
			spr.position = p0 + v * el + Vector3(0.0, -0.5 * float(f.get("grav", 0.0)) * el * el, 0.0)
		if life > 0.0 and el >= 0.0:
			var k: float = clampf(el / life, 0.0, 1.0)
			if f.has("s1"):
				spr.scale = Vector3.ONE * lerpf(float(f.get("s0", 1.0)), float(f["s1"]), k)
			if f.has("a1"):
				spr.modulate.a = lerpf(float(f.get("a0", 1.0)), float(f["a1"]), k * k)
		## `show_at`: 延后开播的那几张(t0 在未来)在开播前藏起来, 否则会钳在第 0 帧提前露出(变脸龟锤击圈边尘团)
		if not spr.visible and f.has("show_at") and battle._t >= float(f["show_at"]):
			spr.visible = true



## ★★022【真火】的演出是**状态的函数** —— 只要 `true_fire_until` 还没过, 身上就该烧。
##   创建点放在这里逐帧扫, **不**放在 `_fuel_bottle_hit` 里, 两个理由:
##   ① CLAUDE.md §5「纯演出不进主文件」, 而且 arch_budget 台账是只减不增的
##      (第一版我把 4 行接线写进了主文件, 门禁当场红「8879 > 8875」);
##   ② 以后**任何**把 `true_fire_until` 写上去的路径都自动带火, 不用再接一次线 ——
##      memory [[fb-zero-caller-is-a-whole-class]]:「写了没人读」是一整类, 不是偶发。
func _tick_true_fire() -> void:
	for u in battle._units:
		if not u.get("alive", false):
			continue
		if battle._t >= float(u.get("true_fire_until", 0.0)):
			continue
		if is_instance_valid(u.get("_truefire_spr", null)):
			continue          # 已经在烧 ⇒ 续时间由 true_fire_until 自己管
		battle._vfx.true_fire_aura(u)

## 【冰寒】的标记也是**状态的函数** —— 照 `_tick_true_fire` 的先例逐帧扫,
## 这样任何把 `spd_dbf_until` 写上去的路径都自动带标记, 不用逐件接线。
## 【027 电击眩晕】期间身上持续冒电弧 —— 与 `_tick_chill_mark` 同一个做法:
## 演出是**状态的函数**, 判据落在 `baton_zap_until` 上, 到点自己收。
func _tick_baton_zap_mark() -> void:
	for u in battle._units:
		if not u.get("alive", false):
			continue
		if battle._t >= float(u.get("baton_zap_until", 0.0)):
			continue
		if is_instance_valid(u.get("_baton_zap_spr", null)):
			continue
		battle._vfx.baton_zap_mark(u)


## 【持续回复】期 —— 同一条路子。判据落在 `eq_hots` 里**每一件自己**那条 until 上。
## 2026-09-14 用户「不要和地狱护盾共用了」⇒ 从一个共享槽改成每件一条。
func _tick_heal_hot() -> void:
	for u in battle._units:
		if not u.get("alive", false):
			continue
		if not (u.get("eq_hots", null) is Dictionary):
			continue
		## ★逐件扫: 一只龟同时带 044 与 045 时, 两条摊付各演各的(不再共用一个槽)。
		for owner in (u["eq_hots"] as Dictionary).keys():
			if battle._t >= float(u["eq_hots"][owner].get("until", 0.0)):
				continue
			if is_instance_valid(u.get("_heal_hot_spr_" + str(owner), null)):
				continue
			u["_hhot_owner"] = str(owner)
			battle._vfx.heal_hot_aura(u)


## 041 涨潮持续态 —— 同一条路子: 演出是**状态的函数**, 判据落在 `_ebb_until` 上。
## 用户 2026-09-14:「最好做一个 buff 持续期间的特效, 整个身体怎么样」。
func _tick_ebb_coat() -> void:
	for u in battle._units:
		if not u.get("alive", false):
			continue
		if battle._t >= float(u.get("_ebb_until", 0.0)):
			continue
		if is_instance_valid(u.get("_ebb_coat_spr", null)):
			continue
		battle._vfx.ebb_tide_coat(u)


func _tick_chill_mark() -> void:
	for u in battle._units:
		if not u.get("alive", false):
			continue
		if battle._t >= float(u.get("spd_dbf_until", 0.0)):
			continue
		if is_instance_valid(u.get("_chill_spr", null)):
			continue
		battle._vfx.chill_mark(u)


func _tick_shell_shade() -> void:
	for u in battle._units:
		if not u.get("alive", false) or not bool(u.get("shell_stealth", false)):
			continue
		if is_instance_valid(u.get("_shade_pool", null)):
			continue
		battle._shell_sys._fx.stealth_layers(u)


func _tick_follow_vfx() -> void:
	for i in range(battle._follow_vfx.size() - 1, -1, -1):
		var f: Dictionary = battle._follow_vfx[i]
		var spr = f["spr"]
		if not is_instance_valid(spr):
			battle._follow_vfx.remove_at(i)
			continue
		var u: Dictionary = f["unit"]
		if not u.get("alive", true):                # 目标已死 → 跟随特效随之消失
			spr.queue_free()
			battle._follow_vfx.remove_at(i)
			if f.get("mark", false): u["_mark_spr"] = null
			continue
		## ★「状态为真才挂着」(龟壳潜影 11-08): 读单位身上那个布尔字段(while_key), 变假就收 —— 与 until_key 同理, 不另起计时。
		if f.has("while_key") and not bool(u.get(str(f["while_key"]), false)):
			spr.queue_free()
			battle._follow_vfx.remove_at(i)
			var _wk: String = str(f.get("clear_key", ""))
			if _wk != "":
				u.erase(_wk)
			continue
		if f.get("mark", false) and battle._t > float(u.get("_mark_until", 0.0)):   # 锁定标记到期 → 移除
			spr.queue_free()
			battle._follow_vfx.remove_at(i)
			u["_mark_spr"] = null
			continue
		## ground: 贴地层(脚下暗影池)不跟单位高度走 —— 被击飞时影子留在地上
		var base: Vector3 = battle._world_pos(u["pos"], (0.0 if f.get("ground", false) else float(u.get("height", 0.0))) + float(f["h"]))
		if f.has("orbit_r"):                         # 绕身环绕(水晶叠层)
			var ang: float = float(f["orbit_a"]) + battle._t * float(f["orbit_spd"])
			base += Vector3(cos(ang) * float(f["orbit_r"]), 0.0, sin(ang) * float(f["orbit_r"]))
		spr.position = base
		## ★自推进帧动画(护盾六棱罩用的): 按**游戏时钟**算到第几帧, 放完自销。
		##   不用 tween 是因为 tween 走未钳制 delta(另一条钟), 跟随位置却是游戏钟 ——
		##   两条钟混着用正是 memory [[fb-second-clock-drops-events]] 那一类。这里只用一条。
		if f.has("anim_fps"):
			var _an: int = int(f.get("anim_n", 1))
			var _fr: int = int((battle._t - float(f.get("anim_t0", 0.0))) * float(f["anim_fps"]))
			if _fr >= _an:
				spr.queue_free()
				battle._follow_vfx.remove_at(i)
				continue
			spr.frame = maxi(0, _fr)
		## ★★【循环帧 + 到期自销】: 给「持续状态」用(022 的真火)。
		##   与上面 `anim_fps` 的区别: 那个是**放完一遍就销**, 这个是**循环播到状态结束**。
		##   到期判据读单位身上那个时间字段(`until_key`), 不另起第二条计时 ——
		##   memory [[fb-second-clock-drops-events]]: 两条钟必然丢事件。
		if f.has("loop_fps"):
			var _uk: String = str(f.get("until_key", ""))
			if _uk != "" and battle._t >= float(u.get(_uk, 0.0)):
				spr.queue_free()
				battle._follow_vfx.remove_at(i)
				var _ck: String = str(f.get("clear_key", ""))
				if _ck != "":
					u.erase(_ck)
				continue
			var _lf: int = int((battle._t - float(f.get("loop_t0", 0.0))) * float(f["loop_fps"]))
			spr.frame = _lf % maxi(1, int(f.get("loop_n", 1)))
		if f.get("pulse", false):
			spr.modulate.a = 0.32 + 0.16 * sin(battle._t * 3.2)   # 融合态光环呼吸脉冲

# 通用眩晕圈: 单位眩晕期间头顶 3 颗火花星水平绕转(镜头俯角自然渲成椭圆); 眩晕结束/死亡即撤.
# 每帧从 _tick_unit 调, 门=battle._t<stun_until → 任何来源的眩晕都自动带这圈(用户2026-07-11「做个眩晕通用特效」).
# 忍者冲击标记(用户2026-07-12·纯视觉层, 不改冲击机制): 每个"未被冲击过"(不在_ninja_dash_until 10s冷却里)的敌人头顶挂红色锁定标记; 忍者缩地闪到它→它进10s冷却→标记碎裂; 冷却结束→标记重现. 每帧全局调.
func _update_ninja_marks() -> void:
	var ninja_sides = {}
	for u in battle._units:
		if u.get("alive", false) and str(u.get("id", "")) == "ninja":
			ninja_sides[str(u.get("side", ""))] = true
	if ninja_sides.is_empty():
		return
	for o in battle._units:
		var is_enemy = false
		for ns in ninja_sides.keys():
			if str(o.get("side", "")) != ns:
				is_enemy = true; break
		var eligible: bool = is_enemy and o.get("alive", false) and not o.get("egg", false) and not battle._is_untargetable(o) and not battle._is_untouchable(o) and battle._t >= float(o.get("_ninja_dash_until", 0.0))   # §UNTOUCHABLE: 忍者冲不到训龟大师, 不给它挂可冲标记
		var spr = o.get("_ninja_mark_spr", null)
		var valid: bool = spr != null and is_instance_valid(spr)
		if eligible and not valid:
			var m = Sprite3D.new()
			m.texture = load("res://assets/sprites/vfx/ninja-mark.png")
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			m.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			m.shaded = false; m.transparent = true
			m.modulate = Color(1.0, 0.32, 0.32, 0.92)
			var mtw = float(maxi(1, int(m.texture.get_width())))
			m.pixel_size = (30.0 * battle.WS) / mtw
			m.position = battle._world_pos(o["pos"], float(o.get("height", 0.0)) + 1.9)
			battle._world.add_child(m)
			var pt = battle._reg_tween().bind_node(m).set_loops()
			pt.tween_property(m, "modulate:a", 0.5, 0.6).set_trans(Tween.TRANS_SINE)
			pt.tween_property(m, "modulate:a", 0.92, 0.6).set_trans(Tween.TRANS_SINE)
			battle._follow_vfx.append({"spr": m, "unit": o, "h": 1.9})
			o["_ninja_mark_spr"] = m
			o["_ninja_mark_pulse"] = pt
		elif not eligible and valid:
			o["_ninja_mark_spr"] = null
			var pulse = o.get("_ninja_mark_pulse", null)
			if pulse != null and is_instance_valid(pulse): pulse.kill()
			o["_ninja_mark_pulse"] = null
			battle._ninja_sys._ninja_mark_shatter(spr)

func _update_dot_floats() -> void:
	if battle._cam == null:
		return
	for u in battle._units:
		if not (u.get("_dot_float") is Dictionary):
			continue
		var df: Dictionary = u["_dot_float"]
		if df.is_empty():
			continue
		var dead: Array = []
		for bucket in df:
			var st: Dictionary = df[bucket]
			var node = st.get("node", null)
			if not is_instance_valid(node) or (node as Node).is_queued_for_deletion():   # 排队释放中的当作没了(释放落在哪一帧取决于一帧推几步)
				dead.append(bucket); continue
			## 逐帧直播播放端: 「桶结束 ⇒ 弹射飘字」只在采样步上判(服务器的渲染步就只在采样步跑, `@dot` 也只在采样步更新);
			##   采样步之间的那几帧只挪位置。否则 60 帧手机一步一判会多出飘字、低帧率会少(2026-10-20 实测 2430 / 2415)
			if battle._replay != null and battle._replay.player != null and not battle._replay.player.at_sample:
				pass
			elif not u.get("alive", false) or not battle._damage._dot_bucket_active(u, bucket):
				battle._damage._dot_float_flyaway(u, bucket, st)
				dead.append(bucket); continue
			var head = bar_anchor(battle, u, DOT_FLOAT_H)   # 比伤害飘字(2.2)与血条都高一截, 不挡血条; 与血条同一条镜头上方线(不被透视甩歪)
			if battle._cam.is_position_behind(head):
				(node as Control).visible = false; continue
			(node as Control).visible = true
			var screen: Vector2 = battle._cam.unproject_position(head)
			var slot: int = int(st.get("slot", 0))
			var xoff: float = 0.0 if slot == 0 else (-48.0 if slot == 1 else 48.0)
			var lbl = node as Label
			var tsz = battle._vfx._float_num_font().get_string_size(lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, float(lbl.get_theme_font_size("font_size")))
			lbl.position = screen - tsz / 2.0 + Vector2(xoff, 0.0)
		for b in dead:
			df.erase(b)

# ── 竹叶生命球 (1:1 回合制 _spawn_bamboo_orb 港到2.5D): 绿球从目标抛物线(3D高度弧)飞回竹叶龟 + 绿拖尾 + 落点爆 ──
const INK_LINE_W := 18.0   # 连笔墨线宽(码)
const INK_RIM_W := 32.0    # 墨线下面米白描边宽(码)

func _tick_ink_links() -> void:                                  # 每帧: 线跟着两只龟脚底走; 到期/死亡→断
	for i in range(battle._ink_links.size() - 1, -1, -1):
		var L: Dictionary = battle._ink_links[i]
		var a: Dictionary = L["a"]; var b: Dictionary = L["b"]
		if battle._t >= float(L["until"]) or not a.get("alive", false) or not b.get("alive", false):
			if is_instance_valid(L["spr"]): L["spr"].queue_free()
			battle._ink_links.remove_at(i); continue
		var spr = L["spr"]
		if not is_instance_valid(spr): continue
		var wf: Vector3 = battle._world_pos(a["pos"], 0.06)             # 贴地(脚底)
		var wt: Vector3 = battle._world_pos(b["pos"], 0.06)
		var seg: Vector3 = wt - wf
		var Lg: float = seg.length()
		if Lg < 0.01: continue
		var th: int = maxi(1, spr.texture.get_height())
		var tw_px: int = maxi(1, spr.texture.get_width())
		spr.pixel_size = (INK_LINE_W * battle.WS) / float(th)           # 线宽(11-05 10→18 码; 子节点米白描边见 _make_ink_link)
		spr.position = wf + seg * 0.5
		spr.rotation = Vector3.ZERO
		spr.rotation.y = -atan2(seg.z, seg.x)
		spr.scale = Vector3(Lg / (float(tw_px) * spr.pixel_size), 1.0, 1.0)

# ============================================================================
#  每帧: 3D 节点世界坐标更新 (XZ + 高度) + 影/环随高缩放淡 + Phase4 squash/闪白/bob
# ============================================================================
## 145 插倒(方案 A, 用户 11-26 晚): 0.08 秒倒到 KD_DEG → 滑行 + 躺到 KD_HOLD → KD_RISE 秒弹回(总长 < 眩晕 1 秒)
const KD_DEG := 70.0
const KD_FALL := 0.08
const KD_HOLD := 0.85   # 滑行 0.833 秒(先快后慢)滑完再起
const KD_RISE := 0.15
## 单位立绘材质换表: 贴图 + 帧网格一起给着色器(unit_ground_fade 按屏幕像素覆盖范围采样, 要知道帧格子才不串邻帧; 11-27 横纹)
static func set_unit_sheet(mat: Material, tex: Texture2D, hf: int, vf: int) -> void:
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("tex", tex)
		(mat as ShaderMaterial).set_shader_parameter("grid", Vector2(float(maxi(1, hf)), float(maxi(1, vf))))


static func knockdown_tilt(u: Dictionary, t: float) -> float:
	var t0: float = float(u.get("_kd_t0", -1.0))
	if t0 < 0.0:
		return 0.0
	var e: float = t - t0
	if e < 0.0 or e >= KD_HOLD + KD_RISE:
		return 0.0
	var k: float = clampf(e / KD_FALL, 0.0, 1.0) if e < KD_HOLD else 1.0 - clampf((e - KD_HOLD) / KD_RISE, 0.0, 1.0)
	k = 1.0 - (1.0 - k) * (1.0 - k)   # 倒得快、收得软
	return deg_to_rad(KD_DEG) * k * float(u.get("_kd_dir", 1.0))


func _update_world_transforms() -> void:
	for u in battle._units:
		if not u["alive"]:
			continue
		var spr: Sprite3D = u["sprite"]
		var shadow: Sprite3D = u["shadow"]
		var ring: Sprite3D = u["ring"]
		if not is_instance_valid(spr):
			continue
		# ★Phase4切片2b 渲染插值: 立绘/影/环用【上一步pos↔当前pos】按 battle._render_alpha lerp 的位置 → 消固定步长在高帧率下的卡顿。
		#   det 模式 alpha=1 ⇒ = 当前 pos(alpha=0 取的是 prev; det 不存 prev, 交互几帧后切 det 时 prev 是陈的)。朝向/last_x 仍用真 pos(朝向不卡)。
		var _rpos: Vector2 = (u.get("_prev_pos", u["pos"]) as Vector2).lerp(u["pos"] as Vector2, battle._render_alpha)
		var _rh: float = lerpf(float(u.get("_prev_height", u.get("height", 0.0))), float(u.get("height", 0.0)), battle._render_alpha)
		# 朝向: 有战斗目标→由_tick_unit锁定朝敌(死区防抖); 无目标→随移动方向(battle._face_by_motion, sim 步末尾); 初始左队朝右/右队朝左
		# ★渲染这里【只读】face_right(2026-10-04): 原来在这里按渲染帧位移写它, 而 sim 的兜底分支
		#   (hiding_system 小将火箭 / headless_system 镰刀, 目标向量退化时)读它 ⇒ sim 结果跟渲染频率挂钩。
		#   约定见文件头 RENDER_OWNED_KEYS; 门禁 verify_render_writeback。
		if u.get("is_trainer", false) and str(u.get("_appearance", "")) != "" and str(u.get("_appearance", "")) != "default":
			spr.flip_h = false   # 大师真4方向(帧表已含左右)·不镜像; 兜底单帧形象仍走下面翻转
		else:
			spr.flip_h = bool(u.get("face_right", str(u["side"]) == "left")) != battle._art_faces_right(u)   # 原图朝右的立绘取反(用户2026-07-17"建模左右反")
		# --- Phase4: squash/stretch 形变 + idle bob 高度微浮 (全从 base 起算, 不累积) ---
		var sq = battle._vfx._juice_scale_for(u)              # (sx, sy) 形变系数 (base=1,1)
		var bob = battle._vfx._juice_bob_for(u)               # idle 呼吸 Y 偏移 (米)
		# 立绘: XZ + Y(高度 + 落地基线抬升 + bob). billboard 自动朝镜头, 不翻 facing.
		spr.position = battle._world_pos(_rpos, _rh + battle.GROUND_LIFT + bob) + u.get("_bear_voff", Vector3.ZERO) + u.get("_atk_voff", Vector3.ZERO) + u.get("_slam_voff", Vector3.ZERO)   # 大熊扑击/砸地 + 近战踏步lunge + 过肩摔起跳(#7)·pos/height 走渲染插值
		var bs: Vector3 = u.get("spr_base_scale", Vector3.ONE)
		var gm: float = float(u.get("size_mult", 1.0))   # 体型倍率(石头岩层+2%/层); 从base起算不累积
		## 精英「吞噬」: 被吸收的目标逐渐缩小、染黑(_devour_k 0→1, elite_system 写)。
		var dv: float = clampf(float(u.get("_devour_k", 0.0)), 0.0, 1.0)
		var dvs: float = 1.0 - EliteSystem.DEVOUR_SHRINK * dv
		spr.scale = Vector3(bs.x * sq.x * gm * dvs, bs.y * sq.y * gm * dvs, bs.z)
		var _kdm = spr.material_override
		if _kdm is ShaderMaterial:
			var _kdt: float = knockdown_tilt(u, float(battle._t))
			if _kdt != 0.0 or u.has("_kd_t0"):
				(_kdm as ShaderMaterial).set_shader_parameter("tilt", _kdt)   # 145 插倒(方案 A)
		# 受击闪白: modulate 由【常驻体色】→ 过曝白线性插值 (flash_t/battle.JUICE_FLASH_SEC)。
		# ★底色从 `_body_tint` 读(默认白): 给"喝药金红体光"这类常驻体色一条通用通道 ——
		#   原来写死 Color.WHITE, 任何效果直接改 spr.modulate 都会被这行每帧盖掉(066 踩的)。
		var fl: float = clampf(u.get("flash_t", 0.0) / battle.JUICE_FLASH_SEC, 0.0, 1.0)
		var _base_tint: Color = u.get("_body_tint", Color.WHITE)
		_base_tint = _rum_glow(u, _base_tint)
		if dv > 0.0:
			var dk: float = 1.0 - EliteSystem.DEVOUR_DARKEN * dv
			_base_tint = Color(_base_tint.r * dk, _base_tint.g * dk * 0.9, _base_tint.b * dk * 0.9, _base_tint.a)
		spr.modulate = _base_tint.lerp(u.get("flash_col", battle.JUICE_FLASH_COLOR), fl)
		if str(u.get("id","")) == "ghost" and battle._t < float(u.get("phase_until", 0.0)):   # 虚化态本体(用户2026-07-11): 半透明+忽隐忽现幽紫 + 残影拖尾
			spr.modulate = Color(0.78, 0.62, 1.0, 0.34 + 0.14 * sin(battle._t * 9.0))
			if battle._t - float(u.get("_phase_ai_t", -1.0)) >= 0.08:
				u["_phase_ai_t"] = battle._t
				battle._vfx.phase_afterimage(spr)
		if battle._t < float(u.get("_kris_until", 0.0)):   # 113 弯匕攻速暴涨(11-25 用户「金色纹风可以，但是我觉得还不够明显」): 身体金光快闪 + 金色残影往身后飘
			if battle._t - float(u.get("_kris_ai_t", -1.0)) >= 0.05:
				u["_kris_ai_t"] = battle._t
				FlightItemVfx.haste_afterimage(battle, spr, bool(u.get("face_right", str(u.get("side", "left")) == "left")))
		if bool(u.get("shell_stealth", false)):   # 龟壳潜影(11-08 晚): 暗紫半透明剪影 + 慢呼吸; 受击闪色照常叠上去(吃范围伤害不破隐, 也看得出挨了)
			spr.modulate = ShellVfx.shade_tint(battle._t).lerp(u.get("flash_col", battle.JUICE_FLASH_COLOR), fl)
		if bool(u.get("_smoke_hidden", false)) and battle._t < float(u.get("untargetable_until", 0.0)):   # 100 烟雾弹潜行(11-24): 灰蓝半透明, 攻击即现形
			spr.modulate = Color(0.72, 0.8, 0.95, 0.38).lerp(u.get("flash_col", battle.JUICE_FLASH_COLOR), fl * 0.5)
		if bool(u.get("_ninja_veil", false)) and battle._t < float(u.get("untargetable_until", 0.0)):   # 115 暗影忍者隐身(11-25): 暗紫半透明; 影袭化烟那 0.3 秒整个看不见
			spr.modulate = Color(0.5, 0.38, 0.85, 0.0 if bool(u.get("_ninja_gone", false)) else 0.36).lerp(u.get("flash_col", battle.JUICE_FLASH_COLOR), fl * 0.5)
		# 影/环: 跟 XZ 不跟 Y (贴地), 随高度缩小变淡 (从各自基准 scale 起算, 召唤体影更小)
		## ★演出抬高(`_slam_voff`, 过肩摔 / 双头跃起…)也算离地高度(2026-10-24 过肩摔体检 B7: 原来只读 height, 腾空 5 米影子照旧满大)。
		var _lift_h: float = _rh + maxf(0.0, float((u.get("_slam_voff", Vector3.ZERO) as Vector3).y))
		var s: float = 1.0 - clampf(_lift_h / 3.0, 0.0, 0.7)
		if is_instance_valid(shadow):
			var base_sc: Vector3 = u.get("shadow_base_scale", battle.SHADOW_BASE)
			shadow.position = battle._world_pos(_rpos, 0.02)
			# 影也随 squash 横向张缩 (压扁→影变宽, 拉长→影变窄) 加重量感
			shadow.scale = Vector3(base_sc.x * s * sq.x * gm, base_sc.y * s * gm, base_sc.z * s)   # 影随体型一起涨
			shadow.modulate.a = battle.SHADOW_BASE_A * s
		# 接触核影: 紧贴脚下, 离地越高越快淡出(腾空=脚离地, 核影该消失) → 强化"踩地"
		var contact = u.get("contact", null)
		if is_instance_valid(contact):
			var cbase: Vector3 = u.get("contact_base_scale", battle.CONTACT_BASE)
			var cs: float = 1.0 - clampf(_lift_h / 1.2, 0.0, 1.0)   # 比外影更快随高度收
			contact.position = battle._world_pos(_rpos, 0.028)
			contact.scale = Vector3(cbase.x * cs * sq.x, cbase.y * cs, cbase.z * cs)
			contact.modulate.a = 0.0   # 隐藏接触核影(用户"只留影子")
		if is_instance_valid(ring):
			ring.position = battle._world_pos(_rpos, 0.015)
		if int(u.get("_ow_drained", 0)) > 0:   # 136 千面: 在千变世界被偷过属性 ⇒ 身体发灰(11-29 起拽进去只偷一次 ⇒ 一次就灰 35%, 被两件千面偷封顶 45%; 一路有效)
			spr.modulate = spr.modulate.lerp(Color(0.52, 0.48, 0.62, spr.modulate.a), minf(0.45, 0.35 * float(u["_ow_drained"])))
		if u.has("_ven_until") or u.has("_downed_pose"):
			AttackRhythm.downed_pose(battle, u)   # 倒地复活: 身体倒下 → 趴着 → 起身(11-27)
		if battle._t < float(u.get("_ven_until", -1.0)):   # 134 威尼斯 / 棕色筹码复活: 倒下时身体灰白, 2.5 秒里随血量回色
			var vk: float = clampf((battle._t - float(u.get("_ven_t0", battle._t))) / maxf(0.1, float(u["_ven_until"]) - float(u.get("_ven_t0", 0.0))), 0.0, 1.0)
			spr.modulate = Color(1.5, 1.55, 1.7, 0.3 + 0.7 * vk).lerp(spr.modulate, vk * vk).lerp(u.get("flash_col", battle.JUICE_FLASH_COLOR), fl * 0.5)   # 苍白半透明魂体, 随血量变实(往近白色乘在绿身上看不出, 11-26 录像量过)
		if bool(u.get("_ghost_hidden", false)) and battle._t < float(u.get("untargetable_until", 0.0)):   # 132 鬼面潜行(11-26): 暗红紫半透明, 攻击现形
			spr.modulate = Color(0.62, 0.3, 0.55, 0.34).lerp(u.get("flash_col", battle.JUICE_FLASH_COLOR), fl * 0.5)
		if battle._equip_sys._mask_sys.ow_hidden(u):   # 136 千面【里世界】: 不在观众正在看的那个世界 ⇒ 本体 / 影子都隐去(血条在下面那段隐)
			spr.modulate.a = 0.0
			if is_instance_valid(shadow):
				shadow.modulate.a = 0.0

# ============================================================================
#  §JUICE — Phase4 商业级打击感 (squash&stretch / 闪白 / 顿帧 / 震屏 / idle bob / 粒子)
#  统一态机: 触发函数只置"剩余秒"字段, 每帧 battle._vfx._juice_decay 自减, 视觉由 battle._vfx._juice_scale_for/
#  battle._vfx._juice_bob_for + _update_world_transforms 重建 → 复原干净(scale/modulate 都回 base, 无漂移).
# ============================================================================

# 震屏每帧推进: 衰减幅度 + 伪随机偏移镜头, 归零时精确复位到缩放后基准
func _update_camera_shake(delta: float) -> void:
	if battle._cam == null or not is_instance_valid(battle._cam):
		return
	if battle._shake_amp <= 0.0001:
		battle._shake_amp = 0.0
		battle._cam.position = battle._cam_zoom_base
		return
	battle._shake_t += delta
	battle._shake_amp = battle._shake_amp * exp(-battle.JUICE_SHAKE_DECAY * delta)   # 指数衰减
	# 伪随机偏移 (sin/cos 不同频 → 不规则); 横/竖各一份, 不动深度 z
	var ox: float = sin(battle._shake_t * battle.JUICE_SHAKE_FREQ * TAU) * battle._shake_amp
	var oy: float = cos(battle._shake_t * battle.JUICE_SHAKE_FREQ * 0.81 * TAU + 1.3) * battle._shake_amp
	battle._cam.position = battle._cam_zoom_base + Vector3(ox, oy, 0.0)

# 触发震屏: 取较大幅度叠加(封顶), 重置相位让新事件抖得明显
# 血条/龟能 overlay: 每帧 unproject 单位头顶 → 屏幕像素 (跟随)
func _update_overlay() -> void:
	if battle._cam == null:
		return
	if battle._dl_hud != null and is_instance_valid(battle._dl_hud):
		battle._dl_sys._dl_update_hud()
	battle._info_sys._update_team_panels()   # 头像框栏: 每帧刷 HP 条 / 死亡变暗 / 选中高亮
	for u in battle._units:
		var root = u.get("bar_root", null)     # ★合成单位可能没这个键
		if not is_instance_valid(root):
			continue
		if not u["alive"]:
			root.visible = false
			continue
		if battle._equip_sys._mask_sys.ow_hidden(u):   # 136 里世界: 不在观众正在看的世界 ⇒ 血条也隐
			root.visible = false
			u["_ow_bar_hid"] = true
			continue
		elif bool(u.get("_ow_bar_hid", false)):
			u["_ow_bar_hid"] = false
			root.visible = true
		# HpBar 组件刷新 (HP/护盾/受击红trail+白闪/刻度全自带, 1:1 回合制血条).
		#   update_state 读 u 的 maxHp/hp/shield 字段; 召唤体也是同 HpBar (无护盾段则自然不画).
		var hb = u.get("hp_bar", null)
		if hb != null and is_instance_valid(hb):
			# ★★敌我配色跟随【有效阵营】, 不是 spawn 时那一下。
			#   HpBar.setup(side == "left") 只在 _make_unit 里调过一次, 之后再没人改 ——
			#   于是被驯服归顺我方的龟, 血条【一直是敌方红】。逻辑上它已经是我方
			#   (不打我方、打原队、进我方幸存名单), 唯独玩家看到的还是敌人色。
			#   探针实测: tamed_side=left / _eff_side=left, 而 hp_bar.is_ally 仍是 false。
			## 看的人是 B(周六配对局回放 / 直播)⇒ 「我方」是右边(ReplayRecorder.my_side); 其余与改之前相同(左)
			var _ally_now: bool = (battle._eff_side(u) == ReplayRecorder.my_side(battle))
			if hb.is_ally != _ally_now:
				hb.is_ally = _ally_now
				hb.queue_redraw()      # is_ally 只在 _draw 里读, 不主动重绘就要等下一次脏才变色
			u["_auraEnergy"] = u.get("store_energy", 0.0)   # 镜像→Hp条资源条(储能/怒气/星能/泡泡, 字段对齐回合制端口)
			u["_lavaRage"] = u.get("rage", 0.0)
			u["_starEnergy"] = u.get("star_energy", 0.0)
			u["bubbleStore"] = u.get("bubble_store", 0.0)
			u["_stoneDefGained"] = float(u.get("base_def", 0.0)) - float(u.get("stone_init_def", u.get("base_def", 0.0)))
			u["_initDef"] = float(u.get("stone_init_def", u.get("base_def", 0.0)))
			hb.update_state(u)
			var lvb = u.get("level_badge", null)   # 036温泉蛋临时升级→等级框数字实时跳
			if lvb != null and is_instance_valid(lvb) and lvb.get_child_count() > 0:
				(lvb.get_child(0) as Label).text = str(battle._effective_level(u))
		# 龟能条 (实时资源; 召唤体的 en_fill 默认 hide, 自带龟能的除外 —— 见下)
		var enf = u.get("en_fill", null)
		if enf != null and is_instance_valid(enf):
			## ★★【自带龟能的召唤物】走自己那条账, 不走技能冷却。
			##   由来(用户 2026-09-03:「为什么我没看到龟能条」): 斧头 096 是召唤物,
			##   自带一条 140 点的 `energy`/`maxEnergy`(`axe_system.summon`), 攒满放主动。
			##   而这里原来**只认 `active_skills` + `skill_cd`** ⇒ 斧头的 prog 恒 0;
			##   `battle_spawn:853` 又把通用召唤体的 en_fill 直接 `visible=false`,
			##   `axe_system` 里**零处** unhide ⇒ 既没条、也没人画。两个 bug 叠在一起。
			##
			## ★为什么把"显不显示"和"填多少"合到同一个条件里:
			##   这个 bug 的形状就是二者分裂(一处 hide、另一处不填, 各自看都"没错")。
			##   让**同一个事实**(自带龟能)同时决定两件事, 就不会再分裂出第三种状态。
			##   同族: 2026-07-17 用户「随从我都没看到技能龟能」也是这条路, 当时只在
			##   `battle_spawn:736` 对随从点对点 unhide 了一次 —— 手抄的副本必然落后
			##   (memory [[fb-hand-rolled-copies-drift]]), 斧头是后加的就又漏了。
			##
			## ★判据用 `is_summon` 把【演示假人】挡在外面: `battle_spawn:197` 给带技能的
			##   demo 假人也写 `maxEnergy` 并直接灌满, 只判 `maxEnergy > 0` 会让它们的
			##   龟能条恒满(那是真龟, 该走下面的技能冷却那条)。
			var own_max := float(u.get("maxEnergy", 0.0))
			if u.get("is_summon", false) and own_max > 0.0:
				if not enf.visible:
					enf.visible = true
				enf.size.x = battle.BAR_W * clampf(float(u.get("energy", 0.0)) / own_max, 0.0, 1.0)
			elif enf.visible:
				# 进度 = 最快要冷却好的那个技的进度 (1 - 剩余/总; 即"下一招"的充能条)
				var prog = 0.0
				var cds3: Dictionary = u.get("skill_cd", {})
				for s in u.get("active_skills", []):
					var st = str(s)
					if not battle._IMPL_SKILLS.has(st):
						continue
					var base = battle._skill_cd(u, st)
					var p = 1.0 - clampf(float(cds3.get(st, base)) / maxf(0.1, base), 0.0, 1.0)
					if p > prog:
						prog = p
				enf.size.x = battle.BAR_W * prog
		# 头顶世界坐标 → 屏幕 (bar_head_h 可按单位覆写·大单位如海盗船抬高)
		## ★血条跟着演出抬高走(`_slam_voff`, 2026-10-24 过肩摔体检 B7: 原来腾空时立绘升到血条上方、血条留在地面)。
		var head = bar_anchor(battle, u)   # 沿镜头上方抬, 画面上落在人物正上方(11-20, 见 bar_anchor)
		if battle._cam.is_position_behind(head):
			root.visible = false
			continue
		root.visible = true
		var screen: Vector2 = battle._cam.unproject_position(head)
		var _bx: float = battle.BAR_W * 0.5
		if is_instance_valid(u.get("level_badge", null)):
			_bx -= BADGE_SHIFT   # 补偿等级牌左突(bw13+3 的一半), 让「牌 + 血条」整体居中在人物上(原来只有蛋这么做; 11-20 全体单位)
		root.position = screen - Vector2(_bx, 8)   # 居中 (条宽 battle.BAR_W)

# ============================================================================
#  灭队判定 + 结算横幅 (复用 2D _check_end; 赛季结算 Phase 3 接 GameState)
# ============================================================================
## 战斗信息面板里那段技能/被动描述 —— 占位符按【当前属性】算成数字。
##
## ★★2026-10-02 换成 `render_bbcode`。原来是 `render_plain` + `_strip_html`
##   —— 也就是把渲染管线刚上好的颜色 / 内联属性图标【原场扒掉】。
##   而收这段字的控件本来就是 `RichTextLabel` + `bbcode_enabled`
##   (`info_panel.gd` 的描述浮层) ⇒ 只是一直没人喂它 BBCode。
##   同一句「造成 40 物理伤害」在图鉴/背包/商店是彩色带图标的,
##   一进战斗面板就变成一片白字。
## ★不再调 `_strip_html`: `render_bbcode` 内部已经把 HTML 转成 BBCode
##   并解过实体(`html_to_bbcode` → `_decode_entities`), 再扒一遍会把
##   `[color=...]` 之外的标签干掉——且 `<[^>]*>` 那条正则对 BBCode 本来就不生效。
## ★字号走 `SKILL_TEXT_FS` —— 它就是 `info_panel._show_detail` 里描述正文的
##   `normal_font_size`。对不上内联图标就会比字大一圈。
func _render_skill_text(tpl: String, u: Dictionary, sk: Dictionary) -> String:
	if tpl == "":
		return ""
	if battle.SkillText == null:
		return battle._strip_html(tpl)
	return battle.SkillText.render_bbcode(tpl, u, sk if sk is Dictionary else {}, SKILL_TEXT_FS)

## 详情面板【属性行】的单一事实源 —— 建面板和每帧刷新都走这一个函数,
## 所以两边不可能漂移(加属性只改这里一处)。返回 [[图标路径, 文本, 颜色], ...]。
##
## ★核心 7 项恒显示; 其余"有值才显示"(0 的不占位, 免得面板一片 0)。
## ★不要用 emoji 当图标 —— 本项目已「全去emoji(根治绿块+跨平台一致)」, 没图标就留空占位。


## 海盗·朗姆酒的【暖色酒气护光】。
##
## ★2026-08-26 之前这个效果**根本不存在**: `pirate_system.gd:60` 写了 `rum_glow_until`,
##   而全仓**零处读它** —— 一个写了没人消费的标记(memory [[fb-write-without-reader-and-fake-gates]])。
##   两处评审台注释却都写着"看到暖色酒气护光", 于是"看不见"会被当成配置没配对, 而不是效果没做。
##
## ★接法: **渲染层直接读那个旗子**, 不新开状态、不写 `_body_tint`。
##   这样就没有"谁负责清掉"的问题 —— 时间一到自然就没了, 也不会在换路/死亡时残留。
##   (`_body_tint` 那条通道留给需要跨帧累积的效果, 比如喝药金红体光。)
##
## ★不做"一出生就线性淡出"(memory [[fb-vfx-defect-families]] 的淡出病):
##   前 70% 满亮、后 30% 才收 —— 否则 6 秒的效果实拍出来是一路发灰。
func _rum_glow(u: Dictionary, base: Color) -> Color:
	var until: float = float(u.get("rum_glow_until", 0.0))
	if battle._t >= until:
		return base
	var left: float = until - battle._t
	var k: float = clampf(left / (RUM_GLOW_SEC * RUM_GLOW_FADE), 0.0, 1.0)   # 只在最后 30% 里收
	## 轻微脉动 —— 酒气是"暖"不是"闪", 幅度压到 8%, 别做成告警灯。
	var puls: float = 1.0 + RUM_GLOW_PULSE * sin(battle._t * 4.0)
	return base.lerp(RUM_GLOW_COLOR, clampf(RUM_GLOW_AMT * k * puls, 0.0, 1.0))


## 035 黄铜齿轮【进账深海币】的头顶金币: 跟着携带者走 + 循环切帧 + 往上飘, 到寿自销。
## ★走游戏钟(`battle._t`), 不挂 tween —— tween 走未钳制真实 delta, 与战斗钟是两条钟。
func _tick_coin_fx() -> void:
	for i in range(battle._coin_fx.size() - 1, -1, -1):
		var f: Dictionary = battle._coin_fx[i]
		var spr = f["spr"]
		if not is_instance_valid(spr):
			battle._coin_fx.remove_at(i)
			continue
		var age: float = battle._t - float(f["t0"])
		if age < 0.0:
			spr.visible = false          # 错峰: 还没轮到这一枚
			continue
		spr.visible = true
		var life: float = battle._vfx.COIN_LIFE
		if age >= life:
			spr.queue_free()
			battle._coin_fx.remove_at(i)
			continue
		var u: Dictionary = f["unit"]
		var at2d: Vector2 = (u["pos"] as Vector2) if u.get("alive", false) else Vector2.ZERO
		if u.get("alive", false):
			spr.position = battle._world_pos(at2d + Vector2(float(f["xoff"]), 0.0),
				float(f["h0"]) + battle._vfx.COIN_RISE * (age / life))
		spr.frame = int(age * battle._vfx.COIN_FPS) % battle._vfx.COIN_FRAMES
		## ★只在最后 25% 才淡 —— 一出生就线性淡出是"淡出病"(实拍会读成一团土黄)
		spr.modulate = Color(1, 1, 1, 1.0 if age < life * 0.75 else (1.0 - (age - life * 0.75) / (life * 0.25)))
