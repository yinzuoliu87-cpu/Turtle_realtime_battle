"""029 寒冰法杖冰道(第三版分层)的底层灰度贴图(白色 + alpha, 颜色在着色器 / 材质里调)。确定性: 重跑逐字节相同。
分层设计: docs/studies/20261128-寒冰法杖冰道-分段表.md
参考研究: docs/studies/20261128-布隆大招冰川裂隙-参考研究.md(只学分层; 贴图全部是这里自己算出来的)
用法: python tools/assetgen/frost_fissure_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'frost')


def save(im, name):
    os.makedirs(OUT, exist_ok=True)
    im.save(os.path.join(OUT, name), optimize=False)


def gray(w, h, fn):
    im = Image.new('RGBA', (w, h), (255, 255, 255, 0))
    px = im.load()
    for y in range(h):
        for x in range(w):
            a = max(0.0, min(1.0, fn(x, y)))
            px[x, y] = (255, 255, 255, int(round(a * 255)))
    return im


def hsh(x, y, s=0):
    v = math.sin(x * 12.9898 + y * 78.233 + s * 37.719) * 43758.5453
    return v - math.floor(v)


def vnoise(x, y, period, s=0):
    """可平铺的值噪声(period 个格子一圈)"""
    xi, yi = math.floor(x), math.floor(y)
    xf, yf = x - xi, y - yi
    def g(a, b):
        return hsh(a % period, b % period, s)
    u, v = xf * xf * (3 - 2 * xf), yf * yf * (3 - 2 * yf)
    return (g(xi, yi) * (1 - u) + g(xi + 1, yi) * u) * (1 - v) + (g(xi, yi + 1) * (1 - u) + g(xi + 1, yi + 1) * u) * v


def fbm(x, y, period, s=0):
    a, f, t, n = 0.5, 1.0, 0.0, 0.0
    for o in range(4):
        t += a * vnoise(x * f, y * f, period * int(f), s + o)
        n += a
        a *= 0.5
        f *= 2.0
    return t / n


# noise 64: 可平铺 fbm(侵蚀 / 冰面明暗)
def noise(x, y, n=64):
    return fbm(x / n * 8, y / n * 8, 8)


# ice-crack 128: 可平铺的龟裂冰纹(Voronoi 边), alpha = 裂纹亮线
SEEDS = []
for _i in range(60):   # 取 18 个彼此相隔 ≥ 18 像素的种子(太近的两颗会把一格画成一大片亮面)
    _p = (hsh(_i, 1) * 128, hsh(_i, 2) * 128)
    if all(min(abs(_p[0] - q[0]), 128 - abs(_p[0] - q[0])) ** 2 + min(abs(_p[1] - q[1]), 128 - abs(_p[1] - q[1])) ** 2 >= 18 ** 2 for q in SEEDS):
        SEEDS.append(_p)
    if len(SEEDS) >= 18:
        break


def ice_crack(x, y, n=128):
    d1 = d2 = 1e9
    for sx, sy in SEEDS:
        for ox in (-n, 0, n):
            for oy in (-n, 0, n):
                d = math.hypot(x + 0.5 - sx - ox, y + 0.5 - sy - oy)
                if d < d1:
                    d1, d2 = d, d1
                elif d < d2:
                    d2 = d
    e = d2 - d1
    line = math.exp(-(e / 1.3) ** 2)
    fine = 0.35 * math.exp(-((fbm(x / n * 16, y / n * 16, 16, 5) - 0.5) / 0.03) ** 2)
    return line + fine


# scorch 64: 落点压暗(中心深, 边缘不规则)
def scorch(x, y, n=64):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    th = math.atan2(dy, dx)
    rim = 0.8 + 0.07 * math.sin(th * 7 + 1.3) + 0.05 * math.sin(th * 13)
    return max(0.0, 1 - (r / rim) ** 2) * (0.75 + 0.25 * noise(x, y))


# nova 128: 贴地放射冰芒环(中心空, 20 道长短不一的芒)
def nova(x, y, n=128):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    th = math.atan2(dy, dx)
    k = (th / (2 * math.pi) * 20) % 1.0
    idx = int((th / (2 * math.pi) * 20) % 20)
    ln = 0.55 + 0.4 * hsh(idx, 7)
    spike = max(0.0, 1 - abs(k - 0.5) / (0.5 * (1.15 - r))) if r < ln else 0.0
    ring = math.exp(-((r - 0.5) / 0.07) ** 2) * 0.6
    inner = smooth(0.25, 0.45, r)
    return (spike * smooth(ln, ln - 0.25, r) + ring) * inner


def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


# flare 128: 菱形十字星闪(横长竖短) + 中心光
def flare(x, y, n=128):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    core = math.exp(-(dx * dx + dy * dy) * 18)
    h = math.exp(-abs(dy) * 60) * max(0.0, 1 - abs(dx)) ** 1.5
    v = math.exp(-abs(dx) * 60) * max(0.0, 1 - abs(dy) * 1.6) ** 1.5
    diamond = max(0.0, 1 - (abs(dx) / 0.55 + abs(dy) / 0.3)) ** 2
    return core + 0.9 * h + 0.6 * v + 0.45 * diamond


# smoke 64: 一团柔雾(带一点噪声边)
def smoke(x, y, n=64):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    return max(0.0, 1 - r * r) ** 1.6 * (0.55 + 0.45 * noise(x * 2, y * 2))


# glow 64: 柔和径向光
def glow(x, y, n=64):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    return math.exp(-r * r * 4.0) * (1 - min(1.0, r) ** 6)


save(gray(64, 64, noise), 'noise.png')
save(gray(128, 128, ice_crack), 'ice-crack.png')
save(gray(64, 64, scorch), 'scorch.png')
save(gray(128, 128, nova), 'nova.png')
save(gray(128, 128, flare), 'flare.png')
save(gray(64, 64, smoke), 'smoke.png')
save(gray(64, 64, glow), 'glow.png')
for old in ['band-fill.png', 'band-edge.png', 'crack.png']:
    for ext in ('', '.import'):
        p = os.path.join(OUT, old + ext)
        if os.path.exists(p):
            os.remove(p)
print('ok', OUT)
