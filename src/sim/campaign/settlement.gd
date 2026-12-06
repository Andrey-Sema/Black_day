class_name Settlement
extends RefCounted
## The keep's townsfolk (0.16.0), a people of their own beside the soldiers: houses keep a
## reserve of townsfolk who refill squads in the morning or work the quarry, and every one of
## them pays a little tax each morning (TownLife, 0.17.0: they also eat, and leave without a
## market); the tiltyard and the school of bow and powder drill chosen squads for the rest of
## the campaign. Numbers: the "settlement" section of rules.json.

## Roster row key and its values for a drilled squad.
const DRILL: String = "drill"
const TILTYARD: String = "tiltyard"
const SCHOOL: String = "school"
## Bounds a save may hold.
const MAX_RESERVE: int = 60
const MAX_CREW: int = 30
## Most a morning's village tax can be (the ledger's bound): the largest village_folk times the
## largest village_tax RulesLimits allows.
const MAX_VILLAGE_TAX: int = 40 * 20


static func rules_of(state: CampaignState) -> SettlementRules:
	return state.settlement_rules


static func house_level(state: CampaignState) -> int:
	return state.building_count("house")


## Townsfolk the houses hold (settlement.house_caps by house level; the quarry's crew counts).
static func reserve_cap(state: CampaignState) -> int:
	var rules := rules_of(state)
	var level := house_level(state)
	if rules == null or level == 0 or rules.house_caps.is_empty():
		return 0
	return housing_capacity(rules, level)


static func housing_capacity(rules: SettlementRules, level: int) -> int:
	if rules == null or level <= 0 or rules.house_caps.is_empty():
		return 0
	return rules.house_caps[mini(level, rules.house_caps.size()) - 1]


## Highest tier reservists can reinforce. The final housing levels add capacity, not new ranks.
static func refill_tier(level: int) -> int:
	return mini(5, level + 1) if level > 0 else 0


## Old saves may own unsupported tenements. Keep their plots, not their income.
static func paying_tenements(state: CampaignState, on_day: int = 0) -> int:
	if not state.working("tenement", on_day):
		return 0
	return mini(state.building_count("tenement"), state.building_limit("tenement"))


## Villagers of the village outside the walls (settlement.village_folk by house level).
static func villagers(state: CampaignState) -> int:
	var rules := rules_of(state)
	if rules == null or rules.village_folk.is_empty():
		return 0
	return rules.village_folk[mini(house_level(state), rules.village_folk.size() - 1)]


## The village's tax this morning: settlement.village_tax a villager, village_raid_percent
## less when the night's raid [param plundered] it.
static func village_tax(state: CampaignState, plundered: bool) -> int:
	var rules := rules_of(state)
	if rules == null:
		return 0
	var tax := villagers(state) * rules.village_tax
	if plundered:
		tax -= tax * rules.village_raid_percent / 100
	return tax


## A new house level: the first brings its reservists.
static func on_built(state: CampaignState, kind: String) -> void:
	var rules := rules_of(state)
	if kind == "house" and rules != null and house_level(state) == 1:
		var room := maxi(0, reserve_cap(state) - TownLife.population(state))
		state.reserve += mini(rules.house_first_reserve, room)


## Dawn: every townsman pays the tax (TownLife.tax), the houses fill or empty
## (TownLife.settle_houses), a working quarry mends the keep buildings. Returns the gold earned
## and stores the change of townsfolk in [member CampaignState.town_change].
static func dawn(state: CampaignState) -> int:
	var rules := rules_of(state)
	state.town_change = 0
	if rules == null or house_level(state) == 0:
		return 0
	var earned := 0
	var tax := TownLife.tax(state)
	if tax > 0:
		earned = state.earn("reservists", tax)
	state.town_change = TownLife.settle_houses(state)
	if quarry_working(state):
		_mend_buildings(state)
	return earned


## Refills roster squad [param id] with one reservist: refill_low soldiers for tier 2 and
## below, refill_high above, squads up to tier house level + 1. Returns a notice ("" if done).
static func refill(state: CampaignState, db: GameDB, id: int) -> String:
	var rules := rules_of(state)
	if state.phase != CampaignState.Phase.MORNING or rules == null:
		return "Reservists join squads in the morning."
	if state.reserve <= 0:
		return "No reservists left: houses bring more every morning."
	for row in state.roster:
		if DataConvert.to_int(row["id"]) != id:
			continue
		var def := db.get_unit(StringName(str(row["kind"])))
		if def.tier > refill_tier(house_level(state)):
			return (
				"Houses of level %d refill squads up to tier %d."
				% [house_level(state), refill_tier(house_level(state))]
			)
		if def.has_tag(&"hero"):
			return "Heroes cannot be replaced by reservists."
		var wounded: Array = row["wounded"]
		var room := def.squad_size - wounded.size() - DataConvert.to_int(row["fit"])
		if room <= 0:
			return "This squad is at full strength."
		var men := rules.refill_low if def.tier <= 2 else rules.refill_high
		row["fit"] = DataConvert.to_int(row["fit"]) + mini(room, men)
		state.reserve -= 1
		return ""
	return "Choose a squad."


