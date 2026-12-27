extends TestCase
## The actual veteran's inspiring choice travels in the pre-existing reserve and aura
## columns. No mirrored ability or battle balance is needed to admit it.
const RAVEN := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
const WHITE_MILL := "res://tests/sim/fixtures/white_mill_d1_after_salt_road.json"
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Roster = preload("res://src/sim/siege/siege_session_roster.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const HERO := 10
const GEN := 80701


func _state(db: GameDB, mastery := "") -> CampaignState:
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(RAVEN), db, false, true)
	assert_true(state != null and state.verified, CampaignCodec.trouble)
	if state == null:
		return null
	var before := state.gold
	var xp := DataConvert.to_int(PlayerCaptainRoster.squad_row(state, HERO).get("xp"))
	assert_eq(xp, 72, "the recorded veteran earned his experience")
	assert_eq(HeroProgress.level(xp, db.rules.progress), 3)
	assert_empty(state.audit())
	assert_eq(HeroProgress.choose_mastery(state, 1, "inspiring", db), "Only heroes choose a path.")
	assert_eq(state.gold, before)
	if not mastery.is_empty():
		assert_eq(HeroProgress.choose_mastery(state, HERO, mastery, db), "")
		assert_eq(state.gold, before, "a mastery is a choice, not paid equipment")
		assert_eq(
			HeroProgress.choose_mastery(state, HERO, "steady", db),
			"This hero has already chosen a path."
		)
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(restored != null and restored.verified, CampaignCodec.trouble)
	if restored == null:
		return null
	assert_empty(restored.audit())
	var restored_row := PlayerCaptainRoster.squad_row(restored, HERO)
	assert_eq(str(restored_row.get("mastery", "")), mastery, "signed morning retains the choice")
	return restored


func _open(db: GameDB, mastery: String, native: bool, generation: int) -> Array:
	var state := _state(db, mastery)
	if state == null:
		return []
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	assert_eq(replay.rng_seed, 1300)
	var w := BattleSetup.from_replay(db, replay)
	var hero := w.get_squad(w.supplies.deployment[HERO])
	assert_eq(hero.id, 2)
	assert_eq(hero.hero_level, 3)
	var runner := SimRunner.new(w, false)
	if native:
		if not runner.begin_defense(state, generation):
			fail("legal choice refused at launch: " + SiegeRefusal.text())
			return []
	else:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	return [runner, replay, state]


func _morale(runner: SimRunner) -> Array:
	runner.start(runner.world.db.rules.morale.check_ticks)
	runner.collect()
	var world := runner.world
	assert_eq(world.tick, 20)
	assert_empty(world.validate())
	if runner.live != null:
		assert_eq(world.cpp_ticks, 20)
		assert_eq(runner.live.dropped, 0)
		assert_eq(runner.live.stopped, "")
		assert_false(world.cpp_failed)
	var resolves := PackedInt32Array()
	var anchors := PackedVector2Array()
	for ally: SimSquad in world.squads:
		if ally.team == 0:
			resolves.append(ally.resolve)
			anchors.append(ally.anchor)
	return [resolves, anchors]


func test_inspiring_has_the_same_own_and_nearby_ally_morale_as_reference() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var observed: Array = []
	for option: String in ["", "inspiring"]:
		var gd := _open(db, option, false, GEN)
		var native := _open(db, option, true, GEN + observed.size())
		if gd.is_empty() or native.is_empty():
			return
		var oracle := _morale(gd[0] as SimRunner)
		var actual := _morale(native[0] as SimRunner)
		assert_eq(actual, oracle, "all six squads, not just the hero")
		observed.append(actual)
		if option == "inspiring":
			var runner := native[0] as SimRunner
			assert_eq(
				Verify.verify(
					native[2] as CampaignState, native[1] as Replay, runner.world, GEN + 10
				),
				"",
				"replay reproduces the morale checkpoint"
			)
			_finish(runner, native[1] as Replay, native[2] as CampaignState, 1)
	assert_eq(observed[0][0], PackedInt32Array([129, 245, 118, 118, 150, 150]))
	assert_eq(observed[1][0], PackedInt32Array([129, 235, 118, 118, 160, 160]))
	assert_eq(observed[0][1], observed[1][1], "same starting positions")
	print("Inspiring morale: ", observed[0][0], " -> ", observed[1][0])


