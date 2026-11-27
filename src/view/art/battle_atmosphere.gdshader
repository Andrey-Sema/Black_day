shader_type canvas_item;
render_mode unshaded;

uniform int mood;
uniform float battle_seconds;
uniform vec2 gate;
uniform vec2 keep;
varying vec2 field_position;

void vertex() {
	field_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

float lantern(vec2 p, vec2 center, float reach) {
	float distance = length((p - center) * vec2(1.0, 1.6));
	return 1.0 - smoothstep(20.0, reach, distance);
}

float hash_cell(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 31.3);
	return fract((p.x + p.y) * p.x);
}

float streaks(vec2 p, vec2 stride, float slant, float extent) {
	p.x += p.y * slant;
	vec2 cell = floor(p / stride);
	vec2 local = fract(p / stride);
	float seed = hash_cell(cell);
	float x = 0.15 + fract(seed * 17.0) * 0.70;
	float y = fract(seed * 9.0);
	return (1.0 - smoothstep(0.004, 0.030, abs(local.x - x)))
		* (1.0 - smoothstep(extent * 0.25, extent, abs(local.y - y))) * step(0.22, seed);
}

void fragment() {
	vec2 p = field_position;
	float t = battle_seconds;
	float ribbon = sin(p.x * .010 + p.y * .023 - t * .68)
		+ .62 * sin(p.x * -.016 + p.y * .011 + t * .44);
	vec4 air = vec4(0.0);
	if (mood == 1) {
		float torch = max(lantern(p, gate + vec2(13.0, -32.0), 288.0),
			lantern(p, keep + vec2(0.0, -42.0), 174.0) * .78);
		torch *= .95 + .05 * sin(t * 9.0) * sin(t * 4.7);
		air = vec4(mix(vec3(.045, .105, .215), vec3(.62, .36, .14), torch),
			mix(.58, .18, torch));
	} else if (mood == 2) {
		float bank = smoothstep(-.75, 1.45, ribbon);
		air = vec4(.63, .70, .69, .17 + bank * .32);
	} else if (mood == 3) {
		float rain = streaks(p + vec2(68.0, -420.0) * t, vec2(57.0, 74.0), .24, .23);
		rain += .48 * streaks(p + vec2(92.0, -550.0) * t, vec2(88.0, 109.0), .26, .18);
		air = mix(vec4(.18, .27, .36, .29), vec4(.71, .83, .91, .58), clamp(rain, 0.0, 1.0));
	} else if (mood == 4) {
		float flake = streaks(p + vec2(-19.0, -44.0) * t, vec2(86.0, 91.0), -.44, .032);
		air = mix(vec4(.54, .69, .86, .29), vec4(.91, .95, 1.0, .69), flake);
	} else if (mood == 5) {
		float drift = streaks((p + vec2(-175.0, -24.0) * t).yx,
			vec2(76.0, 121.0), -.14, .18);
		air = vec4(.72, .66, .46, .026 + drift * .17);
	}
	COLOR = air;
}
