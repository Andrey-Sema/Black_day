class_name SiegeCommand
extends SimCommand
## Replayable player control of the defenses and orders issued to siege specialists.

enum Action {
	OPEN_GATE,
	CLOSE_GATE,
	RAISE_GRATE,
	LOWER_GRATE,
	MOUNT,
	ATTACK_ENGINE,
	PUSH,
	IGNITE_ENGINE,
	COUNTERMINE,
	REPAIR,
	BUILD_TOWER,
	UPGRADE_POWER,
	UPGRADE_RANGE,
	BUILD_TRAP,
	IGNITE_TRAP,
	NIGHT_REPAIR,
	BUILD_WALL,
	BUILD_BUILDING,
	## Between campaign battles only (CampaignDemolition): never a battle command.
	DEMOLISH,
	UPGRADE_WALL,
	REPAIR_FIELD_WALL,
	REPAIR_TOWER,
	BUILD_WALL_TOWER,
	## Turns a sector tower's field of fire (profile AIM_LEFT or AIM_RIGHT), in battle or
	## between campaign battles (0.21.0). Free; in battle the turn holds the next shot.
	AIM_TOWER,
	## Exact original turret site in target, including ruined foundations.
	REPAIR_RING_TURRET,
	COMPACT_RANGED_POST,
}

const PREPARATION_ACTIONS: Array[Action] = [
	Action.BUILD_TOWER,
	Action.UPGRADE_POWER,
	Action.UPGRADE_RANGE,
	Action.BUILD_TRAP,
	Action.BUILD_WALL,
	Action.BUILD_WALL_TOWER,
]
## Profiles of BUILD_WALL: which way the piece runs.
const WALL_ALONG := &"along"
const WALL_ACROSS := &"across"
## Profile of DEMOLISH for a player-built wall, not a tower or building.
const DEMOLISH_FIELD_WALL := &"field_wall"
const DEMOLISH_RAMPART := &"rampart"
## Profiles of AIM_TOWER: the sector turns counter-clockwise (up the screen) or clockwise.
const AIM_LEFT := &"left"
const AIM_RIGHT := &"right"

const GATE_ACTIONS: Array[Action] = [
	Action.OPEN_GATE, Action.CLOSE_GATE, Action.RAISE_GRATE, Action.LOWER_GRATE
]

const SQUAD_ACTIONS: Array[Action] = [
	Action.MOUNT,
	Action.ATTACK_ENGINE,
	Action.PUSH,
	Action.IGNITE_ENGINE,
	Action.COUNTERMINE,
	Action.REPAIR,
	Action.IGNITE_TRAP,
]
const ENGINE_ACTIONS: Array[Action] = [
	Action.ATTACK_ENGINE, Action.PUSH, Action.IGNITE_ENGINE, Action.COUNTERMINE
]
const SECTION_ACTIONS: Array[Action] = [
	Action.BUILD_WALL_TOWER,
	Action.MOUNT,
	Action.REPAIR,
	Action.BUILD_TOWER,
	Action.UPGRADE_POWER,
	Action.UPGRADE_RANGE,
	Action.BUILD_TRAP,
	Action.IGNITE_TRAP,
]

var operation: Action
var target: int = -1
var profile: StringName
var squad_ids: PackedInt32Array = []
## Towers: where on the wall (field y, px) to build or which tower to upgrade; -1 for the
## middle of section [member target] (replays from before towers stood anywhere).
var spot: int = -1
## Works on the open field (FieldWorks): where to build a wall, tower or trap, or which field
## tower to upgrade. INF for work on the keep's wall.
var point: Vector2 = Vector2.INF


static func create(
	p_tick: int, action: Action, id: int = -1, ids: PackedInt32Array = [], kind: StringName = &""
) -> SiegeCommand:
	var command := SiegeCommand.new()
	command.tick = p_tick
	command.operation = action
	command.target = id
	command.squad_ids = ids
	command.profile = kind
	return command


func get_kind() -> String:
	return "siege"


