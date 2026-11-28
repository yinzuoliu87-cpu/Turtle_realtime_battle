# 用法: 先 bash tools/oneoff/eq_review.sh p2eq_097, 再跑本脚本 ⇒ .out/eqreview/097/tags_guides.png(红 = 图标底, 绿 = 汉字底, 重合时绿线下移 3 像素画)
# 四处费用标签: 量出「1」字底边与深海币图标底边(原图像素), 各画一条辅助线, 放大出图
import colorsys
from PIL import Image, ImageDraw
D = 'C:/Users/Louis/GitHub/turtle-laser/.out/eqreview/097/'
# (文件, 标签区域, 数字所在 x 范围(相对区域), 图标所在 x 范围)
crops = [
    ('codex.png', (600, 215, 800, 255)),
    ('shop.png', (670, 285, 860, 325)),
    ('inv.png', (860, 305, 1060, 345)),
    ('panel.png', (955, 90, 1100, 115)),
]
S = 6
rows = []
for f, box in crops:
    im = Image.open(D + f).convert('RGB').crop(box)
    w, h = im.size
    px = im.load()
    icon_bot, icon_top, dig_bot, dig_top = -1, 99, -1, 99
    bgc = px[w - 2, 1]
    icon_x = []
    # 图标 = 高饱和(金 / 青); 数字 = 低饱和亮像素, 且在图标左边
    for x in range(w):
        for y in range(h):
            r, g, b = px[x, y]
            hh, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if s > 0.45 and v > 0.35 and 0.40 < hh < 0.55:
                icon_x.append(x)
    ix0 = min(icon_x) - 3   # 图标里的青色最左 - 金边宽, 排除左边的星
    ix1 = max(icon_x) + 3
    for x in range(w):
        for y in range(h):
            r, g, b = px[x, y]
            hh, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            ## 图标 = 图标那几列里任何和底色差得多的像素(含最外圈的深褐描边; 原来只认金 / 青, 漏掉最底一行描边, 线画高了 1 像素)
            if ix0 + 2 <= x <= ix1 - 2 and sum(abs(px[x, y][k] - bgc[k]) for k in range(3)) > 60:
                icon_bot = max(icon_bot, y); icon_top = min(icon_top, y)
            ## 汉字(羁绊名)= 图标右边 25 像素以外、和底色差得多的像素(避开中间那个「·」)
            if x > ix1 + 25 and sum(abs(px[x, y][k] - bgc[k]) for k in range(3)) > 120:
                dig_bot = max(dig_bot, y); dig_top = min(dig_top, y)
    z = im.resize((w * S, h * S), Image.NEAREST)
    d = ImageDraw.Draw(z)
    # 线画在该像素行的下沿
    yi = (icon_bot + 1) * S - 1
    yd = (dig_bot + 1) * S - 1
    d.line([(0, yi), (w * S, yi)], fill=(255, 60, 60), width=2)
    d.line([(0, yd + (3 if yd == yi else 0)), (w * S, yd + (3 if yd == yi else 0))], fill=(60, 255, 90), width=2)
    d.text((4, 2), '%s  icon bottom y=%d (red)  hanzi bottom y=%d (green)  diff=%d px' % (f, icon_bot, dig_bot, icon_bot - dig_bot), fill=(255, 255, 0))
    rows.append(z)
    print(f, 'icon', icon_top, icon_bot, 'hanzi', dig_top, dig_bot, 'diff', icon_bot - dig_bot)
W = max(r.width for r in rows)
H = sum(r.height for r in rows) + 10 * len(rows)
out = Image.new('RGB', (W, H), (40, 40, 40))
y = 0
for r in rows:
    out.paste(r, (0, y)); y += r.height + 10
out.save(D + 'tags_guides.png')
