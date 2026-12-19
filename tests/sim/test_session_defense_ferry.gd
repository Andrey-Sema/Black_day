extends TestCase
## Ferrymen Bank: independently check the refugees and the optional trip for gold.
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


func test_ferry_fog_evacuation_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "ferrymen_bank")
	var expected := _story_profile(db, "ferrymen_bank")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 40334)
	assert_eq(d.escalation, 27)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 1004)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "fog"
	assert_eq(w.water.areas.size(), 4)
	var saved := w.water.areas[0]
	w.water.areas[0] = saved.grow(-1)
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water.areas[0] = saved
	w.front.objective = "gates"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "evacuate"
	w.siege.incidents.barn_bandits = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_bandits = false
	w.siege.incidents.barn_spot.x += 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_spot = SiegeIncidents.barn_point(w)
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Ferrymen Bank not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Ferrymen Bank mismatch at tick %d" % tick)
			return
		assert_false(w.siege.incidents.barn_taken)
		match tick:
			1:
				assert_eq(w.get_squad(33).def.id, &"refugees")
				assert_eq(w.get_squad(34).def.id, &"refugees")
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
				assert_eq(d.captain_kinds, [&"drill_captain", &"shield_captain"])
				assert_eq(d.spent, 3800)
				assert_eq(d.west_spent, 1825)
			494:
				assert_eq(w.front.evacuated, 0)
			495:
				assert_eq(w.front.evacuated, 2)
			585:
				assert_eq(w.front.evacuated, 12)
				assert_eq(w.supplies.found_gold, 0)
			598:
				assert_eq(w.front.evacuated, 15)
			599:
				assert_eq(w.front.evacuated, 16)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
			1371:
				assert_eq(d.spent, 11540)
				assert_eq(d.west_spent, 5950)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1758)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.evacuated, 16)
	assert_eq(r.barn_taken, false)
	var bad := r.duplicate(true)
	bad.winner = 0
	bad.evacuated = w.front.front_rules.evacuate_required - 1
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_false(Day.DefenseDay._camp(terminal, bad, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_ferry_purse_is_reachable_once_through_the_open_ford() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "ferrymen_bank")
	var expected := _story_profile(db, "ferrymen_bank")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var inc := w.siege.incidents
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Ferrymen ride not admitted")
		return
	var owner := day.session
	var rec := Recorder.new()
	var captain := w.get_squad(10)
	var by_gate := w.siege.fortress.gate_index
	assert_eq(captain.def.id, &"captain")
	assert_eq(inc.barn_spot, Vector2(2070, 1618))
	var ride := MoveCommand.create(2, PackedInt32Array([captain.id]), inc.barn_spot)
	var walk := PackedInt64Array([SiegeSession.Command.MOVE, captain.id, 2070, 1618])
	for tick in range(1, w.siege.assault_end + 1):
		var packet := PackedInt64Array()
		if tick == 1:
			assert_true(
				w.queue_command(SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, by_gate))
			)
			packet = PackedInt64Array([SiegeSession.Command.OPEN, by_gate])
		if tick == 2:
			assert_true(w.queue_command(ride))
			packet = walk
		w.step()
		if not owner.step(packet) or rec.capture(w, GEN) != owner.snapshot():
			fail("Ferrymen ride mismatch at %d" % tick)
			return
		if tick == 509 or tick == 510:
			# The sighted target is an active camp tent, not an advancing machine.
			assert_eq(bool(captain.talk_flags & BattleTalk.SEEN_ENGINE), tick == 510)
		# The purse and an independent Lucky Find have separate rolls.
		if tick == 1382 or tick == 1383:
			assert_eq(w.supplies.found_gold, 1113 if tick == 1383 else 1004)
			assert_eq(inc.find_ready_at, 1383 + SiegeIncidents.FIND_COOLDOWN if tick == 1383 else 0)
		if tick == 584 or tick == 585:
			assert_eq(w.front.evacuated, 12)
			assert_eq(inc.barn_taken, tick == 585)
			assert_eq(w.supplies.found_gold, 1004 if tick == 585 else 0)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1838)
	assert_eq(w.front.evacuated, 16)
	assert_eq(w.supplies.found_gold, 1113)
	assert_eq(owner.frame().commands, 2)
	var receipt: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(receipt.barn_taken, true)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_reed_escorts_and_evacuation() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "reed_refuge")
	var expected := _story_profile(db, "reed_refuge")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 43334)
	assert_eq(d.escalation, 34)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_eq(w.water.areas.size(), 4)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "fog"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "night"
	for i in 4:
		var region := w.water.areas[i]
		w.water.areas[i] = region.grow(-1.0)
		assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
		w.water.areas[i] = region
	w.front.objective = "hold"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "evacuate"
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Reed Refuge not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Reed Refuge mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.spent, 6340)
				assert_eq(d.west_spent, 3090)
				for id: int in [52, 53]:
					assert_eq(w.get_squad(id).def.id, &"refugees")
					assert_eq(w.get_squad(id).members.size(), 8)
			520:
				assert_eq(w.front.evacuated, 5)
			598:
				assert_eq(w.front.evacuated, 15)
			600:
				assert_eq(w.front.evacuated, 16)
			686:
				assert_eq(d.spent, 12670)
				assert_eq(d.west_spent, 5690)
				assert_eq(
					d.captain_kinds,
					[&"drill_captain", &"drill_captain", &"drill_captain", &"shield_captain"]
				)
				for id: int in [15, 17, 59, 61]:
					assert_eq(w.get_squad(id).escort_id, id - 1)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 3419)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.evacuated, 16)
	assert_eq(r.raised, 16)
	assert_false(r.has("barn_taken"))
	for key: String in ["evacuated", "raised"]:
		var corrupt := r.duplicate(true)
		corrupt[key] = -1
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
		assert_true(day._army(world, r))
		assert_true(Day._fort(world, r))
		assert_false(Day.DefenseDay.restore(world, corrupt, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
