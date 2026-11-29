"""006 千刃风暴 特效贴图(11-29 重做)。确定性: 重跑逐字节相同。
分层设计: docs/studies/20261129-千刃风暴-分层设计表.md
参考研究: docs/studies/20261129-艾瑞莉娅先锋之刃-参考研究.md(只学分层 / 节奏 / 拖尾 / 命中; 贴图全部在这里自己算)
- sword.png      钢剑本体(带颜色; 剑尖朝上、柄头在最下一行): 剑身两面受光 + 血槽 + 刃口高光 + 护手青宝石 + 缠柄 + 柄头, 1 像素暗描边
- sword_glow.png 剑剪影模糊(白色 + alpha, 颜色在材质里调); 四周各留 PAD 像素, 柄头行与 sword.png 对齐
- 其余全是白色 + alpha 的底层贴图(颜色在材质里调): trail / slot / line / band / mote / star / slash / shard / pillar
用法: python tools/assetgen/sword_storm_tex.py
"""
import math
import os
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'swordstormfx')

SW, SH = 64, 256          # 剑贴图
PAD = 16                  # 光晕四周留白(像素)
SS = 4                    # 每像素 4×4 超采样


def save(im, name):
    os.makedirs(OUT, exist_ok=True)
    im.save(os.path.join(OUT, name), optimize=False)


def clamp01(v):
    return 0.0 if v < 0.0 else (1.0 if v > 1.0 else v)


def gray(w, h, fn):
    im = Image.new('RGBA', (w, h), (255, 255, 255, 0))
    px = im.load()
    for y in range(h):
        for x in range(w):
            px[x, y] = (255, 255, 255, int(round(clamp01(fn(x, y)) * 255)))
    return im


def hsh(x, s=0):
    v = math.sin(x * 12.9898 + s * 78.233) * 43758.5453
    return v - math.floor(v)


def vnoise1(x, s=0):
    xi = math.floor(x)
    xf = x - xi
    u = xf * xf * (3 - 2 * xf)
    return hsh(xi, s) * (1 - u) + hsh(xi + 1, s) * u


# ════════════════════════ 剑本体 ════════════════════════
# 坐标: 像素中心 (x+0.5, y+0.5); cx = 剑中线; y 自上而下。
CX = SW / 2.0
TIP_Y = 5.0          # 剑尖
SHOULDER_Y = 44.0    # 剑尖弧收到全宽
GUARD_Y0, GUARD_Y1 = 176.0, 187.0
GRIP_Y1 = 226.0
POMMEL_C, POMMEL_R = 238.0, 8.5
BLADE_W = 7.6        # 剑身半宽(像素)


def blade_hw(y):
    if y < TIP_Y or y > GUARD_Y0:
        return -1.0
    if y < SHOULDER_Y:
        k = (y - TIP_Y) / (SHOULDER_Y - TIP_Y)
        return BLADE_W * (k ** 0.7)
    # 剑身往护手略加宽(0.6 像素), 读得出锻造的锥度
    return BLADE_W + 0.6 * (y - SHOULDER_Y) / (GUARD_Y0 - SHOULDER_Y)


def guard_hit(x, y):
    dx = abs(x - CX)
    if GUARD_Y0 <= y <= GUARD_Y1 and dx <= 24.0:
        return True
    # 两端圆头, 略往上翘
    for sx in (-1, 1):
        ex, ey = CX + sx * 24.0, (GUARD_Y0 + GUARD_Y1) / 2.0 - 1.5
        if (x - ex) ** 2 + (y - ey) ** 2 <= 6.2 ** 2:
            return True
    return False


def part(x, y, grow=0.0):
    """返回该点属于哪个部件(None = 空)。grow > 0 用于描边的膨胀判定。"""
    dx = abs(x - CX)
    hw = blade_hw(y)
    if hw >= 0 and dx <= hw + grow and y >= TIP_Y - grow:
        return 'blade'
    if y < TIP_Y and grow > 0 and (x - CX) ** 2 + (y - TIP_Y) ** 2 <= grow ** 2:
        return 'blade'
    if guard_hit(x, y) or (grow > 0 and (guard_hit(x - grow, y) or guard_hit(x + grow, y) or guard_hit(x, y - grow) or guard_hit(x, y + grow))):
        return 'guard'
    if GUARD_Y1 < y <= GRIP_Y1 + grow and dx <= 4.2 + grow:
        return 'grip'
    if (x - CX) ** 2 + (y - POMMEL_C) ** 2 <= (POMMEL_R + grow) ** 2:
        return 'pommel'
    return None


def mix(a, b, t):
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


STEEL_LIT = (226, 234, 244)
STEEL_MID = (168, 182, 202)
STEEL_DARK = (104, 120, 146)
EDGE = (248, 252, 255)
FULLER = (92, 110, 140)
ICE = (150, 232, 255)
GUARD = (66, 84, 116)
GUARD_HI = (168, 188, 220)
LEATHER = (58, 46, 66)
LEATHER_HI = (98, 84, 108)
OUTLINE = (22, 30, 50)


