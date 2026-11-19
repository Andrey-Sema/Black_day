class_name SquadAI
extends RefCounted
## Squad-level decisions: where the formation anchor goes and which enemy squad it faces.
## Members then follow their slots and fight individually (UnitAI).

const ADVANCE_STEP: float = 1000.0
const HOLD_ENGAGE_RANGE: float = 160.0  ## a holding melee squad attacks enemies this close
const KITE_GAP: float = 140.0  ## reloading shooters fall back from melee closer than this
const BRACE_TRIGGER: float = 260.0  ## pikes stop and set when cavalry charges from this close
const COHESION_SLOW: float = 30.0
const COHESION_STOP: float = 70.0
const RETREAT_SPEED: float = 0.6
const ENGAGED_SPEED: float = 0.4
const RETARGET_PERIOD: int = 10


static func update(world: SimWorld, squad: SimSquad) -> void:
	squad.prev_anchor = squad.anchor
	_decide(world, squad)
	squad.refresh_formation()


static func _decide(world: SimWorld, squad: SimSquad) -> void:
	if squad.order == SimSquad.Order.MOVE:
		if _move_anchor(world, squad, squad.order_point, 0.0, 1.0, true):
			squad.order = SimSquad.Order.NONE
			squad.facing = squad.order_facing
			squad.mode = SimSquad.Mode.HOLD
		return
	var holding := world.get_team_advance(squad.team) == 0.0 or squad.mode == SimSquad.Mode.HOLD
	var target := _target_squad(world, squad, holding)
	if target == null:
		_no_target(world, squad, holding)
		return
	var to_target := target.anchor - squad.anchor
	var distance := to_target.length()
	if distance > 1.0:
		squad.facing = to_target / distance
	if squad.def.is_ranged():
		_shooters(world, squad, target, distance, holding)
	else:
		_melee(world, squad, target, distance)


static func _no_target(world: SimWorld, squad: SimSquad, holding: bool) -> void:
	if holding:
		squad.mode = SimSquad.Mode.HOLD
		return
	squad.mode = SimSquad.Mode.ADVANCE
	var direction := world.get_team_advance(squad.team)
	_move_anchor(
		world, squad, squad.anchor + Vector2(direction * ADVANCE_STEP, 0.0), 0.0, 1.0, true
	)


static func _melee(world: SimWorld, squad: SimSquad, target: SimSquad, distance: float) -> void:
	var was_holding := squad.mode == SimSquad.Mode.HOLD
	if squad.def.can_brace() and target.def.has_tag(&"cavalry") and distance < BRACE_TRIGGER:
		var approach := target.anchor_velocity(SimWorld.TICK_RATE)
		var approaching := approach.dot(squad.anchor - target.anchor) > 0.0
		# Pikes never walk out to meet horse: holding pikes always set, others set if charged.
		if approaching or was_holding or squad.mode == SimSquad.Mode.BRACE:
			squad.mode = SimSquad.Mode.BRACE if approaching else squad.mode
			if not approaching and was_holding:
				squad.mode = SimSquad.Mode.HOLD
			return
	squad.mode = SimSquad.Mode.ENGAGE
	var contact := squad.def.radius + target.def.radius + squad.def.attack_range * 0.8
	_move_anchor(world, squad, target.anchor, contact, 1.0, false)
	if was_holding:
		squad.mode = SimSquad.Mode.HOLD


static func _shooters(
	world: SimWorld, squad: SimSquad, target: SimSquad, distance: float, holding: bool
) -> void:
	var gap := distance - squad.def.radius - target.def.radius
	if holding:
		squad.mode = SimSquad.Mode.HOLD
		return
	if not target.def.is_ranged() and gap < KITE_GAP and _any_reloading(squad):
		squad.mode = SimSquad.Mode.RETREAT
		var away := squad.anchor - target.anchor
		var retreat_point := squad.anchor + away.normalized() * ADVANCE_STEP
		_move_anchor(world, squad, retreat_point, 0.0, RETREAT_SPEED, false)
		return
	squad.mode = SimSquad.Mode.ENGAGE
	var stop := squad.def.radius + target.def.radius + squad.def.attack_range * 0.85
	_move_anchor(world, squad, target.anchor, stop, 1.0, false)


## Moves the anchor towards [param point], waiting for stragglers. True when arrived.
static func _move_anchor(
	world: SimWorld,
	squad: SimSquad,
	point: Vector2,
	stop_distance: float,
	speed_factor: float,
	face_travel: bool
) -> bool:
	var offset := point - squad.anchor
	var distance := offset.length()
	if distance <= stop_distance:
		return true
	var factor := speed_factor
	var scatter := squad.cohesion_error()
	if scatter > COHESION_STOP:
		return false
	if scatter > COHESION_SLOW:
		factor *= 0.5
	if _any_engaged(squad):
		factor *= ENGAGED_SPEED
	var step_len := squad.def.speed * factor / float(SimWorld.TICK_RATE)
	var travel := minf(step_len, distance - stop_distance)
	squad.anchor = world.clamp_to_field(squad.anchor + offset / distance * travel)
	if face_travel and distance > 1.0:
		squad.facing = offset / distance
	return travel < step_len


static func _target_squad(world: SimWorld, squad: SimSquad, holding: bool) -> SimSquad:
	var current := world.get_squad(squad.target_squad_id)
	var lost := squad.target_squad_id != -1 and (current == null or not current.is_alive())
	if not lost and (world.tick + squad.retarget_phase) % RETARGET_PERIOD != 0:
		return current
	var reach := squad.def.sight_range + squad.width()
	if holding and not squad.def.is_ranged():
		reach = HOLD_ENGAGE_RANGE
	var best: SimSquad = null
	var best_dist := reach * reach
	for other in world.squads:
		if other.team == squad.team or not other.is_alive():
			continue
		var dist := squad.anchor.distance_squared_to(other.anchor)
		if dist < best_dist or (dist == best_dist and best != null and other.id < best.id):
			best = other
			best_dist = dist
	squad.target_squad_id = best.id if best != null else -1
	return best


static func _any_reloading(squad: SimSquad) -> bool:
	for member in squad.members:
		if member.cooldown_ticks > 0:
			return true
	return false


static func _any_engaged(squad: SimSquad) -> bool:
	for member in squad.members:
		if member.is_engaged():
			return true
	return false
