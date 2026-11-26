class_name BattleReview
extends RefCounted
## Local post-battle statistics and reproducible diagnostics.

const PATH: String = "user://battle-history.jsonl"
const MAX_HISTORY: int = 250 * 1024

var notice: String = ""
var validated_tick: int = 0
var logged: bool = false
var reported: bool = false


func reset() -> void:
	validated_tick = 0
	logged = false
	reported = false


## [param trusted] is false while the campaign behind this battle is unverified: such battles
## earn no achievements and set no records.
func update(
	runner: SimRunner,
	replay: Replay,
	options: GameOptions,
	active: bool,
	trusted: bool = true,
	records: RecordBook = null
) -> void:
	var world := runner.world
	for message in runner.drain_diagnostics():
		Log.info("sim", message)
	if OS.is_debug_build() and not reported and world.tick - validated_tick >= SimWorld.TICK_RATE:
		validated_tick = world.tick
		var problems := world.validate()
		if not problems.is_empty():
			reported = true
			Log.error("sim", "invariants broken: " + " · ".join(problems.slice(0, 5)))
			report(world, replay, options, problems)
	if not active or logged or world.get_winner() == SimWorld.NO_WINNER:
		return
	logged = true
	_record(world, replay)
	PlatformProgress.record_battle(world, replay, trusted)
	if trusted and records != null and world.commander != null and world.commander.endless:
		records.submit_endless(world.commander.waves, replay)


func report(
	world: SimWorld, replay: Replay, options: GameOptions, issues: PackedStringArray
) -> void:
	var saved := BugReport.save(replay, world.tick, issues, Log.log_path, options.snapshot())
	notice = "Report saved in user data" if not saved.is_empty() else "Could not save report"
	if not saved.is_empty():
		Log.info("report", "bug report saved: " + ProjectSettings.globalize_path(saved))


static func _record(world: SimWorld, replay: Replay) -> void:
	var stage: Dictionary = replay.setup.get("campaign", {})
	var record := {
		"schema": 1,
		"seed": world.rng_seed,
		"replay_setup": replay.setup_id,
		"mission": stage.get("mission", ""),
		"day": stage.get("day", 1),
		"winner": world.get_winner(),
		"ticks": world.tick,
		"oaths": replay.setup.get("oaths", 0),
		"difficulty": replay.setup.get("commander", 0),
		"blue": world.alive_count(0),
		"red": world.alive_count(1),
		"checksum": str(world.checksum()),
		"lineup": _lineup(stage),
	}
	if world.commander != null:
		record["waves"] = world.commander.waves
	var file: FileAccess
	if FileAccess.file_exists(PATH):
		file = FileAccess.open(PATH, FileAccess.READ_WRITE)
		if file != null and file.get_length() > MAX_HISTORY:
			file.close()
			DirAccess.rename_absolute(
				ProjectSettings.globalize_path(PATH),
				ProjectSettings.globalize_path(PATH + ".previous")
			)
			file = FileAccess.open(PATH, FileAccess.WRITE)
	else:
		file = FileAccess.open(PATH, FileAccess.WRITE)
	if file != null:
		file.seek_end()
		file.store_line(JSON.stringify(record))
	Log.info(
		"battle",
		"seed %d finished at tick %d, winner %d" % [world.rng_seed, world.tick, world.get_winner()]
	)


static func _lineup(stage: Dictionary) -> Dictionary:
	var counts := {}
	var roster: Array = stage.get("roster", [])
	for row: Dictionary in roster:
		var id := str(row.get("kind", ""))
		counts[id] = DataConvert.to_int(counts.get(id)) + DataConvert.to_int(row.get("fit"))
	return counts
