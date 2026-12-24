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
	for block in wall.segments:
		if block.hp == 0:
			continue
		var x := wall.x + wall.half_width - 4.0
		if not block.gate:
			_rampart_cast(batch, x, block.band, wall.height, ink, light.a)
			continue
		# Leave daylight in the open passage while retaining ground contact under both piers.
		var pier := (block.band.y - block.band.x) * 0.26
		var north := Vector2(block.band.x, block.band.x + pier)
		var south := Vector2(block.band.y - pier, block.band.y)
		_rampart_cast(batch, x, north, wall.height, ink, light.a)
		_rampart_cast(batch, x, south, wall.height * 0.52, ink, light.a)
		if not block.passable():
			_rampart_cast(batch, x, Vector2(north.y, south.x), wall.height * 0.38, ink, light.a)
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
	for section in wall.ring.pieces:
		if section.hp == 0:
			continue
		var area := wall.ring.rect(section)
		if wall.ring.run_of(section) != 1:
			var start := BattleSpace.project(Vector2(area.position.x, area.end.y))
			var end := BattleSpace.project(area.end)
			_cast_screen(batch, start, end, wall.height, ink, strength)
		elif section.gate and section.passable():
			var gap := wall.passage_band(section)
			_rampart_cast(
				batch, area.end.x, Vector2(area.position.y, gap.x), wall.height, ink, strength
			)
			_rampart_cast(batch, area.end.x, Vector2(gap.y, area.end.y), wall.height, ink, strength)
		else:
			var band := Vector2(area.position.y, area.end.y)
			_rampart_cast(batch, area.end.x, band, wall.height, ink, strength)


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
