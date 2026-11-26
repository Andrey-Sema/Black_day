shader_type canvas_item;
render_mode unshaded;

uniform sampler2D meadow : source_color, filter_linear, repeat_enable;
uniform sampler2D track : source_color, filter_linear, repeat_enable;
uniform sampler2D limestone : source_color, filter_linear, repeat_enable;
uniform vec4 field;
uniform vec3 landmarks;
varying vec2 battlefield_pos;

void vertex() {
	battlefield_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

vec2 mirror_repeat(vec2 p) {
	return abs(mod(p, 2.0) - 1.0);
}

float rough_edge(vec2 p) {
	return sin(p.x * 0.053 + p.y * 0.034) * 3.0
		+ sin(p.x * 0.097 - p.y * 0.079) * 2.0
		+ sin(p.x * 0.217 + p.y * 0.133) * 1.5;
}

void fragment() {
	vec2 p = battlefield_pos;
	float defense_x = landmarks.x;
	float gate_y = landmarks.y;
	float keep_x = landmarks.z;
	vec2 turf_uv = p / vec2(470.0, 326.0);
	vec3 grass = texture(meadow, mirror_repeat(turf_uv)).rgb;
	vec3 scattered = texture(meadow, mirror_repeat(p / vec2(331.0, 218.0) + vec2(0.47, 0.18))).rgb;
	float patches = 0.29 + 0.13 * sin(p.x * 0.005 + p.y * 0.011);
	grass = mix(grass, scattered, patches);
	vec3 dirt = texture(track, mirror_repeat(p / vec2(270.0, 159.0))).rgb;

	float terrain = 0.95 + 0.13 * sin(p.x * 0.006 + cos(p.y * 0.024))
		+ 0.06 * sin(p.x * 0.014 - p.y * 0.023);
	vec3 ground = grass * terrain;
	float route_offset = sin((p.x - defense_x) * 0.007) * 23.0
		* smoothstep(50.0, 210.0, abs(p.x - defense_x));
	float road = abs(p.y - gate_y - route_offset) + rough_edge(p);
	float road_width = 13.0 + 8.0 * smoothstep(-60.0, 240.0, p.x - defense_x);
	float main_track = (1.0 - smoothstep(road_width, road_width + 16.0, road))
		* smoothstep(keep_x - 120.0, keep_x - 25.0, p.x);
	float courtyard_track = (1.0 - smoothstep(11.0, 23.0, abs(p.y - field.y - 31.0) + rough_edge(p)))
		* smoothstep(keep_x - 190.0, keep_x - 90.0, p.x)
		* (1.0 - smoothstep(defense_x - 136.0, defense_x - 46.0, p.x));
	ground = mix(ground, dirt * vec3(1.04, 1.00, 0.92), max(main_track, courtyard_track) * 0.94);

	vec2 court = abs(p - vec2(keep_x - 90.0, gate_y + 19.0));
	float paving = (1.0 - smoothstep(109.0, 147.0, court.x + rough_edge(p)))
		* (1.0 - smoothstep(44.0, 69.0, court.y + rough_edge(p)));
	vec3 flagstone = texture(limestone, mirror_repeat(p / vec2(116.0, 76.0))).rgb;
	ground = mix(ground, flagstone * vec3(0.69, 0.68, 0.59), paving * 0.82);

	float outside = max(max(field.y - p.y, p.y - field.w), max(field.x - p.x, p.x - field.z));
	float fringe = smoothstep(0.0, 88.0, outside);
	vec3 verge = mix(vec3(0.074, 0.116, 0.061), grass * terrain, 0.39);
	ground = mix(ground, verge, fringe);
	float edge = 1.0 - smoothstep(0.0, 5.0, abs(max(field.y - p.y, p.y - field.w)));
	ground *= 1.0 - 0.13 * edge;
	COLOR = vec4(ground, 1.0);
}
