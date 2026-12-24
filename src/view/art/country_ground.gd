class_name CountryGround
extends RefCounted
## The lie of the land as the ground shader paints it (stonewatch_ground.gdshader), for
## everything that is laid out on it: where the main road and its side lanes run, how deep a
## point lies in the woods, whether something may stand there. One answer for the flowers, the
## trees, the animals and the farms, so nothing grows on a road, a canopy or a field of corn.

## Half the width of the main road, and of a side lane (projected px).
const ROAD: float = 22.0
const LANE: float = 14.0
## The shader takes this many side lanes.
const MOST_LANES: int = 4
## A lane without a farm road to join runs on into the woods this deep.
const LANE_INTO: float = 50.0
## Lanes leave the main road this far from the gate, north and south, and bow sideways.
const FORKS := Vector2(1980.0, 1760.0)
const BOW: float = 70.0
## A lane tries forks this much further along, and bows to either side, to pass the crops by.
const FORK_STEP: float = 170.0
const FORK_TRIES: int = 7
## The painted outline of the woods wavers this much round woods_at (projected px).
const RAGGED: float = 24.0
## A farm road runs on from its last bend to the woods, by steps (field px).
const ROAD_STEP: float = 60.0
const ROAD_STEPS: int = 34
## Half the pond's size with its banks, the brook's bank, and the narrowest field left beside
## the water (projected px).
const POND := Vector2(150.0, 58.0)
const BANK: float = 26.0
const LEAST_FIELD: float = 120.0
## A crown reaches about this far above the foot of its tree, and half as far aside.
const CROWN := Vector2(46.0, 118.0)


## One side lane: from the main road to a farm road, how it bows, how much it fades out.
class Lane:
	var from: Vector2
	var to: Vector2
	var bow: float
	var fade: float

	func _init(p_from: Vector2, p_to: Vector2, p_bow: float, p_fade: float) -> void:
		from = p_from
		to = p_to
		bow = p_bow
		fade = p_fade

	## The middle of the lane at height [param y] (the shader's paint_tracks).
	func at(y: float) -> float:
		var s := clampf((y - from.y) / (to.y - from.y), 0.0, 1.0)
		var turn := sin(s * PI)
		var wave := (bow * turn + 9.0 * sin(y * 0.021)) * turn
		return lerpf(from.x, to.x, s * s * (3.0 - 2.0 * s)) + wave


## The main road's middle at [param x] (projected y): the shader's road_line().
static func road_y(plan: CountrysideLayout.Plan, x: float) -> float:
	var local := x - plan.gate.x
	if local < 0.0:
		return CountrysideVillage.road_y(plan.field, plan.gate.y, x)
	var winding := 44.0 * sin(local * 0.0019 - 0.6) + 13.0 * sin(local * 0.0058 + 1.1)
	winding *= smoothstep(300.0, 1200.0, local)
	if int(plan.front.x) == 1:
		winding *= smoothstep(120.0, 520.0, absf(x - plan.front.y))
	return plan.gate.y + 32.0 * smoothstep(22.0, 387.0, local) + winding


## How deep [param spot] lies in the woods (projected px, negative in the open): the shader's
## woods_depth(). The painted edge wavers RAGGED px round it.
static func woods_at(plan: CountrysideLayout.Plan, spot: Vector2) -> float:
	var field := plan.field
	var wild := CountrysideLayout.wildness(plan, spot.x)
	var wood := field.position.y - spot.y
	wood -= CountrysideLayout.forest_edge(plan, spot.x, 0) * wild
	var south := spot.y - field.end.y
	wood = maxf(wood, south - CountrysideLayout.forest_edge(plan, spot.x, 1) * wild)
	var into := into_side_woods(plan, spot)
	wood = maxf(wood, minf(into, absf(spot.y - road_y(plan, spot.x)) - glade(plan, spot, into)))
	for each in plan.glades:
		wood = minf(wood, -CountrysideWilds.glade_reach(each, spot))
	return wood


