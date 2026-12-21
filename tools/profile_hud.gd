extends SceneTree
## HUD method cost without rendering or playing a siege.
## godot --headless --path . -s res://tools/profile_hud.gd

const SAMPLES: int = 2000
const WARMUP: int = 200

var _db: GameDB


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	var army := {&"pikeman": 40, &"swordsman": 30, &"arquebusier": 15, &"gendarme": 15}
	var field := BattleSetup.open_field(_db, 17, army, army)
	var map := Minimap.new()
	root.add_child(map)
	var selected := PackedInt32Array()
	for squad in field.squads:
		if squad.team == 0:
			selected.append(squad.id)
	print(
		(
			"HUD profile: %d soldiers, %d squads; us/call, %d samples"
			% [field.units.size(), field.squads.size(), SAMPLES]
		)
	)
	_sample_map(map, field, selected, false)
	_sample_map(map, field, selected, true)
	var scenario := BattleSetup.commander_replay(17, 1, 0, false)
	var siege := BattleSetup.from_replay(_db, scenario)
	var panel := SiegePanel.new()
	root.add_child(panel)
	panel.bind_scenario(siege.siege)
	var squads: Array[SimSquad] = []
	var times := PackedInt64Array()
	for i in range(-WARMUP, SAMPLES):
		siege.tick = (i + WARMUP) / 6
		var start := Time.get_ticks_usec()
		panel.update_scenario(siege, squads)
		if i >= 0:
			times.append(Time.get_ticks_usec() - start)
	_report("siege panel", times)
	var refresh := HudRefresh.new()
	root.add_child(refresh)
	times.clear()
	for i in range(-WARMUP, SAMPLES):
		siege.tick = (i + WARMUP) / 6
		var start := Time.get_ticks_usec()
		refresh.update_siege(panel, siege, squads)
		if i >= 0:
			times.append(Time.get_ticks_usec() - start)
	_report("siege panel with HudRefresh", times)
	refresh.free()
	map.free()
	panel.free()
	quit()


func _sample_map(map: Minimap, field: SimWorld, ids: PackedInt32Array, moving: bool) -> void:
	var times := PackedInt64Array()
	var view := Rect2(400, 200, 1200, 700)
	for i in range(-WARMUP, SAMPLES):
		field.tick = (i + WARMUP) / 6
		if moving:
			view.position.x = 400.0 + posmod(i, 120)
		var start := Time.get_ticks_usec()
		map.update_map(field, view, ids)
		if i >= 0:
			times.append(Time.get_ticks_usec() - start)
	_report("minimap camera moving" if moving else "minimap camera still", times)


func _report(label: String, times: PackedInt64Array) -> void:
	var total := 0
	for value in times:
		total += value
	times.sort()
	print(
		(
			"%s: mean %.2f, p50 %d, p95 %d, p99 %d"
			% [
				label,
				float(total) / times.size(),
				times[times.size() / 2],
				times[times.size() * 95 / 100],
				times[times.size() * 99 / 100]
			]
		)
	)
