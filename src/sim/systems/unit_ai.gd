class_name UnitAI
extends RefCounted
## Behaviour of one soldier inside a squad: keep the slot, fight what is in reach.

const LEASH: float = 50.0  ## how far a melee soldier may leave his slot to strike
const RETARGET_PERIOD: int = 10
const SABOTEUR_TARGET_BONUS: float = 45.0
const BACKUP_REACH: float = 22.0  ## shooters draw the backup weapon below this gap
const BACKUP_INTERVAL_TICKS: int = SimWorld.TICK_RATE
## Soldiers behind their slot jog faster, in proportion to the gap: up to CATCH_UP_SPEED
## times the squad's pace once they are CATCH_UP_GAP body radii behind. A fixed 1.2 above one
## radius switched the pace on and off as soldiers crossed it, a visible surge in every march.
const CATCH_UP_SPEED: float = 1.25
const CATCH_UP_GAP: float = 3.0
## A soldier of a standing squad this close to his slot (in body radii) stays put: stepping
## back in after every nudge from a neighbour made standing ranks shimmer.
const SLOT_REST: float = 0.35
## Within this many radii of the slot of a standing squad, a soldier who has settled, or whom
## a neighbour pushes away from the slot, stays where he is instead of walking back into the
## neighbour (an endless in-and-out otherwise, the shimmer of a packed crowd). Below half the
## file spacing (2.4 radii), so ranks still close up when a slot moves after losses.
const SLOT_YIELD: float = 1.2
## A soldier already trading blows keeps striking while a shove moves his foe this far (px)
## past his reach: stepping in after every push and being shoved back out made him shuffle.
const STICKY_REACH: float = 6.0


static func update(
	world: SimWorld, unit: SimUnit, squad: SimSquad, query: Array[SimUnit], marching: bool
) -> void:
	if not unit.is_alive():
		return
	if unit.cooldown_ticks > 0:
		unit.cooldown_ticks -= 1
	if unit.engaged_ticks > 0:
		unit.engaged_ticks -= 1
	if world.morale != null and (squad.routed or unit.withdrawing):
		world.morale.move_fugitive(world, unit, squad)
		return
	var slot := squad.slot_position(unit.slot_index)
	if marching:
		if unit.engaged_ticks > 0 and not disengaging(squad) and _strike_back(world, unit, query):
			return
		unit.state = SimUnit.State.MOVING
		_go_to_slot(world, unit, squad, slot)
		return
	var in_contact := squad.mode == SimSquad.Mode.ENGAGE or squad.mode == SimSquad.Mode.BRACE
	var urgent := (
		(in_contact or squad.stance == SimSquad.Stance.HOLD_GROUND) and not unit.def.is_ranged()
	)
	var target := _target(world, unit, squad, query, urgent)
	if unit.def.is_ranged():
		_shooter(world, unit, squad, target, slot)
	else:
		_melee(world, unit, squad, target, slot)


## Whether the marching soldiers of [param squad] keep going when struck instead of striking
## back: a retreat, and a hero (champion) on a move order, who leaves the fight he is ordered out
## of (playtest 0.26.0: a hero ringed by foes never left on a move order).
static func disengaging(squad: SimSquad) -> bool:
	if squad.order == SimSquad.Order.RETREAT or squad.mode == SimSquad.Mode.RETREAT:
		return true
	return squad.def.champion and squad.order == SimSquad.Order.MOVE


## Standing in place with nothing to do: idle or braced, not falling back wounded.
static func at_rest(unit: SimUnit) -> bool:
	return (
		(unit.state == SimUnit.State.IDLE or unit.state == SimUnit.State.BRACING)
		and not unit.withdrawing
	)


