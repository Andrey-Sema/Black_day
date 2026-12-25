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

## Rows added under a dressed atlas for the seams between wall modules (MarchFortress): a
## white stroke with soft edges, so a seam is drawn from the module's own texture and the
## modules of a run stay one batch. Texture metadata SEAM_ACROSS and SEAM_DOWN hold the regions
## of a horizontal and a vertical stroke.
const SEAM_ROWS: int = 12
const SEAM_ACROSS := &"seam_across"
const SEAM_DOWN := &"seam_down"
## A stroke's alpha across its 8 texels (it is drawn twice as thick as the old 1.3 px line).
const SEAM_PROFILE: Array[float] = [0.0, 0.3, 0.8, 1.0, 1.0, 0.8, 0.3, 0.0]

static var _kept: int = -1  ## the look the caches below belong to
static var _sheets: Dictionary = {}
static var _dressed: Dictionary[String, Texture2D] = {}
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


## Lets go of the looks of earlier battles: a look is some 190 MB of video memory, and the next
## castle wears another. Called as a battle's fortress is drawn anew.
static func keep_only(look: int) -> void:
	if look == _kept:
		return
	_kept = look
	_sheets.clear()
	_dressed.clear()


## The growth sheet that goes over [param atlas] in [param look], or null (look 0, or no sheet
## baked for that atlas). [param variant] is the module of a run's strip ([method dress]),
## baked only for the atlases of long runs; where it is missing the first one serves. Loaded on
## first use: only the battle's own look is ever in memory.
static func sheet(atlas: Texture2D, look: int, variant: int = 0) -> Texture2D:
	if look <= 0 or atlas == null:
		return null
	var key := _key(atlas, look, variant)
	if not _sheets.has(key):
		var path := DIR + key + ".png"
		_sheets[key] = load(path) if ResourceLoader.exists(path) else null
	if _sheets[key] == null and variant > 0:
		return sheet(atlas, look)
	return _sheets[key]


## [param atlas] with the growth sheet of [param look] (and [param variant], as [method sheet])
## laid over it, as one texture: a module is then one sprite, not two, and the modules of a run
## that share an atlas go to the screen in one draw call instead of one per texture switch.
## Drawn with an opaque tint it shows what the atlas and then the sheet drawn over it show.
## Made on first use (the fortress's first drawing, as a battle opens) and kept; the sheet
## itself is not. Without a sheet: [param atlas].
static func dressed(atlas: Texture2D, look: int, variant: int = 0) -> Texture2D:
	if look <= 0 or atlas == null:
		return atlas
	var key := _key(atlas, look, variant)
	if not _dressed.has(key):
		var path := DIR + key + ".png"
		if ResourceLoader.exists(path):
			_dressed[key] = _compose(atlas, load(path) as Texture2D)
		elif variant > 0:
			_dressed[key] = dressed(atlas, look)
		else:
			_dressed[key] = atlas
	return _dressed[key]


static func _key(atlas: Texture2D, look: int, variant: int) -> String:
	var piece: String = PIECES[clampi(variant, 0, RUN - 1)]
	return "%s_%d%s" % [atlas.resource_path.get_file().get_basename(), look, piece]


static func _compose(atlas: Texture2D, growth: Texture2D) -> Texture2D:
	var stone := atlas.get_image()
	var over := growth.get_image()
	if stone == null or over == null:
		return atlas
	# A copy: a renderer may hand out the texture's own image (the headless one does).
	var image := stone.duplicate() as Image
	image.convert(Image.FORMAT_RGBA8)
	over.convert(Image.FORMAT_RGBA8)
	image.blend_rect(over, Rect2i(Vector2i.ZERO, over.get_size()), Vector2i.ZERO)
	var size := image.get_size()
	var whole := Image.create_empty(size.x, size.y + SEAM_ROWS, false, Image.FORMAT_RGBA8)
	whole.blit_rect(image, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	for i in SEAM_PROFILE.size():
		var ink := Color(1.0, 1.0, 1.0, SEAM_PROFILE[i])
		for x in 16:
			whole.set_pixel(x, size.y + 2 + i, ink)
		for y in SEAM_ROWS:
			whole.set_pixel(18 + i, size.y + y, ink)
	var texture := ImageTexture.create_from_image(whole)
	texture.set_meta(SEAM_ACROSS, Rect2(4, size.y + 2, 8, SEAM_PROFILE.size()))
	texture.set_meta(SEAM_DOWN, Rect2(18, size.y + 2, SEAM_PROFILE.size(), 8))
	return texture


## The module of the look's strip that the module of a long run centred at [param spot]
## (field px) wears, [param span] px long: consecutive modules wear consecutive pieces of a
## strip RUN modules long that wraps round, so the growth carries on over every joint and
## repeats only every RUN modules. -1: bare stone (look 0).
static func dress(look: int, spot: Vector2, span: float) -> int:
	if look <= 0 or span <= 0.0:
		return -1
	return posmod(floori(spot.x / span), RUN)
