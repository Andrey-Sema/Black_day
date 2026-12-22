class_name CountrysideVillage
extends RefCounted
## The keep's village (0.20.0): a street of homes and workshops along the road where it leaves
## the field behind the keep - the smithy, the bakery with its oven, the alehouse, the carpenter,
## the dyer, the potter among the cottages and the farm - each with its garden plot and yard, a
## green with the well (and a market stall once the village has grown), a post mill and a
## chapel at the far end of a large village, and farms with their granary and tithe barn
## outside the keep's north and south walls (the painted "village" kit sheet). It grows with
## the keep's houses ([method Settlement.house_level]); its villagers
## ([method Settlement.villagers]) pay their tax every morning and VillageLife walks them about
## and sends them indoors when the enemy comes.
## A night raid leaves it plundered: two cottages burn and smoke the next morning.
##
## The ground it stands on is reserved whatever its size ([member CountrysideLayout.Plan.reserved]):
## the rest of the countryside is laid out round it, so a new house level adds cottages without
## shuffling the farms and the woods. The village is laid out last, with dice of its own.

## Houses of the street by house level 0..6, and of each hamlet.
const HOUSES: Array[int] = [4, 5, 6, 7, 8, 9, 10]
const HAMLET: Array[int] = [1, 1, 2, 2, 3, 3, 3]
## What the street's houses are, in the order the village builds them, and the hamlets'.
const STREET: Array[String] = [
	"cottage_thatch",
	"smithy",
	"farmhouse",
	"cottage_stone",
	"bakery",
	"tavern",
	"carpentry",
	"dyer",
	"cottage_thatch",
	"potter",
]
const HAMLETS: Array[Array] = [
	["farmhouse", "granary", "great_barn"], ["farmhouse", "cottage_thatch", "granary"]
]
## Buildings nobody lives in (no door to go home to).
const STORES: Array[String] = ["granary", "great_barn", "post_mill"]
## Where the door is along each house's front (field px at size 1, from the foot).
const DOORS: Dictionary[String, float] = {
	"cottage_thatch": -12.0,
	"cottage_stone": -8.0,
	"farmhouse": -21.5,
	"smithy": 10.0,
	"bakery": -18.0,
	"tavern": -8.0,
	"carpentry": -17.0,
	"dyer": -30.0,
	"potter": -35.0,
}
## Where someone works at a trade's workplace (from the foot at size 1): the anvil, the oven,
## the sawhorse, the dye vats, the kiln, the byre, the granary steps, the mill sacks.
const WORKS: Dictionary[String, Vector2] = {
	"smithy": Vector2(-15.0, 9.0),
	"bakery": Vector2(39.0, 9.0),
	"carpentry": Vector2(22.0, 9.0),
	"dyer": Vector2(0.0, 9.0),
	"potter": Vector2(16.0, 8.0),
	"farmhouse": Vector2(26.0, 8.0),
	"granary": Vector2(10.0, 10.0),
	"post_mill": Vector2(-17.0, 6.0),
}
## Where villagers come to buy or drink: the alehouse table, the baker's window, the forge.
const SHOPS: Dictionary[String, Vector2] = {
	"tavern": Vector2(8.0, 8.0), "bakery": Vector2(6.0, 8.0), "smithy": Vector2(-26.0, 9.0)
}
## The chapel, the market stall and the mill come at these house levels.
const CHAPEL_LEVEL: int = 4
const STALL_LEVEL: int = 3
const MILL_LEVEL: int = 2
## The mill's sails span this many px (CountryLife draws them; the windmill's are larger).
const MILL_SAILS: float = 0.8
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
const HAMLET_X: float = 110.0
const HAMLET_STEP: float = 170.0
const HAMLET_DEPTH := Vector2(78.0, 150.0)
## The woods stand back this far west of the field for the street (projected px).
const WEST_WOODS: float = 1220.0
## Two-front field: the woods reach its west edge, the western column comes out of the forest.
const WEST_FRONT_WOODS: float = 40.0
## The chapel stands this much larger than the houses.
const CHAPEL_SIZE: float = 1.25
## Two-front fields (CountrysideLayout.Plan.keep_span): houses of both quarters by house level
## (the street's trades in the north quarter, the farms in the south one), lots along each wall
## and how far the lots reach past the castle's corners (projected px).
const QUARTER_HOUSES: Array[int] = [8, 10, 12, 14, 15, 17, 18]
const QUARTER_LOTS: int = 9
## The quarters' house feet this far past the field's north and south edges (projected px):
## the north row clears the wall's battlements, so its lane runs on open ground.
const QUARTER_DEPTH := Vector2(122.0, 150.0)
const QUARTER_FARMS: Array[String] = [
	"farmhouse",
	"cottage_thatch",
	"granary",
	"cottage_stone",
	"farmhouse",
	"great_barn",
	"cottage_thatch",
	"carpentry",
	"farmhouse",
]
## Where someone goes in: a little before the foot.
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
	## Workplaces (WORKS) and shops (SHOPS) with their part of the village.
	var works: PackedVector2Array = []
	var work_parts: PackedInt32Array = []
	var shops: PackedVector2Array = []
	## What each house is (STREET, HAMLETS, chapel, post_mill), as places.houses.
	var trades: PackedStringArray = []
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
	## The north quarter's lane (projected y) on a two-front field; INF along the road.
	var street := INF

	## The middle of the road at [param x] (the north quarter's lane on a two-front field).
	func road_at(x: float) -> float:
		return street if is_finite(street) else CountrysideVillage.road_y(field, gate_y, x)

	## Where someone of [param part] walks at [param x]: the road or the hamlet's lane.
	func lane_at(part: int, x: float) -> float:
		return road_at(x) + 3.0 if part == 0 else lanes[part]


