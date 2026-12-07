shader_type canvas_item;
// Fair-weather clouds drifting over the field (Game Design 4.8.5). They sit between you and
// the land: soft white heaps, lit from the south-west, greyer in their thick middles,
// ragged at the edges, with their shade on the ground below them, down and to the right.
// They come and go: clear spells between them. From close in (each man a piece) you are
// under them, and only their shade slides over the ground. A few looks into one small
// noise picture a pixel: cheap.

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec2 cam_center;    // the middle of the view, in metres
uniform float zoom = 1.0;   // pixels a metre
uniform vec2 vp_size;
uniform float coverage = 0.6;   // (higher: fewer clouds)
uniform float turn = 1.0;       // -1 in the friend's view, turned round

const vec2 DRIFT = vec2(16.0, 3.5);      // east, a little south: cloud units a second
const vec2 SHADE = vec2(-150.0, -230.0); // where to look for the cloud over this spot of ground

float cloud(vec2 p) {
	vec2 q = p / 3400.0;
	// the big heaps, their outlines bent by a second, slower noise
	vec2 bend = vec2(texture(noise_tex, q * 0.6 + vec2(0.31, 0.07)).r, texture(noise_tex, q * 0.6 + vec2(0.63, 0.49)).r) - 0.5;
	float heap = texture(noise_tex, q + bend * 0.1).r;
	// billows and rags on them
	vec2 r = q * 2.6 + bend * 0.15;
	float rag = texture(noise_tex, r).r * 0.55 + texture(noise_tex, r * 2.3 + 0.19).r * 0.3 + texture(noise_tex, r * 5.2 + 0.57).r * 0.15;
	float d = smoothstep(0.4, 0.85, heap) * 0.85 + (rag - 0.47) * 0.3;
	// clear spells and cloudier spells, a few minutes each
	float c = coverage + 0.05 * sin(TIME * 0.013) + 0.03 * sin(TIME * 0.031 + 1.7);
	return smoothstep(c, c + 0.3, d);
}

void fragment() {
	// The clouds are nearer you than the land: they grow less than it as you zoom in.
	float cz = 0.9 * pow(zoom, 0.4);
	vec2 p = cam_center + (UV * vp_size - vp_size * 0.5) / cz * turn - DRIFT * TIME;
	float shade = cloud(p + SHADE);
	float seen = 1.0 - smoothstep(2.0, 7.0, zoom);   // close in, you are under them
	float body = seen > 0.0 ? cloud(p) : 0.0;
	float top = pow(body, 1.2) * 0.6 * seen;
	// lit from the south-west: brighter where the cloud thins towards the sun
	float lee = top > 0.0 ? cloud(p + vec2(70.0, 90.0)) : 0.0;
	vec3 lit = vec3(1.0, 0.985, 0.95);
	vec3 deep = vec3(0.8, 0.82, 0.87);
	vec3 c = mix(lit, deep, clamp(body * 0.3 + (lee - body) * 0.6, 0.0, 0.45));
	float dark = shade * 0.2 * (1.0 - top);
	float a = top + dark;
	vec3 col = (c * top + vec3(0.05, 0.05, 0.08) * dark) / max(a, 0.0001);
	COLOR = vec4(col, a);
}
