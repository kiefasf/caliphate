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
uniform vec3 bark : source_color = vec3(0.24, 0.20, 0.18);
uniform vec3 rock_mid : source_color = vec3(0.30, 0.30, 0.33);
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

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	kind = COLOR.r;
	tone = COLOR.b;
	edge = COLOR.a;
	float sway = COLOR.g;
	// the wind: crowns lean with the gusts, clumps at the edge flutter
	float gust = textureLod(n_mid, (o.xz - wind_dir * TIME * 4.0) / 70.0, 0.0).r;
	float lean = (gust - 0.3) * 0.35 + sin(TIME * 0.9 + dot(o.xz, wind_dir) * 0.05) * 0.08;
	float flutter = sin(TIME * 2.6 + dot(VERTEX, vec3(1.7, 2.3, 1.1))) * 0.06;
	vec3 w = vec3(wind_dir.x, 0.0, wind_dir.y) * (lean * sway * sway + flutter * sway * step(0.9, kind)) * wind;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + w;
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	if (kind > 0.9) {
		// a painted clump: spread its corners across the view, so it faces the camera
		vec3 right = INV_VIEW_MATRIX[0].xyz;
		vec3 up = INV_VIEW_MATRIX[1].xyz;
		float scale = length(MODEL_MATRIX[0].xyz);
		vec2 c = UV2 * scale;
		world += right * c.x + up * c.y;
		// rounded light across the clump: its edges turn away a little, as a ball's do
		n = normalize(n + (right * c.x + up * c.y) / max(length(UV2) * scale, 0.01) * 0.45);
	}
	wpos = world;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	NORMAL = normalize(inverse(mat3(MODEL_MATRIX)) * n);
}

void fragment() {
	// the painted clumps are seen from behind as often as not: keep their light the crown's, not flipped
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
	vec3 base;
	line = 0.0;
	inner = 1.0;
	paint_tone = 0.5;
	if (kind > 0.9) {
		vec4 p = texture(leaves, UV);
		if (p.a < 0.5) discard;
		// ink at the edge of the brush shape: where the blurred shape thins, the paint is at its edge
		float soft = textureLod(leaves, UV, 3.0).a;
		line = 1.0 - smoothstep(0.55, 0.8, soft);
		paint_tone = p.r;
		// deep green-teal, a rust clump now and then
		base = mix(leaf_mid, leaf_rust, step(0.9, tone) * 0.6);
		// inside the crown it is darker: the light doesn't get in
		inner = mix(0.30, 1.0, smoothstep(0.2, 0.9, edge));
	} else if (kind > 0.25) {
		paint_tone = brush(wpos.xz * 3.0 + wpos.y * vec2(2.1, -1.3), 1.6);
		base = rock_mid * (0.85 + tone * 0.3);
	} else {
		paint_tone = brush(wpos.xz * 4.0 + wpos.y * vec2(1.3, 2.1), 1.2);
		base = bark * (0.85 + tone * 0.3);
	}
	// trunks and rocks: ink where the surface turns away from the eye, round their outline
	if (kind < 0.9) {
		line = 1.0 - smoothstep(0.12, 0.35, abs(dot(NORMAL, VIEW)));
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
		vec3 lit_c = mix(leaf_lit, own, 0.15 + step(0.9, tone) * 0.4);
		want = mix(mix(shade_c, mid_c, smoothstep(0.0, 0.6, lit)), lit_c, smoothstep(0.55, 1.0, lit)) * inner;
	} else if (kind > 0.25) {
		want = mix(rock_shade * 1.4, rock_lit, lit);
	} else {
		want = mix(leaf_shade * 0.8, ALBEDO * 1.6, lit);
	}
	want = mix(want, ink, line * 0.9);
	DIFFUSE_LIGHT += want / max(ALBEDO, vec3(0.01)) * power;
}
