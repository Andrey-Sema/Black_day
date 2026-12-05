class_name CountrysideVillage
extends RefCounted
## The keep's village (0.20.0): a street of cottages along the road where it leaves the field
## behind the keep, each with its garden plot and yard, a green with the well (and a market
## stall once the village has grown), a chapel at the far end of a large village, and a hamlet
## outside the keep's north and south walls. It grows with the keep's houses
## ([method Settlement.house_level]); its villagers ([method Settlement.villagers]) pay their tax
## every morning and VillageLife walks them about and sends them indoors when the enemy comes.
## A night raid leaves it plundered: two cottages burn and smoke the next morning.
##
## The ground it stands on is reserved whatever its size ([member CountrysideLayout.Plan.reserved]):
## the rest of the countryside is laid out round it, so a new house level adds cottages without
## shuffling the farms and the woods. The village is laid out last, with dice of its own.

## Cottages of the street by house level 0..6, and of each hamlet.
const HOUSES: Array[int] = [4, 5, 6, 7, 8, 9, 10]
const HAMLET: Array[int] = [1, 1, 2, 2, 3, 3, 3]
## The chapel and the market stall come at these house levels.
const CHAPEL_LEVEL: int = 4
const STALL_LEVEL: int = 3
## Street lots: the first this far west of the field, every LOT further on one side; the south
## row stands half a lot along. Cottage feet stand this far north and south of the road.
const START: float = 92.0
const LOT: float = 160.0
const NORTH_ROW: float = 50.0
const SOUTH_ROW: float = 74.0
## Street lots, both rows (the green takes one; past the cottages they are fields).
const LOTS: int = 12
## The green takes this north lot (0 is nearest the keep).
const GREEN_LOT: int = 1
## Hamlets: their middle this far east of the field's west edge, cottages this far apart, feet
## this far past the field's long edges.
const HAMLET_X: float = 130.0
const HAMLET_STEP: float = 140.0
const HAMLET_DEPTH := Vector2(78.0, 150.0)
## The woods stand back this far west of the field for the street (projected px).
const WEST_WOODS: float = 1220.0
## Cottage and chapel pictures round their foot at size 1 (projected px; buildings.png bounds).
const COTTAGE_BOX := Rect2(-42.0, -46.0, 102.0, 60.0)
const CHAPEL_BOX := Rect2(-50.0, -98.0, 132.0, 122.0)
## Where someone goes in: the door, a little before the foot.
const DOOR := Vector2(4.0, 6.0)
## Garden plots behind the cottages (projected px).
const GARDEN := Vector2(112.0, 66.0)


## Where the villagers live and go (projected px), for VillageLife.
class Places:
	extends RefCounted
	## Doors of the cottages, and the cottages and chapel themselves (VillageLife draws a
	## figure behind one under it).
	var homes: PackedVector2Array = []
	var houses: Array[CountrysideLayout.Item] = []
	## Which part of the village each home and garden is in: 0 the street, 1 the north
	## hamlet, 2 the south one. Villagers keep to their own part.
	var home_parts: PackedInt32Array = []
	var garden_parts: PackedInt32Array = []
	## The lane in front of each hamlet's cottages (y, projected; index 1 and 2).
	var lanes: PackedFloat32Array = [0.0, 0.0, 0.0]
	var well := Vector2.INF
	var green := Vector2.INF
	var stall := Vector2.INF
	var chapel := Vector2.INF
	## Plots where someone hoes or weeds.
	var gardens: PackedVector2Array = []
	## The road out of the street towards the keep, east end last: where the tax is carried.
	var to_keep: PackedVector2Array = []
	## The road the street lies on: its y at x (projected), and the gate's y.
	var gate_y: float = 0.0
	var field: Rect2
	var level: int = 0
	var plundered: bool = false

	## The middle of the road at [param x].
	func road_at(x: float) -> float:
		return CountrysideVillage.road_y(field, gate_y, x)

	## Where someone of [param part] walks at [param x]: the road or the hamlet's lane.
	func lane_at(part: int, x: float) -> float:
		return road_at(x) + 3.0 if part == 0 else lanes[part]


