extends TestCase
## Non-canonical QA compatibility projection. It exercises Act I's current
## battle mechanics under the draft's actual fields and route, not playable Act III.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Draft = preload("res://tools/qa/future_contract_probe.gd")
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const Baron = preload("res://src/sim/siege/siege_session_baron.gd")
const DRAFT := "res://tools/qa/native_campaign/fixtures/story-native-draft.json"
const GEN := 82660


func _morning(db: GameDB, seed_override := 0, prepared := true) -> CampaignState:
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(DRAFT))
	# The draft is rejected by the current one-act catalog, and may not become canon.
	assert_false(StoryCatalog.parse(JSON.stringify(raw), db).errors.is_empty())
	var projected := Draft.project(raw, db.story)
	assert_false(projected.is_empty())
	if seed_override:
		# Test-only alternate seed on the same compatibility projection.
		for row: Dictionary in projected["entries"] as Array:
			if row["id"] == "orchard_challenge":
				row["seed"] = seed_override
	db.story = StoryCatalog.parse(JSON.stringify(projected), db)
	assert_empty(db.story.errors)
	var state := Play.new(db)._story_from_predecessor("orchard_challenge").prepare(
		db, "orchard_challenge"
	)
	assert_eq(state.days_before, 5)
	if prepared:
		StoryBot.prepare(db, state)
	assert_empty(state.audit())
	assert_true(state.verified)
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(restored != null and restored.verified)
	return restored


func _officers(w: SimWorld) -> Array:
	var result := []
	for s: SimSquad in w.captain_squads:
		if s.team != 1:
			continue
		var escort := w.get_squad(s.escort_id)
		assert_true(escort != null and escort.def.id == &"swordsman")
		if escort == null:
			continue
		result.append([s.def.id, s.id, s.escort_id, s.def.cost_gold, escort.def.cost_gold])
	return result


func _enemy_roster(w: SimWorld) -> Array:
	var result := []
	for s: SimSquad in w.allied_squads(1):
		result.append([s.def.id, s.id, s.members.size()])
	return result


func _finish(runner: SimRunner, replay: Replay, state: CampaignState) -> void:
	var w := runner.world
	var plans := [int(AssaultRuses.Kind.RESERVE)]
	var released_second := false
	while w.tick < w.siege.assault_end + 2400 and w.get_winner() == SimWorld.NO_WINNER:
		var batch := 100
		var previous_wave := w.commander.waves
		var held := w.commander.ruses.reserve_gold
		var due := w.commander.ruses.reserve_at
		if previous_wave < w.commander.wave_count:
			batch = mini(batch, maxi(1, w.commander.next_wave - w.tick))
		if held > 0:
			batch = mini(batch, maxi(1, due - w.tick))
		runner.start(batch)
		runner.collect()
		if runner.last_tick_count <= 0 or w.cpp_failed:
			break
		if w.commander.waves > previous_wave:
			plans.append(int(w.commander.ruses.kind))
		if previous_wave == 2 and held > 0 and w.commander.ruses.reserve_gold == 0:
			assert_eq(w.tick, due)
			released_second = true
	assert_eq(plans, [3, 3, 2], "all three authored-independent rolls survive the owner")
	assert_true(released_second, "the second reserve is released")
	assert_false(w.cpp_failed)
	assert_true(runner.live.stopped.is_empty(), runner.live.stopped)
	assert_eq(w.cpp_ticks, w.tick)
	assert_true(w.get_winner() in [0, 1], "a real terminal result, not a dropped tick")
	assert_empty(w.validate())
	assert_eq(Verify.verify(state, replay, w, GEN + 1), "")
	assert_true(runner.live.settle(state, w))
	assert_true(state.verified)
	assert_empty(state.audit())
	print("Baron terminal: ", w.tick, " native ticks; winner ", w.get_winner(), "; ruses ", plans)


