// The painted land, shared by everything that stands on it (the ground, the grass): its height, its colour
// and the clouds' shadows at any spot, in metres. Kept in one place so the grass stands on the ground and
// wears its colour.

uniform sampler2D n_big : repeat_enable, filter_linear_mipmap;   // broad soft noise
uniform sampler2D n_mid : repeat_enable, filter_linear_mipmap;   // middle noise
uniform sampler2D n_fine : repeat_enable, filter_linear_mipmap;  // fine noise (brushwork)
uniform sampler2D n_cloud : repeat_enable, filter_linear_mipmap; // the sky's clouds (their shadows)
uniform sampler2D n_soft : repeat_enable, filter_linear_mipmap;  // smooth, broad noise: the tiers' flowing outlines

uniform float rise = 7.0;   // the barely-felt rises: a few metres over hundreds of metres
uniform vec2 cloud_drift = vec2(6.0, 2.5);   // m a second
uniform float cloud_scale = 2600.0;

// the grassland's few chosen colours
uniform vec3 c_deep : source_color = vec3(0.06, 0.17, 0.21);   // deep blue-green
uniform vec3 c_cool : source_color = vec3(0.20, 0.31, 0.26);   // cool green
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

// The land falls in tiers, as in the terraces painting: flat steps, each edge curving like a contour line,
// with a short drop to the next. Near the battle ground the tiers are gentle (about 1.5 m); further out they
// grow to 4.5 m. Rarely, far from the battle ground, the land rises in great stepped heights with cliffs.
const float RISER = 0.2;       // the part of each tier that is the drop to the next
float tiers(float h, float step_h, float riser) {
	float s = h / step_h;
	float i = floor(s);
	return (i + smoothstep(1.0 - riser, 1.0, fract(s))) * step_h;
}
float tier_height(vec2 p) {
	return mix(2.0, 5.0, smoothstep(2500.0, 6000.0, length(p)));
}
// where the land is stepped (1) and where it only swells smoothly (0): about two parts in five stepped
float stepped(vec2 p) {
	return smoothstep(0.50, 0.58, textureLod(n_soft, TURN_A * p / 7000.0 + 0.13, 0.0).r);
}
float base_height(vec2 p) {
	return (wide_lod(n_soft, p, 2600.0) - 0.5) * 30.0;
}
float heights(vec2 p) {
	// the great heights: where a very broad swell rises far from the battle ground
	float far = smoothstep(3500.0, 6000.0, length(p));
	float g = textureLod(n_big, TURN_B * p / 11000.0 + 0.61, 0.0).r;
	return smoothstep(0.58, 0.78, g) * 140.0 * far;
}
// Mountains, far off (from 6 km out, full beyond 11 km): sharp crests made by folding the noise (1 - |2n - 1|
// peaks along a line, not on a dome), spurs stepping down off each main ridge, and small runnels on the spurs.
// Up to about 1.2 km high. x = height, y = how near a crest this spot is (1 on the crest).
vec2 mountain(vec2 p) {
	float far = smoothstep(6000.0, 11000.0, length(p));
	if (far <= 0.0) return vec2(0.0);
	float r1 = 1.0 - abs(2.0 * textureLod(n_big, TURN_A * p / 16000.0 + 0.31, 0.0).r - 1.0);
	float r2 = 1.0 - abs(2.0 * textureLod(n_mid, TURN_B * p / 3800.0 + 0.77, 0.0).r - 1.0);
	float r3 = 1.0 - abs(2.0 * textureLod(n_mid, p / 1100.0 + 0.13, 0.0).r - 1.0);
	float body = smoothstep(0.35, 1.0, r1);
	float h = pow(body, 1.6) * 850.0 + pow(r2, 2.5) * body * 380.0 + pow(r3, 2.0) * body * 90.0;
	return vec2(h * far, pow(r2, 6.0) * body * far);
}
float land_height_raw(vec2 p) {
	float m = textureLod(n_mid, TURN_B * p / 760.0 + 0.21, 0.0).r - 0.5;
	float b = base_height(p);
	// stepped only where the land climbs enough for a real terrace: on nearly flat land the steps would be
	// centimetres high, wandering as contour loops that read as stamps from above
	float gx = base_height(p + vec2(2.0, 0.0)) - base_height(p - vec2(2.0, 0.0));
	float gz = base_height(p + vec2(0.0, 2.0)) - base_height(p - vec2(0.0, 2.0));
	float grad = max(length(vec2(gx, gz)) * 0.25, 0.0005);
	float real_step = 1.0 - smoothstep(10.0, 30.0, RISER * tier_height(p) / grad);
	return mix(b, tiers(b, tier_height(p), RISER), stepped(p) * real_step) + tiers(heights(p), 14.0, 0.12) + m * 4.0 + mountain(p).x;
}

