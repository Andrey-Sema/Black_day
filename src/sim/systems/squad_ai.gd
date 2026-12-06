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
const COHESION_EASE: float = 15.0  ## scatter where the pace starts easing towards half
## A squad scattered past COHESION_STOP waits for its stragglers at most this long, then goes
## on at half pace and they catch up. In a packed courtyard the squads of 0.17.0 (twice the
## men) could stay scattered past the limit for good: refugees never reached the keep.
const STRAGGLER_PATIENCE: int = SimWorld.TICK_RATE * 3
const RETREAT_SPEED: float = 0.6
const ENGAGED_SPEED: float = 0.4
const RETARGET_PERIOD: int = 10
## Fastest a formation wheels round (radians per tick, 180° a second). Turning instantly
## swung every slot across the formation whenever the nearest enemy changed sides.
const MAX_TURN: float = PI / SimWorld.TICK_RATE
## A squad keeps its current enemy unless another is clearly nearer: its distance must be
## below this share of the current one (0.85² on squared distances). Re-picking the nearest
## every half second flipped between two enemies at similar range, and the formation with it.
const RETARGET_MARGIN_SQ: float = 0.7225
## A travelling squad that has not come STALL_PROGRESS px closer to its goal for STALL_TICKS
## (and is not fighting) gives the order up and holds where it is: pressed against a shut
## gate it used to march in place for good, deaf to the enemy beating on it.
const STALL_TICKS: int = SimWorld.TICK_RATE * 4
const STALL_PROGRESS: float = 6.0
## Do not let repeatedly switching corners keep an unreachable order alive forever.
const STALL_ROUTE_LIMIT: int = 8


static func update(world: SimWorld, squad: SimSquad) -> void:
	squad.prev_anchor = squad.anchor
	if (
		not squad.king_destination.is_finite()
		and not squad.assault_marker.is_finite()
		and squad.march_speed != 1.0
		and (_march_reached(world, squad) or _any_engaged(squad))
	):
		squad.march_speed = 1.0
	var previous_facing := squad.facing
	if squad.routed:
		squad.mode = SimSquad.Mode.RETREAT
		return
	if (
		not squad.wall_walk_path.is_empty()
		and squad.order in [SimSquad.Order.NONE, SimSquad.Order.ATTACK]
	):
		squad.mode = SimSquad.Mode.HOLD
		WallPlaces.advance_walk(world, squad)
		return
	if squad.autonomous_guard and world.siege != null and world.siege.keep.defense != null:
		_keep_duty(world, squad)
	elif squad.king_destination.is_finite():
		squad.mode = SimSquad.Mode.ADVANCE
		_move_anchor(world, squad, squad.king_destination, 0.0, 1.0, false)
		if squad.anchor.x >= squad.king_destination.x:
			squad.king_destination = Vector2.INF
			squad.march_speed = 1.0
			squad.finish_order()
	elif world.commander == null or not world.commander.coordinate(world, squad):
		if world.siege == null or not SiegeOrders.prepare(world, squad):
			_decide(world, squad)
	if squad.facing != previous_facing:
		squad.turn_to = squad.facing
	if squad.turn_to != Vector2.ZERO:
		squad.facing = turned(previous_facing, squad.turn_to)
		if squad.facing.is_equal_approx(squad.turn_to):
			squad.facing = squad.turn_to
			squad.turn_to = Vector2.ZERO
	if squad.facing != previous_facing:
		squad.refresh_formation()


static func _keep_duty(world: SimWorld, guard: SimSquad) -> void:
	var defense := world.siege.keep.defense
	var threat := defense.guard_target(world, guard)
	guard.target_squad_id = threat.id if threat != null else -1
	if threat != null:
		_fight(world, guard, threat, SimSquad.Stance.DEFENSIVE)
	else:
		var arrived := _move_anchor(world, guard, defense.guard_post, guard.def.radius, 1.0, true)
		guard.mode = SimSquad.Mode.HOLD if arrived else SimSquad.Mode.ADVANCE


static func _march_reached(world: SimWorld, squad: SimSquad) -> bool:
	if world.siege != null and world.siege.fortress.west_section(squad.assault_lane):
		return squad.anchor.x >= squad.march_x
	return squad.anchor.x <= squad.march_x


