extends TestCase
## Places on the wall (0.18.0): two squads to a wall section, more squads sent to one section
## spill onto its neighbours, and a squad on the wall walks along the wall walk to another
## section instead of climbing down and up again.

const FIELD := BattleSetup.FIELD
const ACTION := SiegeCommand.Action

var _db: GameDB
var _world: SimWorld
var _siege: SiegeBattle
var _wall: SiegeFortress


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 77, FIELD)
	_siege = SiegeBattle.new(_db.siege, FIELD)
	_world.siege = _siege
	_wall = _siege.fortress
	# Squads think only while there is an enemy on the field.
	_world.spawn_squad(&"militia", 1, Vector2(3000, 600), Vector2.LEFT)


func test_four_squads_fill_two_widened_sections_side_by_side() -> void:
	var wanted := _section_away_from_gate()
	var section := _wall.segments[wanted]
	var adjacent := _wall.segments[wanted + 1]
	for widened: SiegeSegment in [section, adjacent]:
		assert_true(
			_siege.works.build_wall(_siege.works.attached_center(widened, 1), false) != null
		)
	var squads: Array[SimSquad] = []
	for index in 4:
		var point := Vector2(_wall.x - 260.0, section.center() + (index - 1.5) * 60.0)
		squads.append(_spawn(&"spearman", point))
	var ids := PackedInt32Array()
	for squad in squads:
		ids.append(squad.id)
	_apply(ACTION.MOUNT, wanted, ids)
	_run(SimWorld.TICK_RATE * 20)
	var places: Dictionary[Vector2i, int] = {}
	for squad in squads:
		assert_true(squad.wall_section >= 0, "squad %d did not climb the wall" % squad.id)
		assert_true(absi(squad.wall_section - wanted) <= 1, "squad %d strayed" % squad.id)
		places[Vector2i(squad.wall_section, squad.wall_place)] = squad.id
	assert_eq(places.size(), 4, "every squad has its own place: %s" % places)
	for squad in squads:
		var band := _wall.segments[squad.wall_section].band
		var half := WallPlaces.length(_siege, _wall.segments[squad.wall_section])
		var start := band.x + half * squad.wall_place
		for member in squad.members:
			assert_true(member.z > 0.0)
			assert_true(
				member.pos.y > start - 2.0 and member.pos.y < start + half + 2.0,
				(
					"soldier off its place: y %.0f, place %.0f..%.0f"
					% [member.pos.y, start, start + half]
				)
			)
	assert_empty(_world.validate())


func test_a_squad_on_the_wall_walks_along_it_to_the_next_section() -> void:
	var from := _section_away_from_gate()
	var to := from + 1
	var squad := _spawn(&"spearman", Vector2(_wall.x - 200.0, _wall.segments[from].center()))
	_apply(ACTION.MOUNT, from, PackedInt32Array([squad.id]))
	_run(SimWorld.TICK_RATE * 12)
	assert_eq(squad.wall_section, from)
	_apply(ACTION.MOUNT, to, PackedInt32Array([squad.id]))
	var lowest := INF
	for tick in SimWorld.TICK_RATE * 12:
		_world.step()
		for member in squad.members:
			lowest = minf(lowest, member.z)
	assert_eq(squad.wall_section, to)
	assert_true(lowest > 0.0, "the squad climbed down on its way (z %.1f)" % lowest)
	assert_empty(_world.validate())


func test_a_breach_cuts_the_wall_walk() -> void:
	var from := _section_away_from_gate()
	assert_true(_wall.walk_joins(from, from + 1))
	_siege.damage_wall(_world, _wall.segments[from + 1], _wall.segments[from + 1].hp)
	assert_false(_wall.walk_joins(from, from + 1))
	assert_false(_wall.walk_joins(from, from + 2))


## A wall section with standing sections after it (the march wall: five, the gate the middle).
func _section_away_from_gate() -> int:
	return 0 if _wall.gate_index > 1 else _wall.segments.size() - 3


func _spawn(kind: StringName, point: Vector2) -> SimSquad:
	var squad := _world.spawn_squad(kind, 0, point, Vector2.RIGHT)
	squad.stance = SimSquad.Stance.HOLD_GROUND
	return squad


func _run(ticks: int) -> void:
	for tick in ticks:
		_world.step()


func _apply(operation: SiegeCommand.Action, target: int, ids: PackedInt32Array) -> void:
	var command := SiegeCommand.create(_world.tick + 1, operation, target, ids, &"")
	assert_eq(command.validate(_world), "")
	command.apply(_world)
