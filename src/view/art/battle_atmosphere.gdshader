shader_type canvas_item;
render_mode unshaded;

uniform int mood;
uniform float battle_seconds;
uniform vec2 gate;
uniform vec2 keep;
uniform vec3 west_gate = vec3(0.0);
// The lit doors of the castle's homes (CourtTown.lamps).
uniform vec2 homes[10];
uniform int home_count = 0;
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

// Smooth value noise and a three-octave sum, turned between octaves: fog banks with no grid.
float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash_cell(i), hash_cell(i + vec2(1.0, 0.0)), f.x),
		mix(hash_cell(i + vec2(0.0, 1.0)), hash_cell(i + vec2(1.0, 1.0)), f.x), f.y);
}

float drifts(vec2 p) {
	mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	float sum = value_noise(p) * 0.55;
	p = turn * p * 2.1 + vec2(13.7, 4.1);
	sum += value_noise(p) * 0.3;
	p = turn * p * 2.1 + vec2(3.3, 17.9);
	return sum + value_noise(p) * 0.15;
}

void fragment() {
	vec2 p = field_position;
	float t = battle_seconds;
	vec4 air = vec4(0.0);
	if (mood == 1) {
		float torch = max(lantern(p, gate + vec2(13.0, -32.0), 288.0),
			lantern(p, keep + vec2(0.0, -42.0), 174.0) * .78);
		if (west_gate.y > 0.0) {
			torch = max(torch, lantern(p, west_gate.xy + vec2(-13.0, -32.0), 288.0));
		}
		if (west_gate.z > 0.0) {
			torch = max(torch, lantern(p, west_gate.xz + vec2(-13.0, -32.0), 288.0));
		}
		for (int i = 0; i < 10; i++) {
			if (i >= home_count) {
				break;
			}
			torch = max(torch, lantern(p, homes[i] + vec2(0.0, 6.0), 104.0) * .82);
		}
		torch *= .95 + .05 * sin(t * 9.0) * sin(t * 4.7);
		air = vec4(mix(vec3(.045, .105, .215), vec3(.62, .36, .14), torch),
			mix(.58, .18, torch));
	} else if (mood == 2) {
		// Banks of fog drift slowly across the field, long and low (the ground recedes), with
		// faster wisps over them; no lattice of round puffs.
		vec2 q = p * vec2(.0019, .0036);
		float banks = drifts(q + vec2(t * .018, t * .005));
		float wisps = drifts(q * 2.6 - vec2(t * .05, -t * .01));
		float bank = smoothstep(.3, .8, banks * .78 + wisps * .32);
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
