class_name CountrysideLayout
extends RefCounted
## Lays out the countryside around a siege field for one CountryScene: crop parcels for the
## ground shader, a tree line on the edge of the woods, hedges round the outer fields and the
## scene's set pieces (CountrysideSets). Nothing tall stands inside the field, so the scenery
## never hides troops or promises cover the battle does not have. Deterministic: the same
## scene and fortress always give the same countryside.

## Crop tiles in the ground shader's atlas (tools/art/bake_ground_tiles.py), in atlas order.
const CROPS: Array[String] = [
	"furrows", "wheat", "stubble", "greens", "pasture", "fallow", "ash", "marsh", "snow"
]
## The ground shader's parcel arrays hold this many.
const MAX_PARCELS: int = 56
## Where the woods begin past each edge (projected px): north, south, west, east.
const FOREST_DEPTH := Vector4(430.0, 400.0, 560.0, 640.0)
const FOREST_WAVE: float = 90.0
## East of here (field px) the woods close in on the road: the farms stay near the keep.
const WILD_FROM: float = 2500.0
const WILD_TO: float = 3700.0
const WILD_DEPTH: float = 0.45
## A gap left between the field's edge and the first fields (projected px).
const VERGE: float = 34.0
## Clear ground kept behind the field's northern edge (projected px).
const RIM := 12.0
## Trees along the glade the road runs through reach this far into the side woods.
const GLADE_TREES: float = 760.0
## The side woods' edges run this far past the field's corners.
const SIDE_REACH: float = 1500.0
## No tree of a wood's edge stands deeper in it than this: the canopy there is painted.
const TREE_INTO: float = 14.0
## Half the width a set piece keeps clear of fields (field px).
const SET_CLEARANCE: float = 190.0
const SEASON_TINT: Dictionary[String, Color] = {
	"summer": Color(1.0, 1.0, 1.0),
	"autumn": Color(1.08, 0.97, 0.78),
	"winter": Color(0.92, 0.97, 1.04),
	"ash": Color(0.80, 0.78, 0.72),
}
## The season's grade of the painted field itself (rgb multiplies, alpha drains colour):
## the valley painting is a summer meadow, so autumn browns it, winter chills and fades it,
## and ash leaves it grey and scorched.
const SEASON_GRADE: Dictionary[String, Color] = {
	"summer": Color(1.0, 1.0, 1.0, 0.0),
	"autumn": Color(1.05, 0.99, 0.86, 0.12),
	"winter": Color(0.97, 1.0, 1.05, 0.55),
	"ash": Color(0.82, 0.77, 0.70, 0.62),
}


class Item:
	var sheet: String
	var cell: int
	## Ground point under the prop (projected px).
	var foot: Vector2
	var size: float = 1.0
	var tint := Color.WHITE
	## A moving part drawn by CountryLife: "" none, smoke, sails, fire, glow, blaze.
	var life: String = ""
	## Where the moving part sits from the foot (projected px).
	var anchor := Vector2.ZERO

	func _init(p_sheet: String, p_cell: int, p_foot: Vector2, p_size: float = 1.0) -> void:
		sheet = p_sheet
		cell = p_cell
		foot = p_foot
		size = p_size


