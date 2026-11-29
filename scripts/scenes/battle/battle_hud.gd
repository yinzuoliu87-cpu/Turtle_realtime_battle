class_name BattleHud
extends RefCounted
const RemotePoolRef := preload("res://scripts/net/remote_pool.gd")   # 阵容同步的失败留痕(结算屏一行)

const RemotePoolS = preload("res://scripts/net/remote_pool.gd")
const TutorialGuide := preload("res://scripts/scenes/TutorialGuide.gd")   # 教程锚点: vis_rect(结算屏淡入完才挖洞)

## 结算屏等"阵容已上传"回执的轮询节奏。总等待 = 0.4 × 20 = 8 秒,
## 比 RemotePool.TIMEOUT_SEC(6 秒) 略长 —— 请求要么在这之前回来, 要么已经放弃了。
const UPLOAD_FLASH_POLL := 0.4
## 常驻界面(两侧队伍卡片 / 顶栏 / 计时盘 / 战报按钮 / 日志)画在战斗飘字(0)上面(11-22 全场排查):
##   它们与飘字同在 _ui_layer、z 都是 0 ⇒ 后冒的飘字画在上面, 战场边上打出来的伤害 / 治疗数字压住卡片上的装备与头像
##   (探针 tests/probes/_probe_cover_sweep)。取 2: 仍在装备闪屏(3)与信息面板(15)之下, 不改它们原来盖住全部界面的样子。
##   层级: 飘字 / 血条 / 头顶徽章 0 < 常驻界面 2 < 装备闪屏 3 < 信息面板 15 < 技能小卡 16 < 顶栏弹层 19~20 < 结算 / 换路幕布 50。
const HUD_Z := 2
const UPLOAD_FLASH_TRIES := 20

const _P2T_HUD := preload("res://scripts/gamedata/phase2_types.gd")   # 羁绊 chips 的类型图标
## 局内羁绊 chip 的字号与【行内类型图标】边长。
## ★图标 16 而不是跟着字号 13: 源图 32×32 硬边像素画, 只有 16(1:2)/32(1×) 落在像素网格上,
##   13 会把硬边插值糊掉。16 也正好 ≥ 13px 字的行高 20 里放得下。
const SYN_CHIP_FONT_PX := 13
const SYN_CHIP_ICON_PX := 16
const _P2C_HUD := preload("res://scripts/gamedata/phase2_config.gd")   # A5: 结算屏配额读数取 RANKED_QUOTA
## 战斗HUD/面板构建与显示: UI层/暂停/日志/统计/编辑笔刷/队伍头像框/胜负横幅/点龟详情面板/触控盘·纯UI
## 类内名不变;外部名加 battle.

# ★结算页「前往商店」(2026-08-03)。抽成常量【不是为了复用】——是为了让门禁能验:
#   按钮回调是个 lambda, 从外面看不见它跳去哪; 路径写错(改名/挪目录)时按钮照样长出来,
#   点下去才发现是空的。常量让门禁能 ResourceLoader.exists() 真去查这个场景在不在。
const SHOP_SCENE := "res://scenes/Shop.tscn"
const SHOP_BTN_TEXT := "前往商店"
## 战后结算屏(三页)的本体 —— 2026-10-04 从本文件拆出去(本文件离 3000 行上限只差几行)
const SettleScreenS := preload("res://scripts/scenes/battle/settle_screen.gd")
## 服务器裁判(2026-10-19): 周六看自己那一场 = 放完走正常结算屏(服务器的结果)。
const _RW := preload("res://scripts/systems/replay/referee_watch.gd")
const StreamWatchS := preload("res://scripts/systems/replay/stream_watch.gd")   # 逐帧直播入口(会话 current: kind / 服务器结果)
const _RL := preload("res://scripts/systems/replay/referee_live.gd")   # 跟播自己那一局(2026-10-29): 收尾等结果的上限 / 等不到时回主菜单
## 顶部栏的头像/名字/路点/计时牌/加时/团灭/蛋碎那一层(2026-10-07 拆出去: 本文件只留血条本体)
const TopbarStatusS := preload("res://scripts/scenes/battle/topbar_status.gd")
## 好友切磋对局里左下角那颗「退出」(2026-11-19 用户「切磋这个按钮应该做吧」; 只在切磋, 正式对局局内不放退出)
const SparExitS := preload("res://scripts/scenes/battle/spar_exit.gd")
var spar_exit: SparExitS = null

## 第二行资源条的节点引用 —— 每帧按下标对位改数, 不重建节点。
## ★存在 hud 这个 RefCounted 上而不是主战斗文件里: 主文件有 arch_budget 冻结的行数台账,
##   往上帝文件加成员就是在往那笔欠债上加; 而这几行只有面板用得着, 本就该待在面板这边。
var _info_res_rows: Array = []

## 结算卡那个 VBox(标题~战报) 与战报表底下那行提示。
## ★为什么存引用而不每次现找: `settle_inner_avail` 要拿卡片最小高当减数,
##   现找就得再写一遗“怎么从滚动容器走到卡片”的树结构知识 —— 那就是第二份副本。
## 当前这一屏结算(settle_screen.gd 的实例)。门禁/探针从这里拿页与按钮。
var _settle: Control = null


## 被动技能 id → 圆盘图标。
## ★为什么单列一张: battle.TRAINER_SKILLS 只收【主动技】, 被动的图标一直只存在
##   TrainerConfigScene.SKILLS 里 —— 战斗侧取不到, 于是 get("",{}) 回落成钩锁图标,
##   这就是"选了魔法石局内还是钩锁图标"的根因。门禁 verify_trainer_skills 焊两张表一致。
const PASSIVE_ICONS := {
	"magic_stone": "res://assets/sprites/vfx/magic-stone-icon.png",
}

var battle

func _init(b) -> void:
	battle = b

func _build_ui_layer() -> void:
	battle._ui_layer = CanvasLayer.new()
	battle._ui_layer.name = "UIOverlay"
	if OS.has_environment("VFXISO"): battle._ui_layer.visible = false   # 纯特效隔离: 藏UI层(血条/飘字/头顶)
	battle._ui_layer.layer = 10
	battle.add_child(battle._ui_layer)
	# 屏幕暗角 (vignette): 铺满屏一张 radial 渐变 (中心透明→四角压暗) → 聚焦中心战斗, 收边氛围.
	#   作 battle._ui_layer 首个子 → 在 3D 之上、其余 UI(标题/血条/飘字)之下, 不挡可读性.
	if not OS.has_environment("NOVIG"):
		var vig = ColorRect.new()
		vig.name = "Vignette"
		vig.set_anchors_preset(Control.PRESET_FULL_RECT)
		vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vig.material = battle._make_vignette_material()   # canvas shader: 按 UV 半径算暗角 alpha (RGB 正确, 不露灰)
		battle._ui_layer.add_child(vig)
	# ★左上角那行开发期标题「2.5D 实时战斗 · 3v3(左队 vs 右队)」已删(用户 2026-07-30)。
	#   它是开发期自证用的, 正式对局里没信息量, 而且【正是它把 PK 条限死在 600 宽】——
	#   条要避开它才能不重叠。删掉后条才有空间加宽到格斗游戏那个比例。
	## ★路名计时牌(battle._dl_hud)、三路点、加时徽章都由 PK 条里的 topbar_status 建(2026-10-07 顶部栏重做):
	##   它们摆在 VS 下面, 跟着条的宽度走; 换视口时随条一起重建(原来是这里单独建一块牌子)。
	_build_pk_bar()   # 顶部双方总血量 PK 条 (用户2026-07-30 需求1)
	_build_topright_btns()   # 📊 统计 (原 ⏸暂停/📜日志 已移除·用户2026-07-30; 🏳 投降 2026-10-19 移除)
	if Spar.is_active():
		spar_exit = SparExitS.new(battle)
		spar_exit.build()


## 右上角顶栏按钮.
##
## ★用户 2026-07-30:「战斗日志按钮移除掉，暂停按钮移除掉，局内不再有退出去或暂停的按钮了，
##   新增投降按钮，点击后有确认认输的提示框」。
##   方案书 docs/plans/20260730b-局内HUD改造+大师审核+地图提升.md
##
## 移除的连带影响(不只是"删两个按钮" —— 方案书 §4.2 穷举了 11 处):
##   · "退出去"原本【只存在于暂停面板里】(🏠返回菜单 / ⚔重开) → 一并消失, 逃生口改为投降
##     (★2026-10-19 用户「投降不要了」: 投降也删了。计分对局里 ESC 回主菜单 = 中途退出, 下次进主菜单自动补打完结算)
##   · _CamInputRelay 是【纯粹为暂停而存在】的 ALWAYS 中继(暂停时根节点 PAUSABLE 收不到
##     _unhandled_input) → 暂停没了它就是死代码, 已删
##   · _toggle_pause 里"清拖动/捏合脏态"那段曾搬成 battle._clear_input_dirty() 由投降确认框接管;
##     2026-10-19 投降删掉后它没有调用者了, 一并删除(verify_cam_pan 那一条同时撤掉)。
##
## 日志(U3): 只删按钮, _log()/_log_panel/_toggle_log 全保留 —— _log() 被战斗各处调用,
##   且 verify_battle_ui B 组守着它。📜 按钮只在调试场(DEBUG_EDIT)下出现, 正式对局没有。
func _build_topright_btns() -> void:
	## ★2026-10-06 用户「我们现在也不应该有日志这个东西了」: 调试场那枚「日志」键也删了 ——
	##   正式对局早在 2026-07-30 就没有; 这里是最后一处。_log()/_toggle_log 内部仍保留(战斗各处在调、verify_battle_ui B 组守着)。

	# ★★2026-07-31 修「手机上投降键重合在血条上」(用户报)。
	#   原来两个键写死 x=1148 / 1208 —— 而 project.godot 是 stretch/aspect="expand":
	#   【视口尺寸随窗口宽高比变】, 而 PK 条是【顶部居中·宽 960】。
	#   ★2026-08-01 修正这条注释里的模型: 原文写"高固定 720, 宽 = 720×比例" —— 只对了一半。
	#     expand 锁的是【受限的那一轴】: 比 16:9 宽才锁高 720 让宽变大(手机横屏是这种);
	#     比 16:9 窄则【锁宽 1280 让高变大】(iPad 4:3 → 1280×960, 折叠屏 1:1 → 1280×1280)。
	#     所以视口宽【永远 ≥1280】, 下面那句"iPad 4:3 视口只有 960 宽"也是同一个误解 ——
	#     实测(tests/probes/_probe_ui_layout.gd)是 1280×960。按错模型推理会把适配方向做反。
	#   实算重叠量:
	#       16:9  视口 1280 → PK 右缘 1120, 键左缘 1148 → 不重叠(所以我在 PC 上看不出来)
	#     19.5:9 视口 1560 → PK 右缘 1260, 键左缘 1148 → ★重叠 112 px
	#       20:9 视口 1600 → PK 右缘 1280, 键左缘 1148 → ★重叠 132 px
	#   → 改成【按右边缘 + 安全区反算】, 与法术圆盘同一套做法(SafeArea.margins)。
	var _pos: Dictionary = _topright_positions()

	## ★2026-09-28 叫「战报」不叫「伤害统计」——「统计」是后台报表的说法, 玩家心里
	##   问的是"这场打得怎么样"。浮层自己的名牌、这个 tooltip、结算屏那张表**三处同名**
	##   (原来是 无标题 / 伤害统计 / 战斗数据 三个名字指同一件事)。
	_stats_btn = _mk_icon_btn(ICON_STATS, _pos["stats"], "战报")
	_stats_btn.pressed.connect(battle._on_dmg_stats_toggle)
	_stats_btn.z_index = HUD_Z
	battle._ui_layer.add_child(_stats_btn)

	## ★2026-10-19 用户「投降不要了」: 认输键与确认框整个删掉(服务器算的对局里没有投降)。
	##   这一格(战报键正下方)空出来, 教程的「跳过教程」照旧摆在这里(`tutorial_skip_slot`)。
	_build_log_panel()


## ── PK 条状态(2026-07-30 从主战斗文件搬进来) ──
## ★为什么住这儿: 这些字段【只有本文件用】。原本放在主场景纯粹是我图省事,
##   而主文件有 arch_budget 行数警戒线 —— 加这 20 多行直接把它顶红了(8616>8600)。
##   规则是"先拆出去"不是抬台账, 而这里本来就是它们该在的地方。
var _pk_bar: Control = null
var _stats_btn: Control = null      # 右上"战报"键 —— 存起来是为了 on_viewport_resized 能重摆它
var _pk_fill_l: Control = null             # 我方填充(绿)。★类型是 Control 不是 ColorRect ——
                                           #   主条现在是 TextureRect(竖向渐变·体积感做进斜切四边形里), 副条仍是 ColorRect
var _pk_fill_r: Control = null             # 敌方填充(紫)。同上: 主条 TextureRect / 副条 ColorRect
var _pk_lab_l: Label = null
var _pk_lab_r: Label = null
var _pk_base_l: float = 0.0                # 当前分母(=该侧计数单位 maxHp 之和·含已死)。留给门禁/调试看
var _pk_base_r: float = 0.0
var _pk_w_cur: float = PK_W                # 本次建条时的实际【总宽】(窄屏会小于 PK_W)
## 本次建条时的实际【单段宽】。★★2026-08-01: 原来条内 11 处全在用常量 PK_SEG/PK_W 摆位,
## 而外框已经会随窄屏收缩(见 _build_pk_bar 的 _w) —— 于是【框缩了、内容没缩】:
##   iPad 10 (4:3·视口 960) 外框 680 / 内容 948 → 溢出 268px;  折叠屏 1:1 (720) 溢出 508px。
##   16:9 及更宽的手机恰好都 ≥1280 ⇒ 外框正好等于 PK_W, 所以这个 bug 一直没暴露。
## 现在条内一律用这两个运行时值, 常量只当"上限"。
var _pk_seg_cur: float = PK_SEG
var _pk_egg_w: float = 0.0                 # 蛋副条单段宽(= 段宽 - 百分比斜牌 - 间距)
var _pk_fenced := {"left": true, "right": true}   # 各侧蛋围栏还在不在(topbar_status 按它压暗/呼吸)
var _topbar = null                         # topbar_status.gd 实例(随 PK 条一起建/重建)
var _pk_lane: String = ""                  # 上一次采样时的路 id —— 换路才把两条拉回 100%(原来按"计数单位数变了"判, 会被中途增减单位误触发)
## (已删 _pk_count —— 原来靠"计数单位数变了"判换路, 会被【任何中途增减计数单位】误触发,
##  表现就是两条莫名满格。改用 _pk_lane 按路 id 判, 见 _pk_refresh。)
var _pk_acc: float = 0.0                   # 采样累加器(0.1s 扫一次 _units, 别每帧扫)
var _pk_target_l: float = 1.0              # 左侧【占自己开场基线】的比例 → 决定蓝段长度
var _pk_target_r: float = 1.0              # 右侧同理 → 红段长度
var _pk_shown_l: float = 1.0               # 逐帧向 target 平滑(群伤瞬间不抽搐)
var _pk_shown_r: float = 1.0
var _pk_trail_l: ColorRect = null          # damage trail 残影: 掉血时旧位置留一段亮色再慢慢收
var _pk_trail_r: ColorRect = null
var _pk_prev_shown_l: float = 1.0          # 上一帧的填充值 —— 用来判"这一帧回血了"(见 PK_GAIN_HOLD)
var _pk_prev_shown_r: float = 1.0
var _pk_gain_l: Control = null             # 回血带节点(画在填充【上面】的独立窄带)
var _pk_gain_r: Control = null
var _pk_gain_vl: float = 1.0               # 回血【低水位】: 上涨时滞后于填充, 两者之差 = 高亮的那一段
var _pk_gain_vr: float = 1.0
var _pk_gain_hold_l: float = 0.0
var _pk_gain_hold_r: float = 0.0
var _pk_trail_vl: float = 1.0
var _pk_trail_vr: float = 1.0
var _pk_egg_row: Control = null            # 副条整行容器(无蛋时隐藏整行)
var _pk_egg_icons: Array = []              # 两端的蛋图标(围栏未破时跟着压暗)
var _pk_egg_l: ColorRect = null            # 副条: 龟蛋 PK(取代原来那行"我方蛋N vs 敌方蛋N"文字)
var _pk_egg_r: ColorRect = null
var _pk_egg_tl: float = 1.0
var _pk_egg_tr: float = 1.0
var _pk_egg_sl: float = 1.0
var _pk_egg_sr: float = 1.0
var _pk_tag_l: PanelContainer = null       # 读数标签底板(百分比+绝对值合成一组)
var _pk_tag_r: PanelContainer = null
var _pk_lab_l2: Label = null               # 绝对血量小字(百分比是主读数)
var _pk_lab_r2: Label = null
var _pk_vs: Control = null                 # 中间 VS 徽标(取代第一版那个会被读错的相对百分比)
var _pk_vs_em: TextureRect = null          # 中央 VS 徽章(像素画·取代原来那个圆角方框)
var _pk_vs_glow: TextureRect = null        # 徽章背后的染色光晕(优势方染色搬到这儿)
var _pk_phase: float = 0.0                 # VS 呼吸相位
var _pk_hit_l: float = 0.0                 # 受伤脉冲(0..1, 按 PK_HIT_DECAY 衰减)
var _pk_hit_r: float = 0.0


# ════════════════════════════════════════════════════════════════════════════
#  顶部双方总血量 PK 条 (用户 2026-07-30 需求1 · 方案书 docs/plans/20260730b-*.md)
#
#  「对局内的顶部左右新加一个双方血条的pk，表示双方总血量实时变化」
#
#  ★2026-07-30 第二版(用户逐条审核后重做)。第一版的问题与修法:
#
#  【① 真 bug: 龟蛋一直被算进去了】
#     排除条件写的是 u.get("egg") —— 而单位字典上【没有这个键】, 蛋带的是 _isEgg
#     (battle_spawn.gd:439 写的 u["_isEgg"] = true)。所以"不含龟蛋"根本没生效。
#     后果不只是口径错: 蛋有围栏 +200 双抗、早期几乎不掉血, 占了条里 3300/5900≈56%
#     的【不动的血】—— 条看着迟钝就是这么来的。已改用 _isEgg。
#
#  【② 中间那个百分比会被【读错】】
#     它是 我方/(我方+敌方) 的相对占比 → 开场必然是 50%,
#     用户第一反应就是「为啥一开始血量百分比不都是满的」。
#     语义和"血量百分比"完全不是一回事。用户拍板:「不要，你就弄vs的特效不行吗」
#     → 中间不放任何数字, 改成 VS 徽标 + 特效(优势方染色 + 受伤脉冲 + 呼吸)。
#
#  【③ "看着像从中心开始掉血"】
#     用户:「那不是在中心开始掉血吗，别的游戏咋做的」。
#     格斗游戏(街霸/拳皇)确实是"各自从【内端】往自己那侧退", 但它画的是
#     【两条明显分开、各有边框】的条, 中间隔开一段。我第一版做成了
#     【一条连续长条中间开缝】, 所以读起来像"这条从中间断了"。
#     → 拆成左右两段【各自带边框】+ 中间固定 VS 槽。满血时两段各自顶满自己的框,
#       掉血时该侧从内端往外退, 露出【自己框内】的暗槽 —— 语义就清楚了。
#
#  【④ 缝会透出背景】第一版中间是"空", 沉船/鱼/气泡从缝里穿过去比数字还显眼。
#     → 每段自己有【不透明暗底】, 空掉的部分是槽不是窗。
#
#  【⑤ 掉血没有任何反馈】掉 800 和掉 80 在条上只有位置差别。
#     → 加 damage trail: 掉血时旧位置留一段亮色残影, 再慢速追上来。
#       ★这不是我自造的风格 —— 本项目【单位血条 HpBar 组件本来就有】"受击红trail+白闪",
#       顶部这条没有反而是风格不统一。
#
#  【⑥ 和「我方蛋 N vs 敌方蛋 N」那行撞车】上下两条都是"双方对比", 没有标签区分。
#     用户拍板:「你就下面加个副血条表示龟蛋的」
#     → 蛋改成主条下方一条【细副条】(同样左右分段), dl_hud 文字里的蛋血数字撤掉,
#       只留路名 + 破蛋窗口计时 + 决胜档位。
#
#  ★计入口径(用户逐字「小将和龟统领的」): 主条 = 龟统领 + 小将; 不含龟蛋(有专属副条)、
#    不含训龟大师(500血/1攻/站着不动=噪声)、不含召唤体(与 _check_over 胜负判定同口径)。
#
#  ★每侧按【自己的开场基线】归一化, 每路重算(_t 跨路累加·CLAUDE.md §3.4)。
#  ★不在伤害路径里记账, 改为每 0.1s 扫 _units 求和 → 天然免疫"漏改一条伤害路径"
#    (两条独立路径 _apply_damage / _apply_damage_from·CLAUDE.md §3.3)和
#    "护盾/回血/复活没走伤害钩"两类漏记。
# ════════════════════════════════════════════════════════════════════════════

## ★尺寸参照格斗游戏(铁拳8 / 罪恶装备 Strive / 碧蓝幻想VS / 拳皇15 —— 同样是 1v1 双方总量对撞):
##   条【几乎横跨整屏】、细, 两端外侧是领队头像, 名字贴着条。
##   ★2026-10-07 第二版(用户「血条并不是这样搞啊，我不满意」): 宽度 = 视口 - 两侧(安全区 + 头像 + 间距),
##   主条 32 → 22 高; 百分比/血量从条里搬到外端下面的斜牌(PK_TAG_*); 右上两键挪到右头像下面。
const PK_SEG := 440.0        # 单段宽的【初值】(真实值是 _pk_seg_cur, 按视口算)
const PK_VS := 80.0          # 中间 VS 槽宽(徽章本身破框, 比槽大)
const PK_W := 1560.0         # 总宽上限(到 20:9 都不封顶 ⇒ 头像贴屏边、两键正好在右头像下; 再宽才封顶)
const PK_H := 22.0           # 主条高
const PK_EGG_H := 10.0       # 副条(龟蛋)高
const PK_EGG_GAP := 3.0      # 主条与下面一行(百分比斜牌 + 蛋副条)的间距
const PK_TAG_W := 132.0      # 百分比斜牌宽(挂在主条外端正下方, 照碧蓝幻想VS 的「41 %」)
const PK_TAG_H := 26.0       # 百分比斜牌高
const PK_Y := 30.0           # 主条顶(安全区之下)。上面 -20..-2 是名字行, 头像占 -16..42(见 topbar_status)
const PK_SAMPLE := 0.1       # 扫 _units 的采样间隔(秒)。别每帧扫: 主文件热路径预算 <0.2%
const PK_SMOOTH := 6.0       # 填充平滑速率
const PK_TRAIL_SMOOTH := 2.2 # 残影追赶速率(慢于填充 → 才看得出"刚掉了这一段")。
                             # ★★不要再加"停顿"了: 2026-07-31 试过"掉血后原地停 0.45 秒再收",
                             #   用户看实机后【否掉】——「掉血特效停0.45秒的这个不好, 不如之前的渐退」。
                             #   停顿的观感是一顿一顿的, 不如慢速渐退连贯。这是看过实机的结论, 不是没想到。
                             # ★1.6 太慢: 残影常态很宽, 看起来像"第三种颜色的段"而不是"刚掉的"