## Reserves the street's and the hamlets' ground before the rest of the countryside is laid
## out: [param taken] keeps the farm bands off the hamlets (field px from the gate).
static func reserve(plan: CountrysideLayout.Plan, gate: Vector2, taken: Array[Vector2]) -> void:
	var field := plan.field
	plan.forest_depth.z = maxf(plan.forest_depth.z, WEST_WOODS)
	var road := road_y(field, gate.y, field.position.x - 400.0)
	var west := field.position.x - START - (LOTS / 2) * LOT - 260.0
	plan.reserved.append(Rect2(west, road - 260.0, field.position.x - west + 10.0, 520.0))
	var middle := field.position.x + HAMLET_X
	var span := HAMLET_STEP * 2.0 + 280.0
	plan.reserved.append(
		Rect2(middle - span * 0.5, field.position.y - HAMLET_DEPTH.x - 150.0, span, 210.0)
	)
	plan.reserved.append(
		Rect2(middle - span * 0.5, field.end.y + HAMLET_DEPTH.y - 110.0, span, 240.0)
	)
	for north: bool in [true, false]:
		taken.append(Vector2(middle - gate.x, 1.0 if north else -1.0))


## Lays the village out for house [param level] (0..6) in the ground [method reserve] kept.
static func build(
	plan: CountrysideLayout.Plan,
	gate: Vector2,
	front: Vector4,
	scene: CountryScene,
	level: int,
	plundered: bool
) -> Places:
	var places := Places.new()
	var field := plan.field
	places.field = field
	places.gate_y = gate.y
	places.level = clampi(level, 0, HOUSES.size() - 1)
	places.plundered = plundered
	var rng := RandomNumberGenerator.new()
	var winter := scene.season == "winter"
	var house_kind := "cottage_slate" if winter else "cottage"
	# The street: every lot has dice of its own, so a new level only turns a field into a home.
	var wanted := HOUSES[places.level]
	var built := 0
	for lot in LOTS:
		rng.seed = hash("%s|village|%d" % [scene.id, lot])
		var north := lot % 2 == 0
		var along := lot / 2
		var x := field.position.x - START - along * LOT - (0.0 if north else LOT * 0.5)
		x += rng.randf_range(-14.0, 14.0)
		var road := places.road_at(x)
		var foot := Vector2(x, road - NORTH_ROW if north else road + SOUTH_ROW)
		foot.y += rng.randf_range(-5.0, 5.0)
		if north and along == GREEN_LOT:
			_green(plan, rng, places, Vector2(x, road), front, scene)
		elif CountrysideLayout.in_water(plan, foot, front):
			continue
		elif built < wanted:
			var kind := "cottage_slate" if rng.randf() < 0.3 else house_kind
			_cottage(plan, rng, places, foot, kind, 0)
			_garden(plan, rng, places, foot, north, scene, 0)
			_yard(plan, rng, places, foot, front, scene)
			built += 1
		else:
			_lot_field(plan, rng, Vector2(x, road), north, scene)
	rng.seed = hash(scene.id + "|village")
	var far_end := field.position.x - START - (LOTS / 2) * LOT - 40.0
	if places.level >= CHAPEL_LEVEL:
		var foot := Vector2(far_end, places.road_at(far_end) - NORTH_ROW - 12.0)
		if not CountrysideLayout.in_water(plan, foot, front):
			var chapel := CountrysideSets._building(
				plan, "chapel", foot, CountrysideSets.BUILDING_SIZE
			)
			places.houses.append(chapel)
			places.chapel = foot + DOOR
			CountrysideSets._small(plan, rng, "graves", foot + Vector2(-112.0, 22.0))
	else:
		_lot_field(plan, rng, Vector2(far_end, places.road_at(far_end)), true, scene)
	_lot_field(plan, rng, Vector2(far_end - 40.0, places.road_at(far_end - 40.0)), false, scene)
	# The village's beasts on the common past the south fields.
	if scene.season in ["summer", "autumn"]:
		var common := Vector2(field.position.x - 520.0, places.road_at(-520.0) + 300.0)
		var kind := 0.0 if rng.randf() < 0.6 else 1.0
		for i in rng.randi_range(4, 6):
			var spot := common + Vector2(rng.randf_range(-150.0, 150.0), rng.randf_range(-30, 30))
			if not CountrysideLayout.in_water(plan, spot, front):
				plan.herds.append(Vector3(spot.x, spot.y, kind))
	# The hamlets outside the walls.
	var middle := field.position.x + HAMLET_X
	for north: bool in [true, false]:
		var part := 1 if north else 2
		var count := HAMLET[places.level]
		var y := field.position.y - HAMLET_DEPTH.x if north else field.end.y + HAMLET_DEPTH.y
		places.lanes[part] = y + 16.0
		for i in count:
			var x := middle + (i - (count - 1) * 0.5) * HAMLET_STEP + rng.randf_range(-12, 12)
			var foot := Vector2(x, y + rng.randf_range(-4.0, 4.0))
			if CountrysideLayout.in_water(plan, foot, front):
				continue
			var kind := house_kind if rng.randf() < 0.7 else "cottage_slate"
			_cottage(plan, rng, places, foot, kind, part)
			_garden(plan, rng, places, foot, north, scene, part)
			_yard(plan, rng, places, foot, front, scene)
	if plundered:
		_plunder(places)
	# The road out to the keep: from the street's east end along the road into the courtyard.
	var keep_x := gate.x - (gate.x - field.position.x) * 0.62
	for x: float in [field.position.x - START, field.position.x + 40.0, keep_x]:
		places.to_keep.append(Vector2(x, places.road_at(x) + 2.0))
	return places


