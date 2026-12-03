class_name WorkPermit
extends RefCounted
## Whether the campaign lets the player place a work right now, whatever the spot: the field
## preview shows the answer the order would get (0.18.0, a playtest: a green outline and nothing
## built, because the assault had begun or the gold was short).


## Why [param action] of [param profile] cannot be ordered now in the campaign [param state]
## ("" when it can); [param siege] is the battle's fortress (its towers count for the Hard
## limit).
static func refusal(
	state: CampaignState,
	db: GameDB,
	siege: SiegeBattle,
	action: SiegeCommand.Action,
	profile: StringName
) -> String:
	if not state.can_manage():
		return "Fortification work is available in the morning and at night."
	if action == SiegeCommand.Action.DEMOLISH:
		return ""
	if action == SiegeCommand.Action.BUILD_BUILDING:
		var kind := String(profile)
		if not state.can_build(kind):
			return "This building is unavailable."
		var price := state.building_price(kind)
		return "This building costs %d gold." % price if state.gold < price else ""
	var economy := db.rules.economy
	var definition: SiegeProfile = (
		db.siege.towers.get(profile)
		if action == SiegeCommand.Action.BUILD_TOWER
		else db.siege.traps.get(profile)
	)
	var cost := CampaignFort.cost_of(economy, action, definition)
	cost = Doctrine.discount(state, "fort_percent", cost)
	if state.gold < cost:
		return "This work costs %d gold." % cost
	if action == SiegeCommand.Action.BUILD_TOWER:
		if state.has_trial(CampaignState.Trial.BARE_WALLS):
			return "Challenge: no new towers or upgrades."
		if CampaignEvents.hard(state) and siege != null:
			var limit := state.event_rules.hard_tower_limit
			if siege.towers.size() + siege.works.towers.size() >= limit:
				return "Hard: at most %d towers on the wall and the field." % limit
	if profile == &"mine" and state.powder < economy.powder_per_mine:
		return "Keep at least %d powder to detonate a mine." % economy.powder_per_mine
	return ""
