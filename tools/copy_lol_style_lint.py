# -*- coding: utf-8 -*-
"""copy_lol_style_lint.py — 技能 / 装备 / 小将 / 名词解释文案的体例门禁(2026-10-08 建, 硬零)。

由来(用户 2026-10-08, 截图指着图鉴被动那一行):
  「这个描述语言还没学明白吗，都算？哪个游戏这么说，我已经让你学过很多游戏了，任然解决不了这个问题」
  ⇒ 10-07 的去口语化清单**跳过了技能/装备机制描述**; 2026-09-30 的 LoL 体例研究只焊了 4 个口语动词进门禁。
     于是正文里的「（普攻、技能、真实伤害都算）」这类括号插话、分号长句一直没人管。

判据不是我拍的, 是拿 LoL 官方 zh_CN 技能文案(860 个技能 / 10.6 万字, `C:/tmp/lol/corpus.json`,
抓法见 docs/plans/ref/20260930-LoL文案体例.md)对比我们的文案按每万字量出来的:
  分号「；」 LoL 0.19 / 我们 35.3(148 倍) · 括号段 LoL 9.5 / 我们 95(10 倍) · 破折号 LoL 0.85 / 我们 5.0
  LoL 零次: 都算 / 算一次 / 照常 / 对方 / 打到 / 每挨 / 归零 / 清空 / 攒到 / 攒够 / 炸开 / 打满 ……
★括号: 我第一版拍了「单个 ≤ 12 字」—— 自检当场红: 截图那句「（普攻、技能、真实伤害都算）」只有 11 字, 被放过了。
  回头量长度分布: LoL 中位 6 / p90 16 / 最长 28, 我们中位 5 / p90 18 —— **长度根本没差**。差在**数量**(密度 10 倍)
  和**内容**(口水话, 由禁用词表管)。⇒ 判据改成: 单个 ≤ 28 字(LoL 最长) + 全部文案括号密度 ≤ 15/万字(LoL 10.1)。
  数值展开式(含 = 或 ×)是我们 Shift 层的写法, 不计入。
★★密度只数【括号里有汉字】的段: 「（{N:...}）」这种纯数值显示不是插话。两边同一口径重量: LoL 9.4/万字, 我们改写前 ≈95, 第一轮改写后 30.7。
「普攻」→「普通攻击」是用户拍板(10-06「真的要说普攻这个吗」/ 10-08「怎么还有普攻写法？」);
  ★10-13 再改:「全部改成攻击吧」(LoL 中文原文 攻击 644 / 普通攻击 39) ⇒「普通攻击」也禁用, 一律写「攻击」, 不是 LoL 数据(LoL 两种都用)。

用法: python tools/copy_lol_style_lint.py   (进 run-tests 门禁, 通过打印 ALL OK)
"""
import io, json, os, re, sys

try:
    sys.stdout.reconfigure(encoding='utf-8')
except Exception:
    pass

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FIELD = re.compile(r'^(brief|desc|detail|effectBrief|effectDesc\d*|descMelee|skill_desc)$')
BRACE = re.compile(r'\{[^{}]*\}')
HTML = re.compile(r'</?[a-zA-Z][^>]*>')
BB = re.compile(r'\[/?[a-z_]+(?:=[^\]]*)?\]')
PAREN = re.compile(r'[（(]([^（）()]*)[)）]')
BANNED = ['；', '——', '—', '…', '都算', '也算', '算作', '算一次', '照常', '对方', '打到', '打中', '每挨', '挨打', '归零', '清空',
          '白打', '顺手', '反正', '其实', '攒到', '攒够', '炸开', '打满', '普攻', '不需要手动', '吧。', '呢。', '啦', '嘛', '普通攻击',
          ## ★2026-10-15 反过来学(我们用、LoL 中文 0 次): 改为→转而/变为、等同于→相当于、强化下一次攻击→下次攻击、
          ##   结算(开发用语)、选择本技能/附带被动/打包被动→「被动：」、实时 / 不递减(LoL 不解释「会实时变」「不会递减」)
          '双抗', '双穿',   # 11-29 用户「不应该出现双抗这种口语化的东西…都应该改成护甲和魔抗」
          '改为', '等同于', '强化下一次攻击', '结算', '选择本技能', '附带被动', '打包被动', '实时', '不递减', '不会递减',
          ## 10-15 用户「每点攻击力？」: LoL 中文「每点」0 次 —— 换算写「结果（系数 来源）」或「基于…」
          '每点',
          ## 11-27 用户「开打第多少秒啊？这个按规矩来了吗？」: 口语; 云顶中文写「战斗开始时 / 战斗开始 X 秒后」
          '开打',
          ## 11-27 用户「定局那一路上…你要按规矩来行不行啊」: 路名只许全称 上路战场 / 下路战场 / 终极战场(10-07 用户定)
          '决胜场', '定局的那一路', '定局路',
          ## 11-27 用户指「范围伤害也打不到」: 口语
          '打不到',
          ## 11-29 用户「变回是不是有点口语化」: 状态结束写「X 结束」
          '变回原样']