## The road's middle at [param x] (projected): the ground shader's road_line().
static func road_y(field: Rect2, gate_y: float, x: float) -> float:
	var off := maxf(field.position.x - x, x - field.end.x)
	var wander := 22.0 * sin(x * 0.0041 + 1.3) + 9.0 * sin(x * 0.0113)
	return gate_y + 7.0 + wander * smoothstep(0.0, 260.0, off)


## The picture a cottage or the chapel covers (projected px).
static func cover(item: CountrysideLayout.Item) -> Rect2:
	var kit := EnvironmentKit.sheet("buildings")
	var box := COTTAGE_BOX
	if kit != null and item.cell < kit.props.size() and kit.props[item.cell] == "chapel":
		box = CHAPEL_BOX
	return Rect2(item.foot + box.position * item.size, box.size * item.size)


static func _cottage(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	places: Places,
	foot: Vector2,
	kind: String,
	part: int
) -> void:
	var size := CountrysideSets.BUILDING_SIZE * rng.randf_range(0.94, 1.04)
	var home := CountrysideSets._building(plan, kind, foot, size)
	CountrysideSets._life(home, "smoke", CountrysideSets.CHIMNEY)
	places.houses.append(home)
	places.homes.append(foot + DOOR * size)
	places.home_parts.append(part)


## A garden plot behind a cottage (north of a north-row one, south of a south-row one), with
## a fence along its far side.
static func _garden(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	places: Places,
	foot: Vector2,
	north: bool,
	scene: CountryScene,
	part: int
) -> void:
	var away := -1.0 if north else 1.0
	var reach := 60.0 if north else 30.0
	var centre := foot + Vector2(rng.randf_range(-10.0, 14.0), away * (reach + GARDEN.y * 0.5))
	var crop := "greens" if rng.randf() < 0.65 else "furrows"
	match scene.season:
		"winter":
			crop = "snow"
		"ash":
			crop = "fallow"
	if CountrysideLayout._parcel(plan, rng, centre, GARDEN, crop, 0.15):
		places.gardens.append(centre + Vector2(0.0, 6.0))
		places.garden_parts.append(part)
		var fence := "wattle_x" if scene.season != "winter" else "drystone_x"
		var edge := centre.y + away * (GARDEN.y * 0.5 + 4.0)
		CountrysideSets._fence(
			plan, fence, centre.x - GARDEN.x * 0.5, centre.x + GARDEN.x * 0.5, edge
		)


