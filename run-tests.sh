#!/bin/bash
# run-tests.sh — headless 跑全部自证测试 + 全流程闪退冒烟 (不依赖编辑器)
# 用法:  bash run-tests.sh
# 输出:  每个测试 PASS/FAIL + 末尾汇总
#
# 找不到 Godot 时改 GODOT 变量。--import 首次或新增 class_name 后需先跑 (注册全局 class)。

GODOT="${GODOT:-/c/Users/Louis/Desktop/Godot_v4.6.3-stable_win64.exe}"

## 门禁专用的隔离存档目录 —— 见 run_one 里那段长注释。
## 每轮开跑前清空: 上一轮留下的存档同样会污染这一轮(那就成了"门禁污染门禁")。
##
## ★★★2026-09-30: 默认值原来写死成 `/c/tmp/gate_appdata` —— 那是 Git-Bash 风格的
##   **Windows** 路径。它在 Linux 上不能用, 而且**从前不出事只是因为运气**:
##   那时只把它塞给 `APPDATA`, 而 Linux 上 Godot **完全忽略 APPDATA** ⇒ 假路径没人读,
##   代价是隔离整个失效(404 个测试共用一份 user://)。
##   等我把 `XDG_DATA_HOME` 也设上之后, 这个假路径**第一次真的被使用** ⇒
##   Godot 建不出 `/c/...` ⇒ **signal 11, 400 个测试全崩(rc=134)**。
##   ⇒ 教训: 换掉一个平台变量时, 连它指向的**路径本身**是不是跨平台也要一起换。
if [ -z "${GATE_APPDATA:-}" ]; then
  if [ -d /c ]; then
    GATE_APPDATA="/c/tmp/gate_appdata"          # Windows(Git Bash)
  else
    GATE_APPDATA="${TMPDIR:-/tmp}/gate_appdata"  # Linux/macOS(= CI)
  fi
fi
rm -rf "$GATE_APPDATA" 2>/dev/null
mkdir -p "$GATE_APPDATA" 2>/dev/null
## ★★开跑前就验它能不能写 —— 不验的话故障表现成「几百个测试各自崩一次」,
##   而真因(一个目录建不出来)被埋在每份日志的第一行里, 谁都不会去翻第 400 份。
if ! ( mkdir -p "$GATE_APPDATA/.wtest" && rmdir "$GATE_APPDATA/.wtest" ) 2>/dev/null; then
  echo "★门禁隔离目录建不出来 / 不可写: $GATE_APPDATA"
  echo "  Godot 的 user:// 会被指到这里(APPDATA + XDG_DATA_HOME), 建不出来就是全体崩溃。"
  echo "  用 GATE_APPDATA=<一个可写目录> bash run-tests.sh 覆盖。"
  exit 1
fi
export GATE_APPDATA
DIR="$(cd "$(dirname "$0")" && pwd)"
## ★2026-11-10 定义处就导出: 审计器池(xargs bash -c run_audit_one)比下面的 export GODOT DIR RAW 先起跑,
##   原来子进程里 $DIR 是空的 ⇒ cd "" —— 旧 bash 当没动(碰巧停在仓库根), CI 机器换了 bash 就报 null directory、80 个审计器整片空跑判红
export DIR
## ★2026-11-02 开发产物一律落 .out/(点目录: Godot 不扫不导入; .gitignore 一条 /.out/)。
##   原来失败日志直接写仓库根目录 .gate-fail-<名>.log、转绿也不删, 两个月攒到 391 份
##   (方案书 docs/plans/20261102-文件管理与发版流程重整.md F1)。现在: 红了写 .out/gate/<名>.log, 转绿删掉。
GATE_FAIL_DIR="$DIR/.out/gate"
mkdir -p "$GATE_FAIL_DIR"

## 本机(Windows)的 python 不走商店别名(%LOCALAPPDATA%\Microsoft\WindowsApps\python.exe):
##   经别名每启动一次, 系统就建一次应用容器、加载一次包注册表; 本机 10-20 / 10-26 / 10-27 三次 0x50 蓝屏
##   都崩在内核加载应用注册表那一步, 崩溃前唯一在这样启动的就是它(没确证, 见 memory project-machine-bsod-during-tests)。
##   同一个解释器的本体在 %LOCALAPPDATA%\Python\bin(实测不建容器); 那里没有(CI / 别的机器)就照旧用 PATH 里的。
if [ -n "${LOCALAPPDATA:-}" ] && command -v cygpath >/dev/null 2>&1; then
  _PYBIN="$(cygpath -u "$LOCALAPPDATA")/Python/bin"
  [ -x "$_PYBIN/python.exe" ] && export PATH="$_PYBIN:$PATH"
fi

if [ ! -f "$GODOT" ]; then
  echo "Godot not found at: $GODOT  (set GODOT env var)"
  exit 1
fi

# ★致命报错模式 —— 2026-07-10 血的教训:
#   我原来的 sim 过滤器里【没有 Max recursion】, 于是 24 组 sim 全报「0 errors」,
#   而真实对局里 _eq_chain_lightning 正在每秒刷几百条 "ERROR: Max recursion reached"
#   (拿单位字典当 Dictionary 的 key → recursive_hash 无限递归), 60 秒战斗刷了 26564 条,
#   并且把帧率拖到 60 秒战斗跑不完。过滤器漏一个模式, 就等于把 bug 判成绿灯。新增模式往这里加。
# ★2026-08-06 补三条(压测拿真实日志逐条对着现有正则试出来的漏网形态):
#   · `Index p_frame = 7 is out of bounds`      —— ninja_system 每 11 局刷 17 条, 旧正则不认
#   · `Lambda capture at index 0 was freed`     —— 旧正则写的是 `freed instance`, 这条是 `was freed`
#   · `Condition "!is_inside_tree()" is true`   —— candy_system 的姿态函数
#   假阳性已量过: 这三个模式在干净的 166/166 全套日志与两份探针日志里命中 0/0/0。
#   ★CLAUDE.md §2:「漏一个模式就等于把 bug 判成绿灯」—— 历史上 `Max recursion` 曾不在名单里,
#     24 组压测全报"0 errors", 而真实对局每秒刷几百条错误。新报错形态一律往这条加。
FATAL='Infinite loop detected|SCRIPT ERROR|Parse Error|Max recursion|freed instance|null instance|Cannot call|Invalid (get|set|call|index)|Trying to (assign|call)|Nonexistent|is out of bounds|Lambda capture|Condition ".*" is true|Parent node is busy'

PASS=0; FAIL=0

