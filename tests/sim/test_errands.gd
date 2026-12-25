extends TestCase
## Work ordered from afar on the C++ owner (native/src/battle_errands.cpp): the squad goes there
## and does it, as SiegeOrders does. The owner used to take such an order only from a squad that
## already stood at the place, and the click was lost.

const A = SiegeCommand.Action
const Census = preload("res://tests/order_census.gd")


## A battle with a squad of every kind, on a fort worn by the first day; nobody dies soon.
func _open(day: int = 1) -> SimRunner:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for kind: StringName in db.units:
		var def := db.get_unit(kind)
		if def.is_player_offer() or def.id == &"captain":
			def.max_hp = 60000
	return Census._open(db, "raven_keep", day, false)


func _squad(world: SimWorld, fits: Callable) -> SimSquad:
	for squad in world.squads:
		if squad.team == 0 and squad.is_alive() and not squad.autonomous_guard:
			if not squad.routed and fits.call(squad):
				return squad
	return null


func _give(runner: SimRunner, squad: SimSquad, work: SiegeCommand.Action, target: int) -> bool:
	var order := SiegeCommand.create(runner.world.tick + 1, work, target, [squad.id])
	var taken := runner.queue_command(order)
	assert_true(taken, "%s: %s" % [A.find_key(work), runner.refusal])
	return taken


## Plays until [param done] or [param ticks] have passed; whether it was done.
func _until(runner: SimRunner, ticks: int, done: Callable) -> bool:
	for i in ticks / 20:
		if done.call():
			return true
		runner.start(20)
		runner.collect()
		if not runner.live.stopped.is_empty() or runner.live.winner != SimWorld.NO_WINNER:
			break
	assert_eq(runner.live.stopped, "")
	return done.call()


## A battle for each breach: later the enemy stands in it, and nobody can wall him up. (Through
## the western one he pours in from the start: test_session_defense_raven_sapper_repair.gd
## mends that wall on the first day.)
func test_sappers_go_and_mend_the_front_and_the_northern_wall() -> void:
	for side in 2:
		var runner := _open(2)
		var world := runner.world
		var sapper := _squad(
			world, func(squad: SimSquad) -> bool: return squad.def.has_tag(&"sapper")
		)
		var wall := world.siege.fortress
		var broken: Array[SiegeSegment] = []
		for section in wall.segments + wall.ring.pieces:
			if section.hp == 0 and not section.gate:
				broken.append(section)
		assert_eq(broken.size(), 3, "the worn fort has three breaches")
		var breach := broken[side]
		if not _give(runner, sapper, A.REPAIR, breach.index):
			continue
		assert_true(
			_until(runner, 2800, func() -> bool: return breach.hp > 0),
			"section %d is still a breach, sappers at %s" % [breach.index, sapper.anchor]
		)
		assert_empty(world.validate())


## Others may bring a ladder down first: then the squad goes for the next one.
func test_a_squad_climbs_up_and_pushes_the_ladder_off() -> void:
	var runner := _open()
	var world := runner.world
	var foot := _squad(
		world,
		func(squad: SimSquad) -> bool:
			return squad.wall_section < 0 and squad.def.id == &"swordsman"
	)
	var pushed := false
	while not pushed and world.tick < 7000 and runner.live.winner == SimWorld.NO_WINNER:
		var ladder: SiegeMachine = null
		for machine in world.siege.machines:
			if machine.active() and machine.profile.mode == &"access":
				if world.siege.fortress.segment(machine.target_section).hp > 0:
					ladder = machine
		if ladder == null:
			_until(runner, 40, func() -> bool: return false)
			continue
		assert_false(foot.occupies_wall(ladder.target_section), "it is not there yet")
		if not _give(runner, foot, A.PUSH, ladder.id):
			return
		while ladder.active() and runner.live.winner == SimWorld.NO_WINNER:
			var there := foot.occupies_wall(ladder.target_section)
			var landed := ladder.state == SiegeMachine.State.ACCESS
			runner.start(1)
			runner.collect()
			pushed = there and landed and not ladder.active()
	assert_true(pushed, "nobody pushed a ladder off")


func test_a_squad_goes_out_and_burns_an_engine() -> void:
	var runner := _open()
	var world := runner.world
	Census._open_gates(runner)
	var chosen: Array[SiegeMachine] = []
	var wooden := func() -> bool:
		for machine in world.siege.machines:
			if machine.active() and machine.profile.wood and not machine.carried():
				if machine.profile.mode != &"camp" and machine.pos.x > world.siege.fortress.x + 500:
					chosen.assign([machine])
					return true
		return false
	assert_true(_until(runner, 2000, wooden), "no engine came")
	var foot := _squad(
		world,
		func(squad: SimSquad) -> bool:
			return squad.wall_section < 0 and squad.def.id == &"swordsman"
	)
	if chosen.is_empty() or not _give(runner, foot, A.IGNITE_ENGINE, chosen[0].id):
		return
	var burns := func() -> bool: return chosen[0].heat_until > 0 or not chosen[0].active()
	assert_true(_until(runner, 3000, burns), "it does not burn; squad at %s" % foot.anchor)


## Any order given on the way ends the errand: the squad obeys the last one.
func test_a_new_order_ends_the_errand() -> void:
	var runner := _open(2)
	var world := runner.world
	var sapper := _squad(world, func(squad: SimSquad) -> bool: return squad.def.has_tag(&"sapper"))
	var breach := world.siege.fortress.segments[world.siege.fortress.gate_index + 2]
	_give(runner, sapper, A.REPAIR, breach.index)
	runner.start(5)
	runner.collect()
	var home := sapper.anchor
	var halt := MoveCommand.create(world.tick + 1, [sapper.id], home + Vector2(-60, 0))
	assert_true(runner.queue_command(halt), runner.refusal)
	runner.start(600)
	runner.collect()
	assert_eq(breach.hp, 0, "nobody mends it")
	assert_true(sapper.anchor.distance_to(home) < 200.0, "they stay where they were sent")