## Moves [param delta] reservists into (+) or out of (-) the quarry's crew.
static func crew(state: CampaignState, delta: int) -> String:
	var rules := rules_of(state)
	if not state.can_manage() or rules == null or not state.buildings.has("quarry"):
		return "The quarry needs workers from the houses."
	var target := clampi(state.quarry_crew + delta, 0, rules.quarry_crew_cap)
	var moved := target - state.quarry_crew
	if moved > state.reserve:
		return "No reservists left: houses bring more every morning."
	state.reserve -= moved
	state.quarry_crew = target
	return ""


static func quarry_working(state: CampaignState) -> bool:
	var rules := rules_of(state)
	return rules != null and state.working("quarry") and state.quarry_crew >= rules.quarry_base_crew


## Workers who mend in battle: the whole crew of a working quarry (0.20.0, a playtest: the
## player assigns townsfolk to the quarry and every one of them mends; before, only those
## beyond the base crew did).
static func quarry_workers(state: CampaignState) -> int:
	return state.quarry_crew if quarry_working(state) else 0


## Most townsfolk the quarry takes (settlement.quarry_crew_cap).
static func crew_cap(state: CampaignState) -> int:
	var rules := rules_of(state)
	return rules.quarry_crew_cap if rules != null else 0


## Percent more a paid repair mends while the quarry works.
static func repair_bonus(state: CampaignState) -> int:
	return rules_of(state).quarry_repair_bonus if quarry_working(state) else 0


## Sends roster squad [param id] to the tiltyard (foot or horse that fight hand to hand) or
## the school (shooters) for good; each takes settlement.drilled_squads squads.
static func drill(state: CampaignState, db: GameDB, id: int, place: String) -> String:
	var rules := rules_of(state)
	if not state.can_manage() or rules == null or place not in [TILTYARD, SCHOOL]:
		return "Drill squads in the morning or at night."
	if not state.buildings.has(place):
		return "Build it first."
	if drilled(state, place) >= rules.drilled_squads:
		return "It already drills %d squads." % rules.drilled_squads
	for row in state.roster:
		if DataConvert.to_int(row["id"]) != id:
			continue
		if row.has(DRILL):
			return "This squad is already drilled."
		var def := db.get_unit(StringName(str(row["kind"])))
		if not suits(def, place):
			if place == TILTYARD:
				return "The tiltyard drills foot and horse who fight hand to hand."
			return "The school drills shooters."
		row[DRILL] = place
		return ""
	return "Choose a squad."


static func suits(def: UnitDef, place: String) -> bool:
	if def.has_tag(&"hero") or def.has_tag(&"specialist"):
		return false
	if place == SCHOOL:
		return def.is_ranged()
	return not def.is_ranged() and (def.has_tag(&"infantry") or def.has_tag(&"cavalry"))


static func drilled(state: CampaignState, place: String) -> int:
	var count := 0
	for row in state.roster:
		count += int(str(row.get(DRILL, "")) == place)
	return count


## Battle: the drill roster [param row] brings to its [param squad].
static func equip(world: SimWorld, squad: SimSquad, row: Dictionary) -> void:
	var rules := world.db.rules.settlement
	match str(row.get(DRILL, "")):
		TILTYARD:
			var drill_set := SquadDrill.ensure(squad)
			drill_set.damage_percent += rules.tiltyard_damage_percent
			drill_set.guard_percent += rules.tiltyard_health_percent
			drill_set.resolve += squad.def.morale * rules.tiltyard_morale_percent / 100
			drill_set.fearless = true
		SCHOOL:
			var drill_set := SquadDrill.ensure(squad)
			drill_set.aim_percent += rules.school_aim_percent
			drill_set.crit += rules.school_crit
			drill_set.flat_damage += rules.school_damage
			drill_set.resolve += rules.school_resolve


static func _mend_buildings(state: CampaignState) -> void:
	var rows: Variant = state.fort.get("buildings")
	if not rows is Array or state.siege_catalog == null:
		return
	var full := roundi(state.siege_catalog.number("building_hp"))
	for raw: Variant in rows:
		if raw is Dictionary:
			(raw as Dictionary)["hp"] = full
