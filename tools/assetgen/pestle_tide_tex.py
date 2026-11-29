"""090 镇海杵 潮水特效的公式底层元素(白色 + alpha, 颜色在材质 / modulate 里调)。确定性: 重跑逐字节相同。
只出两张底层小元素: stain(湿痕) / drop(水滴)。招牌形状(潮圈 / 漩涡 / 水花柱等)11-29 起改 Aseprite 手画(tools/assetgen/ase/pestle_tide*.lua),
原来这里的 foamring / whirl / splash 三张公式图已删(用户 11-29「完全就是程序制作的…特效师明明就是手画的」)。
分层设计: docs/studies/20261129-镇海杵-分层设计表.md
底层元素(柔光 / 爆光 / 星芒 / 竖光柱)共用 assets/sprites/vfx/ftjfx/。
用法: python tools/assetgen/pestle_tide_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'pestlefx')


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


# ①⑦ foamring 256: 翻卷白沫的潮水环 —— 外沿锯齿浪头(朝外翻), 环身带噪声白沫, 内侧淡水
def foamring(x, y, n=256):
    r, a = polar(x, y, n)
    crest = 0.90 + 0.04 * math.sin(a * 22) + 0.03 * (fbm(math.cos(a) * 4 + 7, math.sin(a) * 4 + 7, 11) - 0.5)
    if r > crest + 0.02:
        return 0.0
    edge = math.exp(-((r - crest) / 0.035) ** 2)
    foam = cl((fbm(x / 14.0, y / 14.0, 17) - 0.42) * 3.0) * math.exp(-((r - crest + 0.07) / 0.07) ** 2)
    inner = 0.18 * cl((r - 0.55) / 0.3) if r < crest else 0.0
    return cl(edge * 1.1 + foam * 0.9 + inner)


# ② whirl 4×128: 漩涡(4 条螺旋臂往里卷), 每格转 1/4 臂距 ⇒ 4 格循环无缝
def whirl_frame(fi):
    n = 128

    def fn(x, y):
        r, a = polar(x, y, n)
        if r > 1.0:
            return 0.0
        rot = fi / 4.0 * (math.tau / 4)
        arm = 0.5 + 0.5 * math.cos(4 * (a + rot) - r * 9.0)
        arm = arm ** 2.5
        foam = cl((fbm(r * 6 + fi * 0.3, (a + rot) * 2.0, 23) - 0.35) * 2.2)
        body = arm * (1 - r) ** 0.6 * (0.55 + 0.45 * foam) * min(1.0, r / 0.1)
        core = math.exp(-r * r * 40) * 0.6
        return body + core
    return gray(n, n, fn)


# ③⑧⑫ splash 6×(96×160): 竖直水花柱 —— 底宽顶窄的水舌往上冲、顶端碎成水珠, 6 格从冲起到散落
def splash_frame(fi):
    w, h = 96, 160
    k = fi / 5.0
    rise = 0.25 + 0.75 * min(1.0, k * 1.8)         # 水舌高度(占画面)
    fall = max(0.0, (k - 0.55) / 0.45)             # 后半段散落

    def fn(x, y):
        u = (x + 0.5) / w * 2 - 1
        v = 1 - (y + 0.5) / h                       # 0 底 1 顶
        out = 0.0
        # 三条水舌
        for j, (ox, wd, hh) in enumerate([(0.0, 0.32, 1.0), (-0.38, 0.2, 0.7), (0.4, 0.2, 0.75)]):
            top = rise * hh * (1 - 0.35 * fall)
            if v > top:
                continue
            c = ox * (0.6 + 0.4 * v / max(0.01, top))
            half = wd * (1 - (v / max(0.01, top)) ** 1.5) + 0.02
            d = abs(u - c) / half
            if d < 1:
                n = fbm(u * 5 + j, v * 6 - k * 3, 31 + j)
                out = max(out, (1 - d ** 2) * (0.55 + 0.45 * n) * (1 - 0.6 * fall))
        # 顶上碎水珠
        for i in range(14):
            bx = (hsh(i, 1, 41) - 0.5) * 1.4
            by = rise * (0.75 + 0.3 * hsh(i, 2, 41)) + 0.35 * fall * (hsh(i, 3, 41) - 0.8)
            rr = 0.035 + 0.03 * hsh(i, 4, 41)
            dd = math.hypot((u - bx) * 1.0, (v - by) * (h / w))
            if dd < rr * 2.2:
                out = max(out, (1 - dd / (rr * 2.2)) * (1 - 0.5 * fall))
        # 底部白沫圈
        base = math.exp(-(v / 0.06) ** 2) * cl(1 - abs(u) / 0.95) * (1 - 0.7 * fall)
        return cl(out + base * 0.8)
    return gray(w, h, fn)


# ⑨ stain 256: 放射状湿痕裂纹(中心深, 10 道湿裂往外, 边缘碎)
SC = [(i / 10 * math.tau + (hsh(i, 1, 51) - 0.5) * 0.4, 0.55 + hsh(i, 2, 51) * 0.4) for i in range(10)]


def stain(x, y, n=256):
    r, a = polar(x, y, n)
    if r > 1.0:
        return 0.0
    pool = cl(1 - r / (0.32 + 0.06 * fbm(math.cos(a) * 3 + 2, math.sin(a) * 3 + 2, 53))) ** 0.8 * 0.7
    best = 0.0
    for a0, ln in SC:
        if r > ln:
            continue
        wob = (vnoise(r * 8, a0 * 3, 57) - 0.5) * 0.3 * r
        da = abs((a - a0 - wob + math.pi) % math.tau - math.pi) * r
        wdt = 0.03 * (1 - r / ln) + 0.006
        best = max(best, max(0.0, 1 - da / wdt) * (1 - (r / ln) ** 3))
    return cl(pool + best * 0.85)


# ⑩⑪ drop 32: 水滴(圆头 + 一点高光留白)
def drop(x, y, n=32):
    r, _ = polar(x, y, n)
    if r > 0.9:
        return 0.0
    return cl((1 - (r / 0.9) ** 2) * 1.1)


save(gray(256, 256, stain), 'stain.png')
save(gray(32, 32, drop), 'drop.png')
print('ok', OUT)
