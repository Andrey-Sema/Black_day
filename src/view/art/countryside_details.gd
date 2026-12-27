class_name CountrysideDetails
extends RefCounted
## Ground detail over the field and the countryside: tufts of grass, flowers in drifts, dry
## grass, pebbles, ferns, thistles, molehills, mushrooms (the "details" kit sheet). All of it is
## ankle-high, so it may stand on the field: it never hides troops or reads as cover. Past the
## field it lies thicker, with lone trees and bushes in the pasture and undergrowth along the
## edge of the woods. Laid out once per scene; FastNoiseLite only shapes the drifts.

## Grid of the scatter (projected px): one chance of a detail per cell.
const FIELD_CELL := Vector2(70.0, 46.0)
## How far north and south of the field the detail runs (projected px).
const OUTSIDE_REACH: float = 900.0
const OUTSIDE_CELL := Vector2(60.0, 40.0)
## Most details a cell's clump holds, in the field and past it.
const FIELD_CLUMP: float = 2.6
const OUTSIDE_CLUMP: float = 3.4
## Trees and bushes keep this far off the field (projected px): they stand taller than a soldier.
const TALL_CLEAR: float = 20.0
## The road through a court without streets stays clear of grass (projected px).
const ROAD_CLEAR: float = 46.0
## Grass and flowers keep this far off the edge of a road and this deep in open country off
## the painted edge of the woods (projected px).
const VERGE_CLEAR: float = 5.0
const WOODS_CLEAR: float = 30.0
## Details by season: kit prop and weight; "lush" drifts take the first entries, "dry" the last.
const MIX: Dictionary[String, Array] = {
	"summer":
	[
		["flowers", 2.3],
		["grass", 10.0],
		["thistle", 0.6],
		["molehill", 0.6],
		["pebbles", 1.4],
		["dry_grass", 2.0],
	],
	"autumn":
	[
		["mushrooms", 1.0],
		["fern", 1.2],
		["grass", 4.0],
		["twigs", 1.0],
		["pebbles", 1.0],
		["dry_grass", 8.0],
	],
	"winter":
	[
		["snowy_grass", 8.0],
		["twigs", 1.0],
		["pebbles", 1.0],
		["dry_grass", 0.8],
	],
	"ash":
	[
		["ash_grass", 8.0],
		["twigs", 2.0],
		["rocks", 1.0],
		["pebbles", 2.0],
	],
}
## Details on a slope (a pass's mountainside, a hill keep's glacis): stone and tough grass.
const STONY: Dictionary[String, Array] = {
	"summer":
	[["dry_grass", 3.0], ["grass", 2.0], ["pebbles", 3.0], ["rocks", 2.0], ["thistle", 0.6]],
	"autumn": [["dry_grass", 3.0], ["twigs", 1.0], ["pebbles", 3.0], ["rocks", 2.0]],
	"winter": [["snowy_grass", 3.0], ["pebbles", 2.0], ["rocks", 2.5], ["twigs", 0.8]],
	"ash": [["ash_grass", 2.0], ["pebbles", 3.0], ["rocks", 3.0]],
}
## The yard is trodden: thinner and plainer than the open field.
const COURT_CLUMP: float = 1.7
const COURT_MIX: Dictionary[String, Array] = {
	"summer": [["grass", 8.0], ["flowers", 0.95], ["pebbles", 1.5], ["dry_grass", 2.5]],
	"autumn": [["grass", 3.0], ["twigs", 1.5], ["pebbles", 1.5], ["dry_grass", 5.0]],
	"winter": [["snowy_grass", 6.0], ["twigs", 1.0], ["pebbles", 1.0]],
	"ash": [["ash_grass", 5.0], ["twigs", 2.0], ["pebbles", 2.0]],
}
## The yard keeps clear of the wall's foot, and of the lane behind it (its distance from the
## wall and its half width, as stonewatch_ground.gdshader paints it).
const COURT_WALL_CLEAR: float = 36.0
## Trees in the court: how far off the streets and houses, how deep the orchards under the walls
## run (field px), and the open ground east of the keep (from its court point, projected px).
const COURT_TREE_CLEAR: float = 24.0
const COURT_VERGE: float = 48.0
const COURT_ORCHARD: float = 60.0
const COURT_MUSTER := Vector2(130.0, 215.0)
## A slope holds this many times the detail of the open field.
const SLOPE_CLUMP: float = 1.4
const SEASON_TINT: Dictionary[String, Color] = {
	"summer": Color(1.0, 1.0, 1.0),
	"autumn": Color(1.05, 0.96, 0.82),
	"winter": Color(0.95, 0.98, 1.02),
	"ash": Color(0.85, 0.82, 0.78),
}


