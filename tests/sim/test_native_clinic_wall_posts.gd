extends TestCase
## Genuine earlier defense, raid and dawn; no edited cash or simulated building.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 12043


# Use the same first day and raid checked against GDScript in the first
# defense suite, not a fabricated economy, edited save or a second ruleset.
func _morning(db: GameDB) -> StoryProfile:
	var story := StoryProfile.new()
	var state := story.prepare(db, "raven_keep")
	for raid: bool in [false, true]:
		var trial := Day.new()
		var generation := GEN + int(raid)
		if not CampaignBattle.begin(state, raid) or not trial.begin(state, db, generation):
			return null
		var duration := 3257 if raid else 6285
		for i in duration:
			if not trial.session.step():
				return null
		if not trial.settle(state, generation):
			return null
	if not state.advance() or state.day != 2:
		return null
	return story


func test_real_second_morning_clinic_imports_shared_west_posts() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var story := _morning(db)
	assert_true(story != null, "normal first assault and raid lead to a real morning")
	if story == null:
		return
	var state := story.battle
	assert_eq(state.day, 2)
	CampaignFort.repair_all(state, db)  # ordinary repair clears any battle damage on the post
	assert_eq(state.build(db, "infirmary"), "")
	assert_eq(state.build(db, "infirmary"), "")
	assert_eq(state.hire(db, &"archer"), "")
	assert_eq(state.hire(db, &"archer"), "")
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := preview.siege.fortress
	var empty: Dictionary[int, int] = {}
	var target := -1
	for part in wall.ring.rear_sections():
		if RangedWallSlots.plan(wall, part.index, 8, empty, false).size() == 8:
			if RangedWallSlots.plan(wall, part.index, 16, empty).size() == 16:
				target = part.index
				break
	assert_true(target >= 0, "healthy west ring must offer 16 contiguous positions")
	if target < 0:
		return
	for i in range(state.roster.size() - 2, state.roster.size()):
		var id := DataConvert.to_int(state.roster[i]["id"])
		var point := wall.center(wall.segment(target))
		assert_eq(CampaignDeployment.post(state, db, [id], point, target), "")
	assert_true(CampaignBattle.begin(state, false), "campaign ready order opens second assault")
	var trial := Day.new()
	var ready := trial.begin(state, db, GEN + 9)
	assert_true(ready, "a real day two courtyard with only the clinic can import")
	if not ready:
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.siege.incidents.buildings, PackedStringArray(["infirmary"]))
	assert_eq(world.siege.works.buildings.size(), 1)
	var recorder := Recorder.new()
	for tick in 81:
		if tick:
			world.step()
			if not trial.session.step():
				fail("Clinic owner refused tick %d" % tick)
				return
		if trial.session.snapshot() != recorder.capture(world, GEN + 9):
			fail("Clinic day two mismatch at tick %d" % tick)
			return
