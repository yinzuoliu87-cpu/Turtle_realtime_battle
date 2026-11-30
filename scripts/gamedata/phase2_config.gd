extends RefCounted

## Phase2Config — 二阶段 经济/商店/双路龟蛋 数值集中地 (壳, 全占位)
##
## 用 preload 引 (不用 class_name):
##   const P2 = preload("res://scripts/gamedata/phase2_config.gd")
##
## 这里所有数字都是【占位】, 设计文档明确标"待实测调"。把它们集中在一个文件,
## 用户定稿后改这里一处即可。逻辑壳调用这些常量, 不把魔法数字散落各处。

# ─── 经济: 单一深海币, 每局重置 (沿用现有 GameState.battle_coins 容器) ───

# ─── V2 赛季 (阶段4) ─────────────────────────────────────────
## ★★2026-09-20 删掉了 `SEASON_DURATION_SEC := 432000`(5 天)。
##   它和下面整套周赛制**在同一份代码里互相打架**, 而两边各自都"对":
##     · 赛季靠它滚 —— `ensure_season()` 拿「距上次开赛满 5 天」判过期;
##     · 阶段靠星期几判 —— `phase_at_utc()` 周一休赛/周二~周五积分赛/周六闯关/周日决赛。
##   5 天与 7 天**永远不同步**: 第一轮周一开, 第二轮就从周六开、第三轮周四开……
##   于是「本赛季第几天」跟「今天星期几」越走越开, 而**积分赛配额 `ranked_used`
##   只在 `start_new_season()` 里清零** ⇒ 配额跟着 5 天滚、赛程跟着 7 天滚,
##   玩家会在周三被清配额、或者整整一周只领到一次配额。
##   ⇒ 赛季时长不再是一个"常量", 而是**自然周本身**(见 `week_anchor_utc`)。
##   钉住它的门禁: `tests/verify_week_roll.gd`。

# ─── 大轮赛制 v2 · 周赛制 (A 阶段, 2026-09-17) ───────────────────
## 方案书 docs/plans/20260916-大轮赛制v2周赛制.md + 20260916b-A阶段离线周赛骨架.md。
## 数值**全部来自用户原稿 §九 参数表**(docs/design/斗龟场大轮赛制方案v2-用户原稿.md),
## 不是我拍的; 被后续拍板覆盖的逐条标了出处。
##
## ⚠ **门禁不要断言「常量等于某个数」** —— 那是把参数抄两份(同族 memory
##   fb-refactor-creates-the-drift-it-removes)。这些常量的正确性由 A3~A7 的**行为门禁**间接守。

## 赛程: 一大轮 = 一个自然周。周一休赛(含版本维护窗口) / 周二~周五积分赛 /
## 周六闯关赛 / 周日决赛日。用 `Time.get_unix_time_from_system()` 的 UTC 星期几判定。
## ★★E2 拍板(2026-09-17): **时区写死 UTC, 不跟英国夏令时**。
##   原稿写的是「周五/周六 23:00 英国时间」, 而英国 3 月底~10 月底是 UTC+1、其余 UTC+0
##   ⇒ 跟着夏令时走的话收盘时刻一年会平移两次, 正好卡在最敏感的那一刻。
##   **代价是夏天英国人看到的是 00:00 而不是 23:00** —— 用户认了。
## ★倒计时**按玩家本地时区显示**(E4): 常量存 UTC, **换算只发生在显示层**,
##   赛程逻辑里一律不做时区换算 —— 两边都换算必然有一边忘。
const WEEK_CLOSE_HOUR_UTC := 23        # 积分赛收盘时刻(UTC 整点): 周五 23:00
## ★★2026-10-26 用户「截止时间不如改到周日桶赛之前呢」→ 选「周日 17:30 UTC」(分桶 18:00 前半小时)。
##   原稿「## 三、闯关赛(周六,23:00 截止 ⚙)」标了 ⚙ 可调, 且原稿顺序是「闯关收盘 → 切桶」—— 顺序不变。
##   方案书 docs/plans/20261026b-周六流程.md §4 G。闯关赛从周六 00:00 打到周日 17:30。
const GAUNTLET_CLOSE_MIN_UTC := 17 * 60 + 30   # 闯关赛收盘: 周日(GAUNTLET_CLOSE_WD) 17:30, 以当天 UTC 分钟计
## ★★E3 拍板: 收盘前这么久**不让开新局**, 闸设在点「开打」那一刻(**不是**点匹配) ——
##   摆位不限时, 闸设在匹配就盖不住。实测依据(9457 场): 纯战斗最长 225 秒 + 固定呈现 35 秒 ≈ 4.3 分钟,
##   10 分钟留足余量(用户选的, 不是我按 P99 卡的)。
const CLOSE_LOCKOUT_SEC := 600

## ══════════════════════════════════════════════════════════════════════
## ★★★匹配的**唯一一把尺子**: 双方【总场次完全相同】。没有窗口, 没有 ±N。
##
## 上游拍板 —— `docs/plans/20260916-大轮赛制v2周赛制.md:349` **D5**(2026-09-16):
##   「硬条件是**双方总场次相同**(不再按 9 档)」
## 用户 2026-09-26 复述同一条:
##   「从始至终应该都是同场次的人开打, 或者是补充了经济达到同场次的人开打,
##     **不应该有什么正负一**」「别再按9档, 给我彻底删掉」
##
## ★★★这里**不许再出现任何"窗口宽度"常量**。2026-09-25 我在这个位置写过一个
##   `MATCH_BATTLES_SPAN := 1`, 理由是「池子薄时只查等场次会查不到人」——
##   那个理由是**拉取**那一侧的(见下面 `PULL_BATTLES_AHEAD`), 我把它套到了
##   **选靶**这一侧, 于是 5 场次的人照旧会碰到 6 场次的, 而我还把「窗口必须对称」
##   焊成了门禁 ⇒ **给错误上了锁**。供给问题的正解是把池子做厚
##   (`SEED_VER` v12 已按【每个场次】重做: 0~24 每格 12 支), 不是把尺子放宽。
##
## ⇒ 选靶只有两级(`Backend.find_opponent`): 同场次 → 机器人。
##   「找不到同场次的人就往下找一格」也是正负一, 同样不许。
## ══════════════════════════════════════════════════════════════════════

## 【拉取】预取宽度 —— **纯备货, 绝不是匹配判据**。
##
## ★为什么只往前开、不往后开: 我现在 N 场, 打完这局就是 **N+1** 场 ⇒ 预取 N+1
##   是给【下一局】暖池子。而 N-1 我**永远不会再回去**, 拉回来一条都用不上
##   (匹配要求完全相同) ⇒ 往下开纯属白占 `PULL_LIMIT` 的名额。
## ★只有 `supabase.opponents_query()` 一处读它。选靶那一侧(`Backend.find_opponent`)
##   **一个字都不许读** —— 有 `tools/nine_bracket_audit.py` 守着。
const PULL_BATTLES_AHEAD := 1

## ★战斗规则版本(2026-10-19 强制最低版本 · 方案书 20261019-服务器裁判 §4「拉对手只拉同一战斗规则版本」)。
##   快照只在**同一套战斗规则**下才算得出同一局 ⇒ 上传时写进 `ghosts` / `gauntlet_ghosts` 的 `rules_ver` 列,
##   拉对手只拉 `rules_ver = 本值` 的行(`supabase.opponents_query` / `gauntlet_query`)。
## ★什么时候 +1: 这一版改了任何会改变对局结果的东西(龟/装备数值、技能、羁绊、sim 步进、确定性数学)。
##   +1 的同时把服务端 `service_status.min_client_version` 抬到这一版(发版流程那一步)。
##   只改 UI / 文案 / 特效 ⇒ 不动。
## ★旧行没有这一列 ⇒ 迁移给的默认值 0 ⇒ 永远拉不到(见 migrations/20261019_min_version_gate.sql)。
## ★2026-11-02 1 → 2(0.22.7): 训龟大师不受任何影响(不进索敌 / 羁绊 / 反伤)、盾羁绊冲击波不再给挨打方攒怒气、
##   灵物触手动作重做 —— 都改变对局结果。新一周开始时快照 0 条, 正是换代的时候; 强制更新抬到 0.22.7 时旧版本自然退场。
## ★2026-11-03 2 → 3(0.22.8): 盾羁绊圣盾值随护盾收敛从血条挪进 sim(原按真实帧写回 ⇒ 反击光弹时有时无,
##   同一局跨进程结局不同) —— 改变对局结果。verify_rules_fingerprint 金标从这一版起守着, 再改结果它会红。
## ★2026-11-08 3 → 4(0.23.0): 训龟大师五项(驯服 / 钩锁 / 猎龟令 / 冰川 / 怒火药水)、幽灵龟灵魂风暴与幽冥突袭、
##   羁绊删僵硬 / 易碎 / 斩首 / 穿透 / 灵泉、遗物生死界改全体单位、小将拉人按速度飞、炼乳罐不给龟蛋、换路清钩子、龟壳暗影俯冲改成匀速飞 + 沿途火道(11-08 晚)、046 幽灵墨鱼闪避护盾改通用 4 秒(11-08 晚) —— 都改变对局结果。
## ★2026-11-09 4 → 5(0.23.0 之后): 龟壳复制的 60% 跟着所有延后结算走(弹道 / sim 补间 / 延后子弹 / 协程 / 每帧状态 / 地面区域 /
##   装备批次 / 追踪箭 / 盾爆裂 / 召唤物)、诅咒缩时长、_apply_damage 也乘 —— 整类 57 个有伤害的可抄技能原来 36 个按 100% 结算。改变对局结果。
## ★2026-11-11 5 → 6(0.23.1 之后): 精英小将铁锁 / 近战小将人体浪板拉人改「先快后中速」(PullCurve), 近战俯冲先往上带一点再弧线落
##   (用户 11-11「首先是一个快的…然后…中等的这个平滑…再到这个敌人身上就是落脚」) —— 拉人途中位置变了, 改变对局结果。
##   同版本(11-11 下午)又改: 062 螳螂虾钳重做成「放技能后下一次攻击额外物理伤害, 随消耗龟能提高, 回复这段 40%」(原闪避后强化)。
## ★2026-11-13 6 → 7(随周一 11-16 版本): 同名装备带多件【各自生效】(用户 11-13「两件肯定召唤两个炮台…两件相同装备, 肯定是各自生效
##   各自的效果…统计那肯定是分开」): 状态按份号分槽、召唤类每件各召一个、取高星 / 只认一件的写法全部改成每件各算
##   (方案书 20261113-同名装备多件各自生效)。只在带重复装备时改变对局结果 —— 单件对局 5 局逐步状态与改前一致。
## 8 (2026-11-18): 会走 / 会扩散的攻击「谁能被打」每步现读 —— 043 海浪护符浪墙、096 炽天使斧回旋镖、枪羁绊第二座炮台星浪
##   (浪走到一半蛋罩破了 ⇒ 蛋也挨; 星浪改成环形逐步扩散、护盾不再分给自己的蛋、弹幕不再打围栏没破的蛋)。用户 11-18「那肯定要啊」。
## 9 (2026-11-24): 训龟大师钩锁 AI 瞄准 —— 选靶改用钩头碰撞同一个名单并排除龟蛋(原来常瞄围栏没破的龟蛋、横穿全场碰不到),
##   瞄目标飞到时会在的位置(提前量)。用户 11-24「现在只是准头问题，它有的时候乱丢啊」。探针 6 局: 钩中瞄的 52% → 89%。
##   同一版(11-24)还有: 陪练种子 / 兜底机器人援军小将的派生装备按等级的商店费用概率掷(原来全商店平均抽 ⇒ 5 级号带 5 费),
##   用户 11-24「三级四级买到五费装备？不可能啊！」。
##   同周(11-27)长矛羁绊百夫长: 骑兵 520 → 300 码/秒、固定冲 1500 码; 砸地后原地停 0.8 秒; 二档穿刺改成冲击波按速度推过去碰到才扣(用户 11-27)。
##   同周(11-27)010 激光长刃: 扇形斩从出手同帧整扇结算改成刀刃 0.3 秒匀速扫过、扫到谁谁才掉血; 只命中 1 人时先举刃劈下 0.2 秒再推竖劈波
##   (用户 11-27「那肯定是刀要扫到谁谁才掉血，然后这个刀挥的…零点一秒太快了」)。
## 2026-11-28 → 10: 007 锈蚀阔剑护盾改通用护盾 4 秒(原永久, 用户 11-28「应该是通用护盾吧」)。
## 2026-11-30 → 11: 136 千面拽走某一方主世界最后一个人不再当场被判「主世界打完」关掉; 被抓的人抓取途中死了换一个敌人重抓(用户 11-30「千面有 bug，有概率拉不进人」)。
const RULES_VER := 11

## 积分赛(周二~周五)
const RANKED_QUOTA := 16               # 场次配额(用户 2026-09-30 定: 16 场 / 6 命)

## ★★命数上限。用户 2026-09-29 14:05 定方向、2026-09-30 拍板执行:
##   「现在是 24 场 8 条命对吧, 之后我们改为 16 场 6 条命了」。
##
## ★★★这两个数**咬着好几处**, 改之前算过一遍(不是只把字面量换掉):
##   ① `RANKED_BACKFILL_COINS` 的原稿是「固定数 + 满命×A」= 8 + 满命 ——
##      原来写死成 16(= 8 + 8), 命改成 6 之后它必须是 14。
##      ⇒ 已改成**从 HEARTS_MAX 推**, 不再写死(见下面那一行)。
##   ② `PROMOTE_WINS_SHIPPING` 原稿是 13, 而那个 13 是从 **24 场 + 8 命**推出来的
##      (注释原话:「胜率 >62%、场数 ≥21」)。16 场 6 命下 13 胜 = **81% 胜率、只允许输 3 场**,
##      比原稿严厉得多 ⇒ 已按**原稿的依据句(胜率 >62%)**重算成 10(见那一行)。
##   ③ 深海币公式 `8 + 余命 + 2×已失命 + 胜6` 整条读 `hearts`, **自动跟着变**
##      (满命胜的上限从 22 变 20), 不用改。
##   ★★**6 命 ⇒ 第 6 负淘汰 ⇒ 一个人最多打「胜数 + 5」场** ——
##     也就是说想用满 16 场配额, 得先有 11 胜。**命比配额更早卡住人**,
##     这一条在 8 命 24 场时也成立(要 16 胜才用得满), 口径没变。
const HEARTS_MAX := 6                  # 命数上限(输一场 -1, 0 = 淘汰)
## 补发地板/场: 原稿「固定数 + 满命×A」, **不含胜利奖**。
## ★★ 2026-09-30: 原来写死成 16(= 8 + 8×1) —— 那个第二个 8 就是**满命**。
##   命改成 6 之后它必须是 14, 而写死的话会**静默多补**。
##   ⇒ 改成从 `HEARTS_MAX` 推。这正是「抄一次永远落后」那一族。
const RANKED_BACKFILL_COINS := 8 + HEARTS_MAX
const RANKED_BACKFILL_XP := 2          # 补发经验/场(与实打每场 +2 同额)
## ══════════════════════════════════════════════════════════════════════
##  晋级线（2026-09-30 用户当场重定，**替换掉原稿的「前 30% + ≥13 胜保送」**）
## ══════════════════════════════════════════════════════════════════════
## 用户原话：「首先打完16场的人如果命数不是0那就可以晋级对吧」
##   → 「对啊，所以11胜也是晋级条件，那么其实**满足11胜且不出局就是唯一晋级条件**了啊，
##      然后剩下的场次如果没打，系统会在周六开始前补发经济啊」
##
## ★★★11 **不是第四个魔法数字** —— 它是前两个数算出来的：
##     PROMOTE_WINS = RANKED_QUOTA − (HEARTS_MAX − 1) = 16 − 5 = 11
##   含义：「把配额打满而**不被淘汰**所需的最少胜场」。
##   6 命 ⇒ 第 6 负淘汰 ⇒ 还活着就意味着输 ≤ 5 场；16 场里输 ≤5 ⇒ 胜 ≥ 11。
##   ⇒ 配额或命数以后再改，这条线自己跟着走，**不用有人记得来改它**。
##
## ★★为什么把原稿那两条都换掉：
##   · 原稿「前 30%」要一份**收盘时刻的全服终榜**（服务端排名）——
##     那部分从来没做，`PROMOTE_TOP_PCT` 全仓零读取，而且有一条判据专门守着它零读取。
##     新规则**不需要排名截断**（它是绝对线，不是相对线）⇒ 那个常量已删，
##     「我们不做排名截断」这件事改由本段文字承载。
##   · 原稿「≥13 胜保送」的 13 是从 **24 场 + 8 命** 推的（胜率 >62%、场数 ≥21）；
##     基数换成 16/6 之后那个数字失去依据。现在依据换成「打满且活着」，更好解释。
##   · 原来还有个临时值 5（测试者个位数时怕周六池空）与正式值两套并存，
##     切换时机靠人记得。**现在只有一个数，而且是算出来的** ⇒ 那一团乱一起消失。
##
## ⚠ **「不出局」这一条在当前数字下是冗余的**（11 胜 + 6 负 = 17 > 16，打不出来），
##   但仍然写出来：它是规则的一半，而冗余是「配额恰好等于 胜线+命−1」这个巧合带来的，
##   配额一改就不冗余了。判据 `PROMOTE_LINE_DERIVED` 里有一条专门断言这个冗余性质，
##   哪天它不再成立会当场红 —— 那时该重读这段而不是删断言。
##
## ★没打满配额的人：**照样能晋级**（11胜1负只打 12 场 ⇒ 晋级），
##   剩下 4 场由 `backfill_ranked_quota()` 在周六前折成币与经验补上。
##   ⇒ 补发机制在这条规则下**仍然是活的**（若当初定成「必须打满 16 场」它就永远付 0 了）。
const PROMOTE_WINS := RANKED_QUOTA - (HEARTS_MAX - 1)

