shader_type canvas_item;
// The ground of the battlefield, painted from rubberduck's grassland tiles (CC0, made into
// sheets of 16 by tools/make_rd_ground.gd): a dry summer plain of pale grass, with bare earth
// and sand coming through in broad, soft stretches whose edges are broken up, earth on the
// river banks, a shaded floor under the woods (the trees stand on it: ground.gd), lit by the
// hills. Every tile square of the world takes one of its sheet's 16 tiles at random, so the
// ground never shows a repeating pattern. Drawn one 2 km square at a time (each with its
// own data map). Coordinates are metres.

uniform sampler2D grass_tex : source_color, filter_linear_mipmap;
uniform sampler2D grass2_tex : source_color, filter_linear_mipmap;
uniform sampler2D dirt_tex : source_color, filter_linear_mipmap;
uniform sampler2D dirt2_tex : source_color, filter_linear_mipmap;
uniform sampler2D sand_tex : source_color, filter_linear_mipmap;
uniform sampler2D noise_tex : repeat_enable, filter_linear;   // seamless noise 0..1
uniform sampler2D rock_tex : source_color, repeat_enable, filter_linear_mipmap;      // SBS Overworld: stony ground
uniform sampler2D rock2_tex : source_color, repeat_enable, filter_linear_mipmap;     // grass with stone breaking through
uniform sampler2D cracked_tex : source_color, repeat_enable, filter_linear_mipmap;   // cracked dry earth
uniform sampler2D pale_tex : source_color, repeat_enable, filter_linear_mipmap;      // pale dry grass
uniform sampler2D data_tex : filter_linear;   // R hill light (0.5 = flat), G forest, B river bank
uniform vec2 data_origin = vec2(0.0);   // where this square's data map starts, in metres
uniform vec2 data_size = vec2(2080.0);   // and how far it covers
uniform float tile_m = 14.0;   // metres wide one diamond tile is

// the sheets: 4 x 4 cells of a 96 px tile with a 4 px wrapped border
const float N = 96.0;
const float PAD = 4.0;
const float CELL = 104.0;

varying vec2 world;

void vertex() {
	world = VERTEX;
}