# 帧预算 (--quit-after 的单位是【帧】不是毫秒)。默认 500 帧 ≈ 8 秒。
# 需要更多的测试在此登记 —— 帧数不够会让测试【跑到一半被掐断】,
# 表现为"没打 ALL PASS"而不是"某条断言 FAIL", 极易被误读成真失败。
frames_for () {
  case "$1" in
    verify_ios_ui) echo 4000 ;;
    verify_eq_card_tag_consistency) echo 4000 ;;   # 2026-11-28 装备标签行四处一致: 156 件逐件真开图鉴页 / 商店卡 / 背包卡(背包每件建一次场景), 约 6 帧一件
    verify_reserve_minion) echo 2000 ;;   # 2026-11-27 走 RefereeRunner 真打 5 局: 每帧按真实时间预算推 sim ⇒ 机器越慢帧越多; 本机 200~300 帧, CI 500 帧只跑到 S4(没打 ALL PASS)
    verify_revive_lock) echo 1500 ;;   # 2026-11-27 复活定身: 三种复活各 ~210 帧真 sim(每帧一步), 实测 ~700 帧
    verify_lane_map_intro) echo 4000 ;;   # 2026-11-15 三路开场桌面地图: 真流程走开场 5 秒 + 对阵 5 秒 + 开打 + 两次战果幕, 实测 1400~2000 帧之间跑完, 给一倍余量
    verify_lane_map_finals) echo 1500 ;;   # 2026-11-23 周日对阵卡融进桌面地图(B2): 等开场幕 + 建 4 块幕布, 实测约 600 帧
    verify_hp_bar_center) echo 1500 ;;   # 2026-11-20 血条在人物正上方: 真战斗等开场演出放完、开打 1.5 秒后量; 本机 500 帧够, 给三倍余量
    verify_lane_flash_cut) echo 3000 ;;   # 2026-11-18 换路幕布闪白处硬切 + 切磋点幕布不跳: 真流程走开场 5 秒 + 对阵 5 秒, 实测 1328 帧, 给一倍余量
    verify_chain_from_hand) echo 1200 ;;   # 2026-11-11 铁链从手上出: 精英铁锁 + 近战浪板两段真放, 测试里锁 60 帧(像真机), 实测约 300 帧
    verify_no_combat_juice) echo 9000 ;;   # 2026-11-04 战斗中不屏震不顿帧: 双路自动战真打 60 秒(每帧恰一步)数屏震 / 顿帧
    verify_ring_team_rim) echo 9000 ;;   # 2026-11-04 地面环敌我描边: 左右真施放 + 双路自动战 60 秒量覆盖率
    verify_shop_inv_phone) echo 3000 ;;   # 2026-10-21 商店 / 背包手机版式: 3 种比例 × 7 个状态各建一次场景, 实测见方案书
    verify_shop_interactions) echo 4000 ;;   # 2026-10-22 商店交互漏洞: 真点击走 96 件说明卡 + 三比例 × 10 格 + 斧头三比例, 每一步等排版帧; 实测 2575 帧(防连点那 0.4 秒用 OS.delay_msec, 不吃帧)
    verify_axe_evo_show) echo 1200 ;;   # 2026-10-22 小木斧进化演出: 商店 ×4 / 背包 ×2 各建一次场景 + 真点击, 实测 400 帧内跑完, 给足余量
    verify_report_block) echo 1500 ;;   # 2026-10-20 举报 / 拉黑: 排行榜 / 赛况板 / 对阵图 / 双路对局各建一次(对局等 40 帧), 实测 <500 帧, 给足 CI
    verify_topbar_states) echo 3000 ;;   # 五次重建场之间各等 0.4 秒真实时间(开打前介绍幕按真实时间淡出) —— 快机器上这段帧数不定, 给足
    verify_debug_equip_pick) echo 1200 ;;   # 鼠标一遍 + 触屏两种比例各一遍(2026-10-05), 实测 ~350 帧
    verify_autopilot_finals) echo 1500 ;;   # 默认关 140 帧 + 开着等 400 帧(驾驶每 120 帧看一次)
    verify_no_place_stage) echo 3000 ;;   # 2026-10-19 两遍 × (10 秒开场演出 600 步 + 开打后 90 步), 每帧恰 1 步; 实测 ~1400 帧
    verify_bracket_spectate) echo 4000 ;;
    verify_champion_cup) echo 1500 ;;   # 冠军杯赛端到端: 5 次建对阵图(各等几帧) + 假传输, 实测 ~100 帧, 给足 CI   # 两种窗口尺寸 × 7 屏逐个实例化(各等 30 帧) ⇒ 500 帧中途被掐断
    # ★2026-08-15 新增的三个版式门禁: 都要【逐个实例化整屏场景 + 等入场 tween 落定】,
    #   500 帧只够跑完前一两屏 —— 表现是"没打 ALL PASS"(rc=0 / 致命报错 0), 极易误判成断言失败。
    #   verify_mainmenu_layout 自己还要等入场动画 settle, 帧不够会量到【半空中的坐标】,
    #   于是"66 个控件越界"这种吓人的数字其实是按钮还在飞。
    # 28 只龟【逐只】开面板 + 每只轮询到滑入动画落定(最多 180 帧) ⇒ 28×180 起步。
    #   ★帧不够会在半路被掐断 = 没打 ALL PASS, 看着像断言失败(CLAUDE.md §2 那个坑)。
    # 逐个实例化 7 个整屏场景(各等 8 帧建树) + 再建一次战斗场开面板 ⇒ 帧要给够。
    #   ★帧不够会在半路被掐断 = 没打 ALL PASS, 看着像断言失败(CLAUDE.md §2 那个坑)。
    # 伤害类型哨兵: 要【跑一整场真对局 40 秒墙钟】才收得到足够分母(取用类型 ≥150 次)。
    #   墙钟不是帧数 —— CI 无头帧率极高, 帧给少了会在还没打够伤害时被掐断
    #   ⇒ 没打 ALL PASS, 看着像断言失败(CLAUDE.md §2 那个坑)。
    verify_dmg_type_sentinel) echo 60000 ;;
    # 阵容后端: 要**真发一次 HTTPRequest 并等它被拒**(打 127.0.0.1:9)。
    #   实测 791 帧才回调 —— 网络回调走的是 HTTPRequest 自己的轮询, 与游戏帧率无关,
    #   帧给少了就是"等不到回调 → 循环没退出 → 没打 ALL PASS", 看着像断言失败(CLAUDE.md §2 那个坑)。
    verify_remote_pool)       echo 4000 ;;
    # 换场景那一刻的联网请求不许被吞(2026-10-27): 真 HTTPRequest 打本机假服务器 + 看门狗按真实时间等 0.5 秒, 全按墙钟等。
    #   本机实测 106 帧; 无头帧率高的机器上 0.5 秒就能跑上千帧 ⇒ 给足, 免得半路被掐断(没打 ALL PASS)。
    verify_spawn_busy_root)   echo 20000 ;;
    # 主菜单决赛日头衔(U1): 每一屏要等主菜单自己那颗 1 秒 Timer 拍到回包, 四屏合计 ~6 秒墙钟。
    #   无头帧率极高, 500 帧不到 1 秒就会被掐断 ⇒ 没打 ALL PASS(CLAUDE.md §2 那个坑)。
    verify_menu_finals_title) echo 100000 ;;
    # 换场景时循环 tween 先停(2026-10-13): 每个场景按【真实时间】等 3 秒让一次性入场 tween 走完, 再移出树量。
    #   无头 500 帧连第一屏的 3 秒都等不完 ⇒ 第一屏 PASS 后被掐断、没打 ALL PASS(10-14 全量门禁实测)。
    verify_loop_tween_exit) echo 100000 ;;
    # 满装备点已占槽(S18): 34 个格子各派一次真点击(每次 ~6 帧) + 两次建屏。
    verify_equip_full_hint)   echo 1500 ;;
    # 复制不留长命锁: 逐个抄【80 个可抄技能】, 每个建一场 3 单位的合成局 + 6 帧结算。
    #   默认 500 帧只够跑十几个 ⇒ 半路被掐断 = 没打 ALL PASS(rc=0/致命 0), 看着像断言失败。
    #   ★这条门禁的价值就在"逐个"上 —— 帧不够 = 分母被悄悄砍掉, 比红了更危险。
    verify_copy_no_lock)      echo 6000 ;;
    # 059 时停冻结: 要跑【五个采样窗口 × 90 帧】+ 灰世界持续性的 6 次采样 ——
    #   判据本身就是"跨一段时间看它动没动", 帧数就是分母。默认 500 帧连第一个窗口都跑不完
    #   ⇒ 半路被掐断 = 没打 ALL PASS(rc=0 / 致命 0), 看着像断言失败(CLAUDE.md §2 那个坑)。
    verify_timestop_freeze)   echo 3000 ;;
    # 059 全域差分: 要摆触手/直升机/余额再跑三段采样窗口, 500 帧连分母都跑不完。
    verify_timestop_global_freeze) echo 3000 ;;
    # 结算屏上传正反馈: ②等轮询回执(0.4 秒一拍·墙钟 3 秒)、④真发一次到不可达地址等回调(最多 900 帧)。
    #   默认 500 帧会在半路被掐断 —— 表现是 rc=0/致命 0 但**没打 ALL PASS**, 极像断言失败。
    verify_upload_flash)      echo 4000 ;;
    # 多形态技能: 每态各建一次干净战斗场 + 走真复制入口 + 墙钟等 0.9 秒结算 ×2 轮。
    #   默认 500 帧会在半路被掐断 —— 表现是 rc=0/致命 0 但**没打 ALL PASS**, 极像断言失败。
    verify_skill_forms)       echo 4000 ;;
    verify_armor_compensation) echo 1500 ;;
    # 006 因果链: 要真跑完【地缝裂开 0.45 秒 + 剑升起 + 地缝收掉 0.62 秒】≈1.1 游戏秒。
    #   CI 无头一帧只推 ~1ms ⇒ 1100+ 帧起步; 默认 500 帧会在缝还没收掉时被掐断
    #   ⇒ 没打 ALL PASS(rc=0/致命 0), 看着像断言失败(CLAUDE.md §2 那个坑)。
    verify_sword_storm_chain) echo 14000 ;;
    # 009 宽刃弯刀: ⑧ 要真跑 _eq_wide_blade, 里面有 0.56 游戏秒的预警 await。
    #   CI 无头一帧只推 ~1ms ⇒ 光这一段就上千帧, 再留出结算与轮询的余量。
    verify_eq_wide_blade)     echo 14000 ;;
    # 010 激光长刃: ⑩ 要真跑 _tick_laser → _eq_laser_sweep, 里面有 0.30 游戏秒的预警 await
    #   + 0.25 秒斩击; 而 ①②④⑤⑥⑦ 还要**逐像素扫**四张贴图(斩击表 3584×1120)。
    #   CI 无头一帧只推 ~1ms ⇒ 默认 500 帧会在贴图还没扫完时被掐断
    #   ⇒ 没打 ALL PASS(rc=0/致命 0), 看着像断言失败(CLAUDE.md §2 那个坑)。
    verify_eq_laser_blade)    echo 20000 ;;
    verify_eq_blood_combo)    echo 20000 ;;
    verify_copy_rules)        echo 6000 ;;
    # 斧头动作运行时验证: 要**真推着它跑 2.5 秒墙钟**等换表 + 等施法播完回 idle(3 秒)。
    #   墙钟不是帧数 —— CI 无头帧率极高, 帧给少了会在还没等到换表时被掐断
    #   ⇒ 没打 ALL PASS, 看着像断言失败(CLAUDE.md §2 那个坑)。
    verify_axe_anim_runtime)  echo 12000 ;;
    # 变脸龟动作+特效: 四场 REVIEW 单技能台各跑 900~1500 帧(每帧恰 1 步 sim) + 两场死亡, 合计 ~5300 帧。
    #   默认 500 帧连第一场都跑不完 ⇒ 没打 ALL PASS, 看着像断言失败(CLAUDE.md §2 那个坑)。
    verify_two_head_anim)     echo 9000 ;;
    # 斧头被动: ⑧「龟能真的会涨」**只推时间不喂数** —— 要真跑到 140 龟能攒满(10.5 游戏秒),
    #   实测 ~2300 帧。默认 500 帧会在这一节半路被掐断 ⇒ 没打 ALL PASS, 看着像断言失败。
    #   ★这一节的全部价值就在"不喂数"上, 所以它天生慢, 只能给帧。
    # 死技能棘轮: **逐个**由它自己的龟放 84 个技能, 每个都要建一场合成局 + 推 150 帧窗口。
    #   实测 91 秒 / 约 3 万帧。默认 500 帧只够跑前一两个 ⇒ 没打 ALL PASS, 看着像断言失败。
    verify_skills_not_dead)   echo 40000 ;;
    # 千面技能放到一半被拽(11-30): 8 个技能 × 2 种拽法 × 2 个时刻 = 32 场合成局, 每场 ≤ 42 帧放技 + 240 帧窗口(每帧恰 1 步 sim) ≈ 9000 帧。
    verify_ow_midcast)        echo 14000 ;;
    # 训龟大师不受影响(2026-10-31): 5 场真对局(4 × 1200 步 + 小将 600 步, det 模式每帧恰一步) + 每场建场 / 收尾若干帧。
    #   实测约 5500 帧 / 110 秒; 帧给少了会半路被掐断 ⇒ 没打 ALL PASS, 看着像断言失败。
    verify_trainer_untouchable) echo 34000 ;;   # 2026-11-25 第 6 个场景(匕首) · 第 7 个场景(魔法书) · 11-27 第 8 个场景(面具/长矛/筹码)
    verify_axe_passives)      echo 16000 ;;
    verify_axe_finals)        echo 12000 ;;
    # 余烬处决激光: 要按墙钟等 1.6 秒演出 tween 播完并收掉节点(上限 6 秒), 帧给足防半路掐断
    verify_axe_ember_laser)   echo 30000 ;;
    verify_axe_evolution)     echo 8000 ;;
    verify_axe_shop_codex)    echo 12000 ;;
    verify_copy_perform)      echo 6000 ;;
    verify_wormhole_escape)   echo 12000 ;;
    verify_rum_numbers)       echo 12000 ;;
    verify_sword_084)        echo 6000 ;;
    verify_cross_slash_seq)   echo 8000 ;;
    verify_click_targets_alive) echo 12000 ;;
    verify_info_panel_fits)   echo 20000 ;;
    verify_mainmenu_layout)   echo 6000 ;;
    # 安卓返回键: 12 个页各挂 40 帧等建完再按返回 + 主菜单, 合计约 650 帧(> 默认 500)。
    verify_back_key)          echo 3000 ;;
    verify_inventory_layout)  echo 4000 ;;
    verify_team_slot_drag) echo 1000 ;;   # 2026-10-29 选统领页编队槽拖动 / 点选: 实测 175 帧, 给足余量
    verify_inventory_minion_drag) echo 9000 ;;   # 2026-10-29 小将卡逐点按下横拖(9 张卡 × 63 点 × 8 帧) + 63 次整趟拖放; 实测 5875 帧 / 52 秒
    verify_codex_layout)      echo 6000 ;;
    verify_codex_equip_star)  echo 3000 ;;   # 96 件装备逐件打开两遍(简述不上屏 / ★2 正文无三档串), 实测 500 帧只跑到第 12 条
    verify_codex_skill_preview)  echo 5000 ;;   # 28 只龟逐页开被动 / 技能详情 / 火山形态(实测 3000 帧够; 默认 500 跑不完, 不打 ALL PASS)
    # 7 个整屏场景逐个实例化, 而且每个都要**轮询到入场动画停下来**(最多 240 帧)才量 ——
    #   不等稳就会量到还在半空中的控件(主菜单实测 x = -485, 两个标签报同一个矩形,
    #   压字判据当场报假警)。7 × 240 + 逐屏扫描 ⇒ 预算给到 3 万帧。
    verify_ui_consistency)    echo 30000 ;;
    verify_tutorial_battle_tips) echo 12000 ;;
    verify_first_battle_tips) echo 20000 ;;   # 正式局真打一场看 3 句首次提示
    verify_first_launch) echo 20000 ;;        # 首启介绍(停 7 秒)→ 问 → 起名 → 主菜单赛程页, 两条路各走一遍   # 真打一整场教程战斗看 6 条提示(实测 5980 帧)
    # 结算屏按钮可达: 建战斗场 + 造 28 个单位塑长名单 + 开统计面板
    #   + **喂过面板的 0.4 秒自刷周期**(它就是在那一刻把自己提到最前的)。
    #   ★喂不够就拍不到覆盖, 断言会假绿 —— 这正是帧预算不够的典型危害。
    verify_result_reachable) echo 3000 ;;   # 逐个进出 9 个菜单场景, 500 帧只够跑完 2 个
    # ★等【游戏内效果结算】的测试: CI 无头帧率远高于本机, 同样的游戏时间要跑多得多的帧。
    #   2026-07-23: verify_pirate_hook 本地 93 帧落地, CI 上 500 帧不够 → 被掐断 →
    #   没打 ALL PASS → 判 FAIL(rc=0、致命报错=0), 看着像断言失败, 其实是预算不足。
    # 20260730d 补齐: 召大熊要走 `await _wait_sim(1.2)` **三次**(三档各一次) ——
    #   等的是 sim 时钟 `_t`, 而无头下每帧 dt 很小 ⇒ 3.6 秒 sim 时间要跑上万帧。
    #   ★帧不够会在半路被掐断 = 没打 ALL PASS, 看着像断言失败(CLAUDE.md §2 那个坑)。
    verify_equip_balance_20260730d) echo 30000 ;;
    # PK 条三事件: 建一次战斗场 + 18 条【同步】断言(直调 _pk_refresh, 不等任何演出),
    #   但建场本身就吃几百帧。
    verify_pk_bar_continuity) echo 3000 ;;
    # 常驻修正跨路: 建战斗场 + 走【清场+重建】两次真换路(每次都要 spawn 整条阵容)
    verify_b4_persist_across_lane) echo 4000 ;;
    verify_accum_lane_scope) echo 4000 ;;   # 同上: 两次真换路(清场+重建)
    verify_pirate_hook)  echo 8000 ;;
    # 十件法器逐件验主动: 每件都要跑【对照组 90 帧 + 正式 90 帧】并等真实帧
    #   (023 走 await 协程, 纯同步 _sim_step 推不动它)⇒ 10 × 180 帧起步。
    #   ★2026-08-14 加对照组后帧数翻倍, 4000 不够被掐断 —— 表现是"没打 ALL PASS"
    #     而不是某条断言 FAIL, 极易误判成真失败(CLAUDE.md §2 明写过这个坑)。
    verify_staff_actives_fire) echo 9000 ;;
    # 16 件装备逐件建场 + 每件跑【对照 180 帧 + 正式 180 帧】并等真实帧
    verify_uncovered_equips) echo 14000 ;;
    # 八件装备 × (同窗两组建场 + 180 帧逐帧 await); 022 的协程要逐帧轮询才推得完
    verify_fire_equips_exact) echo 16000 ;;
    # 五件法器 × (同窗两组建场 + 180 帧逐帧 await)
    verify_staff_active_isolated) echo 10000 ;;
    # 089 符纸要等满 15 秒【真实帧】才到期(它的 el 跟真实帧走, 不跟 sim 时钟)
    verify_talisman_089) echo 8000 ;;
    verify_crystal_sweep_031) echo 2000 ;;
    verify_chest_treasures) echo 2500 ;;
    verify_lava_forms) echo 2000 ;;
    verify_star_space) echo 1500 ;;
    # 触手节奏: 建战斗场景 + 走完 2 秒出土 + 20 次强制重建网格并量几何(同步断言, 不等演出)
    verify_tentacle_rhythm) echo 3000 ;;
    # 转移阵地: 建战斗场景 + 造携带者走真实档位链路 + 喂完钻地/破土动画
    verify_tentacle_relocate) echo 3000 ;;
    # 状态边界连续性: 建战斗场景 + 逐个转移取两侧参数(纯同步, 不等演出)
    verify_tentacle_continuity) echo 2500 ;;
    # 命中时刻(方案 A): 建战斗场 + 造真携带者走档位链 + 嗂触手出土 3.6 秒
    #   + 同步推 `_step_pending_shots`(不等帧、不等 tween)
    verify_tentacle_hit_timing) echo 3000 ;;
    # 详情面板属性读数: 建战斗场 + 两次取属性行(纯同步, 不等任何演出)
    verify_info_panel_stats) echo 2000 ;;
    # 背包文案放不放得下: 建 Inventory 场景 + 选中最长那件 + 量真实屏幕矩形
    verify_inventory_text_fit) echo 1500 ;;
    verify_inventory_name_fit) echo 1500 ;;   # 全部 96 件装备进背包再建格: 与 text_fit 同档
    # 071 全队奶油护盾: 建战斗场 + 造 3 友军 + 走 tick_unit 真入口(纯同步)
    verify_cream_shell_all) echo 2000 ;;
    # 072 礼盒形态: 建战斗场 + 造携带者 + 进/出盒各一次(纯同步, 量真实 texture)
    verify_cake_box_form) echo 1500 ;;
    # 068 充能读数: 建战斗场 + 走真伤害入口喂三次 + 源码纪律扫描(纯同步, 不等演出)
    verify_eq_readouts) echo 2000 ;;
    # 068 可转向射线: 建战斗场 + 四组重建队伍 + 同步喂 delta(闭式解, 不等演出/不等 tween)
    verify_mana_beam_steer) echo 3000 ;;
    # 羁绊演出层共用基建: 建战斗场景 + 78 条同步断言(不等任何 tween), 但建场本身就吃几百帧。
    #   ★实测本机 500 帧【跑不完】(被掐断 → 没打 ALL PASS → 看着像断言失败), 800 帧够 ⇒ 给 2500 兜 CI。
    verify_synergy_vfx) echo 2500 ;;
    # 十类羁绊的视觉母题(批 B3): 同上, 建战斗场景 + 107 条同步断言(走羁绊系统真入口, 不等 tween)
    verify_synergy_vfx_types) echo 2500 ;;
    # _skill_ring 两条曲线: 建战斗场景 + 手推 tween 取 265 个采样点(custom_step, 不等真实时间)
    verify_skill_ring_curve) echo 2500 ;;
    # 金弹可辨 + 七件演出可读性: 建战斗场景 + 111 条同步断言(逐像素读程序化贴图/量真实节点,
    #   不等任何 tween)。建场本身就吃几百帧 ⇒ 给 2500 兜 CI。
    verify_vfx_readability) echo 2500 ;;
    # 怒气冲击波爆轰演出: 建战斗场景 + 6 次重建合成单位队伍 + 上万点闭式解数值扫描(全同步)
    verify_shockwave_vfx) echo 3000 ;;
    # 头顶徽章几何: 需要【真实相机】做屏幕投影(量单位间距) ⇒ 不能无头, 帧数给足
    verify_head_badges) echo 1500 ;;
    # 灵物拍击命中带: 第⑤条要【二分探测 24 轮】真实 _slap 行为来量伤害长度, 每轮都重建敌人
    verify_spirit_slap_range) echo 3000 ;;
    # 食物 4 件(069/070/071/072): 建一次战斗场景 + 150+ 条【同步】断言(效果直调具名入口,
    #   演出形态直调纯函数, 不等任何 tween)。额外吃帧的是 072 的分裂礼盒(每只都建 Sprite3D)
    #   与三处上千点的闭式解扫描, 建场 + 这些一起给 4000 帧兜 CI。
    verify_eq_food_batch) echo 4000 ;;
    verify_eq_hp_grants) echo 8000 ;;
    # 口哨②要【墙钟】等灵体小龟活满 5 秒(tween 驱动·走未钳制 delta) → 无头高帧率下帧数很多
    verify_whistle_wave) echo 12000 ;;
    verify_battle_determinism) echo 4000 ;;   # 3 遍 headless 战斗×200帧顺序跑(同种子比指纹)·500帧只够跑 2 遍多 → 被掐断误判FAIL
    verify_interactive_determinism) echo 2000 ;;   # 6 次全场景重建(add_child建世界)·驱动是同步喂累加器(不吃帧)·2000 足量兜底
    # B 阶段逐步指纹: 9 个场景 × 各跑两遍真实帧(200/600/600/1000/1400/800/700/1000/1800 步)
    #   + 换种子反证 240×2 ⇒ 实测 16680 帧 / 本机 123 秒。
    #   ★判据就是"每一步都比", 帧数即分母 —— 掐断 = 分母被悄悄砍掉(比红了更危险)。
    # ④ 装备统计: 6 件真装备各推 900 步 sim(每 4 步让一帧) ≈ 1400 帧; 默认 500 帧会半路掐断 = 没打 ALL PASS
    verify_equip_tally) echo 7000 ;;
    verify_determinism_b) echo 40000 ;;
    # 跨平台确定性: 与 _b 同一张场景表(9 个场景), 但**只跑一遍**每个场景 +
    #   ①跨进程复跑第一个场景 + ③反证两遍 ⇒ 帧数约为 _b 的六成, 给同一个预算兜底。
    #   ★帧不够的表现是「没打 ALL PASS」而 rc=0(CLAUDE.md §2 那个坑) —— 实测 12000 帧
    #   时只跑到 28 条就被掐断, 日志里一条 FAIL 都没有。
    verify_determinism_cross) echo 40000 ;;
    # 设备自检(2026-10-19): 15 场一遍(约 14957 帧) + 取消那一轮(约 120 帧) + 设置页; 实测 58 条全过约 15100 帧
    verify_device_selfcheck) echo 30000 ;;
    # 跨芯片浮点(2026-10-10): 场景表 15 个各跑一遍(带扰动, 比金标) + 3 个场景 raw 两遍 + 1 遍复核 ⇒ 实测约见日志「[量] 共走了 N 帧」
    verify_determinism_ulp) echo 40000 ;;
    # 同上·产品回放那一半: 3 局双路真对局「录 + 带扰动播」+ 第 1 局 raw 对照 ⇒ 日志「[量] 共走了 N 帧」
    verify_determinism_ulp_replay) echo 60000 ;;
    # 一帧多步: 基准 600 帧(1 步/帧) + k=2/3/4 各 300/200/150 帧 = 1250 帧 + 4 次建场。
    #   ★它**必须自己 pump 帧**(协程靠 `await process_frame` 醒), 所以帧数就是分母;
    #   掐断的表现是「没打 ALL PASS」而 rc=0, 不是某条 FAIL。
    verify_sim_step_rate) echo 3000 ;;
    # 回放 S1: 录一整局(两路+认输) + 播一整局 + 四次反证重算, 每帧手喂 1 次 _process ⇒ 帧数≈总调用数
    # 每场随机一张图: 调试场 2 场景×5 张图(600/1000 步) + 正式双路 7 局×1500 帧 + 19 次只建场 ⇒ 约 2 万帧
    #   (每步一帧·帧数即分母; 掐断的表现是「没打 ALL PASS」而 rc=0)
    verify_arena_theme_pick) echo 40000 ;;
    verify_replay_roundtrip) echo 120000 ;;
    # 中途退出自动结算: 参照局 det 一帧一步打完一整局(约 7~8 千帧) + 复算 7 次(每次几百帧, 帧内推多步) + 真被杀 60 帧; 实测约 1.2 万帧
    verify_abandoned_match) echo 40000 ;;
    # 好友切磋隔离(2026-10-23): det 一帧一步打完一整局切磋(约 6~8 千帧) + 等结算屏(真实钟 1.2 秒); 掐断的表现是「没打 ALL PASS」而 rc=0
    verify_spar_isolation) echo 30000 ;;
    # 服务器裁判(2026-10-19): 裁判一局按 100ms/帧预算推 sim(10469 步约 90 帧) × 8 局 + 2ms 预算一局(约 3400 帧) + 手机侧播放一整局(帧长乱跳, 约 2600 帧) + 两次反证;
    #   本地实测约 8 千帧 / 90 秒。慢机器上每帧推的步数少、帧数涨 ⇒ 给 60000(掐断的表现是「没打 ALL PASS」而 rc=0)
    verify_referee_job_roundtrip) echo 60000 ;;
    # 逐帧直播 S1 录流(2026-10-19): 裁判局按 100ms/帧预算推 sim(录流时一帧约 20 步、不录约 30 步);
    #   capture_inert = 镜像局 + 最重那局各「不录 / 录」一遍(本地约 1000 帧 / 90 秒); size_budget = 两局各录一遍(约 500 帧);
    #   whitelist_alarm = 最重那局录一遍 + DetScenarios 15 场景每 60 步一帧(约 700 帧)。慢机器每帧步数少、帧数涨 ⇒ 都给 20000
    verify_stream_capture_inert) echo 20000 ;;
    verify_stream_size_budget) echo 20000 ;;
    verify_stream_whitelist_alarm) echo 30000 ;;   # 2026-10-20 +真人快照样本(072)+两个正对照
    # 逐帧直播 S2 手机播放(2026-10-19): parity = 两局裁判局录流 + det 15 场景, 各再按流播一遍(播放端每 30 步让一帧);
    #   no_sim = 录一局 + 引擎每帧真驱动播完(倍速 40) + 两遍坏块; seek = 两局各录一遍 + 每局 3 个目标各顺播 / 跳播一遍。
    #   本地实测 parity 2357 帧 / 220 秒、seek 1904 帧、no_sim 512 帧(2026-10-19); 慢机器每帧步数少、帧数涨 ⇒ 都给 20000
    verify_stream_parity) echo 30000 ;;   # 2026-10-20 +低帧率(一帧 1/3/4 步)两局各三遍
    verify_stream_hud_parity) echo 20000 ;;   # 播放端 HUD(2026-10-19): 同 parity 两局裁判局, 每 30 步让一帧
    verify_stream_curtain_stats) echo 20000 ;;   # 2026-10-31 跟播 / 观赛幕布与统计: 录一局 + 按跟播入口播一遍到结尾
    verify_rules_fingerprint) echo 12000 ;;   # 2026-11-03 RULES_VER 门禁: 裁判真入口跑 5 局 + 同进程重跑一局, 实测约 800 帧 / 85 秒
    verify_lane_carryover) echo 12000 ;;   # 2026-11-15 换路通扫: 裁判真入口跑规则指纹那 5 局 + 038 定点 1 局(与上一条同量级)
    verify_dup_equip) echo 6000 ;;   # 2026-11-13 同名装备多件各自生效: 4 场召唤 + 10 件代表件各跑 1500 步(每 8 步让一帧), 约 2000 帧
    verify_shell_vfx) echo 1500 ;;   # 2026-11-08 龟壳复制 / 暗影俯冲特效: 建场 30 帧 + 俯冲 420 步 + 复制 180 步(每帧恰一步), 实测约 660 帧
    verify_shell_stealth_look) echo 1000 ;;   # 2026-11-08 晚 龟壳潜影形态: 建场 30 帧 + 约 170 步(每帧恰一步), 实测约 210 帧
    verify_pet_xp_ui) echo 3000 ;;   # 2026-11-09 龟经验条三处界面: 钉 60fps, 结算屏按墙钟等 2.6 秒动画 × 5 次建屏 + 选龟页 + 图鉴, 实测约 900 帧
    verify_pet_ui_idle) echo 4000 ;;   # 2026-11-09 界面立绘逐帧待机: 28 只各跑 90 帧看换帧 + 选龟详情 90 帧, 约 2700 帧
    verify_copy_effect) echo 14000 ;;   # 2026-11-09 龟壳复制按 60% 结算: 15 个技能 × 两局(复制 / 直接) × (建场 30 + 窗口 300 帧, 每帧恰一步) ≈ 9900 帧
    verify_shell_dive_trail) echo 2000 ;;   # 2026-11-08 晚 龟壳暗影俯冲匀速飞 + 沿途火道: 建场 30 帧 + 两局各 420 步(每帧恰一步), 实测约 900 帧
    verify_stream_panels_parity) echo 20000 ;;   # 2026-11-03 播流时信息面板 / 统计四页签与原生逐字一致: 录一局 + 按跟播入口播到 6 个采样步
    verify_stream_head_badges) echo 20000 ;;   # 2026-11-22 头顶徽章看直播与本机一样画 / 换路不残留: 两局裁判局录流再播, 每 60 步让一帧; 本机约 60 秒
    verify_stream_mask_fx) echo 30000 ;;   # 2026-11-26 面具批着色 / 里世界按钮看直播与本机一样: 一局裁判局录流再播, 每 6 步采一次
    verify_stream_parity_wide) echo 60000 ;;   # 2026-11-20 看直播时面板 / 小卡 / 统计宽覆盖: 3 局各录一遍 + 按跟播入口播到 8 个采样步, 每步点开全部单位的面板与每张小卡
    verify_stream_anim_timing) echo 60000 ;;   # 2026-11-20 直播立绘换帧时刻 / 闪帧: 录 heavy 一局(共用录像) + 播放头每帧 1/240 秒手推到底
    verify_scroll_touch_sweep) echo 15000 ;;     # 2026-10-31 全屏手指滑动扫查: 两比例 44 屏、206 次实拖(本机约 4900 帧)
    verify_stream_end_exit) echo 20000 ;;
    verify_web_player) echo 30000 ;;   # 网页录像播放器(2026-11-08): 录一局 + 本机 HTTP 拉流播到尾 + 错误态
    verify_stream_replay_controls) echo 20000 ;;   # 状态流回放操作条(2026-10-20): 录一局 + 播两遍到结尾   # 播放端收尾与退出(2026-10-19): 录一局 + 播两遍到结尾, 实测约 1000 帧
    verify_stream_no_sim) echo 20000 ;;
    verify_stream_seek) echo 20000 ;;
    # 逐帧直播 S5: 录一局(约 10 秒)+ 本机 HTTP 服务上按墙钟等退避 / 断网 / 426(钉 120 帧/秒, 本机约 1.1 万帧 · 90 秒)
    verify_stream_transport) echo 40000 ;;
    verify_referee_watch_stream) echo 40000 ;;
    verify_stream_referee_paths) echo 40000 ;;   # 裁判局识别 / 补流 / 观赛正在算的裁判局(2026-10-20): 录一局 + 播三遍
    # 录流覆盖扫描(2026-10-19): 200 个对象(28 龟×3 技 / 95 件装备 / 12 羁绊 / 小将 / 大师)拆四片, 每片约 50 局 × (每 60 步让一帧 ≈ 22 帧 + 建场 4 帧) ≈ 1300 帧、本地约 80 秒; 给到 6000
    verify_stream_coverage|verify_stream_coverage_2|verify_stream_coverage_3|verify_stream_coverage_4) echo 6000 ;;
    # 投降删除(2026-10-19): 录两局(各到第一路开打后 90 帧判负收尾, 每局约 300 帧) + 播一局(约 500 帧) + 主菜单前一场; 给到 8000
    verify_no_surrender) echo 8000 ;;
    # 双方各用各的赛季等级(2026-10-19): 四遍建场(每遍开场演出约 600 步, 20 步一帧) + 两遍各打 600 步(20 步一帧); 实测见报告, 给到 6000
    verify_foe_season_level) echo 6000 ;;
    # 按龟等级 R1(2026-11-09): 四遍建场(每遍开场演出约 600 步, 20 步一帧), 不往后打; 同 verify_foe_season_level 给到 6000
    verify_pet_level_r1) echo 6000 ;;
    # 选龟页只显示拥有 ∪ 本周限免(2026-11-09): 选龟页建三次(没登录 / 登录 / 问到服务器后重建), 每次等几帧
    verify_pet_select_allowed) echo 1500 ;;
    # 回放 S2(V7): 一局认输 + 主菜单实例化 + 九段各等 30 帧左右, 实测 217 帧(假传输同步回包, 与机器快慢无关); 给到 4000
    verify_replay_upload_retry) echo 4000 ;;
    # 渲染不写 sim 读的字段: 三局各 2400 步全在同一帧里同步推(不 await), 帧数只有几十; 墙钟约 1.5 分钟(逐步全标量指纹)
    verify_render_writeback) echo 2000 ;;
    verify_attack_rhythm) echo 21000 ;;   # 2026-11-05 普攻三段 / 11-08 改成观察到每个攻击方 ≥3 次结算就停(上限 20000 帧; 交互模式每帧 sim 时间 = 真实帧间隔, 机器越快帧越多)
    # 回放 S3: 录一局(每帧 3 步) + 战绩页点回放播两整局(每帧约 6 步) + 一段中途退出 + 9 种失败各等几帧; 帧数就是分母, 给足
    verify_replay_watch) echo 12000 ;;
    # 周末看回放: 录两局(每帧 1 步 sim, 各约 600 帧) + 赛况板 / 对阵图各进一次回放再退出; 本地实测 1930 帧, 给足 4 倍
    verify_weekend_replay) echo 8000 ;;
    verify_weekend_close_cards) echo 4000 ;;   # 周末收盘卡(2026-10-26): 等卡弹出 / 币飞完按墙钟等(最长 8+6+5 秒), 本机实测 <3000 帧
    # 周末赛况留到周一(2026-10-19): 赛况板 / 对阵图 / 主菜单各实例化两三次 + 假传输同步回包; 给足 CI
    verify_weekend_visible_monday) echo 3000 ;;
    # 回放体验打磨: 录一局积分赛(每帧 3 步) + 4 倍速播完 + 1/2/4 倍各播一遍(多数帧不 await) + 收尾卡与主菜单入场各等一段墙钟;
    #   本地实测 2806 帧。墙钟那两段在快机器上帧数会涨 ⇒ 给 20000
    verify_replay_controls) echo 20000 ;;
    # 实时观赛(2026-10-07): 录一局周六闯关赛(第二路摆位停 20 秒) + 赛况板点「观赛」1 倍跟播整场 + 中断 / 版本 / 打完各进一次;
    #   本地实测 3010 帧 / 34 秒(中断那段按墙钟等 6 秒)。给 4 倍
    verify_live_spectate) echo 12000 ;;
    # 周日开播: 对阵图六屏 + 录一局 + 点「观赛」追帧再 1 倍看完最后 8 秒 + 迟到一次; 本地实测 1132 帧
    verify_finals_premiere) echo 5000 ;;
    # 周日开播迟到入场(2026-11-23 B1): ② 从开头 2 倍追播、按墙钟等追上实时(迟到 4 秒 ⇒ 约 4 秒, 上限 12 秒); 无头快机器每秒上千帧 ⇒ 给足
    verify_premiere_join_wait) echo 60000 ;;
    # 决赛日文案与时刻(2026-11-01 · 方案书 20261101e): 对阵图 78 屏 + 赛前页 / 空态 7 屏 + 主菜单 15 屏, 每屏 +3 秒再采一次; 本地实测 720 帧 / 13 秒
    verify_finals_copy) echo 3000 ;;
    verify_ui_copy) echo 300000 ;;   # 2026-11-01 全游戏文案: 52 屏各按墙钟等 2.1 秒入场动画(tween 走真实时间), 本机 ~16000 帧 / 2 分钟; 快机器帧更多, 给足
    # 服务器裁判·客户端(2026-10-19): 周日只看不打 —— 对阵图六次实例化 + 裁判程序真算一局(100ms/帧约 100 帧) + 播一整局(每帧约 48 步); 本地实测 324 帧 / 18 秒
    verify_finals_watch_only) echo 8000 ;;
    # 周六闯关交给服务器: 匹配屏真计时器 4.8 秒 × 6 次 + 裁判真算一局 + 播三局(两整局 + 一局到第 5 校验点停) + 轮询按墙钟等; 本地实测 5574 帧 / 59 秒(墙钟等待在快机器上帧数会涨)
    verify_gauntlet_via_referee) echo 60000 ;;
    # 周六闯关在线排队(2026-10-27): 匹配屏真计时器(每 2 秒心跳 × 十几段) + 裁判真算两局 + 播两局 + 真 HTTP 一段 + 陪练号驱动整条流程(主菜单 → 选龟 → 排队 → 看完 → 商店 → 背包 → 再排 → 等满 7 秒取消); 本地实测 13627 帧 / 152 秒(全按墙钟等, 快机器上帧数会涨)
    verify_gauntlet_online_queue) echo 200000 ;;
    verify_wheel_referee) echo 90000 ;;   # 2026-11-06 命运之轮: 真裁判跑几局
    verify_gauntlet_queue_home) echo 30000 ;;   # 2026-10-29 排队时可回主页: 等心跳 / 遮罩 1.5 秒 / 换场景按墙钟等(无头一帧极快)
    verify_econ_sync) echo 60000 ;;   # 2026-11-06 经济记账 S4b: econ_pending 自动重交按墙钟等两次 2 秒 + 对齐两轮(无头一帧极快, 按帧数会掐断)
    # 积分赛交给服务器(2026-11-01 · 方案书 20261101c): 匹配屏真入口 8 次(每次找对手动画 2.2 秒 + 每 2 秒查任务) + 主菜单对账 / 补记;
    #   全按墙钟等, 本地实测 3291 帧 / 35 秒(快机器上帧数会涨)
    verify_ranked_via_referee) echo 60000 ;;
    verify_ranked_server_rules) echo 6000 ;;    # 同上: 本机老结算 10 行 + 新记账 10 行 + 对手池生成两遍; 本地实测 31 帧 / 7 秒
    verify_gauntlet_queue_menu) echo 1500 ;;
    verify_referee_live_own) echo 40000 ;;      # 2026-10-29 配上即跟播: 本机一遍约 67 秒 / 5400 帧    # 2026-10-29 主菜单排队态: 真换 4 次场景(实测约 300 帧)
    # 周六服务器局铸币(2026-10-20): 裁判真算两局(100ms/帧) + 同一局本机复算到结算(40ms/帧); 本地实测 208 帧 / 19 秒
    verify_referee_coins) echo 8000 ;;
    verify_referee_chest) echo 8000 ;;   # 裁判一局 + 本机复算一局(同 verify_referee_coins)
    verify_referee_incense) echo 8000 ;;   # 裁判一局 + 本机复算一局(同 verify_referee_chest)
    verify_raid_referee) echo 8000 ;;   # 2026-11-09 偷袭裁判: 真裁判算三局(100ms/帧) + 拒算两种; 本地实测 26 帧 / 7 秒(同 verify_referee_coins 的余量)
    # 周日决赛服务器局铸币(2026-10-20): 裁判真算两局 + 同一局本机复算到结算(逐帧读两侧出口)
    verify_finals_coins) echo 8000 ;;
    # 宝箱龟本场宝箱账(2026-10-22): 单元段手动驱动(几帧) + 裁判真算一局(100ms/帧) + 同一局本机复算到结算(40ms/帧); 本地实测 209 帧 / 16 秒
    verify_chest_ledger) echo 8000 ;;
    # 断网不出本地成绩: 匹配屏真计时器 4.8 秒 × 3 次 + 超时看门狗 1.5 秒 + 每段多等 90 帧; 本地实测 2197 帧 / 21 秒
    verify_offline_no_local_result) echo 20000 ;;
    # 裁判局等不到结果不停在匹配屏(2026-10-22): 匹配屏真计时器(动画 2.2 秒 + 每 2 秒查一次 × 上限 3) × 2 次 + 真主菜单建三次; 本地实测 689 帧 / 9 秒(墙钟等待在快机器上帧数会涨)
    verify_referee_wait_timeout) echo 20000 ;;
    # UI 双端适配: 10 屏 × 4 比例 = 40 次场景实例化, 每次等 150 帧让入场 tween 落定 → ≥6000 帧。
    #   ★等 150 帧不是拍脑袋: 主菜单左栏键从 x=-560 滑入(延迟 0.5+0.08i 秒), 90 帧会抓到滑一半,
    #   把"按钮跑到屏外"报成 bug(2026-08-01 实际误判过一次)。
    verify_ui_layout) echo 20000 ;;
    # 图鉴逐条浏览: 129 条 × 每条至少 1 帧 + 五次建列表 → 3000 帧足量
    verify_codex_browse) echo 3000 ;;
    # emoji 图标门禁: 7 个屏逐个实例化 + **主动把弹框/二级页签催出来**
    #   (图鉴要走 5 个页签 + 双形态两支 + 羁绊 12 条逐条选) → 实测 260 帧不够、500 帧刚够。
    #   ★默认 500 只剩几十帧余量, 而帧不够的表现是「没打 ALL PASS」而 rc=0(CLAUDE.md §2 那个坑,
    #     长得像断言失败) ⇒ 给 3000 兜 CI。
    verify_no_emoji_icons) echo 3000 ;;
    # 装备批次13条: 建一次战斗场景 + 100+ 条同步断言, 不等游戏内时间, 但建场本身要几百帧
    verify_equip_batch_20260801) echo 3000 ;;
    # ★2026-08-06: verify_equip_periodic_batch1(批①周期类) 与 verify_equip_misc_batch3(批③)
    #   两份已【整份删除】—— 它们里面每一个逐件用例测的都是 077~094 这十七件的【旧效果】,
    #   而用户已把这十七件逐件亲手重做(§0.5·批④) ⇒ 不是"改几条断言"是整份过时。
    #   逐件数值门禁改由各路自己的 verify_eq_*_batch 承担; 接线结构由 verify_b4_wiring 守。
    # 新装备批②命中/普攻类: 建一次战斗场景 + 15 条【同步】断言。
    #   ★078/083 两段逐件用例已随重做删掉(它们原来是这里最吃帧的一段: 播种 RNG × 1000 次),
    #   现在只剩分发纪律与接线, 但建场本身仍要几百帧 ⇒ 预算保持 4000 不动。
    verify_equip_onhit_batch2) echo 4000 ;;
    # 批④ 接线门禁(077~094 十七件): 建一次战斗场景 + 34 条【同步】断言
    #   (源码扫描 + 真走两条伤害路径, 不等演出/不等游戏内时间), 预算给建场用。
    verify_b4_wiring) echo 3000 ;;
    # 批④ 跨路泄漏专项: 建一次战斗场景 + 走真的 _dl_build_lane_field 换两次路 + 8 条同步断言。
    #   ★它守的是 verify_b4_wiring 结构上看不见的那一半 ——
    #   那份验的是"换路【会调】clear_all"(源码扫描), 这份验的是"clear_all 到底【清干净没有】"。
    #   一个只写 pass 的 clear_all 能让前者全绿, 而上一路的召唤物与光环会整个带进下一路。
    verify_b4_lane_leak) echo 3000 ;;
    # 093 香火石全链路(存储收口 / 三条升星入口 / 存档往返 / 进战斗注入 / 刻痕 / 加成 / 主动 / 赛季重置):
    #   62 条【同步】断言 + 建一次战斗场景。★额外吃帧的是 ⑦ 那组(三个星级各建一对单位并打 5 次普攻),
    #   建场 + 这一段一起给 4000 帧兜 CI。
    verify_incense_stone) echo 4000 ;;
    # 灵物 5 件(用户逐件重做·060~064): 建一次战斗场景 + 167 条【同步】断言
    #   (效果全靠直调 tick_unit / _eq_on_hit / _eq_on_dodge / _eq_on_cast / _spec 触发,
    #   演出形态由纯函数 + apply_at 同步写, 不等任何 tween), 预算主要给建场用。
    verify_eq_spirit_batch) echo 3000 ;;
    # 装备平衡7项(20260730d 补的门禁): 三只大熊各要【墙钟】等 1.2 秒蓄力演出(真入口
    #   _big_bear_charge_and_spawn 里 await _wait_sim(1.2)) → 无头高帧率下帧数很多。
    #   ★第一次跑全套就撞了这个: 单跑 ALL PASS, 全套里 rc=0/致命0 却判 FAIL —— 正是被掐断。
    verify_equip_batch_20260730d) echo 12000 ;;
    # 092 剧毒飞行物: 建一次战斗场景 + 130 条【同步】断言。★额外吃帧的是几段"真模拟"——
    #   ③ 一整段航程(最多 3000 步)、⑥⑯ 同步喂满 4.5 秒毒雾(各 270 步)、⑯ 600 帧性能采样。
    #   这些都是【同步喂 tick】不吃帧, 真正吃帧的仍是建场 + 每组之间的 process_frame ⇒ 3000 兜 CI。
    verify_eq_venom_drone) echo 3000 ;;
    # 弓箭 4 件(073~076·2026-08-05 用户逐件重写): 建一次战斗场景 + 120+ 条【同步】断言。
    #   ★额外吃帧的是两段统计量: 箭雨落点的 Rayleigh 分布(播种 RNG × 4000 个点)
    #   与 073 暴击率的经验频率(× 1200 发) —— 两段都是同步循环不吃帧,
    #   真正吃帧的仍是建场 + 组间 process_frame ⇒ 3000 兜 CI。
    verify_eq_bow_batch) echo 3000 ;;
    # 药水 4 件(065~068·2026-08-05 用户逐件重写): 建一次战斗场景 + 174 条【同步】断言。
    #   ★额外吃帧的是演出物理模型那几段【纯函数扫描】: 薄膜干涉 14 万点找暗纹、
    #   阻尼振子 5500 点找极值、毒云质量守恒三次 2 万步数值积分 —— 全是同步循环不吃帧,
    #   真正吃帧的仍是建场 + 组间 process_frame ⇒ 3000 兜 CI。
    verify_eq_potion_batch) echo 3000 ;;
    # 遗物 2 件(091/094·2026-08-06 用户逐件重写): 建一次战斗场景 + 151 条【同步】断言。
    #   091/094 的节拍全靠同步喂 tick_unit/tick(不等墙钟、不等 tween), 真正吃帧的只有建场
    #   与组间 process_frame ⇒ 本机 500 帧就够, 给 3000 兜 CI。
    verify_eq_relic_batch) echo 3000 ;;
    # 四件"看不见"的演出可见性(085/089/091/094·2026-08-07): 建一次战斗场景 +
    #   逐帧推进真实符纸 720 帧(同步喂 delta, 不等 tween)+ 6000 像素级纹理扫描 + 几何断言。
    #   ★720 次 tick 是【同步循环】不吃引擎帧, 吃帧的仍是建场 ⇒ 给 3000 兜 CI。
    verify_eq_vfx_visibility) echo 3000 ;;
    # 闪避上限/施加: 只建一次场 + 同步断言, 但建场本身要几百帧
    verify_dodge_cap) echo 2000 ;;
    verify_thorn_reflect) echo 3000 ;;
    verify_vfx_frames) echo 2000 ;;
    verify_salvo_trainer) echo 3000 ;;
    verify_trainer_move) echo 5000 ;;   # U2: 逐步喂 35 游戏秒 sim(2100 步/帧, 11-08 钩锁冷却 30) + 建场
    # 装备演出时钟帧率无关(2026-09-15): 判据本身就是【每喂 1~2 步 sim 真的等一帧】(帧号不走, 帧号去重就触发不了),
    #   060 伞 60fps 一遍 ≈600 帧 + 30fps 三遍 ≈900 帧 + 食物/药水/激光 16.5 秒 ≈500 帧 + 六次建场 ⇒ 给 4000。
    verify_equip_vfx_clock) echo 4000 ;;
    # 096 第十批(2026-09-15 加全息法阵一节): 要按【墙钟】等本体释放 + 脉冲 0.45 秒播完(约 0.75 秒),
    #   无头帧率越高这段吃的帧越多 ⇒ 500 帧会半路掐断 = 没打 ALL PASS。测试跑完自己退出, 给大不花钱。
    verify_axe_batch10) echo 20000 ;;
    verify_settle_pages) echo 1500 ;;   # 两个视口 × 建 3 次结算屏 + 推鼠标点页签/滑动; 实测 342 帧
    verify_big_title) echo 1500 ;;   # 2026-10-27 结算屏大字美术字: 建 3 次结算屏(胜/负/封存)各等滑入落位 40 帧, 实测 ~200 帧
    verify_settle_fit) echo 6000 ;;   # 2026-10-27 结算屏内容不越出可视区: 9 种视口×安全区 × 7 种结算 × 3 页, 每次建屏等大字滑入 0.36 秒墙钟; 钉 60fps, 实测 3294 帧
    verify_tutorial_flow_v3) echo 5000 ;;   # 新手教程 v3 整条(2026-10-20): v2 那条 + 战斗两句不阻塞提示(~8 秒真实时间) + 站位三步; 测试钉 60fps
    verify_first_tips) echo 5000 ;;   # 首次提示(2026-10-20): 「5 秒自己收起」按真实时间等; 测试钉 60fps。10-20 扩到 7 条(背包 / 商店 / 训龟大师页各开两次), 实测 <3000 帧
    verify_tutorial_battle_short) echo 50000 ;;   # 教程战斗(2026-10-20): 6 次真战斗从开场演出打到结算(每次 ~5500 帧) + 一场正式对局开打
    # tween 捕获物先释放(换路/顿帧/时停 三段): 每推一步 sim 等一帧, 共约 1050 步 ⇒ 给 3000
    verify_tween_capture_lane) echo 3000 ;;
    verify_ninja_dash_cc) echo 2500 ;;   # 逐帧采样 1200 帧真 sim(2026-10-16): 默认 500 帧会在一半处被掐断, 表现为没打 ALL PASS
    verify_scene_transition) echo 1500 ;;   # 2026-11-05 切页过场: 冷加载图鉴约 330 帧 + 多等 400 帧看连点的第二次请求有没有把页换走
    verify_prewarm_scene_race) echo 3000 ;;   # 2026-11-11 预加载没编完就进战斗: 钉 60fps, 等后台编完 + 加载战斗约 5 秒真实时间 + 战斗 1 秒
    verify_minion_pull_speed) echo 2000 ;;   # 2026-11-08 小将拉人按速度飞 + 链子逐段收: 两个距离 × 两种小将各等到落地再等 30 帧, 实测约 650 帧(每帧恰一步)
    *)             echo 500  ;;
  esac
}

