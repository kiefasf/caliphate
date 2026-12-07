// The map symbols as real pieces (Game Design 4.7.2): each box a solid block, each riders'
// circle a solid drum, lit from the upper left; their edges bevelled, their sides in shade
// and darker towards the ground, their signs (X, arrow, dot) cut into the top as grooves
// that catch the light on one wall and fall into shadow on the other; a soft shadow on the
// ground. No ink outline: the light does the work.
//
// battle.gd packs what each corner is into its UV (anything drawn with a UV under 8 is drawn
// as usual, untouched):
//   UV.x = 8 + face + 6 * sign + where across it (0.01 to 0.99)
//          face: 0 box top, 1 box side, 2 drum top, 3 drum side, 4 box shadow, 5 drum shadow
//          sign: 0 none, 1 X (foot), 2 arrow (archers), 3 dot (riders)
//   UV.y = its seed (0-15) + 16 * how it faces on the screen (64 steps round) + 1024 * side
//          + where along it (0.01 to 0.99)
// COLOR: rgb how much paler or darker than its side's colour (1 = as it is), a: how much shows.
shader_type canvas_item;

uniform sampler2D paint_green : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D paint_red : source_color, repeat_enable, filter_linear_mipmap;
uniform bool worn = true;
uniform bool rounded = false;   // the Rounded look: corners and edges smoothed into soft curves
uniform vec3 plain_green : source_color = vec3(0.180, 0.545, 0.227);
uniform vec3 plain_red : source_color = vec3(0.702, 0.125, 0.247);

varying flat int v_piece;
varying flat int v_face;
varying flat int v_sign;
varying flat int v_side;
varying flat float v_seed;
varying flat float v_angle;

const vec3 SUN = vec3(-0.50, -0.62, 0.60);   // from the upper left of the screen, and above
const float BEVEL = 0.075;    // how far in from its edge the bevel runs (of the piece's size)
const float LINE = 0.072;     // half the width of a cut line (bold)
const float CUT = 0.9;        // how deep a cut is against the bevel's height
const float ROUND = 0.26;     // a rounded box's corner radius (as ROUND_R in battle.gd)
const float RBEVEL = 0.21;    // how far in the rounded edge curves over (much wider than the sharp bevel)

void vertex() {
	v_piece = UV.x >= 7.5 ? 1 : 0;
	if (v_piece == 1) {
		int code = int(floor(UV.x)) - 8;
		v_face = code % 6;
		v_sign = code / 6;
		int pack = int(floor(UV.y));
		v_side = pack / 1024;
		v_angle = float((pack / 16) % 64) / 64.0 * 6.2831853;
		v_seed = float(pack % 16);
	}
}

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

// how deep the sign is cut at p (0 none, 1 the full cut)
float cut(vec2 p, int sgn) {
	if (sgn == 1) {
		float d = min(seg(p, vec2(0.22), vec2(0.78)), seg(p, vec2(0.22, 0.78), vec2(0.78, 0.22)));
		return 1.0 - smoothstep(LINE * 0.62, LINE, d);
	}
	if (sgn == 2) {
		float d = seg(p, vec2(0.22, 0.5), vec2(0.78, 0.5));
		d = min(d, seg(p, vec2(0.78, 0.5), vec2(0.612, 0.332)));
		d = min(d, seg(p, vec2(0.78, 0.5), vec2(0.612, 0.668)));
		return 1.0 - smoothstep(LINE * 0.62, LINE, d);
	}
	if (sgn == 3) {
		float d = length(p - vec2(0.5)) - 0.16;
		return 1.0 - smoothstep(-0.035, 0.0, d);
	}
	return 0.0;
}

// how far in from its edge p lies on a box with rounded corners
float round_box(vec2 p) {
	vec2 q = abs(p - vec2(0.5)) - vec2(0.5) + ROUND;
	return -(length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - ROUND);
}

// how far in from its edge p lies on the top (a box, a rounded box or a drum)
float inside(vec2 p, bool round_top) {
	if (round_top) {
		return 0.5 - length(p - vec2(0.5));
	}
	return rounded ? round_box(p) : min(min(p.x, 1.0 - p.x), min(p.y, 1.0 - p.y));
}

