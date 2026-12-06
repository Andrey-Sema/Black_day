class_name CampaignCasualties
extends RefCounted
## Survivors and clinic recovery at campaign settlement.


## Record wounds and XP. The General recovers independently of the infirmary.
static func update_after_battle(state: CampaignState, world: SimWorld) -> int:
	var deployment := world.supplies.deployment
	var progress := world.db.rules.progress
	var infirmary_rank := state.building_count("infirmary") if state.working("infirmary") else 0
	var rescue_percent := 0
	var rescue_left := 0
	var recovered := 0
	if infirmary_rank > 0:
		rescue_percent = progress.infirmary_saved_percent[infirmary_rank - 1]
		rescue_left = progress.infirmary_rescue_cap[infirmary_rank - 1]
	var xp := progress.raid_xp if state.raided else progress.battle_xp
	xp = xp * StoryBoons.xp_percent(progress, state.boons) / 100
	for entry in state.roster:
		var id := DataConvert.to_int(entry["id"])
		if not deployment.has(id):
			continue
		var squad_id: int = deployment[id]
		var squad := world.get_squad(squad_id)
		var fit := 0
		var wounded: Array = entry["wounded"]
		var general := str(entry["kind"]) == "captain"
		var escaped_list := world.morale.escaped
		var unfit: int = escaped_list.get(squad_id, 0)
		if squad != null:
			for unit in squad.members:
				if not unit.is_alive():
					continue
				if squad.routed or unit.hp * 100 < 55 * unit.max_hp:
					unfit += 1
				else:
					fit += 1
		if general:
			unfit = 1 if fit == 0 else 0
			wounded.clear()
		elif fit + unfit == 0:
			# No living member made it out of the battle; the clinic cannot recreate the squad.
			wounded.clear()
		else:
			var fallen := maxi(0, DataConvert.to_int(entry["fit"]) - fit - unfit)
			var rescued := mini(rescue_left, fallen * rescue_percent / 100)
			# Stable roster order decides who gets the last places in the clinic.
			rescue_left -= rescued
			recovered += rescued
			unfit += rescued
		var recovery := state.day + (1 if general or infirmary_rank > 0 else 2)
		for i in unfit:
			wounded.append(recovery)
		entry["fit"] = fit
		if squad != null and squad.awareness > 0 and entry.has("name"):
			entry["aware"] = squad.awareness
		if fit + unfit > 0:
			HeroProgress.experience(entry, xp)
	state.roster = state.roster.filter(_has_members)
	return recovered


static func _has_members(entry: Dictionary) -> bool:
	var wounded: Array = entry["wounded"]
	return DataConvert.to_int(entry["fit"]) > 0 or not wounded.is_empty()
