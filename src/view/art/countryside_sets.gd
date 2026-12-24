class_name CountrysideSets
extends RefCounted
## The set pieces that give each story battle its own scene (data/scenes.json): a mill yard,
## a chapel with its graves, a foundry under smoke, a harbour... Each recipe arranges kit props
## round an anchor in the countryside beyond the field's long edge, with the moving parts
## (smoke, sails, fire) CountryLife animates and the herds and birds that live there.

## Every kind of set piece data/scenes.json may name.
const KINDS: Array[String] = [
	"farmstead",
	"mill_yard",
	"orchard",
	"grazing",
	"gallows",
	"graves",
	"caravan",
	"stones",
	"watchtower",
	"crags",
	"chapel",
	"apiary",
	"bridge",
	"ruins",
	"charred",
	"reeds",
	"foundry",
	"abatis",
	"grove",
	"birches",
	"pines",
	"willows",
	"beacons",
	"camp",
	"harbor",
	"boats",
]
## How far past the field's edge a set piece stands (projected px).
const NORTH_DEPTH: float = 165.0
const SOUTH_DEPTH: float = 150.0
## Buildings are drawn a little larger than baked: they read better at the battle zoom.
const BUILDING_SIZE: float = 1.3
## The beacon's fire from its foot at size 1 (projected px; bake_environment.py). The
## buildings baked by tools/art/bake_buildings.py carry their moving parts in kit.json.
const BEACON_FIRE := Vector2(0.0, -62.0)
## Herd kinds in Plan.herds (z) of the living countryside: a farm dog and red deer
## (CountryLife.HERD_KINDS; sheep 0, cow 1, horse 2, goat 3 come first).
const DOG: float = 4.0
const DEER: float = 5.0


static func place(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	piece: CountryScene.SetPiece,
	field: Rect2,
	gate: Vector2,
	front: Vector4,
	scene: CountryScene
) -> void:
	var y := field.position.y - NORTH_DEPTH if piece.north else field.end.y + SOUTH_DEPTH
	var at := Vector2(gate.x + piece.x, y)
	var afloat := piece.kind in ["harbor", "boats"]
	if not afloat and CountrysideLayout.in_water(plan, at, front):
		return
	if piece.kind == "bridge":
		_bridge(plan, rng, field)
	elif piece.kind == "harbor":
		_harbor(plan, rng, field, front)
	elif piece.kind == "boats":
		_boats(plan, rng, field, front)
	else:
		lay(plan, rng, piece.kind, at, front, scene)


## The set piece [param kind] round [param at] (projected px), its yard away from the field.
static func lay(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	kind: String,
	at: Vector2,
	front: Vector4,
	scene: CountryScene
) -> void:
	if CountrysideLayout.in_water(plan, at, front):
		return
	var away := -1.0 if at.y < plan.field.get_center().y else 1.0
	match kind:
		"farmstead":
			_farmstead(plan, rng, at, away, scene)
		"mill_yard":
			_mill_yard(plan, rng, at, away, scene)
		"orchard":
			_orchard(plan, rng, at, scene)
		"grazing":
			_grazing(plan, rng, at)
		"gallows", "graves":
			_graves(plan, rng, at, scene)
		"caravan":
			_caravan(plan, rng, at)
		"stones":
			_stones(plan, rng, at)
		"watchtower":
			_watchtower(plan, rng, at, scene)
		"crags":
			_crags(plan, rng, at)
		"chapel":
			_chapel(plan, rng, at, away)
		"apiary":
			_apiary(plan, rng, at)
		"ruins":
			_ruins(plan, rng, at)
		"charred":
			_cluster(plan, rng, at, ["charred", "dead", "charred"], 5, 90.0)
			_building(plan, "ruin", at + Vector2(70, 0), 1.0)
		"reeds":
			_reeds(plan, rng, at, scene)
		"foundry":
			_foundry(plan, rng, at)
		"abatis":
			_abatis(plan, rng, at)
		"grove":
			_cluster(plan, rng, at, ["oak", "oak", "beech"], 7, 120.0)
		"birches":
			_cluster(plan, rng, at, ["birch", "birch_autumn", "birch"], 8, 120.0)
		"pines":
			_cluster(plan, rng, at, ["pine", "pine"], 8, 120.0)
		"willows":
			_cluster(plan, rng, at - Vector2(120, 0), ["willow", "willow", "poplar"], 4, 60.0)
			_scatter(plan, rng, at, "reeds", 4, 90.0)
			_fisher(plan, rng, at, away, scene)
		"beacons":
			_beacons(plan, at, away)
		"camp":
			_camp(plan, rng, at)