## How far past the edge of the western or the eastern woods a point lies, the road's glade
## apart.
static func into_side_woods(plan: CountrysideLayout.Plan, spot: Vector2) -> float:
	var west := plan.field.position.x - spot.x
	var east := spot.x - plan.field.end.x
	return maxf(
		west - CountrysideLayout.forest_edge(plan, spot.y, 2),
		east - CountrysideLayout.forest_edge(plan, spot.y, 3)
	)


## Half the width of the glade the road runs through, [param into] px inside the woods.
static func glade(plan: CountrysideLayout.Plan, spot: Vector2, into: float) -> float:
	var side := 0.0 if spot.y < road_y(plan, spot.x) else 2.1
	return (
		lerpf(112.0, 62.0, smoothstep(0.0, 420.0, into))
		+ 20.0 * sin(spot.x * 0.0123 + side)
		+ 11.0 * sin(spot.x * 0.031 + side * 2.0)
	)


## The lanes that leave the main road for the farm roads north and south of the field (and,
## round a castle with an enemy on both sides, from the western road too).
static func lanes_of(plan: CountrysideLayout.Plan) -> Array[Lane]:
	var lanes: Array[Lane] = []
	var kind := int(plan.front.x)
	if kind == 3:
		return lanes  # a pass: no way up its slopes
	for north: bool in [true, false]:
		if kind == 2 and not north:
			continue  # the sea
		var ends := _road_ends(plan, north)
		var sign := -1.0 if north else 1.0
		var fork := plan.gate.x + (FORKS.x if north else FORKS.y)
		var to := Vector2(minf(fork + 560.0, plan.field.end.x - 120.0), 0.0)
		var out := CountrysideLayout.forest_edge(plan, to.x, 0 if north else 1)
		out = out * CountrysideLayout.wildness(plan, to.x) + LANE_INTO
		to.y = plan.field.position.y - out if north else plan.field.end.y + out
		var fade := 0.0
		if ends.size() == 2:
			to = ends[1]
			fork = to.x - 760.0
		if not _crosses_water(plan, fork, to.x):
			lanes.append(_clear_lane(plan, fork, to, sign, fade))
		if ends.size() == 2 and plan.keep_span.is_finite():
			var back := ends[0].x - 520.0
			var gate := Vector2(back, plan.keep_span.z)
			lanes.append(Lane.new(gate, ends[0], -BOW, 0.0))
	return lanes


## The lane to [param to] that crosses the least cropland: from the fork nearest to
## [param fork].
static func _clear_lane(
	plan: CountrysideLayout.Plan, fork: float, to: Vector2, sign: float, fade: float
) -> Lane:
	var best: Lane = null
	var least := INF
	for i in FORK_TRIES:
		var step := ceilf(i * 0.5) * (1.0 if i % 2 == 1 else -1.0)
		var x := fork + step * FORK_STEP
		for bend: float in [BOW, -BOW, BOW * 3.0, -BOW * 3.0, BOW * 5.5, -BOW * 5.5]:
			var end := to if fade <= 0.0 else to + Vector2(step * FORK_STEP, 0.0)
			var lane := Lane.new(Vector2(x, road_y(plan, x)), end, bend * sign, fade)
			var cost := i * 0.4 + absf(bend) / BOW * 0.2
			for k in 40:
				var y := lerpf(lane.from.y, end.y, k / 39.0)
				if CountrysideDetails._on_parcel(plan, Vector2(lane.at(y), y), -LANE - 6.0):
					cost += 3.0
			if cost < least:
				least = cost
				best = lane
	return best


## Takes the trees, bushes and fences off the lanes that were laid through them, out of the
## brook and off the canopy of the woods.
static func clear(plan: CountrysideLayout.Plan) -> void:
	var kept: Array[CountrysideLayout.Item] = []
	var hedges := (
		EnvironmentKit.cells("fences", "hedge_x") + EnvironmentKit.cells("fences", "hedge_y")
	)
	for item in plan.items:
		var inside := func(close: Rect2) -> bool: return close.has_point(item.foot)
		if item.sheet == "fences" and item.cell in hedges and plan.closes.any(inside):
			continue
		var low := item.sheet in ["trees", "small", "fences", "yard"]
		if low and CountrysideDetails._in_brook(plan, item.foot):
			continue
		if low and woods_at(plan, item.foot) > CountrysideLayout.TREE_INTO:
			continue
		if (
			not low
			or road_gap(plan, item.foot) > (10.0 if item.sheet in ["fences", "yard"] else 16.0)
		):
			kept.append(item)
	plan.items = kept


