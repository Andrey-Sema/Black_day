class_name StonewatchStructures
extends RefCounted
## The landmark keep and the outer shadows of the modular rampart.

const KEEP := preload(TowerArt.ART + "keep.png")
## The keep dressed for the castle upgrades (rank 1, 2; tools/art/paint_keep_ranks.py): the
## same building under banners and standards, taller only by the poles above it.
const KEEP_RANKS: Array[Texture2D] = [
	KEEP, preload(TowerArt.ART + "keep_2.png"), preload(TowerArt.ART + "keep_3.png")
]
const KEEP_SHADOW := preload(TowerArt.ART + "keep_shadow.png")
const SHADOW_FOOT := Vector2(312, 66)

const SHADOW_CACHE := &"_stonewatch_rampart"


## The inputs to _cast_screen, in painter order. Compare these *before* expanding any
## edge into its three gradient strips. No world references, tick counters or lossy hash.
class ShadowEdges:
	var points := PackedVector2Array()
	var heights := PackedFloat64Array()

	func add(start: Vector2, end: Vector2, height: float) -> void:
		points.append(start)
		points.append(end)
		heights.append(height)


## A single indexed triangle list. Keep float colours all the way to the canvas command:
## ArrayMesh would pack them to RGBA8 before interpolation.
class ShadowQuads:
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func strip(start: Vector2, end: Vector2, drift: Vector2, near: Color, far: Color) -> void:
		var quad := PackedVector2Array([start, end, end + drift, start + drift])
		var first := points.size()
		for corner in Geometry2D.triangulate_polygon(quad):
			indices.append(first + corner)
		points.append_array(quad)
		colors.append_array(PackedColorArray([near, near, far, far]))


## One entry per canvas, including the empty result after the last breach.
class ShadowCache:
	var _edges: ShadowEdges
	var _light: Color
	var _batch: ShadowQuads

	func batch(wall: SiegeFortress, light: Color) -> ShadowQuads:
		var edges := StonewatchStructures._shadow_edges(wall)
		if (
			_edges != null
			and _light == light
			and _edges.points == edges.points
			and _edges.heights == edges.heights
		):
			return _batch
		_edges = edges
		_light = light
		_batch = ShadowQuads.new()
		var ink := BattleLight.SHADOW_INK * Color(light, 1.0)
		for i in edges.heights.size():
			StonewatchStructures._cast_screen(
				_batch, edges.points[i * 2], edges.points[i * 2 + 1], edges.heights[i], ink, light.a
			)
		return _batch


## The keep standing on [param foot] (projected ground point under its gate), dressed for the
## castle upgrade's [param rank].
static func keep_at(canvas: Node2D, foot: Vector2, light: Color, rank: int = 0) -> void:
	var picture := KEEP_RANKS[clampi(rank, 0, KEEP_RANKS.size() - 1)]
	var size := picture.get_size()
	var pivot := Vector2(size.x * 0.5, size.y - 12.0)
	var scale := TowerArt.PIXEL_SCALE
	var ink := BattleLight.SHADOW_INK * Color(light, 1.0)
	canvas.draw_texture_rect(
		KEEP_SHADOW,
		TowerArt.rect(foot, KEEP_SHADOW.get_size(), SHADOW_FOOT, scale),
		false,
		Color(ink, light.a)
	)
	canvas.draw_texture_rect(
		picture, TowerArt.rect(foot, size, pivot, scale), false, Color(light, 1.0)
	)


## Where the keep's picture is drawn around [param foot].
static func keep_footprint(foot: Vector2) -> Rect2:
	var size := KEEP.get_size()
	return TowerArt.rect(foot, size, Vector2(size.x * 0.5, size.y - 12.0), TowerArt.PIXEL_SCALE)


