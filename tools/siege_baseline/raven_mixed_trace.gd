extends SceneTree
## Short deterministic A/A: normal GDScript owner and shipped native separation.
## No timing samples; compare the AA_RAVEN line across candidate builds.
const Recording = preload("res://src/core/siege_checked_state.gd")
const TARGET := 1600


func _initialize() -> void:
	var row := _check()
	print("AA_RAVEN ", JSON.stringify(row))
	quit(int(row.has("error")))


func _check() -> Dictionary:
	var path := "res://tools/bench/scenarios/raven_keep_contact.json"
	var conf := BenchConfig.parse(FileAccess.get_file_as_string(path), path.get_base_dir())
	var db := GameDB.load_default(20)
	var p := StoryCodec.decode(FileAccess.get_file_as_string(conf.save_path), db)
	if not conf.is_valid() or p == null or not CampaignBattle.begin(p.battle, false):
		return {"error": "fixture"}
	var replay := CampaignBattle.scenario(p.battle, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	var rec := Recording.new()
	var events := 0
	var observed := 0
	var first := SimPathProbe.sample(world)
	for t in TARGET:
		if not conf.journal.submit(runner, replay).is_empty():
			return {"error": "order", "tick": t}
		runner.start(1)
		var batch := runner.collect()
		hash.update(rec.capture(world, 4819).to_byte_array())
		for e in batch:
			hash.update(
				var_to_bytes(
					[
						e.type,
						e.source_id,
						e.source_team,
						e.target_id,
						e.from,
						e.to,
						e.amount,
						e.ranged,
						e.critical,
						e.source_z,
						e.target_z,
						e.projectile_kind,
						e.line,
						e.plain,
						e.priority,
						e.wink
					]
				)
			)
		events += batch.size()
		if t >= 400:
			observed += batch.size()
	var verdict := SimPathProbe.verdict(first, SimPathProbe.sample(world))
	if (
		world.tick != TARGET
		or observed == 0
		or world.cpp_ticks != 0
		or verdict.sim_path != "mixed"
		or verdict.sim_separation != "cpp"
		or conf.journal.cursor != 8
	):
		return {"error": "wrong path", "tick": world.tick, "verdict": verdict}
	return {
		"tick": world.tick,
		"events": events,
		"contact": observed,
		"digest": hash.finish().hex_encode(),
		"replay": replay.to_json().sha256_text(),
		"verdict": verdict,
		"journal": conf.journal.digest
	}