PAREN_MAX = 28            # LoL 实测最长括号段
PAREN_DENSITY_MAX = 15.0  # 每万字【含汉字】括号段数上限(LoL 同口径实测 9.4)
CJK = re.compile(r'[\u4e00-\u9fff]')
UNIT_SPAN = re.compile(r'<span class="([^"]+)">([^<]*)</span>')
UNIT_END = re.compile(r'(\u79d2|\u7801|\u6b21|\u5c42|\u6bb5)\s*$')   # 秒码次层段(段 2026-10-14 补: 「共 N 段」)
## ★2026-10-15: 伤害红(物理色)只给伤害数值。用户看嘲讽截图「9% 减伤」是红的 —— {N:} 被当成「随便一个算出来的数」用,
##   手写的 <span class="val-atk"> 也被拿来强调「永久」「首次」这类普通词(60 处)。中性数值用 {E:}, 回复用 {H:}。
RED_SPAN_CLS = ('val-atk', 'val-normal')
N_TAG = re.compile(r'\{N:[^}]*\}')
CLAUSE_END = re.compile(r'[，。；\n]')
## ★2026-10-15: 只有伤害数值上色(用户 10-13「颜色按他们的规则来」: 其他数字一律白)。治疗/护盾/护甲/增益数值用 {E:},
##   带色的 {H:}{S:}{D:}{B:} 一律不许(本次清掉 82 处)。
COLORED_NONDMG = re.compile(r'\{[HSDB]:')
## ★2026-10-15: 系数写成百分比「70% 攻击力」, 不写「0.7×攻击力」(LoL 中文 0 次)。公式组「（…= 结果）」里的 × 是算式, 不算;
##   乘积式「×攻击力×目标最大生命值」与「×(1+攻击速度)」也不算。
## 11-27: 结果也可以是「未知」(属性取决于主人的召唤物, 用户「你这都填未知，我觉得也可以」)
FORMULA_GROUP = re.compile(r'[\uff08(]((?:[^\uff08\uff09()]|\([^()]*\))*?)=\s*(\{[A-Z]:[^}]+\}%?|\u672a\u77e5)\s*[\uff09)]')
TIMES_STAT = re.compile(r'\u00d7(\u653b\u51fb\u529b|\u6700\u5927\u751f\u547d\u503c|\u62a4\u7532|\u9b54\u6297)(?!\u00d7)')
## ★2026-10-15: 不写范围码数。LoL 865 个技能只有 25 个在正文写范围数值, 「命中第一个敌人」类 45 个写码数 0 个;
##   写出来的都是范围本身就是效果的(射程增减 / 形态射程 / 按距离加伤)。本次删了 125 处。
MA_NUM = re.compile(r'(\{[A-Z]:[^}]+\}|\d)\s*\u7801')
## 11-28: \u300c\u6bcf\u79fb\u52a8 N \u7801\u300d(140 \u9a91\u67aa\u51b2\u52bf\u6309\u79fb\u52a8\u8ddd\u79bb\u79ef\u6512) \u2014\u2014 \u8ddd\u79bb\u672c\u8eab\u5c31\u662f\u6548\u679c, \u540c\u300c\u8ddd\u79bb\u6bcf\u6709\u300d
MA_KEEP = re.compile(r'\u5c04\u7a0b|\u8ddd\u79bb\u6bcf\u6709|\u6bcf\u8fdc\u79bb|\u6bcf\u8f6c\u5316|\u2194|\u589e\u9ad8|\u534a\u5f84\u989d\u5916|\u6bcf\u79fb\u52a8')
YUE = re.compile(r'越[^，。；\n]{0,14}越')
UNIT_DMG = re.compile(r'\u4f24\u5bb3|\u62a4\u76fe|\u751f\u547d|\u653b\u51fb\u529b|\u6cbb\u7597|\u56de\u590d')


def _strip(s):
    return BB.sub('', HTML.sub('', BRACE.sub('', s)))


