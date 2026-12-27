class_name PlayerCaptainDeployment
extends RefCounted
## Serialize authored deployment. Only the C++ owner moves, commands, or incapacitates officers.

const KEY := "officer_deployment"
const UNIT := &"field_officer"
const GEAR := "equipment"
## World meta: the owner could not fight this battle and the script simulation did. It does not
## know the officers, so they come home unharmed instead of holding up the campaign.
const RESERVE := &"reserve_engine"


static func requires_owner(state: CampaignState) -> bool:
	for officer: PlayerCaptain in state.captains.owned.values():
		if takes_field(state, officer):
			return true
	return false


## A fit officer at the head of a squad with men in it.
static func takes_field(state: CampaignState, officer: PlayerCaptain) -> bool:
	if officer.squad_id <= 0 or officer.resting(state.day):
		return false
	var row := PlayerCaptainRoster.squad_row(state, officer.squad_id)
	return DataConvert.to_int(row.get("fit")) > 0


static func capture(state: CampaignState, configuration: Dictionary) -> void:
	var rows: Array[Dictionary] = []
	var ids: Array[int] = []
	ids.assign(state.captains.owned.keys())
	ids.sort()
	for id: int in ids:
		var officer := state.captains.owned[id]
		if takes_field(state, officer):
			var row := officer.write()
			var loadout := state.captains.equipment.loadout(id)
			if not loadout.is_empty():
				row[GEAR] = loadout
			rows.append(row)
	if not rows.is_empty():
		configuration[KEY] = rows


static func valid(configuration: Dictionary, db: GameDB, state: CampaignState) -> bool:
	if not configuration.has(KEY):
		return true
	var raw: Variant = configuration[KEY]
	if not raw is Array:
		return false
	var rows: Array = raw
	return _rows(rows, db, state.day, state).size() == rows.size()


static func _rows(
	raw: Array, db: GameDB, day: int, state: CampaignState = null
) -> Array[PlayerCaptain]:
	var result: Array[PlayerCaptain] = []
	if raw.size() > db.rules.player_captains.max_owned:
		return result
	var used: PackedInt32Array = []
	var used_items: Dictionary = {}
	var previous := 0
	for row: Variant in raw:
		var officer := PlayerCaptain.read(row, db, day)
		if (
			officer == null
			or officer.id <= previous
			or officer.squad_id <= 0
			or officer.squad_id in used
			or officer.resting(day)
			or (state != null and not takes_field(state, officer))
		):
			return []
		var record: Dictionary = row
		var loadout: Variant = record.get(GEAR, [])
		if not PlayerCaptainEquipment.valid_loadout(loadout, db, used_items):
			return []
		officer.battle_equipment = loadout
		previous = officer.id
		used.append(officer.squad_id)
		result.append(officer)
	return result


static func install(world: SimWorld, configuration: Dictionary) -> void:
	if not configuration.has(KEY):
		return
	var raw: Variant = configuration[KEY]
	if not raw is Array:
		world.supplies.officer_deployment_failed = true
		return
	var rows: Array = raw
	var officers := _rows(rows, world.db, DataConvert.to_int(configuration.get("day"), 1))
	if officers.size() != rows.size():
		world.supplies.officer_deployment_failed = true
		return
	for officer in officers:
		if not _place(world, officer):
			world.supplies.officer_deployment_failed = true
			return


static func _place(world: SimWorld, officer: PlayerCaptain) -> bool:
	var supplies := world.supplies
	var commander := world.get_squad(DataConvert.to_int(supplies.deployment.get(officer.squad_id)))
	if commander == null:
		return false
	var db := world.db
	var rules := db.rules.player_captains
	var base := db.get_unit(UNIT).scaled(100, 100, 100, 100)
	var stats := officer.stats(db)
	var gear := PlayerCaptainEquipment.bonuses(
		officer.battle_equipment, db, PlayerCaptainCatalog.role_for(commander.def)
	)
	var hp_boost: int = gear.get(&"officer_hp_percent", 0)
	var attack_boost: int = gear.get(&"officer_attack_percent", 0)
	var move_boost: int = gear.get(&"officer_move_percent", 0)
	base.max_hp = roundi(stats.x * (100 + hp_boost) / 100.0)
	base.damage = roundi(stats.y * (100 + attack_boost) / 100.0)
	base.armor += gear.get(&"officer_armor", 0)
	base.speed *= (100 + move_boost) / 100.0
	var behind := commander.anchor - commander.facing * rules.follow_gap
	var at := (
		StoryAssault._muster(world, base, behind, 1)
		if world.assault_player != null
		else DefenderGround.muster(world, base, behind)
	)
	if not at.is_finite():
		return false
	var figure := world.spawn_squad(UNIT, commander.team, at, commander.facing, 1)
	figure.def = base
	var actor := figure.members[0]
	actor.def = base
	actor.max_hp = base.max_hp
	actor.hp = base.max_hp
	actor.player_selectable = false
	figure.stance = SimSquad.Stance.HOLD_GROUND
	supplies.officer_matches[officer.id] = figure.id
	supplies.officer_packet.append_array(_effect(officer, db, commander, figure, gear))
	return true


static func _effect(
	officer: PlayerCaptain,
	db: GameDB,
	commander: SimSquad,
	figure: SimSquad,
	gear: Dictionary[StringName, int]
) -> PackedInt64Array:
	var profile: PlayerCaptainCatalog.Entry = db.player_captains.by_id[officer.kind]
	var rules := db.rules.player_captains
	var fit := (
		profile.role == &"any" or profile.role == PlayerCaptainCatalog.role_for(commander.def)
	)
	var morale := profile.morale if fit else 0
	var cohesion := profile.cohesion if fit else 0
	var damage := profile.damage if fit else profile.off_role_damage
	var guard := profile.guard if fit else 0
	var rank: int = officer.learned.get(officer.active_doctrine, 0)
	match officer.active_doctrine:
		&"command":
			morale += rank
		&"formation":
			cohesion += rank
		&"drill":
			damage += rank
	var ability := PlayerCaptainCatalog.ABILITIES.find(profile.ability) + 1 if fit else 0
	return PackedInt64Array(
		[
			figure.id,
			commander.id,
			officer.id,
			morale + gear.get(&"company_morale", 0),
			cohesion + gear.get(&"company_cohesion", 0),
			damage + gear.get(&"company_damage_percent", 0),
			guard + gear.get(&"company_guard_percent", 0),
			ability,
			rules.command_range,
			rules.follow_gap,
			rules.shield_guard,
			rules.first_shot_aim,
			rules.machine_damage,
			rules.first_charge_damage,
			rules.fallback_shock,
			rules.fallback_trigger
		]
	)


static func settle(state: CampaignState, world: SimWorld, owner_receipt: bool) -> bool:
	if not owner_receipt and DataConvert.to_bool(world.get_meta(RESERVE, false)):
		return true
	if world.supplies == null or world.supplies.officer_matches.is_empty():
		return not requires_owner(state)
	if not owner_receipt:
		return false
	var rules := world.db.rules.player_captains
	for id: int in world.supplies.officer_matches:
		var figure := world.get_squad(world.supplies.officer_matches[id])
		if (
			figure == null
			or figure.members.is_empty()
			or (
				figure.members[0].hp * 100
				<= figure.members[0].max_hp * world.db.rules.morale.wound_percent
			)
		):
			state.captains.injure_from_receipt(id, state.day, rules)
	return true
