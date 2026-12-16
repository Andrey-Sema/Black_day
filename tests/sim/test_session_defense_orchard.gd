extends TestCase
## Four officers, two deployment waves and one replayed campaign.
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


func test_orchard_formation_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "tarn_orchards")
	var expected := _story_profile(db, "tarn_orchards")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 41319)
	assert_eq(d.oaths, AssaultDirector.Oath.DOUBLE_FRONT | AssaultDirector.Oath.DREAD)
	assert_eq(d.escalation, 30)
	assert_eq(w.siege.incidents.barn_gold, 1403)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	d.oaths = AssaultDirector.Oath.DOUBLE_FRONT
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	d.oaths = AssaultDirector.HARD_OATHS
	w.front.objective = "sortie"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "hold"
	w.siege.incidents.barn_bandits = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_bandits = false
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Tarn Orchards not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Tarn Orchards mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.main_section, 8)
				assert_eq(d.spent, 5260)
				assert_eq(d.west_spent, 2435)
				assert_eq(
					d.captain_kinds,
					[&"shield_captain", &"drill_captain", &"shield_captain", &"shield_captain"]
				)
				assert_eq(d.captain_waves, PackedInt32Array([0, 0, 1, 1]))
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
				assert_eq(w.get_squad(27).def.id, &"wight")
				assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
				assert_eq(d.ruses.machines, PackedInt32Array([11, 12, 13, 14, 15]))
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.W)
				assert_eq(d.spent, 10510)
				assert_eq(d.west_spent, 4835)
				assert_eq(w.get_squad(42).escort_id, 41)
				assert_eq(w.get_squad(44).escort_id, 43)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.NONE)
				assert_true(d.ruses.machines.is_empty())
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.CLOVER)
				assert_eq(d.spent, 14240)
				assert_eq(d.west_spent, 7520)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.RESERVE)
				assert_eq(d.ruses.reserve_gold, 1602)
				assert_eq(d.ruses.reserve_at, 1731)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1729)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_orchard_gate_changes_purchases_and_reaches_the_reserve() -> void:
	# In the control the day ends just before the release. An actual player
	# order keeps this battle alive; do not edit the clock or any actor.
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "tarn_orchards")
	var expected := _story_profile(db, "tarn_orchards")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Tarn Orchards gate not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	var order := SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, 9)
	var packet := preload("res://src/core/siege_live_orders.gd").encode(w, owner, order)
	assert_eq(packet, PackedInt64Array([SiegeSession.Command.OPEN, 9]))
	assert_true(w.queue_command(order))
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step(packet) or rec.capture(w, GEN) != owner.snapshot():
			fail("Tarn Orchards gate mismatch at tick %d" % tick)
			return
		packet = PackedInt64Array()
		if tick == 1:
			assert_eq(w.commander.spent, 5245)
		if tick == 1730:
			assert_eq(w.commander.spent, 14160)
			assert_eq(w.commander.ruses.reserve_gold, 1653)
		if tick == 1731:
			assert_eq(w.commander.spent, 15790)
			assert_eq(w.commander.ruses.reserve_gold, 0)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1778)
	assert_eq(w.commander.spent, 15790)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
