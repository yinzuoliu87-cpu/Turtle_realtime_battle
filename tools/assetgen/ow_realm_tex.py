"""136 千面 拉进千变世界 / 偷属性 / 出来 / 携带者身上 的灰度贴图(白色 + alpha, 颜色在材质 / modulate 里调)。确定性: 重跑逐字节相同。
分层设计: docs/studies/20261129-千面进出与偷属性-分层设计表.md
参考研究: docs/studies/20261129-莫德凯撒R进出与偷属性-参考研究.md(只学分层; 贴图全部在这里自己算)
底层元素(柔光 / 爆光 / 星芒 / 竖光柱 / 火星)共用 assets/sprites/vfx/ftjfx/(CLAUDE.md §10.5 底层小元素可以跨特效共用)。
用法: python tools/assetgen/ow_realm_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'owfx')


def save(im, name):
    os.makedirs(OUT, exist_ok=True)
    im.save(os.path.join(OUT, name), optimize=False)


def cl(v):
    return max(0.0, min(1.0, v))


def gray(w, h, fn):
    im = Image.new('RGBA', (w, h), (255, 255, 255, 0))
    px = im.load()
    for y in range(h):
        for x in range(w):
            px[x, y] = (255, 255, 255, int(round(cl(fn(x, y)) * 255)))
    return im


def strip(frames):
    w, h = frames[0].size
    o = Image.new('RGBA', (w * len(frames), h), (255, 255, 255, 0))
    for i, f in enumerate(frames):
        o.paste(f, (i * w, 0))
    return o


def hsh(x, y, s=0):
    v = math.sin(x * 12.9898 + y * 78.233 + s * 37.719) * 43758.5453
    return v - math.floor(v)


def vnoise(x, y, s=0):
    xi, yi = math.floor(x), math.floor(y)
    xf, yf = x - xi, y - yi
    u, v = xf * xf * (3 - 2 * xf), yf * yf * (3 - 2 * yf)
    return (hsh(xi, yi, s) * (1 - u) + hsh(xi + 1, yi, s) * u) * (1 - v) + (hsh(xi, yi + 1, s) * (1 - u) + hsh(xi + 1, yi + 1, s) * u) * v


def fbm(x, y, s=0, o=3):
    a, t, f = 0.5, 0.0, 1.0
    for i in range(o):
        t += a * vnoise(x * f, y * f, s + i * 7)
        a *= 0.5
        f *= 2.0
    return t / 0.875


def polar(x, y, n):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    return math.hypot(dx, dy), math.atan2(dy, dx)


# ① lockring 256: 锁定圈(细亮环 + 内侧 12 道向内刻痕 + 外侧软光)
def lockring(x, y, n=256):
    r, a = polar(x, y, n)
    band = math.exp(-((r - 0.9) / 0.02) ** 2)
    halo = math.exp(-((r - 0.9) / 0.07) ** 2) * 0.3
    k = (a / math.tau * 12) % 1.0
    tick = 0.0
    if 0.68 < r < 0.86:
        tick = max(0.0, 1 - abs(k - 0.5) / 0.05) * (1 - abs(r - 0.77) / 0.09) * 0.9
    return band + halo + tick


# ③ tether 4×(256×48): 魂索 —— 两股扭在一起的光带, 两头收细, 每格相位往前挪(往被抓的人那头流)
def tether_frame(fi):
    w, h = 256, 48

    def fn(x, y):
        u = (x + 0.5) / w
        v = (y + 0.5) / h * 2 - 1
        taper = math.sin(math.pi * u) ** 0.6
        ph = fi / 4.0 * math.tau
        out = 0.0
        for k, (amp, fr, s) in enumerate([(0.42, 3.0, 0.0), (0.42, 3.0, math.pi)]):
            c = amp * taper * math.sin(u * fr * math.tau - ph + s)
            d = abs(v - c)
            out += math.exp(-(d / (0.09 + 0.05 * taper)) ** 2) * (0.75 + 0.25 * math.sin(u * 20 - ph * 2 + k))
        core = math.exp(-(v / 0.07) ** 2) * 0.5 * taper
        flick = 0.75 + 0.25 * fbm(u * 18 - fi * 1.3, v * 2, 5)
        return (out * 0.8 + core) * taper * flick
    return gray(w, h, fn)


# ④ flame 6×(96×192): 魂火裹身 —— 从下往上的鬼火舌, 每格往上滚
def flame_frame(fi):
    w, h = 96, 192

    def fn(x, y):
        u = (x + 0.5) / w * 2 - 1
        v = 1 - (y + 0.5) / h           # 0 底 → 1 顶
        rise = fi / 6.0
        n = fbm(u * 2.2 + 3, v * 3.2 - rise * 3.2, 21)
        width = (1 - v) ** 0.7 * 0.95 + 0.05
        edge = 1 - abs(u) / max(0.05, width * (0.75 + 0.5 * n))
        tongue = fbm(u * 4 + 9, v * 6 - rise * 6, 33)
        a = cl(edge * 1.6) * cl((tongue - v * 0.85) * 2.2 + 0.4)
        base = cl(1 - v * 4) * cl(1 - abs(u) * 1.1)
        return cl(a + base * 0.5)
    return gray(w, h, fn)


# ⑤ splash 256: 锯齿碎浆 —— 贴地, 一圈朝外的尖角(参考原版尖角朝外的那片), 中间亮, 边缘带噪声
SP = [(i / 11 * math.tau + (hsh(i, 3, 9) - 0.5) * 0.35, 0.62 + hsh(i, 4, 9) * 0.36) for i in range(11)]


def splash(x, y, n=256):
    r, a = polar(x, y, n)
    rim = 0.5 + 0.05 * math.sin(a * 7 + 1.3)
    for a0, ln in SP:
        da = abs((a - a0 + math.pi) % math.tau - math.pi)
        rim = max(rim, ln * max(0.0, 1 - da / 0.22) ** 1.4 + 0.5 * (1 - max(0.0, 1 - da / 0.22)))
    rim *= 0.92 + 0.08 * fbm(math.cos(a) * 3 + 5, math.sin(a) * 3 + 5, 41)
    if r > rim:
        return 0.0
    k = r / rim
    body = 0.55 + 0.45 * (1 - k) ** 1.5
    edge = math.exp(-((1 - k) / 0.08) ** 2) * 0.6
    holes = cl((fbm(x / 22, y / 22, 47) - 0.32) * 3.0) if k > 0.3 else 1.0
    return cl((body + edge) * holes)


# ⑦ smoke 64: 暗烟团(普通混合用)
def smoke(x, y, n=64):
    r, a = polar(x, y, n)
    edge = 0.7 + 0.3 * fbm(math.cos(a) * 2 + 3, math.sin(a) * 2 + 3, 53)
    return max(0.0, 1 - r / edge) ** 1.2 * (0.7 + 0.3 * fbm(x / 10, y / 10, 59))


# ⑫ swirl 6×128: 胸前魂旋 —— 3 条旋臂 + 中心亮核 + 外缘碎烟, 每格转 60°/6 ⇒ 6 格一圈(3 臂对称, 6 格无缝)
def swirl_frame(fi):
    n = 128

    def fn(x, y):
        r, a = polar(x, y, n)
        if r > 1.0:
            return 0.0
        rot = fi / 6.0 * (math.tau / 3)
        arm = 0.5 + 0.5 * math.cos(3 * (a + rot) + r * 6.0)
        arm = arm ** 3
        wisp = fbm(r * 5 - fi * 0.4, (a + rot) * 1.6, 61)
        body = arm * (1 - r) ** 0.8 * (0.6 + 0.6 * wisp) * min(1.0, r / 0.12)
        core = math.exp(-r * r * 22) * 0.9
        halo = math.exp(-r * r * 4) * 0.25
        return body + core + halo
    return gray(n, n, fn)


# ⑭ wisp 4×(48×128): 升腾鬼影烟丝 —— 一缕细烟从下往上扭, 上端散开
def wisp_frame(fi):
    w, h = 48, 128

    def fn(x, y):
        u = (x + 0.5) / w * 2 - 1
        v = 1 - (y + 0.5) / h
        c = 0.35 * math.sin(v * 5.5 - fi / 4.0 * math.tau) * v
        d = abs(u - c)
        width = 0.12 + 0.35 * v
        a = math.exp(-(d / width) ** 2)
        n = fbm(u * 3 + 2, v * 4 - fi * 0.5, 67)
        fade = math.sin(math.pi * min(1.0, v * 1.05)) ** 0.8
        return a * fade * (0.5 + 0.7 * n)
    return gray(w, h, fn)


# ⑯ mask 192: 灵体面具 —— 上宽下窄的脸形, 两道斜挑眼缝 + 一道嘴缝镂空, 边缘发亮、内部半透明
def _mask_sd(u, v):
    """u, v ∈ [-1, 1], 返回 (在脸里吗, 离边缘多近 0..1, 是不是镂空)"""
    # 脸形: 上半椭圆 + 下半收尖
    if v < 0:
        inside = (u / 0.78) ** 2 + (v / 0.82) ** 2 <= 1
        dist = 1 - math.sqrt((u / 0.78) ** 2 + (v / 0.82) ** 2)
    else:
        half = 0.78 * (1 - (v / 0.95) ** 1.6) ** 0.8 if v < 0.95 else 0.0
        inside = abs(u) <= half
        dist = (half - abs(u)) / 0.78 if half > 0 else 0.0
        dist = min(dist, (0.95 - v) / 0.95)
    # 眼缝: 斜挑的叶形
    hole = False
    for sx in (-1, 1):
        ex, ey = sx * 0.34, -0.12
        du, dv = (u - ex) * sx, v - ey
        ang = -0.38
        ru = du * math.cos(ang) - dv * math.sin(ang)
        rv = du * math.sin(ang) + dv * math.cos(ang)
        if (ru / 0.24) ** 2 + (rv / 0.075) ** 2 <= 1:
            hole = True
    # 嘴缝: 一道弯月
    mv = v - 0.42 - 0.12 * (u / 0.3) ** 2
    if abs(u) < 0.28 and abs(mv) < 0.035 * (1 - (u / 0.28) ** 2) ** 0.5 + 0.005:
        hole = True
    return inside, cl(dist), hole


def mask(x, y, n=192):
    u, v = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    inside, dist, hole = _mask_sd(u, v)
    if not inside:
        return 0.0
    rim = math.exp(-(dist / 0.06) ** 2)
    fill = 0.28 + 0.22 * fbm(u * 3 + 1, v * 3 + 1, 71)
    brow = math.exp(-((v + 0.32) / 0.05) ** 2) * cl(1 - abs(u) / 0.6) * 0.35   # 眉骨一道亮
    if hole:
        return 0.0
    # 镂空边缘也亮一圈
    hglow = 0.0
    for dd in (0.03, 0.06):
        for ox, oy in ((dd, 0), (-dd, 0), (0, dd), (0, -dd)):
            if _mask_sd(u + ox, v + oy)[2]:
                hglow = max(hglow, 1 - dd / 0.07)
    return cl(rim + fill + brow + hglow * 0.9)


# ⑯ crack 192: 面具上的裂纹(从眉心往外 7 道折线)
CRK = []
for i in range(7):
    a0 = i / 7 * math.tau + (hsh(i, 1, 81) - 0.5) * 0.5
    CRK.append((a0, 0.6 + hsh(i, 2, 81) * 0.45))


def crack(x, y, n=192):
    u, v = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    inside, _, hole = _mask_sd(u, v)
    if not inside or hole:
        return 0.0
    cu, cv = u, v + 0.05   # 从面具中心(两眼之间偏下)往四周裂
    r = math.hypot(cu, cv)
    a = math.atan2(cv, cu)
    best = 0.0
    for a0, ln in CRK:
        if r > ln:
            continue
        wob = (vnoise(r * 8, a0 * 5, 83) - 0.5) * 0.35 * r
        da = abs((a - a0 - wob + math.pi) % math.tau - math.pi) * r
        best = max(best, max(0.0, 1 - da / (0.018 + 0.01 * (1 - r / ln))) * (1 - (r / ln) ** 4))
    return cl(best + math.exp(-r * r * 60) * 0.8)


# ⑰ shard 3×64: 面具碎片(三种不规则三 / 四边形, 边缘亮)
SHARDS = [
    [(0.10, 0.20), (0.92, 0.08), (0.55, 0.95)],
    [(0.05, 0.45), (0.60, 0.05), (0.95, 0.55), (0.40, 0.92)],
    [(0.20, 0.05), (0.85, 0.35), (0.30, 0.95)],
]


def _in_poly(px, py, poly):
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > py) != (yj > py) and px < (xj - xi) * (py - yi) / (yj - yi + 1e-9) + xi:
            inside = not inside
        j = i
    return inside


def _seg_d(px, py, a, b):
    ax, ay = a
    bx, by = b
    dx, dy = bx - ax, by - ay
    t = cl(((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy + 1e-9))
    return math.hypot(px - ax - t * dx, py - ay - t * dy)


def shard_frame(k):
    poly = SHARDS[k]

    def fn(x, y):
        u, v = (x + 0.5) / 64, (y + 0.5) / 64
        if not _in_poly(u, v, poly):
            return 0.0
        d = min(_seg_d(u, v, poly[i], poly[(i + 1) % len(poly)]) for i in range(len(poly)))
        return cl(0.35 + 0.2 * fbm(u * 5, v * 5, 91 + k) + math.exp(-(d / 0.04) ** 2))
    return gray(64, 64, fn)


save(gray(256, 256, lockring), 'lockring.png')
save(strip([tether_frame(i) for i in range(4)]), 'tether.png')
save(strip([flame_frame(i) for i in range(6)]), 'flame.png')
save(gray(256, 256, splash), 'splash.png')
save(gray(64, 64, smoke), 'smoke.png')
save(strip([swirl_frame(i) for i in range(6)]), 'swirl.png')
save(strip([wisp_frame(i) for i in range(4)]), 'wisp.png')
save(gray(192, 192, mask), 'mask.png')
save(gray(192, 192, crack), 'crack.png')
save(strip([shard_frame(i) for i in range(3)]), 'shard.png')
print('ok', OUT)