class Plan:
	## Ground parcels: centre and half size (field px, before projection).
	var parcels: Array[Vector4] = []
	## Per parcel: angle, crop index, ragged edge (0..1), cover (0..1).
	var kinds: Array[Vector4] = []
	var items: Array[Item] = []
	## Animals grazing (CountryLife walks them): projected point and kind in z (0 sheep, 1 cow,
	## 2 horse, 3 goat; CountryLife.HERD_KINDS).
	var herds: Array[Vector3] = []
	## Where flocks of birds circle (projected px).
	var roosts: PackedVector2Array = []
	var forest_depth := FOREST_DEPTH
	var forest_wave: float = FOREST_WAVE
	var tint := Color.WHITE
	## Season grade of the field (SEASON_GRADE).
	var grade := Color(1.0, 1.0, 1.0, 0.0)
	## Crop index of a ground cover (-1 none) and its share.
	var cover := Vector2(-1.0, 0.0)
	## Brook: on, x (projected), pond depth past the north edge, width.
	var brook := Vector4.ZERO
	var forest: String = "forest"
	## The fortress layout's river or hill (FrontArt.moat_for): nothing stands in its water.
	var moat := Vector4.ZERO
	## The siege field (projected px), its gate and terrain (FrontArt.layout_for).
	var field: Rect2
	var gate := Vector2.ZERO
	var front := Vector4.ZERO
	## Ankle-high ground detail (CountrysideDetails), drawn under the props; it may lie on the
	## field.
	var details: Array[Item] = []
	## Ground kept for the village (CountrysideVillage.reserve): nothing else stands there.
	var reserved: Array[Rect2] = []
	## A castle's locality (Locality): its farm roads, how much farther out the village rows
	## stand (projected px, north and south) and where each kind of set piece stands first.
	var roads: Array[CastleWays.Way] = []
	var lanes: Array[CountryGround.Lane] = []
	var outskirts := Vector2.ZERO
	var wild_depth: float = WILD_DEPTH
	var anchors: Dictionary[String, Vector2] = {}
	## The village laid out on it (null before CountrysideVillage.build).
	var village: CountrysideVillage.Places
	## A two-front field (SiegeFortress.west_field): the castle ring's west and east wall x
	## and the western gate's y (projected). Both ends of the road are enemy ground there, so
	## the village stands in two quarters along the north and south walls instead.
	## Vector3.INF on a one-front field.
	var keep_span := Vector3.INF

	func is_reserved(spot: Vector2) -> bool:
		for area in reserved:
			if area.has_point(spot):
				return true
		return false

	## Whatever a scene puts on the field's northern edge steps back from it: men come this far.
	func add(item: Item) -> Item:
		var edge := field.position.y
		if (
			item.foot.x >= field.position.x
			and item.foot.x < field.end.x
			and item.foot.y >= edge - RIM
			and item.foot.y < edge + RIM
		):
			item.foot.y = edge - RIM - 1.0
		items.append(item)
		return item


## Projected depth of the woods past an edge at [param along] (x for north and south, y for
## west and east): the same wave as the ground shader's forest_edge().
static func forest_edge(plan: Plan, along: float, side: int) -> float:
	var depth: float = [plan.forest_depth.x, plan.forest_depth.y, plan.forest_depth.z][mini(
		side, 2
	)]
	if side == 3:
		depth = plan.forest_depth.w
	# Broad bays and spurs, then the smaller waves along them (stonewatch_ground.gdshader);
	# the short west and east edges get closer, deeper bays.
	var a := along * (2.4 if side >= 2 else 1.0)
	var wave := (
		0.45 * sin(a * 0.0031 + side * 1.7)
		+ 0.3 * sin(a * 0.0089 + side * 4.1)
		+ 0.4 * sin(a * 0.0012 + side * 2.9)
	)
	return depth + plan.forest_wave * (1.7 if side >= 2 else 1.0) * wave


## [param village] is the keep's house level (CountrysideVillage), [param plundered] whether
## last night's raid went through the village.
static func compose(
	wall: SiegeFortress,
	terrain: String,
	scene: CountryScene,
	moat := Vector4.ZERO,
	village: int = 1,
	plundered: bool = false,
	projected_field := Rect2()
) -> Plan:
	var base := landscape(wall, terrain, scene, moat, projected_field)
	return populate(base, wall, terrain, scene, village, plundered)


static func keep_span(wall: SiegeFortress, gate: Vector2) -> Vector3:
	if wall.west_field and wall.ring != null:
		var west_gate := gate.y
		var nearest := INF
		for section in wall.ring.rear_sections():
			var y := BattleSpace.project(wall.center(section)).y
			if section.gate and absf(y - gate.y) < nearest:
				nearest = absf(y - gate.y)
				west_gate = y
		return Vector3(wall.ring.rear_x, wall.x, west_gate)
	return Vector3.INF


