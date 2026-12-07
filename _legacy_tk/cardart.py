"""卡牌与桌面图像的离线渲染：全部用 PIL 画出来，不依赖外部素材。"""

import os
import sys

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

SCALE = 3
CARD_W = 78
CARD_H = 110


def _get_base_dir():
    """获取资源基础目录，兼容开发环境和 PyInstaller 打包。"""
    if getattr(sys, 'frozen', False):
        return sys._MEIPASS
    return os.path.dirname(os.path.abspath(__file__))


_ASSET_DIR = os.path.join(_get_base_dir(), "assets")

TYPE_THEME = {
    "基本": {"border": "#2f6fa8", "bg": ("#fdf8ec", "#e8eef7"), "badge": "基", "accent": "#1d4f7c"},
    "锦囊": {"border": "#8e44ad", "bg": ("#fdf3fb", "#efe2f7"), "badge": "锦", "accent": "#6a2c86"},
    "装备": {"border": "#8a6d1f", "bg": ("#fbf6e6", "#eee2c4"), "badge": "装", "accent": "#6b5312"},
}
FALLBACK_THEME = {"border": "#555555", "bg": ("#f4f4f4", "#dcdcdc"), "badge": "牌", "accent": "#333333"}

SUIT_SYMBOL = {"黑桃": "\u2660", "红桃": "\u2665", "梅花": "\u2663", "方块": "\u2666"}
SUIT_RGB = {"red": (196, 30, 45), "black": (28, 28, 34)}

_FONT_CANDIDATES = [
    "C:/Windows/Fonts/STKAITI.TTF",
    "C:/Windows/Fonts/FZSTK.TTF",
    "C:/Windows/Fonts/simhei.ttf",
    "C:/Windows/Fonts/msyhbd.ttc",
]
_UI_FONT_CANDIDATES = [
    "C:/Windows/Fonts/msyhbd.ttc",
    "C:/Windows/Fonts/simhei.ttf",
    "C:/Windows/Fonts/STKAITI.TTF",
]
_SYMB_FONT_CANDIDATES = [
    "C:/Windows/Fonts/seguisym.ttf",
    "C:/Windows/Fonts/seguiemj.ttf",
    "C:/Windows/Fonts/arial.ttf",
    "C:/Windows/Fonts/msyhbd.ttc",
]

_font_cache: dict[tuple, ImageFont.FreeTypeFont] = {}


def _pick(candidates):
    for path in candidates:
        if os.path.exists(path):
            return path
    return None


def _font(kind: str, size: int) -> ImageFont.ImageFont:
    key = (kind, size)
    if key in _font_cache:
        return _font_cache[key]
    candidates = {"call": _FONT_CANDIDATES, "ui": _UI_FONT_CANDIDATES,
                  "symb": _SYMB_FONT_CANDIDATES}[kind]
    path = _pick(candidates)
    font = ImageFont.truetype(path, size) if path else ImageFont.load_default()
    _font_cache[key] = font
    return font


def _hex(rgb: str):
    return tuple(int(rgb.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4))


def _vertical_gradient(size, top_hex, bottom_hex):
    w, h = size
    top, bottom = _hex(top_hex), _hex(bottom_hex)
    img = Image.new("RGB", (w, h), top)
    px = img.load()
    for y in range(h):
        t = y / max(1, h - 1)
        r = int(top[0] + (bottom[0] - top[0]) * t)
        g = int(top[1] + (bottom[1] - top[1]) * t)
        b = int(top[2] + (bottom[2] - top[2]) * t)
        for x in range(w):
            px[x, y] = (r, g, b)
    return img


def _rounded_mask(size, radius):
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size[0] - 1, size[1] - 1], radius, fill=255)
    return mask


def _draw_name(draw, name, cx, cy, accent, max_w, max_h):
    """牌名：短名横排大字，长名竖排。"""
    n = len(name)
    if n <= 2:
        size = int(max_h * 0.42)
        font = _font("call", size)
        while size > 12 and draw.textlength(name, font=font) > max_w:
            size -= 2
            font = _font("call", size)
        w = draw.textlength(name, font=font)
        draw.text((cx - w / 2, cy - size * 0.62), name, font=font, fill=accent)
        return

    size = int(max_h * 0.30)
    font = _font("call", size)
    while size > 10 and size * 1.18 * n > max_h:
        size -= 2
        font = _font("call", size)
    step = size * 1.16
    total = step * (n - 1)
    y = cy - total / 2
    for ch in name:
        w = draw.textlength(ch, font=font)
        draw.text((cx - w / 2, y - size * 0.6), ch, font=font, fill=accent)
        y += step


