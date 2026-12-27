extends TestCase
## A real paid item must not force an otherwise legal story siege off C++.
const Verify = preload("res://tools/act1_defense_replay.gd")
const GEN := 82610
const A = SiegeCommand.Action


func _hero_id(state: CampaignState) -> int:
	for row: Dictionary in state.roster:
		if row.get("kind") == "captain":
			return DataConvert.to_int(row.get("id"))
	return -1


func _morning(db: GameDB, gear: int) -> CampaignState:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	# Prepare exactly the same garrison for all three runs; leave a purse for equipment.
	StoryBot.prepare(db, state, true)
	var gold := state.gold
	if gear != HeroProgress.Gear.NONE:
		assert_eq(HeroProgress.equip(state, _hero_id(state), gear, db), "")
		assert_eq(state.gold, gold - HeroProgress.gear_cost(db, gear))
	assert_true(state.verified)
	assert_empty(state.audit())
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(restored != null and restored.verified)
	return restored


func _send_order(runner: SimRunner, replay: Replay, cmd: SimCommand) -> void:
	if runner.queue_command(cmd):
		replay.record(cmd)
	else:
		fail("valid order rejected: %s / %s" % [cmd.get_kind(), runner.refusal])


func _first_hit(runner: SimRunner, replay: Replay, hero: SimSquad, native: bool) -> Array:
	var w := runner.world
	var soldier_id := hero.members[0].id
	var target_id := -1
	for tick in range(1, 2401):
		if tick == 2:
			var enemy := w.allied_squads(1)
			if not enemy.is_empty():
				target_id = enemy[0].id
				_send_order(
					runner,
					replay,
					AttackCommand.create(tick, PackedInt32Array([hero.id]), target_id)
				)
		if tick == 45:
			_send_order(
				runner, replay, SiegeCommand.create(tick, A.OPEN_GATE, w.siege.fortress.gate_index)
			)
		runner.start(1)
		var events := runner.collect()
		if native:
			events.append_array(runner.live.take_display(w))
		if w.cpp_failed or w.tick != tick:
			break
		for event: SimEvent in events:
			if (
				event.type == SimEvent.Type.HIT
				and event.source_id == soldier_id
				and not event.ranged
			):
				return [event.amount, tick, event.target_id, event.critical]
		if not hero.is_alive() or w.get_winner() != SimWorld.NO_WINNER:
			break
	fail("no actual melee hit by the hero, target squad %d at tick %d" % [target_id, w.tick])
	return []


func _play(gear: int, native: bool, finish := false) -> Array:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _morning(db, gear)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	assert_eq(replay.rng_seed, 1026)
	var w := BattleSetup.from_replay(db, replay)
	var hero := w.get_squad(_hero_id(state))
	assert_true(hero != null and hero.def.id == &"captain")
	assert_eq(hero.hero_gear, gear)
	var runner := SimRunner.new(w, false)
	if native:
		if not runner.begin_defense(state, GEN):
			fail("paid morning refused: " + SiegeRefusal.text())
			return []
		assert_true(runner.live.enable_display(w))
	else:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var hit := _first_hit(runner, replay, hero, native)
	if finish and not hit.is_empty():
		_finish(runner, replay, state)
	return hit


func _finish(runner: SimRunner, replay: Replay, state: CampaignState) -> void:
	var w := runner.world
	while w.tick < w.siege.assault_end + 2400 and w.get_winner() == SimWorld.NO_WINNER:
		runner.start(100)
		runner.collect()
		runner.live.take_display(w)
		if runner.last_tick_count <= 0 or w.cpp_failed:
			break
	assert_false(w.cpp_failed)
	assert_eq(w.cpp_ticks, w.tick)
	assert_true(w.get_winner() in [0, 1], "the owner reached a real terminal outcome")
	assert_empty(w.validate())
	assert_eq(Verify.verify(state, replay, w, GEN + 1), "")
	assert_true(runner.live.settle(state, w))
	assert_empty(state.audit())
	assert_true(state.verified)
	var found := false
	for row: Dictionary in state.roster:
		if row.get("kind") == "captain":
			found = true
			assert_eq(row.get("gear"), HeroProgress.Gear.SWORD)
	assert_true(found, "paid gear stayed on the hero after settlement")
	print(
		"Paid sword terminal: ",
		w.tick,
		" native ticks; winner ",
		w.get_winner(),
		"; verified replay and settlement"
	)


func test_paid_officer_sword_works_in_actual_melee_and_settlement() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var unsworded := _play(HeroProgress.Gear.NONE, true)
	var reference := _play(HeroProgress.Gear.SWORD, false)
	var sworn := _play(HeroProgress.Gear.SWORD, true, true)
	if sworn.is_empty() or unsworded.is_empty() or reference.is_empty():
		return
	# The older solver and the native commander may reach their target at
	# different ticks. Compare damage to the same noncritical target, not movement.
	assert_eq(sworn[0], reference[0], "the actual paid sword damage equals the GDScript oracle")
	assert_eq(sworn.slice(2), reference.slice(2), "same target and critical result")
	print(
		"Paid hero sword: native control ",
		unsworded,
		"; native sword ",
		sworn,
		"; GD sword ",
		reference
	)
	assert_eq(sworn.slice(1), unsworded.slice(1), "same hit at the same tick, target and critical")
	assert_true(
		DataConvert.to_int(sworn[0]) > DataConvert.to_int(unsworded[0]),
		"paid sword deals more damage"
	)


func test_other_hero_items_and_a_nonhero_sword_are_not_admitted() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for gear: int in [HeroProgress.Gear.VEST, HeroProgress.Gear.SEAL]:
		var state := _morning(db, gear)
		assert_true(CampaignBattle.begin(state, false))
		var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		assert_false(SimRunner.new(w, false).begin_defense(state, GEN))
		assert_true("roster: captain" in SiegeRefusal.text(), SiegeRefusal.text())
	var state := _morning(db, HeroProgress.Gear.NONE)
	var gold := state.gold
	var nonhero_id := DataConvert.to_int(state.roster[0]["id"])
	assert_false(HeroProgress.equip(state, nonhero_id, HeroProgress.Gear.SWORD, db).is_empty())
	assert_eq(state.gold, gold, "the illegal purchase costs nothing")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var hero := world.get_squad(_hero_id(state))
	hero.hero_gear = 999
	assert_true(SiegeSession._begin_defense(world, GEN, true) == null)
	hero.hero_gear = HeroProgress.Gear.NONE
	assert_false(world.squads[0].def.has_tag(&"hero"))
	world.squads[0].hero_gear = HeroProgress.Gear.SWORD
	assert_true(SiegeSession._begin_defense(world, GEN, true) == null)
	assert_true("roster:" in SiegeRefusal.text(), SiegeRefusal.text())
