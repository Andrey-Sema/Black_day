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
}

const PREPARATION_ACTIONS: Array[Action] = [
	Action.BUILD_TOWER, Action.UPGRADE_POWER, Action.UPGRADE_RANGE, Action.BUILD_TRAP
]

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
	if siege == null:
		return "requires a fortress"
	if operation < Action.OPEN_GATE or operation > Action.NIGHT_REPAIR:
		return "unknown siege action"
	if operation in SECTION_ACTIONS and (target < 0 or target >= siege.fortress.segments.size()):
		return "unknown wall section"
	if operation == Action.BUILD_TOWER and not siege.catalog.towers.has(profile):
		return "unknown tower"
	if operation == Action.BUILD_TRAP and not siege.catalog.traps.has(profile):
		return "unknown trap"
	var gate_error := _validate_gate(siege)
	return _validate_squads(world) if gate_error.is_empty() else gate_error


func _validate_gate(siege: SiegeBattle) -> String:
	if operation in GATE_ACTIONS and target >= 0:
		if target >= siege.fortress.segments.size() or not siege.fortress.segments[target].gate:
			return "unknown gate"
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
		if id <= 0 or (squad != null and squad.team != 0):
			return "invalid defending squad"
	return ""


func apply(world: SimWorld) -> void:
	var siege := world.siege
	if operation == Action.NIGHT_REPAIR:
		siege.toggle_night_repair()
		return
	if siege.phase != SiegeBattle.Phase.ASSAULT:
		return
	if operation in SQUAD_ACTIONS:
		SiegeOrders.assign(world, self)
		return
	match operation:
		Action.OPEN_GATE, Action.CLOSE_GATE, Action.RAISE_GRATE, Action.LOWER_GRATE:
			siege.set_gate(world, operation, target)
		Action.BUILD_TOWER:
			siege.build_tower(target, profile)
		Action.BUILD_TRAP:
			siege.build_trap(target, profile)
		Action.UPGRADE_POWER:
			siege.upgrade_tower(target, SiegeTower.Branch.POWER)
		Action.UPGRADE_RANGE:
			siege.upgrade_tower(target, SiegeTower.Branch.RANGE)


func to_dict() -> Dictionary:
	return {
		"type": get_kind(),
		"tick": tick,
		"operation": operation,
		"target": target,
		"profile": String(profile),
		"squad_ids": Array(squad_ids),
	}


static func from_dict(data: Dictionary) -> SiegeCommand:
	var ids := PackedInt32Array()
	var raw_ids: Variant = data.get("squad_ids", [])
	if raw_ids is Array:
		var values: Array = raw_ids
		for raw: Variant in values:
			ids.append(SquadCommand.read_int(raw))
	return create(
		SquadCommand.read_int(data.get("tick"), 0),
		SquadCommand.read_int(data.get("operation")) as Action,
		SquadCommand.read_int(data.get("target")),
		ids,
		StringName(str(data.get("profile", "")))
	)