## On a two-front field the western woods reach the field's edge: farm props of the long
## bands that ran on west past it (fences, scarecrows, stones) would stand in the trees, and the
## long edges' tree lines would run on over the canopy.
static func clear_west_woods(plan: CountrysideLayout.Plan) -> void:
	var field := plan.field
	var open := func(item: CountrysideLayout.Item) -> bool:
		var edge := field.position.x - CountrysideLayout.forest_edge(plan, item.foot.y, 2)
		if item.sheet == "trees":
			return item.foot.x >= edge - CountrysideLayout.VERGE * 2.0
		if woods_at(plan, item.foot) < -CountrysideLayout.VERGE:
			return true
		return item.foot.x >= edge + CountrysideLayout.VERGE
	plan.items.assign(plan.items.filter(open))
	plan.details.assign(plan.details.filter(open))


## The west and the east end of the farm road on one side of the field, projected (empty: the
## countryside has none there).
static func _road_ends(plan: CountrysideLayout.Plan, north: bool) -> PackedVector2Array:
	var side := "north" if north else "south"
	if not plan.anchors.has("road west " + side):
		return PackedVector2Array()
	return PackedVector2Array(
		[plan.anchors["road west " + side], plan.anchors["road east " + side]]
	)


## Where a farm road that ends at [param end] (field px), coming from [param from], goes on to:
## under the trees, or as far as the country is dry.
static func lead_on(plan: CountrysideLayout.Plan, from: Vector2, end: Vector2) -> Vector2:
	var way := Vector2(signf(end.x - from.x), 0.12 * signf(end.y - from.y)) * ROAD_STEP
	var at := end
	for i in ROAD_STEPS:
		var next := at + way
		if CountrysideLayout.in_water(plan, BattleSpace.project(next), plan.front):
			break
		at = next
		if woods_at(plan, BattleSpace.project(at)) > LANE_INTO:
			break
	return at


## The part of a field of [param size] at [param centre] (projected px) that keeps off the
## brook and its pond: the larger side of the water, or nothing (no area).
static func off_water(plan: CountrysideLayout.Plan, centre: Vector2, size: Vector2) -> Rect2:
	var area := Rect2(centre - size * 0.5, size)
	if plan.brook.x < 0.5:
		return area
	var pond := Vector2(plan.brook.y, plan.field.position.y - plan.brook.z)
	var wet := Rect2(pond - POND, POND * 2.0)
	if area.position.y < pond.y:
		var y := area.position.y
		while y < minf(area.end.y, pond.y):
			var x := CountrysideDetails.brook_x(plan, y)
			var across := Rect2(x - plan.brook.w - BANK, y, (plan.brook.w + BANK) * 2.0, 1.0)
			wet = across if not wet.intersects(area) else wet.merge(across)
			y += 12.0
	if not wet.intersects(area):
		return area
	var west := wet.position.x - area.position.x
	var east := area.end.x - wet.end.x
	if maxf(west, east) < LEAST_FIELD:
		return Rect2()
	if west > east:
		return Rect2(area.position, Vector2(west, size.y))
	return Rect2(wet.end.x, area.position.y, east, size.y)