static func scatter(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	wall_x: float,
	front: Vector4,
	scene: CountryScene
) -> void:
	var field := plan.field
	var drifts := FastNoiseLite.new()
	drifts.seed = rng.randi()
	drifts.frequency = 0.004
	# Where the clumps grow thick and where the ground is bare.
	var clumps := FastNoiseLite.new()
	clumps.seed = rng.randi()
	clumps.frequency = 0.011
	var mix: Array = MIX.get(scene.season, MIX["summer"])
	var stony: Array = STONY.get(scene.season, STONY["summer"])
	var tint: Color = SEASON_TINT.get(scene.season, Color.WHITE)
	# Inside the field: east of the wall, off the road and out of the water.
	var y := field.position.y + 14.0
	while y < field.end.y - 6.0:
		var x := wall_x + 60.0
		while x < field.end.x - 10.0:
			var spot := Vector2(x, y) + _jitter(rng, FIELD_CELL)
			var slope := _on_slope(plan, spot, front)
			var most := FIELD_CLUMP * (SLOPE_CLUMP if slope else 1.0)
			for i in _clump(rng, clumps, spot, most):
				var at := spot + Vector2(rng.randf_range(-18, 18), rng.randf_range(-9, 9))
				if _open_field(plan, at, front):
					var kinds := stony if _on_slope(plan, at, front) else mix
					_detail(plan, rng, at, _pick(rng, kinds, drifts.get_noise_2dv(at)), tint)
			x += FIELD_CELL.x
		y += FIELD_CELL.y
	_outside(plan, rng, [drifts, clumps], mix, tint, front, scene)


## Past the field, out to the woods: thicker detail, lone trees and bushes in the pasture.
static func _outside(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	noises: Array[FastNoiseLite],
	mix: Array,
	tint: Color,
	front: Vector4,
	scene: CountryScene
) -> void:
	var field := plan.field
	var reach := Rect2(
		field.position - Vector2(1300.0, OUTSIDE_REACH),
		field.size + Vector2(2600.0, OUTSIDE_REACH * 2.0)
	)
	var y := reach.position.y
	while y < reach.end.y:
		var x := reach.position.x
		while x < reach.end.x:
			var spot := Vector2(x, y) + _jitter(rng, OUTSIDE_CELL)
			x += OUTSIDE_CELL.x
			if field.grow(8.0).has_point(spot) or not _in_open_country(plan, spot, front):
				continue
			var drift := noises[0].get_noise_2dv(spot)
			for i in _clump(rng, noises[1], spot, OUTSIDE_CLUMP):
				var at := spot + Vector2(rng.randf_range(-18, 18), rng.randf_range(-9, 9))
				if field.has_point(at) or not _in_open_country(plan, at, front):
					continue
				if not _on_parcel(plan, at, -7.0) and not plan.is_reserved(at):
					_detail(plan, rng, at, _pick(rng, mix, drift), tint)
			if drift > 0.35 and rng.randf() < 0.012 and not _on_parcel(plan, spot, -30.0):
				if not field.grow(TALL_CLEAR).has_point(spot) and not plan.is_reserved(spot):
					_pasture_tree(plan, rng, spot, scene)
		y += OUTSIDE_CELL.y
	_undergrowth(plan, rng, front, scene)


