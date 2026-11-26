class_name MoveCommand
extends SquadCommand
## Moves squads towards a point in a chosen arrangement, without stopping to engage.

var point: Vector2 = Vector2.ZERO
var arrangement: FormationPlan.Arrangement = FormationPlan.Arrangement.LINE
var queued: bool = false


static func create(
	p_tick: int,
	p_squad_ids: PackedInt32Array,
	p_point: Vector2,
	p_arrangement: FormationPlan.Arrangement = FormationPlan.Arrangement.LINE,
	p_queued: bool = false
) -> MoveCommand:
	var cmd := MoveCommand.new()
	cmd.configure(p_tick, p_squad_ids, p_point, p_arrangement, p_queued)
	return cmd


func configure(
	p_tick: int,
	ids: PackedInt32Array,
	target: Vector2,
	layout: FormationPlan.Arrangement,
	append_order: bool
) -> void:
	tick = p_tick
	squad_ids = ids
	point = target
	arrangement = layout
	queued = append_order


func get_kind() -> String:
	return "move"


func validate(world: SimWorld) -> String:
	var problem := super.validate(world)
	if problem != "":
		return problem
	if not point.is_finite():
		return "point is not finite"
	if (
		arrangement < FormationPlan.Arrangement.LINE
		or arrangement > FormationPlan.Arrangement.SQUARE
	):
		return "invalid arrangement"
	if (
		arrangement == FormationPlan.Arrangement.WEDGE
		and not FormationPlan.can_wedge(FormationPlan.collect(world, squad_ids))
	):
		return "wedge requires cavalry"
	return ""


func apply(world: SimWorld) -> void:
	for placement in FormationPlan.move(world, squad_ids, point, arrangement, queued):
		placement.squad.issue(
			SquadOrder.new(order_kind(), placement.point, placement.facing), queued
		)


func order_kind() -> SimSquad.Order:
	return SimSquad.Order.MOVE


func to_dict() -> Dictionary:
	var data := squad_data()
	data["point"] = [point.x, point.y]
	data["arrangement"] = arrangement
	data["queued"] = queued
	return data


func read_move_data(data: Dictionary) -> void:
	read_squad_data(data)
	point = read_point(data.get("point"))
	arrangement = (
		read_int(data.get("arrangement", FormationPlan.Arrangement.LINE))
		as FormationPlan.Arrangement
	)
	queued = DataConvert.to_bool(data.get("queued"))


static func from_dict(data: Dictionary) -> MoveCommand:
	var cmd := MoveCommand.new()
	cmd.read_move_data(data)
	return cmd
