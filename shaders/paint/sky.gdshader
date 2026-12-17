// The painted sky (style test, 18 Dec 2026): a wash from warm horizon to cool height, a soft glow round the
// sun, and clouds as loose washes lit gold on the sun's side.
shader_type sky;

uniform vec3 top : source_color = vec3(0.07, 0.17, 0.22);
uniform vec3 horizon : source_color = vec3(0.56, 0.60, 0.58);
uniform vec3 sun_col : source_color = vec3(0.90, 0.72, 0.24);
uniform vec3 cloud_lit : source_color = vec3(0.80, 0.66, 0.44);
uniform vec3 cloud_shade : source_color = vec3(0.11, 0.20, 0.24);
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
uniform sampler2D wash : repeat_enable, filter_linear_mipmap;

void sky() {
	vec3 d = EYEDIR;
	float y = d.y;
	vec3 col = mix(horizon, top, smoothstep(-0.02, 0.55, y));
	float s = max(dot(d, LIGHT0_DIRECTION), 0.0);
	col += sun_col * (pow(s, 6.0) * 0.14 + pow(s, 60.0) * 0.45 + pow(s, 900.0) * 3.0);
	if (y > 0.0) {
		vec2 uv = d.xz / (y + 0.12) * 0.35 + vec2(TIME * 0.0015, 0.0);
		float c = texture(clouds, uv).r;
		float w = texture(wash, uv * 0.6 + 0.3).r;
		float cover = smoothstep(0.30, 0.62, c + (w - 0.5) * 0.35);
		float lit = smoothstep(0.0, 1.0, s * 1.3 + (c - 0.5));
		vec3 cc = mix(cloud_shade, cloud_lit, lit);
		col = mix(col, cc, cover * smoothstep(0.0, 0.12, y) * 0.95);
	} else {
		col = horizon * 0.95;
	}
	COLOR = col;
}
