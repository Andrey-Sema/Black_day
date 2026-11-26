class_name AttackCommand
extends SquadCommand
## Focuses an enemy squad until it is destroyed.

var target_id: int = -1
var queued: bool = false


static func create(
	p_tick: int, ids: PackedInt32Array, p_target_id: int, append_order: bool = false
) -> AttackCommand:
	var cmd := AttackCommand.new()
	cmd.tick = p_tick
	cmd.squad_ids = ids
	cmd.target_id = p_target_id
	cmd.queued = append_order
	return cmd


func get_kind() -> String:
	return "attack"


func validate(world: SimWorld) -> String:
	var problem := super.validate(world)
	if problem != "":
		return problem
	var target := world.get_squad(target_id)
	if target == null or not target.is_alive():
		return "unknown target squad"
	for squad in FormationPlan.collect(world, squad_ids):
		if squad.team == target.team:
			return "target must be an enemy"
	return ""


func apply(world: SimWorld) -> void:
	var target := world.get_squad(target_id)
	if target == null:
		return
	for squad in FormationPlan.collect(world, squad_ids):
		squad.issue(
			SquadOrder.new(SimSquad.Order.ATTACK, target.anchor, squad.facing, target_id), queued
		)


func to_dict() -> Dictionary:
	var data := squad_data()
	data["target_id"] = target_id
	data["queued"] = queued
	return data


static func from_dict(data: Dictionary) -> AttackCommand:
	var cmd := AttackCommand.new()
	cmd.read_squad_data(data)
	cmd.target_id = read_int(data.get("target_id"))
	cmd.queued = DataConvert.to_bool(data.get("queued"))
	return cmd
