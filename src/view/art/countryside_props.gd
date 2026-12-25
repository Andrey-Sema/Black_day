class_name CountrysideProps
extends RefCounted
## Everyday life round the countryside, from the "props" kit sheet: yards round every cottage
## and barn (washing on the line, hens, a pigsty, the woodpile, a trough, pumpkins), tools left
## at the parcels, felled timber and charcoal burners at the woods' edge, signposts and a
## wayside cross where the road leaves the field, horses and goats grazing near the farms and
## the litter of earlier fighting along the enemy's approach. Like the rest of the countryside
## it stands only past the field and never on a parcel, in water or on another prop.

## How far props keep from other props (projected px; depth counts double).
const SPACING: float = 34.0
## Props round a farm building: the nearest and furthest from its foot.
const YARD := Vector2(64.0, 150.0)
## Yard props by season (kit names); pumpkins and washing need a mild season.
const YARD_PROPS: Dictionary[String, Array] = {
	"summer":
	[
		"laundry_line",
		"chicken_coop",
		"woodpile",
		"trough",
		"pigsty",
		"pumpkins",
		"crates_sacks",
		"wheelbarrow",
		"cart",
		"dovecote"
	],
	"autumn":
	[
		"woodpile",
		"pumpkins",
		"chicken_coop",
		"trough",
		"crates_sacks",
		"pigsty",
		"wheelbarrow",
		"cart"
	],
	"winter": ["woodpile", "crates_sacks", "trough", "woodpile", "cart"],
	"ash": ["broken_cart", "crates_sacks", "battle_debris", "woodpile"],
}
## Timber work and wayside things at the woods' edge, one every this many px or so.
const EDGE_STEP := Vector2(360.0, 720.0)
const EDGE_PROPS: Array[String] = [
	"fallen_log", "tree_stumps", "woodpile", "fallen_log", "charcoal_mound", "cairn"
]
## Where the charcoal mound's smoke rises from its foot (projected px at size 1).
const VENT := Vector2(0.0, -20.0)
## The props sheet is baked small: drawn at this size it matches the cottages and the carts.
const SIZE: float = 1.6
## Herd kinds in Plan.herds (z): CountryLife draws 2 and 3 from this sheet.
const HORSE: float = 2.0
const GOAT: float = 3.0
## Farm buildings that get a yard of props round them.
const FARMS: Array[String] = [
	"cottage_thatch",
	"cottage_stone",
	"great_barn",
	"farmhouse",
	"fisher_hut",
	"granary",
	"hay_barn",
	"smithy",
	"beekeeper",
]
## Red deer at the woods' edge: one group about every this many woodland props.
const DEER_EVERY: int = 3
## Meadow clumps (living countryside): the open country past the field is tried on a grid of
## MEADOW_STEP (projected px), each point shaken by up to half a step, and a clump of trees,
## bushes or flowers stands where nothing else is near (MEADOW_ROOM spacings): no bare patches
## and no rows.
const MEADOW_STEP := Vector2(230.0, 110.0)
const MEADOW_ROOM: float = 2.6
## What a meadow clump is by season: trees (kit "trees") and undergrowth (kit "small").
const MEADOW_TREES: Dictionary[String, Array] = {
	"summer": ["oak", "birch", "oak", "beech"],
	"autumn": ["oak_autumn", "birch_autumn", "beech_autumn", "oak"],
	"winter": ["pine_snow", "birch", "dead"],
	"ash": ["charred", "dead", "charred"],
}
const MEADOW_UNDER: Dictionary[String, Array] = {
	"summer": ["bush", "bush_flowering", "bush_flowering"],
	"autumn": ["bush_autumn", "bush", "bush_autumn"],
	"winter": ["bush", "boulder"],
	"ash": ["stump", "boulder", "stump"],
}
## Water a meadow clump counts as near (projected px): there it is willows and reeds.
const WATER_NEAR: float = 140.0


static func dress(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	gate: Vector2,
	front: Vector4,
	scene: CountryScene
) -> void:
	_yards(plan, rng, front, scene)
	_tools(plan, rng, front)
	_woods_edge(plan, rng, front, scene)
	_wayside(plan, rng, gate, front)
	_aftermath(plan, rng, gate, front, scene)
	_meadows(plan, rng, front, scene)


