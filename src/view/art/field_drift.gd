class_name FieldDrift
extends RefCounted
## What drifts in the air over the battlefield with the season (FieldLife draws it on its
## Airborne canvas): falling leaves in autumn, ash flakes and embers over the ash, thistledown
## and butterflies in summer; winter's snow falls with the weather (BattleAtmosphere). The air
## is laid in tiles anchored to the field, so it does not swim with the camera.
##
## A tile's seeds (where each particle starts, its speed, sway, size and colour) are hashes of
## the tile and never change within a season, so they are worked out once and kept (0.26.2,
## docs/performance/FRAME_GAP.md): a drawing only moves them on with the clock. A particle
## whose mark cannot reach the drawn part is left out.

const TILE := Vector2(1024.0, 640.0)
## Tiles whose seeds are kept (per season); beyond it a tile's seeds are worked out anew.
const CACHE_LIMIT: int = 256
## A drift mark reaches less than this from the point it is tested at (sway, an ember's glow,
## a leaf's stroke), so a mark tested outside the drawn part grown by it is never seen.
const REACH: float = 12.0
const LEAVES: Array[Color] = [
	Color("b5632c"), Color("c88a2e"), Color("8e3b22"), Color("a7782f"), Color("6f5a2a")
]
const WINGS: Array[Color] = [Color("efe9d2"), Color("e6cf62"), Color("d88d3c")]
## A butterfly's body.
const BODY := Color("3a2e24")
## Round marks (thistledown, ash flakes, embers, butterflies' wings) are stamps of one small
## disc: rects of one texture batch, where every circle was a draw call of its own.
const DOT_SIZE: int = 16
## Falling leaves are stamps too: a sheet of LEAF_TURNS turns over half a circle (a leaf is
## the same turned by PI) by LEAF_SQUASH squash steps, each cell LEAF_CELL px for LEAF_SPAN
## field px. The pale vein reads through the leaf's own tint.
const LEAF_TURNS: int = 8
const LEAF_SQUASH: int = 4
const LEAF_CELL: int = 32
const LEAF_SPAN: float = 8.0


## What one particle keeps from drawing to drawing: where it starts in its tile, its speed and
## head start, and per kind its sway, spin, size and colour.
class DriftSeed:
	extends RefCounted
	var base := Vector2.ZERO
	var velocity := Vector2.ZERO
	var offset: float = 0.0
	var sway: float = 0.0
	var spin: float = 0.0
	var radius: float = 0.0
	var tint := Color.WHITE


## The seeds of one tile: leaves, ash flakes or thistledown, and embers or butterflies.
class DriftTile:
	extends RefCounted
	var main: Array[DriftSeed] = []
	var extra: Array[DriftSeed] = []


static var _dot: ImageTexture
static var _leaf: ImageTexture
var season: String = "summer"
var seconds: float = 0.0
var night: bool = false
## The drawn part grown by REACH: drift tested outside it is left out.
var _view := Rect2()
var _season: String = ""
var _cache: Dictionary[int, DriftTile] = {}


## Draws on [param canvas] what drifts in the air this season, in field-anchored tiles over
## [param view] (the part of the field drawn, projected px).
func draw(canvas: Node2D, view: Rect2) -> void:
	if not view.has_area() or season == "winter" or (night and season == "summer"):
		return
	_view = view.grow(REACH)
	var first := (view.position / TILE).floor()
	var last := (view.end / TILE).floor()
	for ty in range(int(first.y), int(last.y) + 1):
		for tx in range(int(first.x), int(last.x) + 1):
			var origin := Vector2(tx, ty) * TILE
			var seeds := tile(tx * 7919 + ty * 104729)
			match season:
				"autumn":
					_leaves(canvas, origin, seeds)
				"ash":
					_ash(canvas, origin, seeds)
				_:
					_summer(canvas, origin, seeds)


## The seeds of the tile hashed to [param cell] this season: worked out once and kept (up to
## CACHE_LIMIT tiles, all forgotten when the season changes). Tiles whose hashes collide share
## seeds, as they always did, but each is drawn at its own origin.
func tile(cell: int) -> DriftTile:
	if season != _season:
		_season = season
		_cache.clear()
	var found: DriftTile = _cache.get(cell, null)
	if found != null:
		return found
	found = _seed_tile(cell)
	if _cache.size() < CACHE_LIMIT:
		_cache[cell] = found
	return found


