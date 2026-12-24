class_name SiegeLayout
extends RefCounted
## Wire format 1. Keep authored order and precision; also used by the independent observer.


static func _rectangles(data: PackedFloat64Array, rects: Array[Rect2]) -> void:
	data.append(rects.size())
	for box in rects:
		data.append_array(
			PackedFloat64Array([box.position.x, box.position.y, box.size.x, box.size.y])
		)


static func _segments(
	data: PackedFloat64Array, row: Array[SiegeSegment], line: float, ring: SiegeRing = null
) -> void:
	data.append(row.size())
	for s in row:
		data.append_array(
			PackedFloat64Array(
				[
					s.band.x,
					s.band.y,
					int(s.hp > 0),
					int(s.gate),
					int(s.passable()),
					line if ring == null else ring.wall_line(s),
					ring.depth_of(s) if ring != null else 0.0
				]
			)
		)


static func capture(siege: SiegeBattle) -> PackedFloat64Array:
	var f := siege.fortress
	var ring := f.ring
	var data := PackedFloat64Array(
		[
			1,
			f.x,
			f.half_width,
			f.height,
			f.gate_half_opening,
			ring.rear_x if ring else 0,
			ring.north_y if ring else 0,
			ring.south_y if ring else 0,
			ring.module_span if ring else 0,
			SiegeRing.CLEARANCE,
			FieldWorks.DETOUR_MARGIN,
			int(f.west_field),
			f.field.position.x,
			f.field.position.y,
			f.field.size.x,
			f.field.size.y
		]
	)
	_segments(data, f.segments, f.x)
	if ring:
		_segments(data, ring.pieces.slice(0, ring.side_pieces), ring.north_y, ring)
		_segments(data, ring.rear_sections(), ring.rear_x, ring)
		_segments(data, ring.pieces.slice(-ring.side_pieces), ring.south_y, ring)
		_rectangles(data, ring.bastion_blocks)
	else:
		data.append_array(PackedFloat64Array([0, 0, 0, 0]))
	var walls: Array[Rect2] = []
	var solids: Array[Rect2] = []
	var works := siege.works
	if not works.is_empty():
		for wall in works.walls:
			if wall.hp > 0:
				walls.append(works.wall_rect(wall))
		# Don't warm the reference cache: reconstruct the exact authored order separately.
		for wall in works.walls:
			solids.append(works.wall_rect(wall))
		for tower in works.towers:
			if tower.hp > 0:
				solids.append(works.tower_rect(tower))
		for tower in works.ring_towers:
			if tower.hp > 0 and not tower.ring_masked:
				solids.append(works.tower_rect(tower))
	_rectangles(data, walls)
	_rectangles(data, solids)
	_rectangles(data, FortificationJoints.merge_obstructions(solids))
	var seats := ring.seats if ring else PackedFloat32Array()
	data.append(seats.size())
	data.append_array(PackedFloat64Array(Array(seats)))
	return data
