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

## Quads of [method rampart_shadows]: four points and four colours each, in drawing order.
class ShadowQuads:
	var points := PackedVector2Array()
	var colors := PackedColorArray()

	func strip(start: Vector2, end: Vector2, drift: Vector2, near: Color, far: Color) -> void:
		points.append_array(PackedVector2Array([start, end, end + drift, start + drift]))
		colors.append_array(PackedColorArray([near, near, far, far]))


static var _shadow_quads := ShadowQuads.new()
static var _shadow_mesh: ArrayMesh
## Meshes built so far (tests read it to tell a rebuild from a reuse).
static var shadow_builds: int = 0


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


## The rampart's ground shadows: the same quads draw_polygon drew one by one, as one mesh.
## The landscape repaints on every tick (LandscapeLayer) while these change only when a
## section falls, a gate opens or the light turns, so the mesh is rebuilt only when a quad's
## points or colours differ from the last ones.
static func rampart_shadows(canvas: Node2D, wall: SiegeFortress, light: Color) -> void:
	var mesh := rampart_shadow_mesh(wall, light)
	if mesh != null:
		canvas.draw_mesh(mesh, null)


## The shadow mesh of [param wall] under [param light], or null when nothing casts one.
static func rampart_shadow_mesh(wall: SiegeFortress, light: Color) -> ArrayMesh:
	var quads := rampart_shadow_quads(wall, light)
	if (
		_shadow_mesh != null
		and quads.points == _shadow_quads.points
		and quads.colors == _shadow_quads.colors
	):
		return _shadow_mesh
	_shadow_quads = quads
	_shadow_mesh = _build_shadow_mesh(quads)
	return _shadow_mesh


## Each quad is triangulated as draw_polygon triangulates it, so the mesh covers the same
## triangles with the same vertex colours in the same order.
static func _build_shadow_mesh(quads: ShadowQuads) -> ArrayMesh:
	var indices := PackedInt32Array()
	for first in range(0, quads.points.size(), 4):
		for corner in Geometry2D.triangulate_polygon(quads.points.slice(first, first + 4)):
			indices.append(first + corner)
	if indices.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = quads.points
	arrays[Mesh.ARRAY_COLOR] = quads.colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	shadow_builds += 1
	return mesh


static func rampart_shadow_quads(wall: SiegeFortress, light: Color) -> ShadowQuads:
	var quads := ShadowQuads.new()
	var ink := BattleLight.SHADOW_INK * Color(light, 1.0)
	for block in wall.segments:
		if block.hp == 0:
			continue
		var x := wall.x + wall.half_width - 4.0
		if not block.gate:
			_rampart_cast(quads, x, block.band, wall.height, ink, light.a)
			continue
		# Leave daylight in the open passage while retaining ground contact under both piers.
		var pier := (block.band.y - block.band.x) * 0.26
		var north := Vector2(block.band.x, block.band.x + pier)
		var south := Vector2(block.band.y - pier, block.band.y)
		_rampart_cast(quads, x, north, wall.height, ink, light.a)
		_rampart_cast(quads, x, south, wall.height * 0.52, ink, light.a)
		if not block.passable():
			_rampart_cast(quads, x, Vector2(north.y, south.x), wall.height * 0.38, ink, light.a)
		# The tower before the gate (MarchFortress.GATE_TOWER_*, only the near one is drawn)
		# casts its own shadow onto the field; a breach leaves only its stump.
		var reach := wall.x + MarchFortress.GATE_TOWER_REACH - 3.0
		var tall := wall.height * (2.0 if block.state() < SiegeSegment.State.CRITICAL else 1.45)
		var middle := (block.band.x + block.band.y) * 0.5 + MarchFortress.GATE_TOWER_SPREAD
		var half := MarchFortress.GATE_TOWER_DEPTH * 0.5
		_rampart_cast(quads, reach, Vector2(middle - half, middle + half), tall, ink, light.a)

	if wall.ring != null:
		_ring_shadows(quads, wall, ink, light.a)
	return quads


static func _ring_shadows(
	quads: ShadowQuads, wall: SiegeFortress, ink: Color, strength: float
) -> void:
	for section in wall.ring.pieces:
		if section.hp == 0:
			continue
		var area := wall.ring.rect(section)
		if wall.ring.run_of(section) != 1:
			var start := BattleSpace.project(Vector2(area.position.x, area.end.y))
			var end := BattleSpace.project(area.end)
			_cast_screen(quads, start, end, wall.height, ink, strength)
		elif section.gate and section.passable():
			var gap := wall.passage_band(section)
			_rampart_cast(
				quads, area.end.x, Vector2(area.position.y, gap.x), wall.height, ink, strength
			)
			_rampart_cast(quads, area.end.x, Vector2(gap.y, area.end.y), wall.height, ink, strength)
		else:
			var band := Vector2(area.position.y, area.end.y)
			_rampart_cast(quads, area.end.x, band, wall.height, ink, strength)


static func _rampart_cast(
	quads: ShadowQuads, x: float, band: Vector2, height: float, ink: Color, strength: float
) -> void:
	var start := BattleSpace.project(Vector2(x, band.x))
	var end := BattleSpace.project(Vector2(x, band.y))
	_cast_screen(quads, start, end, height, ink, strength)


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
