class_name AttackMoveCommand
extends MoveCommand
## Continues to the destination after engaging enemies along the route.


static func create(
	p_tick: int,
	p_squad_ids: PackedInt32Array,
	p_point: Vector2,
	p_arrangement: FormationPlan.Arrangement = FormationPlan.Arrangement.LINE,
	p_queued: bool = false
) -> AttackMoveCommand:
	var cmd := AttackMoveCommand.new()
	cmd.configure(p_tick, p_squad_ids, p_point, p_arrangement, p_queued)
	return cmd


func get_kind() -> String:
	return "attack_move"


func order_kind() -> SimSquad.Order:
	return SimSquad.Order.ATTACK_MOVE


static func from_dict(data: Dictionary) -> AttackMoveCommand:
	var cmd := AttackMoveCommand.new()
	cmd.read_move_data(data)
	return cmd