## Props round every cottage and barn, and a horse or goats grazing beside the farm.
static func _yards(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, front: Vector4, scene: CountryScene
) -> void:
	var choice: Array = YARD_PROPS.get(scene.season, YARD_PROPS["summer"])
	var farms: Array[Vector2] = []
	for item: CountrysideLayout.Item in plan.items.duplicate():
		if item.sheet not in ["buildings", "village"] or item.cell < 0:
			continue
		if EnvironmentKit.sheet(item.sheet).props[item.cell] in FARMS and item.size > 0.0:
			farms.append(item.foot)
	for home in farms:
		var wanted := rng.randi_range(2, 4)
		var tries := 0
		while wanted > 0 and tries < 14:
			tries += 1
			var turn := rng.randf_range(0.0, TAU)
			var reach := rng.randf_range(YARD.x, YARD.y)
			var spot := home + Vector2(cos(turn) * reach, sin(turn) * reach * 0.55)
			if _free(plan, spot, front):
				var thing := str(choice[rng.randi() % choice.size()])
				_put(plan, rng, thing, spot)
				CountrysideYards.beasts(plan, rng, thing, spot)
				wanted -= 1
		if scene.season in ["summer", "autumn"] and rng.randf() < 0.6:
			var pasture := home + Vector2(rng.randf_range(-220.0, 220.0), rng.randf_range(-50, 50))
			if _free(plan, pasture, front, 2.0):
				var kind := HORSE if rng.randf() < 0.5 else GOAT
				for i in rng.randi_range(1, 2):
					plan.herds.append(Vector3(pasture.x + i * 26.0, pasture.y + i * 8.0, kind))


## A plough or a wheelbarrow left at the corner of some parcels.
static func _tools(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, front: Vector4
) -> void:
	for parcel in plan.parcels:
		if rng.randf() > 0.3:
			continue
		var centre := Vector2(parcel.x, parcel.y * BattleSpace.DEPTH)
		var half := Vector2(parcel.z, parcel.w * BattleSpace.DEPTH)
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var spot := centre + Vector2(side * (half.x + 16.0), half.y * rng.randf_range(-0.5, 0.6))
		if _free(plan, spot, front):
			_put(plan, rng, "plough" if rng.randf() < 0.5 else "wheelbarrow", spot)


## Felled timber, charcoal burners and the odd cairn just in front of the tree line.
static func _woods_edge(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, front: Vector4, scene: CountryScene
) -> void:
	var field := plan.field
	for side in 2:
		var along := field.position.x - 1200.0 + rng.randf_range(0.0, EDGE_STEP.x)
		while along < field.end.x + 1200.0:
			var depth := (
				CountrysideLayout.forest_edge(plan, along, side)
				* CountrysideLayout.wildness(plan, along)
			)
			var y := field.position.y - depth + 24.0 if side == 0 else field.end.y + depth - 18.0
			var spot := Vector2(along, y + rng.randf_range(-6.0, 6.0))
			along += rng.randf_range(EDGE_STEP.x, EDGE_STEP.y)
			if not _free(plan, spot, front):
				continue
			if rng.randi() % DEER_EVERY == 0 and scene.season != "ash":
				var away := -1.0 if side == 0 else 1.0
				for i in rng.randi_range(2, 3):
					# Out on the grass before the trees; from the south their crowns hide more.
					var out := (34.0 if side == 0 else 130.0) + i * 11.0
					var deer := spot + Vector2(i * 30.0 - 20.0, -away * out)
					plan.herds.append(Vector3(deer.x, deer.y, CountrysideSets.DEER))
			var prop: String = EDGE_PROPS[rng.randi() % EDGE_PROPS.size()]
			if prop == "charcoal_mound" and scene.season == "winter":
				prop = "fallen_log"
			var item := _put(plan, rng, prop, spot)
			if prop == "charcoal_mound" and item != null:
				item.life = "smoke"
				item.anchor = VENT * item.size


## Where the road leaves the field west and east: a signpost and a wayside cross or milestone.
static func _wayside(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, gate: Vector2, front: Vector4
) -> void:
	var field := plan.field
	var exits: Array[Vector2] = [
		Vector2(field.position.x - 70.0, 0.0), Vector2(field.end.x + 90.0, 0.0)
	]
	for exit in exits:
		exit.y = CountryGround.road_y(plan, exit.x)
		var north := exit + Vector2(rng.randf_range(-20.0, 20.0), -48.0)
		var south := exit + Vector2(rng.randf_range(-20.0, 20.0), 52.0)
		if _free(plan, north, front):
			_put(plan, rng, "wayside_cross" if exit.x < gate.x else "milestone", north)
		if _free(plan, south, front):
			_put(plan, rng, "signpost", south)


## The approach has seen fighting before: broken carts, shields and spears in the grass.
static func _aftermath(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	gate: Vector2,
	front: Vector4,
	scene: CountryScene
) -> void:
	var field := plan.field
	var count := 6 if scene.season == "ash" else 3
	for i in count:
		var north := rng.randf() < 0.5
		var x := rng.randf_range(gate.x + 400.0, field.end.x - 200.0)
		var y := (
			field.position.y - rng.randf_range(34.0, 90.0)
			if north
			else field.end.y + rng.randf_range(30.0, 80.0)
		)
		var spot := Vector2(x, y)
		if _free(plan, spot, front):
			_put(plan, rng, "battle_debris" if rng.randf() < 0.7 else "broken_cart", spot)


