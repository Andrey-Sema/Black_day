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
## Modules in one period of a run's growth strip (tools/art/bd/overgrowth.py RUN).
const RUN: int = 3
const PIECES: Array[String] = ["", "b", "c"]

static var _sheets: Dictionary = {}
## Dev shots (tools/field_shot.gd --wall-look=N): every battle wears this look (-1: by seed).
static var forced: int = -1
## Set while a winter or burnt battle is drawn: the walls are bare (no green under snow or ash).
static var bare: bool = false


## The look of the battle in [param world] (0..LOOKS-1).
static func look_of(world: SimWorld) -> int:
	if bare:
		return 0
	if forced >= 0:
		return mini(forced, LOOKS - 1)
	return posmod(hash([world.rng_seed, "wall growth"]), LOOKS)


## The growth sheet that goes over [param atlas] in [param look], or null (look 0, or no sheet
## baked for that atlas). [param variant] is the module of a run's strip ([method dress]),
## baked only for the atlases of long runs; where it is missing the first one serves. Loaded on
## first use: only the battle's own look is ever in memory.
static func sheet(atlas: Texture2D, look: int, variant: int = 0) -> Texture2D:
	if look <= 0 or atlas == null:
		return null
	var key := (
		"%s_%d%s"
		% [atlas.resource_path.get_file().get_basename(), look, PIECES[clampi(variant, 0, RUN - 1)]]
	)
	if not _sheets.has(key):
		var path := DIR + key + ".png"
		_sheets[key] = load(path) if ResourceLoader.exists(path) else null
	if _sheets[key] == null and variant > 0:
		return sheet(atlas, look)
	return _sheets[key]


## The module of the look's strip that the module of a long run centred at [param spot]
## (field px) wears, [param span] px long: consecutive modules wear consecutive pieces of a
## strip RUN modules long that wraps round, so the growth carries on over every joint and
## repeats only every RUN modules. -1: bare stone (look 0).
static func dress(look: int, spot: Vector2, span: float) -> int:
	if look <= 0 or span <= 0.0:
		return -1
	return posmod(floori(spot.x / span), RUN)