// The world laid out as the artist's 2:1 diamonds m metres wide, so the tiles keep the
// pack's look and fit either camera. (Square (u, v) to the diamond: x = (u - v) m/2,
// y = (u + v) m/4; this is the way back.)
vec2 iso(vec2 w, float m) {
	return vec2(w.x / m + 2.0 * w.y / m, 2.0 * w.y / m - w.x / m);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// One ground from its sheet: the tile square under this pixel picks one of the 16 tiles.
vec3 tile_at(sampler2D t, float salt, float m) {
	vec2 q = iso(world, m);
	vec2 cell = floor(q);
	float i = floor(hash(cell + salt) * 16.0);
	vec2 at = vec2(mod(i, 4.0), floor(i / 4.0)) * CELL + PAD;
	vec2 uv = (at + fract(q) * N) / (4.0 * CELL);
	vec2 k = vec2(N / (4.0 * CELL));
	return textureGrad(t, uv, dFdx(q) * k, dFdy(q) * k).rgb;
}

vec3 tile(sampler2D t, float salt) {
	return tile_at(t, salt, tile_m);
}

void fragment() {
	float n_detail = texture(noise_tex, world / 90.0 + 0.37).r;    // breaks up every edge
	float jag = (n_detail - 0.5) * 0.12;
	float n_dry = texture(noise_tex, world / 2600.0).r + jag * 0.5;       // wide sandy stretches
	float n_worn = texture(noise_tex, world / 900.0 + 0.5).r + jag;       // bare earth
	float n_grass = texture(noise_tex, world / 700.0 + 0.11).r;           // which grass
	float n_dark = texture(noise_tex, world / 1300.0 + 0.71).r;           // which earth
	float n_tint = texture(noise_tex, world / 220.0 + 0.23).r;            // small changes of colour
	vec4 d = texture(data_tex, (world - data_origin) / data_size);

	// each sheet is only read where it shows (keeps the frame rate up: Game Design 4.7.6)
	float w_g2 = smoothstep(0.25, 0.75, n_grass) * 0.45;   // a gentle change, never a patch
	float w_dirt = max(smoothstep(0.55, 0.85, n_worn) * 0.55, d.b * 0.9);   // bare earth, river banks
	float w_dark = smoothstep(0.4, 0.7, n_dark);
	float w_sand = smoothstep(0.66, 0.76, n_dry) * 0.5;   // firm-edged, not a haze
	float w_wood = smoothstep(0.45, 0.95, d.g);   // tight to the trees: the data is soft at 40 m

	vec3 col = w_g2 < 0.999 ? tile(grass_tex, 0.0) : vec3(0.0);
	if (w_g2 > 0.001) { col = mix(col, tile(grass2_tex, 17.0), w_g2); }
	// the pack's grass is a spring green: dried to the straw and olive of a Syrian August
	float lum = dot(col, vec3(0.3, 0.59, 0.11));
	col = mix(col, vec3(lum), 0.6) * vec3(1.55, 1.32, 0.78);
	if (w_dirt > 0.001) {
		vec3 e = w_dark < 0.999 ? tile(dirt_tex, 31.0) : vec3(0.0);
		if (w_dark > 0.001) { e = mix(e, tile(dirt2_tex, 47.0), w_dark); }
		col = mix(col, e, w_dirt);
	}
	if (w_sand > 0.001) { col = mix(col, tile(sand_tex, 59.0), w_sand); }
	// Stony ground and cracked earth from the SBS Overworld pack (Game Design 4.8.5): the
	// Yarmouk plateau is basalt, and in places the grey stone breaks through the grass in
	// stretches tens of metres across; elsewhere a dry hollow has baked and cracked. Each is
	// laid twice at different sizes and turns and blended, so its square never shows.
	float n_rock = texture(noise_tex, world / 420.0 + 0.83).r + jag * 0.8;
	float w_rock = max(smoothstep(0.66, 0.78, n_rock) * 0.65, smoothstep(0.35, 0.8, d.b) * 0.85);   // and the gorge's stony slopes
	if (w_rock > 0.001) {
		vec2 q1 = world / 11.0;
		vec2 q2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * world / 15.0 + 0.37;
		vec3 r1 = texture(rock_tex, q1).rgb;
		vec3 r2 = texture(rock2_tex, q2).rgb;
		vec3 rk = mix(r1, r2, smoothstep(0.3, 0.7, n_detail));
		col = mix(col, rk * vec3(1.05, 1.0, 0.92), w_rock);
	}
	float n_crack = texture(noise_tex, world / 300.0 + 0.19).r + jag;
	float w_crack = smoothstep(0.74, 0.84, n_crack) * 0.55 * (1.0 - w_rock);
	if (w_crack > 0.001) {
		vec2 q1 = world / 8.0 + 0.11;
		vec2 q2 = mat2(vec2(0.6, -0.8), vec2(0.8, 0.6)) * world / 12.0;
		vec3 ck = mix(texture(cracked_tex, q1).rgb, texture(cracked_tex, q2).rgb, smoothstep(0.3, 0.7, n_detail));
		col = mix(col, ck, w_crack);
	}
	float w_pale = smoothstep(0.68, 0.84, texture(noise_tex, world / 260.0 + 0.57).r) * 0.35 * (1.0 - w_rock);
	if (w_pale > 0.001) {
		vec3 pk = texture(pale_tex, world / 10.0 + 0.7).rgb;
		col = mix(col, pk * vec3(1.05, 1.0, 0.85), w_pale);
	}
	// The plain close in (Game Design 4.8.5): what a man standing on it would see. Clumps of
	// darker, greener grass a few metres to some tens of metres across, pale dry flecks between
	// them, and here and there a small bare spot. Seen from far they average out to the same plain.
	float m1 = texture(noise_tex, world / 38.0 + 0.29).r;
	float m2 = texture(noise_tex, world / 11.0 + 0.83).r;
	float m3 = texture(noise_tex, world / 6.0 + 0.41).r;
	float mix12 = m1 * 0.6 + m2 * 0.4;
	float clump = smoothstep(0.54, 0.72, mix12);
	col = mix(col, col * vec3(0.74, 0.84, 0.62), clump * 0.6);
	float pale = smoothstep(0.56, 0.74, 1.0 - mix12);
	col = mix(col, col * vec3(1.13, 1.09, 0.94), pale * 0.55);
	float spot = smoothstep(0.76, 0.84, m3) * smoothstep(0.55, 0.3, m1);
	if (spot > 0.001) { col = mix(col, tile(dirt_tex, 31.0) * vec3(1.08, 1.04, 0.95), spot * 0.75); }
	// Tracks worn by herds and travellers across the plain: narrow strips of bare, dusty earth
	// a metre or so wide, running long and fairly straight, bending gently, coming and going.
	// Two directions; along each, one track every 650 or 900 m (each at its own place in its band).
	float px0 = max(fwidth(world.x), fwidth(world.y));
	for (int k = 0; k < 2; k++) {
		float a = k == 0 ? 0.35 : 1.95;
		vec2 dir = vec2(cos(a), sin(a));
		float along = dot(world, dir);
		float across = dot(world, vec2(-dir.y, dir.x));
		float sp = k == 0 ? 650.0 : 900.0;
		float band = floor(across / sp);
		float off = 0.2 + 0.6 * hash(vec2(band, float(k) * 7.0));
		float wob = (texture(noise_tex, vec2(along / 900.0, band * 0.37 + float(k) * 0.5)).r - 0.5) * 140.0
			+ (texture(noise_tex, vec2(along / 160.0, band * 0.61 + 0.3)).r - 0.5) * 12.0;
		float dist = abs(across - (band + off) * sp - wob) + (n_detail - 0.5) * 0.4;   // metres from its middle
		float half_w = k == 0 ? 0.8 : 0.6;
		float on = 1.0 - smoothstep(half_w, half_w + max(0.35, px0), dist);
		// only some stretches are worn into tracks, and none on the river banks
		on *= smoothstep(0.38, 0.5, texture(noise_tex, vec2(along / 1100.0, band * 0.23 + float(k))).r) * (1.0 - d.b);
		on *= 1.0 - smoothstep(1.2, 3.0, px0);   // too fine to draw from far
		if (on > 0.001) {
			vec3 earth = tile(dirt_tex, 31.0) * vec3(1.12, 1.06, 0.94);
			float rut = 1.0 - smoothstep(0.0, 0.25, abs(dist - half_w * 0.45));   // a darker line each side
			col = mix(col, earth * (1.0 - rut * 0.12), on * 0.8);
		}
	}
	// the floor of a wood: the same ground in the trees' shade
	col = mix(col, col * vec3(0.7, 0.7, 0.58), w_wood);
	// seen from far (a pixel wider than about 6 m) the trees are not drawn (ground.gd,
	// TREE_ZOOM): the wood becomes the average of its crowns and their shade instead
	float far = smoothstep(4.5, 7.0, fwidth(world.x));
	col = mix(col, vec3(0.24, 0.29, 0.16), w_wood * far * 0.8);
	// Close up, the big tiles alone are a blur (one tile pixel is 15 cm): the same grass, laid
	// again much smaller, gives the ground its blades and grit. It fades in from about 3 px
	// per metre and is full from about 12 (a pixel narrower than 8 cm).
	float px = max(fwidth(world.x), fwidth(world.y));   // metres one pixel covers (more up the screen when tilted)
	float close = 1.0 - smoothstep(0.08, 0.33, px);
	if (close > 0.001) {
		vec3 lw = vec3(0.3, 0.59, 0.11);
		float mean = dot(textureLod(grass_tex, vec2(0.5), 12.0).rgb, lw) + 0.001;
		float l1 = dot(tile_at(grass_tex, 71.0, 2.4), lw) / mean - 1.0;
		float l2 = dot(tile_at(grass2_tex, 83.0, 0.8), lw) / mean - 1.0;
		// and grit: fine noise at 30 cm and 10 cm, darker specks of earth between the stalks
		// (each fades out before it is finer than about two pixels, or it would shimmer in stripes)
		float g1 = (texture(noise_tex, world / 0.9 + 0.13).r - 0.5) * (1.0 - smoothstep(0.1, 0.22, px));
		float g2 = (texture(noise_tex, world / 0.3 + 0.61).r - 0.5) * (1.0 - smoothstep(0.035, 0.075, px));
		float speck = smoothstep(0.18, 0.3, -g2) * 0.35;
		col *= 1.0 + close * (clamp(l1 * 1.1 + l2 * 0.8, -0.5, 0.5) + g1 * 0.35 + g2 * 0.2 - speck * 0.8);
	}
	col *= mix(0.95, 1.05, n_tint);
	col *= 0.62 + d.r * 0.76;                                    // hills: lit and shaded slopes
	COLOR = vec4(col, 1.0);
}
