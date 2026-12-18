#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
VeVachGodot 4.0 — True 2.5D Shoreline Wave, Underwater Sand Refraction & Glossy Wet-Sand Engine
Modeled directly on Animal Crossing: New Horizons & Coral Island 2.5D coastal shaders:
  1) Crystal-Clear Shallow Water + Refracted Sloping Golden Sandbed (Beer-Lambert Transmittance):
     Eliminates the flat 2D cut line between sand and blue paint! Near the beach (0..38px), water is
     transparent so the sloping golden sandbed, subtle underwater sand ripples, and submerged rock
     feet shine through with gentle 2.5D normal refraction, smoothly absorbing into mint-jade ->
     tropical turquoise -> rich deep ocean azure!
  2) Dual-Panning 2.5D Wave Normals + Daytime Ocean Sun Specular Glints:
     Smooth 2.5D water volume shading + delicate dancing diamond sunlight sparkles offshore.
  3) Approaching 2.5D Shoaling Waves with 3D Under-Crest Shadow & Subsurface Mint Glow:
     2 calm, graceful waves glide across the turquoise shelf casting a subtle 3D shadow onto the
     shallow seabed ahead of the crest, glowing translucent emerald-mint through the wave belly,
     and topped by a soft creamy-white cel-shaded crest!
  4) Iconic Animal Crossing Perforated Swash Sheet + 3D Lip Shadow on Sand:
     Generous 24-30px tide glide onto the golden sand casting a crisp 2px 3D water-lip shadow,
     edged by a smooth rounded creamy-white rim and filled with plump, rounded `d1` cutouts that
     reveal the wet golden sand underneath — expanding smoothly until the foam dissolves during retreat!
  5) Glossy Sky-Reflecting Wet Sand (`Darkened Caramel Sand + Specular Sky Sheen`):
     Freshly uncovered wet sand glistens with cool sky/sun specular highlights before drying softly!
"""
from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[1]


def smoothstep(e0: np.ndarray | float, e1: np.ndarray | float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - e0) / np.maximum(1e-5, e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def acnh_swash_curve(p: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    2.5D Animal Crossing / Coral Island Swash Lifecycle for p in [0, 1):
      returns (run_01, rim_alpha, hole_radius, sheet_alpha, wet_gloss):
        - [0.00, 0.06): Brief calm breath while previous wet sand finishes drying
        - [0.06, 0.44): Smooth sinusoidal surge up the golden beach; swash sheet has compact
                        rounded sand-showing holes (`hole_radius ~ 0.26..0.34`)
        - [0.44, 0.54): Gentle lingering crest pause on the sand
        - [0.54, 0.92): Graceful backwash — rounded sand-showing holes EXPAND (`0.35 -> 0.82`)
                        so the milky foam blanket naturally thins into lacy arcs & vanishes,
                        revealing freshly-wetted GLOSSY SPECULAR SAND behind it!
        - [0.92, 1.00): Wet sand sheen gradually soaks in & dries before the next wave
    """
    p = np.mod(p, 1.0).astype(np.float32)
    run = np.zeros_like(p)
    rim = np.zeros_like(p)
    hole_r = np.ones_like(p) * 0.90
    sheet = np.zeros_like(p)
    wet = np.zeros_like(p)

    # [0.00, 0.06): Drying tail from previous cycle
    m0 = p < 0.06
    q0 = np.clip(p / 0.06, 0.0, 1.0)
    wet = np.where(m0, 0.32 * (1.0 - smoothstep(0.0, 1.0, q0)), wet)

    # [0.06, 0.44): Smooth 2.5D swash run-up onto beach
    m1 = (p >= 0.06) & (p < 0.44)
    q1 = np.clip((p - 0.06) / 0.38, 0.0, 1.0)
    r1 = np.sin(q1 * (math.pi * 0.5)) ** 0.92
    run = np.where(m1, r1, run)
    rim = np.where(m1, smoothstep(0.02, 0.18, q1) * 0.95, rim)
    hole_r = np.where(m1, 0.15 + 0.09 * q1, hole_r)
    sheet = np.where(m1, smoothstep(0.03, 0.20, q1) * 0.90, sheet)
    wet = np.where(m1, np.maximum(r1 * 0.85, 0.32 * (1.0 - smoothstep(0.0, 0.35, q1))), wet)

    # [0.44, 0.54): Gentle lingering pause at peak high-water line
    m2 = (p >= 0.44) & (p < 0.54)
    q2 = np.clip((p - 0.44) / 0.10, 0.0, 1.0)
    run = np.where(m2, 1.0 - 0.02 * (q2 * q2), run)
    rim = np.where(m2, 0.95 - 0.10 * q2, rim)
    hole_r = np.where(m2, 0.24 + 0.06 * q2, hole_r)
    sheet = np.where(m2, 0.90 - 0.05 * q2, sheet)
    wet = np.where(m2, 1.0, wet)

    # [0.54, 0.92): Graceful retreat — holes expand wide (`0.42 -> 0.86`) dissolving the foam sheet!
    m3 = (p >= 0.54) & (p < 0.92)
    q3 = np.clip((p - 0.54) / 0.38, 0.0, 1.0)
    r3 = np.maximum(0.0, np.cos(q3 * (math.pi * 0.5))) ** 1.32
    run = np.where(m3, 0.98 * r3, run)
    rim = np.where(m3, 0.85 * ((1.0 - q3) ** 1.55), rim)
    hole_r = np.where(m3, 0.30 + 0.54 * (q3 ** 0.85), hole_r)
    sheet = np.where(m3, 0.85 * ((1.0 - q3) ** 1.15), sheet)
    # Wet sand gloss peaks at 1.0 right as water uncovers it, then slowly begins soaking in
    wet = np.where(m3, 1.0 - 0.38 * (q3 ** 1.15), wet)

    # [0.92, 1.00): Exposed wet sand sheen fades from 0.62 -> 0.32
    m4 = p >= 0.92
    q4 = np.clip((p - 0.92) / 0.08, 0.0, 1.0)
    wet = np.where(m4, 0.62 - 0.30 * q4, wet)

    return run, rim, hole_r, sheet, wet


