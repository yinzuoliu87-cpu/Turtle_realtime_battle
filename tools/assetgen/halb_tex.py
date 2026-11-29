"""141 长戟横扫特效的底层灰度贴图(白色 + alpha, 颜色在材质 / 着色器里调)。确定性: 重跑逐字节相同。
分层设计: docs/studies/20261129-长戟-分层设计表.md
参考研究: docs/studies/20261129-赵信横扫-参考研究.md(只学分层; 贴图全部在这里自己算)
用法: python tools/assetgen/halb_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'halbfx')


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
    """值噪声; px / py > 0 时按该周期循环(贴图可平铺)"""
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


def fbm(x, y, s, px, py):
    t, amp, tot = 0.0, 1.0, 0.0
    for o in range(4):
        f = 2 ** o
        t += vnoise(x * f, y * f, s + o, px * f, py * f) * amp
        tot += amp
        amp *= 0.5
    return t / tot


# ── ribbon 256×64: 横扫主体「撕裂带」。x = 沿弧(0 起手侧 → 1 收招侧), y = 0 外缘(枪刃, 干净) → 63 内缘(撕成往里挂的尖)
TEETH = []
for i in range(8):
    c = (i + 0.4) / 8 + (hsh(i, 3, 5) - 0.5) * 0.08
    TEETH.append((c, 0.025 + hsh(i, 7, 5) * 0.06, 0.15 + hsh(i, 11, 5) ** 0.7 * 0.6))
SLANT = 0.32   # 撕出来的尖往起手侧斜(横扫往 +x 走, 被带开的气流拖在后面)


def ribbon(x, y, w=256, h=64):
    u, v = (x + 0.5) / w, (y + 0.5) / h
    reach = 0.20 + 0.07 * vnoise(u * 22, 0.5, 21)          # 实心部分到哪(外缘往里)
    for c, tw, tl in TEETH:
        cc = c - SLANT * max(0.0, v - 0.2)                   # 越往里越往后斜
        d = (u - cc) / tw
        d = d * 2.2 if d > 0 else -d                         # 前侧陡、后侧缓
        if d < 1:
            reach = max(reach, 0.2 + tl * (1 - d) ** 1.4)
    edge = 1 - min(1.0, max(0.0, (v - reach) / 0.04))       # 撕裂边(软 1~2 像素)
    body = 1.0 - 0.6 * v                                    # 外实内虚
    streak = 0.68 + 0.32 * vnoise(u * 3, v * 22, 33)        # 沿弧方向的气流纹
    return edge * body * streak


# ── noise 128×128 可平铺: 溶解阈值 / 气流纹
def noise(x, y, n=128):
    return fbm(x / n * 8, y / n * 8, 41, 8, 8)


# ── shard 128: 命中星形碎片闪(不规则 7 尖, 各尖长短不一 + 亮核)
SPK = []
for i in range(7):
    SPK.append((i / 7 * math.tau + (hsh(i, 1, 9) - 0.5) * 0.6, 0.45 + hsh(i, 2, 9) * 0.5, 0.10 + hsh(i, 4, 9) * 0.08))


def shard(x, y, n=128):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    a = math.atan2(dy, dx)
    lim = 0.15 + 0.05 * vnoise(a * 3, 0.5, 13)
    for ang, ln, wd in SPK:
        da = abs((a - ang + math.pi) % math.tau - math.pi)
        prof = max(0.0, 1 - da / wd)
        lim = max(lim, 0.15 + ln * prof ** 1.3)
    solid = 1 - min(1.0, max(0.0, (r - lim) / 0.03))
    core = math.exp(-r * r * 30)
    return min(1.0, solid * 0.85 + core * 0.4)


# ── streak 64×12: 放射短线 / 飞散光点拉长形(透镜形, 两头尖)
def streak(x, y, w=64, h=12):
    u, v = (x + 0.5) / w * 2 - 1, (y + 0.5) / h * 2 - 1
    half = (1 - u * u) ** 1.2
    if half <= 0:
        return 0.0
    return max(0.0, 1 - abs(v) / max(half, 1e-3)) ** 1.5 * half


# ── scuff 256×32: 地面扫痕(沿弧的几道擦痕, 断断续续, 两头收)
SC = [(0.18, 0.05, 0.6), (0.34, 0.035, 0.9), (0.5, 0.06, 1.0), (0.63, 0.03, 0.7), (0.78, 0.05, 0.85), (0.9, 0.025, 0.5)]


def scuff(x, y, w=256, h=32):
    u, v = (x + 0.5) / w, (y + 0.5) / h
    a = 0.0
    for k, (c, wd, s) in enumerate(SC):
        a += s * math.exp(-((v - c) / wd) ** 2) * (0.35 + 0.65 * vnoise(u * 14, k * 3.0, 61))
    ends = min(1.0, u / 0.12) * min(1.0, (1 - u) / 0.25)
    return min(1.0, a) * ends


# ── mote 16: 小光点
def mote(x, y, n=16):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    return math.exp(-(dx * dx + dy * dy) * 4.5)


save(gray(256, 64, ribbon), 'ribbon.png')
save(gray(128, 128, noise), 'noise.png')
save(gray(128, 128, shard), 'shard.png')
save(gray(64, 12, streak), 'streak.png')
save(gray(256, 32, scuff), 'scuff.png')
save(gray(16, 16, mote), 'mote.png')
print('ok', OUT)
