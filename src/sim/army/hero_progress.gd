class_name HeroProgress
extends RefCounted
## Hero progression belongs to the roster. The battle receives a snapshot.
## Level thresholds are part of the save format (CampaignCodec validates xp against MAX_XP);
## everything a level or a piece of gear is worth lives in the "heroes" section of rules.json.

enum Gear { NONE, VEST, SWORD, SEAL }
## The veteran hero's path: STEADY keeps their own squad from wavering, INSPIRING steadies
## squads nearby from the veteran level on (the aura a legend gets anyway).
enum Mastery { UNDECIDED, STEADY, INSPIRING }

const LEVEL_XP: int = 30
const MAX_LEVEL: int = 5
const MAX_XP: int = (MAX_LEVEL - 1) * LEVEL_XP
const GEAR_NAMES: Array[String] = ["None", "Steel vest", "Officer's sword", "Command seal"]
const MASTERY_NAMES: Array[String] = ["", "steady", "inspiring"]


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
		var price := gear_cost(db, choice)
		if state.gold < price:
			return "This item costs %d gold." % price
		state.pay("gear", price)
		row["gear"] = choice
		return ""
	return "Choose a living hero."


## Chooses the path of veteran hero [param id]: "steady" or "inspiring", once.
static func choose_mastery(state: CampaignState, id: int, choice: String, db: GameDB) -> String:
	if not state.can_manage():
		return "Choose a hero's path during preparations."
	var path := MASTERY_NAMES.find(choice)
	if path <= 0:
		return "Choose a hero's path."
	for row in state.roster:
		if DataConvert.to_int(row["id"]) != id:
			continue
		if not db.get_unit(StringName(str(row["kind"]))).has_tag(&"hero"):
			return "Only heroes choose a path."
		if level(DataConvert.to_int(row.get("xp"))) < db.rules.heroes.veteran_level:
			return "The hero chooses a path at level %d." % db.rules.heroes.veteran_level
		if mastery(row) != Mastery.UNDECIDED:
			return "This hero has already chosen a path."
		row["mastery"] = choice
		return ""
	return "Choose a living hero."


static func mastery(row: Dictionary) -> Mastery:
	return maxi(0, MASTERY_NAMES.find(str(row.get("mastery", "")))) as Mastery


static func experience(row: Dictionary, amount: int) -> void:
	row["xp"] = mini(MAX_XP, DataConvert.to_int(row.get("xp")) + amount)


static func configure(squad: SimSquad, row: Dictionary) -> void:
	if squad.def.has_tag(&"hero"):
		squad.hero_level = level(DataConvert.to_int(row.get("xp")))
		squad.hero_gear = DataConvert.to_int(row.get("gear"))
		squad.hero_mastery = mastery(row)


static func gear_cost(db: GameDB, choice: int) -> int:
	var costs := db.rules.heroes.gear_cost
	return costs[choice] if choice >= 0 and choice < costs.size() else 0


## Extra melee damage of a hero from levels and the officer's sword.
static func bonus(world: SimWorld, unit: SimUnit) -> int:
	if not unit.def.has_tag(&"hero"):
		return 0
	var squad := world.get_squad(unit.squad_id)
	if squad == null:
		return 0
	var rules := world.db.rules.heroes
	var sword := rules.sword_damage if squad.hero_gear == Gear.SWORD else 0
	return (squad.hero_level - 1) * rules.level_damage + sword
