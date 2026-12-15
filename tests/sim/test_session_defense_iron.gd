extends TestCase
## First faction frontier; verify campaign, not just a hand-made recruit wave.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 33039
const ROUTE := [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry",
	"ash_citadel",
	"torch_vale",
	"marrow_gate",
	"drum_keep",
	"needle_fort",
	"brass_gate",
	"daybreak",
	"bracken_rise"
]


func _profile(db: GameDB) -> StoryProfile:
	var p := StoryProfile.new()
	p.completed = PackedStringArray(ROUTE)
	if p.prepare(db, "iron_pass") == null:
		return null
	p = StoryCodec.decode(StoryCodec.encode(p), db)
	if p == null or not CampaignBattle.begin(p.battle, false):
		return null
	return p


func test_weather_objective_layout_and_camp_are_not_interchangeable() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	assert_true(SiegeSession.start_defense(w, GEN) == null)
	w.front.weather = "wind"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "winter"
	w.front.layout = "river"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "plain"
	w.front.objective = "hold"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "sortie"
	w.front.terrain = "ford"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.terrain = "pass"
	w.siege.machines[0].hp -= 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())


func test_iron_pass_veteran_sortie_matches_both_fronts_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db)
	var expected := _profile(db)
	if p == null or expected == null:
		fail("Could not prepare Iron Pass")
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 10428)
	assert_eq(w.siege.fortress.gates.size(), 5)
	assert_eq(w.siege.ring_turrets.towers.size(), 9)
	assert_true(w.siege.fortress.segments[w.siege.fortress.gate_index].passable())
	assert_false(w.front.objective_met(w))
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Iron Pass requires the veteran sortie owner")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Iron Pass mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(w.commander.main_section, 7)
				assert_eq(w.get_squad(15).formation, FormationDef.Kind.LOOSE)
				assert_eq(w.get_squad(16).assault_lane, 11)
				assert_eq(w.get_squad(22).assault_lane, 49)
				assert_eq(w.commander.spent, 2600)
				assert_eq(w.commander.west_spent, 1215)
			686:
				assert_eq(w.commander.plan.kind, AttackPlan.Kind.A)
			1371:
				assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(w.commander.main_section, 11)
				assert_eq(w.get_squad(49).assault_lane, 47)
			2190:
				assert_true(w.get_unit(64).withdrawing)
				assert_eq(w.get_unit(64).pos, w.get_squad(10).anchor)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2457)
	assert_true(w.player_captain_fell)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