const PK_HIT_DECAY := 2.2    # 受伤脉冲衰减速率
const PK_LOW := 0.25         # 低血量阈值: 低于它开始警示闪烁(血条的标准语言)
const PK_LOW_HZ := 3.2       # 警示闪烁频率
const PK_SLANT := 10.0       # 斜切量(px)。整条切成平行四边形 —— 格斗游戏(尤其 Guilty Gear)
                             # 的做法, 给静止的横条一点速度感/对抗感。
## 残影(damage trail)色。★暗砖红, 不是暖白 ——
##   暖白【太亮】: 血量低时残影比血条主体还显眼(连拍 6 帧实拍看出来的)。
##   暗砖红三个好处: ①语义准("刚失去的血"就该是伤口色, 且与本作"红=伤害数字"一致)
##   ②亮度低于填充 → 不抢戏 ③在绿上是互补色、在紫上有明度差, 两种底色都分得开。
##   参照: 街霸的可恢复伤害用黄、怪猎/黑魂用橙红; 白色只是图省事。
## 回血带颜色 = 【该侧本色的提亮版】(用户 2026-07-31:「我方回血用绿色, 敌方回血你得适配个颜色」)。
## ★不写死一个色: 第一版两边都用薄荷绿 —— 我方(绿)那侧还说得过去, 敌方(紫)那侧就是
##   一条绿带糊在紫条上, 既不像"敌方在回血"也和整条配色打架。
##   按本色提亮: 语义天然对(这一侧涨的血)、两边自动适配、以后改队色不用再来改这儿。
## 提亮 0.55 实测: 我方 (74,222,128)→(174,240,198) 亮度差 49; 敌方 (168,85,247)→(216,179,251) 差 71。
const PK_GAIN_LIGHTEN := 0.55
# (原 PK_GAIN_COL 写死的薄荷绿已删 —— 改成按队色提亮, 见 PK_GAIN_LIGHTEN)
                                        #   改前只处理【掉血】: 残影那行 maxf(_pk_shown, …) 把上升
                                        #   那一侧整个吃掉了, 于是治疗/复活/临时血量在 PK 条上【一点反馈都没有】,
                                        #   一大口奶只是让条悄悄变长。这里做残影的镜像: 涨上去的那一段
                                        #   先用薄荷绿高亮 PK_GAIN_HOLD 秒, 再被本色追平。
                                        #   薄荷绿在【绿方和紫方】上都读得出, 且是治疗的通用色。
const PK_GAIN_SMOOTH := 2.4  # 回血带被本色追平的速率(略快于残影 —— 亏血比回血更值得盯)
const PK_GAIN_HOLD := 0.40   # 回血带原地停顿多久才开始被追平。
                             # ★掉血那边的停顿已被用户否掉(见 PK_TRAIL_SMOOTH), 这边【暂时保留】——
                             #   用户只点名了"掉血特效"。回血是瞬间事件(一口奶), 不像掉血那样连绵,
                             #   停顿在这儿更像"闪一下"而不是"卡一下"。要是看着也别扭就一并删掉。
const PK_TRAIL_COL := Color("#b04141")   # ★#8b2f2f 太暗, 压在绿/紫填充边上几乎看不出;
                                        #   提亮到 #b04141 仍是"旧伤"的暗红, 但读得出来了
const PK_MIN_W := 420.0      # 条最窄也不小于这个(再窄就读不出双方血量了)

const PK_VS_EMBLEM := "res://assets/sprites/ui/pk-vs-emblem.png"   # 中央 VS 徽章(全新生成)
## 顶栏按钮图标(全新生成·2026-07-30)。★原来是系统 emoji 字符("📊"/"🏳") ——
##   用户问「图标有新弄美术吗」时才对上号: 在像素风游戏里塞两个彩色系统 emoji,
##   字形还随系统字体变, 风格本来就是脱节的。
const ICON_STATS := "res://assets/sprites/ui/hud-stats.png"
## ★配色: 我方【绿】/ 敌方【紫】, 不用全项目的"我方蓝/敌方红"(用户 2026-07-30 拍板「只换 PK 条」)。
## 理由(用户先看出来的): 战场背景是【深蓝海底】, 蓝条打在深蓝上对比度天然差 ——
##   实拍里蓝段边框与背景的区分明显不如红段。绿/紫在这个背景上都不撞。
##   顺带解掉一个混淆: 红原本【既是敌方色又是伤害数字色】(#ff4444 物理 / #ff5a5a 装备伤害)。
## ★已知代价(我提出、用户接受): 侧边头像框/单位脚下队色环/召唤物归属色仍是蓝/红,
##   所以"我方"在顶部是绿、在侧边是蓝 —— 敌我识别成了两套编码。要统一得全局换 4 处。
## 绿=生命 这层语义不算冲突: 这条本来就是血条, 单位血条也是绿的。
const PK_BLUE := Color("#4ade80")   # 我方(绿)
const PK_RED := Color("#a855f7")    # 敌方(紫)·比魔法伤害紫字 #c86bff 深一档以作区分


## 顶部条左 / 右那一段的队色: 我方绿、对方紫(全游戏「我方 = 绿」)。
##   看的人是 B(周六配对局, `ReplayRecorder.viewer_side`)⇒ 右边那一段是我方 ⇒ 右绿左紫; 其余与改之前相同(左绿右紫)。
func _pk_side_col(left: bool) -> Color:
	var mine: bool = left == (ReplayRecorder.my_side(battle) == "left")
	return PK_BLUE if mine else PK_RED
## 副条=蛋壳色。★用【偏暖偏黄】的 #f5d29a 而不是低饱和的 #f2e2c4:
##   围栏未破时要把它压暗一档, 而低饱和色一压暗就直接塌成灰(实拍验证过两轮),
##   暖黄压暗后仍是暖色, 认得出是蛋壳。★不用队色 —— 用户: 原来和主条同色"像装饰下划线"。
const PK_EGG_COL := Color("#f5d29a")
## 血条细金属边(2026-10-07 第二版): 1px 银灰。上一版的 3px 黑框 + 黄铜 + 10% 刻度被用户否掉。
const PK_EDGE := Color("#c3cad6")
const PK_VS_EM_H := 64.0    # VS 徽章高(破框; 条高 22)

## 平行四边形遮罩 shader。
##
## ★为什么要 shader 而不是换节点类型: ColorRect/Panel 都是矩形绘制, Godot 的 Control
##   没有 skew; 换 Polygon2D 又要把整棵 Control 树(锚点/布局)改成 Node2D 手算坐标。
##   给 CanvasItem 挂 material + discard 是改动最小且对齐/锚点全保留的做法。
##
## ★上宽下窄地【整体右移】= 真平行四边形(宽度不变), 不是梯形:
##   顶边 x∈[slant, w], 底边 x∈[0, w-slant]。四条边等长, 两侧同角度。
## ★rsize 必须由调用方喂 —— canvas shader 拿不到 Control 的 rect 尺寸,
##   而填充宽度每帧在变, 不喂就会歪(这是这套写法唯一的坑)。
const PK_SLANT_SHADER := """shader_type canvas_item;
uniform vec2 rsize = vec2(100.0, 20.0);
uniform float slant = 10.0;
void fragment() {
	vec2 pp = UV * rsize;
	float off = slant * (1.0 - pp.y / max(rsize.y, 1.0));
	if (pp.x < off || pp.x > rsize.x - (slant - off)) discard;
}"""

static var _pk_slant_shader: Shader = null
func _pk_slant_mat(size: Vector2) -> ShaderMaterial:
	if _pk_slant_shader == null:
		_pk_slant_shader = Shader.new()
		_pk_slant_shader.code = PK_SLANT_SHADER
	var m := ShaderMaterial.new()
	m.shader = _pk_slant_shader
	m.set_shader_parameter("rsize", size)
	m.set_shader_parameter("slant", PK_SLANT)
	return m


## 更新某节点遮罩用的尺寸(填充宽度每帧在变, 不更新斜边角度就会跟着变形)。
func _pk_slant_size(n: CanvasItem, size: Vector2) -> void:
	if n == null or not is_instance_valid(n):
		return
	var m := n.material as ShaderMaterial
	if m != null:
		m.set_shader_parameter("rsize", size)


## 顶栏图标按钮: 统一尺寸/样式 + 居中的像素图标。
## ★图标用 TextureRect 子节点而不是 Button.icon —— Button.icon 会跟着主题缩放/加内边距,
##   像素图标被插值成糊; 自己放一个 NEAREST 的 TextureRect 可控且不糊。
## ★缺图会 push_warning + 退回文字, 不静默(同 TRAINER_SPRITE 的规矩)。
func _mk_icon_btn(icon_path: String, pos: Vector2, tip: String) -> Button:
	var b := Button.new()
	b.position = pos
	b.size = Vector2(52, 38)
	b.tooltip_text = tip
	battle._style_hud_btn(b)
	_insp_btn_skin(b)
	b.process_mode = Node.PROCESS_MODE_ALWAYS
	if ResourceLoader.exists(icon_path):
		var ic := TextureRect.new()
		ic.texture = load(icon_path)
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE      # ★否则被贴图最小尺寸钳住(VS 徽章踩过)
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE        # 点击穿到按钮上
		ic.set_anchors_preset(Control.PRESET_FULL_RECT)
		ic.offset_left = 9; ic.offset_right = -9
		ic.offset_top = 6; ic.offset_bottom = -6
		b.add_child(ic)
	else:
		push_warning("[HUD] 按钮图标缺失: %s → 退回文字" % icon_path)
		b.text = "?"
	return b


## 顶栏按钮换成与信息面板同一套新画的框(insp-panel: 深暖黑 + 细黄铜边)。
## 常态/悬停/按下用 modulate 分三档(一张图管三态, 与 info_panel._btn_skin 同一做法)。
func _insp_btn_skin(b: Button) -> void:
	var p := "res://assets/sprites/battlehud/insp-panel.png"
	if not ResourceLoader.exists(p):
		return
	var t: Texture2D = load(p)
	for st in [["normal", 1.0], ["hover", 1.3], ["pressed", 0.75]]:
		var sb := StyleBoxTexture.new()
		sb.texture = t
		sb.set_texture_margin_all(12)
		sb.modulate_color = Color(float(st[1]), float(st[1]), float(st[1]), 1.0)
		b.add_theme_stylebox_override(str(st[0]), sb)


## 建 PK 条。★锚点自适应(顶部居中), 不写死 1280×720 ——
##   2026-07-21 结算横幅就是踩了写死绝对坐标, 手机分辨率不同会跑偏出屏(见 _show_banner 注释)。
func _build_pk_bar() -> void:
	var bar := Control.new()
	bar.name = "PkBar"
	bar.anchor_left = 0.5; bar.anchor_right = 0.5
	bar.anchor_top = 0.0; bar.anchor_bottom = 0.0
	# ★宽度【自适应】: 视口宽 - 两侧(安全区 + 头像 + 间距)。右上两个键挪到了右头像下面(_topright_positions),
	#   条不再给它们让一整段"按钮区"。
	var _vp: Vector2 = Vector2(battle.get_viewport().get_visible_rect().size)
	var _m: Vector4 = SafeArea.margins(_vp, 12.0)
	var _side: float = maxf(_m.x, _m.z) + TopbarStatusS.PORT + TopbarStatusS.PORT_GAP
	var _w: float = minf(PK_W, maxf(PK_MIN_W, _vp.x - _side * 2.0))
	bar.offset_left = -_w * 0.5; bar.offset_right = _w * 0.5
	_pk_w_cur = _w
	_pk_seg_cur = (_w - PK_VS) * 0.5   # VS 槽宽固定, 剩下的两侧平分
	# ★走安全区: iPhone 横屏的刘海/灵动岛就在顶部, 写死 y=16 会被挡。
	#   项目里训龟大师摇杆和调试笔刷条都用了 SafeArea, 这里同办。
	var _top: float = PK_Y + SafeArea.margins(Vector2(battle.get_viewport().get_visible_rect().size), 0.0).y
	bar.offset_top = _top
	bar.offset_bottom = _top + PK_H + PK_EGG_GAP + PK_TAG_H
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE   # 纯显示, 别吃战场点击
	bar.z_index = HUD_Z
	battle._ui_layer.add_child(bar)
	_pk_bar = bar

	# ── 主条: 左右两段, 各自带边框 + 不透明暗底 ──
	var res: Array = _pk_seg(bar, true, 0.0, PK_H, _pk_side_col(true))
	_pk_fill_l = res[0]; _pk_trail_l = res[1]; _pk_gain_l = res[2]
	res = _pk_seg(bar, false, 0.0, PK_H, _pk_side_col(false))
	_pk_fill_r = res[0]; _pk_trail_r = res[1]; _pk_gain_r = res[2]

	# ── 副条: 龟蛋(细), 同样左右分段 ──
	var ey: float = _pk_egg_y()
	_pk_egg_w = maxf(40.0, _pk_seg_cur - PK_TAG_W - 6.0)
	# ★副条整行挂在一个容器上 —— 无蛋时整行隐藏(见 _pk_refresh)
	var row := Control.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.add_child(row)
	_pk_egg_row = row
	res = _pk_seg(row, true, ey, PK_EGG_H, PK_EGG_COL, false, _pk_egg_x0_of(true), _pk_egg_w)
	_pk_egg_l = res[0]
	res = _pk_seg(row, false, ey, PK_EGG_H, PK_EGG_COL, false, _pk_egg_x0_of(false), _pk_egg_w)
	_pk_egg_r = res[0]
	_pk_egg_icon(row, ey)      # 副条行标签: 两端各一个蛋图标

	# ── 读数: 百分比 + 绝对血量【合成一组】, 压在一块深色标签底板上 ──
	# ★为什么要底板(用户 2026-07-30 审核后定): 格斗游戏基本【不在血条上放数字】——
	#   街霸/GG 中间只有条, 名字在条外。而这里屏幕两侧已被头像栏占死(x<160 / x>1120),
	#   条外没空间, 只能条内。条内放数字的真问题不是"压在填充上"(白字+黑描边读得清),
	#   而是【低血量时填充退走, 字就孤零零飘在暗槽上】。加底板后它是一块清晰的"标签",
	#   无论压在填充还是暗槽上都成立, 也顺带解掉"字比血条还宽"的观感。
	# ★两个数字原来隔了半条距离, 看起来不像一组 —— 现在贴在一起。
	_pk_tag_l = _pk_mk_tag(bar, true)
	_pk_tag_r = _pk_mk_tag(bar, false)
	_pk_lab_l = _pk_tag_l.get_meta("pct")
	_pk_lab_l2 = _pk_tag_l.get_meta("abs")
	_pk_lab_r = _pk_tag_r.get_meta("pct")
	_pk_lab_r2 = _pk_tag_r.get_meta("abs")

	_pk_build_vs(bar)
	_topbar = TopbarStatusS.new(self)
	_topbar.build(bar)

	_pk_lane = ""         # 逼下一次 _pk_refresh 当作换路处理(两条回满)
	_pk_refresh()
	_pk_apply()


## 建一段(带边框 + 暗底 + 残影 + 填充)。→ [填充, 残影, 回血带]
## left=true 时填充贴【外侧左端】往右长(空槽露在靠中间那侧); false 时贴外侧右端往左长。
## sx/sw: 这一段的起点与宽(默认 = 主条那一段); 蛋副条比主条短(外端让给百分比斜牌), 用这两个参数。
func _pk_seg(bar: Control, left: bool, y: float, h: float, col: Color, gloss_on: bool = true, sx: float = -1.0, sw: float = -1.0) -> Array:
	var x0: float = sx if sx >= 0.0 else (0.0 if left else (_pk_seg_cur + PK_VS))
	var w: float = sw if sw > 0.0 else _pk_seg_cur
	## ★2026-10-07 第二版(用户「血条并不是这样搞啊，我不满意」): 上一版的 3px 纯黑外框 + 2px 黄铜 + 10% 刻度整套撤掉。
	##   照铁拳8 / 罪恶装备 / 碧蓝幻想VS: 1px 细金属边 + 黑槽, 条本身是主角, 框不抢戏。
	##   ★填充的渐变一个像素都不动(用户:「里面的颜色渐变不要动」) —— _pk_grad_tex 原样。
	var frame := Panel.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.position = Vector2(x0, y)
	frame.size = Vector2(w, h)
	var sb := StyleBoxFlat.new()
	# ★真不透明(1.0 不是 0.95): 0.95 仍透 5%, 放大截图里暗槽还能看到背景游过去的鱼。
	#   空掉的部分要是【槽】不是【窗】。
	sb.bg_color = Color(0.04, 0.045, 0.06, 1.0)
	sb.set_border_width_all(1)
	sb.border_color = PK_EDGE
	# ★不要圆角: 斜切端和圆角是两种【互斥】的造型语言, 同时用必然打架 ——
	#   圆角+描边被斜切 shader 一刀切掉角后会留下残留像素(实拍里左端那个"灰三角脏点")。
	sb.set_corner_radius_all(0)
	frame.add_theme_stylebox_override("panel", sb)
	frame.material = _pk_slant_mat(Vector2(w, h))
	bar.add_child(frame)
	# 残影(damage trail): 压在填充【下面】, 掉血时旧位置留一段亮色再慢慢收
	var trail := ColorRect.new()
	trail.color = PK_TRAIL_COL
	trail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trail.material = _pk_slant_mat(Vector2(w, h))
	bar.add_child(trail)
	# ★★体积感做进【填充本身】的竖向渐变, 不再叠一块白方块。
	#   (用户 2026-07-31:「为什么血条上半部分有个白色的长方形？跟现在的切面不合适啊」)
	#   Godot 里子 CanvasItem 不继承父节点的 ShaderMaterial —— 叠上去的高光块会是唯一一块直角矩形。
	#   fill 用 TextureRect + 竖向 GradientTexture2D, 被同一个斜切 shader 一起切。
	#   ★副条(gloss_on=false)仍用纯色: 细条上渐变看不出来, 平涂更干净。
	var fill: Control
	if gloss_on:
		var tr2 := TextureRect.new()
		tr2.texture = _pk_grad_tex(col)
		tr2.expand_mode = TextureRect.EXPAND_IGNORE_SIZE     # 忽略贴图原尺寸, 完全按 size 拉伸
		tr2.stretch_mode = TextureRect.STRETCH_SCALE
		fill = tr2
	else:
		var cr := ColorRect.new()
		cr.color = col
		fill = cr
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.material = _pk_slant_mat(Vector2(w, h))
	bar.add_child(fill)
	# 回血带(heal gain): 画在填充【上面】的一条独立窄带, 只覆盖 [低水位, 当前值] 这一段。
	# ★fill 永远等于当前值(条的长度是 HUD 最基本的语义, 不为特效偷换), 回血高亮是盖在上面的独立带。
	var gain := ColorRect.new()
	gain.color = col.lightened(PK_GAIN_LIGHTEN)   # 见 PK_GAIN_LIGHTEN: 按本侧队色提亮
	gain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gain.material = _pk_slant_mat(Vector2(w, h))
	bar.add_child(gain)
	return [fill, trail, gain]


## 填充用的竖向渐变: 上浅下深, 幅度小(只做体积感, 不改变本色)。
## ★上端提亮 0.22、下端压暗 0.10 —— 这个幅度约等于原来那块 alpha 0.16 白方块的观感,
##   但它是【贴图】, 会跟着斜切 shader 一起被切。
func _pk_grad_tex(col: Color) -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, col.lightened(0.22))
	g.set_color(1, col.darkened(0.10))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 4
	t.height = 64
	t.fill_from = Vector2(0.0, 0.0)      # 竖向: 上 → 下
	t.fill_to = Vector2(0.0, 1.0)
	return t


## 副条行标签: 两端各一个蛋图标(用户 2026-07-30:「换成蛋壳色 + 两端加蛋图标」)。
## ★放在各段【外端之内】而不是条外 —— 放条外会顶出总宽, 左端只差 16px 就撞到标题文字。
##   放外端还有个好处: 副条是从内端往外退的, 所以图标始终压在【还剩的那截】上, 不会悬空。
## ★图标自带 1px 深色描边, 所以压在同为蛋壳色的填充上仍读得出。
func _pk_egg_icon(bar: Control, ey: float) -> void:
	var tex := VfxTex._make_egg_icon_texture()
	if tex == null:
		return
	for left in [true, false]:
		var ic := TextureRect.new()
		ic.texture = tex
		ic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		## ★蛋图标压在蛋副条的【外端】(外端让给百分比斜牌之后, 副条从斜牌内侧起)。避开斜边。
		var x: float = (_pk_egg_x0_of(true) + PK_SLANT - 2.0) if left else (_pk_egg_x0_of(false) + _pk_egg_w - 13.0 - PK_SLANT * 0.5)
		ic.position = Vector2(x, ey - 2.0)
		ic.size = Vector2(11.0, 14.0)
		bar.add_child(ic)
		_pk_egg_icons.append(ic)


## 读数斜牌: [百分比大字][绝对血量小字], 挂在主条【外端正下方】。
## ★2026-10-07 第三版(用户「百分比和数值可以加，但这么搞很丑啊」): 数字从条里搬出来 ——
##   照碧蓝幻想VS(条外端下面挂一块小斜牌写「41 %」)。条从头到尾不被字压着, 低血时字也不会飘在暗槽上。
##   牌子与条同一个斜切语言(_pk_slant_mat), 同一条细金属边(PK_EDGE)。
func _pk_mk_tag(bar: Control, left: bool) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.name = "PctTag_" + ("L" if left else "R")
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.045, 0.06, 0.94)
	sb.set_border_width_all(1)
	sb.border_color = PK_EDGE
	sb.content_margin_left = PK_SLANT + 5.0; sb.content_margin_right = PK_SLANT + 5.0
	sb.content_margin_top = 0; sb.content_margin_bottom = 0
	sb.set_corner_radius_all(0)
	pc.add_theme_stylebox_override("panel", sb)
	var hb := HBoxContainer.new()
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ★两个数字拉开 6px: 挨太近会读成一个数("91%2,792")。
	hb.add_theme_constant_override("separation", 6)
	hb.alignment = BoxContainer.ALIGNMENT_BEGIN if left else BoxContainer.ALIGNMENT_END
	pc.add_child(hb)
	# ★层级: 百分比是主角(19号·纯白), 绝对血量是配角(12号·0.76 白·描边 2 —— 描边 3 会把千分位逗号糊掉)。
	var pct := _pk_mk_label(HORIZONTAL_ALIGNMENT_LEFT, 19)
	var abs_l := _pk_mk_label(HORIZONTAL_ALIGNMENT_LEFT, 12)
	abs_l.add_theme_color_override("font_color", Color(1, 1, 1, 0.76))
	abs_l.add_theme_constant_override("outline_size", 2)
	if left:
		hb.add_child(pct); hb.add_child(abs_l)     # 左牌: 百分比在外(左)
	else:
		hb.add_child(abs_l); hb.add_child(pct)     # 右牌镜像
	pc.set_meta("pct", pct)
	pc.set_meta("abs", abs_l)
	bar.add_child(pc)
	var th: float = maxf(PK_TAG_H, pc.get_combined_minimum_size().y)
	pc.size = Vector2(PK_TAG_W, th)
	pc.position = Vector2(0.0 if left else _pk_w_cur - PK_TAG_W, PK_H + PK_EGG_GAP)
	pc.material = _pk_slant_mat(pc.size)
	return pc


