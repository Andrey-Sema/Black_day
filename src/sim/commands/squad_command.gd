class_name SquadCommand
extends SimCommand
## Common selection and replay fields for orders affecting squads.

var squad_ids: PackedInt32Array = []


func validate(world: SimWorld) -> String:
	if squad_ids.is_empty():
		return "no squads"
	for id in squad_ids:
		if id <= 0:
			return "invalid squad id"
		var squad := world.get_squad(id)
		if squad != null and squad.autonomous_guard:
			return "the castle guard acts on its own"
	return ""


func squad_data() -> Dictionary:
	return {"type": get_kind(), "tick": tick, "squad_ids": Array(squad_ids)}


func read_squad_data(data: Dictionary) -> void:
	tick = read_int(data.get("tick", 0), 0)
	var raw_ids: Variant = data.get("squad_ids", [])
	if raw_ids is Array:
		var ids: Array = raw_ids
		for raw_id: Variant in ids:
			squad_ids.append(read_int(raw_id))


static func read_int(raw: Variant, fallback: int = -1) -> int:
	var number := DataConvert.to_float(raw, INF)
	if not is_finite(number) or number != floorf(number) or absf(number) > 2147483647.0:
		return fallback
	return int(number)


static func read_point(raw: Variant) -> Vector2:
	if raw is Array:
		var coordinates: Array = raw
		if coordinates.size() == 2:
			return Vector2(
				DataConvert.to_float(coordinates[0], INF), DataConvert.to_float(coordinates[1], INF)
			)
	return Vector2.INF
