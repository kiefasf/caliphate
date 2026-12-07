shader_type canvas_item;
// A page of the guidebook (Game Design 13.1): well-kept parchment (Meshy "Stained old
// parchment", CC0), lighter at its heart, browned and a little rough at its edges, shaded
// deep into the spine.

uniform sampler2D paper : source_color, repeat_enable, filter_linear_mipmap;
uniform vec2 size = vec2(600.0, 830.0);
uniform float spine_right = 0.0;   // 1: the spine is at the right edge (a left page)
uniform vec2 offset = vec2(0.0);   // each page cut from its own part of the sheet
uniform float tile = 760.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 px = UV * size;
	vec3 t = texture(paper, (px + offset) / tile).rgb;
	// lighter and creamier than the sheet, keeping its stains faintly
	vec3 cream = vec3(0.945, 0.895, 0.78);
	vec3 col = mix(cream, t * 1.12, 0.42);
	float spine = spine_right > 0.5 ? size.x - px.x : px.x;
	float outer = spine_right > 0.5 ? px.x : size.x - px.x;
	float edge = min(min(px.y, size.y - px.y), outer);
	float rough = noise(px * 0.08) * 7.0 + noise(px * 0.5) * 2.0;
	// browned edges, a little uneven
	col *= mix(vec3(0.70, 0.58, 0.42), vec3(1.0), smoothstep(0.0, 46.0, edge + rough - 3.0));
	col *= 1.0 - 0.12 * (1.0 - smoothstep(0.0, 4.0, edge + rough * 0.4 - 1.0));
	// into the spine: the page curves down into shade
	float s = smoothstep(0.0, 90.0, spine);
	col *= mix(0.58, 1.0, sqrt(s));
	col += vec3(0.04, 0.03, 0.015) * smoothstep(80.0, 160.0, spine) * (1.0 - smoothstep(160.0, 300.0, spine));
	COLOR = vec4(col, 1.0);
}
