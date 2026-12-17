// Ground mist (style test, 17 Dec 2026), as it lies in life and in the forest painting: cool air settles into
// low ground, so the mist's top lies a few metres above the land's smoothed lie: deep in hollows, a thin wisp on
// flat land, none on rises. Its level differs from place to place and drifts. Seen from above it is thin; seen
// across, the eye looks through a long way of it and it stands white. It rolls and changes shape as it moves.
// A sheet at the mist's top that follows the eye; kept off the battle ground.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;

#include "res://shaders/paint/land.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform float reach = 120.0;        // m: how far round the land's lie is read (the size of a hollow)
uniform float thick = 0.045;        // how thick the mist is: per metre looked through
uniform vec3 lit_col : source_color = vec3(0.97, 0.95, 0.86);
uniform vec3 shade_col : source_color = vec3(0.66, 0.76, 0.80);

varying float depth_here;   // how deep the mist is over the land here
varying vec3 wpos;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = land_height(w.xz);
	float lie = (land_height(w.xz + vec2(reach, 0.0)) + land_height(w.xz - vec2(reach, 0.0))
		+ land_height(w.xz + vec2(0.0, reach)) + land_height(w.xz - vec2(0.0, reach))) * 0.25;
	// the level differs from place to place, and slowly drifts: 0.3 m wisps to 6 m banks over the lie
	float n = textureLod(n_mid, (w.xz + vec2(TIME * 1.5, TIME * 0.6)) / 900.0, 0.0).r;
	float level = mix(-1.0, 6.0, smoothstep(0.3, 0.8, n));
	float top = max(lie + level, h - 0.5);
	depth_here = top - h;
	wpos = vec3(w.x, top, w.z);
	VERTEX.y = top - earth_drop(w) - MODEL_MATRIX[3].y;
}

void fragment() {
	if (depth_here < 0.05) discard;
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	v.xyz /= v.w;
	// how far the eye looks through mist: from this sheet to the land behind it (from below, the eye is in it)
	float behind = FRONT_FACING ? length(v.xyz) - length(VERTEX) : length(VERTEX);
	behind = min(behind, 400.0);
	vec2 p = wpos.xz;
	// the mist rolls: a drifting warp pushes its banks about, small billows inside them, all moving with the air
	vec2 wq = p / 260.0 + vec2(TIME * 0.010, -TIME * 0.006);
	vec2 warp = vec2(texture(n_mid, wq).r, texture(n_mid, wq + 0.5).r) - 0.5;
	vec2 q = p + warp * 90.0 - vec2(TIME * 1.2, TIME * 0.5);
	float b = texture(n_cloud, q / 220.0).r * 0.6 + texture(n_mid, q / 45.0).r * 0.4;
	float dens = thick * smoothstep(0.25, 0.65, b) * smoothstep(0.0, 1.5, depth_here);
	// the mist thins upward: over its top few metres (more where the billows are) it grows from nothing to full,
	// so its top is feathered, not a hard sheet. Along the eye's path down through it, the depth below the top
	// grows by s a metre; the part of the path in the thin top is taken off (as the integral of that ramp gives)
	float soft = 1.5 + b * 4.0;
	vec3 ray = normalize((INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz);
	float s = max(FRONT_FACING ? -ray.y : ray.y, 0.002);
	float full = min(behind * s, depth_here);
	float eff = full > soft ? (full - soft * 0.5) / s : full * full / (2.0 * soft * s);
	float a = 1.0 - exp(-eff * dens);
	// near the eye the mist is in the air itself (the fog in the air takes over within about 250 m)
	a *= smoothstep(170.0, 240.0, length(VERTEX));
	// kept off the battle ground
	vec2 o = abs(p) - open_half - vec2(150.0);
	a *= smoothstep(0.0, 150.0, max(o.x, o.y));
	// bright cream on the billows' tops, cool blue-grey in the hollows of the mist
	vec3 col = mix(shade_col, lit_col, smoothstep(0.35, 0.7, b));
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 0.85);
}