static func _melee(
	world: SimWorld, unit: SimUnit, squad: SimSquad, target: SimUnit, slot: Vector2
) -> void:
	if target != null and Combat.melee_possible(world, unit, target):
		var gap := CombatRules.gap_between(unit.pos, unit.def.radius, target.pos, target.def.radius)
		var reach := unit.def.attack_range
		if unit.state == SimUnit.State.ATTACKING:
			reach += STICKY_REACH
		if gap <= reach:
			unit.state = SimUnit.State.ATTACKING
			unit.blocked_ticks = 0
			if unit.cooldown_ticks == 0:
				Combat.melee_attack(world, unit, target)
				unit.cooldown_ticks = BossTactics.attack_interval(world, unit, squad)
			return
		var waits_for_horse := unit.def.can_brace() and target.def.has_tag(&"cavalry")
		if (
			squad.mode != SimSquad.Mode.BRACE
			and not waits_for_horse
			and (squad.stance != SimSquad.Stance.HOLD_GROUND or squad.order != SimSquad.Order.NONE)
		):
			# Step towards the enemy, but never further than LEASH from the slot (further when
			# going round the line: Flanking).
			var stop := unit.def.radius + target.def.radius + unit.def.attack_range * 0.9
			var wanted := target.pos - (target.pos - unit.pos).normalized() * stop
			var leash := LEASH
			if Flanking.active(world, unit) and Flanking.allowed(unit, squad):
				wanted = Flanking.waypoint(unit, squad, target, wanted)
				leash = Flanking.LEASH
			var from_slot := wanted - slot
			if from_slot.length() > leash:
				wanted = slot + from_slot.normalized() * leash
			Flanking.track(world, unit, squad, target)
			var reached := Movement.move_towards(world, unit, wanted, 0.5, squad.pace())
			unit.state = SimUnit.State.IDLE if reached else SimUnit.State.MOVING
			return
	if world.siege != null and not world.siege.works.is_empty():
		if world.siege.works.strike(world, unit, squad):
			return
	if WallAssault.strike(world, unit, squad, slot):  # nobody to fight: hack at the wall
		return
	var arrived := _go_to_slot(world, unit, squad, slot)
	if squad.mode == SimSquad.Mode.BRACE and arrived:
		unit.state = SimUnit.State.BRACING
	else:
		unit.state = SimUnit.State.IDLE if arrived else SimUnit.State.MOVING


static func _shooter(
	world: SimWorld, unit: SimUnit, squad: SimSquad, target: SimUnit, slot: Vector2
) -> void:
	if target != null:
		var gap := CombatRules.gap_between(unit.pos, unit.def.radius, target.pos, target.def.radius)
		if gap <= BACKUP_REACH and Combat.melee_possible(world, unit, target):
			unit.state = SimUnit.State.ATTACKING
			if unit.cooldown_ticks == 0:
				Combat.backup_attack(world, unit, target)
				unit.cooldown_ticks = BACKUP_INTERVAL_TICKS
			return
		var in_formation := unit.pos.distance_to(slot) < squad.spacing()
		if gap <= squad.attack_range() and in_formation and Combat.shot_clear(world, unit, target):
			unit.state = SimUnit.State.ATTACKING
			if unit.cooldown_ticks == 0 and squad.fire_mode == SimSquad.FireMode.AT_WILL:
				Combat.fire(world, unit, target)
				unit.cooldown_ticks = BossTactics.attack_interval(world, unit, squad)
			_go_to_slot(world, unit, squad, slot)
			return
	var arrived := _go_to_slot(world, unit, squad, slot)
	if arrived and WallAssault.strike(world, unit, squad, slot):  # nobody in range: shoot the wall
		return
	unit.state = SimUnit.State.IDLE if arrived else SimUnit.State.MOVING


static func _go_to_slot(world: SimWorld, unit: SimUnit, squad: SimSquad, slot: Vector2) -> bool:
	var gap := unit.pos.distance_to(slot)
	var radius := unit.def.radius
	if squad.anchor == squad.prev_anchor:
		if gap <= radius * SLOT_REST:
			return true
		if gap <= radius * SLOT_YIELD:
			var settled := unit.still_ticks >= Movement.SETTLED_TICKS
			if settled or unit.shoved.dot(slot - unit.pos) < 0.0:
				return true
	var catch_up := 1.0 + (CATCH_UP_SPEED - 1.0) * minf(gap / (radius * CATCH_UP_GAP), 1.0)
	return Movement.move_towards(world, unit, slot, 0.0, squad.pace() * catch_up)


