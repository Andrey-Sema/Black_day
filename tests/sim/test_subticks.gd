extends TestCase
## Subticks (docs/tasks/SUBTICK_SCHEDULER.md): squads decide every SimSchedule.squad_think
## ticks and walk on in between, settled squads doze. Orders, blows and the clock must not
## notice.

const FIELD := Rect2(0, 0, 2400, 900)

var _db: GameDB
var _world: SimWorld


func before_each() -> void:
	SimSchedule.full_rate(false)
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_world = SimWorld.new(_db, 5, FIELD)


func test_passed_catches_every_moment_slept_through() -> void:
	for period: int in [2, 4, 10]:
		for phase: int in period:
			for last: int in range(-1, 30):
				for now: int in range(last + 1, last + 12):
					var expected := false
					for t: int in range(last + 1, now + 1):
						expected = expected or SimSchedule.due(t, phase, period)
					assert_eq(
						SimSchedule.passed(last, now, phase, period),
						expected,
						"period %d phase %d (%d, %d]" % [period, phase, last, now]
					)
	assert_true(SimSchedule.due(7, 3, 1), "period 1 is every tick")


func test_an_order_moves_a_squad_on_the_next_tick_between_its_decisions() -> void:
	var squad := _spawn(&"swordsman", Vector2(500, 450), 0)
	_spawn(&"swordsman", Vector2(1900, 450), 1)
	_settle()
	# The next tick is not one of the squad's own decision ticks.
	while SimSchedule.due(_world.tick + 1, squad.id, SimSchedule.squad_think):
		_world.step()
	var start := squad.anchor
	_world.queue_command(
		MoveCommand.create(_world.tick + 1, PackedInt32Array([squad.id]), Vector2(500, 200))
	)
	_world.step()
	assert_eq(squad.order, SimSquad.Order.MOVE, "order taken")
	assert_true(squad.anchor.distance_to(start) > 0.1, "walks at once")
	for i in SimSchedule.squad_think * 2:
		var before := squad.anchor
		_world.step()
		assert_true(squad.anchor.y < before.y - 0.1, "keeps walking between decisions, tick %d" % i)


func test_a_settled_squad_dozes_and_its_clock_catches_up() -> void:
	var squad := _spawn(&"swordsman", Vector2(500, 450), 0)
	_spawn(&"swordsman", Vector2(1900, 450), 1)
	_settle()
	assert_true(squad.settled, "settled after standing still")
	var soldier := squad.members[0]
	while squad.updated_pass != _world.unit_passes:
		_world.step()
	# As if he had just struck: the cooldown starts on his own update.
	soldier.cooldown_ticks = 30
	var from := _world.unit_passes
	var dozed := false
	for i in 12:
		_world.step()
		dozed = dozed or squad.updated_pass < _world.unit_passes
		if squad.updated_pass == _world.unit_passes:
			assert_eq(soldier.cooldown_ticks, 30 - (_world.unit_passes - from), "no pass lost")
	assert_true(dozed, "the squad dozed on some passes")


func test_a_blow_wakes_a_dozing_squad() -> void:
	var squad := _spawn(&"swordsman", Vector2(500, 450), 0)
	var foes := _spawn(&"swordsman", Vector2(1900, 450), 1)
	_settle()
	var soldier := squad.members[0]
	var enemy := foes.members[0]
	enemy.pos = soldier.pos + Vector2(soldier.def.radius + enemy.def.radius + 2.0, 0.0)
	_world.grid.move(enemy)
	Combat.melee_attack(_world, enemy, soldier)
	assert_true(squad.think_now, "called to decide")
	assert_false(squad.settled, "no longer settled")
	_world.step()
	assert_eq(squad.updated_pass, _world.unit_passes, "updated on the next pass")


func test_a_squad_pressed_against_the_field_edge_gives_up_in_time() -> void:
	var full := _stall_tick(true)
	var sub := _stall_tick(false)
	assert_true(full > 0 and sub > 0, "both give up")
	assert_true(absi(sub - full) <= SimSchedule.SQUAD_THINK, "%d vs %d" % [sub, full])


## The tick a squad ordered past the field edge drops its order (SquadAI._stalled).
func _stall_tick(full_rate: bool) -> int:
	SimSchedule.full_rate(full_rate)
	_world = SimWorld.new(_db, 5, FIELD)
	var squad := _spawn(&"swordsman", Vector2(200, 450), 0)
	_spawn(&"swordsman", Vector2(2200, 450), 1)
	_settle()
	_world.queue_command(
		MoveCommand.create(_world.tick + 1, PackedInt32Array([squad.id]), Vector2(-400, 450))
	)
	for i in SquadAI.STALL_TICKS * 4:
		_world.step()
		if squad.order == SimSquad.Order.NONE:
			return _world.tick
	return -1


func _spawn(kind: StringName, point: Vector2, team: int) -> SimSquad:
	var squad := _world.spawn_squad(kind, team, point, Vector2.RIGHT if team == 0 else Vector2.LEFT)
	return squad


## Both sides hold far apart until every squad stands settled.
func _settle() -> void:
	_world.set_team_advance(0, 0.0)
	_world.set_team_advance(1, 0.0)
	for i in SimWorld.TICK_RATE * 3:
		_world.step()
