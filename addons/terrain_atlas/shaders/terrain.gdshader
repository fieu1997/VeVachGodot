shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D tContact : filter_linear, repeat_disable;
uniform sampler2D tGrass : filter_linear, repeat_disable;
uniform sampler2D tGray : filter_linear, repeat_disable;
uniform sampler2D tWarm : filter_linear, repeat_disable;
uniform sampler2D tBrick : filter_linear, repeat_disable;
uniform sampler2D tWall4 : filter_linear, repeat_enable;
uniform sampler2D tWall5 : filter_linear, repeat_enable;
uniform sampler2D tWall6 : filter_linear, repeat_enable;
uniform sampler2D tWall7 : filter_linear, repeat_enable;
uniform sampler2D tWall8 : filter_linear, repeat_enable;
uniform sampler2D tLip : filter_linear, repeat_disable;
uniform sampler2D tHeight : filter_linear, repeat_disable;
uniform sampler2D tTops : filter_linear, repeat_disable;
uniform vec4 uGrid;
uniform vec4 uFields;
uniform vec2 uLandSize;

uniform bool uPlan;
varying vec3 vWorld;
varying vec2 vUV;
varying float vType;
varying vec2 vNormal;
varying vec2 vDetails;
void vertex() {
    vWorld = vec3(VERTEX.x, VERTEX.z, VERTEX.y);
    vUV = UV;
    vType = CUSTOM0.x;
    vNormal = CUSTOM0.yz;
    vDetails = vec2(CUSTOM0.w, CUSTOM1.x);
}

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// Derivative-free textureLod lookup from tGrass y=386..511 (true hardware branch-skippable on GLES3!).
vec3 grassMeadowTuftsFast(vec2 p, vec3 base_rgb, float px_fw) {
    float vy = p.y * 0.023809524; // 1.0 / 42.0
    float ry = floor(vy);
    float fy = vy - ry;
    float fx = fract((p.x + ry * 97.0) * 0.006211180); // 1.0 / 161.0
    vec2 uv = vec2(1.5 + fx * 509.0, 387.5 + fy * 123.0) * 0.0009765625;
    vec4 tf = textureLod(tGrass, uv, 0.0);
    vec3 res = base_rgb;
    if (tf.b >= 0.01) {
        vec3 sh = base_rgb * (1.0 - tf.g * 0.13);
        float d = (tf.a - 0.5019608) * 4.0;
        float aa = clamp(px_fw * 0.52, 0.11, 0.28);
        float mask = 1.0 - smoothstep(-aa, aa, d);
        res = sh;
        if (mask > 0.002) {
            vec3 tip_col = clamp(base_rgb * vec3(1.48, 1.28, 1.0) + vec3(0.058, 0.036, 0.014), 0.0, 1.0);
            vec3 blade = mix(base_rgb * vec3(0.88, 0.93, 0.80), tip_col, tf.r);
            res = mix(sh, blade, mask * 0.94);
        }
    }
    return res;
}

// Derivative-free seamless botanical blade + bush-lobe LUT in tGrass x=512..1023, y=386..511.
vec4 sampleBotanicalLut(vec2 q) {
    vec2 f = fract(q * 0.007936508); // 1.0 / 126.0
    vec2 uv = vec2(514.5 + f.x * 508.0, 388.5 + f.y * 122.0) * 0.0009765625;
    return textureLod(tGrass, uv, 0.0);
}

// Zero-pow Halley closed-form inverse of 1D uniform cubic B-spline step in world units [-6, +6].
float bsplineSignedDistFast(float cov) {
    float q = clamp(cov, 0.0, 1.0) - 0.5;
    float aq = abs(q);
    float s = q >= 0.0 ? 1.0 : -1.0;
    float res;
    if (aq <= 0.3333333) {
        float aq2 = aq * aq;
        res = s * (5.3333333 * aq + 3.0 * aq * aq2 + 27.0 * aq * aq2 * aq2);
    } else {
        float u = max(0.0, 3.0 - 6.0 * aq);
        if (u <= 1e-5) {
            res = s * 6.0;
        } else {
            float r0 = u * (1.85 + 1.15 * u) / (0.14 + 1.86 * u + u * u);
            float r3 = r0 * r0 * r0;
            float r1 = r0 * (r3 + 2.0 * u) / (2.0 * r3 + u);
            res = s * (6.0 - 4.0 * r1);
        }
    }
    return res;
}

float heightAt(vec2 p) {
    ivec2 gmax = ivec2(uGrid.xy) - ivec2(1);
    ivec2 ip = clamp(ivec2(floor(p * 0.25 + 0.5)), ivec2(0), gmax);
    return texelFetch(tHeight, ip, 0).r * 9180.0;
}

