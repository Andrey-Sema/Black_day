extends SceneTree
## Measures simulation cost per tick for a large battle. --units is the count per side.
## Usage: godot --headless -s res://tools/profile_sim.gd -- --units=500 [--siege|--defend]
## --full-rate: every decision on every tick (SimSchedule.full_rate), the reference battle.

const SIEGE_VERSION: int = 2


func _initialize() -> void:
	var per_side := 300
	var defend := false
	var siege := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--full-rate":
			SimSchedule.full_rate(true)  # every decision on every tick (docs/tasks/SUBTICK_SCHEDULER.md)
		elif arg == "--no-native":
			NativeBridge.enabled = false  # the GDScript reference (docs/CPP_MODULES.md)
		elif arg.begins_with("--units="):
			per_side = maxi(1, arg.trim_prefix("--units=").to_int())
		elif arg == "--defend":
			defend = true
		elif arg == "--siege":
			siege = true
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var army := _army(db, per_side)
	var world := _siege(db, army) if siege else BattleSetup.open_field(db, 1, army, army)
	if defend:
		world.set_team_advance(0, 0.0)
	if siege:
		print("profile_sim siege v", SIEGE_VERSION)
		if not _valid(world):
			quit(1)
			return
	var initial := world.units.size()
	var total := 0
	var ticks := 0
	var costs := PackedInt32Array()
	while world.get_winner() == SimWorld.NO_WINNER and ticks < SimWorld.TICK_RATE * 120:
		var started := Time.get_ticks_usec()
		world.step()
		var cost := Time.get_ticks_usec() - started
		total += cost
		costs.append(cost)
		ticks += 1
		if siege and ticks % 100 == 0 and not _valid(world):
			quit(1)
			return
	if siege and not _valid(world):
		quit(1)
		return
	costs.sort()
	print(
		(
			(
				"%s | units %d | ticks %d | avg %.2f ms | p95 %.2f ms | p99 %.2f ms"
				+ " | worst %.2f ms | checksum %d"
			)
			% [
				"siege" if siege else "field",
				initial,
				ticks,
				total / 1000.0 / ticks,
				costs[floori((ticks - 1) * 0.95)] / 1000.0,
				costs[floori((ticks - 1) * 0.99)] / 1000.0,
				costs[-1] / 1000.0,
				world.checksum()
			]
		)
	)
	quit()


## Check outside the timed step. The separate audit validates every tick.
static func _valid(world: SimWorld) -> bool:
	var issues := world.validate()
	if not issues.is_empty():
		printerr("Invalid siege v%d at tick %d: %s" % [SIEGE_VERSION, world.tick, issues])
	return issues.is_empty()


static func _army(db: GameDB, count: int) -> Dictionary:
	var army := {}
	var remaining := count
	var shares: Dictionary[StringName, int] = {
		&"pikeman": 30, &"swordsman": 30, &"arquebusier": 20, &"gendarme": 20
	}
	for kind in shares:
		var size := db.get_unit(kind).squad_size
		var squads := count * shares[kind] / 100 / size
		army[kind] = squads
		remaining -= squads * size
	army[&"captain"] = remaining  # a captain occupies one slot
	return army


static func _siege(db: GameDB, army: Dictionary) -> SimWorld:
	var field := db.siege.march_field()
	var world := SimWorld.new(db, 1, field)
	BattleSetup.deploy(world, 0, army, 770.0, Vector2.RIGHT)
	BattleSetup.deploy(world, 1, army, 1620.0, Vector2.LEFT)
	world.set_team_advance(0, 0.0)
	world.set_team_advance(1, -1.0)
	SiegeSetup.install(world, false)
	world.morale = BattleMorale.new()
	var siege := world.siege
	for section in siege.fortress.segments:
		if section.index % 4 == 0:
			siege.damage_wall(world, section, section.hp)
		else:
			siege.build_tower(section.index, &"arrow")
		if section.index % 2 == 0:
			siege.build_trap(section.index, &"caltrops")
	return world
