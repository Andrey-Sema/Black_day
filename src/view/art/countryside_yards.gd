class_name CountrysideYards
extends RefCounted
## What stands round the houses, from the "yard" kit sheet (tools/art/bake_yard.py): fences whose
## panels join into one line, trodden paths from the doors to the road, the gardens with their
## apple trees, and the things of each trade - the pigsty by the farm, the wash by the dyer, the
## hives by the beekeeper. The paths, the worn earth and the grass of a yard lie on the plan's
## ground, under everything that stands.

## How far (field px) a close keeps off the middle of a cart track.
const ROAD_VERGE: float = 26.0
## Yard things are drawn at this size: it goes with the houses' BUILDING_SIZE.
const SIZE: float = 1.2
## A fence panel's length along x and along y (projected px; bake_yard.py).
const PANEL := Vector2(24.0, 12.0)
## Trodden path: a stamp every PATH_STEP px along it (projected).
const PATH_STEP: float = 9.0
## Garden plot of a house (projected px): whole fence panels.
const GARDEN := Vector2(120.0, 60.0)
## The plot lies this far past the foot of a house that stands south of its road.
const GARDEN_SOUTH: float = 34.0
## Hens, pigs and a dog keep this near their place, so they need no open pasture.
const PIG: float = 6.0
const HEN: float = 7.0
const DARK_HEN: float = 8.0
## What each trade keeps in its yard, best first (kit names).
const YARDS: Dictionary[String, Array] = {
	"cottage_thatch": ["chicken_coop", "laundry_line", "woodpile", "pumpkins"],
	"cottage_stone": ["dovecote", "woodpile", "laundry_line", "wheelbarrow"],
	"farmhouse": ["pigsty", "chicken_coop", "haystack", "cart"],
	"smithy": ["woodpile", "cart", "trough"],
	"bakery": ["woodpile", "crates_sacks", "wheelbarrow"],
	"tavern": ["trough", "cart", "crates_sacks"],
	"carpentry": ["woodpile", "cart", "shed"],
	"dyer": ["laundry_line", "trough", "crates_sacks"],
	"potter": ["woodpile", "wheelbarrow", "shed"],
	"merchant": ["cart", "crates_sacks", "trough"],
	"brewery": ["crates_sacks", "cart", "woodpile"],
	"beekeeper": ["beehives", "shed", "dovecote"],
	"granary": ["cart", "crates_sacks"],
	"great_barn": ["haystack", "haystack", "cart"],
}
## Not out in the snow or the ash.
const MILD: Array[String] = ["laundry_line", "pumpkins", "beehives"]
## Trades with an apple tree or two in the garden.
const ORCHARDS: Array[String] = ["cottage_thatch", "cottage_stone", "farmhouse", "beekeeper"]


## The yard prop [param prop] standing at [param at] (null: the sheet has none).
static func put(
	plan: CountrysideLayout.Plan, prop: String, at: Vector2, size: float = SIZE
) -> CountrysideLayout.Item:
	var cells := EnvironmentKit.cells("yard", prop)
	if cells.is_empty():
		return null
	var cell := cells[absi(hash(at)) % cells.size()]
	return plan.add(CountrysideLayout.Item.new("yard", cell, at, size))


## Whether fence [param prop] ("wattle_x") comes in joining panels.
static func joins(prop: String) -> bool:
	return not EnvironmentKit.cells("yard", prop).is_empty()


## One straight run of [param kind] along x, its middle kept and its length rounded to whole
## panels, closed by a post.
static func fence_x(
	plan: CountrysideLayout.Plan, kind: String, from: float, to: float, y: float
) -> void:
	var count := maxi(1, roundi((to - from) / PANEL.x))
	var x := (from + to - count * PANEL.x) * 0.5
	for i in count:
		put(plan, kind + "_x", Vector2(x + (i + 0.5) * PANEL.x, y), 1.0)
	put(plan, kind + "_post", Vector2(x + count * PANEL.x, y), 1.0)


