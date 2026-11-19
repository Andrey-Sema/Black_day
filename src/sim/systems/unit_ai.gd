class_name UnitAI
extends RefCounted
## Behaviour of one soldier inside a squad: keep the slot, fight what is in reach.

const LEASH: float = 50.0  ## how far a melee soldier may leave his slot to strike
const RETARGET_PERIOD: int = 10
const BACKUP_REACH: float = 22.0  ## shooters draw the backup weapon below this gap
const BACKUP_INTERVAL_TICKS: int = SimWorld.TICK_RATE
const CATCH_UP_SPEED: float = 1.2  ## soldiers jog a bit faster to regain their slot


static func update(world: SimWorld, unit: SimUnit, squad: SimSquad, query: Array[SimUnit]) -> void:
	if not unit.is_alive():
		return
	if unit.cooldown_ticks > 0:
		unit.cooldown_ticks -= 1
	if unit.engaged_ticks > 0:
		unit.engaged_ticks -= 1
	var slot := squad.slot_position(unit.slot_index)
	if squad.order == SimSquad.Order.MOVE or squad.mode == SimSquad.Mode.RETREAT:
		unit.state = SimUnit.State.MOVING
		_go_to_slot(world, unit, slot)
		return
	var in_contact := squad.mode == SimSquad.Mode.ENGAGE or squad.mode == SimSquad.Mode.BRACE
	var urgent := in_contact and not unit.def.is_ranged()
	var target := _target(world, unit, squad, query, urgent)
	if unit.def.is_ranged():
		_shooter(world, unit, squad, target, slot)
	else:
		_melee(world, unit, squad, target, slot)


static func _melee(
	world: SimWorld, unit: SimUnit, squad: SimSquad, target: SimUnit, slot: Vector2
) -> void:
	if target != null:
		var gap := CombatRules.gap_between(unit.pos, unit.def.radius, target.pos, target.def.radius)
		if gap <= unit.def.attack_range:
			unit.state = SimUnit.State.ATTACKING
			if unit.cooldown_ticks == 0:
				Combat.melee_attack(world, unit, target)
				unit.cooldown_ticks = unit.def.attack_interval_ticks
			return
		var waits_for_horse := unit.def.can_brace() and target.def.has_tag(&"cavalry")
		if squad.mode != SimSquad.Mode.BRACE and not waits_for_horse:
			# Step towards the enemy, but never further than LEASH from the slot.
			var stop := unit.def.radius + target.def.radius + unit.def.attack_range * 0.9
			var wanted := target.pos - (target.pos - unit.pos).normalized() * stop
			var from_slot := wanted - slot
			if from_slot.length() > LEASH:
				wanted = slot + from_slot.normalized() * LEASH
			var reached := Movement.move_towards(world, unit, wanted, 0.5, 1.0)
			unit.state = SimUnit.State.IDLE if reached else SimUnit.State.MOVING
			return
	var arrived := _go_to_slot(world, unit, slot)
	if squad.mode == SimSquad.Mode.BRACE and arrived:
		unit.state = SimUnit.State.BRACING
	else:
		unit.state = SimUnit.State.IDLE if arrived else SimUnit.State.MOVING


static func _shooter(
	world: SimWorld, unit: SimUnit, squad: SimSquad, target: SimUnit, slot: Vector2
) -> void:
	if target != null:
		var gap := CombatRules.gap_between(unit.pos, unit.def.radius, target.pos, target.def.radius)
		if gap <= BACKUP_REACH:
			unit.state = SimUnit.State.ATTACKING
			if unit.cooldown_ticks == 0:
				Combat.backup_attack(world, unit, target)
				unit.cooldown_ticks = BACKUP_INTERVAL_TICKS
			return
		var in_formation := unit.pos.distance_to(slot) < squad.spacing()
		if gap <= unit.def.attack_range and in_formation:
			unit.state = SimUnit.State.ATTACKING
			if unit.cooldown_ticks == 0:
				Combat.fire(world, unit, target)
				unit.cooldown_ticks = unit.def.attack_interval_ticks
			_go_to_slot(world, unit, slot)
			return
	var arrived := _go_to_slot(world, unit, slot)
	unit.state = SimUnit.State.IDLE if arrived else SimUnit.State.MOVING


static func _go_to_slot(world: SimWorld, unit: SimUnit, slot: Vector2) -> bool:
	var far := unit.pos.distance_to(slot) > unit.def.radius
	return Movement.move_towards(world, unit, slot, 0.0, CATCH_UP_SPEED if far else 1.0)


## Nearest enemy within reach. Re-evaluated on a staggered schedule, when the target dies, or
## every tick while the soldier has no target but his squad is in contact ([param urgent]).
static func _target(
	world: SimWorld, unit: SimUnit, squad: SimSquad, query: Array[SimUnit], urgent: bool
) -> SimUnit:
	var current := world.get_unit(unit.target_id)
	var lost := unit.target_id != -1 and (current == null or not current.is_alive())
	var idle_in_contact := urgent and current == null
	var scheduled := (world.tick + unit.retarget_phase) % RETARGET_PERIOD == 0
	if not lost and not idle_in_contact and not scheduled:
		return current
	var best: SimUnit = null
	if unit.def.is_ranged():
		best = _nearest_in_squad(unit, world.get_squad(squad.target_squad_id))
		if best == null or _gap(unit, best) > BACKUP_REACH:
			var close := _nearest_in_grid(world, unit, BACKUP_REACH + unit.def.radius, query)
			if close != null:
				best = close
	else:
		var reach := unit.def.attack_range + unit.def.radius + world.max_radius + LEASH
		best = _nearest_in_grid(world, unit, reach, query)
	unit.target_id = best.id if best != null else -1
	return best


## Shooters aim at the squad their own squad engages: no wide grid search needed.
static func _nearest_in_squad(unit: SimUnit, enemy: SimSquad) -> SimUnit:
	if enemy == null:
		return null
	var best: SimUnit = null
	var best_gap := unit.def.attack_range
	for other in enemy.members:
		var gap := _gap(unit, other)
		if gap <= best_gap and (best == null or gap < best_gap or other.id < best.id):
			best = other
			best_gap = gap
	return best


static func _nearest_in_grid(
	world: SimWorld, unit: SimUnit, reach: float, query: Array[SimUnit]
) -> SimUnit:
	query.clear()
	world.grid.query_radius(unit.pos, reach, query)
	var best: SimUnit = null
	var best_gap := INF
	for other in query:
		if other.team == unit.team or not other.is_alive():
			continue
		var gap := _gap(unit, other)
		if gap > reach:
			continue
		if gap < best_gap or (gap == best_gap and best != null and other.id < best.id):
			best = other
			best_gap = gap
	return best


static func _gap(a: SimUnit, b: SimUnit) -> float:
	return CombatRules.gap_between(a.pos, a.def.radius, b.pos, b.def.radius)
