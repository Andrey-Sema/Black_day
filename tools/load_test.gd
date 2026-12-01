extends SceneTree
## Load test: a mixed open-field battle at several sizes. Reports tick cost (mean, p95, worst),
## static memory, simulation events per second and, when the world has battle chatter, lines
## spoken per minute. Headless numbers say nothing about rendering or FPS.
## Usage: godot --headless -s res://tools/load_test.gd -- --sizes=100,300,600,1200 --seconds=90
## --talk adds battle chatter (0.15.0), as in the real battles.

const DEFAULT_SIZES: PackedInt32Array = [100, 300, 600, 1200]

var talk: bool = false


func _initialize() -> void:
	var sizes := DEFAULT_SIZES
	var seconds := 90
	var seed_value := 1
	for arg in OS.get_cmdline_user_args():
		if arg == "--no-native":
			NativeBridge.enabled = false  # the GDScript reference (docs/CPP_MODULES.md)
		elif arg == "--talk":
			talk = true
		if arg.begins_with("--sizes="):
			sizes = PackedInt32Array()
			for part in arg.trim_prefix("--sizes=").split(",", false):
				sizes.append(part.to_int())
		elif arg.begins_with("--seconds="):
			seconds = clampi(arg.trim_prefix("--seconds=").to_int(), 5, 600)
		elif arg.begins_with("--seed="):
			seed_value = arg.trim_prefix("--seed=").to_int()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	print("| fighters | ticks | mean ms | p95 ms | worst ms | memory MB | events/s | lines/min |")
	print("|---:|---:|---:|---:|---:|---:|---:|---:|")
	for size in sizes:
		_measure(db, size, seconds, seed_value)
	quit()


func _measure(db: GameDB, fighters: int, seconds: int, seed_value: int) -> void:
	var per_side := fighters / 2
	# Squads per kind from the share of soldiers and the kind's squad size (0.17.0: sizes
	# grew; the old fixed divisors fielded twice the soldiers asked for, and the gendarmes
	# made up the rest in squads, not soldiers).
	var shares := {
		&"pikeman": 25, &"swordsman": 25, &"militia": 10, &"archer": 15, &"arquebusier": 15
	}
	var army := {}
	var placed := 0
	for kind: StringName in shares:
		var size := db.get_unit(kind).squad_size
		army[kind] = per_side * DataConvert.to_int(shares[kind]) / 100 / size
		placed += DataConvert.to_int(army[kind]) * size
	army[&"gendarme"] = maxi(0, per_side - placed) / db.get_unit(&"gendarme").squad_size
	var world := BattleSetup.open_field(db, seed_value, army, army)
	world.morale = BattleMorale.new()  # the real battles (sieges) run with morale
	if talk and db.talk != null:
		var replay := Replay.new()
		replay.rng_seed = seed_value
		replay.setup = {"talk": true}
		BattleSetup.install_talk(world, replay)
	var costs := PackedInt32Array()
	var events := 0
	var memory_peak := OS.get_static_memory_usage()
	var limit := SimWorld.TICK_RATE * seconds
	while world.get_winner() == SimWorld.NO_WINNER and costs.size() < limit:
		var started := Time.get_ticks_usec()
		world.step()
		costs.append(Time.get_ticks_usec() - started)
		events += world.events.size()
		if costs.size() % SimWorld.TICK_RATE == 0:
			memory_peak = maxi(memory_peak, OS.get_static_memory_usage())
	var ticks := maxi(1, costs.size())
	var total := 0
	for cost in costs:
		total += cost
	costs.sort()
	var spoken := world.talk.spoken if world.talk != null else -1
	var minutes := float(ticks) / SimWorld.TICK_RATE / 60.0
	print(
		(
			"| %d | %d | %.2f | %.2f | %.2f | %.1f | %.0f | %s |"
			% [
				world.units.size() if costs.is_empty() else fighters,
				ticks,
				total / 1000.0 / ticks,
				costs[floori((ticks - 1) * 0.95)] / 1000.0,
				costs[ticks - 1] / 1000.0,
				memory_peak / 1048576.0,
				events / (float(ticks) / SimWorld.TICK_RATE),
				"-" if spoken < 0 else "%.1f" % (spoken / minutes),
			]
		)
	)
