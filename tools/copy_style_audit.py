# -*- coding: utf-8 -*-
"""文案体例纪律 —— 2026-10-01 建。

由来: 用户 2026-09-30「要统一吧, 按新的学习的语术来, 包括装备和技能」, 之前的原话是
「攒到 3 个就炸开? 有你这样子描述吗, 哪个游戏会这样子搞」。
体例来自实读 LoL 的 692 条 tooltip, 结论在 docs/plans/ref/20260930-LoL文案体例.md,
落成规矩在 docs/plans/20260930b-说明文案两层渲染.md §4.1。

★这里**只放量得准的两类**, 其余五条体例(三段式叠层 / 复合伤害末尾一次类型词 /
  「转而」/ 专名解释行)判不准, 留给人工 —— 判不准就写成判据等于造假 bug。

★★证据分级, 这是本脚本最要紧的一件事:
  ① **硬零**: 炸开 / 攒到 / 攒够 / 打满 —— 这四个在 LoL 的 692 条语料里**一次都没有**。
     用户骂的那两版正好各踩一个(「攒到 3 个就炸开」「普攻叠环」)。
  ② **只减不增的台账**: 叠满 / 攒满 —— ⚠ 这两个 **LoL 自己也在用**(攒满 4 次 / 叠满 2 次)。
     把它们也判成硬错就是**我自己发明一条规矩再拿它堵自己**(memory
     `fb-my-invented-rules-become-the-wall`)。它们只是没有「满层 / 可叠加 / 施加一层」
     那套读着顺, 所以记账只减不增, 不判硬错。
  ③ 只减不增的台账: 「X% 生命值」没写**是谁的**生命值。这条是真歧义 ——
     「回复 5/7/10% 最大生命值」是回复自己的还是目标的? 玩家读不出来。
     但改它必须**逐件读代码确认**, 不能照着文案猜, 所以先记账。

⚠ 台账只减不增, 不是"允许存在"。减到 0 了就把那一行改成硬零。
"""
import io
import json
import os
import re
import sys

sys.stdout.reconfigure(encoding='utf-8', errors='replace')
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)

LEDGER = 'tests/golden/copy_style_debt.txt'
HARD_ZERO = ['炸开', '攒到', '攒够', '打满']        # LoL 语料零命中
SOFT = ['叠满', '攒满']                              # LoL 自己也用, 只记账

# ★★2026-10-02 补上 `detail`。原来这条正则是
#      r'(brief|desc|Desc|Brief|text|Text|tip|Tip)'
#   —— **匹配不到 `detail`**，而 `detail` 是玩家点开就看得见的字段。
#   对照组：`tests/verify_glossary.gd` 的 `TEXT_KEYS` 里一直都有 `detail`
#   ⇒ 两份白名单不一致，以有 detail 的那份为准（段数 369 → 580）。
#   memory `fb-recursive-scan-not-structured-walk`：字段白名单天生会漏。
TEXT_KEY = re.compile(r'(brief|desc|Desc|Brief|detail|Detail|text|Text|tip|Tip)')
# 专名记法：2026-10-02 起只许 `【X】` 一种。`「X」` 当专名用是硬零（见 main 里那条）。
CORNER = re.compile(r'「([^」]{1,20})」')
# 手写的 val-normal span —— 强调用错了伤害色。正确写法是 val-emph(只加粗不上色)。
HAND_NORMAL = re.compile(r'<span class="val-normal">([^<]*)</span>')
# 子句切分: 中文句读 + 真换行 + 括号
CLAUSE = re.compile(r'[，。；、\n（）()]')
PCT_HP = re.compile(r'%\s*(最大|已损失|当前)?生命值')
# 归属词 —— 「这是谁的生命值」
# ★2026-10-01 补了一批: 该单位 / 原龟 / 该目标 / 本体 / 原主。第一版漏了它们, 于是
#   「并造成**该单位** X% 最大生命值的真实伤害」「随从拥有**原龟** X% 最大生命值」
#   这种**写得很清楚**的句子被判成有歧义 —— 那是判据的词表缺口, 不是文案的毛病。
#   ⚠ 补词表会让计数下降, 那**不是**改进文案的成绩。台账里要把这两种下降分开记,
#     否则「只减不增」就能靠放宽判据刷出来。
OWNER = re.compile(r'(目标|自身|自己|其|该敌人|敌人|友军|己方|队友|携带者|持有者|全队|友方'
                   r'|该单位|原龟|该目标|本体|原主)')
