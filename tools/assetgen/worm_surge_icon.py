"""033 海螺虫主动技能「潮涌啃咬」技能图标(11-29 临时版): 由普攻图标 summon-worm-bite.png 脚本转成魔法蓝 + 外圈魔光。
如实: 不是手画, 是脚本改色; 用户认可技能后再按 CLAUDE.md §10 重画专属图标。确定性: 重跑逐字节相同。
用法: python tools/assetgen/worm_surge_icon.py
"""
import colorsys
import math
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, 'assets', 'sprites', 'skills', 'summon-worm-bite.png')
OUT = os.path.join(ROOT, 'assets', 'sprites', 'skills', 'summon-worm-surge.png')

im = Image.open(SRC).convert('RGBA')
w, h = im.size
px = im.load()
out = Image.new('RGBA', (w, h), (0, 0, 0, 0))
po = out.load()
cx, cy = (w - 1) / 2.0, (h - 1) / 2.0
for y in range(h):
    for x in range(w):
        r, g, b, a = px[x, y]
        hh, ll, ss = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
        nr, ng, nb = colorsys.hls_to_rgb(0.6, min(1.0, ll * 1.05), max(ss, 0.55))   # 色相转到魔法蓝
        d = math.hypot(x - cx, y - cy) / (min(w, h) / 2.0)
        ring = max(0.0, 1.0 - abs(d - 0.86) / 0.1) * 0.9                            # 外圈魔光
        if a < 8 and ring > 0.05:
            po[x, y] = (150, 200, 255, int(255 * ring))
        else:
            po[x, y] = (int(nr * 255), int(ng * 255), int(nb * 255), a)
out.save(OUT, optimize=False)
print('ok', OUT, out.size)
