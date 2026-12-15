# -*- coding: utf-8 -*-
"""山鸡杀 logo 生成脚本。

设计说明（山鸡杀 / Shan Ji Sha）：
- 主体：深墨蓝底 + 金圈徽章，徽章里是「山鸡」侧面头像（金羽、红鸡冠、尖喙、凶眼），
  背后一轮朱红日轮和墨色山影 —— 山鸡立在山上，对应「山鸡杀」。
- 右下角朱红小印「杀」，呼应身份局的「杀」。
- 横向字标：华文新魏「山鸡杀」金字，下方「身份局 · 2V2 · 大乱斗」+ 四花色。
- 配色取自游戏主题：墨蓝 #0b111c / #16213e，金 #f0c040，朱红 #a83232，米白 #eaeaea。
"""
import math
import os
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageChops

HERE = os.path.dirname(os.path.abspath(__file__))
FONTS = "C:/Windows/Fonts/"
F_TITLE = FONTS + "STXINWEI.TTF"      # 华文新魏
F_BRUSH = FONTS + "STXINGKA.TTF"      # 华文行楷
F_UI = FONTS + "msyhbd.ttc"           # 微软雅黑粗
F_SYM = FONTS + "seguisym.ttf"

INK_TOP = (0x18, 0x25, 0x44)
INK_BOT = (0x0A, 0x10, 0x1E)
GOLD_HI = (0xFF, 0xEA, 0xAD)
GOLD_MID = (0xF0, 0xC0, 0x40)
GOLD_LO = (0xB4, 0x82, 0x25)
RED_HI = (0xD6, 0x4A, 0x3A)
RED_LO = (0x8E, 0x23, 0x28)
CREAM = (0xF4, 0xE6, 0xC8)
BEAK_HI = (0xF7, 0xC1, 0x5B)
BEAK_LO = (0xD9, 0x8E, 0x2E)


def lerp(c1, c2, t):
    return tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))


def vgrad(w, h, stops):
    """竖向渐变，stops=[(pos0..1, (r,g,b)), ...]"""
    ys = np.linspace(0, 1, h)
    arr = np.zeros((h, w, 3), dtype=np.uint8)
    for i in range(len(stops) - 1):
        p0, c0 = stops[i]
        p1, c1 = stops[i + 1]
        seg = (ys >= p0) & (ys <= p1)
        t = np.clip((ys[seg] - p0) / max(1e-6, p1 - p0), 0, 1)[:, None]
        col = np.array(c0)[None, :] + (np.array(c1) - np.array(c0))[None, :] * t
        arr[seg, :, :] = col[:, None, :].astype(np.uint8)
    return Image.fromarray(arr, "RGB")


def gold_grad(w, h):
    return vgrad(w, h, [(0.0, GOLD_HI), (0.42, GOLD_MID), (1.0, GOLD_LO)])


def red_grad(w, h):
    return vgrad(w, h, [(0.0, RED_HI), (1.0, RED_LO)])


def fill_mask(grad_img, mask):
    out = Image.new("RGBA", mask.size, (0, 0, 0, 0))
    g = grad_img.convert("RGBA")
    g.putalpha(mask)
    out.alpha_composite(g)
    return out


def rot_paste(base, layer, center, angle):
    """把 layer 绕自身中心旋转后贴到 base 的 center 处。"""
    w, h = layer.size
    r = layer.rotate(angle, resample=Image.BICUBIC, expand=True)
    x = int(center[0] - r.size[0] / 2)
    y = int(center[1] - r.size[1] / 2)
    base.alpha_composite(r, (x, y))


