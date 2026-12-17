// The painted land, shared by everything that stands on it (the ground, the grass): its height, its colour
// and the clouds' shadows at any spot, in metres. Kept in one place so the grass stands on the ground and
// wears its colour.

uniform sampler2D n_big : repeat_enable, filter_linear_mipmap;   // broad soft noise
uniform sampler2D n_mid : repeat_enable, filter_linear_mipmap;   // middle noise
uniform sampler2D n_fine : repeat_enable, filter_linear_mipmap;  // fine noise (brushwork)
uniform sampler2D n_cloud : repeat_enable, filter_linear_mipmap; // the sky's clouds (their shadows)

uniform float rise = 7.0;   // the barely-felt rises: a few metres over hundreds of metres
uniform vec2 cloud_drift = vec2(6.0, 2.5);   // m a second
uniform float cloud_scale = 2600.0;

// the grassland's few chosen colours
uniform vec3 c_deep : source_color = vec3(0.06, 0.17, 0.21);   // deep blue-green
uniform vec3 c_cool : source_color = vec3(0.12, 0.36, 0.38);   // cool green
uniform vec3 c_green : source_color = vec3(0.30, 0.33, 0.16);  // fresh green
uniform vec3 c_gold : source_color = vec3(0.78, 0.55, 0.18);   // sunlit gold-green
uniform vec3 c_ochre : source_color = vec3(0.72, 0.35, 0.11);  // dry ochre

const mat2 TURN_A = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
const mat2 TURN_B = mat2(vec2(0.28, 0.96), vec2(-0.96, 0.28));

// noise with no visible repeat: two samples at sizes that never line up, turned against each other
float wide(sampler2D t, vec2 p, float size) {
	return (texture(t, p / size).r + texture(t, TURN_A * p / (size * 1.618) + 0.37).r) * 0.5;
}
float wide_lod(sampler2D t, vec2 p, float size) {
	return (textureLod(t, p / size, 0.0).r + textureLod(t, TURN_A * p / (size * 1.618) + 0.37, 0.0).r) * 0.5;
}

float land_height(vec2 p) {
	float b = wide_lod(n_big, p, 2600.0) - 0.5;
	float m = textureLod(n_mid, TURN_B * p / 760.0 + 0.21, 0.0).r - 0.5;
	return (b * 3.0 + m * 0.6) * rise;
}

// the underpainting: broad fields of colour across kilometres; values stepped a little, as a painter lays
// flat patches of tone rather than smooth gradients
vec3 land_colour(vec2 p) {
	float b = wide(n_big, p, 1700.0);
	float m = wide(n_mid, p, 420.0);
	float f = b + (m - 0.5) * 0.18;
	float stepped = (floor(f * 9.0) + smoothstep(0.35, 0.65, fract(f * 9.0))) / 9.0;
	f = mix(f, stepped, 0.35);
	// the palette of the paintings: deep teal in the hollows, olive, then amber gold and burnt ochre over most
	// of the open land, so the light has warm ground to fall on
	vec3 col = mix(c_deep, c_cool, smoothstep(0.16, 0.30, f));
	col = mix(col, c_green, smoothstep(0.26, 0.44, f));
	col = mix(col, c_gold, smoothstep(0.52, 0.74, f) * 0.8);
	col = mix(col, c_ochre, smoothstep(0.62, 0.82, m) * smoothstep(0.45, 0.62, f) * 0.5);
	return col;
}

// brushwork: soft-edged dabs of slightly different tone, each a little longer one way, so the land reads
// painted rather than printed
float brush(vec2 p, float size) {
	vec2 q = TURN_B * p;
	q.x *= 0.45;
	float n = texture(n_fine, q / size).r;
	float dab = (floor(n * 5.0) + smoothstep(0.25, 0.75, fract(n * 5.0))) / 5.0;
	return dab;
}

// 1 in sun, 0 under a cloud's shadow; soft-edged
float cloud_light(vec2 p, float time) {
	float c = texture(n_cloud, (p - cloud_drift * time) / cloud_scale).r;
	return 1.0 - smoothstep(0.55, 0.62, c) * 0.9;
}
