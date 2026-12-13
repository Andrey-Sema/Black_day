class_name EndlessCommand
extends SimCommand
## Truce orders of the endless siege, paid from the war chest (EndlessCamp): hire a squad,
## dismiss squads, repair the walls and towers, or end the truce early.

enum Action { HIRE, DISMISS, REPAIR, NEXT_WAVE, BUY_POWDER }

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
	if operation < Action.HIRE or operation > Action.BUY_POWDER:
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
			elif world.castle_balance and not world.db.get_unit(profile).is_player_offer():
				problem = "This squad is unavailable."
			elif world.db.get_unit(profile).cost_gold > camp.gold:
				problem = "not enough gold"
			elif _defender_squads(world) >= camp.squad_limit():
				problem = "no room for another squad"
			elif not HolyOrders.field_refusal(world, 0, profile).is_empty():
				problem = HolyOrders.field_refusal(world, 0, profile)
		Action.DISMISS:
			if squad_ids.is_empty():
				problem = "select defending squads"
			elif _defender_squads(world) <= squad_ids.size():
				problem = "keep at least one squad"
			var seen: Dictionary[int, bool] = {}
			for id in squad_ids:
				var squad := world.get_squad(id)
				if seen.has(id) or not _present_defender(squad):
					problem = "invalid defending squad"
				seen[id] = true
		Action.REPAIR:
			if camp.gold < camp.wall_repair_price():
				problem = "not enough gold"
		Action.BUY_POWDER:
			if not camp.can_buy_powder():
				problem = "powder stock full or not enough gold"
	return problem


func apply(world: SimWorld) -> void:
	var camp := world.commander.camp
	if not camp.in_truce():
		return
	match operation:
		Action.HIRE:
			if _validate_order(world, camp).is_empty():
				_hire(world, camp)
		Action.DISMISS:
			for id in squad_ids:
				var squad := world.get_squad(id)
				if _present_defender(squad) and _defender_squads(world) > 1:
					camp.earn(EndlessCamp.refund(squad))
					for unit in squad.members:
						unit.state = SimUnit.State.FLED  # leaves without a death or a corpse
		Action.REPAIR:
			if not repair_all(world, camp):
				world.siege.message("No affordable repair is available.")
		Action.NEXT_WAVE:
			camp.end_truce(world.tick)
		Action.BUY_POWDER:
			camp.buy_powder()


func _hire(world: SimWorld, camp: EndlessCamp) -> void:
	var def := world.db.get_unit(profile)
	if def.cost_gold > camp.gold or _defender_squads(world) >= camp.squad_limit():
		return
	var muster := DefenderGround.muster(world, def, camp.muster_point(world))
	if not muster.is_finite():
		world.siege.message("No free ground for another squad.")
		return
	var squad := world.spawn_squad(profile, 0, muster, Vector2.RIGHT)
	camp.gold -= def.cost_gold
	squad.stance = SimSquad.Stance.HOLD_GROUND
	camp.hired += 1


## Paid night repairs. A blocked work never charges the chest.
static func repair_all(world: SimWorld, camp: EndlessCamp) -> bool:
	var siege := world.siege
	var economy := world.db.rules.economy
	var paid := camp.gold
	var field_price := camp.wall_repair_price()
	for section in siege.fortress.segments:
		var cost := CampaignFort.repair_price(
			economy, section, camp.siege_tuning, camp.castle_balance
		)
		if camp.castle_balance and not section.gate and section.hp >= section.max_hp:
			cost = camp.repair_price()
		if camp.gold < cost or not siege.needs_repair(section):
			continue
		var wall_job := section.hp < section.max_hp
		var before := section.hp + _tower_health(siege, section.index)
		if not camp.castle_balance or wall_job:
			siege.repair_wall(world, section, economy.repair_amount)
		if not camp.castle_balance or not wall_job:
			siege.repair_tower(section, 0, world.tick, economy.tower_repair_percent)
		if section.hp + _tower_health(siege, section.index) > before:
			camp.gold -= cost
	for wall in siege.works.walls:
		if camp.gold < field_price:
			break
		if wall.hp > 0 and wall.hp < wall.max_hp:
			wall.hp = mini(wall.max_hp, wall.hp + economy.repair_amount)
			camp.gold -= field_price
	for tower in siege.works.towers:
		if camp.gold < camp.repair_price():
			break
		repair_tower(world, tower, camp)
	return camp.gold < paid


static func repair_tower(world: SimWorld, tower: SiegeTower, camp: EndlessCamp) -> bool:
	var economy := world.db.rules.economy
	var full := tower.max_hp(world.siege.catalog)
	if (
		not camp.in_truce()
		or camp.gold < camp.repair_price()
		or tower.hp <= 0
		or tower.hp >= full
		or tower.heat_until > world.tick
		or tower.struck_until > world.tick
	):
		return false
	if not tower.on_field() and world.siege.fortress.segment(tower.section).captured:
		return false
	tower.hp = mini(full, tower.hp + maxi(1, full * economy.tower_repair_percent / 100))
	camp.gold -= camp.repair_price()
	return true


static func _tower_health(siege: SiegeBattle, section: int) -> int:
	var total := 0
	for tower in siege.towers_on(section):
		total += tower.hp
	return total


static func _defender_squads(world: SimWorld) -> int:
	var count := 0
	for squad in world.squads:
		count += int(_present_defender(squad))
	return count


static func _present_defender(squad: SimSquad) -> bool:
	return (
		squad != null
		and squad.team == 0
		and squad.members.any(func(unit: SimUnit) -> bool: return unit.is_alive())
	)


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
