// The painted things on the land (style test, 18 Dec 2026): trees, shrubs, rocks. A painting in 3D:
// - leaf clumps are painted brush shapes that always face the camera, so from any angle they read as paint;
// - the whole crown is lit as one mass: rich gold where the sun falls, deep near-black teal in the shade;
// - the shade is strong and cool, the lit colour warm and beautiful; leaves sway, clouds' shadows pass over.
shader_type spatial;
render_mode cull_disabled, specular_disabled;

#include "res://shaders/paint/land.gdshaderinc"

uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;
// the colours: a few chosen hues, with deep darks
uniform vec3 leaf_mid : source_color = vec3(0.08, 0.30, 0.34);   // canopy cerulean #1E6B7B
uniform vec3 leaf_shade : source_color = vec3(0.059, 0.165, 0.212); // deep shadow teal #0F2A36
uniform vec3 leaf_lit : source_color = vec3(0.86, 0.58, 0.18);   // sunlit amber gold #E6B83C
uniform vec3 leaf_rust : source_color = vec3(0.722, 0.353, 0.110);  // burnt ochre #B85A1C
uniform vec3 bark : source_color = vec3(0.34, 0.28, 0.25);        // warm grey-brown bark
uniform vec3 pale : source_color = vec3(0.78, 0.74, 0.66);        // thin branches and twigs, pale
uniform vec3 rock_mid : source_color = vec3(0.07, 0.08, 0.11);     // near-black core of the rock
uniform vec3 rock_glow : source_color = vec3(0.10, 0.36, 0.56);    // cerulean glowing in its shade
uniform vec3 moss : source_color = vec3(0.78, 0.56, 0.16);         // gold-ochre moss on top
uniform vec3 rock_lit : source_color = vec3(0.85, 0.64, 0.36);
uniform vec3 rock_shade : source_color = vec3(0.059, 0.165, 0.212);
uniform vec3 shade_tint : source_color = vec3(0.10, 0.18, 0.30);   // the cool blue cast of shadow
uniform vec3 ink : source_color = vec3(0.025, 0.035, 0.05);   // painted outlines, near black
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float wind = 1.0;

varying vec3 wpos;
varying float kind;
varying float tone;
varying float edge;
varying float cloud;
varying float paint_tone;
varying float line;
varying float inner;
varying vec3 wn;
varying float moss_k;
varying float hue;
varying float swayv;
varying float groove;
varying float mist_k;
varying float far_lv;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	kind = COLOR.r;
	tone = COLOR.b;
	edge = COLOR.a;
	float sway = COLOR.g;
	swayv = sway;
	// the wind: crowns lean with the gusts, clumps at the edge flutter
	// gusts roll across the land at 9 m a second, so a grove bends tree after tree; each tree also rocks on
	// its own beat, and every clump flutters
	float gust = textureLod(n_mid, (o.xz - wind_dir * TIME * 9.0) / 90.0, 0.0).r;
	float beat = fract(sin(dot(o.xz, vec2(3.1, 7.7))) * 437.5) * 6.28;
	float lean = (gust - 0.3) * 0.9 + sin(TIME * 1.1 + beat) * 0.12 + sin(TIME * 2.3 + beat * 1.7) * 0.05;
	float flutter = sin(TIME * 4.2 + dot(VERTEX, vec3(1.7, 2.3, 1.1)) + beat) * 0.12 * (0.5 + gust);
	vec3 w = vec3(wind_dir.x, 0.0, wind_dir.y) * (lean * sway * sway + flutter * sway * step(0.9, kind)) * wind;
	// far off the sway is smaller than a spot of the screen: there it only makes the small leaves sparkle on and
	// off, so it fades out (the leaves' flutter first, the lean of whole crowns farther), measured from the eye
	float eye_d = distance(o.xz, eye_pos.xz);
	w *= mix(1.0, 0.0, smoothstep(250.0, 500.0, eye_d));
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + w;
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	if (kind > 0.9) {
		// a painted clump: spread its corners across the view, so it faces the camera
		vec3 right = INV_VIEW_MATRIX[0].xyz;
		vec3 up = INV_VIEW_MATRIX[1].xyz;
		float scale = length(MODEL_MATRIX[0].xyz);
		vec2 c = UV2 * scale;
		// a clump within a few metres of the eye would fill the screen, card over card, and add nothing to the
		// picture: it shrinks to nothing as the eye comes into the crown, so walking through foliage stays cheap
		c *= smoothstep(1.5, 4.5, distance(world, eye_pos));
		world += right * c.x + up * c.y;
		// rounded light across the clump: its edges turn away a little, as a ball's do
		n = normalize(n + (right * c.x + up * c.y) / max(length(UV2) * scale, 0.01) * 0.45);
	}
	wpos = world;
	// far woods stand with their feet in haze: the lower few metres of a far tree fade toward the mist
	float above = world.y - o.y;
	mist_k = (1.0 - smoothstep(0.5, 8.0, above)) * smoothstep(250.0, 1400.0, length((VIEW_MATRIX * vec4(world, 1.0)).xyz)) * 0.75;
	wn = n;
	// each tree its own colour, as in the paintings, but by stretches: a few hundred metres of wood share a hue
	// (deep teal, here and there olive-gold), each tree straying a little from its neighbours, so from above the
	// crowns join into masses as in the forest painting instead of a confetti of colours; a rare tree is rust
	float own_h = fract(sin(dot(o.xz, vec2(12.9898, 78.233))) * 43758.5453);
	float region = textureLod(n_mid, o.xz / 380.0 + 0.27, 0.0).r;
	hue = clamp((region - 0.5) * 2.4 + 0.45 + (own_h - 0.5) * 0.3, 0.0, 0.92);
	hue = own_h > 0.985 ? 0.97 : hue;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world - vec3(0.0, earth_drop(world), 0.0), 1.0)).xyz;
	NORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * n);
}

