#!/usr/bin/env python3
"""Extract the terrain materials hidden inside a terrain bundle into assets/terrain/.

The bundle (default demo/demo-map.zip) stores grass/ground/wall/water art as
packed atlases and as the first 512 raw RGBA rows of tops.rgba. This tool writes
one visible PNG per material plus terrain_catalog.json, then re-composes the
atlases from those PNGs and verifies they match the bundle pixel for pixel.

    python tools/extract_terrain_textures.py            # extract + verify
    python tools/extract_terrain_textures.py --verify   # only verify existing folder
    python tools/extract_terrain_textures.py --force    # overwrite existing PNGs
"""
from __future__ import annotations

import argparse
import io
import json
import sys
import unicodedata
import zipfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "terrain"
FILL = (0, 0, 0, 255)
TILE, PITCH = 96, 98

GRASS_NAMES = ["Cỏ xanh gốc", "Cỏ đậm", "Cỏ khô", "Cỏ chanh sáng", "Cỏ xanh sáng", "Cỏ xanh non",
               "Cỏ xanh rêu", "Cỏ xanh rừng", "Cỏ xanh tối"]
GRASS_ORDER = [4, 5, 6, 1, 7, 8, 2, 9, 3]
LAND_NAMES = ["Đất đường gốc", "Cát vàng hạt", "Cát vàng nhẹ", "Cát be", "Cát vàng mịn", "Đất vàng nâu",
              "Đất cam", "Đất nâu sáng", "Đất nâu", "Đất nâu đỏ", "Đất nâu đậm", "Đá lát kem", "Đá lát sáng",
              "Đá lát vàng", "Đá lát xám", "Đá lát nâu", "Đá cuội", "Đá lát lớn", "Gạch đá", "Đá xám tối",
              "Đá nâu tối"]
WALLS = [("Đá xám", "rock-gray.png"), ("Đá nâu", "rock-warm.png"), ("Gạch xám", "brick.png")]
WATER_NAMES = ["Hồ", "Hồ gợn", "Sông", "Sông gợn", "Biển", "Hồ ngọc", "Suối trong", "Sông phù sa", "Hồ băng",
               "Biển sâu", "Đầm lầy", "Ghềnh trắng"]
WATER_BASE = [1, 2, 3, 4, 5, 1, 3, 4, 2, 5, 1, 4]
WATER_COLORS = ["4babb8", "55b7bf", "42a5c0", "61bacb", "22bfd0", "369e82", "81d4db", "a58c60", "9ac9e0",
                "286491", "667b45", "a8d7db"]
WATER_SPEED = [1.0, 1.0, 1.0, 1.0, 1.0, 0.65, 1.55, 0.8, 0.4, 0.75, 0.35, 1.9]
BANK_NAMES = ["Đất gốc", "Đất sẫm", "Cát vàng", "Đá xám", "Đá nâu", "Gạch xám", "Gạch đỏ", "Đá rêu",
              "Bãi cát mềm", "Đá viên", "Gạch nâu", "Gạch đỏ nung"]
# water-packed.png is a 8x12 grid of 96 px cells; split by function (rows).
WATER_PARTS = [("shore_bank", "water/shore-bank.png", 0, 2), ("shore_sea", "water/shore-sea.png", 2, 2),
               ("shore_field", "water/shore-field.png", 4, 2), ("waves", "water/waves.png", 6, 6)]


def slug(text: str) -> str:
    text = text.replace("đ", "d").replace("Đ", "D")
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode().lower()
    return "-".join("".join(c if c.isalnum() else " " for c in text).split())


def catalog() -> dict:
    return {
        "format": "terrain-atlas-materials", "version": 1,
        "note": "Mỗi chất liệu là một PNG. Sửa ảnh/tên ở đây; giữ đúng kích thước. Xem README.md.",
        "grass": {
            "texture": "grass/grass.png", "edge": "grass/edge.png", "shadow": "grass/edge-shadow.png",
            "tints": [{"id": i, "name": GRASS_NAMES[i - 1]} for i in GRASS_ORDER],
        },
        "ground": [{"id": i, "name": n, "file": f"ground/{i:02d}-{slug(n)}.png"} for i, n in enumerate(LAND_NAMES)],
        "ground_special": {"sand": "ground/special/cat-256.png", "brick_top": "ground/special/gach-mat-tren-256.png"},
        "wall": [{"id": i + 1, "name": n, "file": f"wall/{i + 1}-{slug(n)}.png"} for i, (n, _) in enumerate(WALLS)],
        "water": {
            "atlas": {key: path for key, path, _, _ in WATER_PARTS},
            "styles": [{"id": i + 1, "name": WATER_NAMES[i], "base": WATER_BASE[i], "color": WATER_COLORS[i],
                        "speed": WATER_SPEED[i]} for i in range(len(WATER_NAMES))],
        },
        "bank": [{"id": i, "name": n} for i, n in enumerate(BANK_NAMES)],
    }


def read_bundle(path: Path):
    zf = zipfile.ZipFile(path)
    manifest = json.loads(zf.read("terrain_map/manifest.json"))
    png = {n: Image.open(io.BytesIO(zf.read("terrain_map/" + n))) for n in
           ["grass-source-atlas.png", "rock-gray.png", "rock-warm.png", "brick.png", "water-packed.png"]}
    width = manifest["textures"]["tops"]["width"]
    raw = zf.read("terrain_map/tops.rgba")[: 512 * width * 4]
    header = Image.frombytes("RGBA", (width, 512), raw).crop((0, 0, 1024, 512))
    return png, header


