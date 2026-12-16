extends TestCase
## Day one of Storm Breakwater, Oathbound company on a palisaded port with a paid marshal.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 33039


# Capture the unmodified launch packet without opening an owner. Each
# admission attempt below uses a fresh real extension instance.
class Capture:
	extends RefCounted
	var fields: Array

	func bootstrap(...args: Array) -> bool:
		fields = args
		return false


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


func test_storm_marshal_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "storm_breakwater")
	var expected := _story_profile(db, "storm_breakwater")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 47713)
	assert_eq(d.escalation, 25)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 1516)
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
	assert_true(w.front.boss)
	assert_eq(w.front.boss_squad, -1)
	w.front.boss_kind = &"drill_captain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.boss_kind = &"imperial_marshal"
	w.front.boss = false
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.boss = true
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
	w.front.objective = "commander"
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
		fail("Storm Breakwater not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Storm Breakwater mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.W)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 7730)
				assert_eq(d.west_spent, 3900)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(d.captain_kinds, [&"drill_captain", &"drill_captain"])
				assert_eq(w.front.boss_squad, 13)
				var leader := w.get_squad(w.front.boss_squad)
				assert_eq(leader.def.id, &"imperial_marshal")
				assert_eq(leader.members[0].hp, 969)
				assert_eq(w.get_squad(16).escort_id, 16 - 1)
				assert_eq(w.get_squad(18).escort_id, 18 - 1)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.CLOVER)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.RESERVE)
				assert_eq(d.spent, 13840)
				assert_eq(d.west_spent, 6870)
			1046:
				assert_eq(d.spent, 17100)
			1094:
				assert_eq(w.get_unit(73).squad_id, 13)
				assert_eq(w.front.layout_speed(w.get_unit(73).pos), 0.45)
				assert_eq(w.get_unit(73).hp, 969)
			1150:
				assert_eq(w.front.layout_speed(w.get_unit(73).pos), 1.0)
				assert_true(w.get_unit(73).pos.x < 1288)
				assert_eq(w.get_unit(73).hp, 969)
			1200:
				assert_true(w.get_unit(73).pos.x < 1252)
				assert_eq(w.get_unit(73).hp, 969)
			1371:
				assert_eq(d.main_section, 9)
				assert_eq(d.plan.kind, AttackPlan.Kind.WEDGE)
				assert_eq(d.spent, 21775)
				assert_eq(d.west_spent, 9840)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1466)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_false(r.has("sortie_hp"))
	assert_eq(r.boss_squad, 13)
	assert_false(r.boss_fell as bool)
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_true(day._army(terminal, r))
	var receipt := r.duplicate(true)
	receipt.boss_squad = 16
	assert_false(Day.DefenseDay._camp(terminal, receipt, owner._types))
	receipt.boss_squad = 13
	receipt.boss_fell = true
	assert_false(Day.DefenseDay._camp(terminal, receipt, owner._types))
	receipt.boss_fell = false
	receipt.winner = 0
	assert_false(Day.DefenseDay._camp(terminal, receipt, owner._types))
	assert_true(Day.DefenseDay._camp(terminal, r, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_storm_packet_rejects_extra_slot_and_wrong_leader() -> void:
	_probe_marshal_packet("storm_breakwater", 18.0, -50)  # Includes wind.


func test_lock_packet_rejects_extra_slot_and_wrong_leader() -> void:
	_probe_marshal_packet("last_lock", 19.0, -48)  # Clear, no wind fields.


func _probe_marshal_packet(mission: String, mode: float, leader_at: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	const Director = preload("res://src/sim/siege/siege_session_director.gd")
	const TYPES := 71  # Before the 18 tent slots at the end of the fixed header.
	var db := GameDB.load_default(20)
	var p := _story_profile(db, mission)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	var works := SiegeSession.Defense.configuration(w, true)
	var sample := SiegeSession.Ring.fresh(db, w.rng_seed, w.army_balance, works)
	sample.attacker_controlled = false
	sample.siege_tuning = w.siege_tuning
	sample.castle_balance = w.castle_balance
	var captured := SiegeSession.Roster.capture(w, sample)
	captured.wave_templates = Director.roster(w, sample, captured.roster as Array)
	var capture := Capture.new()
	SiegeSession._launch(capture, sample, GEN, w.siege.assault_end, works, captured, w)
	var args := capture.fields
	var packet: PackedFloat64Array = args[-1]
	assert_eq(packet[0], mode)
	assert_eq(packet[TYPES], 26.0)
	assert_eq(packet[leader_at], 23.0)
	assert_true(SiegeSession._open().callv(&"bootstrap", args) as bool)
	for count: float in [25.0, 27.0]:
		var bad := packet.duplicate()
		bad[TYPES] = count
		args[-1] = bad
		assert_false(SiegeSession._open().callv(&"bootstrap", args) as bool)
	packet[leader_at] = 24.0  # First escort captain, never the marshal.
	args[-1] = packet
	assert_false(SiegeSession._open().callv(&"bootstrap", args) as bool)
