// The painted ground (style test, 18 Dec 2026). Colour fields, brushwork at two sizes, cloud shadows drifting
// over the land, and painterly light: the sunlit side warm, the shade cool blue-green instead of dark.
shader_type spatial;
render_mode specular_disabled;

#include "res://shaders/paint/land.gdshaderinc"

uniform vec3 shade : source_color = vec3(0.08, 0.16, 0.45);   // the soil's shade: dark, going violet
uniform vec3 leaf_fleck : source_color = vec3(0.86, 0.62, 0.16);   // fallen leaves   // the colour of shadow
varying vec3 wpos;
varying float cloud;
varying vec3 wn;
uniform float normal_step = 8.0;   // m: how far apart the slope is measured (finer on the near sheet)
uniform float hole = 0.0;          // m: on the far sheet, the square left to the near sheet (pushed under it)
uniform vec3 rock_dark : source_color = vec3(0.07, 0.09, 0.12);
uniform vec3 rim_gold : source_color = vec3(0.95, 0.70, 0.22);

varying float far_k;
varying float wood_k;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float y = land_height(w.xz);
	// on the mountains the slope is read over a wider span: broad painted planes, not small facets
	float e = max(normal_step, 45.0 * smoothstep(6000.0, 9000.0, length(w.xz)));
	float sx = (land_height(w.xz + vec2(e, 0.0)) - land_height(w.xz - vec2(e, 0.0))) / (2.0 * e);
	float sz = (land_height(w.xz + vec2(0.0, e)) - land_height(w.xz - vec2(0.0, e))) / (2.0 * e);
	// the painted canopy raised over far woods, only where real trees are no longer drawn, and only looked up
	// where there is wood (most of the land skips it)
	far_k = smoothstep(2100.0, 2300.0, distance(w.xz, CAMERA_POSITION_WORLD.xz));
	wood_k = far_k > 0.0 ? wood_mask(w.xz) * far_k : 0.0;
	if (wood_k > 0.0) {
		float c0 = canopy_height(w.xz);
		sx += (canopy_height(w.xz + vec2(6.0, 0.0)) - c0) / 6.0 * far_k;
		sz += (canopy_height(w.xz + vec2(0.0, 6.0)) - c0) / 6.0 * far_k;
		y += c0 * far_k;
	}
	VERTEX.y += y - earth_drop(w);
	NORMAL = normalize(vec3(-sx, 1.0, -sz));
	wn = NORMAL;
	if (hole > 0.0 && max(abs(w.x), abs(w.z)) < hole) {
		VERTEX.y -= 60.0;
	}
	wpos = vec3(w.x, y, w.z);
}

