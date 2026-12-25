class_name TrialPowers
extends RefCounted
## The author's test mode between battles (docs/TEST_MODE.md): what a trial campaign may be
## given or spared on request. The battle's own powers are TestCommand.

const PHASE := CampaignState.Phase


## A story profile standing before scene [param id], with every earlier scene won, or null.
static func open_scene(db: GameDB, id: String, name: String) -> StoryProfile:
	if not db.story.nodes.has(id):
		return null
	var profile := StoryProfile.new()
	profile.name = name
	profile.verified = false
	profile.completed = predecessors(db.story, id)
	return profile if profile.prepare(db, id) != null else null


## The scenes won before [param id]: a whole route from the story's start, through the first
## scene that leads to each step. Its length sets the enemy's escalation, as in a real campaign.
static func predecessors(story: StoryCatalog, id: String) -> PackedStringArray:
	var route := PackedStringArray()
	var step := id
	while true:
		var previous := ""
		for candidate: String in story.order:
			if step in story.next_after(candidate):
				previous = candidate
				break
		if previous.is_empty() or previous in route:
			break
		route.insert(0, previous)
		step = previous
	return route


## Carries out [param action] and says what happened (an English template for the notice), or
## "" when it does not apply now. Only for a campaign marked as a trial.
static func apply(state: CampaignState, action: String, amount: int) -> String:
	if state.verified or not state.ledger.is_trial():
		return ""
	match action:
		"trial_gold":
			var added := state.earn(CampaignLedger.TRIAL_REASON, maxi(0, amount))
			if added < amount:
				return "The treasury is full: %d gold." % state.gold
			return "Test mode: +%d gold." % added
		"trial_stocks":
			state.powder = state.powder_cap()
			state.mana = state.mana_cap()
			return "Test mode: powder and crystals are full."
		"trial_heal":
			for squad in state.roster:
				var wounded: Array = squad["wounded"]
				squad["fit"] = DataConvert.to_int(squad["fit"]) + wounded.size()
				wounded.clear()
			return "Test mode: every wounded soldier is back."
		"trial_skip":
			return _skip(state)
	return ""


## The day's assault, or the night's raid, counts as held without a fight.
static func _skip(state: CampaignState) -> String:
	if state.phase == PHASE.MORNING:
		state.phase = PHASE.NIGHT
		_quiet_day(state)
		state.summary = "Test mode: the assault was skipped."
		return state.summary
	if state.phase == PHASE.NIGHT and not state.raided:
		state.raided = true
		return "Test mode: there will be no raid tonight."
	return ""


## What a day leaves for the next one even when nobody fought: the enemy has seen the walls
## and his camp has stood a day. Without them the C++ owner refuses the next morning.
static func _quiet_day(state: CampaignState) -> void:
	if state.story_assault or state.day >= state.duration:
		return
	var walls: Array = state.fort.get("walls", [])
	var seen := AssaultIntel.new()
	seen.lanes.resize(walls.size())
	state.assault_intel = seen.write()
	state.enemy_camp["day"] = state.day
