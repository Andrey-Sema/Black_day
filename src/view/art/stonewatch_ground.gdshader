shader_type canvas_item;
render_mode unshaded;

uniform sampler2D valley : source_color, filter_linear, repeat_disable;
uniform vec3 landmarks;
uniform vec2 extent;
uniform sampler2D paving : source_color, filter_linear, repeat_enable;
uniform float battle_seconds;
uniform sampler2D water : source_color, filter_linear, repeat_enable;
uniform vec4 terrain_shape;
varying vec2 field_position;

void vertex() {
	field_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

vec3 paint_front(vec3 ground, vec2 p, float gate_y, float roughness) {
	int kind = int(terrain_shape.x);
	float edge = -100.0;
	float shallows = 0.0;
	if (kind == 1) {
		edge = terrain_shape.z - abs(p.x - terrain_shape.y);
		shallows = 1.0 - smoothstep(terrain_shape.w - 7.0, terrain_shape.w + 5.0, abs(p.y - gate_y));
	} else if (kind == 2) {
		edge = min(p.x - terrain_shape.y, p.y - terrain_shape.z);
	} else if (kind == 3) {
		float slope = min(p.x - terrain_shape.y, abs(p.y - terrain_shape.z) - terrain_shape.w);
		vec3 shelves = texture(paving, p / vec2(183.0, 115.0)).rgb;
		return mix(ground, shelves * vec3(.66, .61, .55), smoothstep(-12.0, 21.0, slope + roughness) * .83);
	} else {
		return ground;
	}

	float bankside = kind == 1 ? p.y : p.x;
	float wander = sin(bankside * .018) * 8.0 + sin(bankside * .048) * 4.0;
	float bank = edge + roughness + wander;
	// Weathered shoals soften the painted edge while the ford stays aligned to the route.
	bank = mix(bank, edge, shallows * .75);
	vec3 gravel = texture(paving, p / vec2(112.0, 78.0)).rgb;
	ground = mix(ground, gravel * vec3(.68, .61, .43), smoothstep(-17.0, 0.0, bank) * .66);
	vec2 flow = kind == 1 ? vec2(.018, -.085) : vec2(-.041, .031);
	vec2 uv = p / vec2(252.0, 166.0);
	vec3 current = texture(water, uv + battle_seconds * flow).rgb;
	current = mix(current, texture(water, uv * .74 - battle_seconds * flow * .39).rgb, .29);
	vec3 channel = current * vec3(.59, .86, .91) + vec3(.015, .075, .064);
	vec3 ford = gravel * vec3(.55, .60, .53) + vec3(.07, .09, .077);
	float crest = sin(bank * .54 - battle_seconds * 2.6 + sin(p.x * .091 + p.y * .076));
	float foam = smoothstep(.74, .98, crest) * (1.0 - smoothstep(2.0, 17.0, abs(bank - 4.0)));
	channel = mix(channel, vec3(.69, .79, .68), foam * .37);
	return mix(ground, mix(channel, ford, shallows), smoothstep(-2.0, 5.0, bank));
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
	ground = paint_front(ground, field_position, landmarks.y, irregular);
	float outside = max(-uv.y, uv.y - 1.0);
	float dusk = smoothstep(-0.015, 0.19, outside);
	ground = mix(ground, vec3(0.105, 0.14, 0.12), dusk);
	// A broad, slow-moving shadow crosses the meadow without changing the shapes of its details.
	float shadow = sin(field_position.x * 0.004 + field_position.y * 0.009 - battle_seconds * 0.19);
	ground *= 1.0 - 0.063 * smoothstep(0.24, 0.93, shadow);
	COLOR = vec4(ground, 1.0);
}
