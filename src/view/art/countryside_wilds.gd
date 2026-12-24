class_name CountrysideWilds
extends RefCounted
## The woods themselves: which trees grow where (oak and beech, birch, spruce and pine, each
## keeping company with its own kind and mingling where they meet), the glades in them and what
## stands there: an outcrop, a fallen oak, a pool, old stones, and here and there a place with
## a story of its own (docs/art/COUNTRYSIDE.md). The ground shader paints the same stands and
## glades (stonewatch_ground.gdshader, stand_of and woods_depth). Laid out by the scene's hash
## alone, with dice of its own: nothing else in the countryside moves.

const MOST_GLADES: int = 4
## Half a glade's size (projected px) and how much wood is left between it and the meadow.
const GLADE_SIZE := Vector2(118.0, 62.0)
const GLADE_IN: float = 26.0
## Stones, giants and little doors are drawn larger than baked: the trees are tall.
const SIGHT_SIZE: float = 1.3
## Where along the field's north and south edges a glade may open (shares of its width).
const SPOTS: Array[Vector2] = [
	Vector2(0.16, 0.0),
	Vector2(0.44, 1.0),
	Vector2(0.72, 0.0),
	Vector2(0.9, 1.0),
	Vector2(0.32, 0.0),
	Vector2(0.62, 1.0)
]
## Each kind of wood by the company its trees keep: its own, conifers' and birches'.
const STANDS: Dictionary[String, Array] = {
	"forest":
	[["oak", "oak", "beech", "beech", "poplar"], ["pine", "pine", "scots"], ["birch", "birch"]],
	"forest_pine":
	[["pine", "pine", "scots"], ["oak", "beech", "birch"], ["birch", "birch", "pine"]],
	"forest_autumn":
	[
		["oak_autumn", "beech_autumn", "oak_autumn", "oak"],
		["pine", "pine", "scots"],
		["birch_autumn", "birch_autumn", "beech_autumn"]
	],
	# Summer woods in an autumn scene: whole stands have turned already.
	"turning":
	[
		["oak", "beech", "oak_autumn", "beech"],
		["pine", "pine", "scots"],
		["birch_autumn", "oak_autumn", "beech_autumn", "birch_autumn"]
	],
	"crags": [["pine", "scots", "scots", "dead"]],
	"winter": [["pine_snow", "pine_snow", "pine", "dead"]],
	"ash": [["charred", "dead", "charred", "oak_autumn"]],
}
## The tiles painted under those stands (StonewatchGround.WOODS).
const TILES: Dictionary[String, Array] = {
	"forest": ["forest_pine", "forest_birch"],
	"forest_pine": ["forest", "forest_birch"],
	"forest_autumn": ["forest_pine", "forest_autumn"],
	"turning": ["forest_pine", "forest_autumn"],
	"ash": ["forest_autumn", "forest_autumn"],
}
## What a glade holds: the first of the scene's glades is always one of the stories.
const STORIES: Array[String] = [
	"sword_stone", "hill_door", "stone_giants", "lantern_post", "mushroom_ring", "shrine"
]
const SIGHTS: Array[String] = ["fallen_oak", "outcrop", "pool", "standing_stones", "boulders"]
## A windmill with a knight's lance leaning by it, in one scene of three.
const LANCE_EVERY: int = 3


## Whether this scene's woods are of several kinds.
static func mixed(plan: CountrysideLayout.Plan, scene: CountryScene) -> bool:
	return TILES.has(woods_of(plan, scene)) and scene.season != "winter"


## Which woods of STANDS and TILES these are.
static func woods_of(plan: CountrysideLayout.Plan, scene: CountryScene) -> String:
	if plan.forest == "crags" and scene.season != "winter":
		return "crags"
	if scene.season in ["winter", "ash"]:
		return scene.season
	return "turning" if scene.season == "autumn" and plan.forest == "forest" else plan.forest


