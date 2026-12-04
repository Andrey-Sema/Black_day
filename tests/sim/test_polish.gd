extends TestCase

const OPTIONS_TEST: String = "user://test-stage11-options.json"


func test_accessibility_options_round_trip_and_clamp() -> void:
	var options := GameOptions.load_local(OPTIONS_TEST)
	options.apply(
		{
			"language": "ru",
			"scale": 90,
			"challenge": -4,
			"color_safe": true,
			"captions": false,
			"oaths": 7,
			"endless_record": 17
		}
	)
	assert_eq(options.save_local(), OK)
	var loaded := GameOptions.load_local(OPTIONS_TEST)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(OPTIONS_TEST))
	assert_eq(loaded.snapshot(), options.snapshot())
	assert_eq(loaded.language, "ru")
	assert_eq(loaded.challenge, -1)
	assert_eq(loaded.interface_scale, GameOptions.SCALES.size() - 1)
	assert_false(loaded.snapshot().has("endless_record"), "records live in the signed RecordBook")


func test_russian_catalog_translates_units_dialogues_and_controls() -> void:
	var previous := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	assert_eq(UiText.unit(&"musketeer"), "Мушкетёр")
	assert_eq(UiText.mission("raven_keep", "Raven Keep"), "Воронья крепость")
	assert_eq(UiText.t("Report bug"), "Сохранить отчёт")
	TranslationServer.set_locale(previous)


func test_endless_replay_keeps_reinforcements_after_normal_deadline() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.endless_replay(700, 1, 3)
	var world := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	world.siege.assault_end = 1
	for i in SideStats.slow_clock(world, 520):
		world.step()
		if world.get_winner() != SimWorld.NO_WINNER:
			break
	assert_true(world.commander.endless)
	assert_eq(world.get_winner(), SimWorld.NO_WINNER)
	assert_true(world.commander.waves >= 2)
	assert_empty(world.validate())


func test_endless_engine_pruning_keeps_stable_live_ids() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var active := siege.add_machine(&"ram", 2, Vector2(1500, 90))
	for i in 29:
		var engine := siege.add_machine(&"ladder", 2, Vector2(1300, i * 12))
		engine.damage(engine.hp)
	siege.prune_spent_engines()
	assert_eq(siege.get_machine(active.id), active)
	assert_true(siege.get_machine(2) == null)
	assert_eq(siege.machines.size(), 13)
	assert_eq(siege.add_machine(&"ram", 2, Vector2(1300, 90)).id, 31)


func test_report_embeds_local_log_and_settings() -> void:
	var log_path := "user://test-stage11-log.txt"
	var file := FileAccess.open(log_path, FileAccess.WRITE)
	file.store_string("Black Day local test")
	file.close()
	var replay := BattleSetup.endless_replay(704, 1, 0)
	var written := BugReport.save(replay, 2, ["proof"], log_path, {"captions": true})
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(written))
	var settings: Dictionary = raw["settings"]
	assert_eq(raw["log_tail"], "Black Day local test")
	assert_eq(settings["captions"], true)
	assert_eq(
		BugReport.load_replay(written).to_json(), Replay.from_json(replay.to_json()).to_json()
	)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(written))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(log_path))
