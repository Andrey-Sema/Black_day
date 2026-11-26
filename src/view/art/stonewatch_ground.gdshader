shader_type canvas_item;
render_mode unshaded;

uniform sampler2D valley : source_color, filter_linear, repeat_disable;
uniform vec3 landmarks;
uniform vec2 extent;
uniform sampler2D paving : source_color, filter_linear, repeat_enable;
uniform float battle_seconds;
uniform vec4 weather_tint = vec4(0.0);
varying vec2 field_position;

void vertex() {
	field_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	// The road passes through the gate. Only the outer woodland repeats on the eastern approach.
	vec2 uv = (field_position - landmarks.xy) / (extent + vec2(380.0, 300.0)) + vec2(0.275, 0.50);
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
	float yard = (1.0 - smoothstep(130.0, 185.0, abs(field_position.x-landmarks.z))) *
		(1.0 - smoothstep(47.0, 88.0, abs(local.y) + irregular));
	float margin = 1.0 - smoothstep(extent.y*.5-12.0, extent.y*.5+7.0, abs(local.y));
	vec3 stones = texture(paving, field_position/vec2(100.0,70.0)).rgb;
	ground = mix(ground, stones * vec3(.86,.80,.62), max(yard*.8, lane*margin*.72));
	float outside = max(-uv.y, uv.y - 1.0);
	float dusk = smoothstep(-0.015, 0.19, outside);
	ground = mix(ground, vec3(0.105, 0.14, 0.12), dusk);
	// A broad, slow-moving shadow crosses the meadow without changing the shapes of its details.
	float shadow = sin(field_position.x * 0.004 + field_position.y * 0.009 - battle_seconds * 0.19);
	ground *= 1.0 - 0.063 * smoothstep(0.24, 0.93, shadow);
	COLOR = vec4(mix(ground, weather_tint.rgb, weather_tint.a), 1.0);
}
