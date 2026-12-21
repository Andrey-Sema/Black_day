extends TestCase
## The Salt Road's last day: the salt convoy (StoryOpening "escort") walks from the road to the
## gate while a defender holds its circle. The owner used to refuse every opening but the
## reserve, so the day went to the GDScript path (SiegeSessionEscort). By this morning the hero
## is a legend, which the owner refused too; and the gate fell on an earlier day, so the escort
## leaves through the breach, a crossing the owner allowed only through a standing gate.
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const A := SiegeCommand.Action
const FIXTURE := "res://tests/sim/fixtures/salt_road_d5_morning.json"
## The rider sent to the convoy, chosen on the morning world before the owner takes it.
var _guard_id := -1


func test_salt_road_convoy_walks_with_its_escort_on_cpp() -> void:
	var runner := _admitted()
	if runner == null:
		return
	var w := runner.world
	var start := w.opening.point
	var inside := w.opening.goal
	var guard := w.get_squad(_guard_id)
	# The convoy waits on the road beyond the gate: open it, walk to it, then out along the road.
	var gate := w.siege.fortress.segments[w.siege.fortress.gate_index]
	if not gate.passable():
		assert_true(runner.queue_command(SiegeCommand.create(w.tick + 1, A.OPEN_GATE, gate.index)))
	assert_true(runner.queue_command(MoveCommand.create(w.tick + 1, [guard.id], inside.round())))
	var ok := true
	while ok and w.get_squad(guard.id).anchor.distance_to(inside) > 8.0 and w.tick < 1200:
		ok = _step(runner, 10)
	assert_true(gate.passable(), "the gate is open")
	assert_true(runner.queue_command(MoveCommand.create(w.tick + 1, [guard.id], start.round())))
	var moved := false
	while ok and runner.live.winner == SimWorld.NO_WINNER and w.tick < 3000 and not moved:
		ok = _step(runner, 10)
		moved = w.opening.point != start
	assert_true(moved, "the escorted convoy walks toward the gate")
	assert_true(w.opening.point.x < start.x, "it walks west, to the gate")
	assert_eq(w.cpp_ticks, w.tick)
	assert_empty(w.validate())


## The fifth morning, prepared by the act 1 bot and admitted on C++ after its first tick.
func _admitted() -> SimRunner:
	if not NativeBridge.enabled or not NativeBridge.available():
		return null
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	if state == null:
		fail("Salt Road's fifth morning must load")
		return null
	DefenseBot.CampaignDay.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("the campaign begins the battle")
		return null
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(w.opening != null and w.opening.kind == "escort", "the last day has its convoy")
	var legends := 0
	for s in w.squads:
		legends += int(s.team == 0 and s.hero_level >= db.rules.heroes.legend_level)
	assert_true(legends > 0, "a legend's aura goes with the roster (AURA column)")
	var guard := _escort(w)
	if guard == null:
		fail("a defender on the ground can walk to the convoy")
		return null
	_guard_id = guard.id
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits the escort: %s" % SimRoute.refusal(w, true))
		return null
	return runner if _step(runner, 1) else null


func _step(runner: SimRunner, ticks: int) -> bool:
	runner.start(ticks)
	runner.collect()
	if runner.last_tick_count == 0 or not runner.live.stopped.is_empty() or runner.world.cpp_failed:
		fail("the day stopped at %d: %s" % [runner.world.tick, runner.live.stopped])
		return false
	return true


## A rider of the courtyard, free to take orders: fast enough to reach the road first.
func _escort(w: SimWorld) -> SimSquad:
	for s in w.squads:
		if (
			s.team == 0
			and s.def.id == &"dragoon"
			and s.wall_section < 0
			and s.mode != SimSquad.Mode.HOLD
			and not s.autonomous_guard
		):
			return s
	return null