class ShorelineRibbonField:
    """Precomputes smooth 2.5D shoreline SDF, unit normal field, fetch openness & undulating lobes."""

    def __init__(
        self,
        water_mask: np.ndarray,
        surf_band_px: float = 88.0,
        swash_runup_px: float = 24.0,
    ):
        self.water_mask = water_mask.astype(bool)
        self.h, self.w = self.water_mask.shape
        self.surf_band_px = float(surf_band_px)
        self.swash_runup_px = float(swash_runup_px)

        dist_sea = ndimage.distance_transform_edt(self.water_mask).astype(np.float32)
        dist_land = ndimage.distance_transform_edt(~self.water_mask).astype(np.float32)
        raw_d = dist_sea - dist_land

        self.raw_d = ndimage.gaussian_filter(raw_d, sigma=1.6).astype(np.float32)
        self.signed_d = ndimage.gaussian_filter(raw_d, sigma=6.8).astype(np.float32)
        self.dist_sea = dist_sea
        self.dist_land = dist_land

        # Smooth unit shore normal (nx, ny) pointing from beach (+d) out to sea (0.0px seam on 360° islands!)
        d_ultra = ndimage.gaussian_filter(raw_d, sigma=9.0)
        gy, gx = np.gradient(d_ultra)
        g_mag = np.sqrt(gx * gx + gy * gy)
        valid_n = np.clip(g_mag / 0.35, 0.0, 1.0)
        self.nx = (gx / np.maximum(1e-4, g_mag) * valid_n).astype(np.float32)
        self.ny = (gy / np.maximum(1e-4, g_mag) * valid_n).astype(np.float32)

        # Fetch openness + narrow-island/spit inland width clamp so waves never cross over narrow sandbars!
        local_depth = ndimage.maximum_filter(dist_sea, size=45)
        open_smooth = ndimage.gaussian_filter(local_depth, sigma=16.0)
        self.openness = np.clip(open_smooth / 54.0, 0.45, 1.0).astype(np.float32)

        max_inland = ndimage.maximum_filter(dist_land, size=35)
        inland_cap = np.clip(ndimage.gaussian_filter(max_inland, sigma=8.0) / 28.0, 0.35, 1.0).astype(np.float32)
        self.swash_cap = np.minimum(self.openness, inland_cap)

        yy, xx = np.mgrid[: self.h, : self.w].astype(np.float32)
        self.xx = xx
        self.yy = yy

        # Gentle alongshore phase delay so waves roll naturally along curved bays & around islands
        self.along_delay = (
            0.14 * np.sin(xx * 0.0068 + yy * 0.0080)
            + 0.06 * np.cos(xx * 0.013 - yy * 0.011)
        ).astype(np.float32)

        # Soft organic Animal Crossing beach-lobe undulation (~130px wavelength)
        self.lobe_wave = (
            0.55 * np.sin(xx * 0.038 + yy * 0.034 + 0.5)
            + 0.45 * np.cos(xx * 0.024 - yy * 0.041 - 0.8)
        ).astype(np.float32)