## The company a place keeps, -1 .. 1: birches low, the wood's own trees round zero, conifers
## (in a pine wood, broadleaves) high. The shader's stand_of() is the same.
static func company(plan: CountrysideLayout.Plan, spot: Vector2) -> float:
	var turn := plan.woods_turn
	return (
		0.62 * sin(spot.x * 0.0027 + turn)
		+ 0.5 * sin(spot.y * 0.0063 - spot.x * 0.0013 + turn * 2.3)
	)


## How far inside glade [param g] a point lies (negative: outside), projected px: the shader's
## glade_reach().
static func glade_reach(g: Vector4, spot: Vector2) -> float:
	var half := Vector2(g.z, absf(g.w))
	var off := (spot - Vector2(g.x, g.y)) / half
	var turn := atan2(off.y, off.x)
	var ragged := 1.0 + 0.13 * sin(turn * 3.0 + g.x) + 0.08 * sin(turn * 5.0 + g.y)
	return (ragged - off.length()) * half.y


## Opens the glades of [param plan]'s woods, before any tree stands. A negative half height
## marks a pool in the middle.
static func open(plan: CountrysideLayout.Plan, scene: CountryScene) -> void:
	var seed := absi(hash(scene.id + "/glades"))
	plan.woods_turn = float(seed % 628) * 0.01
	if int(plan.front.x) == 3 or plan.forest == "crags":
		return
	for i in SPOTS.size():
		if plan.glades.size() >= MOST_GLADES:
			return
		var north := SPOTS[i].y < 0.5
		var field := plan.field
		var share := SPOTS[i].x + (float((seed / (i + 3)) % 100) - 50.0) * 0.0011
		var x := field.position.x + field.size.x * share
		var depth := CountrysideLayout.forest_edge(plan, x, 0 if north else 1)
		depth = depth * CountrysideLayout.wildness(plan, x) + GLADE_IN + GLADE_SIZE.y * 1.15
		var y := field.position.y - depth if north else field.end.y + depth
		var size := GLADE_SIZE * (0.88 + 0.06 * ((seed / (i + 7)) % 5))
		var spot := Vector2(x, y)
		if not _clear(plan, spot, size):
			continue
		var pool := _sight(plan, scene, plan.glades.size()) == "pool"
		plan.glades.append(Vector4(x, y, size.x, -size.y if pool else size.y))


## Dry ground, off the brook, the roads and the village.
static func _clear(plan: CountrysideLayout.Plan, spot: Vector2, size: Vector2) -> bool:
	if plan.brook.x > 0.5 and absf(spot.x - plan.brook.y) < size.x + 170.0:
		return false
	for step in 9:
		var probe := spot
		if step > 0:
			probe += Vector2.from_angle(step * TAU / 8.0) * size
		if CountrysideLayout.in_water(plan, probe, plan.front) or plan.is_reserved(probe):
			return false
		if CountryGround.road_gap(plan, probe) < 14.0:
			return false
	return true


## What stands in glade [param index] of the scene.
static func _sight(_plan: CountrysideLayout.Plan, scene: CountryScene, index: int) -> String:
	var seed := absi(hash(scene.id + "/sights"))
	if index == 0:  # one after another, so that the scenes share them out evenly
		return STORIES[maxi(CountryScene.ids().find(scene.id), 0) % STORIES.size()]
	return SIGHTS[(seed / 7 + index) % SIGHTS.size()]


