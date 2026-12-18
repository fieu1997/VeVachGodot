#!/usr/bin/env python3
"""Generate a visual demonstration of the free grass color palette painting feature.
Shows various user-chosen colors applied to the base grass texture using the shader formula.
"""
from __future__ import annotations
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
FOLDER = ROOT / "assets" / "terrain"
GRASS_IMG = FOLDER / "grass" / "grass.png"
OUT = FOLDER / "preview" / "grass_color_palette_preview.png"

COLORS = [
    ("Mặc định (#5E8F2E)", (0x5E, 0x8F, 0x2E)),
    ("Đỏ tươi (#E53935)", (0xE5, 0x39, 0x35)),
    ("Cam thu (#E67E22)", (0xE6, 0x7E, 0x22)),
    ("Vàng nắng (#FBC02D)", (0xFB, 0xC0, 0x2D)),
    ("Xanh chanh (#7CB342)", (0x7C, 0xB3, 0x42)),
    ("Rừng rậm (#1B5E20)", (0x1B, 0x5E, 0x20)),
    ("Xanh lam (#0288D1)", (0x02, 0x88, 0xD1)),
    ("Tím ma ảo (#8E24AA)", (0x8E, 0x24, 0xAA)),
    ("Hồng phấn (#EC407A)", (0xEC, 0x40, 0x7A)),
]

def font(size: int):
    for path in ["/system/fonts/Roboto-Regular.ttf", "/system/fonts/NotoSans-Regular.ttf",
                 "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"]:
        if Path(path).exists():
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()

def tint_texture(base_arr: np.ndarray, target_rgb: tuple[int, int, int]) -> Image.Image:
    # Exact GLSL formula:
    # float lum = dot(base_rgb, vec3(0.299, 0.587, 0.114));
    # float factor = clamp((lum - 0.364) * 0.75 + 1.0, 0.0, 2.0);
    # return clamp(target_rgb * factor, 0.0, 1.0);
    lum = np.dot(base_arr, [0.299, 0.587, 0.114])
    factor = np.clip((lum - 0.364) * 0.75 + 1.0, 0.0, 2.0)
    tgt = np.array(target_rgb, dtype=float) / 255.0
    out = np.clip(tgt * factor[:, :, None], 0.0, 1.0)
    return Image.fromarray((out * 255.0).astype(np.uint8))

def main():
    base_img = Image.open(GRASS_IMG).convert("RGB")
    base_arr = np.array(base_img, dtype=float) / 255.0

    cols = 3
    rows = (len(COLORS) + cols - 1) // cols
    tile_w, tile_h = 256, 256
    pad = 20
    header_h = 70
    card_w = tile_w + 16
    card_h = tile_h + 46
    
    total_w = pad + cols * (card_w + pad)
    total_h = header_h + pad + rows * (card_h + pad)

    canvas = Image.new("RGB", (total_w, total_h), (22, 26, 30))
    draw = ImageDraw.Draw(canvas)

    title_font = font(22)
    label_font = font(14)
    sub_font = font(12)

    # Header
    draw.text((pad, 16), "BẢNG MÀU CỎ TỰ DO - TERRAIN ATLAS 2.7.1", fill=(240, 245, 250), font=title_font)
    draw.text((pad, 44), "Mỗi vùng map lưu độc lập màu đã vẽ · Bút nhớ màu cuối cùng · Giữ nguyên chi tiết gân lá", fill=(148, 163, 184), font=sub_font)

    for i, (name, rgb) in enumerate(COLORS):
        c = i % cols
        r = i // cols
        x = pad + c * (card_w + pad)
        y = header_h + pad + r * (card_h + pad)

        # Card bg
        draw.rounded_rectangle((x, y, x + card_w, y + card_h), radius=8, fill=(34, 40, 46), outline=(51, 65, 85), width=1)

        # Tinted tile
        tinted = tint_texture(base_arr, rgb)
        canvas.paste(tinted, (x + 8, y + 8))

        # Color dot + name
        dot_r = 6
        dot_x = x + 16
        dot_y = y + tile_h + 23
        draw.ellipse((dot_x - dot_r, dot_y - dot_r, dot_x + dot_r, dot_y + dot_r), fill=rgb, outline=(255, 255, 255), width=1)
        draw.text((dot_x + 12, dot_y - 8), name, fill=(226, 232, 240), font=label_font)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(OUT)
    print(f"Generated {OUT} ({canvas.width}x{canvas.height})")

if __name__ == "__main__":
    main()