func _pk_mk_label(align: int, fs: int = 15) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", Color("#ffffff"))
	l.add_theme_constant_override("outline_size", 4)          # 描边: 压在蓝/红上要读得清
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	return l


## 中间 VS 徽标(取代第一版那个会被读错的百分比)。
## 三种动态, 都不用 tween(免生命周期/跨路被 kill 的问题), 全在 _pk_tick 里按相位算:
##   ① 呼吸: 常态轻微缩放脉动, 让它"活着"
##   ② 优势方染色: 底片颜色在蓝↔红之间按优势插值 → 不用数字也读得出谁占优
##   ③ 受伤脉冲: 任一方掉血 → 亮度闪一下
func _pk_build_vs(bar: Control) -> void:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.position = Vector2(_pk_seg_cur, 0.0)
	holder.size = Vector2(PK_VS, PK_H)
	holder.pivot_offset = Vector2(PK_VS * 0.5, PK_H * 0.5)
	bar.add_child(holder)
	_pk_vs = holder
	# ── 背后光晕: 优势方染色搬到这儿(原来染的是方框底片, 太闷) ──
	var gl := TextureRect.new()
	gl.texture = VfxTex._make_glow_texture()
	gl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gl.stretch_mode = TextureRect.STRETCH_SCALE
	# ★2.1×2.6 太大: 实拍里它不是"徽章背后一点光", 而是中间一大团雾,
	#   把两侧血条的内端都染了色、盖住了。收到 1.35×1.7 才是"衬托徽章"而不是"糊住中段"。
	gl.size = Vector2(PK_VS * 1.35, PK_VS_EM_H * 1.1)
	gl.position = Vector2(PK_VS * 0.5, PK_H * 0.5) - gl.size * 0.5
	holder.add_child(gl)
	_pk_vs_glow = gl
	# ── 徽章: 像素画 VS(全新生成·assets/sprites/ui/pk-vs-emblem.png) ──
	# ★这里给贴图不违反"血条不上美术素材"那条: 我反对的是给【可伸缩的条】上 9-slice
	#   (斜切端和平铺天然冲突), 而 VS 是【固定尺寸的单点元素】, 没有伸缩问题,
	#   它又是整条的视觉焦点, 值得特殊对待(用户 2026-07-30:「不要这框呢，或者设计好点的」)。
	var em := TextureRect.new()
	if ResourceLoader.exists(PK_VS_EMBLEM):
		em.texture = load(PK_VS_EMBLEM)
	else:
		push_warning("[PK] VS 徽章素材缺失: %s" % PK_VS_EMBLEM)
	em.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	em.mouse_filter = Control.MOUSE_FILTER_IGNORE
	em.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# ★必须 EXPAND_IGNORE_SIZE: TextureRect 默认 EXPAND_KEEP_SIZE, 最小尺寸被【贴图本身】
	#   顶住(这张 76×56), 我下面设的 size 会被无声地钳上去 —— 等于设了个寂寞。
	#   (是门禁反向验证时发现的: "徽章高度超出条高"那条断言把高度改成 PK_H 也不红,
	#    因为贴图 56 > 32 恒成立 —— 恒真式。)
	em.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# ★故意【超出条高】: 格斗游戏的中央徽章都是破出血条框的, 这样它才是焦点而不是条的一格
	# ★槽收窄后徽章反而要【更大】: 破框幅度 = 焦点强度。
	#   宽 PK_VS+16(左右各溢出 8px 压住两条内端的斜边) · 高 PK_H+16(仍不压到副条: 副条从 y=36 起)
	## ★2026-10-07 主条变细(22)之后徽章不再按条高推: 固定 PK_VS_EM_H 高, 上下都破出条, 底下接三路点和计时牌。
	em.size = Vector2(PK_VS + 8.0, PK_VS_EM_H)
	em.position = Vector2(PK_VS * 0.5, PK_H * 0.5) - em.size * 0.5
	holder.add_child(em)
	_pk_vs_em = em


## 这个单位算不算进【主条】。见本节顶部注释的口径说明。
## ★用 _isEgg 不是 egg —— 单位字典上没有 egg 这个键(见顶部注释①那个 bug)。
func _pk_counts(u: Dictionary) -> bool:
	if u.get("_isEgg", false) or u.get("_eggImmune", false):
		return false
	if u.get("is_trainer", false):
		return false
	if u.get("is_summon", false):
		return false
	return true


## 一侧【主条】的 (当前血, 分母用的最大生命) 之和。
## ★分母项含【已死单位】—— 死人不许改分母, 否则分子分母同缩、比例反而回升, 条往回涨。
## ★分母按【原 side】、分子按【_eff_side】—— 见函数体里那段, 这是"归顺不让条跳"的关键。
func _pk_sum(side: String) -> Vector2:
	var cur := 0.0
	var mx := 0.0
	for u in battle._units:
		if not _pk_counts(u):
			continue
		# ★★分母按【原阵容 side】、分子按【现在为谁而战 _eff_side】—— 两者【故意不同】。
		#
		#   由来(用户 2026-07-30「怎么有时候莫名增加或减少」): 原来两者都用 _eff_side,
		#   于是驯服归顺时那只龟【整只】从敌方的分子分母里消失、又整只出现在我方 ——
		#   实测敌方 0.630 → 1.000(+0.370)、我方 0.993 → 0.811(−0.182), 两条同时硬跳,
		#   而且方向还反了(我方"多了个帮手"条却掉下来 = 被那只残血龟稀释)。
		#
		#   现在: 分母 = 双方【带进这一路的阵容】的最大生命之和(归顺不改它);
		#         分子 = 当前【为该方而战】的存活血量。
		#   → 归顺 = 血量搬边、分母不动 → 我方涨 / 敌方跌, 方向都对, 幅度就是那只龟的血占比。
		#   → 临时血 +700 会同时抬这只龟【原方】的分母与分子, 幅度小(实测 +0.023)。
		#   → 死亡只减分子不减分母(已死单位仍计入 mx), 条只降不升。
		var born: String = str(u.get("side", ""))
		if born == side:
			mx += maxf(0.0, float(u.get("maxHp", 0)))
		if battle._eff_side(u) == side and u.get("alive", false):
			cur += maxf(0.0, float(u.get("hp", 0)))
	return Vector2(cur, mx)


## 一侧【龟蛋】的 (当前血, 最大生命)。蛋按 egg_side_lr 归属, 不走 _eff_side。
## ★蛋的 hp 是【跨路累积受损值】而 maxHp 保持原始满血(见 battle_spawn 蛋段注释),
##   所以这里直接用 hp/maxHp 就是"蛋还剩多少", 不需要自己存基线。
func _pk_egg_sum(side: String) -> Vector2:
	var cur := 0.0
	var mx := 0.0
	for u in battle._units:
		if not u.get("_isEgg", false):
			continue
		if str(u.get("egg_side_lr", "")) != side:
			continue
		mx += maxf(0.0, float(u.get("maxHp", 0)))
		cur += maxf(0.0, float(u.get("hp", 0)))
	return Vector2(cur, mx)


## 重扫 _units → 更新两条的目标比例与主条两端数字。每 PK_SAMPLE 秒一次。
##
## ★换路检测: 用"计入主条的单位数变了"当信号。为什么可靠 ——
##   单位死亡【不会】从 battle._units 里移除(只把 alive 置 false), 所以一路之内这个数恒定;
##   换路时 _dl_clear_units() 清空 _units 再重新 spawn(dual_lane_flow:719-724), 数必然变。
##   ★不能只在场景初始化时算一次基线 —— _t 跨上路→下路→决胜累加(CLAUDE.md §3.4)。
func _pk_refresh() -> void:
	if _pk_bar == null or not is_instance_valid(_pk_bar):
		return
	var l := _pk_sum("left")
	var r := _pk_sum("right")
	# ★★2026-07-30 修「条会莫名增减」(用户报)。改了两处, 各解一个跳变源:
	#
	# ①【分母改成"活的总量"】(原来是开场冻结的 _pk_base_l/r)。
	#    冻结分母下, 任何"分子变了而分母没变"的事件都会让条【瞬跳】:
	#      · 驯服归顺 —— 那只龟的血整只从敌方分子搬到我方分子, 两边基线都不动 → 两条同时跳
	#      · 口哨①临时血 +700 —— 我方分子凭空 +700(甚至顶到 100% 被截断)
	#      · 驯服重生 30% 最大生命 —— 分子凭空回血
	#    改成活分母后, 这些事件【分子分母一起动】, 比例连续。
	#    ★原注释担心的"死人改分母 → 条往回涨"【不成立】: _pk_sum 的 mx 本来就
	#      把已死单位算进去(见那边注释), 所以死亡不会缩分母。冻结对死亡是多余的。
	#
	# ②【重置改成按"路 id"】(原来是按"计数单位数 n 变了")。
	#    按 n 判等于说"场上计数单位数一变就把两条拉回 100%" —— 换路当然会变,
	#    但【任何中途增减计数单位】也会触发, 表现就是条莫名满格。改成只认换路。
	var lane: String = str(GameState.current_lane) if GameState != null and GameState.current_lane != null else "top"
	if lane == "":
		lane = "top"     # ★空串归一成 "top" —— 否则 _pk_lane 的哨兵值 "" 会跟它相等, 逼不出重置
	if lane != _pk_lane:                # 换路(或首次) → 两条回满
		_pk_lane = lane
		_pk_shown_l = 1.0
		_pk_shown_r = 1.0
		_pk_trail_vl = 1.0
		_pk_trail_vr = 1.0
		_pk_gain_vl = 1.0
		_pk_gain_vr = 1.0
		_pk_egg_sl = 1.0
		_pk_egg_sr = 1.0
		## 目标也回满、读数先清空：新一路的单位要是还没登场（下面分母 0 那一支不动它们），就停在满条、不挂上一路的旧读数。
		_pk_target_l = 1.0
		_pk_target_r = 1.0
		_pk_lab_l.text = ""
		_pk_lab_r.text = ""
		_pk_lab_l2.text = ""
		_pk_lab_r2.text = ""
	_pk_base_l = l.y                    # 留着给门禁/调试看当前分母
	_pk_base_r = r.y
	## ★2026-10-29 这一侧一只计入主条的单位都没有（分母 0：开场还没登场 / 换路已清场、新一路还没登场）⇒ 条与读数原样不动。
	##   原来直接写 0 ⇒ 跟播自己这一局（没有幕布盖着）开场血条「满 → 0% → 满」闪一下（用户看录屏「雷点很多」）。
	##   死光是另一回事：死了的单位照样算进分母，分子 0 ⇒ 照旧掉到 0（门禁 verify_battle_hud_r1 ②③）。
	if l.y > 0.0:
		_pk_target_l = clampf(l.x / l.y, 0.0, 1.0)
		_pk_lab_l.text = "%d%%" % int(round(_pk_target_l * 100.0))
		_pk_lab_l2.text = _pk_num(l.x)
	if r.y > 0.0:
		_pk_target_r = clampf(r.x / r.y, 0.0, 1.0)
		_pk_lab_r.text = "%d%%" % int(round(_pk_target_r * 100.0))
		_pk_lab_r2.text = _pk_num(r.x)
	## (右侧读数原来每次刷新按内容宽重贴右端 —— 读数挪到固定宽的斜牌里之后, 牌子定宽、字在牌里右对齐, 不用再贴。)
	# ── 副条: 龟蛋 ──
	var el := _pk_egg_sum("left")
	var er := _pk_egg_sum("right")
	_pk_egg_tl = 0.0 if el.y <= 0.0 else clampf(el.x / el.y, 0.0, 1.0)
	_pk_egg_tr = 0.0 if er.y <= 0.0 else clampf(er.x / er.y, 0.0, 1.0)
	# ★没有蛋的模式(单路/评审/决胜战场)整场都不会有蛋 → 整行【隐藏】。
	#   原来留着两条空槽挂在那儿是纯噪声。不怕"布局跳": 有没有蛋是【整路】固定的,
	#   不会打到一半才变。
	var has_egg: bool = (el.y > 0.0 or er.y > 0.0)
	if _pk_egg_row != null and is_instance_valid(_pk_egg_row):
		_pk_egg_row.visible = has_egg
	# ★围栏未破 → 副条压暗: 此时蛋【打不到】(battle_targeting 里单体+AoE 都不锁它),
	#   副条会一直满着不动。压暗就把"现在还打不到蛋"这个状态说出来了, 破栏后恢复全亮
	#   —— 副条从"静止的装饰"变成有信息量的状态指示。
	## ★2026-10-07 按【侧】记: 一方团灭只破那一方的围栏 —— 原来"有任何一颗蛋围着就整行压暗",
	##   破蛋窗口里正在挨打的那颗蛋看不出"现在能打了"。亮度(压暗/呼吸)由 topbar_status._tick_egg_glow 每帧上;
	##   ★压暗调 RGB 不调 alpha: 半透的米黄压在深色背景上会被拉成灰管子。
	_pk_fenced = {"left": false, "right": false}
	for u in battle._units:
		if u.get("_isEgg", false) and u.get("_egg_fence", false):
			_pk_fenced[str(u.get("egg_side_lr", "left"))] = true
	if _topbar != null:
		_topbar.refresh()


## 这一侧的蛋还围着吗(围着 = 打不到)。
func egg_fenced(side: String) -> bool:
	return bool(_pk_fenced.get(side, true))


## 蛋副条一段的起点 x。左段从百分比斜牌内侧起; 右段从 VS 槽右沿起(外端同样让给右牌)。
func _pk_egg_x0_of(left: bool) -> float:
	return (PK_TAG_W + 6.0) if left else (_pk_seg_cur + PK_VS)


## 蛋副条顶 y(主条下面那一行)。
func _pk_egg_y() -> float:
	return PK_H + PK_EGG_GAP + 1.0

## 千分位。1234 → "1,234"
func _pk_num(v: float) -> String:
	var s := str(int(round(v)))
	var out := ""
	var c := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		c += 1
		if c % 3 == 0 and i > 0:
			out = "," + out
	return out


## 把当前显示值画成两段的填充宽度(含残影)。
## ★左段贴【外侧左端】往右长, 右段贴【外侧右端】往左长 —— 掉血时从【内端】(靠中间那侧)
##   往外退, 露出自己框内的暗槽。这是格斗游戏的读法; 第一版是"一条长条中间开缝",
##   会被读成"从中心掉血"(用户 2026-07-30 指出)。
func _pk_apply() -> void:
	if _pk_fill_l == null or not is_instance_valid(_pk_fill_l):
		return
	var inner: float = _pk_seg_cur - 4.0   # 减掉 2px 边框×2 (★运行时段宽, 窄屏才不会溢出)
	var h: float = PK_H - 4.0
	# ★三层宽度: 残影 ≥ 当前值 ≥ 低水位。
	#   掉血时 低水位=当前值 → 回血带宽度为 0(完全看不见), 露出的是残影;
	#   回血时 残影=当前值 → 残影宽度为 0, 露出的是回血带。两者天然互斥, 不会同时出现。
	_pk_put(_pk_trail_l, true, _pk_trail_vl, inner, h, 2.0)
	_pk_put(_pk_fill_l, true, _pk_shown_l, inner, h, 2.0)
	_pk_put_band(_pk_gain_l, true, _pk_gain_vl, _pk_shown_l, inner, h, 2.0)
	_pk_put(_pk_trail_r, false, _pk_trail_vr, inner, h, 2.0)
	_pk_put(_pk_fill_r, false, _pk_shown_r, inner, h, 2.0)
	_pk_put_band(_pk_gain_r, false, _pk_gain_vr, _pk_shown_r, inner, h, 2.0)
	var eh: float = PK_EGG_H - 4.0
	var ey: float = _pk_egg_y() + 2.0
	var ein: float = _pk_egg_w - 4.0
	_pk_put(_pk_egg_l, true, _pk_egg_sl, ein, eh, ey, _pk_egg_x0_of(true))
	_pk_put(_pk_egg_r, false, _pk_egg_sr, ein, eh, ey, _pk_egg_x0_of(false))


## 放一条【区间带】: 只覆盖 [a, b] 这一段(a<b), 用于回血带。a>=b 时宽度为 0(等于隐形)。
## ★左段从外侧左端往右长, 所以区间 [a,b] 的左沿在 a; 右段镜像, 左沿在 (1-b)。
func _pk_put_band(cr: Control, left: bool, a: float, b: float, inner: float, h: float, y: float) -> void:
	if cr == null or not is_instance_valid(cr):
		return
	a = clampf(a, 0.0, 1.0)
	b = clampf(b, 0.0, 1.0)
	var w: float = maxf(0.0, (b - a) * inner)
	if left:
		cr.position = Vector2(2.0 + a * inner, y)
	else:
		cr.position = Vector2(_pk_seg_cur + PK_VS + 2.0 + (inner - b * inner), y)
	cr.size = Vector2(w, h)
	_pk_slant_size(cr, cr.size)


## 放一条填充。left=true 贴外侧左端; false 贴外侧右端。
## ★参数类型 Control 而不是 ColorRect —— 主条填充现在是 TextureRect(竖向渐变), 副条仍是 ColorRect。
## sx = 这一段的起点 x(默认主条那一段: 左 0 / 右 段宽+VS)。
func _pk_put(cr: Control, left: bool, frac: float, inner: float, h: float, y: float, sx: float = -1.0) -> void:
	if cr == null or not is_instance_valid(cr):
		return
	var w: float = clampf(frac, 0.0, 1.0) * inner
	var x0: float = sx if sx >= 0.0 else (0.0 if left else _pk_seg_cur + PK_VS)
	if left:
		cr.position = Vector2(x0 + 2.0, y)
	else:
		cr.position = Vector2(x0 + 2.0 + (inner - w), y)
	cr.size = Vector2(w, h)
	_pk_slant_size(cr, cr.size)     # ★宽度变了要重喂, 否则斜边角度跟着宽度变形


## 每帧驱动: 平滑两条填充 + 残影追赶 + VS 徽标三种动态 + 每 PK_SAMPLE 秒重扫 _units。
## 由 battle_render._render_step 调用(渲染路, 不进 sim → 不影响确定性)。
func _pk_tick(delta: float) -> void:
	if _pk_bar == null or not is_instance_valid(_pk_bar):
		return
	_pk_acc += delta
	if _pk_acc >= PK_SAMPLE:
		_pk_acc = 0.0
		_pk_refresh()
	# 主条填充 + 残影。掉血瞬间: 填充先退, 残影留在原位再慢慢追 → 看得出"刚掉了这一段"
	var pl: float = _pk_shown_l
	var pr: float = _pk_shown_r
	_pk_shown_l = _pk_ease(_pk_shown_l, _pk_target_l, delta)
	_pk_shown_r = _pk_ease(_pk_shown_r, _pk_target_r, delta)
	if _pk_shown_l < pl - 0.0001:
		_pk_hit_l = 1.0                   # 左方掉血 → 触发脉冲
	if _pk_shown_r < pr - 0.0001:
		_pk_hit_r = 1.0
	# ★★残影就是【平滑渐退】, 不做停顿。
	#   我一度加过"掉血后原地停 0.45 秒再收"(出发点: 小额掉血会被瞬间追上),
	#   用户看实机后否掉 ——「掉血特效停0.45秒的这个不好, 不如之前的渐退」。整段已删。
	# ★★回血带的上涨触发必须和掉血触发【并排】写在这儿 —— 不能挪到下面。
	#   下面两行会把 _pk_prev_shown 刷成当前值, 之后再判 `shown > prev` 就【永远不成立】,
	#   停顿一次都触发不了 → 回血带被瞬间追平 = 等于没做。
	#   我第一版就写在下面, 门禁「停顿期内低水位原地不动」当场抓到(停顿中 0.2397 vs 停顿前 0.2199)。
	if _pk_shown_l > _pk_prev_shown_l + 0.0005:
		_pk_gain_hold_l = PK_GAIN_HOLD
	if _pk_shown_r > _pk_prev_shown_r + 0.0005:
		_pk_gain_hold_r = PK_GAIN_HOLD
	_pk_prev_shown_l = _pk_shown_l
	_pk_prev_shown_r = _pk_shown_r
	_pk_trail_vl = maxf(_pk_shown_l,
		_pk_lerp_to(_pk_trail_vl, _pk_shown_l, delta * PK_TRAIL_SMOOTH))
	_pk_trail_vr = maxf(_pk_shown_r,
		_pk_lerp_to(_pk_trail_vr, _pk_shown_r, delta * PK_TRAIL_SMOOTH))
	# ★回血带 = 残影的【镜像】。低水位用 minf(当前值, …) 夹住: 掉血时它跟着当前值瞬间下来
	#   (回血带宽度归零), 只有【涨】的时候才滞后 → 露出刚回的那一段。
	#   触发同样必须是"填充这一帧上升了"(跟上一帧比), 不能写成"低水位低于填充" ——
	#   后者在整个追平过程中一直成立, 停顿被每帧刷新 → 回血带永远不收。(残影那条栽过, 见上。)
	_pk_gain_hold_l = maxf(0.0, _pk_gain_hold_l - delta)
	_pk_gain_hold_r = maxf(0.0, _pk_gain_hold_r - delta)
	# (原来这儿还有一行"停顿期也把低水位夹到 <= 填充"。反向验证证明它【冗余】——
	#  删掉后门禁照样全绿: 下面 lerp 那两行自带 minf 已经夹住了; 而停顿期内即使
	#  低水位高于填充, _pk_put_band 的 maxf(0, b-a) 也会把带子宽度算成 0 = 隐形。
	#  验证不到的代码不留 —— 留着就是"看起来在防什么但其实没人证明过"。)
	if _pk_gain_hold_l <= 0.0:
		_pk_gain_vl = minf(_pk_shown_l,
			_pk_lerp_to(_pk_gain_vl, _pk_shown_l, delta * PK_GAIN_SMOOTH))
	if _pk_gain_hold_r <= 0.0:
		_pk_gain_vr = minf(_pk_shown_r,
			_pk_lerp_to(_pk_gain_vr, _pk_shown_r, delta * PK_GAIN_SMOOTH))
	_pk_egg_sl = _pk_ease(_pk_egg_sl, _pk_egg_tl, delta)
	_pk_egg_sr = _pk_ease(_pk_egg_sr, _pk_egg_tr, delta)
	_pk_apply()
	# 脉冲衰减
	_pk_hit_l = maxf(0.0, _pk_hit_l - delta * PK_HIT_DECAY)
	_pk_hit_r = maxf(0.0, _pk_hit_r - delta * PK_HIT_DECAY)
	_pk_low_tick()
	_pk_vs_tick(delta)
	if _topbar != null:
		_topbar.tick(delta)


