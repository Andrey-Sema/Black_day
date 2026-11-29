class_name EnemyMercenaries
extends RefCounted
## "Sulkhan's mercenaries!" (0.16.0): an event of the attackers. Every
## stratagems.mercenary_period_ticks of the assault they roll stratagems.mercenary_chance (from
## the battle seed and the tick, apart from the combat dice); on success the squads of
## stratagems.mercenary_squads join them for free where their waves enter the field and march
## on the section of the current wave.

## Mercenary squads stand in rows of this many, this far apart (px).
const ROW: int = 4
const FILE_GAP: float = 110.0
const ROW_GAP: float = 80.0
const DISTANCE: float = 260.0


static func update(world: SimWorld, director: AssaultDirector) -> void:
	var rules := world.db.rules.stratagems
	if world.tick == 0 or world.tick % rules.mercenary_period_ticks != 0:
		return
	if world.siege == null or world.siege.phase != SiegeBattle.Phase.ASSAULT:
		return
	if director.raid or director.waves == 0:
		return
	if director.endless and world.alive_count(1) >= director.rules.endless_unit_cap:
		return
	if roll(world) < rules.mercenary_chance:
		arrive(world, director)


## The attackers' die for the mercenaries at this tick, in 0..1.
static func roll(world: SimWorld) -> float:
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([world.rng_seed, "mercenaries", world.tick])
	return dice.randf()


## Brings the mercenaries in; returns the squads that came.
static func arrive(world: SimWorld, director: AssaultDirector) -> int:
	var squads := world.db.rules.stratagems.mercenary_squads
	var wall := world.siege.fortress
	var lane := clampi(director.main_section, 0, wall.segments.size() - 1)
	var front := wall.face(wall.segments[lane], 1, DISTANCE)
	var kinds: Array = squads.keys()
	kinds.sort()
	var index := 0
	var first: SimSquad
	for kind: String in kinds:
		if not world.db.has_unit(StringName(kind)):
			continue
		for n in squads[kind]:
			var offset := Vector2(
				(index / ROW) * ROW_GAP, ((index % ROW) - (ROW - 1) * 0.5) * FILE_GAP
			)
			var squad := director.free_squad(
				world, StringName(kind), lane, world.clamp_to_field(front + offset)
			)
			if squad != null:
				index += 1
				first = squad if first == null else first
	if index > 0:
		AssaultDirector.announce(world, "Sulkhan's mercenaries! %d squads join the enemy", [index])
		if world.talk != null:
			world.talk.note(first, &"reinforce")
	return index
