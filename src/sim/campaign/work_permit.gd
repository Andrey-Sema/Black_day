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
	var cost := fortification_cost(state, db.siege, action, profile)
	if state.gold < cost:
		return "This work costs %d gold." % cost
	if action in [SiegeCommand.Action.BUILD_TOWER, SiegeCommand.Action.BUILD_WALL_TOWER]:
		if not db.siege.can_build_tower(profile):
			return "Choose a tower."
		if state.has_trial(CampaignState.Trial.BARE_WALLS):
			return "Challenge: no new towers or upgrades."
		if CampaignEvents.hard(state) and siege != null:
			var limit := state.event_rules.hard_tower_limit
			if siege.towers.size() + siege.works.towers.size() >= limit:
				return "Hard: at most %d towers on the wall and the field." % limit
		var smithy := CampaignSmithy.tower_refusal(state, profile)
		if not smithy.is_empty():
			return smithy
	if profile == &"mine" and state.powder < state.economy.powder_per_mine:
		return "Keep at least %d powder to detonate a mine." % state.economy.powder_per_mine
	return ""


static func fortification_cost(
	state: CampaignState, catalog: SiegeCatalog, action: SiegeCommand.Action, profile: StringName
) -> int:
	if action == SiegeCommand.Action.REPAIR_FIELD_WALL:
		return CampaignTowerRepair.price(state)
	var order := SiegeCommand.create(0, action, -1, [], profile)
	return Doctrine.discount(
		state, "fort_percent", order.fortification_cost(catalog, state.economy)
	)