func _seed_tile(cell: int) -> DriftTile:
	var made := DriftTile.new()
	match season:
		"autumn":
			for k in 16:
				var seed := _seed(cell, k)
				seed.velocity = Vector2(
					16.0 + _h(cell, k + 40) * 10.0, 13.0 + _h(cell, k + 60) * 8.0
				)
				seed.sway = 1.2 + _h(cell, k + 80)
				seed.spin = 2.0 + _h(cell, k + 120) * 3.0
				seed.tint = LEAVES[int(_h(cell, k + 140) * LEAVES.size()) % LEAVES.size()]
				made.main.append(seed)
		"ash":
			for k in 14:
				var seed := _seed(cell, k)
				seed.velocity = Vector2(9.0 + _h(cell, k + 40) * 6.0, 7.0 + _h(cell, k + 60) * 6.0)
				var grey := 0.55 + _h(cell, k + 70) * 0.3
				seed.tint = Color(grey, grey * 0.97, grey * 0.94)
				seed.radius = 1.1 + _h(cell, k + 90) * 0.7
				made.main.append(seed)
			for k in 4:
				var seed := _seed(cell, k + 200)
				seed.velocity = Vector2(6.0, -18.0 - _h(cell, k + 300) * 10.0)
				made.extra.append(seed)
		_:
			for k in 6:
				var seed := _seed(cell, k)
				seed.velocity = Vector2(20.0 + _h(cell, k + 40) * 8.0, 3.0)
				made.main.append(seed)
			for k in 3:
				var seed := DriftSeed.new()
				seed.base = Vector2(_h(cell, k + 600), _h(cell, k + 650)) * TILE
				seed.spin = 0.6 + _h(cell, k + 700) * 0.4
				seed.tint = WINGS[k % WINGS.size()]
				made.extra.append(seed)
	return made


static func _seed(cell: int, k: int) -> DriftSeed:
	var seed := DriftSeed.new()
	seed.base = Vector2(_h(cell, k), _h(cell, k + 500)) * TILE
	seed.offset = _h(cell, k + 900) * 40.0
	return seed


## Position of a drift particle in its tile at [param origin], wrapping, and how far through
## its pass it is (0..1, for fading in and out).
func _drifting(origin: Vector2, seed: DriftSeed) -> Vector3:
	var velocity := seed.velocity
	var moved := seed.base + velocity * (seconds + seed.offset)
	var wrapped := Vector2(fposmod(moved.x, TILE.x), fposmod(moved.y, TILE.y))
	var along := absf(velocity.y) > absf(velocity.x)
	var through := (wrapped.y / TILE.y) if along else (wrapped.x / TILE.x)
	return Vector3(origin.x + wrapped.x, origin.y + wrapped.y, through)


func _leaves(canvas: Node2D, origin: Vector2, seeds: DriftTile) -> void:
	for k in seeds.main.size():
		var seed := seeds.main[k]
		var p := _drifting(origin, seed)
		var sway := sin(seconds * seed.sway + k) * 7.0
		var at := Vector2(p.x + sway, p.y)
		if not _view.has_point(at):
			continue
		var fade := sin(PI * p.z)
		var spin := seconds * seed.spin + k
		var colour := seed.tint
		colour.a = 0.9 * fade
		var squash := absf(sin(spin * 0.7))
		var turn := posmod(roundi(spin / PI * LEAF_TURNS), LEAF_TURNS)
		var step := mini(int(squash * LEAF_SQUASH), LEAF_SQUASH - 1)
		var cell := Rect2(turn * LEAF_CELL, step * LEAF_CELL, LEAF_CELL, LEAF_CELL)
		var box := Rect2(at - Vector2.ONE * LEAF_SPAN * 0.5, Vector2.ONE * LEAF_SPAN)
		canvas.draw_texture_rect_region(leaf_sheet(), box, cell, colour)


func _ash(canvas: Node2D, origin: Vector2, seeds: DriftTile) -> void:
	for k in seeds.main.size():
		var seed := seeds.main[k]
		var p := _drifting(origin, seed)
		var sway := sin(seconds * 0.8 + k * 1.3) * 5.0
		var at := Vector2(p.x + sway, p.y)
		if not _view.has_point(at):
			continue
		var colour := seed.tint
		colour.a = 0.55 * sin(PI * p.z)
		_disc(canvas, at, seed.radius, colour)
	for k in seeds.extra.size():
		# Embers rise from the burnt ground, flicker and go out.
		var p := _drifting(origin, seeds.extra[k])
		if not _view.has_point(Vector2(p.x, p.y)):
			continue
		var flicker := 0.55 + 0.45 * sin(seconds * 9.0 + k * 2.1)
		var glow := Color(1.0, 0.55 + 0.25 * flicker, 0.18, 0.85 * sin(PI * p.z) * flicker)
		_disc(canvas, Vector2(p.x + sin(seconds * 2.0 + k) * 4.0, p.y), 1.2, glow)
		_disc(canvas, Vector2(p.x, p.y), 3.2, Color(glow, glow.a * 0.18))