func _finish(
	runner: SimRunner, replay: Replay, state: CampaignState, winner: int, mastery := "inspiring"
) -> void:
	var w := runner.world
	while w.tick < w.siege.assault_end + 2400 and w.get_winner() == SimWorld.NO_WINNER:
		runner.start(100)
		runner.collect()
		if runner.live.display != null:
			runner.live.take_display(w)
		if runner.last_tick_count <= 0 or w.cpp_failed:
			break
	assert_false(w.cpp_failed)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(runner.live.dropped, 0)
	assert_eq(w.get_winner(), winner, "actual terminal outcome")
	assert_empty(w.validate())
	assert_eq(Verify.verify(state, replay, w, GEN + 11), "", "terminal replay")
	var verification := state.verified
	assert_true(runner.live.settle(state, w), "the owner's terminal receipt must settle")
	assert_eq(state.verified, verification, "settlement preserves the profile's verification flag")
	assert_empty(state.audit())
	var row := PlayerCaptainRoster.squad_row(state, HERO)
	if w.get_winner() == 0:
		var checkpoint := CampaignCodec.decode(CampaignCodec.encode(state), w.db, false, true)
		assert_true(checkpoint != null, CampaignCodec.trouble)
		if checkpoint != null:
			assert_eq(checkpoint.verified, verification)
			assert_true(
				checkpoint.phase in [CampaignState.Phase.NIGHT, CampaignState.Phase.VICTORY]
			)
			row = PlayerCaptainRoster.squad_row(checkpoint, HERO)
	else:
		# Defeats are not reopenable checkpoints by design; the signed morning is retried.
		assert_eq(state.phase, CampaignState.Phase.DEFEAT)
	assert_eq(row.get("mastery"), mastery, "permanent choice stays in the signed roster")
	print(
		"Hero mastery ",
		mastery,
		" terminal: ",
		state.story_id,
		" t",
		w.tick,
		" C++ ticks, winner ",
		w.get_winner(),
		"; settled and replayed"
	)


func test_inspiring_respects_the_existing_veteran_and_single_hero_contract() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _state(db, "inspiring")
	if state == null:
		return
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var hero := world.get_squad(world.supplies.deployment[HERO])
	assert_true(Roster._hero_mastery_fits(hero, world))
	hero.hero_mastery = 999
	assert_false(Roster._hero_mastery_fits(hero, world), "unknown mastery")
	assert_true(SiegeSession._begin_defense(world, GEN + 21, true) == null)
	hero.hero_level = db.rules.heroes.veteran_level - 1
	for choice: int in [HeroProgress.Mastery.INSPIRING, HeroProgress.Mastery.STEADY]:
		hero.hero_mastery = choice
		assert_false(Roster._hero_mastery_fits(hero, world), "not a veteran yet")
		assert_true(SiegeSession._begin_defense(world, GEN + 22, true) == null)
	hero.hero_level = 3
	hero.hero_mastery = HeroProgress.Mastery.UNDECIDED
	world.squads[0].hero_mastery = HeroProgress.Mastery.INSPIRING
	assert_false(world.squads[0].def.has_tag(&"hero"))
	assert_false(Roster._hero_mastery_fits(world.squads[0], world), "ordinary soldier")
	assert_true(SiegeSession._begin_defense(world, GEN + 23, true) == null)
	world.squads[0].hero_mastery = HeroProgress.Mastery.UNDECIDED
	hero.hero_mastery = HeroProgress.Mastery.INSPIRING
	assert_true(Roster._hero_mastery_fits(hero, world))
	world.supplies.deployment.erase(HERO)
	assert_false(Roster._hero_mastery_fits(hero, world), "no permanent roster deployment")
	world.supplies.deployment[HERO] = hero.id
	var second := world.spawn_squad(&"captain", 0, hero.anchor, Vector2.RIGHT, 1)
	assert_true(second != null)
	assert_false(Roster._hero_mastery_fits(hero, world), "ambiguous defending captain")
	assert_true(SiegeSession._begin_defense(world, GEN + 24, true) == null)
	assert_true("roster: captain" in SiegeRefusal.text(), SiegeRefusal.text())