func validate(world: SimWorld) -> String:
	var siege := world.siege
	if siege == null or world.assault_player != null:
		return "requires a fortress" if siege == null else "requires a friendly fortress"
	if operation < Action.OPEN_GATE or operation > Action.COMPACT_RANGED_POST:
		return "unknown siege action"
	if operation == Action.COMPACT_RANGED_POST:
		return _validate_compact(world)
	return _validate_order(world)


func _validate_compact(world: SimWorld) -> String:
	if squad_ids.size() != 1:
		return "select defending squads"
	var shooter := world.get_squad(squad_ids[0])
	if shooter == null or shooter.wall_section < 0 or not RangedWallSlots.applies(world, shooter):
		return "This action needs eligible defenders"
	return ""


func _validate_order(world: SimWorld) -> String:
	if operation in [Action.REPAIR_TOWER, Action.REPAIR_RING_TURRET]:
		return _validate_tower_repair(world)
	if operation == Action.AIM_TOWER:
		return _validate_aim(world.siege)
	if (
		operation
		in [
			Action.BUILD_BUILDING,
			Action.DEMOLISH,
			Action.UPGRADE_WALL,
			Action.REPAIR_FIELD_WALL,
		]
	):
		return "available only during campaign preparation"
	return _validate_location(world)


func _validate_location(world: SimWorld) -> String:
	var siege := world.siege
	if operation in PREPARATION_ACTIONS and world.commander != null:
		var camp := world.commander.camp
		if camp != null and not camp.in_truce():
			return "available during the night truce"
	if operation == Action.BUILD_WALL_TOWER and point.is_finite():
		return "Choose a wall section."
	if point.is_finite() or operation == Action.BUILD_WALL:
		return _validate_field(world)
	if operation in SECTION_ACTIONS:
		var wall := siege.fortress
		if wall.segment(target) == null:
			return "unknown wall section"
		if target >= wall.segments.size() and not _ring_action(wall):
			return "unknown wall section"
	return _validate_section_work(world)


func _ring_action(wall: SiegeFortress) -> bool:
	if FieldRamparts.is_field(target):
		return operation == Action.MOUNT  # a field wall is mended in the camp, not posted to
	if operation in [Action.MOUNT, Action.REPAIR]:
		return true
	return (
		wall.west_field
		and wall.west_section(target)
		and (
			operation
			in [
				Action.BUILD_TOWER,
				Action.BUILD_WALL_TOWER,
				Action.UPGRADE_POWER,
				Action.UPGRADE_RANGE
			]
		)
	)


func _validate_section_work(world: SimWorld) -> String:
	if world.supplies != null and world.supplies.town_forge_rules:
		if operation in [Action.BUILD_TOWER, Action.BUILD_WALL_TOWER]:
			return "available only during campaign preparation"
		if operation == Action.REPAIR:
			var section := world.siege.fortress.segment(target)
			if (
				section != null
				and section.gate
				and CampaignSmithy.siege_gate_blocked(world, world.siege)
			):
				return CampaignSmithy.GATE_LOCK
	var place_error := _validate_place(world.siege)
	if not place_error.is_empty():
		return place_error
	var squad_error := _validate_squads(world)
	if squad_error.is_empty() and operation == Action.BUILD_WALL_TOWER:
		return WallTowerWorks.blocker(world.siege, target, profile, world)
	return squad_error


func _validate_aim(siege: SiegeBattle) -> String:
	if profile not in [AIM_LEFT, AIM_RIGHT]:
		return "unknown turn"
	var tower := _target_tower(siege)
	if tower == null or tower.hp <= 0:
		return "select a tower"
	if tower.automatic_gun(siege):
		return "This gun aims automatically."
	return "" if tower.sector() else "this tower shoots all round"


## Degrees AIM_TOWER turns a sector by.
func aim_degrees(catalog: SiegeCatalog) -> int:
	var step := roundi(catalog.number("tower_aim_step"))
	return -step if profile == AIM_LEFT else step


