class_name CampaignPrep
extends RefCounted
## Morning preparations in one go, in the order a defender pays for them: mend the walls,
## put back the last battle's towers, upgrades and traps, then hire yesterday's squads, each
## as far as gold allows. Squads keep their posts in the roster, so they stand as yesterday.


## Runs every step that has something to do; returns one notice per step taken.
static func morning(state: CampaignState, db: GameDB) -> PackedStringArray:
	var notices: PackedStringArray = []
	if not state.can_manage():
		notices.append("Squads take their posts in the morning and at night.")
		return notices
	notices.append(CampaignFort.repair_all(state, db))
	var plan_towers: Dictionary = state.fort_plan.get("towers", {})
	var plan_traps: Dictionary = state.fort_plan.get("traps", {})
	if not plan_towers.is_empty() or not plan_traps.is_empty():
		notices.append(CampaignFort.rebuild(state, db))
	if state.phase == CampaignState.Phase.MORNING and not state.hires_yesterday.is_empty():
		notices.append(state.repeat_hires(db))
	return notices