## 低血量警示: 低于 PK_LOW 时该侧填充开始明暗闪烁, 越低闪得越狠。
## ★为什么要有: 第一版 5% 和 95% 除了【长度】没有任何区别 —— 而血条的标准语言
##   就是"快没了要喊一声"。闪烁用相位算(不用 tween), 结算后停(和 VS 呼吸同理)。
func _pk_low_tick() -> void:
	if _pk_fill_l == null or not is_instance_valid(_pk_fill_l):
		return
	_pk_fill_l.modulate = _pk_low_mod(_pk_shown_l)
	_pk_fill_r.modulate = _pk_low_mod(_pk_shown_r)


func _pk_low_mod(frac: float) -> Color:
	if battle._settled or frac >= PK_LOW or frac <= 0.0:
		return Color.WHITE
	# 越接近 0 闪得越狠(幅度 0.18 → 0.42)
	var sev: float = 1.0 - clampf(frac / PK_LOW, 0.0, 1.0)
	var amp: float = lerpf(0.18, 0.42, sev)
	var k: float = 1.0 + sin(_pk_phase * TAU * PK_LOW_HZ) * amp
	return Color(k, k, k, 1.0)


## VS 徽标: ①呼吸 ②优势方染色 ③受伤脉冲。全按相位算, 不用 tween。
func _pk_vs_tick(delta: float) -> void:
	if _pk_vs == null or not is_instance_valid(_pk_vs):
		return
	# ★结算后停掉呼吸: _pk_tick 走的是渲染路, 结算屏上它照跑 —— 那个 VS 会在结果画面上
	#   一直一呼一吸, 很吵。停在中性尺寸(而不是停在某个呼吸相位上)。
	if battle._settled:
		_pk_vs.scale = Vector2.ONE
		if _pk_vs_glow != null and is_instance_valid(_pk_vs_glow):
			_pk_vs_glow.modulate = Color(1, 1, 1, 0.0)
		return
	_pk_phase = fmod(_pk_phase + delta, 1000.0)
	var hit: float = maxf(_pk_hit_l, _pk_hit_r)
	# ① 呼吸(±3%) + ③ 受伤时徽章弹一下
	var sc: float = 1.0 + sin(_pk_phase * 2.4) * 0.03 + hit * 0.16
	_pk_vs.scale = Vector2(sc, sc)
	# ② 优势方染色 —— 染【光晕】不是染方框(方框已删)。
	#   染色系数 ×1.4: 差 0.36 就吃满, 优势明显时一眼读得出偏哪边。
	var adv: float = clampf(0.5 + (_pk_shown_l - _pk_shown_r) * 1.4, 0.0, 1.0)
	var tint: Color = _pk_side_col(false).lerp(_pk_side_col(true), adv)   # 偏左 ⇒ 左那一段的队色(看的人是 B 时左是紫)
	if _pk_vs_glow != null and is_instance_valid(_pk_vs_glow):
		# 光晕强度: 常态随呼吸微动; 掉血时炸亮一下
		var amp: float = 0.20 + sin(_pk_phase * 2.4) * 0.04 + hit * 0.45   # ★基础强度也收一档
		_pk_vs_glow.modulate = Color(tint.r, tint.g, tint.b, clampf(amp, 0.0, 1.0))
		var gs: float = 1.0 + hit * 0.35
		_pk_vs_glow.scale = Vector2(gs, gs)
		_pk_vs_glow.pivot_offset = _pk_vs_glow.size * 0.5


## 向目标平滑一步; 收敛就【吸附】—— 否则无限逼近会永远留半像素缝。
func _pk_ease(cur: float, target: float, delta: float) -> float:
	var d: float = target - cur
	if absf(d) < 0.0008:
		return target
	return cur + d * clampf(delta * PK_SMOOTH, 0.0, 1.0)


## 残影专用: 只朝目标靠近(不吸附), 由调用方用 maxf 保证不低于填充。
func _pk_lerp_to(cur: float, target: float, k: float) -> float:
	return cur + (target - cur) * clampf(k, 0.0, 1.0)


## HUD 小按钮统一样式: 半透明深底 + 圆角 + hover 高亮.
func _build_log_panel() -> void:
	battle._log_panel = Panel.new()
	battle._log_panel.position = Vector2(24, 300); battle._log_panel.size = Vector2(440, 380)
	battle._log_panel.visible = false
	battle._log_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	var psb = StyleBoxFlat.new()
	psb.bg_color = Color(0.03, 0.05, 0.08, 0.92)
	psb.border_color = Color(0.4, 0.55, 0.72, 0.5)
	psb.set_border_width_all(2)
	## ★直角, 不要圆角(2026-08-16)。圆角矩形是 CSS 的长相 —— 用户说的"网页味"里就有这一条,
	##   而我自己在方案里写过"直角"却没做。像素风的框不该有抗锯齿圆角。
	psb.set_corner_radius_all(0)
	battle._log_panel.add_theme_stylebox_override("panel", psb)
	var vb = VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 12; vb.offset_top = 10; vb.offset_right = -12; vb.offset_bottom = -12
	vb.add_theme_constant_override("separation", 6)
	battle._log_panel.add_child(vb)
	var hdr = Label.new()
	## ★2026-09-28 摘掉 emoji。项目 2026-08-16 就定了「全去 emoji」(根治绿块 + 跨平台一致),
	##   状态签那一轮换完了 —— 这里和战报浮层的四个页签是漏网的两处。
	##   这块面板只在调试场(DEBUG_EDIT)出现, 但"一处一个例外"攒起来就是没有规矩。
	hdr.text = "战斗日志"
	hdr.add_theme_font_size_override("font_size", 17)
	hdr.add_theme_color_override("font_color", Color("#cfe6ff"))
	vb.add_child(hdr)
	battle._log_rt = RichTextLabel.new()
	battle._log_rt.bbcode_enabled = true
	battle._log_rt.scroll_active = true
	battle._log_rt.scroll_following = true
	battle._log_rt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	battle._log_rt.add_theme_font_size_override("normal_font_size", 14)
	vb.add_child(battle._log_rt)
	battle._log_panel.z_index = HUD_Z
	battle._ui_layer.add_child(battle._log_panel)


## 日志开关: 显/隐面板; 打开时用累积的 _battle_log 重建文本.
## 双方各 spawn 一个训龟大师(用户2026-07-22 需求3: 己方玩家控制, 对面人机)。
## 站位: 各自基地【后方角落】—— 它射程 2000 够到全场, 不需要靠前; 放角落才像"场外监视者",
## 也不会挤进战线影响分离/避障。
## ★幂等: 已经有了就不重复建 —— _spawn._spawn_teams 与 battle._dl_sys._dl_build_lane_field 都会调, 双路模式下
##   若两边都跑到会 spawn 两个(实测双路走的是后者, 但留这道闸防将来改动)。
## `act` / `pas` 非 null 时用它们(逐帧直播播放端: 按流里我方大师的 `_tr_active` / `_tr_passive` 建, 不读看的人自己的 GameState)。
func _build_spell_disc(act = null, pas = null) -> void:
	if battle._spell_disc != null and is_instance_valid(battle._spell_disc):
		return
	if battle._ui_layer == null:
		return
	# 圆盘显示【我方大师已装配的技能】图标(缺图→无图标, 不崩)。
	#
	# ★用户 2026-07-28 报「选了魔法石, 局内右边图标不是魔法石」——
	#   根因: 魔法石是【被动】, trainer_active_skill() 返回 "" → sid="" →
	#   TRAINER_SKILLS.get("", {}) 取不到 → 回落默认值 HOOK_ICON, 于是永远显示钩锁。
	#   而 TRAINER_SKILLS 里【根本没有 magic_stone 条目】(它只收主动技),
	#   被动的图标另存在 TrainerConfigScene.SKILLS 里 —— 两张表各存一半, 这本身就是分歧源。
	#   这里按【装配的那个 id】直接取图, 主动被动一视同仁。
	var _act: String = str(act) if act != null else GameState.trainer_active_skill()
	var _pas: String = str(pas) if pas != null else GameState.trainer_passive_skill()
	var sid: String = battle._valid_active(_act) if _act != "" else ""
	var ipath: String = PASSIVE_ICONS.get(_pas, "") if sid == "" else str(battle.TRAINER_SKILLS.get(sid, {}).get("icon", battle.HOOK_ICON))
	if ipath == "":
		ipath = battle.HOOK_ICON
	var icon: Texture2D = load(ipath) if ResourceLoader.exists(ipath) else null
	battle._spell_disc = battle.SpellDisc.new()
	battle._spell_disc.setup(icon)   # ★U2: 只读(冷却 + 魔法石层数), 不再接施法回调
	var vp: Vector2 = Vector2(battle.get_viewport().get_visible_rect().size)
	var m: Vector4 = SafeArea.margins(vp, 18.0)
	battle._spell_disc.position = Vector2(vp.x - battle.SpellDisc.R * 2.0 - m.z, vp.y - battle.SpellDisc.R * 2.0 - m.w)
	battle._spell_disc.z_index = HUD_Z
	battle._ui_layer.add_child(battle._spell_disc)
	if sid == "" and _pas != "":
		_build_passive_ring(battle._spell_disc)


## 装配的是【被动】时, 圆盘上加一圈持续旋转的紫色符环 —— 表示"被动生效中"。
##
## 由来: 用户 2026-07-28 问"没有循环绕圈的特效"。代码里原本自己写着
## 「R2 再给圆盘加"被动生效中"循环特效」—— 是当时推迟的待办, 不是坏了。
##
## ★被动没有冷却也不能点, 圆盘对它来说本来是【纯状态指示】。转起来是为了让人知道
##   "它在工作", 而不是"这个键是灰的/坏的"。
func _build_passive_ring(disc: Control) -> void:
	var ring := TextureRect.new()
	ring.texture = VfxTex._make_ring_texture(Color("#c86bff"))
	ring.modulate = Color("#c86bff")   # 环贴图是白底, 上色靠 modulate(见 _make_ring_texture 注释)
	ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ring.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var d: float = battle.SpellDisc.R * 2.3
	ring.size = Vector2(d, d)
	# ★pivot 必须设在中心, 否则 rotation 会绕左上角转 —— 看起来是"在屏幕上画圈跑"而不是"自转"
	ring.pivot_offset = ring.size * 0.5
	ring.position = Vector2(battle.SpellDisc.R, battle.SpellDisc.R) - ring.size * 0.5
	disc.add_child(ring)
	# 无限循环旋转。用 tween 而不是 _process: 这是纯 UI 演出, 不进战斗时钟, 也不受暂停影响。
	var tw := ring.create_tween().set_loops()
	tw.tween_property(ring, "rotation", TAU, 3.2).from(0.0)


## 训龟大师立绘。现行三个形象见 TrainerSystem._APPEARANCE_SPRITES(#22: 旧潜水员图 pets/trainer.png 与 TRAINER_SPRITE 已删)。
## ★没真图时【退回占位并 push_warning】而不是静默兜底: 占位是小龟, 和冒险家长得完全不一样,
##   悄悄用会让人(包括我自己)以为形象已经做完了。门禁 verify_trainer 也断言这条 warning 存在。
## 这一局的结果**封存了吗** —— 封存 = 存档里记着一场「待揭晓」的决赛场。
## ★★三个调用点(双路 `_dl_finish` / 判负收尾 `_forfeit_match` / 单路结束)都**不传**这个判据, 由本函数自己问:
##   各判一次必然有一处落后, 而落后的后果就是屏幕说的和账上记的对不上。
## ★判据是**存档里真的有待揭晓**, 不是"今天星期几": 后者会让横幅与结算各判一次,
##   而那两处一旦漂开, 屏幕说的和账上记的就对不上了。
func _banner_sealed() -> bool:
	var gs = battle.get_node_or_null("/root/GameState")
	if gs == null:
		return false
	var p = gs.get("finals_pending_reveal")
	return p is Dictionary and not (p as Dictionary).is_empty()


## 延时结算屏的入口(蛋碎后晚 1.2 秒): 等的这段时间里场景可能已经被换掉(退出/回主菜单)。
func show_banner_if_alive(won: bool) -> void:
	if battle == null or not is_instance_valid(battle) or not battle.is_inside_tree():
		return
	_show_banner(won)


func _show_banner(won: bool, _sealed_hint: bool = false) -> void:
	if battle._settled:
		return
	if battle._replay.is_playing():   # 回放: 不出结算卡(它的按钮会去商店/主菜单/下一场), 只出回放自己的收尾
		## ★服务器裁判局(周六看自己那一场): 账在播之前已按服务器结果记完 ⇒ 放完走正常结算屏, 胜负以服务器为准。
		if not _RW.dress_settle(battle):
			battle._settled = true
			show_replay_end(won)
			return
		won = _RW.server_won(battle)
		if _replay_ui != null and _replay_ui.root != null and is_instance_valid(_replay_ui.root):
			_replay_ui.root.visible = false   # 「退出」与状态牌收起(结算屏有自己的按钮)
	battle._settled = true
	# ★仍然解除 get_tree().paused —— 暂停按钮虽已移除(用户2026-07-30), 但树可能被别处暂停,
	#   结算屏必须能动。这里不假设"没人会暂停"。
	if battle.get_tree().paused:
		battle.get_tree().paused = false
	## ══════════════════════════════════════════════════════════════
	##  ★★2026-08-10 收掉【战中伤害统计面板】—— 不收它玩家会被卡在结算屏
	## ══════════════════════════════════════════════════════════════
	## 用户实测:「战斗结束后如果名单很多, 玩家根本点不到回到主菜单的按钮」。
	## 根因: `dmg_stats_panel` 有个 **0.4 秒自刷计时器**, 而 `render()` 第一行就是
	##   `_to_front()` —— 把自己移到 `_ui_layer` 末尾(同层树序 = 绘制层级, 后者在上)。
	##   结算卡是在 `_show_banner` 里建的, 树序比它小 ⇒ **面板 0.4 秒内就压到结算卡上面**,
	##   名单越长面板越高, 盖住按钮 ⇒ 点不到, 而且它是**自愈式**的(压下去 0.4 秒又上来)。
	##   探针实测: 25 个单位时 面板树序 64 / 结算卡 38, 面板 y 100~530。
	## ⇒ 结算是**模态**的, 战中浮层一律收掉(投降面板早就这么做了, 只是漏了这一个)。
	##   数据也没丢: 结算卡自己就有一张更全的战斗数据表。
	if battle._dmg_stats != null and battle._dmg_stats.panel != null \
			and is_instance_valid(battle._dmg_stats.panel):
		battle._dmg_stats.panel.visible = false
	battle._log("[color=%s]%s[/color]" % ["#ffd93d" if won else "#ff6b6b", "胜利" if won else "失败"])
	# §AUDIO: 结算 — 胜方放 victory、败方放 defeat; BGM 淡出收尾.
	## ★2026-11-04 补上胜利音(原来只有 defeat.wav, 赢了是静悄悄的): 两条都来自音效事件表(build_sfx.py),
	##   门禁 verify_sfx_events 量「文件在 + 这里真的播了」。
	battle._audio_sys._sfx_simple("victory" if won else "defeat")
	var a = battle._audio_sys._audio()
	if a != null:
		a.stop_bgm()
	var gs = battle.get_node_or_null("/root/GameState")
	## ═══════════════════════════════════════════════════════════════════════
	##  ★★★2026-10-04 结算屏改成【三页】(战果 / 我方 / 敌方) —— 本体在 settle_screen.gd
	## ═══════════════════════════════════════════════════════════════════════
	## 用户反问「为什么一页这么小, 为什么只有1页」→ 方案书 docs/plans/20261004-结算屏重做.md。
	## 旧版(2026-08-02 起)是一张居中卡片: 标题→后果→比分→奖励→两队战报→按钮 全竖在一列,
	##   表格排最后分高度只剩屏高 23%、两队并排字放不大(13px = 手机 7pt)。
	## 历次决定照旧保留: 4 列与列名 / 零值「·」/ MVP 按单位认 / 按钮在滚动区外永远点得到 /
	##   淘汰不给商店 / 教学走导演 / 周日封存 / 上传正反馈 —— 逐条见 settle_screen.gd 与本函数下文。
	## ★仍然【同步】建完(不 await): 门禁是「调 _show_banner 然后立刻量矩形」。
	var scr: Control = SettleScreenS.new()
	scr.name = "SettleScreen"
	battle._ui_layer.add_child(scr)            # 先入树 —— build 要读真实视口与安全区
	scr.build(battle, self, won, _banner_sealed())
	_settle = scr
	SimFinalsPilot.attach_result(battle)   # 模拟窗口周日自动驾驶: 决赛日那一局结算后自己回主菜单
	_settle_buttons(scr.btn_row)


## 结算屏的主按钮(右下角那一排)。★文字与去向的规矩都在这里, 版式在 settle_screen.gd。
func _settle_buttons(btn_row: HBoxContainer) -> void:
	var shop_tint := Color("#ffd27a")
	var shop_fc := Color("#ffe7a0")
	var menu_tint := Color("#c9d3de")
	var menu_fc := Color("#e8f0f6")
	# ★教程: 只有一颗「前往商店」(走导演推进到商店站); 没有「返回主菜单」——
	#   用户 2026-10-07「教程里就不应该有返回键啊，要一直跟着教程走啊」。
	#   ★点了才 next_scene_after 推进 stage(建按钮时不改状态)。
	var _td = battle.get_node_or_null("/root/TutorialDirector")
	if _td != null and _td.is_active():
		var tb: Button = battle._make_result_btn(SHOP_BTN_TEXT, shop_tint, shop_fc,
			func() -> void:
				_td.notify("settle_continue")
				SceneNav.go(battle.get_tree(), _td.next_scene_after("battle")))
		tb.name = "TutorialSettleShop"
		SettleScreenS.dress_btn(tb, shop_fc)
		btn_row.add_child(tb)
		_td.attach_guide(battle, "settle", func(nm: String) -> Rect2:
			return TutorialGuide.vis_rect(tb) if nm == "settle_shop" else Rect2())
		return
	## ★好友切磋: 「再来一局」(同一份对方快照) +「返回好友」。不给商店 —— 切磋不发奖, 也不是「打 → 买」那一环。
	##   2026-10-30 排行榜上也能切磋 ⇒ 这颗键回发起的那一页(`Spar.back_scene` / `back_label`: 「返回排行榜」/「返回好友」)。
	if Spar.is_active():
		if spar_exit != null:
			spar_exit.hide()   # 结算屏上有「再来一局 / 返回」, 左下角那颗收起
		var ab: Button = battle._make_result_btn("再来一局", shop_tint, shop_fc,
			func() -> void: Spar.again(battle.get_tree()))
		ab.name = "SparAgain"
		SettleScreenS.dress_btn(ab, shop_fc)
		btn_row.add_child(ab)
		var back := Spar.back_scene()
		var fb: Button = battle._make_result_btn(Spar.back_label(), menu_tint, menu_fc,
			func() -> void: SceneNav.go(battle.get_tree(), back))
		fb.name = "SparBack"
		SettleScreenS.dress_btn(fb, menu_fc)
		btn_row.add_child(fb)
		return
	# ★★2026-08-02 补【前往商店】主按钮: 自走棋的核心节奏是「打 → 买 → 再打」。
	#   ⚠ 赛季淘汰时【商店是锁的】(GameState.is_eliminated() → 锁匹配+商店,
	#     见 MainMenuScene.gd, 用户 2026-07-24 拍板"淘汰锁定"), 所以淘汰后不给这个按钮。
	var _gs2 = battle.get_node_or_null("/root/GameState")
	var _elim: bool = _gs2 != null and _gs2.is_eliminated()
	if not _elim:
		var sb: Button = battle._make_result_btn(SHOP_BTN_TEXT, shop_tint, shop_fc,
			func() -> void: SceneNav.go(battle.get_tree(), SHOP_SCENE))
		SettleScreenS.dress_btn(sb, shop_fc)
		btn_row.add_child(sb)
	var mb: Button = battle._make_result_btn("返回主菜单", menu_tint, menu_fc,
		func() -> void: SceneNav.go(battle.get_tree(), "res://scenes/MainMenu.tscn"))
	SettleScreenS.dress_btn(mb, menu_fc)
	BackKey.tag(mb)           # 结算屏上按安卓返回键 = 返回主菜单
	btn_row.add_child(mb)


## 结果标题下面那一句 —— 说【这一场对玩家意味着什么】, 而不是罗列数字。
## 旧版把它和奖励数字塞在同一行、还用括号写成 "(练习赛 · 无赛季奖励)" "(失一命)"。
func _result_subtitle(won: bool, gs) -> String:
	if Spar.is_active():
		return Spar.SUBTITLE
	if not battle._had_season or gs == null:
		return "练习赛不计入赛季进度。"
	## ★★2026-10-03 周六实操 S3/S17: 周六输了写着「消耗 1 点生命」(周六根本不掉命), 出局那场也不说出局。
	##   周六这一支必须排在「生命已耗尽」前面: 0 命但已晋级的人周六照常打闯关赛。
	## ★2026-10-26 改成完整句子: 战绩 + 这一场之后的处境(再胜几场 / 再负几场 / 已晋级 / 到此结束), 句子在 phase2_config 一处。
	if str(battle._last_settle_kind) == _P2C_HUD.SETTLE_GAUNTLET:
		return _P2C_HUD.gauntlet_settle_line(int(gs.gauntlet_wins), int(gs.gauntlet_losses))
	## ★★2026-10-04 周日实操连带: v0.19.525 让决赛局真的按决赛日结算之后, 这里没有决赛那一支 ⇒
	##   落到积分赛那句「赛季胜场 +1 / 消耗 1 点生命」—— 周日不掉命, 胜负也要等揭晓, 两句都是假的。
	##   (之前一直走的是闯关赛那一支, 所以这个缺口从没露出来过。) 排在「生命已耗尽」前面: 0 命的晋级者周日照常打。
	if str(battle._last_settle_kind) == _P2C_HUD.SETTLE_FINALS:
		## ★2026-10-07: 说清是哪一段(小组赛 / 冠军杯赛) —— 组号在待揭晓那一单上(结算时 finals_match 已清)。
		var _pr = gs.get("finals_pending_reveal")
		var _bk: int = int((_pr as Dictionary).get("bucket", -1)) if _pr is Dictionary else -1
		return Lang.t("%s不消耗生命，结果于下轮开播时公布。") % _P2C_HUD.finals_stage_name(_bk)
	if gs.is_eliminated():
		return "生命已耗尽，本大轮已出局。"   # 2026-10-06 与主菜单「本大轮已出局」同一个词(60 人实操台账)
	if battle._last_was_exhibition:
		return "表演赛不消耗生命。"
	## ★2026-10-26 积分赛晋级那一局(第 11 胜): 说清已经晋级(原来只写「赛季胜场 +1」, 晋级这件事一个字没有)。
	if not _promotion_moment(won, false, gs).is_empty():
		return Lang.t("积分赛 %d 胜，已晋级周六闯关赛。") % int(gs.season_wins)
	return "赛季胜场 +1" if won else "消耗 1 点生命"