## Turns [param tower]'s sector as this AIM_TOWER command asks; true when it turned.
func turn_tower(catalog: SiegeCatalog, tower: SiegeTower) -> bool:
	return tower.turn(aim_degrees(catalog), roundi(catalog.number("tower_aim_limit")))


func ring_repair_refusal(world: SimWorld) -> String:
	var camp := world.commander.camp if world.commander != null else null
	if camp == null:
		return "Fortification work is available in the morning and at night."
	if not camp.in_truce():
		return "Available during the night truce."
	var reason := RingTurrets.repair_blocker(world.siege, _ring_turret(world.siege), world)
	if not reason.is_empty():
		return reason
	return "Not enough gold." if camp.gold < camp.wall_repair_price() else ""


func _ring_turret(siege: SiegeBattle) -> SiegeTower:
	return siege.ring_turrets.by_site(target) if siege.ring_turrets != null else null


func _validate_tower_repair(world: SimWorld) -> String:
	if operation == Action.REPAIR_RING_TURRET:
		return ring_repair_refusal(world)
	var camp := world.commander.camp if world.commander != null else null
	if camp == null:
		return "available only during campaign preparation"
	return (
		"" if camp.in_truce() and _target_tower(world.siege) != null else "select a tower at night"
	)


## Field works: a build at [param point] (FieldWorks) or an upgrade of the tower there.
func _validate_field(world: SimWorld) -> String:
	var catalog := world.siege.catalog
	var problem := ""
	if not point.is_finite():
		problem = "a wall needs a spot on the field"
	elif world.supplies != null:
		problem = "available only outside the campaign battle"
	elif operation not in PREPARATION_ACTIONS:
		problem = "this order takes a wall section"
	elif operation == Action.BUILD_TOWER and not catalog.can_build_tower(profile):
		problem = "unknown tower"
	elif operation == Action.BUILD_TRAP and not catalog.traps.has(profile):
		problem = "unknown trap"
	elif operation == Action.BUILD_WALL and profile not in [WALL_ALONG, WALL_ACROSS]:
		problem = "unknown wall"
	return problem


func _validate_place(siege: SiegeBattle) -> String:
	if operation == Action.BUILD_TOWER and not siege.catalog.can_build_tower(profile):
		return "unknown tower"
	if operation == Action.BUILD_TRAP and not siege.catalog.traps.has(profile):
		return "unknown trap"
	if operation in GATE_ACTIONS and target >= 0:
		var gate := siege.fortress.segment(target)
		if gate == null or not gate.gate:
			return "unknown gate"
	if spot >= 0:
		var at := WallTowerWorks.section_for(siege.fortress, spot)
		if at == null or at.index != target or float(SiegeBattle.wall_site_along(spot)) > at.band.y:
			return "tower site outside the wall section"
	return ""


func _validate_squads(world: SimWorld) -> String:
	if (
		world.supplies != null
		and (operation in PREPARATION_ACTIONS or operation == Action.NIGHT_REPAIR)
	):
		return "available only outside the campaign battle"
	if operation in ENGINE_ACTIONS and world.siege.get_machine(target) == null:
		return "unknown siege machine"
	if operation not in SQUAD_ACTIONS:
		return ""
	if squad_ids.is_empty():
		return "select defending squads"
	for id in squad_ids:
		var squad := world.get_squad(id)
		if id <= 0 or (squad != null and (squad.team != 0 or squad.autonomous_guard)):
			return "invalid defending squad"
	return ""


func apply(world: SimWorld) -> void:
	var siege := world.siege
	if operation == Action.REPAIR_RING_TURRET:
		var reason := ring_repair_refusal(world)
		if reason.is_empty():
			var camp := world.commander.camp
			camp.gold -= camp.wall_repair_price()
			RingTurrets.mend(siege, _ring_turret(siege), camp.economy.repair_amount)
		else:
			siege.message(reason)
		return
	if operation in [Action.NIGHT_REPAIR, Action.REPAIR_TOWER]:
		_upkeep(world)
		return
	if operation == Action.AIM_TOWER:
		_aim(world)
		return
	if siege.phase != SiegeBattle.Phase.ASSAULT:
		return
	if operation in PREPARATION_ACTIONS:
		_prepare_work(world)
		return
	if operation in SQUAD_ACTIONS:
		SiegeOrders.assign(world, self)
		return
	match operation:
		Action.OPEN_GATE, Action.CLOSE_GATE, Action.RAISE_GRATE, Action.LOWER_GRATE:
			siege.set_gate(world, operation, target)
		Action.COMPACT_RANGED_POST:
			_compact(world)


