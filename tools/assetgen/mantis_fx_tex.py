"""062 螳螂虾钳分层特效的底层灰度贴图(白色 + alpha, 代码里调色)。确定性: 重跑逐字节相同。
分段表: docs/studies/20261128-螳螂虾钳特效-分段表.md
用法: python tools/assetgen/mantis_fx_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'mantis')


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


# glow: 柔和径向光(中心 1, 边缘 0, 高斯)
def glow(x, y, n=64):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.sqrt(dx * dx + dy * dy)
    return math.exp(-r * r * 4.0) * (1 - min(1.0, r) ** 6)


# soft-ring: 柔边圆环带(半径 0.82, 宽 0.10), 内侧带一点余辉
def ring(x, y, n=128):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.sqrt(dx * dx + dy * dy)
    band = math.exp(-((r - 0.82) / 0.07) ** 2)
    inner = 0.18 * max(0.0, 1 - abs(r - 0.6) / 0.25)
    return band + inner * (r < 0.82)


# ground-sigil: 贴地纹样 = 外细环 + 内细环 + 12 条短辐(螳螂虾复眼的分节感) + 6 个小圆点
def sigil(x, y, n=128):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.sqrt(dx * dx + dy * dy)
    th = math.atan2(dy, dx)
    a = math.exp(-((r - 0.90) / 0.025) ** 2) * 0.9
    a += math.exp(-((r - 0.70) / 0.018) ** 2) * 0.7
    seg = abs(((th / (2 * math.pi) * 12) % 1.0) - 0.5)
    if 0.72 < r < 0.88 and seg < 0.06:
        a += 0.8
    for k in range(6):
        ang = k * math.pi / 3 + math.pi / 6
        cx, cy = math.cos(ang) * 0.80, math.sin(ang) * 0.80
        d = math.sqrt((dx - cx) ** 2 + (dy - cy) ** 2)
        a += math.exp(-(d / 0.035) ** 2)
    a += 0.10 * max(0.0, 1 - r / 0.7)
    return a * (r < 1.0)


# streak: 拖尾(左淡右亮, 上下柔边) 64×16
def streak(x, y, w=64, h=16):
    u = (x + 0.5) / w
    v = abs((y + 0.5) / h * 2 - 1)
    return (u ** 1.6) * math.exp(-(v / 0.45) ** 2)


# drop: 水滴 16×16(下圆上尖)
def drop(x, y, n=16):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    w = 0.55 * (1 - max(0.0, -dy))
    if dy > 0:
        return 1.0 if dx * dx + (dy - 0.25) ** 2 < 0.5 ** 2 else 0.0
    return 1.0 if abs(dx) < w * 0.9 and dy > -0.95 else 0.0


# arc-spark: 4 帧 32×32 锯齿电弧(每帧不同的确定性折线), 粗 2 像素 + 1 像素余辉
def arc_frames():
    W, H, N = 32, 32, 4
    im = Image.new('RGBA', (W * N, H), (255, 255, 255, 0))
    px = im.load()
    jit = [[3, -4, 5, -2, 4, -5, 2], [-3, 5, -4, 3, -5, 2, -3], [4, -2, -5, 5, -3, 4, -4], [-5, 3, 4, -4, 2, -3, 5]]
    for f in range(N):
        pts = [(2 + i * 4.5, 16 + jit[f][i]) for i in range(7)] + [(30, 16)]
        for i in range(len(pts) - 1):
            (x0, y0), (x1, y1) = pts[i], pts[i + 1]
            n = 24
            for s in range(n + 1):
                t = s / n
                x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
                for oy in (-1, 0, 1):
                    for ox in (-1, 0, 1):
                        xx, yy = int(round(x)) + ox, int(round(y)) + oy
                        if 0 <= xx < W and 0 <= yy < H:
                            a = 255 if (ox == 0 and oy == 0) else (150 if abs(ox) + abs(oy) == 1 else 60)
                            cur = px[f * W + xx, yy][3]
                            if a > cur:
                                px[f * W + xx, yy] = (255, 255, 255, a)
    return im


save(gray(64, 64, glow), 'glow.png')
save(gray(128, 128, ring), 'soft-ring.png')
save(gray(128, 128, sigil), 'ground-sigil.png')
save(gray(64, 16, streak), 'streak.png')
save(gray(16, 16, drop), 'drop.png')
save(arc_frames(), 'arc-spark.png')
print('ok', OUT)