## The green on the road: the well under the village oak, and a market stall once the village
## has grown.
static func _green(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	places: Places,
	road: Vector2,
	front: Vector4,
	scene: CountryScene
) -> void:
	var well := road + Vector2(6.0, -40.0)
	if CountrysideLayout.in_water(plan, well, front):
		return
	CountrysideLayout.tree(plan, rng, road + Vector2(44.0, -96.0), scene, 1.1)
	CountrysideSets._small(plan, rng, "well", well)
	places.well = well + Vector2(-22.0, 6.0)
	places.green = road + Vector2(-34.0, -20.0)
	if places.level >= STALL_LEVEL:
		var stall := road + Vector2(-58.0, -46.0)
		CountrysideProps._put(plan, rng, "market_stall", stall)
		places.stall = stall + Vector2(4.0, 8.0)


## Yard things beside a cottage: a woodpile, hens, the washing, a pigsty... on the side away
## from its alley, and one more beside its garden (the lots further from the keep are not laid
## out yet: nothing goes west of the alley).
static func _yard(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	places: Places,
	foot: Vector2,
	front: Vector4,
	scene: CountryScene
) -> void:
	var choice: Array = CountrysideProps.YARD_PROPS.get(
		scene.season, CountrysideProps.YARD_PROPS["summer"]
	)
	var spots: Array[Vector2] = [
		foot + Vector2(rng.randf_range(92.0, 100.0), rng.randf_range(-4.0, 10.0)),
		foot + Vector2(rng.randf_range(84.0, 96.0), rng.randf_range(-70.0, -50.0)),
	]
	for spot in spots:
		var prop := str(choice[rng.randi() % choice.size()])
		if _clear(plan, places, spot, front):
			CountrysideProps._put(plan, rng, prop, spot)


## A field where no cottage stands yet: a strip of the village's open field, reaching from the
## road to the gardens' line.
static func _lot_field(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	road: Vector2,
	north: bool,
	scene: CountryScene
) -> void:
	var away := -1.0 if north else 1.0
	var size := Vector2(LOT - 22.0, rng.randf_range(150.0, 185.0))
	var centre := road + Vector2(0.0, away * (26.0 + size.y * 0.5))
	var crops := scene.farms.duplicate()
	crops.append("greens")
	var crop := crops[rng.randi() % crops.size()]
	if crop == "pasture":
		crop = "fallow"
	CountrysideLayout._parcel(plan, rng, centre, size, crop, 0.2)


## Whether a yard prop may stand at [param spot]: off the road, the plots and the cottages.
static func _clear(
	plan: CountrysideLayout.Plan, places: Places, spot: Vector2, front: Vector4
) -> bool:
	if plan.field.grow(CountrysideDetails.TALL_CLEAR).has_point(spot):
		return false
	if (
		absf(spot.y - places.road_at(spot.x)) < 30.0
		or CountrysideLayout.in_water(plan, spot, front)
	):
		return false
	if CountrysideDetails._on_parcel(plan, spot, -8.0):
		return false
	for house in places.houses:
		if cover(house).grow(10.0).has_point(spot):
			return false
	for item in plan.items:
		if item.sheet == "props" and item.foot.distance_to(spot) < 40.0:
			return false
	return true


## After a night raid two cottages burn: blackened, with a fire and heavy smoke.
static func _plunder(places: Places) -> void:
	var burned := 0
	for home in places.houses:
		if burned >= 2 or home.foot.distance_to(places.chapel) < 30.0:
			continue
		home.tint = Color(0.68, 0.6, 0.55)
		home.life = "blaze"
		home.anchor = Vector2(8.0, -30.0) * home.size
		burned += 1