## All random scenery up to the point where the village starts adding items.
static func landscape(
	wall: SiegeFortress, terrain: String, scene: CountryScene, moat: Vector4, projected_field: Rect2
) -> Plan:
	var plan := Plan.new()
	plan.moat = moat
	var field: Rect2 = (
		projected_field if projected_field.has_area() else BattleSpace.PROJECTION * wall.bounds
	)
	var gate := BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
	var front := FrontArt.layout_for(terrain, wall.bounds)
	plan.field = field
	plan.gate = gate
	plan.front = front
	plan.keep_span = keep_span(wall, gate)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(scene.id + terrain)
	plan.forest = scene.forest
	if scene.hay_meadow:
		plan.forest_wave = FOREST_WAVE * 2.1
	elif scene.landform != CountryScene.Landform.ORIGINAL:
		plan.forest_wave = FOREST_WAVE * scene.landform_woodline
	plan.tint = SEASON_TINT.get(scene.season, Color.WHITE)
	plan.grade = SEASON_GRADE.get(scene.season, Color(1.0, 1.0, 1.0, 0.0))
	if not scene.cover.is_empty():
		plan.cover = Vector2(CROPS.find(scene.cover), scene.cover_share)
	if scene.brook and front.x != 1:
		plan.brook = Vector4(1.0, gate.x + 960.0, 150.0, 15.0)
	var place := Locality.of(scene, wall)
	if place != null:
		place.reserve(plan)
	var taken: Array[Vector2] = []
	for piece in scene.sets:
		taken.append(Vector2(piece.x, 1.0 if piece.north else -1.0))
	CountrysideVillage.reserve(plan, gate, taken)
	if place != null:
		place.lay(plan, rng, front, scene)
	else:
		# The streets of the side gates run out into the country: no field lies across them.
		var street := CampaignDeployment.north_postern(wall).x
		if is_finite(street):
			taken.append_array([Vector2(street - gate.x, 1.0), Vector2(street - gate.x, -1.0)])
		for north: bool in [true, false]:
			_farm_band(plan, rng, field, gate, front, scene, north, taken)
	plan.lanes = CountryGround.lanes_of(plan)
	if not plan.keep_span.is_finite():  # a two-front field's woods reach its west edge
		_west_farms(plan, rng, field, scene)
	_tree_lines(plan, rng, field, front, scene)
	for piece in scene.sets if place == null else []:
		CountrysideSets.place(plan, rng, piece, field, gate, front, scene)
	CountrysideProps.dress(plan, rng, gate, front, scene)
	CountryGround.clear(plan)
	CountrysideDetails.scatter(plan, rng, wall.x, front, scene)
	return plan


