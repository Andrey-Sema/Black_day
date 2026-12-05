class_name WallGrowth
extends RefCounted
## Ivy, grape vines and moss on the castle ring: two baked looks drawn over the masonry sprite
## of the same atlas cell (tools/art/bake_gatehouse.py --overgrowth=1|2, tools/art/bd/
## overgrowth.py). A battle wears look 0 (bare stone), 1 (ivy creeping up, moss) or 2 (an old
## overgrown wall: ivy, vines in festoons, moss everywhere), fixed by the world's seed, so the
## same battle always looks the same. The looks are dress only: the masonry rank (KeepWorks)
## still picks the stone cell under them.

const LOOKS: int = 3
const DIR := "res://assets/art/fortress/march/overgrowth/"
## Share of the curtain modules of a run that wear the growth, per look (see [method dress]).
const SHARE: Array[int] = [0, 70, 90]

static var _sheets: Dictionary = {}
## Dev shots (tools/field_shot.gd --wall-look=N): every battle wears this look (-1: by seed).
static var forced: int = -1


## The look of the battle in [param world] (0..LOOKS-1).
static func look_of(world: SimWorld) -> int:
	if forced >= 0:
		return mini(forced, LOOKS - 1)
	return posmod(hash([world.rng_seed, "wall growth"]), LOOKS)


## The growth sheet that goes over [param atlas] in [param look], or null (look 0, or no sheet
## baked for that atlas). [param variant] 1 is the look's second layout ("b"), baked only for
## the atlases of long runs; where it is missing the first one serves. Loaded on first use: only
## the battle's own look is ever in memory.
static func sheet(atlas: Texture2D, look: int, variant: int = 0) -> Texture2D:
	if look <= 0 or atlas == null:
		return null
	var key := (
		"%s_%d%s"
		% [atlas.resource_path.get_file().get_basename(), look, "b" if variant > 0 else ""]
	)
	if not _sheets.has(key):
		var path := DIR + key + ".png"
		_sheets[key] = load(path) if ResourceLoader.exists(path) else null
	if _sheets[key] == null and variant > 0:
		return sheet(atlas, look)
	return _sheets[key]


## What the module standing at [param spot] (field px) wears in [param look]: -1 bare stone,
## else the layout (0 or 1) to pass to [method sheet]. Two layouts and bare modules mixed by
## place: the same clump on every module would repeat like wallpaper along a long wall.
static func dress(look: int, spot: Vector2) -> int:
	if look <= 0:
		return -1
	var roll := posmod(hash([look, roundi(spot.x), roundi(spot.y)]), 200)
	if roll % 100 >= SHARE[look]:
		return -1
	return roll / 100
