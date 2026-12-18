#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Terrain Atlas 4.0 — Native GLSL-Synced Reference-to-Godot Map Builder (VeVachGodot)
Automatically:
1. Extracts 26 clean coastal sprites (icons 41..66 + hand-drawn stone stairs 5) into assets/catalog.json.
2. Learns shoreline, 2D beach sand clearings, rounded-corner roads, cliffs, multi-tier hills, and per-node grassColor,
   saving learned tiles directly into assets/terrain/ground/17..20.png so Godot 4's live_terrain.gd & Java BakeVillageMap
   share 100% identical runtime materials.
3. Bakes genuine Godot 3D bundle (terrain.zip + layout.json + coastal_altar.atlasmap) via Java Native Core.
4. Renders preview.png using VeVachGodot's actual grass-source-atlas.png botanical grass-blade edges (y=256..384),
   contact shadows (y=512..640), meadow tufts (y=384..512), 3D Voronoi cliff facets, and lacy ocean surf shaders (0% AI map image).
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import io
import json
import math
import os
import random
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from scipy import ndimage
from ribbon_wave_mapper import HandPaintedWaveAssets, ShorelineRibbonField

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_REF = Path("/working_dir/c_63272a1e2b274acd/user_uploaded_files/ttl=63d/user_uploaded/image_7744fe.jpg")
GEN_DIR = Path("/working_dir/c_63272a1e2b274acd/user_uploaded_files/ttl=63d/tool_generated")

SHEET_1 = GEN_DIR / "watermarked_img_11257502902424895364.jpg"
SHEET_2 = GEN_DIR / "watermarked_img_6787319047101024878.jpg"
SHEET_3 = GEN_DIR / "watermarked_img_17236475494298682694.jpg"
SHEET_4 = GEN_DIR / "watermarked_img_10737465615196179490.jpg"
SHEET_5 = GEN_DIR / "watermarked_img_12955532873789109872.jpg"
SHEET_6 = GEN_DIR / "watermarked_img_5840407389804585031.jpg"


def remove_magenta_bg(cell_rgb: np.ndarray, pad: int = 5, rotate_deg: float = 0.0, flip_x: bool = False) -> tuple[Image.Image, list[int]]:
    """Flood-fill chroma-key removal from cell borders + strict magenta spill suppression + stray-speck filter."""
    h, w, _ = cell_rgb.shape
    rgb = cell_rgb.astype(np.float32)
    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]

    mag_score = np.minimum(r, b) - g
    is_mag_bg = (mag_score > 48.0) & (r > 125.0) & (b > 125.0) & (g < 155.0)

    seed = np.zeros((h, w), dtype=bool)
    seed[0, :] = seed[-1, :] = seed[:, 0] = seed[:, -1] = True
    labels, _ = ndimage.label(is_mag_bg)
    border_labels = np.unique(labels[seed])
    border_labels = border_labels[border_labels > 0]
    ext_bg = np.isin(labels, border_labels)

    pure_mag = (mag_score > 102.0) & (r > 188.0) & (b > 188.0) & (g < 100.0)
    bg = ext_bg | pure_mag

    dist_to_bg = ndimage.distance_transform_edt(~bg)
    alpha = np.where(bg, 0.0, np.clip((dist_to_bg - 0.45) / 1.15, 0.0, 1.0) * 255.0)

    fringe = (~bg) & (dist_to_bg <= 3.6) & (mag_score > 12.0)
    out_rgb = rgb.copy()
    spill = np.clip((np.minimum(out_rgb[:, :, 0], out_rgb[:, :, 2]) - out_rgb[:, :, 1]) * 0.94, 0.0, 210.0)
    out_rgb[:, :, 0] = np.where(fringe, np.clip(out_rgb[:, :, 0] - spill, 0, 255), out_rgb[:, :, 0])
    out_rgb[:, :, 2] = np.where(fringe, np.clip(out_rgb[:, :, 2] - spill, 0, 255), out_rgb[:, :, 2])
    edge_1px = (~bg) & (dist_to_bg <= 1.6) & (mag_score > 24.0)
    out_rgb[edge_1px] *= 0.46

    fg = alpha > 28.0
    fg_lbl, n_fg = ndimage.label(fg)
    keep = np.zeros_like(fg)
    for idx in range(1, n_fg + 1):
        comp = fg_lbl == idx
        area = int(comp.sum())
        ys_c, xs_c = np.nonzero(comp)
        touches_edge = (xs_c.min() <= 3) or (xs_c.max() >= w - 4)
        min_req = 900 if touches_edge else 180
        if area >= min_req:
            keep |= comp
    alpha = np.where(keep, alpha, 0.0)

    rgba = np.dstack([np.clip(np.round(out_rgb), 0, 255).astype(np.uint8), np.clip(np.round(alpha), 0, 255).astype(np.uint8)])
    img = Image.fromarray(rgba, mode="RGBA")
    if flip_x:
        img = img.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    if abs(rotate_deg) > 0.1:
        img = img.rotate(rotate_deg, resample=Image.Resampling.BICUBIC, expand=True)

    arr = np.asarray(img).copy()
    vis = arr[:, :, 3] > 16
    res_mag = vis & ((np.minimum(arr[:, :, 0].astype(int), arr[:, :, 2].astype(int)) - arr[:, :, 1].astype(int)) > 72) & (arr[:, :, 0] > 168)
    arr[res_mag, 3] = 0
    img = Image.fromarray(arr, mode="RGBA")

    ys, xs = np.nonzero(arr[:, :, 3] > 20)
    if len(xs) == 0:
        raise RuntimeError("Empty sprite cell after chroma key extraction")
    x0 = max(0, int(xs.min()) - pad)
    y0 = max(0, int(ys.min()) - pad)
    x1 = min(img.width, int(xs.max()) + pad + 1)
    y1 = min(img.height, int(ys.max()) + pad + 1)
    return img.crop((x0, y0, x1, y1)), [x0, y0, x1, y1]


def trim_shipwreck_mast(spr: Image.Image) -> Image.Image:
    """Precisely remove the tall vertical mast pole (located at x=0.46..0.70*sw) down to the short broken stump of image_7744fe.jpg."""
    arr = np.asarray(spr).copy()
    sh, sw, _ = arr.shape
    # In cropped 41.png, bowsprit on the left places the mast column at x = 0.50*sw .. 0.69*sw, while stern cabin starts at x >= 0.71*sw!
    cut_y = int(sh * 0.27)
    cut_x0 = int(sw * 0.46)
    cut_x1 = int(sw * 0.70)
    yy_m, xx_m = np.mgrid[:sh, :sw]
    mast_top = (yy_m < cut_y) & (xx_m >= cut_x0) & (xx_m <= cut_x1) & (arr[:, :, 3] > 0)
    arr[mast_top, 3] = 0

    stump_cols = np.where(arr[cut_y, cut_x0:cut_x1, 3] > 80)[0] + cut_x0
    for cx in stump_cols:
        jag = ((cx * 5) % 4)
        for dy in range(0, jag):
            arr[cut_y + dy, cx, 3] = 0
        for dy in range(jag, jag + 3):
            if cut_y + dy < sh:
                arr[cut_y + dy, cx, :3] = [46, 28, 16]
                arr[cut_y + dy, cx, 3] = 255

    ys, xs = np.nonzero(arr[:, :, 3] > 20)
    return Image.fromarray(arr, mode="RGBA").crop(
        (max(0, int(xs.min()) - 4), max(0, int(ys.min()) - 4), min(sw, int(xs.max()) + 5), min(sh, int(ys.max()) + 5))
    )


