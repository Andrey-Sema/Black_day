class_name KeepDefense
extends RefCounted
## A campaign keep's battlements fire actual archer shots without spawning soldiers.
## The gate guard is a normal, targetable squad, but only its local duty may issue orders.

const SHOOTER: StringName = &"archer"
const GUARD: StringName = &"halberdier"
## Calibrated to the existing grounded keep sprite's lower pair of battlements. Its
## projected gate foot is 39.2 px below [member SiegeKeep.point] before elevation.
const TOWER_X: float = 82.0
const TOWER_Z: float = 85.0
const DOOR_OFFSET := Vector2(0.0, 88.0)

var guard_post: Vector2
var _guard_range: float
var _archers_per_tower: int
var _emitters: Array[SimUnit] = []
var _ready: PackedInt32Array = [0, 0]
var _targets: Array[SimUnit] = []
var _squads: Array[SimSquad] = []


func _init(world: SimWorld, point: Vector2) -> void:
	var catalog := world.db.siege
	_guard_range = catalog.number("keep_guard_range")
	_archers_per_tower = roundi(catalog.number("keep_arrows_per_tower"))
	guard_post = world.clamp_to_field(point + DOOR_OFFSET)
	var def := world.db.get_unit(SHOOTER)
	for side: float in [-1.0, 1.0]:
		# A private attack origin, never in the world, target grid, pick list or cap.
		var emitter := SimUnit.new(-1, def, 0, point + Vector2(side * TOWER_X, 0.0))
		emitter.z = TOWER_Z
		_emitters.append(emitter)
	var guard := world.spawn_squad(GUARD, 0, guard_post, Vector2.DOWN)
	if guard != null:
		guard.autonomous_guard = true
		guard.stance = SimSquad.Stance.DEFENSIVE
		guard.mode = SimSquad.Mode.HOLD
		for member in guard.members:
			member.player_selectable = false


func fire(world: SimWorld) -> void:
	for index in _emitters.size():
		if world.tick < _ready[index]:
			continue
		var emitter := _emitters[index]
		var target := _target(world, emitter)
		if target == null:
			_ready[index] = world.tick + SquadAI.RETARGET_PERIOD
			continue
		for shot in _archers_per_tower:
			Combat.fire(world, emitter, target)
		_ready[index] = world.tick + emitter.def.attack_interval_ticks


func _target(world: SimWorld, emitter: SimUnit) -> SimUnit:
	_targets.clear()
	var reach := emitter.def.attack_range
	world.grid.query_opponents(
		emitter.pos, reach + emitter.def.radius + world.max_body_radius, 0, _targets
	)
	var best: SimUnit
	var distance := reach
	for target in _targets:
		if target.team == 0 or not target.is_alive():
			continue
		var gap := CombatRules.gap_between(
			emitter.pos, emitter.def.radius, target.pos, target.def.radius
		)
		if gap <= distance and (best == null or gap < distance or target.id < best.id):
			best = target
			distance = gap
	return best


func guard_target(world: SimWorld, guard: SimSquad) -> SimSquad:
	var keep := world.siege.keep
	var best := world.get_squad(guard.target_squad_id)
	if not intruder(world, keep.point, _guard_range, best):
		best = null
	if (world.tick + guard.retarget_phase) % SquadAI.RETARGET_PERIOD != 0:
		return best
	var distance := INF
	_squads.clear()
	world.squad_grid.query(keep.point, _guard_range, _squads)
	for squad in _squads:
		if not intruder(world, keep.point, _guard_range, squad):
			continue
		var next := guard.anchor.distance_squared_to(squad.anchor)
		if next < distance or (next == distance and best != null and squad.id < best.id):
			best = squad
			distance = next
	return best


## Whether [param squad] is a standing enemy on foot within [param reach] of the keep, inside
## the castle's walls.
static func intruder(world: SimWorld, point: Vector2, reach: float, squad: SimSquad) -> bool:
	if squad == null or squad.team == 0 or squad.routed or squad.def.flyer or not squad.is_alive():
		return false
	var ring := world.siege.fortress.ring
	return (
		squad.anchor.distance_squared_to(point) <= reach * reach
		and (ring == null or not ring.outside(squad.anchor))
	)


func checksum() -> int:
	return hash(_ready)