## The base is read-only. Copy containers before appending, filtering and sorting.
## Only the newly added village items can be changed (e.g. by plunder).
## [param retained] must come from this same base and courtyard. The village never
## contributes to details; the retained layer already includes the west clearing and yard.
static func populate(
	base: Plan,
	wall: SiegeFortress,
	terrain: String,
	scene: CountryScene,
	village: int,
	plundered: bool,
	retained: Plan = null
) -> Plan:
	var plan := Plan.new()
	plan.parcels = base.parcels.duplicate()
	plan.kinds = base.kinds.duplicate()
	plan.items = base.items.duplicate()
	if retained == null:
		plan.details = base.details.duplicate()
	plan.herds = base.herds.duplicate()
	plan.roosts = base.roosts
	plan.reserved = base.reserved.duplicate()
	plan.forest_depth = base.forest_depth
	plan.forest_wave = base.forest_wave
	plan.tint = base.tint
	plan.grade = base.grade
	plan.cover = base.cover
	plan.brook = base.brook
	plan.forest = base.forest
	plan.moat = base.moat
	plan.field = base.field
	plan.keep_span = base.keep_span
	plan.gate = base.gate
	plan.front = base.front
	plan.roads = base.roads
	plan.lanes = base.lanes
	plan.outskirts = base.outskirts
	plan.wild_depth = base.wild_depth
	plan.anchors = base.anchors
	var gate := BattleSpace.project(wall.center(wall.segments[wall.gate_index]))
	var front := FrontArt.layout_for(terrain, wall.bounds)
	plan.village = CountrysideVillage.build(plan, gate, front, scene, village, plundered)
	if plan.keep_span.is_finite():
		_clear_west_woods(plan, plan.field)
	if retained == null:
		plan.details.sort_custom(func(a: Item, b: Item) -> bool: return a.foot.y < b.foot.y)
	else:
		plan.details = retained.details.duplicate()
	plan.items.sort_custom(func(a: Item, b: Item) -> bool: return a.foot.y < b.foot.y)
	CountryGround.settle_herds(plan)
	return plan


## A patchwork of parcels along one long edge, from the verge to the woods: a near row
## hedged on its far side and, where the woods stand back, a second row behind it.
static func _farm_band(
	plan: Plan,
	rng: RandomNumberGenerator,
	field: Rect2,
	gate: Vector2,
	front: Vector4,
	scene: CountryScene,
	north: bool,
	taken: Array[Vector2]
) -> void:
	var sign := -1.0 if north else 1.0
	var edge := field.position.y if north else field.end.y
	var x := field.position.x - 560.0
	while x < WILD_FROM + 300.0 and plan.parcels.size() < MAX_PARCELS - 8:
		var width := rng.randf_range(300.0, 440.0)
		# Long closes alternate with smaller plots. Neither size nor the verge
		# follows the format of the rectangular playable field.
		if scene.hay_meadow:
			width *= 0.90 + 0.31 * sin(x * 0.0045 + sign)
		elif scene.landform_plots > 0.0:
			width *= 0.92 + scene.landform_plots * 0.27 * sin(x * 0.0041 + sign * 1.23)
		var center_x := x + width * 0.5
		x += width + rng.randf_range(16.0, 26.0)
		if _near_set(center_x - gate.x, north, taken) or not _open_ground(center_x, front, north):
			continue
		if plan.moat.x == 1 and absf(center_x - (plan.moat.y + plan.moat.z) * 0.5) < width:
			continue  # the river of a river keep runs on through the farmland
		var verge := VERGE
		if scene.hay_meadow:
			verge += 30.0 + 25.0 * sin(center_x * 0.0028 + sign)
		elif scene.landform_plots > 0.0:
			verge += scene.landform_plots * (19.0 + 21.0 * sin(center_x * 0.0032 + sign))
		var reach := (
			forest_edge(plan, center_x, 0 if north else 1) * wildness(plan, center_x) - verge - 50.0
		)
		var depth := minf(rng.randf_range(150.0, 210.0) * BattleSpace.DEPTH, reach * 0.55)
		if depth < 60.0:
			continue
		var crop := scene.farms[rng.randi() % scene.farms.size()]
		var near := edge + sign * (verge + depth * 0.5)
		_parcel(plan, rng, Vector2(center_x, near), Vector2(width, depth), crop, 0.25)
		_hedge_round(plan, rng, Vector2(center_x, near), Vector2(width, depth), north, scene)
		var room := reach - depth - 22.0
		if room > 70.0 and rng.randf() < 0.8:
			var far_depth := minf(room - 10.0, rng.randf_range(100.0, 170.0))
			var far := near + sign * (depth * 0.5 + 22.0 + far_depth * 0.5)
			var second := scene.farms[rng.randi() % scene.farms.size()]
			var far_size := Vector2(width * rng.randf_range(0.8, 0.97), far_depth)
			var flank := 0.0
			if scene.hay_meadow:
				flank = (width - far_size.x) * 0.4 * sign
			elif scene.landform_plots > 0.0:
				flank = (width - far_size.x) * 0.42 * sin(center_x * 0.014 + sign)
			_parcel(plan, rng, Vector2(center_x + flank, far), far_size, second, 0.3)


