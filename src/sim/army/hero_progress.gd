class_name HeroProgress
extends RefCounted
## Hero progression belongs to the roster. The battle receives a snapshot.

const LEVEL_XP: int = 30
const MAX_LEVEL: int = 5
const MAX_XP: int = (MAX_LEVEL - 1) * LEVEL_XP
const GEAR_NAMES: Array[String] = ["None", "Steel vest", "Officer's sword", "Command seal"]
const GEAR_COST: Array[int] = [0, 130, 155, 140]


static func level(xp: int) -> int:
	return clampi(1 + xp / LEVEL_XP, 1, MAX_LEVEL)


static func equip(state: CampaignState, id: int, choice: int, db: GameDB) -> String:
	if not state.can_manage() or choice < 1 or choice >= GEAR_NAMES.size():
		return "Choose equipment during preparations."
	for row in state.roster:
		if DataConvert.to_int(row["id"]) != id:
			continue
		var def := db.get_unit(StringName(str(row["kind"])))
		if not def.has_tag(&"hero"):
			return "Only heroes can equip this item."
		if DataConvert.to_int(row.get("gear")) == choice:
			return "Already equipped."
		if state.gold < GEAR_COST[choice]:
			return "This item costs %d gold." % GEAR_COST[choice]
		state.gold -= GEAR_COST[choice]
		row["gear"] = choice
		return ""
	return "Choose a living hero."


static func experience(row: Dictionary, amount: int) -> void:
	row["xp"] = mini(MAX_XP, DataConvert.to_int(row.get("xp")) + amount)


static func configure(squad: SimSquad, row: Dictionary) -> void:
	if squad.def.has_tag(&"hero"):
		squad.hero_level = level(DataConvert.to_int(row.get("xp")))
		squad.hero_gear = DataConvert.to_int(row.get("gear"))


static func bonus(world: SimWorld, unit: SimUnit) -> int:
	if not unit.def.has_tag(&"hero"):
		return 0
	var squad := world.get_squad(unit.squad_id)
	return (squad.hero_level - 1) * 2 + (5 if squad.hero_gear == 2 else 0)