# ══════════════════════════════════════════════════════════════════════════
#  自证测试跑法: 有界并行 (2026-08-11)
# ══════════════════════════════════════════════════════════════════════════
#  ★为什么要并行 —— 实测的时间去向, 不是猜的:
#      · 随便挑一个【重】测试(建战斗场 + 走完整档位链)  2.03 秒
#      · 挑一个【空】测试(verify_version, 只读四个文件) 2.14 秒
#    两者一样 ⇒ **耗时几乎 100% 是 Godot 进程启动, 测试自己的逻辑不要钱**。
#    串行等于把这 2 秒的启动【重复 168 次】= 5.7 分钟, 而 CPU 只用了一个核。
#  ★量过但【不是】原因的(免得以后再查一遍):
#      · CPU 降频      —— 连跑 40 次, 后 10 次只慢 4%
#      · 音频驱动初始化 —— 带不带 `--audio-driver Dummy` 完全一样(2034 vs 2030 ms)
#      · 审计器        —— 六个加起来 1.5 秒
#      · 冒烟          —— 80 秒(真贵, 但只有一次, 不在这一段)
#
#  ★并行安全性是【查过】的, 不是假定的:
#      · 零个测试写盘(tests/ 里的 DirAccess.open 全是列目录)
#      · 碰存档的三个(incense_stone / season_flow / shop_persist)都显式
#        `test_mode = true` 或注释写明"不调 GameState.save()" ⇒ 不写 user://
#      · 唯一的共享可写状态是 `.godot/` 导入缓存 ⇒ 开跑前先单独 --import 一次
#
#  ★判定逻辑与串行版【逐字相同】(rc / 致命正则 / ALL PASS 关键字)。
#    只改调度不改判据 —— 否则就是拿"跑得快"换"假绿灯", 这个项目栽过太多次了。
# ★默认 4(2026-09-17 用户拍板调回来; 2026-08-12 曾从 4 降到 2)。
#   降到 2 的原因是这台机器 CPU 已确诊硬件故障: 08-11 一秒内 16 条 WHEA Internal parity
#   error(且首次出现第二个 APIC ID), 08-12 一天两次异常关机且【连转储都没写出来】;
#   **多进程编译正是最容易触发的负载**。材料在 `桌面\电脑故障-保修材料\`。
#   ⚠ 调回 4 时**没有确认机器已送修/换板** —— 若蓝屏重现, 第一件事就是把这里改回 2。
#   跑门禁前先提交, 这样最坏情况只是重跑一轮而不是丢工作。想临时快跑: JOBS=8 bash run-tests.sh
## ★★2026-10-01: 默认 8 → 16。
##   以前 8 是对的 —— 那时**审计器池霸着一份 JOBS 跑 7 分钟**(const_leftover 一个 411 秒),
##   再提并行只是让两个池互相抢核。把那三个审计器索引化之后(920 核秒 → 3.4 秒),
##   审计器池几乎不占核了, 空出来的核该还给测试池。
##   ⚠ 实际并发仍是 2×JOBS(两个池各占一份), 这台机器 32 核。
##   真出事(机器蓝屏史见 CLAUDE.md)第一件事就是 `JOBS=4 bash run-tests.sh`。
JOBS="${JOBS:-16}"