## A soldier on the march (or busy with a siege task) who is trading blows hits back at
## the nearest enemy in reach instead of walking on while he is cut down. True when he did.
static func _strike_back(world: SimWorld, unit: SimUnit, query: Array[SimUnit]) -> bool:
	var reach := BACKUP_REACH if unit.def.is_ranged() else unit.def.attack_range
	var foe := _nearest_in_grid(world, unit, reach + STICKY_REACH, query)
	if foe == null:
		return false
	unit.state = SimUnit.State.ATTACKING
	unit.target_id = foe.id
	if unit.cooldown_ticks == 0:
		if unit.def.is_ranged():
			Combat.backup_attack(world, unit, foe)
			unit.cooldown_ticks = BACKUP_INTERVAL_TICKS
		else:
			Combat.melee_attack(world, unit, foe)
			unit.cooldown_ticks = unit.def.attack_interval_ticks
	return true


## Nearest enemy within reach. Re-evaluated on a staggered schedule, when the target dies, or
## every tick while the soldier has no target but his squad is in contact ([param urgent]).
static func _target(
	world: SimWorld, unit: SimUnit, squad: SimSquad, query: Array[SimUnit], urgent: bool
) -> SimUnit:
	var current := world.get_unit(unit.target_id)
	if squad.order == SimSquad.Order.ATTACK:
		var firing := world if unit.def.is_ranged() and world.army_balance else null
		if (
			current != null
			and current.is_alive()
			and current.squad_id == squad.order_target_id
			and (firing == null or Combat.shot_clear(firing, unit, current))
		):
			return current
		var focus := _nearest_in_squad(unit, world.get_squad(squad.order_target_id), INF, firing)
		unit.target_id = focus.id if focus != null else -1
		return focus
	var lost := unit.target_id != -1 and (current == null or not current.is_alive())
	var idle_in_contact := urgent and current == null
	var scheduled := (world.tick + unit.retarget_phase) % RETARGET_PERIOD == 0
	if not lost and not idle_in_contact and not scheduled:
		return current
	var best: SimUnit = null
	if unit.def.is_ranged():
		best = _nearest_in_squad(
			unit, world.get_squad(squad.target_squad_id), squad.attack_range(), world
		)
		if best == null or _gap(unit, best) > BACKUP_REACH:
			var close := _nearest_in_grid(world, unit, BACKUP_REACH + unit.def.radius, query)
			if close != null:
				best = close
	else:
		var reach := unit.def.attack_range + unit.def.radius + world.max_radius
		if squad.stance != SimSquad.Stance.HOLD_GROUND:
			reach += LEASH
		var going_round := Flanking.active(world, unit)
		if Flanking.allowed(unit, squad) and (scheduled or going_round):
			reach = maxf(reach, Flanking.SEARCH + (Flanking.LEASH if going_round else 0.0))
		best = _nearest_in_grid(world, unit, reach, query)
	unit.target_id = best.id if best != null else -1
	return best


## Shooters aim at the squad their own squad engages: no wide grid search needed.
static func _nearest_in_squad(
	unit: SimUnit, enemy: SimSquad, reach: float, firing: SimWorld = null
) -> SimUnit:
	if enemy == null:
		return null
	var best: SimUnit = null
	var best_gap := reach
	for other in enemy.members:
		if not other.is_alive():
			continue
		var gap := _gap(unit, other)
		if gap <= best_gap and (best == null or gap < best_gap or other.id < best.id):
			if firing != null and not Combat.shot_clear(firing, unit, other):
				continue
			best = other
			best_gap = gap
	return best