def shade(p, x, y):
    dx = x - CX
    if p == 'blade':
        hw = max(0.6, blade_hw(y))
        u = dx / hw                     # -1 左刃口 … +1 右刃口
        # 两面: 左面迎光、右面背光, 中线一道棱
        c = mix(STEEL_LIT, STEEL_MID, clamp01((u + 0.15) * 2.2)) if u < 0.15 else mix(STEEL_MID, STEEL_DARK, clamp01((u - 0.15) * 1.4))
        # 血槽: 剑身中段一条暗槽, 槽左沿一道亮线
        if 52.0 < y < 168.0:
            fade = clamp01((y - 52.0) / 10.0) * clamp01((168.0 - y) / 10.0)
            if abs(dx) < 1.3:
                c = mix(c, FULLER, 0.85 * fade)
            elif -2.4 < dx <= -1.3:
                c = mix(c, EDGE, 0.55 * fade)
        # 刃口: 离边缘 1.6 像素内是开过锋的亮边, 带一点冷青
        e = hw - abs(dx)
        if e < 1.6:
            c = mix(c, mix(EDGE, ICE, 0.35), clamp01(1.0 - e / 1.6) * 0.9)
        # 越近剑尖越亮
        c = mix(c, EDGE, 0.35 * clamp01((70.0 - y) / 65.0))
        return c
    if p == 'guard':
        gy = (y - GUARD_Y0) / (GUARD_Y1 - GUARD_Y0)
        c = mix(GUARD_HI, GUARD, clamp01(gy * 1.6))
        # 中央宝石
        r = math.hypot(dx, y - (GUARD_Y0 + GUARD_Y1) / 2.0)
        if r < 5.2:
            c = mix(ICE, (255, 255, 255), clamp01(1.0 - r / 2.6))
        return c
    if p == 'grip':
        band = ((y - GUARD_Y1) + dx * 0.9) % 6.0
        c = LEATHER_HI if band < 2.0 else LEATHER
        return mix(c, (30, 24, 36), clamp01(dx / 4.2) * 0.5)
    if p == 'pommel':
        r = math.hypot(x - CX + 2.5, y - POMMEL_C + 2.5)
        c = mix(GUARD_HI, GUARD, clamp01(r / 10.0))
        if math.hypot(dx, y - POMMEL_C) < 2.6:
            c = ICE
        return c
    return (0, 0, 0)


def sword():
    im = Image.new('RGBA', (SW, SH), (0, 0, 0, 0))
    px = im.load()
    for y in range(SH):
        for x in range(SW):
            r = g = b = 0.0
            a = 0.0
            for sy in range(SS):
                for sx in range(SS):
                    fx = x + (sx + 0.5) / SS
                    fy = y + (sy + 0.5) / SS
                    p = part(fx, fy)
                    if p is not None:
                        c = shade(p, fx, fy)
                        r += c[0]; g += c[1]; b += c[2]; a += 1.0
                    elif part(fx, fy, 1.1) is not None:
                        r += OUTLINE[0] * 0.85; g += OUTLINE[1] * 0.85; b += OUTLINE[2] * 0.85; a += 0.85
            n = SS * SS
            if a > 0:
                px[x, y] = (int(round(r / a)), int(round(g / a)), int(round(b / a)), int(round(a / n * 255)))
    return im


def sword_glow(sw):
    a = sw.getchannel('A')
    canvas = Image.new('L', (SW + PAD * 2, SH + PAD * 2), 0)
    canvas.paste(a, (PAD, PAD))
    bl = canvas.filter(ImageFilter.GaussianBlur(5.0))
    bl = bl.point(lambda v: min(255, int(v * 2.0)))
    im = Image.new('RGBA', canvas.size, (255, 255, 255, 0))
    im.putalpha(bl)
    return im


# ════════════════════════ 底层贴图(白 + alpha) ════════════════════════

# trail 32×256: 竖向拖尾, 头在上(最亮最宽)往下变暗变细; 竖向流纹
def trail(x, y, w=32, h=256):
    v = y / (h - 1.0)                       # 0 头 … 1 尾
    u = (x + 0.5) / w * 2 - 1
    width = 0.75 * (1.0 - v) ** 0.6 + 0.08
    core = math.exp(-(u / (width * 0.35)) ** 2)
    halo = math.exp(-(u / width) ** 2) * 0.45
    streak = 0.65 + 0.35 * vnoise1(u * 9.0 + 3.0, 7) * (0.5 + 0.5 * vnoise1(v * 6.0 + u * 2.0, 3))
    head = clamp01(v / 0.04)                # 头部 4% 软收, 不是一刀平切
    return (core + halo) * streak * ((1.0 - v) ** 1.4) * head