# 阈值判定(「低于 30% 生命值时」)不需要归属 —— 它说的是状态, 不是伤害量
THRESH = re.compile(r'(低于|高于|不足|超过|以下|以上|每损失|生命百分比|血量低于)')

fails = []


def chk(name, bad):
    if bad:
        fails.append('%s: %s' % (name, bad if isinstance(bad, str) else ' / '.join(map(str, bad[:8]))))
        print('  [FAIL] %s' % name)
    else:
        print('  [ OK ] %s' % name)


def segments():
    out = []
    for path, tag in [('data/phase2-equipment.json', 'equip'), ('data/pets.json', 'pet')]:
        data = json.load(io.open(path, encoding='utf-8'))

        def walk(o, p):
            if isinstance(o, dict):
                for k, v in o.items():
                    walk(v, p + [k])
            elif isinstance(o, list):
                for i, v in enumerate(o):
                    walk(v, p + [str(i)])
            elif isinstance(o, str) and len(o) >= 6 and p and TEXT_KEY.search(p[-1]):
                out.append((tag, '/'.join(p), o))
        walk(data, [])
    out.extend(gd_segments())
    return out


# ★2026-10-29 补扫小将文案(方案书 20261029-终极战场援军小将 D-3 / R10):
#   原来只扫两份 json ⇒ 「X% 生命值必须写明是谁的」管不到 `MinionCodex.MINION_INFO` ——
#   而新加的援军小将文案正好带「10% 最大生命值」。小将文案是 GDScript 常量表, 不是 json,
#   按「键名是文案字段的字符串字面量」取(与 json 那边同一个 TEXT_KEY 判据; `skill_desc` 被 desc 命中)。
#   注释行里的字面量不算(copy_lol_style_lint 同一取法)。
GD_SOURCES = [('scripts/gamedata/minion_codex.gd', 'minion')]
GD_KV = re.compile(r'"([A-Za-z_]+)"\s*:\s*"((?:[^"\\\n]|\\.)*)"')


def gd_segments():
    out = []
    for path, tag in GD_SOURCES:
        s = io.open(path, encoding='utf-8').read()
        for m in GD_KV.finditer(s):
            ls = s.rfind('\n', 0, m.start()) + 1
            if s[ls:m.start()].lstrip().startswith('#'):
                continue
            k, v = m.group(1), m.group(2)
            if len(v) >= 6 and TEXT_KEY.search(k):
                out.append((tag, '%s:L%d/%s' % (path, s.count('\n', 0, m.start()) + 1, k), v))
    return out


def read_ledger():
    if not os.path.exists(LEDGER):
        return None
    out = {}
    for line in io.open(LEDGER, encoding='utf-8'):
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        k, _, v = line.partition('\t')
        out[k.strip()] = int(v.strip())
    return out


