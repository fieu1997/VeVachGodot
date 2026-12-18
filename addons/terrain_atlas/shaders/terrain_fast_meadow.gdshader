shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D tContact : filter_linear, repeat_disable;
uniform sampler2D tGrass : filter_linear, repeat_disable;
uniform vec4 uFields;
uniform bool uPlan;

varying vec2 vWorld;
void vertex() {
    vWorld = VERTEX.xz;
}

vec3 output_rgb(vec3 rgb) {
    if (OUTPUT_IS_SRGB) return rgb;
    return mix(rgb / 12.92, pow((rgb + vec3(.055)) / 1.055, vec3(2.4)), step(vec3(.04045), rgb));
}

void fragment() {
    float px_fw = max(fwidth(vWorld.x), fwidth(vWorld.y));
    vec2 mir = 1.0 - abs(mod(vWorld * 0.00390625, 2.0) - 1.0);
    vec3 base_rgb = textureLod(tGrass, (vec2(0.5) + mir * 255.0) * 0.0009765625, 0.0).rgb;

    float vy = vWorld.y * 0.023809524;
    float ry = floor(vy);
    float fy = vy - ry;
    float fx = fract((vWorld.x + ry * 97.0) * 0.006211180);
    vec4 tf = textureLod(tGrass, vec2(1.5 + fx * 509.0, 387.5 + fy * 123.0) * 0.0009765625, 0.0);

    float tuft_on = step(0.01, tf.b);
    vec3 sh = base_rgb * (1.0 - tf.g * 0.13 * tuft_on);
    float d = (tf.a - 0.5019608) * 4.0;
    float aa = clamp(px_fw * 0.52, 0.11, 0.28);
    float mask = (1.0 - smoothstep(-aa, aa, d)) * tuft_on;
    float vis = step(0.002, mask);
    vec3 tip_col = clamp(base_rgb * vec3(1.48, 1.28, 1.0) + vec3(0.058, 0.036, 0.014), 0.0, 1.0);
    vec3 blade = mix(base_rgb * vec3(0.88, 0.93, 0.80), tip_col, tf.r);
    vec3 col = mix(sh, blade, mask * 0.94 * vis);

    if (!uPlan) {
        col *= 1.0 - textureLod(tContact, (vWorld * 0.5 + 0.5) / uFields.xy, 0.0).r;
    }
    ALBEDO = output_rgb(col);
}
