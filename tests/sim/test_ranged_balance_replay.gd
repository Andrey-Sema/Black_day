extends TestCase
## A recorded battle must keep its original shooter definitions across a balance update.
const Lean = preload("res://tests/sim/lean_enemy.gd")


func test_new_and_archived_shooters_use_separate_definitions() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.sandbox_replay(3901, false)
	replay.setup["left"] = {"archer": 2, "crossbowman": 1}
	replay.setup["right"] = {"longbowman": 1, "arbalester": 1}
	var old := Replay.from_json(replay.to_json())
	old.setup.erase(BattleSetup.RANGED_BALANCE)
	var current := BattleSetup.from_replay(db, replay)
	var archive := BattleSetup.from_replay(db, old)
	var expected := Lean.release_0417(GameDB.load_default(SimWorld.TICK_RATE))
	var historical := BattleSetup.from_replay(expected, replay)
	for row: Array in [
		[&"archer", 20, 26, 18, 28],
		[&"crossbowman", 50, 59, 48, 64],
		[&"longbowman", 23, 26, 21, 28],
		[&"arbalester", 57, 59, 55, 64],
		[&"badh_rodakh", 70, 59, 67, 64],
	]:
		var id := StringName(str(row[0]))
		assert_eq(db.get_unit(id).damage, DataConvert.to_int(row[1]))
		assert_eq(db.get_unit(id).attack_interval_ticks, DataConvert.to_int(row[2]))
		assert_eq(current.db.get_unit(id).damage, DataConvert.to_int(row[1]))
		assert_eq(archive.db.get_unit(id).damage, DataConvert.to_int(row[3]))
		assert_eq(archive.db.get_unit(id).attack_interval_ticks, DataConvert.to_int(row[4]))
		assert_true(archive.db.get_unit(id) != db.get_unit(id))
	for i in 400:
		archive.step()
		historical.step()
		if i % 20 == 0:
			assert_eq(archive.checksum(), historical.checksum(), "archived tick %d" % i)
	assert_eq(archive.checksum(), historical.checksum())
	assert_empty(archive.validate())
	assert_false(archive.db == db)


func test_legacy_court_catalogue_does_not_leak_to_new_battles() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var old := Lean.release_0417(GameDB.load_default(SimWorld.TICK_RATE))
	assert_eq(
		old.siege.for_legacy_frost().courtyard_layout_version, SiegeCatalog.LEGACY_COURT_LAYOUT
	)
	var old_state := StoryProfile.new().prepare(old, old.story.start)
	var current := StoryProfile.new().prepare(db, db.story.start)
	assert_eq(CourtResidences.count(old_state), 0)
	assert_true(CourtResidences.count(current) > 0)
	assert_eq(db.siege.courtyard_layout_version, SiegeCatalog.REGISTERED_COURT_LAYOUT)
