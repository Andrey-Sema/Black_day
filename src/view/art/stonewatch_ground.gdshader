shader_type canvas_item;
render_mode unshaded;

uniform sampler2D valley : source_color, filter_linear, repeat_disable;
uniform vec3 landmarks;
uniform vec2 extent;
uniform sampler2D paving : source_color, filter_linear, repeat_enable;
uniform sampler2D grass : source_color, filter_linear, repeat_enable;
uniform sampler2D track : source_color, filter_linear, repeat_enable;
uniform sampler2D scree : source_color, filter_linear, repeat_enable;
uniform float battle_seconds;
uniform sampler2D water : source_color, filter_linear, repeat_enable;
uniform vec4 terrain_shape;
uniform bool valley_yards = false;
uniform vec4 court_paving[8];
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
		vec2 stone_uv = p / vec2(479.0, 358.0);
		vec3 dominant = texture(scree, stone_uv).rgb;
		vec3 speckle = texture(scree, stone_uv * 1.76 + vec2(.34, .62)).rgb;
		vec3 shelves = mix(dominant, speckle, .26) * vec3(.81, .80, .73);
		float shoulder = slope + roughness * 2.4 + 9.0 * sin(p.x * .013 + p.y * .009);
		return mix(ground, shelves, smoothstep(-21.0, 34.0, shoulder) * .89);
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
	float shoreline = 1.0 - smoothstep(3.0, 29.0, bank);
	channel = mix(channel, gravel * vec3(.57, .75, .68), shoreline * .35);
	vec3 ford = gravel * vec3(.55, .60, .53) + vec3(.07, .09, .077);
	float crest = sin(bank * .54 - battle_seconds * 2.6 + sin(p.x * .091 + p.y * .076));
	float foam = smoothstep(.74, .98, crest) * (1.0 - smoothstep(2.0, 17.0, abs(bank - 4.0)));
	channel = mix(channel, vec3(.69, .79, .68), foam * .37);
	return mix(ground, mix(channel, ford, shallows), smoothstep(-2.0, 5.0, bank));
}

float farm_track(vec2 p, float start, float span, float rise, float width, float roughness) {
	float distance = (p.x - start) / span;
	float curve = pow(clamp(distance, 0.0, 1.0), 1.26);
	float bank = abs(p.y - rise * curve - 6.0 * sin(distance * 8.0));
	float fade = smoothstep(-0.09, 0.06, distance) * (1.0 - smoothstep(.84, 1.08, distance));
	return (1.0 - smoothstep(width * .42, width, bank + roughness)) * fade;
}

float verge_lane(vec2 p, vec2 from, vec2 to, float bend, float roughness) {
	float along = (p.y - from.y) / (to.y - from.y);
	float t = clamp(along, 0.0, 1.0);
	float center = mix(from.x, to.x, t) + bend * sin(t * 3.14159);
	center += 4.0 * sin(p.y * .063);
	float across = abs(p.x - center + roughness);
	float shoulder = 1.0 - smoothstep(5.0, 18.0, across);
	float ruts = 1.0 - smoothstep(1.8, 5.2, abs(across - 7.0));
	float ends = smoothstep(-.07, .07, along) * (1.0 - smoothstep(.92, 1.04, along));
	return (shoulder * .48 + ruts * .24) * ends;
}

float yard_wear(vec2 p, vec2 center, vec2 span, float roughness) {
	float edge = length((p - center + vec2(roughness * 2.0, roughness)) / span);
	return (1.0 - smoothstep(.28, 1.0, edge)) * .55;
}

