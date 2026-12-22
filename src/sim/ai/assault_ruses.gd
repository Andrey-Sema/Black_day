class_name AssaultRuses
extends RefCounted
## Ruses of the assault commander (0.16.0). With stratagems.ruse_chance_percent (per
## difficulty, rolled per wave from the battle seed apart from the combat dice) a wave tries
## one of:
## - WHEEL: the wave forms up and marches on a decoy section (the one the commander announces)
##   and, once its head is stratagems.ruse_turn_distance from the wall, the whole formation
##   wheels onto the real target with its ladders and rams;
## - SPLIT: the wave marches as one column and at that distance every other squad (and every
##   other ladder or ram) turns off to the next weakest section;
## - RESERVE: stratagems.ruse_reserve_percent of the wave's gold is held back and sent
##   stratagems.ruse_reserve_ticks later to whatever section is weakest by then (the one the
##   defenders stripped to meet the wave).
## Engines that hunt towers (EngineAim) never turn: they keep their aim.

enum Kind { NONE, WHEEL, SPLIT, RESERVE }

## English names for the log.
const NAMES: Array[String] = ["none", "wheel", "split", "hidden reserve"]
## Reserve squads stand this far from the wall when they enter, three abreast, rows and
## files this far apart.
const RESERVE_DISTANCE: float = 300.0
const RESERVE_ROW: float = 80.0
const RESERVE_FILE: float = 110.0
## Most squads a hidden reserve hires.
const RESERVE_SQUADS: int = 12

var kind: Kind = Kind.NONE
## The section the turning squads leave and the one they take.
var origin: int = -1
var target: int = -1
var turned: bool = true
var squads: PackedInt32Array = []
var machines: PackedInt32Array = []
var reserve_gold: int = 0
var reserve_at: int = 0
var reserve_kinds: Array[StringName] = []
## Ruses tried in this battle, by kind (for the log and the tests).
var tried: Dictionary[Kind, int] = {}


## Rolls this wave's ruse before it is built: a wheel sends the wave at a decoy section
## (changes director.main_section), a reserve keeps gold back. Returns the wave's gold limit.
func prepare(world: SimWorld, director: AssaultDirector, limit: int) -> int:
	kind = Kind.NONE
	turned = true
	squads.clear()
	machines.clear()
	if director.raid:
		return limit
	var rules := world.db.rules.stratagems
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([world.rng_seed, "ruse", director.waves, director.difficulty])
	var level := clampi(director.difficulty, 0, rules.ruse_chance_percent.size() - 1)
	if dice.randi_range(0, 99) >= rules.ruse_chance_percent[level]:
		return limit
	var choice := [Kind.WHEEL, Kind.SPLIT, Kind.RESERVE][dice.randi_range(0, 2)] as Kind
	if choice == Kind.RESERVE:
		kind = choice
		reserve_gold = (limit - director.spent) * rules.ruse_reserve_percent / 100
		reserve_at = world.tick + rules.ruse_reserve_ticks
		return limit - reserve_gold
	# A wheel is a single group showing a decoy approach before turning. It must
	# not make the heavy equipment cross an entire second front. A simultaneous
	# split, in contrast, really needs distinct frontage.
	var other := (
		director.weakest(world, director.main_section)
		if choice == Kind.WHEEL
		else director.alternate_front(world)
	)
	if other < 0:
		return limit
	kind = choice
	turned = false
	if kind == Kind.WHEEL:
		target = director.main_section
		director.main_section = other
	else:
		target = other
	origin = director.main_section
	return limit


## Remembers the squads and engines of the wave just built (those after the given counts).
func launch(
	world: SimWorld, squads_from: int, machines_from: int, kinds: Array[StringName]
) -> void:
	if kind == Kind.NONE:
		return
	tried[kind] = tried.get(kind, 0) + 1
	reserve_kinds = kinds
	for index in range(squads_from, world.squads.size()):
		var squad := world.squads[index]
		if squad.team == 1:
			squads.append(squad.id)
	for index in range(machines_from, world.siege.machines.size()):
		var engine := world.siege.machines[index]
		if not EngineAim.shoots(engine):
			machines.append(engine.id)
	world.report("Commander: ruse " + NAMES[kind])