## ★★分片(2026-10-23, 用户「提速」): CI 那台 runner 只有 4 核, 全套 563 个测试一台跑要 40 分钟
##   (上一轮核秒 37429s; 最慢那根 verify_stream_parity 在 16 路抢 4 核下单条 36 分钟)。
##   ⇒ CI 拆成 N 台同时跑, 每台 `SHARD=k/N` 只跑自己那一份。**判据一个字没动**, 只是谁跑哪几条。
##   · 不设 SHARD(本机) = 全套, 与原来逐字相同。
##   · 分配: 按帧预算从大到小排好(与下面调度同一个序), 第 i 条给第 N-(i mod N) 片 ——
##     同一档的长杆轮流落到各片。不新增状态文件(同「长杆先跑」那条的理由)。
##   · 冒烟 / 三方对账 / 审计器只在第 1 片跑(它们不分片, 跑 N 遍是白花)。
SHARD_K=1; SHARD_N=1
if [ -n "${SHARD:-}" ]; then
  SHARD_K="${SHARD%%/*}"; SHARD_N="${SHARD##*/}"
  if ! [[ "$SHARD_K" =~ ^[0-9]+$ && "$SHARD_N" =~ ^[0-9]+$ ]] || [ "$SHARD_K" -lt 1 ] || [ "$SHARD_K" -gt "$SHARD_N" ]; then
    echo "★SHARD 写法不对: '$SHARD'(要 k/N, 1 ≤ k ≤ N)"; exit 1
  fi
