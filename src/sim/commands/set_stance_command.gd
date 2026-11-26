class_name SetStanceCommand
extends SquadCommand
## Changes how selected squads engage on their own.

var stance: SimSquad.Stance


static func create(p_tick: int, ids: PackedInt32Array, value: SimSquad.Stance) -> SetStanceCommand:
	var cmd := SetStanceCommand.new()
	cmd.tick = p_tick
	cmd.squad_ids = ids
	cmd.stance = value
	return cmd


func get_kind() -> String:
	return "set_stance"


func validate(world: SimWorld) -> String:
	var problem := super.validate(world)
	if problem != "":
		return problem
	if stance < SimSquad.Stance.AGGRESSIVE or stance > SimSquad.Stance.HOLD_GROUND:
		return "invalid stance"
	return ""


func apply(world: SimWorld) -> void:
	for squad in FormationPlan.collect(world, squad_ids):
		squad.stance = stance
		squad.target_squad_id = -1


func to_dict() -> Dictionary:
	var data := squad_data()
	data["stance"] = stance
	return data


static func from_dict(data: Dictionary) -> SetStanceCommand:
	var cmd := SetStanceCommand.new()
	cmd.read_squad_data(data)
	cmd.stance = read_int(data.get("stance")) as SimSquad.Stance
	return cmd