void fragment() {
	// the painted clumps are seen from behind as often as not: keep their light the crown's, not flipped
	// (only the clumps: trunks and rocks carry true outward normals, whichever way their faces wind)
	if (!FRONT_FACING && COLOR.r > 0.9) { NORMAL = -NORMAL; }
	vec3 base;
	line = 0.0;
	groove = 0.0;
	far_lv = 0.0;
	moss_k = 0.0;
	inner = 1.0;
	paint_tone = 0.5;
	if (kind > 0.9) {
		// far off, the texture is read sharper than the screen would ask, so a far crown keeps a ragged edge of
		// leaves instead of blurring to a round ball (the paint pass then softens it into brushwork)
		float far_leaf = smoothstep(60.0, 900.0, length(VERTEX));
		float sharp = mix(1.0, 0.85, far_leaf);
		far_lv = far_leaf;
		vec4 p = textureGrad(leaves, UV, dFdx(UV) * sharp, dFdy(UV) * sharp);
		float cut = mix(0.5, 0.3, far_leaf);
		if (p.a < cut) discard;
		// ink at the edge of the brush shape: where the blurred shape thins, the paint is at its edge
		float soft = textureLod(leaves, UV, 3.0).a;
		line = 1.0 - smoothstep(0.55, 0.8, soft);
		paint_tone = p.r;
		// a pale twig showing through the leaves
		if (p.g > 0.5) {
			line = 0.0;
		}
		// one family of colour, as a painted wood is: most crowns deep teal to green-teal, a few olive-gold,
		// a rare rust one as an accent
		vec3 crown = mix(leaf_mid, vec3(0.010, 0.073, 0.040), smoothstep(0.0, 0.75, hue));
		crown = mix(crown, vec3(0.085, 0.095, 0.012), step(0.80, hue));
		crown = mix(crown, leaf_rust * 0.85, step(0.95, hue));
		base = mix(crown, leaf_rust, step(0.93, tone) * 0.5 * (1.0 - far_leaf));
		base = mix(base, pale * 0.8, step(0.5, p.g));
		// inside the crown it is darker: the light doesn't get in
		inner = mix(0.30, 1.0, smoothstep(0.2, 0.9, edge));
	} else if (kind > 0.25) {
		paint_tone = brush(wpos.xz * 3.0 + wpos.y * vec2(2.1, -1.3), 1.6);
		base = rock_mid * (0.85 + tone * 0.3);
		// moss where the rock faces the sky, its edge broken by the brush
		moss_k = smoothstep(0.45, 0.62, wn.y + (paint_tone - 0.5) * 0.5);
	} else {
		// the bark: long streaks running along the wood, dark grooves between pale ridges, measured in metres
		// round and along each limb so every trunk carries its own pattern
		vec2 b = vec2(UV.x * max(UV2.x, 0.3), UV.y);
		float s1 = texture(n_fine, vec2(b.x / 0.7, b.y / 6.0) + tone * 7.0).r;
		float s2 = texture(n_fine, vec2(b.x / 0.2, b.y / 2.0) + tone * 3.0).r;
		float streak = s1 * 0.65 + s2 * 0.35;
		groove = smoothstep(0.47, 0.38, streak);
		// the deep creases between the trunk's buttresses: dark, the light doesn't get in
		groove = max(groove, smoothstep(0.35, 0.75, UV2.y) * 0.9);
		paint_tone = streak;
		base = bark * (0.65 + smoothstep(0.5, 0.62, streak) * 0.5) * (0.9 + tone * 0.2);
		// big painted strokes of light and dark running along the wood, as a brush would lay them
		float broad = texture(n_mid, vec2(b.x / 1.6, b.y / 9.0) + tone * 5.0).r;
		base *= 0.65 + smoothstep(0.35, 0.7, broad) * 0.7;
		// at the foot and over the roots: moss, gold-green where it catches light, with the deep blue shade
		float above = wpos.y - land_height(wpos.xz);
		moss_k = smoothstep(1.6, 0.3, above + (broad - 0.5) * 1.5) * 0.85;
		// thin, high branches go pale
		base = mix(base, pale * 0.85, smoothstep(0.62, 0.95, swayv));
	}
	// trunks and rocks: ink where the surface turns away from the eye, round their outline
	if (kind < 0.9) {
		line = 1.0 - smoothstep(0.12, 0.35, abs(dot(NORMAL, VIEW)));
		line = max(line, groove * 0.75);
	}
	// the ink fades with distance, so far things stay soft
	line *= 1.0 - smoothstep(120.0, 400.0, length(VERTEX));
	ALBEDO = mix(base, ink, line * 0.9);
	// little sky light inside crowns and under rocks: the shade stays deep
	AO = (kind > 0.9) ? mix(0.2, 0.6, edge) : 0.5;
	AO_LIGHT_AFFECT = 0.0;
	ROUGHNESS = 1.0;
	cloud = cloud_light(wpos.xz, TIME);
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	// the painted light: the brush's own light and dark strokes shift where the shadow line falls
	float shift = (paint_tone - 0.5) * 0.7;
	float lit = smoothstep(-0.05, 0.15, nl + shift) * 0.6 + smoothstep(0.45, 0.6, nl + shift) * 0.4;
	// leaves take only a little of their own crown's shadow: the crown's shape already shades them
	lit *= mix(ATTENUATION, 1.0, step(0.9, kind) * 0.75) * cloud;
	vec3 sun = LIGHT_COLOR / PI;
	float power = length(sun) * 1.7;
	// the colour each thing turns to, set straight from the palette: amber gold in the light, deep teal in
	// the shade (DIFFUSE_LIGHT is multiplied by ALBEDO afterwards, so it is divided out here)
	vec3 want;
	if (kind > 0.9) {
		vec3 own = ALBEDO;
		vec3 shade_c = mix(leaf_shade, own * 0.6, 0.35);
		vec3 mid_c = own;
		vec3 lit_c = mix(leaf_lit, own, 0.4 + step(0.9, tone) * 0.3);
		// far off a crown is lit as one mass in its own colour: a warm top, the rest its own deep hue, so a
		// far wood reads as one painted body rather than sparks of gold
		lit = mix(lit, lit * 0.55, far_lv);
		lit_c = mix(lit_c, mix(own * 1.1, leaf_lit, 0.22), far_lv);
		shade_c = mix(shade_c, mix(leaf_shade, own, 0.3) * 0.75, far_lv);
		// the sunlit side of a leaf mass is olive-gold-green, as in the forest painting, not lemon
		lit_c = mix(own * 1.5, vec3(0.20, 0.19, 0.025), 0.55);
		want = mix(mix(shade_c, mid_c, smoothstep(0.0, 0.6, lit)), lit_c, smoothstep(0.55, 1.0, lit)) * inner;
		// the sun lands as scattered gold flecks on the tops of the leaf masses, not as whole gold crowns: only
		// where the light is full and the brush stroke is light does the leaf catch fire
		float fleck = smoothstep(0.86, 0.92, lit * 0.3 + paint_tone * 0.7) * step(0.7, lit) * (1.0 - far_lv * 0.6);
		want = mix(want, leaf_lit * vec3(1.25, 1.2, 0.5), fleck);
	} else if (kind > 0.25) {
		// the rock: its shade glows cerulean, its lit face stays dark and warm, moss on top turns gold
		vec3 stone = mix(rock_glow * 0.17, rock_lit * 0.3, lit);
		vec3 mossc = mix(moss * 0.35, moss, lit);
		want = mix(stone, mossc, moss_k);
	} else {
		// bark: warm where lit, cool teal-violet in its shade
		// (in linear light: the shade a deep violet-teal, near black)
		want = mix(vec3(0.014, 0.013, 0.008) * (0.6 + ALBEDO * 4.0) + vec3(0.0, 0.004, 0.006), ALBEDO * 0.75 + vec3(0.012, 0.005, 0.0), lit);
		want = mix(want, mix(rock_glow * 0.12, moss * 0.4, lit), moss_k);
		// and on the bark: a gold splash where the sun falls on a light stroke
		want = mix(want, leaf_lit * vec3(1.0, 0.95, 0.4), smoothstep(0.8, 0.9, lit * 0.5 + paint_tone * 0.55) * 0.8);
	}
	// leaf edges are not inked (the forest painting edges its leaf masses only by a darker tone of their own colour);
	// bark and rock keep the dark ink of the dry brush
	vec3 rim = kind > 0.9 ? want * 0.6 : ink;
	want = mix(want, rim, line * 0.9);
	want = mix(want, vec3(0.20, 0.27, 0.29), mist_k * 0.6);
	DIFFUSE_LIGHT += want / max(ALBEDO, vec3(0.01)) * power;
}