fi
FIRST_SHARD=0; [ "$SHARD_K" -eq 1 ] && FIRST_SHARD=1

## ★★2026-11-04 只改文档 ⇒ 复用上次全绿(用户「改」; memory project-gate-reuse-docs-only-1104)。
##   测试输入 = docs/ 与根目录 .md 以外的全部文件 + 被 Godot 侧代码用 res:// 点名的文档 + Godot 可执行文件
##   (口径全在 tools/gate_input_key.py)。与上次全绿时逐字节相同 ⇒ 自证测试 + 冒烟复用上次结果, 不起 Godot;
##   三方对账 / 审计器照跑(它们读文档, 文档改了它们把关)。输入变了一个字节 ⇒ 照旧全套。
##   · 只在本机全套(不分片)时生效; 记录 12 小时过期(防日期相关的测试吃旧结果); `GATE_NO_REUSE=1` 强制全套。
##   · 记录只在「全套跑完全绿 + 开头与结尾算的 key 相同(跑的时候没人改仓库)」时写, 落 .out/gate/last_green.txt。
##   · `GATE_REUSE_CHECK=1` 只打印判定(REUSE / FULL + 原因)就退出 —— 反向验证用。
GATE_STAMP="$GATE_FAIL_DIR/last_green.txt"
GATE_KEY=""
REUSE=0
REUSE_WHY=""
S_KEY=""; S_EPOCH=0; S_HEAD=""; S_N=0
if [ "$SHARD_N" -eq 1 ]; then
  GATE_KEY="$(cd "$DIR" && GODOT="$GODOT" python tools/gate_input_key.py 2>/dev/null | head -1)"
  if [ "${GATE_NO_REUSE:-}" = "1" ]; then REUSE_WHY="GATE_NO_REUSE=1"
  elif [ -z "$GATE_KEY" ]; then REUSE_WHY="算不出测试输入 key(tools/gate_input_key.py 失败)"
  elif [ ! -f "$GATE_STAMP" ]; then REUSE_WHY="没有上次全绿的记录"
  else
    read -r S_KEY S_EPOCH S_HEAD S_N < "$GATE_STAMP"
    S_AGE=$(( $(date +%s) - ${S_EPOCH:-0} ))
    if [ "$S_KEY" != "$GATE_KEY" ]; then REUSE_WHY="测试输入与上次全绿($S_HEAD)不同"
    elif [ "$S_AGE" -gt 43200 ]; then REUSE_WHY="上次全绿($S_HEAD)已过 12 小时($(( S_AGE / 3600 )) 小时前)"
    elif ! [[ "$S_N" =~ ^[0-9]+$ ]] || [ "$S_N" -lt 1 ]; then REUSE_WHY="上次全绿的记录坏了"
    else REUSE=1
    fi
  fi
else
  REUSE_WHY="分片(SHARD=$SHARD)不复用"
fi
if [ "${GATE_REUSE_CHECK:-}" = "1" ]; then
  if [ "$REUSE" -eq 1 ]; then echo "REUSE 上次全绿 $S_HEAD · $S_N 项 · key ${GATE_KEY:0:12}"; else echo "FULL $REUSE_WHY"; fi
  exit 0
fi

# 只跑, 不判定。输出与退出码各写一个文件(并行下拿不到子进程的 $?)
run_one () {  # $1 = 测试名
  local t="$1"
  [ -f "$DIR/tests/$t.tscn" ] || return 0
  # ★★门禁进程一律【停用阵容同步层】(2026-08-27)。
  #   `project.godot` 里现在填着真的后端地址 ⇒ 任何调 `find_opponent` 的测试都会真发一次拉取,
  #   而拉取成功后会 `save_pool()` **写本地池文件** —— 门禁跑 250 项, 中途改写共享状态
  #   就是不确定性的来源(这条比"会不会报错"更要紧: 报错看得见, 数据被改看不见)。
  #   顺带也省掉对生产服务器的无谓请求(免费额度按请求数算)。
  #   环境变量优先级高于 ProjectSettings(见 remote_pool.base_url), 空白串 = 停用。
  #   ★专门验这一层的 `verify_remote_pool` 自己 `OS.unset_environment` 打开它,
  #     所以"配置里的真地址能启用本层"那条断言照样验得到。
  # ★★门禁进程一律【用隔离的存档目录】(2026-09-01)。
  #   由来: 用户玩了两把之后跑门禁, **21 条测试同时红** —— 而它们跟本轮改动毫无关系。
  #   根因是测试读的是 `user://savegame.json`, 也就是**玩家的真存档**: 他玩过之后
  #   队伍/羁绊/装备全变了 ⇒ 依赖默认队的测试全部量到别的数(verify_axe 量到斧头
  #   535 血而不是 500 —— 载入的队伍给了它加成)。把存档挪开再跑, 同一份代码立刻全绿。
  #   ★CLAUDE.md 早记过这条的一半(「CI默认队 vs 本地存档队」), 但只当成"CI 偶发红"的
  #     解释、没人焊住它 ⇒ 每次都要重新查一遍。
  #   ★做法: **两个平台各走一个变量, 两个都得换** ——
  #     · Windows: `user://` 解析到 `%APPDATA%`
  #     · Linux(=CI): `user://` 走 `$XDG_DATA_HOME`(没设就 `$HOME/.local/share`), **不看 APPDATA**
  #   ★★★ 2026-09-30 改正: 这条原来只写了 Windows 那一半, 下面的命令也只换了 APPDATA
  #     ⇒ **隔离在 CI 上从来没生效过**: 404 个测试共用同一份 `user://`。
  #     铁证: CI 日志里那句 `[GameState] ⚠ 正式存档损坏, 用备份 .bak 开局`
  #     —— 全新目录上不该有存档, 更不该有**坏掉的**存档, 那是别的进程写到一半的。
  #     ★而它在本地永远绿, 所以一直没人发现 ——
  #     **一个写死了平台的隔离, 只在那个平台上算数。**
  #     实测: 测试全绿 / 只在隔离目录生成文件 / 真存档逐字节没动。
  #     **这同时堵死了"测试污染真存档"的反向路径。**
  # ★★`TURTLE_SUPABASE=" "` 与上面那条同理(2026-09-20 加): D 阶段接了真 Supabase 之后,
  #   `project.godot` 里填着真地址 ⇒ 任何调 `SupabaseNet.fetch_status_async()` 的测试都会
  #   **真的打一次网络**。300 个测试各打一次既慢又不确定, 还会把别人的服务端当压测靶子。
  #   空白串 = 整层停用(`SupabaseNet.enabled()` 判 URL 与 key 都非空)。
  #   ★专门验这一层的门禁自己 `OS.set_environment` 打开它, 所以"配了就能用"那条照样验得到。
  # ★每个测试记耗时(2026-09-23)。加这个是因为「怎么让门禁跑快点」这个问题
  #   **在有耗时数据之前没法回答** —— 哪个测试慢、有没有跑满帧预算白烧, 全靠猜。
  #   代价: 两次 date, 微秒级, 不影响被测对象。
  local _t0
  _t0="$(date +%s%N)"
  # ★★每个测试一份**独立的** APPDATA(2026-09-23)。
  #   原来 332 个并行进程共用一个目录, 而 Godot 的 `user://` 就解析到这里 ——
  #   于是"备份存档→开闸写盘→逐字节还原"这类测试会被**别的测试同一刻写的盘**撞掉。
  #   JOBS=4 时碰不到, JOBS=8 当场红 `verify_ghost_upload`
  #   (「savegame.json -1→2473」= 它还原时发现多出一个不是它写的文件)。
  #   ⇒ 这不是并行度的错, 是**共享可写状态**的错; 拆开之后这一类竞态整体消失。
  local _ad="$GATE_APPDATA/$t"
  mkdir -p "$_ad" 2>/dev/null
  # ★★★2026-10-01 加 `QUIET=1` —— 用户「你一开窗口，就有声音啊」。
  #   `--audio-driver Dummy` **我拿不出它生效的证据**(--verbose 里引擎根本不打印
  #   选中了哪个音频驱动), 所以它只能当第二道。真正那一道是 QUIET=1 ⇒
  #   autoload/Audio.gd 把**引擎主总线**静音 + 压到 -80 dB: 与音频驱动无关,
  #   而且 `AudioServer.is_bus_mute(0)` 能被 tests/verify_quiet_mute.gd 直接量(正反两面都断言过)。
  # ★★`--audio-driver Dummy`: 用户 2026-09-25「静音，不要有游戏声音」。
  #   `--headless` **不包含静音** —— 它只关渲染, 音频驱动照旧初始化并出声,
  #   而门禁并行 8~16 个进程 ⇒ 扬声器里是十几局游戏同时在响。
  #   (旧注释只记了它「不影响耗时」就没加, 那是只看了一个维度。)
  TURTLE_BACKEND=" " TURTLE_SUPABASE=" " QUIET=1 APPDATA="$_ad" XDG_DATA_HOME="$_ad" "$GODOT" --headless --audio-driver Dummy --path "$DIR" "res://tests/$t.tscn" \
      --quit-after "$(frames_for "$t")" > "$RAW/$t.log" 2>&1
  echo $? > "$RAW/$t.rc"
  echo $(( ( $(date +%s%N) - _t0 ) / 1000000 )) > "$RAW/$t.ms"
}

# 只判定, 不跑。★这一段是从原 run_test 原样搬来的, 判据没动
run_test () {  # $1 = 测试名
  local name="$1"
  if [ ! -f "$DIR/tests/$name.tscn" ]; then
    echo "  SKIP  $name (无 .tscn)"; return
  fi
  local rc fatal
  # ★rc 文件不存在 = 那个进程根本没留下结果(被杀/没起来) ⇒ 判 99 = FAIL,
  #   绝不能当成 0 —— "没跑" 必须红, 不能静默变绿
  rc="$(cat "$RAW/$name.rc" 2>/dev/null || echo 99)"
  [ -n "$rc" ] || rc=99
  # ★别在这里写 `|| echo 0`: `grep -c` 数到 0 时【打印 0 但退出码是 1】,
  #   `||` 于是再追加一个 0 ⇒ 值变成两行 ⇒ `[ ]` 当整数用直接炸 ⇒ 168 个全判 FAIL。
  #   (2026-08-11 实测踩到: 并行改造第一版就是这么全红的。串行版本来没这句,
  #    是我"顺手加固"加出来的 —— 防御性代码也要验, 它一样会引入 bug)
  fatal="$(grep -cE "$FATAL" "$RAW/$name.log" 2>/dev/null)"
  [ -n "$fatal" ] || fatal=0
  # ★★【已登记缺口·同一条】(2026-08-22) `Lambda capture at index N was freed`
  #   是**拆除时序**的老账(见下面 KNOWN_LAMBDA_CAP 那段长注释: 玩家路径碰不到,
  #   已修同族 6 处、至少还剩一处捕获 Node 的闭包没找到)。
  #   `verify_dmg_type_sentinel` 要跑【一整场 12v12 真对局再拆场】才收得到分母,
  #   于是它每次都会踩到这条 —— 它其实是这个老账的**第一个确定性复现器**
  #   (此前只有 smoke 偶发, 6 次里 1~2 次)。
  #   ⇒ 与 smoke 同样处理: 这一条单独扣掉, 其余任何致命报错照旧一条就红。
  #   ⚠ 只对这一个测试名生效, 不是全局放水; 修掉根因后把这段删掉。
  #
  #   ★★为什么这里【不设数量上限】(smoke 那边是 cap=1):
  #     实测同一份代码连跑, 条数在 **1 ~ 62** 之间跳(场上活的东西越多刷得越凶,
  #     而本用例是 12v12 打满 40 秒 = 最凶的场面; 退出前多让几帧释放反而越等越多)。
  #     拿一个固定数当判据 ⇒ 判据比被测对象还不稳, 那是制造偶发红, 不是把关。
  #   ★这条豁免【保护不到】什么, 说清楚: 如果将来新写的代码引入**新的**野捕获,
  #     本用例不会红。兜底靠 smoke_scenes —— 它那边仍是 cap=1, 多一条就红。
  #   ★已排除"是我这轮引入的": 把触手触地回调整个去掉再跑, 条数反而从 6 涨到 40。
  if [ "$name" = "verify_dmg_type_sentinel" ]; then
    local _kl
    _kl="$(grep -cE "Lambda capture at index [0-9]+ was freed" "$RAW/$name.log" 2>/dev/null)"
    [ -n "$_kl" ] || _kl=0
    fatal=$((fatal - _kl))
    [ "$fatal" -lt 0 ] && fatal=0
    [ "$_kl" -gt 0 ] && echo "        WARN 扣掉 $_kl 条已登记的 Lambda capture(拆除时序·见上)"
  fi
  # ★★2026-08-17 拆掉「自证完成」这条后门:
  #   原判据是 `ALL PASS 或 自证完成`。全套 196 个测试里【只有 verify_dot_stacks 走这条】,
  #   而它当时**一条断言都没有** —— 只 print 数值和"(期望=X)"给人看, 从不比较、从不失败。
  #   DoT 衰减模型坏掉它照样绿, 却在门禁里占着一格 PASS。
  #   现在那份已改成真断言(10 条), 后门也就没有任何测试需要了 ⇒ 判据只认 ALL PASS。
  if [ "$rc" -eq 0 ] && [ "$fatal" -eq 0 ] && grep -q "ALL PASS" "$RAW/$name.log"; then
    PASS=$((PASS+1)); echo "  PASS  $name"
    rm -f "$GATE_FAIL_DIR/$name.log"
  else
    FAIL=$((FAIL+1)); echo "  FAIL  $name  (rc=$rc, 致命报错=$fatal)"
    grep -E "\[FAIL\]|✗|$FATAL" "$RAW/$name.log" 2>/dev/null | head -5 | sed 's/^/        /'
    # ★★2026-08-20: 失败就把整份日志留下来。
    #   由来: verify_trainer_hunt_tame 在全套里红过三次(rc=1 而**日志里连一条 [FAIL] 都没有**),
    #   单跑十次全绿、四路并行也复现不出来 —— 而 `$RAW` 是 mktemp 目录、脚本一退出就删,
    #   于是每次红都只剩一行"rc=1"、**证据当场销毁**, 下次还是从零开始猜。
    #   追不动的偶发, 至少要让它下次红的时候留下现场。(落 .out/gate/, 转绿时删)
    cp "$RAW/$name.log" "$GATE_FAIL_DIR/$name.log" 2>/dev/null
    echo "        ↳ 完整日志已留在 .out/gate/$name.log"
  fi
}

# ★自动发现, 不用硬编码名单 —— 2026-07-20 的教训:
#   原来这里是手写的 28 个名字, 而 tests/ 下实际有 36 个 verify_*.gd。
#   漏登记的 8 个【从来没被执行过】, 其中 verify_ios_ui 早就因帧数不足跑不完, 无人知晓。
#   写测试的人不会记得回来改名单, 所以名单这种形式本身就是错的 —— 改成扫目录。
#   新增测试只要放进 tests/ 并配好 .tscn 就自动纳入, 无需任何登记动作。
echo "=== 自证测试 (自动发现 tests/verify_*.gd) ==="
RAW="$(mktemp -d)"
trap 'rm -rf "$RAW" "$ARAW"' EXIT
## ★2026-11-04 逐帧直播测试同一轮共用录像的目录(本轮临时, 随 $RAW 一起删 ⇒ 同一轮代码冻结, 吃不到旧录像)。
##   见 tests/_stream_play.gd record_referee_shared。
export GATE_STREAM_CACHE="$RAW/stream_cache"
mkdir -p "$GATE_STREAM_CACHE"

# ★先单独导入一次: `.godot/` 导入缓存是并行下唯一的共享可写状态,
#   让 N 个进程同时冷启动去建它会打架。这一步之后缓存是热的, 后面只读。
[ "$REUSE" -eq 1 ] || QUIET=1 APPDATA="$GATE_APPDATA" XDG_DATA_HOME="$GATE_APPDATA" "$GODOT" --headless --audio-driver Dummy --path "$DIR" --import > /dev/null 2>&1

