class_name EndlessCommand
extends SimCommand
## Truce orders of the endless siege, paid from the war chest (EndlessCamp): hire a squad,
## dismiss squads, repair the walls and towers, or end the truce early.

enum Action { HIRE, DISMISS, REPAIR, NEXT_WAVE }

var operation: Action
var profile: StringName
var squad_ids: PackedInt32Array = []


static func create(
	p_tick: int, action: Action, kind: StringName = &"", ids: PackedInt32Array = []
) -> EndlessCommand:
	var command := EndlessCommand.new()
	command.tick = p_tick
	command.operation = action
	command.profile = kind
	command.squad_ids = ids
	return command


func get_kind() -> String:
	return "endless"


func validate(world: SimWorld) -> String:
	if world.commander == null or world.commander.camp == null or world.siege == null:
		return "requires the endless siege"
	if operation < Action.HIRE or operation > Action.NEXT_WAVE:
		return "unknown truce action"
	if not world.commander.camp.in_truce():
		return "available during a truce"
	return _validate_order(world, world.commander.camp)


func _validate_order(world: SimWorld, camp: EndlessCamp) -> String:
	var problem := ""
	match operation:
		Action.HIRE:
			if not world.db.has_unit(profile) or not world.db.get_unit(profile).is_hireable():
				problem = "unknown squad"
			elif world.db.get_unit(profile).cost_gold > camp.gold:
				problem = "not enough gold"
			elif _defender_squads(world) >= camp.squad_limit():
				problem = "no room for another squad"
		Action.DISMISS:
			if squad_ids.is_empty():
				problem = "select defending squads"
			elif _defender_squads(world) <= squad_ids.size():
				problem = "keep at least one squad"
			for id in squad_ids:
				var squad := world.get_squad(id)
				if squad == null or squad.team != 0:
					problem = "invalid defending squad"
		Action.REPAIR:
			if camp.gold < world.db.rules.economy.repair_cost:
				problem = "not enough gold"
	return problem


func apply(world: SimWorld) -> void:
	var camp := world.commander.camp
	if not camp.in_truce():
		return
	match operation:
		Action.HIRE:
			_hire(world, camp)
		Action.DISMISS:
			for id in squad_ids:
				var squad := world.get_squad(id)
				if squad != null and squad.team == 0 and _defender_squads(world) > 1:
					camp.earn(EndlessCamp.refund(squad))
					for unit in squad.members:
						unit.state = SimUnit.State.FLED  # leaves without a death or a corpse
		Action.REPAIR:
			_repair(world, camp)
		Action.NEXT_WAVE:
			camp.end_truce(world.tick)


func _hire(world: SimWorld, camp: EndlessCamp) -> void:
	var def := world.db.get_unit(profile)
	if def.cost_gold > camp.gold or _defender_squads(world) >= camp.squad_limit():
		return
	camp.gold -= def.cost_gold
	var squad := world.spawn_squad(profile, 0, camp.muster_point(world), Vector2.RIGHT)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	camp.hired += 1


## Repairs every damaged wall section and tower, economy.repair_cost for each section
## mended by economy.repair_amount, as long as the chest pays.
func _repair(world: SimWorld, camp: EndlessCamp) -> void:
	var siege := world.siege
	var economy := world.db.rules.economy
	for section in siege.fortress.segments:
		var cost := CampaignFort.repair_price(economy, section)
		if camp.gold < cost or not siege.needs_repair(section):
			continue
		var before := section.hp + _tower_health(siege, section.index)
		siege.repair_wall(world, section, economy.repair_amount)
		siege.repair_tower(section, 0, world.tick, economy.tower_repair_percent)
		if section.hp + _tower_health(siege, section.index) > before:
			camp.gold -= cost


static func _tower_health(siege: SiegeBattle, section: int) -> int:
	var total := 0
	for tower in siege.towers_on(section):
		total += tower.hp
	return total


static func _defender_squads(world: SimWorld) -> int:
	var count := 0
	for squad in world.squads:
		count += int(squad.team == 0 and squad.is_alive())
	return count


func to_dict() -> Dictionary:
	return {
		"type": get_kind(),
		"tick": tick,
		"operation": operation,
		"profile": String(profile),
		"squad_ids": Array(squad_ids),
	}


static func from_dict(data: Dictionary) -> EndlessCommand:
	var ids := PackedInt32Array()
	var raw_ids: Variant = data.get("squad_ids", [])
	if raw_ids is Array:
		for raw: Variant in raw_ids as Array:
			ids.append(SquadCommand.read_int(raw))
	return create(
		SquadCommand.read_int(data.get("tick"), 0),
		SquadCommand.read_int(data.get("operation")) as Action,
		StringName(str(data.get("profile", ""))),
		ids
	)