def tile_origin(tile: int) -> tuple[int, int]:
    return ((tile - 1) % 5) * PITCH, ((tile - 1) // 5) * PITCH


def padded(tile: Image.Image) -> Image.Image:
    """96x96 tile -> 98x98 with a 1 px wrap-around gutter (same as the native bake)."""
    out = Image.new("RGBA", (PITCH, PITCH))
    out.paste(tile, (1, 1))
    out.paste(tile.crop((TILE - 1, 0, TILE, TILE)), (0, 1))
    out.paste(tile.crop((0, 0, 1, TILE)), (PITCH - 1, 1))
    out.paste(out.crop((0, TILE, PITCH, TILE + 1)), (0, 0))
    out.paste(out.crop((0, 1, PITCH, 2)), (0, PITCH - 1))
    return out


def extract(bundle: Path, force: bool) -> None:
    png, header = read_bundle(bundle)
    cat = catalog()
    grass = png["grass-source-atlas.png"].convert("RGBA")
    water = png["water-packed.png"].convert("RGBA")
    files = {
        cat["grass"]["texture"]: grass.crop((0, 0, 256, 256)),
        cat["grass"]["edge"]: grass.crop((0, 256, 1024, 512)),
        cat["grass"]["shadow"]: grass.crop((0, 512, 1024, 640)),
        cat["ground"][0]["file"]: grass.crop((256, 0, 384, 128)),
        cat["ground_special"]["sand"]: header.crop((512, 0, 768, 256)),
        cat["ground_special"]["brick_top"]: header.crop((768, 0, 1024, 256)),
    }
    for entry in cat["ground"][1:]:
        x, y = tile_origin(entry["id"])
        files[entry["file"]] = header.crop((x + 1, y + 1, x + 1 + TILE, y + 1 + TILE))
    for entry, (_, source) in zip(cat["wall"], WALLS):
        files[entry["file"]] = png[source]
    for _, path, row, rows in WATER_PARTS:
        files[path] = water.crop((0, row * 96, 768, (row + rows) * 96))
    for rel, image in files.items():
        target = OUT / rel
        if target.exists() and not force:
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        image.save(target, optimize=True)
    target = OUT / "terrain_catalog.json"
    if force or not target.exists():
        target.write_text(json.dumps(cat, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Đã ghi {len(files)} PNG + terrain_catalog.json vào {OUT.relative_to(ROOT)}")


def compose(cat: dict) -> tuple[dict, Image.Image]:
    def img(rel: str) -> Image.Image:
        return Image.open(OUT / rel).convert("RGBA")

    grass = Image.new("RGBA", (1024, 1024), FILL)
    grass.paste(img(cat["grass"]["texture"]), (0, 0))
    grass.paste(img(cat["ground"][0]["file"]), (256, 0))
    grass.paste(img(cat["grass"]["edge"]), (0, 256))
    grass.paste(img(cat["grass"]["shadow"]), (0, 512))
    header = Image.new("RGBA", (1024, 512), FILL)
    for entry in cat["ground"][1:]:
        header.paste(padded(img(entry["file"])), tile_origin(entry["id"]))
    header.paste(img(cat["ground_special"]["sand"]), (512, 0))
    header.paste(img(cat["ground_special"]["brick_top"]), (768, 0))
    water = Image.new("RGBA", (768, 1152), FILL)
    for key, _, row, _ in WATER_PARTS:
        water.paste(img(cat["water"]["atlas"][key]), (0, row * 96))
    walls = {source: img(entry["file"]) for entry, (_, source) in zip(cat["wall"], WALLS)}
    return {"grass-source-atlas.png": grass, "water-packed.png": water, **walls}, header


def verify(bundle: Path) -> bool:
    cat = json.loads((OUT / "terrain_catalog.json").read_text(encoding="utf-8"))
    png, header = read_bundle(bundle)
    built, built_header = compose(cat)
    ok = True
    for name, image in built.items():
        same = image.tobytes() == png[name].convert("RGBA").tobytes()
        ok &= same
        print(("OK  " if same else "SAI ") + name)
    same = built_header.tobytes() == header.tobytes()
    ok &= same
    print(("OK  " if same else "SAI ") + "tops.rgba header 1024x512 (20 ô đất + 2 ô đặc biệt)")
    return ok


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--bundle", type=Path, default=ROOT / "demo" / "demo-map.zip")
    parser.add_argument("--verify", action="store_true", help="chỉ kiểm tra ghép ngược")
    parser.add_argument("--force", action="store_true", help="ghi đè PNG/catalog đã có")
    args = parser.parse_args()
    if not args.verify:
        extract(args.bundle, args.force)
    if not verify(args.bundle):
        print("Ghép ngược KHÔNG khớp atlas gốc", file=sys.stderr)
        return 1
    print("Ghép ngược khớp từng pixel với", args.bundle.relative_to(ROOT) if args.bundle.is_relative_to(ROOT) else args.bundle)
    return 0


if __name__ == "__main__":
    sys.exit(main())