## [param wanted] facing, reached from [param from] by at most MAX_TURN.
static func turned(from: Vector2, wanted: Vector2) -> Vector2:
	var angle := from.angle_to(wanted)
	if absf(angle) <= MAX_TURN:
		return wanted
	# Normalized: a facing turned tick after tick would otherwise drift off unit length
	# (siege_sweep seed 17, 0.20.0: validate() flagged a sapper squad's facing).
	return from.rotated(signf(angle) * MAX_TURN).normalized()


static func _decide(world: SimWorld, squad: SimSquad) -> void:
	squad.start_queued_order()
	match squad.order:
		SimSquad.Order.MOVE, SimSquad.Order.RETREAT:
			_travel(world, squad)
			return
		SimSquad.Order.ATTACK:
			var target := world.get_squad(squad.order_target_id)
			if target != null and target.is_alive():
				squad.target_squad_id = target.id
				_fight(world, squad, target, SimSquad.Stance.AGGRESSIVE)
				return
			squad.finish_order()
			squad.has_hold_point = true
			squad.mode = SimSquad.Mode.HOLD
			return
		SimSquad.Order.ATTACK_MOVE:
			var target := _target_squad(world, squad, false)
			if target != null:
				_fight(world, squad, target, SimSquad.Stance.AGGRESSIVE)
			else:
				_travel(world, squad)
			return
	var holding := squad.stance != SimSquad.Stance.AGGRESSIVE
	var target := _target_squad(world, squad, holding)
	if target == null:
		if world.siege == null or not SiegeOrders.idle_engine_fire(world, squad):
			_no_target(world, squad, holding)
	else:
		_fight(world, squad, target, squad.stance)


static func _travel(world: SimWorld, squad: SimSquad) -> void:
	if _wait_for_allied_gate(world, squad):
		squad.mode = SimSquad.Mode.HOLD
		squad.stall_ticks = 0
		return
	squad.mode = (
		SimSquad.Mode.RETREAT if squad.order == SimSquad.Order.RETREAT else SimSquad.Mode.ADVANCE
	)
	var point := squad.order_point
	var waypoint := point if world.siege == null else world.siege.anchor_goal(squad, point)
	waypoint = AlliedWalkaround.waypoint(world, squad, point, waypoint)
	if _move_anchor(world, squad, point, 0.0, 1.0, true, waypoint):
		squad.facing = squad.order_facing
		squad.has_hold_point = true
		squad.finish_order()
		squad.mode = SimSquad.Mode.HOLD
	elif _stalled(squad, waypoint):
		if world.siege != null and squad.team == 0:
			var wall := world.siege.fortress
			if wall.side(squad.anchor) != wall.side(squad.order_point):
				world.siege.message("A squad cannot get through the wall: open the gate")
		squad.has_hold_point = true
		squad.finish_order()
		squad.order_queue.clear()
		squad.mode = SimSquad.Mode.HOLD


## A sortie waits at the friendly wall for the player to open a route.
static func _wait_for_allied_gate(world: SimWorld, squad: SimSquad) -> bool:
	if world.siege == null or squad.team != 0 or squad.order != SimSquad.Order.ATTACK_MOVE:
		return false
	if world.siege.gate_sealed:
		return false
	var wall := world.siege.fortress
	var face := wall.x - wall.half_width - squad.def.radius
	if squad.anchor.x < face - 2.0 or squad.anchor.x >= wall.x or squad.order_point.x < wall.x:
		return false
	return wall.nearest_passage(squad.anchor, squad.order_point, squad.def.radius) == null


## True once [param squad] has made no headway towards its order point for STALL_TICKS.
static func _stalled(squad: SimSquad, waypoint: Vector2) -> bool:
	var distance := squad.anchor.distance_to(squad.order_point)
	if distance < squad.stall_best - STALL_PROGRESS or _any_engaged(squad):
		squad.stall_best = minf(distance, squad.stall_best)
		squad.stall_ticks = 0
		squad.stall_route.clear()
		return false
	if not waypoint.is_equal_approx(squad.order_point) and _route_progress(squad, waypoint):
		squad.stall_ticks = 0
		return false
	squad.stall_ticks += 1
	return squad.stall_ticks >= STALL_TICKS