def main():
    segs = segments()
    n_eq = sum(1 for s in segs if s[0] == 'equip')
    n_mn = sum(1 for s in segs if s[0] == 'minion')
    print('  [分母] 玩家文案段落 %d 段 (装备 %d / 龟 %d / 小将 %d)' % (len(segs), n_eq, len(segs) - n_eq - n_mn, n_mn))
    if n_mn < 4:
        chk('★分母: 小将文案真的扫到了(%s)' % ', '.join(p for p, _ in GD_SOURCES), '只扫到 %d 段' % n_mn)
    if len(segs) < 300:
        chk('★分母: 真的扫到文案(扫到 0 段则下面全是空检查)', '只扫到 %d 段' % len(segs))
        print('FAILED: %d 处' % len(fails))
        sys.exit(1)

    # ── ① 硬零 ──
    hard = []
    for tag, path, t in segs:
        for w in HARD_ZERO:
            if w in t:
                hard.append('%s 里有「%s」' % (path, w))
    chk('★四个口语动词硬零 %s(LoL 692 条语料里一次都没有)' % '/'.join(HARD_ZERO), hard)

    # ── ② 「X% 生命值」必须写明是谁的 —— 2026-10-01 清到 0, 从台账升级成硬零 ──
    #
    # ★这条原来是台账(45 起步)。台账头上写着「减到 0 了就把那一行改成硬零」, 现在兑现:
    #   留着一个 0 的台账等于留着一个"可以再涨回去"的额度。
    # ★45 条逐件改的时候量出一条通则, 已写进方案书 §4.1:
    #   **写丢归属的几乎全在 brief, 而同一条的 detail/desc 本来就写着**
    #   (钻石龟 detail「<b>目标</b>最大生命值」/ 糖果龟 detail「糖果龟最大生命值」/
    #    081 desc1「每累计受到**自身** 40/35/30%最大生命值的伤害」)。
    #   简介是照着详细版删出来的, 删的时候把归属词一起删了。**brief 删修饰, 不删归属。**
    n_pct = 0
    noown = []
    for tag, path, t in segs:
        for cl in CLAUSE.split(t):
            if not PCT_HP.search(cl):
                continue
            n_pct += 1
            if THRESH.search(cl) or OWNER.search(cl):
                continue
            ## ★2026-11-29 用户定的体例(memory fb-equip-copy-rules-one-page-1129): 目标的一律写「（X% 目标最大生命值）」,
            ##   自己的写「最大生命值」(或携带者 / 自身最大生命值) ⇒ 不带「目标」的「X% 最大生命值」= 自己的, 不再有歧义(lint 禁「其 / 该敌人…最大生命值」)。
            if re.search(r"%\s*最大生命值", cl) and "目标" not in cl:
                continue
            noown.append('%s: %s' % (path, cl.strip()[:40]))
    print('  [分母] 含「%% … 生命值」的子句共 %d 条(0 条则下面是空检查)' % n_pct)
    # ★下限 30: 实测 38 条, 留一点余量。它挡的是"正则坏了于是一条都扫不到", 不是挡文案数量变化。
    chk('★分母: 真的扫到带百分比生命值的子句', [] if n_pct >= 30 else ['只有 %d 条' % n_pct])
    chk('★每处「X% 生命值」都写明是谁的(目标/自身/各自…) —— 2026-10-01 清零后焊死', noown)

    # ── ②b 专名记法只许一种: 【X】。「X」当专名用是硬零 (2026-10-02) ──
    # 【由来】量出同一件事有三套记法在并行:
    #     【X】 22 个(全部已登记 Glossary) / 「X」 19 个(**一个都没登记**)
    #     / <span class="val-normal"> 47 个
    #   「X」那一套渲染出来**什么都没有** —— 玩家看到的只是一对角括号, 没有颜色也没有解释。
    #   LoL 体例 ⑥: 可叠加的效果一律有专名并当专有名词反复引用(是【灵火】不是「灵火效果」)。
    # ★这条是**硬零**不是台账: 它不是偏好问题, 是"同一件事两种记法"的纪律问题 ——
    #   留一个额度就等于允许下一个人再写一个看不见的专名。
    # ★★判据刚好卡那个形状: 只认【成对且内容不含句读】的「X」。
    #   引语/书名号式用法(里面带逗号句号的)不在此列 —— 那不是专名。
    corner = []
    for tag, path, txt in segs:
        for m in CORNER.finditer(txt):
            inner = m.group(1)
            if any(ch in inner for ch in '，。；、'):
                continue       # 带句读 ⇒ 是引语不是专名
            corner.append('%s: 「%s」' % (path, inner))
    print('  [分母] 扫到的「X」式专名 %d 处(0 处 = 已清干净, 这条守的是别回潮)' % len(corner))
    chk('★专名记法只许【X】一种 —— 「X」渲染出来没有颜色也没有解释(2026-10-02 清零后焊死)',
        corner)

    # ── ②c 数据里不许手写 class="val-normal" 当强调 (2026-10-02) ──
    # 【实测】`val-normal` 的色是 `UIPalette.PHYS = #ff4444`(物理伤害色), 而它被用在三件事上:
    #     ① 物理伤害(`物理伤害` 与 `{N:}` 数值)  ② 攻击力属性(图标+文字)
    #     ③ **通用强调** —— 数据里手写了 111 处, 像「全场最远的敌人」「所有伤害」
    #        「射程」「选择本技能时」「切近战时」, 全渲染成物理伤害红。
    # 【判据不是我拍的】是参考自己的规矩(`docs/plans/ref/20260930-LoL文案体例.md` §6.2,
    #   从用户给的干净 PNG 实测):「**只有伤害数值上色, 别的不上** ——
    #   `takes 55% reduced damage for 7 seconds` 里 55% 和 7 都是白的」。
    # ⇒ 强调改用 `val-emph`(只加粗不上色)。①② 两种用法在**代码的自动规则**里, 不在数据里,
    #   所以这条只管数据 —— 手写一个 val-normal span 就是在把非伤害染成伤害色。
    # ★硬零不是台账: 留一个额度 = 允许下一个人再把一句话染成物理红。
    hand = []
    for tag, path, txt in segs:
        for m in HAND_NORMAL.finditer(txt):
            hand.append('%s: %s' % (path, m.group(1)[:24]))
    print('  [分母] 数据里手写的 class="val-normal" span %d 处(0 = 已清干净)' % len(hand))
    chk('★数据里不许手写 val-normal 当强调 —— 那是物理伤害色(参考: 只有伤害数值上色)',
        hand)

    # ── ③ 台账 ──
    counts = {}
    for w in SOFT:
        counts['口语·' + w] = sum(t.count(w) for _, _, t in segs)

    led = read_ledger()
    if led is None:
        print('  [分母] 台账不存在, 本次测得:')
        for k in sorted(counts):
            print('      %s\t%d' % (k, counts[k]))
        chk('★台账文件在位(%s)' % LEDGER, '不存在 —— 先生成再提交')
    else:
        worse = []
        for k in sorted(counts):
            base = led.get(k)
            flag = '?' if base is None else ('↓' if counts[k] < base else ('=' if counts[k] == base else '↑'))
            print('  [分母] %-22s 现在 %3d / 台账 %s  %s' % (k, counts[k], str(base), flag))
            if base is None:
                worse.append('%s 没登记进台账' % k)
            elif counts[k] > base:
                worse.append('%s 从 %d 涨到 %d' % (k, base, counts[k]))
        chk('★台账只减不增(减下去要同时改台账的数, 不然下一次就把它当成新上限)', worse)
        shrunk = [k for k in counts if led.get(k) is not None and counts[k] < led[k]]
        if shrunk:
            chk('★减下去了就要把台账改小(否则留着的空额迟早被人用掉): %s' % ' '.join(shrunk),
                ['%s 台账还写着 %d, 实测已经 %d' % (k, led[k], counts[k]) for k in shrunk])

    print('')
    if fails:
        for f in fails:
            print('  %s' % f)
        print('FAILED: %d 处' % len(fails))
        sys.exit(1)
    print('ALL OK — 文案体例纪律(口语词硬零 / 「X% 生命值」必须写明是谁的 / 叠满攒满台账只减不增)')

# ★ __main__ 守卫: 别的脚本要 import 本文件复用它的判据函数(不另抄一份口径);
#   没有守卫时 import 会当场跑完审计并 sys.exit, **把调用方静默掐死**。
if __name__ == '__main__':
    main()
