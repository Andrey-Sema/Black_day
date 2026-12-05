shader_type canvas_item;
render_mode unshaded;

uniform sampler2D valley : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 landmarks;
uniform vec2 extent;
uniform sampler2D paving : source_color, filter_linear, repeat_enable;
uniform sampler2D grass : source_color, filter_linear, repeat_enable;
uniform sampler2D track : source_color, filter_linear, repeat_enable;
uniform sampler2D scree : source_color, filter_linear, repeat_enable;
uniform float battle_seconds;
uniform sampler2D water : source_color, filter_linear, repeat_enable;
uniform vec4 terrain_shape;
// The fortress layout's ground: (1 river / 2 hill, near x, far x, causeway half) projected.
uniform vec4 moat = vec4(0.0);
// Crags past the field on a mountain pass (the crags woods tile).
uniform sampler2D rocks : source_color, filter_linear_mipmap, repeat_enable;
uniform bool valley_yards = false;
uniform vec4 court_paving[8];
// Actual rear/front gate centerlines in projected ground px. Equal x values disable them.
uniform vec2 ring_road_x = vec2(0.0);
uniform vec4 ring_road_y = vec4(0.0);
// The countryside around the field (Countryside): seamless crop tiles in a 3 x 3 atlas
// (CountrysideLayout.CROPS order), mapped by ground coordinates so rows recede with the camera.
uniform sampler2D crops : source_color, filter_linear_mipmap, repeat_enable;
// A seamless tile of woodland (or crags) seen from the battle camera, 384 x 256 screen px.
uniform sampler2D forest : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 field_rect = vec4(0.0, 0.0, 4096.0, 1098.0);
// Crop parcels: ground centre and half size; angle, crop, edge wear and cover.
uniform vec4 parcels[56];
uniform vec4 parcel_kinds[56];
uniform int parcel_count = 0;
// Where the woods begin past each edge (projected px): north, south, west, east depth.
uniform vec4 forest_depth = vec4(380.0, 340.0, 520.0, 700.0);
uniform float forest_wave = 70.0;
// Tint of the pasture outside the field (season) and a ground cover over everything (ash,
// marsh, snow): crop index (-1 none) and share.
uniform vec3 outskirts_tint = vec3(1.0);
uniform vec2 ground_cover = vec2(-1.0, 0.0);
// A brook north of the field ending in a pond: (on, x, pond depth past the edge, width).
uniform vec4 brook = vec4(0.0);
const float DEPTH = 0.66;
const vec3 PASTURE_MEAN = vec3(0.39, 0.47, 0.22);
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

// Fractal noise: five octaves, each turned and shifted so no grid or blob shape shows.
float fbm(vec2 p) {
	float sum = 0.0;
	float weight = 0.5;
	mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 5; i++) {
		sum += weight * noise(p);
		p = turn * p * 2.03 + vec2(17.1, 9.3);
		weight *= 0.5;
	}
	return sum / 0.97;
}

// Rolling ground lit from the north-west, as every bake: spurs, hollows and gullies. Returns
// how much brighter (positive) or darker a point is than flat ground, about -0.05..0.05.
float rolling_light(vec2 p) {
	vec2 q = p * vec2(0.0042, 0.0068);
	float here = noise(q) * 0.7 + noise(q * 2.1 + 5.3) * 0.3;
	vec2 dq = vec2(0.035, 0.0);
	float east = noise(q + dq) * 0.7 + noise((q + dq) * 2.1 + 5.3) * 0.3 - here;
	float south = noise(q + dq.yx) * 0.7 + noise((q + dq.yx) * 2.1 + 5.3) * 0.3 - here;
	return -east * 0.55 - south * 0.45;
}

// How much snow, ash or water of the ground cover lies at a point (0..1): a thin dusting
// everywhere, drifts with ragged edges and a fine broken grain; thicker past the field.
float cover_lie(vec2 p, float share, float past) {
	float drifts = fbm(p * 0.0035);
	float grain = noise(p * 0.11) * 0.55 + noise(p * 0.31) * 0.45;
	float thick = smoothstep(0.42, 0.6, drifts + (grain - 0.5) * 0.16);
	float dust = smoothstep(0.25, 0.75, grain) * 0.4 + 0.15;
	float amount = max(thick, dust) * share;
	return clamp(mix(amount, max(amount, smoothstep(0.3, 0.5, drifts + grain * 0.1)),
		past), 0.0, 1.0);
}