## Bushes and ferns in front of the tree line where the woods begin.
static func _undergrowth(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, front: Vector4, scene: CountryScene
) -> void:
	var field := plan.field
	var bushes := EnvironmentKit.cells(
		"small", "bush_autumn" if scene.season == "autumn" else "bush"
	)
	var ferns := EnvironmentKit.cells("details", "fern")
	if bushes.is_empty() or ferns.is_empty():
		return
	for side in 2:
		var along := field.position.x - 1300.0
		while along < field.end.x + 1300.0:
			along += rng.randf_range(30.0, 70.0)
			var depth := (
				CountrysideLayout.forest_edge(plan, along, side)
				* CountrysideLayout.wildness(plan, along)
			)
			var y := field.position.y - depth + 8.0 if side == 0 else field.end.y + depth - 8.0
			var spot := Vector2(along, y + rng.randf_range(-6.0, 10.0))
			if CountrysideLayout.in_water(plan, spot, front) or scene.season in ["winter", "ash"]:
				continue
			if field.grow(TALL_CLEAR).has_point(spot) or CountryGround.road_gap(plan, spot) < 14.0:
				continue
			if CountryGround.woods_at(plan, spot) > CountrysideLayout.TREE_INTO:
				continue
			if _on_parcel(plan, spot, 0.0) or plan.is_reserved(spot):
				continue
			if rng.randf() < 0.55:
				var bush := CountrysideLayout.Item.new(
					"small", bushes[rng.randi() % bushes.size()], spot, rng.randf_range(0.8, 1.2)
				)
				plan.add(bush)
			else:
				_detail_cell(
					plan, "details", ferns[rng.randi() % ferns.size()], spot, rng, Color.WHITE
				)


static func _pasture_tree(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, spot: Vector2, scene: CountryScene
) -> void:
	if rng.randf() < 0.5:
		CountrysideWilds.tree(plan, rng, spot, scene, rng.randf_range(0.9, 1.15))
		return
	var kind := "bush_autumn" if scene.season == "autumn" else "bush"
	if scene.season == "summer" and rng.randf() < 0.3:
		kind = "bush_flowering"
	var cells := EnvironmentKit.cells("small", kind)
	if cells.is_empty() or scene.season in ["winter", "ash"]:
		return
	for i in rng.randi_range(1, 3):
		var at := spot + Vector2(rng.randf_range(-24.0, 24.0), rng.randf_range(-8.0, 8.0))
		plan.add(CountrysideLayout.Item.new("small", cells[0], at, rng.randf_range(0.8, 1.15)))


static func _detail(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	spot: Vector2,
	prop: String,
	tint: Color
) -> void:
	var cells := EnvironmentKit.cells("details", prop)
	if not cells.is_empty():
		_detail_cell(plan, "details", cells[rng.randi() % cells.size()], spot, rng, tint)


static func _detail_cell(
	plan: CountrysideLayout.Plan,
	sheet: String,
	cell: int,
	spot: Vector2,
	rng: RandomNumberGenerator,
	tint: Color
) -> void:
	var item := CountrysideLayout.Item.new(sheet, cell, spot, rng.randf_range(1.3, 2.1))
	item.tint = tint
	plan.details.append(item)


## A prop from [param mix]: where the drift noise runs high the lush first entries are likelier,
## where it runs low the dry last ones.
static func _pick(rng: RandomNumberGenerator, mix: Array, drift: float) -> String:
	var total := 0.0
	var weights: Array[float] = []
	for i in mix.size():
		var entry: Array = mix[i]
		var lean := 1.0 - float(i) / maxf(1.0, mix.size() - 1.0) * 2.0
		var weight := DataConvert.to_float(entry[1]) * maxf(0.15, 1.0 + lean * drift * 1.6)
		weights.append(weight)
		total += weight
	var roll := rng.randf() * total
	for i in weights.size():
		roll -= weights[i]
		if roll <= 0.0:
			return str((mix[i] as Array)[0])
	return str((mix[mix.size() - 1] as Array)[0])


## How many details grow round [param spot]: none on bare ground, up to [param most] where
## the clump noise runs high.
static func _clump(
	rng: RandomNumberGenerator, clumps: FastNoiseLite, spot: Vector2, most: float
) -> int:
	var thick := smoothstep(-0.35, 0.55, clumps.get_noise_2dv(spot))
	return int(thick * most + rng.randf() * 0.9)


static func _jitter(rng: RandomNumberGenerator, cell: Vector2) -> Vector2:
	return Vector2(rng.randf() * cell.x, rng.randf() * cell.y)


