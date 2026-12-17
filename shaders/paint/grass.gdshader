// Painted grass tufts near the camera (style test, 18 Dec 2026). Each tuft is one flat card with a few
// blades cut out of it, standing on the land and wearing its colour, swaying in the wind, in the clouds'
// shadows like the ground. No thinking: all on the graphics card.
shader_type spatial;
render_mode cull_disabled, specular_disabled;

#include "res://shaders/paint/land.gdshaderinc"

uniform vec3 shade : source_color = vec3(0.08, 0.16, 0.45);
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float wind = 1.0;
varying vec3 wbase;
varying float tip;
varying float cloud;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	wbase = o;
	tip = clamp(VERTEX.y / 0.6, 0.0, 1.0);
	vec3 add = vec3(0.0, land_height(o.xz) - earth_drop(o), 0.0);
	// sway: slow gusts rolling across the field, and a quick flutter; only the tips move
	float gust = textureLod(n_mid, (o.xz - wind_dir * TIME * 4.0) / 70.0, 0.0).r;
	float sway = (sin(TIME * 1.9 + dot(o.xz, wind_dir) * 0.4) * 0.25 + (gust - 0.3) * 1.4) * wind;
	vec2 bend = wind_dir * sway * 0.20 * tip * tip;
	add += vec3(bend.x, -abs(sway) * 0.03 * tip, bend.y);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * add;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	// five thin blades, narrowing to their tips, leaning
	float t = 1.0 - UV.y;
	float a = 0.0;
	float which = 0.0;
	for (int i = 0; i < 5; i++) {
		float fi = float(i);
		float r = fract(fi * 0.37 + wbase.x * 0.13 + wbase.z * 0.07);
		float cx = 0.14 + fi * 0.18 + (fi - 2.0) * 0.10 * t * t + (r - 0.5) * 0.08 * t;
		float h = 0.5 + r * 0.5;
		float w = 0.032 * (1.0 - t / h);
		float inside = step(abs(UV.x - cx), w) * step(t, h);
		if (inside > a) { a = inside; which = r; }
	}
	if (a < 0.5) discard;
	vec3 ground = land_colour(wbase.xz);
	// dark and cool at the roots, where the light doesn't reach; lighter towards the tips
	// deep teal-black at the roots, lit gold toward the spiky tips; a few blades ochre, a few olive
	vec3 root = mix(c_deep, ground, 0.15) * 0.45;
	vec3 tipc = mix(c_gold, c_ochre, step(0.8, which) * 0.7);
	tipc = mix(tipc, c_green, step(which, 0.2) * 0.6) * (0.95 + which * 0.25);
	ALBEDO = mix(root, tipc, smoothstep(0.0, 0.8, t));
	ROUGHNESS = 1.0;
	cloud = cloud_light(wbase.xz, TIME);
	// thin out with distance, before the blades get too small to draw cleanly
	float d = length(wbase - CAMERA_POSITION_WORLD);
	if (fract(sin(dot(wbase.xz, vec2(12.9898, 78.233))) * 43758.5453) < smoothstep(60.0, 110.0, d)) discard;
}

void light() {
	float lit = ATTENUATION * cloud;
	vec3 sun = LIGHT_COLOR / PI;
	DIFFUSE_LIGHT += mix(shade * length(sun) * 0.30, sun * vec3(1.08, 1.0, 0.62) * 1.05, lit);
}
