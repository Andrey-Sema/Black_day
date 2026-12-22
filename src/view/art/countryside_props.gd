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
		"hens",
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
		"hens"
	],
	"winter": ["woodpile", "crates_sacks", "trough", "woodpile", "hens"],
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


## Props round every cottage and barn, and a horse or goats grazing beside the farm.
static func _yards(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, front: Vector4, scene: CountryScene
) -> void:
	var kit := EnvironmentKit.sheet("buildings")
	if kit == null:
		return
	var choice: Array = YARD_PROPS.get(scene.season, YARD_PROPS["summer"])
	var farms: Array[Vector2] = []
	for item: CountrysideLayout.Item in plan.items.duplicate():
		if item.sheet != "buildings" or item.cell >= kit.props.size():
			continue
		if kit.props[item.cell] in ["cottage", "cottage_slate", "barn"]:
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
				_put(plan, rng, str(choice[rng.randi() % choice.size()]), spot)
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
		Vector2(field.position.x - 70.0, gate.y), Vector2(field.end.x + 90.0, gate.y)
	]
	for exit in exits:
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
		var reach := gap * (2.2 if item.sheet in ["buildings", "landmarks"] else 1.0)
		if apart.length() < reach:
			return false
	return true


static func _put(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, prop: String, spot: Vector2
) -> CountrysideLayout.Item:
	var cells := EnvironmentKit.cells("props", prop)
	if cells.is_empty():
		return null
	var cell := cells[rng.randi() % cells.size()]
	return plan.add(
		CountrysideLayout.Item.new("props", cell, spot, SIZE * rng.randf_range(0.92, 1.08))
	)
