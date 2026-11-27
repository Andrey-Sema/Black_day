shader_type canvas_item;
render_mode unshaded;

uniform sampler2D valley : source_color, filter_linear, repeat_disable;
uniform vec3 landmarks;
uniform vec2 extent;
uniform sampler2D paving : source_color, filter_linear, repeat_enable;
uniform float battle_seconds;
uniform vec4 weather_tint = vec4(0.0);
varying vec2 field_position;

// Smooth value noise in 0..1: breaks straight edges and mirror symmetry.
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	field_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	// The road passes through the gate. Only the outer woodland repeats on the eastern approach.
	vec2 uv = (field_position - landmarks.xy) / (extent + vec2(380.0, 300.0)) + vec2(0.275, 0.50);
	// Past the painted valley the picture is mirrored. A plain mirror doubled every copse at
	// the seam into symmetric blots; a warp that grows from the seam outwards keeps the seam
	// continuous and makes the reflected woodland a different wood.
	float beyond = max(max(-uv.x, uv.x - 1.0), max(-uv.y, uv.y - 1.0));
	vec2 warp = vec2(noise(field_position * 0.0019), noise(field_position * 0.0019 + 41.7)) - 0.5;
	uv += warp * 0.16 * smoothstep(0.0, 0.3, beyond);
	float across = 1.0 - abs(mod(uv.x, 2.0) - 1.0);
	vec2 sample_uv = vec2(across, 1.0 - abs(mod(uv.y, 2.0) - 1.0));
	float headland = smoothstep(0.67, 0.96, across) * (1.0 - smoothstep(0.05, 0.30, uv.y));
	float boughs = smoothstep(0.69, 0.94, uv.y);
	float gust = sin(2.8 * battle_seconds + across * 31.0 + uv.y * 23.0)
		+ 0.41 * sin(4.3 * battle_seconds + uv.y * 56.0);
	sample_uv.x += 0.0008 * gust * max(headland, boughs);
	vec3 ground = texture(valley, sample_uv).rgb;
	// A worn service road links tower foundations to the gate and the inner court.
	vec2 local = field_position - landmarks.xy;
	float irregular = 3.0 * sin(field_position.y * .047) + 2.4 * sin(field_position.x * .071);
	float lane = 1.0 - smoothstep(15.0, 31.0, abs(local.x + 98.0) + irregular);
	float ragged = noise(field_position * 0.021) * 0.24 + noise(field_position * 0.067) * 0.09;
	lane *= 0.55 + 0.45 * noise(field_position * 0.013);
	// The keep stands on a small cobbled apron ringed by trodden earth, with a ragged edge
	// (it was a rectangle of paving that read as a dark tile under the keep).
	vec2 court = vec2((field_position.x - landmarks.z + 30.0) / 175.0, local.y / 96.0);
	float worn = length(court) + ragged;
	float trodden = 1.0 - smoothstep(0.62, 1.02, worn);
	float cobbles = 1.0 - smoothstep(0.30, 0.55, worn + 0.6 * abs(court.y));
	float margin = 1.0 - smoothstep(extent.y*.5-12.0, extent.y*.5+7.0, abs(local.y));
	vec3 stones = texture(paving, field_position/vec2(100.0,70.0)).rgb;
	vec3 earth = vec3(0.60, 0.50, 0.33) * (0.86 + 0.28 * noise(field_position * 0.09));
	ground = mix(ground, mix(ground, earth, 0.75), trodden * 0.7);
	ground = mix(ground, stones * vec3(.92,.86,.70), max(cobbles * .62, lane * margin * .5));
	float outside = max(-uv.y, uv.y - 1.0);
	float dusk = smoothstep(-0.015, 0.19, outside);
	ground = mix(ground, vec3(0.105, 0.14, 0.12), dusk);
	// A broad, slow-moving shadow crosses the meadow without changing the shapes of its details.
	float shadow = sin(field_position.x * 0.004 + field_position.y * 0.009 - battle_seconds * 0.19);
	ground *= 1.0 - 0.063 * smoothstep(0.24, 0.93, shadow);
	COLOR = vec4(mix(ground, weather_tint.rgb, weather_tint.a), 1.0);
}
