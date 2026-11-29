"""123 骷髅祭司【亡灵浪潮】特效的底层灰度贴图(白色 + alpha, 颜色在材质 / 着色器里调)。确定性: 重跑逐字节相同。
分层设计: docs/studies/20261129-亡灵浪潮-分层设计表.md
参考研究: docs/studies/20261129-赫卡里姆暗影冲锋-参考研究.md(只学分层; 贴图全部在这里自己算)
招牌部分(骷髅鬼影)不在这里: 那是 Aseprite 逐像素画的 tools/assetgen/ase/undead_skull.lua
用法: python tools/assetgen/undead_wave_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'uwave')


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


def vnoise(x, y, s=0, px=0, py=0):
    xi, yi = math.floor(x), math.floor(y)
    xf, yf = x - xi, y - yi
    u, v = xf * xf * (3 - 2 * xf), yf * yf * (3 - 2 * yf)

    def g(a, b):
        if px:
            a %= px
        if py:
            b %= py
        return hsh(a, b, s)
    return (g(xi, yi) * (1 - u) + g(xi + 1, yi) * u) * (1 - v) + (g(xi, yi + 1) * (1 - u) + g(xi + 1, yi + 1) * u) * v


def fbm(x, y, s, px, py, oct=4):
    t, amp, tot = 0.0, 1.0, 0.0
    for o in range(oct):
        f = 2 ** o
        t += vnoise(x * f, y * f, s + o, px * f, py * f) * amp
        tot += amp
        amp *= 0.5
    return t / tot


# noise 128×128 可平铺: 浪墙鬼火往上卷 / 侵蚀阈值 / 前缘火舌
def noise(x, y, n=128):
    return fbm(x / n * 6, y / n * 6, 7, 6, 6)


# ring 128: 起手法阵(一道细环 + 内圈 12 个短刻度 + 一圈很淡的底光)
def ring(x, y, n=128):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    a = math.atan2(dy, dx)
    band = math.exp(-((r - 0.86) / 0.035) ** 2)
    tick = 0.0
    if 0.62 < r < 0.74:
        k = (a / math.tau * 12) % 1.0
        tick = max(0.0, 1 - abs(k - 0.5) / 0.12) * (1 - abs(r - 0.68) / 0.06)
    inner = math.exp(-((r - 0.55) / 0.02) ** 2) * 0.6
    glow = max(0.0, 1 - r) * 0.18
    return min(1.0, band + tick + inner + glow)


# mist 64: 贴地鬼雾团(不规则软团)
def mist(x, y, n=64):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy * 1.15)
    edge = 0.75 + 0.25 * vnoise(math.atan2(dy, dx) * 2.2 + 3, 0.5, 19)
    body = max(0.0, 1 - r / edge) ** 1.6
    grain = 0.7 + 0.3 * fbm(x / n * 4, y / n * 4, 23, 4, 4, 3)
    return body * grain


# star 64: 命中 X 形星芒 + 亮核
def star(x, y, n=64):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    core = math.exp(-r * r * 22)
    d1 = math.exp(-abs(dx - dy) * 26) * max(0.0, 1 - r * 1.05) ** 1.3
    d2 = math.exp(-abs(dx + dy) * 26) * max(0.0, 1 - r * 1.05) ** 1.3
    ring_ = math.exp(-((r - 0.42) / 0.05) ** 2) * 0.35
    return min(1.0, core + d1 + d2 + ring_)


save(gray(128, 128, noise), 'noise.png')
save(gray(128, 128, ring), 'ring.png')
save(gray(64, 64, mist), 'mist.png')
save(gray(64, 64, star), 'star.png')
print('ok', OUT)
