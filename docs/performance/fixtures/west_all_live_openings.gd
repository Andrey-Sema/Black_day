extends SceneTree
## Breadth-only: let all authored defense openings deploy their actual AI columns.


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var incoming: Dictionary[String, String] = {}
	for parent in db.story.order:
		for child in db.story.next_after(parent):
			incoming[child] = parent
	var force_veteran := "--force-veteran" in OS.get_cmdline_user_args()
	var issues: PackedStringArray = []
	var late: PackedStringArray = []
	var days := 0
	var nights := 0
	var single_nights := 0
	var split_nights := 0
	var launch_peak := 0
	var max_ticks := 0
	for id in db.story.order:
		if db.story.is_assault(id):
			continue
		var profile := StoryProfile.new()
		if incoming.has(id):
			profile.completed.append(incoming[id])
		var state := profile.prepare(db, id)
		if state == null or not CampaignBattle.begin(state, false):
			issues.append(id + ": cannot begin day")
			continue
		var day := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var day_result := _first_columns(day, 900)
		if day_result.x > 0 and day_result.y > 0:
			days += 1
			max_ticks = maxi(max_ticks, day.tick)
			launch_peak = maxi(launch_peak, day.units.size())
		else:
			late.append(
				(
					"%s: day west=%d east=%d tick=%d budget=%d spent=%d"
					% [
						id,
						day_result.x,
						day_result.y,
						day.tick,
						day.commander.west_budget,
						day.commander.west_spent
					]
				)
			)
		var camp_spend := day.camp.spent if day.camp != null else 0
		if (
			day.commander.spent + day.commander.west_spent + camp_spend
			> day.commander.budget_ceiling
		):
			issues.append(id + ": daylight budget overflow")
		for issue in day.validate():
			issues.append(id + ": " + issue)
		state.phase = CampaignState.Phase.NIGHT
		state.day = 2
		if not CampaignBattle.raid_due(state):
			continue
		var fortress := day.siege.fortress
		var perimeter: Array = state.fort.get("perimeter", [])
		if perimeter.is_empty():
			state.fort["perimeter"] = perimeter
			for piece in fortress.ring.pieces:
				perimeter.append(piece.hp)
		for section in fortress.ring.rear_sections():
			if section.gate and not perimeter.is_empty():
				perimeter[section.index - fortress.segments.size()] = 180
				break
		if force_veteran:
			state.difficulty = AssaultDirector.Difficulty.VETERAN
			state.challenge = 0
		if not CampaignBattle.begin(state, true):
			issues.append(id + ": cannot begin scheduled night")
			continue
		var night := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var commander := night.commander
		var split := (
			commander.difficulty >= AssaultDirector.Difficulty.VETERAN
			or (commander.oaths & AssaultDirector.Oath.DOUBLE_FRONT) != 0
		)
		var night_result := _first_columns(night, 240 if split else 1)
		if split:
			split_nights += 1
		if not split and night_result.x == 0 and night_result.y > 0:
			single_nights += 1
		elif split and night_result.x > 0 and night_result.y > 0:
			nights += 1
		else:
			late.append(
				(
					"%s: night west=%d east=%d tick=%d"
					% [id, night_result.x, night_result.y, night.tick]
				)
			)
		if night.commander.spent > night.commander.budget_ceiling:
			issues.append(id + ": night budget overflow")
		for issue in night.validate():
			issues.append(id + ": " + issue)
	print(
		(
			JSON
			. stringify(
				{
					"days_with_both_columns": days,
					"eligible_weak_gate_nights_with_both_columns": nights,
					"night_split_eligible": split_nights,
					"night_expected_single_front": single_nights,
					"forced_veteran": force_veteran,
					"max_first_both_tick": max_ticks,
					"max_initial_population": launch_peak,
					"not_seen_in_window": late,
					"issues": issues,
				}
			)
		)
	)
	quit(0 if late.is_empty() and issues.is_empty() and days == 52 else 1)


func _first_columns(world: SimWorld, timeout_ticks: int) -> Vector2i:
	var wall := world.siege.fortress
	var first := Vector2i.ZERO
	while world.tick < timeout_ticks and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
		for squad in world.squads:
			if squad.team != 1 or not squad.is_alive():
				continue
			if wall.west_section(squad.assault_lane) and squad.anchor.x < wall.ring.rear_x:
				if first.x == 0:
					first.x = world.tick
			elif squad.assault_lane >= 0 and squad.anchor.x > wall.x:
				if first.y == 0:
					first.y = world.tick
		if first.x > 0 and first.y > 0:
			return first
	return first
