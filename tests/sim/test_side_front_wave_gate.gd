extends TestCase
## A native wave buys after applying this tick's gate commands. Taking both latch actions in
## one pause must plan the same side column as taking one of those actions a tick earlier.
const FIXTURE := "res://tests/sim/fixtures/cinder_yard_d2_wave_gate.json"
const Verify = preload("res://tools/act1_defense_replay.gd")
const Lean = preload("res://tests/sim/lean_enemy.gd")
const A := SiegeCommand.Action
const GEN := 195500
const N := CastleSides.NORTH
const S := CastleSides.SOUTH


class Fight:
	var runner: SimRunner
	var gate: SiegeSegment
	var source: Replay
	var state: CampaignState
	var generation: int

	func step(ticks: int) -> void:
		runner.start(ticks)
		runner.collect()

	func give(action: SiegeCommand.Action) -> bool:
		var cmd := SiegeCommand.create(runner.world.tick + 1, action, gate.index)
		if not runner.queue_command(cmd):
			return false
		source.record(cmd)
		return true

	func move_general_to_gate() -> bool:
		var w := runner.world
		var id := DataConvert.to_int(w.supplies.deployment.get(10, -1))
		if w.get_squad(id) == null:
			return false
		var point := w.siege.fortress.center(gate).round()
		var cmd := MoveCommand.create(w.tick + 1, PackedInt32Array([id]), point)
		if not runner.queue_command(cmd):
			return false
		source.record(cmd)
		return true

	func occupied() -> bool:
		return runner.world.siege.fortress.occupied(gate, runner.world.units)


func test_wave_sees_both_opening_latches_in_either_order() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for ops: Array in [[A.OPEN_GATE, A.RAISE_GRATE], [A.RAISE_GRATE, A.OPEN_GATE]]:
		var split := _wave(ops, false, true)
		var together := _wave(ops, true, true)
		assert_false(split.is_empty())
		assert_eq(together, split)
		assert_true(DataConvert.to_bool(split.get("open", false)), "both latches are open")
		assert_true(DataConvert.to_int(split.get("north")) > 0, "the open north gate draws troops")
		assert_eq(split.get("north_engines", [1]), [])


func test_wave_sees_leaves_or_grate_left_closed_by_the_last_order() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for ops: Array in [[A.OPEN_GATE, A.CLOSE_GATE], [A.OPEN_GATE, A.LOWER_GRATE]]:
		var split := _wave(ops, false, false)
		var together := _wave(ops, true, false)
		assert_false(split.is_empty())
		assert_eq(together, split)
		assert_false(DataConvert.to_bool(split.get("open", true)), "either barrier blocks passage")
		assert_true(DataConvert.to_int(split.get("south")) > 0, "closed north does not draw troops")


func test_wave_honors_latches_blocked_by_a_general_in_the_aperture() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for ops: Array in [[A.CLOSE_GATE, A.LOWER_GRATE], [A.LOWER_GRATE, A.CLOSE_GATE]]:
		var result := _wave(ops, true, false, true)
		assert_false(result.is_empty())
		assert_true(
			DataConvert.to_bool(result.get("open", false)),
			"both closing operations were blocked by a body"
		)
		assert_true(DataConvert.to_int(result.get("north")) > 0)
		assert_eq(result.get("north_engines", [1]), [])


