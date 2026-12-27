shader_type canvas_item;
render_mode unshaded;

uniform vec3 landmarks;
uniform vec2 extent;
uniform sampler2D paving : source_color, filter_linear, repeat_enable;
uniform sampler2D grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D track : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D scree : source_color, filter_linear_mipmap, repeat_enable;
uniform float battle_seconds;
uniform sampler2D water : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 terrain_shape;
// The fortress layout's ground: (1 river / 2 hill, near x, far x, causeway half) projected.
uniform vec4 moat = vec4(0.0);
// Crags past the field on a mountain pass (the crags woods tile).
uniform sampler2D rocks : source_color, filter_linear_mipmap, repeat_enable;
uniform bool valley_yards = false;
uniform bool hay_meadow = false;
uniform vec4 court_paving[8];
uniform vec4 court_greens[40];
uniform int court_green_count = 0;
// The castle's streets (CastleWays): ends (projected px) and half widths, negative for a cart
// track outside the walls; the court inside the walls (left, top, right, bottom).
// How far the woods close in on the eastern approach (CountrysideLayout.wildness).
uniform float wild_depth = 0.45;
uniform vec4 ways[28];
uniform float way_widths[28];
uniform int way_count = 0;
uniform vec4 court_rect = vec4(0.0);
// Where the court ends under the walls to the north (x) and the south (y), by equal strips of
// court_rect: the side walls of a castle swell out and step back.
uniform vec2 court_lines[64];
uniform int court_strips = 0;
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
// The other kinds of trees in the woods and how their stands lie (CountrysideWilds.company).
uniform sampler2D forest_second : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D forest_third : source_color, filter_linear_mipmap, repeat_enable;
uniform float woods_mixed = 0.0;
uniform float woods_turn = 0.0;
// Glades in the woods: centre and half size (projected px); a negative height holds a pool.
uniform vec4 glades[4];
uniform int glade_count = 0;
// Where the woods begin past each edge (projected px): north, south, west, east depth.
uniform vec4 forest_depth = vec4(380.0, 340.0, 520.0, 700.0);
uniform float forest_wave = 70.0;
// Tint of the pasture outside the field (season) and a ground cover over everything (ash,
// marsh, snow): crop index (-1 none) and share.
uniform vec3 outskirts_tint = vec3(1.0);
uniform vec2 ground_cover = vec2(-1.0, 0.0);
// Season grade of the painted field: rgb multiplies, w drains the colour toward grey.
uniform vec4 field_grade = vec4(1.0, 1.0, 1.0, 0.0);
// A brook north of the field ending in a pond: (on, x, pond depth past the edge, width).
uniform vec4 brook = vec4(0.0);
// CountryScene.FieldFinish: default, White Mill's rills, Cinder Yard's burned outbuildings.
uniform int field_finish = 0;
uniform vec4 burn_sites = vec4(0.0);
// Colour of the coast's bluffs (CountryScene.cliffs): grey rock or white chalk.
uniform vec3 cliff_tone = vec3(0.56, 0.53, 0.47);
// The woods past the field are crags (the river cuts a gorge through them).
uniform bool rocky_woods = false;
// CountryScene.Landform, independent from the approved Raven, White Mill and Cinder profiles.
uniform int landform = 0;
uniform vec2 landform_origin = vec2(0.0);
uniform vec3 landform_turf = vec3(1.0);
uniform vec3 landform_earth = vec3(1.0);
uniform vec2 landform_amount = vec2(0.0, 1.0);
const int WATER_LANDFORM = 1;
const int WORKS_LANDFORM = 2;
const int SLOPE_LANDFORM = 3;
const float DEPTH = 0.66;
const float PASTURE_LUMA = 0.433;
// The meadow's turf: moist hollows, the common sward and sunburnt rises (meadow_at).
const vec3 LUSH = vec3(0.355, 0.425, 0.185);
const vec3 SWARD = vec3(0.435, 0.468, 0.218);
const vec3 DRY = vec3(0.535, 0.498, 0.262);
const vec3 TURF_HUE = vec3(1.03, 1.1, 0.56);
const vec3 EARTH_HUE = vec3(1.14, 1.0, 0.7);
// Side roads off the main one: ends (projected px, the first on the main road), how far each
// bows sideways and how much of it fades out at the far end (1: it joins no other road).
uniform vec4 side_lanes[4];
uniform vec2 lane_bends[4];
uniform int lane_count = 0;
// A small step east and south on rolling_light's askew lattice.
const vec2 EASTWARD = vec2(0.028, 0.021);
const vec2 SOUTHWARD = vec2(-0.021, 0.028);
varying vec2 field_position;

// Value noise in 0..1: breaks straight edges and mirror symmetry. The lattice is hashed in
// whole numbers. A hash through sin() is not the same number twice: its argument runs into
// the thousands, a driver may add it up in another order for each corner of a cell, and the
// last bit of difference turns the result over - every cell then has its own corners, and
// the meadow and the woods break into squares (seen on a player's card, 0.37.5).
float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(p)) * uvec2(1597334673u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334673u;
	n = (n ^ (n >> 15u)) * 2246822519u;
	return float((n ^ (n >> 13u)) >> 8u) / 16777216.0;
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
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
	// The lattice lies askew, so no hollow has an upright or a level side.
	vec2 q = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * (p * vec2(0.0042, 0.0068));
	float here = noise(q) * 0.7 + noise(q * 2.1 + 5.3) * 0.3;
	float east = noise(q + EASTWARD) * 0.7 + noise((q + EASTWARD) * 2.1 + 5.3) * 0.3 - here;
	float south = noise(q + SOUTHWARD) * 0.7 + noise((q + SOUTHWARD) * 2.1 + 5.3) * 0.3 - here;
	return -east * 0.55 - south * 0.45;
}

// Where the main road runs (projected y at [param x]): from the castle's gate across the field
// and on through the clearing in the woods, one winding line (CountrysideLayout.road_y).
float road_line(float x) {
	float local = x - landmarks.x;
	if (local < 0.0) {
		float wander = 22.0 * sin(x * 0.0041 + 1.3) + 9.0 * sin(x * 0.0113);
		return landmarks.y + 7.0 + wander * smoothstep(0.0, 260.0, field_rect.x - x);
	}
	float winding = 44.0 * sin(local * 0.0019 - 0.6) + 13.0 * sin(local * 0.0058 + 1.1);
	winding *= smoothstep(300.0, 1200.0, local);
	if (int(terrain_shape.x) == 1) {
		winding *= smoothstep(120.0, 520.0, abs(x - terrain_shape.y));
	}
	return landmarks.y + 32.0 * smoothstep(22.0, 387.0, local) + winding;
}

