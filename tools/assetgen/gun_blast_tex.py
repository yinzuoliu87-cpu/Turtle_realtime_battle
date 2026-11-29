"""053 喇叭枪特效的底层灰度贴图(白色 + alpha, 颜色在材质里调)。确定性: 重跑逐字节相同。
分层设计: docs/studies/20261128-喇叭枪-分层设计表.md
参考研究: docs/studies/20261128-格雷福斯霰弹普攻-参考研究.md(只学分层; 贴图全部在这里自己算)
用法: python tools/assetgen/gun_blast_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'gunfx')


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
    def g(a, b):
        return hsh(a, b, s)
    return (g(xi, yi) * (1 - u) + g(xi + 1, yi) * u) * (1 - v) + (g(xi, yi + 1) * (1 - u) + g(xi + 1, yi + 1) * u) * v


# star 64: 枪口 / 重击星芒(四芒, 横长) + 核心
def star(x, y, n=64):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    core = math.exp(-(dx * dx + dy * dy) * 14)
    h = math.exp(-abs(dy) * 34) * max(0.0, 1 - abs(dx)) ** 1.4
    v = math.exp(-abs(dx) * 34) * max(0.0, 1 - abs(dy) * 1.4) ** 1.4
    d1 = math.exp(-abs(dx - dy) * 40) * max(0.0, 1 - math.hypot(dx, dy) * 1.6)
    d2 = math.exp(-abs(dx + dy) * 40) * max(0.0, 1 - math.hypot(dx, dy) * 1.6)
    return core + 0.9 * h + 0.6 * v + 0.35 * (d1 + d2)


# cone 2 格 × 64×64: V 字枪口焰(朝 +x 张开), 两格边缘碎形不同
def cone_frames():
    W, N = 64, 2
    im = Image.new('RGBA', (W * N, W), (255, 255, 255, 0))
    px = im.load()
    for f in range(N):
        for y in range(W):
            for x in range(W):
                u = (x + 0.5) / W              # 0 枪口 → 1 远端
                v = (y + 0.5) / W * 2 - 1      # 横向
                spread = 0.12 + 0.75 * u ** 0.8
                rag = 0.18 * (vnoise(u * 7, v * 3, 3 + f) - 0.5)
                edge = abs(v) / max(0.01, spread + rag)
                body = max(0.0, 1 - edge ** 2.2) * (1 - u) ** 0.9
                hot = math.exp(-(u / 0.18) ** 2) * math.exp(-(v / 0.25) ** 2)
                tongue = math.exp(-(v / (0.06 + 0.05 * u)) ** 2) * (1 - u) ** 0.6 * (0.6 + 0.4 * vnoise(u * 9, f * 3, 9))
                a = max(0.0, min(1.0, body * 0.85 + hot + tongue * 0.7))
                px[f * W + x, y] = (255, 255, 255, int(round(a * 255)))
    return im


# tracer 64×8: 弹道线 = 右端亮头 + 往左渐隐的尾
def tracer(x, y, w=64, h=8):
    u = (x + 0.5) / w
    v = abs((y + 0.5) / h * 2 - 1)
    tail = u ** 2.2 * math.exp(-(v / 0.38) ** 2)
    head = math.exp(-((u - 0.94) / 0.05) ** 2) * math.exp(-(v / 0.55) ** 2)
    return tail * 0.85 + head


# smoke-trail 64×16: 烟迹(横向柔边, 沿线带一点起伏)
def smoke_trail(x, y, w=64, h=16):
    u = (x + 0.5) / w
    vv = (y + 0.5) / h * 2 - 1 + 0.25 * (vnoise(u * 6, 0, 4) - 0.5)
    return math.exp(-(vv / 0.45) ** 2) * (0.55 + 0.45 * vnoise(u * 10, (y + 0.5) / h * 3, 6))


# spark 32×8: 拉长火花条(两头尖)
def spark(x, y, w=32, h=8):
    u = (x + 0.5) / w * 2 - 1
    v = abs((y + 0.5) / h * 2 - 1)
    return max(0.0, 1 - abs(u) ** 1.5) * math.exp(-(v / (0.45 * (1 - abs(u) * 0.7))) ** 2)


# puff 64: 硝烟团(颗粒感)
def puff(x, y, n=64):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    g = 0.5 * vnoise(x / 6, y / 6, 2) + 0.3 * vnoise(x / 3, y / 3, 5) + 0.2
    return max(0.0, 1 - (r / (0.75 + 0.2 * vnoise(math.atan2(dy, dx) * 2, 0, 8))) ** 2) * g


# ring 128: 贴地冲击环
def ring(x, y, n=128):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    return math.exp(-((r - 0.8) / 0.06) ** 2) + 0.25 * max(0.0, 1 - abs(r - 0.6) / 0.25) * (r < 0.8)


# glow 32: 柔光
def glow(x, y, n=32):
    dx, dy = (x + 0.5) / n * 2 - 1, (y + 0.5) / n * 2 - 1
    r = math.hypot(dx, dy)
    return math.exp(-r * r * 4.0) * (1 - min(1.0, r) ** 6)


save(gray(64, 64, star), 'star.png')
save(cone_frames(), 'cone.png')
save(gray(64, 8, tracer), 'tracer.png')
save(gray(64, 16, smoke_trail), 'smoke-trail.png')
save(gray(32, 8, spark), 'spark.png')
save(gray(64, 64, puff), 'puff.png')
save(gray(128, 128, ring), 'ring.png')
save(gray(32, 32, glow), 'glow.png')
print('ok', OUT)