## 结果大字。★闯关赛第 4 胜那一局换成「已晋级！」(荒野乱斗全球锦标赛挑战结算大字同一个写法, 2026-10-26)。
##   状态是 IN 而这一局是闯关赛 ⇒ 这一局就是第 4 胜(晋级之后开不了闯关局)。
func _result_headline(won: bool, sealed: bool, gs) -> String:
	if sealed:
		return "结果已封存"
	## ★2026-10-26 积分赛第 11 胜那一局同样写「已晋级！」(两处晋级同一个判据 `_promotion_moment`)。
	if not _promotion_moment(won, sealed, gs).is_empty():
		return "已晋级！"
	return "胜利" if won else "失败"


## 这一局是不是「晋级那一局」(2026-10-26 · 方案书 docs/plans/20261026c-周末弹窗美术.md):
##   返回 [本站, 下一站, 大字, 一行] 或 []。结算屏据此先整屏演一遍徽章变身(StageCeremony)。
##   积分赛: 赢下这一局后赛季胜场恰好到晋级线 ⇒ 积分赛 → 闯关赛(到线之后再赢不再演);
##   闯关赛: 赢下这一局后战绩进入 GAUNTLET_IN(第 4 胜; 晋级后不能再打, 所以这一局就是那一局)⇒ 闯关赛 → 决赛日。
func _promotion_moment(won: bool, sealed: bool, gs) -> Array:
	if sealed or not battle._had_season:
		return []
	return promotion_for(str(battle._last_settle_kind), won, bool(battle._last_was_exhibition), gs)


## 同一个判据给出不了结算屏的那两条路用(主菜单补记 / 匹配屏「已记账但播不了」, 2026-10-26 只读排查):
##   那两处没有战斗场景, 只知道「这是闯关赛那一局、赢没赢」⇒ 判据拆成纯函数, 三处同一份。
static func promotion_for(sk: String, won: bool, exhibition: bool, gs) -> Array:
	if not won or gs == null:
		return []
	var anchor: int = _P2C_HUD.week_anchor_utc(int(_P2C_HUD.now_utc()))
	if sk == _P2C_HUD.SETTLE_RANKED and not exhibition \
			and int(gs.season_wins) == int(_P2C_HUD.PROMOTE_WINS) and not gs.is_eliminated():
		return [_P2C_HUD.PHASE_RANKED, _P2C_HUD.PHASE_GAUNTLET, "晋级闯关赛！",
			Lang.t("闯关赛：%s 开始") % _P2C_HUD.local_wd_hhmm(_P2C_HUD.phase_window_utc(_P2C_HUD.PHASE_GAUNTLET, anchor).x)]
	if sk == _P2C_HUD.SETTLE_GAUNTLET and str(gs.gauntlet_state()) == _P2C_HUD.GAUNTLET_IN:
		return [_P2C_HUD.PHASE_GAUNTLET, _P2C_HUD.PHASE_FINALS, "晋级决赛日！",
			Lang.t("决赛日%s：%s 开始") % [Lang.t(_P2C_HUD.STAGE_GROUP), _P2C_HUD.local_wd_hhmm(_P2C_HUD.finals_seat_ts(anchor))]]
	return []


## 副标题下面那一行小字: 下一步去哪 / 什么时候(只有闯关赛有, 其余返回 "")。
##   晋级: 周日几点开打(按设备时区, 用户 10-26「根据机子的时间去显示正确时间」)+ 提前晋级奖励;
##   已结束: 决赛日开放观战、下周二新一轮; 还在打: 闯关赛不消耗生命(周六输了以为掉命, 2026-10-03 实操 S3)。
func _result_detail(gs) -> String:
	if gs == null or not battle._had_season or str(battle._last_settle_kind) != _P2C_HUD.SETTLE_GAUNTLET:
		return ""
	var st: String = str(gs.gauntlet_state())
	if st == _P2C_HUD.GAUNTLET_IN:
		var seat: int = _P2C_HUD.finals_seat_ts(_P2C_HUD.week_anchor_utc(int(_P2C_HUD.now_utc())))
		var t: String = Lang.t("决赛日%s：%s 开始。") % [Lang.t(_P2C_HUD.STAGE_GROUP), _P2C_HUD.local_wd_hhmm(seat)]
		## 提前晋级奖励第 4 胜当场就发了(GameState.gauntlet_promote_bonus) ⇒ 读已发的账, 括号里说清这几场从哪来:
		##   玩家心里只有「4 胜晋级 3 负淘汰」, 不知道闯关赛共 6 场(用户 10-26「他是不明白为什么会有未打完的2场的」)。
		##   两句各占一行(窄屏 960 实拍: 连成一句会在「深海币」中间折断)。
		var gb: Dictionary = gs.gauntlet_backfill_summary() if gs.has_method("gauntlet_backfill_summary") else {}
		if int(gb.get("games", 0)) > 0:
			t += "\n" + _P2C_HUD.gauntlet_bonus_line(int(gb["games"]), int(gb["coins"]), int(gb["xp"]))
		return t
	if st == _P2C_HUD.GAUNTLET_OUT:
		return "决赛日开放观战。下一轮积分赛：下周二开始。"
	return "闯关赛不消耗生命。"


## 数据块一排: 每块 = 标签(小字灰) + 数值(大字亮)。练习赛没有赛季数据 → 返回 null 不占位。
func _build_reward_chips(gs, cap_fs: int = 13, val_fs: int = 24) -> Control:
	if not battle._had_season or gs == null:
		return null
	var lv: int = int(gs.get("season_level")) if gs.get("season_level") != null else 1
	## 看的人是 B(周六配对局): 播放期间 GameState 的等级是录像左方(A)那一份, B 自己那一份在右方快照(dual_ghost)里
	if ReplayRecorder.viewer_side(battle) == "b" and gs.get("dual_ghost") is Dictionary:
		lv = int((gs.get("dual_ghost") as Dictionary).get("season_level", lv))
	var items: Array = []
	## ★出局那一局不发币(见 RealtimeBattle3DScene 结算), 结算屏也不放「深海币 +0」这一格。
	if not (gs.has_method("is_eliminated") and gs.is_eliminated()):
		items.append(["深海币", "+%d" % battle._last_reward, Color("#ffd93d")])
	## ★★周末两天不放「剩余生命 / 赛季胜场」(2026-10-10 周六实操): 周六周日不扣命, 红字「2 / 6」只会让人以为输一场掉了命;
	##   赛季胜场又把闯关赛的胜场混了进去。周六换成闯关战绩(副标题里那一笔的大字版), 周日结果封存 ⇒ 两格都不放。
	var _sk := str(battle.get("_last_settle_kind")) if battle.get("_last_settle_kind") != null else ""
	var _weekend: bool = _sk == _P2C_HUD.SETTLE_GAUNTLET or _sk == _P2C_HUD.SETTLE_FINALS
	if _sk == _P2C_HUD.SETTLE_GAUNTLET:
		items.append(["闯关战绩", "%d-%d" % [int(gs.gauntlet_wins), int(gs.gauntlet_losses)], Color("#e8f0f6")])
	## ★2026-10-26 周末两天这一场给的经验原来不显示(方案书 §2 D)。数从结算那一刻真加的常量取(GameState.gauntlet_settle / finals_settle_sealed)。
	if _sk == _P2C_HUD.SETTLE_GAUNTLET:
		items.append(["经验", "+%d" % int(_P2C_HUD.GAUNTLET_XP_PER_MATCH), Color("#8fe0ff")])
	elif _sk == _P2C_HUD.SETTLE_FINALS:
		items.append(["经验", "+%d" % int(_P2C_HUD.FINALS_XP_PER_ROUND), Color("#8fe0ff")])
	elif not battle._last_was_exhibition and not _weekend:
		items.append(["剩余生命", "%d / %d" % [int(gs.hearts), int(_P2C_HUD.HEARTS_MAX)], Color("#ff8a8a") if int(gs.hearts) <= 2 else Color("#e8f0f6")])
	if not _weekend:
		items.append(["赛季胜场", "%d" % int(gs.season_wins), Color("#e8f0f6")])
	## ★★A5 的另一半(2026-09-19): 结算屏的本周配额读数。
	##   由来: 方案书 A5 写的是「主菜单**与结算屏**读数」, 而落地时只做了主菜单
	##   (`MainMenuScene.gd` 的状态行)。2026-09-18 查实 `grep ranked_used scripts/scenes/battle/`
	##   **零命中** —— 结算屏这半从来没做。★更糟的是我回填方案书时把「与结算屏」那半句
	##   一起改没了, 等于用回填动作把未完成的那一半**从账上抹掉**。
	## ★只在**这一场真吃了配额**时显示 —— 判据与记账/开闸共用 `phase_uses_ranked_quota()`。
	##   在不吃配额的阶段显示"本周 N/24"会误导; 反过来, 2026-09-22 之前这里写死
	##   `== "ranked"`, 而闯关赛/决赛日的玩法根本没上线、那几天配额照扣 ⇒
	##   **扣了却不显示**, 玩家看不出自己的额度在掉。同一判据第三处副本, 已并回去。
	if not battle._last_was_exhibition \
			and _P2C_HUD.phase_uses_ranked_quota(str(gs.get("week_phase"))):
		var used: int = int(gs.get("ranked_used")) if gs.get("ranked_used") != null else 0
		var quota: int = int(_P2C_HUD.RANKED_QUOTA)
		items.append(["本周场次", "%d / %d" % [used, quota],
			Color("#ff8a8a") if used >= quota else Color("#e8f0f6")])
	items.append(["赛季等级", "Lv.%d" % lv, Color("#e8f0f6")])
	## ★阵容同步坏了要**看得见**(2026-09-01)。
	##   由来: 用户问「我刚刚打了1把赢的上传了吗」, 一查后端整个不在了
	##   (Deno Deploy 回 DEPLOYMENT_NOT_FOUND), 而上传是"发完就忘" ⇒ 游戏里零提示,
	##   他不问我就永远不知道。**静默失败比失败本身危险: 失败会被修, 静默不会。**
	## ★只在"配了地址但一次都没成功"时出现 —— 没配地址是【有意关掉】(当前就是),
	##   那种情况不该报警, 否则天天见到就没人看了。
	## ★★2026-09-28 值从「失败」改成「没传上去」。
	##   「阵容同步 / 失败」两个毛病:
	##     ① **"失败"这两个字在结算屏上有别的意思** —— 同一屏最大那行字就是胜/负,
	##        一个写着"失败"的小块摆在奖励里, 第一眼读成"这局输了"。
	##     ② 它没说发生了什么。"没传上去"直接说清: 东西没送出去。
	## ★★2026-09-28(第二轮) 标签「阵容同步」→「阵容上传」。
	##   ① "同步"是网络内部词 —— 玩家不知道同步的是什么、和谁同步。
	##   ② 为什么是"上传"而不是另造一个词(比如"留档"): **成功那一行已经在用"上传"** ——
	##      `_attach_upload_flash` 印的是「阵容已上传 · 别人可能会打到你」。
	##      成功说"上传"、失败说"留档"就是同一件事两个名字, 正是这一轮在清的毛病。
	##      ("上传"也不是后台词: 它是每个用手机的人都在用的词, 与"同步/数据/统计"不同档。)
	##   ⚠ `tests/verify_backend_not_silent.gd` ⑤ 原来断言 `hud.contains("阵容同步")` ——
	##     那是**抄源码字面量**, 改文案就红。同日把它改成量**接线**
	##     (`looks_broken()` 的读数后面真的跟着一次 `items.append`), 屏幕上那个词
	##     由 `verify_hud_gamefeel` ① 接手守(它渲染真 chip 再读文本)。
	if RemotePoolRef.looks_broken():
		items.append(["阵容上传", "上传失败", Color("#ff8a8a")])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 30)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for it in items:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 1)
		var cap := Label.new()
		cap.text = str(it[0])
		cap.add_theme_font_size_override("font_size", cap_fs)
		cap.add_theme_color_override("font_color", Color("#7d8b9c"))
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(cap)
		var val := Label.new()
		val.text = str(it[1])
		if str(it[0]) == "深海币":
			val.name = "RewardCoins"   # 结算屏上那一下「数出来」按名字找(`_pop_coin_chip`)
		val.add_theme_font_size_override("font_size", val_fs)
		val.add_theme_color_override("font_color", it[2])
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(val)
		row.add_child(col)
	return row


## 结算横幅元素逐个淡入(原来整块瞬间弹出, 没有节奏)
func _banner_fade_in(c: Control, delay: float) -> void:
	c.modulate.a = 0.0
	var tw = battle.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(c, "modulate:a", 1.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## ════════════════════════════════════════════════════════════════════
##  ★★★ 结算战报表【零值不印数字】(2026-10-02)
## ════════════════════════════════════════════════════════════════════
## 由来: 用户两次点名这一屏(「这些 ui 很 ai 味」/「每场打完后结算界面能下滑吗,
##   不能啊, 有很多单位看不到啊」)。今天把这一屏**自己量了一遍**:
##
##   · 工具 `tests/probes/_probe_ig_geom.gd`(遍历真控件树, 不读常量) + 自己的计数脚本
##   · v0.19.504 · 1560x720 · 每侧注入 14 只(共 34 只) ⇒ 屏上 **89 个数字 token**
##     (= 看得见的 22 行 x 4 个数值格 + 底下那行「还有 12 只」里的 12)
##   · 同一口径跑 2026-09-29 那份存档(v0.19.472·37 只) ⇒ **逐位复现 104**
##     ⇒ 「一屏 104 个数字」这个数**是真的**, 只是它量的是一份 37 只的合成名单,
##        而且 56px 溢出修掉之后可见行从 26 掉到 22, 同场景今天是 89。
##   · 真实对局(未注入, 3v3 = 6 只) ⇒ **24 个**。
##
## ★ 参考侧(C:/tmp/uiref · 11 张同品类结算屏, 2026-09-29 标注):
##     数字个数 0,0,0,0,0,1,6,10,10,14,40 —— 中位 1, 最大 40(Tennis Manager,
##     11 张里**唯一**一张有逐单位数据表的)。
##     而**逐单位那几张给每只龟印几个数**才是可比的那一维:
##       Brawl Stars 每只 **2** 个 / Heroes of Rings 每只 **1** 个(EXP)。
##     我们是每只 **4** 个 —— 这是这一屏超标的真正形状。
##
## ★ 为什么不是直接砍列: 哪几列显示是**用户 2026-08-02 当场拍过板的**
##   (「去掉暴击与剩余血量, 保留承受伤害」), 我不替他改回去。
##   零值不印数字**一列不删、一个有效数字不丢** —— 丢的只有"0"这个噪声:
##   不治疗的龟治疗栏本来就该是空的, 不是"治疗了 0"。
##   真实对局里多数龟的 治疗/击杀 都是 0 ⇒ 落到每只 ~2 个数字, 正好是 Brawl Stars 那一档。
##
## ★ 抽成常量 + 纯函数【不是为了复用】, 是为了让门禁与屏幕读同一个答案
##   (memory [[fb-hand-rolled-copies-drift]]: 测试自己拼一份就是抄第二份)。
##   ⚠ 用「·」不用「-」: 数值列里的短横会被读成**负号**。
const SETTLE_ZERO_MARK := "·"


## 战报表一个数值格该印什么。0 ⇒ 占位符; 其余 ⇒ 数字本身。
func settle_cell_text(v: int) -> String:
	return SETTLE_ZERO_MARK if v == 0 else str(v)


## 一队一张战报表 —— 实现在 settle_screen.gd(结算屏的一部分)。这里留一个入口:
## 门禁(verify_hud_gamefeel ④)拿替身 battle 直接建一张来数表头与 MVP。
func _stats_column(header: String, units: Array, hc: Color) -> Control:
	return SettleScreenS.team_grid(battle, self, units, header, hc)


## 调试场底部常驻笔刷栏的高度(不含安全区)。左侧面板要据此给它让位, 两处共用这一个数。
const BRUSH_BAR_H := 94.0


func _build_edit_palette() -> void:
	var ids: Array = battle.STATS.keys()
	if not ids.is_empty() and not ids.has(battle._edit_pick_id):
		battle._edit_pick_id = str(ids[0])
	var panel = PanelContainer.new()
	panel.name = "DebugEditPalette"
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.08, 0.13, 0.94)
	sb.border_color = Color("#ffd93d")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 16; sb.content_margin_right = 16
	sb.content_margin_top = 14; sb.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", sb)
	## ★刘海/灵动岛避让(2026-10-05): 横屏 iPhone 左右各有 ~100 逻辑像素的不安全区, 原来写死 x=16 ⇒ 面板左边一截压在刘海那条里。
	##   桌面/没报安全区 ⇒ insets 全 0 ⇒ 与原来逐字相同。
	var _pin: Vector4 = SafeArea.insets(Vector2(battle.get_viewport().get_visible_rect().size))
	panel.position = Vector2(16.0 + _pin.x, 52.0 + _pin.y)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	battle._ui_layer.add_child(panel)
	battle._edit_palette = panel

	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	# 标题栏 + 折叠按钮(用户2026-07-24: 左边大面板要能关) —— 折叠时只留这一行, 释放整个左半场。
	var titlebar = HBoxContainer.new(); titlebar.add_theme_constant_override("separation", 8); vb.add_child(titlebar)
	var title = Label.new()
	title.text = "🛠 调试场"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color("#ffd93d"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titlebar.add_child(title)
	battle._edit_btn_collapse = battle._debug._edit_mk_btn("▼ 折叠", func(): battle._debug._edit_toggle_collapse(), 84)
	titlebar.add_child(battle._edit_btn_collapse)
	# 可折叠主体: 后续所有设置行都进 battle._edit_body(把 vb 重指向它)
	# 主体套 ScrollContainer: 内容多(尤其选中单位→Inspector追加行)时不撑出屏外够不到(治与"加装备够不到"同类·2026-07-27)
	var _body_sc = ScrollContainer.new()
	_body_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var _evp: Vector2 = Vector2(battle.get_viewport().get_visible_rect().size)
	var _em: Vector4 = SafeArea.margins(_evp, 18.0)
	## ★★2026-10-04 用户「调试场现在根本选不到装备」: 原来只减了标题/位置留白(130), 没减底部常驻笔刷栏(94+安全区) ⇒
	##   720 高时面板底边压进笔刷栏约 60px, 选中单位后「➕ 加装备」那一行正好被笔刷栏盖住、点不到(探针: 那一点命中的是 DebugBrushBar)。
	##   ⇒ 体高上限再扣掉笔刷栏高度 + 间隙, 面板底边永远停在笔刷栏上方; 内容多了就在面板里滚。
	_body_sc.custom_minimum_size = Vector2(0, clampf(_evp.y - _em.y - _em.w - 130.0 - BRUSH_BAR_H - 12.0, 160.0, 640.0))
	vb.add_child(_body_sc)
	battle._edit_body_sc = _body_sc
	battle._edit_body = VBoxContainer.new(); battle._edit_body.add_theme_constant_override("separation", 10); _body_sc.add_child(battle._edit_body)
	vb = battle._edit_body

	# 选龟/选边/小将 → 已移到底部常驻笔刷栏(_build_brush_bar·用户2026-07-24), 这里不再放。
	var row_min = HBoxContainer.new(); row_min.add_theme_constant_override("separation", 8); vb.add_child(row_min)
	battle._edit_btn_energy = battle._debug._edit_mk_btn("满龟能默认:关", func(): battle._debug._edit_toggle_full_energy(), 160)
	row_min.add_child(battle._edit_btn_energy)

	var row_hp = HBoxContainer.new(); row_hp.add_theme_constant_override("separation", 8); vb.add_child(row_hp)
	row_hp.add_child(battle._debug._edit_lbl("假人HP"))
	row_hp.add_child(battle._debug._edit_mk_btn("−", func(): battle._debug._edit_adjust_hp(-100.0), 48))
	battle._edit_lbl_hp = battle._debug._edit_val_lbl(96)
	row_hp.add_child(battle._edit_lbl_hp)
	row_hp.add_child(battle._debug._edit_mk_btn("+", func(): battle._debug._edit_adjust_hp(100.0), 48))
	row_hp.add_child(battle._debug._edit_mk_btn("掉血/不死", func(): battle._debug._edit_toggle_killable(), 130))

	var row_star = HBoxContainer.new(); row_star.add_theme_constant_override("separation", 8); vb.add_child(row_star)
	row_star.add_child(battle._debug._edit_lbl("装备星级"))
	battle._edit_star_btns = []
	for st in [1, 2, 3]:
		var stc: int = st
		var bs = battle._debug._edit_mk_btn("★%d" % stc, func(): battle._debug._edit_set_star(stc), 60)
		battle._edit_star_btns.append(bs)
		row_star.add_child(bs)

	var row_spd = HBoxContainer.new(); row_spd.add_theme_constant_override("separation", 8); vb.add_child(row_spd)
	row_spd.add_child(battle._debug._edit_lbl("倍速"))
	battle._edit_speed_btns = []
	for si in range(battle.EDIT_SPEEDS.size()):
		var sidx: int = si
		var bp = battle._debug._edit_mk_btn("%s×" % battle._fmt_num(float(battle.EDIT_SPEEDS[si])), func(): battle._debug._edit_set_speed(sidx), 60)   # %g Godot不支持→battle._fmt_num(2026-07-26修预存bug)
		battle._edit_speed_btns.append(bp)
		row_spd.add_child(bp)

	var row_ctl = HBoxContainer.new(); row_ctl.add_theme_constant_override("separation", 8); vb.add_child(row_ctl)
	battle._edit_btn_start = battle._debug._edit_mk_btn("▶ 开始", func(): battle._debug._edit_start_battle(), 100)
	row_ctl.add_child(battle._edit_btn_start)
	battle._edit_btn_edit = battle._debug._edit_mk_btn("⏸ 编辑", func(): battle._debug._edit_back_to_edit(), 100)
	battle._edit_btn_edit.disabled = true
	row_ctl.add_child(battle._edit_btn_edit)
	row_ctl.add_child(battle._debug._edit_mk_btn("再来一局", func(): battle._debug._edit_replay(), 130))

	var row_ctl2 = HBoxContainer.new(); row_ctl2.add_theme_constant_override("separation", 8); vb.add_child(row_ctl2)
	row_ctl2.add_child(battle._debug._edit_mk_btn("清空", func(): battle._debug._edit_clear(), 90))
	row_ctl2.add_child(battle._debug._edit_mk_btn("返回菜单", func(): battle._debug._edit_exit_to_menu(), 120))
	## 地图: 在正式对局那四张新图之间轮换(用户 11-15「这个旧的调试场怎么还用的是旧地图啊…请你把这个调试场优化一下」)
	row_ctl2.add_child(battle._debug._edit_mk_btn(battle._debug._edit_map_label(), func(): battle._debug._edit_cycle_map(), 150))

	battle._edit_lbl_status = Label.new()
	battle._edit_lbl_status.add_theme_font_size_override("font_size", 15)
	battle._edit_lbl_status.add_theme_color_override("font_color", Color("#ffe9a8"))
	vb.add_child(battle._edit_lbl_status)
	var help = Label.new()
	help.text = "点空地=摆(龟/小将) · 点单位=选中配装 · 拖拽=挪位 · 满龟能开→秒放技看效果"
	help.add_theme_font_size_override("font_size", 13)
	help.add_theme_color_override("font_color", Color("#7a8a96"))
	vb.add_child(help)

	battle._edit_equip_box = VBoxContainer.new()
	battle._edit_equip_box.add_theme_constant_override("separation", 6)
	vb.add_child(battle._edit_equip_box)

	battle._debug._edit_set_speed(battle._edit_speed_idx)
	battle._debug._edit_load_setup()
	battle._debug._edit_refresh_labels()
	battle._debug._edit_refresh_equip_panel()
	battle._debug._edit_apply_collapse()   # 恢复折叠态(跨编辑/开始/再来 重建持久·用户2026-07-24)

func _build_brush_bar() -> void:
	if battle._edit_brush_bar != null and is_instance_valid(battle._edit_brush_bar):
		battle._edit_brush_bar.queue_free()
	battle._edit_brush_cells = []
	var bar = PanelContainer.new()
	bar.name = "DebugBrushBar"
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.055, 0.09, 0.95)
	sb.border_color = Color("#ffd93d"); sb.border_width_top = 2
	sb.content_margin_left = 8; sb.content_margin_right = 8; sb.content_margin_top = 6; sb.content_margin_bottom = 6
	bar.add_theme_stylebox_override("panel", sb)
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	var _bsb: float = SafeArea.margins(Vector2(battle.get_viewport().get_visible_rect().size), 10.0).w   # 安全区下边距(手机 home 手势条区·用户2026-07-27:「底部怎么滑·横滑撞手势条」)
	bar.offset_bottom = -_bsb          # 整条抬到安全区内 → 横滑不再撞底部 home 手势条
	var _bin: Vector4 = SafeArea.insets(Vector2(battle.get_viewport().get_visible_rect().size))
	bar.offset_left = _bin.x           # 左右也让开刘海(桌面为 0)
	bar.offset_right = -_bin.z
	bar.offset_top = -BRUSH_BAR_H - _bsb      # 顶边随之上移
	battle._ui_layer.add_child(bar)
	battle._edit_brush_bar = bar
	var root = VBoxContainer.new(); root.add_theme_constant_override("separation", 3); bar.add_child(root)
	var line = HBoxContainer.new(); line.add_theme_constant_override("separation", 8); root.add_child(line)
	battle._edit_btn_side = battle._debug._edit_mk_btn("左队(友军)", func(): battle._debug._edit_toggle_side(), 116)
	line.add_child(battle._edit_btn_side)
	var sc = ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size = Vector2(0, 64)
	line.add_child(sc)
	var strip = HBoxContainer.new(); strip.add_theme_constant_override("separation", 5); sc.add_child(strip)
	for id in battle.STATS.keys():
		var iid = str(id)
		if iid == "__minion__" or iid == battle.TRAINER_ID: continue
		strip.add_child(battle._debug._edit_brush_cell(iid, battle.AVATAR_DIR + iid + ".png", str(battle._data_by_id.get(iid, {}).get("name", iid))))
	strip.add_child(battle._debug._edit_brush_cell("__minion__:front", "", "浪板"))
	strip.add_child(battle._debug._edit_brush_cell("__minion__:back", "", "火箭"))
	strip.add_child(battle._debug._edit_brush_cell("__minion__:elite", "", "精英"))
	strip.add_child(battle._debug._edit_brush_cell("__minion__:reserve", "", "援军"))   # 援军小将(2026-10-29): 正式对局只在终极战场出现(11-11 起双方始终各一只), 调试场直接摆
	strip.add_child(battle._debug._edit_brush_cell(battle.TRAINER_ID, "res://assets/sprites/trainer/trainer-villager.png", "大师"))
	strip.add_child(battle._debug._edit_brush_cell("__summon__", "", "召唤物"))   # 11-24: 任意召唤物(隐形携带者带一件召唤装备)   # #22: 旧潜水员图已删
	var hint = Label.new()
	hint.text = "← 手指横滑挑龟(共28只+小将+大师) →   点一格选笔刷 → 点战场连点连摆 · 点已摆的龟→出配置面板"
	hint.add_theme_font_size_override("font_size", UIPalette.F_SUB)
	hint.add_theme_color_override("font_color", Color("#ffe9a8"))
	root.add_child(hint)
	# ★栏高必须【跟着内容走】, 不能写死 94 (2026-08-03 门禁探针查出来的):
	#   内容(按钮行 64 + 提示行 + 上下 margin)最小高实测 97 > 94 —— PanelContainer 会守住自己的
	#   最小高、【向下】撑破底部锚点(实测栏底 1273 而不是 1270), 于是上面那句"抬进安全区"
	#   抬了个寂寞, 手机 home 手势条照样压着最后 3px。取 max 让底边严格落在安全区内。
	bar.offset_top = -maxf(94.0, bar.get_combined_minimum_size().y) - _bsb
	battle._debug._edit_refresh_brush_highlight()

