extends TestCase
## Garrison ranks are paid in renown through the real story profile. No runtime
## armor is granted by the test; the campaign's own contracts construct it.
const Play = preload("res://tools/act1_play.gd")
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const SCENE := "bellfoundry"
const GENERATION := 93410


func _start(db: GameDB, rank: int) -> CampaignState:
	var profile := Play.new(db)._story_from_predecessor(SCENE)
	assert_eq(profile.renown(db.rules.keep, db.story), 6)
	for step in rank:
		assert_true(profile.upgrade_keep(db.rules.keep, db.story, "garrison"))
	var state := profile.prepare(db, SCENE)
	assert_true(state != null)
	assert_eq(KeepWorks.rank(state.keep, "garrison"), rank)
	return state


func _signed(db: GameDB, state: CampaignState) -> CampaignState:
	assert_empty(state.audit())
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(restored != null and restored.verified)
	return restored


func _staff(state: CampaignState, db: GameDB) -> void:
	for building: String in ["house", "market", "smithy"]:
		if not state.working(building):
			assert_eq(state.build(db, building), "")
	for slot in state.town_rules.smithy_crew_cap - state.smithy_crew:
		assert_eq(CampaignSmithy.crew(state, 1), "")
	assert_true(CampaignSmithy.full(state))


func _launch(
	db: GameDB, state: CampaignState, generation: int, expected: int, raid := false
) -> SimRunner:
	assert_true(CampaignBattle.begin(state, raid))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	assert_eq(w.supplies.armor, expected)
	assert_eq(w.supplies.keep_armor, 1 if KeepWorks.rank(state.keep, "garrison") == 3 else 0)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, generation):
		fail("legal armor refused: " + SiegeRefusal.text())
		return null
	assert_eq(runner.live.owner.snapshot(), Checked.new().capture(w, generation))
	runner.start(1)
	runner.collect()
	assert_eq(w.cpp_ticks, 1)
	assert_false(w.cpp_failed)
	return runner


func test_paid_rank_three_and_staffed_forge_admit_with_separate_armor() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for rank: int in [2, 3]:
		for full: bool in [false, true]:
			var state := _start(db, rank)
			if full:
				_staff(state, db)
			state = _signed(db, state)
			var armor := int(rank == 3) + (2 if full else 0)
			var r := _launch(db, state, GENERATION + rank * 2 + int(full), armor)
			if r != null:
				var encoded := Town.armor_word(r.world)
				assert_eq(encoded, armor if rank == 2 else 33 + (16 if full else 0))


func test_paid_garrison_armor_survives_a_forge_loss_and_paid_rebuild() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _start(db, 3)
	_staff(state, db)
	var before := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(before.supplies.armor, 3)
	# A controlled test of the loss receipt, not a claim that this seed shelled
	# the smithy in its natural playthrough. Armor already issued is not revoked.
	var destroyed := 0
	for b: SiegeBuilding in before.siege.works.buildings:
		if b.kind == "smithy":
			b.hp = 0
			destroyed += 1
	assert_eq(destroyed, 1)
	assert_eq(before.supplies.armor, 3)
	state.fort = CampaignFort.snapshot(before.siege)
	CampaignBuildings.carry_damage(state, before.siege)
	assert_false(state.working("smithy"))
	assert_eq(state.smithy_crew, 0)
	_launch(db, _signed(db, state), GENERATION + 20, 1)
	_staff(state, db)
	_launch(db, _signed(db, state), GENERATION + 21, 3)


func test_paid_garrison_armor_replays_and_survives_real_dawn() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.release_0417(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _start(db, 3)
	StoryBot.prepare(db, state)
	state = _signed(db, state)
	assert_true(CampaignSmithy.full(state))
	var r := _launch(db, state, GENERATION + 30, 3)
	if r == null:
		return
	var w := r.world
	var replay := CampaignBattle.scenario(state, db)
	var note := Play.new(db)._run(r, w.siege.assault_end + Play.SLACK_TICKS, null, null, null)
	assert_eq(note, "")
	assert_true(not w.cpp_failed and w.cpp_ticks == w.tick)
	assert_true(w.get_winner() == 0, "fixture must hold to exercise the next day")
	assert_eq(Verify.verify(state, replay, w, GENERATION + 31), "")
	var forge_hp := -1
	for site: SiegeBuilding in w.siege.works.buildings:
		if site.kind == "smithy":
			forge_hp = site.hp
	assert_eq(forge_hp, 0, "the actual siege destroyed the formerly staffed smithy")
	assert_true(r.live.settle(state, w))
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	assert_eq(state.building_count("smithy"), 0)
	assert_eq(state.smithy_crew, 0)
	assert_empty(state.audit())
	assert_true(state.advance())
	assert_eq(state.day, 2)
	assert_true(state.verified)
	var armor := 1 + (2 if CampaignSmithy.full(state) else 0)
	print(
		(
			"Garrison proof: day 1 held at %d, smithy HP %d, replay/settle; day 2 armor = %d"
			% [w.tick, forge_hp, armor]
		)
	)
	assert_eq(armor, 1)
	_launch(db, _signed(db, state), GENERATION + 32, armor)
	_staff(state, db)
	_launch(db, _signed(db, state), GENERATION + 33, 3)


func test_host_refuses_malformed_garrison_armor_provenance() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _start(db, 3)
	assert_true(CampaignBattle.begin(state, false))
	for raw: Variant in [-1, 0, 1.5, 2, 11, INF]:
		var replay := CampaignBattle.scenario(state, db)
		var payload: Dictionary = replay.setup["campaign"]
		payload[BattleSupplies.KEEP_ARMOR] = raw
		var w := BattleSetup.from_replay(db, replay)
		assert_false(Town.fits(w), "bad provenance: %s" % raw)
	var unsupported := CampaignBattle.scenario(state, db)
	(unsupported.setup["campaign"] as Dictionary)["armor"] = 3
	var phantom := BattleSetup.from_replay(db, unsupported)
	assert_false(Town.fits(phantom), "no workshop may not grant the forge's armor")


# gdlint: disable=function-arguments-number
class ArmorPacket:
	extends RefCounted
	var real: Object = ClassDB.instantiate(&"NativeSiegeSession")
	var observed := PackedFloat64Array()
	var column := -1
	var word: float = 0.0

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
		observed = directives.duplicate()
		if column >= 0:
			observed[column] = word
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
			observed
		)