static func _nearest_in_grid(
	world: SimWorld, unit: SimUnit, reach: float, query: Array[SimUnit]
) -> SimUnit:
	var mirror := world.grid.target_mirror
	if mirror != null and mirror.searches:
		var chosen := mirror.find(world, unit, reach)
		if chosen != TargetMirror.FALLBACK:
			var target := world.get_unit(chosen) if chosen >= 0 else null
			if not TargetMirror.verify:
				return target
			var reference := _nearest_in_grid_reference(world, unit, reach, query)
			if target != reference:
				world.report("Native target mismatch for unit %d" % unit.id)
			return reference
	return _nearest_in_grid_reference(world, unit, reach, query)


static func _nearest_in_grid_reference(
	world: SimWorld, unit: SimUnit, reach: float, query: Array[SimUnit]
) -> SimUnit:
	# [param reach] is a gap between bodies, so a centre can lie up to both radii further.
	# Querying the bare reach missed such enemies whenever they stood in a cell just outside
	# it (the pick then depended on where the grid lines fell).
	var centres := reach + unit.def.radius + world.max_body_radius
	query.clear()
	world.grid.query_opponents(unit.pos, centres, unit.team, query)
	var best: SimUnit = null
	var best_gap := INF
	# Cheap squared-distance cut first. It is padded by a pixel, so the exact gap test below
	# still decides every borderline case. Cell scans return many friends and far bodies.
	var position := unit.pos
	var radius := unit.def.radius
	var team := unit.team
	var cut_sq := (centres + 1.0) * (centres + 1.0)
	# Once we have a winner, even the widest body and the saboteur bonus cannot
	# beat it beyond this bound. Keep the padded exact-gap test for ties.
	var best_padding := radius + world.max_body_radius + 1.0
	if world.morale != null:
		best_padding += SABOTEUR_TARGET_BONUS
	for other in query:
		if other.team == team:
			continue
		var distance := position.distance_squared_to(other.pos)
		if distance > cut_sq:
			continue
		if not other.is_alive():
			continue
		var gap := sqrt(distance) - radius - other.def.radius
		if gap > reach:
			continue
		if world.morale != null and other.def.has_tag(&"saboteur"):
			gap -= SABOTEUR_TARGET_BONUS
		if gap > best_gap or (gap == best_gap and best != null and other.id >= best.id):
			continue
		# Check the wall only when this candidate could win.
		if world.siege != null and not world.siege.melee_possible(unit, other):
			continue
		best = other
		best_gap = gap
		var bound := maxf(0.0, best_gap + best_padding)
		cut_sq = minf(cut_sq, bound * bound)
	return best


static func _gap(a: SimUnit, b: SimUnit) -> float:
	return CombatRules.gap_between(a.pos, a.def.radius, b.pos, b.def.radius)


## Fire as a single post-update action after every surviving member has reloaded.
static func fire_volley(world: SimWorld, squad: SimSquad) -> void:
	if squad.marching_without_combat():
		return
	var enemy := world.get_squad(squad.target_squad_id)
	if enemy == null:
		return
	for member in squad.members:
		if member.is_alive() and not member.withdrawing and member.cooldown_ticks > 0:
			return
	var targets: Array[SimUnit] = []
	var shooters: Array[SimUnit] = []
	for member in squad.members:
		if not member.is_alive() or member.withdrawing:
			continue
		var target := _nearest_in_squad(member, enemy, squad.attack_range(), world)
		if (
			target == null
			or (
				_gap(member, target) <= BACKUP_REACH
				and Combat.melee_possible(world, member, target)
			)
		):
			return
		if member.pos.distance_to(squad.slot_position(member.slot_index)) >= squad.spacing():
			return
		shooters.append(member)
		targets.append(target)
	var fired := 0
	for index in shooters.size():
		var shooter := shooters[index]
		if Combat.fire(world, shooter, targets[index]):
			fired += 1
		shooter.cooldown_ticks = BossTactics.attack_interval(world, shooter, squad)
	# A volley is slower than fire at will; the crash of it is what shakes the enemy.
	var rules := world.db.rules.combat
	if fired >= 2 and world.morale != null and enemy.shock < rules.volley_shock_cap:
		enemy.shock = mini(rules.volley_shock_cap, enemy.shock + rules.volley_shock)