## A legal corner may lead away from the order at first. Measure progress along that leg
## as well, without crediting oscillation back along a previously visited leg.
static func _route_progress(squad: SimSquad, waypoint: Vector2) -> bool:
	if waypoint.is_equal_approx(squad.prev_anchor):
		return false
	if not squad.stall_route.has(waypoint):
		if squad.stall_route.size() >= STALL_ROUTE_LIMIT:
			return false
		squad.stall_route[waypoint] = squad.prev_anchor.distance_to(waypoint)
	var distance := squad.anchor.distance_to(waypoint)
	if distance > squad.stall_route[waypoint] - STALL_PROGRESS:
		return false
	squad.stall_route[waypoint] = distance
	return true


static func _fight(
	world: SimWorld, squad: SimSquad, target: SimSquad, stance: SimSquad.Stance
) -> void:
	var to_target := target.anchor - squad.anchor
	var distance := to_target.length()
	if distance > 1.0 and stance != SimSquad.Stance.HOLD_GROUND:
		squad.facing = to_target / distance
	if squad.def.is_ranged():
		_shooters(world, squad, target, distance, stance != SimSquad.Stance.AGGRESSIVE)
	else:
		_melee(world, squad, target, distance, stance)


static func _no_target(world: SimWorld, squad: SimSquad, holding: bool) -> void:
	if holding or squad.has_hold_point:
		squad.mode = SimSquad.Mode.HOLD
		return
	squad.mode = SimSquad.Mode.ADVANCE
	var direction := world.get_team_advance(squad.team)
	var goal := squad.anchor + Vector2(direction * ADVANCE_STEP, 0.0)
	if world.siege != null and squad.team == 1 and not squad.def.flyer:
		# Outside the wall with nobody to fight: make for the keep, so the way runs through a
		# breach. A short step left ran into the ring's corner by the field edge and whole
		# squads stood in an open breach (0.21.0, the double-wall audit).
		var keep := world.siege.keep.point
		var wall := world.siege.fortress
		var west := wall.west_section(squad.assault_lane)
		if west:
			direction = 1.0
		if (west or wall.side(squad.anchor) > 0.0) and keep.is_finite():
			goal = keep
	var behind := _nearest_enemy_behind(world, squad, direction)
	if behind != null:
		goal = behind.anchor  # the armies passed each other (flyers): turn back, not off the map
	_move_anchor(world, squad, goal, 0.0, 1.0, true)


## The nearest enemy squad when every enemy lies behind the advance (null otherwise, or with
## no direction to advance in). Runs every tick for every squad without a target, so it walks
## the enemy list only: scanning all squads walked the whole own army first, an all-pairs cost
## (8 µs a call on 200 squads). The enemy list keeps creation order, so the pick is the same.
static func _nearest_enemy_behind(world: SimWorld, squad: SimSquad, direction: float) -> SimSquad:
	if direction == 0.0:
		return null
	var nearest: SimSquad = null
	var best := INF
	for other in world.opposing_squads(squad.team):
		if other.team == squad.team or not other.is_alive() or other.routed:
			continue
		if (other.anchor.x - squad.anchor.x) * direction > 0.0:
			return null  # someone is still ahead: keep advancing as before
		var distance := other.anchor.distance_squared_to(squad.anchor)
		if distance < best:
			nearest = other
			best = distance
	return nearest


static func _melee(
	world: SimWorld, squad: SimSquad, target: SimSquad, distance: float, stance: SimSquad.Stance
) -> void:
	if squad.def.can_brace() and target.def.has_tag(&"cavalry") and distance < BRACE_TRIGGER:
		var approach := target.anchor_velocity(SimWorld.TICK_RATE)
		var approaching := approach.dot(squad.anchor - target.anchor) > 0.0
		if approaching or stance != SimSquad.Stance.AGGRESSIVE or squad.mode == SimSquad.Mode.BRACE:
			if approaching:
				squad.mode = SimSquad.Mode.BRACE
			elif stance != SimSquad.Stance.AGGRESSIVE:
				squad.mode = SimSquad.Mode.HOLD
			return
	if stance == SimSquad.Stance.HOLD_GROUND:
		squad.mode = SimSquad.Mode.HOLD
		return
	if _cycle_charge(world, squad, target):
		return
	squad.mode = SimSquad.Mode.ENGAGE
	var contact := squad.def.radius + target.def.radius + squad.attack_range() * 0.8
	_move_anchor(world, squad, contact_point(squad, target), contact, 1.0, false)
	if stance == SimSquad.Stance.DEFENSIVE:
		squad.mode = SimSquad.Mode.HOLD


