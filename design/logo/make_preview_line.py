# -*- coding: utf-8 -*-
"""生成极简线条版 logo 的预览图。"""
import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 1800, 1240
im = Image.new("RGB", (W, H), (245, 243, 238))
d = ImageDraw.Draw(im)
# 深底横版
d.rectangle([0, 0, W, 600], fill=(11, 17, 32))
ld = Image.open(os.path.join(HERE, "logo_line_dark_2400.png"))
lw = 1360
ld = ld.resize((lw, int(ld.size[1] * lw / ld.size[0])), Image.LANCZOS)
im.paste(ld, ((W - lw) // 2, (600 - ld.size[1]) // 2), ld)
# 浅底横版
ll = Image.open(os.path.join(HERE, "logo_line_light_2400.png"))
ll = ll.resize((lw, int(ll.size[1] * lw / ll.size[0])), Image.LANCZOS)
im.paste(ll, ((W - lw) // 2, 600 + (520 - ll.size[1]) // 2), ll)
# 底部图标
d.rectangle([0, 1120, W, H], fill=(11, 17, 32))
x = 60
for s in (256, 128, 64, 32):
    ic = Image.open(os.path.join(HERE, f"icon_line_{s}.png"))
    im.paste(ic, (x, 1150 + (180 - s) // 2), ic)
    x += s + 40
m = Image.open(os.path.join(HERE, "mark_line_gold_1024.png")).resize((150, 150), Image.LANCZOS)
im.paste(m, (760, 1140), m)
d = ImageDraw.Draw(im)
f = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 26)
d.text((960, 1175), "极简线条版：「冠 · 桃 · 刃」", font=f, fill=(234, 223, 198))
im.save(os.path.join(HERE, "preview_line.png"))
print("ok")
