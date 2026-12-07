shader_type canvas_item;
// The guidebook's cover (Game Design 13.1): deep brown leather (ambientCG Leather030, CC0),
// lit through its own grain, darker and worn toward the edges, with a gilt rule tooled in
// near the edge and a blind (dark) rule inside it. Rounded corners.

uniform sampler2D leather : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D leather_n : hint_normal, repeat_enable, filter_linear_mipmap;
uniform vec2 size = vec2(600.0, 860.0);   // pixels
uniform float tile = 420.0;               // pixels the leather image covers
uniform vec2 offset = vec2(0.0);          // where the leather is cut from (each board its own)
uniform float gilt_inset = 13.0;
uniform float blind_inset = 22.0;
uniform float radius = 9.0;
uniform float spine_side = -1.0;          // -1 none; 0 the left edge is the spine; 1 the right

float rbox(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void fragment() {
	vec2 px = UV * size;
	vec2 tuv = (px + offset) / tile;
	vec3 base = texture(leather, tuv).rgb;
	// deep, serious brown: the red taken down, darker
	float lum = dot(base, vec3(0.3, 0.59, 0.11));
	base = mix(vec3(lum), base, 0.62) * vec3(0.80, 0.62, 0.46) * 0.95;
	vec3 n = texture(leather_n, tuv).rgb * 2.0 - 1.0;
	vec3 l = normalize(vec3(-0.45, -0.6, 0.75));
	float shade = 0.72 + 0.42 * clamp(dot(normalize(n), l), 0.0, 1.0);
	vec3 col = base * shade;

	// distance in from the board's edge (the spine edge not counted)
	vec2 c = size * 0.5;
	float d = -rbox(px - c, c, radius);
	float dl = px.x, dr = size.x - px.x;
	float de = d;
	if (spine_side > -0.5) {
		float ds = spine_side < 0.5 ? dl : dr;
		de = min(min(px.y, size.y - px.y), spine_side < 0.5 ? dr : dl);
		d = min(d, ds + 40.0);
	}
	// worn, darker edges; a soft sheen across the board
	col *= mix(0.55, 1.0, smoothstep(0.0, 34.0, de));
	col *= 0.92 + 0.14 * (1.0 - UV.y) * (1.0 - UV.x * 0.5);
	// tooled rules
	float g = abs(de - gilt_inset);
	float gl = 1.0 - smoothstep(0.7, 1.6, g);
	float sheen = 0.5 + 0.5 * sin((px.x + px.y) * 0.018 + 1.3);
	vec3 gold = mix(vec3(0.52, 0.36, 0.12), vec3(1.0, 0.85, 0.48), sheen);
	gold *= 0.85 + 0.25 * hash(floor(px * 0.5));   // the gilt worn here and there
	col = mix(col, gold, gl * 0.95);
	float b = abs(de - blind_inset);
	col *= 1.0 - 0.38 * (1.0 - smoothstep(0.4, 1.2, b));
	col += vec3(0.05, 0.035, 0.02) * (1.0 - smoothstep(0.4, 1.4, abs(de - blind_inset - 1.5)));
	// the spine side shades into the fold
	if (spine_side > -0.5) {
		float ds = spine_side < 0.5 ? dl : dr;
		col *= mix(0.45, 1.0, smoothstep(0.0, 26.0, ds));
	}
	float a = clamp(d + 0.5, 0.0, 1.0);
	COLOR = vec4(col, a);
}
