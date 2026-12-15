# -*- coding: utf-8 -*-
"""山鸡杀 · 简约线条抽象版 logo 生成脚本。

概念「冠·桃·刃」：
- 一条等宽圆头线条勾出一枚黑桃（♠，代表卡牌/身份牌）；
- 黑桃尖顶上方三笔短线，既是鸡冠，也是「山」的三峰；
- 一道斜线从左下划到右上，是「杀」，也像出牌时的那一刀。
极简两色：镜墨蓝 + 鎏金；斜线可换朱红。字标改用细体无衬线 + 宽字距，英文字标 SHAN JI SHA。
"""
import math
import os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
FONTS = "C:/Windows/Fonts/"
F_THIN = FONTS + "msyhl.ttc"        # 微软雅黑 Light
F_UI = FONTS + "msyh.ttc"
F_ENG = FONTS + "bahnschrift.ttf"
F_BRUSH = FONTS + "STXINGKA.TTF"

INK = (0x10, 0x18, 0x2A)
INK_DEEP = (0x0A, 0x10, 0x1E)
GOLD = (0xF0, 0xC0, 0x40)
GOLD_SOFT = (0xE8, 0xB8, 0x4A)
CREAM = (0xEA, 0xDF, 0xC6)
RED = (0xC0, 0x3A, 0x30)
RED_SOFT = (0xA8, 0x32, 0x32)


def bezier(p0, p1, p2, p3, n=48):
    pts = []
    for i in range(n + 1):
        t = i / n
        x = (1 - t) ** 3 * p0[0] + 3 * (1 - t) ** 2 * t * p1[0] + 3 * (1 - t) * t ** 2 * p2[0] + t ** 3 * p3[0]
        y = (1 - t) ** 3 * p0[1] + 3 * (1 - t) ** 2 * t * p1[1] + 3 * (1 - t) * t ** 2 * p2[1] + t ** 3 * p3[1]
        pts.append((x, y))
    return pts


def spade_outline(cx, top, size):
    """返回黑桃外轮廓闭合点列。cx 中心，top 尖顶 y，size 总高。"""
    s = size
    pts = []
    # 尖顶 -> 右肩 -> 右腹
    pts += bezier((cx, top), (cx + s * 0.13, top + s * 0.16), (cx + s * 0.30, top + s * 0.28), (cx + s * 0.30, top + s * 0.45))
    # 右腹收进右侧凹口
    pts += bezier((cx + s * 0.30, top + s * 0.45), (cx + s * 0.30, top + s * 0.58), (cx + s * 0.18, top + s * 0.63), (cx + s * 0.085, top + s * 0.55))
    # 凹口到右茎
    pts += bezier((cx + s * 0.085, top + s * 0.55), (cx + s * 0.05, top + s * 0.60), (cx + s * 0.045, top + s * 0.72), (cx + s * 0.045, top + s * 0.80))
    # 茎脚右
    pts += [(cx + s * 0.045, top + s * 0.86), (cx + s * 0.16, top + s * 0.90)]
    # 茎底
    pts += [(cx + s * 0.16, top + s * 0.94), (cx - s * 0.16, top + s * 0.94)]
    # 茎脚左
    pts += [(cx - s * 0.16, top + s * 0.90), (cx - s * 0.045, top + s * 0.86)]
    # 左茎 -> 左凹口
    pts += bezier((cx - s * 0.045, top + s * 0.80), (cx - s * 0.045, top + s * 0.72), (cx - s * 0.05, top + s * 0.60), (cx - s * 0.085, top + s * 0.55))
    # 左凹口 -> 左腹
    pts += bezier((cx - s * 0.085, top + s * 0.55), (cx - s * 0.18, top + s * 0.63), (cx - s * 0.30, top + s * 0.58), (cx - s * 0.30, top + s * 0.45))
    # 左腹 -> 尖顶
    pts += bezier((cx - s * 0.30, top + s * 0.45), (cx - s * 0.30, top + s * 0.28), (cx - s * 0.13, top + s * 0.16), (cx, top))
    return pts


def draw_stroke(d, pts, width, color, closed=False, cap=True):
    seq = list(pts) + ([pts[0]] if closed else [])
    if len(seq) < 2:
        return
    d.line(seq, fill=color, width=width, joint="curve")
    if cap:
        r = width / 2
        for p in (seq[0], seq[-1]):
            d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=color)