def render_card_face(card: dict, selected: bool = False) -> Image.Image:
    """返回 CARD_W x CARD_H 的 RGBA 牌面。"""
    W, H = CARD_W * SCALE, CARD_H * SCALE
    theme = TYPE_THEME.get(card.get("card_type", ""), FALLBACK_THEME)
    suit_color = SUIT_RGB.get(card.get("suit_color", "black"), SUIT_RGB["black"])

    base = _vertical_gradient((W, H), theme["bg"][0], theme["bg"][1]).convert("RGBA")
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    img.paste(base, (0, 0), _rounded_mask((W, H), 9 * SCALE))
    draw = ImageDraw.Draw(img)

    # 中央大号花色水印
    sym = SUIT_SYMBOL.get(card.get("suit", ""), "")
    if sym:
        wm = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(wm).text(
            (W / 2, H * 0.52), sym, font=_font("symb", int(H * 0.52)),
            fill=suit_color + (34,), anchor="mm")
        img = Image.alpha_composite(img, wm)
        draw = ImageDraw.Draw(img)

    # 边框
    bw = 3 * SCALE
    border_col = _hex("#f0c040") if selected else _hex(theme["border"])
    draw.rounded_rectangle([bw // 2, bw // 2, W - bw // 2, H - bw // 2],
                           9 * SCALE, outline=border_col + (255,), width=bw)
    inner = 7 * SCALE
    draw.rounded_rectangle([inner, inner, W - inner, H - inner],
                           7 * SCALE, outline=_hex(theme["accent"]) + (70,), width=SCALE)

    # 左上角花色点数
    corner_font = _font("symb", int(H * 0.115))
    num_font = _font("ui", int(H * 0.10))
    num = str(card.get("number", ""))
    draw.text((inner + 5 * SCALE, inner + 3 * SCALE), sym, font=corner_font, fill=suit_color + (255,))
    draw.text((inner + 5 * SCALE, inner + 3 * SCALE + H * 0.115), num,
              font=num_font, fill=suit_color + (255,))

    # 右上角类型标记
    badge_font = _font("ui", int(H * 0.085))
    badge = theme["badge"]
    bx = draw.textlength(badge, font=badge_font)
    draw.rounded_rectangle([W - inner - bx - 9 * SCALE, inner + 4 * SCALE,
                            W - inner - 3 * SCALE, inner + 4 * SCALE + H * 0.115],
                           3 * SCALE, fill=_hex(theme["border"]) + (225,))
    draw.text((W - inner - bx / 2 - 6 * SCALE, inner + 4 * SCALE + H * 0.0575),
              badge, font=badge_font, fill=(255, 255, 255, 255), anchor="mm")

    # 牌名
    _draw_name(draw, card.get("name", ""), W / 2, H * 0.52,
               _hex(theme["accent"]), W - 26 * SCALE, H - 52 * SCALE)

    # 底部信息
    foot = []
    rng = card.get("attack_range", 0)
    if rng:
        foot.append(f"范围 {rng}")
    kind = card.get("kind", "")
    if kind and kind != card.get("name", ""):
        foot.append(kind)
    if foot:
        foot_font = _font("ui", int(H * 0.068))
        text = " · ".join(foot)
        tw = draw.textlength(text, font=foot_font)
        draw.text(((W - tw) / 2, H - inner - H * 0.085), text,
                  font=foot_font, fill=_hex(theme["accent"]) + (200,))

    if selected:
        glow = img.filter(ImageFilter.GaussianBlur(2 * SCALE))
        glow = ImageEnhance.Brightness(glow).enhance(1.25)
        out = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        out = Image.alpha_composite(glow, img)
        img = out

    return img.resize((CARD_W, CARD_H), Image.LANCZOS)


_back_cache: dict[tuple, Image.Image] = {}


def render_card_back(w: int = CARD_W, h: int = CARD_H) -> Image.Image:
    key = (w, h)
    if key in _back_cache:
        return _back_cache[key]
    path = os.path.join(_ASSET_DIR, "card_back.png")
    if os.path.exists(path):
        try:
            img = Image.open(path).convert("RGB").resize((w, h), Image.LANCZOS)
            rgba = img.convert("RGBA")
            rgba.putalpha(_rounded_mask((w, h), max(4, w // 12)))
            _back_cache[key] = rgba
            return rgba
        except Exception:
            pass
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw.rounded_rectangle([0, 0, w - 1, h - 1], max(4, w // 12), fill=(120, 26, 34, 255),
                           outline=(240, 192, 64, 255), width=2)
    draw.ellipse([w * 0.28, h * 0.32, w * 0.72, h * 0.68], outline=(240, 192, 64, 200), width=2)
    _back_cache[key] = img
    return img


_table_cache: dict[tuple, Image.Image] = {}


def render_table_bg(w: int, h: int) -> Image.Image | None:
    """桌面背景图；素材缺失时返回 None。"""
    key = (w, h)
    if key in _table_cache:
        return _table_cache[key]
    path = os.path.join(_ASSET_DIR, "table_bg.png")
    if not os.path.exists(path):
        return None
    try:
        img = Image.open(path).convert("RGB")
        iw, ih = img.size
        scale = max(w / iw, h / ih)
        nw, nh = int(iw * scale), int(ih * scale)
        img = img.resize((nw, nh), Image.LANCZOS)
        left, top = (nw - w) // 2, (nh - h) // 2
        img = img.crop((left, top, left + w, top + h))
        img = ImageEnhance.Brightness(img).enhance(0.52)
        img = ImageEnhance.Color(img).enhance(0.72)
        _table_cache[key] = img
        return img
    except Exception:
        return None