// the top's height at p: the bevel rising from its edge, less the cut
float height(vec2 p, bool round_top, int sgn) {
	float e = inside(p, round_top);
	// sharp: a narrow bevel; rounded: the edge curves over as a quarter round, wide and soft
	float b = rounded ? sin(clamp(e / RBEVEL, 0.0, 1.0) * 1.5707963) : smoothstep(0.0, BEVEL, e);
	return b - CUT * cut(p, sgn);
}

vec3 paint(vec2 q) {
	if (!worn) {
		return v_side == 0 ? plain_green : plain_red;
	}
	return v_side == 0 ? texture(paint_green, q).rgb : texture(paint_red, q).rgb;
}

void fragment() {
	if (v_piece == 0) {
		COLOR = texture(TEXTURE, UV) * COLOR;
	} else {
		vec2 p = (fract(UV) - 0.01) / 0.98;
		vec2 off = vec2(fract(v_seed * 0.618 + float(v_side) * 0.31), fract(v_seed * 0.382 + 0.17));
		float a = COLOR.a;
		vec3 tint = COLOR.rgb;
		vec3 L = normalize(SUN);
		if (v_face >= 4) {
			// the shadow on the ground, soft at its edge
			float e = inside(p, v_face == 5);
			COLOR = vec4(0.0, 0.0, 0.0, 0.42 * a * smoothstep(0.0, 0.22, e));
		} else if (v_face == 0 || v_face == 2) {
			// the top: lit by its own slope, so the bevel and the cut show
			bool round_top = v_face == 2;
			float h = height(p, round_top, v_sign);
			float eps = 0.004;
			float hx = height(p + vec2(eps, 0.0), round_top, v_sign);
			float hy = height(p + vec2(0.0, eps), round_top, v_sign);
			float k = 0.14;   // how tall the bevel and the cut are against the piece's size
			vec3 n = normalize(vec3(-(hx - h) / eps * k, -(hy - h) / eps * k, 1.0));
			// the light turned into the piece's own frame (x its front, y along its line)
			float c = cos(v_angle);
			float s = sin(v_angle);
			vec3 Ll = vec3(c * L.x + s * L.y, -s * L.x + c * L.y, L.z);
			vec3 base = paint(p * 0.55 + off);
			// a little of the wear's own roughness in the light
			if (worn) {
				float l0 = dot(base, vec3(0.333));
				float lx = dot(paint(p * 0.55 + off + vec2(0.004, 0.0)), vec3(0.333));
				float ly = dot(paint(p * 0.55 + off + vec2(0.0, 0.004)), vec3(0.333));
				n = normalize(n + vec3(-(lx - l0), -(ly - l0), 0.0) * 1.6);
			}
			float cutd = cut(p, v_sign);
			// the cut: its walls in the paint, its floor filled bold white (as an engraved sign is)
			base = mix(base, base * 0.6, cutd);
			base = mix(base, vec3(0.97, 0.95, 0.90), smoothstep(0.3, 0.7, cutd));
			float diff = max(dot(n, Ll), 0.0);
			vec3 hv = normalize(Ll + vec3(0.0, 0.0, 1.0));
			float spec = pow(max(dot(n, hv), 0.0), 28.0) * 0.28;
			float ao = 1.0 - 0.15 * cutd;
			vec3 col = base * (0.42 + 0.78 * diff) * ao * tint + vec3(spec);
			COLOR = vec4(col, a);
		} else {
			// a side, standing on the ground and facing the camera: in its own shade, darker
			// towards the ground, its top edge catching a little light
			vec3 base = paint(vec2(p.x * 0.6, p.y * 0.5) + off);
			float lit;
			if (v_face == 3) {
				// a drum's side: round, so lit across it as a cylinder is
				float nx = p.x * 2.0 - 1.0;
				vec3 n = vec3(nx, sqrt(max(1.0 - nx * nx, 0.0)), 0.0);
				lit = 0.5 + 0.5 * dot(n, L);
			} else {
				lit = 0.5 + 0.5 * dot(vec3(0.0, 1.0, 0.0), L);
			}
			float ground = mix(0.62, 1.0, smoothstep(0.0, 0.45, p.y));
			float rim = smoothstep(0.86, 1.0, p.y) * 0.10;
			vec3 col = base * (0.30 + 0.55 * lit) * ground * tint + vec3(rim);
			COLOR = vec4(col, a);
		}
	}
}