vec3 crop(int kind, vec2 uv) {
	vec2 cell = vec2(float(kind % 3), float(kind / 3));
	// Keep the filter's footprint inside the cell: at a coarse mip it would reach the next crop.
	float margin = 0.6 * max(length(dFdx(uv)), length(dFdy(uv))) + 0.003;
	vec2 inside = clamp(fract(uv), margin, 1.0 - margin);
	return textureGrad(crops, (cell + inside) / 3.0, dFdx(uv) / 3.0, dFdy(uv) / 3.0).rgb;
}

void vertex() {
	field_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

// How far past the field's edge a point lies (projected px; negative inside).
float beyond_field(vec2 p) {
	vec2 low = field_rect.xy - p;
	vec2 high = p - field_rect.xy - field_rect.zw;
	return max(max(low.x, high.x), max(low.y, high.y));
}

// Water with a gravel bank: [param bank] is how far inside the water a point lies.
vec3 paint_water(vec3 ground, vec2 p, float bank, float shallows, vec2 flow) {
	float past = smoothstep(0.0, 160.0, beyond_field(p));
	vec3 gravel = texture(paving, p / vec2(112.0, 78.0)).rgb;
	// Past the field the shore widens into a beach of sand and shingle.
	float shore = smoothstep(-17.0 - 30.0 * past, 0.0, bank);
	ground = mix(ground, gravel * mix(vec3(.68, .61, .43), vec3(.86, .78, .58), past), shore * .66);
	vec2 uv = p / vec2(252.0, 166.0);
	vec3 current = texture(water, uv + battle_seconds * flow).rgb;
	current = mix(current, texture(water, uv * .74 - battle_seconds * flow * .39).rgb, .29);
	vec3 channel = current * vec3(.59, .86, .91) + vec3(.015, .075, .064);
	// Deep water darkens away from the bank.
	channel *= 1.0 - 0.32 * smoothstep(60.0, 520.0, bank);
	float shoreline = 1.0 - smoothstep(3.0, 29.0, bank);
	channel = mix(channel, gravel * vec3(.57, .75, .68), shoreline * .35);
	vec3 ford = gravel * vec3(.55, .60, .53) + vec3(.07, .09, .077);
	float crest = sin(bank * .54 - battle_seconds * 2.6 + sin(p.x * .091 + p.y * .076));
	float foam = smoothstep(.74, .98, crest) * (1.0 - smoothstep(2.0, 17.0, abs(bank - 4.0)));
	channel = mix(channel, vec3(.69, .79, .68), foam * .37);
	return mix(ground, mix(channel, ford, shallows), smoothstep(-2.0, 5.0, bank));
}

// The mountainside of a pass: scree shelves in the field, crags and snow further out.
vec3 paint_pass(vec3 ground, vec2 p, float roughness, float woods) {
	float slope = min(p.x - terrain_shape.y, abs(p.y - terrain_shape.z) - terrain_shape.w);
	vec2 stone_uv = p / vec2(479.0, 358.0);
	vec3 dominant = texture(scree, stone_uv).rgb;
	vec3 speckle = texture(scree, stone_uv * 1.76 + vec2(.34, .62)).rgb;
	vec3 shelves = mix(dominant, speckle, .26) * vec3(.81, .80, .73);
	// The slopes climb away from the road. The contours are bent by noise so the bedding of the
	// rock never runs parallel to the field's edge, and lit from the north-west.
	float contour = slope + (fbm(p * 0.0042) - 0.5) * 170.0 + (noise(p * 0.021) - 0.5) * 26.0;
	float rise = clamp(contour / 360.0, 0.0, 1.0);
	float strata = sin(contour * 0.055 + fbm(p * 0.009) * 5.0);
	float facing = p.y < terrain_shape.z ? 0.93 : 1.08;
	shelves *= (0.9 + 0.18 * rise) * facing * (1.0 - 0.08 * smoothstep(0.6, 1.0, strata));
	vec3 crag = texture(rocks, p / vec2(384.0, 256.0)).rgb * outskirts_tint;
	crag = mix(crag, texture(rocks, p / vec2(301.0, 211.0) + vec2(.41, .17)).rgb * outskirts_tint,
		smoothstep(0.35, 0.65, noise(p * 0.004)));
	// Higher up the scree gives way to crags, and past the field to bare rock.
	float high = max(smoothstep(30.0, 320.0, contour) * 0.7, smoothstep(40.0, 240.0, beyond_field(p)));
	shelves = mix(shelves, crag, high * 0.85);
	if (ground_cover.x >= 0.0) {
		// Snow (or ash) gathers in hollows, thicker higher up; bare rock pokes through it and
		// the ledges hold a little more, without ever being ruled into stripes.
		float ledge = mix(0.85, 1.1, smoothstep(-0.5, 0.9, -strata));
		float bare = smoothstep(0.42, 0.62, dot(crag, vec3(0.3, 0.5, 0.2))) * high;
		float lie = cover_lie(p, ground_cover.y, 0.35 * rise) * ledge * (0.85 + 0.35 * rise);
		lie *= 1.0 - 0.45 * bare;
		vec3 cover = crop(int(ground_cover.x), vec2(p.x, p.y / DEPTH) / 256.0);
		shelves = mix(shelves, cover, clamp(lie, 0.0, 0.9));
	}
	// Spurs and gullies run down the mountainside: a height field lit from the north-west
	// shades rock and snow alike, so the slope reads as relief.
	float lit = rolling_light(p);
	shelves *= clamp(1.0 + lit * 5.0 * (0.4 + 0.6 * rise), 0.8, 1.18);
	// Past the field the woods climb the lower slopes before the rock takes over, and the
	// mountain's foot is a broad, ragged line.
	float past = max(beyond_field(p), 0.0);
	float shoulder = mix(slope, contour, smoothstep(0.0, 120.0, past)) + roughness * 2.4
		+ 9.0 * sin(p.x * .013 + p.y * .009);
	float reach = 34.0 + 140.0 * smoothstep(0.0, 200.0, past);
	float amount = smoothstep(-21.0, reach, shoulder) * .89;
	amount *= 1.0 - woods * (1.0 - smoothstep(60.0, 420.0, contour));
	return mix(ground, shelves, amount);
}

vec3 paint_front(vec3 ground, vec2 p, float gate_y, float roughness, float woods) {
	int kind = int(terrain_shape.x);
	float past = max(beyond_field(p), 0.0);
	if (kind == 3) {
		return paint_pass(ground, p, roughness, woods);
	}
	float edge;
	float shallows = 0.0;
	if (kind == 1) {
		// Past the field the river meanders off into the woods.
		float bend = (sin(p.y * 0.0047) * 60.0 + sin(p.y * 0.013) * 18.0)
			* smoothstep(0.0, 260.0, past);
		edge = terrain_shape.z - abs(p.x - terrain_shape.y - bend);
		shallows = 1.0 - smoothstep(terrain_shape.w - 7.0, terrain_shape.w + 5.0, abs(p.y - gate_y));
	} else if (kind == 2) {
		// South of the field the coast swings west round a bay.
		float bay = max(p.y - field_rect.y - field_rect.w, 0.0);
		float coast = bay * 0.9 + 40.0 * sin(p.y * 0.007) * smoothstep(0.0, 200.0, bay);
		edge = min(p.x - terrain_shape.y + coast, p.y - terrain_shape.z);
	} else {
		return ground;
	}
	float bankside = kind == 1 ? p.y : p.x;
	float wander = sin(bankside * .018) * 8.0 + sin(bankside * .048) * 4.0;
	float bank = edge + roughness + wander;
	// Weathered shoals soften the painted edge while the ford stays aligned to the route.
	bank = mix(bank, edge, shallows * .75);
	vec2 flow = kind == 1 ? vec2(.018, -.085) : vec2(-.041, .031);
	return paint_water(ground, p, bank, shallows, flow);
}

// Height of a hill keep's slope (projected px): highest at the brow, falling to a foot that
// wanders. Old cultivation terraces show here and there as soft lips: their contours bend with
// noise and fade out along the slope, so they never rule the hill into stripes.
float hill_height(vec2 p) {
	float foot = moat.z + (fbm(vec2(p.y * 0.006, 3.1)) - 0.5) * 90.0 + 10.0 * sin(p.y * 0.031);
	float t = clamp((foot - p.x) / (foot - moat.y), 0.0, 1.0);
	float rise = smoothstep(0.0, 1.0, t) * 130.0;
	float level = rise / 34.0 + (fbm(p * 0.008) - 0.5) * 1.1;
	float lip = floor(level) + smoothstep(0.45, 1.0, fract(level));
	float kept = smoothstep(0.35, 0.65, noise(p * vec2(0.004, 0.009)));
	return mix(rise, lip * 34.0, 0.45 * kept) + fbm(p * 0.015) * 10.0;
}

// The fortress's own ground (FrontArt.moat_for): the river before a river keep with its
// causeway, or the slope below a hill keep.
vec3 paint_moat(vec3 ground, vec2 p, float gate_y, float roughness) {
	if (moat.x < 0.5) {
		return ground;
	}
	float mid = (moat.y + moat.z) * 0.5;
	float half_width = (moat.z - moat.y) * 0.5;
	if (moat.x < 1.5) {
		float past = max(beyond_field(p), 0.0);
		float bend = (sin(p.y * 0.0053 + 1.3) * 55.0) * smoothstep(0.0, 260.0, past);
		float edge = half_width - abs(p.x - mid - bend);
		float bank = edge + roughness + sin(p.y * .021) * 6.0 + sin(p.y * .057) * 3.0;
		float causeway = 1.0 - smoothstep(moat.w - 6.0, moat.w + 4.0, abs(p.y - gate_y));
		bank = mix(bank, edge, causeway);
		return paint_water(ground, p, bank, causeway, vec2(.012, -.07));
	}
	// Hill: the ground falls in terraces from the brow under the wall to the foot, lit from the
	// north-west like every bake, so the slope reads as relief.
	float band = smoothstep(moat.y - 30.0, moat.y + 10.0, p.x)
		* (1.0 - smoothstep(moat.z - 20.0, moat.z + 70.0, p.x + roughness * 3.0))
		* (1.0 - smoothstep(0.0, 140.0, beyond_field(p) + roughness * 4.0));
	if (band <= 0.0) {
		return ground;
	}
	float here = hill_height(p);
	float east = hill_height(p + vec2(3.0, 0.0)) - here;
	float south = hill_height(p + vec2(0.0, 3.0)) - here;
	vec3 normal = normalize(vec3(-east / 4.0, -south / 4.0 / DEPTH, 1.0));
	float light = dot(normal, normalize(vec3(-0.55, -0.45, 0.7)));
	float flat_light = dot(vec3(0.0, 0.0, 1.0), normalize(vec3(-0.55, -0.45, 0.7)));
	float shade = clamp(1.0 + (light / flat_light - 1.0), 0.76, 1.22);
	float t = clamp((p.x - moat.y) / (moat.z - moat.y), 0.0, 1.0);
	// Where the ground falls steeply the turf is worn to earth and loose stone, in broken patches.
	float steep = smoothstep(0.45, 1.0, length(vec2(east, south)) / 3.0)
		* smoothstep(0.35, 0.7, fbm(p * 0.03));
	vec3 stone = texture(scree, p / vec2(479.0, 358.0)).rgb * vec3(.88, .84, .72);
	vec3 earth = mix(ground * vec3(.92, .86, .72), stone, 0.5);
	// The brow dries out in the sun, the foot stays lush.
	vec3 turf = ground * mix(vec3(1.06, 1.03, 0.9), vec3(0.9, 0.97, 0.9), t);
	vec3 slope = mix(turf, earth, 0.6 * steep) * shade;
	return mix(ground, slope, band);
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

vec3 paint_meadow(vec3 ground, vec2 p, vec2 local, float roughness, float wind) {
	// Smaller layers break up the large illustration at troop zoom.
	float relief = sin(p.x * .006 - p.y * .016) * .58 + sin(p.x * .019 + p.y * .014) * .42;
	float edge = smoothstep(22.0, 78.0, abs(local.y));
	float meadow = smoothstep(-.45, .72, relief) * edge;
	float gust = .0028 * wind * sin(battle_seconds * 1.8 + p.x * .022 + p.y * .019);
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

// Grass outside the painted valley: the pasture tile, drawn halfway toward the
// valley's colour beside it so the two meet without a seam or a yellow cast.
vec3 pasture_of(vec2 w, vec3 valley_tone) {
	vec3 turf = crop(4, w / 256.0);
	vec3 toned = valley_tone * turf / PASTURE_MEAN;
	float grey = dot(toned, vec3(0.3, 0.55, 0.15));
	toned = mix(vec3(grey), toned, 0.85) * vec3(0.96, 1.0, 0.96);
	return mix(turf, toned, 0.55) * 0.96;
}

// The edge of the woods past one side of the field: the same wave as
// CountrysideLayout.forest_edge(), so the trees standing on it follow the painted line.
float forest_edge(float along, float depth, float side) {
	return depth + forest_wave * (0.6 * sin(along * 0.0031 + side * 1.7)
		+ 0.4 * sin(along * 0.0089 + side * 4.1));
}

vec3 paint_parcels(vec3 ground, vec2 p) {
	vec2 w = vec2(p.x, p.y / DEPTH);
	for (int i = 0; i < 40; i++) {
		if (i >= parcel_count) {
			break;
		}
		vec4 box = parcels[i];
		vec2 d = w - box.xy;
		float reach = box.z + box.w + 30.0;
		if (dot(d, d) > reach * reach) {
			continue;
		}
		vec4 info = parcel_kinds[i];
		// The rows turn with the angle; the parcel itself only leans by what is left over a
		// quarter turn (its size is given as laid out).
		float lean = info.x - round(info.x / 1.5708) * 1.5708;
		vec2 edge_space = vec2(cos(lean) * d.x + sin(lean) * d.y, -sin(lean) * d.x + cos(lean) * d.y);
		float c = cos(info.x);
		float s = sin(info.x);
		vec2 local = vec2(c * d.x + s * d.y, -s * d.x + c * d.y);
		vec2 q = abs(edge_space) - box.zw;
		float ragged = (noise(w * 0.045 + float(i) * 7.3) - 0.5) * 22.0 * info.z;
		float edge = max(q.x, q.y) + ragged;
		float cover = 1.0 - smoothstep(-4.0 - 14.0 * info.z, 1.5, edge);
		if (cover <= 0.0) {
			continue;
		}
		vec3 tile = crop(int(info.y), local / 256.0);
		// A trodden headland runs round the crop.
		float headland = smoothstep(-16.0, -6.0, edge) * 0.35;
		tile = mix(tile, ground * 0.92, headland);
		ground = mix(ground, tile, cover * info.w);
	}
	return ground;
}

vec3 paint_brook(vec3 ground, vec2 p) {
	if (brook.x < 0.5) {
		return ground;
	}
	float top = field_rect.y;
	float pond_y = top - brook.z;
	float north = forest_edge(p.x, forest_depth.x, 0.0);
	vec2 to_pond = (p - vec2(brook.y, pond_y)) / vec2(92.0, 40.0);
	float pond = 1.0 - length(to_pond);
	float course = brook.y + 26.0 * sin(p.y * 0.013) + 12.0 * sin(p.y * 0.041);
	float stream = brook.w - abs(p.x - course);
	stream = p.y < pond_y && p.y > top - north - 40.0 ? stream : -99.0;
	float wet = max(stream / brook.w, pond);
	if (wet < -0.4) {
		return ground;
	}
	vec3 gravel = texture(paving, p / vec2(112.0, 78.0)).rgb * vec3(.7, .64, .5);
	ground = mix(ground, gravel, smoothstep(-0.4, 0.0, wet) * 0.7);
	vec2 uv = p / vec2(190.0, 124.0);
	vec3 current = texture(water, uv + vec2(0.0, battle_seconds * 0.05)).rgb;
	vec3 shade = current * vec3(.55, .80, .84) + vec3(.02, .06, .055);
	return mix(ground, shade, smoothstep(0.0, 0.25, wet));
}

// Outside the field: pasture the colour of the painted valley beside it, crop parcels, a brook,
// the woods and a haze that closes the map.
// Where the road runs past the field (projected y at [param x]): straight out of the field's
// edge, then wandering through the clearing in the woods.
float road_line(float x, float off_field) {
	float lean = x < landmarks.x ? 7.0 : 32.0;
	float wander = 22.0 * sin(x * 0.0041 + 1.3) + 9.0 * sin(x * 0.0113);
	return landmarks.y + lean + wander * smoothstep(0.0, 260.0, off_field);
}

vec3 paint_outskirts(vec3 ground, vec2 p, vec3 valley_tone, out float woods) {
	vec2 field_end = field_rect.xy + field_rect.zw;
	float north = field_rect.y - p.y;
	float south = p.y - field_end.y;
	float west = field_rect.x - p.x;
	float east = p.x - field_end.x;
	float outside = max(max(north, south), max(west, east));
	vec2 w = vec2(p.x, p.y / DEPTH);
	float patchy = noise(p * 0.0042) * 0.5 + noise(p * 0.011) * 0.5;
	vec3 meadow = pasture_of(w, valley_tone) * outskirts_tint * (0.88 + 0.2 * patchy);
	// The painted valley and the pasture meet in a broad, ragged band (a straight 26 px seam
	// showed as a ruled line down the map); only colour crosses the field's edge.
	float seam = outside + (noise(p * 0.011) - 0.5) * 110.0 + (noise(p * 0.043) - 0.5) * 30.0;
	if (seam > -150.0) {
		ground = mix(ground, meadow, smoothstep(-110.0, 90.0, seam));
	}
	ground = paint_parcels(ground, p);
	ground = paint_brook(ground, p);
	// The road runs on past the field, west and east, a rutted track that wanders a little.
	float off_field = max(west, east);
	float road_y = road_line(p.x, off_field);
	if (off_field > -40.0) {
		float track_edge = abs(p.y - road_y) - 15.0 + (noise(p * 0.09) - 0.5) * 6.0;
		float ruts = abs(abs(p.y - road_y) - 6.0);
		vec3 dirt = texture(track, p / vec2(178.0, 124.0)).rgb * vec3(1.08, 1.0, .86);
		dirt *= 0.92 + 0.1 * smoothstep(0.5, 2.5, ruts);
		float on_road = (1.0 - smoothstep(-3.0, 5.0, track_edge)) * smoothstep(-40.0, 10.0, off_field);
		on_road *= 1.0 - smoothstep(80.0, 300.0, max(north, south));
		ground = mix(ground, dirt, on_road * 0.88);
	}
	float wood = -1.0e5;
	// East of the keep's farmland the woods close in on the approach (CountrysideLayout).
	float wild = 1.0 - 0.55 * smoothstep(2500.0, 3700.0, p.x);
	wood = max(wood, north - forest_edge(p.x, forest_depth.x, 0.0) * wild);
	wood = max(wood, south - forest_edge(p.x, forest_depth.y, 1.0) * wild);
	// The road leaves the field west and east through a clearing in the woods.
	float clearing_reach = abs(p.y - road_y) + (noise(p * 0.017) - 0.5) * 50.0;
	float clearing = (1.0 - smoothstep(55.0, 120.0, clearing_reach)) * 900.0;
	wood = max(wood, west - forest_edge(p.y, forest_depth.z, 2.0) - clearing);
	wood = max(wood, east - forest_edge(p.y, forest_depth.w, 3.0) - clearing);
	if (wood > -40.0) {
		// Two offset samples of the one tile, blended by slow noise, so its period never shows.
		vec2 tile_uv = p / vec2(384.0, 256.0);
		vec3 trees = texture(forest, tile_uv).rgb;
		vec3 other = texture(forest, tile_uv * 0.83 + vec2(0.37, 0.61)).rgb;
		float blend = smoothstep(0.35, 0.65, noise(p * 0.0021));
		trees = mix(trees, other, blend) * (0.86 + 0.26 * noise(p * 0.0057));
		trees *= mix(vec3(1.0), outskirts_tint, 0.5);
		// The edge of the wood stands in sun; deeper in, the canopy closes and darkens.
		float deep = smoothstep(60.0, 520.0, wood);
		trees *= 1.0 - 0.28 * deep;
		// The woods grow over rolling ground: its hollows and spurs show through the canopy.
		trees *= clamp(1.0 + rolling_light(p * 0.8) * 4.5 * smoothstep(-10.0, 120.0, wood), 0.82, 1.16);
		ground = mix(ground, trees, smoothstep(-30.0, 14.0, wood));
	}
	woods = smoothstep(-30.0, 14.0, wood);
	float far = smoothstep(260.0, 1100.0, wood);
	ground = mix(ground, vec3(0.10, 0.13, 0.11), far * 0.85);
	return ground;
}


vec3 paint_ring_roads(vec3 ground, vec2 p) {
	if (ring_road_x.x >= ring_road_x.y || p.x < ring_road_x.x - 140.0
		|| p.x > ring_road_x.y + 190.0) {
		return ground;
	}
	float along = clamp((p.x - ring_road_x.x) / (ring_road_x.y - ring_road_x.x), 0.0, 1.0);
	vec2 lanes = mix(ring_road_y.xy, ring_road_y.zw, along);
	float to_lane = min(abs(p.y - lanes.x), abs(p.y - lanes.y));
	float to_end = max(ring_road_x.x - p.x, p.x - ring_road_x.y);
	float taper = 1.0 - smoothstep(65.0, 140.0, to_end);
	float across = abs(p.x - mix(ring_road_x.x, ring_road_x.y, 0.72));
	float ends = max(lanes.x - p.y, p.y - lanes.y);
	float link = (1.0 - smoothstep(12.0, 20.0, across))
		* (1.0 - smoothstep(-7.0, 10.0, ends));
	float edge = noise(p * 0.053) * 4.0;
	float main = (1.0 - smoothstep(12.0, 23.0, to_lane + edge)) * taper;
	float cover = max(main, link * 0.86);
	if (cover <= 0.0) {
		return ground;
	}
	vec3 laid = texture(paving, p / vec2(246.0, 106.0)).rgb * vec3(1.06, 1.04, 0.96);
	return mix(ground, laid, cover * 0.72);
}

void fragment() {
	// The road passes through the gate. The painted valley covers the field; outside it the
	// countryside (paint_outskirts) takes over, with no mirrored copy of the painting.
	vec2 uv = (field_position - landmarks.xy) / (extent + vec2(380.0, 300.0)) + vec2(0.275, 0.50);
	vec2 sample_uv = clamp(uv, vec2(0.0), vec2(1.0));
	vec3 ground = texture(valley, sample_uv).rgb;
	// The painting's own woodland rows along the edges were stretched across the field: near
	// the edges the pasture tile takes their place, in the valley's colour.
	vec2 tone_uv = vec2(sample_uv.x, mix(0.3, 0.7, step(0.5, sample_uv.y)));
	vec3 valley_tone = textureLod(valley, tone_uv, 5.0).rgb;
	vec2 ground_w = vec2(field_position.x, field_position.y / DEPTH);
	vec3 pasture = pasture_of(ground_w, valley_tone);
	float rim = min(field_position.y - field_rect.y, field_rect.y + field_rect.w - field_position.y);
	// Past the painting's own edges (west of it the field runs on) the pasture takes over too.
	vec2 past = max(-uv, uv - vec2(1.0));
	float beyond = smoothstep(-0.02, 0.01, max(past.x, past.y));
	ground = mix(ground, pasture, max((1.0 - smoothstep(36.0, 170.0, rim)) * 0.9, beyond));
	// Paving and packed earth meet inside the footprint of the gate's stone sill.
	vec2 local = field_position - landmarks.xy;
	// Wind animates the detail layer, while the painted terrain and the outskirts stay fixed.
	float edge_y = extent.y * .5;
	float wind = 1.0 - smoothstep(edge_y - 96.0, edge_y, abs(local.y));
	float rough = 2.9 * sin(local.x * .052) + 2.15 * sin(local.x * .142 + local.y * .07);
	ground = paint_meadow(ground, field_position, local, rough, wind);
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
	ground = paint_ring_roads(ground, field_position);
	float woods = 0.0;
	ground = paint_outskirts(ground, field_position, valley_tone, woods);
	if (ground_cover.x >= 0.0) {
		// Past the field the cover lies thicker (no troops trample it) but only dusts the trees;
		// on the road it is trodden into slush.
		float out_there = smoothstep(0.0, 160.0, beyond_field(field_position));
		float share = mix(ground_cover.y, min(1.0, ground_cover.y * 1.4 + 0.15), out_there);
		float lie = cover_lie(field_position, share, out_there);
		lie *= (1.0 - 0.75 * woods) * (1.0 - 0.7 * max(causeway, shoulder * 0.6));
		vec3 cover = crop(int(ground_cover.x), ground_w / 256.0);
		ground = mix(ground, cover, lie);
	}
	ground = paint_moat(ground, field_position, landmarks.y, rough);
	ground = paint_front(ground, field_position, landmarks.y, rough, woods);
	// A broad, slow-moving shadow crosses the meadow without changing the shapes of its details.
	float cloud = field_position.x * 0.004 + field_position.y * 0.009;
	float shadow = smoothstep(0.24, 0.93, sin(cloud - battle_seconds * 0.19));
	ground *= 1.0 - 0.063 * mix(smoothstep(0.24, 0.93, sin(cloud)), shadow, wind);
	COLOR = vec4(ground, 1.0);
}