## 战斗界面里一个单位的头像(左右队头像框 / 信息面板 / 顶栏三处共用)。
## ★2026-11-04 小将取它那一种的头像(头部特写, MinionCodex.avatar_path; 用户「头像不等于全身画啊」) ——
##   原来小将没有头像, 退回战场立绘首帧: 远程小将那帧 100×100 里人物只占 21%, 框里一小团暗红。
##   别的单位走原来的取图链(avatars/<id>.png → 战场立绘首帧)。
func unit_portrait(u: Dictionary) -> Texture2D:
	## 11-29 用户「他整个人不是被幻化成这个蛋糕礼盒吗？那他这个头像…和技能面板都应该是礼盒的」: 072 礼盒形态期间头像换成礼盒
	if bool(u.get("_cake_box", false)) and ResourceLoader.exists(SkillText.class_script("EqFoodBatch").BOX_FORM_TEX):
		return load(SkillText.class_script("EqFoodBatch").BOX_FORM_TEX) as Texture2D
	if u.has("minion_role") and not u.get("is_summon", false):
		var mp: String = MinionCodex.avatar_path(MinionCodex.kind_of(u))
		if mp != "":
			return load(mp) as Texture2D
	return battle._unit_portrait_texture(u)

# ----------------------------------------------------------------------------
#  1) 左右队头像框栏
# ----------------------------------------------------------------------------
func _build_team_panels() -> void:
	if battle._ui_layer == null:
		return
	## 开局记一笔大轮等级(结算时比它高 ⇒ 播升级音, 见 settle_screen._pop_coin_chip)。只记第一次(头像栏换路 / 归顺时会重建)。
	if not battle.has_meta("_season_lv0"):
		battle.set_meta("_season_lv0", int(GameState.season_level))
	# 旧栏清掉 (重生/重开安全)
	# ★必须 remove_child 之后再 queue_free —— queue_free 是【延迟到帧末】的:
	#   光 queue_free 的话, 旧栏这一帧还挂在树上, 于是
	#   ① 名字 "TeamPanel_left" 还被占着 → 新栏被 Godot 自动改名(实测变成 @VBoxContainer@566),
	#      任何按名字找它的地方都失效;
	#   ② 旧栏那一帧照样渲染 → 画面上会闪一下【两栏重叠】。
	#   (2026-07-31 加驯服归顺时重建头像栏才暴露出来 —— 以前只在换路时调, 一帧的重影看不见。)
	for _old in [battle._team_panel_left, battle._team_panel_right]:
		if _old != null and is_instance_valid(_old):
			if _old.get_parent() != null:
				_old.get_parent().remove_child(_old)
			_old.queue_free()
	battle._team_panel_left = battle._info_sys._make_team_column("left")
	battle._team_panel_right = battle._info_sys._make_team_column("right")
	battle._team_panel_left.z_index = HUD_Z
	battle._team_panel_right.z_index = HUD_Z
	battle._ui_layer.add_child(battle._team_panel_left)
	battle._ui_layer.add_child(battle._team_panel_right)
	## ★2026-11-16 画幅取景: 两栏建好后按真实画幅 + 栏内沿 + 蛋的位置算镜头退多远(16:9 / iPad 蛋别钻到栏底下, 手机不变), 见 cam_fit.gd
	CamFit.apply_now_and_next_frame(battle)

func _make_team_frame(u: Dictionary) -> Control:
	var side = battle._eff_side(u)   # ★有效阵营(驯服归顺的龟按新阵营配色), 不是原 side
	## 我方那一栏蓝框、对方红框(看的人是 B ⇒ 右栏是我方; 其余与改之前相同)
	var accent = Color("#3fa9ff") if side == ReplayRecorder.my_side(battle) else Color("#ff5a5a")
	var frame = PanelContainer.new()
	frame.name = "Frame_" + str(u.get("id", ""))
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color("#12161f")
	sb.set_border_width_all(2)
	sb.border_color = accent
	## ★★2026-09-28 直角 + 九宫格槽框。
	##   这一栏是**全程挂在屏幕两侧**的东西(左右队各 3 张), 改前每张都是
	##   `圆角 6 + 2px 阵营色描边` = CSS 卡片, 一屏 6 张一起喊"网页"。
	##   ★用槽框(`slot-frame.png`)而不是面板框: 这一格就是"一个单位的位子",
	##     与信息面板的技能/装备槽同类(那里 2026-08-17 定过这条语义 ——
	##     条框中间那道凹槽的含义是"这里要填一个量", 套在"一个位子"上是错配)。
	##   ★阵营色不丢: 走 `modulate_color`(UISkin 铁律②——一张中性贴图 modulate 出所有状态,
	##     各做一张图会把"按状态配色"这层信息吃掉)。`tint_of` 把饱和的蓝/红往白里提一档,
	##     否则直接 modulate 会把框自己的明暗关系压没。
	sb.set_corner_radius_all(0)
	sb.content_margin_left = 6; sb.content_margin_right = 6
	sb.content_margin_top = 5; sb.content_margin_bottom = 5
	var fsb := UISkin.nine("slot-frame.png", 12, sb)
	if fsb is StyleBoxTexture:
		var fst := fsb as StyleBoxTexture
		fst.modulate_color = UISkin.tint_of(accent)
		## ★内边距要大于框自己的厚度, 否则青内沿会压在头像上(信息面板入口条那次的教训:
		##   槽框比原来厚, 10 就让内沿压住了字, 量出来要 16)。这里横向宽松、纵向抠着给。
		fst.content_margin_left = 10; fst.content_margin_right = 10
		fst.content_margin_top = 8; fst.content_margin_bottom = 8
	frame.add_theme_stylebox_override("panel", fsb)
	frame.custom_minimum_size = Vector2(124, 0)
	frame.mouse_filter = Control.MOUSE_FILTER_STOP   # 吃掉点击 (别穿到战场)
	## ★2026-09-28「点击看详情」→「点开细看」: "点击…" 是网页的 call-to-action 句式
	##   (Click for details 的直译), 而且"详情"和面板里的"详细"是两个词指一件事。
	frame.tooltip_text = Lang.t("%s\n点击查看详情") % str(u.get("name", u.get("id", "")))

	var main_col = VBoxContainer.new()   # 头像行 + 装备格行
	main_col.add_theme_constant_override("separation", 5)
	main_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(main_col)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_col.add_child(row)

	# 头像 (44x44)
	var portrait = TextureRect.new()
	portrait.texture = unit_portrait(u)
	u["panel_portrait"] = portrait   # 072 礼盒形态进出时由 _update_team_panels 换图
	u["_panel_portrait_box"] = bool(u.get("_cake_box", false))
	portrait.custom_minimum_size = Vector2(44, 44)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(portrait)

	# 右侧: 名 + 等级牌 (一行) + 迷你血条
	var info = VBoxContainer.new()
	info.add_theme_constant_override("separation", 2)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info)

	var top = HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(top)
	## 援军小将不按等级成长(按本周场数, ReserveConsts)⇒ 不挂等级牌(挂了就是一个对属性毫无影响的数)。
	var lv_badge = battle._make_mini_lv_badge(0 if MinionCodex.is_reserve(u) else int(u.get("level", 1)))
	if lv_badge != null:
		top.add_child(lv_badge)
	u["panel_lv_badge"] = lv_badge
	var nm = Label.new()
	nm.text = str(u.get("name", u.get("id", "")))
	nm.add_theme_font_size_override("font_size", UIPalette.F_SUB)
	nm.add_theme_color_override("font_color", Color("#e8f2ff"))
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(nm)

	# 迷你血条 (ColorRect bg + fill)
	var hp_bg = ColorRect.new()
	hp_bg.color = Color(0, 0, 0, 0.55)
	hp_bg.custom_minimum_size = Vector2(battle._PANEL_HP_W, 5)
	hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(hp_bg)
	var hp_fill = ColorRect.new()
	hp_fill.color = Color("#4ade80")
	hp_fill.position = Vector2(0, 0)
	## ★这是【建框那一帧的占位宽】—— 槽还没排版, 只知道最小宽 80。真实宽度(实测 90)
	##   由 info_panel._update_team_panels 每帧按槽的 size.x 重算, 见那边的注释。
	##   ★别在这里"顺手改成 90": 框宽随装备格数变(3 格 152 / 4 格 200), 写死哪个都是错的。
	hp_fill.size = Vector2(battle._PANEL_HP_W, 5)
	hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_bg.add_child(hp_fill)
	## ★11-05 改成锚点: 左锚 0、右锚 = 血量比例(info_panel 每帧写 anchor_right), 上下贴满槽。
	##   原来每帧按「槽当前宽」算像素宽 —— 同一帧里装备格从 3 格变 4 格、框变宽(槽 90 → 138)时, 这一帧的血条
	##   按旧宽算, 只画到 90/138 = 65%(直播 Issue #7: 播放端装备字段晚到一步就撞上)。锚点由排版自己跟着槽宽走。
	hp_fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_fill.offset_left = 0.0; hp_fill.offset_top = 0.0; hp_fill.offset_right = 0.0; hp_fill.offset_bottom = 0.0
	# 头像下方: 至多4个装备格 (图标 + 充能类装备的充能进度条). 常建空行+存引用 → 招财进宝运行时抽装备可刷新(battle._refresh_panel_equips)
	var eq_row = HBoxContainer.new()
	eq_row.add_theme_constant_override("separation", 4)
	eq_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	eq_row.alignment = BoxContainer.ALIGNMENT_CENTER
	main_col.add_child(eq_row)
	u["panel_eq_row"] = eq_row
	battle._refresh_panel_equips(u)

	# 整框点击 → 详情面板
	frame.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_show_unit_info_panel(u))

	# 引用挂在单位字典上, 供 battle._info_sys._update_team_panels 每帧刷
	u["panel_frame"] = frame
	u["panel_hp_fill"] = hp_fill
	u["panel_stylebox"] = sb
	return frame

# 重建头像下装备格 (从 u["equips"] 取, 至多4格). spawn时建 + 招财进宝运行时抽/升装备后调 → 图标即时显进左右信息框(用户2026-07-12).
## 面板高度 = 内容高(照云顶检视面板: 框只包住内容)。等一帧让 RichTextLabel/HFlow 排完版再量。
## ★超出视口时封顶到「顶 46 · 底 8」那个老范围, 内容靠 ScrollContainer 拖(小屏/宝箱龟)。
func _fit_panel_height(panel: PanelContainer, vb: Control) -> void:
	await battle.get_tree().process_frame
	if not is_instance_valid(battle):
		return
	if not is_instance_valid(panel) or not is_instance_valid(vb):
		return
	var sb := panel.get_theme_stylebox("panel")
	var pad: float = (sb.get_margin(SIDE_TOP) + sb.get_margin(SIDE_BOTTOM)) if sb != null else 28.0
	var vp_h: float = float(battle.get_viewport().get_visible_rect().size.y)
	var want: float = vb.get_combined_minimum_size().y + pad
	var cap: float = vp_h - 46.0 - 8.0
	panel.anchor_bottom = 0.0
	panel.offset_bottom = panel.offset_top + minf(want, cap)


func _close_info_panel() -> void:
	if battle._info_sys != null and battle._info_sys._card != null:
		battle._info_sys._card.close()
	if battle._info_panel != null and is_instance_valid(battle._info_panel):
		var _bg = battle._info_panel.get_parent()   # 老版本有全屏灰底backdrop→连父free; 新侧边版面板直接挂_ui_layer(无backdrop)→只free面板
		(_bg if _bg != null and _bg is ColorRect else battle._info_panel).queue_free()
	battle._info_panel = null
	battle._selected_unit = null

## 头像 + 头像框(2026-08-17)。从 `_show_unit_info_panel` 抽出来 ——
## 加完框那个函数 270 行 > arch_budget 的 250 上限。
## **抽函数而不是抬阈值**: CLAUDE.md「不在 _sim_step 调用链上的不进主文件」的同一条精神,
## 这段是纯建树、零每帧耦合, 本来就该独立。
##
## ★由来: 面板里的槽/条/签全换成金属框之后, **只剩这张头像还光着** ——
##   立绘边缘硬裁在底色上, 是整幅里唯一"没被框起来"的元素。
## ★框是新生成的素材, 不是拿槽框顶替: 头像 56px、槽 88px, 同一张九宫格拉到两个尺寸
##   铆钉大小会不一样, 反而更不成体系。
func _framed_portrait(u: Dictionary) -> Control:
	var big := TextureRect.new()
	big.texture = unit_portrait(u)
	## ★头像 56 不是 64(2026-08-16): 它只是"这是谁"的标识, 旁边就写着名字;
	##   而面板最缺的是高度。头像不是可点元素, 不受触控尺寸约束 ——
	##   ⚠ 槽位就受: 88px = 47.7pt, 触控最小 44pt = 81px, 所以【槽一格都不能缩】。
	big.custom_minimum_size = Vector2(56, 56)
	big.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	big.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	big.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var tex := "res://assets/sprites/battlehud/insp-slot.png"   # ★2026-10-06 换新槽框(旧的蓝铆钉框随整套换掉)
	if not ResourceLoader.exists(tex):
		return big
	## ⚠ 生成出来的框【中心是实心的】(no_background 只去外部背景) ⇒ 会把立绘整个盖住。
	##   从中心 flood fill 抠空 + 清孤立像素才可用。框厚实测 左7 右7 上7 下6 ⇒ margin 11。
	var hold := Control.new()
	hold.custom_minimum_size = Vector2(56, 56)
	hold.mouse_filter = Control.MOUSE_FILTER_IGNORE
	## ⚠★必须先把最小尺寸清零, 否则【最小尺寸胜过 offset】: big 仍写着 56x56,
	##   给的 ±4 偏移想把它收进 48, 结果它从左边 +4 起照样画 56 宽 = 60 > 56,
	##   实拍立绘正好从右边溢出框外 4px。(容器/锚点的坑今晚第三次: 尺寸约束优先级要记牢。)
	big.custom_minimum_size = Vector2(0, 0)
	big.set_anchors_preset(Control.PRESET_FULL_RECT)
	big.offset_left = 4.0; big.offset_top = 4.0
	big.offset_right = -4.0; big.offset_bottom = -4.0
	hold.add_child(big)
	var fr := NinePatchRect.new()
	fr.texture = load(tex)
	fr.set_anchors_preset(Control.PRESET_FULL_RECT)
	fr.patch_margin_left = 6; fr.patch_margin_right = 6
	fr.patch_margin_top = 6; fr.patch_margin_bottom = 6
	## ⚠★中段要【平铺】不是拉伸: 源图 64px、目标 56px ⇒ 中段是被**压缩**的,
	##   而上下沿有等距小铆钉花纹 —— 压缩会把像素丢掉, 实拍就是一条断续的点线。
	fr.axis_stretch_horizontal = NinePatchRect.AXIS_STRETCH_MODE_TILE_FIT
	fr.axis_stretch_vertical = NinePatchRect.AXIS_STRETCH_MODE_TILE_FIT
	fr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	fr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fr.draw_center = false   # 新槽框中心是实心暗底, 不关会把立绘盖住
	hold.add_child(fr)
	return hold


## 面板区块之间的分隔线 —— **凹刻双色线**(2026-08-17)。
##
## ★由来: 面板里的框/槽/签全换成像素金属之后, 只剩这几道分隔线还是
##   `ColorRect` 一条 1px 白 8% —— 也就是 `<hr>` 的长相, 面板上最后一处网页味。
##
## ★为什么**不用**生成的素材(试过, 否掉了, 原因记在这免得下次再试):
##   生成的 64×16 分隔条 ①中段有**等距白铆钉** ⇒ 九宫格中段一拉就拖成条纹
##   (和签牌第一版斜向高光同一个毛病: 九宫格中段必须是均匀的)
##   ②暖灰紫(实测饱和度 0.174)跟面板的蓝不搭 ③本体 5px 厚, 三道分隔线要给面板加 15px 高,
##   而面板高度是**焊着门禁的**(verify_info_panel_fits: 内容必须塞进视口, 不许上下滑)。
##   ⇒ 这个尺度上素材帮不上忙。金属界面里"分隔"的正解本来就是【凹刻】: 一条暗的刻痕 +
##     紧挨着一条亮的高光, 光从上打下来的样子。2px 总高, 比原来只多 1px。
##
## ⚠★这里有一条【我自己制造又自己推翻】的记录, 留着比删了有用:
##   第一版用 `Panel` + `StyleBoxFlat(bg=亮, border_width_top=1, border=暗)`。
##   我量了一列纵向亮度剖面, 只看到 1 行变化, 就断定"2px 高的盒子里上边框没画出来",
##   于是改成了下面这个两 ColorRect 的写法。
##   **后来把三个版本对同一条线复量才发现: Panel 版本来就是对的**(y=178 暗 23.6 / y=179 亮 64.3)——
##   我第一次采样的 y 区间里**根本没有分隔线**, 拿别的东西的一行当成了它。
##   ⇒ 教训不是"StyleBoxFlat 不能用", 是**采样区必须先确认被测对象在里面**
##     (今晚第四次栽在"判据没错、被测对象不在场"上)。
##   两种写法实测等价, 保留 ColorRect 版只因为读的人一眼看得懂它画了哪两行。
##
## 用一个 `separation = 0` 的内层 VBox 装这两条: 外层容器的 separation(4px) 影响不到它,
## 两行必然紧挨着 —— 直接塞进外层就成了两条相隔 4px 的独立线, 不是一道刻痕。
##
## `strength` 是**同一道刻痕的深浅**, 不是另一种线: 技能三槽与装备三槽之间那条
## 按设计要比区块分隔线淡(它分的是"同一区里的两排", 不是两个区)。
## 给参数而不是各写一份 —— 各写一份就是"手抄的副本必然落后"。
func _panel_sep(parent: VBoxContainer, strength: float = 1.0) -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dark := ColorRect.new()          # 上面这条是刻痕
	dark.color = Color(0, 0, 0, 0.45 * strength)
	dark.custom_minimum_size = Vector2(0, 1)
	dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(dark)
	var lite := ColorRect.new()          # 紧挨着的这条是高光, 合起来 = 光从上打下来的刻痕
	lite.color = Color(1, 1, 1, 0.13 * strength)
	lite.custom_minimum_size = Vector2(0, 1)
	lite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(lite)
	parent.add_child(box)