## 闯关赛(周六)
const GAUNTLET_WINS_IN := 4            # 4 胜晋级
const GAUNTLET_LOSSES_OUT := 3         # 3 负出局
const GAUNTLET_QUOTA := 6              # 配额 6 场(原稿: 晋级率 ≈34%)
## ★★2026-11-08 用户「周六周日的这个深海币的值改为每轮一十八。提供的经验值改为六点」: 周六每场 / 周日每轮 8 → 18 币、2 → 6 经验。
##   闯关配额补发(只补晋级者)与实打每场同额, 一起改(否则第 4 胜就晋级的人补到的比实打少)。
const GAUNTLET_BACKFILL_COINS := 18    # 补发/场(只补晋级者; 与实打每场同额)
const GAUNTLET_BACKFILL_XP := 6
## ★周六**不掉命**(原稿:「每场照常结算深海币(无命, 公式退化为固定数 8)」) ——
##   积分赛那条公式 `8 + 余命 + 2×已失命 + 胜6` 整条都吃 `hearts`, 周六直接复用会算错。
const GAUNTLET_COINS_PER_MATCH := 18   # 周六每场固定深海币(不含胜负差; 11-08 用户 8 → 18)
const GAUNTLET_XP_PER_MATCH := 6       # 周六每场经验(11-08 用户 2 → 6)
const RANKED_XP_PER_MATCH := 2         # 积分赛每场经验

## ─── 周日决赛日(E-B7, 2026-09-25) ────────────────────────────
## ★★「**对称**轮次币」是原稿逐字（§四「桶内逐轮发放对称轮次币 ⚙ 并刷新货架」）——
##   同桶同轮**人人一样，不看输赢**。按输赢给差价就不叫对称了，
##   而且**输的人下一轮根本不存在**，给差价毫无意义。
## ★取 8：与周六同值。两者都是**无命模式**，周六那个 8 正是原稿说的
##   「公式退化为固定数」；决赛日没有理由比它高或低。原稿**没给这个数**，是我定的。
## ★积分赛那条公式 `8 + 余命 + 2×已失命 + 胜6` **整条都吃 hearts** ——
##   决赛日没有"命"这个维度，直接复用会按命算钱（与周六同一个坑）。
## ★2026-11-08 用户定 18 / 6(与周六同值, 见上面闯关赛那条)。
const FINALS_COINS_PER_ROUND := 18
const FINALS_XP_PER_ROUND := 6
## 备战购物窗（原稿：「3 分钟备战购物」）。从**本轮开始那一刻**算起。
const FINALS_SHOP_SEC := 180


## ─── 这一局该用哪套结算口径（E-B7, 2026-09-25）────────────────
## ★★抽成纯函数、把 `live` 做成**参数**，理由与 `MainMenuScene.close_block_kind()` 一样：
##   `PHASE_MODE_LIVE` 是 **const 字典，Godot 里改不动** ⇒ 门禁没法"临时把决赛日打开
##   再看一眼" ⇒ 不抽的话，「上线那天只改一个常量」这句话**只有到了那天才验证得了**。
## ★★★`live == false` ⇒ **一律按积分赛**。这一条是 v0.19.428 那个洞的疫苗：
##   玩法没做就分流过去，那一支不是"什么都不发生"，是**限制全免而奖励照发**
##   （memory `fb-branch-to-an-unbuilt-mode-is-a-backdoor`）。
## ★顺带把周六也收进来：原来结算那边是拿字面量 `== "gauntlet"` 比的，**没带这道闸** ——
##   周六现在是 live 所以没出事，但那是运气不是设计。
const SETTLE_RANKED := "ranked"
const SETTLE_GAUNTLET := "gauntlet"
const SETTLE_FINALS := "finals"

## 这一局算不算【表演赛】(无 stake: 不掉命/不计战/不上榜)。
##
## ★★★2026-09-27 抽成纯函数, 因为**顺序错过一次**: 结算里
##   `if _last_was_exhibition:` 原来排在 `elif _sk == SETTLE_GAUNTLET:` 前面,
##   而它只看 `is_eliminated()` ⇒ **0 命的人一律走表演赛**, 闯关赛/决赛日的记账全跳过。
##   探针实测(`tests/probes/_probe_zero_heart_gauntlet.gd`): 0 命 + 已晋级 + 周六打赢一场,
##   战绩 **0胜→0胜**(根本没记) ⇒ 他永远到不了 4 胜, 进不了决赛日,
##   而周一~五的屏幕刚答应过他「💀 本大轮已出局 · **但你已晋级, 周六闯关赛见**」。
##
## ★★结算里的**顺序**也由这条判据定死: 闯关赛/决赛日那两支必须排在表演赛**前面**。
##   原来是 `if _last_was_exhibition: ... elif _sk == SETTLE_GAUNTLET:`,
##   闯关赛那一支对 0 命的人**永远轮不到**。
## ★判据: 表演赛只在**积分赛**那一档成立。原稿逐字, 闯关赛与决赛日都是「**不掉命**」——
##   命数这一维在它们身上不成立,「没命可押 = 表演赛」自然也不适用。
## ★★做成纯函数而不是就地 if: 门禁要能**读产品自己的答案**。第一版门禁自己
##   重算了一遍这条判据, 于是把判据退回成只看 `is_eliminated()` 也**不红**
##   —— 判据在测我自己写的副本(memory `fb-hand-rolled-copies-drift`)。
static func is_exhibition(eliminated: bool, sk: String) -> bool:
	return eliminated and sk == SETTLE_RANKED


static func settle_kind(phase: String, live: bool) -> String:
	if not live:
		return SETTLE_RANKED
	if phase == PHASE_GAUNTLET:
		return SETTLE_GAUNTLET
	if phase == PHASE_FINALS:
		return SETTLE_FINALS
	return SETTLE_RANKED


## 现在还能不能买东西（周日决赛日的备战窗）。
## ★★两个时刻都用**服务端**给的（`finals_view` 的 `round_at` 与 `now`）——
##   本机时钟偏了不该影响能不能买东西（与倒计时同一条纪律：
##   `parse_finals` 那里算剩余秒数用的也是服务端的时间差，不是本机绝对时刻）。
## ★做成纯函数而不是在屏幕里就地 if：只写在屏幕里的话，门禁只量得到"此刻"那一格，
##   窗外那一大段全是空检查（同 `phase_pending_note` 的理由）。
## ★2026-10-12 周日统一结算(方案书 20261012-周日统一结算): 购物结束后给上半区的时间; 过了还没结果, 下半区才能替他快照代打。
##   = 服务端 `finals_lower_grace_sec()`。
const FINALS_LOWER_GRACE_SEC := 300


## 这一场此刻能不能开打(纯函数)。原稿「3 分钟备战购物 → 系统瞬间结算」: 购物窗内谁都不能开打;
##   每场只算一次 —— 上半区(0)购物一结束就算, 下半区(1)要等宽限过后(上半区不在线时替他快照代打)。
static func finals_fight_open(round_at: int, srv_now: int, side: int) -> bool:
	if round_at <= 0 or srv_now <= 0 or (side != 0 and side != 1):
		return false
	var open_at: int = round_at + FINALS_SHOP_SEC + (FINALS_LOWER_GRACE_SEC if side == 1 else 0)
	return srv_now >= open_at


static func finals_shop_open(round_at: int, srv_now: int) -> bool:
	if round_at <= 0:
		return false                  # 还没拿到桶 ⇒ 谈不上开窗
	if srv_now < round_at:
		return false                  # 本轮还没开始
	return srv_now < round_at + FINALS_SHOP_SEC


## 距离购物窗关闭还有几秒；`<= 0` = 已经关了。★屏幕上要倒计时，用它。
static func finals_shop_left(round_at: int, srv_now: int) -> int:
	if not finals_shop_open(round_at, srv_now):
		return 0
	return maxi(0, round_at + FINALS_SHOP_SEC - srv_now)

## ─── 闯关赛规则(纯函数) ──────────────────────────────────────
## ★★放这里而不是 `GameState`: 匹配层(选同标签对手)、结算层(记战绩)、UI 层(显示还差几场)
##   **三处都要同一个答案**。就地各写一份 `if w >= 4` 就是同一判据存三份, 必然有一处落后
##   (memory `fb-hand-rolled-copies-drift`; 「周末三天无限刷」那个洞的成因之一正是这个)。

const GAUNTLET_RUNNING := "running"    # 还能打
const GAUNTLET_IN := "in"              # 晋级(≥4 胜)
const GAUNTLET_OUT := "out"            # 出局(≥3 负, 或打满配额仍未晋级)

## 战绩标签。★匹配的**唯一**维度: 只有标签完全相同者互配(3-1 只碰 3-1), 永不跨标签。
static func gauntlet_label(w: int, l: int) -> String:
	return "%d-%d" % [maxi(0, w), maxi(0, l)]

## 「提前晋级奖励」那一行(2026-10-26 用户「玩家比如4-0，他是不明白为什么会有未打完的2场的」):
##   玩家心里只有「4 胜晋级、3 负淘汰」, 不知道闯关赛共 6 场 ⇒ 括号里把规则说出来(共几场 / 未进行几场 / 按场发放)。
##   ★写法照商业游戏: 名词标签 + 数值 + 括号规则(荒野乱斗「您的挑战获胜奖励：<REWARD>」), 不写「你用 4 场就晋级了 / 省下的 / 照发」这类口语。
static func gauntlet_bonus_line(saved: int, coins: int, xp: int) -> String:
	return Lang.t("提前晋级奖励：深海币 +%d、经验 +%d（闯关赛共 %d 场，未进行的 %d 场按场发放）") % [
		coins, xp, GAUNTLET_QUOTA, saved]


## 闯关赛结算屏那一句(2026-10-26 · 用户「文案你学习商业游戏的说法」, 参考 docs/plans/ref/20261026-周末文案参考.md):
##   先报战绩, 再说这一场之后的处境。关键节点换说法(荒野乱斗「再输一场，您就会被淘汰出局」/ 炉石「再赢得{0}场对战」)。
##   结束那一句不写「出局 / 失败」, 写「本周闯关赛已结束」(荒野乱斗 / 皇室战争结果页「挑战结束」)。
static func gauntlet_settle_line(w: int, l: int) -> String:
	var st: String = gauntlet_state(w, l)
	var head: String = Lang.t("闯关赛战绩 %s，") % gauntlet_label(w, l)
	if st == GAUNTLET_IN:
		return head + "已晋级周日决赛日。"
	if st == GAUNTLET_OUT:
		return head + "本周闯关赛已结束。"
	var need_w: int = GAUNTLET_WINS_IN - maxi(0, w)
	var need_l: int = GAUNTLET_LOSSES_OUT - maxi(0, l)
	if need_w == 1 and need_l == 1:
		return head + "下一场胜利即晋级决赛日，失败即淘汰。"
	if need_w == 1:
		return head + "再胜 1 场即可晋级决赛日。"
	if need_l == 1:
		return head + "再负 1 场即淘汰。"
	return head + Lang.t("再胜 %d 场晋级决赛日，再负 %d 场淘汰。") % [need_w, need_l]


## 这个战绩现在是什么状态。
## ★「6 场封顶」不是独立规则, 是**推论**: 胜<4 且 负<3 最多只能是 3-2(5 场),
##   第 6 场必定落进 4-2(晋级) 或 3-3(出局)。所以下面那条 `w+l >= QUOTA`
##   在正常对局里**到不了** —— 它是存档被改坏时的兜底, 不是主判据。
static func gauntlet_state(w: int, l: int) -> String:
	if w >= GAUNTLET_WINS_IN:
		return GAUNTLET_IN
	if l >= GAUNTLET_LOSSES_OUT:
		return GAUNTLET_OUT
	if w + l >= GAUNTLET_QUOTA:
		return GAUNTLET_OUT            # 兜底: 存档异常时也不许无限打
	return GAUNTLET_RUNNING

## 还能不能再开一局(周六的开局闸)。
static func gauntlet_can_play(w: int, l: int) -> bool:
	return gauntlet_state(w, l) == GAUNTLET_RUNNING

## 闯关配额补发几场。**只补晋级者**(原稿: 4-0 补 2 / 4-1 补 1 / 4-2 不补; x-3 出局者不补)。
## ⚠ 没打满就到收盘(比如 2-1 那一刻周六结束) ⇒ 状态不是 `IN` ⇒ 不补(U-E4, 我 2026-09-22 定)。
static func gauntlet_backfill_owed(w: int, l: int) -> int:
	if gauntlet_state(w, l) != GAUNTLET_IN:
		return 0
	return maxi(0, GAUNTLET_QUOTA - (maxi(0, w) + maxi(0, l)))

## 匹配
const QUEUE_DEGRADE_SEC := 20          # 排队降级阈值: 真人 → 快照 → 机器人
const FRESH_SNAPSHOT_SEC := 1800       # 新鲜快照时窗 30 分钟 —— ★只用于**周六闯关赛**的兜底链(U3b);
                                       #   积分赛按 D10 **不加时间窗**, 改用「按上传时刻倒序取最新」