def draw_text_gradient(base, xy, text, font_path, size, grad, stroke=0, stroke_color=(10, 8, 6, 255),
                       anchor="la", tracking=0, shadow=None):
    """用渐变填充文字；支持字距 tracking 与描边、阴影。坐标基于 base 尺寸。"""
    font = ImageFont.truetype(font_path, size)

    def text_mask(sw):
        tmp = Image.new("L", base.size, 0)
        d = ImageDraw.Draw(tmp)
        x, y = xy
        if tracking == 0:
            d.text((x, y), text, font=font, fill=255, stroke_width=sw, stroke_fill=255, anchor=anchor)
        else:
            for ch in text:
                d.text((x, y), ch, font=font, fill=255, stroke_width=sw, stroke_fill=255, anchor=anchor)
                x += d.textlength(ch, font=font) + tracking
        return tmp

    mask_fill = text_mask(0)
    if shadow:
        sx, sy, blur, alpha = shadow
        shadow_mask = text_mask(stroke).filter(ImageFilter.GaussianBlur(blur))
        sh_col = Image.new("RGBA", base.size, (0, 0, 0, alpha))
        sh_col.putalpha(shadow_mask.point(lambda v: int(v * alpha / 255)))
        base.alpha_composite(sh_col, (sx, sy))
    if stroke > 0:
        mask_stroke = text_mask(stroke)
        stroke_layer = Image.new("RGBA", base.size, stroke_color[:3] + (0,))
        stroke_layer.putalpha(ImageChops.multiply(mask_stroke, Image.new("L", base.size, 255)))
        base.alpha_composite(stroke_layer)
    grad_full = gold_grad(*base.size) if grad == "gold" else (
        red_grad(*base.size) if grad == "red" else Image.new("RGB", base.size, grad))
    base.alpha_composite(fill_mask(grad_full, mask_fill))


def rrect_mask(size, box, radius, ss=4):
    w, h = size
    m = Image.new("L", (w * ss, h * ss), 0)
    d = ImageDraw.Draw(m)
    x0, y0, x1, y1 = [int(v * ss) for v in box]
    d.rounded_rectangle([x0, y0, x1, y1], radius=radius * ss, fill=255)
    return m.resize(size, Image.LANCZOS)


def circle_mask(size, cx, cy, r, ss=4):
    m = Image.new("L", (size[0] * ss, size[1] * ss), 0)
    d = ImageDraw.Draw(m)
    d.ellipse([(cx - r) * ss, (cy - r) * ss, (cx + r) * ss, (cy + r) * ss], fill=255)
    return m.resize(size, Image.LANCZOS)


def ellipse_mask(size, box, ss=4):
    m = Image.new("L", (size[0] * ss, size[1] * ss), 0)
    d = ImageDraw.Draw(m)
    d.ellipse([v * ss for v in box], fill=255)
    return m.resize(size, Image.LANCZOS)


def poly_mask(size, pts, ss=4):
    m = Image.new("L", (size[0] * ss, size[1] * ss), 0)
    d = ImageDraw.Draw(m)
    d.polygon([(x * ss, y * ss) for x, y in pts], fill=255)
    return m.resize(size, Image.LANCZOS)



def make_seal(size):
    """朱红方形小印，印文「杀」。返回 size×size RGBA。"""
    seal = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sm = rrect_mask((size, size), (size * 0.03, size * 0.03, size * 0.97, size * 0.97), size * 0.14)
    seal.alpha_composite(fill_mask(red_grad(size, size), sm))
    sd = ImageDraw.Draw(seal)
    sd.rounded_rectangle([size * 0.09, size * 0.09, size * 0.91, size * 0.91], radius=size * 0.10,
                         outline=(244, 230, 200, 235), width=max(2, int(size * 0.05)))
    sd.text((size / 2, size / 2 - size * 0.01), "杀", font=ImageFont.truetype(F_BRUSH, int(size * 0.62)),
            fill=(244, 230, 200, 255), anchor="mm")
    return seal