void fragment() {
	vec2 p = wpos.xz;
	vec3 col = land_colour(p);
	float d = length(wpos - CAMERA_POSITION_WORLD);
	// big dabs, seen from high up, and small ones, seen near; each fades where it would be too fine to see
	float big = brush(p, 34.0);
	float small = brush(p * 1.3 + 13.0, 3.0);
	float near = 1.0 - smoothstep(80.0, 450.0, d);
	float far = 1.0 - smoothstep(2500.0, 9000.0, d);
	// the dabs change hue as well as tone, as paint does: some lean to ochre, some to teal
	float dab = (big - 0.5) * far + (small - 0.5) * near * 0.9;
	col *= 1.0 + dab * 0.45;
	col = mix(col, c_ochre, smoothstep(0.25, 0.45, dab) * 0.22);
	col = mix(col, c_cool, smoothstep(-0.25, -0.45, dab) * 0.35);
	// the land wears the grass's top colour far and wide, so where the near soft grass ends no line shows
	col = mix(col, grass_top(p, land_colour(p)) * 0.92, 0.7);
	// fallen leaves: small gold flecks scattered over the soil, seen near
	float fl = texture(n_fine, TURN_A * p / 1.3 + 0.37).r;
	float fl2 = texture(n_fine, TURN_B * p / 0.55 + 0.71).r;
	col = mix(col, leaf_fleck * (0.8 + fl2 * 0.4), step(0.74, fl) * step(0.6, fl2) * (1.0 - smoothstep(30.0, 120.0, d)));
	// the tiers: a gold line along the top of each drop, the drop itself dark earth, steep ground bare rock
	float f = land_tier(p);
	float fade = 1.0 - smoothstep(1500.0, 5000.0, d);
	// measured in metres from the drop, so a rim stays a band of a few metres however gently the land slopes
	float T = tier_height(p);
	float gx = base_height(p + vec2(1.0, 0.0)) - base_height(p - vec2(1.0, 0.0));
	float gz = base_height(p + vec2(0.0, 1.0)) - base_height(p - vec2(0.0, 1.0));
	float grad = max(length(vec2(gx, gz)) * 0.5, 0.0005);
	float sp = stepped(p);
	// where the land is nearly flat its steps are only centimetres high and wander as contour loops: neither the
	// drop nor its gold rim is drawn there, only where a real step stands
	float real_step = (1.0 - smoothstep(10.0, 30.0, RISER * T / grad)) * sp;
	float drop = smoothstep(1.0 - RISER, 1.0 - RISER + 0.04, f) * real_step;
	col = mix(col, col * 0.5 + rock_dark * 0.5, drop * 0.7);
	float rim = (1.0 - smoothstep(0.0, 3.5, f * T / grad)) * real_step;
	rim *= 0.6 + brush(p * 2.0, 2.0) * 0.6;
	col = mix(col, rim_gold * (0.85 + small * 0.3), rim * fade * 0.75);
	float steep = smoothstep(0.35, 0.6, 1.0 - wn.y);
	col = mix(col, rock_dark * (0.8 + small * 0.5), steep);
	cloud = cloud_light(p, TIME);
	// the floor of a wood lies in its crowns' shade: deep teal, near black, as the gaps between the crowns are
	// in the forest painting (only where the wood is close and dense; its edge fades out into the open)
	float under = smoothstep(0.35, 0.8, wood_mask(p));
	col = mix(col, vec3(0.012, 0.045, 0.048), under * 0.85);
	// far woods: the canopy painted crown by crown (about 30 m each), deep teal, olive-gold or rust, with dark
	// hollows between the crowns and the crowns' tops catching the light
	float crown_v = texture(n_mid, TURN_A * p / 32.0 + 0.19).r;
	float tree_hue = texture(n_mid, TURN_B * p / 140.0 + 0.53).r;
	vec3 leafc = mix(vec3(0.05, 0.20, 0.23), vec3(0.30, 0.29, 0.09), smoothstep(0.56, 0.64, tree_hue));
	leafc = mix(leafc, vec3(0.50, 0.22, 0.07), smoothstep(0.68, 0.72, tree_hue));
	leafc *= 0.55 + smoothstep(0.3, 0.7, crown_v) * 0.6;
	col = mix(col, leafc, smoothstep(0.05, 0.3, wood_k));
	// mountains: flanks streaked straight down the slope (runnels, as long brush strokes), deep blue-teal with
	// olive-gold patches, and a dark fringe of trees along the crests
	vec2 mt = mountain(p);
	if (mt.x > 1.0) {
		vec2 across = normalize(vec2(-wn.z, wn.x) + 1e-4);
		float runnel = texture(n_fine, vec2(dot(p, across) / 55.0, wpos.y / 900.0) + 0.29).r;
		float runnel2 = texture(n_mid, vec2(dot(p, across) / 260.0, wpos.y / 2500.0) + 0.61).r;
		float patch = texture(n_mid, TURN_A * p / 1800.0 + 0.47).r;
		vec3 mcol = mix(vec3(0.04, 0.12, 0.20), vec3(0.20, 0.24, 0.12), smoothstep(0.5, 0.7, patch) * 0.5);
		mcol = mix(mcol, vec3(0.10, 0.24, 0.30), smoothstep(0.6, 0.75, runnel2) * 0.6);
		mcol *= 0.35 + smoothstep(0.35, 0.7, runnel * 0.6 + runnel2 * 0.4) * 1.1;
		mcol = mix(mcol, vec3(0.03, 0.07, 0.09), smoothstep(0.35, 0.8, mt.y));
		col = mix(col, mcol, smoothstep(20.0, 140.0, mt.x));
	}
	ALBEDO = col;
	ROUGHNESS = 1.0;
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	// flat land in full light; only slopes that turn from the sun fall into shade
	float lit = smoothstep(-0.03, 0.06, nl) * ATTENUATION * cloud;
	vec3 sun = LIGHT_COLOR / PI;
	// the light gold and strong, the shade deep blue, as in the paintings
	DIFFUSE_LIGHT += mix(shade * length(sun) * 0.30, sun * vec3(1.08, 1.0, 0.62) * 1.0, lit);
}