## One straight run along y from [param from] south to [param to].
static func fence_y(
	plan: CountrysideLayout.Plan, kind: String, x: float, from: float, to: float
) -> void:
	var count := maxi(1, roundi((to - from) / PANEL.y))
	for i in count:
		put(plan, kind + "_y", Vector2(x, from + (i + 1) * PANEL.y), 1.0)
	put(plan, kind + "_post", Vector2(x, from + count * PANEL.y + 0.1), 1.0)


## A fence round [param area] whose corners meet; [param sides] names the ones it has: "n", "s",
## "w", "e".
static func fence_round(
	plan: CountrysideLayout.Plan, kind: String, area: Rect2, sides: String
) -> void:
	var across := maxi(1, roundi(area.size.x / PANEL.x)) * PANEL.x
	var down := maxi(1, roundi(area.size.y / PANEL.y)) * PANEL.y
	var west := area.get_center().x - across * 0.5
	var north := area.get_center().y - down * 0.5
	if "n" in sides:
		fence_x(plan, kind, west, west + across, north)
	if "w" in sides:
		fence_y(plan, kind, west, north, north + down)
	if "e" in sides:
		fence_y(plan, kind, west + across, north, north + down)
	if "s" in sides:
		fence_x(plan, kind, west, west + across, north + down)


## [param at] moved towards the field until a close of [param half] size round it lies off the
## roads; as it was where nothing near is free.
static func off_roads(plan: CountrysideLayout.Plan, at: Vector2, half: Vector2) -> Vector2:
	if plan.roads.is_empty():
		return at
	var towards := signf(plan.field.get_center().y - at.y)
	for step in 12:
		for side: float in [towards, -towards]:
			var spot := at + Vector2(0.0, side * step * 12.0)
			var free := true
			for i in 7:
				for y: float in [-1.0, 0.0, 1.0]:
					var edge := spot + Vector2(lerpf(-1.0, 1.0, i / 6.0), y) * half
					var ground := edge / Vector2(1.0, BattleSpace.DEPTH)
					free = free and CastleWays.distance(plan.roads, ground) > ROAD_VERGE
			if free:
				return spot
	return at


## A fence all round [param area] with a gateway in the middle of its south side.
static func paddock(plan: CountrysideLayout.Plan, kind: String, area: Rect2) -> void:
	plan.closes.append(area.grow(10.0))
	fence_round(plan, kind, area, "nwe")
	var across := maxi(1, roundi(area.size.x / PANEL.x)) * PANEL.x
	var down := maxi(1, roundi(area.size.y / PANEL.y)) * PANEL.y
	var middle := area.get_center()
	var south := middle.y + down * 0.5
	fence_x(plan, kind, middle.x - across * 0.5, middle.x - PANEL.x, south)
	put(plan, kind + "_post", Vector2(middle.x + PANEL.x, south), 1.0)
	fence_x(plan, kind, middle.x + PANEL.x, middle.x + across * 0.5, south)


## A trodden path through [param points] on the plan's ground.
static func path(
	plan: CountrysideLayout.Plan, points: PackedVector2Array, size: float = 1.15
) -> void:
	var cells := EnvironmentKit.cells("yard", "path")
	if cells.is_empty():
		return
	for i in points.size() - 1:
		var steps := maxi(1, roundi(points[i].distance_to(points[i + 1]) / (PATH_STEP * size)))
		for k in steps:
			var at := points[i].lerp(points[i + 1], (k + 0.5) / steps)
			var dice := absi(hash(at.round()))
			at += Vector2(dice % 7 - 3, (dice / 7) % 5 - 2) * 0.7
			var wide := size * (0.92 + 0.02 * ((dice / 35) % 9))
			var stamp := CountrysideLayout.Item.new("yard", cells[dice % cells.size()], at, wide)
			stamp.tint = _ground_tint(plan)
			plan.ground.append(stamp)


## The worn earth before a door or round a well.
static func worn(plan: CountrysideLayout.Plan, at: Vector2, size: float) -> void:
	var cells := EnvironmentKit.cells("yard", "worn")
	if cells.is_empty():
		return
	var stamp := CountrysideLayout.Item.new("yard", cells[absi(hash(at)) % cells.size()], at, size)
	stamp.tint = _ground_tint(plan)
	plan.ground.append(stamp)