// The land's height, baked once by the GPU into two textures (land_height_raw drawn into them): a fine one
// round the eye (about 1.5 m a texel) and a coarse one over the whole land. Stored in two parts, a half-float
// and what it left over, so the sum is exact; read with one or two lookups instead of ten.
#ifndef BAKING
global uniform sampler2D h_near;
global uniform vec4 h_near_rect;   // x, z of the corner, size in m
global uniform sampler2D h_far;
global uniform vec4 h_far_rect;
global uniform float h_baked;
float land_height(vec2 p) {
	if (h_baked < 0.5) return land_height_raw(p);
	vec2 un = (p - h_near_rect.xy) / h_near_rect.z;
	if (all(greaterThan(un, vec2(0.002))) && all(lessThan(un, vec2(0.998)))) {
		vec2 v = textureLod(h_near, un, 0.0).rg;
		return v.x + v.y;
	}
	vec2 uf = (p - h_far_rect.xy) / h_far_rect.z;
	if (all(greaterThan(uf, vec2(0.0))) && all(lessThan(uf, vec2(1.0)))) {
		vec2 v = textureLod(h_far, uf, 0.0).rg;
		return v.x + v.y;
	}
	return land_height_raw(p);
}
#else
float land_height(vec2 p) { return land_height_raw(p); }
#endif
// where on its tier this spot is: 0 just above a drop (the rim), 1 - RISER .. 1 on the drop itself
float land_tier(vec2 p) {
	return fract(base_height(p) / tier_height(p));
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
	col = mix(col, c_gold, smoothstep(0.52, 0.74, f) * 0.3);
	col = mix(col, c_ochre, smoothstep(0.62, 0.82, m) * smoothstep(0.45, 0.62, f) * 0.15);
	return col;
}

// brushwork: soft-edged dabs of slightly different tone, each a little longer one way, so the land reads
// painted rather than printed
float brush(vec2 p, float size) {
	// the dabs' texture repeats every few tens of metres: the place it is read from is pushed about by a slow,
	// large swell (hundreds of metres), so from high up no two patches of dabs are the same and no stamp shows
	vec2 warp = vec2(textureLod(n_soft, p / 700.0 + 0.31, 0.0).r, textureLod(n_soft, p / 700.0 + 0.77, 0.0).r) - 0.5;
	vec2 q = TURN_B * (p + warp * size * 9.0);
	q.x *= 0.45;
	float n = texture(n_fine, q / size).r;
	float dab = (floor(n * 5.0) + smoothstep(0.25, 0.75, fract(n * 5.0))) / 5.0;
	return dab;
}

// 1 in sun, 0 under a cloud's shadow; soft-edged
float cloud_light(vec2 p, float time) {
	float c = texture(n_cloud, (p - cloud_drift * time) / cloud_scale).r;
	return 1.0 - smoothstep(0.52, 0.64, c) * 0.55;
}

// the colour of the grass's top, laid over the land: the soil's colour warmed toward gold, with patches
// leaning olive or ochre, a few metres across, as a painter varies a field
vec3 grass_top(vec2 p, vec3 ground) {
	float v = texture(n_fine, TURN_A * p / 9.0 + 0.5).r;
	// the clumps of darker, greener grass (a few metres to some tens across): two readings of the noise at
	// unrelated sizes and turns, so no shape repeats across the field (one alone repeats every 60 m and shows)
	float u = texture(n_mid, TURN_B * p / 61.0 + 0.2).r * 0.36 + texture(n_mid, TURN_A * p / 113.0 + 0.41).r * 0.34
		+ texture(n_mid, p / 197.0 + 0.63).r * 0.30;
	// warmed only where the land is already light: the hollows keep their deep teal and olive
	float light_land = smoothstep(0.12, 0.30, dot(ground, vec3(0.33)));
	// sunlit grass in the paintings is yellow-gold and lime, not amber
	vec3 top = mix(ground, vec3(0.55, 0.56, 0.16), (0.3 + v * 0.2) * (0.35 + light_land * 0.65)) * 1.1;
	top = mix(top, c_green * 1.3, smoothstep(0.55, 0.75, u) * 0.45);
	top = mix(top, c_ochre * 1.1, smoothstep(0.7, 0.95, v) * 0.1);
	return top;
}

// Woods: where the soft noise runs high, away from the battle ground (open_half, metres each way, plus 150 m).
// Near, real trees stand there; far off, the land itself rises into a lumpy canopy painted in leaf colours.
uniform vec2 open_half = vec2(0.0);
float wood_mask(vec2 p) {
	float w = smoothstep(0.54, 0.64, textureLod(n_soft, TURN_B * p / 3200.0 + 0.71, 0.0).r);
	vec2 o = abs(p) - open_half - 150.0;
	return w * smoothstep(0.0, 150.0, max(o.x, o.y));
}
float canopy_height(vec2 p) {
	float lump = textureLod(n_mid, TURN_A * p / 45.0 + 0.19, 0.0).r;
	// rounded at the edge: the outer trees lower, the wood swelling toward its middle
	float m = wood_mask(p);
	return smoothstep(0.0, 1.0, m) * (6.0 + lump * 10.0) * (0.5 + 0.5 * m);
}

// The curve of the Earth, as it truly is: the land falls away below the eye by d²/2R. R is the Earth's radius,
// 6371 km, made 7/6 as long by the air bending light over the horizon (7433 km), so a man's eye 1.7 m up sees the
// ground's horizon at about 5 km, and low things past it sink from sight while tall land still stands above it.
// Measured from the eye (not from whatever is drawing, as the sun's shadow pass draws from elsewhere).
global uniform vec3 eye_pos;
float earth_drop(vec3 w) {
	vec2 d = w.xz - eye_pos.xz;
	return dot(d, d) / (2.0 * 7433000.0);
}
