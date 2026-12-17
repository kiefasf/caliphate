// Ground mist in the air round the eye (style test, 17 Dec 2026): real fog filling the space, so on foot you
// stand in it and it lies about you, lit by the sun, shadowed by the trees, glowing toward the light. The same
// rule as the far mist sheet: its top lies a few metres over the land's smoothed lie (deep in hollows, thin on
// flats, none on rises), thinning upward into a feathered top, its banks drifting and rolling with the air.
shader_type fog;

#include "res://shaders/paint/land.gdshaderinc"
global uniform vec3 air_tint;   // the light of the hour on the mist's own glow

uniform float reach = 120.0;     // m: the size of a hollow, as the sheet reads it
uniform float thick = 0.05;      // the mist's density where it is full
uniform float glow_k = 0.8;     // how much the mist glows of itself

void fog() {
	vec3 w = WORLD_POSITION;
	vec2 p = w.xz;
	float h = land_height(p);
	float lie = (land_height(p + vec2(reach, 0.0)) + land_height(p - vec2(reach, 0.0))
		+ land_height(p + vec2(0.0, reach)) + land_height(p - vec2(0.0, reach))) * 0.25;
	float n = textureLod(n_mid, (p + vec2(TIME * 1.5, TIME * 0.6)) / 900.0, 0.0).r;
	float level = mix(-1.0, 6.0, smoothstep(0.3, 0.8, n));
	float top = max(lie + level, h - 0.5);
	// height above the land as it is drawn (the Earth's curve lowers it)
	float y = w.y + earth_drop(w);
	// banks and billows: a drifting warp, the billows leaning a little with height so they read as wisps
	vec2 wq = p / 260.0 + vec2(TIME * 0.010, -TIME * 0.006);
	vec2 warp = vec2(textureLod(n_mid, wq, 0.0).r, textureLod(n_mid, wq + 0.5, 0.0).r) - 0.5;
	vec2 q = p + warp * 90.0 - vec2(TIME * 1.2, TIME * 0.5) + vec2(y * 3.0, -y * 2.0);
	float b = textureLod(n_cloud, q / 220.0, 0.0).r * 0.6 + textureLod(n_mid, q / 45.0, 0.0).r * 0.4;
	float soft = 1.5 + b * 4.0;
	float under = top - y;
	float d = thick * smoothstep(0.25, 0.65, b) * smoothstep(0.0, soft, under) * step(h - 0.5, y);
	// kept off the battle ground
	vec2 o = abs(p) - open_half - vec2(150.0);
	d *= smoothstep(0.0, 150.0, max(o.x, o.y));
	DENSITY = d;
	// the mist glows of itself, as in the paintings (sunlit cream on its upper billows, cool blue-grey deep in it);
	// the sun still lights it further and the trees still shade it
	vec3 glow = mix(vec3(0.42, 0.50, 0.55), vec3(1.0, 0.97, 0.86), smoothstep(0.0, soft + 2.0, soft + 2.0 - under * 0.5) * 0.6 + b * 0.4);
	ALBEDO = vec3(0.95, 0.94, 0.88);
	EMISSION = glow * glow_k * air_tint;
}
