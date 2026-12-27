extends RefCounted
## Opt-in world-constructor geometry v1. Map shape and home keep rank are different
## identities. This deliberately compiles only the two field families already supported
## by the native owner, not additional terrain, new topology, or story rules.

const KEY := "battle_geometry"
const DEFENSE_FIELD := "west_march"
const ASSAULT_FIELD := "expedition"


static func shape_number(raw: Variant) -> int:
	if not (raw is int or raw is float):
		return -1
	var number := DataConvert.to_float(raw)
	if not is_finite(number) or number != floorf(number) or number < 0 or number > 7:
		return -1
	return int(number)


static func descriptor_shape(raw: Variant) -> int:
	return shape_number((raw as Dictionary).get("shape")) if raw is Dictionary else -1


static func valid(raw: Variant, catalog: SiegeCatalog, assault: bool) -> bool:
	if not raw is Dictionary or catalog == null:
		return false
	var spec := raw as Dictionary
	var shape := descriptor_shape(spec)
	if spec.size() != 2 or not spec.get("field") is String or shape < 0:
		return false
	if assault:
		if spec["field"] != ASSAULT_FIELD or shape != 0:
			return false
	elif spec["field"] != DEFENSE_FIELD or shape == 0 or catalog.castle(shape) == null:
		return false
	var wall := SiegeFortress.new(catalog, catalog.march_field(not assault, not assault))
	if not assault:
		wall.reshape(catalog, shape)
	return matches(wall, catalog, shape, assault)


static func authored(row: Dictionary, catalog: SiegeCatalog, assault: bool) -> bool:
	if not row.has(KEY):
		return true
	var raw: Variant = row[KEY]
	if not valid(raw, catalog, assault):
		return false
	# Keep old optional castle metadata if it agrees. Assault's historical castle
	# declaration was never a supported map selector.
	if row.has("castle") and (assault or shape_number(row["castle"]) != descriptor_shape(raw)):
		return false
	# Water and non-plain layouts are not yet an independently compiled geometry
	# capability. Do not accept a recipe pretending otherwise.
	var terrain: Variant = row.get("terrain", "plain")
	var layout: Variant = row.get("layout", "plain")
	return (
		not row.has("water")
		and terrain is String
		and terrain == "plain"
		and layout is String
		and layout == "plain"
	)


## Compare physical topology rather than the catalog label or the keep's building level.
static func matches(wall: SiegeFortress, catalog: SiegeCatalog, shape: int, assault: bool) -> bool:
	if (
		wall.ring == null
		or wall.ring.shape_id != shape
		or wall.field != catalog.march_field(not assault, not assault)
	):
		return false
	var ring := wall.ring
	var shape_def := catalog.castle(shape) if shape > 0 else null
	var expected_side := shape_def.side_gate if shape_def != null else -1
	if not assault and expected_side not in range(ring.side_pieces):
		return false
	var expected_rear := (
		shape_def.rear_gates
		if shape_def != null
		else PackedInt32Array([wall.gate_index, wall.segments.size() - 1 - wall.gate_index])
	)
	for index in wall.segments.size():
		if (
			wall.segments[index].gate
			!= (index in [wall.gate_index, wall.segments.size() - 1 - wall.gate_index])
		):
			return false
	for local in ring.side_pieces:
		if ring.pieces[local].gate != (local == expected_side):
			return false
		if (
			ring.pieces[ring.pieces.size() - ring.side_pieces + local].gate
			!= (local == expected_side)
		):
			return false
	var rear := ring.rear_sections()
	for local in rear.size():
		if rear[local].gate != (local in expected_rear):
			return false
	for section: SiegeSegment in wall.segments + ring.pieces:
		if wall.segment(section.index) != section or section.band.x >= section.band.y:
			return false
		if section.gate and not wall.field.has_point(wall.center(section)):
			return false
	return wall.side_gates.size() == (0 if assault else 2)