## 递归数一个容器里有几个真 chip(Label)。用来判断状态区是不是空的。
##
## ★为什么不用 get_child_count()/get_combined_minimum_size(): 见 _show_unit_info_panel 里的注释,
##   两个都试过、两个都判错(一个恒非空, 一个恒为空)。数 Label 是唯一和"看得见几个状态"对得上的尺子。
func _count_chips(n: Node) -> int:
	if n == null or not is_instance_valid(n):
		return 0
	var c := 0
	for ch in n.get_children():
		if ch is Label:
			c += 1
		c += _count_chips(ch)
	return c


func _show_unit_info_panel(u: Dictionary) -> void:
	_close_info_panel()
	battle._selected_unit = u
	if battle._ui_layer == null:
		return
	var id = str(u.get("id", ""))
	var pet: Dictionary = DataRegistry.pet_by_id.get(id, {})
	## 副标题 / 生命条的队色: 我方绿、对方红(看的人是 B ⇒ 右队是我方; 其余与改之前相同)
	var side_col = Color("#4ade80") if str(u.get("side", "")) == ReplayRecorder.my_side(battle) else Color("#ff6b6b")

	# ── 侧边面板(右锚·不遮全场·无backdrop·用户2026-07-18「侧边不遮战场」) ──
	## ★面板宽度【由槽反推】(用户 2026-08-16:「是整个大框变窄啊，图标肯定是正方的啊」):
	##   3 个正方槽 88 + 2 个间距 8 = 280, 加左右内边距各 16 ⇒ 312。
	##   原来 400 是拍的, 于是三个 72 的槽右边白空 136px —— 我一开始想把槽拉宽去填面板,
	##   那是本末倒置: 图标本来就是方的, 该让面板跟着槽走。窄下来战场也多露一条。
	## ★2026-10-06 用户「拉宽点啊，一排显示7个属性不行吗」⇒ 400: 属性一排 7 格(19 项 = 7/7/5 三行)。
	var PW = 332.0   # 内容 300 = 3 槽×88 + 2×18 = 6 格属性×50(用户 10-06「面板可以瘦10%」368→332)
	var panel = PanelContainer.new()
	panel.name = "InfoPanel"
	var psb = StyleBoxFlat.new()
	## ★不透明(1.0)。原来 0.96 ⇒ 右侧队伍头像栏正好压在面板底下, 4% 的敌方框与装备图标
	##   透上来, 读起来像重影(实拍确认)。侧边面板本来就"不遮全场", 这 4% 换不到任何好处。
	psb.bg_color = Color(0.055, 0.086, 0.13, 1.0)
	psb.set_border_width_all(2); psb.border_color = Color("#ffd93d")   # 金框(与主菜单一致)
	psb.set_corner_radius_all(14)
	psb.content_margin_left = 16; psb.content_margin_right = 16
	psb.content_margin_top = 14; psb.content_margin_bottom = 14
	## ★★有九宫格像素框就用它, 没有才退回 StyleBoxFlat(2026-08-16)。
	##   用户逐条说过:「很 ai 味和网页味」「不要复用」「不需要海底」「还是用网页框吗」
	##   「没任何游戏味道」。之前一直是 StyleBoxFlat + 1px 线 —— 那就是个 CSS 方块。
	##   ★这张是【新生成的】(PixelLab), 不是复用商店那张: 深蓝金属 + 青色内沿 + 四角铜铆钉,
	##     没有海草贝壳。铆钉是这套 UI 的签名细节(菜单木牌上就有)。
	##   ★用 StyleBoxTexture 九宫格而不是贴死图 —— 面板高度随视口变。
	## ★2026-10-06 整框换掉(用户「整个框框也给我换掉行吗，这个框，里面每个框都丑死了」):
	##   insp-panel.png 新画 —— 深暖黑半透明 + 一道细黄铜边(与主菜单黄铜同一组色), 不再有铆钉与青内沿。
	var _ptex := "res://assets/sprites/battlehud/insp-panel.png"
	if ResourceLoader.exists(_ptex):
		var pst := StyleBoxTexture.new()
		pst.texture = load(_ptex)
		pst.set_texture_margin_all(12)
		pst.content_margin_left = 16; pst.content_margin_right = 16
		pst.content_margin_top = 14; pst.content_margin_bottom = 12
		panel.add_theme_stylebox_override("panel", pst)
	else:
		panel.add_theme_stylebox_override("panel", psb)
	panel.anchor_left = 1.0; panel.anchor_right = 1.0; panel.anchor_top = 0.0; panel.anchor_bottom = 1.0
	## ★★右边距吃安全区(2026-08-17)。原来写死 -16, 而这块面板是**贴右边缘**的 ——
	##   iPhone 横屏时刘海/圆角那一侧的 inset 可达 44pt(≈81 逻辑像素), 16px 只有 8.7pt
	##   ⇒ 面板会有一条压在刘海底下。同一个文件里训龟大师摇杆、法术圆盘、调试笔刷条
	##   **都已经走 `SafeArea.margins`**, 只有这块面板没跟上(它是后加的)。
	##   ⚠ `SafeArea.insets` 在桌面恒返回 0 ⇒ 桌面上 margins(vp,16).z 就是 16, **行为一字不变**;
	##     只有真机才会多缩。宽度仍是 PW(左右一起挪), 不会把面板挤窄。
	var _sm: float = SafeArea.margins(Vector2(battle.get_viewport().get_visible_rect().size), 16.0).z
	panel.offset_left = -(PW + _sm); panel.offset_right = -_sm
	## ★上下各再要一点空间(2026-08-16): 56/-16 是拍的, 顶部 HUD 那排按钮到 y≈46 就结束了,
	##   底下也没有任何东西。宝箱龟正好差 28px 才装得下, 这里白让出来的 18px 是最便宜的一笔。
	panel.offset_top = 46.0; panel.offset_bottom = -8.0
	panel.mouse_filter = Control.MOUSE_FILTER_STOP   # 吃掉面板内点击(不穿到战场·点空白才关)
	## ★2026-11-04 画在战斗飘字上面(用户截图: 绿色治疗飘字「+4」压在技能小卡的「22% 生命偷取」上)。
	##   飘字与面板同在 _ui_layer、后加的画在上面 ⇒ 开着面板时新冒的飘字会盖住它。
	##   层级: 飘字 0 < 装备闪屏 3 < 信息面板 15 < 技能小卡 16(inspect_card.CARD_Z) < 顶栏弹层 19~20 < 结算 / 换路幕布 50。
	panel.z_index = 15
	battle._ui_layer.add_child(panel)
	battle._info_panel = panel

	var scroll = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER   # 小屏仍可拖, 但不画那根网页滚动条
	panel.add_child(scroll)
	var vb = VBoxContainer.new()
	## ★行距 6 不是 8 —— 这个面板有 14 个区段, 每格省 2px 就是 28px。
	##   "不许上下滑动"是硬要求(用户 2026-08-16:「不要向下撑开，不希望有要上下滑动的」)。
	vb.add_theme_constant_override("separation", 4)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(vb)

	# 头部: 头像 + 名 + 阵营/稀有度/Lv + ✖
	var head = HBoxContainer.new(); head.add_theme_constant_override("separation", 10); vb.add_child(head)
	head.add_child(_framed_portrait(u))
	var hi = VBoxContainer.new(); hi.add_theme_constant_override("separation", 2)
	hi.size_flags_horizontal = Control.SIZE_EXPAND_FILL; head.add_child(hi)
	var nm = Label.new(); nm.text = str(u.get("name", id)); nm.add_theme_font_size_override("font_size", UIPalette.F_TITLE)
	## ★2026-11-04 小将按种类叫全名(近战小将 / 远程小将 / 精英小将 / 援军小将), 与图鉴同一张表(MinionCodex)。
	##   单位字典里的 name 仍是「小将」(统计面板等别处在读, 不动), 只改这块标题。
	if u.has("minion_role") and not u.get("is_summon", false):
		nm.text = str(MinionCodex.info(MinionCodex.kind_of(u)).get("name", nm.text))
	var rar = str(pet.get("rarity", u.get("rarity", "C")))
	nm.add_theme_color_override("font_color", battle._pet_rarity_color(rar)); hi.add_child(nm)
	var sub = Label.new()
	## 「友军」= 看的人那一侧(周六配对局我是 B ⇒ 右队; 其余左队, 与改之前相同)。颜色仍按场上左右(与血条一致)。
	var is_mine: bool = str(u.get("side", "")) == ReplayRecorder.my_side(battle)
	var camp: String = "友军" if is_mine else "敌方"
	## 等级取「显示等级」(与头顶等级牌同一个函数: 基础等级 + 温泉蛋临时孵化等级)。
	sub.text = "%s · %s · Lv %d" % [camp, rar, battle._effective_level(u)]
	## ★召唤物没有稀有度也没有等级(2026-10-22): 原来斧头显示「友军 · C · Lv 1」, 两项都是兜底值。
	if u.get("is_summon", false):
		sub.text = camp
	elif u.has("minion_role"):
		## ★2026-11-04 小将没有稀有度 —— 原来那个「C」是兜底值(图鉴小将页也不挂稀有度)。这一格改写站位(前排 / 后排):
		##   原来能力排里单独一格「站位」, 现在能力排按龟的规矩只放 被动 | 攻击 | 技能(用户「能力排被动，攻击，技能呢」)。
		##   援军小将(minion_role = reserve)是远程 ⇒ 后排; 精英是 front + elite ⇒ 前排。援军不按等级成长(按本周场数) ⇒ 不写等级。
		var mpos: String = "前排" if str(u.get("minion_role", "front")) == "front" and not MinionCodex.is_reserve(u) else "后排"
		sub.text = ("%s · %s" % [camp, mpos]) if MinionCodex.is_reserve(u) else ("%s · %s · Lv %d" % [camp, mpos, battle._effective_level(u)])
	## ★副标题 12(与资源名/状态签/「装备：」同属"次要信息"这一档) —— 面板字号收成
	##   21 标题 / 14 正文 / 12 次要 / 11 说明 / 10 角标 五档, 一档只表示一种角色。
	sub.add_theme_font_size_override("font_size", UIPalette.F_SUB); sub.add_theme_color_override("font_color", side_col); hi.add_child(sub)
	# ★不再放 ✖ 按钮(用户 2026-07-21:「点空白处就直接退出信息面板, 不要那个×」)。
	#   关闭走两条: ①点面板外空白(_unhandled_input) ②ESC。面板本身 MOUSE_FILTER_STOP,
	#   所以点在面板【内】不会误关。

	# HP 条(阵营色)
	## ★「生命」不是「HP」(2026-08-17): 实测全游戏只有面板这两处写 HP,
	##   别处一律「生命 / 最大生命值」。一个界面里同一件事两种叫法, 是最省事也最没必要的不一致。
	var _hpref: Array = battle._info_sys._info_bar(vb, float(u.get("hp", 0.0)), float(u.get("maxHp", 1.0)), side_col, Lang.t("生命  %d / %d") % [int(u.get("hp", 0)), int(u.get("maxHp", 0))])
	battle._info_hp_bar = _hpref[0]; battle._info_hp_lbl = _hpref[1]
	## ── 第二行【资源区】(2026-08-16 用户「龟能条放血条下面啊」)──────────────
	##   龟能恒在第一条; 专属资源(怒气/星能/储能/泡泡/财宝)有才出现, 每条都带分母。
	##   ★分母是这次补的: 原来金币/财宝/储能只印当前值, "财宝 470" 玩家不知道 470 算多还是少。
	##   ★资源与状态【分家】: 它们原来混在同一排状态 chip 里和"眩晕/灼烧"平级排, 是两回事。
	_info_res_rows.clear()
	for _r in battle._info_sys._resource_bars(u):
		_info_res_rows.append(battle._info_sys._info_resource_row(vb, _r))
	## ★2026-10-06: 条与状态签之间不再隔一条线(状态签紧跟在条下面, 省一道线 + 两份间距)。

	# 当前状态 chips
	## ★「当前状态」这个金色段标题删了 —— 其余三个(技能/装备/详细属性)早就删了,
	##   它是最后一个 `h3`。状态本来就带图标, 一排图标就说明了这是状态区, 不需要标题再说一遍。
	##   (用户 2026-08-16 指出"很网页味", 段标题+正文+分隔线正是 HTML 的结构。)
	# ★状态 chips 也要实时(用户「面板里所有的数值需要实时变化」) —— 护盾/灼烧/眩晕
	#   在战斗中变得最频繁, 原来却是开面板那一刻建一次就再也不动。
	#   chips 【条目数会变】(状态来了又走), 只能整块重建, 所以单独存容器 + 节流重建。
	battle._info_status_box = VBoxContainer.new()
	battle._info_status_box.add_theme_constant_override("separation", 4)
	vb.add_child(battle._info_status_box)


	battle._info_sys._info_status_chips(battle._info_status_box, u)
	battle._info_status_sig = battle._status_signature(u)
	## ★没有任何状态时, 上面那条分隔线要【撤掉】—— 否则两条发丝线贴在一起中间夹一个
	##   0 高的空容器, 白吃 9px。实测宝箱龟面板 736px 塞进 610px 的视口, 每一格都要抠。
	##   (Godot 的 VBox 会跳过不可见子节点, 但两条 sep 本身还是两个可见子节点。)
	##   ⚠ 判据踩过两次:
	##     ① get_child_count()==0 —— 状态区里【永远有一个 HFlowContainer】, 只是它空着 ⇒ 恒不成立。
	##     ② get_combined_minimum_size().y<=0 —— HFlowContainer 的最小高要【知道自己多宽】才算得出,
	##        建完那一帧还没排版, 它对【有状态的情况也返回 0】⇒ 把真实的状态区一起删了。
	##        (门禁 verify_info_panel_live 当场红:「状态带剩余秒数」找不到文本 —— 因为整块没了。)
	##   ⇒ 问的应该是"里面到底有没有东西", 那就【递归数一数】, 不要问排版。
	if _count_chips(battle._info_status_box) == 0:
		battle._info_status_box.queue_free()
		var _prev := vb.get_child(vb.get_child_count() - 2)
		if _prev is ColorRect:
			_prev.queue_free()

	# 宝箱龟专属: 财宝值进度 + 已开出的战利品(用户2026-07-19"信息面板得显示当前累计的财宝值/当前抽取的装备和图标/专属装备的描述")
	if battle._is_chest_turtle(u):
		## ★这里【不加分隔线】—— 战利品是一排固定高度的图标格(2026-10-22 起, 原来是 26px 的入口条), 前后已经各有一条线,
		##   三条发丝线夹两个小块看着是"过度分栏", 而不是分组。省下 7px。
		battle._info_sys._info_chest_section(vb, u)

	## ── 第四行【技能栏】(2026-08-16)─────────────────────────────────────
	##   被动 / 普攻 / 携带的那一个主动技, 一行一条: [图标][技能名][龟能消耗]。
	##   点整行 → 在下面撑开【有边框的描述框】, 一次只开一个, 内联不弹层。
	##   ★行上没有充能条、没有"就绪"标记(用户:「不需要什么就绪，进度条」)——
	##     龟能进度在第二行的资源条上已经有了, 再放一遍是同一个数说两遍。
	##   ★旧版是「金色段标题 + 简明/详细开关 + 整段正文」, 那是网页的 h3+p 结构,
	##     也正是用户说的"网页味"的来源之一。
	_panel_sep(vb)
	## ★两级切换按钮不在这里 —— 它搬进了【展开后的描述框】(用户 2026-08-16:
	##   「点击图片出现面板后可以有按钮切换」)。悬在面板顶上那个全局开关删了:
	##   140 条技能/被动里只有 28 条真有第二级, 对其余 112 条点它毫无反应。
	battle._info_sys._info_ability_row(vb, u)

	## ── 第五行【装备三槽】(2026-08-16)─────────────────────────────────────
	##   72×72 图标横排, 星级角标压右上, 局内读数压图标下沿(走 EquipReadouts 那两张表,
	##   与装备图标框同源 —— 不自造条、不放头顶, 守 2026-08-08 的铁律)。
	##   点整槽 → 撑开有边框的描述框, 与技能栏同一套手风琴。空槽画灰框。
	## ★战斗中装备会变(财神招财临时升星、宝箱龟开出新装备) ⇒ 条目数/星级都会变,
	##   所以整块重建 + 签名节流, 容器单独存。
	## ★这里【不再 _panel_sep】—— 下面 hair2 就是这条线。实拍量到两条发丝线相隔 7px,
	##   等于同一条分隔画了两遍(而且两条紧挨着看起来像描边, 不像分隔)。
	## ★技能三槽与装备三槽之间一条发丝线 —— 两排槽长得一模一样, 不隔开扫一眼分不出
	##   哪三个是技能哪三个是装备。用发丝线不用段标题(段标题就是被删掉的那个网页式 h3)。
	## ⚠ 必须加在【容器 add_child 之前】: VBox 的顺序由入树先后决定, 不是由"谁先被填充"决定。
	##   我第一版加在填充调用那一行, 结果线跑到属性区后面去了。
	## ★2026-08-17: 这条以前是内联的一条 1px 白 7% —— 和区块分隔线一样是 <hr> 的长相,
	##   而我上一轮只换了区块分隔线, **把它漏了**(门禁「1px 线必须成对」当场把它揪出来:
	##   28 只龟每只一条落单)。现在走同一个 _panel_sep, 强度 0.7 保住"它该更淡"这个设计。
	_panel_sep(vb, 0.7)
	battle._info_equip_box = VBoxContainer.new()
	battle._info_equip_box.add_theme_constant_override("separation", 4)
	vb.add_child(battle._info_equip_box)

	## ★底部那段【被动 · XXX + 整段正文】删掉了(2026-08-16):
	##   被动现在是技能栏的第一行(被动/普攻/主动 三行一起), 点开才展开描述。
	##   留在这里就是同一个被动在同一屏出现两次 —— 而且下面那份是网页式的"标题+段落"。
	## ── 第六行【属性: 主要 4 行大字 + 次要小字】(2026-08-16)──────────────
	## ★用户 2026-07-21 定过「属性全都要显示啊」—— 一项都不删、不折叠。
	##   变的只是【字号与分组】: 主要 8 项(攻击/攻速 · 暴击/暴伤 · 护甲/魔抗 · 移速/射程)
	##   带图标大字, 每行一对同族; 次要 11 项小字两列。高度 290 → 约 220。
	## ★主要那 8 项正好有 8 张现成图标(atk/aspd/crit/crit-dmg/def/mr/move/range),
	##   其中 crit-dmg 一直躺着没接线 —— 美术当初配的就是这一套核心属性。
	## ★两个 grid 的 Label 【按主→次的顺序】统一存进 _info_stat_labels,
	##   因为每帧刷新是按下标一一对位改文字的, 顺序错位会张冠李戴。
	_panel_sep(vb)
	## ★2026-10-06 属性重做(用户「我们全部要放上去啊」「不要再弄更多属性这样了」):
	##   19 项全铺成 4×5, 每格图标在上、数字在下, 不写文字标签(照云顶检视面板);
	##   点一格 → 面板左侧小卡写名字和一句解释。「更多属性」入口删掉。
	battle._info_stat_labels.clear()
	battle._info_stat_labels.append_array(battle._info_sys._info_stat_grid4(vb, u))
	var gmain = vb.get_node("StatGrid")
	battle._info_stat_grid = gmain

	battle._info_sys._info_equip_slots(battle._info_equip_box, u)
	battle._info_equip_sig = battle._equip_signature(u)

	battle._info_sys._info_passthrough(vb)   # 面板内非按钮控件透传触摸→ScrollContainer可滑(手机·用户2026-07-18「列表滑动考虑手机端」)
	_fit_panel_height(panel, vb)   # 2026-10-06: 面板高度跟内容走(底下不再空一大截), 超出视口才封顶

	# 从右滑入
	## ★★补间的终点也要吃安全区(2026-08-17)。**面板的停靠位置写在两个地方**:
	##   上面的初始 offset + 这里补间的**终点值** —— 而终点值会立刻覆盖初始值,
	##   所以真正决定"面板停在哪"的是这两行。我第一版只改了初始值 = **空操作**,
	##   是反向验证(把初始值改成 -8 而断言照样绿)当场把它揪出来的。
	##   今晚反复出现的同一个形状: **同一个值两个出处**, 只改一处等于没改。
	panel.offset_left += PW + 40.0; panel.offset_right += PW + 40.0
	## ★UI 滑入走真实时间(裸 tween): sim tween 按 sim 步喂(回放 S1), 战斗停着时面板会卡在屏外
	var tw = battle.create_tween()
	tw.tween_property(panel, "offset_left", -(PW + _sm), 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(panel, "offset_right", -_sm, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## 是不是宝箱龟(藏宝图被动会往 chest_treasures 里塞东西; 用 id 判定最稳)


# ============================================================================
#  窗口尺寸变化时重排 (用户 2026-08-01:「pc端要随便拉，支持全屏」)
# ============================================================================
## 战斗场景是全项目【唯一不接 size_changed 的场景】(主菜单/匹配/选龟都接)。
## 后果: PC 上拉窗口或切全屏后, HUD 还按【进场那一刻】的视口摆 —— PK 条宽度和右上两个键
## 停在旧位置, 而战场画面已经跟着新视口重画了。
##
## ★PK 条【重建】: 它的宽度/安全区逻辑全写在 _build_pk_bar 里, 另写一套"resize 时怎么挪"
##   等于同一份布局知识存两处, 迟早对不上。它有单一根节点 _pk_bar, 重建干净。
## ★右上键【只重摆不重建】: _build_topright_btns 末尾还会建【日志面板】,
##   整个重建会把那两个面板再建一份(我第一版就是这么写的)。摆位算式抽成 _topright_positions(),
##   建的时候和重摆的时候读同一处, 不会分叉。
func on_viewport_resized() -> void:
	if battle == null or not is_instance_valid(battle):
		return
	if is_instance_valid(_pk_bar):
		var par := (_pk_bar as Node).get_parent()
		if par != null:
			par.remove_child(_pk_bar)
		(_pk_bar as Node).queue_free()
		_pk_bar = null
		_build_pk_bar()
	var pos: Dictionary = _topright_positions()
	if is_instance_valid(_stats_btn):
		(_stats_btn as Control).position = pos["stats"]


## 教程右上「跳过教程」的位置(TutorialChrome 找宿主的 `_hud.tutorial_skip_slot`):
##   用战报键正下方那一格(原认输键的位置, 2026-10-19 认输删了), 右沿对齐; 顶部对阵条上全是名字/血量, 没有空位。
func tutorial_skip_slot() -> Rect2:
	var pos: Dictionary = _topright_positions()
	var vp: Vector2 = Vector2(battle.get_viewport().get_visible_rect().size)
	var m: Vector4 = SafeArea.margins(vp, 12.0)
	var sz := Vector2(132, 44)
	return Rect2(Vector2(vp.x - m.z - sz.x, (pos["below"] as Vector2).y), sz)


## 右上角两个键的摆位(按右边缘 + 安全区反算)。★建与重摆共用这一处, 别在两边各算一遍。
func _topright_positions() -> Dictionary:
	var vp: Vector2 = Vector2(battle.get_viewport().get_visible_rect().size)
	var m: Vector4 = SafeArea.margins(vp, 12.0)
	## ★2026-10-07 顶部栏重做: 条拉到几乎整屏宽, 右端是对手头像 ⇒ 两个键挪到【右头像正下方】竖排,
	##   右沿 = 右边缘 - 安全区(与头像右沿同一个边距), 上沿 = 头像底 + 6。战报在上; "below" = 它正下方那一格(原认输键, 现给教程的「跳过」)。
	var bw := 52.0
	var x: float = vp.x - bw - m.z
	var top: float = SafeArea.margins(vp, 0.0).y + PK_Y + TopbarStatusS.PORT_Y + TopbarStatusS.PORT + 6.0
	return {"stats": Vector2(x, top), "below": Vector2(x, top + 38.0 + 6.0)}

## 装备格底下的一条充能条(黑底 + 彩色填充)。★一件装备可以有【多条】——
## 023 火珊瑚 / 026 雷电法杖 身上同时跑着两条真条子: 它自己的老充能
## (每段命中 +10/+25) 和法器羁绊的法力条(满值随档位 200/180/150/120/80)。
## 以前一件只画一条 ⇒ 紫色那条在局内零出口, 玩家只会看到"它自己突然放了"(2026-08-12 补)。
## `spec` = [字段名, 满值, 可选条色]；填充由 info_panel 每帧按 eq_state[id][字段] 刷。
## `spec` 空 = 周期件(EqCountdown): 条 = 下一次还要多久(用户 11-28「以充能条形式去展示倒计时」), 按锚点比例填、颜色按段。
func add_equip_charge_bar(u: Dictionary, slot: Control, eid: String, spec: Array) -> void:
	var cb_bg := ColorRect.new()
	cb_bg.color = Color(0, 0, 0, 0.6)
	cb_bg.custom_minimum_size = Vector2(44, 4)
	cb_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(cb_bg)
	if spec.is_empty():
		var cd_fill := ColorRect.new()
		cd_fill.anchor_bottom = 1.0
		cd_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cb_bg.add_child(cd_fill)
		SkillText.class_script("EqCountdown").paint(cb_bg, cd_fill, u, eid, false)
		(u["panel_charge_bars"] as Array).append({"fill": cd_fill, "bg": cb_bg, "iid": eid, "cd": true})
		return
	var cb_fill := ColorRect.new()
	cb_fill.color = (Color(str(spec[2])) if spec.size() > 2 else Color("#5ad2ff"))   # 可选第3项=自定义条色(023火法力=火橙)
	cb_fill.size = Vector2(0, 3)
	cb_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cb_bg.add_child(cb_fill)
	(u["panel_charge_bars"] as Array).append({"fill": cb_fill, "iid": eid, "key": spec[0], "cap": spec[1],
		"act": str(spec[3]) if spec.size() > 3 else "", "col": cb_fill.color})

## 队伍头像列顶上的【羁绊 chips】—— 这一侧激活了哪些类型、各到第几档。
## 极简形态: `🔫3 🛡1`(emoji + 档位数字)。类型名/阈值/效果详情看背包与商店, 局内只回答
## "我现在有什么"这一个问题。★数据读 `battle._synergy._by_side[side]`(战斗自己算好的那份),
## 不重算 —— 重算一份就会有"显示和结算对不上"的经典分歧。
func make_synergy_chip_row(side: String) -> Control:
	var tiers: Dictionary = {}
	if battle._synergy != null:
		tiers = (battle._synergy._by_side as Dictionary).get(str(side), {})
	var row := HBoxContainer.new()
	row.name = "SynergyChips_" + str(side)
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var keys: Array = tiers.keys()
	keys.sort()                                  # 稳定顺序: 同一局刷新前后不跳来跳去
	for t in keys:
		var tier: int = int(tiers[t])
		if tier <= 0:
			continue
		## ★★2026-09-28 类型图标 emoji → `tags/` 像素图 ⇒ `Label` 换 `RichTextLabel`
		##   (Label 画不了行内图)。写法走 `Phase2Types.icon_bb()`, 与商店/出战/图鉴同一份。
		var lb := RichTextLabel.new()
		lb.bbcode_enabled = true
		lb.fit_content = false
		lb.scroll_active = false
		lb.autowrap_mode = TextServer.AUTOWRAP_OFF
		lb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST   # 32→16 不许线性插值糊掉硬边
		lb.text = "%s%d" % [_P2T_HUD.icon_bb(str(t), SYN_CHIP_ICON_PX), tier]
		lb.add_theme_font_size_override("normal_font_size", SYN_CHIP_FONT_PX)
		## ★RTL 的描边键名与 Label **不同**: `font_outline_color` / `outline_size`
		##   在 RTL 上是 `font_outline_color` + `outline_size` 两个同名键, 但作用在
		##   `normal_font` 上 —— 必须显式再设一遍, 照抄 Label 的写法不会报错、只是没描边。
		lb.add_theme_color_override("default_color", Color("#ffd93d"))
		lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1.0))
		lb.add_theme_constant_override("outline_size", 4)
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lb.tooltip_text = Lang.t("%s：第 %d 档") % [str(t), tier]
		## ★★`HBoxContainer` 里必须自己给宽: `RichTextLabel` 最小宽 **0**(Label 自带文字宽)
		##   ⇒ 不给就全挤成一条竖线。拿控件自己的主题字体量, 不硬编码。
		var _lf: Font = lb.get_theme_font("normal_font")
		var _tw: float = (_lf.get_string_size(str(tier), HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			SYN_CHIP_FONT_PX).x if _lf != null else 8.0) \
			+ float(_P2T_HUD.icon_bb_px(str(t), SYN_CHIP_ICON_PX)) + 2.0
		var _th: float = maxf(_lf.get_height(SYN_CHIP_FONT_PX) if _lf != null else 20.0,
			float(SYN_CHIP_ICON_PX))
		lb.custom_minimum_size = Vector2(ceilf(_tw), ceilf(_th))
		row.add_child(lb)
	return row


