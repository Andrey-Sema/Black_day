extends TestCase
## The prepared Raven Keep route must finish its third day on the native owner.
const ActOnePlayer = preload("res://tools/act1_play.gd")


func test_prepared_raven_third_day_stays_native_to_outcome() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := ActOnePlayer.new(db)
	player.max_days = 3
	var result := player.play("raven_keep")
	assert_true(
		(
			result.result == "C++"
			or result.result == "C++ through d3 (--max-days)"
			or result.result == "d3: lost (C++ ran up to here)"
		),
		"Raven must finish day 3 with native replay and validation: %s" % result.result
	)
	assert_true(result.battles >= 5, "The third daylight battle must have a native outcome")


func test_third_day_carries_yard_and_keeps_admission_guards() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var path := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db)
	if state == null:
		fail("Raven Keep third morning checkpoint must load")
		return
	StoryBot.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("Raven Keep third daylight battle must begin")
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var defense := SiegeSession.Defense
	assert_false(defense.configuration(world).is_empty())
	world.camp.day = 1
	assert_true(defense.configuration(world).is_empty(), "Stale camp must be refused")
	world.camp.day = 2
	var intel := world.commander.intel
	world.commander.intel = null
	assert_true(defense.configuration(world).is_empty(), "Missing intelligence must be refused")
	world.commander.intel = intel
	world.commander.camp_day = 4
	assert_true(defense.configuration(world).is_empty(), "Untested fourth day must be refused")
	world.commander.camp_day = 3
	world.siege.incidents.sabotaged.append("market")
	assert_true(defense.configuration(world).is_empty(), "Unsupported sabotage must be refused")
	world.siege.incidents.sabotaged.clear()
	var hp := PackedInt64Array()
	var barracks := 0
	for building in world.siege.works.buildings:
		hp.append(building.hp)
		if building.kind == "barracks":
			barracks += 1
	assert_eq(barracks, 2)
	assert_true(52 in hp, "A damaged barracks must be present")
	assert_eq(state.building_count("warehouse"), 0)
	assert_eq(world.siege.powder_hp, 0)
	var generation := 98107
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, generation):
		fail("The valid third morning must be admitted by the native owner")
		return
	var checked := preload("res://src/core/siege_checked_state.gd").new()
	assert_eq(runner.live.owner.snapshot(), checked.capture(world, generation))
	runner.start(1)
	runner.collect()
	var frame := runner.live._feed.state()
	assert_eq(frame.get("yard_hp"), hp, "Native owner must import every courtyard HP")
	assert_empty(world.validate())
