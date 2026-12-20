class_name BarracksUpgrade
extends RefCounted
## Barracks of level 2: each standing barracks may be raised once, for
## economy.barracks_upgrade_squads more squads in the keep. The upgrade has no plot of its own
## (the yard keeps one building per barracks); a burnt barracks takes its upgrade with it.

const KEY: String = "barracks_upgrades"


## Squads the raised barracks add to the keep's cap.
static func squads(state: CampaignState) -> int:
	return state.economy.barracks_upgrade_squads * raised(state)


## Raised barracks that still stand.
static func raised(state: CampaignState) -> int:
	return clampi(state.barracks_upgrades, 0, state.building_count("barracks"))


## Whether one more barracks can be raised now (gold aside).
static func can_raise(state: CampaignState) -> bool:
	return (
		state.can_manage()
		and not state.story_assault
		and state.barracks_upgrades < state.building_count("barracks")
	)


static func price(state: CampaignState) -> int:
	var economy := state.economy
	var list := economy.barracks_upgrade_cost + economy.barracks_upgrade_step * raised(state)
	return Doctrine.discount(state, "building_percent", list)


## Raises one barracks to level 2; returns the refusal for the player, empty on success.
static func raise(state: CampaignState) -> String:
	if not can_raise(state):
		return "Build a barracks first: each barracks is raised once."
	var cost := price(state)
	if state.gold < cost:
		return "This upgrade costs %d gold." % cost
	state.pay("build", cost)
	state.barracks_upgrades += 1
	return ""


## After a battle: burnt barracks lose their upgrades.
static func settle(state: CampaignState) -> void:
	state.barracks_upgrades = raised(state)


static func write(state: CampaignState, data: Dictionary) -> void:
	if state.barracks_upgrades > 0:
		data[KEY] = state.barracks_upgrades


## Reads the optional count after the buildings; false when it does not fit them.
static func read(state: CampaignState, data: Dictionary) -> bool:
	var count := DataConvert.to_int(data.get(KEY, 0), -1)
	if count < 0 or count > state.building_count("barracks"):
		return false
	state.barracks_upgrades = count
	return true
