extends TestCase
## The owner's hard ceilings (NativeSiegeSession MAX_ACTORS, MAX_YARD_SITES) and the yard
## states after a lost store, from the act 1 bot's real campaigns (tools/act1_play.gd with
## its reinforcement). Each used to be refused at tick 0.
const LINDEN_BARRACKS := "res://tests/sim/fixtures/linden_gate_d2_barracks.json"
const LINDEN_NIGHT := "res://tests/sim/fixtures/linden_gate_d2_night.json"
const CINDER_MORNING := "res://tests/sim/fixtures/cinder_yard_d3_morning.json"


## Linden Gate's second morning with five barracks: nine yard buildings, over the old seven.
func test_yard_with_nine_buildings_is_admitted() -> void:
	var w := _admitted(LINDEN_BARRACKS, false)
	if w != null:
		assert_true(w.siege.works.buildings.size() > 7, "more buildings than the old ceiling")


## The night raid after the day that blew up the store and the smithy: no warehouse, no powder.
func test_raid_after_a_lost_store_is_admitted() -> void:
	var w := _admitted(LINDEN_NIGHT, true)
	if w != null:
		assert_true(w.commander.raid)
		assert_eq(w.siege.powder_hp, 0, "the store is a ruin")
		assert_false(w.supplies.buildings.has("warehouse"))


## Cinder Yard's third morning with a hungry garrison: the hunger toll is signed drill.
func test_hungry_third_morning_is_admitted() -> void:
	var w := _admitted(CINDER_MORNING, false)
	if w != null:
		assert_eq(w.commander.camp_day, 3)
		assert_true(w.supplies.hungry, "the garrison went hungry at dawn")


func _admitted(path: String, raid: bool) -> SimWorld:
	if not NativeBridge.enabled or not NativeBridge.available():
		return null
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db, false, true)
	if state == null:
		fail("%s must load" % path)
		return null
	if not CampaignBattle.begin(state, raid):
		fail("the campaign begins the battle")
		return null
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits it: %s" % SimRoute.refusal(w, true))
		return null
	runner.start(1)
	runner.collect()
	assert_true(runner.live.stopped.is_empty(), "the owner runs its first tick")
	assert_eq(w.cpp_ticks, 1)
	return w