static func _ground_tint(plan: CountrysideLayout.Plan) -> Color:
	var tint := plan.tint.lerp(Color.WHITE, 0.4)
	tint.a = 0.85
	return tint


## A house's moving parts from its bake: the smoke of its stacks, the light of its fire, a
## mill's sails. The second and later ones ride on unseen companions (cell -1 is never drawn).
static func enliven(
	plan: CountrysideLayout.Plan, house: CountrysideLayout.Item, sails: float = 1.0
) -> void:
	var kit := EnvironmentKit.sheet(house.sheet)
	for part: String in ["smoke", "chimney", "glow", "axle"]:
		var point := EnvironmentKit.anchor(kit, house.cell, part)
		if not point.is_finite():
			continue
		var item := house
		if not house.life.is_empty() or part == "axle":
			item = plan.add(CountrysideLayout.Item.new(house.sheet, -1, house.foot, house.size))
		item.anchor = point * house.size
		match part:
			"smoke", "chimney":
				item.life = "smoke"
			"glow":
				item.life = "glow"
			"axle":
				item.life = "sails"
				item.size = house.size * sails


## The path from a house's door to its road or lane at [param road_y]; a house that stands
## south of its road is walked round.
static func door_path(
	plan: CountrysideLayout.Plan, house: CountrysideLayout.Item, door: float, road_y: float
) -> void:
	var start := house.foot + Vector2(door * house.size, 7.0)
	worn(plan, start + Vector2(4.0, 2.0), 0.95)
	if road_y > start.y:
		path(plan, PackedVector2Array([start, Vector2(start.x - 5.0, road_y)]))
		return
	var box := CountrysideVillage.cover(house)
	var side := box.position.x - 9.0
	path(
		plan,
		PackedVector2Array(
			[
				start,
				Vector2(side + 12.0, start.y + 3.0),
				Vector2(side, start.y - 8.0),
				Vector2(side - 4.0, road_y)
			]
		)
	)


## The fenced garden of [param house]: behind it where the road runs in front ([param north]),
## before it otherwise, with an apple tree or two. Returns its middle (INF: no room left).
static func garden(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	house: CountrysideLayout.Item,
	trade: String,
	north: bool,
	scene: CountryScene
) -> Vector2:
	var crop := "greens" if rng.randf() < 0.65 else "furrows"
	match scene.season:
		"winter":
			crop = "snow"
		"ash":
			crop = "fallow"
	var reach := clampf(CountrysideVillage.cover(house).size.y - 8.0, 62.0, 96.0)
	var away := -reach if north else GARDEN_SOUTH
	var centre := house.foot + Vector2(rng.randf_range(-8.0, 10.0), away)
	centre.y += GARDEN.y * (-0.5 if north else 0.5)
	if not CountrysideLayout._parcel(plan, rng, centre, GARDEN - Vector2(14, 12), crop, 0.15):
		return Vector2.INF
	var kind := "wattle" if rng.randf() < 0.55 else "paling"
	if scene.season == "winter" or scene.forest == "crags":
		kind = "drystone"
	var area := Rect2(centre - GARDEN * 0.5, GARDEN)
	fence_round(plan, kind, area, "nwe" if north else "wes")
	if trade in ORCHARDS and scene.season in ["summer", "autumn"]:
		for side: float in [-1.0, 1.0]:
			if rng.randf() < 0.65:
				var spot := centre + Vector2(side * 42.0, rng.randf_range(-12.0, 16.0))
				put(plan, "apple_tree", spot, rng.randf_range(1.0, 1.25))
	return centre