float feather(float a, float b, float value) {
    float t = clamp((value - a) / (b - a), 0., 1.);
    return t * t * t * (t * (t * 6. - 15.) + 10.);
}
vec2 mirrored(vec2 p, float inv_size) {
    return 1. - abs(mod(p * inv_size, 2.) - 1.);
}
vec2 grassOffset(float type) {
    int t = int(floor(type + 0.5));
    if (t <= 1) return vec2(0., 0.);
    if (t == 2) return vec2(0., 640.);
    if (t == 3) return vec2(256., 640.);
    if (t == 4) return vec2(512., 640.);
    if (t == 5) return vec2(768., 640.);
    if (t == 6) return vec2(384., 0.);
    if (t == 7) return vec2(640., 0.);
    return vec2(0., 0.);
}
vec3 grassBaseSample(vec2 p, float type) {
    vec2 origin = grassOffset(type);
    vec2 uv = (origin + vec2(.5) + mirrored(p, 0.00390625) * 255.) * 0.0009765625;
    return textureLod(tGrass, uv, 0.0).rgb;
}
vec3 soilColor(vec2 p) {
    vec2 uv = (vec2(256.5, .5) + mirrored(p, 0.0078125) * 127.) * 0.0009765625;
    return textureLod(tGrass, uv, 0.0).rgb;
}
float edgeColCoord(float coord) {
    float arc = coord * 0.00390625;
    return 0.5 + (1.0 - abs(mod(arc, 2.0) - 1.0)) * 1023.0;
}
vec4 sourceEdgeOriented(vec2 p, float dist_val, vec2 nrm) {
    float row = clamp(64.0 - dist_val * 4.0, 0.0, 127.0);
    float col_h = edgeColCoord(p.x);
    float col_v = edgeColCoord(p.y + 137.0);
    vec4 eh = textureLod(tGrass, vec2(col_h, 256.5 + row) * 0.0009765625, 0.0);
    vec4 ev = textureLod(tGrass, vec2(col_v, 256.5 + row) * 0.0009765625, 0.0);
    float wh = smoothstep(0.22, 0.68, abs(nrm.y));
    float wv = smoothstep(0.22, 0.68, abs(nrm.x));
    float ah = eh.a * wh;
    float av = ev.a * wv;
    float union_a = max(ah, av);
    float pick_v = smoothstep(-0.08, 0.08, av - ah);
    return vec4(mix(eh.rgb, ev.rgb, pick_v), union_a);
}
float sourceShadowOriented(vec2 p, float dist_val, vec2 nrm) {
    float row = clamp(64.0 - dist_val * 4.0, 0.0, 127.0);
    float col_h = edgeColCoord(p.x);
    float col_v = edgeColCoord(p.y + 137.0);
    float sh = textureLod(tGrass, vec2(col_h, 512.5 + row) * 0.0009765625, 0.0).r;
    float sv = textureLod(tGrass, vec2(col_v, 512.5 + row) * 0.0009765625, 0.0).r;
    float wh = smoothstep(0.22, 0.68, abs(nrm.y));
    float wv = smoothstep(0.22, 0.68, abs(nrm.x));
    return max(sh * wh, sv * wv);
}
vec3 grassPalette(vec3 rgb, float top) {
    if (top < 1.5) return rgb;
    if (top > 3.5 && top < 4.5) return rgb * .85 + vec3(70.,65.,35.) / 255.;
    if (top < 5.5 && top > 4.5) return rgb * .96 + vec3(35.,40.,15.) / 255.;
    if (top < 6.5 && top > 5.5) return rgb * vec3(1.,1.05,1.) + vec3(8.,18.,5.) / 255.;
    if (top < 7.5 && top > 6.5) return rgb * .82 + vec3(5.,5.,3.) / 255.;
    if (top < 8.5 && top > 7.5) return rgb * vec3(.62,.70,.62) + vec3(0.,0.,4.) / 255.;
    if (top > 8.5) return rgb * vec3(.32,.43,.40) + vec3(2.,4.,5.) / 255.;
    float luminance = dot(rgb, vec3(.299, .587, .114));
    if (top < 2.5) return mix(rgb * vec3(.52, .70, .66), vec3(.18, .38, .17) * luminance, .3);
    return vec3(.70, .53, .24) * (.55 + luminance * .7);
}
vec3 tintCustomColor(vec3 base_rgb, vec3 target_rgb) {
    float lum = dot(base_rgb, vec3(.299, .587, .114));
    float factor = clamp((lum - .364) * .75 + 1., 0., 2.);
    return clamp(target_rgb * factor, 0., 1.);
}
vec3 applyCustomLip(vec3 raw_rgb, vec3 pal_rgb, vec4 custom) {
    if (custom.a <= 0.004) return pal_rgb;
    vec3 c_rgb = custom.rgb / max(custom.a, 1e-4);
    return mix(pal_rgb, tintCustomColor(raw_rgb, c_rgb), custom.a);
}
vec3 nodeGrass(vec3 rgb, vec4 n) {
    float a = floor(n.a * 255. + .5);
    float g0 = mod(a, 16.);
    float g1 = floor(a * 0.0625);
    vec3 c0 = grassPalette(rgb, g0);
    if (g1 < .5) return c0;
    float b = floor(n.b * 255. + .5);
    float w1 = mod(b, 128.) / 127.;
    return mix(c0, grassPalette(rgb, g1), w1);
}
vec3 applyGrassTint(vec3 rgb, vec4 custom, vec4 na, vec4 nb, vec4 nc, vec4 nd, vec2 sf, float g_type) {
    if (custom.a >= 0.996) return tintCustomColor(rgb, custom.rgb);
    vec3 base_pal;
    if (g_type <= 3.5) {
        base_pal = rgb;
    } else {
        float max_a = max(max(na.a, nb.a), max(nc.a, nd.a));
        float min_a = min(min(na.a, nb.a), min(nc.a, nd.a));
        if (max_a - min_a < .001 && max_a < 15.5 / 255.) {
            float top = floor(na.a * 255. + .5);
            base_pal = top < 1.5 ? rgb : grassPalette(rgb, top);
        } else {
            base_pal = mix(mix(nodeGrass(rgb, na), nodeGrass(rgb, nb), sf.x),
                           mix(nodeGrass(rgb, nc), nodeGrass(rgb, nd), sf.x), sf.y);
        }
    }
    return custom.a > 0.004 ? mix(base_pal, tintCustomColor(rgb, custom.rgb / custom.a), custom.a) : base_pal;
}
vec3 landColor(vec2 p, float id) {
    if (id < .5) return soilColor(p);
    float tile = clamp(floor(id + .5), 1., 35.) - 1.;
    vec2 origin;
    if (tile < 25.) {
        origin = vec2(mod(tile, 5.), floor(tile * 0.2)) * 98.;
    } else {
        float sub = tile - 25.;
        origin = vec2(512. + mod(sub, 5.) * 98., 256. + floor(sub * 0.2) * 98.);
    }
    vec2 pixel = origin + vec2(1.) + fract(p * 0.010416667) * 96.;
    return textureLod(tTops, pixel / uLandSize, 0.0).rgb;
}
vec3 groundLand(vec2 p, vec4 na, vec4 nb, vec4 nc, vec4 nd) {
    vec2 i4 = floor(p * 0.25) * 4.;
    vec2 lo = i4 + vec2(min(na.g, nc.g) >= .999 ? .5 : 0., min(na.g, nb.g) >= .999 ? .5 : 0.);
    vec2 hi = i4 + vec2(min(nb.g, nd.g) >= .999 ? 3.5 : 4., min(nc.g, nd.g) >= .999 ? 3.5 : 4.);
    vec2 lp = clamp(p, lo, hi);
    vec2 pixel = vec2(clamp(lp.x, .5, uGrid.z-.5), 512. + clamp(lp.y, .5, uGrid.w-.5));
    return textureLod(tTops, pixel / uLandSize, 0.0).rgb;
}