static func _west_farms(
	plan: Plan, rng: RandomNumberGenerator, field: Rect2, scene: CountryScene
) -> void:
	var y := field.position.y + 40.0
	while y < field.end.y - 80.0 and plan.parcels.size() < MAX_PARCELS:
		var depth := rng.randf_range(200.0, 300.0)
		var width := rng.randf_range(280.0, 380.0)
		var center := Vector2(field.position.x - VERGE - width * 0.5, y + depth * 0.5)
		var crop := scene.farms[rng.randi() % scene.farms.size()]
		var area := Rect2(center - Vector2(width, depth) * 0.5, Vector2(width, depth))
		if not plan.reserved.any(func(kept: Rect2) -> bool: return kept.intersects(area)):
			_parcel(plan, rng, center, Vector2(width, depth), crop, 0.25)
		y += depth + rng.randf_range(20.0, 34.0)


## One parcel in projected px; the shader takes it in field px (depth unprojected). It gets
## sheaves, a scarecrow or a haystack to suit its crop.
static func _parcel(
	plan: Plan,
	rng: RandomNumberGenerator,
	center: Vector2,
	size: Vector2,
	crop: String,
	ragged: float
) -> bool:
	if plan.parcels.size() >= MAX_PARCELS or crop == "pasture":
		return false
	var ground := Vector2(center.x, center.y / BattleSpace.DEPTH)
	var half := Vector2(size.x, size.y / BattleSpace.DEPTH) * 0.5
	plan.parcels.append(Vector4(ground.x, ground.y, half.x, half.y))
	var angle := 0.0 if rng.randf() < 0.6 else PI * 0.5
	angle += rng.randf_range(-0.04, 0.04)
	plan.kinds.append(Vector4(angle, maxi(0, CROPS.find(crop)), ragged, 0.93))
	if crop == "stubble" and rng.randf() < 0.8:
		for i in rng.randi_range(2, 4):
			var spot := center + Vector2(rng.randf_range(-0.4, 0.4) * size.x, 0.0)
			spot.y += rng.randf_range(-0.3, 0.3) * size.y
			_small(plan, rng, "stooks", spot)
	elif crop in ["furrows", "greens"] and rng.randf() < 0.3:
		_small(plan, rng, "scarecrow", center + Vector2(rng.randf_range(-40, 40), 0))
	elif crop == "wheat" and rng.randf() < 0.35:
		_small(plan, rng, "haystack", center + Vector2(size.x * 0.32, size.y * 0.25))
	return true


static func _hedge_round(
	plan: Plan,
	rng: RandomNumberGenerator,
	center: Vector2,
	size: Vector2,
	north: bool,
	scene: CountryScene
) -> void:
	var kind := "hedge"
	if scene.forest == "crags" or scene.season == "winter":
		kind = "drystone"
	elif rng.randf() < 0.3:
		kind = "wattle"
	var outer := center.y + (-1.0 if north else 1.0) * (size.y * 0.5 + 6.0)
	_fence_run(plan, rng, kind + "_x", center.x - size.x * 0.5, center.x + size.x * 0.5, outer)
	for side: float in [-1.0, 1.0]:
		if rng.randf() < 0.6:
			var x := center.x + side * (size.x * 0.5 + 10.0)
			var y0 := center.y - size.y * 0.5
			for step in int(size.y / 30.0):
				var at := Vector2(x, y0 + 15.0 + step * 30.0)
				var cells := EnvironmentKit.cells("fences", kind + "_y")
				if not cells.is_empty() and rng.randf() > 0.12:
					plan.add(Item.new("fences", cells[0], at, rng.randf_range(0.92, 1.05)))
	if rng.randf() < 0.45:
		var corner := Vector2(center.x + size.x * 0.5 * (1.0 if rng.randf() < 0.5 else -1.0), outer)
		tree(plan, rng, corner, scene, 0.9)


