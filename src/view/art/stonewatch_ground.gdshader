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
	// Paving and packed earth meet inside the footprint of the gate's stone sill.
	vec2 local = field_position - landmarks.xy;
	float rough = 2.9 * sin(local.x * .052) + 2.15 * sin(local.x * .142 + local.y * .07);
	float inside = 1.0 - smoothstep(-145.0, -38.0, local.x);
	float road_bend = 32.0 * smoothstep(22.0, 387.0, local.x)
		+ 7.0 * (1.0 - smoothstep(-242.0, -38.0, local.x));
	float road = abs(local.y - road_bend);
	float wear = .62 + .23 * sin(local.x * .064 + local.y * .059)
		+ .15 * sin(local.x * .116 - local.y * .139);
	float road_reach = 1.0 - smoothstep(125.0 + 37.0 * wear, 432.0 + 43.0 * wear, abs(local.x));
	float shoulder = (1.0 - smoothstep(21.0 + 8.0 * inside, 37.0 + 17.0 * inside, road + rough))
		* road_reach;
	float causeway = (1.0 - smoothstep(11.0 + 8.0 * inside, 25.0 + 18.0 * inside, road + rough))
		* road_reach * (.71 + .29 * wear);
	float lip = (1.0 - smoothstep(16.0, 29.0, road + .4 * rough))
		* (1.0 - smoothstep(50.0, 109.0, abs(local.x)));
	float lane_center = abs(local.x + 76.0 + 3.4 * sin(local.y * .069));
	float lane = 1.0 - smoothstep(17.0, 46.0, lane_center);
	float wall_limit = 1.0 - smoothstep(extent.y * .5 - 26.0, extent.y * .5 + 5.0, abs(local.y));
	float keep_court = (1.0 - smoothstep(85.0, 157.0, abs(field_position.x - landmarks.z + 27.0)))
		* (1.0 - smoothstep(25.0, 62.0, abs(local.y) + rough));
	vec3 stones = texture(paving, local / vec2(246.0, 106.0)).rgb;
	vec3 stone_tone = stones * vec3(1.12, 1.08, .96);
	stones = mix(stone_tone, ground, .22 * (1.0 - lip));
	ground = mix(ground, ground * vec3(.83, .82, .75),
		max(shoulder * .44, lane * wall_limit * .45));
	float stone_cover = max(max(max(causeway * .84, lip), keep_court * .58),
		lane * wall_limit * (.46 + .10 * wear));
	ground = mix(ground, stones, stone_cover);
	float outside = max(-uv.y, uv.y - 1.0);
	float dusk = smoothstep(-0.015, 0.19, outside);
	ground = mix(ground, vec3(0.105, 0.14, 0.12), dusk);
	// A broad, slow-moving shadow crosses the meadow without changing the shapes of its details.
	float shadow = sin(field_position.x * 0.004 + field_position.y * 0.009 - battle_seconds * 0.19);
	ground *= 1.0 - 0.063 * smoothstep(0.24, 0.93, shadow);
	COLOR = vec4(mix(ground, weather_tint.rgb, weather_tint.a), 1.0);
}
