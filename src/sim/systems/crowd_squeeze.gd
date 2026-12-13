class_name CrowdSqueeze
extends RefCounted
## Getting through a friendly crowd. Separation pushes a moving soldier off every body he
## touches, and a soldier standing in his rank never gives way: a squad whose way runs through
## another (a narrow courtyard lane, a line too long to walk round) had its soldiers pressed
## against it for good while the anchor, which no body stops, went on (playtest 0.26.0: medics
## stuck behind a pike column for a minute). A squad whose soldiers have stood far from their
## slots for JAM_TICKS, out of the fight and with no foe within CLEAR, squeezes through: its
## soldiers slip through the crowd as refugees do (Movement.slips) until the formation is back
## together. A foe coming near ends it at once: nobody walks through an enemy's line.

## How often a squad looks (ticks).
const CHECK_TICKS: int = 10
## A soldier this far from his slot (px) is held up; the squeeze ends once every soldier is
## this close to his again. The farthest soldier, not the average: one man stuck in a pike
## block barely moves a squad's mean (SquadAI.cohesion_error).
const JAMMED: float = SquadAI.COHESION_STOP
const GATHERED: float = 24.0
## Held up this long (ticks) before squeezing through.
const JAM_TICKS: int = SimWorld.TICK_RATE * 2
## No enemy squad's anchor within this (px) of the squad's.
const CLEAR: float = 260.0


static func update(world: SimWorld, squad: SimSquad) -> void:
	if (world.tick + squad.id) % CHECK_TICKS != 0:
		return
	if squad.def.flyer or squad.wall_section >= 0 or _foe_near(world, squad):
		squad.squeeze_ticks = 0
		squad.squeezing = false
	elif squad.squeezing:
		squad.squeezing = straggle(squad) >= GATHERED
	elif straggle(squad) < JAMMED:
		squad.squeeze_ticks = 0
	else:
		squad.squeeze_ticks += CHECK_TICKS
		squad.squeezing = squad.squeeze_ticks >= JAM_TICKS
	if squad.squeezing:
		squad.squeeze_ticks = 0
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
