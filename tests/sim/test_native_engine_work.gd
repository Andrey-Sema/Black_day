extends TestCase
## Engine orders of the defense panel on the C++ owner (SiegeOrders._engine_task): a squad on
## the wall walk pushes a landed ladder off, and a squad in reach sets a wooden engine alight.
## The owner takes both through DEFENDER_ENGINE modes; a refused order would leave the
## player's click without effect.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const GEN := 62611
const A = SiegeCommand.Action


func _parents(db: GameDB, id: String) -> PackedStringArray:
	var route := PackedStringArray()
	while id != db.story.start:
		var parent := ""
		for prior: String in db.story.order:
			if id in db.story.next_after(prior):
				parent = prior
				break
		if parent.is_empty() or parent in route:
			break
		route.insert(0, parent)
		id = parent
	return route


func _raven(id: String = "raven_keep") -> SimRunner:
	var db := Lean.release_0417(GameDB.load_default(SimWorld.TICK_RATE))
	var story := StoryProfile.new()
	story.completed = _parents(db, id)
	var state := story.prepare(db, id)
	StoryBot.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("Raven Keep did not begin")
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GEN):
		fail("Raven Keep on C++: %s" % SimRoute.refusal(world, true))
		return null
	return runner


func _posted(w: SimWorld, section: int) -> SimSquad:
	for squad in w.squads:
		if (
			squad.team == 0
			and squad.is_alive()
			and not squad.routed
			and not squad.def.has_tag(&"cavalry")
			and (squad.wall_section == section or section in squad.wall_modules)
		):
			return squad
	return null


func _step(runner: SimRunner, ticks: int) -> bool:
	runner.start(ticks)
	runner.collect()
	var w := runner.world
	if w.cpp_failed or not runner.live.stopped.is_empty() or w.cpp_ticks != w.tick:
		fail("owner stopped at tick %d: %s" % [w.tick, runner.live.stopped])
		return false
	return true


func test_push_ladder_and_ignite_engine_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var runner := _raven("white_mill")
	if runner == null:
		return
	var w := runner.world
	var pushed := -1
	var lit := -1
	while (
		runner.live.winner == SimWorld.NO_WINNER
		and w.tick < w.siege.assault_end
		and (pushed < 0 or lit < 0)
	):
		if not _step(runner, 10):
			return
		for machine in w.siege.machines:
			if not machine.active():
				continue
			if (
				pushed < 0
				and machine.profile.mode == &"access"
				and machine.state == SiegeMachine.State.ACCESS
			):
				var squad := _posted(w, machine.target_section)
				if squad != null:
					var push := SiegeCommand.create(w.tick + 1, A.PUSH, machine.id, [squad.id])
					if runner.queue_command(push):
						pushed = machine.id
						if not _step(runner, 1):
							return
						assert_false(machine.active(), "the pushed ladder still stands")
			if lit < 0 and machine.profile.wood and machine.heat_until <= w.tick:
				for squad in w.squads:
					if squad.team != 0 or not squad.is_alive() or squad.routed:
						continue
					if not SiegeOrders.in_reach(w, squad, machine.pos, SiegeOrders.FIRE_REACH):
						continue  # from afar it would walk there first (test_errands.gd)
					var fire := SiegeCommand.create(
						w.tick + 1, A.IGNITE_ENGINE, machine.id, [squad.id]
					)
					if runner.queue_command(fire):
						lit = machine.id
						if not _step(runner, 1):
							return
						assert_true(machine.heat_until > w.tick, "the engine did not catch fire")
						break
	assert_true(pushed > 0, "no landed ladder met a posted squad before the deadline")
	assert_true(lit > 0, "no wooden engine came within a squad's fire reach")
	assert_empty(w.validate())