static func _farmstead(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	at: Vector2,
	away: float,
	scene: CountryScene
) -> void:
	# Two kinds of farm, by the set's own dice: a long house with its hay barn and granary, or
	# a cottage and barn with the village forge (living countryside: no two farms alike).
	if rng.randf() < 0.5:
		_home(plan, "farmhouse", at, 16.0)
		_building(plan, "hay_barn", at + Vector2(150, away * 40), BUILDING_SIZE)
		_building(plan, "granary", at + Vector2(-130, away * 46), BUILDING_SIZE)
	else:
		_home(plan, "cottage_stone" if scene.season == "winter" else "cottage_thatch", at, 16.0)
		_building(plan, "great_barn", at + Vector2(136, away * 34), BUILDING_SIZE)
		_home(plan, "smithy", at + Vector2(-138, away * 30), 14.0)
	_small(plan, rng, "haystack", at + Vector2(-80, away * 30))
	_small(plan, rng, "haystack", at + Vector2(-58, away * 46))
	_small(plan, rng, "cart", at + Vector2(52, -away * 30))
	_small(plan, rng, "woodpile", at + Vector2(-52, -away * 10))
	for i in 4:
		plan.herds.append(Vector3(at.x + 220 + i * 18, at.y + away * rng.randf_range(-20, 40), 0))
	plan.herds.append(Vector3(at.x + 30, at.y - away * 44, DOG))


## A fisher's hut among the willows by the water, its boat turned up beside it.
static func _fisher(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	at: Vector2,
	away: float,
	scene: CountryScene
) -> void:
	var spot := at + Vector2(rng.randf_range(10, 60), away * 64)
	if CountrysideLayout.in_water(plan, spot, Vector4.ZERO):
		spot = at + Vector2(0, away * 110)
	var hut := _building(plan, "fisher_hut", spot, BUILDING_SIZE * 0.95)
	if scene.season != "ash":
		_baked(hut, "smoke", "smoke")


static func _mill_yard(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	at: Vector2,
	away: float,
	scene: CountryScene
) -> void:
	_baked(_building(plan, "windmill", at, BUILDING_SIZE * 1.15), "sails", "axle")
	_home(plan, "cottage_thatch", at + Vector2(-130, away * 20), 16.0)
	_small(plan, rng, "cart", at + Vector2(60, -away * 36))
	_small(plan, rng, "stooks", at + Vector2(130, -away * 30))
	_small(plan, rng, "crates_sacks", at + Vector2(-60, -away * 40))
	_building(plan, "granary", at + Vector2(110, away * 52), BUILDING_SIZE * 0.9)
	CountrysideLayout.tree(plan, rng, at + Vector2(-210, away * 10), scene, 1.1)


static func _orchard(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2, scene: CountryScene
) -> void:
	var kinds: Array[String] = ["beech", "oak", "beech"]
	if scene.season == "autumn":
		kinds = ["beech_autumn", "oak_autumn", "beech"]
	at = CountrysideYards.off_roads(plan, at, Vector2(225, 96))
	for row in 4:
		for column in 7:
			var spot := at + Vector2((column - 3) * 58.0 + (row - 1.5) * 16.0, (row - 1.5) * 38.0)
			spot += Vector2(rng.randf_range(-5, 5), rng.randf_range(-3, 3))
			if rng.randf() > 0.08:  # an old tree fallen here and there
				_tree(plan, rng, spot, kinds, 0.74)
	_small(plan, rng, "beehives", at + Vector2(150, 20))
	CountrysideYards.paddock(plan, "wattle", Rect2(at - Vector2(216, 88), Vector2(432, 176)))


static func _grazing(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2) -> void:
	at = CountrysideYards.off_roads(plan, at, Vector2(185, 82))
	for i in 7:
		var spot := at + Vector2(rng.randf_range(-130, 130), rng.randf_range(-50, 50))
		plan.herds.append(Vector3(spot.x, spot.y, 0 if i < 5 else 1))
	plan.herds.append(Vector3(at.x - 150.0, at.y + rng.randf_range(-30, 30), DOG))
	_scatter(plan, rng, at, "bush", 3, 150.0)
	CountrysideYards.paddock(plan, "paling", Rect2(at - Vector2(182, 78), Vector2(364, 156)))