static func _open_field(plan: CountrysideLayout.Plan, spot: Vector2, front: Vector4) -> bool:
	if CountryGround.road_gap(plan, spot) < VERGE_CLEAR:
		return false
	return not CountrysideLayout.in_water(plan, spot, front)


## Whether [param spot] lies on a pass's mountainside or down a hill keep's slope.
static func _on_slope(plan: CountrysideLayout.Plan, spot: Vector2, front: Vector4) -> bool:
	if front.x == 3 and spot.x > front.y and absf(spot.y - front.z) > front.w:
		return true
	return plan.moat.x == 2 and spot.x > plan.moat.y and spot.x < plan.moat.z


## Out past the field but short of the woods (or the crags of a pass), off the roads and not in
## water.
static func _in_open_country(plan: CountrysideLayout.Plan, spot: Vector2, front: Vector4) -> bool:
	if CountrysideLayout.in_water(plan, spot, front):
		return false
	if front.x == 3 and spot.x > front.y:
		return false
	if CountryGround.woods_at(plan, spot) > -WOODS_CLEAR or _in_brook(plan, spot):
		return false
	return CountryGround.road_gap(plan, spot) >= VERGE_CLEAR


## Whether [param spot] lies in the brook north of the field or its pond (the shader's
## paint_brook).
static func _in_brook(plan: CountrysideLayout.Plan, spot: Vector2) -> bool:
	if plan.brook.x < 0.5:
		return false
	var pond := Vector2(plan.brook.y, plan.field.position.y - plan.brook.z)
	if ((spot - pond) / CountryGround.POND).length() < 1.0:
		return true
	return spot.y < pond.y and absf(spot.x - brook_x(plan, spot.y)) < plan.brook.w + 12.0


## The middle of the brook at height [param y] (the shader's brook_course).
static func brook_x(plan: CountrysideLayout.Plan, y: float) -> float:
	return plan.brook.y + 26.0 * sin(y * 0.013) + 12.0 * sin(y * 0.041)


## Whether [param spot] lies on a crop parcel shrunk by [param inset] (projected px).
static func _on_parcel(plan: CountrysideLayout.Plan, spot: Vector2, inset: float) -> bool:
	for parcel in plan.parcels:
		var half := Vector2(parcel.z, parcel.w * BattleSpace.DEPTH) - Vector2(inset, inset)
		var centre := Vector2(parcel.x, parcel.y * BattleSpace.DEPTH)
		if absf(spot.x - centre.x) < half.x and absf(spot.y - centre.y) < half.y:
			return true
	return false


## The fortress's own yard: grass and a few flowers where the garrison does not tread, trees and
## bushes along the walls and in the gaps between the houses. The streets (CastleWays), the
## plots of the town and the muster ground stay clear ([param court]: the keep's court point,
## CitadelBuildings.court_point). Its own generator, so the countryside does not move.
static func courtyard(
	plan: CountrysideLayout.Plan, scene: CountryScene, court: Vector2, wall: SiegeFortress
) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(scene.id + "|court")
	var clumps := FastNoiseLite.new()
	clumps.seed = rng.randi()
	clumps.frequency = 0.011
	var drifts := FastNoiseLite.new()
	drifts.seed = rng.randi()
	drifts.frequency = 0.004
	var mix: Array = COURT_MIX.get(scene.season, COURT_MIX["summer"])
	var tint: Color = SEASON_TINT.get(scene.season, Color.WHITE)
	var yard := Countryside.castle_area(wall, plan.field).intersection(plan.field)
	var ways := CastleWays.of(wall, court / Vector2(1.0, BattleSpace.DEPTH))
	var plots := _court_plots(court)
	var walled := wall.ring != null
	var y := yard.position.y + 14.0
	while y < yard.end.y - 6.0:
		var x := yard.position.x + 10.0
		while x < yard.end.x - COURT_WALL_CLEAR:
			var spot := Vector2(x, y) + _jitter(rng, FIELD_CELL)
			# A castle's court is cobbled: only the verge under its walls is green (CourtTown).
			var verge := not walled or _under_wall(wall, spot) < COURT_VERGE
			for i in _clump(rng, clumps, spot, COURT_CLUMP) if verge else 0:
				var at := spot + Vector2(rng.randf_range(-18, 18), rng.randf_range(-9, 9))
				if _court_open(at, yard, ways, plots, court, 4.0):
					_detail(plan, rng, at, _pick(rng, mix, drifts.get_noise_2dv(at)), tint)
			if walled and verge and _court_open(spot, yard, ways, plots, court, COURT_TREE_CLEAR):
				_court_green(plan, rng, spot, scene, court, yard)
			x += FIELD_CELL.x
		y += FIELD_CELL.y
	plan.details.sort_custom(
		func(a: CountrysideLayout.Item, b: CountrysideLayout.Item) -> bool:
			return a.foot.y < b.foot.y
	)