## Keep the assault's purse, timing, troops' prices and side-engine rules local to the test.
## The prepared, signed morning was earned through the actual C++ day and raid; no new
## campaign resources are granted here. The scenario still uses Cinder Yard geometry.
static func _fixture_db() -> GameDB:
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var d := db.rules.director
	d.story_daily_enemy_cap = 50000
	d.story_first_day_gold.fill(14620)
	d.story_last_day_gold.fill(29580)
	d.challenge_budget_percent.fill(96)
	d.challenge_deadline_percent.fill(100)
	d.challenge_waves.fill(3)
	d.challenge_extra_squads.fill(0)
	d.challenge_extra_ladders.fill(0)
	d.story_catapult_cap.fill(1)
	d.wave_interval_ticks = 480
	d.west_front_bonus_percent = 18
	d.west_front_share_percent = 30
	d.side_front_day = 2
	d.side_front_pair_day = 0
	d.side_front_wave = 2
	d.side_front_every = 2
	d.side_front_turns = 0
	d.side_front_rams = 1
	d.side_front_catapults = 0
	d.engine_cost["ladder"] = 260
	d.engine_cost["ram"] = 440
	db.get_unit(&"swordsman").cost_gold = 220
	db.get_unit(&"archer").cost_gold = 180
	db.get_unit(&"militia").cost_gold = 100
	return db


func _start() -> Fight:
	var db := _fixture_db()
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return null
	assert_eq(state.day, 2)
	assert_empty(state.audit())
	if not CampaignBattle.begin(state, false):
		return null
	var fight := Fight.new()
	fight.state = state
	fight.source = CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, fight.source)
	for gate: SiegeSegment in w.siege.fortress.side_gates:
		if w.siege.fortress.outward(gate) == Vector2.UP:
			fight.gate = gate
			break
	assert_true(fight.gate != null)
	if fight.gate == null:
		return null
	assert_false(fight.gate.passable())
	fight.generation = GEN
	fight.runner = SimRunner.new(w, false)
	if not fight.runner.begin_defense(state, fight.generation):
		fail(SiegeRefusal.text())
		return null
	fight.step(20)
	return fight


# gdlint: disable=max-returns
func _wave(ops: Array, same: bool, initially_lowered: bool, occupied: bool = false) -> Dictionary:
	var fight := _start()
	if fight == null:
		return {}
	var w := fight.runner.world
	if initially_lowered:
		if not fight.give(A.LOWER_GRATE):
			return {}
		fight.step(1)
	if occupied:
		if not fight.give(A.OPEN_GATE):
			return {}
		fight.step(1)
		if not fight.move_general_to_gate():
			return {}
	var wave := w.commander.next_wave
	var start := wave - (1 if same else 2)
	fight.step(start - w.tick)
	assert_eq(w.tick, start)
	assert_eq(w.commander.waves, 1)
	if occupied:
		assert_true(fight.occupied(), "a living ground body occupies the real aperture")
		assert_true(fight.gate.passable())
	if not fight.give(DataConvert.to_int(ops[0]) as SiegeCommand.Action):
		return {}
	if not same:
		fight.step(1)
	if not fight.give(DataConvert.to_int(ops[1]) as SiegeCommand.Action):
		return {}
	fight.step(1)
	assert_eq(w.tick, wave)
	assert_eq(w.commander.waves, 2)
	assert_eq(w.cpp_ticks, w.tick)
	assert_false(w.cpp_failed)
	assert_eq(fight.runner.live.dropped, 0)
	assert_eq(fight.runner.live.stopped, "")
	assert_empty(w.validate())
	assert_eq(Verify.verify(fight.state, fight.source, w, fight.generation + 1), "")
	if occupied:
		assert_true(fight.occupied())
	return _column(fight)


static func _column(fight: Fight) -> Dictionary:
	var w := fight.runner.world
	var fort := w.siege.fortress
	var men := PackedInt32Array([0, 0])
	var engines: Array[Array] = [[], []]
	for squad: SimSquad in w.squads:
		if squad.team != 1 or squad.members.is_empty():
			continue
		var side := CastleSides.of_field(fort, squad.anchor)
		if side in [N, S]:
			men[side / 2] += squad.members.size()
	for machine: SiegeMachine in w.siege.machines:
		var side := CastleSides.of_section(fort, machine.target_section)
		if side in [N, S]:
			engines[side / 2].append([machine.profile.id, machine.target_section])
	return {
		"open": fight.gate.passable(),
		"north": men[0],
		"south": men[1],
		"north_engines": engines[0],
		"south_engines": engines[1],
		"western_spending": w.commander.west_spent,
	}