vec3 paint_meadow(vec3 ground, vec2 p, vec2 local, float roughness) {
	// Smaller layers break up the large illustration at troop zoom.
	float relief = sin(p.x * .006 - p.y * .016) * .58 + sin(p.x * .019 + p.y * .014) * .42;
	float edge = smoothstep(22.0, 78.0, abs(local.y));
	float meadow = smoothstep(-.45, .72, relief) * edge;
	float gust = .0028 * sin(battle_seconds * 1.8 + p.x * .022 + p.y * .019);
	vec3 blades = texture(grass, p / vec2(237.0, 184.0) + vec2(gust, 0.0)).rgb;
	ground *= mix(vec3(.98, .995, .96), vec3(.83, .94, .89), meadow);
	ground = mix(ground, blades * vec3(.92, .99, .84), .10 + meadow * .21);

	float flank = min(extent.y * .5, 570.0);
	float north = farm_track(local, 280.0, 506.0, -flank * .61, 24.0, roughness);
	float south = farm_track(local, 596.0, 820.0, flank * .66, 21.0, roughness);
	float garden = farm_track(vec2(-local.x, local.y), 122.0, 346.0, flank * .64, 18.0, roughness);
	float yards = 0.0;
	if (valley_yards && local.x > 470.0 && local.x < 1235.0) {
		if (local.y < -flank * .56) {
			float approach = verge_lane(local, vec2(779.0, -flank * .60),
				vec2(607.0, -flank - 19.0), 151.0, roughness);
			float apron = yard_wear(local, vec2(603.0, -flank - 15.0), vec2(113.0, 45.0), roughness);
			yards = max(approach, apron);
		} else if (local.y > flank * .20) {
			float approach = verge_lane(local, vec2(960.0, flank * .23),
				vec2(1037.0, flank + 97.0), -110.0, roughness);
			float apron = yard_wear(local, vec2(1037.0, flank + 94.0), vec2(126.0, 56.0), roughness);
			yards = max(approach, apron);
		}
	}
	// Rutted shortcuts join the gate road and fade into harvested ground.
	vec3 dirt = texture(track, p / vec2(178.0, 124.0)).rgb * vec3(1.13, 1.05, .88);
	return mix(ground, dirt, max(max(north, south) * .84, max(garden * .69, yards)));
}

float court_edge(vec2 local, int first, int last) {
	float edge = 9999.0;
	for (int i = first; i < last; i++) {
		vec2 limit = abs(local - court_paving[i].xy) - court_paving[i].zw;
		edge = min(edge, max(limit.x, limit.y));
	}
	return edge;
}

vec3 paint_court(vec3 ground, vec2 p, float roughness) {
	vec2 local = p - vec2(landmarks.z, landmarks.y);
	// Leave the rest of the battlefield on the cheaper meadow material.
	if (local.x < -258.0 || local.x > 710.0 || local.y < -238.0 || local.y > 282.0) {
		return ground;
	}
	float grit = noise(p * .041);
	float yards = court_edge(local, 0, 2) + roughness * 1.7 + (grit - .5) * 14.0;
	float lanes = court_edge(local, 2, 4) + roughness * .71;
	float walks = court_edge(local, 4, 8) + roughness;
	float apron = 1.0 - smoothstep(-8.0, 19.0, yards);
	float paved = 1.0 - smoothstep(-5.0, 10.0, lanes);
	float path = 1.0 - smoothstep(-3.0, 8.0, walks);
	float exposed = smoothstep(.25, .69, noise(p * .027));
	vec3 dust = texture(track, p / vec2(181.0, 116.0)).rgb * vec3(1.09, 1.025, .91);
	ground = mix(ground, dust, max(apron * (.43 + .18 * grit), path * .47));
	vec3 laid = texture(paving, p / vec2(249.0, 111.0)).rgb * vec3(1.04, 1.025, .92);
	float patches = apron * (1.0 - smoothstep(-21.0, 1.0, yards)) * (.23 + .35 * exposed);
	return mix(ground, laid, max(patches, paved * (.84 - exposed * .21)));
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
	// Paving and packed earth meet inside the footprint of the gate's stone sill.
	vec2 local = field_position - landmarks.xy;
	float rough = 2.9 * sin(local.x * .052) + 2.15 * sin(local.x * .142 + local.y * .07);
	ground = paint_meadow(ground, field_position, local, rough);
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
	ground = paint_court(ground, field_position, rough);
	ground = paint_front(ground, field_position, landmarks.y, rough);
	float outside = max(-uv.y, uv.y - 1.0);
	float dusk = smoothstep(-0.015, 0.19, outside);
	ground = mix(ground, vec3(0.105, 0.14, 0.12), dusk);
	// A broad, slow-moving shadow crosses the meadow without changing the shapes of its details.
	float shadow = sin(field_position.x * 0.004 + field_position.y * 0.009 - battle_seconds * 0.19);
	ground *= 1.0 - 0.063 * smoothstep(0.24, 0.93, shadow);
	COLOR = vec4(ground, 1.0);
}
