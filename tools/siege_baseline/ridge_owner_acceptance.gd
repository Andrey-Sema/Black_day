extends SceneTree
## Correctness only: identical unmodified Ridge preset, no timing or performance output.
const SAVE := "res://tools/bench/saves/ridge_pass_day1.json"
const Proof = preload("res://src/core/siege_proof.gd")


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> bool:
	if not ok:
		printerr("Ridge acceptance: ", reason)
		quit(1)
	return ok


func _run() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var text := FileAccess.get_file_as_string(SAVE)
	var a := StoryCodec.decode(text, db)
	var b := StoryCodec.decode(text, db)
	if not _check(a != null and b != null and NativeBridge.available(), "save or extension"):
		return
	if not _check(
		CampaignBattle.begin(a.battle, false) and CampaignBattle.begin(b.battle, false),
		"campaign start"
	):
		return
	var wa := BattleSetup.from_replay(db, CampaignBattle.scenario(a.battle, db))
	var wb := BattleSetup.from_replay(db, CampaignBattle.scenario(b.battle, db))
	var runner := SimRunner.new(wb, false)
	if not _check(
		runner.begin_assault(b.battle, 22001) and runner.live.enable_display(wb), "native admission"
	):
		return
	if not _play(wa, wb, runner):
		return
	if not _check(
		(
			CampaignBattle.settle(a.battle, wa)
			and runner.live.settle(b.battle, wb)
			and StoryCodec.encode(a) == StoryCodec.encode(b)
		),
		"settlement or StoryCodec"
	):
		return
	print(
		"Ridge proof: cpp 3800/3800, display ",
		runner.live.display.cursor(),
		" messages, next day ",
		b.battle.day
	)
	quit()


func _play(wa: SimWorld, wb: SimWorld, runner: SimRunner) -> bool:
	var origin := SimPathProbe.sample(wb)
	var window := {}
	var processed := 0
	for mark in [1100, 2300, 3800] as Array[int]:
		while wb.tick < mark:
			var end := mini(mark, wb.tick + 7)
			runner.start(end - wb.tick)
			if not _check(runner.collect().is_empty(), "native event returned on legacy route"):
				return false
			if not _check(
				wb.cpp_ticks == end and wb.tick == end and not wb.cpp_failed, "native tick %d" % end
			):
				return false
			processed += runner.live.take_display(wb).size()
			while wa.tick < end:
				wa.step()
		if not _check(Proof.matches(wa, Proof.claim(wb)), "A/B state differs t%d" % mark):
			return false
		if mark == 1100:
			window = SimPathProbe.sample(wb)
		elif mark == 2300:
			var result := SimPathProbe.verdict(window, SimPathProbe.sample(wb))
			if not _check(
				(result.sim_path as String) == "cpp" and (result.sim_cpp_ticks as int) == 1200,
				"window not native"
			):
				return false
			print("Ridge measured-window path: cpp 1200/1200 (no measurements)")
	var full := SimPathProbe.verdict(origin, SimPathProbe.sample(wb))
	var display := runner.live.display
	return _check(
		(
			(full.sim_path as String) == "cpp"
			and (full.sim_cpp_ticks as int) == 3800
			and display.stats()[&"delivered"] == display.cursor()
			and display.stats()[&"repeated_events"] == 0
			and display.stats()[&"backpressure"] == 0
			and processed > 0
		),
		"full path or delivery"
	)
