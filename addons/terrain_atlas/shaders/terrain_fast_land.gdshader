shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D tContact : filter_linear, repeat_disable;
uniform sampler2D tTops : filter_linear, repeat_disable;
uniform vec4 uGrid;
uniform vec4 uFields;
uniform vec2 uLandSize;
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
    vec2 pixel = vec2(clamp(vWorld.x, 0.5, uGrid.z - 0.5), 512.0 + clamp(vWorld.y, 0.5, uGrid.w - 0.5));
    vec3 col = textureLod(tTops, pixel / uLandSize, 0.0).rgb;
    if (!uPlan) {
        col *= 1.0 - textureLod(tContact, (vWorld * 0.5 + 0.5) / uFields.xy, 0.0).r;
    }
    ALBEDO = output_rgb(col);
}
