extends TestCase
## A curtain section that falls under climbers drops them on their own side, outside the wall,
## in the C++ owner as in SiegeFortress.face (WallGarrison.dismount). The owner used to land them
## in the castle yard. Linden Gate after White Mill, with the field engines of PR #331 (slower
## reload, a tougher ram), puts enemy spearmen on section 7 when a catapult brings down its
## neighbour on tick 2621.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 22137
const FALL := 2621
const CLIMBERS := 36


## PR #331's field engines, set on this test's own catalog only.
func _slow_engines(db: GameDB) -> void:
	var machines := db.siege.machines
	machines[&"ram"].hp = 405
	machines[&"catapult"].period = roundi(4.1 * SimWorld.TICK_RATE)
	machines[&"trebuchet"].period = roundi(5.8 * SimWorld.TICK_RATE)
	machines[&"ballista"].period = roundi(2.85 * SimWorld.TICK_RATE)
	machines[&"bombard"].period = roundi(5.3 * SimWorld.TICK_RATE)


func _linden(db: GameDB) -> StoryProfile:
	var profile := StoryProfile.new()
	profile.completed.append("white_mill")
	if (
		profile.prepare(db, "linden_gate") == null
		or not CampaignBattle.begin(profile.battle, false)
	):
		return null
	return profile


func test_climbers_land_outside_when_their_section_falls() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	_slow_engines(db)
	var profile := _linden(db)
	var expected := _linden(db)
	if profile == null or expected == null:
		fail("Could not prepare Linden Gate")
		return
	var reference := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	reference.native = null
	reference.grid.target_mirror = null
	reference.soldier_batch = null
	var trial := Day.new()
	var admitted := trial.begin(profile.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Linden Gate rejected")
		return
	var rec := Recorder.new()
	var owner := trial.session
	var wall_x := 0.0
	for tick in range(1, FALL + 1):
		reference.step()
		if tick == FALL - 1:
			var climbers := reference.get_squad(CLIMBERS)
			assert_true(climbers != null and climbers.team == 1 and climbers.wall_section >= 0)
			if climbers == null:
				return
			wall_x = (
				reference
				. siege
				. fortress
				. center(reference.siege.fortress.segment(climbers.wall_section))
				. x
			)
		if not owner.step() or rec.capture(reference, GEN) != owner.snapshot():
			fail("Linden Gate differs at tick %d" % tick)
			return
	var landed := reference.get_squad(CLIMBERS)
	assert_eq(landed.wall_section, -1, "the climbers are off the wall")
	assert_true(landed.anchor.x > wall_x, "they land outside the curtain, not in the yard")
