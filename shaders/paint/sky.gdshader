// The painted sky (style test, 17 Dec 2026), after the mist and mountain paintings: clear cerulean high up,
// going to pale cream haze at the horizon; white clouds billowing, their sunward tops warm cream, their
// undersides a soft blue-grey (never dark); a warm glow round the sun. The clouds drift and change shape.
shader_type sky;

uniform vec3 top : source_color = vec3(0.30, 0.66, 0.80);       // cerulean high up
uniform vec3 mid : source_color = vec3(0.62, 0.82, 0.86);       // turquoise-pale lower down
uniform vec3 horizon : source_color = vec3(0.90, 0.91, 0.84);   // pale haze at the horizon
uniform vec3 sun_col : source_color = vec3(1.0, 0.86, 0.55);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.97, 0.88);
uniform vec3 cloud_shade : source_color = vec3(0.66, 0.74, 0.78);
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
uniform sampler2D wash : repeat_enable, filter_linear_mipmap;

void sky() {
	vec3 d = EYEDIR;
	float y = d.y;
	vec3 col = mix(horizon, mid, smoothstep(0.0, 0.18, y));
	col = mix(col, top, smoothstep(0.15, 0.7, y));
	float s = max(dot(d, LIGHT0_DIRECTION), 0.0);
	col += sun_col * (pow(s, 5.0) * 0.18 + pow(s, 60.0) * 0.4 + pow(s, 900.0) * 3.0);
	if (y > 0.0) {
		vec2 uv = d.xz / (y + 0.10) * 0.30;
		vec2 drift = vec2(TIME * 0.004, TIME * 0.0012);
		float c = texture(clouds, uv + drift).r;
		float w = texture(wash, uv * 2.3 + 0.3 - drift * 1.7).r;
		// billows: the big shape broken at its edge by smaller puffs moving their own way
		float shape = c * 0.75 + w * 0.25;
		float cover = smoothstep(0.50, 0.60, shape);
		// lit where the cloud thins toward the sun, shaded in its thick middle
		vec2 to_sun = normalize(LIGHT0_DIRECTION.xz + 1e-4) * 0.02;
		float toward = texture(clouds, uv + drift + to_sun).r * 0.75 + w * 0.25;
		float lit = smoothstep(-0.03, 0.04, shape - toward) * 0.6 + smoothstep(0.62, 0.52, shape) * 0.4;
		vec3 cc = mix(cloud_shade, cloud_lit, clamp(lit + s * 0.3, 0.0, 1.0));
		col = mix(col, cc, cover * smoothstep(0.0, 0.10, y) * 0.95);
	} else {
		col = horizon;
	}
	COLOR = col;
}
