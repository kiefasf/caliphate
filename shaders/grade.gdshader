shader_type canvas_item;
// The light over the whole field, on top of the land and the armies but under the
// interface: a warm Levant afternoon, a little richer colour, haze towards the far side of
// the field (the top of the screen, in the tilted camera), and the corners darkened.

uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
uniform float haze = 0.05;  // 0 straight down: no far side

void fragment() {
	vec3 c = texture(screen, SCREEN_UV).rgb;
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(vec3(l), c, 1.08);                    // a little richer
	c = (c - 0.5) * 1.06 + 0.5;                  // a little more contrast
	c *= vec3(1.02, 1.0, 0.95);                  // warm sun
	vec3 sky = vec3(0.86, 0.84, 0.76);
	c = mix(c, sky, haze * pow(1.0 - SCREEN_UV.y, 2.2));   // far off, paler
	vec2 d = (SCREEN_UV - 0.5) * vec2(1.0, 0.85);
	c *= mix(0.84, 1.0, smoothstep(0.8, 0.35, length(d)));  // darker corners
	COLOR = vec4(c, 1.0);
}
