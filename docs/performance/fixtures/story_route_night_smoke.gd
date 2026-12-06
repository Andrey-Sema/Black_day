extends SceneTree
## Authored route/configuration smoke; does not play any battles.


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var incoming: Dictionary[String, String] = {}
	for parent in db.story.order:
		for child in db.story.next_after(parent):
			incoming[child] = parent
	var issues: PackedStringArray = []
	var defense := 0
	var assault := 0
	var checked_days := 0
	var checked_nights := 0
	var max_defense_gold := 0
	var max_assault_gold := 0
	var four_gate_worlds := 0
	for id in db.story.order:
		var profile := StoryProfile.new()
		if incoming.has(id):
			profile.completed.append(incoming[id])
		var state := profile.prepare(db, id)
		if state == null:
			issues.append(id + ": unable to prepare from its incoming route")
			continue
		var attack := db.story.is_assault(id)
		if state.story_assault != attack:
			issues.append(id + ": wrong state route")
		if attack:
			assault += 1
		else:
			defense += 1
		var at_start := CampaignBattle.scenario(state, db)
		var world := BattleSetup.from_replay(db, at_start)
		if world.siege == null:
			issues.append(id + ": missing siege on the new route")
			continue
		var old_bounds := db.siege.march_field()
		if attack:
			if (
				at_start.setup_id != "story_assault"
				or world.assault_player == null
				or not world.assault_player.prioritize_keep
				or world.siege.fortress.west_field
				or world.bounds != old_bounds
				or world.assault_player.field_camp == null
			):
				issues.append(id + ": expedition mode not isolated")
			elif world.assault_player.starting_gold != state.gold:
				issues.append(id + ": quoted and live expedition purses differ")
			if world.assault_player != null:
				for unit_kind in world.assault_player.offers:
					if not StoryAssault.eligible(db.get_unit(unit_kind)):
						issues.append(id + ": ineligible expedition offer " + str(unit_kind))
		else:
			var wall := world.siege.fortress
			if (
				world.commander == null
				or not world.commander.west_front
				or world.assault_player != null
				or not wall.west_field
				or world.bounds.position.x != old_bounds.position.x - 300.0
				or world.bounds.end != old_bounds.end
			):
				issues.append(id + ": western defense extent/installation mismatch")
			var total_gates := 0
			var west_gates := 0
			for section in wall.segments:
				if section.gate:
					total_gates += 1
			for section in wall.ring.rear_sections():
				if section.gate:
					total_gates += 1
					west_gates += 1
			if total_gates == 4 and west_gates == 2:
				four_gate_worlds += 1
			else:
				issues.append(id + ": does not have two west and two east gates")
		for issue in world.validate():
			issues.append(id + ": " + str(issue))
		for level: int in [-1, 0, 1]:
			state.challenge = level
			for day in range(1, state.duration + 1):
				state.day = day
				state.phase = CampaignState.Phase.MORNING
				var prefix := "%s/%d/%d: " % [id, day, level]
				var state_fort: Dictionary = state.fort
				var settings := {"fort": state_fort}
				StoryEnemyBudget.configure(state, db, false, settings)
				var east := DataConvert.to_int(settings.get("story_budget"))
				var west := DataConvert.to_int(settings.get("west_budget"))
				var day_cap := DataConvert.to_int(settings.get("story_budget_limit"))
				var cap := db.rules.director.story_daily_enemy_cap
				checked_days += 1
				if east <= 0 or east + west > day_cap or day_cap > cap:
					issues.append(prefix + "invalid daytime allocation")
				if attack:
					var purse := StoryAssault.budget(db, state, east)
					StoryAssault.fund(state, db)
					max_assault_gold = maxi(max_assault_gold, purse)
					if west != 0 or not state.audit().is_empty() or state.gold != purse:
						issues.append(prefix + "wrong expedition budget")
				else:
					max_defense_gold = maxi(max_defense_gold, east + west)
					if west <= 0:
						issues.append(prefix + "no western army budget")
					if CampaignBattle.raid_due(state):
						checked_nights += 1
						var night := {"fort": state_fort}
						StoryEnemyBudget.configure(state, db, true, night)
						var reserve := DataConvert.to_int(night.get("story_budget"))
						if (
							reserve <= 0
							or east + west + reserve > cap
							or day_cap + reserve != cap
							or not DataConvert.to_bool(night.get("west_raid"))
							or night.has("west_budget")
						):
							issues.append(prefix + "wrong night/combined budget")
	print(
		JSON.stringify(
			{
				"defense": defense,
				"assault": assault,
				"days": checked_days,
				"nights": checked_nights,
				"four_gate_worlds": four_gate_worlds,
				"max_defense_gold": max_defense_gold,
				"max_assault_gold": max_assault_gold,
				"issues": issues
			}
		)
	)
	quit(0 if issues.is_empty() and defense == 52 and assault == 28 else 1)
