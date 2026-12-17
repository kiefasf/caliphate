// The painted ground (style test, 18 Dec 2026). Colour fields, brushwork at two sizes, cloud shadows drifting
// over the land, and painterly light: the sunlit side warm, the shade cool blue-green instead of dark.
shader_type spatial;
render_mode specular_disabled;

#include "res://shaders/paint/land.gdshaderinc"

uniform vec3 shade : source_color = vec3(0.06, 0.20, 0.27);   // the colour of shadow
varying vec3 wpos;
varying float cloud;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float y = land_height(w.xz);
	VERTEX.y += y;
	float e = 8.0;
	float hx = land_height(w.xz + vec2(e, 0.0)) - land_height(w.xz - vec2(e, 0.0));
	float hz = land_height(w.xz + vec2(0.0, e)) - land_height(w.xz - vec2(0.0, e));
	NORMAL = normalize(vec3(-hx, 2.0 * e, -hz));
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
