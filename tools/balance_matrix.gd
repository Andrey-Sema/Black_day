extends SceneTree
## Balance simulator: every unit type vs every unit type for equal gold, several seeds.
## Prints a win-rate matrix (row unit's win %) as Markdown. Writes reports/balance_matrix.md.
## Usage: godot --headless -s res://tools/balance_matrix.gd -- --gold=1000 --seeds=3
## --full-rate: every decision on every tick (SimSchedule), to compare with the subticks.
## Add --rows=crossbowman,musketeer to compute only those rows (quick checks while tuning).
## --side-balance enables army_balance_v1, --current-siege enables the current playable tuning.

var max_seconds: int = 240
var gap: float = 1800.0
var side_balance: bool = false
var current_siege: bool = false


func _initialize() -> void:
	var gold := 1000
	var seeds := 3
	var only: PackedStringArray = []
	for arg in OS.get_cmdline_user_args():
		if arg == "--full-rate":
			SimSchedule.full_rate(true)  # the reference: every decision on every tick
		elif arg in ["--side-balance", "--current-siege"]:
			side_balance = true
			current_siege = arg == "--current-siege" or current_siege
		elif arg.begins_with("--gold="):
			gold = arg.trim_prefix("--gold=").to_int()
		elif arg.begins_with("--seeds="):
			seeds = arg.trim_prefix("--seeds=").to_int()
		elif arg.begins_with("--gap="):
			gap = clampf(arg.trim_prefix("--gap=").to_float(), 180.0, 2400.0)
		elif arg.begins_with("--rows="):
			only = arg.trim_prefix("--rows=").split(",", false)
		elif arg.begins_with("--seconds="):
			max_seconds = clampi(arg.trim_prefix("--seconds=").to_int(), 20, 240)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var ids: Array = db.units.keys().filter(
		func(id: StringName) -> bool:
			return id != PlayerCaptainDeployment.UNIT and not db.get_unit(id).has_tag(&"civilian")
	)
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	var lines := PackedStringArray()
	lines.append("Win %% of ROW unit vs COLUMN unit, equal gold = %d, seeds = %d\n" % [gold, seeds])
	var header := "| |"
	var divider := "|---|"
	for id: StringName in ids:
		header += " %s |" % id
		divider += "---|"
	if side_balance:
		lines.append(
			"Side tuning: %s (row = player)\n" % ("current" if current_siege else "previous")
		)
	lines.append(header)
	lines.append(divider)
	for row_id: StringName in ids:
		if not only.is_empty() and String(row_id) not in only:
			continue
		var line := "| **%s** |" % row_id
		for col_id: StringName in ids:
			line += " %s |" % _cell(db, row_id, col_id, gold, seeds)
		lines.append(line)
		print(line)
	var text := "\n".join(lines)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://reports"))
	var file := FileAccess.open("res://reports/balance_matrix.md", FileAccess.WRITE)
	file.store_string(text + "\n")
	print("\n" + text)
	quit()


func _cell(db: GameDB, row_id: StringName, col_id: StringName, gold: int, seeds: int) -> String:
	if row_id == col_id:
		return "—"
	var wins := 0.0
	for rng_seed in seeds:
		var world := BattleSetup.open_field(
			db,
			rng_seed,
			BattleSetup.army_for_gold(db, row_id, gold),
			BattleSetup.army_for_gold(db, col_id, gold),
			gap,
			BattleSetup.FIELD,
			side_balance,
			false,
			current_siege
		)
		while (
			world.get_winner() == SimWorld.NO_WINNER
			and world.tick < SimWorld.TICK_RATE * max_seconds
		):
			world.step()
		var winner := world.get_winner()
		if winner == 0:
			wins += 1.0
		elif winner == SimWorld.DRAW or winner == SimWorld.NO_WINNER:
			wins += 0.5
	return "%d" % roundi(wins / seeds * 100.0)