func test_projected_baron_paid_shield_captain_matches_actual_first_wave() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	# CampaignCodec decodes with the compatibility catalog, never edits story.json.
	var state := _morning(db)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	assert_eq(replay.rng_seed, 1752026461)
	var w := BattleSetup.from_replay(db, replay)
	assert_eq(w.commander.escalation, 5)
	assert_true(Baron.fits(w))
	assert_eq(w.siege.incidents.barn_gold, 3231)
	var reference := BattleSetup.from_replay(db, replay)
	reference.step()
	assert_eq(reference.commander.captain_kinds, [&"shield_captain"])
	assert_eq(reference.commander.captain_waves, PackedInt32Array([0]))
	var expected := [10122, 2390, 1520, 7]
	assert_eq(
		[
			reference.commander.budget,
			reference.commander.spent,
			reference.commander.west_spent,
			reference.commander.main_section
		],
		expected
	)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN):
		fail("legal Baron front refused: " + SiegeRefusal.text())
		return
	assert_eq(runner.live.owner.snapshot(), Checked.new().capture(w, GEN))
	var plan: PackedInt64Array = runner.live.owner.frame().first_wave
	assert_eq(Array(plan.slice(0, 4)), expected)
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, 1)
	assert_false(w.cpp_failed)
	assert_eq(w.commander.captain_kinds, reference.commander.captain_kinds)
	assert_eq(w.commander.captain_waves, reference.commander.captain_waves)
	assert_eq(_officers(w), _officers(reference))
	assert_eq(_enemy_roster(w), _enemy_roster(reference))
	assert_eq(w.front.boss_squad, reference.front.boss_squad)
	print("Baron paid first wave: ", plan.slice(0, 4), ", officer/escort ", _officers(w))
	_reserve_release(runner, reference)
	_finish(runner, replay, state)


func _reserve_release(runner: SimRunner, reference: SimWorld) -> void:
	var w := runner.world
	var due := reference.commander.ruses.reserve_at
	var reserved := reference.commander.ruses.reserve_gold
	assert_eq(reserved, 872)
	assert_eq(due, 361)
	assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.RESERVE)
	assert_eq(w.commander.ruses.reserve_gold, reserved)
	assert_eq(w.commander.ruses.reserve_at, due)
	while reference.tick < due - 1:
		reference.step()
	runner.start(due - 1 - w.tick)
	runner.collect()
	assert_eq(w.cpp_ticks, due - 1)
	assert_eq(w.commander.ruses.reserve_gold, reserved)
	var gd_spent := reference.commander.spent
	var native_spent := w.commander.spent
	var gd_last := (reference.squads.back() as SimSquad).id
	var native_last := (w.squads.back() as SimSquad).id
	reference.step()
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, due)
	assert_eq(reference.commander.ruses.reserve_gold, 0)
	assert_eq(w.commander.ruses.reserve_gold, 0)
	assert_eq(w.commander.spent - native_spent, reference.commander.spent - gd_spent)
	var gd_new := []
	var native_new := []
	for s: SimSquad in reference.allied_squads(1):
		if s.id > gd_last:
			gd_new.append(s.def.id)
	for s: SimSquad in w.allied_squads(1):
		if s.id > native_last:
			native_new.append(s.def.id)
	assert_eq(native_new, gd_new)
	assert_true(not native_new.is_empty(), "a reserve actually entered the battlefield")
	print(
		"Baron reserve t",
		due,
		": ",
		reserved,
		" set aside, ",
		w.commander.spent - native_spent,
		" gold spent on ",
		native_new
	)


func test_baron_route_generalization_keeps_actual_feature_guards() -> void:
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	assert_true(Baron.fits(w))
	w.front.weather = "clear"
	assert_false(Baron.fits(w), "unimplemented weather may not cross the contract")
	w = BattleSetup.from_replay(db, replay)
	w.siege.incidents.barn_gold = 0
	assert_false(Baron.fits(w), "the unguarded barn is required")
	w = BattleSetup.from_replay(db, replay)
	w.front.objective = "commander"
	assert_false(Baron.fits(w), "boss death rule is not commander instant-win")
	w = BattleSetup.from_replay(db, replay)
	w.commander.difficulty = AssaultDirector.Difficulty.RECRUIT
	assert_false(Baron.fits(w))
	w = BattleSetup.from_replay(db, replay)
	w.commander.hard = true
	assert_false(Baron.fits(w))
	w = BattleSetup.from_replay(db, replay)
	w.commander.wave_count = 2
	assert_false(Baron.fits(w))


