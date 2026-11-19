class_name MoveCommand
extends SimCommand
## Moves squads to [member point]. Several squads form one line (Total War style): side by
## side, perpendicular to the direction of travel, keeping their left-to-right order so paths
## do not cross. They march without engaging and then hold the new position.

const LINE_GAP: float = 10.0

var squad_ids: PackedInt32Array = []
var point: Vector2 = Vector2.ZERO


static func create(p_tick: int, p_squad_ids: PackedInt32Array, p_point: Vector2) -> MoveCommand:
	var cmd := MoveCommand.new()
	cmd.tick = p_tick
	cmd.squad_ids = p_squad_ids
	cmd.point = p_point
	return cmd


func get_kind() -> String:
	return "move"


func validate(_world: SimWorld) -> String:
	if squad_ids.is_empty():
		return "no squads"
	if not point.is_finite():
		return "point is not finite"
	return ""


func apply(world: SimWorld) -> void:
	var movers: Array[SimSquad] = []
	var centroid := Vector2.ZERO
	var facing_sum := Vector2.ZERO
	for id in squad_ids:
		var squad := world.get_squad(id)
		if squad != null and squad.is_alive() and not movers.has(squad):
			movers.append(squad)
			centroid += squad.anchor
			facing_sum += squad.facing
	if movers.is_empty():
		return
	centroid /= float(movers.size())
	var facing := point - centroid
	facing = facing.normalized() if facing.length() > 1.0 else facing_sum.normalized()
	if not facing.is_finite() or facing == Vector2.ZERO:
		facing = movers[0].facing
	var right := Vector2(-facing.y, facing.x)
	movers.sort_custom(
		func(a: SimSquad, b: SimSquad) -> bool:
			var da := a.anchor.dot(right)
			var db := b.anchor.dot(right)
			return da < db if da != db else a.id < b.id
	)
	var total := 0.0
	for squad in movers:
		total += squad.width() + LINE_GAP
	var offset := -(total - LINE_GAP) * 0.5
	for squad in movers:
		var half := squad.width() * 0.5
		squad.order = SimSquad.Order.MOVE
		squad.order_point = world.clamp_to_field(point + right * (offset + half))
		squad.order_facing = facing
		squad.target_squad_id = -1
		offset += squad.width() + LINE_GAP


func to_dict() -> Dictionary:
	return {
		"type": "move",
		"tick": tick,
		"squad_ids": Array(squad_ids),
		"point": [point.x, point.y],
	}


static func from_dict(data: Dictionary) -> MoveCommand:
	var ids := PackedInt32Array()
	var raw_ids: Array = data.get("squad_ids", [])
	for raw_id: Variant in raw_ids:
		ids.append(DataConvert.to_int(raw_id))
	var raw_point: Array = data.get("point", [0.0, 0.0])
	var cmd_tick := DataConvert.to_int(data.get("tick", 0))
	var target := Vector2(DataConvert.to_float(raw_point[0]), DataConvert.to_float(raw_point[1]))
	return create(cmd_tick, ids, target)
