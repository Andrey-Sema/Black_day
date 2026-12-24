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
## Side modules whose lines differ by at most this share of a module lie on one slanting wall;
## a greater difference is a step of the outline.
const SLANT: float = 1.35


## The keep standing on [param foot] (projected ground point under its gate), dressed for the
## castle upgrade's [param rank].
static func keep_at(
	canvas: Node2D,
	foot: Vector2,
	light: Color,
	rank: int = 0,
	damage := StructureDamageArt.Stage.INTACT
) -> void:
	var picture := KEEP_RANKS[clampi(rank, 0, KEEP_RANKS.size() - 1)]
	var size := picture.get_size()
	var key := "keeps/" + picture.resource_path.get_file().get_basename()
	var replacement := StructureDamageArt.texture(key, damage, size)
	if replacement != null:
		picture = replacement
	var pivot := Vector2(size.x * 0.5, size.y - 12.0)
	var scale := TowerArt.PIXEL_SCALE
	var ink := BattleLight.SHADOW_INK * Color(light, 1.0)
	var cast := scale
	if replacement != null and damage == StructureDamageArt.Stage.RUIN:
		cast *= 0.44  # a low stump casts its contact shadow, not an intact keep's long shadow
	canvas.draw_texture_rect(
		KEEP_SHADOW,
		TowerArt.rect(foot, KEEP_SHADOW.get_size(), SHADOW_FOOT, cast),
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


## Keep the shadow step's painter order; FortressChunks owns its invalidation.
static func rampart_shadows(canvas: Node2D, wall: SiegeFortress, light: Color) -> void:
	_rampart_batch(wall, light).flush(canvas.get_canvas_item())


static func _rampart_batch(wall: SiegeFortress, light: Color) -> MeshBatch:
	var batch := MeshBatch.new()
	var ink := BattleLight.SHADOW_INK * Color(light, 1.0)
	var gaps := _gaps(wall, wall.segments)
	var x := wall.x + wall.half_width - 4.0
	for gap in gaps:
		if gap.x <= wall.segments[0].band.x:
			continue  # no masonry stands before it
		var west := Vector2(wall.x - wall.half_width, gap.x)
		_end_cast(batch, west, Vector2(x, gap.x), wall, ink, light.a)
	for block in wall.segments:
		if block.hp == 0 or not block.gate:
			_band_cast(batch, x, block.band, gaps, wall.height, ink, light.a)
			continue
		# Leave daylight in the open passage while retaining ground contact under both piers.
		var pier := (block.band.y - block.band.x) * 0.26
		var north := Vector2(block.band.x, block.band.x + pier)
		var south := Vector2(block.band.y - pier, block.band.y)
		_band_cast(batch, x, north, gaps, wall.height, ink, light.a)
		_band_cast(batch, x, south, gaps, wall.height * 0.52, ink, light.a)
		if not block.passable():
			var grate := Vector2(north.y, south.x)
			_band_cast(batch, x, grate, gaps, wall.height * 0.38, ink, light.a)
		# The tower before the gate (MarchFortress.GATE_TOWER_*, only the near one is drawn)
		# casts its own shadow onto the field; a breach leaves only its stump.
		var reach := wall.x + MarchFortress.GATE_TOWER_REACH - 3.0
		var tall := wall.height * (1.45 if low_gate_shadow(wall, block) else 2.0)
		var middle := (block.band.x + block.band.y) * 0.5 + MarchFortress.GATE_TOWER_SPREAD
		var half := MarchFortress.GATE_TOWER_DEPTH * 0.5
		_rampart_cast(batch, reach, Vector2(middle - half, middle + half), tall, ink, light.a)

	if wall.ring != null:
		_ring_shadows(batch, wall, ink, light.a)
	return batch


## The complete castle may carry a verified-size painted light/heavy plate.
## If it does, the shadow and cache follow the same HP band as that picture.
static func painted_outer_stage(art: CastleArt, block: SiegeSegment) -> bool:
	if art == null:
		return false
	var damage := StructureDamageArt.stage(block.hp, block.max_hp)
	if damage not in [StructureDamageArt.Stage.LIGHT, StructureDamageArt.Stage.HEAVY]:
		return false
	return (
		StructureDamageArt.texture(
			art.wall_damage_key(), damage, art._sheets[CastleArt.INTACT].get_size()
		)
		!= null
	)


static func low_gate_shadow(wall: SiegeFortress, block: SiegeSegment) -> bool:
	if painted_outer_stage(CastleArt.of(wall), block):
		return StructureDamageArt.stage(block.hp, block.max_hp) == StructureDamageArt.Stage.HEAVY
	return block.state() >= SiegeSegment.State.CRITICAL


static func _ring_shadows(
	batch: MeshBatch, wall: SiegeFortress, ink: Color, strength: float
) -> void:
	var ring := wall.ring
	var rear := ring.rear_sections()
	var gaps := _gaps(wall, rear)
	var x := ring.rear_x + ring.half_width
	for gap in gaps:
		if gap.x <= rear[0].band.x:
			continue
		var west := ring.rect(ring.rear_section_at(gap.x - 1.0)).position.x
		_end_cast(batch, Vector2(west, gap.x), Vector2(x, gap.x), wall, ink, strength)
	for section in rear:
		if section.hp > 0 and section.gate and section.passable():
			var way := wall.passage_band(section)
			var north := Vector2(section.band.x, way.x)
			_band_cast(batch, x, north, gaps, wall.height, ink, strength)
			var south := Vector2(way.y, section.band.y)
			_band_cast(batch, x, south, gaps, wall.height, ink, strength)
		else:
			_band_cast(batch, x, section.band, gaps, wall.height, ink, strength)
	for section in ring.pieces:
		if section.hp == 0 or ring.run_of(section) == SiegeRing.REAR:
			continue
		var foot := side_foot(ring, section)
		var start := BattleSpace.project(foot[0])
		_cast_screen(batch, start, BattleSpace.project(foot[1]), wall.height, ink, strength)
		var next := _beside(ring, section, 1)
		if next != null and next.hp == 0:
			var back := foot[1] - Vector2(0.0, wall.half_width * 2.0)
			_end_cast(batch, back, foot[1], wall, ink, strength)


## The openings of the front or the rear run [param blocks] as they are seen (field y). A
## castle drawn whole shows its walk CastleArt.WALK_LIFT above the ground, and the hole in it
## with it: the shadow must stop and start where the masonry does in the picture.
static func _gaps(wall: SiegeFortress, blocks: Array[SiegeSegment]) -> Array[Vector2]:
	var lift := 0.0 if CastleArt.of(wall) == null else CastleArt.WALK_LIFT / BattleSpace.DEPTH
	var gaps: Array[Vector2] = []
	for i in blocks.size():
		if blocks[i].hp > 0:
			continue
		var gap := blocks[i].band
		if i > 0:
			gap.x = maxf(gap.x - lift, blocks[0].band.x)
		if i + 1 < blocks.size():
			gap.y = maxf(gap.y - lift, gap.x)
		if not gaps.is_empty() and is_equal_approx(gaps[-1].y, gap.x):
			gaps[-1].y = gap.y
		else:
			gaps.append(gap)
	return gaps


## Casts the parts of [param band] that no opening of [param gaps] takes.
static func _band_cast(
	batch: MeshBatch,
	x: float,
	band: Vector2,
	gaps: Array[Vector2],
	height: float,
	ink: Color,
	strength: float
) -> void:
	var from := band.x
	for gap in gaps:
		if gap.y <= from or gap.x >= band.y:
			continue
		if gap.x > from:
			_rampart_cast(batch, x, Vector2(from, gap.x), height, ink, strength)
		from = gap.y
	if from < band.y:
		_rampart_cast(batch, x, Vector2(from, band.y), height, ink, strength)


## The module [param step] places on along the same run, or null at the run's end.
static func _beside(ring: SiegeRing, section: SiegeSegment, step: int) -> SiegeSegment:
	var other := ring.segment(section.index + step)
	return other if other != null and ring.run_of(other) == ring.run_of(section) else null


## The southern foot of a side module, from west to east (field px). A slanting wall's modules
## share their ends, so its shadow is one band and not a stair of wedges.
static func side_foot(ring: SiegeRing, section: SiegeSegment) -> PackedVector2Array:
	var area := ring.rect(section)
	var from := _joint(ring, section, -1)
	var to := _joint(ring, section, 1)
	if is_equal_approx(from, to):
		return PackedVector2Array([Vector2(area.position.x, area.end.y), area.end])
	var foot := ring.half_width
	if ring.run_of(section) == SiegeRing.TOP:
		# The inner face: the masonry is measured across the slope.
		var slope := (to - from) / area.size.x
		foot = ring.half_width * (2.0 * sqrt(1.0 + slope * slope) - 1.0)
	return PackedVector2Array(
		[Vector2(area.position.x, from + foot), Vector2(area.end.x, to + foot)]
	)


## The wall line (y) where [param section] meets its neighbour on the [param step] side. A
## module's line is the outermost point of its stretch, so two of them meet at the inner one.
static func _joint(ring: SiegeRing, section: SiegeSegment, step: int) -> float:
	var own := ring.wall_line(section)
	var north := ring.run_of(section) == SiegeRing.TOP
	var other := _beside(ring, section, step)
	if other == null:  # the run's end: the slope goes on to the straight curtain
		other = _beside(ring, section, -step)
		if other == null or not _slants(ring, section, other):
			return own
		var on := own * 2.0 - ring.wall_line(other)
		return minf(on, ring.north_y) if north else maxf(on, ring.south_y)
	if not _slants(ring, section, other):
		return own
	var line := ring.wall_line(other)
	return maxf(own, line) if north else minf(own, line)


static func _slants(ring: SiegeRing, a: SiegeSegment, b: SiegeSegment) -> bool:
	return absf(ring.wall_line(a) - ring.wall_line(b)) <= ring.module_span * SLANT


## The shadow of a wall's broken end, thrown across the breach beside it. Without it the
## face's shadow began in the open passage with a straight edge.
static func _end_cast(
	batch: MeshBatch, from: Vector2, to: Vector2, wall: SiegeFortress, ink: Color, strength: float
) -> void:
	_cast_screen(
		batch, BattleSpace.project(from), BattleSpace.project(to), wall.height, ink, strength
	)


static func _rampart_cast(
	batch: MeshBatch, x: float, band: Vector2, height: float, ink: Color, strength: float
) -> void:
	var start := BattleSpace.project(Vector2(x, band.x))
	var end := BattleSpace.project(Vector2(x, band.y))
	_cast_screen(batch, start, end, height, ink, strength)


static func _cast_screen(
	batch: MeshBatch, start: Vector2, end: Vector2, height: float, ink: Color, strength: float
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
	_shadow_strip(batch, start, end, rim, contact, even)
	_shadow_strip(batch, start + rim, end + rim, body - rim, even, Color(ink, 0.31 * strength))
	_shadow_strip(
		batch, start + body, end + body, outer - body, Color(ink, 0.31 * strength), Color(ink, 0.0)
	)


static func _shadow_strip(
	batch: MeshBatch, start: Vector2, end: Vector2, drift: Vector2, near: Color, far: Color
) -> void:
	# Same per-strip triangles and float gradient as CanvasItem.draw_polygon.
	var quad := PackedVector2Array([start, end, end + drift, start + drift])
	var first := batch.points.size()
	for corner in Geometry2D.triangulate_polygon(quad):
		batch.indices.append(first + corner)
	batch.points.append_array(quad)
	batch.colors.append_array(PackedColorArray([near, near, far, far]))