static func _graves(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2, scene: CountryScene
) -> void:
	_small(plan, rng, "graves", at)
	_small(plan, rng, "graves", at + Vector2(56, 18))
	_small(plan, rng, "graves", at + Vector2(-50, 22))
	_tree(plan, rng, at + Vector2(-90, -10), ["dead"], 1.0)
	_tree(plan, rng, at + Vector2(100, -16), ["pine" if scene.season != "ash" else "charred"], 0.9)
	CountrysideYards.paddock(plan, "drystone", Rect2(at - Vector2(122, 36), Vector2(244, 92)))
	plan.roosts.append(at + Vector2(0, -80))


static func _caravan(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2) -> void:
	for i in 3:
		_small(plan, rng, "cart", at + Vector2(i * 64.0 - 64.0, (i % 2) * 8.0))
	_small(plan, rng, "crates_sacks", at + Vector2(-120, 12))
	_small(plan, rng, "crates_sacks", at + Vector2(120, -8))
	var fire := _small(plan, rng, "campfire", at + Vector2(10, 44))
	_life(fire, "fire", Vector2(0, -4))
	_building(plan, "tent_ridge", at + Vector2(-60, 60), 1.0)


static func _stones(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2) -> void:
	_building(plan, "standing_stones", at, 1.5)
	_scatter(plan, rng, at, "boulder", 4, 140.0)
	plan.roosts.append(at + Vector2(0, -90))


static func _watchtower(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2, scene: CountryScene
) -> void:
	_building(plan, "watchtower", at, BUILDING_SIZE)
	var fire := _small(plan, rng, "campfire", at + Vector2(58, 26))
	_life(fire, "fire", Vector2(0, -4))
	_small(plan, rng, "crates_sacks", at + Vector2(-56, 20))
	_fence(plan, "palisade_x", at.x - 90.0, at.x + 110.0, at.y + 60.0)
	_tree(plan, rng, at + Vector2(-140, -20), ["pine" if scene.forest != "forest" else "oak"], 1.0)


static func _crags(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2) -> void:
	for i in 6:
		var spot := at + Vector2(rng.randf_range(-150, 150), rng.randf_range(-50, 50))
		_small(plan, rng, "boulder", spot).size = rng.randf_range(1.3, 2.1)
	_cluster(plan, rng, at + Vector2(0, -40), ["pine"], 4, 150.0)


static func _chapel(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2, away: float
) -> void:
	_building(plan, "chapel", at, BUILDING_SIZE * 1.1)
	_small(plan, rng, "graves", at + Vector2(-130, -away * 20))
	_small(plan, rng, "graves", at + Vector2(-80, -away * 40))
	_tree(plan, rng, at + Vector2(-190, away * 10), ["pine"], 1.0)
	_tree(plan, rng, at + Vector2(150, away * 6), ["pine"], 0.9)
	_fence(plan, "drystone_x", at.x - 200.0, at.x + 160.0, at.y - away * 70.0)
	plan.roosts.append(at + Vector2(-40, -120))


static func _apiary(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2) -> void:
	_home(plan, "beekeeper", at, 18.0)
	_small(plan, rng, "beehives", at + Vector2(104, 26))
	_small(plan, rng, "beehives", at + Vector2(150, 10))
	_scatter(plan, rng, at + Vector2(110, 20), "bush_flowering", 4, 80.0)
	_small(plan, rng, "well", at + Vector2(-80, 30))


static func _bridge(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, field: Rect2) -> void:
	if plan.brook.x < 0.5:
		return
	var at := Vector2(plan.brook.y, field.position.y - plan.brook.z - 120.0)
	_building(plan, "bridge", at, 0.9)
	_cluster(plan, rng, at + Vector2(-120, -10), ["willow", "poplar"], 2, 60.0)
	_scatter(plan, rng, at + Vector2(0, 40), "reeds", 3, 60.0)


