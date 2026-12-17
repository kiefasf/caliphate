// Valley mist (style test, 17 Dec 2026): a level sheet at the mist's top. Below it, the mist is as thick as the
// land lies deep under the sheet, so it fills the valleys and thins where the ground rises toward it; ridges
// above it stand clear, their feet lost in it. Its top billows, warm cream where the sun is on it, cool blue-grey
// where it isn't. Kept off the battle ground (clear_r from the middle).
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D n_cloud;
uniform sampler2D n_mid;
uniform float top = 60.0;        // m: the height of the mist's top
uniform float deep = 120.0;      // m: how deep the land must lie under the top for the mist to be full
uniform float clear_r = 2500.0;  // m: no mist nearer the middle than this (the battle ground)
uniform float scale = 2600.0;    // m: the size of the billows
uniform vec3 lit_col : source_color = vec3(0.95, 0.92, 0.82);
uniform vec3 shade_col : source_color = vec3(0.70, 0.79, 0.84);

varying vec3 wpos;

global uniform vec3 eye_pos;
// the light of the hour on the mist (white by day, warm at dusk, dim blue at night): it is lit by no lamp of its own
global uniform vec3 air_tint;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// where the land is, behind this spot of the sheet
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	v.xyz /= v.w;
	vec3 ground = (INV_VIEW_MATRIX * vec4(v.xyz, 1.0)).xyz;
	// the land seen is lowered by the Earth's curve: lift it back to read how deep it lies under the mist
	vec2 de = ground.xz - eye_pos.xz;
	ground.y += dot(de, de) / (2.0 * 7433000.0);
	float under = top - ground.y;                                   // how deep the land lies under the top
	float behind = length(v.xyz) - length(VERTEX);                  // how far the eye looks through mist
	float d = clamp(under / deep, 0.0, 1.0) * clamp(behind / (deep * 3.0), 0.0, 1.0);
	// the billowing top: drifting slowly, rolled at the edge
	vec2 p = wpos.xz;
	// the mist rolls: its shape is pushed about by a slow warp that itself drifts, so banks swell, part and
	// curl as they move (about 8 m a second), not a pattern sliding by
	vec2 wq = p / (scale * 0.7) + vec2(TIME * 0.003, -TIME * 0.002);
	vec2 warp = vec2(texture(n_mid, wq).r, texture(n_mid, wq + 0.5).r) - 0.5;
	vec2 q = p + warp * scale * 0.35;
	float b = texture(n_cloud, q / scale + vec2(TIME * 0.003, TIME * 0.001)).r * 0.65 + texture(n_mid, q / (scale * 0.23) - vec2(TIME * 0.006, 0.0)).r * 0.35;
	// broken into banks and drifts, with clear gaps between, never one even sheet
	float a = smoothstep(0.3, 0.75, d * 0.7 + b * 0.75 - 0.2) * (0.55 + 0.45 * smoothstep(0.35, 0.6, b));
	a *= smoothstep(clear_r, clear_r * 1.6, length(p));
	// lit on the billows' tops, cool in the hollows between
	vec3 col = mix(shade_col, lit_col, smoothstep(0.4, 0.7, b));
	ALBEDO = col * air_tint;
	ALPHA = a * 0.9;
}