func _summer(canvas: Node2D, origin: Vector2, seeds: DriftTile) -> void:
	if night:
		return
	for k in seeds.main.size():
		# Thistledown riding the wind.
		var p := _drifting(origin, seeds.main[k])
		var lift := sin(seconds * 0.9 + k * 2.0) * 6.0
		var at := Vector2(p.x, p.y + lift)
		if not _view.has_point(at):
			continue
		_disc(canvas, at, 1.1, Color(0.98, 0.97, 0.9, 0.7 * sin(PI * p.z)))
	for k in seeds.extra.size():
		# Butterflies about a patch of flowers.
		var seed := seeds.extra[k]
		var home := origin + seed.base
		var t := seconds * seed.spin + k * 3.0
		var at := home + Vector2(cos(t) * 34.0 + sin(t * 2.7) * 8.0, sin(t * 1.3) * 14.0)
		if not _view.has_point(at):
			continue
		var beat := absf(sin(seconds * 14.0 + k * 1.9))
		var colour := seed.tint
		var squeeze := 0.35 + 0.65 * beat
		_oval(canvas, at + Vector2(-1.4 * squeeze, 0.0), Vector2(1.6 * squeeze, 1.6), colour)
		_oval(canvas, at + Vector2(1.4 * squeeze, 0.0), Vector2(1.6 * squeeze, 1.6), colour)
		_oval(canvas, at, Vector2(0.45, 1.3), BODY)


## A soft-edged white disc, DOT_SIZE px across: tinted and sized for each round mark.
static func dot() -> ImageTexture:
	if _dot != null:
		return _dot
	var image := Image.create_empty(DOT_SIZE, DOT_SIZE, false, Image.FORMAT_RGBA8)
	var middle := DOT_SIZE * 0.5
	for y in DOT_SIZE:
		for x in DOT_SIZE:
			var reach := Vector2(x + 0.5 - middle, y + 0.5 - middle).length() / middle
			image.set_pixel(x, y, Color(1, 1, 1, clampf((1.0 - reach) * 4.0, 0.0, 1.0)))
	_dot = ImageTexture.create_from_image(image)
	return _dot


## The sheet of turned leaves (LEAF_TURNS columns, LEAF_SQUASH rows): an ellipse of 2.2 px
## stretched 1.3 across and 0.45-1.3 along by its squash step, with a darker vein, white so
## each leaf's tint colours it.
static func leaf_sheet() -> ImageTexture:
	if _leaf != null:
		return _leaf
	var image := Image.create_empty(
		LEAF_CELL * LEAF_TURNS, LEAF_CELL * LEAF_SQUASH, false, Image.FORMAT_RGBA8
	)
	var per_px := LEAF_SPAN / LEAF_CELL
	for step in LEAF_SQUASH:
		var stretch := Vector2(1.3, 0.45 + 0.85 * (step + 0.5) / LEAF_SQUASH)
		for turn in LEAF_TURNS:
			var angle := float(turn) * PI / LEAF_TURNS
			for y in LEAF_CELL:
				for x in LEAF_CELL:
					var field := Vector2(x, y) + Vector2(0.5, 0.5) - Vector2.ONE * LEAF_CELL * 0.5
					var local := (field * per_px).rotated(-angle) / stretch
					var shade := Color(1, 1, 1, 0)
					if absf(local.y) < 0.3 and absf(local.x) <= 2.6:
						shade = Color(0.65, 0.65, 0.65, 1)
					elif local.length() <= 2.2:
						shade = Color(1, 1, 1, clampf((2.2 - local.length()) * 3.0, 0.0, 1.0))
					image.set_pixel(turn * LEAF_CELL + x, step * LEAF_CELL + y, shade)
	_leaf = ImageTexture.create_from_image(image)
	return _leaf


## A round mark of [param radius] at [param at] (a circle, as a stamp of the disc).
static func _disc(canvas: Node2D, at: Vector2, radius: float, colour: Color) -> void:
	canvas.draw_texture_rect(
		dot(), Rect2(at - Vector2(radius, radius), Vector2(2, 2) * radius), false, colour
	)


## An ellipse of half sizes [param half] at [param at] (a squashed wing).
static func _oval(canvas: Node2D, at: Vector2, half: Vector2, colour: Color) -> void:
	canvas.draw_texture_rect(dot(), Rect2(at - half, half * 2.0), false, colour)


static func _h(seed: int, salt: int) -> float:
	return FieldLife._h(seed, salt)
