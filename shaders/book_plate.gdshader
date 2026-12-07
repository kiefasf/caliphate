shader_type canvas_item;
// A picture pasted into the guidebook: the game's colours kept, warmed toward the paper and
// faded a little, as an old coloured plate.

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float l = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	vec3 sep = vec3(l) * vec3(1.08, 0.95, 0.74);
	vec3 col = mix(c.rgb, sep, 0.32);
	col = mix(col, vec3(0.93, 0.87, 0.74), 0.1);
	vec2 e = min(UV, 1.0 - UV);
	col *= 0.86 + 0.14 * smoothstep(0.0, 0.06, min(e.x, e.y));
	COLOR = vec4(col, c.a);
}
