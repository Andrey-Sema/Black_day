extends SceneTree
## Runtime sample for actual authored defense presets, without drawing or debug probes.
## --case=MISSION --day=FIRST|LAST --challenge=-1|0|1
## [--east] [--replay] [--night] [--weak-west-gate=HP]


func _initialize() -> void:
	var mission := "raven_keep"
	var challenge := 0
	var last := false
	var west := true
	var verify_replay := false
	var profile := false
	var night := false
	var west_gate_hp := -1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--case="):
			mission = arg.trim_prefix("--case=")
		elif arg.begins_with("--challenge="):
			challenge = clampi(arg.trim_prefix("--challenge=").to_int(), -1, 1)
		elif arg == "--day=last":
			last = true
		elif arg == "--east":
			west = false
		elif arg == "--profile":
			profile = true
		elif arg == "--replay":
			verify_replay = true
		elif arg == "--night":
			night = true
		elif arg.begins_with("--weak-west-gate="):
			west_gate_hp = maxi(0, arg.trim_prefix("--weak-west-gate=").to_int())
	if profile and verify_replay:
		printerr("Do not run a second simulation during a timing run")
		quit(2)
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.story.nodes.has(mission) or db.story.is_assault(mission):
		printerr("Not an authored defense mission: ", mission)
		quit(2)
		return
	var row := db.story.nodes[mission]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(row["seed"]),
		DataConvert.to_int(row["difficulty"]),
		DataConvert.to_int(row["oaths"])
	)
	state.story_id = mission
	state.duration = DataConvert.to_int(row["days"])
	state.day = state.duration if last else (mini(2, state.duration) if night else 1)
	state.challenge = challenge
	state.days_before = db.story.order.find(mission)
	if west:
		state.fort["west_field"] = true
	var grant := db.rules.director.story_defense_grant[DataConvert.to_int(row["act"], 1) - 1]
	state.open_balance("carry", state.economy.story_base_gold + grant)
	StoryBot.study(db, state)
	StoryBot.prepare(db, state)
	if night:
		state.phase = CampaignState.Phase.NIGHT
		if west_gate_hp >= 0 and west:
			_damage_gate(state, db, west_gate_hp)
	if not CampaignBattle.begin(state, night):
		printerr("Can't start ", mission)
		quit(2)
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var other: SimWorld
	if verify_replay:
		other = BattleSetup.from_replay(db, Replay.from_dict(replay.to_dict()))
	var issue := ""
	var peak := 0
	var times: Dictionary[int, Array] = {}
	var main_times := PackedInt64Array()
	var west_columns := 0
	var east_columns := 0
	var wall := world.siege.fortress
	if not night and world.front != null and world.front.objective == "sortie":
		StoryBot.order_sortie(world)
		if other != null:
			StoryBot.order_sortie(other)
	while world.get_winner() == SimWorld.NO_WINNER and world.tick <= world.siege.assault_end:
		if profile and world.tick >= 60:
			var population := world.units.size()
			var started := Time.get_ticks_usec()
			world.step()
			var elapsed := Time.get_ticks_usec() - started
			_bot_after_step(world)
			var bin := floori(float(population) / 100.0) * 100
			if not times.has(bin):
				var fresh: Array[int] = []
				times[bin] = fresh
			var samples: Array[int] = times[bin]
			samples.append(elapsed)
			main_times.append(elapsed)
		else:
			_step(world)
		if other != null:
			_step(other)
		if world.tick % SimWorld.TICK_RATE != 0:
			continue
		peak = maxi(peak, world.units.size())
		var counts := Vector2i.ZERO
		for squad in world.allied_squads(1):
			if wall.west_section(squad.assault_lane):
				counts.x += 1
			elif squad.assault_lane >= 0:
				counts.y += 1
		west_columns = maxi(west_columns, counts.x)
		east_columns = maxi(east_columns, counts.y)
		if other != null and world.checksum() != other.checksum():
			issue = "replay mismatch at tick %d" % world.tick
			break
		if world.tick % 100 == 0 and not world.validate().is_empty():
			issue = "; ".join(world.validate())
			break
	var director := world.commander
	var camp := world.camp.spent if world.camp != null else 0
	var cost := director.spent + director.west_spent + camp
	var fits := (
		cost <= director.budget_ceiling
		and director.spent <= director.budget
		and director.west_spent <= director.west_budget
	)
	var final_valid := world.validate()
	var ended := world.get_winner() != SimWorld.NO_WINNER
	var output := {
		"mission": mission,
		"day": state.day,
		"challenge": challenge,
		"west": west,
		"seconds": float(world.tick) / SimWorld.TICK_RATE,
		"peak_units": peak,
		"winning_team": world.get_winner(),
		"west_peak_squads": west_columns,
		"east_peak_squads": east_columns,
		"west_spend": director.west_spent,
		"east_spend": director.spent,
		"camp_spend": camp,
		"day_limit": director.budget_ceiling,
		"budget_pass": fits,
		"finished": ended,
		"keep_hp": world.siege.keep.hp,
		"keep_held_ticks": world.siege.keep.held_ticks,
		"keep_hold_target": world.siege.keep.hold_ticks,
		"captain_fell": world.player_captain_fell,
		"replayed": verify_replay,
		"issue": issue,
		"validation": final_valid,
		"night": night,
		"west_gate_hp": west_gate_hp,
		"checksum": world.checksum(),
	}
	if profile:
		var buckets := {}
		for start: int in times:
			var samples := PackedInt64Array(times[start])
			buckets["%d-%d" % [start, start + 99]] = _stats(samples)
		output["profile"] = {
			"total": _stats(main_times),
			"population_bands": buckets,
			"warmup_ticks": 60,
			"debug": OS.is_debug_build(),
			"engine": Engine.get_version_info()["string"],
			"cpu": OS.get_processor_name(),
		}
	print(JSON.stringify(output))
	quit(0 if ended and fits and issue.is_empty() and final_valid.is_empty() else 1)


func _step(world: SimWorld) -> void:
	world.step()
	_bot_after_step(world)


func _bot_after_step(world: SimWorld) -> void:
	if world.tick % StoryBot.FOCUS_PERIOD == 1:
		if world.front != null and world.front.objective in ["boss", "gates"]:
			StoryBot.focus_threat(world)


func _damage_gate(state: CampaignState, db: GameDB, hp: int) -> void:
	var layout := SiegeBattle.new(db.siege, db.siege.march_field(true))
	CampaignPerimeter.restore(layout, state.fort)
	for piece in layout.fortress.ring.rear_sections():
		if piece.gate:
			piece.hp = mini(piece.max_hp, hp)
			break
	CampaignPerimeter.snapshot(layout, state.fort)


static func _stats(samples: PackedInt64Array) -> Dictionary:
	var count := samples.size()
	if count == 0:
		return {"count": 0}
	samples.sort()
	var total := 0
	for value in samples:
		total += value
	return {
		"count": count,
		"mean_us": float(total) / count,
		"p50_us": samples[ceili(0.50 * count) - 1],
		"p95_us": samples[ceili(0.95 * count) - 1],
		"p99_us": samples[ceili(0.99 * count) - 1],
	}