def draw_bird_badge(size=1024, with_seal=True):
    """圆形山鸡徽章（带右下角「杀」印）。返回 RGBA 图。"""
    S = 3
    W = size * S
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    cx = cy = W / 2
    R = W * 0.468  # 外金环半径
    r_inner = W * 0.436

    # 外金环
    ring_mask = circle_mask((W, W), cx, cy, R, 2)
    ring = fill_mask(gold_grad(W, W), ring_mask)
    img.alpha_composite(ring)
    # 内盘
    inner_mask = circle_mask((W, W), cx, cy, r_inner, 2)
    disc = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    # 内盘竖向渐变
    g = vgrad(W, W, [(0.0, INK_TOP), (1.0, INK_BOT)])
    disc = fill_mask(g, inner_mask)
    img.alpha_composite(disc)

    # 内盘里的内容都裁剪到内圈
    scene = Image.new("RGBA", (W, W), (0, 0, 0, 0))

    # 朱红日轮（偏上）
    sun_c = (W * 0.468, W * 0.40)
    sun_r = W * 0.235
    sun_mask = circle_mask((W, W), sun_c[0], sun_c[1], sun_r, 2)
    scene.alpha_composite(fill_mask(vgrad(W, W, [(0.10, (0x7A, 0x1F, 0x24)), (0.55, (0x56, 0x14, 0x1B))]), sun_mask))

    # 金色放射细线（日轮四周）
    rays = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rays)
    for i in range(24):
        a = i * (360 / 24) * math.pi / 180
        r0 = sun_r + W * 0.045
        r1 = r0 + W * (0.036 if i % 2 == 0 else 0.02)
        rd.line([(sun_c[0] + math.cos(a) * r0, sun_c[1] + math.sin(a) * r0),
                 (sun_c[0] + math.cos(a) * r1, sun_c[1] + math.sin(a) * r1)],
                fill=(240, 192, 64, 80), width=max(2, int(W * 0.0035)))
    scene.alpha_composite(rays)

    # 山影（墨色，底部）
    mountain_pts = [
        (W * 0.08, W * 0.96), (W * 0.20, W * 0.72), (W * 0.30, W * 0.80),
        (W * 0.43, W * 0.60), (W * 0.56, W * 0.78), (W * 0.66, W * 0.68),
        (W * 0.90, W * 0.95), (W * 0.92, W * 1.02), (W * 0.06, W * 1.02),
    ]
    mtn = poly_mask((W, W), mountain_pts, 2)
    scene.alpha_composite(fill_mask(Image.new("RGB", (W, W), (0x09, 0x0F, 0x1B)), mtn))
    # ---- 山鸡头部（朝右） ----
    bird = Image.new("RGBA", (W, W), (0, 0, 0, 0))

    # 脖子/身体（金羽）
    neck_pts = [
        (W * 0.31, W * 0.52), (W * 0.64, W * 0.52), (W * 0.72, W * 0.98),
        (W * 0.26, W * 0.98),
    ]
    nm = poly_mask((W, W), neck_pts, 2)
    neck_grad = vgrad(W, W, [(0.0, GOLD_MID), (0.55, GOLD_MID), (1.0, (0x7A, 0x57, 0x1B))])
    bird.alpha_composite(fill_mask(neck_grad, nm))

    # 头
    head_box = (W * 0.325, W * 0.285, W * 0.665, W * 0.66)
    hm = ellipse_mask((W, W), head_box, 2)
    head_grad = vgrad(W, W, [(0.20, (0xF3, 0xCE, 0x68)), (0.50, GOLD_MID), (0.78, GOLD_LO)])
    bird.alpha_composite(fill_mask(head_grad, hm))

    # 鸡冠（三瓣朱红，带深色描边）
    comb_shapes = [
        ((W * 0.335, W * 0.20, W * 0.475, W * 0.42), 0.0),
        ((W * 0.435, W * 0.155, W * 0.59, W * 0.40), 0.0),
        ((W * 0.545, W * 0.20, W * 0.685, W * 0.42), 0.0),
        ((W * 0.345, W * 0.31, W * 0.66, W * 0.44), 0.0),
    ]
    comb_layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    comb_stroke = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    ds = ImageDraw.Draw(comb_stroke)
    for box, _ in comb_shapes:
        ds.ellipse(box, fill=(0x5A, 0x11, 0x18, 255))
    for box, _ in comb_shapes:
        ds2 = ImageDraw.Draw(comb_layer)
        ds2.ellipse(box, fill=(255, 255, 255, 255))
    # 先放宽一点的描边（外扩），再填渐变
    for box, _ in comb_shapes:
        pad = W * 0.010
        b2 = (box[0] - pad, box[1] - pad, box[2] + pad, box[3] + pad)
        ImageDraw.Draw(comb_stroke).ellipse(b2, fill=(0x5A, 0x11, 0x18, 255))
    comb_grad = vgrad(W, W, [(0.0, (0xE8, 0x53, 0x36)), (1.0, (0xA8, 0x27, 0x27))])
    comb_mask = Image.new("L", (W, W), 0)
    for box, _ in comb_shapes:
        ImageDraw.Draw(comb_mask).ellipse(box, fill=255)
    bird.alpha_composite(comb_stroke)
    bird.alpha_composite(fill_mask(comb_grad, comb_mask))

    # 喙（上喙 + 下喙）
    upper_beak = [(W * 0.60, W * 0.435), (W * 0.80, W * 0.475), (W * 0.61, W * 0.515)]
    lower_beak = [(W * 0.61, W * 0.515), (W * 0.745, W * 0.535), (W * 0.615, W * 0.565)]
    for pts, grad in ((upper_beak, [(0.0, BEAK_HI), (1.0, BEAK_LO)]),
                      (lower_beak, [(0.0, BEAK_LO), (1.0, (0x9C, 0x60, 0x1E))])):
        bm = poly_mask((W, W), pts, 2)
        bird.alpha_composite(fill_mask(vgrad(W, W, grad), bm))

    # 肉垂（喙下红）
    wattle_box = (W * 0.60, W * 0.555, W * 0.66, W * 0.635)
    wm = ellipse_mask((W, W), wattle_box, 2)
    bird.alpha_composite(fill_mask(red_grad(W, W), wm))

    # 眼睛：白底 + 黑瞳 + 高光 + 凶眉
    eye_white = circle_mask((W, W), W * 0.555, W * 0.435, W * 0.043, 3)
    bird.alpha_composite(fill_mask(Image.new("RGB", (W, W), (0xF7, 0xF1, 0xE0)), eye_white))
    pupil = circle_mask((W, W), W * 0.568, W * 0.437, W * 0.024, 3)
    bird.alpha_composite(fill_mask(Image.new("RGB", (W, W), (0x0B, 0x0E, 0x16)), pupil))
    glint = circle_mask((W, W), W * 0.576, W * 0.430, W * 0.009, 3)
    bird.alpha_composite(fill_mask(Image.new("RGB", (W, W), (0xFF, 0xFF, 0xFF)), glint))
    brow = [(W * 0.49, W * 0.375), (W * 0.645, W * 0.385), (W * 0.585, W * 0.402), (W * 0.505, W * 0.398)]
    brm = poly_mask((W, W), brow, 2)
    bird.alpha_composite(fill_mask(Image.new("RGB", (W, W), (0x3A, 0x25, 0x10)), brm))

    # 脖子羽毛弧线
    lines = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    dl = ImageDraw.Draw(lines)
    for i, yy in enumerate((0.68, 0.76, 0.84, 0.92)):
        for k in range(3):
            x0 = W * (0.36 + k * 0.12)
            dl.arc([x0, W * (yy - 0.055), x0 + W * 0.11, W * (yy + 0.04)],
                   start=15, end=165, fill=(0x6B, 0x4A, 0x14, 130), width=max(2, int(W * 0.0045)))
    # 弧线只画在脖子区域：用脖子 mask 裁一下
    lm = Image.new("L", (W, W), 0)
    lm.paste(nm, (0, 0))
    la = lines.split()[3]
    from PIL import ImageChops
    lines.putalpha(ImageChops.multiply(la, lm))
    bird.alpha_composite(lines)

    # 腮红省略，保持头像干净

    scene.alpha_composite(bird)

    # 裁剪到内盘圆
    scene.putalpha(ImageChops.multiply(scene.split()[3], inner_mask))
    img.alpha_composite(scene)

    # 内盘里再加一圈细金线
    ring2 = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d2 = ImageDraw.Draw(ring2)
    r2 = r_inner * 0.955
    d2.ellipse([cx - r2, cy - r2, cx + r2, cy + r2], outline=(240, 192, 64, 120),
               width=max(2, int(W * 0.006)))
    img.alpha_composite(ring2)

    # ---- 右下朱红「杀」印 ----
    if with_seal:
        seal = make_seal(int(W * 0.24))
        rot_paste(img, seal, (W * 0.855, W * 0.855), -6)

    return img.resize((size, size), Image.LANCZOS)


