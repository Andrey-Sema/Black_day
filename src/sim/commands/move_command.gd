class_name MoveCommand
extends SimCommand
## Forced march: selected units walk to [member point], keeping their relative layout,
## and ignore enemies until they arrive.

var unit_ids: PackedInt32Array = []
var point: Vector2 = Vector2.ZERO


static func create(p_tick: int, p_unit_ids: PackedInt32Array, p_point: Vector2) -> MoveCommand:
	var cmd := MoveCommand.new()
	cmd.tick = p_tick
	cmd.unit_ids = p_unit_ids
	cmd.point = p_point
	return cmd


func apply(world: SimWorld) -> void:
	var movers: Array[SimUnit] = []
	var centroid := Vector2.ZERO
	for id in unit_ids:
		var unit := world.get_unit(id)
		if unit != null and unit.is_alive():
			movers.append(unit)
			centroid += unit.pos
	if movers.is_empty():
		return
	centroid /= float(movers.size())
	for unit in movers:
		unit.order = SimUnit.Order.MOVE
		unit.order_point = world.clamp_to_field(point + (unit.pos - centroid))
		unit.target_id = -1


func to_dict() -> Dictionary:
	return {
		"type": "move",
		"tick": tick,
		"unit_ids": Array(unit_ids),
		"point": [point.x, point.y],
	}


static func from_dict(data: Dictionary) -> MoveCommand:
	var ids := PackedInt32Array()
	var raw_ids: Array = data.get("unit_ids", [])
	for raw_id: Variant in raw_ids:
		ids.append(DataConvert.to_int(raw_id))
	var raw_point: Array = data.get("point", [0.0, 0.0])
	var cmd_tick := DataConvert.to_int(data.get("tick", 0))
	return create(
		cmd_tick,
		ids,
		Vector2(DataConvert.to_float(raw_point[0]), DataConvert.to_float(raw_point[1]))
	)
