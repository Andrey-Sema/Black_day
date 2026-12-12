extends SceneTree
## Phase timing of the actual SimWorld.step(), including command processing and cleanup.
## Usage: godot --headless -s res://tools/profile_phases.gd -- --units=300 --siege --ticks=1200
## --full-rate: every decision on every tick (SimSchedule.full_rate), the reference battle.
## Samples cover ticks after --warmup (default 40). Always compare unit counts and checksums.

const SCENARIO = preload("res://tools/profile_sim.gd")

var _phase_usec: Dictionary[StringName, Array] = {}
var _at: int = 0


func _initialize() -> void:
	var per_side := 300
	var max_ticks := 1800
	var warmup := 40
	var siege := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--full-rate":
			SimSchedule.full_rate(true)  # every decision on every tick (docs/tasks/SUBTICK_SCHEDULER.md)
		elif arg == "--no-native":
			NativeBridge.enabled = false
		elif arg == "--siege":
			siege = true
		elif arg.begins_with("--units="):
			per_side = maxi(1, arg.trim_prefix("--units=").to_int())
		elif arg.begins_with("--ticks="):
			max_ticks = maxi(1, arg.trim_prefix("--ticks=").to_int())
		elif arg.begins_with("--warmup="):
			warmup = maxi(0, arg.trim_prefix("--warmup=").to_int())
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var army := SCENARIO._army(db, per_side)
	var world := SCENARIO._siege(db, army) if siege else BattleSetup.open_field(db, 1, army, army)
	var initial := world.units.size()
	for i in warmup:
		if world.get_winner() == SimWorld.NO_WINNER:
			world.step()
	var ticks: Array[int] = []
	while world.get_winner() == SimWorld.NO_WINNER and ticks.size() < max_ticks:
		var start := Time.get_ticks_usec()
		_at = start
		world.step(_record)
		ticks.append(Time.get_ticks_usec() - start)
	if ticks.is_empty():
		push_error("No samples: reduce warmup or choose a larger army")
		quit(1)
		return
	print(
		(
			"%s | units %d→%d | tick %d | samples %d | checksum %d"
			% [
				"siege" if siege else "field",
				initial,
				world.units.size(),
				world.tick,
				ticks.size(),
				world.checksum()
			]
		)
	)
	_summary("tick", ticks)
	for phase in _phase_usec:
		var samples: Array[int] = _phase_usec[phase]
		_summary(String(phase), samples)
	quit()


func _record(phase: StringName) -> void:
	var now := Time.get_ticks_usec()
	if not _phase_usec.has(phase):
		var fresh: Array[int] = []
		_phase_usec[phase] = fresh
	var samples: Array[int] = _phase_usec[phase]
	samples.append(now - _at)
	_at = Time.get_ticks_usec()


static func _summary(label: String, samples: Array[int]) -> void:
	var sum := 0
	for value in samples:
		sum += value
	samples.sort()
	var count := samples.size()
	print(
		(
			"%s | n %d | avg %.3f ms | p95 %.3f ms | p99 %.3f ms"
			% [
				label,
				count,
				sum / 1000.0 / count,
				samples[ceili(count * 0.95) - 1] / 1000.0,
				samples[ceili(count * 0.99) - 1] / 1000.0,
			]
		)
	)
