class_name CrowdSqueeze
extends RefCounted
## Getting through a friendly crowd. Separation pushes a moving soldier off every body he
## touches, and a soldier standing in his rank never gives way: a squad whose way runs through
## another (a narrow courtyard lane, a line too long to walk round) had its soldiers pressed
## against it for good while the anchor, which no body stops, went on (playtest 0.26.0: medics
## stuck behind a pike column for a minute). A squad with a soldier held up by his own side
## for JAM_TICKS, out of the fight and with no foe within CLEAR, squeezes through: its
## soldiers slip through the crowd as refugees do (Movement.slips) until the formation is back
## together, for SQUEEZE_TICKS at most, then not again for REST_TICKS.
## Held up by his own side: far from his slot, shoved back from it (a wall, a shut gate or
## water stop a soldier without shoving him), and his slot on his own side of the wall. A crowd
## pressed against a gate stays a crowd. A foe coming near ends the squeeze at once. Only the
## player's squads squeeze (as AlliedWalkaround): the attackers' press at a ladder or a gate is
## meant to be a press.

## How often a squad looks (ticks).
const CHECK_TICKS: int = 10
## A soldier this far from his slot (px) may be held up; the squeeze ends once every soldier
## is this close to his again. The farthest soldier counts, not the average: one man stuck in
## a pike block barely moves a squad's mean (SquadAI.cohesion_error).
const JAMMED: float = SquadAI.COHESION_STOP
const GATHERED: float = 24.0
## Held up this long (ticks, counted at the checks) before squeezing through.
const JAM_TICKS: int = SimWorld.TICK_RATE * 2
## Longest squeeze, and the rest after one (ticks): enough to pass a column, never a squad
## that walks through its own side for good.
const SQUEEZE_TICKS: int = SimWorld.TICK_RATE * 7  # 4 s before the slow march of 0.41.0
const REST_TICKS: int = SimWorld.TICK_RATE * 6
## No enemy squad's anchor within this (px) of the squad's.
const CLEAR: float = 260.0


static func update(world: SimWorld, squad: SimSquad) -> void:
	if (world.tick + squad.id) % CHECK_TICKS != 0:
		return
	if (
		squad.team != int(world.attacker_controlled)
		or squad.def.flyer
		or squad.wall_section >= 0
		or _foe_near(world, squad)
	):
		_end(world, squad, false)
	elif squad.squeezing:
		if world.tick >= squad.squeeze_rest - REST_TICKS:
			_end(world, squad, true)  # out of time
		elif straggle(squad) < GATHERED:
			_end(world, squad, true)
	elif world.tick < squad.squeeze_rest or not held_up(world, squad):
		squad.squeeze_ticks = 0
	else:
		squad.squeeze_ticks += CHECK_TICKS
		if squad.squeeze_ticks >= JAM_TICKS:
			squad.squeezing = true
			squad.squeeze_ticks = 0
			squad.squeeze_rest = world.tick + SQUEEZE_TICKS + REST_TICKS
	# Every check, not only on a change: a soldier who joined or left the squad follows it.
	for member in squad.members:
		member.squeezing = squad.squeezing


## How far the farthest soldier of [param squad] stands from his slot (the wounded walking
## back to the medics aside).
static func straggle(squad: SimSquad) -> float:
	var worst := 0.0
	for member in squad.members:
		if not member.withdrawing:
			var gap := member.pos.distance_squared_to(squad.slot_position(member.slot_index))
			worst = maxf(worst, gap)
	return sqrt(worst)


## Whether a soldier of [param squad] stands JAMMED from his slot, shoved back from it by the
## bodies about him, with his slot on his side of the wall or himself in an open gateway (two
## men shoulder to shoulder in the arch hold each other there for good).
static func held_up(world: SimWorld, squad: SimSquad) -> bool:
	var wall := world.siege.fortress if world.siege != null else null
	for member in squad.members:
		if member.withdrawing or not member.is_alive():
			continue
		var slot := squad.slot_position(member.slot_index)
		var toward := slot - member.pos
		if toward.length_squared() < JAMMED * JAMMED:
			continue
		if wall != null and wall.side(member.pos) != wall.side(slot):
			# In a gateway the neighbour shoves him sideways, not back.
			if member.shoved.length_squared() > 0.25 and _in_gateway(wall, member):
				return true
		elif member.shoved.dot(toward) < 0.0:
			return true
	return false


static func _in_gateway(wall: SiegeFortress, member: SimUnit) -> bool:
	var radius := member.def.radius
	for section in wall.segments:
		if not section.passable():
			continue
		var band := wall.passage_band(section)
		if band.y - band.x <= radius * 2.0 or member.pos.y < band.x or member.pos.y > band.y:
			continue
		if absf(member.pos.x - wall.center(section).x) <= wall.half_width + radius * 4.0:
			return true
	return false


static func _end(world: SimWorld, squad: SimSquad, rest: bool) -> void:
	squad.squeeze_ticks = 0
	if squad.squeezing and not rest:
		squad.squeeze_rest = world.tick
	squad.squeezing = false


static func _foe_near(world: SimWorld, squad: SimSquad) -> bool:
	if SquadAI.any_engaged(squad):
		return true
	var nearby: Array[SimSquad] = []
	world.squad_grid.query(squad.anchor, CLEAR, nearby)
	for other in nearby:
		if other.team != squad.team and other.is_alive() and not other.routed:
			if other.anchor.distance_squared_to(squad.anchor) <= CLEAR * CLEAR:
				return true
	return false