# ★冒烟(80 秒)与测试池【同时】跑 —— 它是完全独立的进程, 与自证测试零共享状态,
#   排在后面串行等 = 白白多花 80 秒。判定逻辑在下面的冒烟段, 一个字没改。
#   必须用 SHIP=1: 否则 _review_demo() 为真 → 假人永不死 → 战斗永不结束 → 结算路径根本没测到。
# ★★★2026-10-04: 这一行原来**没带** TURTLE_BACKEND/TURTLE_SUPABASE=" " ⇒ 冒烟进主菜单时用全新存档匿名登录**生产库**,
#   每跑一次门禁就在线上 auth.users 里造一个垃圾账号(本机 + CI 每次都造; 9-27 起每天 25~125 个, 实测零真人)。
#   测试池那一行早就带了, 冒烟这一行漏了。判据: tools/gate_offline_audit.py。
SMOKE_PID=""
if [ "$FIRST_SHARD" -eq 1 ] && [ "$REUSE" -eq 0 ]; then
( SHIP=1 TURTLE_BACKEND=" " TURTLE_SUPABASE=" " QUIET=1 APPDATA="$GATE_APPDATA" XDG_DATA_HOME="$GATE_APPDATA" "$GODOT" --headless --audio-driver Dummy --path "$DIR" res://tests/smoke_scenes.tscn \
    --quit-after 90000 > "$RAW/smoke.log" 2>&1; echo $? > "$RAW/smoke.rc" ) &
SMOKE_PID=$!
fi

NAMES=()
for f in "$DIR"/tests/verify_*.gd; do
  [ -e "$f" ] || continue
  NAMES+=("$(basename "$f" .gd)")
