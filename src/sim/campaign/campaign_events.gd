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


## Why the keep cannot hire [param def] yet; empty when it can: the building its tier needs
## (rank_requirement). Mercenaries come past it, from a mercenary camp, a few a day
## (TownLife.mercenary_lock).
static func hire_lock(state: CampaignState, def: UnitDef) -> String:
	if def.has_tag(&"hero"):
		return "This squad is unavailable."
	if state.story_assault:
		return "" if StoryAssault.eligible(def) else "This squad is unavailable."
	if def.has_tag(&"mercenary"):
		return TownLife.mercenary_lock(state, def)
	return rank_requirement(state, def)


## The keep building each tier needs (0.16.0): barracks for tier 3, a School of War for
## tier 4, the castle at rank 2 for tier 5. Each tier asks only for its own: a castle at rank
## 2 does not open tier 3 or 4.
static func rank_requirement(state: CampaignState, def: UnitDef) -> String:
	match def.tier:
		3:
			if state.building_count("barracks") == 0:
				return "Tier 3 squads need barracks."
		4:
			if state.building_count("war_school") == 0:
				return "Tier 4 squads need a School of War."
		5:
			if state.building_count("castle") < 2:
				return "Tier 5 squads need the castle at rank 2."
	return ""


## The squads that join the keep for free this morning in the hard mode (kind -> squads):
## empty on other days, in later scenes of the story and outside the hard mode.
static func arrivals(state: CampaignState) -> Dictionary[String, int]:
	var none: Dictionary[String, int] = {}
	if not hard(state) or state.days_before > 0:
		return none
	if state.day == state.event_rules.tier_day:
		return state.event_rules.reinforcements
	if state.day == state.event_rules.upper_tier_day:
		return state.event_rules.upper_reinforcements
	return none


## Brings this morning's reinforcements into the roster: a gift, so even past the squad limit
## (a hard keep starts 12 squads strong with room for 13).
## Returns a notice for the morning summary ("" when none came).
static func arrive(state: CampaignState, db: GameDB) -> String:
	var came := 0
	var arriving := arrivals(state)
	for kind: String in arriving:
		for squad in arriving[kind]:
			if not db.has_unit(StringName(kind)) or db.get_unit(StringName(kind)).has_tag(&"hero"):
				break
			state.reinforce(db.get_unit(StringName(kind)))
			came += 1
	if came == 0:
		return ""
	return "Reinforcements have arrived: %d squads join the keep for free." % came


## The hard mode's banner while reinforcements are still on their way ("" otherwise).
static func reinforcement_banner(state: CampaignState) -> String:
	if not hard(state) or state.days_before > 0:
		return ""
	var rules := state.event_rules
	if state.day < rules.tier_day:
		return (
			"Reinforcements are near! %d squads arrive on day %d, %d riders on day %d."
			% [
				_count(rules.reinforcements),
				rules.tier_day,
				_count(rules.upper_reinforcements),
				rules.upper_tier_day
			]
		)
	if state.day < rules.upper_tier_day:
		return (
			"Reinforcements are near! %d riders arrive on day %d."
			% [_count(rules.upper_reinforcements), rules.upper_tier_day]
		)
	return ""


static func _count(squads: Dictionary[String, int]) -> int:
	var total := 0
	for kind: String in squads:
		total += squads[kind]
	return total


## Mends the gate's mechanism broken by traitors. Returns a notice ("" when done).
static func repair_gate(state: CampaignState) -> String:
	var rules := state.event_rules
	if not state.can_manage() or not state.gate_broken or rules == null:
		return "The gate needs no repair."
	if state.gold < rules.gate_repair_cost:
		return "Mending the gate costs %d gold." % rules.gate_repair_cost
	var refusal := CampaignSmithy.gate_refusal(state)
	if not refusal.is_empty():
		return refusal
	state.pay("fort", rules.gate_repair_cost)
	state.gate_broken = false
	return ""
