class_name UiAvailability
extends RefCounted
## Present existing purchase and progression restrictions as actionable UI reasons.


static func hire(state: CampaignState, db: GameDB, button: Button) -> String:
	if state.phase != CampaignState.Phase.MORNING:
		return UiHints.HIRE_MORNING
	if db != null:
		var def := db.get_unit(StringName(str(button.get_meta("unit", ""))))
		if state.has_trial(CampaignState.Trial.ARCHERS_ONLY) and not def.is_ranged():
			return "Challenge: only shooters may be hired."
		var lock := HolyOrders.hire_lock(db, state, def)
		if not lock.is_empty():
			return lock
	if state.roster.size() >= state.squad_cap():
		return "Free a squad slot before hiring."
	return _gold_blocker(state, button)


static func building(state: CampaignState, button: Button) -> String:
	var kind := str(button.get_meta("building", ""))
	if not state.can_build(kind):
		if kind == "tenement" and state.building_count(kind) < state.building_limit(kind, true):
			return "Household capacity: build or upgrade a house first."
		return (
			"Upgrade limit reached." if kind in CampaignState.LEVELED else "Building limit reached."
		)
	if not state.can_manage():
		return UiHints.MANAGE_ONLY
	return _gold_blocker(state, button)


static func _gold_blocker(state: CampaignState, button: Button) -> String:
	var price := DataConvert.to_int(button.get_meta("price", 0))
	return UiText.t("You need %d more gold.") % (price - state.gold) if price > state.gold else ""


static func fortification(
	state: CampaignState,
	economy: RulesCatalog.Economy,
	catalog: SiegeCatalog,
	gold: int,
	action: SiegeCommand.Action,
	profile: StringName
) -> String:
	if action == SiegeCommand.Action.BUILD_TOWER and state != null:
		var reason := CampaignSmithy.tower_refusal(state, profile)
		if reason == CampaignSmithy.HEAVY_LOCK:
			return UiText.t("Heavy weapons need a working smithy with workers and a market.")
		if not reason.is_empty() and state.town_rules != null:
			return (
				UiText.t(
					"You need %d more metal. Buy metal at the market or make it in the smithy."
				)
				% (state.town_rules.tower_metal - state.metal)
			)
	if action in [SiegeCommand.Action.BUILD_TOWER, SiegeCommand.Action.BUILD_TRAP] and gold >= 0:
		var profiles := (
			catalog.towers if action == SiegeCommand.Action.BUILD_TOWER else catalog.traps
		)
		var item: SiegeProfile = profiles.get(profile)
		if item != null:
			var price := fortification_cost(state, economy, action, item)
			if price > gold:
				return UiText.t("You need %d more gold.") % (price - gold)
	if action == SiegeCommand.Action.BUILD_TRAP and profile == &"mine":
		if state != null and state.powder < state.economy.powder_per_mine:
			return (
				UiText.t("Keep at least %d powder to detonate a mine.")
				% state.economy.powder_per_mine
			)
	return ""


static func fortification_cost(
	state: CampaignState,
	economy: RulesCatalog.Economy,
	operation: SiegeCommand.Action,
	profile: SiegeProfile
) -> int:
	var price := CampaignFort.cost_of(economy, operation, profile)
	if state != null and state.can_manage():
		var repair := (
			operation in [SiegeCommand.Action.REPAIR, SiegeCommand.Action.REPAIR_FIELD_WALL]
		)
		return Doctrine.discount(state, "repair_percent" if repair else "fort_percent", price)
	return price


static func tower_limit(state: CampaignState, siege: SiegeBattle) -> String:
	if state == null:
		return ""
	if state.has_trial(CampaignState.Trial.BARE_WALLS):
		return "Challenge: no new towers or upgrades."
	if CampaignEvents.hard(state):
		var limit := state.event_rules.hard_tower_limit
		if siege.towers.size() + siege.works.towers.size() >= limit:
			return UiText.t("Hard: at most %d towers on the wall and the field.") % limit
	return ""
