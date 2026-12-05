extends SceneTree
## Reproducible double-wall playtest. The same inputs must be used for comparisons.
## A quick matched sample: -- --seed=47 --seconds=90. The default checks three seeds.
## --artillery adds the friend's guns of the 0.20 playtest: catapult and ballista towers on the
## keep's wall and a ballista and a catapult between the two walls.


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var seeds: Array[int] = [23, 47, 107]
	var seconds := 210
	var artillery := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			seeds = [arg.trim_prefix("--seed=").to_int()]
		elif arg.begins_with("--seconds="):
			seconds = clampi(arg.trim_prefix("--seconds=").to_int(), 1, 210)
		elif arg == "--no-native":
			NativeBridge.enabled = false
		elif arg == "--artillery":
			artillery = true
	for seed_value in seeds:
		if not _run(db, seed_value, seconds, artillery):
			quit(1)
			return
	quit()


func _run(db: GameDB, seed_value: int, seconds: int, artillery: bool) -> bool:
	var replay := BattleSetup.endless_replay(seed_value, 1, 0)
	var world := BattleSetup.from_replay(db, replay)
	var siege := world.siege
	var director := world.commander
	var wall := siege.fortress
	var notice := PlaytestDoubleWall.stage(siege)
	if not notice.is_empty():
		push_error("Double-wall fixture failed: " + notice)
		return false
	if artillery:
		notice = _guns(siege)
		if not notice.is_empty():
			push_error("Artillery fixture failed: " + notice)
			return false
	var line_x := siege.works.walls[0].center.x
	var keep_full := siege.keep.hp
	var keep_hit_tick := -1
	var sections_down := 0
	var lip := siege.works.wall_rect(siege.works.walls[-1]).end.y
	var initial_outer_count := siege.works.walls.size()
	var entered: Dictionary[int, bool] = {}
	var broke_tick := -1
	var decisions := PackedInt32Array()
	var spread := PackedInt32Array()
	var engines := PackedStringArray()
	var samples := 0
	var idle := 0
	var samples_per_lane := PackedInt32Array()
	samples_per_lane.resize(wall.segments.size())
	var costs := PackedInt32Array()
	for tick in seconds * SimWorld.TICK_RATE:
		if world.get_winner() != SimWorld.NO_WINNER:
			break
		var before := world.squads[-1].id if not world.squads.is_empty() else 0
		var wave := director.waves
		var started := Time.get_ticks_usec()
		world.step()
		costs.append(Time.get_ticks_usec() - started)
		if broke_tick < 0 and siege.works.walls.size() < initial_outer_count:
			broke_tick = world.tick
		if keep_hit_tick < 0 and siege.keep.hp < keep_full:
			keep_hit_tick = world.tick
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
			if squad.anchor.x < line_x - 35.0 and not entered.has(squad.id):
				entered[squad.id] = squad.anchor.y < lip
			if (
				squad.members[0].still_ticks >= 5 * SimWorld.TICK_RATE
				and squad.members[0].state == SimUnit.State.IDLE
			):
				idle += 1
	for section in wall.segments:
		sections_down += int(section.hp <= 0)
	for corpse in world.corpses:
		if corpse.team == 1 and corpse.pos.x > wall.x:
			samples_per_lane[wall.section_at(corpse.pos.y).index] += 1
	var falls := 0
	var peak := 0
	for n in samples_per_lane:
		falls += n
		peak = maxi(peak, n)
	costs.sort()
	if costs.is_empty():
		return false
	var front_entries := 0
	for ahead: bool in entered.values():
		front_entries += int(ahead)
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
				"first_keep_damage_tick": keep_hit_tick,
				"sections_down": sections_down,
				"winner": world.get_winner(),
				"wall_modules": initial_outer_count,
				"first_outer_breach_tick": broke_tick,
				"squads_inside_outer_sampled": entered.size(),
				"squads_inside_above_return_sampled": front_entries,
				"dead_peak": peak,
				"fallen": falls,
				"idle": idle,
				"samples": samples,
				"tick_usec": [micros.x, micros.y, micros.z],
				"checksum": world.checksum()
			}
		)
	)
	return true


## Catapult and ballista towers on the wall around the gate and two guns between the walls.
static func _guns(siege: SiegeBattle) -> String:
	var wall := siege.fortress
	var gate := wall.gate_index
	var kinds: Array[StringName] = [&"catapult", &"ballista", &"catapult", &"ballista"]
	var lanes: Array[int] = [gate - 2, gate - 1, gate + 1, gate + 2]
	for i in kinds.size():
		var lane := clampi(lanes[i], 0, wall.segments.size() - 1)
		if siege.tower_on(lane) == null:
			siege.build_tower(lane, kinds[i])
	var inner_x := wall.x + 170.0
	for spot: Array in [[&"ballista", 0.35], [&"catapult", 0.62]]:
		var y := wall.bounds.position.y + wall.bounds.size.y * DataConvert.to_float(spot[1])
		if siege.works.build_tower(Vector2(inner_x, y), spot[0] as StringName) == null:
			return "no room for a %s between the walls" % spot[0]
	return ""
