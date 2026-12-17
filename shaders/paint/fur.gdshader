// Soft grass (style test, 18 Dec 2026): one even, soft layer over the land, like fur, the way the paintings
// show grass. Drawn as thin layers stacked over the ground ("shells"): each layer shows only the strands that
// reach its height, so near they read as fine grass and further off as one soft mass. Dark at the roots, the
// soil's colour warmed to gold at the top; the top layers lean with the wind; in the clouds' shadows.
shader_type spatial;
render_mode cull_disabled, specular_disabled;

#include "res://shaders/paint/land.gdshaderinc"

uniform int layers = 16;
uniform float tall = 0.45;            // m: how high the grass stands
uniform vec3 shade : source_color = vec3(0.08, 0.16, 0.45);
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float wind = 1.0;
uniform float reach = 115.0;          // m: the soft grass fades out by here
uniform vec2 centre = vec2(0.0);       // the middle of the sheet of soft grass
varying vec3 wpos;
varying float t;
varying vec3 ground;
varying float cloud;

float hash(vec2 c) {
	return fract(sin(dot(c, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	t = float(INSTANCE_ID) / float(layers - 1);
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ground = land_colour(w.xz);
	// height varies a little across the field, gently
	float h = tall * (0.75 + textureLod(n_fine, w.xz / 23.0, 0.0).r * 0.5);
	float gust = textureLod(n_mid, (w.xz - wind_dir * TIME * 4.0) / 70.0, 0.0).r;
	float sway = (sin(TIME * 1.9 + dot(w.xz, wind_dir) * 0.4) * 0.25 + (gust - 0.3) * 1.4) * wind;
	w.xz += wind_dir * sway * 0.12 * t * t;
	w.y = land_height(w.xz) + t * h;
	wpos = w;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w - vec3(0.0, earth_drop(w), 0.0), 1.0)).xyz;
	NORMAL = inverse(mat3(MODEL_MATRIX)) * vec3(0.0, 1.0, 0.0);
}

void fragment() {
	float d = length(wpos - CAMERA_POSITION_WORLD);
	// strands: one in each 3 cm cell, each its own height, thinning to a point at its tip
	vec2 q = wpos.xz / 0.03;
	vec2 cell = floor(q);
	float r = hash(cell);
	float len = 0.35 + r * 0.65;
	// each strand set off the grid, so no pattern shows
	vec2 f = fract(q) - 0.5 - (vec2(hash(cell + 1.3), hash(cell + 5.1)) - 0.5) * 0.5;
	float near = step(length(f), 0.45 * (1.0 - t / len)) * step(t, len);
	// further off the strands are finer than a pixel: the layers turn into a soft mass whose top thins out
	float far = step(t, 0.55 + hash(cell * 0.37 + 3.1) * 0.45);
	float k = smoothstep(4.0, 14.0, d);
	float keep = mix(near, far, k);
	// the bottom layer is always whole: the soil is covered
	if (t > 0.0 && keep < 0.5) discard;
	// and the soft grass fades away at its edge
	if (hash(cell + 7.7) < max(smoothstep(reach * 0.45, reach, d), smoothstep(105.0, 148.0, length(wpos.xz - centre)))) discard;
	vec3 top = grass_top(wpos.xz, ground) * (0.94 + r * 0.12);
	ALBEDO = mix(ground * 0.45, top, pow(t, 0.8));
	ROUGHNESS = 1.0;
	cloud = cloud_light(wpos.xz, TIME);
}

void light() {
	float lit = ATTENUATION * cloud;
	vec3 sun = LIGHT_COLOR / PI;
	DIFFUSE_LIGHT += mix(shade * length(sun) * 0.30, sun * vec3(1.08, 1.0, 0.62), lit);
}
