class_name ChallengeLevel
extends RefCounted
## The story's three levels, easy (-1), medium (0) and hard (1): what choosing one does to a
## scene that has just been prepared. The enemy's side: StoryEnemyBudget, CampaignBattle.


## Sets the level of [param state]; its opening purse follows (economy.challenge_gold_percent).
## Only the scene's own gold is cut, never the savings carried into it.
static func choose(state: CampaignState, value: int) -> void:
	state.challenge = clampi(value, -1, 1)
	if state.story_id.is_empty() or state.story_assault or state.ledger.entries.is_empty():
		return  # an assault's purse is funded from the enemy's side (StoryAssault.fund)
	var opening := state.ledger.entries[0]
	var reason := str(opening["reason"])
	if reason not in ["start", "carry"]:
		return
	var economy := state.economy
	var base := economy.start_gold if reason == "start" else economy.story_base_gold
	var given := DataConvert.to_int(opening["amount"])
	var cut := mini(base - economy.by_challenge(base, state.challenge), given)
	opening["amount"] = given - cut
	state.gold -= cut