void voteGroundMat(vec4 nk, float wt, inout float sand_vote, inout float ng_total, inout float best_ng_w, inout float fallback_gm, inout float best_sand_w, inout float best_sand_gm) {
    float ng = max(0.0, 0.82 - nk.g);
    float w = ng * ng * (1.0 - step(0.5, nk.b)) * wt;
    if (w > 1e-4) {
        float gm = floor(nk.b * 255.0 + 0.5);
        ng_total += w;
        if (gm >= 0.5 && gm <= 4.5) {
            sand_vote += w;
            if (w > best_sand_w) { best_sand_w = w; best_sand_gm = gm; }
        }
        if (w > best_ng_w) { best_ng_w = w; fallback_gm = gm; }
    }
}

// Single-exit, 100% derivative-free textureLod ground evaluator:
// - 4 Sigg-Hadwiger hardware bilinear taps replace 16 texelFetch calls!
// - Pure road/sand (35% screen): 5 fetches total!
// - Pure meadow grass (56% screen): 7 fetches total!
vec4 groundColor(vec2 p, float px_fw) {
    vec2 inv_grid = 1.0 / uGrid.xy;
    vec2 cell = p * 0.25;
    vec2 fi = floor(cell);
    vec2 f = cell - fi;

    // GPU Gems 2 Ch. 20: Exact 16-texel 2D Uniform Cubic B-Spline in ONLY 4 bilinear taps!
    vec2 omt = 1.0 - f;
    vec2 f2 = f * f;
    vec2 w0 = omt * omt * omt * 0.16666667;
    vec2 w1 = (3.0 * f2 * f - 6.0 * f2 + 4.0) * 0.16666667;
    vec2 w3 = f2 * f * 0.16666667;
    vec2 g0 = w0 + w1;
    vec2 g1 = 1.0 - g0;
    vec2 h0 = (fi - 0.5 + w1 / g0) * inv_grid;
    vec2 h1 = (fi + 1.5 + w3 / g1) * inv_grid;

    vec4 s00 = textureLod(tHeight, vec2(h0.x, h0.y), 0.0);
    vec4 s10 = textureLod(tHeight, vec2(h1.x, h0.y), 0.0);
    vec4 s01 = textureLod(tHeight, vec2(h0.x, h1.y), 0.0);
    vec4 s11 = textureLod(tHeight, vec2(h1.x, h1.y), 0.0);

    float r_top = mix(s10.g, s00.g, g0.x);
    float r_bot = mix(s11.g, s01.g, g0.x);
    float cov_b = mix(r_bot, r_top, g0.y);
    float max_b = max(max(s00.b, s10.b), max(s01.b, s11.b));
    float max_a = max(max(s00.a, s10.a), max(s01.a, s11.a));

    vec3 out_rgb;
    if (cov_b <= 0.00055 && max_b < 0.49) {
        // Fast-path B: Pure road / sand (~35% of screen) -> 1 tTops fetch, ZERO tGrass / tLip!
        vec2 pixel = vec2(clamp(p.x, 0.5, uGrid.z - 0.5), 512.0 + clamp(p.y, 0.5, uGrid.w - 0.5));
        out_rgb = textureLod(tTops, pixel / uLandSize, 0.0).rgb;
    } else if (cov_b >= 0.9975 && max_b < 0.49 && max_a < 0.006) {
        // Fast-path A: Pure default meadow grass (~56% of screen) -> ZERO texelFetch(tHeight)!
        vec3 pg = grassBaseSample(p, 1.0);
        vec3 tg = grassMeadowTuftsFast(p, pg, px_fw);
        vec4 custom = textureLod(tLip, (cell + 0.5) * inv_grid, 0.0);
        out_rgb = custom.a > 0.004 ? mix(tg, tintCustomColor(tg, custom.rgb / custom.a), custom.a) : tg;
    } else {
        // Border / custom-grass band (~9% of screen only!)
        vec2 sf = f2 * (3.0 - 2.0 * f);
        ivec2 gmax = ivec2(uGrid.xy) - ivec2(1);
        ivec2 ic = ivec2(fi);
        int x1 = clamp(ic.x, 0, gmax.x), x2 = clamp(ic.x + 1, 0, gmax.x);
        int y1 = clamp(ic.y, 0, gmax.y), y2 = clamp(ic.y + 1, 0, gmax.y);

        vec4 n11 = texelFetch(tHeight, ivec2(x1, y1), 0);
        vec4 n21 = texelFetch(tHeight, ivec2(x2, y1), 0);
        vec4 n12 = texelFetch(tHeight, ivec2(x1, y2), 0);
        vec4 n22 = texelFetch(tHeight, ivec2(x2, y2), 0);

        float sa = step(0.5, n11.b), sb = step(0.5, n21.b), sc = step(0.5, n12.b), sd = step(0.5, n22.b);
        float soft_w = mix(mix(sa, sb, sf.x), mix(sc, sd, sf.x), sf.y);
        float smooth_g = mix(mix(n11.g, n21.g, sf.x), mix(n12.g, n22.g, sf.x), sf.y);

        vec2 wc = step(vec2(0.5), sf);
        float g_type = max(1.0, mix(mix(floor(n11.a * 255.0 + 0.5), floor(n21.a * 255.0 + 0.5), wc.x),
                                    mix(floor(n12.a * 255.0 + 0.5), floor(n22.a * 255.0 + 0.5), wc.x), wc.y));
        int gt_int = int(floor(g_type + 0.5));
        vec4 custom = textureLod(tLip, (cell + 0.5) * inv_grid, 0.0);

        if (soft_w >= 0.999) {
            vec3 bl = groundLand(p, n11, n21, n12, n22);
            out_rgb = bl;
            if (smooth_g > 0.001) {
                vec3 pg = grassBaseSample(p, g_type);
                vec3 tg = gt_int <= 1 ? grassMeadowTuftsFast(p, pg, px_fw) : pg;
                out_rgb = mix(bl, applyGrassTint(tg, custom, n11, n21, n12, n22, sf, g_type), smooth_g);
            }
        } else {
            float dist = bsplineSignedDistFast(cov_b);
            float w_win = min(1.0 - smoothstep(3.5, 5.0, dist), 1.0 - smoothstep(4.1, 5.4, -dist));

            vec3 plain_grass = grassBaseSample(p, g_type);
            float tuft_w = smoothstep(3.1, 4.4, dist);
            vec3 raw_grass = (gt_int <= 1 && tuft_w > 0.005) ? mix(plain_grass, grassMeadowTuftsFast(p, plain_grass, px_fw), tuft_w) : plain_grass;

            if (w_win <= 0.001 && soft_w <= 0.001) {
                out_rgb = dist >= 0.0
                    ? applyGrassTint(raw_grass, custom, n11, n21, n12, n22, sf, g_type)
                    : groundLand(p, n11, n21, n12, n22);
            } else {
                // Continuous symmetric central-difference gradient on bilinear tHeight (4 taps on <4% pixels!)
                vec2 uv_c = (cell + 0.5) * inv_grid;
                vec2 duv_x = vec2(0.8 * inv_grid.x, 0.0);
                vec2 duv_y = vec2(0.0, 0.8 * inv_grid.y);
                vec2 grad = vec2(
                    textureLod(tHeight, uv_c + duv_x, 0.0).g - textureLod(tHeight, uv_c - duv_x, 0.0).g,
                    textureLod(tHeight, uv_c + duv_y, 0.0).g - textureLod(tHeight, uv_c - duv_y, 0.0).g
                );
                float grad_len = length(grad);
                vec2 nrm = grad_len > 1e-4 ? (grad / grad_len) : vec2(0.0, 1.0);

                // Outward 2-probe ground material detection along -nrm (2 taps instead of 12!)
                vec2 p_land = p - nrm * max(0.0, dist + 3.8);
                vec2 tang = vec2(-nrm.y, nrm.x) * 2.2;
                ivec2 cp1 = clamp(ivec2(floor((p_land - tang) * 0.25 + 0.5)), ivec2(0), gmax);
                ivec2 cp2 = clamp(ivec2(floor((p_land + tang) * 0.25 + 0.5)), ivec2(0), gmax);
                float sand_vote = 0.0, ng_total = 0.0, fallback_gm = 0.0, best_ng_w = -1.0, best_sand_gm = 3.0, best_sand_w = -1.0;
                voteGroundMat(n11, 2.0, sand_vote, ng_total, best_ng_w, fallback_gm, best_sand_w, best_sand_gm);
                voteGroundMat(n21, 2.0, sand_vote, ng_total, best_ng_w, fallback_gm, best_sand_w, best_sand_gm);
                voteGroundMat(n12, 2.0, sand_vote, ng_total, best_ng_w, fallback_gm, best_sand_w, best_sand_gm);
                voteGroundMat(n22, 2.0, sand_vote, ng_total, best_ng_w, fallback_gm, best_sand_w, best_sand_gm);
                voteGroundMat(texelFetch(tHeight, cp1, 0), 3.0, sand_vote, ng_total, best_ng_w, fallback_gm, best_sand_w, best_sand_gm);
                voteGroundMat(texelFetch(tHeight, cp2, 0), 3.0, sand_vote, ng_total, best_ng_w, fallback_gm, best_sand_w, best_sand_gm);

                float raw_sr = ng_total > 1e-4 ? clamp(sand_vote / ng_total, 0.0, 1.0) : 0.0;
                float sand_ratio = smoothstep(0.25, 0.60, raw_sr);

                float min_inner = min(min(n11.g, n21.g), min(n12.g, n22.g));
                vec3 baked_land = groundLand(p, n11, n21, n12, n22);
                vec3 road_land = min_inner >= 0.999 ? landColor(p, fallback_gm) : baked_land;
                vec3 sand_land = (min_inner >= 0.999 || raw_sr < 0.98) ? landColor(p, best_sand_gm) : baked_land;
                vec3 g_col = applyGrassTint(raw_grass, custom, n11, n21, n12, n22, sf, g_type);

                float tilt_h = -0.22 * nrm.x * clamp(1.4 - dist, -1.5, 4.0);
                vec4 bx = sampleBotanicalLut(vec2(p.x + tilt_h, p.y));

                // --- TYPE A: Lush 3-Tier 2.5D Botanical Grass Clumps (2 LUT taps, 1 tLip tap!) ---
                vec3 res_road = dist >= 0.0 ? g_col : road_land;
                if (sand_ratio < 0.999 && w_win > 0.001) {
                    float c_lobe = (bx.b - 0.5019608) * 3.8 * w_win;
                    float d_cush = dist + c_lobe;

                    if (gt_int == 3) {
                        float aa_st = clamp(px_fw, 0.18, 0.50);
                        float cov_st = smoothstep(-aa_st, aa_st, d_cush);
                        res_road = mix(road_land * (1.0 - 0.14 * (1.0 - cov_st) * w_win), g_col, cov_st);
                    } else {
                        float up_fac = clamp(nrm.y * 0.5 + 0.5, 0.0, 1.0);
                        float blade_amp = (2.25 + 1.05 * up_fac) * w_win;
                        float tilt_v = 0.36 * clamp(1.4 - dist, -1.5, 4.0);
                        float wh = smoothstep(0.20, 0.72, abs(nrm.y));
                        float wv = smoothstep(0.20, 0.72, abs(nrm.x));

                        vec2 by = sampleBotanicalLut(vec2(p.y + tilt_v + 47.3, p.x)).rg;
                        float blade_out = max(bx.r * wh, by.r * wv);
                        float blade_mid = max(bx.g * wh, by.g * wv);
                        float blade_in  = max(by.g * wh, bx.g * wv);

                        float d_blade = d_cush + blade_amp * (blade_out - 0.30) + 0.45 * max(0.0, nrm.y) * w_win;
                        float d_sun   = d_cush - 1.55 + 1.45 * (blade_mid - 0.35) * w_win;
                        float d_mid   = d_cush - 3.25 + 1.15 * (blade_in - 0.35) * w_win;

                        float south_fac = clamp(-nrm.y * 0.5 + 0.5, 0.0, 1.0);
                        float sh_reach = 0.70 + 1.25 * south_fac;
                        float sh_alpha = (1.0 - smoothstep(-sh_reach, 0.25, d_blade)) * smoothstep(-sh_reach - 1.40, -0.10, d_blade);
                        float sh_str = (0.15 + 0.19 * south_fac) * w_win;
                        vec3 shaded_land = road_land * (1.0 - sh_alpha * sh_str);

                        float aa = clamp(px_fw * 0.85, 0.18, 0.46);
                        float mask = smoothstep(-aa * 0.55, aa * 0.55, d_blade);

                        float tip_glow = clamp((1.5 - d_blade) * 0.588, 0.0, 1.0);
                        vec3 c_mid_raw = vec3(92.0, 134.0, 3.0) / 255.0;
                        vec3 c_sun_raw = (vec3(118.0, 146.5, 20.0) + tip_glow * vec3(11.0, 9.5, 5.0)) / 255.0;
                        vec3 c_rim_raw = vec3(54.0, 80.0, 20.0) / 255.0;

                        float w_mid_z = (1.0 - smoothstep(-0.24, 0.24, d_mid)) * w_win;
                        float w_sun_z = (1.0 - smoothstep(-0.24, 0.24, d_sun)) * w_win;
                        float rim_thick = max(0.50, px_fw * 1.18);
                        float w_rim_z = (1.0 - smoothstep(rim_thick * 0.52, rim_thick * 1.32, d_blade)) * w_win;

                        vec3 gz_raw = mix(raw_grass, c_mid_raw, w_mid_z);
                        gz_raw = mix(gz_raw, c_sun_raw, w_sun_z);
                        gz_raw = mix(gz_raw, c_rim_raw, w_rim_z * 0.90);
                        vec3 grass_zone = applyGrassTint(gz_raw, custom, n11, n21, n12, n22, sf, g_type);

                        res_road = mix(shaded_land, grass_zone, mask);
                    }
                }

                // --- TYPE B: Pixel-Crisp Stippled Grass-Sand Transition (0 extra LUT taps!) ---
                vec3 res_sand = dist >= 0.0 ? g_col : sand_land;
                if (sand_ratio > 0.001 && w_win > 0.001) {
                    float s_lobe = (bx.b - 0.5019608) * 4.2 * w_win;
                    float d_sand = dist + s_lobe;

                    if (d_sand >= 1.75) {
                        res_sand = g_col;
                    } else if (d_sand <= -3.25) {
                        res_sand = sand_land;
                    } else {
                        float clump = 0.60 * hash21(floor(p * 1.25)) + 0.40 * bx.a;
                        float fill = clamp((d_sand + 3.25) * 0.20, 0.0, 1.0);
                        fill = fill * fill * (3.0 - 2.0 * fill);

                        float aa_g = clamp(px_fw * 0.16, 0.03, 0.08);
                        float gran_mask = smoothstep(1.0 - fill - aa_g, 1.0 - fill + aa_g, clump);

                        vec3 g_plain_tint = applyGrassTint(plain_grass, custom, n11, n21, n12, n22, sf, g_type);
                        vec3 outer_moss = clamp(g_plain_tint * vec3(1.22, 1.08, 1.0) + vec3(0.022, 0.005, 0.048), 0.0, 1.0);
                        vec3 gran_col = mix(outer_moss, g_plain_tint, smoothstep(-1.2, 1.2, d_sand));
                        res_sand = mix(sand_land, gran_col, gran_mask);
                    }
                }

                vec3 crisp_out = mix(res_road, res_sand, sand_ratio);
                out_rgb = soft_w > 0.001 ? mix(crisp_out, mix(baked_land, g_col, smooth_g), soft_w) : crisp_out;
            }
        }
    }
    return vec4(out_rgb, 1.0);
}

