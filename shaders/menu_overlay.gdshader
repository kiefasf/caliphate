shader_type canvas_item;
// Over the main menu's film: shade on the left so the menu reads, a soft vignette, a little
// fall-off at the bottom, and fine moving film grain.

uniform vec2 res = vec2(1600.0, 900.0);
uniform float deep = 0.0;   // 1 while a page is open: the menu's side darker and wider

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	// the menu's side; lighter low down, where the candle burns
	float left = smoothstep(0.58 + 0.17 * deep, 0.0, uv.x) * (1.0 - smoothstep(0.5 + 0.2 * deep, 0.75 + 0.2 * deep, uv.y) * 0.55);
	float bottom = smoothstep(0.62, 1.0, uv.y) * 0.45;
	vec2 c = (uv - 0.5) * vec2(1.0, 1.2);
	float vig = smoothstep(0.38, 0.95, length(c));
	float a = clamp(left * (0.78 + 0.14 * deep) + vig * 0.62 + bottom, 0.0, 0.93);
	float g = hash(floor(uv * res) + floor(TIME * 24.0) * 7.31) - 0.5;
	vec3 shade = vec3(0.025, 0.014, 0.006);
	// grain shows a little everywhere, also where there is no shade
	COLOR = vec4(shade + g * 0.06, a + abs(g) * 0.05);
}
