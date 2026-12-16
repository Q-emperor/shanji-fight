"""把设计给的大厅背景原图（design/bg/source_800x450.jpg）修成游戏用的 1920x1080 webp。

做四件事：
1. 去掉两处斜向水印「图精灵 616PIC.COM」——只在两条水印带内检测比局部中值更亮的笔画，
   扩一圈连描边一起盖掉，再用 TELEA 修补；
2. 右侧石碑面被水印糊到的部分，用同一块碑面上方干净区域的刻字高频细节回填；
3. 放大到 1920x1080，轻度锐化 + 微调对比，让线条更清晰；
4. 四角轻压暗（暗角），画面更聚焦、更舒服。
用法: python tools/process_menu_bg.py
"""
from pathlib import Path
import cv2
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "design" / "bg" / "source_800x450.jpg"
OUT = ROOT / "shanji_godot" / "assets" / "menu_bg.webp"

img = cv2.imdecode(np.fromfile(str(SRC), dtype=np.uint8), cv2.IMREAD_COLOR)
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
out = np.clip(out, 0, 255).astype(np.uint8)

# 放大到 1920x1080（游戏 1280x720 的 1.5 倍，高分屏更清晰）
up = cv2.resize(out, (1920, 1080), interpolation=cv2.INTER_LANCZOS4).astype(np.float32)
# 清晰化：轻度反锐化
blur = cv2.GaussianBlur(up, (0, 0), 1.6)
sharp = up + (up - blur) * 0.45
# 轻微对比
tone = ((sharp / 255.0 - 0.5) * 1.06 + 0.5) * 255.0
# 暗角：四角轻压暗
yy, xx = np.mgrid[0:1080, 0:1920].astype(np.float32)
vx = (xx - 960) / 960.0
vy = (yy - 540) / 540.0
vig = np.clip(1.0 - 0.14 * (vx * vx + vy * vy), 0.82, 1.0)
tone = tone * vig[..., None]
final = np.clip(tone, 0, 255).astype(np.uint8)

rgb = cv2.cvtColor(final, cv2.COLOR_BGR2RGB)
Image.fromarray(rgb).save(OUT, "WEBP", quality=90, method=6)
print("menu_bg.webp", OUT.stat().st_size, "bytes", final.shape)
