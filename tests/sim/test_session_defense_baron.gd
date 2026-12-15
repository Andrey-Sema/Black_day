extends "res://tests/sim/defense_scene_case.gd"
## The Baron is a required objective but not an immediate-victory commander.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 33039


func _story_profile(db: GameDB, mission: String) -> StoryProfile:
	const Veteran = preload("res://tests/sim/test_session_defense_pale.gd")
	var p := StoryProfile.new()
	p.completed = PackedStringArray(Veteran.predecessors(mission))
	if p.prepare(db, mission) == null:
		return null
	p = StoryCodec.decode(StoryCodec.encode(p), db)
	if p == null or not CampaignBattle.begin(p.battle, false):
		return null
	return p


func test_baron_day_and_identified_receipt() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "orchard_camp")
	var expected := _story_profile(db, "orchard_camp")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 11582)
	assert_eq(w.siege.incidents.barn_gold, 1365)
	assert_true(SiegeSession.Defense.Baron.fits(w))
	assert_true(SiegeSession.Defense.configuration(w).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "rain"
	w.front.boss_kind = &"imperial_marshal"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.boss_kind = &"baron_general"
	w.front.objective = "commander"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "boss"
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Orchard Camp not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Orchard Camp mismatch at tick %d" % tick)
			return
		if tick in [1, 686, 1371]:
			assert_eq(w.front.boss_squad, 13)
			assert_eq(w.commander.spent, {1: 2585, 686: 5255, 1371: 7930}[tick])
			assert_eq(w.commander.west_spent, {1: 1150, 686: 2460, 1371: 3980}[tick])
			assert_true(w.commander.captain_kinds.is_empty())
		if tick in [1, 1047, 1400, 3030]:
			var chief := w.get_squad(13)
			assert_eq(chief.def.id, &"baron_general")
			assert_eq(chief.members[0].hp, {1: 871, 1047: 869, 1400: 852, 3030: 477}[tick])
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 3030)
	assert_eq(w.get_winner(), 1)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.boss_squad, 13)
	assert_eq(r.boss_fell, false)
	assert_false(r.has("evacuated"))
	for key: String in ["boss_squad", "boss_fell", "winner"]:
		var broken := r.duplicate(true)
		broken[key] = {"boss_squad": 14, "boss_fell": true, "winner": 0}[key]
		var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
		assert_true(Day._fort(terminal, r))
		assert_false(Day.DefenseDay.restore(terminal, broken, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_orchard_scene() -> void:
	await _play_day("orchard_camp", "Orchard Camp", 3030, 1400)
	await frames(3)


func test_baron_gates_at_purchase() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	for gate: int in [9, 16, 49, 57, 65]:
		var p := _story_profile(db, "orchard_camp")
		var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
		var day := Day.new()
		if not day.begin(p.battle, db, GEN):
			fail("Orchard Camp refused")
			return
		assert_true(w.queue_command(SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, gate)))
		var rec := Recorder.new()
		for tick in range(1, 687 if gate == 16 else 6):
			var cmd := PackedInt64Array()
			if tick == 1:
				cmd = PackedInt64Array([SiegeSession.Command.OPEN, gate])
			w.step()
			if not day.session.step(cmd) or rec.capture(w, GEN) != day.session.snapshot():
				fail("Orchard gate %d mismatch at tick %d" % [gate, tick])
				return
			if gate == 16 and tick in [1, 686]:
				assert_eq(w.commander.main_section, 16)
				assert_eq(w.commander.plan.kind, 11 if tick == 1 else 2)
				assert_eq(w.commander.spent, 2665 if tick == 1 else 5285)
