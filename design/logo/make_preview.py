# -*- coding: utf-8 -*-
"""生成 logo 预览图：菜单背景实拍效果 + 横版/图标/配色一览。"""
import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = "C:/Users/34845/Desktop/山鸡杀项目/山鸡杀/山鸡杀"


def menu_mock():
    bg = Image.open(os.path.join(PROJECT, "shanji_godot/assets/menu_bg_day.webp")).convert("RGB")
    W, H = 1920, 1080
    bg = bg.resize((W, H), Image.LANCZOS)
    dark = Image.new("RGB", (W, H), (10, 14, 26))
    bg = Image.blend(bg, dark, 0.62)
    logo = Image.open(os.path.join(HERE, "logo_horizontal_2400.png"))
    lw = 1500
    logo = logo.resize((lw, int(logo.size[1] * lw / logo.size[0])), Image.LANCZOS)
    bg.paste(logo, ((W - lw) // 2, (H - logo.size[1]) // 2 - 30), logo)
    bg.save(os.path.join(HERE, "preview_menu.png"))


def sheet():
    W, H = 1800, 1120
    im = Image.new("RGB", (W, H), (240, 242, 246))
    d = ImageDraw.Draw(im)
    # 上半：深色底横版
    d.rectangle([0, 0, W, 620], fill=(14, 20, 34))
    logo = Image.open(os.path.join(HERE, "logo_horizontal_2400.png"))
    lw = 1360
    logo = logo.resize((lw, int(logo.size[1] * lw / logo.size[0])), Image.LANCZOS)
    im.paste(logo, ((W - lw) // 2, (620 - logo.size[1]) // 2), logo)
    # 下半：浅色底图标 + 配色
    f = ImageFont.truetype("C:/Windows/Fonts/msyhbd.ttc", 30)
    f2 = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 22)
    d.text((70, 660), "应用图标", font=f, fill=(30, 36, 52))
    x = 70
    for s in (256, 128, 64, 32):
        ic = Image.open(os.path.join(HERE, f"icon_{s}.png"))
        y = 760 + (256 - s) // 2
        im.paste(ic, (x, y), ic)
        x += s + 46
    # 配色
    px = 820
    d.text((px, 660), "品牌配色", font=f, fill=(30, 36, 52))
    colors = [("#0F1626", "镜墨蓝"), ("#F0C040", "鎏金"), ("#A83232", "朱红"), ("#E7D9BC", "米白")]
    for i, (hx, name) in enumerate(colors):
        yy = 720 + i * 78
        d.rounded_rectangle([px, yy, px + 96, yy + 58], radius=10, fill=hx)
        d.text((px + 120, yy + 10), f"{name}  {hx}", font=f2, fill=(40, 46, 62))
    # 字体说明
    d.text((820, 1040), "字标：华文新魏 / 印章：华文行楷 / 副标：微软雅黑", font=f2, fill=(90, 96, 112))
    im.save(os.path.join(HERE, "preview_sheet.png"))


if __name__ == "__main__":
    menu_mock()
    sheet()
    print("previews ok")
