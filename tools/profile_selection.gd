extends SceneTree
## CPU cost of the real selection panel, without a GPU or simulation ticks.
## Run on both revisions: godot --headless --path . -s res://tools/profile_selection.gd

const SAMPLES := 2000
const WARMUP := 300


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var army := {&"pikeman": 40, &"swordsman": 30, &"arquebusier": 15, &"gendarme": 15}
	var field := BattleSetup.open_field(db, 17, army, {&"militia": 1})
	var selection := SelectionPanel.new()
	root.add_child(selection)
	var squads: Array[SimSquad] = []
	for squad in field.squads:
		if squad.team == 0:
			squads.append(squad)
	for count: int in [0, 1, 20, squads.size()]:
		_measure(selection, squads.slice(0, count), db)
	selection.free()
	quit()


func _measure(panel: SelectionPanel, squads: Array[SimSquad], db: GameDB) -> void:
	var orders := BattleOrders.new()
	var elapsed := PackedInt64Array()
	for i in range(-WARMUP, SAMPLES):
		var start := Time.get_ticks_usec()
		panel.update_selection(squads, orders, i, db.rules.heroes)
		if i >= 0:
			elapsed.append(Time.get_ticks_usec() - start)
	var total := 0
	for value: int in elapsed:
		total += value
	elapsed.sort()
	print(
		(
			"%d squads, %d calls: mean %.2f us, p50 %d, p95 %d, p99 %d"
			% [
				squads.size(),
				SAMPLES,
				float(total) / SAMPLES,
				elapsed[999],
				elapsed[1899],
				elapsed[1979]
			]
		)
	)
