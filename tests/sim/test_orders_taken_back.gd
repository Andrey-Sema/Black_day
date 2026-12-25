extends TestCase
## Orders that break the tick they are played in: the C++ owner takes the tick back and plays it
## without them (docs/CORE_STABILITY.md). NativeSiegeSession.fail_next makes such a tick on
## purpose: it changes everything a tick changes and fails at its very end.

const Lean = preload("res://tests/sim/lean_enemy.gd")

var db: GameDB


func before_each() -> void:
	db = Lean.load_db()


func _battle(scene: String) -> OrderMonkey:
	var monkey := OrderMonkey.new()
	assert_true(monkey.open(db, scene, 3, 200), SiegeRefusal.text())
	return monkey


func _can_fail(monkey: OrderMonkey) -> bool:
	return monkey.runner.live.owner._native.has_method(&"fail_next")


## The same battle with and without the spoilt order must stay the same to the last bit: any
## field of the core the rollback missed would show within these ticks.
func _check_rollback(scene: String) -> void:
	var spoilt := _battle(scene)
	var plain := _battle(scene)
	if not _can_fail(spoilt):
		return  # a release library
	for monkey: OrderMonkey in [spoilt, plain]:
		monkey.runner.start(150)
		monkey.runner.collect()
	for again in 3:
		var world := spoilt.world
		var ids := PackedInt32Array()
		for squad in world.squads:
			if squad.team == int(world.attacker_controlled) and squad.is_alive():
				if not squad.autonomous_guard:
					ids.append(squad.id)
		var to := world.get_squad(ids[0]).anchor + Vector2(60, 40)
		spoilt.runner.live.owner._native.call(&"fail_next")
		assert_true(
			spoilt.runner.queue_command(MoveCommand.create(world.tick + 1, ids, to)),
			spoilt.runner.refusal
		)
		for monkey: OrderMonkey in [spoilt, plain]:
			monkey.runner.start(200)
			monkey.runner.collect()
		assert_eq(spoilt.runner.live.stopped, "")
		assert_eq(spoilt.runner.live.dropped, again + 1, "one pause of orders lost")
		assert_eq(spoilt.world.tick, plain.world.tick)
		assert_eq(
			spoilt.runner.live.owner.snapshot(),
			plain.runner.live.owner.snapshot(),
			"%s: the battle after the rollback" % scene
		)
	assert_empty(spoilt.world.validate())


func test_a_defense_forgets_the_spoilt_tick() -> void:
	_check_rollback("raven_keep")


func test_a_ring_castle_forgets_the_spoilt_tick() -> void:
	_check_rollback("linden_gate")


func test_an_expedition_forgets_the_spoilt_tick() -> void:
	_check_rollback("ridge_pass")


func test_the_next_order_after_a_spoilt_one_is_carried_out() -> void:
	var monkey := _battle("raven_keep")
	if not _can_fail(monkey):
		return
	var squad: SimSquad = null
	for one in monkey.world.squads:
		if one.team == 0 and not one.autonomous_guard and one.wall_section < 0:
			squad = one
	var ids := PackedInt32Array([squad.id])
	var start := squad.anchor
	monkey.runner.live.owner._native.call(&"fail_next")
	for again in 2:
		var order := MoveCommand.create(monkey.world.tick + 1, ids, start + Vector2(-90, 0))
		assert_true(monkey.runner.queue_command(order), monkey.runner.refusal)
		monkey.runner.start(40)
		monkey.runner.collect()
		if again == 0:
			assert_true(squad.anchor.distance_to(start) < 2.0, "the first order was taken back")
	assert_eq(monkey.runner.live.dropped, 1)
	assert_true(squad.anchor.distance_to(start) > 20.0, "the second order moves the squad")
