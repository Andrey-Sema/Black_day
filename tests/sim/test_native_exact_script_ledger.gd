extends TestCase
## The authored purse is paid only by native arrivals, never by the ordinary wave/camp.

const Written = preload("res://src/sim/siege/siege_session_script.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const GENERATION := 80117
const PRICE_ARCHER := 105
const PRICE_BALLISTA := 140
const GOLD := PRICE_ARCHER * 2 + PRICE_BALLISTA * 2


class PacketCapture:
	extends RefCounted
	var definitions := PackedFloat64Array()
	var settings := PackedFloat64Array()

	func battle_script(
		_generation: int, defs: PackedFloat64Array, data: PackedFloat64Array
	) -> bool:
		definitions = defs
		settings = data
		return true


func _db() -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.get_unit(&"archer").cost_gold = PRICE_ARCHER
	db.get_unit(&"archer").squad_size = 4
	db.rules.director.engine_cost["ballista"] = PRICE_BALLISTA
	return db


func _terms() -> Dictionary:
	return {
		"day": 1,
		"clock": 90,
		"vanguard": 0,
		"crowd": 200,
		"exact_script": {"budget": GOLD, "min_tier": 1, "max_tier": 3},
		"marches":
		[
			{"at": 1, "from": "east", "kind": "archer", "men": 8},
			{"at": 2, "from": "north", "kind": "ballista", "men": 2},
		]
	}


func test_exact_author_quotes_do_not_scale_or_round_and_reject_wrong_rank() -> void:
	var db := _db()
	var terms := _terms()
	var easy := ScriptedBattle.setting(terms, 100, db)
	assert_false(easy.is_empty())
	assert_eq(ScriptedBattle.setting(terms, 160, db), easy)
	assert_eq(easy.marches, [[1, "east", "archer", 2], [2, "north", "ballista", 2]])
	for i in 5:
		var bad := terms.duplicate(true)
		match i:
			0:
				bad.exact_script.budget += 1
			1:
				bad.exact_script.min_tier = 3
			2:
				bad.marches[0].men += 1
			3:
				bad.vanguard = 100
			4:
				bad.marches[1].at = 90
		assert_false(ScriptedBattle.terms_valid(bad, db), "bad exact plan %d" % i)
	var legacy := terms.duplicate(true)
	legacy.erase("exact_script")
	assert_false(ScriptedBattle.terms_valid(legacy, db), "new engine requires opt-in")


func _world(db: GameDB) -> SimWorld:
	var row := _terms()
	db.story.nodes["bruno_drill"]["calendar"] = [row]
	var state := StoryProfile.new().prepare(db, "bruno_drill")
	if state == null or not CampaignBattle.begin(state, false):
		return null
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_exact_packet_rollback_then_actual_paid_landing_is_replay_identical() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _db()
	var world := _world(db)
	assert_true(world != null and world.siege.scripted != null)
	if world == null or world.siege.scripted == null:
		return
	var capture := PacketCapture.new()
	var stub := SiegeSession.new()
	stub._native = capture
	stub._generation = GENERATION
	var templates := SimWorld.new(db, world.rng_seed, world.bounds)
	templates.army_balance = world.army_balance
	assert_true(Written.configure(stub, world, templates, [PackedFloat64Array()]))
	var owners: Array[SiegeSession] = []
	for case_index in range(5):
		var fresh := _world(db)
		fresh.siege.scripted = null
		var owner := SiegeSession._begin_defense(fresh, GENERATION, true)
		if owner == null:
			fail("need tick-zero owner with exact plan's sentinel director")
			return
		if case_index:
			var broken := capture.settings.duplicate()
			var tail := broken.size() - 8
			match case_index:
				1:
					broken[tail + 1] += 1
				2:
					broken[tail + 5] = 9
				3:
					broken[tail + 6] += 1
				4:
					broken[31 + 4 + 2] = -6
			var before := owner.snapshot()
			var refused: bool = owner._native.call(
				&"battle_script", GENERATION, capture.definitions, broken
			)
			assert_false(refused, "invalid exact packet %d" % case_index)
			assert_eq(owner.snapshot(), before, "failed plan must leave the native owner unchanged")
		var accepted: bool = owner._native.call(
			&"battle_script", GENERATION, capture.definitions, capture.settings
		)
		assert_true(accepted)
		var opened: bool = owner._native.call(&"display_open", GENERATION)
		assert_true(opened)
		owners.append(owner)
	for tick in range(1, 121):
		for owner in owners:
			if not owner.step():
				fail("native exact plan stopped at tick %d" % tick)
				return
	var control: Dictionary = owners[0]._native.call(&"display_state", GENERATION)
	var plan: PackedInt64Array = control.get("script_plan_v1", PackedInt64Array())
	assert_eq(plan, PackedInt64Array([1, GOLD, GOLD, 2, 2]))
	assert_eq(control.spent, 0, "ordinary director cannot spend the authored plan")
	assert_eq(control.west_spent, 0)
	assert_eq(control.waves, 1)
	for i in range(1, owners.size()):
		var owner := owners[i]
		assert_eq(owner.snapshot(), owners[0].snapshot())
		# display_state advances its own delta serial, so sample each owner once.
		var frame: Dictionary = owner._native.call(&"display_state", GENERATION)
		assert_true(frame == control, "same native display")


func test_evacuation_cannot_report_held_if_the_exact_army_has_not_arrived() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	# One detachment can land in the last second; six additional squads remain queued.
	_last_second(20, ScriptedBattle.Outcome.LOST, 1)
	_last_second(14, ScriptedBattle.Outcome.HELD, 0)


func _last_second(squads: int, outcome: ScriptedBattle.Outcome, winner: int) -> void:
	var db := _db()
	var row := _terms()
	row.clock = 60
	row.exit_at = 50
	row.share = 50
	row.exact_script.budget = PRICE_ARCHER * squads
	row.marches = [{"at": 59, "from": "east", "kind": "archer", "men": squads * 4}]
	db.story.nodes["bruno_drill"]["calendar"] = [row]
	var state := StoryProfile.new().prepare(db, "bruno_drill")
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	assert_true(runner.begin_defense(state, GENERATION + 1))
	if runner.live == null:
		return
	for _i in range(0, 1200, 20):
		runner.start(20)
		runner.collect()
		if runner.live.winner != SimWorld.NO_WINNER or not runner.live.stopped.is_empty():
			break
	assert_eq(world.cpp_ticks, 1200)
	assert_true(runner.live.stopped.is_empty())
	assert_eq(world.siege.scripted.plan_deployed, PackedInt64Array([14]))
	assert_eq(world.siege.scripted.plan_paid, PRICE_ARCHER * 14)
	assert_eq(world.siege.scripted.outcome, outcome)
	assert_eq(runner.live.winner, winner)
	assert_eq(Verify.verify(state, replay, world, GENERATION + 2), "", "same terminal proof")
	assert_true(runner.live.settle(state, world), "native terminal receipt settles exactly once")
	assert_true(state.verified)
	assert_empty(state.audit())
	var after := CampaignCodec.encode(state)
	assert_false(runner.live.settle(state, world), "duplicate terminal receipt")
	assert_eq(CampaignCodec.encode(state), after)
