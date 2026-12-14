extends RefCounted
## The setup world contains only exemplar squads. The owner allocates the actual
## places, in command order, after validating its whole roster.


static func encode(world: SimWorld, spawns: Array, garrison: Variant) -> PackedFloat64Array:
	if not garrison is Array or world.siege == null:
		return PackedFloat64Array()
	var requests: Array = garrison
	if requests.size() > spawns.size():
		return PackedFloat64Array()
	var siege := world.siege
	var result := PackedFloat64Array(
		[
			WallPlaces.count(siege),
			FieldWorks.SOLDIERS_PER_ROW,
			siege.catalog.number("wall_shooter_reach"),
			siege.catalog.number("wall_spacing")
		]
	)
	var reserved: Dictionary[int, bool] = {}
	var loads: Dictionary[int, int] = {}
	for raw: Variant in requests:
		if not raw is Array:
			return PackedFloat64Array()
		var row: Array = raw
		if row.size() != 2 or not row[0] is int or not row[1] is int:
			return PackedFloat64Array()
		var id: int = row[0]
		var section: int = row[1]
		if id < 1 or id > spawns.size() or reserved.has(id) or not spawns[id - 1] is Array:
			return PackedFloat64Array()
		var spawn: Array = spawns[id - 1]
		if (
			(spawn.size() != 3 and (spawn.size() != 4 or not spawn[3] is int))
			or spawn[1] != 0
			or section < 0
			or siege.fortress.segment(section) == null
		):
			return PackedFloat64Array()
		var lane := siege.fortress.segment(section)
		var members: int = spawn[3] if spawn.size() == 4 else 1
		if members < 1:
			return PackedFloat64Array()
		var count: int = loads.get(section, 0)
		if siege.fortress.ring != null:
			if count > 0 or not WallPlaces.eligible(lane):
				return PackedFloat64Array()
		elif count + members > siege.works.rampart_capacity(lane):
			return PackedFloat64Array()
		reserved[id] = true
		loads[section] = count + members
		result.append(id)
		result.append(section)
	return result
