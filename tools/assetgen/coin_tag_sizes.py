# -*- coding: utf-8 -*-
"""深海币小图标按像素边长预先缩好(标签行「1 [币]」用)。

由来(11-28 装备逐件审):
  · 用户「图标底…最底线去放」⇒ 要底对齐。Godot 的 BBCode `[img=bottom,…]` 一写对齐方式就把 width / height 忽略
    (探针 tests/probes/_probe_cost_tag 实测) ⇒ 图片本身就得是目标大小。
  · 用户「我让你对的是汉字的底线」⇒ 汉字底边比基线低 2 像素(四处实量), 而按基线对齐的图片下不去 ⇒
    改按行底对齐(img=bottom,bottom), 图下面垫 p 行透明, 让可见的图标底正好落在汉字底边上。p 由 CostTag 按字体下沉量算。
最近邻缩放(像素图不糊), 先裁掉原图四周的透明边。结果确定、重跑逐字节相同。
输出: assets/sprites/menu/coin_tag/ic-deepsea-<N>-p<P>.png, N = 12..24, P = 0..8
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, 'assets', 'sprites', 'menu', 'ic-deepsea.png')
OUT = os.path.join(ROOT, 'assets', 'sprites', 'menu', 'coin_tag')


def main() -> None:
    im = Image.open(SRC).convert('RGBA')
    im = im.crop(im.getbbox())
    os.makedirs(OUT, exist_ok=True)
    n_out = 0
    for n in range(12, 25):
        coin = im.resize((n, n), Image.NEAREST)
        for p in range(0, 9):
            out = Image.new('RGBA', (n, n + p), (0, 0, 0, 0))
            out.paste(coin, (0, 0))
            out.save(os.path.join(OUT, 'ic-deepsea-%d-p%d.png' % (n, p)), optimize=False)
            n_out += 1
    print('ok', n_out)


if __name__ == '__main__':
    main()
