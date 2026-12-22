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
const LIMIT_V1: String = "crown_reserve_cap_v1"


## Only new story defenses opt in. Restoring a saved battle replays the original arrivals.
static func configure(world: SimWorld, mission: String) -> void:
	var story := world.db.story
	if not world.siege_tuning or world.commander.raid or world.commander.endless:
		return
	if story == null or not story.nodes.has(mission) or story.is_assault(mission):
		return
	var act := DataConvert.to_int(story.nodes[mission].get("act"))
	if act >= 1 and act <= StoryCatalog.ACT_COUNT:
		world.siege.crown_reserves_left = world.db.rules.stratagems.crown_reserve_by_act[act - 1]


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
		if world.siege_tuning:
			reserve(world, director)
		else:
			rise(world, director)


static func roll(world: SimWorld) -> float:
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([world.rng_seed, "necronomicon", world.tick])
	return dice.randf()


## Current assaults reinforce the main section without raising the dead. Same event cadence.
static func reserve(world: SimWorld, director: AssaultDirector) -> int:
	if world.siege.crown_reserves_left == 0:
		return 0
	var wall := world.siege.fortress
	var lane := clampi(director.main_section, 0, wall.segments.size() - 1)
	var back := wall.face(wall.segments[lane], 1, REARGUARD)
	var squads := world.db.rules.stratagems.crown_reserve_squads
	var kinds: Array = squads.keys()
	kinds.sort()
	if director.endless and not _reserve_room(world, director, squads):
		return 0
	var count := 0
	var first: SimSquad
	for kind: String in kinds:
		var id := StringName(kind)
		if not world.db.has_unit(id):
			continue
		var def := world.db.get_unit(id)
		for index in squads[kind]:
			var position := (
				back
				+ Vector2(
					ROW_GAP if def.is_ranged() else 0.0,
					(index - (squads[kind] - 1) * 0.5) * FILE_GAP
				)
			)
			var squad := director.free_squad(world, id, lane, world.clamp_to_field(position))
			if squad != null:
				count += 1
				first = squad if first == null else first
	if count > 0:
		# One arrival, even if a custom roster could only field part of it.
		if world.siege.crown_reserves_left > 0:
			world.siege.crown_reserves_left -= 1
		AssaultDirector.announce(
			world,
			"Crown Reserve! %d squads reinforce the enemy. Their target: %s",
			[count, WallNames.at(world, lane)]
		)
		if world.talk != null:
			world.talk.note(first, &"reinforce")
	return count


static func _reserve_room(
	world: SimWorld, director: AssaultDirector, squads: Dictionary[String, int]
) -> bool:
	var needed := 0
	for kind in squads:
		var id := StringName(kind)
		if world.db.has_unit(id):
			needed += squads[kind] * world.db.get_unit(id).squad_size
	return world.alive_count(1) + needed <= director.rules.endless_unit_cap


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
			"Necronomicon! %d squads of the dead rise behind the enemy. Their target: %s",
			[index, WallNames.at(world, lane)]
		)
		if world.talk != null:
			world.talk.note(first, &"reinforce")
	return index
