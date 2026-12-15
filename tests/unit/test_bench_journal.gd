extends TestCase
## Keep input ordering, route, command ticks and camera bounds independent of render cadence.
const PATH := "res://tools/bench/scenarios/%s_contact.json"


func _config(id: String) -> BenchConfig:
	var path := PATH % id
	return BenchConfig.parse(FileAccess.get_file_as_string(path), path.get_base_dir())


func test_contact_journals_play_under_large_tick_batches() -> void:
	var db := GameDB.load_default(20)
	for id: String in ["ridge_pass", "raven_keep"]:
		var config := _config(id)
		assert_true(config.is_valid(), str(config.errors))
		if not config.is_valid():
			return
		var p := StoryCodec.decode(FileAccess.get_file_as_string(config.save_path), db)
		assert_true(p != null and CampaignBattle.begin(p.battle, false))
		var replay := CampaignBattle.scenario(p.battle, db)
		var w := BattleSetup.from_replay(db, replay)
		var runner := SimRunner.new(w, false)
		var journal := config.journal
		var attack := id == "ridge_pass"
		assert_eq(config.skip_to_tick + config.warmup_ticks(), 1100 if attack else 400)
		assert_eq(config.measure_ticks(), 1200)
		assert_eq(journal.seed, 208 if attack else 1026)
		assert_eq(journal.commands.size(), 16 if attack else 8)
		assert_eq(journal.digest.length(), 64)
		while w.tick < 20:
			var error := journal.submit(runner, replay)
			assert_eq(error, "")
			if not error.is_empty():
				return
			var end := journal.limit(20)
			assert_true(end > w.tick)
			if end <= w.tick:
				return
			runner.start(end - w.tick)
			runner.collect()
		assert_eq(journal.cursor, journal.commands.size())
		assert_eq(replay.commands.size(), journal.commands.size())
		for cmd in replay.commands:
			assert_eq(cmd.queued_at, cmd.tick - 1)
		assert_eq(w.cpp_ticks, 0)


func test_reject_invalid_or_late_commands() -> void:
	var file := PATH % "raven_keep"
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(file))
	var order: Dictionary = data.journal.orders[0]
	for invalid: Variant in [null, {}, {"seed": 123, "orders": []}, {"seed": 12, "orders": [null]}]:
		data.journal = invalid
		assert_false(
			BenchConfig.parse(JSON.stringify(data), "").is_valid(), JSON.stringify(data.journal)
		)
	for value: Variant in [0, 1.5, 301, "2"]:
		var malformed := order.duplicate()
		malformed.tick = value
		data.journal = {"seed": 1026, "orders": [malformed]}
		assert_false(
			BenchConfig.parse(JSON.stringify(data), "").is_valid(), JSON.stringify(data.journal)
		)
	var db := GameDB.load_default(20)
	var config := _config("raven_keep")
	var p := StoryCodec.decode(FileAccess.get_file_as_string(config.save_path), db)
	assert_true(CampaignBattle.begin(p.battle, false))
	var replay := CampaignBattle.scenario(p.battle, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	config.journal.seed += 1
	assert_false(config.journal.submit(runner, replay).is_empty())
	config.journal.seed -= 1
	runner.start(2)
	runner.collect()
	assert_false(config.journal.submit(runner, replay).is_empty())
	assert_true(replay.commands.is_empty())