## 11-29 用户「有的时候是自己的最大生命值，有的时候是目标最大生命值，那怎么区分呢？」:
##   「其 / 该敌人 …最大生命值」归属不明(同一个「其」有时指目标、有时指携带者, 渲染只能猜, 145 就猜错算成了携带者的)。
##   规矩(照 LoL): 目标的一律写「目标最大生命值」(不挂图标、对局不换算); 自己的写「最大生命值」/「携带者 / 自身最大生命值」。
HP_OWNER = re.compile(r'(其|该敌人)(?:相当于)?[\s\d./%{}#的]*最大生命值')


def violations(text):
    out = []
    plain = _strip(text)
    for w in BANNED:
        if w in plain:
            out.append('禁用「%s」' % w)
    ## 11-29 用户: 「变为」只许「变为…状态」(LoL 37 处全是这种: 变为隐形状态 / 幽灵状态 / 不可被选取状态);
    ##   射程 / 攻击方式 / 数值改了用 替换为 / 转而 / 提升至 / 化为 / 获得近战攻击(LoL 豹女)
    for m_bw in re.finditer(r'变为(?![^，。；\n]{0,14}状态)', plain):
        out.append('禁用「变为」(只许「变为…状态」)「%s」' % plain[max(0, m_bw.start() - 6):m_bw.end() + 6])
    m_hp = HP_OWNER.search(BRACE.sub('#', plain))
    if m_hp:
        out.append('最大生命值归属不明「%s」(目标的写「目标最大生命值」, 自己的写「最大生命值」/「携带者 / 自身最大生命值」)' % m_hp.group(0))
    for m in PAREN.finditer(BRACE.sub('{}', text)):
        inner = m.group(1)
        ## 11-28: 「% 目标已损失生命值 / % 目标最大生命值」也是公式括号
        if '=' in inner or '×' in inner or re.search(r'%\s*(目标)?(攻击力|最大生命值|已损失生命值|护甲|魔抗)', inner):
            continue
        core = _strip(inner)
        if len(core) > PAREN_MAX:
            out.append('括号过长「%s」' % core)
    ## ★2026-10-14: 「N 秒 / 码 / 次 / 层」不上色。LoL 688 条详细版 tooltip 实测: 这类数字不在任何颜色标签里 952 处、
    ##   在标签里 14 处(C:/tmp/lol_corpus_stats.py ②)。上色的是伤害 / 控制词 / 专名 / 属性词, 不是时长距离次数。
    ##   val-emph 本来就不出色, 不算。
    for m in UNIT_SPAN.finditer(text):
        cls, inner = m.group(1), m.group(2)
        if cls != 'val-emph' and UNIT_END.search(BRACE.sub('N', inner)) and (BRACE.search(inner) or re.search(r'\d', inner)) \
                and not UNIT_DMG.search(inner):
            out.append('数字带单位却上了色「%s」' % _strip(inner))
    for m in UNIT_SPAN.finditer(text):
        if m.group(1) in RED_SPAN_CLS and '伤害' not in _strip(m.group(2)):
            out.append('伤害红用在非伤害上「%s」' % _strip(m.group(2)))
    ## ★2026-10-15: 汉字与汉字之间不留空格(「秒 蓄力」「生命偷取 和」「回复 自身」63 处)。空格只挨着数值; 「X×攻击力 物理伤害」这种旧式算式例外。
    for m in re.finditer(r'[一-鿿，。、）] +[一-鿿（]', HTML.sub('', text)):
        seg = re.split(r'[，。；：\n]', HTML.sub('', text)[:m.start() + 1])[-1]
        if '×' not in seg and not re.search('[♠♥♦♣]', seg):
            out.append('汉字间多余空格「%s」' % m.group(0))
    if COLORED_NONDMG.search(text):
        out.append('非伤害数值上了色「%s」' % COLORED_NONDMG.search(text).group(0))
    masked = FORMULA_GROUP.sub(lambda m: '_' * len(m.group(0)), text)
    for m in TIMES_STAT.finditer(masked):
        if not masked[m.end():m.end() + 2].startswith('\u00d7('):
            out.append('系数写成了「×%s」' % m.group(1))
    for sent in re.split(r'[\u3002\n]', HTML.sub('', text)):
        if MA_NUM.search(sent) and not MA_KEEP.search(sent):
            out.append('\u5199\u4e86\u8303\u56f4\u7801\u6570\u300c%s\u300d' % sent[:24])
    ## ★2026-11-27 用户「这些描述…规矩规定的不会有这么 AI 味吧」「这八句肯定要改」: 不写「越 X 越 Y」这种不给数的比较句,
    ##   写具体机制或数字(「按消耗的龟能」「每损失 1% 生命值」「至多提高 X%」)。
    if YUE.search(plain):
        out.append('「越…越…」比较句「%s」' % YUE.search(plain).group(0))
    for m in N_TAG.finditer(text):
        rest = HTML.sub('', text[m.end():])
        e = CLAUSE_END.search(rest)
        if '伤害' not in (rest[:e.start()] if e else rest):
            out.append('{N:} 后面不是伤害「%s」' % _strip(rest[:12]))
    return out


