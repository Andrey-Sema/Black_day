extends TestCase
## Double perimeters: Cargo Wall, Fen Bell and the dry night at Crown Gate.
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


func test_cargo_gate_objective_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "cargo_wall")
	var expected := _story_profile(db, "cargo_wall")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 47319)
	assert_eq(d.escalation, 24)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 981)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "plain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "double"
	for pnt: Vector2 in [
		Vector2(1310, 608),
		Vector2(1310, 544),
		Vector2(1310, 672),
		Vector2(1288, 680),
		Vector2(1332, 680)
	]:
		assert_eq(w.front.layout_speed(pnt), 1.0)
	assert_eq(w.front.layout_speed(Vector2(1310, 673)), 0.45)
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "wind"
	assert_eq(w.water.areas.size(), 1)
	var saved := w.water.areas[0]
	w.water.areas[0] = saved.grow(-1)
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water.areas[0] = saved
	w.front.objective = "evacuate"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "gates"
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
		fail("Cargo Wall not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Cargo Wall mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 7230)
				assert_eq(d.west_spent, 3900)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(d.captain_kinds, [&"shield_captain", &"drill_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.W)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.RESERVE)
				assert_eq(d.spent, 13340)
				assert_eq(d.west_spent, 6870)
			690:
				assert_eq(w.front.layout_speed(w.get_unit(151).pos), 0.45)
				assert_eq(w.get_unit(151).hp, 365)
			737:
				assert_eq(w.front.layout_speed(w.get_unit(151).pos), 1.0)
				assert_true(w.get_unit(151).pos.x < 1288)
				assert_eq(w.get_unit(151).hp, 361)
			800:
				assert_true(w.get_unit(151).pos.x < 1200)
				assert_eq(w.get_unit(151).hp, 355)
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.CLOVER)
				assert_eq(d.main_section, 9)
				assert_eq(d.spent, 22015)
				assert_eq(d.west_spent, 9840)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1434)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_false(r.has("sortie_hp"))
	# Do not accept a win with both eastern gates gone, even with the west intact.
	var receipt := r.duplicate(true)
	receipt.winner = 0
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	for index: int in [9, 16]:
		receipt.walls[index] = 0
	for index: int in [53, 60]:
		receipt.walls[index] = 1
	assert_true(Day._fort(terminal, receipt))
	assert_false(terminal.front.objective_met(terminal))
	assert_false(Day.DefenseDay.restore(terminal, receipt, owner._types))
	receipt.walls[16] = 1
	assert_true(Day._fort(terminal, receipt))
	assert_true(terminal.front.objective_met(terminal))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_fen_bell_gate_ledger() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "fen_bell")
	var expected := _story_profile(db, "fen_bell")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	var wall := w.siege.fortress
	assert_eq(w.rng_seed, 43925)
	assert_eq(wall.gates.size(), 5)
	assert_eq(w.front.objective, "gates")
	assert_eq(w.water.areas.size(), 2)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	for i in 2:
		var area := w.water.areas[i]
		w.water.areas[i] = area.grow(-1.0)
		assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
		w.water.areas[i] = area
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "rain"
	w.front.objective = "hold"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "gates"
	w.siege.incidents.barn_gold = 0
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 1364
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Fen Bell not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Fen Bell mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.spent, 6340)
				assert_eq(d.west_spent, 3090)
				assert_eq(d.captain_kinds, [&"shield_captain", &"war_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
			734:
				assert_eq(wall.segment(47).hp, 0)
				assert_true(w.front.objective_met(w))
			1045:
				assert_eq(d.spent, 11730)
				assert_eq(d.ruses.reserve_at, 1046)
				assert_eq(w.front.layout_speed(w.get_unit(157).pos), 0.45)
			1046:
				assert_eq(d.spent, 14025)
				assert_eq(d.ruses.reserve_gold, 0)
			1090:
				assert_eq(w.front.layout_speed(w.get_unit(157).pos), 1.0)
				assert_true(w.get_unit(157).pos.x < 1288)
				assert_eq(w.get_unit(157).hp, 129)
			1200:
				assert_eq(wall.segment(9).hp, 1170)
				assert_eq(wall.segment(16).hp, 1190)
				assert_eq(w.get_unit(157).hp, 103)
			1731:
				assert_eq(d.spent, 21015)
				assert_eq(d.west_spent, 7850)
				assert_eq(w.front.raised, 7)
			2462:
				assert_eq(wall.segment(9).hp, 0)
				assert_eq(wall.segment(16).hp, 1010)
				assert_true(w.front.objective_met(w))
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 3404)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.raised, 16)
	assert_eq(r.barn_taken, false)
	# Western gates do not satisfy the eastern gate objective.
	var receipt := r.duplicate(true)
	receipt.winner = 0
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	for index: int in [9, 16]:
		receipt.walls[index] = 0
	for index: int in [47, 56, 65]:
		receipt.walls[index] = 1
	assert_true(Day._fort(terminal, receipt))
	assert_false(terminal.front.objective_met(terminal))
	assert_false(Day.DefenseDay.restore(terminal, receipt, owner._types))
	receipt.walls[16] = 1
	assert_true(Day._fort(terminal, receipt))
	assert_true(terminal.front.objective_met(terminal))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_crown_escorts_and_hold() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "crown_gate")
	var expected := _story_profile(db, "crown_gate")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 18506)
	assert_eq(d.escalation, 24)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_true(w.water == null)
	assert_eq(w.siege.fortress.gates.size(), 3)
	assert_eq(w.front.objective, "hold")
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "fog"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "night"
	w.front.layout = "plain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "double"
	w.front.objective = "gates"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "hold"
	w.front.faction_id = "empire"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.faction_id = "undead"
	var other := _story_profile(db, "cargo_wall")
	var other_world := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
	assert_eq(d.escalation, other_world.commander.escalation)
	assert_false(SiegeSession.Defense.configuration(other_world, true).is_empty())
	assert_false(Day.new().begin(other.battle, db, GEN, w))
	assert_false(Day.new().begin(p.battle, db, GEN, other_world))
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Crown Gate not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Crown Gate mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.spent, 3060)
				assert_eq(d.west_spent, 1585)
			686:
				assert_eq(d.spent, 6015)
				assert_eq(d.west_spent, 3140)
				assert_eq(
					d.captain_kinds,
					[&"war_captain", &"shield_captain", &"war_captain", &"war_captain"]
				)
				for id: int in [15, 17, 36, 38]:
					assert_eq(w.get_squad(id).escort_id, id - 1)
			734:
				assert_eq(w.siege.fortress.segment(56).hp, 0)
				assert_true(w.front.objective_met(w))
			1000, 1160:
				assert_eq(w.front.layout_speed(w.get_unit(76).pos), 0.45 if tick == 1000 else 1.0)
		if tick == 1700:
			assert_eq(w.front.raised, 4)
			for id: int in [69, 70]:
				assert_eq(w.get_squad(id).def.id, &"risen")
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2095)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_eq(r.raised, 6)
	assert_false(r.has("barn_taken"))
	for key: String in ["raised", "evacuated"]:
		var corrupt := r.duplicate(true)
		corrupt[key] = -1 if key == "raised" else 0
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
		assert_true(day._army(world, r))
		assert_true(Day._fort(world, r))
		assert_false(Day.DefenseDay.restore(world, corrupt, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_dawn_tunnel_and_two_war_captains() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "dawn_outwork")
	var expected := _story_profile(db, "dawn_outwork")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 49137)
	assert_eq(w.commander.escalation, 26)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_eq(w.front.layout, "hill")
	assert_eq(w.front.faction_id, "horde")
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "wind"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	w.front.layout = "double"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "hill"
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	var bridge := _story_profile(db, "tarn_bridge")
	var bw := BattleSetup.from_replay(db, CampaignBattle.scenario(bridge.battle, db))
	assert_eq(bw.commander.escalation, w.commander.escalation)
	assert_false(Day.new().begin(bridge.battle, db, GEN, w))
	assert_false(Day.new().begin(p.battle, db, GEN, bw))
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Dawn Outwork not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Dawn Outwork mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(w.commander.spent, 9275)
				assert_eq(w.commander.west_spent, 3155)
				assert_eq(w.commander.captain_kinds, [&"war_captain", &"war_captain"])
				for id: int in [15, 17]:
					assert_eq(w.get_squad(id).escort_id, id - 1)
				assert_eq(w.get_squad(26).def.id, &"tunneler")
				assert_eq(w.get_squad(26).assault_lane, 11)
			686:
				assert_eq(w.commander.spent, 16785)
				assert_eq(w.commander.west_spent, 5380)
				assert_eq(w.get_squad(72).assault_lane, 5)
			1339, 1340, 1459, 1460, 1500:
				var digger := w.get_squad(26)
				assert_eq(digger.tunnel_ready, 0 if tick < 1340 else 1460)
				assert_eq(digger.tunnel_open, tick >= 1460)
				assert_false(w.get_squad(72).tunnel_open)
				if tick == 1500:
					assert_true(digger.anchor.x < 1170.0)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1732)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("raised"))
	assert_false(r.has("barn_taken"))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_ashwatch_fog_and_mixed_pair() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "ashwatch_pass")
	var expected := _story_profile(db, "ashwatch_pass")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 49925)
	assert_eq(w.commander.escalation, 29)
	assert_eq(w.siege.incidents.barn_gold, 1030)
	assert_eq(w.front.layout, "hill")
	assert_eq(w.front.visibility(), 0.71)
	assert_eq(w.front.faction_id, "horde")
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "fog"
	w.siege.incidents.barn_gold = 0
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 1030
	for mission: String in ["dawn_outwork", "floodgate_watch"]:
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
		fail("Ashwatch Pass not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Ashwatch Pass mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(w.commander.spent, 6435)
				assert_eq(w.commander.west_spent, 3155)
				assert_eq(w.commander.captain_kinds, [&"war_captain", &"shield_captain"])
				for id: int in [15, 17]:
					assert_eq(w.get_squad(id).escort_id, id - 1)
				assert_eq(w.get_squad(26).assault_lane, 11)
			686:
				assert_eq(w.commander.spent, 11850)
				assert_eq(w.commander.west_spent, 5380)
				assert_eq(w.get_squad(61).assault_lane, 11)
			1338, 1339, 1458, 1459, 1500:
				var digger := w.get_squad(26)
				assert_eq(digger.tunnel_ready, 0 if tick < 1339 else 1459)
				assert_eq(digger.tunnel_open, tick >= 1459)
				assert_false(w.get_squad(61).tunnel_open)
				if tick == 1500:
					assert_true(digger.anchor.x < 1157.0)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1705)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("raised"))
	assert_false(r.barn_taken as bool)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_snowbound_civilians_and_frozen_moat() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "snowbound_road")
	var expected := _story_profile(db, "snowbound_road")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 49334)
	assert_eq(w.commander.escalation, 27)
	assert_eq(w.siege.incidents.barn_gold, 1454)
	assert_eq(w.front.layout, "hill")
	assert_eq(w.front.visibility(), 1.0)
	assert_eq(w.front.faction_id, "horde")
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "winter"
	w.siege.incidents.barn_gold = 0
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 1454
	for mission: String in ["dawn_outwork", "ferrymen_bank"]:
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
		fail("Snowbound Road not admitted")
		return
	var frozen: SiegeTrap
	for trap: SiegeTrap in w.siege.traps.values():
		if trap.profile.mode == &"moat":
			frozen = trap
	if frozen == null:
		fail("Missing winter moat")
		return
	var crossed := false
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Snowbound Road mismatch at tick %d" % tick)
			return
		if not crossed and not frozen.spent and tick % 5 == 0:
			for u: SimUnit in w.units:
				if (
					u.team == 1
					and u.z <= 0.0
					and u.hp > 0
					and not u.def.has_tag(&"sapper")
					and u.pos.distance_to(frozen.position) < frozen.profile.reach - 5.0
				):
					assert_true(u.slow_until <= tick)
					assert_eq(frozen.ready_at, 0)
					crossed = true
					break
		match tick:
			1:
				assert_eq(w.commander.spent, 6455)
				assert_eq(w.commander.west_spent, 3155)
				assert_eq(w.commander.captain_kinds, [&"war_captain", &"war_captain"])
				for id: int in [15, 17]:
					assert_eq(w.get_squad(id).escort_id, id - 1)
				assert_eq(w.get_squad(26).assault_lane, 11)
			520:
				assert_eq(w.front.evacuated, 5)
			598:
				assert_eq(w.front.evacuated, 15)
			600:
				assert_eq(w.front.evacuated, 16)
			686:
				assert_eq(w.commander.spent, 13965)
				assert_eq(w.commander.west_spent, 5380)
				assert_eq(w.get_squad(74).assault_lane, 5)
			1267, 1268, 1387, 1388, 1500:
				var digger := w.get_squad(26)
				assert_eq(digger.tunnel_ready, 0 if tick < 1268 else 1388)
				assert_eq(digger.tunnel_open, tick >= 1388)
				assert_false(w.get_squad(74).tunnel_open)
				if tick == 1500:
					assert_true(digger.anchor.x < 1121.0)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_true(crossed)
	assert_eq(w.tick, 1722)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("raised"))
	assert_false(r.barn_taken as bool)
	assert_eq(r.evacuated, 16)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