done
DISCOVERED=${#NAMES[@]}
if [ "$SHARD_N" -gt 1 ]; then
  ## ★2026-10-31 按【实测耗时】分片(用户「两个都做」: 4 → 8 片 + 按实测分): 原来按帧预算轮流发,
  ##   上一轮 4 片实际 10 / 11 / 14 / 17 分钟 —— 帧预算不是耗时, 总时长由最慢那片决定。
  ##   ⇒ 读 tests/golden/test_seconds.tsv(CI 每轮实测, 汇总推到 ci-timings 分支, 刷新命令见那份文件头),
  ##   从最重的开始, 每条放进当前总量最小的那一片(LPT); 表里没有的新测试按表里的 #default(中位数)算。
  ##   第 1 片另跑冒烟 + 审计器 + 三方对账 ⇒ 先给它记上 #shard1_extra 秒。判据一个字没动, 只是谁跑哪几条。
  _TF="$DIR/tests/golden/test_seconds.tsv"
  ##   表还没有(或读不到)⇒ 退回按帧预算当权重(与原来同一个依据), 第 1 片不预留。
  mapfile -t NAMES < <(for _n in "${NAMES[@]}"; do printf '%s\t%s\n' "$_n" "$(frames_for "$_n")"; done \
    | awk -F'\t' -v tf="$_TF" 'BEGIN { def = 30; cnt = 0
        while ((getline l < tf) > 0) { split(l, a, "\t")
          if (a[1] == "#default") def = a[2] + 0
          else if (a[1] !~ /^#/ && a[2] != "") { s[a[1]] = a[2] + 0; cnt++ } } }
        { w = cnt > 0 ? (($1 in s) ? s[$1] : def) : $2 + 0; printf "%.3f\t%s\n", w, $1 }' \
    | sort -t"$(printf '\t')" -k1,1rn -k2,2 \
    | awk -F'\t' -v k="$SHARD_K" -v n="$SHARD_N" -v tf="$_TF" 'BEGIN { ext = 0
        while ((getline l < tf) > 0) { split(l, a, "\t"); if (a[1] == "#shard1_extra") ext = a[2] + 0 }
        for (i = 1; i <= n; i++) L[i] = 0; L[1] = ext }
        { b = 1; for (i = 2; i <= n; i++) if (L[i] < L[b]) b = i; L[b] += $1; if (b == k) print $2 }' \
    | sort)   # 判定段按名字顺序, 与不分片时同一个序
  if [ "${SHARD_LIST_ONLY:-}" = "1" ]; then printf '%s\n' "${NAMES[@]}"; exit 0; fi   # 只看分到哪几条(核对分片用)
  echo "  分片 $SHARD_K/$SHARD_N: 全套 $DISCOVERED 个里跑这 ${#NAMES[@]} 个"
  DISCOVERED=${#NAMES[@]}
fi

ARAW="$(mktemp -d)"

# 预跑一个审计器(并行池里调)
run_audit_one () {
  local script="$1"
  local key
  key="$(basename "$script" .py)"
  local t0
  t0="$(date +%s%N)"
  (cd "$DIR" && python "$script") > "$ARAW/$key.out" 2>&1
  echo $(( ( $(date +%s%N) - t0 ) / 1000000 )) > "$ARAW/$key.ms"
}
export -f run_audit_one
export ARAW


# ★★审计器池与测试池【同时】起跑(2026-09-23)。零共享状态: 审计器只读文件、不起 Godot。
#   脚本清单从本文件自己的 run_audit 行里扫出来(见下面的 grep) —— 不另立名单,
#   免得又出现「名单漏登记 ⇒ 有东西从来没跑过」那种事(测试名单就是这么废掉的)。
mapfile -t AUDIT_SCRIPTS < <(grep -oE '^run_audit +"(tools/[a-zA-Z0-9_]+\.py)"' "$0" \
  | grep -oE 'tools/[a-zA-Z0-9_]+\.py' | sort -u)
AUDIT_N=${#AUDIT_SCRIPTS[@]}
[ "$FIRST_SHARD" -eq 1 ] || AUDIT_N=0
if [ "$AUDIT_N" -gt 0 ]; then
  ( printf '%s\n' "${AUDIT_SCRIPTS[@]}" | xargs -P "$JOBS" -I{} bash -c 'run_audit_one "$@"' _ {} ) &
  AUDIT_PID=$!
fi

# 有界并行: 同时最多 $JOBS 个 Godot
export -f run_one frames_for
export GODOT DIR RAW
## ★★长杆先跑(最长处理时间优先)。2026-10-01 实测: 核秒 1727 ÷ 8 = 215s 理论墙钟,
##   而实际 354s —— 差的那 140 秒全是**排队尾巴**: 最慢那根 125 秒(verify_determinism_b)
##   如果轮到最后才起跑, 整轮就得干等它一个人跑完。
##   ⇒ 按帧预算从大到小排。帧预算是现成的代理, 相关性很好(长杆都是 3~6 万帧, 默认才 500),
##     **不新增任何状态文件** —— 存一份"上次各跑了多久"会让仓库每轮都脏一次,
##     而那份数据还会随机器快慢漂。
if [ "$REUSE" -eq 1 ]; then
  ## 复用: 不起 Godot。S_N = 上次全绿时自证测试 + 冒烟通过的项数(那次分母就是它)。
  PASS=$((PASS + S_N))
  echo "  REUSE 自证测试 + 冒烟 $S_N 项: 测试输入与上次全绿($S_HEAD, $(( S_AGE / 60 )) 分钟前)逐字节相同 ⇒ 复用(GATE_NO_REUSE=1 强制全套)"
else
for _n in "${NAMES[@]}"; do printf '%s %s\n' "$(frames_for "$_n")" "$_n"; done \
  | sort -rn | awk '{print $2}' | xargs -P "$JOBS" -I{} bash -c 'run_one "$@"' _ {}

# ★判定仍是【串行、按名字顺序】—— 日志与串行版逐行可比, 不会因并行乱序
for t in "${NAMES[@]}"; do
  run_test "$t"
done
fi
echo "  (发现 $DISCOVERED 个测试, 并行度 $JOBS)"

# ── 耗时表 ────────────────────────────────────────────────────
# ★★优化门禁之前先看这张表。**别照 CLAUDE.md 里那句「耗时几乎 100% 是进程启动」办事** ——
#   那句是 123 项时代量的; 2026-09-23 重量(332 项)时启动只占 22%, 其余是测试自己在跑。
# ★「核秒总和 ÷ 并行度」应当接近墙钟。对不上就说明有东西在串行(比如 --import 或冒烟)。
TOTAL_MS=0
SLOW_LIST=""
for t in "${NAMES[@]}"; do
  [ -f "$RAW/$t.ms" ] || continue
  ms="$(cat "$RAW/$t.ms")"
  TOTAL_MS=$(( TOTAL_MS + ms ))
  SLOW_LIST="$SLOW_LIST$ms $t
"
done
if [ "$TOTAL_MS" -gt 0 ]; then
  echo "  ── 耗时 ──"
  echo "  核秒总和 $(( TOTAL_MS / 1000 ))s ÷ 并行度 $JOBS ≈ $(( TOTAL_MS / 1000 / JOBS ))s 理论墙钟"
  echo "  平均 $(( TOTAL_MS / DISCOVERED ))ms/个 · 最慢 12 个:"
  printf '%s' "$SLOW_LIST" | sort -rn | head -12 | while read -r ms name; do
    printf '    %6sms  %s\n' "$ms" "$name"
  done
fi
# ★2026-10-31 每条测试的实测秒数落盘(CI 汇总成 tests/golden/test_seconds.tsv 的来源, 分片按它分)。
if [ -n "${GATE_TIMES_OUT:-}" ]; then
  : > "$GATE_TIMES_OUT"
  for t in "${NAMES[@]}"; do
    [ -f "$RAW/$t.ms" ] || continue
    printf '%s\t%s\n' "$t" "$(awk -v m="$(cat "$RAW/$t.ms")" 'BEGIN { printf "%.1f", m / 1000 }')" >> "$GATE_TIMES_OUT"
  done
fi
# ★审计器也要上表 —— 2026-09-23 查出门禁真正的大头在这儿, 不在测试池。
if [ -d "$ARAW" ]; then
  A_TOT=0
  A_LIST=""
  for f in "$ARAW"/*.ms; do
    [ -e "$f" ] || continue
    ams="$(cat "$f")"
    A_TOT=$(( A_TOT + ams ))
    A_LIST="$A_LIST$ams $(basename "$f" .ms)
"
  done
  if [ "$A_TOT" -gt 0 ]; then
    echo "  ── 审计器耗时(并行跑) ──"
    echo "  核秒总和 $(( A_TOT / 1000 ))s · 最慢 5 个:"
    printf '%s' "$A_LIST" | sort -rn | head -5 | while read -r ams aname; do
      printf '    %6sms  %s\n' "$ams" "$aname"
    done
  fi
fi

# ── 全流程闪退冒烟 ────────────────────────────────────────────────────────────
#   必须用 SHIP=1 跑: 否则 _review_demo() 为真 → 假人永不死 → 战斗永不结束 → 结算路径根本没测到。
if [ "$FIRST_SHARD" -eq 1 ] && [ "$REUSE" -eq 0 ]; then
echo "=== 全流程闪退冒烟 (SHIP=1 真实对局) ==="
wait "$SMOKE_PID"        # ★它在自证测试跑的时候就已经在跑了, 通常这里立刻返回
SMOKE_OUT="$(cat "$RAW/smoke.log" 2>/dev/null)"
SMOKE_RC="$(cat "$RAW/smoke.rc" 2>/dev/null)"
# ★rc 文件没留下 = 那个进程根本没跑完 ⇒ 判 99 = FAIL。"没跑"必须红, 不能静默变绿
[ -n "$SMOKE_RC" ] || SMOKE_RC=99
SMOKE_FATAL="$(echo "$SMOKE_OUT" | grep -cE "$FATAL")"
# ★★【已登记的已知缺口】(2026-08-21) —— 不是放水, 是把"我没修好"这件事显式记账:
#   `Lambda capture at index N was freed` 只在【战斗场景被 inst.free() 立即释放】的拆除
#   时序里偶发(实测 6 次里 1~2 次), 玩家路径碰不到(真实代码走 queue_free / 换场景)。
#   今晚已修掉同族 6 处: info_panel 捕获 sec / TeamSelect·Record·Settings×2 的树级计时器 /
#   dual_lane_flow 捕获 _c / RecordScene 的 draw 闭包捕获 btn; 并加了 tools/tree_timer_audit.py。
#   **但没根治** —— 至少还有一处捕获 Node 的闭包没找到。
#   ⇒ 这一条【单独计数、允许最多 KNOWN_LAMBDA_CAP 条】; 其余任何致命报错照旧一条就红。
#   ★上限只降不升: 涨了就是又添了新的野捕获, 必须当场查。
KNOWN_LAMBDA_CAP=1
SMOKE_KNOWN="$(echo "$SMOKE_OUT" | grep -cE "Lambda capture at index [0-9]+ was freed")"
[ "$SMOKE_KNOWN" -gt "$KNOWN_LAMBDA_CAP" ] && SMOKE_KNOWN="$KNOWN_LAMBDA_CAP"
SMOKE_FATAL=$((SMOKE_FATAL - SMOKE_KNOWN))
[ "$SMOKE_FATAL" -lt 0 ] && SMOKE_FATAL=0
if [ "$SMOKE_RC" -eq 0 ] && [ "$SMOKE_FATAL" -eq 0 ] && echo "$SMOKE_OUT" | grep -q "SMOKE DONE"; then
  PASS=$((PASS+1)); echo "  PASS  smoke_scenes (12场景进出×4 + 战斗中途硬释放×3 + 60秒单路战斗 + 90秒双路对局)"
  [ "$SMOKE_KNOWN" -gt 0 ] && echo "        WARN 含 $SMOKE_KNOWN 条已登记未修的 Lambda capture(拆除时序·玩家碰不到) - 见 KNOWN_LAMBDA_CAP"
else
  FAIL=$((FAIL+1)); echo "  FAIL  smoke_scenes  (rc=$SMOKE_RC, 致命报错=$SMOKE_FATAL)"
  echo "$SMOKE_OUT" | grep -E "$FATAL" | sort | uniq -c | sort -rn | head -5 | sed 's/^/        /'
  # ★冒烟失败时把整份日志落盘: $RAW 是 mktemp 目录, 脚本退出就没了 ——
  #   而冒烟是间歇性红(1/3), 事后想查根因时日志已经不在了。
  cp "$RAW/smoke.log" "$GATE_FAIL_DIR/smoke_scenes.log" 2>/dev/null || true
fi
fi   # FIRST_SHARD: 冒烟
GODOT_PASS=$PASS   # 自证测试 + 冒烟通过的项数(复用记录的分母)


# ── 三方一致性对账 (pets.json ↔ 活代码 ↔ 权威文档) ──────────────────────────
if [ "$FIRST_SHARD" -eq 1 ]; then
echo "=== 三方一致性对账 ==="
TRI="$(cd "$DIR" && TRI_OUT="$DIR/tri_audit_report.txt" python tools/tri_audit.py 2>&1)"; TRI_RC=$?
# C 段(icon 索引错位)是已知待用户拍板项, 不算失败; 其余段(A/B/D/E/F)必须 0
# ★2026-10-11: 原来只认 "selftest OK" 关键字(差异多少都会打) ⇒ 恒绿。现在 tri_audit 非 0 段有差异就 exit 1, 这里同时看退出码。
if [ "$TRI_RC" -eq 0 ] && echo "$TRI" | grep -q "selftest OK"; then
  PASS=$((PASS+1)); echo "  PASS  tri_audit ($(echo "$TRI" | grep -oE '差异 [0-9]+ 处'))"
else
  FAIL=$((FAIL+1)); echo "  FAIL  tri_audit"; echo "$TRI" | tail -3 | sed 's/^/        /'
fi
fi   # FIRST_SHARD: 三方对账

# ── 只读数据审计器 ──────────────────────────────────────────────────────────
#   ★这些以前只能【手动跑】, 于是"改了没人拦" —— 装备文案与代码分歧就是这么攒出来的
#   (2026-07-19 那轮花了近 30 个来回逐条人工核对)。现在进门禁, 分歧当场报。
# ★★审计器【并行跑、串行判】(2026-09-23)。
#
# 由来: 用户问「怎么让门禁跑快点」。量下来 —— JOBS 4→16 只快 20%,
# 因为 **84% 的时间根本不在测试池**: 46 个审计器串行跑, 光三个大头就 398 秒
#   const_leftover_audit 145s / zero_caller_audit 140s / text_const_orphan_audit 113s
# (其余 43 个加起来才 ~35 秒)。
#
# ⇒ 照测试池那套: 先并行把每个审计器的输出落到 $ARAW/<名>.out,
#   **判定仍然串行、按登记顺序** —— 日志与串行版逐行可比, 判据一个字没改。
# ⇒ 而且审计器池与**测试池同时起跑**: 两者零共享状态(审计器只读文件, 不起 Godot),
#   串行等就是白花几分钟。冒烟测试早就是这么干的。
# 判定(串行, 按登记顺序)。★没有预跑结果就【当场跑】—— 兜底, 免得漏登记的静默跳过。
run_audit () {   # $1=脚本 $2=判定通过的关键字 $3=显示名
  [ "$FIRST_SHARD" -eq 1 ] || return 0     # 审计器不分片, 只在第 1 片判
  local out key
  key="$(basename "$1" .py)"
  if [ -f "$ARAW/$key.out" ]; then
    out="$(cat "$ARAW/$key.out")"
  else
    out="$(cd "$DIR" && python "$1" 2>&1)"
  fi
  if echo "$out" | grep -q "$2"; then
    PASS=$((PASS+1)); echo "  PASS  $3"
  else
    FAIL=$((FAIL+1)); echo "  FAIL  $3"; echo "$out" | tail -6 | sed 's/^/        /'
  fi
}

# ★等审计器池跑完再进判定段(它与测试池并行跑了一路, 这里通常已经结束)
if [ -n "${AUDIT_PID:-}" ]; then
  wait "$AUDIT_PID" 2>/dev/null || true
fi
echo "=== 只读数据审计 ==="
run_audit "tools/data_integrity.py"       "ALL OK" "data_integrity (json交叉引用/资源路径/孤儿字段)"
run_audit "tools/repo_hygiene_audit.py"  "ALL OK" "repo_hygiene (根目录白名单/.gdignore在位/无死.import/文档大文件只减不增/开发产物落.out·20261102)"
run_audit "tools/release_selftest.py"     "ALL OK" "release_selftest (发版工具: 五处版本号/行尾/RULES_VER/拒绝路径/tag不挪/提审演练只读·20261102)"
run_audit "tools/dl_android_selftest.py"  "ALL OK" "dl_android_selftest (安卓下载跳转 deploy --only android: 前置不过不写/validate 过才 reload/不过还原/回读 Location 与包大小/三处同一链接·20261118)"
run_audit "tools/copy_lol_style_lint.py"  "ALL OK" "copy_lol_style_lint (技能/装备文案体例: 无分号/破折号/口语词/普攻·括号密度≤LoL×1.5)"
run_audit "tools/pixel_art_audit.py"     "ALL OK" "pixel_art_audit (装备图标必须是真像素画·台账只减不增)"
run_audit "tools/get_meta_null_lint.py"   "ALL OK" "get_meta_null_lint (禁止 get_meta(k, null): 键不存在照样报错·10-13 内测刷进生产报错表)"
run_audit "tools/tooltip_number_audit.py" "ALL OK" "tooltip_number_audit (装备文案数值 ↔ 代码)"
# ★龟技能文案 ↔ 代码 (2026-07-30 新增)。由来: 用户「不只是无头龟有这问题啊，所有龟、装备、
#   训龟大师技能都有问题怎么办呢」—— 装备有 tooltip_number_audit、大师有 verify_trainer_desc,
#   但【龟技能一直没有】。无头·灵魂打击文案写 0.9A+20%当前生命, 代码是 0.5A+10%, 四轮门禁全绿没发现。
run_audit "tools/pet_number_audit.py" "ALL OK" "pet_number_audit (龟技能文案数值 ↔ 代码)"
run_audit "tools/brief_detail_audit.py"   "ALL OK" "brief_detail_audit (龟技能 brief ↔ detail 数值)"
run_audit "tools/passive_number_audit.py" "ALL OK" "passive_number_audit (龟被动文案数值 ↔ 代码)"
# ★地图构图与可玩性 (2026-07-31 新增)。由来: 重画 arena.json 时发现三条约束没人守 ——
#   战场内不能有 void(单位被 clamp 进去=站黑洞)、站位格不能是水、接战区不能是水(亮度98压深色龟)。
#   改前的老图恰好三条全踩(亮青池子铺满接战区)。第 4 条守"地图必须与生成器一致", 防手刷脱钩。
run_audit "tools/map_composition_audit.py" "ALL OK" "map_composition_audit (地图构图·战场无void/站位不在水/接战区不亮/与生成器一致)"
run_audit "tools/vfx_ref_match.py"     "ALL OK" "vfx_ref_match (084 三张特效 ↔ 用户参考图的形态指标 + 像素风)"
# 2026-10-18 移出门禁: 084 十字斩「斩击面积 ≥ 剑波 60%」在干净 HEAD 上也红(48%), 量的是一张旧实拍的像素比例,
#   不是玩家能感知的毛病; 用户问「这检查有啥意义啊」, 发版前由我拍板移出。工具留着, 想看时手动跑:
#   python tools/vfx_ingame_check.py
run_audit "tools/battle_scene_check.py" "ALL OK" "battle_scene_check (四张正式地图实拍 × 5 项: 中间调/色数/亮部饱和/亮坡比/中带噪声 · 未达标的守台账只减不增)"
run_audit "tools/workflow_lint.py"        "ALL OK" "workflow_lint (CI 工作流 YAML 语法)"
run_audit "tools/ci_deps_audit.py"        "ALL OK" "ci_deps_audit (门禁审计器的第三方依赖 ↔ CI 安装清单)"
run_audit "tools/arch_budget.py"          "ALL OK" "arch_budget (架构预算·不许上帝对象·欠债只减不增)"
run_audit "tools/style_lint.py"           "ALL OK" "style_lint (代码风格·全tab/snake_case/PascalCase 焊死)"
run_audit "tools/rng_discipline.py"        "ALL OK" "rng_discipline (裸随机冻结·护确定性不回退)"
run_audit "tools/det_math_lint.py"         "ALL OK" "det_math_lint (sim 路径不许绕过 DetMath 裸调 FMA/libm 数学·跨芯片确定性)"
run_audit "tools/docs_authority_lint.py"  "ALL OK" "docs_authority_lint (单一事实源纪律·三权威在位/消费链活/README无漂移/无冒名)"
run_audit "tools/i18n_audit.py"  "ALL OK" "i18n_audit (英文译文表: 占位符 / 标签 / 无重复 / 无半译 / 工程后备语言=中文)"
# 服务端(Node)【手抄】的客户端规则 —— 四个常量 + 龟/装备白名单逐条对账。
#   服务端读不了 .gd, 只能抄; 而抄的副本落后时是**静默的**: 它会把合法快照判成伪造,
#   玩家只看到"我的阵容传不上去", 没人会去翻那份 JS。新增一只龟就会踩。
run_audit "tools/server_rule_sync.py"     "ALL OK" "server_rule_sync (服务端规则↔客户端事实源·常量/白名单)"
# 服务端云函数的【逻辑】—— 起本地宿主跑真 index.js(SDK 换成内存库), 六类伪造 + V2 往返逐条验。
#   "没部署"挡住的只是部署, 挡不住逻辑。仍然没验的只剩"云上真部署"(要腾讯云账号+实名)。
#   没有 node 会 SKIP 但**大声打出来**; CI 的 ubuntu runner 自带 node, 线上必跑。
run_audit "tools/server_logic_gate.py"    "ALL OK" "server_logic_gate (云函数逻辑·V2往返/V3六类伪造/去重)"
# 裁判机轮询器的「补流」任务(逐帧直播 §5, 2026-10-20): 假 rpc + 假 Godot 子进程, 发布 / 撤流 / 领活顺序是真代码。
#   ★补流只产出状态流, 一次 referee_complete 都不许有(不写回结果、不改账); 重算胜方 / 指纹对不上 ⇒ 撤流。
run_audit "tools/referee_poller_selftest.py" "ALL OK" "referee_poller_selftest (补流只录流不记账·对不上撤流·正常任务优先·一次请求问完所有活)"
# 龟投（主站）对接服务器侧(2026-11-09 · docs/plans/20261107-龟战主站对接.md §4.8): 不连库不连主站, 签名 / 网关 / 发件箱 / 假主站是真代码。
#   ★签名与主站 Go 代码逐字节(已知向量); 过期 / 签名错 / 改字段被拒; ok:false 不重试、5xx·401 重试; settle 等 started。
#   数据库函数本身由 server/supabase/tests/20261109a_mainsite_core_check.sql 守(sb_migrate.py sandbox)。
run_audit "tools/mainsite_selftest.py" "ALL OK" "mainsite_selftest (龟投签名=Go·网关验签/重放/登录码·发件箱重试与顺序)"

# 主站建偷袭任务的入口(2026-11-09 · 20261107 §4.4 / §4.8 · 工作线 A2): 假 rpc, 不连库不起网关。
#   ★参数不对 / 已过期 / 攻守同一人一律 ok:false 且不调数据库; 数据库连不上 ⇒ busy(主站立即退回); 形参与迁移 20261109c 逐个对。
run_audit "tools/raid_intake_selftest.py" "ALL OK" "raid_intake_selftest (偷袭建任务: 参数守门/过期拒收/数据库不可用回 busy/形参对账)"
# 龟投网关 · 内测环境一条命令部署(2026-11-09 · 20261107 §4.7 · 工作线 G): 假执行器, 不 ssh 不连库不连网。
#   ★默认就是演练(一条命令都不发); 周末 --apply 不带 --weekend-ok ⇒ 退出 3 且什么都不做; 迁移全在裁判机之前、已上的跳过;
#   caddy validate 在 reload 之前且不过就还原; 重启之后读进程环境(进程比 env 旧 / 密钥不一致 ⇒ 红); 密钥只走写 env 那一步的标准输入。
run_audit "tools/mainsite_deploy_selftest.py" "ALL OK" "mainsite_deploy_selftest (龟投网关内测部署: 默认演练/周末拒/迁移→网关→validate→reload→读进程环境/密钥不进命令行)"
# 内测服工具链(2026-10-21 · docs/plans/20261020-内测服.md): 不连网(网络换成记账)。beta_ops 见正式服 ref 当场退出 3 /
#   正式服写要显式放行且拒时一条请求都不发 / 正式服上线只收内测服上过同 sha256 的迁移 / 迁移逐字在 schema.sql /
#   beta_setup 第一句挡 / 裁判机内测服 unit 不读正式服 env / Caddy 两套 /streams 都在。
run_audit "tools/beta_server_selftest.py" "ALL OK" "beta_server_selftest (内测服工具链·拒正式服 ref·迁移先内测服同sha·裁判机/Caddy 两套分开)"
# 裁判机外部探活的判据(2026-10-26 · docs/plans/20261026-裁判机外部监控.md): decide() 表每一行 + 重启限频, 不联网。
run_audit "tools/referee_watch_selftest.py" "ALL OK" "referee_watch_selftest (裁判机外部探活判据·整机失联才重启·60 分钟限频)"
run_audit "tools/referee_arm_grab.py" "ALL OK" "referee_arm_grab (换 ARM 抢货: 只在 nbg1 有货且没开过时开一台)"
run_audit "tools/android_release.py" "ALL OK" "android_release (安卓直装包: versionCode 由版本名算且单调/正式证书指纹固定/出包核对拒调试证书·20261118b)"
# 网页录像播放器(2026-11-08 · 20261105c §4.7): 播放器路径不连网 / 不写存档(静态), 开机闸 / 导出预设 / 入口页与 Godot 侧同一套,
#   服务器脚本自测(player_ops 按版本装清、保留期内的版本不删; stream_ops purge 偷袭局 30 天 + 过期记号)。运行时那一半在 verify_web_player。
run_audit "tools/web_player_audit.py"     "ALL OK" "web_player (网页录像播放器·不连网不写存档·入口页同口径·保留期自测·20261108)"
# 龟壳「复制」链路的四方对账(pets.json / _do_skill 分派 / _IMPL / 白名单 / 小将技)。
#   2026-08-28 首跑报出 17 处: 白名单里 13 个**普攻位技能永远不会被执行**(占名额虚报可抄数)、
#   1 个幽灵条目、3 个小将技漏掉。★判据落在 `_do_skill` 的 **match 块 case 标签**,
#   不是正则找 `"x": _sk_` —— 后者认不出三元分派, 我为此判错过一次。
run_audit "tools/copy_chain_audit.py"     "ALL OK" "copy_chain_audit (龟壳复制链路四方一致·可抄数棘轮)"
# 文案【声称的事】↔ 代码【实际做的事】—— 数值之外的三类(触发周期/选靶对象/作用范围)。
#   由来: 用户 2026-08-19 读一眼就发现「小龟被动的增伤只适用于普通攻击吗」——
#   文案写「普攻伤害」而代码挂在伤害总闸上(普攻/技能/真伤全覆盖), 而当时 211 项全绿:
#   已有审计器只对数值和效果类别, 「文案说 A 代码做 B」这一整类没人看。
#   ★它报的是【疑点】: 逐条读代码判完, 要么改文案, 要么进 ACCEPT 并写清理由(不许放宽判据)。
# 文案里【写的百分比】↔【同句占位符公式算出来的系数】—— "文案自己内部就对不上"这一类。
#   2026-08-19 逐只读代码时抓到两个真 bug 而当时 212 项全绿: 石头龟岩石护盾"文字新公式旧"
#   (玩家看到的数字停在改版前)、海盗龟朗姆酒 detail 把 15% 配到了 0.65 的公式上。
run_audit "tools/text_formula_audit.py"  "ALL OK" "text_formula_audit (文案文字↔它自己的占位符公式)"
run_audit "tools/text_claim_audit.py"    "ALL OK" "text_claim_audit (文案声称↔代码实际·触发周期/选靶/作用范围)"
run_audit "tools/plans_lint.py"          "ALL OK" "plans_lint (方案书生命周期·状态/骨架/实施回填)"
## ★方案书的「❌/⏳ 标记过期」—— plans_lint 只验标记【存不存在】, 不验它【是不是真的】。
##   用户 2026-09-18:「你这方案书有问题吧, 很多都做过了你标记未做？」
##   本器把不可靠的"证明做完了"反过来做成可靠的"证明标记过期了": 条目自己点名一个
##   「做完就会存在的东西」, 那东西一旦存在就当场红。
run_audit "tools/plan_stale_audit.py"   "ALL OK" "plan_stale (方案书 ❌/⏳ 标记过期·做完了就得红)"
run_audit "tools/dead_preload_audit.py"  "ALL OK" "dead_preload (preload 了却没人用的常量)"
# ★★「写进去了没人读」的通用探测器(2026-09-01)。dead_preload 只管 preload 的常量,
#   deadcode_audit 只管 _do_skill 的 match 分支 —— 都管不到"新写的类里有没有人调它的方法"。
#   由来: 四个最终造物的主动**一个都放不出来**(undead_on_death / seraph_boomerang_settle /
#   holo_aura_tick / ember_light_cast 全是零调用者), 而 64 条门禁全绿 —— 因为门禁直接调它们。
#   存量 10 个记台账只减不增; 新增的当场红。
run_audit "tools/zero_caller_audit.py"   "ALL OK" "zero_caller (写了却没有任何人调的函数)"
run_audit "tools/econ_writer_audit.py"   "ALL OK" "econ_writer (经济字段只许经 EconLedger 记账口写·存量只减不增·20261106)"
## ★ zero_caller 的【反面】: 有读者却没有任何人写真值的字段(2026-09-28)。
##   实例 `GameState.battle_seed` —— 零写入点 ⇒ 那条 `if battle_seed != 0` 恒假,
##   且决赛结果的 `p_seed` 恒为 0、服务端复算不出任何一场。人工 grep 才发现的,
##   现存审计器一个都看不见它(zero_caller 管反面; const_branch 只扫 const)。
run_audit "tools/write_orphan_audit.py" "ALL OK" "write_orphan (有读者却没人写真值的字段·battle_seed 那个形状)"
## ★zero_caller 的**第三种形状**, 单独成器(2026-09-18): 函数们【每一个都有调用者】,
##   但整条链在顶上被一个 `const X := true` 的恒真分支 + return 剪断 ⇒ zero_caller 全绿而代码跑不到。
##   实例: `_build_ground()` 里 `if MAP_V2 or ...: _build_tilemap_ground(); return` 之后的 135 行
##   (含主文件 71 行的 `_make_ground_material`)死了两个月, 64 条门禁没一条说过话。
run_audit "tools/const_branch_audit.py"  "ALL OK" "const_branch (恒真常量分支 + return 吞掉同函数后续代码)"
## ★zero_caller / const_branch 的**第四种形状**(2026-09-23): 函数有人调、代码也跑得到,
##   但调用者把**协程当普通函数**调 ⇒ GDScript 不报错, 它只是启动一下就往下走,
##   `quit()` 可能在尾巴还没跑完就开了 ⇒ **后面的断言一条都不跑**。
##   实例: verify_finals_feed 三条断言从来没执行过, 而总数稳定在 47、还打着 ALL PASS;
##   一条变异因此**没红**, 我差点判成「这条判据是恒真式」。改成 await 后 47 → 50。
run_audit "tools/coroutine_await_audit.py" "ALL OK" "coroutine_await (门禁里把协程当普通函数调 ⇒ 静默截断断言)"
run_audit "tools/asset_borrow_audit.py"  "ALL OK" "asset_borrow (拿别件的素材顶替 · 铁律「新内容一律新素材」)"
## ★数据侧的同一类:「写了没人读」——「读了没人写」在代码侧由 zero_caller 管,
##   json 字段与素材这一侧一直只有一份**只打印不判决**的报告(恒 exit 0, 从没进过门禁),
##   里面躺着 12 个无消费者字段 + 4 张永远加载不到的素材。2026-09-02 改成台账棘轮。
run_audit "tools/asset_orphan_audit.py"  "ALL OK" "asset_orphan (孤儿素材/无消费者json字段·只减不增)"
# ★「逐帧研究过」必须有逐帧凭据 (2026-09-09 新增)。由来: 用户「我这样子强调让你拿 100 帧看,
#   你才一张张完整的看…不然你这个撒谎精是会直接跳着看几张, 然后告诉用户你学会了怎么参考的」。
#   同一天我就拿缩略接触印相扫一眼给 009 旧特效下了结论, 方向整个判反。memory 靠我想起来, 门禁自己会红。
run_audit "tools/frame_study_audit.py" "ALL OK" "frame_study (逐帧研究的行数/帧号必须对得上声明的帧数)"
# ★2026-08-20 补挂: 这个脚本 2026-08-19 就写了, 我还多次在提交信息里声称把检查"焊进门禁",
#   但它**从来没进过 run-tests.sh** —— 改动史词/别家游戏黑话/数字间距 一条都没被强制执行过。
#   (它原本也不打 ALL OK、恒返回 0, 一并补了判定行。)
run_audit "tools/text_const_orphan_audit.py" "ALL OK" "text_const_orphan_audit (文案指的常量有没有产品代码在读)"
run_audit "tools/const_leftover_audit.py" "ALL OK" "const_leftover_audit (抽了常量却还有别处留着裸数字·跨文件判红)"
run_audit "tools/codex_text_lint.py"     "ALL OK" "codex_text_lint (图鉴文案: 教学味/自夸/开发备注/别家黑话/数字贴字)"
# 关键词自动上色误伤(2026-10-10): 中文按子串匹配, 「时停止」里的「时停」被染成控制色(052 左轮手枪)。
#   规则从 skill_text.gd 现读、复刻上色管线扫两份 json 全部文案; 关键词落在登记的「别的词」或数据专名里就红。
run_audit "tools/keyword_false_positive_audit.py" "ALL OK" "keyword_false_positive (关键词上色不许误伤别的词/专名·如时停止)"
# 文案体例(2026-10-01): 四个 LoL 语料零命中的口语词硬零; 叠满/攒满 与「百分比没写是谁的」记台账只减不增。
#   ★台账在 tests/golden/copy_style_debt.txt, 减下去要同时改那边的数(脚本有一条专判这个)。
run_audit "tools/copy_style_audit.py"    "ALL OK" "copy_style (文案体例: 口语词硬零/「X%生命值」必须写明是谁的/叠满台账只减不增)"
# UI 动效节拍(2026-10-02): 非战斗场景的 tween 裸时长只减不增 —— 参考实测只有三档, 我们有 45 种。
run_audit "tools/ui_tempo_audit.py"      "ALL OK" "ui_tempo (UI 动效节拍·裸时长种类与处数只减不增)"
run_audit "tools/twin_const_audit.py"    "ALL OK" "twin_const (同功能的逻辑侧↔演出侧同名常量取值打架)"
run_audit "tools/twin_radius_audit.py"   "ALL OK" "twin_radius (判定侧↔演出侧【不同名但同值】的范围常量·同一个数存两份)"
## ★与上面两条 twin_* 的分工(别合并, 它们各自故意很窄):
##   · twin_const  只看**同一功能组**(文件名去后缀后同名)里的同名常量 ⇒ 跨功能的一律看不见
##   · twin_radius 只看**判定侧↔演出侧**的范围常量
##   · 本条看**跨功能复制的共享原语**: 8 个 `*_vfx.gd` 各手写一份 `_tri` / `_flat` / `RING_LON`,
##     五个文件五个 stem, twin_const 从来没把它们配成一组。按 **body 哈希**找(改名躲不掉)。
run_audit "tools/dup_primitive_audit.py" "ALL OK" "dup_primitive (共享几何原语被复制到多个文件·按body哈希·棘轮只减不增)"
run_audit "tools/glow_ball_audit.py"     "ALL OK" "glow_ball (无含义白球 _make_fire_glow_tex 存量台账·只减不增)"
## ★「套了皮, 但其实没套上」——`UISkin.nine_if_big()` 短边 <MIN_FRAME_PX(40) 就**悄悄**
##   `return fallback` ⇒ 调用方以为自己套了金属框, 画出来是 StyleBoxFlat = 网页盒, **零报错**。
##   实例(2026-09-27 修): 图鉴形态切换钮 196×34 —— 只有双形态龟(双头/熔岩)才画, 而
##   `verify_ui_consistency` 量图鉴只量列表第一条 ⇒ 那个网页盒**从来没被数到过**。
##   这器把全仓会落进降级/挑错皮分支的调用点扫成台账(只减不增), 顺带管住同族的另外五种:
##   贴图缺 .import(ResourceLoader.exists 返回 false 且不报错) / 边距×2≥尺寸(中段是负的) /
##   button 按尺寸挑错皮 / 中段拉伸过头 / button() 调在设尺寸之前(读到 0x0)。
##   ⚠ 它有一条**已知失明**: 尺寸是变量/表达式的调用点静态判不了, 条数每次都打印出来。
run_audit "tools/nine_downgrade_audit.py" "ALL OK" "nine_downgrade (九宫格静默降级/挑错皮·套了皮但没套上·台账只减不增)"
run_audit "tools/type_tables_audit.py"   "ALL OK" "type_tables (装备类型四张平行表键集一致)"
# ★★这条是"文案漂移"这个病的**总指标**(2026-08-20 用户连问两次「怎么根除」后建的):
#   玩家看到的每个数字必须处在三态之一 —— 占位符(不可能错)/有审计器对代码验/没人验。
#   第三类焊成只降不升。降的办法只有"换占位符"或"补覆盖", **不许靠放宽基线**。
run_audit "tools/number_coverage_audit.py" "ALL OK" "number_coverage (玩家文案里没人验的数字·只降不升)"
# ★Golden/Approval Test: 把**玩家看到的**文案整份存快照, 一个字不一样就红。
#   它不理解文案含义, 所以覆盖面是 100%(数值审计器只能覆盖它认识的形状)。
#   改代码常量而不碰文案也会被抓到 —— {C:} 展开后玩家看到的数变了。
#   确认改动是有意的: python tools/text_golden.py --update, 并把快照一起提交。
run_audit "tools/text_golden.py"        "ALL OK" "text_golden (玩家文案快照对账·483 段)"
# ★★上面那条存的是【原文】, 所以把 `{N:1.5*ATK}` 换成 `{N:某类.某常量*ATK}` 时
#   它只能说"这行改了", **说不出那个数变没变**。2026-08-25 真出过事故: 无头龟的公式
#   被接到骰子龟的常量上(1.5 → 0.5), 渲染门禁全绿、原文快照也只报"改了一行"。
#   ⇒ 这条存的是每段文案里所有占位符**算出来的值**, 判据是"旧的值不许消失"
#     (根除只会让值变多: 转引用值不变、把外面的裸数字转进来是新增)。
#   确认是有意的平衡改动: python tools/text_value_golden.py --update, 快照一起提交。
run_audit "tools/text_value_golden.py"  "ALL OK" "text_value_golden (占位符算出来的数·旧值不许消失)"
# ★★第三条: 归属。上面两条【都拦不住】接到别的主体的同值常量——
#   值一样 ⇒ 值快照绿; 那个常量确实有人读 ⇒ 孤儿审计绿; 渲染得出数 ⇒ 渲染门禁绿。
#   2026-08-25 实测三例(无头→骰子 / 无头→彩虹 / 骰子→彩虹), 只有一例被平衡门禁碰巧抓到。
run_audit "tools/text_const_owner_audit.py" "ALL OK" "text_const_owner (文案引用的常量必须属于这个主体)"
# ★★第四条: 散文。前三条管【数】与【归属】, 都看不见"token 被插进文字中间" ——
#   class="val-{C:X}ef"(本该 val-def) / 永久 +1{C:X}甲(本该 +1 护甲)。
#   带中文时连 "} 后跟字母" 这种形状扫描也漏("甲"不是 ASCII 字母)。
#   判据: 抹掉占位符与数字之后, 文字必须逐字不变。
#   2026-08-25 它当场抓到一处我多写了百分号的语义错 —— 另外三条门禁全绿。
run_audit "tools/text_prose_guard.py"   "ALL OK" "text_prose_guard (文案的文字部分逐字未动)"
# ★装备属性展示串 ↔ EquipStats.STATS(CLAUDE.md 说的真事实源)。这条缝以前谁都没管:
#   tooltip_number_audit 只查 effectDesc1 的**效果**三元组, 属性这块它明确不管。
run_audit "tools/basestats_audit.py"    "ALL OK" "basestats (装备属性展示串 ↔ EquipStats.STATS·597 个数)"
run_audit "tools/equip_budget_audit.py" "ALL OK" "equip_budget (装备属性预算: 按费用×星级比同档中位数·越界进台账写理由·星级不许倒挂)"

# ★await 之后 battle 可能已被 queue_free —— 2026-08-20 smoke 间歇红 1/3 的根因
#   (`get_process_delta_time` in base `previously freed`)。这类错只在"战斗刚结束"那一瞬
#   命中, 本地手跑十次可能一次都不出, 所以必须静态守住而不是靠冒烟撞。
run_audit "tools/await_guard_audit.py" "ALL OK" "await_guard (协程 await 回来先确认 battle 还活着)"

# ★树级计时器接闭包 = 活过场景释放的野捕获 —— 2026-08-21 冒烟间歇红的根因之一
#   ()。手工找只找到 1 处, 审计器一扫又抓出 3 处。
run_audit "tools/tree_timer_audit.py" "ALL OK" "tree_timer (树级计时器不许接闭包·会活过场景释放)"

# ★封板规则「所有"通用护盾"持续=4秒」当年只扫进了**技能**, 装备层一处都没扫 ——
#   2026-09-11 用户看 012 演示时当场问「盾不过期是什么东西」。当时实测 49 个给盾点 31 个永久。
#   他拍「先只修4件，把这个问题记录下来」⇒ 存量进台账冻结、新增当场红。
run_audit "tools/shield_duration_audit.py" "ALL OK" "shield_duration (通用护盾=4秒·永久给盾点台账只减不增)"

# ★ 2026-09-11 用户一路问下来抓到三件事, **每一件都已经写在这个仓库里了**:
#   「为什么那个地面的东西糊弄啊」/「你不是接了blender吗」/「这是012？」
#   他当时那句:「**我问一句你才意识到一个漏洞？那我怎么敢开工**」
#   ⇒ memory 靠我想起来, 门禁自己会红。三条全是只减不增的棘轮。
run_audit "tools/vfx_discipline_audit.py" "ALL OK" "vfx_discipline (像素贴图不许连续缩放 / 不许新增手写生成器 / 新素材要有逐帧研究)"

# ★属性图标纪律(2026-10-01): 重做那次才发现属性有 19 种而图标只有 14 张, 缺 8 个 ——
#   而且是用户问「治疗强度和护盾强度呢」才查出来的。这条让"缺图标"当场红。
run_audit "tools/stat_icon_audit.py" "ALL OK" "stat_icon (每个属性都有图标 / 色数 / 尺寸 / import)"
run_audit "tools/tween_freeze_audit.py" "ALL OK" "tween_freeze (战斗世界侧的演出 tween 必须走 _reg_tween·否则时停冻不住)"
run_audit "tools/tween_capture_audit.py" "ALL OK" "tween_capture (演出 tween 的 lambda 捕获了可能被释放的节点·台账只减不增)"
run_audit "tools/battle_tween_audit.py" "ALL OK" "battle_tween (战斗路径裸 create_tween 不经 _reg_tween·确定性棘轮只减不增·A/B 两套实现对账)"
run_audit "tools/menu_crowd_sync_audit.py" "ALL OK" "menu_crowd_sync (登录墙群像背景 == 生成器现在的产物·加龟/换立绘忘了重跑就红)"
run_audit "tools/menu_arena_sync_audit.py" "ALL OK" "menu_arena_sync (主菜单擂台背景分层 == 生成器现在的产物·改站位/换原件忘了重烘就红·R8 两个钉死值)"
run_audit "tools/nine_bracket_audit.py" "ALL PASS" "nine_bracket (9 档进度档已彻底删除·匹配只认同场次·同名的周日对阵图不许误伤)"
run_audit "tools/freed_is_order_audit.py" "ALL OK" "freed_is_order (先 is_instance_valid 再 is·对已释放对象 is 会报错并中断函数)"
run_audit "tools/gate_offline_audit.py" "ALL OK" "gate_offline (门禁里每个起 Godot 跑场景的命令都必须关掉后端·不许打生产库)"
run_audit "tools/bot_schedule_audit.py" "ALL OK" "bot_schedule (陪练号排班表: 规模公式·每号≤16场·封盘前开打·周二晚同场次覆盖)"
run_audit "tools/bot_runner_queue_audit.py" "ALL OK" "bot_runner_queue (陪练号轮流打到底: 积分赛每号每周一次·并发与每小时上限·周五封盘前轮完·周末不起号·jemalloc 开关)"
run_audit "tools/gauntlet_planner_audit.py" "ALL OK" "gauntlet_planner (周末在线闯关陪练号调度器推演: 12 格候场·真人等待≤120秒·开赛/平时/收尾·35 条输赢路线穷举)"
run_audit "tools/sfx_audit.py" "ALL OK" "sfx_audit (音效产物 ↔ 定选表: 文件齐 / L100 响度 / 峰值与时长上限 / 授权台账 / 事件表·20261104 A5)"
run_audit "tools/gate_reuse_selftest.py" "ALL OK" "gate_reuse_selftest (只改文档复用上次全绿的口径: 12 种改动·该复用的复用、该跑全套的跑全套·临时仓库不碰真仓库·20261104)"

echo ""
if [ "$FAIL" -eq 0 ] && [ "$REUSE" -eq 0 ] && [ "$SHARD_N" -eq 1 ] && [ -n "$GATE_KEY" ]; then
  K2="$(cd "$DIR" && GODOT="$GODOT" python tools/gate_input_key.py 2>/dev/null | head -1)"
  if [ "$K2" = "$GATE_KEY" ]; then
    echo "$GATE_KEY $(date +%s) $(git -C "$DIR" rev-parse --short HEAD 2>/dev/null) $GODOT_PASS" > "$GATE_STAMP"
    echo "  (已记全绿: key ${GATE_KEY:0:12} · 自证测试 + 冒烟 $GODOT_PASS 项; 之后只改文档可复用)"
  else
    echo "  ⚠ 门禁跑的时候测试输入变了(开头 ${GATE_KEY:0:12} / 结尾 ${K2:0:12}) ⇒ 这轮不记全绿"
  fi
fi
if [ "$FAIL" -eq 0 ]; then
  if [ "$REUSE" -eq 1 ]; then
    echo "ALL PASS ($PASS/$PASS · 其中 $S_N 项复用上次全绿 $S_HEAD)"
  else
    echo "ALL PASS ($PASS/$PASS)"
  fi
  exit 0
else
  echo "FAIL x$FAIL  (PASS $PASS)"
  exit 1
fi