static func _fence_run(
	plan: Plan, rng: RandomNumberGenerator, prop: String, from: float, to: float, y: float
) -> void:
	var cells := EnvironmentKit.cells("fences", prop)
	if cells.is_empty():
		return
	var x := from + 22.0
	while x < to - 18.0:
		if rng.randf() > 0.1:
			var at := Vector2(x, y + rng.randf_range(-2.0, 2.0))
			plan.add(Item.new("fences", cells[0], at, rng.randf_range(0.95, 1.08)))
		x += 36.0


## Two ragged rows of trees where the woods begin, in front of the painted forest.
static func _tree_lines(
	plan: Plan, rng: RandomNumberGenerator, field: Rect2, front: Vector4, scene: CountryScene
) -> void:
	for side in 4:
		var horizontal := side < 2
		var from := (field.position.x - 1400.0) if horizontal else (field.position.y - SIDE_REACH)
		var to := (field.end.x + 1400.0) if horizontal else (field.end.y + SIDE_REACH)
		var along := from
		while along < to:
			along += rng.randf_range(34.0, 62.0)
			var depth := forest_edge(plan, along, side)
			if horizontal:
				depth *= wildness(plan, along)
			for row in 2:
				var inset := rng.randf_range(4.0, 26.0) + row * 22.0
				var spot := _edge_point(field, side, along, maxf(depth - inset, RIM + 1.0))
				if row == 1 and rng.randf() < 0.4:
					continue
				spot.x += rng.randf_range(-10, 10)
				_edge_tree(plan, rng, spot, front, scene)
	_glade_trees(plan, rng, front, scene)


## Trees down both sides of the road's glade through the western and the eastern woods.
static func _glade_trees(
	plan: Plan, rng: RandomNumberGenerator, front: Vector4, scene: CountryScene
) -> void:
	for east: bool in [true, false]:
		var from := plan.field.end.x if east else plan.field.position.x
		var out := 0.0
		while out < plan.forest_depth.w + GLADE_TREES:
			out += rng.randf_range(26.0, 48.0)
			var x := from + out if east else from - out
			for side: float in [-1.0, 1.0]:
				var road := CountryGround.road_y(plan, x)
				var probe := Vector2(x, road + side * 80.0)
				var into := CountryGround.into_side_woods(plan, probe)
				if into > 0.0:
					var reach := CountryGround.glade(plan, probe, into) + rng.randf_range(-6, 14)
					_edge_tree(plan, rng, Vector2(x, road + side * reach), front, scene)


## A tree of a wood's edge, unless the spot is out on open ground, deep in another wood, on a
## road or in water.
static func _edge_tree(
	plan: Plan, rng: RandomNumberGenerator, spot: Vector2, front: Vector4, scene: CountryScene
) -> void:
	var depth := CountryGround.woods_at(plan, spot)
	if depth > TREE_INTO or depth < -70.0 or in_water(plan, spot, front):
		return
	if plan.field.grow(RIM).has_point(spot) or CountryGround.road_gap(plan, spot) < 12.0:
		return
	tree(plan, rng, spot, scene, 1.0)


## A tree that suits the scene's woods and season.
static func tree(
	plan: Plan, rng: RandomNumberGenerator, foot: Vector2, scene: CountryScene, size: float
) -> void:
	var kinds: Array[String] = ["oak", "oak", "beech", "poplar", "birch"]
	match scene.forest:
		"forest_pine":
			kinds = ["pine", "pine", "pine", "birch", "oak"]
		"forest_autumn":
			kinds = ["oak_autumn", "beech_autumn", "birch_autumn", "oak", "dead"]
		"crags":
			kinds = ["pine", "pine", "oak", "dead"]
	if scene.season == "winter":
		kinds = ["pine_snow", "pine_snow", "pine", "dead"]
	elif scene.season == "ash":
		kinds = ["charred", "dead", "charred", "oak_autumn"]
	var cells := EnvironmentKit.cells("trees", kinds[rng.randi() % kinds.size()])
	if cells.is_empty():
		return
	var cell := cells[rng.randi() % cells.size()]
	plan.add(Item.new("trees", cell, foot, size * rng.randf_range(0.88, 1.16)))