static func _ruins(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2) -> void:
	var ruin := _building(plan, "ruin", at, 1.6)
	_life(ruin, "smoke", Vector2(0, -12))
	_building(plan, "ruin", at + Vector2(120, 30), 1.3)
	_tree(plan, rng, at + Vector2(-100, 10), ["charred", "dead"], 1.0)
	_scatter(plan, rng, at, "boulder", 3, 120.0)
	_small(plan, rng, "cart", at + Vector2(60, -40))
	plan.roosts.append(at + Vector2(40, -100))


static func _reeds(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2, scene: CountryScene
) -> void:
	_scatter(plan, rng, at, "reeds", 7, 150.0)
	_tree(plan, rng, at + Vector2(-120, -20), ["willow"], 1.0)
	_tree(plan, rng, at + Vector2(140, -10), ["willow" if scene.season != "ash" else "dead"], 0.9)
	plan.roosts.append(at + Vector2(0, -60))


static func _foundry(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2) -> void:
	var works := _building(plan, "foundry", at, BUILDING_SIZE)
	_baked(works, "smoke", "smoke")
	# The forge's light rides on an unseen twin (size 0): one item has one moving part.
	_baked(_building(plan, "foundry", at, 0.0), "glow", "glow", BUILDING_SIZE)
	_small(plan, rng, "woodpile", at + Vector2(-140, 20))
	_small(plan, rng, "woodpile", at + Vector2(-150, -10))
	_small(plan, rng, "cart", at + Vector2(140, 30))
	_small(plan, rng, "crates_sacks", at + Vector2(120, -20))


static func _abatis(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2) -> void:
	_scatter(plan, rng, at, "stump", 7, 160.0)
	_small(plan, rng, "woodpile", at + Vector2(-60, 10))
	_small(plan, rng, "woodpile", at + Vector2(70, -16))
	_cluster(plan, rng, at + Vector2(0, -60), ["oak", "dead"], 4, 160.0)


static func _beacons(plan: CountrysideLayout.Plan, at: Vector2, away: float) -> void:
	for i in 2:
		var beacon := _building(
			plan, "beacon", at + Vector2(i * 260.0 - 130.0, away * i * 30.0), 1.2
		)
		_life(beacon, "fire", BEACON_FIRE * 1.2)


static func _camp(plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, at: Vector2) -> void:
	var tents: Array[String] = ["tent_round", "tent_ridge", "tent_round", "tent_ridge"]
	for i in tents.size():
		var spot := at + Vector2((i - 1.5) * 78.0, (i % 2) * 34.0 - 17.0)
		_building(plan, tents[i], spot, 1.1)
	var fire := _small(plan, rng, "campfire", at + Vector2(0, 50))
	_life(fire, "fire", Vector2(0, -4))
	_small(plan, rng, "crates_sacks", at + Vector2(170, 30))
	_fence(plan, "palisade_x", at.x - 200.0, at.x + 200.0, at.y + 92.0)


## A fishing quay on the shore of the bay south of a port keep: a pier into the water with
## boats tied up, a cog riding at anchor and a cottage with its nets and barrels ashore.
static func _harbor(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, field: Rect2, front: Vector4
) -> void:
	if front.x != 2:
		return
	var root := field.end.y + 50.0
	var shore := CountrysideLayout.coast_x(plan, front, root)
	_building(plan, "pier", Vector2(shore + 40.0, root + 190.0), 1.9)
	_building(plan, "rowboats", Vector2(shore + 105.0, root + 70.0), 1.6).life = "bob"
	_building(plan, "rowboats", Vector2(shore + 112.0, root + 150.0), 1.5).life = "bob"
	_building(plan, "rowboats", Vector2(shore - 20.0, root + 230.0), 1.5).life = "bob"
	_building(plan, "cog", Vector2(shore + 380.0, root + 260.0), 1.9).life = "bob"
	var land := CountrysideLayout.coast_x(plan, front, root + 40.0)
	_home(plan, "fisher_hut", Vector2(land - 170.0, root + 50.0), 14.0)
	_home(plan, "cottage_stone", Vector2(land - 330.0, root + 20.0), 16.0)
	_small(plan, rng, "crates_sacks", Vector2(land - 50.0, root + 20.0))
	_small(plan, rng, "crates_sacks", Vector2(land - 80.0, root + 45.0))
	_small(plan, rng, "woodpile", Vector2(land - 90.0, root + 95.0))
	_small(plan, rng, "cart", Vector2(land - 250.0, root + 95.0))
	plan.roosts.append(Vector2(shore + 200.0, root + 120.0))