## Reserves the street's and the hamlets' ground before the rest of the countryside is laid
## out: [param taken] keeps the farm bands off the hamlets (field px from the gate).
static func reserve(plan: CountrysideLayout.Plan, gate: Vector2, taken: Array[Vector2]) -> void:
	var field := plan.field
	if plan.keep_span.is_finite():
		_reserve_quarters(plan, gate, taken)
		return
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
	if plan.keep_span.is_finite():
		_quarters(plan, places, front, scene)
		if plundered:
			_plunder(places)
		return places
	var rng := RandomNumberGenerator.new()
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
			var trade := STREET[built % STREET.size()]
			var house := _house(plan, rng, places, foot, trade, 0)
			_garden(plan, rng, places, foot, north, scene, 0)
			_yard(plan, rng, places, house, front, scene)
			built += 1
		else:
			_lot_field(plan, rng, Vector2(x, road), north, scene)
	rng.seed = hash(scene.id + "|village")
	var far_end := field.position.x - START - (LOTS / 2) * LOT - 40.0
	if places.level >= CHAPEL_LEVEL:
		var foot := Vector2(far_end, places.road_at(far_end) - NORTH_ROW - 12.0)
		if not CountrysideLayout.in_water(plan, foot, front):
			var cell := EnvironmentKit.cells("village", "chapel")[0]
			var chapel := plan.add(
				CountrysideLayout.Item.new(
					"village", cell, foot, CountrysideSets.BUILDING_SIZE * CHAPEL_SIZE
				)
			)
			places.houses.append(chapel)
			places.trades.append("chapel")
			places.chapel = foot + DOOR
			CountrysideSets._small(plan, rng, "graves", foot + Vector2(-112.0, 22.0))
	else:
		_lot_field(plan, rng, Vector2(far_end, places.road_at(far_end)), true, scene)
	var mill_x := far_end - 20.0
	if places.level >= MILL_LEVEL:
		var foot := Vector2(mill_x, places.road_at(mill_x) + SOUTH_ROW + 40.0)
		if not CountrysideLayout.in_water(plan, foot, front):
			_house(plan, rng, places, foot, "post_mill", 0)
	else:
		_lot_field(plan, rng, Vector2(mill_x, places.road_at(mill_x)), false, scene)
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
		var roles: Array = HAMLETS[part - 1]
		for i in count:
			var x := middle + (i - (count - 1) * 0.5) * HAMLET_STEP + rng.randf_range(-12, 12)
			var foot := Vector2(x, y + rng.randf_range(-4.0, 4.0))
			if CountrysideLayout.in_water(plan, foot, front):
				continue
			var house := _house(plan, rng, places, foot, str(roles[i]), part)
			if str(roles[i]) not in STORES:
				_garden(plan, rng, places, foot, north, scene, part)
			_yard(plan, rng, places, house, front, scene)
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


## The picture a house or the chapel covers (projected px).
static func cover(item: CountrysideLayout.Item) -> Rect2:
	var box := EnvironmentKit.bounds_of(EnvironmentKit.sheet(item.sheet), item.cell)
	return Rect2(item.foot + box.position * item.size, box.size * item.size)


