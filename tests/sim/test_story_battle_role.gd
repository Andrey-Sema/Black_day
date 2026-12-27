extends TestCase

const ASSAULT := "iron_chapel"
const DEFENSE := "raven_keep"
const KEY := "battle_role"
const GENERATION := 98351


func _moved(db: GameDB, id: String, lane: int, role: Variant) -> StoryCatalog:
	var main: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var before: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StoryCatalog.PROLOGUE_PATH)
	)
	for pack: Dictionary in [main, before]:
		var rows: Array = pack["entries"]
		for row: Dictionary in rows:
			if row["id"] != id:
				continue
			var at: Array = row["at"]
			at[1] = lane
			row[KEY] = role
	return StoryCatalog.parse(JSON.stringify(main), db, JSON.stringify(before))


func _profile(db: GameDB, id: String) -> StoryProfile:
	var profile := StoryProfile.new()
	profile.prologue_done = db.story.prologue.duplicate()
	if id == ASSAULT:
		profile.completed = PackedStringArray([db.story.start, StoryOpening.RIDGE])
	return profile


func test_legacy_catalog_still_uses_the_map_lane_and_invalid_roles_are_rejected() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for id: String in db.story.nodes:
		var position: Array = db.story.nodes[id]["at"]
		assert_eq(db.story.is_assault(id), DataConvert.to_int(position[1]) == 2, id)
	for invalid: Variant in ["attack", 0, {}, null]:
		assert_false(_moved(db, ASSAULT, 0, invalid).errors.is_empty())
	assert_false(_moved(db, "union_siege", 2, "assault").errors.is_empty(), "a written siege")
	assert_false(_moved(db, "bruno_drill", 2, "assault").errors.is_empty(), "a training battle")


func test_an_upper_pin_still_launches_the_same_native_assault() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var moved := GameDB.load_default(SimWorld.TICK_RATE)
	moved.story = _moved(moved, ASSAULT, 0, "assault")
	if not moved.story.errors.is_empty():
		fail("A relocated assault must load: %s" % moved.story.errors)
		return
	var profile := _profile(moved, ASSAULT)
	_check_map_pin(moved.story, profile)
	_compare_native(db, moved, _profile(db, ASSAULT), profile, ASSAULT)


func test_a_lower_pin_still_launches_the_same_native_defense() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var moved := GameDB.load_default(SimWorld.TICK_RATE)
	moved.story = _moved(moved, DEFENSE, 2, "defense")
	if not moved.story.errors.is_empty():
		fail("A relocated defense must load: %s" % moved.story.errors)
		return
	_compare_native(db, moved, _profile(db, DEFENSE), _profile(moved, DEFENSE), DEFENSE)


func _check_map_pin(catalog: StoryCatalog, profile: StoryProfile) -> void:
	var panel := StoryPanel.new()
	tree.root.add_child(panel)
	panel.bind(catalog, profile, "")
	var pos := panel._map._points[ASSAULT]
	assert_eq(pos.y, 91.0, "the pin moves to the upper map lane")
	panel._map._pins[ASSAULT].pressed.emit()
	assert_eq(panel._selected, ASSAULT)
	assert_eq(panel._deploy.text, panel.tr("Prepare assault"))
	assert_false(panel._deploy.disabled)
	var actions: Array[String] = []
	panel.requested.connect(
		func(action: String, id: String) -> void: actions.append("%s:%s" % [action, id])
	)
	panel._deploy.pressed.emit()
	assert_eq(actions, ["deploy:" + ASSAULT])
	panel.free()


func _compare_native(
	original: GameDB,
	moved: GameDB,
	old_profile: StoryProfile,
	new_profile: StoryProfile,
	id: String
) -> void:
	var canonical := old_profile.prepare(original, id)
	var relocated := new_profile.prepare(moved, id)
	if canonical == null or relocated == null:
		fail("Both map layouts must offer %s" % id)
		return
	if relocated.story_assault != canonical.story_assault:
		fail("Moving the %s map pin changed the battle's role" % id)
		return
	assert_eq(CampaignCodec.encode(relocated), CampaignCodec.encode(canonical))
	if not CampaignBattle.begin(canonical, false) or not CampaignBattle.begin(relocated, false):
		fail("Both layouts must launch the battle")
		return
	var a := CampaignBattle.scenario(canonical, original)
	var b := CampaignBattle.scenario(relocated, moved)
	var settings: Dictionary = b.setup["campaign"]
	if relocated.story_assault:
		assert_eq(settings.get(StoryCatalog.EXPEDITION_CONTRACT), true)
		settings.erase(StoryCatalog.EXPEDITION_CONTRACT)
	assert_eq(b.to_json(), a.to_json(), "the map slot does not enter the combat payload")
	if relocated.story_assault:
		settings[StoryCatalog.EXPEDITION_CONTRACT] = true
	var wa := BattleSetup.from_replay(original, a)
	var wb := BattleSetup.from_replay(moved, b)
	assert_eq(wb.checksum(), wa.checksum())
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var first := SimRunner.new(wa, false)
	var second := SimRunner.new(wb, false)
	if not _owner(first, canonical, GENERATION) or not _owner(second, relocated, GENERATION + 1):
		fail("Both layouts must use C++: %s" % SiegeRefusal.text())
		return
	for runner: SimRunner in [first, second]:
		runner.start(20)
		runner.collect()
		assert_true(runner.live.stopped.is_empty() and not runner.world.cpp_failed)
		assert_eq(runner.world.cpp_ticks, 20)
	assert_eq(wb.checksum(), wa.checksum())


func _owner(runner: SimRunner, state: CampaignState, generation: int) -> bool:
	if state.story_assault:
		return runner.begin_assault(state, generation)
	return runner.begin_defense(state, generation)