func test_inspiring_prepared_veteran_keeps_choice_after_victory() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	# A signed real carry-over, not a freshly minted XP/treasury or a verified profile.
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(WHITE_MILL), db, false, true)
	assert_true(state != null, CampaignCodec.trouble)
	if state == null:
		return
	assert_false(state.verified)
	var row := PlayerCaptainRoster.squad_row(state, HERO)
	assert_eq(DataConvert.to_int(row.get("xp")), 144)
	assert_eq(HeroProgress.choose_mastery(state, HERO, "inspiring", db), "")
	var old_gold := state.gold
	StoryBot.prepare(db, state)
	assert_true(state.gold <= old_gold, "paid preparations, not a test grant")
	assert_empty(state.audit())
	var saved := CampaignCodec.encode(state)
	state = CampaignCodec.decode(saved, db, false, true)
	assert_true(state != null, CampaignCodec.trouble)
	if state == null:
		return
	assert_eq(PlayerCaptainRoster.squad_row(state, HERO).get("mastery"), "inspiring")
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN + 30):
		fail("prepared inspiring refusal: " + SiegeRefusal.text())
		return
	_finish(runner, replay, state, 0)
	assert_true(state.phase in [CampaignState.Phase.NIGHT, CampaignState.Phase.VICTORY])


func test_steady_choice_is_exactly_the_existing_veteran_passive() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var packet := PackedByteArray()
	var hits: Array = []
	for option: String in ["", "steady"]:
		var gd := _open(db, option, false, GEN + 40)
		var native := _open(db, option, true, GEN + 41 + int(option == "steady"))
		if gd.is_empty() or native.is_empty():
			return
		var runner: SimRunner = native[0]
		var reference: SimRunner = gd[0]
		var actual := _roster_bytes(runner.world)
		assert_false(actual.is_empty())
		if option.is_empty():
			packet = actual
		else:
			assert_true(packet == actual, "explicit Steady must not change the roster packet")
		var native_morale := _morale(runner)
		var gd_morale := _morale(reference)
		assert_eq(native_morale, gd_morale)
		assert_eq(native_morale[0], PackedInt32Array([129, 245, 118, 118, 150, 150]))
		var actual_hit := _steady_melee(runner, native[1] as Replay, true)
		var oracle_hit := _steady_melee(reference, gd[1] as Replay, false)
		assert_false(
			actual_hit.is_empty() or oracle_hit.is_empty(), "actual hero melee is required"
		)
		if actual_hit.is_empty() or oracle_hit.is_empty():
			return
		# The solvers take different routes and need not share critical RNG.
		# Within each solver the choice must change nothing about the actual hit.
		if option.is_empty():
			hits = [actual_hit, oracle_hit]
		else:
			assert_eq(hits, [actual_hit, oracle_hit], "same damage, tick, target and critical")
			print("Steady roster bytes identical: ", actual.size(), "; hero melee C++/GD: ", hits)
			_finish(runner, native[1] as Replay, native[2] as CampaignState, 1, "steady")


func _roster_bytes(w: SimWorld) -> PackedByteArray:
	var works := SiegeSession.Defense.configuration(w, true)
	var templates := SiegeSession.Ring.fresh(w.db, w.rng_seed, w.army_balance, works)
	if templates == null:
		return PackedByteArray()
	templates.attacker_controlled = false
	templates.siege_tuning = w.siege_tuning
	templates.castle_balance = w.castle_balance
	templates.siege.tower_rate = w.siege.tower_rate
	var payload := Roster.capture(w, templates)
	return PackedByteArray() if payload.is_empty() else var_to_bytes(payload)


func _steady_melee(runner: SimRunner, replay: Replay, native: bool) -> Array:
	var w := runner.world
	var hero := w.get_squad(w.supplies.deployment[HERO])
	if native:
		assert_true(runner.live.enable_display(w))
	var enemies := w.allied_squads(1)
	if enemies.is_empty():
		return []
	var soldier_id := hero.members[0].id
	var attack := AttackCommand.create(w.tick + 1, PackedInt32Array([hero.id]), enemies[0].id)
	if not _record_order(runner, replay, attack):
		return []
	while w.tick < 2400 and hero.is_alive() and w.get_winner() == SimWorld.NO_WINNER:
		runner.start(1)
		var events := runner.collect()
		if native:
			events.append_array(runner.live.take_display(w))
		if runner.last_tick_count != 1 or w.cpp_failed:
			break
		for event: SimEvent in events:
			if (
				event.type == SimEvent.Type.HIT
				and event.source_id == soldier_id
				and not event.ranged
			):
				return [w.tick, event.amount, event.target_id, event.critical]
	return []


func _record_order(runner: SimRunner, replay: Replay, command: SimCommand) -> bool:
	if not runner.queue_command(command):
		fail("valid order rejected: %s / %s" % [command.get_kind(), runner.refusal])
		return false
	replay.record(command)
	return true
