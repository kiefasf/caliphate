// Ink lines (style test, 18 Dec 2026): a dark painted edge wherever one shape stands in front of another,
// drawn over the finished picture. Thicker and darker near, fading with distance, so the far land stays soft.
// On a flat square that covers the whole screen.
shader_type spatial;
render_mode unshaded, fog_disabled, depth_test_disabled, cull_disabled, shadows_disabled;

uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform sampler2D depth : hint_depth_texture, filter_nearest;
uniform vec3 ink : source_color = vec3(0.03, 0.04, 0.06);
uniform float strength = 0.85;
uniform float near_fade = 250.0;   // m: lines fade out beyond this

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

float dist_at(vec2 uv, mat4 inv_proj) {
	float d = texture(depth, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float c = dist_at(SCREEN_UV, INV_PROJECTION_MATRIX);
	float far_out = 0.0;
	// how much further away the neighbours are: an edge is where something stands in front of what's behind
	for (int i = 0; i < 4; i++) {
		vec2 o = vec2(float(i == 0) - float(i == 1), float(i == 2) - float(i == 3)) * px * 1.5;
		float n = dist_at(SCREEN_UV + o, INV_PROJECTION_MATRIX);
		far_out = max(far_out, (n - c) / c);
	}
	float line = smoothstep(0.12, 0.35, far_out) * (1.0 - smoothstep(near_fade * 0.4, near_fade, c));
	vec3 col = texture(screen, SCREEN_UV).rgb;
	ALBEDO = mix(col, ink, line * strength);
}
