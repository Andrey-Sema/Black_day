class_name SetFireModeCommand
extends SquadCommand
## Changes when ranged squads can fire their ranged weapons.

var fire_mode: SimSquad.FireMode


static func create(
	p_tick: int, ids: PackedInt32Array, value: SimSquad.FireMode
) -> SetFireModeCommand:
	var cmd := SetFireModeCommand.new()
	cmd.tick = p_tick
	cmd.squad_ids = ids
	cmd.fire_mode = value
	return cmd


func get_kind() -> String:
	return "set_fire_mode"


func validate(world: SimWorld) -> String:
	var problem := super.validate(world)
	if problem != "":
		return problem
	if fire_mode < SimSquad.FireMode.AT_WILL or fire_mode > SimSquad.FireMode.HOLD_FIRE:
		return "invalid fire mode"
	return ""


func apply(world: SimWorld) -> void:
	for squad in FormationPlan.collect(world, squad_ids):
		if squad.def.is_ranged():
			squad.fire_mode = fire_mode


func to_dict() -> Dictionary:
	var data := squad_data()
	data["fire_mode"] = fire_mode
	return data


static func from_dict(data: Dictionary) -> SetFireModeCommand:
	var cmd := SetFireModeCommand.new()
	cmd.read_squad_data(data)
	cmd.fire_mode = read_int(data.get("fire_mode")) as SimSquad.FireMode
	return cmd