def draw_mark(img, cx, cy, scale, line_color, slash_color, line_w=None, ring=False, ring_color=None):
    """在 img 上画「冠·桃·刃」标记，中心 (cx,cy)，scale = 总高像素。"""
    W, H = img.size
    size = scale
    top = cy - size * 0.44
    lw = int(line_w if line_w else max(2, size * 0.026))
    d = ImageDraw.Draw(img)

    if ring:
        rr = size * 0.60
        rc = ring_color or line_color
        d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], outline=rc + (150,) if len(rc) == 3 else rc,
                  width=max(2, int(size * 0.012)))

    # 黑桃
    sp = spade_outline(cx, top, size * 0.86)
    draw_stroke(d, sp, lw, line_color, closed=True)

    # 鸡冠 / 三峰（尖顶上方三笔，短而紧，像一顶小冠）
    for dx, ex in ((-0.055, -0.115), (0.0, 0.0), (0.055, 0.115)):
        p0 = (cx + dx * size, top + size * 0.085)
        p1 = (cx + ex * size * 0.55, top + size * 0.005)
        p2 = (cx + ex * size, top - size * 0.075)
        curve = bezier(p0, p1, p2, p2, 18)
        draw_stroke(d, curve, int(lw * 0.85), line_color)

    # 斜线（杀 / 刀光）：右上到左下；朱红，和主线条两色区分
    x0, y0 = cx + size * 0.40, cy - size * 0.50
    x1, y1 = cx - size * 0.40, cy + size * 0.50
    draw_stroke(d, [(x0, y0), (x1, y1)], int(lw * 1.05), slash_color)


def save_icon(size=1024, dark=True):
    S = 4
    W = size * S
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    r = int(W * 0.20)
    if dark:
        d.rounded_rectangle([W * 0.03, W * 0.03, W * 0.97, W * 0.97], radius=r, fill=INK_DEEP)
        d.rounded_rectangle([W * 0.03, W * 0.03, W * 0.97, W * 0.97], radius=r, outline=GOLD + (140,), width=int(W * 0.008))
        line = GOLD
        slash = RED
    else:
        d.rounded_rectangle([W * 0.03, W * 0.03, W * 0.97, W * 0.97], radius=r, fill=(0xF6, 0xF1, 0xE6))
        d.rounded_rectangle([W * 0.03, W * 0.03, W * 0.97, W * 0.97], radius=r, outline=INK + (140,), width=int(W * 0.008))
        line = INK
        slash = RED_SOFT
    draw_mark(img, W / 2, W * 0.53, W * 0.60, line, slash, line_w=int(W * 0.018))
    return img.resize((size, size), Image.LANCZOS)


def save_mark(scale=1024, dark=True):
    S = 4
    W = scale * S
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    line = GOLD if dark else INK
    slash = RED if dark else RED_SOFT
    draw_mark(img, W / 2, W * 0.53, W * 0.62, line, slash, line_w=int(W * 0.020))
    return img.resize((scale, scale), Image.LANCZOS)


def draw_title(img, x, y, color, size, text="山鸡杀", font_path=F_THIN, tracking=0.0, empty=False):
    font = ImageFont.truetype(font_path, size)
    d = ImageDraw.Draw(img)
    for ch in text:
        d.text((x, y), ch, font=font, fill=color)
        x += d.textlength(ch, font=font) + tracking
    return x


def save_horizontal(width=2400, height=1040, dark=True, out="logo_line_dark_2400.png"):
    S = 2
    W, H = width * S, height * S
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    line = GOLD if dark else INK
    slash = RED if dark else RED_SOFT
    txt = CREAM if dark else INK
    dim = (0xB8, 0xB2, 0xA4) if dark else (0x6E, 0x6A, 0x60)
    mark_sz = H * 0.80
    mx = H * 0.10
    draw_mark(img, mx + mark_sz * 0.50, H * 0.50, mark_sz * 0.72, line, slash, line_w=int(W * 0.009))

    tx = mx + mark_sz + W * 0.028
    title_size = int(H * 0.33)
    ty = H * 0.215
    end_x = draw_title(img, tx, ty, txt, title_size, "山鸡杀", F_THIN, tracking=W * 0.016)
    d = ImageDraw.Draw(img)
    # 英文名
    f_eng = ImageFont.truetype(F_ENG, int(H * 0.056))
    eng = "S H A N   J I   S H A"
    d.text((tx + W * 0.004, H * 0.615), eng, font=f_eng, fill=line)
    # 细线 + 副标
    ly = H * 0.79
    d.line([(tx + W * 0.004, ly), (end_x - W * 0.004, ly)], fill=line + (150,) if dark else line + (110,), width=int(H * 0.005))
    f_sub = ImageFont.truetype(F_UI, int(H * 0.050))
    d.text((tx + W * 0.004, H * 0.845), "身份局 · 2V2 · 大乱斗", font=f_sub, fill=dim)
    img.resize((width, height), Image.LANCZOS).save(os.path.join(HERE, out))
    return img


def save_icon_variants():
    for size in (1024, 512, 256, 128, 64, 32):
        save_icon(size, True).save(os.path.join(HERE, f"icon_line_{size}.png"))
    save_icon(1024, True).save(os.path.join(HERE, "icon_line.ico"),
                               sizes=[(256, 256), (128, 128), (64, 64), (48, 48), (32, 32), (16, 16)])


def main():
    save_mark(1024, True).save(os.path.join(HERE, "mark_line_gold_1024.png"))
    save_mark(1024, False).save(os.path.join(HERE, "mark_line_ink_1024.png"))
    save_horizontal(2400, 1040, True, "logo_line_dark_2400.png")
    save_horizontal(2400, 1040, False, "logo_line_light_2400.png")
    save_icon_variants()
    print("line logo done")


if __name__ == "__main__":
    main()