class HandPaintedWaveAssets:
    """VeVachGodot 4.0 — 2.5D Animal Crossing & Coral Island Shoreline & Refraction Renderer."""

    def __init__(self, effects_dir: Path | None = None):
        eff = effects_dir or (ROOT / "assets/effects")
        tile_path = eff / "seafoam_erosion_tile.png"
        self.tile = np.asarray(Image.open(tile_path).convert("RGBA"), dtype=np.float32) / 255.0
        self.ts = self.tile.shape[0]

        sand_path = ROOT / "assets/terrain/ground/17.png"
        self.sand_tex = np.asarray(Image.open(sand_path).convert("RGB"), dtype=np.float32)

    def _sample_tile(self, u: np.ndarray, v: np.ndarray) -> np.ndarray:
        ts = self.ts
        px = np.mod(u * ts, ts)
        py = np.mod(v * ts, ts)
        x0 = np.floor(px).astype(np.int32) % ts
        x1 = (x0 + 1) % ts
        y0 = np.floor(py).astype(np.int32) % ts
        y1 = (y0 + 1) % ts
        wx = (px - np.floor(px))[..., None]
        wy = (py - np.floor(py))[..., None]
        t = self.tile
        return (t[y0, x0] * (1.0 - wx) + t[y0, x1] * wx) * (1.0 - wy) + (t[y1, x0] * (1.0 - wx) + t[y1, x1] * wx) * wy

    def _sample_sand(self, x: np.ndarray, y: np.ndarray) -> np.ndarray:
        sh, sw, _ = self.sand_tex.shape
        px = np.mod(x, sw)
        py = np.mod(y, sh)
        x0 = np.floor(px).astype(np.int32) % sw
        x1 = (x0 + 1) % sw
        y0 = np.floor(py).astype(np.int32) % sh
        y1 = (y0 + 1) % sh
        wx = (px - np.floor(px))[..., None]
        wy = (py - np.floor(py))[..., None]
        s = self.sand_tex
        return (s[y0, x0] * (1.0 - wx) + s[y0, x1] * wx) * (1.0 - wy) + (s[y1, x0] * (1.0 - wx) + s[y1, x1] * wx) * wy

    def render_water_and_shore(
        self,
        dry_land_rgb: np.ndarray,
        sea_base_rgb: np.ndarray,
        field: ShorelineRibbonField,
        sand_allowed_mask: np.ndarray | None,
        props_rgba: np.ndarray | None,
        u_loop_01: float,
        n_wave_cycles: int = 2,
    ) -> np.ndarray:
        xx, yy = field.xx, field.yy
        nx, ny = field.nx, field.ny
        w_mask = field.water_mask
        s_allow = sand_allowed_mask if sand_allowed_mask is not None else (~w_mask)
        opn = field.openness

        # =========================================================================================
        # 1) DUAL-PANNING 2.5D WAVE NORMALS (for Underwater Sand Refraction, 3D Shading & Glints!)
        # =========================================================================================
        nA = self._sample_tile(xx / 210.0 - 1.0 * u_loop_01, yy / 220.0 + 1.0 * u_loop_01)
        nB = self._sample_tile(
            (xx * 0.866 - yy * 0.50) / 155.0 + 1.0 * u_loop_01 + 0.37,
            (xx * 0.50 + yy * 0.866) / 165.0 - 1.0 * u_loop_01 + 0.61,
        )
        wnx = (nA[:, :, 2] - 0.5) * 1.15 + (nB[:, :, 2] - 0.5) * 0.95
        wny = (nA[:, :, 3] - 0.5) * 1.15 + (nB[:, :, 3] - 0.5) * 0.95

        # =========================================================================================
        # 2) SWASH TIMING & GLOSSY SKY-REFLECTING WET SAND (Coral Island / Animal Crossing Wet Sand!)
        # =========================================================================================
        p_swash = np.mod(n_wave_cycles * u_loop_01 - field.along_delay, 1.0)
        run_01, rim_str, hole_rad, sheet_str, wet_state = acnh_swash_curve(p_swash)

        # Undulating beach reach (18..28px on open beaches, gently scaled on small islands)
        lobe_mod = 0.82 + 0.26 * (0.5 + 0.5 * field.lobe_wave) + 0.12 * (nA[:, :, 2] - 0.5)
        reach_px = field.swash_runup_px * field.swash_cap * lobe_mod
        front_d = -reach_px * run_01

        out = dry_land_rgb.copy()
        exposed_sand = s_allow & (~w_mask)

        # Wet-sand zone reaches up to peak high-water mark (`-reach_px - 2.0`)
        wet_zone = smoothstep(-reach_px - 3.5, -reach_px + 1.5, field.raw_d) * (1.0 - smoothstep(0.5, 3.0, field.raw_d))
        # Permanent damp sand right at water's edge (-4..0px)
        edge_damp = smoothstep(-5.5, -0.5, field.raw_d) * 0.55
        wet_amount = np.clip(np.maximum(edge_damp, wet_zone * wet_state), 0.0, 1.0) * np.where(exposed_sand, 1.0, 0.0)

        # (a) Rich warm caramel wet-sand darkening
        wet_darken = np.stack([1.0 - 0.19 * wet_amount, 1.0 - 0.24 * wet_amount, 1.0 - 0.33 * wet_amount], axis=-1)
        out = out * wet_darken

        # (b) 2.5D Wet-Sand Sky/Sun Specular Sheen (glistens softly when freshly uncovered by retreating water!)
        # Strongest right behind retreating water edge & catches subtle normal shimmer!
        sand_micro = 0.72 + 0.28 * np.sin(xx * 0.18 + yy * 0.14 + wnx * 4.0)
        fresh_sheen = wet_zone * (wet_state ** 1.6) * sand_micro * np.where(exposed_sand & (field.raw_d < front_d - 0.5), 1.0, 0.0)
        sheen_rgb = np.array([42.0, 56.0, 68.0], dtype=np.float32)  # Cool sky-reflection specular sheen!
        out = np.clip(out + sheen_rgb * (fresh_sheen * 0.52)[:, :, None], 0.0, 255.0)

        # =========================================================================================
        # 3) SLOPING REFRACTED GOLDEN SANDBED + BEER-LAMBERT 3D DEPTH TRANSMITTANCE!
        # =========================================================================================
        # Sample underwater golden sandbed with 2.5D wave refraction wobble + subtle underwater sand ripples!
        ref_amp = 4.2 * smoothstep(0.0, 18.0, field.dist_sea)
        rx_s = xx + wnx * ref_amp
        ry_s = yy + wny * ref_amp
        seabed = self._sample_sand(rx_s, ry_s)
        # Subtle underwater sand-bar ripples molded by shore distance + wave refraction
        sand_ripples = 0.94 + 0.06 * np.sin(field.signed_d * 0.48 + wnx * 3.2)
        # Wet submerged sand is slightly warmer/darker than dry sand
        seabed = seabed * np.array([0.92, 0.88, 0.76], dtype=np.float32) * sand_ripples[:, :, None]

        # If submerged rocks/hull exist, render their refracted underwater base onto the seabed BEFORE water absorption!
        if props_rgba is not None:
            p_a0 = props_rgba[:, :, 3] / 255.0
            sub_foot = ndimage.gaussian_filter((p_a0 > 0.30).astype(np.float32), sigma=3.5)
            # Shift slightly down-seaward + refract to look like underwater stone base sitting on seabed!
            seabed *= (1.0 - 0.42 * np.clip(sub_foot * 1.4, 0.0, 1.0))[:, :, None]

        # Beer-Lambert 3D Depth Absorption:
        # Very shallow (0..26px): golden sand shines clearly through crystal mint water!
        # Mid shelf (26..95px): vibrant Animal Crossing / Coral Island emerald-turquoise!
        # Deep ocean (>95px): rich, deep luminous cobalt-azure!
        depth_m = np.maximum(0.0, field.raw_d) / 36.0  # normalized depth in meters
        # Red absorbs fastest, Green medium, Blue slowest -> physical tropical turquoise transition!
        trans_r = np.exp(-depth_m * 2.35)
        trans_g = np.exp(-depth_m * 0.72)
        trans_b = np.exp(-depth_m * 0.46)
        trans_rgb = np.stack([trans_r, trans_g, trans_b], axis=-1) * 0.86  # 86% clear right at water's edge!

        # Scattered water volume color (luminous turquoise shelf -> deep azure ocean)
        deep_f = smoothstep(0.55, 3.2, depth_m)[:, :, None]
        vol_shallow = np.array([46.0, 198.0, 204.0], dtype=np.float32)
        vol_deep = np.array([28.0, 126.0, 186.0], dtype=np.float32)
        water_vol = vol_shallow * (1.0 - deep_f) + vol_deep * deep_f

        # Merge seamlessly with map's authored deep water palette far offshore while keeping shallow refraction!
        sea_authored = sea_base_rgb * 0.35 + water_vol * 0.65
        water_body = seabed * trans_rgb + sea_authored * (1.0 - trans_rgb)

        # 2.5D Wave Surface Normal Lighting + Daytime Sun Specular Glints!
        sun_dot = wnx * 0.62 - wny * 0.78  # Sun from top-right
        surf_shade = sun_dot * 16.0 * smoothstep(4.0, 28.0, field.dist_sea)
        water_body = np.clip(water_body + surf_shade[:, :, None] * np.array([0.65, 0.95, 1.0]), 0.0, 255.0)

        # Crisp, delicate dancing diamond sun glints offshore (dist_sea > 34px, never cluttered!)
        glint_raw = smoothstep(0.36, 0.48, sun_dot) * smoothstep(0.62, 0.82, nA[:, :, 0]) * smoothstep(32.0, 68.0, field.dist_sea)
        water_body = water_body * (1.0 - (glint_raw * 0.72)[:, :, None]) + np.array([245.0, 253.0, 255.0]) * (glint_raw * 0.72)[:, :, None]

        # =========================================================================================
        # 4) APPROACHING 2.5D SHOALING WAVES (3D Under-Crest Shadow + Emerald SSS + Soft White Lip!)
        # =========================================================================================
        d_swell = field.signed_d + field.lobe_wave * 1.8 * opn + wnx * 2.6 * opn
        surf_span = field.surf_band_px * opn

        for band_k in range(2):
            # Continuous wrap ONLY at u_tr = 1.0 <-> 0.0 (where envelope == 0.0!), ZERO step jump at u_tr = 0.5!
            u_tr = np.mod(0.5 * band_k - 0.5 * (n_wave_cycles * u_loop_01 - field.along_delay), 1.0)
            pos_d = surf_span * (u_tr ** 1.22)

            env_outer = 1.0 - smoothstep(0.56, 0.94, u_tr)
            env_inner = smoothstep(0.0, 0.10, u_tr)
            # Natural broken staggered arcs (drops cleanly to 0.0 in gaps so islands NEVER have 360° rings!)
            arc_field = 0.52 + 0.48 * np.sin(xx * 0.012 - yy * 0.014 + band_k * 2.4) + wnx * 0.45
            arc_vis = smoothstep(0.36, 0.72, arc_field)
            vis = env_outer * env_inner * arc_vis

            delta = d_swell - pos_d

            # (a) Subtle 3D Under-Wave Cast Shadow onto shallow seabed (ahead of crest!)
            under_sh = np.exp(-(((delta + 2.8) / 2.4) ** 2)) * vis * (0.16 + 0.08 * (1.0 - u_tr))
            water_body *= (1.0 - under_sh[:, :, None] * np.array([0.85, 0.55, 0.40]))

            # (b) Gentle Luminous Subsurface Mint-Jade Belly (behind crest, understated & natural!)
            sss_belly = np.exp(-(((delta - 3.6) / 4.8) ** 2)) * vis * (0.18 + 0.12 * (1.0 - u_tr))
            water_body = water_body * (1.0 - sss_belly[:, :, None]) + np.array([112.0, 238.0, 230.0]) * sss_belly[:, :, None]

            # (c) Delicate Creamy-White 2.5D Wavelet Crest + Subtle Rounded-Hole Trim
            crest_w = (1.35 + 0.85 * (1.0 - u_tr)) * np.clip(opn, 0.72, 1.0)
            crest_lip = np.exp(-((delta / crest_w) ** 2)) * vis * (0.48 + 0.28 * (1.0 - u_tr))

            q_wave_x = xx + nx * (0.42 * np.clip(field.signed_d, 0.0, 90.0) - pos_d * 0.80)
            q_wave_y = yy + ny * (0.42 * np.clip(field.signed_d, 0.0, 90.0) - pos_d * 0.80)
            w_cut = self._sample_tile(q_wave_x / 155.0 + band_k * 0.37, q_wave_y / 155.0 + band_k * 0.51)
            trail_env = np.where((delta >= 0.0) & (delta <= 7.5 * opn), 1.0 - delta / np.maximum(1.0, 7.5 * opn), 0.0)
            trail_foam = smoothstep(0.36 + 0.42 * (1.0 - trail_env), 0.48 + 0.42 * (1.0 - trail_env), w_cut[:, :, 0]) * trail_env * vis * 0.56

            tot_crest = np.maximum(crest_lip, trail_foam)
            water_body = water_body * (1.0 - tot_crest[:, :, None]) + np.array([246.0, 253.0, 255.0]) * tot_crest[:, :, None]

        # Blend shallow-to-deep ocean smoothly onto `out` across `d = -1.2 .. +1.8` (soft natural water's edge!)
        d_edge = field.raw_d + wnx * 0.9
        sea_alpha = smoothstep(-1.0, 1.8, d_edge) * np.where(s_allow | w_mask, 1.0, 0.0)
        out = out * (1.0 - sea_alpha[:, :, None]) + water_body * sea_alpha[:, :, None]

        # =========================================================================================
        # 5) ICONIC ANIMAL CROSSING PERFORATED SWASH SHEET + 3D WATER-LIP SHADOW ON SAND!
        # =========================================================================================
        d_sw = field.raw_d + field.lobe_wave * 1.4 * opn + wnx * 1.6 * opn
        swash_active = smoothstep(0.01, 0.07, run_01) * np.where(s_allow | w_mask, 1.0, 0.0)

        # (a) 3D Lip Cast Shadow on Golden Sand (`1.2..3.6px` shoreward ahead of `front_d`!)
        lip_shadow = (
            np.exp(-(((d_sw - (front_d - 1.8)) / 1.55) ** 2))
            * sheet_str * swash_active * 0.20
        )
        out *= (1.0 - lip_shadow[:, :, None] * np.array([0.85, 0.92, 1.05]))

        # (b) Sample `d1` Rounded-Hole Field Advected WITH the Swash Wave (`-front_d` along shore normal `n`!)
        # Compressing slightly (`0.42 * raw_d`) makes plump oval sand-showing cutouts aligned with the beach!
        disp_sw = 0.42 * np.clip(field.raw_d, -36.0, 24.0) - front_d * 0.88
        qx_sw = xx + nx * disp_sw
        qy_sw = yy + ny * disp_sw
        sw_tile = self._sample_tile(qx_sw / 148.0, qy_sw / 148.0)
        # Combine primary large holes (R) and smaller nested holes (G) for organic multi-size ACNH cutouts!
        d1_holes = np.minimum(sw_tile[:, :, 0], sw_tile[:, :, 1] * 1.14)

        # Swash blanket covers from `front_d` on the beach back to `d_sw = +7.5px` in shallow water
        swash_body_mask = (
            smoothstep(front_d - 0.8, front_d + 1.2, d_sw)
            * (1.0 - smoothstep(2.5, 9.5, d_sw))
            * swash_active
        )

        # Subtle crystal-aqua water glaze inside ALL of the swash sheet (even inside the holes, water wets the sand!)
        glaze_a = (swash_body_mask * sheet_str * 0.22)[:, :, None]
        out = out * (1.0 - glaze_a) + np.array([136.0, 228.0, 226.0]) * glaze_a

        # Perforated Milky-White Foam Sheet: `0.0` inside rounded holes (revealing wet golden sand!),
        # `1.0` on the smooth creamy bridges between holes! As `hole_rad` grows during retreat, holes expand & dissolve!
        # Also make holes slightly larger toward the seaward back of the swash sheet so it feathers smoothly into water!
        back_grad = smoothstep(front_d + 2.0, 7.5, d_sw) * 0.22
        eff_hole_r = np.clip(hole_rad + back_grad, 0.18, 0.94)
        perforated_foam = smoothstep(eff_hole_r, eff_hole_r + 0.11, d1_holes) * swash_body_mask * sheet_str * 0.82

        # Smooth, Continuous Creamy-White Leading Rim (`2.2 - 3.4px` crisp rounded border right at `front_d`!)
        rim_w = (1.65 + 0.55 * sw_tile[:, :, 0]) * np.clip(opn, 0.75, 1.0)
        leading_rim = np.exp(-(((d_sw - (front_d + 0.8)) / rim_w) ** 2)) * rim_str * swash_active * 0.92

        # Combine leading rim + perforated hole sheet!
        acnh_foam = np.clip(np.maximum(leading_rim, perforated_foam), 0.0, 0.94)
        # Soft pale-ice tint in thinner foam (`#DFF6FA`) + clean warm-creamy white (`#FAFEFF`) on thick rim!
        ice_tint = smoothstep(0.10, 0.50, acnh_foam) * 0.42
        cream_core = acnh_foam * 0.90
        out = out * (1.0 - ice_tint[:, :, None]) + np.array([204.0, 244.0, 250.0]) * ice_tint[:, :, None]
        out = out * (1.0 - cream_core[:, :, None]) + np.array([250.0, 254.0, 255.0]) * cream_core[:, :, None]

        # =========================================================================================
        # 6) 2.5D SUBMERGED ROCKS & HULL (Wet-Stone Specular Foot + Perforated Swash Collar!)
        # =========================================================================================
        if props_rgba is not None:
            p_rgb = props_rgba[:, :, :3].copy()
            p_a = props_rgba[:, :, 3:4] / 255.0
            submerged_obs = (p_a[:, :, 0] > 0.35) & ndimage.binary_dilation(w_mask, iterations=2)
            if np.any(submerged_obs):
                d_obs = ndimage.distance_transform_edt(~submerged_obs).astype(np.float32)
                obs_water = np.where(w_mask & (p_a[:, :, 0] < 0.35), 1.0, 0.0)
                pulse = 0.5 + 0.5 * np.sin(2.0 * math.pi * n_wave_cycles * u_loop_01 + wnx * 2.5)

                # Subtle 3D ambient occlusion + perforated ACNH foam collar hugging rock base (`1..7px`)
                ao_rock = (1.0 - smoothstep(0.4, 3.8, d_obs)) * obs_water * 0.18
                out *= (1.0 - ao_rock[:, :, None])

                rock_zone = (1.0 - smoothstep(2.5, 7.5 + 2.5 * pulse, d_obs)) * smoothstep(0.2, 1.2, d_obs) * obs_water
                rock_holes = smoothstep(0.32 + 0.25 * (1.0 - pulse), 0.46 + 0.25 * (1.0 - pulse), sw_tile[:, :, 1])
                rock_rim = np.exp(-(((d_obs - (1.4 + 0.9 * pulse)) / 1.35) ** 2)) * obs_water * (0.62 + 0.26 * pulse)
                rock_foam = np.maximum(rock_rim, rock_zone * rock_holes * 0.72)
                out = out * (1.0 - (rock_foam * 0.88)[:, :, None]) + np.array([248.0, 254.0, 255.0]) * (rock_foam * 0.88)[:, :, None]

                # Wet darkening + subtle sky specular glint on the lowest 4px of submerged rock sprites!
                dist_water_onto_rock = ndimage.distance_transform_edt(~w_mask).astype(np.float32)
                wet_rock_band = (1.0 - smoothstep(1.0, 6.0, dist_water_onto_rock)) * (p_a[:, :, 0] > 0.35)
                p_rgb *= (1.0 - 0.18 * wet_rock_band[:, :, None])
                p_rgb = np.clip(p_rgb + np.array([22.0, 30.0, 36.0]) * (wet_rock_band * pulse * 0.45)[:, :, None], 0.0, 255.0)

            out = out * (1.0 - p_a) + p_rgb * p_a

        return out