func _compact(world: SimWorld) -> void:
	if squad_ids.size() != 1:
		return
	var shooter := world.get_squad(squad_ids[0])
	if shooter == null or shooter.wall_section < 0:
		return
	var siege := world.siege
	var section := siege.fortress.segment(shooter.wall_section)
	if not WallGarrison.mount_shared(world, shooter, section, PackedInt32Array(), true):
		siege.message("No free wall positions for this squad.")


func _aim(world: SimWorld) -> void:
	var siege := world.siege
	var tower := _target_tower(siege)
	if tower == null or tower.hp <= 0 or not turn_tower(siege.catalog, tower):
		return
	if tower.on_field():
		siege.works.revision += 1
	if siege.phase == SiegeBattle.Phase.ASSAULT:
		var hold := roundi(siege.catalog.number("tower_aim_seconds") * SimWorld.TICK_RATE)
		tower.ready_at = maxi(tower.ready_at, world.tick + hold)


func _upkeep(world: SimWorld) -> void:
	var siege := world.siege
	if operation == Action.NIGHT_REPAIR:
		siege.toggle_night_repair()
		return
	var camp := world.commander.camp if world.commander != null else null
	var tower := _target_tower(siege)
	if tower != null and camp != null:
		EndlessCommand.repair_tower(world, tower, camp)


func _prepare_work(world: SimWorld) -> void:
	var siege := world.siege
	var camp := world.commander.camp if world.commander != null else null
	if camp != null:
		if not camp.in_truce():
			return
		var cost := fortification_cost(siege.catalog, camp.economy)
		if cost <= 0 or cost > camp.gold:
			siege.message("This work costs %d gold.", [cost])
		elif _fortify(world):
			camp.gold -= cost
	elif point.is_finite():
		build_on_field(siege, operation, profile, point)
	else:
		_fortify(world)


func fortification_cost(catalog: SiegeCatalog, economy: RulesCatalog.Economy) -> int:
	var def: SiegeProfile = null
	if operation == Action.BUILD_WALL_TOWER:
		if not catalog.can_build_tower(profile) or not WallTowerWorks.allows(catalog, profile):
			return 0
		return catalog.towers[profile].cost + roundi(catalog.number("wall_tower_extra_cost"))
	if operation == Action.BUILD_TOWER:
		def = catalog.towers.get(profile) if catalog.can_build_tower(profile) else null
	elif operation == Action.BUILD_TRAP:
		def = catalog.traps.get(profile)
	return CampaignFort.cost_of(economy, operation, def)


func _fortify(world: SimWorld) -> bool:
	var siege := world.siege
	if operation == Action.BUILD_WALL_TOWER:
		var reason := WallTowerWorks.blocker(siege, target, profile, world)
		if not reason.is_empty():
			siege.message(reason)
			return false
		return WallTowerWorks.build(siege, target, profile)
	return _fortify_existing(siege)


func _fortify_existing(siege: SiegeBattle) -> bool:
	if point.is_finite():
		var reason := build_on_field(siege, operation, profile, point)
		if not reason.is_empty():
			siege.message(reason)
		return reason.is_empty()
	match operation:
		Action.BUILD_TOWER:
			if siege.catalog.can_build_tower(profile):
				var previous := siege.tower_on(target, spot)
				siege.build_tower(target, profile, spot)
				return siege.tower_on(target, spot) != previous
		Action.BUILD_TRAP:
			var previous: SiegeTrap = siege.traps.get(target)
			siege.build_trap(target, profile)
			return siege.traps.get(target) != previous
		Action.UPGRADE_POWER, Action.UPGRADE_RANGE:
			var tower := siege.tower_on(target, spot)
			if tower == null:
				return false
			var level := tower.level
			var branch := (
				SiegeTower.Branch.POWER
				if operation == Action.UPGRADE_POWER
				else SiegeTower.Branch.RANGE
			)
			siege.upgrade_tower(target, branch, spot)
			return tower.level > level
	return false


