// Draws the land's height into a texture once (style test, 17 Dec 2026): each texel the height at its centre,
// as a half-float plus what the half-float left over, so the two summed give the height exactly.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

#define BAKING
#include "res://shaders/paint/land.gdshaderinc"

uniform vec4 rect;   // x, z of the corner, size in m
uniform float texels = 4096.0;

void fragment() {
	// (where this texel is in the whole texture, so the land can be drawn a strip at a time)
	vec2 p = rect.xy + FRAGCOORD.xy / texels * rect.z;
	float h = land_height_raw(p);
	float r = unpackHalf2x16(packHalf2x16(vec2(h, 0.0))).x;
	COLOR = vec4(r, h - r, 0.0, 1.0);
}