func _bootstrap(
	db: GameDB, replay: Replay, candidate: ArmorPacket, generation: int, legacy := false
) -> SiegeSession:
	const Director = preload("res://src/sim/siege/siege_session_director.gd")
	var source := BattleSetup.from_replay(db, replay)
	var works := SiegeSession.Defense.configuration(source, true)
	assert_false(works.is_empty())
	var templates := SiegeSession.Ring.fresh(db, source.rng_seed, source.army_balance, works)
	templates.attacker_controlled = false
	templates.siege_tuning = source.siege_tuning
	templates.castle_balance = source.castle_balance
	templates.siege.tower_rate = source.siege.tower_rate
	var captured := SiegeSession.Roster.capture(source, templates)
	assert_false(captured.is_empty())
	if legacy:
		# Only the armor wire scalar may differ for this identical source.
		source.supplies.keep_armor = 0
		source.supplies.armor = 0
	captured["wave_templates"] = Director.roster(source, templates, captured.roster as Array)
	return SiegeSession._launch(
		candidate, templates, generation, source.siege.assault_end, works, captured, source
	)


func test_native_armor_word_rejects_bad_tags_fractions_and_phantom_forge() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _start(db, 3)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var tagged := ArmorPacket.new()
	var legacy := ArmorPacket.new()
	assert_true(_bootstrap(db, replay, tagged, GENERATION + 40) != null)
	assert_true(_bootstrap(db, replay, legacy, GENERATION + 41, true) != null)
	assert_eq(tagged.observed.size(), legacy.observed.size())
	var differing := PackedInt32Array()
	for i in tagged.observed.size():
		if tagged.observed[i] != legacy.observed[i]:
			differing.append(i)
	assert_eq(differing.size(), 1)
	if differing.size() != 1:
		return
	var column := differing[0]
	assert_eq(tagged.observed[column], 33.0)
	assert_eq(legacy.observed[column], 0.0)
	for word: float in [3.0, 32.0, 33.5, 43.0, 48.0, 49.0, 59.0, INF]:
		var malformed := ArmorPacket.new()
		malformed.column = column
		malformed.word = word
		SiegeRefusal.clear()
		assert_true(_bootstrap(db, replay, malformed, GENERATION + 42) == null)
		assert_true(
			"native bootstrap" in SiegeRefusal.text(), "wire %s: %s" % [word, SiegeRefusal.text()]
		)


func test_native_incoming_damage_uses_the_extra_armor_with_or_without_forge() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.director.challenge_budget_percent = Lean.OLD_PURSE.duplicate()
	for staffed: bool in [false, true]:
		var control := _start(db, 2)
		var paid := _start(db, 3)
		if staffed:
			_staff(control, db)
			_staff(paid, db)
		var base := 2 if staffed else 0
		var a := _launch(db, _signed(db, control), GENERATION + 51, base)
		var b := _launch(db, _signed(db, paid), GENERATION + 52, base + 1)
		if a == null or b == null:
			return
		assert_true(
			_first_difference_is_one(a, b, base), "armor candidate %d→%d" % [base, base + 1]
		)


func _first_difference_is_one(a: SimRunner, b: SimRunner, before: int) -> bool:
	for step in 2400:
		a.start(1)
		b.start(1)
		a.collect()
		b.collect()
		if a.world.cpp_failed or b.world.cpp_failed:
			return false
		for actor: SimUnit in a.world.units:
			if actor.team != 0:
				continue
			var matched := b.world.get_unit(actor.id)
			if matched == null or actor.hp == matched.hp:
				continue
			if actor.max_hp != matched.max_hp or matched.hp - actor.hp != 1:
				return false
			print(
				(
					"Garrison incoming armor %d→%d: actor %d HP %d→%d at tick %d"
					% [before, before + 1, actor.id, actor.hp, matched.hp, a.world.tick]
				)
			)
			return true
	return false