## Trees round each glade and what stands in it; a lance by a windmill.
static func dress(plan: CountrysideLayout.Plan, scene: CountryScene) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(scene.id + "/wilds")
	for i in plan.glades.size():
		var g := plan.glades[i]
		_open_view(plan, g)
		var middle := Vector2(g.x, g.y)
		var half := Vector2(g.z, absf(g.w))
		var turn := 0.0
		while turn < TAU:
			turn += rng.randf_range(0.26, 0.5)
			var way := Vector2(cos(turn), sin(turn))
			var spot := middle + way * half * rng.randf_range(1.0, 1.12)
			if way.y > 0.3:
				continue  # open towards the viewer: the sight must not hide behind crowns
			var deep := CountryGround.woods_at(plan, spot)
			if deep > -14.0 and deep < CountrysideLayout.TREE_INTO:
				tree(plan, rng, spot, scene, rng.randf_range(0.85, 1.05))
		var sight := _sight(plan, scene, i)
		if sight == "pool":
			_pool(plan, rng, middle, half)
		else:
			_put(plan, sight, middle + Vector2(0.0, 12.0), SIGHT_SIZE)
		for k in 3:
			var off := Vector2.from_angle(rng.randf() * TAU) * half * rng.randf_range(0.5, 0.75)
			CountrysideSets._small(plan, rng, "stump" if k == 0 else "bush", middle + off).size = 0.8
	if absi(hash(scene.id + "/lance")) % LANCE_EVERY == 0:
		_lance(plan)


## No crown stands before the middle of a glade.
static func _open_view(plan: CountrysideLayout.Plan, g: Vector4) -> void:
	var hides := Rect2(g.x - g.z * 0.55, g.y - 6.0, g.z * 1.1, absf(g.w) + 44.0)
	var stays := func(item: CountrysideLayout.Item) -> bool:
		return item.sheet != "trees" or not hides.has_point(item.foot)
	plan.items.assign(plan.items.filter(stays))


static func _pool(
	plan: CountrysideLayout.Plan, rng: RandomNumberGenerator, middle: Vector2, half: Vector2
) -> void:
	for k in 8:
		var turn := k * TAU / 8.0 + rng.randf_range(-0.2, 0.2)
		var spot := middle + Vector2(cos(turn), sin(turn)) * half * 0.56
		CountrysideSets._small(plan, rng, "reeds" if k % 3 else "boulder", spot).size = 0.75


static func _lance(plan: CountrysideLayout.Plan) -> void:
	for item in plan.items:
		if item.cell < 0 or EnvironmentKit.sheet(item.sheet).props[item.cell] != "windmill":
			continue
		_put(plan, "lance_rest", item.foot + Vector2(-46.0, 10.0), 0.8)
		return


static func _put(
	plan: CountrysideLayout.Plan, prop: String, at: Vector2, size: float
) -> CountrysideLayout.Item:
	var cells := EnvironmentKit.cells("wilds", prop)
	if cells.is_empty():
		return null
	var item := plan.add(CountrysideLayout.Item.new("wilds", cells[0], at, size))
	CountrysideYards.enliven(plan, item)
	return item


## A tree that suits the scene's woods, its season and the company it keeps.
static func tree(
	plan: CountrysideLayout.Plan,
	rng: RandomNumberGenerator,
	foot: Vector2,
	scene: CountryScene,
	size: float
) -> void:
	var kinds: Array = stand(plan, scene, foot, rng.randf_range(-0.2, 0.2))
	var cells := EnvironmentKit.cells("trees", str(kinds[rng.randi() % kinds.size()]))
	if cells.is_empty():
		return
	var cell := cells[rng.randi() % cells.size()]
	plan.add(CountrysideLayout.Item.new("trees", cell, foot, size * rng.randf_range(0.88, 1.16)))


## The trees that grow at [param spot]; [param stray] lets a few stand among the others.
static func stand(
	plan: CountrysideLayout.Plan, scene: CountryScene, spot: Vector2, stray: float = 0.0
) -> Array:
	var kinds: Array = STANDS.get(woods_of(plan, scene), STANDS["forest"])
	if not mixed(plan, scene) or kinds.size() < 3:
		return kinds[0]
	var here := company(plan, spot) + stray
	return kinds[1] if here > 0.36 else kinds[2] if here < -0.36 else kinds[0]