## How far a spot of the court (projected px) lies from the nearest of the castle's walls.
static func _under_wall(wall: SiegeFortress, spot: Vector2) -> float:
	var ring := wall.ring
	var court: Rect2 = BattleSpace.PROJECTION * ring.courtyard
	var x := spot.x / BattleSpace.PROJECTION.get_scale().x
	var north := ring.wall_line(ring.side_section_at(x, true)) * BattleSpace.DEPTH
	var south := ring.wall_line(ring.side_section_at(x, false)) * BattleSpace.DEPTH
	var beside := minf(spot.x - court.position.x, court.end.x - spot.x)
	return minf(beside, minf(spot.y - north, south - spot.y))


## A tree or a bush in the castle's court: thick along the walls, thin between the houses, none
## where the garrison forms up.
static func _court_green(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	spot: Vector2,
	scene: CountryScene,
	court: Vector2,
	yard: Rect2
) -> void:
	var local := spot - court
	if local.x > COURT_MUSTER.x and absf(local.y) < COURT_MUSTER.y:
		return
	var inside := minf(spot.x - yard.position.x, yard.end.x - spot.x)
	inside = minf(inside, minf(spot.y - yard.position.y, yard.end.y - spot.y) / BattleSpace.DEPTH)
	var share := 0.5 if inside < COURT_ORCHARD else 0.17
	if rng.randf() > share:
		return
	var before := plan.items.size()
	if rng.randf() < 0.62:
		CountrysideWilds.tree(plan, rng, spot, scene, rng.randf_range(0.62, 0.9))
	else:
		var cells := EnvironmentKit.cells("small", "bush")
		if not cells.is_empty():
			var cell := cells[rng.randi() % cells.size()]
			plan.add(CountrysideLayout.Item.new("small", cell, spot, rng.randf_range(0.8, 1.2)))
	# With the details, not the countryside's props: a new village does not lay the court anew.
	while plan.items.size() > before:
		plan.details.append(plan.items.pop_back())


## What stands or may be built in the court: the pictures of the plots, the keep and the
## service yards (projected).
static func _court_plots(court: Vector2) -> Array[Rect2]:
	var taken: Array[Rect2] = []
	for i in 2:
		taken.append(
			Rect2(court + CitadelCourt.SURFACES[i].position, CitadelCourt.SURFACES[i].size)
		)
	taken.append(CitadelBuildings.footprint("keep", court + CitadelBuildings.KEEP_FOOT))
	for kind: String in CampaignBuildings.DEFAULT_PLOTS:
		for at in CampaignBuildings.plots(kind):
			var body := CitadelBuildings.footprint(kind, court + BattleSpace.project(at))
			taken.append(body.grow_individual(4.0, -20.0, 4.0, 10.0))
	return taken


## Whether a yard [param spot] is open grass, [param clear] px off the streets and the houses.
static func _court_open(
	spot: Vector2,
	yard: Rect2,
	ways: Array[CastleWays.Way],
	plots: Array[Rect2],
	court: Vector2,
	clear: float
) -> bool:
	if spot.x > yard.end.x - COURT_WALL_CLEAR or not yard.has_point(spot):
		return false
	if ways.is_empty() and absf(spot.y - court.y) < ROAD_CLEAR:
		return false
	for plot in plots:
		if plot.grow(clear * 0.5).has_point(spot):
			return false
	return CastleWays.distance(ways, spot / Vector2(1.0, BattleSpace.DEPTH)) > clear
