shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;

uniform sampler2D sprite_texture : source_color, filter_linear, repeat_disable;

void vertex() {
    vec3 right = INV_VIEW_MATRIX[0].xyz;
    vec3 camera_up = INV_VIEW_MATRIX[1].xyz;
    vec3 camera_back = INV_VIEW_MATRIX[2].xyz;
    vec3 object_scale = vec3(length(MODEL_MATRIX[0].xyz),
                            length(MODEL_MATRIX[1].xyz),
                            length(MODEL_MATRIX[2].xyz));
    vec3 map_up = normalize(MODEL_MATRIX[1].xyz);
    vec3 world = MODEL_MATRIX[3].xyz
               + right * VERTEX.x * object_scale.x
               + camera_up * VERTEX.y * object_scale.y
               + camera_back * VERTEX.z * object_scale.z;
    vec4 view = VIEW_MATRIX * vec4(world, 1.0);
    vec4 silhouette = PROJECTION_MATRIX * view;

    // A camera-facing card leans its crown backward into a tall cliff.
    // Preserve its screen silhouette, but test depth as an upright prop growing
    // from its ground anchor. At the demo angle this is exactly a vertical card.
    // The denominator also keeps a straight-down camera finite.
    float rise = max(dot(camera_back, map_up), 0.0)
               / max(abs(dot(camera_up, map_up)), 0.2);
    float lift = max(VERTEX.y * object_scale.y, 0.0) * rise;
    view.z += min(lift, max(-view.z - 1.0, 0.0) * 0.9);
    vec4 upright_depth = PROJECTION_MATRIX * view;
    POSITION = silhouette;
    POSITION.z = upright_depth.z / max(upright_depth.w, 0.0001) * silhouette.w;
}

void fragment() {
    vec4 texel = texture(sprite_texture, UV);
    ALBEDO = texel.rgb;
    ALPHA = texel.a;
    ALPHA_SCISSOR_THRESHOLD = 0.1;
}