## Shock cavalry stuck in a melee rides clear and charges again (morale battles). True while
## the squad is riding out; its soldiers then march (no blows) and the enemy gets a parting
## cut, the price of the manoeuvre. Never against pikes, which would meet the next charge.
static func _cycle_charge(world: SimWorld, squad: SimSquad, target: SimSquad) -> bool:
	var rules := world.db.rules.tactics
	if (
		world.morale == null
		or squad.def.charge_bonus < rules.recharge_min_bonus
		or squad.def.is_ranged()
	):
		return false
	if squad.recharge_until > world.tick:
		squad.mode = SimSquad.Mode.RETREAT
		if _move_anchor(world, squad, squad.recharge_point, squad.def.radius, 1.0, true):
			squad.recharge_until = world.tick
			_drop_targets(squad)  # pick whoever is nearest when the charge lands
		return true
	squad.melee_ticks = squad.melee_ticks + 1 if _any_fighting(squad) else 0
	if squad.melee_ticks < rules.recharge_after_ticks or target.def.can_brace():
		return false
	squad.melee_ticks = 0
	squad.recharge_until = world.tick + rules.recharge_ticks
	var away := (squad.anchor - target.anchor).normalized()
	if away.is_zero_approx():
		away = -squad.facing
	squad.recharge_point = world.clamp_to_field(squad.anchor + away * rules.recharge_distance)
	squad.mode = SimSquad.Mode.RETREAT
	_drop_targets(squad)
	return true


static func _drop_targets(squad: SimSquad) -> void:
	for member in squad.members:
		member.target_id = -1


## Where a melee squad closes in on [param target]. Cavalry rides at the formation (its
## anchor), so a charge meets the line head-on. Infantry walks to the nearest enemy soldier:
## aiming at the anchor alone stalled breach fights whose soldiers stood away from their
## anchor, because both squads stopped short and the soldiers, leashed to their slots, never
## reached each other.
static func contact_point(squad: SimSquad, target: SimSquad) -> Vector2:
	if target.wall_section >= 0 or squad.def.has_tag(&"cavalry"):
		return target.anchor
	var best := target.anchor
	var best_distance := INF
	for member in target.members:
		if not member.is_alive():
			continue
		var distance := member.pos.distance_squared_to(squad.anchor)
		if distance < best_distance:
			best = member.pos
			best_distance = distance
	return best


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
	var stop := squad.def.radius + target.def.radius + squad.attack_range() * 0.85
	_move_anchor(world, squad, target.anchor, stop, 1.0, false)


static func move_for_siege(world: SimWorld, squad: SimSquad, point: Vector2, reach: float) -> void:
	_move_anchor(world, squad, point, reach, 1.0, true)


## Moves the anchor towards [param point], waiting for stragglers. True when arrived.
static func _move_anchor(
	world: SimWorld,
	squad: SimSquad,
	point: Vector2,
	stop_distance: float,
	speed_factor: float,
	face_travel: bool,
	waypoint: Vector2 = Vector2.INF
) -> bool:
	if not waypoint.is_finite():
		waypoint = point if world.siege == null else world.siege.anchor_goal(squad, point)
	var routed := not waypoint.is_equal_approx(point)
	var stop := 0.0 if routed else stop_distance
	var offset := waypoint - squad.anchor
	var distance := offset.length()
	if distance <= stop:
		return not routed
	var factor := speed_factor
	if squad.def.has_tag(&"wild") and world.morale != null:
		# Wild troops do not wait for stragglers: the pack runs at its own pace.
		factor *= world.db.rules.tactics.wild_pace
	else:
		var scatter := squad.cohesion_error()
		var gate_transit := scatter >= COHESION_EASE and _uses_narrow_gate(world, squad, waypoint)
		if scatter < COHESION_STOP or gate_transit:
			squad.straggler_wait = 0
		elif squad.straggler_wait < STRAGGLER_PATIENCE:
			squad.straggler_wait += 1
			return false
		# Waits for stragglers: half pace from COHESION_SLOW, a stop at COHESION_STOP. The pace
		# eases into the half over COHESION_EASE instead of dropping at once, which made the
		# whole squad surge and halt in turns. (Easing all the way to zero instead froze
		# shooters falling back while they reload: frost mages lost 13 of their duels.)
		var lag := clampf((scatter - COHESION_EASE) / (COHESION_SLOW - COHESION_EASE), 0.0, 1.0)
		if not gate_transit:
			factor *= lerpf(1.0, 0.5, lag)
	if _any_engaged(squad):
		factor *= ENGAGED_SPEED
	if world.front != null and not squad.def.flyer:
		factor *= world.front.speed(squad.anchor, world.bounds.size.y)
	var step_len := squad.def.speed * squad.pace() * factor / float(SimWorld.TICK_RATE)
	var travel := minf(step_len, distance - stop)
	var requested := world.clamp_to_field(squad.anchor + offset / distance * travel)
	squad.anchor = requested if world.siege == null else world.siege.anchor_step(squad, requested)
	if face_travel and distance > 1.0:
		squad.facing = offset / distance
	return not routed and travel >= distance - stop and squad.anchor.is_equal_approx(requested)


