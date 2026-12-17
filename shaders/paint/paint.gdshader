// The paint pass (style test, 17 Dec 2026): turns the finished picture into paint. Each spot takes the colour of
// the calmest of the four patches around it (a Kuwahara filter), so smooth fills break into flat dabs with crisp
// edges between them, as brush strokes lie; the dabs grow with distance, so far things become broad strokes
// (a painted impression, not detail). Edges are nudged by a noise so outlines wobble like wet paint, and the
// whole picture lies on a paper grain. On a flat square covering the screen.
shader_type spatial;
render_mode unshaded, fog_disabled, depth_test_disabled, cull_disabled, shadows_disabled;

uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform sampler2D depth : hint_depth_texture, filter_nearest;
uniform sampler2D grain;           // a fine noise for the paper and the wobble
uniform float near_step = 1.0;     // px between samples near
uniform float far_step = 1.9;      // px between samples far off
uniform float far_from = 60.0;     // m: the dabs start growing here
uniform float far_to = 3000.0;     // m: and are their largest here
uniform float wobble = 1.6;        // px: how far edges wander
uniform float paper = 0.06;        // how strong the paper grain is
uniform float outline = 0.0;       // painted outlines round things: off (the reference paintings draw none)
uniform vec3 ink = vec3(0.03, 0.045, 0.06);

// how near the land or thing at this spot is, as 1/distance (flat land changes evenly in it across the screen,
// so only the true edges of things show)
float near_of(vec2 uv, mat4 inv) {
	float d = texture(depth, uv).r;
	vec4 v = inv * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.w / v.z;
}

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	float d = texture(depth, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float dist = -v.z / v.w;
	float far_k = smoothstep(far_from, far_to, dist);
	float step_px = mix(near_step, far_step, far_k);
	// wet edges: the whole sample spot drifts a little by a slow noise
	vec2 ga = SCREEN_UV * VIEWPORT_SIZE / 512.0;
	vec2 g = vec2(texture(grain, ga).r, texture(grain, ga + 0.5).r) - 0.5;
	vec2 uv = clamp(SCREEN_UV + g * wobble * px * (1.0 + far_k), px * 8.0, 1.0 - px * 8.0);
	// four patches (up-left, up-right, down-left, down-right), each 3 x 3 samples
	vec3 m[4];
	vec3 s[4];
	for (int q = 0; q < 4; q++) {
		m[q] = vec3(0.0);
		s[q] = vec3(0.0);
	}
	for (int j = 0; j < 3; j++) {
		for (int i = 0; i < 3; i++) {
			vec2 o = vec2(float(i), float(j)) * step_px * 1.4 * px;
			vec3 c0 = texture(screen, uv + vec2(-o.x, -o.y)).rgb;
			vec3 c1 = texture(screen, uv + vec2(o.x, -o.y)).rgb;
			vec3 c2 = texture(screen, uv + vec2(-o.x, o.y)).rgb;
			vec3 c3 = texture(screen, uv + vec2(o.x, o.y)).rgb;
			m[0] += c0; s[0] += c0 * c0;
			m[1] += c1; s[1] += c1 * c1;
			m[2] += c2; s[2] += c2 * c2;
			m[3] += c3; s[3] += c3 * c3;
		}
	}
	vec3 col = vec3(0.0);
	float best = 1e9;
	for (int q = 0; q < 4; q++) {
		vec3 mean = m[q] / 9.0;
		vec3 var = abs(s[q] / 9.0 - mean * mean);
		float sv = var.r + var.g + var.b;
		if (sv < best) {
			best = sv;
			col = mean;
		}
	}
	// paper: a fine grain, lighter and darker, and the colour pooling a touch darker in the grain's hollows
	float pg = texture(grain, SCREEN_UV * VIEWPORT_SIZE / 160.0).r;
	col *= 1.0 + (pg - 0.5) * paper * 2.0;
	// outlines: dark paint where a thing stands in front of something farther off, a little wobbly (from the
	// wet-edge drift), thinner where the thing is brightly lit, as a painter leaves the light side soft
	if (outline > 0.0) {
	vec2 lo = px * 2.2;
	float nc = near_of(uv, INV_PROJECTION_MATRIX);
	float lap = (near_of(uv + vec2(lo.x, 0.0), INV_PROJECTION_MATRIX) + near_of(uv - vec2(lo.x, 0.0), INV_PROJECTION_MATRIX) + near_of(uv + vec2(0.0, lo.y), INV_PROJECTION_MATRIX) + near_of(uv - vec2(0.0, lo.y), INV_PROJECTION_MATRIX) - 4.0 * nc) / max(nc, 1e-6);
	float lum = dot(col, vec3(0.3, 0.55, 0.15));
	float edge = smoothstep(0.25, 0.9, -lap) * (1.0 - smoothstep(0.35, 0.8, lum) * 0.6);
	col = mix(col, ink, edge * outline);
	}
	ALBEDO = col;
}
