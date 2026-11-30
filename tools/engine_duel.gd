extends SceneTree
## Enemy artillery against towers (EngineAim): how many hits each engine needs for each tower at
## levels 1 and 3, and a duel of one engine against one level-1 tower in front of it (who
## falls first and when, 150 s at most). The target band: no tower falls to fewer than 3 hits,
## none takes more than 14.
## Usage: godot --headless -s res://tools/engine_duel.gd

const ENGINES: Array[StringName] = [&"catapult", &"ballista", &"trebuchet", &"bombard"]


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var catalog := db.siege
	var towers: Array[StringName] = []
	for id: StringName in catalog.towers:
		towers.append(id)
	print("Hits to destroy a tower (level 1 / level 3):")
	var header := "| tower | hp 1/3 |"
	for engine in ENGINES:
		header += " %s (%d) |" % [engine, catalog.machines[engine].tower_damage]
	print(header)
	print("|---|---:|" + "---:|".repeat(ENGINES.size()))
	var low := 1000
	var high := 0
	for id in towers:
		var tower := SiegeTower.new(0, catalog.towers[id], 100)
		var first := tower.max_hp(catalog)
		tower.level = 3
		var last := tower.max_hp(catalog)
		var row := "| %s | %d/%d |" % [id, first, last]
		for engine in ENGINES:
			var damage := maxi(1, catalog.machines[engine].tower_damage)
			var a := ceili(float(first) / damage)
			var b := ceili(float(last) / damage)
			low = mini(low, a)
			high = maxi(high, b)
			row += " %d / %d |" % [a, b]
		print(row)
	print("Fewest hits: %d, most: %d" % [low, high])
	print("")
	print("Duel: one engine against one level-1 tower (s until it falls; '-' stands):")
	print("| tower | " + " | ".join(ENGINES) + " |")
	print("|---|" + "---|".repeat(ENGINES.size()))
	for id in towers:
		var row := "| %s |" % id
		for engine in ENGINES:
			row += " %s |" % _duel(db, id, engine)
		print(row)
	quit()


func _duel(db: GameDB, tower_id: StringName, engine_id: StringName) -> String:
	var world := SimWorld.new(db, 7, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var siege := world.siege
	var section := siege.fortress.segments[siege.fortress.gate_index + 1]
	siege.build_tower(section.index, tower_id)
	var tower := siege.tower_on(section.index)
	var profile := db.siege.machines[engine_id]
	var start := siege.fortress.face(section, 1, profile.reach + 250.0)
	var engine := siege.add_machine(engine_id, section.index, start)
	world.spawn_squad(&"militia", 0, Vector2(300.0, 300.0), Vector2.RIGHT)
	var tower_fell := -1
	var engine_fell := -1
	for tick in SimWorld.TICK_RATE * 150:
		world.step()
		if tower_fell < 0 and tower.hp <= 0:
			tower_fell = tick
		if engine_fell < 0 and not engine.active():
			engine_fell = tick
		if tower_fell >= 0 or engine_fell >= 0:
			break
	if tower_fell >= 0:
		return "tower %.0f s (%d shots)" % [tower_fell / float(SimWorld.TICK_RATE), engine.shots]
	if engine_fell >= 0:
		return (
			"engine %.0f s, tower %d%%"
			% [engine_fell / float(SimWorld.TICK_RATE), tower.hp * 100 / tower.max_hp(db.siege)]
		)
	return "-"
