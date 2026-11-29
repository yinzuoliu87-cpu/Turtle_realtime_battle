"""022 燃烧瓶【真火】状态的专属贴图(带颜色 + alpha, 普通混合用; 发光那几层用 ftjfx 的底层柔光 / 火星)。确定性: 重跑逐字节相同。
分层设计: docs/studies/20261129-燃烧瓶真火-分层设计表.md
参考研究: docs/studies/20261129-布兰德炽热之焰-参考研究.md(只学分层 / 节奏: 布兰德被动是「一簇簇小火舌在身体边缘冒、各自升起烧完」, 不是一整团火盖住人)
  ⇒ 招牌层 = 火舌序列帧(一条火舌从冒头 → 拉长卷曲 → 尖端断开上飘 → 缩没, 8 帧) + 脚下焦痕火圈(6 帧无缝循环)。全部在这里用公式算, 不是手画。
用法: python tools/assetgen/true_fire_tex.py
"""
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'assets', 'sprites', 'vfx', 'truefirefx')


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


## 火的温度色带(0 = 最烫 金白, 1 = 最凉 暗红)。主色落在橙(亮度 ~150), 不做奶白 —— 明亮地图上浅色会被洗白
FIRE = [
    (0.00, (255, 246, 205)),
    (0.22, (255, 206, 96)),
    (0.45, (250, 138, 40)),
    (0.70, (214, 66, 22)),
    (1.00, (120, 24, 12)),
]


# ── 火舌 tongue.png: 8 帧 × 2 种(上下两行), 每格 48×96 ─────────────────────
TW, TH, TN = 48, 96, 8


def tongue_px(x, y, f, var):
    p = f / (TN - 1)                       # 生命进度 0..1
    u = (x + 0.5) / TW * 2 - 1             # -1..1
    v = 1.0 - (y + 0.5) / TH               # 0 = 底, 1 = 顶
    sd = 3 + var * 11
    # 高度: 0.4 秒内冲到最高, 之后整体往上飘一截、底部收
    top = lerp(0.42, 0.95, smooth(0.0, 0.45, p))
    lift = 0.22 * smooth(0.45, 1.0, p)
    base = lift + 0.05 * smooth(0.5, 1.0, p)
    if v < base or v > top + lift * 0.4:
        return None
    vv = (v - base) / max(1e-3, (top + lift * 0.4) - base)   # 0..1 沿火舌
    # 中线: 往上越来越弯(卷), 两种火舌朝相反方向卷
    dirn = 1 if var == 0 else -1
    cx = dirn * (0.18 * math.sin(vv * 3.2 + p * 2.4) * vv ** 1.2 + 0.10 * vv * vv)
    cx += (fbm(vv * 2.5, p * 3.0, sd) - 0.5) * 0.25 * vv
    # 宽度: 底圆、肚子鼓、尖端细(水滴倒过来)
    w = 0.62 * math.sin(math.pi * clamp(vv ** 0.7)) ** 0.9 * (1 - vv) ** 0.35
    w *= lerp(0.7, 1.0, smooth(0.0, 0.3, p)) * lerp(1.0, 0.55, smooth(0.6, 1.0, p))
    if w <= 0.01:
        return None
    # 尖端断开: 后半段在 ~58% 处掐细直到断(上下两截都是圆头, 上面那截继续往上飘)
    if p > 0.45:
        gap = smooth(0.45, 0.8, p)
        brk = 0.58 + (fbm(p * 2.0, 1.3, sd + 9) - 0.5) * 0.08
        w *= clamp(abs(vv - brk) / max(1e-3, 0.11 * gap)) ** 0.7
        if w <= 0.01:
            return None
    d = abs(u - cx) / w                    # 0 = 中线, 1 = 边
    # 侵蚀: 噪声门限随生命进度抬高 ⇒ 后几帧从边上碎掉
    ero = fbm(u * 3.0 + sd, v * 5.0 - p * 2.0, sd + 5)
    edge = 1.0 - d
    thr = lerp(0.0, 0.55, smooth(0.35, 1.0, p))
    dens = edge * 1.25 + (ero - 0.5) * 0.7 - thr
    if dens <= 0.0:
        return None
    a = smooth(0.0, 0.32, dens)
    # 温度: 中线 + 底部最烫, 边和顶最凉; 越到后面越凉
    heat = clamp(d * 0.75 + vv * 0.45 + p * 0.35 - 0.12)
    col = ramp(FIRE, heat)
    a *= 0.92 * lerp(1.0, 0.55, smooth(0.7, 1.0, p))
    return col, a


def tongue():
    im = Image.new('RGBA', (TW * TN, TH * 2), (0, 0, 0, 0))
    px = im.load()
    for var in range(2):
        for f in range(TN):
            for y in range(TH):
                for x in range(TW):
                    r = tongue_px(x, y, f, var)
                    if r is None:
                        continue
                    (cr, cg, cb), a = r
                    px[f * TW + x, var * TH + y] = (int(cr), int(cg), int(cb), int(round(clamp(a) * 255)))
    return im


# ── 脚下焦痕火圈 scorch.png: 6 帧无缝循环(俯视, 贴地), 每格 128×128 ──────────
SN, SS = 6, 128


def scorch_px(x, y, f):
    dx, dy = (x + 0.5) / SS * 2 - 1, (y + 0.5) / SS * 2 - 1
    r = math.hypot(dx, dy)
    if r > 1.0:
        return None
    ang = math.atan2(dy, dx)
    ph = f / SN * math.tau                 # 时间放在圆上 ⇒ 第 6 帧接回第 1 帧
    tx, ty = math.cos(ph) * 0.9, math.sin(ph) * 0.9
    # 焦黑底: 中间深、往外淡, 边缘不规则
    edge_n = fbm(math.cos(ang) * 2 + 5, math.sin(ang) * 2 + 5, 21)
    rr = r / (0.62 + 0.22 * edge_n)
    char = clamp(1 - rr) ** 0.8 * 0.55
    # 余烬裂纹环: 环带 0.45~0.85, 亮度随时间在环上流动
    band = math.exp(-((r - 0.66 - 0.06 * (edge_n - 0.5)) / 0.13) ** 2)
    crack = fbm(dx * 6 + tx, dy * 6 + ty, 31)
    glow = band * smooth(0.48, 0.72, crack)
    # 环上的小火苗根(角向一簇簇亮点, 跟着时间闪)
    lick = band * smooth(0.62, 0.9, fbm(math.cos(ang) * 3.5 + tx * 1.5, math.sin(ang) * 3.5 + ty * 1.5, 41))
    heat = clamp(1.0 - glow * 0.9 - lick * 0.6)
    a_char = char
    a_glow = clamp(glow * 0.95 + lick * 0.8)
    a = clamp(a_char + a_glow * (1 - a_char))
    if a < 0.01:
        return None
    if a_glow > 0.02:
        col = ramp(FIRE, 0.25 + heat * 0.6)
        k = a_glow / max(1e-3, a)
        col = tuple(lerp(c0, c1, k) for c0, c1 in zip((34, 14, 8), col))
    else:
        col = (34, 14, 8)
    return col, a


def scorch():
    im = Image.new('RGBA', (SS * SN, SS), (0, 0, 0, 0))
    px = im.load()
    for f in range(SN):
        for y in range(SS):
            for x in range(SS):
                r = scorch_px(x, y, f)
                if r is None:
                    continue
                (cr, cg, cb), a = r
                px[f * SS + x, y] = (int(cr), int(cg), int(cb), int(round(clamp(a) * 255)))
    return im


save(tongue(), 'tongue.png')
save(scorch(), 'scorch.png')
print('ok', OUT)