def make_icon(size=1024):
    """应用图标：圆角墨蓝底 + 徽章。"""
    S = 3
    W = size * S
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    bg_box = (W * 0.02, W * 0.02, W * 0.98, W * 0.98)
    bm = rrect_mask((W, W), bg_box, W * 0.21)
    bg = fill_mask(vgrad(W, W, [(0.0, (0x16, 0x21, 0x3E)), (1.0, (0x09, 0x0F, 0x1B))]), bm)
    # 底部径向暖光
    glow = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    for i in range(18):
        rr = W * (0.46 - i * 0.015)
        gd.ellipse([W * 0.5 - rr, W * 0.62 - rr * 0.8, W * 0.5 + rr, W * 0.62 + rr * 0.8],
                   fill=(240, 192, 64, 3))
    glow.putalpha(ImageChops.multiply(glow.split()[3], bm))
    img.alpha_composite(bg)
    img.alpha_composite(glow)
    badge = draw_bird_badge(int(W * 0.90)).resize((int(W * 0.90), int(W * 0.90)), Image.LANCZOS)
    img.alpha_composite(badge, (int(W * 0.05), int(W * 0.05)))
    # 图标细金描边
    od = ImageDraw.Draw(img)
    od.rounded_rectangle([W * 0.02, W * 0.02, W * 0.98, W * 0.98], radius=W * 0.21,
                         outline=(240, 192, 64, 190), width=max(3, int(W * 0.008)))
    return img.resize((size, size), Image.LANCZOS)