## One canvas command in the same slot as the original draw_polygon calls. Tower
## textures, seasonal material, scenery, damage and animations keep their normal order.
static func rampart_shadows(canvas: Node2D, wall: SiegeFortress, light: Color) -> void:
	if not canvas.has_meta(SHADOW_CACHE):
		canvas.set_meta(SHADOW_CACHE, ShadowCache.new())
	var cache: ShadowCache = canvas.get_meta(SHADOW_CACHE)
	var batch := cache.batch(wall, light)
	if not batch.indices.is_empty():
		RenderingServer.canvas_item_add_triangle_array(
			canvas.get_canvas_item(), batch.indices, batch.points, batch.colors
		)


static func _shadow_edges(wall: SiegeFortress) -> ShadowEdges:
	var edges := ShadowEdges.new()
	for block in wall.segments:
		if block.hp == 0:
			continue
		var x := wall.x + wall.half_width - 4.0
		if not block.gate:
			_rampart_cast(edges, x, block.band, wall.height)
			continue
		# Leave daylight in the open passage while retaining ground contact under both piers.
		var pier := (block.band.y - block.band.x) * 0.26
		var north := Vector2(block.band.x, block.band.x + pier)
		var south := Vector2(block.band.y - pier, block.band.y)
		_rampart_cast(edges, x, north, wall.height)
		_rampart_cast(edges, x, south, wall.height * 0.52)
		if not block.passable():
			_rampart_cast(edges, x, Vector2(north.y, south.x), wall.height * 0.38)
		# The tower before the gate (MarchFortress.GATE_TOWER_*, only the near one is drawn)
		# casts its own shadow onto the field; a breach leaves only its stump.
		var reach := wall.x + MarchFortress.GATE_TOWER_REACH - 3.0
		var tall := wall.height * (2.0 if block.state() < SiegeSegment.State.CRITICAL else 1.45)
		var middle := (block.band.x + block.band.y) * 0.5 + MarchFortress.GATE_TOWER_SPREAD
		var half := MarchFortress.GATE_TOWER_DEPTH * 0.5
		_rampart_cast(edges, reach, Vector2(middle - half, middle + half), tall)

	if wall.ring != null:
		_ring_shadows(edges, wall)
	return edges


static func _ring_shadows(edges: ShadowEdges, wall: SiegeFortress) -> void:
	for section in wall.ring.pieces:
		if section.hp == 0:
			continue
		var area := wall.ring.rect(section)
		if wall.ring.run_of(section) != SiegeRing.REAR:
			var start := BattleSpace.project(Vector2(area.position.x, area.end.y))
			var end := BattleSpace.project(area.end)
			edges.add(start, end, wall.height)
		elif section.gate and section.passable():
			var gap := wall.passage_band(section)
			_rampart_cast(edges, area.end.x, Vector2(area.position.y, gap.x), wall.height)
			_rampart_cast(edges, area.end.x, Vector2(gap.y, area.end.y), wall.height)
		else:
			var band := Vector2(area.position.y, area.end.y)
			_rampart_cast(edges, area.end.x, band, wall.height)


static func _rampart_cast(edges: ShadowEdges, x: float, band: Vector2, height: float) -> void:
	var start := BattleSpace.project(Vector2(x, band.x))
	var end := BattleSpace.project(Vector2(x, band.y))
	edges.add(start, end, height)


static func _cast_screen(
	quads: ShadowQuads, start: Vector2, end: Vector2, height: float, ink: Color, strength: float
) -> void:
	# A wall throws a shadow as firm as a tower's (TowerArt.cast): dark at the foot, an even
	# body, and a soft edge only in its last quarter. A shadow fading out from the foot read as
	# a smudge of damp ground, and the curtain seemed to float on the grass.
	var span := height * 0.94
	var rim := Vector2(span * 0.2, span * 0.05)
	var body := Vector2(span * 0.72, span * 0.17)
	var outer := Vector2(span, span * 0.24)
	var contact := Color(ink, 0.52 * strength)
	var even := Color(ink, 0.36 * strength)
	quads.strip(start, end, rim, contact, even)
	quads.strip(start + rim, end + rim, body - rim, even, Color(ink, 0.31 * strength))
	quads.strip(
		start + body, end + body, outer - body, Color(ink, 0.31 * strength), Color(ink, 0.0)
	)