func _target_tower(siege: SiegeBattle) -> SiegeTower:
	return siege.works.tower_at(point, 0.0) if point.is_finite() else siege.towers.get(spot)


## Carries out field work [param action] of [param kind] at [param at]; "" when done,
## otherwise why not (also used between campaign battles by CampaignFort).
static func build_on_field(
	siege: SiegeBattle, action: Action, kind: StringName, at: Vector2
) -> String:
	var works := siege.works
	# A saved fort holds no more of each: beyond that the save would not open again.
	if action == Action.BUILD_TOWER and works.towers.size() >= CampaignFort.MAX_WORKS:
		return "The field tower limit is reached."
	if action == Action.BUILD_TRAP and works.traps.size() >= CampaignFort.MAX_WORKS:
		return "The field trap limit is reached."
	match action:
		Action.BUILD_WALL:
			var across := kind == WALL_ACROSS
			var joined := works.snap(at, across)
			var reason := works.blocker(FieldWorks.WALL, joined, across)
			if reason.is_empty() and works.walls.size() >= CampaignFort.MAX_WORKS:
				return "The field wall limit is reached."
			if reason.is_empty():
				works.build_wall(joined, across)
			return reason
		Action.BUILD_TOWER:
			if not siege.catalog.can_build_tower(kind):
				return "Choose a tower."
			var reason := works.blocker(FieldWorks.TOWER, at)
			if reason.is_empty():
				works.build_tower(at, kind)
			return reason
		Action.BUILD_TRAP:
			var reason := works.blocker(FieldWorks.TRAP, at)
			if reason.is_empty():
				works.build_trap(at, kind)
			return reason
		Action.UPGRADE_POWER, Action.UPGRADE_RANGE:
			var tower := works.tower_at(at)
			if tower == null:
				return "No field tower there."
			var branch := (
				SiegeTower.Branch.POWER
				if action == Action.UPGRADE_POWER
				else SiegeTower.Branch.RANGE
			)
			if tower.level >= 3 or tower.branch not in [SiegeTower.Branch.NONE, branch]:
				return "This upgrade is unavailable."
			tower.upgrade(branch, siege.catalog)
			works.revision += 1
			return ""
	return "This order takes a wall section."


func to_dict() -> Dictionary:
	var data := {
		"type": get_kind(),
		"tick": tick,
		"operation": operation,
		"target": target,
		"profile": String(profile),
		"squad_ids": Array(squad_ids),
	}
	if spot >= 0:
		data["spot"] = spot
	if point.is_finite():
		data["point"] = [point.x, point.y]
	return data


static func from_dict(data: Dictionary) -> SiegeCommand:
	var ids := PackedInt32Array()
	var raw_ids: Variant = data.get("squad_ids", [])
	if raw_ids is Array:
		var values: Array = raw_ids
		for raw: Variant in values:
			ids.append(SquadCommand.read_int(raw))
	var command := create(
		SquadCommand.read_int(data.get("tick"), 0),
		SquadCommand.read_int(data.get("operation")) as Action,
		SquadCommand.read_int(data.get("target")),
		ids,
		StringName(str(data.get("profile", "")))
	)
	command.spot = maxi(-1, SquadCommand.read_int(data.get("spot", -1), -1))
	var raw: Variant = data.get("point")
	if raw is Array and (raw as Array).size() == 2:
		var pair: Array = raw
		var at := Vector2(DataConvert.to_float(pair[0]), DataConvert.to_float(pair[1]))
		if at.is_finite():
			command.point = at
	return command