static func _small(plan: Plan, rng: RandomNumberGenerator, prop: String, foot: Vector2) -> Item:
	var cells := EnvironmentKit.cells("small", prop)
	if cells.is_empty():
		return null
	var cell := cells[rng.randi() % cells.size()]
	return plan.add(Item.new("small", cell, foot, rng.randf_range(0.9, 1.1)))


static func _edge_point(field: Rect2, side: int, along: float, depth: float) -> Vector2:
	match side:
		0:
			return Vector2(along, field.position.y - depth)
		1:
			return Vector2(along, field.end.y + depth)
		2:
			return Vector2(field.position.x - depth, along)
	return Vector2(field.end.x + depth, along)


## On a two-front field the western woods reach the field's edge: farm props of the long
## bands that ran on west past it (fences, scarecrows, stones) would stand in the trees, and the
## long edges' tree lines would run on over the canopy.
static func _clear_west_woods(plan: Plan, field: Rect2) -> void:
	var open := func(item: Item) -> bool:
		var edge := field.position.x - forest_edge(plan, item.foot.y, 2)
		if item.sheet == "trees":
			return item.foot.x >= edge - VERGE * 2.0
		if CountryGround.woods_at(plan, item.foot) < -VERGE:
			return true
		return item.foot.x >= edge + VERGE
	plan.items.assign(plan.items.filter(open))
	plan.details.assign(plan.details.filter(open))


## 1 near the keep, less where the woods close in on the eastern approach.
static func wildness(plan: Plan, x: float) -> float:
	return 1.0 - (1.0 - plan.wild_depth) * smoothstep(WILD_FROM, WILD_TO, x)


static func _near_set(x: float, north: bool, taken: Array[Vector2]) -> bool:
	for spot in taken:
		if (spot.y > 0.0) == north and absf(spot.x - x) < SET_CLEARANCE:
			return true
	return false


## Fields stay off the river of a ford, the sea of a port and the slopes of a pass.
static func _open_ground(x: float, front: Vector4, north: bool) -> bool:
	match int(front.x):
		1:
			return absf(x - front.y) > front.z + 150.0
		2:
			return north or x < front.y - 720.0
		3:
			return x < front.y - 160.0
	return true


static func in_water(plan: Plan, point: Vector2, front: Vector4) -> bool:
	# The moat river meanders up to 55 px past the field (stonewatch_ground paint_moat).
	if plan.moat.x == 1 and point.x > plan.moat.y - 90.0 and point.x < plan.moat.z + 90.0:
		return true
	match int(front.x):
		1:
			return absf(point.x - front.y) < front.z + 30.0
		2:
			return point.x > coast_x(plan, front, point.y) - 20.0 and point.y > front.z - 20.0
	return false


## Where the sea of a port begins at [param y]: the wall's line in the field, then a bay
## swinging west past its southern edge, with headlands and coves (stonewatch_ground
## paint_front).
static func coast_x(plan: Plan, front: Vector4, y: float) -> float:
	var bay := maxf(y - plan.field.end.y, 0.0)
	var coves := (
		(58.0 * sin(y * 0.0105 + 1.3) + 26.0 * sin(y * 0.029 + 0.4)) * smoothstep(40.0, 220.0, bay)
	)
	return front.y - bay * 0.9 - 40.0 * sin(y * 0.007) * smoothstep(0.0, 200.0, bay) - coves
