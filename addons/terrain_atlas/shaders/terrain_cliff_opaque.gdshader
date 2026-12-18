shader_type spatial;
render_mode unshaded, cull_disabled;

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
uniform vec2 uLandSize;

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

vec3 grassMeadowTuftsFast(vec2 p, vec3 base_rgb, float px_fw) {
    float vy = p.y * 0.023809524;
    float ry = floor(vy);
    float fy = vy - ry;
    float fx = fract((p.x + ry * 97.0) * 0.006211180);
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

float heightAt(vec2 p) {
    ivec2 gmax = ivec2(uGrid.xy) - ivec2(1);
    ivec2 ip = clamp(ivec2(floor(p * 0.25 + 0.5)), ivec2(0), gmax);
    return texelFetch(tHeight, ip, 0).r * 9180.0;
}

float smoothHeightAt(vec2 p) {
    return textureLod(tHeight, (p * 0.25 + 0.5) / uGrid.xy, 0.0).r * 9180.0;
}

float cliffHeightClamped(vec2 p, float h_cap) {
    return min(textureLod(tHeight, (p * 0.25 + 0.5) / uGrid.xy, 0.0).r, h_cap);
}

vec2 cliffInwardNormal(vec2 p, float z_top, vec2 fallback_nrm) {
    float h_cap = z_top / 9180.0;
    float nx1 = cliffHeightClamped(p + vec2(3.5, 0.0), h_cap) - cliffHeightClamped(p - vec2(3.5, 0.0), h_cap);
    float ny1 = cliffHeightClamped(p + vec2(0.0, 3.5), h_cap) - cliffHeightClamped(p - vec2(0.0, 3.5), h_cap);
    float nx2 = cliffHeightClamped(p + vec2(9.8, 0.0), h_cap) - cliffHeightClamped(p - vec2(9.8, 0.0), h_cap);
    float ny2 = cliffHeightClamped(p + vec2(0.0, 9.8), h_cap) - cliffHeightClamped(p - vec2(0.0, 9.8), h_cap);
    vec2 g = vec2(nx1 * 2.0 + nx2, ny1 * 2.0 + ny2);
    return length(g) > 1e-5 ? normalize(g) : fallback_nrm;
}

vec3 plateauOcclusionTint(vec2 p, float z_top) {
    float occ = 0.0;
    occ += smoothstep(z_top + 10.0, z_top + 28.0, smoothHeightAt(p + vec2(-7.0, 0.0)));
    occ += smoothstep(z_top + 10.0, z_top + 28.0, smoothHeightAt(p + vec2(0.0, -7.0)));
    occ += smoothstep(z_top + 10.0, z_top + 28.0, smoothHeightAt(p + vec2(-4.0, -4.0)));
    return mix(vec3(1.0), vec3(0.76, 0.81, 0.90), occ * 0.26);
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

float cliff_hash3(vec3 c) {
    return fract(sin(dot(c, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

vec3 cliff_rock_3d(vec3 p, vec2 nrm, float wallType, vec3 texSample, float px_fw) {
    float pxU = clamp((px_fw + fwidth(p.z)) * 0.40, 0.18, 1.10);

    if (wallType > 2.5 && wallType < 3.5) {
        float lum = dot(texSample, vec3(0.299, 0.587, 0.114));
        float joint = smoothstep(0.16, 0.33, lum);
        float bevel = smoothstep(0.60, 0.84, lum);
        vec3 body = texSample * 1.08 + vec3(0.055, 0.055, 0.050) * bevel;
        return mix(vec3(0.16, 0.175, 0.20), body, mix(0.22, 1.0, joint));
    }
    if (wallType > 70.5) {
        return texSample;
    }

    float zStretch = 0.84 + 0.22 * sin(p.x * 0.043 - p.y * 0.037 + 0.8);
    vec3 pWarp = vec3(
        p.x + 2.8 * sin(p.z * 0.058 + p.y * 0.041) + 0.65 * sin(p.z * 0.19 - p.x * 0.11),
        p.y + 2.8 * cos(p.z * 0.054 - p.x * 0.044) + 0.65 * cos(p.z * 0.17 + p.y * 0.12),
        p.z * zStretch + 3.2 * sin(p.x * 0.075 + p.y * 0.068) + 0.75 * cos(p.x * 0.16 - p.y * 0.14)
    );
    vec3 q = pWarp / vec3(25.0, 25.0, 34.0);
    vec3 gq = floor(q);
    float d1Sq = 16.0;
    float d2Sq = 16.0;
    vec3 id1 = gq;
    vec3 fp1 = gq + 0.5;
    for (int iz = -1; iz <= 1; iz++) {
        for (int iy = -1; iy <= 1; iy++) {
            for (int ix = -1; ix <= 1; ix++) {
                vec3 c = gq + vec3(float(ix), float(iy), float(iz));
                vec3 jit = vec3(
                    cliff_hash3(c + vec3(13.1, 7.7, 3.3)),
                    cliff_hash3(c + vec3(41.3, 29.9, 17.1)),
                    cliff_hash3(c + vec3(19.7, 53.3, 31.7))
                );
                vec3 fp = c + 0.28 + 0.44 * jit;
                vec3 df = q - fp;
                float dSq = dot(df, df);
                if (dSq < d1Sq) {
                    d2Sq = d1Sq;
                    d1Sq = dSq;
                    id1 = c;
                    fp1 = fp;
                } else if (dSq < d2Sq) {
                    d2Sq = dSq;
                }
            }
        }
    }

    float dJoint = 0.5 * (sqrt(d2Sq) - sqrt(d1Sq)) * 26.0;
    vec3 rel = q - fp1;
    float uSun = dot(rel.xy, vec2(-0.8944, -0.4472));
    float vUp = rel.z;

    float bId = cliff_hash3(id1 + vec3(5.3, 17.9, 11.1));
    float bId2 = cliff_hash3(id1 + vec3(29.7, 43.1, 23.5));
    float bId3 = cliff_hash3(id1 + vec3(61.1, 13.7, 47.9));

    float crevWave = 0.68 + 0.32 * sin(p.z * 0.21 + dot(p.xy, vec2(0.17, -0.14)) + bId * 5.2);
    float crevAA = max(pxU * 0.90, 0.38);
    float crevW = 0.30 * crevWave;
    float crevCore = (1.0 - smoothstep(crevW, crevW + crevAA, dJoint)) * (0.72 + 0.22 * crevWave);
    float chamferAO = (1.0 - smoothstep(0.38, 2.35, dJoint)) * 0.21;
    float isUpperRim = smoothstep(0.08, 0.30, vUp);
    float isLowerRim = smoothstep(0.08, 0.30, -vUp);
    float topShelf = isUpperRim * smoothstep(0.35, 1.05, dJoint) * (1.0 - smoothstep(1.55, 3.60, dJoint)) * (1.0 - crevCore);
    float botUnder = isLowerRim * (1.0 - smoothstep(0.40, 2.80, dJoint)) * (1.0 - crevCore) * 0.22;

    float arrisLine = 0.06 * (bId - 0.5) - 0.22 * vUp * (bId2 > 0.5 ? 1.0 : -1.0);
    float sunFace = smoothstep(arrisLine - 0.09, arrisLine + 0.09, uSun);
    float arrisHi = exp(-pow((uSun - arrisLine) / 0.06, 2.0)) * (1.0 - crevCore);
    float dome = clamp(1.0 - 2.4 * pow(uSun - 0.12, 2.0) - 1.6 * pow(vUp - 0.08, 2.0), 0.0, 1.0);

    float diagVal = uSun * 0.48 + vUp * 0.78 + 0.16 * (bId3 - 0.5);
    float chipStep = smoothstep(-0.11, 0.11, diagVal);
    float chipRidge = exp(-pow(diagVal / 0.065, 2.0)) * (1.0 - crevCore);

    float gFade = 1.0 / (1.0 + pxU * pxU * 0.55);
    float fCleav = smoothstep(-0.34, 0.34,
        0.62 * sin(dot(p.xy, vec2(0.21, -0.17)) + p.z * 0.16 + bId * 5.2)
        + 0.52 * cos(dot(p.xy, vec2(-0.14, 0.23)) - p.z * 0.21 + bId2 * 4.1)
    ) - 0.5;
    float mGrain = (
        0.55 * sin(dot(p.xy, vec2(0.73, -0.61)) + p.z * 0.67) * cos(dot(p.xy, vec2(-0.52, 0.81)) - p.z * 0.49)
        + 0.45 * sin(dot(p.xy, vec2(1.65, 1.23)) - p.z * 1.42)
    ) * gFade;
    float macroLum = dot(texSample, vec3(0.299, 0.587, 0.114));
    float rockTex = clamp(1.0 + (macroLum - 0.47) * 0.36 + fCleav * 0.14 * gFade + mGrain * 0.048, 0.78, 1.22);

    vec3 colShade, colMid, colSun, colShelf, colCrev;
    if (wallType > 69.5 && wallType < 70.5) {
        vec3 base4 = texSample;
        colShade = base4 * 0.66;
        colMid = base4 * 0.96;
        colSun = clamp(base4 * 1.24 + vec3(0.03, 0.025, 0.015), 0.0, 1.0);
        colShelf = clamp(base4 * 1.38 + vec3(0.07, 0.06, 0.04), 0.0, 1.0);
        colCrev = base4 * 0.26;
    } else if (wallType > 1.5 && wallType < 2.5) {
        colShade = vec3(0.408, 0.296, 0.190);
        colMid = vec3(0.578, 0.442, 0.286);
        colSun = vec3(0.748, 0.594, 0.392);
        colShelf = vec3(0.858, 0.712, 0.488);
        colCrev = vec3(0.175, 0.118, 0.076);
    } else {
        colShade = vec3(0.372, 0.352, 0.326);
        colMid = vec3(0.532, 0.500, 0.456);
        colSun = vec3(0.688, 0.648, 0.586);
        colShelf = vec3(0.802, 0.762, 0.694);
        colCrev = vec3(0.168, 0.152, 0.138);
    }

    float blockTint = 0.92 + 0.16 * bId;
    vec3 body = mix(colShade, colMid, clamp(0.24 + 0.50 * sunFace + 0.18 * (vUp + 0.45) + 0.16 * chipStep, 0.0, 1.0));
    body = mix(body, colSun, clamp(sunFace * (0.46 + 0.38 * dome + 0.20 * bId2), 0.0, 1.0));
    body *= blockTint * rockTex;
    body *= (1.0 - chamferAO - botUnder);
    body = mix(body, colShelf, topShelf * 0.56);
    body += (colShelf - colMid) * (arrisHi * 0.26 + chipRidge * 0.14);
    return mix(body, colCrev, crevCore);
}

vec3 shade_cliff_opaque() {
    float wx_dx = abs(dFdx(vWorld.x));
    float wy_dy = abs(dFdy(vWorld.y));
    float px_fw = max(wx_dx + abs(dFdy(vWorld.x)), abs(dFdx(vWorld.y)) + wy_dy);
    float det_dx = dFdx(vDetails.x);
    float det_dy = dFdy(vDetails.x);

    bool grassCap = (vType > 3.5 && vType < 6.5) || (vType > 79.5 && vType < 89.5);
    float palette = vType > 79.5 ? vType - 76. : vType - 3.;
    vec3 col;
    vec2 uv = fract(vUV);
    vec2 n_wall = length(vNormal) > 1e-3 ? normalize(vNormal) : vec2(0.0, 1.0);
    vec2 tang_w = vec2(-n_wall.y, n_wall.x);
    float s_wall = dot(vWorld.xy, tang_w);
    vec2 rockUV = vec2(fract(s_wall / 180.0), 0.16 + fract(-vWorld.z / 144.0) * 0.76);
    vec2 brickUV = fract(vec2(s_wall / 128.0, -vWorld.z / 64.0));
    vec2 dynUV = fract(vec2(s_wall / 144.0, -vWorld.z / 144.0));
    vec2 det_world_grad = vec2(det_dx / max(wx_dx, 1e-4), det_dy / max(wy_dy, 1e-4));
    vec2 cap_fallback_nrm = length(det_world_grad) > 1e-3 ? normalize(det_world_grad) : vec2(0.0, -1.0);
    vec2 cap_edge_nrm = (grassCap && vDetails.x < 8.2) ? cliffInwardNormal(vWorld.xy, vWorld.z, cap_fallback_nrm) : cap_fallback_nrm;
    vec2 p_lip_cap = vWorld.xy + cap_edge_nrm * (2.2 * (1.0 - smoothstep(0.0, 3.5, vDetails.x)));
    vec4 custom_cap = grassCap ? textureLod(tLip, (p_lip_cap * 0.25 + 0.5) / uGrid.xy, 0.0) : vec4(0.0);
    if (vType < 1.5) col = cliff_rock_3d(vWorld, n_wall, 1.0, textureLod(tGray, rockUV, 0.0).rgb, px_fw);
    else if (vType < 2.5) col = cliff_rock_3d(vWorld, n_wall, 2.0, textureLod(tWarm, rockUV, 0.0).rgb, px_fw);
    else if (vType < 3.5) col = cliff_rock_3d(vWorld, n_wall, 3.0, textureLod(tBrick, brickUV, 0.0).rgb, px_fw);
    else if (vType > 69.5 && vType < 70.5) col = cliff_rock_3d(vWorld, n_wall, 70.0, textureLod(tWall4, dynUV, 0.0).rgb, px_fw);
    else if (vType > 70.5 && vType < 71.5) col = textureLod(tWall5, dynUV, 0.0).rgb;
    else if (vType > 71.5 && vType < 72.5) col = textureLod(tWall6, dynUV, 0.0).rgb;
    else if (vType > 72.5 && vType < 73.5) col = textureLod(tWall7, dynUV, 0.0).rgb;
    else if (vType > 73.5 && vType < 74.5) col = textureLod(tWall8, dynUV, 0.0).rgb;
    else if (grassCap) {
        vec3 plain_c = grassBaseSample(vWorld.xy, palette);
        float tw_c = smoothstep(2.6, 4.0, vDetails.x);
        vec3 g_raw = (int(floor(palette + 0.5)) <= 1 && tw_c > 0.005) ? mix(plain_c, grassMeadowTuftsFast(vWorld.xy, plain_c, px_fw), tw_c) : plain_c;
        vec3 g_pal = palette > 3.5 ? grassPalette(g_raw, palette) : g_raw;
        col = applyCustomLip(g_raw, g_pal, custom_cap);
    }
    else if (vType < 7.5) col = soilColor(vWorld.xy);
    else if (vType < 8.5) col = textureLod(tTops, vec2(uv.x * 254. + 769., uv.y * 254. + 1.) / uLandSize, 0.0).rgb;
    else if (vType > 16.5) col = landColor(vWorld.xy, vType - 16.);
    else col = soilColor(vWorld.xy);

    bool isWall = (vType > .5 && vType < 3.5) || (vType > 69.5 && vType < 74.5);
    if (isWall) {
        vec2 h_uv0 = ((vWorld.xy - vec2(6.5, 0.0)) * 0.25 + 0.5) / uGrid.xy;
        vec2 h_uv1 = ((vWorld.xy + vec2(6.5, 0.0)) * 0.25 + 0.5) / uGrid.xy;
        vec2 h_uv2 = ((vWorld.xy - vec2(0.0, 6.5)) * 0.25 + 0.5) / uGrid.xy;
        vec2 h_uv3 = ((vWorld.xy + vec2(0.0, 6.5)) * 0.25 + 0.5) / uGrid.xy;
        vec2 g_h = vec2(
            textureLod(tHeight, h_uv0, 0.0).r - textureLod(tHeight, h_uv1, 0.0).r,
            textureLod(tHeight, h_uv2, 0.0).r - textureLod(tHeight, h_uv3, 0.0).r
        );
        vec2 n_light = length(g_h) > 1e-5 ? normalize(n_wall * 0.20 + normalize(g_h) * 0.80) : n_wall;
        float sun_dir = clamp(0.24 * n_light.y - 0.92 * n_light.x, -1.0, 1.0);
        vec3 dir_tint = mix(vec3(1.0), vec3(1.30, 1.21, 1.02), max(sun_dir, 0.0));
        dir_tint = mix(dir_tint, vec3(0.36, 0.45, 0.65), smoothstep(-0.06, 0.46, -sun_dir));
        float rock_lum = dot(col, vec3(0.299, 0.587, 0.114));
        vec3 relief_tint = mix(vec3(0.84, 0.88, 0.96), vec3(1.10, 1.06, 0.98), smoothstep(0.22, 0.62, rock_lum));
        float top_d = max(vDetails.y, 0.0);
        float lip_ao = 0.25 * exp(-top_d * 0.21);
        float tall_depth = smoothstep(14.0, 82.0, top_d);
        vec3 vert_tint = mix(vec3(1.0), vec3(0.85, 0.90, 0.97), tall_depth) * (1.0 - lip_ao);
        float base_h = min(heightAt(vWorld.xy + vNormal * 1.8), heightAt(vWorld.xy + vNormal * 3.8));
        float foot_d = max(0.0, vWorld.z - base_h);
        float foot_ao = 1.0 - smoothstep(0.0, 18.0, foot_d);
        vec3 foot_tint = mix(vec3(1.0), vec3(0.46, 0.54, 0.68), pow(foot_ao, 1.35));
        col *= dir_tint * relief_tint * vert_tint * foot_tint;
    }

    if (grassCap) {
        float strip = 1. - feather(4.5, 8., vDetails.x);
        if (strip > 0.001) {
            float dist_val = vDetails.x + 2.85;
            vec4 edge = sourceEdgeOriented(vWorld.xy, dist_val, cap_edge_nrm);
            vec3 e_pal = palette > 3.5 ? grassPalette(edge.rgb, palette) : edge.rgb;
            vec3 e_col = applyCustomLip(edge.rgb, e_pal, custom_cap);
            col = mix(col, e_col, edge.a * strip);
        }
    } else if (vType > 6.5 && !isWall) {
        float bevel = exp(-pow((vDetails.x - 0.95) / 0.85, 2.0));
        col = col * (1.0 - 0.11 * (1.0 - smoothstep(0.0, 1.35, vDetails.x))) + vec3(0.085, 0.072, 0.045) * bevel;
    }
    if (!isWall) {
        col *= plateauOcclusionTint(vWorld.xy, vWorld.z);
    }
    return col;
}

vec3 output_rgb(vec3 rgb) {
    if (OUTPUT_IS_SRGB) return rgb;
    return mix(rgb / 12.92, pow((rgb + vec3(.055)) / 1.055, vec3(2.4)), step(vec3(.04045), rgb));
}

void fragment() {
    ALBEDO = output_rgb(shade_cliff_opaque());
}