## Riders and infantry have to bunch up to pass a standing arch. The anchor must clear the
## opening, rather than asking the rear files to re-form their line against solid shoulders.
## Each member still follows the same swept collision and rejoins its own slot afterward.
static func _uses_narrow_gate(world: SimWorld, squad: SimSquad, waypoint: Vector2) -> bool:
	if world.siege == null or squad.def.flyer or squad.tunnel_open or squad.wall_section >= 0:
		return false
	var wall := world.siege.fortress
	var clearance := wall.half_width + squad.def.radius + 10.0
	if wall.west_field and absf(squad.anchor.x - wall.ring.rear_x) <= clearance * 3.0:
		return _through_gate(squad, waypoint, wall, wall.ring.rear_x, true)
	if absf(squad.anchor.x - wall.x) > clearance * 3.0:
		return false
	return _through_gate(squad, waypoint, wall, wall.x, false)


static func _through_gate(
	squad: SimSquad, waypoint: Vector2, wall: SiegeFortress, x: float, rear: bool
) -> bool:
	var clearance := wall.half_width + squad.def.radius + 10.0
	var anchor_side := squad.anchor.x < x
	var crossing := anchor_side != (waypoint.x < x)
	var line := waypoint.y if absf(waypoint.x - x) <= clearance else squad.anchor.y
	if crossing:
		line = SiegeFortress._y_at_x(squad.anchor, waypoint, x)
	var gate := wall.ring.rear_section_at(line) if rear else wall.section_at(line)
	var narrow := gate.gate and gate.hp > 0
	if rear and not narrow:
		narrow = gate.hp == 0 and gate.band.y - gate.band.x < squad.width()
	if not narrow or not wall.passage_contains(gate, line, squad.def.radius):
		return false
	if crossing or absf(waypoint.x - x) <= clearance:
		return true
	for member in squad.members:
		if not member.withdrawing and (member.pos.x < x) != anchor_side:
			return true
	return false


