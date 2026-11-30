class_name Flanking
extends RefCounted
## Going round the line. A soldier of a squad in melee who cannot get at the enemy (his own
## front rank, or a friendly squad, stands between) used to wait behind it for as long as the
## fight lasted. Held up for BLOCKED_TICKS, he now walks round: sideways, on the side of his
## foe he already stands on, until he is clear of the line, then at the foe; at most LEASH
## from his slot and for FLANK_TICKS. Then he goes back to his slot and waits COOLDOWN_TICKS
## before he tries again. Soldiers of a squad ordered to hold ground, bracing, on the wall or
## retreating never go round, nor do shooters. (A squad in a fight stands in HOLD or ENGAGE
## mode: both may go round.)

const BLOCKED_TICKS: int = 24
const FLANK_TICKS: int = 100
const COOLDOWN_TICKS: int = 40
## How far from his slot a soldier going round may get (UnitAI.LEASH otherwise).
const LEASH: float = 170.0
## Gap within which a rear soldier of a squad in melee looks for a foe (on the staggered
## retarget only: the usual search covers UnitAI.LEASH).
const SEARCH: float = 150.0
## While held up he steps this far sideways for every step forward.
const SIDESTEP: float = 3.0


## Whether [param unit] of [param squad] may go round the line at all.
static func allowed(unit: SimUnit, squad: SimSquad) -> bool:
	return (
		(squad.mode == SimSquad.Mode.ENGAGE or squad.mode == SimSquad.Mode.HOLD)
		and squad.stance != SimSquad.Stance.HOLD_GROUND
		and squad.wall_section < 0
		and squad.order != SimSquad.Order.RETREAT
		and not unit.def.is_ranged()
	)


static func active(world: SimWorld, unit: SimUnit) -> bool:
	return unit.flank_until > world.tick


## Counts the ticks [param unit] spends held up short of [param target] and starts going
## round after BLOCKED_TICKS. Call once a tick for a soldier stepping towards a foe.
static func track(world: SimWorld, unit: SimUnit, squad: SimSquad, target: SimUnit) -> void:
	if active(world, unit) or not allowed(unit, squad):
		unit.blocked_ticks = 0
		return
	if world.tick < unit.flank_until + COOLDOWN_TICKS:
		return
	# A window of BLOCKED_TICKS: closing in by a body radius in it starts a new one. Jostled
	# soldiers lurch forward and are shoved back every tick, so the tick's own motion says
	# nothing; the ground gained over the window does.
	var gap := unit.pos.distance_to(target.pos)
	if unit.blocked_ticks == 0 or gap < unit.blocked_gap - unit.def.radius:
		unit.blocked_ticks = 0
		unit.blocked_gap = gap
	unit.blocked_ticks += 1
	if unit.blocked_ticks < BLOCKED_TICKS:
		return
	unit.blocked_ticks = 0
	unit.flank_until = world.tick + FLANK_TICKS
	unit.flank_side = side(unit, squad, target)


## Getting nowhere: closing in at less than a quarter of his pace (standing, jostled on the
## spot, or shoved back by the bodies in front).
static func held_up(unit: SimUnit, toward: Vector2) -> bool:
	var length := toward.length()
	if length < 0.01:
		return false
	return unit.velocity.dot(toward / length) < unit.def.speed * Movement.STILL_THRESHOLD


## The side to go round on (1 or -1 along the squad's left-to-right axis): the side of his
## foe he already stands on (the short way, not through the fight), or, with the foe dead
## ahead, the side of the squad he stands on.
static func side(unit: SimUnit, squad: SimSquad, target: SimUnit) -> int:
	var across := Vector2(-squad.facing.y, squad.facing.x)
	var lean := (unit.pos - target.pos).dot(across)
	if absf(lean) < unit.def.radius:
		lean = (unit.pos - squad.anchor).dot(across)
	if absf(lean) < 0.01:
		return 1 if unit.id % 2 == 0 else -1
	return 1 if lean > 0.0 else -1


## Where a soldier going round steps next, given the point [param wanted] he would step to.
## First sideways (with a little ground forward) until he stands off his foe's side, clear of
## the line in front of him; from there straight at the foe.
static func waypoint(unit: SimUnit, squad: SimSquad, target: SimUnit, wanted: Vector2) -> Vector2:
	var across := Vector2(-squad.facing.y, squad.facing.x) * float(unit.flank_side)
	var off_side := (unit.pos - target.pos).dot(across)
	if off_side >= clearance(unit, target):
		return wanted
	var ahead := (target.pos - unit.pos).normalized()
	return unit.pos + (across * SIDESTEP + ahead).normalized() * unit.def.radius * 2.0


## How far off his foe's side a soldier going round turns in (px): about two bodies.
static func clearance(unit: SimUnit, target: SimUnit) -> float:
	return unit.def.radius * 2.5 + target.def.radius
