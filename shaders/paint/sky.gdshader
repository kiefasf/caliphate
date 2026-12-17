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
// the time of day: night 1 at night (the light then is the moon's), dusk 1 when the sun is near the horizon
uniform float night = 0.0;
uniform float dusk = 0.0;

float star_hash(vec2 c) {
	return fract(sin(dot(c, vec2(41.3, 289.1))) * 43758.5453);
}

void sky() {
	vec3 d = EYEDIR;
	float y = d.y;
	// at dusk the haze low down warms to amber and rose; at night the whole sky deepens to blue-black
	vec3 hz = mix(horizon, vec3(1.0, 0.62, 0.36), dusk * 0.8);
	vec3 md = mix(mid, vec3(0.74, 0.66, 0.62), dusk * 0.6);
	vec3 tp = mix(top, vec3(0.20, 0.36, 0.55), dusk * 0.5);
	hz = mix(hz, vec3(0.045, 0.075, 0.13), night);
	md = mix(md, vec3(0.025, 0.045, 0.09), night);
	tp = mix(tp, vec3(0.010, 0.018, 0.045), night);
	vec3 col = mix(hz, md, smoothstep(0.0, 0.18, y));
	col = mix(col, tp, smoothstep(0.15, 0.7, y));
	// stars, where the night is clear
	if (night > 0.0 && y > 0.0) {
		vec2 sc = floor(d.xz / (y + 0.2) * 900.0);
		float st = step(0.9985, star_hash(sc)) * (0.4 + star_hash(sc + 3.0) * 0.6);
		col += vec3(0.85, 0.9, 1.0) * st * night * smoothstep(0.05, 0.4, y);
	}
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
		vec3 cs = mix(mix(cloud_shade, vec3(0.55, 0.45, 0.52), dusk * 0.7), vec3(0.03, 0.05, 0.09), night);
		vec3 cl = mix(mix(cloud_lit, vec3(1.0, 0.70, 0.45), dusk * 0.8), vec3(0.16, 0.20, 0.28), night);
		vec3 cc = mix(cs, cl, clamp(lit + s * 0.3, 0.0, 1.0));
		col = mix(col, cc, cover * smoothstep(0.0, 0.10, y) * 0.95);
	} else {
		col = horizon;
	}
	COLOR = col;
}