# slot 128×32: 贴地召唤缝(横向细长透镜, 白核 + 软光)
def slot(x, y, w=128, h=32):
    u = (x + 0.5) / w * 2 - 1
    v = (y + 0.5) / h * 2 - 1
    taper = max(0.0, 1.0 - u * u) ** 0.8
    core = math.exp(-(v / (0.16 * taper + 1e-3)) ** 2) * taper
    halo = math.exp(-(v / (0.55 * taper + 1e-3)) ** 2) * taper * 0.35
    return core + halo


# line 256×16: 贴地召唤线(细, 两头收)
def line(x, y, w=256, h=16):
    u = (x + 0.5) / w * 2 - 1
    v = (y + 0.5) / h * 2 - 1
    ends = clamp01((1.0 - abs(u)) / 0.2)
    dash = 0.55 + 0.45 * (0.5 + 0.5 * math.cos(u * math.pi * 14.0))
    return (math.exp(-(v / 0.12) ** 2) * dash + math.exp(-(v / 0.5) ** 2) * 0.25) * ends


# band 256×64: 贴地前沿带(沿横向铺满整排)。v=0 一侧是前沿(一道窄亮边), 往 v=1 拖一截渐隐的尾流; 整体很淡, 不是一道激光
def band(x, y, w=256, h=64):
    u = (x + 0.5) / w * 2 - 1
    v = (y + 0.5) / h
    ends = clamp01((1.0 - abs(u)) / 0.2)
    ripple = 0.75 + 0.25 * vnoise1(u * 14.0, 11)
    edge = math.exp(-((v - 0.08) / 0.05) ** 2) * 0.55
    wake = clamp01(v / 0.08) * (1.0 - v) ** 1.6 * 0.5
    return (edge + wake) * ends * ripple


# mote 32: 柔光点
def mote(x, y, n=32):
    r = math.hypot((x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1)
    return math.exp(-(r / 0.22) ** 2) + math.exp(-(r / 0.55) ** 2) * 0.35


# star 64: 四尖星闪(横竖两道长、斜向两道短)
def star(x, y, n=64):
    dx = (x + 0.5) / n * 2 - 1
    dy = (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    a = math.exp(-(r / 0.12) ** 2)
    a += math.exp(-(abs(dy) / 0.035) ** 2) * max(0.0, 1.0 - abs(dx)) ** 2
    a += math.exp(-(abs(dx) / 0.035) ** 2) * max(0.0, 1.0 - abs(dy)) ** 2
    d1 = abs(dx - dy) / 1.414
    d2 = abs(dx + dy) / 1.414
    a += 0.45 * math.exp(-(d1 / 0.03) ** 2) * max(0.0, 1.0 - r / 0.5) ** 2
    a += 0.45 * math.exp(-(d2 / 0.03) ** 2) * max(0.0, 1.0 - r / 0.5) ** 2
    return a


# slash 32×256: 命中斩光(竖向细长透镜, 上端尖、下端拖长)
def slash(x, y, w=32, h=256):
    u = (x + 0.5) / w * 2 - 1
    v = (y + 0.5) / h                       # 0 上(前) … 1 下(后)
    prof = math.sin(math.pi * v ** 0.75) ** 1.2
    core = math.exp(-(u / (0.12 * prof + 1e-3)) ** 2) * prof
    halo = math.exp(-(u / (0.5 * prof + 1e-3)) ** 2) * prof * 0.4
    return core + halo


# shard 16×32: 钢屑(尖朝上的细长三角, 底端稍亮)
def shard(x, y, w=16, h=32):
    u = (x + 0.5) / w * 2 - 1
    v = (y + 0.5) / h
    hw = 0.9 * v ** 0.9
    if abs(u) > hw:
        return clamp01(1.0 - (abs(u) - hw) / 0.15) * 0.4 * v
    return 0.55 + 0.45 * v


# pillar 32×128: 出剑竖光(底亮往上淡)
def pillar(x, y, w=32, h=128):
    u = (x + 0.5) / w * 2 - 1
    v = (y + 0.5) / h                       # 0 顶 … 1 底
    return (math.exp(-(u / 0.18) ** 2) + math.exp(-(u / 0.55) ** 2) * 0.35) * (v ** 1.5) * clamp01((1.0 - v) / 0.05 + 0.6)


def main():
    sw = sword()
    save(sw, 'sword.png')
    save(sword_glow(sw), 'sword_glow.png')
    save(gray(32, 256, trail), 'trail.png')
    save(gray(128, 32, slot), 'slot.png')
    save(gray(256, 16, line), 'line.png')
    save(gray(256, 64, band), 'band.png')
    save(gray(32, 32, mote), 'mote.png')
    save(gray(64, 64, star), 'star.png')
    save(gray(32, 256, slash), 'slash.png')
    save(gray(16, 32, shard), 'shard.png')
    save(gray(32, 128, pillar), 'pillar.png')


if __name__ == '__main__':
    main()
