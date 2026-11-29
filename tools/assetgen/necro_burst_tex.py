"""032 骨哨【尸爆】的专属贴图(带颜色 + alpha, 普通混合用; 亮核闪光用 ftjfx 的底层爆光 / 星芒)。确定性: 重跑逐字节相同。
分层设计: docs/studies/20261129-骨哨尸爆-分层设计表.md
参考研究: docs/studies/20261129-暗黑尸爆-参考研究.md(暗黑2重制版尸体爆炸的节拍 + 暗黑4枯萎尸爆的「范围边缘烟带」)
招牌层全部在这里用公式算(不是手画):
  burst.png  爆团 10 帧(亮核 → 鼓成一团绿色腐气 → 中心掏空成环 → 碎成烟丝)
  wave.png   地面尸气环(范围边上一圈翻滚的烟带, 外沿 = 判定半径)
  bones.png  骨片 4 种 × 4 个翻滚角度(股骨段 / 肋骨 / 颅骨片 / 椎骨)
  skull.png  魂骷髅 6 帧(一颗绿色烟骷髅张嘴往上飘、从下往上散掉)
  stain.png  地面残迹(墨绿尸液溅痕 + 骨渣)
用法: python tools/assetgen/necro_burst_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'necrofx')


def save(im, name):
    os.makedirs(OUT, exist_ok=True)
    im.save(os.path.join(OUT, name), optimize=False)


def hsh(x, y, s=0):
    v = math.sin(x * 12.9898 + y * 78.233 + s * 37.719) * 43758.5453
    return v - math.floor(v)


def vnoise(x, y, s=0):
    xi, yi = math.floor(x), math.floor(y)
    xf, yf = x - xi, y - yi
    u, v = xf * xf * (3 - 2 * xf), yf * yf * (3 - 2 * yf)
    return (hsh(xi, yi, s) * (1 - u) + hsh(xi + 1, yi, s) * u) * (1 - v) + (hsh(xi, yi + 1, s) * (1 - u) + hsh(xi + 1, yi + 1, s) * u) * v


def fbm(x, y, s=0, o=4):
    a, t, n = 0.5, 0.0, 0.0
    for i in range(o):
        t += a * vnoise(x, y, s + i * 17)
        n += a
        x, y, a = x * 2.03 + 1.7, y * 2.03 + 3.1, a * 0.5
    return t / n


def clamp(v, a=0.0, b=1.0):
    return a if v < a else (b if v > b else v)


def smooth(e0, e1, x):
    t = clamp((x - e0) / (e1 - e0))
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    return a + (b - a) * t


def ramp(stops, t):
    t = clamp(t)
    for i in range(len(stops) - 1):
        t0, c0 = stops[i]
        t1, c1 = stops[i + 1]
        if t <= t1:
            k = (t - t0) / max(1e-6, t1 - t0)
            return tuple(lerp(c0[j], c1[j], k) for j in range(3))
    return stops[-1][1]


## 尸气色带(0 = 最亮 淡绿白, 1 = 最暗 墨绿)。主色是中绿(亮度 ~140), 不用荧光白绿 —— 明亮地图上会被洗白
NECRO = [
    (0.00, (236, 255, 214)),
    (0.18, (166, 255, 128)),
    (0.42, (84, 200, 92)),
    (0.70, (38, 112, 56)),
    (1.00, (16, 44, 26)),
]


def sheet(w, h, nx, ny, fn):
    im = Image.new('RGBA', (w * nx, h * ny), (0, 0, 0, 0))
    px = im.load()
    for j in range(ny):
        for i in range(nx):
            for y in range(h):
                for x in range(w):
                    r = fn(x, y, i, j)
                    if r is None:
                        continue
                    (cr, cg, cb), a = r
                    a = clamp(a)
                    if a < 0.004:
                        continue
                    px[i * w + x, j * h + y] = (int(round(cr)), int(round(cg)), int(round(cb)), int(round(a * 255)))
    return im


# ── 爆团 burst.png: 10 帧, 每格 128×128 ─────────────────────────────
BN, BS = 10, 128


def burst_px(x, y, f, _j):
    p = f / (BN - 1)
    dx, dy = (x + 0.5) / BS * 2 - 1, (y + 0.5) / BS * 2 - 1
    r = math.hypot(dx, dy)
    ang = math.atan2(dy, dx)
    R = lerp(0.3, 0.95, 1 - (1 - clamp(p / 0.6)) ** 3)       # 前 3 帧就鼓到七成(爆炸是猛地撑开, 不是慢慢长)
    # 外沿是一团团鼓包(腐气翻滚), 不是正圆
    lump = fbm(math.cos(ang) * 2.2 + p * 0.8, math.sin(ang) * 2.2 + 7, 3)
    Re = R * (0.78 + 0.34 * lump)
    if r > Re * 1.05:
        return None
    rn = r / max(1e-3, Re)
    bill = fbm(dx * 3.2 + 11, dy * 3.2 - p * 1.5, 7)
    dens = clamp((1 - rn) * 2.2 + (bill - 0.5) * 1.1)
    # 中心掏空: 第 3 帧起亮核烧完, 中间变成空洞 ⇒ 读成「往外炸开」
    hole = smooth(0.25, 0.85, p) * 0.9
    dens *= clamp(smooth(hole * 0.55, hole * 0.55 + 0.35, rn) + (1 - smooth(0.2, 0.4, p)))
    # 后几帧侵蚀成烟丝
    ero = fbm(dx * 5.5 - 3, dy * 5.5 + p * 2.0, 13)
    dens -= smooth(0.45, 1.0, p) * (0.9 - ero * 0.6)
    if dens <= 0.0:
        return None
    a = smooth(0.0, 0.35, dens) * lerp(0.95, 0.55, smooth(0.5, 1.0, p))
    heat = clamp(rn * 0.55 + p * 0.75 + (0.5 - bill) * 0.3 - 0.05)
    col = ramp(NECRO, heat)
    return col, a


# ── 地面尸气环 wave.png: 256×256 俯视单张(运行时缩放 / 转 / 变淡) ────────
WS_ = 256


def wave_px(x, y, _i, _j):
    dx, dy = (x + 0.5) / WS_ * 2 - 1, (y + 0.5) / WS_ * 2 - 1
    r = math.hypot(dx, dy)
    if r > 1.0:
        return None
    ang = math.atan2(dy, dx)
    # 烟带: 外沿 0.96 比较齐(读得出半径), 往里 0.62~0.96 翻滚、内侧碎
    n1 = fbm(math.cos(ang) * 4 + r * 3, math.sin(ang) * 4 + r * 3, 23)
    n2 = fbm(dx * 7 + 2, dy * 7 - 4, 29)
    outer = 1 - smooth(0.93, 0.985, r + (n2 - 0.5) * 0.025)
    inner = smooth(0.5 + n1 * 0.25, 0.9, r)
    band = outer * inner
    # 烟团: 高频噪声取门限 ⇒ 一坨坨翻滚的烟, 不是一圈均匀的雾(暗黑4枯萎那圈烟带就是这样)
    n3 = fbm(math.cos(ang) * 9 + r * 6, math.sin(ang) * 9 + r * 6, 31)
    lumps = smooth(0.35, 0.7, n3 * 0.7 + n2 * 0.5)
    dens = band * (0.25 + 0.85 * lumps) + 0.05 * (1 - smooth(0.0, 0.9, r)) * outer
    if dens <= 0.02:
        return None
    rim = math.exp(-((r - 0.95) / 0.025) ** 2) * (0.6 + 0.4 * n1)
    heat = clamp(0.75 - rim * 0.65 - (n2 - 0.5) * 0.4)
    col = ramp(NECRO, heat)
    return col, clamp(dens * 0.95 + rim * 0.5)


# ── 骨片 bones.png: 4 种(行) × 4 个翻滚角(列), 每格 24×24 ─────────────────
BW = 24


def seg_d(px, py, ax, ay, bx, by):
    vx, vy = bx - ax, by - ay
    t = clamp(((px - ax) * vx + (py - ay) * vy) / max(1e-6, vx * vx + vy * vy))
    return math.hypot(px - ax - vx * t, py - ay - vy * t)


def bone_sdf(kind, u, v):
    """u, v ∈ [-1, 1] 骨片自己的坐标; 返回 (距离, 是不是洞)"""
    if kind == 0:   # 股骨段: 一根杆两头各两个圆疙瘩
        d = seg_d(u, v, -0.55, 0, 0.55, 0) - 0.13
        for sx in (-0.62, 0.62):
            for sy in (-0.12, 0.12):
                d = min(d, math.hypot(u - sx, v - sy) - 0.16)
        return d, False
    if kind == 1:   # 肋骨: 一段弧
        r = math.hypot(u, v + 0.9)
        a = math.atan2(u, v + 0.9)
        d = abs(r - 1.25) - 0.1
        d = max(d, abs(a) - 0.62)
        return d, False
    if kind == 2:   # 颅骨片: 圆壳缺一块, 带一个眼窝
        d = math.hypot(u, v) - 0.62
        d = max(d, -(math.hypot(u - 0.55, v + 0.45) - 0.38))
        hole = math.hypot(u + 0.15, v - 0.1) < 0.2
        return d, hole
    # 椎骨: 中心块 + 上下左右四个刺
    d = math.hypot(u, v) - 0.3
    d = min(d, seg_d(u, v, 0, 0, 0, -0.7) - 0.08)
    d = min(d, seg_d(u, v, 0, 0, -0.62, 0.25) - 0.08)
    d = min(d, seg_d(u, v, 0, 0, 0.62, 0.25) - 0.08)
    hole = math.hypot(u, v) < 0.12
    return d, hole


BONE = (232, 226, 204)
BONE_S = (166, 156, 130)
BONE_L = (46, 40, 30)
BONE_G = (120, 190, 110)


def bones_px(x, y, i, j):
    ang = i * math.pi / 4      # 4 个翻滚角 0 / 45 / 90 / 135°
    u0, v0 = (x + 0.5) / BW * 2 - 1, (y + 0.5) / BW * 2 - 1
    c, s = math.cos(ang), math.sin(ang)
    u, v = (u0 * c + v0 * s) * 1.12, (-u0 * s + v0 * c) * 1.12
    d, hole = bone_sdf(j, u, v)
    px = 2.0 / BW * 1.12
    if d > px * 1.2:
        return None
    if d > 0 or hole:
        return BONE_L, 1.0          # 一圈深色描边(硬边)
    # 光从左上来: 法线近似 = 离边越近越暗, 再按左上 / 右下分亮暗
    shade = clamp(-d / 0.12)
    lit = clamp(0.5 - (u0 + v0) * 0.35)
    col = tuple(lerp(BONE_S[k], BONE[k], clamp(shade * 0.6 + lit * 0.6)) for k in range(3))
    if hsh(x, y, i + j * 4) > 0.86:   # 沾了几点尸液
        col = tuple(lerp(col[k], BONE_G[k], 0.6) for k in range(3))
    return col, 1.0


# ── 魂骷髅 skull.png: 6 帧, 每格 64×80 ─────────────────────────────
KN, KW, KH = 6, 64, 80


def skull_px(x, y, f, _j):
    p = f / (KN - 1)
    u = (x + 0.5) / KW * 2 - 1
    v = (y + 0.5) / KH * 2 - 1           # -1 顶, 1 底
    jaw_open = 0.12 + 0.18 * smooth(0.0, 0.5, p)
    # 颅顶
    d = math.hypot(u / 0.78, (v + 0.18) / 0.62) - 1.0
    # 颧骨 + 下颌(张嘴往下掉)
    d = min(d, max(abs(u) - 0.5, abs(v - 0.38) - 0.14))
    d = min(d, max(abs(u) - 0.42, abs(v - (0.62 + jaw_open)) - 0.1))
    # 嘴: 上下颌之间
    mouth = abs(u) < 0.36 and 0.52 < v < 0.52 + jaw_open
    eye = math.hypot(abs(u) - 0.3, v - 0.02) < 0.17 + 0.03 * p
    nose = abs(u) < 0.08 - (v - 0.2) * 0.25 and 0.18 < v < 0.34
    # 烟边: 距离场加噪声 ⇒ 边缘是烟不是线
    n = fbm(u * 3 + 5, v * 3 - p * 3, 37)
    dens = clamp((-d) * 4.0 + (n - 0.5) * 1.2)
    # 从下往上散掉 + 往上拉长的烟尾
    dis = smooth(0.25, 1.0, p)
    dens -= dis * clamp(1.15 - (1 - v) * 0.55 - n * 0.45)
    tail = clamp(1 - abs(u) / 0.45) * smooth(0.3, 1.0, v) * (n * 1.2 - 0.3) * (0.5 + dis)
    dens = max(dens, tail * 0.5)
    if dens <= 0.0:
        return None
    holes = eye or nose or mouth
    if holes and d < 0:
        return (12, 30, 18), clamp(0.85 * (1 - dis))
    heat = clamp(0.35 + (1 - dens) * 0.4 + p * 0.25)
    return ramp(NECRO, heat), clamp(smooth(0.0, 0.4, dens) * lerp(0.9, 0.5, p))


# ── 地面残迹 stain.png: 128×128 俯视 ───────────────────────────────
SS = 128


def stain_px(x, y, _i, _j):
    dx, dy = (x + 0.5) / SS * 2 - 1, (y + 0.5) / SS * 2 - 1
    r = math.hypot(dx, dy)
    ang = math.atan2(dy, dx)
    n = fbm(math.cos(ang) * 2.5 + 1, math.sin(ang) * 2.5 + 1, 41)
    body = 1 - smooth(0.42 + n * 0.25, 0.5 + n * 0.3, r)
    # 往外溅的尖刺 + 散点
    spike = smooth(0.7, 0.95, fbm(math.cos(ang) * 6, math.sin(ang) * 6, 43)) * (1 - smooth(0.5, 0.92, r))
    drop = 0.0
    for k in range(14):
        a = hsh(k, 1, 47) * math.tau
        rr = 0.55 + hsh(k, 2, 47) * 0.38
        sz = 0.025 + hsh(k, 3, 47) * 0.045
        if math.hypot(dx - math.cos(a) * rr, dy - math.sin(a) * rr) < sz:
            drop = 1.0
    dens = max(body, spike, drop)
    if dens <= 0.02:
        return None
    inner = fbm(dx * 6, dy * 6, 53)
    col = ramp(NECRO, clamp(0.72 + inner * 0.3 - (1 - r) * 0.1))
    # 骨渣小白点
    if r < 0.6 and hsh(x // 3, y // 3, 59) > 0.965:
        return BONE_S, 0.9
    return col, clamp(dens * 0.8)


save(sheet(BS, BS, BN, 1, burst_px), 'burst.png')
save(sheet(WS_, WS_, 1, 1, wave_px), 'wave.png')
save(sheet(BW, BW, 4, 4, bones_px), 'bones.png')
save(sheet(KW, KH, KN, 1, skull_px), 'skull.png')
save(sheet(SS, SS, 1, 1, stain_px), 'stain.png')
print('ok', OUT)
