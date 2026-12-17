// The painted things on the land (style test, 18 Dec 2026): trees, shrubs, rocks. Light laid on in a few flat
// tones, as a painter does: a gold edge where the sun catches, a middle tone, and deep cool teal-blue in the
// shade. Leaves sway in the wind; the clouds' shadows pass over everything as over the ground.
shader_type spatial;
render_mode cull_disabled, specular_disabled;

#include "res://shaders/paint/land.gdshaderinc"

uniform vec3 shade : source_color = vec3(0.17, 0.23, 0.33);
uniform vec3 leaf_dark : source_color = vec3(0.07, 0.16, 0.17);
uniform vec3 leaf_mid : source_color = vec3(0.17, 0.29, 0.22);
uniform vec3 leaf_lit : source_color = vec3(0.50, 0.46, 0.22);
uniform vec3 bark_dark : source_color = vec3(0.06, 0.07, 0.08);
uniform vec3 bark_lit : source_color = vec3(0.30, 0.28, 0.25);
uniform vec3 rock_dark : source_color = vec3(0.11, 0.14, 0.19);
uniform vec3 rock_lit : source_color = vec3(0.52, 0.47, 0.40);
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float wind = 1.0;

varying vec3 wpos;
varying float kind;
varying float tone;
varying float cloud;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	kind = COLOR.r;
	tone = COLOR.b;
	float sway = COLOR.g;
	// the wind: whole crowns lean with the gusts, the edges of the clumps flutter
	float gust = textureLod(n_mid, (o.xz - wind_dir * TIME * 4.0) / 70.0, 0.0).r;
	float lean = (gust - 0.3) * 0.35 + sin(TIME * 0.9 + dot(o.xz, wind_dir) * 0.05) * 0.08;
	float flutter = sin(TIME * 3.1 + dot(VERTEX, vec3(1.7, 2.3, 1.1))) * 0.05;
	vec3 w = vec3(wind_dir.x, 0.0, wind_dir.y) * (lean * sway * sway + flutter * sway * step(0.75, kind)) * wind;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * w;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// dabs of tone laid across each thing, in world space so neighbours don't repeat each other
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float dab = brush(wpos.xz * 3.0 + wpos.y * vec2(2.1, -1.3), 1.6);
	float tv = (tone - 0.5) * 0.25 + (dab - 0.5) * 0.35;
	vec3 base;
	if (kind > 0.75) {
		base = leaf_mid * (1.0 + tv);
	} else if (kind > 0.25) {
		base = mix(rock_dark, rock_lit, 0.55) * (1.0 + tv * 0.8);
	} else {
		base = mix(bark_dark, bark_lit, 0.5) * (1.0 + tv * 0.8);
	}
	ALBEDO = base;
	ROUGHNESS = 1.0;
	cloud = cloud_light(wpos.xz, TIME);
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	// three flat tones with soft edges between them
	float lit = smoothstep(-0.05, 0.1, nl) * 0.55 + smoothstep(0.45, 0.6, nl) * 0.45;
	lit *= ATTENUATION * cloud;
	vec3 sun = LIGHT_COLOR / PI;
	vec3 dark;
	vec3 bright;
	if (kind > 0.75) {
		dark = leaf_dark / max(leaf_mid, vec3(0.01));
		bright = leaf_lit / max(leaf_mid, vec3(0.01));
	} else if (kind > 0.25) {
		dark = rock_dark / max(mix(rock_dark, rock_lit, 0.55), vec3(0.01));
		bright = rock_lit / max(mix(rock_dark, rock_lit, 0.55), vec3(0.01));
	} else {
		dark = bark_dark / max(mix(bark_dark, bark_lit, 0.5), vec3(0.01));
		bright = bark_lit / max(mix(bark_dark, bark_lit, 0.5), vec3(0.01));
	}
	vec3 shade_light = shade * length(sun) * 0.30 * dark * 2.2;
	DIFFUSE_LIGHT += mix(shade_light, sun * bright * 0.9, lit);
}