## 只把两列顶上的羁绊 chips 换一遍(不碰整层 UI)。
## ★给【建列之后才知道档位】的场合用 —— VFXLAB 就是这样(先建场, 后写 _by_side)。
##   一开始我在那里调 `_build_team_panels()`, 结果整层 UI(连血条)都没了; 那个函数不是
##   给"建完再叫一次"用的。真实对局不需要这个: apply_all 本来就在建列之前。
func refresh_synergy_chips() -> void:
	for side in ["left", "right"]:
		var col: Node = battle._team_panel_left if side == "left" else battle._team_panel_right
		if col == null or not is_instance_valid(col):
			continue
		var old: Node = col.get_node_or_null("SynergyChips_" + str(side))
		if old != null:
			col.remove_child(old)
			old.queue_free()
		var row: Control = make_synergy_chip_row(str(side))
		col.add_child(row)
		col.move_child(row, 0)


## UI 层短命件的组名 —— 飘字这类"该随本路消失"的东西加进来。
## ★为什么不照 `_world` 那样用【建场快照】判常驻: UI 层的 HUD(PK条/暗角/按钮/调试条)是在
##   快照那一刻**之后**才建的 ⇒ 快照法会把整个 HUD 判成"非常驻"、换路时一起扫掉。
##   我第一版就是这么写的, 探针当场量出 `_ui_layer` 从 13 个变 0 个(HUD 也没了)。
##   ⇒ 改成【显式标记】: 只有主动入组的节点才会被扫; 漏标最多是不清, 不会误伤 HUD。
const UI_TRANSIENT_GROUP := "battle_ui_transient"


## 换路兜底: 清掉 UI 层里所有【标记为短命】的节点(飘字等)。返回清了几个(门禁要量这个)。
## ★为什么需要: 兜底扫 `_sweep_world_vfx()` 只遍历 `_world`, 而飘字挂的是 `_ui_layer`
##   ⇒ 换路后伤害/治疗数字照样留在屏幕上(用户 2026-08-13 第 9 条, 探针实测拿到过两个
##   活过换路的 Label)。它们的 queue_free 挂在 create_tween 回调上, 演出期一顿就一直挂着。
func sweep_ui_vfx() -> int:
	var freed := 0
	for n in battle.get_tree().get_nodes_in_group(UI_TRANSIENT_GROUP):
		if is_instance_valid(n) and n is Node and not (n as Node).is_queued_for_deletion():
			(n as Node).queue_free()
			freed += 1
	return freed


## 结算屏上「阵容已上传」那一行 —— 挂一个自轮询的隐藏 Label。
## 取到旗子就显示、然后把计时器停掉(旗子是一次性的, 见 RemotePool.consume_upload_flash)。
func _attach_upload_flash(card: Control) -> void:
	var lb := Label.new()
	lb.text = "阵容已上传"
	lb.add_theme_font_size_override("font_size", 14)
	lb.add_theme_color_override("font_color", Color("#7fd8a0"))
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.visible = false
	card.add_child(lb)

	var t := Timer.new()
	t.wait_time = UPLOAD_FLASH_POLL
	t.autostart = true
	lb.add_child(t)                       # ★挂在 Label 上 ⇒ 场景没了它跟着没
	t.timeout.connect(_upload_flash_tick.bind(lb, t))


## 每 UPLOAD_FLASH_POLL 秒问一次"传成功了吗"。★上限 UPLOAD_FLASH_TRIES 次就收摊 ——
## 没有上限的话, 一个一直连不上的玩家会让这个计时器空转到结算屏关掉为止。
func _upload_flash_tick(lb: Label, t: Timer) -> void:
	if not is_instance_valid(lb) or not is_instance_valid(t):
		return
	t.set_meta("n", int(t.get_meta("n", 0)) + 1)
	if RemotePoolS.consume_upload_flash():
		lb.visible = true
		_banner_fade_in(lb, 0.24)
		t.stop()
		return
	if int(t.get_meta("n", 0)) >= UPLOAD_FLASH_TRIES:
		t.stop()                          # 没等到就安静收摊, 不显示任何东西

## ★★ 2026-09-29 从 `RealtimeBattle3DScene` 搬来的三个**只在结算时用**的函数。
##   依据 CLAUDE.md §5：不在 `_sim_step` 调用链上的，不进主文件。
##   `_st_add_type` / `_st_row` / `_st_snapshot_lane` **留在主文件** —— 它们每次伤害都走，在 sim 链上。
##   主文件 8718 → 8649，回到 `arch_budget` 台账。
func _st_ident(r: Dictionary, lane: String, seen: Dictionary) -> String:
	var base: String = "%s|%s" % [str(r.get("id", "")), battle._st_name(r)]
	var n: int = int(seen.get(base, 0))
	seen[base] = n + 1
	if bool(r.get("_st_multi", false)):
		return "%s#%d@%s" % [base, n, lane]
	return "%s#%d" % [base, n]


## 本队 MVP = 【造成伤害最高的那一只】(不含召唤体) 在 `rows` 里的**下标**; 没有就 -1。
## ★★2026-09-29 这个函数就是「MVP 按单位认」那条修法的本体。
##   原来结算表是这么判的(battle_hud `_stats_column`):
##     `mvp_name = _st_name(最高那只)` … `is_mvp = _st_name(u) == mvp_name`
##   ⇒ **同名的两只会一起挂上 MVP 角标**, 而且第二只哪怕伤害更低也挂
##     (探针实测 500 / 300 两只同名小将, MVP 标签量出 **2** 条)。
##   敌方恒是 6 只同名小将 ⇒ 敌方那一列几乎每场必中。
## ★身份用**下标**而不是名字/字典: 下标就是"这一列里的第几个", 对本列是唯一且稳定的;
##   拿单位字典比较只能用 `is_same()`(不能 `==`), 而这一列里也可能是**快照行**(plain dict,
##   跨路的那几页), 那时压根没有"同一个字典"可比 —— 下标两种都成立。
## ★并列最高只给**一个**(先出现的那个) —— 角标的意义是"这场谁扛的", 给两个等于没标。
func _st_mvp_index(rows: Array) -> int:
	var best: int = -1
	var best_dmg: int = 0
	for i in range(rows.size()):
		var r = rows[i]
		if not (r is Dictionary) or bool((r as Dictionary).get("is_summon", false)) or bool((r as Dictionary).get("_st_spirit", false)):   # 灵物触手行不评 MVP
			continue
		var d: int = int((r as Dictionary).get("_st_dealt", 0))
		if d > best_dmg:
			best_dmg = d
			best = i
	return best


## 合计页: 按【单位身份】归并求和 —— key = 该路内 (id, 同 id 第几个) [, 路]。
## ★★2026-09-29 从「按名字」改成「按单位」。原来 key 是 `名字#同名序号`:
##   · 同一路内的 6 只同名小将确实分得开(序号不同), 但
##   · **跨路**的两只不同实体只要同名同序号就被并成一行、数字相加
##     ⇒ 合计页的单位数比真打过的少。探针实测: 上/下路各一只小将(打 100 / 200),
##       合计出 **1 行 300**(应是 2 行)。同名不同 id 的两只也一样被并掉。
##   而敌方恒是 6 只同名小将 ⇒ 敌方这一列几乎每场必中。
## ★身份维度与 `dual_lane_flow._eq_carry_key` 一致(阵营|id|同 id 序号) —— 不新发明一套。
##   同 id 可能多实例的那几类(小将/召唤体, 见 `_st_row` 的 `_st_multi`)**再带上路**:
##   它们每路都是新造的, 没有任何字段能证明"跨路是同一只"(终极路的幸存名单是
##   上路+下路**拼接**而成, 连顺序都对不上) ⇒ 一路一行才是真的。
##   真龟/龟蛋/大师**不带路**, 于是"打完上路又打决胜的同一只龟"仍然合成一行。
## ⚠ 不许拿单位字典当 key(Godot 递归哈希 → 卡死, CLAUDE.md §3.2), 所以身份是**字符串**。
## 剩余血量取【最后出现的那一路】的值(累加没意义).
func _st_merge_all(pages: Array, side: String) -> Array:
	var order: Array = []            # 保序: 先出现的排前面
	var acc: Dictionary = {}         # key(String) -> row
	for pg in pages:
		var lane: String = str(pg.get("lane", ""))
		var seen: Dictionary = {}    # 本路内同 id 计数
		for r in (pg[side] as Array):
			var key := _st_ident(r, lane, seen)
			if not acc.has(key):
				acc[key] = battle._st_row(r); order.append(key)   # _st_row 对 plain row 幂等 = 拷贝
			else:
				var a: Dictionary = acc[key]
				var rr: Dictionary = battle._st_row(r)       # 幂等: 旧行没有类型三列也补齐
				for f in ["_st_dealt", "_st_taken", "_st_heal", "_st_crit", "_st_kills", "_st_shield", "_st_phy", "_st_mag", "_st_tru"]:
					a[f] = int(a.get(f, 0)) + int(rr.get(f, 0))
				for f in rr.keys():   # ④ 每件装备的统计键(`_st_eq|…`)同样按路累加 = 本局
					if str(f).begins_with(EquipTally.ROW_PREFIX):
						a[f] = int(a.get(f, 0)) + int(rr[f])
				a["alive"] = r["alive"]; a["hp"] = r["hp"]; a["maxHp"] = r["maxHp"]   # 血量取最后一路
	var out: Array = []
	for k in order:
		out.append(acc[k])
	return out

## 📊 战中统计面板开关 (1:1 回合制 _on_dmg_stats_toggle)


# ══════════════════════════════════════════════════════════════════════
#  回放(20261003-跨设备回放 S1): 顶部「回放」条 + 退出钮 / 对不上的提示 / 收尾
#  ★只在 `battle._replay.is_playing()` 时建。录制那一局什么都不加(玩家无感)。
# ══════════════════════════════════════════════════════════════════════
## 看完回哪一页: 由播放入口定(`ReplayRecorder.exit_scene()`, 没给就是战绩页)。周末看回放(20261004)起赛况板 / 对阵图也能播。
var _replay_bar: Control = null


## 回放模式进场后第一步调(ReplayRecorder.pre_step)。
## 2026-10-05 回放体验打磨: 铭牌 / 操作条(暂停·倍速·进度·退出)/ 收尾卡 全在 `replay_controls.gd`,
##   `_replay_bar` 指向它的根节点(门禁从这里往下按节点名找按钮)。
var _replay_ui: ReplayControls = null


func build_replay_bar() -> void:
	if battle._ui_layer == null or (_replay_bar != null and is_instance_valid(_replay_bar)):
		return
	_replay_ui = ReplayControls.new(battle)
	_replay_bar = _replay_ui.build()


## Q7(用户授权按推荐): 校验点对不上 ⇒ **停下提示**, 不许默默播一场和实战不同的比赛。
func show_replay_mismatch() -> void:
	## 服务器裁判局: 录像在本机对不上 ⇒ 结算屏照样按服务器结果出, 加一行「录像无法在本设备播放」(战绩已按服务器记)。
	if _RW.is_watch(battle):
		_show_banner(_RW.server_won(battle))
		_RW.note_unplayable(_settle)
		return
	if _replay_ui != null:
		_replay_ui.show_mismatch()


## 观赛中断(live_spectate: 打的人断线 / 前后两份对不上)⇒ 收尾卡写那句话, 只有「返回」。
func show_live_broken(_why: String) -> void:
	if _replay_ui != null:
		_replay_ui.show_broken()


func show_replay_end(won: bool) -> void:
	if battle._replay.diverged_at >= 0:
		return   # 已经停下并提示过
	if _replay_ui != null:
		_replay_ui.show_end(won)


## 逐帧直播播放端播完(流里的 `finish` 事件, 或跳过了那一步直接播到结尾): 出收尾。
##   · 周六看自己那一场(入口 stream_watch 给了服务器结果 `current.result`): 账在播之前已按服务器结果记完 ⇒ 走正常结算屏, 胜负以服务器为准
##     (与重算那条路 `referee_watch.dress_settle` 同一套口径)。
##   · 其余(周日 / 别人的局 / 战绩页): 回放收尾卡(「X 获胜」+「返回」), 胜负 = 流里服务器那一局 `_dl_finish` 的结果。
##   · ★跟播自己那一局(2026-10-29, 会话 `own`): 结果算完才由 referee_live 原地填进 `result`。裁判机先发 end.json、后记 done(R11)
##     ⇒ 流播完时结果可能还没到 ⇒ 停在收尾处显示「正在确认结果」, 到了再出结算屏(`_await_own_result`)。
func show_stream_end(won: bool) -> void:
	if battle == null or not is_instance_valid(battle) or not battle.is_inside_tree() or battle._settled:
		return
	var sess: Dictionary = StreamWatchS.current
	var res = sess.get("result", {})
	var has_res: bool = res is Dictionary and not (res as Dictionary).is_empty()
	if str(sess.get("kind", "")) == StreamWatchS.KIND_REFEREE and bool(sess.get("own", false)) and not has_res:
		_await_own_result(won)
		return
	if str(sess.get("kind", "")) == StreamWatchS.KIND_REFEREE and has_res:
		if bool(sess.get("own", false)):
			sess["shown"] = true          # 看到了结算屏 ⇒ 离场真记账时主菜单不再飘「上一场闯关」那一句
		battle._had_season = true
		battle._last_settle_kind = _RW.settle_kind_of(res as Dictionary)   # 积分赛服务器局(2026-11-01)⇒ 积分赛口径; 其余周六
		battle._last_was_exhibition = false
		battle._last_reward = int((res as Dictionary).get("reward", 0))
		if _replay_ui != null and _replay_ui.root != null and is_instance_valid(_replay_ui.root):
			_replay_ui.root.visible = false   # 「退出」收起(结算屏有自己的按钮)
		_show_banner(bool((res as Dictionary).get("won", won)))
		return
	battle._settled = true
	show_replay_end(won)


## 跟播自己那一局、结果还没到: 收尾处一行「正在确认结果」+ 每 0.25 秒看一次会话的 `result`(计时器挂在战斗场上 ⇒ 离场跟着没)。
##   到了 ⇒ 撤掉这一行、出结算屏; 等满 `referee_live.confirm_max_sec()` ⇒ 回主菜单(单子留着, 主菜单补记)。
const N_LIVE_CONFIRM := "RefereeLiveConfirm"
const N_LIVE_CONFIRM_TEXT := "RefereeLiveConfirmText"

func _await_own_result(won: bool) -> void:
	if battle.get_node_or_null(N_LIVE_CONFIRM) != null:
		return
	if battle._ui_layer != null:
		var lb := Label.new()
		lb.name = N_LIVE_CONFIRM_TEXT
		lb.text = _RW.TXT_LIVE_CONFIRM
		lb.set_anchors_preset(Control.PRESET_CENTER)
		lb.position = Vector2(-200, -24)
		lb.size = Vector2(400, 48)
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.add_theme_font_size_override("font_size", 28)
		lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		lb.add_theme_constant_override("outline_size", 6)
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lb.z_index = 15   # 常驻界面升到 z 2(battle_hud.HUD_Z, 11-22)后仍在顶栏 / 卡片上面(同信息面板)
		battle._ui_layer.add_child(lb)
	var t := Timer.new()
	t.name = N_LIVE_CONFIRM
	t.wait_time = 0.25
	t.process_mode = Node.PROCESS_MODE_ALWAYS
	battle.add_child(t)
	t.timeout.connect(_own_result_tick.bind(won, Time.get_ticks_msec()))
	t.start()


func _own_result_tick(won: bool, t0: int) -> void:
	if battle == null or not is_instance_valid(battle) or not battle.is_inside_tree() or battle._settled:
		return
	var res = StreamWatchS.current.get("result", {})
	var got: bool = res is Dictionary and not (res as Dictionary).is_empty()
	var late: bool = float(Time.get_ticks_msec() - t0) / 1000.0 >= _RL.confirm_max_sec()
	if not got and not late:
		return
	for nm in [N_LIVE_CONFIRM, N_LIVE_CONFIRM_TEXT]:
		var n: Node = battle.find_child(nm, true, false)
		if n != null:
			n.queue_free()
	if got:
		show_stream_end(won)
	else:
		_RL.confirm_timeout(battle.get_tree())


## 离场即还原 GameState(主场景 `_exit_tree` 里调 `ReplayRecorder.end_play()`), 这里只管换场景。
func _replay_exit() -> void:
	if battle.get_tree() != null:
		SceneNav.go(battle.get_tree(), ReplayRecorder.exit_scene())