def build_orthogonal_straw_mat() -> tuple[Image.Image, list[int]]:
    """Crisp cel-shaded orthogonal vertical woven straw mat matching image_7744fe.jpg."""
    w, h = 96, 140
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([7, 7, w - 5, h - 5], radius=4, fill=(42, 32, 18, 76))
    d.rounded_rectangle([5, 5, w - 8, h - 8], radius=4, fill=(236, 200, 114, 255), outline=(58, 38, 18, 255), width=2)
    d.rectangle([8, 8, w - 11, 16], fill=(214, 174, 90, 255), outline=(70, 46, 22, 255), width=2)
    d.rectangle([8, h - 19, w - 11, h - 11], fill=(204, 164, 82, 255), outline=(70, 46, 22, 255), width=2)
    for y in range(20, h - 20, 6):
        tone = (224, 188, 102, 255) if (y // 6) % 2 == 0 else (242, 210, 126, 255)
        d.line([(9, y), (w - 12, y)], fill=tone, width=2)
    for x in [28, 47, 66]:
        d.line([(x, 9), (x, h - 12)], fill=(168, 128, 60, 165), width=2)
    return im, [0, 0, w, h]


def extract_coastal_sprites() -> dict:
    """Extract icons 41..66 + hand-drawn stone stairs 5 into assets/ and update assets/catalog.json."""
    src_dir = ROOT / "authoring" / "source"
    src_dir.mkdir(parents=True, exist_ok=True)
    for idx, sp in enumerate([SHEET_1, SHEET_2, SHEET_3, SHEET_4, SHEET_5, SHEET_6], 1):
        if sp.exists():
            Image.open(sp).save(src_dir / f"coastal-sheet-{idx}-ai.png")

    s1 = np.asarray(Image.open(src_dir / "coastal-sheet-1-ai.png").convert("RGB"))
    s2 = np.asarray(Image.open(src_dir / "coastal-sheet-2-ai.png").convert("RGB"))
    s3 = np.asarray(Image.open(src_dir / "coastal-sheet-3-ai.png").convert("RGB"))
    s4 = np.asarray(Image.open(src_dir / "coastal-sheet-4-ai.png").convert("RGB"))
    s5 = np.asarray(Image.open(src_dir / "coastal-sheet-5-ai.png").convert("RGB"))
    s6 = np.asarray(Image.open(src_dir / "coastal-sheet-6-ai.png").convert("RGB"))

    def cell_3x2(sheet: np.ndarray, row: int, col: int) -> np.ndarray:
        sh, sw, _ = sheet.shape
        r0, r1 = int(row * sh / 2), int((row + 1) * sh / 2)
        c0, c1 = int(col * sw / 3), int((col + 1) * sw / 3)
        margin_b = 28 if (row == 1 and col == 2) else 6
        return sheet[r0 + 6 : r1 - margin_b, c0 + 8 : c1 - 8]

    s4_h, s4_w, _ = s4.shape
    gate_cell = s4[10 : s4_h - 28, 10 : int(s4_w * 0.60)]
    lantern_cell = s4[10 : s4_h - 28, int(s4_w * 0.60) : s4_w - 14]

    icon_specs = [
        (41, "Xác tàu cổ mắc cạn", cell_3x2(s5, 0, 0), "ground", [0.5, 0.52], True, 0.0, False),
        (42, "Xuồng gỗ nghiêng trái", cell_3x2(s1, 0, 1), "ground", [0.5, 0.5], True, 0.0, False),
        (43, "Xuồng gỗ nghiêng phải", cell_3x2(s1, 0, 2), "ground", [0.5, 0.5], True, 0.0, False),
        (44, "Cổng làng mái tranh cột đá", gate_cell, "billboard", [0.5, 0.93], False, 0.0, False),
        (45, "Cây bưởi trĩu quả", cell_3x2(s1, 1, 1), "billboard", [0.5, 0.93], True, 0.0, False),
        (46, "Cây cổ thụ tán tròn", cell_3x2(s1, 1, 2), "billboard", [0.5, 0.93], True, 0.0, False),
        (47, "Cụm ghềnh đá nâu xám", cell_3x2(s2, 0, 0), "billboard", [0.5, 0.88], True, 0.0, False),
        (48, "Cụm đá xám vừa ven biển", cell_3x2(s2, 0, 1), "billboard", [0.5, 0.86], True, 0.0, False),
        (49, "Thân cây khô phân nhánh (TB-ĐN)", cell_3x2(s5, 1, 0), "ground", [0.5, 0.5], True, 0.0, False),
        (50, "Khúc gỗ mục phủ rêu (TB-ĐN)", cell_3x2(s5, 1, 1), "ground", [0.5, 0.5], True, 0.0, False),
        (51, "Bụi cây xanh ven biển", cell_3x2(s2, 1, 2), "billboard", [0.5, 0.86], False, 0.0, False),
        (52, "Đống lửa trại xếp đá", cell_3x2(s3, 0, 0), "billboard", [0.5, 0.82], True, 0.0, False),
        (53, "Chậu than gốm đỏ", cell_3x2(s3, 0, 1), "billboard", [0.5, 0.86], True, 0.0, False),
        (54, "Chiếu cói dệt thủ công", None, "ground", [0.5, 0.5], False, 0.0, False),
        (55, "Đèn lồng ngọc xanh", lantern_cell, "billboard", [0.5, 0.88], True, 0.0, False),
        (56, "Cụm thùng gỗ & thùng phi", cell_3x2(s3, 1, 1), "billboard", [0.5, 0.88], True, 0.0, False),
        (57, "Tảng đá xám lạnh góc cạnh", cell_3x2(s5, 0, 1), "billboard", [0.5, 0.88], True, 0.0, False),
        (58, "Bãi đá cuội dẹt ven sóng", cell_3x2(s5, 0, 2), "ground", [0.5, 0.55], True, 0.0, False),
        (59, "Cành gỗ khô nhỏ (TN-ĐB)", cell_3x2(s5, 1, 2), "ground", [0.5, 0.5], True, 0.0, False),
        (60, "Thân cây khô phân nhánh (TN-ĐB)", cell_3x2(s5, 1, 0), "ground", [0.5, 0.5], True, 0.0, True),
        (61, "Khúc gỗ mục phủ rêu (TN-ĐB)", cell_3x2(s5, 1, 1), "ground", [0.5, 0.5], True, 0.0, True),
        (62, "Cầu ván gỗ tàu đắm", cell_3x2(s6, 1, 0), "ground", [0.5, 0.5], False, 0.0, False),
        (63, "Khối vách đá vôi sáng ven biển", cell_3x2(s6, 0, 1), "billboard", [0.5, 0.88], True, 0.0, False),
        (64, "Cụm tảng đá cuội tròn chân vách", cell_3x2(s6, 0, 2), "billboard", [0.5, 0.88], True, 0.0, False),
        (65, "Mái chèo & ván thuyền dạt bờ", cell_3x2(s6, 1, 1), "ground", [0.5, 0.5], False, 0.0, False),
        (66, "Cụm đá rêu dẹt ven đường", cell_3x2(s6, 1, 2), "ground", [0.5, 0.55], False, 0.0, False),
    ]

    cat_path = ROOT / "assets" / "catalog.json"
    cat = json.loads(cat_path.read_text(encoding="utf-8"))
    cat["icon"] = [e for e in cat["icon"] if e["id"] <= 40]
    cat["stairs"] = [e for e in cat["stairs"] if e["id"] <= 4]

    orig_cat_path = Path("/working_dir/c_63272a1e2b274acd/downloads/catalog.json")
    if orig_cat_path.exists():
        orig_cat = json.loads(orig_cat_path.read_text(encoding="utf-8"))
        anim_by_id = {e["id"]: e["animation"] for e in orig_cat.get("icon", []) if "animation" in e}
        for e in cat["icon"]:
            if e["id"] in anim_by_id:
                e["animation"] = anim_by_id[e["id"]]

    (ROOT / "assets" / "icon").mkdir(parents=True, exist_ok=True)
    for iid, name, cell_arr, proj, anchor, solid, rot, flip_x in icon_specs:
        if iid == 54:
            spr, box = build_orthogonal_straw_mat()
        else:
            spr, box = remove_magenta_bg(cell_arr, pad=4, rotate_deg=rot, flip_x=flip_x)
            if iid == 41:
                spr = trim_shipwreck_mast(spr)
                box = [0, 0, spr.width, spr.height]
        out_p = ROOT / "assets" / "icon" / f"{iid}.png"
        spr.save(out_p, optimize=True)
        entry = {
            "id": iid,
            "name": name,
            "file": f"assets/icon/{iid}.png",
            "size": [spr.width, spr.height],
            "anchor": anchor,
            "projection": proj,
            "solid": solid,
            "sourceBox": box,
            "sha256": hashlib.sha256(out_p.read_bytes()).hexdigest(),
        }
        if iid in (45, 46, 51):
            entry["animation"] = {"kind": "foliage", "speed": 1.0}
        cat["icon"].append(entry)

    # Extract hand-drawn cel-shaded mossy cut-stone staircase from SHEET_6 (0,0)!
    stair_img, sbox = remove_magenta_bg(cell_3x2(s6, 0, 0), pad=2, rotate_deg=0.0)
    stair_p = ROOT / "assets" / "stairs" / "5.png"
    stair_p.parent.mkdir(parents=True, exist_ok=True)
    stair_img.save(stair_p, optimize=True)
    cat["stairs"].append({
        "id": 5,
        "name": "Bậc thang đá cổ rêu phong",
        "file": "assets/stairs/5.png",
        "size": [stair_img.width, stair_img.height],
        "anchor": [0.5, 0.5],
        "orientation": "front",
        "sourceBox": sbox,
        "sha256": hashlib.sha256(stair_p.read_bytes()).hexdigest(),
    })

    cat_path.write_text(json.dumps(cat, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    cols = 8
    rows = math.ceil(len(cat["icon"]) / cols)
    sheet_img = Image.new("RGB", (cols * 160, rows * 180), (24, 30, 36))
    draw = ImageDraw.Draw(sheet_img)
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 11)
    except OSError:
        font = ImageFont.load_default()
    for idx, e in enumerate(cat["icon"]):
        im = Image.open(ROOT / e["file"]).convert("RGBA")
        im.thumbnail((140, 136), Image.Resampling.LANCZOS)
        gx = (idx % cols) * 160 + (160 - im.width) // 2
        gy = (idx // cols) * 180 + 8
        sheet_img.paste(im, (gx, gy), im)
        draw.text(((idx % cols) * 160 + 6, (idx // cols) * 180 + 150), f"{e['id']}. {e['name'][:18]}", fill=(230, 236, 232), font=font)
    (ROOT / "verification").mkdir(parents=True, exist_ok=True)
    sheet_img.save(ROOT / "verification" / "icon-index.png", optimize=True)
    return cat


def make_seamless_ground_tile(base_rgb: tuple[int, int, int], grain_amp: float, pebble_rate: float, seed: int, size: int = 96) -> Image.Image:
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[:size, :size]
    tau = 2.0 * math.pi
    w1 = np.sin(tau * xx / size * 2.0 + 0.4) * np.cos(tau * yy / size * 2.0 - 0.3)
    w2 = np.sin(tau * (xx + yy) / size * 3.0) * 0.55 + np.cos(tau * (xx - 2 * yy) / size * 4.0) * 0.45
    fine = rng.normal(0.0, 1.0, (size, size))
    fine = (fine + np.roll(fine, 1, 0) + np.roll(fine, 1, 1) + np.roll(fine, -1, 0)) * 0.25

    delta = (w1 * 0.48 + w2 * 0.32 + fine * 0.36) * grain_amp
    rgb = np.zeros((size, size, 3), dtype=np.float32)
    for c in range(3):
        rgb[:, :, c] = base_rgb[c] + delta * (1.0 if c < 2 else 0.76)

    if pebble_rate > 0:
        n_peb = int(size * size * pebble_rate)
        for _ in range(n_peb):
            px, py = int(rng.integers(0, size)), int(rng.integers(0, size))
            rx, ry = int(rng.integers(1, 3)), int(rng.integers(1, 3))
            shade = float(rng.choice([-10.0, -6.0, 7.0]))
            for dy in range(-ry, ry + 1):
                for dx in range(-rx, rx + 1):
                    if dx * dx + dy * dy <= rx * ry + 1:
                        rgb[(py + dy) % size, (px + dx) % size] += shade

    rgba = np.dstack([np.clip(np.round(rgb), 0, 255).astype(np.uint8), np.full((size, size), 255, dtype=np.uint8)])
    return Image.fromarray(rgba, mode="RGBA")


def make_stone_slab_tile(base_rgb: tuple[int, int, int], seed: int, size: int = 96) -> Image.Image:
    img = make_seamless_ground_tile(base_rgb, grain_amp=4.2, pebble_rate=0.001, seed=seed, size=size)
    arr = np.asarray(img, dtype=np.float32).copy()
    for row in range(0, size, 24):
        arr[row : row + 2, :, :3] *= 0.74
        arr[(row + 2) % size, :, :3] = np.minimum(255, arr[(row + 2) % size, :, :3] * 1.07)
        offset = 16 if (row // 24) % 2 else 0
        for col in range(offset, size, 32):
            arr[row : min(size, row + 24), col % size : min(size, (col % size) + 2), :3] *= 0.76
    return Image.fromarray(np.clip(np.round(arr), 0, 255).astype(np.uint8), mode="RGBA")


def rect_mask(x0: float, y0: float, x1: float, y1: float, w: int, h: int, radius: int = 0) -> np.ndarray:
    im = Image.new("L", (w, h), 0)
    dr = ImageDraw.Draw(im)
    if radius > 0:
        dr.rounded_rectangle([x0, y0, x1, y1], radius=radius, fill=255)
    else:
        dr.rectangle([x0, y0, x1, y1], fill=255)
    return np.asarray(im) > 127


def smooth_ridge_mask(ctrl_pts: list[tuple[float, float]], w: int, h: int, from_bottom: bool = True, scallop_amp: float = 3.0, seed: float = 0.0) -> tuple[np.ndarray, np.ndarray]:
    xs = np.array([p[0] for p in ctrl_pts], dtype=np.float32)
    ys = np.array([p[1] for p in ctrl_pts], dtype=np.float32)
    x_min, x_max = int(max(0, round(xs.min()))), int(min(w - 1, round(xs.max())))
    curve_y = np.full(w, float(h + 24 if from_bottom else -24), dtype=np.float32)
    grid_x = np.arange(x_min, x_max + 1, dtype=np.float32)
    interp_y = np.interp(grid_x, xs, ys)
    interp_y = ndimage.gaussian_filter1d(interp_y, sigma=7.0)
    scallop = scallop_amp * np.sin(grid_x * 0.075 + seed) + (scallop_amp * 0.48) * np.cos(grid_x * 0.17 - seed * 1.6)
    curve_y[x_min : x_max + 1] = interp_y + scallop
    yy, xx = np.mgrid[:h, :w]
    if from_bottom:
        mask = (xx >= x_min) & (xx <= x_max) & (yy >= curve_y[None, :])
    else:
        mask = (xx >= x_min) & (xx <= x_max) & (yy <= curve_y[None, :])
    return mask, curve_y


def sample_botanical_grass_edge_and_shadow(
    grass_atlas: np.ndarray,
    dist_val: np.ndarray,
    nrm_x: np.ndarray,
    nrm_y: np.ndarray,
    grass_tint_rgb: np.ndarray,
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """
    Direct NumPy port of sourceEdgeOriented() + sourceShadowOriented() from terrain_ground_border.gdshader!
    Samples grass-source-atlas.png rows 256..384 (scalloped grass blades) and rows 512..640 (drop shadow).
    """
    h, w = dist_val.shape
    yy, xx = np.mgrid[:h, :w]
    row_f = np.clip(64.0 - dist_val * 4.0, 0.0, 127.0)
    row_i = np.clip(np.round(row_f).astype(np.int32), 0, 127)

    def edge_col(coord: np.ndarray) -> np.ndarray:
        arc = coord * 0.00390625
        val = 0.5 + (1.0 - np.abs(np.mod(arc, 2.0) - 1.0)) * 1023.0
        return np.clip(np.round(val).astype(np.int32), 0, 1023)

    col_h = edge_col(xx - 0.16 * nrm_x * yy)
    col_v = edge_col(yy + 137.0 - 0.16 * nrm_y * xx)

    eh = grass_atlas[256 + row_i, col_h].astype(np.float32) / 255.0
    ev = grass_atlas[256 + row_i, col_v].astype(np.float32) / 255.0

    def smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
        t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
        return t * t * (3.0 - 2.0 * t)

    wh = smoothstep(0.22, 0.68, np.abs(nrm_y))
    wv = smoothstep(0.22, 0.68, np.abs(nrm_x))
    ah = eh[:, :, 3] * wh
    av = ev[:, :, 3] * wv
    union_a = np.maximum(ah, av)
    pick_v = smoothstep(-0.08, 0.08, av - ah)[:, :, None]
    edge_raw_rgb = eh[:, :, :3] * (1.0 - pick_v) + ev[:, :, :3] * pick_v

    # Tint edge blades to match custom grass palette (tintCustomColor in shader)
    lum = edge_raw_rgb[:, :, 0] * 0.299 + edge_raw_rgb[:, :, 1] * 0.587 + edge_raw_rgb[:, :, 2] * 0.114
    factor = np.clip((lum - 0.364) * 0.78 + 1.0, 0.0, 1.8)[:, :, None]
    edge_tinted_rgb = np.clip(grass_tint_rgb * factor, 0.0, 255.0)

    sh_h = (grass_atlas[512 + row_i, col_h, 0].astype(np.float32) / 255.0) * wh
    sh_v = (grass_atlas[512 + row_i, col_v, 0].astype(np.float32) / 255.0) * wv
    shadow_a = np.maximum(sh_h, sh_v)
    return edge_tinted_rgb, union_a, shadow_a


def apply_meadow_tufts_shader(grass_atlas: np.ndarray, base_rgb: np.ndarray, active_mask: np.ndarray) -> np.ndarray:
    """Port of grassMeadowTuftsFast() from terrain_ground_border.gdshader + crisp hand-drawn RPG grass blade tufts."""
    h, w, _ = base_rgb.shape
    yy, xx = np.mgrid[:h, :w]
    vy = yy * 0.023809524
    ry = np.floor(vy)
    fy = vy - ry
    fx = np.mod((xx + ry * 97.0) * 0.006211180, 1.0)
    col = np.clip(np.round(1.5 + fx * 509.0).astype(np.int32), 0, 511)
    row = np.clip(np.round(387.5 + fy * 123.0).astype(np.int32), 384, 511)

    tf = grass_atlas[row, col].astype(np.float32) / 255.0
    out = base_rgb.copy()
    # Gentle sunny-dappled tonal variation across meadows (matching image_7744fe.jpg!)
    dapple = 5.5 * np.sin(xx * 0.018 + yy * 0.022) + 3.5 * np.cos(xx * 0.034 - yy * 0.027)
    out[active_mask] = np.clip(out[active_mask] + dapple[active_mask, None] * np.array([0.95, 1.0, 0.55]), 0.0, 255.0)

    has_tuft = (tf[:, :, 2] >= 0.01) & active_mask
    sh = out * (1.0 - tf[:, :, 1:2] * 0.18)
    d = (tf[:, :, 3] - 0.5019608) * 4.0
    t_aa = np.clip((d + 0.22) / 0.38, 0.0, 1.0)
    mask = (1.0 - t_aa * t_aa * (3.0 - 2.0 * t_aa))[:, :, None]
    tip_col = np.clip(out * np.array([1.10, 1.10, 0.88]) + np.array([8.0, 8.0, 2.0]), 0.0, 255.0)
    blade = (out * np.array([0.60, 0.68, 0.44])) * (1.0 - tf[:, :, 0:1]) + tip_col * tf[:, :, 0:1]
    tuft_res = sh * (1.0 - mask * 0.96) + blade * (mask * 0.96)
    out[has_tuft] = tuft_res[has_tuft]

    # Crisp hand-drawn V/W grass blade clusters scattered naturally across active grass
    im = Image.fromarray(np.clip(np.round(out), 0, 255).astype(np.uint8), mode="RGB")
    drw = ImageDraw.Draw(im)
    rng_t = random.Random(90421)
    eroded = ndimage.binary_erosion(active_mask, iterations=8)
    for _ in range(210):
        tx = rng_t.randint(460, w - 14)
        ty = rng_t.randint(14, h - 14)
        if not eroded[ty, tx]:
            continue
        dark_g = (82 + rng_t.randint(-8, 8), 104 + rng_t.randint(-8, 8), 36 + rng_t.randint(-5, 6))
        mid_g = (118 + rng_t.randint(-8, 8), 142 + rng_t.randint(-8, 8), 52 + rng_t.randint(-6, 6))
        # Draw tiny 3-blade hand-inked RPG grass tuft
        drw.line([(tx - 4, ty - 2), (tx - 2, ty + 2), (tx, ty - 4), (tx + 2, ty + 2), (tx + 5, ty - 2)], fill=dark_g, width=1)
        drw.point([(tx - 1, ty), (tx + 1, ty)], fill=mid_g)
    return np.asarray(im, dtype=np.float32)


def procedural_cliff_rock_face(
    w: int,
    h: int,
    rock_tex: np.ndarray,
    base_tone: tuple[float, float, float] = (164.0, 128.0, 92.0),
) -> np.ndarray:
    """
    Hand-drawn warm coastal sandstone Voronoi cliff face (desaturated luminance from rock-warm.png
    + domain-warped Voronoi rock strata + sunlit top bevels + dark umber ink fissures, ZERO volcanic orange!).
    """
    yy, xx = np.mgrid[:h, :w]
    rh, rw = rock_tex.shape[:2]
    tex_raw = rock_tex[(yy * 2) % rh, xx % rw, :3].astype(np.float32)
    tex_lum = (0.299 * tex_raw[:, :, 0] + 0.587 * tex_raw[:, :, 1] + 0.114 * tex_raw[:, :, 2])
    lum_mod = np.clip(0.90 + (tex_lum - float(tex_lum.mean())) / 260.0, 0.76, 1.14)[:, :, None]

    wx = xx + 3.8 * np.sin(yy * 0.085 + xx * 0.032) + 1.6 * np.cos(yy * 0.19)
    wy = yy * 1.35 + 4.2 * np.sin(xx * 0.058 + 0.6) + 1.8 * np.cos(xx * 0.14 - yy * 0.09)

    cell_x, cell_y = 28.0, 15.0
    rng = np.random.default_rng(512)
    gx_n, gy_n = int(w / cell_x) + 6, int(h * 1.6 / cell_y) + 6
    jx = rng.uniform(0.18, 0.82, (gy_n, gx_n)).astype(np.float32)
    jy = rng.uniform(0.20, 0.80, (gy_n, gx_n)).astype(np.float32)
    shade_id = rng.uniform(0.86, 1.12, (gy_n, gx_n)).astype(np.float32)

    px = np.clip(wx / cell_x + 2.0, 1.0, gx_n - 2.01)
    py = np.clip(wy / cell_y + 2.0, 1.0, gy_n - 2.01)
    ix, iy = np.floor(px).astype(np.int32), np.floor(py).astype(np.int32)

    d1 = np.full((h, w), 1e9, dtype=np.float32)
    d2 = np.full((h, w), 1e9, dtype=np.float32)
    best_sh = np.ones((h, w), dtype=np.float32)
    best_fy = np.zeros((h, w), dtype=np.float32)
    for dy_c in (-1, 0, 1):
        for dx_c in (-1, 0, 1):
            cx_i = ix + dx_c
            cy_i = iy + dy_c
            fx = cx_i + jx[cy_i, cx_i] - px
            fy = cy_i + jy[cy_i, cx_i] - py
            dd = np.sqrt(fx * fx + fy * fy)
            sw1 = dd < d1
            d2 = np.where(sw1, d1, np.minimum(d2, dd))
            d1 = np.where(sw1, dd, d1)
            best_sh = np.where(sw1, shade_id[cy_i, cx_i], best_sh)
            best_fy = np.where(sw1, fy, best_fy)

    edge = d2 - d1
    crack = np.clip((edge - 0.032) / 0.068, 0.0, 1.0)
    # Sedimentary horizontal shelf banding like image_7744fe.jpg
    shelf = 0.94 + 0.08 * np.sin(wy * 0.34 + 1.5 * np.sin(wx * 0.045))
    top_bevel = np.clip(best_fy * 0.55 + 0.20, 0.0, 1.0) * np.exp(-((edge - 0.10) / 0.075) ** 2) * 0.18
    tone = np.array(base_tone, dtype=np.float32)[None, None, :]
    col = tone * lum_mod * best_sh[:, :, None] * shelf[:, :, None]
    fissure_ink = np.array([58.0, 44.0, 32.0], dtype=np.float32)[None, None, :]
    col = fissure_ink * (1.0 - crack[:, :, None]) + col * crack[:, :, None] + top_bevel[:, :, None] * 48.0
    return np.clip(col, 0.0, 255.0)


def organic_surf_foam(w: int, h: int, xx: np.ndarray, yy: np.ndarray, sea_dist: np.ndarray, water_mask: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """
    Delicate, smoothly curved lacy ocean foam webs & slender breaking wave crests hugging the shoreline
    (matching image_7744fe.jpg: thin crisp white foam lace around oval turquoise water cells, zero thick white blobs!).
    """
    rng_f = np.random.default_rng(7744)
    flow_x = ndimage.gaussian_filter(rng_f.standard_normal((h, w)).astype(np.float32), sigma=16.0) * 195.0
    flow_y = ndimage.gaussian_filter(rng_f.standard_normal((h, w)).astype(np.float32), sigma=16.0) * 195.0

    w_x = flow_x + 7.5 * np.sin(yy * 0.032 + 0.5) + 3.5 * np.cos(yy * 0.074 - xx * 0.025)
    w_y = flow_y + 6.5 * np.cos(xx * 0.036 + 0.4) + 3.2 * np.sin(yy * 0.062 + xx * 0.038)
    ux = xx + w_x
    uy = yy + w_y
    d_warp = sea_dist + 6.5 * np.sin(yy * 0.031 + 0.5) + 3.5 * np.cos(yy * 0.078) + flow_x * 0.45

    # Smoothly curved Worley distance with harmonic rounding (d_second_harmonic) so cell vertices round into ovals!
    def curved_foam_lace(c_px: float, y_stretch: float, seed: int, thickness: float) -> np.ndarray:
        rng_w = np.random.default_rng(seed)
        gx_w, gy_w = int(w / c_px) + 14, int(h / c_px) + 14
        jx = rng_w.uniform(0.20, 0.80, (gy_w, gx_w)).astype(np.float32)
        jy = rng_w.uniform(0.20, 0.80, (gy_w, gx_w)).astype(np.float32)
        cpx = np.clip(ux / c_px + 6.0, 1.0, gx_w - 2.01)
        cpy = np.clip((uy * y_stretch) / c_px + 6.0, 1.0, gy_w - 2.01)
        cix, ciy = np.floor(cpx).astype(np.int32), np.floor(cpy).astype(np.int32)
        d1 = np.full((h, w), 1e9, dtype=np.float32)
        d2 = np.full((h, w), 1e9, dtype=np.float32)
        d3 = np.full((h, w), 1e9, dtype=np.float32)
        for dy_c in (-1, 0, 1):
            for dx_c in (-1, 0, 1):
                fx = (cix + dx_c) + jx[ciy + dy_c, cix + dx_c] - cpx
                fy = (ciy + dy_c) + jy[ciy + dy_c, cix + dx_c] - cpy
                dd = np.sqrt(fx * fx + fy * fy)
                s1 = dd < d1
                s2 = (~s1) & (dd < d2)
                d3 = np.where(s1, d2, np.where(s2, d2, np.minimum(d3, dd)))
                d2 = np.where(s1, d1, np.where(s2, dd, d2))
                d1 = np.where(s1, dd, d1)
        # Round triple-junction corners gently + keep web threads delicate and lacy!
        edge = (d2 - d1)
        junction_fill = np.exp(-((d3 - d1) / 0.16) ** 2) * 0.035
        return np.clip(1.0 - (edge - junction_fill) / thickness, 0.0, 1.0)

    lace_primary = curved_foam_lace(32.0, 0.60, 109, 0.145)
    lace_fine = curved_foam_lace(16.0, 0.66, 211, 0.120)

    patch = np.clip(0.62 + 0.45 * (0.5 + 0.5 * np.sin(yy * 0.026 + 0.6) * np.cos(xx * 0.030 - 0.3)), 0.0, 1.0)

    # 1) Crisp scalloped white shoreline swash lip along entire beach
    swash = np.exp(-((d_warp - 4.0) / 3.8) ** 2) * np.clip(0.88 + 0.24 * np.sin(yy * 0.075), 0.0, 1.0)

    # 2) Wide nearshore lacy seafoam web + breaking wave crest (sea_dist ~ 6..72 px, continuous top-to-bottom like ref!)
    c1_pos = 38.0 + 9.0 * np.sin(yy * 0.027 + 0.4)
    c1_mod = np.clip(0.68 + 0.42 * np.sin(yy * 0.035 + 0.3), 0.0, 1.0)
    crest1 = np.exp(-((d_warp - c1_pos) / 3.0) ** 2) * c1_mod
    wake1 = np.exp(-((d_warp - 28.0) / 34.0) ** 2) * patch
    web1 = np.maximum(lace_primary * 0.96, lace_fine * 0.74) * wake1

    # 3) Mid-water rolling wave ribbon + secondary lacy foam web (sea_dist ~ 74..128 px)
    c2_pos = 98.0 + 12.0 * np.cos(yy * 0.023 + 1.1)
    c2_mod = np.clip(0.56 + 0.52 * np.sin(yy * 0.041 + 2.0), 0.0, 1.0)
    crest2 = np.exp(-((d_warp - c2_pos) / 3.0) ** 2) * c2_mod
    wake2 = np.exp(-((d_warp - (c2_pos - 10.0)) / 24.0) ** 2) * patch * 0.88
    web2 = np.maximum(lace_primary * 0.90, lace_fine * 0.55) * wake2

    # 4) Outer gentle swell whitecap ribbons (sea_dist ~ 148..185 px)
    c3_pos = 158.0 + 12.0 * np.sin(yy * 0.021 + 2.5)
    c3_mod = np.clip(0.35 + 0.68 * np.cos(yy * 0.038 - 0.8), 0.0, 1.0)
    crest3 = np.exp(-((d_warp - c3_pos) / 2.6) ** 2) * c3_mod * 0.88

    # 5) Crisp splash rings hugging coastal surf rocks
    rock_splash = np.zeros((h, w), dtype=np.float32)
    for rx_s, ry_s, rad_s in [(322, 96, 56), (192, 264, 40), (244, 488, 62), (202, 562, 42), (304, 600, 46)]:
        rr = np.sqrt((xx - rx_s) ** 2 + ((yy - ry_s) * 1.18) ** 2) + flow_x * 0.16
        ring = np.exp(-((rr - rad_s * 0.78) / 3.4) ** 2) * np.clip(0.78 + 0.28 * patch, 0.0, 1.0)
        rock_splash = np.maximum(rock_splash, ring)

    spray_hash = np.mod(np.sin(xx * 12.9898 + yy * 78.233) * 43758.5453, 1.0)
    spray = ((spray_hash > 0.984) & (sea_dist > 6) & (sea_dist < 145) & (patch > 0.52)).astype(np.float32) * 0.90

    raw = np.maximum.reduce([swash, crest1, web1, crest2, web2, crest3, rock_splash, spray]) * np.where(water_mask, 1.0, 0.0)
    raw_s = ndimage.gaussian_filter(raw, sigma=0.45) * np.where(water_mask, 1.0, 0.0)
    foam_core = np.clip((raw_s - 0.34) / 0.14, 0.0, 1.0)
    foam_sub = np.clip((raw_s - 0.18) / 0.16, 0.0, 1.0) * 0.52
    return foam_core, foam_sub


def build_coastal_altar_map(ref_path: Path, out_rel: str = "maps/coastal_altar", params: dict | None = None) -> dict:
    cfg = {
        "floor_step_px": 24,
        "altar_x0": 920,
        "altar_x1": 1128,
        "altar_y0": 212,
        "altar_y1": 440,
        "shore_shift": 0.0,
    }
    if params:
        cfg.update(params)

    w, h = 1504, 640
    nx, ny = w // 4, h // 4  # 376 x 160
    n = (nx + 1) * (ny + 1)
    wnx, wny = w // 16, h // 16  # 94 x 40
    floor_step = int(cfg["floor_step_px"])
    out_dir = ROOT / out_rel
    out_dir.mkdir(parents=True, exist_ok=True)

    ref = Image.open(ref_path).convert("RGB").resize((w, h), Image.Resampling.LANCZOS)
    ref_arr = np.asarray(ref, dtype=np.float32)
    R, G, B = ref_arr[:, :, 0], ref_arr[:, :, 1], ref_arr[:, :, 2]

    beach_sample = ref_arr[365:395, 435:470].mean(axis=(0, 1))
    road_sample = ref_arr[312:334, 705:755].mean(axis=(0, 1))
    hearth_sample = ref_arr[338:356, 995:1012].mean(axis=(0, 1))

    beach_tile = make_seamless_ground_tile(
        (int(min(254, beach_sample[0])), int(min(250, beach_sample[1])), int(max(184, beach_sample[2]))),
        grain_amp=2.4, pebble_rate=0.0007, seed=301
    )
    road_tile = make_seamless_ground_tile(
        (int(min(251, road_sample[0])), int(min(223, road_sample[1])), int(max(148, road_sample[2]))),
        grain_amp=3.0, pebble_rate=0.0011, seed=302
    )
    hearth_tile = make_seamless_ground_tile(
        (int(min(218, hearth_sample[0] + 6)), int(min(182, hearth_sample[1] + 6)), int(max(106, hearth_sample[2] + 4))),
        grain_amp=3.2, pebble_rate=0.0016, seed=304
    )
    altar_slab_tile = make_stone_slab_tile((154, 159, 148), seed=303)

    # Save directly into shared assets/terrain/ground/17..20.png so BOTH BakeVillageMap.java AND Godot 4 live_terrain.gd use them!
    shared_ground = ROOT / "assets" / "terrain" / "ground"
    shared_ground.mkdir(parents=True, exist_ok=True)
    beach_tile.save(shared_ground / "17.png")
    road_tile.save(shared_ground / "18.png")
    hearth_tile.save(shared_ground / "19.png")
    altar_slab_tile.save(shared_ground / "20.png")

    # Remove stale map-local terrain-overrides if present so single source of truth is assets/terrain/
    if (out_dir / "terrain-overrides").exists():
        shutil.rmtree(out_dir / "terrain-overrides")

    # 1. Pixel-learned shoreline & 2D beach sand mask
    shore_x = np.zeros(h, dtype=np.float32)
    for py in range(h):
        row_b, row_g, row_r = B[py], G[py], R[py]
        is_sea = (row_b > row_r - 8.0) & (row_g > 135.0)
        sea_cols = np.where(is_sea[: int(w * 0.31)])[0]
        shore_x[py] = (float(np.percentile(sea_cols, 96)) if len(sea_cols) > 8 else 234.0) + cfg["shore_shift"]
    shore_x = ndimage.gaussian_filter1d(shore_x, sigma=2.4)

    yy, xx = np.mgrid[:h, :w]
    sea_mask = xx < shore_x[:, None]

    sand_east_lim = (
        652.0
        + 76.0 * np.exp(-((yy - 318.0) / 86.0) ** 2)
        + 36.0 * np.sin(yy * 0.016 + 0.5)
        + 16.0 * np.cos(yy * 0.038 - 0.4)
        - 105.0 * np.exp(-((yy - 595.0) / 88.0) ** 2)
        - 75.0 * np.exp(-((yy - 55.0) / 78.0) ** 2)
    )
    raw_sand = (~sea_mask) & (xx < sand_east_lim) & (R > 212.0) & (G > 188.0) & (B > 122.0) & (~((G > R + 6.0) & (B < 125.0)))
    raw_sand |= (~sea_mask) & (xx < np.minimum(535.0, sand_east_lim - 25.0)) & (yy > 82) & (yy < 568)
    sand_closed = ndimage.binary_closing(raw_sand, structure=np.ones((23, 23), dtype=bool))
    sand_filled = ndimage.binary_fill_holes(sand_closed)
    sand_smooth = ndimage.gaussian_filter(sand_filled.astype(np.float32), sigma=9.5) > 0.48
    beach_sand = (xx >= shore_x[:, None] - 12) & sand_smooth & (xx < sand_east_lim + 12.0)

    # 2. Rounded-Corner Orthogonal Road Network
    road_im = Image.new("L", (w, h), 0)
    rd = ImageDraw.Draw(road_im)
    rd.rounded_rectangle([880 - 17, 168 - 19, 1167 + 18, 493 + 18], radius=26, fill=255)
    rd.rounded_rectangle([880 + 17, 168 + 19, 1167 - 18, 493 - 18], radius=18, fill=0)
    rd.rectangle([1024 - 17, 0, 1024 + 17, 168 + 19], fill=255)
    rd.rectangle([1024 - 17, 493 - 18, 1024 + 17, h], fill=255)
    rd.rectangle([1339 - 18, 0, 1339 + 18, h], fill=255)
    rd.rectangle([1167 - 18, 323 - 19, 1339 + 18, 323 + 19], fill=255)
    rd.rectangle([450, 322 - 21, 880 + 17, 322 + 21], fill=255)
    rd.polygon([(354, 266), (465, 301), (465, 343), (360, 378), (336, 322)], fill=255)
    road_f = np.asarray(road_im.filter(ImageFilter.GaussianBlur(radius=3.6)), dtype=np.float32) / 255.0
    road_wobble = 0.065 * np.sin(xx * 0.085 + yy * 0.075) + 0.045 * np.cos(xx * 0.17 - yy * 0.15)
    road = (road_f + road_wobble) > 0.49

    # 3. Altar Plateau & Hearth Masks
    ax0, ax1, ay0, ay1 = cfg["altar_x0"], cfg["altar_x1"], cfg["altar_y0"], cfg["altar_y1"]
    acx, acy = (ax0 + ax1) // 2, (ay0 + ay1) // 2
    altar_plat = rect_mask(ax0, ay0, ax1, ay1, w, h, radius=8)
    altar_moss = rect_mask(942, 228, 1106, 408, w, h, radius=4) & (~rect_mask(958, 244, 1090, 392, w, h, radius=2))
    altar_hearth = rect_mask(962, 248, 1086, 388, w, h, radius=2)

    # 4. Cliffs & Multi-Tier Hills
    north_cliff, _ = smooth_ridge_mask(
        [(502, 0), (516, 48), (556, 82), (612, 106), (674, 94), (736, 62), (788, 24), (808, 0)],
        w, h, from_bottom=False, scallop_amp=2.6, seed=1.2
    )
    ne_ridge, _ = smooth_ridge_mask(
        [(1076, 0), (1084, 54), (1112, 78), (1158, 92), (1202, 126), (1236, 142), (1244, 0)],
        w, h, from_bottom=False, scallop_amp=1.8, seed=2.4
    )
    sw_hill, _ = smooth_ridge_mask(
        [(516, 640), (548, 608), (592, 574), (648, 576), (718, 594), (788, 606), (846, 640)],
        w, h, from_bottom=True, scallop_amp=3.2, seed=0.7
    )
    smid_hill, _ = smooth_ridge_mask(
        [(1090, 640), (1128, 586), (1178, 560), (1222, 504), (1266, 478), (1322, 462)],
        w, h, from_bottom=True, scallop_amp=3.4, seed=1.9
    )
    se_hill_t1, _ = smooth_ridge_mask(
        [(1356, 444), (1394, 430), (1422, 404), (1448, 338), (1478, 326), (1503, 322)],
        w, h, from_bottom=True, scallop_amp=3.0, seed=3.1
    )
    se_hill_t2, _ = smooth_ridge_mask(
        [(1356, 554), (1406, 524), (1456, 494), (1503, 478)],
        w, h, from_bottom=True, scallop_amp=2.8, seed=4.3
    )
    sw_hill &= ~road
    smid_hill &= ~road
    se_hill_t1 &= ~road
    se_hill_t2 &= ~road
    south_hills = sw_hill | smid_hill | se_hill_t1

    np.savez_compressed(
        out_dir / "smooth_contours.npz",
        north_cliff=north_cliff,
        ne_ridge=ne_ridge,
        south_hills_t1=south_hills,
        south_hills_t2=se_hill_t2,
    )

    height = np.zeros((ny + 1, nx + 1), dtype=np.uint8)
    mat = np.zeros((ny + 1, nx + 1), dtype=np.uint8)
    surface = np.zeros((ny + 1, nx + 1), dtype=np.uint8)
    ground = np.full((ny + 1, nx + 1), 255, dtype=np.uint8)
    tint = np.full((ny + 1, nx + 1), 4, dtype=np.uint8)
    gm = np.zeros((ny + 1, nx + 1), dtype=np.uint8)
    grass_color = np.zeros((n, 4), dtype=np.uint8)

    bare_ground = sea_mask | beach_sand | road | (altar_plat & (~altar_moss))
    jitter = 1.6 * np.sin(xx * 0.08 + yy * 0.06) + 1.1 * np.cos(xx * 0.05 - yy * 0.07)
    dist = ndimage.distance_transform_edt(bare_ground) - ndimage.distance_transform_edt(~bare_ground) + jitter
    grass_cov = np.clip(0.5 - dist / 4.0, 0.0, 1.0)

    blend = np.zeros((n, 21), dtype=np.uint8)

    for gy in range(ny + 1):
        py = min(h - 1, gy * 4)
        for gx in range(nx + 1):
            px = min(w - 1, gx * 4)
            idx = gy * (nx + 1) + gx

            ground[gy, gx] = int(round(grass_cov[py, px] * 255.0))
            if se_hill_t2[py, px]:
                tint[gy, gx] = 8
                grass_color[idx] = [136, 159, 71, 255]
            elif south_hills[py, px]:
                tint[gy, gx] = 7
                grass_color[idx] = [148, 170, 75, 255]
            elif altar_moss[py, px]:
                tint[gy, gx] = 5
                grass_color[idx] = [163, 182, 78, 255]
            else:
                tint[gy, gx] = 4
                grass_color[idx] = [179, 194, 83, 255]

            if altar_hearth[py, px]:
                gm[gy, gx] = 19
                blend[idx, 19] = 255
                ground[gy, gx] = 0
            elif altar_plat[py, px] and not altar_moss[py, px]:
                gm[gy, gx] = 20
                blend[idx, 20] = 255
                ground[gy, gx] = 0
            elif road[py, px] and beach_sand[py, px]:
                t_rd = float(np.clip((px - 415.0) / 120.0, 0.0, 1.0))
                w_rd = int(round(t_rd * 255.0))
                w_sd = 255 - w_rd
                gm[gy, gx] = 18 if w_rd >= 128 else 17
                blend[idx, 18] = w_rd
                blend[idx, 17] = w_sd
            elif road[py, px]:
                gm[gy, gx] = 18
                blend[idx, 18] = 255
            elif beach_sand[py, px] or sea_mask[py, px]:
                gm[gy, gx] = 17
                blend[idx, 17] = 255
            else:
                gm[gy, gx] = 0
                blend[idx, 0] = 255

            on_inner = (0 < gx < nx) and (0 < gy < ny)
            if altar_plat[py, px] and on_inner:
                height[gy, gx] = 1
                mat[gy, gx] = 3
                surface[gy, gx] = 20
            elif north_cliff[py, px] and on_inner and gx > 2:
                height[gy, gx] = 1
                mat[gy, gx] = 2
                surface[gy, gx] = 26
            elif ne_ridge[py, px] and on_inner:
                height[gy, gx] = 1
                mat[gy, gx] = 2
                surface[gy, gx] = 27
            elif se_hill_t2[py, px] and on_inner:
                height[gy, gx] = 2
                mat[gy, gx] = 2
                surface[gy, gx] = 29
            elif south_hills[py, px] and on_inner:
                height[gy, gx] = 1
                mat[gy, gx] = 2
                surface[gy, gx] = 29

    for gy in range(ny + 1):
        py = min(h - 1, gy * 4)
        for gx in range(nx + 1):
            px = min(w - 1, gx * 4)
            if road[py, px]:
                height[gy, gx] = 0
                mat[gy, gx] = 0
                surface[gy, gx] = 0

    stair_half_n = 21
    for gy in range(ny + 1):
        py = gy * 4
        for gx in range(nx + 1):
            px = gx * 4
            if abs(px - acx) <= stair_half_n and (ay0 - 8 <= py <= ay0 + 18 or ay1 - 18 <= py <= ay1 + 8):
                height[gy, gx] = 0
                mat[gy, gx] = 0
                surface[gy, gx] = 0
            if abs(py - acy) <= stair_half_n and (ax0 - 8 <= px <= ax0 + 18 or ax1 - 18 <= px <= ax1 + 8):
                height[gy, gx] = 0
                mat[gy, gx] = 0
                surface[gy, gx] = 0

    water = np.zeros((5, wny + 1, wnx + 1), dtype=np.uint8)
    flow = np.zeros((5, wny + 1, wnx + 1), dtype=np.uint8)
    for wy in range(wny + 1):
        py = min(h - 1, wy * 16)
        sx = shore_x[py]
        for wx in range(wnx + 1):
            px = min(w - 1, wx * 16)
            if px <= sx + 4 and height[min(ny, wy * 4), min(nx, wx * 4)] == 0:
                water[0, wy, wx] = 14 if px < sx * 0.34 else 13
                flow[0, wy, wx] = 2

    state = {
        "version": 8,
        "grid": {"nx": nx, "ny": ny, "cell": 4, "step": 36},
        "waterGrid": {"nx": wnx, "ny": wny, "cell": 16, "levels": 5},
    }
    for key, arr in [
        ("height", height),
        ("material", mat),
        ("surface", surface),
        ("ground", ground),
        ("grassTint", tint),
        ("groundMaterial", gm),
        ("water", water),
        ("flow", flow),
    ]:
        state[key] = arr.ravel().astype(int).tolist()
    state["groundBlend"] = base64.b64encode(blend.tobytes()).decode("ascii")
    state["grassColor"] = base64.b64encode(grass_color.tobytes()).decode("ascii")

    (out_dir / "terrain-v8.json").write_text(json.dumps(state, separators=(",", ":")), encoding="utf-8")
    Image.fromarray(sea_mask.astype(np.uint8) * 255).save(out_dir / "water-mask.png")
    Image.fromarray(road.astype(np.uint8) * 255).save(out_dir / "road-mask.png")
    Image.fromarray(beach_sand.astype(np.uint8) * 255).save(out_dir / "sand-mask.png")
    Image.fromarray(ground).save(out_dir / "grass-mask.png")
    Image.fromarray(height * 60).save(out_dir / "cliff-height.png")

    stairs = [
        {"instance": "altar-stairs-north", "asset": "stairs:5", "start": [acx, 208], "end": [acx, 256], "width": 46, "from_floor": 0, "to_floor": 1},
        {"instance": "altar-stairs-south", "asset": "stairs:5", "start": [acx, 468], "end": [acx, 404], "width": 46, "from_floor": 0, "to_floor": 1},
        {"instance": "altar-stairs-west", "asset": "stairs:5", "start": [902, 332], "end": [958, 332], "width": 46, "from_floor": 0, "to_floor": 1},
        {"instance": "altar-stairs-east", "asset": "stairs:5", "start": [1146, 332], "end": [1090, 332], "width": 46, "from_floor": 0, "to_floor": 1},
    ]

    cat = json.loads((ROOT / "assets" / "catalog.json").read_text(encoding="utf-8"))
    icons_meta = {e["id"]: e for e in cat["icon"]}
    objects: list[dict] = []

    def add_prop(
        iid: int,
        x: float,
        y: float,
        width: float,
        layer: str = "Decorations",
        floor: int | None = None,
        height_px: float | None = None,
        allow_border_peek: bool = False,
    ):
        entry = icons_meta[iid]
        sw_s, sh_s = entry["size"]
        ax, ay = entry["anchor"]
        h_est = height_px if height_px is not None else width * (sh_s / sw_s)
        if allow_border_peek:
            cx, cy = float(x), float(y)
        else:
            min_x = width * ax + 4
            max_x = w - width * (1.0 - ax) - 4
            if entry.get("projection") == "ground":
                min_y = h_est * 0.5 + 4
                max_y = h - h_est * 0.5 - 4
            else:
                fl_guess = int(height[min(ny, max(0, round(y / 4))), min(nx, max(0, round(x / 4)))]) if floor is None else floor
                lift = floor_step * fl_guess
                min_y = h_est * ay + 4 + lift
                max_y = h - h_est * (1.0 - ay) - 4
            cx = float(np.clip(x, min_x, max_x))
            cy = float(np.clip(y, min_y, max_y))
        if floor is None:
            floor = int(height[min(ny, max(0, round(np.clip(cy, 0, h - 1) / 4))), min(nx, max(0, round(np.clip(cx, 0, w - 1) / 4)))])
        obj = {
            "instance": f"coastal-{layer.lower()}-{len(objects) + 1:04d}",
            "asset": f"icon:{iid}",
            "point": [round(cx, 2), round(cy, 2)],
            "floor": int(floor),
            "width": round(float(width), 2),
            "layer": layer,
        }
        if height_px is not None:
            obj["height"] = round(float(height_px), 2)
        if allow_border_peek:
            obj["border_peek"] = True
        if "animation" in entry:
            obj["animation"] = {"enabled": True, "speed": 1.0}
        objects.append(obj)

    # A. Beach Shipwreck (short mast stump!), Gangplank + Oars & 3 Canoes (clean non-overlapping placement!)
    add_prop(41, 326, 200, 224, "Decorations", floor=0)    # Shipwreck hull with trimmed short broken mast
    add_prop(62, 342, 260, 56, "Decorations", floor=0)     # Weathered wooden gangplank extending onto sand
    add_prop(65, 404, 226, 56, "Decorations", floor=0)     # Oar & plank extending from upper hull onto sand
    add_prop(42, 378, 258, 72, "Decorations", floor=0)     # Canoe nestled cleanly between the 2 gangplanks!
    add_prop(42, 501, 172, 74, "Decorations", floor=0)     # Canoe on upper beach sand
    add_prop(43, 350, 425, 88, "Decorations", floor=0)     # Canoe on lower beach sand

    # B. Central Raised Stone Altar Props (floor=1; 0px overlap with stairs!)
    add_prop(52, 1022, 344, 68, "Decorations", floor=1)                    # Blazing stone-ringed campfire
    add_prop(53, 982, 308, 28, "Decorations", floor=1)                     # Red ceramic brazier pot (NW)
    add_prop(14, 1062, 308, 25, "Decorations", floor=1)                    # Wooden barrel/stool (NE)
    add_prop(54, 1065, 320 + floor_step, 28, "Decorations", floor=1, height_px=42)  # Orthogonal woven straw mat (East)
    add_prop(55, 1063, 400, 21, "Decorations", floor=1)                    # Crisp cyan glass lantern (SE)
    add_prop(13, 983, 392, 24, "Decorations", floor=1)                     # Small wooden crate seat (SW)

    # C. Symmetrical Front-Facing Thatched Gate & 4 Grove Broadleaf Trees
    add_prop(44, 1339, 228, 128, "Decorations", floor=0)
    add_prop(46, 1254, 124, 100, "Trees", floor=0)
    add_prop(46, 1428, 126, 102, "Trees", floor=0)
    add_prop(46, 1232, 233, 96, "Trees", floor=0)
    add_prop(46, 1446, 235, 104, "Trees", floor=0)

    # D. Pomelo Green-Fruit Trees + Authentic Edge-Peeking Border Canopies
    add_prop(45, 914, 56, 124, "Trees", floor=0, allow_border_peek=True)
    add_prop(45, 776, 224, 114, "Trees", floor=0)
    add_prop(45, 627, 452, 116, "Trees", floor=0)
    add_prop(45, 778, 502, 116, "Trees", floor=0)
    add_prop(46, 596, 710, 148, "Trees", floor=1, allow_border_peek=True)

    # E. Studio Hand-Drawn Headland Limestone Massifs (icon:63) & Rounded Cliff Boulders (icon:64, 57, 58, 48, 47)
    diverse_rocks = [
        # Top-left pale sunlit limestone headland cliffs (NO flat MS-paint blobs!)
        (63, 358, 66, 142, True),     # Left pale sunlit limestone headland outcrop
        (63, 454, 72, 138, True),     # Right warm-grey limestone headland outcrop
        (58, 318, 98, 94, False),     # Pale-grey flat sea cobbles in upper surf
        # Cascading rounded boulders along Northern Cliff base (x=505..635)
        (64, 520, 96, 98, False),     # Rounded warm grey-brown cliff boulders #1
        (64, 568, 126, 86, False),    # Rounded warm grey-brown cliff boulders #2
        (48, 616, 146, 62, False),    # Grey foot rocks #3
        # Rocks around shipwreck & mid surf
        (48, 192, 268, 56, False),
        (16, 242, 224, 30, False),
        (58, 282, 290, 48, False),
        (66, 430, 244, 36, False),
        # Lower-left surf & SW hill scree cascade
        (57, 244, 494, 118, False),
        (48, 202, 566, 64, False),
        (58, 304, 602, 76, False),
        (16, 348, 482, 36, False),
        (64, 392, 628, 92, True),
        (57, 446, 594, 84, False),
        (64, 494, 568, 76, False),
        (66, 536, 548, 44, False),
        # Scattered mossy stones in meadows
        (66, 798, 84, 32, False),
        (66, 1438, 422, 28, False),
    ]
    for rid, rx, ry, rw_r, bpeek in diverse_rocks:
        add_prop(rid, rx, ry, rw_r, "Decorations", floor=0, allow_border_peek=bpeek)

    # F. Slender Forked & Mossy Fallen Logs (exact orientations NW-SE & SW-NE matching image_7744fe.jpg!)
    add_prop(61, 794, 90, 98, "Decorations", floor=0)     # Hollow mossy trunk below Northern cliff
    add_prop(60, 654, 222, 98, "Decorations", floor=0)    # Forked deadwood upper beach edge
    add_prop(50, 748, 252, 94, "Decorations", floor=0)    # Hollow mossy trunk NW-SE left of W fruit tree
    add_prop(59, 558, 392, 54, "Decorations", floor=0)    # Small driftwood near mid beach
    add_prop(50, 628, 504, 96, "Decorations", floor=0)    # Hollow mossy trunk NW-SE below SW fruit tree
    add_prop(59, 724, 402, 48, "Decorations", floor=0)    # Small branch between lower fruit trees
    add_prop(61, 772, 532, 94, "Decorations", floor=0)    # Hollow mossy trunk SW-NE below SE fruit tree

    # G. Crates & Individual Barrels
    add_prop(56, 532, 158, 38, "Decorations", floor=0)
    add_prop(13, 888, 86, 23, "Decorations", floor=0)
    add_prop(14, 1070, 84, 22, "Decorations", floor=0)
    add_prop(14, 1102, 108, 22, "Decorations", floor=0)
    add_prop(14, 1162, 128, 22, "Decorations", floor=0)
    add_prop(66, 1136, 118, 22, "Decorations", floor=0)
    add_prop(56, 1284, 444, 36, "Decorations", floor=0)
    add_prop(56, 1096, 568, 44, "Decorations", floor=0)

    # H. Coastal Shrubs
    for sx, sy, sw_s in [
        (686, 162, 40), (808, 276, 36), (552, 514, 38), (688, 482, 38),
        (704, 558, 40), (832, 456, 32), (636, 146, 30),
    ]:
        add_prop(51, sx, sy, sw_s, "Decorations", floor=0)

    # I. Sparse Tiny Meadow Pebbles
    rng = random.Random(202611)
    for _ in range(20):
        fx, fy = rng.uniform(580, 1465), rng.uniform(45, 605)
        ix, iy = int(fx), int(fy)
        if sea_mask[iy, ix] or beach_sand[iy, ix] or road[iy, ix] or altar_plat[iy, ix]:
            continue
        if any((fx - o["point"][0]) ** 2 + (fy - o["point"][1]) ** 2 < 44 ** 2 for o in objects):
            continue
        add_prop(17, fx, fy, rng.uniform(9, 13), "Flowers", floor=0)

    # 6. Natural GPU Map Effects
    effects: list[dict] = []
    for idx_s, py in enumerate(range(44, h - 32, 64)):
        sx = float(shore_x[py])
        effects.append({
            "instance": f"ocean-surf-{idx_s + 1:02d}",
            "kind": 3,
            "point": [round(max(44.0, sx - 26.0), 1), float(py)],
            "floor": 0,
            "width": 120.0,
            "length": 1.35,
            "speed": round(0.88 + (idx_s % 3) * 0.12, 2),
            "strength": 1.2,
            "tint": 0,
            "enabled": True,
        })
    for idx_w, py in enumerate(range(80, h - 50, 105)):
        sx = float(shore_x[py])
        effects.append({
            "instance": f"ocean-wave-{idx_w + 1:02d}",
            "kind": 3,
            "point": [round(max(32.0, sx - 92.0), 1), float(py)],
            "floor": 0,
            "width": 98.0,
            "length": 1.25,
            "speed": 0.76,
            "strength": 0.9,
            "tint": 1,
            "enabled": True,
        })
    for idx_r, (rx_e, ry_e, rw_e) in enumerate([(322, 96, 118), (192, 264, 88), (258, 228, 74), (244, 488, 128), (202, 562, 92), (304, 600, 98)]):
        effects.append({
            "instance": f"rock-splash-{idx_r + 1:02d}",
            "kind": 2,
            "point": [float(rx_e), float(ry_e)],
            "floor": 0,
            "width": float(rw_e),
            "length": 1.0,
            "speed": 0.92,
            "strength": 1.0,
            "tint": 0,
            "enabled": True,
        })
    for idx_m, py in enumerate([72, 165, 385, 510, 600]):
        effects.append({
            "instance": f"sea-mist-{idx_m + 1:02d}",
            "kind": 4,
            "point": [52.0, float(py)],
            "floor": 0,
            "width": 190.0,
            "length": 1.4,
            "speed": 0.62,
            "strength": 1.0,
            "tint": 0,
            "enabled": True,
        })
    effects.extend([
        {
            "instance": "altar-campfire-flame",
            "kind": 5,
            "point": [1022.0, 340.0],
            "floor": 1,
            "width": 66.0,
            "length": 1.15,
            "speed": 1.15,
            "strength": 1.25,
            "tint": 6,
            "enabled": True,
        },
        {
            "instance": "altar-campfire-smoke",
            "kind": 6,
            "point": [1022.0, 322.0],
            "floor": 1,
            "width": 60.0,
            "length": 1.35,
            "speed": 0.85,
            "strength": 0.85,
            "tint": 0,
            "enabled": True,
        },
        {
            "instance": "altar-cyan-lantern-glow",
            "kind": 7,
            "point": [1063.0, 398.0],
            "floor": 1,
            "width": 52.0,
            "length": 1.0,
            "speed": 1.1,
            "strength": 1.25,
            "tint": 7,
            "enabled": True,
        },
    ])

    layout = {
        "version": 1,
        "name": "coastal_altar",
        "title": "Bờ Biển Tàu Đắm & Đài Lửa Trại (v3.5)",
        "theme": "coastal_altar",
        "seed": 202611,
        "size": [w, h],
        "terrain": "terrain.zip",
        "catalog": Path(os.path.relpath(ROOT / "assets" / "catalog.json", out_dir)).as_posix(),
        "height_scale": 1.45,
        "water_detail": 1.35,
        "bank_relief": 1.0,
        "animation_settings": {"playing": True, "speed": 1.0},
        "objects": objects,
        "bridges": [],
        "stairs": stairs,
        "effects": effects,
        "layers": ["Terrain", "Water", "Trees", "Decorations", "Farm", "Fences", "Flowers", "Bridges", "Stairs", "Effects"],
        "method": "Terrain Atlas 4.0 Native GLSL-Synced Builder: v8 raster + Java BakeVillageMap + 66 reusable catalog sprites + grass-source-atlas & Voronoi cliff shaders (zero AI map generation)",
    }
    (out_dir / "layout.json").write_text(json.dumps(layout, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    atlasmap = {
        "format": "terrain-atlas-editor",
        "version": 1,
        "base_bundle": f"res://{out_rel}/terrain.zip",
        "base_layout": f"res://{out_rel}/layout.json",
        "model": state,
        "layout": layout,
    }
    (out_dir / "coastal_altar.atlasmap").write_text(json.dumps(atlasmap, ensure_ascii=False), encoding="utf-8")

    with tempfile.TemporaryDirectory(prefix="atlas32-bake-") as classes:
        jar = ROOT / "authoring" / "lib" / "json.jar"
        java_sources = sorted((ROOT / "authoring" / "native_core").glob("*.java"))
        compiler = ["javac"] if shutil.which("javac") else ["java", "-m", "jdk.compiler/com.sun.tools.javac.Main"]
        subprocess.run(compiler + ["-cp", str(jar), "-d", classes] + [str(s) for s in java_sources], check=True)
        cp = str(jar) + os.pathsep + classes
        subprocess.run(
            [
                "java", "-cp", cp, "com.atlas.cliffeditor.BakeVillageMap",
                str(out_dir / "terrain-v8.json"),
                str(ROOT / "demo" / "demo-map.zip"),
                str(out_dir / "terrain.zip"),
            ],
            check=True,
        )

    render_from_baked_bundle(out_dir, shore_x)
    return layout


def draw_sculpted_3d_stone_altar(canvas: Image.Image, hearth_rgb: np.ndarray, grass_atlas: np.ndarray) -> None:
    """
    Hand-illustrated cel-shaded 3D weathered stone altar matching stairs:5 from SHEET_6 and image_7744fe.jpg:
    chamfered organic stone blocks, mossy green crevices, sunlit stone bevels, botanical grass terrace ring, and inner curb.
    """
    w, h = canvas.size
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    rng = random.Random(717)

    ox0, oy0, ox1, oy1 = 920, 212, 1128, 440
    ix0, iy0, ix1, iy1 = 942, 228, 1106, 408
    mortar = (58, 64, 48, 245)
    moss_crevice = (96, 116, 58, 195)
    ink = (44, 48, 38, 252)

    # Subtle contact shadow on surrounding green grass (tight so ZERO muddy brown moat!)
    sh = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle([ox0 - 3, oy0 - 1, ox1 + 4, oy1 + 5], radius=10, fill=(32, 48, 18, 68))
    sh = sh.filter(ImageFilter.GaussianBlur(radius=3))
    canvas.alpha_composite(sh)

    # Base warm weathered stone fills matching stairs:5 palette
    d.rounded_rectangle([ox0, oy0, ox1, oy1], radius=8, fill=(148, 153, 140, 255), outline=ink, width=2)
    d.polygon([(ox0 + 2, oy0 + 2), (ox1 - 2, oy0 + 2), (ix1, iy0), (ix0, iy0)], fill=(168, 173, 159, 255))
    d.polygon([(ox0 + 2, oy0 + 2), (ix0, iy0), (ix0, iy1), (ox0 + 2, oy1 - 2)], fill=(156, 161, 148, 255))
    d.polygon([(ix1, iy0), (ox1 - 2, oy0 + 2), (ox1 - 2, oy1 - 2), (ix1, iy1)], fill=(134, 140, 128, 255))
    d.polygon([(ix0, iy1), (ix1, iy1), (ox1 - 2, oy1 - 2), (ox0 + 2, oy1 - 2)], fill=(140, 146, 132, 255))

    def draw_chamfered_stone(x0_b: int, y0_b: int, x1_b: int, y1_b: int, base_c: tuple[int, int, int], sunlit_top: bool = True):
        if x1_b - x0_b < 5 or y1_b - y0_b < 4:
            return
        vj = rng.randint(-6, 7)
        has_moss = rng.random() < 0.38
        fill_c = (
            int(np.clip(base_c[0] + vj - (6 if has_moss else 0), 90, 210)),
            int(np.clip(base_c[1] + vj + (5 if has_moss else 0), 95, 215)),
            int(np.clip(base_c[2] + vj - (9 if has_moss else 0), 85, 200)),
            255,
        )
        d.rounded_rectangle([x0_b, y0_b, x1_b, y1_b], radius=3, fill=fill_c, outline=mortar, width=1)
        if sunlit_top and x1_b - x0_b > 8:
            d.line([(x0_b + 3, y0_b + 1), (x1_b - 3, y0_b + 1)], fill=(192, 196, 182, 175), width=1)
        if y1_b - y0_b > 6 and x1_b - x0_b > 8:
            d.line([(x0_b + 3, y1_b - 1), (x1_b - 3, y1_b - 1)], fill=(92, 98, 84, 165), width=1)
        if has_moss and x1_b - x0_b > 10:
            mx0 = rng.randint(x0_b + 2, x1_b - 5)
            d.line([(mx0, y1_b - 1), (min(x1_b - 2, mx0 + 5), y1_b - 1)], fill=moss_crevice, width=2)

    # South front battered wall: 3 courses of rounded organic cut-stone blocks
    courses_s = [(iy1, iy1 + 11, (156, 161, 148)), (iy1 + 11, iy1 + 21, (142, 147, 134)), (iy1 + 21, oy1 - 1, (126, 132, 120))]
    for ya_idx, (ya, yb, c_base) in enumerate(courses_s):
        t0 = (ya - iy1) / float(oy1 - iy1)
        xl = int(round(ix0 * (1 - t0) + ox0 * t0)) + 2
        xr = int(round(ix1 * (1 - t0) + ox1 * t0)) - 2
        x_cur = xl + (11 if (ya_idx % 2) else 0)
        if x_cur > xl + 4:
            draw_chamfered_stone(xl, ya, x_cur, yb, c_base)
        while x_cur < xr - 6:
            xn = min(xr, x_cur + rng.randint(20, 30))
            draw_chamfered_stone(x_cur, ya, xn, yb, c_base)
            x_cur = xn

    # North battered wall: 2 courses of rounded organic blocks
    ym_n = (oy0 + iy0) // 2
    for row_i, (ya, yb, xl, xr, c_base) in enumerate([
        (oy0 + 2, ym_n, ox0 + 8, ox1 - 8, (170, 175, 161)),
        (ym_n, iy0, ix0, ix1, (158, 163, 150)),
    ]):
        x_cur = xl + (10 if row_i else 0)
        while x_cur < xr - 6:
            xn = min(xr, x_cur + rng.randint(20, 28))
            draw_chamfered_stone(x_cur, ya, xn, yb, c_base)
            x_cur = xn

    # West & East battered walls: 2 vertical masonry courses each
    xm_w = (ox0 + ix0) // 2
    xm_e = (ox1 + ix1) // 2
    for col_i, (xa, xb, yt, yb_lim, c_base) in enumerate([
        (ox0 + 2, xm_w, oy0 + 8, oy1 - 8, (154, 159, 146)),
        (xm_w, ix0, iy0, iy1, (164, 169, 155)),
        (ix1, xm_e, iy0, iy1, (140, 145, 132)),
        (xm_e, ox1 - 2, oy0 + 8, oy1 - 8, (128, 133, 121)),
    ]):
        y_cur = yt + (9 if (col_i % 2) else 0)
        while y_cur < yb_lim - 6:
            yn = min(yb_lim, y_cur + rng.randint(19, 27))
            draw_chamfered_stone(xa, y_cur, xb, yn, c_base, sunlit_top=(col_i < 2))
            y_cur = yn

    # Diagonal corner miter lines + crisp outer hand-drawn ink frame
    for p_out, p_in in [((ox0 + 2, oy0 + 2), (ix0, iy0)), ((ox1 - 2, oy0 + 2), (ix1, iy0)), ((ox0 + 2, oy1 - 2), (ix0, iy1)), ((ox1 - 2, oy1 - 2), (ix1, iy1))]:
        d.line([p_out, p_in], fill=ink, width=2)
    d.rounded_rectangle([ox0, oy0, ox1, oy1], radius=8, outline=ink, width=2)

    # 16px Botanical Mossy Green Grass Terrace Ring ([942, 228, 1106, 408])
    moss_tex = grass_atlas[:180, :164, :3].astype(np.float32) / 255.0
    moss_mean = moss_tex.mean(axis=(0, 1), keepdims=True)
    moss_rgb = np.clip(np.array([162.0, 184.0, 76.0]) + (moss_tex - moss_mean) * 95.0, 0, 255).astype(np.uint8)
    moss_im = Image.fromarray(moss_rgb, mode="RGB").convert("RGBA")
    layer.paste(moss_im, (ix0, iy0))
    d.rounded_rectangle([ix0, iy0, ix1, iy1], radius=4, outline=ink, width=2)
    for _ in range(42):
        mx = rng.randint(ix0 + 4, ix1 - 4)
        my = rng.randint(iy0 + 4, iy1 - 4)
        if not (ix0 + 15 <= mx <= ix1 - 15 and iy0 + 15 <= my <= iy1 - 15):
            d.line([(mx - 2, my - 1), (mx, my + 2), (mx + 2, my - 1)], fill=(84, 108, 36, 220), width=1)

    # 5px Chiseled Inner Grey Stone Curb ([958, 244, 1090, 392])
    cx0, cy0, cx1, cy1 = ix0 + 16, iy0 + 16, ix1 - 16, iy1 - 16
    d.rounded_rectangle([cx0, cy0, cx1, cy1], radius=3, fill=(166, 170, 157, 255), outline=ink, width=2)
    for xj in range(cx0 + 16, cx1 - 12, 20):
        d.line([(xj, cy0), (xj, cy0 + 5)], fill=mortar, width=1)
        d.line([(xj, cy1 - 5), (xj, cy1)], fill=mortar, width=1)
    for yj in range(cy0 + 16, cy1 - 12, 20):
        d.line([(cx0, yj), (cx0 + 5, yj)], fill=mortar, width=1)
        d.line([(cx1 - 5, yj), (cx1, yj)], fill=mortar, width=1)

    # Inner Warm Sandy-Earth Hearth Floor ([963, 249, 1085, 387])
    hx0, hy0, hx1, hy1 = cx0 + 5, cy0 + 5, cx1 - 5, cy1 - 5
    hearth_patch = Image.fromarray(np.clip(np.round(hearth_rgb[hy0:hy1, hx0:hx1]), 0, 255).astype(np.uint8), mode="RGB").convert("RGBA")
    layer.paste(hearth_patch, (hx0, hy0))
    d.rectangle([hx0, hy0, hx1, hy1], outline=(82, 68, 42, 220), width=2)
    d.line([(hx0 + 1, hy0 + 2), (hx1 - 1, hy0 + 2)], fill=(124, 102, 62, 125), width=2)

    canvas.alpha_composite(layer)


def render_from_baked_bundle(map_dir: Path, shore_x: np.ndarray | None = None) -> Path:
    """Render preview.png using baked terrain.zip + VeVachGodot's native grass-source-atlas & Voronoi cliff shader math."""
    layout = json.loads((map_dir / "layout.json").read_text(encoding="utf-8"))
    catalog = json.loads((ROOT / "assets" / "catalog.json").read_text(encoding="utf-8"))
    icons_by_id = {e["id"]: e for e in catalog["icon"]}
    stairs_by_id = {e["id"]: e for e in catalog["stairs"]}
    floor_step_px = 24

    w, h = layout["size"]
    with zipfile.ZipFile(map_dir / "terrain.zip", "r") as zf:
        manifest = json.loads(zf.read("terrain_map/manifest.json"))
        tw = manifest["textures"]["tops"]["width"]
        th = manifest["textures"]["tops"]["height"]
        tops = np.frombuffer(zf.read("terrain_map/tops.rgba"), dtype=np.uint8).reshape(th, tw, 4)
        ground_rgb = tops[512 : 512 + h, :w, :3].astype(np.float32)

        sw = manifest["textures"]["state"]["width"]
        sh = manifest["textures"]["state"]["height"]
        state_tex = np.frombuffer(zf.read("terrain_map/state.rgba"), dtype=np.uint8).reshape(sh, sw, 4)

        cw = manifest["textures"]["contact"]["width"]
        ch = manifest["textures"]["contact"]["height"]
        contact_tex = np.frombuffer(zf.read("terrain_map/contact.rgba"), dtype=np.uint8).reshape(ch, cw)

        grass_atlas = np.asarray(Image.open(io.BytesIO(zf.read("terrain_map/grass-source-atlas.png"))).convert("RGBA"))
        rock_warm = np.asarray(Image.open(io.BytesIO(zf.read("terrain_map/rock-warm.png"))).convert("RGBA"))

    # 1. Native Grass Base + Botanical Meadow Tufts + Botanical Scalloped Grass Edges (from grass-source-atlas.png!)
    raw_grass = grass_atlas[:256, :256, :3].astype(np.float32) / 255.0
    g_mean = raw_grass.mean(axis=(0, 1), keepdims=True)
    yy, xx = np.mgrid[:h, :w]
    g_detail = (raw_grass[yy % 256, xx % 256] - g_mean) * 0.32

    tint_grid = np.asarray(Image.fromarray(state_tex[:, :, 3], mode="L").resize((w, h), Image.Resampling.NEAREST))
    grass_meadow = np.clip(np.array([178.5, 194.0, 82.5], dtype=np.float32) + g_detail * 255.0, 0, 255)
    grass_hill_t1 = np.clip(np.array([148.0, 169.5, 75.0], dtype=np.float32) + g_detail * 240.0, 0, 255)
    grass_hill_t2 = np.clip(np.array([136.0, 158.5, 71.0], dtype=np.float32) + g_detail * 230.0, 0, 255)

    grass_rgb = np.where(
        (tint_grid == 8)[:, :, None],
        grass_hill_t2,
        np.where((tint_grid == 7)[:, :, None], grass_hill_t1, grass_meadow),
    )

    water_mask = np.asarray(Image.open(map_dir / "water-mask.png").convert("L")) > 127
    road_mask = np.asarray(Image.open(map_dir / "road-mask.png").convert("L")) > 127
    sand_mask_early = np.asarray(Image.open(map_dir / "sand-mask.png").convert("L")) > 127

    # Apply VeVachGodot's botanical meadow tufts (grass-source-atlas rows 384..512)
    # Keep altar_exclusion strictly INSIDE the stone altar [920, 212, 1128, 440] so lush green grass frames it with ZERO muddy brown gap!
    altar_exclusion = (xx >= 922) & (xx <= 1126) & (yy >= 214) & (yy <= 438)
    tuft_zone = (~water_mask) & (~sand_mask_early) & (~road_mask) & (~altar_exclusion) & (xx > 445)
    grass_rgb = apply_meadow_tufts_shader(grass_atlas, grass_rgb, tuft_zone)

    # Signed distance & organic scalloped grass-blade lobes for every grass-to-road & grass-to-sand border!
    is_grass_area = (~water_mask) & (~sand_mask_early) & (~road_mask) & (~altar_exclusion) & (xx > 445)
    dist_in_grass = ndimage.distance_transform_edt(is_grass_area)
    dist_out_grass = ndimage.distance_transform_edt(~is_grass_area)
    scallop_lobe = (
        1.75 * np.sin(xx * 0.24 + yy * 0.21)
        + 1.05 * np.cos(xx * 0.43 - yy * 0.39)
        + 0.65 * np.sin(xx * 0.78 + yy * 0.71)
    )
    signed_grass_dist = (dist_in_grass - dist_out_grass) + scallop_lobe

    gy_g, gx_g = np.gradient(ndimage.gaussian_filter(signed_grass_dist.astype(np.float32), sigma=1.6))
    gnorm = np.maximum(1e-4, np.sqrt(gx_g * gx_g + gy_g * gy_g))
    nrm_x, nrm_y = gx_g / gnorm, gy_g / gnorm

    edge_rgb, edge_a, edge_sh = sample_botanical_grass_edge_and_shadow(grass_atlas, signed_grass_dist, nrm_x, nrm_y, grass_rgb)

    # Wet sand foreshore on bare ground BEFORE compositing scalloped grass overhang!
    dry_dist = ndimage.distance_transform_edt(~water_mask)
    base_land = ground_rgb.copy()
    # Ensure road & sand pixels never leak dark brown ground/0 near scalloped edges
    near_road = ndimage.distance_transform_edt(~road_mask) <= 8
    near_sand = ndimage.distance_transform_edt(~sand_mask_early) <= 8
    road_fill_col = np.array([244.0, 216.0, 152.0], dtype=np.float32)
    sand_fill_col = np.array([252.0, 244.0, 192.0], dtype=np.float32)
    dark_ground_leak = (base_land[:, :, 0] < 185.0) & (~water_mask) & (~altar_exclusion)
    base_land[dark_ground_leak & near_road] = road_fill_col
    base_land[dark_ground_leak & (~near_road) & near_sand] = sand_fill_col

    wet_reach = 74.0 + 14.0 * np.sin(yy * 0.038 + 0.5) + 7.0 * np.cos(yy * 0.092 - 0.8)
    wet_alpha = np.clip(1.0 - np.clip((dry_dist - wet_reach * 0.58) / (wet_reach * 0.42), 0.0, 1.0), 0.0, 1.0)
    wet_zone = (~water_mask) & sand_mask_early & (wet_alpha > 0.01)
    wa = wet_alpha[wet_zone, None] * 0.88
    base_land[wet_zone] = np.array([245.0, 213.0, 144.0]) * wa + base_land[wet_zone] * (1.0 - wa)

    # Composite botanical grass shadow + scalloped grass overhang + interior meadow grass!
    near_border = np.abs(signed_grass_dist) <= 13.0
    interior_grass = np.clip((signed_grass_dist - 1.2) / 2.2, 0.0, 1.0)[:, :, None]
    sh_factor = np.where(near_border & (~water_mask), 1.0 - edge_sh * 0.20, 1.0)[:, :, None]
    base = base_land * sh_factor
    ea = np.where(near_border & (~water_mask), edge_a, 0.0)[:, :, None]
    base = base * (1.0 - ea) + edge_rgb * ea
    base = base * (1.0 - interior_grass) + grass_rgb * interior_grass

    # Signature hand-drawn RPG grass border: sunlit inner grass highlight + crisp dark olive-brown ink contour!
    inner_rim = (signed_grass_dist >= 0.8) & (signed_grass_dist <= 2.4) & (~water_mask) & (~altar_exclusion)
    base[inner_rim] = np.clip(base[inner_rim] * 0.75 + np.array([196.0, 212.0, 96.0]) * 0.25, 0.0, 255.0)
    lip_line = (np.abs(signed_grass_dist) < 0.95) & (~water_mask) & (~altar_exclusion)
    base[lip_line] = base[lip_line] * 0.34 + np.array([72.0, 82.0, 36.0]) * 0.66

    # Note: do NOT darken around altar with walls contact shadow!
    shadow = np.asarray(Image.fromarray(contact_tex, mode="L").resize((w, h), Image.Resampling.BILINEAR), dtype=np.float32)[:, :, None] / 255.0
    shadow_safe = np.where(((xx >= 900) & (xx <= 1150) & (yy >= 190) & (yy <= 465))[:, :, None], 0.0, shadow)
    base *= (1.0 - 0.08 * shadow_safe)

    # 2. Multi-Depth Ocean + v3.4 Dual-Scrolling Erosion & Asymmetric Swash
    sea_dist = ndimage.distance_transform_edt(water_mask).astype(np.float32)
    d_norm = np.clip(sea_dist / 165.0, 0.0, 1.0)
    c_shallow = np.array([124.0, 216.0, 206.0], dtype=np.float32)
    c_mid = np.array([68.0, 186.0, 188.0], dtype=np.float32)
    c_deep = np.array([54.0, 146.0, 180.0], dtype=np.float32)
    sea_rgb = np.where(
        (d_norm < 0.42)[:, :, None],
        c_shallow * (1.0 - (d_norm / 0.42)[:, :, None]) + c_mid * (d_norm / 0.42)[:, :, None],
        c_mid * (1.0 - ((d_norm - 0.42) / 0.58)[:, :, None]) + c_deep * ((d_norm - 0.42) / 0.58)[:, :, None],
    )
    for rx_u, ry_u, rad_u in [(322, 98, 68), (192, 268, 48), (244, 494, 74), (202, 566, 50), (304, 602, 56)]:
        r_u = np.sqrt((xx - rx_u) ** 2 + ((yy - ry_u) * 1.2) ** 2)
        sea_rgb *= (1.0 - np.exp(-((r_u / rad_u) ** 2)) * 0.18)[:, :, None]

    wave_assets = HandPaintedWaveAssets(ROOT / "assets/effects")
    ribbon_field = ShorelineRibbonField(water_mask, surf_band_px=64.0, swash_runup_px=25.5)
    base = wave_assets.render_water_and_shore(
        dry_land_rgb=base,
        sea_base_rgb=sea_rgb,
        field=ribbon_field,
        sand_allowed_mask=sand_mask_early,
        props_rgba=None,
        u_loop_01=0.22,
        n_wave_cycles=2,
    )

    cloud_x_env = np.clip(1.0 - xx / 156.0, 0.0, 1.0) ** 1.2
    cloud_y_lobes = np.clip(0.95 - 0.50 * np.exp(-((yy - 250.0) / 68.0) ** 2), 0.30, 1.0)
    cloud_billow = 0.60 + 0.22 * np.sin(yy * 0.024 + 0.5) * np.cos(xx * 0.025)
    # Clean crystal-clear ocean surface matching mau.gif

    # 3. Hand-Drawn Warm Coastal Sandstone Cliff + Continuous Ochre Earthen NE Bank + Scalloped Hills
    contours_npz = np.load(map_dir / "smooth_contours.npz")
    nc_mask = contours_npz["north_cliff"]
    ne_mask = contours_npz["ne_ridge"]
    sh_t1_mask = contours_npz["south_hills_t1"]
    sh_t2_mask = contours_npz["south_hills_t2"]

    canvas_arr = base.copy()
    sandstone_cliff_rgb = procedural_cliff_rock_face(w, h, rock_warm, base_tone=(184.0, 146.0, 104.0))

    # (a) Northern Warm Coastal Sandstone Cliff (x=502..785) + Scalloped Overhanging Grass Lip
    nc_top_grass = apply_meadow_tufts_shader(grass_atlas, np.clip(grass_meadow + np.array([7.0, 8.0, 3.0]), 0, 255), nc_mask)
    ys_nt, xs_nt = np.nonzero(nc_mask)
    canvas_arr[ys_nt, xs_nt] = nc_top_grass[ys_nt, xs_nt]

    nc_south_rim = np.zeros_like(nc_mask)
    nc_south_rim[:-1, :] = nc_mask[:-1, :] & (~nc_mask[1:, :])
    cliff_h = 38
    ys_nc, xs_nc = np.nonzero(nc_south_rim)
    for py, px in zip(ys_nc, xs_nc):
        if px > 786:
            continue
        taper = min(1.0, max(0.18, (788.0 - px) / 62.0)) if px > 726 else 1.0
        buttress = 4.5 * math.sin(px * 0.082 + 0.4) + 2.5 * math.cos(px * 0.19)
        cur_ch = max(6, int(round((cliff_h + buttress) * taper)))
        for wy in range(cur_ch):
            ty = py + wy
            if 0 <= ty < h:
                v_shade = 1.06 - 0.20 * (wy / float(max(6, cur_ch)))
                if wy < 4:
                    v_shade *= 0.74
                canvas_arr[ty, px] = np.clip(sandstone_cliff_rgb[ty, px] * v_shade, 0, 255)
        if 0 <= py + cur_ch < h:
            canvas_arr[py + cur_ch - 1, px] = np.array([56.0, 42.0, 30.0])
            if py + cur_ch + 2 < h:
                canvas_arr[py + cur_ch : py + cur_ch + 3, px] *= 0.85
        fringe_drop = 3 + int(2.0 * math.sin(px * 0.24) + 1.3 * math.cos(px * 0.43))
        for fd in range(-1, fringe_drop + 1):
            if 0 <= py + fd < h:
                canvas_arr[py + fd, px] = np.array([54.0, 70.0, 26.0]) if fd == fringe_drop else nc_top_grass[py, px] * 0.96

    # (b) Continuous NE Hand-Drawn Warm Ochre Earthen Bank from y=0 (x=1076) all the way to (1236, 142)!
    ne_top_grass = apply_meadow_tufts_shader(grass_atlas, grass_meadow, ne_mask)
    ys_ne, xs_ne = np.nonzero(ne_mask)
    canvas_arr[ys_ne, xs_ne] = ne_top_grass[ys_ne, xs_ne]

    # Compute 2D outer distance from ne_mask toward SW (left + down) so vertical upper segment y=0..55 renders cleanly!
    ne_shift = ndimage.shift(ne_mask.astype(np.uint8), shift=(11, -7), mode="nearest") > 0
    ne_slope_band = ne_shift & (~ne_mask) & (xx < 1236) & (~road_mask)
    dist_from_ne = ndimage.distance_transform_edt(~ne_mask)
    ys_nb, xs_nb = np.nonzero(ne_slope_band)
    for py, px in zip(ys_nb, xs_nb):
        d_ne = dist_from_ne[py, px]
        hatch = -14.0 if ((px + py // 2) % 11 in (0, 1)) else (5.0 * math.sin(px * 0.19 + py * 0.13))
        shade_t = max(0.76, 1.04 - 0.022 * d_ne)
        canvas_arr[py, px] = np.clip((np.array([196.0, 166.0, 114.0]) + hatch) * shade_t, 0, 255)

    ne_outer_ink = ne_slope_band & (~ndimage.binary_erosion(ne_slope_band | ne_mask, iterations=2, border_value=1)) & (yy >= 1)
    canvas_arr[ne_outer_ink] = np.array([74.0, 62.0, 36.0])
    ne_top_lip = ne_mask & (~ndimage.binary_erosion(ne_mask, iterations=2, border_value=1)) & (xx < 1234) & (yy >= 2) & (yy < 144)
    canvas_arr[ne_top_lip] = np.array([62.0, 78.0, 30.0])

    # (c) Smooth Scalloped Multi-Tier Southern & SE Hills with Botanical Tufts
    hill_tuft_t1 = apply_meadow_tufts_shader(grass_atlas, grass_hill_t1, sh_t1_mask)
    hill_tuft_t2 = apply_meadow_tufts_shader(grass_atlas, grass_hill_t2, sh_t2_mask)
    for h_mask, t_grass in [(sh_t1_mask, hill_tuft_t1), (sh_t2_mask, hill_tuft_t2)]:
        ys_h, xs_h = np.nonzero(h_mask)
        canvas_arr[ys_h, xs_h] = t_grass[ys_h, xs_h]
        north_rim = np.zeros_like(h_mask)
        north_rim[1:, :] = h_mask[1:, :] & (~h_mask[:-1, :]) & (~road_mask[:-1, :])
        ys_r, xs_r = np.nonzero(north_rim)
        for py, px in zip(ys_r, xs_r):
            if py >= h - 4:
                continue
            for s_dy in range(-6, 0):
                if 0 <= py + s_dy < h and not road_mask[py + s_dy, px]:
                    canvas_arr[py + s_dy, px] *= (0.86 + 0.02 * abs(s_dy))
            for r_dy in (0, 1):
                if 0 <= py + r_dy < h:
                    canvas_arr[py + r_dy, px] = np.array([52.0, 70.0, 26.0])
            if (px % 9) in (0, 1) and py + 2 < h:
                canvas_arr[py + 2, px] = np.array([62.0, 84.0, 32.0])

    canvas = Image.fromarray(np.clip(np.round(canvas_arr), 0, 255).astype(np.uint8), mode="RGB").convert("RGBA")

    # 4. Render Sculpted 3D Weathered Cut-Stone Altar + Botanical Mossy Grass Terrace Ring + Inner Curb
    draw_sculpted_3d_stone_altar(canvas, ground_rgb, grass_atlas)

    # 5. Render 4-Directional Hand-Drawn Cut-Stone Staircases (stairs:5 from SHEET_6!)
    for st in layout.get("stairs", []):
        sid = int(st["asset"].split(":")[1])
        s_img = Image.open(ROOT / stairs_by_id[sid]["file"]).convert("RGBA")
        sx0, sy0 = st["start"]
        sx1, sy1 = st["end"]
        dx, dy = sx1 - sx0, sy1 - sy0
        if abs(dx) > abs(dy):
            rot_img = s_img.rotate(-90 if dx > 0 else 90, expand=True)
            sw_px = int(round(abs(dx) + 2))
            sh_px = int(round(st["width"]))
        else:
            rot_img = s_img if dy < 0 else s_img.rotate(180, expand=True)
            sw_px = int(round(st["width"]))
            sh_px = int(round(abs(dy) + 2))
        st_r = rot_img.resize((max(16, sw_px), max(16, sh_px)), Image.Resampling.LANCZOS)
        cx = int(round((sx0 + sx1) * 0.5)) - st_r.width // 2
        cy = int(round((sy0 + sy1) * 0.5)) - floor_step_px // 2 - st_r.height // 2
        canvas.alpha_composite(st_r, (max(0, cx), max(0, cy)))

    # 6. Render Reusable Catalog Sprites (Y-sorted with soft ground contact shadows)
    def obj_sort_key(o: dict):
        iid = int(o["asset"].split(":")[1])
        ent = icons_by_id[iid]
        if iid in (62, 65):
            return (-1, o["point"][1], o["point"][0])
        flat = ent.get("projection") == "ground" or o.get("layer") == "Flowers"
        return (0 if flat else 1, o["point"][1], o["point"][0])

    for obj in sorted(layout["objects"], key=obj_sort_key):
        iid = int(obj["asset"].split(":")[1])
        ent = icons_by_id[iid]
        spr = Image.open(ROOT / ent["file"]).convert("RGBA")
        ow = max(8, int(round(obj["width"])))
        oh = int(round(obj["height"])) if "height" in obj else max(8, int(round(spr.height * (ow / spr.width))))
        spr_r = spr.resize((ow, oh), Image.Resampling.LANCZOS)
        ax, ay = ent.get("anchor", [0.5, 0.9])
        fl = int(obj.get("floor", 0))
        lift = fl * floor_step_px
        px = int(round(obj["point"][0] - ow * ax))
        py = int(round(obj["point"][1] - oh * ay)) - lift

        if ent.get("projection") != "ground" and ow >= 32:
            sh_img = Image.new("RGBA", (int(ow * 0.66), max(8, int(ow * 0.22))), (0, 0, 0, 0))
            ImageDraw.Draw(sh_img).ellipse([0, 0, sh_img.width - 1, sh_img.height - 1], fill=(22, 30, 16, 56))
            sh_img = sh_img.filter(ImageFilter.GaussianBlur(radius=3))
            sx_p = int(round(obj["point"][0])) - sh_img.width // 2
            sy_p = int(round(obj["point"][1])) - lift - sh_img.height // 2
            if 0 <= sx_p < w - sh_img.width and 0 <= sy_p < h - sh_img.height:
                canvas.alpha_composite(sh_img, (sx_p, sy_p))

        x_src, y_src = max(0, -px), max(0, -py)
        x_dst, y_dst = max(0, px), max(0, py)
        cw_c = min(ow - x_src, w - x_dst)
        ch_c = min(oh - y_src, h - y_dst)
        if cw_c > 0 and ch_c > 0:
            canvas.alpha_composite(spr_r.crop((x_src, y_src, x_src + cw_c, y_src + ch_c)), (x_dst, y_dst))

    # 7. Render Altar Campfire Warm Halo & Cyan Lantern Glow
    eff_layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for eff in layout.get("effects", []):
        if not eff.get("enabled", True):
            continue
        k = int(eff["kind"])
        ex, ey = eff["point"]
        fl = int(eff.get("floor", 0))
        ey_scr = ey - fl * floor_step_px
        ew = int(round(float(eff["width"])))
        if k == 5:
            gw = int(ew * 1.65)
            glow = Image.new("RGBA", (gw, gw), (0, 0, 0, 0))
            ImageDraw.Draw(glow).ellipse([8, 8, gw - 9, gw - 9], fill=(255, 168, 48, 72))
            glow = glow.filter(ImageFilter.GaussianBlur(radius=15))
            eff_layer.alpha_composite(glow, (max(0, int(ex - gw * 0.5)), max(0, int(ey_scr - gw * 0.55))))
        elif k == 7:
            gw = int(ew * 1.3)
            glow = Image.new("RGBA", (gw, gw), (0, 0, 0, 0))
            ImageDraw.Draw(glow).ellipse([6, 6, gw - 7, gw - 7], fill=(52, 238, 246, 98))
            glow = glow.filter(ImageFilter.GaussianBlur(radius=11))
            eff_layer.alpha_composite(glow, (max(0, int(ex - gw * 0.5)), max(0, int(ey_scr - gw * 0.5))))

    canvas.alpha_composite(eff_layer)
    preview_path = map_dir / "preview.png"
    canvas.convert("RGB").save(preview_path, optimize=True)
    return preview_path


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--reference", type=Path, default=DEFAULT_REF)
    p.add_argument("--output", default="maps/coastal_altar")
    p.add_argument("--skip-sprites", action="store_true")
    args = p.parse_args()

    if not args.skip_sprites:
        cat = extract_coastal_sprites()
        print(f"[Auto-Sprites v3.2] Extracted catalog icons={len(cat['icon'])}, stairs={len(cat['stairs'])}")
    layout = build_coastal_altar_map(args.reference, args.output)
    print(f"[Auto-Builder v3.2] Built {args.output}: size={layout['size']}, objects={len(layout['objects'])}, stairs={len(layout['stairs'])}, effects={len(layout['effects'])}")


if __name__ == "__main__":
    main()