static func _boats(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, field: Rect2, front: Vector4
) -> void:
	if front.x != 1:
		return
	for i in 2:
		var spot := Vector2(front.y + rng.randf_range(-20, 20), field.end.y + 90.0 + i * 70.0)
		_building(plan, "rowboats", spot, 1.1).life = "bob"


static func _cluster(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	at: Vector2,
	kinds: Array[String],
	count: int,
	span: float
) -> void:
	for i in count:
		var spot := at + Vector2(rng.randf_range(-span, span), rng.randf_range(-span, span) * 0.35)
		_tree(plan, rng, spot, kinds, 1.0)


static func _scatter(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	at: Vector2,
	prop: String,
	count: int,
	span: float
) -> void:
	for i in count:
		var spot := at + Vector2(rng.randf_range(-span, span), rng.randf_range(-span, span) * 0.4)
		_small(plan, rng, prop, spot)


static func _tree(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	at: Vector2,
	kinds: Array[String],
	size: float
) -> void:
	var cells := EnvironmentKit.cells("trees", kinds[rng.randi() % kinds.size()])
	if not cells.is_empty():
		var cell := cells[rng.randi() % cells.size()]
		plan.add(CountrysideLayout.Item.new("trees", cell, at, size * rng.randf_range(0.9, 1.12)))


static func _small(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, prop: String, at: Vector2
) -> CountrysideLayout.Item:
	if CountrysideYards.joins(prop):
		return CountrysideYards.put(
			plan, prop, at, CountrysideYards.SIZE * rng.randf_range(0.95, 1.05)
		)
	var cells := EnvironmentKit.cells("small", prop)
	var cell := cells[rng.randi() % cells.size()] if not cells.is_empty() else 0
	return plan.add(CountrysideLayout.Item.new("small", cell, at, rng.randf_range(0.95, 1.1)))


static func _building(
	plan: CountrysideLayout.Plan, prop: String, at: Vector2, size: float
) -> CountrysideLayout.Item:
	# The houses are the village's (bake_homesteads.py), the works and towers on their own sheet,
	# the rest on the kit's landmarks.
	var sheet := ""
	var cells := PackedInt32Array()
	for name: String in ["village", "buildings", "landmarks"]:
		if cells.is_empty():
			sheet = name
			cells = EnvironmentKit.cells(name, prop)
	return plan.add(
		CountrysideLayout.Item.new(sheet, cells[0] if not cells.is_empty() else 0, at, size)
	)


## A house that lives: its smoke and firelight, and the path from its door [param out] px
## towards the viewer.
static func _home(
	plan: CountrysideLayout.Plan, prop: String, at: Vector2, out: float
) -> CountrysideLayout.Item:
	var house := _building(plan, prop, at, BUILDING_SIZE)
	CountrysideYards.enliven(plan, house)
	var door: float = CountrysideVillage.DOORS.get(prop, 0.0)
	CountrysideYards.door_path(plan, house, door, house.foot.y + 7.0 + out)
	return house


static func _fence(
	plan: CountrysideLayout.Plan, prop: String, from: float, to: float, y: float
) -> void:
	if CountrysideYards.joins(prop):
		CountrysideYards.fence_x(plan, prop.trim_suffix("_x"), from, to, y)
		return
	var cells := EnvironmentKit.cells("fences", prop)
	if cells.is_empty():
		return
	var x := from
	while x < to:
		plan.add(CountrysideLayout.Item.new("fences", cells[0], Vector2(x, y), 1.0))
		x += 44.0


## Gives [param item] the moving part [param part] its bake put in kit.json (none: still).
## [param size] scales the anchor when the item itself is an unseen twin of size 0.
static func _baked(
	item: CountrysideLayout.Item, kind: String, part: String, size: float = -1.0
) -> void:
	if item == null:
		return
	var at := EnvironmentKit.anchor(EnvironmentKit.sheet(item.sheet), item.cell, part)
	if not at.is_finite():
		return
	item.life = kind
	item.anchor = at * (item.size if size < 0.0 else size)


static func _life(item: CountrysideLayout.Item, kind: String, anchor: Vector2) -> void:
	if item != null:
		item.life = kind
		item.anchor = anchor * item.size
