shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform int kind = 1;
uniform bool ground = false;
uniform float effect_time = 0.0;
uniform float effect_speed = 1.0;
uniform float strength = 1.0;
uniform vec3 tint = vec3(0.97, 0.98, 1.0);
uniform sampler2D sprite_sheet : filter_linear, repeat_enable;

varying float phase;
varying vec2 v_aspect;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * noise2d(p);
		p = p * 2.03 + vec2(13.7, 9.2);
		amp *= 0.5;
	}
	return v;
}

void vertex() {
	phase = dot(MODEL_MATRIX[3].xz, vec2(0.017, 0.029));
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	v_aspect = ground ? vec2(sc.x, sc.z) : vec2(sc.x, sc.y);
	if (ground) {
		vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
		vec4 silhouette = PROJECTION_MATRIX * view;
		view.z += min(4.0, max(-view.z - 0.5, 0.0) * 0.92);
		vec4 depth_clip = PROJECTION_MATRIX * view;
		POSITION = silhouette;
		POSITION.z = depth_clip.z / max(depth_clip.w, 0.0001) * silhouette.w;
	} else {
		vec3 right = INV_VIEW_MATRIX[0].xyz;
		vec3 up = INV_VIEW_MATRIX[1].xyz;
		vec3 cam_back = INV_VIEW_MATRIX[2].xyz;
		float sx = VERTEX.x * sc.x;
		float sy = VERTEX.y * sc.y;
		vec3 world = MODEL_MATRIX[3].xyz + right * sx + up * sy;
		vec4 view = VIEW_MATRIX * vec4(world, 1.0);
		vec4 silhouette = PROJECTION_MATRIX * view;
		float rise_up = max(sy, 0.0) * (max(cam_back.y, 0.0) / max(abs(up.y), 0.15));
		float surf_fwd = max(-sy, 0.0) * (abs(up.y) / max(cam_back.y, 0.2));
		float z_bias = (kind == 1) ? 38.0 : 12.0;
		float max_lift = max(-view.z - 0.5, 0.0) * 0.92;
		view.z += min(rise_up + surf_fwd + z_bias, max_lift);
		vec4 depth_clip = PROJECTION_MATRIX * view;
		POSITION = silhouette;
		POSITION.z = depth_clip.z / max(depth_clip.w, 0.0001) * silhouette.w;
	}
}

vec4 sample_waterfall_cell(int fr, float u, float v) {
	float col = mod(float(fr), 4.0);
	float row = floor(float(fr) * 0.25);
	float px = 8.0 / 384.0;
	float py = 20.0 / 384.0;
	vec2 cuv = vec2(mix(px, 1.0 - px, clamp(u, 0.0, 1.0)), mix(py, 1.0 - py, clamp(v, 0.0, 1.0)));
	return texture(sprite_sheet, (vec2(col, row) + cuv) / vec2(4.0, 2.0));
}

vec4 sample_wave_cell(int fr, float u, float v) {
	float col = mod(float(fr), 5.0);
	float row = floor(float(fr) * 0.2);
	float px = 4.0 / 256.0;
	float py = 4.0 / 256.0;
	vec2 cuv = vec2(mix(px, 1.0 - px, clamp(u, 0.0, 1.0)), mix(py, 1.0 - py, clamp(v, 0.0, 1.0)));
	return texture(sprite_sheet, (vec2(col, row) + cuv) / vec2(5.0, 2.0));
}

// 8-frame (4x2 of 512x512) hand-painted cel-shaded shoreline surf sprite sheet sampler
vec4 sample_surf_cell(int fr, float u, float v) {
	float col = mod(float(fr), 4.0);
	float row = floor(float(fr) * 0.25);
	float px = 2.0 / 512.0;
	float py = 4.0 / 512.0;
	vec2 cuv = vec2(mix(px, 1.0 - px, fract(u)), mix(py, 1.0 - py, clamp(v, 0.0, 1.0)));
	return texture(sprite_sheet, (vec2(col, row) + cuv) / vec2(4.0, 2.0));
}

vec3 apply_sheet_tint(vec3 tex_rgb, vec3 user_tint) {
	float neutral = step(0.88, min(user_tint.r, min(user_tint.g, user_tint.b)));
	float lum = dot(tex_rgb, vec3(0.299, 0.587, 0.114));
	float foam_keep = smoothstep(0.72, 0.95, lum);
	vec3 tinted = mix(user_tint * (0.35 + lum * 0.95), vec3(1.0), foam_keep * 0.88);
	return mix(tinted, tex_rgb, neutral);
}

