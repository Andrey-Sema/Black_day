class_name RetreatCommand
extends MoveCommand
## Withdraws to a rally point without initiating attacks.


static func create(
	p_tick: int,
	p_squad_ids: PackedInt32Array,
	p_point: Vector2,
	p_arrangement: FormationPlan.Arrangement = FormationPlan.Arrangement.LINE,
	p_queued: bool = false
) -> RetreatCommand:
	var cmd := RetreatCommand.new()
	cmd.configure(p_tick, p_squad_ids, p_point, p_arrangement, p_queued)
	return cmd


func get_kind() -> String:
	return "retreat"


func order_kind() -> SimSquad.Order:
	return SimSquad.Order.RETREAT


static func from_dict(data: Dictionary) -> RetreatCommand:
	var cmd := RetreatCommand.new()
	cmd.read_move_data(data)
	return cmd
