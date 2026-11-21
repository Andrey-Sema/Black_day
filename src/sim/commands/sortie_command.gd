class_name SortieCommand
extends AttackMoveCommand
## Regroups at the rally point and then advances to engage enemies en route.

var rally: Vector2


static func from_rally(
	p_tick: int,
	ids: PackedInt32Array,
	p_rally: Vector2,
	destination: Vector2,
	layout: FormationPlan.Arrangement,
	append_order: bool
) -> SortieCommand:
	var cmd := SortieCommand.new()
	cmd.configure(p_tick, ids, destination, layout, append_order)
	cmd.rally = p_rally
	return cmd


func get_kind() -> String:
	return "sortie"


func validate(world: SimWorld) -> String:
	var problem := super.validate(world)
	if not problem.is_empty():
		return problem
	return "" if rally.is_finite() else "rally point is not finite"


func apply(world: SimWorld) -> void:
	RetreatCommand.create(tick, squad_ids, rally, FormationPlan.Arrangement.LINE, queued).apply(
		world
	)
	AttackMoveCommand.create(tick, squad_ids, point, arrangement, true).apply(world)


func to_dict() -> Dictionary:
	var data := super.to_dict()
	data["rally"] = [rally.x, rally.y]
	return data


static func from_dict(data: Dictionary) -> SortieCommand:
	var cmd := SortieCommand.new()
	cmd.read_move_data(data)
	cmd.rally = read_point(data.get("rally"))
	return cmd
