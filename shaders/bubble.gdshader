shader_type canvas_item;
// A speech bubble (Game Design 5.1, after your picture): a white oval and its tail as one smooth
// shape, worked out per pixel from its distance to the edge, so the rim is never jagged at any
// size. A thick dark rim, a soft grey shade inside along the rim, and a faint shadow outside.
// Everything is in pixels of the rect this is drawn on.

uniform vec2 size;          // the rect, in pixels
uniform vec2 centre;        // the oval's centre in the rect
uniform vec2 rad;           // the oval's half-width and half-height
uniform vec2 tail_a;        // the tail's base, two points inside the oval...
uniform vec2 tail_b;
uniform vec2 tail_tip;      // ...and its tip, by the speaker
uniform float alpha = 1.0;
uniform float rim = 3.2;    // the dark rim's thickness
uniform float shade = 16.0; // how far in the shade reaches
uniform vec3 paper_col = vec3(1.0);              // the paper: white, or parchment (a setting)
uniform vec3 shade_col = vec3(0.70, 0.70, 0.69); // the shade along the rim inside
uniform vec3 rim_col = vec3(0.05);               // the rim
uniform float grain = 0.0;                       // parchment mottling, 0 for clean paper
uniform bool panel = false;   // a rounded strip (the parchment subtitles) instead of an oval with a tail
uniform float corner = 9.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// the distance to an oval's edge (Inigo Quilez's close approximation): below 0 inside
float sd_oval(vec2 p, vec2 r) {
	float k0 = length(p / r);
	float k1 = length(p / (r * r));
	return k0 * (k0 - 1.0) / max(k1, 1e-4);
}

// the exact distance to a triangle (Inigo Quilez)
float sd_tri(vec2 p, vec2 p0, vec2 p1, vec2 p2) {
	vec2 e0 = p1 - p0, e1 = p2 - p1, e2 = p0 - p2;
	vec2 v0 = p - p0, v1 = p - p1, v2 = p - p2;
	vec2 q0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
	vec2 q1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
	vec2 q2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
	float s = sign(e0.x * e2.y - e0.y * e2.x);
	vec2 d = min(min(vec2(dot(q0, q0), s * (v0.x * e0.y - v0.y * e0.x)),
					 vec2(dot(q1, q1), s * (v1.x * e1.y - v1.y * e1.x))),
					 vec2(dot(q2, q2), s * (v2.x * e2.y - v2.y * e2.x)));
	return -sqrt(d.x) * sign(d.y);
}

// the two joined with a small round fillet, as a hand-drawn bubble's tail flows out of it
float smin(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

float shape(vec2 p) {
	if (panel) {
		vec2 q = abs(p - centre) - rad + vec2(corner);
		return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
	}
	return smin(sd_oval(p - centre, rad), sd_tri(p, tail_a, tail_b, tail_tip), 7.0);
}

void fragment() {
	vec2 p = UV * size;
	float d = shape(p);
	float aa = 0.75;   // half a pixel either side: smooth edges
	// the faint shadow outside, a little down and to the right
	float ds = shape(p - vec2(2.0, 3.0));
	float sh = (1.0 - smoothstep(-1.0, 7.0, ds)) * 0.32;
	// inside the rim: white, shading to grey towards the rim
	float inside = 1.0 - smoothstep(-rim - aa, -rim + aa, d);
	float t = clamp((d + rim + shade) / shade, 0.0, 1.0);   // 0 deep inside, 1 at the rim
	// parchment: soft blotches and a fine fibre, never so strong as to fight the letters
	float m = vnoise(p / 22.0) * 0.6 + vnoise(p / 7.0) * 0.3 + vnoise(p * vec2(0.9, 0.25)) * 0.1;
	vec3 base = paper_col * (1.0 - grain * (m - 0.5) * 0.9);
	vec3 paper = mix(base, shade_col, pow(t, 2.2));
	// the rim itself
	float body = 1.0 - smoothstep(-aa, aa, d);
	vec3 col = mix(rim_col, paper, inside);
	float a = max(body, sh * (1.0 - body));
	col = mix(vec3(0.0), col, body / max(a, 1e-4));
	COLOR = vec4(col, a * alpha);
}