static func _target_squad(world: SimWorld, squad: SimSquad, holding: bool) -> SimSquad:
	var current := world.get_squad(squad.target_squad_id)
	var keep_order := squad.order_prioritize_keep and squad.order == SimSquad.Order.ATTACK_MOVE
	var drop_routed := keep_order and current != null and current.routed
	var lost := (
		squad.target_squad_id != -1 and (current == null or not current.is_alive() or drop_routed)
	)
	if drop_routed:
		squad.target_squad_id = -1
		current = null
	if not lost and (world.tick + squad.retarget_phase) % RETARGET_PERIOD != 0:
		return current
	var reach := squad.def.sight_range + squad.width() + squad.rampart_bonus()
	if world.front != null:
		reach *= world.front.visibility()
	var weighted := world.morale != null
	var tactics := world.db.rules.tactics
	# A holding line meets enemies close by, and (morale battles) enemies further out that
	# fall on the shooters, mages or healers it stands beside.
	var guarded: Array[Vector2] = []
	var guard_sq := 0.0
	if holding and not squad.def.is_ranged():
		reach = HOLD_ENGAGE_RANGE
		if weighted:
			_guarded_allies(world, squad, guarded)
			if not guarded.is_empty():
				reach = maxf(reach, tactics.guard_reach)
				guard_sq = tactics.guard_threat * tactics.guard_threat
	var close_sq := HOLD_ENGAGE_RANGE * HOLD_ENGAGE_RANGE
	var best: SimSquad = null
	var reach_sq := reach * reach
	# Weighted distances may exceed the reach: the reach filter below already ran on the bare
	# distance, so with weights any enemy in reach may win.
	var best_dist := INF if weighted else reach_sq
	var melee := not squad.def.is_ranged()
	# Hoisted out of the loop over the candidates, run on every retarget tick.
	var team := squad.team
	var anchor := squad.anchor
	var on_wall := squad.wall_section >= 0
	var focus := EnemyCaptains.focus(world, squad) if weighted else -1
	var captains := world.db.rules.captains
	var pairs := TargetChoice.pairs_of(world, squad.def)
	# A melee squad already trading blows keeps to whom its men fight (the nearest): picking a
	# "better" enemy across the melee pulled the anchor away and stretched the ranks. It still
	# leaves a broken enemy for a fresh one.
	var in_melee := melee and _any_engaged(squad)
	var routed_push := tactics.routed_push * tactics.routed_push
	# Only squads around the reach can win, plus the current enemy (its margin below lets it
	# win from a little beyond). The pick is the nearest, then the lowest id, so it does not
	# depend on the order the grid lists them in. The pixel of padding covers rounding.
	var candidates: Array[SimSquad] = []
	world.squad_grid.query(anchor, reach + 1.0, candidates)
	if current != null and not candidates.has(current):
		candidates.append(current)
	for other in candidates:
		if other.team == team or (keep_order and other.routed):
			continue
		var dist := anchor.distance_squared_to(other.anchor)
		# Distance first, it is the cheapest filter. With morale weights only the reach
		# applies. Without them a squad further than the best one so far can never win,
		# unless it is the current enemy (its distance still shrinks by the margin below).
		if weighted:
			if dist >= reach_sq:
				continue
		elif dist > best_dist and other != current:
			continue
		if not other.is_alive():
			continue
		# Soldiers on the ground cannot cross swords with soldiers on the wall walk (and the
		# other way round): chasing them left squads standing at the wall foot.
		if melee and (other.wall_section >= 0) != on_wall:
			continue
		if (
			not melee
			and not on_wall
			and other.wall_section < 0
			and not squad.def.flyer
			and not other.def.flyer
			and not Combat.ground_line_clear(world, anchor, other.anchor)
		):
			continue
		if not guarded.is_empty() and dist > close_sq and not _threatens(other, guarded, guard_sq):
			continue  # beyond the line's own reach and nobody it guards is in danger
		if weighted:
			if other.def.has_tag(&"saboteur"):
				dist *= 0.45
			if in_melee:
				dist *= routed_push if other.routed else 1.0
			else:
				dist *= TargetChoice.weigh(world, tactics, pairs, squad.def, other)
			if other.id == focus:
				dist *= captains.focus_pull * captains.focus_pull
		if other == current and not lost and not (weighted and other.routed):
			dist *= RETARGET_MARGIN_SQ  # the current enemy only loses to a clearly nearer one
		if dist < best_dist or (dist == best_dist and best != null and other.id < best.id):
			best = other
			best_dist = dist
	squad.target_squad_id = best.id if best != null else -1
	return best


## Anchors of the friendly shooters, mages and healers a holding line stands beside.
static func _guarded_allies(world: SimWorld, squad: SimSquad, out: Array[Vector2]) -> void:
	var near := world.db.rules.tactics.guard_reach
	var candidates: Array[SimSquad] = []
	# Keep the exact distance test below; the grid visits only nearby cells.
	world.squad_grid.query(squad.anchor, near + 1.0, candidates)
	for other in candidates:
		if other.team != squad.team or other == squad or other.routed:
			continue
		if TargetChoice.vulnerable(other) and other.anchor.distance_to(squad.anchor) <= near:
			out.append(other.anchor)


static func _threatens(enemy: SimSquad, guarded: Array[Vector2], reach_sq: float) -> bool:
	for point in guarded:
		if enemy.anchor.distance_squared_to(point) <= reach_sq:
			return true
	return false


static func _any_reloading(squad: SimSquad) -> bool:
	for member in squad.members:
		if member.cooldown_ticks > 0:
			return true
	return false


## A soldier striking or struck (a blow every 1.4 s leaves gaps in is_engaged()).
static func _any_fighting(squad: SimSquad) -> bool:
	for member in squad.members:
		if member.is_engaged() or member.state == SimUnit.State.ATTACKING:
			return true
	return false


static func _any_engaged(squad: SimSquad) -> bool:
	for member in squad.members:
		if member.is_engaged():
			return true
	return false
