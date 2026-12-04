class_name FormLineCommand
extends SquadCommand
## Deploys squads along the segment drawn by the player.

var start: Vector2
var end: Vector2
var queued: bool
var resize: bool = false


static func create(
	p_tick: int,
	ids: PackedInt32Array,
	p_start: Vector2,
	p_end: Vector2,
	append_order: bool = false,
	p_resize: bool = false
) -> FormLineCommand:
	var cmd := FormLineCommand.new()
	cmd.tick = p_tick
	cmd.squad_ids = ids
	cmd.start = p_start
	cmd.end = p_end
	cmd.queued = append_order
	cmd.resize = p_resize
	return cmd


func get_kind() -> String:
	return "form_line"


func validate(world: SimWorld) -> String:
	var problem := super.validate(world)
	if problem != "":
		return problem
	if not start.is_finite() or not end.is_finite() or not is_finite(start.distance_to(end)):
		return "line endpoints must be finite"
	if start.is_equal_approx(end):
		return "line needs two distinct endpoints"
	return ""


func apply(world: SimWorld) -> void:
	for placement in FormationPlan.drawn_line(world, squad_ids, start, end, queued, resize):
		placement.squad.issue(
			SquadOrder.new(
				SimSquad.Order.MOVE, placement.point, placement.facing, -1, placement.files
			),
			queued
		)


func to_dict() -> Dictionary:
	var data := squad_data()
	data["start"] = [start.x, start.y]
	data["end"] = [end.x, end.y]
	data["queued"] = queued
	if resize:
		data["resize"] = true
	return data


static func from_dict(data: Dictionary) -> FormLineCommand:
	var cmd := FormLineCommand.new()
	cmd.read_squad_data(data)
	cmd.start = read_point(data.get("start"))
	cmd.end = read_point(data.get("end"))
	cmd.queued = DataConvert.to_bool(data.get("queued"))
	cmd.resize = DataConvert.to_bool(data.get("resize"))
	return cmd
