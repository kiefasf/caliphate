// Every man as a small solid piece (Game Design 3.1, 4.8): a house-shaped pentagon standing
// up from the ground, lit from the upper left. The pieces are made in men_view.gd.
// Per vertex:  COLOR.rg = the outward normal of a side (0.5 = none: a top or a shadow),
//              COLOR.b  = what it is painted with (see paint()), COLOR.a = 1 on a top face,
//              UV.x     = its height in metres, UV.y = 1 for the shadow on the ground.
// Per man:     INSTANCE_CUSTOM.x = which way he faces (radians), .y = a number 0..1 fixed for
//              him, .z = his side (0 or 1), .w = how far his colour has faded (running).
shader_type canvas_item;

uniform float lift_k = 0.0;   // world units up the screen per metre of height (0 = straight down; negative when the view is turned round)
uniform vec3 side0 = vec3(0.18, 0.49, 0.23);
uniform vec3 side1 = vec3(0.69, 0.14, 0.35);

// A horse coat, from a number 0..1 that is fixed for each horse: bay, chestnut, dark bay,
// grey, dun, bay again (the commonest).
vec3 coat(float r) {
	if (r < 0.3) return vec3(0.42, 0.25, 0.14);
	if (r < 0.5) return vec3(0.56, 0.31, 0.15);
	if (r < 0.68) return vec3(0.22, 0.14, 0.09);
	if (r < 0.8) return vec3(0.64, 0.60, 0.54);
	return vec3(0.63, 0.50, 0.31);
}

vec3 paint(float m, vec3 side, float r) {
	if (m < 0.1) return side;
	if (m < 0.3) return mix(side, vec3(0.95, 0.92, 0.82), 0.35);   // lighter: archers, rider tops
	if (m < 0.5) return side * 0.55;                                 // dark rim (infantry shields)
	if (m < 0.7) return coat(r);                                     // horse
	if (m < 0.9) return vec3(0.10, 0.07, 0.05);                      // ink (the bow line)
	if (m < 0.95) return vec3(0.96, 0.94, 0.86);                     // pale (a messenger's top)
	return vec3(0.86, 0.68, 0.22);                                   // gold (generals)
}

void vertex() {
	float a = INSTANCE_CUSTOM.x;
	vec2 cs = vec2(cos(a), sin(a));
	mat2 rot = mat2(vec2(cs.x, cs.y), vec2(-cs.y, cs.x));
	vec2 p = rot * VERTEX;
	vec2 n = rot * (COLOR.rg * 2.0 - 1.0);
	float h = UV.x;
	bool top = COLOR.a > 0.5;
	bool shadow = UV.y > 0.5;
	vec3 side = mix(mix(side0, side1, INSTANCE_CUSTOM.z), vec3(0.9, 0.9, 0.85), INSTANCE_CUSTOM.w);
	float r = INSTANCE_CUSTOM.y;
	vec3 col = paint(COLOR.b, side, r) * (COLOR.b < 0.5 ? 0.93 + 0.14 * fract(r * 7.13) : 1.0);
	float alpha = 1.0;
	if (shadow) {
		p += vec2(0.35, 0.22) * h;   // h is the piece's height: the sun is upper left
		col = vec3(0.08, 0.06, 0.03);
		alpha = 0.42;
		h = 0.0;   // it lies on the ground
	} else if (!top) {
		if (lift_k == 0.0 || n.y * sign(lift_k) < 0.02) {
			p = vec2(0.0);   // a side turned away from the camera: not drawn
		}
		col *= 0.46 + 0.2 * clamp(-n.x, -1.0, 1.0) + 0.06 * n.y * sign(lift_k);
	} else {
		col *= 1.15;
	}
	p.y -= h * lift_k;
	VERTEX = p;
	COLOR = vec4(col, alpha);
}

void fragment() {
	COLOR = COLOR;
}