## 周日决赛日
## (桶容量不在客户端: 原 `BUCKET_CAP_PLAYERS := 32` 全仓零读者, 2026-10-04 删。
##  真值是服务端 `server/supabase/schema.sql` 的 `finals_bucket_size(n)` —— 分桶由 pg_cron `finals_seat` 在服务端做。)
const BUCKET_SHOP_SEC := 180           # 桶内购物 3 分钟(原稿)
## ★D11 拍板: 重放节奏 3 → **4 分钟**。9457 场实测纯战斗超 3 分钟只占 0.17%、**超 4 分钟 0 场**,
##   ⇒ 放宽到 4 分钟即可全覆盖, **不必做加速播、也不给对局设硬时限**(用户原话「不用给每场设置时限的」)。
const BUCKET_REPLAY_SEC := 240
const FINALS_START_HOUR_UTC := 19      # 冠军杯赛开赛 19:00(同样是 UTC, 见 E2; 2026-10-31 用户「冠军杯赛我们直接挪到七点钟开始吧」, 原 20:00)。★= 服务端 `finals_cup_hour()`(迁移 20261101c, 门禁逐字对)
## ★冠军杯赛在服务端是 `finals_buckets` 里一个**保留组号**的单败图(方案书 `docs/plans/20261007-冠军杯赛.md` §4.2):
##   报结果 / 问对手 / 推进 / 开播 / 回放五个函数全按 (周, 组号) 工作 ⇒ 杯就是「又一个组」, 一行都不用改。
##   ★= 服务端 `finals_cup_no()`(`verify_champion_cup` 逐字对)。负数不行: `finals_view` 的 -1 = 「我那个组」。
const FINALS_CUP_BUCKET := 1000000
## 周日两段赛的名字(用户 2026-10-07「那么上午就叫小组赛啊，晚上叫冠军杯赛」)。★屏幕上只从这两个常量取。
const STAGE_GROUP := "小组赛"
const STAGE_CUP := "冠军杯赛"
## ★周日**分桶赛**几点开打(UTC) = 服务端 pg_cron `finals_seat` 的首个触发小时。
##   2026-10-04 从真库只读查到: jobid 5 `*/10 8-23 * * 0`(周日 08:00 起每 10 分钟分桶) ——
##   这条定时任务原来**只在服务端**, 仓库里一个字都没有; 已抄进 schema.sql 末尾注释。
##   ★2026-10-03 周六收盘后主菜单写「明天决赛日 · 本地 21:00 开打」(取的是上面冠军签表那个钟点),
##   晋级的人照着晚上 9 点才来, 白天的分桶赛就全错过了。
##   ★★2026-10-12 用户拍板「晚上 19 点」(英国; 原 08:00 UTC = 英国早 9 点,「9点说了有问题啊，太早了啊」)。
##   保持 UTC(E2) ⇒ 18:00 UTC: 英国夏令时 19 点、10-25 冬令时后 18 点。服务端 jobid 5 同步改成 `*/10 18-23 * * 0`
##   (迁移 server/supabase/migrations/20261012b_finals_seat_1800.sql)。冠军杯赛 20:00 UTC 不变。
const FINALS_SEAT_HOUR_UTC := 18


## 周日这一场是哪一段赛: 冠军杯赛那张(保留组号) ⇒「冠军杯赛」, 其余 ⇒「小组赛」。
## ★结算副标题 / 对阵图共用(组号来自 `finals_match` / `finals_pending_reveal` 的 bucket)。
static func finals_stage_name(bucket: int) -> String:
	return Lang.t(STAGE_CUP) if bucket == FINALS_CUP_BUCKET else Lang.t(STAGE_GROUP)


## ★★全仓唯一的时区换算点(E2/E4): 判定层永远是 UTC, 只有【说给玩家听】的时候才翻译。
##   陷阱: `get_time_zone_from_system().bias` 的单位是**分钟**不是小时。
##   把偏移加到 UTC 秒上、再用 UTC 版的 from_unix_time 格式化 = 玩家墙上的时间。
## ★2026-10-26 主菜单原来手抄了一份(`MainMenuScene._local_dict`), 并到这里(用户「根据机子的时间去显示正确时间」)。
static func local_dict(utc_ts: int) -> Dictionary:
	var bias: int = int(Time.get_time_zone_from_system().get("bias", 0))   # 分钟
	return Time.get_datetime_dict_from_unix_time(utc_ts + bias * 60)


## UTC 时刻 → 玩家本地「HH:MM」。主菜单 / 对阵图 / 结算屏 / 周末收盘卡共用。
static func local_hhmm(utc_ts: int) -> String:
	var d: Dictionary = local_dict(utc_ts)
	return "%02d:%02d" % [int(d.get("hour", 0)), int(d.get("minute", 0))]


## UTC 时刻 → 玩家本地「周六 07:00」。★星期也按本地算(UTC 周日 00:00 在东八区是周日 08:00, 在美西是周六 17:00)。
static func local_wd_hhmm(utc_ts: int) -> String:
	var d: Dictionary = local_dict(utc_ts)
	var w: int = int(d.get("weekday", 0))
	var wi: int = 7 if w == 0 else w
	return Lang.t("周%s %02d:%02d") % [Lang.t(WEEKDAY_CN[wi - 1]), int(d.get("hour", 0)), int(d.get("minute", 0))]


## 周日分组(finals_seat)第一次跑之前吗? 服务端在这之前对「报了名还没分组」的人回 too_few, 不能照字面念给玩家。
## ★多给 15 分钟: cron 是每 10 分钟一次, 开赛那一拍(FINALS_SEAT_HOUR_UTC)之后客户端还要过一个刷新周期才看得到桶。
## ★2026-10-26 周日 17:30 前仍是闯关赛阶段 ⇒ 判据改成「周日、且在分组那一拍 +15 分钟之前」, 不再问阶段
##   (问阶段的话周日上午会返回 false, 对阵图就把服务端的 too_few 照字面念出来)。
static func finals_before_seating(ts: int) -> bool:
	if iso_weekday_utc(ts) != 7:
		return false
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(ts)
	return int(d.get("hour", 0)) * 3600 + int(d.get("minute", 0)) * 60 < FINALS_SEAT_HOUR_UTC * 3600 + 15 * 60

## ─── 赛程判定(纯函数, 全部按 UTC) ────────────────────────────
## ★★E2 拍板: **赛程逻辑一律用 UTC, 时区换算只发生在显示层**。
##   两边都换算必然有一边忘 —— 那种 bug 一年只在夏令时切换那两天出现, 最难查。
## ★放在 phase2_config(纯数据/计算层)而不是主场景: 主菜单要用、A3 的配额分流要用、
##   将来服务端也要用同一套判定。抄两份必然漂(memory fb-hand-rolled-copies-drift)。

## 阶段名。★用短标识不用中文 —— 它会存进存档(GameState.week_phase)。
const PHASE_REST := "rest"          # 周一: 休赛 + 版本维护窗口
const PHASE_RANKED := "ranked"      # 周二~周五: 积分赛
const PHASE_GAUNTLET := "gauntlet"  # 周六: 闯关赛
const PHASE_FINALS := "finals"      # 周日: 决赛日

## ★★闯关赛(周六) / 决赛日(周日) / 休赛(周一) 的**玩法**上线了没有。
##
## 现在是 `false` —— 那三天只有常量和赛程条上的名字, **一行玩法都没有**。
## 而 `phase_at_utc()` 从 v0.19.417 起是真的会返回 gauntlet/finals/rest 的,
## 于是出现了一个洞(2026-09-22 查实, 见下面 `phase_uses_ranked_quota`):
##   那三天照常能开局、照常发奖、照常 `season_wins += 1`, 却**不吃积分赛配额** ——
##   一周七天里有三天是"无限场次的积分赛", 谁周末刷得多谁就上榜, 配额 24 场形同虚设。
##
## ⇒ 在玩法上线之前, 那几天**按积分赛规则走**(吃配额、赛程条上直说还没上线)。
##
## ★★2026-09-22 第二次改: 从**一个全局开关**拆成**一张按阶段的表**。
##   原来一个常量管三天。周六闯关赛(E-A)做完要翻 true, 而周日决赛日没做 ——
##   一起翻就会让**周日周一重新变成「限制全免而奖励照发」**, 那正是 v0.19.428 刚修的洞
##   (memory `fb-branch-to-an-unbuilt-mode-is-a-backdoor`)。
##   ⇒ 「上线了没有」是**每个阶段各自的事实**, 就得每个阶段各自记一格。
const PHASE_MODE_LIVE := {
	PHASE_REST: false,        # 周一休赛: 没有"休赛日玩法", 也不打算做
	PHASE_RANKED: true,       # 周二~周五积分赛: 本来就在跑
	PHASE_GAUNTLET: true,     # 周六闯关赛: E-A 已落地(2026-09-22)
	PHASE_FINALS: true,       # 周日决赛日: E-B1~B7 全落地(2026-09-25), 真客户端×真服务器验过
}

## 阶段还没上线时, 赛程条上挂哪句话。★各说各的:
##   周一是**设计上就没有玩法**(休赛), 说"开发中"是另一种谎; 周日是**真的在等开发**。
## ★★★2026-09-26 周一那句补了「算配额」三个字。
##
## 周一 00:00 UTC 正是换轮时刻(`start_new_season` 把 `ranked_used` 清 0),
## 而 `phase_uses_ranked_quota(PHASE_REST)` 返回 **true** ⇒ 周一是
## 「刚发了满额 24 场 + 照积分赛规则照常能打」的一天, 打的每一场**都算在本周那 24 场里**,
## 胜场也直接算进 `season_wins >= PROMOTE_WINS` 那条晋级硬线。
##
## 而原来屏幕上只说「休赛日 · 暂按积分赛规则」—— 一个字都没提这件事。
## 一个测试者周一兴致好打 24 场, 周二到周五点开打只会看到「本周配额 24 场已打满」,
## 而他完全不知道为什么。**说得不全和说错一样是缺陷。**
##
## ★★★2026-09-27 把「开发中 / 暂按 / 配额」三个词从屏幕上摘掉:
##   · 「玩法开发中」「暂按」是**开发备注**。玩家不需要知道我们做到哪了,
##     他要知道的只有一件事: **这天按什么规矩打**。而「暂」还顺带许了个不存在的期限。
##   · 「配额」是行政词(quota)。同一件事说成「本周场次」, 玩家不用翻译。
##   ⇒ 这里只留**陈述现状**的话。两句的后半句故意一字不差
##     (「按积分赛的规矩打」), 那是两天共同的那条信息。
const PHASE_PENDING_NOTE := {
	PHASE_REST: "休赛日不开放对战",
	PHASE_FINALS: "规则同积分赛",
}

## 这个阶段的玩法上线了没有。
## ⚠ 不认识的阶段一律按 **true**(照常走积分赛规则) —— 默认值选错方向的代价不对称:
##   选 false 等于给未知阶段开后门。
static func phase_mode_live(phase: String) -> bool:
	return bool(PHASE_MODE_LIVE.get(phase, true))

## 这个阶段的场次, 要不要吃积分赛配额?
## ★★唯一事实源: `_settle_season()` 记账与 `GameState.ranked_quota_full()` 开闸
##   **必须是同一个答案** —— 两处各写一份 `if week_phase == "ranked"`, 就是同一判据存两份,
##   必然有一处落后(memory fb-hand-rolled-copies-drift; 这个洞第一次出现正是因为这样)。
## ⚠ 空串 = 赛程还没写进存档(老档/第一次开局) ⇒ 按积分赛计, 与 A3 的口径一致。
## ★判据走上面那张表 —— 不再是一个全局开关。
## ★也不再有「常量分支 + return」的形状(`tools/const_branch_audit.py` 判过一次红, 它是对的):
##   这里的 `if` 条件带运行期入参, 不是编译期恒定的。
static func phase_uses_ranked_quota(phase: String) -> bool:
	## 玩法**已上线**且不是积分赛 ⇒ 它有自己的配额(闯关赛 6 场), 不吃积分赛那 24 场。
	## 其余一律吃 —— 含空串(老档)、积分赛本身、以及**玩法还没上线**的那几天。
	if phase != "" and phase != PHASE_RANKED and phase_mode_live(phase):
		return false
	return true

## ══════════════════════════════════════════════════════════════════════
##  周日(决赛日)按下「开始对局」说什么。`""` = 不挡。
## ══════════════════════════════════════════════════════════════════════
## ★★★为什么非有这一支不可(2026-09-27 探针实测):
##   `_battle_block_msg` 里原来**只有周六那一支**, 周日一个分支都没有;
##   而 `phase_uses_ranked_quota(FINALS)` 因为「玩法已上线就不吃积分赛配额」返回 false
##   ⇒ 周日是唯一一天**不吃配额 + 没有拦截** = **可以无限刷积分赛**。
##   七天 × 配额打满实测: 只有周日是【可打】。
##
## ★后果不是假想: 匹配是**严格同场次**的(v0.19.447「硬条件=双方总场次完全相同」)
##   ⇒ 周日刷完的人, 场次停在别人都没有的数字上, **下周开局只能配到机器人**。
##
## ★原稿证实这不是设计(§六): 「休赛动线: 积分赛未晋级 / 闯关 3 负 / **周日出局**
##   → 观赛 + 押注」, 而表演赛在 U9(2026-09-16)被用户砍掉。
##
## ★做成**纯函数**而不是在主菜单里就地 if: 这句话一周只在周日出现,
##   只写在屏幕里的话门禁只量得到「今天」那一格
##   (本仓「判据挂在星期几上」已栽过五次, v0.19.446 一轮修了四条)。
## ★★★三种人各说各的 —— 2026-09-27 探针照出**同一个玩家前后矛盾**:
##     周一~五  💀 本大轮已出局 · **但你已晋级**, 周六闯关赛见
##     周日     🏆 今天是决赛日 · **本周没晋级** · 下周一开新的一轮
##   两处「晋级」不是一回事(①拿到闯关赛资格 ②进了决赛日), 而玩家读到的就是打架。
##   ⇒ 周日按**周一那句的口径**说: 「晋级」专指拿到闯关赛资格, 进决赛日叫「打进决赛日」。
##
## `entered` = 进了决赛日(闯关赛 4 胜) / `eligible` = 拿到过闯关赛资格
static func finals_block_msg(entered: bool, eligible: bool) -> String:
	if entered:
		## 进了决赛日: 他今天**有比赛**, 只是不在这个按钮后面 —— 要指路, 不是干挡。
		return "今日决赛日，比赛在对阵图中进行。"
	if eligible:
		## 打过闯关赛但没打进 —— **不能说「没晋级」**, 周一~五刚夸过他「你已晋级」。
		return "今日决赛日。本周止步闯关赛，可观战。下一轮积分赛：下周二开始。"
	## 连闯关赛资格都没拿到。说清**下一次机会在哪**, 别让人以为坏了。
	return "今日决赛日。本周未晋级闯关赛，可观战。下一轮积分赛：下周二开始。"


## 这个阶段要不要在赛程条上挂一句"还没上线"? 返回空串 = 照常, 不用额外说明。
## ★做成纯函数(而不是在主菜单里就地 if)是为了能**七天全量测**:
##   只在主菜单里写, 门禁就只能量"今天"那一格, 一周里有四天是空检查。
static func phase_pending_note(phase: String) -> String:
	if phase_mode_live(phase):
		return ""
	## ★兜底那句与表里的同一个口径: **只说现在按什么规矩打**, 不报开发进度
	##   (见 PHASE_PENDING_NOTE 头注 2026-09-27 那段)。
	return str(PHASE_PENDING_NOTE.get(phase, "规则同积分赛"))

