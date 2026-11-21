class_name SetFormationCommand
extends SquadCommand
## Changes the spacing and movement factors of selected squads.

var formation: FormationDef.Kind


static func create(
	p_tick: int, ids: PackedInt32Array, value: FormationDef.Kind
) -> SetFormationCommand:
	var cmd := SetFormationCommand.new()
	cmd.tick = p_tick
	cmd.squad_ids = ids
	cmd.formation = value
	return cmd


func get_kind() -> String:
	return "set_formation"


func validate(world: SimWorld) -> String:
	var problem := super.validate(world)
	if problem != "":
		return problem
	if formation < FormationDef.Kind.TIGHT or formation > FormationDef.Kind.TURTLE:
		return "invalid formation"
	if not world.db.formations.has(formation):
		return "missing formation data"
	if (
		formation == FormationDef.Kind.TURTLE
		and not FormationPlan.has_shields(FormationPlan.collect(world, squad_ids))
	):
		return "turtle requires shield squads"
	return ""


func apply(world: SimWorld) -> void:
	for squad in FormationPlan.collect(world, squad_ids):
		squad.set_formation(formation, world.db.formations[formation])


func to_dict() -> Dictionary:
	var data := squad_data()
	data["formation"] = formation
	return data


static func from_dict(data: Dictionary) -> SetFormationCommand:
	var cmd := SetFormationCommand.new()
	cmd.read_squad_data(data)
	cmd.formation = read_int(data.get("formation")) as FormationDef.Kind
	return cmd