## A house of [param trade] from the village sheet, with its chimney smoke, the forge's glow,
## the mill's sails; its door, its workplace and its shop go to [param places].
static func _house(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	places: Places,
	foot: Vector2,
	trade: String,
	part: int
) -> CountrysideLayout.Item:
	var kit := EnvironmentKit.sheet("village")
	var cells := EnvironmentKit.cells("village", trade)
	var cell := cells[0] if not cells.is_empty() else 0
	var size := CountrysideSets.BUILDING_SIZE * rng.randf_range(0.95, 1.03)
	var house := plan.add(CountrysideLayout.Item.new("village", cell, foot, size))
	places.houses.append(house)
	places.trades.append(trade)
	var smoke := EnvironmentKit.anchor(kit, cell, "smoke")
	if smoke.is_finite():
		house.life = "smoke"
		house.anchor = smoke * size
	for kind: String in ["chimney", "glow", "axle"]:
		var point := EnvironmentKit.anchor(kit, cell, kind)
		if not point.is_finite():
			continue
		# A second moving part rides on an unseen companion item (cell -1 is never drawn).
		var part_item := plan.add(CountrysideLayout.Item.new("village", -1, foot, size))
		match kind:
			"chimney":
				part_item.life = "smoke"
				part_item.anchor = point * size
			"glow":
				part_item.life = "glow"
				part_item.anchor = point * size / CountrysideSets.BUILDING_SIZE
			"axle":
				part_item.life = "sails"
				part_item.size = CountrysideSets.BUILDING_SIZE * MILL_SAILS
				part_item.anchor = point * size
	if DOORS.has(trade):
		places.homes.append(foot + Vector2(DOORS[trade], DOOR.y) * size)
		places.home_parts.append(part)
	if WORKS.has(trade):
		places.works.append(foot + WORKS[trade] * size)
		places.work_parts.append(part)
	if SHOPS.has(trade) and part == 0:
		places.shops.append(foot + SHOPS[trade] * size)
	return house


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
	var reach := 76.0 if north else 30.0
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
	house: CountrysideLayout.Item,
	front: Vector4,
	scene: CountryScene
) -> void:
	var choice: Array = CountrysideProps.YARD_PROPS.get(
		scene.season, CountrysideProps.YARD_PROPS["summer"]
	)
	var east := cover(house).end.x
	var foot := house.foot
	var spots: Array[Vector2] = [
		Vector2(east + rng.randf_range(30.0, 38.0), foot.y + rng.randf_range(-4.0, 10.0)),
		Vector2(east + rng.randf_range(6.0, 18.0), foot.y + rng.randf_range(-70.0, -50.0)),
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
	var kit := EnvironmentKit.sheet("village")
	var burned := 0
	for i in places.houses.size():
		var home := places.houses[i]
		var ruin := EnvironmentKit.cells("village", places.trades[i] + "_burnt")
		if burned >= 2 or ruin.is_empty():
			continue
		# The burnt-out twin of the house: the fire burns in the hole of its roof.
		home.cell = ruin[0]
		home.life = "blaze"
		home.anchor = EnvironmentKit.anchor(kit, ruin[0], "fire") * home.size
		burned += 1


## The two quarters' lots along the castle ([param north]): x of each lot, nearest the
## middle of the wall first, so a new house level adds a house at the quarter's ends.
static func quarter_lots(plan: CountrysideLayout.Plan) -> PackedFloat32Array:
	var middle := (plan.keep_span.x + plan.keep_span.y) * 0.5
	var lots := PackedFloat32Array()
	for i in QUARTER_LOTS:
		var step := (i + 1) / 2
		lots.append(middle + float(step) * LOT * (1.0 if i % 2 == 1 else -1.0))
	return lots


## The lane in front of a quarter's houses and the houses' feet (projected y).
static func quarter_row(plan: CountrysideLayout.Plan, north: bool) -> float:
	var field := plan.field
	if north:
		return field.position.y - QUARTER_DEPTH.x - plan.outskirts.x
	return field.end.y + QUARTER_DEPTH.y + plan.outskirts.y


static func _reserve_quarters(
	plan: CountrysideLayout.Plan, gate: Vector2, taken: Array[Vector2]
) -> void:
	var lots := quarter_lots(plan)
	var west := lots[lots.size() - 1] - LOT
	var east := lots[lots.size() - 2] + LOT
	for north: bool in [true, false]:
		var row := quarter_row(plan, north)
		var top := row - 150.0 if north else row - 110.0
		plan.reserved.append(Rect2(west, top - (90.0 if north else 0.0), east - west, 300.0))
		for x in lots:
			taken.append(Vector2(x - gate.x, 1.0 if north else -1.0))
	plan.forest_depth.z = WEST_FRONT_WOODS  # the second column's way in: woods to the edge


## The village on a two-front field: a north quarter with the street's trades, the green and
## the mill, and a south quarter of farms with the chapel, both under the castle's long walls,
## out of both columns' way. Villagers carry the tax round the west gate into the keep.
static func _quarters(
	plan: CountrysideLayout.Plan, places: Places, front: Vector4, scene: CountryScene
) -> void:
	var rng := RandomNumberGenerator.new()
	var lots := quarter_lots(plan)
	var wanted := QUARTER_HOUSES[places.level]
	var built: Array[int] = [0, 0]
	for north: bool in [true, false]:
		var part := 0 if north else 2
		var row := quarter_row(plan, north)
		var lane := row + 16.0
		if north:
			places.street = lane
		else:
			places.lanes[2] = lane
		var share := (wanted + (1 if north else 0)) / 2
		for lot in lots.size():
			rng.seed = hash("%s|quarter|%s|%d" % [scene.id, north, lot])
			var x := lots[lot] + rng.randf_range(-12.0, 12.0)
			var foot := Vector2(x, row + rng.randf_range(-4.0, 4.0))
			if CountrysideLayout.in_water(plan, foot, front):
				continue
			if north and lot == 0:
				_green(plan, rng, places, Vector2(x, lane), front, scene)
				continue
			var count := built[0 if north else 1]
			if count >= share:
				_lot_field(plan, rng, Vector2(x, lane - (0.0 if north else 16.0)), north, scene)
				continue
			var trade := (
				STREET[count % STREET.size()]
				if north
				else QUARTER_FARMS[count % QUARTER_FARMS.size()]
			)
			var house := _house(plan, rng, places, foot, trade, part)
			if trade not in STORES:
				_garden(plan, rng, places, foot, north, scene, part)
			_yard(plan, rng, places, house, front, scene)
			built[0 if north else 1] = count + 1
	rng.seed = hash(scene.id + "|quarters")
	# The mill past the north quarter's western end, the chapel past the south one's eastern.
	var west_end := lots[lots.size() - 1] - LOT
	var east_end := lots[lots.size() - 2] + LOT
	if places.level >= MILL_LEVEL:
		var foot := Vector2(west_end, quarter_row(plan, true) - 20.0)
		if not CountrysideLayout.in_water(plan, foot, front):
			_house(plan, rng, places, foot, "post_mill", 0)
	if places.level >= CHAPEL_LEVEL:
		var foot := Vector2(east_end, quarter_row(plan, false) + 8.0)
		if not CountrysideLayout.in_water(plan, foot, front):
			var cell := EnvironmentKit.cells("village", "chapel")[0]
			var chapel := plan.add(
				CountrysideLayout.Item.new(
					"village", cell, foot, CountrysideSets.BUILDING_SIZE * CHAPEL_SIZE
				)
			)
			places.houses.append(chapel)
			places.trades.append("chapel")
			places.chapel = foot + DOOR
			CountrysideSets._small(plan, rng, "graves", foot + Vector2(112.0, 22.0))
	# The beasts graze on the common past the south quarter's gardens.
	if scene.season in ["summer", "autumn"]:
		var middle := (plan.keep_span.x + plan.keep_span.y) * 0.5
		var common := Vector2(middle, quarter_row(plan, false) + 190.0)
		var kind := 0.0 if rng.randf() < 0.6 else 1.0
		for i in rng.randi_range(4, 6):
			var spot := common + Vector2(rng.randf_range(-260.0, 260.0), rng.randf_range(-20, 20))
			if not CountrysideLayout.in_water(plan, spot, front):
				plan.herds.append(Vector3(spot.x, spot.y, kind))
	# The tax goes round the castle's north-west corner and in at the west gate.
	var corner := plan.keep_span.x - 90.0
	var keep_x := plan.keep_span.x + (plan.keep_span.y - plan.keep_span.x) * 0.3
	for point: Vector2 in [
		Vector2(corner, places.street),
		Vector2(corner, plan.keep_span.z + 4.0),
		Vector2(keep_x, plan.keep_span.z + 4.0),
	]:
		places.to_keep.append(point)