# Exercise the production bootstrapping path, changing exactly one field on
# the cold packet after capture. The real native owner validates it; a mocked
# admission result cannot make these tests pass.
class CorruptBaronPacket:
	extends RefCounted
	var real: Object = ClassDB.instantiate(&"NativeSiegeSession")
	var mutation := 0
	var saw_packet := false
	var expected_layout := false

	func field_walls(data: PackedFloat64Array) -> bool:
		return real.call(&"field_walls", data)

	# gdlint: disable=function-arguments-number
	func bootstrap(
		header: PackedInt64Array,
		rules: PackedFloat64Array,
		layout: PackedFloat64Array,
		sections: PackedInt64Array,
		definitions: PackedFloat64Array,
		actors: PackedFloat64Array,
		siege: PackedFloat64Array,
		garrison: PackedFloat64Array,
		care: PackedFloat64Array,
		spellbook: PackedFloat64Array,
		campaign: PackedFloat64Array,
		access: PackedFloat64Array,
		initial: PackedFloat64Array,
		speech: PackedInt64Array,
		directives: PackedFloat64Array
	) -> bool:
		saw_packet = true
		# Fixed common wave header: types follows the 43 earlier values;
		# the final 17 fields are the typed roles. No source state changes.
		const TYPES := 71
		const ROLE_FIELDS := 17
		expected_layout = (
			directives[0] in [40.0, 104.0]
			and directives[TYPES] == 27.0
			and directives[directives.size() - ROLE_FIELDS] == 24.0
		)
		if not expected_layout:
			return false
		var packet := directives.duplicate()
		match mutation:
			0:
				packet[TYPES] = 26
			1:
				packet[TYPES] = 27.5
			2:
				packet[packet.size() - ROLE_FIELDS] = 23
			3:
				packet[0] -= 2  # old mode38 must not accept the extended mode40 packet
			4:
				# After the 92-field header: 19+28 rule fields, 27*5 troop
				# entries, 4 relief fields and 7 wave fields. The next PCG
				# state is for wave2. This separate seed rolls an unsupported wheel.
				const WAVE_TWO := 92 + 19 + 28 + 27 * 5 + 4 + 7
				var dice := RandomNumberGenerator.new()
				dice.seed = hash([1752026461, "ruse", 1, 1])
				expected_layout = (
					directives[WAVE_TWO] == float(dice.state & 0xffffffff)
					and directives[WAVE_TWO + 1] == float((dice.state >> 32) & 0xffffffff)
				)
				if not expected_layout:
					return false
				dice.seed = hash([1752026464, "ruse", 1, 1])
				packet[WAVE_TWO] = dice.state & 0xffffffff
				packet[WAVE_TWO + 1] = (dice.state >> 32) & 0xffffffff
		return real.call(
			&"bootstrap",
			header,
			rules,
			layout,
			sections,
			definitions,
			actors,
			siege,
			garrison,
			care,
			spellbook,
			campaign,
			access,
			initial,
			speech,
			packet
		)

	func player_officers(generation: int, packet: PackedFloat64Array) -> bool:
		return real.call(&"player_officers", generation, packet)


func test_mode40_rejects_malformed_counts_roles_and_legacy_packet() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	const Director = preload("res://src/sim/siege/siege_session_director.gd")
	for change in 5:
		var source := BattleSetup.from_replay(db, replay)
		var works := SiegeSession.Defense.configuration(source, true)
		var templates := SiegeSession.Ring.fresh(db, source.rng_seed, source.army_balance, works)
		templates.attacker_controlled = false
		templates.siege_tuning = source.siege_tuning
		templates.castle_balance = source.castle_balance
		templates.siege.tower_rate = source.siege.tower_rate
		var captured := SiegeSession.Roster.capture(source, templates)
		assert_false(captured.is_empty())
		captured["wave_templates"] = Director.roster(source, templates, captured.roster as Array)
		var kernel := CorruptBaronPacket.new()
		kernel.mutation = change
		SiegeRefusal.clear()
		var result := SiegeSession._launch(
			kernel, templates, GEN + 10 + change, source.siege.assault_end, works, captured, source
		)
		assert_true(kernel.saw_packet and kernel.expected_layout)
		assert_true(result == null, "malformed mode40 packet must refuse")
		assert_true("native bootstrap" in SiegeRefusal.text(), SiegeRefusal.text())
		assert_eq(source.tick, 0)
		assert_eq(source.commander.spent, 0)