def make_wordmark(width=2000, height=800):
    S = 2
    W, H = width * S, height * S
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    title_size = int(W * 0.245)
    # 文字垂直位置
    ty = H * 0.10
    # 阴影
    draw_text_gradient(img, (W * 0.035, ty), "山鸡杀", F_TITLE, title_size, "gold",
                       stroke=int(title_size * 0.018), stroke_color=(9, 8, 6, 255), tracking=W * 0.006,
                       shadow=(int(W * 0.004), int(W * 0.008), int(W * 0.006), 170))
    # 副标题 + 分隔线
    line_y = H * 0.66
    d = ImageDraw.Draw(img)
    line_col = (240, 192, 64, 200)
    d.line([(W * 0.05, line_y), (W * 0.42, line_y)], fill=line_col, width=int(H * 0.008))
    d.line([(W * 0.58, line_y), (W * 0.95, line_y)], fill=line_col, width=int(H * 0.008))
    f_sub = ImageFont.truetype(F_UI, int(H * 0.085))
    d.text((W * 0.5, line_y), "  身份局 · 2V2 · 大乱斗  ", font=f_sub, fill=(234, 234, 234, 245), anchor="mm")
    # 四花色
    f_s = ImageFont.truetype(F_SYM, int(H * 0.08))
    d.text((W * 0.5, H * 0.83), "♠   ♥   ♣   ♦", font=f_s, fill=(240, 192, 64, 230), anchor="mm")
    # 朱红小印「杀」放在标题右上
    seal = make_seal(int(W * 0.13))
    rot_paste(img, seal, (W * 0.84, H * 0.24), -7)
    return img.resize((width, height), Image.LANCZOS)