// How much snow, ash or water of the ground cover lies at a point (0..1): a thin dusting
// everywhere, drifts with ragged edges and a fine broken grain; thicker past the field.
float cover_lie(vec2 p, float share, float past) {
	float drifts = fbm(p * 0.0035);
	float grain = noise(p * 0.11) * 0.55 + noise(p * 0.31) * 0.45;
	float thick = smoothstep(0.42, 0.6, drifts + (grain - 0.5) * 0.16);
	float dust = smoothstep(0.25, 0.75, grain) * 0.42 + 0.28;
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

// Water with a gravel bank: [param bank] is how far inside the water a point lies. [param
// cliff] (0..1) raises the land's last px into a bluff that drops into the water (past the
// field only: the waterline itself never moves, it is where the troops stop).
vec3 paint_water(vec3 ground, vec2 p, float bank, float shallows, vec2 flow, float cliff) {
	float past = smoothstep(0.0, 160.0, beyond_field(p));
	vec3 gravel = texture(paving, p / vec2(112.0, 78.0)).rgb;
	float lace = noise(p * 0.035) - 0.5;
	// Past the field the shore widens into a beach of sand and shingle; at the waterline the
	// sand is wet and dark.
	float beach = (1.0 - cliff) * smoothstep(-20.0 - 46.0 * past + lace * 16.0, 0.0, bank);
	// Sand from the dirt track's grain (the paving tile showed its courses through the water).
	vec3 grain = texture(track, p / vec2(150.0, 104.0)).rgb;
	vec3 sand = mix(gravel, grain * vec3(1.05, 1.0, .86), .7)
		* mix(vec3(.74, .68, .52), vec3(.9, .84, .68), past);
	ground = mix(ground, sand, beach * .7);
	if (landform == WATER_LANDFORM) {
		// Vegetated damp gravel fades towards the land; keep the true bank and ford.
		float brim = smoothstep(-73.0, -12.0, bank + lace * 17.0) * (1.0 - cliff);
		brim *= (1.0 - smoothstep(-4.0, 6.0, bank)) * (1.0 - .78 * shallows);
		ground = mix(ground, ground * landform_turf * vec3(.77, .89, .75),
			brim * .67 * landform_amount.x);
	}
	float wet = smoothstep(-11.0 - 12.0 * past, -1.0, bank + lace * 8.0);
	ground = mix(ground, sand * vec3(.58, .58, .56), wet * .65 * (1.0 - cliff));
	if (cliff > 0.01) {
		// The bluff's face: its top wanders, the rock is streaked by rain and broken by
		// ledges, shaded (the light comes from the north-west, the face looks out to sea),
		// darker and wet towards the foot with a band of weed at the waterline.
		float height = 110.0 * cliff * (0.7 + 0.6 * noise(p * 0.009));
		float top = -height + lace * 12.0;
		float face = smoothstep(top - 2.0, top + 3.0, bank);
		float down = clamp((bank - top) / max(-top, 1.0), 0.0, 1.0);
		vec3 rock = texture(scree, vec2(p.x / 210.0, bank / 74.0) + vec2(.31, .13)).rgb;
		float streak = noise(vec2(p.x * 0.11, bank * 0.018));
		float ledge = smoothstep(0.58, 0.82, noise(vec2(p.x * 0.023, bank * 0.21)));
		vec3 wall = cliff_tone * (0.6 + 0.6 * dot(rock, vec3(.33)));
		// Rain streaks run down the face; ledges cast short shadows; the sea-washed foot is
		// darker, with a thin band of weed.
		float rill = noise(vec2(p.x * 0.19, bank * 0.012 + p.x * 0.004));
		wall *= (0.72 + 0.16 * streak + 0.24 * rill) * (1.0 - 0.16 * ledge) * mix(1.0, 0.72, down);
		// Bedding: thin darker courses across the face (flint in chalk), bent by the rock.
		float bed = sin(bank * 0.34 + noise(p * vec2(0.02, 0.05)) * 4.0);
		wall *= 1.0 - 0.1 * smoothstep(0.86, 1.0, bed);
		wall = mix(wall, vec3(.2, .22, .16), smoothstep(.88, 1.0, down) * .55);
		// The lip catches the light and throws a thin shadow on the grass behind it.
		wall = mix(wall, cliff_tone * 1.1, (1.0 - smoothstep(0.0, 0.14, down)) * .45);
		ground *= 1.0 - 0.18 * cliff * smoothstep(top - 14.0, top, bank) * (1.0 - face);
		// The turf hangs over the lip as a dark fringe.
		float fringe = (1.0 - smoothstep(0.0, 4.0, abs(bank - top - 1.0 + lace * 4.0))) * face;
		ground = mix(ground, wall, face);
		ground = mix(ground, vec3(.2, .24, .13), fringe * .55 * cliff);
	}
	vec2 uv = p / vec2(252.0, 166.0);
	vec3 current = texture(water, uv + battle_seconds * flow).rgb;
	current = mix(current, texture(water, uv * .74 - battle_seconds * flow * .39).rgb, .29);
	vec3 channel = current * vec3(.59, .86, .91) + vec3(.015, .075, .064);
	// Depth: the sandy bottom shows through the shallows; away from the bank the water goes
	// darker and greyer, and far out it fades into the haze over the sea.
	vec3 bed = textureLod(track, p / vec2(150.0, 104.0), 3.0).rgb * vec3(.82, .8, .66);
	vec3 bottom = mix(bed * vec3(.74, .9, .84), channel, .22) + vec3(.0, .03, .03);
	float reach = (52.0 + 70.0 * past) * (1.0 - 0.35 * cliff) + lace * 30.0;
	// Sandbars run out under the water here and there, so even a straight waterline has an
	// uneven shore in front of it.
	float bar = smoothstep(.5, .78, noise(p * vec2(.0055, .011) + vec2(7.3, 2.1)))
		* (1.0 - cliff) * (1.0 - smoothstep(0.0, 150.0, bank));
	reach += 90.0 * bar;
	vec3 sea = mix(bottom, channel, smoothstep(0.0, reach, bank));
	vec3 deep = channel * vec3(.6, .7, .76);
	deep = mix(vec3(dot(deep, vec3(.3, .55, .15))), deep, .72);
	sea = mix(sea, deep, smoothstep(50.0, 620.0, bank));
	sea = mix(sea, vec3(.25, .32, .33), smoothstep(520.0, 1500.0, bank) * .4);
	// The sea keeps to the meadow's quieter colour: a deep teal, not a poster blue.
	sea = mix(vec3(dot(sea, vec3(.3, .55, .15))), sea, .72) * vec3(1.04, 1.02, 1.0);
	// Long swells roll in towards the shore.
	float swell = sin(bank * .065 + battle_seconds * 1.1 + noise(p * 0.008) * 5.0);
	sea *= 1.0 + 0.05 * swell * smoothstep(18.0, 160.0, bank) * (1.0 - smoothstep(500.0, 900.0, bank));
	// The bluff shades the water at its foot, and rocks stand in the surf there.
	sea *= 1.0 - 0.32 * cliff * (1.0 - smoothstep(0.0, 22.0 + 30.0 * cliff, bank));
	float stones = noise(p * vec2(.05, .08)) * cliff * (1.0 - smoothstep(4.0, 44.0, bank));
	float stone = smoothstep(.5, .56, stones);
	sea = mix(sea, cliff_tone * .42 + lace * .05, stone);
	// Breakers: crests run in and break up near the shore, higher against the rocks; a broken
	// lace of foam always lies along the waterline.
	float crest = sin(bank * .21 + battle_seconds * 1.9 + noise(p * 0.04) * 3.0);
	float broken = smoothstep(.3, .75, noise(p * vec2(.06, .09) + battle_seconds * .15));
	float surf_zone = 1.0 - smoothstep(8.0, 36.0 + 50.0 * cliff, bank);
	float foam = smoothstep(.78, .98, crest) * broken * surf_zone;
	float line = abs(bank - 1.5 - 2.0 * sin(battle_seconds * 1.3 + p.x * .03 + p.y * .02));
	float edge_lace = (1.0 - smoothstep(0.0, 6.0 + 9.0 * cliff, line))
		* (.4 + .6 * noise(p * .12 + battle_seconds * .3));
	float spray = smoothstep(.42, .5, stones) * (1.0 - stone) * (.6 + .4 * sin(battle_seconds * 2.3 + p.x));
	// The surf band: broken water churning white where the waves meet the land.
	float churn = smoothstep(.35, .8, noise(p * vec2(.09, .14) + vec2(battle_seconds * .5, 0.0)));
	float surf = (1.0 - smoothstep(0.0, 10.0 + 18.0 * cliff, bank)) * churn * (.35 + .4 * cliff);
	foam = clamp(max(max(max(foam, edge_lace * (.55 + .45 * cliff)), spray), surf), 0.0, 1.0);
	sea = mix(sea, vec3(.8, .84, .8), foam * .62);
	// Glints of sun on the open water.
	float glint = pow(noise(p * vec2(.21, .33) + vec2(battle_seconds * .4, 0.0)), 14.0);
	sea += vec3(.5, .48, .4) * glint * .5 * smoothstep(60.0, 300.0, bank);
	vec3 ford = gravel * vec3(.55, .60, .53) + vec3(.07, .09, .077);
	return mix(ground, mix(sea, ford, shallows), smoothstep(-2.0, 5.0, bank));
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
	float cliff = 0.0;
	if (kind == 1) {
		// Past the field the river meanders off into the woods.
		float bend = (sin(p.y * 0.0047) * 60.0 + sin(p.y * 0.013) * 18.0)
			* smoothstep(0.0, 260.0, past);
		edge = terrain_shape.z - abs(p.x - terrain_shape.y - bend);
		shallows = 1.0 - smoothstep(terrain_shape.w - 7.0, terrain_shape.w + 5.0, abs(p.y - gate_y));
	} else if (kind == 2) {
		// South of the field the coast swings west round a bay.
		float bay = max(p.y - field_rect.y - field_rect.w, 0.0);
		// Headlands and coves along the bay (CountrysideLayout.coast_x keeps the same line).
		float coves_x = (58.0 * sin(p.y * 0.0105 + 1.3) + 26.0 * sin(p.y * 0.029 + 0.4))
			* smoothstep(40.0, 220.0, bay);
		float coast = bay * 0.9 + 40.0 * sin(p.y * 0.007) * smoothstep(0.0, 200.0, bay) + coves_x;
		float east_of = p.x - terrain_shape.y + coast;
		float south_of = p.y - terrain_shape.z;
		edge = min(east_of, south_of);
		// Past the field the coast rises into bluffs, broken by coves of beach; the face is
		// seen square on where the sea lies south, foreshortened where it lies east.
		float coves = 0.4 + 0.6 * smoothstep(0.3, 0.6, noise(p * 0.0027 + vec2(3.7, 1.9)));
		float facing = south_of < east_of ? 1.0 : 0.8;
		cliff = clamp(max(woods, smoothstep(40.0, 240.0, past)) * coves, 0.0, 1.0) * facing;
		// Past the field the coastline breaks into headlands and coves.
		// A ragged edge, within the margin the countryside keeps from the water.
		edge += (noise(p * 0.013) - 0.5) * 26.0 * smoothstep(60.0, 260.0, past);
	} else {
		return ground;
	}
	float bankside = kind == 1 ? p.y : p.x;
	float wander = sin(bankside * .018) * 8.0 + sin(bankside * .048) * 4.0;
	float bank = edge + roughness + wander;
	// Weathered shoals soften the painted edge while the ford stays aligned to the route.
	bank = mix(bank, edge, shallows * .75);
	vec2 flow = kind == 1 ? vec2(.018, -.085) : vec2(-.041, .031);
	return paint_water(ground, p, bank, shallows, flow, cliff);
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
vec3 paint_moat(vec3 ground, vec2 p, float gate_y, float roughness, float woods) {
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
		// Where the river cuts through crags or woods past the field, its banks are rock.
		float steep = rocky_woods ? woods * smoothstep(40.0, 200.0, past) * 0.5 : 0.0;
		return paint_water(ground, p, bank, causeway, vec2(.012, -.07), steep);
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

// A summer hay meadow laid out around the keep's farm: broad drifts of taller and shorter
// grass, never ruled swaths (they read as stripes across the whole field). Leave the gate road and garrison apron to the actual road.
vec3 paint_hay_meadow(vec3 base, vec2 p, vec2 local, vec3 blades) {
	float road_band = smoothstep(60.0, 125.0, abs(local.y));
	float apron = smoothstep(70.0, 290.0, local.x);
	float north = 1.0 - smoothstep(-45.0, 45.0, local.y);
	float yard = min(extent.y * 0.5, 570.0);
	// On the north side the old pasture rises into the hayfield. On the south side it
	// retains moisture. The speckle of blades still comes from the existing grass texture.
	float swale = local.y + 42.0 * sin(local.x * .0024) + 24.0 * sin(local.x * .0057 + .6);
	float moisture = noise(vec2(local.x * .00096, swale * .0027) + vec2(4.1, 7.3));
	float damp = smoothstep(.26, .75, moisture);
	float midtone = dot(base, vec3(.30, .55, .15));
	vec3 wet = mix(base, vec3(midtone * .94, midtone * 1.13, midtone * .49), .6);
	vec3 dry = mix(base, vec3(midtone * 1.12, midtone * 1.06, midtone * .54), .48);
	vec3 meadow = mix(dry, wet, damp);
	meadow *= .98 + .075 * (moisture - .5);
	// Irregular headlands: at both ends the hay peters out into rough grass.
	float head = mix(370.0, 680.0, north) + 55.0 * sin(local.y * .008);
	float reach = mix(1280.0, 1780.0, north) + 90.0 * sin(local.y * .009);
	float depth = smoothstep(120.0, 195.0, abs(swale)) * (1.0 - smoothstep(.85 * yard, 1.15 * yard, abs(local.y)));
	float hay = smoothstep(head - 48.0, head + 72.0, local.x)
		* (1.0 - smoothstep(reach - 85.0, reach + 65.0, local.x)) * depth;
	float drift = noise(p * vec2(.011, .019) + 2.7) * .6 + noise(p * vec2(.034, .052)) * .4;
	float stubble = dot(blades, vec3(.30, .55, .15));
	meadow += hay * (.52 + .48 * damp) * ((drift - .5) * .075 + (stubble - .32) * .07)
		* vec3(1.0, .89, .55);
	// Meadow and crop taper into undisturbed turf; no new collision or cover is implied.
	meadow = mix(base, meadow, .77 * road_band * apron);
	// A cart travelling from the gate road to the northern farm leaves a grassy centre,
	// not a uniform strip of brown. It ends in the existing verge, outside the fighting line.
	float t = clamp((-local.y - 18.0) / max(1.0, yard - 18.0), 0.0, 1.0);
	float lane_x = mix(395.0, 640.0, t) - 56.0 * sin(t * 3.14159);
	float offset = abs(local.x - lane_x);
	float ends = smoothstep(-7.0, 36.0, -local.y) * (1.0 - smoothstep(yard - 45.0, yard, -local.y));
	float worn = 1.0 - smoothstep(1.5, 5.7, abs(offset - 6.4));
	float bed = 1.0 - smoothstep(6.0, 16.0, offset);
	vec3 soil = mix(meadow, vec3(midtone * 1.12, midtone * .94, midtone * .72), .80);
	return mix(meadow, soil, ends * (.53 * worn + .19 * bed));
}

// Trodden earth of the country's roads: pale and packed, its stones and clods from the track
// tile, toned down.
vec3 packed_earth(vec2 p) {
	vec3 clods = texture(track, p / vec2(236.0, 158.0)).rgb;
	float grit = dot(clods, vec3(.3, .55, .15)) / .392;
	float damp = noise(p * vec2(.011, .019) + 9.1);
	return mix(vec3(.50, .415, .285), vec3(.585, .505, .36), damp) * mix(1.0, grit, .62);
}

// A country road: [param across] is how far a point lies from its middle, [param reach] half
// its width (projected px). Two worn ruts, a grassy crown between them, ragged shoulders where
// the turf comes back in tufts.
vec3 paint_road(vec3 ground, vec2 p, float across, float reach, float share) {
	float ragged = (noise(p * .043) - .5) * 9.0 + (noise(p * .17) - .5) * 5.0;
	float side = abs(across) + ragged;
	if (side > reach + 14.0 || share <= 0.0) {
		return ground;
	}
	vec3 earth = packed_earth(p);
	float rut = abs(abs(across + (noise(p * .021) - .5) * 5.0) - reach * .47);
	earth *= 1.0 - .17 * (1.0 - smoothstep(.8, 3.6, rut));
	earth *= 1.0 + .07 * (1.0 - smoothstep(1.0, 2.6, abs(rut - 4.6)));
	float crown = (1.0 - smoothstep(reach * .1, reach * .34, abs(across)))
		* smoothstep(.42, .7, noise(p * vec2(.035, .06)));
	float body = 1.0 - smoothstep(reach - 5.0, reach + 2.5, side);
	// The shoulders: worn, yellowed turf.
	float worn = (1.0 - smoothstep(reach - 2.0, reach + 13.0, side)) * share;
	ground = mix(ground, ground * vec3(1.1, 1.0, .86), worn * .6);
	return mix(ground, earth, body * (1.0 - .55 * crown) * share * .94);
}

vec3 paint_meadow(vec3 ground, vec2 p, vec2 local, float roughness) {
	// Smaller layers break up the large illustration at troop zoom.
	float relief = noise(p * vec2(.0043, .0071) + 3.7) * 2.2 - 1.1;
	float meadow = smoothstep(-.45, .72, relief);
	float gust = .0028 * sin(battle_seconds * 1.8 + p.x * .022 + p.y * .019);
	vec3 blades = texture(grass, p / vec2(237.0, 184.0) + vec2(gust, 0.0)).rgb;
	if (hay_meadow) {
		return paint_hay_meadow(ground, p, local, blades);
	}
	ground *= mix(vec3(1.0), vec3(.9, .97, .93), meadow);
	ground = mix(ground, blades * vec3(1.02, 1.04, 1.15), .08 + meadow * .13);

	float flank = min(extent.y * .5, 570.0);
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
	return mix(ground, packed_earth(p), yards);
}

// Paving laid stone by stone. The tile's alpha is each stone's rank (0.1..0.95, joints 1.0,
// tools/art/build_fortress_paving.py): a stone is laid where [param cover] passes its rank, so a
// patch thins out into the ground one stone at a time, with the ground (grass, dust) in the
// joints, and only fully paved ground shows the tile's own earthen joints. Before, the tile was
// mixed in by cover like a translucent decal and its edge was a blur.
vec3 lay_stones(vec3 ground, vec2 p, vec2 tile, vec3 tint, float cover) {
	if (cover <= 0.0) {
		return ground;
	}
	vec4 stone = texture(paving, p / tile);
	float want = cover * 1.12 - .02;
	float laid = smoothstep(stone.a - .05, stone.a + .05, want);
	// Bedding: the stones sink into a darker trodden ground where they are laid.
	vec3 bed = mix(ground, ground * vec3(.8, .78, .7), smoothstep(.0, .5, cover) * .6);
	return mix(bed, stone.rgb * tint, laid);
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
	float patches = apron * (1.0 - smoothstep(-21.0, 1.0, yards)) * (.23 + .35 * exposed);
	float cover = max(patches * 1.35, paved * (1.0 - exposed * .3));
	return lay_stones(ground, p, vec2(249.0, 111.0), vec3(1.04, 1.025, .92), cover);
}

// The meadow, the same on the battlefield and round it: turf at its own scale (two layers of
// the pasture tile, turned and mixed so its period never shows), lush in the hollows, burnt
// on the rises, with a darker mottling of coarse grass.
vec3 meadow_at(vec2 p) {
	vec2 w = vec2(p.x, p.y / DEPTH);
	vec3 one = crop(4, w / 256.0);
	vec3 two = crop(4, mat2(vec2(.62, .52), vec2(-.52, .62)) * w / 256.0 + .37);
	float drift = fbm(p * vec2(.00155, .0024) + 21.0);
	vec3 turf = mix(one, two, smoothstep(.38, .62, noise(p * .0083 + 4.0)));
	float grain = dot(turf, vec3(.3, .55, .15)) / PASTURE_LUMA;
	float moist = smoothstep(.24, .5, drift);
	float burnt = smoothstep(.5, .78, drift + (noise(p * .013) - .5) * .14);
	vec3 tone = mix(mix(LUSH, SWARD, moist), DRY, burnt * .75);
	float coarse = smoothstep(.55, .8, fbm(p * vec2(.0085, .0135) + 5.0));
	tone *= 1.0 - .11 * coarse;
	tone *= clamp(1.0 + rolling_light(p) * 1.5, .9, 1.1);
	return tone * mix(1.0, grain, .95);
}

// The edge of the woods past one side of the field: the same wave as
// CountrysideLayout.forest_edge(), so the trees standing on it follow the painted line.
// The west and east edges are short, so their bays come closer together and run deeper.
float forest_edge(float along, float depth, float side) {
	float a = along * (side >= 2.0 ? 2.4 : 1.0);
	float reach = forest_wave * (side >= 2.0 ? 1.7 : 1.0);
	return depth + reach * (0.45 * sin(a * 0.0031 + side * 1.7)
		+ 0.3 * sin(a * 0.0089 + side * 4.1) + 0.4 * sin(a * 0.0012 + side * 2.9));
}

vec3 paint_parcels(vec3 ground, vec2 p) {
	vec2 w = vec2(p.x, p.y / DEPTH);
	for (int i = 0; i < 56; i++) {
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
		// No two closes alike: each side is cut in towards one of its ends.
		vec4 cut = fract(vec4(box.x * .0131, box.y * .0173, box.z * .091, (box.x + box.y) * .0077));
		cut = (cut - .5) * .34 * smoothstep(80.0, 150.0, box.z);
		vec2 at = edge_space / box.zw;
		vec2 q = max(edge_space - box.zw * (1.0 - abs(cut.xy) - cut.xy * at.yx),
			-edge_space - box.zw * (1.0 - abs(cut.zw) - cut.zw * at.yx));
		float ragged = (noise(w * 0.045 + float(i) * 7.3) - 0.5) * 22.0 * info.z;
		float edge = max(q.x, q.y) + ragged;
		if (field_finish == 1) {
			// Grass eats into the ends of small holding strips; no perfect rectangles.
			vec2 rounded = q + vec2(22.0, 14.0);
			edge += length(max(rounded, vec2(0.0))) - max(0.0, max(rounded.x, rounded.y));
			edge += 7.0 * sin(edge_space.x * .029 + edge_space.y * .021 + float(i));
		}
		float cover = 1.0 - smoothstep(-4.0 - 14.0 * info.z, 1.5, edge);
		if (field_finish == 1) {
			cover = 1.0 - smoothstep(-16.0, 5.0, edge);
		} else if (hay_meadow) {
			// Rounded, weathered corners and a grassy headland instead of a square cut-out.
			vec2 rounded = q + vec2(22.0);
			float curved = length(max(rounded, vec2(0.0))) + min(max(rounded.x, rounded.y), 0.0) - 22.0;
			edge = curved + ragged + 8.0 * sin(edge_space.x * .018 + edge_space.y * .031 + float(i));
			cover = 1.0 - smoothstep(-22.0, 8.0, edge);
		} else {
			vec2 rounded = q + min(vec2(34.0, 26.0), box.zw * .3);
			edge = max(edge, edge + length(max(rounded, vec2(0.0))) - max(0.0, max(rounded.x, rounded.y)));
			cover = 1.0 - smoothstep(-4.0 - 14.0 * info.z, 1.5, edge);
		}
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

// Mill country: heavy wet turf follows the dip under the two mill fields, with worn, dry
// patches on the shoulder above it.
vec3 paint_mill_verge(vec3 ground, vec2 p, vec2 local) {
	float lip = field_rect.y + 122.0 + 31.0 * sin(local.x * .0031 + 1.0);
	float folding = abs(p.y - lip + 18.0 * sin(local.x * .008));
	float depth = 1.0 - smoothstep(35.0, 140.0, folding);
	float end = smoothstep(270.0, 555.0, local.x) * (1.0 - smoothstep(1590.0, 2100.0, local.x));
	float damp = depth * end;
	float slope = noise(p * vec2(.0035, .006));
	float warm = dot(ground, vec3(.30, .55, .15));
	vec3 wet_turf = mix(ground, warm * vec3(.88, 1.13, .5), .72);
	ground = mix(ground, wet_turf, damp * (.58 + .22 * slope));
	// Dry ground above the old drainage line, in patches: ruled rows read as stripes.
	float shoulder = smoothstep(lip + 22.0, lip + 81.0, p.y)
		* (1.0 - smoothstep(lip + 126.0, lip + 200.0, p.y));
	float headland = smoothstep(500.0, 720.0, local.x + slope * 40.0)
		* (1.0 - smoothstep(1300.0, 1510.0, local.x - slope * 80.0));
	float worn = smoothstep(.36, .66, noise(p * vec2(.013, .024)) * .65 + noise(p * .047) * .35);
	float rows = (.30 + .70 * worn) * (.70 + .30 * slope);
	vec3 cut = mix(ground, vec3(warm * 1.22, warm * 1.11, warm * .68), .64);
	return mix(ground, cut, shoulder * headland * rows * .69);
}

// The wind sorted charcoal close to the ruins and pale ash downwind. Use the same
// anchors as the two existing ruin groups, retaining a clean, legible approach road.
vec3 paint_burnt_copse(vec3 ground, vec3 ash, vec2 p, vec2 local, float lie) {
	vec2 north = (p - burn_sites.xy) / vec2(410.0, 320.0);
	vec2 south = (p - burn_sites.zw) / vec2(520.0, 325.0);
	float center = min(length(north), length(south));
	// Every lattice lies askew and has finer ones over it: straight ones showed as bricks.
	mat2 askew = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	vec2 q = askew * (p * vec2(.004, .007));
	float drift = noise(q) * .68 + noise(askew * q * 2.7 + 3.1) * .32;
	float soil = fbm(q * 7.3 + 11.7);
	float burn = 1.0 - smoothstep(.27, 1.64, center + (drift - .48) * .56);
	float dirt = smoothstep(.26, .68, drift + (soil - .5) * .12);
	float clear = smoothstep(43.0, 116.0, abs(p.y - road_line(p.x)));
	float east = smoothstep(55.0, 290.0, local.x);
	float apron = max(east, smoothstep(400.0, 620.0, abs(local.y)));
	float value = dot(ground, vec3(.30, .55, .15));
	vec3 burnt = mix(ground, (value * .52 + .018) * vec3(.88, .77, .67), .80);
	float black = burn * apron * clear * (.46 + .54 * dirt);
	// Meadow well away from the fire keeps its coarse dry grass. Where it reached,
	// the actual ash texture gathers by the ruins and in irregular bands on the leeward side.
	ground = mix(ground, ash, lie * (.51 + .48 * burn));
	vec3 charcoal = mix(ground, burnt, black * .82);
	// Ash has pale swirls over the black, but not inside the trees or packed lane.
	float streak = fbm(askew * (p * vec2(.007, .011)) + 5.9);
	float lee = smoothstep(.41, .72, drift * .64 + streak * .44 + soil * .20);
	float silt = burn * lee * lie * apron * clear;
	return mix(charcoal, (value * 1.03 + .218) * vec3(1.0, .95, .86), silt * .88);
}

// One view-only finish over the established valley and parcels. Larger undulations
// read at battle distance; the narrower grain still settles down at a low zoom.
vec3 paint_landform(vec3 ground, vec2 p) {
	if (landform == 0) {
		return ground;
	}
	vec2 offset = p - landform_origin;
	float dx = p.x - landmarks.x;
	// Keep the gates, castle court and main road legible. No texture implies an obstacle.
	float road = smoothstep(38.0, 115.0, abs(p.y - road_line(p.x)));
	float core = smoothstep(55.0, 305.0, dx);
	float verge = smoothstep(8.0, 115.0, beyond_field(p));
	float allow = max(core, verge) * road;
	float scale = landform_amount.y;
	vec2 contour = offset / vec2(775.0, 395.0) / scale;
	contour.y += .11 * sin(offset.x * .006) + .055 * sin(offset.x * .017 + offset.y * .006);
	float field = 1.0 - smoothstep(.20, 1.63, length(contour));
	float damp = noise(p * vec2(.0039, .007));
	float crumbs = noise(p * vec2(.044, .077));
	float grain = .69 * damp + .31 * crumbs;
	float strength = landform_amount.x * field * allow;
	float tone = dot(ground, vec3(.30, .55, .15));
	// The scene's own tints, on the meadow's hue and the earth's: a bare tone turned bluish.
	vec3 turf = mix(ground * landform_turf, tone * landform_turf * TURF_HUE, .42);
	vec3 earth = mix(ground * landform_earth, tone * landform_earth * EARTH_HUE, .58);
	float edge = smoothstep(.34, .72, grain);

	if (landform == WATER_LANDFORM) {
		// Flood meadow rather than additional water: peat, straw and subdued rills.
		float ribbon = abs(contour.y + .24 * contour.x);
		float water_mark = 1.0 - smoothstep(.17, .51, ribbon + (damp - .45) * .19);
		float rill = noise(offset * vec2(.014, .045) + 5.3) * 2.0 - 1.0;
		float straw = smoothstep(.50, .86, grain + rill * .10);
		vec3 washed = mix(turf * (.84 + .16 * damp), earth * (1.04 + .08 * crumbs), straw * .75);
		return mix(ground, washed, strength * (.23 + .77 * water_mark));
	}
	if (landform == WORKS_LANDFORM) {
		// Dust and small-scale wear radiate out from the established working yard.
		float track_y = offset.y + .16 * offset.x + 27.0 * sin(offset.x * .003);
		float ruts = 1.0 - smoothstep(1.6, 6.0, abs(abs(track_y) - 8.0));
		float traffic = (1.0 - smoothstep(6.0, 30.0, abs(track_y))) * .48 + ruts * .41;
		float surface = smoothstep(.23, .65, field + (grain - .45) * .70);
		vec3 yard = mix(turf * (.83 + .21 * damp), earth, max(edge * .46, traffic));
		yard *= .93 + .16 * crumbs;
		return mix(ground, yard, strength * surface);
	}
	if (landform == SLOPE_LANDFORM) {
		// Scree tongues follow the existing ridge, keeping the established route open.
		float strata = sin((offset.y + abs(offset.x) * .17 + damp * 123.0) * .034);
		float rock = smoothstep(.16, .72, grain + .19 * strata);
		vec3 shelf = mix(turf * .85, earth * (1.04 + .11 * crumbs), rock);
		return mix(ground, shelf, strength * (.42 + .58 * rock));
	}
	// Under the groves, moss and dead grass follow the canopy in broad lobes.
	float leaves = smoothstep(.31, .69, grain + .09 * sin(contour.y * 13.0 + contour.x * 4.0));
	vec3 floor_tone = mix(turf * (.74 + .27 * damp), earth, leaves * .65);
	return mix(ground, floor_tone, strength * (.56 + .44 * leaves));
}

float brook_course(float y) {
	return brook.y + 26.0 * sin(y * 0.013) + 12.0 * sin(y * 0.041);
}

vec3 paint_brook(vec3 ground, vec2 p) {
	if (brook.x < 0.5) {
		return ground;
	}
	float top = field_rect.y;
	float pond_y = top - brook.z;
	float north = forest_edge(p.x, forest_depth.x, 0.0);
	// The pond fills a hollow: two lobes, coves and a low bank, and the brook widens into it.
	vec2 to_pond = (p - vec2(brook.y, pond_y)) / vec2(112.0, 40.0);
	vec2 lobe = (p - vec2(brook.y + 74.0, pond_y + 15.0)) / vec2(78.0, 27.0);
	float round_it = atan(to_pond.y, to_pond.x);
	float coves = .15 * sin(round_it * 3.0 + brook.y) + .09 * sin(round_it * 5.0 + 1.7);
	float pond = max(1.0 - length(to_pond) + coves, 1.0 - length(lobe));
	pond += (noise(p * 0.028) - 0.5) * 0.45;
	float mouth = 20.0 * smoothstep(110.0, 10.0, pond_y - p.y);
	float stream = brook.w + mouth - abs(p.x - brook_course(p.y)) + (noise(p * 0.06) - 0.5) * 7.0;
	stream = p.y < pond_y && p.y > top - north - 40.0 ? stream : -99.0;
	float wet = max(stream / brook.w, pond);
	// The source, pond and waterline remain at the same coordinates.
	if (field_finish == 1) {
		float mire = smoothstep(-2.65, .07, wet);
		float bank_seed = noise(p * vec2(.041, .059));
		vec3 damp = ground * vec3(.65, .75, .58);
		ground = mix(ground, damp, mire * (.40 + .25 * bank_seed));
	} else if (landform == WATER_LANDFORM) {
		float moss = smoothstep(-2.45, -.05, wet)
			* (.56 + .37 * noise(p * vec2(.088, .14)));
		ground = mix(ground, ground * landform_turf * vec3(.69, .76, .68),
			moss * landform_amount.x);
	}
	if (wet < -0.4) {
		return ground;
	}
	vec3 gravel = texture(paving, p / vec2(112.0, 78.0)).rgb * vec3(.7, .64, .5);
	gravel = mix(gravel, packed_earth(p) * vec3(.62, .66, .55), .7);
	ground = mix(ground, gravel, smoothstep(-0.4, 0.0, wet) * 0.8);
	vec2 uv = p / vec2(190.0, 124.0);
	vec3 current = texture(water, uv + vec2(0.0, battle_seconds * 0.05)).rgb;
	// A country brook: the sky on dark, weedy water, the bed showing at the edges.
	float ripple = dot(current, vec3(.3, .55, .15));
	vec3 shade = vec3(.15, .225, .2) + ripple * vec3(.24, .34, .33);
	shade = mix(gravel * .8, shade, smoothstep(.05, .6, wet));
	if (field_finish == 1) {
		vec3 bed = mix(ground * vec3(.68, .75, .58), gravel * .74, .41);
		vec3 deep = shade * vec3(.9, .94, .92);
		shade = mix(bed, deep, smoothstep(.13, .72, wet));
		float flecks = smoothstep(.53, .81, noise(p * vec2(.067, .121)));
		shade += .033 * flecks * smoothstep(.18, .74, wet);
	} else if (landform == WATER_LANDFORM) {
		vec3 bottom = mix(ground * vec3(.70, .76, .57), gravel * landform_earth * .72, .46);
		vec3 deep = shade * vec3(.92, .97, .93);
		shade = mix(bottom, deep, smoothstep(.08, .67, wet));
	}
	return mix(ground, shade, smoothstep(0.0, 0.25, wet));
}

// How deep [param p] lies on the streets: x on laid stone, y on the cart tracks outside, both
// as px inside the edge (negative beyond it).
vec2 on_ways(vec2 p) {
	vec2 deep = vec2(-1.0e4);
	for (int i = 0; i < 28; i++) {
		if (i >= way_count) {
			break;
		}
		vec2 a = ways[i].xy;
		vec2 along = ways[i].zw - a;
		vec2 from = p - a;
		float t = clamp(dot(from, along) / max(dot(along, along), 1.0), 0.0, 1.0);
		vec2 off = from - along * t;
		// A street keeps its width on the ground, so it is narrower where it crosses the screen.
		float reach = length(off * vec2(1.0, 1.0 / DEPTH));
		float width = way_widths[i];
		if (width > 0.0) {
			deep.x = max(deep.x, width - reach);
		} else {
			deep.y = max(deep.y, -width - reach);
		}
	}
	return deep;
}

// The country's roads: the main one, the cart tracks of the farms and villages (`ways`, given
// as [param deep] px inside their edge) and the lanes between them.
vec3 paint_tracks(vec3 ground, vec2 p, float deep) {
	if (way_count > 0) {
		ground = paint_road(ground, p, 20.0 - deep, 16.0, 1.0);
	}
	for (int i = 0; i < 4; i++) {
		if (i >= lane_count) {
			break;
		}
		vec2 from = side_lanes[i].xy;
		vec2 to = side_lanes[i].zw;
		float t = (p.y - from.y) / (to.y - from.y);
		if (t < -.05 || t > 1.05) {
			continue;
		}
		float bow = lane_bends[i].x;
		float s = clamp(t, 0.0, 1.0);
		float turn = sin(s * 3.14159);
		float middle = mix(from.x, to.x, s * s * (3.0 - 2.0 * s))
			+ (bow * turn + 9.0 * sin(p.y * .021)) * turn;
		// How far across the lane, not along the screen: a slanting lane keeps its width.
		float slope = ((to.x - from.x) * 6.0 * s * (1.0 - s)
			+ bow * 3.14159 * sin(s * 6.28318)) / (to.y - from.y);
		float across = (p.x - middle) / sqrt(1.0 + slope * slope);
		float ends = smoothstep(-.02, .0, t) * (1.0 - smoothstep(1.0, 1.02, t));
		ends *= 1.0 - lane_bends[i].y * smoothstep(.45, .95, t + (noise(p * .03) - .5) * .3);
		// Carts cut the corner: the lane opens out where it joins a road.
		float corner = min(abs(p.y - from.y), abs(p.y - to.y) + 60.0 * lane_bends[i].y);
		float wide = 14.0 + 40.0 * pow(clamp(1.0 - (corner - 14.0) / 44.0, 0.0, 1.0), 2.0);
		ground = paint_road(ground, p, across, wide, ends);
	}
	float local = p.x - landmarks.x;
	float start = local < 0.0 ? smoothstep(-40.0, 10.0, field_rect.x - p.x)
		: smoothstep(300.0, 430.0, local);
	return paint_road(ground, p, p.y - road_line(p.x), 22.0, start);
}

// Which trees grow here: CountrysideWilds.company().
float stand_of(vec2 p) {
	return 0.62 * sin(p.x * 0.0027 + woods_turn)
		+ 0.5 * sin(p.y * 0.0063 - p.x * 0.0013 + woods_turn * 2.3);
}

// How far inside a glade a point lies (CountrysideWilds.glade_reach).
float glade_reach(vec4 g, vec2 p) {
	vec2 half_size = vec2(g.z, abs(g.w));
	vec2 off = (p - g.xy) / half_size;
	float turn = atan(off.y, off.x);
	float ragged = 1.0 + 0.13 * sin(turn * 3.0 + g.x) + 0.08 * sin(turn * 5.0 + g.y);
	return (ragged - length(off)) * half_size.y;
}

// A still pool in a glade, lilies on it.
vec3 paint_pools(vec3 ground, vec2 p) {
	for (int i = 0; i < 4; i++) {
		if (i >= glade_count || glades[i].w > 0.0) {
			continue;
		}
		vec4 g = glades[i];
		float wet = glade_reach(vec4(g.x, g.y, g.z * .56, g.w * .56), p) / (abs(g.w) * .3);
		wet += (noise(p * .06) - .5) * .35;
		ground *= 1.0 - .42 * smoothstep(-.7, .0, wet);
		vec3 sky = texture(water, p / vec2(210.0, 136.0) + vec2(battle_seconds * .004)).rgb;
		vec3 shade = vec3(.10, .155, .14) + dot(sky, vec3(.3, .55, .15)) * vec3(.2, .3, .3);
		shade = mix(ground * .7, shade, smoothstep(.0, .5, wet));
		vec2 cell = floor(p / vec2(11.0, 7.0));
		vec2 at = fract(p / vec2(11.0, 7.0)) - .5 - .2 * vec2(sin(cell.x * 2.1 + cell.y), cos(cell.y * 1.7));
		float lily = step(.62, noise(cell * .73 + 3.0)) * (1.0 - smoothstep(.27, .33, length(at)));
		shade = mix(shade, vec3(.30, .40, .17), lily * smoothstep(.1, .3, wet) * .9);
		ground = mix(ground, shade, smoothstep(-.05, .12, wet));
	}
	return ground;
}

// How deep a point lies in the woods round the map (projected px; negative in the open):
// CountrysideLayout.woods_at keeps the same line. The road goes in through a glade that
// narrows and wanders, and closes with the canopy's own edge.
float woods_depth(vec2 p) {
	vec2 field_end = field_rect.xy + field_rect.zw;
	float west = field_rect.x - p.x;
	float east = p.x - field_end.x;
	// East of the keep's farmland the woods close in on the approach.
	float wild = 1.0 - (1.0 - wild_depth) * smoothstep(2500.0, 3700.0, p.x);
	float wood = field_rect.y - p.y - forest_edge(p.x, forest_depth.x, 0.0) * wild;
	wood = max(wood, p.y - field_end.y - forest_edge(p.x, forest_depth.y, 1.0) * wild);
	float into = max(west - forest_edge(p.y, forest_depth.z, 2.0),
		east - forest_edge(p.y, forest_depth.w, 3.0));
	float side = p.y < road_line(p.x) ? 0.0 : 2.1;
	float glade = mix(112.0, 62.0, smoothstep(0.0, 420.0, into))
		+ 20.0 * sin(p.x * 0.0123 + side) + 11.0 * sin(p.x * 0.031 + side * 2.0);
	float beside = abs(p.y - road_line(p.x)) - glade;
	wood = max(wood, min(into, beside));
	for (int i = 0; i < 4; i++) {
		if (i < glade_count) {
			wood = min(wood, -glade_reach(glades[i], p));
		}
	}
	return wood;
}

vec3 paint_outskirts(vec3 ground, vec2 p, float cart, out float woods) {
	vec3 meadow = ground;
	ground = paint_parcels(ground, p);
	if (brook.x > 0.5) {
		// The fields leave the brook its banks.
		float bank = abs(p.x - brook_course(p.y)) - brook.w - 26.0 + (noise(p * 0.05) - 0.5) * 16.0;
		float runs = step(p.y, field_rect.y - brook.z + 60.0);
		ground = mix(ground, meadow, runs * (1.0 - smoothstep(-8.0, 6.0, bank)));
	}
	ground = paint_landform(ground, p);
	ground = paint_brook(ground, p);
	ground = paint_tracks(ground, p, cart);
	ground = paint_pools(ground, p);
	float wood = woods_depth(p);
	// The outline breaks round the crowns.
	wood += (noise(p * 0.047) - 0.5) * 22.0 + (noise(p * 0.013) - 0.5) * 24.0;
	// The wood's edge shades the meadow before it.
	ground *= 1.0 - 0.2 * smoothstep(-80.0, -8.0, wood) * (1.0 - smoothstep(-8.0, 10.0, wood));
	if (wood > -40.0) {
		// Two offset samples of the one tile, blended by slow noise, so its period never shows.
		vec2 tile_uv = p / vec2(384.0, 256.0);
		vec3 trees = texture(forest, tile_uv).rgb;
		vec3 other = texture(forest, tile_uv * 0.83 + vec2(0.37, 0.61)).rgb;
		float blend = smoothstep(0.35, 0.65, noise(p * 0.0021));
		trees = mix(trees, other, blend);
		if (woods_mixed > 0.5) {
			// Stands of other trees; where two kinds meet, single crowns mingle.
			float kin = stand_of(p) + (noise(p * 0.031) - 0.5) * 0.8 + (noise(p * 0.009) - 0.5) * 0.3;
			vec2 near_uv = tile_uv + vec2(0.13, 0.29);
			trees = mix(trees, texture(forest_second, near_uv).rgb, smoothstep(0.32, 0.40, kin));
			trees = mix(trees, texture(forest_third, tile_uv + vec2(0.57, 0.71)).rgb, smoothstep(0.32, 0.40, -kin));
		}
		trees *= (0.86 + 0.26 * noise(p * 0.0057));
		trees *= mix(vec3(1.0), outskirts_tint, 0.5);
		// The edge of the wood stands in sun; deeper in, the canopy closes and darkens.
		float deep = smoothstep(60.0, 520.0, wood);
		trees *= 1.0 - 0.28 * deep;
		// The woods grow over rolling ground: its hollows and spurs show through the canopy.
		trees *= clamp(1.0 + rolling_light(p * 0.8) * 4.5 * smoothstep(-10.0, 120.0, wood), 0.82, 1.16);
		// The gaps between the outermost crowns stay meadow: the edge is made of trees.
		float crowns = smoothstep(.1, .3, dot(trees, vec3(.3, .55, .15)));
		float lies = smoothstep(-12.0, 4.0, wood - (1.0 - crowns) * 34.0);
		ground = mix(ground, trees, lies);
	}
	woods = smoothstep(-30.0, 14.0, wood);
	float far = smoothstep(260.0, 1100.0, wood);
	ground = mix(ground, vec3(0.10, 0.13, 0.11), far * 0.85);
	return ground;
}


// How far a point is ground within the castle's walls.
float within_court(vec2 p) {
	vec2 inside = min(p - court_rect.xy, court_rect.zw - p);
	if (court_strips > 0) {
		float strip = (p.x - court_rect.x) / (court_rect.z - court_rect.x) * float(court_strips);
		vec2 lines = court_lines[clamp(int(strip), 0, court_strips - 1)];
		inside.y = min(p.y - lines.x, lines.y - p.y);
	}
	return smoothstep(-6.0, 4.0, min(inside.x, inside.y));
}

// How far a point lies in the court's beds of turf: the trees' and the homes' gardens.
float in_greens(vec2 p, float roughness) {
	float deep = 0.0;
	for (int i = 0; i < 40; i++) {
		if (i >= court_green_count) {
			break;
		}
		vec4 bed = court_greens[i];
		float edge = 1.0 - length((p - bed.xy) / bed.zw);
		float ragged = (noise(p * .045) - .5) * .62 + (noise(p * .14) - .5) * .26;
		deep = max(deep, smoothstep(-.02, .16, edge + ragged * step(30.0, bed.z)));
	}
	return deep;
}

// The turf left in a cobbled court: a verge under the walls, broken by the stones.
float in_verge(vec2 p, float drift) {
	vec2 inside = min(p - court_rect.xy, court_rect.zw - p);
	if (court_strips > 0) {
		float strip = (p.x - court_rect.x) / (court_rect.z - court_rect.x) * float(court_strips);
		vec2 lines = court_lines[clamp(int(strip), 0, court_strips - 1)];
		inside.y = min(p.y - lines.x, lines.y - p.y);
	}
	return 1.0 - smoothstep(14.0, 46.0, min(inside.x, inside.y) - (drift - .5) * 46.0);
}

// The ground of a castle's court (0.41.0): cobbled from wall to wall, worn down to the earth
// in places, with turf under the walls and in the gardens, and the streets' larger flags.
vec3 paint_castle(vec3 ground, vec2 p, vec3 turf, vec2 deep, float roughness) {
	float court = within_court(p);
	deep += (noise(p * 0.053) - 0.5) * 9.0;
	float drift = noise(p * vec2(.0052, .0078)) * .65 + noise(p * vec2(.017, .024)) * .35;
	vec3 blades = texture(grass, p / vec2(237.0, 184.0)).rgb;
	vec3 lawn = mix(turf, blades * vec3(.95, 1.0, .86), .34);
	lawn *= mix(vec3(.84, .93, .84), vec3(1.07, 1.03, .92), smoothstep(.25, .75, drift));
	vec3 earth = texture(track, p / vec2(181.0, 116.0)).rgb * vec3(1.06, 1.0, .88);
	// The muster ground between the keep and the front gates.
	vec2 field = (p - vec2(mix(landmarks.z, court_rect.z, .62), (court_rect.y + court_rect.w) * .5))
		/ vec2(250.0, 250.0);
	float trodden = (1.0 - smoothstep(.35, 1.0, length(field))) * smoothstep(.34, .62, drift) * .6;
	float shoulder = smoothstep(-34.0, 0.0, deep.x) * (.35 + .4 * smoothstep(.35, .7, drift));
	lawn = mix(lawn, earth, max(trodden * .4, shoulder * .6));
	float green = court > 0.0 ? max(in_greens(p, roughness), in_verge(p, drift)) : 0.0;
	// The town's cobbles: smaller, darker setts than the streets', bedded in trodden earth.
	float patchy = noise(p * vec2(.019, .027) + 7.0);
	vec3 bed = mix(mix(earth, vec3(dot(earth, vec3(.33))), .45) * .84, lawn, green);
	float setts = court * (1.0 - green) * (.98 - .3 * smoothstep(.66, .95, patchy));
	vec3 shade = mix(vec3(.83, .815, .78), vec3(1.0, .965, .895), smoothstep(.22, .78, drift));
	bed = lay_stones(bed, p + 31.0, vec2(158.0, 68.0), shade, setts);
	ground = mix(ground, bed, court);
	float worn = noise(p * 0.031);
	float cover = smoothstep(-5.0, 5.0, deep.x) * (1.0 - worn * .22);
	return lay_stones(ground, p, vec2(246.0, 106.0), vec3(1.06, 1.04, 0.96), cover);
}

void fragment() {
	// One meadow lies under everything; the season grades it, the scene's finishes, fields,
	// roads, woods and water are laid over it.
	vec3 ground = meadow_at(field_position);
	vec3 turf = ground;
	vec2 ground_w = vec2(field_position.x, field_position.y / DEPTH);
	// Paving and packed earth meet inside the footprint of the gate's stone sill.
	vec2 local = field_position - landmarks.xy;
	float rough = 2.9 * sin(local.x * .052) + 2.15 * sin(local.x * .142 + local.y * .07);
	ground = paint_meadow(ground, field_position, local, rough);
	if (field_finish == 1) {
		ground = paint_mill_verge(ground, field_position, local);
	}
	float luma = dot(ground, vec3(0.3, 0.59, 0.11));
	ground = mix(ground, vec3(luma), field_grade.w) * field_grade.rgb;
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
	if (way_count > 0) {
		lane = 0.0;
	}
	ground = mix(ground, ground * vec3(.83, .82, .75),
		max(shoulder * .44, lane * wall_limit * .45));
	float stone_cover = max(max(max(causeway * 1.0, lip * 1.15), keep_court * .78),
		lane * wall_limit * (.58 + .14 * wear));
	if (way_count > 0) {
		stone_cover = causeway * step(0.0, local.x);
	}
	ground = lay_stones(ground, local, vec2(246.0, 106.0), vec3(1.1, 1.06, .95), stone_cover);
	vec2 deep = on_ways(field_position);
	if (way_count > 0) {
		ground = paint_castle(ground, field_position, turf * field_grade.rgb, deep, rough);
	}
	ground = paint_court(ground, field_position, rough);
	float woods = 0.0;
	vec3 castle = ground;
	ground = paint_outskirts(ground, field_position, deep.y, woods);
	if (way_count > 0) {
		// The rooms of the side walls lie past the field's painted band.
		float within = within_court(field_position);
		ground = mix(ground, castle, within);
		woods *= 1.0 - within;
	}
	if (ground_cover.x >= 0.0) {
		// Past the field the cover lies thicker (no troops trample it) but only dusts the trees;
		// on the road it is trodden into slush.
		float out_there = smoothstep(0.0, 160.0, beyond_field(field_position));
		float share = mix(ground_cover.y, min(1.0, ground_cover.y * 1.4 + 0.15), out_there);
		float lie = cover_lie(field_position, share, out_there);
		lie *= (1.0 - 0.75 * woods) * (1.0 - 0.7 * max(causeway, shoulder * 0.6));
		vec3 cover = crop(int(ground_cover.x), ground_w / 256.0);
		if (field_finish == 2) {
			vec3 soot = paint_burnt_copse(ground, cover, field_position, local, lie);
			ground = mix(soot, mix(ground, cover, lie), max(woods, causeway));
		} else {
			ground = mix(ground, cover, lie);
		}
	}
	ground = paint_moat(ground, field_position, landmarks.y, rough, woods);
	ground = paint_front(ground, field_position, landmarks.y, rough, woods);
	// A broad, slow-moving shadow crosses the meadow without changing the shapes of its details.
	float cloud = field_position.x * 0.004 + field_position.y * 0.009;
	ground *= 1.0 - 0.063 * smoothstep(0.24, 0.93, sin(cloud - battle_seconds * 0.19));
	COLOR = vec4(ground, 1.0);
}
