class_name HeroProgress
extends RefCounted
## Hero progression belongs to the roster. The battle receives a snapshot.
## The level curve is the "progress" section of rules.json (ProgressRules.hero_level_xp, ten
## levels over the whole story; the first four steps are the old 30 per level, so old saves
## keep their levels). CampaignCodec bounds saved experience by MAX_XP. What a level or a
## piece of gear is worth lives in the "heroes" section; the late perks in "progress".

enum Gear { NONE, VEST, SWORD, SEAL }
## The veteran hero's path: STEADY keeps their own squad from wavering, INSPIRING steadies
## squads nearby from the veteran level on (the aura a legend gets anyway).
enum Mastery { UNDECIDED, STEADY, INSPIRING }

## Experience of the first level up (a squad with it is a veteran and earns a name).
const LEVEL_XP: int = 30
const MAX_LEVEL: int = ProgressRules.MAX_LEVEL
const MAX_XP: int = ProgressRules.MAX_XP
const GEAR_NAMES: Array[String] = ["None", "Steel vest", "Officer's sword", "Command seal"]
const MASTERY_NAMES: Array[String] = ["", "steady", "inspiring"]


## Level of a squad with [param xp] experience on the curve of [param rules].
static func level(xp: int, rules: ProgressRules) -> int:
	var reached := 1
	for need in rules.hero_level_xp:
		if xp >= need:
			reached += 1
	return mini(reached, MAX_LEVEL)


## Experience still missing for the next level (0 at the top level).
static func to_next(xp: int, rules: ProgressRules) -> int:
	var current := level(xp, rules)
	if current >= MAX_LEVEL or current - 1 >= rules.hero_level_xp.size():
		return 0
	return rules.hero_level_xp[current - 1] - xp


## Hero ability cooldown [param ticks] shortened by the tactician perk.
static func cooldown(rules: ProgressRules, hero_level: int, ticks: int) -> int:
	if hero_level >= rules.tactician_level:
		return maxi(1, ticks * rules.tactician_cooldown_percent / 100)
	return ticks


## Reach of the aura of hero squad [param hero] (wider with the paragon perk).
static func aura_range(db_rules: RulesCatalog, hero: SimSquad) -> float:
	var reach := db_rules.heroes.legend_aura_range
	if hero.hero_level >= db_rules.progress.paragon_level:
		return reach * db_rules.progress.paragon_range_percent / 100.0
	return reach


## Resolve the paragon perk adds to the aura of a hero of [param hero_level].
static func aura_bonus(rules: ProgressRules, hero_level: int) -> int:
	return rules.paragon_resolve if hero_level >= rules.paragon_level else 0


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
		if (
			level(DataConvert.to_int(row.get("xp")), db.rules.progress)
			< db.rules.heroes.veteran_level
		):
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


static func configure(squad: SimSquad, row: Dictionary, rules: ProgressRules) -> void:
	if squad.def.has_tag(&"hero"):
		squad.hero_level = level(DataConvert.to_int(row.get("xp")), rules)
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
