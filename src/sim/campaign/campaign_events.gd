class_name CampaignEvents
extends RefCounted
## The hard mode's limits on a campaign (rules.json "events"): hard() says when they apply.
## Squad and tower caps live where squads and towers are counted (CampaignState.squad_cap,
## CampaignFort.change); the battle events themselves are SiegeIncidents.


## The hard mode: the Hard challenge of the story or the Oathbound difficulty.
static func hard(state: CampaignState) -> bool:
	return (
		state.event_rules != null
		and (state.challenge >= 1 or state.difficulty >= AssaultDirector.Difficulty.OATHBOUND)
	)


## Why [param def] cannot be hired yet in the hard mode (empty when it can): soldiers of the
## locked tier and up are still on their way. Days count over the whole act (days_before).
static func tier_lock(state: CampaignState, def: UnitDef) -> String:
	var rules := state.event_rules
	if not hard(state) or def.tier < rules.locked_tier:
		return ""
	var today := state.day + state.days_before
	var arrives := rules.tier_day if def.tier == rules.locked_tier else rules.upper_tier_day
	if today >= arrives:
		return ""
	return (
		"Reinforcements are near: tier %d soldiers arrive in %d days." % [def.tier, arrives - today]
	)


## The hard mode's banner while reinforcements are still on their way ("" otherwise).
static func reinforcement_banner(state: CampaignState) -> String:
	if not hard(state):
		return ""
	var today := state.day + state.days_before
	var rules := state.event_rules
	if today < rules.tier_day:
		return (
			"Reinforcements are near! Tier %d soldiers arrive in %d days, stronger ones in %d."
			% [rules.locked_tier, rules.tier_day - today, rules.upper_tier_day - today]
		)
	if today < rules.upper_tier_day:
		return (
			"Reinforcements are near! Soldiers above tier %d arrive in %d days."
			% [rules.locked_tier, rules.upper_tier_day - today]
		)
	return ""


## Mends the gate's mechanism broken by traitors. Returns a notice ("" when done).
static func repair_gate(state: CampaignState) -> String:
	var rules := state.event_rules
	if not state.can_manage() or not state.gate_broken or rules == null:
		return "The gate needs no repair."
	if state.gold < rules.gate_repair_cost:
		return "Mending the gate costs %d gold." % rules.gate_repair_cost
	state.pay("fort", rules.gate_repair_cost)
	state.gate_broken = false
	return ""