def make_horizontal(width=2400, height=1040):
    S = 2
    W, H = width * S, height * S
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    # 徽章
    badge_sz = int(H * 0.80)
    badge = draw_bird_badge(badge_sz, with_seal=False)
    img.alpha_composite(badge, (int(H * 0.06), int((H - badge_sz) / 2)))
    # 标题
    title_size = int(H * 0.37)
    tx = H * 0.06 + badge_sz + W * 0.030
    ty = H * 0.17
    tracking = W * 0.004
    draw_text_gradient(img, (tx, ty), "山鸡杀", F_TITLE, title_size, "gold",
                       stroke=int(title_size * 0.018), stroke_color=(9, 8, 6, 255),
                       tracking=tracking,
                       shadow=(int(W * 0.003), int(W * 0.006), int(W * 0.005), 170))
    d = ImageDraw.Draw(img)
    title_w = d.textlength("山鸡杀", font=ImageFont.truetype(F_TITLE, title_size)) + tracking * 2
    cx = tx + title_w / 2
    line_y = H * 0.655
    f_sub = ImageFont.truetype(F_UI, int(H * 0.078))
    sub_text = "身份局 · 2V2 · 大乱斗"
    sub_w = d.textlength(sub_text, font=f_sub)
    d.line([(cx - title_w * 0.47, line_y), (cx - sub_w / 2 - H * 0.035, line_y)],
           fill=(240, 192, 64, 200), width=int(H * 0.006))
    d.line([(cx + sub_w / 2 + H * 0.035, line_y), (cx + title_w * 0.47, line_y)],
           fill=(240, 192, 64, 200), width=int(H * 0.006))
    d.text((cx, line_y), sub_text, font=f_sub, fill=(0xF2, 0xE4, 0xC4, 245), anchor="mm")
    f_s = ImageFont.truetype(F_SYM, int(H * 0.09))
    d.text((cx, H * 0.83), "♠   ♥   ♣   ♦", font=f_s, fill=(240, 192, 64, 225), anchor="mm")
    # 朱红小印
    seal = make_seal(int(H * 0.19))
    rot_paste(img, seal, (tx + title_w + H * 0.09, H * 0.28), -7)
    return img.resize((width, height), Image.LANCZOS)


def make_mono(size=1024):
    """单色版（只保留墨色/金色两色，适合烫金、单色印刷）。"""
    badge = draw_bird_badge(size)
    return badge


def main():
    out = HERE
    badge = draw_bird_badge(1024)
    badge.save(os.path.join(out, "emblem_1024.png"))

    icon = make_icon(1024)
    icon.save(os.path.join(out, "icon_1024.png"))
    for s in (512, 256, 128, 64, 32):
        im = icon
        if s <= 32:
            # 极小尺寸去掉印章，避免红点糊成一团
            im = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
            bm = rrect_mask((1024, 1024), (20, 20, 1004, 1004), 215)
            bm_img = fill_mask(vgrad(1024, 1024, [(0.0, (0x16, 0x21, 0x3E)), (1.0, (0x09, 0x0F, 0x1B))]), bm)
            im.alpha_composite(bm_img)
            b = draw_bird_badge(int(1024 * 0.90), with_seal=False)
            im.alpha_composite(b, (51, 51))
        im.resize((s, s), Image.LANCZOS).save(os.path.join(out, f"icon_{s}.png"))
    icon.save(os.path.join(out, "icon.ico"), sizes=[(256, 256), (128, 128), (64, 64), (48, 48), (32, 32), (16, 16)])

    word = make_wordmark(2000, 800)
    word.save(os.path.join(out, "wordmark_2000.png"))

    horiz = make_horizontal(2400, 1040)
    horiz.save(os.path.join(out, "logo_horizontal_2400.png"))

    print("done")


if __name__ == "__main__":
    main()
