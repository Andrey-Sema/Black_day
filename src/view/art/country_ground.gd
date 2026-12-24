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
## A lane without a farm road to join runs this far past the field and fades into the grass.
const LANE_OUT: float = 150.0
## Lanes leave the main road this far from the gate, north and south, and bow sideways.
const FORKS := Vector2(1980.0, 1760.0)
const BOW: float = 70.0
## A lane tries forks this much further along, and bows to either side, to pass the crops by.
const FORK_STEP: float = 170.0
const FORK_TRIES: int = 7
## The painted outline of the woods wavers this much round woods_at (projected px).
const RAGGED: float = 24.0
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
		var share := s * s * (3.0 - 2.0 * s) * 0.5 + s * 0.5
		return lerpf(from.x, to.x, share) + bow * sin(s * PI) + 9.0 * sin(y * 0.021)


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
	return maxf(wood, minf(into, absf(spot.y - road_y(plan, spot.x)) - glade(plan, spot, into)))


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
		var edge := plan.field.position.y - LANE_OUT if north else plan.field.end.y + LANE_OUT
		var to := Vector2(minf(fork + 560.0, plan.field.end.x - 120.0), edge)
		var fade := 1.0
		if ends.size() == 2:
			to = ends[1]
			fork = to.x - 760.0
			fade = 0.0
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
	for item in plan.items:
		var low := item.sheet in ["trees", "small", "fences"]
		if low and CountrysideDetails._in_brook(plan, item.foot):
			continue
		if low and woods_at(plan, item.foot) > CountrysideLayout.TREE_INTO:
			continue
		if not low or road_gap(plan, item.foot) > (10.0 if item.sheet == "fences" else 16.0):
			kept.append(item)
	plan.items = kept


## The west and the east end of the farm road on one side of the field, projected (empty: the
## countryside has none there).
static func _road_ends(plan: CountrysideLayout.Plan, north: bool) -> PackedVector2Array:
	var west := Vector2.INF
	var east := -Vector2.INF
	for way in plan.roads:
		for end: Vector2 in [way.from, way.to]:
			var at := BattleSpace.project(end)
			if (at.y < plan.gate.y) != north:
				continue
			if at.x < west.x:
				west = at
			if at.x > east.x:
				east = at
	if not west.is_finite() or not east.is_finite():
		return PackedVector2Array()
	return PackedVector2Array([west, east])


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
