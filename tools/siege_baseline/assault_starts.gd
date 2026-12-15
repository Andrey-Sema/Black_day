extends "res://tools/siege_baseline/defense_trials.gd"


func _initialize() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		quit(2)
		return
	var db := GameDB.load_default(20)
	var counts := {}
	for id: String in db.story.order:
		if not db.story.is_assault(id):
			continue
		var row := _assault(db, id)
		var status := str(row.get("status", "error"))
		counts[status] = DataConvert.to_int(counts.get(status, 0)) + 1
		print("ASSAULT ", JSON.stringify(row))
	print("SUMMARY ", JSON.stringify(counts))
	quit(int(DataConvert.to_int(counts.get("initial", 0)) != 28))


func _assault(db: GameDB, id: String) -> Dictionary:
	var a := start_profile(db, id)
	if a == null or a.prepare(db, id) == null:
		return {"id": id, "error": "route or setup"}
	var row := {"id": id, "route": a.completed}
	var txt := StoryCodec.encode(a)
	var b := StoryCodec.decode(txt, db)
	row.save_sha256 = txt.sha256_text()
	if (
		b == null
		or not CampaignBattle.begin(a.battle, false)
		or not CampaignBattle.begin(b.battle, false)
	):
		return row
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(a.battle, db))
	var v := BattleSetup.from_replay(db, CampaignBattle.scenario(b.battle, db))
	var runner := SimRunner.new(v, false)
	var original := StoryCodec.encode(b)
	row.seed = w.rng_seed
	row.actors = w.units.size()
	row.policy = w.assault_player.director.policy
	row.water = w.water != null
	row.machines = w.siege.machines.size()
	row.admitted = runner.begin_assault(b.battle, GEN)
	if original != StoryCodec.encode(b):
		return row
	if not row.admitted:
		row.status = "refused"
		if w.front != null:
			row.reason = "front"
		elif w.water != null:
			row.reason = "water"
		elif SiegeSession.Campaign.configuration(w).is_empty():
			row.reason = "configuration"
		else:
			row.reason = "deployment_or_launch"
		return row
	if not runner.live.enable_display(v):
		row.status = "display"
		return row
	return _verify_opening(w, v, runner, row)


func _verify_opening(w: SimWorld, v: SimWorld, runner: SimRunner, row: Dictionary) -> Dictionary:
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var rec := Recorder.new()
	for t in 3:
		if t > 0:
			w.step()
			runner.start(1)
			runner.collect()
			runner.live.take_display(v)
		var x := rec.capture(w, GEN)
		var y := runner.live.owner.snapshot()
		if x != y or v.cpp_ticks != t or v.cpp_failed:
			row.status = "diverged"
			row.tick = t
			row.diff = diff(x, y)
			return row
	row.status = "initial"
	return row
