"""把设计给的大厅背景原图（design/bg/source_800x450.jpg）修成游戏用的 1920x1080 素材。

做五件事：
1. 去掉两处斜向水印「图精灵 616PIC.COM」（同旧流程：只在两条水印带内检测亮笔画，
   扩一圈连描边一起盖掉，TELEA 修补；右侧碑面用碑面上方的高频刻字细节回填）；
2. 把画面里悬浮的石碑方块从背景里切成独立 PNG（带透明通道、羽化边），
   存到 shanji_godot/assets/bg_blocks/，并写 blocks.json 记录每块在 1920x1080 图上的位置和浮动参数；
3. 把原方块区域从底图里修掉（inpaint 补成天空/雾/地面），
   底图存 shanji_godot/assets/menu_bg.webp，游戏里由背景层 + 方块层叠着画；
4. 统一放大到 1920x1080、反锐化、微调对比、四角暗角；
5. 另存一张 design/bg/preview_blocks.png（洋红底）方便检查抠图边缘。
用法: python tools/process_menu_bg.py
"""
import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "design" / "bg" / "source_800x450.jpg"
OUT_BG = ROOT / "shanji_godot" / "assets" / "menu_bg.webp"
OUT_BLOCKS = ROOT / "shanji_godot" / "assets" / "bg_blocks"
PREVIEW = ROOT / "design" / "bg" / "preview_blocks.png"
SCALE = 2.4  # 800x450 -> 1920x1080

# 悬浮方块的多边形轮廓（800x450 坐标），与设计稿上的浮雕石碑对齐
# 每条都带：浮动振幅（1920x1080 像素）、周期（秒）、相位；右上/右下同频同相一起动，接缝不会裂开
BLOCKS = {
    "left_tablet": {
        "poly": [(191, 241), (204, 239), (232, 262), (232, 282), (206, 283), (189, 271)],
        "amp": 6.0, "period": 5.4, "phase": 0.6,
    },
    "center_stack": {
        "poly": [(384, 220), (401, 186), (440, 187), (466, 252), (466, 266), (456, 318),
                 (433, 334), (402, 330), (389, 291), (381, 284), (385, 266)],
        "amp": 9.0, "period": 6.2, "phase": 2.2,
    },
    "far_a": {
        "poly": [(284, 282), (285, 262), (288, 252), (296, 250), (300, 258), (302, 280)],
        "amp": 3.0, "period": 6.8, "phase": 1.4,
    },
    "far_b": {
        "poly": [(336, 260), (337, 251), (341, 248), (345, 251), (346, 260)],
        "amp": 2.2, "period": 7.2, "phase": 3.4,
    },
    "right_upper": {
        "poly": [(521, 86), (603, 12), (760, 160), (735, 185), (622, 197), (555, 252)],
        "amp": 11.0, "period": 7.0, "phase": 0.0,
    },
    "right_lower": {
        "poly": [(575, 276), (650, 205), (700, 192), (777, 197), (795, 388),
                 (720, 390), (660, 382), (590, 340), (563, 302)],
        "amp": 13.0, "period": 7.0, "phase": 0.0,
    },
}
# 右上/右下要一起动：取同一个振幅（较稳妥，接缝不会错位）
SYNC_AMP = min(BLOCKS["right_upper"]["amp"], BLOCKS["right_lower"]["amp"])
BLOCKS["right_upper"]["amp"] = SYNC_AMP
BLOCKS["right_lower"]["amp"] = SYNC_AMP


def clean_watermarks(img: np.ndarray) -> np.ndarray:
    h, w = img.shape[:2]
    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY).astype(np.float32)
    med = cv2.medianBlur(gray.astype(np.uint8), 15).astype(np.float32)
    diff = gray - med

    # 两处水印的紧贴四边形（800x450 坐标）
    bands = [
        np.array([[40, 228], [55, 130], [345, 95], [368, 180]], np.int32),
        np.array([[433, 228], [445, 148], [727, 105], [745, 180]], np.int32),
    ]
    band = np.zeros((h, w), np.uint8)
    for poly in bands:
        cv2.fillPoly(band, [poly], 255)
    mask = ((diff > 4.0) & (band > 0)).astype(np.uint8) * 255
    mask = cv2.dilate(mask, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7)), iterations=1)
    n, lab, stats, _ = cv2.connectedComponentsWithStats(mask, 8)
    cm = np.zeros_like(mask)
    for i in range(1, n):
        if stats[i, cv2.CC_STAT_AREA] >= 8:
            cm[lab == i] = 255
    mask = cm
    clean = cv2.inpaint(img, mask, 5, cv2.INPAINT_TELEA)

    # 右侧石碑面：把上方干净的刻字高频细节沿碑面方向挪下来补回去
    slab = np.zeros((h, w), np.uint8)
    cv2.fillPoly(slab, [np.array([[534, 54], [660, 84], [621, 250], [507, 205]], np.int32)], 255)
    sel = ((mask > 0) & (slab > 0)).astype(np.float32)
    sel = cv2.GaussianBlur(sel, (0, 0), 1.5)
    sel = np.clip(sel, 0, 1)
    hp = gray - cv2.GaussianBlur(gray, (0, 0), 2.5)
    hp = cv2.GaussianBlur(hp, (0, 0), 0.6)
    shift = np.float32([[1, 0, -8], [0, 1, 58]])
    shifted = cv2.warpAffine(hp, shift, (w, h), borderMode=cv2.BORDER_REFLECT)
    out = clean.astype(np.float32) + shifted[..., None] * sel[..., None] * 1.4
    return np.clip(out, 0, 255).astype(np.uint8)


