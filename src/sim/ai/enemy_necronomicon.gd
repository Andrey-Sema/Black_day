class_name EnemyNecronomicon
extends RefCounted
## "Necronomicon" (0.16.0): an event of the attackers. Every
## stratagems.necronomicon_period_ticks of the assault they roll
## stratagems.necronomicon_chance (from the battle seed and the tick, apart from the combat
## dice); on success the squads of stratagems.necronomicon_squads (necromancers and the dead
## they lead) rise for free in the rearguard and march on the wall section with the most
## corpses of either side, where the necromancers find the most dead to raise.

## The rearguard: this far from the wall (px) before the usual march in from the field edge.
const REARGUARD: float = 760.0
const FILE_GAP: float = 100.0
const ROW_GAP: float = 80.0
const ROW: int = 3


static func update(world: SimWorld, director: AssaultDirector) -> void:
	var rules := world.db.rules.stratagems
	if world.tick == 0 or world.tick % rules.necronomicon_period_ticks != 0:
		return
	if world.siege == null or world.siege.phase != SiegeBattle.Phase.ASSAULT:
		return
	if director.raid or director.waves == 0:
		return
	if director.endless and world.alive_count(1) >= director.rules.endless_unit_cap:
		return
	if roll(world) < rules.necronomicon_chance:
		rise(world, director)


static func roll(world: SimWorld) -> float:
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([world.rng_seed, "necronomicon", world.tick])
	return dice.randf()


## The wall section with the most corpses before it or on it (the current wave's on a tie).
static func gravest(world: SimWorld, director: AssaultDirector) -> int:
	var wall := world.siege.fortress
	var counts: Array[int] = []
	counts.resize(wall.segments.size())
	for corpse in world.corpses:
		counts[wall.section_at(corpse.pos.y).index] += 1
	var best := clampi(director.main_section, 0, wall.segments.size() - 1)
	for index in counts.size():
		if counts[index] > counts[best]:
			best = index
	return best


## Raises the rearguard; returns the squads that came.
static func rise(world: SimWorld, director: AssaultDirector) -> int:
	var squads := world.db.rules.stratagems.necronomicon_squads
	var wall := world.siege.fortress
	var lane := gravest(world, director)
	var back := wall.face(wall.segments[lane], 1, REARGUARD)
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
				world, StringName(kind), lane, world.clamp_to_field(back + offset)
			)
			if squad != null:
				index += 1
				first = squad if first == null else first
	if index > 0:
		AssaultDirector.announce(
			world,
			"Necronomicon! %d squads of the dead rise behind the enemy, bound for section %d",
			[index, lane + 1]
		)
		if world.talk != null:
			world.talk.note(first, &"reinforce")
	return index
