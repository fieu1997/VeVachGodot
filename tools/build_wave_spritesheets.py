#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Bake VeVachGodot 4.0's 100% Seamless 2.5D Animal Crossing / Coral Island Shoreline Texture:
  assets/effects/seafoam_erosion_tile.png (512x512 RGBA, 100% periodic wrap on X and Y!)

Channels:
  - Channel R: Multi-radius Poisson-disc `d1` field (0.0 at rounded hole centers -> 1.0 on creamy foam sheet!).
               Thresholding `smoothstep(r_hole, r_hole + aa, R)` produces Animal Crossing's iconic
               plump, smooth, rounded sand-showing cutouts that expand & dissolve smoothly during backwash!
  - Channel G: Finer secondary Poisson-disc `d1` field for smaller nested foam holes & edge scallops.
  - Channel B: Smooth 2.5D wave surface normal X (`0.5 + 0.5 * nx`) for underwater sand refraction & sun glints.
  - Channel A: Smooth 2.5D wave surface normal Y (`0.5 + 0.5 * ny`) + gentle wave-crest modulation.
"""
from __future__ import annotations

from pathlib import Path
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[1]


def periodic_bicubic_noise(size: int, freq: int, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    grid = rng.uniform(0.0, 1.0, (freq, freq)).astype(np.float32)
    tiled = np.tile(grid, (3, 3))
    im = Image.fromarray(np.clip(tiled * 255.0, 0, 255).astype(np.uint8), mode="L")
    up = im.resize((size * 3, size * 3), Image.Resampling.BICUBIC)
    return np.asarray(up, dtype=np.float32)[size : size * 2, size : size * 2] / 255.0


def periodic_fbm(size: int, freqs_amps: list[tuple[int, float]], seed: int) -> np.ndarray:
    acc = np.zeros((size, size), dtype=np.float32)
    tot = 0.0
    for idx, (freq, amp) in enumerate(freqs_amps):
        acc += periodic_bicubic_noise(size, freq, seed + idx * 31) * amp
        tot += amp
    acc /= max(1e-5, tot)
    p2, p98 = float(np.percentile(acc, 2)), float(np.percentile(acc, 98))
    return np.clip((acc - p2) / max(1e-5, p98 - p2), 0.0, 1.0)


def acnh_rounded_hole_d1_field(size: int, grid_n: int, seed: int, warp_px: float = 14.0) -> np.ndarray:
    """
    Build Animal Crossing: New Horizons' rounded swash-cutout distance field `d1`:
      - Stratified jittered centers with varied hole radii `r_i` on a seamless torus.
      - Normalized radial distance `min_i( dist(p, c_i) / r_i )` -> `0.0` at every hole center,
        rising smoothly around circular/oval contours to `~1.0` in the creamy foam bridges!
      - Gentle low-frequency warp makes holes organically oval/pebble-shaped (never stiff circles,
        and ZERO straight polygon lines when thresholded at r_hole in 0.28..0.75!).
    """
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[:size, :size].astype(np.float32)

    wx = (periodic_fbm(size, [(3, 0.7), (6, 0.3)], seed + 17) - 0.5) * warp_px
    wy = (periodic_fbm(size, [(3, 0.7), (6, 0.3)], seed + 29) - 0.5) * warp_px
    qx = np.mod(xx + wx, size)
    qy = np.mod(yy + wy, size)

    step = size / float(grid_n)
    half = size * 0.5
    d_min = np.full((size, size), 1e9, dtype=np.float32)

    for gy in range(grid_n):
        for gx in range(grid_n):
            cx = (gx + 0.16 + 0.68 * rng.random()) * step
            cy = (gy + 0.16 + 0.68 * rng.random()) * step
            # Varied hole sizes (big & medium soft oval cutouts just like Animal Crossing's beach foam!)
            rad = step * (0.48 + 0.34 * rng.random())
            dx = np.abs(qx - cx)
            dx = np.where(dx > half, size - dx, dx)
            dy = np.abs(qy - cy)
            dy = np.where(dy > half, size - dy, dy)
            dist_norm = np.sqrt(dx * dx + dy * dy) / rad
            d_min = np.minimum(d_min, dist_norm)

    # Smooth slightly with wrap so hole intersections form soft rounded peanut/clover curves (zero sharp cusps!)
    d_smooth = ndimage.gaussian_filter(np.clip(d_min, 0.0, 1.35), sigma=2.2, mode="wrap")
    p1, p99 = float(np.percentile(d_smooth, 1.0)), float(np.percentile(d_smooth, 99.0))
    return np.clip((d_smooth - p1) / max(1e-4, p99 - p1), 0.0, 1.0)


def main():
    size = 512
    # Channel R: Primary plump Animal Crossing swash hole field (7x7 = 49 varied oval cutouts per 512px)
    ch_r = acnh_rounded_hole_d1_field(size, grid_n=7, seed=701, warp_px=16.0)
    # Channel G: Secondary smaller hole field (11x11 = 121 smaller cutouts)
    ch_g = acnh_rounded_hole_d1_field(size, grid_n=11, seed=702, warp_px=11.0)

    # Channels B & A: Smooth 2.5D water wave height -> periodic surface normals (nx, ny) encoded in [0, 1]
    h_wave = periodic_fbm(size, [(3, 0.45), (6, 0.35), (12, 0.20)], seed=703)
    gy = (np.roll(h_wave, -1, axis=0) - np.roll(h_wave, 1, axis=0)) * 0.5
    gx = (np.roll(h_wave, -1, axis=1) - np.roll(h_wave, 1, axis=1)) * 0.5
    scale_n = 18.0
    nx = gx * scale_n
    ny = gy * scale_n
    nz = np.ones_like(nx)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    ch_b = np.clip(0.5 + 0.5 * (nx * inv_len), 0.0, 1.0)
    ch_a = np.clip(0.5 + 0.5 * (ny * inv_len), 0.0, 1.0)

    rgba = np.clip(np.round(np.stack([ch_r, ch_g, ch_b, ch_a], axis=2) * 255.0), 0, 255).astype(np.uint8)
    out_path = ROOT / "assets/effects/seafoam_erosion_tile.png"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgba, mode="RGBA").save(out_path, optimize=True)
    print(f"Baked 2.5D Animal Crossing Swash Cutout & Wave Normal Tile v4.0: {out_path} ({out_path.stat().st_size / 1024:.1f} KB)")


if __name__ == "__main__":
    main()