def polish(up: np.ndarray) -> np.ndarray:
    """1920x1080 统一后期：反锐化、微调对比、四角暗角。"""
    up = up.astype(np.float32)
    blur = cv2.GaussianBlur(up, (0, 0), 1.6)
    sharp = up + (up - blur) * 0.45
    tone = ((sharp / 255.0 - 0.5) * 1.06 + 0.5) * 255.0
    yy, xx = np.mgrid[0:1080, 0:1920].astype(np.float32)
    vx = (xx - 960) / 960.0
    vy = (yy - 540) / 540.0
    vig = np.clip(1.0 - 0.14 * (vx * vx + vy * vy), 0.82, 1.0)
    tone = tone * vig[..., None]
    return np.clip(tone, 0, 255).astype(np.uint8)


def scale_poly(poly):
    return [(int(round(x * SCALE)), int(round(y * SCALE))) for x, y in poly]


def alpha_mask(poly_1920, w=1920, h=1080) -> np.ndarray:
    """2 倍超采样画多边形，缩小 + 外扩一圈 + 轻羽化。

    外扩比底图挖洞略大一点点，静止时方块正好盖住补洞边，不会露出一圈修补色；
    上下浮动时露出来的是底图的修补区域。
    """
    ss = 2
    m = np.zeros((h * ss, w * ss), np.uint8)
    cv2.fillPoly(m, [np.array([(x * ss, y * ss) for x, y in poly_1920], np.int32)], 255)
    m = cv2.resize(m, (w, h), interpolation=cv2.INTER_AREA)
    m = cv2.dilate(m, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (11, 11)), iterations=1)
    m = cv2.GaussianBlur(m, (0, 0), 1.2).astype(np.float32) / 255.0
    return np.clip(m, 0, 1)


def main() -> None:
    img = cv2.imdecode(np.fromfile(str(SRC), dtype=np.uint8), cv2.IMREAD_COLOR)
    h, w = img.shape[:2]

    cleaned = clean_watermarks(img)  # 800x450，带方块、无水印

    # ---- 带方块的 1920x1080（用于切方块） ----
    full_up = polish(cv2.resize(cleaned, (1920, 1080), interpolation=cv2.INTER_LANCZOS4))

    # ---- 底图：把方块区域从 800 图里修掉，再放大 ----
    block_mask = np.zeros((h, w), np.uint8)
    for info in BLOCKS.values():
        poly = np.array(info["poly"], np.int32)
        cv2.fillPoly(block_mask, [poly], 255)
    # 外扩 2px（比素材羽化边略小），避免方块浮动时露出原图边的残影
    block_mask = cv2.dilate(block_mask, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5)), iterations=1)
    base = cv2.inpaint(cleaned, block_mask, 6, cv2.INPAINT_TELEA)
    base_up = polish(cv2.resize(base, (1920, 1080), interpolation=cv2.INTER_LANCZOS4))

    rgb = cv2.cvtColor(base_up, cv2.COLOR_BGR2RGB)
    Image.fromarray(rgb).save(OUT_BG, "WEBP", quality=90, method=6)

    # ---- 切方块 ----
    OUT_BLOCKS.mkdir(parents=True, exist_ok=True)
    meta = []
    sheet = []
    for name, info in BLOCKS.items():
        poly = scale_poly(info["poly"])
        a = alpha_mask(poly)
        ys, xs = np.where(a > 0.02)
        if len(xs) == 0:
            raise SystemExit(f"空多边形: {name}")
        pad = 4
        x0, x1 = max(0, xs.min() - pad), min(1919, xs.max() + pad + 1)
        y0, y1 = max(0, ys.min() - pad), min(1079, ys.max() + pad + 1)
        bgr = full_up[y0:y1, x0:x1]
        alpha = (a[y0:y1, x0:x1] * 255).astype(np.uint8)
        rgba = np.dstack([cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB), alpha])
        fname = f"{name}.png"
        Image.fromarray(rgba, "RGBA").save(OUT_BLOCKS / fname)
        meta.append({
            "name": name, "file": fname,
            "x": int(x0), "y": int(y0), "w": int(x1 - x0), "h": int(y1 - y0),
            "amp": float(info["amp"]), "period": float(info["period"]), "phase": float(info["phase"]),
        })
        # 预览：缩小后统一拼到洋红底上检查边缘
        spr = Image.fromarray(rgba, "RGBA")
        th = 260
        tw = max(1, int(spr.width * th / spr.height))
        sheet.append(spr.resize((tw, th), Image.LANCZOS))

    # 拼预览图：上排是抠出来的方块（洋红底），下排是去掉方块后的底图
    sheet_w = sum(s.width + 14 for s in sheet) + 14
    preview_w = max(980, sheet_w)
    preview = Image.new("RGB", (preview_w, 320 + 550), (255, 0, 255))
    sheet_x = 10
    for spr_s in sheet:
        preview.paste(spr_s, (sheet_x, 10), spr_s)
        sheet_x += spr_s.width + 14
    base_s = Image.fromarray(cv2.cvtColor(base_up, cv2.COLOR_BGR2RGB)).resize((960, 540), Image.LANCZOS)
    preview.paste(base_s, (10, 320))
    preview.save(PREVIEW)

    (OUT_BLOCKS / "blocks.json").write_text(json.dumps({"scale": SCALE, "blocks": meta}, ensure_ascii=False, indent=1), encoding="utf-8")
    print("menu_bg.webp", OUT_BG.stat().st_size, "bytes", base_up.shape)
    for m in meta:
        print(" ", m["name"], (m["w"], m["h"]), "@", (m["x"], m["y"]), "amp", m["amp"])


if __name__ == "__main__":
    main()
