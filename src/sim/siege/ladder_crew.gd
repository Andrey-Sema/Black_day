class_name LadderCrew
extends RefCounted
## Enemy ladders do not walk to the wall on their own: a squad of spearmen carries each one.
## The ladder rides on the crew's shoulders (it cannot be hit, only its bearers), the crew is
## harder to bring down while carrying (siege.json bearer_armor, bearer_health_percent), sets
## the ladder down at the wall and climbs it first. The ladder falls when the crew is dead.

## Ladders are carried by a squad of this unit (4 spearmen).
const UNIT: StringName = &"spearman"
## A crew this close to its landing spot sets the ladder down (px).
const LANDING: float = 26.0
## A bearer this close to the ladder has it on his shoulder (px). With fewer than half the crew
## there it waits: a ladder used to float on alone while its crew fought behind (24.12.2026).
const GRIP: float = 60.0


## Spawns the squad that carries [param ladder] to the wall; null if the unit is missing.
static func attach(world: SimWorld, ladder: SiegeMachine) -> SimSquad:
	var wall := world.siege.fortress
	var facing := -wall.outward(wall.segment(ladder.target_section))
	var crew := world.spawn_squad(UNIT, 1, ladder.pos, facing)
	if crew == null:
		return null
	crew.carried_engine = ladder.id
	crew.assault_lane = ladder.target_section
	ladder.bearers = crew.id
	ladder.pos = crew.anchor
	world.siege.engine_revision += 1
	return crew


## Damage [param amount] to a soldier carrying a ladder: bearer_armor points of flat armor,
## then bearer_health_percent more health (dealt as less damage, so hp stays within max_hp).
static func damage(catalog: SiegeCatalog, amount: int) -> int:
	var armored := maxi(1, amount - roundi(catalog.number("bearer_armor")))
	var health := 100.0 + catalog.number("bearer_health_percent")
	return maxi(1, roundi(armored * 100.0 / health))


## Ladder side, each tick (SiegeWarfare): falls once the crew is wiped out, rides with the
## crew until it reaches the wall, then is set down (WORK, then ACCESS as for any ladder).
## True when the ordinary engine lifecycle should go on this tick.
static func update(
	world: SimWorld, siege: SiegeBattle, ladder: SiegeMachine, section: SiegeSegment
) -> bool:
	var crew := world.get_squad(ladder.bearers)
	if crew == null or not crew.is_alive():
		ladder.destroy()
		siege.message("Ladder crew cut down: %s", [WallNames.of(siege.fortress, section.index)])
		return false
	if ladder.state != SiegeMachine.State.APPROACH:
		return true
	if section.hp == 0:
		crew.carried_engine = -1
		return true  # nothing left to climb: the lifecycle spends the ladder
	ladder.pos = crew.anchor
	var landing := siege.fortress.face(section, 1, ladder.profile.reach)
	if crew.anchor.distance_to(landing) <= LANDING:
		ladder.pos = landing
		ladder.ready_at = world.tick + ladder.profile.period
		ladder.state = SiegeMachine.State.WORK
		crew.carried_engine = -1
	return false


## Whether at least half of the crew has the ladder on its shoulders.
static func lifted(squad: SimSquad) -> bool:
	var near := 0
	for bearer in squad.members:
		near += int(bearer.pos.distance_to(squad.anchor) <= GRIP)
	return near * 2 >= squad.members.size()


## Crew side, before the squad decides (SiegeOrders.prepare): walks the ladder to its
## landing spot. False when the crew no longer carries it (it then acts as any attacker).
static func walk(world: SimWorld, squad: SimSquad) -> bool:
	var siege := world.siege
	var ladder := siege.get_machine(squad.carried_engine)
	if ladder == null or not ladder.carried():
		squad.carried_engine = -1
		return false
	if squad.routed:
		return false  # a fleeing crew drags its ladder back with it
	var wall := siege.fortress
	var section := wall.segment(ladder.target_section)
	var landing := wall.face(section, 1, ladder.profile.reach)
	squad.facing = -wall.outward(section)
	if not lifted(squad):
		return true
	SquadAI.move_for_siege(world, squad, landing, 4.0)
	return true
