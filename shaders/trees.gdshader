shader_type canvas_item;
// What stands on the land: the woods' oaks (assets/trees/oaks.png, 10 x 4) and the scrub,
// tufts and stones (assets/scatter/props.png, 12 x 7). Each instance picks its picture from
// the sheet by its custom value. The pictures' bright green is toned to the grey-green and
// straw of a dry Syrian summer. When the camera is tilted the land is squashed top to bottom
// but what stands on it is not: "stand" (set by ground.gd) stretches it back up from its foot.

uniform vec2 grid = vec2(10.0, 4.0);
uniform float base = 2.35;   // where the picture meets the ground, in the mesh (ground.gd)
uniform float stand = 1.0;
uniform float turned = 0.0;   // 1 in the friend's view, turned round: each picture turned back upright about its foot
uniform float dry = 0.35;    // how much of the green is taken out
varying vec4 tint;   // the instance's own shade (in the fragment COLOR already holds the picture: using it would square it)

void vertex() {
	float i = INSTANCE_CUSTOM.x;
	UV = (vec2(mod(i, grid.x), floor(i / grid.x)) + UV) / grid;
	if (turned > 0.5) {
		VERTEX = vec2(-VERTEX.x, 2.0 * base - VERTEX.y);
	}
	VERTEX.y = base + (VERTEX.y - base) * stand;
	tint = COLOR;
}

void fragment() {
	vec4 t = texture(TEXTURE, UV);
	vec3 c = mix(t.rgb, vec3(dot(t.rgb, vec3(0.3, 0.59, 0.11))), dry) * vec3(1.12, 1.08, 0.82);
	COLOR = vec4(c * tint.rgb, t.a * tint.a);
}