func test_later_unsupported_wheel_is_refused_before_owner_starts() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db, 1752026327)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	assert_eq(replay.rng_seed, 1752026464)
	var world := BattleSetup.from_replay(db, replay)
	assert_true(Baron.fits(world), "same legal Baron front, alternate test seed")
	var combat_dice := world.rng.state
	var runner := SimRunner.new(world, false)
	assert_false(runner.begin_defense(state, GEN + 30))
	assert_true(
		SiegeRefusal.text().begins_with(
			"day: Baron front wave 2 requires unsupported wheel tactic"
		),
		SiegeRefusal.text()
	)
	assert_eq(world.rng.state, combat_dice)
	assert_eq(world.tick, 0)
	assert_eq(world.cpp_ticks, 0)
	assert_eq(world.commander.spent, 0)


func test_mode40_ranged_formation_drills_survive_closed_lane_waves() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	# These are alternate signed seeds of the same non-canonical projection.
	# Three formerly refused at a later paid wave, two before tick zero.
	const CASES := [
		[1752026406, [3285, 6605, 9975], [0, 0, 0]],
		[1752026410, [3525, 7100, 10690], [0, 0, 0]],
		[1752026414, [3285, 6605, 9990], [2, 0, 0]],
		[1752026422, [3535, 7110, 10700], [0, 2, 2]],
		[1752026436, [3285, 6605, 9975], [0, 0, 0]],
	]
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	for i in CASES.size():
		# Build a fresh catalog for each replay, not the previous projection.
		db = Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
		var state := _morning(db, DataConvert.to_int(CASES[i][0]), false)
		assert_true(state != null and state.verified)
		assert_true(CampaignBattle.begin(state, false))
		var replay := CampaignBattle.scenario(state, db)
		var w := BattleSetup.from_replay(db, replay)
		assert_true(Baron.fits(w))
		assert_eq(Baron.unsupported_ruse_wave(w), 0)
		var reference := BattleSetup.from_replay(db, replay)
		reference.step()
		var runner := SimRunner.new(w, false)
		if not runner.begin_defense(state, GEN + 10 + i * 2):
			fail("legal drill refused at tick zero: " + SiegeRefusal.text())
			continue
		var paid := []
		var rolls := []
		var wave_ticks := []
		while w.get_winner() == SimWorld.NO_WINNER and w.tick < w.siege.assault_end + 2400:
			var old_wave := w.commander.waves
			var batch := 100
			if old_wave < w.commander.wave_count:
				batch = mini(batch, maxi(1, w.commander.next_wave - w.tick))
			runner.start(batch)
			runner.collect()
			if w.cpp_failed or runner.last_tick_count == 0:
				break
			if w.commander.waves > old_wave:
				paid.append(w.commander.spent)
				rolls.append(int(w.commander.ruses.kind))
				wave_ticks.append(w.tick)
				if old_wave == 0:
					assert_eq(_enemy_roster(w), _enemy_roster(reference))
					assert_eq(w.commander.spent, reference.commander.spent)
					assert_eq(w.commander.west_spent, reference.commander.west_spent)
					assert_eq(w.commander.ruses.kind, reference.commander.ruses.kind)
		assert_eq(paid, CASES[i][1])
		assert_eq(rolls, CASES[i][2])
		assert_eq(wave_ticks, [1, 686, 1371])
		assert_false(w.cpp_failed)
		assert_true(runner.live.stopped.is_empty(), runner.live.stopped)
		assert_eq(w.cpp_ticks, w.tick)
		assert_true(w.get_winner() in [0, 1])
		assert_empty(w.validate())
		assert_eq(Verify.verify(state, replay, w, GEN + 11 + i * 2), "")
		assert_true(runner.live.settle(state, w))
		assert_true(state.verified)
		assert_empty(state.audit())