## The things of its trade beside [param house], the beasts that belong to them, and grass and
## flowers where nobody treads.
static func dress(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	places: CountrysideVillage.Places,
	house: CountrysideLayout.Item,
	trade: String,
	front: Vector4,
	scene: CountryScene
) -> void:
	var box := CountrysideVillage.cover(house)
	var foot := house.foot
	var spots: Array[Vector2] = [
		Vector2(box.end.x + rng.randf_range(24.0, 30.0), foot.y + rng.randf_range(-6.0, 6.0)),
		Vector2(box.end.x + rng.randf_range(16.0, 24.0), foot.y - rng.randf_range(48.0, 58.0)),
		Vector2(box.position.x - rng.randf_range(20.0, 26.0), foot.y - rng.randf_range(38.0, 50.0)),
	]
	var things: Array = YARDS.get(trade, [])
	var next := 0
	for spot in spots:
		while next < things.size() and scene.season in ["winter", "ash"] and things[next] in MILD:
			next += 1
		if next >= things.size():
			break
		if clear(plan, places, spot, front):
			var thing := str(things[next])
			put(plan, thing, spot, SIZE * rng.randf_range(0.95, 1.05))
			beasts(plan, rng, thing, spot)
			next += 1
	if trade == "farmhouse":
		plan.herds.append(Vector3(foot.x - 6.0, foot.y + 17.0, CountrysideSets.DOG))
	_grass(plan, rng, places, box, front, scene)


## The beasts of a yard thing: pigs in the sty, hens about the coop.
static func beasts(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, thing: String, spot: Vector2
) -> void:
	match thing:
		"pigsty":
			worn(plan, spot + Vector2(8.0, 10.0), 0.8)
			fence_round(plan, "wattle", Rect2(spot + Vector2(-30, -7), Vector2(72, 36)), "wes")
			for dx: float in [2.0, 23.0]:
				plan.herds.append(Vector3(spot.x + dx, spot.y + rng.randf_range(2.0, 7.0), PIG))
		"chicken_coop":
			for i in rng.randi_range(3, 5):
				var at := spot + Vector2(rng.randf_range(-26, 24), rng.randf_range(5, 16))
				plan.herds.append(Vector3(at.x, at.y, HEN if rng.randf() < 0.55 else DARK_HEN))


static func _grass(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	places: CountrysideVillage.Places,
	box: Rect2,
	front: Vector4,
	scene: CountryScene
) -> void:
	var mix: Array = CountrysideDetails.COURT_MIX.get(
		scene.season, CountrysideDetails.COURT_MIX["summer"]
	)
	var area := box.grow_individual(34.0, 40.0, 34.0, 30.0)
	for i in 26:
		var at := area.position + Vector2(rng.randf(), rng.randf()) * area.size
		var prop := CountrysideDetails._pick(rng, mix, rng.randf_range(-0.3, 0.5))
		var size := rng.randf_range(1.2, 1.8)
		if (
			absf(at.y - places.road_at(at.x)) < 30.0
			or box.grow(2.0).has_point(at)
			or CountrysideLayout.in_water(plan, at, front)
			or CountryGround.road_gap(plan, at) < CountrysideDetails.VERGE_CLEAR
			or CountrysideDetails._on_parcel(plan, at, 0.0)
		):
			continue
		var cells := EnvironmentKit.cells("details", prop)
		if not cells.is_empty():
			var cell := cells[rng.randi() % cells.size()]
			var tuft := CountrysideLayout.Item.new("details", cell, at, size)
			tuft.tint = CountrysideDetails.SEASON_TINT.get(scene.season, Color.WHITE)
			plan.ground.append(tuft)


## Whether a yard prop may stand at [param spot]: off the road, the plots and the houses.
static func clear(
	plan: CountrysideLayout.Plan, places: CountrysideVillage.Places, spot: Vector2, front: Vector4
) -> bool:
	if plan.field.grow(CountrysideDetails.TALL_CLEAR).has_point(spot):
		return false
	if absf(spot.y - places.road_at(spot.x)) < 30.0:
		return false
	if CountrysideLayout.in_water(plan, spot, front) or CountryGround.road_gap(plan, spot) < 12.0:
		return false
	if CountrysideDetails._on_parcel(plan, spot, -14.0):
		return false
	for house in places.houses:
		if CountrysideVillage.cover(house).grow(12.0).has_point(spot):
			return false
	for item in plan.items:
		if item.sheet in ["yard", "props", "small"] and item.foot.distance_to(spot) < 34.0:
			return false
	return true
