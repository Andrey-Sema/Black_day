extends TestCase
## A real prepared Raven Keep route carries a sabotaged gate into its second night raid.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const LEAVES_OPEN := 7
const GRATE_RAISED := 8
const SECTIONS := 15


func _play(db: GameDB, state: CampaignState, raid: bool, generation: int) -> SimRunner:
	if not CampaignBattle.begin(state, raid):
		fail("Raven Keep day %d raid=%s: campaign refused to begin" % [state.day, raid])
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var fortress := world.siege.fortress
	var gate := fortress.segments[fortress.gate_index]
	var second_raid := state.day == 2 and raid
	if second_raid:
		assert_true(world.siege.incidents.gate_broken, "The second day must break the gate")
		assert_true(gate.passable(), "The campaign passes an open or demolished gate")
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, generation):
		fail(
			(
				"Raven Keep day %d raid=%s refused: %s"
				% [state.day, raid, SimRoute.refusal(world, true)]
			)
		)
		return null
	if second_raid:
		var t0 := runner.live.owner.snapshot()
		var hp_index := SECTIONS + 2 * gate.index
		if t0.size() <= hp_index:
			fail("Native owner did not publish its initial gate latches")
			return null
		assert_eq(t0[hp_index], gate.hp)
		assert_true(t0[hp_index] == 0 or (t0[LEAVES_OPEN] == 1 and t0[GRATE_RAISED] == 1))
	var limit := world.siege.assault_end + 120 * SimWorld.TICK_RATE
	while runner.live.winner == SimWorld.NO_WINNER and world.tick < limit:
		runner.start(100)
		runner.collect()
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty() or world.cpp_failed:
			fail(
				(
					"Raven Keep day %d raid=%s stopped at %d: %s"
					% [state.day, raid, world.tick, runner.live.stopped]
				)
			)
			return null
	assert_true(world.tick > 0)
	assert_eq(world.cpp_ticks, world.tick)
	assert_true(runner.live.winner in [0, 1])
	assert_true(world.validate().is_empty())
	if second_raid:
		assert_true(world.siege.incidents.gate_broken)
	return runner


func test_raven_keep_second_raid_inherits_broken_gate_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var story := StoryProfile.new()
	var state := story.prepare(db, "raven_keep")
	var generation := 62540
	for day: int in [1, 2]:
		StoryBot.prepare(db, state)
		if day == 2:  # the lean enemy leaves the gate be: the saboteurs of a harder day
			state.gate_broken = true
		var daylight := _play(db, state, false, generation)
		generation += 1
		if (
			daylight == null
			or daylight.live.winner != 0
			or not daylight.live.settle(state, daylight.world)
			or not CampaignBattle.raid_due(state)
		):
			fail("Raven Keep did not earn the night raid after day %d" % day)
			return
		var night := _play(db, state, true, generation)
		generation += 1
		if night == null:
			return
		assert_true(night.live.settle(state, night.world))
		if day == 1:
			assert_eq(night.live.winner, 0)
			state.ransom()
			if not state.advance():
				fail("Raven Keep did not advance to its second morning")
				return