## ══════════════════════════════════════════════════════════════════════
##  【门禁注入点】把「现在」钉死 —— 纯静态时间缝 (2026-09-27)
## ══════════════════════════════════════════════════════════════════════
## ★为什么非有它不可: 本文件里全部赛程判定(`phase_at_utc` / `week_anchor_utc` /
##   `close_left_sec` / `can_start_match_utc`)**本来就是纯函数、入参就是 ts** —— 钉得住。
##   钉不住的是**调用点**: 它们各自就地 `Time.get_unix_time_from_system()`
##   (2026-09-27 实测: scripts/+autoload/ 共 **23 处**读系统时钟(本函数自己不算),
##   其中 **16 处**喂给赛程/周锚点判定; 而
##   `MatchmakingScene._ready():82` 与 `Backend.gauntlet_pool_find():807` 两处
##   **就在匹配路径上** —— 前者决定走哪条匹配, 后者判快照新鲜度)。
##   于是跟相位相关的匹配判据只剩两种写法, 两种都不能进棘轮:
##     ① 不写 —— 现状: 匹配侧一条相位断言都没有;
##     ② 写成"今天是星期几"的形状 —— 本地绿 / CI 偶发红。
##        本仓「判据挂在星期几上」已栽过五次(v0.19.446 一轮修了四条)。
##
## ★样式**照抄仓库里现成的三个**, 一个字都不新发明:
##     `Backend.pool_override`(static Dictionary, 空 = 不生效)
##     `Supabase._transport_for_test`(static Callable, 无效 = 不生效)
##     `MainMenuScene.clock_override_ts`(int, 0 = 真实时钟)
##   三者的共同点就是这条缝的全部约定: **默认值就是"关"** ⇒ 玩家路径一字不动;
##   是 **static** ⇒ 活过场景切换 ⇒ **用完必须还原**(漏还原会波及同进程后面的用例)。
##
## ★为什么开在 phase2_config 而不是再给某个场景加一个: 时钟只能有一份。
##   `MainMenuScene.clock_override_ts` / `.strip_now_override` /
##   `BracketMapScene._now_override` / `TeamSelectScene.lockout_now_override` /
##   `GameState.settle_*(now_override)` 已经是**六份手抄的副本**
##   (memory `fb-hand-rolled-copies-drift`), 而它们**互不相通**:
##   主菜单把时钟钉在周六, 匹配那一屏照旧读真实时间 ⇒ 端到端根本对不上。
##
## ⚠ 这条缝**只给数字, 不含任何判定** —— 上面那些纯函数照旧只认自己的入参,
##   所以它不可能改变任何一条既有行为(`now_override_ts == 0` 时 `now_utc()`
##   逐字节等价于 `int(Time.get_unix_time_from_system())`)。
## ⚠ 只认 **> 0**: unix 0 (1970-01-01) 不是任何人想钉的时刻, 而"0 = 关"是上面三个先例的口径。
static var now_override_ts: int = 0


## 量「过了多久」用的钟(收包时刻与此刻必须读同一个)。产品里 now_override_ts 恒 0 ⇒ 就是系统时间。
## ★2026-10-12 周日统一结算实跑抓到: 收包时刻原来读系统时间、此刻读钉住的钟 ⇒ 钉钟时两者差出几天,
##   「购物还剩多久」永远算不对(模拟号时钟偏移时一场都开不了打)。不含服务器偏移与时间穿越 —— 那两层只管「现在几点」。
static func delta_clock() -> int:
	return now_override_ts if now_override_ts > 0 else int(Time.get_unix_time_from_system())

## 「现在」的 unix 秒(UTC)。优先级: `now_override_ts`(门禁钉死) > 开发包时间穿越 > 本机时钟 + 服务器偏移。
## ★三者都没有(没钉、没穿越、从没连上过服务器)时**逐字节等价**于 `int(Time.get_unix_time_from_system())`。
static func now_utc() -> int:
	if now_override_ts > 0:
		return now_override_ts
	var real: int = int(Time.get_unix_time_from_system())
	var tr: int = _travel_offset(real)
	if tr != 0:
		return real + tr
	return real + server_offset() + beta_clock_offset()

## ══════════════════════════════════════════════════════════════════════
##  【服务器时钟偏移】周赛程跟服务器时间走, 不信手机时钟 (2026-10-05, 方案书 20260916 §8 E1 / Q2 选 b)
## ══════════════════════════════════════════════════════════════════════
## 原来: 滚周 / 周六周日开门全看本机钟 ⇒ 把手机时间往后拨就能提前进周六、换周。
## 现在: `now_utc()` = 本机时钟 + 偏移; 偏移 = 服务器时刻 − 收包那一刻的本机时刻,
##   每次**真收到**服务器回包(HTTP `Date` 头, 见 `SupabaseNet._http`)就记一次, 并落盘。
##   · 没网 ⇒ 用上次落盘的偏移(改了手机钟照样被纠正回来)
##   · 从没连上过 ⇒ 偏移 0 = 本机时钟(与原来逐字节相同)
## ★只存**偏移**不存时刻: 本机钟照常走, 倒计时照常走; 改本机钟只改「本机钟」那一项, 偏移不变
##   ⇒ 改钟之后到下一次联网之间, 纠正后的时间**就是错的** —— 这正是要的: 改钟不生效。
##   ⚠ 反过来: 玩家改完钟**从此再不联网**, 用的是改钟之前测的偏移 ⇒ 时间被拨歪(那是他自己拨的)。
##   而他一联网第一包就重新测准。
## ★±`SERVER_OFFSET_DEADBAND` 秒内当 0: `Date` 头只有秒级精度 + 往返延迟, 钟准的手机不该被抖 ±1 秒。
const SERVER_CLOCK_PATH := "user://server_clock.cfg"
const SERVER_OFFSET_DEADBAND := 2
## 当前偏移(秒, 服务器 − 本机)。
static var server_offset_sec: int = 0
## 有没有测到过(本进程或落盘)。false ⇒ 从没连上过。
static var server_offset_known: bool = false
static var _server_clock_loaded: bool = false

static func server_offset() -> int:
	if not _server_clock_loaded:
		_server_clock_loaded = true
		var cf := ConfigFile.new()
		if cf.load(SERVER_CLOCK_PATH) == OK:
			server_offset_sec = int(cf.get_value("clock", "offset", 0))
			server_offset_known = true
	return server_offset_sec

## 收到一次服务器时刻 `srv_ts`(unix 秒) 时本机是 `device_ts` ⇒ 记偏移。变了才落盘。
static func note_server_time(srv_ts: int, device_ts: int) -> void:
	if srv_ts <= 0 or device_ts <= 0:
		return
	## ★在「偏移没变就返回」之前置位: 没变也是一次核对(见 `clock_confirmed()`)。
	var first: bool = not server_time_heard
	server_time_heard = true
	var off: int = srv_ts - device_ts
	if absi(off) <= SERVER_OFFSET_DEADBAND:
		off = 0
	server_offset()
	if server_offset_known and off == server_offset_sec:
		if first:
			_notify_clock()
		return
	server_offset_sec = off
	server_offset_known = true
	var cf := ConfigFile.new()
	cf.set_value("clock", "offset", off)
	cf.set_value("clock", "measured_at", srv_ts)
	cf.save(SERVER_CLOCK_PATH)
	_notify_clock()

## ══════════════════════════════════════════════════════════════════════
##  【内测服的服务端假时间】(2026-10-21 · 方案书 docs/plans/20261020-内测服.md §2.3)
## ══════════════════════════════════════════════════════════════════════
## 内测服的服务端有一条时钟缝 `app_now() = now() + 偏移`(schema 20261021), 偏移由 tools/beta_ops.py 设,
##   镜像到 `service_status.clock_offset_sec`。客户端问服务状态时顺手带回来, 叠到 `now_utc()` 上
##   ⇒ 所有内测服客户端与服务端看到同一个假时间(赛程条 / 倒计时 / 周六开门 / 周号), 不再各穿各的。
## ★只有内测服包叠(`server_env.gd` `is_beta()`: 构建特性 beta_server / debug 进程 TURTLE_SERVER=beta)。
##   正式包即使服务端误回一个非 0 值也**不叠**(读的时候判, 不是存的时候判)。不落盘: 每次启动重新问。
const _SE := preload("res://scripts/net/server_env.gd")
static var beta_clock_offset_sec: int = 0

static func beta_clock_offset() -> int:
	if beta_clock_offset_sec == 0 or not _SE.is_beta():
		return 0
	return beta_clock_offset_sec

## 服务状态回包里带回的偏移(`SupabaseNet.apply_status_response` 调)。
static func note_server_clock_offset(off: int) -> void:
	var changed: bool = not beta_clock_heard or off != beta_clock_offset_sec
	beta_clock_offset_sec = off
	beta_clock_heard = true
	## 正式包不叠这个偏移(`beta_clock_offset()` 恒 0) ⇒ 对它来说钟没变, 不叫。
	if changed and _SE.is_beta():
		_notify_clock()

## ══════════════════════════════════════════════════════════════════════
##  【本进程里时钟核对过没有】(2026-10-22 · 内测服整周彩排抓到的开机清档)
## ══════════════════════════════════════════════════════════════════════
## 开机那一次 `GameState.ensure_season()` 是**同步**跑在 `_ready` 里的, 比任何网络请求都早
##   (探针 tests/probes/_probe_boot_season_clock.gd: 那一刻 asked=0, 内测服偏移 0; 337ms 后偏移才到)。
##   于是它只能用「本机钟 + 上次落盘的 Date 头偏移」, 而这两样都可能是旧的:
##   · 内测服: 假时间偏移**不落盘**, 开机那一刻恒 0 ⇒ 存档在假周(10-26)、本机钟在真周(10-19)
##     ⇒ 判成「跨周」⇒ 21 个模拟号整周战绩被清(season_id 2→3); 偏移一到再判又是「跨周」, 再清一次。
##   · 正式服: 手机钟在两次联网之间被往回拨过(落盘的偏移是旧的)⇒ 同一条路径同样清档。
## ★两个标记只在内存, 每次启动从 false 起: 「上次核对过」不等于「这次的钟是对的」。
##   置位点就是两条偏移的唯一入口(`note_server_time` / `note_server_clock_offset`)。
static var server_time_heard: bool = false
static var beta_clock_heard: bool = false

## 「现在」这个读数在本进程里被服务器核对过没有。
##   · `now_override_ts` 钉住 ⇒ 算核对过(门禁钉钟 = 调用方说了算, 行为与原来逐字节相同)
##   · 正式包: 本进程收到过一次带 `Date` 头的回包
##   · 内测服包: 再加上收到过一次服务状态行(假时间偏移随它来)
## ★只有「钟比存档早一周以上」(往回滚) 才看它 —— 见 `GameState.is_season_expired()`。往前滚照旧不等。
static func clock_confirmed() -> bool:
	if now_override_ts > 0:
		return true
	if not server_time_heard:
		return false
	return beta_clock_heard or not _SE.is_beta()

## 钟被核对 / 偏移变了的时候叫谁(GameState._ready 注册 `_on_clock_confirmed`; 空 = 谁也不叫)。
## ★为什么非叫不可: 开机那一次 ensure_season 用旧钟判过之后, 偏移到了**没有任何人再判一次** ——
##   下一次判要等打完一场。而周六能不能进闯关赛看的是 `promoted`, 它只在 ensure_season 里惰性算
##   (`settle_ranked_close`): 开机时钟在周四 ⇒ 没算; 偏移一到变成周六 ⇒ 没人算 ⇒ 11 胜的号被挡在门外,
##   挡住了又打不了那一场 ⇒ 永远等不到「下一次」。
## ★叫的时机只有两个(其余时候一个字不多): 本进程第一次核对上 / 偏移真的变了。正式服钟准的手机 =
##   开机后叫一次, 那一次 ensure_season 是幂等的(verify_save_sync ③ 守着)。
## ★deferred: 偏移是在 HTTP 回调里记的, 不在回调栈里改存档。
static var clock_listener: Callable = Callable()

static func _notify_clock() -> void:
	if clock_listener.is_valid():
		clock_listener.call_deferred()

## 主菜单「内测服」角标的字。不是内测服 ⇒ ""(角标不建); 服务端在假时间上 ⇒ 带上「服务端时间 周X hh:mm UTC」。
static func beta_badge_text() -> String:
	if not _SE.is_beta():
		return ""
	if beta_clock_offset() == 0:
		return _SE.BADGE_TEXT
	var ts: int = now_utc()
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(ts)
	return Lang.t("%s · 服务端时间 周%s %02d:%02d UTC") % [_SE.BADGE_TEXT, WEEKDAY_CN[iso_weekday_utc(ts) - 1],
		int(d.get("hour", 0)), int(d.get("minute", 0))]

## 门禁用: 清掉内存与落盘(回到「从没连上过」)。
static func server_clock_reset() -> void:
	server_offset_sec = 0
	server_offset_known = false
	_server_clock_loaded = true
	server_time_heard = false
	beta_clock_heard = false
	if FileAccess.file_exists(SERVER_CLOCK_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SERVER_CLOCK_PATH))

## 门禁用: 下一次读时从盘上重新载入(模拟重开游戏)。
static func server_clock_forget_memory() -> void:
	server_offset_sec = 0
	server_offset_known = false
	_server_clock_loaded = false
	server_time_heard = false
	beta_clock_heard = false

