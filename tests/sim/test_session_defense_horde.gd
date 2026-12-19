extends TestCase
## Horde posts on the dry double perimeter.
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


func test_burnt_shields_on_dry_perimeter() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "burnt_gatehouse")
	var expected := _story_profile(db, "burnt_gatehouse")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 49728)
	assert_eq(w.commander.escalation, 28)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_eq(w.front.layout, "double")
	assert_eq(w.front.visibility(), 1.0)
	assert_eq(w.front.faction_id, "horde")
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "wind"
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	for mission: String in ["snowbound_road", "ashwatch_pass"]:
		var other := _story_profile(db, mission)
		var ow := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
		assert_false(Day.new().begin(other.battle, db, GEN, w))
		assert_false(Day.new().begin(p.battle, db, GEN, ow))
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Burnt Gatehouse not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Burnt Gatehouse mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(w.commander.spent, 6415)
				assert_eq(w.commander.west_spent, 3155)
				assert_eq(w.commander.captain_kinds, [&"shield_captain", &"shield_captain"])
				for id: int in [15, 17]:
					assert_eq(w.get_squad(id).escort_id, id - 1)
				assert_eq(w.get_squad(26).assault_lane, 11)
			304:
				assert_eq(w.siege.fortress.gates[3].hp, 1186)
			674:
				assert_eq(w.siege.fortress.gates[3].hp, 0)
				assert_true(w.front.objective_met(w))
			1531, 1535:
				assert_eq(w.siege.fortress.gates[0].hp, 3 if tick == 1531 else 0)
				assert_true(w.front.objective_met(w))
			686:
				assert_eq(w.commander.spent, 11105)
				assert_eq(w.commander.west_spent, 5380)
				assert_eq(w.get_squad(60).assault_lane, 5)
			1268, 1269, 1388, 1389, 1500:
				var digger := w.get_squad(26)
				assert_eq(digger.tunnel_ready, 0 if tick < 1269 else 1389)
				assert_eq(digger.tunnel_open, tick >= 1389)
				assert_false(w.get_squad(60).tunnel_open)
				if tick == 1500:
					assert_true(digger.anchor.x < 1091.0)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1717)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("raised"))
	assert_false(r.has("barn_taken"))
	assert_eq(r.walls[9], 0)
	assert_eq(r.walls[16], 1190)
	assert_eq(r.walls[61], 0)
	var false_win := r.duplicate(true)
	false_win.winner = 0
	false_win.walls[16] = 0
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_true(Day._fort(terminal, false_win))
	assert_false(terminal.front.objective_met(terminal))
	assert_false(Day.DefenseDay.restore(terminal, false_win, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_hearth_well_and_four_captains() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "hearthward")
	var expected := _story_profile(db, "hearthward")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 50319)
	assert_eq(w.commander.escalation, 30)
	assert_eq(w.siege.incidents.barn_gold, 1386)
	assert_eq(w.front.layout, "double")
	assert_eq(w.front.visibility(), 1.0)
	assert_eq(w.front.faction_id, "horde")
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "winter"
	w.siege.incidents.barn_gold = 0
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 1386
	for mission: String in ["tarn_orchards", "burnt_gatehouse"]:
		var other := _story_profile(db, mission)
		var ow := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
		assert_false(Day.new().begin(other.battle, db, GEN, w))
		assert_false(Day.new().begin(p.battle, db, GEN, ow))
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Hearthward not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Hearthward mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(w.commander.spent, 6455)
				assert_eq(w.commander.west_spent, 3155)
				assert_eq(
					w.commander.captain_kinds,
					[&"war_captain", &"war_captain", &"war_captain", &"war_captain"]
				)
				for id: int in [15, 17]:
					assert_eq(w.get_squad(id).escort_id, id - 1)
				assert_eq(w.get_squad(26).assault_lane, 11)
			764, 1204:
				var id := 40 if tick == 764 else 25
				assert_eq(w.get_squad(id).assault_lane, 61 if tick == 764 else 11)
				assert_eq(w.get_squad(id).order_point, w.front.well_point(w))
			686:
				for id: int in [54, 56]:
					assert_eq(w.get_squad(id).escort_id, id - 1)
				assert_eq(w.commander.spent, 12910)
				assert_eq(w.commander.west_spent, 5380)
				assert_eq(w.get_squad(65).assault_lane, 11)
			1271, 1272, 1391, 1392, 1500:
				var digger := w.get_squad(26)
				assert_eq(digger.tunnel_ready, 0 if tick < 1272 else 1392)
				assert_eq(digger.tunnel_open, tick >= 1392)
				assert_false(w.get_squad(65).tunnel_open)
				if tick == 1500:
					assert_true(digger.anchor.x < 1100.0)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1517)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("raised"))
	assert_false(r.barn_taken as bool)
	assert_eq(r.well_taint, 0)
	assert_false(r.well_lost as bool)
	var broken := r.duplicate(true)
	broken.well_lost = true
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_false(Day.DefenseDay.restore(terminal, broken, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_citadel_ram_is_an_objective_not_an_instant_win() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "dawn_citadel")
	var expected := _story_profile(db, "dawn_citadel")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 50713)
	assert_eq(w.commander.escalation, 31)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_eq(w.front.objective, "boss")
	assert_eq(w.front.boss_engine, -1)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.boss_kind = &"grave_lord"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.boss_kind = &"ogre_ram"
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	for mission: String in ["hearthward", "burnt_gatehouse"]:
		var other := _story_profile(db, mission)
		var ow := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
		assert_false(Day.new().begin(other.battle, db, GEN, w))
		assert_false(Day.new().begin(p.battle, db, GEN, ow))
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Dawn Citadel not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Dawn Citadel mismatch at tick %d" % tick)
			return
		if tick == 1:
			assert_eq(w.commander.spent, 6695)
			assert_eq(w.commander.west_spent, 3155)
			for id: int in [15, 17]:
				assert_eq(w.get_squad(id).escort_id, id - 1)
		if tick == 1370:
			assert_true(w.siege.fortress.segment(13).captured)
			assert_eq(EnemyBattery.wanted(w, w.commander), 0)
		if tick == 1371:
			assert_eq(w.commander.spent, 16420)
			assert_eq(w.siege.get_machine(28).profile.id, &"ladder")
		assert_eq(w.front.boss_engine, 9)
		assert_eq(w.front.objective_met(w), tick >= 926)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1725)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	var boss: PackedInt64Array = r.boss_engine
	assert_eq(boss[0], 9)
	assert_eq(boss[2], 7)
	assert_eq(boss[3], 0)
	assert_eq(boss[4], SiegeMachine.State.DESTROYED)
	for variant: int in [0, 1, 2, 3]:
		var broken := r.duplicate(true)
		var ram := boss.duplicate()
		match variant:
			0:
				ram[0] -= 1
			1:
				ram[1] = &"ladder".hash()
			2:
				ram[3] = 114
				ram[4] = SiegeMachine.State.WORK
				broken.winner = 0
			3:
				ram[4] = SiegeMachine.State.APPROACH
		broken.boss_engine = ram
		var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
		assert_true(Day._fort(terminal, r))
		assert_false(Day.DefenseDay.restore(terminal, broken, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_bank_ram_night_and_no_officer_company() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "hollow_bank")
	var expected := _story_profile(db, "hollow_bank")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 12159)
	assert_eq(w.commander.escalation, 17)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_eq(w.front.objective, "boss")
	assert_eq(w.front.boss_engine, -1)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	assert_eq(w.front.visibility(), 0.71)
	assert_false(w.commander.hard)
	assert_eq(w.commander.oaths, 0)
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "night"
	var water := w.water.areas.pop_back() as Rect2
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water.areas.append(water)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	for mission: String in ["dawn_citadel", "hearthward"]:
		var other := _story_profile(db, mission)
		var ow := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
		assert_false(Day.new().begin(other.battle, db, GEN, w))
		assert_false(Day.new().begin(p.battle, db, GEN, ow))
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Hollow Bank not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Hollow Bank mismatch at tick %d" % tick)
			return
		assert_eq(w.front.boss_engine, 7)
		assert_eq(w.front.objective_met(w), tick >= 827)
		assert_true(w.commander.captain_kinds.is_empty())
		match tick:
			1, 686, 1371:
				assert_eq(w.commander.spent, {1: 2665, 686: 5580, 1371: 8495}[tick])
				assert_eq(w.commander.west_spent, {1: 1365, 686: 2695, 1371: 4025}[tick])
			654:
				assert_eq(w.siege.fortress.segment(49).hp, 0)
			1990, 1991, 2110, 2111:
				var dig := w.get_squad(36)
				assert_eq(dig.assault_lane, 11)
				assert_eq(dig.tunnel_ready, 0 if tick == 1990 else 2111)
				assert_eq(dig.tunnel_open, tick >= 2111)
				assert_false(w.get_squad(53).tunnel_open)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2592)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	var ram: PackedInt64Array = r.boss_engine
	assert_eq(ram[0], 7)
	assert_eq(ram[4], SiegeMachine.State.DESTROYED)
	assert_false(r.has("barn_taken"))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_bank_opening_changes_second_wave_shape() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var profile := _story_profile(db, "hollow_bank")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var day := Day.new()
	if not day.begin(profile.battle, db, GEN):
		fail("Hollow Bank not admitted")
		return
	assert_true(w.queue_command(SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, 16)))
	var rec := Recorder.new()
	for tick in range(1, 687):
		var input := (
			PackedInt64Array([SiegeSession.Command.OPEN, 16]) if tick == 1 else PackedInt64Array()
		)
		w.step()
		if not day.session.step(input) or rec.capture(w, GEN) != day.session.snapshot():
			fail("Open-gate Horde mismatch at tick %d" % tick)
			return
	assert_eq(w.commander.main_section, 16)
	assert_eq(w.commander.spent, 5550)
	assert_eq(w.commander.west_spent, 2695)