def _walk(o, path, acc, file):
    if isinstance(o, dict):
        for k, v in o.items():
            if isinstance(v, str) and FIELD.match(k) and re.search(r'[\u4e00-\u9fff]', v):
                acc.append((file, path + '.' + k, v))
            elif isinstance(v, (dict, list)):
                _walk(v, path + '.' + str(k), acc, file)
    elif isinstance(o, list):
        for i, x in enumerate(o):
            label = x.get('id', i) if isinstance(x, dict) else i
            _walk(x, path + '[%s]' % label, acc, file)


def collect():
    acc = []
    for f in ['data/pets.json', 'data/phase2-equipment.json', 'data/status.json']:   # status.json 2026-10-15 补: 状态页的「结算」「普攻」一直漏着
        _walk(json.load(io.open(os.path.join(ROOT, f), encoding='utf-8')), '', acc, f)
    ## ★2026-10-13 补 phase2_types.gd(羁绊机制 TYPE_INTRO + 逐档 TIER_DESCS): 原来不扫, 枪羁绊里的「；」「——」「→」一直漏着
    for f in ['scripts/gamedata/minion_codex.gd', 'scripts/gamedata/glossary.gd', 'scripts/gamedata/phase2_types.gd', 'scripts/scenes/TrainerConfigScene.gd',   # 训龟大师技能说明 2026-10-15 补
              'scripts/gamedata/chest_loot.gd', 'scripts/systems/equip/gremlin_gun.gd', 'scripts/gamedata/equip_tier_labels.gd',   # 图鉴分星表标签 11-29(「双抗」漏网过)   # 古灵精怪枪说明卡 11-29
              'scripts/scenes/week_reveal.gd',
              ## 2026-11-27 补图鉴召唤物页(龟蛋页写了「开打」「上路、下路和决胜场」没人拦; 用户「你到底有没有吸取过教训啊」)
              'scripts/gamedata/summon_codex.gd', 'scripts/gamedata/summon_codex_equip.gd', 'scripts/gamedata/summon_codex_misc.gd']:   # 宝箱龟战利品说明 2026-10-22 补(原来写「普攻」「×2」「1.0×ATK」没人拦)
        s = io.open(os.path.join(ROOT, f), encoding='utf-8').read()
        for m in re.finditer(r'"((?:[^"\\\n]|\\.)*[\u4e00-\u9fff](?:[^"\\\n]|\\.)*)"', s):
            ls = s.rfind('\n', 0, m.start()) + 1
            ## 图鉴分星表标签本来就短(「双抗 +#」5 个字): 这个文件不按长度跳过(11-29 变异测出漏网)
            if s[ls:m.start()].lstrip().startswith('#') or (len(m.group(1)) < 8 and not f.endswith('equip_tier_labels.gd')):
                continue
            acc.append((f, 'L%d' % (s.count('\n', 0, m.start()) + 1), m.group(1)))
    return acc