vec4 shade_terrain() {
    // Compute derivatives in 100% uniform control flow
    float wx_dx = abs(dFdx(vWorld.x));
    float wy_dy = abs(dFdy(vWorld.y));
    float px_fw = max(wx_dx + abs(dFdy(vWorld.x)), abs(dFdx(vWorld.y)) + wy_dy);
    float uv_y_fw = fwidth(vUV.y);
    float det_dx = dFdx(vDetails.x);
    float det_dy = dFdy(vDetails.x);

    bool fringeType = (vType > 8.5 && vType < 11.5) || (vType > 89.5 && vType < 99.5);
    bool grassCap = (vType > 3.5 && vType < 6.5) || (vType > 79.5 && vType < 89.5);
    float palette = fringeType ? (vType > 89.5 ? vType - 86. : vType - 8.)
                              : (vType > 79.5 ? vType - 76. : vType - 3.);
    if (uPlan && fringeType) discard;
    vec4 color;
    vec2 uv = fract(vUV);
    if (vType < .5) color = groundColor(vWorld.xy, px_fw);
    else if (vType < 1.5) color = texture(tGray, uv);
    else if (vType < 2.5) color = texture(tWarm, uv);
    else if (vType < 3.5) color = texture(tBrick, uv);
    else if (vType > 69.5 && vType < 70.5) color = texture(tWall4, uv);
    else if (vType > 70.5 && vType < 71.5) color = texture(tWall5, uv);
    else if (vType > 71.5 && vType < 72.5) color = texture(tWall6, uv);
    else if (vType > 72.5 && vType < 73.5) color = texture(tWall7, uv);
    else if (vType > 73.5 && vType < 74.5) color = texture(tWall8, uv);
    else if (grassCap) {
        vec4 custom = textureLod(tLip, (vWorld.xy * 0.25 + 0.5) / uGrid.xy, 0.0);
        vec3 plain_c = grassBaseSample(vWorld.xy, palette);
        float tw_c = smoothstep(2.6, 4.0, vDetails.x);
        vec3 g_raw = (int(floor(palette + 0.5)) <= 1 && tw_c > 0.005) ? mix(plain_c, grassMeadowTuftsFast(vWorld.xy, plain_c, px_fw), tw_c) : plain_c;
        vec3 g_pal = palette > 3.5 ? grassPalette(g_raw, palette) : g_raw;
        color = vec4(applyCustomLip(g_raw, g_pal, custom), 1.);
    }
    else if (vType < 7.5) color = vec4(soilColor(vWorld.xy), 1.);
    else if (vType < 8.5) color = textureLod(tTops,
        vec2(uv.x * 254. + 769., uv.y * 254. + 1.) / uLandSize, 0.0);
    else if (vType > 16.5 && !fringeType && !grassCap) color = vec4(landColor(vWorld.xy, vType - 16.), 1.);
    else {
        float dist_val = 2.85 - clamp(vUV.y, 0., 1.) * 10.05;
        vec2 fnrm = length(vNormal) > 0.01 ? normalize(-vNormal) : vec2(0.0, -1.0);
        vec4 fringe = sourceEdgeOriented(vWorld.xy, dist_val, fnrm);
        float shadow = sourceShadowOriented(vWorld.xy, dist_val + 0.5, fnrm);
        float aa_f = clamp(uv_y_fw * 2.88, 0.07, 0.22);
        float crisp_fa = smoothstep(0.50 - aa_f, 0.50 + aa_f, fringe.a);
        if (crisp_fa < .01 && shadow < .004) discard;
        float wallType = vDetails.y;
        vec2 wallUV = fract(vec2(vDetails.x, -vWorld.z / (wallType > 2.5 && wallType < 3.5 ? 72. : 144.)));
        vec3 wall;
        if (wallType < 1.5) wall = texture(tGray, wallUV).rgb;
        else if (wallType < 2.5) wall = texture(tWarm, wallUV).rgb;
        else if (wallType < 3.5) wall = texture(tBrick, wallUV).rgb;
        else if (wallType > 69.5 && wallType < 70.5) wall = texture(tWall4, wallUV).rgb;
        else if (wallType > 70.5 && wallType < 71.5) wall = texture(tWall5, wallUV).rgb;
        else if (wallType > 71.5 && wallType < 72.5) wall = texture(tWall6, wallUV).rgb;
        else if (wallType > 72.5 && wallType < 73.5) wall = texture(tWall7, wallUV).rgb;
        else if (wallType > 73.5 && wallType < 74.5) wall = texture(tWall8, wallUV).rgb;
        else wall = texture(tGray, wallUV).rgb;
        float sun_dir = clamp(0.20 * vNormal.y - 0.88 * vNormal.x, -1.0, 1.0);
        vec3 dir_tint = mix(vec3(1.0), vec3(1.15, 1.08, 0.94), max(sun_dir, 0.0));
        dir_tint = mix(dir_tint, vec3(0.60, 0.69, 0.86), smoothstep(-0.05, 0.65, -sun_dir));
        float rock_lum_f = dot(wall, vec3(0.299, 0.587, 0.114));
        vec3 relief_f = mix(vec3(0.84, 0.88, 0.96), vec3(1.10, 1.06, 0.98), smoothstep(0.22, 0.62, rock_lum_f));
        float top_d = max(clamp(vUV.y, 0.0, 1.0) * 12.08 - 0.08, 0.0);
        float lip_ao = 0.25 * exp(-top_d * 0.21);
        float tall_depth = smoothstep(14.0, 82.0, top_d);
        vec3 vert_tint = mix(vec3(1.0), vec3(0.85, 0.90, 0.97), tall_depth) * (1.0 - lip_ao);
        float drop_sh = clamp(shadow * 1.48, 0.0, 0.54);
        wall *= dir_tint * relief_f * vert_tint * mix(vec3(1.0), vec3(0.42, 0.48, 0.60), drop_sh);
        vec4 custom = textureLod(tLip, ((vWorld.xy + fnrm * 2.2) * 0.25 + 0.5) / uGrid.xy, 0.0);
        vec3 f_pal = palette > 3.5 ? grassPalette(fringe.rgb, palette) : fringe.rgb;
        vec3 f_col = applyCustomLip(fringe.rgb, f_pal, custom);
        return vec4(mix(wall, f_col, crisp_fa), 1.);
    }
    if ((vType > .5 && vType < 3.5) || (vType > 69.5 && vType < 74.5)) {
        float sun_dir = clamp(0.20 * vNormal.y - 0.88 * vNormal.x, -1.0, 1.0);
        vec3 dir_tint = mix(vec3(1.0), vec3(1.15, 1.08, 0.94), max(sun_dir, 0.0));
        dir_tint = mix(dir_tint, vec3(0.60, 0.69, 0.86), smoothstep(-0.05, 0.65, -sun_dir));
        float rock_lum = dot(color.rgb, vec3(0.299, 0.587, 0.114));
        vec3 relief_tint = mix(vec3(0.84, 0.88, 0.96), vec3(1.10, 1.06, 0.98), smoothstep(0.22, 0.62, rock_lum));
        float top_d = max(vDetails.y, 0.0);
        float lip_ao = 0.25 * exp(-top_d * 0.21);
        float tall_depth = smoothstep(14.0, 82.0, top_d);
        vec3 vert_tint = mix(vec3(1.0), vec3(0.85, 0.90, 0.97), tall_depth) * (1.0 - lip_ao);
        float base_h = min(heightAt(vWorld.xy + vNormal * 1.8), heightAt(vWorld.xy + vNormal * 3.8));
        float foot_d = max(0.0, vWorld.z - base_h);
        float foot_ao = 1.0 - smoothstep(0.0, 18.0, foot_d);
        vec3 foot_tint = mix(vec3(1.0), vec3(0.46, 0.54, 0.68), pow(foot_ao, 1.35));
        color.rgb *= dir_tint * relief_tint * vert_tint * foot_tint;
    } else if (vType < .5) {
        if (!uPlan) color.rgb *= 1. - textureLod(tContact,
            (vWorld.xy * 0.5 + 0.5) / uFields.xy, 0.0).r;
    } else {
        float occlusion = 0.;
        occlusion += step(vWorld.z + 18., heightAt(vWorld.xy + vec2(-7., 0.)));
        occlusion += step(vWorld.z + 18., heightAt(vWorld.xy + vec2(0., -7.)));
        occlusion += step(vWorld.z + 18., heightAt(vWorld.xy + vec2(-4., -4.)));
        color.rgb *= mix(vec3(1.0), vec3(0.76, 0.81, 0.90), occlusion * 0.26);
    }
    if (grassCap) {
        float strip = 1. - feather(4.5, 8., vDetails.x);
        if (strip > 0.001) {
            float dist_val = vDetails.x + 2.85;
            vec2 det_world_grad = vec2(det_dx / max(wx_dx, 1e-4), det_dy / max(wy_dy, 1e-4));
            vec2 cap_nrm = length(det_world_grad) > 1e-3 ? normalize(det_world_grad) : vec2(0.0, -1.0);
            vec4 edge = sourceEdgeOriented(vWorld.xy, dist_val, cap_nrm);
            vec4 custom = textureLod(tLip, ((vWorld.xy + cap_nrm * (2.2 * (1.0 - smoothstep(0.0, 3.5, vDetails.x)))) * 0.25 + 0.5) / uGrid.xy, 0.0);
            vec3 e_pal = palette > 3.5 ? grassPalette(edge.rgb, palette) : edge.rgb;
            vec3 e_col = applyCustomLip(edge.rgb, e_pal, custom);
            color.rgb = mix(color.rgb, e_col, edge.a * strip);
        }
    } else if (vType > 6.5) {
        float bevel = exp(-pow((vDetails.x - 0.95) / 0.85, 2.0));
        color.rgb = color.rgb * (1.0 - 0.11 * (1.0 - smoothstep(0.0, 1.35, vDetails.x))) + vec3(0.085, 0.072, 0.045) * bevel;
    }
    return vec4(color.rgb, 1.);
}

vec3 output_rgb(vec3 rgb) {
    if (OUTPUT_IS_SRGB) return rgb;
    return mix(rgb / 12.92, pow((rgb + vec3(.055)) / 1.055, vec3(2.4)), step(vec3(.04045), rgb));
}

void fragment() { vec4 c = shade_terrain(); ALBEDO = output_rgb(c.rgb); }