## Reeds, stones and a willow or two round the pond and down the brook's banks.
static func dress_water(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, scene: CountryScene
) -> void:
	if plan.brook.x < 0.5:
		return
	var pond := Vector2(plan.brook.y, plan.field.position.y - plan.brook.z)
	for i in 17:
		var turn := i * TAU / 17.0 + rng.randf_range(-0.12, 0.12)
		if rng.randf() < 0.3 or absf(turn - PI * 1.5) < 0.25:
			continue  # open bank, and the brook's mouth
		var spot := pond + Vector2(cos(turn), sin(turn)) * POND * rng.randf_range(0.92, 1.04)
		if road_gap(plan, spot) > 8.0 and not plan.field.has_point(spot):
			CountrysideSets._small(plan, rng, "reeds" if i % 4 else "boulder", spot).size = 0.85
	var y := pond.y - 70.0
	while y > pond.y - 520.0:
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var spot := Vector2(CountrysideDetails.brook_x(plan, y) + side * (plan.brook.w + 9.0), y)
		if road_gap(plan, spot) > 12.0 and woods_at(plan, spot) < 0.0:
			CountrysideSets._small(plan, rng, "reeds", spot).size = rng.randf_range(0.6, 0.85)
			if rng.randf() < 0.2 and scene.season != "ash":
				CountrysideSets._tree(plan, rng, spot + Vector2(side * 34.0, 6.0), ["willow"], 0.8)
		y -= rng.randf_range(26.0, 58.0)


static func _crosses_water(plan: CountrysideLayout.Plan, from: float, to: float) -> bool:
	if int(plan.front.x) != 1:
		return false
	var reach := plan.front.z + 170.0
	return maxf(from, to) > plan.front.y - reach and minf(from, to) < plan.front.y + reach


## How far [param spot] lies from the nearest road's edge (projected px; negative on one).
static func road_gap(plan: CountrysideLayout.Plan, spot: Vector2) -> float:
	var gap := absf(spot.y - road_y(plan, spot.x)) - ROAD
	for lane in plan.lanes:
		if spot.y > minf(lane.from.y, lane.to.y) and spot.y < maxf(lane.from.y, lane.to.y):
			# A lane slants: the sideways distance overstates the gap by at most this much.
			var lean := absf(lane.at(spot.y + 4.0) - lane.at(spot.y - 4.0)) / 8.0
			var across := absf(spot.x - lane.at(spot.y)) / sqrt(1.0 + lean * lean)
			gap = minf(gap, across - LANE)
	if not plan.roads.is_empty():
		var ground := spot / Vector2(1.0, BattleSpace.DEPTH)
		gap = minf(gap, CastleWays.distance(plan.roads, ground))
	return gap


## Whether a beast may graze at [param spot]: open ground, no crop, no road, and no crown,
## house or fence that the animal, drawn over the scenery, would seem to stand on.
static func grazes(plan: CountrysideLayout.Plan, spot: Vector2) -> bool:
	if woods_at(plan, spot) > -RAGGED - 30.0 or CountrysideLayout.in_water(plan, spot, plan.front):
		return false
	if CountrysideDetails._on_parcel(plan, spot, -6.0):
		return false
	for item in plan.items:
		if item.cell < 0 or item.size <= 0.0:
			continue
		var away := item.foot - spot
		var cover := Vector2(26.0, 20.0)
		match item.sheet:
			"trees":
				cover = CROWN * item.size
			"buildings", "village", "landmarks":
				cover = Vector2(72.0, 96.0) * item.size
		if absf(away.x) < cover.x and away.y > -8.0 and away.y < cover.y:
			return false
	return true


## Moves every herd animal of [param plan] to open ground near its place; one without any
## goes.
static func settle_herds(plan: CountrysideLayout.Plan) -> void:
	var settled: Array[Vector3] = []
	for beast in plan.herds:
		if beast.z >= CountrysideYards.PIG:  # a yard's own, placed there
			settled.append(beast)
			continue
		var home := Vector2(beast.x, beast.y)
		for step in 40:
			# A widening spiral, flat like the ground it lies on.
			var turn := step * 2.4
			var reach := 11.0 * sqrt(float(step)) * 3.0
			var spot := home + Vector2(cos(turn), sin(turn) * 0.6) * reach
			var crowded := settled.any(
				func(other: Vector3) -> bool:
					return Vector2(other.x - spot.x, (other.y - spot.y) * 2.0).length() < 17.0
			)
			if not crowded and grazes(plan, spot):
				settled.append(Vector3(spot.x, spot.y, beast.z))
				break
	plan.herds = settled