def selftest():
    ## 已知阳性: 用户截图里那一句原文 + 分号 + 破折号; 已知阴性: 数值展开式与 LoL 式短限定语。
    pos = '对敌人造成的所有伤害（普攻、技能、真实伤害都算）按目标的稀有度提升；持续 3 秒——（' + '很长' * 15 + '）'
    neg = '造成（{C:X%}%×攻击力 = {N:ATK}）物理伤害，施加一层【灵火】（最多 3 层）。'
    vp, vn = violations(pos), violations(neg)
    assert any('都算' in x for x in vp) and any('；' in x for x in vp) and any('括号' in x for x in vp), vp
    assert vn == [], vn
    ## 单位数字: 阳性 = 上色的「{C:X} 秒」; 阴性 = 不上色的同一句 / 上色的伤害数值 / val-emph
    up = violations('护盾持续 <span class="val-atk">{C:A.SEC} 秒</span>。')
    un = violations('护盾持续 {C:A.SEC} 秒，造成 <span class="val-atk">{N:ATK} 物理伤害</span>，<span class="val-emph">持续 3 秒</span>。')
    assert any('单位' in x for x in up), up
    assert un == [], un
    ## 伤害红: 阳性 = 红色「永久」/ {N:} 跟减伤; 阴性 = {N:} 跟（公式）物理伤害 / {E:} 跟减伤
    rp = violations('获得 <span class="val-atk">永久</span>护盾和 {N:DEF*0.5}% 减伤。')
    rn = violations('造成（{C:A%}%×攻击力 = {N:ATK}）+（{C:B%}% 最大生命值）物理伤害，并获得 {E:DEF*0.5}% 减伤。')
    assert any('永久' in x for x in rp) and any('{N:}' in x for x in rp), rp
    assert rn == [], rn
    assert any('\u7801\u6570' in x for x in violations('\u5bf9 {C:A.R} \u7801\u5185\u7684\u654c\u4eba\u9020\u6210 {N:ATK} \u7269\u7406\u4f24\u5bb3\u3002')), '\u7801\u6570\u9633\u6027'
    assert not any('\u7801\u6570' in x for x in violations('\u83b7\u5f97 {C:A.R} \u7801\u5c04\u7a0b\u3002')), '\u7801\u6570\u9634\u6027'
    assert any('\u4e0a\u4e86\u8272' in x for x in violations('\u56de\u590d {H:HP} \u751f\u547d\u503c\u3002')), '\u975e\u4f24\u5bb3\u8272\u9633\u6027'
    assert any('\u00d7' in x for x in violations('\u9020\u6210 0.7\u00d7\u653b\u51fb\u529b \u7269\u7406\u4f24\u5bb3\u3002')), '\u00d7\u9633\u6027'
    assert not any('\u00d7' in x for x in violations('\u9020\u6210\uff08{C:A%}%\u00d7\u653b\u51fb\u529b({ATK}) = {N:ATK}\uff09\u7269\u7406\u4f24\u5bb3\u3002')), '\u00d7\u9634\u6027'
    assert any('空格' in x for x in violations('每 {C:A} 秒 蓄力一次。')), '空格阳性'
    assert any('越' in x for x in violations('生命值越低移动越快。')), '越阳性'
    assert not any('越' in x for x in violations('飞越障碍，超越敌人。')), '越阴性'
    assert not any('空格' in x for x in violations('每 {C:A} 秒蓄力一次，造成 {N:ATK} 物理伤害。')), '空格阴性'


def main():
    selftest()
    acc = collect()
    bad = []
    n_par = 0
    n_chars = 0
    for f, p, t in acc:
        n_chars += len(_strip(t))
        n_par += sum(1 for m in PAREN.finditer(BRACE.sub('{}', t)) if '=' not in m.group(1) and '×' not in m.group(1) and not re.search(r'%\s*(攻击力|最大生命值|护甲|魔抗)', m.group(1))
                     and CJK.search(_strip(m.group(1))))
        ## 11-29 用户「库里面要么就统一」: 装备说明不写「被动：」「主动：」(自走棋装备全是自动触发, 「主动」会让玩家去找按钮; 云顶不标)
        if 'phase2-equipment' in f and re.search(r'(^|\n)(被动|主动)：', t):
            bad.append('%s %s: %s' % (f, p, '装备说明不写「被动：」「主动：」标签'))
        for v in violations(t):
            bad.append('%s %s: %s' % (f, p, v))
    dens = n_par / max(1, n_chars) * 10000.0
    print('  [分母] 扫了 %d 段玩家文案(龟 / 装备 / 小将 / 名词解释) / %d 字' % (len(acc), n_chars))
    print('  括号密度(含汉字) %.1f / 万字(上限 %.0f, LoL 9.4)' % (dens, PAREN_DENSITY_MAX))
    if dens > PAREN_DENSITY_MAX:
        bad.append('全部文案: 括号密度 %.1f/万字 > %.0f(括号插话太多, 写进正句或删)' % (dens, PAREN_DENSITY_MAX))
    if len(acc) < 400:
        print('  [FAIL] 分母过小(<400): 扫描范围漂了, 空检查不是通过')
        return 1
    for b in bad[:40]:
        print('  [FAIL] ' + b)
    if bad:
        print('FAILED: %d 处(规则与 LoL 实测依据见本文件头)' % len(bad))
        return 1
    print('ALL OK — 文案体例(无分号/破折号/括号插话/口语词/「普攻」)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
