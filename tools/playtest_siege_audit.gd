extends SceneTree
## Reproducible double-wall playtest. The same inputs must be used for comparisons.


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for seed_value: int in [23, 47, 107]:
		_run(db, seed_value)
	quit()


func _run(db: GameDB, seed_value: int) -> void:
	var replay := BattleSetup.endless_replay(seed_value, 1, 0)
	var world := BattleSetup.from_replay(db, replay)
	var siege := world.siege
	var director := world.commander
	var wall := siege.fortress
	var y := wall.bounds.position.y + 64.0
	for i in range(wall.segments.size() - 2):
		siege.works.build_wall(Vector2(wall.x + 505.0, y + i * 128.0), false)
	for index: int in [wall.gate_index - 1, wall.gate_index + 1, wall.gate_index + 2]:
		siege.build_tower(index, &"ballista")
	siege.works.build_tower(Vector2(wall.x + 400.0, wall.bounds.end.y - 210.0), &"mortar")
	siege.works.build_tower(Vector2(wall.x + 397.0, wall.bounds.end.y - 104.0), &"catapult")
	var decisions := PackedInt32Array()
	var spread := PackedInt32Array()
	var engines := PackedStringArray()
	var samples := 0
	var idle := 0
	var samples_per_lane := PackedInt32Array()
	samples_per_lane.resize(wall.segments.size())
	var costs := PackedInt32Array()
	for tick in 210 * SimWorld.TICK_RATE:
		if world.get_winner() != SimWorld.NO_WINNER:
			break
		var before := world.squads[-1].id if not world.squads.is_empty() else 0
		var wave := director.waves
		var started := Time.get_ticks_usec()
		world.step()
		costs.append(Time.get_ticks_usec() - started)
		if director.waves != wave:
			decisions.append(director.main_section + 1)
			var lanes := {}
			for squad in world.squads:
				if squad.id > before and squad.team == 1 and squad.assault_lane >= 0:
					lanes[squad.assault_lane] = true
			spread.append(lanes.size())
		if tick % SimWorld.TICK_RATE != 0:
			continue
		for engine in siege.machines:
			var kind := String(engine.profile.id)
			if kind not in engines:
				engines.append(kind)
		for squad in world.squads:
			if squad.team != 1 or squad.routed or squad.anchor.x < wall.x:
				continue
			if squad.anchor.x > wall.x + 680.0 or not squad.is_alive():
				continue
			samples += 1
			if (
				squad.members[0].still_ticks >= 5 * SimWorld.TICK_RATE
				and squad.members[0].state == SimUnit.State.IDLE
			):
				idle += 1
	for corpse in world.corpses:
		if corpse.team == 1 and corpse.pos.x > wall.x:
			samples_per_lane[wall.section_at(corpse.pos.y).index] += 1
	var falls := 0
	var peak := 0
	for n in samples_per_lane:
		falls += n
		peak = maxi(peak, n)
	costs.sort()
	var micros := Vector3(
		float(costs[floori((costs.size() - 1) * 0.5)]),
		float(costs[floori((costs.size() - 1) * 0.95)]),
		float(costs[floori((costs.size() - 1) * 0.99)])
	)
	print(
		JSON.stringify(
			{
				"seed": seed_value,
				"ticks": world.tick,
				"lane": Array(decisions),
				"spread": Array(spread),
				"engines": Array(engines),
				"keep_hp": siege.keep.hp,
				"dead_peak": peak,
				"fallen": falls,
				"idle": idle,
				"samples": samples,
				"tick_usec": [micros.x, micros.y, micros.z],
				"checksum": world.checksum()
			}
		)
	)
