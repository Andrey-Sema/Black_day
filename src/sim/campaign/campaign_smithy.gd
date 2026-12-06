class_name CampaignSmithy
extends RefCounted
## One work crew supplies the keep's foundry; there is no town foundry in expeditions.

const GATE_LOCK: String = "A working smithy is required to repair a gate."
const HEAVY_LOCK: String = "A working smithy is required for heavy weapons."


static func requires_forge(kind: StringName) -> bool:
	return kind in [&"cannon", &"bombard", &"mortar", &"catapult"]


static func staffed(state: CampaignState, on_day: int = 0) -> bool:
	return (
		state.town_rules != null
		and not state.story_assault
		and state.working("smithy", on_day)
		and state.working("market", on_day)
		and state.smithy_crew > 0
	)


static func full(state: CampaignState, on_day: int = 0) -> bool:
	return staffed(state, on_day) and state.smithy_crew >= state.town_rules.smithy_crew_cap


static func crew(state: CampaignState, delta: int) -> String:
	if not state.can_manage() or state.town_rules == null or not state.buildings.has("smithy"):
		return "Build a smithy to assign its workers."
	var target := clampi(
		state.smithy_crew + clampi(delta, -1, 1), 0, state.town_rules.smithy_crew_cap
	)
	var moved := target - state.smithy_crew
	if moved > state.reserve:
		return "No reservists left: houses bring more every morning."
	state.reserve -= moved
	state.smithy_crew = target
	return ""


static func release(state: CampaignState) -> void:
	state.reserve += state.smithy_crew
	state.smithy_crew = 0


static func metal_at_dawn(state: CampaignState, on_day: int = 0) -> int:
	if not staffed(state, on_day):
		return 0
	var rules := state.town_rules
	var made := rules.smithy_metal_one
	if full(state, on_day):
		made = rules.smithy_metal_full
	if state.building_count("smithy") >= 2:
		made += rules.smithy_metal_upgrade
	return made


static func income(state: CampaignState, on_day: int = 0) -> int:
	if not full(state, on_day):
		return 0
	var span := income_range(state)
	return span.x + TownLife.roll(state, "smithy_trade", 0, span.y - span.x + 1, on_day)


static func income_range(state: CampaignState) -> Vector2i:
	var rules := state.town_rules
	if state.building_count("smithy") >= 2:
		return Vector2i(rules.smithy_gold_upgrade_min, rules.smithy_gold_upgrade_max)
	return Vector2i(rules.smithy_gold_min, rules.smithy_gold_max)


static func buys_metal(state: CampaignState) -> String:
	if (
		not state.can_manage()
		or state.story_assault
		or not state.working("market")
		or state.town_rules == null
	):
		return "A working market is required."
	var rules := state.town_rules
	if state.metal > rules.metal_cap - rules.metal_shipment:
		return "Not enough room for the full shipment."
	if state.gold < rules.metal_price:
		return "This costs %d gold." % rules.metal_price
	state.pay("stock", rules.metal_price)
	state.metal += rules.metal_shipment
	return ""


static func tower_refusal(state: CampaignState, kind: StringName) -> String:
	var rules := state.town_rules
	if rules == null or state.story_assault:
		return ""
	if requires_forge(kind) and not staffed(state):
		return HEAVY_LOCK
	if state.metal < rules.tower_metal:
		return "Not enough metal: each new tower costs %d." % rules.tower_metal
	return ""


static func pay_tower(state: CampaignState) -> void:
	if state.town_rules != null and not state.story_assault:
		state.metal -= state.town_rules.tower_metal


static func gate_refusal(state: CampaignState) -> String:
	if state.town_rules != null and not state.story_assault and not staffed(state):
		return GATE_LOCK
	return ""


static func siege_gate_blocked(world: SimWorld, siege: SiegeBattle) -> bool:
	if world.supplies == null or not world.supplies.town_forge_rules:
		return false
	if not world.supplies.smithy_working:
		return true
	for building in siege.works.buildings:
		if building.hp <= 0 and building.kind in ["smithy", "market"]:
			return true
	return false
