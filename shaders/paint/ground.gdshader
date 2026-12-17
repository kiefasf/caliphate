// The painted ground (style test, 18 Dec 2026). Colour fields, brushwork at two sizes, cloud shadows drifting
// over the land, and painterly light: the sunlit side warm, the shade cool blue-green instead of dark.
shader_type spatial;
render_mode specular_disabled;

#include "res://shaders/paint/land.gdshaderinc"

uniform vec3 shade : source_color = vec3(0.14, 0.13, 0.30);   // the soil's shade: dark, going violet
uniform vec3 leaf_fleck : source_color = vec3(0.86, 0.62, 0.16);   // fallen leaves   // the colour of shadow
varying vec3 wpos;
varying float cloud;
varying vec3 wn;
uniform float normal_step = 8.0;   // m: how far apart the slope is measured (finer on the near sheet)
uniform float hole = 0.0;          // m: on the far sheet, the square left to the near sheet (pushed under it)
uniform vec3 rock_dark : source_color = vec3(0.07, 0.09, 0.12);
uniform vec3 rim_gold : source_color = vec3(0.95, 0.70, 0.22);

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float y = land_height(w.xz);
	VERTEX.y += y;
	float e = normal_step;
	float hx = land_height(w.xz + vec2(e, 0.0)) - land_height(w.xz - vec2(e, 0.0));
	float hz = land_height(w.xz + vec2(0.0, e)) - land_height(w.xz - vec2(0.0, e));
	NORMAL = normalize(vec3(-hx, 2.0 * e, -hz));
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
	float drop = smoothstep(1.0 - RISER, 1.0 - RISER + 0.04, f) * (1.0 - smoothstep(10.0, 30.0, RISER * T / grad)) * sp;
	col = mix(col, col * 0.5 + rock_dark * 0.5, drop * 0.7);
	float rim = (1.0 - smoothstep(0.0, 3.5, f * T / grad)) * sp;
	rim *= 0.6 + brush(p * 2.0, 2.0) * 0.6;
	col = mix(col, rim_gold * (0.85 + small * 0.3), rim * fade * 0.75);
	float steep = smoothstep(0.35, 0.6, 1.0 - wn.y);
	col = mix(col, rock_dark * (0.8 + small * 0.5), steep);
	cloud = cloud_light(p, TIME);
	ALBEDO = col;
	ROUGHNESS = 1.0;
}

void light() {
	float nl = dot(NORMAL, LIGHT);
	// flat land in full light; only slopes that turn from the sun fall into shade
	float lit = smoothstep(-0.03, 0.06, nl) * ATTENUATION * cloud;
	vec3 sun = LIGHT_COLOR / PI;
	DIFFUSE_LIGHT += mix(shade * length(sun) * 0.42, sun * 0.85, lit);
}
