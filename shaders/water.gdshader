shader_type canvas_item;
// The river's water (rubberduck's water tile, CC0). Laid by its place on the ground, not
// along the line: a line's texture folds at every bend and showed zig-zag stripes. Two
// layers of the tile at different sizes and turns, drifting slowly downstream (south), so
// the water moves and its square never shows.

uniform float tile = 56.0;   // metres the tile covers (the river is 56 m wide)
varying vec2 world;

void vertex() {
	world = VERTEX;   // the line lies in the field's own frame: metres
}

void fragment() {
	vec2 flow = vec2(0.0, TIME * 0.9);
	vec3 a = texture(TEXTURE, (world - flow) / tile).rgb;
	vec2 q = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * world;
	vec3 b = texture(TEXTURE, (q - flow * 0.6) / (tile * 1.7) + vec2(0.37, 0.61)).rgb;
	COLOR = vec4(mix(a, b, 0.42), COLOR.a);
}