## Clumps over the open meadows past the field, between the forest and the field's edge: a
## tree or two with undergrowth, willows and reeds by the water, burnt trunks in the ash.
static func _meadows(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, front: Vector4, scene: CountryScene
) -> void:
	var field := plan.field
	var trees: Array = MEADOW_TREES.get(scene.season, MEADOW_TREES["summer"])
	var under: Array = MEADOW_UNDER.get(scene.season, MEADOW_UNDER["summer"])
	for side in 2:
		var x := field.position.x - 1100.0
		while x < field.end.x + 1100.0:
			var depth := (
				CountrysideLayout.forest_edge(plan, x, side) * CountrysideLayout.wildness(plan, x)
			)
			# South of the field a crown rises toward it: the clumps keep further off there.
			var y := CountrysideDetails.TALL_CLEAR + (40.0 if side == 0 else 120.0)
			while y < depth - 50.0:
				var jitter := Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5))
				var spot := Vector2(x, 0.0) + jitter * MEADOW_STEP
				spot.y += field.position.y - y if side == 0 else field.end.y + y
				if _free(plan, spot, front, MEADOW_ROOM):
					_clump(plan, rng, spot, front, trees, under)
				y += MEADOW_STEP.y * rng.randf_range(0.8, 1.25)
			x += MEADOW_STEP.x * rng.randf_range(0.8, 1.2)


static func _clump(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	spot: Vector2,
	front: Vector4,
	trees: Array,
	under: Array
) -> void:
	var wet := false
	for turn in 4:
		var probe := spot + Vector2.from_angle(turn * PI / 2.0) * WATER_NEAR
		wet = wet or CountrysideLayout.in_water(plan, probe, front)
	var pick := rng.randf()
	if wet:
		_stamp(plan, rng, "trees", "willow", spot, 0.9)
		_stamp(plan, rng, "small", "reeds", spot + Vector2(rng.randf_range(-40, 40), 22), 1.0)
	elif pick < 0.45:
		_stamp(plan, rng, "trees", str(trees[rng.randi() % trees.size()]), spot, 0.85)
		if rng.randf() < 0.5:
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			var second := spot + Vector2(rng.randf_range(28, 46) * side, 10)
			_stamp(plan, rng, "trees", str(trees[rng.randi() % trees.size()]), second, 0.75)
	if not wet:
		for k in rng.randi_range(1, 3):
			var bush := spot + Vector2(rng.randf_range(-36, 36), rng.randf_range(4, 20))
			_stamp(plan, rng, "small", str(under[rng.randi() % under.size()]), bush, 0.9)


## Puts the kit prop [param prop] of [param sheet] at [param at] (a size near [param size]).
static func _stamp(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	sheet: String,
	prop: String,
	at: Vector2,
	size: float
) -> void:
	var cells := EnvironmentKit.cells(sheet, prop)
	if cells.is_empty():
		return
	var cell := cells[rng.randi() % cells.size()]
	plan.add(CountrysideLayout.Item.new(sheet, cell, at, size * rng.randf_range(0.9, 1.1)))


## Whether a prop may stand at [param spot]: open country past the field, off the parcels and
## [param room] times [constant SPACING] from every other prop.
static func _free(
	plan: CountrysideLayout.Plan, spot: Vector2, front: Vector4, room: float = 1.0
) -> bool:
	if plan.field.grow(CountrysideDetails.TALL_CLEAR).has_point(spot) or plan.is_reserved(spot):
		return false
	if not CountrysideDetails._in_open_country(plan, spot, front):
		return false
	if CountrysideDetails._on_parcel(plan, spot, -8.0):
		return false
	var gap := SPACING * room
	for item in plan.items:
		var apart := item.foot - spot
		apart.y *= 2.0
		var reach := gap * (2.2 if item.sheet in ["buildings", "landmarks", "village"] else 1.0)
		if apart.length() < reach:
			return false
	return true


static func _put(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, prop: String, spot: Vector2
) -> CountrysideLayout.Item:
	if CountrysideYards.joins(prop):
		return CountrysideYards.put(
			plan, prop, spot, CountrysideYards.SIZE * rng.randf_range(0.92, 1.08)
		)
	var cells := EnvironmentKit.cells("props", prop)
	if cells.is_empty():
		return null
	var cell := cells[rng.randi() % cells.size()]
	return plan.add(
		CountrysideLayout.Item.new("props", cell, spot, SIZE * rng.randf_range(0.92, 1.08))
	)
