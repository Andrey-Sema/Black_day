class_name CampaignCasualties
extends RefCounted
## Survivors and clinic recovery at campaign settlement.

const RAID_DUTY: String = "general_raid_duty"
const RAID_HP: String = "general_raid_hp"
const MAX_RAID_HP: int = 100000


static func roster_for_battle(state: CampaignState, raid: bool) -> Array[Dictionary]:
	var roster: Array[Dictionary] = state.roster.duplicate(true)
	if not raid:
		return roster
	for row: Dictionary in roster:
		if str(row["kind"]) != "captain" or DataConvert.to_int(row["fit"]) > 0:
			continue
		# Old night checkpoints stored a recovery timer but did not record remaining HP.
		row["fit"] = 1
		row["wounded"] = []
		row[RAID_HP] = 0
	return roster


static func valid_general_health(row: Dictionary, def: UnitDef, fit: int) -> bool:
	if not row.has(RAID_HP):
		return true
	var hp := DataConvert.to_float(row[RAID_HP], -1.0)
	return def.id == &"captain" and fit == 1 and hp >= 0 and hp <= MAX_RAID_HP and hp == floorf(hp)


static func clear_dawn_wounds(row: Dictionary) -> bool:
	if str(row["kind"]) != "captain":
		return false
	row.erase(RAID_HP)
	return true


static func restore_general_health(world: SimWorld, squad: SimSquad, row: Dictionary) -> void:
	if (
		squad.def.id != &"captain"
		or not world.commander.raid
		or not world.supplies.general_raid_duty
		or not row.has(RAID_HP)
		or squad.members.is_empty()
	):
		return
	var general := squad.members[0]
	var carried := DataConvert.to_int(row[RAID_HP])
	general.hp = mini(general.max_hp, carried) if carried > 0 else maxi(1, general.max_hp / 2)


## Record wounds and XP. The General recovers independently of the infirmary.
static func update_after_battle(state: CampaignState, world: SimWorld) -> int:
	var deployment := world.supplies.deployment
	var progress := world.db.rules.progress
	var infirmary_rank := state.building_count("infirmary") if state.working("infirmary") else 0
	var rescue_percent := 0
	var rescue_left := 0
	var credit := 0  ## percent of a man, carried on: small losses add up across squads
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
		var surviving_hp := 0
		var wounded: Array = entry["wounded"]
		var general := str(entry["kind"]) == "captain"
		var escaped_list := world.morale.escaped
		var unfit: int = escaped_list.get(squad_id, 0)
		if squad != null:
			for unit in squad.members:
				if not unit.is_alive():
					continue
				if general:
					surviving_hp = maxi(1, unit.hp)
				if battle_unfit(squad.routed, unit.hp, unit.max_hp):
					unfit += 1
				else:
					fit += 1
		if general:
			wounded.clear()
			entry.erase(RAID_HP)
			if not state.story_assault and surviving_hp > 0:
				fit = 1
				unfit = 0
				entry[RAID_HP] = surviving_hp
			else:
				unfit = 1 if fit == 0 else 0
		elif fit + unfit == 0:
			# No living member made it out of the battle; the clinic cannot recreate the squad.
			wounded.clear()
		else:
			var fallen := maxi(0, DataConvert.to_int(entry["fit"]) - fit - unfit)
			credit += fallen * rescue_percent
			var rescued := mini(mini(rescue_left, fallen), credit / 100)
			credit -= rescued * 100
			# Stable roster order decides who gets the last places in the clinic.
			rescue_left -= rescued
			recovered += rescued
			unfit += rescued
		var recovery := state.day + (1 if general or infirmary_rank > 0 else 2)
		for i in unfit:
			wounded.append(recovery)
		entry["fit"] = fit
		CampaignRangedPosts.keep_survivors(world, squad, entry)
		if squad != null and squad.awareness > 0 and entry.has("name"):
			entry["aware"] = squad.awareness
		if fit + unfit > 0:
			HeroProgress.experience(entry, xp)
	state.roster = state.roster.filter(_has_members)
	state.captains.prune(state)
	return recovered


## Shared classification of an already surviving front-line actor.
static func battle_unfit(routed: bool, hp: int, cap: int) -> bool:
	return routed or hp * 100 < 55 * cap


static func _has_members(entry: Dictionary) -> bool:
	var wounded: Array = entry["wounded"]
	return DataConvert.to_int(entry["fit"]) > 0 or not wounded.is_empty()