const _HTTP_MONTHS := {"jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
	"jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12}

## HTTP `Date` 头(`Mon, 05 Oct 2026 08:19:12 GMT`, RFC 7231 IMF-fixdate) → unix 秒。解析不了 ⇒ -1。
static func parse_http_date(v: String) -> int:
	var re := RegEx.create_from_string("(\\d{1,2}) ([A-Za-z]{3}) (\\d{4}) (\\d{2}):(\\d{2}):(\\d{2}) GMT")
	var m := re.search(v)
	if m == null:
		return -1
	var mon: String = m.get_string(2).to_lower()
	if not _HTTP_MONTHS.has(mon):
		return -1
	return int(Time.get_unix_time_from_datetime_dict({
		"year": int(m.get_string(3)), "month": int(_HTTP_MONTHS[mon]), "day": int(m.get_string(1)),
		"hour": int(m.get_string(4)), "minute": int(m.get_string(5)), "second": int(m.get_string(6))}))

## 响应头数组里找 `Date:` → unix 秒; 没有 ⇒ -1。
static func server_ts_from_headers(headers: PackedStringArray) -> int:
	for h in headers:
		if h.to_lower().begins_with("date:"):
			return parse_http_date(h.substr(5).strip_edges())
	return -1

## ══════════════════════════════════════════════════════════════════════
##  【开发包时间穿越】测赛程不用等日子 (2026-10-04)
## ══════════════════════════════════════════════════════════════════════
## 用户 2026-10-04:「由于现在我们规定好了每周的哪些天是哪些比赛, 那测试的话我们只能等到
##   对应日期, 还是我们有什么更好的办法」。方案书 docs/plans/20261004-时间穿越测试.md。
##
## ★与 `now_override_ts` 的区别: 那个是**冻住**(门禁用, 时间不走); 这个是
##   「假起点 + 真实流逝」—— 存的是一个**偏移**, 时钟照常往前走(倒计时会走、收盘会到点)。
## ★两个入口, 落到同一个偏移上:
##   · 环境变量 `TURTLE_FAKE_NOW`(桌面): `2026-10-10T15:00Z` 或 `sat 15:00`(本周那天的 UTC 时刻)。
##     **只在第一次读时钟时读一次** —— 之后被「恢复真实时间」清掉就不会再从环境变量冒回来。
##   · 设置页「测试时间」(手机/桌面都能用): `travel_to_weekday()` / `travel_reset()`。
## ★★正式包绝不生效: 判据 `time_travel_allowed()` 复用项目现成的「是不是正式包」口径 ——
##   `OS.is_debug_build()`(release 导出模板下为 false)+ `SHIP` 环境变量强制按正式包语义
##   (同 `RealtimeBattle3DScene._review_demo()`)。**每次读时钟都判一次**, 不是只在设偏移时判。
##   ⚠ 不认 `DEVTOOLS`: 那个能让 release 包里出现调试场按钮, 而改时钟比进调试场危险得多
##     (它会让客户端往服务器报假时刻 —— 见方案书「已知风险」)。
## ⚠ 只改客户端。服务端的分组/推进(p_week、pg_cron)照真实时间走 —— 测那部分要在内测服手动触发。
const TRAVEL_ENV := "TURTLE_FAKE_NOW"
## 当前穿越偏移(秒, 假时刻 − 真实时刻)。0 = 没穿越。
static var travel_offset_sec: int = 0
## 环境变量读过没有(只读一次, 见上)。
static var _travel_env_read: bool = false

## 中文星期(ISO 1~7 → 下标 0~6)。主菜单赛程条与穿越角标共用这一份。
const WEEKDAY_CN := ["一", "二", "三", "四", "五", "六", "日"]
## 简写里认的星期几(英文三字母 / 中文「周X」)。
const _TRAVEL_WD := {
	"mon": 1, "tue": 2, "wed": 3, "thu": 4, "fri": 5, "sat": 6, "sun": 7,
	"周一": 1, "周二": 2, "周三": 3, "周四": 4, "周五": 5, "周六": 6, "周日": 7,
}

## 这个包允许时间穿越吗。★正式包(release 导出) / `SHIP` 环境变量 ⇒ 恒 false。
static func time_travel_allowed() -> bool:
	return OS.is_debug_build() and not OS.has_environment("SHIP")

static func _travel_offset(real: int) -> int:
	if not time_travel_allowed():
		return 0
	if not _travel_env_read:
		_travel_env_read = true
		var raw: String = OS.get_environment(TRAVEL_ENV).strip_edges()
		if raw != "":
			var ts: int = parse_fake_now(raw, real)
			if ts <= 0:
				push_warning("[Phase2Config] %s=%s 解析失败(要 2026-10-10T15:00Z 或 sat 15:00), 按真实时间走" % [TRAVEL_ENV, raw])
			elif _travel_accept(ts, real, "%s=%s" % [TRAVEL_ENV, raw]):
				travel_offset_sec = ts - real
				print("[Phase2Config] 时间穿越: %s=%s ⇒ %s" % [TRAVEL_ENV, raw, travel_label(ts)])
	## ★假时间随真实流逝走出了本周(例: 周一真实时间穿到周日 23:50, 十分钟后) ⇒ 自动回到真实时间。
	##   不让它滚进下一周 —— 理由同 `_travel_accept`。
	if travel_offset_sec != 0 and week_anchor_utc(real + travel_offset_sec) != week_anchor_utc(real):
		push_warning("[Phase2Config] 测试时间走出了本周, 自动回到真实时间")
		travel_offset_sec = 0
	return travel_offset_sec

## ★★不许穿出**本周**(真实时间所在的 UTC 周一 00:00 ~ 下周一 00:00)。2026-10-04 主会话出于安全定的
##   (用户可推翻): 跨周 ⇒ `ensure_season()` 滚一轮清掉本地命/币/阵容, 回到真实时间又滚一轮;
##   而且客户端会拿**假周号**去问服务器。简写(`sat 15:00`)天然落在本周; 这条挡的是 ISO 全日期写法。
static func _travel_accept(ts: int, real: int, what: String) -> bool:
	if week_anchor_utc(ts) == week_anchor_utc(real):
		return true
	push_warning("[Phase2Config] %s 不在本周(UTC 周一 00:00 起), 拒绝穿越 —— 只许在本周内穿越" % what)
	return false

## 现在是不是假时间(开发包里穿越了)。正式包恒 false。
static func travel_active() -> bool:
	return _travel_offset(int(Time.get_unix_time_from_system())) != 0

## 本周(真实时间所在那一周)第 wd 天(ISO 1~7)的 UTC h:m。
static func week_day_at(real: int, wd: int, h: int, m: int) -> int:
	return week_anchor_utc(real) + (wd - 1) * 86400 + h * 3600 + m * 60

## 把 `TURTLE_FAKE_NOW` 的写法解析成 unix 秒(UTC)。解析不了返回 -1。
##   · `2026-10-10T15:00Z` / `2026-10-10 15:00` / 带秒 `...15:00:30Z`
##   · `sat 15:00` / `周六 15:00` = **本周**(按真实时间 `real` 所在那一周)那天的 UTC 时刻
static func parse_fake_now(raw: String, real: int) -> int:
	var s: String = raw.strip_edges()
	var iso := RegEx.create_from_string("^(\\d{4})-(\\d{1,2})-(\\d{1,2})[T ](\\d{1,2}):(\\d{2})(?::(\\d{2}))?Z?$")
	var mm := iso.search(s)
	if mm != null:
		var h: int = int(mm.get_string(4))
		var mi: int = int(mm.get_string(5))
		var se: int = int(mm.get_string(6)) if mm.get_string(6) != "" else 0
		if h > 23 or mi > 59 or se > 59:
			return -1
		return int(Time.get_unix_time_from_datetime_dict({
			"year": int(mm.get_string(1)), "month": int(mm.get_string(2)), "day": int(mm.get_string(3)),
			"hour": h, "minute": mi, "second": se}))
	var short := RegEx.create_from_string("^(\\S+)\\s+(\\d{1,2}):(\\d{2})$")
	var ms := short.search(s)
	if ms != null:
		var key: String = ms.get_string(1).to_lower()
		var h2: int = int(ms.get_string(2))
		var m2: int = int(ms.get_string(3))
		if not _TRAVEL_WD.has(key) or h2 > 23 or m2 > 59:
			return -1
		return week_day_at(real, int(_TRAVEL_WD[key]), h2, m2)
	return -1

## 穿越到 `ts`(unix 秒, UTC), 之后从那一刻起照真实流逝往前走。正式包里什么都不做, 返回 false。
static func travel_to(ts: int) -> bool:
	if not time_travel_allowed() or ts <= 0:
		return false
	if not _travel_accept(ts, int(Time.get_unix_time_from_system()), travel_label(ts)):
		return false
	_travel_env_read = true
	travel_offset_sec = ts - int(Time.get_unix_time_from_system())
	return true

## 设置页那一屏用的: 穿越到本周第 wd 天的 UTC h:m。
static func travel_to_weekday(wd: int, h: int, m: int) -> bool:
	return travel_to(week_day_at(int(Time.get_unix_time_from_system()), wd, h, m))

## 「恢复真实时间」。★同时把环境变量标成读过 —— 否则清完下一次读时钟它又冒回来。
static func travel_reset() -> void:
	_travel_env_read = true
	travel_offset_sec = 0

## 「测试时间 周六 15:00 UTC」—— 主菜单角标与设置页共用。
static func travel_label(ts: int) -> String:
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(ts)
	return Lang.t("测试时间 周%s %02d:%02d UTC") % [WEEKDAY_CN[iso_weekday_utc(ts) - 1],
		int(d.get("hour", 0)), int(d.get("minute", 0))]

## 主菜单角标要显示的字: 没穿越 ⇒ ""(角标不建)。
## ★「不联网」: 测试时间里所有**写**服务器的请求都在 `SupabaseNet._http` 出口被拦下(读照常)。
static func travel_badge_text() -> String:
	if not travel_active():
		return ""
	## 内测服包穿越时写请求照发(supabase.gd `travel_blocks`) ⇒ 不挂「不联网」。
	return travel_label(now_utc()) + ("" if _SE.is_beta() else TRAVEL_OFFLINE_SUFFIX)

## 角标尾巴。门禁按它断言, 两边不各写一份。
const TRAVEL_OFFLINE_SUFFIX := " · 不联网"

## unix 秒 → 星期几(1=周一 … 7=周日, ISO 口径)。
## ★Godot 的 `get_datetime_dict_from_unix_time` 返回的 `weekday` 是 0=周日,
##   与原稿的「周一~周日」口径差一位 —— 转成 ISO 免得每个调用点各转一次。
static func iso_weekday_utc(ts: int) -> int:
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(ts)
	var w: int = int(d.get("weekday", 0))     # 0=Sunday
	return 7 if w == 0 else w

## unix 秒 → 它所在**自然周的锚点**(该周 UTC 周一 00:00:00 的 unix 秒)。
## ★★这是「一大轮」的定义本身 —— 赛季不再按"开赛后满 N 秒"滚, 而是
##   **锚点一变就是新的一周**。好处是它与 `phase_at_utc()` 的星期几判定天生同步:
##   同一个 `Time.get_unix_time_from_system()` 算出来的锚点和星期几不可能对不上。
## ★一周整 7×86400 秒 —— UTC 没有夏令时(E2 拍板时区写死 UTC 的另一个红利:
##   跟着英国时间走的话, 3 月底那一周只有 6×24+23 小时, 这个函数就得处理特例)。
static func week_anchor_utc(ts: int) -> int:
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(ts)
	var secs_today: int = int(d.get("hour", 0)) * 3600 + int(d.get("minute", 0)) * 60 + int(d.get("second", 0))
	return ts - secs_today - (iso_weekday_utc(ts) - 1) * 86400

## 这一刻属于哪个阶段(UTC)。
## ★★2026-10-26 起**周日按时刻切**: 闯关赛收盘(周日 17:30)之前仍是闯关赛, 之后才是决赛日。
##   原来只看星期几 ⇒ 周日开的闯关局会被打上 `finals` 戳、走决赛结算(不记战绩 / 不传快照 / 不报名决赛)。
##   其余日子仍只看星期几 —— 积分赛周五 23:00 收盘后到午夜, 是 E3「封盘」管(`can_start_match_utc`)。
## ⚠ 「赛程条按天铺字」要的是**这一天叫什么**, 用 `phase_of_weekday()`, 别用这个。
static func phase_at_utc(ts: int) -> String:
	var wd := iso_weekday_utc(ts)
	if wd == GAUNTLET_CLOSE_WD and ts < gauntlet_close_ts(week_anchor_utc(ts)):
		return PHASE_GAUNTLET
	return phase_of_weekday(wd)

## 星期几(ISO 1~7) → 阶段。主菜单的「本周赛程条」要按天铺开, 不能只问"现在是哪个阶段";
## ★抽成一个函数是为了让**赛程表与实时判定共用同一份映射** —— 两份必然会漂。
static func phase_of_weekday(wd: int) -> String:
	match wd:
		1: return PHASE_REST
		6: return PHASE_GAUNTLET
		7: return PHASE_FINALS
		_: return PHASE_RANKED

## 阶段 → 玩家看到的名字。放这里(而不是各 UI 自己写一份)理由同上。
const PHASE_LABEL := {
	PHASE_REST: "休赛",
	PHASE_RANKED: "积分赛",
	PHASE_GAUNTLET: "闯关赛",
	PHASE_FINALS: "决赛日",
}

## 收盘日(ISO 星期几)。★抽成常量是因为**有两个地方要用同一个答案**:
##   `close_left_sec()`(从"现在"往前看还剩几秒) 与 `ranked_close_ts()`(从周锚点算出绝对时刻)。
##   就地各写一个 5, 就是"同一个数存两份"(memory `fb-hand-rolled-copies-drift`)。
const RANKED_CLOSE_WD := 5             # 积分赛: 周五 23:00 收盘
const GAUNTLET_CLOSE_WD := 7           # 闯关赛: 周日 17:30 收盘(GAUNTLET_CLOSE_MIN_UTC; 2026-10-26 起, 原为周六 23:00)

## 本周【积分赛收盘】的绝对 unix 时刻(UTC 周五 23:00)。入参是**该周的锚点**(周一 00:00)。
## ★为什么要这个而不是复用 `close_left_sec`: 那个问的是"从现在还剩几秒"，
##   收盘之后它就变成负数、而且在周日会返回 -1(决赛日没有收盘概念) ——
##   拿它判"收盘过了没有"会在周六周日给出错的答案。这里要的是**一个固定的时间点**。
static func ranked_close_ts(week_anchor: int) -> int:
	return week_anchor + (RANKED_CLOSE_WD - 1) * 86400 + WEEK_CLOSE_HOUR_UTC * 3600

## 本周【闯关赛收盘】的绝对 unix 时刻(UTC 周日 17:30; 2026-10-26 前是周六 23:00)。理由同上一个函数。
## ★两个函数不合并成"传星期几进来" —— 调用点写 `close_ts(7)` 就把 `GAUNTLET_CLOSE_WD` 这个名字丢了。
static func gauntlet_close_ts(week_anchor: int) -> int:
	return week_anchor + (GAUNTLET_CLOSE_WD - 1) * 86400 + GAUNTLET_CLOSE_MIN_UTC * 60

## 本周周日【分组开赛】的绝对 unix 时刻(UTC, `FINALS_SEAT_HOUR_UTC`)。
## ★2026-10-26 闯关赛延到周日 17:30 之后, 「明天/下一阶段那天的 18:00」这种推法会在周日上午推到周一(实测「距小组赛开始 1 天 6 小时」);
##   分组那一刻是本周固定的一个点, 直接从周锚点算。
static func finals_seat_ts(week_anchor: int) -> int:
	return week_anchor + 6 * 86400 + FINALS_SEAT_HOUR_UTC * 3600

## 这个阶段在本周的起止时刻 [开始, 结束)(UTC)。赛程条判「今天 / 已过 / 未来」用它, 不再按星期几区间判 ——
##   周日一天被闯关赛与决赛日分成两段(17:30 收盘), 星期几回答不了。
static func phase_window_utc(ph: String, week_anchor: int) -> Vector2i:
	match ph:
		PHASE_REST:
			return Vector2i(week_anchor, week_anchor + 86400)
		PHASE_RANKED:
			return Vector2i(week_anchor + 86400, week_anchor + 5 * 86400)
		PHASE_GAUNTLET:
			return Vector2i(week_anchor + 5 * 86400, gauntlet_close_ts(week_anchor))
		PHASE_FINALS:
			return Vector2i(gauntlet_close_ts(week_anchor), week_anchor + 7 * 86400)
	return Vector2i(0, 0)

## 周末那几页(周六赛况板 / 周日对阵图含冠军杯赛 / 它们的回放)在 `ts` 这一刻该展示哪一周(周锚点)。
## 用户 2026-10-19:「周六，周日的对战情况能也一直保留到周一」「现在玩家都看不到周六，周日的赛况」。
## ★周一(休赛) = 上周(刚结束的那个周末); 周二起 = 本周。
##   原来三处都拿 `week_anchor_utc(now)` 去问 ⇒ 周一 00:00 一过就问新一周 ⇒ 全是空的
##   (2026-10-19 生产实测: 新周 1792368000 一行都没有, 上周 1791763200 有闯关 206 行 / 决赛 26 行 / 7 个组)。
## ★服务端本来就留到周二 00:00 UTC(`purge_old_matches` cron '0 0 * * 2'), 不需要改服务端。
## ★与 `LeaderboardScene.board_week` 同一个口径(周一看上周)。
static func weekend_view_week(ts: int) -> int:
	var a: int = week_anchor_utc(ts)
	return a - 7 * 86400 if phase_at_utc(ts) == PHASE_REST else a

## 此刻展示的是不是**已经过去**的那个周末(= 周一)。是 ⇒ 只能看: 不记进度、不问对手、不发直播请求。
static func weekend_view_is_past(ts: int) -> bool:
	return weekend_view_week(ts) != week_anchor_utc(ts)

## 距本阶段收盘还有几秒(UTC)。没有收盘概念的阶段返回 -1。
## 积分赛周五 23:00、闯关赛周日 17:30 —— 直接拿**本周收盘的绝对时刻**减现在(与 `ranked_close_ts` /
##   `gauntlet_close_ts` 同一个答案), 不再自己按星期几推(两套算法 = 同一判据存两份)。
## ★积分赛收盘后到周五午夜仍是积分赛阶段 ⇒ 这里是负数 ⇒ `can_start_match_utc` 封盘; 闯关赛收盘那一刻阶段就翻成决赛日。
static func close_left_sec(ts: int) -> int:
	var ph := phase_at_utc(ts)
	var a := week_anchor_utc(ts)
	if ph == PHASE_RANKED:
		return ranked_close_ts(a) - ts
	if ph == PHASE_GAUNTLET:
		return gauntlet_close_ts(a) - ts
	return -1           # 周一休赛 / 决赛日没有"收盘"

## 现在还能不能开新局? ★★E3: 收盘前 CLOSE_LOCKOUT_SEC 内封盘。
## ⚠ 调用点必须是**点「开打」那一刻**, 不是点匹配 —— 摆位不限时, 设在匹配就盖不住。
## ★2026-10-11 全项目通读(赛制第 1 条): 原来 `left < 0 ⇒ true`(把「负数」当成「这个阶段没有收盘」),
##   而收盘之后 close_left_sec 也是负数 ⇒ 周五/周六 23:00:01~23:59:59 又能开新局。
##   原稿 §二/§三「23:00 收盘/截止」⇒ 有收盘概念的阶段, 收盘后到当天结束一律不能开。
static func can_start_match_utc(ts: int) -> bool:
	var ph := phase_at_utc(ts)
	if ph != PHASE_RANKED and ph != PHASE_GAUNTLET:
		return true                      # 休赛 / 决赛日没有收盘概念
	return close_left_sec(ts) > CLOSE_LOCKOUT_SEC

# ─── 商店 ───────────────────────────────────────────────────
const SMALL_SHOP_SLOTS := 10      # 小商店格数 (V2 §五: 一次展示10个, 用户 2026-06-25)
const SMALL_SHOP_EVERY_ROUNDS := 4  # 每 4 大回合开一次小商店
const SHOP_REFRESH_STEP := 0      # 0 = 不递增 (用户 2026-06-25: 刷新一直是 2 费)

# ─── 卖出退币 ──────────────────────────────────
## 卖价 = 费 × 星 × SELL_RATE, 向下取整, **至少 SELL_FLOOR**。
## ★★地板价的由来(2026-09-29 真机实测): 原式 `floor(cost * star * 0.8)` 在 1费1★ 上得 **0**
##   —— 96 件里 23 件是 1 费(全部可卖); 另有 1 件 0 费 —— p2eq_095 圣光护盾是羁绊赠品,
##   而 1 费正是出货率最高那一档 ⇒ 玩家点「卖出 +0」、东西从背包消失、币一分不涨。
##   卖出路径开头就早退, 它根本进不了交易。
##   那不是「便宜」是 **白没**: 一次点击、不可撤销、还没有确认框。
## ★为什么是【地板价】而不是改系数 / 四舍五入:
##   · 四舍五入: round(2×0.8)=2 ⇒ 2 费件变成**全额退款**, 买错没有代价;
##     3/4/5 费四舍五入与向下取整同值 ⇒ 它只为了修 1 费, 却顺手改了 2 费的经济。
##   · 抬系数: 一刀改全部 96 件的回收率, 为 23 件的取整误差动整套经济, 代价不成比例。
##   · 地板价 1: **只有 1费1★ 这一格从 0 变 1**, 其余 96×3 格一个数没动(门禁逐格核过)。
##     回收率 1/1 = 100% 也不构成套利: 买 1 费花 1 币 / 卖回 1 币, 最好情形是**打平**,
##     而换一批还要 2 币; 私人池那边买扣 1 张 / 卖退 1 张, 守恒也没破。
const SELL_RATE := 0.8
const SELL_FLOOR := 1

## 卖出退回的深海币。★单一事实源 —— 屏幕上写的价、真正进账的数只能从这里取。
static func sell_value(cost: int, star: int) -> int:
	return maxi(SELL_FLOOR, int(floor(float(maxi(1, cost) * maxi(1, star)) * SELL_RATE)))

# ─── 备战席 (背包栏) ─────────────────────────────────────────
const BENCH_CAP := 10             # 备战席容量

# ─── 局内等级 (TFT风, 用户 2026-06-12) ──────────────────────
## 每局重置的玩家等级 1-10; 绑定 ①龟蛋HP(=egg_hp(等级)) ②商店费用概率档(=SHOP_COST_ODDS[等级]) ③补位小将等级.
const MAX_LEVEL := 10
const PASSIVE_XP := 2            # 每大回合被动 XP (1:1 云顶: +2/回合)
const BUY_XP_AMOUNT := 4         # 买一次经验得的 XP (1:1 云顶: 4币=4XP)
const BUY_XP_COST := 4           # 买经验花的深海币 (1:1 云顶: 4币=4XP)
## 升到下一级所需XP (索引0=1→2 ... 8=9→10). 满级10不再升. 1:1 云顶TFT 升级曲线 (用户 2026-06-23 "抄云顶";
##   2/6/10/20/36/48/76/84 = TFT 经典各级升级XP; lv9→10 各赛季有别, 取估值 94).
const LEVEL_XP_THRESHOLDS := [2, 6, 10, 20, 36, 48, 76, 84, 94]

# ═══ 装备容量：统一规则 (用户 2026-07-27 拍板) ═══════════════════════
## 「单只统领或小将的上限固定为3, 根据赛季等级1..10, 六只单位一共能装备的数量为
##   0,2,4,6,8,10,12,14,16,18」
##
## ★取代原来【两把尺子】—— 它们从未对齐, 分歧一直没人发现, 因为两条路各管各的:
##   · 玩家侧走 equip_slots_for_level(赛季等级) → 每只 1~5 槽 (背包界面真正拦的是它)
##   · 快照/bot 侧走 equip_slots_for_battles(总战斗数) → 每只 0~4 槽 (只有 make_bot 和门禁在用)
##   于是: 玩家最多 5 槽/只而对手最多 4 槽/只; 玩家第一场就有 1 槽而对手 0 槽。
##   更讽刺的是 equip_slots_for_battles 的注释写着"V2 装备槽(设计§五)"—— 设计意图是按战斗数,
##   实装却走了按等级。2026-07-27 队列模拟撞出来: 机器人(真玩家规则)在档1 装了 2 件, 被门禁
##   (战斗数规则)判违规 —— 数据没错, 是断言的前提错了。
##
## 新规则两条约束, 完全自由分配(用户: 可以 3+3+3 堆满三个统领, 剩下的给小将):
##   ① 单只单位(统领或小将) ≤ UNIT_EQUIP_CAP
##   ② 全队 TEAM_UNITS 只【合计】 ≤ team_equip_cap(赛季等级)
## Lv10 的 18 = 6×3 正好把所有人塞满, 不多不少;
## Lv1 = 0 件 → 「人生第一把没装备」从特例变成规则的自然推论。
const UNIT_EQUIP_CAP := 3          # 单只统领/小将的装备上限 (固定, 不随等级变)
const TEAM_UNITS := 6              # 全队单位数 = 3 统领 + 3 小将 (每路 3 格 × 2 路)

## 全队合计装备上限 = (赛季等级-1) × 2 → Lv1..Lv10 = 0,2,4,6,8,10,12,14,16,18
static func team_equip_cap(level: int) -> int:
	return maxi(0, (clampi(level, 1, MAX_LEVEL) - 1) * 2)

## ══════════════════════════════════════════════════════════════════════
## bot 的**赛季等级**(= 它的装备预算, 见 `Backend.make_bot`)。索引 = 等级-1,
## 值 = 到这个等级至少要打过多少场。
##
## ★★★这不是「9 档」的马甲, 两者问的是**不同的问题**:
##   · 9 档问「跟谁打」—— 已按 D5 彻底删除, 匹配只认同场次。
##   · 这张表问「bot 该多强」—— bot 必须有个强度, 而强度得跟进度挂钩。
##
## ★★曲线是**量出来的, 不是我拍的**: 拿 `data/ghost_seed.json` 里 396 条真人队列
##   快照(0~35 场次, 每格 12 支), 按场次统计【全队装备件数中位】, 再反解
##   `team_equip_cap` 得到等级。实测拟合(2026-09-26):
##     36 个场次里 **33 个完全命中**, 另 3 个(场次 4 / 17 / 21)差 1 件。
##   ⇒ `tools/bot_level_fit_audit.py` 每次门禁重新量一遍, 表一漂就红
##     (memory fb-hand-rolled-copies-drift: 手抄的副本必然落后, 所以给它配个读者)。
##
## ★★旧算法是 `bot_lv = 2 + bracket_for_battles(battles)`, 它在**场次 0** 那格是错的:
##   给 bot 算 Lv2 = 2 件装备, 而真人在人生第一把是 **0 件**(`UNIT_EQUIP_CAP` 头注
##   那条「Lv1 = 0 件 → 人生第一把没装备」)。⇒ 新表把 0 场次修回 Lv1 = 全裸。
## ★为什么没有 Lv2: 打完第一场就有币进商店, 实测中位直接是 4 件(= Lv3)。
##   Lv2 那一格在真实经济里**不存在**, 表如实反映(两个 1 并排)。
## ══════════════════════════════════════════════════════════════════════
const BOT_LV_MIN_BATTLES := [0, 1, 1, 3, 5, 9, 13, 18, 22, 28]

## 场次 → bot 赛季等级(1..MAX_LEVEL)。单调不减。
static func bot_level_for_battles(battles: int) -> int:
	var lv := 1
	for i in range(BOT_LV_MIN_BATTLES.size()):
		if battles >= int(BOT_LV_MIN_BATTLES[i]):
			lv = i + 1
	return clampi(lv, 1, MAX_LEVEL)

# ─── 敌方 AI 购物策略 (2026-06-24: AI 不再攒币不买) ─────────────
## AI 先留够这么多币当装备预算上限内才花钱买经验升级 (高于此阈值的盈余才用来买XP开槽);
## 保证 AI 永远留得起一轮装备, 不会把币全砸进升级而买不起货架。
const AI_GEAR_RESERVE := 12        # 买XP前先留 ≥ 这么多币给装备 (约 3~4 件 1 费货)
## AI 每次调用最多买几次经验 (防一次性把盈余全升完, 跟玩家逐回合节奏); 每次=BUY_XP_COST 币得 BUY_XP_AMOUNT XP。
const AI_MAX_XP_BUYS_PER_VISIT := 3

## 从 level 升到 level+1 所需 XP; level≥MAX_LEVEL → 极大(不可升).
static func xp_to_next(level: int) -> int:
	var i: int = clampi(level, 1, MAX_LEVEL) - 1
	if i < 0 or i >= LEVEL_XP_THRESHOLDS.size():
		return 999999
	return int(LEVEL_XP_THRESHOLDS[i])

# ─── 双路龟蛋战斗 (V3.2) ─────────────────────────────────────
const EGG_HP_BASE := 3000             # 龟蛋基地基础 HP (用户 2026-07-19: 2000→3000)
const EGG_HP_PER_AVG_LEVEL := 300     # + 300 × 大轮等级 (用户 2026-07-19: 100→300)

## 龟蛋 HP = 基础 + 每均等级增量 × 均等级.
static func egg_hp(avg_level: float) -> int:
	return EGG_HP_BASE + int(round(EGG_HP_PER_AVG_LEVEL * avg_level))

# ─── 商店费用概率: 随整局进度走 (用户 2026-06-12) ──────────────
## 把整局(上路+下路+终极战场)的总进度分 10 个档. 每档对【费用 1~5】(=普通/精良/稀有/史诗/传说)
## 给一套出现概率%(每行和=100). 档越高 → 高费概率越大, 低费越小 (TFT 风刷新曲线).
## 数值占位, 可整表替换调平衡. 用 stage_for_shop_visit 把"第几次开店"映射成档.
## 锚点(用户 2026-06-12): 档1=纯费1, 档2=75/25, 档3=55/35/10, 费3(稀有)档6起=35/40/33/26/20(峰档7),
## 费4(史诗)档5起=1/5/10/17/24/30, 费5(传说)档7起=1/9/17/25, 档10=10/15/20/30/25.
## 其余按云顶之弈Set17商店概率(TFT shop odds)的曲线形状补: 费3档4/5=15/20(TFT 3-cost L4/L5), 费1顺势降不平台.
## 费1非增, 费2峰档3后非增, 费4/5非减; 费3峰在档7. 行和=100.
const SHOP_COST_ODDS := [
	[100,  0,  0,  0,  0],   # 档1
	[ 75, 25,  0,  0,  0],   # 档2
	[ 55, 35, 10,  0,  0],   # 档3
	[ 52, 33, 15,  0,  0],   # 档4
	[ 48, 31, 20,  1,  0],   # 档5
	[ 33, 27, 35,  5,  0],   # 档6
	[ 26, 23, 40, 10,  1],   # 档7
	[ 22, 19, 33, 17,  9],   # 档8
	[ 16, 17, 26, 24, 17],   # 档9
	[ 10, 15, 20, 30, 25],   # 档10
]
const SHOP_STAGES := 10

## 某档的费用概率行 (费1..费5 的%). stage clamp 到 1..10.
static func shop_cost_odds(stage: int) -> Array:
	return SHOP_COST_ODDS[clampi(stage, 1, SHOP_STAGES) - 1]

## 按某档概率掷一个费用档 (1..5). r ∈ [0,1).
static func roll_cost_tier(stage: int, r: float) -> int:
	var odds: Array = shop_cost_odds(stage)
	var pick := clampf(r, 0.0, 0.999999) * 100.0
	var acc := 0.0
	for i in range(odds.size()):
		acc += float(odds[i])
		if pick < acc:
			return i + 1
	return odds.size()

## 第 n 次开店(从0起, 跨上/下/终极累计) → 档位. 第1次=档1, 封顶档10.
## (整局总开店次数 = 三战场各自每 SMALL_SHOP_EVERY_ROUNDS 回合开一次之和; 不预知总数, 按累计推进.)
static func stage_for_shop_visit(visit_index: int) -> int:
	return clampi(visit_index + 1, 1, SHOP_STAGES)

# ─── 终极战场 + 永恒 buff (G) ────────────────────────────────
const NO_DRAW := true                    # 无平局 (回合交替→总有先后)


# ═══════════════════════════════════════════════════════════════
#  头衔 (E-B5 · D12 四档 · 2026-09-24)
#
#  ★★头衔是**跨大轮唯一保留的资产** —— 大轮切换(`start_new_season`)与
#    清档(`reset_save`)都不许清。漏一处就是静默丢掉玩家唯一的永久东西。
#  ★存法定死: 一条 `{id, week}` —— **同一档同一周只记一条**。
#    存了 week 就意味着"带届数还是带计数"**只是渲染问题**, 随时能改。
#  ★后两档(四强/冠军)现在**拿不到**: 周日玩法没上线。规则照样写在这里,
#    判据也照样有门禁守 —— 让「没上线」是个可读状态, 而不是一段悄悄不执行的代码。
# ═══════════════════════════════════════════════════════════════
const TITLE_CHAMPION := "champion"        # 冠军: 周日夺冠
## ★★亚军(用户 2026-10-04「加『亚军』头衔」): 决赛那一场的输家。
##   原稿 §奖励 原话就是「冠军/亚军/四强/…逐档」, D12 当时只落了四档。
##   依据与冠军同源: 服务端 feed 里决赛那一格的 `done`(见 `Bracket.my_progress`)。
##   ★累加不顶替(D12「可累加的列表」+ 冠军本来就同时拿四强): 亚军同时保留四强。
const TITLE_RUNNER_UP := "runner_up"      # 亚军: 周日决赛告负
const TITLE_SEMIFINAL := "semifinal"      # 四强: 周日打进四强
## ★★组冠军(2026-10-07 冠军杯赛): 原稿奖励「冠军/亚军/四强/…/桶冠军逐档」—— 冠军是**全服**一个(冠军杯赛),
##   赢下自己那一组的是「组冠军」。冠军 / 亚军 / 四强从冠军杯赛派生(`GameState.sync_titles`)。
const TITLE_GROUP_CHAMPION := "group_champion"   # 组冠军: 赢下周日小组赛自己那一组
const TITLE_FINALS_DAY := "finals_day"    # 进决赛日: 周六闯关赛晋级
const TITLE_FULL_QUOTA := "full_quota"    # 积分赛满配额: 本周 24 场打满

## 显示名。★一个来源 —— 主菜单/排行榜/结算都从这儿取。
const TITLE_LABEL := {
	TITLE_CHAMPION: "冠军",
	TITLE_RUNNER_UP: "亚军",
	TITLE_SEMIFINAL: "四强",
	TITLE_GROUP_CHAMPION: "组冠军",
	TITLE_FINALS_DAY: "进入决赛日",
	TITLE_FULL_QUOTA: "满配额",
}

## 展示顺序(含金量从高到低)。★不靠字典键序 —— Godot 字典有序但那是**插入序**,
##   谁手滑调一下常量位置显示就跟着变, 而这是**产品决定**不是实现细节。
const TITLE_ORDER := [TITLE_CHAMPION, TITLE_RUNNER_UP, TITLE_SEMIFINAL, TITLE_GROUP_CHAMPION,
	TITLE_FINALS_DAY, TITLE_FULL_QUOTA]

## ══════════════════════════════════════════════════════════════════════
##  周日「结果封存」那一屏说什么(原稿 §五.5)
## ══════════════════════════════════════════════════════════════════════
## ★★做成纯函数而不是就地写在结算卡里: 只写在屏幕里的话, 门禁只量得到"此刻"那一格,
##   而这句话**一周只在周日出现**(同族已栽过四次: 判据挂在星期几上)。
## ★玩家在这一屏的三个问题, 三句话各答一个 —— 少答一个就等于没说:
##   ① 为什么不告诉我输赢 ② 什么时候知道 ③ 去哪看
## ★不承诺具体秒数: 揭晓时刻由服务端的轮次推进决定(`finals_round_sec`),
##   客户端说死一个数就会变成"说了做不到的事"。
static func finals_sealed_sub() -> String:
	return "双方同时开赛，结果于本轮开播时公布。\n可在对阵图查看。"


## 这一档现在拿得到吗。★冠军/四强要周日玩法上线 —— 与门那一套同一条闸。
static func title_earnable(tid: String) -> bool:
	if tid in [TITLE_CHAMPION, TITLE_RUNNER_UP, TITLE_SEMIFINAL, TITLE_GROUP_CHAMPION]:
		return phase_mode_live(PHASE_FINALS)
	return tid == TITLE_FINALS_DAY or tid == TITLE_FULL_QUOTA


## 把一条头衔记录规范化成 `{id, week}`。★week 是**周一锚点**, 与赛程同口径。
static func title_row(tid: String, week: int) -> Dictionary:
	return {"id": str(tid), "week": int(week)}


## 这条记录已经在列表里了吗(同档同周算同一条)。
## ★去重判据只看 id + week —— 同一周把配额打满两次不该变成两个头衔。
static func title_has(list: Array, tid: String, week: int) -> bool:
	for r in list:
		if not (r is Dictionary):
			continue
		if str((r as Dictionary).get("id", "")) == str(tid) \
				and int((r as Dictionary).get("week", -1)) == int(week):
			return true
	return false


## 每一档各拿了几次 → `{id: 次数}`。主菜单那一行的「冠军 ×3」就是它。
static func title_counts(list: Array) -> Dictionary:
	var out: Dictionary = {}
	for r in list:
		if not (r is Dictionary):
			continue
		var tid := str((r as Dictionary).get("id", ""))
		if tid == "":
			continue
		out[tid] = int(out.get(tid, 0)) + 1
	return out


## 最高的那一档(含计数)。空列表 → 空串。
## ★主菜单只放这一个: 那一行宽 382px, 完整串接在战绩后面会溢出;
##   而玩家要一眼看到的本来就是**最硬的那个**, 列全反而谁都看不清。
##   完整列表走 `title_line()`(战绩屏/排行榜)。
static func title_top(list: Array) -> String:
	var cnt := title_counts(list)
	for tid in TITLE_ORDER:
		var n: int = int(cnt.get(tid, 0))
		if n > 0:
			var nm := str(TITLE_LABEL.get(tid, tid))
			return nm if n == 1 else "%s ×%d" % [nm, n]
	return ""


## 主菜单/排行榜那一行的文字。★空列表返回空串 —— 由调用方决定"没头衔时显示什么",
##   在这里塞一句「暂无头衔」就等于把文案决定焊死在规则层。
## 例: `冠军 ×2 · 四强 · 满配额 ×5`(只拿过一次的不写 ×1 —— ×1 是噪声)。
static func title_line(list: Array) -> String:
	var cnt := title_counts(list)
	var parts: Array = []
	for tid in TITLE_ORDER:
		var n: int = int(cnt.get(tid, 0))
		if n <= 0:
			continue
		var nm := str(TITLE_LABEL.get(tid, tid))
		parts.append(nm if n == 1 else "%s ×%d" % [nm, n])
	return " · ".join(parts)


# ═══════════════════════════════════════════════════════════════
#  玩家昵称 (2026-09-24 · 用户「这个在创建账号应该一起吧」)
#
#  ★挂在**绑定邮箱**那一屏 —— 那是玩家唯一感知得到的「创建账号」时刻:
#    首启建匿名号是**静默**的, 全程没有任何账号界面。
#  ★没绑邮箱的匿名号**不强制** —— 它本来也不进决赛日, 用兜底短码就够。
#  ★规则只在这里写一份: 输入框校验 / 存档 / 上传 / 对阵图四处都调它。
# ═══════════════════════════════════════════════════════════════
const NICK_MIN := 2                # 一个字也能认人吗? 不能 —— 至少两个
const NICK_MAX := 8                # 对阵图那一格放得下的上限(8 个汉字 ≈ 96px)

## 规范化: 去首尾空白 + 把内部连续空白压成一个 + 丢掉控制字符。
## ★**先规范化再判长度** —— 否则「  a  」这种能靠空白凑够长度。
static func nickname_clean(raw: String) -> String:
	var out := ""
	var prev_sp := false
	for ch in raw.strip_edges():
		var c := int(ch.unicode_at(0))
		if c < 32 or c == 127:
			continue                      # 控制字符: 换行/制表/退格 —— 一律丢掉
		if ch == " " or ch == "\u3000":
			if prev_sp:
				continue                  # 连续空白压成一个
			prev_sp = true
			out += " "
			continue
		prev_sp = false
		out += ch
	return out.strip_edges()


## 规范化之后合不合法。★判的是**规范化后的**串, 与 `nickname_clean` 成对使用。
static func nickname_valid(raw: String) -> bool:
	var s := nickname_clean(raw)
	return s.length() >= NICK_MIN and s.length() <= NICK_MAX


## 不合法时该对玩家说什么。★空串 = 合法(调用方据此判断要不要报错)。
static func nickname_error(raw: String) -> String:
	var s := nickname_clean(raw)
	if s.length() < NICK_MIN:
		return Lang.t("昵称至少 %d 个字") % NICK_MIN
	if s.length() > NICK_MAX:
		return Lang.t("昵称最多 %d 个字（当前 %d 个）") % [NICK_MAX, s.length()]
	return ""


## 没设昵称时显示什么。★确定性: 同一个账号每次算出来都一样。
##   取**哈希**不取前缀 —— id 有公共前缀时取前缀会让所有人重名
##   (2026-09-24 门禁当场拓出来的)。
## ★★2026-10-04 换形(用户「换成随机像人的昵称」): 原来是「龟主-xxxxx」短码 ——
##   一眼就是没起名的号(周日实况 6 个真人号全叫这个)。现在从**预填名生成器**
##   (`nickname_suggest_at`, 机器人也用它)里按哈希挑一个 ⇒ 同一个号永远同一个名字。
## ★★这里只是**生成器**(纯函数)。玩家真正显示的默认名由 `GameState.default_nickname()`
##   第一次调用时生成并存进**独立字段** `nickname_default`(用户 2026-10-04 拍板), 之后不再变 ——
##   词表(data/nickname-words.json)增改也不会把它换掉。
## ★★2026-10-07 生成器换成真人用户名的长相(见下方「预填一个名字」节)。冻结了旧名(石头统领 这类)
##   而没自己起过名的老号, 由 `GameState.default_nickname()` 一次性换成新生成器的名字(同一个种子)。
## ★★老玩家: 存档里 `nickname == ""` 就是「没自己起过名」⇒ 下次开游戏生成新名并冻结;
##   自己起过名的(`nickname` 非空, 哪怕起的就是「龟主-xxxxx」)一个字都不碰 —— 唯一例外: `nickname` 是旧版
##   生成器的名字(绑邮箱那屏预填写进去的), 读档时当作没起过名(`GameState._migrate_legacy_nickname`)。
## ⚠ 别把默认名写进 `GameState.nickname` —— 写了就分不清「默认」和「自己起的」。
static func nickname_fallback(account_id: String) -> String:
	if account_id == "":
		return NICK_LAST_RESORT
	var h := account_id.sha256_text()
	## 两段互不重叠的哈希当生成器的两个种子。★`hex_to_int` 读 7 位(28 bit)不会溢出成负数。
	return nickname_suggest_at(h.substr(0, 7).hex_to_int(), h.substr(7, 7).hex_to_int())


## 连种子都没有(既没账号也没安装号)时的名字。不冻结(见 `GameState.default_nickname`)。
## ★2026-10-07 原来是「小龟主」—— 那是旧生成器的形状, 换成真人常用的那种占位名。
const NICK_LAST_RESORT := "路人甲"


## 默认名用哪个种子。★账号优先(换设备找回账号 ⇒ 名字跟着账号走, 服务端那份对得上);
##   还没拿到账号(首启离线 / 没配后端)时用**本机安装号**, 免得所有离线新人同名。
static func nickname_seed(account_id: String, install_uid: String) -> String:
	return account_id if account_id != "" else install_uid


# ═══════════════════════════════════════════════════════════════
#  玩家 ID —— 「名字可以重, ID 分得开」(用户 2026-10-04「行啊，做做看，别搞出ai味的就行」)
#
#  ★名字不唯一(会撞名, 而且玩家能自己改), 同名的两个人靠这串短码区分 ——
#    Clash Royale 的 `#2PP` 玩家标签就是这个做法。**它只管"看得出是两个人"**,
#    真正的身份仍然是 account_id(主键 / 去重 / 匹配记账一律用它, 不用这串)。
#  ★形状 `#` + 6 位, 字母表 28 个: 数字 2~9 + 大写辅音(去掉全部元音 A E I O U, 再去掉 L)。
#    · 0/O、1/I/L 在小字号里分不清 ⇒ 都不要(Crockford base32 的思路, 再严一点)
#    · 元音全去掉 ⇒ 拼不出单词(`#FAKE22` / `#DEAD..` 这种巧合); Clash Royale 的标签字母表也没有元音
#    ⇒ 28^6 ≈ 4.82 亿种。为什么不用纯 6 位数字(老卡片上那种 `#195060`):
#    10^6 = 100 万种, 1 万个账号按生日碰撞要撞出约 **50 对**(n²/2N), 而这里约 **0.10 对**。
#  ★撞了会怎样: 两个人显示同一串 —— 只是看起来像, 什么都不会合并
#    (没有任何代码拿这串当键)。同名又同号的概率再乘上撞名的概率。
#  ★纯函数、确定性: 同一个身份串在任何设备上算出同一个号, 不存盘、不上传 account_id 本身
#    (sha256 单向, 从号推不回账号)。
# ═══════════════════════════════════════════════════════════════
const TAG_ALPHABET := "23456789BCDFGHJKMNPQRSTVWXYZ"
const TAG_LEN := 6
## 加盐: 与 `nickname_fallback` 用的同一个 account_id 摘要分开(否则名字与号码相关联)。
const TAG_SALT := "turtle-id:"


## 身份串 → `#XXXXXX`。空串返回 ""(调用方自己决定没有身份时显示什么)。
static func player_tag(identity: String) -> String:
	if identity == "":
		return ""
	var h := (TAG_SALT + identity).sha256_text()
	## 48 bit(12 位十六进制) 远大于 28^6 ≈ 2^28.8 ⇒ 取模偏差可忽略; 不会溢出成负数。
	var v: int = h.substr(0, 12).hex_to_int()
	var out := ""
	for i in range(TAG_LEN):
		out = TAG_ALPHABET[v % TAG_ALPHABET.length()] + out
		v /= TAG_ALPHABET.length()
	return "#" + out


## 是不是一串合法的玩家 ID(`#` + 6 位、全在字母表里)。
static func tag_valid(s: String) -> bool:
	if s.length() != TAG_LEN + 1 or not s.begins_with("#"):
		return false
	for i in range(1, s.length()):
		if TAG_ALPHABET.find(s[i]) < 0:
			return false
	return true


## 「这串名字里哪些需要带上 ID 才分得开」—— 出现两次及以上的那些名字。
## ★界面只在**真的重名**时才把号码摆出来(排行榜 / 对阵图), 不往每个名字后面贴 #号。
static func names_needing_tag(names: Array) -> Dictionary:
	var cnt := {}
	for n in names:
		var k := str(n)
		cnt[k] = int(cnt.get(k, 0)) + 1
	var out := {}
	for k in cnt.keys():
		if int(cnt[k]) >= 2:
			out[k] = true
	return out


## 最终显示名: 有昵称用昵称, 没有用兜底。**所有要显示玩家名字的地方都调它。**
static func display_name(nick: String, account_id: String) -> String:
	var s := nickname_clean(nick)
	if s.length() >= NICK_MIN:
		return s
	return nickname_fallback(account_id)


# ═══════════════════════════════════════════════════════════════
#  预填一个名字 —— 让玩家**一个字都不打**也能过去 (2026-09-29)
#
#  ★由来: 逐像素量过的 13 屏参考里, 取名那一步的设计目标是「不打字也能过」——
#    Sonic Rumble 预填 `Player_561962` 直接点 OK; Monster Hunter Stories /
#    Lapis / Worms 给一个 Generate 钮; Cat Game 重名时给三个候选让你点;
#    Angry Birds Match 直接发一个 `AwesomeHyacinth`。
#  ★★2026-10-07 整段重做(用户「默认昵称你得看现实玩家会用的名字啊，你这一看就是人机」
#    「你觉得正常玩家的名字是什么，用户名就行的」, 方案书 docs/plans/20261007-默认昵称像真人.md):
#    原来是「龟名/被动名 × 名头」(石头统领 / 不屈龟主) —— 每个名字同一个形状、用的全是游戏里的词,
#    一眼就是系统发的。现在照真人用户名的几种长相拼:
#      · 拼音缩写 / 英文名 + 数字或下划线: lyz0721 · kevin_99 · tom1234 · Leo_7
#      · 叠字 / 小名: kiki · 豆豆 · 阿杰 · 小雨 · 老王
#      · 随手一句: 不吃香菜 · 奶茶三分糖 · 月亮不睡我不睡
#      · 网络梗: 咸鱼本鱼 · 菜鸡互啄 · 躺平选手
#      · 游戏味: 我要上王者 · 一拳一个 · xXLeoXx
#    中文 / 拼音英文大约各一半, 有的带数字有的不带, 长短不一。
#  ★★★词全在 `data/nickname-words.json`, 这里只有拼法 —— 抄一份进代码就是一份永远落后的副本
#    (memory `fb-hand-rolled-copies-drift`)。
#  ★★真人默认名与机器人对手名**同一个生成器**(用户 2026-10-04「不能让玩家知道是机器人」)。
# ═══════════════════════════════════════════════════════════════
## 「换一个」那颗钮的字。★写在这里而不是屏上: 门禁要拿它找那颗钮,
##   两边各写一份就成了「改了屏上那个字门禁还在找旧的」。
const NICK_REROLL := "换一个"
## 词表文件(唯一出处)。
const NICK_WORDS_PATH := "res://data/nickname-words.json"
## 一个种子最多重抽几次(撞屏蔽词 / 超长才会重抽; 实测极少超过 2 次)。
const NICK_TRIES := 24
static var _nick_words_cache: Dictionary = {}
static var _nick_legacy_cache: Dictionary = {}


## 整张词表(懒加载一次)。读不到 ⇒ 空字典 ⇒ 生成器走 `NICK_LAST_RESORT`。
static func nickname_words() -> Dictionary:
	if _nick_words_cache.is_empty():
		var f := FileAccess.open(NICK_WORDS_PATH, FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_nick_words_cache = parsed
	return _nick_words_cache


static func _nw(key: String) -> Array:
	var v = nickname_words().get(key, [])
	return v if v is Array else []


## 从某张表里按 rng 挑一个。
static func _nk(rng: RandomNumberGenerator, key: String) -> String:
	var arr := _nw(key)
	if arr.is_empty():
		return ""
	return str(arr[rng.randi() % arr.size()])


## 首字母大写(pct% 的概率)。真人的英文名有大写有小写。
static func _nick_cap(rng: RandomNumberGenerator, s: String, pct: int) -> String:
	if s == "" or int(rng.randi() % 100) >= pct:
		return s
	return s.substr(0, 1).to_upper() + s.substr(1)


## 名字后面挂的数字: 生日/年份 · 520/666/233 这种 · 随手两位 · 随手四位。
static func _nick_digits(rng: RandomNumberGenerator) -> String:
	var r := int(rng.randi() % 100)
	if r < 40:
		return _nk(rng, "digits_date")
	if r < 75:
		return _nk(rng, "digits_short")
	if r < 90:
		return str(10 + int(rng.randi() % 90))
	return str(1000 + int(rng.randi() % 9000))


## 整句名偶尔挂个尾巴(不吃香菜呀 / 咸鱼本鱼233)—— 真人常这么干, 也让同一句不那么容易撞名。
## ★挂上就超长 ⇒ 不挂(不是丢掉整句重抽)。
static func _nick_tail(rng: RandomNumberGenerator, base: String) -> String:
	if rng.randi() % 4 != 0:
		return base
	var t := _nk(rng, "phrase_tail")
	return base + t if (base + t).length() <= NICK_MAX else base


## 按模板 id 拼一个(还没过长度/屏蔽词)。模板 id 与 `templates` 表一一对应。
static func _nick_build(tid: String, rng: RandomNumberGenerator) -> String:
	match tid:
		"en_num":
			return _nick_cap(rng, _nk(rng, "en_names"), 30) + _nick_digits(rng)
		"en_us_num":
			var tail := _nk(rng, "digits_short") if rng.randi() % 2 == 0 else str(1 + int(rng.randi() % 99))
			return _nick_cap(rng, _nk(rng, "en_names"), 40) + "_" + tail
		"ini_num":
			var il := str(nickname_words().get("initial_letters", ""))
			var s := _nk(rng, "py_surnames").substr(0, 1)
			if il != "":
				for _i in range(1 + int(rng.randi() % 2)):
					s += il[rng.randi() % il.length()]
			return s + _nick_digits(rng)
		"py_num":
			var p := _nk(rng, "py_given")
			return p + (_nick_digits(rng) if rng.randi() % 4 != 0 else "")
		"word_num":
			var w := _nk(rng, "en_words")
			## ★短词光秃秃一个(cat / sky)太像占位符 ⇒ 不足 5 个字母的一定挂数字。
			return w + (_nick_digits(rng) if rng.randi() % 4 != 0 or w.length() < 5 else "")
		"en_plain":
			return _nick_cap(rng, _nk(rng, "en_names"), 50)
		"deco":
			match int(rng.randi() % 4):
				0:
					return "xX" + _nk(rng, "deco_core") + "Xx"
				1:
					return "Mr_" + _nick_cap(rng, _nk(rng, "py_surnames"), 100)
				2:
					return _nk(rng, "en_names") + "~"
				_:
					return _nk(rng, "cn_prefix") + _nk(rng, "cn_given") + "丶"
		"cn_xiao":
			var s := _nk(rng, "cn_prefix") + _nk(rng, "cn_given")
			return s + (_nk(rng, "cn_suffix") if rng.randi() % 5 == 0 else "")
		"cn_lao":
			return "老" + _nk(rng, "cn_surnames")
		"cn_redup":
			var c := _nk(rng, "cn_redup")
			return c + c + (_nk(rng, "cn_suffix") if rng.randi() % 4 == 0 else "")
		"cn_num":
			var b := ""
			if rng.randi() % 2 == 0:
				b = _nk(rng, "cn_prefix") + _nk(rng, "cn_given")
			else:
				var c := _nk(rng, "cn_redup")
				b = c + c
			return b + _nk(rng, "digits_short")
		"phrase":
			return _nick_tail(rng, _nk(rng, "cn_phrases"))
		"slang":
			return _nick_tail(rng, _nk(rng, "cn_slang"))
		"gamer":
			return _nick_tail(rng, _nk(rng, "cn_gamer"))
		"mix":
			return _nk(rng, "en_names") + _nk(rng, "mix_suffix")
	return ""


## 这个名字能不能发出去。★判的是**最终串**(拼出来之后), 不是词 —— 两个干净的词能拼出一个脏的。
##   · `block_sub`: 小写子串命中即弃(不雅/色情/政治/歧视 + 冒充官方/客服/机器人)
##   · `block_core`: 拉丁字母核心整串等于它(ai / bot / gm …)。短串单列, 免得子串误伤。
##   · 与游戏里的名字相同(龟名 / 被动名 / 训龟大师 …)
##   · 是旧版生成器的名字(否则迁移会把老名字换成另一个老名字)
static func nickname_blocked(raw: String) -> bool:
	var s := nickname_clean(raw)
	var low := s.to_lower()
	for w in _nw("block_sub"):
		var ws := str(w).to_lower()
		if ws != "" and low.find(ws) >= 0:
			return true
	var core := ""
	for i in range(low.length()):
		var c := low.unicode_at(i)
		if c >= 97 and c <= 122:
			core += low[i]
	if core != "" and _nw("block_core").has(core):
		return true
	if _nw("reserved").has(s):
		return true
	for p in DataRegistry.all_pets:
		var pd := p as Dictionary
		var nm := str(pd.get("name", ""))
		var pas := str((pd.get("passive", {}) as Dictionary).get("name", ""))
		if s == nm or s == pas or s + "龟" == nm or s + "乌龟" == nm:
			return true
	return nickname_is_legacy_default(s)


## 是不是**旧版**默认名(2026-09-29 ~ 2026-10-07 的「定语 × 名头」, 如 石头统领 / 不屈龟主)。
## ★只用于两件事: GameState 认出老玩家冻结的旧默认名去迁移 · 生成器不许再产出它。
## ★旧池冻结在词表的 `legacy_v1` 里, **不**从 pets.json 现算 —— 以后改龟名不该让认旧名失灵。
static func nickname_is_legacy_default(raw: String) -> bool:
	if _nick_legacy_cache.is_empty():
		var lg = nickname_words().get("legacy_v1", {})
		if lg is Dictionary:
			for h in ((lg as Dictionary).get("heads", []) as Array):
				var room: int = maxi(NICK_MAX - str(h).length(), 1)
				for st in ((lg as Dictionary).get("stems", []) as Array):
					var stem := str(st)
					if stem.length() > room:
						stem = stem.substr(0, room)
					_nick_legacy_cache[stem + str(h)] = true
	return _nick_legacy_cache.has(nickname_clean(raw))


## 第 (si, hi) 个候选名。★**纯函数**: 同一对整数在任何设备上都给同一个名字
##   (默认名按账号哈希取, 换设备找回账号要对得上; 机器人按自己的 rng 取)。
## ★★保证: 返回值一定过 `nickname_valid` 且不撞 `nickname_blocked` —— 拼出来不合格就用
##   **同一个** rng 接着重抽(确定性), 抽 `NICK_TRIES` 次都不行才落到 `safe` 表。
static func nickname_suggest_at(si: int, hi: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = (si & 0x7FFFFFFF) * 2147483647 + (hi & 0x7FFFFFFF)
	var tpl := _nw("templates")
	var tot := 0
	for t in tpl:
		tot += maxi(0, int((t as Dictionary).get("w", 0)))
	if tot > 0:
		for _try in range(NICK_TRIES):
			var r := int(rng.randi() % tot)
			var tid := ""
			for t in tpl:
				r -= maxi(0, int((t as Dictionary).get("w", 0)))
				if r < 0:
					tid = str((t as Dictionary).get("id", ""))
					break
			var s := nickname_clean(_nick_build(tid, rng))
			if nickname_valid(s) and not nickname_blocked(s):
				return s
	var safe := _nw("safe")
	if safe.is_empty():
		return NICK_LAST_RESORT
	return str(safe[posmod(si, safe.size())])


## 组合空间有多大(各模板「挑词的乘积」之和, 不算大小写)。★门禁的分母: N=0 就是空检查。
static func nickname_suggest_count() -> int:
	var en := _nw("en_names").size()
	var dg := _nw("digits_date").size() + _nw("digits_short").size() + 90 + 9000
	var cg := _nw("cn_prefix").size() * _nw("cn_given").size()
	var rd := _nw("cn_redup").size()
	var sf := _nw("cn_suffix").size()
	var il := str(nickname_words().get("initial_letters", "")).length()
	return en * dg + en * (_nw("digits_short").size() + 99) \
		+ _nw("py_surnames").size() * (il + il * il) * dg \
		+ _nw("py_given").size() * (dg + 1) + _nw("en_words").size() * (dg + 1) + en \
		+ _nw("deco_core").size() + _nw("py_surnames").size() + en + cg \
		+ cg * (sf + 1) + _nw("cn_surnames").size() + rd * (sf + 1) \
		+ (cg + rd) * _nw("digits_short").size() \
		+ (_nw("cn_phrases").size() + _nw("cn_slang").size() + _nw("cn_gamer").size()) * (_nw("phrase_tail").size() + 1) + en * _nw("mix_suffix").size()


## 命名随机源。裸的全局 `randi()` 会被 `tools/rng_discipline.py` 判红 ——
##   那条棘轮护的是「战斗 sim 的确定性不被悄悄回退」, 取名字虽然不在 sim 路径上,
##   但规矩是**不许裸全局 RNG**, 一处都不例外(留一个口子就没有棘轮了)。
static var _nick_rng := RandomNumberGenerator.new()

## 随便给一个候选名。★`avoid` 里那个**不许再给** —— 「换一个」按下去还是同一个名字,
##   就是本仓最忌的那种「点了没反应」。重抽都撞上(几乎不可能)时从 `safe` 表里挑一个不同的。
static func nickname_suggest(avoid: String = "") -> String:
	var av := nickname_clean(avoid)
	for _k in range(16):
		var s := nickname_suggest_at(int(_nick_rng.randi()), int(_nick_rng.randi()))
		if s != av:
			return s
	for s2 in _nw("safe"):
		if str(s2) != av:
			return str(s2)
	return NICK_LAST_RESORT if NICK_LAST_RESORT != av else NICK_REROLL_SPARE


## `safe` 表读不到又正好撞上 `NICK_LAST_RESORT` 时的最后一个(只为「换一个」永不原地不动)。
const NICK_REROLL_SPARE := "路人乙"


# ═══════════════════════════════════════════════════════════════
#  绑定邮箱 (2026-09-29 · 用户「那就不用必须绑定吧」)
#
#  ★★★这一节 2026-09-29 整段掉头。原来叫【登录墙】, 依据是用户 2026-09-24 的
#    「直接改为必须绑定账号吧」; 而**同一个用户在 2026-09-29 推翻了自己那句话**:
#      「那就不用必须绑定吧，是游客模式吗，其他的你自己推进」
#    ⇒ 后一句在后, 按后一句办。**墙不再拦人。**
#
#  ★「游客模式」这个词不准: 游戏**本来就给每个人发一个匆名账号**
#    (`account_id` + token, `SupabaseNet.sign_in_anonymous()`), 见 `account_email` 自己的注释
#    「"" = 匆名账号, 换设备会丢档」。三道闸分得很清楚:
#      · 排位 / 报名 / 看桶 / 周赛事 / 传鬼魂 → 「服务端认得出你是谁」⇒ **匆名号够**
#      · 云存档同步 → `SupabaseNet.sync_allowed()` = id/email/token 三者齐 ⇒ **这条才要邮箱**
#    ⇒ 邮箱**唯一**买到的是「换手机能接回来」。所以旧标题「绑定邮箱才能开始」
#      本身就是夸大的 —— 不绑也能开始。
#
#  ★★`sync_allowed()` **一个字没动**: 拆的是墙, 不是「云存档要邮箱」这条规则。
#    动它会让匆名号去写别人的档(memory `fb-id-without-owner-dimension`)。
# ═══════════════════════════════════════════════════════════════

## 【WALL_SOFT】墙还拦不拦人。**false = 不拦** —— 2026-09-29 那句话在代码里的唯一落点。
##
## ★★为什么不把那条分支删干净, 而是留一个常量: 门禁那条「拦不住人」的判据
##   必须能**反向验证** —— 把这一个字翻成 true, 墙当场回来, 那条判据当场红,
##   而且红的形状就是「走不过去」。删干净了就再也证不了它不是恒真式
##   (memory `fb-gate-must-measure-requirement-not-my-hook`)。
## ★★判据只有这一处。谁想再上墙, 改这一个常量 —— 不许在主菜单/设置页各判一份
##   (memory `fb-branch-to-an-unbuilt-mode-is-a-backdoor` 同一条纪律: 用命名常量挡住)。
const WALL_BLOCKS := false


## 该不该**请**他绑邮箱(非阻塞)? ★纯函数, 门禁穷举用。
##   backend_on = `SupabaseNet.enabled()`(后端**配了没有**, 与连不连得上无关)
##   email      = `GameState.account_email`
## ★★**「后端没配置」不算**: 那是 dev / 门禁状态, 不是玩家状态。
##   (拆墙之前这一条拦住的话 400 条门禁当场全红; 拆墙之后它只会在开发机的
##    主菜单上挂一句用不上的提示。同一个理由, 结论不变。)
static func bind_needed(backend_on: bool, email: String) -> bool:
	if not backend_on:
		return false
	return email.strip_edges() == ""


## 还该不该**拦**人? ★ 2026-09-29 起**恒假** —— 见 `WALL_BLOCKS`。
## ★条件本身不再拄一遍, 就是 `bind_needed` 那一条 —— 两处各写一份必然漂。
static func login_wall_on(backend_on: bool, email: String) -> bool:
	return WALL_BLOCKS and bind_needed(backend_on, email)


## 主菜单上那一句**非阻塞**的提示(拆墙之后唯一还会主动找玩家的地方)。
##
## ★★★为什么必须有它: 拆墙的代价是「一批人永远不绑, 换手机就丢档」——
##   用户是看过参考数据之后接受这个取舍的, 而缓解**只能**靠这一句。
##   ⇒ 它说的是**事实**(没备份) + **一个动作**(绑定), 不威胁、不拦路。
## ★不许退回成拦路: 它就是主菜单上一个可点元素, 点了去绑定屏, 不点照常玩。
## ★字**只在这一处**, 主菜单不自己拼 —— 抄一次永远落后一次。
static func save_conflict_nudge_text() -> String:
	return "云端同步已暂停，请处理存档冲突"   # 与设置页那颗键「处理存档冲突」同一个说法


static func bind_nudge_text() -> String:
	return "绑定账号，保存进度"   # 2026-10-06 原「进度没备份 · 绑定邮箱」口语; 照使命召唤手游「LINK TO SOCIAL ACCOUNT」


## 绑定屏第一屏说什么。
## ★★★ 2026-09-29 换掉「绑定邮箱才能开始」—— **那句话本身就是假的**:
##   不绑也能开始(见本节头注那三道闸)。现在标题只说**绑了买到什么**。
static func login_wall_head() -> String:
	return "绑定邮箱，跨设备同步进度"


## 绑定屏上那段话。★**一行一句、按步分发**: 第一步印前面那些, 最后一句留给第二步
##   (`SettingsScene._email_why` / `_email_why2` 就是按换行切的)。
##
## ════════════════════════════════════════════════════════════════════
##  2026-09-29 改了两次: 先把「不做会失去什么」换成「这一步能得到什么」,
##  再(拆墙之后)把「不绑就接不回来」降成一句**陈述**, 并明说**不绑也能玩**。
## ════════════════════════════════════════════════════════════════════
## ★量出来的依据: 13 屏逐像素参考里, 「以后还能改」这句话到处都是 ——
##   Pokémon HOME「you can change this later, too!」/ Nier「This can be
##   changed later.」/ Octopath / Smash Legends / Sonic Rumble。
##   它干的事是**把这一步的心理成本压下去**。
##   而**参考里没有一屏是靠恐吓把人推过去的**。
## ★★「没绑邮箱换手机就接不回来」这个**事实不许删** —— 用户 2026-09-24 点名
##   「这一点要在 UI 上说清楚」。改的是**说法**(陈述 + 可逆), 不是事实本身。
## ★★第一句只说**买到什么**; 「不绑也能玩」摆第二句 —— 那是 2026-09-29 之后的真话,
##   写上去等于把这一屏自己的性质讲清楚: 它是个邀请, 不是一道闸。
static func login_wall_body() -> String:
	return ("绑定邮箱后，更换设备或重新安装可恢复进度。"
		+ "\n未绑定时进度仅保存在本设备。邮箱与昵称可随时修改。"
		+ "\n未收到验证码？请检查垃圾邮件，或返回更换邮箱。")
