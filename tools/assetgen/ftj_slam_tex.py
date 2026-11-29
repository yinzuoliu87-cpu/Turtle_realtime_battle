"""143 方天画戟 跃起砸地特效的底层灰度贴图(白色 + alpha, 颜色在材质里调)。确定性: 重跑逐字节相同。
分层设计: docs/studies/20261129-方天画戟跃起砸地-分层设计表.md
参考研究: docs/studies/20261129-亚恒大赦-参考研究.md(只学分层; 贴图全部在这里自己算)
用法: python tools/assetgen/ftj_slam_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'ftjfx')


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


def vnoise(x, y, s=0):
    xi, yi = math.floor(x), math.floor(y)
    xf, yf = x - xi, y - yi
    u, v = xf * xf * (3 - 2 * xf), yf * yf * (3 - 2 * yf)
    return (hsh(xi, yi, s) * (1 - u) + hsh(xi + 1, yi, s) * u) * (1 - v) + (hsh(xi, yi + 1, s) * (1 - u) + hsh(xi + 1, yi + 1, s) * u) * v


def polar(x, y, n):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    return math.hypot(dx, dy), math.atan2(dy, dx)


# ring 256: 范围圈(一道细亮环 + 内侧淡底 + 外侧软光)
def ring(x, y, n=256):
    r, a = polar(x, y, n)
    band = math.exp(-((r - 0.93) / 0.018) ** 2)
    halo = math.exp(-((r - 0.93) / 0.06) ** 2) * 0.35
    fill = 0.12 * max(0.0, min(1.0, (0.93 - r) / 0.5)) if r < 0.93 else 0.0
    tick = 0.0
    k = (a / math.tau * 24) % 1.0
    if 0.82 < r < 0.89:
        tick = max(0.0, 1 - abs(k - 0.5) / 0.08) * 0.6
    return band + halo + fill + tick


# swirl 128: 蓄力气旋(4 条旋臂, 外细内粗)
def swirl(x, y, n=128):
    r, a = polar(x, y, n)
    if r > 1.0:
        return 0.0
    arm = 0.5 + 0.5 * math.cos(4 * a + r * 7.5)
    arm = arm ** 5
    body = arm * (1 - r) ** 0.6 * min(1.0, r / 0.15)
    core = math.exp(-r * r * 30) * 0.5
    return body + core


# glow 64: 柔光
def glow(x, y, n=64):
    r, _ = polar(x, y, n)
    return math.exp(-r * r * 4.0) * (1 - min(1.0, r))


# flash 128: 爆光(白核 + 软盘)
def flash(x, y, n=128):
    r, _ = polar(x, y, n)
    return min(1.0, math.exp(-r * r * 26) + 0.7 * max(0.0, 1 - r) ** 1.8)


# star 64: 四芒星闪
def star(x, y, n=64):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    core = math.exp(-r * r * 20)
    h = math.exp(-abs(dy) * 30) * max(0.0, 1 - abs(dx)) ** 1.5
    v = math.exp(-abs(dx) * 30) * max(0.0, 1 - abs(dy)) ** 1.5
    return min(1.0, core + h + v)


# lens 128×32: 顶点横闪(两头尖的横亮条)
def lens(x, y, w=128, h=32):
    u, v = (x + 0.5) / w * 2 - 1, (y + 0.5) / h * 2 - 1
    half = (1 - u * u) ** 1.4
    return max(0.0, 1 - abs(v) / max(half, 1e-3)) ** 1.6 * half


# beam 32×256: 竖光柱(底端最亮, 往上渐隐, 两边软)
def beam(x, y, w=32, h=256):
    u, v = (x + 0.5) / w * 2 - 1, (y + 0.5) / h
    edge = max(0.0, 1 - abs(u)) ** 1.6
    core = math.exp(-u * u * 40) * 0.8
    along = v ** 1.3
    return (edge * 0.7 + core) * along


# cracks 256: 放射裂纹(12 道锯齿, 主干 + 分叉)
CR = []
for i in range(12):
    a0 = i / 12 * math.tau + (hsh(i, 1, 3) - 0.5) * 0.35
    CR.append((a0, 0.6 + hsh(i, 2, 3) * 0.38, hsh(i, 5, 3)))


def cracks(x, y, n=256):
    r, a = polar(x, y, n)
    if r > 1.0:
        return 0.0
    if r < 0.04:
        return 0.8
    best = 0.0
    for a0, ln, s in CR:
        if r > ln:
            continue
        wob = (vnoise(r * 9, s * 10, 11) - 0.5) * 0.22 * r
        da = abs((a - a0 - wob + math.pi) % math.tau - math.pi) * r
        wdt = 0.012 * (1 - r / ln) + 0.003
        line = max(0.0, 1 - da / wdt)
        # 分叉: 每道在 55% 处叉出一支
        if r > ln * 0.55:
            ab = a0 + (0.22 if s > 0.5 else -0.22)
            db = abs((a - ab - wob + math.pi) % math.tau - math.pi) * r
            line = max(line, max(0.0, 1 - db / (wdt * 0.8)) * (1 - (r - ln * 0.55) / (ln * 0.45)))
        best = max(best, line * (1 - (r / ln) ** 3))
    center = max(0.0, 1 - r / 0.12) * 0.8
    return min(1.0, best + center)


# puff 64: 烟团
def puff(x, y, n=64):
    r, a = polar(x, y, n)
    edge = 0.72 + 0.28 * vnoise(a * 2.5 + 4, 0.5, 7)
    return max(0.0, 1 - r / edge) ** 1.3 * (0.75 + 0.25 * vnoise(x / 9, y / 9, 13))


# ember 16: 火星
def ember(x, y, n=16):
    r, _ = polar(x, y, n)
    return math.exp(-r * r * 5)


save(gray(256, 256, ring), 'ring.png')
save(gray(128, 128, swirl), 'swirl.png')
save(gray(64, 64, glow), 'glow.png')
save(gray(128, 128, flash), 'flash.png')
save(gray(64, 64, star), 'star.png')
save(gray(128, 32, lens), 'lens.png')
save(gray(32, 256, beam), 'beam.png')
save(gray(256, 256, cracks), 'cracks.png')
save(gray(64, 64, puff), 'puff.png')
save(gray(16, 16, ember), 'ember.png')
print('ok', OUT)