func update(world: SimWorld, director: AssaultDirector) -> void:
	if not turned:
		var distance := _head_distance(world)
		# A slower formation must commit before the next wave replaces its ruse, even if
		# its head has not reached the usual landmark. The wave timetable stays fixed.
		var last_tick := (
			world.siege_tuning and director.has_pending() and world.tick + 1 >= director.next_wave
		)
		if (
			distance <= world.db.rules.stratagems.ruse_turn_distance
			or (last_tick and distance < INF)
		):
			_turn(world)
	if reserve_gold > 0 and world.tick >= reserve_at:
		_release(world, director)


func checksum() -> int:
	return hash([kind, origin, target, turned, squads, machines, reserve_gold, reserve_at])


## How far the nearest marching squad of the wave is from the wall (INF when none is left).
func _head_distance(world: SimWorld) -> float:
	var wall := world.siege.fortress
	var nearest := INF
	for id in squads:
		var squad := world.get_squad(id)
		if squad != null and squad.is_alive() and not squad.routed and not squad.def.flyer:
			nearest = minf(nearest, squad.anchor.x - wall.x)
	if nearest == INF:
		turned = true
	return nearest


func _turn(world: SimWorld) -> void:
	turned = true
	var wall := world.siege.fortress
	var count := 0
	for id in squads:
		var squad := world.get_squad(id)
		if squad == null or not squad.is_alive() or squad.routed or squad.wall_section >= 0:
			continue
		if squad.assault_lane != origin:
			continue  # a second front or a flank of its own keeps its way
		count += 1
		if kind == Kind.SPLIT and count % 2 == 0:
			continue
		steer(wall, squad, target)
	var engines := 0
	for id in machines:
		var engine := world.siege.get_machine(id)
		if engine == null or not engine.active() or engine.state != SiegeMachine.State.APPROACH:
			continue
		engines += 1
		if engine.target_section == origin and (kind == Kind.WHEEL or engines % 2 == 0):
			engine.target_section = target
	if count == 0:
		return
	if kind == Kind.WHEEL:
		AssaultDirector.announce(
			world, "Ruse! The enemy wheels to a new target: %s", [WallNames.at(world, target)]
		)
	else:
		AssaultDirector.announce(
			world, "Ruse! The enemy column splits. Half turns to: %s", [WallNames.at(world, target)]
		)


## Points [param squad] at [param lane], keeping its place in the formation.
static func steer(wall: SiegeFortress, squad: SimSquad, lane: int) -> void:
	var shift := wall.segments[lane].center() - wall.segments[squad.assault_lane].center()
	squad.assault_lane = lane
	if squad.assault_marker.is_finite():
		squad.assault_marker.y += shift


func _release(world: SimWorld, director: AssaultDirector) -> void:
	var limit := director.spent + reserve_gold
	reserve_gold = 0
	var lane := director.weakest(world, -1)
	if lane < 0 or reserve_kinds.is_empty():
		return
	var hired := 0
	for i in RESERVE_SQUADS:
		var kind_id := director.affordable(world, reserve_kinds, i, limit)
		if kind_id == &"":
			break
		var row := RESERVE_DISTANCE + RESERVE_ROW * (i / 3)
		var across := (i % 3 - 1) * RESERVE_FILE
		if director.hire(world, kind_id, lane, limit, row, across) == null:
			break
		hired += 1
	if hired > 0:
		AssaultDirector.announce(
			world,
			"Ruse! A hidden reserve strikes: %s (%d squads)",
			[WallNames.at(world, lane), hired]
		)