void fragment() {
	float t = effect_time * effect_speed;
	vec3 color = tint;
	float a = 0.0;

	if (kind == 1) {
		int fr = int(mod(floor(t * 10.0 + fract(phase) * 8.0), 8.0));
		float stretch_y = clamp(v_aspect.y / max(v_aspect.x, 0.05), 0.25, 6.0);
		vec4 tex = vec4(0.0);
		if (stretch_y < 0.57) {
			float v_short_top = mix(0.04, 0.34, clamp(UV.y / 0.48, 0.0, 1.0));
			float v_short_bot = mix(0.66, 0.98, clamp((UV.y - 0.36) / 0.64, 0.0, 1.0));
			float blend_sb = smoothstep(0.36, 0.52, UV.y);
			tex = mix(sample_waterfall_cell(fr, UV.x, v_short_top), sample_waterfall_cell(fr, UV.x, v_short_bot), blend_sb);
		} else {
			float top_end = 0.25 / stretch_y;
			float bot_start = 1.0 - 0.32 / stretch_y;
			if (UV.y <= top_end) {
				tex = sample_waterfall_cell(fr, UV.x, UV.y * stretch_y);
			} else if (UV.y >= bot_start) {
				tex = sample_waterfall_cell(fr, UV.x, 0.68 + (UV.y - bot_start) * stretch_y);
			} else {
				float m_norm = (UV.y - top_end) / max(bot_start - top_end, 0.0001);
				vec4 direct_mid = sample_waterfall_cell(fr, UV.x, 0.25 + m_norm * 0.43);
				float chute_span = max((stretch_y - 0.57) / 0.43, 0.01);
				float m_tiled = m_norm * chute_span;
				float ph1 = fract(m_tiled);
				float ph2 = fract(m_tiled + 0.5);
				vec4 s1 = sample_waterfall_cell(fr, UV.x, 0.26 + ph1 * 0.40);
				vec4 s2 = sample_waterfall_cell(fr, UV.x, 0.26 + ph2 * 0.40);
				float w2 = smoothstep(0.15, 0.85, abs(ph1 * 2.0 - 1.0));
				vec4 tiled_mid = mix(s1, s2, w2);
				vec4 top_join = sample_waterfall_cell(fr, UV.x, 0.25 + min(m_tiled, 0.95) * 0.43);
				vec4 bot_join = sample_waterfall_cell(fr, UV.x, 0.68 - min(chute_span - m_tiled, 0.95) * 0.43);
				tiled_mid = mix(tiled_mid, top_join, 1.0 - smoothstep(0.0, 0.32, m_tiled));
				tiled_mid = mix(tiled_mid, bot_join, 1.0 - smoothstep(0.0, 0.32, chute_span - m_tiled));
				tex = mix(direct_mid, tiled_mid, smoothstep(1.02, 1.35, chute_span));
			}
		}
		color = apply_sheet_tint(tex.rgb, tint);
		a = tex.a * strength;
	} else if (kind == 2) {
		// Bọt vỗ đá cel-shading vẽ tay 10-frame (rock_splash_sheet.png — ZERO procedural math!)
		float ph = t * 2.6 + fract(phase) * 10.0;
		int f0 = int(mod(floor(ph), 10.0));
		int f1 = int(mod(float(f0 + 1), 10.0));
		vec4 tex = mix(sample_wave_cell(f0, UV.x, UV.y), sample_wave_cell(f1, UV.x, UV.y), fract(ph));
		color = apply_sheet_tint(tex.rgb, tint);
		a = tex.a * strength;
	} else if (kind == 3) {
		// Sóng vỗ bờ Dual-Scrolling Alpha Erosion v3.8 (seafoam_erosion_tile.png)
		vec2 p = UV - vec2(0.5);
		float edge_fade = (1.0 - smoothstep(0.10, 0.5, abs(p.x))) * (1.0 - smoothstep(0.08, 0.5, abs(p.y)));
		vec4 tA = texture(sprite_sheet, UV * vec2(1.2, 1.5) + vec2(-t * 0.08, t * 0.07) + phase);
		vec4 tB = texture(sprite_sheet, UV * vec2(1.6, 1.3) + vec2(-t * 0.06, -t * 0.08) + phase * 1.7);
		float foam_h = tA.r * 0.56 + tB.a * 0.44;
		float billow = tA.b * 0.58 + tB.b * 0.42;
		float cyc = fract(t * 0.12 + phase);
		float pos_x = mix(0.15, 0.85, 1.0 - pow(max(1.0 - cyc, 1e-5), 1.32)) + (billow - 0.5) * 0.12;
		float seg = smoothstep(0.36, 0.58, billow) * sin(cyc * 3.14159);
		float crest = exp(-((UV.x - pos_x) / 0.028) * ((UV.x - pos_x) / 0.028)) * seg;
		float wake_q = clamp((pos_x - UV.x) / 0.24, 0.0, 1.0);
		float ero_thr = 0.52 + 0.44 * pow(max(wake_q, 1e-5), 0.8) + (1.0 - seg) * 0.25;
		float lace = smoothstep(ero_thr, ero_thr + 0.09, foam_h) * step(UV.x, pos_x) * seg;
		float surf = max(crest, lace * 0.9);
		color = mix(vec3(0.76, 0.95, 0.98) * tint, vec3(1.0), smoothstep(0.45, 0.75, surf));
		a = smoothstep(0.32, 0.68, surf) * edge_fade * 0.58 * strength;
	} else if (kind == 4) {
		// Sương mù & mây biển bồng bềnh (Fluffy layered coastal sea clouds)
		vec2 p = (UV - vec2(0.5)) * 2.0;
		float radial = smoothstep(1.0, 0.12, length(p));
		float n1 = fbm(UV * vec2(3.0, 2.2) + vec2(t * 0.06, -t * 0.04) + phase);
		float n2 = fbm(UV * vec2(6.4, 4.8) - vec2(t * 0.04, t * 0.06) + phase * 1.9);
		float cloud = smoothstep(0.30, 0.72, n1 * 0.68 + n2 * 0.32);
		color = mix(vec3(0.88, 0.96, 0.99), vec3(1.0), smoothstep(0.35, 0.85, cloud)) * tint;
		a = cloud * radial * 0.68 * strength;
	} else if (kind == 5) {
		// Lửa trại (Cel-shaded dancing campfire flame + warm ember halo)
		vec2 uv = UV;
		float dx = (uv.x - 0.5) * 2.0;
		float h = 1.0 - uv.y;
		float flicker = fbm(vec2(uv.x * 4.5, uv.y * 5.0 + t * 3.6 + phase)) - 0.5;
		float width_profile = mix(0.46, 0.04, pow(clamp(h, 1e-5, 1.0), 0.82));
		float body_dist = abs(dx + flicker * 0.38 * h) / max(width_profile, 0.03);
		float outer_flame = smoothstep(1.05, 0.45, body_dist) * smoothstep(0.0, 0.12, h) * smoothstep(0.98, 0.28, h);
		float inner_core = smoothstep(0.62, 0.18, body_dist) * smoothstep(0.02, 0.15, h) * smoothstep(0.68, 0.15, h);
		float warm_halo = exp(-dot(vec2(dx * 0.9, (h - 0.25) * 1.4), vec2(dx * 0.9, (h - 0.25) * 1.4)) * 3.2) * (0.32 + 0.06 * sin(t * 7.0 + phase));
		vec3 flame_col = mix(vec3(1.0, 0.36, 0.06), vec3(1.0, 0.78, 0.18), clamp(h * 0.9 + inner_core * 0.6, 0.0, 1.0));
		flame_col = mix(flame_col, vec3(1.0, 0.97, 0.78), inner_core);
		color = mix(tint * vec3(1.0, 0.62, 0.22), flame_col, clamp(outer_flame * 1.2, 0.0, 1.0));
		a = clamp(max(outer_flame * 0.95, warm_halo), 0.0, 1.0) * strength;
	} else if (kind == 6) {
		// Khói tự nhiên (Billowing rising smoke puffs)
		float h = 1.0 - UV.y;
		float drift = sin(h * 4.0 - t * 1.4 + phase) * 0.12 * h;
		float spread = mix(0.18, 0.46, h);
		float dist = abs((UV.x - 0.5) - drift) / spread;
		float puff = fbm(vec2(UV.x * 4.0, UV.y * 4.5 + t * 0.9 + phase));
		float mask = smoothstep(1.0, 0.25, dist) * smoothstep(0.0, 0.18, h) * smoothstep(1.0, 0.35, h);
		color = mix(vec3(0.55, 0.58, 0.62), vec3(0.86, 0.88, 0.90), puff) * tint;
		a = mask * smoothstep(0.32, 0.75, puff) * 0.42 * strength;
	} else {
		// Hào quang đèn (Pulsing magic lantern / altar glow)
		vec2 p = (UV - vec2(0.5)) * 2.0;
		float r = length(p);
		float pulse = 0.86 + 0.14 * sin(t * 3.2 + phase * 3.0);
		float core = exp(-r * r * 9.5);
		float aura = exp(-r * r * 2.8) * smoothstep(1.0, 0.12, r);
		color = mix(tint, vec3(1.0), core * 0.65);
		a = clamp((aura * 0.55 + core * 0.45) * pulse, 0.0, 1.0) * strength;
	}

	ALBEDO = color;
	ALPHA = clamp(a, 0.0, 1.0);
}
