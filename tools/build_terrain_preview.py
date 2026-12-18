#!/usr/bin/env python3
"""Render assets/terrain/preview/terrain_overview.png: every terrain material with its id and name.

Run again after adding/renaming materials in assets/terrain/terrain_catalog.json:
    python tools/build_terrain_preview.py
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
FOLDER = ROOT / "assets" / "terrain"
OUT = FOLDER / "preview" / "terrain_overview.png"
BG, PANEL, TEXT, DIM = (22, 26, 30), (34, 40, 46), (236, 240, 232), (150, 160, 150)
CELL, THUMB, COLS = 168, 128, 7
# Same affine tints as terrain.gdshader grassPalette() (ids 1..9) so the preview shows real colours.
GRASS_TINTS = {4: ((.85, .85, .85), (70, 65, 35)), 5: ((.96, .96, .96), (35, 40, 15)), 6: ((1, 1.05, 1), (8, 18, 5)),
               7: ((.82, .82, .82), (5, 5, 3)), 8: ((.62, .70, .62), (0, 0, 4)), 9: ((.32, .43, .40), (2, 4, 5))}


def font(size: int):
    for path in ["/system/fonts/Roboto-Regular.ttf", "/system/fonts/NotoSans-Regular.ttf",
                 "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"]:
        if Path(path).exists():
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def tint(image: Image.Image, tint_id: int) -> Image.Image:
    rgb = image.convert("RGB")
    if tint_id == 1:
        return rgb
    px = rgb.load()
    for y in range(rgb.height):
        for x in range(rgb.width):
            r, g, b = (c / 255 for c in px[x, y])
            if tint_id in GRASS_TINTS:
                (sr, sg, sb), (orr, og, ob) = GRASS_TINTS[tint_id]
                out = (r * sr + orr / 255, g * sg + og / 255, b * sb + ob / 255)
            else:
                lum = .299 * r + .587 * g + .114 * b
                if tint_id == 2:
                    a = (r * .52, g * .70, b * .66)
                    out = tuple(a[i] * .7 + (.18, .38, .17)[i] * lum * .3 for i in range(3))
                else:
                    out = tuple(c * (.55 + lum * .7) for c in (.70, .53, .24))
            px[x, y] = tuple(max(0, min(255, round(c * 255))) for c in out)
    return rgb


def thumb(image: Image.Image) -> Image.Image:
    image = image.convert("RGBA")
    scale = min(THUMB / image.width, THUMB / image.height)
    return image.resize((max(1, round(image.width * scale)), max(1, round(image.height * scale))), Image.NEAREST)


def section(title: str, items: list[tuple[str, Image.Image]], heading, label) -> Image.Image:
    rows = (len(items) + COLS - 1) // COLS
    sheet = Image.new("RGB", (COLS * CELL + 24, 54 + rows * (CELL + 8)), BG)
    draw = ImageDraw.Draw(sheet)
    draw.text((14, 12), title, fill=TEXT, font=heading)
    for i, (caption, image) in enumerate(items):
        x, y = 12 + (i % COLS) * CELL, 50 + (i // COLS) * (CELL + 8)
        draw.rounded_rectangle((x, y, x + CELL - 8, y + CELL), 8, fill=PANEL)
        t = thumb(image)
        sheet.paste(t, (x + (CELL - 8 - t.width) // 2, y + 6 + (THUMB - t.height) // 2), t)
        draw.text((x + 6, y + THUMB + 10), caption, fill=TEXT, font=label)
    return sheet


def main() -> int:
    cat = json.loads((FOLDER / "terrain_catalog.json").read_text(encoding="utf-8"))
    load = lambda rel: Image.open(FOLDER / rel)
    heading, label = font(24), font(14)
    grass = load(cat["grass"]["texture"])
    sections = [
        section("Cỏ — 1 texture gốc, 9 màu do shader (grass/)", [(f"{t['id']} · {t['name']}", tint(grass, t["id"])) for t in cat["grass"]["tints"]], heading, label),
        section("Đất / gạch nền — 21 loại (ground/)", [(f"{g['id']:02d} · {g['name']}", load(g["file"])) for g in cat["ground"]], heading, label),
        section("Thân vách — 3 loại (wall/)", [(f"{w['id']} · {w['name']}", load(w["file"])) for w in cat["wall"]], heading, label),
    ]
    water_items = []
    for s in cat["water"]["styles"]:
        swatch = Image.new("RGBA", (96, 96), "#" + s["color"])
        water_items.append((f"{s['id']} · {s['name']} ×{s.get('speed', 1)}", swatch))
    sections.append(section("Kiểu nước — thêm được tới 32 trong terrain_catalog.json", water_items, heading, label))
    parts = [(key, load(rel)) for key, rel in cat["water"]["atlas"].items()]
    sections.append(section("Atlas nước (water/) — shore_field là dữ liệu, không vẽ tay", parts, heading, label))
    width = max(s.width for s in sections)
    out = Image.new("RGB", (width, sum(s.height for s in sections)), BG)
    y = 0
    for s in sections:
        out.paste(s, (0, y))
        y += s.height
    OUT.parent.mkdir(parents=True, exist_ok=True)
    out.save(OUT, optimize=True)
    print("Đã ghi", OUT.relative_to(ROOT), out.size)
    return 0


if __name__ == "__main__":
    sys.exit(main())
