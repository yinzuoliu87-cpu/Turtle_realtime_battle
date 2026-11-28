# -*- coding: utf-8 -*-
"""深海币小图标按像素边长预先缩好(标签行「1 [币]」用)。

由来(11-28 装备逐件审, 用户「图标底…最底线去放, 会不会好点」): Godot 的 BBCode `[img=bottom,…]` 一写对齐方式就把 width / height 忽略
(探针 tests/probes/_probe_cost_tag 实测), 想要「底对齐」只能让图片本身就是目标大小 ⇒ 预先缩好一组。
最近邻缩放(像素图不糊), 结果确定、重跑逐字节相同。
输出: assets/sprites/menu/ic-deepsea-<N>.png, N = 12..24
"""
import os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, 'assets', 'sprites', 'menu', 'ic-deepsea.png')


def main() -> None:
    im = Image.open(SRC).convert('RGBA')
    ## 先裁掉原图四周的透明边(64 像素里四边各 2 像素): 不裁的话缩小后底下留一行透明, 图标看着比数字底线高 1 像素
    ##   (11-28 用户要辅助线, 量出来四处都差 1 像素)
    im = im.crop(im.getbbox())
    for n in range(12, 25):
        out = im.resize((n, n), Image.NEAREST)
        out.save(os.path.join(ROOT, 'assets', 'sprites', 'menu', 'ic-deepsea-%d.png' % n), optimize=False)
    print('ok 13 张')


if __name__ == '__main__':
    main()
